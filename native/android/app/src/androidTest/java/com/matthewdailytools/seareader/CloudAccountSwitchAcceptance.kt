package com.matthewdailytools.seareader

import android.content.Context
import android.content.ContextWrapper
import android.database.sqlite.SQLiteDatabase
import android.net.Uri
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.net.URL
import java.security.cert.Certificate
import java.util.UUID
import javax.net.ssl.HttpsURLConnection

internal fun verifyCloudAccountSwitch(context: Context, removeCloudColumns: (SQLiteDatabase) -> Unit): String {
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
    val expires = System.currentTimeMillis() + 120_000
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
        return "PASS: Android SQLite v30 migration, bookmark labels round trip, and A → B → A reading data isolation"
    } finally {
        scratch.deleteDatabase(name)
        directory.deleteRecursively()
    }
}

private class SwitchBook(val title: String, text: String) {
    val bytes = text.toByteArray(Charsets.UTF_8)
    val sha256 = sha256OfCloudString(text)
    val id = "txt:$sha256"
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
        override fun getResponseCode() = 200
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
        private val marks = mutableMapOf<String, JSONObject>()
        private val originals = mutableMapOf<String, ByteArray>()
        private val changes = mutableListOf<JSONObject>()
        val originalRequests = mutableListOf<Pair<String, String>>()
        val writes = mutableListOf<JSONObject>()

        fun seed(book: SwitchBook, original: Boolean = false, progress: Int? = null, bookmarks: List<Int> = emptyList(),
                 labels: Map<Int, String> = emptyMap()) {
            books[book.id] = JSONObject().put("id", book.id).put("format", "txt").put("sha256", book.sha256)
                .put("title", book.title).put("author", "").put("hasOriginal", original).put("rev", 1)
            if (original) originals[book.id] = book.bytes
            if (progress != null) positions[book.id] = position(book.id, book.id, progress)
            for (offset in bookmarks) {
                val id = CloudReadingAnchor.Txt(offset, "utf-8").bookmarkId(book.id)
                marks[id] = position(id, book.id, offset).put("label", labels[offset].orEmpty())
            }
        }

        fun renameBookmark(book: SwitchBook, offset: Int, label: String) {
            val id = CloudReadingAnchor.Txt(offset, "utf-8").bookmarkId(book.id)
            val current = marks.getValue(id)
            val entity = position(id, book.id, offset).put("label", label).put("rev", current.getLong("rev") + 1)
            marks[id] = entity
            changes.add(JSONObject().put("kind", "bookmark").put("id", id).put("entity", entity))
        }

        fun respond(url: URL, method: String, sent: ByteArray): SwitchReply {
            val route = url.path.removePrefix("/api/v1/")
            return when (route) {
                "sync/snapshot" -> reply(JSONObject().put("books", JSONArray(books.values))
                    .put("progress", JSONArray(positions.values)).put("bookmarks", JSONArray(marks.values))
                    .put("conflicts", JSONArray()).put("cursor", changes.size))
                "sync/pull" -> reply(JSONObject().put("changes", JSONArray(changes.drop(url.query.substringAfter('=').toInt())))
                    .put("cursor", changes.size).put("hasMore", false))
                "sync/push" -> push(JSONObject(sent.toString(Charsets.UTF_8)).getJSONArray("operations"))
                else -> {
                    check(route.startsWith("books/") && route.endsWith("/original"))
                    val id = Uri.decode(route.removePrefix("books/").removeSuffix("/original"))
                    originalRequests.add(method to id)
                    val book = books.getValue(id)
                    if (method == "GET") SwitchReply(originals.getValue(id), book.getString("sha256"))
                    else {
                        check(method == "PUT")
                        check(sha256OfCloudString(sent.toString(Charsets.UTF_8)) == book.getString("sha256"))
                        originals[id] = sent
                        reply(JSONObject().put("book", book.put("hasOriginal", true)))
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
                val type = operation.getString("type")
                val rows = when (type) {
                    "progress.set" -> positions
                    "bookmark.upsert" -> marks
                    else -> error("Unexpected synthetic operation $type")
                }
                val rev = (rows[id]?.getLong("rev") ?: 0) + 1
                val entity = operation.getJSONObject("value").put("id", id).put("rev", rev)
                rows[id] = entity
                changes.add(JSONObject().put("kind", type.substringBefore('.')).put("id", id).put("entity", entity))
                results.put(JSONObject().put("opId", operation.getString("opId")).put("status", "applied"))
            }
            return reply(JSONObject().put("results", results))
        }

        private fun position(id: String, bookId: String, offset: Int) = JSONObject().put("id", id)
            .put("bookId", bookId).put("anchor", CloudReadingAnchor.Txt(offset, "utf-8").json()).put("rev", 1)

        private fun reply(value: JSONObject) = SwitchReply(value.toString().toByteArray(Charsets.UTF_8))
    }
}

private data class SwitchReply(val bytes: ByteArray, val hash: String? = null)
