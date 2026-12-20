package com.matthewdailytools.seareader

import android.content.Context
import android.content.ContextWrapper
import android.content.res.AssetManager
import android.os.SystemClock
import org.json.JSONObject
import java.io.File
import java.net.URL
import java.security.KeyStore
import java.security.cert.CertificateFactory
import java.util.UUID
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.SSLContext
import javax.net.ssl.TrustManagerFactory

/** One temporary account and certificate, supplied only by verify_mobile_bookmark_relay.py. */
internal fun verifyBookmarkRelay(context: Context, assets: AssetManager, config: JSONObject): String {
    val cert = CertificateFactory.getInstance("X.509").generateCertificate(config.getString("certificate").byteInputStream())
    val store = KeyStore.getInstance(KeyStore.getDefaultType()).apply {
        load(null)
        setCertificateEntry("relay", cert)
    }
    val trust = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm()).apply { init(store) }
    val sockets = SSLContext.getInstance("TLS").apply { init(null, trust.trustManagers, null) }.socketFactory
    val port = config.getInt("port")
    val api = CloudApiClient(connect = { request ->
        check(request.path.startsWith("/api/v1/"))
        (URL("https", "127.0.0.1", port, request.file).openConnection() as HttpsURLConnection).apply {
            sslSocketFactory = sockets
            setRequestProperty("X-Relay-Client", "android")
        }
    })
    val session = CloudSession(CloudIdentity.from(config), config.getString("token"), System.currentTimeMillis() + 1_800_000)
    val references = config.getJSONObject("references")
    val devices = api.devices(session)
    check(devices.size == references.length())
    for (device in devices) {
        check(device.name == "Relay" && device.isCurrent == (device.id == config.getString("deviceId")))
        val number = sha256OfCloudString(device.id).take(12).uppercase().chunked(4).joinToString("-")
        check(number == references.getString(device.id))
    }
    val name = "bookmark-relay-" + UUID.randomUUID()
    val directory = File(context.cacheDir, name).apply { check(mkdir()) }
    val scratch = object : ContextWrapper(context) {
        override fun getNoBackupFilesDir(): File = directory
        override fun getCacheDir(): File = directory
    }
    val sessions = CloudSessionStore(scratch)
    val replacement = "e82ead7897545a5359ead92c6df1694e"
    fun awaitPeer(label: String?, id: String? = null) {
        val deadline = SystemClock.elapsedRealtime() + 420_000
        while (SystemClock.elapsedRealtime() < deadline) {
            val marks = api.snapshot(session).getJSONArray("bookmarks")
            if (label == null && marks.length() == 0) return
            if (marks.length() == 1 && marks.getJSONObject(0).getString("label") == label) {
                check(marks.getJSONObject(0).getString("id") == id)
                check(marks.getJSONObject(0).getJSONObject("anchor").getInt("offset") == 8)
                return
            }
            Thread.sleep(2000)
        }
        error("Timed out waiting for the iOS bookmark")
    }
    try {
        sessions.save(session)
        check(api.identity(session).deviceId == session.identity.deviceId)
        Library(scratch, name, File(directory, "books")).use { library ->
            val book = library.importBook("Harbor.txt", "T000000\nT000001\nT000002\nT000003\nT000004".byteInputStream())
            val sync = CloudLibrarySync(scratch, library, api)
            fun exchange(count: Int) {
                val result = sync.synchronize(session)
                check(result.sent == count && result.rejected == 0 && result.pending == 0 && result.bookmarkReviews.isEmpty())
            }
            fun mark() = library.marks(book.id).single().also {
                check(it.note == "Private Android note" && it.sourceOffset == 8 && it.slot == 0)
            }
            awaitPeer("出发", "77cfc0a386a2ef6f95c1f0d5a7a71335")
            library.saveMark(book.id, 0, "Private Android note", 8, slot = 0)
            exchange(0)
            check(mark().bookmarkLabel == "出发")
            check(library.removeBookmark(book.id, mark()))
            exchange(1)
            check(!mark().bookmarked)
            check(library.toggleBookmark(book.id, 0, 8, 0))
            check(library.renameBookmark(book.id, mark(), "항구"))
            exchange(1)
            awaitPeer("灯台", replacement)
            exchange(0)
            check(mark().bookmarkLabel == "灯台")
            check(library.renameBookmark(book.id, mark(), "الميناء"))
            exchange(1)
            awaitPeer(null)
            exchange(0)
            check(!mark().bookmarked && mark().bookmarkLabel.isEmpty())
            exchange(0)

            check(library.toggleBookmark(book.id, 0, 8, 0))
            check(library.renameBookmark(book.id, mark(), "第二轮"))
            exchange(1)
            check(library.renameBookmark(book.id, mark(), "离线编辑"))
            val fresh = "e0a8bfc39fbcbbfe2fbcd4b87ccd62aa"
            awaitPeer("重建", fresh)
            val conflict = sync.synchronize(session)
            check(conflict.sent == 0 && conflict.rejected == 0 && conflict.pending == 0)
            val review = conflict.bookmarkReviews.single()
            check(review.id == fresh && review.cloud?.label == "重建" && review.local == mark())
            check(mark().bookmarkLabel == "离线编辑" && review.canKeepCloud && review.canKeepLocal)
            check(api.snapshot(session).getJSONArray("bookmarks").getJSONObject(0).getString("label") == "重建")
            val resolved = sync.synchronize(session, bookmark = CloudBookmarkResolution(review, keepCloud = false))
            check(resolved.sent == 1 && resolved.rejected == 0 && resolved.bookmarkReviews.isEmpty())
            awaitPeer(null)
            exchange(0)
            check(!mark().bookmarked && mark().bookmarkLabel.isEmpty())
            exchange(0)
            exchangeBig5Original(library, sync, session)
            exchangeVerticalOriginal(assets, library, sync, session)
            exchangePDF(assets, library, sync, session, directory)
            if (config.has("desktopBook")) {
                val id = config.getString("desktopBook")
                val deadline = SystemClock.elapsedRealtime() + 120_000
                while (sync.shelf(session).single { it.book.id == id }.position != CloudReadingAnchor.Txt(65, "big5")) {
                    check(SystemClock.elapsedRealtime() < deadline) { "Missing iOS return from desktop" }
                    SystemClock.sleep(1000)
                }
                sync.exchange(session, 0)
                val local = sync.localShelfBook(session, id)
                check(local.sourceOffset == 65)
                library.setPosition(local.id, 0, 68, reopened = true)
                sync.exchange(session, 1)
                sync.exchange(session, 0)
                check(sync.localShelfBook(session, id).sourceOffset == 68)
                check(library.marks(local.id).single().let { it.sourceOffset == 72 && it.note == "Private Big5 note" })
            }
        }
        return "PASS: Android received the iOS Big5 progress resolution without replay\n" +
            "PASS: Android restored the damaged Big5 original before sending offline edits\n" +
            "PASS: Android read duplicate PDF labels and returned physical page one\n" +
            "PASS: Android sent the vertical EPUB and received the first of two near-identical passages\n" +
            "PASS: Android downloaded the Big5 original, sent progress and retained its local copy\n" +
            "PASS: Android received the iOS deletion and kept the independent note\n" +
            "PASS: Android reviewed its offline edit before updating the replacement iOS bookmark"
    } finally {
        sessions.clear(session)
        scratch.deleteDatabase(name)
        directory.deleteRecursively()
    }
}

private fun CloudLibrarySync.awaitOriginal(session: CloudSession, id: String, available: Boolean): CloudShelfBook {
    val deadline = SystemClock.elapsedRealtime() + 120_000
    while (SystemClock.elapsedRealtime() < deadline) {
        val row = shelf(session).singleOrNull { it.book.id == id }
        if (row != null && row.book.original == available) return row
        SystemClock.sleep(1000)
    }
    error("Timed out waiting for $id original availability=$available")
}

private fun CloudLibrarySync.exchange(session: CloudSession, expected: Int) {
    val report = synchronize(session)
    check(report.sent == expected && report.rejected == 0 && report.pending == 0 && report.unavailable == 0 &&
        report.conflicts.isEmpty() && report.bookmarkReviews.isEmpty()) { report }
}

private fun exchangeBig5Original(library: Library, sync: CloudLibrarySync, session: CloudSession) {
    val text = "臺灣舊書館，海港與燈塔。繁體中文閱讀記錄。".repeat(5)
    val bytes = text.toByteArray(charset("Big5"))
    val hash = java.security.MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
    val id = "txt:$hash"
    val published = sync.awaitOriginal(session, id, true)
    check(published.position == CloudReadingAnchor.Txt(6, "big5") && published.bookmarks.isEmpty()) { published }
    val downloaded = sync.download(session, published.book)
    check(downloaded.id == hash && library.file(downloaded).readBytes().contentEquals(bytes))
    NativeDocument.open(library.file(downloaded), downloaded).use { doc ->
        check(doc.text(0) == text)
        check(CloudReadingAnchor.from(doc, 0, 6) == published.position)
    }
    sync.exchange(session, 0)
    check(sync.localShelfBook(session, id).sourceOffset == 6)
    check(sync.localOriginals(session, setOf(id)).available == setOf(id))
    check(library.file(downloaded).readBytes().contentEquals(bytes))
    val label = "燈塔 · 항구 · الميناء"
    library.setPosition(hash, 0, 72, reopened = true)
    library.saveMark(hash, 0, "Private Big5 note", 72)
    check(library.renameBookmark(hash, library.marks(hash).single(), label))
    // A length check alone would accept this copy. Keep the source fixture intact.
    val localFile = library.file(downloaded)
    val damaged = bytes.copyOf().apply { this[lastIndex] = (last().toInt() xor 1).toByte() }
    localFile.writeBytes(damaged)
    val editedMarks = library.marks(hash)
    check(sync.localOriginals(session, setOf(id)).damaged == setOf(id))
    val blocked = sync.synchronize(session)
    check(blocked.unavailable > 0 && blocked.sent == 0 && blocked.rejected == 0) { blocked }
    check(localFile.readBytes().contentEquals(damaged))
    check(sync.shelf(session).single { it.book.id == id } == published)
    check(sync.transferOriginal(session, published.book) == 0)
    val repaired = sync.localShelfBook(session, id)
    check(repaired.sourceOffset == 72 && library.marks(hash) == editedMarks)
    check(library.books().count { it.id == hash } == 1 && localFile.readBytes().contentEquals(bytes))
    check(sync.shelf(session).single { it.book.id == id } == published)
    sync.exchange(session, 2)
    val removed = sync.awaitOriginal(session, id, false)
    check(removed.position == CloudReadingAnchor.Txt(72, "big5"))
    check(removed.bookmarks.single().let { it.anchor == removed.position && it.label == label })
    sync.exchange(session, 0)
    val local = sync.localShelfBook(session, id)
    check(local.sourceOffset == 72 && library.file(local).readBytes().contentEquals(bytes))
    check(library.marks(hash).single().let {
        it.bookmarked && it.sourceOffset == 72 && it.bookmarkLabel == label && it.note == "Private Big5 note"
    })

    // iOS still has the previous baseline. Wait for its explicit choice without consuming the delta.
    library.setPosition(hash, 0, 30, reopened = true)
    sync.exchange(session, 1)
    val deadline = SystemClock.elapsedRealtime() + 120_000
    while (sync.shelf(session).single { it.book.id == id }.position != CloudReadingAnchor.Txt(40, "big5")) {
        check(SystemClock.elapsedRealtime() < deadline) { "Missing iOS progress resolution" }
        SystemClock.sleep(1000)
    }
    check(sync.localShelfBook(session, id).sourceOffset == 30)
    sync.exchange(session, 0)
    check(sync.localShelfBook(session, id).sourceOffset == 40)
    check(library.marks(hash) == editedMarks)
    sync.exchange(session, 0)
    check(sync.localShelfBook(session, id).sourceOffset == 40)

}

private fun exchangeVerticalOriginal(assets: AssetManager, library: Library, sync: CloudLibrarySync, session: CloudSession) {
    val fixture = JSONObject(assets.open("cloud-vertical.json").bufferedReader().use { it.readText() })
    val id = fixture.getString("bookID")
    val second = fixture.getJSONObject("anchor").getString("context")
    check(second.length == 240 && second.endsWith("乙"))
    val quotes = listOf(second.dropLast(1) + "甲", second)
    val bytes = assets.open("cloud-vertical.epub").use { it.readBytes() }
    val book = library.importBook("cloud-vertical.epub", bytes.inputStream())
    check("epub:" + book.id == id)
    val points = NativeDocument.open(library.file(book), book).use { doc ->
        check(doc is Epub && doc.hasVerticalScreenText)
        quotes.map { quote ->
            val point = checkNotNull(CloudReadingAnchor.Chapter(0, 1, quote).resolve(doc))
            check(library.toggleBookmark(book.id, point.page, point.sourceOffset, 0))
            val mark = library.marks(book.id).single { it.page == point.page && it.sourceOffset == point.sourceOffset }
            check(library.renameBookmark(book.id, mark, "港・" + quote.last()))
            point
        }
    }
    check(points[0] != points[1])
    library.setPosition(book.id, points[1].page, points[1].sourceOffset, reopened = true)
    val sent = sync.synchronize(session)
    check(sent.sent == 4 && sent.pending == 0 && sent.rejected == 0 && sent.unavailable == 0) { sent }
    sync.upload(session, id)
    val deadline = SystemClock.elapsedRealtime() + 120_000
    while (true) {
        val row = sync.shelf(session).single { it.book.id == id }
        if (row.bookmarks.any { it.label == "帰港・甲" }) {
            check(row.bookmarks.map { it.label } == listOf("帰港・甲", "港・乙"))
            check(row.bookmarks.map { (it.anchor as CloudReadingAnchor.Chapter).context } == quotes)
            check((row.position as CloudReadingAnchor.Chapter).context == quotes.first())
            break
        }
        check(SystemClock.elapsedRealtime() < deadline) { "iOS did not return the first EPUB passage" }
        SystemClock.sleep(1000)
    }
    val received = sync.synchronize(session)
    check(received.sent == 0 && received.pending == 0 && received.rejected == 0 && received.unavailable == 0 &&
        received.conflicts.isEmpty() && received.bookmarkReviews.isEmpty()) { received }
    val changed = sync.localShelfBook(session, id)
    check(changed.page == points[0].page && changed.sourceOffset == points[0].sourceOffset)
    val marks = library.marks(book.id)
    check(marks.size == 2)
    points.forEachIndexed { index, point ->
        val mark = marks.single { it.page == point.page && it.sourceOffset == point.sourceOffset }
        check(mark.bookmarked && mark.bookmarkLabel == if (index == 0) "帰港・甲" else "港・乙")
    }
    sync.removeOriginal(session, sync.originals(session).single { it.id == id })
    check(!sync.originals(session).single { it.id == id }.original)
    check(library.file(changed).readBytes().contentEquals(bytes))
}

private fun exchangePDF(assets: AssetManager, library: Library, sync: CloudLibrarySync, session: CloudSession,
                        cache: File) {
    val bytes = assets.open("mobile-duplicate-page-labels.pdf").use { it.readBytes() }
    val hash = java.security.MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
    val id = "pdf:$hash"
    val published = sync.awaitOriginal(session, id, true)
    check(published.position == CloudReadingAnchor.Pdf(2) && published.percent == 100.0) { published }
    check(published.bookmarks.map { it.anchor } == listOf(CloudReadingAnchor.Pdf(1), CloudReadingAnchor.Pdf(2)))
    check(published.bookmarks.map { it.label } == listOf("図 1", "図 2"))
    val downloaded = sync.download(session, published.book)
    check(downloaded.id == hash && library.file(downloaded).readBytes().contentEquals(bytes))
    NativeDocument.open(library.file(downloaded), downloaded, outlineCache = cache).use { doc ->
        check(doc.pageCount == 2 && doc.pdfPageLabels == mapOf(0 to "1", 1 to "1")) { doc.pdfPageLabels }
    }
    sync.exchange(session, 0)
    val local = sync.localShelfBook(session, id)
    check(local.page == 1 && local.readingPageCount == 2)
    fun mark(page: Int) = library.marks(hash).single { it.page == page }.also {
        check(it.bookmarked && it.note.isEmpty())
    }
    check(library.renameBookmark(hash, mark(1), "항구 · الميناء"))
    sync.exchange(session, 1)
    val removed = sync.awaitOriginal(session, id, false)
    check(removed.bookmarks.map { it.label } == listOf("図 1", "항구 · الميناء"))
    check(library.file(local).readBytes().contentEquals(bytes))
    check(library.removeBookmark(hash, mark(0)))
    library.setPosition(hash, 0, reopened = true, readingPageCount = 2)
    sync.exchange(session, 2)
    sync.exchange(session, 0)
    val final = sync.shelf(session).single { it.book.id == id }
    check(final.position == CloudReadingAnchor.Pdf(1) && final.percent == 50.0) { final }
    check(final.bookmarks.single().anchor == CloudReadingAnchor.Pdf(2))
}
