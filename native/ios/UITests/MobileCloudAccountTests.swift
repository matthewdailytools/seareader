import XCTest

final class MobileCloudAccountTests: XCTestCase {
    private func settingsAccountLink(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        // The main toolbar has the same localized name. Select the Settings navigation link
        // even when XCTest still exposes the underlying toolbar during a sheet presentation.
        app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", label, "shelf-cloud-account")).firstMatch
    }

    private static func isHostedAddress(_ value: String) -> Bool {
        let host = "perceptive-pine-45-staging.authkit.app"
        return value == host || value == "https://" + host || value.hasPrefix("https://" + host + "/")
    }

    func testHostedWorkOSAddress() {
        let tenant = "perceptive-pine-45-staging.authkit.app"
        XCTAssertTrue(Self.isHostedAddress(tenant))
        XCTAssertTrue(Self.isHostedAddress("https://" + tenant + "/sign-in?flow=sample"))
        for other in ["http://" + tenant, "https://" + tenant + ".example.org",
                      "https://" + tenant + "@example.org", "https://other.authkit.app",
                      "https://signin.workos.com/?next=" + tenant] {
            XCTAssertFalse(Self.isHostedAddress(other))
        }
        print("APPLE_MULTILINGUAL_HOSTED_WORKOS_ADDRESS_PASS")
    }

    private func assertHostedSignInForm(_ safari: XCUIApplication,
                                        file: StaticString = #filePath, line: UInt = #line) {
        let page = safari.webViews.firstMatch
        let email = page.textFields.firstMatch
        let proceed = page.buttons.matching(NSPredicate(format: "label IN %@",
            ["Continue with email", "使用电子邮件继续", "使用電子郵件繼續"])).firstMatch
        let registration = page.links.matching(NSPredicate(format: "label IN %@",
            ["Sign up", "注册", "註冊"])).firstMatch
        XCTAssertTrue(email.waitForExistence(timeout: 60), "Missing hosted email field", file: file, line: line)
        XCTAssertTrue(proceed.waitForExistence(timeout: 15), "Missing email sign-in button", file: file, line: line)
        XCTAssertTrue(registration.waitForExistence(timeout: 15), "Missing registration link", file: file, line: line)
        XCTAssertTrue(email.isEnabled && registration.isEnabled, "Disabled sign-in form", file: file, line: line)
        // Expand Safari’s compact address before comparing. Keep the full URL out of failures.
        let collapsed = safari.textFields["TabBarItemTitle"].firstMatch
        if collapsed.exists {
            collapsed.tap()
            let address = safari.textFields["URL"].firstMatch
            // Compact Safari may still show the collapsed title after the first tap.
            if !address.waitForExistence(timeout: 3), collapsed.isHittable {
                collapsed.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
            XCTAssertTrue(address.waitForExistence(timeout: 5), "Missing URL field", file: file, line: line)
            XCTAssertTrue(Self.isHostedAddress(address.value as? String ?? ""),
                          "Wrong Safari tenant", file: file, line: line)
        } else {
            // On iPad the unified bar exposes the complete address only after expansion.
            let menu = safari.buttons["PageFormatMenuButton"].firstMatch
            let reload = safari.buttons["ReloadButton"].firstMatch
            guard menu.exists && reload.waitForExistence(timeout: 10) else {
                return XCTFail("Missing unified address bar", file: file, line: line)
            }
            let middle = menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let offset = CGVector(dx: (reload.frame.midX - menu.frame.midX) / 2, dy: 0)
            let target = middle.withOffset(offset)
            let point = target.screenPoint
            target.tap()
            // iPadOS 26 exposes both the abbreviated title and the URL at the same point.
            let expanded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                let addresses = safari.textFields.allElementsBoundByAccessibilityElement.compactMap { field -> String? in
                    guard field.frame.contains(point), let value = field.value as? String,
                          value.contains("://") else { return nil }
                    return value
                }
                return !addresses.isEmpty && addresses.allSatisfy(Self.isHostedAddress)
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [expanded], timeout: 10), .completed,
                           "Missing or unexpected unified Safari address", file: file, line: line)
        }
        if safari.buttons["Cancel"].firstMatch.exists { safari.buttons["Cancel"].firstMatch.tap() }
    }

    func testHostedWorkOSPageCanBeReopenedAndCancelled() throws {
        guard ProcessInfo.processInfo.environment["SEAREADER_HOSTED_WORKOS_BROWSER"] == "1" else {
            throw XCTSkip("This test opens the real WorkOS staging sign-in page in Safari")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-resumeOnLaunch", "NO"]
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        app.launch()

        func reveal(_ button: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            for _ in 0..<4 where !button.isHittable { app.swipeUp() }
            XCTAssertTrue(button.isHittable, "The account action is not reachable", file: file, line: line)
        }

        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        let account = settingsAccountLink(app, "Account and Cloud Sync")
        reveal(account)
        account.tap()

        let signIn = app.buttons["cloud-workos-sign-in"].firstMatch
        reveal(signIn)
        let scope = app.staticTexts["Sync book details, reading positions, and bookmarks for TXT, EPUB, and PDF. Upload or download one original file at a time."].firstMatch
        XCTAssertTrue(scope.waitForExistence(timeout: 10))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true AND hittable == true"),
                                              object: signIn)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed)
        signIn.tap()

        if !safari.wait(for: .runningForeground, timeout: 45) {
            let statuses = ["Connection failed. Try again later.", "The system browser could not be opened.",
                            "The cloud service is temporarily unavailable.", "The cloud request timed out. Try again.",
                            "Could not access your sign-in credentials in Keychain. Try again later.",
                            "Could not save sync state. Check your library and available storage.",
                            "Waiting for WorkOS sign-in", "Too many attempts. Try again later."]
            let status = statuses.first { app.staticTexts[$0].firstMatch.exists }
            XCTFail("Safari did not open. Account status: \(status ?? "none")")
        }
        assertHostedSignInForm(safari)
        app.activate()

        let reopen = app.buttons["Reopen Sign-In Page"].firstMatch
        reveal(reopen)
        reopen.tap()
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 30))
        assertHostedSignInForm(safari)
        app.activate()

        let cancel = app.buttons["Cancel Sign-In"].firstMatch
        reveal(cancel)
        cancel.tap()
        XCTAssertTrue(signIn.waitForExistence(timeout: 15))
        XCTAssertTrue(signIn.isEnabled)
        XCTAssertTrue(scope.waitForExistence(timeout: 10))
        XCTAssertFalse(reopen.exists)
        XCTAssertFalse(app.buttons["Sync Now"].firstMatch.exists)
        print("APPLE_MULTILINGUAL_HOSTED_WORKOS_BROWSER_PASS")
    }

    func testHostedWorkOSHandoffAndReadingSync() throws {
        guard let stage = ProcessInfo.processInfo.environment["SEAREADER_WORKOS_LIVE_STAGE"] else {
            throw XCTSkip("Run with verify_apple_workos.py")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-resumeOnLaunch", "NO", "-mobileReaderLayout", "单页"]
        app.launchEnvironment["SEAREADER_LIVE_WORKOS_QA"] = "1"
        app.launchEnvironment["SEAREADER_MANUAL_CLOUD_QA"] = "1"
        app.launchEnvironment["SEAREADER_WORKOS_DEFAULT_STAGING"] =
            ProcessInfo.processInfo.environment["SEAREADER_WORKOS_DEFAULT_STAGING"]
        let accountTitle = "Account and Cloud Sync"
        let accountBar = app.navigationBars[accountTitle].firstMatch
        let bookTitle = "workos-native-harbor"
        let book = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", bookTitle, "TXT")).firstMatch
        let heading = "Chapter 2: The Return"
        let passage = "The harbor signal was restored."
        let sync = app.buttons["Sync Now"].firstMatch
        let fixtureDigest = try XCTUnwrap(ProcessInfo.processInfo.environment["SEAREADER_WORKOS_FIXTURE_SHA256"])

        func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 20), element.debugDescription, file: file, line: line)
            element.tap()
        }
        func verifyText(_ text: String) {
            let body = app.textViews.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text)).firstMatch
            XCTAssertTrue(body.waitForExistence(timeout: 20), "Missing reading passage \(text)")
        }
        func openAccount() {
            let entry = app.buttons["shelf-cloud-account"].firstMatch
            if !entry.isHittable { tap(app.buttons["Home"].firstMatch) }
            tap(entry)
            let settings = app.buttons["sync-queue-account"].firstMatch
            if settings.waitForExistence(timeout: 5) { tap(settings) }
            XCTAssertTrue(accountBar.waitForExistence(timeout: 15), app.debugDescription)
        }
        func returnToLibrary() {
            if !app.buttons["sync-queue-back"].firstMatch.exists {
                tap(app.navigationBars.buttons.firstMatch)
            }
            tap(app.buttons["sync-queue-back"].firstMatch)
            tap(app.buttons["Library"].firstMatch)
        }
        func cloudAction(_ verb: String) -> XCUIElement {
            let identifier = "cloud-\(verb)-original-\(fixtureDigest)"
            let target = app.descendants(matching: .any)[identifier].firstMatch
            let form = app.collectionViews.firstMatch
            for _ in 0..<6 {
                if target.isHittable { break }
                if form.exists { form.swipeUp() } else { accountBar.swipeUp() }
            }
            return target
        }

        app.launch()
        if stage == "publish" {
            tap(app.buttons["Library"].firstMatch)
            tap(book)
            verifyText("The lighthouse is still dark.")
            tap(app.buttons["Reading Tools"].firstMatch)
            tap(app.buttons["Contents"].firstMatch)
            tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", heading)).firstMatch)
            if app.buttons["Close Contents"].firstMatch.exists { tap(app.buttons["Close Contents"].firstMatch) }
            verifyText(passage)
            let annotations = app.buttons["Annotations"].firstMatch
            if !annotations.isHittable { tap(app.buttons["Reading Tools"].firstMatch) }
            tap(annotations)
            tap(app.buttons["Add Bookmark"].firstMatch)
            tap(app.buttons["Done"].firstMatch)
            tap(app.buttons["Back"].firstMatch)
        } else {
            XCTAssertEqual(stage, "retrieve")
            tap(app.buttons["Library"].firstMatch)
            XCTAssertFalse(book.exists)
        }

        openAccount()
        tap(app.buttons["cloud-workos-sign-in"].firstMatch)
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        if !safari.wait(for: .runningForeground, timeout: 45) {
            let messages = ["Connection failed. Try again later.", "The system browser could not be opened.",
                            "The cloud service is temporarily unavailable.", "The cloud request timed out. Try again.",
                            "Could not save sync state. Check your library and available storage.",
                            "Waiting for WorkOS sign-in"]
            let state = messages.first { app.staticTexts[$0].firstMatch.exists } ?? "No account status"
            XCTFail("Native sign-in did not open Safari. Account state: \(state).")
        }
        print("APPLE_LIVE_WORKOS_SAFARI_READY \(stage)")
        if ProcessInfo.processInfo.environment["SEAREADER_WORKOS_PREFLIGHT"] == "1" {
            assertHostedSignInForm(safari)
            app.activate()
            tap(app.buttons["Cancel Sign-In"].firstMatch)
            XCTAssertTrue(app.buttons["cloud-workos-sign-in"].firstMatch.isEnabled)
            XCTAssertFalse(app.buttons["Reopen Sign-In Page"].firstMatch.exists)
            XCTAssertFalse(sync.exists)
            print("APPLE_LIVE_WORKOS_PREFLIGHT_PASS \(stage)")
            return
        }
        let success = safari.staticTexts.matching(NSPredicate(format: "label IN %@",
            ["SeaReader sign-in complete", "SeaReader 登录已授权"])).firstMatch
        let operatorPath = try XCTUnwrap(ProcessInfo.processInfo.environment["SEAREADER_WORKOS_OPERATOR_RECEIPT"])
        let operatorFinished = { FileManager.default.fileExists(atPath: operatorPath) }
        let password = safari.webViews.secureTextFields.firstMatch
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            password.exists || success.exists || operatorFinished()
        }, object: nil)
        if XCTWaiter.wait(for: [ready], timeout: 125) == .completed, password.exists {
            // Locate the secure field before the operator supplies anything to it.
            let frame = password.frame
            print("APPLE_WORKOS_PASSWORD_FIELD \(stage) \(frame.midX) \(frame.midY)")
        }
        // An operator signs into the disposable Staging identity in Safari. Credentials never enter XCTest.
        let completed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            success.exists || operatorFinished()
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [completed], timeout: 240), .completed, "The hosted WorkOS callback did not complete")
        print("APPLE_LIVE_WORKOS_HOSTED_CALLBACK \(stage) \(operatorFinished() ? "external" : "safari")")
        app.activate()
        let accountSettings = app.buttons["sync-queue-account"].firstMatch
        if accountSettings.waitForExistence(timeout: 30) { tap(accountSettings) }
        XCTAssertTrue(sync.waitForExistence(timeout: 30), "Native device session was not redeemed")
        app.terminate()
        app.launch()
        openAccount()
        XCTAssertTrue(sync.waitForExistence(timeout: 20), "The native Keychain session did not survive app relaunch")
        tap(sync)
        XCTAssertTrue(app.staticTexts["Sync complete."].firstMatch.waitForExistence(timeout: 30))

        if stage == "publish" {
            let upload = cloudAction("upload")
            tap(upload)
            let confirmation = app.alerts["Upload Original"].firstMatch
            XCTAssertTrue(confirmation.waitForExistence(timeout: 10))
            XCTAssertTrue(confirmation.staticTexts.matching(
                NSPredicate(format: "label CONTAINS %@ AND label CONTAINS '@'", bookTitle)).firstMatch.exists)
            tap(confirmation.buttons["Cancel"].firstMatch)
            XCTAssertTrue(confirmation.waitForNonExistence(timeout: 10))
            XCTAssertTrue(upload.isEnabled)
            tap(upload)
            tap(confirmation.buttons["Upload Original"].firstMatch)
            XCTAssertTrue(upload.waitForNonExistence(timeout: 30), "The original has not reached the cloud library")
            XCTAssertTrue(app.staticTexts["Original uploaded."].firstMatch.waitForExistence(timeout: 10))
        } else {
            let download = cloudAction("download")
            tap(download)
            let confirmation = app.alerts["Download Original"].firstMatch
            XCTAssertTrue(confirmation.waitForExistence(timeout: 10))
            XCTAssertTrue(confirmation.staticTexts.matching(
                NSPredicate(format: "label CONTAINS %@ AND label CONTAINS '@'", bookTitle + " · TXT")).firstMatch.exists)
            tap(confirmation.buttons["Cancel"].firstMatch)
            XCTAssertTrue(confirmation.waitForNonExistence(timeout: 10))
            XCTAssertTrue(download.isEnabled)
            tap(download)
            tap(confirmation.buttons["Confirm Download"].firstMatch)
            XCTAssertTrue(download.waitForNonExistence(timeout: 30), "The original has not reached the local library")
            XCTAssertTrue(app.staticTexts["Original downloaded."].firstMatch.waitForExistence(timeout: 10))
            returnToLibrary()
            tap(book)
            verifyText(passage)
        }
        print("APPLE_LIVE_WORKOS_READING_SYNC \(stage)")

        if stage == "retrieve" {
            tap(app.buttons["Back"].firstMatch)
            openAccount()
        }
        tap(app.buttons["Sign Out"].firstMatch)
        let signedOut = app.buttons["cloud-workos-sign-in"].firstMatch
        XCTAssertTrue(signedOut.waitForExistence(timeout: 25), "The account window did not sign out")
        app.terminate()
        app.launch()
        openAccount()
        XCTAssertTrue(signedOut.waitForExistence(timeout: 25), "A device session remained in the Keychain after sign-out")
        print("APPLE_LIVE_WORKOS_KEYCHAIN_SIGN_OUT \(stage)")
    }

    func testFixedResumeFromShelf() throws {
        let env = ProcessInfo.processInfo.environment
        guard let pdf = env["SEAREADER_RESUME_PDF"] else {
            throw XCTSkip("Run verify_apple_workos.py --fixed-resume on disposable simulators")
        }
        let epub = try XCTUnwrap(env["SEAREADER_RESUME_EPUB"])
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SEAREADER_LIVE_WORKOS_QA"] = "1"
        app.launchEnvironment["SEAREADER_MANUAL_CLOUD_QA"] = "1"
        for key in ["SEAREADER_REVIEW_FIXTURE_ACCOUNT", "SEAREADER_REVIEW_FIXTURE_PORT"] {
            app.launchEnvironment[key] = try XCTUnwrap(env[key])
        }
        let japanese = UIDevice.current.userInterfaceIdiom == .pad
        app.launchArguments = ["-AppleLanguages", japanese ? "(ja)" : "(en)", "-resumeOnLaunch", "NO",
                               "-mobileReaderLayout", "单页"]
        defer { app.terminate() }
        func tap(_ item: XCUIElement, line: UInt = #line) {
            XCTAssertTrue(item.waitForExistence(timeout: 15), line: line)
            if !item.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(item.isHittable && item.isEnabled, line: line)
            item.tap()
        }
        let caption = japanese ? "全 2 ページ中 2" : "Page 2 of 2"
        for (format, digest) in [("PDF", pdf), ("EPUB", epub)] {
            app.launch()
            tap(app.buttons[japanese ? "設定" : "Settings"].firstMatch)
            tap(settingsAccountLink(app, japanese ? "アカウントとクラウド同期" : "Account and Cloud Sync"))
            XCTAssertTrue(app.staticTexts["reader@example.test"].firstMatch.waitForExistence(timeout: 20))
            tap(app.buttons["cloud-refresh-shelf"].firstMatch)
            let refreshed = japanese ? "クラウドライブラリを更新しました。" : "Cloud library refreshed."
            XCTAssertTrue(app.staticTexts[refreshed].firstMatch.waitForExistence(timeout: 15))
            let download = app.descendants(matching: .any)["cloud-download-original-" + digest].firstMatch
            let list = app.collectionViews.firstMatch
            for _ in 0..<3 {
                if download.exists && download.isHittable && list.frame.contains(download.frame) { break }
                list.swipeUp(velocity: .slow)
            }
            XCTAssertTrue(download.exists && download.label.contains("Chart " + format), app.debugDescription)
            tap(download)
            let alert = app.alerts[japanese ? "元ファイルをダウンロード" : "Download Original"].firstMatch
            tap(alert.buttons[japanese ? "ダウンロードする" : "Confirm Download"].firstMatch)
            XCTAssertTrue(app.buttons["cloud-read-" + digest].firstMatch.waitForExistence(timeout: 20))
            // A first reader launch measures pages, so check the saved card before opening the book.
            app.terminate()
            app.launch()
            let card = app.buttons["home-resume-" + digest].firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 15))
            XCTAssertTrue(card.label.contains("Chart " + format) && card.label.contains(caption), card.label)
            tap(card)
            let progress = app.buttons[japanese ? "読書の進捗" : "Reading Progress"].firstMatch
            let restored = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                progress.exists && (progress.value as? String)?.contains(caption) == true
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 20), .completed, progress.debugDescription)
            app.terminate()
            print("APPLE_FIXED_RESUME_PASS \(format)")
        }
    }

    func testIntegratedCloudShelf() throws {
        let env = ProcessInfo.processInfo.environment
        guard let selected = env["SEAREADER_INTEGRATED_SHA256"],
              let other = env["SEAREADER_DOWNLOAD_CANCEL_SHA256"] else {
            throw XCTSkip("Run verify_apple_workos.py --integrated-shelf")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO",
                               "-cloudAutomaticReadingSync", "NO"]
        app.launchEnvironment["SEAREADER_LIVE_WORKOS_QA"] = "1"
        for key in ["SEAREADER_REVIEW_FIXTURE_ACCOUNT", "SEAREADER_REVIEW_FIXTURE_PORT"] {
            app.launchEnvironment[key] = try XCTUnwrap(env[key])
        }
        defer { app.terminate() }
        app.launch()
        func capture(_ name: String) {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "CloudShelf-" + name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        XCTAssertTrue(app.buttons["shelf-cloud-account"].firstMatch.waitForExistence(timeout: 30))
        let library = app.buttons["Library"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 20), app.debugDescription)
        library.tap()
        let target = app.descendants(matching: .any)["shelf-cloud-" + selected].firstMatch
        let second = app.descendants(matching: .any)["shelf-cloud-" + other].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(second.exists)
        for digest in [selected, other] {
            let edition = app.buttons["shelf-cloud-" + digest].firstMatch
            XCTAssertTrue(edition.exists && edition.label.contains(String(digest.prefix(8))), app.debugDescription)
        }
        XCTAssertFalse(app.descendants(matching: .any)["library-cloud-filter"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["library-cloud-summary"].firstMatch.exists)
        capture("all")
        let queue = app.buttons["library-cloud-queue"].firstMatch
        XCTAssertTrue(queue.waitForExistence(timeout: 10))
        queue.tap()
        XCTAssertTrue(app.descendants(matching: .any)["sync-queue-page"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["sync-queue-back"].firstMatch.tap()
        app.buttons["shelf-cloud-account"].firstMatch.tap()
        let taskID = "sync-queue-task-pull:book:txt:" + selected + ":1"
        let catalogTask = app.descendants(matching: .any)[taskID].firstMatch
        XCTAssertTrue(catalogTask.waitForExistence(timeout: 20), app.debugDescription)
        for (field, value) in [("Title", "Harbor · 海港"), ("Author", "Harbor QA · 海港")] {
            let detail = catalogTask.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", field + " ·", value)).firstMatch
            XCTAssertTrue(detail.waitForExistence(timeout: 10), catalogTask.debugDescription)
        }
        for digest in [selected, other] {
            let title = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", String(digest.prefix(8)), "الميناء")).firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 10), app.debugDescription)
        }
        capture("sync-queue")
        let readingOnly = app.buttons["Sync Reading Data Only"].firstMatch
        XCTAssertTrue(readingOnly.waitForExistence(timeout: 10))
        readingOnly.tap()
        XCTAssertTrue(readingOnly.waitForNonExistence(timeout: 10))
        let accountSettings = app.buttons["sync-queue-account"].firstMatch
        XCTAssertTrue(accountSettings.waitForExistence(timeout: 10))
        accountSettings.tap()
        let history = app.descendants(matching: .any)["cloud-history-" + other].firstMatch
        XCTAssertTrue(app.navigationBars["Account and Cloud Sync"].firstMatch.waitForExistence(timeout: 15))
        for _ in 0..<8 where !history.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(history.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(history.isHittable, app.debugDescription)
        history.tap()
        XCTAssertTrue(app.navigationBars["Sync History"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", String(other.prefix(8)))).firstMatch.exists)
        XCTAssertTrue(app.staticTexts["Accepted version"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Conflicting version"].firstMatch.exists)
        XCTAssertTrue(app.buttons["Restore reading position"].firstMatch.exists)
        capture("history")
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["sync-queue-back"].firstMatch.tap()
        if !target.isHittable { app.swipeUp() }
        XCTAssertTrue(target.isHittable, app.debugDescription)
        target.tap()
        XCTAssertTrue(app.buttons["reader-cloud-sync"].firstMatch.waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertFalse(app.alerts["Download Original"].exists)
        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(target.waitForNonExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(second.exists)
        XCTAssertTrue(app.staticTexts["Available on this device"].firstMatch.waitForExistence(timeout: 10))
        let localCard = app.buttons["shelf-local-" + selected].firstMatch
        XCTAssertTrue(localCard.waitForExistence(timeout: 10), app.debugDescription)
        let cloudFrame = second.frame, localFrame = localCard.frame
        XCTAssertTrue(cloudFrame.minY < localFrame.minY - 12 ||
                      (abs(cloudFrame.minY - localFrame.minY) <= 12 && cloudFrame.minX < localFrame.minX),
                      "A more recently read cloud-only edition must precede the local edition in the same native grid")
        capture("downloaded")
        app.buttons["library-cloud-queue"].firstMatch.tap()
        let fileTask = app.descendants(matching: .any)["sync-queue-task-download:txt:" + selected].firstMatch
        XCTAssertTrue(fileTask.waitForExistence(timeout: 15), app.debugDescription)
        let filters = app.buttons["sync-queue-filter"].firstMatch
        XCTAssertTrue(filters.waitForExistence(timeout: 10))
        filters.tap()
        let originals = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Originals")).firstMatch
        XCTAssertTrue(originals.waitForExistence(timeout: 10), app.debugDescription)
        originals.tap()
        let direction = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Cloud → Device", "Download Original")).firstMatch
        XCTAssertTrue(direction.waitForExistence(timeout: 10), app.debugDescription)
        let bytes = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", " B", "100%")).firstMatch
        XCTAssertTrue(bytes.waitForExistence(timeout: 10), app.debugDescription)
        if !bytes.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(bytes.isHittable, app.debugDescription)
        capture("file-task")
        app.buttons["sync-queue-back"].firstMatch.tap()
        print("APPLE_INTEGRATED_CLOUD_SHELF_PASS")
    }

    func testExistingHostedAccountReadback() throws {
        let env = ProcessInfo.processInfo.environment
        guard let email = env["SEAREADER_EXISTING_ACCOUNT_EMAIL"],
              let digest = env["SEAREADER_EXISTING_ACCOUNT_BOOK_SHA256"],
              let title = env["SEAREADER_EXISTING_ACCOUNT_BOOK_TITLE"] else {
            throw XCTSkip("Run on the isolated, already authorized online QA simulator")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        let publishOriginal = env["SEAREADER_EXISTING_ACCOUNT_PUBLISH"] == "1"
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-resumeOnLaunch", "NO",
                               "-mobileReaderLayout", "单页", "-cloudAutomaticReadingSync", "NO"]
        defer { app.terminate() }
        app.launch()
        func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 20), element.debugDescription, file: file, line: line)
            element.tap()
        }
        // Verify the retained identity before explicitly syncing or touching any test book.
        let settings = app.buttons["Settings"].firstMatch
        if !settings.isHittable { tap(app.buttons["Home"].firstMatch) }
        tap(settings)
        let accountEntry = app.buttons["Account and Cloud Sync"].firstMatch
        for _ in 0..<5 where !accountEntry.isHittable { app.swipeUp(velocity: .slow) }
        tap(accountEntry)
        let accountEmail = app.staticTexts.matching(NSPredicate(format: "label == %@", email)).firstMatch
        if !accountEmail.waitForExistence(timeout: 30), env["SEAREADER_EXISTING_ACCOUNT_INTERACTIVE_AUTH"] == "1" {
            tap(app.buttons["cloud-workos-sign-in"].firstMatch)
            let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
            XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 45), "Actual WorkOS sign-in did not open Safari")
            print("APPLE_EXISTING_ACCOUNT_AUTH_WAITING")
            let success = safari.staticTexts.matching(NSPredicate(format: "label IN %@",
                ["SeaReader sign-in complete", "SeaReader 登录已授权"])).firstMatch
            let completed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                (safari.state == .runningForeground && success.exists) ||
                    (app.state == .runningForeground && accountEmail.exists)
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [completed], timeout: 300), .completed, "Waiting for real account authorization")
            app.activate()
        }
        guard accountEmail.waitForExistence(timeout: 30) else {
            print("APPLE_EXISTING_ACCOUNT_AUTH_REQUIRED")
            throw XCTSkip("The retained QA session is unavailable or does not match the authorized account")
        }
        print("APPLE_EXISTING_ACCOUNT_READY")
        tap(app.navigationBars.buttons.firstMatch)
        tap(app.buttons["Done"].firstMatch)
        tap(app.buttons["shelf-cloud-account"].firstMatch)
        XCTAssertTrue(app.descendants(matching: .any)["sync-queue-page"].firstMatch.waitForExistence(timeout: 20))
        tap(app.buttons["sync-queue-back"].firstMatch)
        tap(app.buttons["Library"].firstMatch)
        let search = app.searchFields.firstMatch
        if !search.isHittable { app.swipeDown(velocity: .slow) }
        tap(search)
        search.typeText(title + "\n")
        let book = app.buttons[(publishOriginal ? "shelf-local-" : "shelf-cloud-") + digest].firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 30), "The specified synthetic original was not available")
        tap(book)
        XCTAssertTrue(app.buttons["reader-cloud-sync"].firstMatch.waitForExistence(timeout: 60), app.debugDescription)
        let next = app.buttons["Next Page"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 35) && next.isEnabled, app.debugDescription)
        next.tap()
        tap(app.buttons["Reading Tools"].firstMatch)
        tap(app.buttons["Annotations"].firstMatch)
        let add = app.buttons["Add Bookmark"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 20) && add.isEnabled, "The next synthetic page must not already have a bookmark")
        add.tap()
        XCTAssertTrue(app.buttons["Remove Bookmark"].firstMatch.waitForExistence(timeout: 10))
        tap(app.buttons["Done"].firstMatch)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "ExistingAccount-SyntheticBook-Reader"
        attachment.lifetime = .keepAlways
        self.add(attachment)
        tap(app.buttons["reader-cloud-sync"].firstMatch)
        XCTAssertTrue(app.descendants(matching: .any)["sync-queue-page"].firstMatch.waitForExistence(timeout: 20))
        let filter = app.buttons["sync-queue-filter"].firstMatch
        for (category, action) in [("Reading Progress", "Update Reading Position"), ("Bookmarks", "Add Bookmark")] {
            for _ in 0..<5 where !filter.isHittable { app.swipeDown(velocity: .slow) }
            for _ in 0..<5 where !filter.isHittable { app.swipeUp(velocity: .slow) }
            tap(filter)
            tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", category)).firstMatch)
            let task = app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier BEGINSWITH %@", "sync-queue-task-"))
                .containing(NSPredicate(format: "label CONTAINS %@", title))
                .containing(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Device → Cloud", action))
                .containing(NSPredicate(format: "label == %@", "Completed")).firstMatch
            for _ in 0..<10 where !task.exists {
                app.swipeUp(velocity: .slow)
            }
            XCTAssertTrue(task.waitForExistence(timeout: 60), app.debugDescription)
        }
        if publishOriginal {
            for _ in 0..<5 where !filter.isHittable { app.swipeDown(velocity: .slow) }
            tap(filter)
            tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Originals")).firstMatch)
            let uploadTask = app.descendants(matching: .any)["sync-queue-task-upload:txt:" + digest].firstMatch
            let completed = uploadTask.staticTexts["Completed"].firstMatch
            if !completed.waitForExistence(timeout: 30) {
                tap(app.buttons["sync-queue-account"].firstMatch)
                let upload = app.descendants(matching: .any)["cloud-upload-original-" + digest].firstMatch
                for _ in 0..<24 where !upload.isHittable { app.swipeUp(velocity: .slow) }
                tap(upload)
                let confirmation = app.alerts["Upload Original"].firstMatch
                XCTAssertTrue(confirmation.waitForExistence(timeout: 10))
                XCTAssertTrue(confirmation.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", title, email)).firstMatch.exists)
                tap(confirmation.buttons["Upload Original"].firstMatch)
                XCTAssertTrue(upload.waitForNonExistence(timeout: 45))
                tap(app.navigationBars.buttons.firstMatch)
                for _ in 0..<8 where !uploadTask.isHittable { app.swipeUp(velocity: .slow) }
                XCTAssertTrue(completed.waitForExistence(timeout: 60), "The synthetic original upload has no completed task")
            }
        }
        print("APPLE_EXISTING_ACCOUNT_SYNTHETIC_BOOK_SYNC_PASS " + digest)
    }

    func testIntegratedCloudQueueLargeText() throws {
        let env = ProcessInfo.processInfo.environment
        guard let selected = env["SEAREADER_INTEGRATED_SHA256"],
              let other = env["SEAREADER_DOWNLOAD_CANCEL_SHA256"] else {
            throw XCTSkip("Run verify_apple_workos.py --integrated-shelf --integrated-large-text")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO",
                               "-cloudAutomaticReadingSync", "NO"]
        app.launchEnvironment["SEAREADER_LIVE_WORKOS_QA"] = "1"
        for key in ["SEAREADER_REVIEW_FIXTURE_ACCOUNT", "SEAREADER_REVIEW_FIXTURE_PORT"] {
            app.launchEnvironment[key] = try XCTUnwrap(env[key])
        }
        defer { app.terminate() }
        app.launch()
        func reveal(_ element: XCUIElement) {
            for attempt in 0..<20 {
                if element.exists && element.isHittable { return }
                if attempt < 10 { app.swipeUp(velocity: .slow) }
                else { app.swipeDown(velocity: .slow) }
            }
            XCTAssertTrue(element.exists && element.isHittable, app.debugDescription)
        }
        func capture(_ name: String) {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "CloudShelf-" + name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        let sync = app.buttons["shelf-cloud-account"].firstMatch
        XCTAssertTrue(sync.waitForExistence(timeout: 30), app.debugDescription)
        for control in ["shelf-cloud-account", "home-import", "home-search", "Settings"] {
            let button = app.buttons[control].firstMatch
            let reachable = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in button.exists && button.isHittable }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [reachable], timeout: 10), .completed,
                           "Missing visible Home action: \(control). \(app.debugDescription)")
        }
        let appearance = app.buttons["home-appearance"].firstMatch
        XCTAssertTrue(appearance.waitForExistence(timeout: 10) && appearance.frame.width >= 44, app.debugDescription)
        // SwiftUI exposes Menu as a wrapper with an inner native button. Exercise the visible target.
        if appearance.isHittable { appearance.tap() }
        else { appearance.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        let system = app.buttons["System"].firstMatch
        XCTAssertTrue(system.waitForExistence(timeout: 10), app.debugDescription)
        system.tap()
        XCTAssertTrue(system.waitForNonExistence(timeout: 10), app.debugDescription)
        let syncReady = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in sync.exists && sync.isHittable }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [syncReady], timeout: 10), .completed, app.debugDescription)
        capture("large-home")
        sync.tap()
        let firstTask = app.descendants(matching: .any)["sync-queue-task-pull:book:txt:" + selected + ":1"].firstMatch
        XCTAssertTrue(firstTask.waitForExistence(timeout: 30), app.debugDescription)
        capture("large-overview")
        let readingOnly = app.buttons["Sync Reading Data Only"].firstMatch
        reveal(readingOnly)
        readingOnly.tap()
        XCTAssertTrue(readingOnly.waitForNonExistence(timeout: 10), app.debugDescription)
        let filter = app.buttons["sync-queue-filter"].firstMatch
        reveal(filter)
        filter.tap()
        let catalog = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Book Entries")).firstMatch
        XCTAssertTrue(catalog.waitForExistence(timeout: 10), app.debugDescription)
        catalog.tap()
        let heading = app.staticTexts["Book Entries"].firstMatch
        reveal(heading)
        capture("large-catalog-header")
        for digest in [other, selected] {
            let title = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                                              String(digest.prefix(8)), "الميناء")).firstMatch
            reveal(title)
        }
        capture("large-catalog")
        let account = app.buttons["sync-queue-account"].firstMatch
        reveal(account)
        account.tap()
        let history = app.descendants(matching: .any)["cloud-history-" + other].firstMatch
        reveal(history)
        history.tap()
        let accepted = app.staticTexts["Accepted version"].firstMatch
        reveal(accepted)
        capture("large-history-accepted")
        let candidate = app.staticTexts["Conflicting version"].firstMatch
        reveal(candidate)
        XCTAssertTrue(app.staticTexts["Other phone"].firstMatch.exists)
        reveal(app.buttons.matching(NSPredicate(format: "label == %@", "Restore reading position")).element(boundBy: 1))
        capture("large-history-candidate")
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["sync-queue-back"].firstMatch.tap()
        XCTAssertTrue(sync.waitForExistence(timeout: 10), app.debugDescription)
        print("APPLE_INTEGRATED_LARGE_QUEUE_PASS")
    }

    func testConfirmOriginalDownload() throws {
        let env = ProcessInfo.processInfo.environment
        guard let selected = env["SEAREADER_DOWNLOAD_SHA256"] else {
            throw XCTSkip("Run verify_apple_workos.py --original-download on disposable simulators")
        }
        let cancelled = try XCTUnwrap(env["SEAREADER_DOWNLOAD_CANCEL_SHA256"])
        continueAfterFailure = false
        let app = XCUIApplication()
        // Avoid XCTAutomationSupport log fault on iOS 18.1 simulators.
        if #unavailable(iOS 18.2) {
            app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        }
        app.launchEnvironment["SEAREADER_LIVE_WORKOS_QA"] = "1"
        app.launchEnvironment["SEAREADER_MANUAL_CLOUD_QA"] = "1"
        for key in ["SEAREADER_REVIEW_FIXTURE_ACCOUNT", "SEAREADER_REVIEW_FIXTURE_PORT"] {
            app.launchEnvironment[key] = try XCTUnwrap(env[key])
        }
        let japanese = UIDevice.current.userInterfaceIdiom == .pad
        app.launchArguments = ["-AppleLanguages", japanese ? "(ja)" : "(en)", "-resumeOnLaunch", "NO"]
        defer { app.terminate() }
        func tap(_ button: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(button.waitForExistence(timeout: 20), file: file, line: line)
            if !button.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(button.isHittable && button.isEnabled, file: file, line: line)
            button.tap()
        }
        app.launch()
        tap(app.buttons[japanese ? "設定" : "Settings"].firstMatch)
        tap(settingsAccountLink(app, japanese ? "アカウントとクラウド同期" : "Account and Cloud Sync"))
        let email = "reader@example.test"
        XCTAssertTrue(app.staticTexts[email].firstMatch.waitForExistence(timeout: 20))
        let browsing = env["SEAREADER_BROWSE_FIRST"] == "1"
        let synced = app.staticTexts[japanese ? "同期が完了しました。" : "Sync complete."].firstMatch
        let complete: XCUIElement
        if browsing {
            let refresh = app.buttons["cloud-refresh-shelf"].firstMatch
            XCTAssertTrue(refresh.waitForExistence(timeout: 10))
            XCTAssertEqual(refresh.label, japanese ? "クラウドライブラリを更新" : "Refresh Cloud Library")
            tap(refresh)
            let empty = app.staticTexts[japanese ? "クラウドライブラリに本がありません。" : "Your cloud library is empty."].firstMatch
            XCTAssertTrue(empty.waitForExistence(timeout: 15))
            XCTAssertFalse(synced.exists)
            tap(refresh)
            complete = app.staticTexts[japanese ? "クラウドライブラリを更新しました。" : "Cloud library refreshed."].firstMatch
            XCTAssertTrue(empty.waitForNonExistence(timeout: 10))
            XCTAssertFalse(synced.exists)
            print("APPLE_CLOUD_BROWSE_FIRST")
        } else {
            tap(app.buttons[japanese ? "今すぐ同期" : "Sync Now"].firstMatch)
            complete = synced
        }
        XCTAssertTrue(complete.waitForExistence(timeout: 20), app.debugDescription)

        func download(_ digest: String) -> XCUIElement {
            app.descendants(matching: .any)["cloud-download-original-" + digest].firstMatch
        }
        let read = app.buttons["cloud-read-" + selected].firstMatch
        let unavailable = app.buttons["cloud-read-" + cancelled].firstMatch
        func verifyShelfReading() {
            XCTAssertFalse(read.exists || unavailable.exists)
            let marks = app.buttons["cloud-bookmarks-" + cancelled].firstMatch
            let form = app.collectionViews.firstMatch
            if !browsing {
                XCTAssertFalse(marks.exists && marks.isHittable)
                let start = form.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.76))
                let end = form.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.27))
                var moves = 0
                while moves < 16 {
                    if marks.exists && marks.isHittable && form.frame.contains(marks.frame) { break }
                    start.press(forDuration: 0.06, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.35)
                    moves += 1
                }
                XCTAssertTrue(marks.isHittable && moves > 0)
                print("APPLE_CLOUD_LONG_SHELF_PASS moves=\(moves)")
            } else if !marks.isHittable || !form.frame.contains(marks.frame) {
                form.swipeUp(velocity: .slow)
            }
            XCTAssertTrue(marks.waitForExistence(timeout: 10))
            XCTAssertTrue(form.frame.contains(marks.frame), app.debugDescription)
            XCTAssertTrue(marks.label.contains(String(cancelled.prefix(8))) && marks.label.contains("2"), marks.label)
            XCTAssertFalse(app.buttons["cloud-bookmarks-" + selected].exists)
            let progress = app.descendants(matching: .any)["cloud-progress-" + cancelled].firstMatch
            let prefix = japanese ? "本文の位置 " : "Text position "
            XCTAssertTrue(progress.label.contains(prefix + "46") && progress.label.contains("37.5%"), progress.label)
            tap(marks)
            let done = app.buttons["cloud-bookmarks-done"].firstMatch
            XCTAssertTrue(done.waitForExistence(timeout: 10), app.debugDescription)
            func entry(_ label: String, _ offset: String) -> XCUIElement {
                app.descendants(matching: .any).matching(
                    NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", label, prefix + offset)).firstMatch
            }
            let named = entry("海港 · 항구 · ميناء", "23")
            let unnamed = entry(japanese ? "名前のないしおり" : "Unnamed Bookmark", "83")
            XCTAssertTrue(named.exists && unnamed.exists)
            XCTAssertLessThan(named.frame.minY, unnamed.frame.minY)
            tap(done)
            XCTAssertTrue(done.waitForNonExistence(timeout: 10))
        }
        verifyShelfReading()
        print("APPLE_CLOUD_SHELF_PASS")
        let confirmation = app.alerts[japanese ? "元ファイルをダウンロード" : "Download Original"].firstMatch
        for digest in [cancelled, selected] {
            let action = download(digest)
            let edition = "workos-native-harbor · TXT · " + String(digest.prefix(8))
            if !action.isHittable { app.collectionViews.firstMatch.swipeUp(velocity: .slow) }
            XCTAssertTrue(action.waitForExistence(timeout: 10))
            XCTAssertTrue(action.label.contains(edition))
            tap(action)
            XCTAssertTrue(confirmation.waitForExistence(timeout: 10))
            XCTAssertTrue(confirmation.staticTexts.matching(
                NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", email, edition)).firstMatch.exists)
            if digest == cancelled {
                tap(confirmation.buttons[japanese ? "キャンセル" : "Cancel"].firstMatch)
                XCTAssertTrue(confirmation.waitForNonExistence(timeout: 10))
                XCTAssertTrue(complete.exists && action.isEnabled)
                XCTAssertTrue(app.windows.firstMatch.frame.intersects(complete.frame))
                XCTAssertTrue(complete.isHittable, "The shelf status must be visible after cancelling a transfer")
            } else {
                tap(confirmation.buttons[japanese ? "ダウンロードする" : "Confirm Download"].firstMatch)
                XCTAssertTrue(action.waitForNonExistence(timeout: 20))
                let message = japanese ? "元ファイルをダウンロードしました。" : "Original downloaded."
                XCTAssertTrue(app.staticTexts[message].firstMatch.waitForExistence(timeout: 10))
                XCTAssertTrue(download(cancelled).isEnabled)
            }
        }
        let edition = "workos-native-harbor · TXT · " + String(selected.prefix(8))
        let remove = app.descendants(matching: .any)["cloud-remove-original-" + selected].firstMatch
        let upload = app.descendants(matching: .any)["cloud-upload-original-" + selected].firstMatch
        let warning = app.alerts[japanese ? "クラウドの元ファイルを削除" : "Remove Cloud Original"].firstMatch
        let shelf = app.collectionViews.firstMatch
        let expanded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard read.exists && remove.exists && read.isHittable && remove.isHittable else { return false }
            let frame = shelf.frame
            return frame.contains(read.frame) && frame.contains(remove.frame)
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [expanded], timeout: 10), .completed,
                       "Expected both actions after download without scrolling: \(shelf.frame), \(read.frame), \(remove.frame)")
        print("APPLE_CLOUD_EXPANDED_PASS form=\(shelf.frame) read=\(read.frame) remove=\(remove.frame)")
        if browsing {
            let refresh = app.buttons["cloud-refresh-shelf"].firstMatch
            var refreshVisible = false
            for _ in 0..<6 {
                if refresh.exists && refresh.isHittable && shelf.frame.contains(refresh.frame) {
                    refreshVisible = true
                    break
                }
                shelf.swipeDown(velocity: .slow)
            }
            XCTAssertTrue(refreshVisible, "Expected the cloud refresh control to be visible and hittable")
            tap(refresh)
            XCTAssertTrue(complete.waitForExistence(timeout: 15))
            let repairDownload = download(selected)
            var repairDownloadVisible = false
            for _ in 0..<6 {
                if repairDownload.exists && repairDownload.isHittable {
                    repairDownloadVisible = true
                    break
                }
                shelf.swipeUp(velocity: .slow)
            }
            XCTAssertTrue(repairDownloadVisible, "Expected the selected download action to be visible and hittable")
            XCTAssertFalse(read.exists)
            XCTAssertFalse(remove.exists)
            XCTAssertFalse(upload.exists)
            let verificationFailed = app.staticTexts[japanese ? "検証に失敗しました。再ダウンロードしても記録は保持されます。" : "Verification failed. Re-downloading will keep your records."].firstMatch
            XCTAssertTrue(verificationFailed.waitForExistence(timeout: 10))
            tap(repairDownload)
            XCTAssertTrue(confirmation.waitForExistence(timeout: 10))
            tap(confirmation.buttons[japanese ? "キャンセル" : "Cancel"].firstMatch)
            XCTAssertTrue(confirmation.waitForNonExistence(timeout: 10))
            XCTAssertTrue(repairDownload.exists && repairDownload.isEnabled)
            tap(repairDownload)
            XCTAssertTrue(confirmation.waitForExistence(timeout: 10))
            tap(confirmation.buttons[japanese ? "ダウンロードする" : "Confirm Download"].firstMatch)
            XCTAssertTrue(repairDownload.waitForNonExistence(timeout: 20))
            let repaired = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                read.exists && remove.exists && read.isHittable && remove.isHittable
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [repaired], timeout: 10), .completed)
            XCTAssertFalse(repairDownload.exists)
            print("APPLE_CLOUD_REPAIR_PASS")
        }
        for cancel in [true, false] {
            tap(remove)
            XCTAssertTrue(warning.waitForExistence(timeout: 10))
            XCTAssertTrue(warning.staticTexts.matching(
                NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", email, edition)).firstMatch.exists)
            if cancel {
                tap(warning.buttons[japanese ? "キャンセル" : "Cancel"].firstMatch)
                XCTAssertTrue(warning.waitForNonExistence(timeout: 10))
                XCTAssertTrue(remove.isEnabled && !upload.exists)
            } else {
                tap(warning.buttons[japanese ? "削除する" : "Confirm Removal"].firstMatch)
                XCTAssertTrue(upload.waitForExistence(timeout: 20))
                XCTAssertTrue(download(cancelled).isEnabled && !remove.exists)
            }
        }
        if japanese { XCUIDevice.shared.orientation = .portrait }
        defer { if japanese { XCUIDevice.shared.orientation = .portrait } }
        func readFromShelf(resuming: Bool) {
            XCTAssertFalse(unavailable.exists)
            XCTAssertTrue(read.waitForExistence(timeout: 10))
            XCTAssertTrue(read.label.contains(edition), read.label)
            tap(read)
            func findPassage(_ text: String) {
                let passage = app.textViews.matching(
                    NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text)).firstMatch
                XCTAssertTrue(passage.waitForExistence(timeout: 20), text)
            }
            let tools = app.buttons[japanese ? "読書ツール" : "Reading Tools"].firstMatch
            if !resuming {
                findPassage("The lighthouse is still dark.")
                tap(tools)
                tap(app.buttons[japanese ? "目次" : "Contents"].firstMatch)
                tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Chapter 2: The Return")).firstMatch)
                let close = app.buttons[japanese ? "目次を閉じる" : "Close Contents"].firstMatch
                if close.exists { tap(close) }
            }
            findPassage("The harbor signal was restored.")
            if japanese {
                XCUIDevice.shared.orientation = resuming ? .portrait : .landscapeLeft
                let resized = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    (app.frame.width > app.frame.height) == !resuming
                }, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [resized], timeout: 12), .completed)
            } else {
                XCUIDevice.shared.press(.home)
                let background = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    app.state == .runningBackground || app.state == .runningBackgroundSuspended
                }, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [background], timeout: 10), .completed)
                app.activate()
                XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
            }
            findPassage("The harbor signal was restored.")
            let back = app.buttons[japanese ? "戻る" : "Back"].firstMatch
            if !back.isHittable { tap(tools) }
            tap(back)
            XCTAssertTrue(read.waitForExistence(timeout: 15))
            let visible = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                read.isHittable && read.isEnabled && read.label.contains(edition) &&
                    app.frame.contains(CGPoint(x: read.frame.midX, y: read.frame.midY))
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [visible], timeout: 10), .completed,
                           "Lost the selected cloud edition after leaving the reader")
            XCTAssertTrue(download(cancelled).isEnabled && !unavailable.exists)
            print("APPLE_CLOUD_SHELF_RETURN_PASS resuming=\(resuming)")
        }
        readFromShelf(resuming: false)
        func confirmUpload() {
            tap(upload)
            let uploadTitle = japanese ? "元ファイルをアップロード" : "Upload Original"
            let alert = app.alerts[uploadTitle].firstMatch
            XCTAssertTrue(alert.waitForExistence(timeout: 10))
            XCTAssertTrue(alert.staticTexts.matching(
                NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", email, edition)).firstMatch.exists)
            tap(alert.buttons[uploadTitle].firstMatch)
        }
        if browsing {
            let failures = [
                japanese ? "クラウドの空き容量が不足しています。不要なクラウドの元ファイルを削除してから再試行してください。"
                    : "Not enough cloud space. Remove unneeded cloud originals and try again.",
                japanese ? "この本は転送中です。しばらくしてからクラウドライブラリを更新してください。"
                    : "This book is being transferred. Refresh the cloud library in a moment.",
            ]
            for failure in failures {
                confirmUpload()
                let result = app.staticTexts[failure].firstMatch
                XCTAssertTrue(result.waitForExistence(timeout: 15))
                XCTAssertTrue(result.isHittable && app.windows.firstMatch.frame.contains(result.frame))
                XCTAssertTrue(upload.isEnabled && read.isEnabled && !remove.exists)
                XCTAssertTrue(download(cancelled).isEnabled)
            }
            print("APPLE_CLOUD_UPLOAD_RETRY_PASS")
        }
        confirmUpload()
        XCTAssertTrue(remove.waitForExistence(timeout: 20))
        XCTAssertTrue(download(cancelled).isEnabled && !upload.exists)
        readFromShelf(resuming: true)
        print("APPLE_CLOUD_READ_PASS")
        print("APPLE_CLOUD_DOWNLOAD_PASS")
    }

    func testColdStartSessionRecovery() throws {
        let env = ProcessInfo.processInfo.environment
        guard let outcome = env["SEAREADER_RECOVERY_OUTCOME"] else {
            throw XCTSkip("Run verify_apple_workos.py --session-recovery on disposable simulators")
        }
        continueAfterFailure = false
        let upgrading = env["SEAREADER_RECOVERY_UPGRADE"] == "1"
        let online = outcome == "restored"
        let app = XCUIApplication()
        app.launchEnvironment["SEAREADER_LIVE_WORKOS_QA"] = "1"
        app.launchEnvironment["SEAREADER_MANUAL_CLOUD_QA"] = "1"
        app.launchEnvironment["SEAREADER_REVIEW_FIXTURE_PORT"] = try XCTUnwrap(env["SEAREADER_REVIEW_FIXTURE_PORT"])
        if upgrading || outcome == "seed" {
            // The replacement and the initial empty-store check must never create a test login.
            app.launchEnvironment["SEAREADER_REVIEW_REOPEN"] = "1"
        } else {
            app.launchEnvironment["SEAREADER_REVIEW_FIXTURE_ACCOUNT"] = try XCTUnwrap(env["SEAREADER_REVIEW_FIXTURE_ACCOUNT"])
        }
        app.launchArguments = ["-AppleLanguages", online ? "(ja)" : "(en)", "-resumeOnLaunch", "NO"]
        defer { app.terminate() }
        func openAccount() {
            app.launch()
            let settings = app.buttons[online ? "設定" : "Settings"].firstMatch
            XCTAssertTrue(settings.waitForExistence(timeout: 25))
            settings.tap()
            let account = settingsAccountLink(app, online ? "アカウントとクラウド同期" : "Account and Cloud Sync")
            XCTAssertTrue(account.waitForExistence(timeout: 15))
            account.tap()
        }
        let retry = app.buttons["cloud-retry-restore"].firstMatch
        let signOut = app.buttons["cloud-sign-out"].firstMatch
        let login = app.buttons["cloud-workos-sign-in"].firstMatch
        let identity = app.staticTexts["reader@example.test"].firstMatch
        let devices = app.buttons["cloud-signed-in-devices"].firstMatch
        openAccount()
        if outcome == "seed" {
            XCTAssertTrue(login.waitForExistence(timeout: 15))
            XCTAssertFalse(identity.exists || signOut.exists || retry.exists)
            app.terminate()
            app.launchEnvironment.removeValue(forKey: "SEAREADER_REVIEW_REOPEN")
            app.launchEnvironment["SEAREADER_REVIEW_FIXTURE_ACCOUNT"] = try XCTUnwrap(env["SEAREADER_REVIEW_FIXTURE_ACCOUNT"])
            openAccount()
            XCTAssertTrue(identity.waitForExistence(timeout: 15))
            XCTAssertTrue(signOut.exists && devices.exists)
            XCTAssertFalse(login.exists || retry.exists)
            print("APPLE_CLOUD_RECOVERY_PASS seed")
            return
        }
        XCTAssertTrue(retry.waitForExistence(timeout: 15))
        XCTAssertEqual(retry.label, online ? "もう一度サインイン状態を復元" : "Retry Session Restore")
        XCTAssertTrue(retry.isHittable && signOut.isHittable)
        XCTAssertFalse(identity.exists || devices.exists || login.exists)
        retry.tap()
        if online {
            XCTAssertTrue(identity.waitForExistence(timeout: 15))
            XCTAssertTrue(devices.exists)
            XCTAssertFalse(retry.exists || login.exists)
            devices.tap()
            let peers = app.buttons.matching(identifier: "Remote QA のアクセスを取り消す")
            XCTAssertTrue(peers.firstMatch.waitForExistence(timeout: 15), app.debugDescription)
            XCTAssertEqual(peers.count, 3)
            XCTAssertFalse(app.buttons["iPad QA のアクセスを取り消す"].exists)
            let details = try (0..<3).map { try XCTUnwrap(peers.element(boundBy: $0).value as? String) }
            for detail in details {
                XCTAssertTrue(detail.hasPrefix("最終利用 ") && detail.contains("ログイン日時 "), detail)
            }
            let activity = details.map { $0.components(separatedBy: "ログイン日時 ")[0] }
            XCTAssertEqual(activity[0], activity[1])
            XCTAssertNotEqual(activity[0], activity[2])
            XCTAssertEqual(Set(details).count, 3)
            XCTAssertEqual(details[0].components(separatedBy: "セッション番号")[0],
                           details[1].components(separatedBy: "セッション番号")[0])
            for (detail, number) in zip(details, ["1140-77DD-C78B", "299E-D1A9-09F9", "D5E7-8C96-3C3F"]) {
                XCTAssertTrue(detail.hasSuffix("セッション番号 " + number), detail)
            }
            XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "608C-5951-CA67")).firstMatch.exists)
            for (index, action) in ["キャンセル", "アクセスを取り消す"].enumerated() {
                let peer = peers.element(boundBy: index)
                XCTAssertGreaterThanOrEqual(peer.frame.height, 44)
                peer.tap()
                let alert = app.alerts.firstMatch
                XCTAssertTrue(alert.waitForExistence(timeout: 10))
                // VoiceOver values and alert labels can use different separators between the two timestamps.
                let message = try XCTUnwrap(alert.staticTexts.allElementsBoundByIndex.map(\.label)
                    .first { $0.contains("Remote QA") }, alert.debugDescription)
                let expected = "アクセスを取り消すと、Remote QA で再度ログインが必要になります。 " + details[index]
                XCTAssertEqual(message.split(whereSeparator: { $0.isWhitespace }),
                               expected.split(whereSeparator: { $0.isWhitespace }))
                alert.buttons[action].tap()
                XCTAssertTrue(alert.waitForNonExistence(timeout: 10))
                if index == 0 { XCTAssertEqual(peers.count, 3) }
            }
            XCTAssertTrue(app.staticTexts["端末のアクセスを取り消しました。"].waitForExistence(timeout: 10))
            XCTAssertEqual(peers.count, 2)
            XCTAssertEqual(peers.firstMatch.value as? String, details[0])
            XCTAssertEqual(peers.element(boundBy: 1).value as? String, details[2])
            // The same DELETE error must not hide a session still present after refresh.
            for (attempt, message) in ["接続できませんでした。しばらくしてからお試しください。",
                                       "このセッションはログイン中の端末一覧にありません。"].enumerated() {
                let stale = peers.element(boundBy: 1)
                XCTAssertEqual(stale.value as? String, details[2])
                stale.tap()
                let prompt = app.alerts.firstMatch
                XCTAssertTrue(prompt.waitForExistence(timeout: 10))
                XCTAssertTrue(prompt.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "D5E7-8C96-3C3F")).firstMatch.exists)
                prompt.buttons["アクセスを取り消す"].tap()
                XCTAssertTrue(prompt.waitForNonExistence(timeout: 10))
                XCTAssertTrue(app.staticTexts[message].waitForExistence(timeout: 10))
                XCTAssertEqual(peers.count, attempt == 0 ? 2 : 1)
                XCTAssertEqual(peers.firstMatch.value as? String, details[0])
            }
            app.buttons["端末一覧を更新"].tap()
            XCTAssertTrue(peers.element(boundBy: 1).waitForNonExistence(timeout: 10))
            XCTAssertEqual(peers.count, 1)
            XCTAssertEqual(peers.firstMatch.value as? String, details[0])
            peers.firstMatch.tap()
            let remaining = app.alerts.firstMatch
            XCTAssertTrue(remaining.waitForExistence(timeout: 10))
            let confirmation = try XCTUnwrap(remaining.staticTexts.allElementsBoundByIndex.map(\.label)
                .first { $0.contains("Remote QA") })
            let expected = "アクセスを取り消すと、Remote QA で再度ログインが必要になります。 " + details[0]
            XCTAssertEqual(confirmation.split(whereSeparator: { $0.isWhitespace }),
                           expected.split(whereSeparator: { $0.isWhitespace }))
            remaining.buttons["キャンセル"].tap()
            XCTAssertTrue(remaining.waitForNonExistence(timeout: 10))
            XCTAssertEqual(peers.count, 1)
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(signOut.waitForExistence(timeout: 10))
        } else {
            XCTAssertTrue(retry.isEnabled && signOut.isEnabled)
            XCTAssertFalse(identity.exists || devices.exists || login.exists)
        }
        signOut.tap()
        XCTAssertTrue(login.waitForExistence(timeout: 15))
        let message = online ? "サインアウトしました。" :
            "Signed out on this device. Could not confirm that the server session ended."
        XCTAssertTrue(app.staticTexts[message].firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(retry.exists || signOut.exists || identity.exists || devices.exists)
        app.terminate()
        // Use the same Keychain service without installing another test credential.
        app.launchEnvironment["SEAREADER_REVIEW_REOPEN"] = "1"
        openAccount()
        XCTAssertTrue(login.waitForExistence(timeout: 15))
        XCTAssertTrue(login.isEnabled)
        XCTAssertFalse(retry.exists || signOut.exists || identity.exists || devices.exists)
        print("APPLE_CLOUD_RECOVERY_PASS \(outcome)")
    }

    func testBookmarkReview() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["SEAREADER_BOOKMARK_ID_14"] != nil else {
            throw XCTSkip("Run verify_apple_workos.py --bookmark-review with disposable devices")
        }
        let edition = "workos-native-harbor · TXT · " + (try XCTUnwrap(environment["SEAREADER_BOOKMARK_EDITION"]))
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SEAREADER_LIVE_WORKOS_QA"] = "1"
        app.launchEnvironment["SEAREADER_MANUAL_CLOUD_QA"] = "1"
        for key in ["SEAREADER_REVIEW_FIXTURE_ACCOUNT", "SEAREADER_REVIEW_FIXTURE_PORT"] {
            app.launchEnvironment[key] = try XCTUnwrap(environment[key])
        }
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-resumeOnLaunch", "NO"]
        if UIDevice.current.userInterfaceIdiom == .phone {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        }
        defer { app.terminate() }

        func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
        func reveal(_ action: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            let form = app.collectionViews.firstMatch
            for _ in 0..<18 {
                if action.exists && action.isHittable && action.isEnabled { return }
                let region = form.exists ? form : app
                region.swipeUp(velocity: .slow)
            }
            XCTFail("Cannot reach \(action)", file: file, line: line)
        }
        func openAccount() {
            app.launch()
            let settings = button("Settings")
            XCTAssertTrue(settings.waitForExistence(timeout: 25))
            settings.tap()
            let account = settingsAccountLink(app, "Account and Cloud Sync")
            reveal(account)
            account.tap()
            XCTAssertTrue(app.navigationBars["Account and Cloud Sync"].firstMatch.waitForExistence(timeout: 15))
            XCTAssertTrue(app.staticTexts["reader@example.test"].firstMatch.waitForExistence(timeout: 15))
        }
        func deletion(_ offset: Int) throws -> XCUIElement {
            let id = try XCTUnwrap(environment["SEAREADER_BOOKMARK_ID_\(offset)"])
            let local = offset == 14 || offset == 21
            let action = button("cloud-keep-\(local ? "cloud" : "local")-bookmark-" + id)
            reveal(action)
            XCTAssertGreaterThanOrEqual(action.frame.height, 44)
            XCTAssertTrue(action.label.contains(local ? "Accept Cloud Deletion" : "Delete Cloud Bookmark"))
            XCTAssertTrue(action.label.contains(edition))
            XCTAssertEqual(action.value as? String, "Text position \(offset)")
            return action
        }
        func choose(_ offset: Int, cancel: Bool) throws {
            let action = try deletion(offset)
            action.tap()
            let prompt = app.alerts[edition].firstMatch
            XCTAssertTrue(prompt.waitForExistence(timeout: 10))
            let local = offset == 14
            let warning = local ? "from this device" : "Other devices"
            let summary = prompt.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                                                   "Text position \(offset)", warning))
            XCTAssertTrue(summary.firstMatch.exists)
            let confirm = local ? "Delete from This Device" : "Delete Cloud Bookmark"
            prompt.buttons[cancel ? "Cancel" : confirm].firstMatch.tap()
            XCTAssertTrue(prompt.waitForNonExistence(timeout: 10))
            if cancel { XCTAssertTrue(action.exists) }
            else { XCTAssertTrue(action.waitForNonExistence(timeout: 15)) }
        }

        openAccount()
        let disclosure = button("cloud-full-note-" + (try XCTUnwrap(environment["SEAREADER_BOOKMARK_ID_14"])))
        reveal(disclosure)
        disclosure.tap()
        let fullNote = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'Local tail 14'")).firstMatch
        XCTAssertTrue(fullNote.waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'Local tail 21'")).firstMatch.exists)
        if disclosure.isHittable { disclosure.tap() }
        try choose(14, cancel: true)
        app.terminate()
        openAccount()
        try choose(14, cancel: false)
        _ = try deletion(39)
        _ = try deletion(21)
        try choose(32, cancel: true)
        try choose(32, cancel: false)
        app.terminate()
        openAccount()
        _ = try deletion(39)
        _ = try deletion(21)
    }

    func testReadingPositionReview() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let digest = environment["SEAREADER_REVIEW_FIXTURE_SHA256"] else {
            throw XCTSkip("Run verify_apple_workos.py --progress-review with disposable devices")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        let keep = environment["SEAREADER_REVIEW_KEEP_CURRENT"] == "1"
        app.launchEnvironment["SEAREADER_LIVE_WORKOS_QA"] = "1"
        app.launchEnvironment["SEAREADER_MANUAL_CLOUD_QA"] = "1"
        for key in ["SEAREADER_REVIEW_FIXTURE_ACCOUNT", "SEAREADER_REVIEW_FIXTURE_PORT"] {
            app.launchEnvironment[key] = try XCTUnwrap(environment[key])
        }
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-resumeOnLaunch", "NO"]
        if !keep { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"] }
        defer { app.terminate() }

        func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
        func reveal(_ action: XCUIElement, down: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
            let form = app.collectionViews.firstMatch
            for _ in 0..<12 {
                if action.isHittable && action.isEnabled { return }
                let region = form.exists ? form : app
                if down { region.swipeDown(velocity: .slow) } else { region.swipeUp(velocity: .slow) }
            }
            XCTFail("Cannot reach \(action)", file: file, line: line)
        }
        func openAccount() {
            app.launch()
            let card = button("home-resume-" + digest)
            XCTAssertTrue(card.waitForExistence(timeout: 15), app.debugDescription)
            XCTAssertTrue(card.label.contains("Page 2 of 19"), card.debugDescription)
            let settings = button("Settings")
            XCTAssertTrue(settings.waitForExistence(timeout: 25))
            settings.tap()
            let account = settingsAccountLink(app, "Account and Cloud Sync")
            reveal(account)
            account.tap()
            XCTAssertTrue(app.navigationBars["Account and Cloud Sync"].firstMatch.waitForExistence(timeout: 15))
            XCTAssertTrue(app.staticTexts["reader@example.test"].firstMatch.waitForExistence(timeout: 15))
        }
        let older = button("cloud-select-progress-older")
        let newer = button("cloud-select-progress-newer")
        let current = button("cloud-keep-progress-" + digest)
        let confirm = app.alerts["workos-native-harbor"].firstMatch
        func choose(_ action: XCUIElement, offset: Int, cancel: Bool = false, down: Bool = false) {
            reveal(action, down: down)
            XCTAssertGreaterThanOrEqual(action.frame.height, 44)
            XCTAssertEqual(action.value as? String, "Text position \(offset)")
            action.tap()
            XCTAssertTrue(confirm.waitForExistence(timeout: 10))
            let summary = confirm.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                                                   "Text position \(offset)", "clears the other options"))
            XCTAssertTrue(summary.firstMatch.exists)
            confirm.buttons[cancel ? "Cancel" : "Confirm Position"].firstMatch.tap()
            XCTAssertTrue(confirm.waitForNonExistence(timeout: 10))
        }

        openAccount()
        let sync = button("Sync Now")
        reveal(sync)
        sync.tap()
        reveal(newer)
        XCTAssertTrue(newer.label.contains("Other Reader, option 1"))
        XCTAssertEqual(newer.value as? String, "Text position 340")
        reveal(older)
        XCTAssertTrue(older.label.contains("Other Reader, option 2"))
        choose(older, offset: 230, cancel: true)
        app.terminate()
        openAccount()
        // Without a new sync the unresolved choices must be available from the local ledger.
        choose(older, offset: 230)
        let stale = app.alerts["Reading Position Conflicts"].firstMatch
        XCTAssertTrue(stale.waitForExistence(timeout: 12))
        XCTAssertTrue(stale.staticTexts.matching(NSPredicate(format: "label CONTAINS 'was not applied'")).firstMatch.exists)
        stale.buttons["OK"].firstMatch.tap()
        let late = button("cloud-select-progress-late")
        reveal(late, down: true)
        XCTAssertEqual(late.value as? String, "Text position 450")
        if keep { choose(current, offset: 75, down: true) }
        else { choose(older, offset: 230) }
        XCTAssertTrue(app.staticTexts["Sync complete."].firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(late.exists)
        XCTAssertFalse(older.exists)
        print("APPLE_MULTILINGUAL_CLOUD_REVIEW_CONFIRMED keep=\(keep)")

        let sharedDigest = try XCTUnwrap(environment["SEAREADER_REVIEW_SHARE_SHA256"])
        let waiting = app.staticTexts["Waiting for the original file"].firstMatch
        let upload = app.descendants(matching: .any)["cloud-upload-original-" + sharedDigest].firstMatch
        reveal(waiting)
        XCTAssertFalse(upload.exists)
        try shareOriginalFromSender()
        XCTAssertTrue(app.state == .runningBackground || app.state == .runningBackgroundSuspended,
                      "Sharing must return to the same account screen without relaunching SeaReader")
        app.activate()
        XCTAssertTrue(app.navigationBars["Account and Cloud Sync"].firstMatch.waitForExistence(timeout: 10))
        // No navigation, scrolling or manual sync should be needed to refresh this visible row.
        XCTAssertTrue(upload.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertTrue(upload.isEnabled)
        XCTAssertFalse(waiting.exists)
        print("APPLE_MULTILINGUAL_CLOUD_SHARE_REFRESHED")

        // The remote choice has a source offset but no pagination on this device yet.
        let back = app.navigationBars.buttons["Settings"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 12), app.debugDescription)
        back.tap()
        let done = button("Done")
        XCTAssertTrue(done.waitForExistence(timeout: 12), app.debugDescription)
        done.tap()
        // Receiving the shared EPUB brings Library to the front behind Settings.
        let home = button("Home")
        XCTAssertTrue(home.waitForExistence(timeout: 12), app.debugDescription)
        home.tap()
        let card = button("home-resume-" + digest)
        XCTAssertTrue(card.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(card.label.contains("Continue Reading"), card.debugDescription)
        XCTAssertFalse(card.label.contains("Page "), card.debugDescription)
        print("APPLE_MULTILINGUAL_CLOUD_RESUME_WITHOUT_PAGE")
    }

    private func shareOriginalFromSender() throws {
        let sender = XCUIApplication(bundleIdentifier: "com.matthewdailytools.seareader.qa-fixtures")
        sender.launchArguments = ["-bookFixture", "YES"]
        sender.activate()
        let send = sender.buttons["Share Reading JSON"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 15))
        send.tap()

        // Different OS versions host the share sheet and the extension in different processes.
        func control(_ labels: [String], in hosts: [XCUIApplication]) -> XCUIElement? {
            let predicate = NSPredicate(format: "label IN %@ OR identifier IN %@", labels, labels)
            let deadline = Date().addingTimeInterval(8)
            repeat {
                for host in hosts where host.state != .notRunning && host.state != .unknown {
                    if let item = host.descendants(matching: .any).matching(predicate)
                        .allElementsBoundByIndex.first(where: { $0.isHittable }) { return item }
                }
                Thread.sleep(forTimeInterval: 0.15)
            } while Date() < deadline
            return nil
        }
        let sharing = XCUIApplication(bundleIdentifier: "com.apple.SharingUIService")
        let hosts = [sharing, sender]
        let target = ["SeaReader", "Add to SeaReader", "添加到 SeaReader", "com.matthewdailytools.seareader.share"]
        if let activity = control(target, in: hosts) {
            activity.tap()
        } else {
            try XCTUnwrap(control(["More", "更多"], in: hosts)).tap()
            try XCTUnwrap(control(target, in: hosts)).tap()
        }
        let extensionApp = XCUIApplication(bundleIdentifier: "com.matthewdailytools.seareader.share")
        let extensionHosts = [extensionApp] + hosts
        let done = try XCTUnwrap(control(["Done", "完成"], in: extensionHosts), extensionApp.debugDescription)
        let success = NSPredicate(format: "label CONTAINS[c] %@ OR label CONTAINS %@",
                                  "finish importing your books", "完成图书导入")
        XCTAssertTrue(extensionHosts.contains { $0.staticTexts.matching(success).firstMatch.exists },
                      extensionApp.debugDescription)
        let frame = done.frame
        let origin = sender.frame.origin
        sender.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX - origin.x, dy: frame.midY - origin.y)).tap()
    }

    func testNativeSettingsShowsWorkOSAsSignInRoute() {
        continueAfterFailure = false
        let locales = [
            (language: "en", original: "original file", settings: "Settings", account: "Account and Cloud Sync", action: "Sign In or Register with WorkOS"),
            (language: "zh-Hans", original: "原书", settings: "设置", account: "账户与云同步", action: "使用 WorkOS 登录或注册"),
            (language: "ja", original: "元ファイル", settings: "設定", account: "アカウントとクラウド同期", action: "WorkOS でサインインまたは登録"),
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
                let account = settingsAccountLink(app, locale.account)
                XCTAssertTrue(app.navigationBars[locale.settings].firstMatch.waitForExistence(timeout: 15))
                for _ in 0..<6 where !account.isHittable { app.swipeUp() }
                XCTAssertTrue(account.isHittable, app.debugDescription)
                account.tap()
                XCTAssertTrue(app.navigationBars[locale.account].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
                let workOS = app.buttons["cloud-workos-sign-in"].firstMatch
                XCTAssertTrue(workOS.waitForExistence(timeout: 10), app.debugDescription)
                XCTAssertEqual(workOS.label, locale.action)
                XCTAssertTrue(workOS.isEnabled, app.debugDescription)
                XCTAssertTrue(workOS.isHittable, app.debugDescription)
                let scope = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'TXT' AND label CONTAINS 'EPUB' AND label CONTAINS 'PDF'")).firstMatch
                for _ in 0..<4 where !scope.isHittable { app.swipeUp() }
                XCTAssertTrue(scope.isHittable, app.debugDescription)
                XCTAssertTrue(scope.label.contains(locale.original), scope.label)
                XCTAssertFalse(app.textFields.firstMatch.exists, app.debugDescription)
                print("APPLE_MULTILINGUAL_NATIVE_WORKOS_LOCALE_PASS \(locale.language)")
            }
        }
        print("APPLE_MULTILINGUAL_NATIVE_WORKOS_ENTRY_PASS")
    }
}
