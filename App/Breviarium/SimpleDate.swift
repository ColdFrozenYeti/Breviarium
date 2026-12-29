import Foundation

/// A plain day/month/year, for the app's own date-navigation state -- deliberately not
/// `Date`/`Calendar` round-tripped on every step, so "the next day" is exact integer
/// arithmetic (`Computus.addDays`) with no timezone to get wrong.
struct SimpleDate: Equatable {
    var day: Int
    var month: Int
    var year: Int

    /// UTC, matching `OfficeDataStore`'s own convention, for converting a day already
    /// chosen to a `Date` and back. Never for finding out what day it is: see `today()`.
    private static var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// The day by the phone's own clock, as in the widgets and the reminders. It was
    /// read in UTC until 2.1, so east of Greenwich the app opened on yesterday's office
    /// after midnight, and west of it on tomorrow's in the evening. Always the Gregorian
    /// calendar, whichever one the phone shows its dates in.
    static func today(at now: Date = Date(), in timeZone: TimeZone = .current) -> SimpleDate {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.day, .month, .year], from: now)
        return SimpleDate(day: components.day ?? 1, month: components.month ?? 1, year: components.year ?? 2000)
    }

    var asDate: Date {
        Self.utcCalendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Date()
    }

    init(day: Int, month: Int, year: Int) {
        self.day = day
        self.month = month
        self.year = year
    }

    init(_ date: Date) {
        let components = Self.utcCalendar.dateComponents([.day, .month, .year], from: date)
        day = components.day ?? 1
        month = components.month ?? 1
        year = components.year ?? 2000
    }

    /// Convenience for `Computus.addDays`'s own return shape.
    init(_ tuple: (day: Int, month: Int, year: Int)) {
        day = tuple.day
        month = tuple.month
        year = tuple.year
    }
}
