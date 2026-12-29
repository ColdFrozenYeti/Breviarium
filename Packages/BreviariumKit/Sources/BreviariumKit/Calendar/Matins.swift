import Foundation

// Beta 3: Matins (`Ad Matutinum`), a port of the 1960 Roman paths of
// `web/cgi-bin/horas/specmatins.pl`, which `docs/rubrics-1960-matins.md` describes
// section by section. `HourAssembler.assemble(.matutinum, …)` walks
// `Ordinarium/Matutinum.txt` and calls these for its three Matins-only groups:
// `#Invitatorium`, `#Hymnus` and `#Psalmi cum lectionibus`. The Incipit, Oratio and
// Conclusio go through the code the other hours share.

extension HourAssembler {

    /// `specmatins.pl:15-22`: the 1960 lesson types that `gettype1960` returns.
    enum MatinsLessonType: Equatable {
        case defaultType, ferial, sunday, sanctoral, octaveII
    }

    /// What every Matins routine reads from DO's globals.
    struct MatinsDay {
        var winner: OccurrenceResult
        /// `$rule`.
        var rule: String
        /// `$rank`.
        var rank: Double
        /// `$dayname[1]`: the office's title and its rank's name (`horascommon.pl:518`).
        var dayname1: String
        /// `$dayname[0]`.
        var weekName: String
        /// The season's `$dayname[0]`, which a votive office keeps for the checks that
        /// don't exclude votives (the Passiontide *Gloria omittitur*); `weekName` otherwise.
        var seasonWeekName: String
        var dayOfWeek: Int
        var day: Int
        var month: Int
        var year: Int
        /// `$scriptura`: the temporal office whose lessons a saint's day reads in its first
        /// nocturn (`horascommon.pl:622-659`, `:431`), when a saint (or Our Lady on
        /// Saturday) wins.
        var scriptura: String?
        var lessonType: MatinsLessonType
        /// `%commune`'s path (`vide` or `ex`) and whether it's `ex`.
        var commune: String?
        var communeIsEx: Bool
        /// `$commune{Rule}` (Latin).
        var communeRule: String
        /// `initiarule`: the Scripture transfer for the date, and `$initia`, whether the
        /// day's own Scripture begins a book (`horascommon.pl:187`).
        var scriptureTransfer: String?
        var initia: Bool
        /// `$commemoratio`, the first commemorated office (Dominican only, for the last
        /// lesson `:1056-1200` reads from it).
        var commemoratio: String?
        /// Its Latin `[Rank]` (`$commemoratio{Rank}`), which DO tests in every language.
        var commemoratioRank = ""
        /// `$commemoentries[1]`, the second commemorated office (1954: the legend read
        /// when the first is a day within an octave, `specmatins.pl:1182-1188`).
        var commemoratio2: String? = nil
        /// `$comrank` where it isn't `commemoratio`'s own rank (a votive Commune as DO has it).
        var comrank: Double? = nil

        var office: String { winner.winningPath }
        var paschal: Bool { weekName.range(of: "Pasc", options: .caseInsensitive) != nil }
    }

    /// `gettype1960` (`specmatins.pl:1455-1487`) for `Rubrics 1960`; the default for
    /// every other version (`:1458`), so under 1954 the office's own rule decides.
    static func matinsLessonType(
        dayname1: String, rank: Double, office: String, rule: String, rite: Rite = .romanus, editio: Editio = .e1962
    ) -> MatinsLessonType {
        if editio.effective(for: rite) == .e1954 { return .defaultType }
        func has(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        var type = MatinsLessonType.defaultType
        // The Office of the Dead said as a votive keeps the default: three nocturns.
        if office == "Commune/C9" { return type }
        if has(dayname1, "post Nativitatem") {
            type = .octaveII
        } else if rank < 2 || has(dayname1, "(feria|vigilia|die)") {
            type = .ferial
        } else if (rite != .dominicanus || !has(office, #"Pasc.-0"#)), has(dayname1, "dominica.*?semiduplex") || has(office, #"Pasc1\-0"#) {
            // `$version !~ /1962/ || $winner !~ /Pasc.-0/`: not the Dominican Paschal Sundays.
            type = .sunday
        } else if rank < 5 {
            type = .sanctoral
        }
        if has(rule, "9 lectiones 1960|12 lectiones") { type = .defaultType }
        return type
    }

    func matinsDay(winner: OccurrenceResult, macroContext: MacroContext, resolver: SectionResolver, day: Int, month: Int, year: Int) -> MatinsDay {
        let office = winner.winningPath
        let rank = winner.winningRank.numericPrecedence
        let dayname1 = "\(winner.winningRank.title) \(winner.winningRank.degreeLabel)"
        var rule = macroContext.winningRule
        // `horascommon.pl:1671-1673`: the Holy Innocents on a Sunday have the *Te Deum*
        // (28 December 2025, before 1955; under 1960 the Sunday wins).
        if context.editio == .e1954, office.contains("12-28"), macroContext.dayOfWeek == 0 {
            rule = rule.replacingOccurrences(of: "no Te Deum", with: "")
        }
        // `$scriptura`: the day's temporal office when a saint (or Our Lady on Saturday)
        // wins below rank 7.
        var scriptura: String?
        if !office.hasPrefix("Tempora"), rank < 7 {
            let path = Occurrence.temporalPath(day: day, month: month, year: year, calendar: calendar, corpus: corpus, context: context)
            if resolver.sectionExists(path: path, section: "Rank") {
                scriptura = path
            } else if context.rite == .dominicanus, (office.contains("C10") && resolver.sectionExists(path: path, section: "Lectio1"))
                || (Self.participatesInMonthdayMerge(office: path)
                    && Computus.monthday(day: day, month: month, year: year, tomorrow: false, modernStyle: context.editio == .e1962).map {
                        resolver.sectionExists(path: context.rite.adjusted("Tempora/\($0)", latin: corpus), section: "Lectio1")
                    } == true)
            {
                // A resumed Epiphany week's file has no rank of its own, but its lessons
                // serve Our Lady on Saturday (`TemporaOP/Epi4-6`, Galatians, 6 February
                // 2038; a saint reads its Common's, St John of Matha on 8 February 2025),
                // or the month's week `officestring` merges into it and ranks it
                // (`SetupString.pl:748-780`: Maccabees on 6 November 2027).
                scriptura = path
            }
        }
        let commemorations = Commemorations(corpus: corpus, context: context, calendar: calendar)
        var commemorated = context.rite == .dominicanus || context.editio == .e1954
            ? commemorations.laudsCommemorations(day: day, month: month, year: year).map(\.path)
            : []
        var comrank: Double?
        if Officium.isVotiveCommune(office), context.editio == .e1954 {
            if Self.votivesAsDO {
                // `horascommon.pl:1796-1807`: the day's own office comes first, after a feria or
                // Sunday already commemorated, and `$comrank` stays the runner-up's.
                let runnerUp = commemorated.first.map { resolver.resolveRank(path: $0).components(separatedBy: ";;") } ?? []
                comrank = runnerUp.count > 2 ? Double(runnerUp[2].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0 : 0
                // The second entry opens only where its name has no ".txt" already (`:1184` adds
                // it): not the day's own office, nor the saint a temporal office commemorates.
                let winner = macroContext.dayWinnerPath
                if commemorated.first?.hasPrefix("Tempora") != true {
                    commemorated = [winner] + (winner.hasPrefix("Tempora") ? [] : commemorated)
                }
            } else {
                commemorated = commemorations.votivesNinthLesson(day: day, month: month, year: year, votivePath: office).map { [$0] } ?? []
            }
        }
        let commemoratio = commemorated.first
        let reference = winner.winningRank.communeReference
        let commune = reference.isEmpty ? nil : Self.paschalCommuneFallbackPath(reference, weekName: macroContext.weekName, resolver: resolver)
        return MatinsDay(
            winner: winner, rule: rule, rank: rank, dayname1: dayname1, weekName: macroContext.weekName,
            seasonWeekName: macroContext.seasonWeekName.isEmpty ? macroContext.weekName : macroContext.seasonWeekName,
            dayOfWeek: macroContext.dayOfWeek, day: day, month: month, year: year, scriptura: scriptura,
            lessonType: Self.matinsLessonType(dayname1: dayname1, rank: rank, office: office, rule: rule, rite: context.rite, editio: context.editio),
            commune: commune, communeIsEx: reference.lowercased().hasPrefix("ex") || (office.hasPrefix("Commune") && office.contains("/C10")),
            communeRule: commune.map { resolver.resolve(path: $0, section: "Rule") } ?? "",
            scriptureTransfer: calendar.scriptureTransfer(day: day, month: month, year: year),
            initia: {
                // `$initia` reads `%tempora`, which `officestring` merges with the month's
                // week before 1955 (Abdias begins on 20 November 2026, under `114-5`).
                var path = Occurrence.temporalPath(day: day, month: month, year: year, calendar: calendar, corpus: corpus, context: context)
                if context.editio == .e1954, Self.participatesInMonthdayMerge(office: path),
                    let key = Computus.monthday(day: day, month: month, year: year, tomorrow: false, modernStyle: false)
                {
                    let monthdayPath = context.rite.adjusted("Tempora/\(key)", latin: corpus)
                    if resolver.sectionExists(path: monthdayPath, section: "Lectio1") { path = monthdayPath }
                }
                return resolver.resolve(path: path, section: "Lectio1").range(of: #"!.*? 1:1-"#, options: .regularExpression) != nil
            }(),
            commemoratio: commemoratio,
            commemoratioRank: commemoratio.map { resolver.resolveRank(path: $0) } ?? "",
            commemoratio2: commemorated.count > 1 ? commemorated[1] : nil,
            comrank: comrank
        )
    }

    // MARK: - Invitatorium

    /// `invitatorium` (`specmatins.pl:26-148`): Psalm 94 with the day's antiphon, whole
    /// (`$ant`) and halved (`$ant2`, after the `*`).
    func assembleInvitatorium(
        matins: MatinsDay, resolver: SectionResolver, macroContext: MacroContext, englishResolver: SectionResolver?
    ) -> Section? {
        let special = "Psalterium/Special/Matutinum Special"
        var season = Self.tempora(
            editio: context.editio, caller: "Invitatorium", weekName: matins.weekName, dayOfWeek: matins.dayOfWeek, day: macroContext.officeDay,
            officeTitle: matins.winner.winningRank.title
        )
        if matins.weekName.range(of: "^Adv[34]$", options: .regularExpression) != nil { season = "Adv3" }
        let name = season.isEmpty ? "Invit" : "Invit \(season)"
        var index = name == "Invit" ? matins.dayOfWeek : 0
        if index == 0, name == "Invit" {
            let monthday = Computus.monthday(
                day: matins.day, month: matins.month, year: matins.year, tomorrow: false, modernStyle: context.editio == .e1962
            ) ?? ""
            if matins.month < 4 || monthday.range(of: #"^1[0-9][0-9]\-"#, options: .regularExpression) != nil { index = 7 }
        }
        let proper = proprium("Invit", flag: true, winner: matins.winner, resolver: resolver, weekName: matins.weekName)

        // The English office's own `[Invit]` wins, as DO reads it from the English winner
        // (`%winner2`): St Jane Frances's, St Raphael's.
        let englishProper = englishResolver.flatMap {
            proprium("Invit", flag: true, winner: matins.winner, resolver: $0, weekName: matins.weekName)
        }
        func antiphon(_ resolver: SectionResolver, english: Bool) -> String {
            var text: String
            let proper = english ? (englishProper ?? proper) : proper
            let office = matins.office
            // `specmatins.pl:55-62`: on Eastertide weekdays the Dominican invitatory is
            // "Allelúia, allelúia, * Allelúia".
            if resolver.context.rite == .dominicanus, matins.dayOfWeek > 0, office.contains("Pasc"),
                office.range(of: "Pasc[07]|Pasc5-4", options: .regularExpression) == nil
            {
                let duplex = resolver.resolve(path: SectionResolver.prayersPath, section: "Alleluia Duplex").split(separator: "\n").first.map(String.init) ?? ""
                return duplex.replacingOccurrences(of: #"(\S+), (\S+)\."#, with: "$1, $2, * $1", options: .regularExpression)
            } else if let proper, resolver.sectionExists(path: proper.path, section: proper.section) {
                text = resolver.resolve(path: proper.path, section: proper.section).split(separator: "\n").first.map(String.init) ?? ""
            } else {
                let lines = resolver.resolve(path: special, section: name).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                text = index < lines.count ? lines[index] : ""
            }
            if let equals = text.range(of: #"^.*?=\s*"#, options: .regularExpression) { text.removeSubrange(equals) }
            text = text.trimmingCharacters(in: .whitespaces)
            text = Self.applyingSeasonalAlleluia(to: text, weekName: matins.weekName, isFirstVespers: false, english: english, season: matins.seasonWeekName)
            // With no `[Name]` of its own, DO names the commemorated saints (Bl. Jane of Aza's
            // invitatory, "sancæ Cyríaci, Largi et Smarágdi", 8 August 2025); the Common's
            // "N." is kept instead, as in the Lauds versicle (`docs/rubrics-op1962.md` §8).
            var named = matins.office
            // (A votive Commune is its own winner to DO, and keeps its "N.".)
            if !SectionResolver.correctsDOErrors, resolver.context.rite == .dominicanus, text.contains("N."), !Officium.isVotiveCommune(named),
                !resolver.sectionExists(path: named, section: "Name"),
                let commemorated = Commemorations(corpus: corpus, context: context, calendar: calendar)
                    .laudsCommemorations(day: matins.day, month: matins.month, year: matins.year).first?.path
            {
                named = commemorated
            }
            return substituteName(in: text, office: named, resolver: resolver, isAntiphon: true)
        }

        let invitPath = "Psalterium/Invitatorium"
        func lines(_ resolver: SectionResolver, english: Bool) -> [String]? {
            guard let body = resolver.unresolvedBody(path: invitPath, section: RawSectionParser.wholeFileSectionName) else { return nil }
            let ant = antiphon(resolver, english: english)
            guard !ant.isEmpty else { return nil }
            let half = ant.components(separatedBy: "*").dropFirst().joined(separator: "*").trimmingCharacters(in: .whitespaces)
            // The raw file, as DO reads it (`do_read`): its `$ant`/`$ant2` placeholders are
            // filled here, not expanded as prayers.
            var text = body.joined(separator: "\n")
            let rule = matins.rule
            func has(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
            // The Dominican Sundays take the shortened form too (`:101`).
            if has(rule, "Invit2") || (resolver.context.rite == .dominicanus && matins.dayOfWeek == 0 && !has(rule, "Invit5")) {
                if let range = text.range(of: #"(?m) \*.*$"#, options: .regularExpression) {
                    text.replaceSubrange(range, with: " ")
                }
            } else if has(matins.weekName, "Quad[56]"), matins.office.hasPrefix("Tempora"), !has(rule, "Gloria responsory|Invit6"),
                resolver.context.rite != .dominicanus
            {
                text = text.replacingOccurrences(of: "&Gloria", with: "&Gloria2")
                if let range = text.range(of: #"(?m)^(v\.)\s*.* \^ (.)"#, options: .regularExpression) {
                    let match = String(text[range])
                    let first = match.last.map { String($0).uppercased() } ?? ""
                    text.replaceSubrange(range, with: "v. " + first)
                }
                if let range = text.range(of: #"\$ant2\s*(?=\$)"#, options: .regularExpression) { text.removeSubrange(range) }
            } else if proper == nil, matins.dayOfWeek == 1,
                has(matins.weekName, "(Epi|Pent|Quadp)")
            {
                if let range = text.range(of: #"(?m)^(v\.)\s*.* \+ (.)"#, options: .regularExpression) {
                    let match = String(text[range])
                    let first = match.last.map { String($0).uppercased() } ?? ""
                    text.replaceSubrange(range, with: "v. " + first)
                }
            } else if has(rule, "Invit5") {
                // `:122-127`: the verse the antiphon already says is left out (*Quóniam Deus
                // magnus Dóminus*, the Dominican second Sunday of Lent).
                if let range = text.range(of: #"(?m)^(v\.)\s*.* = (.)"#, options: .regularExpression) {
                    let match = String(text[range])
                    let first = match.last.map { String($0).uppercased() } ?? ""
                    text.replaceSubrange(range, with: "v. " + first)
                }
            }
            text = text.replacingOccurrences(of: #"[+*^=_] "#, with: "", options: .regularExpression)
            var output: [String] = []
            for raw in text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
                let line = raw.trimmingCharacters(in: .whitespaces)
                if line == "$ant2" {
                    output.append("Ant. \(half)")
                } else if line == "$ant" {
                    output.append("Ant. \(ant)")
                } else if line.hasPrefix("&Gloria") {
                    output.append(contentsOf: gloriaLines(String(line.dropFirst()), matins: matins, resolver: resolver))
                } else if line.hasPrefix("&") {
                    let name = String(line.dropFirst())
                    let resolved = ScriptMacros.resolve(name, context: macroContext, resolver: resolver, isEnglish: english)
                        ?? resolver.expandMacroLine("$" + name.replacingOccurrences(of: "_", with: " "))
                    output.append(contentsOf: resolved.split(separator: "\n").map(String.init))
                } else if !line.isEmpty {
                    output.append(line)
                }
            }
            return output
        }
        guard let latin = lines(resolver, english: false) else { return nil }
        let english = englishResolver.flatMap { lines($0, english: true) }
        return Section(kind: .invitatorium, units: Self.matinsUnits(latin, english: english))
    }

    /// Lines as DO's Matins shows them: `Ant.` lines as antiphons, `v.` strophes as prose,
    /// `V.`/`R.` pairs, `*` verses (the Gloria), `!` rubrics, `/:…:/` inline small print
    /// kept as words.
    static func matinsUnits(_ latin: [String], english: [String]?) -> [Unit] {
        func split(_ lines: [String]) -> [[String]] {
            // One unit per line, except a V. followed by its R. (paired by unitsFromLines).
            lines.map { [$0] }
        }
        let englishPaired = english?.count == latin.count ? english : nil
        var units: [Unit] = []
        var index = 0
        while index < latin.count {
            let line = latin[index]
            let englishLine = englishPaired?[index]
            if line.hasPrefix("Ant.") {
                units.append(.antiphon(
                    DOMarkers.stripLineLabel(line).replacingOccurrences(of: "/:", with: "").replacingOccurrences(of: ":/", with: ""),
                    english: englishLine.map(DOMarkers.stripLineLabel)
                ))
                index += 1
            } else if line.hasPrefix("v. ") {
                let text = String(line.dropFirst(3)).replacingOccurrences(of: "/:", with: "").replacingOccurrences(of: ":/", with: "")
                let englishText = englishLine.map { $0.hasPrefix("v. ") ? String($0.dropFirst(3)) : $0 }
                    .map { $0.replacingOccurrences(of: "/:", with: "").replacingOccurrences(of: ":/", with: "") }
                units.append(.prose(text, english: englishText))
                index += 1
            } else if line.hasPrefix("V."), index + 1 < latin.count, latin[index + 1].hasPrefix("R.") {
                units.append(contentsOf: unitsFromLines([line, latin[index + 1]], english: englishPaired.map { [$0[index], $0[index + 1]] }))
                index += 2
            } else {
                units.append(contentsOf: unitsFromLines([line], english: englishLine.map { [$0] }))
                index += 1
            }
        }
        return units
    }

    // MARK: - Hymnus

    /// `hymnusmatutinum` (`specmatins.pl:152-203`): the office's own `[Hymnus Matutinum]`
    /// (`Hymnus1` for the Commons of Confessors under 1960, `checkmtv`), else the psalter's
    /// for the season or the day.
    func assembleMatinsHymn(
        matins: MatinsDay, resolver: SectionResolver, macroContext: MacroContext, englishResolver: SectionResolver?
    ) -> Section? {
        let special = "Psalterium/Special/Matutinum Special"
        var name = "Hymnus"
        if !resolver.sectionExists(path: matins.office, section: "Hymnus Matutinum"),
            matins.rule.range(of: "C[45]", options: .regularExpression) != nil,
            // `checkmtv`'s version-name test: not the Dominican "1962" without `;mtv`.
            (resolver.context.rite != .dominicanus && context.editio == .e1962)
                || matins.rule.range(of: ";mtv", options: .caseInsensitive) != nil
        {
            name += "1"
        }
        var location = proprium("\(name) Matutinum", flag: true, winner: matins.winner, resolver: resolver, weekName: matins.weekName)
        if location == nil {
            let season = Self.tempora(
                editio: context.editio, caller: "Hymnus matutinum", weekName: matins.weekName, dayOfWeek: matins.dayOfWeek, day: macroContext.officeDay,
                officeTitle: matins.winner.winningRank.title
            )
            var section = season.isEmpty ? "Day\(matins.dayOfWeek) Hymnus" : "Hymnus \(season)"
            // `specmatins.pl:182-191`: every Dominican weekday takes Sunday's hymn, and never its
            // winter form.
            let dominican = resolver.context.rite == .dominicanus
            if dominican, section.range(of: "^Day[1-6] Hymnus$", options: .regularExpression) != nil { section = "Day0 Hymnus" }
            if section == "Day0 Hymnus", !dominican {
                let monthday = Computus.monthday(
                day: matins.day, month: matins.month, year: matins.year, tomorrow: false, modernStyle: context.editio == .e1962
            ) ?? ""
                if matins.month < 4 || monthday.range(of: #"^1[0-9][0-9]\-"#, options: .regularExpression) != nil { section += "1" }
            }
            location = (special, section)
        }
        guard let location, resolver.sectionExists(path: location.path, section: location.section) else { return nil }
        var texts = bothTexts(path: location.path, section: location.section, resolver: resolver, englishResolver: englishResolver)
        // `specmatins.pl:161-174`, before 1955: the first Vespers hymn lost to concurrence is
        // said at Matins, whole (`hymnshift`, `hymnshiftmerge`) or before the Matins hymn in
        // place of its own last stanza (`hymnmerge`: St Venantius, 18 May 2026).
        if context.editio == .e1954, location.section == "\(name) Matutinum",
            let shift = calendar.hymnTransfer(day: matins.day, month: matins.month, year: matins.year),
            let vespers = proprium("\(name) Vespera", flag: true, winner: matins.winner, resolver: resolver, weekName: matins.weekName),
            resolver.sectionExists(path: vespers.path, section: vespers.section)
        {
            let first = bothTexts(path: vespers.path, section: vespers.section, resolver: resolver, englishResolver: englishResolver)
            func merged(_ vespersHymn: String, _ matinsHymn: String) -> String {
                let own = matinsHymn.replacingOccurrences(of: Self.joinedHymnMarker, with: "", options: .regularExpression)
                guard let last = vespersHymn.range(of: "_", options: .backwards) else { return vespersHymn }
                return String(vespersHymn[..<last.lowerBound]) + "_\n" + own
            }
            if shift == 2 || shift == 3 {
                texts = first
            } else if shift == 1 {
                texts.latin = merged(first.latin, texts.latin)
                if let english = texts.english, let firstEnglish = first.english { texts.english = merged(firstEnglish, english) }
            }
        }
        texts.latin = withDoxology(texts.latin, office: matins.office, rule: matins.rule, macroContext: macroContext, resolver: resolver)
        if let englishResolver {
            texts.english = texts.english.map { withDoxology($0, office: matins.office, rule: matins.rule, macroContext: macroContext, resolver: englishResolver) }
        }
        func stanzas(_ text: String) -> [String] { Self.hymnStanzas(text.replacingOccurrences(of: #"\*\s*"#, with: "", options: .regularExpression)) }
        return Section(kind: .hymnus, units: hymnUnits(
            latin: stanzas(texts.latin), english: texts.english.map(stanzas), path: location.path, section: location.section,
            resolver: resolver, englishResolver: englishResolver
        ))
    }

    // MARK: - Psalmi cum lectionibus

    /// `psalmi_matutinum` (`specmatins.pl:236-465`): three nocturns on nine-lesson days,
    /// else one; each with its psalms (`nocturn`) and lessons (`lectiones`). The *Te Deum*
    /// follows as its own section when said, and `trailing` (the skeleton's
    /// `$rubrica Matutinum`) closes the hour's lessons.
    func assembleMatinsPsalmi(
        matins: MatinsDay, resolver: SectionResolver, macroContext: MacroContext, englishResolver: SectionResolver?,
        trailing: [String], englishTrailing: [String]?
    ) -> [Section] {
        let psalterPath = "Psalterium/Psalmi/Psalmi matutinum"
        func lines(_ path: String, _ section: String, _ resolver: SectionResolver) -> [String] {
            resolver.resolve(path: path, section: section).split(separator: "\n").map(String.init)
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        }
        func has(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        let dayOfWeek = matins.dayOfWeek
        let season = Self.tempora(
            editio: context.editio, caller: "Psalmi Matutinum", weekName: matins.weekName, dayOfWeek: dayOfWeek, day: macroContext.officeDay,
            officeTitle: matins.winner.winningRank.title
        )
        let properAnt = proprium("Ant Matutinum", flag: false, winner: matins.winner, resolver: resolver, weekName: matins.weekName)

        func psalmLines(_ resolver: SectionResolver, english: Bool) -> [String] {
            var psalmi = lines(psalterPath, "Day\(dayOfWeek)", resolver)
            if dayOfWeek == 0, matins.weekName.hasPrefix("Adv") {
                psalmi = lines(psalterPath, "Adv 0 Ant Matutinum", resolver)
            }
            if laudesScheme(winner: matins.winner, macroContext: macroContext) == 2, dayOfWeek == 3, !has(matins.office, "12-24") {
                psalmi = lines(psalterPath, "Day31", resolver)
            }
            func setVersum(_ key: String, at first: Int) {
                let versum = lines(psalterPath, key, resolver)
                guard versum.count >= 2, psalmi.count > first + 1 else { return }
                psalmi[first] = versum[0]
                psalmi[first + 1] = versum[1]
            }
            if !season.isEmpty, matins.office.hasPrefix("Tempora") || season == "Nat" || season == "Epi" {
                if dayOfWeek == 0 {
                    for i in 1...3 { setVersum("\(season) \(i) Versum", at: (i - 1) * 5 + 3) }
                    // `:271`, 1960 only: the Dominican Sunday keeps the third nocturn's.
                    if psalmi.count > 14, context.rite != .dominicanus, context.editio == .e1962 { (psalmi[13], psalmi[14]) = (psalmi[3], psalmi[4]) }
                } else {
                    var i = dayOfWeek
                    if i > 3 { i -= 3 }
                    setVersum("\(season) \(i) Versum", at: 13)
                }
            }
            // `getantmatutinum` (`:1820-1864`): the office's own antiphons, filled out with its
            // nocturns' versicles when shorter than the 15 lines of a nine-lesson Matins.
            if let properAnt, resolver.sectionExists(path: properAnt.path, section: properAnt.section) {
                var proper = lines(properAnt.path, properAnt.section, resolver)
                if proper.count < 15 {
                    var built: [String] = []
                    for nocturn in 1...3 {
                        let take = min(3, proper.count)
                        built.append(contentsOf: proper.prefix(take))
                        proper.removeFirst(take)
                        // `getproprium`: a Commune file without the first nocturn's versicle
                        // gives its `[Versum 1]` (`specials.pl:465-469`).
                        if let versum = proprium(
                            "Nocturn \(nocturn) Versum", flag: true, winner: matins.winner, resolver: resolver, weekName: matins.weekName,
                            substitute: nocturn == 1 ? "Versum 1" : nil
                        ) {
                            built.append(contentsOf: lines(versum.path, versum.section, resolver))
                        }
                    }
                    psalmi = built
                } else {
                    psalmi = proper
                }
            }
            if has(matins.weekName, "Pasc[1-6]") {
                psalmi = paschalMatinsAntiphons(psalmi, matins: matins, proper: properAnt != nil, resolver: resolver)
            }
            if let match = matins.rule.firstMatch(of: /(?i)Ant Matutinum ([0-9]+) special/), let ind = Int(match.1),
                resolver.sectionExists(path: matins.office, section: "Ant Matutinum \(ind)")
            {
                let special = resolver.resolve(path: matins.office, section: "Ant Matutinum \(ind)").trimmingCharacters(in: .whitespacesAndNewlines)
                let target = ind == 12 && matins.paschal ? 10 : ind
                if target < psalmi.count, let range = psalmi[target].range(of: "^.*?;;", options: .regularExpression) {
                    psalmi[target].replaceSubrange(range, with: "\(special);;")
                }
            }
            return psalmi
        }

        var latin = psalmLines(resolver, english: false)
        var english = englishResolver.map { psalmLines($0, english: true) }

        let nineLessons = has(matins.rule, "9 lectio") && matins.lessonType == .defaultType && matins.rank >= 2
        var sections: [Section] = []
        var psalmNumber = 0
        if nineLessons {
            if properAnt == nil || !resolver.sectionExists(path: matins.office, section: "Ant Matutinum") {
                if (season == "Pasch" || season == "Asc"), matins.rank < 5,
                    !has(matins.winner.winningRank.title, "(?:in|post).*octava.*Ascensio")
                {
                    let key = has(matins.dayname1, "Dominica") ? "Dominica" : "Feria"
                    func applySpec(_ psalmi: inout [String], _ resolver: SectionResolver) {
                        let spec = lines(psalterPath, "Pasch Ant \(key)", resolver)
                        for i in [3, 4, 8, 9, 13, 14] where i < spec.count && i < psalmi.count { psalmi[i] = spec[i] }
                    }
                    applySpec(&latin, resolver)
                    if var eng = english, let englishResolver { applySpec(&eng, englishResolver); english = eng }
                } else if matins.office.hasPrefix("Tempora"), ["Adv", "Quad", "Pasch"].contains(season) {
                    func applyVersum(_ psalmi: inout [String], _ resolver: SectionResolver) {
                        for i in 1...3 {
                            let versum = lines(psalterPath, "\(season) \(i) Versum", resolver)
                            let first = (i - 1) * 5 + 3
                            if versum.count >= 2, psalmi.count > first + 1 { psalmi[first] = versum[0]; psalmi[first + 1] = versum[1] }
                        }
                    }
                    applyVersum(&latin, resolver)
                    if var eng = english, let englishResolver { applyVersum(&eng, englishResolver); english = eng }
                }
            }
            for nocturn in 1...3 {
                let indices = Array(((nocturn - 1) * 5)..<(nocturn * 5))
                var units = nocturnUnits(
                    latin: latin, english: english, psalmIndices: Array(indices.prefix(3)), versumLatin: indices.suffix(2).compactMap { $0 < latin.count ? latin[$0] : nil },
                    versumEnglish: english.map { eng in indices.suffix(2).compactMap { $0 < eng.count ? eng[$0] : nil } },
                    matins: matins, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver, psalmNumber: &psalmNumber
                )
                units.append(contentsOf: lessonUnits(nocturn: nocturn, matins: matins, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver))
                let kind: Section.Kind = nocturn == 1 ? .nocturnusI : nocturn == 2 ? .nocturnusII : .nocturnusIII
                sections.append(Section(kind: kind, units: units))
            }
        } else {
            // The single nocturn (`:368-464`).
            let vn = Self.dayOfWeek2i(dayOfWeek)
            var versLatin: [String] = []
            var versEnglish: [String]?
            if has(matins.weekName, "Pasc[1-6]") {
                let location: (String, String) = season == "Asc" ? ("Tempora/Pasc5-4", "Nocturn \(vn) Versum") : (psalterPath, "Pasch \(vn) Versum")
                versLatin = lines(location.0, location.1, resolver)
                versEnglish = englishResolver.map { lines(location.0, location.1, $0) }
            }
            if versLatin.isEmpty {
                versLatin = [13, 14].compactMap { $0 < latin.count ? latin[$0] : nil }
                versEnglish = english.map { eng in [13, 14].compactMap { $0 < eng.count ? eng[$0] : nil } }
            }
            var psalmIndices = [0, 1, 2]
            if latin.count > 9 { psalmIndices.append(contentsOf: [5, 6, 7, 10, 11, 12]) }
            // The Dominican weekday in Paschaltide (`:381-389`, "rubrics at page 455 1962
            // Breviary"): one of the day's three nocturns, by the week (the first, second,
            // third, then again), under the first psalm's antiphon.
            // An office's own antiphons of only one nocturn (St Catherine of Siena, 30 April
            // 2026): DO's slice of the week's nocturn runs past their end and shows the first
            // antiphon alone, without psalms; the nocturn the data has is said instead
            // (`docs/rubrics-op1962.md` §8).
            if context.rite == .dominicanus, dayOfWeek != 0, !matins.office.contains("Pasc5-4"),
                let week = matins.weekName.firstMatch(of: /^Pasc([1-6])/).flatMap({ Int($0.1) }),
                !(5 * ((week > 3 ? week - 3 : week) - 1) + 2 >= latin.count && SectionResolver.correctsDOErrors)
            {
                let start = 5 * ((week > 3 ? week - 3 : week) - 1)
                func withAntiphon(_ lines: [String]?) -> [String]? {
                    guard var lines, start + 2 < lines.count, start > 0 else { return lines }
                    let antiphon = lines[0].components(separatedBy: ";;").first ?? ""
                    let psalm = lines[start].components(separatedBy: ";;").dropFirst().joined(separator: ";;")
                    lines[start] = antiphon + ";;" + psalm
                    return lines
                }
                if start + 2 >= latin.count, let antiphon = latin.first?.components(separatedBy: ";;").first {
                    // DO's slice past the list's end (above): the first antiphon alone.
                    latin = [antiphon + ";;"]
                    english = english.map { [($0.first?.components(separatedBy: ";;").first ?? "") + ";;"] }
                    psalmIndices = [0]
                } else {
                    latin = withAntiphon(latin) ?? latin
                    english = withAntiphon(english)
                    psalmIndices = [start, start + 1, start + 2]
                }
            }
            if matins.month == 12, matins.day == 24 {
                versLatin = lines(psalterPath, "Nat24 Versum", resolver)
                versEnglish = englishResolver.map { lines(psalterPath, "Nat24 Versum", $0) }
            }
            if has(matins.weekName, "Pasc[07]") {
                versLatin = [3, 4].compactMap { $0 < latin.count ? latin[$0] : nil }
                versEnglish = english.map { eng in [3, 4].compactMap { $0 < eng.count ? eng[$0] : nil } }
            }
            // `Votive nocturn` (`:446-453`), the Little Office: the three psalms of the
            // weekday's nocturn (Monday and Thursday the first, Tuesday and Friday the
            // second, Wednesday and Saturday the third, Sunday the first).
            if has(matins.rule, "votive nocturn") {
                let first = (vn - 1) * 5
                psalmIndices = [first, first + 1, first + 2]
            }
            // `nocturn` (`:223-228`) takes its versicle from the last two selected lines when
            // there is none of its own: a proper `[Ant Matutinum]` of one antiphon and its
            // versicle (the Dominican Pentecost octave, `TemporaOP/Pasc7-2`).
            if versLatin.isEmpty, psalmIndices.count > 2 {
                let tail = Array(psalmIndices.suffix(2))
                versLatin = tail.map { $0 < latin.count ? latin[$0] : "" }
                versEnglish = english.map { eng in tail.map { $0 < eng.count ? eng[$0] : "" } }
                psalmIndices.removeLast(2)
            }
            var units = nocturnUnits(
                latin: latin, english: english, psalmIndices: psalmIndices, versumLatin: versLatin, versumEnglish: versEnglish,
                matins: matins, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver, psalmNumber: &psalmNumber
            )
            units.append(contentsOf: lessonUnits(nocturn: 0, matins: matins, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver))
            sections.append(Section(kind: .adNocturnum, units: units))
        }

        // The *Te Deum* after the last lesson (`lectio`, `:1373`).
        let last = nineLessons ? 9 : 3
        if teDeumRequired(lesson: last, matins: matins) {
            let latinTeDeum = resolver.resolve(path: SectionResolver.prayersPath, section: "Te Deum")
            let englishTeDeum = englishResolver.flatMap { eng in
                eng.sectionExists(path: SectionResolver.prayersPath, section: "Te Deum") ? eng.resolve(path: SectionResolver.prayersPath, section: "Te Deum") : nil
            }
            sections.append(Section(kind: .teDeum, units: Self.teDeumUnits(latinTeDeum, english: englishTeDeum)))
        }
        if !trailing.isEmpty, !sections.isEmpty {
            sections[sections.count - 1].units.append(contentsOf: Self.unitsFromLines(trailing, english: englishTrailing))
        }
        return sections
    }

    /// The *Te Deum*'s lines: each `*` line a verse, the others (the last lines have no
    /// `*`) plain, `/:(Fit reverentia):/` kept as words, as DO shows it.
    static func teDeumUnits(_ latin: String, english: String?) -> [Unit] {
        func lines(_ text: String) -> [String] {
            text.split(separator: "\n").map { line in
                var text = String(line).trimmingCharacters(in: .whitespaces)
                if text.hasPrefix("v. ") { text = String(text.dropFirst(3)) }
                // A direction before the verse's words, `/:(Fit reverentia):/` or the
                // English `/:bow head:/`, is an inline rubric (Beta 4).
                if let match = text.firstMatch(of: /^\/:(.+?):\/\s+(\S.*)$/), !match.2.hasPrefix("~") {
                    text = "\(InlineRubrics.start)\(match.1)\(InlineRubrics.end) \(match.2)"
                }
                return text
            }.filter { !$0.isEmpty }
        }
        return unitsFromLines(lines(latin), english: english.map(lines))
    }

    /// `dayofweek2i` (`:467-472`).
    static func dayOfWeek2i(_ dayOfWeek: Int) -> Int {
        var i = dayOfWeek == 0 ? 1 : dayOfWeek
        if i > 3 { i -= 3 }
        return i
    }

    /// `ant_matutinum_paschal` (`:1562-1609`).
    func paschalMatinsAntiphons(_ input: [String], matins: MatinsDay, proper: Bool, resolver: SectionResolver) -> [String] {
        var psalmi = input
        func has(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        func stripAntiphon(_ line: String) -> String {
            guard let range = line.range(of: "^.*?(?=;;)", options: .regularExpression) else { return line }
            return line.replacingCharacters(in: range, with: "")
        }
        func keepSingle(_ line: String) -> String {
            guard let range = line.range(of: "^.*;;", options: .regularExpression) else { return line }
            return line.replacingCharacters(in: range, with: ";;")
        }
        let alleluia = alleluiaAntiphon(resolver: resolver)
        let is1954 = context.editio == .e1954
        if matins.dayOfWeek != 0 || (matins.weekName.hasPrefix("Pasc6") && !is1954) {
            if !proper || matins.office.contains("/C10") {
                psalmi = psalmi.map(stripAntiphon)
                if !psalmi.isEmpty { psalmi[0] = alleluia + psalmi[0] }
                if matins.dayOfWeek != 0, has(matins.rule, "9 lectio"), (is1954 || matins.rank > 3), matins.rank >= 2 {
                    for i in [5, 10] where i < psalmi.count { psalmi[i] = alleluia + psalmi[i] }
                }
            } else if !matins.office.hasPrefix("Tempora") {
                for i in 0...3 {
                    for j in [i * 5 + 1, i * 5 + 2] where j < psalmi.count { psalmi[j] = keepSingle(psalmi[j]) }
                }
            }
        } else if has(matins.weekName, "Pasc[1-5]"), has(matins.dayname1, "Dominica"), context.rite != .dominicanus {
            let sunday = resolver.resolve(path: "Psalterium/Psalmi/Psalmi matutinum", section: "Pasch0").split(separator: "\n").map(String.init)
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            for i in psalmi.indices where i < sunday.count {
                if let range = psalmi[i].range(of: "^.*;;", options: .regularExpression) {
                    psalmi[i].replaceSubrange(range, with: sunday[i])
                }
            }
            // One nocturn under one antiphon is 1960's (`$version =~ /196/`): before 1955
            // each nocturn has its own (Low Sunday, 12 April 2026).
            if !is1954 { for i in psalmi.indices.dropFirst() { psalmi[i] = keepSingle(psalmi[i]) } }
        }
        return psalmi
    }

    /// `nocturn` (`:205-234`) and `antetpsalm` (`psalmi.pl:661-707`): each antiphon whole
    /// before its psalms and without its asterisk after them, then the versicle.
    func nocturnUnits(
        latin: [String], english: [String]?, psalmIndices: [Int], versumLatin: [String], versumEnglish: [String]?,
        matins: MatinsDay, resolver: SectionResolver, macroContext: MacroContext, englishResolver: SectionResolver?,
        psalmNumber: inout Int
    ) -> [Unit] {
        func entry(_ line: String, english: Bool) -> (antiphon: String, psalms: [String]) {
            let parts = line.components(separatedBy: ";;")
            var antiphon = parts[0].trimmingCharacters(in: .whitespaces)
            let psalms = parts.count > 1 ? parts[1] : ""
            if !antiphon.isEmpty {
                antiphon = Self.applyingSeasonalAlleluia(to: antiphon, weekName: matins.weekName, isFirstVespers: false, english: english, season: matins.seasonWeekName)
                antiphon = substituteName(in: antiphon, office: matins.office, resolver: english ? (englishResolver ?? resolver) : resolver, isAntiphon: true)
            }
            let list = psalms.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return (antiphon, list)
        }
        var units: [Unit] = []
        let doubled = antiphonsDoubled(hour: .matutinum, winner: matins.winner, rule: matins.rule)
        var open: (latin: String, english: String?)?
        for index in psalmIndices where index < latin.count {
            let latinEntry = entry(latin[index], english: false)
            let englishEntry = english.flatMap { index < $0.count ? entry($0[index], english: true) : nil }
            let englishAntiphon = englishEntry.flatMap { $0.antiphon.isEmpty ? nil : $0.antiphon }
            if latinEntry.antiphon == "_" {
                // DO's empty antiphon ("Ant. .", a `_` where DO's data means an antiphon,
                // `docs/rubrics-op1962.md` §8): the last one closes, none is shown.
                if let open { units.append(.antiphon(Self.closingAntiphon(open.latin), english: open.english.map(Self.closingAntiphon))) }
                open = nil
            } else if !latinEntry.antiphon.isEmpty {
                if let open { units.append(.antiphon(Self.closingAntiphon(open.latin), english: open.english.map(Self.closingAntiphon))) }
                units.append(.antiphon(
                    doubled ? latinEntry.antiphon : Self.antiphonIncipit(latinEntry.antiphon),
                    english: doubled ? englishAntiphon : englishAntiphon.map(Self.antiphonIncipit)
                ))
                open = (latinEntry.antiphon, englishAntiphon)
            }
            for (offset, psalm) in latinEntry.psalms.enumerated() {
                psalmNumber += 1
                // DO reads the English column's psalms from the English file's own list
                // (`columnsel`). Where that list differs, DO's English is wrong (Psalm 8 for
                // 6 at the Patronage of St Joseph, 22 April 2026): the audit reproduces it,
                // the app keeps the Latin's psalm.
                var englishNumber: String?
                if context.editio == .e1954, !SectionResolver.correctsDOErrors, let list = englishEntry?.psalms, offset < list.count, list[offset] != psalm {
                    englishNumber = list[offset]
                }
                let (title, content) = psalmUnits(
                    number: psalm, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver, englishNumber: englishNumber
                )
                var psalmContent = content
                // `horasscripts.pl:664`: Psalm 94 as a nocturn psalm (Epiphany) repeats its
                // antiphon at each `$ant` of the file.
                if psalm == "94" {
                    psalmContent = psalmContent.map { unit in
                        guard String(describing: unit).contains(":ant is missing!") else { return unit }
                        return .antiphon(open?.latin ?? latinEntry.antiphon, english: open?.english ?? englishAntiphon)
                    }
                }
                if offset < latinEntry.psalms.count - 1 {
                    let gloria = gloriaUnits(resolver: resolver, macroContext: macroContext, englishResolver: englishResolver)
                    psalmContent = Array(psalmContent.dropLast(gloria.count))
                }
                if offset == 0, !latinEntry.antiphon.isEmpty {
                    let openingLatin = doubled ? latinEntry.antiphon : Self.antiphonIncipit(latinEntry.antiphon)
                    let openingEnglish = doubled ? englishAntiphon : englishAntiphon.map(Self.antiphonIncipit)
                    let (tagged, latinMatched, englishMatched) = Self.applyingAntiphonDagger(
                        antiphon: openingLatin, englishAntiphon: openingEnglish, psalmContent: psalmContent
                    )
                    psalmContent = tagged
                    if latinMatched || englishMatched {
                        units[units.count - 1] = .antiphon(
                            latinMatched ? "\(openingLatin) ‡" : openingLatin,
                            english: englishMatched ? openingEnglish.map { "\($0) ‡" } : openingEnglish
                        )
                    }
                }
                units.append(.psalmTitle(Self.numberedPsalmTitle(title, psalmNumber)))
                units.append(contentsOf: psalmContent)
            }
        }
        if let open { units.append(.antiphon(Self.closingAntiphon(open.latin), english: open.english.map(Self.closingAntiphon))) }
        // The versicle, one alleluia in Paschaltide.
        func versum(_ lines: [String], english: Bool) -> [String] {
            lines.map { line in
                let line = Self.processingInlineAlleluias(line, paschal: matins.paschal)
                return matins.paschal ? Self.ensuringSingleAlleluia(line, alleluia: english ? "Alleluia" : "Allelúia") : line
            }
        }
        if versumLatin.count >= 2 {
            units.append(contentsOf: Self.unitsFromLines(
                versum(Array(versumLatin.prefix(2)), english: false), english: versumEnglish.flatMap { $0.count >= 2 ? versum(Array($0.prefix(2)), english: true) : nil }
            ))
        }
        return units
    }

    // MARK: - Lessons

    /// `lectiones` (`:659-699`) with `get_absolutio_et_benedictiones` (`:492-657`): the
    /// *Pater noster*, the absolution, and before each lesson *Iube, Dómine* and its
    /// blessing; then the lesson with its responsory (`lectio`).
    func lessonUnits(nocturn: Int, matins: MatinsDay, resolver: SectionResolver, macroContext: MacroContext, englishResolver: SectionResolver?) -> [Unit] {
        func has(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        let rule = matins.rule
        let limit = has(rule, "Limit.*?Benedictio")
        var units: [Unit] = []
        let latinBlessings = absolutioEtBenedictiones(nocturn: nocturn, matins: matins, resolver: resolver)
        let englishBlessings = englishResolver.map { absolutioEtBenedictiones(nocturn: nocturn, matins: matins, resolver: $0) }

        func expanded(_ lines: [String], _ resolver: SectionResolver) -> [String] {
            lines.flatMap { resolver.expandMacroLine($0).split(separator: "\n").map(String.init) }
        }
        if !limit {
            if !has(rule, "sine absolutio") {
                let latin = expanded(["$rubrica Pater secreto", "$Pater noster Et"], resolver)
                let english = englishResolver.map { expanded(["$rubrica Pater secreto", "$Pater noster Et"], $0) }
                units.append(contentsOf: Self.pairedLines(latin, english))
                // `:669`: no absolution in the Dominican office.
                if let absolution = latinBlessings.first, resolver.context.rite != .dominicanus {
                    units.append(.versicleResponse(
                        versicle: absolution, response: amen(resolver), versicleEnglish: englishBlessings?.first,
                        responseEnglish: englishResolver.map { amen($0) }
                    ))
                }
            }
        } else {
            let latin = expanded(["$Pater totum secreto"], resolver)
            let english = englishResolver.map { expanded(["$Pater totum secreto"], $0) }
            units.append(contentsOf: Self.pairedLines(latin, english))
        }

        let perNocturn = has(rule, "Lectio brevis") ? 1 : 3
        let number = max(nocturn, 1)
        for i in 1...perNocturn {
            let lesson = (number - 1) * perNocturn + i
            if !limit {
                let jube = expanded(["$Jube domne"], resolver).map(DOMarkers.stripLineLabel).filter { !$0.isEmpty }
                let jubeEnglish = englishResolver.map { expanded(["$Jube domne"], $0).map(DOMarkers.stripLineLabel).filter { !$0.isEmpty } }
                // Under 1954 the macro opens with the rubric `$rubrica Jube` ("Extra Chorum…",
                // `Prayers.txt` `[Jube domne]`), which DO's English doesn't have.
                if jube.count > 1 { units.append(contentsOf: Self.unitsFromLines(Array(jube.dropLast()))) }
                if let last = jube.last { units.append(.prose(last, english: jubeEnglish?.last)) }
                if i < latinBlessings.count {
                    units.append(.versicleResponse(
                        versicle: latinBlessings[i], response: amen(resolver),
                        versicleEnglish: englishBlessings.flatMap { i < $0.count ? $0[i] : nil }, responseEnglish: englishResolver.map { amen($0) }
                    ))
                }
            }
            units.append(contentsOf: lectioUnits(lesson, matins: matins, resolver: resolver, macroContext: macroContext, englishResolver: englishResolver))
        }
        return units
    }

    func amen(_ resolver: SectionResolver) -> String {
        DOMarkers.stripLineLabel(resolver.expandMacroLine("$Amen").split(separator: "\n").first.map(String.init) ?? "Amen.")
    }

    /// Latin and English lines as units, paired when they line up.
    static func pairedLines(_ latin: [String], _ english: [String]?) -> [Unit] {
        unitsFromLines(latin, english: english)
    }

    /// `get_absolutio_et_benedictiones` (`:492-657`) for the 1960 Roman office: the
    /// absolution first, then one blessing per lesson.
    func absolutioEtBenedictiones(nocturn: Int, matins: MatinsDay, resolver: SectionResolver) -> [String] {
        let path = "Psalterium/Benedictions"
        func lines(_ section: String) -> [String] {
            resolver.resolve(path: path, section: section).split(separator: "\n").map { String($0).trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        func has(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        let absolutions = lines("Absolutiones")
        let evangelica = lines("Evangelica")
        let office = matins.office
        // DO tests the whole `[Rank]` line (`$winner{Rank}`), its Commune too: St Anne's
        // `ex C7a` makes her blessing *ipsa*.
        let rank = matins.winner.winningRank
        let rankTitle = "\(rank.title);;\(rank.degreeLabel);;\(rank.numericPrecedence);;\(rank.communeReference)"
        let commune = matins.commune ?? ""
        var blessings: [String]
        if nocturn > 0, has(matins.rule, "9 lectiones") {
            blessings = lines("Nocturn \(nocturn)")
            // A votive Commune of the saints or of Our Lady is said as a feast, *Cuius festum
            // cólimus*; DO asks for a file in `Sancti`.
            let votiveFeast = Officium.isVotiveCommune(office) && !office.contains("C8") && !Self.votivesAsDO
            if nocturn == 3, has(office, "Sancti|Quad5-5") || votiveFeast {
                if has(office, "12-25") {
                    blessings = lines("Nocturn 3 12-25")
                } else if has(rankTitle, #"(?:\bss?\.|\bbb?\.|sanctorum)"#) || has(commune, "C11|08-15|09-08|12-08") || votiveFeast {
                    let shift = cujusQ(rankTitle, rule: matins.rule, commune: commune)
                    if blessings.count > 3 + shift, blessings.count > 1 {
                        blessings[1] = blessings[3 + shift]
                    } else if blessings.count > 1, !SectionResolver.correctsDOErrors {
                        // The Dominican Marian set has no *Cuius festum* line, so DO's
                        // `$ben[3 + cujus_q]` is empty; the set's own eighth blessing is meant
                        // (`docs/rubrics-op1962.md` §8).
                        blessings[1] = ""
                    }
                }
            }
            if nocturn == 3, !has(office, "12-25"), !blessings.isEmpty, let first = evangelica.first {
                blessings[0] = first
            }
            if nocturn == 3, !has(office, "12-25"),
                // DO reads the ninth lesson in Latin (`lectio(9, 'Latin')`) for both columns.
                lectioText(9, matins: matins, resolver: SectionResolver(corpus: corpus, context: resolver.context)).range(of: #"!(?:Matt|Marc|Luc|Joannes|Ioannes)"#, options: .regularExpression) != nil,
                let ev9 = lines("Evangelica9").first, blessings.count > 2
            {
                blessings[2] = ev9
            }
            blessings.insert(nocturn - 1 < absolutions.count ? absolutions[nocturn - 1] : "", at: 0)
        } else if let match = office.firstMatch(of: /(C1[02])/) {
            let file = resolver.context.rite.adjusted("Commune/\(match.1)", latin: resolver.corpus)
            blessings = resolver.resolve(path: file, section: "Benedictio").split(separator: "\n").map(String.init).filter { !$0.isEmpty }
            // The Dominican Commune's three blessings have no absolution before them (DO
            // reads them after the section's blank first line, `CommuneOP/C10.txt:9`).
            if blessings.count == 3 { blessings.insert("", at: 0) }
        } else {
            blessings = lines("Nocturn 3")
            if has(rankTitle, "vigil|quatt|ciner") || has(office, "Quad[1-5]-[^0]|Quad6-1|Pasc5-1|Pasc[07]") {
                if !blessings.isEmpty, let first = evangelica.first { blessings[0] = first }
            } else if has(rankTitle, "dominica") || has(matins.dayname1, "dominica") {
                if let ev9 = lines("Evangelica9").first, blessings.count > 2 { blessings[2] = ev9 }
            } else if (office.hasPrefix("Sancti") && has(rankTitle, #"\bss?\.|b\."#)) || has(commune, "C11") {
                let shift = cujusQ(rankTitle, rule: matins.rule, commune: commune)
                if blessings.count > 3 + shift, blessings.count > 1 {
                    blessings[1] = blessings[3 + shift]
                } else if blessings.count > 1, !SectionResolver.correctsDOErrors {
                    // As with nine lessons: DO's `$ben[3 + cujus_q]` is empty (Our Lady of
                    // Lourdes, 11 February 2025).
                    blessings[1] = ""
                }
            } else {
                blessings = lines("Nocturn \(Self.dayOfWeek2i(matins.dayOfWeek))")
            }
            let index = Self.dayOfWeek2i(matins.dayOfWeek) - 1
            blessings.insert(index < absolutions.count ? absolutions[index] : "", at: 0)
        }
        return blessings.map { DOMarkers.stripLineLabel($0.replacingOccurrences(of: "Benedictio. ", with: "")) }
    }

    /// `cujus_q` (`:475-490`): which *Cuius / Quorum festum* blessing.
    func cujusQ(_ rankTitle: String, rule: String, commune: String) -> Int {
        func has(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        if has(rule, "Quorum Festum") { return 1 }
        if has(commune, "C11|08-15|09-08|12-08") { return 4 }
        if has(rankTitle, "basilic") { return -2 }
        if rankTitle.contains("S. P. N. Benedicti Abbatis") { return 5 }
        var j = 0
        if has(rankTitle, "(virgin|vidu[aæ]|poenitentis|pœnitentis|C6|C7)"), !has(rankTitle, "C[2-5]") { j += 2 }
        if has(rankTitle, #"(?:ss\.|bb\.|sanctorum|sociorum|^commune pluri)"#) { j += 1 }
        return j
    }

    /// `contract_scripture` (`:1797-1818`).
    func contractScripture(_ lesson: Int, matins: MatinsDay, forResponsory: Bool = false) -> Bool {
        // `$version !~ /196/`: never before 1955 (Our Lady on Saturday, 20 June 2026).
        guard lesson == 2, context.editio != .e1954 else { return false }
        if (matins.commune ?? "").contains("C10") || matins.office.contains("C10") { return true }
        guard matins.lessonType == .sanctoral || matins.lessonType == .sunday else { return false }
        let scriptura1960 = matins.rule.range(of: "scriptura1960", options: .caseInsensitive) != nil
        return !scriptura1960 || forResponsory
    }

    /// `tedeum_required` (`:1405-1438`) for the Roman office.
    func teDeumRequired(lesson: Int, matins: MatinsDay) -> Bool {
        func has(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        let rule = matins.rule
        let office = matins.office
        let isLast = (lesson == 9 && has(rule, "9 lectiones"))
            || (lesson == 3 && (!has(rule, "9 lectiones") || matins.lessonType != .defaultType
                // `$duplex == 1`, a simplex before 1955: the octave day of St John (3 January).
                || (context.editio == .e1954 && !has(matins.dayname1, "duplex"))))
        guard isLast, !has(rule, "no Te Deum"), !(matins.commune ?? "").contains("C9"),
            !has(office, "^Tempora.*(?:Adv|Quad)")
        else { return false }
        let title = matins.dayname1
        return (matins.dayOfWeek == 0 && !has(title, "Vigilia"))
            || (has(office, "Sancti|Commune") && !has(title, "Vigilia"))
            || has(rule, "Feria Te Deum")
            || has(office, "Pasc|Nat|C10")
            || (office.hasPrefix("Tempora") && matins.rank > 5 && matins.dayOfWeek != 0)
            // The octaves of Corpus Christi and the Sacred Heart before 1955.
            || (context.editio == .e1954 && has(office, "Pent01-[56]|Pent02-[1-4]|Pent02-6|Pent03-[1-5]"))
    }

    /// `responsory_gloria` (`:1489-1560`): the *Gloria Patri* on the last responsory of each
    /// nocturn and on the one before the *Te Deum*; none elsewhere.
    func responsoryWithGloria(_ lines: [String], lesson: Int, matins: MatinsDay) -> [String] {
        func has(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        var lines = lines.map { $0.replacingOccurrences(of: #"&Gloria1?"#, with: "&Gloria1", options: .regularExpression) }
        if (lesson == 1 && has(matins.office, "(?:Adv1|Pasc0)-0")) || has(matins.rule, "requiem Gloria") { return lines }
        // `:1501-1506`: not on the one before the last in the Dominican office.
        let addsGloria = lesson % 3 == 0
            || (lesson % 3 == 2 && teDeumRequired(lesson: lesson + 1, matins: matins) && context.rite != .dominicanus)
        if addsGloria {
            if !lines.contains(where: { $0.contains("&Gloria") }) {
                while let last = lines.last, last.trimmingCharacters(in: .whitespaces).isEmpty || last.trimmingCharacters(in: .whitespaces) == "_" {
                    lines.removeLast()
                }
                if let lastR = lines.last, lastR.hasPrefix("R.") {
                    lines.append("&Gloria1")
                    lines.append(lastR)
                }
            }
        } else if let index = lines.firstIndex(where: { $0.contains("&Gloria") }) {
            lines = Array(lines[..<index])
        }
        return lines
    }

    // MARK: - lectio

    /// The lesson's source text (`lectio`, `:726-1375`) before its responsory, as DO
    /// selects it for the 1960 Roman office: the winner's own `Lectio<n>`, the occurring
    /// Scripture's, the Commune's; the 1960 diversions of lesson 3 on Sundays and III
    /// class feasts; the contraction of lessons 2 and 3.
    func lectioText(_ requested: Int, matins: MatinsDay, resolver: SectionResolver) -> String {
        lectioSource(requested, matins: matins, resolver: resolver).text
    }

    struct LectioSource {
        var text: String
        /// Where the responsory is looked up first, and under which number.
        var responsoryPath: String?
        var responsoryNumber: Int
        /// The file DO's `%w` is at this point: the winner, or the occurring Scripture
        /// when the lesson falls back to it (`:958-968`, `%w = %scriptura`). Its
        /// `Responsory<n> 1960` comes first.
        var hashPath: String? = nil
        /// A transferred lesson's own responsory (`tferifile`), and its number there.
        /// It sits in `%w` under the lesson's number, so the winner's own responsory of
        /// that number still comes first (`:1294-1301`; 27 November 2026).
        var transferred: (path: String, number: Int)? = nil
    }

    func lectioSource(_ requested: Int, matins: MatinsDay, resolver: SectionResolver) -> LectioSource {
        func has(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        func section(_ path: String?, _ name: String) -> String? {
            guard let path else { return nil }
            let effective = monthdayMerged(path, section: name, matins: matins, resolver: resolver)
            guard resolver.sectionExists(path: effective, section: name) else { return nil }
            let text = resolver.resolve(path: effective, section: name)
            return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
        }
        let office = matins.office
        var rule = matins.rule
        var num = requested
        var lessonType = matins.lessonType
        if office.range(of: "C12", options: .caseInsensitive) != nil { lessonType = .defaultType }
        if lessonType == .sunday, num == 3 {
            num = 7
        } else if num == 3, lessonType == .sanctoral {
            num = 4
        } else if num == 3, context.editio == .e1954, !has(rule, "1 et 2 lectiones"), office.hasPrefix("Sancti"), matins.rank < 2,
            !has(matins.winner.winningRank.title + ";;" + matins.winner.winningRank.degreeLabel + ";;" + matins.winner.winningRank.communeReference,
                 #"vigil|(vide|ex) C10"#)
        {
            // `specmatins.pl:741-751`, before 1955: a Simplex saint's third lesson is its legend.
            num = 4
        }
        let nocturn = (num - 1) / 3 + 1
        var source = office
        var text: String?
        var transferredResponsory: (path: String, lesson: Int)?

        // `scriptura1960` (`:831-848`).
        if num < 3, context.editio != .e1954, has(rule, "scriptura1960"), let scriptura = matins.scriptura, let s = section(scriptura, "Lectio\(num)") {
            text = s
            // DO puts only the lesson into the winner's hash: the Dominican responsory is
            // still the winner's or its Commune's (St Jerome, 30 September 2026).
            source = context.rite == .dominicanus ? office : scriptura
            if num == 2, has(matins.dayname1, "feria") == false, let third = section(scriptura, "Lectio3") {
                var joined = s
                if let underscore = joined.range(of: "_") { joined = String(joined[..<underscore.lowerBound]) }
                text = joined + third
            }
        }
        // `Lectio1 OctNat` / `TempNat` (`:780-808`), 29 December to 5 January: the first
        // nocturn from the day's own `Tempora/NatDD` (before the 29th, Christmas Day's).
        if text == nil, nocturn == 1, has(rule, "Lectio1 (Oct|Temp)Nat") {
            // `subdirname('Tempora', $version)`: the Order's own, `TemporaOP/Nat29`'s Romans 6
            // (29 December 2030); Christmas Day's file as named.
            let file = matins.month == 12 && matins.day < 29
                ? "Sancti/12-25" : context.rite.adjusted(String(format: "Tempora/Nat%02d", matins.day), latin: corpus)
            if let own = section(file, "Lectio\(num)") {
                text = own
                source = file
                if contractScripture(num, matins: matins), let third = section(file, "Lectio3") { text = own + "\n" + third }
            }
        }
        // `Lectio1 tempora` (`:810-826`): the first nocturn's lessons and responsories from
        // the occurring Scripture, over the office's own (the Baptism of the Lord, 13 January).
        if text == nil, nocturn == 1, has(rule, "Lectio1 tempora"), let scriptura = matins.scriptura,
            section(scriptura, "Lectio1") != nil, let s = section(scriptura, "Lectio\(num)")
        {
            text = s
            source = scriptura
        }
        // Our Lady on Saturday (`:872-877`): lessons 1-3 of its own office.
        if office.contains("C12") {
            if num == 4 { num = 3 }
            num = num % 3 == 0 ? 3 : num % 3
        }
        if text == nil, let own = section(office, "Lectio\(num)") {
            text = own
            source = office
        }
        if nocturn == 1, has(rule, "Lectio1 Quad"), !has(matins.weekName, #"Quad(\d|p3\-[3456])"#) {
            text = nil
            // `specmatins.pl:882`: and the Commune is no longer read in the first nocturn, so
            // the occurring Scripture is (St Casimir before Ash Wednesday, 4 March 2025).
            rule = rule.replacingOccurrences(of: #"(?i)in 1 Nocturno L.*loco"#, with: "", options: .regularExpression)
        }
        // `:906-924`: in the first nocturn, when the commemorated feria reads a homily, the
        // Commune's lessons rather than the Scripture (St Thomas Aquinas in Lent, whose
        // Dominican office has no lessons of its own, 7 March 2026).
        // `:903-913`: an office `ex Tempora` of a double major or above reads its feast's
        // lessons (the octave day of Corpus Christi, 11 June 2026, before 1955).
        if text == nil, matins.communeIsEx, matins.rank > 3, let commune = matins.commune, commune.hasPrefix("Tempora"),
            let c = section(commune, "Lectio\(num)")
        {
            text = c
            source = commune
        }
        // Before 1955 DO's `$homilyflag` is the commemorated office's (Latin) first lesson,
        // a vigil's excepted (`:762-763`, `:902-903`): St Gregory in Lent, 12 March 2026.
        let homilySource: String? = {
            guard context.editio == .e1954 else { return matins.scriptura }
            guard let c = matins.commemoratio, !has(matins.commemoratioRank, "vigilia") else { return nil }
            return c
        }()
        let homilyResolver = context.editio == .e1954 ? SectionResolver(corpus: corpus, context: resolver.context) : resolver
        if text == nil, nocturn == 1, !has(rule, "in 1 Nocturno"), let homilySource,
            homilyResolver.sectionExists(path: homilySource, section: "Lectio1"),
            has(homilyResolver.resolve(path: homilySource, section: "Lectio1"), #"!(Matt|Mark|Marc|Luke|Luc|Joannes|Ioannes|John)\s+[0-9]+:[0-9]+-[0-9]+"#),
            let commune = matins.commune, let c = section(commune, "Lectio\(num)")
        {
            text = c
            source = commune
        }
        // The Commune (`:915-946`), for an `ex` Commune, or by the rule "in N Nocturno
        // Lectiones ex Commune in L loco" (St Agnes: the Commune's second set).
        if text == nil, office.hasPrefix("Sancti"), let commune = matins.commune, commune.hasPrefix("Commune"),
            matins.communeIsEx && matins.rank > 3 || has(rule, "in \(nocturn) Nocturno Lectiones ex")
        {
            var file = commune
            var name = "Lectio\(num)"
            // DO's pattern names the nocturn (`in $nocturn Nocturno …`): a rule may give each
            // nocturn its own (St Agatha before 1955, the third nocturn "in 3 loco").
            let matchesLoco = context.editio == .e1954
                ? rule.matches(of: /(?i)in (\d) Nocturno Lectiones ex (Commune|C\d+[a-z]*) in (\d+) loco/).first { Int($0.1) == nocturn }
                : rule.firstMatch(of: /(?i)in (\d) Nocturno Lectiones ex (Commune|C\d+[a-z]*) in (\d+) loco/)
            if let match = matchesLoco, Int(match.1) == nocturn, let loco = Int(match.3)
            {
                if match.2 != "Commune" { file = "Commune/\(match.2)" }
                if loco > 1 { name += " in \(loco) loco" }
            }
            if let c = section(file, name) {
                text = c
                source = file
                if contractScripture(num, matins: matins) {
                    let third = name.replacingOccurrences(of: "Lectio2", with: "Lectio3")
                    if let rest = section(file, third) { text = c + "\n" + rest }
                }
            } else if let c = section(commune, "Lectio\(num)") {
                text = c
                source = commune
                if contractScripture(num, matins: matins), let third = section(commune, "Lectio3") { text = c + "\n" + third }
            }
        }
        var stJames = false    // only `Lectio<n>` is replaced: the responsories stay the saint's
        // `StJamesRule` (`:858-866`, `:1745-1776`), the saint's side: on Ss. Philip and James
        // (and St John before the Latin Gate) the occurring Scripture is read when it is
        // already from that Apostle (11 May 2034). Our Latin is I-spelled: `StIamesRule=Ias`.
        if num < 4, let match = rule.firstMatch(of: /(?i)St[JI]amesRule=((?:1 )?[a-z,|á]+)\s/),
            has(matins.winner.winningRank.title, "[JI]acobi|[JI]oannis"), let scriptura = matins.scriptura,
            let first = section(scriptura, "Lectio1"), has(first, "!.*?(\(match.1)) "),
            let s = section(scriptura, "Lectio\(num)")
        {
            text = s
            source = scriptura
            stJames = true
        }
        // The occurring Scripture for the first nocturn (`:949-976`).
        var hashPath = office
        if text == nil, num < 4, let scriptura = matins.scriptura, let s = section(scriptura, "Lectio\(num)") {
            text = s
            source = scriptura
            hashPath = scriptura
        }
        if var t = text, contractScripture(num, matins: matins), source != matins.commune {
            if let underscore = t.range(of: "_") { t = String(t[..<underscore.lowerBound]) }    // `(.*?)\_`, the first one
            if let third = section(source, "Lectio3") { t += "\n" + third }
            text = t
        }
        if text == nil, let commune = matins.commune, let c = section(commune, "Lectio\(num)") {
            text = c
            source = commune
            if contractScripture(num, matins: matins), let third = section(commune, "Lectio3") { text = c + "\n" + third }
        }
        // The Scripture transfer table (`resolveitable`, `:848-856`, `:1629-1690`), for the
        // single transfer the 1960 tables hold (`01-12=Epi1-0a` under letter `f`): the
        // transferred book's lessons from the first, or, when the day's own Scripture
        // already begins a book, its incipit in the third place (12 January 2030).
        // A votive Commune, as a I class feast, reads its own lessons; DO puts the transferred
        // book over them.
        let isVotive = Officium.isVotiveCommune(office)
        let takesTransfer = nocturn == 1 && num <= 3 && !has(office, "C12") && (!isVotive || Self.votivesAsDO)
        if takesTransfer, var file = matins.scriptureTransfer,
            file.range(of: "~B$", options: .regularExpression) == nil || !matins.initia
        {
            let replace = file.hasSuffix("~R")
            file = file.replacingOccurrences(of: "~[ABR]$", with: "", options: .regularExpression)
            let pieces = file.split(separator: "~").map(String.init)
            var start = 1
            if matins.initia, !replace {
                start = pieces.count < 2 ? 3 : 2
                if !has(rule, "(9|12) lectiones"), office.hasPrefix("Sancti") { start = 1 }
            }
            // Slot `start`... take the files' first lessons, then the last file's next ones.
            var slots: [Int: (file: String, lesson: Int)] = [:]
            var slot = start
            for piece in pieces.prefix(3) where slot <= 3 {
                slots[slot] = ("Tempora/\(piece)", 1)
                slot += 1
            }
            var next = 2
            while slot <= 3, let last = pieces.last {
                slots[slot] = ("Tempora/\(last)", next)
                slot += 1
                next += 1
            }
            if let (path, lesson) = slots[num], let transferred = section(path, "Lectio\(lesson)") {
                text = transferred
                source = path
                transferredResponsory = (path, lesson)
            }
        }
        // `resolveitable`'s other branch (`:1683-1716`), before 1955: a "before" transfer on a
        // day whose own Scripture begins a book puts the transferred incipit first and the
        // day's own lessons after it (Micheas, then Nahum, 23 November 2026). The Office of
        // the Dead has lessons of its own, so Job's follow the incipit there (`%winit = %w`).
        if context.editio == .e1954, takesTransfer, var file = matins.scriptureTransfer,
            file.hasSuffix("~B"), matins.initia,
            let scriptura = isVotive || has(office, "C9$") ? office : matins.scriptura ?? (office.hasPrefix("Tempora") ? office : nil)
        {
            // `%winit = %w` when the winner has lessons of its own (`:1692-1696`): a feria
            // reads its month's week through the merge (Friday 1 December 2028).
            file = file.replacingOccurrences(of: "~[ABR]$", with: "", options: .regularExpression)
            let pieces = file.split(separator: "~").map(String.init)
            var lim = 1, start = 2
            if pieces.count > 1, !(!has(rule, "(9|12) lectiones") && office.hasPrefix("Sancti")) { lim = 2; start = 3 }
            if num >= start, let own = section(scriptura, "Lectio\(num - start + 1)") {
                text = own
                source = scriptura
                transferredResponsory = (scriptura, num - start + 1)
            } else if num <= lim, num - 1 < pieces.count, let transferred = section("Tempora/\(pieces[num - 1])", "Lectio1") {
                text = transferred
                source = "Tempora/\(pieces[num - 1])"
                transferredResponsory = (source, 1)
            }
        }
        // `:1056-1200`, "9th lesson diverged to Legend of Commemorated Saint": on a Dominican
        // saint's day of three lessons the last is the commemorated feria's homily or the
        // commemorated saint's legend, under a *Commemoratio* heading (St Valentine on
        // Bl. Jordan of Saxony's day, 14 February 2026). DO's Roman 1960 reads its own way.
        var commemorated: String?
        if context.rite == .dominicanus, lessonType == .sanctoral || matins.rank < 2, office.hasPrefix("Sancti"), num == 4,
            !(section(office, "Lectio94") != nil && has(matins.winner.winningRank.degreeLabel, "Simplex")),
            section(office, "Lectio93") == nil, let commemoratio = matins.commemoratio
        {
            let commemoratioRank = matins.commemoratioRank
            let rankFields = commemoratioRank.components(separatedBy: ";;")
            let title = resolver.resolveRank(path: commemoratio).components(separatedBy: ";;").first ?? ""
            let comrank = rankFields.count > 2 ? Double(rankFields[2].trimmingCharacters(in: .whitespaces)) ?? 0 : 0
            let comment = resolver.resolve(path: "Psalterium/Comment", section: "Lectio").split(separator: "\n").map(String.init)
            if commemoratio.hasPrefix("Tempora"), !has(commemoratio, "Nat(29|30|31)"), comrank > 1 {
                let homily = section(commemoratio, "Lectio1").map { has($0, #"!(Matt|Mark|Marc|Luke|Luc|Joannes|Ioannes|John)\s+[0-9]+:[0-9]+-[0-9]+"#) } ?? false
                var j0 = homily ? 1 : 7
                var wc = section(commemoratio, "Lectio\(j0)")
                if wc == nil { j0 = 1; wc = section(commemoratio, "Lectio1") }
                if let wc, comment.count > 1 {
                    text = "!" + (has(commemoratioRank, "Feria") ? comment[0] : comment[1]) + "\n" + wc
                    source = commemoratio
                    commemorated = commemoratio
                }
            }
            if commemoratio.hasPrefix("Sancti"), commemoratioRank.contains("S. ") || has(commemoratioRank, "infra octavam") {
                var wc = section(commemoratio, "Lectio94")
                if wc == nil, !has(commemoratioRank, "infra octav") {
                    var joined = ""
                    for i in 4..<7 {
                        guard let next = section(commemoratio, "Lectio\(i)"), i == 4 || !next.contains("!") else { break }
                        if let underscore = joined.range(of: "_") { joined = String(joined[..<underscore.lowerBound]) }
                        joined += (joined.isEmpty ? "" : "\n") + next
                    }
                    wc = joined.isEmpty ? nil : joined
                }
                if wc == nil { wc = section(commemoratio, "Lectio93") }
                if let wc {
                    let heading = resolver.resolve(path: "Psalterium/Common/Translate", section: "Commemoratio")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    text = wc.hasPrefix("!") ? wc : "!\(heading): \(title)\n" + wc
                    source = commemoratio
                    commemorated = commemoratio
                }
            }
        }
        if context.editio == .e1954, let diverted = divinoAfflatuLastLesson(
            num: num, wo: text, matins: matins, resolver: resolver, section: section
        ) {
            text = diverted.text
            source = diverted.source
            commemorated = diverted.source == office ? nil : diverted.source
        }
        // The III class feast's legend (`:1215-1234`): `Lectio94`, else lessons 4, 5, 6 joined.
        // After a commemorated legend DO joins on that office's lessons 5 and 6 as well,
        // repeating the legend it has just read (St Denis, 9 October 2026): not done here.
        if lessonType == .sanctoral, num == 4 {
            if let legend = section(office, "Lectio94") {
                text = legend
                source = office
            } else if commemorated == nil || !SectionResolver.correctsDOErrors {
                let lessons = commemorated ?? office
                var joined = text ?? ""
                for i in 5..<7 {
                    guard let next = section(lessons, "Lectio\(i)"), !next.contains("!") else { break }
                    if let underscore = joined.range(of: "_") { joined = String(joined[..<underscore.lowerBound]) }
                    joined += "\n" + next
                }
                text = joined
            }
        }
        // `Special Lectio N` (`:1015-1020`): Our Lady on Saturday reads the month's lesson from C10.
        // DO reads it in the Commune's rule (`$commune{Rule}`): Mount Carmel on a Saturday,
        // `Sancti/07-16sab`, has only "Special Benedictio" in its own.
        if has(rule, "Special Lectio \(requested)\\b") || has(matins.communeRule, "Special Lectio \(requested)\\b") {
            let c10 = "Commune/C10"
            // `getC10readingname` (`:715-720`): before 1960, within the octave of Our Lady's
            // Nativity, St Bernard's `Lectio M101` (Saturday 9 September 2028).
            let inNativityOctave = context.editio == .e1954 && context.rite == .romanus && matins.month == 9 && matins.day > 8 && matins.day < 15
            if let marian = section(c10, inNativityOctave ? "Lectio M101" : String(format: "Lectio M%02d", matins.month)) {
                text = marian
                // DO replaces only the lesson: the Dominican responsory after it is still
                // the lesson source's (the feria's *Misit Dóminus*, 14 November 2026).
                if context.rite != .dominicanus { source = c10 }
            }
        }
        if stJames { source = office }
        var responsoryNumber = num
        if let (path, lesson) = transferredResponsory {
            // `tferifile`: the transferred book's responsory when it brings its own.
            // `%winit` is the occurring Scripture's hash when the day's own lessons move
            // (`%scriptura`, the month's week file: `Tempora/114-5` for `Pent22-5`), so its
            // `[Scriptura]` is read through the same merge (19 November 2038).
            let rule = resolver.resolve(path: path, section: "Rule")
            if section(path, "Responsory\(lesson)") != nil,
                has(rule, "Initia cum Responsory") || has(resolver.resolveRank(path: path), "Dominica")
                    || has(section(path, "Scriptura") ?? "", "Dominica")
            {
                return LectioSource(text: text ?? "", responsoryPath: nil, responsoryNumber: num, hashPath: hashPath, transferred: (path, lesson))
            }
            // Otherwise `%w` takes the occurring Scripture's responsory of the transferred
            // lesson's number when the winner has none of its own (`:1736-1739`): a saint's
            // first nocturn under a leap year's Scripture transfer (12 February 2044).
            if context.editio == .e1954, let scriptura = matins.scriptura, section(scriptura, "Responsory\(lesson)") != nil {
                return LectioSource(text: text ?? "", responsoryPath: nil, responsoryNumber: num, hashPath: hashPath, transferred: (scriptura, lesson))
            }
            source = office
        }
        if lessonType != .defaultType || (office.hasPrefix("Sancti") && matins.rank < 2), num > 2 { responsoryNumber = 3 }
        return LectioSource(text: text ?? "", responsoryPath: source, responsoryNumber: responsoryNumber, hashPath: hashPath)
    }

    /// `specmatins.pl:1051-1213` before 1955: the last lesson "diverged to the legend of
    /// the commemorated saint". The ninth lesson of a nine-lesson office (not on a Sunday,
    /// nor with a ninth responsory of its own), the third of a saint's three-lesson office,
    /// or a Simplex's diverted third, becomes the office's own `Lectio94`/`Lectio93`, the
    /// commemorated feria's homily, a commemorated vigil's Gospel, or the commemorated
    /// saint's legend under a *Commemoratio* heading. Returns nil when the lesson stays.
    func divinoAfflatuLastLesson(
        num: Int, wo: String?, matins: MatinsDay, resolver: SectionResolver, section: (String?, String) -> String?
    ) -> (text: String, source: String)? {
        func has(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        let office = matins.office
        let rule = matins.rule
        let winnerRank = matins.winner.winningRank.title + ";;" + matins.winner.winningRank.degreeLabel
        let applies = (!has(matins.commune ?? "", "C10") && !has(rule, "no93") && !has(winnerRank, "Octav.*(Epi|Corp)")
            && ((has(rule, "9 lectio") && num == 9 && !(section(office, "Responsory9") != nil || has(winnerRank, "Dominica")))
                || (!has(rule, "(9|12) lectio") && num == 3 && !office.hasPrefix("Tempora") && section(office, "Responsory3") == nil)))
            || (matins.rank < 2 && office.hasPrefix("Sancti") && num == 4)
        guard applies else { return nil }
        var result: (text: String, source: String)?
        var lastHash = office
        var fromWinner = false
        if has(matins.winner.winningRank.degreeLabel, "Simplex"), let own = section(office, "Lectio94") {
            result = (own, office)
            fromWinner = true
        } else if let own = section(office, "Lectio93") {
            result = (own, office)
            fromWinner = true
        }
        let gospel = #"!(Matt|Mark|Marc|Luke|Luc|Joannes|Ioannes|John)\s+[0-9]+:[0-9]+-[0-9]+"#
        let commemoratio = matins.commemoratio
        let commemoratioRank = matins.commemoratioRank
        let rankFields = commemoratioRank.components(separatedBy: ";;")
        let comrank = matins.comrank ?? (rankFields.count > 2 ? Double(rankFields[2].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0 : 0)
        // DO reads `$commemoratio{Lectio1}` in Latin for every column.
        let latin = SectionResolver(corpus: corpus, context: resolver.context)
        var homilyflag = commemoratio.map { latin.sectionExists(path: $0, section: "Lectio1") && has(latin.resolve(path: $0, section: "Lectio1"), gospel) } == true ? 1 : 0
        if homilyflag == 1, has(commemoratioRank, "vigilia") { homilyflag = 9 }
        let comment = resolver.resolve(path: "Psalterium/Comment", section: "Lectio").split(separator: "\n").map(String.init)
        if let commemoratio, (commemoratio.hasPrefix("Tempora") && !has(commemoratio, "Nat(29|30|31)")) || has(commemoratio, "01-05$"),
            comrank > 1, matins.rank > 4 || homilyflag == 1
        {
            var j0 = homilyflag != 0 ? 1 : 7
            var wc = section(commemoratio, "Lectio\(j0)")
            if homilyflag == 1 || wc != nil {
                if wc == nil { j0 = 1; wc = section(commemoratio, "Lectio1") }
                if let wc, comment.count > 3 {
                    let note = has(commemoratioRank, "Feria") ? comment[0] : has(commemoratio, "01-05$") ? comment[3] : comment[1]
                    result = ("!" + note + "\n" + wc, commemoratio)
                    lastHash = commemoratio
                }
            }
        }
        let heading = resolver.resolve(path: "Psalterium/Common/Translate", section: "Commemoratio").trimmingCharacters(in: .whitespacesAndNewlines)
        if homilyflag == 9, let commemoratio, let first = section(commemoratio, "Lectio1") {
            // `$tro{Rank}` is read in the column's language (`columnsel`): a rank with no
            // name of its own takes the file's `[Officium]`, so English shows its own title.
            var name = resolver.resolveRank(path: commemoratio).components(separatedBy: ";;").first?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if name.isEmpty, resolver.sectionExists(path: commemoratio, section: "Officium") {
                name = resolver.resolve(path: commemoratio, section: "Officium").trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if name.isEmpty { name = rankFields.first ?? "" }
            result = ("!\(heading): \(name)\n" + first, commemoratio)
            lastHash = commemoratio
        }
        if !fromWinner, let commemoratio,
            (commemoratio.hasPrefix("Sancti") && has(commemoratioRank, #"S\. "#)) || has(commemoratioRank, "infra octavam")
        {
            var wc = section(commemoratio, "Lectio94")
            if wc == nil, !has(commemoratioRank, "infra octav") {
                var joined = ""
                for i in 4..<7 {
                    guard let next = section(commemoratio, "Lectio\(i)"), i == 4 || !next.contains("!") else { break }
                    if let underscore = joined.range(of: "_") { joined = String(joined[..<underscore.lowerBound]) }
                    joined += (joined.isEmpty ? "" : "\n") + next
                }
                wc = joined.isEmpty ? nil : joined
            }
            if wc == nil { wc = section(commemoratio, "Lectio93") }
            var legendPath = commemoratio
            if wc == nil, has(commemoratioRank, "infra octav"), let second = matins.commemoratio2 {
                legendPath = second
                let joined = (4..<7).compactMap { section(second, "Lectio\($0)") }.joined()
                wc = section(second, "Lectio94") ?? (joined.isEmpty ? nil : joined) ?? section(second, "Lectio93")
            }
            if let wc {
                let title = resolver.resolveRank(path: legendPath).components(separatedBy: ";;").first ?? ""
                result = (wc.hasPrefix("!") ? wc : "!\(heading): \(title)\n" + wc, legendPath)
                lastHash = legendPath
            }
        }
        if let vigil = section(lastHash, "Lectio Vigilia") { result = (vigil, lastHash) }
        return result
    }

    /// The lesson as units: its heading (*Lectio i*), its title and reference lines, the
    /// text, *Tu autem*, and the responsory, or nothing after the last lesson when the
    /// *Te Deum* follows (`lectio`, `:1236-1375`).
    func lectioUnits(_ lesson: Int, matins: MatinsDay, resolver: SectionResolver, macroContext: MacroContext, englishResolver: SectionResolver?) -> [Unit] {
        func has(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        var source = lectioSource(lesson, matins: matins, resolver: resolver)
        source.text = source.text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { Self.processingInlineAlleluias(String($0), paschal: matins.paschal) }.joined(separator: "\n")
        var englishSource = englishResolver.map { lectioSource(lesson, matins: matins, resolver: $0) }
        // `:1026-1040`: before 1955, an office whose rule says `Contract8` reads its eighth
        // and ninth lessons as one when a commemoration takes the ninth (St Michael on a
        // Sunday, 29 September 2030).
        if context.editio == .e1954, lesson == 8, has(matins.rule, "Contract8"),
            !resolver.sectionExists(path: matins.office, section: "Responsory9"),
            resolver.sectionExists(path: matins.office, section: "Lectio8"), resolver.sectionExists(path: matins.office, section: "Lectio9"),
            lectioSource(9, matins: matins, resolver: resolver).text != resolver.resolve(path: matins.office, section: "Lectio9")
        {
            func contracted(_ resolver: SectionResolver) -> String {
                resolver.resolve(path: matins.office, section: "Lectio8") + "\n" + resolver.resolve(path: matins.office, section: "Lectio9")
            }
            source.text = contracted(resolver)
            if let englishResolver, englishSource != nil { englishSource?.text = contracted(englishResolver) }
        }
        // `:1349-1353`: outside Latin, a parenthesised reference or number loses its brackets
        // (`parenthesised_text`), "(2 Cor. ii. 15.)" showing as "2 Cor. ii. 15.".
        if let text = englishSource?.text {
            englishSource?.text = Self.unbracketingReferences(text.split(separator: "\n", omittingEmptySubsequences: false)
                .map { Self.processingInlineAlleluias(String($0), paschal: matins.paschal) }.joined(separator: "\n"))
        }
        // `replaceNdot` (`:1371`): the saint's name for "N.", the winner's, else the
        // commemorated office's (St Valentine's sermon on 14 February 2026). A votive Commune
        // keeps *N.*, as the book prints it.
        func named(_ text: String, _ resolver: SectionResolver) -> String {
            guard text.contains("N."), !Officium.isVotiveCommune(matins.office) else { return text }
            let office = resolver.sectionExists(path: matins.office, section: "Name") ? matins.office : (matins.commemoratio ?? matins.office)
            return substituteName(in: text, office: office, resolver: resolver)
        }
        source.text = named(source.text, resolver)
        if let text = englishSource?.text, let englishResolver { englishSource?.text = named(text, englishResolver) }
        // `:1241`, `s/\&teDeum\n*//g`: the marker goes wherever it is, also where a `~`
        // has run the next line on to it (`TemporaOP/Pasc7-2`'s *Forte ipsi per iánuam
        // intravérunt? Absit.*, 26 May 2026).
        source.text = source.text.replacingOccurrences(of: #"&teDeum[ \t]*\n*"#, with: "", options: .regularExpression)
        if let text = englishSource?.text {
            englishSource?.text = text.replacingOccurrences(of: #"&teDeum[ \t]*\n*"#, with: "", options: .regularExpression)
        }
        // `:1243`: an office with its own `[In Finem Lectio]` (the Dominican Lent: "Hæc dicit
        // Dóminus Deus: Convertímini ad me…", then *Deo grátias*) ends each lesson with it,
        // in the lesson's text, and says no *Tu autem*.
        // DO's `%winner` is the monthday-merged office (`TemporaOP/111-2` for November's ferias).
        let inFinem = resolver.sectionExists(
            path: monthdayMerged(matins.office, section: "In Finem Lectio", matins: matins, resolver: resolver), section: "In Finem Lectio"
        )
        if inFinem {
            func unlabelled(_ text: String) -> String { text.replacingOccurrences(of: #"(?m)^R\. "#, with: "", options: .regularExpression) }
            source.text = unlabelled(source.text)
            if let text = englishSource?.text { englishSource?.text = unlabelled(text) }
        }
        var units: [Unit] = [.psalmTitle("Lectio \(Self.romanNumeral(lesson))")]
        units.append(contentsOf: Self.lessonUnits(source.text, english: englishSource?.text))

        let limit = has(matins.rule, "Limit.*?Benedictio")
        if !limit, !inFinem {
            let latin = resolver.expandMacroLine("$Tu autem").split(separator: "\n").map(String.init)
            let english = englishResolver.map { $0.expandMacroLine("$Tu autem").split(separator: "\n").map(String.init) }
            units.append(contentsOf: Self.unitsFromLines(latin, english: english))
        }
        // `:1250`: the Dominican office says the responsory even when the *Te Deum* follows.
        let isLast = teDeumRequired(lesson: lesson, matins: matins) && resolver.context.rite != .dominicanus
        if !isLast {
            let latin = responsoryLines(lesson, source: source, matins: matins, resolver: resolver)
            // The responsory is part of DO's lesson text, so its asides are unbracketed too.
            let english = englishResolver.map {
                responsoryLines(lesson, source: englishSource ?? source, matins: matins, resolver: $0).map(Self.unbracketingReferences)
            }
            units.append(contentsOf: responsoryUnits(latin, english: english, matins: matins, resolver: resolver, englishResolver: englishResolver, macroContext: macroContext))
        }
        return units
    }

    /// The responsory's lines (`:1246-1313`): `Responsory<n> 1960`, else `Responsory<n>`
    /// from the lesson's source, the winner, then its Commune; with its Gloria.
    func responsoryLines(_ lesson: Int, source: LectioSource, matins: MatinsDay, resolver: SectionResolver) -> [String] {
        var number = source.responsoryNumber
        if matins.office.hasPrefix("Tempora"), matins.dayOfWeek == 0, context.rite != .dominicanus, context.editio == .e1962,
            matins.weekName.range(of: "(Adv|Quad)", options: .regularExpression) != nil, number == 3
        {
            number = 9
        }
        // After that, a contracted second lesson takes the third responsory (`:1255-1257`),
        // except in the Dominican office, which keeps the third for the third lesson.
        if contractScripture(lesson, matins: matins, forResponsory: true), context.rite != .dominicanus { number = 3 }
        // `&Gloria` stays a marker for `responsory_gloria`, as in DO's text.
        let resolver = SectionResolver(corpus: resolver.corpus, context: resolver.context, macroContext: nil, isEnglish: resolver.isEnglish)
        func find(_ path: String?, _ section: String) -> String? {
            guard let path else { return nil }
            let effective = monthdayMerged(path, section: section, matins: matins, resolver: resolver)
            guard resolver.sectionExists(path: effective, section: section) else { return nil }
            let found = resolver.resolve(path: effective, section: section)
            return found.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : found
        }
        func has(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        let name = "Responsory\(number)"
        var found: String?
        // `:1262-1305`: the office's own 1960 responsory (`%w`, the winner with its
        // monthday merge, not the file the lesson came from: Ss. John and Paul keep theirs
        // over the Scripture's); by rule, the occurring Scripture's; else the winner's own
        // before the lesson source's, then the Commune's.
        // The 1960 tests are by the version name (`/1955|1960/`, `/1960/`), so not for the
        // Dominican "1962": no `Responsory… 1960`, no "scriptura1960" and no Commune.
        let roman1960 = resolver.context.rite != .dominicanus && resolver.context.editio == .e1962
        if roman1960, let own1960 = find(source.hashPath ?? matins.office, "\(name) 1960") {
            found = own1960
        } else if has(matins.rule, "Responsory Feria") || (roman1960 && has(matins.rule, "scriptura1960") && find(matins.office, name) == nil) {
            // Not the "1960" responsory for the Order: the Vigil of St John, whose feria
            // (`Tempora/Pent02-1`) has only those, has none (23 June 2025).
            found = find(matins.scriptura, name) ?? (roman1960 ? find(matins.scriptura, "\(name) 1960") : nil)
        } else if matins.office.contains("C9"), number == 9 {
            // The Office of the Dead as winner reads its ninth responsory from
            // `Responsory91` (`specmatins.pl:1300-1308`: the winner's own `Responsory9`
            // clears the text, then `$na = 91`).
            found = find(matins.office, "Responsory91")
        } else {
            found = find(matins.office, name) ?? source.transferred.flatMap { find($0.path, "Responsory\($0.number)") }
                ?? find(source.responsoryPath, name) ?? (roman1960 ? find(matins.commune, name) : nil)
        }
        if found == nil {
            let winnerName = matins.office.contains("C9") && number == 9 ? "Responsory91" : name
            // `:1305-1313`, for every rite: the winner's, then the Commune's.
            found = find(matins.office, winnerName) ?? find(matins.commune, name)
        }
        // `horascommon.pl:1748-1755`: a Commune with a `Responsory7c` reads it for its
        // seventh when its `Responsory7` is the one the Scripture opens with (the Paschal
        // Common of a Martyr, St Justin, 14 April 2026). DO swaps it in `%commune`, the
        // Latin column's hash only, so the English keeps the first. A votive Commune (2.1) has
        // its own first nocturn, not the Scripture's, so nothing is said twice.
        if number == 7, !Officium.isVotiveCommune(matins.office), !resolver.isEnglish, let commune = matins.commune, let first = found,
            first == find(commune, name), let alternative = find(commune, "Responsory7c")
        {
            func opening(_ text: String?) -> String {
                (text ?? "").split(separator: "\n").first.map { String($0).replacingOccurrences(of: #"^R\.\s*"#, with: "", options: .regularExpression) } ?? ""
            }
            let scripture = opening(find(matins.scriptura, "Responsory1"))
            if !scripture.isEmpty, opening(first).range(of: NSRegularExpression.escapedPattern(for: scripture), options: [.regularExpression, .caseInsensitive]) != nil {
                found = alternative
            }
        }
        let text = found ?? ""
        // `process_inline_alleluias`: "(Allelúia.)" is kept, unbracketed, in Paschaltide and
        // dropped outside it (`LanguageTextTools.pm:55-73`).
        var lines = text.split(separator: "\n").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            .map { Self.processingInlineAlleluias($0, paschal: matins.paschal) }
        if matins.paschal {
            // `matins_lectio_responsory_alleluia`: one alleluia on the respond's end, the
            // verse's repeat and the last line.
            let alleluia = resolver.isEnglish ? "Alleluia" : "Allelúia"
            for index in [1, 3, lines.count - 1] where index >= 0 && index < lines.count && !lines[index].hasPrefix("V.") {
                lines[index] = Self.ensuringSingleAlleluia(lines[index], alleluia: alleluia)
            }
        }
        return responsoryWithGloria(lines, lesson: lesson, matins: matins)
    }

    /// A responsory's lines as units: the respond (its two halves, like a psalm verse),
    /// then each `V.` with the `R.` after it, the *Gloria* too.
    func responsoryUnits(
        _ latin: [String], english: [String]?, matins: MatinsDay, resolver: SectionResolver, englishResolver: SectionResolver?, macroContext: MacroContext
    ) -> [Unit] {
        func normalised(_ lines: [String], _ resolver: SectionResolver) -> [String] {
            var result: [String] = []
            for line in lines {
                if line.hasPrefix("&Gloria") {
                    result.append(contentsOf: gloriaLines(String(line.dropFirst()), matins: matins, resolver: resolver))
                } else if let last = result.last, last.hasPrefix("R."),
                    line.hasPrefix("*") || line.range(of: #"^[\p{Ll}]"#, options: .regularExpression) != nil
                {
                    // The respond's second half, or a continuation, on its own line.
                    result[result.count - 1] = last + " " + line
                } else {
                    result.append(line)
                }
            }
            return result
        }
        let latinLines = normalised(latin, resolver)
        let englishLines = english.flatMap { eng in englishResolver.map { normalised(eng, $0) } }
        var paired = englishLines?.count == latinLines.count ? englishLines : nil
        // Before 1955 a Latin responsory can carry its *Glória Patri* twice (its own
        // `&Gloria` and `responsory_gloria`'s, `Tempora/Pasc4-0`'s eighth read on Our Lady's
        // Saturday, 21 May 2044) while the English, its own text, has one: the English
        // goes with the Latin line by line, the extra Latin lines alone.
        if paired == nil, context.editio == .e1954, let englishLines, !englishLines.isEmpty, englishLines.count < latinLines.count,
            latinLines.count - englishLines.count == 2, latinLines.suffix(2) == latinLines.dropLast(2).suffix(2)
        {
            paired = englishLines + Array(repeating: "", count: 2)
        }
        var units: [Unit] = []
        var index = 0
        while index < latinLines.count {
            let line = latinLines[index]
            if index == 0, line.hasPrefix("R.") {
                let text = DOMarkers.stripLineLabel(line)
                let (first, second) = Psalm.splitHalves(text)
                let englishSplit = paired.map { Psalm.splitHalves(DOMarkers.stripLineLabel($0[0])) }
                units.append(.verse(reference: "", firstHalf: first, secondHalf: second, firstHalfEnglish: englishSplit?.first, secondHalfEnglish: englishSplit?.second))
                index += 1
            } else if line.hasPrefix("V."), index + 1 < latinLines.count, latinLines[index + 1].hasPrefix("R.") {
                units.append(.versicleResponse(
                    versicle: DOMarkers.stripLineLabel(line), response: DOMarkers.stripLineLabel(latinLines[index + 1]),
                    versicleEnglish: paired.flatMap { $0[index].isEmpty ? nil : DOMarkers.stripLineLabel($0[index]) },
                    responseEnglish: paired.flatMap { $0[index + 1].isEmpty ? nil : DOMarkers.stripLineLabel($0[index + 1]) }
                ))
                index += 2
            } else {
                units.append(contentsOf: Self.unitsFromLines([line], english: paired.flatMap { $0[index].isEmpty ? nil : [$0[index]] }))
                index += 1
            }
        }
        return units
    }

    /// A lesson's text as units: a title line followed by a `!` reference (the book or the
    /// Gospel, the homily's author and source) as reference lines, the text itself as
    /// `.lesson` paragraphs (one per `_` block), each source line one piece, its verse
    /// number dropped.
    static func lessonUnits(_ latin: String, english: String?) -> [Unit] {
        let latinPieces = lessonPieces(latin)
        let englishPieces = english.map(lessonPieces)
        let aligned = englishPieces?.count == latinPieces.count ? englishPieces : nil
        var units: [Unit] = []
        for index in latinPieces.indices {
            let piece = latinPieces[index]
            let englishPiece = aligned.map { $0[index] }
            let englishMatches = englishPiece.map { $0.isReference == piece.isReference } ?? false
            if piece.isReference {
                units.append(.psalmTitle(piece.texts.first ?? "", english: englishMatches ? englishPiece?.texts.first : nil))
            } else if !englishMatches, let englishPiece, englishPiece.isReference, piece.texts.count == 1 {
                // A Latin source line without its `!` against the English one with it (the
                // Bull *Ineffabilis* in the octave of the Immaculate Conception,
                // `Sancti/12-10bmv`): the one title, in both columns.
                units.append(.lesson(LessonParagraph(lines: piece.texts, english: englishPiece.texts)))
            } else {
                units.append(.lesson(LessonParagraph(lines: piece.texts, english: englishMatches ? englishPiece?.texts : nil)))
            }
        }
        // Unaligned English: all of it with the first paragraph, so none is lost.
        if aligned == nil, let englishPieces, let first = latinPieces.firstIndex(where: { !$0.isReference }) {
            var all: [String] = []
            for piece in englishPieces { all.append(contentsOf: piece.texts) }
            units[first] = .lesson(LessonParagraph(lines: latinPieces[first].texts, english: all))
        }
        return units
    }

    /// A lesson's pieces: reference lines (`isReference`, one text each) and paragraphs
    /// (their source lines).
    static func lessonPieces(_ text: String) -> [(isReference: Bool, texts: [String])] {
        var lines: [String] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            var line = String(line).trimmingCharacters(in: .whitespaces)
            // A stray `_` on the end of a verse (the English `Tempora/Pasc1-4`) isn't shown.
            if line.count > 1, line.hasSuffix("_") { line.removeLast() }
            // The *Deo grátias* of a borrowed Dominican lesson ending ("Hæc dicit Dóminus
            // Deus…", `[In Finem Lectio]`) is read on with the lesson.
            if line.hasPrefix("R. ") { line.removeFirst(3) }
            lines.append(line)
        }
        var result: [(isReference: Bool, texts: [String])] = []
        var paragraph: [String] = []
        for index in lines.indices {
            let line = lines[index]
            if line.isEmpty || line.hasPrefix("&") || line.hasPrefix("$") { continue }
            if line == "_" {
                if !paragraph.isEmpty { result.append((false, paragraph)); paragraph = [] }
                continue
            }
            var nextLine: String?
            var probe = index + 1
            while probe < lines.count {
                if !lines[probe].isEmpty { nextLine = lines[probe]; break }
                probe += 1
            }
            let isReferenceLine = line.hasPrefix("!")
            let isTitleLine = paragraph.isEmpty && !isReferenceLine && (nextLine?.hasPrefix("!") ?? false)
            if isReferenceLine || isTitleLine {
                if !paragraph.isEmpty { result.append((false, paragraph)); paragraph = [] }
                let cleaned = DOMarkers.stripRubricMarkers(line).replacingOccurrences(of: "/:", with: "").replacingOccurrences(of: ":/", with: "")
                result.append((true, [cleaned]))
                continue
            }
            var body = line
            if let label = body.firstMatch(of: /^[vr]\.\s*/) { body = String(body[label.range.upperBound...]) }    // `v.` initial, `r.` large first letter (`horas.pl:178-185`)
            // A verse number goes, and the verse starts with a capital, as DO sets it
            // (`lectio`, `:1325-1330`, `s/^./\u$&/`).
            if let number = body.range(of: #"^[0-9]+\s+"#, options: .regularExpression) {
                body.removeSubrange(number)
                if let first = body.first { body = first.uppercased() + body.dropFirst() }
            }
            body = body.replacingOccurrences(of: "/:", with: "").replacingOccurrences(of: ":/", with: "")
                .replacingOccurrences(of: "¶", with: "").trimmingCharacters(in: .whitespaces)
            if !body.isEmpty { paragraph.append(body) }
        }
        if !paragraph.isEmpty { result.append((false, paragraph)) }
        return result
    }

    /// `officestring` (`SetupString.pl:723-780`): from August to November (and after
    /// Epiphany) a week's file of the Sundays after Pentecost takes the sections of its
    /// monthday file (`Tempora/083-1` for the Monday of August's third week), the
    /// Scripture of those weeks. The monthday file's section wins when it has one.
    func monthdayMerged(_ path: String, section: String, matins: MatinsDay, resolver: SectionResolver) -> String {
        guard Self.participatesInMonthdayMerge(office: path),
            let key = Computus.monthday(
                day: matins.day, month: matins.month, year: matins.year, tomorrow: false, modernStyle: context.editio == .e1962
            )
        else { return path }
        let monthdayPath = resolver.context.rite.adjusted("Tempora/\(key)", latin: resolver.corpus)
        return resolver.sectionExists(path: monthdayPath, section: section) ? monthdayPath : path
    }

    /// `&Gloria1` (the *Gloria Patri* alone) and `&Gloria2` (with *Sicut erat*): in
    /// Passiontide, outside saints' offices, the small note *Gloria omittitur* instead
    /// (`horas.pl:303-311`).
    func gloriaLines(_ name: String, matins: MatinsDay, resolver: SectionResolver) -> [String] {
        func has(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        if has(matins.rule, "Requiem gloria") { return resolver.expandMacroLine("$Requiem").split(separator: "\n").map(String.init) }
        if has(name, "Gloria[12]"), has(matins.seasonWeekName, "Quad[56]"), !matins.office.hasPrefix("Sancti"), !has(matins.rule, "Gloria responsory") {
            let note = resolver.resolve(path: "Psalterium/Common/Translate", section: "Gloria omittitur")
                .split(separator: "\n").first.map(String.init) ?? "Gloria omittitur"
            return ["!" + note]
        }
        let section = name == "Gloria1" ? "Gloria1" : "Gloria"
        return resolver.expandMacroLine("$" + section).split(separator: "\n").map(String.init)
    }

    static func unbracketingReferences(_ text: String) -> String {
        // `parenthesised_text` (`:1398-1403`): only a short or numbered one; a longer
        // aside keeps its brackets.
        text.replacing(/\(([^(]*?[.,\d][^(]*?)\)/) { match in
            let inner = String(match.1)
            return inner.count < 20 || inner.contains(/[0-9][.,]/) ? inner : "(\(inner))"
        }
    }

    static func romanNumeral(_ number: Int) -> String {
        ["", "i", "ii", "iii", "iv", "v", "vi", "vii", "viii", "ix", "x", "xi", "xii"][min(max(number, 0), 12)]
    }
}
