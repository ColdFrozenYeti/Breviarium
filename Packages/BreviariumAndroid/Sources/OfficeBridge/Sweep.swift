import BreviariumKit

/// The spread of offices compared between Linux and Android: every rite, edition, office,
/// hour, psalter and priest setting, over a common year and a leap year. Correctness is
/// the oracle audits' work, on Linux; this checks only that Android gives the same text.
public enum Sweep {
    /// Every 11th day of 2027 and 2028, which moves through the weekdays and the seasons,
    /// and the days where the calendar is most intricate.
    public static let dates: [(year: Int, month: Int, day: Int)] = {
        var dates = stride(from: 0, to: 365 + 366, by: 11).map { offset in
            let date = Computus.addDays(offset, day: 1, month: 1, year: 2027)
            return (year: date.year, month: date.month, day: date.day)
        }
        // Holy Thursday to Easter 2027, the transferred Annunciation, the leap day, All
        // Souls, Christmas Eve.
        dates += [(2027, 3, 25), (2027, 3, 26), (2027, 3, 27), (2027, 3, 28), (2027, 4, 5), (2028, 2, 29), (2028, 11, 2), (2028, 12, 24)]
        return dates
    }()

    public static let requests: [OfficeRequest] = {
        var requests: [OfficeRequest] = []
        for (index, date) in dates.enumerated() {
            let psalter: Psalter = index.isMultiple(of: 3) ? .pius12 : .vulgate
            let priest = index.isMultiple(of: 2)
            func add(_ hour: CanonicalHour?, _ rite: Rite, _ editio: Editio, _ officium: Officium = .diei) {
                requests.append(OfficeRequest(
                    hour: hour, year: date.year, month: date.month, day: date.day, rite: rite, editio: editio,
                    officium: officium, psalter: psalter, priest: priest
                ))
            }
            for (rite, editio) in [(Rite.romanus, Editio.e1962), (.romanus, .e1954), (.dominicanus, .e1962)] {
                for hour in CanonicalHour.allCases { add(hour, rite, editio) }
                add(nil, rite, editio)
                // The votive offices change little from day to day.
                if index.isMultiple(of: 8) {
                    for officium in [Officium.parvumBMV, .defunctorum] {
                        for hour in officium.hours { add(hour, rite, editio, officium) }
                    }
                }
            }
            add(.completorium, .ambrosianus, .e1962)
        }
        return requests
    }()

    /// One line of the result: the request and its text's fingerprint.
    public static func line(_ request: OfficeRequest, engine: OfficeEngine) -> String {
        guard let office = engine.office(request) else { return "\(request.key) none" }
        return "\(request.key) \(Transcript.fingerprint(Transcript.text(office)))"
    }
}
