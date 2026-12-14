import Foundation
import Testing
@testable import BreviariumKit

// 2.0 Beta 1: the 1954 Roman office (DO's `Divino Afflatu - 1954`, `docs/2.0_Beta_1_plan.md`,
// `docs/rubrics-da1954.md`) against DO's own renders under `da1954/`, every hour, both
// psalters, the 2044 hold-out, the Little Office and the Office of the Dead: the same checks
// as the 1962 and Dominican audits. `BREVIARIUM_AUDIT_YEAR(S)`, `BREVIARIUM_AUDIT_HOURS`,
// `BREVIARIUM_AUDIT_VOTIVES` and `BREVIARIUM_AUDIT_STRIDE` narrow a run. Each test does
// nothing until its fixtures are there.

private func hourSelected(_ hour: CanonicalHour) -> Bool {
    guard let only = ProcessInfo.processInfo.environment["BREVIARIUM_AUDIT_HOURS"], !only.isEmpty else { return true }
    return only.split(separator: ",").contains(Substring(hour.rawValue))
}

private func votiveSelected(_ votive: VotiveHour) -> Bool {
    let env = ProcessInfo.processInfo.environment
    if let only = env["BREVIARIUM_AUDIT_VOTIVES"], !only.isEmpty, !only.split(separator: ",").contains(Substring(votive.votive)) { return false }
    return hourSelected(votive.hour)
}

/// The bilingual 1954 pages of `archives` (one per year), every `auditStride`th date.
private func edition1954BilingualReport(
    hour: CanonicalHour, officium: Officium, archives: [(year: Int, archive: [String: String])], priests: [Bool]
) -> DayHourAuditReport? {
    guard let bundle = RealCorpus.bundle else { return nil }
    let corpus = bundle.makeLatinCorpus(psalter: .vulgate)
    let english = bundle.makeEnglishCorpus()
    let calendar = bundle.makeSanctoralCalendar(rite: .romanus, editio: .e1954)
    var report = DayHourAuditReport()
    for (year, archive) in archives {
        for priest in priests {
            var (day, month, y) = (1, 1, year)
            var offset = 0
            while y == year {
                let date = String(format: "%04d-%02d-%02d", y, month, day)
                if offset % auditStride == 0, let text = archive["\(year)/\(date)_priest\(priest ? "Y" : "N")_bilingual.tsv"] {
                    func assemble() -> (Hour?, String?) {
                        assembleDayHour(
                            hour, day: day, month: month, year: y, priest: priest, bundle: bundle, corpus: corpus, english: english,
                            calendar: calendar, officium: officium, rite: .romanus, editio: .e1954
                        )
                    }
                    let (assembled, title) = assemble()
                    let label = date + (priest ? " priest" : "")
                    if let assembled {
                        let rows = withoutMartyrology(OracleFixture.rows(text))
                        var single = DayHourAuditReport()
                        single.add(hour: assembled, rows: rows, title: title, date: label)
                        // As in the Dominican audit: a page that differs only by a correction of
                        // DO's data (`SectionResolver.correctsDOErrors`) must match DO exactly
                        // with the corrections off (the Patronage of St Joseph's English psalm).
                        // The same for the app's own departure, the 1954 *Iube* (`HourAssembler.iubeAsSaid`),
                        // alone or with the corrections.
                        var corrected = false
                        if !single.text.isEmpty {
                            for correcting in [true, false] where !corrected {
                                let (uncorrected, uncorrectedTitle) = HourAssembler.$saysIubeAsSaid.withValue(false) {
                                    SectionResolver.$correctsDOErrors.withValue(correcting) { assemble() }
                                }
                                if let uncorrected {
                                    var check = DayHourAuditReport()
                                    check.add(hour: uncorrected, rows: rows, title: uncorrectedTitle, date: label)
                                    corrected = check.text.isEmpty
                                }
                            }
                        }
                        if corrected { report.daysChecked += 1 } else { report.merge(single) }
                    } else {
                        report.failedToAssemble.append(date)
                    }
                }
                offset += 1
                (day, month, y) = Computus.addDays(1, day: day, month: month, year: y)
            }
        }
    }
    return report
}

/// The Latin of the Pius XII pages: content and every psalm's title and verses.
private func edition1954BeaProblems(
    hour: CanonicalHour, officium: Officium, archives: [(year: Int, archive: [String: String])]
) -> (problems: [String: [String]], daysChecked: Int)? {
    guard let bundle = RealCorpus.bundle else { return nil }
    let corpus = bundle.makeLatinCorpus(psalter: .pius12)
    let calendar = bundle.makeSanctoralCalendar(rite: .romanus, editio: .e1954)
    var problems: [String: [String]] = [:]
    var daysChecked = 0
    for (year, archive) in archives {
        var (day, month, y) = (1, 1, year)
        var offset = 0
        while y == year {
            let date = String(format: "%04d-%02d-%02d", y, month, day)
            if offset % auditStride == 0, let text = archive["\(year)/\(date)_priestN_latin.txt"] {
                let (assembled, _) = assembleDayHour(
                    hour, day: day, month: month, year: y, priest: false, bundle: bundle, corpus: corpus, english: nil,
                    calendar: calendar, officium: officium, rite: .romanus, editio: .e1954
                )
                if var assembled {
                    daysChecked += 1
                    var found = latinContentMisses(hour: assembled, rows: [BilingualRow(latin: text, english: "")])
                        .map { "[\($0.0)] \($0.1.prefix(auditPrefix))" }
                    // A page that differs only by the app's own 1954 *Iube* (`HourAssembler.iubeAsSaid`)
                    // must match DO exactly with it off, as in the bilingual audit.
                    if !found.isEmpty {
                        let (uncorrected, _) = HourAssembler.$saysIubeAsSaid.withValue(false) {
                            assembleDayHour(
                                hour, day: day, month: month, year: y, priest: false, bundle: bundle, corpus: corpus, english: nil,
                                calendar: calendar, officium: officium, rite: .romanus, editio: .e1954
                            )
                        }
                        if let uncorrected {
                            let misses = latinContentMisses(hour: uncorrected, rows: [BilingualRow(latin: text, english: "")])
                            if misses.isEmpty { found = []; assembled = uncorrected }
                        }
                    }
                    let expected = dayHourFixturePsalms(text)
                    let actual = dayHourRenderedPsalms(assembled)
                    if expected.count != actual.count {
                        found.append("DO \(expected.map { $0.title }) | engine \(actual.map { $0.title })")
                    } else if let (e, a) = zip(expected, actual).first(where: { $0 != $1 }) {
                        found.append("DO \(e) | engine \(a)".prefix(400).description)
                    }
                    for key in found { problems[key, default: []].append(date) }
                } else {
                    problems["not assembled", default: []].append(date)
                }
            }
            offset += 1
            (day, month, y) = Computus.addDays(1, day: day, month: month, year: y)
        }
    }
    return (problems, daysChecked)
}

private func problemsText(_ problems: [String: [String]]) -> String {
    problems.sorted { $0.value.count > $1.value.count }.prefix(25)
        .map { "  \($0.value.count)x, e.g. \($0.value.first!): \($0.key)" }.joined(separator: "\n")
}

private func archives(_ set: String, hour: CanonicalHour, years: ClosedRange<Int>) async throws -> [(year: Int, archive: [String: String])] {
    var result: [(year: Int, archive: [String: String])] = []
    for year in years {
        if let archive = try await OracleFixture.shared.hourYear(set: set, hour: hour, year: year) { result.append((year, archive)) }
    }
    return result
}

@Test(arguments: [CanonicalHour.vesperae, .completorium, .tertia, .sexta, .nona, .prima, .laudes, .matutinum])
func edition1954FullRangeAudit(hour: CanonicalHour) async throws {
    guard hourSelected(hour) else { return }
    let archives = try await archives("da1954/hours", hour: hour, years: auditYears)
    guard !archives.isEmpty, let report = edition1954BilingualReport(hour: hour, officium: .diei, archives: archives, priests: [false]) else { return }
    #expect(report.daysChecked > archives.count * 362 / auditStride, "1954 \(hour): checked \(report.daysChecked)")
    #expect(report.text.isEmpty, "\n1954 \(hour):\n\(report.text)")
}

/// The Pius XII psalter under *Editio 1954* (`da1954/hours-bea`).
@Test(arguments: [CanonicalHour.vesperae, .completorium, .tertia, .sexta, .nona, .prima, .laudes, .matutinum])
func edition1954FullRangeBeaAudit(hour: CanonicalHour) async throws {
    guard hourSelected(hour) else { return }
    let archives = try await archives("da1954/hours-bea", hour: hour, years: auditYears)
    guard !archives.isEmpty, let (problems, daysChecked) = edition1954BeaProblems(hour: hour, officium: .diei, archives: archives) else { return }
    #expect(daysChecked > archives.count * 362 / auditStride, "1954 \(hour) (Pius XII): checked \(daysChecked)")
    #expect(problems.isEmpty, "\n1954 \(hour) (Pius XII): \(problems.count) distinct\n\(problemsText(problems))")
}

/// The 2044 hold-out, priest on and off.
@Test(arguments: [CanonicalHour.vesperae, .completorium, .tertia, .sexta, .nona, .prima, .laudes, .matutinum])
func edition1954Holdout2044(hour: CanonicalHour) async throws {
    let path = OracleFixture.repoRoot.appendingPathComponent("data/oracle-fixtures/da1954/holdout/2044-\(hour.doName).tar.gz")
    guard hourSelected(hour), FileManager.default.fileExists(atPath: path.path) else { return }
    let archive = try OracleFixture.extractAndRead(archive: path)
    guard let report = edition1954BilingualReport(hour: hour, officium: .diei, archives: [(2044, archive)], priests: [false, true]) else { return }
    #expect(report.daysChecked >= 2 * 366 / auditStride, "1954 2044 \(hour): checked \(report.daysChecked)")
    #expect(report.text.isEmpty, "\n1954 2044 \(hour):\n\(report.text)")
}

/// The Little Office (C12) and the Office of the Dead (C9) under *Editio 1954*, both
/// psalters, and their 2044 hold-outs.
@Test(arguments: votiveHours)
func edition1954VotiveAudit(_ votive: VotiveHour) async throws {
    guard votiveSelected(votive) else { return }
    let bilingual = try await archives("da1954/votives/\(votive.votive)", hour: votive.hour, years: 2025...2040)
    if !bilingual.isEmpty, let report = edition1954BilingualReport(hour: votive.hour, officium: votive.officium, archives: bilingual, priests: [false]) {
        #expect(report.daysChecked >= 365 / auditStride, "1954 \(votive): checked \(report.daysChecked)")
        #expect(report.text.isEmpty, "\n1954 \(votive):\n\(report.text)")
    }
    let bea = try await archives("da1954/votives-bea/\(votive.votive)", hour: votive.hour, years: 2025...2040)
    if !bea.isEmpty, let (problems, daysChecked) = edition1954BeaProblems(hour: votive.hour, officium: votive.officium, archives: bea) {
        #expect(daysChecked >= 365 / auditStride, "1954 \(votive) (Pius XII): checked \(daysChecked)")
        #expect(problems.isEmpty, "\n1954 \(votive) (Pius XII): \(problems.count) distinct\n\(problemsText(problems))")
    }
    let path = OracleFixture.repoRoot.appendingPathComponent("data/oracle-fixtures/da1954/holdout/2044-\(votive.votive)-\(votive.hour.doName).tar.gz")
    if FileManager.default.fileExists(atPath: path.path) {
        let archive = try OracleFixture.extractAndRead(archive: path)
        if let report = edition1954BilingualReport(hour: votive.hour, officium: votive.officium, archives: [(2044, archive)], priests: [false, true]) {
            #expect(report.daysChecked >= 2 * 366 / auditStride, "1954 2044 \(votive): checked \(report.daysChecked)")
            #expect(report.text.isEmpty, "\n1954 2044 \(votive):\n\(report.text)")
        }
    }
}
