package com.matthewdailytools.seareader

import android.content.Context
import android.util.AtomicFile
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileNotFoundException
import java.io.InterruptedIOException
import java.util.UUID

internal data class CloudOriginal(val id: String, val title: String, val original: Boolean)

internal data class CloudLocalOriginals(val available: Set<String>, val foreign: Set<String>)

internal data class CloudProgressConflict(val bookId: String, val title: String, val device: String,
                                          val current: CloudReadingAnchor, val candidate: CloudReadingAnchor,
                                          val candidateId: String, val revision: Long, val restoredAt: Long?)

internal data class CloudSyncResult(
    val sent: Int, val received: Int, val pending: Int, val rejected: Int, val unavailable: Int,
    val conflicts: List<CloudProgressConflict>, val originals: List<CloudOriginal>,
)

internal class CloudLibrarySync(context: Context, private val library: Library, private val api: CloudApiClient) {
    private val records = context.noBackupFilesDir
    private val cache = context.cacheDir

    fun synchronize(session: CloudSession, resolution: CloudProgressConflict? = null, useCandidate: Boolean = false): CloudSyncResult =
        synchronized(syncLock) {
            val account = session.accountKey
            val path = AtomicFile(File(records, "cloud-sync-$account.json"))
            val journal = load(path)
            var remote = refresh(session, journal.remote)
            var sent = 0
            var rejected = 0
            if (journal.pending.isNotEmpty()) {
                val drained = drain(path, journal, session)
                sent += drained.first
                rejected += drained.second
                remote = refresh(session, remote)
                if (journal.pending.isNotEmpty()) return@synchronized remote.result(sent, 0, journal.pending.size, rejected, 0)
            }
            val before = readLocal(account)
            val localChanges = localOperations(before.books, journal, remote)
            val operations = if (resolution == null) localChanges else {
                val selected = resolution.candidateId.takeIf { useCandidate }
                localChanges.filterNot { it.optString("type") == "progress.set" && it.optString("id") == resolution.bookId } +
                    operation("progress.resolve", resolution.bookId, resolution.revision,
                        JSONObject().put("candidateId", selected ?: JSONObject.NULL), resolution.restoredAt)
            }
            if (operations.isNotEmpty()) {
                journal.pending.addAll(operations)
                save(path, journal)
                val drained = drain(path, journal, session)
                sent += drained.first
                rejected += drained.second
                remote = refresh(session, remote)
                if (journal.pending.isNotEmpty()) return@synchronized remote.result(sent, 0, journal.pending.size, rejected, before.unavailable)
            }

            val sentPositions = operations.filter { it.optString("type") == "progress.set" }.map { it.getString("id") }.toSet()
            val applied = applyRemote(remote, journal.remote, before.books, sentPositions, account)
            val next = before.books.mapValues { (_, local) ->
                if (local.readable) local.baseline() else journal.local[local.id] ?: local.baseline()
            }
            journal.local = next
            journal.remote = remote
            save(path, journal)
            remote.result(sent, applied.first, 0, rejected, before.unavailable + applied.second)
        }

    fun upload(session: CloudSession, id: String) = synchronized(syncLock) {
        val book = library.books().firstOrNull { it.cloudId == id && it.originalAvailableTo(session.accountKey) }
            ?: throw CloudApiFailure("book_missing")
        api.uploadOriginal(session, id, library.file(book))
    }

    fun download(session: CloudSession, original: CloudOriginal): Book = synchronized(syncLock) {
        val account = session.accountKey
        if (library.books().any { it.cloudId == original.id && !it.originalAvailableTo(account) }) {
            throw CloudApiFailure("book_missing")
        }
        val stage = File.createTempFile("cloud-original-", ".partial", cache)
        try {
            api.downloadOriginal(session, original.id, stage)
            val format = original.id.substringBefore(':')
            NativeDocument.open(stage, initialTextPages = 1).use {
                if (!it.format.equals(format, ignoreCase = true)) throw CloudApiFailure("original_integrity")
            }
            val book = stage.inputStream().use { library.importCloudBook("${original.title}.$format", it, account) }
            if (book.cloudId != original.id) throw CloudApiFailure("original_integrity")
            book
        } finally {
            AtomicFile(stage).delete()
        }
    }

    fun localOriginals(session: CloudSession): CloudLocalOriginals {
        val account = session.accountKey
        val available = mutableSetOf<String>()
        val foreign = mutableSetOf<String>()
        for (book in library.books()) {
            val id = book.cloudId ?: continue
            if (!book.originalAvailableTo(account)) foreign.add(id)
            else if (library.file(book).isFile) available.add(id)
        }
        return CloudLocalOriginals(available, foreign)
    }

    private fun readLocal(account: String): LocalReading {
        var unavailable = 0
        val books = linkedMapOf<String, Local>()
        for (book in library.books()) {
            checkInterrupted()
            val id = book.cloudId ?: continue
            if (!book.originalAvailableTo(account)) continue
            val marks = library.marks(book.id).filter { it.bookmarked && it.bookmarkAvailableTo(account) }
            val readProgress = book.opened > 0 && book.progressAvailableTo(account)
            val local = Local(id, book)
            books[id] = local
            if (!readProgress && marks.isEmpty()) continue
            try {
                NativeDocument.open(library.file(book), book).use { document ->
                    if (readProgress) {
                        local.position = CloudReadingAnchor.from(document, book.page, book.sourceOffset)
                        if (local.position == null) unavailable++
                    }
                    for (mark in marks) {
                        val anchor = CloudReadingAnchor.from(document, mark.page, mark.sourceOffset)
                        if (anchor == null) {
                            local.bookmarksComplete = false
                            unavailable++
                        } else local.marks[anchor.bookmarkId(id)] = Mark(anchor, mark)
                    }
                }
            } catch (_: InterruptedIOException) {
                throw InterruptedIOException()
            } catch (_: Exception) {
                local.readable = false
                unavailable++
            }
        }
        return LocalReading(books, unavailable)
    }

    private fun localOperations(local: Map<String, Local>, journal: Journal, remote: Remote): List<JSONObject> {
        val operations = mutableListOf<JSONObject>()
        val remoteBookmarks = remote.bookmarks.values.groupBy { it.getString("bookId") }
        val conflicts = remote.conflicts.values.groupBy { it.getString("bookId") }
        for ((id, item) in local) {
            checkInterrupted()
            val prior = journal.local[id]
            val cloudBook = remote.books[id]
            if (cloudBook == null && prior != null) continue
            val value = item.metadata()
            if (cloudBook == null || prior != null && item.metadataChanged(prior, cloudBook)) {
                operations.add(operation("book.upsert", id, cloudBook?.cloudLong("rev") ?: 0, value))
            }
            if (!item.readable) continue
            val restoredAt = cloudBook?.restoration()
            val oldRemote = journal.remote?.books?.get(id)
            if (prior != null && restoredAt != oldRemote?.restoration() && cloudBook != null) continue
            val row = remote.progress[id]
            val anchor = item.position
            if (anchor != null && !samePosition(anchor, row?.anchor()) && !samePosition(anchor, prior?.anchor("position")) &&
                conflicts[id].orEmpty().none { samePosition(anchor, it.anchor()) }) {
                val baseline = journal.remote?.progress?.get(id)?.cloudLong("rev") ?: 0
                operations.add(operation("progress.set", id, baseline,
                    JSONObject().put("bookId", id).put("anchor", anchor.json()), restoredAt))
            }
            val serverMarks = remoteBookmarks[id].orEmpty()
            val priorMarks = prior?.optJSONObject("marks") ?: JSONObject()
            for ((bookmarkId, mark) in item.marks) {
                if (priorMarks.has(bookmarkId) || serverMarks.any { samePosition(mark.anchor, it.anchor()) }) continue
                operations.add(operation("bookmark.upsert", bookmarkId, 0,
                    JSONObject().put("bookId", id).put("anchor", mark.anchor.json())
                        .put("label", mark.position.bookmarkLabel), restoredAt))
            }
            if (!item.bookmarksComplete) continue
            for (removed in priorMarks.keys().asSequence().filter { it !in item.marks }) {
                val position = priorMarks.anchor(removed) ?: continue
                val server = serverMarks.firstOrNull { samePosition(position, it.anchor()) } ?: continue
                val existing = server.getString("id")
                val baseline = journal.remote?.bookmarks?.get(existing) ?: continue
                operations.add(operation("bookmark.delete", existing, baseline.cloudLong("rev"), restoredAt = restoredAt))
            }
        }
        return operations
    }

    private fun applyRemote(remote: Remote, previous: Remote?, local: Map<String, Local>,
                            localProgressTouched: Set<String>, account: String): Pair<Int, Int> {
        var received = 0
        var unavailable = 0
        val bookmarks = remote.bookmarks.values.groupBy { it.getString("bookId") }
        val missingMarks = previous?.bookmarks?.filterKeys { it !in remote.bookmarks }?.values.orEmpty()
            .groupBy { it.getString("bookId") }
        val conflictBooks = remote.conflicts.values.mapTo(mutableSetOf()) { it.getString("bookId") }
        for ((id, item) in local) {
            checkInterrupted()
            val cloud = remote.books[id] ?: continue
            if (!item.readable) continue
            val progress = remote.progress[id]?.anchor()?.takeIf {
                id !in localProgressTouched && id !in conflictBooks && !samePosition(item.position, it)
                    && item.book.progressAvailableTo(account)
                    && (item.book.opened <= 0 || item.position != null)
            }
            val incoming = bookmarks[id].orEmpty().mapNotNull { row ->
                row.anchor()?.let { IncomingMark(it, (row.opt("label") as? String).orEmpty()) }
            }
            for (entry in item.marks.entries) {
                val mark = entry.value
                if (mark.position.cloudBookmarkOwner != account) continue
                val label = incoming.firstOrNull { samePosition(mark.anchor, it.anchor) }?.label ?: continue
                if (label == mark.position.bookmarkLabel) continue
                val updated = library.updateCloudBookmarkLabel(item.book.id, mark.position, label, account) ?: continue
                entry.setValue(mark.copy(position = updated))
                received++
            }
            val add = incoming.filter { candidate ->
                item.marks.values.none { samePosition(it.anchor, candidate.anchor) }
            }
            val remove = if (cloud.restoration() != previous?.books?.get(id)?.restoration()) emptyList() else {
                val removed = missingMarks[id].orEmpty().mapNotNull { it.anchor() }
                item.marks.entries.filter { (_, mark) ->
                    removed.any { samePosition(mark.anchor, it) } &&
                        incoming.none { samePosition(mark.anchor, it.anchor) }
                }
            }
            if (progress == null && add.isEmpty() && remove.isEmpty()) continue
            val document = try {
                NativeDocument.open(library.file(item.book), item.book)
            } catch (_: Exception) {
                unavailable += add.size + if (progress != null) 1 else 0
                continue
            }
            document.use {
                if (progress != null) {
                    val position = progress.resolve(document)
                    if (position == null) unavailable++
                    else if (library.applyCloudPosition(item.book, position, account)) {
                        item.position = CloudReadingAnchor.from(document, position.page, position.sourceOffset) ?: progress
                        received++
                    }
                }
                for ((anchor, label) in add) {
                    val position = anchor.resolve(document)
                    if (position == null) {
                        unavailable++
                        continue
                    }
                    val pageStart = if (document is Epub) 0 else document.sourceOffset(position.page)
                    val stored = library.addCloudBookmark(item.book.id, position.copy(bookmarkLabel = label), pageStart, account) ?: continue
                    val actual = CloudReadingAnchor.from(document, position.page, position.sourceOffset) ?: anchor
                    item.marks[actual.bookmarkId(id)] = Mark(actual, stored)
                    received++
                }
                for ((bookmarkId, mark) in remove) {
                    if (library.removeCloudBookmark(item.book.id, mark.position, account)) {
                        item.marks.remove(bookmarkId)
                        received++
                    }
                }
            }
        }
        return received to unavailable
    }

    private fun refresh(session: CloudSession, current: Remote?): Remote {
        if (current == null) return Remote.from(api.snapshot(session))
        val updated = current.copyForPull()
        repeat(1000) {
            checkInterrupted()
            val page = api.pull(session, updated.cursor)
            val cursor = page.cloudLong("cursor")
            val more = page.opt("hasMore") as? Boolean ?: throw CloudApiFailure("invalid_response")
            if (cursor < updated.cursor || more && cursor == updated.cursor) return Remote.from(api.snapshot(session))
            for (change in page.rows("changes")) {
                val id = change.getString("id")
                val kind = change.getString("kind")
                val group = updated.group(kind)
                if (change.isNull("entity")) {
                    group.remove(id)
                    if (kind == "book") {
                        updated.progress.remove(id)
                        updated.bookmarks.values.removeAll { it.optString("bookId") == id }
                        updated.conflicts.values.removeAll { it.optString("bookId") == id }
                    }
                } else {
                    val row = change.getJSONObject("entity")
                    if (row.getString("id") != id) throw CloudApiFailure("invalid_response")
                    group[id] = row
                }
            }
            updated.cursor = cursor
            if (!more) return updated
        }
        return Remote.from(api.snapshot(session))
    }

    private fun drain(path: AtomicFile, journal: Journal, session: CloudSession): Pair<Int, Int> {
        var accepted = 0
        var rejected = 0
        while (journal.pending.isNotEmpty()) {
            checkInterrupted()
            val batch = journal.pending.take(20)
            val results = api.push(session, JSONArray(batch)).objects().associateBy { it.getString("opId") }
            val done = mutableSetOf<String>()
            for (operation in batch) {
                val id = operation.getString("opId")
                val row = results[id] ?: continue
                if (row.optString("code") == "retry_later") continue
                when (row.optString("status")) {
                    "applied", "unchanged" -> accepted++
                    "rejected" -> rejected++
                    "conflict" -> if (row.optString("code") != "progress_conflict") rejected++
                    else -> continue
                }
                done.add(id)
            }
            if (done.isEmpty()) break
            journal.pending.removeAll { it.getString("opId") in done }
            save(path, journal)
            if (done.size != batch.size) break
        }
        return accepted to rejected
    }

    private fun load(path: AtomicFile): Journal {
        val value = try {
            path.openRead().bufferedReader(Charsets.UTF_8).use { JSONObject(it.readText()) }
        } catch (_: FileNotFoundException) {
            return Journal()
        }
        val prior = value.getJSONObject("local")
        return Journal(prior.keys().asSequence().associateWith(prior::getJSONObject),
            value.optJSONObject("remote")?.let(Remote::from), value.rows("pending").toMutableList())
    }

    private fun save(path: AtomicFile, journal: Journal) {
        val json = JSONObject().put("local", JSONObject(journal.local)).put("remote", journal.remote?.json())
            .put("pending", JSONArray(journal.pending)).toString()
        val output = path.startWrite()
        try {
            output.write(json.toByteArray(Charsets.UTF_8))
            path.finishWrite(output)
        } catch (failure: Exception) {
            path.failWrite(output)
            throw failure
        }
    }

    private fun operation(type: String, id: String, revision: Long, value: JSONObject? = null, restoredAt: Long? = null) =
        JSONObject().put("opId", UUID.randomUUID().toString()).put("type", type).put("id", id).put("baseRev", revision)
            .apply {
                if (value != null) put("value", value)
                if (restoredAt != null) put("restoredAtRev", restoredAt)
            }

    private data class Mark(val anchor: CloudReadingAnchor, val position: PageMark)
    private data class IncomingMark(val anchor: CloudReadingAnchor, val label: String)
    private data class LocalReading(val books: Map<String, Local>, val unavailable: Int)
    private class Local(val id: String, val book: Book) {
        var readable = true
        var bookmarksComplete = true
        var position: CloudReadingAnchor? = null
        val marks = linkedMapOf<String, Mark>()

        private val format = id.substringBefore(':')
        private val title = cloudTextLimit(book.title.trim()).ifEmpty { book.format }
        private val author = cloudTextLimit(book.author.trim())

        fun metadata() = JSONObject().put("format", format).put("sha256", book.id).put("title", title).put("author", author)

        fun metadataChanged(previous: JSONObject, remote: JSONObject): Boolean =
            (title != previous.optString("title") || author != previous.optString("author")) &&
                (title != remote.optString("title") || author != remote.optString("author"))

        fun baseline() = JSONObject().put("title", title).put("author", author).put("position", position?.json())
            .put("marks", JSONObject(marks.mapValues { it.value.anchor.json() }))
    }

    private data class Journal(var local: Map<String, JSONObject> = emptyMap(), var remote: Remote? = null,
                               val pending: MutableList<JSONObject> = mutableListOf())

    private data class Remote(
        val books: MutableMap<String, JSONObject>, val progress: MutableMap<String, JSONObject>,
        val bookmarks: MutableMap<String, JSONObject>, val conflicts: MutableMap<String, JSONObject>, var cursor: Long,
    ) {
        fun group(kind: String) = when (kind) {
            "book" -> books
            "progress" -> progress
            "bookmark" -> bookmarks
            "conflict" -> conflicts
            else -> throw CloudApiFailure("invalid_response")
        }

        fun copyForPull() = Remote(books.toMutableMap(), progress.toMutableMap(), bookmarks.toMutableMap(), conflicts.toMutableMap(), cursor)

        fun json() = JSONObject().put("books", JSONArray(books.values)).put("progress", JSONArray(progress.values))
            .put("bookmarks", JSONArray(bookmarks.values)).put("conflicts", JSONArray(conflicts.values)).put("cursor", cursor)

        fun result(sent: Int, received: Int, pending: Int, rejected: Int, unavailable: Int): CloudSyncResult {
            val candidates = conflicts.values.mapNotNull { conflict ->
                val bookId = conflict.getString("bookId")
                val book = books[bookId] ?: return@mapNotNull null
                val row = progress[bookId] ?: return@mapNotNull null
                CloudProgressConflict(bookId, book.getString("title"), conflict.optString("deviceName"),
                    row.anchor() ?: return@mapNotNull null, conflict.anchor() ?: return@mapNotNull null,
                    conflict.getString("id"), row.cloudLong("rev"), book.restoration())
            }
            return CloudSyncResult(sent, received, pending, rejected, unavailable, candidates,
                books.values.map { CloudOriginal(it.getString("id"), it.getString("title"), it.optBoolean("hasOriginal")) })
        }

        companion object {
            fun from(value: JSONObject) = Remote(value.index("books"), value.index("progress"), value.index("bookmarks"),
                value.index("conflicts"), value.cloudLong("cursor"))
        }
    }

    private companion object {
        val syncLock = Any()
    }
}

private val cloudHash = Regex("[a-f0-9]{64}")
private val formats = setOf("txt", "epub", "pdf")

private val CloudSession.accountKey: String get() = sha256OfCloudString(identity.accountId)

private val Book.cloudId: String? get() {
    val value = format.lowercase()
    return "${value}:$id".takeIf { value in formats && cloudHash.matches(id) }
}

private fun checkInterrupted() {
    if (Thread.currentThread().isInterrupted) throw InterruptedIOException()
}

private fun JSONObject.restoration() = if (isNull("restoredAtRev")) null else cloudLong("restoredAtRev")
private fun JSONObject.anchor(key: String = "anchor") = optJSONObject(key)?.let(CloudReadingAnchor::parse)
private fun JSONObject.rows(key: String) = getJSONArray(key).objects()
private fun JSONObject.index(key: String) = rows(key).associateBy { it.getString("id") }.toMutableMap()
private fun JSONArray.objects() = List(length(), ::getJSONObject)
private fun samePosition(first: CloudReadingAnchor?, second: CloudReadingAnchor?): Boolean {
    if (first == null || second == null) return first == second
    if (first is CloudReadingAnchor.Chapter && second is CloudReadingAnchor.Chapter) {
        if (first.chapter != second.chapter) return false
        if (first.context != null && first.context == second.context) return true
        // Windows v1 context can locate an interior position with an offset of zero.
        return first.offset == second.offset && (first.offset > 0 || first.context == null && second.context == null)
    }
    return first == second
}
