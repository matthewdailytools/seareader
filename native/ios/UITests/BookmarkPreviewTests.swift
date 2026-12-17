import XCTest

extension MultilingualReadingTests {
    func testBookmarkPreviews() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        // Avoid iOS 18.1 XCTest's high-volume log callback during accessibility queries.
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        let progress = app.buttons["阅读进度"].firstMatch
        let back = app.buttons["返回"].firstMatch
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "bookmark-row-"))
        func tap(_ button: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(button.waitForExistence(timeout: 15), app.debugDescription, file: file, line: line)
            button.tap()
        }
        func waitFor(_ message: String, file: StaticString = #filePath, line: UInt = #line,
                     _ test: @escaping () -> Bool) {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in test() }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 18), .completed,
                           "\(message)\n\(app.debugDescription)", file: file, line: line)
        }
        func open(_ title: String) -> Int {
            tap(app.buttons["书库"].firstMatch)
            tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch)
            waitFor("Missing page count") { progress.exists && (progress.value as? String)?.contains("共") == true }
            let value = progress.value as? String ?? ""
            guard let range = value.range(of: #"共 [0-9]+ 页"#, options: .regularExpression),
                  let count = Int(value[range].filter(\.isNumber)) else {
                XCTFail(value)
                return 0
            }
            return count
        }
        func close() {
            if !back.isHittable { tap(app.buttons["阅读工具"].firstMatch) }
            tap(back)
            XCTAssertTrue(app.buttons["书库"].firstMatch.waitForExistence(timeout: 15))
        }
        func openMarks() {
            let panel = app.buttons["标注"].firstMatch
            if !panel.isHittable { tap(app.buttons["阅读工具"].firstMatch) }
            tap(panel)
        }
        func nameFor(_ prefix: String) -> String { prefix == "T" ? "47201" : "47202" }
        func editName(_ name: String, cancel: Bool = false, row: XCUIElement? = nil) {
            if let row {
                if !row.isHittable { showRows() }
                row.press(forDuration: 1)
                tap(app.buttons["编辑书签名称"].firstMatch)
            } else {
                tap(app.buttons["edit-bookmark-name"].firstMatch)
            }
            let field = app.textFields["bookmark-name-field"].firstMatch
            tap(field)
            if name.isEmpty {
                tap(app.buttons["清除名称"].firstMatch)
            } else {
                field.typeText(name)
                XCTAssertEqual(field.value as? String, name)
            }
            tap(app.navigationBars.buttons[cancel ? "取消" : "保存"].firstMatch)
            XCTAssertTrue(field.waitForNonExistence(timeout: 8))
        }
        func emptyNoteField() -> XCUIElement {
            let multiline = app.textViews["页笔记"].firstMatch
            return multiline.exists ? multiline : app.textFields["页笔记"].firstMatch
        }
        func verifyEditorNote(_ note: String, file: StaticString = #filePath, line: UInt = #line) {
            // Once the vertical TextField has a value, SwiftUI no longer exposes its placeholder.
            let filled = NSPredicate(format: "value == %@", note)
            waitFor("Missing note in the page editor", file: file, line: line) {
                app.textFields.matching(filled).firstMatch.exists || app.textViews.matching(filled).firstMatch.exists
            }
        }
        func dismissMarks() {
            tap(app.navigationBars.buttons["完成"].firstMatch)
            waitFor("Dismiss the bookmark editor") { progress.isHittable }
        }
        func showRows() {
            // The iPad sheet covers only part of the screen. Start in the list itself.
            let header = app.staticTexts["已保存"].firstMatch
            XCTAssertTrue(header.waitForExistence(timeout: 8), app.debugDescription)
            let start = header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.08, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -220)))
        }
        func filter(_ label: String) {
            let picker = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "标注类型")).firstMatch
            tap(picker)
            tap(app.buttons[label].firstMatch)
        }
        func rejectWrite(_ save: XCUIElement, note: String, prefix: String) throws {
            let files = FileManager.default
            let index = try requestShelfDirectory("page-note-\(prefix)").appendingPathComponent("library.json")
            let backup = index.deletingLastPathComponent().appendingPathComponent("page-note-backup.json")
            let original = try Data(contentsOf: index)
            try files.moveItem(at: index, to: backup)
            defer {
                try? files.removeItem(at: index)
                try? files.moveItem(at: backup, to: index)
            }
            try files.createDirectory(at: index, withIntermediateDirectories: false)
            try Data([1]).write(to: index.appendingPathComponent("blocker"))
            tap(save)
            XCTAssertTrue(app.staticTexts["无法保存标注。"].firstMatch.waitForExistence(timeout: 8), app.debugDescription)
            verifyEditorNote(note)
            XCTAssertEqual(try Data(contentsOf: backup), original)
            XCTAssertEqual(rows.matching(NSPredicate(format: "label CONTAINS %@", note)).count, 0)
        }
        let books = [("Scroll Ledger", "T", "81008"), ("Scroll Harbor", "E", "83008")]
        var editedIDs: [String: String] = [:]
        var counts: [String: Int] = [:]
        func launch(size: Int) {
            app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO",
                                   "-readerFontSize", String(size), "-mobileReaderLayout", "单页",
                                   "-readerTXTDefaultLayout", "单页", "-readerEPUBDefaultLayout", "单页"]
            app.launch()
        }
        for size in [18, 30] {
            launch(size: size)
            for (title, prefix, note) in books {
                let count = open(title)
                if let previous = counts[title] { XCTAssertGreaterThan(count, previous) }
                counts[title] = count
                openMarks()
                let first = rows.matching(NSPredicate(format: "label CONTAINS %@", prefix + "000000")).firstMatch
                let target = prefix + "000001"
                if size == 18 {
                    let same = rows.matching(NSPredicate(format: "label CONTAINS %@", target))
                    let early = same.matching(NSPredicate(format: "label CONTAINS %@", "原文位置 8")).firstMatch
                    let late = same.matching(NSPredicate(format: "label CONTAINS %@", "原文位置 9")).firstMatch
                    waitFor("Separate the two identical excerpts by their source positions") {
                        same.count == 2 && early.exists && late.exists
                    }
                    let reference = first.label
                    let range = try XCTUnwrap(reference.range(of: #"第 [0-9]+ 页"#, options: .regularExpression))
                    let pageLabel = String(reference[range])
                    XCTAssertTrue(early.label.contains(pageLabel), early.label)
                    XCTAssertTrue(late.label.contains(pageLabel), late.label)
                    let kept = late.identifier
                    let removed = early.identifier
                    XCTAssertNotEqual(removed, kept)
                    if !early.isHittable { showRows() }
                    tap(early)
                    waitFor("Opening the earlier bookmark should return to the reader") { progress.isHittable }
                    openMarks()
                    tap(app.buttons["移除书签"].firstMatch)
                    waitFor("Only the chosen bookmark should disappear, along with the now redundant hint") {
                        let retained = app.buttons[kept].firstMatch
                        return !app.buttons[removed].firstMatch.exists && retained.exists &&
                            retained.label.contains(target) && !retained.label.contains("原文位置") && rows.count == 2
                    }
                    print("APPLE_DISTINCT_BOOKMARK_PASS \(prefix)")
                }
                let second = rows.matching(NSPredicate(format: "label CONTAINS %@", target)).firstMatch
                waitFor("Both bookmarks need their own accessible label") { first.exists && second.exists }
                XCTAssertFalse(first.label.contains(target))
                let firstLabel = first.label
                let page = try XCTUnwrap(firstLabel.range(of: #"第 [0-9]+ 页"#, options: .regularExpression))
                XCTAssertTrue(second.label.contains(String(firstLabel[page])))
                let search = app.textFields["搜索摘录或笔记"].firstMatch
                tap(search)
                search.typeText(target)
                waitFor("Search should isolate the second source offset") { rows.count == 1 && second.exists }
                if let originalID = editedIDs[title] { XCTAssertEqual(second.identifier, originalID) }
                editedIDs[title] = second.identifier
                tap(second)
                waitFor("Selecting the bookmark should dismiss the list") { !search.exists && progress.isHittable }
                if prefix == "E" {
                    waitFor("Wrong EPUB chapter") { (progress.value as? String)?.contains("Last pier") == true }
                }
                if size == 30 {
                    openMarks()
                    waitFor("The toolbar should show both bookmarks after a search jump") {
                        rows.count == 2 && first.exists && second.exists
                    }
                    let save = app.buttons["保存笔记"].firstMatch
                    XCTAssertTrue(save.waitForExistence(timeout: 12), app.debugDescription)
                    let field = emptyNoteField()
                    tap(field)
                    field.typeText(note)
                    try rejectWrite(save, note: note, prefix: prefix)
                    tap(save)
                    let edited = app.buttons[try XCTUnwrap(editedIDs[title])].firstMatch
                    waitFor("The retry should save the note") { edited.exists && edited.label.contains(note) }
                    tap(app.buttons["移除书签"].firstMatch)
                    waitFor("Removing a bookmark must keep the private note and its ID") {
                        app.buttons["添加书签"].firstMatch.exists && edited.exists && edited.label.contains(note)
                    }
                    verifyEditorNote(note)
                    tap(app.buttons["添加书签"].firstMatch)
                    waitFor("Re-adding the bookmark must retain the note") {
                        app.buttons["移除书签"].firstMatch.exists && edited.exists && edited.label.contains(note)
                    }
                    editName(nameFor(prefix))
                    waitFor("Show both the new bookmark name and the separate note") {
                        edited.exists && edited.label.contains(note) && edited.label.contains(nameFor(prefix))
                    }
                    verifyEditorNote(note)
                    dismissMarks()
                    print("APPLE_BOOKMARK_RETRY_PASS \(prefix)")
                }
                close()
                print("APPLE_BOOKMARK_PREVIEW_PASS \(prefix) \(size) \(count)")
            }
            app.terminate()
        }
        // Reopen at a different size and in the other book first. A page turn must
        // release the edit target, and another explicit jump must restore it.
        launch(size: 18)
        for (title, prefix, note) in books {
            let count = open(title)
            XCTAssertLessThan(count, try XCTUnwrap(counts[title]))
            let initial = try XCTUnwrap(progress.value as? String)
            let second = app.buttons[try XCTUnwrap(editedIDs[title])].firstMatch
            openMarks()
            waitFor("Only the selected bookmark should have a note") {
                second.exists && second.label.contains(note) &&
                    rows.matching(NSPredicate(format: "label CONTAINS %@", prefix + "000000")).count == 1
            }
            verifyEditorNote(note)
            XCTAssertTrue(second.label.contains(nameFor(prefix)))
            editName("", cancel: true, row: second)
            XCTAssertTrue(second.label.contains(nameFor(prefix)))
            editName("")
            waitFor("Clearing a bookmark name must preserve its local note and identity") {
                second.exists && !second.label.contains(nameFor(prefix)) && second.label.contains(note)
            }
            verifyEditorNote(note)
            print("APPLE_BOOKMARK_NAME_PASS \(prefix)")
            dismissMarks()
            let next = app.buttons["下一页"].firstMatch
            if !next.isHittable { tap(app.buttons["阅读工具"].firstMatch) }
            tap(next)
            waitFor("Turn away from the saved bookmarks") { (progress.value as? String).map { $0 != initial } == true }
            openMarks()
            XCTAssertTrue(app.buttons["添加书签"].firstMatch.waitForExistence(timeout: 12), app.debugDescription)
            XCTAssertTrue(emptyNoteField().waitForExistence(timeout: 8), app.debugDescription)
            let standalone = note + "9"
            let field = emptyNoteField()
            tap(field)
            field.typeText(standalone)
            tap(app.buttons["保存笔记"].firstMatch)
            let separate = rows.matching(NSPredicate(format: "label CONTAINS %@", standalone)).firstMatch
            XCTAssertTrue(app.buttons["添加书签"].firstMatch.exists)
            if !separate.isHittable { showRows() }
            waitFor("The standalone note must have a row") { separate.exists && rows.count == 3 }
            let savedID = separate.identifier
            filter("书签")
            waitFor("Only the original two bookmarks should appear") {
                rows.count == 2 && second.exists && !separate.exists
            }
            filter("笔记")
            waitFor("Both notes must appear independently of bookmark membership") {
                rows.count == 2 && second.exists && separate.exists
            }
            filter("全部标注")
            dismissMarks()
            openMarks()
            verifyEditorNote(standalone)
            if !separate.isHittable { showRows() }
            XCTAssertEqual(separate.identifier, savedID)
            tap(second)
            waitFor("Return to the edited bookmark") { progress.isHittable && progress.value as? String == initial }
            openMarks()
            XCTAssertTrue(app.buttons["保存笔记"].firstMatch.waitForExistence(timeout: 12), app.debugDescription)
            verifyEditorNote(note)
            tap(app.buttons["移除书签"].firstMatch)
            // On iPadOS a row changed below the sheet's viewport may not have an
            // accessibility node until the saved section scrolls into view.
            XCTAssertTrue(app.buttons["添加书签"].firstMatch.waitForExistence(timeout: 10))
            if !second.isHittable { showRows() }
            waitFor("Removed bookmark must remain as a note") {
                app.buttons["添加书签"].firstMatch.exists && second.exists && second.label.contains(note)
            }
            dismissMarks()
            close()
            print("APPLE_BOOKMARK_EDIT_PASS \(prefix) \(count)")
        }
        app.terminate()
        launch(size: 18)
        for (title, prefix, note) in books {
            _ = open(title)
            let initial = try XCTUnwrap(progress.value as? String)
            let second = app.buttons[try XCTUnwrap(editedIDs[title])].firstMatch
            openMarks()
            verifyEditorNote(note)
            XCTAssertTrue(app.buttons["添加书签"].firstMatch.waitForExistence(timeout: 10))
            filter("书签")
            waitFor("Cold start must not resurrect the removed bookmark") {
                rows.count == 1 && !second.exists
            }
            filter("笔记")
            waitFor("Both independent notes should survive a cold start") {
                rows.count == 2 && second.exists && second.label.contains(note)
            }
            dismissMarks()
            let next = app.buttons["下一页"].firstMatch
            if !next.isHittable { tap(app.buttons["阅读工具"].firstMatch) }
            tap(next)
            waitFor("Leave the original note page") { (progress.value as? String).map { $0 != initial } == true }
            openMarks()
            let search = app.textFields["搜索摘录或笔记"].firstMatch
            let standalone = rows.matching(NSPredicate(format: "label CONTAINS %@", note + "9")).firstMatch
            // The iPad sheet can expose the second row while the third has not yet
            // entered the accessibility tree. Scroll to the last expected note.
            if !standalone.isHittable { showRows() }
            waitFor("Reopening from the toolbar must leave the notes-only filter") {
                rows.count == 3 && standalone.exists && rows.matching(NSPredicate(format: "label CONTAINS %@", prefix + "000000")).count == 1
            }
            tap(search)
            search.typeText(note)
            search.typeText("\n")
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 8))
            if !standalone.isHittable { showRows() }
            waitFor("Find the original note and its longer sibling") {
                rows.count == 2 && standalone.exists && second.exists && second.label.contains(note)
            }
            tap(second)
            waitFor("Locate the note after relaunch") { progress.isHittable && progress.value as? String == initial }
            openMarks()
            verifyEditorNote(note)
            if !standalone.isHittable { showRows() }
            waitFor("The note query must not hide the other bookmark on return") {
                rows.count == 3 && standalone.exists && second.exists
            }
            print("APPLE_BOOKMARK_TOOLBAR_RESET_PASS \(prefix)")
            tap(app.buttons["添加书签"].firstMatch)
            XCTAssertTrue(app.buttons["移除书签"].firstMatch.waitForExistence(timeout: 10))
            if !second.isHittable { showRows() }
            waitFor("Restore the bookmark without replacing its note") {
                app.buttons["移除书签"].firstMatch.exists && second.exists && second.label.contains(note)
            }
            dismissMarks()
            close()
            print("APPLE_BOOKMARK_COLD_NOTE_PASS \(prefix)")
        }
        app.terminate()
    }
}
