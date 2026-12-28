package com.matthewdailytools.seareader

import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.app.Activity
import android.app.DownloadManager
import android.app.LocaleManager
import android.app.DatePickerDialog
import android.app.AlertDialog
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.PointF
import android.graphics.Rect
import android.graphics.Shader
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.LayerDrawable
import android.app.UiModeManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.LocaleList
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.OpenableColumns
import java.time.ZonedDateTime
import android.text.Spannable
import android.text.SpannableString
import android.text.Editable
import android.text.Layout
import android.text.StaticLayout
import android.text.TextDirectionHeuristics
import android.text.TextUtils
import android.text.TextWatcher
import android.text.style.BackgroundColorSpan
import android.text.style.RelativeSizeSpan
import android.text.style.StyleSpan
import android.text.Spanned
import android.text.TextPaint
import android.text.style.ClickableSpan
import android.util.TypedValue
import android.view.ActionMode
import android.view.DragAndDropPermissions
import android.view.DragEvent
import android.view.Menu
import android.view.MenuItem
import android.view.Gravity
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.ViewConfiguration
import android.view.accessibility.AccessibilityManager
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.View
import android.view.ViewGroup
import android.view.ViewTreeObserver
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import android.widget.AbsListView
import android.widget.AdapterView
import android.widget.ArrayAdapter
import android.widget.Spinner
import android.widget.Switch
import android.widget.BaseAdapter
import android.widget.ListView
import android.widget.Button
import android.widget.CheckBox
import android.widget.CheckedTextView
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.GridView
import android.widget.ImageButton
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.PopupMenu
import android.widget.ScrollView
import android.widget.HorizontalScrollView
import android.widget.SeekBar
import android.widget.TextView
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.util.concurrent.CompletableFuture
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.Future
import java.util.concurrent.TimeUnit
import java.io.File
import java.text.Normalizer
import java.util.Locale
import kotlin.math.roundToInt

class MainActivity : Activity() {
    private class EncodingSwitch {
        val finished = CountDownLatch(1)
        var preserveForRestore = false
        var mappedOrigins: ReaderJumpHistory? = null
    }

    private data class Palette(
        val canvas: Int, val paper: Int, val ink: Int, val accent: Int, val selected: Int,
        val progressTrack: Int = selected,
    )
    private lateinit var library: Library
    private val cloudAccountPanel = lazy { CloudAccountPanel(this, library, openBook = ::openFromCloud, integratedEnabled = integratedCloudLifecycle, libraryChanged = ::refreshTransferredBooks) }
    private val worker = Executors.newSingleThreadExecutor()
    private val measuredTextWorker = Executors.newSingleThreadExecutor()
    private val measuredFolios by lazy { getSharedPreferences("measured_folios", MODE_PRIVATE) }
    private val sourceWorker = Executors.newSingleThreadExecutor()
    private val preferences by lazy { getSharedPreferences("reading", MODE_PRIVATE) }
    private var books = emptyList<Book>()
    private var annotationExportBookId: String? = null
    private var tab = 0
    private val catalogStore by lazy { CatalogStore(this) }
    private val sourceState get() = catalogStore.subscriptions
    private val previewCheckpoint by lazy { getSharedPreferences("download_preview_checkpoint", MODE_PRIVATE) }
    private val downloads by lazy { SourceDownloads(this) }
    private var catalogPage: CatalogPage? = null
    private var restoringCatalog = emptyList<CatalogCheckpoint>()
    private val sourceCatalog: Catalog? get() = catalogPage?.catalog
    private val catalogBack = mutableListOf<CatalogPage>()
    private var subscriptionsScrollY = 0
    private var subscriptionReturnFocus: SourceFocusTarget? = null
    private var downloadsScrollY = 0
    private var showingDownloads = false
    private var sourcePending = false
    private enum class CatalogAction { PREVIEW, IMPORT }
    private class CatalogDownload(val id: Long, val page: CatalogPage, val origin: SourceFocusTarget, val action: CatalogAction) {
        var importing = false
    }
    @Volatile private var catalogDownload: CatalogDownload? = null
    private val catalogDownloadRows = mutableListOf<(CatalogDownload?) -> Unit>()
    private enum class ReadingFilter(val titleResource: Int) {
        WANT_TO_READ(R.string.shelf_want_to_read), FINISHED(R.string.shelf_finished)
    }

    private var readingFilter: ReadingFilter? = null
    private var libraryFormat: String? = null
    private var seriesMode = false
    private var selectedSeriesKey: String? = null
    private var seriesLoading = false
    private var updateDetailsSeries: (() -> Unit)? = null
    private val seriesMetadata = mutableMapOf<String, List<EpubSeries>>()
    private var favorites = false
    private var selectedCollectionID: Long? = null
    private var shelfSelection: MutableSet<String>? = null
    private var shelfSelectionBar: ShelfSelectionBar? = null
    private var query = ""
    private var seriesOverviewQuery = ""
    private var seriesOverviewViewport: ShelfViewport? = null
    private var pendingVolumeViewport: ShelfViewport? = null
    private var current: Book? = null
    private class ScrollReaderList(
        context: Context, val sourcePages: IntRange, val bodyWidth: Int, val typography: String
    ) : ListView(context) {
        val firstSourcePage: Int get() = sourcePages.first + firstVisiblePosition
        // A requested word near the end of a chapter may be visible below the first line
        // because ListView cannot scroll it all the way to the top.
        var restoredTextTop: Int? = null
    }

    private var continuousPages: ScrollReaderList? = null
    private var pendingContinuousFraction: Float? = null
    private var pendingContinuousTextOffset: Int? = null
    private var continuousTextAnchor: Int? = null
    private val hasReaderWebView by lazy { WebView.getCurrentWebViewPackage() != null }
    private var warnedUnavailableVerticalEngine = false
    private var fixedZoom = 1f
    private var fixedOutlineIndex: Int? = null
    private var restoredSpreadCenters = emptyMap<Int, PointF>()
    private var zoomButton: Button? = null
    private var pageThumbnailDialog: AlertDialog? = null
    private var illustrationDialog: EpubIllustrationDialog? = null
    private var refreshOpenPageDialog: (() -> Unit)? = null
    private var readerVeil: View? = null
    private var guideGrip: View? = null
    private var guidePosition = 0.4f

    private var dockedContents = false
    private var directoryViewport: ReaderDirectoryViewport? = null
    private var contentsDialog: AlertDialog? = null
    private val dockedContentsWidth: Int
        get() = if (dockedContents && document?.navigationContents?.isNotEmpty() == true) {
            contentsSidebarWidth(resources.configuration.screenWidthDp)
        } else 0
    private fun preferredReaderLayout(): ReaderLayout {
        val bookPreference = current?.readingLayoutOverride ?: previewResume?.readingLayoutOverride
        val stored = bookPreference ?: epubDefaultLayout(document) ?: txtDefaultLayout(document)
            ?: preferences.getString("reader_layout", null)
        return ReaderLayout.entries.find { it.name == stored } ?: ReaderLayout.AUTO
    }

    private fun epubDefaultLayout(doc: NativeDocument?): String? =
        if (doc is Epub && doc.fixedSheets.isEmpty()) preferences.getString(ReaderDisplaySettings.EPUB_LAYOUT_KEY, null)
        else null

    private fun txtDefaultLayout(doc: NativeDocument?): String? =
        if (doc?.format == "TXT") preferences.getString(ReaderDisplaySettings.TXT_LAYOUT_KEY, null) else null

    private fun effectiveEpubFlow(doc: NativeDocument, index: Int): EpubReadingFlow? {
        if (doc !is Epub || index !in 0 until doc.pageCount || !doc.isReflowable(index)) return null
        val preference = preferredReaderLayout()
        // Manual scrolling also needs same-direction runs in an ordinary vertical EPUB.
        // Bound the horizontal runs too, so a mixed book never stacks columns in a text list.
        if (!doc.hasAuthoredReadingFlow && !(preference == ReaderLayout.CONTINUOUS && doc.hasVerticalScreenText)) return null
        return when (preference) {
            ReaderLayout.AUTO -> doc.readingFlow(index)
            ReaderLayout.CONTINUOUS -> EpubReadingFlow.SCROLLED_CONTINUOUS
            else -> EpubReadingFlow.PAGINATED
        }
    }

    private fun readerLayoutAt(index: Int): ReaderLayout {
        if (document?.let { effectiveEpubFlow(it, index)?.scrolls } == true) return ReaderLayout.CONTINUOUS
        return preferredReaderLayout().resolve(resources.configuration.screenWidthDp - dockedContentsWidth)
    }

    private val readerLayout: ReaderLayout get() = readerLayoutAt(page)

    private fun followsHybridEpubFlow(doc: NativeDocument): Boolean =
        doc is Epub && doc.hasAuthoredScrollFlow && preferredReaderLayout() == ReaderLayout.AUTO
    private var previewTitle: String? = null
    private var importingPreview = false
    private var previewFile: File? = null
    private data class PreviewResume(
        val id: Long, val page: Int, val offset: Int?, val queueY: Int,
        val encoding: TextEncoding = TextEncoding.AUTOMATIC, val keepVerticalRunsTogether: Boolean = false,
        val readingLayoutOverride: String? = null
    )
    private var previewResume: PreviewResume? = null
    private var sourceScroll: ScrollView? = null
    // Keep cancelled chords until key-up so releasing Alt first cannot turn a page.
    private enum class HistoryPress { ACTIVE, CANCELLED }
    private val historyPresses = mutableMapOf<Pair<Int, Int>, HistoryPress>()
    private fun cancelHistoryPresses() {
        historyPresses.keys.forEach { historyPresses[it] = HistoryPress.CANCELLED }
    }
    private var document: NativeDocument? = null
        set(value) {
            if (field !== value) cancelHistoryPresses()
            field = value
        }
    private var page = 0
    private var readerSourceOffset: Int? = null
    private data class TextPageMeasurement(
        val document: NativeDocument, val width: Int, val height: Int,
        val leafWidth: Int, val leafHeight: Int, val typography: String, val authoredFlow: Boolean,
        val headingCount: Int
    )
    private var requestedTextMeasurement: TextPageMeasurement? = null
    private var measuredTextTask: Future<*>? = null
    private var verticalMeasurementView: WebView? = null
    private var unavailableVerticalMeasurement: TextPageMeasurement? = null
    private var measuredTextPages: MeasuredTextPages? = null
    private var verticalDocumentUpdate = 0L
    private var pendingMeasuredForward: Int? = null
    private var showMeasuredText: ((Int) -> Unit)? = null
    private var textViewportFallback: NativeDocument? = null
    private var pdfSearchHit: AndroidPdfSearch.Hit? = null
    private var textSearchMatch: List<TextHighlight> = emptyList()
    private var pendingFixedSearchFocus: TextHighlight? = null
    private data class FixedFragmentFocus(val page: Int, val fragment: String)
    private var pendingFixedFragmentFocus: FixedFragmentFocus? = null
    private var readerFind: ReaderFindSession? = null
    private var readerFindSequence = 0L
    private var readerFindOccurrence: ReaderFindOccurrence? = null
    private var readerFindStep: Future<*>? = null
    private var readerFindControls: LinearLayout? = null
    private var readerFindSelectionMode: ActionMode? = null
    private var jumpHistory = ReaderJumpHistory()
    private var readerBody: View? = null
    private var readerUiMode = Configuration.UI_MODE_TYPE_UNDEFINED
    private var restoringReaderTextFocus: Pair<String, String>? = null
    private var readerTextFocusBeforeThemeChange: Pair<String, String>? = null
    private var restoringVerticalReadingFocus: VerticalReadingAccessibility.Anchor? = null
    private var verticalReadingFocusBeforeWindowLoss: VerticalReadingAccessibility.Anchor? = null
    private var readerTextSelection: ActionMode? = null
    private data class ReaderSwipe(
        val x: Float, val y: Float, val time: Long, val edge: Boolean?, val rightToLeft: Boolean,
        val canPanLeft: Boolean, val canPanRight: Boolean, val centerTap: Boolean,
        val textSelection: TextView?, val verticalLeaf: VerticalPublicationWebView?, var intercepted: Boolean = false
    )
    private var readerSwipe: ReaderSwipe? = null
    private val readerFontPinch by lazy { ReaderFontPinch(this) }
    private var readerFontRevision = 0
    private var inlineReaderActionActivated = false
    private var noteEditor: ReaderNoteEditor? = null
    private class ReaderOpenRequest(
        val bookId: String?, val note: ReaderNoteDraft?, val find: RetainedReaderFind?
    ) {
        @Volatile var cancelled = false
    }
    private var readerOpenRequest: ReaderOpenRequest? = null
    private val pendingOpenId: String? get() = readerOpenRequest?.bookId
    private val opening: Boolean get() = readerOpenRequest != null
    private var incomingBook: Book? = null
    private val goals by lazy { ReadingGoals(getSharedPreferences("reading_goals", MODE_PRIVATE)) }
    private var homeGoalPeriod: ReadingGoals.Period? = null
    private var refreshGoalDetails: (() -> Unit)? = null
    private val readingClock = ReadingTimeSampler()
    private data class ShelfViewport(val row: Int, val top: Int, val anchorId: String?, val focusBookId: String? = null) {
        fun save() = Bundle().apply {
            putInt("row", row)
            putInt("top", top)
            putString("book", anchorId)
            putString("focusBook", focusBookId)
        }

        companion object {
            fun restore(state: Bundle) = ShelfViewport(
                state.getInt("row"), state.getInt("top"), state.getString("book"), state.getString("focusBook")
            )
        }
    }
    private val tabViewports = mutableMapOf<Int, ShelfViewport>()
    private var appearanceViewport: ShelfViewport? = null
    private var shelfScroll: ListView? = null
    private var shelfItems = emptyList<Book>()
    private var shelfEntryIDs = emptyList<String>()
    private var shelfSeriesKeys = emptyList<String>()
    private var shelfOpeningReorders: (Book) -> Boolean = { false }
    private var shelfColumns = 1
    private var shelfWindowWidth = 0
    private var shelfRailWidth = 0
    private var readerReturn: ShelfViewport? = null
    private enum class ResumeFocus { KEYBOARD, ACCESSIBILITY }
    private data class ResumeFocusTarget(val bookId: String, val mode: ResumeFocus)
    private var resumeFocusOnReturn: ResumeFocusTarget? = null
    private data class HomeResumeViewport(val bookId: String, val offset: Int)
    private var homeResumeViewport: HomeResumeViewport? = null
    private enum class SourceFocusMode { KEYBOARD, ACCESSIBILITY }
    private data class SourceControl(val address: String, val entryTitle: String? = null, val occurrence: Int = 0)
    private data class SourceFocusTarget(val control: SourceControl, val mode: SourceFocusMode) {
        fun save(): Bundle? {
            if (control.entryTitle.orEmpty().length > 512) return null
            return Bundle().apply {
                putString("address", control.address)
                putString("title", control.entryTitle)
                putInt("occurrence", control.occurrence)
                putString("mode", mode.name)
            }
        }

        companion object {
            fun restore(bundle: Bundle): SourceFocusTarget? {
                val address = bundle.getString("address") ?: return null
                val mode = SourceFocusMode.entries.firstOrNull { it.name == bundle.getString("mode") } ?: return null
                return SourceFocusTarget(SourceControl(address, bundle.getString("title"), bundle.getInt("occurrence")), mode)
            }
        }
    }
    private data class CatalogViewport(val entryIndex: Int, val top: Int)

    private data class CatalogPage(
        val address: String,
        val catalog: Catalog,
        var scrollY: Int = 0,
        var viewport: CatalogViewport? = null,
        var returnFocus: SourceFocusTarget? = null,
        val offlineError: Exception? = null
    ) {
        fun refreshed(resolvedAddress: String, opened: CatalogStore.Opened, currentScrollY: Int): CatalogPage {
            val updated = opened.catalog
            val restored = viewport?.let { position ->
                val previous = catalog.entries.getOrNull(position.entryIndex)
                val index = if (previous != null) {
                    val targets = previous.links.map { it.action to it.url }.toSet()
                    fun matches(candidate: CatalogEntry) = candidate.title == previous.title &&
                        candidate.links.map { it.action to it.url }.toSet() == targets

                    val occurrence = catalog.entries.subList(0, position.entryIndex).count(::matches)
                    updated.entries.asSequence().withIndex().filter { matches(it.value) }
                        .drop(occurrence).firstOrNull()?.index
                } else if (position.entryIndex == catalog.entries.size && catalog.next != null && updated.next != null) {
                    updated.entries.size
                } else null
                index?.let { position.copy(entryIndex = it) }
            }
            return copy(address = resolvedAddress, catalog = updated, scrollY = currentScrollY, viewport = restored,
                offlineError = opened.offlineError)
        }
    }

    private data class CatalogNavigation(val current: CatalogPage, val parents: List<CatalogPage>)
    private class RetainedNavigation(val catalog: CatalogNavigation?, var find: RetainedReaderFind?,
                                     var note: ReaderNoteDraft?, var cloudShelf: CloudShelfReturn?)

    private data class CatalogCheckpoint(
        val address: String,
        val scrollY: Int,
        val viewport: CatalogViewport?,
        val anchorTitle: String?,
        val returnFocus: SourceFocusTarget?
    ) {
        constructor(page: CatalogPage) : this(page.address, page.scrollY, page.viewport,
            page.viewport?.entryIndex?.let { page.catalog.entries.getOrNull(it)?.title?.takeIf { title -> title.length <= 512 } },
            page.returnFocus)

        fun save() = Bundle().apply {
            putString("address", address)
            putInt("scrollY", scrollY)
            viewport?.let {
                putInt("entryIndex", it.entryIndex)
                putInt("top", it.top)
            }
            putString("anchorTitle", anchorTitle)
            returnFocus?.save()?.let { putBundle("returnFocus", it) }
        }

        fun reopen(opened: CatalogStore.Opened): CatalogPage {
            val catalog = opened.catalog
            val restored = viewport?.let { position ->
                if (anchorTitle == null || catalog.entries.getOrNull(position.entryIndex)?.title == anchorTitle) {
                    position
                } else {
                    val index = catalog.entries.indexOfFirst { it.title == anchorTitle }
                    position.copy(entryIndex = index.takeIf { it >= 0 } ?: position.entryIndex)
                }
            }
            return CatalogPage(address, catalog, scrollY, restored, returnFocus, opened.offlineError)
        }

        companion object {
            fun restore(bundle: Bundle): CatalogCheckpoint? {
                val address = bundle.getString("address") ?: return null
                val index = bundle.getInt("entryIndex", -1)
                val viewport = index.takeIf { it >= 0 }?.let { CatalogViewport(it, bundle.getInt("top")) }
                val focus = bundle.getBundle("returnFocus")?.let(SourceFocusTarget::restore)
                return CatalogCheckpoint(address, bundle.getInt("scrollY"), viewport, bundle.getString("anchorTitle"), focus)
            }
        }
    }
    private enum class DownloadFocus { PREVIEW, OPEN_BOOK }
    private data class DownloadViewport(val jobId: Long, val top: Int, val scrollY: Int, val focus: DownloadFocus? = null)
    private var downloadReturn: DownloadViewport? = null
    private var shelfSnapshotTime: Long? = null
    private val shelfExpiry = Runnable { refreshShelfArrivals() }
    private val readingHandler = Handler(Looper.getMainLooper())
    // Main-thread only. The preference can change before the pending hold is released.
    private var displayReleasePending = false
    private val releaseReadingDisplay = Runnable {
        displayReleasePending = false
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }
    private var foreground = false
    private val shelfClockChanges = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            refreshShelfArrivals()
        }
    }
    private var downloadPollRunning = false
    private var resumeDownloadMonitor = false
    private var renderedDownloads = emptyList<SourceDownloads.Download>()
    private val downloadPoll = Runnable { checkDownloads() }

    private val readingTick = object : Runnable {
        override fun run() {
            sampleReading()
            if (foreground) readingHandler.postDelayed(this, 10_000)
        }
    }
    private var tools = false
    private var encodingChanging = false
    private var encodingProgress: AlertDialog? = null
    private var backRegistered = false
    private val coverWorker = java.util.concurrent.Executors.newSingleThreadExecutor()
    private val originalCovers = object : android.util.LruCache<String, Bitmap>(8 * 1024 * 1024) {
        override fun sizeOf(key: String, value: Bitmap) = value.allocationByteCount
    }
    private val covers by lazy {
        val sheet = assets.open("LibraryCovers.png").use {
            BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = 2 })
        }
        if (sheet == null) return@lazy emptyList()
        val width = sheet.width / 3
        val height = sheet.height / 2
        List(6) { index -> Bitmap.createBitmap(sheet, index % 3 * width, index / 3 * height, width, height) }
    }
    private val readerBack by lazy { android.window.OnBackInvokedCallback { handleBack() } }

    private enum class TurnMotion(val titleResource: Int) {
        NONE(R.string.turn_none), FADE(R.string.turn_fade), PAPER(R.string.turn_paper)
    }

    private fun turnMotion(): TurnMotion =
        TurnMotion.entries.firstOrNull { it.name == preferences.getString("reader_turn_motion", null) }
            ?: TurnMotion.NONE

    private enum class ReaderFont(val titleResource: Int, val typeface: Typeface) {
        SERIF(R.string.font_serif, Typeface.SERIF),
        SANS_SERIF(R.string.font_sans, Typeface.SANS_SERIF),
        MONOSPACED(R.string.font_mono, Typeface.MONOSPACE)
    }

    private enum class TypographyPreset(
        val titleResource: Int, val font: ReaderFont, val spacing: Int, val margin: Int, val bold: Boolean
    ) {
        CLASSIC(R.string.preset_classic, ReaderFont.SERIF, 7, 25, false),
        AIRY(R.string.preset_airy, ReaderFont.SERIF, 14, 40, false),
        BOLD(R.string.preset_bold, ReaderFont.SANS_SERIF, 7, 25, true);

        fun key(field: String): String = ReaderDisplaySettings.presetKey(field, name)
    }

    private fun typographyPreset(): TypographyPreset =
        TypographyPreset.entries.firstOrNull { it.name == preferences.getString("reader_typography", null) }
            ?: TypographyPreset.CLASSIC

    private fun readerFont(preset: TypographyPreset): ReaderFont =
        ReaderFont.entries.firstOrNull { it.name == preferences.getString(preset.key("reader_font"), null) }
            ?: preset.font

    private fun readerTextLayoutKey(): String {
        val preset = typographyPreset()
        val configuration = resources.configuration
        return listOf(readerFont(preset).name, configuration.densityDpi, configuration.fontScale,
            preferences.getInt(ReaderDisplaySettings.FONT_SIZE_KEY, 21),
            preferences.getBoolean(preset.key("reader_bold"), preset.bold),
            preferences.getInt(preset.key("reader_line_spacing"), preset.spacing),
            preferences.getInt(preset.key("reader_side_margin"), preset.margin)).joinToString("|")
    }

    private fun readerBodyWidth(sidebarWidth: Int): Int {
        val padding = if (sidebarWidth > 0) 21 else 20
        return (resources.displayMetrics.widthPixels - dp(sidebarWidth + padding)).coerceAtLeast(1)
    }

    private enum class ReaderPaper(val titleResource: Int, val shelfMode: Int) {
        FOLLOW(R.string.paper_follow, 0),
        WARM(R.string.paper_warm, 1),
        COOL(R.string.paper_cool, 2),
        SEPIA(R.string.paper_sepia, 4),
        NIGHT(R.string.paper_night, 3)
    }

    private fun readerPaper(): ReaderPaper =
        ReaderPaper.entries.firstOrNull { it.name == preferences.getString("reader_paper", null) }
            ?: ReaderPaper.FOLLOW

    private val palette: Palette
        get() {
            val paper = if (document != null) readerPaper() else ReaderPaper.FOLLOW
            val mode = if (paper == ReaderPaper.FOLLOW) preferences.getInt("theme", 0) else paper.shelfMode
            val systemDark = resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
            val palette = when {
                mode == 3 || (mode == 0 && systemDark) -> colors("#19211E", "#252F29", "#F3EADB", "#E7BC82", "#3B483B")
                mode == 4 -> colors("#EFE1C5", "#F3E6CC", "#38291D", "#614224", "#E1CEAA")
                mode == 2 -> colors("#EAF1F7", "#F9FCFF", "#172D3C", "#126F76", "#D2E9EF")
                else -> colors("#F3EFE6", "#FFFDF7", "#262F28", "#315743", "#E3E9DB")
            }
            if (!usesHighContrast()) return palette
            val (accent, track) = when {
                mode == 3 || (mode == 0 && systemDark) -> "#FFDAA6" to "#707C73"
                mode == 4 -> "#452911" to "#99805E"
                mode == 2 -> "#054D52" to "#7B96A1"
                else -> "#19422E" to "#809482"
            }
            return palette.copy(accent = Color.parseColor(accent), progressTrack = Color.parseColor(track))
        }

    override fun attachBaseContext(base: Context) {
        val language = base.getSharedPreferences("reading", MODE_PRIVATE).getString("app_language", "").orEmpty()
        if (Build.VERSION.SDK_INT >= 33 || language.isEmpty()) {
            super.attachBaseContext(base)
        } else {
            val localized = Configuration(base.resources.configuration)
            localized.setLocale(Locale.forLanguageTag(language))
            super.attachBaseContext(base.createConfigurationContext(localized))
        }
    }

    private var appliedHighContrast = false

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        readerUiMode = resources.configuration.uiMode
        val nightMode = readerUiMode and Configuration.UI_MODE_NIGHT_MASK
        if (state != null && state.getInt("readerNightMode", nightMode) != nightMode) {
            val book = state.getString("book")
            val text = state.getString("readerFocusedText")
            if (book != null && text != null) restoringReaderTextFocus = book to text
        }
        if (state != null && state.containsKey("readerWidthDp") &&
            state.getInt("readerWidthDp") != resources.configuration.screenWidthDp) {
            restoringVerticalReadingFocus = state.getBundle("readerVerticalFocus")?.let {
                VerticalReadingAccessibility.Anchor.restore(it)
            }
        }
        appliedHighContrast = usesHighContrast()
        com.tom_roush.pdfbox.android.PDFBoxResourceLoader.init(applicationContext)
        SourceDownloads.cleanPreviewCacheOnce(cacheDir)
        library = defaultLibrary(applicationContext)
        annotationExportBookId = state?.getString("annotationExportBook")
        tab = state?.getInt("tab") ?: 0
        showingDownloads = preferences.getBoolean("source_show_downloads", false)
        subscriptionsScrollY = state?.getInt("subscriptionsScrollY") ?: 0
        subscriptionReturnFocus = state?.getBundle("subscriptionReturnFocus")?.let(SourceFocusTarget::restore)
        downloadsScrollY = state?.getInt("downloadsScrollY") ?: 0
        val navigation = lastNonConfigurationInstance as? RetainedNavigation
        navigation?.catalog?.let {
            catalogPage = it.current
            catalogBack.addAll(it.parents)
        }
        val savedFind = navigation?.find
        navigation?.find = null
        val readerNote = navigation?.note
        navigation?.note = null
        val cloudShelf = navigation?.cloudShelf
        navigation?.cloudShelf = null
        query = state?.getString("shelfQuery").orEmpty()
        favorites = state?.getBoolean("shelfFavorites") == true
        seriesMode = state?.getBoolean("seriesMode") == true
        selectedSeriesKey = state?.getString("seriesKey")
        seriesOverviewQuery = state?.getString("seriesOverviewQuery").orEmpty()
        seriesOverviewViewport = state?.getBundle("seriesOverviewViewport")?.let(ShelfViewport::restore)
        readingFilter = ReadingFilter.entries.firstOrNull { it.name == state?.getString("shelfFilter") }
        libraryFormat = state?.getString("libraryFormat")
        selectedCollectionID = state?.getString("shelfCollection")?.toLongOrNull()
        shelfSelection = state?.getStringArrayList("shelfSelection")?.toMutableSet()
        homeResumeViewport = state?.getString("homeResumeBook")?.let {
            HomeResumeViewport(it, state.getInt("homeResumeOffset"))
        }
        val viewport = state?.getBundle("shelfViewport")?.let(ShelfViewport::restore)
        for (shelfTab in 0..1) {
            state?.getBundle("shelfTabViewport$shelfTab")?.let {
                tabViewports[shelfTab] = ShelfViewport.restore(it)
            }
        }
        val checkpoint = if (state == null && (intent.action == null || intent.action == Intent.ACTION_MAIN)) {
            previewCheckpoint.getString("preview", null)?.let { saved ->
                runCatching { JSONObject(saved) }.getOrNull()?.takeIf { it.optLong("id") > 0 }
            }
        } else null
        val checkpointBook = checkpoint?.optString("book")?.takeIf { it.isNotEmpty() }
        val preview = state?.getBundle("downloadPreview")?.let {
            PreviewResume(it.getLong("id"), it.getInt("page"), it.getInt("offset", -1).takeIf { value -> value >= 0 },
                it.getInt("queueY"), TextEncoding.fromStored(it.getString("encoding")),
                it.getBoolean("keepVerticalRuns"), it.getString("readingLayoutOverride"))
        } ?: checkpoint?.takeIf { checkpointBook == null }?.let {
            PreviewResume(it.getLong("id"), it.optInt("page").coerceAtLeast(0),
                it.optInt("offset", -1).takeIf { value -> value >= 0 },
                it.optInt("queueY").coerceAtLeast(0), TextEncoding.fromStored(it.optString("encoding")),
                it.optBoolean("keepVerticalRuns"), it.optString("readingLayoutOverride").ifEmpty { null })
        }
        val catalogPath = state?.getBundle("catalogNavigation") ?: checkpoint?.optJSONArray("catalog")?.let(::restorePreviewCatalog)
        if (preview != null && catalogPath != null) showingDownloads = false
        downloadReturn = state?.getBundle("downloadReturn")?.let {
            DownloadViewport(it.getLong("jobId"), it.getInt("top"), it.getInt("scrollY"),
                DownloadFocus.entries.firstOrNull { action -> action.name == it.getString("focus") })
        } ?: checkpoint?.takeIf { catalogPath == null }?.let {
            DownloadViewport(it.getLong("id"), it.optInt("queueTop"), it.optInt("queueY"),
                if (checkpointBook == null) DownloadFocus.PREVIEW else DownloadFocus.OPEN_BOOK)
        }
        if (checkpoint != null) tab = 2
        reload()
        val resumeBook = if (state == null && checkpoint == null && intent.action == Intent.ACTION_MAIN &&
            preferences.getBoolean(ShelfDisplaySettings.RESUME_KEY, false)) {
            continuingBooks().firstOrNull()
        } else null
        val resumeViewport = resumeBook?.let(::restoreLibraryReaderShelf)
        showShelf(viewport, preview?.queueY, downloadReturn)
        if (tab == 2 && catalogPage == null && downloadReturn == null) {
            catalogPath?.let(::reopenCatalogNavigation)
        }
        if (state == null && checkpoint == null) {
            if (resumeBook != null) {
                openReader(resumeBook.title, resumeBook, restoredViewport = resumeViewport,
                    migrateVerticalPagination = true) { library.file(resumeBook) }
            } else {
                receive(intent)
            }
            return
        }
        val restoredBookId = state?.getString("book") ?: checkpointBook?.takeIf { id ->
            downloads.records().any { it.id == downloadReturn?.jobId && it.libraryBookId == id }
        }
        val book = books.firstOrNull { it.id == restoredBookId && library.file(it).isFile }
        val job = if (tab == 2 && preview != null) {
            downloads.records().firstOrNull { it.id == preview.id && it.status == DownloadManager.STATUS_SUCCESSFUL }
        } else null
        if (book == null && job == null) {
            downloadReturn = null
            if (checkpoint != null || preview != null) clearDownloadReaderCheckpoint()
            if (preview != null) {
                alert(getString(R.string.download_preview_restore_failed), getString(R.string.download_preview_missing))
            }
            return
        }
        val historyPages = state?.getIntArray("jumpHistoryPages") ?: intArrayOf()
        val historyOffsets = state?.getIntArray("jumpHistoryOffsets") ?: intArrayOf()
        val historyPoints = mutableListOf<ReaderOrigin>()
        if (historyPages.size == historyOffsets.size) {
            historyPages.indices.forEach { index ->
                val fixedOrigin = FixedReaderViewport.restore(state?.getBundle("jumpFixedViewport$index"))
                val restored = state?.getString("jumpOrigin$index")?.let { restoreOriginCheckpoint(JSONObject(it)) }
                val origin = restored ?: ReaderOrigin(historyPages[index], historyOffsets[index].takeIf { it >= 0 },
                    pdfHit = restorePdfMatch(state?.getBundle("jumpPdfMatch$index")), fixedViewport = fixedOrigin,
                    continuousFraction = state?.getFloat("jumpContinuousFraction$index", -1f)?.takeIf { it in 0f..1f })
                historyPoints.add(origin.copy(textMatch = restoreTextMatch(state?.getBundle("jumpTextMatch$index"))))
            }
        }
        checkpoint?.optJSONArray("history")?.let { history ->
            for (index in maxOf(0, history.length() - ReaderJumpHistory.CAPACITY) until history.length()) {
                history.optJSONObject(index)?.let(::restoreOriginCheckpoint)?.let(historyPoints::add)
            }
        }
        val cursor = state?.getInt("jumpCursor", historyPoints.size)
            ?: checkpoint?.optInt("jumpCursor", historyPoints.size) ?: historyPoints.size
        jumpHistory = ReaderJumpHistory(historyPoints, cursor.coerceIn(0, historyPoints.size))
        val restoredTools = state?.getBoolean("readerTools") ?: checkpoint?.optBoolean("tools") ?: false
        dockedContents = state?.getBoolean("readerContents") ?: checkpoint?.optBoolean("contents") ?: false
        directoryViewport = state?.getIntArray("readerDirectoryViewport")?.takeIf { it.size == 2 }
            ?.let { ReaderDirectoryViewport(it[0], it[1]) }
        fixedZoom = (state?.getFloat("fixedZoom", 1f) ?: checkpoint?.optDouble("zoom", 1.0)?.toFloat() ?: 1f)
            .coerceIn(FixedPageView.MIN_ZOOM, FixedPageView.MAX_ZOOM)
        val fixedViewport = FixedReaderViewport.restore(state?.getBundle("fixedViewport"))
            ?: restoreFixedCheckpoint(checkpoint?.optJSONObject("viewport"))
        val pdfMatch = restorePdfMatch(state?.getBundle("pdfMatch"))
            ?: restoreMatchCheckpoint(checkpoint?.optJSONObject("match"))
        val textMatch = restoreTextMatch(state?.getBundle("textMatch"))
        val continuousFraction = (state?.getFloat("continuousFraction", -1f)
            ?: checkpoint?.optDouble("continuousFraction", -1.0)?.toFloat())?.takeIf { it in 0f..1f }
        val continuousViewport = state?.getString("continuousViewport")?.let { restoreOriginCheckpoint(JSONObject(it)) }
            ?: checkpoint?.optJSONObject("continuousViewport")?.let(::restoreOriginCheckpoint)
        if (book != null) {
            cloudShelfReturn = cloudShelf?.takeIf { it.bookId == "${book.format.lowercase()}:${book.id}" }
            openReader(book.title, book, viewport, restoredTools, restoredFixedViewport = fixedViewport,
                restoredPdfMatch = pdfMatch, restoredTextMatch = textMatch, restoredContinuousFraction = continuousFraction,
                restoredContinuousViewport = continuousViewport, restoredFind = savedFind,
                restoredNote = readerNote?.takeIf { it.bookId == book.id }) { library.file(book) }
        } else if (job != null && preview != null) {
            openReader(job.name, null, restoreTools = restoredTools, preview = preview, restoredFixedViewport = fixedViewport,
                restoredPdfMatch = pdfMatch, restoredTextMatch = textMatch, restoredContinuousFraction = continuousFraction,
                restoredContinuousViewport = continuousViewport, restoredFind = savedFind) {
                downloads.copyPreview(job.id, cacheDir)
            }
        }
    }

    private fun reopenCatalogNavigation(state: Bundle) {
        val checkpoints = (0 until state.getInt("count").coerceIn(0, 16)).mapNotNull { index ->
            state.getBundle(index.toString())?.let(CatalogCheckpoint::restore)
        }
        val root = checkpoints.firstOrNull() ?: return
        if (showingDownloads || !sourceState.contains(root.address)) return
        restoringCatalog = checkpoints
        sourcePending = true
        showShelf()
        sourceWorker.execute {
            val reopened = mutableListOf<CatalogPage>()
            var failure: Throwable? = null
            for (checkpoint in checkpoints) {
                if (Thread.currentThread().isInterrupted) return@execute
                val result = runCatching { catalogStore.open(BookSources.address(checkpoint.address)) }
                val catalog = result.getOrNull()
                if (catalog == null) {
                    failure = result.exceptionOrNull()
                    break
                }
                reopened.add(checkpoint.reopen(catalog))
            }
            runOnUiThread {
                if (isDestroyed || isFinishing) return@runOnUiThread
                restoringCatalog = emptyList()
                sourcePending = false
                if (!showingDownloads && sourceState.contains(root.address) && reopened.isNotEmpty()) {
                    catalogBack.addAll(reopened.dropLast(1))
                    catalogPage = reopened.last()
                }
                if (tab == 2 && document == null && !opening) {
                    showShelf()
                    if (!showingDownloads) failure?.let { alert(getString(R.string.sources), sourceLoadError(it)) }
                }
            }
        }
    }

    private fun catalogPath(): List<CatalogCheckpoint> {
        val pages = catalogPage?.let { current -> catalogBack + current }
        return if (pages.isNullOrEmpty()) restoringCatalog
            else if (pages.size <= 16) pages.map(::CatalogCheckpoint)
            else (listOf(pages.first()) + pages.takeLast(15)).map(::CatalogCheckpoint)
    }

    // A restored preview keeps its navigation, never a pending automatic import.
    private fun CatalogCheckpoint.previewCheckpoint() = JSONObject().apply {
        put("address", address)
        put("scrollY", scrollY)
        put("anchorTitle", anchorTitle)
        viewport?.let { put("entryIndex", it.entryIndex).put("top", it.top) }
        returnFocus?.takeIf { it.control.entryTitle.orEmpty().length <= 512 }?.let {
            put("focus", it.control.address).put("title", it.control.entryTitle)
                .put("occurrence", it.control.occurrence).put("mode", it.mode.name)
        }
    }

    private fun restorePreviewCatalog(pages: JSONArray): Bundle? {
        if (pages.length() !in 1..16) return null
        return Bundle().apply {
            putInt("count", pages.length())
            for (index in 0 until pages.length()) {
                val page = pages.optJSONObject(index) ?: return null
                val focus = SourceFocusMode.entries.firstOrNull { it.name == page.optString("mode") }
                val viewport = page.optInt("entryIndex", -1).takeIf { it >= 0 }?.let { CatalogViewport(it, page.optInt("top")) }
                val checkpoint = CatalogCheckpoint(page.optString("address"), page.optInt("scrollY"), viewport,
                    page.optString("anchorTitle").ifEmpty { null }, focus?.let {
                        SourceFocusTarget(SourceControl(page.optString("focus"), page.optString("title").ifEmpty { null },
                            page.optInt("occurrence")), it)
                    })
                putBundle(index.toString(), checkpoint.save())
            }
        }
    }

    private fun saveCatalogNavigation(): Bundle? {
        val checkpoints = catalogPath()
        if (checkpoints.isEmpty()) return null
        return Bundle().apply {
            putInt("count", checkpoints.size)
            checkpoints.forEachIndexed { index, page -> putBundle(index.toString(), page.save()) }
        }
    }

    @Deprecated("Used by Activity to retain navigation across configuration changes")
    override fun onRetainNonConfigurationInstance(): Any? =
        RetainedNavigation(catalogPage?.let { CatalogNavigation(it, catalogBack.toList()) }, retainReaderFind() ?: readerOpenRequest?.find,
            noteEditor?.snapshot() ?: readerOpenRequest?.note, cloudShelfReturn)

    override fun onConfigurationChanged(newConfig: Configuration) {
        val nightModeChanged = (readerUiMode and Configuration.UI_MODE_NIGHT_MASK) !=
            (newConfig.uiMode and Configuration.UI_MODE_NIGHT_MASK)
        val focusedText = if (nightModeChanged) focusedReaderText() else null
        super.onConfigurationChanged(newConfig)
        if (readerUiMode != newConfig.uiMode) {
            val doc = document
            val leaves = (readerBody as? FrameLayout)?.getChildAt(0) as? LinearLayout
            val sameModeType = (readerUiMode and Configuration.UI_MODE_TYPE_MASK) ==
                (newConfig.uiMode and Configuration.UI_MODE_TYPE_MASK)
            if (sameModeType && doc != null && reusableVerticalLeaves(doc, leaves) != null) {
                // Retheme the rendered leaves so Chromium keeps their accessible document tree.
                readerUiMode = newConfig.uiMode
                refreshReaderLayout(reuseVerticalLeaves = true)
            } else if (sameModeType && doc?.plainTextSource != null && focusedText != null) {
                // Keep the window so TalkBack does not choose a new initial focus for the activity.
                readerUiMode = newConfig.uiMode
                restoringReaderTextFocus = focusedText
                refreshReaderLayout()
            } else {
                readerTextFocusBeforeThemeChange = focusedText
                recreate()
            }
            return
        }
        if (document == null && !opening && (shelfScroll != null || sourceScroll != null) &&
            (shelfWindowWidth != newConfig.screenWidthDp || shelfRailWidth != navigationRailWidth())) {
            showShelf(captureShelf(), sourceY = sourceScroll?.scrollY)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        receive(intent)
    }

    override fun onSaveInstanceState(out: Bundle) {
        if (encodingChanging) current?.id?.let { encodingSwitches[it]?.preserveForRestore = true }
        out.putString("annotationExportBook", annotationExportBookId)
        out.putInt("tab", tab)
        out.putInt("subscriptionsScrollY", subscriptionsScrollY)
        subscriptionReturnFocus?.save()?.let { out.putBundle("subscriptionReturnFocus", it) }
        out.putInt("downloadsScrollY", downloadsScrollY)
        saveCatalogNavigation()?.let { out.putBundle("catalogNavigation", it) }
        out.putFloat("fixedZoom", fixedZoom)
        val fixedViewport = captureFixedViewport()
        val textViewport = if (fixedViewport == null) captureTextViewport() else null
        if (fixedViewport != null) out.putBundle("fixedViewport", fixedViewport.save())
        else textViewport?.let { out.putString("continuousViewport", it.saveCheckpoint().toString()) }
        pdfSearchHit?.let { out.putBundle("pdfMatch", it.saveMatch()) }
        textSearchMatch.saveTextMatch()?.let { out.putBundle("textMatch", it) }
        out.putString("book", current?.id ?: pendingOpenId)
        out.putInt("readerNightMode", readerUiMode and Configuration.UI_MODE_NIGHT_MASK)
        val focusedText = readerTextFocusBeforeThemeChange?.takeIf { it.first == current?.id } ?: focusedReaderText()
        focusedText?.let { out.putString("readerFocusedText", it.second) }
        out.putInt("readerWidthDp", resources.configuration.screenWidthDp)
        val verticalFocus = if (hasWindowFocus()) captureVerticalReadingFocus()
            else verticalReadingFocusBeforeWindowLoss?.takeIf {
                it.book == current?.id && it.viewport == (document as? Epub)?.screenText?.offset(page, readerSourceOffset)
            }
        verticalFocus?.let { out.putBundle("readerVerticalFocus", it.save()) }
        out.putString("shelfQuery", query)
        out.putBoolean("shelfFavorites", favorites)
        out.putBoolean("seriesMode", seriesMode)
        out.putString("seriesKey", selectedSeriesKey)
        out.putString("seriesOverviewQuery", seriesOverviewQuery)
        seriesOverviewViewport?.let { out.putBundle("seriesOverviewViewport", it.save()) }
        out.putString("shelfFilter", readingFilter?.name)
        out.putString("libraryFormat", libraryFormat)
        out.putString("shelfCollection", selectedCollectionID?.toString())
        shelfSelection?.let { out.putStringArrayList("shelfSelection", ArrayList(it)) }
        homeResumeViewport?.let {
            out.putString("homeResumeBook", it.bookId)
            out.putInt("homeResumeOffset", it.offset)
        }
        out.putBoolean("readerTools", tools)
        out.putBoolean("readerContents", dockedContents)
        directoryViewport?.let { out.putIntArray("readerDirectoryViewport", intArrayOf(it.chapter, it.center)) }
        val viewport = if (document != null) readerReturn else captureShelf(openingBookId = pendingOpenId) ?: readerReturn
        viewport?.let { out.putBundle("shelfViewport", it.save()) }
        for ((shelfTab, saved) in tabViewports) out.putBundle("shelfTabViewport$shelfTab", saved.save())
        downloadReturn?.let { viewport ->
            out.putBundle("downloadReturn", Bundle().apply {
                putLong("jobId", viewport.jobId)
                putInt("top", viewport.top)
                putInt("scrollY", viewport.scrollY)
                putString("focus", viewport.focus?.name)
            })
        }
        previewResume?.let { preview ->
            out.putBundle("downloadPreview", Bundle().apply {
                putLong("id", preview.id)
                putString("encoding", preview.encoding.name)
                putBoolean("keepVerticalRuns", preview.keepVerticalRunsTogether)
                putString("readingLayoutOverride", preview.readingLayoutOverride)
                putInt("page", if (document == null) preview.page else page)
                putInt("offset", (if (document == null) preview.offset else textViewport?.sourceOffset ?: readerSourceOffset) ?: -1)
                putInt("queueY", preview.queueY)
            })
        }
        out.putInt("jumpCursor", jumpHistory.cursor)
        out.putIntArray("jumpHistoryPages", jumpHistory.points.map { it.page }.toIntArray())
        out.putIntArray("jumpHistoryOffsets", jumpHistory.points.map { it.sourceOffset ?: -1 }.toIntArray())
        jumpHistory.points.forEachIndexed { index, origin ->
            out.putString("jumpOrigin$index", origin.saveCheckpoint().toString())
            origin.textMatch.saveTextMatch()?.let { out.putBundle("jumpTextMatch$index", it) }
        }
        super.onSaveInstanceState(out)
    }

    override fun onResume() {
        super.onResume()
        cloudAccountPanel.value.resume()
        cloudAccountPanel.value.refreshIntegratedShelf(syncMetadata = document == null && !opening)
        val clockChanges = IntentFilter(Intent.ACTION_TIME_CHANGED).apply {
            addAction(Intent.ACTION_DATE_CHANGED)
            addAction(Intent.ACTION_TIMEZONE_CHANGED)
        }
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(shelfClockChanges, clockChanges, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(shelfClockChanges, clockChanges)
        }
        val highContrast = usesHighContrast()
        if (appliedHighContrast != highContrast) {
            appliedHighContrast = highContrast
            if (document != null) {
                // Keep the open document and its live search results while refreshing its colors.
                refreshReaderLayout()
            } else if (!opening) {
                showShelf(captureShelf(), sourceY = sourceScroll?.scrollY ?: 0)
            }
        }
        foreground = true
        renewReadingDisplay()
        readingHandler.removeCallbacks(readingTick)
        readingHandler.post(readingTick)
        readingHandler.removeCallbacks(periodicCloudRefresh)
        readingHandler.postDelayed(periodicCloudRefresh, 60_000)
        refreshShelfArrivals()
        resumeDownloadMonitor = true
        scheduleDownloadCheck()
    }

    override fun onPause() {
        cancelHistoryPresses()
        if (cloudAccountPanel.isInitialized()) cloudAccountPanel.value.pause()
        abandonCatalogDownload()
        foreground = false
        cancelReaderFindStep()
        stopReadingDisplay()
        cancelReaderFontPinch()
        unregisterReceiver(shelfClockChanges)
        saveLibraryReaderViewport()
        saveDownloadReaderCheckpoint()
        sampleReading()
        readingHandler.removeCallbacks(readingTick)
        readingHandler.removeCallbacks(periodicCloudRefresh)
        readingHandler.removeCallbacks(shelfExpiry)
        readingHandler.removeCallbacks(downloadPoll)
        super.onPause()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        if (!hasFocus) cancelHistoryPresses()
        verticalReadingFocusBeforeWindowLoss = if (hasFocus) null else captureVerticalReadingFocus()
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus && document != null) cancelReaderFontPinch()
        if (hasFocus) {
            renewReadingDisplay()
            updateReaderFindControls()
        } else {
            stopReadingDisplay()
            cancelReaderFindStep()
        }
        sampleReading()
    }

    override fun onActionModeStarted(mode: ActionMode) {
        super.onActionModeStarted(mode)
        readerFindSelectionMode = mode
        cancelReaderFindStep()
    }

    override fun onActionModeFinished(mode: ActionMode) {
        super.onActionModeFinished(mode)
        if (readerFindSelectionMode === mode) readerFindSelectionMode = null
        updateReaderFindControls()
    }

    override fun onUserInteraction() {
        super.onUserInteraction()
        restoringVerticalReadingFocus = null
    }

    private fun renewReadingDisplay() {
        if (!foreground || !hasWindowFocus() || document == null ||
            !preferences.getBoolean("reading-display-awake", false)) return
        if (displayReleasePending) {
            readingHandler.removeCallbacks(releaseReadingDisplay)
        } else {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
        displayReleasePending = readingHandler.postDelayed(releaseReadingDisplay, 10 * 60_000L)
        if (!displayReleasePending) releaseReadingDisplay.run()
    }

    private fun stopReadingDisplay() {
        if (!displayReleasePending) return
        readingHandler.removeCallbacks(releaseReadingDisplay)
        releaseReadingDisplay.run()
    }

    private fun scheduleDownloadCheck() {
        if (!foreground) return
        readingHandler.removeCallbacks(downloadPoll)
        readingHandler.postDelayed(downloadPoll, 750)
    }

    private fun checkDownloads() {
        if (!foreground || downloadPollRunning) return
        downloadPollRunning = true
        val request = catalogDownload
        worker.execute {
            val snapshot = runCatching { downloads.snapshot() }.getOrNull()
            runOnUiThread {
                downloadPollRunning = false
                if (!foreground || isDestroyed || isFinishing) return@runOnUiThread
                if (snapshot == null) {
                    if (catalogDownload != null) scheduleDownloadCheck()
                    return@runOnUiThread
                }
                val (checked, active) = snapshot
                if (request != null && request === catalogDownload && !request.importing) {
                    finishCatalogDownload(request, checked.firstOrNull { it.id == request.id })
                }
                if (tab == 2 && sourceCatalog == null && showingDownloads && document == null &&
                    !opening && checked != renderedDownloads) {
                    showShelf(sourceY = sourceScroll?.scrollY ?: 0)
                }
                if (resumeDownloadMonitor && active) DownloadMonitorService.start(this)
                resumeDownloadMonitor = false
                if (active || catalogDownload != null) scheduleDownloadCheck()
            }
        }
    }

    private fun sampleReading() {
        val book = current
        val active = foreground && hasWindowFocus() && document != null && book != null &&
            goals.enabled && (book.format != "PDF" || goals.countPdf)
        goals.record(readingClock.sample(active, SystemClock.elapsedRealtime(), ZonedDateTime.now()))
    }

    override fun onDestroy() {
        readingHandler.removeCallbacks(automaticReadingSync)
        noteEditor?.dismiss()
        if (cloudAccountPanel.isInitialized()) cloudAccountPanel.value.close()
        readerOpenRequest?.cancelled = true
        cancelReaderFindStep()
        stopReadingDisplay()
        contentsDialog?.dismiss()
        pageThumbnailDialog?.dismiss()
        illustrationDialog?.dismiss()
        encodingProgress?.dismiss()
        clearMeasuredText()
        document?.close()
        document = null
        previewFile?.delete()
        worker.shutdown()
        measuredTextWorker.shutdownNow()
        sourceWorker.shutdownNow()
        coverWorker.shutdownNow()
        super.onDestroy()
    }

    @Suppress("DEPRECATION")
    @Deprecated("Framework fallback before Android 13")
    override fun onBackPressed() {
        if (!handleBack()) super.onBackPressed()
    }

    override fun onKeyShortcut(keyCode: Int, event: KeyEvent): Boolean {
        if (keyCode == KeyEvent.KEYCODE_D && current != null && document != null && hasWindowFocus() &&
            currentFocus !is EditText) {
            val toggle = event.hasModifiers(KeyEvent.META_CTRL_ON)
            val list = event.hasModifiers(KeyEvent.META_CTRL_ON or KeyEvent.META_SHIFT_ON)
            if (toggle || list) {
                if (event.repeatCount == 0) {
                    if (toggle) toggleReaderBookmark() else showMarks(R.string.annotation_bookmarks)
                }
                return true
            }
        }
        if (keyCode == KeyEvent.KEYCODE_F && event.hasModifiers(KeyEvent.META_CTRL_ON) &&
            hasWindowFocus() && currentFocus !is EditText && !opening && !importingPreview) {
            when {
                document != null -> if (event.repeatCount == 0) findText()
                tab == 0 || (tab == 1 && shelfSelection == null) -> if (event.repeatCount == 0) search()
                else -> return super.onKeyShortcut(keyCode, event)
            }
            return true
        }
        return super.onKeyShortcut(keyCode, event)
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (importingPreview) return true
        val doc = document ?: return super.dispatchKeyEvent(event)
        if (event.keyCode == KeyEvent.KEYCODE_G && event.hasModifiers(KeyEvent.META_CTRL_ON or KeyEvent.META_SHIFT_ON) &&
            hasWindowFocus() && currentFocus !is EditText && !opening && doc is Epub && doc.glossary.isNotEmpty()) {
            if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) showGlossary(doc)
            return true
        }
        if (event.keyCode == KeyEvent.KEYCODE_F3 && currentFocus !is EditText &&
            (event.hasNoModifiers() || event.hasModifiers(KeyEvent.META_SHIFT_ON)) &&
            readerFindControls?.isShown == true && hasWindowFocus()) {
            if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                stepReaderFind(if (event.isShiftPressed) -1 else 1)
            }
            return true
        }
        if (event.keyCode == KeyEvent.KEYCODE_PAGE_UP || event.keyCode == KeyEvent.KEYCODE_PAGE_DOWN) {
            val key = event.deviceId to event.keyCode
            if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                historyPresses.remove(key)
                if (event.hasModifiers(KeyEvent.META_ALT_ON) && currentFocus !is EditText && hasWindowFocus()) {
                    historyPresses[key] = HistoryPress.ACTIVE
                }
            }
            val press = historyPresses[key]
            if (press != null) {
                if (event.action == KeyEvent.ACTION_UP) {
                    // Focus loss can synthesize a cancelled up before the physical release.
                    // Consume that later release even if Alt is no longer held.
                    if (event.isCanceled) {
                        historyPresses[key] = HistoryPress.CANCELLED
                        return true
                    }
                    historyPresses.remove(key)
                    if (press == HistoryPress.ACTIVE && currentFocus !is EditText && hasWindowFocus()) {
                        revisitJump(event.keyCode == KeyEvent.KEYCODE_PAGE_DOWN)
                    }
                }
                return true
            }
        }
        if (!event.hasNoModifiers() || currentFocus is EditText) return super.dispatchKeyEvent(event)
        when (event.keyCode) {
            KeyEvent.KEYCODE_PAGE_UP, KeyEvent.KEYCODE_PAGE_DOWN -> {
                if (event.action == KeyEvent.ACTION_UP && !event.isCanceled) {
                    val forward = event.keyCode == KeyEvent.KEYCODE_PAGE_DOWN
                    if (usesMeasuredText(doc, readerLayout)) turnMeasuredText(doc, readerLayout, forward)
                    else go(turnReader(doc, readerLayout, forward))
                }
                return true
            }
            KeyEvent.KEYCODE_ESCAPE -> if (tools || dockedContentsWidth > 0) {
                if (event.action == KeyEvent.ACTION_UP && !event.isCanceled) handleBack()
                return true
            }
        }
        return super.dispatchKeyEvent(event)
    }

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        if (importingPreview) return true
        if (event.actionMasked == MotionEvent.ACTION_DOWN && document != null) {
            renewReadingDisplay()
            goals.record(readingClock.interaction(SystemClock.elapsedRealtime(), ZonedDateTime.now()))
        }
        val doc = document
        if (dispatchReaderFontPinch(event, doc)) return true
        if (doc == null || ((doc.hasFixedPages || !(doc as? Epub)?.fixedSheets.isNullOrEmpty()) && fixedZoom > 1f)) {
            readerSwipe = null
            return super.dispatchTouchEvent(event)
        }
        val epub = doc as? Epub
        val authoredFlow = epub?.let { effectiveEpubFlow(it, page) }
        val paging = readerLayout != ReaderLayout.CONTINUOUS || authoredFlow == EpubReadingFlow.SCROLLED_DOCUMENT
        if (event.actionMasked == MotionEvent.ACTION_DOWN) {
            inlineReaderActionActivated = false
            val body = readerBody
            val toolbar = findViewById<View>(TOOLS_ID)
            fun readerInteractiveLeaf(view: View): View? {
                if (!containsTouch(view, event, 0)) return null
                if (view is ReaderTextBlock && view.hasInlineNotes) {
                    val origin = IntArray(2).also(view::getLocationOnScreen)
                    if (view.inlineNoteAt(event.rawX - origin[0], event.rawY - origin[1]) != null) return view
                }
                if (view is VerticalPublicationWebView || view is InlineEpubArtworkButton &&
                    view.hitsArtwork(event.rawX, event.rawY) || view is FixedPageView &&
                    view.hitsSavedAnnotation(event.rawX, event.rawY) || view is FixedPublicationView &&
                    (view.selectionActive || view.hitsSavedAnnotation(event.rawX, event.rawY))) return view
                if (view is ViewGroup) {
                    for (index in view.childCount - 1 downTo 0) {
                        readerInteractiveLeaf(view.getChildAt(index))?.let { return it }
                    }
                }
                return null
            }
            readerSwipe = if (body != null && containsTouch(body, event, 0) &&
                (toolbar == null || !containsTouch(toolbar, event, 0)) &&
                readerFindControls?.let { !containsTouch(it, event, 0) } != false &&
                guideGrip?.let { !containsTouch(it, event, 0) } != false) {
                val origin = IntArray(2).also(body::getLocationOnScreen)
                val localX = event.rawX - origin[0]
                val fraction = localX / body.width.coerceAtLeast(1)
                val touchedLeaf = readerInteractiveLeaf(body)
                val leaf = touchedLeaf as? VerticalPublicationWebView
                val fixedPublication = touchedLeaf as? FixedPublicationView
                val rightToLeft = pageTurnIsRightToLeft(doc)
                val canPanLeft = leaf?.canPanColumns(-1) == true
                val canPanRight = leaf?.canPanColumns(1) == true
                val edge = if (paging && touchedLeaf !is InlineEpubArtworkButton && touchedLeaf !is FixedPageView &&
                    touchedLeaf !is ReaderTextBlock && fixedPublication == null &&
                    (leaf == null || !canPanLeft && !canPanRight && leaf.allowsEdgeTap)) {
                    pageEdgeTurn(localX, body.width.toFloat(), dp(24).toFloat(),
                        rightToLeft, preferences.getBoolean("reader_both_edges_advance", false))
                } else null
                // A swipe at the wrong end of a scrollable column range must not skip the remaining text.
                val scrollOnly = leaf != null && (leaf.rightToLeft != rightToLeft && (canPanLeft || canPanRight))
                val selection = (body.findFocus() as? TextView)?.takeIf { it.isTextSelectable && it.hasSelection() }
                when {
                    fixedPublication?.selectionActive == true -> null
                    leaf != null && (!leaf.readyForPageTurn || scrollOnly) -> null
                    selection != null && edge == null -> null
                    else -> ReaderSwipe(
                        event.rawX, event.rawY, event.eventTime, edge, rightToLeft, canPanLeft, canPanRight,
                        fraction in 0.33f..0.67f && fixedPublication == null && (leaf?.allowsToolTap != false), selection, leaf
                    )
                }
            } else null
        }
        val swipe = readerSwipe ?: return super.dispatchTouchEvent(event)
        val dx = event.rawX - swipe.x
        val dy = event.rawY - swipe.y
        when (event.actionMasked) {
            MotionEvent.ACTION_MOVE -> {
                if (swipe.intercepted) return true
                val threshold = dp(34).toFloat()
                if (kotlin.math.abs(dy) >= threshold && kotlin.math.abs(dy) >= kotlin.math.abs(dx) ||
                    event.eventTime - swipe.time >= ViewConfiguration.getLongPressTimeout()) {
                    readerSwipe = null
                } else if (paging && swipe.textSelection == null &&
                    horizontalPageTurn(dx, dy, threshold, swipe.rightToLeft, swipe.canPanLeft, swipe.canPanRight) != null) {
                    swipe.intercepted = true
                    val cancellation = MotionEvent.obtain(event)
                    cancellation.action = MotionEvent.ACTION_CANCEL
                    try { super.dispatchTouchEvent(cancellation) } finally { cancellation.recycle() }
                    return true
                }
            }
            MotionEvent.ACTION_UP -> {
                readerSwipe = null
                if (swipe.intercepted) {
                    horizontalPageTurn(dx, dy, dp(55).toFloat(), swipe.rightToLeft, swipe.canPanLeft, swipe.canPanRight)?.let { forward ->
                        performReaderTurn(doc, readerLayout, forward)
                    }
                    return true
                }
                val slop = ViewConfiguration.get(this).scaledTouchSlop
                val tap = kotlin.math.abs(dx) < slop && kotlin.math.abs(dy) < slop &&
                    event.eventTime - swipe.time < ViewConfiguration.getLongPressTimeout()
                val edge = swipe.edge
                if (edge != null && tap) {
                    swipe.verticalLeaf?.takeIf { it.hasIllustrations || it.hasInlineNotes }?.let { leaf ->
                        val layout = readerLayout
                        val tappedPage = page
                        super.dispatchTouchEvent(event)
                        leaf.afterUnlinkedTap(event.rawX, event.rawY) {
                            if (document === doc && page == tappedPage && readerLayout == layout && !inlineReaderActionActivated) {
                                performReaderTurn(doc, layout, edge)
                            }
                        }
                        return true
                    }
                    val cancellation = MotionEvent.obtain(event)
                    cancellation.action = MotionEvent.ACTION_CANCEL
                    try { super.dispatchTouchEvent(cancellation) } finally { cancellation.recycle() }
                    if (swipe.textSelection != null) {
                        readerTextSelection?.finish()
                        val selectedText = swipe.textSelection.text as? Spannable
                        if (selectedText != null) android.text.Selection.removeSelection(selectedText)
                        swipe.textSelection.clearFocus()
                    } else {
                        performReaderTurn(doc, readerLayout, edge)
                    }
                    return true
                }
                if (swipe.centerTap && tap) {
                    val handled = super.dispatchTouchEvent(event)
                    if (document !== doc || inlineReaderActionActivated) return handled
                    val leaf = swipe.verticalLeaf
                    if (leaf == null) {
                        toggleReadingTools()
                    } else {
                        val tappedPage = page
                        leaf.afterUnlinkedTap(event.rawX, event.rawY) {
                            if (document === doc && page == tappedPage && !inlineReaderActionActivated) toggleReadingTools()
                        }
                    }
                    return true
                }
            }
            MotionEvent.ACTION_POINTER_DOWN, MotionEvent.ACTION_CANCEL -> {
                readerSwipe = null
                if (swipe.intercepted) return true
            }
        }
        return super.dispatchTouchEvent(event)
    }

    private fun dispatchReaderFontPinch(event: MotionEvent, doc: NativeDocument?): Boolean {
        val body = readerBody as? FrameLayout
        val flowable = doc?.plainTextSource != null ||
            doc is Epub && doc.fixedSheets.isEmpty() && page in 0 until doc.pageCount && doc.isReflowable(page)
        val target = body.takeIf { flowable }
        return readerFontPinch.dispatch(event, target, { preferences.getInt(ReaderDisplaySettings.FONT_SIZE_KEY, 21) },
            insideBody = { index ->
                val rect = Rect()
                fun hit(view: View?): Boolean = view?.isShown == true && view.getGlobalVisibleRect(rect) &&
                    rect.contains(event.getX(index).toInt(), event.getY(index).toInt())
                hit(target) && !hit(findViewById(TOOLS_ID)) && !hit(readerFindControls) && !hit(guideGrip)
            }, cancelChild = {
                if (readerSwipe?.intercepted != true) {
                    val cancellation = MotionEvent.obtain(event)
                    cancellation.action = MotionEvent.ACTION_CANCEL
                    try { super.dispatchTouchEvent(cancellation) } finally { cancellation.recycle() }
                }
                readerSwipe = null
                pendingMeasuredForward = null
                continuousPages?.smoothScrollBy(0, 0)
                readerFontRevision++
            }, indicator = {
                label("", 17, bold = true).apply {
                    importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
                    background = rounded(palette.selected, 16)
                    setPadding(dp(16), dp(8), dp(16), dp(8))
                }
            }, commit = { size ->
                if (target != null && doc != null) commitReaderFontSize(target, doc, size)
            })
    }

    private fun cancelReaderFontPinch() {
        readerFontRevision++
        readerFontPinch.cancel()
    }

    private fun commitReaderFontSize(body: FrameLayout, doc: NativeDocument, size: Int) {
        val revision = readerFontRevision
        fun isCurrent() = revision == readerFontRevision && readerBody === body && document === doc &&
            body.isAttachedToWindow
        body.postOnAnimation {
            if (!isCurrent()) return@postOnAnimation
            val vertical = body.getChildAt(0) as? VerticalPublicationWebView
            val reflow = { if (isCurrent()) refreshReaderTypography(size) }
            if (vertical == null) reflow() else vertical.settleSourceBeforeReflow(::isCurrent, reflow)
        }
    }

    private fun containsTouch(view: View, event: MotionEvent, horizontalInset: Int): Boolean {
        if (!view.isShown) return false
        val rect = Rect()
        if (!view.getLocalVisibleRect(rect)) return false
        val origin = IntArray(2).also(view::getLocationOnScreen)
        // The local rectangle includes scroll offsets, while raw touches use screen coordinates.
        rect.offset(origin[0] - view.scrollX, origin[1] - view.scrollY)
        rect.inset(horizontalInset, 0)
        return rect.contains(event.rawX.toInt(), event.rawY.toInt())
    }

    private fun handleBack(): Boolean {
        if (cloudQueue != null) { closeCloudQueue(); return true }
        if (importingPreview) return true
        when {
            opening -> cancelReaderOpen()
            dockedContentsWidth > 0 -> toggleDockedContents()
            document != null && tools -> {
                tools = false
                updateTools(findViewById(TOOLS_ID))
            }
            document != null -> leaveReader()
            tab == 2 && catalogPage != null -> {
                abandonCatalogDownload()
                val parent = catalogBack.removeLastOrNull()
                catalogPage = parent
                val focus = if (parent == null) subscriptionReturnFocus.also { subscriptionReturnFocus = null }
                    else parent.returnFocus.also { parent.returnFocus = null }
                showShelf(sourceFocus = focus)
            }
            tab == 1 && shelfSelection != null -> finishShelfSelection()
            tab == 1 && seriesMode && selectedSeriesKey != null -> showSeriesOverview()
            tab != 0 -> switchMainTab(0)
            else -> return false
        }
        return true
    }

    private fun updateSystemBack() {
        if (android.os.Build.VERSION.SDK_INT < 33) return
        val intercept = cloudQueue != null || opening || importingPreview || document != null || tab != 0
        if (intercept == backRegistered) return
        if (intercept) {
            onBackInvokedDispatcher.registerOnBackInvokedCallback(android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT, readerBack)
        } else {
            onBackInvokedDispatcher.unregisterOnBackInvokedCallback(readerBack)
        }
        backRegistered = intercept
    }

    private val periodicCloudRefresh = object : Runnable {
        override fun run() {
            if (!foreground) return
            if (document == null && !opening && cloudAccountPanel.isInitialized()) {
                cloudAccountPanel.value.refreshIntegratedShelf(syncMetadata = true)
            }
            readingHandler.postDelayed(this, 60_000)
        }
    }

    private val automaticReadingSync = Runnable {
        if (foreground && document == null && !opening && cloudAccountPanel.isInitialized()) {
            cloudAccountPanel.value.refreshIntegratedShelf(syncMetadata = true)
        }
    }

    private fun reload(syncChanges: Boolean = true) {
        val previous = books
        books = library.books()
        if (syncChanges && previous != books && cloudAccountPanel.isInitialized()) {
            readingHandler.removeCallbacks(automaticReadingSync)
            readingHandler.postDelayed(automaticReadingSync, 2000)
        }
    }

    internal fun refreshTransferredBooks() {
        // The import may finish after the user has left the download queue or account panel.
        reload(syncChanges = false)
        if (document != null || opening || (tab == 2 && (sourceCatalog != null || !showingDownloads))) return
        showShelf(captureShelf(), sourceY = sourceScroll?.scrollY)
    }

    private fun refreshShelfArrivals() {
        if (document != null || tab == 2 || !foreground) return
        val previous = shelfSnapshotTime ?: return
        val now = System.currentTimeMillis()
        val periodChanged = tab == 0 && homeGoalPeriod != ReadingGoals.Period()
        if (periodChanged || books.any { ShelfArrivals.isNew(it, previous) != ShelfArrivals.isNew(it, now) }) {
            showShelf(captureShelf())
            if (periodChanged) refreshGoalDetails?.invoke()
        } else {
            scheduleShelfArrivalChange(now)
        }
    }

    private fun scheduleShelfArrivalChange(now: Long) {
        readingHandler.removeCallbacks(shelfExpiry)
        if (!foreground || tab == 2) return
        val midnight = if (tab == 0) homeGoalPeriod?.nextMidnightMillis else null
        listOfNotNull(ShelfArrivals.nextChange(books, now), midnight).minOrNull()?.let { deadline ->
            readingHandler.postDelayed(shelfExpiry, (deadline - now).coerceAtLeast(1))
        }
    }

    private fun captureShelf(openingBookId: String? = null): ShelfViewport? {
        val list = shelfScroll ?: return pendingVolumeViewport
        val first = list.firstVisiblePosition
        val firstChild = list.getChildAt(0) ?: return null
        if (first == 0 || shelfEntryIDs.isEmpty()) {
            return ShelfViewport(first, firstChild.top, shelfSeriesKeys.getOrNull(first - 1), openingBookId)
        }
        val firstIndex = (first - 1) * shelfColumns
        if (firstIndex !in shelfEntryIDs.indices) return ShelfViewport(first, firstChild.top, null, openingBookId)
        val excluded = openingBookId?.let { id -> shelfItems.firstOrNull { it.id == id } }
            ?.takeIf(shelfOpeningReorders)?.id
        val anchor = shelfEntryIDs.subList(firstIndex, minOf(shelfEntryIDs.size, firstIndex + shelfColumns))
            .firstOrNull { it != excluded }
        if (anchor != null) return ShelfViewport(first, firstChild.top, anchor, openingBookId)
        val next = shelfEntryIDs.getOrNull(firstIndex + shelfColumns)
        val nextView = list.getChildAt(1)
        return if (next != null && nextView != null) ShelfViewport(first + 1, nextView.top, next, openingBookId)
            else ShelfViewport(first, firstChild.top, null, openingBookId)
    }

    private fun continuingBooks() = books.filter { it.opened > 0 && it.showsInContinue && library.file(it).isFile }
        .sortedByDescending(::cloudReadTime)

    private fun restoreLibraryReaderShelf(book: Book): ShelfViewport? {
        val stored = preferences.getString("last_reader_shelf", null) ?: return null
        val checkpoint = runCatching { JSONObject(stored) }.getOrNull() ?: return null
        if (checkpoint.optString("book") != book.id) return null
        tab = 1
        query = checkpoint.optString("query", "")
        favorites = checkpoint.optBoolean("favorites")
        seriesMode = checkpoint.optBoolean("series")
        selectedSeriesKey = checkpoint.optString("seriesKey", "").takeIf { seriesMode && it.isNotEmpty() }
        seriesOverviewQuery = if (selectedSeriesKey == null) "" else checkpoint.optString("seriesOverviewQuery", "")
        seriesOverviewViewport = checkpoint.optJSONObject("seriesOverviewViewport")?.takeIf { selectedSeriesKey != null }?.let {
            ShelfViewport(it.optInt("row").coerceAtLeast(0), it.optInt("top"), it.optString("anchor", "").takeIf(String::isNotEmpty))
        }
        readingFilter = ReadingFilter.entries.firstOrNull { it.name == checkpoint.optString("filter") }
        libraryFormat = checkpoint.optString("format", "").takeIf(String::isNotEmpty)
        selectedCollectionID = checkpoint.optLong("collection").takeIf { id ->
            id > 0 && library.collections().any { it.id == id }
        }
        val anchor = checkpoint.optString("anchor", "").takeIf(String::isNotEmpty)
        return ShelfViewport(checkpoint.optInt("row").coerceAtLeast(0), checkpoint.optInt("top"), anchor, book.id)
    }

    private fun saveLibraryReaderShelf(book: Book) {
        val editor = preferences.edit()
        if (tab == 1) {
            val checkpoint = JSONObject().put("book", book.id).put("query", query)
                .put("favorites", favorites).put("series", seriesMode).put("seriesKey", selectedSeriesKey)
                .put("seriesOverviewQuery", seriesOverviewQuery)
                .put("seriesOverviewViewport", seriesOverviewViewport?.let {
                    JSONObject().put("row", it.row).put("top", it.top).put("anchor", it.anchorId)
                })
                .put("filter", readingFilter?.name).put("format", libraryFormat).put("collection", selectedCollectionID)
                .put("row", readerReturn?.row).put("top", readerReturn?.top).put("anchor", readerReturn?.anchorId)
            editor.putString("last_reader_shelf", checkpoint.toString())
        } else {
            editor.remove("last_reader_shelf")
        }
        editor.apply()
    }

    private var cloudQueue: View? = null
    private var queueFilter: CloudSyncTask.Category? = null

    private fun attachCloudQueue(page: View) {
        val content = findViewById<FrameLayout>(android.R.id.content)
        (page.parent as? ViewGroup)?.removeView(page)
        for (index in 0 until content.childCount) {
            content.getChildAt(index).importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
        }
        // Leave the system bar area to the underlying activity instead of painting
        // a sibling page over it. Legacy windows may already exclude those bars.
        fun applyInsets(bounds: FrameLayout.LayoutParams, insets: WindowInsets?) {
            val contentOrigin = IntArray(2)
            val decor = window.decorView
            val decorOrigin = IntArray(2)
            content.getLocationInWindow(contentOrigin)
            decor.getLocationInWindow(decorOrigin)
            val left = (contentOrigin[0] - decorOrigin[0]).coerceAtLeast(0)
            val top = (contentOrigin[1] - decorOrigin[1]).coerceAtLeast(0)
            val right = (decor.width - content.width - left).coerceAtLeast(0)
            val bottom = (decor.height - content.height - top).coerceAtLeast(0)
            @Suppress("DEPRECATION")
            bounds.setMargins(((insets?.systemWindowInsetLeft ?: 0) - left).coerceAtLeast(0),
                ((insets?.systemWindowInsetTop ?: 0) - top).coerceAtLeast(0),
                ((insets?.systemWindowInsetRight ?: 0) - right).coerceAtLeast(0),
                ((insets?.systemWindowInsetBottom ?: 0) - bottom).coerceAtLeast(0))
        }
        val bounds = FrameLayout.LayoutParams(-1, -1)
        applyInsets(bounds, content.rootWindowInsets)
        content.addView(page, bounds)
        page.setOnApplyWindowInsetsListener { view, insets ->
            val next = FrameLayout.LayoutParams(-1, -1)
            applyInsets(next, content.rootWindowInsets)
            val current = view.layoutParams as FrameLayout.LayoutParams
            if (current.leftMargin != next.leftMargin || current.topMargin != next.topMargin ||
                current.rightMargin != next.rightMargin || current.bottomMargin != next.bottomMargin) {
                view.layoutParams = next
            }
            insets
        }
        page.requestApplyInsets()
    }

    private fun closeCloudQueue() {
        val content = findViewById<FrameLayout>(android.R.id.content)
        cloudQueue?.let(content::removeView)
        cloudQueue = null
        cloudAccountPanel.value.queueChanged = null
        for (index in 0 until content.childCount) {
            content.getChildAt(index).importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_AUTO
        }
        updateSystemBack()
    }

    private fun showCloudHistory(book: CloudOriginal) {
        if (cloudQueue != null) return
        val panel = cloudAccountPanel.value
        val page = column().apply {
            setBackgroundColor(palette.canvas)
            isClickable = true
            tag = "sync-history-page"
        }
        page.addView(row().apply {
            addView(button(getString(R.string.back)) { closeCloudQueue() })
            addView(label(getString(R.string.cloud_history), 20, true), LinearLayout.LayoutParams(0, -2, 1f))
        })
        val body = column().apply { setPadding(dp(16), dp(8), dp(16), dp(24)) }
        page.addView(ScrollView(this).apply {
            val width = if (resources.configuration.screenWidthDp >= 840) dp(760) else -1
            addView(body, FrameLayout.LayoutParams(width, -2, Gravity.CENTER_HORIZONTAL))
            addOnLayoutChangeListener { _, left, _, right, _, oldLeft, _, oldRight, _ ->
                if (right - left == oldRight - oldLeft) return@addOnLayoutChangeListener
                val targetWidth = if (right - left >= dp(840)) dp(760) else -1
                val params = body.layoutParams as FrameLayout.LayoutParams
                if (params.width != targetWidth) {
                    params.width = targetWidth
                    body.layoutParams = params
                }
            }
        }, LinearLayout.LayoutParams(-1, 0, 1f))
        cloudQueue = page
        attachCloudQueue(page)
        updateSystemBack()

        fun heading() {
            body.removeAllViews()
            val identical = panel.integratedShelf?.books.orEmpty().count {
                it.book.title == book.title && it.book.id.substringBefore(':') == book.id.substringBefore(':')
            } > 1
            val title = if (identical) book.title + " · " + book.id.substringAfter(':').take(8) else book.title
            body.addView(label(title, 20, true))
        }
        fun displayPosition(anchor: CloudReadingAnchor, percent: Double?): String {
            val location = when (anchor) {
                is CloudReadingAnchor.Txt -> getString(R.string.cloud_queue_text_position, anchor.offset)
                is CloudReadingAnchor.Chapter -> getString(R.string.cloud_queue_chapter_position, anchor.chapter + 1, anchor.offset)
                is CloudReadingAnchor.Pdf -> getString(R.string.cloud_queue_page_position, anchor.page)
            }
            return if (percent == null) location else "$location · ${java.text.NumberFormat.getPercentInstance().format(percent / 100)}"
        }
        fun load(message: Int? = null) {
            if (cloudQueue !== page) return
            heading()
            body.addView(label(getString(R.string.cloud_loading), 15))
            panel.loadHistory(book) { result ->
                if (cloudQueue !== page) return@loadHistory
                heading()
                if (message != null) body.addView(label(getString(message), 15))
                body.addView(button(getString(R.string.cloud_history_reload)) { load() })
                if (result.isFailure) {
                    body.addView(label(getString(R.string.cloud_history_failed), 15))
                    return@loadHistory
                }
                val entries = result.getOrThrow()
                if (entries == null || entries.isEmpty()) {
                    body.addView(label(getString(if (entries == null) R.string.cloud_history_unsupported else R.string.cloud_history_empty), 15))
                    return@loadHistory
                }
                for (entry in entries) {
                    val progress = entry.getString("kind") == "progress"
                    val card = column().apply {
                        setPadding(dp(12), dp(10), dp(12), dp(10))
                        background = rounded(palette.paper, 12)
                        layoutParams = LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(10) }
                    }
                    card.addView(label(getString(if (progress) R.string.cloud_history_progress else R.string.cloud_history_bookmark), 17, true))
                    card.addView(label(android.text.format.DateFormat.getDateFormat(this).format(java.util.Date(entry.cloudLong("archivedAt"))), 13))
                    fun version(row: JSONObject, name: Int, device: String) {
                        card.addView(label(listOf(getString(name), device).filter(String::isNotBlank).joinToString(" · "), 15, true))
                        val anchor = row.optJSONObject("anchor")?.let(CloudReadingAnchor::parse)
                        val deleted = row.optBoolean("deleted") || row.optString("action") == "delete"
                        if (deleted || anchor == null) {
                            card.addView(label(getString(R.string.cloud_history_deleted), 14))
                            return
                        }
                        val percent = row.optDouble("percent").takeIf { it in 0.0..100.0 }
                        card.addView(label(displayPosition(anchor, percent), 14))
                        val mark = if (progress) null else row.optString("label")
                        if (!mark.isNullOrBlank()) card.addView(label(mark, 14))
                        card.addView(button(getString(if (progress) R.string.cloud_history_restore_position else R.string.cloud_history_restore_bookmark)) {
                            heading()
                            body.addView(label(getString(R.string.cloud_sync_running), 15))
                            panel.restoreHistory(CloudHistoryRestore(book, anchor, percent, mark)) { outcome ->
                                val status = outcome.getOrNull()
                                load(if (status != null && status.rejected == 0 && status.pending == 0 && status.conflicts.isEmpty())
                                    R.string.cloud_sync_complete_summary else R.string.cloud_sync_failed_summary)
                            }
                        })
                    }
                    val accepted = entry.getJSONObject("accepted")
                    version(accepted, R.string.cloud_history_accepted, accepted.optString("lastReadingDevice"))
                    if (progress) {
                        val candidates = entry.getJSONArray("candidates")
                        for (index in 0 until candidates.length()) {
                            val row = candidates.getJSONObject(index)
                            version(row, R.string.cloud_history_candidate, row.optString("deviceName"))
                        }
                    } else {
                        val row = entry.getJSONObject("incoming")
                        version(row, R.string.cloud_history_candidate, row.optString("deviceName"))
                    }
                    body.addView(card)
                }
            }
        }
        load()
    }

    private fun showCloudQueue(start: Boolean) {
        if (cloudQueue != null) return
        val panel = cloudAccountPanel.value
        queueFilter = null
        val page = column().apply {
            setBackgroundColor(palette.canvas)
            isClickable = true
            tag = "sync-queue-page"
        }
        page.addView(row().apply {
            addView(button(getString(R.string.back)) { closeCloudQueue() })
            addView(label(getString(R.string.cloud_queue_title), 20, true), LinearLayout.LayoutParams(0, -2, 1f))
        })
        val scroll = ScrollView(this)
        val body = column().apply { setPadding(dp(16), dp(8), dp(16), dp(24)) }
        scroll.addView(body, FrameLayout.LayoutParams(-1, -2))
        page.addView(scroll, LinearLayout.LayoutParams(-1, 0, 1f))
        fun render() {
            if (cloudQueue !== page) return
            val y = scroll.scrollY
            val tasks = panel.queueTasks()
            val account = panel.queueAccount
            val consent = if (account != null) panel.backupConsent() else null
            page.setBackgroundColor(palette.canvas)
            body.removeAllViews()
            body.addView(button(account?.identity?.email ?: getString(R.string.cloud_sign_in_library)) {
                if (document == null) panel.show() else panel.showFromReader()
            })
            if (account != null && consent == null) {
                body.addView(column().apply {
                    layoutParams = LinearLayout.LayoutParams(-1, -2)
                    background = rounded(palette.paper, 10)
                    setPadding(dp(12), dp(10), dp(12), dp(10))
                    addView(label(getString(R.string.cloud_queue_backup), 16, true))
                    addView(label(getString(R.string.cloud_queue_backup_description), 14))
                    addView(button(getString(R.string.cloud_queue_backup_enable)) { panel.setBackupConsent(true) })
                    addView(button(getString(R.string.cloud_queue_reading_only)) { panel.setBackupConsent(false) })
                })
            } else if (account != null) {
                body.addView(Switch(this).apply {
                    text = getString(R.string.cloud_queue_backup)
                    setTextColor(palette.ink)
                    isChecked = consent == true
                    setOnCheckedChangeListener { _, enabled -> panel.setBackupConsent(enabled) }
                })
            }
            val completed = tasks.count { it.status == CloudSyncTask.Status.DONE }
            val active = tasks.count { it.status == CloudSyncTask.Status.ACTIVE }
            val waiting = tasks.count { it.status == CloudSyncTask.Status.QUEUED }
            val issues = tasks.size - completed - active - waiting
            body.addView(column().apply {
                layoutParams = LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(8); bottomMargin = dp(8) }
                background = rounded(palette.selected, 12)
                setPadding(dp(16), dp(14), dp(16), dp(14))
                val headline = when {
                    account == null -> R.string.cloud_queue_sign_in_required
                    active > 0 || panel.integratedBusy -> R.string.cloud_sync_running
                    panel.queueNeedsRetry -> R.string.cloud_sync_failed_summary
                    issues > 0 -> R.string.cloud_filter_attention
                    tasks.isEmpty() -> R.string.cloud_queue_waiting
                    else -> R.string.cloud_sync_complete_summary
                }
                addView(row().apply {
                    setPadding(0, 0, 0, 0)
                    addView(label(getString(headline), 18, true), LinearLayout.LayoutParams(0, -2, 1f))
                    if (tasks.isNotEmpty()) addView(label("${completed * 100 / tasks.size}%", 20, true).apply { setTextColor(palette.accent) })
                })
                addView(label(getString(R.string.cloud_queue_completion, completed, tasks.size), 15))
                if (tasks.isNotEmpty()) addView(android.widget.ProgressBar(this@MainActivity, null, android.R.attr.progressBarStyleHorizontal).apply {
                    max = tasks.size; progress = completed
                })
                val metrics = listOf(active to R.string.cloud_queue_active, waiting to R.string.cloud_queue_waiting,
                    completed to R.string.cloud_sync_complete_summary, issues to R.string.cloud_filter_attention)
                val countPerRow = when {
                    resources.configuration.fontScale >= 1.5f -> 1
                    resources.configuration.screenWidthDp >= 600 -> 4
                    else -> 2
                }
                for (group in metrics.chunked(countPerRow)) addView(row().apply {
                    setPadding(0, dp(8), 0, 0)
                    for ((number, caption) in group) addView(column().apply {
                        addView(label(number.toString(), 18, true))
                        addView(label(getString(caption), 13))
                    }, LinearLayout.LayoutParams(0, -2, 1f))
                })
            }, 0)
            // Match the macOS signed-out state: no category or empty-task claim until an account exists.
            if (account == null) return
            val categories = listOf(null) + CloudSyncTask.Category.entries
            val categoryCounts = tasks.groupingBy { it.category }.eachCount()
            fun categoryCaption(category: CloudSyncTask.Category?): String {
                val name = category?.let(::syncCategoryLabel) ?: getString(R.string.cloud_filter_all)
                return "$name ${if (category == null) tasks.size else categoryCounts[category] ?: 0}"
            }
            val filter = styledButton(categoryCaption(queueFilter)).apply {
                gravity = Gravity.START or Gravity.CENTER_VERTICAL
                setOnClickListener { anchor ->
                    PopupMenu(this@MainActivity, anchor).apply {
                        categories.forEachIndexed { index, category ->
                            menu.add(0, index, index, categoryCaption(category)).isCheckable = true
                            menu.findItem(index).isChecked = category == queueFilter
                        }
                        setOnMenuItemClickListener { item ->
                            if (queueFilter != categories[item.itemId]) {
                                queueFilter = categories[item.itemId]
                                render()
                            }
                            true
                        }
                        show()
                    }
                }
            }
            body.addView(filter)
            if (tasks.isEmpty()) body.addView(label(getString(if (panel.integratedBusy) R.string.cloud_sync_running else R.string.cloud_queue_empty), 16))
            val editionsByTitle = tasks.groupBy { it.title }.mapValues { (_, sameTitle) -> sameTitle.map { it.bookId }.toSet() }
            for (category in CloudSyncTask.Category.entries) {
                if (queueFilter != null && queueFilter != category) continue
                val selected = tasks.filter { it.category == category }
                if (selected.isEmpty()) continue
                body.addView(row().apply {
                    setPadding(0, dp(16), 0, dp(6))
                    addView(label(syncCategoryLabel(category), 18, true), LinearLayout.LayoutParams(0, -2, 1f))
                    addView(label(getString(R.string.cloud_queue_completion,
                        selected.count { it.status == CloudSyncTask.Status.DONE }, selected.size), 13))
                })
                for (task in selected) body.addView(column().apply {
                    layoutParams = LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(6) }
                    background = rounded(palette.paper, 10)
                    setPadding(dp(12), dp(10), dp(12), dp(10))
                    tag = "sync-queue-task-" + task.id
                    val title = if ((editionsByTitle[task.title]?.size ?: 0) > 1)
                        "\u2068${task.title}\u2069 · \u2066${task.bookId.substringAfter(':').take(8)}\u2069" else task.title
                    addView(label(title, 16, true))
                    val direction = if (task.id.startsWith("pull:") || task.id.startsWith("apply:") ||
                        task.action == CloudSyncTask.Action.DOWNLOAD) R.string.cloud_queue_from_cloud else R.string.cloud_queue_to_cloud
                    addView(label(getString(direction) + " · " + syncActionLabel(task.action) + " · " + syncStatusLabel(task.status), 14))
                    task.details.forEach { addView(label(it, 14)) }
                    val bytes = task.bytes
                    val total = task.total
                    if (bytes != null && total != null && total > 0) {
                        val percent = (bytes.coerceAtMost(total) * 100.0 / total).toInt()
                        addView(android.widget.ProgressBar(this@MainActivity, null, android.R.attr.progressBarStyleHorizontal).apply {
                            max = 100; progress = percent
                        })
                        addView(label("$bytes / $total B · $percent%", 13))
                    } else if (task.status == CloudSyncTask.Status.ACTIVE) {
                        addView(android.widget.ProgressBar(this@MainActivity, null, android.R.attr.progressBarStyleHorizontal).apply { isIndeterminate = true })
                    }
                    task.reason?.let { reason ->
                        val resource = when (reason) {
                            "missing_original" -> R.string.cloud_shelf_waiting
                            "reading_open" -> R.string.cloud_queue_reading_open
                            "position_unavailable" -> R.string.cloud_queue_position_unavailable
                            "progress_conflict" -> R.string.cloud_queue_resolve
                            "history_archived" -> R.string.cloud_history_archived_reason
                            "archive_completed_elsewhere" -> R.string.cloud_history_peer_archived_reason
                            "bookmark_conflict" -> R.string.cloud_bookmark_conflicts
                            "quota_exceeded" -> R.string.cloud_original_quota
                            "file_too_large" -> R.string.cloud_original_too_large
                            "file_mismatch", "original_integrity" -> R.string.cloud_local_file_mismatch
                            "upload_in_progress" -> R.string.cloud_original_busy
                            "original_changed", "book_replaced", "upload_cancelled" -> R.string.cloud_original_changed
                            "session_changed" -> R.string.cloud_session_ended
                            else -> R.string.cloud_sync_failed_summary
                        }
                        addView(label(getString(resource), 13))
                    }
                })
            }
            scroll.post { scroll.scrollTo(0, y) }
        }
        cloudQueue = page
        var refreshScheduled = false
        val refresh = Runnable {
            refreshScheduled = false
            render()
        }
        panel.queueChanged = {
            if (!refreshScheduled) {
                refreshScheduled = true
                page.postDelayed(refresh, 100)
            }
        }
        attachCloudQueue(page)
        updateSystemBack()
        if (start) panel.requestSynchronization()
        render()
    }

    private fun syncCategoryLabel(category: CloudSyncTask.Category): String = getString(when (category) {
        CloudSyncTask.Category.CATALOG -> R.string.cloud_queue_catalog
        CloudSyncTask.Category.ORIGINAL -> R.string.cloud_queue_original
        CloudSyncTask.Category.POSITION -> R.string.cloud_queue_position
        CloudSyncTask.Category.BOOKMARK -> R.string.cloud_queue_bookmark
    })

    private fun syncActionLabel(action: CloudSyncTask.Action): String = getString(when (action) {
        CloudSyncTask.Action.ADD_BOOK -> R.string.cloud_queue_add_book
        CloudSyncTask.Action.UPDATE_BOOK -> R.string.cloud_queue_update_book
        CloudSyncTask.Action.UPLOAD -> R.string.cloud_upload_original
        CloudSyncTask.Action.DOWNLOAD -> R.string.cloud_download_original
        CloudSyncTask.Action.MISSING -> R.string.cloud_shelf_waiting
        CloudSyncTask.Action.SET_POSITION -> R.string.cloud_queue_set_position
        CloudSyncTask.Action.READ_POSITION -> R.string.cloud_queue_read_position
        CloudSyncTask.Action.ADD_BOOKMARK -> R.string.cloud_queue_add_bookmark
        CloudSyncTask.Action.UPDATE_BOOKMARK -> R.string.cloud_queue_update_bookmark
        CloudSyncTask.Action.DELETE_BOOKMARK -> R.string.cloud_queue_delete_bookmark
        CloudSyncTask.Action.READ_BOOKMARK -> R.string.cloud_queue_read_bookmark
        CloudSyncTask.Action.RESOLVE -> R.string.cloud_queue_resolve
        CloudSyncTask.Action.ARCHIVE -> R.string.cloud_history_archive_action
        CloudSyncTask.Action.ARCHIVED_POSITION -> R.string.cloud_history_archived_action
    })

    private fun syncStatusLabel(status: CloudSyncTask.Status): String = getString(when (status) {
        CloudSyncTask.Status.QUEUED -> R.string.cloud_queue_waiting
        CloudSyncTask.Status.ACTIVE -> R.string.cloud_queue_active
        CloudSyncTask.Status.DONE -> R.string.cloud_sync_complete_summary
        CloudSyncTask.Status.BLOCKED -> R.string.cloud_filter_attention
        CloudSyncTask.Status.FAILED -> R.string.cloud_sync_failed_summary
    })

    private fun cloudShelfControls(): View = column().apply {
        setPadding(0, dp(4), 0, dp(8))
        val panel = cloudAccountPanel.value
        val snapshot = panel.integratedShelf
        if (snapshot == null) {
            addView(button(getString(R.string.cloud_sign_in_library)) { panel.show() })
            return@apply
        }
        val tasks = panel.queueTasks()
        val taskAttention = tasks.count { it.status == CloudSyncTask.Status.BLOCKED || it.status == CloudSyncTask.Status.FAILED }
        val state = when {
            panel.integratedTransferId != null -> R.string.cloud_filter_transferring
            panel.integratedBusy -> R.string.cloud_sync_running
            snapshot.needsRetry || tasks.any { it.status == CloudSyncTask.Status.FAILED } -> R.string.cloud_sync_failed_summary
            taskAttention > 0 || snapshot.attentionIds.isNotEmpty() || snapshot.pendingCount > 0 -> R.string.cloud_filter_attention
            snapshot.lastSyncAt != null -> R.string.cloud_sync_complete_summary
            else -> R.string.cloud_sync
        }
        val last = snapshot.lastSyncAt?.let { android.text.format.DateFormat.getTimeFormat(this@MainActivity).format(java.util.Date(it)) }
        val attention = if (tasks.isEmpty()) snapshot.attentionIds.size + snapshot.pendingCount else taskAttention + tasks.count { it.status == CloudSyncTask.Status.QUEUED }
        val text = listOfNotNull(getString(state), last,
            attention.takeIf { it > 0 }?.let { getString(R.string.cloud_attention_count, it) }).joinToString(" · ")
        addView(label(text, 14, bold = true).apply { contentDescription = text; tag = "library-cloud-summary" })
        addView(button(getString(R.string.cloud_queue_view)) { showCloudQueue(start = false) })
    }

    private fun cloudReadTime(book: Book): Long = maxOf(book.opened,
        cloudAccountPanel.value.integratedShelf?.books?.firstOrNull { it.book.id == book.cloudId }?.lastReadingAt ?: 0L)

    private fun remoteShelfBooks(): List<CloudShelfBook> {
        val snapshot = cloudAccountPanel.value.integratedShelf ?: return emptyList()
        return snapshot.books.filter { it.book.id !in snapshot.originals.available }
            .sortedWith(compareByDescending<CloudShelfBook> { it.lastReadingAt ?: 0L }.thenBy { it.book.title })
    }

    private sealed interface ShelfGridEntry {
        val id: String
        val title: String
        val author: String
        val format: String
        data class Local(val book: Book) : ShelfGridEntry {
            override val id get() = book.id
            override val title get() = book.title
            override val author get() = book.author
            override val format get() = book.format.uppercase()
        }
        data class Remote(val book: CloudShelfBook) : ShelfGridEntry {
            override val id get() = "cloud:" + book.book.id
            override val title get() = book.book.title
            override val author get() = book.book.author.orEmpty()
            override val format get() = book.book.id.substringBefore(':').uppercase()
        }
    }

    private fun orderShelfEntries(local: List<Book>, remote: List<CloudShelfBook>, sort: LibrarySort, now: Long): List<ShelfGridEntry> {
        val merged: List<ShelfGridEntry> = local.map { ShelfGridEntry.Local(it) } + remote.map { ShelfGridEntry.Remote(it) }
        if (remote.isEmpty() || sort == LibrarySort.MANUAL || sort == LibrarySort.FINISHED) return merged
        fun readingTime(entry: ShelfGridEntry) = when (entry) {
            is ShelfGridEntry.Local -> maxOf(entry.book.imported, cloudReadTime(entry.book))
            is ShelfGridEntry.Remote -> entry.book.lastReadingAt ?: 0L
        }
        fun arrival(entry: ShelfGridEntry) = if (tab == 0 && entry is ShelfGridEntry.Local && ShelfArrivals.isNew(entry.book, now)) entry.book.imported else 0L
        val collation = java.text.Collator.getInstance()
        return when (sort) {
            LibrarySort.RECENT -> merged.sortedWith(compareByDescending<ShelfGridEntry>(::arrival).thenByDescending(::readingTime))
            LibrarySort.TITLE -> merged.sortedWith(compareBy(collation, ShelfGridEntry::title))
            LibrarySort.AUTHOR -> merged.sortedWith(compareBy<ShelfGridEntry> { it.author.isBlank() }.then(compareBy(collation, ShelfGridEntry::author)))
            LibrarySort.FORMAT -> merged.sortedWith(compareBy(collation, ShelfGridEntry::format))
            else -> merged
        }
    }

    private fun remoteBookRow(item: CloudShelfBook, beforeAction: () -> Unit = {}, shelfCoverHeight: Int? = null,
                              shelfRows: Boolean = false): View = column().apply {
        val isShelf = shelfCoverHeight != null
        setPadding(dp(if (isShelf) 3 else 12), dp(if (isShelf) 0 else 10), dp(if (isShelf) 3 else 12), dp(10))
        if (!isShelf) setBackground(rounded(palette.paper, 14))
        val labels = if (isShelf && shelfRows) column() else this
        if (isShelf) {
            val placeholder = ShelfCover(portraitHeightLimit = if (shelfRows) null else dp(checkNotNull(shelfCoverHeight))).apply {
                background = rounded(palette.paper, 5)
                setImageResource(R.drawable.ic_navigation_library)
                imageTintList = ColorStateList.valueOf(palette.accent)
                scaleType = ImageView.ScaleType.CENTER_INSIDE
            }
            if (shelfRows) addView(row().apply {
                gravity = Gravity.CENTER_VERTICAL
                addView(placeholder, LinearLayout.LayoutParams(dp(44), dp(checkNotNull(shelfCoverHeight))))
                labels.setPadding(dp(12), 0, 0, 0)
                addView(labels, LinearLayout.LayoutParams(0, -2, 1f))
            }) else addView(placeholder, LinearLayout.LayoutParams(-2, -2).apply { gravity = Gravity.CENTER_HORIZONTAL })
        }
        val sameTitle = cloudAccountPanel.value.integratedShelf?.books.orEmpty()
            .count { it.book.title == item.book.title } > 1
        val title = if (sameTitle) item.book.title + " · " + item.book.id.substringAfter(':').take(8) else item.book.title
        labels.addView(label(if (isShelf) item.book.title else title, if (isShelf) 15 else 17, bold = true).apply {
            if (isShelf && sameTitle) contentDescription = title
        })
        if (isShelf && sameTitle) labels.addView(label(item.book.id.substringAfter(':').take(8), 12))
        labels.addView(label(listOfNotNull(item.book.author, item.book.id.substringBefore(':').uppercase(),
            getString(if (item.book.original) R.string.cloud_only else R.string.cloud_shelf_waiting))
            .filter(String::isNotBlank).joinToString(" · "), 14))
        val device = item.lastReadingDevice
        val time = item.lastReadingAt?.let { android.text.format.DateUtils.getRelativeTimeSpanString(it).toString() }
        val reading = listOfNotNull(item.percent?.let { "${it.toInt()}%" }, device, time).joinToString(" · ")
        if (reading.isNotEmpty()) labels.addView(label(reading, 14))
        if (item.bookmarks.isNotEmpty()) labels.addView(label(getString(R.string.cloud_bookmark_count, item.bookmarks.size), 12))
        val snapshot = cloudAccountPanel.value.integratedShelf
        if (snapshot != null && isShelf) labels.addView(label(getString(R.string.cloud_history), 13).apply {
            minimumHeight = dp(48)
            gravity = Gravity.CENTER_VERTICAL or Gravity.START
            setTextColor(palette.accent)
            isFocusable = true
            contentDescription = "$title · ${getString(R.string.cloud_history)}"
            setOnClickListener {
                beforeAction()
                showCloudHistory(item.book)
            }
        })
        if (item.book.original && snapshot != null && item.book.id !in snapshot.originals.foreign) {
            val panel = cloudAccountPanel.value
            if (panel.integratedTransferId == item.book.id) {
                labels.addView(label(getString(R.string.cloud_transfer_running), 13))
                return@apply
            }
            isClickable = true
            isFocusable = true
            contentDescription = title + " · " + getString(R.string.cloud_download_and_read)
            setOnClickListener {
                beforeAction()
                val sourceTab = tab
                cloudAccountPanel.value.transferIntegratedOriginal(item, onDownloaded = { book ->
                    if (tab == sourceTab && document == null && !opening && cloudQueue == null) open(book)
                })
            }
        }
    }

    private fun showContinuingBooks(continuing: List<Book>) {
        val remote = remoteShelfBooks().filter { it.position != null }
        if (remote.isNotEmpty()) {
            val rows = column()
            val dialog = AlertDialog.Builder(this).setTitle(R.string.all_in_progress)
                .setView(ScrollView(this).apply { addView(rows) })
                .setNegativeButton(R.string.close, null).create()
            val entries = continuing.map { book ->
                cloudReadTime(book) to { button(book.title) { dialog.dismiss(); open(book) } as View }
            } + remote.map { item -> (item.lastReadingAt ?: 0L) to { remoteBookRow(item, dialog::dismiss) } }
            entries.sortedByDescending { it.first }.forEach { rows.addView(it.second()) }
            dialog.show()
            return
        }
        val adapter = object : ArrayAdapter<Book>(this, android.R.layout.select_dialog_item, continuing) {
            override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
                val row = convertView as? TextView ?: (layoutInflater.inflate(
                    android.R.layout.select_dialog_item, parent, false) as TextView).apply {
                    isSingleLine = false
                    ellipsize = null
                    layoutParams.height = ViewGroup.LayoutParams.WRAP_CONTENT
                    setPaddingRelative(paddingStart, dp(12), paddingEnd, dp(12))
                }
                val book = continuing[position]
                val details = listOfNotNull(book.format, book.author.takeIf { it.isNotBlank() },
                    shelfProgress(book).caption, rereadStatus(book)).joinToString(" · ")
                row.text = SpannableString("${book.title}\n$details").apply {
                    setSpan(StyleSpan(Typeface.BOLD), 0, book.title.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                    setSpan(RelativeSizeSpan(.85f), book.title.length + 1, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                }
                return row
            }
        }
        AlertDialog.Builder(this).setTitle(getString(R.string.all_in_progress))
            .setAdapter(adapter) { _, index -> open(continuing[index]) }
            .setNegativeButton(getString(R.string.close), null).show()
    }

    private fun showShelf(viewport: ShelfViewport? = null, sourceY: Int? = null, downloadViewport: DownloadViewport? = null,
                          resumeFocus: ResumeFocusTarget? = null, sourceFocus: SourceFocusTarget? = null,
                          sidebarFocus: ResumeFocus? = null) {
        readingHandler.removeCallbacks(shelfExpiry)
        shelfScroll = null
        pendingVolumeViewport = null
        shelfSelectionBar = null
        shelfSeriesKeys = emptyList()
        sourceScroll = null
        catalogDownloadRows.clear()
        shelfSnapshotTime = null
        val railWidth = navigationRailWidth()
        shelfWindowWidth = resources.configuration.screenWidthDp
        shelfRailWidth = railWidth
        val content = if (railWidth == 0) root() else {
            val shell = root(LinearLayout.HORIZONTAL)
            shell.addView(navigationRail(), LinearLayout.LayoutParams(dp(railWidth), -1))
            column().also { shell.addView(it, LinearLayout.LayoutParams(0, -1, 1f)) }
        }
        if (tab == 2) {
            if (downloadViewport != null) showingDownloads = true
            val savedY = when {
                catalogPage != null -> catalogPage?.scrollY ?: 0
                showingDownloads -> downloadsScrollY
                else -> subscriptionsScrollY
            }
            showSources(content, sourceY ?: savedY, downloadViewport, sourceFocus)
            addNavigation(content)
            return
        }
        val inSeries = tab == 1 && seriesMode
        if (inSeries) indexSeries()
        val groups = if (inSeries) SeriesShelf.group(books, seriesMetadata) else emptyList()
        val series = groups.firstOrNull { it.key == selectedSeriesKey }
        if (inSeries && selectedSeriesKey != null && series == null && !seriesLoading) {
            // The last volume may have been removed since the reader was saved.
            showSeriesOverview()
            return
        }
        val headerWidth = resources.configuration.screenWidthDp - railWidth
        val stackedActions = tab == 1 && headerWidth < 600 && resources.configuration.fontScale >= 1.3f
        val header = row()
        val availableSidebar = librarySidebarWidth(headerWidth)
        // Narrow windows use the picker temporarily, without changing this device's preference.
        val sidebarKey = "librarySidebarVisible"
        val sidebarWidth = if (preferences.getBoolean(sidebarKey, true)) availableSidebar else 0
        if (availableSidebar > 0) {
            val expanded = sidebarWidth > 0
            val action = if (expanded) R.string.shelf_hide_sidebar else R.string.shelf_show_sidebar
            val icon = if (expanded) R.drawable.ic_shelf_collapse else R.drawable.ic_shelf_expand
            val toggle = iconButton(getString(action), icon).apply {
                setOnClickListener {
                    val focus = when {
                        isAccessibilityFocused -> ResumeFocus.ACCESSIBILITY
                        isFocused && !isInTouchMode -> ResumeFocus.KEYBOARD
                        else -> null
                    }
                    preferences.edit().putBoolean(sidebarKey, !expanded).apply()
                    showShelf(captureShelf(), sidebarFocus = focus)
                }
                if (sidebarFocus != null) post {
                    if (isShown) when (sidebarFocus) {
                        ResumeFocus.ACCESSIBILITY -> performAccessibilityAction(
                            AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS, null)
                        ResumeFocus.KEYBOARD -> if (!isInTouchMode) requestFocus()
                    }
                }
            }
            header.addView(toggle, LinearLayout.LayoutParams(dp(48), dp(48)))
        }
        val heading = label(if (tab == 0) getString(R.string.home) else series?.name ?: getString(R.string.library),
            29, bold = true).apply {
            minimumHeight = dp(56)
            if (tab == 1 && headerWidth < 440 && !stackedActions) {
                maxLines = 1
                ellipsize = android.text.TextUtils.TruncateAt.END
            }
        }
        header.addView(heading, LinearLayout.LayoutParams(0, -2, 1f))
        content.addView(header)
        if (tab == 0) addHomeActions(content, header, heading, headerWidth)
        if (tab == 1) {
            val actions = if (stackedActions) row() else header
            val controls = listOf(
                Triple(R.string.cloud_sync, R.drawable.ic_cloud_sync, { showCloudQueue(start = true) }),
                Triple(R.string.search, android.R.drawable.ic_menu_search, ::search),
                Triple(R.string.display, R.drawable.ic_reader_tools, ::libraryDisplay),
                Triple(R.string.import_action, android.R.drawable.ic_input_add, ::pickFiles),
            )
            for ((title, icon, action) in controls) {
                when {
                    stackedActions -> actions.addView(readerIcon(getString(title), icon, action),
                        LinearLayout.LayoutParams(0, dp(48), 1f))
                    headerWidth < 440 -> actions.addView(readerIcon(getString(title), icon, action),
                        LinearLayout.LayoutParams(dp(48), dp(48)))
                    else -> actions.addView(button(getString(title), action))
                }
            }
            if (stackedActions) content.addView(actions)
        }
        val list = column().apply { setPadding(dp(18), dp(8), dp(18), dp(24)) }
        var resumeAccessibilityTarget: View? = null
        if (tab == 0) {
            list.addView(homeReadingOverview(resumeFocus) { resumeAccessibilityTarget = it })
            val heading = label(getString(R.string.bookshelves), 20, bold = true)
            val browse = button(getString(R.string.browse_library)) { browseAllBooks() }
            val configuration = resources.configuration
            if (configuration.fontScale >= 1.5f && configuration.screenWidthDp < 600) {
                list.addView(column().apply {
                    setPadding(0, dp(12), 0, dp(4))
                    addView(heading)
                    addView(browse)
                })
            } else {
                list.addView(row().apply {
                    setPadding(0, dp(12), 0, dp(4))
                    addView(heading, LinearLayout.LayoutParams(0, -2, 1f))
                    addView(browse)
                })
            }
        }
        val shelf = if (tab == 0 || selectedCollectionID == null) null
            else library.collections().firstOrNull { it.id == selectedCollectionID }
        if (tab != 0) {
            val filters = buildList {
                if (sidebarWidth == 0) {
                    add(button(getString(if (favorites) R.string.library_show_all else R.string.library_favorites_only)) {
                        selectFavorites(!favorites)
                    })
                }
                if (inSeries && selectedSeriesKey != null) add(button(getString(R.string.series_back), ::showSeriesOverview))
                if (sidebarWidth == 0) {
                    add(button(if (inSeries) getString(R.string.shelf_series) else shelf?.name
                        ?: readingFilter?.let { getString(it.titleResource) } ?: getString(R.string.shelf_picker),
                        ::chooseCollection))
                }
                add(button(getString(R.string.library_format_summary, libraryFormatLabel(libraryFormat)), ::chooseLibraryFormat))
            }
            if (sidebarWidth == 0) {
                val available = dp(headerWidth) - list.paddingLeft - list.paddingRight
                val unspecified = View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED)
                var filterRow = row().apply { setPadding(0, 0, 0, 0) }
                var occupied = 0
                for (filter in filters) {
                    filter.measure(unspecified, unspecified)
                    if (occupied > 0 && occupied + filter.measuredWidth > available) {
                        list.addView(filterRow)
                        filterRow = row().apply { setPadding(0, 0, 0, 0) }
                        occupied = 0
                    }
                    occupied += filter.measuredWidth
                    filterRow.addView(filter, LinearLayout.LayoutParams(-2, -2))
                }
                list.addView(filterRow)
            } else {
                for (filter in filters) list.addView(filter, LinearLayout.LayoutParams(-2, -2))
            }
        }
        if (inSeries && series == null) {
            if (selectedSeriesKey != null) {
                // Keep the volume anchor separate from the series overview while
                // EPUB metadata reloads. A second recreation can capture it too.
                pendingVolumeViewport = viewport
                shelfItems = emptyList()
                shelfEntryIDs = emptyList()
                list.addView(label(getString(R.string.series_loading), 16))
                addLibraryContent(content, ScrollView(this).apply { addView(list) }, sidebarWidth)
                addNavigation(content)
                return
            }
            shelfSelection = null
            val term = shelfSearchKey(query)
            val matching = groups.mapNotNull { group ->
                val members = group.books.filter(::matchesLibraryFormat)
                group.copy(books = members).takeIf {
                    members.isNotEmpty() && (shelfSearchKey(group.name).contains(term, ignoreCase = true) ||
                        members.any { book -> book.matchesShelfSearch(query) })
                }
            }
            if (matching.isEmpty()) list.addView(label(
                getString(when {
                    seriesLoading -> R.string.series_loading
                    libraryFormat != null -> R.string.series_no_matches
                    query.isEmpty() -> R.string.series_empty
                    else -> R.string.series_no_matches
                }), 16
            ))
            val seriesList = ListView(this).apply {
                setPadding(dp(18), 0, dp(18), dp(16))
                list.layoutParams = AbsListView.LayoutParams(-1, -2)
                addHeaderView(list, null, false)
                adapter = object : BaseAdapter() {
                    override fun getCount() = matching.size
                    override fun getItem(position: Int) = matching[position]
                    override fun getItemId(position: Int) = position.toLong()
                    override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
                        val group = getItem(position)
                        return (convertView as? TextView ?: label("", 16).apply {
                            setPadding(0, dp(14), 0, dp(14))
                        }).apply {
                            val size = group.books.size
                            val count = resources.getQuantityString(R.plurals.series_book_count, size, size)
                            text = listOf(group.name, group.authors, count).filter(String::isNotEmpty).joinToString(" · ")
                        }
                    }
                }
                setOnItemClickListener { _, _, position, _ ->
                    seriesOverviewViewport = captureShelf()
                    selectedSeriesKey = matching[position - headerViewsCount].key
                    seriesOverviewQuery = query
                    query = ""
                    showShelf()
                }
            }
            shelfScroll = seriesList
            shelfItems = emptyList()
            shelfEntryIDs = emptyList()
            shelfSeriesKeys = matching.map(SeriesShelf::key)
            shelfColumns = 1
            addLibraryContent(content, seriesList, sidebarWidth)
            val saved = viewport ?: seriesOverviewViewport
            seriesOverviewViewport = saved.takeIf { seriesLoading && matching.isEmpty() }
            if (saved != null && seriesOverviewViewport == null) {
                val index = saved.anchorId?.let(shelfSeriesKeys::indexOf) ?: -1
                val row = if (index >= 0) index + seriesList.headerViewsCount else saved.row
                seriesList.setSelectionFromTop(row.coerceIn(0, seriesList.count - 1), saved.top)
            }
            addNavigation(content)
            return
        }
        val now = System.currentTimeMillis()
        shelfSnapshotTime = now
        val showArrivals = tab == 0 || (!inSeries && shelf == null && !favorites && readingFilter == null)
        val currentSort = librarySort(shelfKey(shelf))
        val rows = tab != 0 && preferences.getBoolean(ShelfDisplaySettings.ROWS_KEY, false)
        val localVisible = if (tab == 0) {
            ShelfArrivals.home(books, now)
        } else {
            val filtered = (series?.books ?: booksForShelf(shelf)).filter {
                matchesLibraryFormat(it) && it.matchesShelfSearch(query)
            }
            when {
                series != null -> filtered
                currentSort == LibrarySort.MANUAL -> library.manuallyOrdered(filtered, shelfKey(shelf))
                else -> currentSort.apply(filtered)
            }
        }
        val remoteIds = remoteShelfBooks().mapTo(mutableSetOf()) { it.book.id }
        val visible = localVisible.filter {
            (it.cloudId !in remoteIds && it.cloudOriginalOwner == null) || library.file(it).isFile
        }
        shelfSelection?.let { selected ->
            selected.retainAll(visible.mapTo(mutableSetOf(), Book::id))
            shelfSelectionBar = ShelfSelectionBar(stackedActions).also { bar ->
                bar.update(selected.size)
                content.addView(bar)
            }
        }
        val remote = if (tab == 0 || (!inSeries && shelf == null && !favorites && readingFilter == null && shelfSelection == null)) {
            remoteShelfBooks().filter { item ->
                (tab == 0 || libraryFormat == null || item.book.id.substringBefore(':').equals(libraryFormat, true)) &&
                    (tab == 0 || query.isBlank() || item.book.title.contains(query, true) ||
                        item.book.author.orEmpty().contains(query, true))
            }
        } else emptyList()
        val cloudScope = tab == 0 || (!inSeries && shelf == null && !favorites && readingFilter == null && shelfSelection == null)
        if (cloudScope) list.addView(cloudShelfControls())
        if (visible.isEmpty() && remote.isEmpty()) {
            val empty = books.isEmpty() && remote.isEmpty() && query.isBlank()
            list.addView(label(getString(if (empty) R.string.library_empty else R.string.library_no_matches), 16))
            if (empty) list.addView(button(getString(R.string.import_files), ::pickFiles))
        }
        val shelfWidth = resources.configuration.screenWidthDp - sidebarWidth - railWidth
        val wideShelf = shelfWidth >= 600
        val largeShelfText = resources.configuration.fontScale >= 1.8f
        val coolShelf = preferences.getInt("theme", 0) == ReaderPaper.COOL.shelfMode
        val compactCoolShelf = coolShelf && shelfWidth < 440
        val columns = when {
            rows -> 1
            largeShelfText -> if (wideShelf) 3 else 2
            compactCoolShelf -> 2
            coolShelf && wideShelf -> 4
            wideShelf -> 5
            else -> 3
        }
        val coverHeight = when {
            rows -> 66
            largeShelfText -> 216
            compactCoolShelf || (coolShelf && wideShelf) -> 216
            wideShelf -> 180
            else -> 144
        }
        val entries = orderShelfEntries(visible, remote, if (tab == 0) LibrarySort.RECENT else currentSort, now)
        val scroll = ListView(this).apply {
            divider = null
            setItemsCanFocus(true)
            setPadding(dp(18), 0, dp(18), dp(16))
            clipToPadding = false
            list.setPadding(0, dp(8), 0, dp(4))
            list.layoutParams = AbsListView.LayoutParams(-1, -2)
            addHeaderView(list, null, false)
            adapter = object : BaseAdapter() {
                override fun getCount() = (entries.size + columns - 1) / columns
                override fun getItem(position: Int) = entries[position * columns]
                override fun getItemId(position: Int) = position.toLong()
                override fun isEnabled(position: Int) = false

                override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
                    val line = convertView as? LinearLayout ?: row().apply {
                        gravity = Gravity.TOP
                        setPadding(0, dp(6), 0, dp(if (rows) 6 else 14))
                        repeat(columns) {
                            addView(ShelfCard(rows, coverHeight), LinearLayout.LayoutParams(0, -2, 1f))
                        }
                    }
                    repeat(columns) { column ->
                        val entry = entries.getOrNull(position * columns + column)
                        val existing = line.getChildAt(column)
                        val card = when (entry) {
                            is ShelfGridEntry.Remote -> remoteBookRow(entry.book, shelfCoverHeight = coverHeight, shelfRows = rows)
                            else -> (existing as? ShelfCard ?: ShelfCard(rows, coverHeight)).apply {
                                val book = (entry as? ShelfGridEntry.Local)?.book
                                if (book == null) clear() else bind(book, showArrivals && ShelfArrivals.isNew(book, now))
                            }
                        }
                        if (card !== existing) {
                            line.removeViewAt(column)
                            line.addView(card, column, LinearLayout.LayoutParams(0, -2, 1f))
                        }
                        card.visibility = if (entry == null) View.INVISIBLE else View.VISIBLE
                    }
                    return line
                }
            }
        }
        shelfScroll = scroll
        shelfItems = entries.mapNotNull { (it as? ShelfGridEntry.Local)?.book }
        shelfEntryIDs = entries.map(ShelfGridEntry::id)
        shelfOpeningReorders = when {
            tab == 0 -> { book -> !ShelfArrivals.isNew(book, now) }
            inSeries -> { _ -> false }
            currentSort == LibrarySort.RECENT -> { _ -> true }
            else -> { _ -> false }
        }
        shelfColumns = columns
        addLibraryContent(content, scroll, sidebarWidth)
        if (viewport != null) {
            val index = viewport.anchorId?.let(shelfEntryIDs::indexOf) ?: -1
            val position = if (index >= 0) index / columns + 1 else viewport.row
            scroll.setSelectionFromTop(position.coerceIn(0, scroll.count - 1), viewport.top)
        }
        restoreShelfAccessibilityFocus(scroll, viewport, resumeAccessibilityTarget)
        addNavigation(content)
        scheduleShelfArrivalChange(now)
    }

    private fun restoreShelfAccessibilityFocus(scroll: ListView, viewport: ShelfViewport?, resumeTarget: View?) {
        val requested = viewport?.focusBookId
        if (requested == null && resumeTarget == null) return
        if (!getSystemService(AccessibilityManager::class.java).isTouchExplorationEnabled) return
        scroll.viewTreeObserver.addOnGlobalLayoutListener(object : ViewTreeObserver.OnGlobalLayoutListener {
            override fun onGlobalLayout() {
                scroll.viewTreeObserver.removeOnGlobalLayoutListener(this)
                scroll.post {
                    if (shelfScroll !== scroll || document != null) return@post
                    if (resumeTarget != null && resumeTarget.getGlobalVisibleRect(Rect()) &&
                        (resumeTarget.isAccessibilityFocused ||
                            resumeTarget.performAccessibilityAction(AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS, null))) {
                        return@post
                    }
                    if (requested == null) return@post
                    fun visibleCard(bookId: String?): ShelfCard? {
                        if (bookId == null) return null
                        val index = shelfEntryIDs.indexOf(bookId)
                        if (index < 0) return null
                        val position = index / shelfColumns + 1 - scroll.firstVisiblePosition
                        if (position !in 0 until scroll.childCount) return null
                        val row = scroll.getChildAt(position) as? LinearLayout ?: return null
                        val card = row.getChildAt(index % shelfColumns) as? ShelfCard ?: return null
                        return card.takeIf { it.getGlobalVisibleRect(Rect()) }
                    }
                    (visibleCard(requested) ?: visibleCard(viewport?.anchorId))
                        ?.performAccessibilityAction(AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS, null)
                }
            }
        })
    }

    private fun addLibraryContent(parent: LinearLayout, main: View, sidebarWidth: Int) {
        if (tab == 1) {
            main.setOnDragListener { view, event ->
                when (event.action) {
                    DragEvent.ACTION_DRAG_STARTED -> event.clipDescription?.let {
                        it.hasMimeType("application/*") || it.hasMimeType("text/*")
                    } == true
                    DragEvent.ACTION_DRAG_ENTERED -> {
                        view.foreground = GradientDrawable().apply { setStroke(dp(2), palette.accent) }
                        true
                    }
                    DragEvent.ACTION_DRAG_EXITED, DragEvent.ACTION_DRAG_ENDED -> {
                        view.foreground = null
                        true
                    }
                    DragEvent.ACTION_DROP -> {
                        view.foreground = null
                        val clip = event.clipData ?: return@setOnDragListener false
                        val urls = (0 until clip.itemCount).mapNotNull { clip.getItemAt(it).uri }
                            .filter { it.scheme == "content" }.distinct()
                        if (urls.isEmpty()) return@setOnDragListener false
                        importUris(urls, dropPermissions = requestDragAndDropPermissions(event))
                        true
                    }
                    else -> true
                }
            }
        }
        val body = if (sidebarWidth == 0) main else LinearLayout(this).apply {
            addView(librarySidebar(), LinearLayout.LayoutParams(dp(sidebarWidth), -1))
            addView(main, LinearLayout.LayoutParams(0, -1, 1f))
        }
        parent.addView(body, LinearLayout.LayoutParams(-1, 0, 1f))
    }

    private fun librarySidebarWidth(available: Int): Int {
        val configuration = resources.configuration
        if (tab != 1 || configuration.screenWidthDp < 720) return 0
        if (configuration.fontScale < 1.8f) return 184

        val labels = shelfChoices(emptyList()) + listOf(getString(R.string.shelf_favorites), getString(R.string.shelf_manage))
        val paint = styledButton("").paint
        val widestWord = labels.flatMap { it.split(Regex("\\s+")) }.maxOf(paint::measureText)
        // Account for the panel's gutters and the button's own horizontal padding.
        val required = kotlin.math.ceil((widestWord + dp(36)) / resources.displayMetrics.density).toInt()
            .coerceAtLeast(184)
        return required.takeIf { available - it >= 520 } ?: 0
    }

    private fun librarySidebar(): View {
        val shelves = library.collections()
        val selected = selectedShelfIndex(shelves)
        val panel = column().apply {
            setPadding(dp(8), dp(8), dp(8), dp(12))
            setBackgroundColor(palette.paper)
        }
        fun addChoice(title: String, isCurrent: Boolean, activate: () -> Unit) {
            panel.addView(button(title, activate).apply {
                gravity = Gravity.START or Gravity.CENTER_VERTICAL
                isSelected = isCurrent
                if (isCurrent) setBackground(selectedOutline(12))
            }, LinearLayout.LayoutParams(-1, -2))
        }
        shelfChoices(shelves).forEachIndexed { index, title ->
            addChoice(title, index == selected) { selectShelf(index, shelves) }
        }
        addChoice(getString(R.string.shelf_favorites), favorites) { selectFavorites(true) }
        addChoice(getString(R.string.shelf_manage), false, ::manageCollections)
        return ScrollView(this).apply {
            setBackgroundColor(palette.paper)
            addView(panel)
        }
    }

    private inner class ShelfSelectionBar(stacked: Boolean) : LinearLayout(this@MainActivity) {
        private val count = label("", 14, bold = true).apply {
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        }
        private val organize = button(getString(R.string.shelf_organize_selection), ::showShelfSelectionActions)

        init {
            orientation = VERTICAL
            setBackgroundColor(palette.paper)
            if (stacked) {
                count.setPadding(dp(20), dp(8), dp(20), 0)
                addView(count)
            }
            addView(row().apply {
                if (!stacked) addView(count, LayoutParams(0, -2, 1f))
                addView(organize, if (stacked) LayoutParams(0, -2, 1f) else LayoutParams(-2, -2))
                addView(button(getString(R.string.done), ::finishShelfSelection))
            })
        }

        fun update(size: Int) {
            count.text = resources.getQuantityString(R.plurals.shelf_selected_count, size, size)
            organize.isEnabled = size > 0
            organize.alpha = if (organize.isEnabled) 1f else 0.45f
        }
    }

    private inner class ShelfCard(rows: Boolean, coverHeight: Int) : LinearLayout(this@MainActivity) {
        private val cover = ShelfCover(portraitHeightLimit = if (rows) null else dp(coverHeight))
        private val title = label("", 15, bold = true).apply {
            if (resources.configuration.fontScale >= 1.8f) {
                maxLines = 3
                ellipsize = android.text.TextUtils.TruncateAt.END
            } else maxLines = 2
        }
        private val facts = label("", 12)
        private val arrival = label(getString(R.string.added_today), 12, bold = true).apply { setTextColor(palette.accent) }
        private val status = label("", 12)
        private var currentBook: Book? = null
        private val checkMark = CheckBox(this@MainActivity).apply {
            isFocusable = false
            isClickable = false
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
            buttonTintList = ColorStateList.valueOf(palette.accent)
            if (!rows) background = rounded(palette.paper, 10)
        }
        private val actions = if (rows) readerIcon("", R.drawable.ic_source_more) {
            currentBook?.let(::showBookActions)
        } else null

        init {
            orientation = if (rows) HORIZONTAL else VERTICAL
            if (rows) gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(3), 0, dp(3), 0)
            if (rows) {
                addView(cover, LayoutParams(dp(44), dp(coverHeight)))
            } else {
                addView(FrameLayout(this@MainActivity).apply {
                    addView(cover, FrameLayout.LayoutParams(-2, -2, Gravity.CENTER_HORIZONTAL))
                    addView(checkMark, FrameLayout.LayoutParams(-2, -2, Gravity.TOP or Gravity.END))
                }, LayoutParams(-1, -2))
            }
            addView(column().apply {
                if (rows) setPadding(dp(12), 0, 0, 0)
                addView(title)
                addView(facts)
                addView(arrival)
                addView(status)
            }, if (rows) LayoutParams(0, -2, 1f) else LayoutParams(-1, -2))
            actions?.let {
                addView(it, LayoutParams(dp(48), dp(48)))
                addView(checkMark, LayoutParams(dp(48), dp(48)))
            }
            isFocusable = true
            setOnClickListener {
                val book = currentBook ?: return@setOnClickListener
                val selected = shelfSelection
                if (selected == null) open(book) else {
                    if (!selected.add(book.id)) selected.remove(book.id)
                    updateSelection()
                    shelfSelectionBar?.update(selected.size)
                    sendAccessibilityEvent(AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED)
                }
            }
            setOnLongClickListener {
                val book = currentBook?.takeIf { shelfSelection == null } ?: return@setOnLongClickListener false
                showBookActions(book)
                true
            }
        }

        override fun onInitializeAccessibilityNodeInfo(info: AccessibilityNodeInfo) {
            super.onInitializeAccessibilityNodeInfo(info)
            if (checkMark.visibility == View.VISIBLE) {
                info.className = CheckBox::class.java.name
                info.isCheckable = true
                info.isChecked = checkMark.isChecked
            }
        }

        private fun updateSelection() {
            val selected = shelfSelection
            val book = currentBook
            val choosing = selected != null && book != null
            checkMark.isChecked = book != null && selected?.contains(book.id) == true
            checkMark.visibility = if (choosing) View.VISIBLE else View.GONE
            actions?.visibility = if (choosing) View.GONE else View.VISIBLE
            isLongClickable = !choosing
            background = if (checkMark.isChecked) selectedOutline(10) else null
        }

        fun bind(book: Book, isArrival: Boolean) {
            currentBook = book
            updateSelection()
            cover.bind(book)
            title.text = book.title
            actions?.let {
                val description = getString(R.string.shelf_book_actions, book.title)
                it.contentDescription = description
                it.tooltipText = description
            }
            val position = if (tab == 1 && seriesMode) {
                seriesMetadata[book.id]?.firstOrNull { it.key == selectedSeriesKey }?.position?.label
            } else null
            facts.text = listOf(book.author, book.format, position?.let { getString(R.string.series_volume, it) }.orEmpty()).filter(String::isNotEmpty).joinToString(" · ")
            arrival.visibility = if (isArrival) View.VISIBLE else View.GONE
            val reread = rereadStatus(book)
            val cloud = cloudAccountPanel.value.integratedShelf
            val id = book.cloudId
            val cloudStatus = if (cloud != null && id != null && id !in cloud.originals.foreign && library.file(book).isFile)
                getString(R.string.cloud_local_available) else null
            val remote = cloud?.books?.firstOrNull { it.book.id == id }
            val statusText = listOfNotNull(reread, cloudStatus,
                remote?.let { getString(if (it.book.original) R.string.cloud_original_in_cloud_short else R.string.cloud_local_only) },
                remote?.lastReadingDevice).joinToString(" · ")
            val edition = remote?.takeIf { row -> cloud?.books.orEmpty().count { it.book.title == row.book.title } > 1 }
                ?.book?.id?.substringAfter(':')?.take(8)
            status.text = listOfNotNull(edition, statusText.takeIf(String::isNotEmpty)).joinToString("\n")
            status.visibility = if (status.text.isEmpty()) View.GONE else View.VISIBLE
            contentDescription = if (isArrival) {
                getString(R.string.arrival_book_description, book.title, book.format, arrival.text)
            } else "${book.title}，${book.format}"
        }

        fun clear() {
            currentBook = null
            updateSelection()
            cover.bind(null)
            contentDescription = null
            actions?.let {
                it.contentDescription = null
                it.tooltipText = null
            }
        }
    }

    private fun rereadStatus(book: Book): String? {
        val count = book.completedRereads
        if (book.isRereading) return getString(R.string.rereading_rounds, count)
        return if (count > 0) resources.getQuantityString(R.plurals.reread_rounds, count, count) else null
    }

    private fun homeReadingOverview(resumeFocus: ResumeFocusTarget?, onAccessibilityTarget: (View) -> Unit): View {
        val continuing = continuingBooks()
        val recent = continuing.take(3)
        val suggestions = recent.ifEmpty {
            listOfNotNull(books.firstOrNull { it.opened == 0L && it.showsInContinue && library.file(it).isFile })
        }
        val resumePanel = column()
        val remote = remoteShelfBooks().filter { it.position != null }
        if (remote.isNotEmpty()) {
            resumePanel.addView(row().apply {
                addView(label(getString(R.string.continue_reading), 18, bold = true), LinearLayout.LayoutParams(0, -2, 1f))
                if (continuing.size + remote.size > 3) {
                    addView(button(getString(R.string.all_in_progress)) { showContinuingBooks(continuing) })
                }
            })
            val entries = continuing.map { book ->
                cloudReadTime(book) to { row().apply {
                    addView(homeResumeCard(book, true, resumeFocus, onAccessibilityTarget) {},
                        LinearLayout.LayoutParams(0, -2, 1f))
                    addView(hideResumeButton(book, identifyBook = true), LinearLayout.LayoutParams(dp(48), dp(48)))
                } as View }
            } + remote.map { item -> (item.lastReadingAt ?: 0L) to { remoteBookRow(item) } }
            val featured = entries.sortedByDescending { it.first }.take(3)
            val width = resources.configuration.screenWidthDp
            if (featured.size == 1 || resources.configuration.fontScale >= 1.8f) {
                featured.forEach { resumePanel.addView(it.second()) }
            } else {
                val cardWidth = dp(minOf(320, if (width >= 720) 300 else (width - 72).coerceAtLeast(240)))
                resumePanel.addView(HorizontalScrollView(this).apply {
                    isHorizontalScrollBarEnabled = false
                    addView(row().apply {
                        gravity = Gravity.TOP
                        featured.forEach { entry ->
                            addView(entry.second(), LinearLayout.LayoutParams(cardWidth, -2).apply { marginEnd = dp(12) })
                        }
                    })
                })
            }
        } else if (suggestions.isNotEmpty()) {
            val first = suggestions.first()
            val title = getString(if (first.opened == 0L) R.string.recently_added else R.string.continue_reading)
            val configuration = resources.configuration
            val stacked = configuration.fontScale >= 1.3f && configuration.screenWidthDp < 600
            val heading = label(title, 18, bold = true)
            val actions = row().apply {
                setPadding(0, 0, 0, 0)
                if (continuing.size > 1) {
                    addView(button(getString(R.string.all_in_progress)) { showContinuingBooks(continuing) })
                }
                if (suggestions.size == 1) {
                    addView(hideResumeButton(first, identifyBook = false), LinearLayout.LayoutParams(dp(48), dp(48)))
                }
            }
            if (stacked) {
                resumePanel.addView(heading)
                resumePanel.addView(actions)
            } else {
                resumePanel.addView(row().apply {
                    addView(heading, LinearLayout.LayoutParams(0, -2, 1f))
                    addView(actions)
                })
            }
            if (suggestions.size == 1) {
                resumePanel.addView(homeResumeCard(first, false, resumeFocus, onAccessibilityTarget) {})
            } else {
                val strip = HomeResumeStrip(suggestions, homeResumeViewport)
                for ((index, book) in suggestions.withIndex()) {
                    val card = homeResumeCard(book, true, resumeFocus, onAccessibilityTarget) {
                        strip.capture(book.id)
                    }
                    strip.addCard(index, card, hideResumeButton(book, identifyBook = true))
                }
                resumePanel.addView(strip, LinearLayout.LayoutParams(-1, -2))
            }
        }
        val period = ReadingGoals.Period()
        homeGoalPeriod = period
        val elapsed = goals.elapsed(period.today)
        val dailyTarget = goals.daily * 60_000
        val completed = period.completedBooks(books).size
        val expanded = resources.configuration.screenWidthDp >= 720
        val goalPanel = column().apply {
            setPadding(dp(14), dp(4), dp(14), dp(12))
            setBackground(rounded(palette.paper, 18))
            addView(button(getString(R.string.reading_goals), ::showGoals).apply {
                gravity = Gravity.START or Gravity.CENTER_VERTICAL
                setPadding(0, paddingTop, paddingRight, paddingBottom)
            })
            val today = if (elapsed in 1_000L until 60_000L) {
                getString(R.string.goal_today_seconds, elapsed / 1_000, goals.daily)
            } else getString(R.string.goal_today_progress, elapsed / 60_000, goals.daily)
            addView(label(today, 14))
            addView(goalProgressBar(elapsed.coerceIn(0, dailyTarget.toLong()).toInt(), dailyTarget),
                LinearLayout.LayoutParams(-1, dp(16)))
            addView(label(getString(R.string.goal_annual_progress, completed, goals.annual), 14))
            if (expanded) {
                addView(goalProgressBar(completed, goals.annual), LinearLayout.LayoutParams(-1, dp(16)))
            }
        }
        if (!expanded) {
            return column().apply {
                if (suggestions.isNotEmpty() || remote.isNotEmpty()) addView(resumePanel)
                addView(goalPanel, LinearLayout.LayoutParams(-1, -2).apply {
                    if (suggestions.isNotEmpty() || remote.isNotEmpty()) topMargin = dp(12)
                })
            }
        }
        return row().apply {
            gravity = Gravity.TOP
            if (suggestions.isNotEmpty() || remote.isNotEmpty()) addView(resumePanel, LinearLayout.LayoutParams(0, -2, 3f))
            addView(goalPanel, LinearLayout.LayoutParams(0, -2, 2f).apply {
                if (suggestions.isNotEmpty() || remote.isNotEmpty()) marginStart = dp(20)
            })
        }
    }

    private fun hideResumeButton(book: Book, identifyBook: Boolean): View =
        readerIcon(
            if (identifyBook) getString(R.string.hide_book_from_continue, book.title)
            else getString(R.string.hide_from_continue),
            R.drawable.ic_hide_from_continue
        ) {
            val viewport = captureShelf()
            library.setContinueHidden(book.id, true)
            reload()
            showShelf(viewport)
        }

    private data class ShelfProgress(val position: Int?, val total: Int?, val caption: String?)

    private fun shelfProgress(book: Book): ShelfProgress {
        val folio = book.measuredFolio(measuredFolios.getString(book.id, null))
        // Preview, desktop and cloud imports can have a source anchor before local pagination.
        if (folio == null && book.readingPageCount == null &&
            (book.format == "TXT" || book.format == "EPUB")) {
            return ShelfProgress(null, null, null)
        }
        val position = (folio?.number ?: (book.page + 1)).takeIf { book.opened > 0 && it > 0 }
        val total = (folio?.total ?: book.readingPageCount)?.takeIf { position != null && it >= position }
        val progress = position?.let {
            if (total == null) getString(R.string.physical_page, it)
            else getString(R.string.page_of_count, it.toString(), total)
        }
        return ShelfProgress(position, total, progress)
    }

    private fun homeResumeCard(
        book: Book,
        inStrip: Boolean,
        resumeFocus: ResumeFocusTarget?,
        onAccessibilityTarget: (View) -> Unit,
        beforeOpen: () -> Unit
    ): View {
        val configuration = resources.configuration
        val stacked = configuration.fontScale >= 1.3f && (inStrip || configuration.screenWidthDp < 600)
        val openCaption = getString(if (book.opened == 0L) R.string.start_reading else R.string.continue_reading)
        val detail = rereadStatus(book) ?: book.format
        val (position, total, progress) = shelfProgress(book)
        val openButton = styledButton(openCaption).apply {
            isClickable = false
            isFocusable = false
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }
        return column().apply {
            setBackground(rounded(palette.paper, 18))
            setPadding(dp(12), dp(12), dp(if (inStrip) 40 else 12), dp(12))
            setOnClickListener {
                val focus = when {
                    isAccessibilityFocused -> ResumeFocus.ACCESSIBILITY
                    isFocused && !isInTouchMode -> ResumeFocus.KEYBOARD
                    else -> null
                }
                beforeOpen()
                open(book, restoreResumeFocus = focus)
            }
            isFocusable = true
            if (resumeFocus?.bookId == book.id) {
                when (resumeFocus.mode) {
                    ResumeFocus.ACCESSIBILITY -> onAccessibilityTarget(this)
                    ResumeFocus.KEYBOARD -> post {
                        if (isAttachedToWindow && !isInTouchMode) requestFocus()
                    }
                }
            }
            contentDescription = listOfNotNull(book.title, detail, progress, openCaption).joinToString("，")
            accessibilityDelegate = object : View.AccessibilityDelegate() {
                override fun onInitializeAccessibilityNodeInfo(host: View, info: AccessibilityNodeInfo) {
                    super.onInitializeAccessibilityNodeInfo(host, info)
                    info.className = Button::class.java.name
                }
            }
            addView(row().apply {
                importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
                addView(cover(book), LinearLayout.LayoutParams(dp(74), dp(111)))
                addView(column().apply {
                    setPadding(dp(14), 0, 0, 0)
                    addView(label(book.title, 19, bold = true).apply {
                        if (inStrip) {
                            maxLines = 3
                            ellipsize = android.text.TextUtils.TruncateAt.END
                        }
                    })
                    addView(label(detail, 13))
                    if (progress != null) addView(label(progress, 13))
                    cloudAccountPanel.value.integratedShelf?.books?.firstOrNull { it.book.id == book.cloudId }?.let { remote ->
                        remote.lastReadingDevice?.let { addView(label(it, 12)) }
                        if (remote.bookmarks.isNotEmpty()) addView(label(getString(R.string.cloud_bookmark_count, remote.bookmarks.size), 12))
                    }
                    if (position != null && total != null) {
                        addView(goalProgressBar(position, total), LinearLayout.LayoutParams(-1, dp(12)))
                    }
                    if (!stacked) addView(openButton)
                }, LinearLayout.LayoutParams(0, -2, 1f))
            })
            if (stacked) addView(openButton)
        }
    }

    private inner class HomeResumeStrip(
        private val books: List<Book>,
        private val saved: HomeResumeViewport?
    ) : HorizontalScrollView(this@MainActivity) {
        private val gap = dp(10)
        private val cards = row().apply {
            gravity = Gravity.TOP
            setPadding(0, 0, 0, 0)
        }
        private var restored = false

        init {
            isHorizontalScrollBarEnabled = false
            addView(cards, LayoutParams(-2, -2))
            setOnScrollChangeListener { _, _, _, _, _ ->
                if (restored && isAttachedToWindow) capture()
            }
        }

        fun addCard(index: Int, card: View, hide: View) {
            cards.addView(FrameLayout(this@MainActivity).apply {
                addView(card, FrameLayout.LayoutParams(-1, -2))
                addView(hide, FrameLayout.LayoutParams(dp(48), dp(48), Gravity.TOP or Gravity.END))
            }, LinearLayout.LayoutParams(0, -2).apply {
                if (index > 0) marginStart = gap
            })
        }

        override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
            val available = MeasureSpec.getSize(widthMeasureSpec).coerceAtLeast(1)
            val minimum = dp(if (resources.configuration.fontScale >= 1.3f) 285 else 240)
            val visible = ((available + gap) / (minimum + gap)).coerceIn(1, books.size)
            val peek = if (visible < books.size) minOf(dp(24), available / 10) else 0
            val width = ((available - gap * (visible - 1) - peek) / visible).coerceAtLeast(1)
            for (index in 0 until cards.childCount) cards.getChildAt(index).layoutParams.width = width
            super.onMeasure(widthMeasureSpec, heightMeasureSpec)
        }

        override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
            super.onLayout(changed, l, t, r, b)
            if (restored) return
            saved?.let { viewport ->
                val index = books.indexOfFirst { it.id == viewport.bookId }
                if (index >= 0) scrollTo(cards.getChildAt(index).left - viewport.offset, 0)
            }
            restored = true
        }

        fun capture(openingBookId: String? = null) {
            val index = if (openingBookId != null) books.indexOfFirst { it.id == openingBookId }
                else (0 until cards.childCount).firstOrNull { cards.getChildAt(it).right > scrollX } ?: return
            val card = cards.getChildAt(index) ?: return
            homeResumeViewport = HomeResumeViewport(books[index].id, card.left - scrollX)
        }
    }

    private fun goalProgressBar(value: Int, target: Int) =
        android.widget.ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
            max = target
            progress = value.coerceAtMost(target)
            progressTintList = ColorStateList.valueOf(palette.accent)
            if (usesHighContrast()) {
                // Tinting the system track preserves its low opacity.
                val track = GradientDrawable().apply {
                    setColor(palette.progressTrack)
                    setSize(0, dp(4))
                }
                (progressDrawable.mutate() as? LayerDrawable)?.setDrawableByLayerId(android.R.id.background, track)
            }
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }

    private fun librarySort(key: String): LibrarySort {
        val settings = ShelfDisplaySettings.fromLocal(preferences)
        return if (key == "finished") settings.finishedSort ?: LibrarySort.FINISHED else settings.sort ?: LibrarySort.RECENT
    }

    private fun sortPreference(key: String) =
        if (key == "finished") ShelfDisplaySettings.FINISHED_SORT_KEY else ShelfDisplaySettings.SORT_KEY

    private fun shelfKey(shelf: CollectionShelf?): String = when {
        shelf != null -> ShelfOrder.collection(shelf.id)
        favorites -> "favorites"
        readingFilter == ReadingFilter.WANT_TO_READ -> "want-to-read"
        readingFilter == ReadingFilter.FINISHED -> "finished"
        else -> "all"
    }

    private fun booksForShelf(shelf: CollectionShelf?): List<Book> {
        val key = shelfKey(shelf)
        return if (shelf != null) books.filter { it.id in shelf.bookIDs }
            else books.filter { ShelfOrder.includes(it, key) }
    }

    private fun matchesLibraryFormat(book: Book) = libraryFormat == null || book.format == libraryFormat

    private fun libraryFormatLabel(format: String?) = format ?: getString(R.string.library_all_formats)

    private fun chooseLibraryFormat() {
        val formats = listOf(null) + (books.map(Book::format) + listOfNotNull(libraryFormat)).toSortedSet()
        AlertDialog.Builder(this).setTitle(R.string.library_format_filter)
            .setSingleChoiceItems(formats.map(::libraryFormatLabel).toTypedArray(), formats.indexOf(libraryFormat)) { dialog, index ->
                val selected = formats[index]
                dialog.dismiss()
                if (selected != libraryFormat) {
                    libraryFormat = selected
                    showShelf()
                }
            }.setNegativeButton(getString(R.string.cancel), null).show()
    }

    private fun editShelfOrder(shelf: CollectionShelf?) {
        val key = shelfKey(shelf)
        val draft = library.manuallyOrdered(booksForShelf(shelf), key).toMutableList()
        val adapter = object : android.widget.BaseAdapter() {
            override fun getCount() = draft.size
            override fun getItem(position: Int) = draft[position]
            override fun getItemId(position: Int) = position.toLong()

            override fun getView(position: Int, convertView: View?, parent: android.view.ViewGroup): View {
                val book = getItem(position)
                fun move(destination: Int) {
                    java.util.Collections.swap(draft, position, destination)
                    notifyDataSetChanged()
                }
                return row().apply {
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(dp(16), 0, dp(8), 0)
                    addView(label(book.title, 16).apply { maxLines = 2 }, LinearLayout.LayoutParams(0, -2, 1f))
                    addView(button(getString(R.string.shelf_move_up)) { move(position - 1) }.apply {
                        isEnabled = position > 0
                        contentDescription = getString(R.string.shelf_move_book_up, book.title)
                    })
                    addView(button(getString(R.string.shelf_move_down)) { move(position + 1) }.apply {
                        isEnabled = position + 1 < draft.size
                        contentDescription = getString(R.string.shelf_move_book_down, book.title)
                    })
                }
            }
        }
        val list = ListView(this).apply {
            this.adapter = adapter
            divider = null
            setItemsCanFocus(true)
        }
        AlertDialog.Builder(this).setTitle(R.string.shelf_reorder).setView(list)
            .setNegativeButton(getString(R.string.cancel), null)
            .setPositiveButton(getString(R.string.save)) { _, _ ->
                runCatching { library.saveManualOrder(key, draft.map { it.id }) }.onSuccess {
                    preferences.edit().putString(sortPreference(key), LibrarySort.MANUAL.name).apply()
                    showShelf()
                }.onFailure { alert(getString(R.string.shelf_reorder), getString(R.string.shelf_reorder_failed)) }
            }.show()
    }

    private fun libraryDisplay() {
        val rows = preferences.getBoolean(ShelfDisplaySettings.ROWS_KEY, false)
        val shelf = library.collections().firstOrNull { it.id == selectedCollectionID }
        val key = shelfKey(shelf)
        val sort = librarySort(key)
        val options = buildList<Pair<String, () -> Unit>> {
            add(getString(if (rows) R.string.library_switch_to_covers else R.string.library_switch_to_list) to {
                preferences.edit().putBoolean(ShelfDisplaySettings.ROWS_KEY, !rows).apply()
                showShelf(captureShelf())
            })
            if (shelfSelection == null && shelfItems.isNotEmpty()) {
                add(getString(R.string.shelf_select_books) to {
                    shelfSelection = mutableSetOf()
                    showShelf(captureShelf())
                })
            }
            if (!seriesMode) {
                add(getString(R.string.library_sort_summary, getString(sort.labelResource)) to {
                    val sorts = LibrarySort.entries.filter { key == "finished" || it != LibrarySort.FINISHED }
                    AlertDialog.Builder(this@MainActivity).setTitle(R.string.library_sort)
                        .setSingleChoiceItems(sorts.map { getString(it.labelResource) }.toTypedArray(), sorts.indexOf(sort)) { dialog, which ->
                            preferences.edit().putString(sortPreference(key), sorts[which].name).apply()
                            dialog.dismiss()
                            showShelf()
                        }.setNegativeButton(getString(R.string.cancel), null).show()
                })
                if (booksForShelf(shelf).size > 1) {
                    add(getString(R.string.library_reorder_option) to { editShelfOrder(shelf) })
                }
            }
        }
        AlertDialog.Builder(this).setTitle(R.string.library_display)
            .setItems(options.map { it.first }.toTypedArray()) { _, index -> options[index].second() }
            .setNegativeButton(getString(R.string.cancel), null).show()
    }

    private fun finishShelfSelection() {
        shelfSelection = null
        showShelf(captureShelf())
    }

    private fun showShelfSelectionActions() {
        val selected = CollectionOrder.selected(shelfItems, shelfSelection.orEmpty())
        if (selected.isEmpty()) return
        val selectedBooks = books.filter { it.id in selected }
        val shelves = library.collections()
        val destinations = shelves.filterNot { it.bookIDs.containsAll(selected) }
        val currentShelf = shelves.firstOrNull { it.id == selectedCollectionID }
        val actions = buildList<Pair<Int, () -> Unit>> {
            if (selectedBooks.any { !it.favorite }) {
                add(R.string.favorite_add to { changeShelfSelection { library.setFavorites(selected, true) } })
            }
            if (selectedBooks.any(Book::favorite)) {
                add(R.string.favorite_remove to { changeShelfSelection { library.setFavorites(selected, false) } })
            }
            if (destinations.isNotEmpty()) {
                add(R.string.shelf_add_selection to {
                    AlertDialog.Builder(this@MainActivity).setTitle(R.string.shelf_add_selection)
                        .setItems(destinations.map(CollectionShelf::name).toTypedArray()) { _, index ->
                            changeShelfSelection { library.updateCollectionMembers(destinations[index].id, selected, emptySet()) }
                        }.setNegativeButton(R.string.cancel, null).show()
                })
            }
            add(R.string.shelf_create_with_selection to { editCollection(null, adding = selected) })
            if (currentShelf != null) {
                add(R.string.shelf_remove_selection to {
                    changeShelfSelection { library.updateCollectionMembers(currentShelf.id, emptySet(), selected) }
                })
            }
        }
        AlertDialog.Builder(this).setTitle(R.string.shelf_organize_selection)
            .setItems(actions.map { getString(it.first) }.toTypedArray()) { _, index -> actions[index].second() }
            .setNegativeButton(R.string.cancel, null).show()
    }

    private fun changeShelfSelection(operation: () -> Unit) {
        val viewport = captureShelf()
        runCatching(operation).onSuccess {
            reload()
            showShelf(viewport)
        }.onFailure { alert(getString(R.string.shelf_organize_selection), documentError(it)) }
    }

    private fun navigationRailWidth(): Int {
        val configuration = resources.configuration
        if (configuration.screenWidthDp < 840 || configuration.screenHeightDp < 480) return 0
        return if (configuration.fontScale >= 1.5f) 152 else 96
    }

    private fun switchMainTab(destination: Int) {
        if (destination == tab) {
            showShelf()
            return
        }
        abandonCatalogDownload()
        cancelReaderOpen()
        if (tab in 0..1) {
            val viewport = captureShelf()
            if (viewport == null) tabViewports.remove(tab) else tabViewports[tab] = viewport
        }
        shelfSelection = null
        tab = destination
        showShelf(tabViewports[destination])
    }

    private fun addHomeActions(content: LinearLayout, header: LinearLayout, heading: TextView, width: Int) {
        val actions = listOf(
            Triple(R.string.import_action, R.drawable.ic_home_import, ::pickFiles),
            Triple(R.string.library_search, R.drawable.ic_reader_find, ::search),
            Triple(R.string.library_appearance, R.drawable.ic_home_appearance, ::appearance),
            Triple(R.string.cloud_sync, R.drawable.ic_cloud_sync, { showCloudQueue(start = true) }),
            Triple(R.string.settings, R.drawable.ic_home_settings, ::settings)
        )
        val unrestricted = View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED)
        heading.measure(unrestricted, unrestricted)
        val room = dp(width) - header.paddingLeft - header.paddingRight - heading.measuredWidth
        val target = dp(48)
        val buttons = if (width < 600) emptyList() else actions.map { (label, icon, action) ->
            button(getString(label), action).apply {
                val glyph = checkNotNull(getDrawable(icon)).mutate().apply {
                    setTint(palette.accent)
                    setBounds(0, 0, dp(20), dp(20))
                }
                compoundDrawablePadding = dp(6)
                setCompoundDrawablesRelative(glyph, null, null, null)
                measure(unrestricted, unrestricted)
            }
        }
        if (buttons.isNotEmpty() && buttons.sumOf { it.measuredWidth } <= room) {
            buttons.forEach { header.addView(it) }
            return
        }
        // Give the title its own line if large text would crowd the four touch targets.
        val stacked = room < actions.size * target
        val bar = if (stacked) row().also { content.addView(it) } else header
        actions.forEach { (label, icon, action) ->
            val size = if (stacked) LinearLayout.LayoutParams(0, target, 1f) else LinearLayout.LayoutParams(target, target)
            bar.addView(readerIcon(getString(label), icon, action), size)
        }
    }

    private fun browseAllBooks(term: String = "", imported: Set<String> = emptySet()) {
        if (favorites || seriesMode || readingFilter != null || libraryFormat != null ||
            selectedCollectionID != null || query.isNotEmpty() || term.isNotEmpty() || imported.isNotEmpty()) {
            tabViewports.remove(1)
        }
        shelfSelection = null
        favorites = false
        seriesMode = false
        selectedSeriesKey = null
        readingFilter = null
        libraryFormat = null
        selectedCollectionID = null
        query = term
        seriesOverviewQuery = ""
        seriesOverviewViewport = null
        switchMainTab(1)
        if (imported.isNotEmpty()) {
            // Title and manual ordering may put even a fresh import far below the fold.
            val index = shelfEntryIDs.indexOfFirst { it in imported }
            if (index >= shelfColumns) shelfScroll?.let { list ->
                list.setSelectionFromTop(index / shelfColumns + list.headerViewsCount, 0)
            }
        }
    }

    private val navigationDestinations = listOf(
        R.string.home to R.drawable.ic_navigation_home,
        R.string.library to R.drawable.ic_navigation_library,
        R.string.sources to R.drawable.ic_navigation_sources
    )

    private fun Button.setNavigationIcon(icon: Int) {
        compoundDrawablePadding = dp(4)
        val drawable = getDrawable(icon)?.mutate()?.apply {
            setTint(if (isSelected) palette.accent else palette.ink)
            setBounds(0, 0, dp(24), dp(24))
        }
        setCompoundDrawables(null, drawable, null, null)
    }

    private fun navigationButton(index: Int, title: Int) =
        button(getString(title)) { switchMainTab(index) }.apply {
            isSelected = index == tab
            if (isSelected) background = selectedOutline(22)
        }

    private fun navigationRail() = ScrollView(this).apply {
        setBackgroundColor(palette.paper)
        isFillViewport = true
        addView(column().apply {
            setPadding(dp(6), dp(16), dp(6), dp(16))
            navigationDestinations.forEachIndexed { index, (title, icon) ->
                val item = navigationButton(index, title).apply {
                    setPadding(dp(2), dp(8), dp(2), dp(8))
                    maxLines = 2
                    minimumHeight = dp(64)
                    setNavigationIcon(icon)
                }
                addView(item, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(8) })
            }
        })
    }

    private fun addNavigation(content: LinearLayout) {
        if (navigationRailWidth() != 0) return
        content.addView(row().apply {
            setBackgroundColor(palette.paper)
            navigationDestinations.forEachIndexed { index, (title, icon) ->
                val item = navigationButton(index, title).apply {
                    if (resources.configuration.fontScale >= 1.5f) {
                        minimumHeight = dp(56)
                        setPadding(dp(4), dp(4), dp(4), dp(4))
                    } else {
                        minimumHeight = dp(64)
                        setPadding(dp(4), dp(6), dp(4), dp(6))
                        setNavigationIcon(icon)
                    }
                }
                addView(item, LinearLayout.LayoutParams(0, -2, 1f))
            }
        })
    }

    private fun showSources(content: LinearLayout, sourceY: Int, downloadViewport: DownloadViewport?, sourceFocus: SourceFocusTarget?) {
        var returnAnchor: View? = null
        var returnFocus: View? = null
        var sourceReturnControl: View? = null
        val shownPage = catalogPage
        val catalog = shownPage?.catalog
        val catalogViewport = shownPage?.viewport
        val catalogAnchors = mutableListOf<View>()
        val largeText = resources.configuration.fontScale >= 1.5f
        val downloadsSection = showingDownloads
        val headerWidth = resources.configuration.screenWidthDp - navigationRailWidth()
        val compactHeader = headerWidth < 440
        val stackedActions = headerWidth < 600 && resources.configuration.fontScale >= 1.3f
        val header = row()
        val actions = if (stackedActions) row() else header
        fun Button.openSource(control: SourceControl) {
            setOnClickListener {
                val mode = when {
                    isAccessibilityFocused -> SourceFocusMode.ACCESSIBILITY
                    isFocused && !isInTouchMode -> SourceFocusMode.KEYBOARD
                    else -> null
                }
                openCatalog(control.address, origin = mode?.let { SourceFocusTarget(control, it) })
            }
            if (sourceFocus?.control == control) sourceReturnControl = this
        }
        fun addAction(title: Int, icon: Int, enabled: Boolean = true, description: Int = title, action: () -> Unit) {
            val control = if (compactHeader && !stackedActions) {
                readerIcon(getString(description), icon, action).apply { tooltipText = getString(title) }
            } else button(getString(title), action).apply {
                if (description != title) contentDescription = getString(description)
                if (stackedActions) {
                    minimumWidth = 0
                    minWidth = 0
                }
            }
            control.isEnabled = enabled
            actions.addView(control, when {
                stackedActions -> LinearLayout.LayoutParams(0, -2, 1f)
                compactHeader -> LinearLayout.LayoutParams(dp(48), dp(48))
                else -> LinearLayout.LayoutParams(-2, -2)
            })
        }
        if (catalog != null) addAction(R.string.back, R.drawable.ic_reader_back) { handleBack() }
        header.addView(label(catalog?.title ?: getString(R.string.sources), 26, bold = true).apply {
            minimumHeight = dp(56)
            maxLines = if (stackedActions) 3 else 2
            ellipsize = android.text.TextUtils.TruncateAt.END
        }, LinearLayout.LayoutParams(0, -2, 1f))
        if (catalog == null && !downloadsSection) {
            val description = if (sourceState.all.isNotEmpty()) R.string.source_refresh_all else R.string.refresh
            addAction(R.string.refresh, android.R.drawable.ic_popup_sync, !sourcePending, description) { refreshSources() }
            addAction(R.string.add, android.R.drawable.ic_input_add, !sourcePending) { addSource() }
        } else if (catalog == null) {
            addAction(R.string.refresh, android.R.drawable.ic_popup_sync) { showShelf() }
            addAction(R.string.download_add, android.R.drawable.ic_input_add, action = ::addDirectDownload)
        } else {
            val action = if (shownPage.offlineError == null) R.string.refresh else R.string.retry
            addAction(action, android.R.drawable.ic_popup_sync, !sourcePending) {
                catalogPage?.let { openCatalog(it.address, reload = true) }
            }
        }
        content.addView(header)
        if (stackedActions) content.addView(actions)
        shownPage?.offlineError?.let { error ->
            content.addView(label(getString(R.string.source_offline_catalog, sourceLoadError(error)), 14).apply {
                accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
            })
        }
        if (catalog == null) {
            val sections = row()
            val options = listOf(R.string.subscriptions to false, R.string.downloads to true).map { (label, selectedDownloads) ->
                button(getString(label)) {
                    if (showingDownloads != selectedDownloads) {
                        showingDownloads = selectedDownloads
                        preferences.edit().putBoolean("source_show_downloads", selectedDownloads).apply()
                        showShelf()
                    }
                }.apply {
                    isSelected = downloadsSection == selectedDownloads
                    if (isSelected) background = selectedOutline(18)
                }
            }
            val halfWidth = (dp(headerWidth) - sections.paddingLeft - sections.paddingRight) / 2
            val stackSections = options.any {
                android.text.Layout.getDesiredWidth(it.text, it.paint) + it.compoundPaddingLeft + it.compoundPaddingRight > halfWidth
            }
            if (stackSections) sections.orientation = LinearLayout.VERTICAL
            for (option in options) {
                sections.addView(option, if (stackSections) LinearLayout.LayoutParams(-1, -2)
                    else LinearLayout.LayoutParams(0, -2, 1f))
            }
            content.addView(sections)
        }
        val list = column().apply { setPadding(dp(18), dp(8), dp(18), dp(24)) }
        if (sourcePending && (catalog != null || !downloadsSection)) {
            list.addView(label(getString(R.string.loading_sources), 16))
        }
        if (catalog == null && !downloadsSection) {
            sourceState.all.entries.sortedBy { it.value.toString() }.forEach { (address, storedTitle) ->
                val title = storedTitle.toString()
                list.addView(row().apply {
                    setPadding(0, 0, 0, 0)
                    addView(styledButton(title).apply {
                        openSource(SourceControl(address))
                        gravity = Gravity.CENTER_VERTICAL or Gravity.START
                        setOnLongClickListener {
                            confirmRemoveSubscription(address, title)
                            true
                        }
                    }, LinearLayout.LayoutParams(0, -2, 1f))
                    val actions = iconButton(getString(R.string.source_actions, title), R.drawable.ic_source_more)
                    actions.setOnClickListener { anchor ->
                        PopupMenu(this@MainActivity, anchor).apply {
                            menu.add(R.string.refresh).setEnabled(!sourcePending).setOnMenuItemClickListener {
                                refreshSources(address)
                                true
                            }
                            menu.add(R.string.remove).setOnMenuItemClickListener {
                                confirmRemoveSubscription(address, title)
                                true
                            }
                            show()
                        }
                    }
                    addView(actions, LinearLayout.LayoutParams(dp(48), dp(48)))
                })
            }
        } else if (catalog == null) {
            list.addView(android.widget.Switch(this).apply {
                text = getString(R.string.wifi_downloads)
                setTextColor(palette.ink)
                minHeight = dp(48)
                isChecked = downloads.wifiOnly
                setOnCheckedChangeListener { _, checked ->
                    try { downloads.wifiOnly = checked }
                    catch (_: Exception) { alert(getString(R.string.downloads), getString(R.string.download_settings_failed)) }
                }
            })
            val records = downloads.records()
            renderedDownloads = records
            val completed = records.filter { it.status == DownloadManager.STATUS_SUCCESSFUL }
            if (completed.isNotEmpty()) {
                list.addView(button(getString(R.string.download_clear_completed)) {
                    val ids = completed.map { it.id }.toSet()
                    AlertDialog.Builder(this)
                        .setTitle(R.string.download_clear_completed_prompt)
                        .setMessage(R.string.download_clear_completed_message)
                        .setNegativeButton(R.string.cancel, null)
                        .setPositiveButton(R.string.download_clear_completed) { _, _ ->
                            worker.execute {
                                val failed = runCatching { downloads.removeCompleted(ids) }.isFailure
                                runOnUiThread {
                                    if (isDestroyed || isFinishing) return@runOnUiThread
                                    resumeDownloadMonitor = true
                                    scheduleDownloadCheck()
                                    if (tab != 2 || !showingDownloads ||
                                        sourceCatalog != null || document != null || opening) return@runOnUiThread
                                    showShelf()
                                    if (failed) alert(getString(R.string.downloads), getString(R.string.download_change_failed))
                                }
                            }
                        }
                        .show()
                })
            }
            if (records.isEmpty()) list.addView(label(getString(R.string.no_downloads), 14))
            records.forEachIndexed { index, job ->
                val imported = job.libraryBookId?.let { id ->
                    books.firstOrNull { it.id == id && library.file(it).isFile }
                }?.takeIf { job.status == DownloadManager.STATUS_SUCCESSFUL }
                val status = getString(when (job.status) {
                    DownloadManager.STATUS_SUCCESSFUL -> if (imported == null) R.string.downloaded else R.string.in_library
                    DownloadManager.STATUS_FAILED -> when (job.rejection) {
                        SourceDownloads.Rejection.TOO_LARGE -> R.string.download_rejected_size
                        SourceDownloads.Rejection.EMPTY -> R.string.download_rejected_empty
                        SourceDownloads.Rejection.UNEXPECTED_HTML -> R.string.download_rejected_html
                        null -> R.string.download_failed
                    }
                    DownloadManager.STATUS_PAUSED -> when (job.pause) {
                        SourceDownloads.Pause.WIFI -> R.string.download_waiting_wifi
                        SourceDownloads.Pause.NETWORK -> R.string.download_waiting_network
                        SourceDownloads.Pause.RETRY -> R.string.download_waiting_retry
                        null -> if (job.wifiOnly) R.string.download_pending_wifi_only else R.string.download_paused
                    }
                    DownloadManager.STATUS_PENDING -> if (job.wifiOnly) R.string.download_pending_wifi_only else R.string.download_pending
                    SourceDownloads.CANCELLED -> R.string.download_cancelled
                    else -> R.string.downloading
                })
                val heading = label("${job.name} · $status", 16)
                if (downloadViewport?.jobId == job.id) returnAnchor = heading
                list.addView(heading)
                fun viewportFor(jobId: Long, focus: DownloadFocus? = null): DownloadViewport {
                    val scrollY = sourceScroll?.scrollY ?: 0
                    return DownloadViewport(jobId, heading.top - scrollY, scrollY, focus)
                }
                val actions = if (largeText) column() else row()
                list.addView(actions.apply {
                    if (job.status == DownloadManager.STATUS_SUCCESSFUL) {
                        addView(button(getString(R.string.preview)) {
                            previewDownload(job, viewportFor(job.id, DownloadFocus.PREVIEW))
                        }.apply {
                            if (downloadViewport?.jobId == job.id && downloadViewport.focus == DownloadFocus.PREVIEW) {
                                returnFocus = this
                            }
                        })
                        if (imported == null) {
                            addView(button(getString(R.string.add_to_library)) { importDownload(job) })
                        } else {
                            addView(button(getString(R.string.open_downloaded_book)) {
                                if (!opening && document == null) {
                                    downloadReturn = viewportFor(job.id, DownloadFocus.OPEN_BOOK)
                                    open(imported)
                                }
                            }.apply {
                                if (downloadViewport?.jobId == job.id && downloadViewport.focus == DownloadFocus.OPEN_BOOK) {
                                    returnFocus = this
                                }
                            })
                        }
                    } else if (job.status == DownloadManager.STATUS_FAILED || job.status == SourceDownloads.CANCELLED) {
                        addView(button(getString(R.string.retry)) {
                            try {
                                val replacement = downloads.retry(job)
                                DownloadMonitorService.start(this@MainActivity)
                                scheduleDownloadCheck()
                                showShelf(downloadViewport = viewportFor(replacement))
                            } catch (_: Exception) { alert(getString(R.string.downloads), getString(R.string.download_change_failed)) }
                        })
                    }
                    val inProgress = job.status in setOf(DownloadManager.STATUS_PENDING, DownloadManager.STATUS_RUNNING, DownloadManager.STATUS_PAUSED)
                    addView(button(getString(if (inProgress) R.string.cancel else R.string.remove)) {
                        try {
                            val anchor = if (inProgress) {
                                downloads.cancel(job.id)
                                job.id
                            } else {
                                downloads.remove(job.id)
                                (records.getOrNull(index + 1) ?: records.getOrNull(index - 1))?.id
                            }
                            resumeDownloadMonitor = true
                            scheduleDownloadCheck()
                            if (anchor != null) showShelf(downloadViewport = viewportFor(anchor))
                            else showShelf(sourceY = sourceScroll?.scrollY ?: 0)
                        } catch (_: Exception) { alert(getString(R.string.downloads), getString(R.string.download_change_failed)) }
                    })
                }, LinearLayout.LayoutParams(-1, -2))
            }
        } else {
            val occurrences = mutableMapOf<SourceControl, Int>()
            catalog.entries.forEach { entry ->
                val heading = label(entry.title, 17, bold = true)
                catalogAnchors.add(heading)
                list.addView(heading)
                if (entry.links.isEmpty()) list.addView(label(getString(R.string.no_links), 14))
                entry.links.forEach linkRow@{ link ->
                    val title = link.title ?: getString(when (link.action) {
                        CatalogLink.Action.DOWNLOAD -> R.string.source_download_action
                        CatalogLink.Action.CATALOG -> R.string.source_catalog_action
                        CatalogLink.Action.WEB -> R.string.source_web_action
                    })
                    if (link.action == CatalogLink.Action.DOWNLOAD) {
                        val key = SourceControl(link.url.toString(), entry.title)
                        val occurrence = occurrences.getOrDefault(key, 0)
                        occurrences[key] = occurrence + 1
                        val control = key.copy(occurrence = occurrence)
                        val options = catalogDownloadRow(list, shownPage, link, title, control)
                        if (sourceFocus?.control == control) sourceReturnControl = options
                        return@linkRow
                    }
                    list.addView(styledButton(title).apply {
                        when (link.action) {
                            CatalogLink.Action.CATALOG -> {
                                val key = SourceControl(link.url.toString(), entry.title)
                                val occurrence = occurrences.getOrDefault(key, 0)
                                occurrences[key] = occurrence + 1
                                contentDescription = "${entry.title} · $title"
                                openSource(key.copy(occurrence = occurrence))
                            }
                            CatalogLink.Action.WEB -> setOnClickListener {
                                try { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(link.url.toString()))) }
                                catch (_: Exception) { alert(getString(R.string.sources), getString(R.string.source_web_failed)) }
                            }
                            CatalogLink.Action.DOWNLOAD -> Unit
                        }
                    })
                }
            }
            catalog.next?.let { link ->
                val nextPage = styledButton(getString(R.string.next_page)).apply { openSource(SourceControl(link.toString())) }
                catalogAnchors.add(nextPage)
                list.addView(nextPage)
            }
        }
        val scroll = ScrollView(this).apply { addView(list) }
        sourceScroll = scroll
        scroll.setOnScrollChangeListener { _, _, y, _, _ ->
            if (sourceScroll === scroll) {
                if (shownPage != null) {
                    shownPage.scrollY = y
                    if (catalogAnchors.isNotEmpty()) {
                        val match = catalogAnchors.binarySearchBy(y) { it.top }
                        val index = if (match >= 0) match else (-match - 2).coerceAtLeast(0)
                        shownPage.viewport = CatalogViewport(index, catalogAnchors[index].top - y)
                    }
                } else if (downloadsSection) downloadsScrollY = y else subscriptionsScrollY = y
            }
        }
        content.addView(scroll, LinearLayout.LayoutParams(-1, 0, 1f))
        if (sourceY > 0 || catalogViewport != null || downloadViewport != null || sourceFocus != null) scroll.post {
            if (sourceScroll !== scroll) return@post
            val catalogY = catalogViewport?.let { viewport ->
                catalogAnchors.getOrNull(viewport.entryIndex)?.let { it.top - viewport.top }
            }
            val y = if (downloadViewport == null) catalogY ?: sourceY else returnAnchor?.let { anchor ->
                val recordedTop = downloadViewport.top
                val action = returnFocus
                val actionOffset = action?.let { it.top + (it.parent as View).top - anchor.top } ?: 0
                // Keep the original position when the action still fits at least partly in the viewport.
                val actionTop = recordedTop + actionOffset
                val visibleTop = (scroll.height - anchor.height - dp(56)).coerceAtLeast(0)
                val restoredTop = if (action != null && actionTop < scroll.height && actionTop + action.height > 0) {
                    recordedTop
                } else {
                    recordedTop.coerceIn(0, visibleTop)
                }
                anchor.top - restoredTop
            } ?: downloadViewport.scrollY
            scroll.scrollTo(0, y)
            // Reflow can put a different heading at the top until the original width returns.
            if (shownPage != null && catalogY != null) shownPage.viewport = catalogViewport
            if (sourceFocus != null && sourceReturnControl != null) scroll.post restoreSourceFocus@ {
                if (sourceScroll !== scroll || document != null || opening) return@restoreSourceFocus
                val target = sourceReturnControl?.takeIf { it.getGlobalVisibleRect(Rect()) } ?: return@restoreSourceFocus
                when (sourceFocus.mode) {
                    SourceFocusMode.KEYBOARD -> if (!target.isInTouchMode) target.requestFocus()
                    SourceFocusMode.ACCESSIBILITY -> if (getSystemService(AccessibilityManager::class.java).isTouchExplorationEnabled) {
                        target.performAccessibilityAction(AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS, null)
                    }
                }
            }
            if (downloadViewport?.focus != null &&
                getSystemService(AccessibilityManager::class.java).isTouchExplorationEnabled) {
                scroll.post {
                    if (sourceScroll !== scroll || document != null || opening) return@post
                    val target = returnFocus?.takeIf { it.getGlobalVisibleRect(Rect()) }
                        ?: returnAnchor?.takeIf { it.getGlobalVisibleRect(Rect()) }
                    target?.performAccessibilityAction(AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS, null)
                }
            }
        }
    }

    private fun catalogDownloadRow(list: LinearLayout, page: CatalogPage, link: CatalogLink, title: String,
                                   control: SourceControl): ImageButton {
        val format = link.filename.substringAfterLast('.').uppercase()
        val label = getString(R.string.source_download_options, control.entryTitle, format)
        val options = iconButton(label, R.drawable.ic_source_more)
        val plain = button(title) { beginCatalogDownload(page, link, control, options, null) }
        list.addView(row().apply {
            setPadding(0, 0, 0, 0)
            addView(plain, LinearLayout.LayoutParams(0, -2, 1f))
            addView(options, LinearLayout.LayoutParams(dp(48), dp(48)))
        })
        val update: (CatalogDownload?) -> Unit = { pending ->
            val selected = pending?.origin?.control == control
            val cancel = selected && pending?.importing == false
            options.isEnabled = !sourcePending && (pending == null || cancel)
            options.setImageResource(if (cancel) android.R.drawable.ic_menu_close_clear_cancel else R.drawable.ic_source_more)
            options.contentDescription = if (cancel) getString(R.string.source_download_cancel, control.entryTitle) else label
            options.tooltipText = options.contentDescription
            plain.isEnabled = !selected
            plain.text = if (cancel) getString(R.string.downloading) else title
        }
        catalogDownloadRows.add(update)
        update(catalogDownload)
        options.setOnClickListener {
            val pending = catalogDownload
            if (pending != null) {
                if (pending.origin.control != control || pending.importing) return@setOnClickListener
                abandonCatalogDownload()
                try {
                    if (downloads.records().any { it.id == pending.id && it.isActive }) downloads.cancel(pending.id)
                } catch (_: Exception) { alert(getString(R.string.downloads), getString(R.string.download_change_failed)) }
                scheduleDownloadCheck()
                return@setOnClickListener
            }
            PopupMenu(this, options).apply {
                menu.add(R.string.source_download_preview).setOnMenuItemClickListener {
                    beginCatalogDownload(page, link, control, options, CatalogAction.PREVIEW)
                    true
                }
                menu.add(R.string.source_download_import).setOnMenuItemClickListener {
                    beginCatalogDownload(page, link, control, options, CatalogAction.IMPORT)
                    true
                }
                show()
            }
        }
        return options
    }

    private fun beginCatalogDownload(page: CatalogPage, link: CatalogLink, control: SourceControl,
                                     button: ImageButton, action: CatalogAction?) {
        if (!foreground || tab != 2 || catalogPage !== page || opening || document != null ||
            (action != null && (catalogDownload != null || sourcePending))) return
        try {
            val id = downloads.enqueue(link.url, link.filename, reuseFailed = true)
            if (action == null) {
                alert(getString(R.string.downloads), getString(R.string.download_enqueued))
            } else {
                val mode = if (button.isAccessibilityFocused) SourceFocusMode.ACCESSIBILITY else SourceFocusMode.KEYBOARD
                catalogDownload = CatalogDownload(id, page, SourceFocusTarget(control, mode), action)
                catalogDownloadRows.forEach { it(catalogDownload) }
            }
            DownloadMonitorService.start(this)
            scheduleDownloadCheck()
        } catch (_: Exception) { alert(getString(R.string.downloads), getString(R.string.download_change_failed)) }
    }

    // The queue survives navigation. A one-shot action belongs only to its visible catalog.
    private fun abandonCatalogDownload() {
        if (catalogDownload == null) return
        catalogDownload = null
        catalogDownloadRows.forEach { it(null) }
    }

    private fun finishCatalogDownload(request: CatalogDownload, job: SourceDownloads.Download?) {
        if (tab != 2 || catalogPage !== request.page || sourcePending || document != null || opening) {
            abandonCatalogDownload()
            return
        }
        if (job?.isActive == true) return
        if (job == null || job.status != DownloadManager.STATUS_SUCCESSFUL) {
            abandonCatalogDownload()
            if (job?.status != SourceDownloads.CANCELLED) {
                val message = when (job?.rejection) {
                    SourceDownloads.Rejection.UNEXPECTED_HTML -> R.string.download_rejected_html
                    SourceDownloads.Rejection.TOO_LARGE -> R.string.download_rejected_size
                    SourceDownloads.Rejection.EMPTY -> R.string.download_rejected_empty
                    null -> R.string.source_download_failed
                }
                alert(getString(R.string.downloads), getString(message))
            }
            return
        }
        if (request.action == CatalogAction.PREVIEW) {
            abandonCatalogDownload()
            request.page.returnFocus = request.origin
            val preview = PreviewResume(job.id, 0, null, request.page.scrollY, keepVerticalRunsTogether = true)
            openReader(job.name, null, preview = preview) { downloads.copyPreview(job.id, cacheDir) }
        } else {
            request.importing = true
            catalogDownloadRows.forEach { it(request) }
            importDownload(job, request)
        }
    }

    private fun refreshSources(onlyAddress: String? = null) {
        if (sourcePending) return
        val saved = sourceState.all.filterKeys { onlyAddress == null || it == onlyAddress }.toSortedMap()
        if (saved.isEmpty()) {
            showShelf(sourceY = sourceScroll?.scrollY ?: 0)
            return
        }
        sourcePending = true
        showShelf(sourceY = sourceScroll?.scrollY ?: 0)
        sourceWorker.execute {
            val refreshed = mutableMapOf<String, Result<String>>()
            for (address in saved.keys) {
                if (Thread.currentThread().isInterrupted) break
                refreshed[address] = runCatching { catalogStore.load(BookSources.address(address), reload = true).title }
            }
            runOnUiThread {
                if (isDestroyed || isFinishing) return@runOnUiThread
                sourcePending = false
                val remaining = refreshed.filterKeys(sourceState::contains)
                if (tab == 2 && sourceCatalog == null) {
                    showShelf(sourceY = sourceScroll?.scrollY ?: 0)
                    val failures = remaining.mapNotNull { (address, result) ->
                        result.exceptionOrNull()?.let { "${saved[address]}: ${sourceLoadError(it)}" }
                    }
                    if (failures.isNotEmpty()) alert(getString(R.string.sources), failures.joinToString("\n"))
                }
            }
        }
    }

    private fun confirmRemoveSubscription(address: String, title: String) {
        AlertDialog.Builder(this).setTitle(title)
            .setMessage(R.string.source_remove_prompt)
            .setNegativeButton(R.string.cancel, null)
            .setPositiveButton(R.string.remove) { _, _ ->
                catalogStore.remove(address)
                showShelf(sourceY = sourceScroll?.scrollY ?: 0)
            }
            .show()
    }

    private fun addDirectDownload() {
        val formats = BookSources.bookExtensions.toList()
        val input = EditText(this).apply {
            hint = getString(R.string.download_address)
            inputType = android.text.InputType.TYPE_CLASS_TEXT or android.text.InputType.TYPE_TEXT_VARIATION_URI
            setSingleLine()
        }
        val format = android.widget.Spinner(this).apply {
            contentDescription = getString(R.string.download_format)
            adapter = android.widget.ArrayAdapter(
                this@MainActivity, android.R.layout.simple_spinner_dropdown_item,
                listOf(getString(R.string.download_format_auto)) + formats.map { it.uppercase() }
            )
            minimumHeight = dp(48)
        }
        val validation = TextView(this).apply {
            visibility = View.GONE
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        }
        fun showValidation(message: Int) {
            validation.setText(message)
            validation.visibility = View.VISIBLE
        }
        val fields = column().apply {
            setPadding(dp(20), dp(8), dp(20), dp(8))
            addView(input, LinearLayout.LayoutParams(-1, -2))
            addView(format, LinearLayout.LayoutParams(-1, -2))
            addView(validation, LinearLayout.LayoutParams(-1, -2))
        }
        val dialog = AlertDialog.Builder(this).setTitle(R.string.download_add)
            .setView(ScrollView(this).apply { addView(fields) })
            .setNegativeButton(R.string.cancel, null)
            .setPositiveButton(R.string.source_download_action, null)
            .show()
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
            val url = runCatching { BookSources.address(input.text.toString()) }.getOrElse {
                showValidation(R.string.source_invalid_address)
                return@setOnClickListener
            }
            val name = url.path.orEmpty().substringAfterLast('/')
            val inferred = name.substringAfterLast('.', "").lowercase()
            val extension = formats.getOrNull(format.selectedItemPosition - 1)
                ?: inferred.takeIf(BookSources.bookExtensions::contains)
            if (extension == null) {
                showValidation(R.string.download_select_format)
                return@setOnClickListener
            }
            val stem = name.substringBeforeLast('.', name).take(150).ifBlank { getString(R.string.download_file) }
            try {
                downloads.enqueue(url, "$stem.$extension")
                DownloadMonitorService.start(this)
                scheduleDownloadCheck()
                dialog.dismiss()
                showShelf()
            } catch (_: Exception) {
                showValidation(R.string.download_change_failed)
            }
        }
    }

    private fun addSource() {
        val input = EditText(this).apply { hint = getString(R.string.source_address); inputType = android.text.InputType.TYPE_TEXT_VARIATION_URI }
        AlertDialog.Builder(this).setTitle(R.string.source_add).setView(input).setNegativeButton(getString(R.string.cancel), null)
            .setPositiveButton(getString(R.string.add)) { _, _ -> openCatalog(input.text.toString(), subscribe = true) }.show()
    }

    private fun openCatalog(address: String, subscribe: Boolean = false, reload: Boolean = false, origin: SourceFocusTarget? = null) {
        if (sourcePending) return
        abandonCatalogDownload()
        sourcePending = true
        val parent = catalogPage
        showShelf(sourceY = sourceScroll?.scrollY ?: 0)
        sourceWorker.execute {
            val result = runCatching {
                val url = runCatching { BookSources.address(address) }.getOrElse {
                    throw BookSources.InvalidAddress(it)
                }
                url to catalogStore.open(url, subscribe, reload)
            }
            runOnUiThread {
                if (isDestroyed || isFinishing) return@runOnUiThread
                sourcePending = false
                var scrollY = sourceScroll?.scrollY ?: 0
                val stillHere = tab == 2 && catalogPage === parent &&
                    (parent != null || !showingDownloads && (subscribe || sourceState.contains(address)))
                result.onSuccess { (url, opened) ->
                    val resolvedAddress = url.toString()
                    if (stillHere) {
                        if (!reload) {
                            if (parent == null) {
                                subscriptionsScrollY = scrollY
                                subscriptionReturnFocus = origin
                            } else {
                                parent.scrollY = scrollY
                                parent.returnFocus = origin
                                catalogBack.add(parent)
                            }
                            scrollY = 0
                        }
                        catalogPage = if (reload && parent != null) parent.refreshed(resolvedAddress, opened, scrollY)
                        else CatalogPage(resolvedAddress, opened.catalog, scrollY, offlineError = opened.offlineError)
                    }
                }.onFailure { error ->
                    if (stillHere) alert(getString(R.string.sources), sourceLoadError(error))
                }
                if (tab == 2 && document == null && !opening) showShelf(sourceY = scrollY)
            }
        }
    }

    private fun sourceLoadError(error: Throwable): String = when (error) {
        is BookSources.InvalidAddress -> getString(R.string.source_invalid_address)
        is BookSources.HttpFailure -> getString(R.string.source_http_failure, error.status)
        is CatalogStore.SaveFailure -> getString(R.string.source_save_failed)
        else -> getString(R.string.source_load_failed)
    }

    private fun importDownload(job: SourceDownloads.Download, request: CatalogDownload? = null) {
        worker.execute {
            if (request != null && request !== catalogDownload) return@execute
            val result = runCatching {
                val book = downloads.open(job.id).use { library.importBook(job.name, it) }
                runCatching { downloads.recordImport(job.id, book.id) }.isSuccess
            }
            runOnUiThread {
                if (isDestroyed || isFinishing) return@runOnUiThread
                if (request != null) {
                    if (request !== catalogDownload) {
                        if (result.isSuccess) refreshTransferredBooks()
                        return@runOnUiThread
                    }
                    abandonCatalogDownload()
                }
                result.onSuccess { tracked ->
                    refreshTransferredBooks()
                    val message = if (tracked) R.string.added_to_library else R.string.download_change_failed
                    if (document != null || opening) {
                        android.widget.Toast.makeText(this, message, android.widget.Toast.LENGTH_SHORT).show()
                    } else alert(getString(R.string.library), getString(message))
                }.onFailure {
                    scheduleDownloadCheck()
                    alert(getString(R.string.import_failed), documentError(it))
                }
            }
        }
    }

    private fun cover(book: Book) = ShelfCover().apply { bind(book) }

    @SuppressLint("AppCompatCustomView")
    private inner class ShelfCover(private val portraitHeightLimit: Int? = null) : ImageView(this@MainActivity) {
        private var book: Book? = null
        private var loading: java.util.concurrent.Future<*>? = null
        private var showingOriginal = false
        private val coverTitlePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
        }
        private val shadePaint = Paint()

        init {
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
            background = rounded(palette.selected, 5)
            clipToOutline = true
        }

        override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
            val limit = portraitHeightLimit
            if (limit == null) {
                super.onMeasure(widthMeasureSpec, heightMeasureSpec)
                return
            }
            val width = resolveSize(limit * 2 / 3, widthMeasureSpec)
            setMeasuredDimension(width, resolveSize(width * 3 / 2, heightMeasureSpec))
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val title = book?.title ?: return
            if (showingOriginal || portraitHeightLimit == null || width < dp(84) ||
                resources.configuration.fontScale >= 1.5f || title.isBlank()) return
            val inset = dp(6)
            coverTitlePaint.textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 12f, resources.displayMetrics)
            val layout = StaticLayout.Builder.obtain(title, 0, title.length, coverTitlePaint, width - 2 * inset)
                .setAlignment(Layout.Alignment.ALIGN_NORMAL)
                .setTextDirection(TextDirectionHeuristics.FIRSTSTRONG_LTR)
                .setIncludePad(false)
                .setMaxLines(3)
                .setEllipsize(TextUtils.TruncateAt.END)
                .build()
            val textTop = height - inset - layout.height
            if (textTop < inset) return
            val shadeTop = (textTop - dp(12)).coerceAtLeast(0)
            shadePaint.shader = LinearGradient(0f, shadeTop.toFloat(), 0f, height.toFloat(),
                Color.TRANSPARENT, 0xCC000000.toInt(), Shader.TileMode.CLAMP)
            canvas.drawRect(0f, shadeTop.toFloat(), width.toFloat(), height.toFloat(), shadePaint)
            canvas.save()
            canvas.translate(inset.toFloat(), textTop.toFloat())
            layout.draw(canvas)
            canvas.restore()
        }

        fun bind(next: Book?) {
            if (book?.id == next?.id) {
                book = next
                invalidate()
                return
            }
            loading?.cancel(false)
            loading = null
            book = next
            showingOriginal = false
            scaleType = ScaleType.CENTER_CROP
            val index = next?.id?.take(2)?.toIntOrNull(16) ?: 0
            setImageBitmap(if (next == null || covers.isEmpty()) null else covers[index % covers.size])
            loadOriginal()
        }

        override fun onAttachedToWindow() {
            super.onAttachedToWindow()
            loadOriginal()
        }

        override fun onDetachedFromWindow() {
            loading?.cancel(false)
            loading = null
            super.onDetachedFromWindow()
        }

        private fun loadOriginal() {
            val requested = book ?: return
            val cached = originalCovers.get(requested.id)
            if (cached != null) {
                showOriginal(cached)
                return
            }
            if (!isAttachedToWindow || loading != null || coverWorker.isShutdown ||
                !library.canShowOriginalCover(requested)) return
            loading = coverWorker.submit {
                val thumbnail = originalCovers.get(requested.id) ?: library.coverFile(requested)?.let {
                    BitmapFactory.decodeFile(it.path)?.also { bitmap -> originalCovers.put(requested.id, bitmap) }
                }
                if (thumbnail != null) runOnUiThread {
                    if (isAttachedToWindow && !isDestroyed && book?.id == requested.id) showOriginal(thumbnail)
                }
            }
        }

        private fun showOriginal(bitmap: Bitmap) {
            showingOriginal = true
            scaleType = ScaleType.FIT_CENTER
            setImageBitmap(bitmap)
        }
    }

    private fun showSeriesOverview() {
        shelfSelection = null
        selectedSeriesKey = null
        query = seriesOverviewQuery
        seriesOverviewQuery = ""
        showShelf()
    }

    private fun indexSeries() {
        if (seriesLoading) return
        val pending = books.filter { it.format == "EPUB" && it.id !in seriesMetadata }
            .map { it.id to library.file(it) }
        if (pending.isEmpty()) return
        seriesLoading = true
        worker.execute {
            val indexed = pending.associate { (id, file) ->
                id to runCatching { java.util.zip.ZipFile(file).use(Epub::seriesMetadata) }.getOrDefault(emptyList())
            }
            runOnUiThread {
                if (isDestroyed || isFinishing) return@runOnUiThread
                seriesMetadata.putAll(indexed)
                seriesLoading = false
                updateDetailsSeries?.invoke()
                if (tab == 1 && seriesMode && document == null) showShelf(pendingVolumeViewport)
            }
        }
    }

    private fun chooseCollection() {
        val shelves = library.collections()
        AlertDialog.Builder(this).setTitle(getString(R.string.bookshelves))
            .setSingleChoiceItems(shelfChoices(shelves).toTypedArray(), selectedShelfIndex(shelves)) { dialog, index ->
                dialog.dismiss()
                selectShelf(index, shelves)
            }
            .setNeutralButton(R.string.shelf_manage) { _, _ -> manageCollections() }
            .setNegativeButton(getString(R.string.cancel), null).show()
    }

    private fun shelfChoices(shelves: List<CollectionShelf>): List<String> =
        listOf(getString(R.string.shelf_all), getString(R.string.shelf_series)) +
            ReadingFilter.entries.map { getString(it.titleResource) } + shelves.map { it.name }

    private fun selectedShelfIndex(shelves: List<CollectionShelf>): Int {
        val filters = ReadingFilter.entries
        val offset = filters.size + 2
        val collectionIndex = shelves.indexOfFirst { it.id == selectedCollectionID }
        return when {
            favorites -> -1
            collectionIndex >= 0 -> collectionIndex + offset
            seriesMode -> 1
            readingFilter != null -> filters.indexOf(readingFilter) + 2
            else -> 0
        }
    }

    private fun selectShelf(index: Int, shelves: List<CollectionShelf>) {
        shelfSelection = null
        val filters = ReadingFilter.entries
        seriesMode = index == 1
        selectedSeriesKey = null
        seriesOverviewQuery = ""
        seriesOverviewViewport = null
        readingFilter = filters.getOrNull(index - 2)
        selectedCollectionID = shelves.getOrNull(index - filters.size - 2)?.id
        favorites = false
        showShelf()
    }

    private fun selectFavorites(enabled: Boolean) {
        shelfSelection = null
        favorites = enabled
        seriesMode = false
        selectedSeriesKey = null
        seriesOverviewQuery = ""
        seriesOverviewViewport = null
        selectedCollectionID = null
        readingFilter = null
        showShelf()
    }

    private fun manageCollections() {
        val shelves = library.collections()
        val entries = shelves.map {
            val count = it.bookIDs.size
            resources.getQuantityString(R.plurals.shelf_book_count, count, it.name, count)
        }
        AlertDialog.Builder(this).setTitle(R.string.shelf_manage)
            .setItems(entries.toTypedArray()) { _, index ->
                val shelf = shelves[index]
                val actions = arrayOf(R.string.shelf_edit_members, R.string.shelf_rename, R.string.shelf_delete)
                AlertDialog.Builder(this).setTitle(shelf.name).setItems(actions.map(::getString).toTypedArray()) { _, where ->
                    when (actions[where]) {
                        R.string.shelf_edit_members -> editCollectionMembers(shelf)
                        R.string.shelf_rename -> editCollection(shelf)
                        R.string.shelf_delete -> confirmCollectionRemoval(shelf)
                    }
                }.setNegativeButton(getString(R.string.cancel), null).show()
            }
            .setPositiveButton(R.string.shelf_create) { _, _ -> editCollection(null) }
            .setNegativeButton(getString(R.string.done), null).show()
    }

    private fun editCollectionMembers(shelf: CollectionShelf) {
        val collator = java.text.Collator.getInstance(resources.configuration.locales[0])
        val candidates = library.books().sortedWith(compareBy(collator) { it.title })
        val builder = AlertDialog.Builder(this).setTitle(shelf.name)
            .setNegativeButton(R.string.cancel, null)
        if (candidates.isEmpty()) {
            builder.setMessage(R.string.library_empty).show()
            return
        }
        val selected = shelf.bookIDs.toMutableSet()
        val search = EditText(this).apply {
            hint = getString(R.string.library_search_hint)
            isSingleLine = true
        }
        val empty = label(getString(R.string.library_no_matches), 16)
        val rows = object : ArrayAdapter<Book>(this, android.R.layout.simple_list_item_multiple_choice) {
            override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
                val row = super.getView(position, convertView, parent) as CheckedTextView
                val book = requireNotNull(getItem(position))
                row.text = if (book.author.isBlank()) book.title else "${book.title} · ${book.author}"
                row.isChecked = book.id in selected
                return row
            }
        }
        val list = ListView(this).apply { adapter = rows }
        val dialog = builder.setView(column().apply {
            setPadding(dp(14), dp(4), dp(14), 0)
            addView(search)
            addView(FrameLayout(this@MainActivity).apply {
                addView(list, FrameLayout.LayoutParams(-1, -1))
                addView(empty, FrameLayout.LayoutParams(-1, -2, Gravity.TOP).apply { topMargin = dp(12) })
            }, LinearLayout.LayoutParams(-1, (resources.displayMetrics.heightPixels * 0.43f).roundToInt()))
        }).setPositiveButton(R.string.save, null).create()
        list.emptyView = empty
        list.setOnItemClickListener { _, view, index, _ ->
            val book = requireNotNull(rows.getItem(index))
            if (!selected.add(book.id)) selected.remove(book.id)
            (view as CheckedTextView).isChecked = book.id in selected
            dialog.getButton(AlertDialog.BUTTON_POSITIVE).isEnabled = selected != shelf.bookIDs
        }
        fun refresh(term: String) {
            rows.setNotifyOnChange(false)
            rows.clear()
            rows.addAll(candidates.filter {
                it.matchesShelfSearch(term)
            })
            rows.notifyDataSetChanged()
        }
        search.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(value: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(value: CharSequence?, start: Int, before: Int, count: Int) = refresh(value.toString().trim())
            override fun afterTextChanged(value: Editable?) {}
        })
        refresh("")
        dialog.window?.setSoftInputMode(android.view.WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN)
        dialog.setOnShowListener {
            dialog.getButton(AlertDialog.BUTTON_POSITIVE).apply {
                isEnabled = false
                setOnClickListener {
                    val viewport = captureShelf()
                    runCatching {
                        val additions = CollectionOrder.selected(candidates, selected - shelf.bookIDs)
                        library.updateCollectionMembers(shelf.id, additions, shelf.bookIDs - selected)
                    }.onSuccess {
                        dialog.dismiss()
                        showShelf(viewport)
                        manageCollections()
                    }.onFailure {
                        AlertDialog.Builder(this@MainActivity).setMessage(R.string.shelf_save_failed)
                            .setPositiveButton(R.string.close, null).show()
                    }
                }
            }
        }
        dialog.show()
    }

    private fun editCollection(shelf: CollectionShelf?, adding: Set<String> = emptySet()) {
        val input = EditText(this).apply {
            hint = getString(R.string.shelf_name)
            isSingleLine = true
            setText(shelf?.name.orEmpty())
            selectAll()
        }
        val validation = label("", 14).apply {
            visibility = View.GONE
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        }
        input.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(value: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(value: CharSequence?, start: Int, before: Int, count: Int) {
                validation.visibility = View.GONE
            }
            override fun afterTextChanged(value: Editable?) {}
        })
        val dialog = AlertDialog.Builder(this).setTitle(if (shelf == null) R.string.shelf_create else R.string.shelf_rename_title)
            .setView(column().apply {
                setPadding(dp(20), 0, dp(20), 0)
                addView(input)
                addView(validation)
            })
            .setPositiveButton(getString(R.string.save), null).setNegativeButton(getString(R.string.cancel), null).create()
        dialog.setOnShowListener {
            dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
                val viewport = captureShelf()
                runCatching { library.saveCollection(input.text.toString(), shelf?.id, adding) }.onSuccess {
                    dialog.dismiss()
                    showShelf(viewport)
                    if (adding.isEmpty()) manageCollections()
                }.onFailure { error ->
                    validation.setText((error as? CollectionNameFailure)?.messageResource ?: R.string.shelf_save_failed)
                    validation.visibility = View.VISIBLE
                }
            }
        }
        dialog.show()
    }

    private fun confirmCollectionRemoval(shelf: CollectionShelf) {
        AlertDialog.Builder(this).setTitle(getString(R.string.shelf_delete_title, shelf.name)).setMessage(R.string.shelf_delete_message)
            .setNegativeButton(getString(R.string.cancel), null).setPositiveButton(R.string.shelf_delete) { _, _ ->
                removeCollection(shelf)
            }.show()
    }

    private fun removeCollection(shelf: CollectionShelf) {
        val active = selectedCollectionID == shelf.id
        val viewport = if (active) null else captureShelf()
        try {
            library.removeCollection(shelf.id)
        } catch (_: android.database.sqlite.SQLiteException) {
            AlertDialog.Builder(this).setMessage(getString(R.string.shelf_delete_failed, shelf.name))
                .setNegativeButton(R.string.cancel, null)
                .setPositiveButton(R.string.retry) { _, _ -> removeCollection(shelf) }
                .show()
            return
        }
        if (active) selectedCollectionID = null
        showShelf(viewport)
        manageCollections()
    }

    private fun chooseBookCollection(book: Book) {
        val shelves = library.collections()
        val titles = shelves.map {
            getString(if (book.id in it.bookIDs) R.string.shelf_remove_book else R.string.shelf_add_book, it.name)
        }
        AlertDialog.Builder(this).setTitle(R.string.shelf_assign).setItems(titles.toTypedArray()) { _, index ->
            library.toggleCollection(shelves[index].id, book.id)
            refreshBookOnShelf(book.id)
        }.setNegativeButton(getString(R.string.cancel), null).show()
    }

    private fun editBookDetails(book: Book) {
        val fields = column().apply { setPadding(dp(24), 0, dp(24), 0) }
        val title = EditText(this).apply {
            setSingleLine()
            setHint(R.string.book_title)
            setText(book.title)
        }
        val author = EditText(this).apply {
            setSingleLine()
            setHint(R.string.book_author)
            setText(book.author)
        }
        fields.addView(title)
        fields.addView(author)
        val dialog = AlertDialog.Builder(this).setTitle(R.string.edit_book_details).setView(fields)
            .setNegativeButton(R.string.cancel, null).setPositiveButton(R.string.save, null).show()
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
            runCatching { library.editBookDetails(book.id, title.text.toString(), author.text.toString()) }
                .onSuccess { saved ->
                    if (saved) {
                        dialog.dismiss()
                        reload()
                        refreshBookOnShelf(book.id)
                    } else {
                        title.error = getString(R.string.invalid_book_details)
                    }
                }.onFailure { title.error = getString(R.string.book_details_save_failed) }
        }
    }

    private fun refreshBookOnShelf(bookId: String) {
        showShelf(captureShelf()?.copy(focusBookId = bookId))
    }

    private data class VolumeRow(val caption: String, val target: Book? = null, val heading: Boolean = false)

    private fun showBookDetails(book: Book) {
        val details = column().apply { setPadding(dp(20), dp(12), dp(20), dp(12)) }
        val metadata = column().apply {
            addView(label(book.title, 20, bold = true))
            if (book.author.isNotBlank()) addView(label(book.author, 16))
            addView(label(book.format, 14))
        }
        val stacked = resources.configuration.fontScale >= 1.3f
        details.addView((if (stacked) column() else row()).apply {
            setPadding(0, 0, 0, dp(12))
            addView(cover(book), LinearLayout.LayoutParams(dp(68), dp(102)))
            if (stacked) addView(metadata, LinearLayout.LayoutParams(-1, -2))
            else addView(metadata, LinearLayout.LayoutParams(0, -2, 1f).apply { marginStart = dp(16) })
        }, LinearLayout.LayoutParams(-1, -2))
        fun fact(text: String) = details.addView(label(text, 15).apply { setPadding(0, dp(4), 0, dp(4)) })
        book.originalTitle?.takeIf { it.isNotBlank() && it != book.title }?.let {
            fact(getString(R.string.book_original_title, it))
        }
        val dates = android.text.format.DateFormat.getMediumDateFormat(this)
        fact(getString(R.string.book_imported_on, dates.format(java.util.Date(book.imported))))
        book.finished?.takeUnless { book.isRereading }?.let {
            fact(getString(R.string.book_finished_on, dates.format(java.util.Date(it))))
        }
        rereadStatus(book)?.let(::fact)
        val (position, total, progress) = shelfProgress(book)
        progress?.let(::fact)
        if (position != null && total != null) {
            details.addView(goalProgressBar(position, total), LinearLayout.LayoutParams(-1, dp(12)))
        }

        val volumes = mutableListOf<VolumeRow>()
        val rows = object : android.widget.BaseAdapter() {
            override fun getCount() = volumes.size
            override fun getItem(position: Int) = volumes[position]
            override fun getItemId(position: Int) = position.toLong()
            override fun areAllItemsEnabled() = false
            override fun isEnabled(position: Int) = getItem(position).target != null
            override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
                val item = getItem(position)
                return label(item.caption, if (item.heading) 18 else 16, item.target == null).apply {
                    minimumHeight = dp(48)
                    setPadding(dp(20), dp(10), dp(20), dp(10))
                    if (item.target != null) setTextColor(palette.accent)
                    if (Build.VERSION.SDK_INT >= 28) isAccessibilityHeading = item.heading
                }
            }
        }
        val list = ListView(this).apply {
            setBackgroundColor(palette.paper)
            addHeaderView(details, null, false)
            adapter = rows
        }
        val read = when {
            book.isRereading -> R.string.continue_reread
            book.finished != null -> R.string.open_downloaded_book
            book.opened > 0 -> R.string.continue_reading
            else -> R.string.start_reading
        }
        val dialog = AlertDialog.Builder(this).setTitle(R.string.book_details).setView(list)
            .setNegativeButton(R.string.close, null).setPositiveButton(read) { _, _ -> open(book) }.create()
        val cloud = cloudAccountPanel.value.integratedShelf
        val remote = cloud?.books?.firstOrNull { it.book.id == book.cloudId }
        if (cloud != null && remote != null && remote.book.id in cloud.originals.available) {
            fact(getString(R.string.cloud_local_available))
            details.addView(button(getString(R.string.cloud_history)) {
                dialog.dismiss()
                showCloudHistory(remote.book)
            })
            details.addView(button(getString(if (remote.book.original) R.string.cloud_evict_local else R.string.cloud_upload_original)) {
                dialog.dismiss()
                cloudAccountPanel.value.transferIntegratedOriginal(remote, evict = remote.book.original)
            })
        }
        list.setOnItemClickListener { _, _, index, _ ->
            val volume = (list.getItemAtPosition(index) as? VolumeRow)?.target ?: return@setOnItemClickListener
            dialog.dismiss()
            open(volume)
        }
        if (book.format == "EPUB") {
            indexSeries()
            val refresh: () -> Unit = {
                volumes.clear()
                val keys = seriesMetadata[book.id].orEmpty().map { it.key }.toSet()
                val groups = if (keys.isEmpty()) emptyList() else SeriesShelf.group(books, seriesMetadata)
                for (group in groups.filter { it.key in keys }) {
                    volumes.add(VolumeRow(group.name, heading = true))
                    group.nextVolume(book.id)?.let { next ->
                        volumes.add(VolumeRow(getString(R.string.series_next, next.title), next))
                    }
                    for (member in group.books) {
                        val current = member.id == book.id
                        val caption = listOfNotNull(
                            group.positions[member.id]?.let { getString(R.string.series_volume, it.label) },
                            member.title, getString(R.string.series_current).takeIf { current }
                        ).joinToString(" · ")
                        volumes.add(VolumeRow(caption, member.takeUnless { current }))
                    }
                }
                rows.notifyDataSetChanged()
            }
            if (seriesLoading) {
                volumes.add(VolumeRow(getString(R.string.series_loading)))
                updateDetailsSeries = refresh
                dialog.setOnDismissListener { if (updateDetailsSeries === refresh) updateDetailsSeries = null }
            } else refresh()
        }
        dialog.show()
    }

    private fun showBookActions(book: Book) {
        val actions = mutableListOf<Pair<String, () -> Unit>>()
        val details = getString(R.string.book_details) to { showBookDetails(book) }
        actions += details
        val cloud = cloudAccountPanel.value.integratedShelf
        val remote = cloud?.books?.firstOrNull { it.book.id == book.cloudId }
        if (cloud != null && remote != null && remote.book.id in cloud.originals.available) {
            if (remote.book.original) {
                actions += getString(R.string.cloud_evict_local) to {
                    cloudAccountPanel.value.transferIntegratedOriginal(remote, evict = true)
                }
            } else {
                actions += getString(R.string.cloud_upload_original) to { cloudAccountPanel.value.transferIntegratedOriginal(remote) }
            }
        }
        actions += getString(R.string.edit_book_details) to { editBookDetails(book) }
        actions += getString(if (book.favorite) R.string.favorite_remove else R.string.favorite_add) to {
            library.setFavorite(book.id, !book.favorite)
        }
        if (book.eligibleForResume) {
            actions += getString(if (book.hiddenFromContinue) R.string.show_in_continue else R.string.hide_from_continue) to {
                library.setContinueHidden(book.id, !book.hiddenFromContinue)
            }
        }
        if (library.collections().isNotEmpty()) actions += getString(R.string.shelf_assign) to { chooseBookCollection(book) }
        if (book.isRereading) {
            actions += getString(R.string.continue_reread) to { open(book) }
            actions += getString(R.string.restart_reread_round) to {
                if (library.restartReread(book.id)) {
                    library.books().firstOrNull { it.id == book.id }?.let(::open)
                }
            }
            actions += getString(R.string.finish_reread_round) to { library.markFinished(book.id); Unit }
            actions += getString(R.string.cancel_reread_round) to { library.cancelReread(book.id); Unit }
        } else if (book.finished != null) {
            actions += getString(R.string.restart_reread) to {
                if (library.startReread(book.id)) {
                    library.books().firstOrNull { it.id == book.id }?.let(::open)
                }
            }
            actions += getString(R.string.edit_finished_date) to { chooseFinishedDate(book) }
            actions += getString(R.string.clear_finished) to { library.setFinished(book.id, null) }
        } else {
            actions += getString(if (book.isWantToRead) R.string.remove_want_to_read else R.string.add_want_to_read) to {
                library.setWantToRead(book.id, !book.isWantToRead)
            }
            actions += getString(R.string.mark_book_finished) to { library.markFinished(book.id); Unit }
        }
        AlertDialog.Builder(this).setTitle(book.title)
            .setItems(actions.map { it.first }.toTypedArray()) { _, index ->
                try {
                    actions[index].second()
                    if (actions[index] === details) return@setItems
                    reload()
                    if (document == null) refreshBookOnShelf(book.id)
                } catch (error: Exception) {
                    alert(getString(R.string.reader_book_update_failed), documentError(error))
                }
            }.show()
    }

    private fun showReaderBookActions(onChanged: () -> Unit) {
        val book = current?.let { opened -> books.firstOrNull { it.id == opened.id } } ?: return
        var restart = false
        var restore = false
        val actions = mutableListOf<Pair<Int, () -> Unit>>()
        readerBookmarkLocation()?.let { location ->
            val marked = library.bookmarkAt(book.id, location.page, location.offset, location.pageStart)
            actions += (if (marked) R.string.annotation_remove_bookmark else R.string.annotation_add_bookmark) to {
                toggleReaderBookmark()
            }
        }
        actions += (if (book.favorite) R.string.favorite_remove else R.string.favorite_add) to {
            library.setFavorite(book.id, !book.favorite)
        }
        when {
            book.isRereading -> {
                actions += R.string.restart_reread_round to { restart = library.restartReread(book.id) }
                actions += R.string.finish_reread_round to { library.markFinished(book.id) }
                actions += R.string.cancel_reread_round to { restore = library.cancelReread(book.id) }
            }
            book.finished != null -> actions += R.string.restart_reread to {
                saveLibraryReaderViewport()
                restart = library.startReread(book.id)
            }
            else -> {
                actions += (if (book.isWantToRead) R.string.remove_want_to_read else R.string.add_want_to_read) to {
                    library.setWantToRead(book.id, !book.isWantToRead)
                }
                actions += R.string.mark_book_finished to { library.markFinished(book.id) }
            }
        }
        AlertDialog.Builder(this).setTitle(book.title)
            .setItems(actions.map { getString(it.first) }.toTypedArray()) { _, index ->
                if (current?.id != book.id || document == null) return@setItems
                runCatching { actions[index].second() }.onSuccess {
                    reload()
                    if (restart) {
                        current = books.firstOrNull { it.id == book.id } ?: return@onSuccess
                        jumpHistory = ReaderJumpHistory()
                        pendingFixedSearchFocus = null
                        pendingFixedFragmentFocus = null
                        textSearchMatch = emptyList()
                        pdfSearchHit = null
                        fixedZoom = 1f
                        recordPage(0)
                        showReader()
                    } else if (restore) {
                        val opened = document ?: return@onSuccess
                        val restored = books.firstOrNull { it.id == book.id } ?: return@onSuccess
                        current = restored
                        jumpHistory = ReaderJumpHistory()
                        pdfSearchHit = null
                        page = (restored.sourceOffset?.let(opened::pageAtOffset) ?: restored.page)
                            .coerceIn(0, opened.pageCount - 1)
                        readerSourceOffset = restored.sourceOffset ?: opened.sourceOffset(page)
                        val saved = library.readerViewport(restored.id, page, readerSourceOffset)
                        fixedZoom = saved?.fixedViewport?.zoom ?: 1f
                        showReader(
                            continuousOffset = saved?.offsetForLayout(
                                readerBodyWidth(dockedContentsWidth), readerTextLayoutKey()
                            )?.let { -it },
                            fixedViewport = saved?.fixedViewport,
                            continuousFraction = saved?.continuousFraction,
                            continuousTextOffset = saved?.continuousTextOffset,
                            pagedViewport = saved
                        )
                    } else {
                        onChanged()
                    }
                }.onFailure {
                    alert(getString(R.string.reader_book_update_failed), it.localizedMessage.orEmpty())
                }
            }.setNegativeButton(R.string.cancel, null).show()
    }

    private fun chooseFinishedDate(book: Book, onChanged: () -> Unit = { refreshBookOnShelf(book.id) }) {
        val zone = java.time.ZoneId.systemDefault()
        val date = java.time.Instant.ofEpochMilli(book.finished ?: return).atZone(zone).toLocalDate()
        val picker = DatePickerDialog(this, { _, year, month, day ->
            val value = java.time.LocalDate.of(year, month + 1, day).atStartOfDay(zone).toInstant().toEpochMilli()
            library.editFinishedDate(book.id, value)
            reload()
            onChanged()
        }, date.year, date.monthValue - 1, date.dayOfMonth)
        picker.datePicker.maxDate = System.currentTimeMillis()
        picker.show()
    }

    private fun pickFiles() {
        @Suppress("DEPRECATION")
        startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            type = "*/*"
            addCategory(Intent.CATEGORY_OPENABLE)
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
        }, PICK_FILES)
    }

    @Deprecated("Using the framework activity result without an additional library")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == SAVE_ANNOTATIONS) {
            val bookId = annotationExportBookId
            annotationExportBookId = null
            val destination = data?.data
            if (resultCode == RESULT_OK && bookId != null && destination != null) exportAnnotations(bookId, destination)
            return
        }
        if (resultCode != RESULT_OK || data == null) return
        if (requestCode == PICK_OCR_IMAGE) {
            data.data?.let(::recognizeSelectedImage)
            return
        }
        if (requestCode == PICK_READING_DATA) {
            data.data?.let(::prepareExchange)
            return
        }
        if (requestCode == SAVE_READING_DATA) {
            data.data?.let(::exportExchange)
            return
        }
        if (requestCode != PICK_FILES) return
        val clip = data.clipData
        val urls = if (clip != null) (0 until clip.itemCount).mapNotNull { clip.getItemAt(it).uri } else listOfNotNull(data.data)
        importUris(urls, openAfterImport = urls.size == 1 && preferences.getBoolean(ShelfDisplaySettings.OPEN_IMPORT_KEY, false))
    }

    private fun receive(intent: Intent) {
        @Suppress("DEPRECATION")
        val urls = when (intent.action) {
            Intent.ACTION_VIEW -> listOfNotNull(intent.data)
            Intent.ACTION_SEND, Intent.ACTION_SEND_MULTIPLE -> when (val stream = intent.extras?.get(Intent.EXTRA_STREAM)) {
                is Uri -> listOf(stream)
                is ArrayList<*> -> stream.filterIsInstance<Uri>()
                else -> emptyList()
            }
            else -> return
        }
        val clip = intent.clipData
        val shared = if (intent.action != Intent.ACTION_VIEW && clip != null) {
            (0 until clip.itemCount).mapNotNull { clip.getItemAt(it).uri }
        } else emptyList()
        // A text/plain share may contain only a caption or a link. Never resolve it as a file.
        val (files, unsupported) = (urls + shared).distinct().partition { it.scheme == "content" }
        if (files.isEmpty()) {
            AlertDialog.Builder(this)
                .setTitle(R.string.no_file_received)
                .setMessage(R.string.share_book_file_hint)
                .setNegativeButton(R.string.cancel, null)
                .setPositiveButton(R.string.import_files) { _, _ -> pickFiles() }
                .show()
            return
        }
        importUris(files, openAfterImport = intent.action == Intent.ACTION_VIEW,
                   skippedAttachments = unsupported.isNotEmpty())
    }

    private fun importUris(urls: List<Uri>, openAfterImport: Boolean = false,
                           dropPermissions: DragAndDropPermissions? = null, skippedAttachments: Boolean = false) {
        if (urls.isEmpty() || isDestroyed || isFinishing) {
            dropPermissions?.release()
            return
        }
        val origin = tab
        worker.execute {
            val errors = mutableListOf<String>()
            if (skippedAttachments) errors.add(getString(R.string.unsupported_shared_files))
            val importedIds = mutableSetOf<String>()
            var imported: Book? = null
            try {
                for (uri in urls) {
                    val (name, size) = importMetadata(uri)
                    try {
                        if (size != null && size > MAX_IMPORT_BYTES) throw DocumentReadFailure(R.string.document_import_limit)
                        // Provider exceptions can include the complete URI and grant details.
                        // Keep parsing outside this catch so format errors retain their own guidance.
                        val input = try {
                            contentResolver.openInputStream(uri)
                        } catch (_: Exception) {
                            null
                        } ?: throw DocumentReadFailure(R.string.import_file_unavailable)
                        val book = input.use { library.importBook(name, it) }
                        importedIds.add(book.id)
                        imported = book
                    } catch (error: Exception) {
                        errors.add("$name: ${documentError(error, getString(R.string.import_failed))}")
                    }
                }
            } finally {
                dropPermissions?.release()
            }
            runOnUiThread {
                if (isDestroyed || isFinishing) return@runOnUiThread
                val completed = imported
                if (completed == null) {
                    alert(getString(R.string.import_incomplete), errors.joinToString("\n"))
                    return@runOnUiThread
                }
                if (tab == origin && document == null && !opening) {
                    reload()
                    browseAllBooks(imported = importedIds)
                    if (openAfterImport) open(completed)
                } else if (openAfterImport) {
                    reload()
                    incomingBook = completed
                    openIncomingBook()
                } else {
                    refreshTransferredBooks()
                }
                val summary = if (urls.size == 1) getString(R.string.import_book_ready, completed.title)
                    else resources.getQuantityString(R.plurals.import_books_ready, importedIds.size, importedIds.size)
                if (errors.isNotEmpty()) {
                    alert(getString(R.string.import_incomplete), summary + "\n\n" + errors.joinToString("\n"))
                } else if (!openAfterImport) {
                    android.widget.Toast.makeText(this, summary, android.widget.Toast.LENGTH_SHORT).show()
                }
            }
        }
    }

    private fun importMetadata(uri: Uri): Pair<String, Long?> {
        fun read(projection: Array<String>): Pair<String?, Long?>? = try {
            contentResolver.query(uri, projection, null, null, null)?.use { row ->
                if (!row.moveToFirst()) return@use null
                val nameColumn = row.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                val sizeColumn = row.getColumnIndex(OpenableColumns.SIZE)
                val name = if (nameColumn >= 0) row.getString(nameColumn)?.takeIf(String::isNotBlank) else null
                val size = if (sizeColumn >= 0 && row.getType(sizeColumn) == android.database.Cursor.FIELD_TYPE_INTEGER) {
                    row.getLong(sizeColumn).takeIf { it >= 0 }
                } else null
                name to size
            }
        } catch (_: Exception) {
            // A provider can grant access to the file stream without exposing its metadata.
            null
        }
        val metadata = read(arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE))
            ?: read(arrayOf(OpenableColumns.DISPLAY_NAME))
        val name = metadata?.first ?: uri.lastPathSegment?.substringAfterLast('/')?.takeIf {
            it.contains('.') && it.none(Char::isISOControl)
        } ?: getString(R.string.untitled_book)
        return name to metadata?.second
    }

    private fun openIncomingBook() {
        val book = incomingBook ?: return
        if (opening) return
        incomingBook = null
        if (current?.id == book.id) return
        finishCloudReading(resumeShelf = false)
        if (document != null) leaveReader()
        tab = 1
        showShelf()
        open(book)
    }

    // Live dialogs stay in their Activity. Only the shelf snapshot survives recreation.
    private var cloudReadingReturn: ((Boolean) -> Unit)? = null
    private var cloudShelfReturn: CloudShelfReturn? = null

    internal fun openFromCloud(book: Book, shelf: CloudShelfReturn, onReturn: (Boolean) -> Unit): Boolean {
        if (opening || document != null || isFinishing || isDestroyed) return false
        cloudShelfReturn = shelf
        cloudReadingReturn = onReturn
        open(book)
        return true
    }

    private fun finishCloudReading(resumeShelf: Boolean = true) {
        val action = cloudReadingReturn
        val snapshot = cloudShelfReturn
        cloudReadingReturn = null
        cloudShelfReturn = null
        if (action != null) action(resumeShelf)
        else if (resumeShelf && snapshot != null) cloudAccountPanel.value.show(snapshot)
    }

    private fun open(book: Book, restoreResumeFocus: ResumeFocus? = null) {
        openReader(book.title, book, migrateVerticalPagination = true, restoreResumeFocus = restoreResumeFocus) {
            library.file(book)
        }
    }

    private fun previewDownload(job: SourceDownloads.Download, viewport: DownloadViewport) {
        if (opening || document != null) return
        downloadReturn = viewport
        val preview = PreviewResume(job.id, 0, null, viewport.scrollY, keepVerticalRunsTogether = true)
        openReader(job.name, null, preview = preview) { downloads.copyPreview(job.id, cacheDir) }
    }

    private fun cancelReaderOpen() {
        val request = readerOpenRequest ?: return
        request.cancelled = true
        readerOpenRequest = null
        incomingBook = null
        resetUnopenedReader()
        updateSystemBack()
        finishCloudReading()
    }

    private fun resetUnopenedReader() {
        if (previewResume != null || downloadReturn != null) clearDownloadReaderCheckpoint()
        previewResume = null
        downloadReturn = null
        fixedZoom = 1f
        dockedContents = false
        directoryViewport = null
        jumpHistory = ReaderJumpHistory()
    }

    private fun openReader(title: String, book: Book?, restoredViewport: ShelfViewport? = null,
                           restoreTools: Boolean = false, preview: PreviewResume? = null,
                           restoredFixedViewport: FixedReaderViewport? = null,
                           restoredPdfMatch: AndroidPdfSearch.Hit? = null,
                           restoredTextMatch: List<TextHighlight> = emptyList(),
                           restoredContinuousFraction: Float? = null,
                           restoredContinuousViewport: ReaderOrigin? = null, migrateVerticalPagination: Boolean = false,
                           restoreResumeFocus: ResumeFocus? = null,
                           restoredFind: RetainedReaderFind? = null,
                           restoredNote: ReaderNoteDraft? = null,
                           source: () -> File) {
        if (opening || document != null) return
        val request = ReaderOpenRequest(book?.id, restoredNote, restoredFind)
        tools = restoreTools
        readerOpenRequest = request
        previewResume = preview
        updateSystemBack()
        val encodingSwitch = book?.id?.let(encodingSwitches::get)
        worker.execute {
            if (request.cancelled) return@execute
            var temporary: File? = null
            var readerBook = book
            val result = runCatching {
                if (book != null && encodingSwitch != null) {
                    encodingSwitch.finished.await()
                    if (request.cancelled) return@execute
                    readerBook = library.books().first { it.id == book.id }
                }
                val file = source()
                if (readerBook == null) temporary = file
                val openingOffset = readerBook?.sourceOffset ?: preview?.offset ?: 0
                val openingPage = readerBook?.page ?: preview?.page ?: 0
                // At the opening, a retained result may still refer to the last
                // block of a long TXT. Rebuild its source index before binding rows.
                val initialPages = if (openingOffset == 0 && openingPage == 0) {
                    restoredFind?.query?.pages ?: 6
                } else Int.MAX_VALUE
                var opened = readerBook?.let {
                    NativeDocument.open(file, it, initialTextPages = initialPages, outlineCache = cacheDir)
                } ?: NativeDocument.open(file, initialTextPages = initialPages,
                    encodingOverride = preview?.encoding ?: TextEncoding.AUTOMATIC, outlineCache = cacheDir,
                    keepVerticalRunsTogether = preview?.keepVerticalRunsTogether == true)
                val prior = opened as? Epub
                val savedBook = readerBook
                if (!request.cancelled && savedBook != null && opened.format == "ODT") {
                    runCatching { library.repairOpenDocumentHighlights(savedBook.id, opened) }
                        .onFailure { android.util.Log.w("SeaReader", "Could not restore ODT highlight positions", it) }
                }
                if (!request.cancelled && migrateVerticalPagination && savedBook != null && prior != null && prior.hasSplitVerticalRuns &&
                    !savedBook.keepVerticalRunsTogether) {
                    runCatching {
                        val replacement = NativeDocument.open(file, savedBook.copy(keepVerticalRunsTogether = true)) as Epub
                        try {
                            check(!replacement.hasSplitVerticalRuns)
                            readerBook = library.upgradeVerticalPagination(savedBook.id, prior, replacement)
                            opened = replacement
                            prior.close()
                        } catch (error: Exception) {
                            replacement.close()
                            throw error
                        }
                    }.onFailure { android.util.Log.w("SeaReader", "Could not migrate EPUB pagination; keeping the original layout", it) }
                }
                if (opened.pageCount == 0) {
                    opened.close()
                    error(getString(R.string.document_no_pages))
                }
                opened
            }
            runOnUiThread {
                if (readerOpenRequest !== request || isDestroyed || isFinishing) {
                    result.getOrNull()?.close()
                    temporary?.delete()
                    return@runOnUiThread
                }
                readerOpenRequest = null
                if (book == null && tab != 2) {
                    result.getOrNull()?.close()
                    temporary?.delete()
                    resetUnopenedReader()
                    updateSystemBack()
                    return@runOnUiThread
                }
                result.onSuccess { opened ->
                    readerReturn = restoredViewport ?: captureShelf(openingBookId = book?.id)
                    resumeFocusOnReturn = if (book != null && restoreResumeFocus != null) {
                        ResumeFocusTarget(book.id, restoreResumeFocus)
                    } else null
                    readerBook?.let(::saveLibraryReaderShelf)
                    shelfScroll = null
                    sourceScroll = null
                    catalogDownloadRows.clear()
                    shelfItems = emptyList()
                    shelfEntryIDs = emptyList()
                    current = readerBook
                    cloudAccountPanel.value.protectReadingBook(readerBook?.cloudId)
                    if (book != null && encodingSwitch != null && encodingSwitches.remove(book.id, encodingSwitch)) {
                        encodingSwitch.mappedOrigins?.let { jumpHistory = it }
                    }
                    previewTitle = if (book == null) title else null
                    previewFile = temporary
                    document = opened
                    textSearchMatch = restoredTextMatch
                    pendingFixedSearchFocus = null
                    pendingFixedFragmentFocus = null
                    pdfSearchHit = restoredPdfMatch?.takeIf { opened.pdfSource != null && it.page in 0 until opened.pageCount }
                    if (restoredFind != null) restoreReaderFind(opened, restoredFind)
                    val savedOffset = readerBook?.sourceOffset ?: preview?.offset
                    page = (savedOffset?.let(opened::pageAtOffset) ?: readerBook?.page ?: preview?.page ?: 0)
                        .coerceIn(0, opened.pageCount - 1)
                    readerSourceOffset = savedOffset ?: opened.sourceOffset(page)
                    readerBook?.let {
                        library.setPosition(it.id, page, readerSourceOffset, reopened = true,
                            readingPageCount = opened.pageCount.takeUnless { opened.textPaginationPending })
                    }
                    val savedViewport = readerBook?.let { library.readerViewport(it.id, page, readerSourceOffset) }
                    val viewport = restoredFixedViewport ?: savedViewport?.fixedViewport
                    val restoredTextViewport = restoredContinuousViewport?.takeIf {
                        it.page == page && it.sourceOffset == readerSourceOffset
                    }
                    // Older continuous readers could open a remote target at the block start
                    // and save that empty viewport against an exact, nonzero source offset.
                    val candidate = restoredTextViewport ?: savedViewport.takeIf { restoredContinuousFraction == null }
                    val savedTextViewport = candidate?.takeUnless {
                        it.continuousFraction == 0f && (it.continuousOffset ?: 0) == 0 &&
                            (it.continuousTextOffset ?: 0) == 0 && tracksScrollingText(opened, page) &&
                            (localReaderTextAnchor(opened) ?: 0) > 0
                    }
                    val fraction = restoredContinuousFraction ?: savedTextViewport?.continuousFraction
                    val continuousOffset = savedTextViewport?.offsetForLayout(readerBodyWidth(dockedContentsWidth),
                        readerTextLayoutKey())?.let { -it }
                    viewport?.let { fixedZoom = it.zoom }
                    showReader(continuousOffset = continuousOffset, fixedViewport = viewport,
                        continuousFraction = fraction, continuousTextOffset = savedTextViewport?.continuousTextOffset,
                        pagedViewport = savedTextViewport)
                    when (val note = request.note) {
                        is PageNoteDraft -> editPageNote(note)
                        is SelectionNoteDraft -> editSelectionNote(note)
                        null -> Unit
                    }
                    sampleReading()
                    if (opened.textPaginationPending) worker.execute {
                        val publish = opened.finishTextPagination()
                        runOnUiThread {
                            if (publish != null && document === opened && !isDestroyed && !isFinishing) {
                                val scroll = captureContinuousViewport()
                                val pendingFraction = pendingContinuousFraction
                                val pendingTextOffset = pendingContinuousTextOffset
                                val offset = (continuousPages?.getChildAt(0)?.top ?: continuousOffset)
                                    .takeIf { pendingFraction == null && pendingTextOffset == null }
                                val textAnchor = scroll?.continuousTextOffset ?: pendingTextOffset ?: continuousTextAnchor
                                val pagedViewport = capturePagedTextViewport(opened)
                                publish()
                                scroll?.sourceOffset?.let { readerSourceOffset = it }
                                readerSourceOffset?.let { opened.pageAtOffset(it)?.let { canonical -> page = canonical } }
                                current?.let { library.setPosition(it.id, page, readerSourceOffset, readingPageCount = opened.pageCount) }
                                refreshOpenPageDialog?.invoke()
                                showReader(continuousOffset = offset, continuousFraction = pendingFraction,
                                    continuousTextOffset = textAnchor, pagedViewport = pagedViewport)
                            }
                        }
                    }
                }.onFailure {
                    temporary?.delete()
                    resetUnopenedReader()
                    updateSystemBack()
                    if (preview != null) scheduleDownloadCheck()
                    finishCloudReading(resumeShelf = false)
                    alert(getString(R.string.open_failed), documentError(it, title))
                }
                openIncomingBook()
            }
        }
    }

    private fun addPreviewToLibrary() {
        val file = previewFile ?: return
        val title = previewTitle ?: return
        val opened = document ?: return
        if (importingPreview || encodingChanging) return
        val selectedPage = page
        val resume = previewResume ?: return
        val encoding = resume.encoding
        val fixedViewport = captureFixedViewport()
        val continuous = if (fixedViewport == null) captureContinuousViewport() else null
        val offset = continuous?.sourceOffset ?: readerSourceOffset
        val viewport = if (fixedViewport != null) ReaderOrigin(selectedPage, offset, fixedViewport = fixedViewport)
            else continuous
        val input = try {
            file.inputStream()
        } catch (error: java.io.IOException) {
            alert(getString(R.string.import_failed), documentError(error))
            return
        }
        importingPreview = true
        val content = findViewById<FrameLayout>(android.R.id.content)
        val reader = content.getChildAt(0)
        val previousAccessibility = reader.importantForAccessibility
        val previousFocus = currentFocus
        reader.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
        val progress = FrameLayout(this).apply {
            setBackgroundColor(0x44000000)
            isFocusableInTouchMode = true
            val message = label(getString(R.string.add_to_library), 16).apply {
                setPadding(dp(24), dp(16), dp(24), dp(16))
                background = rounded(palette.paper, 14)
                accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
            }
            addView(message, FrameLayout.LayoutParams(-2, -2, Gravity.CENTER))
        }
        content.addView(progress, FrameLayout.LayoutParams(-1, -1))
        progress.requestFocus()
        worker.execute {
            val result = runCatching {
                val book = input.use {
                    val layout = ReaderLayout.entries.find { it.name == resume.readingLayoutOverride }
                    library.importPreview(title, it, opened, selectedPage, offset, encoding, viewport, layout)
                }
                runCatching { downloads.recordImport(resume.id, book.id) }.isSuccess
            }
            runOnUiThread {
                importingPreview = false
                if (isDestroyed || isFinishing) return@runOnUiThread
                content.removeView(progress)
                reader.importantForAccessibility = previousAccessibility
                result.onSuccess { tracked ->
                    tab = 0
                    leaveReader()
                    if (!tracked) alert(getString(R.string.library), getString(R.string.download_change_failed))
                }.onFailure {
                    previousFocus?.requestFocus()
                    alert(getString(R.string.import_failed), documentError(it))
                }
            }
        }
    }

    private fun saveDownloadReaderCheckpoint() {
        val preview = previewResume
        val queue = downloadReturn
        val bookId = (current?.id ?: pendingOpenId).takeIf { queue?.focus == DownloadFocus.OPEN_BOOK }
        val jobId = preview?.id ?: queue?.jobId?.takeIf { bookId != null } ?: return
        val opened = document != null
        val checkpoint = JSONObject()
            .put("id", jobId)
            .put("book", bookId)
            .put("page", if (opened) page else preview?.page ?: 0)
            .put("offset", (if (opened) readerSourceOffset else preview?.offset) ?: -1)
            .put("encoding", preview?.encoding?.name)
            .put("keepVerticalRuns", preview?.keepVerticalRunsTogether == true)
            .put("readingLayoutOverride", preview?.readingLayoutOverride)
            .put("queueY", queue?.scrollY ?: preview?.queueY ?: 0)
            .put("queueTop", queue?.top ?: 0)
            .put("tools", tools)
            .put("contents", dockedContents)
            .put("zoom", fixedZoom.toDouble())
            .put("history", JSONArray(jumpHistory.points.map { it.saveCheckpoint() }))
            .put("jumpCursor", jumpHistory.cursor)
        if (preview != null && queue == null) {
            val path = catalogPath()
            if (path.isNotEmpty()) checkpoint.put("catalog", JSONArray(path.map { it.previewCheckpoint() }))
        }
        val viewport = captureFixedViewport()
        if (viewport != null) checkpoint.put("viewport", viewport.saveCheckpoint())
        else captureTextViewport()?.let { checkpoint.put("continuousViewport", it.saveCheckpoint()) }
        pdfSearchHit?.let { checkpoint.put("match", it.saveCheckpoint()) }
        previewCheckpoint.edit().putString("preview", checkpoint.toString()).apply()
    }

    private fun clearDownloadReaderCheckpoint() {
        previewCheckpoint.edit().remove("preview").apply()
    }

    private fun saveLibraryReaderViewport() {
        if (encodingChanging || (current == null && previewResume == null)) return
        val viewport = captureFixedViewport()?.takeIf { page in it.centers }
        val origin = if (viewport != null) ReaderOrigin(page, readerSourceOffset, fixedViewport = viewport)
            else captureTextViewport()
        if (origin == null) return
        if (origin.sourceOffset != readerSourceOffset) recordPage(page, origin.sourceOffset)
        current?.let { library.saveReaderViewport(it.id, origin) }
    }

    private fun tracksScrollingText(doc: NativeDocument, index: Int): Boolean =
        doc.plainTextSource != null ||
            doc is Epub && doc.isReflowable(index) &&
                (doc.writing(index) == EpubWriting.HORIZONTAL || !hasReaderWebView)

    // TextView offsets are relative to one source block. TXT positions span the entire
    // file, whereas EPUB keeps a block number and a local UTF-16 offset.
    private fun scrollingSourceOffset(doc: NativeDocument, index: Int, local: Int): Int? {
        if (!tracksScrollingText(doc, index)) return null
        if (doc is Epub) return local.takeIf { it in 0..doc.text(index).length }
        val start = doc.sourceOffset(index) ?: return null
        return (start + local).takeIf { doc.pageAtOffset(it) == index }
    }

    private fun captureContinuousViewport(): ReaderOrigin? {
        val doc = document ?: return null
        val list = continuousPages ?: return null
        if (list.firstSourcePage != page) return null
        val leaf = list.getChildAt(0) ?: return null
        val fraction = pendingContinuousFraction ?: captureContinuousFraction() ?: return null
        val offset = (list.paddingTop - leaf.top).coerceAtLeast(0)
        val local = pendingContinuousTextOffset ?: if (pendingContinuousFraction == null) {
            continuousTextAnchor?.takeIf { list.restoredTextTop == leaf.top }
                ?: captureContinuousTextOffset(leaf, offset)
        } else null
        val anchor = local?.takeIf { it != 0 || readerSourceOffset != null }
            ?.let { scrollingSourceOffset(doc, page, it) } ?: readerSourceOffset
        return ReaderOrigin(page, anchor, continuousFraction = fraction,
            continuousOffset = offset.takeIf { pendingContinuousTextOffset == null && pendingContinuousFraction == null },
            // The contents sidebar and preferences can already describe the next layout.
            continuousWidth = list.bodyWidth, continuousTypography = list.typography,
            continuousTextOffset = local)
    }

    private fun captureTextViewport(): ReaderOrigin? = captureContinuousViewport()
        ?: document?.let(::capturePagedTextViewport)

    private fun pageTurnIsRightToLeft(doc: NativeDocument): Boolean =
        (doc as? Epub)?.pageTurnIsRightToLeft(page) ?: doc.rightToLeft

    private fun capturePagedTextViewport(doc: NativeDocument): ReaderOrigin? {
        if (usesMeasuredText(doc, readerLayout)) return ReaderOrigin(page, readerSourceOffset)
        val visible = visibleReaderPages(doc, readerLayout)
        val columns = if (pageTurnIsRightToLeft(doc)) visible.reversed() else visible
        val index = columns.indexOf(page)
        if (index < 0) return null
        val leaves = (readerBody as? FrameLayout)?.getChildAt(0) as? LinearLayout
        val scroll = leaves?.getChildAt(index) as? ScrollView ?: return null
        val offset = scroll.takeIf { it.scrollY > 0 }?.getChildAt(0)?.let { captureContinuousTextOffset(it, scroll.scrollY) }
        val viewport = scroll.width.takeIf { it > 0 }?.let { PagedTextScroll(scroll.scrollY, it, readerTextLayoutKey()) }
        return ReaderOrigin(page, readerSourceOffset, pagedTextOffset = offset, pagedScroll = viewport)
    }

    private fun captureContinuousTextOffset(leaf: View, offset: Int, retained: Int? = continuousTextAnchor): Int? =
        continuousSourceBlocks(leaf).firstNotNullOfOrNull { block ->
            val top = if (block === leaf) 0 else block.top
            // Illustrated pages put their padding on the container, above the first block.
            if (offset >= top + block.height) return@firstNotNullOfOrNull null
            val base = block.tag as Int
            if (block is ImageView) return@firstNotNullOfOrNull base
            val text = block as ReaderTextBlock
            val layout = text.layout ?: return@firstNotNullOfOrNull null
            val line = layout.getLineForVertical(offset - top - text.totalPaddingTop)
            val start = base + text.sourceOffset(layout.getLineStart(line))
            val end = base + text.sourceOffset(layout.getLineEnd(line))
            // A change in width can move the anchor into the middle of its new line.
            retained?.takeIf { it in start until end } ?: start
        }

    private fun refreshReaderTypography(fontSize: Int? = null) {
        val doc = document
        val scroll = captureContinuousViewport()
        val fraction = pendingContinuousFraction ?: scroll?.continuousFraction
        val textOffset = pendingContinuousTextOffset ?: scroll?.continuousTextOffset
        val paged = doc?.takeIf { textViewportFallback === it || fontSize != null }?.let(::capturePagedTextViewport)
        if (scroll != null && scroll.sourceOffset != readerSourceOffset) recordPage(page, scroll.sourceOffset)
        if (fontSize != null) {
            preferences.edit().putInt(ReaderDisplaySettings.FONT_SIZE_KEY, fontSize).apply()
        }
        showReader(continuousFraction = fraction, continuousTextOffset = textOffset, pagedViewport = paged)
    }

    private fun continuousSourceBlocks(leaf: View): Sequence<View> =
        (if (leaf is LinearLayout) (0 until leaf.childCount).asSequence().map(leaf::getChildAt) else sequenceOf(leaf))
            .filter { (it is ReaderTextBlock || it is ImageView) && it.tag is Int }

    private fun textTopForOffset(leaf: View, offset: Int): Int? =
        continuousSourceBlocks(leaf).firstNotNullOfOrNull { block ->
            val start = block.tag as Int
            if (block is ImageView) return@firstNotNullOfOrNull block.top.takeIf { offset == start }
            val text = block as ReaderTextBlock
            val layout = text.layout ?: return@firstNotNullOfOrNull null
            val end = start + text.sourceText.length
            if (offset !in start until end && !(text === leaf && offset == end)) return@firstNotNullOfOrNull null
            val line = layout.getLineForOffset(text.layoutOffset(offset - start))
            (if (text === leaf) 0 else text.top) + text.totalPaddingTop + layout.getLineTop(line)
        }

    private fun leaveReader() {
        noteEditor?.dismiss()
        stopReadingDisplay()
        cancelReaderFontPinch()
        saveLibraryReaderViewport()
        val sourceY = previewResume?.queueY
        val catalogFocus = if (previewResume != null && downloadReturn == null) catalogPage?.returnFocus else null
        if (previewResume != null || downloadReturn != null) clearDownloadReaderCheckpoint()
        previewResume = null
        document?.close()
        previewFile?.delete()
        previewFile = null
        previewTitle = null
        cancelReaderFindStep()
        readerFind = null
        readerFindOccurrence = null
        readerFindControls = null
        textSearchMatch = emptyList()
        pdfSearchHit = null
        pendingFixedSearchFocus = null
        pendingFixedFragmentFocus = null
        encodingChanging = false
        document = null
        clearMeasuredText()
        unavailableVerticalMeasurement = null
        textViewportFallback = null
        fixedZoom = 1f
        zoomButton = null
        readerVeil = null
        guideGrip = null
        guidePosition = 0.4f
        continuousPages = null
        pendingContinuousFraction = null
        pendingContinuousTextOffset = null
        readerBody = null
        restoredSpreadCenters = emptyMap()
        dockedContents = false
        directoryViewport = null
        readerSwipe = null
        jumpHistory = ReaderJumpHistory()
        current = null
        if (cloudAccountPanel.isInitialized()) cloudAccountPanel.value.protectReadingBook(null)
        sampleReading()
        reload()
        showShelf(readerReturn, sourceY, downloadReturn, resumeFocus = resumeFocusOnReturn, sourceFocus = catalogFocus)
        resumeFocusOnReturn = null
        downloadReturn = null
        readerReturn = null
        finishCloudReading()
        cloudAccountPanel.value.refreshIntegratedShelf(syncMetadata = true)
    }

    private fun showReader(
        continuousOffset: Int? = null, textScrollY: List<Int> = emptyList(), turnDirection: Int = 0,
        fixedViewport: FixedReaderViewport? = null, continuousFraction: Float? = null, continuousTextOffset: Int? = null,
        pagedTextOffset: Int? = null, pagedViewport: ReaderOrigin? = null, reuseVerticalLeaves: Boolean = false,
        fixedPageScrollTarget: Float? = null, preserveVerticalDocument: Boolean = false
    ) {
        val title = current?.title ?: previewTitle ?: return
        val doc = document ?: return
        fixedOutlineIndex = fixedViewport?.outlineIndex
        renewReadingDisplay()
        cancelReaderFontPinch()
        suspendVerticalReadingSample()
        val previousBody = readerBody as? FrameLayout
        val previousLeaves = previousBody?.getChildAt(0) as? LinearLayout
        val verticalLeaves = if (reuseVerticalLeaves || preserveVerticalDocument) reusableVerticalLeaves(doc, previousLeaves) else null
        val dockLeaves = verticalLeaves?.takeIf { candidates ->
            preserveVerticalDocument && readerLayout == ReaderLayout.FACING && candidates.size == 2 &&
                candidates.all(VerticalPublicationWebView::canUpdateMeasuredDocument)
        }
        if (textViewportFallback !== doc) textViewportFallback = null
        // A narrow window may temporarily show only one leaf of the same spread.
        restoredSpreadCenters = fixedViewport?.let { viewport ->
            val spread = visibleReaderPages(doc, ReaderLayout.FACING)
            viewport.centers.filterKeys { it in spread }
        }.orEmpty()
        val content = root()
        val configuration = resources.configuration
        val compactChrome = configuration.screenWidthDp < 360 ||
            (configuration.fontScale >= 1.3f && configuration.screenWidthDp < 600)
        val titleView = label(title, 18, bold = true).apply {
            maxLines = if (compactChrome) 2 else 1
            ellipsize = android.text.TextUtils.TruncateAt.END
        }
        val header = row().apply {
            fun action(title: String, icon: Int, compact: Boolean = compactChrome, onClick: () -> Unit) {
                if (compact) {
                    addView(readerIcon(title, icon, onClick), LinearLayout.LayoutParams(dp(48), dp(48)))
                } else {
                    addView(button(title, onClick))
                }
            }
            action(getString(R.string.back), R.drawable.ic_reader_back) { handleBack() }
            if (compactChrome) addView(View(this@MainActivity), LinearLayout.LayoutParams(0, 0, 1f))
            else addView(titleView, LinearLayout.LayoutParams(0, dp(48), 1f))
            val compactHistory = configuration.screenWidthDp < 840 || configuration.fontScale > 1.15f
            if (jumpHistory.canReturn) {
                action(getString(R.string.return_to_origin), R.drawable.ic_reader_return, compactHistory) { revisitJump(false) }
            }
            if (jumpHistory.canAdvance) {
                action(getString(R.string.forward_to_destination), R.drawable.ic_reader_forward, compactHistory) { revisitJump(true) }
            }
            if (previewFile != null) {
                addView(readerIcon(getString(R.string.add_to_library), android.R.drawable.ic_input_add, ::addPreviewToLibrary),
                    LinearLayout.LayoutParams(dp(48), dp(48)))
            }
            current?.cloudId?.let { id ->
                val panel = cloudAccountPanel.value
                val snapshot = panel.integratedShelf
                val state = when {
                    panel.integratedBusy -> R.string.cloud_sync_running
                    snapshot?.needsRetry == true -> R.string.cloud_sync_failed_summary
                    snapshot != null && id in snapshot.attentionIds -> R.string.cloud_filter_attention
                    snapshot?.lastSyncAt != null -> R.string.cloud_sync_complete_summary
                    else -> R.string.cloud_sync
                }
                val control = readerIcon(getString(R.string.cloud_sync), R.drawable.ic_cloud_sync) {
                    saveLibraryReaderViewport()
                    showCloudQueue(start = true)
                }.apply {
                    tooltipText = getString(state)
                    if (android.os.Build.VERSION.SDK_INT >= 30) stateDescription = getString(state)
                }
                addView(control, LinearLayout.LayoutParams(dp(48), dp(48)))
            }
            val toolsLabel = getString(R.string.reading_tools)
            val toggle = if (compactChrome) readerIcon(toolsLabel, R.drawable.ic_reader_tools, ::toggleReadingTools)
                else button(toolsLabel, ::toggleReadingTools)
            toggle.id = TOOLS_TOGGLE_ID
            if (compactChrome) addView(toggle, LinearLayout.LayoutParams(dp(48), dp(48)))
            else addView(toggle)
        }
        content.addView(header)
        if (compactChrome) {
            titleView.setPadding(dp(12), 0, dp(12), dp(6))
            content.addView(titleView, LinearLayout.LayoutParams(-1, -2))
        }
        val fixedEpubFallback = (doc as? Epub)?.fixedSheets?.isNotEmpty() == true && !hasReaderWebView
        if (fixedEpubFallback) {
            content.addView(label(getString(R.string.epub_fixed_engine_unavailable), 14).apply {
                setPadding(dp(16), dp(6), dp(16), dp(6))
            }, LinearLayout.LayoutParams(-1, -2))
        }
        val body = FrameLayout(this).apply { setBackgroundColor(palette.paper) }
        readerBody = body
        val layout = readerLayout
        val hybrid = followsHybridEpubFlow(doc)
        val authoredScroll = (doc as? Epub)?.takeIf { effectiveEpubFlow(it, page)?.scrolls == true }
        val scrollRun = authoredScroll?.let { epub ->
            epub.scrollRun(page) { effectiveEpubFlow(epub, it) ?: EpubReadingFlow.AUTO }
        }
        val columnRun = scrollRun?.takeIf {
            authoredScroll != null && authoredScroll.writing(page) != EpubWriting.HORIZONTAL && hasReaderWebView
        }
        // The source anchor is the leading visible column, which may still be in the preceding chapter.
        fun lastColumnView(): VerticalPublicationWebView? {
            if (columnRun?.last != doc.pageCount - 1) return null
            return (body.getChildAt(0) as? VerticalPublicationWebView)?.takeIf { it.atColumnEnd }
        }
        val measured = usesMeasuredText(doc, layout)
        if (doc is Epub && doc.writing(page) != EpubWriting.HORIZONTAL && !hasReaderWebView && !warnedUnavailableVerticalEngine) {
            warnedUnavailableVerticalEngine = true
            android.widget.Toast.makeText(this, R.string.epub_vertical_engine_unavailable, android.widget.Toast.LENGTH_LONG).show()
        }
        if (measured && doc is Epub) {
            val legacyOffset = pagedViewport?.pagedTextOffset ?: continuousTextOffset
            val scrolled = pagedViewport?.pagedTextOffset != null || (pagedViewport?.continuousOffset ?: 0) > 0 ||
                (pagedViewport?.continuousFraction ?: 0f) > 0f
            if ((readerSourceOffset == null || scrolled) && legacyOffset != null && legacyOffset in doc.text(page).indices) {
                recordPage(page, legacyOffset)
            }
        } else if (measured && doc.plainTextSource != null && continuousTextOffset != null &&
            continuousTextOffset > 0 && localReaderTextAnchor(doc) == 0 &&
            ((pagedViewport?.continuousOffset ?: 0) > 0 || (pagedViewport?.continuousFraction ?: 0f) > 0f)) {
            // Legacy TXT stored the visible line only in its scroll viewport. Preserve
            // that line if the reader switched to paged mode while this book was closed.
            scrollingSourceOffset(doc, page, continuousTextOffset)?.let { recordPage(page, it) }
        }
        showMeasuredText = null
        if (!measured) clearMeasuredText()
        if (!measured || hybrid) {
            current?.let { measuredFolios.edit().remove(it.id).apply() }
        }
        val sidebarWidth = dockedContentsWidth
        val bodyWidth = readerBodyWidth(sidebarWidth)
        val chapterList = if (sidebarWidth > 0) createContentsList(doc.navigationContents) else null
        val footer = row().apply { gravity = Gravity.CENTER_VERTICAL }
        val showZoom = doc.hasFixedPages || canRenderFixedEpub(doc)
        // Reserve the middle of the phone footer for the two-line folio and chapter.
        val phoneFolio = configuration.screenWidthDp < 600 && !showZoom
        val iconNavigation = compactChrome || phoneFolio
        val previousLabel = getString(if (authoredScroll == null) R.string.previous_page else R.string.previous_chapter)
        val previousAction: () -> Unit = { performReaderTurn(doc, layout, forward = false) }
        val previous = if (iconNavigation) readerIcon(previousLabel, R.drawable.ic_reader_previous, previousAction)
            else button(previousLabel, previousAction)
        val folio = button("", ::showPages).apply {
            maxLines = 2
            ellipsize = android.text.TextUtils.TruncateAt.END
            if (iconNavigation) setPadding(dp(3), 0, dp(3), 0)
        }
        val nextAction: () -> Unit = {
            val endView = lastColumnView()
            val book = current
            if (endView != null && book != null) {
                endView.confirmColumnEnd {
                    if (document === doc && readerBody === body && current?.id == book.id &&
                        books.firstOrNull { it.id == book.id }?.eligibleForResume == true) {
                        library.markFinished(book.id)
                        // The leading source column alone would be centered on reopen.
                        library.saveReaderViewport(book.id, ReaderOrigin(page, readerSourceOffset, verticalEnd = true))
                        reload()
                        // Rebuilding the WebView would recenter the leading column away from the end.
                        endView.onColumnEndChanged?.invoke()
                    }
                }
            } else performReaderTurn(doc, layout, forward = true, finishWhileScrolling = columnRun == null)
        }
        val nextPageLabel = if (authoredScroll == null) R.string.next_page else R.string.next_chapter
        val nextLabel = getString(nextPageLabel)
        val next = if (iconNavigation) readerIcon(nextLabel, R.drawable.ic_reader_next, nextAction)
            else button(nextLabel, nextAction)
        // The same control becomes the finish action at the end of a book. Let Android
        // follow its enabled state across pagination, chapter changes and completion.
        val accent = palette.accent
        val inactiveAlpha = if (usesHighContrast()) 200 else 153
        val navigationTint = ColorStateList(
            arrayOf(intArrayOf(-android.R.attr.state_enabled), intArrayOf()),
            intArrayOf(Color.argb(inactiveAlpha, Color.red(accent), Color.green(accent), Color.blue(accent)), accent)
        )
        for (control in listOf(previous, next)) {
            when (control) {
                is ImageButton -> control.imageTintList = navigationTint
                is Button -> control.setTextColor(navigationTint)
            }
        }
        zoomButton = if (showZoom) button(zoomLabel(), ::chooseFixedZoom).apply {
            contentDescription = getString(R.string.zoom_value, zoomLabel())
            if (compactChrome) {
                setPadding(dp(3), 0, dp(3), 0)
                maxLines = 1
                setHorizontallyScrolling(false)
                setAutoSizeTextTypeUniformWithConfiguration(10, 20, 1, android.util.TypedValue.COMPLEX_UNIT_SP)
            }
        } else null
        listOfNotNull(previous, folio, zoomButton, next).forEach { control ->
            val weight = if (compactChrome && control === folio) 2f else 1f
            val height = if (compactChrome && control !== zoomButton) -2 else dp(52)
            if (phoneFolio && control !== folio) {
                footer.addView(control, LinearLayout.LayoutParams(dp(56), dp(52)))
            } else {
                footer.addView(control, LinearLayout.LayoutParams(0, height, weight))
            }
        }
        fun updateFolio() {
            val screenPages = if (measured) screenTextPages(doc) else null
            val visible = if (measured) screenPages?.let { measuredVisible(it, layout) } ?: IntRange.EMPTY
                else visibleReaderPages(doc, layout)
            val range = when {
                visible.isEmpty() -> "…"
                visible.first == visible.last -> (visible.first + 1).toString()
                else -> "${visible.first + 1}–${visible.last + 1}"
            }
            val count = if (measured) screenPages?.count ?: 0 else doc.pageCount
            val pending = if (measured) screenPages?.isComplete != true else doc.textPaginationPending
            val exactUnavailable = showsLegacyVerticalSections(doc)
            val progress = when {
                exactUnavailable || authoredScroll != null -> getString(R.string.reader_source_section, range)
                hybrid -> getString(R.string.reading_progress)
                else -> "$range / ${if (pending) "…" else count}"
            }
            val chapter = currentChapter(doc)
            if (chapterList != null || directoryViewport != null && doc.navigationContents.isNotEmpty()) {
                val viewport = directoryFor(doc, chapter)
                if (chapterList != null) viewport.bind(chapterList)
            }
            val section = chapter?.title
            val publication = doc as? Epub
            // Vertical text keeps the last printed marker at the source anchor, even
            // when the measured spread no longer contains the marker itself.
            val labels = if (publication != null && publication.writing(page) != EpubWriting.HORIZONTAL) {
                listOfNotNull(publication.currentPrintedPage(page, readerSourceOffset)?.label)
            } else if (publication != null && measured) {
                publication.printedPages.asSequence().filter { printed ->
                    measuredPageNumber(publication, printed.page, printed.targetOffset)?.let { it - 1 in visible } == true
                }.map(EpubPrintedPage::label).distinct().take(3).toList()
            } else {
                publication?.printedPages?.asSequence()?.filter { it.page in visible }
                    ?.map(EpubPrintedPage::label)?.distinct()?.take(3)?.toList()
                    ?: visible.mapNotNull(doc.pdfPageLabels::get).distinct()
            }
            val original = if (labels.isEmpty()) null else getString(R.string.original_page_label, labels.joinToString("、"))
            val detail = listOfNotNull(original, section).joinToString(" · ")
            folio.text = if (detail.isEmpty()) progress else "$progress\n$detail"
            val pageDescription = when {
                exactUnavailable -> getString(R.string.reader_exact_pages_unavailable, range)
                authoredScroll != null -> getString(R.string.reader_source_section, range)
                hybrid -> progress
                pending -> getString(R.string.page_paginating, range)
                else -> getString(R.string.page_of_count, range, count)
            }
            folio.contentDescription = listOfNotNull(pageDescription, original, section).joinToString("，")
            previous.isEnabled = !visible.isEmpty() && (authoredScroll?.readingChapter(page)?.first ?: visible.first) > 0
            val item = current
            val finalLeaf = !pending && item != null &&
                (if (columnRun != null) lastColumnView() != null else visible.last == count - 1)
            val record = item?.let { book -> books.firstOrNull { it.id == book.id } }
            val completed = record?.eligibleForResume == false
            val nextActionLabel = when {
                finalLeaf && record?.isRereading == true -> R.string.finished_reread
                finalLeaf && completed -> R.string.finished
                finalLeaf -> R.string.mark_finished
                else -> nextPageLabel
            }
            when (next) {
                is Button -> next.setText(nextActionLabel)
                is ImageButton -> {
                    next.contentDescription = getString(nextActionLabel)
                    next.tooltipText = next.contentDescription
                    next.setImageResource(if (finalLeaf) R.drawable.ic_reader_done else R.drawable.ic_reader_next)
                }
            }
            val canQueue = measured && pending && (doc as? Epub)?.hasVerticalScreenText == true
            val hasNext = (authoredScroll?.readingChapter(page)?.last ?: visible.last) < count - 1
            next.isEnabled = if (finalLeaf) !completed else !visible.isEmpty() && (hasNext || canQueue)
            updateReaderFindControls()
        }
        updateFolio()
        continuousPages = null
        pendingContinuousFraction = null
        pendingContinuousTextOffset = null
        val trackText = layout == ReaderLayout.CONTINUOUS && tracksScrollingText(doc, page)
        val scrollTextOffset = continuousTextOffset ?: when {
            authoredScroll != null -> readerSourceOffset
            // Cloud positions and page-to-scroll transitions may have no local viewport.
            trackText && continuousOffset == null && (continuousFraction ?: 0f) == 0f ->
                localReaderTextAnchor(doc)?.takeIf { it > 0 }
            else -> null
        }
        continuousTextAnchor = scrollTextOffset
        if (authoredScroll != null && columnRun != null) {
            val restoreEnd = columnRun.last == doc.pageCount - 1 && current?.eligibleForResume == false &&
                pagedViewport?.verticalEnd == true && pagedViewport.page == page && pagedViewport.sourceOffset == readerSourceOffset
            body.addView(authoredVerticalScroll(authoredScroll, columnRun, restoreEnd, ::updateFolio),
                FrameLayout.LayoutParams(-1, -1))
        } else if (layout == ReaderLayout.CONTINUOUS) {
            val list = ScrollReaderList(this, scrollRun ?: (0 until doc.pageCount), bodyWidth, readerTextLayoutKey()).apply {
                dividerHeight = dp(1)
                itemsCanFocus = true
                adapter = object : BaseAdapter() {
                    override fun getCount() = sourcePages.last - sourcePages.first + 1
                    override fun getItem(position: Int) = sourcePages.first + position
                    override fun getItemId(position: Int) = getItem(position).toLong()
                    override fun getView(position: Int, convertView: View?, parent: ViewGroup): View =
                        readerLeaf(doc, getItem(position), bodyWidth, continuous = true, onOffsetChanged = ::updateFolio,
                            fixedCenter = fixedViewport?.centers?.get(getItem(position))).apply {
                            if (getItem(position) == sourcePages.last) {
                                val viewportHeight = maxOf(body.height, parent.height, body.measuredHeight, parent.measuredHeight)
                                minimumHeight = viewportHeight
                                if (this is FixedPublicationView && layoutParams.height < viewportHeight) {
                                    layoutParams.height = viewportHeight
                                }
                            }
                        }
                }
            }
            continuousPages = list
            body.addView(list, FrameLayout.LayoutParams(-1, -1))
            val initial = page
            val initialIndex = initial - list.sourcePages.first
            list.setSelectionFromTop(initialIndex, continuousOffset ?: 0)
            val fraction = fixedViewport?.continuousPageFraction ?: continuousFraction
            val searchY = pdfSearchHit?.takeIf { it.page == initial && fixedViewport == null && fraction == null }
                ?.bounds?.firstOrNull()?.centerY()
            fun retainTextTarget() {
                if (!trackText || scrollTextOffset == null) return
                // setSelectionFromTop takes effect on the next layout. Do not sample the
                // intermediate top or replace a precise target with a clamped first line.
                pendingContinuousTextOffset = scrollTextOffset
                list.viewTreeObserver.addOnPreDrawListener(object : ViewTreeObserver.OnPreDrawListener {
                    override fun onPreDraw(): Boolean {
                        list.viewTreeObserver.removeOnPreDrawListener(this)
                        if (continuousPages === list) {
                            pendingContinuousTextOffset = null
                            if (list.firstSourcePage == initial) list.restoredTextTop = list.getChildAt(0)?.top
                        }
                        return true
                    }
                })
            }
            if (continuousOffset == null && (scrollTextOffset != null || searchY != null ||
                    fixedPageScrollTarget != null || (fraction != null && fraction > 0f))) {
                pendingContinuousFraction = fraction
                pendingContinuousTextOffset = scrollTextOffset
                list.viewTreeObserver.addOnPreDrawListener(object : ViewTreeObserver.OnPreDrawListener {
                    override fun onPreDraw(): Boolean {
                        list.viewTreeObserver.removeOnPreDrawListener(this)
                        if (continuousPages !== list) return true
                        pendingContinuousFraction = null
                        pendingContinuousTextOffset = null
                        val firstPage = list.getChildAt(0) ?: return true
                        if (list.firstSourcePage != initial || firstPage.height <= 0) return true
                        val textTop = scrollTextOffset?.let { textTopForOffset(firstPage, it) }
                        val fixedTop = fixedPageScrollTarget?.let { target ->
                            when (firstPage) {
                                is FixedPageView -> firstPage.scrollOffsetForPageY(target)
                                is FixedPublicationView -> (firstPage.scrollOffsetForPageY(target) - dp(24)).coerceAtLeast(0)
                                else -> null
                            }
                        }
                        val matchTop = if (searchY != null && firstPage is FixedPageView) {
                            (firstPage.scrollOffsetForPageY(searchY) - list.height / 2)
                                .coerceIn(0, (firstPage.height - list.height).coerceAtLeast(0))
                        } else null
                        val top = textTop ?: fixedTop ?: matchTop ?: fraction?.let { (firstPage.height * it).roundToInt() } ?: return true
                        list.setSelectionFromTop(initialIndex, -top)
                        if (textTop != null) retainTextTarget()
                        return false
                    }
                })
            } else retainTextTarget()
            list.post {
                if (continuousPages !== list || !list.isAttachedToWindow) return@post
                val saveAnchor = Runnable {
                    if (continuousPages === list && list.isAttachedToWindow && !encodingChanging && !importingPreview) {
                        captureContinuousViewport()?.sourceOffset?.let { anchor ->
                            if (anchor != readerSourceOffset) {
                                recordPage(page, anchor)
                                updateFolio()
                            }
                        }
                    }
                }
                list.setOnScrollListener(object : AbsListView.OnScrollListener {
                    override fun onScrollStateChanged(view: AbsListView, state: Int) {}
                    override fun onScroll(view: AbsListView, first: Int, visible: Int, total: Int) {
                        if (continuousPages !== list || !list.isAttachedToWindow || visible == 0) return
                        if (list.firstSourcePage != page) {
                            continuousTextAnchor = null
                            list.restoredTextTop = null
                            fixedOutlineIndex = null
                            recordPage(list.firstSourcePage)
                            updateFolio()
                        } else updateReaderFindControls()
                        if (tracksScrollingText(doc, page)) {
                            if (list.restoredTextTop != list.getChildAt(0)?.top) list.restoredTextTop = null
                            list.removeCallbacks(saveAnchor)
                            list.postDelayed(saveAnchor, 200)
                        }
                    }
                })
            }
        } else if (measured) {
            val leaves = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
            body.addView(leaves, FrameLayout.LayoutParams(-1, -1))
            val spine = if (layout == ReaderLayout.FACING) addReaderSpine(body) else null
            val waiting = android.widget.ProgressBar(this)
            body.addView(waiting, FrameLayout.LayoutParams(dp(32), dp(32), Gravity.CENTER))
            var displayed = emptyList<IntRange>()
            var parked = dockLeaves
            var updating = false
            if (parked != null) {
                // Move before the old leaves' deferred detach cleanup can destroy their WebViews.
                leaves.visibility = View.INVISIBLE
                val width = measuredLeafWidth(checkNotNull(previousBody).width, layout)
                for (leaf in checkNotNull(parked)) {
                    previousLeaves?.removeView(leaf)
                    leaves.addView(leaf, LinearLayout.LayoutParams(width, -1))
                }
            } else if (reuseVerticalLeaves && verticalLeaves != null) {
                val pages = checkNotNull(screenTextPages(doc))
                val visible = measuredVisible(pages, layout)
                val columns = if (pageTurnIsRightToLeft(doc)) visible.reversed() else visible
                val ranges = columns.map { pages.start(it) until pages.end(it) }
                if (ranges == verticalLeaves.map { it.measuredSourceRange }) {
                    // Paper changes preserve the measured ranges. Reuse their DOM and accessibility nodes.
                    displayed = ranges
                    val width = measuredLeafWidth(checkNotNull(previousBody).width, layout)
                    val style = verticalReaderStyle()
                    val css = verticalThemeProperties(style.ink, style.paper, style.linkColor)
                    for (leaf in verticalLeaves) {
                        previousLeaves?.removeView(leaf)
                        leaves.addView(leaf, LinearLayout.LayoutParams(width, -1))
                        leaf.setBackgroundColor(palette.paper)
                        leaf.evaluateJavascript("document.documentElement.style.cssText = ${JSONObject.quote(css)}", null)
                        leaf.measuredBinding = leaf.measuredBinding?.copy(style = style)
                    }
                    waiting.visibility = View.GONE
                    spine?.visibility = if (displayed.size == 2) View.VISIBLE else View.GONE
                }
            }
            fun displayMeasuredLeaves(pages: MeasuredTextPages, ranges: List<IntRange>, width: Int, direction: Int) {
                updating = false
                leaves.removeAllViews()
                val rightToLeft = pageTurnIsRightToLeft(doc)
                for (range in ranges) leaves.addView(measuredTextLeaf(doc, pages, range.first, range.last + 1),
                    LinearLayout.LayoutParams(width, -1))
                if (layout == ReaderLayout.FACING && ranges.size == 1) {
                    leaves.addView(View(this), if (rightToLeft) 0 else 1, LinearLayout.LayoutParams(width, -1))
                }
                leaves.visibility = View.VISIBLE
                if (ranges.isNotEmpty()) animateReaderTurn(leaves, if (rightToLeft) -direction else direction)
            }
            fun clearDisplayedLeaves() {
                displayed = emptyList()
                updating = false
                leaves.removeAllViews()
            }
            showMeasuredText = update@ { direction ->
                if (readerBody !== body || document !== doc) return@update
                // A previous viewport's pagination can publish before this replacement view is laid out.
                // The layout listener renders once this body can give its page leaves a nonzero width.
                if (body.width <= 0 || body.height <= 0) return@update
                val request = requestedTextMeasurement
                val width = measuredLeafWidth(body.width, layout)
                val pages = screenTextPages(doc).takeIf {
                    parked == null && !updating || request != null && request.leafWidth == width && request.leafHeight == body.height
                }
                val visible = pages?.let { measuredVisible(it, layout) } ?: IntRange.EMPTY
                waiting.visibility = if (visible.isEmpty()) View.VISIBLE else View.GONE
                spine?.visibility = if (visible.count() == 2) View.VISIBLE else View.GONE
                val rightToLeft = pageTurnIsRightToLeft(doc)
                val columns = if (rightToLeft) visible.reversed() else visible
                val ranges = if (pages == null) emptyList() else columns.map { pages.start(it) until pages.end(it) }
                if (pages != null && displayed != ranges) {
                    displayed = ranges
                    val retained = parked
                    parked = null
                    val epub = doc as? Epub
                    val source = epub?.screenText
                    val style = retained?.let { verticalReaderStyle() }
                    if (retained != null && epub != null && source != null && style != null && retained.size == ranges.size &&
                        retained.zip(ranges).all { (leaf, range) -> leaf.canPresentMeasuredRange(epub, source, range, style) }) {
                        var remaining = retained.zip(ranges).count { (leaf, range) -> leaf.measuredSourceRange != range }
                        updating = remaining > 0
                        fun isCurrent() = readerBody === body && document === epub && requestedTextMeasurement === request &&
                            displayed === ranges && body.width > 0 && measuredLeafWidth(body.width, layout) == width &&
                            body.height == request?.leafHeight
                        fun finished(success: Boolean) {
                            if (!updating || !isCurrent()) return
                            if (!success) displayMeasuredLeaves(pages, ranges, width, 0)
                            else if (--remaining == 0) {
                                updating = false
                                retained.forEach(VerticalPublicationWebView::finishMeasuredUpdate)
                            }
                        }
                        for ((index, range) in ranges.withIndex()) {
                            val leaf = retained[index]
                            leaf.layoutParams = LinearLayout.LayoutParams(width, -1)
                            if (leaf.measuredSourceRange == range) continue
                            val update = VerticalDocumentUpdate(leaf, ++verticalDocumentUpdate,
                                { isCurrent() && leaf.parent === leaves && leaf.isAttachedToWindow }, ::finished)
                            verticalScreenLeaf(epub, source, range.first, range.last + 1,
                                checkNotNull(source.writingAt(range.first)), rebind = update)
                        }
                        leaves.visibility = View.VISIBLE
                        if (updating) body.postDelayed({ finished(false) }, 3_000)
                    } else {
                        displayMeasuredLeaves(pages, ranges, width, direction)
                    }
                } else if (pages == null && displayed.isNotEmpty()) clearDisplayedLeaves()
                if (pages?.isComplete == true && !hybrid) persistMeasuredFolio(doc, pages)
                updateFolio()
            }
            body.addOnLayoutChangeListener { _, left, top, right, bottom, _, _, _, _ ->
                if (readerBody !== body || document !== doc) return@addOnLayoutChangeListener
                if (right > left && bottom > top) {
                    prepareMeasuredText(doc, layout, right - left, bottom - top)
                    showMeasuredText?.invoke(turnDirection)
                } else if (updating) clearDisplayedLeaves()
            }
        } else {
            val visible = visibleReaderPages(doc, layout)
            val fixedEpub = (doc as? Epub)?.takeIf { layout == ReaderLayout.FACING && it.fixedSheets.isNotEmpty() }
            val rightToLeft = pageTurnIsRightToLeft(doc)
            val columns = fixedEpub?.fixedSlots(visible, readerLandscape())
                ?: if (rightToLeft) visible.reversed().toList() else visible.toList()
            val width = bodyWidth / if (fixedEpub != null) columns.size else if (layout == ReaderLayout.FACING) 2 else 1
            val fallbackProbe = if (textViewportFallback === doc && supportsMeasuredText(doc, layout)) measuredTextProbe() else null
            var fallbackAnchor = pagedTextOffset ?: pagedViewport?.pagedTextOffset ?: localReaderTextAnchor(doc)
            val leaves = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                if (fixedEpub != null) layoutDirection = View.LAYOUT_DIRECTION_LTR
                for ((column, index) in columns.withIndex()) {
                    if (index == null) {
                        addView(View(this@MainActivity).apply {
                            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
                        }, LinearLayout.LayoutParams(0, -1, 1f))
                        continue
                    }
                    val leaf = readerLeaf(doc, index, width, continuous = false, onOffsetChanged = ::updateFolio,
                        fixedCenter = fixedViewport?.centers?.get(index))
                    val view = if (doc.text(index) != null && !canRenderFixedEpub(doc) &&
                        leaf !is VerticalPublicationWebView) ScrollView(this@MainActivity).apply {
                        addView(leaf)
                        if (index == page && (pagedTextOffset != null || pagedViewport?.page == index)) {
                            post {
                                val offset = pagedViewport?.pagedScroll?.offsetForLayout(this.width, readerTextLayoutKey())
                                    ?: (pagedTextOffset ?: pagedViewport?.pagedTextOffset)?.let { textTopForOffset(leaf, it) }
                                offset?.let { scrollTo(0, it) }
                            }
                        } else {
                            textScrollY.getOrNull(column)?.let { offset -> post { scrollTo(0, offset) } }
                        }
                        if (fallbackProbe != null && index == page) post {
                            setOnScrollChangeListener { _, _, y, _, _ ->
                                if (readerBody === body && !fitsMeasuredText(body.width, body.height, layout, fallbackProbe)) {
                                    fallbackAnchor = if (y == 0) 0 else
                                        captureContinuousTextOffset(leaf, y, fallbackAnchor) ?: fallbackAnchor
                                }
                            }
                        }
                    } else leaf
                    addView(view, LinearLayout.LayoutParams(0, -1, 1f))
                }
            }
            body.addView(leaves, FrameLayout.LayoutParams(-1, -1))
            animateReaderTurn(leaves, if (rightToLeft) -turnDirection else turnDirection)
            if (layout == ReaderLayout.FACING && visible.count() == 2 && !doc.hasFixedPages && (doc as? Epub)?.fixedSheets.isNullOrEmpty()) {
                addReaderSpine(body).visibility = View.VISIBLE
            }
            if (fallbackProbe != null) {
                body.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
                    body.post {
                        if (readerBody !== body || document !== doc || textViewportFallback !== doc ||
                            !fitsMeasuredText(body.width, body.height, layout, fallbackProbe)) return@post
                        val failure = unavailableVerticalMeasurement
                        if (failure?.document === doc && failure.leafWidth == measuredLeafWidth(body.width, layout) &&
                            failure.leafHeight == body.height && failure.typography == readerTextLayoutKey() &&
                            failure.authoredFlow == hybrid) return@post
                        unavailableVerticalMeasurement = null
                        fallbackAnchor?.let { local ->
                            if (doc is Epub) recordPage(page, local)
                            else doc.sourceOffset(page)?.let { start -> recordPage(page, start + local) }
                        }
                        textViewportFallback = null
                        showReader()
                    }
                }
            }
        }
        guideGrip = null
        if (!doc.hasFixedPages && (doc as? Epub)?.fixedSheets.isNullOrEmpty() && doc.text(page) != null && lineGuide() != LineGuide.OFF) attachLineGuide(body)
        readerVeil = View(this).apply {
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
            body.addView(this, FrameLayout.LayoutParams(-1, -1))
        }
        applyReaderBrightness(preferences.getInt("reader_brightness", 100))
        val compactTools = configuration.screenWidthDp - sidebarWidth < 640 || configuration.fontScale >= 1.5f
        val toolbar = row().apply {
            fun tool(title: String, icon: Int, enabled: Boolean = true, action: () -> Unit) {
                val control = if (compactTools) {
                    readerIcon(title, icon, action).apply { if (!enabled) alpha = 0.4f }
                } else {
                    button(title, action).apply { isSingleLine = true; ellipsize = android.text.TextUtils.TruncateAt.END }
                }
                control.isEnabled = enabled
                addView(control, LinearLayout.LayoutParams(if (compactTools) dp(48) else 0, dp(48), 1f))
            }
            tool(getString(R.string.contents), R.drawable.ic_reader_contents, action = ::contents)
            tool(getString(R.string.layout), R.drawable.ic_reader_type, action = ::typesetting)
            tool(getString(R.string.find), R.drawable.ic_reader_find, doc.text(page) != null || doc.hasFixedPages, ::findText)
            if (doc.hasFixedPages) tool("OCR", R.drawable.ic_reader_ocr, action = ::showOcr)
            tool(getString(R.string.translate), R.drawable.ic_reader_translate) {
                val index = page
                val savedText = current?.let { library.recognizedPages(it.id)[index] }.orEmpty()
                val screenPage = screenTextPages(doc)?.let { pages ->
                    pages.pageAt(currentMeasuredAnchor(doc))?.let {
                        val start = pages.start(it)
                        val end = pages.end(it)
                        doc.plainTextSource?.substring(start, end)
                            ?: (doc as? Epub)?.screenText?.slice(start, end)?.replace("\uFFFC", "")
                    }
                }
                val text = (screenPage ?: doc.text(index))?.takeIf { it.isNotBlank() } ?: savedText
                showTranslation(text, pageText = doc.pdfSource?.let { file ->
                    { AndroidPdfSearch.pageText(file, index, cacheDir) }
                })
            }
            if (current != null) {
                tool(getString(R.string.annotations), R.drawable.ic_reader_annotations) { showMarks() }
                tool(getString(R.string.reader_more), R.drawable.ic_source_more) { showReaderBookActions(::updateFolio) }
            }
        }
        val toolPanel = if (compactTools) {
            HorizontalScrollView(this).apply {
                isFillViewport = true
                isHorizontalScrollBarEnabled = false
                addView(toolbar, FrameLayout.LayoutParams(-2, -1))
            }
        } else toolbar
        toolPanel.id = TOOLS_ID
        toolPanel.background = rounded(palette.selected, 14)
        updateTools(toolPanel)
        body.addView(toolPanel, FrameLayout.LayoutParams(-1, dp(52), Gravity.BOTTOM).apply {
            marginStart = dp(10); marginEnd = dp(10); bottomMargin = dp(10)
        })
        installReaderFindControls(body)
        val workspace = row().apply {
            if (chapterList != null) {
                addView(column().apply {
                    addView(row().apply {
                        addView(label(getString(R.string.contents), 16, bold = true), LinearLayout.LayoutParams(0, dp(48), 1f))
                        addView(button(getString(R.string.close_contents), ::toggleDockedContents))
                    })
                    if (doc is Epub && doc.glossary.isNotEmpty()) {
                        addView(button(getString(R.string.glossary_title)) { showGlossary(doc) })
                    }
                    addView(chapterList, LinearLayout.LayoutParams(-1, 0, 1f))
                }, LinearLayout.LayoutParams(dp(sidebarWidth), -1))
                addView(View(this@MainActivity).apply { setBackgroundColor(palette.selected) },
                    LinearLayout.LayoutParams(dp(1), -1))
            }
            addView(body, LinearLayout.LayoutParams(0, -1, 1f))
        }
        content.addView(workspace, LinearLayout.LayoutParams(-1, 0, 1f))
        content.addView(footer)
        restoreReaderTextFocus(body)
        restoreVerticalReadingFocus(body, header.getChildAt(0), doc)
    }

    private fun measuredVerticalFocusLeaves(body: FrameLayout): List<Pair<VerticalPublicationWebView, IntRange>> {
        val leaves = body.getChildAt(0) as? LinearLayout ?: return emptyList()
        return (0 until leaves.childCount).mapNotNull { index ->
            val leaf = leaves.getChildAt(index) as? VerticalPublicationWebView ?: return@mapNotNull null
            leaf.measuredSourceRange?.takeIf { leaf.readyForPageTurn && !it.isEmpty() }?.let { leaf to it }
        }
    }

    private fun captureVerticalReadingFocus(): VerticalReadingAccessibility.Anchor? {
        if (Build.VERSION.SDK_INT < 34 ||
            !getSystemService(AccessibilityManager::class.java).isTouchExplorationEnabled) return null
        val source = (document as? Epub)?.screenText ?: return null
        val book = current?.id ?: return null
        val body = readerBody as? FrameLayout ?: return null
        val viewport = source.offset(page, readerSourceOffset) ?: return null
        return VerticalReadingAccessibility.capture(measuredVerticalFocusLeaves(body), source, book, viewport)
    }

    private fun restoreVerticalReadingFocus(body: FrameLayout, back: View, doc: NativeDocument) {
        val focus = restoringVerticalReadingFocus ?: return
        val book = doc as? Epub ?: return
        val source = book.screenText ?: return
        var heldWindowFocus = false
        var emptyTreeSamples = 0
        var reloaded = false
        fun attempt(remaining: Int) {
            if (restoringVerticalReadingFocus !== focus) return
            if (current?.id != focus.book || source.offset(page, readerSourceOffset) != focus.viewport ||
                readerBody !== body || document !== doc ||
                !getSystemService(AccessibilityManager::class.java).isTouchExplorationEnabled) {
                restoringVerticalReadingFocus = null
                return
            }
            if (hasWindowFocus()) {
                heldWindowFocus = true
                val target = measuredVerticalFocusLeaves(body).singleOrNull { (_, range) -> focus.offset in range }
                if (target != null) when (VerticalReadingAccessibility.restore(focus, body.rootView, back, target.first)) {
                    VerticalReadingAccessibility.Result.FINISHED -> {
                        restoringVerticalReadingFocus = null
                        return
                    }
                    VerticalReadingAccessibility.Result.EMPTY_TREE -> if (!reloaded && ++emptyTreeSamples == 3) {
                        reloaded = true
                        target.first.reloadEmptyAccessibilityTree(book, target.second)
                    }
                    VerticalReadingAccessibility.Result.PENDING -> emptyTreeSamples = 0
                }
            } else if (heldWindowFocus) {
                restoringVerticalReadingFocus = null
                return
            }
            if (remaining > 0) body.postDelayed({ attempt(remaining - 1) }, 100)
            else restoringVerticalReadingFocus = null
        }
        body.post { attempt(38) }
    }

    private fun readerTextLeaf(view: View?, matches: (TextView) -> Boolean): TextView? {
        if (view is TextView && view.text.isNotBlank() && matches(view)) return view
        if (view is ViewGroup) for (index in 0 until view.childCount) {
            readerTextLeaf(view.getChildAt(index), matches)?.let { return it }
        }
        return null
    }

    private fun TextView.readerFocusText(): CharSequence =
        (this as? ReaderTextBlock)?.sourceText ?: text

    private fun focusedReaderText(): Pair<String, String>? {
        val book = current?.id ?: return null
        val focused = readerTextLeaf((readerBody as? FrameLayout)?.getChildAt(0)) { it.isAccessibilityFocused } ?: return null
        return book to focused.readerFocusText().take(160).toString()
    }

    private fun restoreReaderTextFocus(body: FrameLayout) {
        val (book, text) = restoringReaderTextFocus ?: return
        restoringReaderTextFocus = null
        if (current?.id != book || !getSystemService(AccessibilityManager::class.java).isTouchExplorationEnabled) return
        // A rebuilt view can accept accessibility focus before TalkBack has switched windows.
        var heldWindowFocus = false
        fun focus(remaining: Int) {
            if (readerBody !== body || current?.id != book) return
            if (hasWindowFocus()) {
                heldWindowFocus = true
                val target = readerTextLeaf(body.getChildAt(0)) {
                    it.isShown && it.isLaidOut && it.readerFocusText().startsWith(text)
                }
                if (target?.isAccessibilityFocused == true ||
                    target?.performAccessibilityAction(AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS, null) == true) return
            } else if (heldWindowFocus) {
                return
            }
            if (remaining > 0) body.postDelayed({ focus(remaining - 1) }, 100)
        }
        body.post { focus(38) }
    }

    private fun readerLandscape(): Boolean = resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE

    private fun visibleReaderPages(doc: NativeDocument, layout: ReaderLayout, index: Int = page): IntRange {
        if (layout == ReaderLayout.FACING && doc is Epub) {
            doc.fixedSpreads(readerLandscape()).firstOrNull { index in it }?.let { return it }
            if (doc.hasAuthoredReadingFlow && preferredReaderLayout() == ReaderLayout.AUTO) {
                val chapter = doc.readingChapter(index)
                val visible = layout.visible(index - chapter.first, chapter.last - chapter.first + 1)
                return (chapter.first + visible.first)..(chapter.first + visible.last)
            }
        }
        return layout.visible(index, doc.pageCount)
    }

    private fun addReaderSpine(body: FrameLayout): View = View(this).apply {
        val shadow = if (palette.ink == Color.parseColor("#F3EADB")) 0x4A000000 else 0x24000000
        background = GradientDrawable(GradientDrawable.Orientation.LEFT_RIGHT,
            intArrayOf(Color.TRANSPARENT, shadow, Color.TRANSPARENT))
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        visibility = View.GONE
        body.addView(this, FrameLayout.LayoutParams(dp(14), -1, Gravity.CENTER_HORIZONTAL))
    }

    private fun animateReaderTurn(leaves: View, direction: Int) {
        if (direction == 0 || !ValueAnimator.areAnimatorsEnabled()) return
        val motion = turnMotion()
        if (motion == TurnMotion.NONE) return
        leaves.alpha = if (motion == TurnMotion.FADE) 0.76f else 0.88f
        if (motion == TurnMotion.PAPER) leaves.translationX = dp(14).toFloat() * direction
        leaves.animate().alpha(1f).translationX(0f).setDuration(160).start()
    }

    private fun supportsMeasuredText(doc: NativeDocument, layout: ReaderLayout): Boolean =
        layout != ReaderLayout.CONTINUOUS && (doc.plainTextSource != null ||
            doc is Epub && doc.hasFlowingScreenText && (!doc.hasVerticalScreenText || hasReaderWebView))

    private fun usesMeasuredText(doc: NativeDocument, layout: ReaderLayout): Boolean =
        textViewportFallback !== doc && supportsMeasuredText(doc, layout)

    private fun showsLegacyVerticalSections(doc: NativeDocument): Boolean =
        readerLayout != ReaderLayout.CONTINUOUS && (doc as? Epub)?.hasVerticalScreenText == true &&
            (textViewportFallback === doc || !hasReaderWebView)

    private fun measuredBase(doc: NativeDocument, canonical: Int): Int? =
        (doc as? Epub)?.screenText?.base(canonical) ?: doc.sourceOffset(canonical)

    private fun currentMeasuredAnchor(doc: NativeDocument): Int = if (doc is Epub) {
        doc.screenText?.offset(page, readerSourceOffset) ?: 0
    } else readerSourceOffset ?: 0

    private fun localReaderTextAnchor(doc: NativeDocument): Int? {
        val anchor = readerSourceOffset ?: return null
        return if (doc is Epub) anchor else doc.sourceOffset(page)?.let { anchor - it }
    }

    private fun measuredPosition(doc: NativeDocument, offset: Int): Pair<Int, Int>? = if (doc is Epub) {
        doc.screenText?.position(offset)
    } else doc.pageAtOffset(offset)?.let { it to offset }

    private fun clearMeasuredText() {
        measuredTextTask?.cancel(true)
        measuredTextTask = null
        releaseVerticalMeasurement()
        requestedTextMeasurement = null
        measuredTextPages = null
        pendingMeasuredForward = null
        showMeasuredText = null
    }

    private fun screenTextPages(doc: NativeDocument): MeasuredTextPages? =
        measuredTextPages.takeIf {
            usesMeasuredText(doc, readerLayout) && requestedTextMeasurement?.document === doc &&
                requestedTextMeasurement?.typography == readerTextLayoutKey() &&
                requestedTextMeasurement?.authoredFlow == followsHybridEpubFlow(doc)
        }

    private fun measuredVisible(pages: MeasuredTextPages, layout: ReaderLayout): IntRange {
        val doc = document ?: return IntRange.EMPTY
        val display = pages.pageAt(currentMeasuredAnchor(doc)) ?: return IntRange.EMPTY
        return measuredSpread(doc, pages, layout, display)
    }

    private fun measuredSpread(doc: NativeDocument, pages: MeasuredTextPages, layout: ReaderLayout, display: Int): IntRange {
        if (layout != ReaderLayout.FACING || doc !is Epub ||
            !doc.hasVerticalScreenText && !(doc.hasAuthoredReadingFlow && preferredReaderLayout() == ReaderLayout.AUTO)) {
            return layout.visible(display, pages.count)
        }
        val chapter = checkNotNull(doc.screenText).chapters.first { pages.start(display) in it }
        val first = checkNotNull(pages.pageAt(chapter.first))
        val last = pages.pageAt(chapter.last) ?: (pages.count - 1)
        val visible = layout.visible(display - first, last - first + 1)
        return (visible.first + first)..(visible.last + first)
    }

    private fun presentedPageCount(doc: NativeDocument): Int =
        if (usesMeasuredText(doc, readerLayout)) screenTextPages(doc)?.count ?: 0 else doc.pageCount

    private fun presentedPaginationPending(doc: NativeDocument): Boolean =
        if (usesMeasuredText(doc, readerLayout)) screenTextPages(doc)?.isComplete != true else doc.textPaginationPending

    private fun jumpToPresentedPage(doc: NativeDocument, index: Int, pageSnapshot: MeasuredTextPages? = null) {
        if (!usesMeasuredText(doc, readerLayout)) {
            jump(index)
            return
        }
        val pages = pageSnapshot ?: screenTextPages(doc) ?: return
        val (canonical, anchor) = measuredPosition(doc, pages.start(index)) ?: return
        jump(canonical, anchor)
    }

    private fun measuredPageNumber(doc: NativeDocument, canonical: Int, localOffset: Int?): Int? {
        val offset = if (doc is Epub) doc.screenText?.offset(canonical, localOffset)
            else measuredBase(doc, canonical)?.plus(localOffset ?: 0)
        return offset?.let { screenTextPages(doc)?.pageAt(it)?.plus(1) }
    }

    private fun measuredTextProbe(): TextView = label("", preferences.getInt(ReaderDisplaySettings.FONT_SIZE_KEY, 21)).apply {
        configureReaderText(this, padded = true, measured = true)
    }

    private fun measuredLeafWidth(bodyWidth: Int, layout: ReaderLayout): Int = bodyWidth / if (layout == ReaderLayout.FACING) 2 else 1

    private fun fitsMeasuredText(bodyWidth: Int, bodyHeight: Int, layout: ReaderLayout, probe: TextView): Boolean {
        val metrics = probe.paint.fontMetricsInt
        return measuredLeafWidth(bodyWidth, layout) > probe.paddingLeft + probe.paddingRight &&
            bodyHeight - probe.paddingTop - probe.paddingBottom >= metrics.descent - metrics.ascent
    }

    private fun prepareMeasuredText(doc: NativeDocument, layout: ReaderLayout, bodyWidth: Int, bodyHeight: Int) {
        val epub = doc as? Epub
        val epubSource = epub?.screenText
        val source = doc.plainTextSource
        if (source == null && epubSource == null) return
        val probe = measuredTextProbe()
        if (!fitsMeasuredText(bodyWidth, bodyHeight, layout, probe)) {
            val body = readerBody ?: return
            body.post {
                if (readerBody !== body || document !== doc ||
                    fitsMeasuredText(body.width, body.height, layout, measuredTextProbe())) return@post
                textViewportFallback = doc
                showReader(pagedTextOffset = localReaderTextAnchor(doc))
            }
            return
        }
        val leafWidth = measuredLeafWidth(bodyWidth, layout)
        val width = leafWidth - probe.paddingLeft - probe.paddingRight
        val height = bodyHeight - probe.paddingTop - probe.paddingBottom
        val headings = if (source != null) doc.navigationContents else emptyList()
        val request = TextPageMeasurement(doc, width, height, leafWidth, bodyHeight, readerTextLayoutKey(),
            followsHybridEpubFlow(doc), headings.size)
        if (requestedTextMeasurement == request) return
        measuredTextTask?.cancel(true)
        releaseVerticalMeasurement()
        requestedTextMeasurement = request
        measuredTextPages = null
        pendingMeasuredForward = null
        val paint = TextPaint(probe.paint)
        val spacing = probe.lineSpacingExtra
        val anchor = currentMeasuredAnchor(doc)
        val imageLimit = dp(520)
        val fallbackImageHeight = dp(120)
        val measureVertical: ((IntRange, EpubWriting) -> IntArray)? =
            if (epub?.hasVerticalScreenText == true && epubSource != null) {
                val style = verticalReaderStyle()
                val measure: (IntRange, EpubWriting) -> IntArray = { range, writing ->
                    measureVerticalChapter(request, epub, epubSource, style, range, writing)
                }
                measure
            } else null
        measuredTextTask = measuredTextWorker.submit {
            try {
                val publish: (MeasuredTextPages) -> Unit = { pages ->
                    runOnUiThread {
                        if (requestedTextMeasurement !== request || document !== doc || isDestroyed || isFinishing) return@runOnUiThread
                        measuredTextPages = pages
                        showMeasuredText?.invoke(0)
                        pendingMeasuredForward?.let { held ->
                            val current = currentMeasuredAnchor(doc)
                            val available = current == held && pages.pageAt(current)?.let {
                                measuredSpread(doc, pages, readerLayout, it).last < pages.count - 1
                            } == true
                            if (current != held || available || pages.isComplete) pendingMeasuredForward = null
                            if (available) turnMeasuredText(doc, readerLayout, forward = true)
                        }
                        refreshOpenPageDialog?.invoke()
                    }
                }
                if (source != null) {
                    val offsets = headings.mapNotNull { entry ->
                        doc.sourceOffset(entry.page)?.plus(entry.offset ?: 0)
                    }.toIntArray()
                    MeasuredTextPages.measure(source, paint, request.width, request.height, spacing, anchor, offsets, publish)
                } else if (epub != null && epubSource != null) MeasuredTextPages.measureEpub(epub, epubSource, paint,
                    request.width, request.height, spacing, anchor, imageLimit, fallbackImageHeight,
                    measureVertical, request.authoredFlow, publish)
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
            } catch (error: Exception) {
                android.util.Log.w("SeaReader", "Screen pagination failed", error)
                runOnUiThread {
                    if (requestedTextMeasurement === request && document === doc && !isDestroyed && !isFinishing) {
                        if (measureVertical != null) {
                            unavailableVerticalMeasurement = request
                            textViewportFallback = doc
                            showReader(pagedTextOffset = localReaderTextAnchor(doc))
                        } else alert(current?.title ?: previewTitle.orEmpty(), getString(R.string.cannot_read_file))
                    }
                }
            }
        }
    }

    private fun persistMeasuredFolio(doc: NativeDocument, pages: MeasuredTextPages) {
        val id = current?.id ?: return
        val anchor = currentMeasuredAnchor(doc)
        val index = pages.pageAt(anchor) ?: return
        val position = if (doc is Epub) "$page,${readerSourceOffset ?: 0}" else anchor.toString()
        val value = "$position,${index + 1},${pages.count}"
        if (measuredFolios.getString(id, null) != value) measuredFolios.edit().putString(id, value).apply()
    }

    private fun turnMeasuredText(doc: NativeDocument, layout: ReaderLayout, forward: Boolean, mayFinish: Boolean = false) {
        if (!forward) pendingMeasuredForward = null
        val pages = screenTextPages(doc) ?: return
        val currentPage = pages.pageAt(currentMeasuredAnchor(doc)) ?: return
        val visibleNow = measuredSpread(doc, pages, layout, currentPage)
        val target = when {
            forward -> (visibleNow.last + 1).takeIf { it < pages.count } ?: currentPage
            visibleNow.first == 0 -> currentPage
            else -> measuredSpread(doc, pages, layout, visibleNow.first - 1).first
        }
        if (target == currentPage) {
            if (forward && !pages.isComplete && (doc as? Epub)?.hasVerticalScreenText == true) {
                pendingMeasuredForward = currentMeasuredAnchor(doc)
            }
            val book = current ?: return
            if (forward && mayFinish && pages.isComplete && books.firstOrNull { it.id == book.id }?.eligibleForResume == true) {
                library.markFinished(book.id)
                reload()
                showMeasuredText?.invoke(0)
            }
            return
        }
        val targetStart = pages.start(target)
        val targetPage = measuredPosition(doc, targetStart)?.first ?: return
        val returnToScrollEnd = !forward && effectiveEpubFlow(doc, targetPage)?.scrolls == true
        val (canonical, anchor) = measuredPosition(doc, if (returnToScrollEnd) pages.end(target) - 1 else targetStart) ?: return
        val visible = measuredSpread(doc, pages, layout, target)
        if (textSearchMatch.none { match ->
                val base = measuredBase(doc, match.page) ?: return@none false
                base + match.start < pages.end(visible.last) && base + match.end > pages.start(visible.first)
            }) textSearchMatch = emptyList()
        recordPage(canonical, anchor)
        if (readerLayout == layout) showMeasuredText?.invoke(target.compareTo(currentPage))
        else showReader()
    }

    private fun performReaderTurn(
        doc: NativeDocument, layout: ReaderLayout, forward: Boolean, finishWhileScrolling: Boolean = false,
    ) {
        if (usesMeasuredText(doc, layout)) {
            turnMeasuredText(doc, layout, forward, mayFinish = true)
            return
        }
        val item = current
        if (forward && (layout != ReaderLayout.CONTINUOUS || finishWhileScrolling) &&
            !doc.textPaginationPending && doc.pageCount > 0 &&
            visibleReaderPages(doc, layout).last == doc.pageCount - 1 && item != null
        ) {
            if (books.firstOrNull { it.id == item.id }?.eligibleForResume == true) {
                library.markFinished(item.id)
                reload()
                showReader()
            }
        } else {
            go(turnReader(doc, layout, forward))
        }
    }

    private fun turnReader(doc: NativeDocument, layout: ReaderLayout, forward: Boolean): Int {
        if (doc is Epub) {
            if (layout == ReaderLayout.FACING && doc.fixedSheets.isNotEmpty()) {
                val spreads = doc.fixedSpreads(readerLandscape())
                val index = spreads.indexOfFirst { page in it }
                return spreads.getOrNull(index + if (forward) 1 else -1)?.first ?: page
            }
            if (effectiveEpubFlow(doc, page)?.scrolls == true) {
                val chapter = doc.readingChapter(page)
                val adjacent = if (forward) chapter.last + 1 else chapter.first - 1
                return if (adjacent in 0 until doc.pageCount) doc.readingChapter(adjacent).first else page
            }
            if (layout == ReaderLayout.FACING && doc.hasAuthoredReadingFlow && preferredReaderLayout() == ReaderLayout.AUTO) {
                val visible = visibleReaderPages(doc, layout)
                val adjacent = if (forward) visible.last + 1 else visible.first - 1
                return if (adjacent in 0 until doc.pageCount) {
                    visibleReaderPages(doc, readerLayoutAt(adjacent), adjacent).first
                } else page
            }
        }
        return layout.turn(page, doc.pageCount, forward)
    }

    private fun fixedPublicationLeaf(
        book: Epub, index: Int, width: Int, continuous: Boolean, thumbnail: Boolean = false,
        fixedCenter: android.graphics.PointF? = null,
    ): View {
        val sheet = book.fixedSheets[index]
        val host = "seareader-publication.invalid"
        val address = sheet.path.split('/').fold(Uri.Builder().scheme("https").authority(host)) { url, part ->
            url.appendPath(part)
        }.build()
        val owner = current?.takeUnless { thumbnail }
        val canTranslate = !thumbnail && (owner != null || previewFile != null)
        val searchMatch = if (thumbnail) null else textSearchMatch.singleOrNull { it.page == index }
        val web = FixedPublicationWebView(this, sheet, index, address.toString()).apply {
            // Only app-owned fixed-page queries run here. Archive responses block all scripts.
            settings.javaScriptEnabled = canTranslate || searchMatch != null
            settings.allowFileAccess = false
            settings.allowContentAccess = false
            settings.useWideViewPort = true
            settings.loadWithOverviewMode = true
            settings.setSupportZoom(false)
            isVerticalScrollBarEnabled = false
            isHorizontalScrollBarEnabled = false
            overScrollMode = View.OVER_SCROLL_NEVER
            setBackgroundColor(Color.WHITE)
            webViewClient = object : WebViewClient() {
                override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse {
                    // Serve only the book archive. Returning a response even for denied URLs prevents network fallback.
                    val url = request.url
                    val path = url.path?.removePrefix("/")
                    if (request.method == "GET" && url.scheme == "https" && url.host == host && url.port == -1 &&
                        url.userInfo == null && path != null) {
                        val resource = book.fixedResource(path)
                        if (resource != null) {
                            val (type, bytes) = resource
                            val headers = mapOf("Content-Security-Policy" to
                                "default-src 'none'; img-src https://$host data:; style-src https://$host 'unsafe-inline'; " +
                                    "font-src https://$host; script-src 'none'; frame-src 'none'; " +
                                    "connect-src 'none'; form-action 'none'; base-uri 'none'")
                            return WebResourceResponse(type, null, 200, "OK", headers, ByteArrayInputStream(bytes))
                        }
                    }
                    return WebResourceResponse("text/plain", "UTF-8", 403, "Forbidden", emptyMap(), ByteArrayInputStream(byteArrayOf()))
                }

                override fun onPageFinished(view: WebView, url: String) {
                    if (url == address.toString()) (view.parent as? FixedPublicationView)?.onPageLoaded()
                }

                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                    val url = request.url
                    if (!thumbnail && document === book && view.isAttachedToWindow &&
                        request.isForMainFrame && request.hasGesture() && url.scheme == "https" &&
                        url.host == host && url.port == -1 && url.userInfo == null) {
                        url.path?.removePrefix("/")?.let { path ->
                            book.fixedTarget(path, url.fragment)?.let(::openInlineLink)
                        }
                    }
                    return true
                }
            }
        }
        val frame = if (thumbnail) {
            object : FrameLayout(this) {
                override fun dispatchTouchEvent(event: MotionEvent) = false
            }.apply {
                descendantFocusability = ViewGroup.FOCUS_BLOCK_DESCENDANTS
                importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
            }
        } else {
            val scrollBook: ((Int) -> Unit)? = if (continuous) {
                { delta -> continuousPages?.scrollListBy(delta) }
            } else null
            FixedPublicationView(this, web, fixedZoom, scrollBook, ::updateFixedZoom).also { publication ->
                publication.originalPage = index
                publication.exposePageAccessibility(getString(R.string.physical_page, index + 1),
                    book.isStandaloneFixedSvg(sheet.path))
                fun active() = publication.isAttachedToWindow && document === book && current?.id == owner?.id
                if (canTranslate) web.onTranslateSelection = { quote ->
                    if (active()) showTranslation(quote)
                }
                fun showAnnotations() {
                    val marks = owner?.let { library.pdfHighlights(it.id, index) }.orEmpty()
                    publication.showAnnotations(marks, palette.ink)
                }
                if (owner != null) {
                    fun refreshAnnotations() {
                        if (active()) showAnnotations() else refreshReaderLayout()
                    }
                    publication.onOpenAnnotation = open@ { hit ->
                        if (!active()) return@open false
                        val saved = library.pdfHighlights(owner.id, index).firstOrNull { it.bounds == hit.bounds }
                            ?: return@open false
                        inlineReaderActionActivated = true
                        showPdfAnnotationDetails(owner, saved, refreshInline = ::refreshAnnotations)
                        true
                    }
                    web.onAddSelectionNote = note@ { selected ->
                        if (!active()) return@note
                        val existing = library.pdfHighlights(owner.id, index).firstOrNull { it.bounds == selected.bounds }
                        editSelectionNote(SelectionNoteDraft(owner, existing ?: selected, creating = existing == null), ::refreshAnnotations)
                    }
                    web.onHighlightSelection = highlight@ { selected ->
                        if (!active()) return@highlight
                        chooseAnnotationStyle(this) { style ->
                            if (!active()) return@chooseAnnotationStyle
                            try {
                                library.savePdfSelectionHighlight(owner.id, selected, style)
                            } catch (_: android.database.sqlite.SQLiteException) {
                                alert(getString(R.string.annotation_style), getString(R.string.annotation_save_failed))
                                return@chooseAnnotationStyle
                            }
                            refreshAnnotations()
                        }
                    }
                    web.onCopyWithSource = { quote ->
                        if (active()) copySelectionWithSource(book, owner, index, 0, quote)
                    }
                    web.onFindSelection = { quote ->
                        if (active()) submitReaderFind(book, quote)
                    }
                }
                showAnnotations()
                fixedCenter?.let(publication::restoreCenter)
                fun revealPoint(point: PointF) {
                    publication.restoreCenter(point)
                    val list = continuousPages?.takeIf { publication.parent === it } ?: return
                    val top = (publication.scrollOffsetForPageY(point.y) - list.height / 2).coerceAtLeast(0)
                    list.setSelectionFromTop(index - list.sourcePages.first, -top)
                }
                searchMatch?.let { match ->
                    publication.showSearchMatch(match) { bounds ->
                        if (active() && pendingFixedSearchFocus == match) {
                            pendingFixedSearchFocus = null
                            revealPoint(PointF(bounds.centerX(), bounds.centerY()))
                        }
                    }
                }
                pendingFixedFragmentFocus?.takeIf { it.page == index }?.let { request ->
                    publication.findFragment(request.fragment) { point ->
                        if (active() && page == index && pendingFixedFragmentFocus === request) {
                            pendingFixedFragmentFocus = null
                            point?.let(::revealPoint)
                        }
                    }
                }
                web.setOnScrollChangeListener { _, _, _, _, _ -> publication.invalidate() }
                web.addOnLayoutChangeListener { _, left, top, right, bottom, oldLeft, oldTop, oldRight, oldBottom ->
                    if (right - left != oldRight - oldLeft || bottom - top != oldBottom - oldTop) {
                        publication.onWebSizeChanged()
                    } else publication.updateTransform()
                }
            }
        }
        val naturalHeight = (width * sheet.height / sheet.width).roundToInt().coerceAtLeast(1)
        if (continuous) frame.layoutParams = AbsListView.LayoutParams(-1, naturalHeight)
        frame.addView(web, FrameLayout.LayoutParams(-1, if (continuous) naturalHeight else -1, Gravity.CENTER))
        var loaded = false
        frame.addOnLayoutChangeListener { _, left, top, right, bottom, _, _, _, _ ->
            val availableWidth = right - left
            val availableHeight = bottom - top
            if (availableWidth > 0 && availableHeight > 0) {
                val ratio = minOf(availableWidth / sheet.width, availableHeight / sheet.height)
                val fittedWidth = (sheet.width * ratio).roundToInt().coerceAtLeast(1)
                val fittedHeight = (sheet.height * ratio).roundToInt().coerceAtLeast(1)
                val bounds = web.layoutParams
                if (bounds.width != fittedWidth || bounds.height != fittedHeight) {
                    bounds.width = fittedWidth
                    bounds.height = fittedHeight
                    web.layoutParams = bounds
                }
                if (!loaded) {
                    loaded = true
                    web.loadUrl(address.toString())
                }
            }
        }
        return frame
    }

    private fun canRenderFixedEpub(doc: NativeDocument): Boolean =
        doc is Epub && doc.fixedSheets.isNotEmpty() && hasReaderWebView

    private class VerticalPublicationWebView(
        context: Context, val rightToLeft: Boolean, private val measuredLeaf: Boolean = false,
        private val authoredScroll: Boolean = false
    ) : WebView(context) {
        var measuredBinding: VerticalMeasuredBinding? = null
        val measuredSourceRange: IntRange? get() = measuredBinding?.range
        private var accessibilityBindingReloaded = false
        var measuredUpdatePending = false
            private set

        val canUpdateMeasuredDocument: Boolean
            get() = measuredBinding != null && measuredLeaf && isAttachedToWindow && isShown && readyForPageTurn &&
                !measuredUpdatePending && !selectionActive && !activeTouch && !userPanned

        fun canPresentMeasuredRange(book: Epub, source: EpubScreenSource, range: IntRange, style: VerticalReaderStyle): Boolean {
            val binding = measuredBinding ?: return false
            val writing = source.writingAt(range.first) ?: return false
            return binding.book === book && binding.style == style && binding.range.first <= range.last &&
                range.first <= binding.range.last && writing != EpubWriting.HORIZONTAL &&
                rightToLeft == (writing == EpubWriting.RIGHT)
        }

        fun beginMeasuredUpdate() {
            readyForPageTurn = false
            measuredUpdatePending = true
            suspendSourceSampling()
        }

        fun finishMeasuredUpdate() { measuredUpdatePending = false }

        fun reloadEmptyAccessibilityTree(book: Epub, range: IntRange) {
            val binding = measuredBinding ?: return
            if (binding.book !== book || binding.range != range || binding.generation != 0L ||
                accessibilityBindingReloaded || !canUpdateMeasuredDocument) return
            accessibilityBindingReloaded = true
            // Reuse the generated leaf's initial publication client, content and renderer settings.
            readyForPageTurn = false
            reload()
        }

        fun inspectReadingAccessibility(book: Epub, range: IntRange, isCurrent: () -> Boolean) {
            if (Build.VERSION.SDK_INT < 34 || accessibilityBindingReloaded) return
            val accessibility = context.getSystemService(AccessibilityManager::class.java)
            if (!accessibility.isTouchExplorationEnabled) return
            var emptySamples = 0
            fun inspect(remaining: Int) {
                if (!isAttachedToWindow || !isCurrent() || accessibilityBindingReloaded ||
                    !accessibility.isTouchExplorationEnabled) return
                if (hasWindowFocus() && canUpdateMeasuredDocument) {
                    when (VerticalReadingAccessibility.hasEmptyUnfocusedTree(this)) {
                        false -> return
                        true -> if (++emptySamples == 3) {
                            reloadEmptyAccessibilityTree(book, range)
                            return
                        }
                        null -> emptySamples = 0
                    }
                } else {
                    emptySamples = 0
                }
                if (remaining > 0) postDelayed({ inspect(remaining - 1) }, 125)
            }
            postDelayed({ inspect(15) }, 250)
        }

        init {
            // This listener is installed only on the generated reading page served by the app.
            if (authoredScroll) addJavascriptInterface(ColumnScrollEvents(this), "SeaReaderColumnScroll")
        }

        private data class ColumnPanning(val left: Boolean, val right: Boolean)

        private var authoredColumnPanning: ColumnPanning? = null
        var onColumnEndChanged: (() -> Unit)? = null
        val atColumnEnd: Boolean
            get() = authoredScroll && readyForPageTurn && !canPanColumns(if (rightToLeft) -1 else 1)

        fun confirmColumnEnd(confirmed: () -> Unit) {
            val revision = scrollRevision
            val sampleAnchor = userPanned && sampledScrollRevision != revision
            evaluateJavascript(verticalConfirmEndScript(rightToLeft, sampleAnchor)) { value ->
                val offset = value?.toIntOrNull() ?: return@evaluateJavascript
                if (!isAttachedToWindow || !atColumnEnd || scrollRevision != revision) return@evaluateJavascript
                if (offset >= 0) {
                    removeCallbacks(captureOffset)
                    sampledScrollRevision = revision
                    onSourceOffset?.invoke(offset)
                }
                confirmed()
            }
        }

        private class ColumnScrollEvents(private val view: VerticalPublicationWebView) {
            @JavascriptInterface
            fun didScroll(canPanLeft: Boolean, canPanRight: Boolean) {
                view.post {
                    if (view.isAttachedToWindow) {
                        val wasAtEnd = view.atColumnEnd
                        view.authoredColumnPanning = ColumnPanning(canPanLeft, canPanRight)
                        view.queueVisibleSourceSample()
                        if (wasAtEnd != view.atColumnEnd) view.onColumnEndChanged?.invoke()
                    }
                }
            }
        }

        var readyForPageTurn = false
            private set
        var hasIllustrations = false
        var hasInlineNotes = false

        private var selectionActionMode: ActionMode? = null
        val selectionActive: Boolean get() = selectionActionMode != null
        val allowsEdgeTap: Boolean get() = !authoredScroll && !selectionActive
        val allowsToolTap: Boolean get() = !selectionActive

        fun afterUnlinkedTap(rawX: Float, rawY: Float, action: () -> Unit) {
            if (measuredUpdatePending) return
            val binding = measuredBinding
            val origin = IntArray(2).also(::getLocationOnScreen)
            val x = rawX - origin[0]
            val y = rawY - origin[1]
            // The generated page is not zoomable. Convert its view pixels to CSS coordinates.
            evaluateJavascript("""
                (() => {
                    const scale = window.devicePixelRatio;
                    const hit = document.elementFromPoint($x / scale, $y / scale);
                    return !!hit && !hit.closest('a[href]') && window.getSelection().isCollapsed;
                })()
            """.trimIndent()) { result ->
                if (result == "true" && isAttachedToWindow && measuredBinding === binding &&
                    !measuredUpdatePending && allowsToolTap) action()
            }
        }

        var onSourceOffset: ((Int) -> Unit)? = null
        var onHighlight: ((Int, Int, PdfMarkStyle?) -> Unit)? = null
        var onAddNote: ((Int, Int) -> Unit)? = null
        var onTranslate: ((Int, Int) -> Unit)? = null
        var onFind: ((Int, Int) -> Unit)? = null
        var onGlossary: ((Int, Int) -> Unit)? = null
        var onCopyWithSource: ((Int, Int) -> Unit)? = null

        fun canPanColumns(direction: Int): Boolean {
            if (authoredScroll) {
                // The WebView root is stationary while the inner reading columns scroll.
                val panning = authoredColumnPanning ?: return true
                return if (direction < 0) panning.left else panning.right
            }
            // WebView can expose a fractional CSS pixel as a physical scroll range.
            val rounding = kotlin.math.ceil(resources.displayMetrics.density).toInt()
            return (!measuredLeaf || computeHorizontalScrollRange() - computeHorizontalScrollExtent() > rounding) &&
                canScrollHorizontally(direction)
        }

        override fun startActionMode(callback: ActionMode.Callback, type: Int): ActionMode? {
            if (measuredUpdatePending) return null
            if (type != ActionMode.TYPE_FLOATING ||
                (onHighlight == null && onAddNote == null && onTranslate == null && onFind == null && onGlossary == null && onCopyWithSource == null)) {
                return super.startActionMode(callback, type)
            }
            val wrapper = object : ActionMode.Callback2() {
                override fun onCreateActionMode(mode: ActionMode, menu: Menu): Boolean {
                    if (!callback.onCreateActionMode(mode, menu)) return false
                    if (onHighlight != null) {
                        menu.add(Menu.NONE, HIGHLIGHT_SELECTION, Menu.NONE, R.string.highlight_selection)
                            .setShowAsAction(MenuItem.SHOW_AS_ACTION_IF_ROOM)
                        menu.add(Menu.NONE, HIGHLIGHT_STYLE_SELECTION, Menu.NONE, R.string.annotation_style)
                    }
                    if (onAddNote != null) addSelectionNoteAction(menu)
                    if (onTranslate != null) {
                        menu.add(Menu.NONE, TRANSLATE_SELECTION, Menu.NONE, R.string.translate)
                            .setShowAsAction(MenuItem.SHOW_AS_ACTION_IF_ROOM)
                    }
                    if (onFind != null) menu.add(Menu.NONE, FIND_SELECTION, Menu.NONE, R.string.find_in_book)
                    if (onGlossary != null) menu.add(Menu.NONE, GLOSSARY_SELECTION, Menu.NONE, R.string.glossary_definition)
                    if (onCopyWithSource != null) addCopyWithSourceAction(menu)
                    selectionActionMode = mode
                    return true
                }

                override fun onPrepareActionMode(mode: ActionMode, menu: Menu): Boolean =
                    callback.onPrepareActionMode(mode, menu)

                override fun onActionItemClicked(mode: ActionMode, item: MenuItem): Boolean {
                    val action: (Int, Int) -> Unit = when (item.itemId) {
                        HIGHLIGHT_SELECTION, HIGHLIGHT_STYLE_SELECTION -> {
                            val highlight = onHighlight ?: return false
                            val chooseStyle = item.itemId == HIGHLIGHT_STYLE_SELECTION
                            val save: (Int, Int) -> Unit = { start, end ->
                                if (highlight === onHighlight) {
                                    if (chooseStyle) chooseAnnotationStyle(context) {
                                        if (highlight === onHighlight) highlight(start, end, it)
                                    }
                                    else highlight(start, end, null)
                                }
                            }
                            save
                        }
                        ADD_SELECTION_NOTE -> {
                            val addNote = onAddNote ?: return false
                            val show: (Int, Int) -> Unit = { start, end ->
                                if (addNote === onAddNote) addNote(start, end)
                            }
                            show
                        }
                        TRANSLATE_SELECTION -> {
                            val translate = onTranslate ?: return false
                            val show: (Int, Int) -> Unit = { start, end ->
                                if (translate === onTranslate) translate(start, end)
                            }
                            show
                        }
                        FIND_SELECTION -> {
                            val find = onFind ?: return false
                            val show: (Int, Int) -> Unit = { start, end -> if (find === onFind) find(start, end) }
                            show
                        }
                        GLOSSARY_SELECTION -> {
                            val glossary = onGlossary ?: return false
                            val show: (Int, Int) -> Unit = { start, end -> if (glossary === onGlossary) glossary(start, end) }
                            show
                        }
                        COPY_SELECTION_WITH_SOURCE -> {
                            val copy = onCopyWithSource ?: return false
                            val useSelection: (Int, Int) -> Unit = { start, end ->
                                if (copy === onCopyWithSource) copy(start, end)
                            }
                            useSelection
                        }
                        else -> return callback.onActionItemClicked(mode, item)
                    }
                    evaluateJavascript(verticalSelectionScript) { result ->
                        if (!isAttachedToWindow || measuredUpdatePending) {
                            return@evaluateJavascript
                        }
                        val range = runCatching { org.json.JSONArray(result) }.getOrNull()
                        if (range?.length() == 2) {
                            mode.finish()
                            action(range.optInt(0, -1), range.optInt(1, -1))
                        }
                    }
                    return true
                }

                override fun onDestroyActionMode(mode: ActionMode) {
                    if (selectionActionMode === mode) selectionActionMode = null
                    callback.onDestroyActionMode(mode)
                }

                override fun onGetContentRect(mode: ActionMode, view: View, outRect: Rect) {
                    if (callback is ActionMode.Callback2) callback.onGetContentRect(mode, view, outRect)
                    else super.onGetContentRect(mode, view, outRect)
                }
            }
            return super.startActionMode(wrapper, type)
        }

        private var userPanned = false
        private var activeTouch = false
        private var touchStartX = 0f
        private var touchStartY = 0f

        override fun onTouchEvent(event: MotionEvent): Boolean {
            if (measuredUpdatePending) return true
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    activeTouch = true
                    touchStartX = event.x
                    touchStartY = event.y
                }
                MotionEvent.ACTION_MOVE -> if (activeTouch && readyForPageTurn && !userPanned) {
                    val horizontal = kotlin.math.abs(event.x - touchStartX)
                    val vertical = kotlin.math.abs(event.y - touchStartY)
                    userPanned = horizontal > maxOf(vertical, ViewConfiguration.get(context).scaledTouchSlop.toFloat())
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> activeTouch = false
            }
            return super.onTouchEvent(event)
        }

        override fun performAccessibilityAction(action: Int, arguments: Bundle?): Boolean {
            if (readyForPageTurn && action in arrayOf(
                    android.view.accessibility.AccessibilityNodeInfo.ACTION_SCROLL_FORWARD,
                    android.view.accessibility.AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD,
                    android.view.accessibility.AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_LEFT.id,
                    android.view.accessibility.AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_RIGHT.id
                )) userPanned = true
            return super.performAccessibilityAction(action, arguments)
        }

        private var scrollRevision = 0
        private var sampledScrollRevision = 0
        private val captureOffset = Runnable {
            val revision = scrollRevision
            if (readyForPageTurn && isAttachedToWindow) {
                evaluateJavascript(verticalVisibleOffsetScript) { value ->
                    if (revision == scrollRevision && isAttachedToWindow) {
                        sampledScrollRevision = revision
                        value?.toIntOrNull()?.let { onSourceOffset?.invoke(it) }
                    }
                }
            }
        }

        fun suspendSourceSampling() {
            activeTouch = false
            userPanned = false
            scrollRevision++
            sampledScrollRevision = scrollRevision
            removeCallbacks(captureOffset)
        }

        fun settleSourceBeforeReflow(isCurrent: () -> Boolean, reflow: () -> Unit) {
            val needsSample = userPanned && sampledScrollRevision != scrollRevision && readyForPageTurn
            suspendSourceSampling()
            if (!needsSample) {
                reflow()
                return
            }
            val revision = scrollRevision
            evaluateJavascript(verticalVisibleOffsetScript) { value ->
                if (revision != scrollRevision || !isAttachedToWindow || !isCurrent()) return@evaluateJavascript
                value?.toIntOrNull()?.let { onSourceOffset?.invoke(it) }
                reflow()
            }
        }

        override fun onScrollChanged(x: Int, y: Int, oldX: Int, oldY: Int) {
            super.onScrollChanged(x, y, oldX, oldY)
            if (!authoredScroll && x != oldX) queueVisibleSourceSample()
        }

        private fun queueVisibleSourceSample() {
            if (!readyForPageTurn || !userPanned || !isAttachedToWindow) return
            scrollRevision++
            removeCallbacks(captureOffset)
            postDelayed(captureOffset, 240)
        }

        fun showReadingStart(offset: Int?, requestId: Long, isCurrent: () -> Boolean = { true },
                             restoreEnd: Boolean = false, onReady: () -> Unit = {}) {
            fun ready() {
                if (isAttachedToWindow && isCurrent()) {
                    readyForPageTurn = true
                    if (atColumnEnd) onColumnEndChanged?.invoke()
                    onReady()
                }
            }
            postVisualStateCallback(requestId, object : VisualStateCallback() {
                override fun onComplete(requestId: Long) {
                    if (!isAttachedToWindow || !isCurrent()) return
                    if (authoredScroll) {
                        evaluateJavascript(verticalRestoreAuthoredAnchorScript(rightToLeft, restoreEnd)) {
                            ready()
                        }
                    } else if (offset != null && offset > 0) {
                        evaluateJavascript(verticalRestoreOffsetScript(offset)) { result ->
                            if (!isAttachedToWindow || !isCurrent()) return@evaluateJavascript
                            result?.toDoubleOrNull()?.takeIf(Double::isFinite)?.let {
                                scrollBy((it * width).roundToInt(), 0)
                            }
                            ready()
                        }
                    } else {
                        if (rightToLeft) {
                            scrollTo((computeHorizontalScrollRange() - computeHorizontalScrollExtent()).coerceAtLeast(0), 0)
                        }
                        ready()
                    }
                }
            })
        }

        override fun onDetachedFromWindow() {
            suspendSourceSampling()
            super.onDetachedFromWindow()
            Handler(Looper.getMainLooper()).post { if (!isAttachedToWindow) destroy() }
        }
    }

    private fun suspendVerticalReadingSample() {
        val activeLeaf = (readerBody as? FrameLayout)?.getChildAt(0) as? VerticalPublicationWebView
        activeLeaf?.suspendSourceSampling()
    }

    private data class VerticalPublicationText(
        val text: String, val writing: EpubWriting, val spans: List<EpubVerticalSpan>,
        val links: List<EpubInlineLink>, val images: List<NativeDocument.Illustration>,
        val notes: List<EpubVerticalNote> = emptyList(), val languages: List<EpubLanguageSpan> = emptyList()
    )

    private data class VerticalMeasuredBinding(
        val book: Epub, val range: IntRange, val style: VerticalReaderStyle, val generation: Long
    )

    private class VerticalDocumentUpdate(
        val leaf: VerticalPublicationWebView, val generation: Long, val isCurrent: () -> Boolean,
        val finished: (Boolean) -> Unit
    )

    private data class VerticalReaderStyle(
        val ink: String, val paper: String, val linkColor: String, val font: String,
        val size: Int, val spacing: Int, val margin: Int, val bold: Boolean, val languageTag: String?
    ) {
        fun html(content: VerticalPublicationText, paged: Boolean, marks: List<TextHighlight> = emptyList(),
                 search: List<TextHighlight> = emptyList(), chapterBreaks: Set<Int> = emptySet(),
                 scrollAnchor: Int? = null, inspectImages: Boolean = false): String = verticalPublicationHTML(
            content.text, content.writing, content.spans, content.links, content.images, ::verticalAssetURL,
            ink, paper, linkColor, font, size, spacing, margin, bold, marks, search, paged, chapterBreaks, scrollAnchor,
            inspectImages = inspectImages, notes = content.notes, languageTag = languageTag, languages = content.languages)
    }

    private fun verticalReaderStyle(): VerticalReaderStyle {
        val preset = typographyPreset()
        val font = when (readerFont(preset)) {
            ReaderFont.SERIF -> "serif"
            ReaderFont.MONOSPACED -> "monospace"
            ReaderFont.SANS_SERIF -> "sans-serif"
        }
        return VerticalReaderStyle("#%06x".format(palette.ink and 0xffffff), "#%06x".format(palette.paper and 0xffffff),
            "#%06x".format(palette.accent and 0xffffff),
            font, preferences.getInt(ReaderDisplaySettings.FONT_SIZE_KEY, 21),
            preferences.getInt(preset.key("reader_line_spacing"), preset.spacing),
            preferences.getInt(preset.key("reader_side_margin"), preset.margin),
            preferences.getBoolean(preset.key("reader_bold"), preset.bold),
            (document as? Epub)?.commonChapterLocale?.toLanguageTag())
    }

    private fun verticalScreenContent(source: EpubScreenSource, start: Int, end: Int, writing: EpubWriting) =
        VerticalPublicationText(source.slice(start, end), writing, source.verticalSpans(start, end),
            source.links(start, end).map { it.target.copy(start = it.start - start, end = it.end - start) },
            source.figures(start, end).map {
                NativeDocument.Illustration(it.start - start, it.resource, it.description, it.end - it.start)
            }, languages = source.languages(start, end))

    private fun verticalPageNotes(book: Epub, owner: Book?, index: Int): List<EpubVerticalNote> {
        if (owner == null || !supportsTextSelectionNotes(book)) return emptyList()
        val text = book.text(index)
        return library.textNoteAnchors(owner.id, index).filter { it.mark.matches(text) }.map { anchor ->
            EpubVerticalNote(anchor.mark.start, anchor.mark.end, anchor,
                getString(R.string.annotation_open_selection_note, anchor.mark.quote.trim().take(80)))
        }.sortedBy { it.end - it.start }
    }

    private fun verticalScreenNotes(book: Epub, owner: Book?, source: EpubScreenSource, start: Int, end: Int): List<EpubVerticalNote> {
        if (owner == null) return emptyList()
        val first = source.position(start)?.first ?: return emptyList()
        val last = source.position(end - 1)?.first ?: first
        return buildList {
            for (page in first..last) {
                val base = source.base(page) ?: continue
                for (note in verticalPageNotes(book, owner, page)) {
                    val low = maxOf(start, base + note.start)
                    val high = minOf(end, base + note.end)
                    if (low < high) add(note.copy(start = low - start, end = high - start))
                }
            }
        }.sortedBy { it.end - it.start }
    }

    private fun loadVerticalPublication(view: WebView, book: Epub, path: String, html: String,
                                        content: VerticalPublicationText, allowLinks: Boolean,
                                        thumbnail: Boolean = false, ready: () -> Unit) {
        val pageURL = "$VERTICAL_PUBLICATION_ORIGIN/$path"
        // Only generated markup is navigable. Its CSP blocks document scripts.
        view.settings.javaScriptEnabled = !thumbnail
        view.settings.allowFileAccess = false
        view.settings.allowContentAccess = false
        view.settings.setSupportZoom(false)
        view.isVerticalScrollBarEnabled = false
        view.webViewClient = verticalPublicationClient(book, content, allowLinks, pageURL, html) {
            if (thumbnail) ready() else finishVerticalPublication(it, ready = ready)
        }
        view.loadUrl(pageURL)
    }

    private fun finishVerticalPublication(view: WebView, isCurrent: () -> Boolean = { true }, ready: () -> Unit) {
        if (!view.isAttachedToWindow || !isCurrent()) return
        view.evaluateJavascript(verticalFitUprightGroupsScript) {
            if (!view.isAttachedToWindow || !isCurrent()) return@evaluateJavascript
            ready()
            // A service may have queried these leaves before the current page could be drawn.
            view.postVisualStateCallback(0, object : WebView.VisualStateCallback() {
                override fun onComplete(requestId: Long) {
                    if (!view.isAttachedToWindow || !isCurrent()) return
                    view.parent?.notifySubtreeAccessibilityStateChanged(
                        view, view, AccessibilityEvent.CONTENT_CHANGE_TYPE_SUBTREE)
                }
            })
        }
    }

    private fun verticalPublicationClient(
        book: Epub, content: VerticalPublicationText, allowLinks: Boolean, pageURL: String? = null,
        html: String? = null, generation: Long? = null, onLoad: ((WebView) -> Unit)? = null
    ): WebViewClient {
        val host = "seareader-publication.invalid"
        val assets = content.images.mapTo(mutableSetOf()) { it.resource }
        val linkPath = if (generation == null) listOf("vertical-link") else listOf("vertical-link", generation.toString())
        val artworkPath = if (generation == null) listOf("vertical-illustration") else listOf("vertical-illustration", generation.toString())
        val notePath = if (generation == null) listOf("vertical-note") else listOf("vertical-note", generation.toString())
        val noteOwner = current?.id
        return object : WebViewClient() {
            override fun onPageFinished(view: WebView, url: String) {
                if (url == pageURL) onLoad?.invoke(view)
            }

            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse {
                val url = request.url
                if (request.isForMainFrame && html != null && url.toString() == pageURL) {
                    return WebResourceResponse("text/html", "UTF-8", ByteArrayInputStream(html.toByteArray(Charsets.UTF_8)))
                }
                val resource = url.path?.removePrefix("/")
                if (url.scheme == "https" && url.host == host && url.port == -1 && resource != null && resource in assets) {
                    book.fixedResource(resource)?.let { (type, bytes) ->
                        return WebResourceResponse(type, null, ByteArrayInputStream(bytes))
                    }
                }
                return WebResourceResponse("text/plain", "UTF-8", 403, "Forbidden", emptyMap(), ByteArrayInputStream(byteArrayOf()))
            }

            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                val url = request.url
                val leaf = view as? VerticalPublicationWebView
                val currentGeneration = leaf?.measuredBinding?.generation ?: 0L
                val bound = currentGeneration == (generation ?: 0L) &&
                    (generation == null || leaf != null && leaf.isAttachedToWindow && !leaf.measuredUpdatePending && document === book)
                if (allowLinks && request.isForMainFrame && request.hasGesture() && url.scheme == "https" &&
                    url.host == host && url.port == -1 && bound) {
                    val index = url.lastPathSegment?.toIntOrNull() ?: return true
                    when (url.pathSegments.dropLast(1)) {
                        linkPath -> content.links.getOrNull(index)?.let(::openInlineLink)
                        artworkPath -> if (leaf != null && !leaf.selectionActive && !leaf.measuredUpdatePending) {
                            content.images.getOrNull(index)?.let { openReaderIllustration(book, it.resource, it.description, leaf) }
                        }
                        notePath -> if (leaf != null && leaf.isAttachedToWindow && !leaf.selectionActive &&
                            !leaf.measuredUpdatePending && document === book) {
                            val owner = current?.takeIf { it.id == noteOwner } ?: return true
                            val anchor = content.notes.getOrNull(index)?.anchor ?: return true
                            val entry = library.textNote(owner.id, anchor) ?: return true
                            inlineReaderActionActivated = true
                            showTextAnnotationDetails(owner, book, entry, inline = true)
                        }
                    }
                }
                return true
            }
        }
    }

    private fun updateVerticalPublication(book: Epub, content: VerticalPublicationText, markup: String,
                                          update: VerticalDocumentUpdate, ready: () -> Unit) {
        if (!update.isCurrent()) return
        val leaf = update.leaf
        val pageURL = leaf.url?.takeIf { it.startsWith("$VERTICAL_PUBLICATION_ORIGIN/vertical-screen/") }
        if (pageURL == null) {
            update.finished(false)
            return
        }
        // Keep the existing document and its CSP. Only generated, escaped publication markup enters the template.
        leaf.webViewClient = verticalPublicationClient(book, content, allowLinks = true, generation = update.generation)
        val script = """
            (() => {
                if (location.href !== ${JSONObject.quote(pageURL)} || document.readyState !== "complete" ||
                    !document.body || !window.getSelection().isCollapsed) return false;
                const template = document.createElement("template");
                template.innerHTML = ${JSONObject.quote(markup)};
                document.body.replaceChildren(template.content);
                return true;
            })()
        """.trimIndent()
        leaf.evaluateJavascript(script) { result ->
            if (!update.isCurrent()) return@evaluateJavascript
            if (result == "true") finishVerticalPublication(leaf, update.isCurrent, ready)
            else update.finished(false)
        }
    }

    private fun releaseVerticalMeasurement() {
        val probe = verticalMeasurementView ?: return
        verticalMeasurementView = null
        // A viewport callback can arrive while the decor is still walking its children.
        Handler(Looper.getMainLooper()).post {
            (probe.parent as? ViewGroup)?.removeView(probe)
            probe.destroy()
        }
    }

    private fun measureVerticalChapter(request: TextPageMeasurement, book: Epub, source: EpubScreenSource,
                                       style: VerticalReaderStyle, chapter: IntRange, writing: EpubWriting): IntArray {
        val content = verticalScreenContent(source, chapter.first, chapter.last + 1, writing)
        val html = style.html(content, paged = true)
        val result = CompletableFuture<IntArray>()
        runOnUiThread load@ {
            if (requestedTextMeasurement !== request || document !== book || isFinishing || isDestroyed) {
                result.cancel(false)
                return@load
            }
            val probe = WebView(this).apply {
                alpha = 0f
                importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
                isFocusable = false
                isHorizontalScrollBarEnabled = false
            }
            verticalMeasurementView = probe
            // The decor survives reader page and toolbar rebuilds while this chapter is measuring.
            (window.decorView as ViewGroup).addView(probe, 0, FrameLayout.LayoutParams(request.leafWidth, request.leafHeight))
            loadVerticalPublication(probe, book, "vertical-measure/${chapter.first}", html, content, allowLinks = false) {
                if (verticalMeasurementView !== probe) return@loadVerticalPublication
                // Range geometry computes layout in the loaded DOM. The transparent probe
                // does not need to wait for a compositor frame before measuring.
                probe.evaluateJavascript(verticalScreenStartsScript) { value ->
                    if (verticalMeasurementView !== probe) return@evaluateJavascript
                    val boundaries = runCatching {
                        val starts = JSONArray(value)
                        IntArray(starts.length()) { starts.getInt(it) }
                    }
                    releaseVerticalMeasurement()
                    boundaries.fold(result::complete, result::completeExceptionally)
                }
            }
        }
        try {
            val starts = result.get(90, TimeUnit.SECONDS)
            check(starts.firstOrNull() == 0)
            check((1 until starts.size).all { starts[it] > starts[it - 1] && starts[it] < content.text.length })
            val graphemes = android.icu.text.BreakIterator.getCharacterInstance(Locale.ROOT).apply { setText(content.text) }
            return starts.map { if (graphemes.isBoundary(it)) it else graphemes.preceding(it) }.distinct().toIntArray()
        } finally {
            if (!result.isDone) {
                result.cancel(false)
                runOnUiThread { if (requestedTextMeasurement === request) releaseVerticalMeasurement() }
            }
        }
    }

    private fun authoredVerticalScroll(book: Epub, pages: IntRange, restoreEnd: Boolean, onOffsetChanged: () -> Unit): View {
        val source = checkNotNull(book.screenText)
        val start = checkNotNull(source.base(pages.first))
        val end = source.base(pages.last + 1) ?: source.length
        val anchor = checkNotNull(source.offset(page, readerSourceOffset)) - start
        val breaks = source.chapters.asSequence()
            .map(IntRange::first).filter { it > start && it < end }.map { it - start }.toSet()
        return verticalScreenLeaf(book, source, start, end, book.writing(page), chapterBreaks = breaks,
            scrollAnchor = anchor, restoreEnd = restoreEnd, onOffsetChanged = onOffsetChanged)
    }

    private fun verticalScreenLeaf(
        book: Epub, source: EpubScreenSource, start: Int, end: Int, writing: EpubWriting,
        chapterBreaks: Set<Int> = emptySet(), scrollAnchor: Int? = null, thumbnail: Boolean = false,
        restoreEnd: Boolean = false, onOffsetChanged: () -> Unit = {}, rebind: VerticalDocumentUpdate? = null
    ): View {
        val paged = scrollAnchor == null
        val localBook = current
        val content = verticalScreenContent(source, start, end, writing).copy(
            notes = if (thumbnail) emptyList() else verticalScreenNotes(book, localBook, source, start, end))
        val marks = localBook?.let { owner ->
            if (paged) source.localMarks(start, end) { library.highlights(owner.id, it) }
            else library.highlights(owner.id).groupBy(TextHighlight::page).let { byPage ->
                source.localMarks(start, end) { byPage[it].orEmpty() }
            }
        }.orEmpty()
        val matchingPages = textSearchMatch.groupBy(TextHighlight::page)
        val matches = source.localMarks(start, end) { matchingPages[it].orEmpty() }
        val style = verticalReaderStyle()
        val html = if (rebind == null) style.html(content, paged, marks, matches, chapterBreaks, scrollAnchor,
            inspectImages = !thumbnail)
        else verticalPublicationBodyHTML(content.text, content.spans, content.links, content.images,
            ::verticalAssetURL, marks, matches, paged, chapterBreaks, scrollAnchor, linkGeneration = rebind.generation,
            inspectImages = true, notes = content.notes, languages = content.languages, languageTag = style.languageTag)
        if (thumbnail) return WebView(this).apply {
            isHorizontalScrollBarEnabled = false
            setBackgroundColor(palette.paper)
            loadVerticalPublication(this, book, "vertical-thumbnail/$start", html, content,
                allowLinks = false, thumbnail = true) {}
        }
        return (rebind?.leaf ?: VerticalPublicationWebView(this, writing == EpubWriting.RIGHT,
            measuredLeaf = paged, authoredScroll = !paged)).apply {
            if (rebind != null) beginMeasuredUpdate()
            hasIllustrations = content.images.isNotEmpty()
            hasInlineNotes = content.notes.isNotEmpty()
            if (paged) measuredBinding = VerticalMeasuredBinding(book, start until end, style, rebind?.generation ?: 0)
            isHorizontalScrollBarEnabled = !paged
            setBackgroundColor(palette.paper)
            if (!paged && end == source.length) onColumnEndChanged = {
                if (document === book && parent === readerBody) onOffsetChanged()
            }
            if (!paged) onSourceOffset = saveOffset@ { local ->
                if (document !== book || (readerBody as? FrameLayout)?.getChildAt(0) !== this ||
                    local !in content.text.indices) return@saveOffset
                val (sourcePage, offset) = source.position(start + local) ?: return@saveOffset
                if (page != sourcePage || readerSourceOffset != offset) {
                    recordPage(sourcePage, offset)
                    onOffsetChanged()
                }
            }
            if (localBook != null) onHighlight = save@ { lower, upper, markStyle ->
                if (document !== book || current?.id != localBook.id || lower !in content.text.indices ||
                    upper <= lower || upper > content.text.length) return@save
                val segments = source.highlights(start + lower, start + upper)
                if (segments.any { it.quote.isNotBlank() }) {
                    runCatching { library.saveTextSelection(localBook.id, segments, markStyle) }
                        .onSuccess { showReader() }
                        .onFailure { alert(getString(R.string.annotations), getString(R.string.annotation_save_failed)) }
                }
            }
            if (localBook != null) onAddNote = note@ { lower, upper ->
                if (document !== book || current?.id != localBook.id || lower !in content.text.indices ||
                    upper <= lower || upper > content.text.length) return@note
                addTextSelectionNote(localBook, source.highlights(start + lower, start + upper), inlineSource = true)
            }
            onTranslate = translate@ { lower, upper ->
                if (document !== book || lower !in content.text.indices || upper <= lower || upper > content.text.length) return@translate
                val selected = content.text.substring(lower, upper)
                if (selected.isNotBlank()) showTranslation(selected)
            }
            onFind = find@ { lower, upper ->
                if (document !== book || lower !in content.text.indices || upper <= lower || upper > content.text.length) return@find
                submitReaderFind(book, content.text.substring(lower, upper))
            }
            onGlossary = if (book.glossary.isEmpty()) null else glossary@ { start, end ->
                if (document !== book || start !in content.text.indices || end <= start || end > content.text.length) return@glossary
                showGlossary(book, content.text.substring(start, end))
            }
            if (localBook != null) onCopyWithSource = copy@ { lower, upper ->
                if (document !== book || lower !in content.text.indices || upper <= lower || upper > content.text.length) return@copy
                copySelectionWithSource(book, localBook, source.highlights(start + lower, start + upper))
            }
            val path = if (paged) "vertical-screen" else "vertical-scroll"
            if (rebind == null) {
                loadVerticalPublication(this, book, "$path/$start", html, content, allowLinks = true) {
                    showReadingStart(scrollAnchor, start.toLong(), restoreEnd = restoreEnd) {
                        if (paged && content.text.any { !it.isWhitespace() && it != '\uFFFC' && it != '\u200B' }) {
                            inspectReadingAccessibility(book, start until end) {
                                document === book && parent === (readerBody as? FrameLayout)?.getChildAt(0)
                            }
                        }
                    }
                }
            } else {
                updateVerticalPublication(book, content, html, rebind) {
                    showReadingStart(scrollAnchor, rebind.generation, rebind.isCurrent) { rebind.finished(true) }
                }
            }
        }
    }

    private fun verticalPublicationLeaf(book: Epub, index: Int, continuous: Boolean, onOffsetChanged: () -> Unit): View {
        val text = book.text(index)
        val localBook = current
        val content = VerticalPublicationText(text, book.writing(index), book.verticalSpans(index), book.links(index),
            book.illustrations(index), verticalPageNotes(book, localBook, index), book.languages(index))
        val html = verticalReaderStyle().html(content, paged = false,
            marks = localBook?.let { library.highlights(it.id, index) }.orEmpty(),
            search = textSearchMatch.filter { it.page == index }, inspectImages = true)
        return VerticalPublicationWebView(this, content.writing == EpubWriting.RIGHT).apply {
            hasIllustrations = content.images.isNotEmpty()
            hasInlineNotes = content.notes.isNotEmpty()
            if (localBook != null) {
                onHighlight = saveHighlight@ { start, end, markStyle ->
                    if (document !== book || current?.id != localBook.id || start !in text.indices ||
                        end <= start || end > text.length || text.substring(start, end).isBlank()) return@saveHighlight
                    try {
                        library.saveHighlight(localBook.id, index, start, end, text, markStyle)
                        showReader()
                    } catch (_: Exception) {
                        alert(getString(R.string.annotations), getString(R.string.annotation_save_failed))
                    }
                }
                onAddNote = note@ { start, end ->
                    if (document !== book || current?.id != localBook.id || start !in text.indices ||
                        end <= start || end > text.length) return@note
                    addTextSelectionNote(localBook, listOf(TextHighlight(index, start, end, text.substring(start, end))), inlineSource = true)
                }
                if (book.isReflowable(index)) onCopyWithSource = copy@ { start, end ->
                    if (document !== book || start !in text.indices || end <= start || end > text.length) return@copy
                    copySelectionWithSource(book, localBook, index, start, text.substring(start, end))
                }
            }
            onTranslate = translate@ { start, end ->
                if (document !== book || start !in text.indices || end <= start || end > text.length) return@translate
                val selected = text.substring(start, end)
                if (selected.isNotBlank()) showTranslation(selected)
            }
            onFind = find@ { start, end ->
                if (document !== book || start !in text.indices || end <= start || end > text.length) return@find
                submitReaderFind(book, text.substring(start, end))
            }
            onGlossary = if (book.glossary.isEmpty()) null else glossary@ { start, end ->
                if (document !== book || start !in text.indices || end <= start || end > text.length) return@glossary
                showGlossary(book, text.substring(start, end))
            }
            onSourceOffset = saveOffset@ { raw ->
                if (document !== book || page != index || raw !in text.indices) return@saveOffset
                val offset = if (raw > 0 && text[raw].isLowSurrogate() && text[raw - 1].isHighSurrogate()) raw - 1 else raw
                if (readerSourceOffset != offset) {
                    recordPage(index, offset)
                    onOffsetChanged()
                }
            }
            setBackgroundColor(palette.paper)
            if (continuous) {
                layoutParams = AbsListView.LayoutParams(-1, maxOf(readerBody?.height ?: 0, dp(480)))
                var x = 0f
                var y = 0f
                setOnTouchListener { view, motion ->
                    when (motion.actionMasked) {
                        MotionEvent.ACTION_DOWN -> { x = motion.x; y = motion.y }
                        MotionEvent.ACTION_MOVE -> if (kotlin.math.abs(motion.x - x) >
                            maxOf(dp(10).toFloat(), kotlin.math.abs(motion.y - y))) {
                            view.parent?.requestDisallowInterceptTouchEvent(true)
                        }
                    }
                    false
                }
            }
            loadVerticalPublication(this, book, "vertical-page/$index", html, content, allowLinks = true) {
                val offset = readerSourceOffset?.takeIf { page == index && it in text.indices }
                showReadingStart(offset, index.toLong())
            }
        }
    }

    private fun readerTextBlock(directions: ReaderDirectionMarks, padded: Boolean, measured: Boolean = false,
                                languages: List<EpubLanguageSpan> = emptyList()) =
        ReaderTextBlock(this, directions, languages) { readerTextSelection?.finish() }.apply {
            textSize = preferences.getInt(ReaderDisplaySettings.FONT_SIZE_KEY, 21).toFloat()
            setTextColor(palette.ink)
            configureReaderText(this, padded, measured)
            if (!directions.isEmpty) textDirection = View.TEXT_DIRECTION_FIRST_STRONG_LTR
        }

    private fun configureReaderText(field: TextView, padded: Boolean, measured: Boolean = false) {
        val preset = typographyPreset()
        val bold = preferences.getBoolean(preset.key("reader_bold"), preset.bold)
        field.setTypeface(readerFont(preset).typeface, if (bold) Typeface.BOLD else Typeface.NORMAL)
        field.gravity = Gravity.TOP
        field.setLineSpacing(dp(preferences.getInt(preset.key("reader_line_spacing"), preset.spacing)).toFloat(), 1f)
        if (padded) {
            val margin = dp(preferences.getInt(preset.key("reader_side_margin"), preset.margin))
            field.setPadding(margin, dp(30), margin, dp(30))
        }
        if (measured) {
            field.includeFontPadding = false
            field.textDirection = View.TEXT_DIRECTION_FIRST_STRONG_LTR
            field.breakStrategy = android.graphics.text.LineBreaker.BREAK_STRATEGY_SIMPLE
            field.hyphenationFrequency = android.text.Layout.HYPHENATION_FREQUENCY_NONE
            if (Build.VERSION.SDK_INT >= 28) field.setFallbackLineSpacing(false)
        }
    }

    private fun measuredTextLeaf(doc: NativeDocument, pages: MeasuredTextPages, start: Int, end: Int,
                                 thumbnail: Boolean = false): View {
        val source = (doc as? Epub)?.screenText
        val writing = source?.writingAt(start)
        if (doc is Epub && source != null && writing != null && writing != EpubWriting.HORIZONTAL) {
            return verticalScreenLeaf(doc, source, start, end, writing, thumbnail = thumbnail)
        }
        val figures = source?.figures(start, end).orEmpty()
        if (figures.isEmpty()) return measuredTextBlock(doc, start, end, padded = true, thumbnail = thumbnail)
        return column().apply {
            val preset = typographyPreset()
            val margin = dp(preferences.getInt(preset.key("reader_side_margin"), preset.margin))
            setPadding(margin, dp(30), margin, dp(30))
            var cursor = start
            for (figure in figures) {
                if (cursor < figure.start) addView(measuredTextBlock(doc, cursor, figure.start, padded = false, thumbnail = thumbnail),
                    LinearLayout.LayoutParams(-1, -2))
                addView(readerIllustration(doc, figure.resource, figure.description, thumbnail),
                    LinearLayout.LayoutParams(-1, checkNotNull(pages.illustrationHeight(figure.start))))
                cursor = figure.end
            }
            if (cursor < end) addView(measuredTextBlock(doc, cursor, end, padded = false, thumbnail = thumbnail),
                LinearLayout.LayoutParams(-1, -2))
        }
    }

    private fun readerIllustration(doc: NativeDocument, resource: String, description: String,
                                   thumbnail: Boolean = false): ImageView {
        val image = if (thumbnail) ImageView(this) else InlineEpubArtworkButton(this)
        return image.apply {
            scaleType = ImageView.ScaleType.FIT_CENTER
            setPadding(0, 0, 0, 0)
            minimumHeight = 0
            minimumWidth = 0
            if (thumbnail) importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
            else contentDescription = description
            isClickable = false
            isFocusable = false
            post {
                if (!isAttachedToWindow || coverWorker.isShutdown) return@post
                coverWorker.execute {
                    val bitmap = doc.illustrationBitmap(resource) ?: return@execute
                    runOnUiThread {
                        if (isAttachedToWindow && document === doc) {
                            setImageBitmap(bitmap)
                            if (!thumbnail) {
                                setOnClickListener { openReaderIllustration(doc, resource, description, this) }
                                isFocusable = true
                            }
                        } else bitmap.recycle()
                    }
                }
            }
        }
    }

    private fun openReaderIllustration(doc: NativeDocument, resource: String, description: String, source: View) {
        if (document !== doc || !source.isAttachedToWindow || isFinishing || isDestroyed ||
            illustrationDialog != null || coverWorker.isShutdown) return
        inlineReaderActionActivated = true
        val hadFocus = source.hasFocus()
        val dialog = EpubIllustrationDialog(this, description, palette.paper, palette.ink, palette.accent)
        illustrationDialog = dialog
        dialog.setOnDismissListener {
            if (illustrationDialog === dialog) illustrationDialog = null
            if (hadFocus) source.post {
                if (document === doc && source.isShown) source.requestFocus()
            }
        }
        dialog.show()
        coverWorker.execute {
            val bitmap = if (doc is Epub) doc.fixedResource(resource)?.let { (_, bytes) ->
                decodeCoverThumbnail(bytes, maximumPixels = 1800)
            } else doc.illustrationBitmap(resource)
            runOnUiThread {
                if (illustrationDialog === dialog && dialog.isShowing && document === doc) dialog.showArtwork(bitmap)
                else bitmap?.recycle()
            }
        }
    }

    private fun measuredTextBlock(doc: NativeDocument, start: Int, end: Int, padded: Boolean, thumbnail: Boolean): TextView {
        val epub = (doc as? Epub)?.screenText
        // A terminal newline belongs to the source range but must not add a blank screen line.
        val text = epub?.slice(start, end) ?: checkNotNull(doc.plainTextSource).substring(start, end)
        val body = text.removeSuffix("\n").removeSuffix("\r")
        val bodyEnd = start + body.length
        val links = epub?.links(start, bodyEnd).orEmpty()
        val book = current
        fun decorated() = (epub?.styled(start, bodyEnd) ?: SpannableString(body)).apply {
            val inlineNoteRanges = ArrayList<InlineNoteRange>()
            fun applyMark(mark: TextHighlight, decorate: (Int, Int) -> Unit) {
                val base = measuredBase(doc, mark.page) ?: return
                val low = maxOf(start, base + mark.start)
                val high = minOf(bodyEnd, base + mark.end)
                if (low < high && doc.text(mark.page)?.let(mark::matches) == true) {
                    decorate(low - start, high - start)
                }
            }
            if (book != null) {
                val first = measuredPosition(doc, start)?.first ?: 0
                val last = measuredPosition(doc, end - 1)?.first ?: first
                for (index in first..last) {
                    for (mark in library.highlights(book.id, index)) {
                        applyMark(mark) { low, high -> applyHighlightStyle(mark.style, low, high) }
                    }
                    if (!thumbnail) for (anchor in library.textNoteAnchors(book.id, index)) {
                        applyMark(anchor.mark) { low, high -> inlineNoteRanges.add(InlineNoteRange(anchor, low, high)) }
                    }
                }
            }
            val color = (palette.accent and 0x00ffffff) or 0x55000000
            for (match in textSearchMatch) applyMark(match) { low, high ->
                setSpan(BackgroundColorSpan(color), low, high, Spannable.SPAN_EXCLUSIVE_EXCLUSIVE)
                setSpan(android.text.style.UnderlineSpan(), low, high, Spannable.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
            for (link in links) setSpan(object : ClickableSpan() {
                override fun onClick(widget: View) = openInlineLink(link.target)
                override fun updateDrawState(ds: TextPaint) {
                    ds.color = palette.accent
                    ds.isUnderlineText = true
                }
            }, link.start - start, link.end - start, Spannable.SPAN_EXCLUSIVE_EXCLUSIVE)
            if (book != null) addInlineTextNotes(doc, book, inlineNoteRanges)
        }
        val directions = doc.readerParagraphDirections?.marksFor(start, body) ?: ReaderDirectionMarks.EMPTY
        return readerTextBlock(directions, padded, measured = true, languages = epub?.languages(start, bodyEnd).orEmpty()).apply {
            setSourceText(decorated())
            setTextIsSelectable(true)
            if (links.isNotEmpty() || hasInlineNotes) {
                linksClickable = false
                wireInlineReaderActions(this)
            }
            customSelectionActionModeCallback = object : ActionMode.Callback {
                override fun onCreateActionMode(mode: ActionMode, menu: Menu): Boolean {
                    if (book != null && !doc.textPaginationPending) {
                        menu.add(Menu.NONE, HIGHLIGHT_SELECTION, Menu.NONE, R.string.highlight_selection)
                        menu.add(Menu.NONE, HIGHLIGHT_STYLE_SELECTION, Menu.NONE, R.string.annotation_style)
                        if (supportsTextSelectionNotes(doc)) addSelectionNoteAction(menu)
                    }
                    if (book != null && supportsTextSelectionCitation(doc)) addCopyWithSourceAction(menu)
                    menu.add(Menu.NONE, TRANSLATE_SELECTION, Menu.NONE, R.string.translate)
                    menu.add(Menu.NONE, FIND_SELECTION, Menu.NONE, R.string.find_in_book)
                    if (doc is Epub && doc.glossary.isNotEmpty() && doc.fixedSheets.isEmpty()) {
                        menu.add(Menu.NONE, GLOSSARY_SELECTION, Menu.NONE, R.string.glossary_definition)
                    }
                    readerTextSelection = mode
                    return true
                }

                override fun onPrepareActionMode(mode: ActionMode, menu: Menu) = false

                override fun onActionItemClicked(mode: ActionMode, item: MenuItem): Boolean {
                    if (!isReaderSelectionAction(item.itemId)) return false
                    val first = minOf(selectionStart, selectionEnd)
                    if (first < 0) return true
                    val lower = sourceOffset(first)
                    val upper = sourceOffset(maxOf(selectionStart, selectionEnd))
                    if (upper <= lower || upper > body.length) return true
                    val selected = body.substring(lower, upper)
                    if (selected.isBlank() || openSelectedTextTool(doc, mode, item.itemId, selected)) return true
                    if (book != null) {
                        val marks = epub?.highlights(start + lower, start + upper)
                            ?: doc.textHighlightSegments(start + lower, start + upper)
                        if (item.itemId == COPY_SELECTION_WITH_SOURCE) {
                            mode.finish()
                            copySelectionWithSource(doc, book, marks)
                            return true
                        }
                        if (item.itemId == ADD_SELECTION_NOTE) {
                            mode.finish()
                            if (document === doc && current?.id == book.id && !doc.textPaginationPending) {
                                addTextSelectionNote(book, marks, inlineSource = true)
                            }
                            return true
                        }
                        val save = save@ { style: PdfMarkStyle? ->
                            if (document !== doc || current?.id != book.id) return@save
                            try {
                                library.saveTextSelection(book.id, marks, style)
                                if (style == null) mode.finish()
                                if (isAttachedToWindow) setSourceText(decorated()) else showReader()
                            } catch (_: Exception) {
                                alert(getString(R.string.annotations), getString(R.string.annotation_save_failed))
                            }
                        }
                        if (item.itemId == HIGHLIGHT_STYLE_SELECTION) {
                            mode.finish()
                            chooseAnnotationStyle(this@MainActivity, save)
                        } else save(null)
                    }
                    return true
                }

                override fun onDestroyActionMode(mode: ActionMode) {
                    if (readerTextSelection === mode) readerTextSelection = null
                }
            }
        }
    }

    private fun readerLeaf(
        doc: NativeDocument, index: Int, width: Int, continuous: Boolean, onOffsetChanged: () -> Unit,
        fixedCenter: android.graphics.PointF? = null
    ): View {
        if (doc is Epub) {
            if (canRenderFixedEpub(doc)) return fixedPublicationLeaf(doc, index, width, continuous, fixedCenter = fixedCenter)
            if (doc.writing(index) != EpubWriting.HORIZONTAL && hasReaderWebView) {
                return verticalPublicationLeaf(doc, index, continuous, onOffsetChanged)
            }
        }
        val text = doc.text(index)
        if (text != null) {
            val book = current
            val links = (doc as? Epub)?.links(index).orEmpty()
            val linkColor = palette.accent
            fun decorated(): SpannableString {
                val result = if (book == null) SpannableString(text) else highlightedText(book.id, index, text)
                textSearchMatch.firstOrNull { it.page == index && it.matches(text) }?.let { match ->
                    val color = (palette.accent and 0x00ffffff) or 0x55000000
                    result.setSpan(BackgroundColorSpan(color), match.start, match.end, Spannable.SPAN_EXCLUSIVE_EXCLUSIVE)
                    result.setSpan(android.text.style.UnderlineSpan(), match.start, match.end, Spannable.SPAN_EXCLUSIVE_EXCLUSIVE)
                }
                for (emphasis in doc.emphasis(index)) {
                    result.setSpan(android.text.style.StyleSpan(emphasis.style), emphasis.start, emphasis.end,
                        Spannable.SPAN_EXCLUSIVE_EXCLUSIVE)
                }
                for (link in links) {
                    result.setSpan(object : ClickableSpan() {
                        override fun onClick(widget: View) { openInlineLink(link) }
                        override fun updateDrawState(ds: TextPaint) {
                            ds.color = linkColor
                            ds.isUnderlineText = true
                        }
                    }, link.start, link.end, Spannable.SPAN_EXCLUSIVE_EXCLUSIVE)
                }
                if (book != null && supportsTextSelectionNotes(doc)) {
                    val notes = library.textNoteAnchors(book.id, index).filter { it.mark.matches(text) }
                    result.addInlineTextNotes(doc, book, notes.map { InlineNoteRange(it, it.mark.start, it.mark.end) })
                }
                return result
            }
            var pageContent = decorated()
            val sourceBase = (doc as? Epub)?.paragraphText?.base(index) ?: doc.sourceOffset(index)
            fun textBlock(blockStart: Int, blockEnd: Int, padded: Boolean) = readerTextBlock(
                sourceBase?.let { doc.readerParagraphDirections?.marksFor(it + blockStart, text.subSequence(blockStart, blockEnd)) }
                    ?: ReaderDirectionMarks.EMPTY, padded,
                languages = (doc as? Epub)?.languages(index)?.mapNotNull { it.relativeTo(blockStart, blockEnd) }.orEmpty()
            ).apply {
                tag = blockStart
                fun content() = SpannableString(pageContent.subSequence(blockStart, blockEnd))
                setSourceText(content())
                setTextIsSelectable(true)
                val field = this
                if (hasInlineNotes || links.any { it.start < blockEnd && it.end > blockStart }) {
                    // Keep selection and scrolling independent from short link taps.
                    linksClickable = false
                    wireInlineReaderActions(field)
                }
                customSelectionActionModeCallback = object : ActionMode.Callback {
                    override fun onCreateActionMode(mode: ActionMode, menu: Menu): Boolean {
                        if (book != null) {
                            menu.add(Menu.NONE, HIGHLIGHT_SELECTION, Menu.NONE, R.string.highlight_selection)
                            menu.add(Menu.NONE, HIGHLIGHT_STYLE_SELECTION, Menu.NONE, R.string.annotation_style)
                            if (supportsTextSelectionNotes(doc) && !doc.textPaginationPending) addSelectionNoteAction(menu)
                            if (supportsTextSelectionCitation(doc, index)) addCopyWithSourceAction(menu)
                        }
                        menu.add(Menu.NONE, TRANSLATE_SELECTION, Menu.NONE, R.string.translate)
                        menu.add(Menu.NONE, FIND_SELECTION, Menu.NONE, R.string.find_in_book)
                        if (doc is Epub && doc.glossary.isNotEmpty() && doc.fixedSheets.isEmpty()) {
                            menu.add(Menu.NONE, GLOSSARY_SELECTION, Menu.NONE, R.string.glossary_definition)
                        }
                        readerTextSelection = mode
                        return true
                    }

                    override fun onPrepareActionMode(mode: ActionMode, menu: Menu) = false

                    override fun onActionItemClicked(mode: ActionMode, item: MenuItem): Boolean {
                        if (!isReaderSelectionAction(item.itemId)) return false
                        val selectionStart = minOf(field.selectionStart, field.selectionEnd)
                        if (selectionStart < 0) return true
                        val start = blockStart + sourceOffset(selectionStart)
                        val end = blockStart + sourceOffset(maxOf(field.selectionStart, field.selectionEnd))
                        if (start >= 0 && end > start && end <= blockEnd) {
                            val selected = text.substring(start, end)
                            if (selected.isBlank() || openSelectedTextTool(doc, mode, item.itemId, selected)) return true
                            if (book == null) return false
                            if (item.itemId == COPY_SELECTION_WITH_SOURCE) {
                                mode.finish()
                                copySelectionWithSource(doc, book, index, start, selected)
                                return true
                            }
                            if (item.itemId == ADD_SELECTION_NOTE) {
                                mode.finish()
                                if (document === doc && current?.id == book.id && !doc.textPaginationPending) {
                                    addTextSelectionNote(book, listOf(TextHighlight(index, start, end, selected)), inlineSource = true)
                                }
                                return true
                            }
                            val save = save@ { style: PdfMarkStyle? ->
                                if (document !== doc || current?.id != book.id) return@save
                                try {
                                    library.saveHighlight(book.id, index, start, end, text, style)
                                    if (style == null) mode.finish()
                                    pageContent = decorated()
                                    if (field.isAttachedToWindow) field.setSourceText(content()) else showReader()
                                } catch (_: Exception) {
                                    alert(getString(R.string.annotations), getString(R.string.annotation_save_failed))
                                }
                            }
                            if (item.itemId == HIGHLIGHT_STYLE_SELECTION) {
                                mode.finish()
                                chooseAnnotationStyle(this@MainActivity, save)
                            } else save(null)
                        }
                        return true
                    }

                    override fun onDestroyActionMode(mode: ActionMode) {
                        if (readerTextSelection === mode) readerTextSelection = null
                    }
                }
            }
            val figures = doc.illustrations(index)
            if (figures.isEmpty()) return textBlock(0, text.length, padded = true)
            return column().apply {
                val preset = typographyPreset()
                val margin = dp(preferences.getInt(preset.key("reader_side_margin"), preset.margin))
                setPadding(margin, dp(30), margin, dp(30))
                var offset = 0
                for (figure in figures) {
                    val end = figure.offset.coerceIn(offset, text.length)
                    if (end > offset) addView(textBlock(offset, end, padded = false))
                    val illustration = readerIllustration(doc, figure.resource, figure.description).apply {
                        if (doc is Epub) tag = end
                        adjustViewBounds = true
                        maxHeight = dp(520)
                    }
                    addView(illustration, LinearLayout.LayoutParams(-1, -2))
                    offset = (end + figure.textLength).coerceAtMost(text.length)
                }
                if (offset < text.length) addView(textBlock(offset, text.length, padded = false))
            }
        }
        val image = try { doc.render(index, width) } catch (_: Exception) { null }
        if (image == null) return label(getString(R.string.reader_page_display_failed, index + 1), 16)
        return FixedPageView(this, image, continuous, fixedZoom, ::updateFixedZoom) { view, detailWidth ->
            val file = current?.let(library::file) ?: previewFile
            if (file != null) worker.execute {
                val refined = runCatching {
                    NativeDocument.open(file).use { it.render(index, detailWidth) }
                }.getOrNull()
                if (refined != null) runOnUiThread { view.installDetail(refined, detailWidth) }
            }
        }.apply readerPage@ {
            originalPage = index
            contentDescription = getString(R.string.physical_page, index + 1)
            val book = current
            val file = doc.pdfSource
            if (book != null && file != null) {
                enableSavedAnnotations(palette.paper, palette.ink) { saved ->
                    if (!isAttachedToWindow || document !== doc || current?.id != book.id) {
                        false
                    } else {
                        library.pdfHighlights(book.id, index).firstOrNull { it.bounds == saved.bounds }?.let { mark ->
                            inlineReaderActionActivated = true
                            showPdfAnnotationDetails(book, mark) {
                                if (isAttachedToWindow && current?.id == book.id) {
                                    highlights = library.pdfHighlights(book.id, mark.page)
                                    showSearchMatch(pdfSearchHit?.takeIf { it.page == mark.page }?.bounds.orEmpty(), focus = false)
                                } else refreshReaderLayout()
                            }
                            true
                        } ?: false
                    }
                }
                highlights = library.pdfHighlights(book.id, index)
            }
            if (fixedCenter != null) restoreCenter(fixedCenter)
            pdfSearchHit?.takeIf { it.page == index }?.let { showSearchMatch(it.bounds, focus = fixedCenter == null) }
            if (file != null) {
                onSelectText = { start, end ->
                    cancelReaderFindStep()
                    worker.execute {
                        val selected = runCatching { AndroidPdfSearch.select(file, index, start, end, cacheDir) }.getOrNull()
                        runOnUiThread {
                            if (selected != null && isAttachedToWindow && document === doc) {
                                showSearchMatch(selected.bounds, focus = false)
                                val dialog = AlertDialog.Builder(this@MainActivity)
                                    .setTitle(getString(R.string.pdf_selection, doc.format)).setMessage(selected.text)
                                    .setNegativeButton(getString(R.string.close), null)
                                    .setPositiveButton(R.string.copy_selection) { _, _ ->
                                        getSystemService(ClipboardManager::class.java)
                                            .setPrimaryClip(ClipData.newPlainText(doc.format, selected.text))
                                    }
                                    .setOnDismissListener {
                                        showSearchMatch(pdfSearchHit?.takeIf { it.page == index }?.bounds.orEmpty(), focus = false)
                                    }
                                if (book != null) {
                                    dialog.setNeutralButton(R.string.mark_selection) { _, _ ->
                                        chooseAnnotationStyle(this@MainActivity) { style ->
                                            library.savePdfSelectionHighlight(book.id,
                                                PdfHighlight(index, selected.text, selected.bounds), style)
                                            highlights = library.pdfHighlights(book.id, index)
                                        }
                                    }
                                }
                                val selectionDialog = dialog.create()
                                selectionDialog.setView(column().apply {
                                    addView(button(getString(R.string.translate)) {
                                        selectionDialog.dismiss()
                                        showTranslation(selected.text)
                                    })
                                    addView(button(getString(R.string.find_in_book)) {
                                        selectionDialog.dismiss()
                                        submitReaderFind(doc, selected.text)
                                    })
                                    if (book != null) addView(button(getString(R.string.annotation_add_selection_note)) {
                                        selectionDialog.dismiss()
                                        val existing = library.pdfHighlights(book.id, index).firstOrNull { it.bounds == selected.bounds }
                                        val mark = existing ?: PdfHighlight(index, selected.text, selected.bounds, noteOnly = true)
                                        editSelectionNote(SelectionNoteDraft(book, mark, creating = existing == null)) {
                                            if (this@readerPage.isAttachedToWindow && document === doc && current?.id == book.id) {
                                                this@readerPage.highlights = library.pdfHighlights(book.id, index)
                                                this@readerPage.showSearchMatch(pdfSearchHit?.takeIf { it.page == index }
                                                    ?.bounds.orEmpty(), focus = false)
                                            }
                                        }
                                    })
                                    if (book != null) addView(button(getString(R.string.copy_selection_with_source)) {
                                        selectionDialog.dismiss()
                                        copySelectionWithSource(doc, book, index, 0, selected.text)
                                    })
                                }, dp(24), 0, dp(24), 0)
                                selectionDialog.show()
                            }
                        }
                    }
                }
            }
            if (fixedZoom > 1f) post { if (isAttachedToWindow) requestSharperPage() }
        }
    }

    private data class InlineNoteRange(val anchor: TextNoteAnchor, val start: Int, val end: Int)

    private fun Spannable.addInlineTextNotes(doc: NativeDocument, book: Book, notes: List<InlineNoteRange>) {
        if (notes.isEmpty()) return
        // Keep authored EPUB links actionable and give an overlapping shorter selection the narrower target.
        val occupied = getSpans(0, length, ClickableSpan::class.java).map { getSpanStart(it) until getSpanEnd(it) }.toMutableList()
        for (range in notes.sortedBy { it.end - it.start }) {
            fun mark(start: Int, end: Int) {
                if (start >= end) return
                setSpan(InlineTextNote(range.anchor) { view ->
                    if (!view.isAttachedToWindow || document !== doc || current?.id != book.id) return@InlineTextNote false
                    val entry = library.textNote(book.id, range.anchor) ?: return@InlineTextNote false
                    inlineReaderActionActivated = true
                    showTextAnnotationDetails(book, doc, entry, inline = true)
                    true
                }, start, end, Spannable.SPAN_EXCLUSIVE_EXCLUSIVE)
                occupied.add(start until end)
            }
            var start = range.start
            for (blocked in occupied.sortedBy { it.first }) {
                if (blocked.last < start) continue
                if (blocked.first >= range.end) break
                mark(start, blocked.first)
                start = blocked.last + 1
                if (start >= range.end) break
            }
            mark(start, range.end)
        }
    }

    private fun wireInlineReaderActions(view: ReaderTextBlock) {
        var downX = 0f
        var downY = 0f
        var singleTap = false
        var pressedNote: InlineTextNote? = null
        val slop = ViewConfiguration.get(this).scaledTouchSlop
        view.setOnTouchListener { _, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downX = event.x
                    downY = event.y
                    singleTap = true
                    pressedNote = view.inlineNoteAt(downX, downY)
                }
                MotionEvent.ACTION_MOVE -> if (kotlin.math.abs(event.x - downX) > slop ||
                    kotlin.math.abs(event.y - downY) > slop) singleTap = false
                MotionEvent.ACTION_POINTER_DOWN, MotionEvent.ACTION_CANCEL -> singleTap = false
                MotionEvent.ACTION_UP -> {
                    val layout = view.layout
                    if (singleTap && layout != null && event.eventTime - event.downTime < ViewConfiguration.getLongPressTimeout()) {
                        val x = event.x - view.totalPaddingLeft + view.scrollX
                        val y = event.y - view.totalPaddingTop + view.scrollY
                        if (y >= 0 && y < layout.height) {
                            val line = layout.getLineForVertical(y.toInt())
                            if (x >= layout.getLineLeft(line) && x <= layout.getLineRight(line)) {
                                val at = layout.getOffsetForHorizontal(line, x)
                                val text = view.text as? Spanned
                                val link = text?.getSpans(at, at, ClickableSpan::class.java)?.firstOrNull {
                                    at in text.getSpanStart(it) until text.getSpanEnd(it)
                                }
                                val note = pressedNote?.takeIf { view.inlineNoteAt(event.x, event.y) === it }
                                if (link != null || note != null) {
                                    val cancel = MotionEvent.obtain(event)
                                    cancel.action = MotionEvent.ACTION_CANCEL
                                    try { view.onTouchEvent(cancel) } finally { cancel.recycle() }
                                    if (link != null) {
                                        link.onClick(view)
                                        return@setOnTouchListener true
                                    }
                                    return@setOnTouchListener note?.open?.invoke(view) == true
                                }
                            }
                        }
                    }
                }
            }
            false
        }
    }

    private fun openInlineLink(link: EpubInlineLink) {
        inlineReaderActionActivated = true
        val note = link.note
        if (note != null) {
            val body = label("", 17).apply {
                text = note
                setTextIsSelectable(true)
            }
            val copied = label(getString(R.string.epub_footnote_copied), 14).apply {
                visibility = View.GONE
                accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
            }
            val scroll = ScrollView(this).apply {
                addView(column().apply {
                    setPadding(dp(20), dp(12), dp(20), dp(12))
                    addView(button(getString(R.string.epub_footnote_copy)) {
                        getSystemService(ClipboardManager::class.java)
                            .setPrimaryClip(ClipData.newPlainText(getString(R.string.epub_footnote), note.toString()))
                        copied.visibility = View.VISIBLE
                    })
                    addView(copied)
                    addView(body, LinearLayout.LayoutParams(-1, -2))
                })
            }
            AlertDialog.Builder(this).setTitle(R.string.epub_footnote).setView(scroll)
                .setPositiveButton(R.string.close, null).show()
        } else link.target?.let { jumpToText(it, link.targetOffset, fixedFragment = link.fixedFragment) }
    }

    private fun toggleReadingTools() {
        tools = !tools
        updateTools(findViewById(TOOLS_ID))
    }

    private fun zoomLabel() = "${(fixedZoom * 100).roundToInt()}%"

    private fun updateFixedZoom(source: View?, value: Float) {
        if (fixedZoom != value) restoredSpreadCenters = emptyMap()
        fixedZoom = value
        zoomButton?.apply {
            text = zoomLabel()
            contentDescription = getString(R.string.zoom_value, zoomLabel())
        }
        val host = (readerBody as? FrameLayout)?.getChildAt(0) as? ViewGroup ?: return
        fun update(leaf: View) {
            if (leaf === source) return
            when (leaf) {
                is FixedPageView -> {
                    leaf.setZoom(value)
                    if (source == null) leaf.requestSharperPage()
                }
                is FixedPublicationView -> leaf.setZoom(value)
            }
        }
        for (index in 0 until host.childCount) update(host.getChildAt(index))
    }

    private fun readerRangeSlider() = SeekBar(this).apply {
        if (Build.VERSION.SDK_INT < 30) {
            // Older Android versions can expose a zero minimum for a bounded SeekBar.
            accessibilityDelegate = object : View.AccessibilityDelegate() {
                override fun onInitializeAccessibilityNodeInfo(host: View, info: AccessibilityNodeInfo) {
                    super.onInitializeAccessibilityNodeInfo(host, info)
                    val slider = host as SeekBar
                    info.rangeInfo = AccessibilityNodeInfo.RangeInfo.obtain(
                        AccessibilityNodeInfo.RangeInfo.RANGE_TYPE_INT,
                        slider.min.toFloat(), slider.max.toFloat(), slider.progress.toFloat()
                    )
                }
            }
        }
    }

    private fun chooseFixedZoom() {
        val host = (readerBody as? FrameLayout)?.getChildAt(0) as? ViewGroup
        val fitWidth = host?.let { (0 until it.childCount).asSequence().map(it::getChildAt) }?.firstNotNullOfOrNull { leaf ->
            when (leaf) {
                is FixedPageView -> leaf.fitWidthZoom().takeIf { leaf.originalPage == page }
                is FixedPublicationView -> leaf.fitWidthZoom().takeIf { leaf.originalPage == page }
                else -> null
            }
        }

        val amount = label(zoomLabel(), 17).apply {
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }
        val slider = readerRangeSlider().apply {
            min = 50
            max = 300
            progress = (fixedZoom * 100).roundToInt()
            fun showZoom(value: Int) {
                val percent = "$value%"
                amount.text = percent
                if (Build.VERSION.SDK_INT >= 30) {
                    contentDescription = getString(R.string.zoom_level)
                    stateDescription = percent
                } else {
                    contentDescription = getString(R.string.zoom_value, percent)
                }
            }
            showZoom(progress)
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(bar: SeekBar, progress: Int, fromUser: Boolean) = showZoom(progress)
                override fun onStartTrackingTouch(bar: SeekBar) {}
                override fun onStopTrackingTouch(bar: SeekBar) {}
            })
        }
        AlertDialog.Builder(this).setTitle(getString(R.string.page_zoom))
            .setView(column().apply {
                setPadding(dp(18), dp(12), dp(18), 0)
                addView(amount)
                addView(slider)
                if (fitWidth != null) {
                    addView(button(getString(R.string.fit_width)) {
                        slider.progress = (fitWidth * 100).roundToInt()
                    })
                }
            })
            .setNegativeButton(R.string.cancel, null)
            .setNeutralButton(R.string.fit_page) { _, _ -> updateFixedZoom(null, 1f) }
            .setPositiveButton(R.string.apply) { _, _ -> updateFixedZoom(null, slider.progress / 100f) }
            .show()
    }

    private fun highlightedText(bookId: String, page: Int, text: String): SpannableString =
        SpannableString(text).apply {
            for (mark in library.highlights(bookId, page)) {
                if (mark.matches(text)) applyHighlightStyle(mark.style, mark.start, mark.end)
            }
        }

    private fun Spannable.applyHighlightStyle(style: PdfMarkStyle, start: Int, end: Int) {
        val dark = palette.ink == 0xFFF3EADB.toInt()
        val span = when (style) {
            PdfMarkStyle.AMBER -> BackgroundColorSpan(if (dark) 0x766B4800 else 0x66FFC54C)
            PdfMarkStyle.MINT -> BackgroundColorSpan(if (dark) 0x763D806B else 0x6662CFAB)
            PdfMarkStyle.LAVENDER -> BackgroundColorSpan(if (dark) 0x767565AA else 0x669D84E8)
            PdfMarkStyle.UNDERLINE -> android.text.style.UnderlineSpan()
        }
        setSpan(span, start, end, Spannable.SPAN_EXCLUSIVE_EXCLUSIVE)
    }

    private fun updateTools(toolbar: ViewGroup?) {
        val closing = !tools && toolbar?.visibility == View.VISIBLE
        val restoreInputFocus = closing && toolbar?.hasFocus() == true
        val actions = (toolbar as? HorizontalScrollView)?.getChildAt(0) as? ViewGroup ?: toolbar
        val restoreAccessibilityFocus = closing && (toolbar?.isAccessibilityFocused == true ||
            actions?.let { row -> (0 until row.childCount).any { row.getChildAt(it).isAccessibilityFocused } } == true)

        toolbar?.visibility = if (tools) View.VISIBLE else View.GONE
        updateReaderFindControls()
        val toggle = findViewById<View>(TOOLS_TOGGLE_ID) ?: return
        val state = getString(if (tools) R.string.reading_tools_expanded else R.string.reading_tools_collapsed)
        if (Build.VERSION.SDK_INT >= 30) toggle.stateDescription = state
        else toggle.contentDescription = getString(R.string.reading_tools_accessibility, getString(R.string.reading_tools), state)

        if (restoreInputFocus) toggle.requestFocus()
        if (restoreAccessibilityFocus) {
            toggle.performAccessibilityAction(AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS, null)
        }
    }

    private fun recordPage(target: Int, sourceOffset: Int? = document?.sourceOffset(target)) {
        if (target != page) {
            pendingFixedFragmentFocus = null
            renewReadingDisplay()
        }
        if (target != page || sourceOffset != readerSourceOffset) pendingMeasuredForward = null
        page = target
        readerSourceOffset = sourceOffset
        current?.let {
            library.setPosition(it.id, target, sourceOffset,
                readingPageCount = document?.takeUnless { it.textPaginationPending }?.pageCount)
        }
    }

    private fun go(target: Int, animate: Boolean = true) {
        val doc = document ?: return
        if (target !in 0 until doc.pageCount || target == page) return
        val destinationLayout = readerLayoutAt(target)
        val direction = if (animate && readerLayout != ReaderLayout.CONTINUOUS && destinationLayout != ReaderLayout.CONTINUOUS) {
            target.compareTo(page)
        } else 0
        pdfSearchHit = null
        pendingFixedSearchFocus = null
        val visible = visibleReaderPages(doc, destinationLayout, target)
        if (textSearchMatch.none { it.page in visible }) textSearchMatch = emptyList()
        recordPage(target)
        showReader(turnDirection = direction)
    }

    private fun jumpToText(page: Int, offset: Int?, textMatch: List<TextHighlight> = emptyList(),
                           findOccurrence: ReaderFindOccurrence? = null, fixedFragment: String? = null) {
        val doc = document ?: return
        if (page !in 0 until doc.pageCount) return
        val destinationLayout = readerLayoutAt(page)
        val publication = doc as? Epub
        if ((textMatch.isNotEmpty() || fixedFragment != null) && canRenderFixedEpub(doc)) {
            jump(page, textMatch = textMatch, findOccurrence = findOccurrence, fixedFragment = fixedFragment)
            return
        }
        val verticalAnchor = offset?.let { publication?.verticalAnchor(page, it) }
        val horizontalOffset = offset.takeIf {
            verticalAnchor == null &&
                !doc.hasFixedPages && publication?.fixedSheets.isNullOrEmpty()
        }
        val continuousOffset = horizontalOffset.takeIf { destinationLayout == ReaderLayout.CONTINUOUS }
        val pagedOffset = horizontalOffset.takeUnless { destinationLayout == ReaderLayout.CONTINUOUS }
        val sourceAnchor = verticalAnchor ?: horizontalOffset.takeIf {
            publication != null && (destinationLayout == ReaderLayout.CONTINUOUS || supportsMeasuredText(doc, destinationLayout))
        }
            ?: offset?.let { doc.sourceOffset(page)?.plus(it) }
        jump(page, sourceAnchor, continuousTextOffset = continuousOffset, pagedTextOffset = pagedOffset,
            textMatch = textMatch, findOccurrence = findOccurrence)
    }

    private fun jump(target: Int, anchor: Int? = null, hit: AndroidPdfSearch.Hit? = null,
                     continuousTextOffset: Int? = null, pagedTextOffset: Int? = null,
                     textMatch: List<TextHighlight> = emptyList(), fixedPosition: NativeDocument.FixedContentsPosition? = null,
                     outlineIndex: Int? = null, findOccurrence: ReaderFindOccurrence? = null, fixedFragment: String? = null) {
        val doc = document ?: return
        if (target !in 0 until doc.pageCount) return
        val fixedSearchFocus = textMatch.singleOrNull()?.takeIf { canRenderFixedEpub(doc) }
        // Measured pages already use the exact source anchor. In scrolling mode the
        // saved anchor can lag a gesture, so compare the live viewport as well.
        val sameTextPosition = when {
            target != page -> false
            anchor != null && anchor != readerSourceOffset -> false
            continuousTextOffset != null -> captureContinuousViewport()?.continuousTextOffset == continuousTextOffset
            pagedTextOffset != null -> usesMeasuredText(doc, readerLayout) && localReaderTextAnchor(doc) == pagedTextOffset
            else -> true
        }
        if (sameTextPosition && hit == null && fixedPosition == null && fixedFragment == null &&
            pdfSearchHit == null && textMatch == textSearchMatch && findOccurrence == readerFindOccurrence) {
            if (fixedSearchFocus != null || anchor != null && effectiveEpubFlow(doc, target)?.scrolls == true) {
                // A deliberate jump must settle the viewport even if a fling just sampled this source position.
                pendingFixedSearchFocus = fixedSearchFocus
                showReader()
            }
            return
        }
        val origin = captureJumpOrigin(doc)
        jumpHistory = jumpHistory.recording(origin)
        val fixedViewport = origin.fixedViewport
        val destination = fixedPosition?.let { position ->
            val previousCenter = fixedViewport?.centers?.get(target)
            val center = PointF(position.x ?: previousCenter?.x ?: .5f, position.y ?: previousCenter?.y ?: .5f)
            val fraction = fixedViewport?.continuousPageFraction?.takeIf { position.y == null && target == page }
            FixedReaderViewport(fixedZoom, mapOf(target to center), fraction, outlineIndex)
        }
        pdfSearchHit = hit
        textSearchMatch = textMatch
        readerFindOccurrence = findOccurrence
        pendingFixedSearchFocus = fixedSearchFocus
        recordPage(target, anchor ?: doc.sourceOffset(target))
        pendingFixedFragmentFocus = fixedFragment?.let { FixedFragmentFocus(target, it) }
        showReader(fixedViewport = destination, continuousTextOffset = continuousTextOffset,
            pagedTextOffset = pagedTextOffset, fixedPageScrollTarget = fixedPosition?.y)
    }

    private fun captureFixedViewport(): FixedReaderViewport? {
        if (document?.hasFixedPages != true && (document as? Epub)?.fixedSheets.isNullOrEmpty()) return null
        val host = (readerBody as? FrameLayout)?.getChildAt(0) as? ViewGroup ?: return null
        val centers = buildMap {
            putAll(restoredSpreadCenters)
            for (index in 0 until host.childCount) {
                when (val leaf = host.getChildAt(index)) {
                    is FixedPageView -> leaf.captureCenter()?.let { put(leaf.originalPage, it) }
                    is FixedPublicationView -> leaf.captureCenter()?.let { put(leaf.originalPage, it) }
                }
            }
        }
        return FixedReaderViewport(fixedZoom, centers, captureContinuousFraction(), fixedOutlineIndex)
    }

    private fun captureContinuousFraction(): Float? {
        val list = continuousPages ?: return null
        val firstPage = list.getChildAt(0) ?: return null
        if (list.firstSourcePage != page || firstPage.height <= 0) return null
        return ((list.paddingTop - firstPage.top).toFloat() / firstPage.height).coerceIn(0f, 1f)
    }

    private fun captureJumpOrigin(doc: NativeDocument): ReaderOrigin {
        val fixed = captureFixedViewport()
        val text = if (fixed == null) captureContinuousViewport() ?: capturePagedTextViewport(doc) else null
        val origin = text ?: ReaderOrigin(page, readerSourceOffset, fixedViewport = fixed)
        return origin.copy(pdfHit = pdfSearchHit, textMatch = textSearchMatch, findOccurrence = readerFindOccurrence)
    }

    private fun revisitJump(forward: Boolean) {
        val doc = document ?: return
        val origin = jumpHistory.target(forward) ?: return
        val target = origin.sourceOffset?.let(doc::pageAtOffset) ?: origin.page
        if (target !in 0 until doc.pageCount) return
        jumpHistory = jumpHistory.moving(forward, captureJumpOrigin(doc))
        pdfSearchHit = origin.pdfHit
        textSearchMatch = origin.textMatch
        readerFindOccurrence = origin.findOccurrence
        currentFindOccurrence(requireDraft = false)?.let { (query, occurrence) ->
            val batch = query.batches.getValue(occurrence.cursor)
            batch.results.selected = occurrence.index
            readerFind?.results = batch.results
        }
        pendingFixedSearchFocus = null
        pendingFixedFragmentFocus = null
        origin.fixedViewport?.let { fixedZoom = it.zoom }
        recordPage(target, origin.sourceOffset)
        val offset = origin.offsetForLayout(readerBodyWidth(dockedContentsWidth), readerTextLayoutKey())
        showReader(continuousOffset = offset?.let { -it }, fixedViewport = origin.fixedViewport,
            continuousFraction = origin.continuousFraction, continuousTextOffset = origin.continuousTextOffset,
            pagedViewport = origin)
    }

    private fun toggleDockedContents() {
        val preserveVerticalDocument = hasWindowFocus() && dockedContentsWidth > 0 && readerLayout == ReaderLayout.FACING
        dockedContents = !dockedContents
        refreshReaderLayout(preserveVerticalDocument = preserveVerticalDocument)
    }

    private fun refreshReaderLayout(reuseVerticalLeaves: Boolean = false, preserveVerticalDocument: Boolean = false) {
        val fixedViewport = captureFixedViewport()
        val scroll = captureContinuousViewport()
        val leaves = (readerBody as? FrameLayout)?.getChildAt(0) as? LinearLayout
        val pagedScroll = (0 until (leaves?.childCount ?: 0)).map { index ->
            (leaves?.getChildAt(index) as? ScrollView)?.scrollY ?: 0
        }
        val offset = scroll?.offsetForLayout(readerBodyWidth(dockedContentsWidth), readerTextLayoutKey())
        showReader(continuousOffset = offset?.let { -it }.takeIf { fixedViewport == null }, textScrollY = pagedScroll,
            fixedViewport = fixedViewport, continuousFraction = scroll?.continuousFraction, continuousTextOffset = scroll?.continuousTextOffset,
            reuseVerticalLeaves = reuseVerticalLeaves, preserveVerticalDocument = preserveVerticalDocument)
    }

    private fun reusableVerticalLeaves(doc: NativeDocument, leaves: LinearLayout?): List<VerticalPublicationWebView>? {
        if (leaves == null || screenTextPages(doc) == null) return null
        return (0 until leaves.childCount).mapNotNull { leaves.getChildAt(it) as? VerticalPublicationWebView }
            .takeIf { it.isNotEmpty() && it.size == leaves.childCount && it.all { leaf -> leaf.readyForPageTurn } }
    }

    private fun createContentsList(chapters: List<NativeDocument.ContentsEntry>) = ListView(this).apply {
        choiceMode = ListView.CHOICE_MODE_SINGLE
        adapter = object : ArrayAdapter<String>(this@MainActivity, android.R.layout.simple_list_item_activated_1,
            chapterLabels(chapters)) {
            override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
                return (super.getView(position, convertView, parent) as TextView).apply {
                    setTextColor(palette.ink)
                    background = android.graphics.drawable.StateListDrawable().apply {
                        addState(intArrayOf(android.R.attr.state_activated),
                            android.graphics.drawable.ColorDrawable(palette.selected))
                        addState(intArrayOf(), android.graphics.drawable.ColorDrawable(Color.TRANSPARENT))
                    }
                }
            }
        }
        setOnItemClickListener { _, _, index, _ -> jumpToContentsEntry(chapters[index], index) }
    }

    private fun jumpToContentsEntry(entry: NativeDocument.ContentsEntry, index: Int) {
        val fixedPosition = entry.fixedPosition ?: if (document?.pdfSource != null) {
            NativeDocument.FixedContentsPosition(0f, 0f)
        } else null
        if (fixedPosition != null) jump(entry.page, fixedPosition = fixedPosition, outlineIndex = index)
        else jumpToText(entry.page, entry.offset, fixedFragment = entry.fixedEpubFragment)
    }

    private fun chapterLabels(chapters: List<NativeDocument.ContentsEntry>) =
        chapters.map { "　".repeat(it.depth) + it.title }

    private fun currentChapter(doc: NativeDocument): NativeDocument.ContentsEntry? {
        val offset = if (doc.plainTextSource != null) localReaderTextAnchor(doc) else readerSourceOffset
        return fixedOutlineIndex?.let(doc.navigationContents::getOrNull)?.takeIf { it.page == page }
            ?: doc.sectionAt(page, offset)
    }

    private fun directoryFor(doc: NativeDocument, chapter: NativeDocument.ContentsEntry?): ReaderDirectoryViewport {
        val chapters = doc.navigationContents
        val index = if (chapter == null) -1 else directoryViewport?.chapter
            ?.takeIf { chapters.getOrNull(it) === chapter } ?: chapters.indexOfFirst { it === chapter }
        return directoryViewport?.takeIf { it.chapter == index }
            ?: ReaderDirectoryViewport(index).also { directoryViewport = it }
    }

    private fun contents() {
        val doc = document ?: return
        val chapters = doc.navigationContents
        if (chapters.isEmpty()) {
            showPages()
            return
        }
        if (contentsSidebarWidth(resources.configuration.screenWidthDp) > 0) {
            toggleDockedContents()
            return
        }
        val viewport = directoryFor(doc, currentChapter(doc))
        val builder = AlertDialog.Builder(this).setTitle(getString(R.string.contents))
            .setSingleChoiceItems(chapterLabels(chapters).toTypedArray(), viewport.chapter) { dialog, index ->
                dialog.dismiss()
                jumpToContentsEntry(chapters[index], index)
            }
            .setNegativeButton(getString(R.string.close), null)
        if (doc is Epub && doc.glossary.isNotEmpty()) {
            builder.setNeutralButton(R.string.glossary_title) { _, _ -> showGlossary(doc) }
        }
        val dialog = builder.create()
        dialog.window?.setGravity(Gravity.BOTTOM)
        contentsDialog = dialog
        dialog.setOnDismissListener { if (contentsDialog === dialog) contentsDialog = null }
        dialog.show()
        viewport.bind(dialog.listView)
    }

    private fun decimalInputDigits(value: String): String? {
        val digits = StringBuilder()
        val codePoints = value.trim().codePoints().iterator()
        while (codePoints.hasNext()) {
            val digit = Character.digit(codePoints.nextInt(), 10)
            if (digit < 0) return null
            digits.append('0' + digit)
        }
        return digits.toString().takeIf { it.isNotEmpty() }
    }

    private fun refreshPageDialogOnPagination(doc: NativeDocument, dialog: AlertDialog, refresh: () -> Unit) {
        if (!presentedPaginationPending(doc)) return
        val callback: () -> Unit = { if (document === doc && dialog.isShowing) refresh() }
        refreshOpenPageDialog = callback
        dialog.setOnDismissListener {
            if (refreshOpenPageDialog === callback) refreshOpenPageDialog = null
        }
    }

    private fun supportsTextThumbnails(doc: NativeDocument): Boolean =
        usesMeasuredText(doc, readerLayout) && !followsHybridEpubFlow(doc)

    private fun showPages() {
        val doc = document ?: return
        val largeText = resources.configuration.fontScale >= 1.5f
        val legacySections = showsLegacyVerticalSections(doc)
        val authoredSections = effectiveEpubFlow(doc, page)?.scrolls == true
        if (authoredSections) suspendVerticalReadingSample()
        val hybridPaged = followsHybridEpubFlow(doc) && !authoredSections
        // The number entered in the dialog refers to the reading viewport, even if the IME resizes it.
        val pageSnapshot = screenTextPages(doc)?.takeIf { it.isComplete }
        fun pageCount() = pageSnapshot?.count ?: presentedPageCount(doc)
        fun paginationPending() = pageSnapshot == null && presentedPaginationPending(doc)
        fun visiblePage() = screenTextPages(doc)?.pageAt(currentMeasuredAnchor(doc))?.plus(1)
            ?: (page + 1).takeUnless { usesMeasuredText(doc, readerLayout) }
        val range = "1–${pageCount()}"
        val input = EditText(this).apply {
            // Keep the numeric IME without the locale-specific DigitsKeyListener filtering pasted digits.
            setRawInputType(android.text.InputType.TYPE_CLASS_NUMBER)
            imeOptions = android.view.inputmethod.EditorInfo.IME_ACTION_GO or
                android.view.inputmethod.EditorInfo.IME_FLAG_NO_EXTRACT_UI
            setText(visiblePage()?.toString().orEmpty())
            contentDescription = if (legacySections || authoredSections) getString(R.string.reader_source_section, (page + 1).toString())
                else getString(R.string.page_number)
        }
        fun pageRangeTitle() = when {
            hybridPaged -> getString(R.string.reading_progress)
            legacySections || authoredSections -> getString(R.string.reader_source_section, range)
            paginationPending() -> getString(R.string.reading_progress)
            else -> getString(R.string.go_to_range, pageCount())
        }
        fun pageRangeMessage() = when {
            legacySections -> getString(R.string.reader_exact_pages_unavailable, range)
            authoredSections -> getString(R.string.reader_source_section_range, range)
            paginationPending() -> getString(R.string.reader_calculating_pages)
            else -> getString(R.string.page_input_range, pageCount())
        }
        val error = label(pageRangeMessage(), 14).apply {
            visibility = View.GONE
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        }
        val scrubber = readerRangeSlider().apply {
            contentDescription = getString(R.string.reader_page_scrubber)
            minimumHeight = dp(48)
            min = 1
            visibility = View.GONE
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(view: SeekBar, progress: Int, fromUser: Boolean) {
                    if (fromUser) input.setText(progress.toString())
                }
                override fun onStartTrackingTouch(view: SeekBar) {}
                override fun onStopTrackingTouch(view: SeekBar) {}
            })
        }
        fun refreshScrubber() {
            val count = pageCount()
            if (legacySections || authoredSections || paginationPending() || count <= 1) return
            scrubber.max = count
            val selected = decimalInputDigits(input.text.toString())?.toIntOrNull()
            scrubber.progress = (selected?.takeIf { it in 1..count } ?: visiblePage() ?: 1).coerceIn(1, count)
            scrubber.visibility = View.VISIBLE
        }
        input.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(value: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(value: CharSequence?, start: Int, before: Int, count: Int) {
                error.visibility = View.GONE
                if (scrubber.visibility == View.VISIBLE) {
                    decimalInputDigits(value.toString())?.toIntOrNull()?.takeIf { it in 1..scrubber.max }?.let {
                        scrubber.progress = it
                    }
                }
            }
            override fun afterTextChanged(value: Editable?) {}
        })
        val panel = column().apply {
            setPadding(dp(16), dp(4), dp(16), 0)
            if (!hybridPaged) {
                addView(input)
                addView(error)
                addView(scrubber)
                refreshScrubber()
            }
        }
        val builder = AlertDialog.Builder(this).setTitle(pageRangeTitle())
            .setView(ScrollView(this).apply { addView(panel) })
            .setNegativeButton(R.string.cancel, null)
        if (!hybridPaged) builder.setPositiveButton(R.string.go, null)
        if (!largeText && doc.navigationContents.isNotEmpty()) {
            builder.setNeutralButton(R.string.contents) { _, _ -> contents() }
        }
        val dialog = builder.create()
        if (largeText && doc.navigationContents.isNotEmpty()) {
            panel.addView(button(getString(R.string.contents)) {
                dialog.dismiss()
                contents()
            })
        }
        if ((doc as? Epub)?.printedPages?.isNotEmpty() == true || doc.pdfPageLabels.isNotEmpty()) {
            panel.addView(button(getString(R.string.original_pages)) {
                dialog.dismiss()
                showPrintedPages(doc)
            })
        }
        if (doc is Epub) {
            if (doc.glossary.isNotEmpty()) panel.addView(button(getString(R.string.glossary_title)) {
                dialog.dismiss()
                showGlossary(doc)
            })
            val links = if (usesMeasuredText(doc, readerLayout)) {
                val source = doc.screenText
                val index = screenTextPages(doc)
                if (source == null || index == null) emptyList() else measuredVisible(index, readerLayout).flatMap { display ->
                    source.links(index.start(display), index.end(display)).map { link ->
                        link.target to source.slice(link.start, link.end)
                    }
                }
            } else visibleReaderPages(doc, readerLayout).flatMap { leaf ->
                doc.links(leaf).map { link -> link to doc.text(leaf).substring(link.start, link.end) }
            }
            if (links.isNotEmpty()) panel.addView(button(getString(R.string.current_page_links)) {
                dialog.dismiss()
                AlertDialog.Builder(this).setTitle(R.string.current_page_links)
                    .setItems(links.map { it.second }.toTypedArray()) { _, index -> openInlineLink(links[index].first) }
                    .setNegativeButton(getString(R.string.close), null).show()
            })
        }
        val textThumbnails = supportsTextThumbnails(doc)
        val thumbnails = if (textThumbnails || doc.hasFixedPages || canRenderFixedEpub(doc)) {
            button(getString(R.string.page_thumbnails)) {
                dialog.dismiss()
                showPageThumbnails()
            }.apply {
                isEnabled = !textThumbnails || !presentedPaginationPending(doc)
                panel.addView(this)
            }
        } else null
        dialog.window?.setSoftInputMode(android.view.WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE or
            android.view.WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN)
        dialog.show()
        if (hybridPaged) return
        refreshPageDialogOnPagination(doc, dialog) {
            dialog.setTitle(pageRangeTitle())
            error.text = pageRangeMessage()
            refreshScrubber()
            if (textThumbnails) thumbnails?.isEnabled = !presentedPaginationPending(doc)
        }
        val go = dialog.getButton(AlertDialog.BUTTON_POSITIVE)
        go.setOnClickListener {
            if (document !== doc) return@setOnClickListener
            val target = decimalInputDigits(input.text.toString())?.toIntOrNull()
            if (target == null || target !in 1..pageCount()) {
                error.text = pageRangeMessage()
                error.visibility = View.VISIBLE
                input.requestFocus()
            } else {
                getSystemService(android.view.inputmethod.InputMethodManager::class.java)
                    ?.hideSoftInputFromWindow(input.windowToken, 0)
                dialog.dismiss()
                jumpToPresentedPage(doc, target - 1, pageSnapshot)
            }
        }
        input.setOnEditorActionListener { _, action, _ ->
            if (action != android.view.inputmethod.EditorInfo.IME_ACTION_GO) return@setOnEditorActionListener false
            go.performClick()
            true
        }
    }

    private fun EditText.configureLiveSearchKeyboard() {
        imeOptions = android.view.inputmethod.EditorInfo.IME_ACTION_SEARCH or
            android.view.inputmethod.EditorInfo.IME_FLAG_NO_EXTRACT_UI
        setOnEditorActionListener { view, action, event ->
            if (event != null) {
                if (!event.hasNoModifiers() || (event.keyCode != KeyEvent.KEYCODE_ENTER &&
                        event.keyCode != KeyEvent.KEYCODE_NUMPAD_ENTER)) return@setOnEditorActionListener false
                if (event.action != KeyEvent.ACTION_UP || event.isCanceled) return@setOnEditorActionListener true
            } else if (action != android.view.inputmethod.EditorInfo.IME_ACTION_SEARCH) {
                return@setOnEditorActionListener false
            }
            getSystemService(android.view.inputmethod.InputMethodManager::class.java)
                ?.hideSoftInputFromWindow(view.windowToken, 0)
            true
        }
    }

    private fun showGlossary(doc: Epub, selected: String = "") {
        if (document !== doc) return
        val whitespace = Regex("[\\s\\p{Z}]+")
        fun searchText(text: String) = Normalizer.normalize(text.trim().replace(whitespace, " "), Normalizer.Form.NFC)
        val query = selected.trim()
        if (query.isNotEmpty()) {
            val key = searchText(query)
            val exact = doc.glossary.singleOrNull { searchText(it.term).equals(key, ignoreCase = true) }
            if (exact != null) {
                showGlossaryDefinition(exact) { jumpToGlossaryTerm(doc, exact) }
                return
            }
        }
        val filter = EditText(this).apply {
            setHint(R.string.glossary_search)
            isSingleLine = true
            configureLiveSearchKeyboard()
        }
        val clear = readerIcon(getString(R.string.clear_search), android.R.drawable.ic_menu_close_clear_cancel) {
            filter.requestFocus()
            filter.text.clear()
        }
        val empty = label(getString(R.string.glossary_no_matches), 15).apply { visibility = View.GONE }
        val fields = doc.glossary.map { searchText(it.term) to searchText(it.definition) }
        val matches = mutableListOf<EpubGlossaryEntry>()
        val adapter = ArrayAdapter<String>(this, android.R.layout.simple_list_item_1)
        val list = ListView(this).apply { this.adapter = adapter }
        fun refresh(input: String) {
            clear.visibility = if (input.isEmpty()) View.GONE else View.VISIBLE
            val term = searchText(input)
            matches.clear()
            doc.glossary.filterIndexedTo(matches) { index, _ ->
                val (name, definition) = fields[index]
                term.isEmpty() || name.contains(term, ignoreCase = true) || definition.contains(term, ignoreCase = true)
            }
            adapter.setNotifyOnChange(false)
            adapter.clear()
            adapter.addAll(matches.map { it.term })
            adapter.notifyDataSetChanged()
            empty.visibility = if (matches.isEmpty()) View.VISIBLE else View.GONE
        }
        val dialog = AlertDialog.Builder(this).setTitle(R.string.glossary_title)
            .setView(column().apply {
                setPadding(dp(14), dp(4), dp(14), 0)
                addView(row().apply {
                    setPadding(0, 0, 0, 0)
                    addView(filter, LinearLayout.LayoutParams(0, -2, 1f))
                    addView(clear, LinearLayout.LayoutParams(dp(48), dp(48)))
                })
                addView(empty)
                addView(list, LinearLayout.LayoutParams(-1, (resources.displayMetrics.heightPixels * 0.43f).roundToInt()))
            })
            .setNegativeButton(getString(R.string.close), null).create()
        list.setOnItemClickListener { _, _, index, _ ->
            val entry = matches[index]
            showGlossaryDefinition(entry) {
                dialog.dismiss()
                jumpToGlossaryTerm(doc, entry)
            }
        }
        filter.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(value: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(value: CharSequence?, start: Int, before: Int, count: Int) = refresh(value.toString())
            override fun afterTextChanged(value: Editable?) {}
        })
        if (query.isEmpty()) refresh(query)
        else {
            filter.setText(query)
            list.isFocusableInTouchMode = true
            list.requestFocus()
        }
        dialog.setReaderListKeys(KeyEvent.KEYCODE_G)
        dialog.window?.setSoftInputMode(android.view.WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN)
        dialog.show()
    }

    private fun showGlossaryDefinition(entry: EpubGlossaryEntry, locate: () -> Unit) {
        val builder = AlertDialog.Builder(this).setTitle(entry.term)
            .setNegativeButton(R.string.close, null)
        if (resources.configuration.fontScale < 1.5f) {
            builder.setMessage(entry.definition)
                .setPositiveButton(R.string.annotation_jump) { _, _ -> locate() }
                .show()
            return
        }
        val dialog = builder.create()
        dialog.setView(ScrollView(this).apply {
            addView(column().apply {
                setPadding(dp(20), dp(8), dp(20), dp(12))
                addView(button(getString(R.string.annotation_jump)) {
                    dialog.dismiss()
                    locate()
                })
                addView(label(entry.definition, 16), LinearLayout.LayoutParams(-1, -2))
            })
        })
        dialog.show()
    }

    private fun jumpToGlossaryTerm(doc: Epub, entry: EpubGlossaryEntry) {
        if (document !== doc) return
        jumpToText(entry.page, entry.offset, fixedFragment = entry.fixedFragment)
    }

    private data class PrintedPageChoice(val title: String, val page: Int, val offset: Int? = null,
                                         val fixedFragment: String? = null)

    private fun printedPageChoice(entry: EpubPrintedPage): PrintedPageChoice {
        val title = listOfNotNull(entry.label, getString(R.string.chapter_number, entry.chapter + 1),
            entry.chapterTitle.takeIf(String::isNotBlank),
            entry.occurrence?.let { getString(R.string.printed_page_occurrence, it) }).joinToString(" · ")
        return PrintedPageChoice(title, entry.page, entry.targetOffset, entry.fixedFragment)
    }

    private fun showPrintedPages(doc: NativeDocument) {
        val pdf = PrintedPageIndex(doc.pdfPageLabels.entries.toList()) { it.value }
        fun choices(query: String): List<PrintedPageChoice> {
            if (doc is Epub) return doc.printedPageMatches(query).map(::printedPageChoice)
            return pdf.filter(query).map { (index, label) ->
                PrintedPageChoice("$label · ${getString(R.string.physical_page, index + 1)}", index)
            }
        }
        val matches = choices("").toMutableList()
        val items = ArrayAdapter(this, android.R.layout.simple_list_item_1, matches.map(PrintedPageChoice::title).toMutableList())
        val filter = EditText(this).apply {
            val largeText = resources.configuration.fontScale >= 1.5f
            setHint(if (largeText) R.string.find else R.string.original_page_search)
            isSingleLine = true
            contentDescription = getString(R.string.original_page_search)
            configureLiveSearchKeyboard()
        }
        val empty = label(getString(R.string.original_page_empty), 15).apply { visibility = View.GONE }
        val list = ListView(this).apply { adapter = items }
        val dialog = AlertDialog.Builder(this).setTitle(getString(R.string.original_pages))
            .setView(column().apply {
                setPadding(dp(14), dp(4), dp(14), 0)
                addView(filter)
                addView(empty)
                addView(list, LinearLayout.LayoutParams(-1, (resources.displayMetrics.heightPixels * 0.45f).roundToInt()))
            })
            .setNegativeButton(getString(R.string.close), null).create()
        list.setOnItemClickListener { _, _, index, _ ->
            val target = matches[index]
            dialog.dismiss()
            jumpToText(target.page, target.offset, fixedFragment = target.fixedFragment)
        }
        filter.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(value: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(value: CharSequence?, start: Int, before: Int, count: Int) {
                matches.clear()
                matches.addAll(choices(value?.toString().orEmpty()))
                items.setNotifyOnChange(false)
                items.clear()
                items.addAll(matches.map(PrintedPageChoice::title))
                items.notifyDataSetChanged()
                empty.visibility = if (matches.isEmpty()) View.VISIBLE else View.GONE
            }
            override fun afterTextChanged(value: Editable?) {}
        })
        dialog.show()
    }

    private fun showPageThumbnails() {
        val doc = document ?: return
        val file = current?.let(library::file) ?: previewFile ?: return
        val publication = (doc as? Epub)?.takeIf(::canRenderFixedEpub)
        val textPages = if (supportsTextThumbnails(doc)) {
            screenTextPages(doc)?.takeIf { it.isComplete } ?: return
        } else null
        if (publication == null && textPages == null && !doc.hasFixedPages) return
        val measurement = requestedTextMeasurement
        val count = textPages?.count ?: doc.pageCount
        val initial = textPages?.pageAt(currentMeasuredAnchor(doc)) ?: page
        val renderer = Executors.newSingleThreadExecutor()
        // Access the thumbnail document only on its own worker, independently of reading and OCR.
        var thumbnailDocument: NativeDocument? = null
        val cache = object : android.util.LruCache<Int, Bitmap>(6 * 1024 * 1024) {
            override fun sizeOf(key: Int, value: Bitmap) = value.allocationByteCount
        }

        class Tile : LinearLayout(this@MainActivity) {
            val preview = object : FrameLayout(this@MainActivity) {
                override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
                    super.onMeasure(widthMeasureSpec, heightMeasureSpec)
                    if (textPages == null || measurement == null) return
                    getChildAt(0)?.measure(
                        MeasureSpec.makeMeasureSpec(measurement.leafWidth, MeasureSpec.EXACTLY),
                        MeasureSpec.makeMeasureSpec(measurement.leafHeight, MeasureSpec.EXACTLY)
                    )
                }

                override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) {
                    if (textPages == null) {
                        super.onLayout(changed, left, top, right, bottom)
                        return
                    }
                    val leaf = getChildAt(0) ?: return
                    val width = leaf.measuredWidth
                    val height = leaf.measuredHeight
                    if (width == 0 || height == 0) return
                    val scale = minOf(this.width.toFloat() / width, this.height.toFloat() / height, 1f)
                    leaf.layout(0, 0, width, height)
                    leaf.pivotX = 0f
                    leaf.pivotY = 0f
                    leaf.scaleX = scale
                    leaf.scaleY = scale
                    leaf.translationX = (this.width - width * scale) / 2
                    leaf.translationY = (this.height - height * scale) / 2
                }

                override fun onInterceptTouchEvent(event: MotionEvent) = textPages != null || super.onInterceptTouchEvent(event)
            }.apply {
                if (textPages != null) {
                    importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
                    descendantFocusability = ViewGroup.FOCUS_BLOCK_DESCENDANTS
                }
            }
            val image = ImageView(this@MainActivity).apply {
                scaleType = ImageView.ScaleType.FIT_CENTER
                importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
            }
            val caption = label("", 14).apply {
                gravity = Gravity.CENTER
                importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
            }
            var index = -1
            var request: Future<*>? = null

            init {
                orientation = VERTICAL
                setPadding(dp(5), dp(6), dp(5), dp(6))
                if (publication == null && textPages == null) preview.addView(image, FrameLayout.LayoutParams(-1, -1))
                addView(preview, LayoutParams(-1, dp(106)))
                addView(caption, LayoutParams(-1, dp(30)))
            }

            override fun onAttachedToWindow() {
                super.onAttachedToWindow()
                attachPublicationPreview()
                attachTextPreview()
            }

            private fun attachTextPreview() {
                val pages = textPages ?: return
                if (!isAttachedToWindow || index < 0 || preview.childCount > 0) return
                val leaf = measuredTextLeaf(doc, pages, pages.start(index), pages.end(index), thumbnail = true)
                leaf.setBackgroundColor(palette.paper)
                preview.addView(leaf, FrameLayout.LayoutParams(-1, -1))
            }

            private fun removeTextPreview() {
                val web = preview.getChildAt(0) as? WebView
                preview.removeAllViews()
                web?.destroy()
            }

            private fun attachPublicationPreview() {
                val book = publication ?: return
                if (!isAttachedToWindow || index < 0 || preview.childCount > 0) return
                preview.addView(fixedPublicationLeaf(book, index, dp(96), continuous = false, thumbnail = true),
                    FrameLayout.LayoutParams(-1, -1))
            }

            override fun onDetachedFromWindow() {
                request?.cancel(false)
                request = null
                if (publication != null) preview.removeAllViews()
                if (textPages != null) removeTextPreview()
                super.onDetachedFromWindow()
            }

            fun bind(target: Int) {
                val changed = index != target
                index = target
                val pageLabel = getString(R.string.physical_page, target + 1)
                contentDescription = pageLabel
                isSelected = target == initial
                caption.text = if (isSelected) "✓ $pageLabel" else pageLabel
                setBackground(rounded(if (isSelected) palette.selected else palette.paper, 10))
                request?.cancel(false)
                request = null
                if (textPages != null) {
                    if (changed) removeTextPreview()
                    attachTextPreview()
                    return
                }
                if (publication != null) {
                    if (changed) preview.removeAllViews()
                    attachPublicationPreview()
                    return
                }
                val cached = cache.get(target)
                image.setImageBitmap(cached)
                if (cached != null || renderer.isShutdown) return
                request = renderer.submit {
                    val result = runCatching {
                        val source = thumbnailDocument ?: NativeDocument.open(file).also { thumbnailDocument = it }
                        val raw = source.render(target, dp(110)) ?: return@runCatching null
                        if (raw.height <= 320) raw else {
                            val width = (raw.width.toLong() * 320 / raw.height).toInt().coerceAtLeast(1)
                            Bitmap.createScaledBitmap(raw, width, 320, true).also { raw.recycle() }
                        }
                    }.getOrNull()
                    if (result != null) {
                        cache.put(target, result)
                        runOnUiThread {
                            if (index == target && isAttachedToWindow) image.setImageBitmap(result)
                        }
                    }
                }
            }
        }

        val grid = GridView(this).apply {
            numColumns = GridView.AUTO_FIT
            columnWidth = dp(96)
            stretchMode = GridView.STRETCH_COLUMN_WIDTH
            horizontalSpacing = dp(8)
            verticalSpacing = dp(8)
            setPadding(dp(12), dp(8), dp(12), dp(8))
            adapter = object : BaseAdapter() {
                override fun getCount() = count
                override fun getItem(position: Int) = position
                override fun getItemId(position: Int) = position.toLong()
                override fun getView(position: Int, convertView: View?, parent: ViewGroup): View =
                    (convertView as? Tile ?: Tile()).apply { bind(position) }
            }
            setSelection(initial)
        }
        val dialog = AlertDialog.Builder(this).setTitle(getString(R.string.page_thumbnails)).setView(grid)
            .setNegativeButton(getString(R.string.close), null).create()
        grid.setOnItemClickListener { _, _, target, _ ->
            dialog.dismiss()
            if (textPages == null) jump(target)
            else if (screenTextPages(doc) === textPages) jumpToPresentedPage(doc, target)
        }
        dialog.setOnDismissListener {
            if (pageThumbnailDialog === dialog) pageThumbnailDialog = null
            renderer.execute { thumbnailDocument?.close() }
            renderer.shutdown()
        }
        pageThumbnailDialog = dialog
        dialog.show()
        val height = (resources.displayMetrics.heightPixels * 0.62f).roundToInt()
        grid.layoutParams = grid.layoutParams.apply { this.height = height }
    }

    private fun showMarks(initialType: Int = R.string.annotation_all) {
        val book = current ?: return
        val doc = document ?: return
        val location = readerBookmarkLocation() ?: return
        fun here(mark: PageMark) = mark.page == location.page &&
            (mark.sourceOffset ?: location.pageStart) == (location.offset ?: location.pageStart)
        var marks = library.marks(book.id)
        val highlights = library.highlightEntries(book.id)
        val pdfHighlights = library.pdfHighlights(book.id)
        val glossary = (document as? Epub)?.glossary.orEmpty()
        val measured = usesMeasuredText(doc, readerLayout)
        fun annotationPage(canonical: Int, localOffset: Int? = null): Int? =
            if (measured) measuredPageNumber(doc, canonical, localOffset) else canonical + 1
        fun sourceHint(mark: PageMark): String? {
            val offset = when {
                doc is Epub && doc.isReflowable(mark.page) -> {
                    val first = doc.chapterAtPage(mark.page)?.value ?: return null
                    val start = doc.paginationOffset(first, 0) ?: return null
                    (doc.paginationOffset(mark.page, mark.sourceOffset ?: 0) ?: return null) - start
                }
                doc.format == "TXT" -> mark.sourceOffset ?: doc.sourceOffset(mark.page) ?: return null
                else -> return null
            }
            return getString(R.string.citation_source_position, offset.toLong() + 1)
        }
        fun markRows(): List<AnnotationRow> {
            data class Caption(val location: String, val detail: String?, val note: String?)
            val excerpts = marks.map { doc.bookmarkExcerpt(it) }
            val captions = marks.mapIndexed { index, mark ->
                val offset = mark.sourceOffset?.let { if (doc is Epub) it else doc.sourceOffset(mark.page)?.let { start -> it - start } }
                val location = annotationPage(mark.page, offset)?.let { getString(R.string.annotation_export_page, "$it") }
                    ?: getString(R.string.annotation_bookmarks)
                val detail = mark.bookmarkLabel.takeIf { it.isNotBlank() } ?: excerpts[index]?.takeIf { mark.note.isBlank() }
                Caption(location, detail, mark.note.takeIf { it.isNotBlank() })
            }
            // Count before filtering so that searching never changes a row's identity.
            val counts = captions.groupingBy { it }.eachCount()
            return marks.mapIndexed { index, mark ->
                val caption = captions[index]
                val hint = if (counts.getValue(caption) > 1) sourceHint(mark) else null
                val title = listOfNotNull(caption.location, hint, caption.detail).joinToString(" · ")
                val label = if (caption.note == null) title else "$title · ${caption.note}"
                AnnotationRow(label, if (caption.note == null) R.string.annotation_bookmarks else R.string.annotation_note,
                    listOfNotNull(mark.bookmarkLabel, mark.note, excerpts[index]), bookmarked = mark.bookmarked,
                    actionTitle = title)
            }
        }
        val highlightRows = highlights.map { entry ->
            val first = annotationPage(entry.start.page, entry.start.start)
            val last = annotationPage(entry.end.page, entry.end.end - 1)
            val pages = first?.let { if (last == null || last == first) "$first" else "$first–$last" }
            val kind = if (entry.note.isBlank()) R.string.annotation_highlights else R.string.annotation_note
            val summary = entry.note.ifBlank { entry.quote }.take(65)
            val label = listOfNotNull(pages?.let { getString(R.string.annotation_export_page, it) }, getString(kind), summary)
                .joinToString(" · ")
            AnnotationRow(label, kind, listOf(entry.quote, entry.note), highlighted = !entry.noteOnly)
        } + pdfHighlights.map {
            val text = it.note.ifBlank { it.quote }
            val page = getString(R.string.annotation_export_page, "${it.page + 1}")
            val kind = if (it.note.isBlank()) R.string.annotation_highlights else R.string.annotation_note
            AnnotationRow("$page · ${getString(kind)} · ${text.take(65)}", kind, listOf(it.quote, it.note),
                highlighted = !it.noteOnly)
        }
        var rows = markRows() + highlightRows
        val hasAnnotations = marks.any { it.note.isNotBlank() } || highlights.isNotEmpty() || pdfHighlights.isNotEmpty()
        val largeText = resources.configuration.fontScale >= 1.5f
        val canStudy = hasAnnotations || glossary.isNotEmpty()
        val export = { chooseAnnotationDestination(book) }
        val study = { showStudyCards(marks, highlights, pdfHighlights, glossary) }
        fun bookmarkAction() = getString(if (marks.any { here(it) && it.bookmarked })
            R.string.annotation_remove_bookmark else R.string.annotation_add_bookmark)
        val types = listOf(R.string.annotation_all, R.string.annotation_bookmarks, R.string.annotation_highlights, R.string.annotation_note)
        val search = EditText(this).apply {
            setHint(R.string.annotation_search)
            isSingleLine = true
            configureLiveSearchKeyboard()
        }
        val type = Spinner(this).apply {
            contentDescription = getString(R.string.annotation_type)
            val layout = if (largeText) android.R.layout.simple_list_item_1 else android.R.layout.simple_spinner_dropdown_item
            adapter = ArrayAdapter(this@MainActivity, layout, types.map { getString(it) })
            setSelection(types.indexOf(initialType).coerceAtLeast(0))
        }
        val empty = label(getString(R.string.annotation_no_matches), 15).apply { visibility = View.GONE }
        val items = ArrayAdapter<String>(this, android.R.layout.simple_list_item_1)
        val list = ListView(this)
        val visible = mutableListOf<Int>()
        fun refreshRows() {
            val term = Normalizer.normalize(search.text.toString().trim(), Normalizer.Form.NFC)
            val selected = type.selectedItemPosition.coerceAtLeast(0)
            visible.clear()
            rows.forEachIndexed { index, row ->
                val filter = types[selected]
                val matchesType = when (filter) {
                    R.string.annotation_bookmarks -> row.bookmarked
                    R.string.annotation_highlights -> row.highlighted
                    R.string.annotation_note -> row.kind == R.string.annotation_note
                    else -> true
                }
                if (matchesType &&
                    (term.isEmpty() || row.fields.any { it.contains(term, ignoreCase = true) })) visible.add(index)
            }
            items.setNotifyOnChange(false)
            items.clear()
            items.addAll(visible.map { rows[it].label })
            items.notifyDataSetChanged()
            empty.visibility = if (visible.isEmpty()) View.VISIBLE else View.GONE
        }
        val builder = AlertDialog.Builder(this).setTitle(R.string.annotations)
        if (!largeText) {
            if (hasAnnotations) builder.setNeutralButton(R.string.annotation_export) { _, _ -> export() }
            if (canStudy) builder.setPositiveButton(R.string.study_cards) { _, _ -> study() }
        }
        val dialog = builder.setView(column().apply {
            setPadding(dp(14), dp(4), dp(14), 0)
            addView(search)
            addView(type)
            addView(list, LinearLayout.LayoutParams(-1, (resources.displayMetrics.heightPixels * 0.43f).roundToInt()))
        }).setNegativeButton(getString(R.string.close), null).create()
        // Keep the two current-position actions available even when no saved row matches the filter.
        val bookmark = styledButton(bookmarkAction()).apply {
            setOnClickListener {
                if (current?.id != book.id || document !== doc) {
                    dialog.dismiss()
                    return@setOnClickListener
                }
                toggleReaderBookmark(location)
                marks = library.marks(book.id)
                rows = markRows() + highlightRows
                text = bookmarkAction()
                refreshRows()
            }
        }
        val record = button(getString(R.string.annotation_record_position)) {
            dialog.dismiss()
            val nextSlot = (marks.filter { it.page == location.page }.maxOfOrNull(PageMark::slot) ?: -1) + 1
            editMark(book, location.page, marks.firstOrNull(::here), location.offset, nextSlot)
        }
        list.setItemsCanFocus(true)
        list.addHeaderView(column().apply {
            layoutParams = AbsListView.LayoutParams(-1, -2)
            if (largeText) {
                addView(bookmark)
                addView(record)
            } else addView(LinearLayout(this@MainActivity).apply {
                addView(bookmark, LinearLayout.LayoutParams(0, -2, 1f))
                addView(record, LinearLayout.LayoutParams(0, -2, 1f))
            })
            addView(empty)
        }, null, false)
        if (largeText && canStudy) {
            list.addHeaderView(column().apply {
                layoutParams = AbsListView.LayoutParams(-1, -2)
                if (hasAnnotations) addView(button(getString(R.string.annotation_export)) {
                    dialog.dismiss()
                    export()
                })
                addView(button(getString(R.string.study_cards)) {
                    dialog.dismiss()
                    study()
                })
            }, null, false)
        }
        list.adapter = items
        list.setOnItemClickListener { _, _, displayIndex, _ ->
            val index = visible[displayIndex - list.headerViewsCount]
            dialog.dismiss()
            if (index < marks.size) {
                val mark = marks[index]
                val selectedType = types[type.selectedItemPosition.coerceAtLeast(0)]
                val excerpt = AnnotationExcerpt(mark.page, mark.sourceOffset ?: 0, note = mark.note)
                val actions = buildList {
                    add(R.string.annotation_jump)
                    if (mark.bookmarked && selectedType != R.string.annotation_note) add(R.string.annotation_rename_bookmark)
                    add(R.string.annotation_edit_note)
                    if (mark.note.isNotBlank()) {
                        add(R.string.annotation_copy)
                        add(R.string.annotation_share)
                    }
                    if (mark.bookmarked && selectedType != R.string.annotation_note) add(R.string.annotation_remove_bookmark)
                    if (mark.note.isNotBlank() && selectedType != R.string.annotation_bookmarks) add(R.string.annotation_delete_note)
                }
                AlertDialog.Builder(this).setTitle(rows[index].actionTitle)
                    .setItems(actions.map { getString(it) }.toTypedArray()) { _, option ->
                        when (actions[option]) {
                            R.string.annotation_jump -> jumpToMark(mark)
                            R.string.annotation_rename_bookmark -> editPageNote(
                                PageNoteDraft(book.id, mark, creating = false, editingName = true))
                            R.string.annotation_edit_note -> editMark(book, mark.page, mark)
                            R.string.annotation_copy -> copyAnnotation(book, excerpt)
                            R.string.annotation_share -> shareAnnotation(book, excerpt)
                            R.string.annotation_remove_bookmark, R.string.annotation_delete_note -> {
                                try {
                                    val saved = if (actions[option] == R.string.annotation_remove_bookmark)
                                        library.removeBookmark(book.id, mark)
                                    else library.savePageNote(book.id, mark, creating = false, note = "")
                                    if (!saved) alert(getString(R.string.annotations), getString(R.string.annotation_changed))
                                } catch (_: android.database.sqlite.SQLiteException) {
                                    alert(getString(R.string.annotations), getString(R.string.annotation_save_failed))
                                }
                            }
                        }
                    }.setNegativeButton(getString(R.string.close), null).show()
            } else if (index < marks.size + highlights.size) {
                showTextAnnotationDetails(book, doc, highlights[index - marks.size])
            } else {
                val mark = pdfHighlights[index - marks.size - highlights.size]
                showPdfAnnotationDetails(book, mark)
            }
        }
        search.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(value: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(value: CharSequence?, start: Int, before: Int, count: Int) = refreshRows()
            override fun afterTextChanged(value: Editable?) {}
        })
        type.onItemSelectedListener = object : AdapterView.OnItemSelectedListener {
            override fun onItemSelected(parent: AdapterView<*>?, view: View?, position: Int, id: Long) = refreshRows()
            override fun onNothingSelected(parent: AdapterView<*>?) = refreshRows()
        }
        refreshRows()
        dialog.setReaderListKeys(if (initialType == R.string.annotation_bookmarks) KeyEvent.KEYCODE_D else null)
        dialog.window?.setSoftInputMode(android.view.WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN)
        dialog.show()
    }

    private fun AlertDialog.setReaderListKeys(toggleKey: Int?) {
        // Opening shortcuts may be released after the dialog has taken focus.
        // Only a second press that started in this window should toggle it closed.
        var shortcutDown = false
        setOnKeyListener { _, keyCode, event ->
            val escape = keyCode == KeyEvent.KEYCODE_ESCAPE && event.hasNoModifiers()
            val shortcut = keyCode == toggleKey &&
                event.hasModifiers(KeyEvent.META_CTRL_ON or KeyEvent.META_SHIFT_ON)
            if (keyCode == toggleKey && event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                shortcutDown = shortcut
            }
            if (event.action == KeyEvent.ACTION_UP) {
                if ((escape || shortcut && shortcutDown) && !event.isCanceled) dismiss()
                if (keyCode == toggleKey) shortcutDown = false
            }
            escape || shortcut
        }
    }

    private class AnnotationRow(val label: String, val kind: Int, fields: List<String>,
                                val bookmarked: Boolean = false, val highlighted: Boolean = false,
                                val actionTitle: String = label) {
        // Keep original labels and source offsets intact. Normalize once per row, not per keystroke.
        val fields = fields.map { Normalizer.normalize(it, Normalizer.Form.NFC) }
    }

    private fun showTextAnnotationDetails(book: Book, doc: NativeDocument, entry: HighlightEntry, inline: Boolean = false) {
        val supportsNotes = supportsTextSelectionNotes(doc)
        showAnnotationDetails(book, entry.annotationExcerpt(), R.string.annotation_edit_note,
            onJump = if (inline) null else { { jumpToText(entry.start.page, entry.start.start) } },
            onEdit = {
                editSelectionNote(SelectionNoteDraft(book, entry, returnToList = !inline, refreshSource = supportsNotes))
            },
            onDelete = {
                library.deleteHighlightEntry(book.id, entry)
                if (inline) refreshReaderLayout() else showReader()
            },
            onClearHighlight = if (!entry.noteOnly && supportsNotes) {
                { library.clearTextHighlight(book.id, entry) }
            } else null,
            onCleared = { refreshReaderLayout(); if (!inline) showMarks() })
    }

    private fun showAnnotationDetails(
        book: Book,
        excerpt: AnnotationExcerpt,
        editLabel: Int,
        onJump: (() -> Unit)?,
        onEdit: () -> Unit,
        onDelete: () -> Unit,
        onClearHighlight: (() -> Unit)? = null,
        onCleared: () -> Unit = { refreshReaderLayout(); showMarks() },
    ) {
        val dialog = AlertDialog.Builder(this)
            .setTitle(if (excerpt.note.isBlank()) R.string.annotation_highlights else R.string.annotation_note)
            .setNegativeButton(R.string.close, null)
            .create()
        dialog.setView(ScrollView(this).apply {
            addView(column().apply {
                setPadding(dp(20), dp(8), dp(20), dp(12))
                val content = listOf(excerpt.quote, excerpt.note).filter(String::isNotBlank).joinToString("\n\n")
                if (content.isNotEmpty()) addView(label(content, 16), LinearLayout.LayoutParams(-1, -2))
                if (onJump != null) addView(button(getString(R.string.annotation_jump)) { dialog.dismiss(); onJump() })
                addView(button(getString(editLabel)) { dialog.dismiss(); onEdit() })
                addView(button(getString(R.string.annotation_copy)) { copyAnnotation(book, excerpt) })
                addView(button(getString(R.string.annotation_share)) { shareAnnotation(book, excerpt) })
                if (onClearHighlight != null) addView(button(getString(R.string.annotation_clear_highlight)) {
                    try {
                        onClearHighlight()
                    } catch (_: android.database.sqlite.SQLiteException) {
                        alert(getString(R.string.annotations), getString(R.string.annotation_save_failed))
                        return@button
                    }
                    dialog.dismiss()
                    onCleared()
                })
                addView(button(getString(R.string.annotation_delete)) { dialog.dismiss(); onDelete() })
            })
        })
        dialog.show()
    }

    private fun showPdfAnnotationDetails(book: Book, mark: PdfHighlight, refreshInline: (() -> Unit)? = null) {
        fun refresh() = refreshInline?.invoke() ?: refreshReaderLayout()
        val refreshAfterEdit = {
            refresh()
            if (refreshInline == null) showMarks()
        }
        showAnnotationDetails(book, AnnotationExcerpt(mark.page, 0, mark.quote, mark.note), R.string.annotation_edit,
            onJump = if (refreshInline == null) {
                { jumpToPageGeometryAnnotation(mark) }
            } else null,
            onEdit = { editSelectionNote(SelectionNoteDraft(book, mark, returnToList = refreshInline == null), refreshInline) },
            onDelete = {
                library.deletePdfHighlight(book.id, mark)
                clearPdfAnnotationHit(mark)
                refresh()
            },
            onClearHighlight = if (!mark.noteOnly) {
                {
                    library.clearPdfHighlight(book.id, mark)
                    clearPdfAnnotationHit(mark)
                }
            } else null,
            onCleared = refreshAfterEdit)
    }

    private fun jumpToPageGeometryAnnotation(mark: PdfHighlight) {
        val target = (document as? Epub)?.takeIf { mark.page in it.fixedSheets.indices }
            ?.let { mark.bounds.firstOrNull() }
            ?.let { NativeDocument.FixedContentsPosition(it.centerX(), it.centerY()) }
        jump(mark.page, hit = AndroidPdfSearch.Hit(mark.page, mark.bounds, mark.quote, 1, annotation = true), fixedPosition = target)
    }

    private fun addTextSelectionNote(book: Book, segments: List<TextHighlight>, inlineSource: Boolean = false) {
        if (segments.none { it.quote.isNotBlank() }) return
        val existing = library.findTextSelection(book.id, segments)
        val entry = existing ?: HighlightEntry.fromSegments(segments.map { it.copy(noteOnly = true) }, "")
        editSelectionNote(SelectionNoteDraft(book, entry, creating = existing == null, refreshSource = inlineSource))
    }

    private fun editSelectionNote(draft: SelectionNoteDraft, refreshInline: (() -> Unit)? = null) {
        if (draft.bookId != current?.id) return
        val target = draft.target
        val styles = annotationStyleField(draft.style, target.noteOnly)
        val editor = SelectionNoteEditor(this, draft, styles) { field ->
            ScrollView(this).apply {
                addView(column().apply {
                    setPadding(dp(18), dp(8), dp(18), 0)
                    addView(label(target.quote.take(240), 15))
                    addView(styles, LinearLayout.LayoutParams(-1, -2))
                    addView(field)
                })
            }
        }
        noteEditor = editor
        editor.show(library, onClosed = { if (noteEditor === editor) noteEditor = null }) { note, style ->
            if (target is PdfHighlight && target.noteOnly && note.isBlank() && style == null) clearPdfAnnotationHit(target)
            // Inline views belong to the old window after recreation. Redraw the restored viewport instead.
            if (refreshInline != null) refreshInline()
            else if (draft.refreshSource || style != null) refreshReaderLayout()
            if (draft.returnToList) showMarks()
        }
    }

    private fun supportsTextSelectionNotes(doc: NativeDocument): Boolean =
        doc.format == "TXT" || doc is Epub && doc.fixedSheets.isEmpty()

    private fun supportsTextSelectionCitation(doc: NativeDocument, page: Int? = null): Boolean =
        doc.format == "TXT" || doc is Epub && (page == null || doc.isReflowable(page))

    private fun copySelectionWithSource(doc: NativeDocument, book: Book, segments: List<TextHighlight>) {
        val start = segments.firstOrNull() ?: return
        copySelectionWithSource(doc, book, start.page, start.start, segments.joinToString("") { it.quote })
    }

    private fun copySelectionWithSource(doc: NativeDocument, book: Book, page: Int, offset: Int, quote: String) {
        if (document !== doc || current?.id != book.id || page !in 0 until doc.pageCount || quote.isBlank()) return
        val location = when {
            doc.format == "TXT" -> {
                val start = doc.sourceOffset(page) ?: return
                getString(R.string.citation_source_position, start.toLong() + offset + 1)
            }
            doc is Epub && doc.isReflowable(page) -> {
                val (number, title) = doc.readingChapterLabel(page)
                val chapter = getString(R.string.chapter_number, number)
                if (title.isBlank() || title == chapter) chapter else "$chapter · $title"
            }
            doc.pdfSource != null || doc is Epub && page in doc.fixedSheets.indices -> getString(R.string.physical_page, page + 1)
            else -> return
        }
        copyCitation(annotationCitationText(this, book, location, quote), R.string.copy_selection_failed)
    }

    private fun copyCitation(text: String, failure: Int) {
        try {
            getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText(null, text))
        } catch (_: RuntimeException) {
            android.widget.Toast.makeText(this, failure, android.widget.Toast.LENGTH_SHORT).show()
            return
        }
        // Android 13 and later already show a system clipboard confirmation.
        if (Build.VERSION.SDK_INT < 33) {
            android.widget.Toast.makeText(this, R.string.annotation_copied, android.widget.Toast.LENGTH_SHORT).show()
        }
    }

    private fun isReaderSelectionAction(id: Int): Boolean =
        id == HIGHLIGHT_SELECTION || id == HIGHLIGHT_STYLE_SELECTION || id == ADD_SELECTION_NOTE ||
            id == TRANSLATE_SELECTION || id == FIND_SELECTION || id == GLOSSARY_SELECTION || id == COPY_SELECTION_WITH_SOURCE

    private fun openSelectedTextTool(doc: NativeDocument, mode: ActionMode, action: Int, selection: String): Boolean {
        if (action == GLOSSARY_SELECTION && doc is Epub) {
            mode.finish()
            showGlossary(doc, selection)
            return true
        }
        if (action != TRANSLATE_SELECTION && action != FIND_SELECTION) return false
        mode.finish()
        if (action == FIND_SELECTION) submitReaderFind(doc, selection)
        else showTranslation(selection)
        return true
    }

    private fun annotationStyleField(style: PdfMarkStyle?, noteOnly: Boolean): Spinner = Spinner(this).apply {
        val styles = PdfMarkStyle.entries.map { getString(it.titleResource) }
        val titles = if (noteOnly) listOf(getString(R.string.annotation_no_highlight)) + styles else styles
        contentDescription = getString(R.string.annotation_style)
        adapter = ArrayAdapter(this@MainActivity, android.R.layout.simple_list_item_1, titles)
        setSelection(style?.let { it.ordinal + if (noteOnly) 1 else 0 } ?: 0)
        minimumHeight = dp(48)
    }

    private data class StudyCard(val excerpt: AnnotationExcerpt, val isGlossary: Boolean = false, val locate: () -> Unit)

    private fun showStudyCards(
        marks: List<PageMark>, highlights: List<HighlightEntry>, fixed: List<PdfHighlight>, glossary: List<EpubGlossaryEntry>
    ) {
        val notes = marks.filter { it.note.isNotBlank() }.map { mark ->
            StudyCard(AnnotationExcerpt(mark.page, mark.sourceOffset ?: 0, note = mark.note)) {
                jumpToMark(mark)
            }
        }
        val text = highlights.map { entry ->
            val start = entry.start
            StudyCard(entry.annotationExcerpt()) {
                jumpToText(start.page, start.start)
            }
        }
        val original = fixed.map { mark ->
            StudyCard(AnnotationExcerpt(mark.page, 0, mark.quote, mark.note)) {
                jumpToPageGeometryAnnotation(mark)
            }
        }
        val terms = glossary.map { entry ->
            StudyCard(AnnotationExcerpt(entry.page, entry.offset ?: 0, entry.term, entry.definition), isGlossary = true) {
                (document as? Epub)?.let { jumpToGlossaryTerm(it, entry) }
            }
        }
        val cards = (notes + text + original).sortedWith(compareBy({ it.excerpt.page }, { it.excerpt.offset })) + terms
        if (cards.isEmpty()) return
        var index = 0
        var showingNote = false
        val position = label("", 15).apply { accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE }
        val location = label("", 15)
        val side = label("", 16, bold = true)
        val content = label("", 18).apply {
            gravity = Gravity.TOP or Gravity.START
            setTextIsSelectable(true)
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        }
        val largeText = resources.configuration.fontScale >= 1.5f
        val scroll = ScrollView(this)
        val flip = button("") { }
        val previous = button(getString(R.string.study_previous)) { }
        val next = button(getString(R.string.study_next)) { }
        fun refresh() {
            val current = cards[index]
            val card = current.excerpt
            val noteSide = showingNote || card.quote.isEmpty()
            position.text = getString(R.string.study_count, index + 1, cards.size)
            location.text = card.location(this)
            side.setText(if (current.isGlossary) {
                if (noteSide) R.string.study_definition else R.string.study_term
            } else if (noteSide) R.string.annotation_note else R.string.annotation_excerpt)
            content.text = if (noteSide) card.note else card.quote
            scroll.scrollTo(0, 0)
            flip.visibility = if (card.quote.isNotEmpty() && card.note.isNotEmpty()) View.VISIBLE else View.GONE
            flip.setText(if (current.isGlossary) {
                if (noteSide) R.string.study_show_term else R.string.study_show_definition
            } else if (noteSide) R.string.study_show_excerpt else R.string.study_show_note)
            previous.isEnabled = index > 0
            next.isEnabled = index + 1 < cards.size
            previous.alpha = if (previous.isEnabled) 1f else 0.45f
            next.alpha = if (next.isEnabled) 1f else 0.45f
        }
        flip.setOnClickListener { showingNote = !showingNote; refresh() }
        previous.setOnClickListener { index -= 1; showingNote = false; refresh() }
        next.setOnClickListener { index += 1; showingNote = false; refresh() }
        refresh()
        val dialog = AlertDialog.Builder(this).setTitle(R.string.study_cards)
            .setNegativeButton(R.string.close, null)
            .apply {
                if (!largeText) setPositiveButton(R.string.annotation_jump) { _, _ -> cards[index].locate() }
            }.create()
        val navigation = row().apply {
            addView(previous, LinearLayout.LayoutParams(0, -2, 1f))
            addView(next, LinearLayout.LayoutParams(0, -2, 1f))
        }
        val body = column().apply {
            setPadding(dp(18), dp(8), dp(18), dp(12))
            addView(position)
            addView(location)
            if (largeText) {
                addView(navigation)
                addView(button(getString(R.string.annotation_jump)) {
                    dialog.dismiss()
                    cards[index].locate()
                })
                addView(flip)
                addView(side)
                addView(content, LinearLayout.LayoutParams(-1, -2))
            } else {
                addView(side)
                scroll.addView(content)
                addView(scroll, LinearLayout.LayoutParams(-1, (resources.displayMetrics.heightPixels * 0.24f).roundToInt()))
                addView(flip)
                addView(navigation)
            }
        }
        if (largeText) {
            scroll.addView(body)
            dialog.setView(scroll)
        } else {
            dialog.setView(body)
        }
        dialog.show()
    }

    private fun copyAnnotation(book: Book, excerpt: AnnotationExcerpt) =
        copyCitation(excerpt.shareText(this, book), R.string.annotation_copy_failed)

    private fun shareAnnotation(book: Book, excerpt: AnnotationExcerpt) {
        startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, excerpt.shareText(this@MainActivity, book))
        }, getString(R.string.annotation_share)))
    }

    @Suppress("DEPRECATION")
    private fun chooseAnnotationDestination(book: Book) {
        if (annotationExportBookId != null) return
        annotationExportBookId = book.id
        try {
            startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                type = "text/markdown"
                addCategory(Intent.CATEGORY_OPENABLE)
                putExtra(Intent.EXTRA_TITLE, annotationFilename(this@MainActivity, book.title))
            }, SAVE_ANNOTATIONS)
        } catch (_: android.content.ActivityNotFoundException) {
            annotationExportBookId = null
            alert(getString(R.string.annotation_export), getString(R.string.annotation_export_failed))
        }
    }

    private fun exportAnnotations(bookId: String, destination: Uri) {
        worker.execute {
            val result = runCatching {
                val book = library.books().first { it.id == bookId }
                val notes = library.marks(bookId).filter { it.note.isNotBlank() }.map {
                    AnnotationExcerpt(it.page, it.sourceOffset ?: 0, note = it.note)
                }
                val text = library.highlightEntries(bookId).map(HighlightEntry::annotationExcerpt)
                val fixed = library.pdfHighlights(bookId).map { AnnotationExcerpt(it.page, 0, it.quote, it.note) }
                val markdown = annotationMarkdown(this, book, notes + text + fixed)
                val stream = checkNotNull(contentResolver.openOutputStream(destination, "wt"))
                stream.bufferedWriter(Charsets.UTF_8).use { it.write(markdown) }
            }
            runOnUiThread {
                if (isDestroyed || isFinishing) return@runOnUiThread
                alert(getString(R.string.annotation_export), getString(
                    if (result.isSuccess) R.string.annotation_exported else R.string.annotation_export_failed))
            }
        }
    }

    private fun clearPdfAnnotationHit(mark: PdfHighlight) {
        if (pdfSearchHit?.let { it.annotation && it.page == mark.page && it.bounds == mark.bounds } == true) pdfSearchHit = null
    }

    private data class ReaderBookmarkLocation(val page: Int, val offset: Int?, val pageStart: Int?)

    private fun readerBookmarkLocation(): ReaderBookmarkLocation? {
        val doc = document ?: return null
        if (page !in 0 until doc.pageCount) return null
        return ReaderBookmarkLocation(page, currentBookmarkOffset(), if (doc is Epub) 0 else doc.sourceOffset(page))
    }

    private fun toggleReaderBookmark(location: ReaderBookmarkLocation? = readerBookmarkLocation()) {
        val book = current ?: return
        if (location == null) return
        try {
            val active = library.toggleBookmark(book.id, location.page, location.offset, location.pageStart)
            android.widget.Toast.makeText(this,
                if (active) R.string.annotation_bookmark_added else R.string.annotation_bookmark_removed,
                android.widget.Toast.LENGTH_SHORT).show()
        } catch (_: android.database.sqlite.SQLiteException) {
            alert(getString(R.string.annotations), getString(R.string.annotation_save_failed))
        }
    }

    private fun currentBookmarkOffset(): Int? {
        val doc = document ?: return null
        val pageStart = doc.sourceOffset(page)
        val textOffset = captureContinuousViewport()?.continuousTextOffset
        return when {
            doc is Epub && usesMeasuredText(doc, readerLayout) -> readerSourceOffset ?: 0
            doc is Epub -> textOffset ?: readerSourceOffset?.let { doc.verticalAnchor(page, it) }
            usesMeasuredText(doc, readerLayout) -> readerSourceOffset ?: pageStart
            pageStart != null && textOffset != null -> pageStart + textOffset
            else -> pageStart
        }
    }

    private fun jumpToMark(mark: PageMark) {
        val doc = document ?: return
        val offset = mark.sourceOffset
        if (doc is Epub && offset != null) {
            jumpToText(mark.page, offset)
            return
        }
        val withinPage = if (offset != null && readerLayout == ReaderLayout.CONTINUOUS &&
            doc.pageAtOffset(offset) == mark.page) {
            doc.sourceOffset(mark.page)?.let { offset - it }?.takeIf { it > 0 }
        } else null
        jump(mark.page, offset, continuousTextOffset = withinPage)
    }

    private fun editMark(book: Book, target: Int, mark: PageMark?, bookmarkOffset: Int? = null, newSlot: Int = 0) {
        editPageNote(PageNoteDraft(book.id, mark ?: PageMark(target, "", bookmarkOffset, newSlot), creating = mark == null))
    }

    private fun editPageNote(draft: PageNoteDraft) {
        if (draft.bookId != current?.id) return
        val editor = PageNoteEditor(this, draft)
        noteEditor = editor
        editor.show(library, onClosed = { if (noteEditor === editor) noteEditor = null }) { showMarks() }
    }

    private fun showTranslation(original: String, pageText: (() -> String?)? = null) {
        val languages = ReaderTranslation.Language.entries
        val sourceKey = "translation_源语言"
        val targetKey = "translation_目标语言"
        fun languagePicker(key: String, role: Int, default: ReaderTranslation.Language) = Spinner(this).apply {
            adapter = ArrayAdapter(this@MainActivity, android.R.layout.simple_list_item_1, languages.map { getString(it.titleResource) })
            val value = preferences.getString(key, default.name)
            setSelection(languages.indexOfFirst { it.name == value }.takeIf { it >= 0 } ?: default.ordinal)
            contentDescription = getString(role)
            minimumHeight = dp(48)
        }
        val source = languagePicker(sourceKey, R.string.translation_source, ReaderTranslation.Language.ENGLISH)
        val target = languagePicker(targetKey, R.string.translation_target, ReaderTranslation.Language.CHINESE)
        val input = EditText(this).apply {
            setHint(R.string.translation_input)
            minLines = 2
            maxLines = 5
            setText(original.take(ReaderTranslation.MAX_INPUT))
        }
        val translate = Button(this, null, android.R.attr.borderlessButtonStyle).apply {
            setText(R.string.translate)
            minimumHeight = dp(48)
        }
        val download = Button(this, null, android.R.attr.borderlessButtonStyle).apply {
            setText(R.string.translation_download)
            minimumHeight = dp(48)
        }
        val status = label(getString(R.string.translation_prompt), 14).apply {
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        }
        val output = label("", 17).apply { setTextIsSelectable(true) }
        fun clearTranslation() {
            if (!input.isEnabled) return
            output.text = ""
            status.setText(R.string.translation_prompt)
        }
        var editedInput = false
        input.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(value: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(value: CharSequence?, start: Int, before: Int, count: Int) {
                editedInput = true
                clearTranslation()
            }
            override fun afterTextChanged(value: Editable?) {}
        })
        val languageChange = object : AdapterView.OnItemSelectedListener {
            override fun onItemSelected(parent: AdapterView<*>?, view: View?, position: Int, id: Long) = clearTranslation()
            override fun onNothingSelected(parent: AdapterView<*>?) = clearTranslation()
        }
        source.onItemSelectedListener = languageChange
        target.onItemSelectedListener = languageChange
        val dialog = AlertDialog.Builder(this).setTitle(getString(R.string.translate))
            .setView(ScrollView(this).apply {
                addView(column().apply {
                    setPadding(dp(18), dp(8), dp(18), dp(12))
                    addView(label(getString(R.string.translation_source), 14))
                    addView(source, LinearLayout.LayoutParams(-1, -2))
                    addView(label(getString(R.string.translation_target), 14))
                    addView(target, LinearLayout.LayoutParams(-1, -2))
                    addView(input)
                    addView(translate, LinearLayout.LayoutParams(-1, -2))
                    addView(download, LinearLayout.LayoutParams(-1, -2))
                    addView(status)
                    addView(output)
                })
            }).setNegativeButton(getString(R.string.close), null)
            .create()
        dialog.setOnShowListener {
            fun run(allowDownload: Boolean) {
                val from = languages[source.selectedItemPosition]
                val to = languages[target.selectedItemPosition]
                val text = input.text.toString()
                preferences.edit().putString(sourceKey, from.name)
                    .putString(targetKey, to.name).apply()
                val controls = listOf(input, source, target, translate, download)
                controls.forEach { it.isEnabled = false }
                output.text = ""
                status.setText(if (allowDownload) R.string.translation_preparing else R.string.translation_running)
                worker.execute {
                    val result = runCatching { ReaderTranslation.translate(text, from, to, allowDownload) }
                    runOnUiThread {
                        if (!dialog.isShowing || isDestroyed || isFinishing) return@runOnUiThread
                        controls.forEach { it.isEnabled = true }
                        result.onSuccess {
                            output.text = it
                            status.setText(R.string.translation_output)
                        }.onFailure {
                            status.text = when (it) {
                                is ReaderTranslation.InvalidInput -> getString(R.string.translation_invalid_input, ReaderTranslation.MAX_INPUT)
                                is ReaderTranslation.SameLanguage -> getString(R.string.translation_same_language)
                                is ReaderTranslation.ModelRequired -> getString(R.string.translation_model_required)
                                else -> getString(R.string.translation_failed)
                            }
                        }
                    }
                }
            }
            translate.setOnClickListener { run(false) }
            download.setOnClickListener { run(true) }
        }
        dialog.show()
        if (pageText != null) {
            worker.execute {
                val text = runCatching(pageText).getOrNull() ?: return@execute
                runOnUiThread {
                    if (dialog.isShowing && !isDestroyed && !isFinishing && !editedInput && input.isEnabled) {
                        input.setText(text.take(ReaderTranslation.MAX_INPUT))
                    }
                }
            }
        }
    }

    private fun showOcr() {
        val doc = document?.takeIf { it.hasFixedPages } ?: return
        val book = current
        val file = book?.let(library::file) ?: previewFile ?: return
        val originalPage = page
        val status = label(getString(R.string.ocr_prompt), 14).apply {
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        }
        val scripts = ReaderOcr.Script.entries
        val language = Spinner(this).apply {
            adapter = ArrayAdapter(this@MainActivity, android.R.layout.simple_list_item_1, scripts.map { getString(it.titleResource) })
            val saved = scripts.indexOfFirst { it.name == preferences.getString("ocr_script", null) }
            setSelection(saved.coerceAtLeast(0))
            contentDescription = getString(R.string.ocr_language)
            minimumHeight = dp(48)
        }
        var savedText = book?.let { library.recognizedPages(it.id)[originalPage] }.orEmpty()
        val field = EditText(this).apply {
            setHint(R.string.ocr_text)
            minLines = 3
            maxLines = 9
            gravity = Gravity.TOP
            setText(savedText)
        }
        val run = Button(this, null, android.R.attr.borderlessButtonStyle).apply {
            setText(R.string.ocr_recognize)
            minimumHeight = dp(48)
        }
        val clear = Button(this, null, android.R.attr.borderlessButtonStyle).apply {
            setText(R.string.ocr_clear_text)
            visibility = if (savedText.isEmpty()) View.GONE else View.VISIBLE
        }
        fun saveText(text: String) {
            if (book == null) return
            try {
                library.saveOcr(book.id, originalPage, text)
                if (text != savedText) {
                    savedText = text
                    readerFind?.takeIf { it.document === doc }?.apply {
                        results = null
                        query = null
                    }
                    clearReaderFindMatches()
                    cancelReaderFindStep()
                }
                clear.visibility = if (text.isEmpty()) View.GONE else View.VISIBLE
                if (text.isEmpty()) field.setText("")
                status.setText(if (text.isEmpty()) R.string.ocr_cleared else R.string.ocr_saved)
            } catch (_: Exception) {
                status.setText(R.string.ocr_save_failed)
            }
        }
        clear.setOnClickListener {
            AlertDialog.Builder(this)
                .setTitle(R.string.ocr_clear_confirmation)
                .setNegativeButton(R.string.cancel, null)
                .setPositiveButton(R.string.clear_query) { _, _ -> saveText("") }
                .show()
        }
        val dialog = AlertDialog.Builder(this).setTitle(getString(R.string.ocr_page, originalPage + 1))
            .setView(ScrollView(this).apply {
                addView(column().apply {
                    setPadding(dp(18), dp(8), dp(18), 0)
                    addView(status, LinearLayout.LayoutParams(-1, -2))
                    addView(language, LinearLayout.LayoutParams(-1, -2))
                    addView(run, LinearLayout.LayoutParams(-1, -2))
                    addView(field, LinearLayout.LayoutParams(-1, -2))
                    addView(clear, LinearLayout.LayoutParams(-1, -2))
                })
            })
            .setNegativeButton(getString(R.string.close), null)
            .apply { if (book != null) setPositiveButton(getString(R.string.save), null) }
            .create()
        var request: Future<*>? = null
        var generation = 0
        dialog.setOnDismissListener { request?.cancel(false) }
        dialog.setOnShowListener {
            val save = dialog.getButton(AlertDialog.BUTTON_POSITIVE)
            fun setRecognizing(active: Boolean) {
                run.setText(if (active) R.string.ocr_cancel else R.string.ocr_recognize)
                save?.isEnabled = !active
                clear.isEnabled = !active
                field.isEnabled = !active
                language.isEnabled = !active
            }
            run.setOnClickListener {
                val activeRequest = request
                val token = ++generation
                if (activeRequest != null) {
                    // Let an in-flight ML Kit task finish before its bitmap is released.
                    activeRequest.cancel(false)
                    request = null
                    setRecognizing(false)
                    status.setText(R.string.ocr_cancelled)
                    return@setOnClickListener
                }
                setRecognizing(true)
                val script = scripts[language.selectedItemPosition.coerceAtLeast(0)]
                preferences.edit().putString("ocr_script", script.name).apply()
                status.setText(R.string.ocr_running)
                request = worker.submit {
                    val result = runCatching { ReaderOcr.recognize(file, originalPage, script) }
                    runOnUiThread {
                        if (token != generation || !dialog.isShowing || isDestroyed || isFinishing) return@runOnUiThread
                        request = null
                        setRecognizing(false)
                        result.onSuccess { text ->
                            status.setText(if (text.isEmpty()) R.string.ocr_empty else R.string.ocr_complete)
                            if (text.isNotEmpty()) field.setText(text)
                        }.onFailure { status.setText(R.string.ocr_failed) }
                    }
                }
            }
            if (book != null) save?.setOnClickListener {
                saveText(field.text.toString().trim())
            }
        }
        dialog.show()
    }

    private class ReaderFindSession(val document: NativeDocument) {
        var draft = ""
        var results: ReaderFindResults? = null
        var query: ReaderFindQuery? = null
    }

    private fun findSession(doc: NativeDocument): ReaderFindSession = readerFind?.takeIf { it.document === doc }
        ?: ReaderFindSession(doc).also { readerFind = it }

    private fun retainReaderFind(): RetainedReaderFind? {
        val session = readerFind?.takeIf { it.document === document } ?: return null
        val doc = session.document
        val snapshot = session.query?.takeUnless { doc.textPaginationPending }?.let { query ->
            RetainedReaderFind.Query(query.id, query.term, query.recognized, query.fixed, doc.pageCount,
                readerFindOccurrence, pdfSearchHit, textSearchMatch, jumpHistory, query.batches.values.map { batch ->
                    val rows = batch.results
                    RetainedReaderFind.Batch(batch.page, batch.matches, rows.selected, rows.firstVisible, rows.top,
                        rows === session.results)
                })
        }
        return RetainedReaderFind(current?.id, previewResume?.id, doc.format, doc.textEncoding, session.draft, snapshot)
    }

    private fun restoreReaderFind(doc: NativeDocument, state: RetainedReaderFind) {
        if (state.book != current?.id || state.preview != previewResume?.id ||
            state.format != doc.format || state.encoding != doc.textEncoding) return
        val session = findSession(doc)
        session.draft = state.draft
        val saved = state.query ?: return
        if (saved.pages != doc.pageCount || saved.fixed != canRenderFixedEpub(doc) ||
            saved.recognized != current?.let { library.recognizedPages(it.id) }.orEmpty()) return
        readerFindSequence = saved.id
        val query = ReaderFindQuery(saved.id, saved.term, saved.recognized, saved.fixed, doc.pdfSource)
        session.query = query
        for (batch in saved.batches) {
            val rows = cacheFindBatch(session, query, batch.page, batch.matches).results
            rows.selected = batch.selected
            rows.firstVisible = batch.firstVisible
            rows.top = batch.top
            if (batch.current) session.results = rows
        }
        readerFindOccurrence = saved.occurrence
        pdfSearchHit = saved.hit
        textSearchMatch = saved.textMatch
        jumpHistory = saved.history
    }

    private fun clearReaderFindMatches() {
        // A saved preview can contain a search rectangle without a live result row.
        // Keep locations in both directions, including separate jumps to user annotations.
        jumpHistory = jumpHistory.copy(points = jumpHistory.points.map { origin ->
            if (origin.pdfHit?.annotation == false || origin.findOccurrence != null || origin.textMatch.isNotEmpty()) {
                origin.copy(pdfHit = origin.pdfHit?.takeIf { it.annotation }, textMatch = emptyList(), findOccurrence = null)
            } else origin
        })
        readerFindOccurrence = null
        if (textSearchMatch.isNotEmpty()) {
            textSearchMatch = emptyList()
            pendingFixedSearchFocus = null
            refreshReaderLayout()
        }
        val hit = pdfSearchHit?.takeUnless { it.annotation } ?: return
        pdfSearchHit = null
        displayedFixedPage(hit.page)?.showSearchMatch(emptyList(), focus = false)
    }

    private fun displayedFixedPage(index: Int): FixedPageView? {
        val host = (readerBody as? FrameLayout)?.getChildAt(0) as? ViewGroup ?: return null
        for (child in 0 until host.childCount) {
            val view = host.getChildAt(child) as? FixedPageView ?: continue
            if (view.originalPage == index) return view
        }
        return null
    }

    private fun submitReaderFind(doc: NativeDocument, term: String, draft: String = term) {
        if (document !== doc || term.isBlank()) return
        cancelReaderFindStep()
        val session = findSession(doc)
        session.draft = draft
        if (session.results?.term != term) session.results = null
        val query = session.query?.takeIf { it.term == term } ?: ReaderFindQuery(
            ++readerFindSequence, term, current?.let { library.recognizedPages(it.id) }.orEmpty(),
            canRenderFixedEpub(doc), doc.pdfSource
        ).also {
            clearReaderFindMatches()
            session.query = it
            updateReaderFindControls()
        }
        searchBatch(session, query, query.first)
    }

    private fun findText() {
        val doc = document ?: return
        cancelReaderFindStep()
        val session = findSession(doc)
        val input = EditText(this).apply {
            hint = getString(R.string.search_term)
            setSingleLine(true)
            imeOptions = android.view.inputmethod.EditorInfo.IME_ACTION_SEARCH or
                android.view.inputmethod.EditorInfo.IME_FLAG_NO_EXTRACT_UI
            setText(session.draft)
            setSelection(length())
        }
        val rangeMessage = label(getString(R.string.search_page_out_of_range), 14).apply {
            visibility = View.GONE
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        }
        val clear = readerIcon(getString(R.string.clear_search), android.R.drawable.ic_menu_close_clear_cancel) {
            session.results = null
            session.query = null
            clearReaderFindMatches()
            updateReaderFindControls()
            input.requestFocus()
            input.text.clear()
        }.apply { visibility = View.GONE }
        val pageAction = button("") {}.apply { visibility = View.GONE }
        val printedAction = button("") {}.apply { visibility = View.GONE }
        val previousResults = button(getString(R.string.search_results)) {}.apply { visibility = View.GONE }
        val dialog = AlertDialog.Builder(this).setTitle(R.string.find_in_book)
            .setView(ScrollView(this).apply { addView(column().apply {
                setPadding(dp(24), 0, dp(24), 0)
                addView(row().apply {
                    setPadding(0, 0, 0, 0)
                    addView(input, LinearLayout.LayoutParams(0, -2, 1f))
                    addView(clear, LinearLayout.LayoutParams(dp(48), dp(48)))
                }, LinearLayout.LayoutParams(-1, -2))
                addView(previousResults, LinearLayout.LayoutParams(-1, -2))
                addView(printedAction, LinearLayout.LayoutParams(-1, -2))
                addView(pageAction, LinearLayout.LayoutParams(-1, -2))
                addView(rangeMessage)
            }, -1, -2) })
            .setNegativeButton(getString(R.string.cancel), null)
            .setPositiveButton(getString(R.string.find), null)
            .create()
        fun pageNumber() = decimalInputDigits(input.text.toString())
        fun availableResults() = session.results?.takeIf {
            val draft = input.text.toString()
            it.term == draft || it.term == draft.trim()
        }
        previousResults.setOnClickListener {
            val results = availableResults() ?: return@setOnClickListener
            dialog.dismiss()
            showSearchHits(session, results)
        }
        pageAction.setOnClickListener {
            val target = pageNumber()?.toIntOrNull() ?: return@setOnClickListener
            if (document !== doc || target !in 1..presentedPageCount(doc)) return@setOnClickListener
            dialog.dismiss()
            jumpToPresentedPage(doc, target - 1)
        }
        var printed = emptyList<EpubPrintedPage>()
        printedAction.setOnClickListener {
            if (document !== doc || printed.isEmpty()) return@setOnClickListener
            val choices = printed.map(::printedPageChoice)
            getSystemService(android.view.inputmethod.InputMethodManager::class.java)
                ?.hideSoftInputFromWindow(input.windowToken, 0)
            AlertDialog.Builder(this).setTitle(R.string.original_pages)
                .setItems(choices.map(PrintedPageChoice::title).toTypedArray()) { _, index ->
                    if (document === doc && dialog.isShowing) {
                        val target = choices[index]
                        dialog.dismiss()
                        jumpToText(target.page, target.offset, fixedFragment = target.fixedFragment)
                    }
                }
                .setNegativeButton(R.string.cancel, null).show()
        }
        fun refreshPageSuggestion() {
            clear.visibility = if (input.text.isEmpty()) View.GONE else View.VISIBLE
            previousResults.visibility = if (availableResults() == null) View.GONE else View.VISIBLE
            printed = (doc as? Epub)?.printedPageFindMatches(input.text.toString()).orEmpty()
            printedAction.visibility = if (printed.isEmpty()) View.GONE else View.VISIBLE
            printed.firstOrNull()?.let { printedAction.text = getString(R.string.find_printed_pages, it.label, printed.size) }
            val numeric = pageNumber()
            val target = numeric?.toIntOrNull()?.takeIf { it in 1..presentedPageCount(doc) }
            pageAction.visibility = if (target == null) View.GONE else View.VISIBLE
            target?.let { pageAction.text = getString(R.string.search_go_to_page, it) }
            rangeMessage.visibility = if (numeric != null && target == null && printed.isEmpty()) View.VISIBLE else View.GONE
            rangeMessage.setText(if (presentedPaginationPending(doc)) R.string.reader_calculating_pages
                else R.string.search_page_out_of_range)
        }
        input.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(value: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(value: CharSequence?, start: Int, before: Int, count: Int) {
                session.draft = value?.toString().orEmpty()
                updateReaderFindControls()
                refreshPageSuggestion()
            }
            override fun afterTextChanged(value: Editable?) {}
        })
        dialog.setOnShowListener {
            val find = dialog.getButton(AlertDialog.BUTTON_POSITIVE)
            find.setOnClickListener {
                val draft = input.text.toString()
                val term = draft.trim()
                if (term.isEmpty()) return@setOnClickListener
                dialog.dismiss()
                submitReaderFind(doc, term, draft)
            }
            input.setOnEditorActionListener { _, action, _ ->
                if (action != android.view.inputmethod.EditorInfo.IME_ACTION_SEARCH) return@setOnEditorActionListener false
                find.performClick()
                true
            }
        }
        refreshPageSuggestion()
        dialog.show()
        refreshPageDialogOnPagination(doc, dialog, ::refreshPageSuggestion)
    }

    private fun searchBatch(session: ReaderFindSession, query: ReaderFindQuery, page: ReaderFindPage) {
        fun show(batch: ReaderFindBatch) {
            if (readerFind !== session || session.query !== query) return
            if (batch.matches.hits.isEmpty()) {
                session.results = null
                alert(getString(R.string.no_matches), query.term)
            } else presentSearchResults(session.document, batch.results)
        }
        query.batches[page.cursor]?.let { show(it); return }
        runReaderSearch(session.document, query.term, query.failureTitle, {
            query.search(session.document, page.cursor, cacheDir)
        }) {
            if (readerFind === session && session.query === query) show(cacheFindBatch(session, query, page, it))
        }
    }

    private fun cacheFindBatch(session: ReaderFindSession, query: ReaderFindQuery, page: ReaderFindPage,
                               matches: ReaderFindMatches): ReaderFindBatch {
        val doc = session.document
        val rows = {
            matches.hits.mapIndexed { index, hit ->
                val pageNumber = if (hit is ReaderOcr.Hit && usesMeasuredText(doc, readerLayout)) {
                    measuredPageNumber(doc, hit.page, hit.offset)
                } else hit.page + 1
                val pageLabel = pageNumber?.let { getString(R.string.physical_page, it) }
                val ordinal = (hit as? AndroidPdfSearch.Hit)?.ordinal ?: (page.displayed + index + 1)
                val kind = if (hit.fromOcr) "OCR" else getString(R.string.search_match, ordinal)
                listOfNotNull(pageLabel, kind).joinToString(" · ") to hit.excerpt
            }
        }
        val more = matches.next?.let { next ->
            { searchBatch(session, query, ReaderFindPage(next, page.displayed + matches.hits.size, page)) }
        }
        val previous = page.previous?.let { before -> { searchBatch(session, query, before) } }
        val results = ReaderFindResults(query.term, rows, more, previous) { index ->
            query.batches[page.cursor]?.let { openFindOccurrence(session, query, it, index) }
        }
        return ReaderFindBatch(page, matches, results).also { query.batches[page.cursor] = it }
    }

    private fun openFindOccurrence(session: ReaderFindSession, query: ReaderFindQuery, batch: ReaderFindBatch, index: Int) {
        if (readerFind !== session || document !== session.document || session.query !== query) return
        val hit = batch.matches.hits[index]
        val occurrence = ReaderFindOccurrence(query.id, batch.page.cursor, index)
        batch.results.selected = index
        session.results = batch.results
        when (hit) {
            is AndroidPdfSearch.Hit -> {
                // Reselecting a visible result keeps the forward branch. Panning the
                // same result out of view makes refocusing it a new, reversible jump.
                if (readerFindOccurrence == occurrence && page == hit.page && pdfSearchHit == hit &&
                    displayedFixedPage(hit.page)?.isShowingSearchMatch(hit.bounds) == true) return
                jump(hit.page, hit = hit.takeIf { it.canStep }, findOccurrence = occurrence.takeIf { hit.canStep })
            }
            is ReaderOcr.Hit -> {
                val exact = ReaderOcr.textMatch(session.document, hit, query.term, query.fixed)
                jumpToText(hit.page, hit.offset, exact, occurrence.takeIf { exact.isNotEmpty() })
            }
        }
    }

    private fun currentFindOccurrence(requireDraft: Boolean = true): Pair<ReaderFindQuery, ReaderFindOccurrence>? {
        val session = readerFind?.takeIf { document === it.document } ?: return null
        val query = session.query?.takeIf { !requireDraft || it.term == session.draft.trim() } ?: return null
        val occurrence = readerFindOccurrence?.takeIf { it.query == query.id } ?: return null
        val hit = query.batches[occurrence.cursor]?.matches?.hits?.getOrNull(occurrence.index) ?: return null
        when (hit) {
            is AndroidPdfSearch.Hit -> if (pdfSearchHit != hit) return null
            is ReaderOcr.Hit -> if (textSearchMatch.isEmpty()) return null
        }
        return query to occurrence
    }

    private fun readerFindMatchIsVisible(doc: NativeDocument): Boolean {
        val layout = readerLayout
        val pages = screenTextPages(doc)
        if (pages != null) {
            val visible = measuredVisible(pages, layout)
            if (visible.isEmpty()) return false
            return textSearchMatch.any { match ->
                val base = measuredBase(doc, match.page) ?: return@any false
                base + match.start < pages.end(visible.last) && base + match.end > pages.start(visible.first)
            }
        }
        val list = continuousPages?.takeIf { it.childCount > 0 }
        val visible = if (list != null) list.firstSourcePage..(list.sourcePages.first + list.lastVisiblePosition)
            else visibleReaderPages(doc, layout)
        return pdfSearchHit?.page?.let { it in visible } ?: textSearchMatch.any { it.page in visible }
    }

    private fun cancelReaderFindStep() {
        readerFindStep?.cancel(true)
        readerFindStep = null
        updateReaderFindControls()
    }

    private fun stepReaderFind(direction: Int) {
        val session = readerFind ?: return
        val (query, occurrence) = currentFindOccurrence() ?: return
        if (!hasWindowFocus() || readerFindStep != null || readerFindSelectionMode != null) return
        val body = readerBody
        val sourcePage = page
        val sourceOffset = readerSourceOffset
        val viewport = if (pdfSearchHit != null) captureFixedViewport() else null
        fun current() = foreground && hasWindowFocus() && !isDestroyed && !isFinishing && readerFind === session &&
            currentFindOccurrence()?.second == occurrence && readerBody === body && page == sourcePage &&
            readerSourceOffset == sourceOffset && readerFindMatchIsVisible(session.document) &&
            (viewport == null || captureFixedViewport() == viewport)
        fun advance() {
            if (!current()) return
            when (val next = query.adjacent(occurrence, direction)) {
                is ReaderFindStep.Open -> openFindOccurrence(session, query, next.batch, next.index)
                is ReaderFindStep.Load -> {
                    lateinit var task: Future<*>
                    task = worker.submit {
                        val loaded = runCatching { query.search(session.document, next.page.cursor, cacheDir) }
                        runOnUiThread {
                            if (readerFindStep !== task) return@runOnUiThread
                            readerFindStep = null
                            if (current()) loaded.onSuccess {
                                cacheFindBatch(session, query, next.page, it)
                                advance()
                            }.onFailure { alert(getString(query.failureTitle), documentError(it, query.term)) }
                            updateReaderFindControls()
                        }
                    }
                    readerFindStep = task
                    updateReaderFindControls()
                }
                null -> Unit
            }
        }
        advance()
    }

    private fun installReaderFindControls(body: FrameLayout) {
        readerFindControls = row().apply {
            setPadding(0, 0, 0, 0)
            background = rounded(palette.selected, 24)
            listOf(R.string.previous_search_match to R.drawable.ic_reader_previous,
                R.string.next_search_match to R.drawable.ic_reader_next).forEachIndexed { index, (title, icon) ->
                addView(readerIcon(getString(title), icon) { stepReaderFind(if (index == 0) -1 else 1) }.apply {
                    layoutDirection = View.LAYOUT_DIRECTION_LTR
                    rotation = 90f
                }, LinearLayout.LayoutParams(dp(48), dp(48)))
            }
            addView(label("", 13).apply {
                visibility = View.GONE
                setPadding(0, 0, dp(12), 0)
                accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
            })
            body.addView(this, FrameLayout.LayoutParams(-2, -2, Gravity.START or Gravity.BOTTOM).apply { marginStart = dp(10) })
        }
        updateReaderFindControls()
    }

    private fun updateReaderFindControls() {
        val controls = readerFindControls ?: return
        val doc = document
        val active = currentFindOccurrence()?.takeIf {
            foreground && hasWindowFocus() && readerFindSelectionMode == null && doc != null && readerFindMatchIsVisible(doc)
        }
        controls.visibility = if (active == null) View.GONE else View.VISIBLE
        if (active == null) return
        val margins = controls.layoutParams as FrameLayout.LayoutParams
        val bottom = dp(if (tools) 72 else 10)
        if (margins.bottomMargin != bottom) {
            margins.bottomMargin = bottom
            controls.layoutParams = margins
        }
        val (query, occurrence) = active
        val ocr = pdfSearchHit?.takeIf { it.fromOcr }
        (controls.getChildAt(2) as TextView).apply {
            visibility = if (ocr == null) View.GONE else View.VISIBLE
            if (ocr != null) text = getString(R.string.ocr_page, ocr.page + 1)
        }
        for (index in 0..1) {
            val enabled = readerFindStep == null && query.adjacent(occurrence, if (index == 0) -1 else 1) != null
            controls.getChildAt(index).apply { isEnabled = enabled; alpha = if (enabled) 1f else .4f }
        }
    }

    private fun presentSearchResults(doc: NativeDocument, results: ReaderFindResults) {
        val session = readerFind?.takeIf { it.document === doc } ?: return
        session.results = results
        showSearchHits(session, results)
    }

    private fun showSearchHits(session: ReaderFindSession, results: ReaderFindResults) {
        if (readerFind !== session || document !== session.document) return
        val rows = results.rows()
        val more = results.more
        val previous = results.previous
        val largeText = resources.configuration.fontScale >= 1.5f
        val navigation = buildList {
            if (largeText && previous != null) add(R.string.previous_search_results to previous)
            if (largeText && more != null) add(R.string.more_search_results to more)
        }
        val displayRows = navigation.map { (title, _) -> getString(title) to "" } + rows
        val adapter = object : ArrayAdapter<Pair<String, String>>(this, android.R.layout.simple_list_item_2, displayRows) {
            override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
                val row = convertView ?: layoutInflater.inflate(android.R.layout.simple_list_item_2, parent, false)
                val (caption, excerpt) = displayRows[position]
                val selected = position >= navigation.size && position - navigation.size == results.selected
                row.background = if (selected) selectedOutline(10) else null
                row.findViewById<TextView>(android.R.id.text1).apply {
                    text = caption
                    if (largeText) isSingleLine = false
                }
                row.findViewById<TextView>(android.R.id.text2).apply {
                    text = excerpt
                    visibility = if (position < navigation.size) View.GONE else View.VISIBLE
                    if (largeText) {
                        isSingleLine = false
                        maxLines = 3
                    }
                }
                return row
            }
        }
        val dialog = AlertDialog.Builder(this).setTitle(R.string.search_results).setAdapter(adapter) { _, index ->
            val action = navigation.getOrNull(index)?.second
            if (action != null) action() else {
                val hit = index - navigation.size
                results.selected = hit
                if (document === session.document) results.select(hit)
            }
        }.apply {
            if (!largeText && more != null) setNeutralButton(R.string.more_search_results) { _, _ -> more() }
            if (!largeText && previous != null) setPositiveButton(R.string.previous_search_results) { _, _ -> previous() }
        }.setNegativeButton(R.string.close, null).show()
        val list = dialog.listView
        val selected = results.selected.takeIf { it in rows.indices }
        if (selected != null) {
            val row = selected + navigation.size
            list.choiceMode = ListView.CHOICE_MODE_SINGLE
            list.setItemChecked(row, true)
            list.setSelectionFromTop(row, 0)
        } else {
            list.setSelectionFromTop(results.firstVisible.coerceIn(0, displayRows.lastIndex), results.top)
        }
        dialog.setOnDismissListener {
            list.getChildAt(0)?.let { row ->
                results.firstVisible = list.firstVisiblePosition
                results.top = row.top
            }
        }
    }

    private fun <T> runReaderSearch(doc: NativeDocument, term: String, failureTitle: Int,
                                    search: () -> T, showResults: (T) -> Unit) {
        val waiting = AlertDialog.Builder(this).setTitle(getString(R.string.searching))
            .setView(android.widget.ProgressBar(this))
            .setNegativeButton(getString(R.string.cancel), null).show()
        var request: java.util.concurrent.Future<*>? = null
        fun start() {
            if (!waiting.isShowing || isFinishing || isDestroyed) return
            if (document !== doc) {
                waiting.dismiss()
                return
            }
            request = worker.submit {
                val result = runCatching(search)
                runOnUiThread {
                    if (!waiting.isShowing || isFinishing || isDestroyed) return@runOnUiThread
                    waiting.dismiss()
                    if (document !== doc) return@runOnUiThread
                    result.onSuccess(showResults)
                        .onFailure { alert(getString(failureTitle), documentError(it, term)) }
                }
            }
        }
        waiting.setOnDismissListener { request?.cancel(true) }
        if (doc.textPaginationPending) {
            // Pagination publishes its full page table on the UI thread before search starts.
            request = worker.submit { runOnUiThread { start() } }
        } else {
            start()
        }
    }

    private enum class LineGuide(val titleResource: Int, val opacity: Float) {
        OFF(R.string.guide_off, 0f), SOFT(R.string.guide_soft, 0.44f), STRONG(R.string.guide_strong, 0.74f)
    }

    private fun lineGuide(): LineGuide =
        LineGuide.entries.firstOrNull { it.name == preferences.getString("reader_line_guide", null) } ?: LineGuide.OFF

    private fun attachLineGuide(body: FrameLayout) {
        val guide = lineGuide()
        val bandHeight = dp(maxOf(28, preferences.getInt(ReaderDisplaySettings.FONT_SIZE_KEY, 21) * 6 / 5 +
            preferences.getInt(typographyPreset().key("reader_line_spacing"), typographyPreset().spacing)))
        val handleSize = dp(48)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        val source = palette.paper
        val tint = Color.argb((guide.opacity * 255).roundToInt(), Color.red(source), Color.green(source), Color.blue(source))
        val accent = palette.accent
        val mask = object : View(this) {
            override fun onDraw(canvas: Canvas) {
                val band = minOf(height, bandHeight).toFloat()
                val top = (height - band) * guidePosition
                val bottom = top + band
                paint.color = tint
                canvas.drawRect(0f, 0f, width.toFloat(), top, paint)
                canvas.drawRect(0f, bottom, width.toFloat(), height.toFloat(), paint)
                paint.color = accent
                canvas.drawRect(0f, top, width.toFloat(), top + dp(1), paint)
                canvas.drawRect(0f, bottom - dp(1), width.toFloat(), bottom, paint)
            }
        }.apply { importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO }
        body.addView(mask, FrameLayout.LayoutParams(-1, -1))

        fun updateGrip(grip: View, value: Float) {
            guidePosition = value.coerceIn(0f, 1f)
            val travel = (body.height - bandHeight).coerceAtLeast(0)
            grip.translationY = (travel * guidePosition + (bandHeight - handleSize) / 2f)
                .coerceIn(0f, (body.height - handleSize).coerceAtLeast(0).toFloat())
            grip.contentDescription = getString(R.string.guide_position, (guidePosition * 100).roundToInt())
            mask.invalidate()
        }

        @SuppressLint("AppCompatCustomView")
        val grip = object : TextView(this) {
            private var dragStartY = 0f
            private var dragStartPosition = 0f

            override fun onInitializeAccessibilityNodeInfo(info: AccessibilityNodeInfo) {
                super.onInitializeAccessibilityNodeInfo(info)
                info.className = SeekBar::class.java.name
                info.rangeInfo = AccessibilityNodeInfo.RangeInfo.obtain(
                    AccessibilityNodeInfo.RangeInfo.RANGE_TYPE_FLOAT, 0f, 1f, guidePosition
                )
                info.addAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_SET_PROGRESS)
                if (guidePosition < 1f) info.addAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_FORWARD)
                if (guidePosition > 0f) info.addAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_BACKWARD)
            }

            override fun performAccessibilityAction(action: Int, arguments: Bundle?): Boolean {
                val value = when (action) {
                    AccessibilityNodeInfo.ACTION_SCROLL_FORWARD -> guidePosition + 0.05f
                    AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD -> guidePosition - 0.05f
                    AccessibilityNodeInfo.AccessibilityAction.ACTION_SET_PROGRESS.id ->
                        arguments?.getFloat(AccessibilityNodeInfo.ACTION_ARGUMENT_PROGRESS_VALUE, Float.NaN) ?: return false
                    else -> return super.performAccessibilityAction(action, arguments)
                }
                if (!value.isFinite()) return false
                updateGrip(this, value)
                return true
            }

            override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
                val value = when (keyCode) {
                    KeyEvent.KEYCODE_DPAD_DOWN -> guidePosition + 0.05f
                    KeyEvent.KEYCODE_DPAD_UP -> guidePosition - 0.05f
                    else -> return super.onKeyDown(keyCode, event)
                }
                updateGrip(this, value)
                return true
            }

            @SuppressLint("ClickableViewAccessibility") // This is a drag handle with range actions.
            override fun onTouchEvent(event: MotionEvent): Boolean {
                when (event.actionMasked) {
                    MotionEvent.ACTION_DOWN -> {
                        dragStartY = event.rawY
                        dragStartPosition = guidePosition
                    }
                    MotionEvent.ACTION_MOVE, MotionEvent.ACTION_UP -> {
                        val travel = (body.height - bandHeight).coerceAtLeast(1)
                        updateGrip(this, dragStartPosition + (event.rawY - dragStartY) / travel)
                    }
                    MotionEvent.ACTION_CANCEL -> Unit
                    else -> return super.onTouchEvent(event)
                }
                return true
            }
        }.apply {
            text = "≡"
            textSize = 18f
            gravity = Gravity.CENTER
            setTextColor(palette.paper)
            background = rounded(accent, 18)
            isFocusable = true
        }

        body.addView(grip, FrameLayout.LayoutParams(handleSize, handleSize, Gravity.TOP or Gravity.END))
        guideGrip = grip
        body.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ -> updateGrip(grip, guidePosition) }
    }

    private fun chooseLineGuide() {
        val modes = LineGuide.entries
        AlertDialog.Builder(this).setTitle(R.string.guide_title)
            .setSingleChoiceItems(modes.map { getString(it.titleResource) }.toTypedArray(), lineGuide().ordinal) { dialog, index ->
                preferences.edit().putString("reader_line_guide", modes[index].name).apply()
                dialog.dismiss()
                refreshReaderLayout()
            }.setNegativeButton(getString(R.string.cancel), null).show()
    }

    private fun layoutOption(title: Int, value: Int): String =
        getString(R.string.layout_option_value, getString(title), getString(value))

    private fun typesetting() {
        val preset = typographyPreset()
        val actions = buildList<Pair<String, () -> Unit>> {
            add(getString(R.string.reading_layout) to ::chooseReaderLayout)
            add(getString(R.string.paper_color) to ::chooseReaderPaper)
            if (!usesHighContrast()) add(getString(R.string.reader_brightness) to ::chooseReaderBrightness)
            val keepAwake = preferences.getBoolean("reading-display-awake", false)
            add(layoutOption(R.string.reading_display_awake, if (keepAwake) R.string.option_on else R.string.option_off) to {
                preferences.edit().putBoolean("reading-display-awake", !keepAwake).apply()
                if (keepAwake) stopReadingDisplay() else renewReadingDisplay()
            })
            if (readerLayout != ReaderLayout.CONTINUOUS) {
                if (ValueAnimator.areAnimatorsEnabled()) {
                    add(layoutOption(R.string.turn_title, turnMotion().titleResource) to ::chooseTurnMotion)
                }
                val forward = preferences.getBoolean("reader_both_edges_advance", false)
                add(layoutOption(R.string.edges_advance, if (forward) R.string.option_on else R.string.option_off) to {
                    preferences.edit().putBoolean("reader_both_edges_advance", !forward).apply()
                })
            }
            if (document?.hasFixedPages == false && (document as? Epub)?.fixedSheets.isNullOrEmpty()) {
                if (document?.format == "TXT" && document?.textPaginationPending == false && !encodingChanging) {
                    add(getString(R.string.encoding_current, document?.textEncoding.orEmpty().uppercase()) to ::chooseTextEncoding)
                }
                add(layoutOption(R.string.guide_title, lineGuide().titleResource) to ::chooseLineGuide)
                add(layoutOption(R.string.preset_title, preset.titleResource) to { chooseTypographyPreset(preset) })
                add(getString(R.string.text_size) to ::chooseReaderSize)
                add(getString(R.string.text_font) to { chooseReaderFont(preset) })
                val bold = preferences.getBoolean(preset.key("reader_bold"), preset.bold)
                add(getString(if (bold) R.string.bold_disable else R.string.bold_enable) to {
                    preferences.edit().putBoolean(preset.key("reader_bold"), !bold).apply()
                    refreshReaderTypography()
                })
                add(getString(R.string.line_spacing) to {
                    chooseReaderSpacing(R.string.line_spacing, preset.key("reader_line_spacing"), preset.spacing, intArrayOf(0, 4, 7, 10, 14, 20))
                })
                add(getString(R.string.side_margin) to {
                    chooseReaderSpacing(R.string.side_margin, preset.key("reader_side_margin"), preset.margin, intArrayOf(8, 16, 25, 32, 40, 48))
                })
                add(getString(R.string.preset_reset) to {
                    preferences.edit().remove(preset.key("reader_font")).remove(preset.key("reader_bold"))
                        .remove(preset.key("reader_line_spacing")).remove(preset.key("reader_side_margin")).apply()
                    refreshReaderTypography()
                })
            }
        }
        AlertDialog.Builder(this).setTitle(getString(R.string.layout))
            .setItems(actions.map { it.first }.toTypedArray()) { _, index -> actions[index].second() }
            .setNegativeButton(getString(R.string.cancel), null).show()
    }

    private fun chooseTextEncoding() {
        val previous = document ?: return
        val book = current
        val file = book?.let(library::file) ?: previewFile ?: return
        val selected = if (book != null) TextEncoding.fromStored(book.textEncodingOverride) else previewResume?.encoding ?: TextEncoding.AUTOMATIC
        val options = TextEncoding.entries.filter(TextEncoding::isAvailable)
        AlertDialog.Builder(this).setTitle(R.string.encoding_title)
            .setSingleChoiceItems(options.map { getString(it.titleResource) }.toTypedArray(), options.indexOf(selected)) { dialog, index ->
                dialog.dismiss()
                val choice = options[index]
                if (choice == selected || encodingChanging) return@setSingleChoiceItems
                val offset = captureContinuousViewport()?.sourceOffset ?: readerSourceOffset ?: previous.sourceOffset(page) ?: 0
                val origins = jumpHistory
                val stored = choice.name.takeUnless { choice == TextEncoding.AUTOMATIC }
                encodingChanging = true
                val encodingSwitch = book?.id?.let { id -> EncodingSwitch().also { encodingSwitches[id] = it } }
                val progress = AlertDialog.Builder(this).setMessage(R.string.encoding_loading).setCancelable(false).show()
                encodingProgress = progress
                worker.execute {
                    val result = runCatching {
                        val replacement = NativeDocument.open(file, encodingOverride = choice)
                        if (replacement.format != "TXT") {
                            replacement.close()
                            throw TextEncodingFailure(R.string.encoding_requires_txt)
                        }
                        try {
                            val anchor = replacement.remapTextOffset(previous, offset)
                            val newPage = replacement.pageAtOffset(anchor) ?: 0
                            val mappedOrigins = origins.copy(points = origins.points.map { origin ->
                                val original = origin.sourceOffset ?: previous.sourceOffset(origin.page) ?: 0
                                val moved = replacement.remapTextOffset(previous, original)
                                ReaderOrigin(replacement.pageAtOffset(moved) ?: 0, moved)
                            })
                            if (book != null) library.remapTextEncoding(book.id, stored, previous, replacement, newPage, anchor)
                            Pair(Triple(replacement, anchor, newPage), mappedOrigins)
                        } catch (error: Exception) {
                            replacement.close()
                            throw error
                        }
                    }
                    runOnUiThread {
                        if (book != null && encodingSwitch != null) {
                            encodingSwitch.mappedOrigins = result.getOrNull()?.second
                            if (!encodingSwitch.preserveForRestore) encodingSwitches.remove(book.id, encodingSwitch)
                            encodingSwitch.finished.countDown()
                        }
                        progress.dismiss()
                        if (encodingProgress === progress) encodingProgress = null
                        if (document !== previous || isDestroyed || isFinishing) {
                            result.getOrNull()?.first?.first?.close()
                            return@runOnUiThread
                        }
                        encodingChanging = false
                        result.onSuccess { (opened, mappedOrigins) ->
                            val (replacement, anchor, newPage) = opened
                            cancelReaderFindStep()
                            readerFind = null
                            readerFindOccurrence = null
                            textSearchMatch = emptyList()
                            previous.close()
                            previewResume = previewResume?.copy(encoding = choice)
                            current = book?.copy(textEncodingOverride = stored)
                            document = replacement
                            page = newPage
                            readerSourceOffset = anchor
                            jumpHistory = mappedOrigins
                            showReader()
                        }.onFailure { alert(getString(R.string.encoding_failed), documentError(it)) }
                    }
                }
            }.setNegativeButton(getString(R.string.cancel), null).show()
    }

    private fun chooseTurnMotion() {
        val motions = TurnMotion.entries
        AlertDialog.Builder(this).setTitle(R.string.turn_title)
            .setSingleChoiceItems(motions.map { getString(it.titleResource) }.toTypedArray(), turnMotion().ordinal) { dialog, index ->
                preferences.edit().putString("reader_turn_motion", motions[index].name).apply()
                dialog.dismiss()
            }.setNegativeButton(getString(R.string.cancel), null).show()
    }

    private fun usesHighContrast(): Boolean =
        android.os.Build.VERSION.SDK_INT >= 34 && getSystemService(UiModeManager::class.java).contrast >= 0.5f

    private fun applyReaderBrightness(percent: Int) {
        val dim = if (usesHighContrast()) 0 else ((100 - percent.coerceIn(70, 100)) * 2.55f).roundToInt()
        readerVeil?.setBackgroundColor(Color.argb(dim, 0, 0, 0))
    }

    private fun chooseReaderBrightness() {
        val initial = preferences.getInt("reader_brightness", 100).coerceIn(70, 100)
        val formatter = java.text.NumberFormat.getPercentInstance(resources.configuration.locales[0])
        fun percentage(value: Int) = formatter.format(value / 100.0)
        val amount = label(percentage(initial), 17).apply {
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }
        val slider = readerRangeSlider().apply {
            max = 100
            min = 70
            progress = initial
            fun showBrightness(value: Int) {
                val percent = percentage(value)
                amount.text = percent
                if (Build.VERSION.SDK_INT >= 30) {
                    contentDescription = getString(R.string.reader_brightness)
                    stateDescription = percent
                } else {
                    contentDescription = getString(R.string.reader_brightness_value, percent)
                }
            }
            showBrightness(initial)
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(bar: SeekBar, progress: Int, fromUser: Boolean) {
                    showBrightness(progress)
                    applyReaderBrightness(progress)
                }
                override fun onStartTrackingTouch(bar: SeekBar) {}
                override fun onStopTrackingTouch(bar: SeekBar) {}
            })
        }
        AlertDialog.Builder(this).setTitle(R.string.reader_brightness)
            .setView(column().apply {
                setPadding(dp(18), dp(12), dp(18), 0)
                addView(amount)
                addView(slider)
            })
            .setNegativeButton(getString(R.string.cancel), null)
            .setPositiveButton(R.string.layout_apply) { _, _ ->
                preferences.edit().putInt("reader_brightness", slider.progress).apply()
            }
            .setOnDismissListener { applyReaderBrightness(preferences.getInt("reader_brightness", 100)) }
            .show()
    }

    private fun chooseTypographyPreset(preset: TypographyPreset) {
        val presets = TypographyPreset.entries
        AlertDialog.Builder(this).setTitle(R.string.preset_title)
            .setSingleChoiceItems(presets.map { getString(it.titleResource) }.toTypedArray(), preset.ordinal) { dialog, index ->
                preferences.edit().putString("reader_typography", presets[index].name).apply()
                dialog.dismiss()
                refreshReaderTypography()
            }.setNegativeButton(getString(R.string.cancel), null).show()
    }

    private fun chooseReaderFont(preset: TypographyPreset) {
        val fonts = ReaderFont.entries
        AlertDialog.Builder(this).setTitle(R.string.text_font)
            .setSingleChoiceItems(fonts.map { getString(it.titleResource) }.toTypedArray(), readerFont(preset).ordinal) { dialog, index ->
                preferences.edit().putString(preset.key("reader_font"), fonts[index].name).apply()
                dialog.dismiss()
                refreshReaderTypography()
            }.setNegativeButton(getString(R.string.cancel), null).show()
    }

    private fun chooseReaderSpacing(title: Int, key: String, default: Int, choices: IntArray) {
        val current = preferences.getInt(key, default)
        val displayed = if (current in choices) choices else (choices + current).sortedArray()
        AlertDialog.Builder(this).setTitle(title)
            .setSingleChoiceItems(displayed.map { "$it dp" }.toTypedArray(), displayed.indexOf(current)) { dialog, index ->
                preferences.edit().putInt(key, displayed[index]).apply()
                dialog.dismiss()
                refreshReaderTypography()
            }.setNegativeButton(getString(R.string.cancel), null).show()
    }

    private fun chooseReaderPaper() {
        val items = ReaderPaper.entries
        AlertDialog.Builder(this).setTitle(R.string.paper_color)
            .setSingleChoiceItems(items.map { getString(it.titleResource) }.toTypedArray(), readerPaper().ordinal) { dialog, index ->
                val selected = items[index]
                dialog.dismiss()
                if (selected == readerPaper()) return@setSingleChoiceItems
                preferences.edit().putString("reader_paper", selected.name).apply()
                refreshReaderLayout(reuseVerticalLeaves = true)
            }.setNegativeButton(getString(R.string.cancel), null).show()
    }

    private fun chooseReaderLayout() {
        val layouts = ReaderLayout.entries
        val selected = preferredReaderLayout().ordinal
        val doc = document
        val followsBook = doc is Epub && doc.hasAuthoredReadingFlow
        AlertDialog.Builder(this).setTitle(getString(R.string.reading_layout))
            .setSingleChoiceItems(layouts.map { getString(when (it) {
                ReaderLayout.AUTO -> if (followsBook) R.string.epub_follow_book_layout else R.string.automatic
                ReaderLayout.SINGLE -> R.string.single_page
                ReaderLayout.FACING -> R.string.two_pages
                ReaderLayout.CONTINUOUS -> R.string.continuous
            }) }.toTypedArray(), selected) { dialog, index ->
                dialog.dismiss()
                if (document !== doc) return@setSingleChoiceItems
                val previous = readerLayout
                val fixedViewport = captureFixedViewport()
                val continuous = captureContinuousViewport()
                val selection = layouts[index]
                if (followsBook || epubDefaultLayout(doc) != null ||
                    doc is Epub && doc.fixedSheets.isEmpty() && current?.readingLayoutOverride != null) {
                    val book = current
                    if (book != null) {
                        runCatching { library.setReadingLayout(book.id, selection) }.onFailure {
                            alert(getString(R.string.reading_layout), documentError(it))
                            return@setSingleChoiceItems
                        }
                        current = book.copy(readingLayoutOverride = selection.name)
                    } else previewResume = previewResume?.copy(readingLayoutOverride = selection.name)
                } else {
                    val key = if (txtDefaultLayout(doc) != null) ReaderDisplaySettings.TXT_LAYOUT_KEY else "reader_layout"
                    preferences.edit().putString(key, selection.name).apply()
                }
                if (continuous != null && continuous.sourceOffset != readerSourceOffset) {
                    recordPage(continuous.page, continuous.sourceOffset)
                }
                val textOffset = continuous?.continuousTextOffset
                    ?: doc?.takeIf { usesMeasuredText(it, previous) && readerLayout == ReaderLayout.CONTINUOUS }
                        ?.let(::localReaderTextAnchor)
                showReader(fixedViewport = fixedViewport, continuousTextOffset = textOffset)
            }.show()
    }

    private fun chooseReaderSize() {
        val sizes = ReaderDisplaySettings.fontSizes.toList()
        AlertDialog.Builder(this).setTitle(R.string.text_size)
            .setSingleChoiceItems(sizes.map { getString(R.string.text_size_sp, it) }.toTypedArray(),
                sizes.indexOf(preferences.getInt(ReaderDisplaySettings.FONT_SIZE_KEY, 21))) { dialog, index ->
                dialog.dismiss()
                refreshReaderTypography(sizes[index])
            }.show()
    }

    private fun search() {
        val fromHome = tab == 0
        val input = EditText(this).apply {
            setSingleLine(true)
            imeOptions = android.view.inputmethod.EditorInfo.IME_ACTION_SEARCH or
                android.view.inputmethod.EditorInfo.IME_FLAG_NO_EXTRACT_UI
            hint = getString(if (!fromHome && seriesMode && selectedSeriesKey == null) R.string.library_search_series_hint
                else R.string.library_search_hint)
            if (!fromHome) setText(query)
        }
        fun applySearch(term: String) {
            if (fromHome) browseAllBooks(term) else {
                query = term
                showShelf()
            }
        }
        val dialog = AlertDialog.Builder(this).setTitle(R.string.library_search).setView(input)
            .setNegativeButton(getString(R.string.cancel), null).setNeutralButton(R.string.clear_query) { _, _ -> applySearch("") }
            .setPositiveButton(getString(R.string.search)) { _, _ -> applySearch(input.text.toString().trim()) }.create()
        input.setOnEditorActionListener { _, action, event ->
            when {
                event == null && action == android.view.inputmethod.EditorInfo.IME_ACTION_SEARCH ->
                    dialog.getButton(AlertDialog.BUTTON_POSITIVE).performClick()
                event?.keyCode == KeyEvent.KEYCODE_ENTER || event?.keyCode == KeyEvent.KEYCODE_NUMPAD_ENTER -> {
                    if (event.action == KeyEvent.ACTION_UP && !event.isCanceled) {
                        dialog.getButton(AlertDialog.BUTTON_POSITIVE).performClick()
                    }
                    true
                }
                else -> false
            }
        }
        dialog.setOnShowListener {
            input.requestFocus()
            input.selectAll()
        }
        dialog.show()
    }

    private fun showGoals() {
        fun numberField(value: Int) = EditText(this).apply {
            id = View.generateViewId()
            // Validate the whole paste. A digits-only filter can silently turn 1.5 into 15.
            setRawInputType(android.text.InputType.TYPE_CLASS_NUMBER)
            setText(value.toString())
            setSelectAllOnFocus(true)
        }
        val initialDaily = goals.daily
        val initialAnnual = goals.annual
        val initialEnabled = goals.enabled
        val initialPdf = goals.countPdf
        val daily = numberField(initialDaily)
        val annual = numberField(initialAnnual)
        val enabled = android.widget.Switch(this).apply { text = getString(R.string.goal_track_time); isChecked = initialEnabled }
        val pdf = android.widget.Switch(this).apply { text = getString(R.string.goal_include_pdf); isChecked = initialPdf }
        val history = column()
        val annualBooks = column()
        val dateFormat = java.time.format.DateTimeFormatter.ofLocalizedDate(java.time.format.FormatStyle.MEDIUM)
            .withLocale(resources.configuration.locales[0])
        var showingAll = false

        fun summary(day: ReadingGoals.Day): String {
            val date = dateFormat.format(day.date)
            return if (day.millis in 1_000L until 60_000L) {
                getString(R.string.goal_day_seconds, date, day.millis / 1_000, day.targetMinutes)
            } else getString(R.string.goal_day_time, date, day.millis / 60_000, day.targetMinutes)
        }
        fun status(day: ReadingGoals.Day, text: String) =
            getString(if (day.reached) R.string.goal_reached else R.string.goal_not_reached, text)

        var earlierDialog: AlertDialog? = null
        val earlier = object : BaseAdapter() {
            var days = emptyList<ReadingGoals.Day>()
            override fun getCount() = days.size
            override fun getItem(position: Int) = days[position]
            override fun getItemId(position: Int) = getItem(position).date.toEpochDay()
            override fun hasStableIds() = true
            override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
                val day = getItem(position)
                return (convertView as? TextView ?: label("", 16).apply {
                    setPadding(dp(18), dp(14), dp(18), dp(14))
                }).apply { text = status(day, summary(day)) }
            }
        }
        fun showEarlierHistory() {
            // Virtualize sparse records in a separate list, keeping the goal editor and its scroll position.
            val list = ListView(this).apply {
                setBackgroundColor(palette.paper)
                adapter = earlier
            }
            earlierDialog = AlertDialog.Builder(this).setTitle(R.string.goal_earlier_history)
                .setView(list).setNegativeButton(R.string.close, null)
                .setOnDismissListener {
                    list.adapter = null
                    if (earlierDialog === it) earlierDialog = null
                }.show()
        }

        fun renderAnnualBooks(period: ReadingGoals.Period) {
            val finished = period.completedBooks(books).sortedByDescending { it.finished }
            annualBooks.removeAllViews()
            annualBooks.addView(label(getString(R.string.goal_finished_this_year), 16, bold = true))
            val summary = getString(R.string.goal_annual_progress, finished.size, goals.annual)
            annualBooks.addView(label(summary, 14))
            annualBooks.addView(goalProgressBar(finished.size, goals.annual), LinearLayout.LayoutParams(-1, dp(16)))
            if (finished.isEmpty()) annualBooks.addView(label(getString(R.string.goal_no_finished_books), 14))
            val visible = if (showingAll) finished else finished.take(5)
            for (book in visible) {
                val date = book.finished ?: continue
                val day = java.time.Instant.ofEpochMilli(date).atZone(period.zone).toLocalDate()
                annualBooks.addView(button("${book.title} · ${dateFormat.format(day)}") {
                    chooseFinishedDate(book) {
                        showShelf()
                        renderAnnualBooks(ReadingGoals.Period())
                    }
                })
            }
            if (finished.size > 5) {
                annualBooks.addView(button(getString(if (showingAll) R.string.goal_show_fewer_books else R.string.goal_show_all_books)) {
                    showingAll = !showingAll
                    renderAnnualBooks(ReadingGoals.Period())
                })
            }
        }
        fun renderDetails() {
            val period = ReadingGoals.Period()
            val stats = goals.history(period.today)
            history.removeAllViews()
            history.addView(label(getString(R.string.goal_recent_time), 16, bold = true))
            history.addView(label(resources.getQuantityString(R.plurals.goal_streak, stats.streak, stats.streak), 14))
            history.addView(label(resources.getQuantityString(R.plurals.goal_best_streak, stats.bestStreak, stats.bestStreak), 14))
            for (day in stats.week.asReversed()) {
                val line = summary(day)
                history.addView(label(line, 14).apply {
                    contentDescription = status(day, line)
                })
                val limit = day.targetMinutes * 60_000
                history.addView(goalProgressBar(day.millis.coerceIn(0, limit.toLong()).toInt(), limit),
                    LinearLayout.LayoutParams(-1, dp(12)))
            }
            earlier.days = stats.earlier
            earlier.notifyDataSetChanged()
            if (stats.earlier.isEmpty()) earlierDialog?.dismiss()
            else history.addView(button(getString(R.string.goal_earlier_history), ::showEarlierHistory))
            renderAnnualBooks(period)
        }
        renderDetails()
        val dialog = AlertDialog.Builder(this).setTitle(getString(R.string.reading_goals))
            .setView(ScrollView(this).apply { addView(column().apply {
                setPadding(dp(18), dp(12), dp(18), dp(12))
                addView(label(getString(R.string.goal_daily), 16).apply { labelFor = daily.id })
                addView(daily)
                addView(label(getString(R.string.goal_annual), 16).apply { labelFor = annual.id })
                addView(annual)
                addView(enabled)
                addView(pdf)
                addView(history, LinearLayout.LayoutParams(-1, -2))
                addView(annualBooks, LinearLayout.LayoutParams(-1, -2))
            }) }).setNegativeButton(getString(R.string.close), null).setPositiveButton(getString(R.string.save), null).create()
        dialog.window?.setSoftInputMode(android.view.WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        // Leave the editable fields and any validation feedback intact when the local date changes.
        refreshGoalDetails = ::renderDetails
        dialog.setOnDismissListener {
            refreshGoalDetails = null
            earlierDialog?.dismiss()
        }
        dialog.setOnShowListener {
            dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
                val minutes = decimalInputDigits(daily.text.toString())?.toIntOrNull()
                val books = decimalInputDigits(annual.text.toString())?.toIntOrNull()
                if (minutes == null || minutes !in 1..1440) {
                    daily.requestFocus()
                    daily.error = getString(R.string.goal_invalid_daily)
                } else if (books == null || books !in 1..9999) {
                    annual.requestFocus()
                    annual.error = getString(R.string.goal_invalid_annual)
                } else {
                    // An imported day may have its own target. Keep it when only the annual goal changes.
                    if (minutes != initialDaily) goals.daily = minutes
                    if (books != initialAnnual) goals.annual = books
                    if (enabled.isChecked != initialEnabled) goals.enabled = enabled.isChecked
                    if (pdf.isChecked != initialPdf) goals.countPdf = pdf.isChecked
                    dialog.dismiss()
                    showShelf()
                }
            }
        }
        dialog.show()
    }

    private fun settings() {
        val dialog = AlertDialog.Builder(this).setTitle(getString(R.string.settings))
            .setItems(arrayOf(getString(R.string.library_appearance), getString(R.string.startup_import),
                getString(R.string.reading_data_transfer), getString(R.string.app_language),
                getString(R.string.image_ocr), getString(R.string.cloud_sync)), null)
            .setNegativeButton(R.string.close, null)
            .show()
        // Keep the settings list beneath its child dialogs and the system file picker.
        dialog.listView.setOnItemClickListener { _, _, index, _ ->
            when (index) {
                0 -> appearance()
                1 -> openingSettings()
                2 -> exchangeSettings()
                3 -> languageSettings()
                4 -> pickOcrImage()
                5 -> cloudAccountPanel.value.show()
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun pickOcrImage() {
        val scripts = ReaderOcr.Script.entries
        AlertDialog.Builder(this).setTitle(R.string.ocr_language)
            .setItems(scripts.map { getString(it.titleResource) }.toTypedArray()) { _, index ->
                preferences.edit().putString("ocr_script", scripts[index].name).apply()
                startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    type = "image/*"
                    addCategory(Intent.CATEGORY_OPENABLE)
                }, PICK_OCR_IMAGE)
            }
            .setNegativeButton(R.string.cancel, null)
            .show()
    }

    private fun recognizeSelectedImage(uri: Uri) {
        val saved = preferences.getString("ocr_script", null)
        val script = ReaderOcr.Script.entries.firstOrNull { it.name == saved } ?: ReaderOcr.Script.LATIN
        val status = label(getString(R.string.ocr_running), 14).apply {
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        }
        val field = EditText(this).apply {
            setHint(R.string.ocr_text)
            minLines = 3
            maxLines = 9
            gravity = Gravity.TOP
            isEnabled = false
        }
        val body = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(24), dp(12), dp(24), 0)
            addView(status)
            addView(field)
        }
        val dialog = AlertDialog.Builder(this).setTitle(R.string.image_ocr).setView(body)
            .setNegativeButton(R.string.close, null)
            .setPositiveButton(R.string.ocr_copy, null)
            .show()
        dialog.window?.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN)
        val copy = dialog.getButton(AlertDialog.BUTTON_POSITIVE)
        copy.isEnabled = false
        copy.setOnClickListener {
            val text = field.text.toString()
            if (text.isNotBlank()) getSystemService(ClipboardManager::class.java)
                .setPrimaryClip(ClipData.newPlainText(getString(R.string.ocr_text), text))
        }
        val request = worker.submit {
            val result = runCatching { ReaderOcr.recognizeImage(applicationContext, uri, script) }
            runOnUiThread {
                if (!dialog.isShowing || isDestroyed || isFinishing) return@runOnUiThread
                result.onSuccess { text ->
                    status.setText(if (text.isEmpty()) R.string.image_ocr_empty else R.string.ocr_complete)
                    field.setText(text)
                    field.isEnabled = text.isNotEmpty()
                    copy.isEnabled = text.isNotEmpty()
                }.onFailure { status.setText(R.string.ocr_failed) }
            }
        }
        dialog.setOnDismissListener { request.cancel(false) }
    }

    private fun languageSettings() {
        val languages = listOf("", "zh-Hans", "en", "ja")
        val current = if (Build.VERSION.SDK_INT >= 33) {
            getSystemService(LocaleManager::class.java).applicationLocales.toLanguageTags()
        } else preferences.getString("app_language", "").orEmpty()
        AlertDialog.Builder(this).setTitle(R.string.app_language)
            .setSingleChoiceItems(arrayOf(getString(R.string.system_language), "简体中文", "English", "日本語"),
                languages.indexOf(current).coerceAtLeast(0)) { dialog, index ->
                dialog.dismiss()
                val language = languages[index]
                if (language == current) return@setSingleChoiceItems
                if (Build.VERSION.SDK_INT >= 33) {
                    getSystemService(LocaleManager::class.java).applicationLocales = LocaleList.forLanguageTags(language)
                } else {
                    preferences.edit().putString("app_language", language).apply()
                    recreate()
                }
            }
            .setNegativeButton(R.string.cancel, null).show()
    }

    private fun openingSettings() {
        val keys = listOf(ShelfDisplaySettings.RESUME_KEY, ShelfDisplaySettings.OPEN_IMPORT_KEY)
        val choices = keys.map { preferences.getBoolean(it, false) }.toBooleanArray()
        AlertDialog.Builder(this).setTitle(getString(R.string.startup_import))
            .setMultiChoiceItems(arrayOf(getString(R.string.resume_on_launch), getString(R.string.open_after_import)), choices) { _, index, checked ->
                choices[index] = checked
            }
            .setNegativeButton(getString(R.string.cancel), null)
            .setPositiveButton(getString(R.string.save)) { _, _ ->
                preferences.edit()
                    .putBoolean(keys[0], choices[0])
                    .putBoolean(keys[1], choices[1])
                    .apply()
            }.show()
    }

    private fun appearance() {
        AlertDialog.Builder(this).setTitle(getString(R.string.library_appearance))
            .setSingleChoiceItems(arrayOf(getString(R.string.system_language), getString(R.string.warm_paper),
                getString(R.string.cool_light), getString(R.string.ink_dark)), preferences.getInt("theme", 0)) { dialog, index ->
                val visible = captureShelf()
                val previous = appearanceViewport
                val previousIndex = previous?.anchorId?.let(shelfEntryIDs::indexOf) ?: -1
                // A previous theme may have regrouped earlier books into the anchor's row.
                val viewport = if (visible != null && previous != null && previousIndex >= 0 &&
                    previousIndex / shelfColumns + 1 == visible.row && previous.top == visible.top
                ) visible.copy(anchorId = previous.anchorId) else visible
                appearanceViewport = viewport
                preferences.edit().putInt("theme", index).apply()
                dialog.dismiss()
                showShelf(viewport)
            }.show()
    }

    @Suppress("DEPRECATION")
    private fun exchangeSettings() {
        AlertDialog.Builder(this).setTitle(getString(R.string.reading_data_transfer))
            .setMessage(R.string.exchange_explanation)
            .setNegativeButton(R.string.exchange_import) { _, _ ->
                startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    type = "*/*"
                    putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/json", "text/json", "text/plain", "application/octet-stream"))
                    addCategory(Intent.CATEGORY_OPENABLE)
                }, PICK_READING_DATA)
            }
            .setPositiveButton(R.string.exchange_export) { _, _ ->
                startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    type = "application/json"
                    addCategory(Intent.CATEGORY_OPENABLE)
                    putExtra(Intent.EXTRA_TITLE, "SeaReader-reading-data.json")
                }, SAVE_READING_DATA)
            }.show()
    }

    private fun prepareExchange(uri: Uri) {
        worker.execute {
            val result = runCatching {
                importMetadata(uri).second?.let(ReadingExchange::requireSupportedSize)
                val stream = contentResolver.openInputStream(uri) ?: error(getString(R.string.cannot_read_file))
                stream.use { ReadingExchange.prepare(it, library) }
            }
            runOnUiThread {
                if (isDestroyed || isFinishing) return@runOnUiThread
                result.onSuccess { plan ->
                    val summary = getString(R.string.exchange_preview, plan.matched, plan.missing, plan.unmapped,
                        plan.goalDays.size)
                    val failed = if (plan.unverified.isEmpty()) "" else
                        "\n\n" + getString(R.string.exchange_unverified, plan.unverified.size) +
                            "\n" + plan.unverified.take(3).joinToString("\n")
                    val warning = if (plan.noteConflicts > 0)
                        "\n\n" + getString(R.string.exchange_note_conflicts, plan.noteConflicts) else ""
                    AlertDialog.Builder(this).setTitle(R.string.exchange_merge)
                        .setMessage(summary + failed + warning)
                        .setNegativeButton(getString(R.string.cancel), null)
                        .setPositiveButton(R.string.exchange_apply) { _, _ -> applyExchange(plan) }
                        .show()
                }.onFailure {
                    val detail = when (it) {
                        is ReadingExchange.Failure -> getString(it.messageResource)
                        is IllegalArgumentException, is org.json.JSONException, is android.util.MalformedJsonException,
                        is java.io.EOFException, is java.nio.charset.CharacterCodingException ->
                            getString(R.string.exchange_bad_file)
                        else -> it.localizedMessage ?: getString(R.string.cannot_read_file)
                    }
                    alert(getString(R.string.exchange_import_failed), detail)
                }
            }
        }
    }

    private fun applyExchange(plan: ReadingExchange.Plan) {
        worker.execute {
            val result = runCatching {
                plan.applyTo(library)
                goals.applyExchange(plan.goalDays, plan.goalSettings)
            }
            runOnUiThread {
                if (isDestroyed || isFinishing) return@runOnUiThread
                result.onSuccess {
                    plan.shelfDisplay.mergeInto(preferences)
                    plan.readerDisplay.mergeInto(preferences)
                    reload()
                    if (document == null) showShelf()
                    alert(getString(R.string.reading_data), getString(R.string.exchange_applied))
                }.onFailure {
                    val detail = if (it is ReadingExchange.Failure) getString(it.messageResource) else it.localizedMessage.orEmpty()
                    alert(getString(R.string.exchange_merge_failed), detail)
                }
            }
        }
    }

    private fun exportExchange(uri: Uri) {
        worker.execute {
            val result = runCatching {
                val output = ReadingExchange.export(library, goals, shelfDisplay = ShelfDisplaySettings.fromLocal(preferences),
                    readerDisplay = ReaderDisplaySettings.fromLocal(preferences))
                val stream = contentResolver.openOutputStream(uri, "wt") ?: error(getString(R.string.exchange_cannot_write))
                stream.use { it.write(output.bytes) }
                output
            }
            runOnUiThread {
                if (isDestroyed || isFinishing) return@runOnUiThread
                result.onSuccess { output ->
                    val detail = if (output.omitted == 0) getString(R.string.exchange_exported)
                        else getString(R.string.exchange_export_omitted, output.omitted)
                    alert(getString(R.string.reading_data), detail)
                }.onFailure {
                    val detail = (it as? ReadingExchange.Failure)?.let { failure -> getString(failure.messageResource) }
                        ?: it.localizedMessage.orEmpty()
                    alert(getString(R.string.exchange_export_failed), detail)
                }
            }
        }
    }

    private fun root(direction: Int = LinearLayout.VERTICAL): LinearLayout = column().apply {
        orientation = direction
        setBackgroundColor(palette.canvas)
        setOnApplyWindowInsetsListener { view, insets ->
            @Suppress("DEPRECATION")
            view.setPadding(insets.systemWindowInsetLeft, insets.systemWindowInsetTop,
                insets.systemWindowInsetRight, insets.systemWindowInsetBottom)
            if (Build.VERSION.SDK_INT >= 30) WindowInsets.CONSUMED
            else {
                @Suppress("DEPRECATION")
                var consumed = insets.consumeSystemWindowInsets().consumeStableInsets()
                if (Build.VERSION.SDK_INT >= 28) consumed = consumed.consumeDisplayCutout()
                consumed
            }
        }
        setContentView(this)
        cloudQueue?.let { attachCloudQueue(it) }
        updateSystemBack()
        if (android.os.Build.VERSION.SDK_INT >= 30) {
            val lightBars = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS or WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS
            window.insetsController?.setSystemBarsAppearance(if (palette.ink == Color.parseColor("#F3EADB")) 0 else lightBars, lightBars)
        }
        requestApplyInsets()
    }

    private fun documentError(error: Throwable, fallback: String = ""): String = when (error) {
        is PdfOpenFailure -> getString(error.messageResource)
        is DocumentReadFailure -> getString(error.messageResource)
        is TextEncodingFailure -> error.encoding?.let { getString(error.messageResource, getString(it.titleResource)) }
            ?: getString(error.messageResource)
        is java.util.zip.ZipException -> getString(R.string.archive_damaged)
        else -> error.localizedMessage ?: fallback
    }

    private fun alert(title: String, message: String) {
        AlertDialog.Builder(this).setTitle(title).setMessage(message).setPositiveButton(getString(R.string.ok), null).show()
    }

    private fun row() = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL
        setPadding(dp(10), 0, dp(10), 0)
    }

    private fun column() = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        layoutParams = ViewGroup.LayoutParams(-1, -1)
    }

    private fun label(title: String, size: Int, bold: Boolean = false) = TextView(this).apply {
        text = title; textSize = size.toFloat(); setTextColor(palette.ink)
        gravity = Gravity.CENTER_VERTICAL
        if (bold) setTypeface(typeface, Typeface.BOLD)
    }

    private fun readerIcon(title: String, icon: Int, action: () -> Unit) =
        iconButton(title, icon).apply { setOnClickListener { action() } }

    private fun iconButton(title: String, icon: Int) =
        ImageButton(this, null, android.R.attr.borderlessButtonStyle).apply {
            contentDescription = title
            tooltipText = title
            setImageResource(icon)
            imageTintList = ColorStateList.valueOf(palette.accent)
            scaleType = ImageView.ScaleType.CENTER
            minimumHeight = dp(48)
            setPadding(0, 0, 0, 0)
        }

    private fun button(title: String, action: () -> Unit) = styledButton(title).apply {
        setOnClickListener { action() }
    }

    private fun styledButton(title: String) = Button(this, null, android.R.attr.borderlessButtonStyle).apply {
        text = title; isAllCaps = false; minHeight = dp(48); setTextColor(palette.accent)
        setPadding(dp(10), 0, dp(10), 0)
    }

    private fun rounded(color: Int, radius: Int) = GradientDrawable().apply {
        setColor(color); cornerRadius = dp(radius).toFloat()
    }

    private fun selectedOutline(radius: Int) = rounded(palette.selected, radius).apply {
        if (usesHighContrast()) setStroke(dp(2), palette.accent)
    }

    private fun colors(canvas: String, paper: String, ink: String, accent: String, selected: String) =
        Palette(Color.parseColor(canvas), Color.parseColor(paper), Color.parseColor(ink),
            Color.parseColor(accent), Color.parseColor(selected))

    private fun dp(value: Int) = (value * resources.displayMetrics.density + .5f).toInt()

    companion object {
        // Protocol-only instrumentation uses a separate injected account panel.
        // Keep its exact request assertions isolated from the application lifecycle.
        internal var integratedCloudLifecycle = true

        // Imports and sync may outlive an Activity. Keep a single application-owned
        // SQLite helper across recreations so a running task can finish.
        private var appLibrary: Library? = null

        @Synchronized
        private fun defaultLibrary(context: Context): Library =
            appLibrary ?: Library(context.applicationContext).also { appLibrary = it }

        private fun addCopyWithSourceAction(menu: Menu) {
            menu.add(Menu.NONE, COPY_SELECTION_WITH_SOURCE, Menu.NONE, R.string.copy_selection_with_source)
        }

        private fun addSelectionNoteAction(menu: Menu) {
            menu.add(Menu.NONE, ADD_SELECTION_NOTE, Menu.NONE, R.string.annotation_add_selection_note)
        }

        private fun chooseAnnotationStyle(context: Context, onSelect: (PdfMarkStyle) -> Unit) {
            val styles = PdfMarkStyle.entries
            AlertDialog.Builder(context).setTitle(R.string.annotation_style)
                .setItems(styles.map { context.getString(it.titleResource) }.toTypedArray()) { _, choice -> onSelect(styles[choice]) }
                .setNegativeButton(R.string.cancel, null).show()
        }

        private fun verticalAssetURL(path: String): String = path.split('/')
            .fold(Uri.parse(VERTICAL_PUBLICATION_ORIGIN).buildUpon()) { url, part -> url.appendPath(part) }.build().toString()
        private val encodingSwitches = ConcurrentHashMap<String, EncodingSwitch>()
        private const val PICK_FILES = 100
        private const val PICK_READING_DATA = 101
        private const val SAVE_READING_DATA = 102
        private const val SAVE_ANNOTATIONS = 103
        private const val PICK_OCR_IMAGE = 104
        private const val TRANSLATE_SELECTION = 0x00ABC125
        private const val HIGHLIGHT_SELECTION = 0x00ABC124
        private const val HIGHLIGHT_STYLE_SELECTION = 0x00ABC127
        private const val ADD_SELECTION_NOTE = 0x00ABC128
        private const val FIND_SELECTION = 0x00ABC129
        private const val COPY_SELECTION_WITH_SOURCE = 0x00ABC130
        private const val GLOSSARY_SELECTION = 0x00ABC131
        private const val TOOLS_ID = 0x00ABC123
        private const val TOOLS_TOGGLE_ID = 0x00ABC126
    }
}
