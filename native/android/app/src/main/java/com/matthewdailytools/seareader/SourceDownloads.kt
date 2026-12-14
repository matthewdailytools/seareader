package com.matthewdailytools.seareader

import android.app.DownloadManager
import android.content.Context
import android.net.Uri
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import org.json.JSONObject
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.net.URI
import java.util.concurrent.ConcurrentHashMap

internal class SourceDownloads(
    context: Context,
    private val openFile: (DownloadManager, Long) -> ParcelFileDescriptor? = DownloadManager::openDownloadedFile
) {
    data class Download(
        val id: Long, val url: URI, val name: String, val status: Int,
        val libraryBookId: String? = null, val queueOrder: Long = id,
        val rejection: Rejection? = null, val wifiOnly: Boolean = false, val pause: Pause? = null,
        val needsCleanup: Boolean = false, val pendingInspection: Boolean = false
    ) {
        val isActive: Boolean
            get() = status == DownloadManager.STATUS_PENDING || status == DownloadManager.STATUS_RUNNING ||
                status == DownloadManager.STATUS_PAUSED
    }

    enum class Rejection { TOO_LARGE, EMPTY, UNEXPECTED_HTML }
    enum class Pause { WIFI, NETWORK, RETRY }

    private data class DownloadState(
        val status: Int, val rejection: Rejection? = null, val pause: Pause? = null, val needsCleanup: Boolean = false
    )

    private val manager = context.getSystemService(DownloadManager::class.java)
    private val entries = context.getSharedPreferences("source_downloads", Context.MODE_PRIVATE)
    private val settings = context.getSharedPreferences("source_download_settings", Context.MODE_PRIVATE)
    private val enqueueJournal = context.getSharedPreferences("source_download_enqueue", Context.MODE_PRIVATE)
    private val missingCopies = ConcurrentHashMap.newKeySet<Long>()
    private var polling = false

    var wifiOnly: Boolean
        get() = settings.getBoolean("wifi_only", false)
        set(value) {
            check(settings.edit().putBoolean("wifi_only", value).commit()) { "无法保存下载网络偏好" }
        }

    fun enqueue(url: URI, name: String, reuseFailed: Boolean = false): Long = synchronized(entries) {
        // Explicit HTML downloads and books must never reuse one another's validation.
        val matches = records().filter { it.url == url && isHtmlBook(it.name) == isHtmlBook(name) }
        matches.firstOrNull { it.isActive || it.status == DownloadManager.STATUS_SUCCESSFUL }?.id
            ?: enqueue(url, name, replacing = if (reuseFailed) matches.firstOrNull()?.id else null)
    }

    fun retry(job: Download): Long = synchronized(entries) {
        check(job.status == DownloadManager.STATUS_FAILED || job.status == CANCELLED)
        val current = entries.getString(job.id.toString(), null)?.let(::JSONObject)
        check(current != null && current.optString(CLEANUP) != REMOVE_RECORD)
        enqueue(job.url, job.name, replacing = job.id)
    }

    private fun enqueue(url: URI, name: String, replacing: Long?): Long {
        recoverInterruptedEnqueue()
        val previousKey = replacing?.toString()
        val previousRecord = previousKey?.let { entries.getString(it, null) }
        val request = DownloadManager.Request(Uri.parse(url.toString()))
            .setTitle(name).setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
        val restrictToWifi = wifiOnly
        if (restrictToWifi) request.setAllowedNetworkTypes(DownloadManager.Request.NETWORK_WIFI)
        check(enqueueJournal.edit().putStringSet(KNOWN_DOWNLOADS, systemDownloadIds()).commit()) {
            "无法保存下载记录"
        }
        val id = manager.enqueue(request)
        val queueOrder = if (replacing == null) id
            else previousRecord?.let { JSONObject(it).optLong("queueOrder", replacing) } ?: replacing
        val change = entries.edit()
            .putString(id.toString(), JSONObject().put("url", url.toString()).put("name", name)
                .put("queueOrder", queueOrder).put("wifiOnly", restrictToWifi)
                .put(CHECK_CONTENT, !isHtmlBook(name)).toString())
        val pendingReplacement = previousRecord?.let { JSONObject(it).put(CLEANUP, REMOVE_RECORD) }
        if (previousKey != null && pendingReplacement != null) change.putString(previousKey, pendingReplacement.toString())
        if (!change.commit()) {
            val restore = entries.edit().remove(id.toString())
            if (previousKey != null) restore.putString(previousKey, previousRecord)
            restore.apply()
            manager.remove(id)
            error("无法保存下载记录")
        }
        enqueueJournal.edit().remove(KNOWN_DOWNLOADS).commit()
        if (replacing != null && pendingReplacement != null) finishRemoval(replacing, pendingReplacement)
        return id
    }

    private fun systemDownloadIds(): Set<String> = manager.query(DownloadManager.Query()).use { rows ->
        val id = rows.getColumnIndexOrThrow(DownloadManager.COLUMN_ID)
        buildSet { while (rows.moveToNext()) add(rows.getLong(id).toString()) }
    }

    private fun recoverInterruptedEnqueue() {
        val known = enqueueJournal.getStringSet(KNOWN_DOWNLOADS, null) ?: return
        // DownloadManager can accept a transfer before its queue record is committed.
        val untracked = systemDownloadIds().filterNot { it in known || entries.contains(it) }
        if (untracked.isNotEmpty()) manager.remove(*untracked.map(String::toLong).toLongArray())
        check(enqueueJournal.edit().remove(KNOWN_DOWNLOADS).commit()) { "无法保存下载记录" }
    }

    fun records(): List<Download> = systemRecords().map { displayState(it) }

    private fun displayState(job: Download, refresh: Boolean = false): Download {
        if (job.status != DownloadManager.STATUS_SUCCESSFUL) return job
        // Never read attachments while drawing the queue or holding its lock. New transfers
        // cannot offer Preview / Import until a worker has checked their actual contents.
        val canInspect = Looper.myLooper() !== Looper.getMainLooper() && !Thread.holdsLock(entries)
        if (canInspect && (job.pendingInspection || refresh)) {
            val html = try {
                openCopy(job.id).use { isUnexpectedHtml(job.name, it) }
            } catch (_: Exception) {
                // openCopy tracks confirmed loss. A provider outage must not invalidate a download.
                null
            }
            if (html == true) {
                val rejected = reject(job.id, Rejection.UNEXPECTED_HTML)
                return job.copy(status = rejected.status, rejection = rejected.rejection,
                    needsCleanup = rejected.needsCleanup, pendingInspection = false)
            }
            if (html == false && job.pendingInspection) {
                synchronized(entries) {
                    val key = job.id.toString()
                    val record = entries.getString(key, null)?.let(::JSONObject)
                    if (record?.optBoolean(CHECK_CONTENT) == true) {
                        record.remove(CHECK_CONTENT)
                        entries.edit().putString(key, record.toString()).apply()
                    }
                }
                return job.copy(pendingInspection = false)
            }
        }
        return when {
            job.id in missingCopies -> job.copy(status = DownloadManager.STATUS_FAILED)
            job.pendingInspection -> job.copy(status = DownloadManager.STATUS_PENDING)
            else -> job
        }
    }

    private fun systemRecords(): List<Download> = synchronized(entries) {
        runCatching(::recoverInterruptedEnqueue)
        entries.all
    }.mapNotNull { (key, value) ->
        val id = key.toLongOrNull() ?: return@mapNotNull null
        val stored = runCatching { JSONObject(value as String) }.getOrNull() ?: return@mapNotNull null
        val cleanupDeferred = stored.has(CLEANUP) && synchronized(entries) {
            val current = entries.getString(key, null)?.let(::JSONObject)
            current != null && !finishRemoval(id, current)
        }
        if (stored.optString(CLEANUP) == REMOVE_RECORD) return@mapNotNull null
        val name = stored.getString("name")
        val state = downloadStatus(id, stored)
        Download(id, URI(stored.getString("url")), name, state.status,
            stored.optString("libraryBookId").takeIf { it.isNotEmpty() }, stored.optLong("queueOrder", id),
            state.rejection, stored.optBoolean("wifiOnly"), state.pause, cleanupDeferred || state.needsCleanup,
            state.status == DownloadManager.STATUS_SUCCESSFUL && stored.optBoolean(CHECK_CONTENT))
    }.sortedByDescending { it.queueOrder }

    data class Snapshot(val records: List<Download>, val needsMonitoring: Boolean)

    fun snapshot(): Snapshot {
        val snapshot = synchronized(entries) {
            val records = systemRecords()
            val pending = records.any { it.isActive || it.needsCleanup } ||
                enqueueJournal.contains(KNOWN_DOWNLOADS) || entries.all.values.any { value ->
                    val cleanup = runCatching { JSONObject(value as String).optString(CLEANUP) }.getOrNull()
                    cleanup == KEEP_RECORD || cleanup == REMOVE_RECORD
                }
            Snapshot(records, pending)
        }
        // Check completed attachments outside the queue lock, on resume and when transfers
        // settle. Avoid reopening the entire queue on every 750 ms transfer update.
        val records = snapshot.records.map { displayState(it, refresh = !polling || !snapshot.needsMonitoring) }
        polling = snapshot.needsMonitoring || records.any { it.isActive || it.needsCleanup }
        return Snapshot(records, polling)
    }

    private fun recordedRejection(record: JSONObject): Rejection? =
        Rejection.entries.firstOrNull { it.name == record.optString("rejection") }

    private fun downloadStatus(id: Long, stored: JSONObject): DownloadState {
        if (stored.optBoolean("cancelled")) return DownloadState(CANCELLED)
        val recorded = recordedRejection(stored)
        if (recorded != null) return DownloadState(DownloadManager.STATUS_FAILED, recorded)
        val name = stored.getString("name")
        val snapshot = manager.query(DownloadManager.Query().setFilterById(id)).use { row ->
            if (!row.moveToFirst()) {
                val latest = entries.getString(id.toString(), null)?.let(::JSONObject)
                return DownloadState(DownloadManager.STATUS_FAILED, latest?.let(::recordedRejection))
            }
            val state = row.getInt(row.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
            val total = row.getLong(row.getColumnIndexOrThrow(DownloadManager.COLUMN_TOTAL_SIZE_BYTES))
            val received = row.getLong(row.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR))
            val type = row.getString(row.getColumnIndexOrThrow(DownloadManager.COLUMN_MEDIA_TYPE))
                ?.substringBefore(';')?.trim()
            val html = type.equals("text/html", ignoreCase = true)
            val rejected = when {
                total > MAX_DOWNLOAD_BYTES || received > MAX_DOWNLOAD_BYTES -> Rejection.TOO_LARGE
                state == DownloadManager.STATUS_SUCCESSFUL && received == 0L -> Rejection.EMPTY
                state == DownloadManager.STATUS_SUCCESSFUL && html && !isHtmlBook(name) -> Rejection.UNEXPECTED_HTML
                else -> null
            }
            val pause = if (state == DownloadManager.STATUS_PAUSED) {
                when (row.getInt(row.getColumnIndexOrThrow(DownloadManager.COLUMN_REASON))) {
                    DownloadManager.PAUSED_QUEUED_FOR_WIFI -> Pause.WIFI
                    DownloadManager.PAUSED_WAITING_FOR_NETWORK -> Pause.NETWORK
                    DownloadManager.PAUSED_WAITING_TO_RETRY -> Pause.RETRY
                    else -> null
                }
            } else null
            DownloadState(state, rejected, pause)
        }
        val rejection = snapshot.rejection ?: return snapshot
        return reject(id, rejection)
    }

    private fun isHtmlBook(name: String) = name.endsWith(".html", true) || name.endsWith(".xhtml", true)

    private fun isUnexpectedHtml(name: String, descriptor: ParcelFileDescriptor): Boolean {
        if (isHtmlBook(name)) return false
        // Some login and error pages arrive as generic binary data. A positional read
        // preserves every byte for the preview or import using this same descriptor.
        val prefix = ByteArray(4096)
        val count = Os.pread(descriptor.fileDescriptor, prefix, 0, prefix.size, 0L)
        return count > 0 && StructuredDocument.isHtmlPrefix(if (count == prefix.size) prefix else prefix.copyOf(count))
    }

    private fun reject(id: Long, rejection: Rejection): DownloadState {
        return synchronized(entries) {
            val key = id.toString()
            val original = entries.getString(key, null)
                ?: return@synchronized DownloadState(DownloadManager.STATUS_FAILED)
            val pending = JSONObject(original)
            if (pending.optString(CLEANUP) == REMOVE_RECORD) {
                return@synchronized DownloadState(DownloadManager.STATUS_FAILED)
            }
            if (pending.optBoolean("cancelled")) return@synchronized DownloadState(CANCELLED)
            pending.put("rejection", rejection.name).put(CLEANUP, KEEP_RECORD)
            val saved = entries.edit().putString(key, pending.toString()).commit()
            if (!saved) entries.edit().putString(key, original).apply()
            DownloadState(DownloadManager.STATUS_FAILED, rejection, needsCleanup = !saved || !finishRemoval(id, pending))
        }
    }

    fun recordImport(id: Long, bookId: String) = synchronized(entries) {
        val key = id.toString()
        val job = entries.getString(key, null)?.let(::JSONObject) ?: return@synchronized
        check(entries.edit().putString(key, job.put("libraryBookId", bookId).toString()).commit()) {
            "无法保存下载入库状态"
        }
    }

    private fun openCopy(id: Long): ParcelFileDescriptor {
        try {
            val descriptor = openFile(manager, id) ?: throw IOException("该下载暂时不可用。")
            missingCopies.remove(id)
            return descriptor
        } catch (error: FileNotFoundException) {
            // ParcelFileDescriptor.open can flatten the errno into a message across Binder.
            // EACCES and temporary provider failures also surface as FileNotFoundException.
            val errno = error.cause as? ErrnoException
            if (errno?.errno == OsConstants.ENOENT ||
                (errno == null && error.message?.contains("failed: ENOENT") == true)) {
                missingCopies.add(id)
            }
            throw error
        }
    }

    fun open(id: Long): ParcelFileDescriptor.AutoCloseInputStream {
        val record = entries.getString(id.toString(), null)?.let(::JSONObject)
        if (record == null || record.optString(CLEANUP) == REMOVE_RECORD ||
            downloadStatus(id, record).status != DownloadManager.STATUS_SUCCESSFUL) {
            throw IOException("该下载已不可用。")
        }
        val descriptor = openCopy(id)
        try {
            if (isUnexpectedHtml(record.getString("name"), descriptor)) {
                reject(id, Rejection.UNEXPECTED_HTML)
                throw IOException("该下载已不可用。")
            }
            return ParcelFileDescriptor.AutoCloseInputStream(descriptor)
        } catch (error: Exception) {
            descriptor.close()
            throw error
        }
    }

    fun copyPreview(id: Long, cache: File): File {
        cleanPreviewCacheOnce(cache)
        val temporary = File.createTempFile(PREVIEW_PREFIX, PREVIEW_SUFFIX, cache)
        try {
            open(id).use { source ->
                temporary.outputStream().use { target ->
                    val buffer = ByteArray(64 * 1024)
                    var total = 0L
                    while (true) {
                        val size = source.read(buffer)
                        if (size < 0) break
                        total += size
                        require(total <= MAX_DOWNLOAD_BYTES) { "文件超过 512 MiB" }
                        target.write(buffer, 0, size)
                    }
                }
            }
            return temporary
        } catch (error: Exception) {
            temporary.delete()
            throw error
        }
    }

    fun cancel(id: Long) = removeTransfer(id, keepCancelledRecord = true)

    fun remove(id: Long) = removeTransfer(id, keepCancelledRecord = false)

    fun removeCompleted(ids: Set<Long>) = synchronized(entries) {
        records().filter { it.id in ids && it.status == DownloadManager.STATUS_SUCCESSFUL }.forEach { remove(it.id) }
    }

    private fun removeTransfer(id: Long, keepCancelledRecord: Boolean): Unit = synchronized(entries) {
        val key = id.toString()
        val original = entries.getString(key, null) ?: return@synchronized
        val pending = JSONObject(original)
        if (pending.optString(CLEANUP) == REMOVE_RECORD) {
            finishRemoval(id, pending)
            return@synchronized
        }
        if (keepCancelledRecord) pending.put("cancelled", true)
        pending.put(CLEANUP, if (keepCancelledRecord) KEEP_RECORD else REMOVE_RECORD)
        if (!entries.edit().putString(key, pending.toString()).commit()) {
            // A failed commit may already have changed the in-process preference state.
            entries.edit().putString(key, original).apply()
            error(if (keepCancelledRecord) "无法保存取消状态" else "无法移除下载记录")
        }
        finishRemoval(id, pending)
    }

    private fun finishRemoval(id: Long, pending: JSONObject): Boolean {
        val cleanup = pending.optString(CLEANUP)
        if (cleanup != KEEP_RECORD && cleanup != REMOVE_RECORD) return true
        // The recorded action survives an interruption and removing an absent system task is harmless.
        if (runCatching { manager.remove(id) }.isFailure) return false
        val key = id.toString()
        val change = entries.edit()
        if (cleanup == REMOVE_RECORD) {
            change.remove(key)
        } else {
            val retained = JSONObject(pending.toString())
            retained.remove(CLEANUP)
            change.putString(key, retained.toString())
        }
        if (change.commit()) {
            missingCopies.remove(id)
            return true
        }
        entries.edit().putString(key, pending.toString()).apply()
        return false
    }

    companion object {
        const val CANCELLED = -1
        private const val KNOWN_DOWNLOADS = "knownDownloadIds"
        private const val CHECK_CONTENT = "checkContent"
        private const val CLEANUP = "cleanupPending"
        private const val KEEP_RECORD = "keep"
        private const val REMOVE_RECORD = "remove"
        private const val MAX_DOWNLOAD_BYTES = 512L * 1024 * 1024
        private const val PREVIEW_PREFIX = "seareader-preview-"
        private const val PREVIEW_SUFFIX = ".book"
        private val cleanedCaches = mutableSetOf<String>()

        @Synchronized
        fun cleanPreviewCacheOnce(cache: File) {
            // Another Activity in this process may still own a preview during rotation.
            if (!cleanedCaches.add(cache.absolutePath)) return
            cache.listFiles().orEmpty().filter {
                it.isFile && it.name.startsWith(PREVIEW_PREFIX) && it.name.endsWith(PREVIEW_SUFFIX)
            }.forEach { it.delete() }
        }
    }
}
