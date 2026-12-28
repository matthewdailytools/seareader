package com.matthewdailytools.seareader

import android.content.Context
import android.util.AtomicFile
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.io.InterruptedIOException
import java.util.UUID

internal data class CloudOriginal(val id: String, val title: String, val original: Boolean, val author: String? = null,
                                 val restoredAt: Long? = null, val revision: Long = 0)

internal data class CloudShelfBook(
    val book: CloudOriginal, val position: CloudReadingAnchor?, val percent: Double?,
    val bookmarks: List<CloudBookmarkVersion>,
    val lastReadingDevice: String? = null,
    val lastReadingAt: Long? = null,
    val hasConflict: Boolean = false,
)

internal data class CloudLocalOriginals(val available: Set<String>, val foreign: Set<String>,
                                       val damaged: Set<String>)

internal data class CloudLocalPosition(val page: Int, val offset: Int?, val encoding: String?)

internal data class CloudProgressConflict(val bookId: String, val title: String, val device: String,
                                          val current: CloudReadingAnchor, val candidate: CloudReadingAnchor,
                                          val candidateId: String, val revision: Long, val restoredAt: Long?,
                                          val candidateIds: Set<String>, val account: String, val local: CloudLocalPosition?,
                                          val currentPercent: Double?, val candidatePercent: Double?) {
    // Keep review context out of the wire payload. The outbox may be retried after the reader turns a page.
    fun choiceKey(operationId: String): String = sha256OfCloudString(
        JSONArray().put(operationId).put(account).put(bookId).put(title).put(revision).put(restoredAt)
            .put(JSONArray(candidateIds.sorted())).put(local?.page).put(local?.offset).put(local?.encoding).toString()
    )

    fun outcomeKey(operationId: String, useCandidate: Boolean) = progressOutcomeKey(operationId, account, bookId,
        revision + 1, restoredAt, if (useCandidate) candidate else current,
        if (useCandidate) candidatePercent else currentPercent, local)
}

private fun progressOutcomeKey(operationId: String, account: String, bookId: String, revision: Long, restoredAt: Long?,
                               anchor: CloudReadingAnchor, percent: Double?, local: CloudLocalPosition?) =
    sha256OfCloudString(JSONArray().put(operationId).put(account).put(bookId).put(revision).put(restoredAt)
        .put(anchor.json()).put(percent).put(local?.page).put(local?.offset).put(local?.encoding).toString())

internal data class CloudReviews(val positions: List<CloudProgressConflict> = emptyList(),
                                val bookmarks: List<CloudBookmarkReview> = emptyList())

internal data class CloudBookmarkVersion(val anchor: CloudReadingAnchor, val label: String, val revision: Long)

internal data class CloudBookmarkReview(
    val id: String, val bookId: String, val title: String, val local: PageMark?, val cloud: CloudBookmarkVersion?,
    val cloudWasDeleted: Boolean, internal val anchor: CloudReadingAnchor, internal val restoredAt: Long?,
    internal val encodingOverride: String?, internal val account: String,
) {
    val canKeepCloud get() = cloud != null || cloudWasDeleted
    val canKeepLocal get() = !cloudWasDeleted && (local != null || cloud != null)
}

internal data class CloudBookmarkResolution(val review: CloudBookmarkReview, val keepCloud: Boolean)

internal data class CloudHistoryRestore(val book: CloudOriginal, val anchor: CloudReadingAnchor,
                                        val percent: Double? = null, val bookmarkLabel: String? = null)

internal data class CloudSyncResult(
    val sent: Int, val received: Int, val pending: Int, val rejected: Int, val unavailable: Int,
    val conflicts: List<CloudProgressConflict>, val originals: List<CloudOriginal>,
    val bookmarkReviews: List<CloudBookmarkReview> = emptyList(), val bookmarkReviewChanged: Boolean = false,
    val progressReviewChanged: Boolean = false,
)

internal data class CloudSyncTask(
    val id: String, val bookId: String, val title: String, val category: Category, val action: Action,
    val details: List<String> = emptyList(), val status: Status = Status.QUEUED,
    val reason: String? = null, val bytes: Long? = null, val total: Long? = null,
    val archiveCandidateIDs: Set<String> = emptySet(),
) {
    enum class Category { CATALOG, ORIGINAL, POSITION, BOOKMARK }
    enum class Status { QUEUED, ACTIVE, DONE, BLOCKED, FAILED }
    enum class Action { ADD_BOOK, UPDATE_BOOK, UPLOAD, DOWNLOAD, MISSING, SET_POSITION, READ_POSITION,
        ADD_BOOKMARK, UPDATE_BOOKMARK, DELETE_BOOKMARK, READ_BOOKMARK, RESOLVE, ARCHIVE, ARCHIVED_POSITION }
}

internal class CloudSyncStorageFailure(cause: Exception) : IOException(cause)

internal class CloudLibrarySync(context: Context, private val library: Library, private val api: CloudApiClient) {
    private val resources = context.resources
    private val records = context.noBackupFilesDir
    private val cache = context.cacheDir
    private val sessionStore = CloudSessionStore(context)
    private val measuredFolios = context.getSharedPreferences("measured_folios", Context.MODE_PRIVATE)
    @Volatile var protectedReadingBookID: String? = null

    private val taskLock = Any()
    private var taskSession: String? = null
    private val tasks = linkedMapOf<String, CloudSyncTask>()
    @Volatile var tasksChanged: (() -> Unit)? = null

    fun tasks(session: CloudSession): List<CloudSyncTask> = synchronized(taskLock) {
        if (taskSession == sha256OfCloudString(session.token)) tasks.values.toList() else emptyList()
    }

    fun clearTasks() {
        synchronized(taskLock) { taskSession = null; tasks.clear() }
        tasksChanged?.invoke()
    }

    private fun beginTasks(session: CloudSession) {
        val digest = sha256OfCloudString(session.token)
        synchronized(taskLock) {
            if (taskSession != digest) { tasks.clear(); taskSession = digest }
        }
    }

    private fun putTask(session: CloudSession, task: CloudSyncTask) {
        synchronized(taskLock) {
            if (taskSession != sha256OfCloudString(session.token)) return
            tasks[task.id] = task
        }
        tasksChanged?.invoke()
    }

    private fun updateTask(session: CloudSession, id: String, state: CloudSyncTask.Status,
                           reason: String? = null, bytes: Long? = null, total: Long? = null) {
        synchronized(taskLock) {
            if (taskSession != sha256OfCloudString(session.token)) return
            val old = tasks[id] ?: return
            tasks[id] = old.copy(status = state, reason = reason, bytes = bytes ?: old.bytes, total = total ?: old.total)
        }
        tasksChanged?.invoke()
    }

    private fun location(anchor: CloudReadingAnchor?, percent: Double? = null): String {
        val value = when (anchor) {
            is CloudReadingAnchor.Txt -> resources.getString(R.string.cloud_queue_text_position, anchor.offset)
            is CloudReadingAnchor.Chapter -> resources.getString(R.string.cloud_queue_chapter_position, anchor.chapter + 1, anchor.offset)
            is CloudReadingAnchor.Pdf -> resources.getString(R.string.cloud_queue_page_position, anchor.page)
            null -> "—"
        }
        return if (percent == null) value else "$value · ${java.text.NumberFormat.getPercentInstance().format(percent / 100)}"
    }

    private fun operationTask(operation: JSONObject, remote: Remote): CloudSyncTask {
        val type = operation.getString("type")
        val id = operation.getString("id")
        val value = operation.optJSONObject("value")
        val bookID = if (type.startsWith("bookmark.")) value?.optString("bookId")?.takeIf(String::isNotBlank)
            ?: remote.bookmarks[id]?.optString("bookId") ?: id else id
        val book = remote.books[bookID]
        val title = library.books().firstOrNull { it.cloudId == bookID }?.title ?: book?.optString("title")
            ?: value?.optString("title") ?: bookID
        val category: CloudSyncTask.Category
        val action: CloudSyncTask.Action
        val details = mutableListOf<String>()
        when {
            type.startsWith("book.") -> {
                category = CloudSyncTask.Category.CATALOG
                action = if (book == null) CloudSyncTask.Action.ADD_BOOK else CloudSyncTask.Action.UPDATE_BOOK
                value?.optString("title")?.let { if (it != book?.optString("title")) details.add(resources.getString(R.string.cloud_queue_title_change, book?.optString("title") ?: "—", it)) }
                value?.optString("author")?.let { if (it != book?.optString("author").orEmpty()) details.add(resources.getString(R.string.cloud_queue_author_change, book?.optString("author") ?: "—", it)) }
            }
            type.startsWith("progress.") -> {
                category = CloudSyncTask.Category.POSITION
                val old = remote.progress[id]
                val resolution = type == "progress.resolve" || type == "progress.archive"
                action = when (type) {
                    "progress.archive" -> CloudSyncTask.Action.ARCHIVE
                    "progress.resolve" -> CloudSyncTask.Action.RESOLVE
                    else -> CloudSyncTask.Action.SET_POSITION
                }
                val candidate = value?.optString("candidateId")?.let(remote.conflicts::get)
                val next = if (resolution) candidate ?: old else value
                details.add(location(old?.anchor(), old?.percent()) + " → " + location(next?.anchor(), next?.percent()))
            }
            else -> {
                category = CloudSyncTask.Category.BOOKMARK
                val old = remote.bookmarks[id]
                action = when {
                    type == "bookmark.delete" -> CloudSyncTask.Action.DELETE_BOOKMARK
                    old == null -> CloudSyncTask.Action.ADD_BOOKMARK
                    else -> CloudSyncTask.Action.UPDATE_BOOKMARK
                }
                details.add(location(value?.anchor() ?: old?.anchor()))
                val label = value?.optString("label") ?: old?.optString("label")
                if (!label.isNullOrBlank()) details.add(label)
            }
        }
        val archivedCandidates = if (type == "progress.archive") remote.conflicts.values
            .filter { it.optString("bookId") == bookID }.mapTo(mutableSetOf()) { it.getString("id") } else emptySet()
        return CloudSyncTask(operation.getString("opId"), bookID, title, category, action, details,
            archiveCandidateIDs = archivedCandidates)
    }

    private fun recordPull(session: CloudSession, previous: Remote?, pulled: Remote, local: Map<String, Local>,
                           journal: Journal) {
        fun add(id: String, bookId: String, category: CloudSyncTask.Category, action: CloudSyncTask.Action,
                details: List<String>, blocked: String? = null) {
            val title = pulled.books[bookId]?.optString("title") ?: previous?.books?.get(bookId)?.optString("title") ?: bookId
            putTask(session, CloudSyncTask(id, bookId, title, category, action, details,
                if (blocked == null) CloudSyncTask.Status.DONE else CloudSyncTask.Status.BLOCKED, blocked))
        }
        val lacksOriginal = pulled.books.filterValues { !it.optBoolean("hasOriginal") }.keys
        val locallyAvailable = localOriginals(session, lacksOriginal).available
        synchronized(taskLock) { tasks.entries.removeAll { it.key.startsWith("missing:") && it.value.bookId !in lacksOriginal } }
        for ((id, row) in pulled.books) {
            val old = previous?.books?.get(id)
            val changes = mutableListOf<String>()
            if (old?.optString("title") != row.optString("title")) changes.add(resources.getString(R.string.cloud_queue_title_change, old?.optString("title") ?: "—", row.optString("title")))
            if (old?.optString("author").orEmpty() != row.optString("author")) changes.add(resources.getString(R.string.cloud_queue_author_change, old?.optString("author").orEmpty(), row.optString("author")))
            if (changes.isNotEmpty()) add("pull:book:$id:${row.cloudLong("rev")}", id, CloudSyncTask.Category.CATALOG,
                if (old == null) CloudSyncTask.Action.ADD_BOOK else CloudSyncTask.Action.UPDATE_BOOK, changes)
            if (id in lacksOriginal && id !in locallyAvailable) {
                add("missing:$id", id, CloudSyncTask.Category.ORIGINAL, CloudSyncTask.Action.MISSING, emptyList(), "missing_original")
            } else synchronized(taskLock) { tasks.remove("missing:$id") }
        }
        for ((id, row) in pulled.progress) {
            val old = previous?.progress?.get(id)
            val key = "pull:progress:$id:${row.cloudLong("rev")}"
            if (old?.anchor() == row.anchor() && old?.percent() == row.percent() &&
                tasks(session).none { it.id == key && it.status == CloudSyncTask.Status.BLOCKED }) continue
            val book = local[id]
            val blocked = when {
                id in journal.deferredProgressRevisions -> "reading_open"
                book != null && !book.readable -> "position_unavailable"
                pulled.conflicts.values.any { it.optString("bookId") == id } -> "progress_conflict"
                book != null && !samePosition(book.position, row.anchor()) -> "position_unavailable"
                else -> null
            }
            add(key, id, CloudSyncTask.Category.POSITION, if (book == null) CloudSyncTask.Action.READ_POSITION else CloudSyncTask.Action.SET_POSITION,
                listOf(location(old?.anchor(), old?.percent()) + " → " + location(row.anchor(), row.percent())), blocked)
        }
        for ((id, row) in pulled.bookmarks) {
            val old = previous?.bookmarks?.get(id)
            val taskID = "pull:bookmark:$id:${row.cloudLong("rev")}"
            if (old?.anchor() == row.anchor() && old?.optString("label") == row.optString("label") &&
                tasks(session).none { it.id == taskID && it.status == CloudSyncTask.Status.BLOCKED }) continue
            val bookId = row.getString("bookId")
            val book = local[bookId]
            val anchor = row.anchor()
            val mark = anchor?.let { book?.markAt(it) }
            add(taskID, bookId, CloudSyncTask.Category.BOOKMARK,
                if (bookId !in local) CloudSyncTask.Action.READ_BOOKMARK else if (old == null) CloudSyncTask.Action.ADD_BOOKMARK
                else CloudSyncTask.Action.UPDATE_BOOKMARK, listOf(location(row.anchor()), row.optString("label")).filter(String::isNotBlank),
                when {
                    id in journal.bookmarkReviews -> "bookmark_conflict"
                    book != null && (mark == null || mark.label != row.optString("label")) -> "position_unavailable"
                    else -> null
                })
        }
        for ((id, old) in previous?.bookmarks.orEmpty()) if (id !in pulled.bookmarks && id in journal.bookmarkTombstones) {
            add("pull:delete:$id:${old.cloudLong("rev")}", old.getString("bookId"), CloudSyncTask.Category.BOOKMARK,
                CloudSyncTask.Action.DELETE_BOOKMARK, listOf(location(old.anchor()), old.optString("label")).filter(String::isNotBlank),
                if (id in journal.bookmarkReviews) "bookmark_conflict" else null)
        }
    }

    fun synchronize(session: CloudSession, resolution: CloudProgressConflict? = null, useCandidate: Boolean = false,
                    bookmark: CloudBookmarkResolution? = null, history: CloudHistoryRestore? = null): CloudSyncResult =
        synchronized(syncLock) {
            beginTasks(session)
            val account = session.accountKey
            if (resolution != null && resolution.account != account) {
                return@synchronized CloudSyncResult(0, 0, 0, 0, 0, emptyList(), emptyList(), progressReviewChanged = true)
            }
            if (bookmark != null && bookmark.review.account != account) {
                return@synchronized CloudSyncResult(0, 0, 0, 0, 0, emptyList(), emptyList(), bookmarkReviewChanged = true)
            }
            val path = journalFile(account)
            val journal = load(path)
            val previous = journal.remote?.copyForPull()
            // Restore durable pending operations before the first network request, including when offline.
            val queuedRemote = previous ?: Remote(mutableMapOf(), mutableMapOf(), mutableMapOf(), mutableMapOf(), 0)
            val shown = tasks(session).mapTo(mutableSetOf()) { it.id }
            journal.pending.filter { it.getString("opId") !in shown }.forEach {
                putTask(session, operationTask(it, queuedRemote))
            }
            val knownDeletions = journal.bookmarkTombstones.keys.toSet()
            var remote = refresh(session, journal.remote, journal)
            val pulled = remote.copyForPull()
            var sent = 0
            var rejected = 0
            val rejectedArchives = mutableSetOf<String>()
            val changedPositions = mutableSetOf<String>()
            val repeatsChoice = resolution != null && journal.pending.any { operation ->
                operation.optString("type") == "progress.resolve" &&
                    resolution.choiceKey(operation.getString("opId")) == journal.progressChoiceKey &&
                    (operation.getJSONObject("value").opt("candidateId") as? String) == resolution.candidateId.takeIf { useCandidate }
            }
            fun drainPending() {
                val drained = drain(path, journal, session, remote)
                sent += drained.accepted
                rejected += drained.rejected
                rejectedArchives.addAll(drained.rejectedArchives)
                changedPositions.addAll(drained.changedPositions)
                remote = refresh(session, remote, journal)
            }
            if (journal.pending.isNotEmpty()) {
                drainPending()
                if (journal.pending.isNotEmpty()) {
                    val reviewedBooks = readLocal(account, journal, journal.reviewedBooks()).books
                    return@synchronized remote.result(account, sent, 0, journal.pending.size, rejected, 0,
                        bookmarkReviews(journal, remote, reviewedBooks, account), progressReviewChanged = changedPositions.isNotEmpty())
                }
            }
            if (resolution != null && (changedPositions.isNotEmpty() || !repeatsChoice && resolution !in remote.progressReviews(account))) {
                val reviewed = readLocal(account, journal, journal.reviewedBooks()).books
                return@synchronized remote.result(account, sent, 0, 0, rejected, 0,
                    bookmarkReviews(journal, remote, reviewed, account), progressReviewChanged = true)
            }
            val before = readLocal(account, journal)
            if (history != null) {
                requireTransferSession(session)
                val current = remote.books[history.book.id]
                if (current == null || current.restoration() != history.book.restoredAt) throw CloudApiFailure("history_changed", 409)
            }
            val chosenId = bookmark?.review?.id
            var reviewChanged = false
            var received = 0
            var choice: JSONObject? = null
            if (bookmark != null) {
                val displayed = bookmark.review
                val actual = bookmarkReviews(journal, remote, before.books, account).firstOrNull { it.id == chosenId }
                val item = before.books[displayed.bookId]
                if (displayed != actual || item == null || !currentBookmark(item, displayed, account) ||
                    if (bookmark.keepCloud) !displayed.canKeepCloud else !displayed.canKeepLocal) {
                    reviewChanged = true
                } else if (bookmark.keepCloud) {
                    if (acceptCloudBookmark(item, displayed, account)) {
                        journal.bookmarkReviews.remove(displayed.id)
                        if (displayed.local != null || displayed.cloud != null) received++
                    } else reviewChanged = true
                } else {
                    val local = item.markAt(displayed.anchor)
                    choice = if (local == null) operation("bookmark.delete", displayed.id, checkNotNull(displayed.cloud).revision,
                        restoredAt = displayed.restoredAt)
                    else bookmarkUpsert(displayed.id, displayed.bookId, local, displayed.cloud?.revision ?: 0, displayed.restoredAt)
                }
            }
            val operations = localOperations(before.books, journal, remote, chosenId, knownDeletions).toMutableList()
            if (history != null) {
                val id = history.book.id
                if (history.bookmarkLabel == null) {
                    operations.removeAll { it.optString("type") == "progress.set" && it.optString("id") == id }
                    operations.add(operation("progress.set", id, remote.progress[id]?.cloudLong("rev") ?: 0,
                        JSONObject().put("bookId", id).put("anchor", history.anchor.json()).apply {
                            history.percent?.let { put("percent", it) }
                        }, history.book.restoredAt))
                } else {
                    operations.add(operation("bookmark.upsert", UUID.randomUUID().toString(), 0,
                        JSONObject().put("bookId", id).put("anchor", history.anchor.json()).put("label", history.bookmarkLabel),
                        history.book.restoredAt))
                }
            }
            if (resolution != null && !repeatsChoice) {
                // A position saved since the review was opened must be synced before resolving this book.
                if (operations.any { it.optString("type") == "progress.set" && it.optString("id") == resolution.bookId }) {
                    return@synchronized remote.result(account, sent, received, 0, rejected, before.unavailable,
                        bookmarkReviews(journal, remote, before.books, account), progressReviewChanged = true)
                }
                val selected = resolution.candidateId.takeIf { useCandidate }
                val decision = operation("progress.resolve", resolution.bookId, resolution.revision,
                    JSONObject().put("candidateId", selected ?: JSONObject.NULL)
                        .put("candidateCount", resolution.candidateIds.size), resolution.restoredAt)
                val operationId = decision.getString("opId")
                journal.progressChoiceKey = resolution.choiceKey(operationId)
                journal.progressOutcomeKey = resolution.outcomeKey(operationId, useCandidate)
                operations.add(decision)
            }
            if (choice != null) {
                operations.add(choice)
                journal.bookmarkChoices.add(choice.getString("opId"))
            }
            if (operations.isNotEmpty()) {
                journal.pending.addAll(operations)
                save(path, journal)
                operations.forEach { putTask(session, operationTask(it, remote)) }
                drainPending()
                if (journal.pending.isNotEmpty()) {
                    return@synchronized remote.result(account, sent, received, journal.pending.size, rejected, before.unavailable,
                        bookmarkReviews(journal, remote, before.books, account), reviewChanged, changedPositions.isNotEmpty())
                }
                if (choice != null && chosenId != null && chosenId in journal.bookmarkReviews) reviewChanged = true
            }

            if (resolution == null && bookmark == null && history == null && journal.pending.isEmpty()) {
                val archives = remote.conflicts.values.groupBy { it.getString("bookId") }.mapNotNull { (id, candidates) ->
                    val book = remote.books[id] ?: return@mapNotNull null
                    val progress = remote.progress[id] ?: return@mapNotNull null
                    val supportsHistory = try {
                        api.conflictHistoryPage(session, id) != null
                    } catch (failure: CloudApiFailure) {
                        if (failure.status == 401 || failure.code == "session_changed") throw failure
                        false
                    } catch (failure: IOException) {
                        if (failure is InterruptedIOException) throw failure
                        false
                    }
                    checkInterrupted()
                    if (!supportsHistory) return@mapNotNull null
                    requireTransferSession(session)
                    operation("progress.archive", id, progress.cloudLong("rev"), JSONObject()
                        .put("candidateId", JSONObject.NULL).put("candidateCount", candidates.size), book.restoration())
                }
                if (archives.isNotEmpty()) {
                    // Retain the exact candidate snapshot alongside the durable operation IDs.
                    // A later process can prove which versions a competing archive covered.
                    journal.remote = remote.copyForPull()
                    journal.pending.addAll(archives)
                    save(path, journal)
                    archives.forEach { putTask(session, operationTask(it, remote)) }
                    drainPending()
                    // Update the conflict state used to label the actual earlier pull.
                    pulled.conflicts.clear()
                    pulled.conflicts.putAll(remote.conflicts)
                    if (journal.pending.isNotEmpty()) {
                        return@synchronized remote.result(account, sent, received, journal.pending.size, rejected, before.unavailable,
                            bookmarkReviews(journal, remote, before.books, account), reviewChanged, changedPositions.isNotEmpty())
                    }
                }
            }

            val sentPositions = operations.filter { it.optString("type") == "progress.set" &&
                !(history?.bookmarkLabel == null && history?.book?.id == it.optString("id")) }.map { it.getString("id") }.toSet()
            val applied = applyRemote(remote, previous, before.books, sentPositions + changedPositions, account, journal)
            val next = before.books.mapValues { (_, local) ->
                if (local.readable) local.baseline() else journal.local[local.id] ?: local.baseline()
            }
            journal.local = next
            journal.deferredProgressRevisions.keys.retainAll(remote.progress.keys)
            journal.remote = remote
            val reviews = bookmarkReviews(journal, remote, before.books, account)
            journal.bookmarkReviews.entries.removeAll { (id, reference) ->
                val cloud = remote.books[reference.bookId]
                val local = before.books[reference.bookId]
                !reference.awaitingReplacement && (cloud == null || cloud.restoration() != reference.restoredAt) ||
                    local != null && local.readable && local.bookmarksComplete &&
                    local.markAt(reference.anchor) == null && remote.bookmarks[id] == null
            }
            save(path, journal)
            val reconciled = reconcileArchivedTasks(session, remote)
            rejected -= rejectedArchives.count { it in reconciled }
            for ((id, old) in previous?.books.orEmpty()) {
                if (old.optBoolean("hasOriginal") && pulled.books[id]?.opt("hasOriginal") == false) {
                    excludeOriginal(session, id)
                }
            }
            recordPull(session, previous, pulled, before.books, journal)
            remote.result(account, sent, received + applied.first, journal.deferredProgressRevisions.size, rejected, before.unavailable + applied.second,
                reviews, reviewChanged, changedPositions.isNotEmpty())
        }

    fun savedReviews(session: CloudSession): CloudReviews = synchronized(syncLock) {
        val account = session.accountKey
        val journal = load(journalFile(account))
        val remote = journal.remote ?: return@synchronized CloudReviews()
        val bookmarks = if (journal.bookmarkReviews.isEmpty()) emptyList()
            else bookmarkReviews(journal, remote, readLocal(account, journal, journal.reviewedBooks()).books, account)
        CloudReviews(remote.progressReviews(account), bookmarks)
    }

    private fun backupPolicyFile(account: String) = AtomicFile(File(records, "cloud-backup-$account-${library.cloudBackupScope}.json"))

    private fun backupPolicy(account: String): JSONObject {
        val file = backupPolicyFile(account)
        return try {
            file.openRead().bufferedReader(Charsets.UTF_8).use { JSONObject(it.readText()) }
        } catch (failure: FileNotFoundException) {
            if (file.baseFile.exists()) throw failure
            JSONObject()
        }
    }

    private fun saveBackupPolicy(account: String, policy: JSONObject) {
        val file = backupPolicyFile(account)
        val output = file.startWrite()
        try {
            output.write(policy.toString().toByteArray(Charsets.UTF_8))
            file.finishWrite(output)
        } catch (failure: Exception) {
            file.failWrite(output)
            throw failure
        }
    }

    fun backupEnabled(session: CloudSession): Boolean? = backupPolicy(session.accountKey).let {
        if (it.has("enabled")) it.getBoolean("enabled") else null
    }

    fun setBackupEnabled(session: CloudSession, enabled: Boolean) = synchronized(syncLock) {
        requireTransferSession(session)
        val account = session.accountKey
        saveBackupPolicy(account, backupPolicy(account).put("enabled", enabled))
    }

    private fun excludeOriginal(session: CloudSession, id: String, excluded: Boolean = true) {
        val account = session.accountKey
        val policy = backupPolicy(account)
        val exclusions = policy.optJSONObject("exclusions") ?: JSONObject()
        if (excluded) exclusions.put(id, true) else exclusions.remove(id)
        saveBackupPolicy(account, policy.put("exclusions", exclusions))
    }

    fun backupOriginals(session: CloudSession, rows: List<CloudShelfBook>): Boolean = synchronized(syncLock) {
        requireTransferSession(session)
        val policy = backupPolicy(session.accountKey)
        if (!policy.optBoolean("enabled")) return@synchronized false
        val available = localOriginals(session).available
        val exclusions = policy.optJSONObject("exclusions") ?: JSONObject()
        var changed = false
        for (row in rows) {
            val original = row.book
            if (original.original || original.id !in available || exclusions.optBoolean(original.id)) continue
            if (tasks(session).any { it.id == "upload:" + original.id && it.status in listOf(CloudSyncTask.Status.FAILED, CloudSyncTask.Status.BLOCKED) }) continue
            requireTransferSession(session)
            try {
                transferOriginal(session, original)
                changed = true
            } catch (failure: IOException) {
                requireTransferSession(session)
            }
        }
        changed
    }

    fun retryBackupFailures(session: CloudSession) {
        synchronized(taskLock) {
            if (taskSession == sha256OfCloudString(session.token)) tasks.entries.removeAll {
                it.value.action == CloudSyncTask.Action.UPLOAD && it.value.status in listOf(CloudSyncTask.Status.FAILED, CloudSyncTask.Status.BLOCKED)
            }
        }
        tasksChanged?.invoke()
    }

    private fun journalFile(account: String) = AtomicFile(File(records, "cloud-sync-$account.json"))

    // A second activity can sign out or replace the encrypted session while a dialog or request is open.
    private fun requireTransferSession(session: CloudSession) {
        checkInterrupted()
        if (sessionStore.load()?.token != session.token) throw CloudApiFailure("session_changed")
    }

    // Reading the shelf does not run sync or change this device's outbox and cursor.
    fun shelf(session: CloudSession): List<CloudShelfBook> {
        requireTransferSession(session)
        val remote = Remote.from(api.snapshot(session))
        val rows = shelfRows(remote)
        requireTransferSession(session)
        return rows
    }

    fun conflictHistory(session: CloudSession, book: CloudOriginal): List<JSONObject>? = synchronized(syncLock) {
        requireTransferSession(session)
        val remote = Remote.from(api.snapshot(session))
        val current = remote.books[book.id]
        if (current == null || current.restoration() != book.restoredAt) throw CloudApiFailure("history_changed", 409)
        readHistory(session, book.id)
    }

    private fun readHistory(session: CloudSession, bookId: String): List<JSONObject>? {
        val entries = mutableListOf<JSONObject>()
        var cursor = ""
        while (true) {
            checkInterrupted()
            val page = api.conflictHistoryPage(session, bookId, cursor)
            if (page == null) {
                if (entries.isNotEmpty()) throw CloudApiFailure("invalid_response")
                return null
            }
            entries.addAll(page.entries)
            if (!page.hasMore) break
            cursor = page.cursor
        }
        requireTransferSession(session)
        return entries.sortedWith(compareByDescending<JSONObject> { it.cloudLong("archivedAt") }.thenBy { it.getString("id") })
    }

    private fun reconcileArchivedTasks(session: CloudSession, remote: Remote): Set<String> {
        val waiting = tasks(session).filter { task -> task.status == CloudSyncTask.Status.BLOCKED &&
            task.category == CloudSyncTask.Category.POSITION && (task.reason == "progress_conflict" ||
            task.archiveCandidateIDs.isNotEmpty() && task.reason.orEmpty() in setOf("stale_revision", "candidate_missing", "candidates_changed")) }
        val reconciled = mutableSetOf<String>()
        for ((bookId, tasks) in waiting.groupBy(CloudSyncTask::bookId)) {
            if (bookId !in remote.books) continue
            val history = try {
                readHistory(session, bookId)
            } catch (failure: CloudApiFailure) {
                if (failure.status == 401 || failure.code == "session_changed") throw failure
                null
            } catch (failure: IOException) {
                if (failure is InterruptedIOException) throw failure
                null
            } ?: continue
            val archived = history.flatMap { it.optJSONArray("candidates")?.objects().orEmpty() }.mapTo(mutableSetOf()) { it.getString("id") }
            for (task in tasks) {
                val position = task.reason == "progress_conflict"
                val ids = if (position) setOf(task.id) else task.archiveCandidateIDs
                if (ids.isEmpty() || !archived.containsAll(ids)) continue
                putTask(session, task.copy(status = CloudSyncTask.Status.DONE,
                    action = if (position) CloudSyncTask.Action.ARCHIVED_POSITION else CloudSyncTask.Action.ARCHIVE,
                    reason = if (position) "history_archived" else "archive_completed_elsewhere"))
                reconciled.add(task.id)
            }
        }
        return reconciled
    }

    fun cachedShelf(session: CloudSession): List<CloudShelfBook>? = synchronized(syncLock) {
        requireTransferSession(session)
        load(journalFile(session.accountKey)).remote?.let(::shelfRows)
    }

    private fun shelfRows(remote: Remote): List<CloudShelfBook> {
        val marks = remote.bookmarks.values.groupBy { it.getString("bookId") }
        val order = compareBy<CloudBookmarkVersion>(
            { (it.anchor as? CloudReadingAnchor.Chapter)?.chapter ?: 0 },
            { when (val anchor = it.anchor) {
                is CloudReadingAnchor.Chapter -> anchor.offset
                is CloudReadingAnchor.Txt -> anchor.offset
                is CloudReadingAnchor.Pdf -> anchor.page
            } },
            { it.label },
        )
        return remote.books.map { (id, row) ->
            val reading = remote.progress[id]?.takeIf { it.optString("bookId") == id }
            val bookmarks = marks[id].orEmpty().mapNotNull { it.bookmarkVersion() }.sortedWith(order)
            CloudShelfBook(row.original(), reading?.anchor(), reading?.percent(), bookmarks,
                reading?.optString("lastReadingDevice")?.takeIf(String::isNotBlank), reading?.optLong("lastReadingAt", 0L)?.takeIf { it > 0L },
                remote.conflicts.values.any { it.optString("bookId") == id })
        }.sortedWith(compareBy({ it.book.title.lowercase() }, { it.book.id }))
    }

    fun originals(session: CloudSession): List<CloudOriginal> {
        requireTransferSession(session)
        return api.snapshot(session).rows("books").map { it.original() }
    }

    // The picker always reads a fresh snapshot. Leave the journal, outbox and sync cursor untouched.
    fun removeOriginal(session: CloudSession, selected: CloudOriginal) = synchronized(syncLock) {
        requireTransferSession(session)
        if (!selected.original || selected.revision <= 0 || selected !in originals(session)) {
            throw CloudApiFailure("original_changed")
        }
        val book = library.books().firstOrNull { it.cloudId == selected.id && it.originalAvailableTo(session.accountKey) }
            ?: throw CloudApiFailure("book_missing")
        api.verifyOriginal(selected.id, library.file(book))
        requireTransferSession(session)
        // Persist the exclusion before the cloud mutation so a later automatic sync cannot restore a removed original.
        excludeOriginal(session, selected.id)
        val removed = try {
            api.deleteOriginal(session, selected.id, selected.revision)
        } catch (error: CloudApiFailure) {
            if (error.status == 409 && error.code == "upload_in_progress") throw error
            if (error.status == 409 || error.status == 404) throw CloudApiFailure("original_changed")
            throw error
        }
        requireTransferSession(session)
        if (removed.optString("id") != selected.id || removed.optString("bookId") != selected.id ||
            removed.opt("hasOriginal") != false || removed.cloudLong("rev") <= selected.revision ||
            removed.restoration() != selected.restoredAt) throw CloudApiFailure("invalid_response")
    }

    // Transferring a file must never flush the outbox or consume another book's changes.
    fun transferOriginal(session: CloudSession, selected: CloudOriginal,
                         progress: ((Long, Long) -> Unit)? = null): Int = synchronized(syncLock) {
        requireTransferSession(session)
        beginTasks(session)
        val taskId = (if (selected.original) "download:" else "upload:") + selected.id
        val action = if (selected.original) CloudSyncTask.Action.DOWNLOAD else CloudSyncTask.Action.UPLOAD
        putTask(session, CloudSyncTask(taskId, selected.id, selected.title, CloudSyncTask.Category.ORIGINAL,
            action, details = listOf(selected.id.substringBefore(':').uppercase(java.util.Locale.ROOT)),
            status = CloudSyncTask.Status.ACTIVE))
        val reportProgress: (Long, Long) -> Unit = { bytes, total ->
            updateTask(session, taskId, CloudSyncTask.Status.ACTIVE, bytes = bytes, total = total)
            progress?.invoke(bytes, total)
        }
        try {
            val account = session.accountKey
            val path = journalFile(account)
            val journal = load(path)
            val remote = Remote.from(api.snapshot(session))
            val id = selected.id
            val row = remote.books[id]
            if (row == null || row.original() != selected) throw CloudApiFailure("original_changed")
            if (!selected.original) {
                val receipt = upload(session, id, reportProgress)
                if (receipt.optString("id") != id || !receipt.optBoolean("hasOriginal")) throw CloudApiFailure("invalid_response")
                excludeOriginal(session, id, excluded = false)
                updateTask(session, taskId, CloudSyncTask.Status.DONE)
                return@synchronized 0
            }

            val existing = library.books().firstOrNull { it.cloudId == id }
            if (existing != null && existing.originalAvailableTo(account) && library.verifiedOriginal(existing)) {
                throw CloudApiFailure("original_changed")
            }
            if (existing != null && !existing.originalAvailableTo(account)) throw CloudApiFailure("book_missing")
            val repairing = existing != null
            val imported = download(session, selected, reportProgress)
            val size = library.file(imported).length()
            updateTask(session, taskId, CloudSyncTask.Status.DONE, bytes = size, total = size)
            // Missing bytes can be restored without changing existing local edits or their sync baseline.
            if (repairing || imported.cloudOriginalOwner != account || imported.opened > 0 ||
                library.marks(imported.id).isNotEmpty()) return@synchronized 0
            val item = Local(id, imported)
            val (_, unavailable) = applyRemote(remote, journal.remote, mapOf(id to item), emptySet(), account, journal)
            journal.local = journal.local + (id to item.baseline())
            // Remember only the revisions used by this import. A first transfer precedes any full sync.
            val previous = journal.remote ?: Remote(mutableMapOf(), mutableMapOf(), mutableMapOf(), mutableMapOf(), 0)
            previous.books[id] = row
            previous.progress.remove(id)
            remote.progress[id]?.let { previous.progress[id] = it }
            previous.bookmarks.values.removeAll { it.optString("bookId") == id }
            previous.bookmarks.putAll(remote.bookmarks.filterValues { it.optString("bookId") == id })
            journal.remote = previous
            save(path, journal)
            remote.progress[id]?.let { position ->
                val landed = samePosition(item.position, position.anchor())
                putTask(session, CloudSyncTask("apply:progress:$id:${position.cloudLong("rev")}", id, selected.title,
                    CloudSyncTask.Category.POSITION, CloudSyncTask.Action.SET_POSITION,
                    listOf("— → " + location(position.anchor(), position.percent())),
                    if (landed) CloudSyncTask.Status.DONE else CloudSyncTask.Status.BLOCKED,
                    if (landed) null else "position_unavailable"))
            }
            for ((markId, row) in remote.bookmarks.filterValues { it.optString("bookId") == id }) {
                val mark = row.anchor()?.let(item::markAt)
                val landed = mark != null && mark.label == row.optString("label")
                putTask(session, CloudSyncTask("apply:bookmark:$markId:${row.cloudLong("rev")}", id, selected.title,
                    CloudSyncTask.Category.BOOKMARK, CloudSyncTask.Action.ADD_BOOKMARK,
                    listOf(location(row.anchor()), row.optString("label")).filter(String::isNotBlank),
                    if (landed) CloudSyncTask.Status.DONE else CloudSyncTask.Status.BLOCKED,
                    if (landed) null else "position_unavailable"))
            }
            unavailable
        } catch (failure: Exception) {
            if (tasks(session).any { it.id == taskId && it.status == CloudSyncTask.Status.ACTIVE }) {
                val reason = (failure as? CloudApiFailure)?.code ?: "retry"
                val status = if (reason in listOf("quota_exceeded", "file_too_large", "file_mismatch", "book_missing", "original_integrity"))
                    CloudSyncTask.Status.BLOCKED else CloudSyncTask.Status.FAILED
                updateTask(session, taskId, status, reason)
            }
            throw failure
        }
    }

    fun upload(session: CloudSession, id: String, progress: ((Long, Long) -> Unit)? = null) = synchronized(syncLock) {
        val book = library.books().firstOrNull { it.cloudId == id && it.originalAvailableTo(session.accountKey) }
            ?: throw CloudApiFailure("book_missing")
        requireTransferSession(session)
        api.uploadOriginal(session, id, library.file(book), progress)
    }

    fun download(session: CloudSession, original: CloudOriginal,
                 progress: ((Long, Long) -> Unit)? = null): Book = synchronized(syncLock) {
        val account = session.accountKey
        if (library.books().any { it.cloudId == original.id && !it.originalAvailableTo(account) }) {
            throw CloudApiFailure("book_missing")
        }
        requireTransferSession(session)
        val stage = File.createTempFile("cloud-original-", ".partial", cache)
        try {
            api.downloadOriginal(session, original.id, stage, progress)
            val format = original.id.substringBefore(':')
            NativeDocument.open(stage, initialTextPages = 1).use {
                if (!it.format.equals(format, ignoreCase = true)) throw CloudApiFailure("original_integrity")
            }
            library.books().firstOrNull { it.cloudId == original.id }?.let {
                if (!it.originalAvailableTo(account)) throw CloudApiFailure("book_missing")
                if (library.verifiedOriginal(it)) throw CloudApiFailure("original_changed")
            }
            requireTransferSession(session)
            progress?.invoke(stage.length(), stage.length())
            val book = stage.inputStream().use { library.importCloudBook(original, it, account) }
            if (book.cloudId != original.id) throw CloudApiFailure("original_integrity")
            book
        } finally {
            AtomicFile(stage).delete()
        }
    }

    fun evictLocalOriginal(session: CloudSession, selected: CloudOriginal) = synchronized(syncLock) {
        requireTransferSession(session)
        if (!selected.original || selected !in originals(session)) throw CloudApiFailure("original_changed")
        val book = library.books().firstOrNull { it.cloudId == selected.id && it.originalAvailableTo(session.accountKey) }
            ?: throw CloudApiFailure("book_missing")
        api.verifyOriginal(selected.id, library.file(book))
        requireTransferSession(session)
        library.evictCloudOriginal(book, session.accountKey)
    }

    fun localShelfBook(session: CloudSession, id: String): Book {
        requireTransferSession(session)
        val book = library.books().firstOrNull {
            it.cloudId == id && it.originalAvailableTo(session.accountKey) && library.verifiedOriginal(it)
        } ?: throw CloudApiFailure("book_missing")
        requireTransferSession(session)
        return book
    }

    fun localOriginals(session: CloudSession, ids: Set<String>? = null): CloudLocalOriginals {
        val account = session.accountKey
        val available = mutableSetOf<String>()
        val foreign = mutableSetOf<String>()
        val damaged = mutableSetOf<String>()
        for (book in library.books()) {
            checkInterrupted()
            val id = book.cloudId ?: continue
            if (ids != null && id !in ids) continue
            if (!book.originalAvailableTo(account)) foreign.add(id)
            else if (library.verifiedOriginal(book)) available.add(id)
            else if (library.file(book).exists()) damaged.add(id)
        }
        return CloudLocalOriginals(available, foreign, damaged)
    }

    private fun readLocal(account: String, journal: Journal, bookIds: Set<String>? = null): LocalReading {
        var unavailable = 0
        val books = linkedMapOf<String, Local>()
        for (book in library.books()) {
            checkInterrupted()
            val id = book.cloudId ?: continue
            if (!book.originalAvailableTo(account) || bookIds != null && id !in bookIds) continue
            val marks = library.marks(book.id).filter { it.bookmarked && it.bookmarkAvailableTo(account) }
            val readProgress = book.opened > 0 && book.progressAvailableTo(account)
            val local = Local(id, book)
            books[id] = local
            if (!readProgress && marks.isEmpty()) continue
            if (!library.verifiedOriginal(book)) {
                local.readable = false
                unavailable++
                continue
            }
            try {
                NativeDocument.open(library.file(book), book).use { document ->
                    val prior = journal.local[id]
                    if (readProgress) {
                        val current = CloudReadingAnchor.from(document, book.page, book.sourceOffset)
                        val previous = prior?.anchor("position") as? CloudReadingAnchor.Chapter
                        local.position = if (current is CloudReadingAnchor.Chapter && previous?.context != null &&
                            previous.chapter == current.chapter && previous.offset == current.offset) previous else current
                        if (local.position == null) {
                            unavailable++
                        } else if (document.hasFixedPages || document is Epub && document.fixedSheets.isNotEmpty()) {
                            local.percent = (book.page + 1) * 100.0 / document.pageCount
                        } else {
                            val folio = book.measuredFolio(measuredFolios.getString(book.id, null))
                            local.percent = folio?.let { it.number * 100.0 / it.total }
                        }
                    }
                    val observed = prior?.optJSONObject("marks")
                    val byLocation by lazy {
                        observed?.keys()?.asSequence()?.mapNotNull { key ->
                            // Preserve pre-upgrade offset-only IDs as well as quoted keys.
                            observed.anchor(key) as? CloudReadingAnchor.Chapter
                        }?.associateBy { it.chapter to it.offset }.orEmpty()
                    }
                    for (mark in marks) {
                        val anchor = CloudReadingAnchor.from(document, mark.page, mark.sourceOffset)
                        if (anchor == null) {
                            local.bookmarksComplete = false
                            unavailable++
                        } else {
                            val key = anchor.bookmarkId(id)
                            val linked = if (anchor is CloudReadingAnchor.Chapter && observed?.has(key) == false)
                                byLocation[anchor.chapter to anchor.offset] else null
                            local.marks[linked?.bookmarkId(id) ?: key] = Mark(linked ?: anchor, mark)
                        }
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

    private fun localOperations(local: Map<String, Local>, journal: Journal, remote: Remote,
                                reviewedId: String?, knownDeletions: Set<String>): List<JSONObject> {
        val operations = mutableListOf<JSONObject>()
        val remoteBookmarks = remote.bookmarks.values.groupBy { it.getString("bookId") }
        val previousBookmarks = journal.remote?.bookmarks.orEmpty().values.groupBy { it.getString("bookId") }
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
                val baseline = journal.deferredProgressRevisions[id] ?: journal.remote?.progress?.get(id)?.cloudLong("rev") ?: 0
                operations.add(operation("progress.set", id, baseline,
                    JSONObject().put("bookId", id).put("anchor", anchor.json()).put("percent", item.percent), restoredAt))
            }
            val serverMarks = remoteBookmarks[id].orEmpty()
            val priorMarks = prior?.optJSONObject("marks") ?: JSONObject()
            val priorLabels = prior?.optJSONObject("markLabels")
            val previousMarks = previousBookmarks[id].orEmpty()
            for ((key, mark) in item.marks) {
                val observed = priorMarks.has(key)
                // Old journals stored positions only. A missing observation is not a label edit.
                val oldLabel = priorLabels?.opt(key) as? String
                if (observed && (oldLabel == null || oldLabel == mark.label)) continue
                val server = serverMarks.firstOrNull { samePosition(mark.anchor, it.anchor()) }
                val previous = previousMarks.firstOrNull { samePosition(mark.anchor, it.anchor()) }
                val bookmarkId = server?.getString("id") ?: previous?.getString("id") ?: key
                if (bookmarkId == reviewedId || journal.isReviewed(id, mark.anchor, bookmarkId)) continue
                val reference = BookmarkRef(id, mark.anchor, restoredAt)
                var deletedId = journal.deletedBookmark(bookmarkId, reference, matchAliases = server == null)
                if (deletedId != null && deletedId in knownDeletions && prior?.optJSONObject("marks") != null &&
                    !observed && previous == null && server == null) {
                    // The last sync saw this position empty. Follow only previously known
                    // deletions, using the same replacement IDs as iOS for concurrent adds.
                    var next: String = deletedId
                    while (next in knownDeletions && journal.isDeleted(next, reference)) {
                        next = sha256OfCloudString("bookmark.next:" + next).take(32)
                    }
                    if (!journal.isDeleted(next, reference)) {
                        operations.add(bookmarkUpsert(next, id, mark, 0, restoredAt))
                        continue
                    }
                    deletedId = next
                }
                if (deletedId != null) {
                    journal.bookmarkTombstones[deletedId] = reference
                    journal.bookmarkReviews[deletedId] = reference
                    continue
                }
                val serverLabel = server?.bookmarkVersion()?.label
                if (server != null) {
                    if (serverLabel == mark.label) continue
                    // Revision numbers are scoped to one bookmark. A peer may have
                    // replaced it at the same position with a different ID at revision 1.
                    if (!observed || previous?.getString("id") != bookmarkId) {
                        if (observed || mark.label.isNotEmpty() && mark.position.cloudBookmarkOwner == null) {
                            journal.bookmarkReviews[bookmarkId] = reference
                        }
                        continue
                    }
                }
                operations.add(bookmarkUpsert(bookmarkId, id, mark, previous?.cloudLong("rev") ?: 0, restoredAt))
            }
            if (!item.bookmarksComplete) continue
            for (removed in priorMarks.keys().asSequence().filter { it !in item.marks }) {
                val position = priorMarks.anchor(removed) ?: continue
                val server = serverMarks.firstOrNull { samePosition(position, it.anchor()) } ?: continue
                val existing = server.getString("id")
                if (existing == reviewedId || journal.isReviewed(id, position, existing)) continue
                val baseline = journal.remote?.bookmarks?.get(existing) ?: continue
                operations.add(operation("bookmark.delete", existing, baseline.cloudLong("rev"), restoredAt = restoredAt))
            }
        }
        return operations
    }

    private fun applyRemote(remote: Remote, previous: Remote?, local: Map<String, Local>,
                            localProgressTouched: Set<String>, account: String, journal: Journal): Pair<Int, Int> {
        var received = 0
        var unavailable = 0
        val bookmarks = remote.bookmarks.values.groupBy { it.getString("bookId") }
        val conflictBooks = remote.conflicts.values.mapTo(mutableSetOf()) { it.getString("bookId") }
        for ((id, item) in local) {
            checkInterrupted()
            val cloud = remote.books[id] ?: continue
            if (!item.readable) continue
            val candidate = remote.progress[id]?.anchor()
            if (candidate == null || samePosition(item.position, candidate) || id in localProgressTouched || id in conflictBooks) {
                journal.deferredProgressRevisions.remove(id)
            }
            val progress = candidate?.takeIf {
                id !in localProgressTouched && id !in conflictBooks && !samePosition(item.position, it)
                    && item.book.progressAvailableTo(account)
                    && (item.book.opened <= 0 || item.position != null)
            }?.takeUnless {
                if (protectedReadingBookID != id) return@takeUnless false
                journal.deferredProgressRevisions.putIfAbsent(id, previous?.progress?.get(id)?.cloudLong("rev") ?: 0L)
                true
            }
            val incoming = bookmarks[id].orEmpty().mapNotNull { row ->
                val version = row.bookmarkVersion() ?: return@mapNotNull null
                version.takeUnless { journal.isReviewed(id, it.anchor, row.getString("id")) }
            }
            for (entry in item.marks.entries) {
                val mark = entry.value
                // Local bookmarks have no owner until they receive a cloud value.
                // Unresolved name conflicts were excluded from incoming above.
                if (!mark.position.bookmarkAvailableTo(account)) continue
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
                item.marks.entries.filter { (key, mark) ->
                    val reference = BookmarkRef(id, mark.anchor, cloud.restoration())
                    val removed = journal.deletedBookmark(key, reference) != null
                    removed && !journal.isReviewed(id, mark.anchor, key) &&
                        bookmarks[id].orEmpty().none { samePosition(mark.anchor, it.anchor()) }
                }
            }
            if (progress == null && add.isEmpty() && remove.isEmpty()) continue
            if (!library.verifiedOriginal(item.book)) {
                item.readable = false
                unavailable += add.size + if (progress != null) 1 else 0
                continue
            }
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
                    else if (library.applyCloudPosition(item.book, position, account, document)) {
                        item.position = progress.observedAt(document, position)
                        journal.deferredProgressRevisions.remove(id)
                        received++
                    }
                }
                for (remoteMark in add) {
                    val position = remoteMark.anchor.resolve(document)
                    if (position == null) {
                        unavailable++
                        continue
                    }
                    val pageStart = if (document is Epub) 0 else document.sourceOffset(position.page)
                    val stored = library.addCloudBookmark(item.book.id, position.copy(bookmarkLabel = remoteMark.label), pageStart, account)
                        ?: continue
                    val actual = remoteMark.anchor.observedAt(document, position)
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

    private fun bookmarkReviews(journal: Journal, remote: Remote, local: Map<String, Local>, account: String):
        List<CloudBookmarkReview> = journal.bookmarkReviews.toSortedMap().mapNotNull { (id, reference) ->
        val item = local[reference.bookId] ?: return@mapNotNull null
        val book = remote.books[reference.bookId] ?: return@mapNotNull null
        if (!item.readable || !item.bookmarksComplete || reference.awaitingReplacement ||
            book.restoration() != reference.restoredAt) return@mapNotNull null
        val localMark = item.markAt(reference.anchor)?.position
        val cloud = remote.bookmarks[id]?.takeIf { it.optString("bookId") == reference.bookId }?.bookmarkVersion()
        val removed = cloud == null && journal.isDeleted(id, reference)
        if (localMark == null && cloud == null) return@mapNotNull null
        CloudBookmarkReview(id, reference.bookId, book.getString("title"), localMark, cloud, removed,
            reference.anchor, reference.restoredAt, item.book.textEncodingOverride, account)
    }

    private fun currentBookmark(item: Local, review: CloudBookmarkReview, account: String): Boolean {
        val latest = library.books().firstOrNull { it.id == item.book.id } ?: return false
        if (!latest.originalAvailableTo(account) || latest.textEncodingOverride != review.encodingOverride) return false
        val actual = library.marks(item.book.id).filter { it.bookmarked && it.bookmarkAvailableTo(account) }.toSet()
        return actual == item.observedMarks()
    }

    private fun acceptCloudBookmark(item: Local, review: CloudBookmarkReview, account: String): Boolean {
        if (!library.verifiedOriginal(item.book)) return false
        val cloud = review.cloud
        if (cloud == null) {
            val previous = review.local ?: return false
            if (!library.removeCloudBookmark(item.book.id, previous, account, item.book)) return false
            item.marks.entries.removeAll { it.value.position == previous }
            return true
        }
        val document = try {
            NativeDocument.open(library.file(item.book), item.book)
        } catch (_: InterruptedIOException) {
            throw InterruptedIOException()
        } catch (_: Exception) {
            return false
        }
        return document.use {
            val target = cloud.anchor.resolve(document) ?: return@use false
            val anchor = cloud.anchor.observedAt(document, target)
            val pageStart = if (document is Epub) 0 else document.sourceOffset(target.page)
            val stored = library.acceptCloudBookmark(item.book, review.local,
                target.copy(bookmarkLabel = cloud.label), pageStart, account, item.observedMarks()) ?: return@use false
            item.marks.entries.removeAll { it.value.position == review.local }
            item.marks[anchor.bookmarkId(item.id)] = Mark(anchor, stored)
            true
        }
    }

    private fun refresh(session: CloudSession, current: Remote?, journal: Journal): Remote {
        fun observed(remote: Remote): Remote {
            for ((id, reference) in journal.bookmarkReviews.toMap()) {
                val book = remote.books[reference.bookId] ?: continue
                if (reference.awaitingReplacement) {
                    if (book.restoration() != reference.restoredAt) {
                        journal.bookmarkReviews[id] = reference.copy(restoredAt = book.restoration(), awaitingReplacement = false)
                    }
                    continue
                }
                // A pending choice belongs to the record that was displayed. Re-key the
                // review, never the user's decision, if that record has been replaced.
                if (id in remote.bookmarks || book.restoration() != reference.restoredAt) continue
                val next = remote.bookmarks.values.singleOrNull {
                    it.optString("bookId") == reference.bookId && samePosition(reference.anchor, it.anchor())
                } ?: continue
                journal.bookmarkReviews.remove(id)
                journal.bookmarkReviews.putIfAbsent(next.getString("id"), reference)
            }
            return remote
        }
        if (current == null) return observed(snapshot(session, journal))
        val updated = current.copyForPull()
        repeat(1000) {
            checkInterrupted()
            val page = api.pull(session, updated.cursor)
            val cursor = page.cloudLong("cursor")
            val more = page.opt("hasMore") as? Boolean ?: throw CloudApiFailure("invalid_response")
            if (cursor < updated.cursor || more && cursor == updated.cursor) return observed(snapshot(session, journal))
            for (change in page.rows("changes")) {
                val id = change.getString("id")
                val kind = change.getString("kind")
                val group = updated.group(kind)
                if (change.isNull("entity")) {
                    val removed = group.remove(id)
                    if (kind == "bookmark") {
                        journal.bookmarkTombstones[id] = removed?.bookmarkReference(updated)
                            ?: journal.bookmarkReviews[id] ?: journal.bookmarkTombstones[id]
                    }
                    if (kind == "book") {
                        updated.progress.remove(id)
                        journal.deferredProgressRevisions.remove(id)
                        updated.bookmarks.values.removeAll { it.optString("bookId") == id }
                        updated.conflicts.values.removeAll { it.optString("bookId") == id }
                        journal.bookmarkTombstones.values.removeAll { it?.bookId == id }
                    }
                } else {
                    val row = change.getJSONObject("entity")
                    if (row.getString("id") != id) throw CloudApiFailure("invalid_response")
                    val old = group.put(id, row)
                    if (kind == "bookmark") journal.bookmarkTombstones.remove(id)
                    if (kind == "book" && row.restoration() != old?.restoration()) {
                        journal.deferredProgressRevisions.remove(id)
                        journal.bookmarkTombstones.values.removeAll { it?.bookId == id }
                    }
                }
            }
            updated.cursor = cursor
            if (!more) return observed(updated)
        }
        return observed(snapshot(session, journal))
    }

    private fun snapshot(session: CloudSession, journal: Journal): Remote = Remote.from(api.snapshot(session)).also { fresh ->
        // Snapshots omit tombstones. Keep only deletions already known to belong to this book generation.
        journal.bookmarkTombstones.entries.removeAll { (id, reference) ->
            reference == null || id in fresh.bookmarks || fresh.books[reference.bookId]?.let {
                it.restoration() != reference.restoredAt
            } != false
        }
    }

    // The worker can commit a resolution and remove its candidates before the reply reaches this device.
    private fun Remote.hasAppliedChoice(operation: JSONObject, journal: Journal, account: String): Boolean {
        val id = operation.getString("id")
        val book = books[id] ?: return false
        val current = progress[id] ?: return false
        if (journal.progressChoiceKey == null || book.restoration() != operation.restoration() ||
            current.cloudLong("rev") != operation.cloudLong("baseRev") + 1 ||
            conflicts.values.any { it.getString("bookId") == id }) return false
        val value = operation.getJSONObject("value")
        if (value.optInt("candidateCount") < 1) return false
        val opId = operation.getString("opId")
        val expected = journal.progressOutcomeKey ?: run {
            // Older journals only stored the original review key and the last successful sync.
            val selected = value.opt("candidateId") as? String
            val review = journal.remote?.progressReviews(account)?.firstOrNull {
                it.bookId == id && (selected == null || it.candidateId == selected)
            } ?: return false
            if (review.candidateIds.size != value.optInt("candidateCount") ||
                review.choiceKey(opId) != journal.progressChoiceKey) return false
            review.outcomeKey(opId, selected != null)
        }
        return expected == progressOutcomeKey(opId, account, id, current.cloudLong("rev"), book.restoration(),
            current.anchor() ?: return false, current.percent(), localPositions(account, setOf(id))[id])
    }

    private data class DrainResult(val accepted: Int, val rejected: Int, val changedPositions: Set<String>,
                                   val rejectedArchives: Set<String>)

    private fun drain(path: AtomicFile, journal: Journal, session: CloudSession, remote: Remote): DrainResult {
        var accepted = 0
        var rejected = 0
        // Never send an old decision without its review context, or after the book or positions change.
        val changedPositions = mutableSetOf<String>()
        val rejectedArchives = mutableSetOf<String>()
        val droppedChoices = mutableListOf<Pair<String, Boolean>>()
        val removedChoice = journal.pending.removeAll { operation ->
            if (operation.optString("type") != "progress.resolve") return@removeAll false
            val value = operation.getJSONObject("value")
            val selected = value.opt("candidateId") as? String
            val row = remote.progressReviews(session.accountKey).firstOrNull { review ->
                review.bookId == operation.getString("id") && (selected == null || review.candidateId == selected)
            }
            if (row != null && row.candidateIds.size == value.optInt("candidateCount") &&
                row.choiceKey(operation.getString("opId")) == journal.progressChoiceKey) return@removeAll false
            val applied = remote.hasAppliedChoice(operation, journal, session.accountKey)
            if (!applied) changedPositions.add(operation.getString("id"))
            droppedChoices.add(operation.getString("opId") to applied)
            true
        }
        if (removedChoice) {
            journal.clearProgressChoice()
            save(path, journal)
            for ((id, applied) in droppedChoices) {
                updateTask(session, id, if (applied) CloudSyncTask.Status.DONE else CloudSyncTask.Status.BLOCKED,
                    if (applied) null else "progress_conflict")
            }
        }
        while (journal.pending.isNotEmpty()) {
            checkInterrupted()
            val batch = journal.pending.take(20)
            for (operation in batch) {
                val id = operation.getString("opId")
                if (tasks(session).any { it.id == id }) updateTask(session, id, CloudSyncTask.Status.ACTIVE)
                else putTask(session, operationTask(operation, remote).copy(status = CloudSyncTask.Status.ACTIVE))
            }
            val results = try {
                api.push(session, JSONArray(batch)).objects().associateBy { it.getString("opId") }
            } catch (failure: Exception) {
                batch.forEach { updateTask(session, it.getString("opId"), CloudSyncTask.Status.FAILED, (failure as? CloudApiFailure)?.code ?: "retry") }
                throw failure
            }
            val done = mutableSetOf<String>()
            for (operation in batch) {
                val id = operation.getString("opId")
                val row = results[id] ?: continue
                if (row.optString("code") == "retry_later") continue
                val status = row.optString("status")
                when (status) {
                    "applied", "unchanged" -> accepted++
                    "rejected" -> rejected++
                    "conflict" -> if (row.optString("code") != "progress_conflict") rejected++
                    else -> continue
                }
                if (operation.optString("type") == "progress.set" && status != "rejected") {
                    journal.deferredProgressRevisions.remove(operation.getString("id"))
                }
                if (operation.optString("type") == "progress.resolve") {
                    journal.clearProgressChoice()
                    if (status == "conflict" || status == "rejected") changedPositions.add(operation.getString("id"))
                }
                if (operation.optString("type") == "progress.archive" && status in setOf("conflict", "rejected") &&
                    row.optString("code") in setOf("stale_revision", "candidate_missing", "candidates_changed")) {
                    rejectedArchives.add(id)
                }
                if (operation.optString("type").startsWith("bookmark.")) {
                    recordBookmarkReceipt(journal, remote, operation, row, status)
                }
                done.add(id)
            }
            if (done.isNotEmpty()) {
                journal.pending.removeAll { it.getString("opId") in done }
                save(path, journal)
            }
            for (op in batch) {
                val id = op.getString("opId")
                val receipt = results[id]
                val status = when {
                    id !in done -> CloudSyncTask.Status.QUEUED
                    receipt?.optString("status") in listOf("applied", "unchanged") -> CloudSyncTask.Status.DONE
                    else -> CloudSyncTask.Status.BLOCKED
                }
                updateTask(session, id, status, if (status == CloudSyncTask.Status.DONE) null else receipt?.optString("code"))
            }
            if (done.size != batch.size) break
        }
        return DrainResult(accepted, rejected, changedPositions, rejectedArchives)
    }

    private fun recordBookmarkReceipt(journal: Journal, remote: Remote, operation: JSONObject, receipt: JSONObject, status: String) {
        val id = operation.getString("id")
        val confirmed = journal.bookmarkChoices.remove(operation.getString("opId"))
        val code = receipt.optString("code")
        val value = operation.optJSONObject("value")
        val reference = if (value != null) value.anchor()?.let {
            BookmarkRef(value.getString("bookId"), it, operation.restoration())
        } else {
            journal.bookmarkReviews[id] ?: remote.bookmarks[id]?.bookmarkReference(remote)
                ?: journal.remote?.let { prior -> prior.bookmarks[id]?.bookmarkReference(prior) }
                ?: journal.local.entries.firstNotNullOfOrNull { (bookId, baseline) ->
                    baseline.optJSONObject("marks")?.anchor(id)?.let {
                        BookmarkRef(bookId, it, operation.restoration())
                    }
                }
        }?.copy(restoredAt = operation.restoration())
        val sameGeneration = reference != null && remote.books[reference.bookId]?.let {
            it.restoration() == reference.restoredAt
        } == true
        val deleted = code == "record_deleted" || status == "applied" && operation.optString("type") == "bookmark.delete"
        if (deleted && sameGeneration) {
            journal.bookmarkTombstones[id] = reference
            remote.bookmarks.remove(id)
        }
        if (status == "applied" || status == "unchanged") {
            if (confirmed) journal.bookmarkReviews.remove(id)
        } else if (reference != null && code == "book_replaced") {
            journal.bookmarkReviews[id] = reference.copy(awaitingReplacement = true)
        } else if (reference != null && sameGeneration && (status == "conflict" || code == "record_deleted")) {
            journal.bookmarkReviews[id] = reference
        }
    }

    private fun load(path: AtomicFile): Journal {
        val input = try {
            path.openRead()
        } catch (error: FileNotFoundException) {
            if (!path.baseFile.exists()) return Journal()
            throw CloudSyncStorageFailure(error)
        } catch (error: IOException) {
            throw CloudSyncStorageFailure(error)
        }
        try {
            val value = input.bufferedReader(Charsets.UTF_8).use { JSONObject(it.readText()) }
            val prior = value.getJSONObject("local")
            val reviews = value.optJSONObject("bookmarkReviews") ?: JSONObject()
            val tombstones = value.optJSONObject("bookmarkTombstones") ?: JSONObject()
            val choices = value.optJSONArray("bookmarkChoices") ?: JSONArray()
            val deferredProgress = value.optJSONObject("deferredProgressRevisions") ?: JSONObject()
            return Journal(prior.keys().asSequence().associateWith(prior::getJSONObject),
                value.optJSONObject("remote")?.let(Remote::from), value.rows("pending").toMutableList(),
                reviews.keys().asSequence().mapNotNull { id -> reviews.optJSONObject(id)?.let(BookmarkRef::parse)?.let { id to it } }
                    .toMap(linkedMapOf()),
                tombstones.keys().asSequence().associateWithTo(linkedMapOf()) { id ->
                    tombstones.optJSONObject(id)?.let(BookmarkRef::parse)
                },
                (0 until choices.length()).mapTo(mutableSetOf(), choices::getString),
                value.opt("progressChoiceKey") as? String, value.opt("progressOutcomeKey") as? String,
                deferredProgress.keys().asSequence().associateWithTo(linkedMapOf(), deferredProgress::getLong))
        } catch (error: JSONException) {
            throw CloudSyncStorageFailure(error)
        } catch (error: IOException) {
            throw CloudSyncStorageFailure(error)
        }
    }

    private fun save(path: AtomicFile, journal: Journal) {
        val json = JSONObject().put("local", JSONObject(journal.local)).put("remote", journal.remote?.json())
            .put("pending", JSONArray(journal.pending))
            .put("progressChoiceKey", journal.progressChoiceKey)
            .put("progressOutcomeKey", journal.progressOutcomeKey)
            .put("deferredProgressRevisions", JSONObject(journal.deferredProgressRevisions))
            .put("bookmarkReviews", JSONObject(journal.bookmarkReviews.mapValues { it.value.json() }))
            .put("bookmarkTombstones", JSONObject(journal.bookmarkTombstones.mapValues { it.value?.json() ?: JSONObject.NULL }))
            .put("bookmarkChoices", JSONArray(journal.bookmarkChoices.toList())).toString()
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

    private fun bookmarkUpsert(id: String, bookId: String, mark: Mark, revision: Long, restoredAt: Long?) =
        operation("bookmark.upsert", id, revision,
            JSONObject().put("bookId", bookId).put("anchor", mark.anchor.json()).put("label", mark.label), restoredAt)

    private data class Mark(val anchor: CloudReadingAnchor, val position: PageMark) {
        val label get() = cloudTextLimit(position.bookmarkLabel.trim())
    }

    private data class BookmarkRef(val bookId: String, val anchor: CloudReadingAnchor, val restoredAt: Long?,
                                   val awaitingReplacement: Boolean = false) {
        fun json() = JSONObject().put("bookId", bookId).put("anchor", anchor.json()).put("restoredAtRev", restoredAt)
            .apply { if (awaitingReplacement) put("awaitingReplacement", true) }

        companion object {
            fun parse(value: JSONObject): BookmarkRef? = value.anchor()?.let {
                BookmarkRef(value.getString("bookId"), it, value.restoration(), value.optBoolean("awaitingReplacement"))
            }
        }
    }

    private fun JSONObject.bookmarkReference(remote: Remote): BookmarkRef? = anchor()?.let {
        val bookId = getString("bookId")
        BookmarkRef(bookId, it, remote.books[bookId]?.restoration())
    }
    private data class LocalReading(val books: Map<String, Local>, val unavailable: Int)
    private class Local(val id: String, val book: Book) {
        var readable = true
        var bookmarksComplete = true
        var position: CloudReadingAnchor? = null
        var percent: Double? = null
        val marks = linkedMapOf<String, Mark>()

        fun markAt(anchor: CloudReadingAnchor): Mark? = marks.values.firstOrNull { samePosition(it.anchor, anchor) }
        fun observedMarks(): Set<PageMark> = marks.values.mapTo(mutableSetOf(), Mark::position)

        private val format = id.substringBefore(':')
        private val title = cloudTextLimit(book.title.trim()).ifEmpty { book.format }
        private val author = cloudTextLimit(book.author.trim())

        fun metadata() = JSONObject().put("format", format).put("sha256", book.id).put("title", title).put("author", author)

        fun metadataChanged(previous: JSONObject, remote: JSONObject): Boolean =
            (title != previous.optString("title") || author != previous.optString("author")) &&
                (title != remote.optString("title") || author != remote.optString("author"))

        fun baseline() = JSONObject().put("title", title).put("author", author).put("position", position?.json())
            .put("marks", JSONObject(marks.mapValues { it.value.anchor.json() }))
            .put("markLabels", JSONObject(marks.mapValues { it.value.label }))
    }

    private data class Journal(var local: Map<String, JSONObject> = emptyMap(), var remote: Remote? = null,
                               val pending: MutableList<JSONObject> = mutableListOf(),
                               val bookmarkReviews: MutableMap<String, BookmarkRef> = linkedMapOf(),
                               val bookmarkTombstones: MutableMap<String, BookmarkRef?> = linkedMapOf(),
                               val bookmarkChoices: MutableSet<String> = mutableSetOf(),
                               var progressChoiceKey: String? = null, var progressOutcomeKey: String? = null,
                               val deferredProgressRevisions: MutableMap<String, Long> = linkedMapOf()) {
        fun clearProgressChoice() {
            progressChoiceKey = null
            progressOutcomeKey = null
        }

        fun reviewedBooks() = bookmarkReviews.values.mapTo(mutableSetOf(), BookmarkRef::bookId)

        fun isReviewed(bookId: String, anchor: CloudReadingAnchor, id: String): Boolean =
            id in bookmarkReviews || bookmarkReviews.values.any { it.bookId == bookId && samePosition(it.anchor, anchor) }

        fun isDeleted(id: String, reference: BookmarkRef): Boolean = bookmarkTombstones.containsKey(id) &&
            bookmarkTombstones[id]?.let { it.bookId == reference.bookId && it.restoredAt == reference.restoredAt } != false

        fun deletedBookmark(id: String, reference: BookmarkRef, matchAliases: Boolean = true): String? {
            if (isDeleted(id, reference)) return id
            if (!matchAliases) return null
            return bookmarkTombstones.entries.firstOrNull { (_, old) ->
                old != null && old.bookId == reference.bookId && old.restoredAt == reference.restoredAt &&
                    samePosition(old.anchor, reference.anchor)
            }?.key
        }
    }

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

        companion object {
            fun from(value: JSONObject) = Remote(value.index("books"), value.index("progress"), value.index("bookmarks"),
                value.index("conflicts"), value.cloudLong("cursor"))
        }
    }

    private fun Book.localPosition(account: String): CloudLocalPosition? =
        if (opened > 0 && originalAvailableTo(account) && progressAvailableTo(account))
            CloudLocalPosition(page, sourceOffset, textEncodingOverride) else null

    private fun localPositions(account: String, ids: Set<String>): Map<String, CloudLocalPosition> =
        library.books().mapNotNull { book ->
            val id = book.cloudId ?: return@mapNotNull null
            if (id !in ids) return@mapNotNull null
            book.localPosition(account)?.let { id to it }
        }.toMap()

    // Resolve only the selected review for display. Conflict comparisons and outbox keys
    // must keep using the original local page, offset and encoding even if the file disappears.
    fun localReviewAnchor(review: CloudProgressConflict): CloudReadingAnchor? {
        val local = review.local ?: return null
        val book = library.books().firstOrNull {
            it.cloudId == review.bookId && it.localPosition(review.account) == local
        } ?: return null
        if (!library.verifiedOriginal(book)) return null
        if (book.format == "PDF") return if (local.page in 0 until Int.MAX_VALUE)
            CloudReadingAnchor.Pdf(local.page + 1) else null
        return try {
            NativeDocument.open(library.file(book), book).use { document ->
                CloudReadingAnchor.from(document, local.page, local.offset)?.takeIf {
                    it.format.equals(book.format, ignoreCase = true)
                }
            }
        } catch (error: InterruptedIOException) {
            throw error
        } catch (_: Exception) {
            null
        }
    }

    private fun Remote.progressReviews(account: String): List<CloudProgressConflict> {
        if (conflicts.isEmpty()) return emptyList()
        val grouped = conflicts.values.groupBy { it.getString("bookId") }
        val positions = localPositions(account, grouped.keys)
        return grouped.flatMap { (bookId, rows) ->
            val book = books[bookId] ?: return@flatMap emptyList()
            val row = progress[bookId] ?: return@flatMap emptyList()
            val current = row.anchor() ?: return@flatMap emptyList()
            val ids = rows.mapTo(mutableSetOf()) { it.getString("id") }
            rows.mapNotNull { conflict ->
                CloudProgressConflict(bookId, book.getString("title"), conflict.optString("deviceName"),
                    current, conflict.anchor() ?: return@mapNotNull null,
                    conflict.getString("id"), row.cloudLong("rev"), book.restoration(), ids, account,
                    positions[bookId], row.percent(), conflict.percent())
            }
        }
    }

    private fun Remote.result(account: String, sent: Int, received: Int, pending: Int, rejected: Int, unavailable: Int,
                              bookmarkReviews: List<CloudBookmarkReview>, bookmarkReviewChanged: Boolean = false,
                              progressReviewChanged: Boolean = false): CloudSyncResult =
        CloudSyncResult(sent, received, pending, rejected, unavailable, progressReviews(account),
            books.values.map { it.original() }, bookmarkReviews, bookmarkReviewChanged, progressReviewChanged)

    private companion object {
        val syncLock = Any()
    }
}

private val cloudHash = Regex("[a-f0-9]{64}")
private val formats = setOf("txt", "epub", "pdf")

private val CloudSession.accountKey: String get() = sha256OfCloudString(identity.accountId)

internal val Book.cloudId: String? get() {
    val value = format.lowercase()
    return "${value}:$id".takeIf { value in formats && cloudHash.matches(id) }
}

private fun checkInterrupted() {
    if (Thread.currentThread().isInterrupted) throw InterruptedIOException()
}

private fun JSONObject.restoration() = if (isNull("restoredAtRev")) null else cloudLong("restoredAtRev")
private fun JSONObject.percent() = optDouble("percent").takeIf { it in 0.0..100.0 }
private fun JSONObject.original() = CloudOriginal(getString("id"), getString("title"), optBoolean("hasOriginal"),
    opt("author") as? String, restoration(), cloudLong("rev"))
private fun JSONObject.anchor(key: String = "anchor") = optJSONObject(key)?.let(CloudReadingAnchor::parse)
private fun JSONObject.bookmarkVersion() = anchor()?.let {
    CloudBookmarkVersion(it, (opt("label") as? String).orEmpty(), cloudLong("rev"))
}
private fun JSONObject.rows(key: String) = getJSONArray(key).objects()
private fun JSONObject.index(key: String) = rows(key).associateBy { it.getString("id") }.toMutableMap()
private fun JSONArray.objects() = List(length(), ::getJSONObject)
// A peer's quote identifies the bookmark, but offsets can differ between parsers.
// Journal the resolved local offset so that a later move back to the peer's stale
// offset is treated as an edit. No chapter search is needed on unchanged syncs.
private fun CloudReadingAnchor.observedAt(document: NativeDocument, point: PageMark): CloudReadingAnchor {
    val local = CloudReadingAnchor.from(document, point.page, point.sourceOffset) ?: return this
    return if (this is CloudReadingAnchor.Chapter && local is CloudReadingAnchor.Chapter)
        local.copy(context = context) else local
}

private fun samePosition(first: CloudReadingAnchor?, second: CloudReadingAnchor?): Boolean {
    if (first == null || second == null) return first == second
    if (first is CloudReadingAnchor.Chapter && second is CloudReadingAnchor.Chapter) {
        if (first.chapter != second.chapter) return false
        if (first.context != null && second.context != null) {
            if (first.context == second.context) return true
            // An equal numeric offset alone cannot override contradictory excerpts.
            if (!first.context.startsWith(second.context) && !second.context.startsWith(first.context)) return false
        }
        // Windows v1 context can locate an interior position with an offset of zero.
        return first.offset == second.offset && (first.offset > 0 || first.context == null && second.context == null)
    }
    return first == second
}
