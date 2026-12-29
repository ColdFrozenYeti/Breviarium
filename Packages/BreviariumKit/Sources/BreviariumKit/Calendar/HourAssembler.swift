import Foundation

/// Assembles the full Vespers `Hour` for one evening: decides which office is prayed
/// (`Concurrence`), resolves `Ordinarium/Vespera`'s skeleton (`SectionResolver` +
/// `ScriptMacros`), and fills in each section's real content from the winning office —
/// falling back to its Commune where the office doesn't define a section itself, the
/// same way DO's own real office files do (a Commune-only feast like `Sancti/01-18r`
/// defines only `[Officium]`/`[Rank]`/`[Rule]`/`[Oratio]`/its lessons, nothing else).
///
/// **Scope limits, flagged rather than silently assumed solved** (`docs/PLAN.md`'s M4
/// status has the full discovery-by-discovery reasoning for each):
/// - The Commune fallback (`communeFallbackPath`) is a simplified heuristic (strip a
///   `"vide "`/`"ex "` prefix, treat a `"CN[-M]"` token as `Commune/CN[-M]`, anything
///   containing `"/"` as a direct path) — confirmed right for a suffixed reference like
///   `"vide C6-1"` (a genuinely separate file, `Commune/C6-1.txt`).
///   **A Commune's own numbered section variants** (`[Oratio 3]`/`[Ant 3]`/`[Ant
///   Vespera 3]`/`[Versum 3]` alongside the unsuffixed forms, real example:
///   `Commune/C3.txt`) are now resolved as `orationes.pl`/`psalmi.pl`'s own
///   first/second-Vespers index, not a count of named saints (both `[Oratio]` and
///   `[Oratio 3]` there carry the same "N. et N."). But the two aren't quite the same
///   rule: `[Oratio $ind]` falls back to the Commune unconditionally (confirmed real,
///   Ss. Cornelii et Cypriani's collect genuinely is `Commune/C3.txt`'s own `[Oratio
///   3]`), while `[Ant Vespera $ind]`'s Commune fallback is gated to `"ex"`-type
///   commune references only — the *same* office's real psalm antiphons are plain
///   ferial (`"vide C3"`, so the `3`-index never reaches the Commune at all), a
///   distinction only found after a first attempt applied the Oratio rule to
///   antiphons too and broke that fixture. `assembleMagnificat`'s `[Ant $ind]` lookup
///   turned out to follow the *unconditional* (Oratio-like) rule — also confirmed
///   real on the same office/fixture — superseding the earlier, never-confirmed
///   "antecapitulum"/concurrence guess for what `[Ant Vespera 3]` might be for.
///   See `assemblePsalmodia`'s own doc comment for the full citations.
/// - Commemorations (`Commemorations.swift` decides *which* offices; `assembleCommemorations`
///   below renders them) are folded into `#Oratio` for the single-commemoration case
///   confirmed against a real fixture (24 February 2026: a Lenten feria commemorated at
///   Vespers, `Ant.`/versicle-response/`Oratio` all appended after the winning office's
///   own collect). **Not ported**: `orationes.pl:662-669`'s second-class-or-higher,
///   second-Vespers-specific exclusion (a candidate whose own title doesn't name a major
///   season is dropped when the winner is high-ranked and this is second Vespers) —
///   no real fixture has been checked that would exercise it, so it's left unimplemented
///   and flagged here rather than guessed at. The real priority-key sort
///   `orationes.pl:591-594`'s "1960: at most one commemoration on a high-ranked day" rule
///   uses to pick *which* survivor **is** ported (`highestPriorityCommemoration`,
///   confirmed against 27 December 2025's Sunday-vs-temporal-runner-up tie).
public struct HourAssembler {
    public var corpus: OfficeCorpus
    public var context: ConditionalContext
    public var calendar: SanctoralCalendar
    /// DO's own English tree (`DataBundle.english`/`makeEnglishCorpus()`) — `nil` means
    /// English wasn't supplied (e.g. the toggle is off, or a caller that only cares
    /// about Latin), in which case every `Unit`'s English field stays `nil` throughout.
    public var englishCorpus: OfficeCorpus?

    public init(corpus: OfficeCorpus, context: ConditionalContext, calendar: SanctoralCalendar, englishCorpus: OfficeCorpus? = nil) {
        self.corpus = corpus
        self.context = context
        self.calendar = calendar
        self.englishCorpus = englishCorpus
    }

    public func assembleVespers(day: Int, month: Int, year: Int, priest: Bool) -> Hour? {
        assemble(.vesperae, day: day, month: month, year: year, priest: priest)
    }

    /// Any day hour (Beta 2). The assembler's `context` must have been built for the same
    /// hour (`ConditionalContextBuilder.build(ad: hour.doName, …)`), as DO evaluates
    /// `(sed ad …)` conditionals against `$hora`. Vespers and Compline belong to the office
    /// whose Vespers is said that evening (`Concurrence`); the other hours to the day's own
    /// office (`Occurrence`).
    public func assemble(
        _ hour: CanonicalHour, day: Int, month: Int, year: Int, priest: Bool, officium: Officium = .diei
    ) -> Hour? {
        guard officium.hours.contains(hour) else { return nil }
        let marked: Hour?
        if context.rite == .dominicanus {
            // Decisions 5 and 6 of `docs/Beta_5_plan.md`: the Dominican English (`DominicanEnglish`).
            let alterations = DominicanAlterations()
            let assembled = SectionResolver.$alterations.withValue(alterations) {
                assembleUnmarked(hour, day: day, month: month, year: year, priest: priest, officium: officium)
            }
            marked = assembled.map { DominicanEnglish.apply(to: InlineRubrics.marking($0), alterations: englishCorpus == nil ? nil : alterations) }
        } else if context.readsOldHymns, englishCorpus != nil {
            // *Hymni antiqui* (2.1): the revised hymn's English beside the older Latin.
            let hymns = OldHymnTexts()
            let assembled = SectionResolver.$oldHymns.withValue(hymns) {
                assembleUnmarked(hour, day: day, month: month, year: year, priest: priest, officium: officium)
            }
            marked = assembled.map { InlineRubrics.marking(OldHymnEnglish.apply(to: $0, hymns: hymns)) }
        } else {
            marked = assembleUnmarked(hour, day: day, month: month, year: year, priest: priest, officium: officium).map(InlineRubrics.marking)
        }
        var responded = hour == .completorium && context.rite != .ambrosianus ? marked.map(Self.complineResponses) : marked
        if context.editio == .e1954, Self.saysIubeAsSaid { responded = responded.map { Self.iubeAsSaid($0, priest: priest) } }
        return context.editio == .e1954 ? responded.map { $0.mappingLatin(LatinOrthography.divinoAfflatuSpelling) } : responded
    }

    /// On in the oracle audits only: a votive Commune without the commemorations the rubrics
    /// give it (the audits leave out DO's), and with the divided Vespers of the day before
    /// 1955, as DO has it (`docs/rubrics-votive-commons.md` §4).
    @TaskLocal static var votivesAsDO = false

    /// Off in the oracle audits only (`iubeAsSaid`).
    @TaskLocal public static var saysIubeAsSaid = true

    /// The 1954 *Iube* as it is said (decided by the user on 14 December 2026, after trying
    /// 2.0 Beta 1 on the phone): DO's `[Jube domne]` (`Prayers.txt`) opens with the rubric
    /// *Extra Chorum, quando ab uno tantum recitatur Officium dicitur: Iube, Dómine,
    /// benedícere…* (`Rubricae.txt` `[Jube]`), which has no English, and then gives *Iube,
    /// domne* whoever prays. The app leaves the rubric out and follows it instead: *Iube,
    /// domne* with a priest or deacon present, *Iube, Dómine* without. Compline, Prime's
    /// short lesson and Matins' lessons. A departure from DO, so the oracle audits turn it
    /// off (`saysIubeAsSaid`) to prove a page differs from DO only by it.
    static func iubeAsSaid(_ hour: Hour, priest: Bool) -> Hour {
        func isIubeRubric(_ unit: Unit) -> Bool {
            if case .rubric(let text, _) = unit { return text.hasPrefix("Extra Chorum, quando ab uno tantum") }
            return false
        }
        var hour = hour
        hour.prelude.removeAll(where: isIubeRubric)
        for index in hour.sections.indices { hour.sections[index].units.removeAll(where: isIubeRubric) }
        guard !priest else { return hour }
        return hour.mappingLatin { $0.replacingOccurrences(of: "Iube, domne, benedícere", with: "Iube, Dómine, benedícere") }
    }

    /// Compline's blessing and absolutions as their parts are said (1.4): the blessing
    /// *Noctem quiétam*, given in answer to *Iube, Dómine, benedícere*, is set as a
    /// response; and the *Amen* that ends *Misereátur* and *Indulgéntiam* (one line in
    /// DO) is the choir's response to them, as the Ambrosian Compline already sets it.
    static func complineResponses(_ hour: Hour) -> Hour {
        func amenSplit(_ text: String) -> (body: String, amen: String)? {
            guard let range = text.range(of: #"\s+(Amen\.)$"#, options: .regularExpression) else { return nil }
            let body = String(text[..<range.lowerBound])
            return body.isEmpty ? nil : (body, "Amen.")
        }
        var hour = hour
        for index in hour.sections.indices {
            hour.sections[index].units = hour.sections[index].units.map { unit in
                guard case .prose(let text, let english) = unit else { return unit }
                if text.hasPrefix("Noctem quiétam") {
                    return .versicleResponse(versicle: "", response: text, versicleEnglish: english.map { _ in "" }, responseEnglish: english)
                }
                if text.range(of: "^(Misereátur|Misereatur|Indulgéntiam|Indulgentiam)", options: .regularExpression) != nil,
                    let latin = amenSplit(text)
                {
                    let englishSplit = english.flatMap(amenSplit)
                    return .versicleResponse(
                        versicle: latin.body, response: latin.amen,
                        versicleEnglish: englishSplit?.body ?? english, responseEnglish: englishSplit.map { _ in "Amen." }
                    )
                }
                return unit
            }
        }
        return hour
    }

    /// The hour as DO's text gives it, before `InlineRubrics` marks its inline directions.
    func assembleUnmarked(_ hour: CanonicalHour, day: Int, month: Int, year: Int, priest: Bool, officium: Officium = .diei) -> Hour? {
        var result: ConcurrenceResult
        if hour.followsConcurrence {
            guard let concurrence = Concurrence(corpus: corpus, context: context, calendar: calendar).resolve(day: day, month: month, year: year)
            else { return nil }
            result = concurrence
        } else {
            guard let occurrence = Occurrence(corpus: corpus, context: context, calendar: calendar).resolve(day: day, month: month, year: year)
            else { return nil }
            result = ConcurrenceResult(isFirstVespersOfTomorrow: false, vespersOffice: occurrence)
        }
        // A votive office (Beta 4) takes the day's place after occurrence has run
        // (`horascommon.pl:1770-1830`): its Commune wins, with its own rule and rank, and
        // nothing of the day is commemorated.
        var dayCommuneReference: String?
        let dayWinnerPath = result.vespersOffice.winningPath
        // At Vespers and Compline the votive follows concurrence, as DO swaps it in after
        // concurrence has run: on first Vespers of tomorrow, tomorrow's season picks the
        // Little Office's form (Advent's from the Saturday before, the Annunciation's on
        // its eve), and the office keeps `$vespera`.
        let seasonDate = result.isFirstVespersOfTomorrow ? Computus.addDays(1, day: day, month: month, year: year) : (day: day, month: month, year: year)
        if let path = officium.votivePath(
            hour: hour, day: day, month: month, year: year,
            weekName: TemporalCycle.weekName(day: seasonDate.0, month: seasonDate.1, year: seasonDate.2), dayWinnerPath: dayWinnerPath,
            rite: context.rite, latin: corpus
        ) {
            dayCommuneReference = result.vespersOffice.winningRank.communeReference
            let resolver = SectionResolver(corpus: corpus, context: context)
            guard let rank = Officium.votiveRank(path: path, resolver: resolver, dayRank: result.vespersOffice.winningRank.numericPrecedence)
            else { return nil }
            let votive = OccurrenceResult(
                sanctoralWins: false, winningPath: path, winningRank: rank, isSunday: Computus.dayOfWeek(day: day, month: month, year: year) == 0
            )
            let dayACapitulo = result.aCapitulo
            result = ConcurrenceResult(isFirstVespersOfTomorrow: result.isFirstVespersOfTomorrow, vespersOffice: votive)
            // Before 1955 DO keeps the day's *a capitulo* (`$antecapitulum`) under a votive:
            // its Vespers say the day's antiphons and psalms (St Clement, 23 November 2026).
            // A Commune is a double of the I class, whose Vespers are never divided.
            if context.editio == .e1954, officium.communeCode == nil || Self.votivesAsDO { result.aCapitulo = dayACapitulo }
        }
        let winner = result.vespersOffice

        // On "Vespera de sequenti" (first Vespers of tomorrow's office wins), DO's own
        // whole rendering pass re-derives every date-dependent global -- `$dayname[0]`,
        // `$day`, `$month` -- from *tomorrow's* date, not the queried one; `get_tempus_id()`
        // (`tempusID`, ` tempore`'s own source) is one of them. `weekName` already made
        // this swap; `contentContext` mirrors it for `tempore`/`mense` so `(sed tempore
        // ...)` conditionals inside the winning office's own content -- not just the
        // season-fallback lookups `weekName` alone already drives -- see the season the
        // *winning* office is actually in, not the queried date's own season. Confirmed
        // real for 5 April 2025 (Saturday before Passion Sunday, "Vespera de sequenti"):
        // the real fixture's Vexilla Regis hymn shows its Passiontide-specific final
        // verse ("Hoc Passiónis témpore"), which only a `tempore` of `"Passionis"` (from
        // 6 April, Passion Sunday) rather than `"Quadragesimæ"` (from 5 April, still
        // Lent's 4th week) selects via the hymn's own `(sed tempore Passionis)` line.
        var weekName: String
        var contentContext = context
        // The Order's Saturday in the Easter octave: DO's conditionals read today's season
        // (`$dayname[0]` `Pasc0`, traced 11 April 2026) at the first Vespers of Low Sunday,
        // "Vigilia Paschalis", so the Little Office's Magnificat is *Beáta Mater*. At
        // Compline it reads Low Sunday's (`Pasc1`): the Little Office's *Regína cæli*.
        // (A Commune has Low Sunday's, its Paschal texts.)
        let keepsEasterSaturday = context.rite == .dominicanus && hour == .vesperae && officium.communeCode == nil
            && TemporalCycle.weekName(day: day, month: month, year: year).hasPrefix("Pasc0")
            && Computus.dayOfWeek(day: day, month: month, year: year) == 6
        if result.isFirstVespersOfTomorrow {
            let tomorrow = Computus.addDays(1, day: day, month: month, year: year)
            weekName = TemporalCycle.weekName(day: tomorrow.day, month: tomorrow.month, year: tomorrow.year)
            contentContext.mense = tomorrow.month
            contentContext.tempore = TemporalCycle.tempusID(
                weekName: weekName, rubrica: context.rubrica, month: tomorrow.month, day: tomorrow.day,
                dayOfWeek: Computus.dayOfWeek(day: tomorrow.day, month: tomorrow.month, year: tomorrow.year),
                isVespersOrCompline: true
            )
            if keepsEasterSaturday { contentContext.tempore = context.tempore }
            // Before 1955 a votive's `tempore` takes tomorrow's week but today's date and
            // weekday (`get_tempus_id` after the votive swap): the Little Office's Compline
            // keeps *Alma Redemptóris* on the eve of the Purification (1 February 2026) and
            // says *Sub tuum* and the *Salve Regína* on Holy Saturday, "Vigilia Paschalis"
            // (4 April 2026).
            if context.editio == .e1954, officium != .diei {
                contentContext.tempore = TemporalCycle.tempusID(
                    weekName: weekName, rubrica: context.rubrica, month: month, day: day,
                    dayOfWeek: Computus.dayOfWeek(day: day, month: month, year: year), isVespersOrCompline: true
                )
            }
        } else {
            weekName = TemporalCycle.weekName(day: day, month: month, year: year)
        }

        // A votive office takes nothing from the season the week names: DO's
        // `alleluia_required` is false for both (`horas.pl:731-735`), and its Paschaltide
        // and Advent branches of Matins exclude them (`specmatins.pl:288, 371, 407, 421`).
        // The conditionals still see the season, through `contentContext`, and so does the
        // Incipit's *Allelúia* (`MacroContext.seasonWeekName`).
        let seasonWeekName = weekName
        // The Communes are not among them, and take what the season gives any feast.
        if officium == .parvumBMV || officium == .defunctorum { weekName = "Votiva" }

        // DO names the day for `(… die …)` from `$winner`, which in a votive office is the
        // votive's Commune: the Little Office on Christmas keeps its chapter, which the
        // Order's Lauds of Christmas omit (`Ordinarium/Laudes`, "die Nativitatis").
        if officium != .diei, context.rite == .dominicanus {
            let temporalKey = Occurrence.temporalPath(day: day, month: month, year: year, calendar: calendar, corpus: corpus, context: context)
                .split(separator: "/").last.map(String.init) ?? ""
            contentContext.die = ConditionalContextBuilder.dayName(
                day: day, month: month, year: year, dayOfWeek: Computus.dayOfWeek(day: day, month: month, year: year),
                isVespersOrCompline: hour == .vesperae || hour == .completorium,
                winningKey: winner.winningPath.split(separator: "/").last.map(String.init) ?? "", temporalKey: temporalKey,
                officeTitle: winner.winningRank.title,
                rule: SectionResolver(corpus: corpus, context: contentContext).resolve(path: winner.winningPath, section: "Rule")
            )
            // `$dayname[1]` is the votive's title (`horascommon.pl:1858`), so the Order's Marian
            // blessings (`officio C11`) don't follow the feast the votive replaces.
            if officium.communeCode != nil { contentContext.officio = winner.winningRank.title }
        }
        var winningRule = SectionResolver(corpus: corpus, context: contentContext).resolve(path: winner.winningPath, section: "Rule")
        // Nine lessons for every Commune, as DO means to give it (`horascommon.pl:1829-1841`;
        // a slip in its code gives three, `docs/rubrics-votive-commons.md` §3).
        if officium.communeCode != nil { winningRule += "\n9 lectiones" }
        // On Our Lady's own feasts (the day's Commune is `C11`) a votive keeps the *Te Deum*
        // (`horascommon.pl`: `$rule =~ s/no Te Deum/Feria Te Deum/ if $commune =~ /C11/`),
        // e.g. the Little Office on the Purification and the Annunciation.
        if let dayCommuneReference, dayCommuneReference.contains("C11") {
            winningRule = winningRule.replacingOccurrences(of: "no Te Deum", with: "Feria Te Deum")
        }
        var macroContext = MacroContext(
            weekName: weekName, dayOfWeek: Computus.dayOfWeek(day: day, month: month, year: year), priest: priest,
            winningRank: winner.winningRank, winningRule: winningRule, isFirstVespers: result.isFirstVespersOfTomorrow,
            hour: hour
        )
        macroContext.officeDay = result.isFirstVespersOfTomorrow ? Computus.addDays(1, day: day, month: month, year: year).day : day
        macroContext.officeMonth = result.isFirstVespersOfTomorrow ? Computus.addDays(1, day: day, month: month, year: year).month : month
        (macroContext.day, macroContext.month, macroContext.year) = (day, month, year)
        macroContext.seasonWeekName = seasonWeekName
        macroContext.dayWinnerPath = dayWinnerPath
        let resolver = SectionResolver(corpus: corpus, context: contentContext, macroContext: macroContext)

        // `specials.pl:36-37`: an office's own `[Special <hour>]` replaces the whole hour
        // (the Triduum's Compline, All Souls' little hours).
        // At Vespers (`$vespera`'s index) before 1955 only: Holy Saturday's short Vespers,
        // Easter's `[Special Vespera 1]` (4 April 2026).
        // Before 1955 All Souls' takes Compline from All Saints' when it falls on the Monday
        // (`horascommon.pl:297-305`, the Office of the Dead "from 1911 to 1959"): Sunday 1
        // November 2026 ends with its *Special Completorium*.
        if context.editio == .e1954, hour == .completorium, officium == .diei, context.rite == .romanus {
            let allSouls = "Sancti/11-02"
            if Self.isEveOfAllSouls(day: day, month: month, year: year),
                resolver.sectionExists(path: allSouls, section: "Special Completorium"),
                let rank = OfficeRank(rankFieldValue: resolver.resolveRank(path: allSouls))
            {
                // Its own rule ("Requiem gloria") governs the hour.
                var souls = macroContext
                souls.winningRank = rank
                souls.winningRule = resolver.resolve(path: allSouls, section: "Rule")
                return assembleSpecialHour(
                    path: allSouls, section: "Special Completorium",
                    resolver: SectionResolver(corpus: corpus, context: contentContext, macroContext: souls), macroContext: souls,
                    englishResolver: englishCorpus.map { SectionResolver(corpus: $0, context: contentContext, macroContext: souls, isEnglish: true) }
                )
            }
        }
        if hour != .vesperae || context.editio == .e1954 {
            let specialSection = "Special \(hour.doName)" + (hour == .laudes ? " 2" : hour == .vesperae ? (result.isFirstVespersOfTomorrow ? " 1" : " 3") : "")
            if resolver.sectionExists(path: winner.winningPath, section: specialSection) {
                return assembleSpecialHour(
                    path: winner.winningPath, section: specialSection, resolver: resolver, macroContext: macroContext,
                    englishResolver: englishCorpus.map { SectionResolver(corpus: $0, context: contentContext, macroContext: macroContext, isEnglish: true) }
                )
            }
        }

        let skeletonText = resolver.resolve(path: "Ordinarium/\(hour.skeletonName)", section: RawSectionParser.wholeFileSectionName)
        let skeletonLines = skeletonText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let groups = Self.groupSkeletonLines(skeletonLines)

        // `Ordinarium/Vespera` is language-neutral scaffolding (shared, not duplicated
        // per language — see `BreviariumDataPipeline`'s own doc comment), so resolving
        // it again against an English-backed resolver walks the *same* `#Name`-grouped
        // structure, just with `&`/`$` macros bottoming out in English text instead.
        let englishResolver = englishCorpus.map { SectionResolver(corpus: $0, context: contentContext, macroContext: macroContext, isEnglish: true) }
        let englishGroups: [String: SkeletonGroup] = englishResolver.map { resolver in
            let text = resolver.resolve(path: "Ordinarium/\(hour.skeletonName)", section: RawSectionParser.wholeFileSectionName)
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            return Dictionary(Self.groupSkeletonLines(lines).map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        } ?? [:]

        var sections: [Section] = []
        var oratioHasCommemorations = false
        var litaniaSaid = false
        var specialConclusioSaid = false
        var precesDominicalesPart = 0
        let matins = hour == .matutinum
            ? matinsDay(winner: winner, macroContext: macroContext, resolver: resolver, day: day, month: month, year: year) : nil
        for group in groups {
            if hour != .vesperae, skipsGroup(
                group.name, hour: hour, winner: winner, resolver: resolver, englishResolver: englishResolver, macroContext: macroContext,
                sections: &sections
            ) {
                continue
            }
            switch group.name {
            case "Incipit":
                guard !Self.ruleOmits(rule: macroContext.winningRule, keyword: "Incipit", atMatins: hour == .matutinum) else {
                    if let section = secretoIncipit(hour: hour, winner: winner, resolver: resolver, englishResolver: englishResolver) {
                        sections.append(section)
                    }
                    continue
                }
                var latinLines = group.lines
                var englishLines = englishGroups[group.name]?.lines
                // `specials.pl:128-141`: "Ave only" (the Little Office) leaves out the lines
                // with the *Pater noster* and the *Credo*: its Matins open with the *Ave* alone.
                if context.editio == .e1954, macroContext.winningRule.range(of: "Ave only", options: .caseInsensitive) != nil {
                    // The English lines are already in English: the same lines go.
                    func aveOnly(_ lines: [String]) -> [String] {
                        lines.filter { $0.range(of: "Pater|Credo|Our Father|I believe in God", options: .regularExpression) == nil }
                    }
                    if let english = englishLines, english.count == latinLines.count {
                        let kept = latinLines.indices.filter { latinLines[$0].range(of: "Pater|Credo", options: .regularExpression) == nil }
                        englishLines = kept.map { english[$0] }
                    } else {
                        englishLines = englishLines.map(aveOnly)
                    }
                    latinLines = aveOnly(latinLines)
                }
                // `horasscripts.pl:150-156`, `versiculum_ante_laudes`: the Dominican Lauds
                // open with the office's `[Versum 0]` (`getantvers('Versum', 0)`).
                if let index = latinLines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "&versiculum_ante_laudes" }) {
                    let versum = versiculumAnteLaudes(winner: winner, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver)
                    latinLines.replaceSubrange(index...index, with: versum.latin)
                    if let englishIndex = englishLines?.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "&versiculum_ante_laudes" }) {
                        englishLines?.replaceSubrange(englishIndex...englishIndex, with: versum.english ?? versum.latin)
                    }
                }
                var units = Self.unitsFromLines(latinLines, english: englishLines)
                // Before 1955 the Latin can carry a rubric the English hasn't (Compline's
                // *Iube, domne*, `(rubrica divino)$rubrica Jube`): pair what matches.
                if context.editio == .e1954, let englishLines,
                    Self.unitsFromLines(latinLines).count != Self.unitsFromLines(englishLines).count
                {
                    units = Self.kindAlignedMerge(Self.unitsFromLines(latinLines), Self.unitsFromLines(englishLines))
                }
                sections.append(Section(kind: .introductio, units: units))
            case "Psalmi" where hour == .laudes:
                sections.append(assembleLaudsPsalmodia(winner: winner, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver))
            case "Capitulum Hymnus Versus" where hour == .laudes:
                sections.append(contentsOf: assembleLaudsCapitulumHymnusVersus(
                    winner: winner, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver, day: day, month: month, year: year
                ))
            case "Canticum: Benedictus":
                sections.append(assembleBenedictus(winner: winner, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver))
            case "Psalmi" where !hour.isMajor:
                sections.append(assembleMinorPsalmodia(
                    hour: hour, winner: winner, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver
                ))
            case "Psalmi" where hour == .vesperae && result.aCapitulo.map(aCapituloHasAntiphons) == true:
                // Before 1955, *a capitulo de sequenti* (`horascommon.pl:1253-1290`): today's
                // antiphons and psalms, at its second Vespers, before tomorrow's chapter.
                let preceding = result.aCapitulo!
                var precedingContext = macroContext
                precedingContext.winningRank = preceding.winningRank
                precedingContext.winningRule = SectionResolver(corpus: corpus, context: context).resolve(path: preceding.winningPath, section: "Rule")
                precedingContext.isFirstVespers = false
                precedingContext.weekName = TemporalCycle.weekName(day: day, month: month, year: year)
                // Under a votive (`$duplex` and `$rule` are the votive's): the Little Office
                // doesn't double, the Office of the Dead doubles and says *Réquiem ætérnam*
                // for the *Glória Patri* (23 November 2026).
                if officium != .diei {
                    precedingContext.winningRank = winner.winningRank
                    if macroContext.winningRule.range(of: "Requiem gloria", options: .caseInsensitive) != nil {
                        precedingContext.winningRule += "\nRequiem gloria"
                    }
                }
                sections.append(assemblePsalmodia(
                    office: preceding.winningPath, resolver: SectionResolver(corpus: corpus, context: context, macroContext: precedingContext),
                    macroContext: precedingContext, dayOfWeek: macroContext.dayOfWeek,
                    englishResolver: englishCorpus.map { SectionResolver(corpus: $0, context: context, macroContext: precedingContext, isEnglish: true) },
                    aCapitulo: true, doublingPath: officium != .diei ? winner.winningPath : nil
                ))
            case "Psalmi":
                sections.append(assemblePsalmodia(
                    office: winner.winningPath, resolver: resolver, macroContext: macroContext, dayOfWeek: macroContext.dayOfWeek,
                    englishResolver: englishResolver
                ))
            case "Canticum: Magnificat":
                sections.append(assembleMagnificat(
                    office: winner.winningPath, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver,
                    day: day, month: month, year: year
                ))
            case "Oratio" where (hour == .prima || hour == .completorium)
                && macroContext.winningRule.range(of: "Limit.*?Oratio", options: [.regularExpression, .caseInsensitive]) == nil:
                // `specials.pl:329-345`: outside the Triduum, Prime and Compline say their
                // own fixed prayer from the skeleton, not the collect of the day.
                var units = Self.unitsFromLines(group.lines, english: englishGroups[group.name]?.lines)
                // `&Dominus_vobiscum` after the preces, without a priest: line 5 of
                // `[Dominus]`, once (`horasscripts.pl:112-128`, `$precesferiales`).
                if !priest, sections.contains(where: { ($0.kind == .precesFeriales || $0.kind == .precesDominicales) && !$0.units.isEmpty }),
                    let index = units.firstIndex(where: { if case .versicleResponse = $0 { true } else { false } }),
                    let rubric = ScriptMacros.resolve("Dominus_vobiscum2", context: macroContext, resolver: resolver)
                {
                    let english = englishResolver.flatMap { ScriptMacros.resolve("Dominus_vobiscum2", context: macroContext, resolver: $0, isEnglish: true) }
                    units[index] = .rubric(String(rubric.dropFirst()), english: english.map { String($0.dropFirst()) })
                }
                sections.append(Section(kind: .oratio, units: units))
            case "Oratio":
                // Ports orationes.pl:34,63-82's `$ind = $hora eq 'Vespera' ? $vespera : 2`
                // priority via `oratioLocation` -- see its own doc comment for the exact
                // office-then-Commune order (not a simple indexed-then-plain fallback).
                let ind = hour == .vesperae ? (macroContext.isFirstVespers ? 1 : 3) : 2
                // `orationes.pl:56`: before 1955 an Ember day's Vespers has the Sunday's
                // collect (Ember Friday of Advent, *Aurem tuam*, 18 December 2026).
                let emberVespers = context.editio == .e1954 && hour == .vesperae
                    && winner.winningRank.title.range(of: "Quattuor", options: .caseInsensitive) != nil
                    && !macroContext.weekName.hasPrefix("Pasc7")
                let oratioOffice = (oratioDominicaOffice(rule: macroContext.winningRule + (emberVespers ? "\nOratio Dominica" : ""), weekName: macroContext.weekName))
                    .map { context.rite.adjusted($0, latin: corpus) } ?? winner.winningPath
                // `orationes.pl:70-71`: at Matins the office's own `[Oratio Matutinum]` first
                // (the Triduum's collect, without the Lauds preamble).
                // DO reads tomorrow's office while `$dayofweek` is tomorrow's
                // (`horascommon.pl:57`; `setupstring` keeps the file as first read), so its
                // `(sed feria 1)` is tomorrow's weekday: the Assumption on a Sunday has
                // *Veneránda* at first Vespers (`SanctiOP/08-15` `[Oratio 1]`, 14 August 2027).
                var oratioResolver = resolver
                var englishOratioResolver = englishResolver
                if context.rite == .dominicanus, hour == .vesperae, macroContext.isFirstVespers {
                    let tomorrow = Computus.addDays(1, day: day, month: month, year: year)
                    var tomorrowContext = contentContext
                    tomorrowContext.feria = Computus.dayOfWeek(day: tomorrow.day, month: tomorrow.month, year: tomorrow.year) + 1
                    oratioResolver = SectionResolver(corpus: corpus, context: tomorrowContext, macroContext: macroContext)
                    englishOratioResolver = englishCorpus.map { SectionResolver(corpus: $0, context: tomorrowContext, macroContext: macroContext, isEnglish: true) }
                }
                let oratioLocation = hour == .matutinum && resolver.sectionExists(path: winner.winningPath, section: "Oratio Matutinum")
                    ? (path: winner.winningPath, section: "Oratio Matutinum")
                    : oratioLocation(
                        office: oratioOffice, communeReference: winner.winningRank.communeReference, ind: ind, resolver: oratioResolver,
                        weekName: macroContext.weekName
                    )
                if let oratioLocation {
                    let collect = Self.withoutAddedCommemoration(
                        oratioResolver.resolve(path: oratioLocation.path, section: oratioLocation.section), hour: hour
                    )
                    var named = substituteName(in: collect, office: winner.winningPath, resolver: resolver)
                    // English only if it has this *exact* section too -- never a
                    // different (mismatched) one, per this case's own doc comment on
                    // `resolvedLocation`.
                    var englishCollect: String? = englishOratioResolver.flatMap { eng in
                        guard eng.sectionExists(path: oratioLocation.path, section: oratioLocation.section) else { return nil }
                        let text = Self.withoutAddedCommemoration(eng.resolve(path: oratioLocation.path, section: oratioLocation.section), hour: hour)
                        return substituteName(in: text, office: winner.winningPath, resolver: eng)
                    }
                    // `orationes.pl:216-222`'s own "Sub unica conclusione" handling: when
                    // several collects are said in series under one shared conclusion (the
                    // office's own `[Rule]` says so directly), 1960 drops the main
                    // collect's own closing doxology macro entirely (`$w =~ s/\$(Per|Qui)
                    // .*?\n//`) rather than moving it — whatever chained commemoration text
                    // follows within the *same* raw `[Oratio]` section (real example:
                    // `Sancti/02-22.txt`'s own `[Oratio]` chains the main collect, a `_`
                    // block-break, and a `!Commemoratio S. Pauli Apostoli`-headed second
                    // collect all in one section) supplies the one and only "...Amen." at
                    // its own end instead. Confirmed real for 22 February 2025 (In Cathedra
                    // S. Petri, `Rule`: "ex C4; ... Sub unica concl..."): the real fixture
                    // goes straight from the main collect's own "...néxibus liberémur:" to
                    // "Commemoratio S. Pauli Apostoli" with no "Qui vivis...Amen." at all in
                    // between. Applied unconditionally on the flag, not gated on whether
                    // `assembleCommemorations`'s own separate rank-based mechanism finds
                    // anything -- that's an unrelated system; the chained content here is
                    // already embedded in this same section's own raw text either way.
                    // Only at the major hours (`orationes.pl:217`, `$horamajor`).
                    let subUnica = hour.isMajor && macroContext.winningRule.range(of: "Sub unica conc", options: .caseInsensitive) != nil
                    // Before 1955 the last conclusion is held back (`$addconclusio`) and said
                    // only at the very end, below (30 June 2026: St Peter's *Qui vivis* goes
                    // before the Baptist's octave).
                    if subUnica, context.editio != .e1954 {
                        (named, englishCollect) = Self.strippingTrailingDoxologyMacro(named, english: englishCollect)
                    }
                    var oratioUnits: [Unit] = []
                    if macroContext.winningRule.range(of: "Limit.*?Oratio", options: [.regularExpression, .caseInsensitive]) == nil {
                        let precesSaid = sections.contains { ($0.kind == .precesFeriales || $0.kind == .precesDominicales) && !$0.units.isEmpty }
                        oratioUnits = oratioPreamble(
                            precesSaid: precesSaid, resolver: resolver, englishResolver: englishResolver, macroContext: macroContext, winner: winner
                        )
                    } else if context.rite == .dominicanus, hour == .laudes,
                        resolver.sectionExists(path: winner.winningPath, section: "Preces ad Laudes")
                    {
                        // `specials.pl:268-272`: in the Triduum the Order says its *Preces*
                        // (Kyrie, *Christus factus est*, *Mortem autem crucis*) after the
                        // Benedictus, before the collect.
                        func lines(_ resolver: SectionResolver) -> [String] {
                            resolver.resolve(path: winner.winningPath, section: "Preces ad Laudes")
                                .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                        }
                        let english = englishResolver.flatMap { eng in
                            eng.sectionExists(path: winner.winningPath, section: "Preces ad Laudes") ? lines(eng) : nil
                        }
                        oratioUnits = Self.unitsFromLines(lines(resolver), english: english)
                    }
                    oratioUnits.append(contentsOf: Self.unitsFromResolvedText(named, english: englishCollect))
                    // A psalm said within the prayers: the Order's Office of the Dead says Psalm
                    // 145 after the *Pater noster* at Vespers (`Commune/C9` `[Oratio_a_porta]`,
                    // which 1960 omits) and Psalm 129 at Matins, numbered on from the hour's
                    // psalms: "Psalmus 145 [6]", "Psalmus 129 [10]".
                    let psalmsSaid = psalmsCounted(sections)
                    oratioUnits = oratioUnits.flatMap { unit -> [Unit] in
                        guard case .prose(let text, _) = unit, let match = text.firstMatch(of: /^&psalm\((\d+)\)$/) else { return [unit] }
                        let (title, content) = psalmUnits(
                            number: String(match.1), resolver: resolver, macroContext: macroContext, englishResolver: englishResolver
                        )
                        return [.psalmTitle(Self.numberedPsalmTitle(title, psalmsSaid + 1))] + content
                    }
                    // Commemorations only at the major hours (`orationes.pl`, `$horamajor`).
                    if hour.isMajor, officium == .diei, !Self.ruleOmits(rule: macroContext.winningRule, keyword: "Commemoratio") {
                        let before = oratioUnits.count
                        defer { oratioHasCommemorations = oratioUnits.count > before }
                        let commemorationUnits = assembleCommemorations(
                            day: day, month: month, year: year, winningRank: winner.winningRank, resolver: resolver, macroContext: macroContext,
                            englishResolver: englishResolver, winnerPath: winner.winningPath
                        )
                        if subUnica, context.editio == .e1954, !commemorationUnits.isEmpty {
                            oratioUnits = Self.droppingCollectConclusion(oratioUnits)
                        }
                        oratioUnits.append(contentsOf: commemorationUnits)
                    }
                    if hour.isMajor, officium.communeCode != nil, !Self.votivesAsDO {
                        let commemorationUnits = assembleVotiveCommemorations(
                            day: day, month: month, year: year, winner: winner, resolver: resolver, macroContext: macroContext,
                            englishResolver: englishResolver
                        )
                        oratioUnits.append(contentsOf: commemorationUnits)
                    }
                    if hour.isMajor, officium == .parvumBMV {
                        oratioUnits.append(contentsOf: littleOfficeCommemoration(
                            winnerPath: winner.winningPath, resolver: resolver, englishResolver: englishResolver, macroContext: macroContext
                        ))
                    }
                    sections.append(Section(kind: .oratio, units: oratioUnits))
                }
            case "Conclusio" where hour == .laudes && isLitaniaeMajores(
                day: day, month: month, year: year, macroContext: macroContext, winnerPath: winner.winningPath,
                officium: officium, dayWinnerPath: dayWinnerPath
            ):
                let psalmsSaid = psalmsCounted(sections)
                sections.append(contentsOf: assembleLitaniae(
                    resolver: resolver, macroContext: macroContext, englishResolver: englishResolver, psalmsSaid: psalmsSaid
                ))
                litaniaSaid = true
                // The Office of the Dead's own conclusion follows the Litanies (`specials.pl:378`).
                if macroContext.winningRule.range(of: "Special Conclusio", options: .caseInsensitive) != nil { fallthrough }
            case "Conclusio":
                // `specials.pl:378-383`'s own "Special conclusions, e.g. on All Souls'
                // day": when the winning office's own `[Rule]` says `"Special
                // Conclusio"`, the whole group's content is the winning office's own
                // `[Conclusio]` section verbatim, replacing the ordinary skeleton's
                // generic one entirely (not merely appended, and not subject to the
                // ordinary "Omit Conclusio" check below, which this project's alpha
                // scope never sees co-occurring with this flag on any real date).
                // Confirmed real for 2/3 November (All Souls' Day, whichever date wins
                // it that year): `Sancti/11-02`'s own `[Conclusio]` is "Conclusio
                // specialis" / "&Gloria" / "V. Requiéscant in pace. R. Amen.", not the
                // ordinary "Dómine, exáudi... Benedicámus Dómino..." skeleton text.
                if macroContext.winningRule.range(of: "Special Conclusio", options: .caseInsensitive) != nil {
                    // `unitsFromLines`, not `unitsFromResolvedText`: the latter strips
                    // a line's own `V.`/`R.` label unconditionally while building plain
                    // `.prose` units, with no versicle/response pairing at all (every
                    // existing caller's own raw text already had its V./R. intro
                    // supplied separately by the skeleton) — the office's own
                    // `[Conclusio]` section here is the first caller that actually
                    // needs a resolved section's own `V.`/`R.` lines paired.
                    let ownConclusio = resolver.resolve(path: winner.winningPath, section: "Conclusio")
                        .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                    let englishOwnConclusio = englishResolver.flatMap { eng -> [String]? in
                        guard eng.sectionExists(path: winner.winningPath, section: "Conclusio") else { return nil }
                        return eng.resolve(path: winner.winningPath, section: "Conclusio")
                            .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                    }
                    sections.append(Section(kind: .conclusio, units: Self.unitsFromLines(ownConclusio, english: englishOwnConclusio)))
                    specialConclusioSaid = true
                    continue
                }
                guard !Self.ruleOmits(rule: macroContext.winningRule, keyword: "Conclusio") else { continue }
                // Before 1955, when Vespers of the Dead follow (`specials.pl:386-395`): the
                // winner's rule says so at its second Vespers (All Saints, 1 November 2026,
                // not on a Saturday), or the transfer table's `dirge3=11-03;;DA`
                // (`Transfer/e.txt`) puts All Souls' on the Monday after a Sunday 2 November.
                if context.editio == .e1954, hour == .vesperae, !winner.winningRank.communeReference.contains("C9"),
                    (macroContext.winningRule.range(of: "Vesperae Defunctorum", options: .caseInsensitive) != nil && !macroContext.isFirstVespers)
                        || (month == 11 && day == 2 && Computus.dayOfWeek(day: day, month: month, year: year) == 0)
                {
                    func lines(_ r: SectionResolver) -> [String] {
                        r.resolve(path: SectionResolver.prayersPath, section: "DefunctV").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                    }
                    sections.append(Section(kind: .conclusio, units: Self.unitsFromLines(lines(resolver), english: englishResolver.map(lines))))
                    specialConclusioSaid = true
                    continue
                }
                sections.append(Section(kind: .conclusio, units: Self.unitsFromLines(group.lines, english: englishGroups[group.name]?.lines)))
            case "Capitulum Hymnus Versus":
                // `specials.pl:60-81`'s own "Capitulum Versum 2" replacement takes
                // priority over "Omit" when it fires: the whole Capitulum/Hymnus/Versus
                // group is replaced by a single `Versus (In loco Capituli)` section
                // built from the office's own `[Versum 2]` (falling back to Commune's).
                // That replacement content isn't *always* an antiphon-formatted line --
                // confirmed real for 20 April 2025 (Easter Sunday, whose own
                // `Tempora/Pasc0-0.txt` `[Rule]` has a plain, unqualified "Capitulum
                // Versum 2;" -- contradicting an earlier assumption here that no
                // Vespers-relevant date has one unqualified; that assumption held only
                // for Holy Saturday's own "ad Laudes tantum"-qualified rule, not the
                // whole Easter Octave, which chain-extends Pasc0-0's Rule via `Rule: ex
                // Pasc0-0` and so shares it for all eight days): the real fixture's own
                // `[Versum 2]`, "Ant. Hæc dies * quam fecit Dóminus: exsultémus et
                // lætémur in ea.", replaces the normal triad entirely as a single
                // antiphon. But All Souls' own `[Versum 2]` (→ `[Versum 1]` via
                // Commune/C9's own cross-reference) is a genuine `"V. .../R. ..."` pair
                // ("Audívi vocem de cælo dicéntem mihi. / Beáti mórtui qui in Dómino
                // moriúntur.") -- confirmed real for 3 November 2025 (transferred All
                // Souls). An earlier version of this code always built a single
                // `.antiphon` unit regardless, so All Souls' own pair rendered as one
                // prose-like string with a literal "R." embedded, not a real
                // `.versicleResponse`. Detect which shape it is from the first
                // non-blank line, the same way `unitsFromLines` itself distinguishes
                // them, rather than assuming one shape unconditionally.
                if let cv2Qualifier = Self.capitulumVersum2Qualifier(rule: macroContext.winningRule),
                    cv2Qualifier.range(of: "ad Laudes tantum", options: .caseInsensitive) == nil
                {
                    if let versus2 = resolvedLocation(
                        office: winner.winningPath, communeReference: winner.winningRank.communeReference, section: "Versum 2", resolver: resolver,
                        weekName: macroContext.weekName
                    ) {
                        let rawText = resolver.resolve(path: versus2.path, section: versus2.section)
                        let firstNonBlank = rawText.split(separator: "\n", omittingEmptySubsequences: false)
                            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                        if firstNonBlank?.hasPrefix("V.") == true {
                            let lines = rawText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                            let englishLines: [String]? = englishResolver.flatMap { eng -> [String]? in
                                guard eng.sectionExists(path: versus2.path, section: versus2.section) else { return nil }
                                return eng.resolve(path: versus2.path, section: versus2.section)
                                    .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                            }
                            sections.append(Section(kind: .versus, units: Self.unitsFromLines(lines, english: englishLines)))
                        } else {
                            let text = DOMarkers.stripLineLabel(rawText)
                            let english: String? = englishResolver.flatMap { eng in
                                eng.sectionExists(path: versus2.path, section: versus2.section)
                                    ? DOMarkers.stripLineLabel(eng.resolve(path: versus2.path, section: versus2.section)) : nil
                            }
                            sections.append(Section(kind: .versus, units: [.antiphon(text, english: english)]))
                        }
                    }
                    continue
                }
                guard !Self.ruleOmits(rule: macroContext.winningRule, keyword: "Capitulum") else { continue }
                sections.append(contentsOf: assembleCapitulumHymnusVersus(
                    office: winner.winningPath, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver,
                    dayOfWeek: macroContext.dayOfWeek
                ))
            case "Invitatorium" where hour == .matutinum:
                if let matins, let section = assembleInvitatorium(
                    matins: matins, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver
                ) {
                    sections.append(section)
                }
            case "Hymnus" where hour == .matutinum:
                if let matins, let section = assembleMatinsHymn(
                    matins: matins, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver
                ) {
                    sections.append(section)
                }
            case "Psalmi cum lectionibus":
                if let matins {
                    sections.append(contentsOf: assembleMatinsPsalmi(
                        matins: matins, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver,
                        trailing: group.lines, englishTrailing: englishGroups[group.name]?.lines
                    ))
                }
            case "Hymnus":
                sections.append(contentsOf: assembleMinorHymn(
                    hour: hour, winner: winner, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver
                ))
            case "Capitulum Responsorium Versus" where hour == .prima:
                // `$commemoratio{Rule}` (`specprima.pl:119`).
                let engine = Commemorations(corpus: corpus, context: context, calendar: calendar)
                let commemoratio = officium.communeCode == nil ? engine.primeCommemoration(day: day, month: month, year: year)
                    : engine.votiveCommemoratio(
                        hour: hour, day: day, month: month, year: year, votivePath: winner.winningPath, dayWinnerPath: dayWinnerPath, asDO: Self.votivesAsDO
                    )
                let commemoratioRule = commemoratio
                    .map { resolver.resolve(path: $0.path, section: "Rule") } ?? ""
                sections.append(contentsOf: assemblePrimeCapitulum(
                    winner: winner, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver,
                    commemoratioRule: commemoratioRule
                ))
            case "Martyrologium":
                if let pretiosa = assemblePretiosa(winner: winner, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver) {
                    sections.append(pretiosa)
                }
                // The Dominican Prime has no "De Officio Capituli" heading (it is `(rubrica
                // 1960)` in the skeleton), so its lines follow the Pretiosa in this group.
                let units = Self.unitsFromLines(group.lines, english: englishGroups[group.name]?.lines)
                if !units.isEmpty {
                    if let last = sections.last, last.kind == .officiumCapituli {
                        sections[sections.count - 1].units.append(contentsOf: units)
                    } else {
                        sections.append(Section(kind: .officiumCapituli, units: units))
                    }
                }
            case "De Officio Capituli":
                let units = Self.unitsFromLines(group.lines, english: englishGroups[group.name]?.lines)
                if let last = sections.last, last.kind == .officiumCapituli {
                    sections[sections.count - 1].units.append(contentsOf: units)
                } else {
                    sections.append(Section(kind: .officiumCapituli, units: units))
                }
            case "Regula vel Evangelium":
                sections.append(assembleRegulaVelEvangelium(
                    winner: winner, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver,
                    psalmsSaid: psalmsCounted(sections)
                ))
            case "Lectio brevis" where hour == .prima:
                sections.append(assemblePrimeLectio(winner: winner, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver))
            case "Capitulum Responsorium Versus", "Capitulum Versus":
                sections.append(contentsOf: assembleMinorCapitulum(
                    hour: hour, winner: winner, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver
                ))
            case "Lectio brevis":
                sections.append(contentsOf: assembleLectioBrevis(
                    hour: hour, group: group, englishGroup: englishGroups[group.name], resolver: resolver, englishResolver: englishResolver
                ))
            case "Canticum: Nunc dimittis":
                sections.append(assembleNuncDimittis(
                    winner: winner, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver
                ))
            case "Antiphona finalis":
                // `specials.pl:314`: none after the Litanies or a special conclusion.
                if litaniaSaid || specialConclusioSaid { continue }
                sections.append(assembleAntiphonaFinalis(
                    group: group, englishGroup: englishGroups[group.name], resolver: resolver, macroContext: macroContext,
                    englishResolver: englishResolver
                ))
            case "Preces Feriales":
                if let section = assemblePrecesFeriales(
                    winner: winner, month: month, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver
                ) {
                    sections.append(section)
                }
            case "Suffragium" where hour == .laudes || hour == .vesperae:
                // `specials.pl:90-105`: the rule's "Omit … Suffragium" (the Office of the Dead).
                if Self.ruleOmits(rule: macroContext.winningRule, keyword: "Suffragium", atMatins: false) { continue }
                // Nor on a double of the I class, as a Commune is said; DO's greater double has it.
                if officium.communeCode != nil { continue }
                if let section = assembleSuffragium(winner: winner, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver) {
                    // `delconclusio`: the suffrage takes the conclusion, so the last
                    // commemoration ends at its collect (St Paul before Septuagesima's
                    // suffrage, 21 February 2026); a lone collect keeps its own.
                    // Under one conclusion before 1955 the held conclusion isn't said before
                    // the suffrage either (`orationes.pl:614`).
                    let heldConclusion = context.editio == .e1954
                        && macroContext.winningRule.range(of: "Sub unica conc", options: .caseInsensitive) != nil
                    if oratioHasCommemorations || heldConclusion, let index = sections.lastIndex(where: { $0.kind == .oratio }) {
                        sections[index] = Section(kind: .oratio, units: Self.droppingCollectConclusion(sections[index].units))
                    }
                    sections.append(section)
                }
            case "Preces Dominicales et Feriales", "Preces Dominicales":
                // Prime's and Compline's preces under 1954 (`Ordinarium/Prima`, `Completorium`).
                precesDominicalesPart += 1
                if let section = assemblePrecesDominicales(
                    part: precesDominicalesPart, winner: winner, day: day, month: month, year: year, resolver: resolver,
                    macroContext: macroContext, englishResolver: englishResolver
                ) {
                    sections.append(section)
                }
            default:
                continue
            }
        }
        var prelude: [Unit] = []
        let preludeSection = "Prelude \(hour.doName)"
        if resolver.sectionExists(path: winner.winningPath, section: preludeSection) {
            let lines = resolver.resolve(path: winner.winningPath, section: preludeSection)
                .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            let englishLines = englishResolver.map { eng in
                eng.resolve(path: winner.winningPath, section: preludeSection)
                    .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            }
            prelude = Self.unitsFromLines(lines, english: englishLines)
        }
        // `Septuagesima_vesp` (`horas.pl:216-221`) spares the alleluia only on Saturday
        // evening; a feast's first Vespers on another day of Septuagesima week has none
        // (`webdia.pl:684`, over the whole page): the Purification on Sunday 1 February 2026.
        if context.editio == .e1954, hour == .vesperae, macroContext.isFirstVespers, weekName == "Quadp1", macroContext.dayOfWeek != 6 {
            sections = sections.map { Section(kind: $0.kind, units: $0.units.map(Self.strippingAlleluia)) }
        }
        return Hour(sections: sections, prelude: prelude)
    }

    /// `suppress_alleluia` (`LanguageTextTools.pm:39-50`) on one unit, both languages.
    static func strippingAlleluia(_ unit: Unit) -> Unit {
        func strip(_ text: String) -> String {
            text.replacingOccurrences(of: #"[,.]?\s*all[ae]l[uú][ij]a"#, with: "", options: [.regularExpression, .caseInsensitive])
        }
        func strip(_ text: String?) -> String? { text.map { strip($0) } }
        switch unit {
        case .antiphon(let latin, let english): return .antiphon(strip(latin), english: strip(english))
        case .prose(let latin, let english): return .prose(strip(latin), english: strip(english))
        case .versicleResponse(let v, let r, let ve, let re): return .versicleResponse(versicle: strip(v), response: strip(r), versicleEnglish: strip(ve), responseEnglish: strip(re))
        case .verse(let reference, let a, let b, let ae, let be):
            return .verse(reference: reference, firstHalf: strip(a), secondHalf: strip(b), firstHalfEnglish: strip(ae), secondHalfEnglish: strip(be))
        default: return unit
        }
    }

    // MARK: - Skeleton grouping

    struct SkeletonGroup {
        var name: String
        var lines: [String]
    }

    /// Splits the skeleton's resolved lines at each `#Name` marker
    /// (`RawSectionParser`'s doc comment on `Ordinarium` files explains why these
    /// survive as literal content rather than being a parse-time header syntax).
    static func groupSkeletonLines(_ lines: [String]) -> [SkeletonGroup] {
        var groups: [SkeletonGroup] = []
        for line in lines {
            if line.hasPrefix("#") {
                groups.append(SkeletonGroup(name: String(line.dropFirst()).trimmingCharacters(in: .whitespaces), lines: []))
            } else if !groups.isEmpty {
                groups[groups.count - 1].lines.append(line)
            }
        }
        return groups
    }

    /// Converts a flat list of already-macro-resolved lines into `Unit`s: pairs
    /// consecutive `V.`/`R.` lines into `.versicleResponse`, splits a `*`-containing
    /// line into `.verse` halves (covers the `&Gloria`/`&Deus_in_adjutorium` doxology,
    /// which uses the identical convention), and treats everything else as `.prose`
    /// after stripping DO's own presentational line labels.
    ///
    /// `englishLines` is the *same skeleton*, resolved against an English-backed
    /// `SectionResolver` instead — the Introductio/Conclusio prayers are fixed text
    /// (`Deus in adiutorium`, `Dominus vobiscum`, etc.), so the skeleton structure
    /// (line count, blank-line positions, which lines are `V.`/`R.` pairs) is identical
    /// regardless of language, and each non-blank Latin line pairs positionally with
    /// the English line at the same index. If the non-blank counts don't match (a
    /// signal something about that assumption broke for this particular date), English
    /// is dropped entirely for this call rather than risk pairing the wrong lines.
    static func unitsFromLines(_ lines: [String], english englishLines: [String]? = nil) -> [Unit] {
        // Beta 2: DO's `_` block separators are layout, never text; `{:…:}` chant markers
        // (the Marian antiphons) are dropped as DO's page drops them; a line wholly in
        // `/:…:/` small print is a rubric ("Examen conscientiæ…", Compline).
        func cleaned(_ line: String) -> String? {
            var text = line.replacingOccurrences(of: #"\{:[^}]*:\}"#, with: "", options: .regularExpression)
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed == "_" { return nil }
            if trimmed.hasPrefix("/:"), trimmed.hasSuffix(":/"), !trimmed.dropFirst(2).contains("/:") {
                text = "!" + String(trimmed.dropFirst(2).dropLast(2))
                    .replacingOccurrences(of: "«", with: "").replacingOccurrences(of: "»", with: "")
            } else {
                // Inline small print keeps its words ("/:(percutit sibi pectus):/"), and
                // `+++` is DO's ✙︎ (`webdia.pl:492-502`, `setcross`).
                // `++` is DO's plain red cross (`webdia.pl:498-502`): *Dómine, lábia + mea*.
                // Beta 6: inline small print is a direction, marked as an inline rubric so
                // the app draws it red (the *Te Deum*'s English, "/:bow head:/ Holy, Holy,
                // Holy", has no brackets for `InlineRubrics` to find).
                text = text.replacingOccurrences(of: #"/:(.*?):/"#, with: "\(InlineRubrics.start)$1\(InlineRubrics.end)", options: .regularExpression)
                    .replacingOccurrences(of: "/:", with: "").replacingOccurrences(of: ":/", with: "")
                    .replacingOccurrences(of: " +++ ", with: " ✙︎ ").replacingOccurrences(of: " ++ ", with: " + ")
            }
            return text
        }
        // DO prefixes a blessing or absolution with a red "Benedictio."/"Absolutio." label
        // (`horas.pl:142-146` translates it). It isn't liturgical text, so it isn't shown
        // (`CLAUDE.md`: no explanatory text in the office).
        func withoutLabel(_ line: String) -> String {
            for label in ["Benedictio.", "Absolutio.", "Benediction.", "Absolution."] where line.hasPrefix(label) {
                return String(line.dropFirst(label.count)).trimmingCharacters(in: .whitespaces)
            }
            return line
        }
        let nonBlank = lines.compactMap(cleaned).map(withoutLabel)
        let englishNonBlank = englishLines?.compactMap(cleaned).map(withoutLabel)
        let english = (englishNonBlank?.count == nonBlank.count) ? englishNonBlank : nil

        var units: [Unit] = []
        var i = 0
        while i < nonBlank.count {
            let line = nonBlank[i]
            let englishLine = english?[i]
            if DOMarkers.isRubricLine(line) {
                // `%Laudes%` is DO's link to another hour (`webdia.pl`), shown as the word.
                func tidy(_ text: String) -> String {
                    DOMarkers.stripRubricMarkers(text).replacingOccurrences(of: "%", with: "")
                        .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
                }
                units.append(.rubric(tidy(line), english: englishLine.map(tidy)))
                i += 1
            } else if line.hasPrefix("V.") && i + 1 < nonBlank.count && nonBlank[i + 1].hasPrefix("R.") {
                units.append(.versicleResponse(
                    versicle: DOMarkers.stripLineLabel(line), response: DOMarkers.stripLineLabel(nonBlank[i + 1]),
                    versicleEnglish: englishLine.map(DOMarkers.stripLineLabel),
                    responseEnglish: english.map { DOMarkers.stripLineLabel($0[i + 1]) }
                ))
                i += 2
            } else if line.hasPrefix("Ant. ") {
                // An antiphon, as a special hour writes it out (the Little Office's little
                // hours, `Commune/C12`'s `[Special Prima]`): set as an antiphon, not a verse.
                func text(_ line: String) -> String {
                    String(line.dropFirst(line.hasPrefix("Ant. ") ? 5 : 0)).trimmingCharacters(in: .whitespaces)
                }
                units.append(.antiphon(text(line), english: englishLine.map(text)))
                i += 1
            } else if line.contains(" * ") {
                let (first, second) = Psalm.splitHalves(DOMarkers.stripLineLabel(line))
                let englishSplit = englishLine.map { Psalm.splitHalves(DOMarkers.stripLineLabel($0)) }
                units.append(.verse(
                    reference: "", firstHalf: first, secondHalf: second,
                    firstHalfEnglish: englishSplit?.first, secondHalfEnglish: englishSplit?.second
                ))
                i += 1
            } else {
                units.append(.prose(DOMarkers.stripLineLabel(line), english: englishLine.map(DOMarkers.stripLineLabel)))
                i += 1
            }
        }
        return units
    }

    /// `s/\s*\*\s*/ /` without `/g` (`orationes.pl:818`): the first asterisk and the
    /// spaces around it become one space.
    /// `orationes.pl:136-145`: "deletes added commemoratio unless in laudes and vespera"
    /// -- a collect with a commemoration chained into its own section (St Paul's
    /// Conversion chains St Peter's) is cut at the `!Commemoratio` line at the other
    /// hours, and at Lauds when the chained one is "de præcedenti/sequenti".
    static func withoutAddedCommemoration(_ text: String, hour: CanonicalHour) -> String {
        guard hour != .vesperae,
            let marker = text.range(of: #"!(Commemoratio|Commemoration)"#, options: [.regularExpression, .caseInsensitive])
        else { return text }
        if hour == .laudes, text.range(of: "precedenti|sequenti", options: [.regularExpression, .caseInsensitive]) == nil { return text }
        var prelude = String(text[..<marker.lowerBound])
        if hour == .laudes, let cut = prelude.range(of: "precedenti|sequenti", options: [.regularExpression, .caseInsensitive]) {
            prelude = String(prelude[..<cut.lowerBound])
        }
        return prelude.replacingOccurrences(of: #"\s*_\s*$"#, with: "", options: .regularExpression)
    }

    static func removingFirstAsterisk(_ text: String) -> String {
        guard let range = text.range(of: #"\s*\*\s*"#, options: .regularExpression) else { return text }
        return text.replacingCharacters(in: range, with: " ")
    }

    /// `gethymn`'s doxology (`specials/hymni.pl:47-52`, `doxology` `:125-160`): under every
    /// version but the 1960 family, the hymn's doxology, marked by a `*`, gives way to the
    /// one the office names (its own `[Doxology]`, its rule's `Doxology=`, or the
    /// commemorated office's), the Nativity's within the octaves of the Assumption and the
    /// Immaculate Conception (Sundays excepted for the latter), else the season's. Under
    /// 1960 the text is returned as it is.
    func withDoxology(
        _ hymn: String, office: String, rule: String, commemoratioRule: String = "", macroContext: MacroContext, resolver: SectionResolver
    ) -> String {
        guard context.editio == .e1954, hymn.contains("*") else {
            // *Hymni antiqui* under 1962, where DO leaves Epiphany's hymns the revised
            // doxology (`docs/hymni-antiqui.md` §3); the older one has English of its own.
            guard context.hymniAntiqui, context.rite == .romanus, SectionResolver.correctsDOErrors, let star = hymn.firstIndex(of: "*"),
                ["Hymnus Laudes", "Hymnus Vespera"].contains(where: { resolver.resolve(path: "Sancti/01-06", section: $0) == hymn })
            else { return hymn }
            return String(hymn[..<star]) + resolver.resolve(path: "Psalterium/Doxologies", section: "EpiT")
        }
        var dox = ""
        var named = false
        // DO reads tomorrow's office while `$dayofweek` is tomorrow's and caches it, so at
        // first Vespers and Compline its conditions see tomorrow's weekday: All Saints'
        // `[Doxology] (rubrica divino et mense 10 et feria 2)`, Christ the King's, on
        // Sunday 31 October 2027 (`$month` is still today's).
        var ownResolver = resolver
        if macroContext.isFirstVespers, macroContext.hour == .vesperae || macroContext.hour == .completorium, macroContext.year > 0 {
            let next = Computus.addDays(1, day: macroContext.day, month: macroContext.month, year: macroContext.year)
            ownResolver.context.feria = Computus.dayOfWeek(day: next.day, month: next.month, year: next.year) + 1
            ownResolver.context.mense = macroContext.month    // `$month` stays today's
        }
        if ownResolver.sectionExists(path: office, section: "Doxology") {
            dox = ownResolver.resolve(path: office, section: "Doxology")
            named = true
        } else {
            var dname = ""
            // At Compline DO's `$day` and `$month` are today's again: the Saturday before Advent
            // III's Compline is within 9-15 December, *Qui natus es de Vírgine* (15 December 2029).
            let compline = macroContext.hour == .completorium && macroContext.year > 0
            let day = compline ? macroContext.day : macroContext.officeDay, month = compline ? macroContext.month : macroContext.officeMonth
            // DO's `$commemoratio`: the first office commemorated today, unless the caller names one.
            var commemoratioRule = commemoratioRule
            // At Compline before 1955, `$commemoratio` is the evening's: the concurrent office,
            // else today's first commemoration (the Sacred Heart's octave under St Ephrem, 17
            // June 2026: *Qui Corde fundis grátiam*). So at Vespers: under St Barnabas, with St
            // John of St Facundus commemorated *de sequenti*, the octave's doxology isn't
            // taken (11 June 2029).
            if commemoratioRule.isEmpty, macroContext.year > 0, Officium.isVotiveCommune(office) {
                let engine = Commemorations(corpus: corpus, context: context, calendar: calendar)
                let latin = SectionResolver(corpus: corpus, context: resolver.context)
                if let c = engine.votiveCommemoratio(
                    hour: macroContext.hour, day: macroContext.day, month: macroContext.month, year: macroContext.year, votivePath: office,
                    dayWinnerPath: macroContext.dayWinnerPath, asDO: Self.votivesAsDO
                ), latin.sectionExists(path: c.path, section: "Rule") {
                    commemoratioRule = latin.resolve(path: c.path, section: "Rule")
                }
            } else if commemoratioRule.isEmpty, context.editio == .e1954, macroContext.hour == .completorium || macroContext.hour == .vesperae,
                macroContext.year > 0
            {
                let vespers = Commemorations(corpus: corpus, context: context, calendar: calendar)
                    .divinoAfflatuVespers(day: macroContext.day, month: macroContext.month, year: macroContext.year)
                // DO reads `$commemoratio{Rule}` from the Latin file in both columns: the
                // English C10 has no *Doxology=Nat* (10 July 2026, before Our Lady's Saturday).
                let latin = SectionResolver(corpus: corpus, context: resolver.context)
                if let c = vespers?.concurrent ?? vespers?.commemorations.first(where: { $0.winnersSection == nil && $0.ind == 3 }),
                    latin.sectionExists(path: c.path, section: "Rule")
                {
                    commemoratioRule = latin.resolve(path: c.path, section: "Rule")
                }
            } else if commemoratioRule.isEmpty, macroContext.year > 0,
                let first = Commemorations(corpus: corpus, context: context, calendar: calendar)
                    .laudsCommemorations(day: macroContext.day, month: macroContext.month, year: macroContext.year).first,
                resolver.sectionExists(path: first.path, section: "Rule")
            {
                commemoratioRule = resolver.resolve(path: first.path, section: "Rule")
            }
            if let match = rule.firstMatch(of: /(?i)Doxology=([a-z]+)/) {
                dname = String(match.1)
            } else if !macroContext.winningRank.title.contains("Adventus"), let match = commemoratioRule.firstMatch(of: /(?i)Doxology=([a-z]+)/) {
                dname = String(match.1)
            } else if (month == 8 && day > 15 && day < 23) || (month == 12 && day > 8 && day < 16 && macroContext.dayOfWeek > 0) {
                dname = "Nat"
            } else {
                dname = Self.tempora(
                    editio: context.editio, caller: "Doxology", weekName: macroContext.weekName, dayOfWeek: macroContext.dayOfWeek, day: day,
                    officeTitle: macroContext.winningRank.title
                )
            }
            if !dname.isEmpty {
                named = true
                // `hymni.pl:154`: with the older hymns, the older doxology where there is one.
                if context.readsOldHymns, resolver.sectionExists(path: "Psalterium/Doxologies", section: dname + "T") { dname += "T" }
                if resolver.sectionExists(path: "Psalterium/Doxologies", section: dname) {
                    dox = resolver.resolve(path: "Psalterium/Doxologies", section: dname)
                }
            }
        }
        guard named, let star = hymn.firstIndex(of: "*") else { return hymn }
        return String(hymn[..<star]) + dox
    }

    /// Whether tomorrow is All Souls' day, before 1955: 2 November unless a Sunday, else
    /// Monday 3 November. Its Compline is then All Souls' (`horascommon.pl:297-305`,
    /// `:330-335`: All Saints yields its Compline unless on a Saturday): Tuesday 1
    /// November 2044 and Sunday 2 November 2025 end with it.
    static func isEveOfAllSouls(day: Int, month: Int, year: Int) -> Bool {
        let tomorrow = Computus.addDays(1, day: day, month: month, year: year)
        let weekday = Computus.dayOfWeek(day: tomorrow.day, month: tomorrow.month, year: tomorrow.year)
        return tomorrow.month == 11 && ((tomorrow.day == 2 && weekday != 0) || (tomorrow.day == 3 && weekday == 1))
    }

    /// `specials.pl:106-118`: before 1955, an hour whose *Incipit* is omitted (the
    /// Triduum, the Office of the Dead) opens with *Pater noster* and *Ave Maria* said
    /// silently, and the *Credo* at Matins and Prime; not in the Little Office.
    func secretoIncipit(hour: CanonicalHour, winner: OccurrenceResult?, resolver: SectionResolver, englishResolver: SectionResolver?) -> Section? {
        guard context.editio == .e1954, !(winner?.winningPath.contains("C12") ?? false) else { return nil }
        var macros = [hour == .laudes ? "$rubrica Secreto a Laudibus" : "$rubrica Secreto", "$Pater noster", "$Ave Maria"]
        if hour == .matutinum || hour == .prima { macros.append("$Credo") }
        func lines(_ resolver: SectionResolver) -> [String] {
            macros.flatMap { resolver.expandMacroLine($0).split(separator: "\n", omittingEmptySubsequences: false).map(String.init) }
        }
        return Section(kind: .introductio, units: Self.unitsFromLines(lines(resolver), english: englishResolver.map(lines)))
    }

    /// `$duplex` (`horascommon.pl:1629-1637`), from `$dayname[1]`, the winner's title and
    /// rank name: 1 for an office that isn't a double, 2 for a semidouble, 3 for a double.
    static func duplexDegree(_ rank: OfficeRank) -> Int {
        let name = "\(rank.title) \(rank.degreeLabel)"
        if name.range(of: "duplex", options: .caseInsensitive) == nil { return 1 }
        return name.range(of: "semiduplex", options: .caseInsensitive) != nil ? 2 : 3
    }

    /// `$duplexf`: whether the antiphons are said whole before the psalms (doubled). Under
    /// the 1960 rubrics always; under 1954 only at Matins, Lauds and Vespers of a double
    /// (`specmatins.pl:224`, `specials/psalmi.pl:14-19`, not for the Office of the Dead
    /// or by *Matins simplex*), and at the Benedictus and Magnificat of a double or with
    /// the O antiphons (`horas.pl:521-555`); never at the little hours or Compline.
    func antiphonsDoubled(hour: CanonicalHour, winner: OccurrenceResult?, rule: String = "", canticle: Bool = false) -> Bool {
        antiphonsDoubled(hour: hour, rank: winner?.winningRank, path: winner?.winningPath ?? "", rule: rule, canticle: canticle)
    }

    func antiphonsDoubled(hour: CanonicalHour, rank: OfficeRank?, path: String, rule: String = "", canticle: Bool = false) -> Bool {
        guard context.editio == .e1954 else { return true }
        guard hour != .completorium, let rank else { return false }
        // The votive Office of the Dead is a double whatever the day (`horascommon.pl:1829-1834`
        // makes it one below rank 3, and the 1954 pages show it doubled on every day).
        let double = Self.duplexDegree(rank) > 2 || path.range(of: #"/C9$"#, options: .regularExpression) != nil
        switch hour {
        case .laudes, .vesperae:
            return double && (canticle || !path.contains("C12"))
        case .matutinum:
            return double && rule.range(of: "Matins simplex", options: .caseInsensitive) == nil && !path.contains("C12")
        default:
            return false
        }
    }

    /// How many psalms the hour has numbered so far, for a psalm said later in it
    /// (`&psalm(50)` in the Triduum's prayers, Psalm 116 after Prime's reading, the
    /// Litanies' psalm). DO's counter (`horasscripts.pl:638`) skips the Gospel canticles
    /// (231-233), which carry no number, so under 1954 only numbered titles count. The 1962
    /// and Dominican offices keep the count by title they were audited with.
    func psalmsCounted(_ sections: [Section]) -> Int {
        sections.flatMap(\.units).filter { unit in
            guard case .psalmTitle(let title, _) = unit, title.hasPrefix("Psalmus") || title.hasPrefix("Canticum") else { return false }
            return context.editio != .e1954 || title.range(of: #" \[\d+\]"#, options: .regularExpression) != nil
        }.count
    }

    /// What `antetpsalm` shows before the psalm when the antiphons aren't doubled
    /// (`specials/psalmi.pl:676-686`): the antiphon up to its asterisk, a final comma made
    /// a full stop, and one ending in a letter given a full stop (`horas.pl:139`).
    static func antiphonIncipit(_ antiphon: String) -> String {
        var text = antiphon.replacingOccurrences(of: #"\s+\*.*"#, with: "", options: .regularExpression)
        if text.hasSuffix(",") { text = String(text.dropLast()) + "." }
        if let last = text.last, last.isLetter || last.isNumber { text += "." }
        return text
    }

    /// The antiphon as repeated after its psalm or canticle: DO's `antetpsalm` keeps
    /// `$lastant = ($ant =~ s/\* //r)` (`specials/psalmi.pl:688`, the Magnificat going
    /// through the same routine from `horas.pl:508`'s `canticum`), so the repeat has no
    /// asterisk, and no dagger, which only the opening antiphon carries. The alpha
    /// repeated the opening form; B1-M4's coverage audit found the difference.
    static func closingAntiphon(_ antiphon: String) -> String {
        guard let star = antiphon.range(of: "* ") else { return antiphon }
        return antiphon.replacingCharacters(in: star, with: "")
    }

    /// What `oratio()` says before the first collect (`specials/orationes.pl:152-213`),
    /// unless the office's `[Rule]` has `Limit … Oratio` (`:152`, the Triduum):
    /// - with a priest, *Dóminus vobíscum* / *Et cum spíritu tuo* (`&Dominus_vobiscum`);
    /// - otherwise *Dómine, exáudi…* / *Et clamor meus…*, or, when the *preces feriales*
    ///   were said, the `[Dominus]` prayer's fifth line instead, the rubric that the second
    ///   *Dómine, exáudi* is left out (`:196-200`, `$text[4]`);
    /// - then *Orémus* (`:212-213`).
    /// The alpha rendered only the collects here; B1-M4's coverage audit found DO's page
    /// shows these on every date, in both columns.
    func oratioPreamble(
        precesSaid: Bool, resolver: SectionResolver, englishResolver: SectionResolver?, macroContext: MacroContext,
        winner: OccurrenceResult? = nil
    ) -> [Unit] {
        func dominusLines(_ resolver: SectionResolver) -> [String] {
            resolver.resolve(path: SectionResolver.prayersPath, section: "Dominus")
                .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        }
        let latin = dominusLines(resolver)
        let english = englishResolver.map(dominusLines)
        var units: [Unit] = []
        // `orationes.pl:160-179`: the Dominican office says *Kýrie* and a silent *Pater
        // noster* before the collect, at every hour, on days below III class and on vigils,
        // except Christmas Eve, Eastertide and 2-5 January (2 January's office is
        // `Tempora/Nat02`, so it has them).
        if let winner, context.rite == .dominicanus {
            let rank = winner.winningRank
            let dayName = rank.title + " " + rank.degreeLabel
            // `horascommon.pl:889-893`: Ash Wednesday's second Vespers rank 2.99 outside 1955/1960.
            let ashWednesdayVespers = macroContext.hour == .vesperae && !macroContext.isFirstVespers && winner.winningPath.contains("Quadp3-3")
            if Self.loadedRank(rank, day: macroContext.officeDay, editio: context.editio) < 3 || dayName.contains("Vigil") || ashWednesdayVespers,
                winner.winningPath.range(of: "12-24|Pasc|01-0[2-5]", options: .regularExpression) == nil
            {
                func lines(_ resolver: SectionResolver) -> [String] {
                    ["$Kyrie", "$pater secreto"].flatMap {
                        resolver.expandMacroLine($0).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                    }
                }
                units.append(contentsOf: Self.unitsFromLines(lines(resolver), english: englishResolver.map(lines)))
            }
        }
        if !macroContext.priest && precesSaid {
            if latin.count >= 5 {
                units.append(.rubric(Self.plainRubric(latin[4]), english: english.flatMap { $0.count >= 5 ? Self.plainRubric($0[4]) : nil }))
            }
        } else if latin.count >= 4 {
            let pick = macroContext.priest ? [0, 1] : [2, 3]
            units.append(contentsOf: Self.unitsFromLines(pick.map { latin[$0] }, english: english.flatMap { lines in
                lines.count >= 4 ? pick.map { lines[$0] } : nil
            }))
        }
        if let latin = oremus(resolver) { units.append(.prose(latin, english: englishResolver.flatMap(oremus))) }
        return units
    }

    /// The `$Oremus` line, "Orémus." / "Let us pray." (`Prayers.txt` `[Oremus]`), or
    /// `nil` in a corpus without that prayer (a synthetic test corpus), rather than a
    /// "missing" placeholder.
    func oremus(_ resolver: SectionResolver) -> String? {
        guard resolver.sectionExists(path: SectionResolver.prayersPath, section: "Oremus") else { return nil }
        let line = resolver.resolve(path: SectionResolver.prayersPath, section: "Oremus")
            .split(separator: "\n").first.map(String.init) ?? ""
        return DOMarkers.stripLineLabel(line)
    }

    /// A small-print rubric line as DO's page shows it: `/:…:/` marks and «» quotes gone.
    static func plainRubric(_ line: String) -> String {
        line.replacingOccurrences(of: "/:", with: "").replacingOccurrences(of: ":/", with: "")
            .replacingOccurrences(of: "«", with: "").replacingOccurrences(of: "»", with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    /// Strips a resolved collect's own closing-doxology macro expansion (the `"Qui
    /// vivis..."`/`"Per Dóminum..."` line, plus its own following `"Amen."` response) --
    /// used only for `orationes.pl:216-222`'s own "Sub unica conclusione" case, where
    /// 1960 drops the *main* collect's own closing macro reference entirely before it's
    /// ever resolved (`$w =~ s/\$(Per|Qui) .*?\n//`, operating on the raw, unresolved
    /// text -- the substitution only ever touches the literal macro-reference line
    /// itself, never anything chained after it) rather than moving it, letting the
    /// chain's own final commemoration supply the one and only conclusion at its own
    /// end instead. Operating on the *resolved* text here (this project's
    /// `SectionResolver` has no public "raw, before macro expansion" fetch): finds the
    /// *first* line starting `"Qui "` or `"Per "` (matching the real regex's own
    /// alternation, after stripping its own leading `r. `/`v. ` drop-cap label --
    /// confirmed real: `Sancti/02-22.txt`'s own resolved `[Oratio]` reads `"r. Qui vivis
    /// et regnas..."`, not a bare `"Qui "` line) and removes only that line and its own
    /// immediately-following `"Amen."` response — *not* `lastIndex`, which would
    /// instead find and strip the *chain's own final* doxology (real example: this
    /// office's own chained `Commemoratio S. Pauli` collect ends the *same* way,
    /// "...r. Per Dóminum...R. Amen.", so a last-match search removes exactly the wrong
    /// one).
    ///
    /// DO strips the *unresolved* `$Per …`/`$Qui …` line, the same in every language; here
    /// the lines are found in the resolved Latin by their opening words and the same
    /// lines are removed from the English, whose resolved text lines up with the Latin
    /// line for line (B1-M4: matching "Per"/"Qui" in English found nothing, so the
    /// English collect of such a feast was dropped).
    static func strippingTrailingDoxologyMacro(_ text: String, english: String?) -> (latin: String, english: String?) {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let index = lines.firstIndex(where: { line in
            let stripped = DOMarkers.stripLineLabel(line)
            return stripped.hasPrefix("Qui ") || stripped.hasPrefix("Per ")
        }) else { return (text, english) }
        var removeCount = 1
        if index + 1 < lines.count, DOMarkers.stripLineLabel(lines[index + 1]).hasPrefix("Amen") {
            removeCount += 1
        }
        let range = index..<min(index + removeCount, lines.count)
        lines.removeSubrange(range)
        let englishStripped = english.flatMap { english -> String? in
            var englishLines = english.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            guard englishLines.count == lines.count + range.count else { return nil }
            englishLines.removeSubrange(range)
            return englishLines.joined(separator: "\n")
        }
        return (lines.joined(separator: "\n"), englishStripped)
    }

    /// Cleans a resolved multi-line prose block (a collect, e.g.) into one `.prose` unit
    /// per non-blank line, each with its own DO presentational label stripped. The
    /// `$Per Dominum` ending embeds a decorative lowercase `r.` continuation and a real
    /// `R.` response as separate lines within the *same* collect — DO's own rendering
    /// puts its `℟.` glyph directly between the collect's own end and "Amen." with no
    /// separating punctuation (confirmed against the real oracle fixture for 16
    /// September 2026), so keeping each source line as its own unit (rather than joining
    /// them into one string) is what keeps "Amen." independently findable there. Not
    /// `unitsFromLines`' full treatment (versicle/response pairing, `*`-verse
    /// splitting) — right for the skeleton, overkill for what's always plain prose here.
    /// `english`: the same collect resolved against an English-backed resolver — paired
    /// line-for-line with the Latin lines when the (post-filtering) line counts match,
    /// matching `CLAUDE.md`'s "everything else by whole unit" alignment rule for prose
    /// (a collect's `$Per Dominum` ending is its own separate line/unit on both sides,
    /// per `HourAssembler`'s own doc comment on why this doesn't join into one string).
    static func unitsFromResolvedText(_ text: String, english: String? = nil) -> [Unit] {
        // A bare `_`-only line is DO's own general block-break marker (the same
        // convention `hymnStanzas` already treats as a stanza boundary, dropped rather
        // than shown) -- real example, `Sancti/02-22`'s own `[Oratio]`: a lone `_` line
        // sits between the main collect's own `$Qui vivis` ending and the `@...
        // :Commemoratio4` cross-reference that follows it, purely to separate the two
        // blocks. Previously rendered as a literal `"_"` line of its own, since this
        // function's own blank-line filter only ever checked for *empty* lines.
        func isBlockBreak(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespaces) == "_" }
        let latinLines = text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { DOMarkers.stripLineLabel(String($0)) }
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !isBlockBreak($0) }
        let englishLines = english?.split(separator: "\n", omittingEmptySubsequences: false)
            .map { DOMarkers.stripLineLabel(String($0)) }
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !isBlockBreak($0) }
        let paired = (englishLines?.count == latinLines.count) ? englishLines : nil

        // A collect can carry its own inline `!text` rubric note (`do-format.md`'s
        // `!text` -> red rubric line convention) -- real example, `Quad6-6r`'s own
        // `[Oratio Matutinum]`: "!Et sub silentio concluditur" between Holy Saturday
        // Vespers' own collect and its "Per eúndem..." ending. Previously rendered as
        // plain prose with the leading "!" shown literally, since this function (unlike
        // `unitsFromLines`) never checked `DOMarkers.isRubricLine`.
        // A line wholly in `/:…:/` small print is a rubric too, as in `unitsFromLines`: the
        // Dominican Holy Thursday's "Non dicitur «Qui tecum,» …" after the collect.
        func smallPrint(_ line: String) -> String? {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("/:"), trimmed.hasSuffix(":/"), !trimmed.dropFirst(2).contains("/:") else { return nil }
            return String(trimmed.dropFirst(2).dropLast(2)).replacingOccurrences(of: "«", with: "").replacingOccurrences(of: "»", with: "")
                .trimmingCharacters(in: .whitespaces)
        }
        return latinLines.enumerated().map { index, line in
            if let rubric = smallPrint(line) {
                return .rubric(rubric, english: (paired?[index]).map { smallPrint($0) ?? $0 })
            }
            if DOMarkers.isRubricLine(line) {
                return .rubric(DOMarkers.stripRubricMarkers(line), english: (paired?[index]).map(DOMarkers.stripRubricMarkers))
            }
            return .prose(line, english: paired?[index])
        }
    }

    // MARK: - Commune fallback

    /// The `(path, section)` that actually satisfies a Commune-fallback lookup for
    /// Latin — office first, then Commune — so a caller needing the *same* content in
    /// another language can query that exact location instead of re-running its own
    /// fallback chain. Confirmed necessary against the real bilingual fixture for 16
    /// September 2026: `Commune/C3.txt`'s English tree has no `[Oratio 3]` at all (only
    /// the plain `[Oratio]`), and DO's own real behaviour when a language lacks a
    /// specific section entirely is to leave that piece in Latin — not substitute a
    /// *different*, wrong section (the plain English `[Oratio]`, an unrelated collect)
    /// in the requested language. Re-deriving English's own independent fallback chain
    /// (indexed, then plain) did exactly that; querying English at Latin's own winning
    /// `(path, section)` and returning `nil` when it's absent there instead matches DO.
    /// Follows `office`'s own content first, then its Commune reference — daisy-chaining
    /// through as many further `;;ex|vide ...`-tagged "Pseudo-Commune" hops as needed,
    /// capped at 5 total like `getproprium`'s own `$loopcounter < 5`
    /// (`specials.pl:474-508`: "if Pseudo-Commune ex Sancti, ensure daisy-chained
    /// references work"). Real, confirmed example: `Tempora/Nat02` ("Die Secunda
    /// Ianuarii") has no `[Hymnus Vespera]` of its own, and its own `[Rank]` names
    /// `"vide Sancti/01-01"` — but `Sancti/01-01` (In Circumcisione Domini) *also* has
    /// none of its own, and its own 1960-rubric `[Rank]` names a further
    /// `"ex Sancti/12-25"` (Christmas Day) — which finally has the real hymn ("Iesu,
    /// Redémptor ómnium..."). A single-hop version stopped at `Sancti/01-01`, found
    /// nothing, and gave up. Found via a full 2025-2040 sweep: this single-hop gap left
    /// ~3,900 days' worth of Hymnus (and, through the same shared lookup, a large share
    /// of Capitulum/Versus/Oratio/Magnificat-antiphon) content wrong across every date
    /// whose commune chain needed more than one hop.
    func resolvedLocation(
        office: String, communeReference: String, section: String, resolver: SectionResolver, weekName: String
    ) -> (path: String, section: String)? {
        if resolver.sectionExists(path: office, section: section) { return (office, section) }
        return Self.communeChainLocation(communeReference: communeReference, section: section, resolver: resolver, weekName: weekName)
    }

    /// The Commune-daisy-chain half of `resolvedLocation`, factored out so
    /// `oratioLocation` can reuse the exact same chain-walking without re-checking the
    /// office's own content first (its own real priority order needs the office check
    /// done differently — see its own doc comment).
    static func communeChainLocation(
        communeReference: String, section: String, resolver: SectionResolver, weekName: String
    ) -> (path: String, section: String)? {
        var reference = communeReference
        var hops = 0
        while hops < 5 {
            guard let candidatePath = Self.paschalCommuneFallbackPath(reference, weekName: weekName, resolver: resolver) else { return nil }
            if resolver.sectionExists(path: candidatePath, section: section) { return (candidatePath, section) }

            guard let nextReference = OfficeRank(rankFieldValue: resolver.resolveRank(path: candidatePath))?.communeReference,
                !nextReference.isEmpty, nextReference != reference
            else { return nil }
            reference = nextReference
            hops += 1
        }
        return nil
    }

    /// Ports `orationes.pl:63-82`'s own real priority order for the main Oratio — subtly
    /// different from `resolvedLocation`'s "one section, office-then-commune" shape, and
    /// wrong to model as a simple `resolvedLocation(section: indexed) ??
    /// resolvedLocation(section: plain)` fallback (this project's own earlier code did
    /// exactly that): the *office's own* indexed `[Oratio N]` only overrides the
    /// *office's own* plain `[Oratio]` (`$w = $w{Oratio}; ... elsif (!$w ||
    /// exists($winner{"Oratio $ind"})) { $w = $w{"Oratio $ind"}; }` — both read from
    /// `%winner`, never the Commune, at this stage) — the Commune is only ever consulted
    /// afterwards, and only if the office has *neither* (`if (!$w) { ... look in commune
    /// ... }`), trying the Commune's own indexed Oratio first, then the *opposite*
    /// Vespers/Laudes index (`$i = 4 - $i`), then finally the Commune's own plain one.
    ///
    /// The earlier, wrong ordering let a Commune's own generic indexed Oratio (e.g.
    /// `Commune/C2`'s own `[Oratio 3]`, a "Common of Several Martyrs" collect with no
    /// name substituted in) win over the *office's own* plain `[Oratio]` even when that
    /// office's own file had a perfectly good one — confirmed real for 20 January 2025
    /// (Ss. Fabian and Sebastian): `Sancti/01-20`'s own plain `[Oratio]` is `@Commune/
    /// C2::s/beáti N\. Mártyris tui atque Pontíficis/beatórum Mártyrum tuórum Fabiáni et
    /// Sebastiáni/` (a same-file-resolvable, name-substituted collect this project's own
    /// resolver already handles correctly *when actually reached*), but the previous
    /// priority order found `Commune/C3`'s own generic `[Oratio 3]` first instead (Ss.
    /// Fabian and Sebastian's own `[Rank]` names `"vide C3"`), rendering the wrong,
    /// unsubstituted "N. et N." text. Found via a full 2025-2040 content audit as the
    /// single largest share of the ~1,176 remaining Oratio mismatches at the time.
    func oratioLocation(
        office: String, communeReference: String, ind: Int, resolver: SectionResolver, weekName: String
    ) -> (path: String, section: String)? {
        if resolver.sectionExists(path: office, section: "Oratio \(ind)") { return (office, "Oratio \(ind)") }
        if resolver.sectionExists(path: office, section: "Oratio") { return (office, "Oratio") }

        // Under Divino Afflatu an octave day's `vide Sancti/11-01` is DO's `%commune`
        // itself: `orationes.pl:75-80` tries its `[Oratio $ind]`, `[Oratio 4-$ind]` and
        // `[Oratio]` before anything further down the chain (5 November 2026: All
        // Saints' collect, not C3's "N. et N.").
        if resolver.context.editio == .e1954,
            let first = Self.paschalCommuneFallbackPath(communeReference, weekName: weekName, resolver: resolver)
        {
            for section in ["Oratio \(ind)", "Oratio \(4 - ind)", "Oratio"] where resolver.sectionExists(path: first, section: section) {
                return (first, section)
            }
        }

        for section in ["Oratio \(ind)", "Oratio \(4 - ind)", "Oratio"] {
            if let location = Self.communeChainLocation(communeReference: communeReference, section: section, resolver: resolver, weekName: weekName) {
                return location
            }
        }

        // `orationes.pl:115-120`'s own final catch-all — general, not gated on any
        // `[Rule]` text (unlike `oratioDominicaOffice`'s own literal `"Oratio
        // Dominica"` trigger, a *different*, narrower real mechanism near the top of
        // the same real function): whenever the winning office is a `Tempora/` path
        // and nothing above found an Oratio at all (office's own, Commune's own), DO
        // falls back to that same week's own Sunday file's plain `[Oratio]`, or
        // failing that, its `[Oratio 2]` — never `[Oratio $ind]`/`[Oratio (4-$ind)]`,
        // just these two fixed keys. Confirmed real for 8 June 2026 (Monday, "Feria II
        // infra Hebdomadam II post Octavam Pentecostes", an ordinary low-rank feria
        // whose own winning `[Rank]` variant under 1960 has *no* Commune reference at
        // all — `;;Feria;;1`, no fourth field — and no `[Oratio]` of its own):
        // `Tempora/Pent02-0.txt`'s own `[Oratio]` ("Sancti nóminis tui, Dómine...") is
        // exactly the real fixture's own text. Found via a full 2025-2040 content
        // audit: this gap alone left 24 real dates with *no* Oratio rendered at all
        // (a silently empty section, not a wrong one).
        if office.hasPrefix("Tempora") {
            let sundayPath = context.rite.adjusted("Tempora/\(weekName)-0", latin: corpus)
            if resolver.sectionExists(path: sundayPath, section: "Oratio") { return (sundayPath, "Oratio") }
            if resolver.sectionExists(path: sundayPath, section: "Oratio 2") { return (sundayPath, "Oratio 2") }
        }
        return nil
    }

    // MARK: - Commemorations

    /// `orationes.pl:265-280`, "add commemorated from winner", for the Little Office: before
    /// 1955 its Lauds and Vespers end with the winner's own `[Commemoratio]`, the
    /// *Commemoratio de Sanctis* (`Commune/C12`; in Advent `C12A`'s *Ecce Dóminus véniet*),
    /// which `(sed rubrica 1955 aut rubrica 196 omittitur)` drops from 1955 on.
    /// From Septuagesima its alleluias go (`suppress_alleluia`: *Ecce Dóminus véniet* on the
    /// eve of the Annunciation, 24 March 2026).
    func littleOfficeCommemoration(winnerPath: String, resolver: SectionResolver, englishResolver: SectionResolver?, macroContext: MacroContext) -> [Unit] {
        guard context.editio == .e1954, resolver.sectionExists(path: winnerPath, section: "Commemoratio") else { return [] }
        let season = macroContext.seasonWeekName.isEmpty ? macroContext.weekName : macroContext.seasonWeekName
        let suppressed = Self.isAlleluiaSuppressed(
            weekName: season, isFirstVespers: macroContext.isFirstVespers && macroContext.hour == .vesperae && macroContext.dayOfWeek == 6
        )
        func lines(_ resolver: SectionResolver) -> [String] {
            resolver.resolve(path: winnerPath, section: "Commemoratio").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                .map { suppressed ? $0.replacingOccurrences(of: #"[,.]?\s*allel[uú][ij]a"#, with: "", options: [.regularExpression, .caseInsensitive]) : $0 }
        }
        let latin = lines(resolver)
        guard let heading = latin.first(where: { $0.hasPrefix("!") }) else { return [] }
        let english = englishResolver.flatMap { $0.sectionExists(path: winnerPath, section: "Commemoratio") ? lines($0) : nil }
        let englishHeading = english?.first { $0.hasPrefix("!") }
        func rest(_ lines: [String]) -> [String] { lines.filter { !$0.hasPrefix("!") } }
        let englishRest = english.map(rest).flatMap { $0.count == rest(latin).count ? $0 : nil }
        return [.rubric(String(heading.dropFirst()).trimmingCharacters(in: .whitespaces),
                        english: englishHeading.map { String($0.dropFirst()).trimmingCharacters(in: .whitespaces) })]
            + Self.unitsFromLines(rest(latin), english: englishRest)
    }


    /// The `Ant.`/versicle-response/`Oratio` block(s) appended after the winning
    /// office's own collect for whichever office(s) `Commemorations.resolve` says are
    /// commemorated tonight — `orationes.pl`'s own `getcommemoratio()` (specials/
    /// orationes.pl:645-822), confirmed against the real fixture for 24 February 2026
    /// (a Lenten feria commemorated at the Vespers of whatever won that day): right
    /// after the main Oratio's own "...Amen.", the real page reads "Commemoratio Feria
    /// Tertia infra Hebdomadam I in Quadragesima / Ant. Scriptum est enim... / ℣.
    /// Ángelis suis Deus mandávit de te. / ℟. Ut custódiant te in ómnibus viis tuis. /
    /// Orémus. Ascéndant ad te, Dómine, preces nostræ...".
    ///
    /// English is deliberately not threaded through here (`SettingsView`'s own "Coming
    /// in beta" note) -- every `Unit` this emits carries `english: nil`.
    func assembleCommemorations(
        day: Int, month: Int, year: Int, winningRank: OfficeRank, resolver: SectionResolver, macroContext: MacroContext,
        englishResolver: SectionResolver? = nil, winnerPath: String? = nil
    ) -> [Unit] {
        // `orationes.pl:256`, `if ($horamajor && $rank < 7)`: on a day of rank 7 no
        // commemoration is said, whatever the title announces (Corpus Christi on 24 June
        // 2038, St John the Baptist "de sequenti" but not said).
        if context.rite == .dominicanus, winningRank.numericPrecedence >= 7 { return [] }
        let source = Commemorations(corpus: corpus, context: context, calendar: calendar)
        let divinoAfflatuLauds = context.editio == .e1954 && macroContext.hour == .laudes
        let own = macroContext.hour == .laudes && !divinoAfflatuLauds ? winnersOwnCommemoration(winnerPath: winnerPath, winningRank: winningRank, macroContext: macroContext, resolver: resolver) : nil
        let laudsWinner = divinoAfflatuLauds ? Occurrence(corpus: corpus, context: context, calendar: calendar).resolve(day: day, month: month, year: year) : nil
        let commemorations = (macroContext.hour == .laudes
            ? (laudsWinner.map { source.divinoAfflatuLauds(day: day, month: month, year: year, winner: $0) }
                ?? source.laudsCommemorations(day: day, month: month, year: year))
            : source.resolve(day: day, month: month, year: year))
            // A winner's "No commemoratio" never drops tomorrow's office in concurrence under
            // the Dominican rite (`orationes.pl:390-393` reads it only for the commemorated
            // office's own commemorations): Christmas 2027, before the Sunday in its octave,
            // says "Vespera de præcedenti; commemoratio de sequenti Dominica".
            .filter {
                (context.rite == .dominicanus && $0.ind == 1) || $0.winnersSection != nil
                    // `getcommemoratio` (`orationes.pl:655-660`): never tomorrow's office at
                    // second Vespers; before 1955, St Stephen at Christmas (25 December 2026).
                    || (context.editio == .e1954 && macroContext.hour == .vesperae && !macroContext.isFirstVespers && $0.ind == 1)
                    || !Self.isCommemorationSuppressedByRule(winningRule: macroContext.winningRule, commemorationPath: $0.path)
            }
            // `horascommon.pl:991`: after 1 January, nothing of tomorrow (`$winner =~ /01-01/`
            // drops `$cwinner`): the Holy Name on Sunday 2 January 2033.
            .filter { !($0.ind == 1 && (winnerPath ?? "").range(of: "01-01$", options: .regularExpression) != nil) }
            // `orationes.pl:670-686`: "no commemoration of no privileged feria" (below
            // 2.1 and not 1.15). At Lauds (Beta 2): 11 January 2025, Our Lady on
            // Saturday, drops "Die Undecima Ianuarii" and keeps St Hyginus.
            .filter { comm in
                macroContext.hour != .laudes || !(comm.rank.numericPrecedence < 2.1 && comm.rank.numericPrecedence != 1.15
                    && comm.rank.degreeLabel.range(of: "Feria", options: .caseInsensitive) != nil)
            }
        // The Order's own commemoration written out in the winner's `[Commemoratio 2]`
        // rather than referred to (Friday in Passion Week: *Memoria Compassionis B.M.V.*,
        // `Tempora/Quad5-5Feria`), at Lauds, after the others (`orationes.pl:331`).
        // Before 1955 the winner's own commemoration at Vespers comes with the others, in
        // DO's order (`Commemorations.winnersOwnCommemoration`).
        let ownSection: String? = {
            if macroContext.hour == .laudes, context.rite == .dominicanus { return "Commemoratio 2" }
            return nil
        }()
        let inlineOwn: [Unit] = {
            guard own == nil, let ownSection, let winnerPath,
                winningRank.numericPrecedence < 6,
                resolver.sectionExists(path: winnerPath, section: ownSection),
                let body = resolver.unresolvedBody(path: winnerPath, section: ownSection),
                body.contains(where: { $0.hasPrefix("Ant.") }), !body.contains(where: { $0.hasPrefix("@") })
            else { return [] }
            func lines(_ resolver: SectionResolver) -> [String] {
                resolver.resolve(path: winnerPath, section: ownSection).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            }
            let latin = lines(resolver)
            let english = englishResolver.flatMap { $0.sectionExists(path: winnerPath, section: ownSection) ? lines($0) : nil }
            guard let heading = latin.first(where: { $0.hasPrefix("!") }) else { return [] }
            let englishHeading = english?.first { $0.hasPrefix("!") }
            func rest(_ lines: [String]) -> [String] { lines.filter { !$0.hasPrefix("!") } }
            return [.rubric(String(heading.dropFirst()).trimmingCharacters(in: .whitespaces),
                            english: englishHeading.map { String($0.dropFirst()).trimmingCharacters(in: .whitespaces) })]
                + Self.unitsFromLines(rest(latin), english: english.map(rest))
        }()
        guard !commemorations.isEmpty || own != nil || !inlineOwn.isEmpty else { return [] }

        // orationes.pl:585-594: "Under the 1960 rubrics, on II. cl and higher days,
        // allow at most one commemoration." The survivor is picked by a real numeric
        // priority key (orationes.pl:551-561) -- ported by `highestPriorityCommemoration`
        // below, not simply the first candidate.
        let winnerIsFeriaLike = winningRank.title.range(of: "Feria|Sabbato|Vigilia", options: [.regularExpression, .caseInsensitive]) != nil
        // `$version =~ /1960/`: not the Order's "Ordo Praedicatorum - 1962", whose II. classis
        // Sunday keeps both its commemorations (22 August 2027: the Immaculate Heart and
        // Ss. Timothy, Hippolytus and Symphorian).
        let mustReduceToOne = context.rite != .dominicanus && context.editio == .e1962
            && (winningRank.numericPrecedence >= 5 || (winnerIsFeriaLike && winningRank.numericPrecedence >= 4))
        var toRender = mustReduceToOne ? Self.highestPriorityCommemoration(commemorations).map { [$0] } ?? [] : commemorations
        // The winner's own commemoration sorts last (`orationes.pl:331`, key `$ccind +
        // 9900`, below every calendar commemoration's).
        if let own, !mustReduceToOne || toRender.isEmpty { toRender.append(own) }

        // DO's `$commune` is the winner's Commune when a commemorated office's file is read:
        // Our Lady's Saturday commemorated at St Martha's Vespers (a virgin, C6) takes C10's
        // `[Versum 1] (sed commune C6)`, *Benedícta tu in muliéribus* (29 July 2033).
        var commemorationResolver = resolver, commemorationEnglishResolver = englishResolver
        if context.editio == .e1954 {
            commemorationResolver.context.commune = winningRank.communeReference
            commemorationEnglishResolver?.context.commune = winningRank.communeReference
        }
        var blocks = toRender.map {
            $0.winnersSection != nil ? winnersSectionUnits(
                $0, weekName: macroContext.weekName, dayOfWeek: macroContext.dayOfWeek,
                day: day, month: month, year: year, resolver: resolver, englishResolver: englishResolver,
                officeTitle: winningRank.title
            ) : commemorationUnits(
                for: $0, ind: $0.ind, weekName: macroContext.weekName, dayOfWeek: macroContext.dayOfWeek,
                day: day, month: month, year: year, resolver: commemorationResolver, englishResolver: commemorationEnglishResolver,
                officeTitle: winningRank.title
            ) ?? (divinoAfflatuLauds ? vigiliaCommemorationUnits(
                for: $0, weekName: macroContext.weekName, dayOfWeek: macroContext.dayOfWeek,
                temporalTitle: temporalTitle(day: day, month: month, year: year, resolver: resolver),
                // `C1v`'s `[Oratio] (sed commune C4)`: St Matthias' vigil under St Peter's
                // Chair or St Peter Damian takes its second collect (22 February 2025).
                resolver: commemorationResolver, englishResolver: commemorationEnglishResolver
            ) : nil) ?? []
        }
        // Its heading is the section's own "!Commemoratio …" line, in each language.
        func ownHeadingAndCollect(_ block: inout [Unit], own: Commemoration, sourcePath winnerPath: String) {
            guard let first = block.firstIndex(where: { if case .rubric = $0 { true } else { false } }) else { return }
            func heading(_ resolver: SectionResolver?) -> String? {
                let section = resolver.flatMap { r in ["Commemoratio 2", "Commemoratio"].first { r.sectionExists(path: winnerPath, section: $0) } }
                return section.flatMap { resolver?.unresolvedBody(path: winnerPath, section: $0)?.first { $0.hasPrefix("!") } }
                    .map { String($0.dropFirst()).trimmingCharacters(in: .whitespaces) }
            }
            if let latin = heading(resolver) {
                block[first] = .rubric(latin, english: heading(englishResolver))
            }
            // From a Common, the collect is the section's own, its names put in
            // (`@CommuneOP/C3a:Oratio:s/N\. et N\./Christóphorum et Cucuphátem/`).
            if own.path.hasPrefix("Commune"), let section = ["Commemoratio 2", "Commemoratio"].first(where: { resolver.sectionExists(path: winnerPath, section: $0) }) {
                func collect(_ resolver: SectionResolver?) -> String? {
                    guard let resolver, resolver.sectionExists(path: winnerPath, section: section) else { return nil }
                    return resolver.resolve(path: winnerPath, section: section).split(separator: "\n")
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .first { !$0.isEmpty && !$0.hasPrefix("!") && !$0.hasPrefix("$") && !$0.hasPrefix("&") }
                        .map { DOMarkers.stripLineLabel($0) }
                }
                if let latin = collect(resolver), let oremus = block.firstIndex(where: { if case .prose(let text, _) = $0 { text.hasPrefix("Orémus") } else { false } }),
                    oremus + 1 < block.count
                {
                    block[oremus + 1] = .prose(latin, english: collect(englishResolver))
                }
            }
        }
        if let own, let winnerPath, toRender.last == own, !blocks.isEmpty {
            ownHeadingAndCollect(&blocks[blocks.count - 1], own: own, sourcePath: winnerPath)
        }
        // `orationes.pl:390-430`, "add commemorated from cwinner": a commemorated office's own
        // `[Commemoratio 2]` follows it, under the same conditions as the winner's. St James
        // commemorated under the Sunday (25 July 2027) brings his *Memoria Ss. Christophori et
        // Cucuphatis*. For the Order (the Roman office has no such case in DO's data).
        if context.rite == .dominicanus, macroContext.hour == .laudes, blocks.count == toRender.count {
            var withTheirs: [[Unit]] = []
            for (commemoration, block) in zip(toRender, blocks) {
                withTheirs.append(block)
                guard commemoration != own, let theirs = winnersOwnCommemoration(
                    winnerPath: commemoration.path, winningRank: winningRank, macroContext: macroContext, resolver: resolver
                ) else { continue }
                var theirBlock = commemorationUnits(
                    for: theirs, ind: 2, weekName: macroContext.weekName, dayOfWeek: macroContext.dayOfWeek,
                    day: day, month: month, year: year, resolver: resolver, englishResolver: englishResolver,
                    officeTitle: winningRank.title
                ) ?? []
                guard !theirBlock.isEmpty else { continue }
                ownHeadingAndCollect(&theirBlock, own: theirs, sourcePath: commemoration.path)
                withTheirs.append(theirBlock)
            }
            blocks = withTheirs
        }
        if !inlineOwn.isEmpty { blocks.append(inlineOwn) }
        blocks = blocks.filter { !$0.isEmpty }
        // `orationes.pl:601-645`, `delconclusio`: every commemoration's conclusion comes
        // off and only the last one's is said, once, at the end; so all but the last end
        // at their collect. 4 December 2025 at Lauds: the Advent feria's "Qui vivis" goes.
        if context.editio == .e1954 { blocks = blocks.map(Self.droppingInnerConclusion) }
        return blocks.enumerated().flatMap { index, block in
            index == blocks.count - 1 ? block : Self.droppingCollectConclusion(block)
        }
    }

    /// `delconclusio` before 1955 (`orationes.pl:628-637`): a commemoration whose text
    /// holds both a `$Per` and a `$Qui` conclusion keeps the last one and loses the first
    /// of the other kind. Cathedra S. Petri's `[Oratio]` ends Peter's collect with `$Qui
    /// vivis`, then St Paul's, ending `$Per Dominum` (`Sancti/02-22`): Peter's goes (17
    /// January 2026, commemorated at Sunday's first Vespers).
    static func droppingInnerConclusion(_ units: [Unit]) -> [Unit] {
        func conclusionKind(_ unit: Unit) -> Character? {
            guard case .prose(let text, _) = unit else { return nil }
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            if trimmed.range(of: #"^Per (Dóminum|eúndem|eumdem|eúmdem)"#, options: .regularExpression) != nil { return "P" }
            if trimmed.range(of: #"^Qui (vivis|tecum)"#, options: .regularExpression) != nil { return "Q" }
            return nil
        }
        let kinds = units.indices.compactMap { index in conclusionKind(units[index]).map { (index, $0) } }
        guard kinds.contains(where: { $0.1 == "P" }), kinds.contains(where: { $0.1 == "Q" }), let last = kinds.last,
            let first = kinds.first(where: { $0.1 != last.1 }), first.0 < last.0
        else { return units }
        var result = units
        if first.0 + 1 < result.count, case .prose(let text, _) = result[first.0 + 1], text.trimmingCharacters(in: .whitespaces) == "Amen." {
            result.remove(at: first.0 + 1)
        }
        result.remove(at: first.0)
        return result
    }

    /// `specials.pl:342-351`: the Greater Litanies follow Lauds on 25 April (on the 26th
    /// when the 25th is Easter Monday, under 1960), or in April when the office's rule
    /// says "Laudes Litania" (a saint's only on the 25th).
    ///
    /// A votive office has none of its own: the Litanies come only from the rule of the
    /// day's office it keeps as a commemoration (the Office of the Dead's) or of the
    /// occurring temporal office (`$commemoratio{Rule}`, `$scriptura{Rule}`;
    /// `horascommon.pl:1786-1808`), and in April only.
    func isLitaniaeMajores(
        day: Int, month: Int, year: Int, macroContext: MacroContext, winnerPath: String, officium: Officium = .diei, dayWinnerPath: String? = nil
    ) -> Bool {
        // `specials.pl:357`: `($month == 4 || $version !~ /1960/)`: before 1955 the Rogation
        // days' litany in May too (11-13 May 2026).
        guard month == 4 || context.editio == .e1954 else { return false }
        if officium != .diei {
            let resolver = SectionResolver(corpus: corpus, context: context)
            func litany(_ path: String) -> Bool {
                resolver.sectionExists(path: path, section: "Rule")
                    && resolver.resolve(path: path, section: "Rule").range(of: "Laudes Litania", options: .caseInsensitive) != nil
            }
            let dayWinner = dayWinnerPath ?? winnerPath
            let temporal = Occurrence.temporalPath(day: day, month: month, year: year, calendar: calendar, corpus: corpus, context: context)
            if officium != .parvumBMV && litany(dayWinner) { return true }
            // Before 1955 the Little Office's `$commemoratio` is `$scriptura`
            // (`horascommon.pl:1786`), which Lauds sets only under a saint when the page head
            // has no other line and the saint has no lessons of its own and isn't *ex*
            // a Commune (`:621-656`): Rogation Tuesday under Ss. Nereus and companions
            // (12 May 2026) has the Litanies; Monday under Ss. Philip and James (own lessons)
            // and Wednesday, with the Vigil of the Ascension commemorated, don't.
            if context.editio == .e1954, officium == .parvumBMV {
                guard dayWinner.hasPrefix("Sancti"), temporal != dayWinner, litany(temporal) else { return false }
                let commemorated = Commemorations(corpus: corpus, context: context, calendar: calendar)
                    .laudsCommemorations(day: day, month: month, year: year)
                guard commemorated.isEmpty else { return false }
                let saintRule = resolver.sectionExists(path: dayWinner, section: "Rule") ? resolver.resolve(path: dayWinner, section: "Rule") : ""
                let ownLessons = resolver.sectionExists(path: dayWinner, section: "Lectio1")
                    && saintRule.range(of: "Lectio1 Quad", options: .caseInsensitive) == nil
                guard !ownLessons, resolver.sectionExists(path: temporal, section: "Lectio1"),
                    resolver.resolve(path: temporal, section: "Lectio1").range(of: "evangelii", options: .caseInsensitive) == nil
                else { return false }
                let exCommune = resolver.resolveRank(path: dayWinner).range(of: ";;ex ") != nil
                return !exCommune || saintRule.range(of: "Lectio1 temp", options: .caseInsensitive) != nil
            }
            return temporal != dayWinner && litany(temporal)
        }
        let week = macroContext.weekName
        let dow = macroContext.dayOfWeek
        if month == 4 {
            if day == 25, !week.hasPrefix("Pasc0") || dow > 1 { return true }
            if day == 27, week.hasPrefix("Pasc0"), dow == 2 { return true }
            if context.editio == .e1954 {
                if day == 25, week.hasPrefix("Pasc0"), dow == 1 { return true }
            } else if day == 26, week.hasPrefix("Pasc0"), dow == 2 { return true }
        }
        let rule = macroContext.winningRule
        if rule.range(of: "Laudes Litania", options: .caseInsensitive) != nil { return !(winnerPath.hasPrefix("Sancti") && day != 25) }
        // `$commemoratio{Rule}`/`$scriptura{Rule}`: the day's temporal office under a
        // saint (Rogation Monday, 30 April 2035, under St Catherine of Siena).
        let resolver = SectionResolver(corpus: corpus, context: context)
        let temporal = Occurrence.temporalPath(day: day, month: month, year: year, calendar: calendar, corpus: corpus, context: context)
        // `horascommon.pl:621-623`: at Lauds `$scriptura` is set only when the page head has
        // no other line, so before 1955 a saint's own commemoration keeps the temporal
        // office's rule out, unless it is the temporal office that is commemorated (St Bede
        // with St John I on Rogation Tuesday, 27 May 2025: no Litanies).
        if context.editio == .e1954, temporal != winnerPath {
            let commemorated = Commemorations(corpus: corpus, context: context, calendar: calendar)
                .laudsCommemorations(day: day, month: month, year: year).map(\.path)
            if !commemorated.isEmpty, !commemorated.contains(temporal) { return false }
        }
        return temporal != winnerPath && resolver.sectionExists(path: temporal, section: "Rule")
            && resolver.resolve(path: temporal, section: "Rule").range(of: "Laudes Litania", options: .caseInsensitive) != nil
    }

    /// `specials.pl:353-376`: in place of the conclusion, *Domine exaudi* and *Benedicamus
    /// Domino*, then Preces' `[Litania]`.
    func assembleLitaniae(resolver: SectionResolver, macroContext: MacroContext, englishResolver: SectionResolver?, psalmsSaid: Int = 5) -> [Section] {
        func lines(_ resolver: SectionResolver, english: Bool) -> [String] {
            var result = resolver.resolve(path: SectionResolver.prayersPath, section: "Domine exaudi").split(separator: "\n").map(String.init)
            result += (ScriptMacros.resolve("Benedicamus_Domino", context: macroContext, resolver: resolver, isEnglish: english) ?? "")
                .split(separator: "\n").map(String.init)
            return result
        }
        func litany(_ resolver: SectionResolver, english: Bool) -> [String] {
            var resolver = resolver
            resolver.macroContext?.litaniaFlag = true
            let text = resolver.resolve(path: "Psalterium/Special/Preces", section: "Litania")
            // DO's `@lit[0, -1, 1, -2, 2]` is the section's three blank-line blocks, i.e.
            // all of it (a resolved `$` prayer can add blank lines of its own).
            let blocks = text.components(separatedBy: "\n\n")
            return blocks.flatMap { block in
                block.split(separator: "\n").map(String.init).filter { !$0.hasPrefix("#") }.flatMap { line -> [String] in
                    // `&Name` script lines run in the column's language; `&psalm(n)` is kept
                    // for the psalm itself below.
                    // `Dominus_vobiscum1` with `$litaniaflag` set is `Dominus_vobiscum2`
                    // (`horasscripts.pl:130-140`).
                    let name = String(line.dropFirst()) == "Dominus_vobiscum1" ? "Dominus_vobiscum2" : String(line.dropFirst())
                    guard line.hasPrefix("&"), !line.hasPrefix("&psalm"),
                        let resolved = ScriptMacros.resolve(name, context: macroContext, resolver: resolver, isEnglish: english)
                    else { return [line] }
                    return resolved.split(separator: "\n").map(String.init)
                } + [""]
            }
        }
        // Split at `&psalm(n)`: the psalm itself between the litany's prose blocks.
        func split(_ lines: [String]) -> (chunks: [[String]], psalms: [String]) {
            var chunks: [[String]] = [[]]
            var psalms: [String] = []
            for line in lines {
                if let match = line.firstMatch(of: /^&psalm\((\d+)\)/) {
                    psalms.append(String(match.1))
                    chunks.append([])
                } else {
                    chunks[chunks.count - 1].append(line)
                }
            }
            return (chunks, psalms)
        }
        let latin = split(litany(resolver, english: false))
        let english = englishResolver.map { split(litany($0, english: true)) }
        let pairEnglish = english?.chunks.count == latin.chunks.count
        var units: [Unit] = []
        for (index, chunk) in latin.chunks.enumerated() {
            units += Self.unitsFromLines(chunk, english: pairEnglish ? english?.chunks[index] : nil)
            if index < latin.psalms.count {
                let (title, content) = psalmUnits(number: latin.psalms[index], resolver: resolver, macroContext: macroContext, englishResolver: englishResolver)
                // Numbered on from the psalms said: "Psalmus 69 [6]" after Lauds' five, "[7]"
                // after the Order's Office of the Dead's Psalm 129 (25 April 2026).
                units.append(.psalmTitle(Self.numberedPsalmTitle(title, psalmsSaid + 1 + index)))
                units += content
            }
        }
        return [
            Section(kind: .conclusio, units: Self.unitsFromLines(lines(resolver, english: false), english: englishResolver.map { lines($0, english: true) })),
            Section(kind: .litaniae, units: units),
        ]
    }

    /// `orationes.pl:255-280`, at Lauds (Beta 2): the winning office's own
    /// `[Commemoratio 2]` (or plain `[Commemoratio]` for a temporal winner), unless the
    /// winner is I. classis outside the Easter and Pentecost octaves, or its rule says
    /// `nocomm1960`. Its `@file:Oratio` names the commemorated office, whose antiphon,
    /// versicle and collect at index 2 follow (`getrefs`, `:1018-1060`). 11 April 2025,
    /// Friday in Passion Week: the Seven Sorrows, from `Quad5-5Feria`.
    func winnersOwnCommemoration(winnerPath: String?, winningRank: OfficeRank, macroContext: MacroContext, resolver: SectionResolver) -> Commemoration? {
        guard let winnerPath, winningRank.numericPrecedence < 7 else { return nil }
        if winningRank.numericPrecedence >= 6, !(macroContext.weekName.range(of: "Pasc[07]|Pent01", options: [.regularExpression, .caseInsensitive]) != nil) { return nil }
        if (macroContext.winningRule.range(of: "nocomm1960", options: [.regularExpression, .caseInsensitive]) != nil) { return nil }
        let section = resolver.sectionExists(path: winnerPath, section: "Commemoratio 2") ? "Commemoratio 2"
            : winnerPath.hasPrefix("Tempora") && resolver.sectionExists(path: winnerPath, section: "Commemoratio") ? "Commemoratio" : nil
        guard let section else { return nil }
        let text = resolver.unresolvedBody(path: winnerPath, section: section)?.joined(separator: "\n") ?? ""
        // `:305-312`: under 1960 an octave or a Sunday named in its heading is dropped
        // (`nooctnat()`: not from 25 December), and a vigil under a saint (but the four
        // named ones). The Sunday after Ascension and the Holy Family's octave Sunday.
        let heading = text.split(separator: "\n").first { $0.hasPrefix("!") }.map(String.init) ?? ""
        if heading.range(of: "O[ckt]t[aá]|Dominic[aæ]", options: [.regularExpression, .caseInsensitive]) != nil,
            macroContext.month < 12 || macroContext.day < 25
        {
            return nil
        }
        if heading.range(of: "Vigil", options: .caseInsensitive) != nil, winnerPath.hasPrefix("Sancti"),
            winnerPath.range(of: "08-14|06-23|06-28|08-09", options: .regularExpression) == nil
        {
            return nil
        }
        guard let match = text.firstMatch(of: /@([A-Za-z0-9\/\-]+):Oratio/) else { return nil }
        let path = String(match.1)
        // A Common has no rank of its own: the heading names the commemoration (St James,
        // 25 July: "Memoria Ss. Christophori et Cucuphatis Mm.", from `CommuneOP/C3a`).
        let commonRank = path.hasPrefix("Commune") && !heading.isEmpty
            ? OfficeRank(title: String(heading.dropFirst()).trimmingCharacters(in: .whitespaces), degreeLabel: "", numericPrecedence: 1, communeReference: "")
            : nil
        guard let rank = OfficeRank(rankFieldValue: resolver.resolveRank(path: path)) ?? commonRank else { return nil }
        // The same test on the heading `getrefs` builds from the referenced office.
        if rank.title.range(of: "O[ckt]t[aá]|Dominic[aæ]", options: [.regularExpression, .caseInsensitive]) != nil,
            macroContext.month < 12 || macroContext.day < 25
        {
            return nil
        }
        return Commemoration(path: path, rank: rank, ind: 2)
    }

    /// A winner's own commemoration before 1955, from its `[Commemoratio…]` section as
    /// `getrefs` reads it (`orationes.pl:947-1137`): an `@file:Octava` or
    /// `@file:Commemoratio` is that section as written (`Tempora/Nat1-0`'s
    /// `@Sancti/12-25:Octava`); an `@file:Oratio` is the referenced office's antiphon,
    /// versicle and collect, each with the reference's substitutions
    /// (`Tempora/Epi1-0`'s Sunday, with *Omnes de Saba* for its versicle); written-out
    /// lines are said as they stand. The heading is the section's own `!` line, if any.
    func winnersSectionUnits(
        _ commemoration: Commemoration, weekName: String, dayOfWeek: Int, day: Int, month: Int, year: Int,
        resolver: SectionResolver, englishResolver: SectionResolver?, officeTitle: String
    ) -> [Unit] {
        guard let section = commemoration.winnersSection else { return [] }
        let ind = commemoration.ind
        struct Read { var heading: String?; var reference: (file: String, item: String, subs: String?)?; var lines: [String] }
        func read(_ resolver: SectionResolver) -> Read? {
            guard let body = resolver.unresolvedBody(path: commemoration.path, section: section) else { return nil }
            let lines = ConditionalLineProcessor.resolve(lines: body, context: resolver.context)
            let heading = lines.first { $0.hasPrefix("!") }.map { String($0.dropFirst()).trimmingCharacters(in: .whitespaces) }
            if let line = lines.first(where: { $0.hasPrefix("@") }),
                let match = line.firstMatch(of: /^@([A-Za-z0-9\/\-]+):([A-Za-z0-9 ]*)(?::(.*))?$/)
            {
                return Read(heading: heading, reference: (String(match.1), String(match.2).trimmingCharacters(in: .whitespaces), match.3.map(String.init)), lines: [])
            }
            // Written out: the section as resolved, its macros expanded (`$Oremus`).
            let resolved = resolver.resolve(path: commemoration.path, section: section)
                .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            return Read(heading: heading, reference: nil, lines: resolved)
        }
        guard let latin = read(resolver) else { return [] }
        let english = englishResolver.flatMap(read)
        if let reference = latin.reference {
            if reference.item.range(of: "commemoratio|octava", options: [.regularExpression, .caseInsensitive]) != nil {
                func lines(_ resolver: SectionResolver, _ subs: String?) -> [String]? {
                    for name in [reference.item, "\(reference.item) \(ind)", "\(reference.item) \(ind == 2 ? 1 : 2)"]
                    where resolver.sectionExists(path: reference.file, section: name) {
                        var text = resolver.resolve(path: reference.file, section: name)
                        if let subs { text = resolver.applySubstitutions(subs, to: text) }
                        return text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                    }
                    return nil
                }
                guard let latinLines = lines(resolver, reference.subs) else { return [] }
                let englishLines = englishResolver.flatMap { lines($0, english?.reference?.subs) }
                func heading(_ lines: [String]?) -> String? {
                    lines?.first { $0.hasPrefix("!") }.map { String($0.dropFirst()).trimmingCharacters(in: .whitespaces) }
                }
                func rest(_ lines: [String]) -> [String] {
                    lines.filter { !$0.hasPrefix("!") }
                }
                let title = latin.heading ?? heading(latinLines) ?? ""
                return [.rubric(title, english: english?.heading ?? heading(englishLines))]
                    + Self.unitsFromLines(rest(latinLines), english: englishLines.map(rest))
            }
            guard let rank = OfficeRank(rankFieldValue: resolver.resolveRank(path: reference.file)) else { return [] }
            var referenced = Commemoration(path: reference.file, rank: rank, ind: ind)
            referenced.substitutions = reference.subs
            referenced.englishSubstitutions = english?.reference?.subs
            var units = commemorationUnits(
                for: referenced, ind: ind, weekName: weekName, dayOfWeek: dayOfWeek, day: day, month: month, year: year,
                resolver: resolver, englishResolver: englishResolver, officeTitle: officeTitle
            ) ?? []
            if let first = units.firstIndex(where: { if case .rubric = $0 { true } else { false } }),
                case .rubric(let latinTitle, let englishTitle) = units[first]
            {
                units[first] = .rubric(latin.heading ?? latinTitle, english: english?.heading ?? englishTitle)
            }
            return units
        }
        guard let title = latin.heading else { return [] }
        func rest(_ lines: [String]) -> [String] { lines.filter { !$0.hasPrefix("!") } }
        return [.rubric(title, english: english?.heading)] + Self.unitsFromLines(rest(latin.lines), english: english.map { rest($0.lines) })
    }

    /// A commemoration's units without the trailing conclusion ("Per Dóminum…",
    /// "Qui vivis…", "Per eúndem…") and its "Amen.".
    static func droppingCollectConclusion(_ units: [Unit]) -> [Unit] {
        var units = units
        func isProse(_ unit: Unit, _ test: (String) -> Bool) -> Bool {
            if case .prose(let text, _) = unit { return test(text.trimmingCharacters(in: .whitespaces)) }
            return false
        }
        if let last = units.last, isProse(last, { $0 == "Amen." }) { units.removeLast() }
        if let last = units.last, isProse(last, { $0.range(of: #"^(Per |Qui )"#, options: .regularExpression) != nil }) { units.removeLast() }
        return units
    }

    /// Ports `getcommemoratio`'s own "No Commemoratio" rule check (`orationes.pl:
    /// 655-660`): `if ($rule =~ /no\s+(\w+)?\s*commemoratio/i && (!$1 || $wday =~
    /// /$1/i) && !($hora eq 'Vespera' && $vespera == 3 && $ind == 1)) { return ''; }` —
    /// `$rule` there is the *winning* office's own `[Rule]` text (not the commemorated
    /// office's), checked once per candidate commemoration since the directive can
    /// optionally name a specific kind of commemoration to exclude rather than every
    /// one (confirmed real: `Tempora/Epi1-0.txt`'s own "No Sunday Commemoratio" — not
    /// exercised by any of this project's own named tests, so only the bare, unnamed
    /// form below is trusted; a captured word that doesn't obviously match the
    /// commemorated office's own path is treated conservatively as *not* suppressing,
    /// rather than guessed at).
    ///
    /// **The real exception clause (`!($hora eq 'Vespera' && $vespera == 3 && $ind ==
    /// 1))`) is deliberately not ported.** An earlier attempt carved out exactly the
    /// `!isFirstVespers && ind == 1` case, reasoning it should mirror the "equal rank,
    /// the preceding takes precedence" tie-break (`tomorrowsTiedFirstVespersCandidate`).
    /// That regressed immediately: three of four real-fixture cases confirmed for this
    /// same fix (Christmas, Circumcision, and Corpus Christi/St John Baptist below) *all*
    /// reach their own commemoration candidate via that same `ind == 1` tie-break path
    /// (their commemorated office having itself been transferred to the very next day),
    /// and the real fixtures show every one of them suppressed regardless — so whatever
    /// `$vespera` actually tracks in the real Perl isn't equivalent to this project's own
    /// `isFirstVespers`/`ind` pairing the way the first attempt assumed. Always
    /// suppressing on a bare "No Commemoratio" match is the safe, conservative reading
    /// until a real fixture is found that genuinely needs an exception.
    ///
    /// Confirmed real for 24 June 2038 (Corpus Christi's own first Vespers,
    /// commemorating St John Baptist's Nativity "de sequenti"): `Tempora/Pent01-4.txt`'s
    /// own `[Rule]` includes bare "No Commemoratio" (no captured word), and the real
    /// fixture shows no commemoration at all — despite the title's own header line still
    /// naming it ("Commemoratio: In Nativitate S. Joannis Baptistæ"), since DO's title
    /// generation and body rendering are separate code paths and only the latter applies
    /// this check. The same directive, confirmed present verbatim in `Sancti/12-25.txt`
    /// (Christmas) and `Sancti/01-01.txt` (Circumcision)'s own `[Rule]`s, accounts for
    /// several more previously-unexplained dates at once (the Nativity-Octave-Sunday-
    /// commemorated-at-Christmas pattern, and Holy Name commemorated at Circumcision).
    static func isCommemorationSuppressedByRule(winningRule: String, commemorationPath: String) -> Bool {
        guard let match = try? Self.noCommemoratioRegex.firstMatch(in: winningRule) else { return false }
        if let word = match.output[1].substring.map(String.init), !word.isEmpty,
            commemorationPath.range(of: word, options: .caseInsensitive) == nil
        {
            return false
        }
        return true
    }

    private nonisolated(unsafe) static let noCommemoratioRegex: Regex<AnyRegexOutput> =
        // swiftlint:disable:next force_try
        try! Regex(#"(?i)no\s+(\w+)?\s*commemoratio"#)

    /// `orationes.pl:551-561`'s own priority-key tiers, simplified to what the "at most
    /// one commemoration" reduction (`orationes.pl:585-594`, wired above) actually needs:
    /// which single candidate survives. Every 1960-family version string fails
    /// `$version =~ /trident/i`, so a Sunday-titled candidate's own key is unconditionally
    /// `7000` before the reversal (`$key = 10000 - $key + $ccind`) -- fixed and *higher*
    /// than any non-Sunday candidate's `$cr[2] * 1000` (at most `6000`, for I. classis) --
    /// so a Sunday-titled candidate always outranks every non-Sunday one, regardless of
    /// its own numeric precedence. (The reversal makes the *smallest* post-reversal key
    /// win, since DO picks `sort(keys(%cc))[0]`; smaller pre-reversal-key-subtracted-from-
    /// 10000 means *larger* original key wins, i.e. `7000` beats `6000`.) Within the same
    /// tier (two Sundays, or two same-rank non-Sundays), the reversal's own `+ $ccind` term
    /// means the *earliest*-inserted candidate wins the tie -- this project keeps
    /// `commemorations`'s own existing array order as that same tie-break (first
    /// encountered, kept on ties below), an approximation not separately confirmed against
    /// a real multi-Sunday-tied fixture.
    ///
    /// Confirmed real for 27 December 2025 (S. Ioannis Apostoli, II. classis, rank 5,
    /// winning outright): the candidate pool has two entries -- today's own runner-up
    /// (`Tempora/Nat27`, "Dies III infra Octavam Nativitatis", rank 5, `(rubrica 196)`)
    /// and the tied-tomorrow Sunday (`tomorrowsTiedFirstVespersCandidate`,
    /// "Dominica Infra Octavam Nativitatis") -- and the real fixture commemorates the
    /// Sunday, not the higher-array-order temporal runner-up this project rendered before
    /// this fix (simply keeping the first candidate).
    static func highestPriorityCommemoration(_ candidates: [Commemoration]) -> Commemoration? {
        var best: Commemoration?
        for candidate in candidates {
            guard let current = best else { best = candidate; continue }
            let candidateIsSunday = candidate.rank.title.range(of: "Dominica", options: [.regularExpression, .caseInsensitive]) != nil
            let currentIsSunday = current.rank.title.range(of: "Dominica", options: [.regularExpression, .caseInsensitive]) != nil
            if candidateIsSunday, !currentIsSunday {
                best = candidate
            } else if candidateIsSunday == currentIsSunday, candidate.rank.numericPrecedence > current.rank.numericPrecedence {
                best = candidate
            }
        }
        return best
    }

    /// One commemorated office's own `Ant $ind`/`Versum $ind`/`Oratio $ind` (each
    /// falling back to its own `4 - ind` form, then its Commune, exactly like the
    /// winning office's own `Oratio` and `assembleMagnificat`'s `Ant $ind` already do --
    /// `orationes.pl:756-769` for the antiphon, `:791-803` for the versicle, `:719-732`
    /// for the collect). `nil` when any of the three can't be resolved at all, rather
    /// than rendering a partial block.
    func commemorationUnits(
        for commemoration: Commemoration, ind: Int, weekName: String, dayOfWeek: Int, day: Int, month: Int, year: Int,
        resolver: SectionResolver, englishResolver: SectionResolver? = nil, officeTitle: String = ""
    ) -> [Unit]? {
        // DO reads tomorrow's office while `$dayofweek` is tomorrow's (`horascommon.pl:57`,
        // `occurrence(…, 1)` before today's, `:864`) and caches it, so a `feria` condition in
        // tomorrow's file is tomorrow's weekday: St Anthony's `[Ant 3] (rubrica 1954 nisi
        // feria 7)` is absent on Friday evening, and his commemoration at the Sacred
        // Heart's second Vespers has the Doctors' *O Doctor óptime* (12 June 2026).
        // The psalter's antiphons and versicles (`getfrompsalterium`) keep today's.
        let todaysResolver = resolver, todaysEnglishResolver = englishResolver
        var resolver = resolver, englishResolver = englishResolver
        // Only the files `occurrence` reads for tomorrow: its temporal office and its first
        // saint (`$sname`). A further saint of tomorrow's (`@commemoentries`) is read later,
        // on today's weekday: St Liborius' collect on Friday evening is *Da, quǽsumus*, not
        // the Saturday *Exáudi* (`Sancti/07-23cc`, 22 July 2044).
        let next = Computus.addDays(1, day: day, month: month, year: year)
        let tomorrowsOwn = commemoration.path.hasPrefix("Tempora")
            || calendar.candidates(day: next.day, month: next.month, year: next.year).first
                .map { commemoration.path == resolver.context.rite.adjusted("Sancti/\($0)", latin: corpus) } ?? false
        if resolver.context.editio == .e1954, ind == 1, tomorrowsOwn {
            let feria = Computus.dayOfWeek(day: next.day, month: next.month, year: next.year) + 1
            resolver.context.feria = feria
            englishResolver?.context.feria = feria
        }
        let communeReference = commemoration.rank.communeReference

        // `orationes.pl:690-704`: in Paschaltide a commemoration's Commune of Apostles or
        // Martyrs is its Paschal form, which for the Order is the Roman file
        // (`checklatinfile`, "OSB & OP => Roman": `CommuneOP/C3p` reads `Commune/C3p`), so
        // a martyr commemorated at Paschal Lauds has *Fíliæ Ierúsalem* (10 May 2025).
        let dominicanPaschalCommune: String? = {
            guard resolver.context.rite == .dominicanus, weekName.range(of: "Pasc", options: .caseInsensitive) != nil,
                let code = communeReference.firstMatch(of: /^(?:ex |vide )?(C[1-3](?![v\d])[a-z0-9-]*)$/)?.output.1
            else { return nil }
            let name = code.hasSuffix("p") ? String(code) : "\(code)p"
            return ["CommuneOP/\(name)", "Commune/\(name)"].first { resolver.corpus.fileExists(path: $0) }
        }()

        func location(_ section: String) -> (path: String, section: String)? {
            if let dominicanPaschalCommune, !resolver.sectionExists(path: commemoration.path, section: section) {
                if resolver.sectionExists(path: dominicanPaschalCommune, section: section) { return (dominicanPaschalCommune, section) }
                if let next = OfficeRank(rankFieldValue: resolver.resolveRank(path: dominicanPaschalCommune))?.communeReference, !next.isEmpty,
                    let chained = Self.communeChainLocation(communeReference: next, section: section, resolver: resolver, weekName: weekName)
                {
                    return chained
                }
            }
            return resolvedLocation(office: commemoration.path, communeReference: communeReference, section: section, resolver: resolver, weekName: weekName)
        }

        // `orationes.pl:772-785`: after the ordinary `Ant $ind` lookup, a commemorated
        // *temporal* office (`$wday =~ /tempora/i`) at Vespers between 17 and 23 December
        // has its antiphon overridden outright by Major Special's own `[Adv Ant $day]` --
        // the same O Antiphon `oAntiphonLocation` already supplies for the winning
        // office's own Magnificat, keyed off the same never-advanced request `$day`.
        // Confirmed real for 21 December 2029 (S. Thomæ Apostoli winning, commemorating
        // "Feria VI Quattuor Temporum Adventus"): the real commemoration antiphon is "O
        // Óriens splendor lucis ætérnæ...", not the Ember Friday's own `[Ant 3]` ("Hoc
        // est testimónium, quod perhíbuit Ioánnes...") this project rendered before.
        // At Lauds (`:776`, `$hora eq 'Laudes'`) only the 21st and 23rd are overridden, by
        // `[Adv Ant <day>L]` (21 December 2026, St Thomas: "Nolíte timére; quinta enim die…").
        let laudsAdvent: (path: String, section: String)? = ind == 2 && month == 12 && (day == 21 || day == 23)
            && commemoration.path.hasPrefix("Tempora") ? ("Psalterium/Special/Major Special", "Adv Ant \(day)L") : nil
        let oAntiphon = ind == 2 ? laudsAdvent : Self.oAntiphonLocation(office: commemoration.path, day: day, month: month, resolver: resolver)
        // `getcommemoratio` reads the commemorated office through `officestring($lang,
        // $wday, $ind == 1)`, whose monthday merge (`SetupString.pl:723-780`) overwrites
        // an ordinary Pent/Epi file's own keys with the Scripture-cycle file's. Confirmed
        // real for 16 August 2025 (S. Ioachim, commemorating "Dominica X Post Pentecosten
        // III. Augusti" de sequenti): the antiphon is the monthday file's own.
        func mergedAnt(_ index: Int) -> (path: String, section: String)? {
            monthdayLocation(
                office: commemoration.path, section: "Ant \(index)", day: day, month: month, year: year, tomorrow: ind == 1, resolver: resolver
            ) ?? location("Ant \(index)")
        }
        // Before 1955, the office's own antiphon for either Vespers before the Commune's
        // (`orationes.pl:757-769`).
        func ownAnt(_ index: Int) -> (path: String, section: String)? {
            monthdayLocation(
                office: commemoration.path, section: "Ant \(index)", day: day, month: month, year: year, tomorrow: ind == 1, resolver: resolver
            ) ?? (resolver.sectionExists(path: commemoration.path, section: "Ant \(index)") ? (commemoration.path, "Ant \(index)") : nil)
        }
        // `orationes.pl:758-768` (GitHub #4579): a Sunday after the Epiphany with no antiphon
        // of its own for this Vespers takes the ferial one, on today's weekday: *Suscépit
        // Deus Israël* at the Purification's first Vespers on Saturday 1 February 2025.
        let epiphanySunday: (path: String, section: String)? = resolver.context.editio == .e1954 && ownAnt(ind) == nil
            && commemoration.path.range(of: #"Epi[2-6]-0$"#, options: .regularExpression) != nil
            ? ("Psalterium/Special/Major Special", "Feria Ant 3") : nil
        let divinoAfflatuAnt = resolver.context.editio == .e1954 ? epiphanySunday ?? ownAnt(ind) ?? ownAnt(4 - ind) : nil
        guard let antiphonLocation = oAntiphon ?? divinoAfflatuAnt ?? mergedAnt(ind) ?? mergedAnt(4 - ind) else { return nil }
        func antiphon(_ resolver: SectionResolver) -> String? {
            let resolver = epiphanySunday != nil ? (resolver.isEnglish ? todaysEnglishResolver ?? resolver : todaysResolver) : resolver
            return resolver.resolve(path: antiphonLocation.path, section: antiphonLocation.section)
                .split(separator: "\n", omittingEmptySubsequences: false).first
                .map { String($0).components(separatedBy: ";;").first ?? String($0) }
        }
        guard var antiphonText = antiphon(resolver), !antiphonText.isEmpty else { return nil }
        // orationes.pl:818: "$a =~ s/\s*\*\s*/ / unless ($version =~ /Monastic/i);" --
        // unlike a psalm/canticle antiphon (which keeps its own "*" on screen, confirmed
        // real: "Ecce quam bonum * et quam iucúndum..."), a commemoration's antiphon has
        // its half-verse asterisk collapsed to a plain space. Confirmed against the same
        // 24 February 2026 fixture: the real rendered text is "Scriptum est enim, quia
        // domus mea..." with no "*" at all, even though the source file itself
        // (Tempora/Quad1-2.txt's own [Ant 3]) writes it with one.
        // Only the first asterisk: DO's substitution has no `/g`. The English Quad1-2
        // `[Ant 3]` has two ("For it is written * that My house is the house of prayer *
        // for all nations…"), and DO's English column keeps the second.
        antiphonText = Self.removingFirstAsterisk(antiphonText)
        // `postprocess_ant`/`postprocess_vr` (`horas.pl:675,687-690`) run
        // `applyingSeasonalAlleluia`'s own real Perl counterparts over *every* displayed
        // antiphon and versicle/response throughout the whole office, not just the main
        // Psalmodia/Magnificat ones this project already applies it to -- a
        // commemoration's own antiphon/versicle went through unprocessed before this,
        // leaving a literal "(Allelúia.)" parenthetical on screen unbracketed only in
        // Paschaltide (or, outside Paschaltide/Lent, plain wrong: the parens should be
        // stripped entirely, not shown at all). Confirmed real for 4 April 2027 (Low
        // Sunday, within the Easter Octave, commemorating the Annunciation transferred
        // there that year): the real fixture's antiphon reads "...obumbrábit tibi.
        // Allelúia." (unbracketed, matching `applyingSeasonalAlleluia`'s own Paschaltide
        // branch) — this project's engine had been showing the raw, still-parenthesized
        // "...obumbrábit tibi. (Allelúia.)" instead, never having run this text through
        // the same processing every other displayed antiphon already gets.
        antiphonText = Self.applyingSeasonalAlleluia(to: antiphonText, weekName: weekName, isFirstVespers: ind == 1)
        // `replaceNdot` (`orationes.pl:768-769`): the saint's name for "N.", the Doctor's
        // antiphon in the vocative (*O Doctor óptime … beáte Bernárde*, commemorated at the
        // first Vespers of St Bernard before 1955, 19 August 2026).
        antiphonText = substituteName(in: antiphonText, office: commemoration.path, resolver: resolver, isAntiphon: true)
        if let subs = commemoration.substitutions { antiphonText = resolver.applySubstitutions(subs, to: antiphonText) }
        // The English column, built the same way from the same locations: DO renders each
        // column's commemorations from its own language (`getcommemoratio($wday, $ind,
        // $lang)`, `orationes.pl:470-476`), with the English layered over the Latin.
        let englishAntiphon = englishResolver.flatMap { eng in
            antiphon(eng).map {
                let named = substituteName(
                    in: Self.applyingSeasonalAlleluia(to: Self.removingFirstAsterisk($0), weekName: weekName, isFirstVespers: ind == 1, english: true),
                    office: commemoration.path, resolver: eng, isAntiphon: true
                )
                return commemoration.englishSubstitutions.map { eng.applySubstitutions($0, to: named) } ?? named
            }
        }

        // A plain ferial temporal office often has no `[Versum N]` of its own at all,
        // and no Commune to fall back to either -- `orationes.pl:798-803`'s own final
        // fallback, `getfrompsalterium('Versum', $ind, ...)`, reaches a season-wide
        // generic versicle instead. Confirmed real: 24 February 2026's commemorated
        // Lenten feria (`Tempora/Quad1-2.txt`) defines no `[Versum N]`, and the real
        // fixture's versicle ("Ángelis suis Deus mandávit de te.") is exactly
        // `Major Special.txt`'s own `[Quad Versum 3]` -- `Quad1` being this week's own
        // `TemporalCycle.weekName`, with the trailing week number stripped.
        // Before 1955, DO's order as it stands (`orationes.pl:796-803`): the office's own
        // versicle for either Vespers before the Commune's (the Stigmata of St Francis,
        // 17 September 2026: *Signásti, Dómine*).
        func own(_ section: String) -> (path: String, section: String)? {
            resolver.sectionExists(path: commemoration.path, section: section) ? (commemoration.path, section) : nil
        }
        let divinoAfflatuVersum = resolver.context.editio == .e1954 ? own("Versum \(ind)") ?? own("Versum \(4 - ind)") : nil
        // `orationes.pl:704` (GitHub #5293): with the Saturday Office of Our Lady
        // concurrent, a virgin's Commune (C6) gives its `[Versum 1]` for `[Versum 3]` (St
        // Juliana at the second Vespers of the Sacred Heart's octave day, 19 June 2026).
        let marianVersum: (path: String, section: String)? = {
            guard resolver.context.editio == .e1954, ind == 3, divinoAfflatuVersum == nil,
                let found = location("Versum 3"), found.path.range(of: "Commune/C6", options: .literal) != nil,
                Commemorations(corpus: corpus, context: context, calendar: calendar)
                    .divinoAfflatuVespers(day: day, month: month, year: year)?.concurrent?.path.contains("C10") == true
            else { return nil }
            return location("Versum 1")
        }()
        // The Easter octave's `[Versum 2]` is the antiphon *Hæc dies*, said for the chapter and
        // versicle; commemorated under a votive office (2.1), it has the season's versicle.
        func versicle(_ location: (path: String, section: String)?) -> (path: String, section: String)? {
            location.flatMap {
                let text = resolver.resolve(path: $0.path, section: $0.section)
                return text.hasPrefix("Ant.") || text.hasPrefix("R.") ? nil : $0
            }
        }
        guard let versumLocation = versicle(divinoAfflatuVersum ?? marianVersum ?? location("Versum \(ind)") ?? location("Versum \(4 - ind)"))
            ?? Self.psalteriumVersumLocation(weekName: weekName, dayOfWeek: dayOfWeek, day: day, ind: ind, officeTitle: officeTitle, resolver: todaysResolver)
        else { return nil }
        func substituted(_ text: String, _ subs: String?, _ resolver: SectionResolver) -> String {
            subs.map { resolver.applySubstitutions($0, to: text) } ?? text
        }
        let psalter = versumLocation.path.hasPrefix("Psalterium")
        let versumLines = substituted((psalter ? todaysResolver : resolver).resolve(path: versumLocation.path, section: versumLocation.section), commemoration.substitutions, resolver)
            .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            .map { Self.applyingSeasonalAlleluia(to: $0, weekName: weekName, isFirstVespers: ind == 1) }
        let englishVersumLines = englishResolver.map { eng in
            substituted(((psalter ? todaysEnglishResolver : nil) ?? eng).resolve(path: versumLocation.path, section: versumLocation.section), commemoration.englishSubstitutions, eng)
                .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                .map { Self.applyingSeasonalAlleluia(to: $0, weekName: weekName, isFirstVespers: ind == 1, english: true) }
        }
        let versicleResponseUnits = Self.unitsFromLines(versumLines, english: englishVersumLines)
        guard case .versicleResponse = versicleResponseUnits.first else { return nil }

        // `orationes.pl:722-733`: the office's `[Oratio]`, `[Oratio ind]`, `[Oratio 4-ind]`, and
        // only then its Commune's plain `[Oratio]`. A Dominican anniversary of the dead
        // (`vide C9`, 6 July) has none, so DO makes no commemoration of it.
        let dominicanOratio: (path: String, section: String)? = {
            guard resolver.context.rite == .dominicanus else { return nil }
            for section in ["Oratio", "Oratio \(ind)", "Oratio \(4 - ind)"] where resolver.sectionExists(path: commemoration.path, section: section) {
                return (commemoration.path, section)
            }
            // `orationes.pl:688-694` puts only a Commune (`C…`) in the rite's folder: an
            // `ex Sancti/12-25` is the Roman file, whose collect is *Concéde* (the Christmas
            // octave, 28 December 2026), not `SanctiOP/12-25`'s first-Vespers *Deus, qui nos*.
            if let path = Self.romanCommuneFallbackPath(communeReference), path.contains("/"), !path.hasPrefix("Commune"),
                resolver.sectionExists(path: path, section: "Oratio") {
                return (path, "Oratio")
            }
            return location("Oratio")
        }()
        // Before 1955, DO's order as it stands: the office's own collects, then the Commune's
        // (Ss. Vincent and Anastasius commemorated at St Raymund's first Vespers, 22 January
        // 2026: *Adésto, Dómine*, not the Commune's *N. et N.*).
        let divinoAfflatuOratio: (path: String, section: String)? = {
            guard resolver.context.editio == .e1954 else { return nil }
            for section in ["Oratio", "Oratio \(ind)", "Oratio \(4 - ind)"] where resolver.sectionExists(path: commemoration.path, section: section) {
                return (commemoration.path, section)
            }
            return location("Oratio")
        }()
        guard let oratioLocation = Self.commemoratedOratioDominicaLocation(office: commemoration.path, resolver: resolver)
            ?? (resolver.context.rite == .dominicanus ? dominicanOratio
                : resolver.context.editio == .e1954 ? divinoAfflatuOratio : location("Oratio \(ind)") ?? location("Oratio"))
        else { return nil }
        let collect = resolver.resolve(path: oratioLocation.path, section: oratioLocation.section)
        // DO substitutes in the collect before `$Per Dominum` and `R. Amen.` are written
        // out, so those lines never meet a substitution meant for the versicle.
        func substitutedCollect(_ text: String, _ subs: String?, _ resolver: SectionResolver) -> String {
            guard let subs else { return text }
            return text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
                line.hasPrefix("R. ") || line.hasPrefix("V. ") || line.hasPrefix("Per ") || line.hasPrefix("Qui ")
                    ? String(line) : resolver.applySubstitutions(subs, to: String(line))
            }.joined(separator: "\n")
        }
        let named = substitutedCollect(substituteName(in: collect, office: commemoration.path, resolver: resolver), commemoration.substitutions, resolver)
        let englishNamed = englishResolver.map { eng in
            substitutedCollect(
                substituteName(in: eng.resolve(path: oratioLocation.path, section: oratioLocation.section), office: commemoration.path, resolver: eng),
                commemoration.englishSubstitutions, eng
            )
        }

        let suffix = Self.monthdayTitleSuffix(office: commemoration.path, day: day, month: month, year: year, tomorrow: ind == 1, modernStyle: context.editio == .e1962)
        let title = commemoration.rank.title + suffix
        // DO names the office in its English column from the merged file's `[Officium]`
        // (the English one, else the Latin one), else from the English `[Rank]`'s own
        // name (`SetupString.pl:629-639`): "Sts. Cornelius, Pope and Cyprian…", "Feria
        // Tertia infra Hebdomadam I in Quadragesima", "Annunciation of the Blessed Virgin
        // Mary" (`Sancti/03-25` has no `[Officium]` in either language). `resolveRank`
        // over the layered English corpus is exactly that.
        let englishTitle = englishResolver.map { eng -> String in
            // English `Sancti/09-11`'s `[[Oratio]` typo runs its collect into `[Officium]`;
            // DO's heading shows those lines, but not the `$Per Dominum` among them.
            if let unresolved = eng.unresolvedBody(path: commemoration.path, section: "Officium") {
                let raw = ConditionalLineProcessor.resolve(lines: unresolved, context: eng.context)
                    .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                if raw.count > 1 { return raw.filter { !$0.hasPrefix("$") }.joined(separator: " ") + suffix }
            }
            let rawRank = eng.resolveRank(path: commemoration.path)
            // An English `[Rank]` that is only a name (`Sancti/08-20bmv`, an octave day kept
            // only before 1955): DO's merged rank is the Latin one, named by the merged
            // `[Officium]`, the Latin one if the English has none.
            if context.editio == .e1954, !rawRank.contains(";;") {
                let officium = eng.sectionExists(path: commemoration.path, section: "Officium")
                    ? eng.resolve(path: commemoration.path, section: "Officium").trimmingCharacters(in: .whitespacesAndNewlines) : ""
                // With no `[Officium]` in either language the English `[Rank]` line is the
                // name (`Sancti/12-10bmv`, 10 December 2026).
                let englishName = rawRank.trimmingCharacters(in: .whitespacesAndNewlines)
                return (officium.isEmpty ? (englishName.isEmpty ? commemoration.rank.title : englishName) : officium) + suffix
            }
            let name = rawRank.components(separatedBy: ";;").first?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return (name.isEmpty ? commemoration.rank.title : name) + suffix
        }
        var units: [Unit] = [
            .rubric("Commemoratio \(title)", english: englishTitle.map { "Commemoration of \($0)" }),
            .antiphon(antiphonText, english: englishAntiphon),
        ]
        units.append(contentsOf: versicleResponseUnits)
        // `$Oremus` before each commemorated collect (`orationes.pl:820`).
        if let latin = oremus(resolver) { units.append(.prose(latin, english: englishResolver.flatMap(oremus))) }
        units.append(contentsOf: Self.unitsFromResolvedText(named, english: englishNamed))
        return units
    }

    /// `vigilia_commemoratio` before 1955 (`orationes.pl:826-881`): a vigil commemorated at
    /// Lauds that has no antiphon of its own (`getcommemoratio` gives nothing) takes the
    /// feria's antiphon and versicle (`Major Special`'s `[Feria Ant 2]`, `[Feria Versum
    /// 2]`) with its collect (C1v's for a vigil of the Common), headed *Commemoratio:* and
    /// its name; an office with an `[Oratio Vigilia]` is headed by that collect's own `!`
    /// line, else *Commemoratio: Vigilia*. Not in Advent and Lent, from the Thursday after
    /// Ash Wednesday, nor in the September Ember week. The vigil of Ss. Peter and Paul,
    /// anticipated on Saturday 27 June 2026.
    func temporalTitle(day: Int, month: Int, year: Int, resolver: SectionResolver) -> String {
        let path = Occurrence.temporalPath(day: day, month: month, year: year, calendar: calendar, corpus: corpus, context: context)
        return resolver.resolveRank(path: path).components(separatedBy: ";;").first ?? ""
    }

    func vigiliaCommemorationUnits(
        for commemoration: Commemoration, weekName: String, dayOfWeek: Int, temporalTitle: String,
        resolver: SectionResolver, englishResolver: SectionResolver?
    ) -> [Unit]? {
        guard resolver.context.editio == .e1954 else { return nil }
        if weekName.range(of: "Adv|Quad[0-6]", options: [.regularExpression, .caseInsensitive]) != nil
            || (weekName.range(of: "Quadp3", options: .caseInsensitive) != nil && dayOfWeek >= 4)
            || temporalTitle.range(of: "Quattuor Temporum Sept", options: .caseInsensitive) != nil
        {
            return nil
        }
        let path = commemoration.path
        let rankLine = resolver.resolveRank(path: path)
        let isVigil = rankLine.range(of: "Vigil", options: .caseInsensitive) != nil
        func collect(_ resolver: SectionResolver) -> String? {
            if isVigil {
                if resolver.sectionExists(path: path, section: "Oratio") { return resolver.resolve(path: path, section: "Oratio") }
                if rankLine.range(of: "(ex|vide) C1v", options: .regularExpression) != nil, resolver.sectionExists(path: "Commune/C1v", section: "Oratio") {
                    return substituteName(in: resolver.resolve(path: "Commune/C1v", section: "Oratio"), office: path, resolver: resolver)
                }
                return nil
            }
            return resolver.sectionExists(path: path, section: "Oratio Vigilia") ? resolver.resolve(path: path, section: "Oratio Vigilia") : nil
        }
        guard var latinCollect = collect(resolver), !latinCollect.isEmpty else { return nil }
        var englishCollect = englishResolver.flatMap(collect)
        func name(_ resolver: SectionResolver) -> String {
            let raw = resolver.resolveRank(path: path).components(separatedBy: ";;").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !raw.isEmpty { return raw }
            return resolver.sectionExists(path: path, section: "Officium")
                ? resolver.resolve(path: path, section: "Officium").trimmingCharacters(in: .whitespacesAndNewlines) : commemoration.rank.title
        }
        var heading = isVigil ? "Commemoratio: \(name(resolver))" : "Commemoratio: Vigilia"
        var englishHeading = englishResolver.map { isVigil ? "Commemoration of: \(name($0))" : "Commemoration of: Vigil" }
        // A collect that opens with its own `!` line is headed by it.
        func splitHeading(_ text: inout String) -> String? {
            guard text.hasPrefix("!"), let newline = text.firstIndex(of: "\n") else { return nil }
            let line = String(text[text.index(after: text.startIndex)..<newline]).trimmingCharacters(in: .whitespaces)
            text = String(text[text.index(after: newline)...])
            return line
        }
        if let own = splitHeading(&latinCollect) { heading = own }
        if var english = englishCollect, let own = splitHeading(&english) { englishHeading = own; englishCollect = english }
        let special = "Psalterium/Special/Major Special"
        func antiphon(_ resolver: SectionResolver) -> String {
            resolver.resolve(path: special, section: "Feria Ant 2").trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: #"\s*\*\s*"#, with: " ", options: .regularExpression)
        }
        func versicle(_ resolver: SectionResolver) -> [String] {
            resolver.resolve(path: special, section: "Feria Versum 2").split(separator: "\n").map(String.init)
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty && $0.trimmingCharacters(in: .whitespaces) != "_" }
        }
        var units: [Unit] = [
            .rubric(heading, english: englishHeading),
            .antiphon(antiphon(resolver), english: englishResolver.map(antiphon)),
        ]
        units += Self.unitsFromLines(versicle(resolver), english: englishResolver.map(versicle))
        if let latin = oremus(resolver) { units.append(.prose(latin, english: englishResolver.flatMap(oremus))) }
        units += Self.unitsFromResolvedText(latinCollect, english: englishCollect)
        return units
    }

    /// `getcommemoratio`'s own "Oratio Dominica" redirect for a *commemorated* office
    /// (`specials/orationes.pl:704-711`): when the commemorated office has no `[Oratio]`
    /// of its own and its `[Rule]` says "Oratio Dominica", the collect is taken from
    /// that week's Sunday -- `$wday =~ s/\-[0-9]/-0/; $wday =~ s/Epi1\-0/Epi1\-0a/;`,
    /// then `OratioW // Oratio` from that file. Without this, a ferial commemoration
    /// whose only collect is its Sunday's was dropped outright (`commemorationUnits`
    /// returning `nil`), invisible to the content sweep, which only checks rendered text
    /// against the fixture. Confirmed real for 21 December 2026 (S. Thomæ Apostoli,
    /// commemorating `Tempora/Adv4-1`, whose own `[Rule]` is just "Oratio Dominica"): the
    /// real commemoration collect is `Tempora/Adv4-0`'s own "Excita, quǽsumus, Dómine,
    /// poténtiam tuam, et veni: et magna nobis virtúte succúrre...".
    static func commemoratedOratioDominicaLocation(office: String, resolver: SectionResolver) -> (path: String, section: String)? {
        guard !resolver.sectionExists(path: office, section: "Oratio") else { return nil }
        let rule = resolver.resolve(path: office, section: "Rule")
        guard rule.range(of: "Oratio Dominica", options: .caseInsensitive) != nil else { return nil }
        guard let dash = office.range(of: #"-[0-9]"#, options: .regularExpression) else { return nil }
        var sunday = office.replacingCharacters(in: dash, with: "-0")
        if let epiphany = sunday.range(of: "Epi1-0") { sunday.replaceSubrange(epiphany, with: "Epi1-0a") }
        for section in ["OratioW", "Oratio"] where resolver.sectionExists(path: sunday, section: section) {
            return (sunday, section)
        }
        return nil
    }

    /// `getfrompsalterium('Versum', $ind, $lang)` (`specials.pl:639-652`), the last tier
    /// of `getcommemoratio`'s versicle chain: Major Special's `"<name> Versum $ind"`,
    /// then `1`, `3`, `2`, where `<name>` is `gettempora('getfrompsalterium major')`
    /// (`horascommon.pl`'s `gettempora`). That is the season (`Adv`; `Quad5` for both
    /// Passion weeks; `Quad`; `Asc` for `Pasc6` and from Thursday of `Pasc5`; `Pasch`;
    /// `Pent` for `Pasc7`), or otherwise `Dominica` on a Sunday and `Feria` on any other
    /// day, by the *request's* weekday. Under 1960 a `Nat` week becomes `Epi` from 6 to
    /// 12 January and `Nat` otherwise, and `Epi0`/`Epi1` before the 14th becomes `Epi`.
    /// `$dayname[0]` is tomorrow's week when first Vespers wins (`@dayname =
    /// @tomorrowname`), which `weekName` already mirrors.
    ///
    /// Confirmed real for 24 March 2026 (Passion week, `[Quad5 Versum 3]`, "Éripe me,
    /// Dómine, ab hómine malo") and 24 February 2026 (`Quad1`, `[Quad Versum 3]`,
    /// "Ángelis suis Deus mandávit de te"). The `Dominica`/`Feria` tier was missing
    /// until the Phase 4 commemoration audit: every Sunday after Pentecost commemorated
    /// at a feast's Vespers was dropped whole (no versicle found). Confirmed real for 26
    /// July 2025 (S. Annæ, Saturday, commemorating "Dominica VII Post Pentecosten"):
    /// `[Feria Versum 3] (feria 7)`, "Vespertína orátio ascéndat ad te, Dómine."
    static func psalteriumVersumLocation(
        weekName: String, dayOfWeek: Int, day: Int, ind: Int, officeTitle: String, resolver: SectionResolver
    ) -> (path: String, section: String)? {
        var name: String
        if weekName.hasPrefix("Adv") {
            name = "Adv"
        } else if weekName.hasPrefix("Quad5") || weekName.hasPrefix("Quad6") {
            name = "Quad5"
        } else if weekName.hasPrefix("Quad"), !weekName.hasPrefix("Quadp") {
            name = "Quad"
        } else if weekName.hasPrefix("Pasc6") || (weekName.hasPrefix("Pasc5") && dayOfWeek > 3 && !officeTitle.hasPrefix("Dominica")) {
            name = "Asc"
        } else if weekName.range(of: "^Pasc[0-5]", options: .regularExpression) != nil {
            name = "Pasch"
        } else if weekName.hasPrefix("Pasc7") {
            name = "Pent"
        } else {
            name = dayOfWeek == 0 ? "Dominica" : "Feria"
        }
        // `horascommon.pl:2323-2331`: Christmas and Epiphany's own names only for a version
        // matching `/monastic|196/`, so not before 1955: the Sunday commemorated at the
        // Epiphany octave day's second Vespers has the ferial versicle (13 January 2029).
        if resolver.context.editio == .e1954 {
        } else if weekName.hasPrefix("Nat") {
            name = (day >= 6 && day < 13) ? "Epi" : "Nat"
        } else if weekName.range(of: "^Epi[01]", options: .regularExpression) != nil, day < 14 {
            name = "Epi"
        }
        let path = "Psalterium/Special/Major Special"
        for candidateInd in [ind, 1, 3, 2] {
            let section = "\(name) Versum \(candidateInd)"
            if resolver.sectionExists(path: path, section: section) { return (path, section) }
        }
        return nil
    }

    /// `officestring()`'s monthday merge also rewrites the merged office's title
    /// (`SetupString.pl:744-760`): `$rank[0] .= " $w $m"`, the week of the month as a
    /// Roman ordinal (`I.`...`V.`) and the month's genitive from `Psalterium/Comment.txt`'s
    /// `[Menses]` (August to December). Confirmed real: "Commemoratio Dominica X Post
    /// Pentecosten III. Augusti" (16 August 2025).
    static func monthdayTitleSuffix(
        office: String, day: Int, month: Int, year: Int, tomorrow: Bool, modernStyle: Bool = true
    ) -> String {
        guard Self.participatesInMonthdayMerge(office: office),
            let key = Computus.monthday(day: day, month: month, year: year, tomorrow: tomorrow, modernStyle: modernStyle),
            let match = key.firstMatch(of: /^([0-9][0-9])([0-9])-[0-9]/),
            let monthNumber = Int(match.1), let week = Int(match.2)
        else { return "" }
        let months = ["Augusti", "Septembris", "Octobris", "Novembris", "Decembris"]
        let weeks = ["I.", "II.", "III.", "IV.", "V."]
        guard months.indices.contains(monthNumber - 8), weeks.indices.contains(week - 1) else { return "" }
        return " \(weeks[week - 1]) \(months[monthNumber - 8])"
    }

    /// Substitutes a `"N."`/`"N. et N."` placeholder in a generic Commune collect (or,
    /// with `isAntiphon: true`, an antiphon) with the winning office's own saint name —
    /// DO's `replaceNdot()` (`specials.pl:778-817`), confirmed against the real oracle
    /// fixture for 5 February 2026 (`Sancti/02-05`, falling back to `Commune/C6`'s
    /// `"...beátæ N. Vírginis..."`, real rendered result `"...beátæ Agathæ
    /// Vírginis..."`). No-ops when `text` has no `"N."` at all (a proper collect that
    /// already names the saint directly, the common case) or the office defines no
    /// `[Name]` of its own.
    ///
    /// **The `"Ant="`-tagged variant selection is ported** (`specials.pl:797-800`'s own
    /// "Doctor Antiphone: Casus vocativus"): when `isAntiphon` is true *and* the text
    /// itself starts with `"O"`/`"Ó"` (optionally followed by a comma) and whitespace —
    /// or is literally the Common of Doctors' own `"O Doctor óptime"` — the `[Name]`
    /// section's own `"Ant="`-tagged line wins over the plain/default one, if present.
    /// Confirmed real for 14 January 2025 (St Hilary, a Doctor): `Sancti/01-14`'s own
    /// `[Name]` is `"Hilárium\n(sed rubrica 1570 aut rubrica 1617)\nHilárii\nAnt=Hilári"`
    /// — the Oratio gets the plain `"Hilárium"`, but `Commune/C4a`'s own Magnificat
    /// antiphon `"O Doctor óptime, * ... beáte N., ..."` needs the vocative `"Hilári"`
    /// instead, which this project's engine was never substituting into the antiphon at
    /// all before (it wasn't calling this function there), rendering the literal `"N."`.
    ///
    /// **Not ported:** the `"Invit="`-tagged variant (a Matins-only Invitatory case, out
    /// of this project's Vespers-only scope) and the `"Oratio="` tag itself (real
    /// example found: `Sancti/02-05`'s own `[Name]` carries a `"Postcommunio=Agatha"`
    /// tag for a *Mass* proper, not an Office one — confirms the tagging convention is
    /// real, but no real `[Name]` this project's own oracle sweep has found carries an
    /// `"Oratio="` tag specifically, so the default/untagged line already serves that
    /// role correctly without it).
    func substituteName(in text: String, office: String, resolver: SectionResolver, isAntiphon: Bool = false) -> String {
        guard text.contains("N."), resolver.sectionExists(path: office, section: "Name") else { return text }
        let lines = resolver.resolve(path: office, section: "Name")
            .split(separator: "\n", omittingEmptySubsequences: false).map(String.init).filter { !$0.isEmpty }
        guard !lines.isEmpty else { return text }

        let isVocativeEligible = isAntiphon
            && (text.range(of: #"^[OÓ],?\s"#, options: .regularExpression) != nil || text.hasPrefix("O Doctor óptime"))
        var candidates = lines
        if isVocativeEligible, lines.contains(where: { $0.hasPrefix("Ant=") }) {
            candidates = lines.filter { $0.hasPrefix("Ant=") }
        } else if text.range(of: #"^L..*N\.\."#, options: .regularExpression) != nil, lines.contains(where: { $0.hasPrefix("Invit=") }) {
            // A widow's invitatory takes the genitive (`specials.pl:801-805`): "In
            // solemnitáte sanctæ Ioánnæ Francíscæ", 21 August.
            candidates = lines.filter { $0.hasPrefix("Invit=") }
        } else if lines.contains(where: { $0.hasPrefix("Oratio=") }) {
            candidates = lines.filter { $0.hasPrefix("Oratio=") }
        }
        guard var name = candidates.first, !name.isEmpty else { return text }
        if let equals = name.firstIndex(of: "=") {
            name = String(name[name.index(after: equals)...])
        }
        guard !name.isEmpty else { return text }

        var result = text
        if let range = result.range(of: #"N\. .*? N\."#, options: .regularExpression) {
            result.replaceSubrange(range, with: name)
        }
        return result.replacingOccurrences(of: "N.", with: name)
    }

    /// `orationes.pl:55-61`'s "Oratio Dominica" rule-flag redirect: a ferial file whose
    /// own `[Rule]` names this (real example: `Tempora/Epi4-1`, "Feria Secunda infra
    /// Hebdomadam IV post Epiphaniam") defines no collect of its own at all — the real
    /// Oratio comes from *that same week's own Sunday* file instead (`"$weekName-0"`,
    /// e.g. `Tempora/Epi4-0`), not the feria's own file or its (usually nonexistent)
    /// Commune. `Epi1`/`Nat` weeks are a further named exception in the real Perl,
    /// always redirecting to `Tempora/Epi1-0a` specifically regardless of which of the
    /// two matched — confirmed real (`Tempora/Epi1-0a.txt` exists as its own distinct
    /// file). Found via a full 2025-2040 sweep: ~895 of 5,844 days (~15%) were silently
    /// rendering with no Oratio section at all before this, every one an ordinary
    /// Feria/Sabbato whose own file carries exactly this rule.
    ///
    /// **A second, dynamic trigger for the same redirect** — `orationes.pl:44-53`'s own
    /// "Special handling for days during the suppressed octave of the Epiphany": when
    /// the current week is `Epi1` and the winning office's own `[Rule]` carries `"Infra
    /// octavam Epiphaniæ Domini"` (every day 7–12 January's own `Sancti/` file has this,
    /// confirmed by grepping the whole corpus), the real Perl *synthesizes* an "Oratio
    /// Dominica" flag on the fly (`$rule .= "Oratio Dominica\n"`) even though the
    /// office's own literal `[Rule]` text never says so — triggering the exact same
    /// `Epi1-0a` redirect above, for a `Sancti/`-prefixed office this time, not a
    /// `Tempora/` one. The real comment explains *why*: "before the Sunday [that used to
    /// fall within the octave], the collect of the Epiphany is said, as in the past;
    /// afterwards, the collect of the Sunday is said" — under 1955/1960 rubrics, an
    /// octave weekday reached only *after* that week has already become `Epi1` (i.e.
    /// after the actual Sunday has passed) no longer uses Epiphany's own collect at all.
    /// Confirmed real for 12 January 2026 (`Sancti/01-12`, the Monday after that year's
    /// 11 January Sunday within the octave): the real fixture's own collect is exactly
    /// `Epi1-0a`'s "Vota, quaesumus, Domine..." — not `Sancti/01-06`'s own "Deus, qui
    /// hodierna die..." this project's engine rendered instead, reached via the
    /// office's own ordinary `"vide Sancti/01-06"` Commune-chain fallback (a real
    /// mechanism, just the wrong one for this specific case) — and *not* reached at all
    /// for 7 January the same year (still within the pre-Sunday part of the octave,
    /// week `Nat1`, not yet `Epi1`), where the real fixture *does* still show Epiphany's
    /// own collect, confirming the week-name gate (not a blanket octave-wide override).
    func oratioDominicaOffice(rule: String, weekName: String) -> String? {
        let hasLiteralFlag = rule.range(of: "Oratio Dominica", options: .caseInsensitive) != nil
        // `$version =~ /1955|196/`: before 1955 the octave keeps the Epiphany's collect
        // (12 January 2026).
        let hasSyntheticEpiphanyOctaveFlag = context.editio != .e1954 &&
            weekName.hasPrefix("Epi1") && rule.range(of: "Infra octavam Epiphaniæ Domini", options: .caseInsensitive) != nil
        guard hasLiteralFlag || hasSyntheticEpiphanyOctaveFlag else { return nil }
        if weekName.range(of: "Epi1|Nat", options: [.regularExpression, .caseInsensitive]) != nil {
            return "Tempora/Epi1-0a"
        }
        return "Tempora/\(weekName)-0"
    }

    /// Ports `extract_common()`'s own three-way dispatch (`horascommon.pl:1475-1519`)
    /// for a bare (no `/`) reference — this project's own earlier version always
    /// assumed `"Commune/$ref"`, which is only actually branch 1 there
    /// (`^(ex|vide)\s*C[0-9]+[a-z]*-*[123]*`, a genuine Commune *code*, e.g. `"C4a"`,
    /// `"C6-1"`). The real catch-all branch (`horascommon.pl:1513-1514`) defaults a
    /// bare reference that *doesn't* match that Commune-code shape to `"Tempora/"`
    /// instead — confirmed real and necessary: `Tempora/Pasc7-1`'s own `[Rank]` names
    /// `"ex Pasc7-0"` (Pentecost Sunday's own file, for the ferias within its octave),
    /// and the old `"Commune/Pasc7-0"` guess resolved to a file that doesn't exist,
    /// silently losing that whole chain — found via a full 2025-2040 content audit
    /// once the new season-prefix fallback (above) stopped silently absorbing the
    /// resulting gap with generic ordinary-time content.
    private nonisolated(unsafe) static let communeCodeRegex: Regex<AnyRegexOutput> =
        // swiftlint:disable:next force_try
        try! Regex(#"^C[0-9]+[a-z]*-*[123]*$"#)

    static func communeFallbackPath(_ reference: String, resolver: SectionResolver? = nil) -> String? {
        let path = romanCommuneFallbackPath(reference)
        // `extract_common` builds the path with `subdirname` (`horascommon.pl:1496-1514`).
        guard let path, let resolver else { return path }
        return resolver.context.rite.adjusted(path, latin: resolver.corpus)
    }

    private static func romanCommuneFallbackPath(_ reference: String) -> String? {
        var ref = reference
        for prefix in ["vide ", "ex "] where ref.hasPrefix(prefix) {
            ref.removeFirst(prefix.count)
            break
        }
        guard !ref.isEmpty else { return nil }
        if ref.contains("/") { return ref }
        if (try? communeCodeRegex.firstMatch(in: ref)) != nil { return "Commune/\(ref)" }
        return "Tempora/\(ref)"
    }

    /// `extract_common()`'s own Paschaltide branch (`horascommon.pl:1501-1509`), not
    /// previously ported: for a genuine Commune-code reference, during Paschaltide, if a
    /// `"p"`-suffixed variant of that Commune file actually exists (real DO checks with
    /// `-e $paschal_fname`; this project has no "does a file exist" primitive, so
    /// `sectionExists(section: "Officium")` stands in for it — every real Commune file's
    /// own chain eventually reaches an `[Officium]` title, so this is equivalent in
    /// practice), that variant is used instead, unconditionally, for *every* section
    /// looked up against that Commune -- not just the ones the plain variant would have
    /// missed. Confirmed real for 29 April 2025 (S. Petri Martyris, `"vide C2a-1"`, in
    /// the weeks following the Easter Octave): the real fixture's own Magnificat
    /// antiphon, "Sancti et iusti * in Dómino gaudéte, allelúia...", comes from
    /// `Commune/C2a-1p.txt`'s own chain (→ `C2ap` → `C2p` → `C1p`), not the ordinary
    /// `C2a-1` chain this project's engine used to follow instead.
    static func paschalCommuneFallbackPath(_ reference: String, weekName: String, resolver: SectionResolver) -> String? {
        guard let path = communeFallbackPath(reference, resolver: resolver) else { return nil }
        guard weekName.range(of: "Pasc", options: .caseInsensitive) != nil, path.hasPrefix("Commune") else { return path }
        let paschalPath = "\(path)p"
        // `horascommon.pl:1496-1499` looks for the file in the rite's own folder
        // (`subdirname`), with no Roman fallback: the Dominican `CommuneOP` has no Paschal
        // Commons, so its Commons keep their ordinary form (29 April 2026, the Gospel of C2).
        if resolver.context.rite == .dominicanus {
            let name = path.split(separator: "/").last.map(String.init) ?? path
            return resolver.corpus.fileExists(path: "CommuneOP/\(name)p") ? "CommuneOP/\(name)p" : path
        }
        // `C3ap` is a stub (`@Commune/C3p` and its own `[Oratio]`), with no `[Officium]`.
        return resolver.sectionExists(path: paschalPath, section: "Officium") || resolver.sectionExists(path: paschalPath, section: "Oratio")
            ? paschalPath : path
    }

    // MARK: - Psalmodia

    /// `"text;;psalmNumber"` lines (`[Ant Vespera]`/`[Ant Vespera 3]`'s format).
    static func parseAntiphonPsalmPairs(_ text: String) -> [(antiphon: String, psalmNumber: String)] {
        text.split(separator: "\n", omittingEmptySubsequences: false).compactMap { line in
            let parts = line.components(separatedBy: ";;")
            guard parts.count >= 2, !parts[0].isEmpty else { return nil }
            return (parts[0], parts[1])
        }
    }

    /// Confirmed against two real oracle fixtures (`docs/PLAN.md`'s M4 status has the
    /// full story): a `[Ant Vespera]` section can carry antiphons with **no**
    /// `;;psalmNumber` suffix at all, and that alone doesn't say whether the psalms are
    /// ferial or festal — two real communes both do it, for opposite reasons:
    ///
    /// - `Commune/C3.txt` (Several Martyrs): no numbers, and no `Psalm5 Vespera(3)=`
    ///   `[Rule]` entry either — genuinely "ferial," these antiphons replace whichever
    ///   psalms the weekday already assigns (`Sancti/09-16`, Ss. Cornelii et Cypriani).
    /// - `Commune/C6.txt` (Virgins) and `Sancti/02-05` (S. Agatha) itself: no numbers,
    ///   but a `Psalm5 Vespera3=147` `[Rule]` entry — the classic festal convention
    ///   where Vespers' first four psalms are always the Sunday set (109-112) and only
    ///   the fifth is proper, given by that `[Rule]` entry. Confirmed exactly against
    ///   the real fixture for 5 February 2026: psalms 109, 110, 111, 112, **147** (not
    ///   the plain `Psalm5 Vespera=116` entry the same `[Rule]` also carries — `"…
    ///   Vespera3="` is what applies when today's own second Vespers wins, matching
    ///   `Concurrence`'s `isFirstVespersOfTomorrow == false`; the unsuffixed `"…
    ///   Vespera="` presumably covers first Vespers instead, not independently
    ///   confirmed).
    ///
    /// Only when *neither* signal is present (no numbers and no `Psalm5` rule) does this
    /// fall through to the ferial weekday schedule, same as no `[Ant Vespera]` at all. A
    /// `[Ant Vespera]` whose lines *do* carry `;;number` directly (real example:
    /// `Sancti/02-05` itself, S. Agatha's own office file — **not** a Commune fallback
    /// as an earlier pass believed; her `[Ant Vespera]` and `"Psalm5 Vespera3=147"` are
    /// both defined directly on `Sancti/02-05.txt`, never touching `Commune/C6` at
    /// all) is still treated as fully proper and skips both of the above.
    ///
    /// Ports `psalmi.pl:446-461`'s `Ant Vespera 3`/`Ant Vespera` priority for the
    /// **office's own file only**: for second Vespers (`$vespera == 3`, our
    /// `!macroContext.isFirstVespers` — the common, "today's own Vespers" case) DO
    /// tries the office's own numbered `[Ant Vespera 3]` first, falling back to its
    /// plain `[Ant Vespera]` (with the usual Commune fallback) if the office itself has
    /// no `3`-suffixed section; first Vespers never looks at the `3` form at all.
    ///
    /// **Neither the plain nor the `3`-indexed lookup extends to the Commune unless the
    /// rank's own commune reference says `"ex"`, not `"vide"`** (`psalmi.pl`'s
    /// `exists($w{'Ant Vespera 3'})`/`exists($w{'Ant Vespera'})` check only the office's
    /// own hash; every `getproprium('Ant Vespera...', ...)` call that *does* reach the
    /// Commune is gated by `$communetype =~ /ex/`). This was found the hard way twice:
    /// a first attempt let the `3`-index reach `Commune/C3.txt`'s own `[Ant Vespera 3]`
    /// unconditionally, which broke Ss. Cornelii et Cypriani (16 September 2026, `"vide
    /// C3"`) — the real fixture's Vespers antiphon is "Beáti omnes * qui timent Dóminum"
    /// (psalm 127, the plain Wednesday ferial antiphon), not anything from `Commune/C3`
    /// at all, numbered or not. A second attempt gated only the `3`-index and left the
    /// plain `Ant Vespera` lookup unconditional, which broke S. Elisabeth Viduæ
    /// (19 November 2026, `"vide C7a"`) the same way — real DO shows "Psalmi et
    /// antiphonæ ex Psalterio secundum diem" (the plain ferial schedule, Psalm 132
    /// "Ecce quam bonum" first), not `Commune/C7`'s own `[Ant Vespera]` — confirmed by
    /// checking the real site directly. `[Oratio 3]` genuinely *is* Commune/C3's own
    /// text for the 16 September office (confirmed against the same fixture, and
    /// unconditional per `orationes.pl`'s own commune fallback — no `ex`/`vide` gating
    /// there) — Oratio and psalm-antiphon Commune fallback are genuinely different rules
    /// in DO, not the same one applied twice.
    ///
    /// **A third, previously-missed guard on the `3`-indexed lookup's own Commune
    /// extension**: `psalmi.pl:450`'s `elsif (!exists($w{'Ant Vespera'}) && ...)` —
    /// the Commune is only consulted for `Ant Vespera 3` when the office's own file has
    /// *neither* the numbered form *nor the plain one*. Missing this let an office with
    /// its own real plain `[Ant Vespera]` (no `3`-suffixed form of its own) but an
    /// `"ex"`-type Commune that happens to define its *own* `[Ant Vespera 3]` reach that
    /// Commune content wrongly, instead of the office's own plain antiphons — found via
    /// a full 2025-2040 content audit and confirmed real: 1 January (`Sancti/01-01`,
    /// `"ex Sancti/12-25"`) has its own plain `[Ant Vespera]` ("O admirábile
    /// commércium..."), but `Sancti/12-25` also happens to define its own `[Ant Vespera
    /// 3]` ("Tecum princípium...") — the real fixture uses the former, this project's
    /// engine was wrongly reaching the latter. This single gap alone plausibly explains
    /// the large majority of that audit's ~3,600 mismatched Psalmodia days, since any
    /// office shaped this way (own plain antiphons, no numbered form, an `"ex"` Commune
    /// that separately happens to have one) hits it.
    func assemblePsalmodia(
        office: String, resolver: SectionResolver, macroContext: MacroContext, dayOfWeek: Int, englishResolver: SectionResolver?,
        aCapitulo: Bool = false, doublingPath: String? = nil
    ) -> Section {
        let communeReference = macroContext.winningRank.communeReference
        let communeReferenceIsEx = communeReference.range(of: "^ex\\s", options: [.regularExpression, .caseInsensitive]) != nil
        let ownHasPlainAntVespera = resolver.sectionExists(path: office, section: "Ant Vespera")

        func location(section: String, allowCommune: Bool) -> (path: String, section: String)? {
            if resolver.sectionExists(path: office, section: section) { return (office, section) }
            // `paschalCommuneFallbackPath`, not the plain `communeFallbackPath` --
            // `extract_common()`'s own Paschaltide branch (`horascommon.pl:1501-1509`)
            // swaps in a Commune's own "p"-suffixed variant during Paschaltide when one
            // exists, already ported and used by every sibling lookup in this file
            // (Capitulum/Hymnus/Versus/Oratio/Magnificat-antiphon), but this specific
            // Psalmodia antiphon lookup had never been switched over to it, plainly
            // reaching the ordinary (non-Paschal) Commune file instead. Confirmed real
            // for 25 April 2026 (S. Marci Evangelistæ, II. classis, "ex C1a"):
            // `Commune/C1a.txt` has no `[Ant Vespera]` of its own at all, chaining
            // further to `Commune/C1p.txt`'s own real content -- but only via the
            // Paschal variant `Commune/C1ap.txt`'s own `@Commune/C1p` inclusion, which
            // the *plain* `communeFallbackPath` route never reaches at all, since it
            // only ever tries `Commune/C1a` directly. The Paschal-aware route reaches
            // `Commune/C1p.txt`'s own `[Ant Vespera]` ("Sancti tui, Dómine, florébunt
            // sicut lílium, allelúia...") -- exactly the real fixture's own antiphon.
            guard allowCommune, let fallbackPath = Self.paschalCommuneFallbackPath(communeReference, weekName: macroContext.weekName, resolver: resolver),
                resolver.sectionExists(path: fallbackPath, section: section)
            else { return nil }
            return (fallbackPath, section)
        }

        func candidatePairs(
            section: String, allowCommune: Bool
        ) -> (pairs: [(antiphon: String, psalmNumber: String)], location: (path: String, section: String)?) {
            guard let loc = location(section: section, allowCommune: allowCommune) else { return ([], nil) }
            let text = resolver.resolve(path: loc.path, section: loc.section)
            var pairs = Self.parseAntiphonPsalmPairs(text)
            // Only some antiphons numbered (`Sancti/08-01`, *Tu es Petrus* `;;116` alone):
            // the others take the default set's psalm at their place (`psalmi.pl:606-609`),
            // St Peter's Chains at its first Vespers, 31 July 2026.
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init).filter { !$0.isEmpty }
            let partlyNumbered = context.editio == .e1954 && !pairs.isEmpty && pairs.count < lines.count && lines.count == 5
            if pairs.isEmpty || partlyNumbered {
                // `psalmi.pl:606-609`: an antiphon with no `;;N` tag of its own always
                // pairs positionally with `@p` -- but `@p` is *not* always the festal
                // "Psalmi Dominica" 109-113 set. `psalmi.pl:499-524`'s own gate
                // (`$rule =~ /Psalmi Dominica/i || ($commune{Rule} && $commune{Rule} =~
                // /Psalmi Dominica/i)`, this project's 1960/non-Cist scope) decides which
                // of two real sources supplies `@p`: when the gate passes, `"Day0
                // $hora"` (109-113, the festal default); when it doesn't, the *plain
                // weekday* default `"Day$dayofweek $hora"` instead — `$dayofweek` being
                // the actual calendar day of the date being rendered, not the winning
                // Sunday office's own natural day, so a Sunday reached via *first*
                // Vespers (rendered on the preceding Saturday's own date) gets Saturday's
                // own numbers, not Sunday's. Confirmed real for 29 November 2025 (First
                // Vespers of Advent I, `Tempora/Adv1-0`, reached on its own Saturday
                // date): `[Rule]` has no "Psalmi Dominica" tag and no Commune at all, so
                // the gate fails — the real fixture's own first psalm is "143(1-8)",
                // `Psalmi major.txt`'s own "Day6 Vespera" (Saturday) first entry, not
                // "109". Contrast 30 November 2025 (the same Sunday's own *second*
                // Vespers, rendered on the Sunday's own date, `$dayofweek == 0`): the
                // real fixture *does* use 109-113 there — not because of the gate (still
                // fails, same Rule) but because `"Day0 Vespera"` *is* the ordinary
                // Sunday-default numbering anyway. Confirmed against the same office
                // both ways this project's earlier version conflated into one hardcoded
                // festal default, having only ever checked the second-Vespers case.
                let antiphons = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init).filter { !$0.isEmpty }
                if antiphons.count == 5 {
                    let communeRule = Self.communeFallbackPath(communeReference, resolver: resolver).map { resolver.resolve(path: $0, section: "Rule") }
                    let usesFestalSet =
                        macroContext.winningRule.range(of: "Psalmi Dominica", options: .caseInsensitive) != nil
                        || (communeRule?.range(of: "Psalmi Dominica", options: .caseInsensitive) != nil)
                    let numberSourceDay = usesFestalSet ? 0 : dayOfWeek
                    let numberSourceText = resolver.resolve(path: "Psalterium/Psalmi/Psalmi major", section: "Day\(numberSourceDay) Vespera")
                    let numbers = Self.parseAntiphonPsalmPairs(numberSourceText).map(\.psalmNumber)
                    // The 5th psalm's own `Psalm5` override, if any, is applied
                    // unconditionally further down (`psalmi.pl:560-586`'s own check
                    // runs regardless of whether the antiphon already carries a
                    // `;;N` tag) — this default is only the un-overridden baseline.
                    pairs = zip(antiphons, numbers).map { line, number in
                        let parts = line.components(separatedBy: ";;")
                        return parts.count >= 2 ? (parts[0], parts[1]) : (line, number)
                    }
                }
            }
            return (pairs, pairs.isEmpty ? nil : loc)
        }

        var pairs: [(antiphon: String, psalmNumber: String)] = []
        var winningLocation: (path: String, section: String)?
        if !macroContext.isFirstVespers {
            (pairs, winningLocation) = candidatePairs(section: "Ant Vespera 3", allowCommune: communeReferenceIsEx && !ownHasPlainAntVespera)
        }
        if pairs.isEmpty {
            (pairs, winningLocation) = candidatePairs(section: "Ant Vespera", allowCommune: communeReferenceIsEx)
        }

        var usedWeekdaySchedule = false
        let weekdaySection = "Day\(dayOfWeek) Vespera"
        if pairs.isEmpty {
            usedWeekdaySchedule = true
            let weekdayText = resolver.resolve(path: "Psalterium/Psalmi/Psalmi major", section: weekdaySection)
            pairs = Self.parseAntiphonPsalmPairs(weekdayText)
        }

        // `psalmi.pl:560-586`'s own `Psalm5` override applies to the 5th psalm slot
        // *unconditionally* — checked regardless of whether that antiphon already
        // carries its own explicit `;;N` tag, not only in the unnumbered-antiphon
        // festal-default case `festalFifthPsalmNumber` was originally scoped to.
        // Confirmed real for 15 June 2025 (Trinity Sunday, `Tempora/Pent01-0`): its
        // own `[Ant Vespera]` antiphons are all explicitly numbered, the fifth
        // tagged `;;116` directly — but this date is Trinity's own *second* Vespers,
        // and its own `[Rule]` has `"Psalm5 Vespera3=113"` (a *different* value from
        // its `"Psalm5 Vespera=116"`, for first Vespers), so the real fifth psalm is
        // 113, not the antiphon's own literal tag.
        // Before 1955 as DO has it: never over the psalter's weekday psalms (`@antiphones`
        // empty), and at first Vespers only `Psalm5 Vespera=` (St Martin's `Vespera3=131`
        // is not said at his first Vespers, 10 November 2026).
        let divinoAfflatu = context.editio == .e1954
        if pairs.count == 5, !(divinoAfflatu && usedWeekdaySchedule),
            let override = festalFifthPsalmNumber(office: office, resolver: resolver, isFirstVespers: macroContext.isFirstVespers, noFallback: divinoAfflatu)
        {
            pairs[4].psalmNumber = override
        }
        let englishFifthPsalm = englishResolver != nil && pairs.count == 5 && !aCapitulo && !usedWeekdaySchedule
            ? englishColumnFifthPsalm(office: office, resolver: resolver, macroContext: macroContext, latin: pairs[4].psalmNumber) : nil

        // English antiphon *text* only (never the psalm numbers, which are Latin's own
        // parsed values regardless of language) -- queried at the exact same location
        // Latin resolved to, per `resolvedLocation`'s own reasoning: never substitute a
        // different, mismatched section just because it happens to exist in English.
        var englishAntiphons: [String?] = Array(repeating: nil, count: pairs.count)
        if let englishResolver {
            let englishRawText: String?
            if usedWeekdaySchedule {
                englishRawText = englishResolver.sectionExists(path: "Psalterium/Psalmi/Psalmi major", section: weekdaySection)
                    ? englishResolver.resolve(path: "Psalterium/Psalmi/Psalmi major", section: weekdaySection) : nil
            } else if let winningLocation {
                englishRawText = englishResolver.sectionExists(path: winningLocation.path, section: winningLocation.section)
                    ? englishResolver.resolve(path: winningLocation.path, section: winningLocation.section) : nil
            } else {
                englishRawText = nil
            }
            if let englishRawText {
                let englishPairs = Self.parseAntiphonPsalmPairs(englishRawText)
                if !englishPairs.isEmpty, englishPairs.count == pairs.count {
                    englishAntiphons = englishPairs.map { $0.antiphon }
                } else if englishPairs.isEmpty {
                    // Unnumbered antiphons (the festal-fifth-psalm case): zip raw lines
                    // positionally, same as the Latin side does.
                    let englishLines = englishRawText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init).filter { !$0.isEmpty }
                    if englishLines.count == pairs.count { englishAntiphons = englishLines }
                } else if context.editio == .e1954 {
                    // Numbered in part (`Sancti/08-01`): each line's antiphon, at its place.
                    let englishLines = englishRawText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init).filter { !$0.isEmpty }
                    if englishLines.count == pairs.count { englishAntiphons = englishLines.map { $0.components(separatedBy: ";;")[0] } }
                }
            }
        }

        // Ports `psalmi.pl:627-644`'s Paschaltide-Alleluia replacement for the case
        // it's confirmed correct for: no office/Commune `[Ant Vespera]` exists at all
        // (`usedWeekdaySchedule`, our equivalent of `!exists($winner{"Ant $hora"})`'s
        // primary clause -- with nothing found, `$communetype !~ /ex/i` is vacuously
        // true too, so this case needs no further gating). Confirmed against the real
        // oracle fixture for 20 April 2026 (a plain Paschaltide ferial Monday, IV.
        // classis, no Sancti office): the rendered antiphon before *and* after all
        // five psalms is exactly `alleluia_ant()`'s "Allelúia, * allelúia, allelúia."
        // (open) / "Allelúia, allelúia, allelúia." (close, no asterisk) -- this project
        // already stores one antiphon string for both ends (confirmed harmless by the
        // Agatha oracle test's own five *distinct* antiphons, each of which also drops
        // the asterisk on DO's real closing repeat), so the asterisk form is kept for
        // both here rather than modelling DO's open/close distinction separately.
        //
        // `psalmi.pl:629`'s full OR-condition is `!exists($winner{"Ant $hora"}) ||
        // $commune =~ /C10/` -- the second branch (a Sunday within Paschaltide using the
        // Common-of-Sundays) still gets replaced even when that Commune *does* supply
        // generic antiphons (so `pairs` wouldn't be empty and `usedWeekdaySchedule`
        // wouldn't fire on its own). `$communetype !~ /ex/i` gates the *whole*
        // condition in the real Perl, not just this branch -- `communeReferenceIsEx`
        // being false is what actually lets a `"vide C10"` reference reach this
        // replacement at all (an `"ex C10"` office already has its own real antiphons
        // reaching this point via the Commune fallback above, so it correctly doesn't
        // get overwritten).
        //
        // **Not independently confirmed against a real fixture**: a full search of
        // every `Sancti/*.txt` file referencing `C10` found none whose calendar date
        // can ever fall within Paschaltide (all the real examples sit in
        // July-November) -- this branch may be effectively unreachable for the
        // Universal Calendar dates this project's alpha scope actually covers. Ported
        // for faithfulness to the real condition and because the oracle sweep across
        // 2025-2040 exercises it as a no-op either way, not because a specific date
        // proved it right.
        let communeIsC10 = communeReference.range(of: "C10") != nil
        if (usedWeekdaySchedule || (communeIsC10 && !communeReferenceIsEx)),
            macroContext.weekName.range(of: "Pasc", options: .caseInsensitive) != nil
        {
            let alleluia = alleluiaAntiphon(resolver: resolver)
            pairs = pairs.map { (antiphon: alleluia, psalmNumber: $0.psalmNumber) }
            if let englishResolver {
                let englishAlleluia = alleluiaAntiphon(resolver: englishResolver)
                englishAntiphons = Array(repeating: englishAlleluia, count: pairs.count)
            }
        }

        // `Septuagesima_vesp` (`horas.pl:216-221`) keeps the alleluias only on the Saturday:
        // the Little Office's first Vespers of the Purification on Septuagesima Sunday lose
        // theirs (1 February 2026).
        let keepsAlleluia = macroContext.isFirstVespers
            && (context.editio != .e1954 || macroContext.weekName != "Votiva" || dayOfWeek == 6)
        pairs = pairs.map {
            (
                antiphon: Self.applyingSeasonalAlleluia(
                    to: $0.antiphon, weekName: macroContext.weekName, isFirstVespers: keepsAlleluia, season: macroContext.seasonWeekName
                ), psalmNumber: $0.psalmNumber
            )
        }
        englishAntiphons = englishAntiphons.map {
            $0.map { Self.applyingSeasonalAlleluia(to: $0, weekName: macroContext.weekName, isFirstVespers: keepsAlleluia, english: true, season: macroContext.seasonWeekName) }
        }

        var units: [Unit] = []
        var psalmCounter = 0
        for (index, pair) in pairs.enumerated() {
            let english = index < englishAntiphons.count ? englishAntiphons[index] : nil
            // `antetpsalm` (`psalmi.pl:696-704`): "109;110;111" is several psalms under one
            // antiphon (the Dominican Easter week, `psalmi.pl:555`), the Gloria only
            // after the last.
            // Perl reads a psalm argument's leading number (`&psalm(138 is missing!)` is 138:
            // DO's own unresolved St Matthias antiphon, 24 February 2026).
            let numbers = pair.psalmNumber.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                .map { number in number.firstMatch(of: /^\d+(\([^)]*\))?/).map { String($0.output.0) } ?? number }
            let gloriaCount = numbers.count > 1
                ? gloriaUnits(resolver: resolver, macroContext: macroContext, englishResolver: englishResolver).count : 0
            var psalms: [(title: String, content: [Unit])] = []
            for (offset, number) in numbers.enumerated() {
                var (title, content) = psalmUnits(
                    number: number, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver,
                    englishNumber: index == 4 ? englishFifthPsalm : nil
                )
                if offset < numbers.count - 1 { content.removeLast(min(gloriaCount, content.count)) }
                psalms.append((title, content))
            }
            guard !psalms.isEmpty else { continue }
            let psalmTitle = psalms[0].title
            var psalmContent = psalms[0].content

            // Direct feedback, comparing a real rendering against real DO output: DO's
            // own getantcross() (horas.pl:238-278) walks an antiphon's words against
            // its psalm's own first verse, word by word, and marks the point where
            // they stop matching with a "‡" dagger -- covering not just a whole-verse
            // quote (e.g. Psalm 132's antiphon "Ecce quam bonum..." verbatim repeats
            // 132:1) but any partial-prefix quote too (e.g. Psalm 109's antiphon
            // quoting only "Dixit Dominus Domino meo", confirmed against the real
            // fixture for 19 January 2025). `horasscripts.pl:619-621` is the sole call
            // site: if the result ends with the dagger (nothing left of verse 1 to
            // append -- the whole-verse case), the dagger moves to the very start of
            // verse 2 instead, and verse 1's own ordinary mid-verse `*` split is
            // dropped entirely (shown as one plain, unsplit line, confirmed against the
            // real fixture for 2 January 2025). Otherwise the dagger lands wherever the
            // match stopped, right after any punctuation immediately following it (most
            // often the verse's own natural `*`). The antiphon's own display text gets
            // a trailing "‡" whenever the match succeeds at all, not only on a whole
            // match -- confirmed empirically against both real fixtures above. Found via
            // a full 2025-2040 content audit, generalising an earlier whole-verse-only
            // special case that the same audit had already shown explained a large
            // share of the mismatched Psalmodia days -- a psalm quoted, in whole or in
            // part, by its own antiphon is a common pattern, not a rare one.
            // DO crosses the antiphon before its alleluias go: one that began "Allelúia, *"
            // (Sunday Lauds from Septuagesima, St Thomas Aquinas on Quinquagesima Sunday,
            // 7 March 2038) matches no psalm, and its leftover ", *" shows it.
            let lostAlleluia = pair.antiphon.trimmingCharacters(in: .whitespaces).hasPrefix(",")
            // Under 1954 a Vespers that isn't of a double says only the antiphon's opening first.
            let doubled = antiphonsDoubled(hour: .vesperae, rank: macroContext.winningRank, path: doublingPath ?? office)
            let openingLatin = doubled ? pair.antiphon : Self.antiphonIncipit(pair.antiphon)
            let openingEnglish = doubled ? english : english.map(Self.antiphonIncipit)
            let (taggedPsalmContent, latinMatched, englishMatched) = lostAlleluia ? (psalmContent, false, false)
                : Self.applyingAntiphonDagger(antiphon: openingLatin, englishAntiphon: openingEnglish, psalmContent: psalmContent)
            psalmContent = taggedPsalmContent
            let antiphonText = latinMatched ? "\(openingLatin) ‡" : openingLatin
            let englishAntiphonText = englishMatched ? openingEnglish.map { "\($0) ‡" } : openingEnglish

            units.append(.antiphon(antiphonText, english: englishAntiphonText))
            psalmCounter += 1
            units.append(.psalmTitle("\(psalmTitle) [\(psalmCounter)]"))
            units.append(contentsOf: psalmContent)
            for psalm in psalms.dropFirst() {
                psalmCounter += 1
                units.append(.psalmTitle("\(psalm.title) [\(psalmCounter)]"))
                units.append(contentsOf: psalm.content)
            }
            units.append(.antiphon(Self.closingAntiphon(pair.antiphon), english: english.map(Self.closingAntiphon)))
        }
        return Section(kind: .psalmodia, units: units)
    }

    /// Ports `depunct()` (`horas.pl:280-292`) for word comparison: strips the same
    /// punctuation, folds the same accented vowels, and normalises J/j to I/i (source
    /// text can carry either spelling before this project's own "I not J" orthography
    /// pass runs elsewhere).
    static func depunctuatedWord(_ word: Substring) -> String? {
        var result = ""
        for scalar in word.unicodeScalars {
            switch scalar {
            case ".", ",", ":", ";", "?", "!", "\"", "'", "*", "(", ")": continue    // `[.,:?!"';*()]`
            case "á", "Á": result.append("a")
            case "é", "É": result.append("e")
            case "í", "Í": result.append("i")
            case "j": result.append("i")
            case "J": result.append("I")
            case "ó", "ö", "õ", "Ó", "Ö", "Ô": result.append("o")
            case "ú", "ü", "û", "Ú", "Ü", "Û": result.append("u")
            case "æ": result.append("ae")
            case "œ": result.append("oe")
            default: result.unicodeScalars.append(scalar)
            }
        }
        let lowered = result.lowercased()
        return lowered.isEmpty ? nil : lowered
    }

    /// Ports `getantcross()` (`horas.pl:238-278`): walks the psalm verse's own words and
    /// the antiphon's own words in lockstep (skipping either side's punctuation-only
    /// tokens via `depunctuatedWord`, exactly like the real `depunct()`-based
    /// comparison), and reports where the antiphon's words stop matching the verse's --
    /// the "‡" dagger point. Returns `nil` when there's no match at all, or when the
    /// antiphon runs longer than the verse (`horas.pl:250`'s own `return $psalmline if
    /// ($aind < @antline && $pind == @psalmline)` -- functionally "leave the verse
    /// untouched" here, since a no-op return is the same as never applying a dagger).
    ///
    /// A verse token skipped *during* the matching loop (either side's own mid-match
    /// punctuation, e.g. a "*" that happens to fall between two matched words) is
    /// dropped entirely from the output, never reappearing -- but a verse token skipped
    /// *after* the match ends (trailing punctuation immediately following the
    /// antiphon's last matched word, most often the verse's own natural "*" split
    /// point) is kept, appended literally right before the dagger. This asymmetry is
    /// exactly what makes a *whole* Psalm 132:1 quoted by its antiphon (dagger falls at
    /// the very end, past the verse's own trailing "." with no "*" ever met after the
    /// match) render differently from a *partial* Psalm 109:1 quote (dagger falls right
    /// after the verse's own mid-verse "*", hit only once the match had already ended)
    /// -- confirmed against both real fixtures (2 and 19 January 2025).
    static func daggerTokens(verseTokens: [String], antiphonTokens: [String]) -> [String]? {
        var pind = 0
        var aind = 0
        var output: [String] = []
        var matchedAnyWord = false

        while aind < antiphonTokens.count, pind < verseTokens.count {
            let rawVerseToken = verseTokens[pind]
            pind += 1
            guard let verseWord = depunctuatedWord(Substring(rawVerseToken)) else { continue }

            let rawAntiphonToken = antiphonTokens[aind]
            aind += 1
            guard let antiphonWord = depunctuatedWord(Substring(rawAntiphonToken)) else {
                pind -= 1
                continue
            }

            guard verseWord.contains(antiphonWord) else { return nil }
            output.append(rawVerseToken)
            matchedAnyWord = true
        }

        guard matchedAnyWord, !(aind < antiphonTokens.count && pind == verseTokens.count) else { return nil }

        while pind < verseTokens.count, depunctuatedWord(Substring(verseTokens[pind])) == nil {
            output.append(verseTokens[pind])
            pind += 1
        }
        output.append("‡")
        output.append(contentsOf: verseTokens[pind...])
        return output
    }

    /// Reconstructs a `.verse` unit's original, space-tokenised source line from its
    /// already-split `firstHalf`/`secondHalf` display halves -- the "*" that display
    /// attaches directly to `firstHalf`'s last word becomes its own token again,
    /// matching how DO's own source line looks before `horasscripts.pl`'s display-time
    /// split runs.
    static func sourceTokens(firstHalf: String, secondHalf: String) -> [String] {
        var tokens = firstHalf.split(separator: " ").map(String.init)
        guard !secondHalf.isEmpty else { return tokens }
        if let last = tokens.last, last.hasSuffix("*") {
            let withoutAsterisk = String(last.dropLast())
            if withoutAsterisk.isEmpty {
                tokens.removeLast()
            } else {
                tokens[tokens.count - 1] = withoutAsterisk
            }
        }
        tokens.append("*")
        tokens.append(contentsOf: secondHalf.split(separator: " ").map(String.init))
        return tokens
    }

    /// The inverse of `sourceTokens`: turns a dagger-annotated token stream back into
    /// display halves. A "*" still present splits the line exactly as before; the
    /// dagger (wherever it landed) simply travels with whichever half it ends up in.
    static func displayHalves(from tokens: [String]) -> (first: String, second: String) {
        guard let starIndex = tokens.firstIndex(of: "*") else {
            return (tokens.joined(separator: " "), "")
        }
        let firstTokens = tokens[..<starIndex]
        let secondTokens = tokens[(starIndex + 1)...]
        let first = firstTokens.isEmpty ? "*" : "\(firstTokens.joined(separator: " "))*"
        return (first, secondTokens.joined(separator: " "))
    }

    /// Which column of a `.verse` unit an edit applies to: DO runs `getantcross()` on each
    /// language's own column, with that column's own antiphon (`horasscripts.pl:617-621`
    /// is inside `psalm()`, called once per column by `print_content`), so the Latin and
    /// English can each match, or not, independently.
    enum VerseColumn { case latin, english }

    /// Prepends "‡ " to the next `.verse` unit after `index`, in one column (the whole-
    /// verse case of the dagger rule, `horasscripts.pl:619-621`): a psalm's own verse 2,
    /// which always immediately follows verse 1.
    static func addingLeadingDagger(toVerseAfter index: Int, in units: [Unit], column: VerseColumn) -> [Unit] {
        var units = units
        guard let nextVerseIndex = units[(index + 1)...].firstIndex(where: {
            if case .verse = $0 { return true } else { return false }
        }) else { return units }
        guard case .verse(let reference, let firstHalf, let secondHalf, let firstEnglish, let secondEnglish) = units[nextVerseIndex] else {
            return units
        }
        switch column {
        case .latin:
            units[nextVerseIndex] = .verse(
                reference: reference, firstHalf: "‡ \(firstHalf)", secondHalf: secondHalf,
                firstHalfEnglish: firstEnglish, secondHalfEnglish: secondEnglish
            )
        case .english:
            guard let firstEnglish else { return units }
            units[nextVerseIndex] = .verse(
                reference: reference, firstHalf: firstHalf, secondHalf: secondHalf,
                firstHalfEnglish: "‡ \(firstEnglish)", secondHalfEnglish: secondEnglish
            )
        }
        return units
    }

    /// The general `getantcross()` dagger port for one column's first verse: `nil` when
    /// the antiphon doesn't quote it at all (the ordinary case); otherwise the verse's new
    /// halves, and whether the whole verse matched (the dagger then moves to verse 2).
    static func daggered(firstHalf: String, secondHalf: String, antiphon: String) -> (first: String, second: String, whole: Bool)? {
        let verseTokens = Self.sourceTokens(firstHalf: firstHalf, secondHalf: secondHalf)
        let antiphonTokens = antiphon.split(separator: " ").map(String.init)
        guard let taggedTokens = Self.daggerTokens(verseTokens: verseTokens, antiphonTokens: antiphonTokens) else { return nil }
        if taggedTokens.last == "‡" {
            return (taggedTokens.dropLast().joined(separator: " "), "", true)
        }
        let (first, second) = Self.displayHalves(from: taggedTokens)
        return (first, second, false)
    }

    /// Applies the dagger rule to a psalm's first verse, in the Latin column against
    /// `antiphon` and in the English column against `englishAntiphon`, each on its own.
    /// Returns whether each column's antiphon matched (its display text then ends " ‡").
    static func applyingAntiphonDagger(
        antiphon: String, englishAntiphon: String?, psalmContent: [Unit]
    ) -> (units: [Unit], latinMatched: Bool, englishMatched: Bool) {
        guard let firstVerseIndex = psalmContent.firstIndex(where: {
            if case .verse = $0 { return true } else { return false }
        }), case .verse(let reference, var firstHalf, var secondHalf, var firstEnglish, var secondEnglish) = psalmContent[firstVerseIndex]
        else { return (psalmContent, false, false) }

        var units = psalmContent
        var latinWhole = false
        var englishWhole = false
        let latin = Self.daggered(firstHalf: firstHalf, secondHalf: secondHalf, antiphon: antiphon)
        if let latin {
            (firstHalf, secondHalf, latinWhole) = latin
        }
        var english: (first: String, second: String, whole: Bool)?
        // Paired whole (Pius XII), the English column's first verse is the block's.
        if let englishAntiphon, firstEnglish == nil,
            let blockIndex = units.firstIndex(where: { if case .englishPsalm = $0 { return true } else { return false } }),
            case .englishPsalm(var verses) = units[blockIndex], let first = verses.first,
            let matched = Self.daggered(firstHalf: first.firstHalf, secondHalf: first.secondHalf, antiphon: englishAntiphon)
        {
            verses[0] = PsalmVerse(reference: first.reference, firstHalf: matched.first, secondHalf: matched.second)
            if matched.whole, verses.count > 1 {
                verses[1] = PsalmVerse(reference: verses[1].reference, firstHalf: "‡ \(verses[1].firstHalf)", secondHalf: verses[1].secondHalf)
            }
            units[blockIndex] = .englishPsalm(verses)
            english = matched
        }
        if let englishAntiphon, let englishFirst = firstEnglish {
            english = Self.daggered(firstHalf: englishFirst, secondHalf: secondEnglish ?? "", antiphon: englishAntiphon)
            if let english {
                firstEnglish = english.first
                secondEnglish = english.second
                englishWhole = english.whole
            }
        }
        units[firstVerseIndex] = .verse(
            reference: reference, firstHalf: firstHalf, secondHalf: secondHalf, firstHalfEnglish: firstEnglish, secondHalfEnglish: secondEnglish
        )
        if latinWhole { units = Self.addingLeadingDagger(toVerseAfter: firstVerseIndex, in: units, column: .latin) }
        if englishWhole { units = Self.addingLeadingDagger(toVerseAfter: firstVerseIndex, in: units, column: .english) }
        return (units, latin != nil, english != nil)
    }

    /// Ports `alleluia_ant()`'s plain (non-GABC) form (`"$u, * $l, $l."`,
    /// `LanguageTextTools.pm:120-129`), reusing `alleluia()`'s own bare-word extraction
    /// (`"v. Allelúia."` → `"Allelúia"`, stripping the `v.` label and trailing period)
    /// rather than `ScriptMacros`'s `&Alleluia` macro, which returns the Incipit's full
    /// versicle/response pair (or the Lenten `"Laus tibi"` swap), not the bare word.
    func alleluiaAntiphon(resolver: SectionResolver) -> String {
        let text = resolver.resolve(path: SectionResolver.prayersPath, section: "Alleluia")
        let firstLine = text.split(separator: "\n", omittingEmptySubsequences: false).first.map(String.init) ?? ""
        var word = DOMarkers.stripLineLabel(firstLine)
        if word.hasSuffix(".") { word.removeLast() }
        let lower = word.lowercased()
        return "\(word), * \(lower), \(lower)."
    }

    /// `$antecapitulum` (`horascommon.pl:1253-1262`): *a capitulo* says today's antiphons
    /// only if today has its own `[Ant Vespera 3]` or `[Ant Vespera]`, or, from the II
    /// class up, its Commune has; otherwise the whole psalmody is tomorrow's (20 January
    /// 2026: Ss. Fabian and Sebastian have none, so St Agnes's antiphons and psalms).
    func aCapituloHasAntiphons(_ preceding: OccurrenceResult) -> Bool {
        let resolver = SectionResolver(corpus: corpus, context: context)
        let path = preceding.winningPath
        if resolver.sectionExists(path: path, section: "Ant Vespera 3") || resolver.sectionExists(path: path, section: "Ant Vespera") { return true }
        guard preceding.winningRank.numericPrecedence >= 5,
            let commune = Self.communeFallbackPath(preceding.winningRank.communeReference, resolver: resolver)
        else { return false }
        return resolver.sectionExists(path: commune, section: "Ant Vespera 3") || resolver.sectionExists(path: commune, section: "Ant Vespera")
    }

    /// The English column's fifth psalm at Vespers under 1954, when it differs from the
    /// Latin's. DO renders the whole Latin column before the English (`horas.pl:60-73`), and
    /// `psalmi.pl:577-580`'s `$c eq 4` reads a global that only the Latin column's
    /// Magnificat antiphon sets (`horas.pl:553`): 4 when that antiphon came from the
    /// Commune chain (`getproprium`, `specials.pl:484`). So in the English column alone the
    /// Commune's own `Psalm5 Vespera(3)=` can replace the fifth psalm, paired whole with
    /// the Latin. Confirmed by instrumenting DO: 21 May 2026, the Ascension's octave day
    /// (`Tempora/Pasc6-4`, `ex Tempora/Pasc5-4`), English Psalm 116 beside Latin 113.
    /// Only with proper antiphons: the psalter's weekday psalms leave `@antiphones` empty,
    /// so the check is never reached (15 January 2026).
    func englishColumnFifthPsalm(office: String, resolver: SectionResolver, macroContext: MacroContext, latin: String) -> String? {
        guard context.editio == .e1954, macroContext.hour == .vesperae else { return nil }
        let rule = resolver.sectionExists(path: office, section: "Rule") ? resolver.resolve(path: office, section: "Rule") : ""
        guard rule.range(of: "no Psalm5", options: .caseInsensitive) == nil else { return nil }
        // `ant123_special` (`horas.pl:478`): the O antiphons don't touch `$c`.
        if office.hasPrefix("Tempora"), macroContext.month == 12, (17...23).contains(macroContext.day) { return nil }
        let communeReference = macroContext.winningRank.communeReference
        let weekName = macroContext.weekName
        let ind = macroContext.isFirstVespers ? 1 : 3
        func fromCommune(_ section: String) -> Bool? {
            if resolver.sectionExists(path: office, section: section) { return false }
            return Self.communeChainLocation(communeReference: communeReference, section: section, resolver: resolver, weekName: weekName) != nil
                ? true : nil
        }
        guard (fromCommune("Ant \(ind)") ?? fromCommune("Ant \(4 - ind)")) == true,
            let first = Self.paschalCommuneFallbackPath(communeReference, weekName: weekName, resolver: resolver),
            resolver.sectionExists(path: first, section: "Rule")
        else { return nil }
        let communeRule = resolver.resolve(path: first, section: "Rule")
        var keys: [(String, String)] = []
        if !macroContext.isFirstVespers { keys += [(rule, "Psalm5 Vespera3="), (communeRule, "Psalm5 Vespera3=")] }
        keys += [(rule, "Psalm5 Vespera="), (communeRule, "Psalm5 Vespera=")]
        guard let number = keys.lazy.compactMap({ Self.value(forRuleKey: $0.1, in: $0.0) }).first, number != latin else { return nil }
        return number
    }

    /// The `[Rule]` field's `"Psalm5 Vespera3=NNN"` (today's own second Vespers,
    /// preferred) or `"Psalm5 Vespera=NNN"` (fallback, presumably first Vespers) entry —
    /// see `assemblePsalmodia`'s doc comment for the confirmed real example.
    ///
    /// **Only the office's own `[Rule]` is ever consulted — never the Commune's.**
    /// `psalmi.pl:577-580`'s own real condition does have a second, Commune-Rule-gated
    /// alternative (`($commune{Rule} =~ /Psalm5.../ && $c eq 4)`), but `$c` there is a
    /// bare, undeclared Perl global (`specials/psalmi.pl` has `# use strict;`
    /// commented out) — not the antiphon-lookup's own same-named `my $c` a few dozen
    /// lines above, despite the identical name and nearby textual location. Confirmed
    /// empirically by instrumenting the real Perl (`specials/psalmi.pl`, temporarily, in
    /// the pinned Docker container) to print `$c`'s actual value at this exact check,
    /// for two dates whose antiphons *do* come from a Commune with a real `Psalm5
    /// Vespera(3)=` tag of its own (16 August 2025, S. Ioachim from `Commune/C5`'s own
    /// `"Psalm5 Vespera=116"`; 13 January 2025, `Sancti/01-13` from Epiphany's own
    /// `"Psalm5 Vespera3=113"` via its Commune chain): `$c` is empty/undef at the
    /// check in *both* cases, so the Commune-gated alternative never actually fires in
    /// real DO — only the office's own direct `[Rule]` tag (untouched by this bug) ever
    /// does. An earlier version of this port added a Commune-Rule fallback specifically
    /// to match the 13 January case, keyed on "did the antiphons come from a different
    /// path than the office" as an approximation of `$c eq 4` — which happened to give
    /// the right answer there (113 is *also* the ordinary festal default the caller
    /// falls back to with no override at all), but wrongly fired for 16 August 2025
    /// (rendering Commune/C5's own 116 instead of the real 113), since real DO's own
    /// `$c` check never actually passes. Removed rather than reconciled: there's no
    /// principled, safely-portable version of "was `$c` left at 4 by some earlier,
    /// unrelated `getproprium` call" to reconstruct.
    func festalFifthPsalmNumber(office: String, resolver: SectionResolver, isFirstVespers: Bool, noFallback: Bool = false) -> String? {
        guard resolver.sectionExists(path: office, section: "Rule") else { return nil }
        let ruleText = resolver.resolve(path: office, section: "Rule")
        let preferredKey = isFirstVespers ? "Psalm5 Vespera=" : "Psalm5 Vespera3="
        let fallbackKey = isFirstVespers ? "Psalm5 Vespera3=" : "Psalm5 Vespera="
        if noFallback, isFirstVespers { return Self.value(forRuleKey: preferredKey, in: ruleText) }
        return Self.value(forRuleKey: preferredKey, in: ruleText) ?? Self.value(forRuleKey: fallbackKey, in: ruleText)
    }

    /// **Case-insensitive**, matching the real Perl's own extraction regex exactly
    /// (`psalmi.pl:577-580`'s `/Psalm5 (Vespera3?)=([0-9]+)/i`, every one of its four
    /// alternatives carrying the `/i` flag) — not a simplification. Confirmed real for
    /// Ascension (`Tempora/Pasc5-4.txt`'s own `[Rule]`, `"Psalm5 vespera=116"`,
    /// lowercase "vespera"): a case-sensitive `hasPrefix` match against the usual
    /// capitalised `"Psalm5 Vespera="` silently missed this one real file, falling back
    /// to the ordinary festal default (Psalm 113) instead of the real fifth psalm
    /// (116) — confirmed against the real fixture for 28 May 2025 (Ascension's own
    /// first Vespers), whose own fifth psalm is "116 — Hymnus laudis et gratiarum
    /// actionis", not "113 — In exitu Israël".
    static func value(forRuleKey key: String, in ruleText: String) -> String? {
        for line in ruleText.split(separator: "\n") where line.range(of: key, options: [.anchored, .caseInsensitive]) != nil {
            return String(line.dropFirst(key.count)).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    /// `number` can carry a Bea verse-range suffix (`Psalmi major.txt`'s own notation for
    /// a long psalm split across two of the hour's five Vespers slots, e.g. Friday's own
    /// `"138(1-13)"` / `"138(14-24)"`) -- `PsalmVerseRange.parse` splits that into the
    /// real file's bare number and the range to keep. Real, previously-undiscovered bug,
    /// found via a random-sample visual walkthrough: using `number` unstripped built a
    /// path like `Psalterium/Psalmorum/Psalm138(1-13)`, which doesn't exist --
    /// `resolvePsalmText` returned its usual `"...is missing!"` placeholder, but since
    /// that placeholder text doesn't start with a digit, `Psalm.parseVerses` silently
    /// filtered the whole line out as if it were a leading title comment, leaving the
    /// psalm with *zero* verses and no trace of the placeholder anywhere -- exactly the
    /// scenario this project's own full-range placeholder sweep can't catch, since it
    /// only scans text that actually ends up in a `Unit`.
    /// Returns the psalm's title (`psalmTitle(baseNumber:range:fileText:)`) with its units.
    func psalmUnits(
        number: String, resolver: SectionResolver, macroContext: MacroContext, englishResolver: SectionResolver?,
        englishNumber: String? = nil
    ) -> (title: String, units: [Unit]) {
        let parsed = PsalmVerseRange.parse(number)
        let baseNumber = parsed?.base ?? number
        let range = parsed?.range
        let path = "Psalterium/Psalmorum/Psalm\(baseNumber)"
        let text = resolver.resolvePsalmText(path: path, section: RawSectionParser.wholeFileSectionName)
        // `webdia.pl:684`, `suppress_alleluia`: from Septuagesima every "alleluia" goes,
        // the Pius XII psalter's own too (103:35 "…Dómino! Allelúja." shows "…Dómino!.").
        let suppress = Self.isAlleluiaSuppressed(
            weekName: macroContext.weekName, isFirstVespers: macroContext.isFirstVespers && macroContext.hour == .vesperae
        )
        func suppressed(_ verses: [PsalmVerse]) -> [PsalmVerse] {
            guard suppress else { return verses }
            func strip(_ text: String) -> String {
                text.replacingOccurrences(of: #"[,.]?\s*all[ae]l[uú][ij]a"#, with: "", options: [.regularExpression, .caseInsensitive])
            }
            return verses.map { PsalmVerse(reference: $0.reference, firstHalf: strip($0.firstHalf), secondHalf: strip($0.secondHalf)) }
        }
        let latinVerses = suppressed(Self.versesInRange(range, of: text))
        let englishPath = englishNumber.map { "Psalterium/Psalmorum/Psalm\(PsalmVerseRange.parse($0)?.base ?? $0)" } ?? path
        let englishRange = englishNumber.map { PsalmVerseRange.parse($0)?.range } ?? range
        let englishVerses: [PsalmVerse]? = englishResolver.flatMap { eng in
            guard eng.sectionExists(path: englishPath, section: RawSectionParser.wholeFileSectionName) else { return nil }
            return suppressed(Self.versesInRange(englishRange, of: eng.resolvePsalmText(path: englishPath, section: RawSectionParser.wholeFileSectionName)))
        }
        var units = Self.pairedVerses(latin: latinVerses, english: englishVerses)
        units.append(contentsOf: gloriaUnits(resolver: resolver, macroContext: macroContext, englishResolver: englishResolver))
        return (Self.psalmTitle(baseNumber: baseNumber, range: range, fileText: text), units)
    }

    /// The psalm's title line as DO builds it (`horasscripts.pl:561-562`, `:581-596`):
    /// - `"Psalmus <n>"`, plus the verse range for a divided psalm, as `(<v1><c1>-<v2><c2>)`:
    ///   `Psalmi major.txt`'s `144(8-'13a')` reaches `psalm()` as the arguments `8` and
    ///   `'13a'` (`psalmi.pl:692-697`; the quotes are only Perl's), so the title reads
    ///   `"Psalmus 144(8-13a)"`, never with the quotes;
    /// - then, for the Pius XII psalter, `" — <subtitle>"` from the file's own leading
    ///   `(subtitle)` line, unless the psalm part starts after the file's first verse
    ///   (`:584`: Friday's `138(14-24)` has none, `138(1-13)` has it). DO applies this only
    ///   when the language is `Latin-Bea`; it can be read off the file here because no
    ///   plain-Latin psalm file (1-150) starts with a `(…)` line; only canticles (above
    ///   150) do, which DO titles by a separate branch (`:565-580`) outside the Psalmodia.
    ///   The subtitle's `/:…:/` small-print marks (`"…actiones /:pars prima:/"`) are
    ///   dropped, keeping their words, as DO's page shows them.
    static func psalmTitle(baseNumber: String, range: PsalmVerseRange?, fileText: String) -> String {
        // A canticle (151-299) is titled from its file's "(title * source)" line
        // (`horasscripts.pl:565-580`), returned as "title * source" for
        // `numberedPsalmTitle`; a verse range replaces the source's verses.
        if let number = Int(baseNumber), number > 150, number < 300,
            let firstLine = fileText.split(separator: "\n").first.map({ $0.trimmingCharacters(in: .whitespaces) }),
            let match = firstLine.firstMatch(of: /^\(?(.*?) \* (.*?)\)?\s*$/)
        {
            var source = String(match.2)
            if let range, let colon = source.firstIndex(of: ":") {
                source = String(source[...colon]) + "\(range.startVerse)-\(range.endVerse)"
            }
            return "\(match.1) * \(source)"
        }
        var title = "Psalmus \(baseNumber)"
        if let range {
            title += "(\(range.startVerse)\(range.startLetter.map(String.init) ?? "")-\(range.endVerse)\(range.endLetter.map(String.init) ?? ""))"
        }
        var lines = fileText.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        // Psalm 9 is two Hebrew psalms (`:586-590`): from verse 22 its second title (B)
        // applies, 21 lines in, and after verse 22 none (Matins, Pius XII).
        if baseNumber == "9", let range, range.startVerse > 21, lines.count > 21 {
            guard range.startVerse == 22 else { return title }
            lines = Array(lines[21...])
            guard let first = lines.first, first.hasPrefix("("), first.hasSuffix(")") else { return title }
            let subtitle = first.dropFirst().dropLast()
            return "\(title) — \(subtitle.split(whereSeparator: { $0.isWhitespace }).joined(separator: " "))"
        }
        guard let first = lines.first, first.hasPrefix("("), first.hasSuffix(")") else { return title }
        if let range, let firstVerse = lines.dropFirst().lazy.compactMap({ Self.leadingVerseNumber(of: $0) }).first,
            range.startVerse > firstVerse
        {
            return title
        }
        let subtitle = first.dropFirst().dropLast()
            .replacingOccurrences(of: "/:", with: "").replacingOccurrences(of: ":/", with: "")
        return "\(title) — \(subtitle.split(whereSeparator: { $0.isWhitespace }).joined(separator: " "))"
    }

    /// The verse number of a `"<psalm>:<verse>[letter] text"` line.
    static func leadingVerseNumber(of line: String) -> Int? {
        guard let reference = line.split(separator: " ", maxSplits: 1).first else { return nil }
        return PsalmVerseRange.verseNumberAndLetter(fromReference: String(reference))?.verse
    }

    /// The verses of a psalm file within `range` (all of them if `nil`), with display
    /// references. The range is applied to the *lettered* references, as DO's own filter
    /// does (`horasscripts.pl:598-614`, before `handleverses` drops the letter at
    /// `:400-403`): Saturday's `144(8-'13a')` ends with 144:13a and `144('13b'-21)`
    /// starts with 144:13b. Filtering after the letters were gone dropped both halves of
    /// 144:13 on every Saturday that uses the ferial psalms (B1-M3).
    static func versesInRange(_ range: PsalmVerseRange?, of text: String) -> [PsalmVerse] {
        let verses = Psalm.parseVerses(text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init), keepingSubVerseLetters: true)
        let kept = range.map { range in
            verses.filter { verse in
                guard let (number, letter) = PsalmVerseRange.verseNumberAndLetter(fromReference: verse.reference) else { return true }
                return range.contains(verse: number, letter: letter)
            }
        } ?? verses
        return kept.map(Psalm.displayReference)
    }

    /// Pairs Latin and English verses for the same psalm/canticle, but only when their
    /// reference sequences match **exactly** (same count, same reference string at
    /// each position) — confirmed necessary, not just cautious: DO's Pius XII (Bea)
    /// Latin psalter and the plain Vulgate/Douay-Rheims numbering English uses
    /// genuinely divide some psalms differently. Real example: Bea's own
    /// `Latin-Bea/Psalterium/Psalmorum/Psalm114.txt`/`Psalm115.txt` split the
    /// underlying material at a different point than English's own same-named files —
    /// English embeds an inline `"(4a) ..."`-style annotation marking a sub-clause of
    /// one line as truly belonging to a *different* verse, and elsewhere splits mid-line
    /// at DO's own flex-mark convention (`†`/`‡`) rather than at `"*"`. DO's own real
    /// rendering strips these annotations and the `a`/`b` letter suffix for display
    /// (confirmed against the real fixture for 19 January 2026 — no `"(15)"` survives,
    /// and a `"115:16a"`/`"115:16b"` pair both render as plain `"115:16"`) but doesn't
    /// attempt to *realign* the two languages' verse divisions at all; reconstructing a
    /// true per-half-verse alignment across that divergence would need to parse those
    /// inline annotations and `†`/`‡` as structural split points too, which
    /// `Psalm.swift`'s own doc comment already deliberately scopes `†`/`‡` out of for
    /// the Latin-only case — a real, not-yet-attempted follow-up, not this pass's job.
    /// Falling back to Latin-only when the sequences don't match exactly is
    /// deliberately conservative: no English for a handful of psalms beats a
    /// confidently-wrong pairing.
    static func pairedVerses(latin: [PsalmVerse], english: [PsalmVerse]?) -> [Unit] {
        guard let english, english.count == latin.count, zip(latin, english).allSatisfy({ $0.reference == $1.reference })
        else {
            let latinOnly = latin.map { Unit.verse(reference: $0.reference, firstHalf: $0.firstHalf, secondHalf: $0.secondHalf) }
            // The Pius XII psalter: the English is paired with the whole psalm instead.
            guard let english, !english.isEmpty else { return latinOnly }
            return latinOnly + [.englishPsalm(english)]
        }
        return zip(latin, english).map {
            .verse(
                reference: $0.reference, firstHalf: $0.firstHalf, secondHalf: $0.secondHalf,
                firstHalfEnglish: $1.firstHalf, secondHalfEnglish: $1.secondHalf
            )
        }
    }

    /// `&Gloria`'s two lines, each itself `*`-split like a psalm verse. Always paired
    /// positionally (no verse-reference divergence risk: the doxology is fixed, 2
    /// lines, identical structure regardless of language).
    ///
    /// **Maundy Thursday through Holy Saturday's own second Vespers replace this
    /// entirely** with a single small-font rubric note (`horas.pl:303-311`: the `&Gloria`
    /// macro call itself is intercepted *before* resolving, returning `translate('Gloria
    /// omittitur', $lang)` instead of the real doxology text) — not merely omitted
    /// silently (`Gloria`'s own `ScriptFunc`, `horasscripts.pl:89-95`, returns `""` for
    /// the *macro's own* value, but the visible page substitutes the rubric note at the
    /// call site, not blank space). Confirmed real for 19 April 2025 (Holy Saturday):
    /// every one of the real fixture's five psalms and the Magnificat itself end "Gloria
    /// omittitur" with no doxology text at all.
    func gloriaUnits(resolver: SectionResolver, macroContext: MacroContext, englishResolver: SectionResolver?) -> [Unit] {
        // `horas.pl:297-301`: *Requiem gloria* (the Office of the Dead) comes first.
        if macroContext.winningRule.range(of: "Requiem gloria", options: .caseInsensitive) == nil, Self.isTriduumGloriaOmitted(
            weekName: macroContext.seasonWeekName.isEmpty ? macroContext.weekName : macroContext.seasonWeekName, dayOfWeek: macroContext.dayOfWeek, isFirstVespers: macroContext.isFirstVespers
        ) {
            // `Psalterium/Common/Translate.txt`'s own `[Gloria omittitur]` entry —
            // hardcoded here, matching this project's existing convention for DO's fixed
            // `translate()`-sourced UI labels (e.g. the "Psalmus" title prefix), rather
            // than adding a whole second lookup mechanism for one string.
            return [.rubric("Gloria omittitur", english: englishResolver != nil ? "omit Glory be" : nil)]
        }
        let text = ScriptMacros.resolve("Gloria", context: macroContext, resolver: resolver) ?? ""
        // Blank lines (the prayer's trailing newline) are not verses.
        let latinHalves = text.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { Psalm.splitHalves(DOMarkers.stripLineLabel(String($0))) }
        let englishHalves: [(first: String, second: String)]? = englishResolver.flatMap { eng -> [(first: String, second: String)]? in
            guard let englishText = ScriptMacros.resolve("Gloria", context: macroContext, resolver: eng) else { return nil }
            let lines = englishText.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                .map { Psalm.splitHalves(DOMarkers.stripLineLabel(String($0))) }
            return lines.count == latinHalves.count ? lines : nil
        }
        return latinHalves.enumerated().map { index, halves in
            let english = englishHalves?[index]
            return .verse(
                reference: "", firstHalf: halves.first, secondHalf: halves.second,
                firstHalfEnglish: english?.first, secondHalfEnglish: english?.second
            )
        }
    }

    // MARK: - Canticum: Magnificat

    /// The Magnificat antiphon's actual source, confirmed against the real oracle
    /// fixture for 16 September 2026: for this office (via `Commune/C3.txt`, second
    /// Vespers), it's `[Ant 3]` (a plain, unnumbered antiphon — "Gaudent in cælis..."),
    /// **not** `[Ant Vespera 3]` (whose candidates all carry a `;;psalmNumber`-style
    /// tag — the same file's `[Ant Vespera 3]`, "Isti sunt Sancti...;;109"), which this
    /// code tried first before that fixture caught it choosing the wrong one. `[Ant
    /// $ind]` is tried first here (`$ind` = 1 for first Vespers, 3 for second — see
    /// this function's own doc comment), mirroring `assemblePsalmodia`'s confirmed
    /// pattern that an unnumbered antiphon is the general-purpose one and a numbered
    /// one is reserved for specific higher ranks -- **not independently confirmed for
    /// this section** (only that `[Ant 3]` is right for *this* rank on second Vespers),
    /// so a higher-ranked feast that should actually get one of `[Ant Vespera $ind]`'s
    /// numbered candidates is a known open question, not a closed one.
    func assembleMagnificat(
        office: String, resolver: SectionResolver, macroContext: MacroContext, englishResolver: SectionResolver?,
        day: Int, month: Int, year: Int
    ) -> Section {
        // `"Ant 3"` is keyed by the same first/second-Vespers index as `assemblePsalmodia`'s
        // `Ant Vespera 3` and the Oratio case's `Oratio 3` (`orationes.pl:34`'s `$ind` --
        // 1 for first Vespers, 3 for second): `[Ant 1]`/`[Ant 3]` sit right after
        // `[Versum 1]`/`[Versum 3]` in a Commune file's own chronological layout (real
        // example: `Commune/C1.txt`/`C3.txt`), each hour's own Magnificat-slot antiphon,
        // not a fixed "3" regardless of which Vespers is being sung.
        let ind = macroContext.isFirstVespers ? 1 : 3
        let communeReference = macroContext.winningRank.communeReference
        var units: [Unit] = []
        // Found via a real device test: an ordinary "time after Pentecost" Sunday's own
        // temporal file (`Tempora/PentNN-0`) defines no `[Ant 1]` of its own, and has no
        // Commune fallback either (it's temporal), so first Vespers was silently
        // rendering with no antiphon at all. `officestring()`'s own "monthday" merge
        // (`monthdayLocation`) and, failing that, the `Psalterium/Special/Major
        // Special.txt` fallback (`majorSpecialAntLocation`) are DO's own two remaining
        // tiers, tried in the same order `getantvers`/`getproprium` try them -- confirmed
        // against two real fixtures: 19-20 September 2026 (the monthday merge supplies
        // `Tempora/093-0`'s own `[Ant 1]`, "Ne reminiscáris, Dómine..."), and 17-18
        // January 2026, where month < 7 so the monthday merge doesn't apply at all, and
        // the real antiphon ("Suscépit Deus Israël...") comes from Major Special's own
        // `[Feria7 Ant 3]` instead.
        let antSection = "Ant \(ind)"
        // The whole lookup chain, as a function of the language's resolver: DO runs it
        // per column (`canticum` is called with each `$lang`), so a section only the
        // English file has wins there. Real case: `Tempora/Pasc3-2Feria`'s Latin has only
        // `[Ant 1]` (its index-3 lookup falls to the mirrored `Ant 1`), its English has
        // its own `[Ant 3]`, "Sorrow hath filled your heart…" (20 April 2027).
        func antiphonLocation(_ resolver: SectionResolver) -> (path: String, section: String)? {
            let oAntiphonLoc = Self.oAntiphonLocation(office: office, day: day, month: month, resolver: resolver)
            let monthdayLoc = monthdayLocation(
                office: office, section: antSection, day: day, month: month, year: year, tomorrow: macroContext.isFirstVespers, resolver: resolver
            )
            let plainLocation = resolvedLocation(
                office: office, communeReference: communeReference, section: antSection, resolver: resolver, weekName: macroContext.weekName
            )
            // `getantvers`'s own next fallback (`specials.pl:575-596`): when `$ind > 1`
            // (second Vespers only — the real guard is never reached for first Vespers'
            // own `ind == 1`) and neither the office's own `[Ant $ind]` nor its Commune's
            // was found, try the *swapped* index, `[Ant (4-$ind)]`, office then Commune
            // again, before ever falling to the Major Special seasonal default. This
            // project's engine had no such attempt at all — it went straight from `[Ant
            // $ind]` to `[Ant Vespera $ind]` to the Major Special fallback. Confirmed real
            // for 3 November 2025 (transferred All Souls, `ind == 3`): neither
            // `Sancti/11-02` nor its own Commune (`C9`, via `ex C9`) defines `[Ant 3]`, but
            // `Commune/C9` *does* define `[Ant 1]` ("Omne quod dat mihi Pater..."), which
            // the real fixture's own Magnificat antiphon matches exactly — this project's
            // engine instead fell through everything to a wrong Major-Special default.
            let swappedIndexLoc: (path: String, section: String)? =
                ind > 1
                ? resolvedLocation(office: office, communeReference: communeReference, section: "Ant \(4 - ind)", resolver: resolver, weekName: macroContext.weekName)
                : nil
            let numberedLocation = resolvedLocation(
                office: office, communeReference: communeReference, section: "Ant Vespera \(ind)", resolver: resolver, weekName: macroContext.weekName
            )
            // `getseant` (`specials.pl:594-601, 622-634`): before the psalter, a Septuagesima or
            // Sexagesima feria takes the Magnificat antiphon the transfer table's `seant` entry
            // names, a Gospel antiphon displaced from its own day (*Semen est*, Thursday 28
            // February 2030).
            let seantLoc: (path: String, section: String)? = {
                guard context.editio == .e1954, macroContext.year > 0,
                    office.range(of: "Tempora/Quadp[12]", options: .regularExpression) != nil,
                    let file = calendar.scriptureAntiphonTransfer(day: macroContext.day, month: macroContext.month, year: macroContext.year)
                else { return nil }
                return resolver.sectionExists(path: "Tempora/\(file)", section: "Ant 3") ? ("Tempora/\(file)", "Ant 3") : nil
            }()
            let majorSpecialLoc = majorSpecialAntLocation(ind: ind, dayOfWeek: macroContext.dayOfWeek, resolver: resolver)
            return oAntiphonLoc ?? monthdayLoc ?? plainLocation ?? swappedIndexLoc ?? numberedLocation ?? seantLoc ?? majorSpecialLoc
        }
        if let location = antiphonLocation(resolver) {
            let englishLocation = englishResolver.flatMap(antiphonLocation) ?? location
            let text = resolver.resolve(path: location.path, section: location.section)
            let antiphon = text.split(separator: "\n", omittingEmptySubsequences: false).first
                .map { String($0).components(separatedBy: ";;").first ?? String($0) }
                .map { Self.applyingSeasonalAlleluia(to: $0, weekName: macroContext.weekName, isFirstVespers: macroContext.isFirstVespers, season: macroContext.seasonWeekName) }
                .map { substituteName(in: $0, office: office, resolver: resolver, isAntiphon: true) }
            if let antiphon, !antiphon.isEmpty {
                let english: String? = englishResolver.flatMap { eng in
                    guard eng.sectionExists(path: englishLocation.path, section: englishLocation.section) else { return nil }
                    let englishText = eng.resolve(path: englishLocation.path, section: englishLocation.section)
                    return englishText.split(separator: "\n", omittingEmptySubsequences: false).first
                        .map { String($0).components(separatedBy: ";;").first ?? String($0) }
                        .map { Self.applyingSeasonalAlleluia(to: $0, weekName: macroContext.weekName, isFirstVespers: macroContext.isFirstVespers, english: true, season: macroContext.seasonWeekName) }
                        .map { substituteName(in: $0, office: office, resolver: eng, isAntiphon: true) }
                }
                // Under 1954 doubled only for a double or an O antiphon (`horas.pl:478-485`).
                let doubled = antiphonsDoubled(hour: .vesperae, rank: macroContext.winningRank, path: office, canticle: true)
                    || Self.oAntiphonLocation(office: office, day: day, month: month, resolver: resolver) != nil
                units.append(.antiphon(doubled ? antiphon : Self.antiphonIncipit(antiphon), english: doubled ? english : english.map(Self.antiphonIncipit)))
                units.append(contentsOf: magnificatVerses(resolver: resolver, englishResolver: englishResolver))
                units.append(contentsOf: gloriaUnits(resolver: resolver, macroContext: macroContext, englishResolver: englishResolver))
                units.append(.antiphon(Self.closingAntiphon(antiphon), english: english.map(Self.closingAntiphon)))
                return Section(kind: .canticum, units: units)
            }
        }
        units.append(contentsOf: magnificatVerses(resolver: resolver, englishResolver: englishResolver))
        units.append(contentsOf: gloriaUnits(resolver: resolver, macroContext: macroContext, englishResolver: englishResolver))
        return Section(kind: .canticum, units: units)
    }

    /// `officestring()`'s own "monthday" merge (`SetupString.pl:723-780`, ported to
    /// `Computus.monthday`), scoped to the one field this project's Vespers-only alpha
    /// needs from it: the first-Vespers Magnificat antiphon on an ordinary "time after
    /// Pentecost"/"after Epiphany" Sunday whose own temporal file doesn't define
    /// `[Ant 1]`. The real merge overwrites *any* key the monthday file defines onto
    /// the winner's own hash unconditionally (`SetupString.pl:772-778`), so this is
    /// checked *before* the office's own direct lookup, not as a fallback after it —
    /// though in practice a Pent/Epi file and its monthday counterpart never define the
    /// same `Ant` index, so the distinction is untested, not just unlikely.
    func monthdayLocation(
        office: String, section: String, day: Int, month: Int, year: Int, tomorrow: Bool, resolver: SectionResolver
    ) -> (path: String, section: String)? {
        guard Self.participatesInMonthdayMerge(office: office) else { return nil }
        guard let key = Computus.monthday(
            day: day, month: month, year: year, tomorrow: tomorrow, modernStyle: resolver.context.editio == .e1962
        ) else { return nil }
        let path = resolver.context.rite.adjusted("Tempora/\(key)", latin: resolver.corpus)
        return resolver.sectionExists(path: path, section: section) ? (path, section) : nil
    }

    /// The seven "O Antiphons" (17-23 December, `Psalterium/Special/Major Special.txt`'s
    /// own `[Adv Ant 17]`...`[Adv Ant 23]`) — ports `ant123_special` (`horas.pl:471-500`),
    /// called *unconditionally first*, ahead of every other antiphon lookup this
    /// function tries (`canticum()`'s own `($ant, $df) = ant123_special($lang); unless
    /// ($ant) { ($ant, $c) = getantvers(...) }`) — not a fallback tier at the bottom of
    /// the chain like `monthdayLocation`/`majorSpecialAntLocation`, but an override that
    /// wins outright whenever it applies, before the office's own `[Ant $ind]` is ever
    /// consulted. Scoped to the real condition exactly: `$month == 12 && $day > 16 &&
    /// $day < 24 && $winner =~ /tempora/i` — a *sanctoral* office winning Vespers within
    /// this window (rare, but not impossible: a votive/commemorated saint could still
    /// outrank an Ember day) keeps its own proper antiphon instead. Confirmed real for
    /// 17 December 2025 (Ember Wednesday in Advent, `Tempora/`-won): the real fixture's
    /// own Magnificat antiphon is exactly "O Sapiéntia, * quæ ex ore Altíssimi
    /// prodiísti...", not the office's own `[Ant 3]` (this project's engine fell
    /// through to whatever fallback tier found something first, before this override
    /// existed).
    ///
    /// **`$day`/`$month` are always the actually-requested date, never advanced for
    /// first Vespers.** `ant123_special` (`horas.pl:476`) reads the same package-global
    /// `$day`/`$month` the whole request was invoked with — Divinum Officium never
    /// reassigns those globals to "tomorrow" when first Vespers of the next day wins
    /// occurrence (only `$vespera` flips to `1`; a handful of *other*, unrelated
    /// functions like `officestring` take an explicit `tomorrow` boolean parameter for
    /// their own separate needs, confirmed via `horascommon.pl:1564`, but
    /// `ant123_special` takes no such parameter and never advances the date). This
    /// matters because the O Antiphon custom is tied to the calendar date of the
    /// *evening being prayed*, not the following day's own nominal date — First Vespers
    /// of December 24 is itself prayed on the evening of the 23rd, so it's the 23rd's
    /// own "O Emmanuel" that applies, not a 24th that would fall outside the 17-23
    /// window entirely. An earlier version of this function advanced the effective date
    /// by one when `isFirstVespers`, on the unconfirmed guess that DO's `$day` meant the
    /// winning office's own nominal date; this was never exercised by any prior real
    /// fixture (the only realistic year `isFirstVespers` and the 17-23 December window
    /// coincide is the rare year Advent IV falls on the 24th itself, since in an
    /// ordinary year `$winner` for that evening is the Christmas Vigil, `Sancti/12-24s`,
    /// failing the `$winner =~ /tempora/i` guard outright). Confirmed wrong, and fixed,
    /// against the real fixture for 23-24 December 2028 (Advent IV on the 24th): the
    /// real Magnificat antiphon for the 23rd's first Vespers of Advent IV is "O
    /// Emmánuel, * Rex et légifer noster...", i.e. `[Adv Ant 23]`, keyed off the 23rd
    /// itself — this project's engine had been advancing to the 24th, missing the
    /// window (`24 < 24` is false) and falling through several tiers to a wrong
    /// Major-Special Saturday fallback instead.
    static func oAntiphonLocation(
        office: String, day: Int, month: Int, resolver: SectionResolver
    ) -> (path: String, section: String)? {
        guard office.hasPrefix("Tempora") else { return nil }
        guard month == 12, day > 16, day < 24 else { return nil }
        let path = "Psalterium/Special/Major Special"
        let section = "Adv Ant \(day)"
        return resolver.sectionExists(path: path, section: section) ? (path, section) : nil
    }

    /// `officestring()`'s own gate for whether the monthday merge applies at all
    /// (`SetupString.pl:735-736`): ordinary "time after Pentecost"/"after Epiphany"
    /// temporal files, excluding `Pent01`-`Pent05` (the weeks nearest Trinity Sunday,
    /// which keep their own proper texts throughout and never reach into the
    /// month/week Scripture cycle).
    static func participatesInMonthdayMerge(office: String) -> Bool {
        guard office.range(of: #"^Tempora[^/]*/(Pent|Epi)"#, options: .regularExpression) != nil else { return false }
        return office.range(of: #"^Tempora[^/]*/Pent0[1-5]"#, options: .regularExpression) == nil
    }

    /// `getfrompsalterium`'s own fallback order for a Magnificat antiphon miss
    /// (`ind`, then 1, then 3, then 2 -- `specials.pl:648-651`, the same order
    /// `majorSpecialLocation` already uses for `Versum`), confirmed real for 17-18
    /// January 2026 (`Tempora/Epi2-0`, month < 7 so the monthday merge above doesn't
    /// apply): the real antiphon is Major Special's own `[Feria Ant 3]` (`(feria 7)`
    /// cross-referencing `[Feria7 Ant 3]`, "Suscépit Deus Israël..."), not `[Feria
    /// Ant 1]`, which doesn't exist.
    ///
    /// **One real placeholder skipped**: Major Special's own `[Dominica Ant 2]`/`[Ant
    /// 3]` (reached only when *today itself*, not tomorrow, is a Sunday) resolve to
    /// `/:ut in Proprio de Tempore:/` -- DO's own small-font inline-comment convention
    /// (`horas.pl:190`), not real antiphon text; rendered as-is it would show that
    /// literal Latin phrase as if it were the antiphon, so a match starting with `/:`
    /// is treated as absent rather than DO's own real (but out of this project's
    /// rendering scope) small-font substitution.
    func majorSpecialAntLocation(ind: Int, dayOfWeek: Int, resolver: SectionResolver) -> (path: String, section: String)? {
        let path = "Psalterium/Special/Major Special"
        let dominicaOrFeria = dayOfWeek == 0 ? "Dominica" : "Feria"
        for candidate in [String(ind), "1", "3", "2"] {
            let name = "\(dominicaOrFeria) Ant \(candidate)"
            guard resolver.sectionExists(path: path, section: name) else { continue }
            guard !resolver.resolve(path: path, section: name).hasPrefix("/:") else { continue }
            return (path, name)
        }
        return nil
    }

    /// The Magnificat canticle text lives alongside the psalms proper, in
    /// `Psalterium/Psalmorum/`, under the pseudo-psalm number `232`.
    func magnificatVerses(resolver: SectionResolver, englishResolver: SectionResolver?) -> [Unit] {
        let path = "Psalterium/Psalmorum/Psalm232"
        let text = resolver.resolvePsalmText(path: path, section: RawSectionParser.wholeFileSectionName)
        let latinVerses = Psalm.parseVerses(text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init))
        let englishVerses: [PsalmVerse]? = englishResolver.flatMap { eng in
            guard eng.sectionExists(path: path, section: RawSectionParser.wholeFileSectionName) else { return nil }
            let englishText = eng.resolvePsalmText(path: path, section: RawSectionParser.wholeFileSectionName)
            return Psalm.parseVerses(englishText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init))
        }
        return Self.pairedVerses(latin: latinVerses, english: englishVerses)
    }

    // MARK: - Capitulum / Hymnus / Versus

    /// Best-effort direct lookups (`[Capitulum Vespera]`, `[Hymnus Vespera]`, each
    /// independently, with the same Commune fallback as everything else) — unlike
    /// Psalmi/Magnificat, this wasn't traced closely enough to be confident the exact
    /// section names are right in every case (see the type doc's scope limits). A
    /// section that resolves nowhere (office or Commune) is simply omitted rather than
    /// emitted empty.
    ///
    /// `[Versum $ind]` **is** keyed by the same first/second-Vespers index as
    /// `Oratio`/`Ant Vespera`/`Ant $ind` (not a fixed "1" — an earlier pass here hadn't
    /// caught this one yet). Confirmed real for 16 September 2026: the actual versicle
    /// is "Exsultábunt Sancti in glória. / Lætabúntur in cubílibus suis.", which is
    /// `Commune/C3.txt`'s `[Versum 2]` (reached via `[Versum 3]`'s own `@:Versum 2`
    /// cross-reference for second Vespers) — not `[Versum 1]`'s "Lætámini in Dómino...",
    /// which this code used to return unconditionally.
    ///
    /// Hymn stanzas are paired as one whole English block, not stanza-by-stanza
    /// (`CLAUDE.md`'s finer "hymns by stanza" alignment isn't attempted here yet).
    func assembleCapitulumHymnusVersus(
        office: String, resolver: SectionResolver, macroContext: MacroContext, englishResolver: SectionResolver?, dayOfWeek: Int
    ) -> [Section] {
        let communeReference = macroContext.winningRank.communeReference
        // `ownSection`/`majorSpecialSection` differ only for the checkmtv-revised
        // Confessor hymn (`"Hymnus1 Vespera"` vs plain `"Hymnus Vespera"`) — DO's own
        // `hymnusmajor` discards its checkmtv-computed name entirely once it falls
        // through to the Major Special tier (`specials/hymni.pl:106-107`'s own
        // `$name = gettempora('Hymnus major') . " $hora"` reassignment), so that
        // fallback always uses the plain, unrevised key regardless of checkmtv.
        func lookup(_ ownSection: String, majorSpecialSection: String? = nil) -> (latin: String, english: String?)? {
            guard let location = resolvedLocation(
                office: office, communeReference: communeReference, section: ownSection, resolver: resolver, weekName: macroContext.weekName
            )
                ?? majorSpecialLocation(
                    section: majorSpecialSection ?? ownSection, weekName: macroContext.weekName, dayOfWeek: dayOfWeek,
                    officeTitle: macroContext.winningRank.title, resolver: resolver
                )
            else { return nil }
            let latin = resolver.resolve(path: location.path, section: location.section)
            let english = englishResolver.flatMap { eng in
                eng.sectionExists(path: location.path, section: location.section) ? eng.resolve(path: location.path, section: location.section) : nil
            }
            return (latin, english)
        }

        // `getantvers`'s own mirrored-index retry (`specials.pl:584-589`): a missing
        // `Versum $ind` on the office's own file/Commune retries the *other* Vespers'
        // index (`4-ind`) on that same office/Commune tier — before ever falling to
        // Major Special. Real example: Epiphany's own `Sancti/01-06.txt` defines only
        // `[Versum 1]` (no `3`); its own second Vespers (6 January itself) still uses
        // that same `[Versum 1]` content ("Reges Tharsis..."), not the generic ferial
        // Major Special fallback this project's engine fell straight to before this fix.
        func ownOrCommune(_ section: String) -> (latin: String, english: String?)? {
            guard let location = resolvedLocation(
                office: office, communeReference: communeReference, section: section, resolver: resolver, weekName: macroContext.weekName
            )
            else { return nil }
            let latin = resolver.resolve(path: location.path, section: location.section)
            let english = englishResolver.flatMap { eng in
                eng.sectionExists(path: location.path, section: location.section) ? eng.resolve(path: location.path, section: location.section) : nil
            }
            return (latin, english)
        }

        var sections: [Section] = []
        // `capitulis.pl`'s `capitulum_major`: the office's own shared Lauds/Vespers key
        // is `"Capitulum Laudes"` (confirmed real: 109 real `Sancti`/`Commune`/`Tempora`
        // files define it, against only 7 using `"Capitulum Vespera"`) — but the real
        // Perl's own selection is a hardcoded, narrow two-way special case, not a
        // general "prefer the indexed key" rule: `$name = 'Capitulum Vespera 1' if
        // $winner =~ /12-25/ && $vespera == 1;` and separately `$name = 'Capitulum
        // Vespera' if $winner =~ /C12/ && $hora eq 'Vespera';` (the not-yet-implemented
        // Little Office, ported in Beta 4). Confirmed real for
        // 24 December 2025 (first Vespers of Christmas): `Sancti/12-25.txt`'s own
        // `[Capitulum Vespera 1]` is "Titus 3:4-5" ("Appáruit benígnitas..."), the real
        // fixture's own text — trying `"Capitulum Laudes"` first (this project's own
        // earlier, un-special-cased version) found `[Capitulum Laudes]` instead
        // ("Heb 1:1-2", the *second* Vespers/Lauds text) since that key exists in the
        // same file and was tried unconditionally first.
        let capitulumSection = office.hasSuffix("12-25") && macroContext.isFirstVespers ? "Capitulum Vespera 1"
            : office.contains("C12") && macroContext.hour == .vesperae ? "Capitulum Vespera" : "Capitulum Laudes"
        if let capitulum = lookup(capitulumSection) ?? lookup("Capitulum Vespera") {
            var units = Self.capitulumUnits(latin: capitulum.latin, english: capitulum.english)
            if context.rite == .dominicanus, macroContext.isFirstVespers, macroContext.hour == .vesperae {
                units += dominicanVespersResponsory(office: office, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver, dayOfWeek: dayOfWeek)
            }
            sections.append(Section(kind: .capitulum, units: units))
        }
        // `hymnusmajor`'s own `checkmtv()` (`specials/hymni.pl:67-72`, `specials.pl:532-
        // 539`): "after 'Cum Nostra Hac Aetate'" -- Pope John XXIII's 1960 motu proprio
        // reforming the rubrics -- "the verse has always changed" for the Confessor
        // commons specifically (`$winner{Rule} =~ /C[45]/`): 1960 (among other
        // versions) swaps in the revised classical-meter hymn text, stored under a
        // `"Hymnus1 …"` key alongside the traditional `"Hymnus …"` one (real example:
        // `Commune/C4.txt`'s own `[Hymnus1 Vespera]`, a `@:Hymnus Vespera:s/…/…/`
        // substitution turning "Iste Conféssor…beátas Scándere sedes" into "…suprémos
        // Laudis honóres" — confirmed against the real fixture for 14 January 2025,
        // S. Hilary, whose own `[Rule]` references `C4`). Scoped exactly to this real,
        // narrow condition rather than guessing it might apply more broadly.
        // `checkmtv` tests the version name (`1955|196[03]`), so the Dominican office ("1962")
        // keeps the older text unless its rule says `;mtv` (21 April 2026, *Hódie lætus*).
        let mtv = (context.rite != .dominicanus && context.editio == .e1962) || macroContext.winningRule.range(of: ";mtv", options: .caseInsensitive) != nil
        let rawHymnusIsRevised = mtv && macroContext.winningRule.range(of: "C[45]", options: .regularExpression) != nil
        // `hymnusmajor`'s own reset-to-plain guard (`specials/hymni.pl:74-81`), confirmed
        // real and ported this session: `checkmtv` matches on the *Rule* field, which can
        // say `"vide C5"` (inheriting C5's own `[Rule]` behaviour) even when the office's
        // real Commune reference is a lettered variant like `"vide C5c"` whose own chain
        // eventually reaches C4 -- so `hymnusIsRevised` can fire correctly per the real
        // Perl's own identical regex, yet still be the *wrong* name to search with when
        // the office itself already has a perfectly good unrevised hymn of its own. Real
        // DO guards against exactly this: if the office's own file has neither the
        // revised name nor its indexed variant, but does have the plain (unrevised) name
        // or its indexed variant, the revision is dropped before any lookup happens.
        // Confirmed real for 12 February 2025 (Ss. Septem Fundatorum, whose own `[Rule]`
        // is `"vide C5"` — matching `C[45]` and triggering the revision — but whose own
        // file defines a proper `[Hymnus Vespera 3]`, "Matris sub almæ numine..."; without
        // this guard, the revised-name search skips past it, falls through the Commune
        // chain past C5c and C5 (neither of which defines a Vespers hymn of its own) to
        // C4's own revised `[Hymnus1 Vespera]`, "Iste Conféssor Dómini sacrátus...").
        let hymnusIsRevised: Bool
        if rawHymnusIsRevised {
            let officeHasRevisedPlain = resolver.sectionExists(path: office, section: "Hymnus1 Vespera")
            let officeHasRevisedIndexed = !macroContext.isFirstVespers && resolver.sectionExists(path: office, section: "Hymnus1 Vespera 3")
            let officeHasPlainIndexed = !macroContext.isFirstVespers && resolver.sectionExists(path: office, section: "Hymnus Vespera 3")
            let officeHasPlain = resolver.sectionExists(path: office, section: "Hymnus Vespera")
            let resetsToPlain = !officeHasRevisedPlain && !officeHasRevisedIndexed && (officeHasPlainIndexed || officeHasPlain)
            hymnusIsRevised = !resetsToPlain
        } else {
            hymnusIsRevised = false
        }
        let hymnusBaseSection = hymnusIsRevised ? "Hymnus1 Vespera" : "Hymnus Vespera"
        // `hymnusmajor`'s own second-Vespers-only extra attempt (`specials/hymni.pl:95-
        // 97`): before falling to the plain `"Hymnus Vespera"` key, second Vespers
        // specifically tries a `" 3"`-suffixed variant first — office's own file, then
        // Commune, exactly like the plain key's own fallback chain (reusing `lookup`'s
        // shared machinery, just without its Major Special tier for this first try).
        // First Vespers never gets an indexed attempt at all — confirmed by the real
        // Perl: the `$vespera == 3` guard around this extra `getproprium` call is
        // unconditional there, with no first-Vespers equivalent. Real example:
        // `Sancti/01-30.txt` (S. Martina, Virgin and Martyr, "vide C6") defines its own
        // `[Hymnus Vespera 3]` (a same-file cross-reference to `[Hymnus Laudes]`, a hymn
        // proper to her own office, not the Commune's generic one) — this project's
        // engine used to skip straight past it to the Commune's "Iesu, corona
        // Virginum" (Commune of Virgins), since it never tried the indexed key at all.
        // `hymni.pl:80-83`, before 1955: when the hymns are shifted, Vespers says Lauds'
        // (`hymnshift`, the transfer table's `Hy` entry `2`).
        let hymnShifted = context.editio == .e1954 && macroContext.year > 0
            && calendar.hymnTransfer(day: macroContext.day, month: macroContext.month, year: macroContext.year) == 2
        let hymnusSection = hymnShifted ? "Hymnus Laudes" : hymnusBaseSection
        let hymnusFromIndexedSection = macroContext.isFirstVespers ? nil : lookup("\(hymnusSection) 3")
        if let hymnus = hymnusFromIndexedSection ?? lookup(hymnusSection, majorSpecialSection: "Hymnus Vespera") {
            let rule = macroContext.winningRule
            let latinStanzas = Self.hymnStanzas(withDoxology(hymnus.latin, office: office, rule: rule, macroContext: macroContext, resolver: resolver))
            let englishStanzas = englishResolver.flatMap { eng in
                hymnus.english.map { Self.hymnStanzas(withDoxology($0, office: office, rule: rule, macroContext: macroContext, resolver: eng)) }
            } ?? hymnus.english.map(Self.hymnStanzas)
            let pairEnglish = englishStanzas?.count == latinStanzas.count
            let units = latinStanzas.enumerated().map { index, stanza in
                Unit.prose(stanza, english: pairEnglish ? englishStanzas?[index] : nil)
            }
            sections.append(Section(kind: .hymnus, units: units))
        }
        let primaryVersumIndex = macroContext.isFirstVespers ? 1 : 3
        let mirroredVersumIndex = 4 - primaryVersumIndex
        if let versus = ownOrCommune("Versum \(primaryVersumIndex)")
            ?? ownOrCommune("Versum \(mirroredVersumIndex)")
            ?? lookup("Versum \(primaryVersumIndex)")
        {
            // A `Versum` can carry its own literal `(Allelúja.)` in the source text (real
            // example: the Annunciation's own `[Versum 1]`, shared as-is between its
            // ordinary occurrence and the far rarer Paschaltide one) rather than an
            // inline `(sed tempore paschali)` conditional -- the same seasonal
            // add/strip `applyingSeasonalAlleluia` already applies to antiphons
            // (`assemblePsalmodia`/`assembleMagnificat`) needs to run here too. Confirmed
            // real for 24 March 2025 (first Vespers of the Annunciation, still Lent):
            // the real fixture's own versicle/response reads "Ave, María, grátia plena."
            // / "Dóminus tecum." with no "(Allelúja.)" at all — this project's engine
            // rendered the office's own literal parenthetical unstripped.
            let latinLines = versus.latin.split(separator: "\n", omittingEmptySubsequences: false)
                .map { Self.applyingSeasonalAlleluia(to: String($0), weekName: macroContext.weekName, isFirstVespers: macroContext.isFirstVespers, season: macroContext.seasonWeekName) }
            let englishLines = versus.english?.split(separator: "\n", omittingEmptySubsequences: false)
                .map { Self.applyingSeasonalAlleluia(to: String($0), weekName: macroContext.weekName, isFirstVespers: macroContext.isFirstVespers, english: true, season: macroContext.seasonWeekName) }
            sections.append(Section(kind: .versus, units: Self.unitsFromLines(latinLines, english: englishLines)))
        }
        return sections
    }

    /// The third fallback tier neither the office's own file nor a Commune reaches:
    /// `Psalterium/Special/Major Special.txt`, keyed by *today's own real day of the
    /// week* (not tomorrow's, even when tomorrow's first Vespers is what's actually
    /// being rendered — `horascommon.pl`'s `$dayofweek` is never swapped for this).
    /// Ports `capitulis.pl:5-23` (`capitulum_major`), `specials/hymni.pl:67-107`
    /// (`hymnusmajor`), and `specials.pl:571-653` (`getantvers`/`getfrompsalterium`) —
    /// traced in full and confirmed against the real fixture for 19 September 2026
    /// (Saturday, first Vespers of an ordinary Sunday after Pentecost): `Capitulum
    /// Laudes`/`Versum {1,3,2}` are keyed by `gettempora`'s `"Dominica"`/`"Feria"`
    /// (`dayOfWeek == 0 ? "Dominica" : "Feria"`), `Hymnus Vespera` by `"Day$dayOfWeek"`
    /// specifically — real Saturday entries land on a `(feria 7)`-conditioned variant
    /// (`Psalterium/Special/Major Special.txt`'s own `[Feria Vespera] (feria 7)`) that
    /// cross-references `Tempora/Pent01-0`'s own `Capitulum Laudes`/`Hymnus Vespera`
    /// directly — both the conditional and the cross-file `@` reference are already
    /// handled generically by `SectionResolver`, needing no special-casing here beyond
    /// building the right section name.
    ///
    /// **Now covers Advent/Lent/Passiontide/Ascension/Paschaltide/the week after
    /// Pentecost too** (`majorSpecialSeasonPrefix`, below) — originally confirmed
    /// correct for ordinary "time after Pentecost" dates only; extended after a full
    /// 2025-2040 content audit found the same fallback silently using the *ordinary*
    /// `Dominica`/`Feria`/`Day$dayOfWeek` naming for every season, when DO's own
    /// `gettempora()` gives Lenten (etc.) ferias a completely different, season-prefixed
    /// key instead. Confirmed real for 10 March 2025 (Monday, First Week of Lent):
    /// `Tempora/Quad1-1`'s own Vespers has no proper Capitulum/Hymnus/Versus of its own,
    /// and the real fixture's are Major Special's own `[Quad Vespera]` ("Joël 2:17..."),
    /// `[Hymnus Quad Vespera]` ("Audi, benígne Cónditor..."), and `[Quad Versum 3]` —
    /// not the ordinary-time `[Feria Vespera]` this project's engine fell to before.
    /// `capitulis.pl:31-123`, `monastic_major_responsory`: at first Vespers the Dominican
    /// office says a short responsory after the chapter. The office's own `[Responsory
    /// Vespera 1]` (with its Gloria and repeat added when it has four lines), else its
    /// `[Responsory Vespera]`, else Sext's short responsory, else the psalter's for the
    /// season (Saturday's *Magnus Dóminus noster*, 24 January 2026).
    func dominicanVespersResponsory(
        office: String, resolver: SectionResolver, macroContext: MacroContext, englishResolver: SectionResolver?, dayOfWeek: Int
    ) -> [Unit] {
        let winner = OccurrenceResult(sanctoralWins: false, winningPath: office, winningRank: macroContext.winningRank, isSunday: false)
        func find(_ section: String) -> (path: String, section: String)? {
            proprium(section, flag: true, winner: winner, resolver: resolver, weekName: macroContext.weekName)
        }
        var fourLineRepeat = false
        // `officestring`'s monthday merge: the September Sundays' file (`TemporaOP/091-0`)
        // has it (5 September 2026, *Antequam cómedam*).
        var location = find("Responsory Vespera 1") ?? monthdayLocation(
            office: office, section: "Responsory Vespera 1", day: macroContext.day, month: macroContext.month, year: macroContext.year,
            tomorrow: true, resolver: resolver
        )
        if let found = location {
            let lines = rawBoth(path: found.path, section: found.section, resolver: resolver, englishResolver: nil).latin
                .split(separator: "\n", omittingEmptySubsequences: false)
                // Perl's `split` drops the blank lines at the end (`CommuneOP/C7`'s, a widow's).
                .reversed().drop { $0.trimmingCharacters(in: .whitespaces).isEmpty }
            fourLineRepeat = lines.count == 4
        }
        location = location ?? find("Responsory Vespera") ?? find("Responsory Breve Sexta") ?? find("Responsory Sexta")
        if location == nil {
            let prefix = Self.majorSpecialSeasonPrefix(weekName: macroContext.weekName, dayOfWeek: dayOfWeek, officeTitle: macroContext.winningRank.title)
                ?? (dayOfWeek == 0 ? "Dominica" : "Feria")
            let name = "Responsory \(prefix) Vespera"
            if resolver.sectionExists(path: "Psalterium/Special/Major Special", section: name) { location = ("Psalterium/Special/Major Special", name) }
        }
        guard let location else { return [] }
        let raw = rawBoth(path: location.path, section: location.section, resolver: resolver, englishResolver: englishResolver)
        // DO's Ascension `[Responsory Vespera 1]` names no section (`@Tempora/Pasc5-4::…`), so DO
        // prints "… is missing!". The app shows no responsory rather than an error or a
        // guessed text (`docs/rubrics-op1962.md` §8, for the user to supply).
        guard !raw.latin.contains("is missing!") || !SectionResolver.correctsDOErrors else { return [] }
        func prepared(_ text: String) -> String {
            var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
            if fourLineRepeat, lines.count == 4 { lines += ["&Gloria1", lines[3]] }
            // `$resp =~ s/\n?_\n.*//s`: an attached versicle goes.
            if let cut = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "_" }) { lines = Array(lines[..<cut]) }
            return lines.joined(separator: "\n")
        }
        let latin = shortResponsoryLines(prepared(raw.latin), resolver: resolver, winner: winner, macroContext: macroContext, english: false)
        let english = raw.english.map {
            shortResponsoryLines(prepared($0), resolver: englishResolver ?? resolver, winner: winner, macroContext: macroContext, english: true)
        }
        return Self.unitsFromLines(latin, english: english)
    }

    func majorSpecialLocation(
        section: String, weekName: String, dayOfWeek: Int, officeTitle: String, resolver: SectionResolver
    ) -> (path: String, section: String)? {
        let path = "Psalterium/Special/Major Special"
        let seasonPrefix = Self.majorSpecialSeasonPrefix(weekName: weekName, dayOfWeek: dayOfWeek, officeTitle: officeTitle)
        // Capitulum and Versum fall back to the ordinary `Dominica`/`Feria` naming
        // outside every named season; Hymnus falls back to `Day$dayOfWeek` instead
        // (`specials/hymni.pl:73-78`'s own separate `Hymnus major` branch) — two
        // different ordinary-time defaults sharing the same season detection.
        let capitulumOrVersumPrefix = seasonPrefix ?? (dayOfWeek == 0 ? "Dominica" : "Feria")
        // The Dominican office's is the Sunday's, save on Saturday (`horascommon.pl:2312`).
        let hymnusPrefix = seasonPrefix ?? (context.rite == .dominicanus && dayOfWeek != 6 ? "Day0" : "Day\(dayOfWeek)")

        if section == "Capitulum Laudes" {
            let name = "\(capitulumOrVersumPrefix) Vespera"
            return resolver.sectionExists(path: path, section: name) ? (path, name) : nil
        }
        if section == "Hymnus Vespera" {
            let name = "Hymnus \(hymnusPrefix) Vespera"
            return resolver.sectionExists(path: path, section: name) ? (path, name) : nil
        }
        if section.hasPrefix("Versum ") {
            // `getfrompsalterium`'s own fallback order for a `Versum $ind` miss: try the
            // asked index, then 1, then 3, then 2 (`specials.pl:648-651`).
            for ind in [section.replacingOccurrences(of: "Versum ", with: ""), "1", "3", "2"] {
                let name = "\(capitulumOrVersumPrefix) Versum \(ind)"
                if resolver.sectionExists(path: path, section: name) { return (path, name) }
            }
            return nil
        }
        return nil
    }

    /// Ports `gettempora()`'s own season detection (`horascommon.pl:2288-2343`) for the
    /// callers relevant to Major Special lookups (`'Capitulum major'`/`'Hymnus major'`/
    /// `'getfrompsalterium major'`, all matched by the same real `$caller =~ /^Capitulum
    /// |major$/` branch there — a Perl alternation-precedence trap: "starts with
    /// Capitulum" OR "ends with major", not "starts with Capitulum-or-major", but all
    /// three real caller strings satisfy it either way): Advent, Lent (weeks 1-4),
    /// Passiontide (weeks 5-6), Ascension week, Paschaltide, and the week after
    /// Pentecost each get their own season-prefixed Major Special key, taking priority
    /// over the ordinary "day of week" naming — which only actually applies outside
    /// every one of those seasons. `nil` means ordinary time.
    ///
    /// The Ascension-week branch keeps DO's own `$dayname[1] !~ /^Dominica/` guard
    /// (`horascommon.pl:2296`): `officeTitle` is the office being prayed, so Saturday's
    /// first Vespers of the fifth Sunday after Easter stays `Pasch`, though its weekday
    /// is after Wednesday of `Pasc5`. Without it the hymn lookup asked for a
    /// `[Hymnus Asc Vespera]` that doesn't exist and the hymn was dropped (B1-M4's Latin
    /// coverage audit, 24 May 2025 and 13 other Saturdays). Not ported: Advent's
    /// `Adv3`-for-`Invitatorium` special case (Matins, out of scope).
    static func majorSpecialSeasonPrefix(weekName: String, dayOfWeek: Int, officeTitle: String) -> String? {
        if weekName.hasPrefix("Adv") { return "Adv" }
        if weekName.hasPrefix("Quad5") || weekName.hasPrefix("Quad6") { return "Quad5" }
        if weekName.hasPrefix("Quad"), !weekName.hasPrefix("Quadp") { return "Quad" }
        if weekName.hasPrefix("Pasc6") { return "Asc" }
        if weekName.hasPrefix("Pasc5"), dayOfWeek > 3, !officeTitle.hasPrefix("Dominica") { return "Asc" }
        if weekName.range(of: "^Pasc[0-5]", options: .regularExpression) != nil { return "Pasch" }
        if weekName.hasPrefix("Pasc7") { return "Pent" }
        return nil
    }

    /// Ports DO's inline-Alleluia handling for antiphon text (`process_inline_alleluias`/
    /// `suppress_alleluia`, `LanguageTextTools.pm:39-73`, called for every displayed text
    /// block from `webdia.pl:681-685`). Some Commune/Sancti antiphon files carry a
    /// literal "Allelúia" annotation whose visibility depends on the season, not the
    /// office's own rank -- either bare (the Common of a Confessor-Bishop's own C4.txt
    /// "Sacerdótes Dei... Allelúia.") or parenthesized (the Annunciation's own proper
    /// "Missus est... (Allelúia.)"). Confirmed real for 22 February 2025 (Sexagesima
    /// week -- pre-Lent -- Chair of St Peter using Commune C4): the real fixture shows
    /// "...hymnum dícite Deo." with no "Allelúia" anywhere. And for 24 March 2025
    /// (Lent, the Annunciation's own proper antiphon): "...desponsátam Ioseph." with no
    /// "(Allelúia.)" either.
    ///
    /// Two rules combine, matching `webdia.pl:681-685`'s own order:
    /// - Outside Paschaltide, a *parenthesized* "(Allelúia...)" is removed entirely,
    ///   parens and all (`process_inline_alleluias`'s non-Paschal branch); inside
    ///   Paschaltide it's kept but unbracketed instead (confirmed unreachable by any
    ///   Vespers-only fixture this project's alpha scope covers, since this project has
    ///   no Paschaltide antiphon carrying this annotation yet -- ported for
    ///   faithfulness to the real condition, not confirmed against a real fixture).
    /// - From Septuagesima through Lent (`isAlleluiaSuppressed`, the same window
    ///   `suppress_alleluia`'s own call site gates on), *any* occurrence of the word
    ///   "Allelúia" -- parenthesized or bare -- is removed outright, along with an
    ///   immediately preceding comma or period (so "Deo. Allelúia." becomes "Deo.", the
    ///   trailing period surviving as the sentence's own new end, not the antiphon's
    ///   own original one).
    /// Outside both windows (ordinary time), a bare, unparenthesized "Allelúia" is real,
    /// fixed antiphon text (many Common-of-Saints antiphons genuinely end that way) and
    /// stays exactly as written.
    ///
    /// **Also ports `ensure_single_alleluia`** (`LanguageTextTools.pm:78-96`, called from
    /// `postprocess_ant`/`postprocess_vr` for every antiphon and versicle/response
    /// throughout Paschaltide, `horas.pl:675,687-690`): unlike the two rules above, which
    /// only ever *remove or unbracket* an alleluia the source text already carries, this
    /// one *adds* a trailing "', allelúia.'" during Paschaltide whenever the text doesn't
    /// already end with one — the far more common case, since most proper antiphons
    /// carry no alleluia annotation of their own at all. Confirmed real for 28 April
    /// 2025 (S. Pauli a Cruce, within the Easter Octave's own following weeks): the real
    /// fixture's own Magnificat antiphon reads "...cælo cóndidit ore, manu, allelúia.",
    /// where `Sancti/04-28.txt`'s own antiphon text ends plainly "...ore, manu." with no
    /// alleluia at all.
    ///
    /// `english`: the added word is the column's own, `lc(alleluia($lang))` (`LanguageText
    /// Tools.pm:28-33`, `:92-94`): English `[Alleluia]` is "v. Alleluia.", so "alleluia".
    ///
    /// `season`: `$dayname[0]` when it differs from `weekName`, in a votive office (whose
    /// `weekName` is neutral, since `alleluia_required` excludes votives from the added
    /// alleluia): the bracketed and suppressed alleluias still follow the season.
    static func applyingSeasonalAlleluia(to text: String, weekName: String, isFirstVespers: Bool, english: Bool = false, season: String = "") -> String {
        guard !text.isEmpty else { return text }
        var result = text
        let seasonName = season.isEmpty ? weekName : season
        let paschal = weekName.range(of: "Pasc", options: .caseInsensitive) != nil
        if seasonName.range(of: "Pasc", options: .caseInsensitive) != nil {
            result = result.replacingOccurrences(
                of: #"\((allel[uú][ij]a[^)]*)\)"#, with: " $1 ", options: [.regularExpression, .caseInsensitive]
            )
        } else {
            result = result.replacingOccurrences(
                of: #"\(allel[uú][ij]a[^)]*\)"#, with: "", options: [.regularExpression, .caseInsensitive]
            )
        }
        if Self.isAlleluiaSuppressed(weekName: seasonName, isFirstVespers: isFirstVespers) {
            result = result.replacingOccurrences(
                of: #"[,.]?\s*allel[uú][ij]a"#, with: "", options: [.regularExpression, .caseInsensitive]
            )
        } else if paschal, result.range(of: #"allel[uú][ij]a\p{P}?\)?\s*$"#, options: [.regularExpression, .caseInsensitive]) == nil {
            result = result.replacingOccurrences(of: #"\p{P}?\s*$"#, with: "", options: .regularExpression)
            result += english ? ", alleluia." : ", allelúia."
        }
        result = result.replacingOccurrences(of: #" {2,}"#, with: " ", options: .regularExpression)
        return result.trimmingCharacters(in: .whitespaces)
    }

    /// The Septuagesima-to-Holy-Saturday Alleluia-suppression window
    /// (`suppress_alleluia`'s own gate, `webdia.pl:684-685`: `$dayname[0] =~
    /// /Quadp|Quad[1-5]|Quad6-[0-5]/`), matching this project's own `weekName` naming
    /// (`Quadp1`-`Quadp3` for Septuagesima/Sexagesima/Quinquagesima, `Quad1`-`Quad6` for
    /// Lent including Holy Week). **First Vespers of Septuagesima Sunday itself is
    /// exempted** (`Septuagesima_vesp()`, `horas.pl:214-221`): it's the last office
    /// where Alleluia is still said, even though the office being prayed (`weekName`,
    /// already the *next* day's for a first-Vespers office) already reads `"Quadp1"`.
    ///
    /// **Not ported**: `Quad6-[0-5]`'s own exclusion of day 6 specifically (Holy
    /// Saturday) -- this project's `weekName` doesn't carry Holy Week's own day-within-
    /// week number, and Holy Saturday's Vespers is a Triduum-rubric special case out of
    /// this project's current scope regardless; treating all of `Quad6` as suppressed
    /// is the safe, cautious default until the Triduum itself is implemented.
    static func isAlleluiaSuppressed(weekName: String, isFirstVespers: Bool) -> Bool {
        guard weekName.range(of: "^(Quadp[1-3]|Quad[1-5]|Quad6)", options: .regularExpression) != nil else { return false }
        if weekName == "Quadp1", isFirstVespers { return false }
        return true
    }

    /// Ports `specials.pl:83-94`'s own "omit this section if the rule says so" check:
    /// `$rule =~ /Omit.*? $ite/i`, where `$ite` is the skeleton's own `#Name` marker's
    /// *first word* (our own skeleton groups already match this shape one-for-one —
    /// `Ordinarium/Vespera.txt`'s own `#Capitulum Hymnus Versus` marker's first word is
    /// `"Capitulum"`, so an `[Rule]` that lists `"Capitulum"` after `"Omit"` hides the
    /// whole combined group, Versus included). `.` doesn't cross lines in Perl's own
    /// default (non-`/s`) regex mode, so this only checks the single line `"Omit"`
    /// itself appears on, matching every real `[Rule]`'s own single-line `"Omit A B
    /// C..."` layout. A substring match, not a whole-word one, is DO's own actual
    /// behaviour here (not a simplification): `keyword` `"Conclusio"` (our own marker's
    /// spelling) matches a rule that says `"Conclusion"` (the English-suffixed spelling
    /// some real `[Rule]`s use, e.g. Holy Saturday's own) purely because `"Conclusio"` is
    /// a literal prefix of `"Conclusion"` — confirmed real against Holy Saturday's own
    /// fixture (19 April 2025): `[Rule]`'s own `"...Preces Suffragium Conclusion
    /// Martyrologium..."` line hides `Conclusio{omittitur}` exactly where the real page
    /// shows it.
    /// `specials.pl:83-94`'s own final guard, `($rule !~ /Omit ad Matutinum/ || $hora eq
    /// 'Matutinum')`: a *global* check against the whole `[Rule]` text, not scoped to
    /// the particular `Omit` clause being evaluated — if the rule contains `"Omit ad
    /// Matutinum"` **anywhere at all**, no `"Omit ..."` directive in that rule applies to
    /// any hour but Matins, for *any* item, even ones the rule separately omits with no
    /// `"ad Matutinum"` qualifier of their own. Since this project only ever renders
    /// `hora == "Vespera"`, that collapses to: whenever the rule contains `"Omit ad
    /// Matutinum"` anywhere, `ruleOmits` never omits anything here at all.
    ///
    /// Confirmed real for 6 January 2025 (Epiphany, first Vespers): `Sancti/01-06.txt`'s
    /// own `[Rule]` has exactly `"Omit ad Matutinum Incipit Invitatorium Hymnus"` — this
    /// project's earlier version, lacking this guard, matched `"Omit"` then found
    /// `" Incipit"` later on the same line and wrongly rendered an *empty* Incipit
    /// section, even though the real fixture's own Vespers shows the ordinary
    /// `"Deus in adiutorium..."` Incipit in full — the omission is Matins-only. Silently
    /// invisible to the sweep's own audit test: `.introductio` is deliberately excluded
    /// from `alwaysPresent` (a real `"Omit"` can legitimately empty it), and `mismatches`
    /// only ever checks that *rendered* text appears in the fixture — an empty section
    /// has no rendered text to check at all, so a wrongly-omitted section produces zero
    /// mismatch entries regardless. Found by reading `specials.pl`'s own Omit-handling
    /// logic directly, not by a sweep diff.
    static func ruleOmits(rule: String, keyword: String, atMatins: Bool = false) -> Bool {
        // `specials.pl:94`: an "Omit ad Matutinum …" rule applies at Matins only (Epiphany).
        guard atMatins || rule.range(of: "Omit ad Matutinum", options: .caseInsensitive) == nil else { return false }
        for line in rule.split(separator: "\n", omittingEmptySubsequences: false) {
            guard let omitRange = line.range(of: "Omit", options: .caseInsensitive) else { continue }
            if line[omitRange.upperBound...].range(of: " \(keyword)", options: .caseInsensitive) != nil { return true }
        }
        return false
    }

    /// Ports `specials.pl:60-81`'s own "Capitulum Versum 2" rule-text parsing: `nil`
    /// when the rule doesn't mention it at all, else whatever qualifier text (if any)
    /// follows it on the same line up to the next `;` — an empty string for an
    /// unqualified rule (applies everywhere, Vespers included), or e.g. `"ad Laudes
    /// tantum"` to restrict it to Laudes only. The caller only needs to distinguish
    /// "applies to Vespers" from "doesn't" (this project only ever renders Vespers), so
    /// the real Perl's own `"nisi ad Laudes"`/`"ad Laudes et Vesperas"` branches (which
    /// only matter for hours besides Vespers) aren't ported separately.
    static func capitulumVersum2Qualifier(rule: String) -> String? {
        for line in rule.split(separator: "\n", omittingEmptySubsequences: false) {
            guard let range = line.range(of: "Capitulum Versum 2", options: .caseInsensitive) else { continue }
            var qualifier = String(line[range.upperBound...])
            if let semicolon = qualifier.firstIndex(of: ";") { qualifier = String(qualifier[..<semicolon]) }
            return qualifier.trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    /// Ports `triduum_gloria_omitted()` (`horas.pl:223-234`): the Gloria Patri doxology
    /// after each psalm/canticle is omitted from Maundy Thursday's own Vespers through
    /// Holy Saturday's (`Quad6`, days 4-6 -- Thursday/Friday/Saturday -- but *not* first
    /// Vespers, e.g. Palm Sunday's own second Vespers reaching into Holy Monday still
    /// keeps its Gloria). Confirmed real for 19 April 2025 (Holy Saturday): every one of
    /// the real fixture's five psalms and the Magnificat itself end "Gloria omittitur"
    /// with no Gloria Patri text at all, immediately followed by the antiphon's own
    /// repeat.
    ///
    /// **Not ported**: the Perl's own documented imprecision here (`horas.pl`'s own
    /// `dayofweek > 3` -- our `dayOfWeek` -- is a coarser proxy than "today's own
    /// office," by its own author's admission) — this project's `weekName`/`dayOfWeek`
    /// pairing already reflects the *office actually being prayed* (this project's own
    /// "first Vespers of tomorrow" adjustment), which is a strictly more precise signal
    /// than what the real Perl had available, so the same coarse proxy isn't needed here.
    static func isTriduumGloriaOmitted(weekName: String, dayOfWeek: Int, isFirstVespers: Bool) -> Bool {
        weekName.hasPrefix("Quad6") && dayOfWeek > 3 && !isFirstVespers
    }

    /// The marker taken off a hymn joined after another (1954, 18 May). DO misses it behind a
    /// tune name (`{:H-Quemterra:}v. `) and prints a stray *v.*, kept only for the audit.
    static var joinedHymnMarker: String { SectionResolver.correctsDOErrors ? #"^(?:\{:.*?:\})?v\. "# : #"^v\. "# }

    /// Splits a raw resolved `[Hymnus Vespera]` body into its own stanzas, cleaning two
    /// conventions confirmed real (16 September 2026's own hymn, `Commune/C3.txt`) but
    /// not referenced anywhere in DO's own Perl (an exhaustive search of
    /// `horas.pl`/`specials/hymni.pl` turned up nothing — this project's own
    /// best-evidence read of what the real rendered fixture shows, not a cited
    /// mechanism):
    ///
    /// - A leading `{:H-Name:}` tune-identifier prefix (GABC chant-tune metadata,
    ///   confirmed absent from the real fixture's rendered text entirely) — stripped
    ///   outright, consistent with `CLAUDE.md`'s "no chant" scope.
    /// - The leading `v. ` drop-cap marker (`do-format.md`'s already-documented
    ///   "decorative styling for the first letter, not a liturgical marker" — the same
    ///   treatment `DOMarkers.stripLineLabel` already gives it elsewhere) on the first
    ///   stanza only, since it only ever appears at the very start of the whole hymn.
    ///
    /// Each stanza-break `_`-only line marks a genuine stanza boundary, so this returns
    /// one `.prose`-ready string per stanza rather than one long blob joined by blank
    /// lines — direct feedback: a real long hymn rendered as a single unit was cut off,
    /// since a single oversized block can't be split across pages like everything else.
    static func hymnStanzas(_ text: String) -> [String] {
        var cleaned = text
        if let range = cleaned.range(of: #"^\{:.*?:\}"#, options: .regularExpression) {
            cleaned.removeSubrange(range)
        }

        // The `v. ` drop-cap marker belongs to the first genuine line of hymn content --
        // usually `line 0`, but a whole-line small-font stage direction (see
        // `stripSmallFontMarkers` below) can precede it, real example: `Commune/C11.txt`'s
        // own `[Hymnus Vespera]` opens with `/:Prima stropha...:/` *before* `v. Ave maris
        // stella,`. Found the same way as the small-font marker itself (checking real
        // fixtures directly, not cited in DO's own Perl) -- the old whole-string
        // `hasPrefix` check silently did nothing whenever such a preface line was present,
        // leaving a literal `"v. "` in the rendered text.
        var lines = cleaned.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if let firstContentIndex = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("/:") }) {
            lines[firstContentIndex] = DOMarkers.stripLineLabel(lines[firstContentIndex])
        }
        // A small-print direction (`/:Prima stropha sequentis hymni dicitur flexis
        // genibus.:/`, or `/:Ad hunc Vers. genuflectatur:/` inside a stanza) is a rubric:
        // Beta 6 marks it, so the app draws it red (and drops it with rubrics off).
        lines = lines.map { $0.replacingOccurrences(of: #"/:(.*?):/"#, with: "\(InlineRubrics.start)$1\(InlineRubrics.end)", options: .regularExpression) }
        // A mute vowel in brackets, "Patr[e]", is shown plain (DO sets it in italic,
        // `horas.pl:193`).
        lines = lines.map { $0.replacingOccurrences(of: #"\[([æaeiou]m?)\]"#, with: "$1", options: .regularExpression) }
        // A `!`-marked line mid-hymn is DO's own real "red line" rubric convention
        // (`horas.pl:167-172`'s `s/^\!(.*)/setfont($redfont, $1)/`) — a genuflection
        // direction between two stanzas, not the whole-hymn-opening kind
        // `stripSmallFontMarkers`/the drop-cap search above already handle. Confirmed
        // real for 5 April 2025 (Passiontide): `Psalterium/Special/Major Special.txt`'s
        // own Passiontide hymn ("Vexilla Regis") carries a lone `!Sequens stropha dicitur
        // flexis genibus.` line right before its own "O Crux, ave..." stanza; this
        // project's engine rendered the literal `!` instead of stripping it (unlike
        // `unitsFromLines`/`unitsFromResolvedText`, which already check
        // `DOMarkers.isRubricLine` elsewhere -- `hymnStanzas` never did).
        // Beta 6: and it is marked as an inline rubric, so the app draws it red (and
        // leaves it out with rubrics off) rather than as a white stanza.
        lines = lines.map { DOMarkers.isRubricLine($0) ? "\(InlineRubrics.start)\(DOMarkers.stripRubricMarkers($0))\(InlineRubrics.end)" : $0 }
        cleaned = lines.joined(separator: "\n")

        var stanzas: [String] = []
        var current: [String] = []
        for line in cleaned.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.trimmingCharacters(in: .whitespaces) == "_" {
                if !current.isEmpty { stanzas.append(current.joined(separator: "\n")) }
                current = []
            } else {
                current.append(String(line))
            }
        }
        if !current.isEmpty { stanzas.append(current.joined(separator: "\n")) }

        // A later stanza (real example: `Sancti/01-06.txt`'s own `[Hymnus Vespera]`,
        // the closing "Iesu, tibi sit glória..." doxology) can carry its own leading
        // `* ` marker -- confirmed real via the 5 January 2026 fixture, which renders
        // that stanza with no leading asterisk at all. Not referenced anywhere in DO's
        // own Perl (the same "found by comparing real fixtures, not cited" situation as
        // the `v. ` drop-cap marker above) -- a structural marker on the stanza itself,
        // stripped the same way, not liturgical content.
        return stanzas.map { $0.hasPrefix("* ") ? String($0.dropFirst(2)) : $0 }
    }

    /// Cleans a resolved `[Capitulum Laudes]`/`[Capitulum Vespera]` body into the single
    /// prose paragraph DO itself renders it as — ports `capitulis.pl`'s own
    /// `_format_capitulum` (`capitulis.pl:262-270`): the citation line's leading `!`
    /// rubric marker is dropped (shown as plain text, not in the rubric colour —
    /// confirmed real: the citation appears in the same white serif as the reading, not
    /// red), the reading line's leading `v. ` drop-cap marker is dropped
    /// (`DOMarkers.stripLineLabel`'s usual treatment — it's decorative styling, not a
    /// real versicle), and the closing `$Deo gratias` macro (already macro-expanded by
    /// `SectionResolver` to `"R. Deo grátias."` by the time this runs) has its `R.`
    /// label turned into the real `℟.` glyph DO's own rendering uses there — *not*
    /// stripped away the way a genuine versicle/response *pair* is elsewhere
    /// (`CLAUDE.md`'s "no ℣/℟ glyphs" rule is for indented V/R pairs specifically; this
    /// is a citation-plus-reading-plus-acclamation paragraph with no versicle to pair
    /// against, so it stays one `.prose` unit). Confirmed against the real oracle
    /// fixture for 16 September 2026 (`Commune/C3.txt`'s own `[Capitulum Laudes]`,
    /// reached via this session's own "Laudes"-first key change): raw
    /// `"!Sap 3:1-3\nv. Iustórum ánimæ...pace.\nR. Deo grátias."` becomes
    /// `"Sap 3:1-3 Iustórum ánimæ...pace. ℟. Deo grátias."`, matching the fixture
    /// exactly.
    /// A chapter or short lesson as the app shows it: the Scripture reference on its own
    /// above the text, like a psalm's number (DO's leading `!` line); the text itself;
    /// then its response (*Deo grátias*, DO's `R.` line) set as a response, not as
    /// "℟. …" inside the prose. `thanks` is the response to use when the text has none
    /// of its own.
    static func capitulumUnits(latin: String, english: String?, thanks: (latin: String, english: String?)? = nil) -> [Unit] {
        func parts(_ text: String, _ thanks: String?) -> (reference: String?, body: String, response: String?) {
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            var reference: String?
            var body: [String] = []
            var response: String?
            for (index, line) in lines.enumerated() {
                if index == 0, DOMarkers.isRubricLine(line) {
                    reference = DOMarkers.stripRubricMarkers(line).trimmingCharacters(in: .whitespaces)
                } else if line.hasPrefix("R.") || line.hasPrefix("r.") {
                    response = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                } else {
                    body.append(DOMarkers.isRubricLine(line) ? DOMarkers.stripRubricMarkers(line) : DOMarkers.stripLineLabel(line))
                }
            }
            if response == nil, let thanks {
                let line = thanks.split(separator: "\n").map(String.init).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
                let stripped = line.hasPrefix("R.") ? String(line.dropFirst(2)) : DOMarkers.stripLineLabel(line)
                response = stripped.trimmingCharacters(in: .whitespaces).isEmpty ? nil : stripped.trimmingCharacters(in: .whitespaces)
            }
            return (reference, body.joined(separator: " "), response)
        }
        let latinParts = parts(latin, thanks?.latin)
        let englishParts = english.map { parts($0, thanks?.english) }
        var units: [Unit] = []
        if let reference = latinParts.reference { units.append(.psalmTitle(reference, english: englishParts?.reference)) }
        units.append(.prose(latinParts.body, english: englishParts?.body))
        if let response = latinParts.response {
            units.append(.versicleResponse(
                versicle: "", response: response, versicleEnglish: englishParts.map { _ in "" }, responseEnglish: englishParts?.response
            ))
        }
        return units
    }

    static func formatCapitulum(_ text: String) -> String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let cleaned = lines.map { line -> String in
            if DOMarkers.isRubricLine(line) {
                return DOMarkers.stripRubricMarkers(line)
            }
            if line.hasPrefix("R.") || line.hasPrefix("r.") {
                return "℟." + line.dropFirst(2)
            }
            return DOMarkers.stripLineLabel(line)
        }
        return cleaned.joined(separator: " ")
    }

    // MARK: - Preces Feriales

    /// Ports `preces()`'s condition (`specials/preces.pl:7-71`) for the branches 1960
    /// Vespers actually reaches — dropping the Cistercian/monastic (`C12`) and
    /// pre-1955-vigil branches, and the separate "Dominicales" case (`preces()`'s second
    /// half), which is a Completorium concern, not Vespers.
    ///
    /// Confirmed against two real oracle fixtures: 16 September 2026 (a Wednesday, but
    /// a *Sancti* office wins — `"Preces Feriales{omittitur}"` in the real output,
    /// matching the `!winner.winningPath.hasPrefix("Sancti")` guard below) and 18
    /// February 2026 (Ash Wednesday, temporal Feria wins — real preces text present,
    /// including the literal, un-filled `"Papa nostro N."` DO itself never resolves,
    /// confirming there's no dynamic "who is the reigning Pope" data source to miss).
    ///
    /// The rank guard ports `$duplex` itself (`horascommon.pl:1818`: `$vrank[1] !~
    /// /duplex/i ? 1 : $vrank[1] =~ /semiduplex/i ? 2 : 3`), which classifies by the
    /// **title text**, not `numericPrecedence` — Ash Wednesday's own `[Rank]` is
    /// `;;Feria privilegiata;;7` (a privileged feria deliberately given a *high* numeric
    /// precedence so it resists being superseded in occurrence, confirmed against the
    /// real `Tempora/Quadp3-3.txt`), so a precedence-based tier cutoff wrongly excluded
    /// it. Only a title genuinely containing "duplex" (and not "semiduplex") is excluded.
    /// `preces.pl:73-105`, `getpreces`: where each hour's preces feriales are.
    static func precesLocation(_ hour: CanonicalHour) -> (path: String, section: String) {
        switch hour {
        case .laudes: ("Psalterium/Special/Major Special", "Preces feriales Laudes")
        case .prima: ("Psalterium/Special/Prima Special", "Preces feriales Prima")
        case .tertia, .sexta, .nona: ("Psalterium/Special/Minor Special", "Preces Feriales")
        default: ("Psalterium/Special/Major Special", "Preces feriales Vespera")
        }
    }

    func shouldShowPrecesFeriales(
        winner: OccurrenceResult, weekName: String, dayOfWeek: Int, month: Int, rule: String, hour: CanonicalHour = .vesperae
    ) -> Bool {
        // Before 1955 a saint's vigil has them too (23 June 2026), below.
        guard !winner.winningPath.hasPrefix("Sancti") || context.editio == .e1954 else { return false }
        // `$duplex > 2`: a votive Commune is a double.
        guard !Officium.isVotiveCommune(winner.winningPath) else { return false }
        guard rule.range(of: "Omit.*? Preces", options: [.regularExpression, .caseInsensitive]) == nil else { return false }
        guard weekName.range(of: "Pasc[67]", options: [.regularExpression, .caseInsensitive]) == nil else { return false }

        let title = winner.winningRank.title
        if context.editio == .e1954 {
            // `preces.pl:15-35` before 1955: every weekday of the season, not only Wednesday
            // and Friday, and certain vigils; `$duplex` from the title and the rank's name.
            guard !winner.winningPath.contains("C12"), Self.duplexDegree(winner.winningRank) <= 2 else { return false }
            guard dayOfWeek != 0, !(dayOfWeek == 6 && hour == .vesperae) else { return false }
            let ember = isEmberDay(weekName: weekName, dayOfWeek: dayOfWeek, month: month, winningRankTitle: title)
            let rankLine = "\(title) \(winner.winningRank.degreeLabel)"
            let temporal = !winner.winningPath.hasPrefix("Sancti")
                && (rule.range(of: "Preces", options: .caseInsensitive) != nil
                    || weekName.range(of: "Adv|Quad(?!p)", options: .regularExpression) != nil || ember)
            return temporal
                || (rankLine.range(of: "vigil", options: .caseInsensitive) != nil
                    && rankLine.range(of: "Epi|Pasc", options: .regularExpression) == nil)
        }
        let isDuplexOrHigher = title.range(of: "duplex", options: .caseInsensitive) != nil
            && title.range(of: "semiduplex", options: .caseInsensitive) == nil
        guard !isDuplexOrHigher else { return false }
        // Not Sunday; not Saturday at Vespers (first Vespers of Sunday, `preces.pl:25`).
        guard dayOfWeek != 0, !(dayOfWeek == 6 && hour == .vesperae) else { return false }

        let ember = isEmberDay(weekName: weekName, dayOfWeek: dayOfWeek, month: month, winningRankTitle: winner.winningRank.title)
        let seasonal = rule.range(of: "Preces", options: .caseInsensitive) != nil
            || weekName.range(of: "Adv|Quad(?!p)", options: .regularExpression) != nil
            || ember
        guard seasonal else { return false }

        // 1960: restricted to Wednesdays, Fridays, and Ember days even within a
        // qualifying season.
        return dayOfWeek == 3 || dayOfWeek == 5 || ember
    }

    /// Ports `emberday()` (`horascommon.pl:1527-1542`).
    func isEmberDay(weekName: String, dayOfWeek: Int, month: Int, winningRankTitle: String) -> Bool {
        guard dayOfWeek == 3 || dayOfWeek == 5 || dayOfWeek == 6 else { return false }
        if weekName.range(of: "Adv3|Quad1|Pasc7", options: [.regularExpression, .caseInsensitive]) != nil { return true }
        guard month == 9 else { return false }
        return winningRankTitle.range(of: "Quat[t]*uor", options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Resolves `Psalterium/Special/Major Special.txt`'s own `[Preces feriales
    /// Vespera]` wrapper (`$Kyrie` / `$Pater noster Et` / `$Preces feriales Vespera` /
    /// `$Domine exaudi`) through the same `SectionResolver` every other section uses —
    /// the `$Preces ` sigil dispatch (`SectionResolver.sigilPaths`) is what makes the
    /// wrapper's middle line resolve to `Preces.txt`'s real verse text instead of
    /// recursing on its own section name.
    func assemblePrecesFeriales(
        winner: OccurrenceResult, month: Int, resolver: SectionResolver, macroContext: MacroContext, englishResolver: SectionResolver?
    ) -> Section? {
        guard shouldShowPrecesFeriales(
            winner: winner, weekName: macroContext.weekName, dayOfWeek: macroContext.dayOfWeek, month: month, rule: macroContext.winningRule,
            hour: macroContext.hour
        ) else { return nil }

        let (precesPath, precesSection) = Self.precesLocation(macroContext.hour)
        let divinoAfflatu = context.editio == .e1954
        func lines(_ resolver: SectionResolver) -> [String] {
            let all = resolver.resolve(path: precesPath, section: precesSection).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            return divinoAfflatu ? all.map(Self.precesLineAsShown) : all
        }
        let latinUnits = Self.unitsFromPrecesLines(lines(resolver))
        let englishUnits: [Unit]? = englishResolver.map { Self.unitsFromPrecesLines(lines($0)) }
        return Section(kind: .precesFeriales, units: Self.mergeEnglish(latinUnits, englishUnits))
    }

    /// `specials.pl:281-296` and `getsuffragium` (`orationes.pl:884-937`), before 1955: the
    /// suffrage of the saints after the collects at Lauds and Vespers when
    /// `checksuffragium` allows it, not in Passiontide; `Major Special`'s `[Suffragium]`,
    /// which chooses Our Lady's own form in her Little Office and on her Saturday, and the
    /// Paschal one in Eastertide.
    func assembleSuffragium(
        winner: OccurrenceResult, resolver: SectionResolver, macroContext: MacroContext, englishResolver: SectionResolver?
    ) -> Section? {
        guard context.editio == .e1954, !macroContext.weekName.hasPrefix("Quad5"), !macroContext.weekName.hasPrefix("Quad6"),
            suffragiumSaid(winner: winner, macroContext: macroContext)
        else { return nil }
        let path = "Psalterium/Special/Major Special"
        // `$commune` for `[Suffragium]`'s "(sed commune C1[012] dicitur)": the office's
        // Commune (13 February 2026, Our Lady on Saturday: *Sancti omnes intercédant*).
        // `getsuffragium` sets C10 when she is only commemorated (`orationes.pl:887-888`),
        // but `Major Special` is already cached by then, so it changes nothing (10 July
        // 2026: *Beáta Dei Génitrix*).
        let commune = "\(winner.winningRank.communeReference) \(winner.winningPath)"
        func lines(_ resolver: SectionResolver) -> [String] {
            var suffrageResolver = resolver
            suffrageResolver.context.commune = commune
            return suffrageResolver.resolve(path: path, section: "Suffragium").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        }
        // The antiphon, the versicle, *Orémus* and the collect with its conclusion; DO's
        // red "Oratio" label and the `_` spacers aren't shown.
        func units(_ resolver: SectionResolver) -> [Unit] {
            var result: [Unit] = []
            var pending: [String] = []
            func flush() {
                result += Self.unitsFromPrecesLines(pending)
                pending = []
            }
            for raw in lines(resolver) {
                let line = raw.trimmingCharacters(in: .whitespaces)
                if line.isEmpty || line == "_" || line.hasPrefix("!") { continue }
                if line.hasPrefix("$") {
                    pending += resolver.expandMacroLine(line).split(separator: "\n").map(String.init)
                } else if line.hasPrefix("Ant. ") {
                    flush()
                    result.append(.antiphon(String(line.dropFirst(5)), english: nil))
                } else {
                    pending.append(Self.precesLineAsShown(line))
                }
            }
            flush()
            return result
        }
        let latinUnits = units(resolver)
        guard !latinUnits.isEmpty else { return nil }
        return Section(kind: .suffragium, units: Self.mergeEnglish(latinUnits, englishResolver.map(units)))
    }

    /// A preces line as DO's page shows it (1954): a whole-line rubric without its «»
    /// quotes, and a direction inside a text, *(percutit sibi pectus)*, as plain words.
    static func precesLineAsShown(_ line: String) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("/:"), trimmed.hasSuffix(":/"), !trimmed.dropFirst(2).contains("/:") {
            return "/:" + plainRubric(trimmed) + ":/"
        }
        return line.replacingOccurrences(of: "/:", with: "").replacingOccurrences(of: ":/", with: "")
    }

    /// `preces('Dominicales…')` (`preces.pl:37-68`) and `getpreces` (`:73-105`) under 1954:
    /// at Prime and Compline, the *preces dominicales* when the ferial ones are said, or
    /// when no commemoration of rank 3 or more, or of an octave, is made and the office
    /// isn't of an octave; with the ferial ones, the rubric *flexis genibus* first. Prime
    /// says them in two parts, before and after its ferial preces (`part` 1 and 2).
    func assemblePrecesDominicales(
        part: Int, winner: OccurrenceResult, day: Int, month: Int, year: Int, resolver: SectionResolver,
        macroContext: MacroContext, englishResolver: SectionResolver?
    ) -> Section? {
        guard context.editio == .e1954, macroContext.hour == .prima || macroContext.hour == .completorium else { return nil }
        let rule = macroContext.winningRule
        guard !winner.winningPath.contains("C12"), rule.range(of: "Omit.*? Preces", options: [.regularExpression, .caseInsensitive]) == nil,
            Self.duplexDegree(winner.winningRank) <= 2,
            macroContext.weekName.range(of: "Pasc[67]", options: [.regularExpression, .caseInsensitive]) == nil
        else { return nil }
        let feriales = shouldShowPrecesFeriales(
            winner: winner, weekName: macroContext.weekName, dayOfWeek: macroContext.dayOfWeek, month: month, rule: rule, hour: macroContext.hour
        )
        if !feriales {
            let engine = Commemorations(corpus: corpus, context: context, calendar: calendar)
            // A feria that isn't privileged is not commemorated, so not counted (`getcommemoratio`;
            // Our Lady on Saturday, 20 June 2026, over the Saturday "post Octavam Pentecostes").
            // At Compline `preces.pl:43-58` reads `$commemoratio` (the concurrent office, else
            // today's first commemoration) and today's `@commemoentries`, not tomorrow's: a
            // double commemorated at a Sunday's first Vespers doesn't stop them (St Aloysius,
            // 20 June 2026).
            let complineEntries: [Commemoration]? = macroContext.hour == .completorium
                ? engine.divinoAfflatuVespers(day: day, month: month, year: year).map { vespers in
                    let today = vespers.commemorations.filter { $0.winnersSection == nil && $0.ind == 3 && !$0.path.hasPrefix("Tempora") }
                    guard let commemoratio = vespers.concurrent ?? vespers.commemorations.first(where: { $0.winnersSection == nil && $0.ind == 3 }) else { return [] }
                    return [commemoratio] + today
                }
                : nil
            let commemorated = (complineEntries ?? engine.laudsCommemorations(day: day, month: month, year: year))
                .filter { c in
                    !(c.rank.numericPrecedence < 2.1 && c.rank.numericPrecedence != 1.15
                        && c.rank.degreeLabel.range(of: "Feria", options: .caseInsensitive) != nil)
                }
            func octave(_ rank: OfficeRank) -> Bool { "\(rank.title);;\(rank.degreeLabel)".range(of: "Octav", options: .caseInsensitive) != nil }
            // `checkcommemoratio`: an office's own first `[Commemoratio…]` naming an octave
            // counts too (the Sunday commemorating St Joseph's octave, 26 April 2026).
            func commemoratesOctave(_ path: String) -> Bool {
                guard let section = ["Commemoratio", "Commemoratio 1", "Commemoratio 2", "Commemoratio 3"]
                    .first(where: { resolver.sectionExists(path: path, section: $0) })
                else { return false }
                return resolver.unresolvedBody(path: path, section: section)?.joined(separator: "\n")
                    .range(of: "octav", options: .caseInsensitive) != nil
            }
            guard !commemorated.contains(where: { $0.rank.numericPrecedence >= 3 || octave($0.rank) || commemoratesOctave($0.path) }) else { return nil }
            let own = "\(winner.winningRank.title);;\(winner.winningRank.degreeLabel)"
            guard own.range(of: "octav", options: .caseInsensitive) == nil || own.range(of: "post octav", options: .caseInsensitive) != nil
            else { return nil }
            guard !commemoratesOctave(winner.winningPath) else { return nil }
        }
        let location = macroContext.hour == .completorium
            ? ("Psalterium/Special/Minor Special", "Preces Dominicales")
            : ("Psalterium/Special/Prima Special", "Preces Dominicales Prima \(part == 1 ? 1 : 2)")
        func lines(_ resolver: SectionResolver) -> [String] {
            var result: [String] = []
            if feriales { result += resolver.expandMacroLine("$rubrica Preces flexis genibus").split(separator: "\n").map(String.init) }
            result += resolver.resolve(path: location.0, section: location.1).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            return result.map(Self.precesLineAsShown)
        }
        let latinUnits = Self.unitsFromPrecesLines(lines(resolver))
        let englishUnits = englishResolver.map { Self.unitsFromPrecesLines(lines($0)) }
        return Section(kind: .precesDominicales, units: Self.mergeEnglish(latinUnits, englishUnits))
    }

    /// Pairs two independently-classified `Unit` arrays for the same content (Latin and
    /// English resolved and split the same way) by position, attaching English's text
    /// to Latin's unit — used where re-deriving a location-tracked lookup per piece
    /// would be overkill (fixed, single-source content like the Preces). Falls back to
    /// Latin-only if the counts don't match or a pair's shapes diverge (e.g. one side
    /// classified a line as `.rubric` and the other as `.prose`) — never guesses at a
    /// pairing it isn't sure of.
    /// Pairs two columns read apart, unit by unit while their kinds agree; a Latin
    /// *Orémus.* the English doesn't have stands alone.
    /// Pairs each Latin unit with the next English unit of the same kind, leaving a
    /// Latin unit with no counterpart (a rubric only the Latin has) without English.
    static func kindAlignedMerge(_ latinUnits: [Unit], _ englishUnits: [Unit]) -> [Unit] {
        func kind(_ unit: Unit) -> String { String(String(describing: unit).prefix { $0 != "(" }) }
        var result: [Unit] = []
        var j = 0
        for latin in latinUnits {
            if j < englishUnits.count, kind(latin) == kind(englishUnits[j]) {
                result.append(mergeEnglish([latin], [englishUnits[j]])[0])
                j += 1
            } else {
                result.append(latin)
            }
        }
        return result
    }

    static func alignedMerge(_ latinUnits: [Unit], _ englishUnits: [Unit]) -> [Unit] {
        var result: [Unit] = []
        var j = 0
        for latin in latinUnits {
            if case .prose(let text, _) = latin, text.trimmingCharacters(in: .whitespaces) == "Orémus.",
                j < englishUnits.count, !{ if case .prose(let e, _) = englishUnits[j] { e.hasPrefix("Let us pray") } else { false } }()
            {
                result.append(latin)
                continue
            }
            guard j < englishUnits.count else { result.append(latin); continue }
            let merged = mergeEnglish([latin], [englishUnits[j]])
            result.append(merged[0])
            j += 1
        }
        return result
    }

    static func mergeEnglish(_ latinUnits: [Unit], _ englishUnits: [Unit]?) -> [Unit] {
        guard let englishUnits, englishUnits.count == latinUnits.count else { return latinUnits }
        return zip(latinUnits, englishUnits).map { latin, english in
            switch (latin, english) {
            case (.rubric(let l, _), .rubric(let e, _)): return .rubric(l, english: e)
            case (.versicleResponse(let lv, let lr, _, _), .versicleResponse(let ev, let er, _, _)):
                return .versicleResponse(versicle: lv, response: lr, versicleEnglish: ev, responseEnglish: er)
            case (.verse(let ref, let lf, let ls, _, _), .verse(_, let ef, let es, _, _)):
                return .verse(reference: ref, firstHalf: lf, secondHalf: ls, firstHalfEnglish: ef, secondHalfEnglish: es)
            case (.antiphon(let l, _), .antiphon(let e, _)): return .antiphon(l, english: e)
            case (.prose(let l, _), .prose(let e, _)): return .prose(l, english: e)
            default: return latin
            }
        }
    }

    /// Like `unitsFromLines`, plus two conventions confirmed real against the
    /// Pope/Bishop versicles (`Psalterium/Special/Preces.txt`):
    ///
    /// - `/:...:/ ` wraps DO's own small-font footnote text (`horas.pl:190`:
    ///   `$line =~ s{/:(.*?):/}{setfont($smallfont, $1)}eg` — found this time by
    ///   actually searching `horas.pl` itself, not just `specials.pl`/
    ///   `SetupString.pl` as an earlier pass claimed). Rendered here as `.rubric`,
    ///   matching DO's own "smaller, set apart" treatment, not an arbitrary choice.
    /// - A line ending in `~` is merged into the *next* line with a single space
    ///   (`horas.pl:117`, `$merge_with_next = ($line =~ s/~$//)`, confirmed by
    ///   `horas.pl:195-200`'s own merge-and-finalise logic) — real example: "Orémus pro
    ///   beatíssimo Papa nostro~" + "r. N." is one versicle, "Orémus pro beatíssimo
    ///   Papa nostro N.", not two separate lines. The lowercase `r.` here is DO's
    ///   drop-cap-style marker for the merged fragment's first letter
    ///   (`horas.pl:178`), not a real response — `DOMarkers.stripLineLabel` already
    ///   strips it like any other label.
    static func unitsFromPrecesLines(_ lines: [String]) -> [Unit] {
        let nonBlank = lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }

        var merged: [String] = []
        var pending: String?
        for line in nonBlank {
            if line.hasSuffix("~") {
                let base = String(line.dropLast()).trimmingCharacters(in: .whitespaces)
                pending = pending.map { "\($0) \(base)" } ?? base
            } else if let accumulated = pending {
                merged.append("\(accumulated) \(DOMarkers.stripLineLabel(line))")
                pending = nil
            } else {
                merged.append(line)
            }
        }
        if let leftover = pending { merged.append(leftover) }

        var units: [Unit] = []
        var i = 0
        while i < merged.count {
            let line = merged[i]
            if line.hasPrefix("/:"), line.hasSuffix(":/") {
                units.append(.rubric(String(line.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespaces)))
                i += 1
            } else if line.hasPrefix("V.") && i + 1 < merged.count && merged[i + 1].hasPrefix("R.") {
                units.append(
                    .versicleResponse(versicle: DOMarkers.stripLineLabel(line), response: DOMarkers.stripLineLabel(merged[i + 1]))
                )
                i += 2
            } else {
                units.append(.prose(DOMarkers.stripLineLabel(line)))
                i += 1
            }
        }
        return units
    }
}

/// `Psalmi major.txt`'s own verse-range notation for a psalm split across two of the
/// hour's five Vespers slots -- e.g. Friday's `"138(1-13)"` / `"138(14-24)"`, or
/// Saturday's `"144(8-'13a')"` / `"144('13b'-21)"`, whose quoted-letter boundary lands
/// mid-verse (confirmed real: `Psalm144.txt`'s own verse 13 is itself split into
/// `"144:13a"`/`"144:13b"` lines). Ported from `psalmi.pl`'s `psalm` `ScriptFunc`
/// (`horasscripts.pl:437-617`): `$v1`/`$c1` and `$v2`/`$c2` are the start/end verse
/// number and optional sub-verse letter, and the boundary rule at `horasscripts.pl:
/// 608-617` is what `contains(verse:letter:)` ports.
struct PsalmVerseRange: Equatable {
    var startVerse: Int
    var startLetter: Character?
    var endVerse: Int
    var endLetter: Character?

    /// Splits `"138(1-13)"` into its bare psalm number and the range to keep, or `nil`
    /// for an unsplit number like `"138"` (no parentheses at all).
    static func parse(_ token: String) -> (base: String, range: PsalmVerseRange)? {
        guard let openParen = token.firstIndex(of: "("), token.hasSuffix(")") else { return nil }
        let base = String(token[token.startIndex..<openParen])
        let inner = token[token.index(after: openParen)..<token.index(before: token.endIndex)]
        guard let dashIndex = inner.firstIndex(of: "-"),
            let start = parseBoundary(String(inner[inner.startIndex..<dashIndex])),
            let end = parseBoundary(String(inner[inner.index(after: dashIndex)...]))
        else { return nil }
        return (base, PsalmVerseRange(startVerse: start.verse, startLetter: start.letter, endVerse: end.verse, endLetter: end.letter))
    }

    /// Parses one boundary token -- `"1"`, `"13"`, or the quoted lettered form `"'13a'"`
    /// (the source data only ever quotes the lettered form, never a bare number).
    static func parseBoundary(_ token: String) -> (verse: Int, letter: Character?)? {
        verseNumberAndLetter(fromVerseString: token.trimmingCharacters(in: CharacterSet(charactersIn: "'")))
    }

    /// Extracts a verse's number and optional sub-verse letter from its own full
    /// reference (e.g. `"144:13a"` -> psalm 144's own verse 13, letter `'a'`) --
    /// references use `psalm:verse` for psalms and `chapter:verse` for canticles, so
    /// only the part after the last `:` is the boundary-comparable "verse" `psalmi.pl`'s
    /// own `$v`/`$c` mean.
    static func verseNumberAndLetter(fromReference reference: String) -> (verse: Int, letter: Character?)? {
        guard let colonIndex = reference.lastIndex(of: ":") else { return nil }
        return verseNumberAndLetter(fromVerseString: String(reference[reference.index(after: colonIndex)...]))
    }

    static func verseNumberAndLetter(fromVerseString verseString: String) -> (verse: Int, letter: Character?)? {
        let letter = verseString.last.flatMap { $0.isLetter ? $0 : nil }
        let digits = letter != nil ? String(verseString.dropLast()) : verseString
        guard let verse = Int(digits) else { return nil }
        return (verse, letter)
    }

    /// `psalmi.pl`'s own boundary rule (`horasscripts.pl:608-617`): a verse whose number
    /// equals the start keeps only sub-verses at or after the start's own letter (the
    /// whole verse, if the start itself has no letter); a verse equal to the end keeps
    /// only sub-verses at or before the end's own letter; anything strictly between the
    /// two numbers is kept whole.
    func contains(verse: Int, letter: Character?) -> Bool {
        if verse == startVerse { return startLetter == nil || (letter ?? "a") >= startLetter! }
        if verse == endVerse { return endLetter == nil || (letter ?? "z") <= endLetter! }
        return verse > startVerse && verse < endVerse
    }
}
