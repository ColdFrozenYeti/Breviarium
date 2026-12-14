import Foundation
import Testing
@testable import BreviariumKit

// 2.0 Beta 1 (decided by the user on 14 December 2026): under 1954 the rubric *Extra
// Chorum…* before *Iube* is left out, and *Iube, domne* is said with a priest or deacon
// present, *Iube, Dómine* without (`HourAssembler.iubeAsSaid`, `docs/rubrics-da1954.md` §8).
@Test(arguments: [CanonicalHour.completorium, .prima, .matutinum])
func edition1954IubeFollowsThePriestSwitch(hour: CanonicalHour) throws {
    guard let bundle = RealCorpus.bundle else { return }
    let corpus = bundle.makeLatinCorpus(psalter: .vulgate)
    let calendar = bundle.makeSanctoralCalendar(rite: .romanus, editio: .e1954)
    let context = ConditionalContextBuilder.build(
        day: 16, month: 12, year: 2026, ad: hour.doName, rubrica: Rite.romanus.doVersion(editio: .e1954), corpus: corpus, sanctoralCalendar: calendar
    )
    let assembler = HourAssembler(corpus: corpus, context: context, calendar: calendar, englishCorpus: bundle.makeEnglishCorpus())
    for priest in [false, true] {
        let text = "\(try #require(assembler.assemble(hour, day: 16, month: 12, year: 2026, priest: priest)))"
        #expect(!text.contains("Extra Chorum"))
        #expect(text.contains(priest ? "Iube, domne, benedícere" : "Iube, Dómine, benedícere"))
        #expect(!text.contains(priest ? "Iube, Dómine, benedícere" : "Iube, domne, benedícere"))
    }
}
