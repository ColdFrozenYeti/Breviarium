import Foundation

/// Resolves a section's full text against a complete `ConditionalContext`: evaluates
/// `[Name] (condition)` header variants to pick a winner, runs
/// `ConditionalLineProcessor` on its body, and follows `@` inclusions and `$` prayer
/// macros recursively. This is the actual render-time entry point the pieces in
/// `ConditionalEvaluator`/`ConditionalGrammar`/`ConditionalLineProcessor` exist to serve.
///
/// `&` script macros (`do-format.md`) resolve too, but only when `macroContext` is
/// supplied — `ScriptMacros` needs day/context-specific facts (`$rank`, `$priest`,
/// `$vespera`...) that live in the office-assembly layer, not in `ConditionalContext`
/// itself, so a resolver used purely for plain section text (no macro context) leaves
/// `&Name` lines untouched, same as an unresolvable `@`/`$` reference.
public struct SectionResolver {
    public var corpus: OfficeCorpus
    public var context: ConditionalContext
    public var macroContext: MacroContext?
    /// True when `corpus` is DO's English tree, never orthography-normalised — a small
    /// number of `ScriptMacros` lookups (`&Deus_in_adjutorium`) need this because the
    /// section name they query differs: `Prayers.txt`'s Latin header is stored
    /// J-to-I-normalised (`"Deus in adiutorium"`), but the English header keeps its own
    /// literal spelling (`"Deus in adjutorium"`, with a `j` — English text is never
    /// touched by that normalisation pass).
    public var isEnglish: Bool
    /// Beta 5: resolving a Gospel that DO loads from the Mass (`lectioE`'s `%missa`), whose
    /// references it looks up in the Mass's tree first (`missaLocation`).
    public var missaContext = false

    /// Where `$Name` macros resolve from (`do-format.md`).
    public static let prayersPath = "Psalterium/Common/Prayers.txt"

    /// A `$`-line can carry one of two special sigil prefixes instead of naming a
    /// `Prayers.txt` entry directly, each dispatching to its own separate file
    /// (`webdia.pl`'s `expand()`: `$rubrica ` -> `rubric()` -> `Rubricae.txt`, `$Preces `
    /// -> `prex()` -> `Preces.txt` — distinct hashes from `prayer()`'s `Prayers.txt`,
    /// confirmed while tracing why `Preces.txt`'s own `[Preces feriales Vespera]`
    /// section body literally names itself (`$Preces feriales Vespera`) without
    /// recursing: it isn't a `$Name` self-reference at all, it's this sigil resolving
    /// to a completely different file).
    private static let sigilPaths: [(prefix: String, path: String)] = [
        ("rubrica ", "Psalterium/Common/Rubricae.txt"),
        ("Preces ", "Psalterium/Special/Preces.txt"),
    ]

    /// Beta 5 (decided 1 October 2026): the Dominican office corrects DO's data errors where
    /// the intended text is certain, and shows nothing where DO prints an error. The oracle
    /// audit turns this off to prove that a page differs from DO only by such a correction
    /// (`docs/rubrics-op1962.md` §8).
    @TaskLocal public static var correctsDOErrors = true

    /// Beta 5: while set, the Latin lines a Dominican substitution changes the wording of
    /// (`DominicanEnglish`), so the Roman English shown for them carries the grey note.
    @TaskLocal public static var alterations: DominicanAlterations?

    /// 2.1: while set, each hymn read with *Hymni antiqui* on is noted with its revised text
    /// (`OldHymnEnglish`).
    @TaskLocal public static var oldHymns: OldHymnTexts?

    /// Matches `setupstring()`'s own nesting cap (`SetupString.pl:698`: `$iiij++ > 6`).
    private static let maxInclusionDepth = 6

    public init(corpus: OfficeCorpus, context: ConditionalContext, macroContext: MacroContext? = nil, isEnglish: Bool = false) {
        self.corpus = corpus
        self.context = context
        self.macroContext = macroContext
        self.isEnglish = isEnglish
    }

    /// Resolves one section to its final text.
    public func resolve(path: String, section: String) -> String {
        let requested = section
        let section = oldHymnSection(path: path, section: section)
        // `horas.pl:117`: a line ending in `~` runs on into the next one as DO shows it
        // (Pent13-0's `[Ant 2]`, "Cum transíret ~" / "Iesus * quoddam castéllum…",
        // with a rubric-conditional alternative between them).
        var text = shown(resolveSection(path: path, section: section, depth: 0))
        if fillsOldHymnGaps, !isEnglish, OldHymnBook.covers(path: path, section: requested) {
            if let printed = OldHymnBook.hymn(path: path, section: requested) {
                text = printed.replacing.reduce(shown(resolveSection(path: printed.path, section: printed.section, depth: 0))) {
                    $0.replacingOccurrences(of: $1.0, with: $1.1)
                }
            }
            text = OldHymnBook.corrected(text)
        }
        if let hymns = Self.oldHymns { record(hymns, text: text, path: path, section: requested) }
        guard text.contains("~") else { return text }
        // The next line's own "r." (first letter red, `horas.pl:178`) goes before the
        // merge: Preces' "Orémus pro Pontífice nostro~" / "r. N.".
        return text.replacingOccurrences(of: #"[ \t]*~[ \t]*\n[ \t]*(?:r\.[ \t]*)?"#, with: " ", options: .regularExpression)
    }

    /// Notes a hymn's older text beside its revised one, for the English (`OldHymnEnglish`).
    private func record(_ hymns: OldHymnTexts, text: String, path: String, section: String) {
        guard section.contains("Hymnus") || section == "Doxology" || path.hasSuffix("Commune/C12") else { return }
        var revised = self
        revised.context.hymniAntiqui = false
        hymns.record(old: text, revised: revised.shown(revised.resolveSection(path: path, section: section, depth: 0)), isEnglish: isEnglish)
    }

    /// Whether `path` actually resolves `section` under the current `context` — not just
    /// whether a raw section by that name is present on disk at all, which real files
    /// often have with every one of its variants gated to a *different* rubric (e.g.
    /// `Sancti/09-14.txt`'s own `[Ant Vespera] (rubrica cisterciensis)`, the Holy Cross's
    /// only variant of that section, present in the file but never true under Rubrics
    /// 1960). Checking raw presence alone made a caller like `HourAssembler`'s Commune
    /// fallback (`resolvedLocation`, and `assemblePsalmodia`'s own inline `location`)
    /// conclude the office already defines the section itself and skip the fallback
    /// entirely -- the office's own lookup then found no true-conditioned variant either
    /// and printed the `"<path>:<section> is missing!"` placeholder verbatim into
    /// rendered content. Found via a full sweep across 2025-2040
    /// (`OracleTests.vespersAssemblesWithoutPlaceholderTextAcrossTheFullOracleRange`)
    /// turning up ~260 instances across a dozen distinct
    /// files, every single one this exact shape: a rubric-gated-only section with no
    /// plain fallback variant of its own. `winningVariant` already has the correct,
    /// already-tested condition-matching logic (`resolve()` itself is built on it) --
    /// this was simply the one caller not consulting it.
    /// One `$Name` or `&Name` line as DO expands it (a prayer, a rubric, a script
    /// macro); any other line as it is. Beta 3: Matins emits these line by line
    /// (`$Pater noster Et`, `$rubrica Pater secreto`, `$Jube domne`).
    public func expandMacroLine(_ line: String) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.first == "$" { return shown(resolvePrayerMacroLine(String(trimmed.dropFirst()), depth: 0)) }
        if trimmed.first == "&", let macroContext,
            let resolved = ScriptMacros.resolve(String(trimmed.dropFirst()), context: macroContext, resolver: self, isEnglish: isEnglish)
        {
            return shown(resolved)
        }
        return line
    }

    public func sectionExists(path: String, section: String) -> Bool {
        winningVariant(path: path, section: oldHymnSection(path: path, section: section)) != nil
    }

    /// `specials.pl:520-530`, `tryoldhymn`: in the Dominican rite (as in the Monastic and
    /// 1570 ones), and in the Roman one with *Hymni antiqui* on (`$oldhymns`), a hymn is read from the older text, `Hymnus… ` with an `M` after its
    /// first word (`HymnusM Vespera`), when the file has one.
    func oldHymnSection(path: String, section: String) -> String {
        // `$name1 =~ s/Hymnus\S*/$&M/`: the first word starting "Hymnus", wherever it is
        // (Matins' psalter hymn is `Day0 Hymnus` → `Day0 HymnusM`, *Víribus totis*).
        guard context.readsOldHymns, let word = section.firstMatch(of: /Hymnus\S*/) else { return section }
        // `[Hymnus1 …]`, the Confessors' *Hac die lætus*, has its own English, but no English
        // `Hymnus1M`: DO falls back on the Latin one's reference and loses that English.
        if isEnglish, fillsOldHymnGaps, word.output == "Hymnus1" { return section }
        if fillsOldHymnGaps, OldHymnBook.keepsPresentHymn(path: path, section: section) { return section }
        let old = section.replacingCharacters(in: word.range, with: String(word.output) + "M")
        return winningVariant(path: path, section: old) != nil ? old : section
    }

    /// Whether the Roman office fills the places where DO's option keeps the revised hymn
    /// although its own files have the older one (`docs/hymni-antiqui.md` §3). Off with
    /// `correctsDOErrors`, for the audit; never in the Dominican office, which is DO's.
    private var fillsOldHymnGaps: Bool { context.hymniAntiqui && context.rite == .romanus && Self.correctsDOErrors }

    /// The section an `@` line without substitutions names, in its older form when the hymn
    /// is included from a section that has none itself: Epiphany week's Matins
    /// (`@Sancti/01-06:Hymnus Vespera`) gives *Hostis Heródes*, the Little Office's hours
    /// (`@:Hymnus minor`) *Meménto salútis Auctor*. An older section names the revised one on
    /// purpose (`@:Hymnus Vespera`, unchanged), so nothing is swapped inside it.
    private func includedOldHymn(path: String, section: String, callerSection: String?) -> String {
        guard fillsOldHymnGaps, let callerSection, callerSection.range(of: #"Hymnus\d?M"#, options: .regularExpression) == nil else { return section }
        return oldHymnSection(path: path, section: section)
    }

    /// Follows `path`'s `baseFile` chain to the first file (possibly `path` itself)
    /// that actually defines `section` at all — needed before `winningVariant` can pick
    /// among that file's own conditioned variants. Real example: `Commune/C7a.txt`
    /// (a Commune sub-variant carrying only its own Mass-proper overrides) has no
    /// `[Ant Vespera]`/`[Hymnus Vespera]` of its own, leaning on its own preamble's
    /// `@Commune/C7` reference for those — confirmed as a real, previously-missing gap
    /// via S. Elisabeth Viduæ's real Vespers (19 November), whose `[Rank]` names
    /// exactly this Commune (`"vide C7a"`).
    ///
    /// **A conditionally-gated preamble inclusion is skipped when its condition holds**
    /// (`BaseFileReference.condition`, evaluated here — the one place this project ever
    /// evaluates a "preamble" condition, since `RawSectionParser` deliberately never
    /// does). Confirmed real for `Tempora/Pasc6-5.txt`/`Pasc6-6.txt` (the Friday/Saturday
    /// within the week after Ascension): their own preamble is `@Tempora/Pasc6-0`
    /// immediately followed by `(sed rubrica 196 aut rubrica cisterciensis omittitur)`
    /// — under 1960 rubrics that condition holds, so the base inclusion is *omitted*,
    /// and resolution should instead fall through to each section's own ordinary
    /// Commune-reference chain (`Pasc6-5`'s own `[Rank]` names `"ex Tempora/Pasc5-4"`,
    /// Ascension's own file). Evaluated by running the two-line preamble snippet
    /// through the exact same `ConditionalLineProcessor` every section body already
    /// uses, rather than re-deriving "what does an omittitur scope phrase mean" as new
    /// logic here — a real fixture confirmed this project's own engine was instead
    /// always following the unconditioned base file, wrongly rendering Sunday-after-
    /// Ascension's own Capitulum/Versum ("1 Petri 4:7-8" / "Dóminus in cælo...") on both
    /// of these dates every year instead of Ascension's own ("Act. 1:1-2" / "Ascéndit
    /// Deus in iubilatióne..." — confirmed against the real fixture for 22 May 2026).
    private func resolvingBaseChain(from path: String, section: String, depth: Int = 0) -> String {
        guard depth < Self.maxInclusionDepth else { return path }
        let own = corpus.rawSections(path: path, name: section)
        // Before 1955, a section whose every variant is another edition's leaves the base
        // file's (`setupstring` merges the base first): the vigil of Pentecost's
        // `[Capitulum Laudes] (rubrica 1960)` leaves `Tempora/Pasc6-0`'s *1 Petri 4:7-8*
        // (23 May 2026). 1962 is left as it was.
        if context.editio == .e1954, !own.isEmpty, corpus.baseFile(path: path).map({ Self.baseFileApplies($0, context: context) }) == true,
            !own.contains(where: { $0.condition.isEmpty || ConditionalEvaluator.evaluate($0.condition, context: context) })
        {
            return resolvingBaseChain(from: corpus.baseFile(path: path)!.file, section: section, depth: depth + 1)
        }
        if !own.isEmpty { return path }
        guard let base = corpus.baseFile(path: path), Self.baseFileApplies(base, context: context) else {
            // `checklatinfile` (`SetupString.pl:824-844`): a Monastic or Dominican file the
            // bundle doesn't have falls back to the Roman one. `Tempora/Pent06-1`'s
            // `@TemporaM/Pent01-3:Responsory2` reads `Tempora/Pent01-3`.
            // Only for a file that is missing, not for a section missing from a file that
            // exists: `TemporaOP/Pasc3-1` has no `[Officium]`, and DO doesn't read the Roman
            // file's ("De VI die infra Octavam S. Ioseph", 27 April 2026).
            if depth == 0, !corpus.fileExists(path: path), let match = path.firstMatch(of: /^(Sancti|Tempora|Commune)(?:M|OP)\//) {
                let roman = String(match.1) + "/" + path[match.range.upperBound...]
                if !corpus.rawSections(path: roman, name: section).isEmpty || corpus.baseFile(path: roman) != nil {
                    return resolvingBaseChain(from: roman, section: section, depth: depth + 1)
                }
            }
            return path
        }
        return resolvingBaseChain(from: base.file, section: section, depth: depth + 1)
    }

    /// `SetupString.pl:556-626`: where DO reads a file named in the Mass's context. A
    /// numbered Common (`C4b`) always comes from the office's tree; any other file from the
    /// Mass's when it is there. A translation the Mass's tree lacks is layered over the
    /// Latin Mass file (its whole-file reference included: `Sancti/05-11r`'s
    /// `@Sancti/05-01`, 11 May), so the Mass's tree still wins when its Latin exists. Only
    /// a file the Mass's tree has in no language is read from the office's. The Common
    /// C10a's `@Tempora/Adv3-3` is the Ember Wednesday Mass's Gospel (25 March); C4b's
    /// `@Commune/Coronatio` is the Mass Common's, whose English the office's tree lacks
    /// (29 June).
    public func missaLocation(_ path: String) -> String {
        let bare = path.hasPrefix("missa/") ? String(path.dropFirst("missa/".count)) : path
        if bare.range(of: #"C\d"#, options: .regularExpression) != nil { return bare }
        return corpus.fileExists(path: "missa/" + bare) ? "missa/" + bare : bare
    }

    private static func baseFileApplies(_ base: BaseFileReference, context: ConditionalContext) -> Bool {
        guard !base.condition.isEmpty else { return true }
        let resolved = ConditionalLineProcessor.resolve(lines: ["@\(base.file)", base.condition], context: context)
        return resolved.contains { $0.hasPrefix("@") }
    }

    /// The `[Rank]` field with its title auto-filled from `[Officium]`'s resolved text --
    /// mirrors `SetupString.pl`'s own safeguard substitution (`$sections{'Rank'} =~
    /// s/^.*?;;/$sections{'Officium'};;/;`, applied only `if (exists($sections{'Officium'}))`),
    /// documented but not previously wired up in `do-format.md`'s `[Rank]` field section.
    /// Without this, `OfficeRank.title` reads whatever the file's own `[Rank]` line
    /// literally starts with -- empty for nearly every real Tempora/Sancti file, since
    /// DO leaves that leading field blank on disk specifically so this substitution fills
    /// it in at load time. Every title-based rubric check (the RG15 Immaculate Conception
    /// exception, the Feria/Sabbato/Vigilia/octave exclusions in `Concurrence` and
    /// `Commemorations`) depends on callers using this instead of a raw `resolve(path:
    /// section: "Rank")`.
    public func resolveRank(path: String, depth: Int = 0) -> String {
        // `SetupString.pl:708-711`: a file's sections are built whole, its `[Officium]`
        // written into its `[Rank]`, before another file includes them. So a `[Rank]`
        // that is only `@Other/File` (the Dominican `TemporaOP/Pasc0-3`'s
        // `@Tempora/Pasc0-3`) brings that file's title, unless this file names its own.
        if depth < Self.maxInclusionDepth, !sectionExists(path: path, section: "Officium"),
            let variant = winningVariant(path: path, section: "Rank"),
            let only = variant.body.first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }),
            variant.body.filter({ !$0.trimmingCharacters(in: .whitespaces).isEmpty }).count == 1,
            let match = only.trimmingCharacters(in: .whitespaces).wholeMatch(of: /@([^:\s]+)(?::Rank)?/)
        {
            return resolveRank(path: String(match.1), depth: depth + 1)
        }
        let rank = resolve(path: path, section: "Rank")
        // The real Perl's own `if (exists($sections{'Officium'}))` reads an
        // already-chain-resolved section hash, so a pure `@`-inclusion redirect file
        // (real example: `Tempora/Quad6-4r.txt`, Holy Thursday's own redirect target,
        // whose entire content is the single line `@Tempora/Quad6-4`) counts as having
        // `[Officium]` there too, inherited from the base file. The literal,
        // non-chain-aware `corpus.rawSections(path:name:)` this used before missed
        // exactly that case, leaving such a file's own `OfficeRank.title` empty even
        // though its `[Rank]` field's numeric/degree parts resolved correctly via the
        // same chain — `sectionExists` is this project's own chain-aware equivalent,
        // already used everywhere else for exactly this kind of check. Confirmed real
        // for 16 April 2025 (Holy Wednesday): an empty-titled commemoration candidate
        // for `Tempora/Quad6-4r` slipped past `Commemorations`' own title-based
        // exclusions (which all match against `.title`), wrongly commemorating Holy
        // Thursday's Institution of the Eucharist at Holy Wednesday's own Vespers.
        guard sectionExists(path: path, section: "Officium"), let separator = rank.range(of: ";;") else { return rank }
        var officium = resolve(path: path, section: "Officium")
        while let last = officium.last, last.isWhitespace { officium.removeLast() }
        return officium + rank[separator.lowerBound...]
    }

    /// Resolves psalm/canticle verse text specifically — reads the winning `[Name]
    /// (condition)` variant's raw body **without** running it through
    /// `ConditionalLineProcessor` first. Confirmed necessary against real data: DO
    /// itself never applies `process_conditional_lines` to psalm/canticle files at all
    /// (`horasscripts.pl:552`: `do_read(checkfile(...))`, a plain raw read that bypasses
    /// `setupstring_parse_file`/`process_conditional_lines` entirely), because verse
    /// text is static and unconditional. Running it through inline-conditional
    /// resolution anyway is actively harmful: a psalm/canticle file's own leading
    /// `"(Title * Source)"` comment line (real example: `Psalm232.txt`'s `"(Canticum B.
    /// Mariæ Virginis * Luc. 1:46-55)"`) gets misparsed by `ConditionalLineProcessor` as
    /// a `(condition)` clause — its garbage "condition" text evaluates false, and the
    /// grammar's default forward scope for an unrecognised clause (`.line`) silently
    /// swallows the very next line, which is the psalm's own first verse. Confirmed
    /// against the real fixture for 16 September 2026: the Magnificat's own `"1:46"`
    /// was missing entirely — a *missing* unit, which no earlier oracle test could have
    /// caught (only a *wrong* one fails the existing `.contains()`-based comparison).
    /// `Psalm.parseVerses`'s own existing "skip a leading `(...)` title line" logic
    /// (checking each line's reference starts with a digit) is already exactly what's
    /// needed once the input is the plain raw body — no further change needed there.
    public func resolvePsalmText(path: String, section: String) -> String {
        guard let winner = winningVariant(path: path, section: section) else {
            return "\(path):\(section) is missing!"
        }
        return shown(resolveInclusionsAndMacros(in: winner.body.joined(separator: "\n"), depth: 0))
    }

    /// The Latin text as DO shows it, without the `†` flexa the bundle keeps for DO's
    /// substitutions (`LatinOrthography.normalize(_:keepingFlexa:)`). DO's English keeps
    /// its own (*The Lord caused a deep sleep… ribs. † And the rib…*, 3 February).
    private func shown(_ text: String) -> String {
        isEnglish ? text : LatinOrthography.strippingFlexa(text)
    }

    // MARK: - Section resolution

    private func resolveSection(path: String, section: String, depth: Int) -> String {
        guard let winner = winningVariant(path: path, section: section) else {
            // Mirrors get_loadtime_inclusion's own message. The Dominican office shows nothing
            // instead (decided 1 October 2026): a few of DO's Dominican references name a section
            // that doesn't exist, and the app never shows an error or a guessed text
            // (`docs/rubrics-op1962.md` §8; St Agnes's Matins, 21 January).
            return context.rite == .dominicanus && Self.correctsDOErrors ? "" : "\(path):\(section) is missing!"
        }
        let lines = ConditionalLineProcessor.resolve(lines: winner.body, context: context)
        let text = lines.joined(separator: "\n")
        return resolveInclusionsAndMacros(in: text, depth: depth, callerPath: path, callerSection: section)
    }

    /// Picks the winning `[Name] (condition)` variant: the *last* one (in file order)
    /// whose condition is empty or holds against `context` — mirroring
    /// `setupstring_parse_file`'s hash-overwrite semantics (`SetupString.pl:340-348`),
    /// where each new true-conditioned header replaces the previous entry for that key.
    /// The winning variant's body, unresolved (`@` references still in place): for a
    /// caller that needs to read a reference itself, as `getrefs` does.
    public func unresolvedBody(path: String, section: String) -> [String]? {
        winningVariant(path: path, section: section)?.body.map(shown)
    }

    private func winningVariant(path: String, section: String) -> RawSection? {
        let resolvedPath = resolvingBaseChain(from: path, section: section)
        var winner: RawSection?
        for candidate in corpus.rawSections(path: resolvedPath, name: section) {
            if candidate.condition.isEmpty || ConditionalEvaluator.evaluate(candidate.condition, context: context) {
                winner = candidate
            }
        }
        if Self.correctsDOErrors, var corrected = winner {
            let corrections = (Self.doTextCorrections + (isEnglish ? Self.doEnglishTextCorrections : []))
                .filter { $0.path == resolvedPath && $0.section == section }
            if !corrections.isEmpty {
                corrected.body = corrected.body.map { line in
                    corrections.reduce(line) { $0.replacingOccurrences(of: $1.wrong, with: $1.right) }
                }
                winner = corrected
            }
        }
        return winner
    }

    /// DO data errors corrected where the intended text is certain (decided 1 October 2026;
    /// `docs/rubrics-op1962.md` §8), as (file, section, wrong text, corrected text). With
    /// `correctsDOErrors` off the text is DO's, which the Dominican audit checks.
    static let doTextCorrections: [(path: String, section: String, wrong: String, right: String)] = [
        // Ash Wednesday's first lesson: a colon short, so "1-4" reads as a section name and DO
        // prints "Tempora/Quadp3-3:1-4 is missing!". Lines 1-4 of the same lesson are meant.
        ("TemporaOP/Quadp3-3", "Lectio1", "@Tempora/Quadp3-3:1-4", "@Tempora/Quadp3-3:Lectio1:1-4"),
        // A widow's invitatory, "sancæ" for *sanctæ* (21 August).
        ("CommuneOP/C7a", "Invit", "sancæ", "sanctæ"),
        // First Vespers of holy women: the antiphon already ends with a full stop, and the
        // substitution adds another (St Agnes, "ad núptias.."). In Paschaltide the Cistercian
        // Matins it is taken from has *Allelúia* only, so DO shows no antiphon.
        ("CommuneOP/C6", "Ant Vespera", "@CommuneCist/C6:Ant Matutinum:11 s/;;.*/.;;", "Veniénte sponso, * prudens Virgo præparáta introívit cum eo ad núptias.;;"),
        ("CommuneOP/C7", "Ant Vespera", "s/;;.*/.;;", "s/;;.*/;;"),
        ("CommuneOP/C7a", "Ant Vespera", "s/;;.*/.;;", "s/;;.*/;;"),
        // The Exaltation of the Cross, Matins: the antiphon of Psalm 23 is the ferial
        // suffrage's antiphon (*Per signum Crucis*, which `s/Ant. //` is written for), one
        // line above the `_` DO reads, so DO shows an empty antiphon; and a respond's colon
        // ends the antiphon of Psalm 20 (14 September).
        ("SanctiOP/09-14", "Ant Matutinum", "Suffragium Feriale:3 ", "Suffragium Feriale:2 "),
        ("SanctiOP/09-14", "Ant Matutinum", "Responsory6:1 s/R. // s/$/;;20/", "Responsory6:1 s/R. // s/:\\s*$/.;;20/"),
        // A ferial second lesson after Pentecost: the substitution's closing slash is
        // missing, so DO drops the lesson's reference, *1 Reg 14:11-14* (8 July 2025).
        ("TemporaOP/Pent04-2", "Lectio2", "s/12-15/11-14", "s/12-15/11-14/"),
        // The Dominican Marian blessings (2 February, Saturdays), accented as every other.
        ("Psalterium/Benedictions", "Nocturn 1", "intercédát", "intercédat"),
        ("Psalterium/Benedictions", "Nocturn 3", "Ad societâtem civium", "Ad societátem cívium"),
        // St Dominic's Benedictus antiphon: DO's `<sp>'ae</sp>` markup for *ǽ*, which it
        // shows as "pr'aemium" (4 August).
        ("SanctiOP/08-04", "Ant 2", "pr<sp>'ae</sp>mium", "prǽmium"),
        // The Triduum's Lauds: the Roman section's last newline, turned into `_`, stays at
        // the end of the fifth antiphon, which DO shows as "portávit. ." (2-4 April 2026).
        ("TemporaOP/Quad6-4", "Ant Laudes", " s/$/;;148/", " s/_?$/;;148/"),
        ("TemporaOP/Quad6-5", "Ant Laudes", " s/$/;;148/s", " s/_?$/;;148/s"),
        ("TemporaOP/Quad6-6", "Ant Laudes", " s/$/;;148/", " s/_?$/;;148/"),
    ]

    /// The same, read only for the English column: a substitution the Order writes for its
    /// Latin, which DO runs on the Roman English too and garbles it.
    static let doEnglishTextCorrections: [(path: String, section: String, wrong: String, right: String)] = [
        // The Third Sunday of Lent's Benedictus antiphon: the Order's Latin drops *Iesus*
        // (`s/ Je.us//`), DO's English "When had cast out the devil".
        ("TemporaOP/Quad3-0", "Ant 2", "@Tempora/Quad3-0:Ant Prima:s/ Ie.us//", "@Tempora/Quad3-0:Ant Prima"),
    ]

    // MARK: - `@` inclusion and `$` prayer macro resolution

    /// Processes a resolved section's text line by line: a line that is itself a `@`
    /// inclusion directive (already fully qualified by `RawSectionParser`) or a `$Name`
    /// prayer macro gets replaced by its resolved text; everything else passes through.
    /// `SetupString.pl:519-527`, `get_loadtime_inclusion`: in Paschaltide an `@` into
    /// the Commons of Apostles and Martyrs (`C1`-`C3`) reads their Paschal form
    /// (`C3` -> `C3p`, `C3a` -> `C3ap`), except from inside those Commons and for a hymn,
    /// collect, lesson or versicle. 9 June 2038: Ss. Primus and Felician's `[Ant 2]`,
    /// `@Commune/C3`, is "Fíliæ Ierúsalem…" at Lauds.
    private func paschalInclusionPath(_ path: String, section: String, callerPath: String?) -> String {
        guard context.tempore.range(of: "Pasch|Ascensionis|Pentecostes", options: .regularExpression) != nil,
            let callerPath, callerPath.range(of: "C[123]", options: .regularExpression) == nil,
            section.range(of: "Hymnus|Oratio|Lectio|Secreta|Postcommunio|Versum", options: [.regularExpression, .caseInsensitive]) == nil,
            let match = path.firstMatch(of: /(C[123][abcd]*)$/)
        else { return path }
        let paschal = path.replacingCharacters(in: match.range, with: match.1 + "p")
        return sectionExists(path: paschal, section: section) ? paschal : path
    }

    private func resolveInclusionsAndMacros(in text: String, depth: Int, callerPath: String? = nil, callerSection: String? = nil) -> String {
        guard depth < Self.maxInclusionDepth else {
            return "Cannot resolve too deeply nested references"
        }

        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        var resolvedLines: [String] = []
        resolvedLines.reserveCapacity(lines.count)

        for line in lines {
            if line.first == "@", let inclusion = parseInclusion(line) {
                // As for `$` lines below: the header may carry the I spelling.
                var section = inclusion.section
                var path = paschalInclusionPath(inclusion.path, section: section, callerPath: callerPath)
                if missaContext { path = missaLocation(path) }
                if !sectionExists(path: path, section: section) {
                    let iSpelling = section.replacingOccurrences(of: "j", with: "i").replacingOccurrences(of: "J", with: "I")
                    if sectionExists(path: path, section: iSpelling) { section = iSpelling }
                }
                // DO applies an inclusion's substitutions to the section's own text, its
                // `@` lines still unresolved (`get_loadtime_inclusion` reads the cached,
                // unresolved file), and resolves them afterwards. The Rosary's Matins
                // hymn, `@Sancti/10-07:Hymnus Vespera:s/\@Psalterium.*//s`, drops the
                // doxology that way.
                if let subs = inclusion.substitutions, let winner = winningVariant(path: path, section: section) {
                    var raw = ConditionalLineProcessor.resolve(lines: winner.body, context: context).joined(separator: "\n")
                    // Beta 5, a DO data error corrected (decided 1 October 2026,
                    // `docs/rubrics-op1962.md` §8): the Dominican Apostles' `[Ant Vespera 3]` is
                    // `@:Ant Laudes:1 s/$/;;109;…/` on a section that is itself only a reference
                    // (`@:Ant Vespera`), so DO substitutes into the reference and prints
                    // "Commune/C1:Ant Vespera". The reference is resolved first here, giving the
                    // intended *Hoc est præcéptum meum* (St Matthias, 24 February 2026).
                    let meaningful = raw.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                    if context.rite == .dominicanus, Self.correctsDOErrors, meaningful.count == 1, meaningful[0].hasPrefix("@") {
                        raw = resolveInclusionsAndMacros(in: raw, depth: depth + 1, callerPath: path)
                    }
                    var substituted = applySubstitutions(subs, to: raw)
                    // The section's final newline stands for the `@` line's own (DO's inclusion
                    // regex eats it, `SetupString.pl:305-312`): Easter's invitatory,
                    // `s/\.$/, *~/`, then runs on into the next line.
                    while substituted.hasSuffix("\n") { substituted.removeLast() }
                    resolvedLines.append(resolveInclusionsAndMacros(in: substituted, depth: depth + 1, callerPath: path))
                } else {
                    let included = inclusion.substitutions == nil ? includedOldHymn(path: path, section: section, callerSection: callerSection) : section
                    resolvedLines.append(resolveSection(path: path, section: included, depth: depth + 1))
                }
            } else if line.first == "$" {
                // DO's `expand` trims the line first (`webdia.pl`, `s/\s+$//`): the English
                // `Sancti/02-24` ends its collect with `$Per Dominum ` (trailing space),
                // which must still expand.
                resolvedLines.append(resolvePrayerMacroLine(String(line.dropFirst()).trimmingCharacters(in: .whitespaces), depth: depth))
            } else if line.first == "&", let macroContext,
                let resolved = ScriptMacros.resolve(
                    String(line.dropFirst()).trimmingCharacters(in: .whitespaces), context: macroContext, resolver: self, isEnglish: isEnglish
                )
            {
                resolvedLines.append(resolved)
            } else {
                resolvedLines.append(String(line))
            }
        }

        return resolvedLines.joined(separator: "\n")
    }

    /// A `$Name` line's captured name can carry a trailing sentence-final period as
    /// literal text in the source (e.g. `Commune/C3.txt`'s Oratio ends with the line
    /// `$Per Dominum.`, but `Prayers.txt`'s own header is `[Per Dominum]`, no period,
    /// and its own resolved text already ends "...R. Amen." with its own period) --
    /// confirmed by running a real Vespers assembly end to end, not documented in
    /// do-format.md previously. Falls back to stripping one trailing `.` (without
    /// re-adding it -- the resolved prayer text already supplies its own closing
    /// punctuation) only when the full name doesn't resolve, so a real macro name that
    /// happens to end in `.` is never second-guessed.
    ///
    /// Checks the `rubrica `/`Preces ` sigil prefixes first (`sigilPaths`) — `$rubrica
    /// X` looks up the bare name `X` in `Rubricae.txt` (`rubric($name)`'s own lookup
    /// has no prefix), while `$Preces X` looks up `"Preces X"`, prefix retained, in
    /// `Preces.txt` (`prex("Preces $line", ...)`'s own reconstruction) — confirmed
    /// against each file's real header naming (`Rubricae.txt`: `[Pater secreto]`, bare;
    /// `Preces.txt`: `[Preces feriales Vespera]`, prefixed).
    private func resolvePrayerMacroLine(_ line: String, depth: Int) -> String {
        // The data build normalises J to I in section headers (Latin prose) but not in
        // `$` reference lines, so a Latin `$Deus in adjutorium` must also try
        // `[Deus in adiutorium]` (Beta 2: Compline's skeleton names prayers directly).
        func candidates(_ name: String) -> [String] {
            let iSpelling = name.replacingOccurrences(of: "j", with: "i").replacingOccurrences(of: "J", with: "I")
            return iSpelling == name ? [name] : [name, iSpelling]
        }
        for (prefix, path) in Self.sigilPaths where line.hasPrefix(prefix) {
            let rest = String(line.dropFirst(prefix.count))
            let section = prefix == "Preces " ? "Preces \(rest)" : rest
            let found = candidates(section).first { sectionExists(path: path, section: $0) } ?? section
            return resolveSection(path: path, section: found, depth: depth + 1)
        }

        let name = line
        for candidate in candidates(name) where sectionExists(path: Self.prayersPath, section: candidate) {
            return resolveSection(path: Self.prayersPath, section: candidate, depth: depth + 1)
        }
        if name.hasSuffix(".") {
            for candidate in candidates(String(name.dropLast())) where sectionExists(path: Self.prayersPath, section: candidate) {
                return resolveSection(path: Self.prayersPath, section: candidate, depth: depth + 1)
            }
        }
        return resolveSection(path: Self.prayersPath, section: name, depth: depth + 1)
    }

    private struct Inclusion {
        var path: String
        var section: String
        var substitutions: String?
    }

    /// Parses an already-qualified `@File:Section[:Substitutions]` line (see
    /// `RawSectionParser.qualifySelfReferences`, which guarantees file and section are
    /// always present by the time a line reaches here).
    private func parseInclusion(_ line: Substring) -> Inclusion? {
        guard let match = try? Self.qualifiedInclusionRegex.firstMatch(in: line),
            let path = match.output[1].substring, let section = match.output[2].substring
        else { return nil }
        let subs = match.output[3].substring.map(String.init)
        return Inclusion(path: String(path), section: String(section), substitutions: subs)
    }

    private nonisolated(unsafe) static let qualifiedInclusionRegex: Regex<AnyRegexOutput> =
        // swiftlint:disable:next force_try
        try! Regex(#"^@([^\n:]+):([^\n:]+)(?::(.*))?$"#)

    // MARK: - Substitutions (`do_inclusion_substitutions`, `SetupString.pl:491-505`)

    /// Applies a chain of `@`-inclusion substitution directives to `text`: either a
    /// 1-indexed line selector (`3`, `3-5`, or negated `!3-5` to keep everything
    /// *except* that range) or a `s/pattern/replacement/flags` regex substitution.
    func applySubstitutions(_ subs: String, to text: String) -> String {
        var result = text
        var cursor = subs.startIndex

        while cursor < subs.endIndex,
            let match = try? Self.substitutionDirectiveRegex.firstMatch(in: subs[cursor...])
        {
            if let regexReplace = match.output[1].substring {
                let replacement = match.output[2].substring.map(String.init) ?? ""
                let flags = match.output[3].substring.map(String.init) ?? ""
                let before = result
                result = applyRegexSubstitution(String(regexReplace), replacement: replacement, flags: flags, to: result)
                // The build spells a Latin file's pattern with I (`TemporaOP/Quadp3-4`'s
                // `s/.* (?=Je[sz]us)//s`), but DO runs it on the English as written, where it
                // meets "Jesus" (the Thursday after Ash Wednesday's second lesson).
                if isEnglish, result == before, regexReplace.contains(where: { $0 == "I" || $0 == "i" }) {
                    result = applyRegexSubstitution(Self.allowingJ(String(regexReplace)), replacement: replacement, flags: flags, to: result)
                }
            } else if let startText = match.output[5].substring, let start = Int(startText) {
                let negated = match.output[4].substring == "!"
                let end = match.output[7].substring.flatMap { Int($0) } ?? start
                result = applyLineSelection(start: start, end: end, negated: negated, to: result)
            }
            cursor = match.range.upperBound
        }
        if !isEnglish, context.rite == .dominicanus, let alterations = Self.alterations, subs.contains("s/") {
            alterations.record(original: text, substituted: result)
        }
        // The selection's final newline is the included line's own (DO's inclusion regex
        // eats the `@` line's newline, `SetupString.pl:305-312`).
        if result.hasSuffix("\n"), !text.hasSuffix("\n") { result.removeLast() }
        return result
    }

    /// A pattern with each literal I also matching J, outside character classes, escapes
    /// and group syntax.
    static func allowingJ(_ pattern: String) -> String {
        var out = ""
        var inClass = false
        var escaped = false
        var groupSyntax = false
        var previous: Character?
        for character in pattern {
            defer { previous = character }
            if escaped { out.append(character); escaped = false; continue }
            if character == "\\" { out.append(character); escaped = true; continue }
            if inClass {
                if character == "]" { inClass = false }
                out.append(character)
                if character == "I" { out.append("J") } else if character == "i" { out.append("j") }
                continue
            }
            if character == "[" { inClass = true; out.append(character); continue }
            if character == "?", previous == "(" { groupSyntax = true; out.append(character); continue }
            if groupSyntax {
                if character == ":" || character == ")" || character == "=" || character == "!" || character == "<" { groupSyntax = false }
                out.append(character)
                continue
            }
            switch character {
            case "I": out += "[IJ]"
            case "i": out += "[ij]"
            default: out.append(character)
            }
        }
        return out
    }

    private func applyLineSelection(start: Int, end: Int, negated: Bool, to text: String) -> String {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        // Perl's `split` drops trailing empty fields (the section's closing blank line).
        while lines.last == "" { lines.removeLast() }
        let startIndex = max(0, start - 1)
        // Past the end, Perl's `splice` selects nothing: TemporaOP/Pent04-2's `s/12-15/11-14`,
        // a substitution without its closing slash, reads as the line ranges 12-15 and
        // 11-14, and DO's second lesson loses its reference (8 July 2025).
        guard startIndex < lines.count else { return negated ? lines.joined(separator: "\n") + "\n" : "\n" }
        let length = max(1, end - start + 1)
        let range = startIndex..<min(lines.count, startIndex + length)

        if negated {
            lines.removeSubrange(range)
        } else {
            lines = Array(lines[range])
        }
        // DO joins the lines and ends them with a newline (`SetupString.pl:500`), which a
        // following `s///s` can match: the Dominican Saturday after the Ascension's
        // responsory, `s/…\n(.*)/…\n$3R. \u$2/s`, puts its respond on a line of its own.
        return lines.joined(separator: "\n") + "\n"
    }

    private func applyRegexSubstitution(_ pattern: String, replacement: String, flags: String, to text: String) -> String {
        var options: [String] = []
        if flags.contains("i") { options.append("i") }
        if flags.contains("s") { options.append("s") }
        if flags.contains("m") { options.append("m") }
        let prefix = options.isEmpty ? "" : "(?\(options.joined())"
        // Perl's `$` (without /m) also matches before a final newline, as `\Z` does; a
        // selected line ends with one (`applyLineSelection`), so `s/$/;67;103/` extends
        // the psalm list of `TemporaOP/Pasc7-1` rather than adding a line.
        let perlPattern = flags.contains("m") ? pattern : pattern.replacingOccurrences(of: #"(?<!\\)\$(?=$|\)|\|)"#, with: #"\\Z"#, options: .regularExpression)
        let fullPattern = prefix.isEmpty ? perlPattern : "\(prefix))\(perlPattern)"

        guard let regex = try? Regex(fullPattern) else {
            // Swift's Regex has no lookbehind; ICU's does (`SanctiOP/09-14`'s
            // `s/(?<=4 ).*?\.//`, the Exaltation of the Cross's first lesson).
            guard let ns = try? NSRegularExpression(pattern: fullPattern) else { return text }
            let source = text as NSString
            var result = ""
            var last = 0
            var count = 0
            for match in ns.matches(in: text, range: NSRange(location: 0, length: source.length)) {
                guard count < (flags.contains("g") ? Int.max : 1) else { break }
                result += source.substring(with: NSRange(location: last, length: match.range.location - last))
                result += expandBackreferences(replacement) { index in
                    guard index < match.numberOfRanges, match.range(at: index).location != NSNotFound else { return nil }
                    return source.substring(with: match.range(at: index))
                }
                last = match.range.location + match.range.length
                count += 1
            }
            return result + source.substring(from: last)
        }
        let maxReplacements = flags.contains("g") ? Int.max : 1

        // Perl's replacement string supports $1-style backreferences; expand them
        // ourselves via the match-based closure overload, since Swift's plain-string
        // replacement overload treats the replacement as a literal.
        return text.replacing(regex, maxReplacements: maxReplacements) { match in
            expandBackreferences(replacement) { index in
                index < match.output.count ? match.output[index].substring.map(String.init) : nil
            }
        }
    }

    private func expandBackreferences(_ replacement: String, group: (Int) -> String?) -> String {
        var result = ""
        let chars = Array(replacement)
        var i = 0
        // Perl's `\u`/`\l` change the case of the next character produced, literal or
        // captured (the English Little Office's `R. \u$2`, `Commune/C12`'s Responsory7).
        var caseNext: Character?
        func append(_ text: some StringProtocol) {
            guard let mode = caseNext, let first = text.first else { result += text; return }
            result += mode == "u" ? first.uppercased() : first.lowercased()
            result += text.dropFirst()
            caseNext = nil
        }
        while i < chars.count {
            if chars[i] == "$", i + 1 < chars.count, chars[i + 1].isNumber {
                var j = i + 1
                var numberText = ""
                while j < chars.count, chars[j].isNumber {
                    numberText.append(chars[j])
                    j += 1
                }
                if let groupIndex = Int(numberText), let captured = group(groupIndex) {
                    append(captured)
                }
                i = j
            } else if chars[i] == "$", i + 1 < chars.count, chars[i + 1] == "&" {
                // Perl's `$&`, the whole match (the Dominican Pentecost Terce chapter,
                // "…domum, ubi $& Apóstoli", 24 May 2026).
                append(group(0) ?? "")
                i += 2
            } else if chars[i] == "\\", i + 1 < chars.count {
                // Perl's escapes in a replacement: `\n` is a newline (Pentecost Tuesday's
                // `s/V\. .*/V. Spíritus Paráclitus, allelúja.\nR. …/s`), `\t` a tab, and any
                // other escaped character itself.
                switch chars[i + 1] {
                case let digit where digit.isNumber:
                    // Perl's `\1` in a replacement is `$1` (`TemporaOP/091-0`'s `\u\1`).
                    if let groupIndex = digit.wholeNumberValue, let captured = group(groupIndex) {
                        append(captured)
                    }
                case "n": append("\n")
                case "t": append("\t")
                case "u", "l": caseNext = chars[i + 1]
                default: append(String(chars[i + 1]))
                }
                i += 2
            } else {
                append(String(chars[i]))
                i += 1
            }
        }
        return result
    }

    /// Ports the alternation in `do_inclusion_substitutions`'s matching regex
    /// (`SetupString.pl:494`): either `s/pattern/replacement/flags` (groups 1-3) or a
    /// line selector `!?N(-M)?` (groups 4-7).
    private nonisolated(unsafe) static let substitutionDirectiveRegex: Regex<AnyRegexOutput> =
        // swiftlint:disable:next force_try
        try! Regex(#"(?:s/([^/]*)/([^/]*)/([gism]*))|(?:(!?)(\d+)(-(\d+))?)"#)
}
