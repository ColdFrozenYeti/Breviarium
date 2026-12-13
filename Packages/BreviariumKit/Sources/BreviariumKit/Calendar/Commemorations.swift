import Foundation

/// One office carried as a commemoration alongside the Vespers actually prayed.
public struct Commemoration: Equatable, Sendable {
    public var path: String
    public var rank: OfficeRank
    /// The commemorated office's own natural Vespers index (1 or 3), for looking up its
    /// `Ant`/`Versum`/`Oratio N` fields — **not** necessarily the same index as the
    /// office actually being prayed tonight (`MacroContext.isFirstVespers`). Ports the
    /// real Perl's own `$cvespera` (`getcommemoratio`'s second argument,
    /// `horascommon.pl`): every commemoration this project builds comes from either
    /// *today's* own date (always `3`, its natural second-Vespers occasion —
    /// `@commemoentries` in the real Perl, always processed at `$cv == 3`) or
    /// *tomorrow's* (always `1` — `@ccommemoentries`, always processed at `$cv == 1`),
    /// regardless of which of the two days' offices is the one actually winning
    /// tonight. Confirmed the two never simply track the winner's own index: 31 May
    /// 2025 (Beatæ Mariæ Virginis Reginæ, II. classis, winning its own Vespers at
    /// `ind == 3` under the 1960 "equal rank, the preceding takes precedence" tie-break)
    /// commemorates tomorrow's own Sunday after Ascension using *that Sunday's own*
    /// `[Ant 1]` ("Cum vénerit Paráclitus...", confirmed against the real fixture) —
    /// not `[Ant 3]` ("Hæc locútus sum vobis...", this project's own wrong rendering
    /// before this field existed, reusing the winning office's own `ind` for every
    /// commemoration regardless of source).
    public var ind: Int
    /// Before 1955, the Vespers winner's own `[Commemoratio]` section that brings this
    /// commemoration (`orationes.pl:265-334`), said from that section as `getrefs` reads
    /// it: `path` is then the winner's file. `Tempora/Pasc6-0`'s `@Tempora/Pasc5-4:Oratio`
    /// (the Ascension's octave under the Sunday after it).
    public var winnersSection: String? = nil
    /// An `@file:Oratio` reference's substitutions, applied to the antiphon, the versicle
    /// and the collect (`getrefs`, `orationes.pl:1098-1100`), in each language.
    public var substitutions: String? = nil
    public var englishSubstitutions: String? = nil
}

/// Decides which offices are commemorated at the Vespers `Concurrence` says is actually
/// prayed on a given evening -- a port of the closing two blocks of `concurrence()`
/// (`horascommon.pl:1336-1462`), filtered to the branches `"Rubrics 1960 - 1960"` takes.
/// `docs/rubrics-1960-vespers.md` §2 is the full citation-by-citation reading this
/// implements; read that first if any of the four cases below looks surprising.
///
/// The four cases, matched to the doc's §2a/§2b:
/// - Today's own second Vespers wins: tomorrow's office is **never** commemorated via
///   the ordinary ranklimit-filtered mechanism (a real 1960 simplification, not an
///   omission -- see `resolve(day:month:year:)`) -- except for the one confirmed,
///   *unconditional* exception when today only won because of an equal-rank tie
///   (`tomorrowsTiedFirstVespersCandidate`). Today's own runners-up (a losing Feria, or a
///   lower-priority saint) still are, filtered by `ownVespersRanklimit`/
///   `ownVespersCommemorations`.
/// - Tomorrow's first Vespers pre-empts today's: the *displaced* office (today's own
///   occurrence winner) is commemorated per `displacedRanklimit`, **but only when
///   tomorrow pre-empted by outright numeric rank superiority** -- when tomorrow instead
///   won via the Sunday/Festum-Domini-specific threshold, today's own winner isn't a
///   candidate at all (see `resolve(day:month:year:)`'s own citation). The winner's own
///   other runners-up follow `winnerRanklimitAndSundayOnly` regardless -- which reduces,
///   for 1960, to "only if that runner-up is itself a Sunday" (the doc explains why).
public struct Commemorations {
    public var corpus: OfficeCorpus
    public var context: ConditionalContext
    public var calendar: SanctoralCalendar

    /// Rank values `horascommon.pl` exempts from every rank-threshold check in this
    /// function ("Feria privilegiata" and similar always-survive fine-grained ranks).
    private static let privilegedRanks: Set<Double> = [1.15, 2.1, 2.99, 3.9]

    public init(corpus: OfficeCorpus, context: ConditionalContext, calendar: SanctoralCalendar) {
        self.corpus = corpus
        self.context = context
        self.calendar = calendar
    }

    /// Beta 2: the commemorations at Lauds, the day's own occurrence runners-up
    /// (`occurrence()`'s `@commemoentries`) at their Lauds index 2, with the same Sunday
    /// and 1960 eligibility filters as at Vespers but none of the Vespers-only ones.
    public func laudsCommemorations(day: Int, month: Int, year: Int) -> [Commemoration] {
        guard let winner = Occurrence(corpus: corpus, context: context, calendar: calendar).resolve(day: day, month: month, year: year)
        else { return [] }
        return runnersUp(day: day, month: month, year: year, winnerPath: winner.winningPath, ind: 2)
    }

    /// The commemorations for the Vespers actually prayed on the evening of `day`, as
    /// decided by `Concurrence.resolve(day:month:year:)`.
    public func resolve(day: Int, month: Int, year: Int) -> [Commemoration] {
        if context.editio == .e1954 { return divinoAfflatuVespers(day: day, month: month, year: year)?.commemorations ?? [] }
        let concurrence = Concurrence(corpus: corpus, context: context, calendar: calendar)
        guard let result = concurrence.resolve(day: day, month: month, year: year) else { return [] }

        guard result.isFirstVespersOfTomorrow else {
            // §2a: tomorrow is never commemorated here in 1960 via the ordinary
            // concurrence runner-up mechanism (`horascommon.pl:1365`'s own
            // `$version =~ /1955|196/` guard makes that `unless(...)` always true, so
            // its `push` never runs) -- only today's own runners-up survive that way.
            //
            // One confirmed exception, a *direct* single commemoration rather than that
            // filtered mechanism: "in concurrence of days of equal rank, the preceding
            // takes precedence" (`horascommon.pl:1241-1249`) explicitly sets
            // `$commemoratio = $cwinner` (tomorrow's own winner) whenever today wins
            // only because of this tie/precedence rule, not because tomorrow was
            // genuinely too low-ranked to contend. `Concurrence`'s own doc comment at
            // the equivalent check cites the same line and the same scope limit (this
            // one confirmed case, not the full real cascade).
            let candidates = droppingTemporaBeforeSunday(
                runnersUp(day: day, month: month, year: year, winnerPath: result.vespersOffice.winningPath, ind: 3),
                day: day, month: month, year: year, todayWinner: result.vespersOffice
            )
            var commemorations = ownVespersCommemorations(candidates: candidates, winnerRank: result.vespersOffice.winningRank)
            // `$commemoratio = $cwinner` is a *guaranteed* single commemoration in the
            // real Perl, not subject to the ranklimit filter `ownVespersCommemorations`
            // otherwise applies -- added unconditionally here to match, not folded into
            // the filtered pool above.
            //
            // **The same office can independently qualify through both mechanisms at
            // once** when it's itself been annually transferred *away* from today's date
            // by `SanctoralCalendar`'s own transfer table (the same mechanism that moves
            // a displaced Annunciation/St Joseph onto a later free day —
            // `SanctoralCalendar`'s own doc comment). `runnersUp` above finds it as an
            // ordinary same-day loser on its own natural date (`ind: 3`, today's own
            // occasion); `tomorrowsTiedFirstVespersCandidate` below *separately* finds it
            // again as tomorrow's own occurrence winner (`ind: 1`) once transferred onto
            // that later date — two genuinely different mechanisms that happen to name
            // the same office when a transfer is in effect. Real DO calls
            // `getcommemoratio` exactly once for such a night (confirmed by live Perl
            // instrumentation), always with the transferred `ind: 1`, never the stale
            // same-day `ind: 3` — so the same-day entry is dropped here whenever the tied
            // candidate names the same path, rather than shown twice. Confirmed real for
            // 19 March 2028 (St Joseph, `Duplex I classis` rank 6, loses occurrence to
            // "Dominica III in Quadragesima" on its own natural date and is transferred
            // to 20 March that year): the real fixture's single commemoration uses
            // `Sancti/03-19`'s own `[Ant 1]`/`[Versum 1]` ("Exsúrgens Ioseph a
            // somno.../Constítuit eum dóminum domus suæ...") — this project's engine had
            // been showing *both* that and a second, wrong commemoration block built from
            // the same office's own `[Ant 3]`/`[Versum 3]` instead.
            if let tiedTomorrow = tomorrowsTiedFirstVespersCandidate(day: day, month: month, year: year, today: result.vespersOffice) {
                commemorations.removeAll { $0.path == tiedTomorrow.path }
                commemorations.append(tiedTomorrow)
            }
            return commemorations
        }

        let occurrenceEngine = Occurrence(corpus: corpus, context: context, calendar: calendar)
        guard let today = occurrenceEngine.resolve(day: day, month: month, year: year) else { return [] }
        let tomorrowDate = Computus.addDays(1, day: day, month: month, year: year)

        // The displaced office's own commemoration candidate pool is headlined by today's
        // own occurrence winner itself -- the office that would have had Vespers tonight
        // (`$commemoratio = $winner` in the Perl, ahead of the closing `@commemoentries`
        // filter) -- **but only when tomorrow pre-empted by outright numeric superiority**
        // (`horascommon.pl:1296`'s `elsif ($crank > $rank)`). When tomorrow instead wins
        // via the Sunday/Festum-Domini-specific threshold (`:1166-1176`'s own cascade,
        // `$cwrank[0] =~ /Dominica/i || $cwinner{Rule} =~ /Festum Domini/i`), today's own
        // winner is *not* automatically a candidate at all -- confirmed the hard way,
        // against three real fixtures, after a real device test flagged this: St
        // Januarius (19 September 2026, Duplex, rank 3) shows no commemoration at all
        // when an ordinary Sunday's first Vespers pre-empts it the next evening, and
        // Advent Ember Saturday (20 December 2025, rank 4.9 -- well above this code's old
        // ranklimit of 2) shows none either. Contrast SS. Petri et Pauli (29 June),
        // I. classis and *not* itself Dominica/Festum-Domini-tagged, pre-empting an
        // *ordinary* Sunday's own second Vespers the evening before (28 June 2026): there,
        // the real fixture *does* commemorate the displaced Sunday itself
        // ("Commemoratio: Dominica V Post Pentecosten"), confirming the distinction is
        // genuinely about *why* tomorrow won, not a blanket rule either way. Only its
        // genuine runners-up (a second co-occurring saint, say) still go through the
        // ranklimit filter below regardless.
        //
        // **The exclusion is rank-gated, not blanket.** The real branch fires only when
        // `$rank < ($crank >= 6 ? 6 : 5) || $wrank[0] =~ /Dominica/i || $winner{Rule} =~
        // /Festum Domini/i` -- today's own rank below II. classis (or below I. classis,
        // when tomorrow is itself I. classis), or today itself a Sunday or Feast of the
        // Lord. An I. classis feast displaced by a I. classis Sunday escapes it and falls
        // through to `:1296`'s ordinary `$crank > $rank` branch, which *does*
        // commemorate it. Confirmed real for 19 March 2033 (St Joseph, rank 6, on the
        // Saturday before "Dominica III in Quadragesima", rank 6.9): "Vespera de
        // sequenti; commemoratio de præcedenti", "Commemoratio S. Ioseph Sponsi B.M.V.
        // Confessoris Ant. Ecce fidélis servus...". This project previously excluded the
        // displaced winner before *any* Sunday, rank regardless.
        let resolver = SectionResolver(corpus: corpus, context: context)
        let tomorrowRule = resolver.resolve(path: result.vespersOffice.winningPath, section: "Rule")
        let tomorrowIsDominicaOrFestumDomini =
            matches(result.vespersOffice.winningRank.title, "Dominica") || matches(tomorrowRule, "Festum Domini")
        let todayRule = resolver.resolve(path: today.winningPath, section: "Rule")
        let crank = result.vespersOffice.winningRank.numericPrecedence
        let precedingIsExcluded = tomorrowIsDominicaOrFestumDomini
            && (today.winningRank.numericPrecedence < (crank >= 6 ? 6 : 5)
                || matches(today.winningRank.title, "Dominica") || matches(todayRule, "Festum Domini"))

        let todayRunnersUp = droppingTemporaBeforeSunday(
            runnersUp(day: day, month: month, year: year, winnerPath: today.winningPath, ind: 3),
            day: day, month: month, year: year, todayWinner: today
        )

        // `horascommon.pl:1063-1081`, "two concurrent Tempora": when neither day's winner
        // is sanctoral (and tomorrow isn't `C10`), a separate branch decides the evening
        // before the rank cascade above is ever reached. Today's own temporal winner is
        // never `$commemoratio` there, and unless `$crank < 7 && ($crank != 6.5 &&
        // $crank != 6) && $comrank > 2 && $cwinner{Rule} !~ /no commemoratio/i`
        // (`$comrank` being today's first remaining commemoration candidate's rank),
        // `@commemoentries` is emptied outright -- the title's plain "Vespera de
        // sequenti.". Confirmed real for 7 June 2025 ("Sabbato in Vigilia Pentecostes",
        // displaced by Pentecost's own first Vespers, `$crank` 7) and 30 December 2028
        // (`Tempora/Nat30`, displaced by "Dominica Infra Octavam Nativitatis"): both real
        // fixtures read "Vespera de sequenti." with no commemoration at all.
        // `horascommon.pl:1199-1210`: on a Sunday's (or a Feast of the Lord's) first Vespers
        // that leaves nothing of today, `@commemoentries` goes too, unless today's
        // commemoration is a privileged one (1.15, 2.1, 2.99, 3.9): St Paul the Hermit,
        // commemorated under Bl. Francis de Capillas, on Saturday 15 January 2033.
        let todayCommemorationRank = todayRunnersUp.first?.rank.numericPrecedence ?? 0
        let keepsPrivilegedOnly = [1.15, 2.1, 2.99, 3.9].contains(todayCommemorationRank)
        let displacedCandidates: [Commemoration]
        let bothTemporal = !today.winningPath.hasPrefix("Sancti") && !result.vespersOffice.winningPath.hasPrefix("Sancti")
            && !result.vespersOffice.winningPath.contains("C10")
        if bothTemporal {
            // `horascommon.pl:1398-1436`: a Simplex has no second Vespers, so it is not the
            // commemorated office whose rank decides (Bl. Jane of Aza, 1.2, before Ss. Cyriacus
            // and companions, 2.2, on the Dominican 8 August 2026).
            let withVespers = todayRunnersUp.filter { [1.15, 2.1, 2.99, 3.9].contains($0.rank.numericPrecedence) || $0.rank.numericPrecedence >= 2 }
            let comrank = withVespers.first?.rank.numericPrecedence ?? 0
            let keepsSaints = crank < 7 && crank != 6.5 && crank != 6 && comrank > 2 && !matches(tomorrowRule, "no commemoratio")
            displacedCandidates = keepsSaints ? todayRunnersUp : []
        } else {
            displacedCandidates = precedingIsExcluded
                ? (context.rite == .dominicanus && !keepsPrivilegedOnly ? [] : todayRunnersUp)
                : [Commemoration(path: today.winningPath, rank: today.winningRank, ind: 3)] + todayRunnersUp
        }
        let displaced = displacedVespersCommemorations(
            candidates: displacedCandidates, displacedRank: today.winningRank, winnerRank: result.vespersOffice.winningRank
        )

        let winnerCandidates = runnersUp(
            day: tomorrowDate.day, month: tomorrowDate.month, year: tomorrowDate.year,
            winnerPath: result.vespersOffice.winningPath, ind: 1
        )
        let winnerRunnersUp = winnerRunnersUpCommemorations(candidates: winnerCandidates, winnerRank: result.vespersOffice.winningRank)

        return displaced + winnerRunnersUp
    }

    /// The one confirmed direct-commemoration case for today's own second Vespers
    /// winning outright: tomorrow's office cleared the ordinary first-Vespers rank
    /// threshold (`Concurrence`'s own threshold formula, recomputed here the same way
    /// `runnersUp` recomputes `Occurrence`'s own candidate list rather than widening its
    /// return type) but didn't actually get first Vespers only because of the "equal
    /// rank, the preceding takes precedence" tie-break (`horascommon.pl:1241-1249`,
    /// cited identically at `Concurrence`'s own check). Confirmed against the real
    /// oracle fixture for 2 April 2035 (the Annunciation, both transferred by
    /// `SanctoralCalendar`'s transfer-table lookup onto consecutive days that year,
    /// commemorating St Joseph's own transferred office the next day).
    ///
    /// Also applies `Concurrence`'s own title-based exclusion
    /// (`Feria|Sabbato|Vigilia|Quat[t]*uor`, unless overridden by `in Vigilia Epi|in
    /// octava|infra octavam|Dominica`) — this project's earlier version didn't reuse it
    /// here, only at `Concurrence.resolve`'s own separate `isFirstVespersOfTomorrow`
    /// check, so a privileged-but-still-`"Feria"`-titled office (a Holy Week weekday,
    /// every one I. classis) could still clear the rank threshold above and wrongly
    /// become a "tied" commemoration candidate. Confirmed real for 14 April 2025 (Holy
    /// Monday, `Tempora/Quad6-1`, I. classis): the real fixture shows no commemoration
    /// at all, even though tomorrow (Holy Tuesday, `Quad6-2`) is *also* I. classis and
    /// would otherwise satisfy the rank/threshold check the same way St Joseph 2035
    /// does — the difference is Holy Tuesday's own title, "Feria Tertia Hebdomadæ
    /// Sanctæ", which St Joseph's ("In festo Sancti Ioseph...") never had to contend
    /// with.
    ///
    /// Two *separate* exclusions, deliberately **not** routed through `isExcludedByTitle`
    /// (whose own `"infra octavam"` override exists for a different purpose — granting
    /// an octave day its own genuine first Vespers is correct; that's not this check):
    /// consecutive days *within the same privileged octave* never trigger this
    /// mechanism at all. Reading `horascommon.pl:965-1072`'s own outer condition in
    /// full turned up *two* independent real disjuncts that both apply here, not one —
    /// - `:984-988`: tomorrow's own title matches `"infra octavam|Vigilia Pent"` (and
    ///   not `"Dominica"`), *and* today's own title separately matches `"infra
    ///   octavam|post Octavam Asc|Quat.*Pent|Dominica (Resurrectionis|Pentecostes)"` —
    ///   the general "both days belong to some octave" case;
    /// - `:990-991`, simpler and the one actually confirmed against a real fixture:
    ///   today's own *week* (`weekName`, not title) is within the Easter or Pentecost
    ///   octave specifically (`Pasc0`/`Pasc7`), and tomorrow's title isn't `"Dominica"`
    ///   — no further requirement on today's own title at all.
    ///
    /// Both route octave-day succession through an entirely different real branch than
    /// the "equal rank, preceding wins" tie-break this whole function ports — one this
    /// project doesn't otherwise model, but which never produces a cross-day
    /// commemoration for two ordinary octave days either way, so excluding on either is
    /// safe. Confirmed real for 9 June 2025 (Die II infra octavam Pentecostes, I.
    /// classis, tied with tomorrow's Die III, `weekName` `"Pasc7-1"`): the real fixture
    /// shows no commemoration at all, even though "Die III infra octavam Pentecostes"
    /// isn't `"Feria"`-titled and so wasn't caught by the exclusion above.
    private func tomorrowsTiedFirstVespersCandidate(day: Int, month: Int, year: Int, today: OccurrenceResult) -> Commemoration? {
        let occurrenceEngine = Occurrence(corpus: corpus, context: context, calendar: calendar)
        let tomorrowDate = Computus.addDays(1, day: day, month: month, year: year)
        guard let tomorrow = occurrenceEngine.resolve(day: tomorrowDate.day, month: tomorrowDate.month, year: tomorrowDate.year)
        else { return nil }
        guard tomorrow.winningRank.numericPrecedence <= today.winningRank.numericPrecedence else { return nil }
        guard !isExcludedByTitle(tomorrow.winningRank.title) else { return nil }
        let tomorrowIsOctaveOrVigiliaPent =
            matches(tomorrow.winningRank.title, "infra octavam|Vigilia Pent") && !matches(tomorrow.winningRank.title, "Dominica")
        let todayIsOctaveRelated =
            matches(today.winningRank.title, "infra octavam|post Octavam Asc|Quat.*Pent|Dominica (Resurrectionis|Pentecostes)")
        guard !(tomorrowIsOctaveOrVigiliaPent && todayIsOctaveRelated) else { return nil }
        let todayWeekName = TemporalCycle.weekName(day: day, month: month, year: year)
        let todayIsEasterOrPentecostOctave = todayWeekName.hasPrefix("Pasc0") || todayWeekName.hasPrefix("Pasc7")
        guard !(todayIsEasterOrPentecostOctave && !matches(tomorrow.winningRank.title, "Dominica")) else { return nil }

        let resolver = SectionResolver(corpus: corpus, context: context)
        let tomorrowRule = resolver.resolve(path: tomorrow.winningPath, section: "Rule")
        guard !matches(tomorrowRule, "No prima vespera") else { return nil }

        let todayIsSaturday = Computus.dayOfWeek(day: day, month: month, year: year) == 6
        let tomorrowIsFestumDomini = matches(tomorrowRule, "Festum Domini")
        // Keyed off tomorrow's title, as in `Concurrence.resolve` (`horascommon.pl:977`).
        let tomorrowIsDominica = matches(tomorrow.winningRank.title, "Dominica")
        let threshold: Double = (tomorrowIsDominica || (todayIsSaturday && tomorrowIsFestumDomini)) ? 5 : 6
        guard tomorrow.winningRank.numericPrecedence >= threshold else { return nil }

        // `horascommon.pl:1136-1152`, checked before the tie-break at `:1242`: "Vespera
        // de præcedenti; nihil de sequenti" -- today keeps its Vespers and nothing of
        // tomorrow is commemorated when today is I. classis (rank 7 on a Saturday) and
        // tomorrow below it; when a Feast of the Lord of at least II. classis precedes a
        // II. classis Sunday (outside `Nat1`); or for the Sacred-Heart-before-Precious-
        // Blood case (GitHub #4586). Found by the Phase 4 commemoration audit. Confirmed
        // real for 1 July 2028 (the Precious Blood on the Saturday before "Dominica IV
        // Post Pentecosten") and 14 September 2030 (Holy Cross, Saturday): both read
        // "Vespera de præcedenti; nihil de sequenti", with no commemoration.
        let rank = today.winningRank.numericPrecedence
        let crank = tomorrow.winningRank.numericPrecedence
        let todayWeekday = Computus.dayOfWeek(day: day, month: month, year: year)
        if rank >= (todayWeekday < 6 ? 6 : 7), crank < 6 { return nil }
        let todayRule = resolver.resolve(path: today.winningPath, section: "Rule")
        if matches(tomorrow.winningRank.title, "Dominica"), !todayWeekName.hasPrefix("Nat1"), crank <= 5, rank >= 5,
            matches(todayRule, "Festum Domini")
        {
            return nil
        }
        if today.winningPath.contains("Pent02-5"), tomorrow.winningPath.contains("07-01") { return nil }

        return Commemoration(path: tomorrow.winningPath, rank: tomorrow.winningRank, ind: 1)
    }

    /// `Concurrence`'s own title-based exclusion, duplicated here (that struct's own
    /// version is `private`) rather than exposed, since this is the only other call site
    /// that's confirmed to need it.
    private func isExcludedByTitle(_ title: String) -> Bool {
        let excludedPattern = "Feria|Sabbato|Vigilia|Quat[t]*uor"
        let overridePattern = "in Vigilia Epi|in octava|infra octavam|Dominica"
        guard let excluded = try? Regex("(?i)\(excludedPattern)"), (try? excluded.firstMatch(in: title)) != nil
        else { return false }
        guard let override = try? Regex("(?i)\(overridePattern)") else { return true }
        return (try? override.firstMatch(in: title)) == nil
    }

    // MARK: - Candidate pools

    /// The occurrence-side candidate pool for one date: the temporal office plus every
    /// sanctoral candidate, minus whichever one actually won -- the runners-up
    /// `@commemoentries` holds after `occurrence()`'s own winner selection
    /// (`Occurrence.swift` ports that selection itself; this reconstructs the losing
    /// side from the same two sources it reads).
    /// `keepSimplex`: before 1955, the Simplex offices too, for `divinoAfflatuVespers` to
    /// filter as DO does.
    func runnersUp(day: Int, month: Int, year: Int, winnerPath: String, ind: Int, keepSimplex: Bool = false) -> [Commemoration] {
        let resolver = SectionResolver(corpus: corpus, context: context)
        var results: [Commemoration] = []
        // `horascommon.pl:1681-1684`: a saint's "Tempora none" clears every commemoration
        // (Christmas Eve over the Advent feria). At Lauds (Beta 2).
        if ind == 2, winnerPath.hasPrefix("Sancti"),
            resolver.resolve(path: winnerPath, section: "Rule").range(of: "Tempora none", options: .caseInsensitive) != nil
        {
            return []
        }

        let divinoAfflatu = context.editio == .e1954
        let temporalPath = Occurrence.temporalPath(day: day, month: month, year: year, calendar: calendar, corpus: corpus, context: context)
        let temporalRank = OfficeRank(rankFieldValue: resolver.resolveRank(path: temporalPath))
        if temporalPath != winnerPath, let temporalRank,
            !(divinoAfflatu && calendar.isTemporalTransferredAwayThisYear(path: temporalPath, year: year)),
            divinoAfflatu || !isTemporaDiscardedBySanctoral1960(day: day, month: month, year: year, temporalRank: temporalRank, winnerPath: winnerPath),
            ind != 2 || isTemporaCommemoratedUnderSaint(temporalRank: temporalRank, winnerPath: winnerPath, resolver: resolver)
        {
            results.append(Commemoration(path: temporalPath, rank: temporalRank, ind: ind))
        }

        let isSunday = Computus.dayOfWeek(day: day, month: month, year: year) == 0
        let winnerIsSanctoral = winnerPath.hasPrefix("Sancti")
        var mainSaintDropped = false
        for (candidateIndex, candidate) in calendar.candidates(day: day, month: month, year: year).enumerated() {
            let path = context.rite.adjusted("Sancti/\(candidate)", latin: corpus)
            guard path != winnerPath,
                let rank = OfficeRank(rankFieldValue: resolver.resolveRank(path: path))
            else { continue }
            // `horascommon.pl:229-232`'s own `transfered()` check, run immediately after
            // fetching the day's own Kalendaria candidate and *before* any rank
            // comparison -- a candidate that's itself been transferred to a different
            // date this year (`SanctoralCalendar.isTransferredAwayThisYear`'s own doc
            // comment) never becomes a commemoration candidate on its own natural date
            // at all, regardless of rank. See that doc comment for the full citation.
            if !calendar.hasOwnTransferEntry(day: day, month: month, year: year),
                calendar.isTransferredAwayThisYear(candidateKey: candidate, year: year)
            {
                // Before 1955 the day's saint transferred away leaves `$srank` empty, so
                // `:364-372` judges a rank of 0, and a I. classis temporal office clears the
                // Kalendarium's other saints with it (Ss. Processus and Martinian under the
                // Sacred Heart, the Visitation moved, 2 July 2038).
                if divinoAfflatu, candidateIndex == 0, let temporalRank {
                    let t = temporalRank.numericPrecedence
                    let tLine = "\(temporalRank.title);;\(temporalRank.degreeLabel)"
                    if t >= 7 || (!matches(tLine, "Dominica(?!.*Trinitatis)|Feria|Sabbato|In Octava") && t >= 6) { break }
                }
                continue
            }
            // `horascommon.pl:379`, `$version =~ /1960/`: not the Order's "… - 1962", which
            // keeps a Simplex on a II. classis Sunday (22 August 2027, Ss. Timothy and
            // companions).
            if isSunday, context.rite != .dominicanus, !divinoAfflatu, let temporalRank,
                Self.isDiscardedOnSunday(candidateRank: rank.numericPrecedence, temporalRank: temporalRank.numericPrecedence)
            {
                continue
            }
            if divinoAfflatu {
                // `horascommon.pl:364-372` before 1955: a temporal office of rank 7 leaves
                // no saint below I. classis, and one of rank 6 that isn't a Sunday, feria
                // or octave day no Simplex; `climit1960` doesn't apply. A Simplex has no
                // second Vespers (`:338`).
                // The test is on the day's saint (`$srank`); when it fails, the others go
                // with it (`@commemoentries = ()`), and when it passes they stay, whatever
                // their rank (Ss. Basilides and companions after St John of St Facundus
                // under the Sacred Heart, 12 June 2026).
                if let temporalRank, candidateIndex == 0 {
                    let t = temporalRank.numericPrecedence, s = rank.numericPrecedence
                    let tLine = "\(temporalRank.title);;\(temporalRank.degreeLabel)"
                    if (t >= 7 && s < 6) || (!matches(tLine, "Dominica(?!.*Trinitatis)|Feria|Sabbato|In Octava") && t >= 6 && s < 2.1) {
                        break
                    }
                }
                if ind != 2, !keepSimplex, rank.numericPrecedence < 2 { continue }
            } else if ind == 2 {
                // `horascommon.pl:365`: under 1960 a I. classis temporal office leaves no
                // saint below it (the Easter and Pentecost octaves: St George, 23 April).
                if let temporalRank, temporalRank.numericPrecedence >= 6, rank.numericPrecedence < 6 { continue }
                // Lauds (Beta 2): `climit1960` is non-zero, "ad Laudes tantum" included. It
                // judges the day's saint (`$sname`, `horascommon.pl:716`); the Kalendarium's
                // further saints stay in `@commemoentries`, which under the Order's rubrics
                // nothing clears on a Sunday (22 August 2027, Ss. Timothy and companions).
                // They are commemorated with it, not without it (20 July 2025: neither St
                // Jerome Emiliani nor St Margaret under the Sunday).
                let judged = context.rite != .dominicanus || candidateIndex == 0
                if !judged, mainSaintDropped { continue }
                guard !judged
                    || Self.climit1960(candidatePath: path, candidateRank: rank.numericPrecedence, winnerPath: winnerPath, resolver: resolver) != 0
                else {
                    mainSaintDropped = true
                    continue
                }
            } else {
                // The Dominican ranks aren't 1960's: as DO's general rule (`horascommon.pl:338`),
                // only a Simplex ends after None (Ss. Cyriacus and companions, 2.2, are
                // commemorated at Vespers on 8 August 2026).
                if context.rite == .dominicanus {
                    guard winnerIsSanctoral || rank.numericPrecedence >= 2 else { continue }
                    // `climit1960` at Vespers (`horascommon.pl:722`, the version matching
                    // /196/): under the temporal office the day's saint is commemorated at
                    // Vespers only if I. classis (St John on the Sunday in the Christmas
                    // octave, 27 December 2026; St John of God on the Saturday after Ash
                    // Wednesday, 8 March 2025: at Lauds only).
                    if candidateIndex == 0, !winnerIsSanctoral, winnerPath.hasPrefix("Tempora"), rank.numericPrecedence < 6 { continue }
                } else {
                    guard Self.isVespersCommemorationEligible1960(candidateRank: rank.numericPrecedence, winnerIsSanctoral: winnerIsSanctoral)
                    else { continue }
                }
            }
            results.append(Commemoration(path: path, rank: rank, ind: ind))
        }
        if ind == 2 {
            // `horascommon.pl:1690-1711`, 1960: every commemoration goes when the winner's
            // rule says "No Sunday Commemoratio" on a Sunday (the Holy Family), when a
            // Festum Domini would commemorate another, or for 28 June on a Sunday.
            // The first two are `$version =~ /1960/`, not the Order's "… - 1962" (St Hyginus
            // under the Holy Family, 11 January 2026); the third is `/196/`.
            let roman1960 = context.rite != .dominicanus && !divinoAfflatu
            let winnerRule = resolver.resolve(path: winnerPath, section: "Rule")
            if roman1960, isSunday, winnerRule.range(of: "No Sunday commemoratio", options: .caseInsensitive) != nil { return [] }
            if let first = results.first {
                let firstRule = resolver.sectionExists(path: first.path, section: "Rule") ? resolver.resolve(path: first.path, section: "Rule") : ""
                if roman1960, matches(winnerRule, "Festum Domini"), matches(firstRule, "Festum Domini") { return [] }
                if isSunday, !divinoAfflatu, first.path.range(of: "06-28r?$", options: .regularExpression) != nil { return [] }
            }
        }
        return results
    }

    /// `horascommon.pl:937-964`, run inside `concurrence()` before any first-vs-second
    /// Vespers decision: "if tomorrow is a Sunday, get rid of today's tempora completely;
    /// necessary Commemorations are handled in the Sunday database file". When
    /// tomorrow's own *temporal* office (`$ctrank[0]`, whoever actually wins tomorrow) is
    /// titled `(?<!De )Dominica|Trinitatis` -- excluding, for 1955/1960, "Dominica
    /// Resurrectionis" -- and today is won by a saint (other than a day titled "...infra
    /// octavam Nativitatis"), today's temporal runner-up is shifted off the front of
    /// `@commemoentries` (where `occurrence()` always `unshift`s it) and never
    /// commemorated, whichever evening's Vespers is then prayed. Confirmed real for 24
    /// February 2035 (S. Matthiæ Apostoli, on the Saturday before "Dominica III in
    /// Quadragesima"): the real fixture reads "Vespera de sequenti; nihil de
    /// præcedenti", with no commemoration of "Sabbato infra Hebdomadam II in
    /// Quadragesima" (rank 3.9, privileged, which the later ranklimit filter alone
    /// would have kept) -- this project rendered exactly that commemoration.
    ///
    /// **Not ported:** the same block's `else` branch (today won by its own temporal
    /// office: `$winner`/`$rank` cleared outright), which feeds the wider concurrence
    /// cascade rather than just the commemoration list.
    private func droppingTemporaBeforeSunday(
        _ candidates: [Commemoration], day: Int, month: Int, year: Int, todayWinner: OccurrenceResult
    ) -> [Commemoration] {
        guard todayWinner.winningPath.hasPrefix("Sancti"),
            !matches(todayWinner.winningRank.title, "infra octavam Nativitatis$"),
            let first = candidates.first, first.path.hasPrefix("Tempora")
        else { return candidates }
        let resolver = SectionResolver(corpus: corpus, context: context)
        let tomorrowDate = Computus.addDays(1, day: day, month: month, year: year)
        let tomorrowTemporalPath = Occurrence.temporalPath(
            day: tomorrowDate.day, month: tomorrowDate.month, year: tomorrowDate.year, calendar: calendar, corpus: corpus, context: context
        )
        guard let tomorrowTemporal = OfficeRank(rankFieldValue: resolver.resolveRank(path: tomorrowTemporalPath)),
            // `(?<!De )Dominica|Trinitatis`, spelled out: Swift's `Regex` has no
            // lookbehind, and `matches` treats a pattern that fails to compile as no match.
            matches(tomorrowTemporal.title.replacingOccurrences(of: "De Dominica", with: "", options: .caseInsensitive), "Dominica|Trinitatis"),
            !matches(tomorrowTemporal.title, "Dominica Resurrectionis")
        else { return candidates }
        return Array(candidates.dropFirst())
    }

    /// `horascommon.pl:388-406`, inside `occurrence()` once a saint has been kept: under
    /// 1960 the temporal office is removed from the day entirely (`$tname = ''`, so it
    /// is never unshifted onto `@commemoentries`) when either
    /// - the saint is I. classis and the temporal office is below it, unless that office
    ///   is privileged (2.1, 3.9, 4.9) or a Sunday; or
    /// - the temporal office is a II. classis Sunday (`$trank[0] =~ /Dominica/i`, not in
    ///   `Nat1`) and the saint is a Feast of the Lord of at least II. classis.
    ///
    /// Found by the Phase 4 commemoration audit: once Sunday commemorations could render
    /// at all, every Feast of the Lord kept on a Sunday started commemorating the Sunday
    /// it displaced. Confirmed real for 14 September 2025 (Exaltation of the Holy Cross,
    /// a Sunday) and 31 October 2027 (Christ the King, commemorating All Saints, not the
    /// resumed "Dominica IV Post Epiphaniam"): neither real fixture commemorates the
    /// Sunday.
    /// `horascommon.pl:537-540`, at Lauds (Beta 2): under a winning saint the temporal
    /// office is commemorated only from rank 1.5 (2.1 under a II. classis saint), never
    /// under a I. classis one, and not the Sacred Heart under the Precious Blood. A plain
    /// Paschaltide feria (28 April 2025, S. Paul of the Cross) isn't.
    private func isTemporaCommemoratedUnderSaint(temporalRank: OfficeRank, winnerPath: String, resolver: SectionResolver) -> Bool {
        guard winnerPath.hasPrefix("Sancti"), let saint = OfficeRank(rankFieldValue: resolver.resolveRank(path: winnerPath)) else { return true }
        let srank = saint.numericPrecedence
        let trank = temporalRank.numericPrecedence
        if matches(saint.title, "Sangu"), matches(temporalRank.title, "Cor[dp]") { return false }
        return srank < 7 && !winnerPath.contains("01-01") && trank >= (srank >= 5 ? 2.1 : 1.5)
    }

    private func isTemporaDiscardedBySanctoral1960(
        day: Int, month: Int, year: Int, temporalRank: OfficeRank, winnerPath: String
    ) -> Bool {
        guard winnerPath.hasPrefix("Sancti") else { return false }
        let resolver = SectionResolver(corpus: corpus, context: context)
        guard let saintRank = OfficeRank(rankFieldValue: resolver.resolveRank(path: winnerPath)) else { return false }
        let srank = saintRank.numericPrecedence
        let trank = temporalRank.numericPrecedence
        let temporalIsDominica = matches(temporalRank.title, "Dominica")
        if srank >= 6, trank < 6, ![2.1, 3.9, 4.9].contains(trank), !temporalIsDominica { return true }
        let weekName = TemporalCycle.weekName(day: day, month: month, year: year)
        if temporalIsDominica, !weekName.hasPrefix("Nat1"), trank <= 5, srank >= 5,
            matches(resolver.resolve(path: winnerPath, section: "Rule"), "Festum Domini")
        {
            return true
        }
        return false
    }

    /// `horascommon.pl:1894-1919`'s `climit1960`, restricted to what this engine's
    /// Vespers-only scope ever actually asks it: whether a losing `Sancti/` candidate is
    /// eligible for a Vespers commemoration at all, when the *overall* winner of the day
    /// is the temporal office (or `C10`, Our Lady in Sabbato -- not separately confirmed,
    /// so left out of `winnerIsSanctoral`'s definition here) rather than another
    /// sanctoral office. The early-return short-circuits (empty candidate; a `Tempora/`
    /// candidate, which always returns 1; the `7-16`/`C10` special case) don't apply to
    /// any candidate this function is ever called with -- only `Sancti/` paths reach it.
    /// What's left, simplified for `$hora` always being `"Vespera"` here (which collapses
    /// the Dominica-branch's own `$hora`-gated conditions to exactly the same `$r[2] >=
    /// 6` test the non-Dominica branch already uses, making the winning office's own
    /// Dominica-ness irrelevant to this specific check): eligible only at rank >= 6;
    /// below that the real rubric is Lauds-only (`climit1960 == 2`) or no commemoration
    /// at all (`== 0`), never Vespers. When a sanctoral office won instead, `climit1960`
    /// returns 1 unconditionally (`$winner !~ /tempora|C10/i`), so this always passes and
    /// the ordinary ranklimit filters (`ownVespersCommemorations` etc.) do the real
    /// restricting.
    ///
    /// Confirmed real for 6 March 2025 ("Feria V post Cineres", a plain Lenten feria,
    /// wins Vespers outright): Ss. Perpetuæ et Felicitatis (Duplex, rank 3) get no
    /// commemoration at all in the real fixture, even though rank 3 would otherwise clear
    /// `ownVespersCommemorations`'s own ranklimit of 2 for an ordinary winner -- traced
    /// directly against the pinned DO engine's own `climit1960`, after `occurrence()`'s
    /// `@commemoentries`-emptying turned out to be expected behaviour for a single
    /// candidate (`$sfile = shift @commemoentries`), not the actual cause.
    /// `horascommon.pl:1884-1909`, `climit1960`, at the hours other than Vespers and
    /// Compline: 1, a full commemoration; 2, at Lauds only ("ad Laudes tantum"); 0, none.
    /// A Sancti commemoration is 1 unless the winner is the temporal office (or Our Lady
    /// on Saturday); then on a Sunday it needs II. classis, and on another day I. classis
    /// for 1 and anything above rank 1 for 2. Found by the Prime audit: 11 October 2026,
    /// the Maternity on a Sunday (1), and 16 July, Mount Carmel on a feria (2).
    static func climit1960(candidatePath: String, candidateRank: Double, winnerPath: String, resolver: SectionResolver) -> Int {
        if candidatePath.contains("7-16"), winnerPath.contains("C10") { return 0 }
        guard winnerPath.hasPrefix("Tempora") || winnerPath.contains("C10") else { return 1 }
        if resolver.resolveRank(path: winnerPath).range(of: "Dominica", options: .caseInsensitive) != nil {
            return candidateRank >= 5 ? 1 : 0
        }
        return candidateRank >= 6 ? 1 : candidateRank > 1 ? 2 : 0
    }

    /// The commemoration DO reads at Prime (`$commemoratio`, set at the other hours only
    /// when `climit1960` is 1: `horascommon.pl:722`).
    public func primeCommemoration(day: Int, month: Int, year: Int) -> Commemoration? {
        guard let winner = Occurrence(corpus: corpus, context: context, calendar: calendar).resolve(day: day, month: month, year: year)
        else { return nil }
        let resolver = SectionResolver(corpus: corpus, context: context)
        guard let first = runnersUp(day: day, month: month, year: year, winnerPath: winner.winningPath, ind: 2).first else { return nil }
        // `climit1960` is 1960's; before 1955 `$commemoratio` is the first office
        // commemorated (St Lucy's *Doxology=Nat* on Advent's third Sunday, 13 December 2026).
        guard first.path.hasPrefix("Sancti"), context.editio != .e1954 else { return first }
        return Self.climit1960(candidatePath: first.path, candidateRank: first.rank.numericPrecedence, winnerPath: winner.winningPath, resolver: resolver) == 1
            ? first : nil
    }

    private static func isVespersCommemorationEligible1960(candidateRank: Double, winnerIsSanctoral: Bool) -> Bool {
        winnerIsSanctoral || candidateRank >= 6
    }

    /// `horascommon.pl:364-387`'s own "discard this sanctoral candidate entirely"
    /// check — only its fourth, 1960-specific branch (`:379-381`) is ported; the other
    /// three (vigils, common octaves, non-Sunday I./II. classis feasts) aren't yet
    /// confirmed against a real fixture, so porting them now would be guessing, not
    /// citing. This one: on *any* Sunday, once the winning temporal office's own rank
    /// reaches II. classis (5) or I. classis (6), a sanctoral candidate ranked below
    /// that *same* threshold is discarded from commemoration entirely — not merely
    /// filtered by the ordinary ranklimit `ownVespersCommemorations`/
    /// `displacedVespersCommemorations` apply afterwards (whose own limit for an
    /// ordinary Sunday is a flat 2, which alone would have kept it).
    ///
    /// Confirmed real for 26 January 2025 ("Dominica III Post Epiphaniam", II. classis,
    /// rank 5): S. Polycarpi (Duplex, rank 3) gets no commemoration at all in the real
    /// fixture, even though 3 ≥ 2 would otherwise pass the ordinary filter — traced
    /// directly against the pinned DO engine (a debug trace inside the project's own
    /// Docker container, not guessed): `@commemoentries` itself is wiped to empty by
    /// this earlier check, inside `occurrence()`, before the ranklimit filter this
    /// project already ported ever runs.
    private static func isDiscardedOnSunday(candidateRank: Double, temporalRank: Double) -> Bool {
        (temporalRank >= 6 && candidateRank < 6) || (temporalRank >= 5 && candidateRank < 5)
    }

    // MARK: - §2a: today's own second Vespers wins

    /// `horascommon.pl:1373-1394`.
    private func ownVespersCommemorations(candidates: [Commemoration], winnerRank: OfficeRank) -> [Commemoration] {
        let resolver = SectionResolver(corpus: corpus, context: context)
        let winnerIsOrdinary = matches(winnerRank.title, "Dominica|feria|in.*octava")
        let ranklimit: Double =
            winnerIsOrdinary ? 2 : winnerRank.numericPrecedence >= 6 ? 4.2 : winnerRank.numericPrecedence >= 5 ? 2.1 : 2

        return candidates.filter { candidate in
            let isTemporal = candidate.path.hasPrefix("Tempora")
            if isTemporal, candidate.rank.numericPrecedence < 2, candidate.rank.numericPrecedence != 1.15 {
                return false    // Feria minor has no Vespers once superseded.
            }
            if isTemporal, matches(candidate.rank.title, "Rogatio|Quattuor.*Sept") {
                return false    // Rogation days / September Ember days likewise.
            }

            let rule = resolver.resolve(path: candidate.path, section: "Rule")
            if matches(rule, "No secunda vespera") { return false }
            if candidate.rank.numericPrecedence < ranklimit, !Self.privilegedRanks.contains(candidate.rank.numericPrecedence) {
                return false
            }
            return true
        }
    }

    // MARK: - §2b: tomorrow's first Vespers pre-empts today's

    /// The displaced office (today's own occurrence winner), commemorated at the
    /// pre-empting Vespers -- `horascommon.pl:1401-1424`.
    ///
    /// The ranklimit is keyed by the *winner's* rank (tomorrow's), not the displaced
    /// office's own — confirmed by direct Docker tracing of `$comrank`, the real
    /// variable this whole mechanism actually gates on (`horascommon.pl:1203`'s own
    /// `$comrank == 1.15 || ... || $comrank == 3.9` check, inside the branch whose own
    /// entry condition requires `$crank >= 6` or `$crank >= 5` — `$crank` is always
    /// *tomorrow's* rank there, never today's own `$rank`). An earlier version of this
    /// port used `displacedRank` instead, which made the threshold trivially easy to
    /// clear (nearly any real rank passes `>= 2`, the fallback case), regardless of how
    /// high tomorrow's own rank actually was. Confirmed real for two contrasting
    /// fixtures: 30 April 2025 (S. Catharinæ Senensis, Duplex rank 3, displaced by St
    /// Joseph the Worker's own first Vespers the next day, I. classis rank 6) shows
    /// "Vespera de sequenti; nihil de præcedenti" — no commemoration at all, since 3 is
    /// below the winner-rank-6 threshold of 4.2 and isn't one of the privileged values
    /// either — while 28 June 2026 (an ordinary Sunday, rank ~5, displaced by SS. Petri
    /// et Pauli's own first Vespers, also I. classis rank 6) *does* commemorate the
    /// displaced Sunday, since its own rank (~5) clears that same 4.2 threshold.
    private func displacedVespersCommemorations(
        candidates: [Commemoration], displacedRank: OfficeRank, winnerRank: OfficeRank
    ) -> [Commemoration] {
        let resolver = SectionResolver(corpus: corpus, context: context)
        let winnerIsOrdinary = matches(winnerRank.title, "Dominica|feria|in.*octava")
        let ranklimit: Double =
            (winnerRank.numericPrecedence >= 6 && !winnerIsOrdinary) ? 4.2
            : (winnerRank.numericPrecedence >= 5 && !winnerIsOrdinary) ? 2.99
            : 2

        return candidates.filter { candidate in
            let isTemporal = candidate.path.hasPrefix("Tempora")
            if isTemporal, candidate.rank.numericPrecedence != 1.15 {
                if candidate.rank.numericPrecedence < 2 { return false }    // Feria minor / vigils.
                if matches(candidate.rank.title, "Rogatio|Quattuor.*Sept") { return false }
                if let sameOctave = octaveName(candidate.rank.title, prefix: "infra Octavam"),
                    let winnerOctave = octaveName(winnerRank.title, prefix: "in Octava"),
                    sameOctave.caseInsensitiveCompare(winnerOctave) == .orderedSame
                {
                    return false    // Absorbed into the octave day that follows it.
                }
            }

            let rule = resolver.resolve(path: candidate.path, section: "Rule")
            if matches(rule, "No secunda vespera") { return false }
            if matches(candidate.rank.title, "De VII di|Die VII infra") { return false }
            if candidate.rank.numericPrecedence < ranklimit, !Self.privilegedRanks.contains(candidate.rank.numericPrecedence) {
                return false
            }
            return true
        }
    }

    /// The winner's own other runners-up -- `horascommon.pl:1440-1462`. In 1960 this
    /// reduces to "only when the runner-up is itself a Sunday" (`docs/rubrics-1960-
    /// vespers.md` §2b spells out why: the version-gated `unless` clause that would
    /// otherwise admit a non-Sunday candidate is unconditionally false for any 196x
    /// version string).
    private func winnerRunnersUpCommemorations(candidates: [Commemoration], winnerRank: OfficeRank) -> [Commemoration] {
        let resolver = SectionResolver(corpus: corpus, context: context)
        let winnerIsOrdinary = matches(winnerRank.title, "Dominica|feria|in.*octava")
        let ranklimit: Double =
            winnerIsOrdinary ? 1.1 : winnerRank.numericPrecedence >= 6 ? 4.2 : winnerRank.numericPrecedence >= 5 ? 2.2 : 1.1

        return candidates.filter { candidate in
            let isTemporal = candidate.path.hasPrefix("Tempora")
            let isSunday = matches(candidate.rank.title, "Dominica")
            if (isTemporal || matches(candidate.rank.title, "infra octavam")), !isSunday { return false }
            guard isSunday else { return false }    // The 1960-specific reduction, above.

            let rule = resolver.resolve(path: candidate.path, section: "Rule")
            if matches(rule, "No prima vespera") { return false }
            let isFeriaLike = matches(candidate.rank.title, "Feria|Sabbato|Vigilia|Quat[t]*uor Temp")
            let isOverride = matches(candidate.rank.title, "in Vigilia Epi|in octava|Dominica")
            if isFeriaLike, !isOverride { return false }
            if candidate.rank.numericPrecedence < ranklimit, !Self.privilegedRanks.contains(candidate.rank.numericPrecedence) {
                return false
            }
            return true
        }
    }

    // MARK: - Helpers

    private func matches(_ text: String, _ pattern: String) -> Bool {
        guard let regex = try? Regex("(?i)\(pattern)") else { return false }
        return (try? regex.firstMatch(in: text)) != nil
    }

    /// Captures the octave name following `prefix` (e.g. `"infra Octavam Nativitatis"`
    /// with `prefix == "infra Octavam"` gives `"Nativitatis"`), for comparing whether two
    /// titles name the same octave.
    private func octaveName(_ text: String, prefix: String) -> String? {
        guard let regex = try? Regex("(?i)\(prefix) (.+)") else { return nil }
        guard let match = try? regex.firstMatch(in: text) else { return nil }
        guard match.count > 1, let range = match[1].range else { return nil }
        return String(text[range])
    }
}
