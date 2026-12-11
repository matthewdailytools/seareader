import XCTest

final class MobileCloudAccountTests: XCTestCase {
    func testNativeSettingsShowsWorkOSAsSignInRoute() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO"]
        app.launch()

        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15), app.debugDescription)
        settings.tap()
        let account = app.buttons["Account and Cloud Sync"].firstMatch
        XCTAssertTrue(account.waitForExistence(timeout: 15), app.debugDescription)
        account.tap()
        XCTAssertTrue(app.navigationBars["Account and Cloud Sync"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        let workOS = app.buttons["Sign In with WorkOS"].firstMatch
        XCTAssertTrue(workOS.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(workOS.isEnabled, app.debugDescription)
        XCTAssertFalse(app.textFields.firstMatch.exists, app.debugDescription)
        print("APPLE_MULTILINGUAL_NATIVE_WORKOS_ENTRY_PASS")
    }
}
