package com.matthewdailytools.seareader

import android.content.Context
import android.content.ContextWrapper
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
internal fun verifyBookmarkRelay(context: Context, config: JSONObject): String {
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
        }
        return "PASS: Android received the iOS deletion and kept the independent note\n" +
            "PASS: Android reviewed its offline edit before updating the replacement iOS bookmark"
    } finally {
        sessions.clear(session)
        scratch.deleteDatabase(name)
        directory.deleteRecursively()
    }
}
