package com.matthewdailytools.seareader

import android.content.Context
import android.content.ContextWrapper
import android.database.sqlite.SQLiteDatabase
import android.graphics.PointF
import android.net.Uri
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.net.URL
import java.security.MessageDigest
import java.security.cert.Certificate
import java.util.UUID
import java.util.zip.CRC32
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import javax.net.ssl.HttpsURLConnection

private fun verifyLocalVerticalPair(scratch: Context, original: SwitchBook, quote: String, expectedId: String) {
    val name = "cloud-pair-" + UUID.randomUUID()
    val expires = System.currentTimeMillis() + 120_000
    val session = CloudSession(CloudIdentity("pair-account", "reader", "reader@example.test", null),
        "c".repeat(64), expires)
    val server = SwitchServer(session, CloudSession(session.identity, "d".repeat(64), expires))
    val cloud = server.accountA
    cloud.seed(original)
    val files = File(scratch.cacheDir, "paired")
    try {
        val positions = Library(scratch, name, files).use { library ->
            val book = library.importBook("cloud-vertical.epub", original.bytes.inputStream())
            val anchors = listOf(quote.dropLast(1) + "甲", quote).map { CloudReadingAnchor.Chapter(0, 1, it) }
            val points = NativeDocument.open(library.file(book), book).use { doc ->
                check(doc is Epub)
                anchors.map { peer ->
                    val point = checkNotNull(peer.resolve(doc))
                    check(doc.exchangeResumeAnchor(point.page, point.sourceOffset) == null)
                    check(library.toggleBookmark(book.id, point.page, point.sourceOffset, 0))
                    point
                }
            }
            check(points.distinct().size == 2)
            val sync = CloudLibrarySync(scratch, library, CloudApiClient(server::connect))
            val sent = sync.synchronize(session)
            check(sent.sent == 2 && sent.received == 0 && cloud.writes.size == 2) { sent }
            for ((index, peer) in anchors.withIndex()) {
                val row = cloud.writes.singleOrNull { it.getString("id") == peer.bookmarkId(original.id) }
                checkNotNull(row) { "Missing distinct cloud ID for vertical bookmark $index" }
                check(row.getString("type") == "bookmark.upsert")
                val value = row.getJSONObject("value").getJSONObject("anchor")
                check(value.getString("context") == peer.context && value.getInt("offset") != peer.offset)
            }
            check(anchors.last().bookmarkId(original.id) == expectedId)
            val removed = library.marks(book.id).single { it.sourceOffset == points.first().sourceOffset }
            check(library.removeBookmark(book.id, removed))
            val deleted = sync.synchronize(session)
            check(deleted.sent == 1 && deleted.received == 0 && cloud.writes.size == 3) { deleted }
            val last = cloud.writes.last()
            check(last.getString("type") == "bookmark.delete" && last.getString("id") == anchors.first().bookmarkId(original.id))
            points
        }
        Library(scratch, name, files).use { library ->
            val sync = CloudLibrarySync(scratch, library, CloudApiClient(server::connect))
            val settled = sync.synchronize(session)
            check(settled.sent == 0 && settled.received == 0 && cloud.writes.size == 3) { settled }
            val remaining = library.marks(library.books().single().id).single()
            check(remaining.page == positions.last().page && remaining.sourceOffset == positions.last().sourceOffset)
            // An older Android client keyed this passage by offset alone. Retain
            // that ID instead of deleting it when a longer quote becomes available.
            val first = cloud.writes.first { it.getString("id") != expectedId }
            val offset = first.getJSONObject("value").getJSONObject("anchor").getInt("offset")
            val old = CloudReadingAnchor.Chapter(0, offset, null)
            cloud.peerBookmark(original, old, "Older client")
            val received = sync.synchronize(session)
            check(received.received == 1 && received.sent == 0) { received }
            val unchanged = sync.synchronize(session)
            check(unchanged.sent == 0 && unchanged.received == 0 && cloud.writes.size == 3) { unchanged }
            val book = library.books().single()
            val legacy = library.marks(book.id).single { it.bookmarkLabel == "Older client" }
            check(library.removeBookmark(book.id, legacy))
            val removeLegacy = sync.synchronize(session)
            check(removeLegacy.sent == 1 && removeLegacy.received == 0 && cloud.writes.size == 4) { removeLegacy }
            check(cloud.writes.last().getString("id") == old.bookmarkId(original.id))
            check(library.marks(book.id).single().sourceOffset == remaining.sourceOffset)
        }
    } finally {
        scratch.deleteDatabase(name)
    }
}

internal fun verifyMultilingualCloudAnchors(context: Context, assets: android.content.res.AssetManager): String {
    val name = "cloud-anchors-" + UUID.randomUUID()
    val directory = File(context.cacheDir, name).apply { check(mkdir()) }
    val scratch = object : ContextWrapper(context) {
        override fun getNoBackupFilesDir(): File = directory
        override fun getCacheDir(): File = directory
    }
    val files = File(directory, "books")
    try {
        val fixture = JSONObject(assets.open("cloud-vertical.json").bufferedReader().use { it.readText() })
        val original = SwitchBook("Cloud Vertical", assets.open("cloud-vertical.epub").use { it.readBytes() }, "epub")
        check(fixture.getString("bookID") == original.id)
        val anchor = CloudReadingAnchor.parse(fixture.getJSONObject("anchor")) as CloudReadingAnchor.Chapter
        val quote = checkNotNull(anchor.context)
        check(quote.length == 240 && quote[95].isHighSurrogate() && quote[96].isLowSurrogate())
        check(anchor.bookmarkId(original.id) == fixture.getString("bookmarkID"))
        val expires = System.currentTimeMillis() + 120_000
        val session = CloudSession(CloudIdentity("anchor-account", "reader", "reader@example.test", null),
            "a".repeat(64), expires)
        val server = SwitchServer(session, CloudSession(session.identity, "b".repeat(64), expires))
        val cloud = server.accountA
        cloud.seed(original)
        cloud.peerProgress(original, anchor)
        cloud.peerBookmark(original, anchor, "海港 · 항구 · ميناء")
        val target = Library(scratch, name, files).use { library ->
            val book = library.importBook("cloud-vertical.epub", original.bytes.inputStream())
            val expected = NativeDocument.open(library.file(book), book).use { doc ->
                check(doc is Epub && doc.hasVerticalScreenText)
                val first = checkNotNull(doc.pageAtChapterStart(0))
                val end = checkNotNull(doc.pageAtChapterStart(1))
                val text = (first until end).joinToString("", transform = doc::text)
                val offset = text.indexOf(quote)
                check(offset > anchor.offset && text.lastIndexOf(quote) == offset)
                val ambiguous = quote.dropLast(1)
                check(text.indexOf(ambiguous) < offset && text.lastIndexOf(ambiguous) == offset)
                val exact = checkNotNull(anchor.copy(offset = offset).resolve(doc))
                check(anchor.copy(context = ambiguous).resolve(doc) == null)
                check(anchor.copy(offset = offset, context = ambiguous).resolve(doc) == exact)
                check(anchor.copy(context = ambiguous + "丙").resolve(doc) == null)
                check(anchor.resolve(doc) == exact) { "Unique 240-unit cloud quote lost at UTF-16 offset $offset" }
                exact
            }
            val sync = CloudLibrarySync(scratch, library, CloudApiClient(server::connect))
            val received = sync.synchronize(session)
            check(received.unavailable == 0 && received.received == 2 && received.sent == 0) { received }
            val repeated = sync.synchronize(session)
            check(repeated.received == 0 && repeated.sent == 0 && cloud.writes.isEmpty()) { repeated }
            expected
        }
        Library(scratch, name, files).use { reopened ->
            val book = reopened.books().single()
            check(book.page == target.page && book.sourceOffset == target.sourceOffset)
            val mark = reopened.marks(book.id).single { it.bookmarked }
            check(mark.page == target.page && mark.sourceOffset == target.sourceOffset)
            cloud.peerBookmark(original, anchor, "New label")
            val sync = CloudLibrarySync(scratch, reopened, CloudApiClient(server::connect))
            val changed = sync.synchronize(session)
            check(changed.received == 1 && changed.sent == 0 && cloud.writes.isEmpty()) { changed }
            val renamed = reopened.marks(book.id).single()
            check(renamed.bookmarkLabel == "New label")
            check(reopened.removeBookmark(book.id, renamed))
            // The stale peer offset is also a valid (different) local reading position.
            reopened.setPosition(book.id, 0, anchor.offset, reopened = true)
            val pushed = sync.synchronize(session)
            check(pushed.sent == 2 && pushed.received == 0 && cloud.writes.size == 2) { pushed }
            val deletion = cloud.writes.single { it.getString("type") == "bookmark.delete" }
            check(deletion.getString("id") == fixture.getString("bookmarkID") && deletion.getLong("baseRev") == 2L)
            val move = cloud.writes.single { it.getString("type") == "progress.set" }
            val updated = move.getJSONObject("value").getJSONObject("anchor")
            check(updated.getInt("offset") == anchor.offset && updated.optString("context") != quote)
            val settled = sync.synchronize(session)
            check(settled.sent == 0 && settled.received == 0 && cloud.writes.size == 2) { settled }
            check(reopened.marks(book.id).isEmpty() && reopened.books().single().sourceOffset == anchor.offset)
        }
        verifyLocalVerticalPair(scratch, original, quote, fixture.getString("bookmarkID"))
        val legacy = File(directory, "cloud-big5.txt").apply {
            writeBytes(assets.open("cloud-big5.txt").use { it.readBytes() })
        }
        NativeDocument.open(legacy, encodingOverride = TextEncoding.BIG5).use { doc ->
            check(checkNotNull(doc.text(0)).startsWith("臺灣舊書館，海港"))
            for (encoding in listOf("Big5", "BIG-5", "CP950", "Windows-950")) {
                val value = JSONObject().put("type", "txt").put("offset", 6).put("encoding", encoding)
                val point = checkNotNull(CloudReadingAnchor.parse(value))
                check(point.resolve(doc) == PageMark(0, "", 6))
                check(CloudReadingAnchor.from(doc, 0, 6) == point)
            }
            check(CloudReadingAnchor.Txt(6, "big5-hkscs").resolve(doc) == null)
        }
        val text = File(directory, "mixed.txt").apply { writeText("A🐋臺灣한글العربية") }
        NativeDocument.open(text, encodingOverride = TextEncoding.UTF8).use { doc ->
            check(CloudReadingAnchor.Txt(2, "utf-8").resolve(doc) == null)
            check(CloudReadingAnchor.from(doc, 0, 2) == null)
            check(CloudReadingAnchor.Txt(3, "utf-8").resolve(doc) == PageMark(0, "", 3))
        }
        return "PASS: multilingual cloud anchors Big5, surrogate and vertical EPUB " +
            "independent pair verified page=" + target.page + " offset=" + target.sourceOffset + " bookmark=" + fixture.getString("bookmarkID")
    } finally {
        scratch.deleteDatabase(name)
        directory.deleteRecursively()
    }
}

internal fun verifyOfflineBookmarkReplacement(context: Context): String {
    val name = "bookmark-offline-" + UUID.randomUUID()
    val directory = File(context.cacheDir, name).apply { check(mkdir()) }
    val scratch = object : ContextWrapper(context) {
        override fun getNoBackupFilesDir(): File = directory
        override fun getCacheDir(): File = directory
    }
    val expires = System.currentTimeMillis() + 300_000
    val first = CloudSession(CloudIdentity("merge-a", "device-a", "a@example.test", null), "a".repeat(64), expires)
    val second = CloudSession(CloudIdentity("merge-b", "device-b", "b@example.test", null), "b".repeat(64), expires)
    val server = SwitchServer(first, second)
    val api = CloudApiClient(server::connect)
    val sessions = CloudSessionStore(scratch)
    val files = File(directory, "books")
    val book = SwitchBook("Same positions", "T000000\nT000001\nT000002\nT000003\nT000004")
    val cloud = server.accountA
    val positions = listOf(0, 8, 16)
    val ids = positions.associateWith { offset ->
        sha256OfCloudString("bookmark.next:" + CloudReadingAnchor.Txt(offset, "utf-8").bookmarkId(book.id)).take(32)
    }
    cloud.seed(book, bookmarks = positions, labels = positions.associateWith { "Original $it" })
    fun checkNotes(library: Library, labels: List<String>) {
        val rows = library.marks(book.sha256).sortedBy { it.sourceOffset }
        check(rows.map { it.sourceOffset } == positions && rows.map { it.bookmarkLabel } == labels)
        for ((slot, row) in rows.withIndex()) {
            check(row.slot == slot && row.bookmarked && row.note == "Private $slot")
        }
    }
    try {
        sessions.save(first)
        Library(scratch, name, files).use { library ->
            val local = library.importBook("Same positions.txt", book.bytes.inputStream())
            for ((slot, offset) in positions.withIndex()) library.saveMark(local.id, 0, "Private $slot", offset, slot)
            val sync = CloudLibrarySync(scratch, library, api)
            check(sync.synchronize(first).bookmarkReviews.isEmpty())
            checkNotes(library, positions.map { "Original $it" })
            val rows = library.marks(local.id)
            check(library.renameBookmark(local.id, rows[0], "离线"))
            check(library.renameBookmark(local.id, rows[1], ""))
            // Both old and replacement records have revision 1. Only the IDs distinguish them.
            for (offset in positions) {
                cloud.deleteBookmark(book, offset)
                cloud.peerBookmark(book, CloudReadingAnchor.Txt(offset, "utf-8"), "Peer $offset", ids.getValue(offset))
            }
            val received = sync.synchronize(first)
            check(received.sent == 0 && cloud.writes.isEmpty()) {
                "An offline label edit was sent against a different bookmark: sent=" + received.sent
            }
            check(received.bookmarkReviews.map { it.id }.toSet() == setOf(ids[0], ids[8]))
            checkNotes(library, listOf("离线", "", "Peer 16"))
        }
        Library(scratch, name, files).use { library ->
            val sync = CloudLibrarySync(scratch, library, api)
            val saved = sync.savedReviews(first).bookmarks
            val keepLocal = saved.single { it.id == ids[0] }
            val keepCloud = saved.single { it.id == ids[8] }
            check(keepLocal.local?.bookmarkLabel == "离线" && keepLocal.cloud?.label == "Peer 0")
            check(keepCloud.local?.bookmarkLabel == "" && keepCloud.cloud?.label == "Peer 8")
            val kept = sync.synchronize(first, bookmark = CloudBookmarkResolution(keepLocal, keepCloud = false))
            check(kept.sent == 1 && kept.bookmarkReviews == listOf(keepCloud))
            val sent = cloud.writes.single()
            check(sent.getString("id") == ids[0] && sent.getLong("baseRev") == 1L &&
                sent.getJSONObject("value").getString("label") == "离线")
            // A displayed choice must also expire if a third device replaces the record again.
            val latest = sha256OfCloudString("bookmark.next:" + keepCloud.id).take(32)
            cloud.deleteBookmarkById(keepCloud.id)
            cloud.peerBookmark(book, CloudReadingAnchor.Txt(8, "utf-8"), "第三端", latest)
            val stale = sync.synchronize(first, bookmark = CloudBookmarkResolution(keepCloud, keepCloud = true))
            check(stale.bookmarkReviewChanged && stale.sent == 0)
            checkNotes(library, listOf("离线", "", "Peer 16"))
            val updated = stale.bookmarkReviews.single()
            check(updated.id == latest && updated.cloud?.label == "第三端" && updated.canKeepCloud && updated.canKeepLocal)
            val resolved = sync.synchronize(first, bookmark = CloudBookmarkResolution(updated, keepCloud = true))
            check(resolved.bookmarkReviews.isEmpty() && !resolved.bookmarkReviewChanged)
            val settled = sync.synchronize(first)
            check(settled.sent == 0 && settled.received == 0 && settled.bookmarkReviews.isEmpty())
            checkNotes(library, listOf("离线", "第三端", "Peer 16"))
            check(cloud.writes.size == 1 && !sent.toString().contains("Private"))
        }
        return "PASS: Android offline edits require confirmation against replacement bookmark IDs"
    } finally {
        sessions.clear(first)
        sessions.clear(second)
        scratch.deleteDatabase(name)
        directory.deleteRecursively()
    }
}

internal fun verifyRecreatedBookmarks(context: Context): String {
    val name = "bookmark-recreate-" + UUID.randomUUID()
    val directory = File(context.cacheDir, name).apply { check(mkdir()) }
    val scratch = object : ContextWrapper(context) {
        override fun getNoBackupFilesDir(): File = directory
        override fun getCacheDir(): File = directory
    }
    val expires = System.currentTimeMillis() + 300_000
    val first = CloudSession(CloudIdentity("merge-a", "device-a", "a@example.test", null), "a".repeat(64), expires)
    val second = CloudSession(CloudIdentity("merge-b", "device-b", "b@example.test", null), "b".repeat(64), expires)
    val server = SwitchServer(first, second)
    val api = CloudApiClient(server::connect)
    val sessions = CloudSessionStore(scratch)
    val files = File(directory, "books")
    val book = SwitchBook("Same positions", "T000000\nT000001\nT000002\nT000003\nT000004")
    val cloud = server.accountA
    cloud.seed(book)
    val offsets = listOf(0, 8)
    val used = offsets.map { CloudReadingAnchor.Txt(it, "utf-8").bookmarkId(book.id) }.toMutableSet()
    try {
        sessions.save(first)
        Library(scratch, name, files).use { library ->
            val local = library.importBook("Same positions.txt", book.bytes.inputStream())
            check(library.toggleBookmark(local.id, 0, 0, 0))
            library.saveMark(local.id, 0, "Private note", 8, slot = 1)
            val sync = CloudLibrarySync(scratch, library, api)
            check(sync.synchronize(first).bookmarkReviews.isEmpty())
            check(cloud.bookmarkIDs() == used)
            offsets.forEach { cloud.deleteBookmark(book, it) }
            check(sync.synchronize(first).bookmarkReviews.isEmpty())
            val left = library.marks(local.id).single()
            check(!left.bookmarked && left.note == "Private note" && left.sourceOffset == 8)
        }
        for (round in 1..2) Library(scratch, name, files).use { library ->
            val sync = CloudLibrarySync(scratch, library, api)
            offsets.forEach { check(library.toggleBookmark(book.sha256, 0, it, 0)) }
            val restored = sync.synchronize(first)
            check(restored.sent == 2 && restored.bookmarkReviews.isEmpty()) {
                "Re-added bookmarks still tied to a completed deletion: $restored"
            }
            val fresh = cloud.bookmarkIDs()
            check(fresh.size == 2 && fresh.intersect(used).isEmpty())
            // Offset 8 is the same UTF-8 TXT vector used by MobileCloudSyncTests.
            check(fresh == if (round == 1) setOf("a1497a92801608c15863c7d0ea03ecc5", "e82ead7897545a5359ead92c6df1694e")
                else setOf("2343a7a5b9b69b0061232e7ef0c7b0f6", "023c12e64a839d89dbddbe8398ce47f3")) { fresh }
            used.addAll(fresh)
            val rows = library.marks(book.sha256).sortedBy { it.sourceOffset }
            check(rows.map { it.sourceOffset } == offsets && rows.all { it.bookmarked })
            check(rows[0].note.isEmpty() && rows[1].note == "Private note")
            for (row in rows) check(library.renameBookmark(book.sha256, row, "港 $round ${row.sourceOffset}"))
            val renamed = sync.synchronize(first)
            check(renamed.sent == 2 && renamed.bookmarkReviews.isEmpty() && cloud.bookmarkIDs() == fresh)
            check(cloud.writes.takeLast(2).map { it.getJSONObject("value").getString("label") }.toSet() ==
                offsets.map { "港 $round $it" }.toSet())
            val repeated = sync.synchronize(first)
            check(repeated.sent == 0 && repeated.received == 0 && repeated.bookmarkReviews.isEmpty())
            if (round == 1) {
                offsets.forEach { check(!library.toggleBookmark(book.sha256, 0, it, 0)) }
                val removed = sync.synchronize(first)
                check(removed.sent == 2 && removed.bookmarkReviews.isEmpty() && cloud.bookmarkIDs().isEmpty())
            }
        }
        check(cloud.writes.none { it.toString().contains("Private note") })
        return "PASS: Android re-added plain and annotated bookmarks use fresh cloud IDs after synced deletions"
    } finally {
        sessions.clear(first)
        sessions.clear(second)
        scratch.deleteDatabase(name)
        directory.deleteRecursively()
    }
}

internal fun verifyBookmarkLabelMerge(context: Context): String {
    val name = "bookmark-merge-" + UUID.randomUUID()
    val directory = File(context.cacheDir, name).apply { check(mkdir()) }
    val scratch = object : ContextWrapper(context) {
        override fun getNoBackupFilesDir(): File = directory
        override fun getCacheDir(): File = directory
    }
    val expires = System.currentTimeMillis() + 300_000
    val first = CloudSession(CloudIdentity("merge-a", "device-a", "a@example.test", null), "a".repeat(64), expires)
    val second = CloudSession(CloudIdentity("merge-b", "device-b", "b@example.test", null), "b".repeat(64), expires)
    val server = SwitchServer(first, second)
    val api = CloudApiClient(server::connect)
    val sessions = CloudSessionStore(scratch)
    val files = File(directory, "books")
    val book = SwitchBook("Same positions", "T000000\nT000001\nT000002\nT000003\nT000004")
    val cloud = server.accountA
    val owner = sha256OfCloudString(first.identity.accountId)
    cloud.seed(book, bookmarks = listOf(0, 8, 16), labels = mapOf(0 to "Peer A", 8 to "潮汐", 16 to "灯台"))
    server.accountB.seed(book)
    try {
        sessions.save(first)
        Library(scratch, name, files).use { library ->
            val local = library.importBook("Same positions.txt", book.bytes.inputStream())
            for (i in 0..3) library.saveMark(local.id, 0, "Private $i", i * 8, slot = i)
            val marks = library.marks(local.id)
            check(library.renameBookmark(local.id, marks[0], "Local A"))
            check(library.renameBookmark(local.id, marks[3], "Local D"))
            val result = CloudLibrarySync(scratch, library, api).synchronize(first)
            val review = result.bookmarkReviews.single()
            check(review.local?.bookmarkLabel == "Local A" && review.cloud?.label == "Peer A")
            val merged = library.marks(local.id)
            check(merged[1] == marks[1].copy(bookmarkLabel = "潮汐", cloudBookmarkOwner = owner)) {
                "The local unnamed bookmark did not adopt its peer name and account: " + merged[1]
            }
            check(merged[2] == marks[2].copy(bookmarkLabel = "灯台", cloudBookmarkOwner = owner))
            check(merged[0].bookmarkLabel == "Local A" && cloud.bookmarkLabel(book, 0) == "Peer A")
            check(cloud.bookmarkLabel(book, 24) == "Local D")
            check(!library.renameBookmark(local.id, marks[1], "Stale editor"))
        }
        Library(scratch, name, files).use { library ->
            val sync = CloudLibrarySync(scratch, library, api)
            val review = sync.savedReviews(first).bookmarks.single()
            cloud.renameBookmark(book, 24, "항구")
            val merged = sync.synchronize(first, bookmark = CloudBookmarkResolution(review, keepCloud = true))
            check(merged.bookmarkReviews.isEmpty())
            fun checkRows(labels: List<String>) {
                val rows = library.marks(book.sha256)
                check(rows.map { it.bookmarkLabel } == labels) { rows }
                check(rows.all { it.cloudBookmarkOwner == owner })
                for ((index, row) in rows.withIndex()) {
                    check(row.sourceOffset == index * 8 && row.slot == index && row.note == "Private $index")
                }
            }
            checkRows(listOf("Peer A", "潮汐", "灯台", "항구"))
            cloud.renameBookmark(book, 24, "")
            check(sync.synchronize(first).received == 1)
            checkRows(listOf("Peer A", "潮汐", "灯台", ""))
            val repeated = sync.synchronize(first)
            check(repeated.sent == 0 && repeated.received == 0 && repeated.bookmarkReviews.isEmpty())
            check(cloud.writes.none { it.toString().contains("Private") })
            check(sessions.clear(first))
            sessions.save(second)
            check(sync.synchronize(second).sent == 0)
            check(server.accountB.writes.isEmpty())
            checkRows(listOf("Peer A", "潮汐", "灯台", ""))
        }
        return "PASS: Android first-sync bookmark names, later rename, private notes and account isolation"
    } finally {
        sessions.clear(first)
        sessions.clear(second)
        scratch.deleteDatabase(name)
        directory.deleteRecursively()
    }
}

internal fun verifyCloudAccountSwitch(context: Context, removeCloudColumns: (SQLiteDatabase) -> Unit,
                                     verifyOriginalsPanel: (Context, Library, CloudApiClient, String, String) -> Unit): String {
    val metadataProof = verifyCloudOriginalMetadata(context)
    val fixedProof = verifyFixedEpubCloudAnchors(context)
    val name = "cloud-switch-${UUID.randomUUID()}"
    val directory = File(context.cacheDir, name).apply { check(mkdir()) }
    val scratch = object : ContextWrapper(context) {
        override fun getNoBackupFilesDir(): File = directory
        override fun getCacheDir(): File = directory
    }
    val files = File(directory, "books")
    val shared = SwitchBook("Shared local original", "旧字體 한국어 日本語 العربية. ".repeat(40))
    val downloaded = SwitchBook("Account A downloaded", "Account A cloud original. ".repeat(30))
    val recovery = SwitchBook("Account A restored", "Missing original restored from A. ".repeat(40))
    val expires = System.currentTimeMillis() + 600_000
    val first = CloudSession(CloudIdentity("test-account-a", "test-device-a", "a@example.test", null), "a".repeat(64), expires)
    val second = CloudSession(CloudIdentity("test-account-b", "test-device-b", "b@example.test", null), "b".repeat(64), expires)
    val ownerA = sha256OfCloudString(first.identity.accountId)
    val ownerB = sha256OfCloudString(second.identity.accountId)
    val server = SwitchServer(first, second)
    val api = CloudApiClient(server::connect)
    val sessions = CloudSessionStore(scratch)
    try {
        Library(scratch, name, files).use { library ->
            val book = library.importBook("${shared.title}.txt", shared.bytes.inputStream())
            check(book.id == shared.sha256)
            library.saveMark(book.id, 0, "Independent local note", 7)
            val missing = library.importBook("${recovery.title}.txt", recovery.bytes.inputStream())
            check(library.file(missing).delete())
        }
        SQLiteDatabase.openDatabase(scratch.getDatabasePath(name).path, null, SQLiteDatabase.OPEN_READWRITE).use { db ->
            removeCloudColumns(db)
            db.version = 30
        }

        val incomingLabel = "QA native bookmark · 舊書籤 · العربية"
        val backfilledLabel = "From the previous Android install"
        val returnedLabel = "Android round trip · 日本語"
        val renamedLabel = "Renamed in the cloud · 한국어"
        server.accountA.seed(shared, progress = 12, bookmarks = listOf(7, 23, 35),
            labels = mapOf(23 to incomingLabel, 35 to backfilledLabel))
        server.accountA.seed(downloaded, original = true)
        server.accountA.seed(recovery, original = true)
        server.accountB.seed(shared, progress = 45, bookmarks = listOf(23, 55), labels = mapOf(23 to "Private to B"))
        server.accountB.seed(downloaded, original = true)

        sessions.save(first)
        Library(scratch, name, files).use { library ->
            val session = checkNotNull(sessions.load())
            val sync = CloudLibrarySync(scratch, library, api)
            check(library.readableDatabase.version == 32)
            val local = library.books().first { it.id == shared.sha256 }
            check(local.cloudOriginalOwner == null && library.marks(local.id).single().cloudBookmarkOwner == null)
            // Android v31 already pulled this bookmark but had nowhere to store its name.
            check(library.addCloudBookmark(local.id, PageMark(0, "", 35), 0, ownerA) != null)
            check(sync.download(session, downloaded.cloudOriginal).cloudOriginalOwner == ownerA)
            check(sync.download(session, recovery.cloudOriginal).cloudOriginalOwner == ownerA)
            val result = sync.synchronize(session)
            check(result.sent == 0 && result.received == 3) { result }
            check(library.books().first { it.id == local.id }.let { it.sourceOffset == 12 && it.cloudProgressOwner == ownerA })
            val pulled = library.marks(local.id).single { it.sourceOffset == 23 }
            check(pulled.cloudBookmarkOwner == ownerA && pulled.note.isEmpty())
            check(pulled.bookmarkLabel == incomingLabel) { "The cloud bookmark arrived at offset 23, but its label was ${pulled.bookmarkLabel}" }
            check(library.marks(local.id).single { it.sourceOffset == 35 }.bookmarkLabel == backfilledLabel)
            // Ordinary reader and note updates must preserve the source account.
            library.setPosition(local.id, 0, 31, reopened = true)
            library.saveMark(local.id, 0, "Edited on this device", pulled.sourceOffset, pulled.slot)
            check(sessions.clear(session))
        }
        server.accountA.renameBookmark(shared, 23, renamedLabel)

        sessions.save(second)
        Library(scratch, name, files).use { library ->
            val session = checkNotNull(sessions.load())
            val sync = CloudLibrarySync(scratch, library, api)
            val visible = sync.localOriginals(session)
            check(visible.available == setOf(shared.id))
            check(visible.foreign == setOf(downloaded.id, recovery.id))
            check(library.books().size == 3)
            check(library.books().all { library.file(it).isFile })
            check(library.addCloudBookmark(shared.sha256, PageMark(0, "", 61, bookmarkLabel = returnedLabel), 0, ownerB) != null)
            val result = sync.synchronize(session)
            check(result.sent == 2 && result.received == 1) { result }
            val operations = server.accountB.writes
            check(operations.size == 2 && operations.all { it.getString("type") == "bookmark.upsert" })
            val outgoing = operations.map { it.getJSONObject("value") }.associate {
                check(it.getString("bookId") == shared.id)
                it.getJSONObject("anchor").getInt("offset") to it.getString("label")
            }
            check(outgoing == mapOf(7 to "", 61 to returnedLabel)) { outgoing }
            val book = library.books().first { it.id == shared.sha256 }
            check(book.sourceOffset == 31 && book.cloudProgressOwner == ownerA)
            val marks = library.marks(book.id).associateBy(PageMark::sourceOffset)
            check(marks.size == 5 && marks[7]?.cloudBookmarkOwner == null)
            check(marks[23]?.let {
                it.cloudBookmarkOwner == ownerA && it.note == "Edited on this device" && it.bookmarkLabel == incomingLabel
            } == true)
            check(marks[55]?.let { it.cloudBookmarkOwner == ownerB && it.bookmarkLabel.isEmpty() } == true)
            val origin = checkNotNull(marks[23])
            check(!library.removeCloudBookmark(book.id, origin, ownerB))
            check(library.addCloudBookmark(book.id, PageMark(0, "", 23), 0, ownerB) == null)
            for (foreign in listOf(downloaded, recovery)) {
                val denied = runCatching { sync.upload(session, foreign.id) }.exceptionOrNull()
                check(denied is CloudApiFailure && denied.code == "book_missing")
                val blocked = runCatching { sync.download(session, foreign.cloudOriginal) }.exceptionOrNull()
                check(blocked is CloudApiFailure && blocked.code == "book_missing")
            }
            check(server.accountB.originalRequests.isEmpty())
            verifyOriginalsPanel(scratch, library, api, downloaded.title, shared.title)
            check(server.accountB.originalRequests.isEmpty())
            sync.upload(session, shared.id)
            check(server.accountB.originalRequests == listOf("PUT" to shared.id))
            check(sessions.clear(session))
        }

        sessions.save(first)
        Library(scratch, name, files).use { library ->
            val sync = CloudLibrarySync(scratch, library, api)
            val session = checkNotNull(sessions.load())
            val result = sync.synchronize(session)
            check(result.sent == 1 && result.received == 1) { result }
            val pushed = server.accountA.writes.single()
            check(pushed.getString("type") == "progress.set")
            check(pushed.getJSONObject("value").getJSONObject("anchor").getInt("offset") == 31)
            check(server.accountA.originalRequests == listOf("GET" to downloaded.id, "GET" to recovery.id))
            check(library.marks(shared.sha256).single { it.sourceOffset == 23 }.let {
                it.bookmarkLabel == renamedLabel && it.note == "Edited on this device"
            })
            server.accountA.renameBookmark(shared, 23, "")
            check(sync.synchronize(session).let { it.sent == 0 && it.received == 1 })
            check(library.marks(shared.sha256).single { it.sourceOffset == 23 }.let {
                it.bookmarkLabel.isEmpty() && it.note == "Edited on this device"
            })
        }
        return "$metadataProof\n$fixedProof\nPASS: Android SQLite v30 migration, bookmark labels round trip, and A → B → A reading data isolation"
    } finally {
        scratch.deleteDatabase(name)
        directory.deleteRecursively()
    }
}

private fun verifyCloudOriginalMetadata(context: Context): String {
    val name = "cloud-originals-${UUID.randomUUID()}"
    val directory = File(context.cacheDir, name).apply { check(mkdir()) }
    val scratch = object : ContextWrapper(context) {
        override fun getNoBackupFilesDir(): File = directory
        override fun getCacheDir(): File = directory
    }
    val files = File(directory, "books")
    val expires = System.currentTimeMillis() + 120_000
    val session = CloudSession(CloudIdentity("original-account", "device", "a@example.test", null), "a".repeat(64), expires)
    val other = CloudSession(CloudIdentity("other-account", "other-device", "b@example.test", null), "b".repeat(64), expires)
    val server = SwitchServer(session, other)
    val api = CloudApiClient(server::connect)
    val epub = cloudEpub(fixed = false)
    val txt = SwitchBook("Local filename", "Multilingual source. ".repeat(30))
    val titles = mapOf(epub to "港の本 · 雲端修訂版", txt to "새 제목 · 2.0")
    val author = "林海 · مها"
    try {
        CloudSessionStore(scratch).save(session)
        for ((book, title) in titles) server.accountA.seed(book, original = true, title = title, author = author)
        Library(scratch, name, files).use { library ->
            val sync = CloudLibrarySync(scratch, library, api)
            val rows = sync.synchronize(session).originals.associateBy { it.id }
            for ((source, title) in titles) {
                val book = sync.download(session, rows.getValue(source.id))
                check(book.title == title && book.author == author) {
                    "Downloaded ${source.format} lost cloud metadata: ${book.title} / ${book.author}"
                }
                check(book.id == source.sha256 && library.file(book).readBytes().contentEquals(source.bytes))
                check(book.opened == 0L && book.cloudOriginalOwner == sha256OfCloudString(session.identity.accountId))
            }
            check(sync.synchronize(session).sent == 0)
        }
        Library(scratch, name, files).use { library ->
            val sync = CloudLibrarySync(scratch, library, api)
            val rows = sync.synchronize(session).originals.associateBy { it.id }
            check(server.accountA.writes.isEmpty())
            for ((source, title) in titles) {
                val reopened = library.books().single { it.id == source.sha256 }
                check(reopened.title == title && reopened.author == author && reopened.authorEdited && reopened.opened == 0L)
                check(reopened.matchesShelfSearch(author) && reopened.matchesShelfSearch(title))
                if (source === epub) check(reopened.originalTitle == epub.title && reopened.matchesShelfSearch(epub.title))
            }
            val book = library.books().single { it.id == epub.sha256 }
            check(library.editBookDetails(book.id, "Edited locally", "Local author"))
            library.setPosition(book.id, 0, 5, reopened = true)
            library.saveMark(book.id, 0, "Local note", 5)
            val edited = library.books().single { it.id == book.id }
            val marks = library.marks(book.id)
            check(edited.title == "Edited locally" && edited.author == "Local author" && edited.sourceOffset == 5)
            check(marks.single().let { it.bookmarked && it.note == "Local note" && it.sourceOffset == 5 })
            check(library.file(book).delete())
            check(sync.download(session, rows.getValue(epub.id)) == edited)
            check(library.file(edited).readBytes().contentEquals(epub.bytes))
            check(library.books().size == 2 && library.books().contains(edited) && library.marks(book.id) == marks)
        }
        return "PASS: Android cloud TXT and EPUB titles and authors, cold reload, local edits and marks on original recovery"
    } finally {
        scratch.deleteDatabase(name)
        directory.deleteRecursively()
    }
}

internal enum class CloudTransferCase { REMOVE, CANCEL_REMOVE, REMOVE_SESSION_CHANGED, UPLOAD, CANCEL_DOWNLOAD, SESSION_CHANGED, DOWNLOAD, DOWNLOAD_PROGRESS_FAILURE }
internal data class CloudTransferStep(val title: String, val scenario: CloudTransferCase,
                                      val edition: String? = null, val beforeAction: () -> Unit = {})

internal fun verifyDeferredReaderCloudProgress(context: Context): String {
    val name = "cloud-active-reader-" + UUID.randomUUID()
    val directory = File(context.cacheDir, name).apply { check(mkdir()) }
    val scratch = object : ContextWrapper(context) {
        override fun getNoBackupFilesDir(): File = directory
        override fun getCacheDir(): File = directory
    }
    val expires = System.currentTimeMillis() + 600_000
    val owner = CloudSession(CloudIdentity("protected-reader", "phone", "a@example.test", null), "a".repeat(64), expires)
    val other = CloudSession(CloudIdentity("other", "tablet", "b@example.test", null), "b".repeat(64), expires)
    val server = SwitchServer(owner, other)
    val book = SwitchBook("Protected reading", "Harbor sample ".repeat(100))
    val sessionStore = CloudSessionStore(scratch)
    try {
        sessionStore.save(owner)
        server.accountA.seed(book, original = true, progress = 5)
        Library(scratch, name, File(directory, "books")).use { library ->
            val local = library.importCloudBook(book.cloudOriginal, book.bytes.inputStream(), sha256OfCloudString(owner.identity.accountId))
            val api = CloudApiClient(server::connect)
            var sync = CloudLibrarySync(scratch, library, api)
            sync.synchronize(owner)
            check(library.books().single().sourceOffset == 5)
            sync.protectedReadingBookID = book.id
            server.accountA.peerProgress(book, CloudReadingAnchor.Txt(15, "utf-8"))
            check(sync.synchronize(owner).pending == 1 && library.books().single().sourceOffset == 5)
            sync = CloudLibrarySync(scratch, library, api)
            check(sync.synchronize(owner).pending == 0 && library.books().single().sourceOffset == 15)
            sync.protectedReadingBookID = book.id
            server.accountA.peerProgress(book, CloudReadingAnchor.Txt(25, "utf-8"))
            check(sync.synchronize(owner).pending == 1 && library.books().single().sourceOffset == 15)
            library.setPosition(local.id, 0, 20, reopened = true)
            sync = CloudLibrarySync(scratch, library, api)
            sync.synchronize(owner)
            val submitted = server.accountA.writes.last { it.optString("type") == "progress.set" }
            check(submitted.getLong("baseRev") == 2L && submitted.getJSONObject("value").getJSONObject("anchor").getInt("offset") == 20)
        }
        return "PASS: active reader defers remote progress across process recreation and preserves the prior revision for concurrent edits"
    } finally {
        sessionStore.clear(owner)
        scratch.deleteDatabase(name)
        directory.deleteRecursively()
    }
}

internal fun verifyIntegratedCloudQueueLarge(context: Context,
    exercise: (Context, Library, CloudApiClient, String, String) -> Unit): String {
    val name = "cloud-queue-large-" + UUID.randomUUID()
    val directory = File(context.cacheDir, name).apply { check(mkdir()) }
    val scratch = object : ContextWrapper(context) {
        override fun getNoBackupFilesDir(): File = directory
        override fun getCacheDir(): File = directory
    }
    val expires = System.currentTimeMillis() + 600_000
    val owner = CloudSession(CloudIdentity("large-queue", "phone", "a@example.test", null), "a".repeat(64), expires)
    val other = CloudSession(CloudIdentity("other", "tablet", "b@example.test", null), "b".repeat(64), expires)
    val server = SwitchServer(owner, other)
    val first = SwitchBook("Harbor · 海港 · 港の本 · 항구 · الميناء", "First reading sample. ".repeat(40))
    val second = SwitchBook(first.title, "Other reading sample. ".repeat(40))
    val sessions = CloudSessionStore(scratch)
    try {
        sessions.save(owner)
        server.accountA.seed(first, original = true)
        server.accountA.seed(second, original = true, progress = 4)
        server.accountA.historyEnabled = true
        server.accountA.seedHistory(second, 18)
        Library(scratch, name, File(directory, "books")).use { library ->
            exercise(scratch, library, CloudApiClient(server::connect), first.sha256.take(8), second.sha256.take(8))
            check(library.books().isEmpty())
            check(server.accountA.originalRequests.isEmpty() && server.accountA.writes.isEmpty() && server.accountB.requestCount == 0)
            check(CloudLibrarySync(scratch, library, CloudApiClient(server::connect)).backupEnabled(owner) == false)
        }
        return "PASS: Android integrated sync queue at 200% dark theme distinguishes mixed RTL editions and filters real catalog tasks"
    } finally {
        sessions.clear(owner)
        sessions.clear(other)
        scratch.deleteDatabase(name)
        directory.deleteRecursively()
    }
}

internal fun verifyIntegratedCloudShelf(context: Context,
    exercise: (Context, Library, CloudApiClient, String, String) -> Unit): String {
    val name = "cloud-integrated-" + UUID.randomUUID()
    val directory = File(context.cacheDir, name).apply { check(mkdir()) }
    val scratch = object : ContextWrapper(context) {
        override fun getNoBackupFilesDir(): File = directory
        override fun getCacheDir(): File = directory
    }
    val expires = System.currentTimeMillis() + 600_000
    val owner = CloudSession(CloudIdentity("integrated", "phone", "a@example.test", null), "a".repeat(64), expires)
    val other = CloudSession(CloudIdentity("other", "tablet", "b@example.test", null), "b".repeat(64), expires)
    val server = SwitchServer(owner, other)
    val selected = SwitchBook("Shared edition", "Selected original " + "reading sample ".repeat(50))
    val cancelled = SwitchBook(selected.title, "Different edition " + "reading sample ".repeat(50))
    val store = CloudSessionStore(scratch)
    try {
        store.save(owner)
        server.accountA.seed(selected, original = true)
        server.accountA.seed(cancelled, original = true, progress = 4,
            lastReadingAt = System.currentTimeMillis() + 3_600_000)
        server.accountA.historyEnabled = true
        server.accountA.seedHistory(cancelled, 18)
        Library(scratch, name, File(directory, "books")).use { library ->
            exercise(scratch, library, CloudApiClient(server::connect), selected.sha256.take(8), cancelled.sha256.take(8))
            val imported = library.books().single()
            check(imported.id == selected.sha256 && library.file(imported).readBytes().contentEquals(selected.bytes))
            check(server.accountA.originalRequests == listOf("GET" to selected.id))
            check(server.accountA.writes.isEmpty() && server.accountB.requestCount == 0)
            val sync = CloudLibrarySync(scratch, library, CloudApiClient(server::connect))
            check(sync.backupEnabled(owner) == false)
            val newSource = SwitchBook("Local backup", "The local harbor. ".repeat(60))
            val newBook = library.importBook("${newSource.title}.txt", newSource.bytes.inputStream())
            library.setPosition(newBook.id, 0, 12, reopened = true)
            library.saveMark(newBook.id, 0, "Private note", 24)
            val result = sync.synchronize(owner)
            check(result.pending == 0 && result.rejected == 0)
            val submitted = server.accountA.writes.filter { operation ->
                operation.optString("id") == newSource.id || operation.optJSONObject("value")?.optString("bookId") == newSource.id
            }
            check(submitted.map { it.getString("type") }.toSet() == setOf("book.upsert", "progress.set", "bookmark.upsert"))
            val tasks = sync.tasks(owner).associateBy { it.id }
            check(submitted.all { tasks[it.getString("opId")]?.status == CloudSyncTask.Status.DONE })
            check(sync.tasks(other).isEmpty())
            check(!sync.backupOriginals(owner, sync.shelf(owner)))
            check(server.accountA.originalRequests == listOf("GET" to selected.id))
            sync.setBackupEnabled(owner, true)
            check(sync.backupOriginals(owner, sync.shelf(owner)))
            check(server.accountA.originalRequests == listOf("GET" to selected.id, "PUT" to newSource.id))
            val upload = sync.tasks(owner).single { it.id == "upload:" + newSource.id }
            check(upload.status == CloudSyncTask.Status.DONE && upload.bytes == newSource.bytes.size.toLong() && upload.total == upload.bytes)
            sync.removeOriginal(owner, sync.originals(owner).single { it.id == newSource.id })
            check(!sync.backupOriginals(owner, sync.shelf(owner)))
            check(server.accountA.originalRequests.last() == ("DELETE" to newSource.id))
            check(library.file(newBook).readBytes().contentEquals(newSource.bytes))
            val otherName = "$name-other-library"
            try {
                Library(scratch, otherName, File(directory, "other-books")).use { otherLibrary ->
                    check(CloudLibrarySync(scratch, otherLibrary, CloudApiClient(server::connect)).backupEnabled(owner) == null)
                }
            } finally {
                scratch.deleteDatabase(otherName)
            }
        }
        return "PASS: integrated native cloud shelf kept same-title editions separate and downloaded one confirmed original"
    } finally {
        store.clear(owner)
        store.clear(other)
        scratch.deleteDatabase(name)
        directory.deleteRecursively()
    }
}

internal fun verifyCloudShelfRecreation(context: Context, read: (CloudApiClient, String, () -> Unit) -> Unit): String {
    // Activity.recreate() reopens the application library and its Keystore session.
    val store = CloudSessionStore(context)
    check(store.load() == null)
    val expires = System.currentTimeMillis() + 300_000
    val owner = CloudSession(CloudIdentity("return-test", "phone", "owner@example.test", null), "c".repeat(64), expires)
    val other = CloudSession(CloudIdentity("other-test", "tablet", "other@example.test", null), "d".repeat(64), expires)
    val server = SwitchServer(owner, other)
    val title = "Harbor return 11"
    val first = "Chapter 1: Departure\n\n" + "Through the mist. ".repeat(480) + "\n\n"
    val book = SwitchBook(title, first + "Chapter 2: Return\n\nRecreated harbor signal. " + UUID.randomUUID())
    for (i in 1..24) {
        val item = if (i == 11) book else SwitchBook("Harbor return " + i.toString().padStart(2, '0'), "edition $i")
        server.accountA.seed(item, progress = 7, bookmarks = listOf(5))
    }
    Library(context).use { library ->
        val local = library.importCloudBook(book.cloudOriginal, book.bytes.inputStream(), sha256OfCloudString("return-test"))
        try {
            store.save(owner)
            library.setPosition(local.id, 0, first.length, reopened = true)
            read(CloudApiClient(server::connect), title) { store.save(other) }
            check(store.load()?.token == other.token)
            check(server.accountA.requestCount == 1 && server.accountA.writes.isEmpty() && server.accountB.requestCount == 0)
        } finally {
            store.clear(owner)
            store.clear(other)
            library.writableDatabase.delete("books", "id = ?", arrayOf(local.id))
            library.file(local).delete()
        }
    }
    return "PASS: cloud shelf restored row 11 after recreation and rotation offline, then discarded the old session"
}

internal fun verifyCloudShelfReader(context: Context,
    read: (Context, Library, CloudApiClient, String, String, () -> Unit) -> Unit): String {
    val name = "cloud-reader-" + UUID.randomUUID()
    val directory = File(context.cacheDir, name).apply { check(mkdir()) }
    val scratch = object : ContextWrapper(context) {
        override fun getNoBackupFilesDir(): File = directory
        override fun getCacheDir(): File = directory
    }
    val expires = System.currentTimeMillis() + 120_000
    val session = CloudSession(CloudIdentity("reader", "phone", "a@example.test", null), "a".repeat(64), expires)
    val second = CloudSession(CloudIdentity("other", "tablet", "b@example.test", null), "b".repeat(64), expires)
    val server = SwitchServer(session, second)
    val api = CloudApiClient(server::connect)
    val store = CloudSessionStore(scratch)
    val first = "Chapter 1: Departure\n\n" + "At the harbor. ".repeat(480) + "\n\n"
    val book = SwitchBook("Lighthouse", first + "Chapter 2: Return\n\nThe harbor signal was restored.\n\n")
    val missing = SwitchBook(book.title, "Earlier edition")
    try {
        store.save(session)
        server.accountA.seed(book, original = false, progress = 7, bookmarks = listOf(5))
        server.accountA.seed(missing, original = true)
        Library(scratch, name, File(directory, "books")).use { library ->
            val local = library.importCloudBook(book.cloudOriginal, book.bytes.inputStream(), sha256OfCloudString("reader"))
            val sync = CloudLibrarySync(scratch, library, api)
            check(runCatching { sync.localShelfBook(session, missing.id) }.exceptionOrNull() is CloudApiFailure)
            library.setPosition(local.id, 0, first.length, reopened = true)
            read(scratch, library, api, book.sha256.take(8), missing.sha256.take(8)) { store.save(second) }
            check(store.load()?.token == second.token)
            val denied = runCatching { sync.localShelfBook(second, book.id) }.exceptionOrNull()
            check(denied is CloudApiFailure && denied.code == "book_missing")
            val stale = runCatching { sync.localShelfBook(session, book.id) }.exceptionOrNull()
            check(stale is CloudApiFailure && stale.code == "session_changed")
            check(library.books().single().sourceOffset != 7)
            check(library.file(local).readBytes().contentEquals(book.bytes) && library.marks(local.id).isEmpty())
            check(server.accountA.requestCount == 1 && server.accountA.originalRequests.isEmpty())
            check(server.accountA.writes.isEmpty() && server.accountB.requestCount == 0)
        }
        return "PASS: Android cloud shelf opened the local edition twice at chapter 2, returned without network, hid old session"
    } finally {
        store.clear(session)
        store.clear(second)
        scratch.deleteDatabase(name)
        directory.deleteRecursively()
    }
}

internal fun verifyCloudShelfTransfers(context: Context,
    exercise: (Context, Library, CloudApiClient, String, String, () -> Unit, () -> Unit) -> Unit): String {
    val name = "shelf-transfer-" + UUID.randomUUID()
    val directory = File(context.cacheDir, name).apply { check(mkdir()) }
    val storage = object : ContextWrapper(context) {
        override fun getNoBackupFilesDir(): File = directory
        override fun getCacheDir(): File = directory
    }
    val expires = System.currentTimeMillis() + 180_000
    val session = CloudSession(CloudIdentity("reader", "phone", "a@example.test", null), "a".repeat(64), expires)
    val second = CloudSession(CloudIdentity("other", "tablet", "b@example.test", null), "b".repeat(64), expires)
    val server = SwitchServer(session, second)
    val cloud = server.accountA
    val store = CloudSessionStore(storage)
    val (selected, foreign) = listOf("North", "South").map {
        SwitchBook("Tide", "Chapter 1: $it\n\nThe lantern was lit at the harbor.\n\n")
    }.sortedBy { it.id }
    cloud.seed(selected, original = true, progress = 20, bookmarks = listOf(24), labels = mapOf(24 to "夜航"))
    cloud.seed(foreign, original = true)
    cloud.uploadFailures.addAll(listOf("quota_exceeded", "upload_in_progress"))
    val transfers = listOf("GET" to selected.id, "DELETE" to selected.id) + List(3) { "PUT" to selected.id }
    try {
        store.save(session)
        Library(storage, name, File(directory, "books")).use { library ->
            val locked = library.importCloudBook(foreign.cloudOriginal, foreign.bytes.inputStream(), sha256OfCloudString(second.identity.accountId))
            val initial = library.books()
            exercise(storage, library, CloudApiClient(server::connect), selected.sha256.take(8), foreign.sha256.take(8), {
                check(cloud.requestCount == 1 && cloud.originalRequests.isEmpty() && library.books() == initial)
            }, {
                check(cloud.originalRequests == transfers && cloud.uploadFailures.isEmpty())
                store.save(second)
            })
            check(store.load()?.token == second.token && server.accountB.requestCount == 0)
            check(cloud.writes.isEmpty() && cloud.originalRequests == transfers)
            val copy = library.books().single { it.id == selected.sha256 }
            check(copy.cloudOriginalOwner == sha256OfCloudString(session.identity.accountId) && copy.sourceOffset == 20)
            check(library.file(copy).readBytes().contentEquals(selected.bytes))
            check(library.marks(copy.id).single().sourceOffset == 24)
            check(library.file(locked).readBytes().contentEquals(foreign.bytes))
        }
        return "PASS: Android shelf row download, remove, reupload, cancellation, foreign edition and stale confirmation\n" +
            "PASS: Android upload quota, busy transfer and manual retry with local reading data intact"
    } finally {
        store.clear(session)
        store.clear(second)
        storage.deleteDatabase(name)
        directory.deleteRecursively()
    }
}

internal fun verifyScopedOriginalTransfers(context: Context,
    transfer: (Context, Library, CloudApiClient, CloudTransferStep) -> Unit,
    readShelf: (Context, Library, CloudApiClient, String, String) -> Unit): String {
    val name = "cloud-transfer-${UUID.randomUUID()}"
    val directory = File(context.cacheDir, name).apply { check(mkdir()) }
    val scratch = object : ContextWrapper(context) {
        override fun getNoBackupFilesDir(): File = directory
        override fun getCacheDir(): File = directory
    }
    // Long UI flow exceeds 120s; keep the session valid so only explicit switches trigger session_changed.
    val expires = System.currentTimeMillis() + 1_200_000
    val session = CloudSession(CloudIdentity("transfer", "sender", "a@example.test", null), "a".repeat(64), expires)
    val second = CloudSession(CloudIdentity("second", "other", "b@example.test", null), "b".repeat(64), expires)
    val server = SwitchServer(session, second)
    val api = CloudApiClient(server::connect)
    val cloud = server.accountA
    val store = CloudSessionStore(scratch)
    val upload = SwitchBook("Harbor", "The morning at the harbor. ".repeat(40))
    val download = SwitchBook("Island", "The island across the bay. ".repeat(40))
    val otherEdition = SwitchBook(download.title, "The other edition. ".repeat(40))
    val queued = SwitchBook("Queued", "An offline bookmark. ".repeat(40))
    val privateBook = SwitchBook("Private", "Only on this device. ".repeat(40))
    val path = File(directory, "cloud-sync-${sha256OfCloudString(session.identity.accountId)}.json")
    fun ledger() = JSONObject(path.readText())
    try {
        store.save(session)
        cloud.seed(upload)
        cloud.seed(otherEdition, original = true)
        cloud.seed(download, original = true)
        cloud.seed(queued)
        Library(scratch, name, File(directory, "books")).use { library ->
            fun importLocal(source: SwitchBook) = library.importBook("${source.title}.txt", source.bytes.inputStream())
            fun local(source: SwitchBook) = library.books().single { it.id == source.sha256 }
            val sync = CloudLibrarySync(scratch, library, api)
            importLocal(upload)
            importLocal(queued)
            check(sync.synchronize(session).sent == 0)
            val cachedRequests = cloud.requestCount
            check(sync.cachedShelf(session)?.map { it.book.id }?.toSet() ==
                setOf(upload.id, queued.id, download.id, otherEdition.id))
            check(cloud.requestCount == cachedRequests)
            library.saveMark(queued.sha256, 0, "Waiting", 7)
            cloud.retryBookmarks = true
            check(sync.synchronize(session).pending == 1)
            val pending = cloud.writes.single().getString("opId")
            val cursor = ledger().getJSONObject("remote").getLong("cursor")
            cloud.retryBookmarks = false
            importLocal(privateBook)
            library.setPosition(privateBook.sha256, 0, 32, reopened = true)
            library.saveMark(privateBook.sha256, 0, "Local", 17)
            cloud.peerProgress(queued, CloudReadingAnchor.Txt(14, "utf-8"))
            cloud.peerProgress(download, CloudReadingAnchor.Txt(23, "utf-8"))
            cloud.peerBookmark(download, CloudReadingAnchor.Txt(35, "utf-8"), "海島")

            fun island(scenario: CloudTransferCase, beforeAction: () -> Unit = {}) =
                transfer(scratch, library, api, CloudTransferStep(download.title, scenario, download.sha256.take(8), beforeAction))
            fun expectNoTransfer(scenario: CloudTransferCase, beforeAction: () -> Unit = {}) {
                val books = library.books()
                val marks = books.associate { it.id to library.marks(it.id) }
                val journal = path.readText()
                val requests = cloud.requestCount
                val originals = cloud.originalRequests.toList()
                island(scenario, beforeAction)
                // Only the snapshot for opening the picker is allowed, even if a stale dialog is confirmed.
                check(cloud.requestCount == requests + 1 && cloud.originalRequests == originals)
                check(server.accountB.requestCount == 0)
                check(path.readText() == journal && library.books() == books)
                check(books.all { library.marks(it.id) == marks.getValue(it.id) })
            }

            transfer(scratch, library, api, CloudTransferStep(upload.title, CloudTransferCase.UPLOAD))
            expectNoTransfer(CloudTransferCase.CANCEL_DOWNLOAD)
            expectNoTransfer(CloudTransferCase.SESSION_CHANGED) { check(store.clear(session)) }
            check(store.load() == null)
            store.save(session)
            expectNoTransfer(CloudTransferCase.SESSION_CHANGED) { store.save(second) }
            check(store.load()?.token == second.token)
            val staleCache = runCatching { sync.cachedShelf(session) }.exceptionOrNull()
            check(staleCache is CloudApiFailure && staleCache.code == "session_changed")
            store.save(session)
            island(CloudTransferCase.DOWNLOAD)
            check(cloud.originalRequests == listOf("PUT" to upload.id, "GET" to download.id))
            check(library.books().none { it.id == otherEdition.sha256 })
            check(local(download).sourceOffset == 23)
            check(library.marks(download.sha256).single().let { it.sourceOffset == 35 && it.bookmarkLabel == "海島" })
            library.setPosition(download.sha256, 0, 46, reopened = true)
            library.saveMark(download.sha256, 0, "Unsent", 58, slot = 1)
            val marks = library.marks(download.sha256)
            check(marks.map { it.sourceOffset } == listOf(35, 58))
            sync.evictLocalOriginal(session, sync.originals(session).single { it.id == download.id })
            check(!library.file(local(download)).exists())
            check(local(download).sourceOffset == 46 && library.marks(download.sha256) == marks)
            expectNoTransfer(CloudTransferCase.CANCEL_DOWNLOAD)
            check(!library.file(local(download)).exists())
            island(CloudTransferCase.DOWNLOAD)
            check(library.file(local(download)).readBytes().contentEquals(download.bytes))
            check(local(download).sourceOffset == 46 && library.marks(download.sha256) == marks)
            check(local(queued).opened == 0L && ledger().getJSONObject("remote").getLong("cursor") == cursor)
            check(ledger().getJSONArray("pending").getJSONObject(0).getString("opId") == pending)
            check(cloud.writes.size == 1)
            check(cloud.originalRequests == listOf("PUT" to upload.id, "GET" to download.id, "GET" to download.id))
            val beforeRemoval = path.readText()
            val reader = SwitchServer(session, second)
            val shelfApi = CloudApiClient(reader::connect)
            val shelfSync = CloudLibrarySync(scratch, library, shelfApi)
            val earlier = SwitchBook("Atlas", "Earlier edition".toByteArray(), "epub")
            val latest = SwitchBook("Atlas", "Later edition".toByteArray(), "epub")
            val chart = SwitchBook("Chart", "PDF chart".toByteArray(), "pdf")
            val remote = reader.accountA
            check(shelfSync.shelf(session).isEmpty())
            remote.seed(earlier, author = "Mira")
            remote.seed(latest, original = true)
            remote.seed(chart)
            remote.peerProgress(earlier, CloudReadingAnchor.Chapter(1, 46, null), 37.5)
            remote.peerProgress(chart, CloudReadingAnchor.Pdf(6))
            remote.peerBookmark(earlier, CloudReadingAnchor.Chapter(1, 7, null), "")
            remote.peerBookmark(earlier, CloudReadingAnchor.Chapter(0, 83, null), "海港 · 항구 · ميناء")
            val shelf = shelfSync.shelf(session)
            check(shelf.single { it.book.id == earlier.id }.bookmarks.map { it.label } == listOf("海港 · 항구 · ميناء", ""))
            check(shelf.single { it.book.id == latest.id }.bookmarks.isEmpty())
            check(shelf.single { it.book.id == chart.id }.position == CloudReadingAnchor.Pdf(6))
            val previousBooks = library.books()
            readShelf(scratch, library, shelfApi, earlier.sha256.take(8), latest.sha256.take(8))
            check(remote.writes.isEmpty() && remote.originalRequests.isEmpty() && reader.accountB.requestCount == 0)
            check(library.books() == previousBooks && library.marks(download.sha256) == marks && path.readText() == beforeRemoval)
            val changed = CloudApiClient({ url ->
                if (url.path.endsWith("/sync/snapshot")) store.save(second)
                reader.connect(url)
            })
            val staleShelf = runCatching { CloudLibrarySync(scratch, library, changed).shelf(session) }.exceptionOrNull()
            check(staleShelf is CloudApiFailure && staleShelf.code == "session_changed")
            check(store.load()?.token == second.token)
            store.save(session)
            val selectedCopy = sync.originals(session).single { it.id == download.id }
            expectNoTransfer(CloudTransferCase.CANCEL_REMOVE)
            expectNoTransfer(CloudTransferCase.REMOVE_SESSION_CHANGED) { store.save(second) }
            check(store.load()?.token == second.token)
            store.save(session)
            val localFile = library.file(local(download))
            val damaged = ByteArray(download.bytes.size) { 65 }
            localFile.writeBytes(damaged)
            check(download.id !in sync.localOriginals(session).available) { "Damaged original shown as readable" }
            val openFailure = runCatching { sync.localShelfBook(session, download.id) }.exceptionOrNull()
            check(openFailure is CloudApiFailure)
            val mismatch = runCatching { sync.removeOriginal(session, selectedCopy) }.exceptionOrNull()
            check(mismatch is CloudApiFailure && mismatch.code == "file_mismatch")
            check(cloud.originalRequests.size == 3)
            expectNoTransfer(CloudTransferCase.CANCEL_DOWNLOAD)
            check(localFile.readBytes().contentEquals(damaged))
            localFile.writeBytes(download.bytes)
            check(sync.localShelfBook(session, download.id).sourceOffset == 46)
            val staleRepair = runCatching { sync.transferOriginal(session, selectedCopy) }.exceptionOrNull()
            check(staleRepair is CloudApiFailure && staleRepair.code == "original_changed")
            check(cloud.originalRequests.size == 3)
            check(localFile.readBytes().contentEquals(download.bytes))
            check(sync.localShelfBook(session, download.id).sourceOffset == 46)
            check(library.marks(download.sha256) == marks && path.readText() == beforeRemoval)
            localFile.writeBytes(damaged)
            check(download.id !in sync.localOriginals(session).available) { "Damaged original shown as readable" }
            island(CloudTransferCase.DOWNLOAD)
            check(cloud.originalRequests.drop(3) == listOf("GET" to download.id))
            check(localFile.readBytes().contentEquals(download.bytes))
            check(sync.localShelfBook(session, download.id).sourceOffset == 46)
            check(library.marks(download.sha256) == marks && path.readText() == beforeRemoval)
            island(CloudTransferCase.REMOVE)
            check(cloud.originalRequests.drop(4) == listOf("DELETE" to download.id))
            check(localFile.readBytes().contentEquals(download.bytes))
            check(local(download).sourceOffset == 46 && library.marks(download.sha256) == marks)
            check(path.readText() == beforeRemoval)
            island(CloudTransferCase.UPLOAD)
            val oldRemoval = runCatching { sync.removeOriginal(session, selectedCopy) }.exceptionOrNull()
            check(oldRemoval is CloudApiFailure && oldRemoval.code == "original_changed")
            check(cloud.originalRequests.drop(4) == listOf("DELETE" to download.id, "PUT" to download.id))
            check(path.readText() == beforeRemoval && cloud.writes.size == 1)
            val explicit = CloudLibrarySync(scratch, library, api).synchronize(session)
            check(explicit.pending == 0 && explicit.rejected == 0 && local(queued).sourceOffset == 14)
            check(cloud.writes[1].getString("opId") == pending)
            val writes = cloud.writes.drop(2)
            check(writes.filter { it.optJSONObject("value")?.optString("bookId") == privateBook.id || it.optString("id") == privateBook.id }
                .map { it.getString("type") }.toSet() == setOf("book.upsert", "progress.set", "bookmark.upsert"))
            check(writes.single { it.getString("type") == "progress.set" && it.getString("id") == download.id }
                .getLong("baseRev") == 1L)
            check(cloud.bookmarkLabel(download, 58) != null && cloud.bookmarkLabel(download, 35) == "海島")
            val displayed = sync.originals(session).single { it.id == queued.id }
            cloud.restoreBook(queued, 3)
            val stale = runCatching { sync.transferOriginal(session, displayed) }.exceptionOrNull()
            check(stale is CloudApiFailure && stale.code == "original_changed" && cloud.originalRequests.size == 6)

            // Simulate a progress write failure after the original has been committed.
            val partial = SwitchBook("Jetty", "The boats beside the jetty. ".repeat(40))
            cloud.seed(partial, original = true, progress = 23)
            library.writableDatabase.execSQL("""
                CREATE TRIGGER reject_progress BEFORE UPDATE OF opened ON books
                WHEN NEW.id = '${partial.sha256}'
                BEGIN SELECT RAISE(ABORT, 'simulated progress write failure'); END
            """.trimIndent())
            transfer(scratch, library, api, CloudTransferStep(partial.title, CloudTransferCase.DOWNLOAD_PROGRESS_FAILURE))
            check(local(partial).opened == 0L && library.file(local(partial)).readBytes().contentEquals(partial.bytes))

            // The account can also change while the confirmation refresh or the file request is in flight.
            val selected = sync.originals(session).single { it.id == otherEdition.id }
            for (route in listOf("/sync/snapshot", "/original")) {
                val changingApi = CloudApiClient({ url ->
                    if (url.path.endsWith(route)) store.save(second)
                    server.connect(url)
                })
                val journal = path.readText()
                val requests = cloud.originalRequests.size
                val result = runCatching { CloudLibrarySync(scratch, library, changingApi).transferOriginal(session, selected) }
                val error = result.exceptionOrNull()
                check(error is CloudApiFailure && error.code == "session_changed")
                check(cloud.originalRequests.drop(requests) == if (route == "/original") listOf("GET" to selected.id) else emptyList())
                check(store.load()?.token == second.token && path.readText() == journal)
                check(library.books().none { it.id == otherEdition.sha256 })
                check(!File(directory, "books/${otherEdition.sha256}").exists())
                check(directory.list().orEmpty().none { it.startsWith("cloud-original-") })
                store.save(session)
            }
        }
        return "PASS: Android download confirmation, same-title editions, cancel, sign-out and account switch before transfer\n" +
            "PASS: Android read-only cloud shelf, missing originals, EPUB positions, PDF and account switch\n" +
            "PASS: Android revision-bound removal, cancel, switched account, damaged copy and reupload\n" +
            "PASS: Android single-original upload, download, repair, pending queue and unrelated books isolated until explicit sync"
    } finally {
        store.clear(session)
        scratch.deleteDatabase(name)
        directory.deleteRecursively()
    }
}

internal fun verifyCloudProgressChoices(context: Context,
    choose: (Context, Library, CloudApiClient, Boolean, () -> Unit) -> Unit): String {
    val name = "cloud-positions-${UUID.randomUUID()}"
    val directory = File(context.cacheDir, name).apply { check(mkdir()) }
    val scratch = object : ContextWrapper(context) {
        override fun getNoBackupFilesDir(): File = directory
        override fun getCacheDir(): File = directory
    }
    val expires = System.currentTimeMillis() + 300_000
    val session = CloudSession(CloudIdentity("reader", "device", "a@example.test", null), "a".repeat(64), expires)
    val other = CloudSession(CloudIdentity("another", "peer", "b@example.test", null), "b".repeat(64), expires)
    val server = SwitchServer(session, other)
    val cloud = server.accountA
    val book = SwitchBook("Reading choices", "A book read on three devices. ".repeat(40))
    val store = CloudSessionStore(scratch)
    try {
        store.save(session)
        cloud.seed(book, original = true, progress = 3)
        cloud.addCandidate(book, "first", 6)
        Library(scratch, name, File(directory, "books")).use { library ->
            val api = CloudApiClient(server::connect)
            val sync = CloudLibrarySync(scratch, library, api)
            check(sync.transferOriginal(session, sync.originals(session).single()) == 0)
            check(cloud.writes.isEmpty() && library.books().single().opened == 0L)
            val displayed = sync.synchronize(session).conflicts.single()
            cloud.peerProgress(book, CloudReadingAnchor.Txt(9, "utf-8"))
            val changed = sync.synchronize(session, displayed, true)
            check(changed.progressReviewChanged && changed.conflicts.single().revision == 2L)
            cloud.addCandidate(book, "second", 12, 12.5)
            val more = sync.synchronize(session, changed.conflicts.single())
            check(more.progressReviewChanged && more.conflicts.size == 2 && cloud.writes.isEmpty())
            check(sync.synchronize(session).conflicts == more.conflicts)
            check(sync.savedReviews(other).positions.isEmpty())
            val foreign = sync.synchronize(other, more.conflicts.last(), true)
            check(foreign.progressReviewChanged && server.accountB.requestCount == 0)
            val countBeforeChoice = cloud.requestCount
            choose(scratch, library, api, true) { check(cloud.requestCount == countBeforeChoice) }
            check(sync.savedReviews(session).positions.isEmpty())
            check(library.books().single().sourceOffset == 12)
            val firstWrite = cloud.writes.single()
            check(firstWrite.getLong("baseRev") == 2L && firstWrite.getJSONObject("value").getInt("candidateCount") == 2)
            cloud.addCandidate(book, "third", 15)
            val last = sync.synchronize(session).conflicts.single()
            check(last.current == CloudReadingAnchor.Txt(12, "utf-8"))
            val countBeforeKeep = cloud.requestCount
            choose(scratch, library, api, false) { check(cloud.requestCount == countBeforeKeep) }
            check(sync.savedReviews(session).positions.isEmpty())
            check(library.books().single().sourceOffset == 12)
            check(cloud.writes.last().getJSONObject("value").let {
                it.getInt("candidateCount") == 1 && it.has("candidateId") && it.isNull("candidateId")
            })

            // The pre-upgrade outbox can also contain unrelated changes with valid operation IDs.
            cloud.addCandidate(book, "legacy", 18)
            library.saveMark(book.sha256, 0, "Keep this bookmark", 7)
            cloud.retryBookmarks = true
            val waiting = sync.synchronize(session)
            check(waiting.pending == 1)
            val pendingId = cloud.writes.last().getString("opId")
            val file = File(directory, "cloud-sync-${sha256OfCloudString(session.identity.accountId)}.json")
            val journal = JSONObject(file.readText())
            journal.getJSONArray("pending").put(JSONObject().put("type", "progress.resolve").put("id", book.id)
                .put("baseRev", waiting.conflicts.single().revision).put("opId", "old-choice")
                .put("value", JSONObject().put("candidateId", "legacy")))
            file.writeText(journal.toString())
            cloud.retryBookmarks = false
            cloud.addCandidate(book, "unseen", 21)
            val count = cloud.writes.size
            val upgraded = sync.synchronize(session)
            check(upgraded.progressReviewChanged && upgraded.pending == 0 && upgraded.conflicts.size == 2)
            check(cloud.writes.drop(count).single().getString("opId") == pendingId)
            check(cloud.bookmarkLabel(book, 7) != null && JSONObject(file.readText()).getJSONArray("pending").length() == 0)

            library.setPosition(book.sha256, 0, 24, reopened = true)
            val unsent = sync.synchronize(session, upgraded.conflicts.first(), true)
            check(unsent.progressReviewChanged && cloud.writes.size == count + 1)
            check(library.books().single().sourceOffset == 24)
            val synced = sync.synchronize(session)
            check(!synced.progressReviewChanged && synced.conflicts.all { it.current == CloudReadingAnchor.Txt(24, "utf-8") })
            check(cloud.writes.last().getString("type") == "progress.set")

            // The third candidate reaches the server after the client has checked the first two.
            cloud.beforeResolution = { cloud.addCandidate(book, "concurrent", 27) }
            val concurrent = sync.synchronize(session, synced.conflicts.first(), true)
            check(concurrent.progressReviewChanged && concurrent.rejected == 1 && concurrent.conflicts.size == 3)
            check(library.books().single().sourceOffset == 24)
            val confirmed = sync.synchronize(session, concurrent.conflicts.single { it.candidateId == "concurrent" }, true)
            check(!confirmed.progressReviewChanged && confirmed.conflicts.isEmpty() && library.books().single().sourceOffset == 27)

            // The peer resolves both candidates after our pull but before our push commits.
            cloud.addCandidate(book, "mine", 18)
            cloud.addCandidate(book, "peer", 21)
            val mine = sync.synchronize(session).conflicts.single { it.candidateId == "mine" }
            cloud.competingChoice = "peer"
            val lost = sync.synchronize(session, mine, true)
            check(lost.progressReviewChanged && lost.rejected == 1 && lost.pending == 0)
            check(lost.conflicts.isEmpty() && library.books().single().sourceOffset == 27)
            val writesAfterRace = cloud.writes.size
            val fresh = CloudLibrarySync(scratch, library, api)
            check(fresh.savedReviews(session).positions.isEmpty())
            val converged = fresh.synchronize(session)
            check(!converged.progressReviewChanged && converged.pending == 0 && converged.conflicts.isEmpty())
            check(library.books().single().sourceOffset == 21 && cloud.writes.size == writesAfterRace)

            // A failed connection leaves the operation in the outbox. Simulate reopening with a newer local page.
            cloud.addCandidate(book, "offline", 30)
            val offline = sync.synchronize(session).conflicts.single()
            fun disconnect(row: CloudProgressConflict) {
                cloud.beforeResolution = {
                    cloud.beforeResolution = null
                    throw java.io.IOException("Test network disconnected")
                }
                check(runCatching { sync.synchronize(session, row, true) }.exceptionOrNull() is java.io.IOException)
                check(JSONObject(file.readText()).getJSONArray("pending").length() == 1)
            }
            disconnect(offline)
            val interrupted = cloud.writes.last().getString("opId")
            library.setPosition(book.sha256, 0, 33, reopened = true)
            val resumed = CloudLibrarySync(scratch, library, api).synchronize(session)
            check(resumed.progressReviewChanged && resumed.pending == 0 && resumed.conflicts.size == 1)
            check(cloud.writes.count { it.getString("opId") == interrupted } == 1)
            check(library.books().single().sourceOffset == 33)
            // Without a page change the same operation ID must still reach the server on retry.
            disconnect(resumed.conflicts.single())
            val retry = cloud.writes.last().getString("opId")
            val retried = CloudLibrarySync(scratch, library, api).synchronize(session)
            check(!retried.progressReviewChanged && retried.pending == 0 && retried.conflicts.isEmpty())
            check(cloud.writes.count { it.getString("opId") == retry } == 2)
            check(library.books().single().sourceOffset == 30)

            // Distinguish a dropped response after commit from an interruption before commit.
            fun loseReceipt(row: CloudProgressConflict, useCandidate: Boolean = true,
                            afterCommit: (JSONObject) -> Unit = {}) {
                cloud.afterResolution = { updated ->
                    cloud.afterResolution = null
                    afterCommit(updated)
                    throw java.io.IOException("Test reply lost after commit")
                }
                check(runCatching { sync.synchronize(session, row, useCandidate) }.exceptionOrNull() is java.io.IOException)
                check(JSONObject(file.readText()).getJSONArray("pending").length() == 1)
            }
            fun resumeAfterCommit(repeat: CloudProgressConflict? = null): CloudSyncResult {
                val op = cloud.writes.last().getString("opId")
                val result = CloudLibrarySync(scratch, library, api).synchronize(session, repeat, true)
                check(cloud.writes.count { it.getString("opId") == op } == 1)
                check(result.pending == 0 && !JSONObject(file.readText()).has("progressOutcomeKey"))
                return result
            }
            cloud.addCandidate(book, "committed", 36, 37.5)
            val committed = sync.synchronize(session).conflicts.single()
            loseReceipt(committed)
            val recovered = resumeAfterCommit()
            check(!recovered.progressReviewChanged && recovered.conflicts.isEmpty() && recovered.received == 1)
            check(library.books().single().sourceOffset == 36)

            cloud.addCandidate(book, "keep", 39)
            val keep = sync.synchronize(session).conflicts.single()
            check(keep.currentPercent == 37.5)
            loseReceipt(keep, false)
            // An earlier release saved the review key but not the expected result.
            val older = JSONObject(file.readText()).apply { remove("progressOutcomeKey") }
            file.writeText(older.toString())
            check(!resumeAfterCommit().progressReviewChanged && library.books().single().sourceOffset == 36)

            cloud.addCandidate(book, "tap-again", 42)
            val repeated = sync.synchronize(session).conflicts.single()
            loseReceipt(repeated)
            check(!resumeAfterCommit(repeated).progressReviewChanged && library.books().single().sourceOffset == 42)

            cloud.addCandidate(book, "other-percent", 45, 40.0)
            loseReceipt(sync.synchronize(session).conflicts.single()) { it.put("percent", 41.0) }
            check(resumeAfterCommit().progressReviewChanged && library.books().single().sourceOffset == 42)
            cloud.addCandidate(book, "still-reading", 48)
            loseReceipt(sync.synchronize(session).conflicts.single())
            library.setPosition(book.sha256, 0, 51, reopened = true)
            check(resumeAfterCommit().progressReviewChanged && library.books().single().sourceOffset == 51)

            cloud.addCandidate(book, "more", 54)
            loseReceipt(sync.synchronize(session).conflicts.single())
            cloud.addCandidate(book, "not-seen", 57)
            val later = resumeAfterCommit()
            check(later.progressReviewChanged && later.conflicts.single().candidateId == "not-seen")
            check(library.books().single().sourceOffset == 51)
            loseReceipt(later.conflicts.single())
            cloud.peerProgress(book, CloudReadingAnchor.Txt(57, "utf-8"))
            check(resumeAfterCommit().progressReviewChanged && library.books().single().sourceOffset == 51)
            cloud.addCandidate(book, "replaced", 60)
            loseReceipt(sync.synchronize(session).conflicts.single())
            cloud.restoreBook(book, 3)
            cloud.restartPullAtSnapshot()
            check(resumeAfterCommit().progressReviewChanged && library.books().single().sourceOffset == 51)

            val historyBook = SwitchBook("Archived history", "A different reading history. ".repeat(40))
            cloud.seed(historyBook, original = true, progress = 3)
            check(sync.transferOriginal(session, sync.originals(session).single { it.id == historyBook.id }) == 0)
            cloud.addCandidate(historyBook, "archive-candidate", 12)
            check(sync.synchronize(session).conflicts.any { it.bookId == historyBook.id })
            val original = sync.originals(session).single { it.id == historyBook.id }
            check(sync.conflictHistory(session, original) == null)
            cloud.historyEnabled = true
            val archive = sync.synchronize(session)
            check(archive.conflicts.none { it.bookId == historyBook.id } && archive.pending == 0)
            val entry = checkNotNull(sync.conflictHistory(session, original)).single()
            val candidate = entry.getJSONArray("candidates").getJSONObject(0)
            val anchor = checkNotNull(CloudReadingAnchor.parse(candidate.getJSONObject("anchor")))
            check(anchor == CloudReadingAnchor.Txt(12, "utf-8"))
            check(CloudReadingAnchor.parse(entry.getJSONObject("accepted").getJSONObject("anchor")) == CloudReadingAnchor.Txt(3, "utf-8"))
            check(cloud.writes.any { it.getString("type") == "progress.archive" && it.getString("id") == historyBook.id })
            val restored = sync.synchronize(session, history = CloudHistoryRestore(original, anchor))
            check(restored.pending == 0 && restored.rejected == 0)
            check(library.books().single { it.id == historyBook.sha256 }.sourceOffset == 12)
            check(sync.conflictHistory(session, original)?.single()?.toString() == entry.toString())
            cloud.addCandidate(historyBook, "peer-archive-candidate", 15)
            cloud.peerArchivesNextConflict = true
            val peerArchive = sync.synchronize(session)
            check(peerArchive.rejected == 0 && peerArchive.conflicts.none { it.bookId == historyBook.id })
            check(sync.tasks(session).any { it.bookId == historyBook.id && it.status == CloudSyncTask.Status.DONE &&
                it.reason == "archive_completed_elsewhere" })
            check(sync.tasks(session).none { it.bookId == historyBook.id && it.status == CloudSyncTask.Status.BLOCKED })
            check(sync.conflictHistory(session, original)?.any { row ->
                (0 until row.getJSONArray("candidates").length()).any { row.getJSONArray("candidates").getJSONObject(it).getString("id") == "peer-archive-candidate" }
            } == true)
            cloud.addCandidate(historyBook, "lost-archive-receipt", 18)
            cloud.peerArchivesNextConflict = true
            cloud.afterResolution = {
                cloud.afterResolution = null
                throw java.io.IOException("Archive reply lost after commit")
            }
            check(runCatching { sync.synchronize(session) }.exceptionOrNull() is java.io.IOException)
            val reopened = CloudLibrarySync(scratch, library, api)
            val recoveredArchive = reopened.synchronize(session)
            check(recoveredArchive.pending == 0 && recoveredArchive.rejected == 0)
            check(reopened.tasks(session).any { it.bookId == historyBook.id && it.status == CloudSyncTask.Status.DONE &&
                it.reason == "archive_completed_elsewhere" })
        }
        return "PASS: Android saved progress UI, same-name candidates, choose and keep cloud, account isolation, stale, legacy, offline, lost replies and concurrent choices; history capability, archive and restore"
    } finally {
        store.clear(session)
        scratch.deleteDatabase(name)
        directory.deleteRecursively()
    }
}

internal data class CloudReviewExample(val label: String, val local: CloudReadingAnchor?,
                                       val current: CloudReadingAnchor, val candidate: CloudReadingAnchor)

internal fun verifyCloudProgressPercent(context: Context): String {
    val name = "cloud-percent-" + UUID.randomUUID()
    val directory = File(context.cacheDir, name).apply { check(mkdir()) }
    val folios = context.getSharedPreferences(name, Context.MODE_PRIVATE)
    val scratch = object : ContextWrapper(context) {
        override fun getNoBackupFilesDir(): File = directory
        override fun getCacheDir(): File = directory
        override fun getSharedPreferences(name: String, mode: Int) =
            if (name == "measured_folios") folios else super.getSharedPreferences(name, mode)
    }
    val session = CloudSession(CloudIdentity("percent", "phone", "reader@example.test", null),
        "a".repeat(64), System.currentTimeMillis() + 120_000)
    val server = SwitchServer(session, CloudSession(session.identity, "b".repeat(64), session.expiresAt))
    val text = SwitchBook("Ledger", "Harbor and lighthouse.\n".repeat(150))
    val flow = cloudEpub(fixed = false)
    val fixed = cloudEpub(fixed = true)
    try {
        Library(scratch, name, File(directory, "books")).use { library ->
            val sync = CloudLibrarySync(scratch, library, CloudApiClient(server::connect))
            fun send(expected: Map<SwitchBook, Double?>) {
                val prior = server.accountA.writes.size
                val report = sync.synchronize(session)
                check(report.sent == expected.size && report.rejected == 0 && report.pending == 0 &&
                    report.unavailable == 0 && report.conflicts.isEmpty()) { report }
                val writes = server.accountA.writes.drop(prior)
                check(writes.size == expected.size)
                for ((source, percent) in expected) {
                    val op = writes.single { it.getString("id") == source.id }
                    check(op.getString("type") == "progress.set")
                    val value = op.getJSONObject("value")
                    check(if (percent == null) !value.has("percent") else value.getDouble("percent") == percent) { value }
                }
            }
            for (source in listOf(text, flow, fixed)) {
                server.accountA.seed(source)
                library.importBook("${source.title}.${source.format}", source.bytes.inputStream())
            }
            library.setPosition(text.sha256, 0, 8, reopened = true, readingPageCount = 3)
            library.setPosition(flow.sha256, 0, 3, reopened = true, readingPageCount = 2)
            library.setPosition(fixed.sha256, 0, reopened = true)
            check(folios.edit().putString(text.sha256, "8,3,8").putString(flow.sha256, "0,3,1,4")
                .putString(fixed.sha256, "0,0,1,9").commit())
            send(mapOf(text to 37.5, flow to 25.0, fixed to 50.0))
            // Layout alone must not create a new cloud revision for an unchanged anchor.
            check(folios.edit().putString(text.sha256, "8,4,9").commit())
            send(emptyMap())
            library.setPosition(text.sha256, 0, 12)
            library.setPosition(flow.sha256, 1, 3)
            library.setPosition(fixed.sha256, 1)
            send(mapOf(text to null, flow to null, fixed to 100.0))
            library.setPosition(text.sha256, 0, 17)
            library.setPosition(flow.sha256, 1, 7)
            check(folios.edit().putString(text.sha256, "17,broken,2,8").putString(flow.sha256, "1,7,5,4").commit())
            send(mapOf(text to null, flow to null))
            library.setPosition(text.sha256, 0, 18)
            check(folios.edit().remove(text.sha256).commit())
            send(mapOf(text to null))
            send(emptyMap())
        }
        return "PASS: Android synced verified screen and fixed page percentages without stale layout counts"
    } finally {
        context.deleteSharedPreferences(name)
        scratch.deleteDatabase(name)
        directory.deleteRecursively()
    }
}

internal fun verifyCloudProgressLocations(context: Context, pdfBytes: ByteArray,
    inspect: (Context, Library, CloudApiClient, List<CloudReviewExample>) -> Unit): String {
    val name = "cloud-review-anchors-${UUID.randomUUID()}"
    val directory = File(context.cacheDir, name).apply { check(mkdir()) }
    val scratch = object : ContextWrapper(context) {
        override fun getNoBackupFilesDir(): File = directory
        override fun getCacheDir(): File = directory
    }
    val expires = System.currentTimeMillis() + 300_000
    val session = CloudSession(CloudIdentity("review", "phone", "a@example.test", null), "a".repeat(64), expires)
    val peer = CloudSession(CloudIdentity("peer", "tablet", "b@example.test", null), "b".repeat(64), expires)
    val server = SwitchServer(session, peer)
    val cloud = server.accountA
    val store = CloudSessionStore(scratch)
    val title = "The harbor keeper and the long journey across the northern archipelago · 海港日誌 · 항구 일지"
    val ebook = cloudEpub(fixed = false, beforeMarker = "A long chapter of the harbor ledger. ".repeat(70))
    val text = SwitchBook("Ledger", "Waiting for the tide.\n".repeat(100))
    val missing = SwitchBook("Lost", "Missing copy of the ledger.\n".repeat(100))
    val pdf = SwitchBook("Charts", pdfBytes, "pdf")
    try {
        store.save(session)
        Library(scratch, name, File(directory, "books")).use { library ->
            val api = CloudApiClient(server::connect)
            val sync = CloudLibrarySync(scratch, library, api)
            fun add(source: SwitchBook): Book {
                cloud.seed(source, title = title)
                return library.importBook("${source.title}.${source.format}", source.bytes.inputStream())
            }
            val epub = add(ebook)
            val chapterOffset = NativeDocument.open(library.file(epub), epub).use { doc ->
                check(doc is Epub)
                val first = checkNotNull(doc.pageAtChapterStart(1))
                val block = (first until doc.pageCount).single { doc.text(it).contains("Harbor marker") }
                check(block > first)
                val local = doc.text(block).indexOf("Harbor marker") + 3
                library.setPosition(epub.id, block, local, reopened = true)
                (first until block).sumOf { doc.text(it).length } + local
            }
            val txt = add(text)
            val textOffset = NativeDocument.open(library.file(txt), txt).use { checkNotNull(it.sourceOffset(1)) }
            library.setPosition(txt.id, 1, reopened = true)
            val lost = add(missing)
            library.setPosition(lost.id, 1, reopened = true)
            library.setPosition(add(pdf).id, 1, reopened = true)
            check(sync.synchronize(session).sent == 4)
            val examples = mutableListOf<CloudReviewExample>()
            fun conflict(source: SwitchBook, label: String, local: CloudReadingAnchor?,
                         current: CloudReadingAnchor, candidate: CloudReadingAnchor) {
                cloud.peerProgress(source, current)
                cloud.addCandidate(source, source.title, candidate)
                examples.add(CloudReviewExample(label, local, current, candidate))
            }
            fun offset(n: Int) = CloudReadingAnchor.Txt(n, "utf-8")
            conflict(text, "TXT · $title · ${text.sha256.take(8)}", offset(textOffset), offset(7), offset(11))
            conflict(missing, "TXT · $title · ${missing.sha256.take(8)}", null, offset(7), offset(11))
            conflict(pdf, "PDF · $title", CloudReadingAnchor.Pdf(2), CloudReadingAnchor.Pdf(1), CloudReadingAnchor.Pdf(2))
            conflict(ebook, "EPUB · $title", CloudReadingAnchor.Chapter(1, chapterOffset, null),
                CloudReadingAnchor.Chapter(0, 3, null), CloudReadingAnchor.Chapter(0, 5, null))
            val saved = sync.synchronize(session).conflicts
            check(saved.size == examples.size && library.file(lost).delete())
            check(sync.savedReviews(session).positions == saved)
            val before = cloud.writes.size
            inspect(scratch, library, api, examples)
            val choice = cloud.writes.drop(before).single()
            check(choice.getString("type") == "progress.resolve" && choice.getString("id") == ebook.id)
            check(library.books().single { it.id == epub.id }.let { it.page == 0 && it.sourceOffset == 5 })
            check(sync.savedReviews(session).positions == saved.filterNot { it.bookId == ebook.id })
            return "PASS: Android conflict locations EPUB chapter 2 offset $chapterOffset → chapter 1 offset 5, " +
                "TXT block 1 offset $textOffset, same-title missing copy, PDF page 2 (EPUB SHA-256 ${ebook.sha256})"
        }
    } finally {
        store.clear(session)
        scratch.deleteDatabase(name)
        directory.deleteRecursively()
    }
}

private fun verifyFixedEpubCloudAnchors(context: Context): String {
    val name = "cloud-fixed-epub-${UUID.randomUUID()}"
    val directory = File(context.cacheDir, name).apply { check(mkdir()) }
    val scratch = object : ContextWrapper(context) {
        override fun getNoBackupFilesDir(): File = directory
        override fun getCacheDir(): File = directory
    }
    val original = cloudEpub(fixed = true)
    val expires = System.currentTimeMillis() + 120_000
    val session = CloudSession(CloudIdentity("fixed-account", "fixed-device", "fixed@example.test", null),
        "a".repeat(64), expires)
    val other = CloudSession(CloudIdentity("other-account", "other-device", "other@example.test", null),
        "b".repeat(64), expires)
    val server = SwitchServer(session, other)
    val cloud = server.accountA
    cloud.seed(original)
    val firstSheet = CloudReadingAnchor.Chapter(0, 0, null)
    val secondSheet = CloudReadingAnchor.Chapter(1, 0, null)
    val files = File(directory, "books")
    val viewport = FixedReaderViewport(1.75f, mapOf(1 to PointF(.3f, .7f)), .375f)
    try {
        Library(scratch, name, files).use { library ->
            val book = library.importBook("${original.title}.epub", original.bytes.inputStream())
            check(book.id == original.sha256)
            val fragmentOffset = NativeDocument.open(library.file(book), book).use { document ->
                check(document is Epub && document.fixedSheets.size == 2)
                check(document.chapterAtPage(1) == null && document.pageAtChapterStart(1) == null)
                val destination = document.printedPages.single()
                check(destination.page == 1 && destination.label == "27")
                checkNotNull(destination.targetOffset).also { check(it > 0) }
            }
            library.setPosition(book.id, 1, fragmentOffset, reopened = true)
            library.saveReaderViewport(book.id, ReaderOrigin(1, fragmentOffset, fixedViewport = viewport))
            check(library.toggleBookmark(book.id, 1, fragmentOffset, 0))
            library.saveMark(book.id, 0, "Private fixed-page note", 4, bookmarked = false)
            val opened = library.books().single()
            val sync = CloudLibrarySync(scratch, library, CloudApiClient(server::connect))
            val outbound = sync.synchronize(session)
            check(outbound.sent == 2 && outbound.received == 0 && outbound.unavailable == 0) {
                "Fixed EPUB did not upload its physical page and bookmark: $outbound"
            }
            check(cloud.writes.map { it.getString("type") }.toSet() == setOf("progress.set", "bookmark.upsert"))
            for (operation in cloud.writes) {
                val value = operation.getJSONObject("value")
                val anchor = value.getJSONObject("anchor")
                check(value.getString("bookId") == original.id && anchor.length() == 3 &&
                    anchor.getString("type") == "epub" && anchor.getInt("chapter") == 1 && anchor.getInt("offset") == 0)
            }
            check(cloud.writes.single { it.getString("type") == "bookmark.upsert" }.getString("id") ==
                secondSheet.bookmarkId(original.id))
            NativeDocument.open(library.file(book), book).use { document ->
                val legacy = CloudReadingAnchor.parse(JSONObject("""{"type":"epub","chapter":1,"offset":0}"""))
                check(legacy?.resolve(document) == PageMark(1, ""))
                check(CloudReadingAnchor.Chapter(2, 0, null).resolve(document) == null)
                check(CloudReadingAnchor.Chapter(1, 1, null).resolve(document) == null)
                check(CloudReadingAnchor.Chapter(1, 0, "Landmark").resolve(document) == null)
            }

            cloud.peerProgress(original, secondSheet)
            val same = sync.synchronize(session)
            check(same.sent == 0 && same.received == 0 && same.unavailable == 0) { same }
            check(library.books().single() == opened)
            check(library.publicationViewport(book.id, 1, fragmentOffset) == viewport)
            check(library.marks(book.id).single(PageMark::bookmarked).sourceOffset == fragmentOffset)

            cloud.peerProgress(original, firstSheet)
            cloud.peerBookmark(original, firstSheet, "Peer fixed-page bookmark · 舊書籤")
            val different = sync.synchronize(session)
            check(different.sent == 0 && different.received == 2 && different.unavailable == 0) { different }
            check(library.publicationViewport(book.id, 1, fragmentOffset) == null)
            check(library.marks(book.id).single { it.page == 1 }.sourceOffset == fragmentOffset)
        }
        Library(scratch, name, files).use { library ->
            val reopened = library.books().single()
            val owner = sha256OfCloudString(session.identity.accountId)
            check(reopened.page == 0 && reopened.sourceOffset == null && reopened.cloudProgressOwner == owner)
            check(library.publicationViewport(reopened.id, 0, null) == null)
            val marks = library.marks(reopened.id)
            check(marks.single { !it.bookmarked }.let { it.sourceOffset == 4 && it.note == "Private fixed-page note" })
            check(marks.single { it.page == 0 && it.bookmarked }.let {
                it.sourceOffset == null && it.cloudBookmarkOwner == owner && it.bookmarkLabel == "Peer fixed-page bookmark · 舊書籤"
            })
            check(marks.single { it.page == 1 }.let { it.bookmarked && it.cloudBookmarkOwner == null })
        }
        val reflow = File(directory, "reflow.epub").apply { writeBytes(cloudEpub(fixed = false).bytes) }
        NativeDocument.open(reflow).use { document ->
            check(document is Epub && document.fixedSheets.isEmpty())
            val page = checkNotNull(document.pageAtChapterStart(1))
            val offset = document.text(page).indexOf("Harbor marker")
            check(offset > 0)
            val anchor = CloudReadingAnchor.from(document, page, offset) as? CloudReadingAnchor.Chapter
            check(anchor?.chapter == 1 && anchor.offset == offset && anchor.resolve(document) == PageMark(page, "", offset))
        }
        return "PASS: Android fixed EPUB physical page and bookmark upload, same-sheet offset/viewport retention, " +
            "peer sheet change, cold SQLite reload, and reflow anchor round trip (EPUB SHA-256 ${original.sha256})"
    } finally {
        scratch.deleteDatabase(name)
        directory.deleteRecursively()
    }
}

private fun cloudEpub(fixed: Boolean, beforeMarker: String = ""): SwitchBook {
    val title = if (fixed) "Cloud physical-sheet QA" else "Cloud reflow QA"
    val layout = if (fixed) "<meta property=\"rendition:layout\">pre-paginated</meta>" else ""
    val bytes = ByteArrayOutputStream()
    ZipOutputStream(bytes).use { zip ->
        fun add(path: String, content: String) {
            val data = content.toByteArray(Charsets.UTF_8)
            zip.putNextEntry(ZipEntry(path).apply {
                time = 1_767_225_600_000L
                if (path == "mimetype") {
                    method = ZipEntry.STORED
                    size = data.size.toLong()
                    crc = CRC32().apply { update(data) }.value
                }
            })
            zip.write(data)
            zip.closeEntry()
        }
        add("mimetype", "application/epub+zip")
        add("META-INF/container.xml", """
            <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
              <rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles>
            </container>
        """.trimIndent())
        add("book.opf", """
            <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id"
              prefix="rendition: http://www.idpf.org/vocab/rendition/#">
              <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
                <dc:identifier id="id">urn:seareader:qa:fixed-epub-sync</dc:identifier>
                <dc:title>$title</dc:title><dc:language>en</dc:language>
                <meta property="dcterms:modified">2026-12-12T00:00:00Z</meta>
                $layout
              </metadata>
              <manifest>
                <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
                <item id="one" href="first.xhtml" media-type="application/xhtml+xml"/>
                <item id="two" href="second.xhtml" media-type="application/xhtml+xml"/>
              </manifest>
              <spine><itemref idref="one"/><itemref idref="two"/></spine>
            </package>
        """.trimIndent())
        add("nav.xhtml", """
            <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
              <head><title>Navigation</title></head><body>
                <nav epub:type="toc"><ol><li><a href="first.xhtml">Start</a></li></ol></nav>
                <nav epub:type="page-list"><ol><li><a href="second.xhtml#entry">27</a></li></ol></nav>
              </body>
            </html>
        """.trimIndent())
        fun sheet(body: String) = """
            <html xmlns="http://www.w3.org/1999/xhtml"><head><title>Physical sheet</title>
              <meta name="viewport" content="width=800,height=1000"/></head><body>$body</body></html>
        """.trimIndent()
        add("first.xhtml", sheet("<p>First physical sheet</p><a href=\"second.xhtml#entry\">Next landmark</a>"))
        add("second.xhtml", sheet("<p>${beforeMarker}Before the saved landmark</p><p id=\"entry\">Harbor marker</p>"))
    }
    return SwitchBook(title, bytes.toByteArray(), "epub")
}

internal fun verifyCloudBookmarkConflicts(
    context: Context,
    exercisePanel: (Context, Library, CloudApiClient, Int, String) -> Unit,
): String {
    val name = "cloud-bookmarks-${UUID.randomUUID()}"
    val directory = File(context.cacheDir, name).apply { check(mkdir()) }
    val scratch = object : ContextWrapper(context) {
        override fun getNoBackupFilesDir(): File = directory
        override fun getCacheDir(): File = directory
    }
    val book = SwitchBook("Cloud bookmark conflict QA · The harbor keeper and the long journey across the northern archipelago",
        "Real source text 漢字 日本語 العربية. ".repeat(40))
    val restored = SwitchBook("Restored bookmark conflict QA", "After the book is restored, review the local bookmark. ".repeat(30))
    val expires = System.currentTimeMillis() + 1_200_000
    val first = CloudSession(CloudIdentity("bookmark-account-a", "bookmark-device-a", "marks-a@example.test", null),
        "a".repeat(64), expires)
    val second = CloudSession(CloudIdentity("bookmark-account-b", "bookmark-device-b", "marks-b@example.test", null),
        "b".repeat(64), expires)
    val owner = sha256OfCloudString(first.identity.accountId)
    val server = SwitchServer(first, second)
    val cloud = server.accountA
    val api = CloudApiClient(server::connect)
    val store = CloudSessionStore(scratch)
    try {
        cloud.seed(book, bookmarks = listOf(7, 17, 27, 37, 47, 57, 67, 77))
        cloud.seed(restored)
        server.accountB.seed(book, bookmarks = listOf(27), labels = mapOf(27 to "Private B label"))
        store.save(first)
        Library(scratch, name, File(directory, "books")).use { library ->
            val original = library.importBook("${book.title}.txt", book.bytes.inputStream())
            check(original.id == book.sha256)
            val restoredSource = library.importBook("${restored.title}.txt", restored.bytes.inputStream())
            library.saveMark(original.id, 0, "Independent note at 17", 17, bookmarked = false)
            library.saveMark(original.id, 0, "Independent note at 37", 37, slot = 1, bookmarked = false)
            var sync = CloudLibrarySync(scratch, library, api)
            fun mark(offset: Int) = library.marks(original.id).firstOrNull { it.sourceOffset == offset }
            fun rename(offset: Int, label: String) {
                check(library.renameBookmark(original.id, checkNotNull(mark(offset)), label))
            }
            fun remove(offset: Int) = library.removeBookmark(original.id, checkNotNull(mark(offset)))
            fun review(offset: Int): CloudBookmarkReview {
                val id = CloudReadingAnchor.Txt(offset, "utf-8").bookmarkId(book.id)
                return sync.synchronize(first).bookmarkReviews.single { it.id == id }
            }
            fun select(review: CloudBookmarkReview, cloud: Boolean) =
                sync.synchronize(first, bookmark = CloudBookmarkResolution(review, cloud))
            fun clean(result: CloudSyncResult) = check(result.bookmarkReviews.isEmpty() && !result.bookmarkReviewChanged) { result }

            clean(sync.synchronize(first))
            check(library.marks(original.id).count(PageMark::bookmarked) == 8)

            remove(7)
            cloud.renameBookmark(book, 7, "First remote version")
            val oldRemote = review(7)
            check(oldRemote.local == null && oldRemote.cloud?.label == "First remote version")
            cloud.renameBookmark(book, 7, "Native cloud version")
            val sentBefore = cloud.writes.size
            val staleRemote = select(oldRemote, true)
            check(staleRemote.bookmarkReviewChanged && staleRemote.bookmarkReviews.single().cloud?.label == "Native cloud version")
            check(mark(7) == null && cloud.writes.size == sentBefore)
            // The page can be closed and re-opened without forgetting a conflict.
            sync = CloudLibrarySync(scratch, library, api)
            check(sync.savedReviews(first).bookmarks.single().cloud?.label == "Native cloud version")
            exercisePanel(scratch, library, api, R.string.cloud_bookmark_keep_cloud, "Native cloud version")
            check(mark(7)?.let { it.bookmarkLabel == "Native cloud version" && it.cloudBookmarkOwner == owner } == true)
            check(sync.savedReviews(first).bookmarks.isEmpty())

            // A local note deletion and a remote label change are independent edits.
            val combined = checkNotNull(mark(17))
            val writesBeforeNote = cloud.writes.size
            check(library.savePageNote(original.id, combined, creating = false, note = ""))
            val cleared = combined.copy(note = "")
            check(mark(17) == cleared)
            cloud.renameBookmark(book, 17, "Renamed while offline")
            clean(sync.synchronize(first))
            val renamed = cleared.copy(bookmarkLabel = "Renamed while offline")
            check(mark(17) == renamed)
            check(!library.removeBookmark(original.id, cleared))
            check(library.savePageNote(original.id, renamed, creating = false, note = combined.note))
            clean(sync.synchronize(first))
            check(mark(17) == renamed.copy(note = combined.note))
            check(cloud.writes.size == writesBeforeNote && cloud.bookmarkLabel(book, 17) == renamed.bookmarkLabel)

            for (name in listOf("海港 · 항구 · المرفأ", "")) {
                rename(17, name)
                clean(sync.synchronize(first))
                check(cloud.bookmarkLabel(book, 17) == name)
                check(mark(17) == combined.copy(bookmarkLabel = name))
            }

            remove(17)
            cloud.renameBookmark(book, 17, "Cloud version to remove")
            val removal = review(17)
            check(removal.local == null && removal.canKeepLocal)
            exercisePanel(scratch, library, api, R.string.cloud_bookmark_delete_remote, "Cloud version to remove")
            check(cloud.bookmarkLabel(book, 17) == null && mark(17)?.let {
                !it.bookmarked && it.note == "Independent note at 17"
            } == true)

            rename(27, "First local label")
            cloud.renameBookmark(book, 27, "First remote label")
            val oldLocal = review(27)
            check(oldLocal.local?.bookmarkLabel == "First local label" && oldLocal.cloud?.label == "First remote label")
            rename(27, "Changed local label")
            val staleLocal = select(oldLocal, false)
            check(staleLocal.bookmarkReviewChanged && staleLocal.bookmarkReviews.single().local?.bookmarkLabel == "Changed local label")
            check(cloud.bookmarkLabel(book, 27) == "First remote label")

            check(store.clear(first))
            store.save(second)
            val foreignReview = staleLocal.bookmarkReviews.single()
            val other = sync.synchronize(second, bookmark = CloudBookmarkResolution(foreignReview, false))
            check(other.bookmarkReviewChanged && other.bookmarkReviews.isEmpty() && sync.savedReviews(second).bookmarks.isEmpty())
            check(server.accountB.requestCount == 0 && server.accountB.writes.isEmpty() &&
                server.accountB.bookmarkLabel(book, 27) == "Private B label")
            check(mark(27)?.bookmarkLabel == "Changed local label")
            check(store.clear(second))
            store.save(first)
            clean(select(foreignReview, false))
            check(cloud.bookmarkLabel(book, 27) == "Changed local label")

            rename(37, "Kept local during confirmed removal")
            cloud.deleteBookmark(book, 37)
            val tombstone = review(37)
            check(tombstone.cloudWasDeleted && tombstone.canKeepCloud && !tombstone.canKeepLocal)
            check(mark(37)?.bookmarked == true)
            clean(select(tombstone, true))
            check(mark(37)?.let { !it.bookmarked && it.note == "Independent note at 37" } == true)

            rename(47, "Upload only on request")
            cloud.omitBookmarkFromSnapshot(book, 47)
            val absent = review(47)
            check(absent.cloud == null && !absent.cloudWasDeleted && !absent.canKeepCloud && absent.canKeepLocal)
            check(mark(47)?.bookmarkLabel == "Upload only on request")
            clean(select(absent, false))
            check(cloud.bookmarkLabel(book, 47) == "Upload only on request")
            check(cloud.writes.last().getLong("baseRev") == 0L)

            // Ledger files from before label observations must still apply label backfills.
            val path = File(directory, "cloud-sync-$owner.json")
            val legacy = JSONObject(path.readText())
            legacy.getJSONObject("local").getJSONObject(book.id).remove("markLabels")
            path.writeText(legacy.toString())
            cloud.renameBookmark(book, 57, "Label from remote and old ledger")
            val legacyPush = cloud.writes.size
            clean(sync.synchronize(first))
            check(cloud.writes.size == legacyPush && mark(57)?.bookmarkLabel == "Label from remote and old ledger")

            remove(67)
            cloud.retryBookmarks = true
            check(sync.synchronize(first).pending == 1)
            val queued = JSONObject(path.readText())
            val pending = queued.getJSONArray("pending").getJSONObject(0)
            check(pending.getString("type") == "bookmark.delete")
            queued.remove("bookmarkChoices")
            queued.remove("bookmarkReviews")
            queued.remove("bookmarkTombstones")
            path.writeText(queued.toString())
            cloud.renameBookmark(book, 67, "Remote edit while delete was queued")
            cloud.retryBookmarks = false
            sync = CloudLibrarySync(scratch, library, api)
            val replayed = review(67)
            check(cloud.writes.last().toString() == pending.toString())
            check(replayed.local == null && replayed.cloud?.label == "Remote edit while delete was queued")
            clean(select(replayed, true))
            check(mark(67)?.bookmarkLabel == "Remote edit while delete was queued")

            // A snapshot misses the delete event. The explicit write receipt still records the tombstone.
            rename(77, "Local label before unseen deletion")
            cloud.deleteBookmark(book, 77)
            cloud.restartPullAtSnapshot()
            val deletedByReceipt = review(77)
            check(deletedByReceipt.cloudWasDeleted && !deletedByReceipt.canKeepLocal)
            check(mark(77)?.bookmarkLabel == "Local label before unseen deletion")
            clean(select(deletedByReceipt, true))
            check(mark(77) == null)

            check(library.addCloudBookmark(restoredSource.id,
                PageMark(0, "", 69, bookmarkLabel = "Local while the book was restored"), 0, owner) != null)
            cloud.retryBookmarks = true
            check(sync.synchronize(first).pending == 1)
            val outdated = JSONObject(path.readText()).getJSONArray("pending").getJSONObject(0)
            check(!outdated.has("restoredAtRev"))
            cloud.restoreBook(restored, 3)
            cloud.retryBookmarks = false
            sync = CloudLibrarySync(scratch, library, api)
            val replaced = sync.synchronize(first).bookmarkReviews.single()
            check(cloud.writes.last().toString() == outdated.toString())
            check(replaced.bookId == restored.id && replaced.restoredAt == 3L && replaced.cloud == null &&
                !replaced.cloudWasDeleted && replaced.canKeepLocal)
            check(replaced.local?.bookmarkLabel == "Local while the book was restored")
            check(cloud.bookmarkLabel(restored, 69) == null)
            clean(select(replaced, false))
            check(cloud.writes.last().getLong("restoredAtRev") == 3L)
            check(cloud.bookmarkLabel(restored, 69) == "Local while the book was restored")
        }
        return "PASS: Android bookmark review UI, local/cloud choices, confirmed deletion, missing snapshot, stale choices, old outbox, restored book and isolation"
    } finally {
        store.clear(first)
        scratch.deleteDatabase(name)
        directory.deleteRecursively()
    }
}

private class SwitchBook(val title: String, val bytes: ByteArray, val format: String) {
    constructor(title: String, text: String) : this(title, text.toByteArray(Charsets.UTF_8), "txt")

    val sha256 = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
    val id = "$format:$sha256"
    val cloudOriginal = CloudOriginal(id, title, true)
}

private class SwitchServer(a: CloudSession, b: CloudSession) {
    val accountA = Account(a)
    val accountB = Account(b)

    fun connect(url: URL): HttpsURLConnection = object : HttpsURLConnection(url) {
        private val headers = mutableMapOf<String, String>()
        private val sent = ByteArrayOutputStream()
        private val reply by lazy {
            val account = listOf(accountA, accountB).single {
                headers["Cookie"] == "__Host-seareader=${it.session.token}" &&
                    headers["X-SeaReader-Device"] == it.session.identity.deviceId
            }
            check(requestMethod == "GET" || headers["Origin"] == SEA_READER_CLOUD_ORIGIN)
            account.respond(url, requestMethod, sent.toByteArray())
        }

        override fun setRequestProperty(key: String, value: String) { headers[key] = value }
        override fun getOutputStream() = sent
        override fun getResponseCode() = reply.status
        override fun getErrorStream() = if (reply.status >= 400) reply.bytes.inputStream() else null
        override fun getInputStream() = reply.bytes.inputStream()
        override fun getContentType() = if (reply.hash == null) "application/json" else "application/octet-stream"
        override fun getContentLengthLong() = reply.bytes.size.toLong()
        override fun getHeaderField(name: String) = reply.hash.takeIf { name == "X-Content-SHA256" }
        override fun connect() = Unit
        override fun disconnect() = Unit
        override fun usingProxy() = false
        override fun getCipherSuite() = "test"
        override fun getLocalCertificates(): Array<Certificate>? = null
        override fun getServerCertificates(): Array<Certificate>? = null
    }

    class Account(val session: CloudSession) {
        private val books = mutableMapOf<String, JSONObject>()
        private val positions = mutableMapOf<String, JSONObject>()
        private val candidates = mutableMapOf<String, JSONObject>()
        private val marks = mutableMapOf<String, JSONObject>()
        private val removedMarks = mutableMapOf<String, Long>()
        private val receipts = mutableMapOf<String, JSONObject>()
        private val history = mutableListOf<JSONObject>()
        private val originals = mutableMapOf<String, ByteArray>()
        private val changes = mutableListOf<JSONObject>()
        val originalRequests = mutableListOf<Pair<String, String>>()
        val uploadFailures = ArrayDeque<String>()
        val writes = mutableListOf<JSONObject>()
        var requestCount = 0
            private set
        var retryBookmarks = false
        var historyEnabled = false
        var peerArchivesNextConflict = false
        var competingChoice: String? = null
        var beforeResolution: (() -> Unit)? = null
        var afterResolution: ((JSONObject) -> Unit)? = null
        private var resetPull = false

        fun seed(book: SwitchBook, original: Boolean = false, progress: Int? = null, bookmarks: List<Int> = emptyList(),
                 labels: Map<Int, String> = emptyMap(), title: String = book.title, author: String = "", lastReadingAt: Long? = null) {
            books[book.id] = JSONObject().put("id", book.id).put("format", book.format).put("sha256", book.sha256)
                .put("title", title).put("author", author).put("hasOriginal", original).put("rev", 1)
            if (original) originals[book.id] = book.bytes
            if (progress != null) positions[book.id] = position(book.id, book.id, progress).apply {
                if (lastReadingAt != null) put("lastReadingAt", lastReadingAt)
            }
            for (offset in bookmarks) {
                val id = CloudReadingAnchor.Txt(offset, "utf-8").bookmarkId(book.id)
                marks[id] = position(id, book.id, offset).put("label", labels[offset].orEmpty())
            }
        }

        fun addCandidate(book: SwitchBook, id: String, offset: Int, percent: Double? = null) =
            addCandidate(book, id, CloudReadingAnchor.Txt(offset, "utf-8"), percent)

        fun seedHistory(book: SwitchBook, offset: Int) {
            val candidate = anchoredRow("prior-device", book.id, CloudReadingAnchor.Txt(offset, "utf-8"), 1)
                .put("deviceName", "Other phone")
            history.add(JSONObject().put("id", "fixture-history").put("kind", "progress")
                .put("accepted", JSONObject(positions.getValue(book.id).toString()))
                .put("candidates", JSONArray().put(candidate)).put("selectedCandidateId", JSONObject.NULL)
                .put("archivedAt", System.currentTimeMillis()))
        }

        fun addCandidate(book: SwitchBook, id: String, anchor: CloudReadingAnchor, percent: Double? = null) {
            val row = anchoredRow(id, book.id, anchor, 1).put("deviceName", "Other phone").put("percent", percent)
            candidates[id] = row
            changes.add(JSONObject().put("kind", "conflict").put("id", id).put("entity", row))
        }

        fun peerProgress(book: SwitchBook, anchor: CloudReadingAnchor, percent: Double? = null) {
            val entity = anchoredRow(book.id, book.id, anchor, (positions[book.id]?.getLong("rev") ?: 0) + 1)
            if (percent != null) entity.put("percent", percent)
            positions[book.id] = entity
            changes.add(JSONObject().put("kind", "progress").put("id", book.id).put("entity", entity))
        }

        fun peerBookmark(book: SwitchBook, anchor: CloudReadingAnchor, label: String, id: String = anchor.bookmarkId(book.id)) {
            val entity = anchoredRow(id, book.id, anchor, (marks[id]?.getLong("rev") ?: 0) + 1).put("label", label)
            marks[id] = entity
            changes.add(JSONObject().put("kind", "bookmark").put("id", id).put("entity", entity))
        }

        fun renameBookmark(book: SwitchBook, offset: Int, label: String) {
            val id = CloudReadingAnchor.Txt(offset, "utf-8").bookmarkId(book.id)
            val current = marks.getValue(id)
            val entity = position(id, book.id, offset).put("label", label).put("rev", current.getLong("rev") + 1)
            marks[id] = entity
            changes.add(JSONObject().put("kind", "bookmark").put("id", id).put("entity", entity))
        }

        fun bookmarkIDs(): Set<String> = marks.keys.toSet()

        fun deleteBookmark(book: SwitchBook, offset: Int) =
            deleteBookmarkById(CloudReadingAnchor.Txt(offset, "utf-8").bookmarkId(book.id))

        fun deleteBookmarkById(id: String) {
            removedMarks[id] = checkNotNull(marks.remove(id)).getLong("rev") + 1
            changes.add(JSONObject().put("kind", "bookmark").put("id", id).put("entity", JSONObject.NULL))
        }

        fun omitBookmarkFromSnapshot(book: SwitchBook, offset: Int) {
            val id = CloudReadingAnchor.Txt(offset, "utf-8").bookmarkId(book.id)
            check(marks.remove(id) != null)
            restartPullAtSnapshot()
        }

        fun restartPullAtSnapshot() { resetPull = true }

        fun restoreBook(book: SwitchBook, restoredAt: Long) {
            val info = JSONObject(books.getValue(book.id).toString()).put("rev", restoredAt).put("restoredAtRev", restoredAt)
            books[book.id] = info
            marks.values.removeAll { it.getString("bookId") == book.id }
            changes.add(JSONObject().put("kind", "book").put("id", book.id).put("entity", JSONObject.NULL))
            changes.add(JSONObject().put("kind", "book").put("id", book.id).put("entity", info))
        }

        fun bookmarkLabel(book: SwitchBook, offset: Int): String? =
            marks[CloudReadingAnchor.Txt(offset, "utf-8").bookmarkId(book.id)]?.getString("label")

        fun respond(url: URL, method: String, sent: ByteArray): SwitchReply {
            requestCount++
            val route = url.path.removePrefix("/api/v1/")
            return when (route) {
                "sync/conflict-history" -> {
                    if (!historyEnabled) return reply(JSONObject().put("error", "not_found")).copy(status = 404)
                    val query = Uri.parse(url.toString())
                    val bookId = query.getQueryParameter("bookId")
                    val cursor = query.getQueryParameter("after").orEmpty()
                    val rows = history.filter { it.getJSONObject("accepted").getString("bookId") == bookId && it.getString("id") > cursor }
                        .sortedBy { it.getString("id") }
                    reply(JSONObject().put("entries", JSONArray(rows)).put("cursor", rows.lastOrNull()?.getString("id") ?: cursor).put("hasMore", false))
                }
                "sync/snapshot" -> reply(JSONObject().put("books", JSONArray(books.values))
                    .put("progress", JSONArray(positions.values)).put("bookmarks", JSONArray(marks.values))
                    .put("conflicts", JSONArray(candidates.values)).put("cursor", changes.size))
                "sync/pull" -> {
                    val cursor = url.query.substringAfter('=').toInt()
                    if (resetPull) {
                        resetPull = false
                        reply(JSONObject().put("changes", JSONArray()).put("cursor", cursor).put("hasMore", true))
                    } else reply(JSONObject().put("changes", JSONArray(changes.drop(cursor)))
                        .put("cursor", changes.size).put("hasMore", false))
                }
                "sync/push" -> push(JSONObject(sent.toString(Charsets.UTF_8)).getJSONArray("operations"))
                else -> {
                    val base = if (method == "DELETE") route.substringBefore("/revisions/") else route
                    check(base.startsWith("books/") && base.endsWith("/original"))
                    val id = Uri.decode(base.removePrefix("books/").removeSuffix("/original"))
                    originalRequests.add(method to id)
                    val book = books.getValue(id)
                    if (method == "GET") SwitchReply(originals.getValue(id), book.getString("sha256"))
                    else if (method == "DELETE") {
                        val revision = book.getLong("rev")
                        check(route == "$base/revisions/$revision" && originals.remove(id) != null)
                        reply(JSONObject().put("book", book.put("bookId", id).put("hasOriginal", false).put("rev", revision + 1)))
                    } else {
                        check(method == "PUT")
                        check(sha256OfCloudString(sent.toString(Charsets.UTF_8)) == book.getString("sha256"))
                        uploadFailures.removeFirstOrNull()?.let { code ->
                            check(!book.getBoolean("hasOriginal") && id !in originals)
                            return reply(JSONObject().put("error", code)).copy(status = 409)
                        }
                        originals[id] = sent
                        reply(JSONObject().put("book", book.put("hasOriginal", true).put("rev", book.getLong("rev") + 1)))
                    }
                }
            }
        }

        private fun push(operations: JSONArray): SwitchReply {
            val results = JSONArray()
            for (index in 0 until operations.length()) {
                val operation = operations.getJSONObject(index)
                writes.add(operation)
                val id = operation.getString("id")
                val opId = operation.getString("opId")
                val type = operation.getString("type")
                val previousReceipt = receipts[opId]
                if (previousReceipt != null) {
                    results.put(previousReceipt)
                    continue
                }
                val result = JSONObject().put("opId", opId)
                if (type == "progress.resolve" || type == "progress.archive") {
                    beforeResolution?.invoke()
                    beforeResolution = null
                    val current = positions.getValue(id)
                    val value = operation.getJSONObject("value")
                    val rows = candidates.values.filter { it.getString("bookId") == id }
                    check(operation.getLong("baseRev") == current.getLong("rev"))
                    val peer = competingChoice
                    if (peer != null) {
                        competingChoice = null
                        check(rows.size == value.getInt("candidateCount") && peer != value.getString("candidateId"))
                    } else if (rows.size != value.getInt("candidateCount")) {
                        result.put("status", "conflict").put("code", "candidates_changed")
                            .put("rev", current.getLong("rev")).put("entity", current)
                        receipts[opId] = result
                        results.put(result)
                        continue
                    }
                    val selected = when {
                        peer != null -> rows.single { it.getString("id") == peer }
                        value.isNull("candidateId") -> current
                        else -> candidates.getValue(value.getString("candidateId"))
                    }
                    val rev = current.getLong("rev") + 1
                    val archivedByPeer = peerArchivesNextConflict && type == "progress.archive"
                    peerArchivesNextConflict = false
                    if (historyEnabled) history.add(JSONObject().put("id", if (archivedByPeer) UUID.randomUUID().toString() else opId).put("kind", "progress")
                        .put("accepted", JSONObject(current.toString())).put("candidates", JSONArray(rows))
                        .put("selectedCandidateId", value.opt("candidateId")).put("archivedAt", System.currentTimeMillis()))
                    val updated = JSONObject(current.toString()).put("anchor", selected.getJSONObject("anchor"))
                        .put("percent", selected.opt("percent")).put("rev", rev)
                    positions[id] = updated
                    changes.add(JSONObject().put("kind", "progress").put("id", id).put("entity", updated))
                    for (row in rows) {
                        val key = row.getString("id")
                        candidates.remove(key)
                        changes.add(JSONObject().put("kind", "conflict").put("id", key).put("entity", JSONObject.NULL))
                    }
                    if (peer != null || archivedByPeer) result.put("status", "conflict").put("code", "stale_revision")
                    else result.put("status", "applied")
                    result.put("rev", rev).put("entity", updated)
                    receipts[opId] = result
                    afterResolution?.invoke(updated)
                    results.put(result)
                    continue
                }
                if (type.startsWith("bookmark.")) {
                    val current = marks[id]
                    val tombstone = removedMarks[id]
                    val rev = current?.getLong("rev") ?: tombstone ?: 0
                    val delete = type == "bookmark.delete"
                    val bookId = operation.optJSONObject("value")?.getString("bookId") ?: current?.getString("bookId")
                    val book = bookId?.let(books::get)
                    val replacement = book?.takeIf { it.has("restoredAtRev") }?.getLong("restoredAtRev")
                    val expectedReplacement = operation.takeIf { it.has("restoredAtRev") }?.getLong("restoredAtRev")
                    val failure = when {
                        retryBookmarks -> "rejected" to "retry_later"
                        replacement != expectedReplacement -> "rejected" to "book_replaced"
                        tombstone != null -> (if (delete) "unchanged" else "rejected") to "record_deleted"
                        current == null && delete -> "unchanged" to null
                        operation.getLong("baseRev") != rev -> "conflict" to "stale_revision"
                        else -> null
                    }
                    if (failure != null) {
                        result.put("status", failure.first).put("code", failure.second).put("rev", rev)
                            .put("entity", current ?: JSONObject.NULL)
                        if (!retryBookmarks) receipts[opId] = result
                        results.put(result)
                        continue
                    }
                    if (delete) {
                        marks.remove(id)
                        removedMarks[id] = rev + 1
                        changes.add(JSONObject().put("kind", "bookmark").put("id", id).put("entity", JSONObject.NULL))
                        result.put("status", "applied").put("rev", rev + 1).put("entity", JSONObject.NULL)
                        receipts[opId] = result
                        results.put(result)
                        continue
                    }
                }
                val rows = when (type) {
                    "book.upsert" -> books
                    "progress.set" -> positions
                    "bookmark.upsert" -> marks
                    else -> error("Unexpected synthetic operation $type")
                }
                val rev = (rows[id]?.getLong("rev") ?: 0) + 1
                val entity = JSONObject(operation.getJSONObject("value").toString()).put("id", id).put("rev", rev)
                rows[id] = entity
                changes.add(JSONObject().put("kind", type.substringBefore('.')).put("id", id).put("entity", entity))
                result.put("status", "applied").put("rev", rev).put("entity", entity)
                receipts[opId] = result
                results.put(result)
            }
            return reply(JSONObject().put("results", results))
        }

        private fun position(id: String, bookId: String, offset: Int) =
            anchoredRow(id, bookId, CloudReadingAnchor.Txt(offset, "utf-8"), 1)

        private fun anchoredRow(id: String, bookId: String, anchor: CloudReadingAnchor, rev: Long) =
            JSONObject().put("id", id).put("bookId", bookId).put("anchor", anchor.json()).put("rev", rev)

        private fun reply(value: JSONObject) = SwitchReply(value.toString().toByteArray(Charsets.UTF_8))
    }
}

private data class SwitchReply(val bytes: ByteArray, val hash: String? = null, val status: Int = 200)
