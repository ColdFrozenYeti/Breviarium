import BreviariumKit
import SwiftUI
import UIKit

/// The whole hour typeset once, as one attributed string, shared by every reading mode
/// (vertical scroll, horizontal pages with a slide or a page-curl turn) so they look
/// identical. `sectionOffsets` is where each section's separator begins, for the table
/// of contents.
struct TypesetOffice {
    let text: NSAttributedString
    let sectionOffsets: [(kind: BreviariumKit.Section.Kind, offset: Int)]
}

/// In-text controls on page 1: the date line (jump to date) and the table-of-contents
/// icon. Handled entirely inside the app by `OfficeLink.url(for:)`'s callers -- these
/// URLs are never opened, and the scheme is not registered, so nothing ever leaves the
/// app (`CLAUDE.md`: fully offline).
enum OfficeLink {
    static let scheme = "breviarium-internal"
    static let tableOfContents = URL(string: "breviarium-internal:toc")!
    static let jumpToDate = URL(string: "breviarium-internal:date")!

    /// The in-app link a tapped text item stands for, if it is one of ours.
    @MainActor
    static func url(for item: UITextItem) -> URL? {
        switch item.content {
        case .link(let url):
            return url.scheme == scheme ? url : nil
        case .textAttachment(let attachment):
            return attachment is TableOfContentsAttachment ? tableOfContents : nil
        default:
            return nil
        }
    }
}

/// The table-of-contents icon's attachment, told apart from the separator rules by type.
final class TableOfContentsAttachment: NSTextAttachment {}

/// Typesets one hour per `CLAUDE.md`'s visual spec (§ "Page structure", items 2-9).
///
/// UIKit/TextKit rather than SwiftUI `Text`, by explicit decision (`docs/PLAN.md`, M5):
/// book-style pagination needs the text to flow line by line from one page to the next
/// at any text size, which only TextKit's container chain can do, and the page-curl turn
/// exists only in `UIPageViewController`. Every style the earlier SwiftUI renderer
/// (`UnitView`) settled on through direct feedback is carried over here: bold-italic
/// antiphons, alternate psalm verses in italic, the red ✠ and ‡, indented italic
/// responses and second half-verses, stanza gaps, and the small rule between psalms.
@MainActor
struct OfficeTypesetter {
    let content: VespersContent
    let metrics: Metrics
    let showRubrics: Bool
    /// The colour theme (1.2); *Nox* unless Settings chose another.
    var theme: Theme = ThemeChoice.classicDark.theme
    /// The typeface (1.2); Hoefler Text unless Settings chose another.
    var typeface: FontChoice = .serif
    /// Page 1's table-of-contents icon (item 4), left out under *Menus: Hidden* (1.4).
    var showsTableOfContents = true

    private var fonts: LiturgicalUIFont { LiturgicalUIFont(choice: typeface) }

    private var textColor: UIColor { UIColor(theme.liturgicalText) }
    private var rubricColor: UIColor { UIColor(theme.rubric) }
    private var iconColor: UIColor { UIColor(theme.icon) }
    private var chromeColor: UIColor { UIColor(theme.chrome) }

    func typeset() -> TypesetOffice {
        let output = NSMutableAttributedString()
        var offsets: [(kind: BreviariumKit.Section.Kind, offset: Int)] = []

        for block in ContentBlock.blocks(for: content.hour) {
            switch block {
            case .pageHeader:
                appendHeader(to: output)
            case .sectionStart(let kind):
                offsets.append((kind: kind, offset: output.length))
                let start = output.length
                defer { Self.markKeepWithNext(output, from: start) }
                appendRule(
                    to: output, width: metrics.separatorWidth, color: textColor,
                    before: metrics.separatorSpacingAbove, after: metrics.separatorSpacing
                )
                // 0.9x body below the heading: `Format.png` measures 26.7pt from the
                // heading to the first body line (0.6x gave 21pt).
                appendParagraph(
                    NSMutableAttributedString(
                        string: Self.headingText(for: kind),
                        attributes: [.font: fonts.black(metrics.sectionHeadingSize), .foregroundColor: textColor]
                    ),
                    to: output, style: paragraphStyle(after: metrics.bodySize * 0.9)
                )
            case .psalmSeparator:
                appendRule(
                    to: output, width: metrics.separatorWidth * 0.4, color: textColor.withAlphaComponent(0.4),
                    before: metrics.bodySize * 0.5, after: metrics.bodySize * 0.5
                )
            case .unit(_, let unit, let alternateVerse, let trailingSpace):
                let start = output.length
                appendUnit(unit, alternateVerse: alternateVerse, trailingSpace: trailingSpace, to: output)
                if case .psalmTitle = unit { Self.markKeepWithNext(output, from: start) }
            }
        }

        // No empty line after the last paragraph (it would be a blank line on the last page).
        if output.string.hasSuffix("\n") {
            output.deleteCharacters(in: NSRange(location: output.length - 1, length: 1))
        }
        return TypesetOffice(text: output, sectionOffsets: offsets)
    }

    /// Marks text that must not end a page (a section's rule and heading, a psalm title):
    /// `OfficePager` moves it to the next page with what follows.
    static let keepWithNext = NSAttributedString.Key("BreviariumKeepWithNext")

    private static func markKeepWithNext(_ output: NSMutableAttributedString, from start: Int) {
        guard output.length > start else { return }
        output.addAttribute(keepWithNext, value: true, range: NSRange(location: start, length: output.length - start))
    }

    // MARK: The parallel layout (English on)

    /// The hour as rows of `CLAUDE.md`'s parallel text (§ "Parallel English";
    /// `docs/psalters-and-english.md` §7): each side set by this same typesetter's
    /// `appendUnit`, so a column follows every typographic rule the Latin-only page does.
    /// - Full width: the page-1 header, rules, headings, psalm titles, anything without
    ///   English, and, in portrait, a Matins lesson, stacked Latin then English.
    /// - Side by side: everything else, prose included (decided 9 October 2026: stacking
    ///   a chapter, a collect or a bare *Amen.* spoiled the page), and in landscape the
    ///   lessons too.
    /// - With the Pius XII psalter, a psalm's Latin verses and its `.englishPsalm` block
    ///   make one row, paired whole.
    func typesetParallel(landscape: Bool) -> ParallelOffice {
        var rows: [ParallelRow] = []
        var sections: [(kind: BreviariumKit.Section.Kind, offset: Int)] = []
        var pendingLatinVerses = NSMutableAttributedString()

        func flushLatinVerses() {
            guard pendingLatinVerses.length > 0 else { return }
            rows.append(.full(pendingLatinVerses, keepWithNext: false))
            pendingLatinVerses = NSMutableAttributedString()
        }
        func build(_ body: (NSMutableAttributedString) -> Void) -> NSMutableAttributedString {
            let text = NSMutableAttributedString()
            body(text)
            return text
        }

        for block in ContentBlock.blocks(for: content.hour) {
            if case .unit(_, .englishPsalm(let verses), _, _) = block {
                let english = build { text in
                    for (index, verse) in verses.enumerated() {
                        appendUnit(
                            .verse(reference: verse.reference, firstHalf: verse.firstHalf, secondHalf: verse.secondHalf),
                            alternateVerse: !index.isMultiple(of: 2), trailingSpace: .standard, to: text
                        )
                    }
                }
                if pendingLatinVerses.length > 0 {
                    rows.append(.pair(latin: pendingLatinVerses, english: english, keepTogether: false))
                    pendingLatinVerses = NSMutableAttributedString()
                } else {
                    rows.append(.pair(latin: NSMutableAttributedString(), english: english, keepTogether: false))
                }
                continue
            }
            if case .unit(_, .verse(_, _, _, nil, _), let alternate, let trailing) = block {
                // A verse without English of its own: gathered until it's clear whether a
                // whole-psalm English block follows.
                if case .unit(_, let unit, _, _) = block {
                    appendUnit(unit, alternateVerse: alternate, trailingSpace: trailing, to: pendingLatinVerses)
                }
                continue
            }
            flushLatinVerses()

            // Beta 5: the grey note under a Roman English text (decision 6 of
            // `docs/Beta_5_plan.md`), in the English column, or under a stacked lesson.
            if case .unit(_, .englishNote(let note), _, _) = block {
                let text = build { text in
                    appendParagraph(
                        NSMutableAttributedString(string: note, attributes: [
                            .font: UIFont.italicSystemFont(ofSize: metrics.bodySize * 0.7), .foregroundColor: chromeColor,
                        ]),
                        to: text, style: paragraphStyle(after: metrics.bodySize * 0.4)
                    )
                }
                if case .pair = rows.last {
                    rows.append(.pair(latin: NSMutableAttributedString(), english: text, keepTogether: false))
                } else {
                    rows.append(.full(text, keepWithNext: false))
                }
                continue
            }

            switch block {
            case .pageHeader:
                rows.append(.full(build { appendHeader(to: $0) }, keepWithNext: false))
            case .sectionStart(let kind):
                sections.append((kind: kind, offset: rows.count))
                rows.append(.full(build { text in
                    appendRule(to: text, width: metrics.separatorWidth, color: textColor, before: metrics.separatorSpacingAbove, after: metrics.separatorSpacing)
                    appendParagraph(
                        NSMutableAttributedString(
                            string: Self.headingText(for: kind),
                            attributes: [.font: fonts.black(metrics.sectionHeadingSize), .foregroundColor: textColor]
                        ),
                        to: text, style: paragraphStyle(after: metrics.bodySize * 0.9)
                    )
                }, keepWithNext: true, mirrored: true))
            case .psalmSeparator:
                rows.append(.full(build { text in
                    appendRule(
                        to: text, width: metrics.separatorWidth * 0.4, color: textColor.withAlphaComponent(0.4),
                        before: metrics.bodySize * 0.5, after: metrics.bodySize * 0.5
                    )
                }, keepWithNext: true, mirrored: true))
            case .unit(_, let unit, let alternate, let trailing):
                let latin = build { appendUnit(unit, alternateVerse: alternate, trailingSpace: trailing, to: $0) }
                guard latin.length > 0 else { continue }
                if case .psalmTitle = unit {
                    rows.append(.full(latin, keepWithNext: true))
                    continue
                }
                guard let english = Self.englishUnit(unit) else {
                    rows.append(.full(latin, keepWithNext: false))
                    continue
                }
                let englishText = build { appendUnit(english, alternateVerse: alternate, trailingSpace: trailing, to: $0) }
                if Self.stacksInPortrait(unit), !landscape {
                    rows.append(.full(latin, keepWithNext: false))
                    rows.append(.full(englishText, keepWithNext: false))
                } else {
                    let keepTogether: Bool
                    if case .versicleResponse = unit { keepTogether = true } else { keepTogether = false }
                    rows.append(.pair(latin: latin, english: englishText, keepTogether: keepTogether))
                }
            }
        }
        flushLatinVerses()
        return ParallelOffice(rows: rows, sectionOffsets: sections)
    }

    /// The unit's English, as a unit of the same kind with the English in its Latin
    /// slots, so `appendUnit` sets it exactly as it sets the Latin; `nil` without English.
    static func englishUnit(_ unit: BreviariumKit.Unit) -> BreviariumKit.Unit? {
        switch unit {
        case .rubric(_, let english): english.map { .rubric($0) }
        case .versicleResponse(_, _, let versicle, let response):
            // A response left in Latin alone (Beta 5: a Dominican responsory's *Glória
            // Patri* with no English response) leaves its English line empty.
            versicle.map { .versicleResponse(versicle: $0, response: response ?? "") }
        case .verse(let reference, _, _, let first, let second): first.map { .verse(reference: reference, firstHalf: $0, secondHalf: second ?? "") }
        case .antiphon(_, let english): english.map { .antiphon($0) }
        case .prose(_, let english): english.map { .prose($0) }
        case .lesson(let paragraph): paragraph.english.map { .lesson(LessonParagraph(lines: $0)) }
        case .psalmTitle, .englishPsalm, .englishNote: nil
        }
    }

    /// Only a Matins lesson is stacked, Latin then English, in portrait: two columns of a
    /// long lesson would be too narrow to read (decided 9 October 2026).
    static func stacksInPortrait(_ unit: BreviariumKit.Unit) -> Bool {
        switch unit {
        case .lesson: true
        default: false
        }
    }

    static func headingText(for kind: BreviariumKit.Section.Kind) -> String {
        switch kind {
        case .introductio: "INTRODUCTIO"
        case .psalmodia: "PSALMODIA"
        case .capitulum: "CAPITULUM"
        case .hymnus: "HYMNUS"
        case .versus: "VERSUS"
        case .canticum: "CANTICUM"
        case .precesFeriales: "PRECES FERIALES"
        case .oratio: "ORATIO"
        case .conclusio: "CONCLUSIO"
        case .lectioBrevis: "LECTIO BREVIS"
        case .antiphonaFinalis: "ANTIPHONA FINALIS"
        case .officiumCapituli: "DE OFFICIO CAPITULI"
        case .regulaVelEvangelium: "REGULA VEL EVANGELIUM"
        case .litaniae: "LITANIÆ"
        case .invitatorium: "INVITATORIUM"
        case .adNocturnum: "AD NOCTURNUM"
        case .nocturnusI: "NOCTURNUS I"
        case .nocturnusII: "NOCTURNUS II"
        case .nocturnusIII: "NOCTURNUS III"
        case .teDeum: "TE DEUM"
        case .martyrologium: "MARTYROLOGIUM"
        case .epistolella: "EPISTOLELLA"
        case .responsoriumBreve: "RESPONSORIUM BREVE"
        case .confessio: "CONFESSIO"
        case .precesDominicales: "PRECES DOMINICALES"
        case .suffragium: "SUFFRAGIUM"
        }
    }

    // MARK: Items 2-6 -- page 1's header

    private func appendHeader(to output: NSMutableAttributedString) {
        // Item 2: the date line, which is also the jump-to-date control.
        appendParagraph(
            NSMutableAttributedString(string: content.dateLine, attributes: [
                .font: UIFont.italicSystemFont(ofSize: metrics.dateLineSize),
                .foregroundColor: rubricColor,
                .link: OfficeLink.jumpToDate,
            ]),
            to: output, style: paragraphStyle(alignment: .right, after: metrics.bodySize * 0.8)
        )

        // Item 3: the day title block. Wrapped lines of the name take the hanging indent.
        let titleBlock = content.day.titleBlock
        if let classisLine = titleBlock.classisLine {
            appendParagraph(
                plain(classisLine, font: fonts.regular(metrics.bodySize)),
                to: output, style: paragraphStyle(after: metrics.bodySize * 0.2)
            )
        }
        appendParagraph(
            plain(titleBlock.nameLine, font: fonts.black(metrics.dayTitleNameSize)),
            to: output,
            style: paragraphStyle(
                headIndent: metrics.hangingIndent,
                after: titleBlock.commemorationLine == nil ? metrics.bodySize * 0.6 : metrics.bodySize * 0.2
            )
        )
        if let commemorationLine = titleBlock.commemorationLine {
            appendParagraph(
                plain(commemorationLine, font: fonts.regular(metrics.bodySize)),
                to: output, style: paragraphStyle(after: metrics.bodySize * 0.6)
            )
        }

        // Item 4: the table-of-contents icon, right-aligned (not under *Menus: Hidden*).
        if showsTableOfContents { appendTableOfContentsIcon(to: output) }

        // Item 5: the hour title, centred.
        appendHourTitle(to: output)
    }

    private func appendTableOfContentsIcon(to output: NSMutableAttributedString) {
        let attachment = TableOfContentsAttachment()
        let configuration = UIImage.SymbolConfiguration(pointSize: metrics.bodySize, weight: .regular)
        attachment.image = UIImage(systemName: "list.bullet", withConfiguration: configuration)?
            .withTintColor(iconColor, renderingMode: .alwaysOriginal)
        // A fixed size and no attachment view: left to size itself, the icon settled only
        // once page 1 was on screen, and the whole hour reflowed under the pages already
        // counted (25 September 2026: None's chapter reference left alone at a page's foot).
        attachment.allowsTextAttachmentView = false
        attachment.bounds = CGRect(origin: .zero, size: attachment.image?.size ?? .zero)
        let icon = NSMutableAttributedString(attributedString: NSAttributedString(attachment: attachment))
        icon.addAttribute(.link, value: OfficeLink.tableOfContents, range: NSRange(location: 0, length: icon.length))
        // `Format.png` measures 12pt from the icon to the hour title (0.8x body gave 21pt).
        appendParagraph(icon, to: output, style: paragraphStyle(alignment: .right, after: metrics.bodySize * 0.33))
    }

    private func appendHourTitle(to output: NSMutableAttributedString) {
        appendParagraph(
            plain(content.hourTitle, font: fonts.regular(metrics.hourTitleSize)),
            to: output, style: paragraphStyle(alignment: .center, after: metrics.bodySize * 0.8)
        )

        // Item 6: the opening rubric, the office's own prelude (Holy Thursday and Good
        // Friday), hidden with rubrics off.
        if showRubrics {
            for unit in content.hour.prelude {
                guard case .rubric(let text, _) = unit else { continue }
                appendParagraph(
                    liturgical(text, font: fonts.italic(metrics.bodySize), color: rubricColor),
                    to: output, style: paragraphStyle(after: metrics.bodySize * 0.4)
                )
            }
        }
    }

    // MARK: Item 9 -- body units

    private func appendUnit(
        _ unit: BreviariumKit.Unit, alternateVerse: Bool, trailingSpace: ContentBlock.TrailingSpace,
        to output: NSMutableAttributedString
    ) {
        let regular = fonts.regular(metrics.bodySize)
        let italic = fonts.italic(metrics.bodySize)
        let gap = trailingGap(trailingSpace)

        switch unit {
        case .rubric(let text, _):
            guard showRubrics else { return }
            appendParagraph(liturgical(text, font: italic, color: rubricColor), to: output, style: paragraphStyle(after: gap))
        case .versicleResponse(let versicle, let response, _, _):
            // A response on its own (a chapter's *Deo grátias*) has an empty versicle.
            // A versicle on its own (the Dominican Easter week's *Hæc dies*, after its
            // *Allelúia*) has an empty response.
            if response.isEmpty {
                appendParagraph(liturgical(versicle, font: regular, color: textColor), to: output, style: paragraphStyle(after: gap))
                return
            }
            if !versicle.isEmpty {
                appendParagraph(liturgical(versicle, font: regular, color: textColor), to: output, style: paragraphStyle())
            }
            appendParagraph(
                liturgical(response, font: italic, color: textColor), to: output,
                style: paragraphStyle(firstLineIndent: metrics.versicleIndent, headIndent: metrics.versicleIndent, after: gap)
            )
        case .verse(_, let firstHalf, let secondHalf, _, _):
            let font = alternateVerse ? italic : regular
            if secondHalf.isEmpty {
                appendParagraph(liturgical(firstHalf, font: font, color: textColor), to: output, style: paragraphStyle(after: gap))
            } else {
                appendParagraph(liturgical(firstHalf, font: font, color: textColor), to: output, style: paragraphStyle())
                appendParagraph(
                    liturgical(secondHalf, font: font, color: textColor), to: output,
                    style: paragraphStyle(firstLineIndent: metrics.versicleIndent, headIndent: metrics.versicleIndent, after: gap)
                )
            }
        case .antiphon(let text, _):
            // Extra room below an antiphon so it doesn't read as part of the psalm that
            // follows -- skipped before a psalm separator, whose own spacing is symmetric.
            let after = trailingSpace == .suppressed ? 0 : metrics.bodySize * 0.5
            appendParagraph(
                liturgical(text, font: fonts.blackItalic(metrics.bodySize), color: textColor),
                to: output, style: paragraphStyle(after: after)
            )
        case .prose(let text, _):
            // A direction on a line of its own, wholly marked by the Kit (Beta 6: a hymn's
            // *Sequens stropha… dicitur flexis genibus*), is set as a rubric, in italic,
            // and left out with rubrics off.
            let wholeRubric = text.first == InlineRubrics.start && text.last == InlineRubrics.end
                && text.filter { $0 == InlineRubrics.start }.count == 1
            if wholeRubric, !showRubrics { return }
            // The Introductio's *Allelúia* takes its response's italic (`ContentBlock`).
            appendParagraph(
                liturgical(text, font: wholeRubric || alternateVerse ? italic : regular, color: textColor), to: output, style: paragraphStyle(after: gap)
            )
        case .lesson(let paragraph):
            // A lesson reads as prose: its verses run on as one paragraph, with a little
            // room before the next paragraph or the *Tu autem*.
            appendParagraph(
                liturgical(paragraph.lines.joined(separator: " "), font: regular, color: textColor),
                to: output, style: paragraphStyle(after: metrics.bodySize * 0.4)
            )
        case .psalmTitle(let text, _):
            appendParagraph(
                liturgical(text, font: italic, color: chromeColor), to: output,
                style: paragraphStyle(after: metrics.bodySize * 0.3)
            )
        case .englishPsalm, .englishNote:
            // English only: laid out with the parallel English (B1-M5, Beta 5).
            break
        }
    }

    /// Extra space below a unit beyond the uniform line pitch (`Metrics.extraLineSpacing`,
    /// which every line already gets).
    private func trailingGap(_ trailingSpace: ContentBlock.TrailingSpace) -> CGFloat {
        switch trailingSpace {
        case .standard, .suppressed: 0
        case .stanzaBreak: metrics.bodySize * 0.6
        }
    }

    // MARK: Building blocks

    private func plain(_ text: String, font: UIFont) -> NSMutableAttributedString {
        NSMutableAttributedString(string: typeface.spelled(text), attributes: [.font: font, .foregroundColor: textColor])
    }

    /// Liturgical text with DO's `+` shown as ✠, and the ✠ and a leading or trailing ‡
    /// (the antiphon/first-verse dagger) in the rubric colour -- they are rubrical
    /// gestures inside otherwise ordinary text.
    private func liturgical(_ raw: String, font: UIFont, color: UIColor) -> NSMutableAttributedString {
        // Inline rubrics (Beta 4): a direction inside the text, *(Fit reverentia)*, is
        // marked by the Kit; it's drawn in rubric red, or left out with rubrics off.
        let marked = typeface.spelled(showRubrics ? raw : InlineRubrics.withoutRubrics(raw))
        var rubricRanges: [NSRange] = []
        var plain = ""
        var rubricStart: Int?
        for character in marked {
            if character == InlineRubrics.start {
                rubricStart = (plain as NSString).length
            } else if character == InlineRubrics.end, let start = rubricStart {
                rubricRanges.append(NSRange(location: start, length: (plain as NSString).length - start))
                rubricStart = nil
            } else {
                plain.append(character)
            }
        }
        // *Dómine, lábia + mea apéries* signs the lips with the small cross, ✙︎, as
        // *Convérte nos ✙︎* at Compline, not with ✠ (decided 2026-12-14). DO marks it
        // `++`, its Gospel sign, and prints a plain +; the Kit keeps DO's text.
        let text = plain
            .replacingOccurrences(of: #"(l[aá]bia) \+ (mea)"#, with: "$1 ✙︎ $2", options: .regularExpression)
            .replacingOccurrences(of: #"(O Lord,) \+ (open)"#, with: "$1 ✙︎ $2", options: .regularExpression)
            .replacingOccurrences(of: "+", with: "✠")
        let result = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        for range in rubricRanges where NSMaxRange(range) <= result.length {
            result.addAttribute(.foregroundColor, value: rubricColor, range: range)
        }
        let nsText = text as NSString
        var searchRange = NSRange(location: 0, length: nsText.length)
        while searchRange.length > 0 {
            // ✠ and DO's ✙︎ (`+++`, the small cross on the lips or breast) are both red.
            let found = nsText.range(of: "[✠✙]", options: .regularExpression, range: searchRange)
            if found.location == NSNotFound { break }
            result.addAttribute(.foregroundColor, value: rubricColor, range: found)
            let next = NSMaxRange(found)
            searchRange = NSRange(location: next, length: nsText.length - next)
        }
        if text.hasPrefix("‡ ") {
            result.addAttribute(.foregroundColor, value: rubricColor, range: NSRange(location: 0, length: 1))
        }
        if text.hasSuffix(" ‡") {
            result.addAttribute(.foregroundColor, value: rubricColor, range: NSRange(location: nsText.length - 1, length: 1))
        }
        return result
    }

    /// The difference between Hoefler Text's line height and the typeface's at the body
    /// size, added to the line spacing so a page holds about as many lines whatever the
    /// font (`docs/1.2_plan.md` §2). It is negative for a font with taller lines (Gentium
    /// Book Plus, IBM Plex Mono), which then take less of the extra spacing; the spacing
    /// never goes below zero, so the tallest keep a slightly looser pitch.
    private var pitchCorrection: CGFloat {
        guard typeface != .serif else { return 0 }
        let hoefler = LiturgicalUIFont(choice: .serif).regular(metrics.bodySize).lineHeight
        return hoefler - fonts.regular(metrics.bodySize).lineHeight
    }

    private func paragraphStyle(
        alignment: NSTextAlignment = .left, firstLineIndent: CGFloat = 0, headIndent: CGFloat = 0,
        before: CGFloat = 0, after: CGFloat = 0, lineSpacing: CGFloat? = nil
    ) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.firstLineHeadIndent = firstLineIndent
        style.headIndent = headIndent
        style.lineSpacing = lineSpacing ?? max(0, metrics.extraLineSpacing + pitchCorrection)
        style.paragraphSpacingBefore = before
        style.paragraphSpacing = after
        style.lineBreakMode = .byWordWrapping
        return style
    }

    /// Appends `text` as one paragraph. The closing line break carries the paragraph's
    /// own attributes, so it never brings in a default font that would change the last
    /// line's height.
    ///
    /// Line breaks *inside* a unit (a hymn stanza's lines, from
    /// `HourAssembler.hymnStanzas`) become U+2028 LINE SEPARATOR first. TextKit starts a
    /// new paragraph at every `\n`, so a stanza with plain `\n`s turned into one paragraph
    /// per line, and the stanza gap (`paragraphSpacing`) landed after every line: hymns
    /// showed as evenly spaced single lines with no visible stanzas (B1-M0; the
    /// regression came in with the TextKit port, `2ef9957`). With line separators the
    /// stanza stays one paragraph: `lineSpacing` gives the normal pitch within it, and
    /// the gap applies once, after its last line.
    private func appendParagraph(_ text: NSMutableAttributedString, to output: NSMutableAttributedString, style: NSParagraphStyle) {
        text.mutableString.replaceOccurrences(
            of: "\n", with: "\u{2028}", options: [], range: NSRange(location: 0, length: text.length)
        )
        let breakAttributes = text.length > 0 ? text.attributes(at: text.length - 1, effectiveRange: nil) : [:]
        var cleanBreakAttributes = breakAttributes
        cleanBreakAttributes.removeValue(forKey: .link)
        cleanBreakAttributes.removeValue(forKey: .attachment)
        text.append(NSAttributedString(string: "\n", attributes: cleanBreakAttributes))
        text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
        output.append(text)
    }

    /// Item 7: a centred horizontal rule (drawn as an image attachment on its own line).
    private func appendRule(to output: NSMutableAttributedString, width: CGFloat, color: UIColor, before: CGFloat, after: CGFloat) {
        let size = CGSize(width: max(1, width), height: 1)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.allowsTextAttachmentView = false
        attachment.bounds = CGRect(origin: .zero, size: size)
        let rule = NSMutableAttributedString(attributedString: NSAttributedString(attachment: attachment))
        rule.addAttribute(.font, value: UIFont.systemFont(ofSize: 1), range: NSRange(location: 0, length: rule.length))
        appendParagraph(rule, to: output, style: paragraphStyle(alignment: .center, before: before, after: after, lineSpacing: 0))
    }
}

/// One row of the parallel layout: full width, or Latin and English side by side.
/// `keepWithNext`: never the last thing on a page (a heading, a psalm title).
/// `keepTogether`: never split across pages (a versicle and its response).
/// `mirrored`: on an iPad's facing pages (1.4), set on the English page as well as the
/// Latin (a section's rule and heading, the rule between psalms); any other full row is
/// on the Latin page alone.
enum ParallelRow {
    case full(NSAttributedString, keepWithNext: Bool, mirrored: Bool = false)
    case pair(latin: NSAttributedString, english: NSAttributedString, keepTogether: Bool)
}

/// The hour typeset for English on: rows, and each section's first row for the table
/// of contents.
struct ParallelOffice {
    let rows: [ParallelRow]
    let sectionOffsets: [(kind: BreviariumKit.Section.Kind, offset: Int)]
}

/// Remembers the last typeset hour so SwiftUI re-renders (a page change, a sheet
/// opening) reuse it instead of typesetting again -- and so the text views keep their
/// reading position, which they only reset when `key` changes.
@MainActor
final class TypesetCache {
    private var key = ""
    private var cached: TypesetOffice?

    func office(for key: String, build: () -> TypesetOffice) -> TypesetOffice {
        if key == self.key, let cached { return cached }
        let office = build()
        self.key = key
        cached = office
        return office
    }
}

/// `TypesetCache` for the parallel layout.
@MainActor
final class ParallelCache {
    private var key = ""
    private var cached: ParallelOffice?

    func office(for key: String, build: () -> ParallelOffice) -> ParallelOffice {
        if key == self.key, let cached { return cached }
        let office = build()
        self.key = key
        cached = office
        return office
    }
}

// MARK: - The galleries' preview (1.2-M3)

extension OfficeTypesetter {
    /// The body size of a gallery tile's text: small enough that the antiphon and the
    /// canticle's first verse fit a tile the size of an app icon's (`docs/1.2_plan.md` §4).
    static let sampleBodySize: CGFloat = 11
    /// A tile, in points: the icon tiles' width, and only as tall as the sample needs in
    /// Hoefler Text, SF Pro and Comic Neue; IBM Plex Mono's wider lines run off the bottom
    /// (the user, 10 October 2026: no blank space under the text).
    static let sampleTileSize = CGSize(width: 160, height: 136)

    /// The Theme and Font galleries' fixed preview (`GallerySample`), set exactly as the
    /// office sets it -- the antiphon in bold italic, the verses alternating regular and
    /// italic, the ✠ in the rubric colour -- on the theme's background, and cut at the
    /// tile's bottom. An image rather than a SwiftUI `Text`, which can't carry the
    /// typesetter's paragraph styles (the indented second half-verse); the drawing stays
    /// in this file, inside the approved UIKit exception (`CLAUDE.md`, Behaviour).
    static func sampleImage(_ units: [BreviariumKit.Unit], typeface: FontChoice, theme: Theme) -> UIImage {
        let content = VespersContent(
            hour: Hour(sections: []),
            day: ContentDay(day: 1, month: 1, year: 2000, titleBlock: TitleBlock(classisLine: nil, nameLine: "", commemorationLine: nil)),
            hourTitle: "", dateLine: "", shortDate: ""
        )
        var metrics = Metrics()
        metrics.scale = sampleBodySize / 19
        let setter = OfficeTypesetter(content: content, metrics: metrics, showRubrics: true, theme: theme, typeface: typeface)
        let text = NSMutableAttributedString()
        var verses = 0
        for unit in units {
            var alternate = false
            if case .verse = unit {
                alternate = verses % 2 == 1
                verses += 1
            }
            setter.appendUnit(unit, alternateVerse: alternate, trailingSpace: .standard, to: text)
        }
        let size = sampleTileSize
        let inset = metrics.margin * 0.75
        return UIGraphicsImageRenderer(size: size).image { context in
            theme.uiBackground.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            text.draw(
                with: CGRect(x: inset, y: inset, width: size.width - 2 * inset, height: size.height - inset),
                options: [.usesLineFragmentOrigin], context: nil
            )
        }
    }
}
