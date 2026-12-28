import UIKit
import XCTest

final class MultilingualReadingTests: XCTestCase {
    private struct Sample: Decodable {
        let name: String
        let title: String
        let headings: [String]
        let first: String
        let second: String
        let last: String
    }

    func testStandardShelfGrid() {
        checkShelfGrid(accessibilitySize: false)
    }

    func testAccessibleShelfGrid() {
        checkShelfGrid(accessibilitySize: true)
    }

    func testManageActiveShelfAndRetryDeletion() throws {
        continueAfterFailure = false
        struct Snapshot: Decodable {
            struct Book: Decodable { let id: String; let title: String; let filename: String }
            struct Shelf: Decodable, Equatable { let id: UUID; let name: String; let bookIDs: Set<String> }
            let books: [Book]
            let collections: [Shelf]
            let manualOrder: [String: [String]]?
        }
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO"]
        app.launch()
        func tap(_ control: XCUIElement, line: UInt = #line) {
            XCTAssertTrue(control.waitForExistence(timeout: 10), app.debugDescription, line: line)
            control.tap()
        }
        func button(_ title: String) -> XCUIElement { app.buttons[title].firstMatch }
        func choose(_ title: String) {
            if button(title).isHittable { tap(button(title)) }
            else {
                tap(button("library-shelf-filter"))
                tap(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title)).firstMatch)
            }
        }
        func book(_ title: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title + "、")).firstMatch
        }
        tap(button("书库"))
        let root = try requestShelfDirectory("files")
        let index = root.appendingPathComponent("library.json")
        func snapshot() throws -> Snapshot {
            try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: index))
        }
        let original = try snapshot()
        let shelf = try XCTUnwrap(original.collections.first)
        let key = "collection:" + shelf.id.uuidString
        let order = try ["ko", "en"].map { title in try XCTUnwrap(original.books.first { $0.title == title }?.id) }
        XCTAssertEqual(original.manualOrder?[key], order)
        let originals = try original.books.map { try Data(contentsOf: root.appendingPathComponent($0.filename)) }
        choose("Port")
        XCTAssertTrue(app.navigationBars["Port"].waitForExistence(timeout: 8))
        XCTAssertTrue(book("ko").exists)
        XCTAssertFalse(book("zh-hans").exists)
        choose("管理书架")
        let manager = app.navigationBars["管理书架"]
        let rename = button("rename-shelf-" + shelf.id.uuidString)
        let name = app.textFields["书架名称"].firstMatch
        tap(button("新建书架"))
        tap(name)
        name.typeText("Port II")
        tap(app.navigationBars["新建书架"].buttons["保存"].firstMatch)
        XCTAssertTrue(name.waitForNonExistence(timeout: 5))
        let empty = try XCTUnwrap(snapshot().collections.first { $0.name == "Port II" })
        XCTAssertTrue(empty.bookIDs.isEmpty)
        tap(rename)
        tap(name)
        XCTAssertEqual(name.value as? String, "Port")
        name.typeText(" II")
        let save = app.navigationBars["重命名书架"].buttons["保存"].firstMatch
        tap(save)
        XCTAssertTrue(app.staticTexts["书架名称已存在。"].waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Port II")
        XCTAssertTrue(try snapshot().collections.contains(shelf))
        name.typeText("I")
        tap(save)
        XCTAssertTrue(name.waitForNonExistence(timeout: 5))
        let renamed = try snapshot()
        XCTAssertEqual(renamed.collections.first { $0.id == shelf.id }?.name, "Port III")
        XCTAssertEqual(renamed.collections.first { $0.id == shelf.id }?.bookIDs, Set(order))
        XCTAssertEqual(renamed.manualOrder?[key], order)
        tap(manager.buttons["完成"].firstMatch)
        XCTAssertTrue(app.navigationBars["Port III"].waitForExistence(timeout: 8))
        XCTAssertTrue(book("en").exists)
        XCTAssertFalse(book("zh-hans").exists)

        choose("管理书架")
        XCTAssertTrue(rename.waitForExistence(timeout: 8))
        let row = app.cells.containing(.button, identifier: "rename-shelf-" + shelf.id.uuidString).firstMatch
        let inlineDelete = row.buttons["删除"].firstMatch
        if inlineDelete.isHittable {
            tap(inlineDelete)
        } else {
            // UIKit presents the swipe action alongside the cell, outside its descendants.
            row.swipeLeft()
            let swipeDelete = button("删除")
            XCTAssertTrue(swipeDelete.waitForExistence(timeout: 5))
            XCTAssertEqual(swipeDelete.frame.midY, row.frame.midY, accuracy: 2)
            tap(swipeDelete)
        }
        let confirm = button("删除「Port III」")
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        let files = FileManager.default
        let backup = root.appendingPathComponent("before-deletion.json")
        let before = try Data(contentsOf: index)
        try files.moveItem(at: index, to: backup)
        var blocked = true
        defer {
            if blocked {
                try? files.removeItem(at: index)
                try? files.moveItem(at: backup, to: index)
            }
        }
        try files.createDirectory(at: index, withIntermediateDirectories: false)
        tap(confirm)
        let failure = app.alerts["无法删除书架"].firstMatch
        XCTAssertTrue(failure.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(failure.staticTexts["未能删除「Port III」。书架和书籍均已保留。"].exists)
        XCTAssertEqual(try Data(contentsOf: backup), before)
        try files.removeItem(at: index)
        try files.moveItem(at: backup, to: index)
        blocked = false
        tap(failure.buttons["重试"].firstMatch)
        XCTAssertTrue(failure.waitForNonExistence(timeout: 5))
        tap(manager.buttons["完成"].firstMatch)
        XCTAssertTrue(app.navigationBars["书库"].waitForExistence(timeout: 8))
        XCTAssertTrue(book("zh-hans").waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        tap(button("书库"))
        let final = try snapshot()
        XCTAssertEqual(final.collections, [empty])
        XCTAssertNil(final.manualOrder?[key])
        XCTAssertEqual(Set(final.books.map(\.id)), Set(original.books.map(\.id)))
        for (i, item) in original.books.enumerated() {
            XCTAssertTrue(book(item.title).exists)
            XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent(item.filename)), originals[i])
        }
        print("APPLE_MULTILINGUAL_SHELF_MANAGEMENT_PASS")
    }

    func testOrganizeSelectedShelfBooks() throws {
        continueAfterFailure = false
        struct Snapshot: Decodable {
            struct Book: Decodable { let id: String; let title: String; let favorite: Bool }
            struct Shelf: Decodable { let id: UUID; let name: String; let bookIDs: Set<String> }
            let books: [Book]
            let collections: [Shelf]
            let manualOrder: [String: [String]]?
        }
        let names = ["en", "ko", "zh-hans"]
        let newShelf = "Batch QA Shelf"
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO"]
        app.launch()

        func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 12), "Missing \(element)", file: file, line: line)
            if element.isHittable { element.tap() }
            else { element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        }
        func button(_ label: String) -> XCUIElement { app.buttons[label].firstMatch }
        func choice(_ label: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
        }
        func book(_ title: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        }
        func startSelecting() {
            tap(button("书库显示"))
            XCTAssertTrue(choice("列表").waitForExistence(timeout: 5), "The native display menu did not open")
            tap(choice("选择书籍"))
        }
        func organize(_ action: String) {
            tap(button("整理所选"))
            tap(choice(action))
        }
        func openCustomShelf() {
            if button(newShelf).exists { tap(button(newShelf)) }
            else {
                tap(button("library-shelf-filter"))
                tap(choice(newShelf))
            }
            XCTAssertTrue(app.navigationBars[newShelf].waitForExistence(timeout: 12))
        }
        func snapshot(_ path: URL) throws -> Snapshot {
            try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: path))
        }

        tap(button("书库"))
        // A launch argument for the sort would override the later change to manual order.
        tap(button("书库显示"))
        tap(choice("书名"))
        startSelecting()
        let index = try requestShelfDirectory("files").appendingPathComponent("library.json")
        let books = try snapshot(index).books
        XCTAssertEqual(Set(books.map(\.title)), Set(names))
        let ids = Dictionary(uniqueKeysWithValues: books.map { ($0.title, $0.id) })
        let pairs = try Set(names.prefix(2).map { try XCTUnwrap(ids[$0]) })
        let all = Set(ids.values)
        func assertOrder(_ titles: [String], line: UInt = #line) throws {
            let data = try snapshot(index)
            let shelf = try XCTUnwrap(data.collections.first)
            let expected = try titles.map { try XCTUnwrap(ids[$0]) }
            XCTAssertEqual(shelf.bookIDs, Set(expected), line: line)
            XCTAssertEqual(data.manualOrder?["collection:" + shelf.id.uuidString], expected, line: line)
        }

        // Pick in reverse to distinguish display order from tap order.
        tap(book(names[1]))
        tap(book(names[0]))
        XCTAssertTrue(app.staticTexts["已选 2 本"].exists)
        organize("新建书架并加入")
        let name = app.textFields["书架名称"].firstMatch
        let save = app.navigationBars["新建书架"].buttons["保存"].firstMatch
        tap(name)
        XCTAssertFalse(save.isEnabled)
        name.typeText(newShelf)
        tap(save)
        XCTAssertTrue(name.waitForNonExistence(timeout: 5))
        XCTAssertEqual(try snapshot(index).collections.first?.bookIDs, pairs)
        try assertOrder(Array(names.prefix(2)))
        organize("加入收藏")
        XCTAssertEqual(try Set(snapshot(index).books.filter(\.favorite).map(\.id)), pairs)
        organize("移出收藏")
        XCTAssertTrue(try snapshot(index).books.allSatisfy { !$0.favorite })
        organize("加入收藏")
        tap(button("完成"))

        let gridWidth = book(names[0]).frame.width
        XCTAssertGreaterThan(gridWidth, 0)
        tap(button("书库显示"))
        tap(choice("列表"))
        let row = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            book(names[0]).frame.width > gridWidth * 1.5
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [row], timeout: 10), .completed)
        startSelecting()
        tap(book(names[1]))
        tap(book(names[2]))
        organize("加入书架")
        let targets = app.buttons.matching(NSPredicate(format: "label == %@", newShelf))
        XCTAssertTrue(targets.firstMatch.waitForExistence(timeout: 10))
        // The iPad sidebar has the same title as the menu item, but only the open menu accepts touches.
        let destination = try XCTUnwrap(targets.allElementsBoundByIndex.first(where: \.isHittable))
        destination.tap()
        XCTAssertEqual(try snapshot(index).collections.first?.bookIDs, all)
        try assertOrder(names)
        tap(button("完成"))

        openCustomShelf()
        startSelecting()
        tap(book(names[1]))
        organize("移出当前书架")
        let remaining = all.subtracting([try XCTUnwrap(ids[names[1]])])
        XCTAssertEqual(try snapshot(index).collections.first?.bookIDs, remaining)
        try assertOrder([names[0], names[2]])
        XCTAssertEqual(try Set(snapshot(index).books.map(\.id)), all)
        tap(button("完成"))
        app.terminate()
        app.launch()
        if !app.navigationBars[newShelf].exists {
            tap(button("书库"))
            if !app.navigationBars[newShelf].exists { openCustomShelf() }
        }
        XCTAssertTrue(book(names[0]).waitForExistence(timeout: 12))
        XCTAssertTrue(book(names[2]).exists)
        XCTAssertFalse(book(names[1]).exists)
        XCTAssertEqual(try snapshot(index).collections.first?.bookIDs, remaining)
        XCTAssertEqual(try Set(snapshot(index).books.filter(\.favorite).map(\.id)), pairs)
        XCTAssertEqual(try Set(snapshot(index).books.map(\.id)), all)

        if button("全部书籍").isHittable { tap(button("全部书籍")) }
        else {
            tap(button("library-shelf-filter"))
            tap(choice("全部书籍"))
        }
        XCTAssertTrue(book(names[1]).waitForExistence(timeout: 12))
        startSelecting()
        tap(book(names[1]))
        organize("加入书架")
        let item = try XCTUnwrap(targets.allElementsBoundByIndex.first(where: \.isHittable))
        item.tap()
        try assertOrder([names[0], names[2], names[1]])
        tap(button("完成"))
        openCustomShelf()
        tap(button("书库显示"))
        tap(choice("手工排序"))
        let ordered = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            names.allSatisfy { book($0).exists } && book(names[0]).frame.midY < book(names[2]).frame.midY &&
                book(names[2]).frame.midY < book(names[1]).frame.midY
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ordered], timeout: 12), .completed, app.debugDescription)
        print("APPLE_MULTILINGUAL_BATCH_READD_PASS")

        startSelecting()
        tap(book(names[1]))
        tap(book(names[2]))
        let before = try Data(contentsOf: index)
        let duplicate = app.staticTexts["书架名称已存在。"].firstMatch
        for cancel in [true, false] {
            organize("新建书架并加入")
            tap(name)
            XCTAssertFalse(save.isEnabled)
            name.typeText(newShelf)
            tap(save)
            XCTAssertTrue(duplicate.waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertEqual(name.value as? String, newShelf)
            XCTAssertEqual(try Data(contentsOf: index), before)
            if cancel {
                tap(app.navigationBars["新建书架"].buttons["取消"].firstMatch)
            } else {
                name.typeText(" 2")
                XCTAssertEqual(name.value as? String, newShelf + " 2")
                XCTAssertFalse(duplicate.exists)
                tap(save)
            }
            XCTAssertTrue(name.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["已选 2 本"].waitForExistence(timeout: 5))
            if cancel { XCTAssertEqual(try Data(contentsOf: index), before) }
        }
        try assertOrder([names[0], names[2], names[1]])
        let result = try snapshot(index)
        XCTAssertEqual(result.collections.count, 2)
        let added = try XCTUnwrap(result.collections.first { $0.name == newShelf + " 2" })
        let expected = try [names[2], names[1]].map { try XCTUnwrap(ids[$0]) }
        XCTAssertEqual(added.bookIDs, Set(expected))
        XCTAssertEqual(result.manualOrder?["collection:" + added.id.uuidString], expected)
        print("APPLE_MULTILINGUAL_BATCH_NAME_RETRY_PASS")
        print("APPLE_MULTILINGUAL_BATCH_SHELF_PASS")
    }

    private func selectBooksInFiles(_ app: XCUIApplication, files: [String]) {
        func tap(_ element: XCUIElement, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 15), app.debugDescription, line: line)
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        func fileCell(_ name: String) -> XCUIElement {
            // Files can hide extensions or still be loading while we scroll.
            let stem = (name as NSString).deletingPathExtension
            return app.cells.containing(NSPredicate(format: "label IN %@", [name, stem])).firstMatch
        }
        // Reopening the picker can restore the last folder or its parent.
        let folder = app.cells.containing(.staticText, identifier: "Exchange Fixtures").firstMatch
        let books = app.cells.containing(.staticText, identifier: "Multilingual Books").firstMatch
        if let first = files.first, !fileCell(first).waitForExistence(timeout: 3) {
            if !books.exists {
                if !folder.exists {
                    let browse = app.tabBars.buttons.matching(NSPredicate(format: "label IN %@", ["Browse", "浏览"])).firstMatch
                    if browse.exists && !browse.isSelected { browse.tap() }
                    if !folder.exists {
                        tap(app.descendants(matching: .any).matching(NSPredicate(format: "label IN %@",
                            ["On My iPhone", "On My iPad", "我的iPhone", "我的iPad"])).firstMatch)
                    }
                }
                tap(folder)
            }
            tap(books)
        }
        for name in files {
            let choice = fileCell(name)
            for _ in 0..<3 where !choice.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(choice.isHittable, "\(name) is unavailable in Files. \(app.debugDescription)")
            let alreadySelected = choice.isSelected
            // The first tap while Files is decelerating can just stop the scroll.
            for _ in 0..<2 where !choice.isSelected {
                choice.tap()
                if choice.wait(for: \.isSelected, toEqual: true, timeout: 2) { break }
            }
            XCTAssertTrue(choice.isSelected, "Files did not select \(name)")
            print("APPLE_MULTILINGUAL_FILES_CHOICE \(name) enabled=\(choice.isEnabled) before=\(alreadySelected) selected=\(choice.isSelected)")
        }
        let selected = app.cells.allElementsBoundByIndex.filter(\.isSelected).map(\.label)
        print("APPLE_MULTILINGUAL_FILES_VISIBLE_SELECTION \(selected)")
        tap(app.buttons.matching(NSPredicate(format: "label IN %@", ["Open", "打开", "Copy", "拷贝"])).firstMatch)
    }

    func testFilteredLibraryImport() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO", "-mobileLibrarySort", "manual"]
        app.launch()
        func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
        func tap(_ element: XCUIElement, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 12), app.debugDescription, line: line)
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        func verifyFilter(_ value: String, shelf: String, line: UInt = #line) {
            XCTAssertTrue(app.navigationBars[shelf].waitForExistence(timeout: 12), app.debugDescription, line: line)
            let predicate = NSPredicate(format: "identifier == %@ AND value == %@", "library-format-filter", value)
            XCTAssertTrue(app.buttons.matching(predicate).firstMatch.waitForExistence(timeout: 8),
                          app.debugDescription, line: line)
        }
        func select(_ names: [String]) {
            tap(button("导入文件"))
            selectBooksInFiles(app, files: names.map { $0 + "-EPUB.epub" })
        }
        tap(button("书库"))
        if button("library-shelf-filter").exists { tap(button("library-shelf-filter")) }
        tap(button("收藏"))
        tap(button("library-format-filter"))
        tap(button("TXT"))
        verifyFilter("TXT", shelf: "收藏")
        tap(button("导入文件"))
        tap(app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "取消"])).firstMatch)
        verifyFilter("TXT", shelf: "收藏")
        select(["Broken"])
        let error = app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Broken-EPUB.epub")).firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 15), app.debugDescription)
        tap(app.alerts.buttons["好"].firstMatch)
        verifyFilter("TXT", shelf: "收藏")
        select(["Broken", "en", "Renamed"])
        XCTAssertTrue(error.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(error.label.contains("《Harbor Reading Log》已在书库中。"), error.label)
        tap(app.alerts.buttons["好"].firstMatch)
        verifyFilter("全部格式", shelf: "书库")
        let title = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Harbor Reading Log")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10) && title.isHittable, app.debugDescription)
        print("APPLE_MULTILINGUAL_FILTERED_IMPORT_PASS")
    }

    func testSystemFilesBatchImport() throws {
        continueAfterFailure = false
        let fromHome = ProcessInfo.processInfo.environment["SEAREADER_TEST_HOME_IMPORT"] == "1"
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "manifest", withExtension: "json"))
        let samples = try JSONDecoder().decode([Sample].self, from: Data(contentsOf: fixture))
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO"]
        app.launch()

        func tap(_ element: XCUIElement) {
            XCTAssertTrue(element.waitForExistence(timeout: 15), app.debugDescription)
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }

        if !fromHome { tap(app.buttons["书库"].firstMatch) }
        let importButton = app.buttons[fromHome ? "home-import" : "导入文件"].firstMatch
        tap(importButton)
        if fromHome {
            let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["取消", "Cancel"])).firstMatch
            tap(cancel)
            XCTAssertTrue(cancel.waitForNonExistence(timeout: 12), app.debugDescription)
            tap(importButton)
        }
        // Files may hide extensions, so the fixture provider gives EPUBs distinct basenames.
        let files = fromHome ? ["en-EPUB.epub", "ko-EPUB.epub"]
            : samples.map(\.name).sorted().flatMap { [$0 + ".txt", $0 + "-EPUB.epub"] }
        XCTAssertEqual(files.count, fromHome ? 2 : 12)
        selectBooksInFiles(app, files: files)
        // After scrolling to the first imported book the first manifest title can be off screen.
        let receipt = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "已处理 ")).firstMatch
        XCTAssertTrue(receipt.waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertEqual(receipt.label, "已处理 \(files.count) 份文件")
        let importComplete = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            importButton.exists && importButton.isEnabled
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [importComplete], timeout: 90), .completed, app.debugDescription)
        XCTAssertFalse(app.alerts["SeaReader"].exists, app.debugDescription)
        let index = try requestShelfDirectory("files").appendingPathComponent("library.json")
        let allFilesPersisted = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let bytes = try? Data(contentsOf: index),
                  let snapshot = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  let books = snapshot["books"] as? [[String: Any]] else { return false }
            return books.count == files.count
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [allFilesPersisted], timeout: 45), .completed,
                       "The running app did not persist all selected documents. \(app.debugDescription)")
        print("APPLE_MULTILINGUAL_FILES_BATCH_SELECTED \(files.count)")
        if fromHome { verifyHomeActions(app) }
    }

    private func verifyHomeActions(_ app: XCUIApplication) {
        func tap(_ item: XCUIElement, line: UInt = #line) {
            XCTAssertTrue(item.waitForExistence(timeout: 12), app.debugDescription, line: line)
            item.tap()
        }
        func button(_ name: String) -> XCUIElement { app.buttons[name].firstMatch }
        for name in ["清透浅色", "暖纸书房", "跟随系统", "墨色夜读"] {
            tap(button("home-appearance"))
            tap(button(name))
            let selected = app.buttons.matching(NSPredicate(format: "identifier == %@ AND value == %@",
                                                            "home-appearance", name)).firstMatch
            XCTAssertTrue(selected.waitForExistence(timeout: 8), app.debugDescription)
        }
        app.terminate()
        app.launch()
        tap(button("设置"))
        let preference = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "书库外观")).firstMatch
        XCTAssertTrue(preference.waitForExistence(timeout: 8) &&
                      (preference.label.contains("墨色夜读") || preference.value as? String == "墨色夜读"),
                      app.debugDescription)
        tap(button("完成"))

        // A home search must not replace the library tab's collection.
        tap(button("书库"))
        if button("library-shelf-filter").exists { tap(button("library-shelf-filter")) }
        tap(button("收藏"))
        XCTAssertTrue(app.navigationBars["收藏"].waitForExistence(timeout: 10), app.debugDescription)
        tap(button("首页"))
        openHarborFromHome(app, firstSearchByTouch: true)
        XCTAssertTrue(button("阅读进度").waitForExistence(timeout: 15), app.debugDescription)
        if !button("返回").isHittable { tap(button("阅读工具")) }
        tap(button("返回"))
        XCTAssertTrue(button("home-search").waitForExistence(timeout: 10), app.debugDescription)
        tap(button("书库"))
        XCTAssertTrue(app.navigationBars["收藏"].waitForExistence(timeout: 10), app.debugDescription)
        print("APPLE_HOME_ACTIONS_PASS")
    }

    private func openHarborFromHome(_ app: XCUIApplication, firstSearchByTouch: Bool) {
        let searchButton = app.buttons["home-search"].firstMatch
        XCTAssertTrue(searchButton.waitForExistence(timeout: 10), app.debugDescription)
        if firstSearchByTouch { searchButton.tap() }
        else { app.typeKey("f", modifierFlags: .command) }
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), app.debugDescription)
        // Type without a tap so that the test also checks the initial focus.
        field.typeText("NoHit123")
        XCTAssertTrue(app.staticTexts["没有匹配的书籍"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        app.typeKey("f", modifierFlags: .command)
        XCTAssertEqual(field.value as? String, "NoHit123", "Command-F reset the active search")
        // In compact layouts the focused search field takes over the navigation bar.
        let close = app.buttons["关闭"].firstMatch
        if !close.isHittable { app.buttons["取消"].firstMatch.tap() }
        XCTAssertTrue(close.waitForExistence(timeout: 10), app.debugDescription)
        close.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 10), app.debugDescription)

        app.typeKey("f", modifierFlags: .command)
        XCTAssertTrue(field.waitForExistence(timeout: 10), app.debugDescription)
        field.typeText("harbor reading")
        let result = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
                                                      "home-result-", "Harbor Reading Log")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10), app.debugDescription)
        result.tap()
    }

    func requestShelfDirectory(_ key: String) throws -> URL {
        let exchangePath = try XCTUnwrap(ProcessInfo.processInfo.environment["SEAREADER_TEST_SHELF_EXCHANGE"])
        let exchange = URL(fileURLWithPath: exchangePath, isDirectory: true)
        let response = exchange.appendingPathComponent("\(key).txt")
        // XCTest may relocate the app's simulator container before launch.
        FileHandle.standardOutput.write(Data("APPLE_MULTILINGUAL_REQUEST_SHELF \(key)\n".utf8))
        let deadline = Date().addingTimeInterval(15)
        while !FileManager.default.fileExists(atPath: response.path) && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        let directory = try String(contentsOf: response, encoding: .utf8)
        return URL(fileURLWithPath: directory, isDirectory: true)
    }

    func testBookDetailsRetainDraftAfterWriteFailure() throws {
        continueAfterFailure = false
        let files = FileManager.default
        func savedBook(at url: URL) throws -> [String: Any] {
            let snapshot = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            let books = try XCTUnwrap(snapshot["books"] as? [[String: Any]])
            XCTAssertEqual(books.count, 1)
            return try XCTUnwrap(books.first)
        }
        let locales = [
            ("zh-Hans", "书库", "《%@》的操作", "编辑书籍信息", "书名", "作者", "保存", "无法保存书籍信息，请重试。"),
            ("en", "Library", "Actions for %@", "Edit Book Details", "Title", "Author", "Save", "Could not save book details. Try again."),
            ("ja", "ライブラリ", "「%@」の操作", "書誌情報を編集", "書名", "著者", "保存", "書誌情報を保存できませんでした。もう一度お試しください。"),
        ]
        let app = XCUIApplication()
        for (number, locale) in locales.enumerated() {
            let (language, shelfLabel, actionFormat, editLabel, titleLabel, authorLabel, saveLabel, message) = locale
            app.launchArguments = ["-AppleLanguages", "(\(language))", "-resumeOnLaunch", "NO"]
            app.launch()
            let shelf = app.buttons[shelfLabel].firstMatch
            XCTAssertTrue(shelf.waitForExistence(timeout: 15), app.debugDescription)
            shelf.tap()
            let index = try requestShelfDirectory(language).appendingPathComponent("library.json")
            let backup = index.deletingLastPathComponent().appendingPathComponent("metadata-test-backup.json")
            let storedBook = try savedBook(at: index)
            let savedTitle = try XCTUnwrap(storedBook["title"] as? String)
            let originalTitle = storedBook["originalTitle"] as? String ?? savedTitle
            let actions = app.buttons[String(format: actionFormat, savedTitle)].firstMatch
            XCTAssertTrue(actions.waitForExistence(timeout: 10), app.debugDescription)
            actions.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            let edit = app.buttons[editLabel].firstMatch
            XCTAssertTrue(edit.waitForExistence(timeout: 10), app.debugDescription)
            edit.tap()
            let title = app.textFields[titleLabel].firstMatch
            let author = app.textFields[authorLabel].firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 10), app.debugDescription)
            title.tap()
            title.typeText(" QATitle\(number)")
            author.tap()
            author.typeText(" QAAuthor\(number)")
            let draftTitle = try XCTUnwrap(title.value as? String)
            let draftAuthor = try XCTUnwrap(author.value as? String)
            XCTAssertTrue(draftTitle.contains("QATitle\(number)"))
            XCTAssertTrue(draftAuthor.contains("QAAuthor\(number)"))

            try files.moveItem(at: index, to: backup)
            var blocked = true
            defer {
                if blocked {
                    try? files.removeItem(at: index)
                    try? files.moveItem(at: backup, to: index)
                }
            }
            try files.createDirectory(at: index, withIntermediateDirectories: false)
            try Data([1]).write(to: index.appendingPathComponent("blocker"))
            let save = app.buttons[saveLabel].firstMatch
            save.tap()
            XCTAssertTrue(app.staticTexts[message].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertEqual(title.value as? String, draftTitle)
            XCTAssertEqual(author.value as? String, draftAuthor)
            XCTAssertEqual(try savedBook(at: backup)["title"] as? String, savedTitle)

            try files.removeItem(at: index)
            try files.moveItem(at: backup, to: index)
            blocked = false
            save.tap()
            XCTAssertTrue(save.waitForNonExistence(timeout: 10), app.debugDescription)
            let updated = try savedBook(at: index)
            XCTAssertEqual(updated["title"] as? String, draftTitle.trimmingCharacters(in: .whitespacesAndNewlines))
            XCTAssertEqual(updated["author"] as? String, draftAuthor.trimmingCharacters(in: .whitespacesAndNewlines))
            XCTAssertEqual(updated["originalTitle"] as? String, originalTitle)
            XCTAssertEqual(updated["id"] as? String, storedBook["id"] as? String)
            print("APPLE_MULTILINGUAL_BOOK_DETAILS_RETRY_PASS \(language)")
            app.terminate()
        }
    }

    func testTXTSelectionNoteRetry() throws {
        try verifySelectionNoteRetry(title: "en", format: "TXT")
    }

    func testEPUBSelectionNoteRetry() throws {
        try verifySelectionNoteRetry(title: "Harbor Reading Log", format: "EPUB")
    }

    func testChineseDirectSelectionNote() throws {
        try verifyDirectSelectionNote(title: "zh-hans", format: "TXT", marker: "第一章 晨雾", key: "chinese")
    }

    func testKoreanDirectSelectionNote() throws {
        try verifyDirectSelectionNote(title: "ko", format: "TXT", marker: "제1장 새벽 안개", key: "korean")
    }

    func testBig5DirectSelectionNote() throws {
        try verifyDirectSelectionNote(title: "zh-hant-big5", format: "TXT", marker: "第一章 晨霧", key: "big5")
    }

    func testArabicDirectSelectionNote() throws {
        try verifyDirectSelectionNote(title: "ar-rtl", format: "TXT", marker: "الفصل الأول: ضباب الصباح", key: "arabic")
    }

    func testTXTDirectSelectionNote() throws {
        try verifyDirectSelectionNote(title: "en", format: "TXT", marker: "Chapter", key: "txt")
    }

    func testEPUBDirectSelectionNote() throws {
        try verifyDirectSelectionNote(title: "Harbor Reading Log", format: "EPUB", marker: "Chapter", key: "epub")
    }

    func testVerticalEPUBDirectSelectionNote() throws {
        try verifyDirectSelectionNote(title: "港の縦書き日誌", format: "EPUB", marker: "日本語の読み始め。", key: "vertical")
    }

    func testAuthoredVerticalScrollNote() throws {
        continueAfterFailure = false
        struct Snapshot: Decodable {
            struct Book: Decodable {
                struct Mark: Decodable, Equatable {
                    let id: UUID
                    let chapter: Int
                    let offset: Int
                    let quote: String
                    let note: String
                    let noteOnly: Bool
                    let style: String?
                }
                struct Position: Decodable, Equatable {
                    let chapter: Int
                    let offset: Int
                }
                let sourcePosition: Position
                let highlights: [Mark]
            }
            let books: [Book]
        }

        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO", "-mobileReaderLayout", "自动"]
        let progress = app.buttons["Reading Progress"].firstMatch
        let save = app.buttons["Save Selection Note"].firstMatch
        let cancel = app.buttons["Cancel"].firstMatch
        let noteText = app.links["読書注記冒頭"].firstMatch
        let authorLink = app.links["原書リンク"].firstMatch
        let destination = app.links["第二章の着地点"].firstMatch
        let name = "Vertical Authored Scroll Note QA"
        let quote = "読書注記冒頭 原書リンク 読み続き"

        func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 12), app.debugDescription, file: file, line: line)
            element.tap()
        }
        func waitForVisible(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            let visible = NSPredicate { _, _ in element.exists && element.isHittable && app.frame.intersects(element.frame) }
            let expectation = XCTNSPredicateExpectation(predicate: visible, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 22), .completed, app.debugDescription,
                           file: file, line: line)
        }
        func touchGlyphs(_ element: XCUIElement) {
            waitForVisible(element)
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        func assertChapter(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
            let status = progress.value as? String ?? ""
            XCTAssertTrue(status.contains("Continuous Scroll"), status, file: file, line: line)
            XCTAssertTrue(status.contains(title), status, file: file, line: line)
        }
        func openBook() {
            app.launch()
            tap(app.buttons["Library"].firstMatch)
            tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", name, "EPUB")).firstMatch)
            XCTAssertTrue(progress.waitForExistence(timeout: 15), app.debugDescription)
            waitForVisible(noteText)
            assertChapter("第一章 朝の霧")
        }
        func openEditor(note: String) -> XCUIElement {
            touchGlyphs(noteText)
            XCTAssertTrue(save.waitForExistence(timeout: 12), app.debugDescription)
            XCTAssertTrue(app.staticTexts[quote].firstMatch.exists, app.debugDescription)
            let multiline = app.textViews["Selection Note"].firstMatch
            let field = multiline.exists ? multiline : app.textFields["Selection Note"].firstMatch
            XCTAssertEqual(field.value as? String, note)
            return field
        }

        openBook()
        let shelf = try requestShelfDirectory("selection-direct-authored-vertical")
        let index = shelf.appendingPathComponent("library.json")
        func stored() throws -> Snapshot.Book {
            let books = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: index)).books
            XCTAssertEqual(books.count, 1)
            return try XCTUnwrap(books.first)
        }
        let before = try stored()
        let mark = try XCTUnwrap(before.highlights.first)
        XCTAssertEqual(before.highlights.count, 1)
        XCTAssertEqual(mark.id, UUID(uuidString: "C6DC61D5-C4D4-4D02-BA10-599C06C2BBBA"))
        XCTAssertEqual(mark.chapter, 0)
        XCTAssertEqual(mark.offset, 8)
        XCTAssertEqual(mark.quote, quote)
        XCTAssertTrue(mark.noteOnly)
        XCTAssertNil(mark.style)
        XCTAssertFalse(destination.exists && destination.isHittable && app.frame.intersects(destination.frame))
        let originalGlyphs = noteText.frame
        let field = openEditor(note: mark.note)
        tap(field)
        field.typeText("Edited")
        let revised = try XCTUnwrap(field.value as? String).trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertTrue(revised.contains("Edited") && revised != mark.note)
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 12), app.debugDescription)
        let edited = try XCTUnwrap(stored().highlights.first)
        XCTAssertEqual(edited.note, revised)
        XCTAssertEqual(edited.id, mark.id)
        XCTAssertEqual(edited.offset, mark.offset)
        XCTAssertEqual(edited.chapter, mark.chapter)
        XCTAssertEqual(edited.quote, mark.quote)
        XCTAssertTrue(edited.noteOnly)
        XCTAssertNil(edited.style)
        XCTAssertEqual(try stored().highlights, [edited])
        print("APPLE_MULTILINGUAL_AUTHORED_VERTICAL_NOTE_PASS warm-edit")

        touchGlyphs(authorLink)
        waitForVisible(destination)
        XCTAssertFalse(save.exists)
        assertChapter("第二章 夜の灯")
        XCTAssertEqual(try stored().sourcePosition, .init(chapter: 1, offset: 8))
        tap(app.buttons["Return"].firstMatch)
        waitForVisible(noteText)
        assertChapter("第一章 朝の霧")
        XCTAssertEqual(noteText.frame.midX, originalGlyphs.midX, accuracy: 2)
        XCTAssertEqual(noteText.frame.midY, originalGlyphs.midY, accuracy: 2)
        XCTAssertEqual(try stored().sourcePosition, before.sourcePosition)
        _ = openEditor(note: revised)
        tap(cancel)
        XCTAssertTrue(save.waitForNonExistence(timeout: 12), app.debugDescription)
        print("APPLE_MULTILINGUAL_AUTHORED_VERTICAL_NOTE_PASS author-link-return")

        app.terminate()
        openBook()
        _ = openEditor(note: revised)
        tap(cancel)
        XCTAssertTrue(save.waitForNonExistence(timeout: 12), app.debugDescription)
        XCTAssertEqual(try stored().highlights, [edited])
        XCTAssertEqual(try stored().sourcePosition, before.sourcePosition)
        print("APPLE_MULTILINGUAL_AUTHORED_VERTICAL_NOTE_PASS cold-source")
    }

    private func verifyDirectSelectionNote(title: String, format: String, marker: String, key: String) throws {
        continueAfterFailure = false
        struct Mark: Decodable, Equatable {
            let id: UUID
            let chapter: Int
            let offset: Int
            let quote: String
            var note: String?
            var style: String?
            var noteOnly: Bool?
        }
        struct Snapshot: Decodable {
            struct Book: Decodable {
                let title: String
                let format: String
                let highlights: [Mark]?
            }
            let books: [Book]
        }
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO", "-mobileReaderLayout", "单页"]
        let save = app.buttons["Save Selection Note"].firstMatch
        let progress = app.buttons["Reading Progress"].firstMatch
        let cancel = app.buttons["Cancel"].firstMatch
        let actionTitle = "Add Selection Note"
        let vertical = key == "vertical"
        let files = FileManager.default

        func tap(_ control: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(control.waitForExistence(timeout: 10), app.debugDescription, file: file, line: line)
            if control.isHittable { control.tap() }
            else { control.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        }
        func openBook() {
            app.launch()
            tap(app.buttons["Library"].firstMatch)
            let book = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", title, format)).firstMatch
            for _ in 0..<4 where !book.isHittable { app.swipeUp() }
            tap(book)
            XCTAssertTrue(progress.waitForExistence(timeout: 15))
        }
        func openAnnotations() {
            let annotations = app.buttons["Annotations"].firstMatch
            if !annotations.isHittable { tap(app.buttons["Reading Tools"].firstMatch) }
            tap(annotations)
        }
        func openingWord(_ body: XCUIElement) -> XCUICoordinate {
            let rtl = key == "arabic"
            return body.coordinate(withNormalizedOffset: CGVector(dx: rtl ? 1 : 0, dy: 0))
                .withOffset(CGVector(dx: rtl ? -24 : 24, dy: 12))
        }
        func openSelectedEditor() throws -> (field: XCUIElement, visibleText: String) {
            let match = NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", marker, marker)
            let bodyQuery = vertical ? app.staticTexts.matching(match) : app.textViews.matching(match)
            let body = bodyQuery.firstMatch
            XCTAssertTrue(body.waitForExistence(timeout: vertical ? 45 : 15), app.debugDescription)
            let visibleText = vertical ? body.label : marker
            let actions: XCUIElementQuery
            if vertical {
                actions = app.buttons
            } else if #available(iOS 26.0, *) {
                actions = app.buttons
            } else {
                actions = app.menuItems
            }
            let action = actions[actionTitle].firstMatch
            let highlight = actions["Highlight Selection"].firstMatch
            var selectionWasActive = false
            if vertical {
                let points = [CGVector(dx: 0.5, dy: 0.5), CGVector(dx: 0.75, dy: 0.38), CGVector(dx: 0.3, dy: 0.62)]
                for point in points {
                    body.coordinate(withNormalizedOffset: point).press(forDuration: 1)
                    if action.waitForExistence(timeout: 3) { break }
                    selectionWasActive = selectionWasActive || highlight.exists
                }
            } else {
                openingWord(body).press(forDuration: 1)
                for _ in 0..<3 where !action.waitForExistence(timeout: 2) {
                    selectionWasActive = selectionWasActive || highlight.exists
                    let more = app.buttons.matching(NSPredicate(format: "label IN %@", ["Forward", "Next"])).firstMatch
                    if !more.exists { break }
                    more.tap()
                }
            }
            XCTAssertTrue(selectionWasActive || highlight.exists || action.exists,
                          "\(key) did not expose a real native selection action. \(app.debugDescription)")
            XCTAssertTrue(action.waitForExistence(timeout: 6), "\(key) native selection is missing Add Selection Note. \(app.debugDescription)")
            let actionLocation = "\(action.elementType) \(action.frame), hittable=\(action.isHittable)"
            tap(action)
            XCTAssertTrue(app.navigationBars["Selection Note"].firstMatch.waitForExistence(timeout: 10),
                          "\(key) selected action did not present its editor at \(actionLocation). \(app.debugDescription)")
            XCTAssertTrue(save.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertFalse(app.descendants(matching: .any)["selection-note-style"].firstMatch.exists)
            let multiline = app.textViews["Selection Note"].firstMatch
            return (multiline.exists ? multiline : app.textFields["Selection Note"].firstMatch, visibleText)
        }
        func storedMarks(_ url: URL) throws -> [Mark] {
            let snapshot = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: url))
            let book = try XCTUnwrap(snapshot.books.first { $0.title == title && $0.format == format })
            return book.highlights ?? []
        }
        func verticalNoteLink(_ mark: Mark) -> XCUIElement {
            let link = app.links.matching(NSPredicate(format: "label CONTAINS %@", mark.quote)).firstMatch
            XCTAssertTrue(link.waitForExistence(timeout: 45), app.debugDescription)
            return link
        }
        func openSavedNote(_ mark: Mark) throws -> String {
            let activate: () -> Void
            if vertical {
                let link = verticalNoteLink(mark)
                activate = { tap(link) }
            } else {
                let body = app.textViews.matching(NSPredicate(format: "value CONTAINS %@", marker)).firstMatch
                XCTAssertTrue(body.waitForExistence(timeout: 15), app.debugDescription)
                activate = { openingWord(body).tap() }
            }
            let sourcePosition = try XCTUnwrap(progress.value as? String)
            activate()
            XCTAssertTrue(save.waitForExistence(timeout: 8), "\(key) did not open the saved note from the source")
            XCTAssertTrue(app.descendants(matching: .any)["selection-note-style"].firstMatch.exists)
            XCTAssertTrue(app.staticTexts[mark.quote].firstMatch.exists)
            let multiline = app.textViews["Selection Note"].firstMatch
            let field = multiline.exists ? multiline : app.textFields["Selection Note"].firstMatch
            XCTAssertEqual(field.value as? String, mark.note)
            return sourcePosition
        }

        openBook()
        let editor = try openSelectedEditor().field
        let index = try requestShelfDirectory("selection-direct-\(key)").appendingPathComponent("library.json")
        XCTAssertEqual(try storedMarks(index), [])
        XCTAssertFalse(save.isEnabled)
        tap(editor)
        editor.typeText("   ")
        XCTAssertFalse(save.isEnabled)
        tap(cancel)
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(try storedMarks(index), [])

        let selected = try openSelectedEditor()
        let draft = selected.field
        tap(draft)
        draft.typeText("Direct range note")
        let backup = index.deletingLastPathComponent().appendingPathComponent("direct-note-test-backup.json")
        try files.moveItem(at: index, to: backup)
        var blocked = true
        defer {
            if blocked {
                try? files.removeItem(at: index)
                try? files.moveItem(at: backup, to: index)
            }
        }
        try files.createDirectory(at: index, withIntermediateDirectories: false)
        try Data([1]).write(to: index.appendingPathComponent("blocker"))
        tap(save)
        XCTAssertTrue(app.staticTexts["Could not save the annotation."].firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(draft.value as? String, "Direct range note")
        XCTAssertEqual(try storedMarks(backup), [])
        try files.removeItem(at: index)
        try files.moveItem(at: backup, to: index)
        blocked = false

        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), app.debugDescription)
        let initial = try storedMarks(index)
        XCTAssertEqual(initial.count, 1)
        let mark = try XCTUnwrap(initial.first)
        XCTAssertEqual(mark.note, "Direct range note")
        XCTAssertEqual(mark.noteOnly, true)
        XCTAssertNil(mark.style)
        XCTAssertEqual(mark.chapter, 0)
        XCTAssertTrue(selected.visibleText.contains(mark.quote) && !mark.quote.isEmpty,
                      "Unexpected selected quotation: \(mark.quote)")

        app.terminate()
        openBook()
        let readerPosition = try openSavedNote(mark)
        tap(cancel)
        XCTAssertTrue(save.waitForNonExistence(timeout: 10))
        XCTAssertEqual(progress.value as? String, readerPosition)
        XCTAssertEqual(try storedMarks(index), [mark])
        print("APPLE_MULTILINGUAL_INLINE_SELECTION_NOTE_PASS \(key)")
        if vertical {
            verticalNoteLink(mark).doubleTap()
            XCTAssertFalse(save.waitForExistence(timeout: 2), "A double tap opened the saved note")
            XCTAssertEqual(progress.value as? String, readerPosition)
            app.terminate()
            openBook()
            verticalNoteLink(mark).press(forDuration: 1)
            XCTAssertTrue(app.buttons["Highlight Selection"].firstMatch.waitForExistence(timeout: 8),
                          "A long press could not select the saved note's original text")
            XCTAssertFalse(save.exists)
            app.terminate()
            openBook()
            print("APPLE_MULTILINGUAL_INLINE_SELECTION_GESTURES_PASS vertical")
        }
        openAnnotations()
        let quote = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", mark.quote)).firstMatch
        XCTAssertTrue(quote.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(quote.value as? String, "No Highlight")
        XCTAssertEqual(try storedMarks(index), [mark])
        print("APPLE_MULTILINGUAL_DIRECT_SELECTION_NOTE_PASS \(key)")

        if key == "txt" {
            tap(app.buttons["Done"].firstMatch)
            _ = try openSavedNote(mark)
            tap(app.descendants(matching: .any)["selection-note-style"].firstMatch)
            tap(app.buttons["Mint"].firstMatch)
            tap(save)
            XCTAssertTrue(save.waitForNonExistence(timeout: 10))
            var painted = mark
            painted.style = "mint"
            painted.noteOnly = nil
            XCTAssertEqual(try storedMarks(index), [painted])
            _ = try openSavedNote(painted)
            tap(cancel)
            XCTAssertTrue(save.waitForNonExistence(timeout: 10))
            let existing = try openSelectedEditor().field
            XCTAssertEqual(existing.value as? String, mark.note)
            tap(existing)
            let addition = " updated"
            existing.typeText(addition)
            let editedNote = try XCTUnwrap(existing.value as? String)
            XCTAssertTrue(editedNote.contains(addition))
            XCTAssertEqual(editedNote.replacingOccurrences(of: addition, with: ""), mark.note)
            tap(save)
            XCTAssertTrue(save.waitForNonExistence(timeout: 10))
            var expected = painted
            expected.note = editedNote.trimmingCharacters(in: .whitespacesAndNewlines)
            XCTAssertEqual(try storedMarks(index), [expected])
            print("APPLE_MULTILINGUAL_DIRECT_SELECTION_NOTE_EXISTING_PASS txt")
        }
    }

    private func verifySelectionNoteRetry(title: String, format: String) throws {
        continueAfterFailure = false
        struct Highlight: Decodable, Equatable {
            let id: UUID
            let chapter: Int
            let offset: Int
            let quote: String
            var note: String?
            var style: String?
            var noteOnly: Bool?
        }
        struct Snapshot: Decodable {
            struct Book: Decodable {
                let format: String
                let highlights: [Highlight]
            }
            let books: [Book]
        }
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO", "-mobileReaderLayout", "单页"]
        let files = FileManager.default
        let save = app.buttons["Save Selection Note"].firstMatch

        func tap(_ item: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(item.waitForExistence(timeout: 12), app.debugDescription, file: file, line: line)
            if item.isHittable { item.tap() }
            else { item.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        }
        func openNote(painted: Bool = true) -> XCUIElement {
            app.launch()
            tap(app.buttons["Library"].firstMatch)
            let match = NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", title, format)
            tap(app.buttons.matching(match).firstMatch)
            XCTAssertTrue(app.buttons["Reading Progress"].firstMatch.waitForExistence(timeout: 15))
            let annotations = app.buttons["Annotations"].firstMatch
            if !annotations.exists { tap(app.buttons["Reading Tools"].firstMatch) }
            tap(annotations)
            let quote = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Chapter")).firstMatch
            XCTAssertTrue(quote.waitForExistence(timeout: 10), app.debugDescription)
            let filter = app.buttons["annotation-type-filter"].firstMatch
            tap(filter)
            tap(app.buttons["Highlights"].firstMatch)
            if painted {
                XCTAssertTrue(quote.waitForExistence(timeout: 8), app.debugDescription)
            } else {
                XCTAssertTrue(app.staticTexts["No matching annotations"].firstMatch.waitForExistence(timeout: 8))
                XCTAssertFalse(quote.exists)
            }
            tap(filter)
            tap(app.buttons["Note"].firstMatch)
            XCTAssertTrue(quote.waitForExistence(timeout: 8))
            tap(app.buttons["Edit Note"].firstMatch)
            XCTAssertTrue(save.waitForExistence(timeout: 10), app.debugDescription)
            let multiline = app.textViews["Selection Note"].firstMatch
            if multiline.exists { return multiline }
            let field = app.textFields["Selection Note"].firstMatch
            return field.exists ? field : app.textViews.firstMatch
        }
        func highlight(at url: URL) throws -> Highlight {
            let snapshot = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: url))
            let book = try XCTUnwrap(snapshot.books.first { $0.format == format })
            XCTAssertEqual(book.highlights.count, 1)
            return try XCTUnwrap(book.highlights.first)
        }

        let editor = openNote()
        let index = try requestShelfDirectory("selection-\(format.lowercased())").appendingPathComponent("library.json")
        let backup = index.deletingLastPathComponent().appendingPathComponent("selection-note-test-backup.json")
        let original = try highlight(at: index)
        XCTAssertEqual(original.note, "Original \(format) note")
        XCTAssertTrue(editor.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(editor.value as? String, original.note)
        tap(editor)
        editor.typeText("X")
        let draft = try XCTUnwrap(editor.value as? String)
        XCTAssertTrue(draft.contains("X"))

        try files.moveItem(at: index, to: backup)
        var blocked = true
        defer {
            if blocked {
                try? files.removeItem(at: index)
                try? files.moveItem(at: backup, to: index)
            }
        }
        try files.createDirectory(at: index, withIntermediateDirectories: false)
        try Data([1]).write(to: index.appendingPathComponent("blocker"))
        tap(save)
        let error = app.staticTexts["Could not save the annotation."].firstMatch
        let showedError = error.waitForExistence(timeout: 8)
        let keptEditor = save.exists
        let retainedDraft = keptEditor ? editor.value as? String : nil
        let storedAfterFailure = try highlight(at: backup)

        try files.removeItem(at: index)
        try files.moveItem(at: backup, to: index)
        blocked = false
        XCTAssertTrue(keptEditor, "Failed \(format) note save dismissed the editor and lost its draft")
        XCTAssertTrue(showedError, "Missing inline \(format) note save failure. \(app.debugDescription)")
        XCTAssertEqual(retainedDraft, draft)
        XCTAssertEqual(storedAfterFailure, original)

        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), app.debugDescription)
        var expected = original
        expected.note = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(try highlight(at: index), expected)

        app.terminate()
        let reopened = openNote()
        XCTAssertEqual(reopened.value as? String, expected.note)
        print("APPLE_MULTILINGUAL_SELECTION_NOTE_RETRY_PASS \(format)")

        func chooseStyle(_ label: String) {
            tap(app.descendants(matching: .any).matching(identifier: "selection-note-style").firstMatch)
            tap(app.buttons[label].firstMatch)
            tap(save)
            XCTAssertTrue(save.waitForNonExistence(timeout: 10), app.debugDescription)
        }
        chooseStyle("No Highlight")
        expected.noteOnly = true
        XCTAssertEqual(try highlight(at: index), expected)

        app.terminate()
        let noteOnly = openNote(painted: false)
        XCTAssertEqual(noteOnly.value as? String, expected.note)
        chooseStyle("Mint")
        expected.noteOnly = nil
        expected.style = "mint"
        XCTAssertEqual(try highlight(at: index), expected)
        print("APPLE_MULTILINGUAL_SELECTION_NOTE_CLEAR_PASS \(format)")
    }

    private func checkShelfGrid(accessibilitySize: Bool) {
        continueAfterFailure = false
        let app = XCUIApplication()
        // Keep repeated accessibility snapshots from triggering the iOS 18.1 XCTest logging crash.
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        let themes = ["暖纸书房", "清透浅色", "墨色夜读"]
        let requested = ProcessInfo.processInfo.environment["SEAREADER_TEST_SHELF_THEME"]
        let check = ProcessInfo.processInfo.environment["SEAREADER_TEST_SHELF_CHECK"]
        XCTAssertTrue(requested.map(themes.contains) ?? true)
        for theme in themes where requested == nil || requested == theme {
            app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO", "-libraryTheme", theme]
            if check == "grid" { app.launchArguments += ["-mobileLibraryRows", "NO"] }
            app.launch()
            let shelf = app.buttons["书库"].firstMatch
            XCTAssertTrue(shelf.waitForExistence(timeout: 15), app.debugDescription)
            shelf.tap()
            let phone = app.frame.width < 600
            if accessibilitySize && phone {
                let title = app.navigationBars.staticTexts["书库"].firstMatch
                XCTAssertTrue(title.waitForExistence(timeout: 10), app.debugDescription)
                XCTAssertTrue(app.frame.contains(title.frame))
            }
            let cards = app.buttons.matching(NSPredicate(
                format: "label ENDSWITH %@ OR label ENDSWITH %@ OR label CONTAINS %@ OR label CONTAINS %@",
                "TXT", "EPUB", "TXT、", "EPUB、"))
            XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 15), app.debugDescription)
            if check == "list" && cards.firstMatch.frame.width > app.frame.width * 0.75 {
                let display = app.buttons["书库显示"].firstMatch
                display.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                let covers = app.buttons["封面"].firstMatch
                XCTAssertTrue(covers.waitForExistence(timeout: 10))
                covers.tap()
                let grid = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    cards.firstMatch.frame.width < app.frame.width * 0.75
                }, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [grid], timeout: 10), .completed)
            }
            let visible = cards.allElementsBoundByIndex.map(\.frame).filter { $0.width > 0 && app.frame.intersects($0) }
            guard let top = visible.map(\.minY).min() else {
                XCTFail("No visible book cards for \(theme)")
                return
            }
            let firstRow = visible.filter { abs($0.minY - top) < 3 }.sorted { $0.minX < $1.minX }
            if phone {
                XCTAssertEqual(firstRow.count, accessibilitySize || theme == "清透浅色" ? 2 : 3)
            } else {
                XCTAssertGreaterThanOrEqual(firstRow.count, accessibilitySize ? 3 : 4)
            }
            for (left, right) in zip(firstRow, firstRow.dropFirst()) {
                XCTAssertLessThanOrEqual(left.maxX, right.minX)
            }
            let toolNames = ["书库显示", "导入文件"]
            let tools = toolNames.map { app.buttons[$0].firstMatch }
            for (name, control) in zip(toolNames, tools) {
                XCTAssertTrue(control.exists && control.isEnabled, "\(name) \(theme): \(control.debugDescription)")
                XCTAssertTrue(app.frame.contains(control.frame), "\(name) is outside the shelf window")
                XCTAssertGreaterThanOrEqual(control.frame.width, 44, "\(control.label) width in \(theme)")
            }
            let format = app.buttons["library-format-filter"].firstMatch
            let shelfPicker = app.buttons["library-shelf-filter"].firstMatch
            let hasSidebar = !phone && !accessibilitySize
            let sidebarToggle = app.buttons["library-sidebar-toggle"].firstMatch
            XCTAssertEqual(sidebarToggle.exists, hasSidebar)
            if hasSidebar {
                XCTAssertEqual(sidebarToggle.label, "隐藏书架侧栏")
                XCTAssertGreaterThanOrEqual(sidebarToggle.frame.width, 44)
                XCTAssertFalse(shelfPicker.exists)
            }
            let filters = hasSidebar ? [format] : [shelfPicker, format]
            for control in filters {
                XCTAssertTrue(control.exists && control.isEnabled, "\(theme): \(control.debugDescription)")
                XCTAssertTrue(app.frame.contains(control.frame))
                XCTAssertGreaterThanOrEqual(control.frame.width, 44, "\(control.label) in \(theme): \(control.frame)")
                XCTAssertFalse(tools.contains { $0.frame.intersects(control.frame) })
            }
            if !hasSidebar { XCTAssertFalse(shelfPicker.frame.intersects(format.frame)) }
            XCTAssertFalse(tools[0].frame.intersects(tools[1].frame))
            if phone && accessibilitySize {
                for control in tools + filters {
                    XCTAssertEqual(control.frame.height, 44, accuracy: 0.01, control.label)
                }
            }
            let displayFrame = tools[0].frame
            let displayButton = app.coordinate(withNormalizedOffset: .zero).withOffset(
                CGVector(dx: displayFrame.midX - app.frame.minX, dy: displayFrame.midY - app.frame.minY)
            )
            func tapTool(_ control: XCUIElement) {
                if control.isHittable { control.tap() }
                else {
                    // On iOS 18 the named accessibility element can wrap the menu's actual button.
                    control.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                }
            }
            if theme == "暖纸书房" && check != "list" {
                let anchor = cards.firstMatch.label
                tapTool(tools[1])
                let cancel = app.buttons.matching(NSPredicate(
                    format: "label IN %@", ["取消", "Cancel"])).firstMatch
                XCTAssertTrue(cancel.waitForExistence(timeout: 15), app.debugDescription)
                cancel.tap()
                let restored = cards.matching(NSPredicate(format: "label == %@", anchor)).firstMatch
                XCTAssertTrue(restored.waitForExistence(timeout: 15), app.debugDescription)
                XCTAssertTrue(app.frame.intersects(restored.frame))
                print("APPLE_MULTILINGUAL_SHELF_IMPORT_CANCEL \(accessibilitySize ? "large" : "standard")")
                if !hasSidebar {
                    tapTool(shelfPicker)
                    let favorites = app.buttons["收藏"].firstMatch
                    XCTAssertTrue(favorites.waitForExistence(timeout: 10))
                    favorites.tap()
                    XCTAssertTrue(app.navigationBars["收藏"].waitForExistence(timeout: 10))
                    tapTool(shelfPicker)
                    let allBooks = app.buttons["全部书籍"].firstMatch
                    XCTAssertTrue(allBooks.waitForExistence(timeout: 10))
                    allBooks.tap()
                    XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 15))
                }
                tapTool(format)
                let txt = app.buttons["TXT"].firstMatch
                XCTAssertTrue(txt.waitForExistence(timeout: 10))
                txt.tap()
                let epubs = cards.matching(NSPredicate(format: "label CONTAINS %@", "EPUB"))
                let removedEPUBs = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !epubs.firstMatch.exists },
                                                           object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [removedEPUBs], timeout: 10), .completed)
                XCTAssertTrue(cards.firstMatch.exists)
                tapTool(format)
                let allFormats = app.buttons["全部格式"].firstMatch
                XCTAssertTrue(allFormats.waitForExistence(timeout: 10))
                allFormats.tap()
                XCTAssertTrue(epubs.firstMatch.waitForExistence(timeout: 10))
                print("APPLE_MULTILINGUAL_SHELF_FILTERS_PASS \(accessibilitySize ? "large" : "standard")")
            }
            let detail = firstRow.map { String(format: "%.1f", $0.width) }.joined(separator: ",")
            if check != "list" && ProcessInfo.processInfo.environment["SEAREADER_CAPTURE_SHELF"] == "1" {
                let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                attachment.name = "Shelf-\(theme)"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
            let bookMenus = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "》的操作"))
            func verifyBookMenu(_ bookMenu: XCUIElement) {
                XCTAssertTrue(bookMenu.exists && bookMenu.isEnabled)
                // The phone grid can report a nominal 44 pt frame at a fractional origin.
                XCTAssertGreaterThanOrEqual(bookMenu.frame.width, 44 - 0.01)
                XCTAssertGreaterThanOrEqual(bookMenu.frame.height, 44 - 0.01)
                tapTool(bookMenu)
                let edit = app.buttons["编辑书籍信息"].firstMatch
                XCTAssertTrue(edit.waitForExistence(timeout: 10), app.debugDescription)
                tapTool(edit)
                let cancel = app.buttons["取消"].firstMatch
                XCTAssertTrue(cancel.waitForExistence(timeout: 10), app.debugDescription)
                cancel.tap()
                XCTAssertTrue(cancel.waitForNonExistence(timeout: 10))
            }
            var testedBookMenu: String?
            if theme == "暖纸书房" {
                let bookMenu = bookMenus.firstMatch
                if check != "grid" { testedBookMenu = bookMenu.label }
                if check != "list" {
                    verifyBookMenu(bookMenu)
                    print("APPLE_MULTILINGUAL_SHELF_BOOK_MENU \(accessibilitySize ? "large" : "standard")")
                }
            }
            let anchor = cards.firstMatch.label
            // Use the verified screen coordinate to avoid a hit-test query on the SwiftUI menu wrapper.
            displayButton.tap()
            let menu = app.descendants(matching: .any).matching(
                NSPredicate(format: "label IN %@", ["布局", "封面", "列表"])).firstMatch
            XCTAssertTrue(menu.waitForExistence(timeout: 10), app.debugDescription)
            if let testedBookMenu {
                let firstBook = cards.matching(NSPredicate(format: "label == %@", anchor)).firstMatch
                func selectLayout(_ label: String) {
                    let item = app.descendants(matching: .any).matching(
                        NSPredicate(format: "label == %@", label)).firstMatch
                    XCTAssertTrue(item.waitForExistence(timeout: 10), app.debugDescription)
                    tapTool(item)
                }
                func waitForCardWidth(_ matches: @escaping (CGFloat) -> Bool) {
                    let size = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                        firstBook.exists && matches(firstBook.frame.width)
                    }, object: nil)
                    XCTAssertEqual(XCTWaiter.wait(for: [size], timeout: 10), .completed)
                }
                selectLayout("列表")
                let minimumRowWidth = firstRow.last!.maxX - firstRow[0].minX - 8
                waitForCardWidth { $0 >= minimumRowWidth }
                XCTAssertEqual(cards.firstMatch.label, anchor)
                let listBookMenu = bookMenus.matching(NSPredicate(format: "label == %@", testedBookMenu)).firstMatch
                verifyBookMenu(listBookMenu)
                func chooseFavoriteAction(_ action: String) {
                    tapTool(listBookMenu)
                    let item = app.buttons[action].firstMatch
                    XCTAssertTrue(item.waitForExistence(timeout: 10), app.debugDescription)
                    tapTool(item)
                    XCTAssertTrue(item.waitForNonExistence(timeout: 10))
                }
                chooseFavoriteAction("加入收藏")
                chooseFavoriteAction("移出收藏")
                tapTool(listBookMenu)
                let addFavorite = app.buttons["加入收藏"].firstMatch
                XCTAssertTrue(addFavorite.waitForExistence(timeout: 10), app.debugDescription)
                // Open and cancel the editor to dismiss the menu reproducibly at either text size.
                let edit = app.buttons["编辑书籍信息"].firstMatch
                tapTool(edit)
                let cancel = app.buttons["取消"].firstMatch
                XCTAssertTrue(cancel.waitForExistence(timeout: 10))
                cancel.tap()
                XCTAssertTrue(cancel.waitForNonExistence(timeout: 10))
                print("APPLE_MULTILINGUAL_SHELF_LIST_FAVORITE \(accessibilitySize ? "large" : "standard")")
                XCTAssertEqual(cards.firstMatch.label, anchor)
                displayButton.tap()
                selectLayout("封面")
                waitForCardWidth { abs($0 - firstRow[0].width) < 1 }
                XCTAssertEqual(cards.firstMatch.label, anchor)
                print("APPLE_MULTILINGUAL_SHELF_LIST_MENU \(accessibilitySize ? "large" : "standard")")
            }
            print("APPLE_MULTILINGUAL_SHELF_GRID \(accessibilitySize ? "large" : "standard") \(theme) \(firstRow.count) \(detail)")
            app.terminate()
        }
    }

    func testEPUBStudyCardsAcrossLayouts() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO",
                               "-mobileReaderLayout", "单页"]
        let progress = app.buttons["阅读进度"].firstMatch
        func tap(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
            let button = app.buttons[label].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 15), app.debugDescription, file: file, line: line)
            button.tap()
        }
        func expect(_ marker: String, file: StaticString = #filePath, line: UInt = #line) {
            let text = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", marker)).firstMatch
            XCTAssertTrue(text.waitForExistence(timeout: 10), app.debugDescription, file: file, line: line)
        }
        func waitForPage(_ page: Int, file: StaticString = #filePath, line: UInt = #line) {
            let test = NSPredicate { _, _ in (progress.value as? String ?? "").hasPrefix("第 \(page) 页，共 ") }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: test, object: nil)], timeout: 20),
                           .completed, app.debugDescription, file: file, line: line)
        }

        func openBook(_ layout: String, cold: Bool) {
            if cold {
                app.launch()
                tap("书库")
                #if targetEnvironment(simulator)
                // On relaunch XCTest can drop the first modifier-down event and deliver a plain L.
                // Attach the simulated keyboard at the shelf without sending any shortcut.
                if UIDevice.current.userInterfaceIdiom == .pad {
                    app.typeKey(XCUIKeyboardKey.command.rawValue, modifierFlags: [])
                }
                #endif
            }
            let book = app.buttons.matching(NSPredicate(format: "label CONTAINS %@",
                                                         "Harbor Notes (\(layout))")).firstMatch
            XCTAssertTrue(book.waitForExistence(timeout: 15), app.debugDescription)
            book.tap()
        }
        func stopReader() {
            app.terminate()
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        }
        let layouts = ["vertical", "fixed"]
        // Switch books through the shelf, then cold-launch each book for the touch and search checks.
        for (index, layout) in layouts.enumerated() {
            openBook(layout, cold: index == 0)
            waitForPage(1)
            if !app.buttons["标注"].firstMatch.exists { tap("阅读工具") }
            tap("标注")
            tap("学习卡片")
            expect("第 1 张，共 3 张")
            expect("Tide Ledger")
            tap("显示释义")
            expect("A daily record of the tides.")
            expect("Kept at the harbor.")
            tap("下一张")
            expect("第 2 张，共 3 张")
            expect("Harbor Register")
            tap("下一张")
            expect("第 3 张，共 3 张")
            expect("Sounding")
            tap("显示释义")
            expect("A measurement of water depth.")
            tap("上一张")
            expect("Harbor Register")
            tap("前往原文")
            waitForPage(2)
            tap("返回原位")
            waitForPage(1)
            let search = app.textFields["搜索术语或释义"].firstMatch
            if UIDevice.current.userInterfaceIdiom == .pad {
                if layout == "fixed" {
                    // The progress label can change before the new WebKit page has rendered.
                    expect("Harbor ledger marker EPUB 1.")
                }
                let glossaryButton = app.buttons["术语表"].firstMatch
                XCTAssertTrue(glossaryButton.waitForExistence(timeout: 10) && glossaryButton.isHittable)
                app.typeKey("l", modifierFlags: .command)
                XCTAssertTrue(search.waitForExistence(timeout: 10), app.debugDescription)
                app.typeKey("l", modifierFlags: .command)
                XCTAssertTrue(search.waitForNonExistence(timeout: 10))
                waitForPage(1)
                app.typeKey("l", modifierFlags: .command)
                XCTAssertTrue(search.waitForExistence(timeout: 10), app.debugDescription)
                tap("关闭")
                XCTAssertTrue(search.waitForNonExistence(timeout: 10))
                waitForPage(1)
                print("APPLE_MULTILINGUAL_GLOSSARY_KEY_PASS \(layout)")
            }
            tap("返回")
            XCTAssertTrue(progress.waitForNonExistence(timeout: 10), app.debugDescription)
            print("APPLE_MULTILINGUAL_STUDY_CARDS_PASS mobile-epub-glossary-\(layout).epub")
        }
        stopReader()
        var coldKeyboardLayouts: [String] = []
        for layout in layouts {
            openBook(layout, cold: true)
            waitForPage(1)
            let search = app.textFields["搜索术语或释义"].firstMatch
            if UIDevice.current.userInterfaceIdiom == .pad {
                let button = app.buttons["术语表"].firstMatch
                XCTAssertTrue(button.waitForExistence(timeout: 10) && button.isHittable)
                XCTAssertFalse(search.exists)
                app.typeKey("l", modifierFlags: .command)
                if search.waitForExistence(timeout: 10) {
                    coldKeyboardLayouts.append(layout)
                    tap("关闭")
                    XCTAssertTrue(search.waitForNonExistence(timeout: 10))
                    app.typeKey("l", modifierFlags: [])
                    XCTAssertFalse(search.waitForExistence(timeout: 1), "A plain L opened the glossary")
                    print("APPLE_MULTILINGUAL_GLOSSARY_COLD_KEY_PASS \(layout)")
                } else {
                    print("APPLE_GLOSSARY_COLD_KEY_MISSING \(layout)")
                }
                tap("术语表")
            } else {
                if !app.buttons["目录"].firstMatch.exists { tap("阅读工具") }
                tap("目录")
                tap("术语表")
            }
            XCTAssertTrue(search.waitForExistence(timeout: 10), app.debugDescription)
            search.tap()
            search.typeText("NoHit123")
            expect("没有匹配的术语")
            XCTAssertEqual(app.buttons.matching(identifier: "前往原文").count, 0)
            tap("清除搜索")
            XCTAssertTrue(app.buttons["清除搜索"].firstMatch.waitForNonExistence(timeout: 10))
            expect("Tide Ledger")
            XCTAssertEqual(app.buttons.matching(identifier: "前往原文").count, 3)
            search.tap()
            let query = layout == "vertical" ? "harbor   register" : "measurement   of"
            search.typeText(query)
            XCTAssertEqual(search.value as? String, query)
            search.typeText("\n")
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10))
            expect(layout == "vertical" ? "Harbor Register" : "Sounding")
            XCTAssertFalse(app.staticTexts["Tide Ledger"].exists)
            XCTAssertEqual(app.buttons.matching(identifier: "前往原文").count, 1)
            tap("前往原文")
            waitForPage(2)
            if layout == "fixed" {
                let index = try requestShelfDirectory("files").appendingPathComponent("library.json")
                let shelf = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: index)) as? [String: Any])
                let books = try XCTUnwrap(shelf["books"] as? [[String: Any]])
                let book = try XCTUnwrap(books.first { $0["title"] as? String == "Harbor Notes (fixed)" })
                let position = try XCTUnwrap(book["sourcePosition"] as? [String: Any])
                XCTAssertEqual(position["chapter"] as? Int, 1)
                XCTAssertEqual(position["fixedFragment"] as? String, "sounding")
            }
            tap("返回原位")
            waitForPage(1)
            print("APPLE_MULTILINGUAL_GLOSSARY_BROWSE_PASS \(layout)")
            stopReader()
        }
        if UIDevice.current.userInterfaceIdiom == .pad {
            // Collect touch results for both books even when a keyboard assertion fails.
            XCTAssertEqual(coldKeyboardLayouts, layouts, "The first shortcut must open each glossary after relaunch")
        }
    }

    func testHomeArrivalExpiryAcrossColdLaunches() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO"]
        app.launch()
        XCTAssertTrue(app.buttons["home-open-library"].firstMatch.waitForExistence(timeout: 15), app.debugDescription)
        let index = try requestShelfDirectory("files").appendingPathComponent("library.json")
        app.terminate()
        XCTAssertEqual(app.state, .notRunning)

        typealias JSON = [String: Any]
        func readShelf() throws -> JSON {
            try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: index)) as? JSON)
        }
        var shelf = try readShelf()
        var books = try XCTUnwrap(shelf["books"] as? [JSON])
        XCTAssertEqual(books.compactMap { $0["title"] as? String }, ["en", "ko"])
        XCTAssertEqual(books.count, 2)
        let added = "Zulu Dock"
        let recent = "Atlas Pier"
        let deadlineBadge = "Added Today"
        func card(_ title: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", title, "TXT")).firstMatch
        }
        let fresh = card(added)
        let other = card(recent)
        var observation = ""
        func showsArrival(_ pinned: Bool) -> Bool {
            guard app.state == .runningForeground, fresh.exists, other.exists,
                  let first = try? fresh.snapshot(), let second = try? other.snapshot() else { return false }
            let a = first.frame, b = second.frame
            observation = "\(first.label) \(a), \(second.label) \(b)"
            guard !a.isEmpty, !b.isEmpty, app.frame.intersects(a), app.frame.intersects(b),
                  !second.label.contains(deadlineBadge), first.label.contains(deadlineBadge) == pinned else { return false }
            // Compare rendered grid positions, independent of accessibility traversal order.
            let sharesRow = a.maxY > b.minY && b.maxY > a.minY
            return sharesRow ? (pinned ? a.maxX <= b.minX : b.maxX <= a.minX)
                             : (pinned ? a.maxY <= b.minY : b.maxY <= a.minY)
        }
        func waitForArrival(_ pinned: Bool, timeout: TimeInterval = 15) -> Bool {
            let check = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in showsArrival(pinned) }, object: nil)
            return XCTWaiter.wait(for: [check], timeout: timeout) == .completed
        }

        // Start the short deadline only after XCTest has installed and warmed up the real app.
        // Only slow startup can re-arm the fixture. Never retry a missed foreground expiry.
        for window: TimeInterval in [36, 90] {
            let deadline = Date.now.addingTimeInterval(window)
            let imported = deadline.timeIntervalSinceReferenceDate - 86_400
            books[0]["title"] = added
            books[0]["imported"] = imported
            books[0]["hiddenFromContinue"] = true
            books[1]["title"] = recent
            books[1]["imported"] = imported - 86_400
            books[1]["opened"] = imported + 80_000
            books[1]["hiddenFromContinue"] = true
            shelf["books"] = books
            try JSONSerialization.data(withJSONObject: shelf).write(to: index, options: .atomic)

            var observations: [String] = []
            for _ in 0..<2 {
                app.launch()
                let ready = waitForArrival(true, timeout: min(15, max(1, deadline.timeIntervalSinceNow)))
                if deadline.timeIntervalSinceNow < 9 { break }
                XCTAssertTrue(ready, "New book is not labeled and pinned. \(observation) \(app.debugDescription)")
                observations.append("\(deadline.timeIntervalSinceNow)s remaining \(observation)")
                if observations.count == 1 {
                    app.terminate()
                    XCTAssertEqual(app.state, .notRunning)
                }
            }
            if observations.count != 2 {
                app.terminate()
                XCTAssertEqual(app.state, .notRunning)
                print("APPLE_MULTILINGUAL_ARRIVAL_SETUP_TIMEOUT window=\(window)")
                continue
            }
            print("APPLE_MULTILINGUAL_ARRIVAL_PASS pinned \(observations[0])")
            print("APPLE_MULTILINGUAL_ARRIVAL_PASS cold-pinned \(observations[1])")

            // No foreground/background transitions, gestures, refreshes or clock overrides here.
            RunLoop.current.run(until: deadline.addingTimeInterval(-4))
            XCTAssertTrue(showsArrival(true), "Shelf changed before the deadline. \(observation)")
            RunLoop.current.run(until: deadline)
            XCTAssertTrue(waitForArrival(false), "Badge or pin survived automatic expiry. \(observation)")
            print("APPLE_MULTILINGUAL_ARRIVAL_PASS foreground-expired \(Date.now.timeIntervalSince(deadline))s \(observation)")
            app.terminate()
            XCTAssertEqual(app.state, .notRunning)
            app.launch()
            XCTAssertTrue(waitForArrival(false), "Expired badge or pin returned after a cold launch. \(observation)")
            let saved = try XCTUnwrap(readShelf()["books"] as? [JSON])
            let arrival = try XCTUnwrap(saved.first { $0["title"] as? String == added })
            XCTAssertEqual(try XCTUnwrap(arrival["imported"] as? Double), imported, accuracy: 0.001)
            print("APPLE_MULTILINGUAL_ARRIVAL_PASS cold-expired \(observation)")
            return
        }
        XCTFail("Two cold launches did not fit in the extended arrival window")
    }

    func testRestartActiveReread() throws {
        struct Round: Decodable { let id: UUID; let started: Double; let finished: Double? }
        struct Book: Decodable { let location: Int?; let readingPageCount: Int?; let rereads: [Round]? }
        struct Shelf: Decodable { let books: [Book] }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO", "-mobileReaderLayout", "单页"]
        app.launch()
        defer { app.terminate() }
        let index = try requestShelfDirectory("files").appendingPathComponent("library.json")
        func book() throws -> Book {
            try XCTUnwrap(JSONDecoder().decode(Shelf.self, from: Data(contentsOf: index)).books.first)
        }
        func tap(_ name: String, line: UInt = #line) {
            let button = app.buttons[name].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 12) && button.isEnabled, name, line: line)
            button.tap()
        }
        func shelf(_ name: String) {
            tap("书库")
            tap("《Resume Volume 1》的操作")
            tap(name)
        }
        func tools() {
            if !app.buttons["更多"].firstMatch.exists { tap("阅读工具") }
        }
        func page(_ number: Int, line: UInt = #line) throws {
            let progress = app.buttons["阅读进度"].firstMatch
            let predicate = NSPredicate(format: "value BEGINSWITH %@", "第 \(number) 页")
            let visible = XCTNSPredicateExpectation(predicate: predicate, object: progress)
            XCTAssertEqual(XCTWaiter.wait(for: [visible], timeout: 15), .completed, progress.debugDescription, line: line)
            let saved = try book()
            XCTAssertEqual(saved.location, number - 1, line: line)
            XCTAssertEqual(saved.readingPageCount, 2, line: line)
        }
        func round() throws -> Round {
            let rows = try XCTUnwrap(book().rereads)
            XCTAssertEqual(rows.count, 1)
            XCTAssertNil(rows.first?.finished)
            return try XCTUnwrap(rows.first)
        }
        shelf("从头重读")
        try page(1)
        let original = try round()
        tools()
        tap("下一页")
        try page(2)
        tools()
        tap("更多")
        tap("重新开始本轮")
        try page(1)
        let reader = try round()
        XCTAssertEqual(original.id, reader.id)
        XCTAssertGreaterThan(reader.started, original.started)
        tools()
        tap("下一页")
        try page(2)
        tap("返回")
        XCTAssertTrue(app.buttons["书库"].firstMatch.waitForExistence(timeout: 10))
        app.terminate()
        app.launch()
        shelf("重新开始本轮")
        try page(1)
        let library = try round()
        XCTAssertEqual(library.id, reader.id)
        XCTAssertGreaterThan(library.started, reader.started)
        tools()
        tap("更多")
        tap("取消本轮重读")
        try page(2)
        XCTAssertTrue(try book().rereads?.isEmpty == true)
        print("APPLE_REREAD_RESTART_PASS same round, reader, shelf, cancel")
    }

    func testHomeResumeCardsAndReturn() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO", "-mobileReaderLayout", "单页"]
        app.launch()
        let all = app.buttons["home-resume-all"].firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 15))
        let cards = app.buttons.matching(NSPredicate(format:
            "identifier BEGINSWITH %@ AND NOT (identifier BEGINSWITH %@) AND identifier != %@",
            "home-resume-", "home-resume-hide-", "home-resume-all"))
        XCTAssertEqual(cards.count, 3)
        let third = cards.matching(NSPredicate(format: "label BEGINSWITH %@", "Resume Volume 3")).firstMatch
        let first = cards.matching(NSPredicate(format: "label BEGINSWITH %@", "Resume Volume 1")).firstMatch
        XCTAssertTrue(first.exists)
        XCTAssertTrue(third.exists, cards.debugDescription)
        let centerY = first.frame.midY / app.frame.height
        let startX = (first.frame.maxX - 12) / app.frame.width
        let endX = (first.frame.minX + 12) / app.frame.width
        func thirdCardIsVisible() -> Bool {
            guard third.exists else { return false }
            let frame = third.frame
            let visible = frame.intersection(app.frame)
            return !visible.isNull && frame.width > 0 && visible.width >= frame.width * 0.75
        }
        for _ in 0..<3 where !thirdCardIsVisible() {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: startX, dy: centerY))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: endX, dy: centerY))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(thirdCardIsVisible(), cards.debugDescription)
        third.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.65)).tap()
        let progress = app.buttons["阅读进度"].firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 15), app.debugDescription)
        let onSecondPage = NSPredicate(format: "value BEGINSWITH %@", "第 2 页")
        let second = XCTNSPredicateExpectation(predicate: onSecondPage, object: progress)
        XCTAssertEqual(XCTWaiter.wait(for: [second], timeout: 15), .completed, progress.debugDescription)
        app.buttons["返回"].firstMatch.tap()
        let returned = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in thirdCardIsVisible() }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [returned], timeout: 15), .completed)
        all.tap()
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "continue-row-"))
        let fourth = rows.matching(NSPredicate(format: "label BEGINSWITH %@", "Resume Volume 4")).firstMatch
        XCTAssertTrue(fourth.waitForExistence(timeout: 15))
        XCTAssertTrue(fourth.label.contains("PDF") && fourth.label.contains("第 2 页，共 2 页"), fourth.label)
        fourth.tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: onSecondPage, object: progress)],
                                      timeout: 15), .completed)
        func showAll() {
            app.buttons["返回"].firstMatch.tap()
            XCTAssertTrue(all.waitForExistence(timeout: 15))
            all.tap()
            XCTAssertTrue(app.navigationBars["全部在读"].waitForExistence(timeout: 10))
        }
        func reveal(_ title: String, _ format: String) -> XCUIElement {
            let row = rows.matching(NSPredicate(format:
                "label BEGINSWITH %@ AND label CONTAINS %@", title, format)).firstMatch
            for _ in 0..<3 where !row.isHittable { app.collectionViews.firstMatch.swipeUp() }
            XCTAssertTrue(row.isHittable, app.debugDescription)
            return row
        }
        showAll()
        let unknown = reveal("ko", "TXT")
        XCTAssertFalse(unknown.label.contains("页"), unknown.label)
        let title = "Harbor Reading Log"
        let epub = reveal(title, "EPUB")
        XCTAssertTrue(epub.label.contains("SeaReader QA") && epub.label.contains("第 4 页"), epub.label)
        XCTAssertFalse(epub.label.contains("共"), epub.label)
        let txt = reveal(title, "TXT")
        XCTAssertTrue(txt.label.contains("SeaReader QA") && txt.label.contains("第 2 页，共 9 页"), txt.label)
        txt.tap()
        // Saved pages belong to the previous layout. Match the visible source after local pagination.
        let marker = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "[1-09]", "[1-09]")
        let target = app.textViews.matching(marker).firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(app.frame.intersects(target.frame))
        showAll()
        reveal(title, "EPUB").tap()
        XCTAssertTrue(progress.waitForExistence(timeout: 15))
        let secondChapter = NSPredicate(format: "value CONTAINS %@", "Chapter 2: The Lantern")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: secondChapter, object: progress)],
                                      timeout: 15), .completed, progress.debugDescription)
        app.buttons["返回"].firstMatch.tap()
        XCTAssertTrue(all.waitForExistence(timeout: 15))
        print("APPLE_MULTILINGUAL_HOME_RESUME_PASS")
    }

    func testReadingPageEdges() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        let facing = UIDevice.current.userInterfaceIdiom == .pad
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO",
                               "-readerBothEdgesAdvance", "NO", "-mobileReaderLayout", facing ? "双页" : "单页"]
        let progress = app.buttons["阅读进度"].firstMatch
        func tap(_ element: XCUIElement) {
            XCTAssertTrue(element.waitForExistence(timeout: 15), element.debugDescription)
            element.tap()
        }
        func waitForFolio(_ predicate: @escaping (String) -> Bool) -> String {
            let test = NSPredicate { _, _ in predicate(progress.value as? String ?? "") }
            let ready = XCTNSPredicateExpectation(predicate: test, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 20), .completed, app.debugDescription)
            return progress.value as? String ?? ""
        }
        func hasSettledPages(_ value: String) -> Bool {
            value.hasPrefix("第 ") && value.contains(" 页，共 ")
        }
        func openingText(_ marker: String) -> XCUIElementQuery {
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@",
                                                                 marker, marker))
        }
        func waitForOpening(_ marker: String) throws -> XCUIElement {
            let content = openingText(marker)
            func visibleText() -> XCUIElement? {
                content.allElementsBoundByIndex.first {
                    [.staticText, .textView].contains($0.elementType) && !$0.frame.isEmpty && app.frame.intersects($0.frame)
                }
            }
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                visibleText() != nil
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed, "Missing opening text: \(marker)")
            return try XCTUnwrap(visibleText())
        }
        for (name, title, marker, format, rightToLeft) in [
            ("ja-mixed-vertical-first", "港の縦横日誌", "第二章の最初の行。", "EPUB", false),
            ("ja-mixed-default", "港の章方向日誌", "第二章の最初の行。", "EPUB", true),
            ("ja-vertical-lr-ltr", "港の縦書き日誌 (vertical-lr)", "日本語の読み始め。", "EPUB", false),
            ("ja-vertical-rl-ltr", "港の縦書き日誌 (vertical-rl)", "日本語の読み始め。", "EPUB", false),
            ("ja-vertical", "港の縦書き日誌", "日本語の読み始め。", "EPUB", true),
            ("ar-rtl", "يوميات الميناء", "فاتحة الميناء الهادئ.", "EPUB", true),
            ("en", "en", "English opening marker.", "TXT", false)
        ] {
            app.launch()
            tap(app.buttons["书库"].firstMatch)
            let predicate = "label CONTAINS %@ AND label CONTAINS %@" +
                (name == "ja-vertical" ? " AND NOT (label CONTAINS '(vertical-')" : "")
            let book = app.buttons.matching(NSPredicate(format: predicate, title, format)).firstMatch
            for _ in 0..<7 where !book.isHittable { app.swipeUp() }
            tap(book)
            let cover = waitForFolio { $0.hasPrefix(facing ? "第 1–2 页，共 " : "第 1 页，共 ") }
            let mixed = name.hasPrefix("ja-mixed-")
            let y = app.frame.height * 0.52
            let edge = app.coordinate(withNormalizedOffset: .zero)
            let left = edge.withOffset(CGVector(dx: 12, dy: y))
            let right = edge.withOffset(CGVector(dx: app.frame.width - 12, dy: y))
            func swipeRoundTrip(rightward: Bool, start: String, next: String, opening: String) throws {
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: rightward ? 0.25 : 0.75, dy: 0.52))
                let to = app.coordinate(withNormalizedOffset: CGVector(dx: rightward ? 0.75 : 0.25, dy: 0.52))
                from.press(forDuration: 0.05, thenDragTo: to)
                _ = waitForFolio { $0 == next }
                to.press(forDuration: 0.05, thenDragTo: from)
                _ = waitForFolio { $0 == start }
                _ = try waitForOpening(opening)
            }
            let secondChapter = "第二章 夜の灯"
            let first: String
            if mixed {
                let firstChapterOpening = "日本語の読み始め。"
                let verticalFirst = !rightToLeft
                let firstOpening = try waitForOpening(firstChapterOpening)
                if facing {
                    XCTAssertEqual(firstOpening.frame.midX > app.frame.midX, verticalFirst)
                }
                let firstForward = verticalFirst ? left : right
                let firstBack = verticalFirst ? right : left
                firstForward.tap()
                let chapterNext = waitForFolio {
                    $0.hasPrefix(facing ? "第 3–4 页，共 " : "第 2 页，共 ")
                }
                firstBack.tap()
                _ = waitForFolio { $0 == cover }
                _ = try waitForOpening(firstChapterOpening)
                try swipeRoundTrip(rightward: verticalFirst, start: cover, next: chapterNext, opening: firstChapterOpening)
                print("APPLE_MULTILINGUAL_MIXED_FIRST_CHAPTER_PASS \(name) forward=\(chapterNext) back=\(cover)")
                tap(app.buttons["阅读工具"].firstMatch)
                tap(app.buttons["目录"].firstMatch)
                tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", secondChapter)).firstMatch)
                let closeDirectory = app.buttons["关闭目录"].firstMatch
                if closeDirectory.exists { closeDirectory.tap() }
                first = waitForFolio { hasSettledPages($0) && $0.contains(secondChapter) }
            } else {
                first = cover
            }
            let opening = try waitForOpening(marker)
            if mixed && facing {
                XCTAssertEqual(opening.frame.midX > app.frame.midX, rightToLeft)
            }

            let forward = rightToLeft ? left : right
            let back = rightToLeft ? right : left
            let word: XCUICoordinate
            switch name {
            case "ja-mixed-default", "ja-vertical", "ja-vertical-lr-ltr", "ja-vertical-rl-ltr":
                word = opening.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            case "ar-rtl":
                word = opening.coordinate(withNormalizedOffset: CGVector(dx: 0.87, dy: 0))
                    .withOffset(CGVector(dx: 0, dy: 12))
            default:
                word = opening.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 24, dy: 12))
            }
            // UIKit exposes horizontal selection actions as menu items on iOS 18.
            let highlight = app.descendants(matching: .any).matching(identifier: "高亮所选文字").firstMatch
            func activateSelection(at point: XCUICoordinate) {
                point.press(forDuration: 1)
                for _ in 0..<3 where !highlight.waitForExistence(timeout: 2) {
                    let more = app.buttons.matching(NSPredicate(format: "label IN %@",
                                                                ["Forward", "Next", "前进", "進む"])).firstMatch
                    if more.exists {
                        more.tap()
                    } else {
                        let actions = app.collectionViews.containing(.button, identifier: "查找选中文字").firstMatch
                        if actions.exists {
                            actions.swipeUp(velocity: .slow)
                        } else {
                            let visibleAction = app.menuItems.matching(NSPredicate(
                                format: "label IN %@", ["Copy", "拷贝", "コピー"]
                            )).firstMatch
                            guard visibleAction.isHittable else { break }
                            let start = visibleAction.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
                            let end = start.withOffset(CGVector(dx: 0, dy: -180))
                            start.press(forDuration: 0.05, thenDragTo: end)
                        }
                    }
                }
            }
            activateSelection(at: word)
            if mixed && facing && rightToLeft {
                // After closing the docked directory, the vertical accessibility frame can include clipped glyphs.
                for position in [0.25, 0.75] where !highlight.exists {
                    let visibleOpening = try waitForOpening(marker)
                    activateSelection(at: visibleOpening.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: position)))
                }
            }
            XCTAssertTrue(highlight.waitForExistence(timeout: 10), app.debugDescription)
            forward.tap()
            if highlight.exists { opening.tap() }
            XCTAssertTrue(highlight.waitForNonExistence(timeout: 8))
            let afterSelection = waitForFolio(hasSettledPages)
            XCTAssertEqual(afterSelection, first, "The edge tap turned the page during text selection")
            _ = try waitForOpening(marker)
            let filename = "\(name).\(format.lowercased())"
            print("APPLE_MULTILINGUAL_SELECTION_EDGE_PASS \(filename)")

            forward.tap()
            let second = waitForFolio { value in
                if mixed {
                    func pageNumber(_ folio: String) -> Int? {
                        folio.split(separator: " ").dropFirst().first.flatMap { Int($0.prefix(while: \.isNumber)) }
                    }
                    guard let old = pageNumber(first), let new = pageNumber(value) else { return false }
                    return new > old && value.contains(secondChapter)
                }
                return value.hasPrefix(facing ? "第 3–4 页，共 " : "第 2 页，共 ")
            }
            back.tap()
            _ = waitForFolio { $0 == first }
            _ = try waitForOpening(marker)
            if mixed {
                try swipeRoundTrip(rightward: rightToLeft, start: first, next: second, opening: marker)
                print("APPLE_MULTILINGUAL_MIXED_SWIPE_PASS \(filename) forward=\(second) back=\(first)")
            }
            app.terminate()
            print("APPLE_MULTILINGUAL_DIRECTION_PASS \(filename) forward=\(second) back=\(first)")
        }
    }

    func testBig5ManualEncodingSurvivesColdReopen() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO",
                               "-mobileReaderLayout", UIDevice.current.userInterfaceIdiom == .pad ? "双页" : "单页"]
        app.launch()
        let progress = app.buttons["阅读进度"].firstMatch
        let big5 = "Big5 繁体中文"
        let gb18030 = "GB18030 简体中文"
        let ending = "繁體中文舊編碼終點。"

        func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 15), element.debugDescription, file: file, line: line)
            element.tap()
        }
        func waitFor(_ predicate: @escaping () -> Bool, message: String) {
            let test = NSPredicate { _, _ in predicate() }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: test, object: nil)], timeout: 20),
                           .completed, message)
        }
        func status() -> String { progress.value as? String ?? "" }
        func body(_ marker: String) -> XCUIElement {
            app.textViews.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", marker, marker)).firstMatch
        }
        func openBook(_ title: String = "zh-hant-big5") {
            tap(app.buttons["书库"].firstMatch)
            tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                                 title, "TXT")).firstMatch)
            waitFor({ status().contains("，共 ") }, message: "The reader did not finish paginating")
        }
        func layout() {
            if !app.buttons["排版"].firstMatch.exists { tap(app.buttons["阅读工具"].firstMatch) }
            tap(app.buttons["排版"].firstMatch)
        }
        func choose(_ encoding: String) {
            layout()
            let picker = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "文本编码")).firstMatch
            XCTAssertTrue(picker.waitForExistence(timeout: 15), app.debugDescription)
            for _ in 0..<3 where !picker.isHittable { app.swipeUp() }
            tap(picker)
            tap(app.buttons[encoding].firstMatch)
            let done = app.buttons["完成"].firstMatch
            waitFor({ done.exists && done.isEnabled }, message: "Encoding change did not finish")
            tap(done)
        }

        openBook()
        XCTAssertTrue(body("繁體中文舊編碼起點。").waitForExistence(timeout: 15))
        let initial = status()
        let count = try XCTUnwrap(initial.range(of: #"共 [0-9]+ 页"#, options: .regularExpression))
        tap(progress)
        let field = app.textFields["页码"].firstMatch
        tap(field)
        let existing = try XCTUnwrap(field.value as? String)
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count) +
                       initial[count].filter(\.isNumber))
        tap(app.buttons["前往"].firstMatch)
        XCTAssertTrue(body(ending).waitForExistence(timeout: 15))
        let expected = status()
        XCTAssertNotEqual(expected, initial)

        choose(gb18030)
        waitFor({ !body(ending).exists }, message: "GB18030 still showed the Big5 marker")
        choose(big5)
        XCTAssertTrue(body(ending).waitForExistence(timeout: 15))
        waitFor({ status() == expected }, message: "Big5 did not restore the original folio")

        app.terminate()
        app.launch()
        openBook()
        XCTAssertTrue(body(ending).waitForExistence(timeout: 15))
        waitFor({ status() == expected }, message: "Cold reopen did not restore the original folio")
        print("APPLE_MULTILINGUAL_BIG5_PASS folio=\(expected)")

        for (name, marker) in [("short-big5", "臺灣圖書館舊藏書目。"),
                               ("short-gb18030", "台湾图书馆旧藏书目。")] {
            app.terminate()
            app.launch()
            openBook(name)
            XCTAssertTrue(body(marker).waitForExistence(timeout: 15), "Missing \(name) original text")
            XCTAssertTrue(app.frame.intersects(body(marker).frame), "\(name) text is outside the window")
            print("APPLE_MULTILINGUAL_SHORT_ENCODING_PASS \(name).txt")
        }

        let hongKong = "香港𨋢內可見邨字。"
        app.terminate()
        app.launch()
        openBook("hong-kong-hkscs")
        choose("Big5-HKSCS 香港繁体中文")
        XCTAssertTrue(body(hongKong).waitForExistence(timeout: 15), "Missing HKSCS extension glyphs")
        app.terminate()
        app.launch()
        openBook("hong-kong-hkscs")
        XCTAssertTrue(body(hongKong).waitForExistence(timeout: 15), "HKSCS text was not restored")
        print("APPLE_MULTILINGUAL_HKSCS_PASS hong-kong-hkscs.txt")

        for (name, encoding, marker) in [
            ("korean-euc-kr", "EUC-KR 韩语", "항구의 오래된 도서관."),
            ("arabic-windows-1256", "Windows-1256 阿拉伯语", "خاتمة سجل الميناء SeaReader B12."),
        ] {
            app.terminate()
            app.launch()
            openBook(name)
            choose(encoding)
            XCTAssertTrue(body(marker).waitForExistence(timeout: 15))
            app.terminate()
            app.launch()
            openBook(name)
            XCTAssertTrue(body(marker).waitForExistence(timeout: 15))
            print("APPLE_MULTILINGUAL_LEGACY_ENCODING_PASS \(name).txt")
        }
    }

    func testPrintedDirectoryJumpsToBody() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO",
                               "-mobileReaderLayout", UIDevice.current.userInterfaceIdiom == .pad ? "双页" : "单页"]
        func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 15), element.debugDescription, file: file, line: line)
            element.tap()
        }
        func verifyBody(_ marker: String) {
            let text = app.textViews.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", marker, marker))
                .firstMatch
            XCTAssertTrue(text.waitForExistence(timeout: 15), "Missing \(marker) in the reader")
            XCTAssertTrue(app.frame.intersects(text.frame))
        }

        let samples = [
            ("printed-directory", "目次", "Chapter 1: The Harbor"),
            ("printed-ko", "목차", "제1장 새벽 안개"),
            ("printed-ar", "جدول المحتويات", "الفصل الأول: ضباب الصباح")
        ]
        for (name, label, chapter) in samples {
            app.launch()
            tap(app.buttons["书库"].firstMatch)
            tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                                 name, "TXT")).firstMatch)
            verifyBody(label)
            tap(app.buttons["阅读工具"].firstMatch)
            tap(app.buttons["目录"].firstMatch)
            tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", chapter)).firstMatch)
            let closeDirectory = app.buttons["关闭目录"].firstMatch
            if closeDirectory.exists { closeDirectory.tap() }
            verifyBody("## \(chapter) ##")
            tap(app.buttons["返回原位"].firstMatch)
            verifyBody(label)
            app.terminate()
            print("APPLE_MULTILINGUAL_DIRECTORY_PASS \(name).txt")
        }
    }

    func testReaderDirectoryRestoresScrolledChapterContext() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        XCUIDevice.shared.orientation = isPad ? .landscapeLeft : .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO",
                               "-mobileReaderLayout", isPad ? "双页" : "单页"]
        app.launch()

        func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 12), "Missing \(element)", file: file, line: line)
            XCTAssertTrue(element.isHittable, "Offscreen \(element)", file: file, line: line)
            element.tap()
        }
        func chapter(_ number: Int) -> XCUIElement {
            app.buttons["Chapter \(number): Harbor reference \(number)"].firstMatch
        }
        func requireBody(_ number: Int) {
            let source = "Unique harbor marker \(number)."
            let matches = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", source, source)
            XCTAssertTrue(app.textViews.matching(matches).firstMatch.waitForExistence(timeout: 16),
                          "Reader body lost \(source)")
        }

        let contents = app.buttons["目录"].firstMatch
        let closeDock = app.buttons["关闭目录"].firstMatch
        let sheet = app.navigationBars["目录"].firstMatch
        var list: XCUIElement {
            let directory = app.scrollViews["reader-directory-scroll"].firstMatch
            return directory.exists ? directory : app.collectionViews.firstMatch
        }
        func openDirectory() {
            if !contents.waitForExistence(timeout: 3) { tap(app.buttons["阅读工具"].firstMatch) }
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in contents.isHittable }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
            tap(contents)
            XCTAssertTrue((isPad ? closeDock : sheet).waitForExistence(timeout: 12))
            XCTAssertTrue(list.waitForExistence(timeout: 12))
        }
        func dismissDirectory() {
            if isPad {
                tap(closeDock)
            } else {
                tap(sheet.buttons["关闭"].firstMatch)
            }
            let surface = isPad ? closeDock : sheet
            let closed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !surface.exists }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 10), .completed)
        }
        func scrollTowardLaterChapters() {
            let surface = list
            // Holding the drag on a phone sheet can activate a row when lifted.
            if !isPad {
                surface.swipeUp(velocity: XCUIGestureVelocity(rawValue: 140))
                return
            }
            let start = surface.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
            let end = surface.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.24))
            start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        func waitForRow(_ row: XCUIElement, _ message: String) {
            let visible = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in row.isHittable }, object: nil)
            if XCTWaiter.wait(for: [visible], timeout: 8) != .completed {
                let visibleTitles = list.buttons.allElementsBoundByIndex.filter(\.isHittable).map(\.label)
                XCTFail("\(message); visible rows are \(visibleTitles)")
            }
        }

        let library = app.buttons["书库"].firstMatch
        let book = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                                    "directory-viewport", "TXT")).firstMatch
        let sidebar = app.buttons["library-sidebar-toggle"].firstMatch
        let picker = app.buttons["library-shelf-filter"].firstMatch
        tap(library)
        if isPad {
            tap(app.buttons["收藏"].firstMatch)
            XCTAssertTrue(app.navigationBars["收藏"].waitForExistence(timeout: 10))
            tap(sidebar)
            XCTAssertTrue(picker.waitForExistence(timeout: 10))
            XCTAssertEqual(sidebar.label, "显示书架侧栏")
            XCTAssertTrue(app.navigationBars["收藏"].exists)
            XCTAssertFalse(book.exists)
            picker.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            tap(app.buttons["全部书籍"].firstMatch)
        } else {
            XCTAssertFalse(sidebar.exists)
            XCTAssertTrue(picker.exists)
        }
        tap(book)
        requireBody(1)
        openDirectory()
        let selected = chapter(32)
        for _ in 0..<24 {
            if selected.exists && selected.isHittable { break }
            scrollTowardLaterChapters()
        }
        tap(selected)
        if isPad { dismissDirectory() }
        requireBody(32)
        openDirectory()
        waitForRow(selected, "Reopening the reading directory hid its selected chapter 32")
        XCTAssertTrue(selected.isSelected)
        let selectedTitle = selected.label

        list.swipeUp(velocity: .slow)
        list.swipeUp(velocity: .slow)
        let midpoint = list.frame.midY
        let visible = list.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Chapter "))
            .allElementsBoundByIndex.filter(\.isHittable)
        let browsed = visible.min { abs($0.frame.midY - midpoint) < abs($1.frame.midY - midpoint) }?.label ?? ""
        XCTAssertFalse(browsed.isEmpty)
        XCTAssertNotEqual(browsed, selectedTitle)
        dismissDirectory()
        requireBody(32)

        if isPad {
            let landscapeWidth = app.frame.width
            XCUIDevice.shared.orientation = .portrait
            let portrait = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                app.frame.width < landscapeWidth - 100
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [portrait], timeout: 12), .completed)
            requireBody(32)
        }
        openDirectory()
        waitForRow(app.buttons[browsed].firstMatch, "Reopening the reading directory lost \(browsed)")
        dismissDirectory()
        requireBody(32)
        tap(app.buttons["返回原位"].firstMatch)
        requireBody(1)
        if isPad {
            openDirectory()
            func relaunchShelf() {
                app.terminate()
                app.launch()
                tap(library)
                XCTAssertTrue(book.waitForExistence(timeout: 12))
            }
            relaunchShelf()
            XCTAssertEqual(sidebar.label, "显示书架侧栏")
            XCTAssertTrue(picker.exists)
            tap(book)
            requireBody(1)
            XCTAssertTrue(closeDock.waitForExistence(timeout: 10))
            dismissDirectory()
            tap(app.buttons["返回"].firstMatch)
            XCTAssertTrue(picker.waitForExistence(timeout: 10))
            tap(sidebar)
            XCTAssertTrue(app.buttons["全部书籍"].firstMatch.waitForExistence(timeout: 10))
            XCTAssertEqual(sidebar.label, "隐藏书架侧栏")
            relaunchShelf()
            XCTAssertEqual(sidebar.label, "隐藏书架侧栏")
            XCTAssertFalse(picker.exists)
            tap(book)
            requireBody(1)
            XCTAssertFalse(closeDock.exists)
            print("APPLE_MULTILINGUAL_INDEPENDENT_SIDEBARS_PASS")
        }
        print("APPLE_MULTILINGUAL_DIRECTORY_VIEWPORT_PASS selected=32 browsed=\(browsed) returned=1")
    }

    func testDropsTypedBookRepresentationsIntoShelf() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO"]
        app.launch()
        let shelf = app.buttons["书库"].firstMatch
        XCTAssertTrue(shelf.waitForExistence(timeout: 12))
        shelf.tap()

        func drop(_ format: String) {
            let source = app.descendants(matching: .any)["qa-shelf-drop-\(format)"].firstMatch
            XCTAssertTrue(source.waitForExistence(timeout: 12), "Missing drag source for \(format)")
            let start = source.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let target = app.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.45))
            start.press(forDuration: 0.75, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: 0.4)
            let book = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                                       "Harbor Notes", format)).firstMatch
            XCTAssertTrue(book.waitForExistence(timeout: 12), "Typed-only \(format) did not enter the native shelf")
            print("APPLE_MULTILINGUAL_TYPED_DROP_PASS \(format)")
        }

        drop("PDF")
        drop("ODT")
    }

    func testSeriesOverviewRestoresViewportThroughVolumeAndColdReturn() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        // iOS 18.1 can crash in XCTAutomationSupport during repeated grid snapshots.
        if #unavailable(iOS 18.2) { app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable" }
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "YES"]
        app.launch()

        func tap(_ control: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(control.waitForExistence(timeout: 12), "Missing \(control)", file: file, line: line)
            if control.isHittable { control.tap() }
            else { control.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        }
        let overviewButton = app.buttons["系列"].firstMatch
        let rows = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Harbor Series "))
        func visibleRows() -> [XCUIElement] {
            rows.allElementsBoundByIndex.filter(\.isHittable).sorted { $0.frame.minY < $1.frame.minY }
        }
        func seriesNumber(_ row: XCUIElement) -> Int {
            Int(row.label.dropFirst("Harbor Series ".count).prefix(2)) ?? 0
        }
        func restoreOverview(_ originalRows: [Int], selected: XCUIElement, path: String) {
            let back = app.navigationBars.buttons["系列"].firstMatch
            let cancelSearch = app.navigationBars.buttons.matching(NSPredicate(format: "label IN %@",
                ["取消", "关闭"])).firstMatch
            if !back.exists && cancelSearch.exists { tap(cancelSearch) }
            XCTAssertTrue(back.waitForExistence(timeout: 15), app.debugDescription)
            tap(back)
            let restored = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in selected.isHittable }, object: nil)
            if XCTWaiter.wait(for: [restored], timeout: 10) != .completed {
                XCTFail("Series overview lost its viewport after \(path). Expected \(originalRows), saw \(visibleRows().map(seriesNumber))")
            }
            let returnedRows = visibleRows().map(seriesNumber)
            XCTAssertLessThanOrEqual(abs((returnedRows.first ?? 0) - (originalRows.first ?? 0)), 1,
                                     "Series overview did not return to the leading row after \(path): \(originalRows) → \(returnedRows)")
            XCTAssertGreaterThanOrEqual(Set(returnedRows).intersection(originalRows).count, 2)
        }

        tap(app.buttons["书库"].firstMatch)
        if !overviewButton.isHittable { tap(app.buttons["library-shelf-filter"].firstMatch) }
        tap(overviewButton)
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 12), app.debugDescription)
        func searchField() -> XCUIElement {
            let search = app.searchFields.firstMatch
            return search.exists ? search : app.textFields.matching(NSPredicate(
                format: "label IN %@", ["系列、书名或作者", "书名或作者"])).firstMatch
        }
        let reveal = app.navigationBars.buttons.matching(NSPredicate(
            format: "label IN %@", ["Search", "搜索", "系列、书名或作者", "书名或作者"])).firstMatch
        let source = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "English opening marker.", "English opening marker.")
        let body = app.textViews.matching(source).firstMatch
        func restartReader() {
            XCUIDevice.shared.press(.home)
            let background = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                app.state == .runningBackground || app.state == .runningBackgroundSuspended
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [background], timeout: 10), .completed)
            app.terminate()
            app.launch()
            XCTAssertTrue(body.waitForExistence(timeout: 18))
        }
        func revealSearchField() -> XCUIElement {
            if !searchField().isHittable && reveal.isHittable { reveal.tap() }
            for _ in 0..<8 {
                if searchField().isHittable { break }
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.68, dy: 0.30))
                let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.68, dy: 0.81))
                start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.16)
            }
            let search = searchField()
            XCTAssertTrue(search.waitForExistence(timeout: 5), app.debugDescription)
            return search
        }
        func beginSearch() -> XCUIElement {
            let search = revealSearchField()
            tap(search)
            return search
        }
        let control = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Bay Series")).firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 6))
        tap(control)
        func volumeCard(_ title: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", title, "EPUB")).firstMatch
        }
        let excluded = volumeCard("Dock Volume 00")
        XCTAssertTrue(excluded.waitForExistence(timeout: 10))
        let parts = beginSearch()
        parts.typeText("part\n")
        XCTAssertTrue(excluded.waitForNonExistence(timeout: 8))
        let partTitle = UIDevice.current.userInterfaceIdiom == .pad ? "Part 45" : "Part 23"
        let part = volumeCard(partTitle)
        func partVisible() -> Bool {
            part.exists && part.isHittable && app.frame.contains(CGPoint(x: part.frame.midX, y: part.frame.midY))
        }
        XCTAssertFalse(partVisible(), "The target volume must start outside the viewport")
        for _ in 0..<18 where !partVisible() {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.68, dy: 0.79))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.68, dy: 0.40))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.15)
        }
        XCTAssertTrue(partVisible(), "\(partTitle) never came into view")
        tap(part)
        XCTAssertTrue(body.waitForExistence(timeout: 18))
        XCTAssertTrue(app.staticTexts[partTitle].firstMatch.exists)
        restartReader()
        XCTAssertTrue(app.staticTexts[partTitle].firstMatch.exists)
        tap(app.buttons["返回"].firstMatch)
        let returnedPart = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in partVisible() }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [returnedPart], timeout: 15), .completed, "Lost \(partTitle) after reader restart")
        let restoredQuery = revealSearchField()
        XCTAssertEqual(restoredQuery.value as? String, "part")
        let seriesBack = app.navigationBars.buttons["系列"].firstMatch
        if !seriesBack.exists {
            tap(app.navigationBars.buttons.matching(NSPredicate(format: "label IN %@", ["取消", "关闭"])).firstMatch)
        }
        tap(seriesBack)
        XCTAssertTrue(control.waitForExistence(timeout: 8))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 8))
        print("APPLE_SERIES_VOLUME_POSITION_PASS \(partTitle)")

        let search = beginSearch()
        let paddedQuery = " h "
        search.typeText(" ")
        XCTAssertEqual(search.value as? String, " ")
        XCTAssertTrue(control.isHittable && rows.firstMatch.exists)
        search.typeText("h ")
        XCTAssertEqual(search.value as? String, paddedQuery)
        XCTAssertTrue(control.waitForNonExistence(timeout: 6))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 6), "Padding must not hide matching series")
        XCTAssertFalse(app.staticTexts["没有匹配的系列"].exists)
        let submit = app.keyboards.buttons.matching(NSPredicate(format: "label IN %@", ["Search", "搜索"])).firstMatch
        // A hardware keyboard can leave a software Search key below the simulator screen.
        if submit.exists && submit.isHittable && app.frame.contains(submit.frame) {
            submit.tap()
        } else {
            search.typeText("\n")
        }
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 8), app.debugDescription)

        var visible = visibleRows()
        for _ in 0..<8 where (visible.first.map(seriesNumber) ?? 0) < 14 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.68, dy: 0.81))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.68, dy: 0.30))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.16)
            visible = visibleRows()
        }
        let originalRows = visible.map(seriesNumber)
        XCTAssertGreaterThanOrEqual(originalRows.first ?? 0, 14, "Did not browse deep enough into the filtered series")
        let number = try XCTUnwrap(originalRows.dropFirst(3).first)
        let label = String(format: "%02d", number)
        let selected = rows.matching(NSPredicate(format: "label BEGINSWITH %@", "Harbor Series \(label)")).firstMatch
        let volumeName = "Dock Volume \(label)"
        let volume = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", volumeName, "EPUB")).firstMatch
        tap(selected)
        XCTAssertTrue(volume.waitForExistence(timeout: 12))
        let extra = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
            "Interlude \(label)", "EPUB")).firstMatch
        XCTAssertTrue(extra.waitForExistence(timeout: 8))
        let volumeSearch = beginSearch()
        volumeSearch.typeText(" dock ")
        XCTAssertEqual(volumeSearch.value as? String, " dock ")
        XCTAssertTrue(extra.waitForNonExistence(timeout: 8))
        XCTAssertTrue(volume.isHittable)
        print("APPLE_SERIES_PADDED_SEARCH_PASS")
        restoreOverview(originalRows, selected: selected, path: "volume Back")
        tap(selected)
        XCTAssertTrue(volume.waitForExistence(timeout: 12), app.debugDescription)
        func openDetails() {
            let actions = app.buttons["《\(volumeName)》的操作"].firstMatch
            XCTAssertTrue(actions.waitForExistence(timeout: 10), app.debugDescription)
            actions.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            tap(app.buttons["书籍详情"].firstMatch)
            XCTAssertTrue(app.buttons["book-details-close"].firstMatch.waitForExistence(timeout: 8))
        }
        func openFromDetails(_ kind: String, title: String) {
            let button = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
                "book-details-\(kind)-", title)).firstMatch
            for _ in 0..<4 where !button.isHittable { app.swipeUp() }
            tap(button)
            XCTAssertTrue(body.waitForExistence(timeout: 18), app.debugDescription)
            XCTAssertTrue(app.staticTexts[title].firstMatch.exists)
        }
        tap(volume)
        XCTAssertTrue(body.waitForExistence(timeout: 18))
        XCTAssertTrue(app.staticTexts[volumeName].firstMatch.exists)
        tap(app.buttons["返回"].firstMatch)
        XCTAssertTrue(volume.waitForExistence(timeout: 10))
        openDetails()
        tap(app.buttons["book-details-close"].firstMatch)
        XCTAssertTrue(volume.waitForExistence(timeout: 10))
        openDetails()
        openFromDetails("volume", title: "Finale \(label)")
        tap(app.buttons["返回"].firstMatch)
        XCTAssertTrue(volume.waitForExistence(timeout: 10))
        openDetails()
        let interlude = "Interlude \(label)"
        openFromDetails("next", title: interlude)
        print("APPLE_SERIES_DETAILS_PASS \(volumeName) → Finale → \(interlude)")
        XCTAssertTrue(body.waitForExistence(timeout: 18))
        restartReader()
        XCTAssertTrue(app.staticTexts[interlude].firstMatch.exists)
        tap(app.buttons["返回"].firstMatch)
        XCTAssertTrue(volume.waitForExistence(timeout: 12))
        restoreOverview(originalRows, selected: selected, path: "cold reader Back")
        XCTAssertEqual(revealSearchField().value as? String, paddedQuery)
        print("APPLE_MULTILINGUAL_SERIES_OVERVIEW_PASS first=\(originalRows.first ?? 0) opened=\(number)")
    }

    func testReadingDisplayPreferenceSurvivesRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO"]
        app.launch()

        func tap(_ element: XCUIElement) {
            XCTAssertTrue(element.waitForExistence(timeout: 15), element.debugDescription)
            element.tap()
        }

        func openDisplaySetting() -> XCUIElement {
            tap(app.buttons["书库"].firstMatch)
            let book = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                                        "Harbor Reading Log", "EPUB")).firstMatch
            tap(book)
            tap(app.buttons["阅读工具"].firstMatch)
            tap(app.buttons["排版"].firstMatch)
            let setting = app.switches["暂缓熄屏（最多 10 分钟）"].firstMatch
            XCTAssertTrue(setting.waitForExistence(timeout: 15))
            return setting
        }

        let initial = openDisplaySetting()
        XCTAssertEqual(initial.value as? String, "0")
        func tapSwitch(_ setting: XCUIElement) {
            setting.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
                .withOffset(CGVector(dx: -30, dy: 0)).tap()
        }
        tapSwitch(initial)
        XCTAssertEqual(initial.value as? String, "1")
        tap(app.buttons["完成"].firstMatch)
        tap(app.buttons["返回"].firstMatch)
        app.terminate()
        app.launch()
        let reopened = openDisplaySetting()
        XCTAssertEqual(reopened.value as? String, "1")
        tapSwitch(reopened)
        XCTAssertEqual(reopened.value as? String, "0")
        print("APPLE_MULTILINGUAL_READING_DISPLAY_PASS default off, enabled, relaunched, disabled")
    }

    func testHardwareKeyboardReaderCommands() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO",
                               "-readerEPUBDefaultLayout", "单页"]
        app.launch()

        func tap(_ element: XCUIElement) {
            XCTAssertTrue(element.waitForExistence(timeout: 15), app.debugDescription)
            element.tap()
        }

        openHarborFromHome(app, firstSearchByTouch: false)
        let progress = app.buttons["阅读进度"].firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 20))
        let stable = NSPredicate { _, _ in (progress.value as? String)?.contains("共") == true }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: stable, object: nil)], timeout: 20), .completed)
        let opening = try XCTUnwrap(progress.value as? String)
        func openBookmarks(_ action: String) {
            app.typeKey("d", modifierFlags: [.command, .shift])
            XCTAssertTrue(app.buttons[action].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        }
        func dismissBookmarks(usingKeyboard: Bool = false) {
            let done = app.navigationBars.buttons["完成"].firstMatch
            if usingKeyboard {
                XCTAssertTrue(done.waitForExistence(timeout: 10))
                app.typeKey("d", modifierFlags: [.command, .shift])
            } else {
                tap(done)
            }
            XCTAssertTrue(done.waitForNonExistence(timeout: 10))
            XCTAssertEqual(progress.value as? String, opening)
        }
        app.typeKey("d", modifierFlags: .command)
        openBookmarks("移除书签")
        let multiline = app.textViews["页笔记"].firstMatch
        let note = multiline.exists ? multiline : app.textFields["页笔记"].firstMatch
        tap(note)
        note.typeText("HarborMemo")
        tap(app.buttons["保存笔记"].firstMatch)
        dismissBookmarks()
        app.typeKey("d", modifierFlags: .command)
        openBookmarks("添加书签")
        let saved = NSPredicate(format: "value == %@", "HarborMemo")
        XCTAssertTrue(app.textViews.matching(saved).firstMatch.exists || app.textFields.matching(saved).firstMatch.exists)
        dismissBookmarks(usingKeyboard: true)
        print("APPLE_BOOKMARK_SHORTCUTS_PASS")
        let search = app.textFields["关键词或页码"].firstMatch
        app.typeKey("f", modifierFlags: .command)
        XCTAssertTrue(search.waitForExistence(timeout: 8), "Command-F did not open reader Find")
        tap(app.buttons["关闭"].firstMatch)
        XCTAssertTrue(search.waitForNonExistence(timeout: 8))
        XCTAssertEqual(progress.value as? String, opening)

        tap(app.buttons["阅读工具"].firstMatch)
        tap(app.buttons["下一页"].firstMatch)
        let advanced = NSPredicate { _, _ in (progress.value as? String).map { $0 != opening } == true }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: advanced, object: nil)], timeout: 8), .completed)
        tap(app.buttons["上一页"].firstMatch)
        let returned = NSPredicate { _, _ in progress.value as? String == opening }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: returned, object: nil)], timeout: 8), .completed)
        if ProcessInfo.processInfo.environment["SEAREADER_PROBE_READER_ESCAPE"] == "1" {
            let layout = app.buttons["排版"].firstMatch
            XCTAssertTrue(layout.exists)
            app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
            XCTAssertTrue(layout.waitForNonExistence(timeout: 8), "Escape did not close the reader tools")
            XCTAssertEqual(progress.value as? String, opening)
        }
        app.typeKey("f", modifierFlags: .command)
        XCTAssertTrue(search.waitForExistence(timeout: 8), "Command-F stopped working after turning pages")
        print("APPLE_MULTILINGUAL_HARDWARE_KEYBOARD_PASS")
    }

    func testStoredEPUBFlowControlsNativeReader() throws {
        try verifyEPUBFlowControlsNativeReader(useDefault: false)
    }

    func testEPUBDefaultControlsNativeReader() throws {
        try verifyEPUBFlowControlsNativeReader(useDefault: true)
    }

    func testReadingDataThroughSystemShare() throws {
        try verifyReadingDataThroughSystemShare(repeatMerge: true)
    }

    func testReadingDataThroughSystemShareThenTerminate() throws {
        try verifyReadingDataThroughSystemShare(terminateAfterMerge: true)
    }

    func testMalformedReadingDataThroughSystemShare() throws {
        try verifyReadingDataThroughSystemShare(rejectMalformed: true)
    }

    func testOversizedReadingDataThroughSystemShare() throws {
        try verifyReadingDataThroughSystemShare(rejectOversized: true)
    }

    func testBookThroughAlternateSystemShareRepresentation() throws {
        try verifyReadingDataThroughSystemShare(fallbackBook: true)
    }

    func testMixedMultilingualBooksThroughSystemShare() throws {
        try verifyReadingDataThroughSystemShare(mixedBooks: true)
    }

    private func verifyReadingDataThroughSystemShare(terminateAfterMerge: Bool = false,
                                                     repeatMerge: Bool = false,
                                                     rejectMalformed: Bool = false,
                                                     rejectOversized: Bool = false,
                                                     fallbackBook: Bool = false, mixedBooks: Bool = false) throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        // On 18.1, returning after page-number entry can crash the injected
        // XCTAutomationSupport log callback during UIKit input session setup.
        if mixedBooks, #unavailable(iOS 18.2) {
            app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        }
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO"]
        app.launch()
        let sender = XCUIApplication(bundleIdentifier: "com.matthewdailytools.seareader.qa-fixtures")
        func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 15), element.debugDescription, file: file, line: line)
            element.tap()
        }

        func sendAttachment(book: Bool = false, malformed: Bool = false, oversized: Bool = false) throws {
            sender.launchArguments = malformed ? ["-malformedFixture", "YES"] : []
            if book { sender.launchArguments += ["-bookFixture", "YES"] }
            if mixedBooks { sender.launchArguments += ["-mixedShareFixture", "YES"] }
            if book && fallbackBook { sender.launchArguments += ["-fallbackBookFixture", "YES"] }
            if oversized { sender.launchArguments += ["-oversizedFixture", "YES"] }
            if terminateAfterMerge || oversized { sender.launchArguments += ["-shareFileURL", "YES"] }
            sender.launch()
            tap(sender.buttons["Share Reading JSON"].firstMatch)
            let sharingUI = XCUIApplication(bundleIdentifier: "com.apple.SharingUIService")
            func shareControl(_ identifiers: [String], in apps: [XCUIApplication]) -> XCUIElement? {
                let predicate = NSPredicate(format: "label IN %@ OR identifier IN %@", identifiers, identifiers)
                let deadline = Date().addingTimeInterval(8)
                repeat {
                    for process in apps where process.state != .notRunning && process.state != .unknown {
                        if let control = process.descendants(matching: .any).matching(predicate)
                            .allElementsBoundByIndex.first(where: { $0.isHittable }) {
                            return control
                        }
                    }
                    Thread.sleep(forTimeInterval: 0.15)
                } while Date() < deadline
                return nil
            }
            let shareHosts = [sharingUI, sender]
            let target = ["SeaReader", "Add to SeaReader", "添加到 SeaReader", "com.matthewdailytools.seareader.share"]
            if let activity = shareControl(target, in: shareHosts) {
                activity.tap()
            } else {
                try XCTUnwrap(shareControl(["More", "更多"], in: shareHosts),
                              "Sharing UI: \(sharingUI.debugDescription)\nSender: \(sender.debugDescription)").tap()
                try XCTUnwrap(shareControl(target, in: shareHosts)).tap()
            }
            let shareExtension = XCUIApplication(bundleIdentifier: "com.matthewdailytools.seareader.share")
            let extensionHosts = [shareExtension, sharingUI, sender]
            let done = try XCTUnwrap(shareControl(["Done", "完成"], in: extensionHosts),
                                     "Share extension: \(shareExtension.debugDescription)")
            let message: NSPredicate
            if oversized {
                message = NSPredicate(format: "label CONTAINS %@", "64 MiB")
            } else if book {
                message = NSPredicate(format: "label CONTAINS[c] %@ OR label CONTAINS %@",
                                      "finish importing your books", "完成图书导入")
            } else {
                message = NSPredicate(format: "label CONTAINS[c] %@ OR label CONTAINS %@",
                                      "Open Reading Data Transfer", "阅读数据交换")
            }
            XCTAssertTrue(extensionHosts.contains { $0.staticTexts.matching(message).firstMatch.exists },
                          "Share extension: \(shareExtension.debugDescription)\nSharing UI: \(sharingUI.debugDescription)")
            if mixedBooks {
                let warning = NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@",
                    "Expired.epub: This file is unavailable. Select or share it again.",
                    "Expired.epub: 无法读取此文件，请重新选择或分享。")
                XCTAssertTrue(extensionHosts.contains { $0.staticTexts.matching(warning).firstMatch.exists },
                              "Missing attachment guidance: \(shareExtension.debugDescription)")
                let detail = NSPredicate(format: "label CONTAINS %@", "Unavailable-Source.epub")
                XCTAssertFalse(extensionHosts.contains { $0.staticTexts.matching(detail).firstMatch.exists })
            }
            let frame = done.frame
            let origin = sender.frame.origin
            sender.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: frame.midX - origin.x, dy: frame.midY - origin.y)).tap()
        }

        func openReadingData() {
            tap(app.buttons["首页"].firstMatch)
            tap(app.buttons["设置"].firstMatch)
            tap(app.buttons["阅读数据交换"].firstMatch)
        }

        if mixedBooks {
            func importBatch() throws {
                try sendAttachment(book: true)
                app.activate()
                let error = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "truncated.epub")).firstMatch
                XCTAssertTrue(error.waitForExistence(timeout: 20), app.debugDescription)
                tap(app.buttons["关闭"].firstMatch)
            }
            func openBig5() {
                tap(app.buttons["书库"].firstMatch)
                tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                                        "zh-hant-big5", "TXT")).firstMatch)
            }
            try importBatch()
            openBig5()
            waitForVisibleText("繁體中文舊編碼起點。")
            let progress = app.buttons["阅读进度"].firstMatch
            let paginated = NSPredicate { _, _ in (progress.value as? String)?.contains("，共 ") == true }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: paginated, object: nil)],
                                          timeout: 20), .completed)
            let initial = try XCTUnwrap(progress.value as? String)
            let count = try XCTUnwrap(initial.range(of: #"共 [0-9]+ 页"#, options: .regularExpression))
            tap(progress)
            let field = app.textFields["页码"].firstMatch
            tap(field)
            let existing = try XCTUnwrap(field.value as? String)
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count) +
                           initial[count].filter(\.isNumber))
            tap(app.buttons["前往"].firstMatch)
            waitForVisibleText("繁體中文舊編碼終點。")
            let expected = try XCTUnwrap(progress.value as? String)
            XCTAssertNotEqual(expected, initial)
            tap(app.buttons["返回"].firstMatch)

            try importBatch()
            app.terminate()
            app.launch()
            openBig5()
            waitForVisibleText("繁體中文舊編碼終點。")
            XCTAssertEqual(progress.value as? String, expected)
            print("APPLE_MULTILINGUAL_MIXED_SHARE_PASS folio=\(expected)")
            return
        }

        let book = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                                     "Harbor Reading Log", "EPUB")).firstMatch
        try sendAttachment(book: true)
        app.activate()
        tap(app.buttons["书库"].firstMatch)
        XCTAssertTrue(book.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertFalse(app.buttons["阅读进度"].firstMatch.exists)
        if fallbackBook {
            tap(book)
            waitForVisibleText("English opening marker.")
            print("APPLE_READING_DATA_ALTERNATE_BOOK_REPRESENTATION_PASS")
            return
        }
        try sendAttachment()
        app.activate()
        openReadingData()
        XCTAssertTrue(app.staticTexts["已共享的阅读数据"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        let sharedFile = app.buttons.matching(NSPredicate(format: "label ENDSWITH[c] %@", ".json")).firstMatch
        tap(sharedFile)
        tap(app.buttons["取消"].firstMatch)
        tap(sharedFile)
        tap(app.buttons["合并到本机"].firstMatch)
        XCTAssertTrue(app.alerts.staticTexts["已合并阅读数据。"].firstMatch.waitForExistence(timeout: 15))
        if terminateAfterMerge {
            app.terminate()
            app.launch()
            openReadingData()
        } else {
            tap(app.alerts.buttons["好"].firstMatch)
        }
        XCTAssertFalse(sharedFile.exists)
        if rejectOversized {
            try sendAttachment(oversized: true)
            app.terminate()
            app.launch()
            openReadingData()
            XCTAssertFalse(sharedFile.exists)
            XCTAssertFalse(app.staticTexts["已共享的阅读数据"].firstMatch.exists)
            print("APPLE_READING_DATA_OVERSIZED_SHARE_REJECTED")
        }
        if rejectMalformed {
            try sendAttachment(malformed: true)
            app.activate()
            XCTAssertTrue(sharedFile.waitForExistence(timeout: 15), app.debugDescription)
            tap(sharedFile)
            let error = app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "JSON")).firstMatch
            XCTAssertTrue(error.waitForExistence(timeout: 15), app.debugDescription)
            XCTAssertFalse(app.buttons["合并到本机"].exists)
            tap(app.alerts.buttons["好"].firstMatch)
            XCTAssertTrue(sharedFile.exists)
            sharedFile.swipeLeft()
            tap(app.buttons["删除"].firstMatch)
            XCTAssertFalse(sharedFile.exists)
            print("APPLE_READING_DATA_MALFORMED_SHARE_REJECTED")
        }
        func openBookFromSettings() {
            let settingsBack = app.navigationBars.buttons["设置"].firstMatch
            if settingsBack.exists { settingsBack.tap() }
            tap(app.buttons["完成"].firstMatch)
            tap(app.buttons["书库"].firstMatch)
            tap(book)
        }

        func waitForVisibleText(_ marker: String) {
            let matches = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", marker, marker))
            let visible = NSPredicate { _, _ in
                matches.allElementsBoundByIndex.contains {
                    ($0.elementType == .staticText || $0.elementType == .textView) &&
                        !$0.frame.isEmpty && app.windows.firstMatch.frame.intersects($0.frame)
                }
            }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: visible, object: nil)],
                                         timeout: 20), .completed, "Missing shared reading position: \(marker)")
        }

        openBookFromSettings()
        waitForVisibleText("English closing marker.")
        if repeatMerge {
            let contents = app.buttons["目录"].firstMatch
            if !contents.exists { tap(app.buttons["阅读工具"].firstMatch) }
            tap(contents)
            tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Chapter 1: Low Tide")).firstMatch)
            let closeDirectory = app.buttons["关闭目录"].firstMatch
            if closeDirectory.exists { closeDirectory.tap() }
            waitForVisibleText("English opening marker.")
            app.terminate()
            app.launch()

            try sendAttachment()
            app.activate()
            openReadingData()
            tap(sharedFile)
            tap(app.buttons["合并到本机"].firstMatch)
            tap(app.alerts.buttons["好"].firstMatch)
            XCTAssertFalse(sharedFile.exists)
            app.terminate()
            app.launch()
            tap(app.buttons["书库"].firstMatch)
            tap(book)
            waitForVisibleText("English opening marker.")
            print("APPLE_READING_DATA_REPEAT_SHARE_RETAINED_LOCAL_POSITION")
        }
        if !app.buttons["排版"].firstMatch.exists { tap(app.buttons["阅读工具"].firstMatch) }
        tap(app.buttons["排版"].firstMatch)
        let layout = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "阅读布局")).firstMatch
        XCTAssertTrue(layout.waitForExistence(timeout: 15))
        XCTAssertTrue(layout.label.contains("连续滚动"), layout.label)
        XCUIDevice.shared.press(.home)
        print("APPLE_READING_DATA_SYSTEM_SHARE_PASS")
    }

    func testEPUBDefaultThroughSystemExchange() throws {
        try verifyEPUBFlowControlsNativeReader(useDefault: true, exchange: .importThenExport)
    }

    func testEPUBDefaultThroughSystemExport() throws {
        try verifyEPUBFlowControlsNativeReader(useDefault: true, exchange: .exportOnly)
    }

    func testEPUBDefaultThroughSystemRoundTrip() throws {
        try verifyEPUBFlowControlsNativeReader(useDefault: true, exchange: .exportThenImport)
    }

    private enum EPUBExchangeRun {
        case importThenExport, exportOnly, exportThenImport
    }

    func testTXTDefaultControlsNativeReader() throws {
        try verifyEPUBFlowControlsNativeReader(useDefault: true, textFile: true)
    }

    private func verifyEPUBFlowControlsNativeReader(useDefault: Bool, textFile: Bool = false, exchange: EPUBExchangeRun? = nil) throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO",
                               "-mobileReaderLayout", "双页"]
        if useDefault && exchange != .importThenExport {
            app.launchArguments += [textFile ? "-readerTXTDefaultLayout" : "-readerEPUBDefaultLayout", "连续滚动"]
        }
        app.launch()

        func tap(_ element: XCUIElement) {
            XCTAssertTrue(element.waitForExistence(timeout: 15), element.debugDescription)
            element.tap()
        }

        func open() {
            tap(app.buttons["书库"].firstMatch)
            tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                                  textFile ? "en" : "Harbor Reading Log", textFile ? "TXT" : "EPUB")).firstMatch)
        }

        func layoutPicker() -> XCUIElement {
            if !app.buttons["排版"].firstMatch.exists { tap(app.buttons["阅读工具"].firstMatch) }
            tap(app.buttons["排版"].firstMatch)
            let picker = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "阅读布局")).firstMatch
            XCTAssertTrue(picker.waitForExistence(timeout: 15))
            return picker
        }

        if let exchange {
            func openExchange() {
                tap(app.buttons["设置"].firstMatch)
                tap(app.buttons["阅读数据交换"].firstMatch)
                let scope = app.staticTexts.matching(NSPredicate(
                    format: "label CONTAINS %@ AND label CONTAINS %@", "私人笔记", "书签名称")).firstMatch
                XCTAssertTrue(scope.waitForExistence(timeout: 10), app.debugDescription)
            }

            func localFolder() {
                let names = ["On My iPhone", "On My iPad", "我的iPhone", "我的iPad", "我的 iPhone", "我的 iPad"]
                let local = app.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", names)).firstMatch
                let folder = app.cells.matching(NSPredicate(format: "identifier BEGINSWITH %@", "Exchange Fixtures")).firstMatch
                let openedFolder = app.navigationBars.staticTexts["Exchange Fixtures"].firstMatch
                if openedFolder.exists { return }
                if !local.exists && !folder.exists {
                    let browse = app.buttons.matching(
                        NSPredicate(format: "label IN %@", ["Browse", "浏览"])).firstMatch
                    if browse.waitForExistence(timeout: 5) && !browse.isSelected { browse.tap() }
                }
                if !folder.waitForExistence(timeout: 2) {
                    XCTAssertTrue(local.waitForExistence(timeout: 10), app.debugDescription)
                    local.tap()
                }
                XCTAssertTrue(folder.waitForExistence(timeout: 60), app.debugDescription)
                folder.tap()
            }

            func importDefaults(_ file: String, terminateAfterMerge: Bool = false, cancelConflict: Bool = false) {
                tap(app.buttons["导入阅读数据"].firstMatch)
                let filename = NSPredicate(format: "label IN %@", [file, file + ".json"])
                // Files may expose its captions as either Other or StaticText.
                // Its document cell has a stable filename prefix on both versions.
                let document = app.cells.matching(NSPredicate(format: "identifier BEGINSWITH %@", file)).firstMatch
                if !document.waitForExistence(timeout: 3) { localFolder() }
                XCTAssertTrue(document.waitForExistence(timeout: 15), app.debugDescription)
                let files = app.collectionViews["File View"].firstMatch
                if (files.value as? String)?.contains("Icon Mode") == true {
                    let icons = app.buttons.matching(NSPredicate(format: "label IN %@", ["图标", "Icons"])).firstMatch
                    let more = app.buttons.matching(NSPredicate(format: "label IN %@", ["更多", "More"])).firstMatch
                    tap(icons.exists ? icons : more)
                    tap(app.buttons.matching(NSPredicate(format: "label IN %@", ["列表", "List", "List View", "列表视图"])).firstMatch)
                    let listMode = NSPredicate { _, _ in (files.value as? String)?.contains("List Mode") == true }
                    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: listMode, object: nil)],
                                                  timeout: 10), .completed, app.debugDescription)
                    XCTAssertTrue(document.waitForExistence(timeout: 15), app.debugDescription)
                }
                let confirm = app.buttons.matching(NSPredicate(format: "label IN %@", ["Open", "打开"])).firstMatch
                let merge = app.buttons["合并到本机"].firstMatch
                // Some Files versions keep the selected item visible until Open is tapped.
                // A remote picker snapshot can also outlive the selection animation.
                for attempt in 0..<3 {
                    if merge.exists || !document.exists || !document.isHittable { break }
                    if attempt == 0 {
                        if (files.value as? String)?.contains("List Mode") == true {
                            document.tap()
                        } else {
                            let caption = document.descendants(matching: .any).matching(filename).firstMatch
                            if caption.exists && caption.isHittable { caption.tap() }
                            else { document.tap() }
                        }
                    } else if attempt == 1 {
                        document.tap()
                    } else {
                        let thumbnail = document.images.firstMatch
                        if thumbnail.exists && !thumbnail.frame.isEmpty {
                            thumbnail.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                        } else {
                            document.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
                        }
                    }
                    if merge.waitForExistence(timeout: 5) || document.waitForNonExistence(timeout: 3) { break }
                    if confirm.exists && confirm.isEnabled && confirm.isHittable {
                        confirm.tap()
                        break
                    }
                }
                XCTAssertTrue(merge.waitForExistence(timeout: 120), "Files did not open \(file) for merging. \(app.debugDescription)")
                let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in merge.isHittable }, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed, app.debugDescription)
                if cancelConflict || file == "QA-Merge" || file == "QA-Repeat" {
                    let summary = "匹配 1 本，缺少原书 0 本，无法定位 0 条，文件含 0 天阅读统计。"
                    let warning = "文件中同一位置有不同的页笔记。仅导入每处的第一条，跳过 1 条。已有本机笔记不会被覆盖。"
                    XCTAssertTrue(app.staticTexts[summary].exists, app.debugDescription)
                    XCTAssertTrue(app.staticTexts[warning].isHittable, app.debugDescription)
                }
                if cancelConflict {
                    tap(app.buttons["取消"].firstMatch)
                    XCTAssertTrue(merge.waitForNonExistence(timeout: 15), app.debugDescription)
                    print("APPLE_EPUB_CONFLICT_CANCELLED")
                    return
                }
                let center = merge.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                center.tap()
                if !merge.waitForNonExistence(timeout: 2), merge.isHittable { center.tap() }
                XCTAssertTrue(merge.waitForNonExistence(timeout: 15), app.debugDescription)
                XCTAssertTrue(app.alerts.staticTexts["已合并阅读数据。"].waitForExistence(timeout: 15), app.debugDescription)
                if terminateAfterMerge {
                    app.terminate()
                    app.launch()
                    openExchange()
                } else {
                    tap(app.alerts.buttons["好"].firstMatch)
                }
            }
            func exportDefaults() {
                tap(app.buttons["导出阅读数据"].firstMatch)
                localFolder()
                let save = app.buttons.matching(NSPredicate(
                    format: "label IN %@", ["Save", "Move", "存储", "保存", "移动"])).firstMatch
                tap(save)
                XCTAssertTrue(app.alerts.staticTexts["已导出。"].waitForExistence(timeout: 15), app.debugDescription)
                tap(app.alerts.buttons["好"].firstMatch)
            }

            openExchange()
            if exchange == .importThenExport {
                importDefaults("QA-Conflict", cancelConflict: true)
                importDefaults("QA-EPUB-Scroll", terminateAfterMerge: true)
                importDefaults("QA-EPUB-Page")
            }
            exportDefaults()
            if exchange == .importThenExport {
                importDefaults("QA-Merge", terminateAfterMerge: true)
                importDefaults("QA-Repeat", terminateAfterMerge: true)
                print("APPLE_EPUB_CONFLICT_MERGED_TWICE")
            }
            if exchange == .exportThenImport {
                app.terminate()
                app.launchArguments.removeLast(2)
                app.launch()
                openExchange()
                importDefaults("SeaReader-reading-data")
                print("APPLE_MULTILINGUAL_EXPORTED_EPUB_DEFAULT_REIMPORTED")
            }
            let settingsBack = app.navigationBars.buttons["设置"].firstMatch
            if settingsBack.exists { settingsBack.tap() }
            tap(app.buttons["完成"].firstMatch)
        }
        open()
        let progress = app.buttons["阅读进度"].firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 20))
        let ready = NSPredicate { _, _ in (progress.value as? String)?.contains("共") == true }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: nil)], timeout: 20), .completed)
        let initial = try XCTUnwrap(progress.value as? String)
        let scroll = app.scrollViews.firstMatch
        XCTAssertTrue(scroll.waitForExistence(timeout: 20))
        for _ in 0..<4 where progress.value as? String == initial { scroll.swipeUp() }
        XCTAssertNotEqual(progress.value as? String, initial, "The original book did not scroll")
        XCTAssertTrue(layoutPicker().label.contains("连续滚动"))
        tap(app.buttons["完成"].firstMatch)

        app.terminate()
        app.launch()
        open()
        let picker = layoutPicker()
        XCTAssertTrue(picker.label.contains("连续滚动"))
        tap(picker)
        tap(app.buttons["单页"].firstMatch)
        tap(app.buttons["完成"].firstMatch)
        let single = NSPredicate { _, _ in
            guard let value = progress.value as? String else { return false }
            return value.range(of: #"^第 [0-9]+ 页，共"#, options: .regularExpression) != nil
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: single, object: nil)], timeout: 20), .completed)
        print("APPLE_MULTILINGUAL_STORED_EPUB_FLOW_PASS swipe, reopen and single-page layout")
    }

    func testMultilingualReaderFollowsPersistedLibraryAppearance() throws {
        try checkMultilingualAppearance()
    }

    func testMultilingualReaderRespondsToSystemAppearance() throws {
        try checkMultilingualAppearance(systemTheme: true)
    }

    private func checkMultilingualAppearance(systemTheme: Bool = false) throws {
        continueAfterFailure = false
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "manifest", withExtension: "json"))
        let samples = try JSONDecoder().decode([Sample].self, from: Data(contentsOf: fixture))
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO"]
        app.launch()

        func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 15), app.debugDescription, file: file, line: line)
            element.tap()
        }

        func paperPixels(_ expected: (Int, Int, Int)) throws -> Int {
            let image = try XCTUnwrap(app.screenshot().image.cgImage)
            let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
            let bitmap = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height,
                                                  bitsPerComponent: 8, bytesPerRow: image.width * 4, space: colorSpace,
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            bitmap.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            let bytes = try XCTUnwrap(bitmap.data).assumingMemoryBound(to: UInt8.self)
            var amount = 0
            for row in stride(from: image.height / 4, to: image.height * 3 / 4, by: 4) {
                for column in stride(from: image.width / 4, to: image.width * 3 / 4, by: 4) {
                    let i = row * bitmap.bytesPerRow + column * 4
                    if abs(Int(bytes[i]) - expected.0) <= 4 && abs(Int(bytes[i + 1]) - expected.1) <= 4 &&
                        abs(Int(bytes[i + 2]) - expected.2) <= 4 { amount += 1 }
                }
            }
            return amount
        }

        func checkNavigationInk() throws {
            func ink(_ button: XCUIElement) throws -> Int {
                let image = try XCTUnwrap(button.screenshot().image.cgImage)
                let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
                let bitmap = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height,
                    bitsPerComponent: 8, bytesPerRow: image.width * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                bitmap.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                let data = try XCTUnwrap(bitmap.data).assumingMemoryBound(to: UInt8.self)
                var darkest = 765, brightest = 0
                for offset in stride(from: 0, to: bitmap.bytesPerRow * image.height, by: 4) {
                    let intensity = Int(data[offset]) + Int(data[offset + 1]) + Int(data[offset + 2])
                    darkest = min(darkest, intensity)
                    brightest = max(brightest, intensity)
                }
                return brightest - darkest
            }
            let previous = app.buttons.matching(NSPredicate(format: "label IN %@", ["上一页", "上一章"])).firstMatch
            let next = app.buttons.matching(NSPredicate(format: "label IN %@", ["下一页", "下一章"])).firstMatch
            XCTAssertTrue(next.wait(for: \.isEnabled, toEqual: true, timeout: 20))
            XCTAssertTrue(previous.exists)
            XCTAssertFalse(previous.isEnabled)
            let active = try ink(next)
            let inactive = try ink(previous)
            XCTAssertGreaterThan(active, 150)
            XCTAssertGreaterThan(inactive * 100, active * 40)
            XCTAssertLessThan(inactive * 100, active * 86)
            print("APPLE_MULTILINGUAL_NAVIGATION_INK_PASS enabled=\(active) disabled=\(inactive)")
        }

        func openBook(_ name: String, _ format: String) throws -> Sample {
            let sample = try XCTUnwrap(samples.first { $0.name == name })
            tap(app.buttons["书库"].firstMatch)
            let title = format == "TXT" ? name : sample.title
            tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", title, format)).firstMatch)
            return sample
        }

        func checkPage(_ marker: String, vertical: Bool, paper: (Int, Int, Int)) throws -> Int {
            let match = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", marker, marker)
            let text = vertical
                ? app.webViews.containing(match).firstMatch
                : app.textViews.matching(match).firstMatch
            XCTAssertTrue(text.waitForExistence(timeout: 20), "Missing visible marker \(marker)")
            XCTAssertTrue(app.frame.intersects(text.frame), "Marker is outside the reader window")
            let deadline = Date().addingTimeInterval(18)
            var pixels = try paperPixels(paper)
            while pixels <= 2000 && Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.25))
                pixels = try paperPixels(paper)
            }
            XCTAssertGreaterThan(pixels, 2000, "\(paper) paper is missing from the reader")
            return pixels
        }

        if systemTheme {
            func request(_ style: String) {
                FileHandle.standardOutput.write(Data("APPLE_MULTILINGUAL_REQUEST_APPEARANCE \(style)\n".utf8))
            }

            func choosePaper(_ name: String) {
                if !app.buttons["排版"].firstMatch.exists { tap(app.buttons["阅读工具"].firstMatch) }
                tap(app.buttons["排版"].firstMatch)
                tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "纸色")).firstMatch)
                tap(app.buttons[name].firstMatch)
                tap(app.buttons["完成"].firstMatch)
            }

            for (name, format) in [("ar-rtl", "TXT"), ("ja-vertical", "EPUB")] {
                let sample = try openBook(name, format)
                let phases: [(String, (Int, Int, Int), () -> Void)] = [
                    ("light", (242, 240, 230), {}),
                    ("dark", (26, 33, 31), { request("dark") }),
                    ("sepia", (237, 222, 191), { choosePaper("护眼") }),
                    ("sepia-in-light", (237, 222, 191), { request("light") }),
                    ("follow-restored", (242, 240, 230), { choosePaper("跟随书库") }),
                ]
                for (phase, expected, action) in phases {
                    action()
                    let pixels = try checkPage(sample.first, vertical: format == "EPUB", paper: expected)
                    print("APPLE_MULTILINGUAL_SYSTEM_THEME_PASS \(name).\(format.lowercased()) \(phase) pixels=\(pixels)")
                }
                tap(app.buttons["返回"].firstMatch)
            }
            return
        }

        for (theme, expected) in [("暖纸书房", (242, 240, 230)), ("清透浅色", (235, 242, 247)), ("墨色夜读", (26, 33, 31))] {
            tap(app.buttons["首页"].firstMatch)
            tap(app.buttons["设置"].firstMatch)
            // The Home toolbar also exposes “书库外观” while the settings sheet animates.
            let appearance = app.buttons["settings-library-appearance"].firstMatch
            XCTAssertTrue(appearance.wait(for: \.isHittable, toEqual: true, timeout: 15))
            tap(appearance)
            tap(app.buttons[theme].firstMatch)
            XCTAssertTrue(appearance.wait(for: \.isHittable, toEqual: true, timeout: 15))
            XCTAssertTrue(appearance.label.contains(theme) || appearance.value as? String == theme)
            tap(app.buttons["完成"].firstMatch)
            app.terminate()
            app.launch()

            tap(app.buttons["首页"].firstMatch)
            tap(app.buttons["设置"].firstMatch)
            XCTAssertTrue(appearance.waitForExistence(timeout: 15))
            XCTAssertTrue(appearance.label.contains(theme) || appearance.value as? String == theme)
            tap(app.buttons["完成"].firstMatch)
            for (name, format) in [("ar-rtl", "TXT"), ("ja-vertical", "EPUB")] {
                let sample = try openBook(name, format)
                let pixels = try checkPage(sample.first, vertical: format == "EPUB", paper: expected)
                try checkNavigationInk()
                print("APPLE_MULTILINGUAL_APPEARANCE_PASS \(name).\(format.lowercased()) \(theme) pixels=\(pixels)")
                tap(app.buttons["返回"].firstMatch)
            }
        }
    }

    func testReleaseReading() throws {
        try checkReleaseReading()
    }

    func testLargeTextReading() throws {
        try checkReleaseReading()
    }

    func testLargeTXTImportColdReopen() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO",
                               "-mobileReaderLayout", "单页", "-readerPaper", "暖纸书房"]
        let progress = app.buttons["阅读进度"].firstMatch
        // Accessibility uses localized number grouping for the final page count.
        let folioPattern = #/第 ([0-9,  ]+) 页，共 ([0-9,  ]+) 页/#

        func tap(_ element: XCUIElement) {
            XCTAssertTrue(element.waitForExistence(timeout: 20), app.debugDescription)
            element.tap()
        }

        func open(_ title: String) -> TimeInterval {
            app.launch()
            tap(app.buttons["书库"].firstMatch)
            let book = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", title, "TXT")).firstMatch
            XCTAssertTrue(book.waitForExistence(timeout: 20), app.debugDescription)
            let started = ProcessInfo.processInfo.systemUptime
            book.tap()
            return started
        }

        @discardableResult
        func waitForBody(_ marker: String) -> XCUIElement {
            let match = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", marker, marker)
            let body = app.textViews.matching(match).firstMatch
            let visible = NSPredicate { _, _ in body.exists && !body.frame.isEmpty && app.windows.firstMatch.frame.intersects(body.frame) }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: visible, object: nil)], timeout: 90),
                           .completed, "Missing visible TXT marker \(marker)\n\(app.debugDescription)")
            return body
        }

        func paintedInk(in body: XCUIElement) throws -> Int {
            let image = try XCTUnwrap(body.screenshot().image.cgImage)
            let buffer = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height,
                                                  bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                                  space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            buffer.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            let bytes = try XCTUnwrap(buffer.data).assumingMemoryBound(to: UInt8.self)
            var ink = 0
            var paper = 0
            var samples = 0
            for row in stride(from: 0, to: image.height, by: 4) {
                for column in stride(from: 0, to: image.width, by: 4) {
                    let offset = row * buffer.bytesPerRow + column * 4
                    let red = bytes[offset], green = bytes[offset + 1], blue = bytes[offset + 2]
                    if red < 110 && green < 110 && blue < 110 { ink += 1 }
                    if red > 205 && green > 205 && blue > 185 { paper += 1 }
                    samples += 1
                }
            }
            XCTAssertGreaterThan(paper, samples / 2, "Expected a light paper background in the reader")
            XCTAssertGreaterThan(ink, 64, "Expected visible dark text on the reader page")
            return ink
        }

        func waitForFolio(page: Int, total: Int? = nil) throws -> Int {
            func numberOfPages() -> Int? {
                guard let value = progress.value as? String, let match = value.firstMatch(of: folioPattern),
                      Int(match.1.filter(\.isNumber)) == page,
                      let count = Int(match.2.filter(\.isNumber)), count > 1000 else { return nil }
                return count
            }
            let ready = NSPredicate { _, _ in
                guard progress.exists, let count = numberOfPages() else { return false }
                return total == nil || count == total
            }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: nil)], timeout: 120),
                           .completed, app.debugDescription)
            return try XCTUnwrap(numberOfPages())
        }

        for title in ["large-txt-multiline", "large-txt-single-line"] {
            let started = open(title)
            let body = waitForBody("潮來潮往")
            let ink = try paintedInk(in: body)
            let paintedMS = Int(((ProcessInfo.processInfo.systemUptime - started) * 1000).rounded())
            let count = try waitForFolio(page: 1)
            let stableMS = Int(((ProcessInfo.processInfo.systemUptime - started) * 1000).rounded())
            print("APPLE_MULTILINGUAL_LARGE_TXT_TIMING \(title).txt painted-body=\(paintedMS)ms stable-folio=\(stableMS)ms ink-samples=\(ink)")
            tap(progress)
            let input = app.textFields["页码"].firstMatch
            tap(input)
            let existing = try XCTUnwrap(input.value as? String)
            input.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count) + String(count))
            tap(app.buttons["前往"].firstMatch)
            waitForBody("終")
            _ = try waitForFolio(page: count, total: count)
            app.terminate()
            XCTAssertEqual(app.state, .notRunning)

            _ = open(title)
            waitForBody("終")
            _ = try waitForFolio(page: count, total: count)
            app.terminate()
            print("APPLE_MULTILINGUAL_LARGE_TXT_PASS \(title).txt pages=\(count) cold-restored=\(count)")
        }
    }

    func testReflowEPUBAdjacentSearchBatches() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-resumeOnLaunch", "NO",
                               "-readerEPUBDefaultLayout", "单页"]
        app.launch()

        func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 15), app.debugDescription, file: file, line: line)
            element.tap()
        }
        func visible(_ marker: String, file: StaticString = #filePath, line: UInt = #line) {
            let body = app.textViews.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", marker, marker))
            let hasText = NSPredicate { _, _ in
                body.allElementsBoundByIndex.contains { !$0.frame.isEmpty && app.frame.intersects($0.frame) }
            }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: hasText, object: nil)], timeout: 18),
                           .completed, app.debugDescription, file: file, line: line)
        }
        func openFind() {
            let find = app.buttons["Find"].firstMatch
            if !find.isHittable { tap(app.buttons["Reading Tools"].firstMatch) }
            tap(find)
        }

        tap(app.buttons["Library"].firstMatch)
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "EPUB Find Step Ledger")).firstMatch)
        visible("Find step opening anchor.")
        let progress = app.buttons["Reading Progress"].firstMatch
        let settled = NSPredicate { _, _ in
            guard let label = progress.value as? String else { return false }
            return label.contains(" of ") && !label.contains("paginating")
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: settled, object: nil)], timeout: 25),
                       .completed, app.debugDescription)
        openFind()
        let input = app.textFields["Keyword or page number"].firstMatch
        tap(input)
        input.typeText("HarborStep\n")
        tap(app.buttons["More Results"].firstMatch)
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Match 251")).firstMatch)
        visible("Crossing marker B251")
        print("APPLE_MULTILINGUAL_EPUB_FIND_STEP_BASELINE reflow selected-source")

        let previous = app.buttons["Previous Match"].firstMatch
        XCTAssertTrue(previous.waitForExistence(timeout: 8), "Previous Match is missing from the native reading controls")
        tap(previous)
        visible("Boundary marker A250")
        tap(app.buttons["Next Match"].firstMatch)
        visible("Crossing marker B251")
        openFind()
        let retained = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Match 251")).firstMatch
        XCTAssertTrue(retained.waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertTrue(retained.isHittable && retained.isSelected, app.debugDescription)
        tap(app.buttons["Close"].firstMatch)
        tap(app.buttons["Return"].firstMatch)
        visible("Boundary marker A250")
        tap(app.buttons["Return"].firstMatch)
        visible("Crossing marker B251")
        tap(app.buttons["Return"].firstMatch)
        visible("Find step opening anchor.")
        print("APPLE_MULTILINGUAL_EPUB_FIND_STEP_PASS reflow-batches")
    }

    func searchPaintPixels(in body: XCUIElement) throws -> Int {
        let image = try XCTUnwrap(body.screenshot().image.cgImage)
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height,
                                               bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                               space: colorSpace,
                                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        var count = 0
        for offset in stride(from: 0, to: context.bytesPerRow * image.height, by: 4) {
            let red = Int(bytes[offset]), green = Int(bytes[offset + 1]), blue = Int(bytes[offset + 2])
            if (162...222).contains(red), (178...235).contains(green), green >= red + 8, green >= blue + 7 {
                count += 1
            }
        }
        return count
    }

    func testOriginalScriptSearch() throws {
        try checkReleaseReading(searchOnly: true)
    }

    func testReaderFindRestoresSelectedRowAndBackAnchors() {
        continueAfterFailure = false
        let app = XCUIApplication()
        // iOS 18.1 can crash in XCTAutomationSupport's logging callback while
        // snapshotting the long result list repeatedly within one session.
        if #unavailable(iOS 18.2) { app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable" }
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO",
                               "-mobileReaderLayout", "单页", "-readerTXTDefaultLayout", "单页"]
        app.launch()

        func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 12), app.debugDescription, file: file, line: line)
            if element.isHittable { element.tap() }
            else { element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        }
        let field = app.textFields["关键词或页码"].firstMatch
        let previous = app.buttons["上一批结果"].firstMatch
        func openFind() {
            let find = app.buttons["查找"].firstMatch
            if !find.isHittable { tap(app.buttons["阅读工具"].firstMatch) }
            tap(find)
            XCTAssertTrue(app.navigationBars["查找"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        }
        func row(_ number: Int) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "匹配 \(number)")).firstMatch
        }
        func scrollToRow(_ number: Int) {
            let target = row(number)
            let bar = app.navigationBars["查找"].firstMatch
            let sheet = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 1))
            // A partially exposed result at the sheet edge can be reported as
            // hittable even when the synthesized tap lands in the bottom inset.
            func visibleRow() -> Bool {
                guard target.exists, target.isHittable else { return false }
                let frame = target.frame
                return frame.minY > bar.frame.maxY && frame.maxY < app.frame.maxY - 80
            }
            for _ in 0..<12 where !visibleRow() {
                let distance = min(220, app.frame.maxY - bar.frame.maxY - 36)
                let start = sheet.withOffset(CGVector(dx: 0, dy: distance))
                let end = sheet.withOffset(CGVector(dx: 0, dy: 28))
                start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.15)
            }
            XCTAssertTrue(visibleRow(), "Could not reach Find match \(number). \(app.debugDescription)")
        }
        func expectBody(_ marker: String, file: StaticString = #filePath, line: UInt = #line) {
            let match = NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", marker, marker)
            let text = app.textViews.matching(match).firstMatch
            XCTAssertTrue(text.waitForExistence(timeout: 18),
                          "Missing visible reading marker \(marker). \(app.textViews.debugDescription)", file: file, line: line)
            XCTAssertTrue(app.frame.intersects(text.frame), "Reading marker \(marker) is outside the reader", file: file, line: line)
        }

        let opening = "Starting harbor passage."
        tap(app.buttons["书库"].firstMatch)
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                             "find-continuity", "TXT")).firstMatch)
        expectBody(opening)
        let progress = app.buttons["阅读进度"].firstMatch
        let settled = NSPredicate { _, _ in (progress.value as? String)?.contains("共") == true }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: settled, object: nil)], timeout: 20), .completed)

        openFind()
        tap(field)
        field.typeText("Q")
        XCTAssertEqual(field.value as? String, "Q")
        // A hardware keyboard can leave an offscreen Search button in the accessibility tree.
        field.typeText("\n")
        tap(app.buttons["更多结果"].firstMatch)
        XCTAssertTrue(previous.waitForExistence(timeout: 15))
        let selected = row(271)
        XCTAssertFalse(selected.isHittable, "The fixture did not put the selected result outside the initial batch viewport")
        scrollToRow(271)
        tap(selected)
        expectBody("Q271")

        openFind()
        let selectedVisible = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in selected.isHittable }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [selectedVisible], timeout: 12), .completed,
                       "Reopened Find did not restore selected match 271 into the visible viewport")
        XCTAssertTrue(previous.exists, "Reopened Find lost its second batch")
        XCTAssertTrue(selected.isSelected, "Reopened Find did not mark the selected hit")
        scrollToRow(291)
        tap(row(291))
        expectBody("Q291")
        let back = app.buttons["返回原位"].firstMatch
        let forward = app.buttons["回到跳转位置"].firstMatch
        XCTAssertFalse(forward.exists)
        tap(back)
        expectBody("Q271")
        XCTAssertTrue(forward.isHittable && back.isHittable)
        XCTAssertFalse(forward.frame.intersects(back.frame))
        openFind()
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in selected.isHittable }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 12), .completed)
        XCTAssertTrue(selected.isSelected)
        tap(selected)
        XCTAssertTrue(app.navigationBars["查找"].firstMatch.waitForNonExistence(timeout: 10))
        expectBody("Q271")
        tap(forward)
        expectBody("Q291")
        tap(back)
        expectBody("Q271")
        print("APPLE_MULTILINGUAL_FIND_RESELECT_PASS 271 271 291 271")
        tap(back)
        expectBody(opening)
        XCTAssertFalse(back.exists)
        tap(forward)
        expectBody("Q271")
        tap(forward)
        expectBody("Q291")
        XCTAssertFalse(forward.exists)
        tap(back)
        expectBody("Q271")
        openFind()
        scrollToRow(281)
        tap(row(281))
        XCTAssertTrue(app.navigationBars["查找"].firstMatch.waitForNonExistence(timeout: 10), app.debugDescription)
        expectBody("Q281")
        XCTAssertFalse(forward.exists, "A new jump must discard the previous branch")
        tap(back)
        expectBody("Q271")
        tap(forward)
        expectBody("Q281")
        print("APPLE_MULTILINGUAL_FIND_FORWARD_PASS opening 271 291 271 281 271 281")
        // Walk the replacement branch by keyboard, including one extra press at each end.
        func follow(_ key: String, to marker: String, hasBack: Bool, hasForward: Bool,
                    file: StaticString = #filePath, line: UInt = #line) {
            app.typeKey(key, modifierFlags: .command)
            expectBody(marker, file: file, line: line)
            XCTAssertEqual(back.exists, hasBack, file: file, line: line)
            XCTAssertEqual(forward.exists, hasForward, file: file, line: line)
        }
        follow("]", to: "Q281", hasBack: true, hasForward: false)
        follow("[", to: "Q271", hasBack: true, hasForward: true)
        follow("[", to: opening, hasBack: false, hasForward: true)
        follow("[", to: opening, hasBack: false, hasForward: true)
        follow("]", to: "Q271", hasBack: true, hasForward: true)
        follow("]", to: "Q281", hasBack: true, hasForward: false)
        follow("]", to: "Q281", hasBack: true, hasForward: false)
        print("APPLE_FIND_HISTORY_KEYS_PASS 281 271 opening opening 271 281 281")
        print("APPLE_MULTILINGUAL_FIND_CONTINUITY_PASS 271 291 271 opening")
    }

    func testProgressScrubber() throws {
        try checkReleaseReading(scrubOnly: true)
    }

    func testOriginalScriptSystemSplit() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        try checkReleaseReading(splitOnly: true)
    }

    func testPrepareReadingForInPlaceUpdate() throws {
        try checkReleaseReading(updatePhase: "BEFORE")
    }

    func testRestoreReadingAfterInPlaceUpdate() throws {
        try checkReleaseReading(updatePhase: "AFTER")
    }

    private func checkReleaseReading(searchOnly: Bool = false, splitOnly: Bool = false, scrubOnly: Bool = false,
                                     updatePhase: String? = nil) throws {
        continueAfterFailure = false
        func capturePage(_ filename: String, _ phase: String) throws {
            guard let path = ProcessInfo.processInfo.environment["SEAREADER_READER_SCREENSHOTS"] else { return }
            let directory = URL(fileURLWithPath: path, isDirectory: true)
            let name = URL(fileURLWithPath: filename).lastPathComponent
            let file = directory.appendingPathComponent("\(name)-\(phase).png")
            try XCUIScreen.main.screenshot().pngRepresentation.write(to: file, options: .atomic)
        }
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "manifest", withExtension: "json"),
                                    "Run native/tests/verify_apple_multilingual.py to generate the samples.")
        let samples = try JSONDecoder().decode([Sample].self, from: Data(contentsOf: fixture))
        XCTAssertEqual(samples.count, 6)

        let app = XCUIApplication()
        let facing = UIDevice.current.userInterfaceIdiom == .pad
        // Repeated AX queries on iOS 18.1 can crash XCTAutomationSupport's
        // runtime_issue_os_log_fault_callback when the log stream is quarantined.
        if #unavailable(iOS 18.2) { app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable" }
        if splitOnly, #available(iOS 26, *) {
            let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
            settings.launch()
            let multitasking = settings.buttons["com.apple.settings.multitaskingAndGestures"].firstMatch
            XCTAssertTrue(multitasking.waitForExistence(timeout: 15), settings.debugDescription)
            multitasking.tap()
            let windowed = settings.buttons["com.apple.settings.multitaskingAndGestures.windowedApps"].firstMatch
            XCTAssertTrue(windowed.waitForExistence(timeout: 15), settings.debugDescription)
            if !windowed.isSelected { windowed.tap() }
        }
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO",
                               "-mobileReaderLayout", facing ? "双页" : "单页",
                               "-readerPaper", "暖纸书房"]
        app.launch()
        let progress = app.buttons["阅读进度"].firstMatch

        func rotate(_ orientation: UIDeviceOrientation) {
            XCUIDevice.shared.orientation = orientation
            let resized = NSPredicate { _, _ in (app.frame.width > app.frame.height) == orientation.isLandscape }
            let expectation = XCTNSPredicateExpectation(predicate: resized, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 15), .completed)
        }

        func status() -> String { progress.value as? String ?? "" }
        func totalPages(_ value: String) -> String? {
            value.range(of: #"共 [0-9]+ 页"#, options: .regularExpression).map { value[$0].filter(\.isNumber) }
        }
        func waitForStatus(file: StaticString = #filePath, line: UInt = #line,
                           _ predicate: @escaping (String) -> Bool) -> String {
            let match = NSPredicate { _, _ in progress.exists && predicate(status()) }
            let expectation = XCTNSPredicateExpectation(predicate: match, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 20), .completed,
                           "Reading progress: \(status())\n\(app.debugDescription)", file: file, line: line)
            return status()
        }
        func waitForMarker(_ marker: String, textViewOnly: Bool = false) {
            let visible = NSPredicate { _, _ in
                // WebKit can replace its accessibility tree between a query and a frame read.
                // Match text and geometry from the same window snapshot on each poll.
                guard let window = try? app.windows.firstMatch.snapshot() else { return false }
                func containsMarker(_ node: XCUIElementSnapshot) -> Bool {
                    if node.elementType == .textView || (!textViewOnly && node.elementType == .staticText),
                       !node.frame.intersection(window.frame).isEmpty,
                       node.label.contains(marker) || (node.value as? String)?.contains(marker) == true {
                        return true
                    }
                    return node.children.contains(where: containsMarker)
                }
                return containsMarker(window)
            }
            let expectation = XCTNSPredicateExpectation(predicate: visible, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 15), .completed,
                           "Missing visible marker \(marker)\n\(app.debugDescription)")
        }
        func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 15), element.debugDescription, file: file, line: line)
            element.tap()
        }
        func open(_ title: String, format: String) {
            tap(app.buttons["书库"].firstMatch)
            let match = NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", title, format.uppercased())
            let book = app.buttons.matching(match).firstMatch
            for _ in 0..<7 where !book.isHittable { app.swipeUp() }
            tap(book)
        }
        func searchMarkPixels(around marker: String, vertical: Bool) throws -> Int {
            let matchedText = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", marker, marker)
            let body = vertical
                ? app.webViews.containing(matchedText).firstMatch
                : app.textViews.matching(matchedText).firstMatch
            XCTAssertTrue(body.waitForExistence(timeout: 15))
            return try self.searchPaintPixels(in: body)
        }

        func paste(_ text: String, into field: XCUIElement, replacing current: String = "") {
            tap(field)
            if !current.isEmpty {
                field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
            }
            UIPasteboard.general.string = text
            field.press(forDuration: 1)
            let paste = app.descendants(matching: .any).matching(
                NSPredicate(format: "label == %@ OR label == %@", "粘贴", "Paste")).firstMatch
            tap(paste)
            let allow = app.alerts.buttons.matching(
                NSPredicate(format: "label == %@ OR label == %@", "允许粘贴", "Allow Paste")).firstMatch
            if allow.waitForExistence(timeout: 2) { allow.tap() }
        }

        func jump(to page: String) throws {
            tap(progress)
            let field = app.textFields["页码"].firstMatch
            tap(field)
            let existing = try XCTUnwrap(field.value as? String)
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count) + page)
            XCTAssertEqual(field.value as? String, page, "Entered page did not match requested page")
            let confirm = app.buttons["前往"].firstMatch
            // The field value can be published before SwiftUI updates its sibling button.
            // Do not send another keystroke or dismiss the keyboard to make the jump pass.
            if !confirm.isEnabled || !confirm.isHittable {
                print("APPLE_PAGE_CONFIRM_PENDING page=\(page) enabled=\(confirm.isEnabled) hittable=\(confirm.isHittable)")
                let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    confirm.exists && confirm.isEnabled && confirm.isHittable
                }, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed,
                               "Page confirmation unavailable for \(page)\n\(app.debugDescription)")
            }
            XCTAssertEqual(field.value as? String, page)
            XCTAssertTrue(confirm.isEnabled && confirm.isHittable, "Page confirmation unavailable for \(page)")
            tap(confirm)
            XCTAssertTrue(field.waitForNonExistence(timeout: 8), "Page panel remained open for \(page)")
        }

        func openSavedMarks() {
            let marks = app.buttons["标注"].firstMatch
            if !marks.exists { tap(app.buttons["阅读工具"].firstMatch) }
            tap(marks)
        }

        func revealAnnotation(_ target: XCUIElement, backwards: Bool = false,
                              file: StaticString = #filePath, line: UInt = #line) {
            if target.waitForExistence(timeout: 1), target.isHittable { return }
            let list = app.collectionViews.firstMatch
            XCTAssertTrue(list.waitForExistence(timeout: 5), app.debugDescription, file: file, line: line)
            for _ in 0..<8 {
                if target.exists && target.isHittable { return }
                let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: backwards ? 0.3 : 0.75))
                start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: backwards ? 160 : -160)))
            }
            XCTAssertTrue(target.exists && target.isHittable, app.debugDescription, file: file, line: line)
        }

        func checkSystemSplit(marker: String, filename: String, chapter: String) {
            let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
            let width = app.frame.width
            func chooseMultitasking(_ label: String) {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
                    .withOffset(CGVector(dx: 0, dy: 8)).tap()
                let choice = app.buttons[label].firstMatch
                if choice.waitForExistence(timeout: 3) { choice.tap() }
                else { tap(home.buttons[label].firstMatch) }
            }
            func waitForWidth(_ matches: @escaping (CGFloat) -> Bool) {
                let condition = NSPredicate { _, _ in matches(app.frame.width) }
                XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: condition, object: nil)],
                                             timeout: 20), .completed)
            }

            let closeDirectory = app.buttons["关闭目录"].firstMatch
            let contents = app.buttons["目录"].firstMatch
            let currentChapter = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", chapter)).firstMatch
            func waitForSelectedChapter() {
                let selected = NSPredicate { _, _ in currentChapter.exists && currentChapter.isSelected }
                XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: selected, object: nil)],
                                             timeout: 15), .completed, app.debugDescription)
            }

            waitForMarker(marker)
            if !contents.exists { tap(app.buttons["阅读工具"].firstMatch) }
            tap(contents)
            XCTAssertTrue(closeDirectory.waitForExistence(timeout: 15))
            waitForSelectedChapter()
            let safariIcon = home.icons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "Safari")).firstMatch
            if #available(iOS 26, *) {
                let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1))
                    .withOffset(CGVector(dx: 0, dy: -3))
                bottom.press(forDuration: 0.05,
                             thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.89)),
                             withVelocity: .slow, thenHoldForDuration: 0.25)
                XCTAssertTrue(safariIcon.waitForExistence(timeout: 10), home.debugDescription)
                safariIcon.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                    .press(forDuration: 0.4,
                           thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.995, dy: 0.5)),
                           withVelocity: .slow, thenHoldForDuration: 0.8)
                if app.frame.width >= width - 100 {
                    let window = safari.windows.firstMatch
                    XCTAssertTrue(window.waitForExistence(timeout: 10), safari.debugDescription)
                    window.coordinate(withNormalizedOffset: .zero)
                        .withOffset(CGVector(dx: 42, dy: 40)).press(forDuration: 0.7)
                    let tile = NSPredicate(format: "label CONTAINS[c] %@ OR label CONTAINS %@", "Left and Right", "左右")
                    let safariTile = safari.buttons.matching(tile).firstMatch
                    if safariTile.exists { safariTile.tap() }
                    else { tap(home.buttons.matching(tile).firstMatch) }
                }
            } else {
                chooseMultitasking("分屏浏览")
                XCTAssertTrue(safariIcon.waitForExistence(timeout: 15), home.debugDescription)
                safariIcon.tap()
            }
            waitForWidth { $0 > 0 && $0 < width - 100 }
            XCTAssertTrue(safari.exists)
            let splitWidth = app.frame.width
            _ = waitForStatus { $0.contains(chapter) && totalPages($0) != nil }
            // A TXT heading can be the last line of the narrower page. Match the body, not the folio.
            if filename.hasSuffix(".txt") { waitForMarker(chapter, textViewOnly: true) }
            else { waitForMarker(marker) }
            XCTAssertFalse(closeDirectory.exists)
            if !contents.exists { tap(app.buttons["阅读工具"].firstMatch) }
            tap(contents)
            let directoryPanel = app.navigationBars["目录"].firstMatch
            if !directoryPanel.waitForExistence(timeout: 3) {
                // The first tap can activate the reader's window after tiling with Safari.
                contents.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
            XCTAssertTrue(directoryPanel.waitForExistence(timeout: 10), app.debugDescription)
            waitForSelectedChapter()
            tap(currentChapter)
            _ = waitForStatus { $0.contains(chapter) && totalPages($0) != nil }
            if #available(iOS 26, *) {
                let zoom = NSPredicate(format: "label IN %@", ["Zoom", "缩放", "Full Screen", "全屏幕", "全屏"])
                app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: 42, dy: 40)).tap()
                let visibleZoom = app.buttons.matching(zoom).firstMatch
                if visibleZoom.exists {
                    visibleZoom.tap()
                } else {
                    tap(home.buttons.matching(zoom).firstMatch)
                }
                safari.terminate()
            } else {
                chooseMultitasking("全屏幕")
            }
            waitForWidth { abs($0 - width) < 2 }
            _ = waitForStatus { $0.contains(chapter) && totalPages($0) != nil }
            if #available(iOS 26, *) { XCTAssertTrue(progress.isHittable) }
            XCTAssertTrue(closeDirectory.waitForExistence(timeout: 15))
            waitForSelectedChapter()
            tap(closeDirectory)
            waitForMarker(marker)
            print("APPLE_MULTILINGUAL_DOCKED_SPLIT_PASS \(filename)")
            print("APPLE_MULTILINGUAL_SPLIT_PASS \(filename) width=\(Int(width))/\(Int(splitWidth))/\(Int(app.frame.width))")
        }

        for sample in samples {
            for format in ["txt", "epub"] {
                let title = format == "txt" ? sample.name : sample.title
                let filename = "\(sample.name).\(format)"
                if (splitOnly || scrubOnly) && !["ja-vertical.epub", "ar-rtl.txt", "ar-rtl.epub", "zh-hant-big5.txt"].contains(filename) {
                    continue
                }
                if searchOnly && !["ja-vertical.epub", "ar-rtl.txt", "ar-rtl.epub"].contains(filename) { continue }
                if let updatePhase {
                    let updateSample = try XCTUnwrap(ProcessInfo.processInfo.environment["SEAREADER_TEST_UPDATE_SAMPLE"])
                    guard filename == updateSample else { continue }
                    let memo = "UpgradeMemo" + sample.name.filter { $0.isLetter }
                    open(title, format: format)
                    if updatePhase == "BEFORE" {
                        let opening = waitForStatus { totalPages($0) != nil }
                        waitForMarker(sample.first)
                        openSavedMarks()
                        tap(app.buttons["添加书签"].firstMatch)
                        let savedLabel = try XCTUnwrap(ProcessInfo.processInfo.environment["SEAREADER_TEST_BOOKMARK_LABEL"])
                        XCTAssertTrue(app.buttons[savedLabel].firstMatch.waitForExistence(timeout: 8))
                        let multiline = app.textViews["页笔记"].firstMatch
                        let field = multiline.exists ? multiline : app.textFields["页笔记"].firstMatch
                        tap(field)
                        field.typeText(memo)
                        tap(app.buttons["保存笔记"].firstMatch)
                        tap(app.buttons["完成"].firstMatch)
                        try jump(to: XCTUnwrap(totalPages(opening)))
                    }
                    let ending = waitForStatus {
                        $0.contains(sample.headings[1]) &&
                        $0.range(of: #"第 (?:[0-9]+[–-])?([0-9]+) 页，共 \1 页"#, options: .regularExpression) != nil
                    }
                    waitForMarker(sample.last)
                    if updatePhase == "AFTER" {
                        openSavedMarks()
                        let bookmark = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label BEGINSWITH %@",
                                                            "bookmark-row-", "第 1 页")).firstMatch
                        revealAnnotation(bookmark)
                        tap(bookmark)
                        waitForMarker(sample.first)
                        try jump(to: XCTUnwrap(totalPages(ending)))
                        waitForMarker(sample.last)
                        _ = waitForStatus { $0 == ending }
                        openSavedMarks()
                        let search = app.textFields["搜索摘录或笔记"].firstMatch
                        revealAnnotation(search)
                        tap(search)
                        search.typeText("AbsentMemo\n")
                        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 8))
                        revealAnnotation(app.staticTexts["没有匹配的标注"].firstMatch)
                        XCTAssertTrue(app.staticTexts["没有匹配的标注"].firstMatch.waitForExistence(timeout: 8))
                        revealAnnotation(search, backwards: true)
                        tap(search)
                        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "AbsentMemo".count) + memo + "\n")
                        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 8))
                        let result = app.buttons.matching(NSPredicate(
                            format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "bookmark-row-", memo
                        )).firstMatch
                        revealAnnotation(result)
                        tap(result)
                        XCTAssertTrue(search.waitForNonExistence(timeout: 8))
                        waitForMarker(sample.first)
                        try jump(to: XCTUnwrap(totalPages(ending)))
                        waitForMarker(sample.last)
                        _ = waitForStatus { $0 == ending }
                        print("APPLE_UPGRADE_NOTE_PASS \(filename)")
                        openSavedMarks()
                        revealAnnotation(search)
                        tap(search)
                        let selectionMemo = "SelectionMemo" + sample.name.filter { $0.isLetter }
                        XCTAssertNotEqual(search.value as? String, memo)
                        search.typeText(selectionMemo)
                        XCTAssertEqual(search.value as? String, selectionMemo)
                        search.typeText("\n")
                        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 8))
                        let selection = app.buttons.matching(NSPredicate(
                            format: "label CONTAINS %@ AND label CONTAINS %@ AND value == %@",
                            format == "txt" ? sample.second : sample.headings[1], selectionMemo, "无高亮"
                        )).firstMatch
                        revealAnnotation(selection)
                        tap(selection)
                        XCTAssertTrue(search.waitForNonExistence(timeout: 8))
                        waitForMarker(sample.second)
                        _ = waitForStatus { $0.contains(sample.headings[1]) && $0 != ending }
                        try jump(to: XCTUnwrap(totalPages(ending)))
                        waitForMarker(sample.last)
                        _ = waitForStatus { $0 == ending }
                        print("APPLE_UPGRADE_SELECTION_PASS \(filename)")
                    }
                    app.terminate()
                    print("APPLE_MULTILINGUAL_UPDATE_\(updatePhase) \(filename) \(ending)")
                    return
                }
                print("APPLE_MULTILINGUAL_START \(filename)")
                if searchOnly { rotate(.portrait) }
                open(title, format: format)
                var origin = waitForStatus { totalPages($0) != nil }
                waitForMarker(sample.first)
                if let directory = ProcessInfo.processInfo.environment["SEAREADER_PAGE_ROUNDTRIP"] {
                    try recordRoundTrip(app: app, progress: progress, filename: filename, facing: facing,
                                        directory: URL(fileURLWithPath: directory))
                    app.terminate()
                    app.launch()
                    continue
                }
                if scrubOnly {
                    let total = try XCTUnwrap(totalPages(origin))
                    let slider = app.sliders["reader-page-scrubber"].firstMatch
                    let field = app.textFields["页码"].firstMatch
                    tap(progress)
                    XCTAssertTrue(slider.waitForExistence(timeout: 8), "No page scrubber in \(filename)")
                    let initial = try XCTUnwrap(field.value as? String)
                    slider.adjust(toNormalizedSliderPosition: 0.5)
                    let pending = try XCTUnwrap(field.value as? String)
                    XCTAssertNotEqual(pending, initial)
                    XCTAssertNotEqual(pending, total)
                    tap(app.buttons["取消"].firstMatch)
                    _ = waitForStatus { $0 == origin }
                    waitForMarker(sample.first)
                    XCTAssertFalse(app.buttons["返回原位"].firstMatch.exists)

                    tap(progress)
                    XCTAssertTrue(slider.waitForExistence(timeout: 8))
                    XCTAssertEqual(field.value as? String, initial)
                    slider.adjust(toNormalizedSliderPosition: 1)
                    XCTAssertEqual(field.value as? String, total)
                    tap(app.buttons["前往"].firstMatch)
                    waitForMarker(sample.last)
                    let ending = waitForStatus { $0 != origin && totalPages($0) == total }
                    if filename == "ja-vertical.epub" { XCTAssertTrue(ending.contains("原书 23")) }
                    tap(app.buttons["返回原位"].firstMatch)
                    _ = waitForStatus { $0 == origin }
                    waitForMarker(sample.first)
                    XCTAssertFalse(app.buttons["返回原位"].firstMatch.exists)

                    try jump(to: total)
                    _ = waitForStatus { $0 == ending }
                    waitForMarker(sample.last)
                    print("APPLE_MULTILINGUAL_PROGRESS_SCRUBBER_PASS \(filename) opening=\(origin) ending=\(ending)")
                    app.terminate()
                    app.launch()
                    continue
                }
                if searchOnly {
                    tap(app.buttons["阅读工具"].firstMatch)
                    tap(app.buttons["查找"].firstMatch)
                    paste(sample.last, into: app.textFields["关键词或页码"].firstMatch)
                    let hit = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", sample.last)).firstMatch
                    tap(hit)
                    waitForMarker(sample.last)
                    _ = waitForStatus { $0 != origin && totalPages($0) != nil }
                    let vertical = sample.name == "ja-vertical"
                    let marked = try searchMarkPixels(around: sample.last, vertical: vertical)
                    XCTAssertGreaterThan(marked, 80, "Search match is not visibly marked before rotation")

                    rotate(.landscapeLeft)
                    _ = waitForStatus { totalPages($0) != nil }
                    waitForMarker(sample.last)
                    let rotatedMark = try searchMarkPixels(around: sample.last, vertical: vertical)
                    XCTAssertGreaterThan(rotatedMark, 80, "Search match lost its visible mark after rotation")
                    try jump(to: "1")
                    waitForMarker(sample.first)
                    rotate(.portrait)
                    _ = waitForStatus { $0 == origin }
                    waitForMarker(sample.first)

                    tap(app.buttons["返回原位"].firstMatch)
                    _ = waitForStatus { $0 != origin && totalPages($0) != nil }
                    waitForMarker(sample.last)
                    let historicalMark = try searchMarkPixels(around: sample.last, vertical: vertical)
                    XCTAssertGreaterThan(historicalMark, 80, "Returning to the search result lost its visible mark")

                    tap(app.buttons["返回原位"].firstMatch)
                    _ = waitForStatus { $0 == origin }
                    waitForMarker(sample.first)
                    let returned = try searchMarkPixels(around: sample.first, vertical: vertical)
                    XCTAssertLessThan(returned, 80, "Returning to the opening left search color in the reader")
                    print("APPLE_MULTILINGUAL_SEARCH_MARK_PASS \(filename) pixels=\(marked)/\(rotatedMark)/\(historicalMark)/\(returned)")
                    print("APPLE_MULTILINGUAL_SEARCH_ROTATION_PASS \(filename)")
                    if sample.name == "ar-rtl" {
                        let total = try XCTUnwrap(totalPages(origin))
                        let script = Array(format == "txt" ? "٠١٢٣٤٥٦٧٨٩" : "۰۱۲۳۴۵۶۷۸۹")
                        let localized = String(total.compactMap { $0.wholeNumberValue.map { script[$0] } })
                        tap(progress)
                        let pageInput = app.textFields["页码"].firstMatch
                        XCTAssertTrue(pageInput.waitForExistence(timeout: 15))
                        let currentPage = try XCTUnwrap(pageInput.value as? String)
                        paste(localized, into: pageInput, replacing: currentPage)
                        tap(app.buttons["前往"].firstMatch)
                        waitForMarker(sample.last)
                        tap(app.buttons["返回原位"].firstMatch)
                        _ = waitForStatus { $0 == origin }

                        if !app.buttons["查找"].firstMatch.exists { tap(app.buttons["阅读工具"].firstMatch) }
                        tap(app.buttons["查找"].firstMatch)
                        let query = app.textFields["关键词或页码"].firstMatch
                        XCTAssertTrue(query.waitForExistence(timeout: 15))
                        let clear = app.buttons["reader-find-clear"].firstMatch
                        if clear.exists { tap(clear) }
                        paste(localized, into: query)
                        XCTAssertEqual(query.value as? String, localized)
                        tap(app.buttons["前往第 \(total) 页"].firstMatch)
                        waitForMarker(sample.last)
                        tap(app.buttons["返回原位"].firstMatch)
                        _ = waitForStatus { $0 == origin }
                        waitForMarker(sample.first)
                        print("APPLE_MULTILINGUAL_PAGE_DIGITS_PASS \(filename)")
                    }
                    app.terminate()
                    app.launch()
                    print("APPLE_MULTILINGUAL_SEARCH_PASS \(filename)")
                    continue
                }
                // Check both the device folio and the exact printed label. Equality with
                // a previously captured status alone would also accept a missing label.
                func checkVerticalFolio(_ status: String, chapter: Int) {
                    guard filename == "ja-vertical.epub" else { return }
                    let printed = chapter == 0 ? "12" : "23"
                    XCTAssertTrue(status.hasSuffix("，原书 \(printed)，\(sample.headings[chapter])"), status)
                }
                checkVerticalFolio(origin, chapter: 0)
                let openingFolio = origin.prefix { $0 != "，" }
                try capturePage(filename, "opening")
                tap(app.buttons["下一页"].firstMatch)
                let nextFolio = waitForStatus { !$0.hasPrefix(openingFolio + "，") && totalPages($0) != nil }
                checkVerticalFolio(nextFolio, chapter: 0)
                tap(app.buttons["上一页"].firstMatch)
                // The first display can repaginate when the original-page label changes the footer height.
                origin = waitForStatus { $0.hasPrefix(openingFolio + "，") && totalPages($0) != nil }
                waitForMarker(sample.first)

                tap(app.buttons["阅读工具"].firstMatch)
                tap(app.buttons["目录"].firstMatch)
                let chapterTitle = try XCTUnwrap(sample.headings.last)
                let chapter = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", chapterTitle)).firstMatch
                tap(chapter)
                let closeDirectory = app.buttons["关闭目录"].firstMatch
                if closeDirectory.exists { closeDirectory.tap() }
                let chapterFolio = waitForStatus { $0.contains(chapterTitle) && totalPages($0) != nil }
                checkVerticalFolio(chapterFolio, chapter: 1)
                waitForMarker(chapterTitle)
                if splitOnly {
                    checkSystemSplit(marker: sample.second, filename: filename, chapter: chapterTitle)
                    // A fresh process keeps each sample independent of the prior WebViews and AX logging.
                    app.terminate()
                    app.launch()
                    continue
                }
                tap(app.buttons["返回原位"].firstMatch)
                _ = waitForStatus { $0 == origin }
                waitForMarker(sample.first)
                print("APPLE_MULTILINGUAL_CHAPTER_PASS \(filename)")

                let total = try XCTUnwrap(totalPages(origin))
                try jump(to: total)
                waitForMarker(sample.last)
                let ending = waitForStatus { totalPages($0) == total && $0 != origin }
                checkVerticalFolio(ending, chapter: 1)
                tap(app.buttons["返回原位"].firstMatch)
                _ = waitForStatus { $0 == origin }
                waitForMarker(sample.first)

                try jump(to: total)
                _ = waitForStatus { $0 == ending }
                waitForMarker(sample.last)
                app.terminate()
                app.launch()
                open(title, format: format)
                let restored = waitForStatus { $0 == ending }
                checkVerticalFolio(restored, chapter: 1)
                waitForMarker(sample.last)
                try capturePage(filename, "restored")

                try jump(to: "1")
                _ = waitForStatus { $0 == origin }
                waitForMarker(sample.first)
                app.terminate()
                app.launch()
                print("APPLE_MULTILINGUAL_PASS \(filename) opening=\(origin) ending=\(ending) cold-restored=\(restored)")
            }
        }
    }
}
