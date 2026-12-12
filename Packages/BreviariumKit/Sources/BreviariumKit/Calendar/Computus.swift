import Foundation

/// Date arithmetic ported from Divinum Officium's `Date.pm`: Easter (the "computus"),
/// leap years, day-of-week, and day-of-year conversions. Everything else in `Calendar/`
/// (temporal cycle naming, sanctoral lookup, precedence) is built on these.
///
/// A plain `(day, month, year)` triple is used throughout rather than `Foundation.Date`,
/// matching `Date.pm` itself and sidestepping any question of which calendar/timezone
/// configuration `Foundation`'s `Calendar` would use — this project only ever needs
/// proleptic-Gregorian civil dates from 1582 onward, exactly what `Date.pm` implements.
public enum Computus {

    /// Easter Sunday for `year`, as `(day, month)`. Ports `geteaster()`
    /// (`Date.pm:94-105`) — DO's own comment attributes this to CPAN's `Date::Easter`;
    /// it's the standard "anonymous Gregorian algorithm".
    public static func easter(year: Int) -> (day: Int, month: Int) {
        let g = year % 19
        let c = year / 100
        let h = (c - c / 4 - (8 * c + 13) / 25 + 19 * g + 15) % 30
        let i = h - (h / 28) * (1 - (h / 28) * (29 / (h + 1)) * ((21 - g) / 11))
        let j = (year + year / 4 + i + 2 - c + c / 4) % 7
        let l = i - j
        let month = 3 + (l + 40) / 44
        let day = l + 28 - 31 * (month / 4)
        return (day, month)
    }

    /// Gregorian leap year rule (`Date.pm:112-121`; valid from 1582 onward, which covers
    /// every date this project ever computes).
    public static func isLeapYear(_ year: Int) -> Bool {
        guard year != 0 else { return false }
        return year.isMultiple(of: 4) && (!year.isMultiple(of: 100) || year.isMultiple(of: 400))
    }

    /// Cumulative days before each month in a non-leap year (`Date.pm:161`'s `@MONTHSUP`).
    private static let cumulativeDaysBeforeMonth = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334]

    /// 1-indexed day-of-year, e.g. 1 for Jan 1 (`Date.pm:164-168`, `date_to_ydays`).
    public static func dayOfYear(day: Int, month: Int, year: Int) -> Int {
        cumulativeDaysBeforeMonth[month - 1] + day + (month > 2 && isLeapYear(year) ? 1 : 0)
    }

    /// The inverse of `dayOfYear` (`Date.pm:139-149`, `ydays_to_date`).
    public static func date(dayOfYear: Int, year: Int) -> (day: Int, month: Int) {
        var monthLengths = [0, 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        if isLeapYear(year) { monthLengths[2] += 1 }

        var month = 1
        var day = dayOfYear
        while month < 13 && day > monthLengths[month] {
            day -= monthLengths[month]
            month += 1
        }
        return (day, month)
    }

    /// 0 = Sunday ... 6 = Saturday (`Date.pm:124-129`).
    public static func dayOfWeek(day: Int, month: Int, year: Int) -> Int {
        let centuryTerm = (year - 1) / 4 - (year - 1) / 100 + (year - 1) / 400
        return ((year * 365 + centuryTerm - 1 + dayOfYear(day: day, month: month, year: year)) % 7 + 7) % 7
    }

    /// Day-of-year of the first Sunday of Advent (the 4th Sunday before Christmas —
    /// or, if Christmas itself is a Sunday, the Sunday one full week earlier, since
    /// Advent 1 can never coincide with Christmas day). Ports `getadvent()`
    /// (`Date.pm:85-91`).
    public static func firstSundayOfAdvent(year: Int) -> Int {
        let christmas = dayOfYear(day: 25, month: 12, year: year)
        let christmasWeekday = dayOfWeek(day: 25, month: 12, year: year)
        let daysSinceSunday = christmasWeekday == 0 ? 7 : christmasWeekday
        return christmas - daysSinceSunday - 21
    }

    /// The "monthday" key (`"mmw-d"`, e.g. `"093-1"` for Monday after the third Sunday
    /// of September) `officestring()` uses to find that week's Scripture-cycle file
    /// (`Tempora/093-0.txt` etc.) and merge it into an ordinary "time after
    /// Pentecost"/"after Epiphany" Sunday or feria's own office — ports `monthday()`
    /// (`Date.pm:178-233`), hardcoded to the 1960-rubrics (`$modernstyle`) branches
    /// throughout since this project only ever renders "Rubrics 1960 - 1960". `nil`
    /// before July or once Advent begins (`Date.pm`'s own scope for this cycle).
    ///
    /// `tomorrow`: computes as if for the *next* day (`Date.pm`'s own `$tomorrow` flag,
    /// passed when finding the antiphon/lesson for a first-Vespers-of-tomorrow page —
    /// `today`'s own `day`/`month`/`year` are still passed as-is; the shift happens
    /// internally, exactly as `officestring($lang, $winner, $flag)`'s caller never
    /// changes `$day` itself for this).
    ///
    /// `modernStyle`: DO's `$modernstyle` (`($version =~ /196/)+0`, `SetupString.pl:748`),
    /// true under the 1960 rubrics and false under *Divino Afflatu* 1954.
    public static func monthday(day: Int, month: Int, year: Int, tomorrow: Bool, modernStyle: Bool = true) -> String? {
        guard month >= 7 else { return nil }

        var dayOfYearValue = dayOfYear(day: day, month: month, year: year)
        if tomorrow { dayOfYearValue += 1 }

        var litMonth = 0
        var firstSundayDayOfYear: [Int: Int] = [:]
        for m in 8...12 {
            let firstOfMonth = dayOfYear(day: 1, month: m, year: year)
            let weekday = dayOfWeek(day: 1, month: m, year: year)
            // `Date.pm:194`'s `$dofweek >= 4 || ($dofweek and $modernstyle)` reduces to
            // "push to the next Sunday unless the 1st is already one" once modernstyle
            // is true: the Sunday on or after the 1st of the month.
            // Without modernstyle the Sunday before the 1st counts unless the 1st is a
            // Thursday or later.
            var fsdoy = firstOfMonth - weekday
            if weekday >= 4 || (weekday != 0 && modernStyle) { fsdoy += 7 }
            firstSundayDayOfYear[m] = fsdoy

            if dayOfYearValue >= fsdoy {
                litMonth = m
            } else {
                break
            }
        }
        guard litMonth != 0 else { return nil }

        var advent = 0
        if litMonth > 10 {
            advent = firstSundayOfAdvent(year: year)
            guard dayOfYearValue < advent else { return nil }
        }

        var week = (dayOfYearValue - firstSundayDayOfYear[litMonth]!) / 7

        // October, 1960 rubrics: the III. week vanishes when its Sunday would fall on
        // the 18th-21st, i.e. when October's own first Sunday falls on the 4th-7th.
        if litMonth == 10, modernStyle, week >= 2 {
            let octoberFirstSunday = date(dayOfYear: firstSundayDayOfYear[10]!, year: year)
            if octoberFirstSunday.day >= 4 { week += 1 }
        }

        // November, 1960 rubrics: the II. week vanishes every year -- counted backward
        // from Advent instead of forward from the 1st, unconditionally under
        // modernstyle (`Date.pm:224`'s own `|| $modernstyle`).
        if litMonth == 11, week > 0 || modernStyle {
            week = 4 - Int(floor(Double(advent - dayOfYearValue - 1) / 7))
            if modernStyle, week == 1 { week = 0 }
        }

        var weekday = dayOfWeek(day: day, month: month, year: year)
        if tomorrow { weekday = (weekday + 1) % 7 }

        return String(format: "%02d%01d-%01d", litMonth, week + 1, weekday)
    }

    /// Adds `days` (positive or negative) to a calendar date, returning the result.
    /// Not present in `Date.pm` under this name, but built from the same
    /// day-of-year/day-of-week primitives as `prevnext()` (`Date.pm:229-238`) rather
    /// than introducing a separate date-arithmetic path via `Foundation.Calendar`.
    /// The `"MM-DD"` key used to look up a date in the sanctoral calendar
    /// (`Kalendaria`/`Sancti`). Ports `get_sday()` (`Date.pm:193-208`): the leap day is
    /// always kept on 24 February and numbered internally as the 29th, so offices
    /// ordinarily on 24 Feb shift to 25 Feb, 25 Feb's to 26 Feb, and so on through the
    /// end of the month — the traditional Roman calendar's *bissextile* reckoning,
    /// rather than treating 29 Feb as an inserted extra day.
    public static func sanctoralKey(day: Int, month: Int, year: Int) -> String {
        var adjustedDay = day
        if isLeapYear(year) && month == 2 {
            if day == 24 {
                adjustedDay = 29
            } else if day > 24 {
                adjustedDay -= 1
            }
        }
        return String(format: "%02d-%02d", month, adjustedDay)
    }

    public static func addDays(_ days: Int, day: Int, month: Int, year: Int) -> (day: Int, month: Int, year: Int) {
        guard days != 0 else { return (day, month, year) }

        let yearLength = isLeapYear(year) ? 366 : 365
        let target = dayOfYear(day: day, month: month, year: year) + days

        if target > yearLength {
            // dayOfYear(1, 1, year+1) == 1, so the delta must be (target - yearLength - 1)
            // for the recursive call to land back on `target - yearLength` -- day 1 of
            // the next year already accounts for one of the days past this year's end.
            return addDays(target - yearLength - 1, day: 1, month: 1, year: year + 1)
        }
        if target < 1 {
            // Recurse from Dec 31 of the previous year with the (still negative or
            // zero) remaining delta; dayOfYear(Dec 31, previousYear) + target lands
            // back in [1, previousYearLength] for any realistic offset.
            return addDays(target, day: 31, month: 12, year: year - 1)
        }
        let (d, m) = date(dayOfYear: target, year: year)
        return (d, m, year)
    }
}
