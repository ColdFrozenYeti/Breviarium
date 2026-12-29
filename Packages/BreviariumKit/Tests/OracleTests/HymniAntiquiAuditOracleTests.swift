import Foundation
import Testing
@testable import BreviariumKit

// 2.1, *Hymni antiqui* (`docs/hymni-antiqui.md`): the hymn of every hour, 1962 and 1954, against
// DO's with "Use antique hymns" on (`scripts/hymni-antiqui-fixtures.py`). Only the hymn differs
// with that option, so the fixtures hold it alone; the ordinary audits cover the rest.
// `BREVIARIUM_AUDIT_YEAR(S)`, `BREVIARIUM_AUDIT_HOURS` and `BREVIARIUM_AUDIT_STRIDE` narrow a run.

private struct HymnFixture: Decodable {
    var texts: [[String]]
    var days: [String: Int]
}

private func hymnFixture(_ set: String, _ hour: CanonicalHour) throws -> HymnFixture? {
    let url = OracleFixture.repoRoot.appendingPathComponent("data/oracle-fixtures/hymni-antiqui/\(set)/\(hour.doName).json.gz")
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["gzip", "-dc", url.path]
    let pipe = Pipe()
    process.standardOutput = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return try JSONDecoder().decode(HymnFixture.self, from: data)
}

/// Letters only, J as I: DO's cell and the app's stanzas differ in layout and spacing.
private func letters(_ text: String) -> String {
    String(String.UnicodeScalarView(
        LatinOrthography.normalize(text).precomposedStringWithCanonicalMapping.unicodeScalars.filter { CharacterSet.letters.contains($0) }
    )).lowercased().replacingOccurrences(of: "j", with: "i")
}

private func appHymn(_ hour: Hour?) -> (latin: String, english: String, noted: Bool, paired: Bool)? {
    guard let units = hour?.sections.first(where: { $0.kind == .hymnus })?.units else { return nil }
    var latin = "", english = "", noted = false, paired = false
    for unit in units {
        switch unit {
        case .prose(let text, let translation):
            latin += text + " "
            english += (translation ?? "") + " "
            if translation != nil { paired = true }
        case .rubric(let text, let translation):
            latin += text + " "
            english += (translation ?? "") + " "
        case .englishNote(let text): noted = text == OldHymnEnglish.note
        default: break
        }
    }
    // The marker DO leaves in a joined hymn, there with the corrections off (`joinedHymnMarker`).
    func plain(_ text: String) -> String { letters(text.replacingOccurrences(of: #"(\{:[^}]*:\})?\bv\. "#, with: "", options: .regularExpression)) }
    return (plain(latin), plain(english), noted, paired)
}

private struct HymnAudit {
    var checked = 0
    var gapsFilled: [String] = []
    var problems: [String: [String]] = [:]
    var noted = 0
    var englishKept = 0
    var asPrinted = 0
}

/// Where DO's option keeps the revised hymn or doxology (`docs/hymni-antiqui.md` §3): the
/// Epiphany and its week, and the vigil in 1954.
private let gapDates: Set<String> = Set((5...13).map { String(format: "01-%02d", $0) })

/// Where the 1912 Antiphonale's older hymns differ from DO's (§3 again), as the audit's own
/// list, letters only: DO's words, then the book's.
private let printedReadings: [(String, String)] = [
    ("et vota solvámus tibi", "et ora solvámus tibi"),
    ("confírmet actus strénuos", "infórmet actus strénuos"),
    ("pallens facéssat", "pallens fatíscat"),
    ("qua maior exstat cáritas", "quo maior exstet cáritas"),
    ("ut vana cuncta próterat", "ut vana cuncta térreat"),
    ("qui lúcidas centrum", "qui lúcidum centrum"),
    ("ut stirpe ab una", "ut stirpe una"),
    ("mentis diéscant", "mentis dehíscant"),
    ("dimítte nostra crímina et da quiéta", "dimítte nunc peccámina et da quiéta"),
    ("nemorúmque cultor", "eremíque cultor"),
    ("ob sacrum cuius túmulum", "ad sacrum cuius túmulum"),
    ("et luculénta prǽdia", "et lutulénta prǽdia"),
    ("cum spíritu paráclito nunc et per omne sǽculum", "cum spíritu paráclito et nunc et in perpétuum"),
    ("deo patri sit glória et fílio qui a mórtuis", "glória patri dómino natóque qui a mórtuis"),
    (
        "sit decus patri genitǽque proli et tibi compar utriúsque virtus spíritus semper deus unus omni témporis ævo",
        "glória patri genitǽque proli et tibi compar utriúsque semper spíritus alme deus unus omni témpore sæcli"
    ),
    ("iesu tibi sit glória qui natus es de vírgine cum patre et almo", "glória tibi dómine qui natus es de vírgine cum patre et sancto"),
    ("iesu tibi sit glória qui passus es pro sérvulis cum patre et almo", "glória tibi dómine qui passus es pro sérvulis cum patre et sancto"),
    ("iesu tibi sit glória qui apparuísti géntibus cum patre et almo", "glória tibi dómine qui apparuísti hódie cum patre et sancto"),
    ("iesu tibi sit glória qui te revélas párvulis cum patre et almo", "glória tibi dómine qui apparuísti hódie cum patre et sancto"),
    ("glória tibi dómine qui natus es de vírgine cum patre et almo", "glória tibi dómine qui natus es de vírgine cum patre et sancto"),
].map { (letters($0.0), letters($0.1)) }

private func asPrinted(_ hymn: String) -> String {
    printedReadings.reduce(hymn) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
}

/// The feasts whose hymn the book names (first Vespers on the eve): the Stigmata, St
/// Gabriel, and St Mary Magdalene's Vespers (at Matins where the eve hasn't had it).
private func printedHymn(_ date: String, editio: Editio, hour: CanonicalHour) -> [String] {
    switch (date.dropFirst(5), editio, hour) {
    case ("09-16", .e1954, .vesperae), ("09-17", .e1954, .vesperae), ("09-17", .e1954, .matutinum), ("09-17", .e1954, .laudes):
        ["isteconféssordóminisacrátus", "iesucorónacélsior"]
    case ("03-23", .e1954, .vesperae), ("03-24", .e1954, .vesperae), ("03-24", .e1954, .matutinum): ["christesanctórumdecusangelórumrector"]
    case ("07-21", _, .vesperae), ("07-22", _, .vesperae), ("07-22", _, .matutinum): ["patersupérnilúminis"]
    default: []
    }
}

private func auditHymns(_ set: String, editio: Editio, hour: CanonicalHour, officium: Officium = .diei) throws -> HymnAudit? {
    guard let bundle = RealCorpus.bundle, let fixture = try hymnFixture(set, hour) else { return nil }
    let corpus = bundle.makeLatinCorpus(psalter: .vulgate), english = bundle.makeEnglishCorpus()
    let calendar = bundle.makeSanctoralCalendar(rite: .romanus, editio: editio)
    var audit = HymnAudit()
    for (offset, (name, index)) in fixture.days.sorted(by: { $0.key < $1.key }).enumerated() where offset % auditStride == 0 {
        // A votive Commune's page is named "C2 2026-01-01".
        let date = String(name.suffix(10)), code = name.count > 10 ? String(name.dropLast(11)) : nil
        let officium = try code.map { code in try #require(Officium.votives.first { $0.communeCode == code }) } ?? officium
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard auditYears.contains(parts[0]) else { continue }
        // No votive is said in the Triduum (`VotiveCommonsAuditOracleTests`).
        if code != nil, TemporalCycle.weekName(day: parts[2], month: parts[1], year: parts[0]) == "Quad6",
            Computus.dayOfWeek(day: parts[2], month: parts[1], year: parts[0]) >= 4 { continue }
        func assemble(correcting: Bool) -> Hour? {
            SectionResolver.$correctsDOErrors.withValue(correcting) {
                var context = ConditionalContextBuilder.build(
                    day: parts[2], month: parts[1], year: parts[0], ad: hour.doName, rubrica: Rite.romanus.doVersion(editio: editio), corpus: corpus,
                    sanctoralCalendar: calendar
                )
                context.hymniAntiqui = true
                // The 1954 votives' last stanza is the app's own (`docs/rubrics-votive-commons.md`).
                return HourAssembler.$votivesAsDO.withValue(code != nil) {
                    HourAssembler(corpus: corpus, context: context, calendar: calendar, englishCorpus: english)
                        .assemble(hour, day: parts[2], month: parts[1], year: parts[0], priest: false, officium: officium)
                }
            }
        }
        audit.checked += 1
        let app = appHymn(assemble(correcting: true))
        guard index >= 0 else {
            if app != nil { audit.problems["a hymn where DO has none", default: []].append(name) }
            continue
        }
        // Where DO joins two hymns (18 May 2026, 1954) it prints the second one's `v.` marker.
        let texts = fixture.texts[index].map { letters($0.replacingOccurrences(of: " v. ", with: " ")) }
        let latin = texts[0], translation = texts[1]
        guard let app else { audit.problems["no hymn; DO \(latin.prefix(30))", default: []].append(name); continue }
        if app.noted { audit.noted += 1 }
        if app.latin == latin, app.english == translation { continue }
        // The gaps filled: with DO's data as it is, the hymn must be DO's.
        guard let plain = appHymn(assemble(correcting: false)) else { audit.problems["no hymn uncorrected", default: []].append(name); continue }
        if plain.latin != latin {
            audit.problems["Latin: DO \(latin) | app \(plain.latin)", default: []].append(name)
        } else if plain.paired, plain.english != translation {
            audit.problems["English: DO \(translation) | app \(plain.english)", default: []].append(name)
        } else if officium == .parvumBMV ? app.latin.hasPrefix("meméntosalútisauctor") : gapDates.contains(String(date.dropFirst(5))), app.latin != latin {
            audit.gapsFilled.append(name)
        } else if app.latin != latin, app.latin == asPrinted(latin) || printedHymn(date, editio: editio, hour: hour).contains(where: app.latin.hasPrefix) {
            audit.asPrinted += 1
        } else if app.latin != latin {
            audit.problems["Latin corrected on an unexpected date: DO \(latin.prefix(60)) | app \(app.latin.prefix(60))", default: []].append(name)
        } else if app.english != translation, latin.hasPrefix("isteconféssor") || (latin.hasPrefix("laudamaterecclésia") && !app.paired) {
            // *Hac die lætus* keeps its own English, and St Mary Magdalene's other hymn has none.
            audit.englishKept += 1
        } else if app.english != translation {
            audit.problems["English \(plain.paired ? "changed" : "unpaired in DO's data") \(latin.prefix(30)): DO \(translation.prefix(90)) | app \(app.english.prefix(90))", default: []].append(name)
        }
    }
    return audit
}

private let allHours: [CanonicalHour] = [.matutinum, .laudes, .prima, .tertia, .sexta, .nona, .vesperae, .completorium]

private func check(_ set: String, editio: Editio, hour: CanonicalHour, officium: Officium) throws {
    if let only = ProcessInfo.processInfo.environment["BREVIARIUM_AUDIT_HOURS"], !only.isEmpty,
        !only.split(separator: ",").contains(Substring(hour.rawValue)) { return }
    guard let audit = try auditHymns(set, editio: editio, hour: hour, officium: officium) else { return }
    print("\(set) \(hour): \(audit.checked) checked, \(audit.noted) noted, \(audit.gapsFilled.count) gaps filled, \(audit.asPrinted) as printed in 1912, \(audit.englishKept) with other English than DO's")
    let text = audit.problems.sorted { $0.value.count > $1.value.count }.prefix(20)
        .map { "  \($0.value.count)x, e.g. \($0.value.prefix(3)): \($0.key)" }.joined(separator: "\n")
    #expect(audit.problems.isEmpty, "\n\(set) \(hour):\n\(text)")
}

@Test(arguments: [Editio.e1962, .e1954], allHours)
func hymniAntiquiAudit(editio: Editio, hour: CanonicalHour) throws {
    try check(editio == .e1962 ? "1962" : "1954", editio: editio, hour: hour, officium: .diei)
}

/// The Little Office, 2026.
@Test(arguments: [Editio.e1962, .e1954], allHours)
func hymniAntiquiLittleOfficeAudit(editio: Editio, hour: CanonicalHour) throws {
    try check(editio == .e1962 ? "1962-C12" : "1954-C12", editio: editio, hour: hour, officium: .parvumBMV)
}

/// The votive Communes, on the 2026 dates of `scripts/votives/dates.txt`.
@Test(arguments: [Editio.e1962, .e1954], allHours)
func hymniAntiquiVotiveCommonsAudit(editio: Editio, hour: CanonicalHour) throws {
    try check(editio == .e1962 ? "1962-votives" : "1954-votives", editio: editio, hour: hour, officium: .diei)
}
