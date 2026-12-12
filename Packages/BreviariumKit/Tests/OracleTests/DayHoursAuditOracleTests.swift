import Foundation
import Testing
@testable import BreviariumKit
@testable import BreviariumDataCore

// Beta 2: every day hour against Divinum Officium's bilingual page (`hours/<Hour>/`,
// Vulgate Latin + English, priest off), in both directions and both languages, as the
// Vespers audits do:
// - Latin and English content: every piece we render is on DO's page;
// - Latin and English coverage: nothing but chrome is left of DO's page once ours is
//   removed;
// - pairing: a unit's Latin and English sit in the same DO row;
// - the day title.
// Reported by frequency, so one root cause shows as one line.

/// Our Latin pieces missing from DO's Latin column (J→I-normalised both sides).
func latinContentMisses(hour: Hour, rows: [BilingualRow]) -> [(Section.Kind, String)] {
    let column = collapsedWhitespace(LatinOrthography.normalize(rows.map(\.latin).joined(separator: " ")))
    var misses: [(Section.Kind, String)] = []
    for section in [Section(kind: .introductio, units: hour.prelude)] + hour.sections {
        for unit in section.units {
            for piece in oracleComparisonTexts(unit).map({ collapsedWhitespace(LatinOrthography.normalize($0)) }) where !piece.isEmpty {
                if !column.contains(piece) {
                    misses.append((section.kind, piece))
                    if ProcessInfo.processInfo.environment["BREVIARIUM_DEBUG_MISS"] != nil, let r = column.range(of: String(piece.prefix(12))) {
                        print("MISS piece: \(piece)\nMISS column: \(column[r.lowerBound...].prefix(piece.count + 20))")
                    }
                }
            }
        }
    }
    return misses
}

struct DayHourAuditReport {
    var latinMissing: [String: [String]] = [:]
    var englishMissing: [String: [String]] = [:]
    var uncovered: [String: [String]] = [:]
    var uncoveredLatin: [String: [String]] = [:]
    var mispaired: [String: [String]] = [:]
    var titles: [String: [String]] = [:]
    var failedToAssemble: [String] = []
    var daysChecked = 0

    mutating func add(hour: Hour, rows: [BilingualRow], title: String?, date: String) {
        daysChecked += 1
        for (kind, text) in latinContentMisses(hour: hour, rows: rows) { latinMissing["[\(kind)] \(text.prefix(auditPrefix))", default: []].append(date) }
        let result = englishAudit(hour: hour, rows: rows)
        for (kind, text) in result.missingFromDO { englishMissing["[\(kind)] \(text.prefix(auditPrefix))", default: []].append(date) }
        for text in result.uncovered { uncovered[String(text.prefix(auditPrefix)), default: []].append(date) }
        for text in result.uncoveredLatin { uncoveredLatin[String(text.prefix(auditPrefix)), default: []].append(date) }
        for text in result.mispaired { mispaired[text, default: []].append(date) }
        if let title, let expected = rows.first.flatMap({ fixtureTitle($0.latin) }), collapsedWhitespace(title) != expected {
            titles["DO \(expected) | engine \(collapsedWhitespace(title))", default: []].append(date)
        }
    }

    /// Another report's findings added to this one (a page audited once, then kept).
    mutating func merge(_ other: DayHourAuditReport) {
        func merged(_ mine: inout [String: [String]], _ theirs: [String: [String]]) {
            mine.merge(theirs) { $0 + $1 }
        }
        merged(&latinMissing, other.latinMissing)
        merged(&englishMissing, other.englishMissing)
        merged(&uncovered, other.uncovered)
        merged(&uncoveredLatin, other.uncoveredLatin)
        merged(&mispaired, other.mispaired)
        merged(&titles, other.titles)
        failedToAssemble += other.failedToAssemble
        daysChecked += other.daysChecked
    }

    var text: String {
        func report(_ name: String, _ problems: [String: [String]]) -> String {
            guard !problems.isEmpty else { return "" }
            let dates = Set(problems.values.flatMap { $0 })
            let lines = problems.sorted { $0.value.count > $1.value.count }.prefix(25).map { text, dates in
                "  \(dates.count)x, e.g. \(dates.first!): \(text)"
            }
            // `BREVIARIUM_AUDIT_LIST_DATES=1` names every date, not only an example.
            let all = ProcessInfo.processInfo.environment["BREVIARIUM_AUDIT_LIST_DATES"] == "1"
                ? "\n  dates: " + dates.sorted().joined(separator: " ") : ""
            return "-- \(name): \(problems.count) distinct, on \(dates.count) date(s) --\n" + lines.joined(separator: "\n") + all
        }
        return [
            failedToAssemble.isEmpty ? "" : "-- not assembled: \(failedToAssemble.count), e.g. \(failedToAssemble.prefix(5))",
            report("Latin we render that DO doesn't show", latinMissing),
            report("English we render that DO doesn't show", englishMissing),
            report("DO Latin we don't render", uncoveredLatin),
            report("DO English we don't render", uncovered),
            report("Latin and English in different rows", mispaired),
            report("Day title", titles),
        ].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

/// DO's rows without the Martyrology, a separate "hour" in a later beta (decided
/// 2026-09-24). Its row ends at the Martyrology's own "℟. Deo grátias."; whatever
/// follows in the same row (All Souls' Prime goes on with its own versicle and collect)
/// is kept.
func withoutMartyrology(_ rows: [BilingualRow]) -> [BilingualRow] {
    rows.compactMap { row in
        guard row.latin.contains("Martyrologium") else { return row }
        func after(_ text: String, _ marker: String) -> String {
            guard let range = text.range(of: marker) else { return "" }
            return String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        }
        let latin = after(row.latin, "℟. Deo grátias.")
        let english = after(row.english, "℟. Thanks be to God.")
        return latin.isEmpty && english.isEmpty ? nil : BilingualRow(latin: latin, english: english)
    }
}

/// One hour, one date: assembled as the app assembles it.
func assembleDayHour(
    _ hour: CanonicalHour, day: Int, month: Int, year: Int, priest: Bool, bundle: DataBundle, corpus: OfficeCorpus, english: OfficeCorpus?,
    calendar: SanctoralCalendar, officium: Officium = .diei, rite: Rite = .romanus, editio: Editio = .e1962
) -> (Hour?, String?) {
    let context = ConditionalContextBuilder.build(
        day: day, month: month, year: year, ad: hour.doName, rubrica: rite.doVersion(editio: editio), corpus: corpus, sanctoralCalendar: calendar
    )
    let assembled = HourAssembler(corpus: corpus, context: context, calendar: calendar, englishCorpus: english)
        .assemble(hour, day: day, month: month, year: year, priest: priest, officium: officium)
    let title = LiturgicalCalendarEngine(corpus: corpus, context: context, sanctoralCalendar: calendar)
        .day(for: hour, day: day, month: month, year: year, officium: officium)?.titleBlock.nameLine
    return (assembled, title)
}

/// Every date 2025-2040 (every `BREVIARIUM_AUDIT_STRIDE`th), one hour. Skipped when the
/// hour's fixtures aren't there yet.
@Test(arguments: [CanonicalHour.completorium, .tertia, .sexta, .nona, .prima, .laudes, .matutinum])
func dayHoursFullRangeAudit(hour: CanonicalHour) async throws {
    // `BREVIARIUM_AUDIT_HOURS=Prima,Laudes` runs only those (several processes in parallel).
    if let only = ProcessInfo.processInfo.environment["BREVIARIUM_AUDIT_HOURS"], !only.isEmpty, !only.split(separator: ",").contains(Substring(hour.rawValue)) {
        return
    }
    guard let bundle = RealCorpus.bundle, try await OracleFixture.shared.hourYear(hour: hour, year: 2040) != nil else { return }
    let corpus = bundle.makeLatinCorpus(psalter: .vulgate)
    let english = bundle.makeEnglishCorpus()
    let calendar = bundle.makeSanctoralCalendar()
    let years = auditYears

    var report = DayHourAuditReport()
    for year in years {
        guard let archive = try await OracleFixture.shared.hourYear(hour: hour, year: year) else { continue }
        var (day, month, y) = (1, 1, year)
        var offset = 0
        while y == year {
            let date = String(format: "%04d-%02d-%02d", y, month, day)
            if offset % auditStride == 0, let text = archive["\(year)/\(date)_priestN_bilingual.tsv"] {
                let (assembled, title) = assembleDayHour(
                    hour, day: day, month: month, year: y, priest: false, bundle: bundle, corpus: corpus, english: english, calendar: calendar
                )
                if let assembled {
                    if ProcessInfo.processInfo.environment["BREVIARIUM_AUDIT_TRACE"] != nil { FileHandle.standardError.write(Data("DATE \(date)\n".utf8)) }
                    let rows = withoutMartyrology(OracleFixture.rows(text))
                    report.add(hour: assembled, rows: rows, title: title, date: date)
                } else {
                    report.failedToAssemble.append(date)
                }
            }
            offset += 1
            (day, month, y) = Computus.addDays(1, day: day, month: month, year: y)
        }
    }
    let expectedDays = years.count * 362 / auditStride
    #expect(report.daysChecked > expectedDays, "\(hour): checked \(report.daysChecked)")
    #expect(report.text.isEmpty, "\n\(hour):\n\(report.text)")
}

/// Debugging aid: `BREVIARIUM_DEBUG_HOUR=Tertia BREVIARIUM_DEBUG_DATE=2025-01-02` prints the
/// assembled hour and DO's Latin column for one date. Does nothing otherwise.
@Test func debugOneDayHour() async throws {
    let env = ProcessInfo.processInfo.environment
    guard let hourName = env["BREVIARIUM_DEBUG_HOUR"], let hour = CanonicalHour(rawValue: hourName),
        let date = env["BREVIARIUM_DEBUG_DATE"], let bundle = RealCorpus.bundle
    else { return }
    let parts = date.split(separator: "-").compactMap { Int($0) }
    // `BREVIARIUM_DEBUG_BEA=1` assembles with the Pius XII psalter (no audit against the Vulgate pages).
    let corpus = bundle.makeLatinCorpus(psalter: env["BREVIARIUM_DEBUG_BEA"] == nil ? .vulgate : .pius12)
    // `BREVIARIUM_DEBUG_RITE=op` (Beta 5) assembles the Dominican office and reads `op/` fixtures.
    let rite: Rite = env["BREVIARIUM_DEBUG_RITE"] == "op" ? .dominicanus : .romanus
    // `BREVIARIUM_DEBUG_RITE=da1954` (2.0 Beta 1) assembles the 1954 office and reads `da1954/` fixtures.
    let editio: Editio = env["BREVIARIUM_DEBUG_RITE"] == "da1954" ? .e1954 : .e1962
    let prefix = rite == .dominicanus ? "op/" : editio == .e1954 ? "da1954/" : ""
    let calendar = bundle.makeSanctoralCalendar(rite: rite, editio: editio)
    // `BREVIARIUM_DEBUG_VOTIVE=C12` or `C9` (Beta 4) assembles the votive office and reads its fixtures.
    let votive = env["BREVIARIUM_DEBUG_VOTIVE"] ?? ""
    let officium: Officium = votive == "C12" ? .parvumBMV : votive == "C9" ? .defunctorum : .diei
    // `BREVIARIUM_DEBUG_UNCORRECTED=1` assembles with DO's errors left in (`SectionResolver.correctsDOErrors`).
    let (assembled, title) = SectionResolver.$correctsDOErrors.withValue(env["BREVIARIUM_DEBUG_UNCORRECTED"] == nil) {
        assembleDayHour(
            hour, day: parts[2], month: parts[1], year: parts[0], priest: false, bundle: bundle, corpus: corpus, english: bundle.makeEnglishCorpus(),
            calendar: calendar, officium: officium, rite: rite, editio: editio
        )
    }
    var out = "TITLE: \(title ?? "-")\n"
    let debugContext = ConditionalContextBuilder.build(
        day: parts[2], month: parts[1], year: parts[0], ad: hour.doName, rubrica: rite.doVersion(editio: editio), corpus: corpus, sanctoralCalendar: calendar
    )
    let commemorated = Commemorations(corpus: corpus, context: debugContext, calendar: calendar).laudsCommemorations(day: parts[2], month: parts[1], year: parts[0])
    out += "LAUDS COMMEMORATIONS: \(commemorated.map(\.path))\n"
    // `BREVIARIUM_DEBUG_RESOLVE=path|section` prints one section as the resolver returns it.
    if let spec = env["BREVIARIUM_DEBUG_RESOLVE"]?.split(separator: "|"), spec.count == 2 {
        let resolved = SectionResolver(corpus: corpus, context: debugContext).resolve(path: String(spec[0]), section: String(spec[1]))
        out += "RESOLVE: \(resolved.debugDescription)\n"
        let english = SectionResolver(corpus: bundle.makeEnglishCorpus(), context: debugContext, isEnglish: true).resolve(path: String(spec[0]), section: String(spec[1]))
        out += "RESOLVE EN: \(english.debugDescription)\n"
    }
    for section in assembled?.sections ?? [] {
        out += "## \(section.kind)\n"
        for unit in section.units { out += "  \(unit)\n".prefix(env["BREVIARIUM_DEBUG_FULL"] == nil ? 260 : 4000) + "\n" }
    }
    // `BREVIARIUM_DEBUG_TSV` points at a single rendered page when the year isn't archived yet.
    var page = env["BREVIARIUM_DEBUG_TSV"].flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }
    if page == nil {
        page = try await OracleFixture.shared.hourYear(set: prefix + (votive.isEmpty ? "hours" : "votives/\(votive)"), hour: hour, year: parts[0])?[
            "\(parts[0])/\(date)_priestN_bilingual.tsv"
        ]
    }
    if env["BREVIARIUM_DEBUG_NOAUDIT"] != nil { page = nil }
    if env["BREVIARIUM_DEBUG_PIECES"] != nil, let assembled {
        for section in assembled.sections {
            for unit in section.units {
                print("PIECE \(section.kind) \(String(describing: unit).prefix(60))")
                let pieces = oracleComparisonTexts(unit)
                print("  -> \(pieces.count)")
            }
        }
    }
    if let text = page {
        // `BREVIARIUM_DEBUG_DOEN=1` prints DO's English column instead of its Latin.
        out += "=== DO\n" + OracleFixture.rows(text).map { env["BREVIARIUM_DEBUG_DOEN"] == nil ? String($0.latin.prefix(400)) : $0.english }.joined(separator: "\n")
        if let assembled {
            var report = DayHourAuditReport()
            var (compared, rows) = (assembled, withoutMartyrology(OracleFixture.rows(text)))
            if rite == .dominicanus { (compared, rows) = reconciledEnglish(assembled, rows: rows) }
            report.add(hour: compared, rows: rows, title: title, date: date)
            out += "\n=== AUDIT\n" + (report.text.isEmpty ? "clean" : report.text)
        }
    }
    print(out)
}

/// The out-of-sample year (`holdout/2044-<Hour>.tar.gz`), priest off and on: the same
/// checks as `dayHoursFullRangeAudit` on a year the engine was never tuned against.
@Test(arguments: [CanonicalHour.completorium, .tertia, .sexta, .nona, .prima, .laudes, .matutinum])
func dayHoursFullRangeHoldout2044(hour: CanonicalHour) async throws {
    if let only = ProcessInfo.processInfo.environment["BREVIARIUM_AUDIT_HOURS"], !only.isEmpty, !only.split(separator: ",").contains(Substring(hour.rawValue)) {
        return
    }
    guard let bundle = RealCorpus.bundle, let archive = try await OracleFixture.shared.hourHoldout(hour: hour, year: 2044) else { return }
    let corpus = bundle.makeLatinCorpus(psalter: .vulgate)
    let english = bundle.makeEnglishCorpus()
    let calendar = bundle.makeSanctoralCalendar()

    var report = DayHourAuditReport()
    for priest in [false, true] {
        var (day, month, year) = (1, 1, 2044)
        while year == 2044 {
            let date = String(format: "%04d-%02d-%02d", year, month, day)
            if let text = archive["2044/\(date)_priest\(priest ? "Y" : "N")_bilingual.tsv"] {
                let (assembled, title) = assembleDayHour(
                    hour, day: day, month: month, year: year, priest: priest, bundle: bundle, corpus: corpus, english: english, calendar: calendar
                )
                if let assembled {
                    let rows = withoutMartyrology(OracleFixture.rows(text))
                    report.add(hour: assembled, rows: rows, title: title, date: date + (priest ? " priest" : ""))
                } else {
                    report.failedToAssemble.append(date)
                }
            }
            (day, month, year) = Computus.addDays(1, day: day, month: month, year: year)
        }
    }
    #expect(report.daysChecked == 732, "expected 366 dates twice, checked \(report.daysChecked)")
    #expect(report.text.isEmpty, "\n\(hour) 2044:\n\(report.text)")
}

/// How much of a missed text an audit report quotes: `BREVIARIUM_AUDIT_PREFIX`, 140 by default.
let auditPrefix = Int(ProcessInfo.processInfo.environment["BREVIARIUM_AUDIT_PREFIX"] ?? "") ?? 140

/// The years a full-range audit covers: 2025-2040, or `BREVIARIUM_AUDIT_YEAR=2026`, or
/// `BREVIARIUM_AUDIT_YEARS=2025-2028` (Oracle audits splits Matins across jobs that way).
let auditYears: ClosedRange<Int> = {
    let env = ProcessInfo.processInfo.environment
    if let year = env["BREVIARIUM_AUDIT_YEAR"].flatMap(Int.init) { return year...year }
    if let range = env["BREVIARIUM_AUDIT_YEARS"] {
        let bounds = range.split(separator: "-").compactMap { Int($0) }
        if bounds.count == 2, bounds[0] <= bounds[1] { return bounds[0]...bounds[1] }
    }
    return 2025...2040
}()
