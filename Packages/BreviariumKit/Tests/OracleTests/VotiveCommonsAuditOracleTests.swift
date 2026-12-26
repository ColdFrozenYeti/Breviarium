import Foundation
import Testing
@testable import BreviariumKit
@testable import BreviariumDataCore

// 2.1: the votive Communes (the Dedication, Our Lady, the saints' Commons) against DO's pages
// (`scripts/votives/generate-all.sh`), for 1962, 1954 (`da1954/`) and the Dominican rite
// (`op/`), in both psalters, with the 2044 hold-out. The day's commemorations and the 1954
// suffrage are the app's own (`docs/rubrics-votive-commons.md` §4), so they are left out of
// both sides here; `VotiveCommemorationTests` checks them against the rubrics. The 1954 *Iube*
// is compared as DO prints it, as in the other 1954 audits.
// `BREVIARIUM_AUDIT_RITES` (roman, da1954, op), `BREVIARIUM_AUDIT_VOTIVES` (C2, C8…) and
// `BREVIARIUM_AUDIT_HOURS` narrow a run.

enum VotiveRite: String, CaseIterable, Sendable {
    case roman, da1954, op
    var prefix: String { self == .roman ? "" : rawValue + "/" }
    var rite: Rite { self == .op ? .dominicanus : .romanus }
    var editio: Editio { self == .da1954 ? .e1954 : .e1962 }
}

struct VotiveCommon: CustomStringConvertible, Sendable {
    var rite: VotiveRite
    var hour: CanonicalHour
    var description: String { "\(rite) \(hour.doName)" }
}

private func selected(_ variable: String, _ value: String) -> Bool {
    guard let only = ProcessInfo.processInfo.environment[variable], !only.isEmpty else { return true }
    return only.split(separator: ",").contains(Substring(value))
}

private let votiveCommons = VotiveRite.allCases.flatMap { rite in CanonicalHour.allCases.map { VotiveCommon(rite: rite, hour: $0) } }
    .filter { selected("BREVIARIUM_AUDIT_RITES", $0.rite.rawValue) && selected("BREVIARIUM_AUDIT_HOURS", $0.hour.rawValue) }

private let votiveOffices = Officium.votives.filter { selected("BREVIARIUM_AUDIT_VOTIVES", $0.communeCode ?? "") }

/// DO's rows without the day's commemorations and the suffrage.
private func withoutCommemorations(_ rows: [BilingualRow]) -> [BilingualRow] {
    func cut(_ text: String) -> String {
        guard let range = text.range(of: #" Commemoratio(n of)?:? "#, options: .regularExpression) else { return text }
        return String(text[..<range.lowerBound])
    }
    return rows.compactMap { row in
        if row.latin.contains("Suffragium {") { return nil }
        guard row.latin.contains("Oratio {") else { return row }
        return BilingualRow(latin: cut(row.latin), english: cut(row.english))
    }
}

/// DO puts the name of the *day's* saint into the Commune's lessons ("Triumphális beáti Mártyris
/// Claræ dies"); the app prints *N.*, as the book does (decided 26 December 2026).
private func withoutDaysName(_ text: String) -> String {
    [
        (#"(Triumphális beáti Mártyris ).{1,60}?( dies hódie)"#, "N."), (#"(\bBeáti ).{1,60}?( dies, cu[ij]us festivitátem)"#, "N."),
        (#"(\bBeatórum ).{1,60}?( dies, quórum festivitátem)"#, "N. et N."), (#"(beáti Patris nostri ).{1,60}?( ad paradísum)"#, "N."),
        (#"(beatíssimi Patris nostri ).{1,60}?(, cu[ij]us hódie)"#, "N."), (#"(whereon the blessed Martyr ).{1,60}?( conquered)"#, "N."),
        (#"(The blessed ).{1,60}?(, whose Feast we are)"#, "N."), (#"(most blessed Father ).{1,60}?( whose Feast)"#, "N."),
        (#"(our blessed Father ).{1,60}?(,? passed)"#, "N."),
        // The Order's responsories.
        (#"(Gloriósus Dei amicus ).{1,60}?(, [IJ]esu Dómini)"#, "N."), (#"(Sancte ).{1,60}?(, Christi Conféssor)"#, "N."),
        (#"(Sapiens hic et fidélis ).{1,60}?( vere gressus)"#, "N."), (#"(O sante ).{1,60}?(, sidus áureum)"#, "N."), (#"(sub honóre beátæ ).{1,60}?(, \* )"#, "N."),
    ].reduce(text) { text, rule in
        text.replacingOccurrences(of: rule.0, with: "$1\(rule.1)$2", options: .regularExpression)
    }
}

/// Pages of the Dominican rite where DO is wrong (`docs/rubrics-votive-commons.md` §4).
private func isDOError(_ text: String, code: String, hour: CanonicalHour) -> Bool {
    // Our Lady in Paschaltide: DO doesn't change the psalms of the Cistercian Matins it reads
    // (84, 86, 95) into the Order's (95, 96, 97), as it does in the rest of the year.
    if code == "C11", hour == .matutinum, text.contains("Psalmus 84 [7]") && text.contains("Psalmus 95 [9]") { return true }
    // A martyr's Matins on Christmas Eve: *Regem Mártyrum*, the invitatory for three lessons,
    // though DO's own page has nine.
    return code == "C2" && hour == .matutinum && text.contains("Regem Mártyrum Dóminum")
}

/// DO's page without what it prints wrongly around the texts: the Order has no file for `C4c`,
/// `C5c` and `C7b`, and DO prints what it misses; and Prime's Gospel in English for several
/// martyrs in Paschaltide keeps the file's line marks and takes the Latin's I.
private func withoutDONoise(_ text: String) -> String {
    text.replacingOccurrences(of: "Versum 0 missing", with: "").replacingOccurrences(of: "In that time, Iesus said", with: "In that time, Jesus said")
        .replacingOccurrences(of: "~", with: "")
}

/// No votive is said in the Triduum, and DO's pages of it keep the Communes' alleluias there.
private func inTriduum(year: Int, month: Int, day: Int) -> Bool {
    TemporalCycle.weekName(day: day, month: month, year: year) == "Quad6" && Computus.dayOfWeek(day: day, month: month, year: year) >= 4
}

private func votiveArchive(_ path: String) throws -> [String: String]? {
    let url = OracleFixture.repoRoot.appendingPathComponent("data/oracle-fixtures/\(path).tar.gz")
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    return try OracleFixture.extractAndRead(archive: url)
}

/// The date and the priest of a page's name, `2026/2026-07-08_priestN_bilingual.tsv`.
private func page(_ name: String) -> (year: Int, month: Int, day: Int, priest: Bool)? {
    guard let match = name.firstMatch(of: /(\d{4})-(\d\d)-(\d\d)_priest([YN])_/) else { return nil }
    return (Int(match.1)!, Int(match.2)!, Int(match.3)!, match.4 == "Y")
}

@Test(arguments: votiveCommons)
func votiveCommonsAudit(_ common: VotiveCommon) throws {
    guard let bundle = RealCorpus.bundle else { return }
    let (rite, hour) = (common.rite, common.hour)
    let corpus = bundle.makeLatinCorpus(psalter: .vulgate), english = bundle.makeEnglishCorpus()
    let calendar = bundle.makeSanctoralCalendar(rite: rite.rite, editio: rite.editio)
    var report = DayHourAuditReport()
    for officium in votiveOffices {
        let code = officium.communeCode!
        for path in ["votives/\(code)/\(hour.doName)/2026", "holdout/2044-\(code)-\(hour.doName)"] {
            guard let archive = try votiveArchive(rite.prefix + path) else { Issue.record("\(rite.prefix + path) is missing"); continue }
            for (name, text) in archive.sorted(by: { $0.key < $1.key }) {
                guard let page = page(name), !inTriduum(year: page.year, month: page.month, day: page.day) else { continue }
                if rite == .op, isDOError(text, code: code, hour: hour) { report.daysChecked += 1; continue }
                let text = rite == .op ? withoutDONoise(text) : text
                let rows = withoutCommemorations(withoutMartyrology(OracleFixture.rows(text)))
                    .map { BilingualRow(latin: withoutDaysName($0.latin), english: withoutDaysName($0.english)) }
                let label = "\(code) \(name.suffix(40))"
                func audited(correcting: Bool) -> DayHourAuditReport {
                    var single = DayHourAuditReport()
                    let (assembled, title) = HourAssembler.$votivesAsDO.withValue(true) {
                        HourAssembler.$saysIubeAsSaid.withValue(false) {
                            SectionResolver.$correctsDOErrors.withValue(correcting) {
                                assembleDayHour(
                                    hour, day: page.day, month: page.month, year: page.year, priest: page.priest, bundle: bundle, corpus: corpus,
                                    english: english, calendar: calendar, officium: officium, rite: rite.rite, editio: rite.editio
                                )
                            }
                        }
                    }
                    guard let assembled else { single.failedToAssemble.append(label); return single }
                    // Where the Order's text has no English, DO repeats the Latin beside it.
                    let (hour, rows) = rite == .op ? reconciledEnglish(assembled, rows: rows) : (assembled, rows)
                    single.add(hour: hour, rows: rows, title: title, date: label)
                    return single
                }
                let single = audited(correcting: true)
                // A page that differs only by a correction of DO's data must match DO exactly
                // without it, as in the other audits.
                let explained = !single.text.isEmpty && audited(correcting: false).text.isEmpty
                if explained { report.daysChecked += 1 } else { report.merge(single) }
            }
        }
    }
    #expect(report.daysChecked > 0)
    #expect(report.text.isEmpty, "\n\(common) (\(report.daysChecked) pages):\n\(report.text)")
}

@Test(arguments: votiveCommons)
func votiveCommonsBeaAudit(_ common: VotiveCommon) throws {
    guard let bundle = RealCorpus.bundle else { return }
    let (rite, hour) = (common.rite, common.hour)
    let corpus = bundle.makeLatinCorpus(psalter: .pius12)
    let calendar = bundle.makeSanctoralCalendar(rite: rite.rite, editio: rite.editio)
    var problems: [String: [String]] = [:]
    var pages = 0
    for officium in votiveOffices {
        let code = officium.communeCode!
        guard let archive = try votiveArchive("\(rite.prefix)votives-bea/\(code)/\(hour.doName)/2026") else { Issue.record("\(code) is missing"); continue }
        for (name, text) in archive.sorted(by: { $0.key < $1.key }) {
            guard let page = page(name), !inTriduum(year: page.year, month: page.month, day: page.day) else { continue }
            pages += 1
            if rite == .op, isDOError(text, code: code, hour: hour) { continue }
            let text = rite == .op ? withoutDONoise(text) : text
            func found(correcting: Bool) -> [String] {
                let (assembled, _) = HourAssembler.$votivesAsDO.withValue(true) {
                    HourAssembler.$saysIubeAsSaid.withValue(false) {
                        SectionResolver.$correctsDOErrors.withValue(correcting) {
                            assembleDayHour(
                                hour, day: page.day, month: page.month, year: page.year, priest: false, bundle: bundle, corpus: corpus,
                                english: nil, calendar: calendar, officium: officium, rite: rite.rite, editio: rite.editio
                            )
                        }
                    }
                }
                guard let assembled else { return ["not assembled"] }
                var found = latinContentMisses(hour: assembled, rows: [BilingualRow(latin: withoutDaysName(text), english: "")]).map { "[\($0.0)] \($0.1.prefix(auditPrefix))" }
                let expected = dayHourFixturePsalms(text), actual = dayHourRenderedPsalms(assembled)
                if expected.count != actual.count {
                    found.append("DO \(expected.map { $0.title }) | engine \(actual.map { $0.title })")
                } else if let (e, a) = zip(expected, actual).first(where: { $0 != $1 }) {
                    found.append("DO \(e) | engine \(a)".prefix(400).description)
                }
                return found
            }
            let single = found(correcting: true)
            if single.isEmpty || found(correcting: false).isEmpty { continue }
            for key in single { problems[key, default: []].append("\(code) \(name)") }
        }
    }
    let text = problems.sorted { $0.value.count > $1.value.count }.prefix(25)
        .map { "  \($0.value.count)x, e.g. \($0.value[0]): \($0.key)" }.joined(separator: "\n")
    #expect(pages > 0)
    #expect(problems.isEmpty, "\n\(common) (Pius XII, \(pages) pages):\n\(text)")
}
