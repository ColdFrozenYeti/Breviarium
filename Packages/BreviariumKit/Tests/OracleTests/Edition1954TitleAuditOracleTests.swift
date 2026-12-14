import Foundation
import Testing
@testable import BreviariumKit
@testable import BreviariumDataCore

// 2.0 Beta 1: the title block under *Editio 1954*, against the head of DO's page (`Name ~
// Rank <line under the title> Ad Laudes`): the old rank names (`RankDisplayName1954`) and the
// line under the title (`LiturgicalCalendarEngine.headLine`, at Vespers the concurrence's
// own line). `BREVIARIUM_AUDIT_YEAR(S)` and `BREVIARIUM_AUDIT_HOURS` narrow a run.

/// Letters only: DO's page head joins its lines with `<br/>`, which its text drops with
/// or without a space.
private func headKey(_ text: String) -> String {
    LatinOrthography.normalize(text).filter { !$0.isWhitespace }
}

/// DO's page head, less the *Scriptura* line it leaves at Compline, which names the
/// morning's office rather than the evening's: the app shows none there, as under 1962
/// (`DayHeadLine.swift`).
private func expectedHead(_ head: String, hour: CanonicalHour) -> String {
    guard hour == .completorium else { return head }
    return head.replacingOccurrences(of: #"Scriptura: .*(?= Ad Completorium)"#, with: "", options: .regularExpression)
}

/// Our page head as DO prints it: the name, the rank, the line under them and the hour.
private func ourHead(_ day: LiturgicalDay, hour: CanonicalHour) -> String {
    [day.titleBlock.nameLine, "~", day.rankDisplayName, day.titleBlock.commemorationLine ?? "", hour.title].joined(separator: " ")
}

private func titleProblems(
    hour: CanonicalHour, officium: Officium, set: String, years: ClosedRange<Int>, rankOnly: Bool = false
) async throws -> (problems: [String: [String]], checked: Int)? {
    guard let bundle = RealCorpus.bundle else { return nil }
    let corpus = bundle.makeLatinCorpus(psalter: .vulgate)
    let calendar = bundle.makeSanctoralCalendar(rite: .romanus, editio: .e1954)
    var problems: [String: [String]] = [:]
    var checked = 0
    for year in years {
        guard let archive = try await OracleFixture.shared.hourYear(set: set, hour: hour, year: year) else { continue }
        var (day, month, y) = (1, 1, year)
        while y == year {
            let date = String(format: "%04d-%02d-%02d", y, month, day)
            if let text = archive["\(year)/\(date)_priestN_bilingual.tsv"], let head = OracleFixture.rows(text).first {
                checked += 1
                let context = ConditionalContextBuilder.build(
                    day: day, month: month, year: y, ad: hour.doName, rubrica: Rite.romanus.doVersion(editio: .e1954),
                    corpus: corpus, sanctoralCalendar: calendar
                )
                let engine = LiturgicalCalendarEngine(corpus: corpus, context: context, sanctoralCalendar: calendar)
                let ours = engine.day(for: hour, day: day, month: month, year: y, officium: officium).map { ourHead($0, hour: hour) } ?? "-"
                if rankOnly {
                    // The name and the rank alone: DO's head goes on with the line under them
                    // (Commemoratio, Tempora, Vespera ...) or the hour's title.
                    let prefix = engine.day(for: hour, day: day, month: month, year: y, officium: officium)
                        .map { headKey("\($0.titleBlock.nameLine) ~ \($0.rankDisplayName)") } ?? "-"
                    let doKey = headKey(head.latin)
                    let rest = doKey.hasPrefix(prefix) ? String(doKey.dropFirst(prefix.count)) : nil
                    let next = ["Commemoratio", "InCommemoratione", "Tempora", "Scriptura", "Transfer", "Vespera", "Acapitulo", headKey(hour.title)]
                    if rest == nil || !next.contains(where: { rest!.hasPrefix($0) }) {
                        problems["DO \(collapsedWhitespace(head.latin).prefix(120)) | ours \(prefix)", default: []].append(date)
                    }
                } else if headKey(ours) != headKey(expectedHead(head.latin, hour: hour)) {
                    problems["DO \(collapsedWhitespace(head.latin)) | ours \(collapsedWhitespace(ours))", default: []].append(date)
                }
            }
            (day, month, y) = Computus.addDays(1, day: day, month: month, year: y)
        }
    }
    return (problems, checked)
}

private func report(_ problems: [String: [String]]) -> String {
    problems.sorted { $0.value.count > $1.value.count }.prefix(40)
        .map { "  \($0.value.count)x, e.g. \($0.value[0]): \($0.key)" }.joined(separator: "\n")
}

private func selected(_ hour: CanonicalHour) -> Bool {
    guard let only = ProcessInfo.processInfo.environment["BREVIARIUM_AUDIT_HOURS"], !only.isEmpty else { return true }
    return only.split(separator: ",").contains(Substring(hour.rawValue))
}

@Test(arguments: CanonicalHour.allCases)
func edition1954TitleAudit(hour: CanonicalHour) async throws {
    guard selected(hour), let (problems, checked) = try await titleProblems(hour: hour, officium: .diei, set: "da1954/hours", years: auditYears)
    else { return }
    guard checked > 0 else { return }
    #expect(problems.isEmpty, "\n1954 title \(hour): \(problems.values.map(\.count).reduce(0, +)) dates\n\(report(problems))")
}

@Test(arguments: votiveHours)
func edition1954VotiveTitleAudit(_ votive: VotiveHour) async throws {
    guard selected(votive.hour), let (problems, checked) = try await titleProblems(
        hour: votive.hour, officium: votive.officium, set: "da1954/votives/\(votive.votive)", years: auditYears
    ) else { return }
    guard checked > 0 else { return }
    #expect(problems.isEmpty, "\n1954 title \(votive): \(problems.values.map(\.count).reduce(0, +)) dates\n\(report(problems))")
}

/// The rank line alone, every hour.
@Test(arguments: CanonicalHour.allCases)
func edition1954RankAudit(hour: CanonicalHour) async throws {
    guard selected(hour), let (problems, checked) = try await titleProblems(
        hour: hour, officium: .diei, set: "da1954/hours", years: auditYears, rankOnly: true
    ) else { return }
    guard checked > 0 else { return }
    #expect(problems.isEmpty, "\n1954 rank \(hour): \(problems.values.map(\.count).reduce(0, +)) dates\n\(report(problems))")
}

/// 16 September 2026 under 1954: the rank line and the line under the title DO prints,
/// and the Kalendarium's row with its abbreviated rank.
@Test func edition1954TitleBlockSixteenthSeptember2026() {
    guard let bundle = RealCorpus.bundle else { return }
    let corpus = bundle.makeLatinCorpus(psalter: .vulgate)
    let calendar = bundle.makeSanctoralCalendar(rite: .romanus, editio: .e1954)
    func day(_ hour: CanonicalHour) -> LiturgicalDay? {
        let context = ConditionalContextBuilder.build(
            day: 16, month: 9, year: 2026, ad: hour.doName, rubrica: Rite.romanus.doVersion(editio: .e1954), corpus: corpus, sanctoralCalendar: calendar
        )
        return LiturgicalCalendarEngine(corpus: corpus, context: context, sanctoralCalendar: calendar).day(for: hour, day: 16, month: 9, year: 2026)
    }
    let laudes = day(.laudes)
    #expect(laudes?.titleBlock.classisLine == "Semiduplex")
    #expect(laudes?.titleBlock.commemorationLine == "Commemoratio ad Laudes tantum: Feria Quarta Quattuor Temporum Septembris")
    #expect(day(.matutinum)?.titleBlock.commemorationLine
        == "Tempora: Feria Quarta Quattuor Temporum Septembris\nScriptura ut in Feria II post Dominicam III. Septembris")
    let vespers = day(.vesperae)
    #expect(vespers?.titleBlock.nameLine == "Impressionis Stigmatum S. Francisci")
    #expect(vespers?.titleBlock.classisLine == "Duplex")
    #expect(vespers?.titleBlock.commemorationLine
        == "Commemoratio: Ss. Cornelii Papæ et Cypriani Episcopi, Martyrum\nVespera de sequenti; commemoratio de præcedenti")
    #expect(day(.completorium)?.titleBlock.commemorationLine == nil)

    let row = Kalendarium.month(year: 2026, month: 9, rite: .romanus, editio: .e1954, corpus: corpus, sanctoralCalendar: calendar)
        .first { $0.day == 16 }
    #expect(row?.classis == "semid.")
    #expect(Kalendarium.classis(of: "Duplex I. classis") == "I cl.")
    #expect(Kalendarium.classis(of: "Semiduplex Dominica II. classis") == "II cl.")
    #expect(Kalendarium.classis(of: "Duplex majus III. ordinis") == "dupl. maj.")
    #expect(Kalendarium.classis(of: "III. classis") == "III")
}
