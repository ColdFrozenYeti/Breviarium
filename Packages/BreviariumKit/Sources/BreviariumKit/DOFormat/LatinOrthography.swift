/// Normalises Latin text to the classical I-only orthography `CLAUDE.md` requires
/// (`Iesum`, `eius`, `iudicáre`, `Ierúsalem` — never `Jesum`/`ejus`/`judicáre`/`Jerúsalem`).
///
/// Divinum Officium's own source texts mix J and I spellings inconsistently (they come
/// from different historical printings), so this always normalises J/j -> I/i in Latin
/// text rather than trying to detect which spelling a given file already uses.
///
/// Also ports the one further literal substitution DO's own `spell_var()`
/// (`horascommon.pl:2184-2200`) applies for 1960-family rubrics alongside its `tr/Jj/
/// Ii/`: `s/er eúmdem/er eúndem/g`, a spelling revision from the same rubric reform
/// ("Cum Nostra Hac Aetate") that motivated `HourAssembler`'s own revised
/// Confessor-hymn texts (`checkmtv`, see its doc comment there). Found
/// via a full 2025-2040 content audit: `Prayers.txt`'s own `[Per eumdem]` collect-ending
/// macro body has the traditional "eúmdem" spelling, but DO's real rendering always
/// shows "eúndem" instead — confirmed against the real fixture for 4 January 2025.
/// `spell_var`'s other substitution, `s/H-Iesu/H-Jesu/` (undoing the blanket J->I inside
/// a hymn-tune identifier like `{:H-IesuRedemptorOmnium:}`), is deliberately not
/// ported: this project's own `hymnStanzas` strips that whole `{:...:}` prefix before
/// display, so the identifier's own spelling is never shown to begin with.
///
/// Also strips the mid-verse `†` "flexa" mark some Bea-psalter verses carry directly in
/// their own source text — ports `horasscripts.pl`'s own `s/†\s*//g if $noflexa;`, the
/// unconditional half of the same "Breviarium Romanum style" rule (`Discussion #4504`)
/// that governs the `‡` dagger this project's engine already handles separately and
/// contextually (`HourAssembler`'s own psalm-antiphon dagger rule) — `†`, unlike `‡`,
/// is *always* deleted outright, no context needed. Confirmed real for 4 January 2025:
/// `Psalm110.txt`'s own "110:9 Redemptiónem misit pópulo suo, † státuit..." renders in
/// the real fixture as "...pópulo suo, státuit..." with no `†` anywhere.
///
/// A handful of verses (real example: `Psalm144.txt`'s own "144:19 Voluntátem
/// timéntium se fáciet, ‡ et clamórem eórum áudiet, * et salvábit eos.") also carry a
/// *raw* `‡` directly in their own source text — the other half of the same
/// `Discussion #4504` rule, `s/‡\s+(.*?)\*\s*/* $1/g if $noflexa;`: the dagger *moves*
/// to become the verse's own `*` half-split point, consuming whatever ordinary `*` came
/// later in the same verse. This is the source-text case, distinct from `HourAssembler`'s
/// own *inserted* `‡` (added at render time when an antiphon quotes a whole verse) —
/// by the time that logic runs, any raw `‡` from the source has already been resolved
/// away here, so the two never interact in `BreviariumData`'s own build-time pass.
/// Confirmed real for 18 January 2026: the real fixture reads "144:19 Voluntátem
/// timéntium se fáciet, * et clamórem eórum áudiet, et salvábit eos." — the `*` has
/// moved to where the `‡` was, and the verse's own later `*` is gone.
///
/// **Scoped to a `‡` immediately preceded by `,`/`;`/`:`**, not every `‡` — this
/// same function is *also* reused by `OracleTests` to normalise a real DO fixture
/// (already-rendered output, per `data/SOURCE.md`'s own note) before comparing it
/// against this project's engine, and a *real* fixture can legitimately contain a `‡`
/// from `HourAssembler`'s own insertion (the antiphon-quotes-a-whole-verse case) —
/// unlike a raw source `‡`, that one is never preceded by punctuation, only by a bare
/// verse number (`"132:2 ‡ Sicut…"`). Applying the unscoped substitution there
/// corrupted that separate, correct case — found the same day, comparing a real
/// fixture against this project's own rendering after this fix first shipped too
/// broadly.
public enum LatinOrthography {

    /// Applies J -> I normalisation to a single line of Latin prose.
    ///
    /// Lines that are pure DO reference/macro directives (`@file:section`, `$Name`,
    /// `&Name`) are left untouched, since those are structural identifiers — not
    /// prose — and some of them (e.g. `&Deus_in_adjutorium`) contain a literal `j`
    /// that must survive unchanged to keep matching the identifier BreviariumKit's
    /// resolution engine looks up.
    ///
    /// **An `@file:section:substitution` line's own third (substitution) segment is
    /// an exception**: unlike `path`/`section`, it isn't an identifier — it's a
    /// `s/pattern/replacement/flags` regex (or a line-selector) applied, at render
    /// time, against `section`'s own already-normalised prose (`SectionResolver.
    /// applySubstitutions`). Leaving a `j`-spelled pattern unnormalised here left it
    /// silently unable to match the now-I-spelled target text it was meant to
    /// strip — the whole substitution became an inert no-op. Confirmed real for 7
    /// August 2025 (`Sancti/08-07.txt`'s own `[Ant 1]`, `@Tempora/Pent14-0:Ant
    /// 3:s/, allelúja//`, borrowing an ordinary "time after Pentecost" antiphon and
    /// stripping its trailing seasonal "allelúja" for this non-Paschal feast): the
    /// real fixture's own Magnificat antiphon ends plainly "...adiciéntur vobis."
    /// with no alleluia at all, but this project's engine rendered "...vobis,
    /// allelúia." — the target text's own "allelúja" had already become "allelúia"
    /// by the time the pattern (still reading "allelúja", never normalised) tried to
    /// match it.
    public static func normalizeLine(_ line: String, keepingFlexa: Bool = false) -> String {
        if line.trimmingCharacters(in: .whitespaces).first == "@" {
            return normalizeInclusionLine(line, keepingFlexa: keepingFlexa)
        }
        if isReferenceDirectiveLine(line) {
            return line
        }
        return normalizeProse(line, keepingFlexa: keepingFlexa)
    }

    /// Normalises only the substitution segment of an `@file:section:substitution`
    /// line (see `normalizeLine`'s own doc comment), leaving `@file:section` itself
    /// untouched. A line with no third segment (`@file:section`, no trailing colon)
    /// passes through unchanged, same as before this exception existed.
    private static func normalizeInclusionLine(_ line: String, keepingFlexa: Bool) -> String {
        guard let atIndex = line.firstIndex(of: "@") else { return line }
        let body = line[line.index(after: atIndex)...]
        guard let firstColon = body.firstIndex(of: ":") else { return line }
        guard let secondColon = body[body.index(after: firstColon)...].firstIndex(of: ":") else { return line }
        let afterSecondColon = body.index(after: secondColon)
        return String(line[..<afterSecondColon]) + normalizeProse(String(line[afterSecondColon...]), keepingFlexa: keepingFlexa)
    }

    /// Applies J -> I normalisation to a multi-line block of Latin text, line by line,
    /// preserving reference/macro directive lines untouched (see `normalizeLine`).
    ///
    /// `keepingFlexa` keeps the `†` for the build-time bundle: DO removes it only when it
    /// shows the text (`horasscripts.pl`), after its substitutions, some of which match it
    /// (`TemporaOP/Pasc7-1`'s `s/, †.*/./`); `SectionResolver` removes it as it returns.
    public static func normalize(_ text: String, keepingFlexa: Bool = false) -> String {
        // CRLF-checked-out files (Windows) would otherwise collapse into a single
        // "line": Swift's Character (grapheme cluster) view treats "\r\n" as one
        // Character, so `split(separator: "\n")` never finds a boundary inside it —
        // this only ever surfaces locally on Windows, never on Linux CI.
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { normalizeLine(String($0), keepingFlexa: keepingFlexa) }
            .joined(separator: "\n")
    }

    /// True if this line, trimmed, is entirely a `@`/`$`/`&` reference directive with
    /// no other prose sharing the line — the case that must not be touched.
    static func isReferenceDirectiveLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let first = trimmed.first else { return false }
        return first == "@" || first == "$" || first == "&"
    }

    /// The text as shown: without the `†` flexa mark (`horasscripts.pl`'s `s/†\s*//g`).
    public static func strippingFlexa(_ text: String) -> String {
        guard text.contains("†") else { return text }
        return text.replacingOccurrences(of: #"†\s*"#, with: "", options: .regularExpression)
    }

    private static func normalizeProse(_ text: String, keepingFlexa: Bool = false) -> String {
        var result = String()
        result.reserveCapacity(text.count)
        for character in text {
            switch character {
            case "j": result.append("i")
            case "J": result.append("I")
            default: result.append(character)
            }
        }
        result = result.replacingOccurrences(of: "er eúmdem", with: "er eúndem")
        if !keepingFlexa { result = strippingFlexa(result) }
        // Never across a verse reference: text joined from many verses (a whole DO row, in
        // the oracle audits) must not carry one verse's ‡ to the next verse's asterisk.
        return result.replacingOccurrences(
            of: #"(?<=[,;:])\s+‡\s+((?:(?!\d{1,3}:\d{1,3}\s).)*?)\*\s*"#, with: " * $1", options: .regularExpression
        )
    }
}

extension LatinOrthography {
    /// DO's `spell_var` for every version but the 1960 family (`horascommon.pl:2201-2212`,
    /// applied to the whole Latin page at display, `webdia.pl:688`): *Génitrix* for
    /// *Génetrix* and *quotídie* for *cotídie*. The bundle carries the 1960 spelling
    /// *eúndem* (`normalizeLine`), which DO makes only for 1960, so the 1954 page gets
    /// the sources' *eúmdem* back (no Latin source has "er eúndem" of its own). The I for
    /// J stays: `CLAUDE.md` asks for I in every Latin text.
    public static func divinoAfflatuSpelling(_ text: String) -> String {
        var text = text
        text = text.replacingOccurrences(of: "Génetrix", with: "Génitrix")
        text = text.replacingOccurrences(of: "Genetrí", with: "Genitrí")
        text = text.replacingOccurrences(of: #"\bco(t[ií]d[ií])"#, with: "quo$1", options: .regularExpression)
        text = text.replacingOccurrences(of: "er eúndem", with: "er eúmdem")
        return text
    }
}

extension Unit {
    /// The unit with `transform` applied to its Latin text only.
    func mappingLatin(_ transform: (String) -> String) -> Unit {
        switch self {
        case .rubric(let text, let english): return .rubric(transform(text), english: english)
        case .versicleResponse(let versicle, let response, let versicleEnglish, let responseEnglish):
            return .versicleResponse(
                versicle: transform(versicle), response: transform(response), versicleEnglish: versicleEnglish, responseEnglish: responseEnglish
            )
        case .verse(let reference, let first, let second, let firstEnglish, let secondEnglish):
            return .verse(
                reference: reference, firstHalf: transform(first), secondHalf: transform(second),
                firstHalfEnglish: firstEnglish, secondHalfEnglish: secondEnglish
            )
        case .antiphon(let text, let english): return .antiphon(transform(text), english: english)
        case .prose(let text, let english): return .prose(transform(text), english: english)
        case .psalmTitle(let text, let english): return .psalmTitle(transform(text), english: english)
        case .englishPsalm, .englishNote: return self
        case .lesson(let paragraph):
            return .lesson(LessonParagraph(lines: paragraph.lines.map(transform), english: paragraph.english))
        }
    }
}

extension Hour {
    /// The hour with `transform` applied to all its Latin text.
    func mappingLatin(_ transform: (String) -> String) -> Hour {
        var hour = self
        hour.prelude = hour.prelude.map { $0.mappingLatin(transform) }
        for index in hour.sections.indices {
            hour.sections[index].units = hour.sections[index].units.map { $0.mappingLatin(transform) }
        }
        return hour
    }
}
