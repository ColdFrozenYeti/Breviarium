import Foundation

/// The result of deciding whether the temporal or sanctoral cycle wins a given day.
public struct OccurrenceResult: Equatable, Sendable {
    public var sanctoralWins: Bool
    /// The winning office's path, e.g. `"Tempora/Adv1-0"` or `"Sancti/01-18r"`.
    public var winningPath: String
    public var winningRank: OfficeRank
    public var isSunday: Bool
}

/// Decides, for one calendar day, whether the sanctoral or temporal office is prayed —
/// a focused port of the **1960-specific** core of `occurrence()` (`horascommon.pl`),
/// covering the rules `docs/rubrics-1960-vespers.md` §1 documents and cites:
///
/// - No real sanctoral office, or (1960 rubrics) its rank is ≤ 1.1: temporal wins.
/// - Sanctoral numerically outranks temporal: sanctoral wins.
/// - On a Sunday, sanctoral can still win without numerically outranking it, but only
///   when it's rank ≥ 6 (I. classis), or rank ≥ 5 (II. classis) *and* a Festum Domini —
///   "II. cl. feasts of the Lord and all I. cl. feasts beat II. cl. Sundays"
///   (`horascommon.pl`, quoted in the rubrics doc) — or it's the Immaculate Conception
///   (RG 15's named exception).
/// - Otherwise temporal wins.
///
/// **Explicitly not covered by this pass** (flagged, not silently assumed away):
/// permanent/annual temporal transfers (e.g. a fixed feast displaced by Holy Week —
/// CLAUDE.md's named Annunciation/St Joseph transfer edge cases), Ember days, and
/// concurrence (which office gets *Vespers* specifically, when today's second Vespers
/// meets tomorrow's first — `docs/rubrics-1960-vespers.md` §3). Those need more of
/// `occurrence()`/`concurrence()` ported than this focused pass covers; this is the day-
/// level occurrence decision only, the foundation the rest builds on.
public struct Occurrence {
    public var corpus: OfficeCorpus
    public var context: ConditionalContext
    public var calendar: SanctoralCalendar

    public init(corpus: OfficeCorpus, context: ConditionalContext, calendar: SanctoralCalendar) {
        self.corpus = corpus
        self.context = context
        self.calendar = calendar
    }

    /// The temporal file path for a date — `weekName` plus `"-<day-of-week>"`, except
    /// `Nat` weeks, which are numbered by day-of-month and never take that suffix
    /// (`horascommon.pl`: `"$weekname" . (($weekname !~ /Nat/i) ? "-$dayofweek" : "")`).
    ///
    /// **26-31 December is a further exception**: whichever of those six days is a
    /// Sunday that year (there is always exactly one) uses `Tempora/Nat1-0`
    /// ("Dominica Infra Octavam Nativitatis") instead of its own day-numbered file.
    /// DO reaches this through a "dominical letter" indirection — seven
    /// `Tabulae/Transfer/{a..g}.txt` tables, one per possible Sunday-year, each
    /// redirecting exactly one December date to `Nat1-0` for 1960 rubrics (26th under
    /// letter c, 27th under d, 28th under e, 29th under f *as `Nat1-0a`, which only
    /// adds a Tridentine-non-Altovadensis commemoration this project doesn't
    /// implement, so it's identical to `Nat1-0` here*, 30th under b/g, 31st under a).
    /// Computing the day-of-week directly gets the same result without porting the
    /// letter machinery — confirmed against the real oracle fixture for 2025-12-28
    /// (a Sunday under this rule): the rendered Vespers antiphon "Tecum princípium..."
    /// is exactly `Sancti/12-25`'s own `[Ant Vespera 3]`, reached via `Nat1-0`'s own
    /// `[Ant Vespera]` cross-reference, not any day-numbered file's own content.
    ///
    /// **`horascommon.pl:457`'s further 1960-specific rule** -- once the Sunday claims
    /// `Nat1-0`, the *displaced* day-numbered office (e.g. `Nat29` for 29 December,
    /// including that day's own named saint where one exists) still competes as a
    /// commemoration candidate -- was investigated and confirmed **inert for every
    /// Vespers this project's alpha scope actually renders**, not implemented:
    /// `horascommon.pl:457` itself only fires for `$day > 28` (29/30/31; 26-28 already
    /// have real, separately-Kalendaria-listed saints that don't need this hijack), and
    /// checking every real year 2025-2040 where one of those three dates is the Sunday
    /// (2028/31, 2029/30, 2030/29, 2034/31, 2035/30, 2040/30) against the real oracle
    /// fixtures shows the displaced saint never actually produces a visible
    /// commemoration at Vespers: 29 December's St Thomas of Canterbury is rank 1.1 under
    /// 1960 (`Occurrence.decideSanctoralWins`'s own `<= 1.1` cutoff already excludes it
    /// as a candidate at all, hijack or not); 30 December has no Sancti file whatsoever;
    /// 31 December's own second Vespers is superseded by 1 January's first Vespers
    /// (ordinary concurrence, confirmed against the real 2028 fixture) before this
    /// mechanism could matter. Flagged as investigated-and-closed rather than silently
    /// dropped a second time.
    public static func temporalPath(day: Int, month: Int, year: Int, editio: Editio = .e1962) -> String {
        let weekday = Computus.dayOfWeek(day: day, month: month, year: year)
        // Before 1955 DO names the day `Nat<day>` (`Date.pm:39`); the transfer table moves
        // the Sunday's office (`Transfer/b.txt`, `12-30=Tempora/Nat1-0;;… DA`; 27
        // December 2026 is St John's, with the Sunday on the 30th).
        if month == 12, (26...31).contains(day), weekday == 0, editio == .e1962 {
            return "Tempora/Nat1-0"
        }
        let week = TemporalCycle.weekName(day: day, month: month, year: year)
        if week.hasPrefix("Nat") { return "Tempora/\(week)" }
        return "Tempora/\(week)-\(weekday)"
    }

    /// The same computation, but consulting `calendar`'s own annual transfer table
    /// first — the January analogue of the December 26-31 case above, and (unlike that
    /// one) not something this project's own week-name arithmetic can reconstruct by
    /// pattern alone, since it's genuinely a per-year *dominical-letter* lookup, not a
    /// fixed rule. Real, confirmed example (a debug trace against the real pinned DO
    /// engine in Docker, not guessed): `Tabulae/Transfer/e.txt`'s own `01-05=Tempora/
    /// Nat2-0` (2025's own dominical letter) means 5 January 2025's real winning
    /// temporal file is `Tempora/Nat2-0.txt`, not the plain day-numbered `Tempora/
    /// Nat05` this project's own week-name computation would otherwise return —
    /// confirmed by patching `capitulis.pl` in the pinned container to print `$winner`
    /// directly. Found via a full 2025-2040 content audit: this single gap alone
    /// accounted for a large share of the thousands of wrong Hymnus/Capitulum/Versus/
    /// Oratio/Psalmodia days that audit found across the whole range, since every date
    /// within reach of a January transfer target (the target Sunday itself, its own
    /// first Vespers the evening before, and any commemoration runner-up lookup for
    /// nearby days) was computing its temporal file from the wrong path.
    public static func temporalPath(day: Int, month: Int, year: Int, calendar: SanctoralCalendar) -> String {
        let path = calendar.transferredTemporalPath(day: day, month: month, year: year)
            ?? temporalPath(day: day, month: month, year: year, editio: calendar.editio)
        return calendar.redirectedTemporalPath(path)
    }

    /// Ember Wednesday/Friday/Saturday's own further exception: DO's `monthday()` merge
    /// (`SetupString.pl:723-780`, ported to `Computus.monthday`) overwrites the ordinary
    /// week-based file's own `[Officium]`/`[Rank]` whenever the monthday file defines
    /// them itself — true for exactly three files in the whole corpus (confirmed by a
    /// full-corpus grep for `[Officium]` across every `08N-D`/`09N-D`/`10N-D`/`11N-D`
    /// monthday file): the September Ember days (`093-3`/`093-5`/`093-6`), each with its
    /// own named title and a `Feria major` rank (4.9 under 1960) well above the
    /// ordinary low-rank feria the plain week-based path alone would find. Every other
    /// monthday file only ever supplies `[Ant 1]`/lessons — `HourAssembler`'s own
    /// `monthdayLocation` already merges those in separately, for the Magnificat
    /// antiphon specifically — and grepping the whole corpus confirms none of the 140
    /// monthday files ever define `[Ant Vespera]`/`[Capitulum Vespera]`/
    /// `[Hymnus Vespera]`, so this override never needs to touch anything beyond
    /// occurrence's own winner decision: Capitulum/Hymnus/Versus/Ant Vespera correctly
    /// keep falling through to the ordinary temporal path's own Commune/Major Special
    /// fallback exactly as they already do for any other low-rank feria.
    ///
    /// Found via a full 2025-2040 content audit: without this, a September Ember day's
    /// own (low, rank-1) ordinary week-based rank let even a Semiduplex
    /// commemoration-grade saint (rank 2.2) numerically outrank it, wrongly winning the
    /// whole day outright. Confirmed real for 23 September 2026 (Ember Wednesday): the
    /// real fixture's own title is "Feria Quarta Quattuor Temporum Septembris ~ II.
    /// classis", not "S. Lini Papæ et Martyris" — this project's engine wrongly let St
    /// Linus (rank 2.2) win, since the plain week-based path's own unmerged rank is
    /// only 1 (an ordinary feria), which 2.2 numerically outranks.
    public static func temporalPath(
        day: Int, month: Int, year: Int, calendar: SanctoralCalendar, corpus: OfficeCorpus, context: ConditionalContext
    ) -> String {
        let rite = context.rite
        let ordinary = rite.adjusted(temporalPath(day: day, month: month, year: year, calendar: calendar), latin: corpus)
        guard let monthdayKey = Computus.monthday(
            day: day, month: month, year: year, tomorrow: false, modernStyle: context.editio == .e1962
        ) else { return ordinary }
        let monthdayPath = rite.adjusted("Tempora/\(monthdayKey)", latin: corpus)
        let resolver = SectionResolver(corpus: corpus, context: context)
        return resolver.sectionExists(path: monthdayPath, section: "Officium") ? monthdayPath : ordinary
    }

    /// `tomorrow`: the next day's office for *Editio 1954*'s concurrence, which skips
    /// `occurrence()`'s Vespers branch (`$tomorrow` comes first), so All Souls on a
    /// Saturday stays (Vespers of 1 November 2030).
    public func resolve(day: Int, month: Int, year: Int, tomorrow: Bool = false) -> OccurrenceResult? {
        let resolver = SectionResolver(corpus: corpus, context: context)
        let weekday = Computus.dayOfWeek(day: day, month: month, year: year)
        let isSunday = weekday == 0

        let temporalPath = Self.temporalPath(day: day, month: month, year: year, calendar: calendar, corpus: corpus, context: context)
        let temporalRank = OfficeRank(rankFieldValue: resolver.resolveRank(path: temporalPath))

        // The first sanctoral candidate with a real [Rank] is the one occurrence()
        // itself would load ($sfile = shift @commemoentries) -- later candidates in the
        // list are commemoration material, handled separately (not by this pass).
        var sanctoralPath: String?
        var sanctoralRank: OfficeRank?
        var sanctoralRule = ""

        // The All Souls exclusion is in `occurrence()`'s `$hora =~ /Vespera|Completorium/`
        // branch only: on a Saturday the day hours are still All Souls'.
        let divinoAfflatu = context.editio == .e1954
        let isVespersOrCompline = context.ad.range(of: "vesper|complet", options: [.regularExpression, .caseInsensitive]) != nil
        for candidate in calendar.candidates(day: day, month: month, year: year) {
            let path = context.rite.adjusted("Sancti/\(candidate)", latin: corpus)
            guard let rank = OfficeRank(rankFieldValue: resolver.resolveRank(path: path)) else { continue }
            if isVespersOrCompline, !(tomorrow && divinoAfflatu), Self.isAllSoulsSuppressedOnSaturday(title: rank.title, month: month, weekday: weekday) { continue }
            // `horascommon.pl:249-262`: "Remove Octaves during Quadragesima" -- the next
            // candidate takes the octave day's place. Inert under 1960 (no such octaves).
            if divinoAfflatu, rank.title.range(of: "in.*octava", options: [.regularExpression, .caseInsensitive]) != nil,
                temporalPath.range(of: #"Quad\d|Quadp3-[3-6]"#, options: .regularExpression) != nil
            {
                continue
            }
            sanctoralPath = path
            sanctoralRank = rank
            sanctoralRule = resolver.resolve(path: path, section: "Rule")
            break
        }

        // 25 December and 6 January have no Tempora file at all -- confirmed against the
        // real checkout (no Nat25.txt/Nat06.txt on disk): both are always won by their
        // own I. classis Sancti office, so DO itself never needed a temporal filler for
        // either date. A missing temporal file means sanctoral wins outright if it
        // resolved; if neither resolved, there is genuinely no office for this date.
        // `horascommon.pl:423-442`: "In Festo Sanctae Mariae Sabbato according to the
        // rubrics" -- a Saturday with neither a temporal nor a sanctoral office above
        // rank 1.4 is Our Lady's (`Commune/C10`, by season: `a` Advent, `b` January to
        // 1 February, `c` after Epiphany and in Lent, `Pasc` in Paschaltide), rank 1.3;
        // `:1757-1760` makes its Commune an `ex` one for the day hours. Beta 2: Vespers
        // never met it (Saturday evening is Sunday's). A week with no temporal file is rank
        // 0 here (`$trank[2]` empty): Our Lady over St Vedast, 6 February 2038, whose
        // Saturday after Epiphany has its Scripture transferred.
        if weekday == 6, (temporalRank?.numericPrecedence ?? 0) < 1.4, (sanctoralRank?.numericPrecedence ?? 0) < 1.4 {
            let week = TemporalCycle.weekName(day: day, month: month, year: year)
            let suffix = week.hasPrefix("Adv") ? "a"
                : (month == 1 || (month == 2 && day == 1)) ? "b"
                : (week.hasPrefix("Epi") || week.hasPrefix("Quad")) ? "c"
                : week.hasPrefix("Pasc") ? "Pasc" : ""
            if let bvm = OfficeRank(rankFieldValue: "Sanctæ Mariæ Sabbato;;Simplex;;1.3;;ex C10\(suffix)"),
                (sanctoralRank?.numericPrecedence ?? 0) <= bvm.numericPrecedence
            {
                return OccurrenceResult(sanctoralWins: false, winningPath: context.rite.adjusted("Commune/C10\(suffix)", latin: corpus), winningRank: bvm, isSunday: false)
            }
        }

        guard let temporalRank else {
            guard let sanctoralPath, let sanctoralRank else { return nil }
            return OccurrenceResult(sanctoralWins: true, winningPath: sanctoralPath, winningRank: sanctoralRank, isSunday: isSunday)
        }

        // `horascommon.pl:487`: the Sunday exceptions below apply when `$trank[0] =~
        // /Dominica/i && $dayname[0] !~ /Nat1/i` -- the temporal office's *title*, not
        // the weekday. Holy Family (`Tempora/Epi1-0`, "Sanctæ Familiæ Iesu Mariæ
        // Ioseph") is kept on a Sunday but isn't titled "Dominica", so a Feast of the Lord
        // of equal rank doesn't beat it. Confirmed real for 13 January 2030 and 2036: the
        // real fixture is "Sanctæ Familiæ Jesu Mariæ Joseph ~ II. classis", with the
        // Baptism of the Lord (`Sancti/01-13`, rank 5, "Festum Domini") commemorated at
        // Lauds only; this project let the Baptism win on the weekday test.
        let temporalIsDominica = temporalRank.title.range(of: "Dominica", options: .caseInsensitive) != nil
            && !TemporalCycle.weekName(day: day, month: month, year: year).hasPrefix("Nat1")
        if divinoAfflatu {
            return resolveDivinoAfflatu(
                day: day, month: month, year: year, isSunday: isSunday, temporalIsDominica: temporalIsDominica,
                temporalPath: temporalPath, temporalRank: temporalRank,
                sanctoralPath: sanctoralPath, sanctoralRank: sanctoralRank, sanctoralRule: sanctoralRule
            )
        }
        let sanctoralWins = decideSanctoralWins(
            temporalRank: temporalRank,
            sanctoralRank: sanctoralRank,
            sanctoralRule: sanctoralRule,
            isSunday: temporalIsDominica
        )

        if sanctoralWins, let sanctoralPath, let sanctoralRank {
            return OccurrenceResult(sanctoralWins: true, winningPath: sanctoralPath, winningRank: sanctoralRank, isSunday: isSunday)
        }
        return OccurrenceResult(sanctoralWins: false, winningPath: temporalPath, winningRank: temporalRank, isSunday: isSunday)
    }

    /// The occurrence decision under *Divino Afflatu* 1954 (`horascommon.pl:446-515`):
    /// - a lesser Sunday (below 5.1) is ranked 4.9, so a double of the II class beats it
    ///   and a greater double doesn't;
    /// - in Advent and Lent a I class double other than a patron's is ranked 6.01, so it
    ///   beats only what a I class feast may beat (the same `elsif` chain, reached when the
    ///   Sunday branch above it isn't);
    /// - a day in the octave of the Epiphany (5.6) gives way to the Sunday within it;
    /// - no 1.1 cutoff: a simple feast beats a feria (1);
    /// - on a Sunday, a feast of the Lord of nine lessons (2 or more) beats a lesser Sunday,
    ///   ranked 4.9 + rank/100 "to keep the Vespers in concurrence with other Duplex
    ///   feasts".
    private func resolveDivinoAfflatu(
        day: Int, month: Int, year: Int, isSunday: Bool, temporalIsDominica: Bool,
        temporalPath: String, temporalRank: OfficeRank,
        sanctoralPath: String?, sanctoralRank: OfficeRank?, sanctoralRule: String
    ) -> OccurrenceResult {
        var trank = temporalRank
        var srank = sanctoralRank
        let weekName = TemporalCycle.weekName(day: day, month: month, year: year)
        if trank.numericPrecedence < 5.1, trank.title.range(of: "Dominica", options: .caseInsensitive) != nil {
            trank.numericPrecedence = 4.9
        } else if let s = srank, weekName.range(of: "Adv|Quad", options: .regularExpression) != nil, s.numericPrecedence > 6,
            sanctoralPath?.contains("12-24") != true, sanctoralRule.range(of: "Patronus") == nil
        {
            srank?.numericPrecedence = 6.01
        }
        if temporalPath.range(of: "Epi1-0", options: .caseInsensitive) != nil, srank?.numericPrecedence == 5.6 {
            srank?.numericPrecedence = 2.9
        }

        var sanctoralWins = false
        if let s = srank, s.numericPrecedence > 0 {
            if s.numericPrecedence > trank.numericPrecedence {
                sanctoralWins = true
            } else if temporalIsDominica, sanctoralRule.range(of: "Festum Domini", options: .caseInsensitive) != nil,
                s.numericPrecedence >= 2, trank.numericPrecedence <= 5
            {
                sanctoralWins = true
                srank?.numericPrecedence = 4.9 + s.numericPrecedence / 100
            }
        }
        if sanctoralWins, let sanctoralPath, let srank {
            return OccurrenceResult(sanctoralWins: true, winningPath: sanctoralPath, winningRank: srank, isSunday: isSunday)
        }
        return OccurrenceResult(sanctoralWins: false, winningPath: temporalPath, winningRank: trank, isSunday: isSunday)
    }

    /// `horascommon.pl`'s own "Office of All Souls' day ends after None" exclusion
    /// (within `occurrence()`'s `$hora =~ /Vespera|Completorium/` branch): the real
    /// condition is `($version !~ /196/ || $dayofweek == 6) && $month == 11 && $srank
    /// =~ /Omnium Fidelium defunctorum/i && !$caller` — for this project's 1960-only,
    /// non-chained scope (`$caller` marks a *nested* lookup this project never makes),
    /// that collapses to exactly: Saturday, November, this specific title. When it
    /// fires, All Souls is removed from sanctoral candidacy entirely for that day's own
    /// Vespers — not merely outranked, genuinely absent — letting the ordinary next
    /// day's Sunday take over completely via the normal first-Vespers mechanism, with
    /// no trace of All Souls at all (no commemoration, no Special Conclusio).
    ///
    /// Confirmed real for 2 November 2030 (a Saturday): the real fixture's own Vespers
    /// is plain "Dominica XXI Post Pentecosten... Vespera de sequenti" with an ordinary
    /// ferial Conclusio ending — not All Souls' own "Conclusio specialis" this
    /// project's engine rendered instead, having kept All Souls as the day's winning
    /// sanctoral office regardless of the Saturday date.
    private static func isAllSoulsSuppressedOnSaturday(title: String, month: Int, weekday: Int) -> Bool {
        guard month == 11, weekday == 6 else { return false }
        return title.range(of: "Omnium Fidelium Defunctorum", options: .caseInsensitive) != nil
    }

    private func decideSanctoralWins(
        temporalRank: OfficeRank,
        sanctoralRank: OfficeRank?,
        sanctoralRule: String,
        isSunday: Bool
    ) -> Bool {
        guard let sanctoralRank else { return false }
        if sanctoralRank.numericPrecedence <= 1.1 { return false }
        if sanctoralRank.numericPrecedence > temporalRank.numericPrecedence { return true }

        guard isSunday else { return false }

        // RG 15: the Immaculate Conception is preferred in occurrence even without
        // outranking the Sunday numerically (but not in concurrence -- see the rubrics
        // doc; concurrence is out of scope for this pass regardless) -- a genuinely
        // separate exception in the real Perl (`horascommon.pl:494`'s own `elsif`, at
        // the same level as the `$trank[2] <= 5` branch below, not nested inside it), so
        // this is the one Sunday-exception case that applies regardless of how
        // privileged the Sunday itself is.
        if sanctoralRank.title.range(of: "Conceptione Immaculata", options: .caseInsensitive) != nil { return true }

        // "With the 1960 rubrics, II. cl. feasts of the Lord and all I. cl. feasts beat
        // II. cl. Sundays" (`horascommon.pl:491`, `docs/rubrics-1960-vespers.md` §1) --
        // real, confirmed real-data values: `Tempora/Epi2-0`'s actual rank (an ordinary
        // Sunday after Epiphany) is 5, while `Tempora/Adv1-0`/`Quad6-0`/`Pasc0-0`
        // (Advent, Palm, Easter Sunday) are deliberately elevated to 6.9/6.91/7 by
        // `horascommon.pl:464-468`'s own "Major Sunday" rank-capping precisely so an
        // ordinary I. classis feast does *not* automatically win there — the
        // `$trank[2] <= 5` guard here (missing until a real oracle-fixture check against
        // the Annunciation's own natural date in 2029/2035 caught it) is what actually
        // distinguishes "II. cl. Sunday" from a Major Sunday, not the sanctoral side.
        guard temporalRank.numericPrecedence <= 5 else { return false }

        let isFestumDomini = sanctoralRule.range(of: "Festum Domini", options: .caseInsensitive) != nil
        if sanctoralRank.numericPrecedence >= 6 { return true }
        if sanctoralRank.numericPrecedence >= 5 && isFestumDomini { return true }
        return false
    }
}
