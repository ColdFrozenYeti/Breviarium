import Testing
@testable import BreviariumKit

@Test func parsesRealRankFieldExamples() {
    // Sancti/01-18r.txt (S. Priscae Virginis).
    let simplex = OfficeRank(rankFieldValue: "S. Priscæ Virginis et Martyris;;Simplex;;1.1;;vide C6-1")
    #expect(simplex?.title == "S. Priscæ Virginis et Martyris")
    #expect(simplex?.degreeLabel == "Simplex")
    #expect(simplex?.numericPrecedence == 1.1)
    #expect(simplex?.communeReference == "vide C6-1")

    // Tempora/Nat01.txt (a feria's rank, commune reference points elsewhere).
    let feria = OfficeRank(rankFieldValue: ";;Feria;;1.2;;vide Sancti/01-01")
    #expect(feria?.title == "")
    #expect(feria?.degreeLabel == "Feria")
    #expect(feria?.numericPrecedence == 1.2)
}

@Test func parsesRankValuesWithATrailingNewline() {
    // A resolved [Rank] field's numeric field can carry a trailing newline -- the real
    // file's own trailing blank line surviving through ConditionalLineProcessor's join
    // (confirmed against the real DO corpus: Tempora/Pent16-3.txt's own [Rank] body is
    // [";;Feria;;1", ""], which joins to ";;Feria;;1\n") -- Double(_:) rejects that
    // outright unless trimmed first.
    let rank = OfficeRank(rankFieldValue: ";;Feria;;1\n")
    #expect(rank?.numericPrecedence == 1)
}

@Test func missingOrMalformedRankReturnsNil() {
    #expect(OfficeRank(rankFieldValue: "") == nil)
    #expect(OfficeRank(rankFieldValue: "just one field") == nil)
    #expect(OfficeRank(rankFieldValue: "Title;;Duplex;;notanumber") == nil)
}

@Test func rankWithNoCommuneReferenceDefaultsToEmpty() {
    let rank = OfficeRank(rankFieldValue: "Title;;Duplex majus;;4")
    #expect(rank?.communeReference == "")
}

@Test func rankDisplayName1960CollapsesGradesCorrectly() {
    #expect(RankDisplayName1960.name(for: 0) == "Feria")
    #expect(RankDisplayName1960.name(for: 1.1) == "IV. classis")     // Simplex
    #expect(RankDisplayName1960.name(for: 2) == "III. classis")      // Semiduplex
    #expect(RankDisplayName1960.name(for: 3) == "III. classis")      // Duplex
    #expect(RankDisplayName1960.name(for: 4.9) == "III. classis")    // the table alone; the rank line reads 4.9 as II (below)
    #expect(RankDisplayName1960.name(for: 5) == "II. classis")       // Duplex II classis
    #expect(RankDisplayName1960.name(for: 6.01) == "I. classis")     // Duplex I classis, fractional nudge
    #expect(RankDisplayName1960.name(for: 7) == "I. classis")        // above
}

/// DO's `rankname` for 1960: the ranks set by the day, not by the office's number.
@Test func rankLine1960FollowsTheDayWhereTheRubricsDo() {
    func line(_ title: String, _ rank: Double, _ winner: String, _ day: Int, _ month: Int, _ year: Int, c10: Bool = false) -> String {
        RankDisplayName1960.name(title: title, rank: rank, winner: winner, communeIsC10: c10, day: day, month: month, year: year)
    }
    // The Ember days (4.9) and the ferias of 17-23 December are of the II class.
    #expect(line("Feria IV Quattuor Temporum Adventus", 4.9, "Tempora/Adv3-3", 16, 12, 2026) == "II. classis")
    #expect(line("Feria V infra Hebdomadam III Adventus", 2.1, "Tempora/Adv3-4", 17, 12, 2026) == "II. classis")
    #expect(line("Feria Quarta Quattuor Temporum Septembris", 4.9, "Tempora/093-3", 23, 9, 2026) == "II. classis")
    // An Advent feria before the 17th is of the III class, and a Sunday keeps its own rank.
    #expect(line("Feria III infra Hebdomadam III Adventus", 2.1, "Tempora/Adv3-2", 15, 12, 2026) == "III. classis")
    #expect(line("Dominica IV Adventus", 5.1, "Tempora/Adv4-0", 20, 12, 2026) == "II. classis")
    // The Easter and Pentecost octaves, and the vigils of the Ascension and Pentecost.
    #expect(line("Die II infra octavam Paschæ", 7, "Tempora/Pasc0-1", 6, 4, 2026) == "Dies Octavæ I. classis")
    #expect(line("In Vigilia Ascensionis", 5, "Tempora/Pasc5-3", 13, 5, 2026) == "II. classis")
    #expect(line("Sabbato in Vigilia Pentecostes", 6.9, "Tempora/Pasc6-6", 23, 5, 2026) == "I. classis")
    // Our Lady on Saturday, and a plain feria.
    #expect(line("Sanctæ Mariæ Sabbato", 1.3, "Commune/C10", 10, 1, 2026, c10: true) == "IV. classis")
    #expect(line("Feria Secunda infra Hebdomadam II post Epiphaniam", 1, "Tempora/Epi2-1", 19, 1, 2026) == "IV. classis")
}
