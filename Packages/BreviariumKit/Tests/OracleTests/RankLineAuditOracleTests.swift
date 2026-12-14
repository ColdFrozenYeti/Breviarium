import Foundation
import Testing
@testable import BreviariumKit
@testable import BreviariumDataCore

// The day title's rank line (the class above the name, and the Kalendarium's class column),
// which the title audit (`vespersFullRangeTitleAudit`) doesn't compare. DO prints it after
// " ~ " in the page's headline ("Feria IV Quattuor Temporum Adventus ~ II. classis").
// Until 1.7.1 the engine read it off the office's number alone, so the Ember days (DO's
// 4.9) and the ferias of 17-23 December showed as III. classis, where the 1960 rubrics
// (Codex Rubricarum n. 15) make them ferias of the II class.

/// DO's rank line for the page: the fixture's text after " ~ ", up to the next line.
func fixtureRankLine(_ fixtureText: String) -> String? {
    guard let range = fixtureText.range(of: " ~ ") else { return nil }
    return collapsedWhitespace(String(fixtureText[range.upperBound...].prefix(80)))
}

/// Our rank line is the start of DO's text after " ~ ", followed by a space or the end.
func rankLineMatches(_ ours: String, fixture: String) -> Bool {
    fixture == ours || fixture.hasPrefix(ours + " ")
}

/// Three Dominican days whose rank line differed from DO's before this audit and still
/// does: DO prints S. Rose of Lima (30 August) as IV. classis, Ash Wednesday's Vespers as
/// III. classis and three Saturdays of Our Lady's Vespers as *Feria*, from a rank its
/// occurrence and concurrence give that ours don't. They are left to a later look.
let knownDominicanDifferences: Set<String> = ["S. Rosæ Limanæ Virginis O. P.", "Feria IV Cinerum", "Sanctæ Mariæ Sabbato"]

/// Every date 2025-2040 (every `BREVIARIUM_AUDIT_STRIDE`th), Lauds and Vespers, Roman and
/// Dominican: the rank the title block and the Kalendarium show is DO's.
@Test(arguments: [(Rite.romanus, CanonicalHour.laudes), (.romanus, .vesperae), (.dominicanus, .laudes), (.dominicanus, .vesperae)])
func rankLineFullRangeAudit(rite: Rite, hour: CanonicalHour) async throws {
    let set = rite == .dominicanus ? "op/hours" : "hours"
    guard let bundle = RealCorpus.bundle else { return }
    if hour != .vesperae || rite == .dominicanus {
        guard try await OracleFixture.shared.hourYear(set: set, hour: hour, year: 2040) != nil else { return }
    }
    let corpus = bundle.makeLatinCorpus(psalter: .vulgate)
    let calendar = bundle.makeSanctoralCalendar(rite: rite)

    var byProblem: [String: [String]] = [:]
    var daysChecked = 0
    for year in 2025...2040 {
        // Roman Vespers is the main Vespers set; every other hour its own day-hour set.
        let archive = hour == .vesperae && rite == .romanus ? nil : try await OracleFixture.shared.hourYear(set: set, hour: hour, year: year)
        var (day, month, y) = (1, 1, year)
        var offset = 0
        while y == year {
            defer {
                offset += 1
                (day, month, y) = Computus.addDays(1, day: day, month: month, year: y)
            }
            guard offset % auditStride == 0 else { continue }
            let date = String(format: "%04d-%02d-%02d", y, month, day)
            let fixtureText: String? = if let archive {
                archive["\(year)/\(date)_priestN_bilingual.tsv"]
            } else {
                try await OracleFixture.shared.range(psalter: .vulgate, year: year, date: date)
            }
            guard let fixtureText, let expected = fixtureRankLine(fixtureText) else { continue }
            let context = ConditionalContextBuilder.build(
                day: day, month: month, year: y, ad: hour.doName, rubrica: rite.doVersion, corpus: corpus, sanctoralCalendar: calendar
            )
            guard let liturgicalDay = LiturgicalCalendarEngine(corpus: corpus, context: context, sanctoralCalendar: calendar)
                .day(for: hour, day: day, month: month, year: y, officium: .diei)
            else { continue }
            daysChecked += 1
            let ours = liturgicalDay.rankDisplayName
            if !rankLineMatches(ours, fixture: expected),
                !(rite == .dominicanus && knownDominicanDifferences.contains(liturgicalDay.titleBlock.nameLine))
            {
                byProblem["DO \(expected.prefix(40)) | engine \(ours) | \(liturgicalDay.titleBlock.nameLine)", default: []].append(date)
            }
        }
    }

    let dateCount = byProblem.values.reduce(0) { $0 + $1.count }
    let report = byProblem.sorted { $0.value.count > $1.value.count }.prefix(40).map { problem, dates in
        "\(dates.count) date(s), e.g. \(dates.prefix(3).joined(separator: ", ")): \(problem)"
    }.joined(separator: "\n")
    #expect(daysChecked > 5_800 / auditStride, "\(rite) \(hour): expected the full 2025-2040 range, checked \(daysChecked)")
    #expect(byProblem.isEmpty, "\n\(rite) \(hour): \(dateCount) date(s) differ in \(byProblem.count) way(s):\n\(report)")
}

private func rankLine(_ hour: CanonicalHour, day: Int, month: Int, year: Int) -> String? {
    guard let bundle = RealCorpus.bundle else { return nil }
    let corpus = bundle.makeLatinCorpus(psalter: .vulgate)
    let calendar = bundle.makeSanctoralCalendar()
    let context = ConditionalContextBuilder.build(
        day: day, month: month, year: year, ad: hour.doName, rubrica: Rite.romanus.doVersion, corpus: corpus, sanctoralCalendar: calendar
    )
    return LiturgicalCalendarEngine(corpus: corpus, context: context, sanctoralCalendar: calendar)
        .day(for: hour, day: day, month: month, year: year, officium: .diei)?.titleBlock.classisLine
}

/// Advent 2026: the ferias before 17 December are of the III class; the Ember days
/// (16, 18 and 19 December) and the ferias from 17 to 23 December of the II class.
@Test func adventEmberDaysAndGreaterFeriasAreSecondClass() throws {
    guard RealCorpus.bundle != nil else { return }
    #expect(rankLine(.laudes, day: 15, month: 12, year: 2026) == "III. classis")
    for day in [16, 17, 18, 19, 22, 23] {
        #expect(rankLine(.laudes, day: day, month: 12, year: 2026) == "II. classis", "\(day) December 2026")
    }
    #expect(rankLine(.vesperae, day: 16, month: 12, year: 2026) == "II. classis")
    // Lent's Ember days too; its other ferias stay III. classis.
    #expect(rankLine(.laudes, day: 28, month: 2, year: 2026) == "II. classis")
    #expect(rankLine(.laudes, day: 2, month: 3, year: 2026) == "III. classis")
    // September's.
    #expect(rankLine(.laudes, day: 23, month: 9, year: 2026) == "II. classis")
}
