package com.matthewdailytools.seareader

import android.app.Activity
import android.app.AlertDialog
import android.content.ComponentName
import android.content.pm.PackageManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.View
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import org.json.JSONObject
import java.io.IOException
import java.text.NumberFormat
import java.util.concurrent.Executors
import java.util.concurrent.Future
import kotlin.math.roundToInt

// The app disables backup. Retain just a digest when the OS cannot remove a rejected
// encrypted session. Keep it in memory too if preferences are temporarily unavailable.
private class RejectedCloudSessions(private val context: Context) {
    private val preferences get() = context.getSharedPreferences("reading", Context.MODE_PRIVATE)

    fun contains(session: CloudSession): Boolean = synchronized(blocked) {
        val digest = sha256OfCloudString(session.token)
        digest in blocked || preferences.getString(KEY, null) == digest
    }

    fun remember(session: CloudSession) {
        val digest = sha256OfCloudString(session.token)
        synchronized(blocked) {
            blocked.add(digest)
            runCatching { preferences.edit().putString(KEY, digest).commit() }
        }
    }

    fun forget(session: CloudSession) {
        val digest = sha256OfCloudString(session.token)
        synchronized(blocked) {
            blocked.remove(digest)
            runCatching {
                if (preferences.getString(KEY, null) == digest) preferences.edit().remove(KEY).commit()
            }
        }
    }

    private companion object {
        const val KEY = "cloud_rejected_session_sha256"
        val blocked = mutableSetOf<String>()
    }
}

// Retain only data, never the old Activity, dialogs or credentials. This snapshot
// is in-memory navigation state and is not serialized into saved instance state.
internal class CloudShelfReturn(
    val books: List<CloudShelfBook>, val bookId: String, val first: Int, val top: Int,
    private val sessionDigest: String,
) {
    fun matches(session: CloudSession) = sessionDigest == sha256OfCloudString(session.token)
}

internal class CloudAccountPanel(
    private val activity: Activity,
    private val library: Library,
    private val api: CloudApiClient = CloudApiClient(),
    private val storageContext: Context = activity.applicationContext,
    private val launchBrowser: (Intent) -> Unit = activity::startActivity,
    private val openBook: ((Book, CloudShelfReturn, (Boolean) -> Unit) -> Boolean)? = null,
    private val integratedEnabled: Boolean = false,
    private val libraryChanged: () -> Unit,
) {
    private val sessionStore = CloudSessionStore(storageContext)
    private val rejectedSessions = RejectedCloudSessions(storageContext)
    private val sync = CloudLibrarySync(storageContext, library, api)
    private val worker = Executors.newSingleThreadExecutor()
    private val handler = Handler(Looper.getMainLooper())
    private val poll = Runnable { pollWorkOs() }
    private val expiry = Runnable { checkWorkOsExpiry() }
    private var dialog: AlertDialog? = null
    private var body: LinearLayout? = null
    private var pendingFocus: Int? = null
    private var session: CloudSession? = null
    private var recoverySession: Recovery? = null
    private var flow: CloudWorkOsFlow? = null
    private var launchOnResume = false
    private class BrowserRequest(val authorization: CloudWorkOsFlow, val choose: Boolean)
    private var pendingReopen: BrowserRequest? = null
    private var task: Future<*>? = null
    private var lastSync: CloudSyncResult? = null
    private var reviews = CloudReviews()
    private var foreground = true
    private var busy = false
    private var browserDialog: AlertDialog? = null
    private var waitingForBrowser = false
    private var generation = 0L
    private var status = R.string.cloud_loading

    internal data class IntegratedShelf(val account: CloudSession, val books: List<CloudShelfBook>,
                                        val originals: CloudLocalOriginals, val lastSyncAt: Long? = null,
                                        val needsRetry: Boolean = false, val attentionIds: Set<String> = emptySet(),
                                        val pendingCount: Int = 0)

    var integratedShelf: IntegratedShelf? = null
        private set
    private var shelfRequest = 0L
    private var shelfLoading = false
    var integratedTransferId: String? = null
        private set
    val integratedBusy: Boolean get() = shelfLoading || busy
    private val syncPreferences = storageContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
    var queueChanged: (() -> Unit)? = null
    var queueNeedsRetry = false
        private set
    init { sync.tasksChanged = { handler.post { queueChanged?.invoke() } } }
    val queueAccount: CloudSession? get() = runCatching { sessionStore.load() }.getOrNull()?.takeUnless(rejectedSessions::contains)
    fun queueTasks(): List<CloudSyncTask> = queueAccount?.let(sync::tasks).orEmpty()
    fun backupConsent(): Boolean? = queueAccount?.let { runCatching { sync.backupEnabled(it) }.getOrNull() }

    fun setBackupConsent(enabled: Boolean) {
        val current = queueAccount ?: return
        if (worker.isShutdown) return
        worker.execute {
            val result = runCatching { sync.setBackupEnabled(current, enabled) }
            handler.post {
                if (activity.isDestroyed || activity.isFinishing || queueAccount?.token != current.token) return@post
                queueChanged?.invoke()
                if (result.isSuccess && enabled) requestSynchronization()
                else if (result.isFailure) android.widget.Toast.makeText(activity,
                    R.string.cloud_sync_failed_summary, android.widget.Toast.LENGTH_LONG).show()
            }
        }
    }

    private val queuedSync = Runnable { requestSynchronization() }

    fun requestSynchronization() {
        handler.removeCallbacks(queuedSync)
        if (worker.isShutdown || activity.isFinishing || activity.isDestroyed || queueAccount == null) return
        if (integratedBusy) handler.postDelayed(queuedSync, 300)
        else refreshIntegratedShelf(forceSync = true)
    }

    fun loadHistory(book: CloudOriginal, complete: (Result<List<JSONObject>?>) -> Unit) {
        val current = queueAccount ?: return complete(Result.failure(CloudApiFailure("unauthenticated", 401)))
        if (worker.isShutdown) return complete(Result.failure(CloudApiFailure("retry")))
        worker.execute {
            val result = runCatching { sync.conflictHistory(current, book) }
            handler.post {
                if (!activity.isDestroyed && !activity.isFinishing) {
                    complete(if (queueAccount?.token == current.token) result else Result.failure(CloudApiFailure("session_changed", 409)))
                }
            }
        }
    }

    fun restoreHistory(choice: CloudHistoryRestore, complete: (Result<CloudSyncResult>) -> Unit) {
        val current = queueAccount ?: return complete(Result.failure(CloudApiFailure("unauthenticated", 401)))
        if (worker.isShutdown) return complete(Result.failure(CloudApiFailure("retry")))
        worker.execute {
            val result = runCatching { sync.synchronize(current, history = choice) }
            handler.post {
                if (activity.isDestroyed || activity.isFinishing) return@post
                if (queueAccount?.token != current.token) {
                    complete(Result.failure(CloudApiFailure("session_changed", 409)))
                    return@post
                }
                queueChanged?.invoke()
                if (result.isSuccess) {
                    libraryChanged()
                    refreshIntegratedShelf()
                }
                complete(result)
            }
        }
    }

    private var automaticSyncEnabled: Boolean
        get() = syncPreferences.getBoolean("cloudAutomaticReadingSync", true)
        set(value) { syncPreferences.edit().putBoolean("cloudAutomaticReadingSync", value).apply() }

    fun refreshIntegratedShelf(syncMetadata: Boolean = false, forceSync: Boolean = false) {
        if (!integratedEnabled || shelfLoading || worker.isShutdown || busy) return
        val request = ++shelfRequest
        val synchronize = forceSync || (syncMetadata && automaticSyncEnabled)
        val previousShelf = integratedShelf
        shelfLoading = true
        if (synchronize) queueNeedsRetry = false
        queueChanged?.invoke()
        worker.execute {
            val result = runCatching {
                val saved = sessionStore.load()?.takeUnless(rejectedSessions::contains) ?: return@runCatching null
                var result: CloudSyncResult? = null
                var needsRetry = false
                val prior = previousShelf?.takeIf { it.account.token == saved.token }
                val rows = try {
                    if (synchronize) {
                        if (forceSync) sync.retryBackupFailures(saved)
                        result = sync.synchronize(saved)
                        val shelf = sync.cachedShelf(saved) ?: sync.shelf(saved)
                        if (sync.backupOriginals(saved, shelf)) sync.shelf(saved) else shelf
                    } else sync.shelf(saved)
                } catch (failure: IOException) {
                    if (failure is CloudApiFailure && (failure.status == 401 || failure.code == "session_changed")) throw failure
                    needsRetry = true
                    sync.cachedShelf(saved) ?: prior?.books ?: throw failure
                }
                val originals = sync.localOriginals(saved, rows.mapTo(mutableSetOf()) { it.book.id })
                val conflicts = rows.filter { it.hasConflict }.mapTo(mutableSetOf()) { it.book.id }
                if (result != null) conflicts.addAll(result.bookmarkReviews.map { it.bookId })
                else prior?.attentionIds?.let(conflicts::addAll)
                if (sessionStore.load()?.token == saved.token) {
                    IntegratedShelf(saved, rows, originals,
                        if (result != null) System.currentTimeMillis() else prior?.lastSyncAt,
                        needsRetry, conflicts, result?.pending ?: prior?.pendingCount ?: 0) to (result?.received ?: 0)
                } else null
            }
            handler.post {
                if (request != shelfRequest || activity.isDestroyed || activity.isFinishing) return@post
                shelfLoading = false
                val next = result.getOrNull()?.first
                queueNeedsRetry = result.isFailure || next?.needsRetry == true
                queueChanged?.invoke()
                val previous = integratedShelf
                val changed = next != previous
                if (changed || (result.getOrNull()?.second ?: 0) > 0) {
                    integratedShelf = next
                    queueChanged?.invoke()
                    libraryChanged()
                }
            }
        }
    }

    private fun clearIntegratedShelf() {
        queueNeedsRetry = false
        sync.clearTasks()
        shelfRequest++
        shelfLoading = false
        integratedTransferId = null
        if (integratedShelf != null) {
            integratedShelf = null
            libraryChanged()
        }
    }

    fun transferIntegratedOriginal(item: CloudShelfBook, evict: Boolean = false,
                                   onDownloaded: ((Book) -> Unit)? = null) {
        val snapshot = integratedShelf ?: return
        val current = snapshot.account
        if (item !in snapshot.books || shelfLoading || busy) return
        val action = originalAction(item.book, snapshot.originals) ?: return
        if (evict != (action == OriginalAction.REMOVE)) return
        if (!evict && action == OriginalAction.DOWNLOAD && onDownloaded != null) {
            shelfLoading = true
            integratedTransferId = item.book.id
            val request = ++shelfRequest
            queueChanged?.invoke()
            libraryChanged()
            worker.execute {
                val result = runCatching { sync.transferOriginal(current, item.book) }
                handler.post {
                    if (request != shelfRequest || activity.isDestroyed || activity.isFinishing) return@post
                    shelfLoading = false
                    integratedTransferId = null
                    if (result.isSuccess && integratedShelf == snapshot) {
                        integratedShelf = snapshot.copy(originals = snapshot.originals.copy(
                            available = snapshot.originals.available + item.book.id,
                            damaged = snapshot.originals.damaged - item.book.id))
                    }
                    if (result.isFailure && integratedShelf == snapshot) integratedShelf = snapshot.copy(needsRetry = true)
                    queueChanged?.invoke()
                    libraryChanged()
                    refreshIntegratedShelf()
                    if (result.isSuccess && queueAccount?.token == current.token) {
                        library.books().firstOrNull { it.cloudId == item.book.id && library.file(it).isFile }?.let(onDownloaded)
                    }
                }
            }
            return
        }
        val title = if (evict) R.string.cloud_evict_local else action.button
        val prompt = if (evict) R.string.cloud_evict_confirmation else action.prompt
        AlertDialog.Builder(activity).setTitle(title)
            .setMessage(activity.getString(prompt, item.book.title, current.identity.email))
            .setNegativeButton(R.string.cancel, null)
            .setPositiveButton(title) { _, _ ->
                val confirmed = integratedShelf
                if (confirmed == null || confirmed.account.token != current.token || shelfLoading || busy ||
                    confirmed.books.firstOrNull { it.book.id == item.book.id }?.book != item.book ||
                    originalAction(item.book, confirmed.originals) != action) {
                    android.widget.Toast.makeText(activity, R.string.cloud_original_changed, android.widget.Toast.LENGTH_LONG).show()
                    return@setPositiveButton
                }
                shelfLoading = true
                integratedTransferId = item.book.id
                val request = ++shelfRequest
                val cancelled = java.util.concurrent.atomic.AtomicBoolean(false)
                val progress = android.widget.ProgressBar(activity, null, android.R.attr.progressBarStyleHorizontal).apply {
                    max = 100
                    isIndeterminate = true
                }
                val feedback = text(activity.getString(R.string.cloud_transfer_running))
                val progressDialog = AlertDialog.Builder(activity)
                    .setTitle(title)
                    .setView(LinearLayout(activity).apply {
                        orientation = LinearLayout.VERTICAL
                        val pad = (24 * resources.displayMetrics.density).roundToInt()
                        setPadding(pad, pad, pad, pad)
                        addView(feedback)
                        addView(progress)
                    })
                    .setCancelable(false)
                    .setNegativeButton(R.string.cancel, null)
                    .show()
                progressDialog.getButton(AlertDialog.BUTTON_NEGATIVE).setOnClickListener {
                    cancelled.set(true)
                    it.isEnabled = false
                }
                worker.execute {
                    var lastPercent = -1
                    val result = runCatching {
                        if (sessionStore.load()?.token != current.token || rejectedSessions.contains(current)) {
                            throw CloudApiFailure("session_changed")
                        }
                        if (evict) {
                            if (cancelled.get()) throw java.io.InterruptedIOException()
                            sync.evictLocalOriginal(current, item.book)
                        } else {
                            sync.transferOriginal(current, item.book) { received, expected ->
                                if (cancelled.get()) throw java.io.InterruptedIOException()
                                val percent = (received * 100 / expected.coerceAtLeast(1)).toInt()
                                if (lastPercent != percent) {
                                    lastPercent = percent
                                    handler.post {
                                        if (progressDialog.isShowing) {
                                            progress.isIndeterminate = false
                                            progress.progress = percent.coerceIn(0, 100)
                                            feedback.text = android.text.format.Formatter.formatFileSize(activity, received)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    handler.post {
                        progressDialog.dismissAttached()
                        if (request != shelfRequest || activity.isDestroyed || activity.isFinishing) return@post
                        shelfLoading = false
                        integratedTransferId = null
                        if (result.isSuccess && integratedShelf == confirmed) {
                            val available = if (evict) confirmed.originals.available - item.book.id
                                else confirmed.originals.available + item.book.id
                            integratedShelf = confirmed.copy(originals = confirmed.originals.copy(
                                available = available, damaged = confirmed.originals.damaged - item.book.id))
                        }
                        android.widget.Toast.makeText(activity, if (result.isSuccess)
                            R.string.cloud_transfer_complete else R.string.cloud_original_changed,
                            android.widget.Toast.LENGTH_LONG).show()
                        libraryChanged()
                        refreshIntegratedShelf()
                        if (result.isSuccess && !cancelled.get() && onDownloaded != null) {
                            library.books().firstOrNull { it.cloudId == item.book.id && library.file(it).isFile }
                                ?.let(onDownloaded)
                        }
                    }
                }
            }.show()
    }

    private var canOpenBooks = true

    fun show() = show(null)

    fun protectReadingBook(id: String?) { sync.protectedReadingBookID = id }

    fun showFromReader() = show(null, allowBookOpening = false)

    fun show(returning: CloudShelfReturn?, allowBookOpening: Boolean = true) {
        if (dialog?.isShowing == true) return
        canOpenBooks = allowBookOpening
        status = R.string.cloud_loading
        session = null
        recoverySession = null
        lastSync = null
        reviews = CloudReviews()
        val content = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            val padding = (24 * resources.displayMetrics.density).roundToInt()
            setPadding(padding, padding / 2, padding, padding / 2)
        }
        body = content
        val current = AlertDialog.Builder(activity)
            .setTitle(R.string.cloud_sync)
            .setView(ScrollView(activity).apply { addView(content) })
            .setNegativeButton(R.string.close, null)
            .create()
        dialog = current
        current.setOnDismissListener { if (dialog === current) dismissPanel() }
        current.show()
        if (returning == null) {
            runTask(::loadAccount, accepted = ::showAccount)
            return
        }
        // Never fetch a new shelf or display a former account after a configuration change.
        runTask({
            val saved = sessionStore.load()?.takeIf(returning::matches) ?: return@runTask null
            val account = readAccount(saved)
            val originals = sync.localOriginals(saved, returning.books.mapTo(mutableSetOf()) { it.book.id })
            if (sessionStore.load()?.token == saved.token) Triple(saved, account, originals) else null
        }, rejected = { current.dismissAttached() }) { result ->
            if (result == null) {
                current.dismissAttached()
                return@runTask
            }
            val (saved, account, originals) = result
            showAccount(account)
            presentShelf(saved, returning.books, originals, returning = returning)
        }
    }

    fun resume() {
        foreground = true
        if (checkWorkOsExpiry()) return
        if (launchOnResume) {
            launchOnResume = false
            flow?.let { openWorkOsBrowser(it) }
            return
        }
        if (flow != null && waitingForBrowser && browserDialog == null) {
            waitingForBrowser = false
            schedulePoll(0)
        }
    }

    fun pause() {
        foreground = false
        handler.removeCallbacks(poll)
        handler.removeCallbacks(expiry)
        if (pendingReopen != null) {
            pendingReopen = null
            setStatus(R.string.cloud_complete_in_browser)
        }
        if (flow != null && status != R.string.cloud_browser_unavailable) waitingForBrowser = true
    }

    // Android can detach a window during Activity teardown before Dialog.isShowing changes.
    // Always invalidate callbacks and clear session state, even when the window is already gone.
    private fun AlertDialog?.dismissAttached() {
        if (this?.window?.peekDecorView()?.isAttachedToWindow == true) dismiss()
    }

    fun close() {
        handler.removeCallbacks(queuedSync)
        queueChanged = null
        worker.shutdown()
        dialog.dismissAttached()
        dismissPanel()
    }

    private fun dismissPanel() {
        cancelTask()
        originalDialog.dismissAttached()
        originalDialog = null
        bookmarkDialog.dismissAttached()
        bookmarkDialog = null
        accountDialog.dismissAttached()
        accountDialog = null
        dialog = null
        body = null
        pendingFocus = null
        session = null
        recoverySession = null
        lastSync = null
        reviews = CloudReviews()
        refreshIntegratedShelf(syncMetadata = true)
    }

    private fun startWorkOs() {
        status = R.string.cloud_loading
        runTask(::loadAccount) { account ->
            if (account.first != null) showAccount(account) else startBrowserAuthorization()
        }
    }

    private fun startBrowserAuthorization() {
        status = R.string.cloud_opening_browser
        val language = activity.resources.configuration.locales[0].language
        val locale = when (language) {
            "ja" -> "ja"
            "zh" -> "zh-Hans"
            else -> "en"
        }
        val name = cloudTextLimit(Build.MODEL.replace(Regex("[\\p{Cc}\\p{Cf}]"), "").trim(), 60).ifEmpty { "Android" }
        runTask({ api.startWorkOs(locale, name) }) { started ->
            flow = started
            if (foreground) {
                openWorkOsBrowser(started)
            } else {
                launchOnResume = true
                render()
            }
        }
    }

    // Browser launch can fail without any pause/resume or redemption poll. Keep a
    // separate deadline, but let a redemption already accepted by the server win.
    private fun checkWorkOsExpiry(): Boolean {
        handler.removeCallbacks(expiry)
        val current = flow ?: return false
        if (busy) return false
        val remaining = api.remainingWorkOsMillis(current)
        if (remaining <= 0) {
            stopWorkOs(R.string.cloud_flow_expired)
            return true
        }
        if (foreground) handler.postDelayed(expiry, remaining)
        return false
    }

    private fun openWorkOsBrowser(current: CloudWorkOsFlow, choose: Boolean = false) {
        if (current !== flow || dialog?.isShowing != true || activity.isFinishing) return
        // The enabled Reopen button can be tapped while the foreground poll is
        // redeeming the flow. Never interrupt a possibly successful redemption.
        if (busy) {
            if (foreground && pendingReopen == null) {
                pendingReopen = BrowserRequest(current, choose)
                setStatus(R.string.cloud_opening_browser)
            }
            return
        }
        if (checkWorkOsExpiry()) return
        handler.removeCallbacks(poll)
        waitingForBrowser = true
        status = R.string.cloud_complete_in_browser
        render()
        try {
            val view = Intent(Intent.ACTION_VIEW, Uri.parse(current.browserUrl))
                .addCategory(Intent.CATEGORY_BROWSABLE)
            if (choose && showBrowserChoices(current, view)) return
            launchBrowser(if (choose) Intent.createChooser(view, activity.getString(R.string.cloud_choose_browser)) else view)
            return
        } catch (_: android.content.ActivityNotFoundException) {
            // The reader can choose a browser and try this same authorization again.
        } catch (_: SecurityException) {
        }
        waitingForBrowser = false
        setStatus(R.string.cloud_browser_unavailable)
    }

    // A generic HTTPS chooser can immediately open the default browser on Android 15.
    // Discover generic handlers without passing the authorization URI to the query.
    @Suppress("DEPRECATION")
    private fun showBrowserChoices(current: CloudWorkOsFlow, view: Intent): Boolean {
        val manager = activity.packageManager
        val probe = Intent(Intent.ACTION_VIEW, Uri.parse("https://example.invalid/"))
            .addCategory(Intent.CATEGORY_BROWSABLE)
        val flags = PackageManager.MATCH_ALL or PackageManager.MATCH_DEFAULT_ONLY or PackageManager.GET_RESOLVED_FILTER
        val browsers = manager.queryIntentActivities(probe, flags).filter {
            it.activityInfo.exported && it.activityInfo.packageName != activity.packageName &&
                it.filter?.countDataAuthorities() == 0
        }.distinctBy { it.activityInfo.packageName }
        if (browsers.size < 2) return false
        val labels = browsers.map {
            val name = it.loadLabel(manager).toString().lineSequence().first().take(60)
            "$name\n${it.activityInfo.packageName}"
        }.toTypedArray()
        browserDialog = AlertDialog.Builder(activity)
            .setTitle(R.string.cloud_choose_browser)
            .setItems(labels) { _, index ->
                browserDialog = null
                if (current !== flow || !foreground || checkWorkOsExpiry()) return@setItems
                val target = browsers[index].activityInfo
                try {
                    launchBrowser(Intent(view).setComponent(ComponentName(target.packageName, target.name)))
                    return@setItems
                } catch (_: android.content.ActivityNotFoundException) {
                } catch (_: SecurityException) {
                }
                waitingForBrowser = false
                setStatus(R.string.cloud_browser_unavailable)
            }
            .setNegativeButton(android.R.string.cancel) { d, _ -> d.cancel() }
            .setOnCancelListener {
                browserDialog = null
                if (current === flow && foreground && !checkWorkOsExpiry()) {
                    waitingForBrowser = false
                    schedulePoll(0)
                }
            }.show()
        return true
    }

    private fun stopWorkOs(message: Int) {
        cancelTask()
        status = message
        render()
    }

    private fun schedulePoll(delay: Long) {
        if (flow != null && foreground && !waitingForBrowser && dialog?.isShowing == true) {
            handler.removeCallbacks(poll)
            handler.postDelayed(poll, delay)
        }
    }

    private fun pollWorkOs() {
        val current = flow ?: return
        if (busy || !foreground || waitingForBrowser) return
        fun stillPending(message: Int, delay: Long) {
            if (checkWorkOsExpiry()) return
            val reopen = pendingReopen
            pendingReopen = null
            if (reopen != null && reopen.authorization === current && foreground) {
                openWorkOsBrowser(current, reopen.choose)
            } else {
                setStatus(message)
                schedulePoll(delay)
            }
        }
        runTask({ api.redeemWorkOs(current) }, updateControls = false, stale = { returned ->
            if (returned != null) runCatching { api.signOut(returned) }
        }, rejected = { error ->
            when {
                error is CloudApiFailure && error.status == 410 -> stopWorkOs(R.string.cloud_flow_expired)
                error is java.io.IOException && (error !is CloudApiFailure || error.status == 429 ||
                    (error.status ?: 0) >= 500) -> {
                    stillPending(R.string.cloud_workos_retrying, 5000)
                }
                else -> stopWorkOs(R.string.cloud_operation_failed)
            }
        }) { returned ->
            if (returned == null) {
                stillPending(R.string.cloud_complete_in_browser, 2300)
            } else {
                handler.removeCallbacks(expiry)
                pendingReopen = null
                flow = null
                waitingForBrowser = false
                runTask({
                    try {
                        sessionStore.save(returned)
                    } catch (failure: Exception) {
                        runCatching { api.signOut(returned) }
                        throw failure
                    }
                    readAccount(returned)
                }, accepted = ::showAccount)
            }
        }
    }

    // A saved credential can still be removed when its sync journal cannot be opened.
    private data class Recovery(val saved: CloudSession, val rejected: Boolean)
    private class RecoveryRequired(val recovery: Recovery, cause: Exception? = null) : IOException(cause)

    private fun loadAccount() = readAccount(sessionStore.load())

    private fun readAccount(saved: CloudSession?): Pair<CloudSession?, CloudReviews> {
        if (saved == null) return null to CloudReviews()
        if (rejectedSessions.contains(saved)) throw RecoveryRequired(Recovery(saved, rejected = true))
        return try {
            saved to sync.savedReviews(saved)
        } catch (failure: Exception) {
            throw RecoveryRequired(Recovery(saved, rejected = false), failure)
        }
    }

    private fun showAccount(account: Pair<CloudSession?, CloudReviews>) {
        recoverySession = null
        if (integratedShelf?.account?.token != account.first?.token) clearIntegratedShelf()
        session = account.first
        reviews = account.second
        status = 0
        render()
    }

    private fun syncNow(current: CloudSession, conflict: CloudProgressConflict? = null, useCandidate: Boolean = false,
                        bookmark: CloudBookmarkResolution? = null) {
        status = R.string.cloud_sync_running
        runTask({ sync.synchronize(current, conflict, useCandidate, bookmark) },
            refreshLibrary = { it.isFailure || it.getOrThrow().received > 0 }) { result ->
            lastSync = result
            reviews = CloudReviews(result.conflicts, result.bookmarkReviews)
            status = when {
                result.progressReviewChanged -> R.string.cloud_progress_review_changed
                result.bookmarkReviewChanged -> R.string.cloud_bookmark_review_changed
                else -> 0
            }
            render()
        }
    }

    private fun reviewTitles(books: Map<String, String>): Map<String, String> {
        val labels = books.mapValues { (id, title) -> "${id.substringBefore(':').uppercase()} · $title" }
        val counts = labels.values.groupingBy { it }.eachCount()
        return labels.mapValues { (id, label) ->
            if (counts.getValue(label) == 1) label else "$label · ${id.substringAfter(':').take(8)}"
        }
    }

    private fun showConflicts(current: CloudSession, candidates: List<CloudProgressConflict>) {
        val openedGeneration = generation
        val percentFormat = NumberFormat.getPercentInstance(activity.resources.configuration.locales[0]).apply {
            maximumFractionDigits = 1
        }
        fun position(anchor: CloudReadingAnchor, percent: Double?): String =
            describe(anchor) + (percent?.let { " · " + percentFormat.format(it / 100) } ?: "")
        val titles = reviewTitles(candidates.associate { it.bookId to it.title })
        val labels = candidates.map {
            activity.getString(R.string.cloud_conflict_for_device, titles.getValue(it.bookId), it.device,
                position(it.candidate, it.candidatePercent))
        }
        fun active(row: CloudProgressConflict) = generation == openedGeneration && session == current &&
            dialog?.isShowing == true && !busy && row in reviews.positions
        fun confirm(row: CloudProgressConflict, anchor: CloudReadingAnchor?) {
            val message = buildString {
                append(titles.getValue(row.bookId)).append("\n\n")
                if (row.local != null) {
                    append(if (anchor == null) activity.getString(R.string.cloud_local_position_unavailable)
                        else activity.getString(R.string.cloud_local_position, describe(anchor)))
                    append("\n\n")
                }
                append(activity.getString(R.string.cloud_conflict_positions, position(row.current, row.currentPercent),
                    row.device, position(row.candidate, row.candidatePercent)))
                append("\n\n").append(activity.getString(R.string.cloud_conflict_scope, row.candidateIds.size))
            }
            AlertDialog.Builder(activity).setTitle(R.string.cloud_conflicts).setMessage(message)
                .setNegativeButton(R.string.cancel, null)
                .setNeutralButton(R.string.cloud_keep_position) { _, _ -> if (active(row)) syncNow(current, row, false) }
                .setPositiveButton(R.string.cloud_use_candidate) { _, _ -> if (active(row)) syncNow(current, row, true) }
                .show()
        }
        AlertDialog.Builder(activity).setTitle(R.string.cloud_conflicts)
            .setAdapter(ArrayAdapter(activity, R.layout.cloud_progress_row, labels)) { _, index ->
                val row = candidates[index]
                if (!active(row)) return@setAdapter
                if (row.local == null) return@setAdapter confirm(row, null)
                val previousStatus = status
                status = R.string.cloud_loading
                runTask({ sync.localReviewAnchor(row) }) { local ->
                    status = previousStatus
                    render()
                    if (active(row)) confirm(row, local)
                }
            }.setNegativeButton(R.string.close, null).show()
    }

    private fun showBookmarkReviews(current: CloudSession, reviews: List<CloudBookmarkReview>) {
        val openedGeneration = generation
        val titles = reviewTitles(reviews.associate { it.bookId to it.title })
        val labels = reviews.map {
            activity.getString(R.string.cloud_bookmark_review_item, titles.getValue(it.bookId), describe(it.anchor))
        }
        AlertDialog.Builder(activity).setTitle(R.string.cloud_bookmark_conflicts)
            .setAdapter(ArrayAdapter(activity, R.layout.cloud_progress_row, labels)) { _, index ->
                val review = reviews[index]
                fun label(value: String?, missing: Int) = when {
                    value == null -> activity.getString(missing)
                    value.isBlank() -> activity.getString(R.string.cloud_bookmark_untitled)
                    else -> value
                }
                val local = label(review.local?.bookmarkLabel, R.string.cloud_bookmark_deleted)
                val cloud = label(review.cloud?.label, if (review.cloudWasDeleted) R.string.cloud_bookmark_deleted
                    else R.string.cloud_bookmark_absent)
                val detail = AlertDialog.Builder(activity).setTitle(R.string.cloud_bookmark_conflicts)
                    .setMessage(labels[index] + "\n\n" + activity.getString(R.string.cloud_bookmark_versions, local, cloud))
                    .setNegativeButton(R.string.cancel, null)
                fun choose(keepCloud: Boolean) {
                    if (generation == openedGeneration && session == current && dialog?.isShowing == true &&
                        !busy && review in this@CloudAccountPanel.reviews.bookmarks) {
                        syncNow(current, bookmark = CloudBookmarkResolution(review, keepCloud))
                    }
                }
                if (review.canKeepCloud) {
                    val action = if (review.cloudWasDeleted) R.string.cloud_bookmark_accept_delete
                        else R.string.cloud_bookmark_keep_cloud
                    detail.setPositiveButton(action) { _, _ -> choose(true) }
                }
                if (review.canKeepLocal) {
                    val action = when {
                        review.local == null -> R.string.cloud_bookmark_delete_remote
                        review.cloud == null -> R.string.cloud_bookmark_upload_local
                        else -> R.string.cloud_bookmark_keep_local
                    }
                    detail.setNeutralButton(action) { _, _ -> choose(false) }
                }
                detail.show()
            }.setNegativeButton(R.string.close, null).show()
    }

    private fun describe(anchor: CloudReadingAnchor) = when (anchor) {
        is CloudReadingAnchor.Txt -> activity.getString(R.string.cloud_text_offset, anchor.offset)
        is CloudReadingAnchor.Chapter -> activity.getString(R.string.cloud_chapter_offset, anchor.chapter + 1, anchor.offset)
        is CloudReadingAnchor.Pdf -> activity.getString(R.string.cloud_page_position, anchor.page)
    }

    private fun showShelf(current: CloudSession, transferredId: String? = null, downloaded: Boolean = false) {
        if (transferredId == null) status = R.string.cloud_loading
        // Always renew revisions before offering a new action on a transferred file.
        runTask({
            val rows = sync.shelf(current)
            rows to sync.localOriginals(current, rows.mapTo(mutableSetOf()) { it.book.id })
        }) { (books, originals) ->
            if (transferredId == null) status = 0
            render()
            presentShelf(current, books, originals, transferredId, downloaded)
        }
    }

    private fun presentShelf(current: CloudSession, books: List<CloudShelfBook>, originals: CloudLocalOriginals,
                             transferredId: String? = null, downloaded: Boolean = false,
                             returning: CloudShelfReturn? = null) {
        val shelf = AlertDialog.Builder(activity).setTitle(R.string.cloud_shelf)
            .setNegativeButton(R.string.close, null)
        if (books.isEmpty()) {
            showAccountDialog(shelf.setMessage(R.string.cloud_shelf_empty))
            return
        }
        val titles = reviewTitles(books.associate { it.book.id to it.book.title })
        val percent = NumberFormat.getPercentInstance(activity.resources.configuration.locales[0]).apply {
            maximumFractionDigits = 1
        }
        val labels = books.map { item ->
            buildString {
                append(titles.getValue(item.book.id))
                item.book.author?.takeIf { it.isNotBlank() }?.let { append("\n").append(it) }
                item.position?.let { anchor ->
                    append("\n").append(describe(anchor))
                    item.percent?.let { append(" · ").append(percent.format(it / 100)) }
                }
                append("\n").append(activity.getString(if (item.book.original)
                    R.string.cloud_shelf_original else R.string.cloud_shelf_waiting))
                if (item.bookmarks.isNotEmpty()) {
                    append(" · ").append(activity.getString(R.string.cloud_shelf_bookmarks, item.bookmarks.size))
                }
                if (item.book.id in originals.damaged) append("\n").append(activity.getString(R.string.cloud_local_damaged))
                if (item.book.id == transferredId) append("\n").append(activity.getString(status))
            }
        }
        fun showMarks(index: Int) {
            val selected = books[index]
            if (selected.bookmarks.isEmpty() || current != session || busy || accountDialog?.isShowing != true) return
            val entries = selected.bookmarks.map { mark ->
                mark.label.ifBlank { activity.getString(R.string.cloud_bookmark_untitled) } + "\n" + describe(mark.anchor)
            }
            val details = AlertDialog.Builder(activity).setTitle(titles.getValue(selected.book.id))
                .setAdapter(ArrayAdapter(activity, android.R.layout.simple_list_item_1, entries), null)
                .setNegativeButton(R.string.close, null).show()
            bookmarkDialog = details
            details.setOnDismissListener { if (bookmarkDialog === details) bookmarkDialog = null }
        }

        val adapter = object : ArrayAdapter<String>(activity, android.R.layout.simple_list_item_1, labels) {
            override fun getView(position: Int, convertView: View?, parent: android.view.ViewGroup): View {
                val row = convertView as? LinearLayout ?: LinearLayout(context).apply {
                    orientation = LinearLayout.VERTICAL
                    val inset = (20 * resources.displayMetrics.density).roundToInt()
                    setPaddingRelative(inset, inset / 3, inset, inset / 3)
                    addView(text("").apply { textSize = 17f })
                    addView(Button(context).apply { setText(R.string.open_downloaded_book); setAllCaps(false) })
                    addView(Button(context).apply { setAllCaps(false) })
                }
                val item = books[position]
                (row.getChildAt(0) as TextView).apply {
                    text = labels[position]
                    setOnClickListener { showMarks(position) }
                    isClickable = item.bookmarks.isNotEmpty()
                    isFocusable = isClickable
                }
                val id = item.book.id
                val title = titles.getValue(id)
                (row.getChildAt(1) as Button).apply {
                    visibility = if (canOpenBooks && openBook != null && id in originals.available) View.VISIBLE else View.GONE
                    contentDescription = "$text · $title"
                    setOnClickListener { readLocal(current, books, id, this) }
                }
                val action = originalAction(item.book, originals)
                (row.getChildAt(2) as Button).apply {
                    visibility = if (action == null) View.GONE else View.VISIBLE
                    if (action != null) {
                        setText(action.button)
                        contentDescription = "$text · $title"
                        setOnClickListener {
                            val owner = accountDialog ?: return@setOnClickListener
                            confirmOriginal(current, item.book, title, action, owner)
                        }
                    } else setOnClickListener(null)
                }
                return row
            }
        }
        val list = showAccountDialog(shelf.setAdapter(adapter, null))
        list.listView.setItemsCanFocus(true)
        val index = books.indexOfFirst { it.book.id == (returning?.bookId ?: transferredId) }
        if (index >= 0) with(list.listView) {
            setSelectionFromTop(returning?.first ?: index, returning?.top ?: 0)
            post {
                if (accountDialog !== list || !list.isShowing) return@post
                // A narrower window can show fewer rows than the previous layout.
                if (returning != null && index !in firstVisiblePosition..lastVisiblePosition) {
                    setSelectionFromTop(index, 0)
                }
                val row = getChildAt(index - firstVisiblePosition) as? LinearLayout ?: return@post
                val target = row.getChildAt(if ((returning != null || downloaded) && canOpenBooks && openBook != null) 1 else 2)
                if (target.isShown) {
                    target.requestFocus()
                    target.performAccessibilityAction(AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS, null)
                }
            }
        }
    }

    private fun readLocal(current: CloudSession, books: List<CloudShelfBook>, bookId: String, button: Button) {
        if (!canOpenBooks) return
        val open = openBook ?: return
        val parent = dialog ?: return
        val shelf = accountDialog ?: return
        if (busy || session != current || !shelf.isShowing) return
        runTask({ sync.localShelfBook(current, bookId) }, updateControls = false, rejected = {
            shelf.dismissAttached()
            showError(it)
        }) { book ->
            if (!shelf.isShowing || accountDialog !== shelf || current != session) return@runTask
            val owner = generation
            val returning = with(shelf.listView) {
                CloudShelfReturn(books, bookId, firstVisiblePosition, (getChildAt(0)?.top ?: listPaddingTop) - listPaddingTop,
                    sha256OfCloudString(current.token))
            }
            if (!open(book, returning) { resume ->
                if (generation == owner && dialog === parent) {
                    if (!resume) parent.dismissAttached()
                    else restoreAfterReading(current, parent, shelf, button)
                }
            }) return@runTask
            // Keep the native list and its scroll offset without fetching another snapshot on Back.
            shelf.hide()
            parent.hide()
        }
    }

    private fun restoreAfterReading(current: CloudSession, parent: AlertDialog, shelf: AlertDialog, button: Button) {
        val owner = generation
        task = worker.submit {
            val valid = runCatching {
                sessionStore.load()?.token == current.token && !rejectedSessions.contains(current)
            }.getOrDefault(false)
            handler.post {
                if (owner != generation || dialog !== parent || activity.isDestroyed || activity.isFinishing) return@post
                task = null
                if (!valid || accountDialog !== shelf) {
                    parent.dismissAttached()
                    return@post
                }
                parent.show()
                shelf.show()
                button.post {
                    if (button.isShown && button.isAttachedToWindow) {
                        button.requestFocus()
                        button.performAccessibilityAction(AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS, null)
                    }
                }
            }
        }
    }

    private enum class OriginalAction(val title: Int, val button: Int, val prompt: Int) {
        DOWNLOAD(R.string.cloud_download_title, R.string.cloud_download_original, R.string.cloud_download_confirmation),
        UPLOAD(R.string.cloud_upload_title, R.string.cloud_upload_original, R.string.cloud_upload_confirmation),
        REMOVE(R.string.cloud_remove_title, R.string.cloud_remove_original, R.string.cloud_remove_confirmation)
    }

    private fun originalAction(book: CloudOriginal, local: CloudLocalOriginals): OriginalAction? = when {
        book.id in local.foreign -> null
        book.id in local.available -> if (book.original) OriginalAction.REMOVE else OriginalAction.UPLOAD
        book.original -> OriginalAction.DOWNLOAD
        else -> null
    }

    private fun showOriginals(current: CloudSession) {
        status = R.string.cloud_loading
        runTask({
            val rows = sync.originals(current)
            rows to sync.localOriginals(current, rows.mapTo(mutableSetOf()) { it.id })
        }) { (originals, local) ->
            status = 0
            render()
            val books = originals.mapNotNull { book -> originalAction(book, local)?.let { book to it } }
            val blocked = originals.filter { it.id in local.foreign }
            val picker = AlertDialog.Builder(activity).setTitle(R.string.cloud_originals)
            if (books.isEmpty() && blocked.isEmpty()) {
                showAccountDialog(picker.setMessage(R.string.cloud_no_original_transfer).setPositiveButton(R.string.close, null))
                return@runTask
            }
            val titles = reviewTitles(originals.associate { it.id to it.title })
            val labels = books.map { (book, action) -> activity.getString(action.title, titles.getValue(book.id)) } +
                blocked.map { activity.getString(R.string.cloud_original_other_account, titles.getValue(it.id)) }
            val rows = object : ArrayAdapter<String>(activity, android.R.layout.simple_list_item_1, labels) {
                override fun areAllItemsEnabled() = blocked.isEmpty()
                override fun isEnabled(position: Int) = position in books.indices
                override fun getView(position: Int, convertView: View?, parent: android.view.ViewGroup): View {
                    val enabled = isEnabled(position)
                    return super.getView(position, convertView, parent).apply {
                        isEnabled = enabled
                        alpha = if (enabled) 1f else 0.65f
                    }
                }
            }
            showAccountDialog(picker.setAdapter(rows) { _, index ->
                val (book, action) = books.getOrNull(index) ?: return@setAdapter
                confirmOriginal(current, book, titles.getValue(book.id), action)
            }.setNegativeButton(R.string.close, null))
        }
    }

    private var originalDialog: AlertDialog? = null

    private fun confirmOriginal(current: CloudSession, book: CloudOriginal, title: String, action: OriginalAction,
                                shelf: AlertDialog? = null) {
        val owner = generation
        fun active() = owner == generation && current == session && dialog?.isShowing == true && !busy &&
            (shelf == null || (accountDialog === shelf && shelf.isShowing))
        if (!active() || originalDialog?.isShowing == true) return
        val prompt = AlertDialog.Builder(activity).setTitle(action.button)
            .setMessage(activity.getString(action.prompt, title, current.identity.email))
            .setNegativeButton(R.string.cancel, null)
            .setPositiveButton(action.button) { _, _ ->
                if (!active()) return@setPositiveButton
                shelf.dismissAttached()
                status = R.string.cloud_transfer_running
                runTask({
                    if (action == OriginalAction.REMOVE) {
                        sync.removeOriginal(current, book)
                        R.string.cloud_original_removed
                    } else if (sync.transferOriginal(current, book) == 0) R.string.cloud_transfer_complete
                    else R.string.cloud_original_unmapped
                }, refreshLibrary = {
                    action == OriginalAction.DOWNLOAD && (it.exceptionOrNull() as? CloudApiFailure)?.code != "session_changed"
                }) { result ->
                    status = result
                    if (shelf == null) render()
                    else showShelf(current, book.id, action == OriginalAction.DOWNLOAD)
                }
            }.show()
        originalDialog = prompt
        prompt.setOnDismissListener { if (originalDialog === prompt) originalDialog = null }
    }

    private fun signOut(current: CloudSession, localOnly: Boolean = false) {
        val request = generation
        fun updatePanel(update: () -> Unit) {
            handler.post {
                if (generation == request && dialog?.isShowing == true && !activity.isDestroyed) update()
            }
        }
        busy = true
        clearIntegratedShelf()
        setStatus(R.string.cloud_signing_out)
        // Closing the panel must not cancel the requested removal of device credentials.
        worker.execute {
            val retained = try {
                val removed = sessionStore.clear(current)
                if (localOnly) rejectedSessions.forget(current)
                if (removed) null else sessionStore.load()
            } catch (_: Exception) {
                updatePanel {
                    busy = false
                    setStatus(R.string.cloud_sign_out_local_failed)
                }
                return@execute
            }
            updatePanel {
                session = null
                recoverySession = null
                lastSync = null
                reviews = CloudReviews()
                busy = false
                if (retained == null) {
                    status = R.string.cloud_signed_out
                    render()
                } else {
                    status = R.string.cloud_loading
                    runTask(::loadAccount, accepted = ::showAccount)
                }
            }
            if (localOnly || retained != null) return@execute
            val revoked = try {
                api.signOut(current)
                true
            } catch (error: IOException) {
                error is CloudApiFailure && (error.status == 401 || error.code == "session_changed")
            }
            if (!revoked) updatePanel {
                if (status == R.string.cloud_signed_out) setStatus(R.string.cloud_sign_out_unconfirmed)
            }
        }
    }

    private var bookmarkDialog: AlertDialog? = null
    private var accountDialog: AlertDialog? = null

    private fun showAccountDialog(builder: AlertDialog.Builder): AlertDialog {
        val next = builder.create()
        accountDialog = next
        next.setOnDismissListener { if (accountDialog === next) accountDialog = null }
        next.show()
        return next
    }

    private fun showDevices(current: CloudSession) {
        val openedGeneration = generation
        fun active() = generation == openedGeneration && session == current && dialog?.isShowing == true && !busy
        status = R.string.cloud_loading
        runTask({ api.devices(current) }) { devices ->
            status = 0
            render()
            val date = android.text.format.DateFormat.getDateFormat(activity)
            val time = android.text.format.DateFormat.getTimeFormat(activity)
            fun timestamp(label: Int, millis: Long): String {
                val value = java.util.Date(millis)
                return activity.getString(label, date.format(value), time.format(value))
            }
            val details = devices.map { device ->
                // Keep the same reference after another device with the same name is removed.
                val number = sha256OfCloudString(device.id).take(12).uppercase().chunked(4).joinToString("-")
                listOf(
                    timestamp(R.string.cloud_last_active, device.lastSeenAt),
                    timestamp(R.string.cloud_signed_in_at, device.createdAt),
                    activity.getString(R.string.cloud_session_number, number)
                ).joinToString("\n")
            }
            val rows = object : ArrayAdapter<CloudDevice>(activity, android.R.layout.simple_list_item_2, devices) {
                override fun areAllItemsEnabled() = false
                override fun isEnabled(position: Int) = !devices[position].isCurrent
                override fun getView(position: Int, convertView: View?, parent: android.view.ViewGroup): View {
                    val device = devices[position]
                    val row = convertView as? LinearLayout ?: LinearLayout(context).apply {
                        orientation = LinearLayout.VERTICAL
                        val padding = (20 * resources.displayMetrics.density).roundToInt()
                        setPaddingRelative(padding, padding / 3, padding, padding / 3)
                        addView(text("").apply { textSize = 17f })
                        addView(text("").apply { textSize = 14f })
                    }
                    (row.getChildAt(0) as TextView).text = if (device.isCurrent)
                        activity.getString(R.string.cloud_current_device, device.name) else device.name
                    (row.getChildAt(1) as TextView).text = details[position]
                    return row
                }
            }
            showAccountDialog(AlertDialog.Builder(activity).setTitle(R.string.cloud_devices)
                .setAdapter(rows) { _, index ->
                    val device = devices[index]
                    if (device.isCurrent || !active()) return@setAdapter
                    val question = activity.getString(R.string.cloud_revoke_device_confirmation, device.name)
                    showAccountDialog(AlertDialog.Builder(activity).setTitle(R.string.cloud_revoke_device)
                        .setMessage("$question\n\n${details[index]}")
                        .setNegativeButton(R.string.cancel, null)
                        .setPositiveButton(R.string.cloud_revoke_device) { _, _ ->
                            if (!active()) return@setPositiveButton
                            status = R.string.cloud_loading
                            runTask({
                                try {
                                    api.revokeDevice(current, device.id)
                                    R.string.cloud_device_revoked
                                } catch (error: CloudApiFailure) {
                                    if (error.status != 404 || error.code != "not_found") throw error
                                    // A missing route can return the same error as a missing session.
                                    if (api.devices(current).any { it.id == device.id }) throw error
                                    R.string.cloud_device_no_longer_listed
                                }
                            }) { result ->
                                status = result
                                render()
                            }
                        })
                }
                .setNegativeButton(R.string.close, null))
        }
    }

    private fun cancelTask() {
        browserDialog.dismissAttached()
        browserDialog = null
        generation++
        handler.removeCallbacks(poll)
        handler.removeCallbacks(expiry)
        task?.cancel(true)
        task = null
        flow = null
        launchOnResume = false
        pendingReopen = null
        waitingForBrowser = false
        busy = false
    }

    private fun <T> runTask(
        work: () -> T,
        updateControls: Boolean = true,
        stale: ((T) -> Unit)? = null,
        rejected: ((Exception) -> Unit)? = null,
        refreshLibrary: (Result<T>) -> Boolean = { false },
        accepted: (T) -> Unit,
    ) {
        val request = generation
        val signedSession = session
        busy = true
        if (updateControls) render()
        task = worker.submit {
            val result = try {
                Result.success(work())
            } catch (error: Exception) {
                val failure = if (signedSession != null && error is CloudApiFailure &&
                    (error.status == 401 || error.code == "session_changed")) {
                    try {
                        sessionStore.clear(signedSession)
                        error
                    } catch (storage: Exception) {
                        rejectedSessions.remember(signedSession)
                        RecoveryRequired(Recovery(signedSession, rejected = true), storage)
                    }
                } else error
                Result.failure(failure)
            }
            handler.post {
                // An import can commit before the panel closes or a later sync step fails.
                if (!activity.isDestroyed && !activity.isFinishing && refreshLibrary(result)) libraryChanged()
                if (request != generation || dialog?.isShowing != true || activity.isDestroyed) {
                    if (stale != null && result.isSuccess && !worker.isShutdown) {
                        worker.submit { stale(result.getOrThrow()) }
                    }
                    return@post
                }
                task = null
                busy = false
                result.fold(accepted) { failure ->
                    val error = failure as Exception
                    if (rejected != null) rejected(error) else showError(error)
                }
            }
        }
    }

    private fun setStatus(message: Int) {
        if (status == message) return
        status = message
        render()
    }

    private fun showError(error: Exception) {
        val failure = error as? CloudApiFailure
        status = when {
            error is RecoveryRequired -> {
                clearIntegratedShelf()
                session = null
                lastSync = null
                reviews = CloudReviews()
                recoverySession = error.recovery
                if (error.recovery.rejected) R.string.cloud_sign_out_local_failed else R.string.cloud_sync_storage_failed
            }
            failure?.status == 401 || failure?.code == "session_changed" -> {
                clearIntegratedShelf()
                session = null
                recoverySession = null
                lastSync = null
                reviews = CloudReviews()
                R.string.cloud_session_ended
            }
            failure?.code == "session_storage_unavailable" -> R.string.cloud_storage_failed
            error is CloudSyncStorageFailure -> R.string.cloud_sync_storage_failed
            failure?.code == "file_too_large" -> R.string.cloud_original_too_large
            failure?.code == "file_mismatch" -> R.string.cloud_local_file_mismatch
            failure?.status == 409 && failure.code == "quota_exceeded" -> R.string.cloud_original_quota
            failure?.status == 409 && failure.code == "upload_in_progress" -> R.string.cloud_original_busy
            failure?.code == "original_changed" || (failure?.status == 409 &&
                (failure.code == "book_replaced" || failure.code == "upload_cancelled")) -> R.string.cloud_original_changed
            failure?.status == 429 -> R.string.cloud_rate_limited
            (failure?.status ?: 0) in 500..599 -> R.string.cloud_service_unavailable
            error is java.net.SocketTimeoutException -> R.string.cloud_timeout
            else -> R.string.cloud_operation_failed
        }
        render()
    }

    private fun render() {
        val content = body ?: return
        val focused = (0 until content.childCount).map { content.getChildAt(it) }
            .firstOrNull { it.isAccessibilityFocused }
        if (focused != null) pendingFocus = focused.tag as? Int
        content.removeAllViews()
        val current = session
        if (current != null) {
            content.addView(text(current.identity.email))
            content.addView(text(activity.getString(R.string.cloud_sync_scope)))
        }
        if (status != 0) {
            content.addView(text(activity.getString(status)).apply {
                accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
            })
        }
        val result = lastSync
        if (result != null) content.addView(text(activity.getString(R.string.cloud_sync_result,
            result.sent, result.received, result.conflicts.size + result.bookmarkReviews.size, result.pending, result.rejected, result.unavailable)))
        val authorization = flow
        val recovering = recoverySession
        if (authorization != null) {
            val canOpen = !launchOnResume && pendingReopen == null
            content.addView(button(R.string.cloud_reopen_browser, canOpen) {
                openWorkOsBrowser(authorization)
            })
            content.addView(button(R.string.cloud_choose_browser, canOpen) {
                openWorkOsBrowser(authorization, choose = true)
            })
            content.addView(button(R.string.cloud_cancel_sign_in, true) { stopWorkOs(0) })
        } else if (recovering != null) {
            if (!recovering.rejected) {
                content.addView(text(activity.getString(R.string.cloud_session_saved)))
                content.addView(button(R.string.cloud_retry_restore, !busy) {
                    status = R.string.cloud_loading
                    runTask(::loadAccount, accepted = ::showAccount)
                })
            }
            content.addView(button(R.string.cloud_sign_out, !busy) { signOut(recovering.saved, recovering.rejected) })
        } else if (current == null) {
            content.addView(button(R.string.cloud_sign_in, !busy, ::startWorkOs))
            content.addView(text(activity.getString(R.string.cloud_sync_scope)))
        } else {
            if (integratedEnabled) content.addView(android.widget.Switch(activity).apply {
                text = activity.getString(R.string.cloud_automatic_reading_sync)
                isChecked = automaticSyncEnabled
                isEnabled = !busy
                setOnCheckedChangeListener { _, checked -> automaticSyncEnabled = checked }
            })
            content.addView(button(R.string.cloud_sync_now, !busy) { syncNow(current) })
            if (reviews.positions.isNotEmpty()) {
                content.addView(button(R.string.cloud_conflicts, !busy) { showConflicts(current, reviews.positions) })
            }
            if (reviews.bookmarks.isNotEmpty()) {
                content.addView(button(R.string.cloud_bookmark_conflicts, !busy) { showBookmarkReviews(current, reviews.bookmarks) })
            }
            content.addView(button(R.string.cloud_originals, !busy) { showOriginals(current) })
            content.addView(button(R.string.cloud_shelf, !busy) { showShelf(current) })
            content.addView(button(R.string.cloud_devices, !busy) { showDevices(current) })
            content.addView(button(R.string.cloud_sign_out, !busy) { signOut(current) })
        }
        // A redemption may rebuild the form twice before the session is saved.
        // Keep the user's action until its replacement has been laid out.
        val previous = pendingFocus ?: return
        val buttons = (0 until content.childCount).map { content.getChildAt(it) }
            .filterIsInstance<Button>().filter { it.isEnabled }
        val target = buttons.firstOrNull { it.tag == previous } ?: buttons.firstOrNull() ?: return
        target.post {
            if (target.parent !== content || pendingFocus != previous) return@post
            pendingFocus = null
            if (target.isShown && (0 until content.childCount).none { content.getChildAt(it).isAccessibilityFocused }) {
                target.performAccessibilityAction(AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS, null)
            }
        }
    }

    private fun text(value: String) = TextView(activity).apply {
        text = value
        textSize = 15f
        val padding = (6 * resources.displayMetrics.density).roundToInt()
        setPadding(0, padding, 0, padding)
    }

    private fun button(label: Int, enabled: Boolean, action: () -> Unit) = Button(activity).apply {
        setText(label)
        tag = label
        setAllCaps(false)
        isEnabled = enabled
        setOnClickListener { action() }
    }
}
