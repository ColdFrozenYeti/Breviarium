import Foundation

// What a votive Commune commemorates of the day it replaces (2.1, decided 26 December 2026:
// the rubrics, not DO, which commemorates the day whatever its rank). The Commune is said as
// a feast of the I class, so:
// - 1960 (nn. 107-114), and the Order's rite: one commemoration at most, and only a privileged
//   one: a Sunday, a I class day, a day in the octave of Christmas, a September Ember day, a
//   feria of Advent, Lent or Passiontide;
// - 1954 (*Divino Afflatu*'s Titulus VII, n. 1): any Sunday, a privileged octave, the vigil of
//   the Epiphany and a greater feria; a double or semidouble at Lauds only; and at Vespers
//   the office that follows, but for a simple and a day within a common octave.
// `docs/rubrics-votive-commons.md` §4 quotes both.

extension Commemorations {

    /// The commemorations of a votive Commune at Lauds or Vespers, in the order they are said.
    func votiveCommemorations(hour: CanonicalHour, day: Int, month: Int, year: Int, votivePath: String) -> [Commemoration] {
        let next = Computus.addDays(1, day: day, month: month, year: year)
        let lauds = hour == .laudes
        // The Office of the Dead is never commemorated; on 24 December the vigil is the
        // season's office, not the Advent feria, and ends before Vespers.
        func entries(day: Int, month: Int, year: Int, ind: Int) -> [Commemoration] {
            runnersUp(day: day, month: month, year: year, winnerPath: votivePath, ind: ind)
                .filter { !has($0.rank.title, "Defunctorum") && !((month, day) == (12, 24) && isAdventOrLentFeria($0)) }
        }
        let today = entries(day: day, month: month, year: year, ind: lauds ? 2 : 3)
        let tomorrow = lauds ? [] : entries(day: next.day, month: next.month, year: next.year, ind: 1)
        return context.editio == .e1954 && context.rite == .romanus
            ? divinoAfflatuVotive(
                today: today, tomorrow: tomorrow, lauds: lauds, votivePath: votivePath, anticipated: Computus.dayOfWeek(day: day, month: month, year: year) == 6,
                following: Occurrence(corpus: corpus, context: context, calendar: calendar).resolve(day: next.day, month: next.month, year: next.year)?.winningPath
            )
            : votive1960(today: today, tomorrow: tomorrow, lauds: lauds, votivePath: votivePath)
    }

    /// The commemoration that gives Prime its versicle and, before 1955, the hymns their
    /// doxology: the first of those said that has one, else the season's (*Divino Afflatu*,
    /// Titulus VIII, n. 1). `asDO`: the day's temporal office where it was commemorated, else
    /// its winner, commemorated or not (`horascommon.pl:1796-1807`).
    func votiveCommemoratio(
        hour: CanonicalHour, day: Int, month: Int, year: Int, votivePath: String, dayWinnerPath: String, asDO: Bool
    ) -> Commemoration? {
        let evening = hour == .vesperae || hour == .completorium
        guard asDO else {
            return votiveCommemorations(hour: evening ? .vesperae : .laudes, day: day, month: month, year: year, votivePath: votivePath)
                .first { has(rule($0), "Doxology=") }
        }
        let first: Commemoration?
        if evening, context.editio == .e1954 {
            let vespers = divinoAfflatuVespers(day: day, month: month, year: year)
            first = vespers?.concurrent ?? vespers?.commemorations.first { $0.winnersSection == nil && $0.ind == 3 }
        } else {
            first = primeCommemoration(day: day, month: month, year: year)
        }
        // Our Lady on Saturday leaves the feria out of `$commemoratio`.
        if !dayWinnerPath.contains("C10"), let first, first.path.hasPrefix("Tempora") { return first }
        let resolver = SectionResolver(corpus: corpus, context: context)
        return OfficeRank(rankFieldValue: resolver.resolveRank(path: dayWinnerPath)).map { Commemoration(path: dayWinnerPath, rank: $0, ind: 2) }
    }

    /// The office whose lesson is a votive Commune's ninth before 1955 (`Help/Rubrics/R09.txt`,
    /// nn. 9-10; `R26.txt`, n. 3): the homily of a commemorated Sunday, feria or vigil, else
    /// the life of the worthiest saint commemorated; never a day within an octave.
    func votivesNinthLesson(day: Int, month: Int, year: Int, votivePath: String) -> String? {
        let said = votiveCommemorations(hour: .laudes, day: day, month: month, year: year, votivePath: votivePath)
            .filter { $0.winnersSection == nil }
        let resolver = SectionResolver(corpus: corpus, context: context)
        let homily = said.first { entry in
            guard isTemporal(entry) ? isSunday(entry) || !has(entry.rank.title, "octav") : has(entry.rank.title, "Vigilia") else { return false }
            return resolver.sectionExists(path: entry.path, section: "Lectio7")
                || has(resolver.resolve(path: entry.path, section: "Lectio1"), #"!(Matt|Mar[ck]|Lu[ck]e?|Jo[ah]n+e?s?|Ioannes)\s+[0-9]+:"#)
        }
        return (homily ?? said.first { !isTemporal($0) && !has($0.rank.title, "infra octav") })?.path
    }

    private func has(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private func rule(_ entry: Commemoration) -> String {
        let resolver = SectionResolver(corpus: corpus, context: context)
        return resolver.sectionExists(path: entry.path, section: "Rule") ? resolver.resolve(path: entry.path, section: "Rule") : ""
    }

    private func isTemporal(_ entry: Commemoration) -> Bool { entry.path.hasPrefix("Tempora") }

    private func isSunday(_ entry: Commemoration) -> Bool {
        isTemporal(entry) && (has(entry.path, #"-0[a-z]?$"#) || has(entry.rank.title, "Dominica"))
    }

    /// A feria of Advent or of Lent, Passiontide and Holy Week included.
    private func isAdventOrLentFeria(_ entry: Commemoration) -> Bool {
        isTemporal(entry) && !isSunday(entry) && !isTemporalFeast(entry) && has(entry.path, #"/(Adv|Quad[1-6]-|Quadp3-[3-6])"#)
    }

    /// A feast kept in the temporal cycle: the Seven Sorrows in Passion week.
    private func isTemporalFeast(_ entry: Commemoration) -> Bool {
        isTemporal(entry) && !isSunday(entry) && !has(entry.rank.title, #"Feria|Sabbat|octav|Vigilia|Quat+uor|Rogatio|\bDie"#)
    }

    /// An office with no first or no second Vespers.
    private func lacksVespers(_ entry: Commemoration, first: Bool) -> Bool {
        let title = entry.rank.title
        if has(title, "Vigilia") || has(rule(entry), first ? "No prima vespera" : "No secunda vespera") { return true }
        return first && isTemporal(entry) && !isSunday(entry) && !has(title, "infra octav") && has(title, "Feria|Sabbato|Quat+uor|Rogatio")
    }

    /// An office of the same person as the votive excludes it (1960, n. 112 d; 1954,
    /// Titulus VI, n. 4).
    private func isOfOurLady(_ entry: Commemoration) -> Bool { has(entry.rank.communeReference, "C1[01]") }

    // MARK: - 1960

    private func votive1960(today: [Commemoration], tomorrow: [Commemoration], lauds: Bool, votivePath: String) -> [Commemoration] {
        let ofOurLady = votivePath.contains("C11"), ofTheLord = votivePath.contains("C8")
        let sundayTomorrow = tomorrow.contains(where: isSunday)
        /// n. 16: a feast of the Lord takes a II class Sunday's place, with all its rights, and
        /// the Sunday isn't commemorated (Christ the King, the Transfiguration).
        func isInSundaysPlace(_ entry: Commemoration) -> Bool {
            !isTemporal(entry) && entry.rank.numericPrecedence >= 5 && has(rule(entry), "Festum Domini")
                && (entry.ind == 1 ? tomorrow : today).contains { isSunday($0) && $0.rank.numericPrecedence < 6 }
        }
        func privileged(_ entry: Commemoration) -> Bool {
            if ofOurLady, isOfOurLady(entry) { return false }
            // n. 112 a-b: the Dedication, a feast of the Lord, excludes a Sunday and another
            // feast of his.
            if ofTheLord, isSunday(entry) || has(rule(entry), "Festum Domini") { return false }
            if entry.ind != 2, lacksVespers(entry, first: entry.ind == 1) { return false }
            // The Sunday's first Vespers end the week's feria.
            if entry.ind == 3, sundayTomorrow, isTemporal(entry), !isSunday(entry), entry.rank.numericPrecedence < 6 { return false }
            if isSunday(entry) || entry.rank.numericPrecedence >= 6 || isInSundaysPlace(entry) { return true }
            guard entry.ind != 1 else { return false }
            return isAdventOrLentFeria(entry) || has(entry.path, #"/Nat(2[6-9]|3[01])"#)
                || (lauds && has(entry.rank.title, "Quat+uor Temp.*Sept"))
        }
        // n. 113: the season's first, then by the table of precedence; n. 114: one is left.
        let kept = (today + tomorrow).filter(privileged)
        let season = kept.first(where: isInSundaysPlace) ?? kept.first { isSunday($0) } ?? kept.first(where: isTemporal)
        return (season ?? kept.max { $0.rank.numericPrecedence < $1.rank.numericPrecedence }).map { [$0] } ?? []
    }

    // MARK: - 1954

    /// The privileged octave a title names (Titulus III, n. 2): the Lord's feasts of the I
    /// class. Not the Nativity of St John or of Our Lady.
    private func privilegedOctave(named title: String) -> String? {
        guard has(title, "octav|Quat+uor Temporum Pentec|Sabbato in Albis"), !has(title, "post octav") else { return nil }
        for name in ["Epiph", "Corporis", "Cordis", "Ascens", "Pasch", "Pentec"] where has(title, name) { return name }
        return has(title, "Albis") ? "Pasch" : has(title, "Nativitatis(?! (S\\.|Beat))") ? "Nativitatis" : nil
    }

    private func privilegedOctave(_ entry: Commemoration) -> String? {
        isSunday(entry) ? nil : privilegedOctave(named: entry.rank.title)
    }

    private func octaveOrder(_ octave: String, title: String) -> Int {
        if has(title, "in octava ") { return 3 }
        return ["Nativitatis", "Ascens", "Cordis"].contains(octave) ? 7 : 2
    }

    /// The order of Titulus VII, n. 5; `nil` for an office that isn't commemorated.
    private func divinoAfflatuOrder(_ entry: Commemoration) -> Int? {
        let rank = entry.rank.numericPrecedence, title = entry.rank.title
        if isSunday(entry) || entry.path.hasSuffix("01-05") { return 1 }
        if let octave = privilegedOctave(entry) { return octaveOrder(octave, title: title) }
        if has(title, "post Octavam Ascensionis") { return 9 }
        // The greater ferias: of Advent and Lent, the Ember days, Monday in Rogation week. The
        // vigils of Christmas and of Pentecost are doubles or semidoubles at Lauds.
        if isAdventOrLentFeria(entry) || entry.path.hasSuffix("12-24") || (isTemporal(entry) && has(title, "Quat+uor|Feria Secunda in Rogatio|Vigilia Pentec")) {
            return 10
        }
        if isTemporal(entry), !isTemporalFeast(entry) { return nil }
        if has(title, "Vigilia") || has(title, "infra octav") || rank < 2 { return nil }
        // A double of the I or II class would be transferred.
        guard rank < 5 else { return nil }
        return has(title, "in octava ") ? 3 : rank >= 4 ? 4 : rank >= 3 ? 5 : 6
    }

    /// The Sunday, octave or feria that a temporal office brings with it, in its own
    /// `[Commemoratio…]` section: the octave under the Sunday after the Ascension, the first
    /// Sunday after Pentecost under the Trinity, the feria under the Seven Sorrows.
    private func broughtBy(_ entry: Commemoration) -> (order: Int, octave: String?, entry: Commemoration)? {
        guard isTemporal(entry) else { return nil }
        let office = OccurrenceResult(sanctoralWins: false, winningPath: entry.path, winningRank: entry.rank, isSunday: isSunday(entry))
        guard let own = winnersOwnCommemoration(
            office: office, vespera: entry.ind, octvespera: 0, resolver: SectionResolver(corpus: corpus, context: context)
        ) else { return nil }
        if let octave = privilegedOctave(named: own.heading) { return (octaveOrder(octave, title: own.heading), octave, own.commemoration) }
        if has(own.heading, "Dominic") { return (1, nil, own.commemoration) }
        // At first Vespers the feria is today's own.
        if has(own.heading, "Feri"), entry.ind != 1 { return (10, nil, own.commemoration) }
        return nil
    }

    private func divinoAfflatuVotive(
        today: [Commemoration], tomorrow: [Commemoration], lauds: Bool, votivePath: String, anticipated: Bool, following: String?
    ) -> [Commemoration] {
        let ofOurLady = votivePath.contains("C11")
        let excluded = { (entry: Commemoration) in ofOurLady && self.isOfOurLady(entry) }
        var keyed: [(order: Int, octave: String?, entry: Commemoration)] = []
        func add(_ entry: Commemoration, order: Int) {
            keyed.append((order, privilegedOctave(entry), entry))
            if let brought = broughtBy(entry) { keyed.append(brought) }
        }
        // The office that follows, first, whatever its rank (n. 5); under a I class one, it
        // alone and the Sunday.
        let followingIsFirstClass = tomorrow.contains {
            $0.path == following && $0.rank.numericPrecedence >= 6 && !lacksVespers($0, first: true)
                && !has($0.rank.title, #"in octava |(Feria \w+|Sabbato|Die (IV|V|VI|VII)) infra octav"#)
        }
        for entry in tomorrow where !excluded(entry) && !lacksVespers(entry, first: true) {
            let concurrent = entry.path == following
            if followingIsFirstClass, !concurrent, !isSunday(entry) { continue }
            let order = divinoAfflatuOrder(entry)
            if concurrent, order != nil || entry.rank.numericPrecedence >= 5 { add(entry, order: 0); continue }
            guard let order, order != 10 else { continue }
            add(entry, order: order)
        }
        let sundayTomorrow = tomorrow.contains(where: isSunday)
        for entry in today where !excluded(entry) {
            guard let order = divinoAfflatuOrder(entry) else { continue }
            if lauds { add(entry, order: order); continue }
            // At Vespers of the occurring offices only the Sunday (not one anticipated on
            // Saturday), a privileged octave and the feria of Advent or Lent: the doubles are at
            // Lauds only, and so are the Ember and Rogation days (Notanda, n. 15).
            if let brought = broughtBy(entry), brought.order == 10, !sundayTomorrow { keyed.append(brought) }
            guard !lacksVespers(entry, first: false),
                isSunday(entry) ? !anticipated : privilegedOctave(entry) != nil || isAdventOrLentFeria(entry)
            else { continue }
            // Before a Sunday the week's office ends.
            if sundayTomorrow, isTemporal(entry), !isSunday(entry) { continue }
            add(entry, order: order)
        }
        // An octave is said once, as the office that follows has it.
        var octaves = Set<String>()
        keyed = keyed.filter { item in item.octave.map { octaves.insert($0).inserted } ?? true }
        return keyed.enumerated().sorted { a, b in
            if a.element.order != b.element.order { return a.element.order < b.element.order }
            let ra = a.element.entry.rank.numericPrecedence, rb = b.element.entry.rank.numericPrecedence
            return ra == rb ? a.offset < b.offset : ra > rb
        }.map(\.element.entry)
    }
}

extension HourAssembler {

    /// The commemorations said after a votive Commune's collect, one conclusion at the end.
    func assembleVotiveCommemorations(
        day: Int, month: Int, year: Int, winner: OccurrenceResult, resolver: SectionResolver, macroContext: MacroContext,
        englishResolver: SectionResolver?
    ) -> [Unit] {
        let blocks = Commemorations(corpus: corpus, context: context, calendar: calendar)
            .votiveCommemorations(hour: macroContext.hour, day: day, month: month, year: year, votivePath: winner.winningPath)
            .compactMap {
                $0.winnersSection != nil ? winnersSectionUnits(
                    $0, weekName: macroContext.seasonWeekName, dayOfWeek: macroContext.dayOfWeek, day: day, month: month, year: year,
                    resolver: resolver, englishResolver: englishResolver, officeTitle: winner.winningRank.title
                ) : commemorationUnits(
                    for: $0, ind: $0.ind, weekName: macroContext.seasonWeekName, dayOfWeek: macroContext.dayOfWeek,
                    day: day, month: month, year: year, resolver: resolver, englishResolver: englishResolver,
                    officeTitle: $0.rank.title
                )
            }
            .filter { !$0.isEmpty }
            .map { context.editio == .e1954 ? Self.droppingInnerConclusion($0) : $0 }
        return blocks.enumerated().flatMap { index, block in
            index == blocks.count - 1 ? block : Self.droppingCollectConclusion(block)
        }
    }
}
