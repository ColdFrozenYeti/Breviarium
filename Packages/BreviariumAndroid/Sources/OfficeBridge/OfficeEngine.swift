import BreviariumKit
import Foundation

/// One hour to assemble: everything the text depends on.
public struct OfficeRequest: Sendable {
    /// `nil` is the Martyrology, an "hour" of its own.
    public var hour: CanonicalHour?
    public var year: Int
    public var month: Int
    public var day: Int
    public var rite: Rite
    public var editio: Editio
    public var officium: Officium
    public var psalter: Psalter
    public var priest: Bool
    public var english: Bool

    public init(
        hour: CanonicalHour?, year: Int, month: Int, day: Int, rite: Rite = .romanus, editio: Editio = .e1962,
        officium: Officium = .diei, psalter: Psalter = .vulgate, priest: Bool = false, english: Bool = true
    ) {
        self.hour = hour
        self.year = year
        self.month = month
        self.day = day
        self.rite = rite
        self.editio = editio
        self.officium = officium
        self.psalter = psalter
        self.priest = priest
        self.english = english
    }

    /// Names the request in a comparison's result, e.g.
    /// `2027-01-11 romanus 1954 diei Laudes vulgate priest`.
    public var key: String {
        let date = [pad(year, 4), pad(month, 2), pad(day, 2)].joined(separator: "-")
        return [
            date, rite.rawValue, editio.rawValue, officium.rawValue, hour?.rawValue ?? "Martyrologium",
            psalter.rawValue, priest ? "priest" : "lay",
        ].joined(separator: " ")
    }

    private func pad(_ value: Int, _ width: Int) -> String {
        let digits = String(value)
        return String(repeating: "0", count: max(0, width - digits.count)) + digits
    }
}

/// The engine with its data loaded, choosing calendar, corpus and assembler for a request
/// the way the iPhone app's `OfficeDataStore` does. Milestone 2 of the Android plan moves
/// that choice into `BreviariumKit`, for both apps, and this copy goes.
public final class OfficeEngine {
    private let latin: [Psalter: OfficeCorpus]
    private let english: OfficeCorpus
    private let calendars: [Rite: SanctoralCalendar]
    private let calendar1954: SanctoralCalendar
    private let ambrosian: AmbrosianCompline?

    /// `data` is the file `BreviariumData` writes, the one the iPhone app carries.
    public init(data: Data) throws {
        let bundle = try JSONDecoder().decode(DataBundle.self, from: data)
        latin = Dictionary(uniqueKeysWithValues: Psalter.allCases.map { ($0, bundle.makeLatinCorpus(psalter: $0)) })
        english = bundle.makeEnglishCorpus()
        calendars = Dictionary(uniqueKeysWithValues: Rite.allCases.map { ($0, bundle.makeSanctoralCalendar(rite: $0)) })
        calendar1954 = bundle.makeSanctoralCalendar(rite: .romanus, editio: .e1954)
        ambrosian = bundle.ambrosian.map(AmbrosianCompline.init(data:))
    }

    public func office(_ request: OfficeRequest) -> (title: TitleBlock, hour: Hour)? {
        let (day, month, year) = (request.day, request.month, request.year)
        if request.rite == .ambrosianus {
            guard let ambrosian, request.hour == .completorium else { return nil }
            return (
                ambrosian.titleBlock(day: day, month: month, year: year),
                ambrosian.assemble(day: day, month: month, year: year, priest: request.priest)
            )
        }
        let editio = request.editio.effective(for: request.rite)
        guard let corpus = latin[request.psalter],
            let calendar = editio == .e1954 ? calendar1954 : calendars[request.rite]
        else { return nil }
        let context = ConditionalContextBuilder.build(
            day: day, month: month, year: year, ad: (request.hour ?? .prima).doName,
            rubrica: request.rite.doVersion(editio: editio), corpus: corpus, sanctoralCalendar: calendar
        )
        let days = LiturgicalCalendarEngine(corpus: corpus, context: context, sanctoralCalendar: calendar)

        guard let canonicalHour = request.hour else { return martyrology(request, editio: editio, days: days, context: context) }
        let assembler = HourAssembler(
            corpus: corpus, context: context, calendar: calendar, englishCorpus: request.english ? english : nil
        )
        guard let hour = assembler.assemble(canonicalHour, day: day, month: month, year: year, priest: request.priest, officium: request.officium),
            let liturgicalDay = days.day(for: canonicalHour, day: day, month: month, year: year, officium: request.officium)
        else { return nil }
        return (liturgicalDay.titleBlock, hour)
    }

    /// The 1960 Roman Martyrology, under *Dominicanus* too; the 1954 one under *Editio 1954*.
    private func martyrology(
        _ request: OfficeRequest, editio: Editio, days: LiturgicalCalendarEngine, context: ConditionalContext
    ) -> (title: TitleBlock, hour: Hour)? {
        let (day, month, year) = (request.day, request.month, request.year)
        guard let corpus = latin[.vulgate], let roman = calendars[.romanus] else { return nil }
        let assembler: MartyrologyAssembler
        if editio == .e1954 {
            assembler = MartyrologyAssembler(corpus: corpus, context: context, calendar: calendar1954)
        } else {
            let romanContext = ConditionalContextBuilder.build(
                day: day, month: month, year: year, ad: CanonicalHour.prima.doName, rubrica: Rite.romanus.doVersion,
                corpus: corpus, sanctoralCalendar: roman
            )
            assembler = MartyrologyAssembler(corpus: corpus, context: romanContext, calendar: roman)
        }
        guard let hour = assembler.assemble(day: day, month: month, year: year),
            let liturgicalDay = days.day(for: .prima, day: day, month: month, year: year)
        else { return nil }
        return (liturgicalDay.titleBlock, hour)
    }
}
