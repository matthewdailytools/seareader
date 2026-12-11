import XCTest

final class MobileCloudAccountTests: XCTestCase {
    func testNativeSettingsShowsWorkOSAsSignInRoute() {
        continueAfterFailure = false
        let locales = [
            (language: "en", settings: "Settings", account: "Account and Cloud Sync", action: "Sign In or Register with WorkOS"),
            (language: "zh-Hans", settings: "设置", account: "账户与云同步", action: "使用 WorkOS 登录或注册"),
            (language: "ja", settings: "設定", account: "アカウントとクラウド同期", action: "WorkOS でサインインまたは登録"),
        ]
        for locale in locales {
            XCTContext.runActivity(named: locale.language) { _ in
                let app = XCUIApplication()
                app.launchArguments = ["-AppleLanguages", "(\(locale.language))", "-resumeOnLaunch", "NO"]
                app.launch()
                defer { app.terminate() }

                let settings = app.buttons[locale.settings].firstMatch
                XCTAssertTrue(settings.waitForExistence(timeout: 15), app.debugDescription)
                settings.tap()
                let account = app.buttons[locale.account].firstMatch
                XCTAssertTrue(account.waitForExistence(timeout: 15), app.debugDescription)
                account.tap()
                XCTAssertTrue(app.navigationBars[locale.account].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
                let workOS = app.buttons["cloud-workos-sign-in"].firstMatch
                XCTAssertTrue(workOS.waitForExistence(timeout: 10), app.debugDescription)
                XCTAssertEqual(workOS.label, locale.action)
                XCTAssertTrue(workOS.isEnabled, app.debugDescription)
                XCTAssertFalse(app.textFields.firstMatch.exists, app.debugDescription)
                print("APPLE_MULTILINGUAL_NATIVE_WORKOS_LOCALE_PASS \(locale.language)")
            }
        }
        print("APPLE_MULTILINGUAL_NATIVE_WORKOS_ENTRY_PASS")
    }
}
