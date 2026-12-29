import Foundation
import Testing
@testable import BreviariumKit

// 2.1, *Hymni antiqui* in words (`docs/hymni-antiqui.md`): what the switch changes, the
// places where the app goes further than DO, and the grey line under a revised hymn's
// English. `HymniAntiquiAuditOracleTests.swift` checks every date against DO.

/// An hour's hymn as its stanzas, and the notes under its English.
private struct ShownHymn {
    var latin: [String] = []
    var english: [String?] = []
    var notes: [String] = []
}

private func assembled(
    _ hour: CanonicalHour, _ day: Int, _ month: Int, _ year: Int, antiqui: Bool = true, rite: Rite = .romanus, editio: Editio = .e1962,
    officium: Officium = .diei
) -> Hour? {
    guard let bundle = RealCorpus.bundle else { return nil }
    let corpus = bundle.makeLatinCorpus(psalter: .vulgate)
    let calendar = bundle.makeSanctoralCalendar(rite: rite, editio: editio)
    var context = ConditionalContextBuilder.build(
        day: day, month: month, year: year, ad: hour.doName, rubrica: rite.doVersion(editio: editio), corpus: corpus, sanctoralCalendar: calendar
    )
    context.hymniAntiqui = antiqui
    return HourAssembler(corpus: corpus, context: context, calendar: calendar, englishCorpus: bundle.makeEnglishCorpus())
        .assemble(hour, day: day, month: month, year: year, priest: false, officium: officium)
}

private func hymn(_ hour: Hour?) -> ShownHymn {
    var shown = ShownHymn()
    for unit in hour?.sections.first(where: { $0.kind == .hymnus })?.units ?? [] {
        switch unit {
        case .prose(let text, let english):
            shown.latin.append(text)
            shown.english.append(english)
        case .englishNote(let note): shown.notes.append(note)
        default: break
        }
    }
    return shown
}

@Test func adventVespersHasConditorAlmeSiderum() {
    guard RealCorpus.bundle != nil else { return }
    let old = hymn(assembled(.vesperae, 1, 12, 2026)), revised = hymn(assembled(.vesperae, 1, 12, 2026, antiqui: false))
    #expect(old.latin.first?.hasPrefix("Cónditor alme síderum") == true)
    #expect(revised.latin.first?.hasPrefix("Creátor alme síderum") == true)
    // The revised hymn's English, and the line that says so.
    #expect(old.english == revised.english)
    #expect(old.english.allSatisfy { $0 != nil })
    #expect(old.notes == [OldHymnEnglish.note])
    #expect(revised.notes.isEmpty)
}

@Test func onlyTheHymnChanges() {
    guard RealCorpus.bundle != nil else { return }
    for hour in [CanonicalHour.matutinum, .laudes, .prima, .vesperae, .completorium] {
        let old = assembled(hour, 1, 12, 2026), revised = assembled(hour, 1, 12, 2026, antiqui: false)
        #expect(old?.sections.filter { $0.kind != .hymnus } == revised?.sections.filter { $0.kind != .hymnus })
        #expect(old != nil)
    }
}

@Test func epiphanyWeekHasHostisHerodes() {
    guard RealCorpus.bundle != nil else { return }
    // DO keeps the revised *Crudélis Heródes* at Matins in both editions, and at Vespers on
    // 12 January in 1962.
    for editio in [Editio.e1962, .e1954] {
        #expect(hymn(assembled(.matutinum, 8, 1, 2026, editio: editio)).latin.first?.hasPrefix("Hostis Heródes ímpie") == true)
        #expect(hymn(assembled(.vesperae, 12, 1, 2026, editio: editio)).latin.first?.hasPrefix("Hostis Heródes ímpie") == true)
        // Lauds' *O sola magnárum* ends with the older doxology.
        #expect(hymn(assembled(.laudes, 8, 1, 2026, editio: editio)).latin.last?.hasPrefix("Glória tibi, Dómine,\nQui apparuísti hódie") == true)
    }
    // The vigil of the Epiphany in 1954.
    #expect(hymn(assembled(.laudes, 5, 1, 2026, editio: .e1954)).latin.last?.hasPrefix("Glória tibi") == true)
}

@Test func littleOfficeHasMementoSalutisAuctor() {
    guard RealCorpus.bundle != nil else { return }
    for hour in [CanonicalHour.prima, .tertia, .sexta, .nona, .completorium] {
        #expect(hymn(assembled(hour, 10, 6, 2026, officium: .parvumBMV)).latin.first?.hasPrefix("Meménto salútis Auctor") == true, "\(hour)")
        #expect(hymn(assembled(hour, 10, 6, 2026, antiqui: false, officium: .parvumBMV)).latin.first?.hasPrefix("Meménto, rerum Cónditor") == true, "\(hour)")
    }
}

@Test func confessorsKeepTheirEnglish() {
    guard RealCorpus.bundle != nil else { return }
    // *Hac die lætus méruit suprémos*: DO shows the other form's English beside it.
    let old = hymn(assembled(.vesperae, 14, 1, 2026)), revised = hymn(assembled(.vesperae, 14, 1, 2026, antiqui: false))
    #expect(old.latin.first?.contains("suprémos") == true)
    #expect(old.english == revised.english)
}

@Test func magdaleneKeepsPaterSuperniLuminis() {
    guard RealCorpus.bundle != nil else { return }
    // The 1912 Antiphonale's older hymns keep it; DO's option gives *Lauda mater Ecclésia*.
    let old = hymn(assembled(.vesperae, 22, 7, 2026)), revised = hymn(assembled(.vesperae, 22, 7, 2026, antiqui: false))
    #expect(old.latin.first?.hasPrefix("Pater supérni lúminis") == true)
    #expect(old.latin.last?.contains("Et nunc et in perpétuum") == true)
    #expect(old.english == revised.english)
}

@Test func hymnsReadAsPrintedIn1912() {
    guard RealCorpus.bundle != nil else { return }
    func text(_ hour: CanonicalHour, _ day: Int, _ month: Int, _ year: Int = 2026, editio: Editio = .e1962) -> String {
        hymn(assembled(hour, day, month, year, editio: editio)).latin.joined(separator: "\n")
    }
    #expect(text(.laudes, 8, 2).contains("Et ora solvámus tibi"))
    #expect(text(.vesperae, 24, 6).contains("Ut queant laxis"))
    #expect(text(.laudes, 24, 6).contains("eremíque cultor"))
    #expect(text(.laudes, 22, 2).contains("Mentis dehíscant ténebræ"))
    #expect(text(.laudes, 24, 5).contains("Dimítte nunc peccámina"))
    #expect(text(.laudes, 24, 5).contains("Natóque, qui a mórtuis"))
    // The older doxologies: the Transfiguration, the Seven Sorrows, Our Lady's Motherhood.
    #expect(text(.vesperae, 6, 8).contains("Glória tibi, Dómine,\nQui apparuísti hódie"))
    #expect(text(.laudes, 15, 9).contains("Glória tibi, Dómine,\nQui passus es pro sérvulis,\nCum Patre, et Sancto Spíritu"))
    #expect(text(.tertia, 15, 9, editio: .e1954).contains("Glória tibi, Dómine,\nQui passus es pro sérvulis"))
    // Christ the King's is later than the book.
    #expect(text(.laudes, 25, 10).contains("Iesu, tibi sit glória,\nQui sceptra mundi témperas"))
}

@Test func theStigmataAndSaintGabrielHaveTheirOlderHymns() {
    guard RealCorpus.bundle != nil else { return }
    let vespers = hymn(assembled(.vesperae, 16, 9, 2026, editio: .e1954))
    #expect(vespers.latin.first?.contains("Hac die lætus méruit beáta\nVúlnera Christi") == true)
    #expect(hymn(assembled(.laudes, 17, 9, 2026, editio: .e1954)).latin.joined().contains("Christi recépit stígmata"))
    let gabriel = hymn(assembled(.matutinum, 24, 3, 2026, editio: .e1954))
    #expect(gabriel.latin.first?.contains("Rector humáni géneris et auctor") == true)
    #expect(gabriel.latin.count == 6)
    // The stanzas of St Michael and St Raphael aren't in the revised hymn, so have no English.
    #expect(gabriel.english.map { $0 != nil } == [true, false, true, false, true, true])
}

@Test func primoDierumLeavesOnlyItsExtraStanzaWithoutEnglish() {
    guard RealCorpus.bundle != nil else { return }
    let old = hymn(assembled(.matutinum, 8, 2, 2026)), revised = hymn(assembled(.matutinum, 8, 2, 2026, antiqui: false))
    #expect(old.latin.first?.hasPrefix("Primo diérum ómnium") == true)
    #expect(old.latin.count == revised.latin.count + 1)
    #expect(old.english.compactMap { $0 } == revised.english.compactMap { $0 })
    #expect(old.english.firstIndex { $0 == nil }.map { old.latin[$0].hasPrefix("Quo carnis actu") } == true)
    #expect(old.notes == [OldHymnEnglish.note])
}

@Test func theSwitchChangesNothingInTheDominicanOffice() {
    guard RealCorpus.bundle != nil else { return }
    for (day, month) in [(8, 1), (14, 1), (8, 2), (1, 12)] {
        for hour in [CanonicalHour.matutinum, .laudes, .vesperae] {
            #expect(assembled(hour, day, month, 2026, rite: .dominicanus) == assembled(hour, day, month, 2026, antiqui: false, rite: .dominicanus))
        }
    }
}

@Test func theOlderHymnsInVotiveCommunes() throws {
    guard RealCorpus.bundle != nil else { return }
    func votive(_ code: String) throws -> Officium { try #require(Officium.votives.first { $0.communeCode == code }) }
    for editio in [Editio.e1962, .e1954] {
        let dedication = hymn(assembled(.vesperae, 8, 7, 2026, editio: editio, officium: try votive("C8")))
        #expect(dedication.latin.first?.hasPrefix("Urbs beáta Ierúsalem") == true, "\(editio)")
        // Candlemas: the votive keeps its own last stanza, not the feast's, in the older words.
        let martyr = hymn(assembled(.laudes, 2, 2, 2026, editio: editio, officium: try votive("C2")))
        #expect(martyr.latin.joined(separator: "\n").contains("Et nunc, et in perpétuum"), "\(editio)")
        #expect(martyr.notes == [OldHymnEnglish.note], "\(editio)")
    }
}
