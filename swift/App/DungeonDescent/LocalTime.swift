import Foundation

/// 12.4.1: shared times are kept in UTC (so everyone gets the same boss and
/// the same Eclipse), but players read them in their own time zone.
enum LocalTime {
    /// "7 PM" or "19:00": an hour of the day in UTC, as the phone's clock shows it.
    static func utcHour(_ hour: Int, minute: Int = 0) -> String {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        guard let d = utc.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) else { return "\(hour):00 UTC" }
        let f = DateFormatter()
        f.locale = Locale.current
        f.timeZone = .current
        f.setLocalizedDateFormatFromTemplate("j:mm")
        return f.string(from: d)
    }

    /// "Monday at 7 PM" when the UTC week starts (Monday, midnight UTC), in local time.
    static var weekStart: String {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let now = Date()
        let wd = utc.component(.weekday, from: now) // 1 Sunday ... 2 Monday
        let daysToMonday = (9 - wd) % 7 == 0 ? 7 : (9 - wd) % 7
        guard let today = utc.date(bySettingHour: 0, minute: 0, second: 0, of: now),
              let monday = utc.date(byAdding: .day, value: daysToMonday, to: today) else { return "Monday" }
        let f = DateFormatter()
        f.locale = Locale.current
        f.timeZone = .current
        f.setLocalizedDateFormatFromTemplate("EEEE j:mm")
        return f.string(from: monday)
    }
}
