// Due dates: reading, day arithmetic, the words on the chip, what a classifier may suggest, sorting, and saving
// a date through the task folder. All with a fixed "today" and a fixed locale: no clock, no region settings.

import Foundation
import Testing

@testable import NowboardKit

private let en = Locale(identifier: "en_US_POSIX")
private let de = Locale(identifier: "de_DE")

// MARK: - Which texts are dates

@Test(arguments: ["2026-12-03", "2028-02-29", "0001-01-01", "9999-12-31", "2000-02-29", "2026-02-28"])
func realDatesAreDates(_ text: String) {
    #expect(DueDate.valid(text) == text)
}

@Test(arguments: [
    "2026-02-29", "2100-02-29", "2026-13-01", "2026-00-10", "2026-04-31", "2026-12-00", "2026-12-32", "2026-12-3", "2026-1-05",
    "2026/12/03", "03.12.2026", "2026-12-03T10:00", " 2026-12-03", "2026-12-03 ", "soon", "", "0000-01-01", "２０２６-12-03", "+026-12-03", "2026-12-0a",
])
func everythingElseIsNotADate(_ text: String) {
    #expect(DueDate.valid(text) == nil, "\(text.debugDescription)")
}

@Test func aMissingTextIsNotADate() { #expect(DueDate.valid(nil) == nil) }

// MARK: - Counting days

@Test func daysBetweenDatesAcrossMonthsYearsAndLeapDays() {
    #expect(DueDate.days(from: "2026-11-29", to: "2026-11-29") == 0)
    #expect(DueDate.days(from: "2026-11-29", to: "2026-12-03") == 4)
    #expect(DueDate.days(from: "2026-12-03", to: "2026-11-29") == -4)
    #expect(DueDate.days(from: "2026-12-31", to: "2027-01-01") == 1)
    #expect(DueDate.days(from: "2028-02-28", to: "2028-03-01") == 2)  // leap year: the 29th exists
    #expect(DueDate.days(from: "2026-02-28", to: "2026-03-01") == 1)
    #expect(DueDate.days(from: "2026-01-01", to: "2027-01-01") == 365)
    #expect(DueDate.days(from: "2028-01-01", to: "2029-01-01") == 366)
    #expect(DueDate.days(from: "nope", to: "2026-01-01") == nil)
}

@Test func addingDaysGoesBothWaysAndRefusesBadInput() {
    #expect(DueDate.adding(days: 1, to: "2026-12-31") == "2027-01-01")
    #expect(DueDate.adding(days: -1, to: "2026-03-01") == "2026-02-28")
    #expect(DueDate.adding(days: 1, to: "2028-02-28") == "2028-02-29")
    #expect(DueDate.adding(days: 365, to: "2026-11-29") == "2027-11-29")
    #expect(DueDate.adding(days: 0, to: "2026-11-29") == "2026-11-29")
    #expect(DueDate.adding(days: 1, to: "2026-02-30") == nil)
}

@Test func theWeekdayIsRight() {
    // 2026-11-29 is a Sunday; 1970-01-01 a Thursday; 2000-01-01 a Saturday.
    #expect(DueDate.weekday(of: "2026-11-29") == 7)
    #expect(DueDate.weekday(of: "2026-11-30") == 1)
    #expect(DueDate.weekday(of: "2026-12-02") == 3)
    #expect(DueDate.weekday(of: "1970-01-01") == 4)
    #expect(DueDate.weekday(of: "2000-01-01") == 6)
    #expect(DueDate.weekday(of: "1969-12-31") == 3)  // before 1970: still right
    #expect(DueDate.weekday(of: "garbage") == nil)
}

@Test func everyDayOfFourYearsRoundTripsThroughTheArithmetic() {
    var date = "2026-01-01"
    for step in 0..<(365 * 3 + 366) {
        let next = DueDate.adding(days: 1, to: date)!
        #expect(DueDate.days(from: date, to: next) == 1, "\(date) -> \(next) (day \(step))")
        #expect(DueDate.valid(next) != nil)
        // The weekday moves on by one each day.
        #expect(DueDate.weekday(of: next) == DueDate.weekday(of: date)! % 7 + 1)
        date = next
    }
    #expect(date == "2030-01-01")
}

@Test func todaysDateFollowsTheTimeZoneItIsAskedIn() {
    // 2026-11-29 23:30 in New York is already the 30th in Berlin.
    let moment = ISO8601DateFormatter().date(from: "2026-11-30T04:30:00Z")!
    #expect(DueDate.today(now: moment, timeZone: TimeZone(identifier: "America/New_York")!) == "2026-11-29")
    #expect(DueDate.today(now: moment, timeZone: TimeZone(identifier: "Europe/Berlin")!) == "2026-11-30")
}

// MARK: - What the classifier may say

@Test func aSuggestedDateMustBeRealAndTodayOrLaterAndWithinTwoYears() {
    let today = "2026-11-29"
    #expect(DueDate.suggested("2026-12-02", today: today) == "2026-12-02")
    #expect(DueDate.suggested("2026-11-29", today: today) == "2026-11-29")  // today is fine
    #expect(DueDate.suggested(" 2026-12-02\n", today: today) == "2026-12-02")  // trimmed
    #expect(DueDate.suggested("2028-11-28", today: today) == "2028-11-28")  // 730 days ahead
    #expect(DueDate.suggested("2028-11-29", today: today) == nil)  // 731
    #expect(DueDate.suggested("2026-11-28", today: today) == nil)  // yesterday: dropped, not shown overdue
    #expect(DueDate.suggested("2020-01-01", today: today) == nil)
    #expect(DueDate.suggested("2026-02-30", today: today) == nil)
    #expect(DueDate.suggested("next Wednesday", today: today) == nil)
    #expect(DueDate.suggested("2026-12-02T09:00", today: today) == nil)
    #expect(DueDate.suggested("", today: today) == nil)
    #expect(DueDate.suggested(nil, today: today) == nil)
    #expect(DueDate.suggested("2026-12-02", today: "broken") == nil)
}

// MARK: - The chip's words

@Test func theChipSaysTodayTomorrowAndThenTheWeekdayAndTheDate() {
    let today = "2026-11-29"  // a Sunday
    func label(_ due: String, _ locale: Locale = en) -> DueDate.Label { DueDate.label(due: due, today: today, locale: locale)! }
    #expect(label("2026-11-29").text == "Today" && label("2026-11-29").urgency == .today)
    #expect(label("2026-11-30").text == "Tomorrow" && label("2026-11-30").urgency == .tomorrow)
    #expect(label("2026-12-02").text == "Wed" && label("2026-12-02").urgency == .soon)
    #expect(label("2026-12-05").text == "Sat" && label("2026-12-05").urgency == .soon)  // 6 days ahead: weekday only
    #expect(label("2026-12-06").text == "Sun, Dec 6" && label("2026-12-06").urgency == .later)  // 7 days ahead: the date
    #expect(label("2027-01-04").text == "Mon, Jan 4, 2027")  // another year says so
    #expect(label("2026-12-03", de).text == "Do." || label("2026-12-03", de).text == "Do")  // the language follows the locale
    #expect(label("2026-12-24", de).text.contains("Dez"))
}

@Test func anOverdueDateIsMarkedAndSaysYesterdayOrTheDate() {
    let today = "2026-11-29"
    let yesterday = DueDate.label(due: "2026-11-28", today: today, locale: en)!
    #expect(yesterday.text == "Yesterday" && yesterday.urgency == .overdue && yesterday.full.hasPrefix("Overdue, "))
    let older = DueDate.label(due: "2026-11-24", today: today, locale: en)!
    #expect(older.text == "Tue, Nov 24" && older.urgency == .overdue)
    #expect(DueDate.label(due: "2025-11-24", today: today, locale: en)!.text == "Mon, Nov 24, 2025")
}

@Test func theFullFormHasTheWholeDateForTooltipsAndVoiceOver() {
    let label = DueDate.label(due: "2026-12-02", today: "2026-11-29", locale: en)!
    #expect(label.full == "Wednesday, December 2, 2026")
}

@Test func aBrokenDateHasNoLabel() {
    #expect(DueDate.label(due: "soon", today: "2026-11-29") == nil)
    #expect(DueDate.label(due: "2026-12-02", today: "") == nil)
}

// MARK: - Sorting and saving

private func task(_ title: String, due: String? = nil, order: Double) -> BoardTask {
    BoardTask(id: "\(title).md", title: title, status: .suggested, order: order, due: due)
}

@Test func suggestedShowsDatedTasksFirstSoonestFirstThenTheRestInTheirOwnOrder() {
    let tasks = [
        task("a undated", order: 1), task("b later", due: "2026-12-20", order: 2), task("c undated", order: 3),
        task("d soon", due: "2026-12-02", order: 4), task("e same day, lower order", due: "2026-12-02", order: 0.5),
        task("f broken", due: "soon", order: 5),
    ]
    let lists = BoardLists(tasks: tasks, today: "2026-11-29")
    #expect(lists.suggested.map(\.title) == ["e same day, lower order", "d soon", "b later", "a undated", "c undated", "f broken"])
}

@Test func otherListsAreNotReorderedByDate() {
    var a = task("a", due: "2026-12-20", order: 1); a.status = .today
    var b = task("b", due: "2026-12-02", order: 2); b.status = .today
    #expect(BoardLists(tasks: [a, b], today: "2026-11-29").today.map(\.title) == ["a", "b"])
}

@Test func aDateSurvivesSavingAndLoadingAndCanBeChangedAndRemoved() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nowboard-due-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let folder = TaskFolder(url: dir)

    let saved = try folder.save(BoardTask(title: "Call the dentist", status: .suggested, order: 0, due: "2026-12-02"))
    #expect(saved.due == "2026-12-02")
    #expect(try folder.load(saved.id).due == "2026-12-02")
    #expect(try String(contentsOf: dir.appendingPathComponent(saved.id), encoding: .utf8).contains("\ndue: 2026-12-02\n"))

    #expect(try folder.setDue(saved.id, to: "2026-12-09").due == "2026-12-09")
    let cleared = try folder.setDue(saved.id, to: nil)
    #expect(cleared.due == nil)
    #expect(!(try String(contentsOf: dir.appendingPathComponent(saved.id), encoding: .utf8).contains("due")))
}

@Test func anInvalidDateIsNeverWrittenAndAHandWrittenOddOneIsNotErased() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nowboard-due-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let folder = TaskFolder(url: dir)
    // A task someone wrote by hand with a date the app can't read: saving other changes keeps it.
    try "---\nstatus: backlog\narea: work\norder: 1\ncreated: 2026-11-21T08:00\ndone:\ndue: week 49\n---\n"
        .write(to: dir.appendingPathComponent("Plan.md"), atomically: true, encoding: .utf8)
    var plan = try folder.load("Plan.md")
    #expect(plan.due == nil)
    plan.status = .today
    _ = try folder.save(plan)
    #expect(try String(contentsOf: dir.appendingPathComponent("Plan.md"), encoding: .utf8).contains("due: week 49"))
    // A text that isn't a date can't be set, and removing "no date" leaves someone's text alone.
    #expect(throws: TaskFileError.self) { try folder.setDue("Plan.md", to: "tomorrow") }
    _ = try folder.setDue("Plan.md", to: nil)
    #expect(try String(contentsOf: dir.appendingPathComponent("Plan.md"), encoding: .utf8).contains("due: week 49"))
    // A real date replaces it.
    #expect(try folder.setDue("Plan.md", to: "2026-12-05").due == "2026-12-05")
}

@Test func aSaveFromMemoryNeverErasesOrOverwritesADateSomeoneElseWrote() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nowboard-due-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let folder = TaskFolder(url: dir)
    try "---\nstatus: backlog\narea: work\norder: 1\ncreated: 2026-11-21T08:00\ndone:\n---\n".write(to: dir.appendingPathComponent("Plan.md"), atomically: true, encoding: .utf8)
    let loaded = try folder.load("Plan.md")  // no date yet
    // Meanwhile Obsidian adds one.
    try "---\nstatus: backlog\narea: work\norder: 1\ncreated: 2026-11-21T08:00\ndone:\ndue: 2026-12-03\n---\n".write(to: dir.appendingPathComponent("Plan.md"), atomically: true, encoding: .utf8)
    var stale = loaded
    stale.focus = true
    let saved = try folder.save(stale)  // the stale copy has no date; saving must not remove the new one
    #expect(saved.due == "2026-12-03")
    // And a stale copy with another date can't overwrite it either.
    var other = loaded
    other.due = "2026-12-20"
    #expect(try folder.save(other).due == "2026-12-03")
}
