import XCTest

final class MobileGoalsUITests: XCTestCase {
    // Use a fresh simulator with the leap-day history from --reading-goals-only.
    func testSevenDaysAndDailyGoalSurviveRelaunch() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        // iOS 18.1 can fault in XCTAutomationSupport's logging callback during repeated snapshots.
        if #unavailable(iOS 18.2) { app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable" }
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

        func editGoal(_ name: String, invalid: String?, replacement: String, save: Bool) {
            let edit = app.buttons["goal-edit-" + name].firstMatch
            XCTAssertTrue(edit.waitForExistence(timeout: 10))
            edit.tap()
            let input = app.textFields["goal-input"].firstMatch
            XCTAssertTrue(input.waitForExistence(timeout: 10))
            let confirm = app.buttons["Save"].firstMatch
            func enter(_ text: String) {
                app.buttons["goal-clear"].firstMatch.tap()
                XCTAssertFalse(confirm.isEnabled)
                input.typeText(text)
                XCTAssertEqual(input.value as? String, text)
            }
            if let invalid {
                enter(invalid)
                XCTAssertFalse(confirm.isEnabled)
            }
            enter(replacement)
            XCTAssertTrue(confirm.isEnabled)
            (save ? confirm : app.buttons["Cancel"].firstMatch).tap()
            XCTAssertTrue(input.waitForNonExistence(timeout: 10))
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
        editGoal("daily", invalid: "1441", replacement: "1440", save: false)
        XCTAssertTrue(daily(20).waitForExistence(timeout: 10))
        editGoal("daily", invalid: "0", replacement: "135", save: true)
        XCTAssertTrue(daily(135).waitForExistence(timeout: 10))
        editGoal("annual", invalid: "10000", replacement: "365", save: true)
        app.terminate()
        openGoals()
        XCTAssertTrue(daily(135).waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["goal-edit-annual"].firstMatch.label, "Annual goal: 365 books")
        editGoal("daily", invalid: nil, replacement: "20", save: true)
        XCTAssertTrue(daily(20).waitForExistence(timeout: 10))
        app.terminate()
        openGoals()
        XCTAssertTrue(daily(20).waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["goal-edit-annual"].firstMatch.label, "Annual goal: 365 books")
        print("APPLE_GOAL_ENTRY_PASS 0/1441/10000 rejected, 1440 cancelled, 135/365 persisted")
        print("APPLE_MULTILINGUAL_GOALS_PASS 7 local days, two streaks, leap day 3/35, 20 to 21 minutes, cold restart, restored 20")
    }
}
