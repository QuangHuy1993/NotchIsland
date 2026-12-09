import Foundation

/// Pure-Swift Vietnamese Lunar Calendar engine based on the astronomical algorithm
/// popularized by Hồ Ngọc Đức, locked to UTC+7 (`Asia/Ho_Chi_Minh`).
enum LunarCalendarEngine {
    // MARK: - Constants

    private static let canList = ["Giáp", "Ất", "Bính", "Đinh", "Mậu", "Kỷ", "Canh", "Tân", "Nhâm", "Quý"]
    private static let chiList = ["Tý", "Sửu", "Dần", "Mão", "Thìn", "Tỵ", "Ngọ", "Mùi", "Thân", "Dậu", "Tuất", "Hợi"]
    private static let vietnamTimeZoneOffset: Double = 7.0
    private static let vietnamTimeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? TimeZone(secondsFromGMT: 7 * 3600)!

    // MARK: - Public API

    /// Converts a `Date` into a Vietnamese `LunarDate` evaluated in `Asia/Ho_Chi_Minh` (GMT+7).
    static func lunarDate(for date: Date) -> LunarDate {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = vietnamTimeZone
        let components = calendar.dateComponents([.day, .month, .year], from: date)
        let dd = components.day ?? 1
        let mm = components.month ?? 1
        let yy = components.year ?? 2026
        return convertSolarToLunar(day: dd, month: mm, year: yy, timeZone: vietnamTimeZoneOffset)
    }

    /// Converts a Gregorian `(day, month, year)` to a Vietnamese `LunarDate`.
    static func convertSolarToLunar(
        day dd: Int,
        month mm: Int,
        year yy: Int,
        timeZone: Double = vietnamTimeZoneOffset
    ) -> LunarDate {
        let dayNumber = julianDay(day: dd, month: mm, year: yy)
        let k = Int(floor((Double(dayNumber) - 2415021.076998695) / 29.530588853))
        var monthStart = newMoonDay(k: k + 1, timeZone: timeZone)
        if monthStart > dayNumber {
            monthStart = newMoonDay(k: k, timeZone: timeZone)
        }

        var a11 = lunarMonth11(year: yy, timeZone: timeZone)
        var b11 = a11
        var lunarYear: Int
        if a11 >= monthStart {
            lunarYear = yy
            a11 = lunarMonth11(year: yy - 1, timeZone: timeZone)
        } else {
            lunarYear = yy + 1
            b11 = lunarMonth11(year: yy + 1, timeZone: timeZone)
        }

        let lunarDay = dayNumber - monthStart + 1
        let diff = Int(floor(Double(monthStart - a11) / 29.0))
        var lunarLeap = false
        var lunarMonth = diff + 11

        if b11 - a11 > 365 {
            let leapMonthDiff = leapMonthOffset(a11: a11, timeZone: timeZone)
            if diff >= leapMonthDiff {
                lunarMonth = diff + 10
                if diff == leapMonthDiff {
                    lunarLeap = true
                }
            }
        }

        if lunarMonth > 12 {
            lunarMonth -= 12
        }
        if lunarMonth >= 11 && diff < 4 {
            lunarYear -= 1
        }

        return LunarDate(
            day: lunarDay,
            month: lunarMonth,
            year: lunarYear,
            isLeapMonth: lunarLeap,
            julianDay: dayNumber,
            canChiDay: canChiOfDay(julianDay: dayNumber),
            canChiMonth: canChiOfMonth(lunarMonth: lunarMonth, lunarYear: lunarYear),
            canChiYear: canChiOfYear(lunarYear: lunarYear)
        )
    }

    // MARK: - Astronomical Helpers

    /// Computes Julian Day Number at 00:00 UT for the given Gregorian date.
    static func julianDay(day dd: Int, month mm: Int, year yy: Int) -> Int {
        let a = (14 - mm) / 12
        let y = yy + 4800 - a
        let m = mm + 12 * a - 3
        var jd = dd + (153 * m + 2) / 5 + 365 * y + y / 4 - y / 100 + y / 400 - 32045
        if jd < 2299161 {
            jd = dd + (153 * m + 2) / 5 + 365 * y + y / 4 - 32083
        }
        return jd
    }

    private static func newMoon(k: Int) -> Double {
        let t = Double(k) / 1236.85
        let t2 = t * t
        let t3 = t2 * t
        let dr = Double.pi / 180.0
        var jd1 = 2415020.75933 + 29.53058868 * Double(k) + 0.0001178 * t2 - 0.000000155 * t3
        jd1 += 0.00033 * sin((166.56 + 132.87 * t - 0.009173 * t2) * dr)

        let m = 359.2242 + 29.10535608 * Double(k) - 0.0000333 * t2 - 0.00000347 * t3
        let mpr = 306.0253 + 385.81691806 * Double(k) + 0.0107306 * t2 + 0.00001236 * t3
        let f = 21.2964 + 390.67050646 * Double(k) - 0.0016528 * t2 - 0.00000239 * t3

        var c1 = (0.1734 - 0.000393 * t) * sin(m * dr) + 0.0021 * sin(2 * dr * m)
        c1 -= 0.4068 * sin(mpr * dr) + 0.0161 * sin(dr * 2 * mpr)
        c1 -= 0.0004 * sin(dr * 3 * mpr)
        c1 += 0.0104 * sin(dr * 2 * f) - 0.0051 * sin(dr * (m + mpr))
        c1 -= 0.0074 * sin(dr * (m - mpr)) + 0.0004 * sin(dr * (2 * f + m))
        c1 -= 0.0004 * sin(dr * (2 * f - m)) - 0.0006 * sin(dr * (2 * f + mpr))
        c1 += 0.0010 * sin(dr * (2 * f - mpr)) + 0.0005 * sin(dr * (2 * mpr + m))

        let deltat: Double
        if t < -11 {
            deltat = 0.001 + 0.000839 * t + 0.0002261 * t2 - 0.00000845 * t3 - 0.000000081 * t * t3
        } else {
            deltat = -0.000278 + 0.000265 * t + 0.000262 * t2
        }
        return jd1 + c1 - deltat
    }

    private static func newMoonDay(k: Int, timeZone: Double) -> Int {
        Int(floor(newMoon(k: k) + 0.5 + timeZone / 24.0))
    }

    private static func sunLongitude(jdn: Double) -> Double {
        let t = (jdn - 2451545.0) / 36525.0
        let t2 = t * t
        let dr = Double.pi / 180.0
        let m = 357.52910 + 35999.05030 * t - 0.0001559 * t2 - 0.00000048 * t * t2
        let l0 = 280.46645 + 36000.76983 * t + 0.0003032 * t2
        var dl = (1.914600 - 0.004817 * t - 0.000014 * t2) * sin(dr * m)
        dl += (0.019993 - 0.000101 * t) * sin(dr * 2 * m) + 0.000290 * sin(dr * 3 * m)
        var l = (l0 + dl) * dr
        l -= Double.pi * 2 * floor(l / (Double.pi * 2))
        return l
    }

    private static func sunLongitudeSegment(dayNumber: Int, timeZone: Double) -> Int {
        let lon = sunLongitude(jdn: Double(dayNumber) - 0.5 - timeZone / 24.0)
        return Int(floor(lon / Double.pi * 6.0))
    }

    private static func lunarMonth11(year yy: Int, timeZone: Double) -> Int {
        let off = julianDay(day: 31, month: 12, year: yy) - 2415021
        let k = Int(floor(Double(off) / 29.530588853))
        var nm = newMoonDay(k: k, timeZone: timeZone)
        let sunLong = sunLongitudeSegment(dayNumber: nm, timeZone: timeZone)
        if sunLong >= 9 {
            nm = newMoonDay(k: k - 1, timeZone: timeZone)
        }
        return nm
    }

    private static func leapMonthOffset(a11: Int, timeZone: Double) -> Int {
        let k = Int(floor((Double(a11) - 2415021.076998695) / 29.530588853 + 0.5))
        var last = 0
        var i = 1
        var arc = sunLongitudeSegment(dayNumber: newMoonDay(k: k + i, timeZone: timeZone), timeZone: timeZone)
        repeat {
            last = arc
            i += 1
            arc = sunLongitudeSegment(dayNumber: newMoonDay(k: k + i, timeZone: timeZone), timeZone: timeZone)
        } while arc != last && i < 14
        return i - 1
    }

    // MARK: - Can Chi Helpers

    static func canChiOfYear(lunarYear: Int) -> String {
        let can = canList[(lunarYear + 6) % 10]
        let chi = chiList[(lunarYear + 8) % 12]
        return "\(can) \(chi)"
    }

    static func canChiOfMonth(lunarMonth: Int, lunarYear: Int) -> String {
        let canIndex = (lunarYear * 12 + lunarMonth + 3) % 10
        let chiIndex = (lunarMonth + 1) % 12
        return "\(canList[canIndex]) \(chiList[chiIndex])"
    }

    static func canChiOfDay(julianDay: Int) -> String {
        let can = canList[(julianDay + 9) % 10]
        let chi = chiList[(julianDay + 1) % 12]
        return "\(can) \(chi)"
    }
}
