import Foundation

/// The evening's Vespers before 1955 (`Divino Afflatu - 1954`): a port of DO's
/// `concurrence()` (`horascommon.pl:842-1478`) for that version, with the order of the
/// commemorations from `orationes.pl:256-600`. The 1960 path (`Concurrence`,
/// `Commemorations.resolve`) is untouched; this one is used only when
/// `context.editio == .e1954` (`docs/rubrics-da1954.md` §5.2).
public struct DivinoAfflatuVespers: Sendable {
    /// The office whose Vespers is said: tomorrow's (first Vespers) or today's.
    public var office: OccurrenceResult
    public var isFirstVespers: Bool
    /// *A capitulo de sequenti*: today's office, whose antiphons and psalms are said
    /// before tomorrow's chapter (`$antecapitulum`, `:1253-1284`).
    public var aCapitulo: OccurrenceResult?
    /// The commemorations, in the order they are said, each with its Vespers index.
    public var commemorations: [Commemoration]
    /// DO's `$commemoratio` at Vespers (`horascommon.pl:1223,1246`): the concurrent
    /// office, if one is commemorated. `checksuffragium` looks at the commemorations only
    /// when there is one (`specials.pl:736-757`).
    public var concurrent: Commemoration? = nil
    /// Which concurrence note DO prints under the title (`$dayname[2]`, `:1007-1330`).
    public var head: VespersHead1954 = .none
    /// Today's and tomorrow's offices as concurrence compares them (`%winner`, `%cwinner`).
    public var today: OccurrenceResult? = nil
    public var tomorrow: OccurrenceResult? = nil
    /// DO's `$rank` at Vespers: the office's rank after concurrence's adjustments (Ash
    /// Wednesday's 2.99, an octave day's 4.99), which `rankname` reads.
    public var rank: Double? = nil
}

/// The concurrence note under the title at Vespers before 1955 (`horascommon.pl:1007-1330`).
public enum VespersHead1954: Equatable, Sendable {
    case none
    /// Today's Vespers, tomorrow having none (`:1008-1062`): "Vespera de Officio occurente,
    /// Commemoratio Sanctorum crastinorum tantum" when tomorrow's `$comrank` reaches
    /// `threshold`, else "Vespera de Officio/Tempore occurente; nihil de sequenti" when
    /// `nihil`, else "Vespera de Officio/Tempore occurente" (today's `comrank`).
    case occurrent(sanctoral: Bool, comrank: Double, threshold: Double, nihil: Bool)
    /// Two temporal offices, tomorrow's Vespers: "Commemoratio Sanctorum hodiernorum
    /// tantum/tantum", or "Vespera de sequenti." with nothing of today
    case temporaSequenti(hodie: String?)
    case temporaPraecedenti
    case praecedentiNihil
    /// "Vespera de sequenti; commemoratio de off. priv. tantum" or "… nihil de præcedenti"
    case sequenti(privileged: Bool)
    case sequentiDominica
    case praecedentiCommSequenti(sunday: Bool)
    case aCapitulo
    case sequentiCommPraecedenti
}

extension Commemorations {

    /// `concurrence()` under *Divino Afflatu*. `nil` when the day can't be resolved.
    public func divinoAfflatuVespers(day: Int, month: Int, year: Int) -> DivinoAfflatuVespers? {
        let occurrence = Occurrence(corpus: corpus, context: context, calendar: calendar)
        guard var todayResult = occurrence.resolve(day: day, month: month, year: year) else { return nil }
        let next = Computus.addDays(1, day: day, month: month, year: year)
        guard var tomorrowResult = occurrence.resolve(day: next.day, month: next.month, year: next.year, tomorrow: true) else {
            return DivinoAfflatuVespers(office: todayResult, isFirstVespers: false, aCapitulo: nil, commemorations: [])
        }
        let resolver = SectionResolver(corpus: corpus, context: context)
        // `:314-315`: on 23 December tomorrow's saint is set aside (Advent IV on the 24th).
        if day == 23, month == 12, tomorrowResult.winningPath.hasPrefix("Sancti") {
            let path = Occurrence.temporalPath(day: next.day, month: next.month, year: next.year, calendar: calendar, corpus: corpus, context: context)
            if let rank = OfficeRank(rankFieldValue: resolver.resolveRank(path: path)) {
                tomorrowResult = OccurrenceResult(sanctoralWins: false, winningPath: path, winningRank: rank, isSunday: tomorrowResult.isSunday)
            }
        }

        func rule(_ path: String) -> String {
            resolver.sectionExists(path: path, section: "Rule") ? resolver.resolve(path: path, section: "Rule") : ""
        }
        func has(_ text: String, _ pattern: String) -> Bool {
            text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
        func rankLine(_ rank: OfficeRank) -> String {
            "\(rank.title);;\(rank.degreeLabel);;\(rank.numericPrecedence);;\(rank.communeReference)"
        }
        func temporalRank(_ d: Int, _ m: Int, _ y: Int) -> OfficeRank? {
            let path = Occurrence.temporalPath(day: d, month: m, year: y, calendar: calendar, corpus: corpus, context: context)
            return OfficeRank(rankFieldValue: resolver.resolveRank(path: path))
        }
        let privileged: Set<Double> = [1.15, 2.1, 2.99, 3.9]
        // `horascommon.pl:322-345`, today at Vespers: a saint whose rule says "No secunda
        // Vespera", a vigil, or a Simplex (outside 7-12 January) ends after None, and the
        // feria's Vespers is said (Ss. Hippolytus and Cassian, 13 August 2026).
        var droppedSaint: String?
        if todayResult.sanctoralWins, todayResult.winningPath.hasPrefix("Sancti"),
            has(rule(todayResult.winningPath), "No secunda Vespera") || has(rankLine(todayResult.winningRank), "vigilia")
                || (todayResult.winningRank.numericPrecedence < 2 && !(month == 1 && day > 6 && day < 13))
                // `:346-354`: All Souls' office ends after None (2 November 2026).
                || (month == 11 && has(todayResult.winningRank.title, "Omnium Fidelium defunctorum"))
        {
            let path = Occurrence.temporalPath(day: day, month: month, year: year, calendar: calendar, corpus: corpus, context: context)
            if let rank = OfficeRank(rankFieldValue: resolver.resolveRank(path: path)) {
                droppedSaint = todayResult.winningPath
                todayResult = OccurrenceResult(sanctoralWins: false, winningPath: path, winningRank: rank, isSunday: todayResult.isSunday)
            }
        }
        // `:537-542`: the temporal office is among a saint's commemorations only when it
        // is at least a privileged feria (1.5; 2.1 under a double of the II class), under a
        // saint below the I class.
        func withoutMinorTempora(_ entries: [Commemoration], winner: OccurrenceResult) -> [Commemoration] {
            guard winner.sanctoralWins else { return entries }
            let w = winner.winningRank
            return entries.filter { entry in
                guard entry.path.hasPrefix("Tempora") else { return true }
                return w.numericPrecedence < 7 && !has(winner.winningPath, "01-01")
                    && entry.rank.numericPrecedence >= (w.numericPrecedence >= 5 ? 2.1 : 1.5)
                    && !(has(w.title, "Sangu") && has(entry.rank.title, "Cor[dp]"))
            }
        }
        let dayOfWeek = Computus.dayOfWeek(day: day, month: month, year: year)
        let weekName = TemporalCycle.weekName(day: day, month: month, year: year)

        // Today (`occurrence(…, 0)`) and tomorrow (`occurrence(…, 1)`).
        var winner: OccurrenceResult? = todayResult
        var winnerRule = rule(todayResult.winningPath)
        var rank = todayResult.winningRank.numericPrecedence
        var wrank0 = todayResult.winningRank.title
        let sanctoraloffice = todayResult.sanctoralWins
        var trank = temporalRank(day, month, year)
        var commemoentries = withoutMinorTempora(
            runnersUp(day: day, month: month, year: year, winnerPath: todayResult.winningPath, ind: 3, keepSimplex: true), winner: todayResult
        ).filter { $0.path != droppedSaint }
        // The same for the day's first saint when the temporal office wins (`$sname` is
        // cleared whoever wins): the vigil of the Epiphany under the Holy Name on Sunday
        // 5 January 2025 is not commemorated at Vespers.
        if !todayResult.sanctoralWins,
            let first = calendar.candidates(day: day, month: month, year: year).first.map({ context.rite.adjusted("Sancti/\($0)", latin: corpus) })
        {
            commemoentries.removeAll { entry in
                entry.path == first && (has(rule(entry.path), "No secunda Vespera") || has(rankLine(entry.rank), "vigilia"))
            }
        }
        var comrank = commemoentries.first?.rank.numericPrecedence ?? 0

        let cwinnerResult = tomorrowResult
        let cwinnerRule = rule(cwinnerResult.winningPath)
        var crank = cwinnerResult.winningRank.numericPrecedence
        let cwrank0 = cwinnerResult.winningRank.title
        let cwrankLine = rankLine(cwinnerResult.winningRank)
        let csanctoraloffice = cwinnerResult.sanctoralWins
        let ctrank = temporalRank(next.day, next.month, next.year)
        var ccommemoentries = withoutMinorTempora(
            runnersUp(day: next.day, month: next.month, year: next.year, winnerPath: cwinnerResult.winningPath, ind: 1, keepSimplex: true),
            winner: cwinnerResult
        )
        let ccomrank = ccommemoentries.first?.rank.numericPrecedence ?? 0

        // `:884-907`: today's rank at second Vespers.
        if has(winnerRule, "No secunda Vespera") {
            winner = nil
            winnerRule = ""
            wrank0 = ""
            rank = 0
        } else if weekName.hasPrefix("Quadp3"), dayOfWeek == 3 {
            rank = 2.99    // Ash Wednesday gives way to a double
        } else if has(weekName, "Quad[0-5]|Quadp|Adv|Pasc1"), dayOfWeek == 0 {
            rank = 4.9     // so do the greater Sundays, to a double of the II class
        } else if has(wrank0, "(?<!Albis )In Octava"), rank > 5 || has(wrank0, "Asc|Nat|Cord") {
            rank = 4.99
        }
        // `:909-917`: a semidouble Sunday gives way at first Vespers to a double of the II class.
        if has(cwrank0, "Dominica"), !has(cwrank0, "infra octavam"), has(cwinnerResult.winningRank.degreeLabel, "semiduplex") {
            crank = 4.9
        }
        // `:918-935`: the octave's commemoration from second or first Vespers.
        var octvespera = 0
        if has(cwrank0, "Dominica"), has(trank?.title ?? "", "in.*octava") {
            octvespera = 3
        } else if has(cwrank0, "in.*octava|Vigilia Pent"), has(wrank0, "Dominica") || (winner?.winningPath.hasPrefix("Sancti") ?? false) {
            octvespera = 1
        }
        // `:937-964`: before a Sunday, nothing of today's temporal office.
        if has(ctrank?.title ?? "", "(?<!De )Dominica|Trinitatis") {
            if sanctoraloffice, !has(todayResult.winningRank.title, "infra octavam Nativitatis$") {
                if commemoentries.first.map({ $0.path.hasPrefix("Tempora") }) == true {
                    commemoentries.removeFirst()
                    comrank = commemoentries.first?.rank.numericPrecedence ?? 0
                }
            } else {
                winner = nil
                winnerRule = ""
                rank = 0
            }
            trank = nil
        }

        let winnerPath = winner?.winningPath ?? ""
        let winnerRankLine = winner.map { rankLine($0.winningRank) } ?? ""
        var cwinner: Commemoration?
        var vespersOffice: OccurrenceResult? = winner
        var firstVespers = false
        var aCapitulo: OccurrenceResult?
        var head = VespersHead1954.none

        let noFirstVespers = has(cwinnerRule, "No prima vespera")
            || (has(cwrankLine, "Feria|Sabbato|Vigilia|Quat[t]*uor") && !has(cwrankLine, "in Vigilia Epi|in octava|infra octavam|Dominica|C10"))
            || (has(cwrankLine, "infra octavam|Vigilia Pent") && !has(cwrankLine, "Dominica") && sanctoraloffice == csanctoraloffice
                && has(winnerRankLine, "infra octavam|post Octavam Asc|Quat.*Pent|Dominica (Resurrectionis|Pentecostes)"))
            // `:992`'s `$weekname` is not set in `concurrence()`, so its test never holds.
            || has(winnerPath, "01-01")
            || (has(cwrankLine, "C10") && has(winnerRankLine, "C1[01]"))

        if noFirstVespers {
            // `:1007-1062`: today's Vespers.
            if ccomrank >= (rank >= 5 && !has(cwrank0, "feria|sabbato|octava") ? 2.1 : 1.1), ccomrank != 1.5 {
                // "Commemoratio Sanctorum crastinorum tantum": tomorrow's other offices stay.
            } else {
                ccommemoentries = []
            }
            head = .occurrent(
                sanctoral: sanctoraloffice, comrank: comrank,
                threshold: rank >= 5 && !has(cwrank0, "feria|sabbato|octava") ? 2.1 : 1.1,
                // `:233-236` tests the base date even for tomorrow: from 23 February of a
                // leap year, the 24th's vigil (`02-29` = `02-23o`) is gone (23 February 2028).
                nihil: (csanctoraloffice && !has(cwrank0, "infra octavam Epi")
                    && !(month == 2 && day == 23 && Computus.isLeapYear(year) && cwinnerResult.winningPath.contains("02-23o")))
                    || has(cwinnerResult.winningPath, "Nat2-0")
            )
        } else if !sanctoraloffice, !csanctoraloffice, !cwinnerResult.winningPath.contains("C10") {
            // `:1063-1095`: two temporal offices.
            if crank >= rank || has(rule(todayResult.winningPath), "No secunda vespera") {
                firstVespers = true
                vespersOffice = cwinnerResult
                if !(crank < 7 && crank != 6.5 && crank != 6 && comrank > 2 && !has(cwinnerRule, "no commemoratio")) {
                    commemoentries = []
                    head = .temporaSequenti(hodie: nil)
                } else {
                    head = .temporaSequenti(hodie: comrank >= ccomrank ? "hodiernorum tantum" : "tantum")
                }
                rank = crank
            } else {
                head = .temporaPraecedenti
            }
            // else today's, nothing of tomorrow's office (its other offices are filtered below)
        } else {
            let flrank = rank
            let flcrank = has(cwrankLine, "Dominica") ? 4.9 : crank
            if (rank >= 7 && crank < 6)
                || (rank >= 5 && !has(winnerPath, "feria|in.*octava") && crank < 2.1)
                || (has(winnerPath, "Pent02-5") && has(cwinnerResult.winningPath, "07-01"))
            {
                // "Vespera de præcedenti; nihil de sequenti"
                ccommemoentries = []
                head = .praecedentiNihil
            } else if (rank < 2 && !(rank == 1.15 && winnerPath.hasPrefix("Tempora")))
                || (crank >= 6 && !(privileged.contains(rank) || rank >= 4.2) && !has(cwrank0, "Dominica|feria|in.*octava"))
                || has(cwinnerResult.winningPath, "12-25|01-01")
                || (crank >= 5 && !(rank == 1.15 || rank == 2.1 || rank >= 2.99) && !has(cwrank0, "Dominica|feria|in.*octava"))
            {
                // "Vespera de sequenti": of today, only a privileged office.
                firstVespers = true
                vespersOffice = cwinnerResult
                let keeps = privileged.contains(comrank) && !has(cwinnerResult.winningPath, "12-25|01-01")
                    && !(has(cwinnerResult.winningPath, "07-01") && has(trank?.title ?? "", "Sangu|Cor[dp]"))
                if !keeps { commemoentries = [] }
                head = .sequenti(privileged: keeps)
                rank = crank
            } else if has(winnerRankLine, "Dominica"), !weekName.hasPrefix("Nat1"), rank <= 5, crank > 2.1, has(cwinnerRule, "Festum Domini") {
                firstVespers = true
                vespersOffice = cwinnerResult
                if let winner { cwinner = Commemoration(path: winner.winningPath, rank: winner.winningRank, ind: 3) }
                head = .sequentiDominica
                rank = crank
            } else if has(cwrankLine, "Dominica"), !weekName.hasPrefix("Nat1"), crank <= 5, rank > 2.1, has(winnerRule, "Festum Domini") {
                cwinner = Commemoration(path: cwinnerResult.winningPath, rank: cwinnerResult.winningRank, ind: 1)
                head = .praecedentiCommSequenti(sunday: has(cwrankLine, "Dominica"))
            } else if flcrank == flrank {
                // "A capitulo de sequenti; commemoratio de præcedenti"
                firstVespers = true
                vespersOffice = cwinnerResult
                aCapitulo = winner
                if let winner { cwinner = Commemoration(path: winner.winningPath, rank: winner.winningRank, ind: 3) }
                head = .aCapitulo
                rank = crank
            } else if crank > rank {
                firstVespers = true
                vespersOffice = cwinnerResult
                if let winner { cwinner = Commemoration(path: winner.winningPath, rank: winner.winningRank, ind: 3) }
                head = .sequentiCommPraecedenti
                rank = crank
            } else {
                cwinner = Commemoration(path: cwinnerResult.winningPath, rank: cwinnerResult.winningRank, ind: 1)
                head = .praecedentiCommSequenti(sunday: false)
                if has(cwrankLine, "infra octavam|post Octavam Asc|Vigilia Pent")
                    // `$ccommemoentries[0]` is a file name, which never matches (`:1316`): 26
                    // December 2026 keeps the Christmas octave day after tomorrow's Nat27.
                    || has(ccommemoentries.first?.path ?? "", "infra octavam|post Octavam Asc|Vigilia Pent")
                {
                    commemoentries.removeAll {
                        has(rankLine($0.rank), "infra octavam|post Octavam Asc|Vigilia Pent") && !has(rankLine($0.rank), "Dominica")
                    }
                }
            }
        }

        // `:1336-1478`: what each evening keeps of the two days' other offices.
        let trank2 = trank?.numericPrecedence ?? 0
        let trank0 = trank?.title ?? ""
        if !firstVespers {
            let limit = rank >= 5 && !has(wrank0, "Dominica|feria|in.*octava") ? 2.1 : 1.1
            ccommemoentries = ccommemoentries.filter { entry in
                let line = rankLine(entry.rank)
                if entry.path.hasPrefix("Tempora") || has(line, "infra octavam|post Octavam Asc|Vigilia Pent"), !has(line, "Dominica") { return false }
                return !(entry.rank.numericPrecedence < limit || has(rule(entry.path), "No prima vespera"))
            }
            let limit2: Double = has(wrank0, "Dominica|feria|in.*octava") ? 2 : rank >= 6 ? 4.2 : rank >= 5 ? 2.1 : 2
            commemoentries = commemoentries.filter { entry in
                if entry.path.hasPrefix("Tempora"), (trank2 < 2 && trank2 != 1.15) || has(trank0, "Rogatio|Quattuor.*Sept") { return false }
                let r = entry.rank.numericPrecedence
                return !((r < limit2 && !privileged.contains(r)) || has(rule(entry.path), "No secunda vespera"))
            }
        } else {
            let limit: Double = rank >= 6 && !has(cwrank0, "Dominica|feria|in.*octava") ? 4.2
                : rank >= 5 && !has(cwrank0, "Dominica|feria|in.*octava") ? 2.99 : 2
            let ctrank0 = ctrank?.title ?? ""
            commemoentries = commemoentries.filter { entry in
                if entry.path.hasPrefix("Tempora"), trank2 != 1.15 {
                    if trank2 < 2 || has(trank0, "Rogatio|Quattuor.*Sept") { return false }
                    if let a = trank0.firstMatch(of: /(?i)infra Octavam (.*)/), let b = ctrank0.firstMatch(of: /(?i)in Octava (.*)/), a.1 == b.1 { return false }
                }
                let r = entry.rank.numericPrecedence
                return !((r < limit && !privileged.contains(r)) || has(rule(entry.path), "No secunda vespera") || has(entry.rank.title, "De VII di|Die VII infra"))
            }
            let climit: Double = has(cwrank0, "Dominica|feria|in.*octava") ? 1.1 : rank >= 6 ? 4.2 : rank >= 5 ? 2.2 : 1.1
            ccommemoentries = ccommemoentries.filter { entry in
                let line = rankLine(entry.rank)
                if entry.path.hasPrefix("Tempora") || has(line, "infra octavam"), !has(line, "Dominica") { return false }
                return !(entry.rank.numericPrecedence < climit || has(rule(entry.path), "No prima vespera")
                    || (has(line, "Feria|Sabbato|Vigilia|Quat[t]*uor Temp") && !has(line, "in Vigilia Epi|in octava|Dominica")))
            }
        }

        guard let office = vespersOffice else {
            // Today has no Vespers of its own and tomorrow none either: the feria's.
            return DivinoAfflatuVespers(office: todayResult, isFirstVespers: false, aCapitulo: nil, commemorations: [], head: head,
                today: winner, tomorrow: cwinnerResult, rank: rank)
        }

        // `orationes.pl:256`: nothing is commemorated on a day of rank 7 or above.
        guard office.winningRank.numericPrecedence < 7 else {
            return DivinoAfflatuVespers(office: office, isFirstVespers: firstVespers, aCapitulo: aCapitulo, commemorations: [], head: head,
                today: winner, tomorrow: cwinnerResult, rank: rank)
        }
        // `orationes.pl:349-480`: the concurrent office first (key 1000, or 4400 within the
        // Epiphany octave), then tomorrow's and today's other offices by rank, a Sunday
        // as 7; each at its own Vespers, an octave at `$octvespera`'s.
        var keyed: [(key: Double, commemoration: Commemoration)] = []
        var ccind = 0
        // `:265-334`, "add commemorated from winner": the winner's own `[Commemoratio 1]`
        // or `[Commemoratio 3]`, else its `[Commemoratio]` at first Vespers, for a temporal
        // office or an octave; an octave's at `$octvespera`'s. Not under a double of the I
        // class, but in the Easter and Pentecost octaves. A Sunday is keyed 3000, an
        // octave 1000 on a Sunday evening without a concurrent office, else 7900 and 9900
        // after the count.
        let officeWeek = firstVespers ? TemporalCycle.weekName(day: next.day, month: next.month, year: next.year) : weekName
        if office.winningRank.numericPrecedence < 6 || has(officeWeek, "Pasc[07]|Pent01"),
            let own = winnersOwnCommemoration(
                office: office, vespera: firstVespers ? 1 : 3, octvespera: octvespera, resolver: resolver
            )
        {
            ccind += 1
            let key: Double = has(own.heading, "Dominic[aæ]") ? 3000
                : has(own.heading, "O[ckt]t[aá]") ? (cwinner == nil && octvespera != 0 ? 1000 : Double(ccind) + 7900)
                : Double(ccind) + 9900
            keyed.append((key, own.commemoration))
        }
        if var c = cwinner {
            if octvespera != 0, octvespera != c.ind, has(c.rank.title, "Octav") { c.ind = octvespera }
            ccind += 1
            keyed.append((10000 - (has(rule(c.path), "infra Octavam Epi") ? 5600 : 9000), c))
            // `:389-447`, "add commemorated from cwinner": the concurrent office's own
            // commemoration, keyed 3000 for a Sunday, else after the count (St Joseph's
            // octave, from the Sunday commemorated at St Mark's second Vespers, 25 April
            // 2026). Not under a double of the I class, nor when the winner's rule says
            // "No commemoratio".
            if office.winningRank.numericPrecedence < 6 || has(officeWeek, "Pasc[07]|Nat0?6"),
                !has(rule(office.winningPath), "no commemoratio"),
                let own = winnersOwnCommemoration(
                    office: OccurrenceResult(sanctoralWins: c.path.hasPrefix("Sancti"), winningPath: c.path, winningRank: c.rank, isSunday: false),
                    vespera: c.ind, octvespera: octvespera, resolver: resolver, concurrent: true
                )
            {
                ccind += 1
                keyed.append((has(own.heading, "Dominic[aæ]") ? 3000 : Double(ccind) + 9900, own.commemoration))
            }
        }
        for (cv, entries) in [(1, ccommemoentries), (3, commemoentries)] {
            for var entry in entries {
                entry.ind = cv
                if octvespera != 0, has(rankLine(entry.rank), "in.*octavam|post Octavam Asc") { entry.ind = octvespera }
                ccind += 1
                let base = has(entry.rank.title, "Dominic") || entry.path.hasSuffix("01-05") ? 7000 : entry.rank.numericPrecedence * 1000
                keyed.append((10000 - base + Double(ccind), entry))
                // `:500-570`, "add commemorated from commemo": the commemorated office's own
                // commemoration, as for the concurrent office (the Sunday's octave of St
                // Joseph at the first Vespers of Ss. Philip and James, 30 April 2039).
                if office.winningRank.numericPrecedence < 6 || has(officeWeek, "Pasc[07]"),
                    !has(rule(office.winningPath), "no commemoratio"),
                    let own = winnersOwnCommemoration(
                        office: OccurrenceResult(sanctoralWins: entry.path.hasPrefix("Sancti"), winningPath: entry.path, winningRank: entry.rank, isSunday: false),
                        vespera: cv, octvespera: octvespera, resolver: resolver
                    )
                {
                    ccind += 1
                    let key: Double = has(own.heading, "Dominic[aæ]") ? 3000
                        : has(own.heading, "O[ckt]t[aá]") ? Double(ccind) + 7900 : Double(ccind) + 9900
                    keyed.append((key, own.commemoration))
                }
            }
        }
        // `sort keys %cc` sorts as strings; the keys here are all four-digit numbers.
        let ordered = keyed.enumerated().sorted { a, b in
            let ka = String(format: "%.0f", a.element.key), kb = String(format: "%.0f", b.element.key)
            return ka == kb ? a.offset < b.offset : ka < kb
        }.map(\.element.commemoration)
        return DivinoAfflatuVespers(office: office, isFirstVespers: firstVespers, aCapitulo: aCapitulo, commemorations: ordered, concurrent: cwinner,
            head: head, today: winner, tomorrow: cwinnerResult, rank: rank)
    }

    /// The commemorations at Lauds before 1955, in the order they are said
    /// (`orationes.pl:256-600` with `@cvesp = (2)`): the winner's own (its `[Commemoratio
    /// 2]`, else `[Commemoratio]`), then the day's other offices by rank, a Sunday as 7,
    /// each followed by its own commemoration. A Sunday named in a heading is keyed 3000,
    /// an octave 7900 and anything else 9900, after the count; `sort keys %cc` sorts the
    /// keys as strings. Nothing on a day of rank 7, and no office's own commemoration
    /// under a double of the I class but in the Easter octave (the winner's, in the
    /// Pentecost octave too). The Sunday in the Epiphany octave under the Holy Family (11
    /// January 2026), the vigil of Ss. Peter and Paul anticipated on Saturday 27 June 2026.
    public func divinoAfflatuLauds(day: Int, month: Int, year: Int, winner: OccurrenceResult) -> [Commemoration] {
        guard winner.winningRank.numericPrecedence < 7 else { return [] }
        let resolver = SectionResolver(corpus: corpus, context: context)
        let weekName = TemporalCycle.weekName(day: day, month: month, year: year)
        func has(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        func rule(_ path: String) -> String { resolver.sectionExists(path: path, section: "Rule") ? resolver.resolve(path: path, section: "Rule") : "" }
        var keyed: [(key: Double, commemoration: Commemoration)] = []
        var ccind = 0
        func ownKey(_ heading: String) -> Double {
            has(heading, "Dominic[aæ]") ? 3000 : has(heading, "O[ckt]t[aá]") ? Double(ccind) + 7900 : Double(ccind) + 9900
        }
        if winner.winningRank.numericPrecedence < 6 || has(weekName, "Pasc[07]|Pent01"),
            let own = winnersOwnCommemoration(office: winner, vespera: 2, octvespera: 0, resolver: resolver)
        {
            ccind += 1
            keyed.append((ownKey(own.heading), own.commemoration))
        }
        let theirsAllowed = (winner.winningRank.numericPrecedence < 6 || has(weekName, "Pasc[07]"))
            && !has(rule(winner.winningPath), "no commemoratio")
        for var entry in runnersUp(day: day, month: month, year: year, winnerPath: winner.winningPath, ind: 2) {
            entry.ind = 2
            ccind += 1
            let base = has(entry.rank.title, "Dominic") || entry.path.hasSuffix("01-05") ? 7000 : entry.rank.numericPrecedence * 1000
            keyed.append((10000 - base + Double(ccind), entry))
            if theirsAllowed, entry.path.hasPrefix("Commune") == false,
                let theirs = winnersOwnCommemoration(
                    office: OccurrenceResult(sanctoralWins: entry.path.hasPrefix("Sancti"), winningPath: entry.path, winningRank: entry.rank, isSunday: false),
                    vespera: 2, octvespera: 0, resolver: resolver
                )
            {
                ccind += 1
                keyed.append((ownKey(theirs.heading), theirs.commemoration))
            }
        }
        return keyed.enumerated().sorted { a, b in
            let ka = String(format: "%.0f", a.element.key), kb = String(format: "%.0f", b.element.key)
            return ka == kb ? a.offset < b.offset : ka < kb
        }.map(\.element.commemoration)
    }

    /// The winner's own commemoration at Vespers before 1955 (`orationes.pl:265-334`),
    /// with the heading DO keys it by: the section's own `!` line, else that of the
    /// referenced `[Octava]`/`[Commemoratio]`, else *Commemoratio* and the referenced
    /// office's name (`getrefs`, `:1123`).
    func winnersOwnCommemoration(
        office: OccurrenceResult, vespera: Int, octvespera: Int, resolver: SectionResolver, concurrent: Bool = false
    ) -> (commemoration: Commemoration, heading: String)? {
        let path = office.winningPath
        func heading(of section: String, ind: Int) -> String? {
            guard let body = resolver.unresolvedBody(path: path, section: section) else { return nil }
            let lines = ConditionalLineProcessor.resolve(lines: body, context: resolver.context)
            if let own = lines.first(where: { $0.hasPrefix("!") }) { return own }
            guard let reference = lines.first(where: { $0.hasPrefix("@") }),
                let match = reference.firstMatch(of: /^@([A-Za-z0-9\/\-]+):([A-Za-z0-9 ]*)/)
            else { return lines.contains { $0.hasPrefix("Ant.") } ? "" : nil }
            let file = String(match.1), item = String(match.2).trimmingCharacters(in: .whitespaces)
            if item.range(of: "commemoratio|octava", options: [.regularExpression, .caseInsensitive]) != nil {
                for name in [item, "\(item) \(ind)", "\(item) \(ind == 2 ? 1 : 2)"] where resolver.sectionExists(path: file, section: name) {
                    return resolver.resolve(path: file, section: name).split(separator: "\n").first { $0.hasPrefix("!") }.map(String.init) ?? ""
                }
                return nil
            }
            guard let rank = OfficeRank(rankFieldValue: resolver.resolveRank(path: file)) else { return nil }
            return "!Commemoratio \(rank.title)"
        }
        var section: String?
        if resolver.sectionExists(path: path, section: "Commemoratio \(vespera)") {
            section = "Commemoratio \(vespera)"
        } else if concurrent, octvespera != 0, resolver.sectionExists(path: path, section: "Commemoratio \(octvespera)") {
            section = "Commemoratio \(octvespera)"
        } else if resolver.sectionExists(path: path, section: "Commemoratio") {
            let own = heading(of: "Commemoratio", ind: vespera) ?? ""
            if vespera != 3 || path.range(of: "Tempora|C12", options: .regularExpression) != nil
                || own.range(of: "!.*O[ckt]ta", options: .regularExpression) != nil
            {
                section = "Commemoratio"
            }
        }
        guard var chosen = section, var text = heading(of: chosen, ind: vespera) else { return nil }
        var ind = vespera
        if octvespera != 0, text.range(of: "O[ckt]t[aá]", options: [.regularExpression, .caseInsensitive]) != nil {
            ind = octvespera
            chosen = resolver.sectionExists(path: path, section: "Commemoratio \(octvespera)") ? "Commemoratio \(octvespera)" : "Commemoratio"
            guard let again = heading(of: chosen, ind: ind) else { return nil }
            text = again
        }
        var commemoration = Commemoration(path: path, rank: office.winningRank, ind: ind)
        commemoration.winnersSection = chosen
        return (commemoration, text)
    }
}
