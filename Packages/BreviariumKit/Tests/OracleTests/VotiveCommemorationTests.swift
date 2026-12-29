import Foundation
import Testing
@testable import BreviariumKit
@testable import BreviariumDataCore

// A votive Commune is said as a feast of the I class, and commemorates of the day it replaces
// only what the rubrics allow (decided 26 December 2026; DO commemorates the day whatever its
// rank). These expectations come from the rubrics, not from DO: 1960, nn. 107-114, and
// *Divino Afflatu*'s Titulus VII, n. 1 (`docs/rubrics-votive-commons.md` §4).

private struct Books: @unchecked Sendable {
    var bundle: DataBundle, corpus: OfficeCorpus, english: OfficeCorpus, calendar: SanctoralCalendar

    init?(rite: Rite, editio: Editio) {
        guard let bundle = RealCorpus.bundle else { return nil }
        (self.bundle, corpus, english) = (bundle, bundle.makeLatinCorpus(psalter: .vulgate), bundle.makeEnglishCorpus())
        calendar = bundle.makeSanctoralCalendar(rite: rite, editio: editio)
    }

    static let roman1962 = Books(rite: .romanus, editio: .e1962)
    static let roman1954 = Books(rite: .romanus, editio: .e1954)
    static let dominican = Books(rite: .dominicanus, editio: .e1962)
}

private func commemorations(
    _ officium: Officium, _ hour: CanonicalHour, _ date: String, rite: Rite = .romanus, editio: Editio = .e1962
) throws -> [String]? {
    guard let books = rite == .dominicanus ? Books.dominican : editio == .e1954 ? Books.roman1954 : Books.roman1962 else { return nil }
    let parts = date.split(separator: "-").compactMap { Int($0) }
    let (assembled, _) = assembleDayHour(
        hour, day: parts[2], month: parts[1], year: parts[0], priest: false, bundle: books.bundle, corpus: books.corpus,
        english: books.english, calendar: books.calendar, officium: officium, rite: rite, editio: editio
    )
    let hour = try #require(assembled)
    return hour.sections.filter { $0.kind == .oratio }.flatMap(\.units).compactMap {
        if case .rubric(let text, _) = $0, text.hasPrefix("Commemoratio ") { return String(text.dropFirst("Commemoratio ".count)) }
        return nil
    }
}

/// Asserts the commemorations at Lauds or Vespers of a votive office, in order.
private func expect(
    of officium: Officium = .martyrPontifex, _ hour: CanonicalHour, _ date: String, rite: Rite = .romanus, editio: Editio = .e1962,
    _ expected: [String], sourceLocation: SourceLocation = #_sourceLocation
) throws {
    guard let found = try commemorations(officium, hour, date, rite: rite, editio: editio) else { return }
    #expect(found == expected, "\(date) \(hour.doName)", sourceLocation: sourceLocation)
}

// MARK: - 1960

@Suite struct VotiveCommemorations1960 {
    /// n. 111: under a I class office only a privileged commemoration, so not a III class saint.
    @Test func ordinaryDayHasNone() throws {
        try expect(.laudes, "2026-07-08", [])
        try expect(.vesperae, "2026-07-08", [])
        try expect(.laudes, "2026-08-14", [])
    }

    @Test func sundayIsCommemorated() throws {
        try expect(.vesperae, "2026-07-11", ["Dominica VII Post Pentecosten"])
        try expect(.laudes, "2026-07-12", ["Dominica VII Post Pentecosten"])
        try expect(.vesperae, "2026-07-12", ["Dominica VII Post Pentecosten"])
    }

    /// One commemoration at most, the season's first (nn. 111 and 113): 8 December in Advent.
    @Test func oneOnlyAndTheSeasonFirst() throws {
        try expect(.laudes, "2026-12-08", ["Feria III infra Hebdomadam II Adventus"])
        try expect(.laudes, "2026-03-19", ["Feria Quinta infra Hebdomadam IV in Quadragesima"])
        try expect(.laudes, "2026-06-29", ["SS. Apostolorum Petri et Pauli"])
    }

    @Test func privilegedFerias() throws {
        try expect(.laudes, "2026-03-02", ["Feria Secunda infra Hebdomadam II in Quadragesima"])
        try expect(.vesperae, "2026-03-02", ["Feria Secunda infra Hebdomadam II in Quadragesima"])
        // The Ember days of September have Lauds, no Vespers.
        try expect(.laudes, "2026-09-23", ["Feria Quarta Quattuor Temporum Septembris"])
        try expect(.vesperae, "2026-09-23", [])
        // Before the Sunday, the Sunday.
        try expect(.vesperae, "2026-02-21", ["Dominica I in Quadragesima"])
    }

    @Test func octavesAndTheVigilOfChristmas() throws {
        try expect(.laudes, "2026-04-06", ["Die II infra octavam Paschæ"])
        try expect(.laudes, "2026-12-29", ["Diei V infra Octavam Nativitatis"])
        try expect(.laudes, "2026-12-24", ["In Vigilia Nativitatis Domini"])
        try expect(.vesperae, "2026-12-24", ["In Nativitate Domini"])
    }

    /// n. 16: Christ the King takes the Sunday's place.
    @Test func feastOfTheLordInTheSundaysPlace() throws {
        try expect(.laudes, "2026-10-25", ["Domini Nostri Iesu Christi Regis"])
        try expect(.vesperae, "2026-10-24", ["Domini Nostri Iesu Christi Regis"])
    }

    /// n. 112: the Dedication is a feast of the Lord, so no Sunday and no other feast of his;
    /// Our Lady's common excludes her own feasts, not the Sunday.
    @Test func samePersonIsExcluded() throws {
        try expect(of: .dedicatio, .laudes, "2026-07-12", [])
        try expect(of: .dedicatio, .laudes, "2026-10-25", [])
        try expect(of: .dedicatio, .laudes, "2026-06-29", ["SS. Apostolorum Petri et Pauli"])
        try expect(of: .beataMaria, .laudes, "2026-08-15", [])
        try expect(of: .beataMaria, .laudes, "2026-07-12", ["Dominica VII Post Pentecosten"])
    }

    @Test func allSoulsIsNeverCommemorated() throws {
        try expect(.laudes, "2026-11-02", [])
    }

    @Test func dominicanRiteFollowsTheSameRule() throws {
        try expect(.laudes, "2026-07-08", rite: .dominicanus, [])
        try expect(.laudes, "2026-08-04", rite: .dominicanus, ["S. Dominici Confessoris Patris Nostri"])
        try expect(.vesperae, "2026-05-09", rite: .dominicanus, ["Dominica V Post Pascha"])
        try expect(.laudes, "2026-04-06", rite: .dominicanus, ["Die II infra octavam Paschæ"])
    }
}

// MARK: - 1954

@Suite struct VotiveCommemorations1954 {
    /// Titulus VII, n. 1: a double or semidouble at Lauds only; the office that follows at
    /// Vespers.
    @Test func doublesAtLaudsAndTheFollowingOfficeAtVespers() throws {
        try expect(.laudes, "2026-07-08", editio: .e1954, ["S. Elisabeth Reg. Portugaliæ Viduæ"])
        try expect(.vesperae, "2026-07-08", editio: .e1954, [])
        try expect(.vesperae, "2026-07-07", editio: .e1954, ["S. Elisabeth Reg. Portugaliæ Viduæ"])
    }

    /// Neither a simple, nor a common vigil, nor a day in a common octave.
    @Test func simplesVigilsAndCommonOctavesAreOmitted() throws {
        try expect(.laudes, "2026-02-03", editio: .e1954, [])
        try expect(.laudes, "2026-08-14", editio: .e1954, [])
        try expect(.laudes, "2026-12-09", editio: .e1954, ["Feria IV infra Hebdomadam II Adventus"])
    }

    /// n. 5: the concurrent office first, then the Sunday.
    @Test func concurrentOfficeComesFirst() throws {
        try expect(.vesperae, "2026-07-12", editio: .e1954, ["S. Anacleti Papæ et Martyris", "Dominica VII Post Pentecosten"])
        try expect(.vesperae, "2026-07-11", editio: .e1954, ["Dominica VII Post Pentecosten", "S. Ioannis Gualberti Abbatis"])
    }

    /// n. 5: a greater double, a double, then the feria.
    @Test func orderAtLauds() throws {
        try expect(.laudes, "2026-03-27", editio: .e1954, [
            "Septem Dolorum Beatæ Mariæ Virginis", "S. Ioannis Damasceni Confessoris et Ecclesiæ Doctoris", "Feria Sexta",
        ])
        try expect(.laudes, "2026-12-16", editio: .e1954, ["S. Eusebii Episcopi et Martyris", "Feria IV Quattuor Temporum in Adventu"])
    }

    @Test func privilegedOctaves() throws {
        try expect(.laudes, "2026-05-17", editio: .e1954, [
            "Dominica infra Octavam Ascensionis", "S. Paschalis Baylon Confessoris", "Octavæ Ascensionis",
        ])
        try expect(.vesperae, "2026-06-10", editio: .e1954, ["In Octava Sanctissimi Corporis Christi", "S. Barnabæ Apostoli"])
        try expect(.laudes, "2026-01-05", editio: .e1954, ["In Vigilia Epiphaniæ"])
        // The days before and after: St Augustine of Canterbury within Pentecost's octave.
        try expect(.vesperae, "2026-05-27", editio: .e1954, ["Feria Quinta infra octavam Pentecostes", "S. Augustini Episcopi et Confessoris"])
    }

    /// Of the Rogation days only the Monday is a greater feria, and at Lauds only.
    @Test func rogationMondayAtLaudsOnly() throws {
        try expect(.laudes, "2026-05-11", editio: .e1954, ["Feria Secunda in Rogationibus"])
        try expect(.vesperae, "2026-05-11", editio: .e1954, ["Ss. Nerei, Achillei et Domitillæ Virg. atque Pancratii Martyrum"])
        try expect(.laudes, "2026-05-12", editio: .e1954, ["Ss. Nerei, Achillei et Domitillæ Virg. atque Pancratii Martyrum"])
    }

    /// n. 1: a Sunday anticipated on Saturday has nothing at that evening's Vespers.
    @Test func anticipatedSunday() throws {
        try expect(.laudes, "2026-01-31", editio: .e1954, ["Dominica IV Post Epiphaniam", "S. Ioannis Bosco Confessoris"])
        try expect(.vesperae, "2026-01-31", editio: .e1954, ["Dominica in Septuagesima", "S. Ignatii Episcopi et Martyris"])
    }
}

// MARK: - The rest of the office

/// The app's own page of a votive, each section as text, and the title block's rank.
private func page(
    _ officium: Officium, _ hour: CanonicalHour, _ date: String, rite: Rite = .romanus, editio: Editio = .e1962
) throws -> (sections: [(kind: Section.Kind, text: String)], rank: String)? {
    guard let books = rite == .dominicanus ? Books.dominican : editio == .e1954 ? Books.roman1954 : Books.roman1962 else { return nil }
    let parts = date.split(separator: "-").compactMap { Int($0) }
    let context = ConditionalContextBuilder.build(
        day: parts[2], month: parts[1], year: parts[0], ad: hour.doName, rubrica: rite.doVersion(editio: editio), corpus: books.corpus,
        sanctoralCalendar: books.calendar
    )
    let assembled = try #require(HourAssembler(corpus: books.corpus, context: context, calendar: books.calendar, englishCorpus: books.english)
        .assemble(hour, day: parts[2], month: parts[1], year: parts[0], priest: false, officium: officium))
    let day = LiturgicalCalendarEngine(corpus: books.corpus, context: context, sanctoralCalendar: books.calendar)
        .day(for: hour, day: parts[2], month: parts[1], year: parts[0], officium: officium)
    return (assembled.sections.map { ($0.kind, $0.units.map { String(describing: $0) }.joined(separator: "\n")) }, day?.titleBlock.classisLine ?? "")
}

@Suite struct VotiveCommemorationsAndRules {
    /// 1954: a patron's feast is a double of the I class (DO: a greater double); a double has
    /// no suffrage (DO says it in July).
    @Test func rankAndSuffrage() throws {
        #expect(try page(.martyrPontifex, .laudes, "2026-07-08").map { $0.rank == "I. classis" } ?? true)
        let laudes = try page(.martyrPontifex, .laudes, "2026-07-08", editio: .e1954)
        #expect(laudes.map { $0.rank.hasPrefix("Duplex I") } ?? true, "\(laudes?.rank ?? "")")
        #expect(laudes.map { !$0.sections.contains { $0.kind == .suffragium } } ?? true)
    }

    /// 1954: the ninth lesson is a commemorated Sunday's homily, else a commemorated saint's
    /// life; on a day with neither, the Commune's own.
    @Test func ninthLessonOf1954() throws {
        func thirdNocturn(_ date: String) throws -> String? {
            try page(.martyrPontifex, .matutinum, date, editio: .e1954)?.sections.first { $0.kind == .nocturnusIII }?.text
        }
        guard let saint = try thirdNocturn("2026-07-08"), let sunday = try thirdNocturn("2026-07-12"), let simple = try thirdNocturn("2026-02-03")
        else { return }
        #expect(saint.contains("Commemoratio: S. Elisabeth"))
        #expect(sunday.contains("Commemoratio Dominica"))
        #expect(!simple.contains("Commemoratio"))
    }

    /// The saint's name stays *N.*, and the Commune's lessons aren't replaced by a book of
    /// Scripture transferred to the day (Micheas, 23 November 2026).
    @Test func lessonsAreTheCommunesOwn() throws {
        for (rite, editio) in [(Rite.romanus, Editio.e1962), (.romanus, .e1954), (.dominicanus, .e1962)] {
            guard let matins = try page(.martyrPontifex, .matutinum, "2026-11-23", rite: rite, editio: editio) else { return }
            #expect(matins.sections.filter { [.nocturnusI, .nocturnusII, .nocturnusIII].contains($0.kind) }.count == 3)
            let first = matins.sections.first { $0.kind == .nocturnusI }?.text ?? ""
            #expect(first.contains("Act") && !first.contains("Mich") && !first.contains("Nah"))
            #expect(!matins.sections.contains { $0.kind == .nocturnusII && $0.text.contains("Clement") }, "\(rite) \(editio)")
            // The Order's Commune has other lessons.
            guard rite == .romanus else { continue }
            #expect(matins.sections.first { $0.kind == .nocturnusII }?.text.contains("Mártyris N. dies") == true, "\(editio)")
        }
    }

    /// The Athanasian Creed belongs to the Sunday's own office.
    @Test func noAthanasianCreed() throws {
        for editio in [Editio.e1962, .e1954] {
            for date in ["2026-05-31", "2026-06-07"] {
                guard let prime = try page(.martyrPontifex, .prima, date, editio: editio) else { return }
                #expect(!prime.sections.contains { $0.text.contains("Quicúmque vult") }, "\(date) \(editio)")
            }
        }
    }

    /// Every votive's title block on every hour: its Commune's heading, as a I class feast.
    @Test func titleBlocks() throws {
        guard let bundle = RealCorpus.bundle else { return }
        let corpus = bundle.makeLatinCorpus(psalter: .vulgate)
        for (rite, editio, rank) in [(Rite.romanus, Editio.e1962, "I. classis"), (.romanus, .e1954, "Duplex I. classis"), (.dominicanus, .e1962, "I. classis")] {
            let calendar = bundle.makeSanctoralCalendar(rite: rite, editio: editio)
            for hour in CanonicalHour.allCases {
                let context = ConditionalContextBuilder.build(
                    day: 16, month: 9, year: 2026, ad: hour.doName, rubrica: rite.doVersion(editio: editio), corpus: corpus, sanctoralCalendar: calendar
                )
                let engine = LiturgicalCalendarEngine(corpus: corpus, context: context, sanctoralCalendar: calendar)
                for officium in Officium.votives {
                    let block = try #require(engine.day(for: hour, day: 16, month: 9, year: 2026, officium: officium)).titleBlock
                    #expect(block.nameLine == officium.votiveTitle)
                    #expect(block.classisLine == rank, "\(rite) \(editio) \(hour) \(officium)")
                }
            }
        }
        #expect(Officium.votives.allSatisfy(\.isVotive) && !Officium.ordinary.contains(where: \.isVotive))
    }

    /// A common of the saints is said as a feast: *Cuius festum cólimus* in the third nocturn.
    /// The Dedication, a feast of the Lord, has the general blessing.
    @Test func thirdNocturnBlessing() throws {
        for (officium, blessing) in [
            (Officium.martyrPontifex, "Cuius festum cólimus, ipse intercédat"), (.martyresPontifices, "Quorum festum cólimus, ipsi intercédant"),
            (.virgoMartyr, "Cuius festum cólimus, ipsa intercédat"), (.beataMaria, "Cuius festum cólimus, ipsa Virgo vírginum"),
            (.dedicatio, "Divínum auxílium máneat"),
        ] {
            guard let matins = try page(officium, .matutinum, "2026-07-08") else { return }
            #expect(matins.sections.contains { $0.text.contains(blessing) }, "\(officium)")
        }
    }
}

/// Debugging aid: `BREVIARIUM_LIST_VOTIVE=1954` lists a year's commemorations.
@Test func listVotiveCommemorations() throws {
    guard let which = ProcessInfo.processInfo.environment["BREVIARIUM_LIST_VOTIVE"] else { return }
    let editio: Editio = which == "1954" ? .e1954 : .e1962
    var (day, month, year) = (1, 1, 2026)
    var out = ""
    while year == 2026 {
        let date = String(format: "%04d-%02d-%02d", year, month, day)
        for hour in [CanonicalHour.laudes, .vesperae] {
            let found = try commemorations(.martyrPontifex, hour, date, rite: which == "op" ? .dominicanus : .romanus, editio: editio) ?? []
            if !found.isEmpty { out += "\(date) \(hour.doName.prefix(1)): \(found.joined(separator: " + "))\n" }
        }
        (day, month, year) = Computus.addDays(1, day: day, month: month, year: year)
    }
    print(out)
}
