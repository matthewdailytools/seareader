import Foundation

private struct ExchangeCheckError: Error { let check: String }

@MainActor
enum WindowsReadingExchangeTests {
    static func run(fixtures: URL) async throws {
        if let directory = ProcessInfo.processInfo.environment["SEAREADER_APPLE_EPUB_EXCHANGE_FIXTURES"] {
            try await verifyAppleEPUBDefaults(from: URL(fileURLWithPath: directory), fixtures: fixtures)
        }
        if let mobileExchange = ProcessInfo.processInfo.environment["SEAREADER_ANDROID_EPUB_HIGHLIGHTS"],
           let mobileBook = ProcessInfo.processInfo.environment["SEAREADER_ANDROID_EPUB_BOOK"] {
            try await verifyAndroidEPUBHighlights(book: URL(fileURLWithPath: mobileBook),
                                                 exchange: URL(fileURLWithPath: mobileExchange), fixtures: fixtures)
        }
        if let mobileExchange = ProcessInfo.processInfo.environment["SEAREADER_ANDROID_EPUB_RESUME"],
           let mobileBook = ProcessInfo.processInfo.environment["SEAREADER_ANDROID_EPUB_BOOK"] {
            let library = LibraryStore(directory: fixtures.appendingPathComponent("android-epub-resume"))
            let book = try await library.importBook(URL(fileURLWithPath: mobileBook))
            let input = URL(fileURLWithPath: mobileExchange)
            let wire = try value(WindowsReadingData.read(input).nativeEpubPositions.first { $0.bookId == book.digest })
            let document = try await library.document(for: book)
            let body = document.chapters[1].text as NSString
            let offset = body.range(of: "Harbor ledger marker EPUB 2.").location
            let preview = try await library.previewWindowsReadingData(from: input)
            let report = try await library.importWindowsReadingData(preview)
            let resumed = library.progress(for: book.id)
            try check("macOS restores Android EPUB resume at the unique quotation in chapter two",
                      report.unmappedLocations == 0 && offset != NSNotFound && offset > 0 &&
                      resumed == ReadingPosition(chapter: 1, offset: offset))
            let output = fixtures.appendingPathComponent("android-epub-resume-reexport.json")
            _ = try await library.exportWindowsReadingData(to: output)
            let exported = try WindowsReadingData.read(output).nativeEpubPositions
            try check("macOS re-exports the original portable EPUB resume anchor",
                      exported.contains { $0.bookId == book.digest && $0.position == wire.position })
        }
        let sample = fixtures.appendingPathComponent("exchange-sample.txt")
        try Data("abc".utf8).write(to: sample)
        try await minimalWindowsSample(sample, fixtures: fixtures)
        let source = LibraryStore(directory: fixtures.appendingPathComponent("exchange-source"))
        let a = try await source.importBook(sample)
        let b = try await source.importBook(fixtures.appendingPathComponent("text.pdf"))
        let epub = try await source.importBook(fixtures.appendingPathComponent("valid.epub"))
        let today = Calendar.current.startOfDay(for: .now)
        let yesterday = try value(Calendar.current.date(byAdding: .day, value: -1, to: today))
        let dayKey = LibraryStore.dayKey(yesterday)
        let windowsDay = try value(WindowsReadingData.dayNumber(forKey: dayKey))
        let stamp: Int64 = 1_796_256_000_000
        let defaults = UserDefaults.standard
        let themeKeys = ["readerTheme", "libraryTheme", "libraryGrid", "goalEnabled", "goalMinutes", "goalIncludePDF", "goalAnnual"]
        let priorDefaults = Dictionary(uniqueKeysWithValues: themeKeys.compactMap { key in defaults.object(forKey: key).map { (key, $0) } })
        defer {
            for key in themeKeys {
                if let saved = priorDefaults[key] { defaults.set(saved, forKey: key) }
                else { defaults.removeObject(forKey: key) }
            }
        }
        defaults.set("dark", forKey: "libraryTheme")
        defaults.removeObject(forKey: "readerTheme")
        let anchor = #"{"encoding":"utf-8","offset":1}"#
        let legacy = "epubcfi(/6/2[main]!/4/2/1:1)"
        let rectangle = #"{"page":2,"rects":[[0.1,0.2,0.3,0.4]]}"#
        var fixture = WindowsReadingData(exportedAt: "2026-12-03T00:00:00.1234567+00:00")
        fixture.books = [a, b, epub].map { book in
            WindowsReadingData.Book(id: book.digest, originalTitle: "sample", title: book.title, author: "原作",
                format: book.format.rawValue.lowercased(), importedAt: stamp, openedAt: stamp,
                readingState: book.id == a.id ? "finished" : "none", continueHidden: false)
        }
        fixture.readingPositions = [
            .init(bookId: a.digest, position: anchor, percent: 33),
            .init(bookId: b.digest, position: "2", percent: 100),
            .init(bookId: epub.digest, position: legacy, percent: 66)
        ]
        fixture.bookmarks = [.init(id: 1, bookId: a.digest, position: anchor, createdAt: stamp)]
        fixture.annotations = [
            .init(id: 1, bookId: a.digest, position: anchor, quotation: "b", note: "文字笔记", updatedAt: stamp, highlight: "mint"),
            .init(id: 2, bookId: b.digest, position: rectangle, quotation: "原稿", note: "区域", updatedAt: stamp, highlight: "amber")
        ]
        fixture.recognizedPages = [.init(bookId: b.digest, page: 2, text: "识别结果")]
        fixture.collections = [.init(id: 24, name: "窗边")]
        fixture.collectionMemberships = [.init(collectionId: 24, bookId: a.digest), .init(collectionId: 24, bookId: b.digest)]
        fixture.manualOrder = [.init(shelf: "collection:24", bookId: b.digest, rank: 0, collectionId: 24),
                               .init(shelf: "collection:24", bookId: a.digest, rank: 1, collectionId: 24),
                               .init(shelf: "all", bookId: b.digest, rank: 0, collectionId: nil)]
        fixture.readingGoals.days = [.init(dayNumber: windowsDay, milliseconds: 79_123, targetMinutes: 12)]
        fixture.readingGoals.finishes = [.init(bookId: a.digest, dayNumber: windowsDay)]
        fixture.rereads = [.init(bookId: a.digest, roundId: "00000000000000000000000000000001", startedAt: stamp, finishedDay: windowsDay)]
        fixture.preferences = ["reading-appearance": #"{"theme":"cool"}"#,
                               "reading-goals": #"{"enabled":true,"dailyMinutes":21,"annualBooks":6,"includePdf":false}"#]
        let file = fixtures.appendingPathComponent("windows-exchange-v1.json")
        let bytes = try fixture.encoded()
        try bytes.write(to: file)
        let validated = try WindowsReadingData.read(file)
        try check("Windows v1 shape including explicit nullable fields and fractional export date",
                  validated.books.count == 3 && validated.manualOrder.last?.collectionId == nil)
        let preview = try await source.previewWindowsReadingData(from: file)
        try check("Windows exchange preview validates and writes nothing",
                  preview.matched == 3 && preview.missing == 0 && !source.hasProgress(for: a.id) &&
                  source.collections.isEmpty && source.readingSeconds.isEmpty)
        let result = try await source.importWindowsReadingData(preview)
        let second = try await source.importWindowsReadingData(preview)
        try check("Windows v1 exact TXT/PDF positions, rectangle, marks and OCR restore idempotently",
                  result.matched == 3 && second.matched == 3 && source.progress(for: a.id).offset == 1 &&
                  source.progress(for: b.id).chapter == 1 && source.marks(for: a.id).count == 2 &&
                  source.marks(for: b.id).first?.bounds?.count == 1 &&
                  source.ocrText(for: b.id, page: 1) == "识别结果")
        try check("Windows v1 collection references, goals, history and local theme boundary",
                  source.collections.first?.books == [b.id, a.id] && source.manualOrder["all"] == [b.id] &&
                  source.readingTargets[dayKey] == 12 && source.readingSeconds[dayKey] == 79.123 &&
                  source.completedRereadCount(for: a.id) == 1 && defaults.string(forKey: "readerTheme") == "cool" &&
                  defaults.string(forKey: "libraryTheme") == "dark" && defaults.integer(forKey: "goalMinutes") == 21)
        try check("Windows v1 opaque EPUB position is retained without approximate progress",
                  result.unmappedLocations == 1 && !source.hasProgress(for: epub.id) &&
                  source.readingData(epub.id).genericWindowsPosition?.position == legacy)
        source.saveProgress(ReadingPosition(chapter: 0, offset: 2), for: a.id)
        source.saveOCR("本机 OCR", for: b.id, page: 1)
        source.saveMark(ReadingMark(position: ReadingPosition(offset: 1), quote: "b", note: "本机笔记",
                                    kind: .highlight, color: "purple"), for: a.id)
        try source.mergeReadingSeconds([dayKey: 120])
        defaults.set("system", forKey: "readerTheme")
        _ = try await source.importWindowsReadingData(preview)
        try check("Windows restore keeps authored local location, same-page OCR, daily time and preferences",
                  source.progress(for: a.id).offset == 2 && source.ocrText(for: b.id, page: 1) == "本机 OCR" &&
                  source.readingSeconds[dayKey] == 120 && defaults.string(forKey: "readerTheme") == "system")

        let output = fixtures.appendingPathComponent("mac-windows-v1.json")
        let exported = try await source.exportWindowsReadingData(to: output)
        let roundTrip = try WindowsReadingData.read(output)
        try check("macOS export follows Windows v1 and round-trips opaque positions and system reader theme",
                  exported.exportedBooks == 3 && roundTrip.readingPositions.contains { $0.position == legacy } &&
                  roundTrip.recognizedPages.first?.text == "本机 OCR" && roundTrip.preferences["library-theme"] == nil &&
                  roundTrip.preferences["reading-appearance"].flatMap(WindowsReadingData.preferenceObject)?["theme"] as? String == "system")
        let target = LibraryStore(directory: fixtures.appendingPathComponent("exchange-target"))
        let otherA = try await target.importBook(sample)
        let absent = try await target.previewWindowsReadingData(from: output)
        try check("Windows restore reports absent books while matching identical content", absent.matched == 1 && absent.missing == 2)
        _ = try await target.importWindowsReadingData(absent)
        try check("macOS → Windows-v1 → macOS restores new exact native TXT offset and rounds",
                  target.progress(for: otherA.id).offset == 2 && target.completedRereadCount(for: otherA.id) == 1)
        try FileManager.default.removeItem(at: target.url(for: otherA))
        let unavailable = try await target.previewWindowsReadingData(from: output)
        try check("Windows restore excludes a matching catalog entry without its managed original", unavailable.matched == 0)
        let bad = fixtures.appendingPathComponent("malformed-v1.json")
        let json = String(decoding: bytes, as: UTF8.self)
        for invalid in [json.replacingOccurrences(of: #""version" : 1"#, with: #""version" : 19"#),
                        json.replacingOccurrences(of: #""version" : 1"#, with: #""version" : 1, "v\u0065rsion" : 1"#),
                        json.replacingOccurrences(of: #""version" : 1"#, with: #""version" : 1, "unknown" : 2"#)] {
            try Data(invalid.utf8).write(to: bad)
            do {
                _ = try await source.previewWindowsReadingData(from: bad)
                throw ExchangeCheckError(check: "Invalid/duplicate/unknown JSON was accepted")
            } catch is LibraryError {}
        }
        print("PASS Windows v1 invalid version, duplicate escaped key and unknown key leave state untouched")

        let transactional = LibraryStore(directory: fixtures.appendingPathComponent("exchange-rollback"))
        let rollbackA = try await transactional.importBook(sample)
        _ = try await transactional.importBook(fixtures.appendingPathComponent("text.pdf"))
        let otherConnection = try SQLiteLibrary(url: transactional.directory.appendingPathComponent("mac-library.sqlite"))
        try otherConnection.execute("""
            CREATE TRIGGER deny_exchange_preferences BEFORE INSERT ON records WHEN NEW.key = 'windows-preferences'
            BEGIN SELECT RAISE(ABORT, 'Injected reading exchange fault'); END;
            """)
        do {
            _ = try await transactional.importWindowsReadingData(preview)
            throw ExchangeCheckError(check: "Injected write failure was ignored")
        } catch is LibraryError {}
        let reopened = LibraryStore(directory: transactional.directory)
        try check("Windows v1 write failure rolls back progress, state, collections, and goals",
                  !reopened.hasProgress(for: rollbackA.id) && reopened.collections.isEmpty &&
                  reopened.readingSeconds.isEmpty && reopened.books.first { $0.id == rollbackA.id }?.status == .unread)

        let roundBook = try value(source.books.first { $0.id == a.id })
        try check("Reread starts from beginning and preserves prior history", source.startReread(roundBook.id) &&
                  !source.hasProgress(for: roundBook.id) && source.completedRereadCount(for: roundBook.id) == 1)
        let reopenedRound = LibraryStore(directory: source.directory)
        _ = try await reopenedRound.importWindowsReadingData(preview)
        try check("Active reread protects a fresh position on repeated import", reopenedRound.isRereading(roundBook.id) &&
                  !reopenedRound.hasProgress(for: roundBook.id))
        reopenedRound.saveProgress(ReadingPosition(offset: 1), for: roundBook.id)
        try check("Reread restart and cancel preserve completed count and prior reading position",
                  reopenedRound.restartReread(roundBook.id) && !reopenedRound.hasProgress(for: roundBook.id) &&
                  reopenedRound.cancelReread(roundBook.id) && reopenedRound.progress(for: roundBook.id).offset == 2 &&
                  reopenedRound.completedRereadCount(for: roundBook.id) == 1)
        try check("Reread counts explicitly completed round once and annual title stays unique",
                  reopenedRound.startReread(roundBook.id) && reopenedRound.finishReread(roundBook.id) &&
                  !reopenedRound.finishReread(roundBook.id) && reopenedRound.completedRereadCount(for: roundBook.id) == 2 &&
                  reopenedRound.finishedBooks(in: Calendar.current.component(.year, from: .now)).filter { $0.id == roundBook.id }.count == 1)
        try check("Windows Gregorian day conversion covers year one, leap century, common century and maximum",
                  WindowsReadingData.dayNumber(forKey: "0001-01-01") == 0 &&
                  WindowsReadingData.dayNumber(forKey: "1900-02-29") == nil &&
                  WindowsReadingData.dayNumber(forKey: "2000-02-29").map(WindowsReadingData.dayKey) == "2000-02-29" &&
                  WindowsReadingData.dayKey(3_652_058) == "9999-12-31")
        try await readingGoalHistory(fixtures: fixtures)
        try timing()
    }

    private static func verifyAndroidEPUBHighlights(book: URL, exchange: URL, fixtures: URL) async throws {
        let library = LibraryStore(directory: fixtures.appendingPathComponent("android-epub-highlights"))
        let imported = try await library.importBook(book)
        let expected = try WindowsReadingData.read(exchange).annotations.filter { $0.bookId == imported.digest }
        try check("Android exchange contains the single-page and cross-page EPUB highlights", expected.count == 3)
        let preview = try await library.previewWindowsReadingData(from: exchange)
        let result = try await library.importWindowsReadingData(preview)
        _ = try await library.importWindowsReadingData(preview)
        let marks = library.marks(for: imported.id).filter { $0.kind == .highlight }
        let document = try await library.document(for: imported)
        let exact = marks.allSatisfy { mark in
            guard document.chapters.indices.contains(mark.position.chapter) else { return false }
            let source = document.chapters[mark.position.chapter].text as NSString
            let length = mark.quote.utf16.count
            let offset = mark.position.offset
            return offset >= 0 && length <= source.length - offset &&
                source.substring(with: NSRange(location: offset, length: length)).utf16.elementsEqual(mark.quote.utf16)
        }
        try check("macOS imports Android EPUB ranges against the exact text and deduplicates reimport",
                  result.unmappedLocations == 0 && marks.count == expected.count && exact)
        let reexport = fixtures.appendingPathComponent("android-epub-highlights-reexport.json")
        _ = try await library.exportWindowsReadingData(to: reexport)
        let rows = try WindowsReadingData.read(reexport).annotations
        try check("macOS re-exports each Android EPUB highlight with its original exchange position and quotation",
                  rows.count == expected.count && expected.allSatisfy { wanted in
                      rows.contains { $0.position == wanted.position && $0.quotation == wanted.quotation }
                  })
        if let destination = ProcessInfo.processInfo.environment["SEAREADER_MAC_EPUB_HIGHLIGHTS_OUTPUT"] {
            try Data(contentsOf: reexport).write(to: URL(fileURLWithPath: destination), options: .atomic)
        }
    }

    private static func minimalWindowsSample(_ sample: URL, fixtures: URL) async throws {
        // Keep the independent compatibility fixture in sync with SeaReader-跨端功能验收.md.
        let published = #"""
        {
          "schema": "seareader.windows.reading-data",
          "version": 1,
          "exportedAt": "2026-12-03T00:00:00+00:00",
          "books": [{
            "id": "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
            "originalTitle": "sample",
            "title": "sample",
            "author": "",
            "format": "txt",
            "importedAt": 1796256000000,
            "openedAt": null,
            "readingState": "none",
            "continueHidden": false
          }],
          "readingPositions": [],
          "nativeEpubPositions": [],
          "bookmarks": [],
          "annotations": [],
          "recognizedPages": [],
          "collections": [],
          "collectionMemberships": [],
          "manualOrder": [],
          "readingGoals": {"days": [], "finishes": []},
          "preferences": {}
        }
        """#
        let url = fixtures.appendingPathComponent("published-windows-example.json")
        try Data(published.utf8).write(to: url)
        let library = LibraryStore(directory: fixtures.appendingPathComponent("exchange-published-sample"))
        let empty = try await library.previewWindowsReadingData(from: url)
        let book = try await library.importBook(sample)
        let present = try await library.previewWindowsReadingData(from: url)
        let applied = try await library.importWindowsReadingData(present)
        let repeated = try await library.importWindowsReadingData(present)
        try check("Published Windows v1 minimum sample matches the abc digest without fabricating reading data",
                  empty.matched == 0 && empty.missing == 1 && present.matched == 1 && present.missing == 0 &&
                  applied.matched == 1 && repeated.matched == 1 && library.books.map(\.id) == [book.id] &&
                  !library.hasProgress(for: book.id) && library.marks(for: book.id).isEmpty)

        let unmatchedID = String(repeating: "0", count: 64)
        let invalidPositions = [
            #"{"bookId":"\#(unmatchedID)","position":"{\"offset\":1}","percent":33}"#,
            #"{"bookId":"\#(book.digest)","position":"{\"offset\":1}","percent":101}"#
        ]
        for position in invalidPositions {
            let bogus = published.replacingOccurrences(of: #""readingPositions": []"#, with: #""readingPositions": [\#(position)]"#)
            try Data(bogus.utf8).write(to: url)
            do {
                _ = try await library.previewWindowsReadingData(from: url)
                throw ExchangeCheckError(check: "Invalid position reference or percent was accepted")
            } catch is LibraryError {}
        }
        try check("Windows v1 rejects unrelated book references and out-of-range percentages without writing",
                  library.books.map(\.id) == [book.id] && !library.hasProgress(for: book.id))
    }

    private static func readingGoalHistory(fixtures: URL) async throws {
        let storage = fixtures.appendingPathComponent("reading-goal-history")
        let library = LibraryStore(directory: storage)
        var titles: [UUID] = []
        for number in 1...7 {
            let file = fixtures.appendingPathComponent("completed-title-\(number).txt")
            try Data("Annual reading goal sample \(number).".utf8).write(to: file)
            let book = try await library.importBook(file)
            library.setStatus(.finished, for: book.id)
            titles.append(book.id)
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let today = calendar.startOfDay(for: .now)
        let year = calendar.component(.year, from: today)
        let lastYear = try value(calendar.date(from: DateComponents(year: year - 1, month: 12, day: 31)))
        let yesterday = try value(calendar.date(byAdding: .day, value: -1, to: today))
        let moved = try value(titles.last)
        let reread = try value(titles.first)
        try check("Annual reading goal counts all seven distinct completed books",
                  library.finishedBooks(in: year).count == 7 &&
                  Set(library.finishedBooks(in: year).map(\.id)) == Set(titles))

        library.setFinishedDate(lastYear, for: moved)
        let reopened = LibraryStore(directory: storage)
        try check("Moving a completion across years updates both annual lists after reopen",
                  Set(reopened.finishedBooks(in: year).map(\.id)) == Set(titles.dropLast()) &&
                  reopened.finishedBooks(in: year - 1).map(\.id) == [moved] &&
                  reopened.books.first { $0.id == moved }?.finished == lastYear)

        try check("Starting and completing a reread never doubles an annual title",
                  reopened.startReread(reread) && reopened.finishedBooks(in: year).count == 6 &&
                  reopened.completedRereadCount(for: reread) == 0 &&
                  reopened.finishReread(reread) && !reopened.finishReread(reread))
        let final = LibraryStore(directory: storage)
        try check("Reopened reread counts one completed round and the same six current-year titles",
                  final.completedRereadCount(for: reread) == 1 &&
                  Set(final.finishedBooks(in: year).map(\.id)) == Set(titles.dropLast()) &&
                  final.finishedBooks(in: year - 1).map(\.id) == [moved])

        let defaults = UserDefaults.standard
        let previousGoal = defaults.object(forKey: "goalMinutes")
        defer {
            if let previousGoal { defaults.set(previousGoal, forKey: "goalMinutes") }
            else { defaults.removeObject(forKey: "goalMinutes") }
        }
        let yesterdayKey = LibraryStore.dayKey(yesterday)
        let todayKey = LibraryStore.dayKey(today)
        defaults.set(10, forKey: "goalMinutes")
        final.updateTodayReadingGoal(6, at: yesterday)
        final.updateTodayReadingGoal(10, at: today)
        try final.mergeReadingSeconds([yesterdayKey: 420, todayKey: 660])
        try check("Daily goal progress uses the recorded target for each day",
                  final.readingGoalStreak(ending: today) == ReadingGoalStreak(current: 2, best: 2))
        defaults.set(20, forKey: "goalMinutes")
        final.updateTodayReadingGoal(20, at: today)
        let restored = LibraryStore(directory: storage)
        let week = restored.readingGoalWeek(ending: today)
        try check("Updating today’s goal preserves historical targets and both durations after reopen",
                  week.count == 7 && week.suffix(2).map(\.targetMinutes) == [6, 20] &&
                  week.suffix(2).map(\.seconds) == [420, 660] &&
                  restored.readingTargets == [yesterdayKey: 6, todayKey: 20] &&
                  restored.readingGoalStreak(ending: today) == ReadingGoalStreak(current: 1, best: 1))
    }

    private static func timing() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try value(TimeZone(secondsFromGMT: 0))
        let midnight = Date(timeIntervalSince1970: 86_400)
        var timer = ActiveReadingTimer(calendar: calendar)
        _ = timer.sample(active: true, target: 11, uptime: 0, date: midnight.addingTimeInterval(-5))
        let split = timer.sample(active: true, target: 22, uptime: 10, date: midnight.addingTimeInterval(5))
        try check("Active timer splits local midnight and keeps the sampled target", split.map(\.seconds) == [5, 5] &&
                  split.map(\.targetMinutes) == [11, 11] && split[0].day != split[1].day)
        try check("Active timer drops long gaps and changed wall clock",
                  timer.sample(active: true, target: 22, uptime: 35, date: midnight.addingTimeInterval(30)).isEmpty &&
                  timer.sample(active: true, target: 22, uptime: 40, date: midnight.addingTimeInterval(600)).isEmpty)
        var idle = ActiveReadingTimer(calendar: calendar)
        _ = idle.sample(active: true, target: 5, uptime: 0, date: midnight)
        let minutes = stride(from: 10, through: 360, by: 10).flatMap { offset in
            idle.sample(active: true, target: 5, uptime: Double(offset), date: midnight.addingTimeInterval(Double(offset)))
        }.reduce(0) { $0 + $1.seconds }
        _ = idle.markInteraction(uptime: 360, date: midnight.addingTimeInterval(360))
        let resumed = idle.sample(active: false, target: 5, uptime: 365, date: midnight.addingTimeInterval(365))
        let sleeping = idle.sample(active: true, target: 5, uptime: 1000, date: midnight.addingTimeInterval(1000))
        try check("Active timer caps five-minute idle, resumes on interaction and stops in background",
                  minutes == 300 && resumed.first?.seconds == 5 && sleeping.isEmpty)
    }

    private static func verifyAppleEPUBDefaults(from directory: URL, fixtures: URL) async throws {
        let defaults = UserDefaults.standard
        let keys = ["readerPresentation", "goalEnabled", "goalMinutes", "goalIncludePDF", "goalAnnual"]
        let previous = Dictionary(uniqueKeysWithValues: keys.compactMap { key in
            defaults.object(forKey: key).map { (key, $0) }
        })
        defer {
            for key in keys {
                if let saved = previous[key] { defaults.set(saved, forKey: key) }
                else { defaults.removeObject(forKey: key) }
            }
        }
        defaults.set("单页", forKey: "readerPresentation")

        let store = LibraryStore(directory: fixtures.appendingPathComponent("apple-epub-defaults"))
        let book = try await store.importBook(directory.appendingPathComponent("epub-default-from-ios.epub"))
        let input = directory.appendingPathComponent("epub-default-from-ios.json")
        let preview = try await store.previewWindowsReadingData(from: input)
        let originalAnchor = try value(preview.data.nativeEpubPositions.first { $0.bookId == book.digest })
        try check("macOS matches the original iPhone EPUB by SHA-256", preview.matched == 1 && preview.missing == 0)

        let report = try await store.importWindowsReadingData(preview)
        try check("macOS restores the iPhone EPUB anchor", report.unmappedLocations == 0 &&
                  store.progress(for: book.id) == ReadingPosition(chapter: 0, offset: 0))
        try check("macOS preserves the unavailable EPUB format setting and its local page layout",
                  report.unsupportedPreferences == 1 && defaults.string(forKey: "readerPresentation") == "单页")

        let output = fixtures.appendingPathComponent("apple-epub-defaults-reexport.json")
        _ = try await store.exportWindowsReadingData(to: output)
        let exported = try WindowsReadingData.read(output)
        try check("macOS re-exports the exact iPhone anchor and continuous EPUB preference",
                  exported.nativeEpubPositions.contains { $0.bookId == book.digest && $0.position == originalAnchor.position } &&
                  exported.preferences["epub-reading-mode"] == "scroll" && exported.preferences["reading-page-layout"] == "single")
    }

    private static func check(_ name: String, _ condition: @autoclosure () -> Bool) throws {
        guard condition() else { throw ExchangeCheckError(check: name) }
        print("PASS \(name)")
    }

    private static func value<T>(_ value: T?) throws -> T {
        guard let value else { throw ExchangeCheckError(check: "Missing fixture value") }
        return value
    }
}
