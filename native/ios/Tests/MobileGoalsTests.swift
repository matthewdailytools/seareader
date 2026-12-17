import XCTest
@testable import SeaReader

@MainActor
final class MobileGoalsTests: XCTestCase {
    private func isolatedDefaults() throws -> UserDefaults {
        let suite = "SeaReader.Goals." + UUID().uuidString
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    private func calendar(_ identifier: String = "UTC") throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: identifier))
        return calendar
    }

    func testHomeAndHistoryShowSecondsOnlyInTheFirstMinute() async {
        func seconds(_ millis: Int64) -> Int64? {
            MobileGoals.Day(milliseconds: millis, targetMinutes: 10).secondsUnderOneMinute
        }
        XCTAssertNil(seconds(0))
        XCTAssertNil(seconds(999))
        XCTAssertEqual(seconds(1_000), 1)
        XCTAssertEqual(seconds(59_999), 59)
        XCTAssertNil(seconds(60_000))
    }

    func testDirectEntryAcceptsDecimalDigitsAndChecksEachLimit() async throws {
        for target in [ReadingTarget.daily, .annual] {
            XCTAssertEqual(target.parse(" \n００１ "), 1)
            XCTAssertEqual(target.parse("٠٣٥"), 35)
            for invalid in ["", "0", "-2", "+12", "3.5", "1,000", "2 4", "2²", "九", "12a",
                            "10000", String(repeating: "9", count: 80)] {
                XCTAssertNil(target.parse(invalid), invalid)
            }
        }
        XCTAssertNil(ReadingTarget.daily.parse("1441"))
        XCTAssertEqual(ReadingTarget.daily.parse("１４４０"), 1440)
        XCTAssertEqual(ReadingTarget.annual.parse("٩٩٩٩"), 9999)
    }

    func testSevenLocalDaysApplyTodaysGoalWithoutChangingImportedHistory() async throws {
        let defaults = try isolatedDefaults()
        let calendar = try calendar()
        let today = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 1, day: 3)))
        let number = try XCTUnwrap(WindowsReadingData.dayNumber(forKey: "2027-01-03"))
        let goals = MobileGoals(defaults: defaults, calendar: calendar)
        XCTAssertEqual(goals.week(ending: today).map(\.value.milliseconds), Array(repeating: 0, count: 7))
        XCTAssertTrue(goals.exchangeDays().isEmpty)
        goals.applyExchange(days: [
            .init(dayNumber: number - 120, milliseconds: 65_000, targetMinutes: 1),
            .init(dayNumber: number - 5, milliseconds: 59_999, targetMinutes: 1),
            .init(dayNumber: number - 3, milliseconds: 60_000, targetMinutes: 1),
            .init(dayNumber: number - 2, milliseconds: 150_000, targetMinutes: 2),
            .init(dayNumber: number - 1, milliseconds: 60_000, targetMinutes: 1),
            .init(dayNumber: number, milliseconds: 120_000, targetMinutes: 1),
            .init(dayNumber: number + 1, milliseconds: 180_000, targetMinutes: 1),
        ], preferences: nil)

        let week = goals.week(ending: today)
        XCTAssertEqual(week.map(\.id), ["2026-12-28", "2026-12-29", "2026-12-30", "2026-12-31",
                                        "2027-01-01", "2027-01-02", "2027-01-03"])
        XCTAssertEqual(week.filter(\.isToday).map(\.value), [goals.today(at: today)])
        XCTAssertEqual(week.map(\.value.targetMinutes), [20, 1, 20, 1, 2, 1, 20])
        XCTAssertEqual(week.map(\.value.reached), [false, false, false, true, true, true, false])
        XCTAssertEqual(week[4].value.progress, 1)
        XCTAssertEqual(week[6].value.progress, 0.1, accuracy: 0.0001)
        XCTAssertEqual(goals.streak(ending: today), ReadingGoalStreak(current: 3, best: 3))
        XCTAssertEqual(goals.days["2027-01-03"]?.targetMinutes, 1)
        XCTAssertEqual(goals.exchangeDays().map(\.dayNumber), [-120, -5, -3, -2, -1, 0, 1].map { number + $0 })

        let imported = goals.days
        goals.setAnnual(365)
        goals.setDaily(20, at: today)
        XCTAssertEqual(goals.days, imported)
        XCTAssertEqual(MobileGoals(defaults: defaults, calendar: calendar).annual, 365)
        goals.setDaily(2, at: today)
        XCTAssertEqual(goals.streak(ending: today), ReadingGoalStreak(current: 4, best: 4))
        goals.setDaily(3, at: today)
        let restored = MobileGoals(defaults: defaults, calendar: calendar)
        XCTAssertEqual(restored.streak(ending: today), ReadingGoalStreak(current: 3, best: 3))
        XCTAssertEqual(restored.days["2027-01-02"]?.targetMinutes, 1)
        XCTAssertEqual(restored.today(at: today), .init(milliseconds: 120_000, targetMinutes: 3))
    }

    func testEarlierHistoryRetainsLeapDayAndItsTargetInAllThreeLanguages() async throws {
        let west = try calendar("America/Los_Angeles")
        let defaults = try isolatedDefaults()
        let goals = MobileGoals(defaults: defaults, calendar: west)
        let now = try XCTUnwrap(west.date(from: DateComponents(year: 2024, month: 3, day: 8)))
        let first = try XCTUnwrap(goals.week(ending: now).first)
        XCTAssertEqual(first.id, "2024-03-02")
        XCTAssertTrue(goals.earlierHistory(before: first).isEmpty)
        let number = try XCTUnwrap(WindowsReadingData.dayNumber(forKey: "2024-02-29"))
        goals.applyExchange(days: [
            .init(dayNumber: number - 1, milliseconds: 0, targetMinutes: 30),
            .init(dayNumber: number, milliseconds: 180_000, targetMinutes: 35),
            .init(dayNumber: number + 1, milliseconds: 59_000, targetMinutes: 1),
            .init(dayNumber: number + 2, milliseconds: 90_000, targetMinutes: 1),
            .init(dayNumber: number + 9, milliseconds: 90_000, targetMinutes: 1),
        ], preferences: nil)
        goals.setDaily(21, at: now)
        let restored = MobileGoals(defaults: defaults, calendar: west)
        let history = restored.earlierHistory(before: first)
        XCTAssertEqual(history.map(\.id), ["2024-03-01", "2024-02-29"])
        let leap = try XCTUnwrap(history.last)
        XCTAssertEqual(leap.value, .init(milliseconds: 180_000, targetMinutes: 35))
        let resources = try XCTUnwrap(Bundle(for: MobileGoals.self).resourceURL)
        for (language, localeID, heading, duration) in [
            ("zh-Hans", "zh_Hans_CN", "更早的阅读记录", "3／35 分钟"),
            ("en", "en_US", "Earlier Reading History", "3 / 35 min"),
            ("ja", "ja_JP", "以前の読書記録", "3／35 分")
        ] {
            let locale = Locale(identifier: localeID)
            let date = leap.dateLabel(locale: locale)
            XCTAssertTrue(date.contains("2024") && date.contains("29"), date)
            if language == "en" { XCTAssertTrue(date.contains("Feb"), date) }
            if language == "zh-Hans" { XCTAssertTrue(date.contains("2月"), date) }
            if language == "ja" {
                let numbers = date.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
                XCTAssertEqual(numbers, [2024, 2, 29], date)
            }
            let url = resources.appendingPathComponent("\(language).lproj/Localizable.strings")
            let table = try XCTUnwrap(PropertyListSerialization.propertyList(
                from: Data(contentsOf: url), format: nil) as? [String: String])
            XCTAssertEqual(table["更早的阅读记录"], heading)
            let format = try XCTUnwrap(table["%lld／%lld 分钟"])
            XCTAssertEqual(String(format: format, locale: locale, leap.value.milliseconds / 60_000,
                                  Int64(leap.value.targetMinutes)), duration)
        }
    }

    func testLongestStreakIncludesOlderDaysAndCurrentExpiresAfterAMissedDay() async throws {
        let calendar = try calendar()
        let goals = MobileGoals(defaults: try isolatedDefaults(), calendar: calendar)
        let today = try XCTUnwrap(calendar.date(from: DateComponents(year: 2024, month: 3, day: 1)))
        let number = try XCTUnwrap(WindowsReadingData.dayNumber(forKey: "2024-03-01"))
        goals.applyExchange(days: (-10 ... -1).map {
            .init(dayNumber: number + $0, milliseconds: 60_000, targetMinutes: 1)
        }, preferences: nil)
        XCTAssertEqual(goals.week(ending: today).dropLast().last?.id, "2024-02-29")
        XCTAssertEqual(goals.streak(ending: today), ReadingGoalStreak(current: 10, best: 10))
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: today))
        XCTAssertEqual(goals.streak(ending: tomorrow), ReadingGoalStreak(current: 0, best: 10))
        goals.record([.init(day: tomorrow, seconds: 20 * 60, targetMinutes: 20)])
        XCTAssertEqual(goals.streak(ending: tomorrow), ReadingGoalStreak(current: 1, best: 10))
        XCTAssertEqual(goals.streak(ending: today), ReadingGoalStreak(current: 10, best: 10))
    }

    func testTimeZoneChangeUpdatesLocalDayAndYearWithoutRewritingHistory() async throws {
        let east = try calendar("Asia/Shanghai")
        let west = try calendar("America/Los_Angeles")
        let goals = MobileGoals(defaults: try isolatedDefaults(), calendar: east)
        let midnight = try XCTUnwrap(east.date(from: DateComponents(year: 2027, month: 1, day: 1)))
        let now = midnight.addingTimeInterval(3600)
        let previous = midnight.addingTimeInterval(-1)
        goals.record([.init(day: previous, seconds: 1200, targetMinutes: 20),
                      .init(day: midnight, seconds: 30, targetMinutes: 20)])
        let saved = goals.days
        func book(_ id: String, finished: Date) -> MobileBook {
            MobileBook(id: id, filename: id + ".txt", title: id, author: "", format: .txt,
                       imported: previous, finished: finished)
        }
        let books = [book("before", finished: previous), book("laterToday", finished: now.addingTimeInterval(3600)),
                     book("future", finished: midnight.addingTimeInterval(86_400))]
        XCTAssertEqual(goals.today(at: now).milliseconds, 30_000)
        XCTAssertEqual(goals.completedBooks(books, at: now).map(\.id), ["laterToday"])
        goals.refreshLocalCalendar(in: west.timeZone)
        XCTAssertEqual(goals.week(ending: now).last?.id, "2026-12-31")
        XCTAssertEqual(goals.today(at: now).milliseconds, 1_200_000)
        XCTAssertEqual(goals.completedBooks(books, at: now).map(\.id), ["before", "laterToday"])
        XCTAssertEqual(goals.days, saved)
    }

    func testWeekUsesCivilDaysAcrossBothDaylightSavingTransitions() async throws {
        let calendar = try calendar("America/Los_Angeles")
        let goals = MobileGoals(defaults: try isolatedDefaults(), calendar: calendar)
        for (month, day, sundayHours) in [(3, 8, 23), (11, 1, 25)] {
            let sunday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: month, day: day)))
            let monday = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: sunday))
            let week = goals.week(ending: monday)
            XCTAssertEqual(Set(week.map(\.id)).count, 7)
            XCTAssertEqual(week[5].date, sunday)
            XCTAssertEqual(week[6].date.timeIntervalSince(week[5].date), Double(sundayHours * 3600))
            goals.record([.init(day: sunday, seconds: 1200, targetMinutes: 20),
                          .init(day: monday, seconds: 1200, targetMinutes: 20)])
            XCTAssertEqual(goals.streak(ending: monday), ReadingGoalStreak(current: 2, best: 2))
        }
    }
}
