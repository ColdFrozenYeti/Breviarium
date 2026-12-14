import Testing
@testable import BreviariumKit

@Test func easterKnownDates() {
    // Well-documented anchor dates for verifying a computus implementation.
    #expect(Computus.easter(year: 1900) == (15, 4))    // 15 April 1900
    #expect(Computus.easter(year: 2000) == (23, 4))    // 23 April 2000
    #expect(Computus.easter(year: 2024) == (31, 3))    // 31 March 2024
    #expect(Computus.easter(year: 2025) == (20, 4))    // 20 April 2025
    // The latest possible Gregorian Easter (25 April), a famous computus edge case,
    // also named in CLAUDE.md's testing section as "the latest Easter (2038)".
    #expect(Computus.easter(year: 2038) == (25, 4))
}

@Test func easterIsAlwaysWithinItsCanonicalRange() {
    // Easter always falls between 22 March and 25 April inclusive.
    for year in 2000...2100 {
        let (day, month) = Computus.easter(year: year)
        let dayOfYear = Computus.dayOfYear(day: day, month: month, year: year)
        let earliestPossible = Computus.dayOfYear(day: 22, month: 3, year: year)
        let latestPossible = Computus.dayOfYear(day: 25, month: 4, year: year)
        #expect(dayOfYear >= earliestPossible)
        #expect(dayOfYear <= latestPossible)
    }
}

@Test func easterIsAlwaysASunday() {
    for year in 2000...2100 {
        let (day, month) = Computus.easter(year: year)
        #expect(Computus.dayOfWeek(day: day, month: month, year: year) == 0)
    }
}

@Test func leapYearRule() {
    #expect(Computus.isLeapYear(2000))     // divisible by 400
    #expect(!Computus.isLeapYear(1900))    // divisible by 100, not 400
    #expect(Computus.isLeapYear(2024))
    #expect(!Computus.isLeapYear(2023))
    #expect(Computus.isLeapYear(2028))
}

@Test func dayOfWeekKnownDates() {
    // 16 September 2026, CLAUDE.md's own worked example date, was a Wednesday.
    #expect(Computus.dayOfWeek(day: 16, month: 9, year: 2026) == 3)    // 0=Sun...3=Wed
    // 1 January 2000 was a Saturday.
    #expect(Computus.dayOfWeek(day: 1, month: 1, year: 2000) == 6)
}

@Test func dayOfYearRoundTrips() {
    for (day, month, year) in [(1, 1, 2025), (31, 12, 2025), (29, 2, 2024), (1, 3, 2025)] {
        let ordinal = Computus.dayOfYear(day: day, month: month, year: year)
        let roundTripped = Computus.date(dayOfYear: ordinal, year: year)
        #expect(roundTripped == (day, month))
    }
}

@Test func dayOfYearAccountsForLeapDay() {
    // Without accounting for the leap day, 1 March would be day 60 in every year;
    // in a leap year it must be day 61.
    #expect(Computus.dayOfYear(day: 1, month: 3, year: 2024) == 61)    // leap year
    #expect(Computus.dayOfYear(day: 1, month: 3, year: 2025) == 60)    // non-leap year
}

@Test func firstSundayOfAdventIsAlwaysBetweenNov27AndDec3() {
    for year in 2000...2100 {
        let advent1 = Computus.firstSundayOfAdvent(year: year)
        let (day, month) = Computus.date(dayOfYear: advent1, year: year)
        #expect(month == 11 || month == 12)
        if month == 11 { #expect(day >= 27) }
        if month == 12 { #expect(day <= 3) }
        #expect(Computus.dayOfWeek(day: day, month: month, year: year) == 0)
    }
}

@Test func sanctoralKeyLeapDayTrick() {
    // Ordinary dates: plain "MM-DD".
    #expect(Computus.sanctoralKey(day: 18, month: 1, year: 2025) == "01-18")
    // 2024 is a leap year: 24 Feb is renumbered internally as the 29th, and every day
    // from 25 Feb onward is deferred by one within February.
    #expect(Computus.sanctoralKey(day: 24, month: 2, year: 2024) == "02-29")
    #expect(Computus.sanctoralKey(day: 25, month: 2, year: 2024) == "02-24")
    #expect(Computus.sanctoralKey(day: 29, month: 2, year: 2024) == "02-28")
    // 2025 isn't a leap year: no adjustment.
    #expect(Computus.sanctoralKey(day: 24, month: 2, year: 2025) == "02-24")
    #expect(Computus.sanctoralKey(day: 25, month: 2, year: 2025) == "02-25")
}

@Test func monthdayMatchesTheRealScriptureCycleForSeptember2026() {
    // 19-20 September 2026 (Saturday/Sunday): `Tempora/093-0.txt`'s own key --
    // confirmed against the real oracle fixture (`MajorSpecialFallbackOracleTests`'s
    // `magnificatAntiphonUsesTheMonthdayMergeForAnOrdinarySundayInSeptember`). Computed
    // either directly for the Sunday itself, or with `tomorrow: true` from the
    // preceding Saturday -- both must land on the same key.
    #expect(Computus.monthday(day: 20, month: 9, year: 2026, tomorrow: false) == "093-0")
    #expect(Computus.monthday(day: 19, month: 9, year: 2026, tomorrow: true) == "093-0")
    // Without the tomorrow-shift, the 19th (a real Saturday) is still week II's own
    // Saturday ("092-6") -- the week number only increments at the Sunday that starts
    // week III (the 20th) -- confirming `tomorrow` genuinely changes which week/weekday
    // this resolves to, not just the weekday digit.
    #expect(Computus.monthday(day: 19, month: 9, year: 2026, tomorrow: false) == "092-6")
}

@Test func monthdayIsNilBeforeJuly() {
    #expect(Computus.monthday(day: 30, month: 6, year: 2026, tomorrow: false) == nil)
    #expect(Computus.monthday(day: 17, month: 1, year: 2026, tomorrow: true) == nil)
}

@Test func monthdayIsNilOnceAdventBegins() {
    let year = 2026
    let advent1 = Computus.firstSundayOfAdvent(year: year)
    let (day, month) = Computus.date(dayOfYear: advent1, year: year)
    #expect(Computus.monthday(day: day, month: month, year: year, tomorrow: false) == nil)
}

@Test func addDaysHandlesYearBoundaries() {
    #expect(Computus.addDays(1, day: 31, month: 12, year: 2025) == (1, 1, 2026))
    #expect(Computus.addDays(-1, day: 1, month: 1, year: 2026) == (31, 12, 2025))
    #expect(Computus.addDays(1, day: 28, month: 2, year: 2024) == (29, 2, 2024))    // leap day
    #expect(Computus.addDays(1, day: 28, month: 2, year: 2025) == (1, 3, 2025))     // no leap day
    #expect(Computus.addDays(0, day: 15, month: 6, year: 2025) == (15, 6, 2025))
}

/// `monthday` without DO's `$modernstyle` (*Divino Afflatu* 1954, `Date.pm:178-233`): the
/// Sunday before the 1st opens the month when the 1st is a Monday to Wednesday, and
/// October keeps its III. week. Values from DO's own `monthday` at the pinned commit; the
/// port matched it on every July-December date 2025-2044, today and tomorrow.
@Test func monthdayWithoutModernStyle() {
    func old(_ d: Int, _ m: Int, _ y: Int, tomorrow: Bool = false) -> String? {
        Computus.monthday(day: d, month: m, year: y, tomorrow: tomorrow, modernStyle: false)
    }
    #expect(old(31, 8, 2025) == "091-0")
    #expect(Computus.monthday(day: 31, month: 8, year: 2025, tomorrow: false) == "085-0")
    #expect(old(1, 9, 2025) == "091-1")
    #expect(old(22, 10, 2026) == "103-4")
    #expect(old(22, 10, 2026, tomorrow: true) == "103-5")
    #expect(Computus.monthday(day: 22, month: 10, year: 2026, tomorrow: false) == "104-4")
    #expect(old(29, 10, 2026) == "104-4")
    #expect(old(6, 10, 2030) == "102-0")
    #expect(old(16, 11, 2025) == "114-0")
    #expect(old(23, 11, 2025) == "115-0")
}
