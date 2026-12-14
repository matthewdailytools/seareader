import XCTest

final class MobileGoalsUITests: XCTestCase {
    // Use a fresh simulator with the leap-day history from --reading-goals-only.
    func testSevenDaysAndDailyGoalSurviveRelaunch() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-resumeOnLaunch", "NO"]
        defer { app.terminate() }
        let all = app.descendants(matching: .any)

        func openGoals() {
            app.launch()
            let link = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Reading Goals")).firstMatch
            XCTAssertTrue(link.waitForExistence(timeout: 20))
            link.tap()
            XCTAssertTrue(app.navigationBars["Reading Goals"].firstMatch.waitForExistence(timeout: 15))
        }

        func daily(_ minutes: Int) -> XCUIElement {
            let text = "Daily: \(minutes) min"
            return all.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text)).firstMatch
        }

        func step(from minutes: Int, by change: Int) {
            let label = daily(minutes)
            XCTAssertTrue(label.waitForExistence(timeout: 10), "Expected the daily goal of \(minutes) minutes")
            let control = app.steppers.firstMatch
            let button = app.buttons[change > 0 ? "Increment" : "Decrement"].firstMatch
            if button.exists && button.isHittable {
                button.tap()
            } else {
                // Some SwiftUI versions expose the whole stepper as one adjustable element.
                XCTAssertTrue(control.exists)
                control.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
                    .withOffset(CGVector(dx: change > 0 ? -22 : -70, dy: 0)).tap()
            }
            XCTAssertTrue(daily(minutes + change).waitForExistence(timeout: 10))
        }

        func verifyRow(_ id: String, containing value: String) {
            let row = all.matching(identifier: id).firstMatch
            for _ in 0..<4 where !row.exists {
                let form = app.collectionViews.firstMatch
                (form.exists ? form : app).swipeUp(velocity: .slow)
            }
            XCTAssertTrue(row.exists, "Missing \(id)")
            let parts = [row] + row.descendants(matching: .any).allElementsBoundByIndex
            let summary = parts.map { $0.label + " " + ($0.value as? String ?? "") }.joined(separator: " ")
            XCTAssertTrue(summary.contains(value), "\(id) expected \(value), got \(summary)")
        }

        openGoals()
        step(from: 20, by: 1)
        verifyRow("goals-current-streak", containing: "0")
        verifyRow("goals-best-streak", containing: "0")
        let calendar = Calendar(identifier: .gregorian)
        let today = calendar.startOfDay(for: .now)
        for offset in 0...6 {
            let day = try XCTUnwrap(calendar.date(byAdding: .day, value: -offset, to: today))
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            let key = String(format: "%04d-%02d-%02d", try XCTUnwrap(parts.year), try XCTUnwrap(parts.month),
                             try XCTUnwrap(parts.day))
            verifyRow("goals-day-" + key, containing: "0 / 21 min")
        }

        let earlier = app.buttons["Earlier Reading History"].firstMatch
        for _ in 0..<4 where !earlier.exists || !earlier.isHittable {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(earlier.isHittable, "Cannot expand earlier dates")
        earlier.tap()
        verifyRow("goals-day-2024-02-29", containing: "Feb 29, 2024")
        verifyRow("goals-day-2024-02-29", containing: "3 / 35 min")
        app.terminate()
        openGoals()
        step(from: 21, by: -1)
        print("APPLE_MULTILINGUAL_GOALS_PASS 7 local days, two streaks, leap day 3/35, 20 to 21 minutes, cold restart, restored 20")
    }
}
