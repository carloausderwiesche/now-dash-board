// Due dates (docs/task-format.md, 4.5): a day without a time, written `YYYY-MM-DD`.
// Everything here is plain arithmetic on year, month and day. It never asks the system
// calendar, so "which day is it" can't be changed by a time zone or a daylight-saving
// switch: the caller says what today's date is.

import Foundation

public enum DueDate {
    // MARK: - Reading and checking

    /// The year, month and day of a text that is exactly `YYYY-MM-DD` and a real calendar date; otherwise nil.
    public static func components(_ text: String?) -> (year: Int, month: Int, day: Int)? {
        guard let text, text.utf8.count == 10 else { return nil }
        let u = Array(text.utf8)
        guard u[4] == 45, u[7] == 45 else { return nil }  // the two dashes
        func number(_ range: Range<Int>) -> Int? {
            var n = 0
            for i in range {
                guard u[i] >= 48, u[i] <= 57 else { return nil }  // 0 to 9, no signs or spaces
                n = n * 10 + Int(u[i] - 48)
            }
            return n
        }
        guard let y = number(0..<4), let m = number(5..<7), let d = number(8..<10) else { return nil }
        guard y >= 1, (1...12).contains(m), d >= 1, d <= daysInMonth(year: y, month: m) else { return nil }
        return (y, m, d)
    }

    /// The text itself if it is a valid due date, nil otherwise. This is what reading a task file uses (4.5).
    public static func valid(_ text: String?) -> String? {
        components(text) == nil ? nil : text
    }

    public static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 2: isLeap(year) ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    static func isLeap(_ y: Int) -> Bool { (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 }

    /// `YYYY-MM-DD` from numbers, or nil if they aren't a real date.
    public static func text(year: Int, month: Int, day: Int) -> String? {
        let candidate = String(format: "%04d-%02d-%02d", year, month, day)
        return components(candidate) == nil ? nil : candidate
    }

    // MARK: - Counting days

    /// A day number: days since 1970-01-01 (Howard Hinnant's "days from civil" arithmetic). Two dates' difference
    /// is then a plain subtraction.
    static func dayNumber(_ c: (year: Int, month: Int, day: Int)) -> Int {
        let y = c.month <= 2 ? c.year - 1 : c.year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = (c.month + 9) % 12  // March = 0
        let doy = (153 * mp + 2) / 5 + c.day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    static func civil(fromDayNumber z0: Int) -> (year: Int, month: Int, day: Int) {
        let z = z0 + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let y = yoe + era * 400
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        return (m <= 2 ? y + 1 : y, m, d)
    }

    /// How many days from `from` to `to` (negative if `to` is earlier). Nil if either isn't a valid date.
    public static func days(from: String, to: String) -> Int? {
        guard let a = components(from), let b = components(to) else { return nil }
        return dayNumber(b) - dayNumber(a)
    }

    /// The date `n` days after `date` (before, if negative). Nil if `date` is invalid or the result leaves year 1 to 9999.
    public static func adding(days n: Int, to date: String) -> String? {
        guard let c = components(date) else { return nil }
        let r = civil(fromDayNumber: dayNumber(c) + n)
        return text(year: r.year, month: r.month, day: r.day)
    }

    /// The day of the week, 1 = Monday … 7 = Sunday. Nil for an invalid date.
    public static func weekday(of date: String) -> Int? {
        guard let c = components(date) else { return nil }
        // 1970-01-01 was a Thursday (4).
        let shifted = (dayNumber(c) + 3) % 7  // Monday = 0
        return (shifted < 0 ? shifted + 7 : shifted) + 1
    }

    /// Today's date on the wall calendar of `timeZone` (the device's, normally).
    public static func today(now: Date = Date(), timeZone: TimeZone = .autoupdatingCurrent) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day], from: now)
        return text(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1) ?? "1970-01-01"
    }

    // MARK: - What the classifier may say

    /// The furthest ahead a date from the classifier is believed (days).
    public static let furthestAheadDays = 730

    /// A date the classifier suggested, checked: a real date, **not before today** and at most two years ahead.
    /// Anything else becomes nil (no date) rather than a wrong one. A date in the past is far more likely the
    /// model resolving "Wednesday" to the wrong Wednesday than something the person meant, and a task that
    /// shows up overdue the moment it is made would be wrong more often than right.
    public static func suggested(_ raw: String?, today: String) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), let date = valid(raw),
            let distance = days(from: today, to: date), distance >= 0, distance <= furthestAheadDays
        else { return nil }
        return date
    }

    // MARK: - Words for a date

    public enum Urgency: Equatable, Sendable {
        /// Before today.
        case overdue
        case today
        case tomorrow
        /// Within the next six days.
        case soon
        case later
    }

    /// What the chip says and how urgent it is.
    public struct Label: Equatable, Sendable {
        public var text: String
        public var urgency: Urgency
        /// A fuller form for tooltips and VoiceOver: weekday, day, month and year, and "overdue" when it is.
        public var full: String
    }

    /// "Today", "Tomorrow", a weekday for the next six days (`Wed`), otherwise weekday, day and month (`Wed 3 Dec`, in
    /// the locale's order and language), with the year when it isn't this year. Yesterday is "Yesterday"; further back,
    /// the date, marked overdue by `urgency`. Nil for an invalid date. `locale` only affects the weekday and month names.
    public static func label(due: String, today: String, locale: Locale = .current) -> Label? {
        guard let distance = days(from: today, to: due), let c = components(due), let t = components(today) else { return nil }
        let full = formatted(due, template: "EEEEdMMMMy", locale: locale)
        let sameYear = c.year == t.year
        let urgency: Urgency
        let text: String
        switch distance {
        case ..<(-1):
            urgency = .overdue
            text = formatted(due, template: sameYear ? "EEEdMMM" : "EEEdMMMy", locale: locale)
        case -1:
            urgency = .overdue
            text = "Yesterday"
        case 0:
            urgency = .today
            text = "Today"
        case 1:
            urgency = .tomorrow
            text = "Tomorrow"
        case 2...6:
            urgency = .soon
            text = formatted(due, template: "EEE", locale: locale)
        default:
            urgency = .later
            text = formatted(due, template: sameYear ? "EEEdMMM" : "EEEdMMMy", locale: locale)
        }
        return Label(text: text, urgency: urgency, full: urgency == .overdue ? "Overdue, \(full)" : full)
    }

    /// A date's name parts in a locale. The date is built at noon UTC and formatted in UTC, so the day shown is the
    /// day written, whatever the device's time zone.
    private static func formatted(_ date: String, template: String, locale: Locale) -> String {
        guard let c = components(date) else { return date }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        guard let d = calendar.date(from: DateComponents(year: c.year, month: c.month, day: c.day, hour: 12)) else { return date }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: d)
    }

    // MARK: - Sorting

    /// Dated tasks first, soonest first; tasks with the same date, and all undated ones, keep the order they came in.
    /// (The caller passes tasks already sorted by `order` and title, so this only moves dated ones to the front.)
    /// Swift note: `sorted(by:)` isn't guaranteed to keep equal elements in their order, so this sorts indexes.
    public static func sortedByDueDate(_ tasks: [BoardTask]) -> [BoardTask] {
        tasks.enumerated().sorted { a, b in
            switch (valid(a.element.due), valid(b.element.due)) {
            case let (x?, y?): x != y ? x < y : a.offset < b.offset  // YYYY-MM-DD sorts as text
            case (_?, nil): true
            case (nil, _?): false
            case (nil, nil): a.offset < b.offset
            }
        }.map(\.element)
    }
}
