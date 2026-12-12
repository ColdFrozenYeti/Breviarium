import Foundation

/// Which Vespers is actually prayed on a given evening: today's own office, or
/// tomorrow's first Vespers pre-empting it — `docs/rubrics-1960-vespers.md` §3, the
/// practical consequence `CLAUDE.md` names directly ("Selecting a date and opening
/// Vespers gives what is prayed on that evening, including first Vespers of the next
/// day where the 1960 rubrics require it").
public struct ConcurrenceResult: Sendable {
    public var isFirstVespersOfTomorrow: Bool
    /// Whichever office's Vespers is actually prayed — tomorrow's if
    /// `isFirstVespersOfTomorrow`, otherwise today's.
    public var vespersOffice: OccurrenceResult
    /// Before 1955, *a capitulo de sequenti*: today's office, whose antiphons and psalms
    /// are said before tomorrow's chapter.
    public var aCapitulo: OccurrenceResult? = nil
}

/// Decides first-vs-second Vespers by running `Occurrence` for both today and tomorrow.
/// Ports the **1960-specific** threshold rule from `horascommon.pl` (quoted in the
/// rubrics doc): first Vespers is suppressed unless tomorrow's rank clears a threshold
/// that's 5 (II. classis) when tomorrow is a Sunday, or today is a Saturday and
/// tomorrow's a *Festum Domini* — 6 (I. classis) otherwise. Also ports two further,
/// version-independent exclusions from the same `horascommon.pl` condition: an explicit
/// `"No prima vespera"` flag some office files' `[Rule]` sets directly, and the
/// Feria/Sabbato/Vigilia/Quatuor title-text exclusion (with its own override
/// exceptions for days within an octave, the Epiphany vigil, and Sundays).
///
/// **Explicitly not covered** (the same `horascommon.pl` condition has several more
/// branches this pass doesn't port): the 1955-specific and Barroux-specific thresholds
/// (irrelevant — this project only ever renders "Rubrics 1960 - 1960"), the
/// infra-octavam/Paschaltide/1-January/C10 exclusions. Flagged rather than silently
/// assumed handled; a real gap here should surface as an oracle diff once M4's fixture
/// generation exists to check against.
public struct Concurrence {
    public var corpus: OfficeCorpus
    public var context: ConditionalContext
    public var calendar: SanctoralCalendar

    public init(corpus: OfficeCorpus, context: ConditionalContext, calendar: SanctoralCalendar) {
        self.corpus = corpus
        self.context = context
        self.calendar = calendar
    }

    public func resolve(day: Int, month: Int, year: Int) -> ConcurrenceResult? {
        if context.editio == .e1954 {
            guard let da = Commemorations(corpus: corpus, context: context, calendar: calendar).divinoAfflatuVespers(day: day, month: month, year: year)
            else { return nil }
            return ConcurrenceResult(isFirstVespersOfTomorrow: da.isFirstVespers, vespersOffice: da.office, aCapitulo: da.aCapitulo)
        }
        let occurrenceEngine = Occurrence(corpus: corpus, context: context, calendar: calendar)
        guard var today = occurrenceEngine.resolve(day: day, month: month, year: year) else { return nil }
        // `horascommon.pl:338`, "Simplex end after None": a Dominican Simplex saint (Bl. Jane
        // of Aza, 1.2, on Friday 8 August 2025) has no second Vespers; the feria's follow.
        // (1960's ranks have no Simplex that wins a day.)
        if context.rite == .dominicanus, today.winningPath.hasPrefix("Sancti"), today.winningRank.numericPrecedence < 2,
            !(month == 1 && day > 6 && day < 13)
        {
            let temporalPath = Occurrence.temporalPath(day: day, month: month, year: year, calendar: calendar, corpus: corpus, context: context)
            if let temporalRank = OfficeRank(rankFieldValue: SectionResolver(corpus: corpus, context: context).resolveRank(path: temporalPath)) {
                today = OccurrenceResult(sanctoralWins: false, winningPath: temporalPath, winningRank: temporalRank, isSunday: today.isSunday)
            }
        }

        let tomorrowDate = Computus.addDays(1, day: day, month: month, year: year)
        guard var tomorrow = occurrenceEngine.resolve(day: tomorrowDate.day, month: tomorrowDate.month, year: tomorrowDate.year)
        else {
            return ConcurrenceResult(isFirstVespersOfTomorrow: false, vespersOffice: today)
        }

        let resolver = SectionResolver(corpus: corpus, context: context)

        // `horascommon.pl:314-315`'s own named, narrow special case, inside
        // `occurrence()`'s own "$tomorrow" branch (evaluating what *tomorrow's* own
        // winner would be, from today's own date): "ensure the Dominica IV adventus
        // win in case it has a '1st Vespers' on Dec 23" -- `$month == 12 && $day ==
        // 23` (today's own date, at the point this branch runs) zeroes tomorrow's own
        // sanctoral candidate entirely (`$srank = ''`), forcing tomorrow's occurrence
        // to resolve to its temporal winner instead. In most years 24 December is
        // simply "Vigilia Nativitatis" and this never matters (the Vigil naturally
        // loses occurrence to Advent's own Sunday most years anyway) -- but confirmed
        // real for 23-24 December 2028, the rare year the 4th Sunday of Advent falls
        // on Christmas Eve itself: the Vigil's own rank (6.9, `Sancti/12-24s`) would
        // otherwise numerically outrank Advent IV (6, `Tempora/Adv4-0`) at the ordinary
        // occurrence level, but the real fixture's own title is "Dominica IV Adventus
        // ~ I. classis", not the Vigil. This project's `Occurrence.resolve` has no
        // knowledge of "which date is being asked about as *tomorrow*" (it just
        // resolves whichever date it's given), so this narrow exclusion is applied
        // here in `Concurrence` instead, re-deriving tomorrow's own occurrence from
        // its temporal path alone -- gated tightly enough (one specific trigger date
        // per year) that it can't affect any other date's own occurrence, including a
        // direct query of 24 December itself as "today" rather than reached via this
        // specific Dec-23 pre-emption check.
        if day == 23, month == 12, tomorrow.winningPath.hasPrefix("Sancti") {
            let temporalPath = Occurrence.temporalPath(
                day: tomorrowDate.day, month: tomorrowDate.month, year: tomorrowDate.year, calendar: calendar, corpus: corpus, context: context
            )
            if let temporalRank = OfficeRank(rankFieldValue: resolver.resolveRank(path: temporalPath)) {
                tomorrow = OccurrenceResult(sanctoralWins: false, winningPath: temporalPath, winningRank: temporalRank, isSunday: tomorrow.isSunday)
            }
        }

        let tomorrowRule = resolver.resolve(path: tomorrow.winningPath, section: "Rule")

        if hasNoPrimaVespera(tomorrowRule) || isExcludedByTitle(tomorrow.winningRank.title) {
            return ConcurrenceResult(isFirstVespersOfTomorrow: false, vespersOffice: today)
        }

        // `horascommon.pl:1072-1076`'s own "two concurrent Tempora" branch includes an
        // unconditional trigger: when *neither* today's nor tomorrow's winning office is
        // sanctoral (and tomorrow isn't the BVM-in-Sabbato Commune, `C10`, a separate
        // special case), today's own Rule saying `"No secunda vespera"` forces tomorrow's
        // first Vespers to win outright, regardless of rank. Only this one, narrow
        // trigger is ported here -- the branch's *other* disjunct (`$crank >= $rank`,
        // a non-strict rank comparison) sits inside a much larger real if/elsif cascade
        // (`horascommon.pl:965-1072`) this project doesn't otherwise port, and two
        // existing synthetic (non-fixture) unit tests assume the ordinary
        // Sunday/Festum-Domini threshold cascade below still applies to an ordinary
        // temporal-vs-temporal rank comparison -- unconfirmed either way against a real
        // fixture, so left alone rather than guessed at. Confirmed real for 26 April
        // 2025 (Sabbato in Albis, within the Easter Octave): its own
        // `Tempora/Pasc0-6.txt` `[Rule]` includes exactly "No secunda Vespera", forcing
        // Low Sunday's first Vespers to win outright even though Low Sunday's own
        // 1960-conditioned rank (6) is numerically *lower* than today's own (6.9) --
        // the generic threshold cascade below (which requires tomorrow to strictly
        // *outrank* today) would otherwise wrongly keep today's own second Vespers.
        if !today.winningPath.hasPrefix("Sancti"), !tomorrow.winningPath.hasPrefix("Sancti"), !tomorrow.winningPath.contains("C10") {
            var todayRule = resolver.resolve(path: today.winningPath, section: "Rule")
            // The Dominican Easter Saturday (`TemporaOP/Pasc0-6`) takes its rule from its
            // Monday's file, without "No secunda Vespera"; DO fails to read its rank and
            // gives Low Sunday's first Vespers, as the Roman office's rule does (11 April 2026).
            if today.winningPath.hasPrefix("TemporaOP/Pasc0-6") {
                todayRule += "\n" + resolver.resolve(path: "Tempora/Pasc0-6", section: "Rule")
            }
            if todayRule.range(of: "No secunda vespera", options: .caseInsensitive) != nil {
                return ConcurrenceResult(isFirstVespersOfTomorrow: true, vespersOffice: tomorrow)
            }
        }

        // `horascommon.pl:887-891`: before 1955 Ash Wednesday gave way at second Vespers to a
        // Duplex (`$rank = 2.99`), and `$version !~ /1960|1955/` keeps that for the Order's
        // "… - 1962": St Thomas Aquinas on the Thursday after (7 March 2030) takes first
        // Vespers, Ash Wednesday commemorated. A feria tomorrow has no first Vespers,
        if context.rite == .dominicanus, TemporalCycle.weekName(day: day, month: month, year: year) == "Quadp3",
            Computus.dayOfWeek(day: day, month: month, year: year) == 3,
            // and only a feast with first Vespers: under `/196/` a I. classis one
            // (`horascommon.pl:973-977`; St Matthias, II. classis, on 24 February 2039 has none).
            tomorrow.winningPath.hasPrefix("Sancti"), tomorrow.winningRank.numericPrecedence >= 6
        {
            return ConcurrenceResult(isFirstVespersOfTomorrow: true, vespersOffice: tomorrow)
        }

        // `horascommon.pl:1177`: Christmas and 1 January take first Vespers outright, unless
        // the "nihil de sequenti" case before it holds (an I. classis today against a
        // tomorrow below I. classis). The Dominican Christmas has rank 6.9, as its Vigil does
        // (its 7 is `(rubrica 1960)`): 24 December 2026.
        if tomorrow.winningPath.range(of: "12-25|01-01", options: .regularExpression) != nil {
            let todayDayOfWeek = Computus.dayOfWeek(day: day, month: month, year: year)
            let nihilDeSequenti = today.winningRank.numericPrecedence >= (todayDayOfWeek < 6 ? 6 : 7)
                && tomorrow.winningRank.numericPrecedence < 6
            if !nihilDeSequenti { return ConcurrenceResult(isFirstVespersOfTomorrow: true, vespersOffice: tomorrow) }
        }

        let todayIsSaturday = Computus.dayOfWeek(day: day, month: month, year: year) == 6
        let tomorrowIsFestumDomini = tomorrowRule.range(of: "Festum Domini", options: .caseInsensitive) != nil
        // `horascommon.pl:976-977` keys the lower threshold off tomorrow's *title*
        // (`$cwrank[0] =~ /Dominica/i`), not its weekday. The two differ when Christmas
        // falls on a Sunday: "Dominica Infra Octavam Nativitatis" is then kept on Friday
        // 30 December (`Tabulae/Transfer/b.txt`/`g.txt`, `12-30=Tempora/Nat1-0`), and
        // its rank of 5.4 clears only the Sunday threshold. Confirmed real for 29
        // December 2033 and 2039: "Dominica Infra Octavam Nativitatis ~ II. classis
        // Vespera de sequenti.", where this project kept 29 December's own Vespers.
        let tomorrowIsDominica = tomorrow.winningRank.title.range(of: "Dominica", options: .caseInsensitive) != nil
        let threshold: Double = (tomorrowIsDominica || (todayIsSaturday && tomorrowIsFestumDomini)) ? 5 : 6

        // "In 1960, in concurrence of days of equal rank, the preceding takes
        // precedence" (`horascommon.pl:1241-1242`'s own comment, `$rank >= $crank`,
        // where by that point in the real cascade `$rank`/`$crank` are today's/
        // tomorrow's) -- clearing the ordinary threshold above isn't enough on its own
        // when today's own rank is just as high (real case: the Annunciation and
        // St Joseph, both transferred by `SanctoralCalendar`'s transfer-table lookup
        // onto consecutive days in 2035, both I. classis). Not the full real cascade
        // (`horascommon.pl:1130-1332` has many more specific exclusions this pass
        // doesn't attempt), just this one confirmed, named case.
        let firstVespers = tomorrow.winningRank.numericPrecedence >= threshold
            && (tomorrow.winningRank.numericPrecedence > today.winningRank.numericPrecedence
                || precedingYieldsToSundayOrFeastOfTheLord(
                    day: day, month: month, year: year, today: today, tomorrow: tomorrow,
                    tomorrowIsDominica: tomorrowIsDominica, tomorrowIsFestumDomini: tomorrowIsFestumDomini, resolver: resolver
                ))
        return ConcurrenceResult(
            isFirstVespersOfTomorrow: firstVespers,
            vespersOffice: firstVespers ? tomorrow : today
        )
    }

    /// `horascommon.pl:1161-1170`'s second disjunct, which the Perl checks *before* the
    /// 1960 "equal rank, the preceding takes precedence" tie-break (`:1242`): when
    /// tomorrow is a Sunday or a Feast of the Lord, and today is too (`$wrank[0] =~
    /// /Dominica/i || $winner{Rule} =~ /Festum Domini/i`), tomorrow gets first Vespers
    /// even at equal rank. (The same disjunct's first alternative, `$rank < ($crank >= 6
    /// ? 6 : 5)`, already implies `crank > rank` once the threshold is cleared, so it
    /// needs nothing extra here.) Only reached when the two days are not both temporal:
    /// `:1063`'s "two concurrent Tempora" branch comes first and decides by `$crank >=
    /// $rank` alone.
    ///
    /// The Perl's preceding "nihil de sequenti" branch (`:1136-1152`) is checked first
    /// and keeps today's Vespers instead. Its disjuncts that can still apply once the
    /// threshold is cleared are ported as guards: an I. classis day (on a Saturday, only
    /// rank 7) against a tomorrow below I. classis; a Feast of the Lord of II. classis or
    /// higher against a II. classis Sunday outside `Nat1`; and the named Sacred-Heart-
    /// before-Precious-Blood case (GitHub #4586).
    ///
    /// Confirmed real for 1 July 2038: the Precious Blood (`Sancti/07-01`, rank 6,
    /// "Festum Domini") is followed by the Sacred Heart (`Tempora/Pent02-5`, rank 6,
    /// "Festum Domini"). The real fixture reads "Sacratissimi Cordis Domini Nostri Jesu
    /// Christi ~ I. classis Vespera de sequenti; nihil de præcedenti"; this project had
    /// kept the Precious Blood's second Vespers on the equal-rank tie-break.
    private func precedingYieldsToSundayOrFeastOfTheLord(
        day: Int, month: Int, year: Int, today: OccurrenceResult, tomorrow: OccurrenceResult,
        tomorrowIsDominica: Bool, tomorrowIsFestumDomini: Bool, resolver: SectionResolver
    ) -> Bool {
        let bothTemporal = !today.winningPath.hasPrefix("Sancti") && !tomorrow.winningPath.hasPrefix("Sancti")
            && !tomorrow.winningPath.contains("C10")
        guard !bothTemporal, tomorrowIsDominica || tomorrowIsFestumDomini else { return false }
        let todayRule = resolver.resolve(path: today.winningPath, section: "Rule")
        let todayIsFestumDomini = todayRule.range(of: "Festum Domini", options: .caseInsensitive) != nil
        let todayIsDominica = today.winningRank.title.range(of: "Dominica", options: .caseInsensitive) != nil
        guard todayIsDominica || todayIsFestumDomini else { return false }

        let rank = today.winningRank.numericPrecedence
        let crank = tomorrow.winningRank.numericPrecedence
        let weekday = Computus.dayOfWeek(day: day, month: month, year: year)
        if rank >= (weekday < 6 ? 6 : 7), crank < 6 { return false }
        let todayWeek = TemporalCycle.weekName(day: day, month: month, year: year)
        if tomorrowIsDominica, !todayWeek.hasPrefix("Nat1"), crank <= 5, rank >= 5, todayIsFestumDomini { return false }
        if today.winningPath.contains("Pent02-5"), tomorrow.winningPath.contains("07-01") { return false }
        return true
    }

    private func hasNoPrimaVespera(_ rule: String) -> Bool {
        rule.range(of: "No prima vespera", options: .caseInsensitive) != nil
    }

    private func isExcludedByTitle(_ title: String) -> Bool {
        let excludedPattern = "Feria|Sabbato|Vigilia|Quat[t]*uor"
        let overridePattern = "in Vigilia Epi|in octava|infra octavam|Dominica"
        guard let excluded = try? Regex("(?i)\(excludedPattern)"), (try? excluded.firstMatch(in: title)) != nil
        else { return false }
        guard let override = try? Regex("(?i)\(overridePattern)") else { return true }
        return (try? override.firstMatch(in: title)) == nil
    }
}
