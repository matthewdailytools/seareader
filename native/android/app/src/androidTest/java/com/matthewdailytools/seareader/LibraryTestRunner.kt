package com.matthewdailytools.seareader

import android.app.Activity
import android.app.DownloadManager
import android.os.SystemClock
import android.app.Instrumentation
import android.content.Context
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentValues
import android.content.ContextWrapper
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.PointF
import android.graphics.pdf.PdfDocument
import android.os.Build
import android.os.Bundle
import android.graphics.Bitmap
import android.graphics.Rect
import android.graphics.RectF
import android.provider.MediaStore
import android.text.Selection
import android.text.Spannable
import android.text.Spanned
import android.text.SpannedString
import android.text.TextPaint
import android.text.style.BackgroundColorSpan
import android.text.style.ClickableSpan
import android.text.style.LocaleSpan
import android.text.style.StrikethroughSpan
import android.text.style.StyleSpan
import android.text.style.UnderlineSpan
import android.view.View
import android.view.ViewGroup
import android.view.accessibility.AccessibilityEvent
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.Window
import android.view.Gravity
import android.view.InputDevice
import android.widget.Button
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ListView
import android.widget.ScrollView
import android.widget.TextView
import android.view.accessibility.AccessibilityNodeInfo
import android.view.inspector.WindowInspector
import com.tom_roush.pdfbox.cos.COSArray
import com.tom_roush.pdfbox.cos.COSInteger
import com.tom_roush.pdfbox.cos.COSName
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.common.PDRectangle
import com.tom_roush.pdfbox.pdmodel.interactive.documentnavigation.destination.PDDestination
import com.tom_roush.pdfbox.pdmodel.interactive.documentnavigation.outline.PDOutlineItem
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.CyclicBarrier
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream
import kotlin.math.roundToInt

class LibraryTestRunner : Instrumentation() {
    private var readingDisplayOnly = false
    private var epubDefaultOnly = false
    private var resumeAccessibilityOnly = false
    private var largeTextOnly = false
    private var measuredTextOnly = false
    private var measuredEpubOnly = false
    private var measuredVerticalDirection: String? = null
    private var authoredEpubFlow: String? = null
    private var bodyPinchFormat: String? = null
    private var captureBodyPinch = false
    private var verifyConstrainedEpubWindow = false
    private var multilingualReaderMode: String? = null
    private var mixedImportSha256: String? = null
    private var catalogRefreshFixture: String? = null
    private var multilingualFormat: String? = null
    private var multilingualDirectSwipe = false
    private var multilingualTraceSwipe = false
    private var argumentsForMixedFacing = false
    private var requireFolioKeyboard = false
    private var readingGuideOnly = false
    private var epubLinkAccessibilityOnly = false
    private var epubFootnoteStylesOnly = false
    private var homeResumeCardsOnly = false
    private var libraryFormatOnly = false
    private var captureHomeResumeCards = false
    private var fixedPageAccessibilityOnly = false
    private var fixedPublicationAccessibilityOnly = false
    private var fixedAuthoredSpreadsOnly = false
    private var libraryDropOnly = false
    private var importIntegrityOnly = false
    private var queueFixture: String? = null
    private var queueFaults: String? = null
    private var wifiQueueFixture: String? = null
    private var expectedOcrClipboard: String? = null
    private var resumableQueueFixture: String? = null
    private var fixedPreviewTranslationFixture: String? = null
    private var networkChangeQueueFixture: String? = null
    private var hybridFixture: String? = null
    private var keepExchangeFixture = false
    private var verifyMacEpubHighlights = false
    private var verifyIOSCrossPageTxt = false
    private var crossPageTxtExchange = false
    private var crossPageTxtReturn: String? = null
    private var pdfExchangeSource: String? = null
    private var expectedPdfExchangeNote: String? = null
    private var verifyPdfExchangeStyles = false
    private var translationFixture: String? = null
    private var translationOnly = false
    private var verifyVerticalJapaneseOcr = false
    override fun onCreate(arguments: Bundle?) {
        super.onCreate(arguments)
        resumeAccessibilityOnly = arguments?.getString("resume_accessibility_only") == "true"
        homeResumeCardsOnly = arguments?.getString("home_resume_cards_only") == "true"
        libraryFormatOnly = arguments?.getString("library_format_only") == "true"
        catalogRefreshFixture = arguments?.getString("catalog_refresh_fixture")
        importIntegrityOnly = arguments?.getString("import_integrity_only") == "true"
        captureHomeResumeCards = arguments?.getString("capture_home_resume_cards") == "true"
        largeTextOnly = arguments?.getString("large_txt_only") == "true"
        measuredTextOnly = arguments?.getString("measured_txt_only") == "true"
        measuredEpubOnly = arguments?.getString("measured_epub_only") == "true"
        measuredVerticalDirection = arguments?.getString("measured_vertical_direction")
        authoredEpubFlow = arguments?.getString("authored_epub_flow")
        if (arguments?.getString("body_pinch_only") == "true") {
            bodyPinchFormat = arguments.getString("body_pinch_format") ?: "all"
            captureBodyPinch = arguments.getString("capture_body_pinch") == "true"
        }
        verifyConstrainedEpubWindow = arguments?.getString("constrained_epub_window") == "true"
        multilingualReaderMode = arguments?.getString("multilingual_reader_mode")
        mixedImportSha256 = arguments?.getString("mixed_import_sha256")
        multilingualFormat = arguments?.getString("multilingual_format")
        multilingualDirectSwipe = arguments?.getString("multilingual_direct_swipe") == "true"
        multilingualTraceSwipe = arguments?.getString("multilingual_trace_swipe") == "true"
        argumentsForMixedFacing = arguments?.getString("multilingual_mixed_facing") == "true"
        requireFolioKeyboard = arguments?.getString("require_folio_keyboard") == "true"
        readingGuideOnly = arguments?.getString("reading_guide_only") == "true"
        readingDisplayOnly = arguments?.getString("reading_display_only") == "true"
        epubDefaultOnly = arguments?.getString("epub_default_only") == "true"
        epubLinkAccessibilityOnly = arguments?.getString("epub_link_accessibility_only") == "true"
        epubFootnoteStylesOnly = arguments?.getString("epub_footnote_styles_only") == "true"
        fixedPageAccessibilityOnly = arguments?.getString("fixed_page_accessibility_only") == "true"
        fixedPublicationAccessibilityOnly = arguments?.getString("fixed_publication_accessibility_only") == "true"
        fixedAuthoredSpreadsOnly = arguments?.getString("fixed_authored_spreads_only") == "true"
        libraryDropOnly = arguments?.getString("library_drop_only") == "true"
        queueFixture = arguments?.getString("queue_fixture")
        queueFaults = arguments?.getString("queue_faults")
        wifiQueueFixture = arguments?.getString("wifi_queue_fixture")
        expectedOcrClipboard = arguments?.getString("expected_ocr_clipboard")
        resumableQueueFixture = arguments?.getString("resumable_queue_fixture")
        fixedPreviewTranslationFixture = arguments?.getString("fixed_preview_translation_fixture")
        networkChangeQueueFixture = arguments?.getString("network_change_queue_fixture")
        hybridFixture = arguments?.getString("hybrid_fixture")
        expectedPdfExchangeNote = arguments?.getString("expected_pdf_exchange_note")
        verifyPdfExchangeStyles = arguments?.getString("verify_pdf_exchange_styles") == "true"
        translationFixture = arguments?.getString("translation_fixture")
        translationOnly = arguments?.getString("translation_only") == "true"
        verifyVerticalJapaneseOcr = arguments?.getString("verify_vertical_japanese_ocr") == "true"
        keepExchangeFixture = arguments?.getString("keep_exchange_fixture") == "true"
        verifyMacEpubHighlights = arguments?.getString("verify_mac_epub_highlights") == "true"
        verifyIOSCrossPageTxt = arguments?.getString("verify_ios_cross_page_txt") == "true"
        crossPageTxtExchange = arguments?.getString("cross_page_txt_exchange") == "true"
        crossPageTxtReturn = arguments?.getString("cross_page_txt_return")
        pdfExchangeSource = arguments?.getString("verify_pdf_exchange")?.takeIf { it == "macos" || it == "ios" }
            ?: "macos".takeIf { arguments?.getString("verify_mac_pdf_exchange") == "true" }
        start()
    }

    override fun onStart() {
        if (translationOnly) {
            val result = runCatching {
                val mode = checkNotNull(translationFixture)
                verifyTranslation()
                "PASS: translation model mode: $mode"
            }
            finish(if (result.isSuccess) Activity.RESULT_OK else Activity.RESULT_CANCELED, Bundle().apply {
                putString("stream", "\n" + result.fold({ it }, Throwable::stackTraceToString))
            })
            return
        }
        expectedOcrClipboard?.let { encoded ->
            val result = runCatching {
                val expected = android.util.Base64.decode(encoded, android.util.Base64.DEFAULT).decodeToString()
                val activity = startActivitySync(Intent(targetContext, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                try {
                    var actual: String? = null
                    val deadline = SystemClock.elapsedRealtime() + 5_000
                    while (actual == null && SystemClock.elapsedRealtime() < deadline) {
                        runOnMainSync {
                            if (activity.hasWindowFocus()) {
                                actual = activity.getSystemService(ClipboardManager::class.java).primaryClip
                                    ?.getItemAt(0)?.coerceToText(activity)?.toString()
                            }
                        }
                        if (actual == null) Thread.sleep(100)
                    }
                    check(actual == expected) { "OCR clipboard readback differed from the recognized text" }
                } finally {
                    runOnMainSync { activity.finish() }
                }
                "PASS: foreground clipboard readback matched the recognized image text"
            }
            finish(if (result.isSuccess) Activity.RESULT_OK else Activity.RESULT_CANCELED, Bundle().apply {
                putString("stream", "\n" + result.fold({ it }, Throwable::stackTraceToString))
            })
            return
        }
        if (importIntegrityOnly) {
            val name = "import-integrity-${UUID.randomUUID()}.db"
            val folder = File(targetContext.cacheDir, name)
            val result = runCatching {
                verifyImportAndResume(name, folder)
                "PASS: concurrent TXT import and missing-original recovery preserve reading data"
            }
            folder.deleteRecursively()
            targetContext.deleteDatabase(name)
            finish(if (result.isSuccess) Activity.RESULT_OK else Activity.RESULT_CANCELED, Bundle().apply {
                putString("stream", "\n" + result.fold({ it }, Throwable::stackTraceToString))
            })
            return
        }
        if (crossPageTxtExchange) {
            val result = runCatching { verifyCrossPageTxtHighlight() }
            finish(if (result.isSuccess) Activity.RESULT_OK else Activity.RESULT_CANCELED, Bundle().apply {
                putString("stream", "\n" + result.fold({ checkNotNull(it) }, Throwable::stackTraceToString))
            })
            return
        }
        bodyPinchFormat?.let { format ->
            val result = runCatching { verifyFlowableBodyPinch(format) }
            finish(if (result.isSuccess) Activity.RESULT_OK else Activity.RESULT_CANCELED, Bundle().apply {
                putString("stream", "\n" + result.fold({ it }, Throwable::stackTraceToString))
            })
            return
        }
        authoredEpubFlow?.let { writing ->
            val result = runCatching {
                if (writing == "without-webview") verifyAuthoredVerticalWithoutWebView()
                else {
                    val report = verifyAuthoredEpubFlow(writing)
                    if (writing == "vertical") "$report\n${verifyVerticalSelectionAtPageEdge()}" else report
                }
            }
            finish(if (result.isSuccess) Activity.RESULT_OK else Activity.RESULT_CANCELED, Bundle().apply {
                putString("stream", "\n" + result.fold({ it }, Throwable::stackTraceToString))
            })
            return
        }
        val vertical = measuredVerticalDirection
        if (vertical != null) {
            val result = runCatching { verifyMeasuredVerticalEpub(vertical) }
            finish(if (result.isSuccess) Activity.RESULT_OK else Activity.RESULT_CANCELED, Bundle().apply {
                putString("stream", "\n" + result.fold({ it }, Throwable::stackTraceToString))
            })
            return
        }
        val multilingual = multilingualReaderMode
        if (multilingual != null) {
            val result = runCatching {
                when (multilingual) {
                    "probe-big5" -> probeMultilingualBig5()
                    "reading-goals" -> verifyReadingGoalsScreen()
                    "pdf-outline-position" -> verifyPdfOutlinePositions()
                    "vertical-dock-early", "vertical-dock-late", "vertical-dock-continuous" ->
                        probeVerticalDockAccessibility(multilingual.substringAfterLast('-'))
                    "theme-accessibility" -> verifyMultilingualThemeAccessibility()
                    "talkback-theme" -> verifyMultilingualThemeAccessibility(talkBack = true)
                    "talkback-split-focus" -> verifyTalkBackSplitFocus()
                    "talkback-text-focus" -> verifyMultilingualThemeAccessibility(talkBack = true, restoreTextFocus = true)
                    "talkback-shelf-actions" -> verifyShelfActionsAccessibility()
                    "localized-preview" -> verifyLocalizedPreviewRecovery()
                    "pending-reader-back" -> verifyPendingReaderBack()
                    "continuous-source-sync" -> verifyContinuousSourceSync(
                        uniqueEpubFixture("multilingual/en.epub", ::continuousSourceChapter), ::withContinuousReader,
                        ::verifyLegacyPagedLine)
                    "chapter-reading-order" -> verifyChapterReadingOrder { layout, verify ->
                        withResumedTestBook("Scroll Harbor.epub", uniqueEpubFixture("multilingual/scroll-harbor.epub"),
                            "OFF", layout, prepare = { library, book -> library.setReadingLayout(book.id, layout) },
                            verify = verify)
                    }
                    "cloud-account-switch" -> listOf(
                        verifyCloudAccountSwitch(targetContext, ::restoreLegacyCloudColumns, ::exerciseOriginalsPanel),
                        verifyScopedOriginalTransfers(targetContext, ::exerciseSingleOriginalTransfer),
                        verifyCloudProgressChoices(targetContext, ::exerciseProgressReviewPanel),
                        verifyCloudProgressLocations(targetContext, context.assets.open("harbor-notes.pdf").use { it.readBytes() },
                            ::exerciseProgressLocations),
                        verifyCloudShelfProgress(),
                        verifyCloudBookmarkConflicts(targetContext, ::exerciseBookmarkReviewPanel)
                    ).joinToString("\n")
                    "cloud-offline-sign-out" -> listOf(verifyCloudAccountRecovery(), verifyCloudOfflineSignOut(),
                        verifyCloudDeviceRevocation()).joinToString("\n")
                    "cloud-upgrade-seed" -> verifyCloudUpgradeSession(seed = true)
                    "cloud-upgrade-restore" -> verifyCloudUpgradeSession(seed = false)
                    "annotation-upgrade-seed" -> verifyUpgradeAnnotations(seed = true)
                    "annotation-upgrade-restore" -> verifyUpgradeAnnotations(seed = false)
                    "series-overview-viewport" -> verifySeriesOverviewViewport()
                    "shelf-batch-actions" -> verifyShelfBatchActions()
                    "shelf-arrival-seed", "shelf-arrival-expire", "shelf-arrival-reopen" ->
                        verifyShelfArrivalScreen(multilingual)
                    "catalog-refresh-position" -> verifyCatalogRefreshPosition(checkNotNull(catalogRefreshFixture))
                    "catalog-return-focus" -> verifyCatalogReturnFocus(checkNotNull(catalogRefreshFixture))
                    "catalog-offline-seed", "catalog-offline-reopen" ->
                        verifyCatalogOffline(checkNotNull(catalogRefreshFixture), multilingual == "catalog-offline-seed")
                    "reader-find-continuity" -> listOf(verifyReaderFindContinuity(), verifyReflowAdjacentFind()).joinToString("\n")
                    "pdf-find-step" -> verifyPdfAdjacentFind()
                    "epub-printed-find" -> verifyEpubPrintedFind()
                    "mixed-files-import" -> {
                        val expected = checkNotNull(mixedImportSha256).split(",").sorted()
                        Library(targetContext).use { library ->
                            val actual = library.books().map { book ->
                                MessageDigest.getInstance("SHA-256").digest(library.file(book).readBytes())
                                    .joinToString("") { "%02x".format(it) }
                            }.sorted()
                            check(expected.size == 3 && actual == expected) { "Unexpected library originals: $actual" }
                        }
                        "PASS: mixed Files imports retained three unique originals with matching hashes"
                    }
                    "directory-scroll" -> verifyDirectoryScroll(::clickMultilingualControl) { owner, marker ->
                        multilingualText(owner, marker)
                    }
                    "reader-bookmark-controls" -> verifyReaderBookmarkControls()
                    "selected-text-find" -> verifySelectedTextFind()
                    "selection-copy-with-source" -> verifySelectionCopyWithSource()
                    "authored-epub-direction" -> verifyAuthoredParagraphDirections()
                    "epub-illustration-viewer" -> verifyEpubIllustrationViewer()
                    "ocr-find-invalidation" -> verifyOcrFindInvalidation()
                    "reflowable-note-retry" -> verifyReflowableNoteRetry()
                    "direct-selection-note" -> verifyDirectSelectionNote(cold = false)
                    "direct-selection-note-cold" -> verifyDirectSelectionNote(cold = true)
                    "inline-selection-note" -> verifyDirectSelectionNote(cold = false, inline = true)
                    "inline-selection-note-cold" -> verifyDirectSelectionNote(cold = true, inline = true)
                    "vertical-inline-note" -> verifyVerticalInlineNote(cold = false)
                    "vertical-inline-note-cold" -> verifyVerticalInlineNote(cold = true)
                    "vertical-inline-note-accessibility" -> verifyVerticalInlineNote(cold = true, verifyAccessibility = true)
                    "vertical-finish" -> verifyVerticalFinish()
                    "vertical-authored-scroll-note" -> verifyVerticalInlineNote(cold = false, authoredScroll = true)
                    "vertical-authored-scroll-note-cold" -> verifyVerticalInlineNote(cold = true, authoredScroll = true)
                    "pdf-selection-note" -> verifyPdfSelectionNote(cold = false)
                    "pdf-selection-note-cold" -> verifyPdfSelectionNote(cold = true)
                    "fixed-epub-geometry-note" -> verifyFixedEpubGeometryNotes()
                    "fixed-epub-fragments" -> {
                        val failures = listOf(ReaderLayout.SINGLE, ReaderLayout.CONTINUOUS).mapNotNull { layout ->
                            runCatching { verifyFixedPublicationPanInReader(layout) }.exceptionOrNull()?.let {
                                "$layout: ${it.message}"
                            }
                        }
                        check(failures.isEmpty()) { failures.joinToString("\n") }
                        "PASS: fixed EPUB links, contents and printed pages reveal the authored destination"
                    }
                    "fixed-epub-selection-note" -> verifyFixedEpubSelectionNote(cold = false)
                    "fixed-epub-selection-note-cold" -> verifyFixedEpubSelectionNote(cold = true)
                    "fixed-epub-preview-translation" -> verifyFixedEpubPreviewTranslation(checkNotNull(fixedPreviewTranslationFixture))
                    "fixed-svg-viewport" -> verifyFixedSvgViewport()
                    "fixed-svg-selection-note" -> verifyFixedSvgViewport(createNote = true)
                    "fixed-svg-vertical-decorations" -> verifyVerticalFixedSvgDecorations()
                    "talkback-fixed-note-actions" -> verifyTalkBackFixedNoteActions()
                    "reflowable-annotation-styles" -> verifyReflowableAnnotationStyles(cold = false)
                    "reflowable-annotation-styles-cold" -> verifyReflowableAnnotationStyles(cold = true)
                    "selected-text-note" -> verifySelectedTextNote()
                    "download-faults" -> {
                        verifyDownloadFaults(checkNotNull(queueFaults))
                        "PASS: interrupted download recovery, empty response retry, HTML response and size limit; " +
                            "disguised HTML rejected, EPUB retry and explicit HTML preview/import"
                    }
                    else -> verifyMultilingualReaders(multilingual)
                }
            }
            finish(if (result.isSuccess) Activity.RESULT_OK else Activity.RESULT_CANCELED, Bundle().apply {
                putString("stream", "\n" + result.fold({ it }, Throwable::stackTraceToString))
            })
            return
        }
        if (measuredTextOnly || measuredEpubOnly) {
            val result = runCatching {
                if (measuredEpubOnly) verifyMeasuredEpubPages()
                else verifyMeasuredParagraphDirection() + "\n" + verifyMeasuredTextPages()
            }
            finish(if (result.isSuccess) Activity.RESULT_OK else Activity.RESULT_CANCELED, Bundle().apply {
                putString("stream", "\n" + result.fold({ it }, Throwable::stackTraceToString))
            })
            return
        }
        if (homeResumeCardsOnly) {
            val result = runCatching { verifyHomeResumeCards() }
            finish(if (result.isSuccess) Activity.RESULT_OK else Activity.RESULT_CANCELED, Bundle().apply {
                putString("stream", "\n" + (result.exceptionOrNull()?.stackTraceToString()
                    ?: "PASS: three horizontal resume cards, fourth book in overflow, visible card and keyboard focus after reading, " +
                        "same-title EPUB/TXT progress, reread, cloud anchor and local pagination"))
            })
            return
        }
        if (libraryFormatOnly) {
            val result = runCatching { verifyLibraryFormatFilter() }
            finish(if (result.isSuccess) Activity.RESULT_OK else Activity.RESULT_CANCELED, Bundle().apply {
                putString("stream", "\n" + (result.exceptionOrNull()?.stackTraceToString()
                    ?: "PASS: native format filter combined with favorites, search, sort, tab navigation, and reader return including cold resume"))
            })
            return
        }
        if (resumeAccessibilityOnly) {
            val result = runCatching { verifyResumeAccessibilityFocus() }
            finish(if (result.isSuccess) Activity.RESULT_OK else Activity.RESULT_CANCELED, Bundle().apply {
                putString("stream", "\n" + (result.exceptionOrNull()?.stackTraceToString()
                    ?: "PASS: accessibility focus returned to the resume card and fell back to the shelf card after finishing"))
            })
            return
        }
        if (epubDefaultOnly || readingDisplayOnly || readingGuideOnly || epubLinkAccessibilityOnly || epubFootnoteStylesOnly || fixedPageAccessibilityOnly || fixedPublicationAccessibilityOnly || fixedAuthoredSpreadsOnly ||
            libraryDropOnly) {
            val result = runCatching {
                if (libraryDropOnly) {
                    check(android.os.Build.VERSION.SDK_INT >= 29)
                    verifyLibraryDrop()
                    "PASS: native drag imported the PDF and TXT, deduplicated the renamed copy and reported the damaged EPUB"
                } else if (epubDefaultOnly) {
                    verifyImportedEPUBDefaultInReader()
                    verifyImportedTXTDefaultInReader()
                    "PASS: imported EPUB and TXT defaults opened continuous reading and kept layout changes scoped"
                } else if (readingDisplayOnly) {
                    verifyReadingDisplay()
                    "PASS: reader display default, preference, modal focus and shelf release"
                } else if (readingGuideOnly) {
                    verifyReadingGuideControls()
                    "PASS: native reading guide range actions, keyboard controls and 48 dp target"
                } else if (epubFootnoteStylesOnly) {
                    verifyStyledEpubFootnotes()
                    verifyAccessibleEpubLinks()
                    "PASS: native EPUB footnotes retained inline styles, plain clipboard text and three reader positions; ordinary links retained return history"
                } else if (epubLinkAccessibilityOnly) {
                    verifyAccessibleEpubLinks()
                    verifyStyledEpubLinkHighlight()
                    verifyLegacyVerticalResumeInReader()
                    verifyTextSearchMarkInReader()
                    "PASS: accessibility opened an EPUB footnote and jumped to the linked text with return history, styled links retained their highlights, and vertical EPUB resumed after pagination migration, and text search marked the selected result"
                } else if (fixedPageAccessibilityOnly) {
                    verifyFixedPanInReader()
                    "PASS: accessibility panned the enlarged PDF in four directions and adjusted reading brightness"
                } else if (fixedAuthoredSpreadsOnly) {
                    verifyFixedAuthoredSpreads()
                    "PASS: authored RTL cover, physical slots, centered leaf, thumbnail jump and selected page across orientation changes"
                } else if (android.webkit.WebView.getCurrentWebViewPackage() == null) {
                    verifyFixedPublicationWithoutWebView()
                    "PASS: fixed EPUB without WebView showed its notice and native text, kept page navigation, and omitted the unavailable thumbnail grid"
                } else {
                    verifyFixedPublicationPanInReader()
                    verifyFixedSpreadAfterNarrowing()
                    verifyShelfFixedPublicationReopens()
                    "PASS: fixed EPUB retained its viewport and zoom after link navigation, rotation, paper changes and a facing-page layout round trip"
                }
            }
            finish(if (result.isSuccess) Activity.RESULT_OK else Activity.RESULT_CANCELED, Bundle().apply {
                putString("stream", "\n" + result.fold({ it }, Throwable::stackTraceToString))
            })
            return
        }
        val name = "test-${UUID.randomUUID()}.db"
        val folder = File(targetContext.cacheDir, name)
        if (largeTextOnly) {
            val report = StringBuilder()
            val result = runCatching {
                check(folder.mkdirs())
                verifyLargeTextPagination(folder) { report.appendLine(it) }
            }
            folder.deleteRecursively()
            finish(if (result.isSuccess) Activity.RESULT_OK else Activity.RESULT_CANCELED, Bundle().apply {
                putString("stream", "\n" + (result.exceptionOrNull()?.stackTraceToString() ?: report.toString()))
            })
            return
        }
        val result = runCatching {
            verifyImportAndResume(name, folder)
            verifyLargeTextPagination(folder)
            verifyCrossPageSearch(folder)
            verifyCanonicalSearch(folder)
            verifyTextSearchBatches(folder)
            verifyLargeMultilingualText(folder)
            verifyCjkTextDirectory(folder)
            verifyPrintedTextDirectory(folder)
            verifyLocalizedPrintedTextDirectories(folder)
            verifyTextEncoding(name, folder)
            verifyPreviewImport(folder)
            verifyEncodingAnnotationMigration()
            verifyLargeTextEncodingRemap(folder)
            verifyCrossPageTxtHighlight()
            verifyPdf(name, folder)
            verifyPdfOutline(folder)
            verifyPdfPageLabels(folder)
            verifyProtectedPdfImport(folder)
            verifyNativePdfSearch(folder)
            verifyRotatedPdfText(folder)
            verifyPdfSearchBatches(folder)
            verifyVerticalPdfText(folder)
            verifyPdfHighlightPersistence(folder)
            verifyPdfHighlightExchange(folder)
            verifyEpub(name, folder)
            verifyEPUBReimportRestoresMissingOriginal()
            verifyEPUBInlineLinks(folder)
            verifyEPUBGlossary(folder)
            verifyVerticalEPUB(folder)
            verifyEPUBPrintedPages(folder)
            verifyFixedPublication(folder)
            verifySeries()
            verifyStructuredFormats(name, folder)
            verifyWordDocumentHeadings(name, folder)
            verifyOpenDocumentVisibleText(name, folder)
            verifyFB2Illustrations(name, folder)
            verifyFixedPageFormats(name, folder)
            verifyOriginalCovers(name, folder)
            verifyKindleIllustrations(name, folder)
            verifyLegacyKindle(name, folder)
            verifyKf8(name, folder)
            verifyHuffCdic(name, folder)
            verifySources(folder)
            verifyShelfArrivals()
            verifyLibrarySort()
            verifyEPUBBookFlowExchange(folder)
            verifyImportedEPUBFlowInReader()
            verifyImportedEPUBDefaultInReader()
            verifyImportedTXTDefaultInReader()
            verifyReadingExchange(name, folder)
            verifyEPUBHighlightImport(name, folder)
            verifyHighlightSchemaUpgrade(folder)
            verifyContinueVisibility(folder)
            verifyBookMetadataExchange(folder)
            verifyReaderPreferenceExchange(name, folder)
            verifySampledPhotoOcr(folder)
            verifyScannedPdfOcr(name, folder)
            verifyTranslation()
            verifyReadingGoals(name, folder)
            verifyGoalExchange(name, folder)
            verifyRereading(name, folder)
            verifyReaderLayout()
            verifySwipeDirections()
            queueFixture?.let {
                verifyDownloadQueue(it)
                verifyDownloadQueueWriteFailure(it, queueFaults)
            }
            queueFaults?.let(::verifyDownloadFaults)
            resumableQueueFixture?.let { verifyResumableDownload(it, networkChange = false) }
            val activity = startActivitySync(Intent(targetContext, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            waitForIdleSync()
            check(!activity.isFinishing)
            var zoomFailure: Throwable? = null
            runOnMainSync {
                zoomFailure = runCatching { verifyFixedPageZoom(activity) }.exceptionOrNull()
                activity.finish()
            }
            zoomFailure?.let { throw it }
            wifiQueueFixture?.let(::verifyWifiOnlyDownload)
            networkChangeQueueFixture?.let { verifyResumableDownload(it, networkChange = true) }
        }
        targetContext.deleteDatabase(name)
        folder.deleteRecursively()
        val output = result.exceptionOrNull()?.stackTraceToString()
            ?: "PASS: TXT import, deduplication, reopen, rejected corrupt input, PDF rendering and fixed-page pinch zoom, EPUB order, series, vertical writing, links, footnotes, original page labels and authored layouts, legacy Kindle decompression, KF8 reconstruction, HUFF/CDIC and original covers, FB2 and FB2 ZIP illustrations, persisted notes and highlights, RSS/OPDS parsing, reading exchange with EPUB chapter anchors, TXT encoding and annotation remapping, reader preferences and layout, gesture direction, PDF/CBZ/AZW4 OCR, reading goals and goal exchange, reread rounds and native activity start" +
                (if (queueFixture != null) "; download failure, cancellation and retry, and recovery from queue write failures and interrupted cleanup" else "") +
                (if (queueFaults != null) "; interrupted download recovery, empty response retry, HTML response and size limit" else "") +
                (if (wifiQueueFixture != null) "; Wi-Fi-only download waits on cellular and resumes on Wi-Fi" else "") +
                (if (resumableQueueFixture != null) "; interrupted EPUB resumes at nonzero HTTP range and matches original bytes" else "") +
                (if (networkChangeQueueFixture != null) "; active EPUB download resumes after the network is restored" else "") +
                (if (verifyVerticalJapaneseOcr) "; vertical Japanese OCR column order and physical-page search" else "") +
                (translationFixture?.let { "; translation model mode: $it" } ?: "")
        finish(if (result.isSuccess) Activity.RESULT_OK else Activity.RESULT_CANCELED, Bundle().apply {
            putString("stream", "\n$output\n")
        })
    }

    private fun verifyLibraryFormatFilter() {
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val resumeKey = ShelfDisplaySettings.RESUME_KEY
        val rowsKey = ShelfDisplaySettings.ROWS_KEY
        val sortKey = ShelfDisplaySettings.SORT_KEY
        val saved = settings.all
        val library = Library(targetContext)
        val fixtures = mutableListOf<Book>()
        val alpha = "Format QA Match Alpha"
        val zulu = "Format QA Match Zulu"
        val epub = "Format QA Match EPUB"
        val other = "Format QA Other"
        val marker = "Synthetic format reader ${UUID.randomUUID()}"
        fun launch() = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        try {
            check(settings.edit().putBoolean(resumeKey, false).putBoolean(rowsKey, true)
                .putString(sortKey, LibrarySort.RECENT.name).commit())
            for (title in listOf(alpha, zulu, other)) {
                fixtures.add(library.importBook("$title.txt", "$marker\n$title".byteInputStream()))
            }
            val epubBytes = uniqueEpubFixture("harbor-notes.epub") { path, bytes ->
                if (path.endsWith(".opf")) bytes.toString(Charsets.UTF_8).replace("Harbor Notes", epub).toByteArray()
                else bytes
            }
            fixtures.add(library.importBook("$epub.epub", epubBytes.inputStream()))
            library.setFavorite(fixtures.first().id, true)
            var activity = launch()
            try {
                fun label(id: Int) = activity.getString(id)
                fun exact(node: AccessibilityNodeInfo, value: String) = node.isVisibleToUser &&
                    (value.equals(node.text?.toString(), ignoreCase = true) ||
                        value.equals(node.contentDescription?.toString(), ignoreCase = true))
                fun control(value: String) = waitForAccessibilityNode(value) { it.isClickable && exact(it, value) }
                fun press(value: String, find: () -> AccessibilityNodeInfo) {
                    repeat(4) {
                        if (find().performAction(AccessibilityNodeInfo.ACTION_CLICK)) return
                        SystemClock.sleep(200)
                    }
                    error("Accessibility action did not activate $value")
                }
                fun click(value: String) = press(value) { control(value) }
                fun cardMatches(node: AccessibilityNodeInfo, title: String) = node.isVisibleToUser && node.isClickable &&
                    node.contentDescription?.toString()?.startsWith(title) == true
                fun card(title: String) = waitForAccessibilityNode(title) { cardMatches(it, title) }
                fun absent(title: String) = check(uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(title)
                    .orEmpty().none { cardMatches(it, title) }) { "Unexpected visible book: $title" }
                val all = label(R.string.library_all_formats)
                fun summary(format: String) = activity.getString(R.string.library_format_summary, format)
                fun choose(before: String, after: String) {
                    click(summary(before))
                    waitForAccessibilityNode(before) { exact(it, before) && it.isChecked }
                    click(after)
                    control(summary(after))
                }
                fun checkSortedTxt() {
                    control(summary("TXT"))
                    val first = Rect().also(card(alpha)::getBoundsInScreen)
                    val second = Rect().also(card(zulu)::getBoundsInScreen)
                    check(first.top < second.top) { "Title sort changed: $first, $second" }
                    absent(epub)
                    absent(other)
                }
                fun waitForContent() = waitForAccessibilityNode(marker) { it.text?.contains(marker) == true }

                waitForIdleSync()
                click(label(R.string.library))
                choose(all, "EPUB")
                card(epub)
                absent(alpha)
                choose("EPUB", "TXT")
                card(other)
                absent(epub)
                click(label(R.string.library_favorites_only))
                card(alpha)
                absent(zulu)
                click(label(R.string.library_show_all))
                click(label(R.string.search))
                waitForAccessibilityNode(label(R.string.library_search)) { it.text != null }
                val search = checkNotNull(editableAccessibilityNode(uiAutomation.rootInActiveWindow))
                check(search.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                    putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, "Format QA Match")
                }))
                click(label(R.string.search))
                click(label(R.string.display))
                click(activity.getString(R.string.library_sort_summary, label(R.string.sort_recent)))
                click(label(R.string.sort_title))
                checkSortedTxt()
                choose("TXT", all)
                card(epub)
                absent(other)
                choose(all, "TXT")
                click(label(R.string.home))
                click(label(R.string.library))
                checkSortedTxt()

                press(zulu) { card(zulu) }
                waitForContent()
                sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                checkSortedTxt()
                click(label(R.string.home))
                click(label(R.string.browse_library))
                control(summary(all))
                card(epub)
                card(other)
                check(settings.edit().putBoolean(resumeKey, true).commit())
                runOnMainSync { activity.finish() }
                waitForIdleSync()
                activity = launch()
                waitForContent()
                sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                checkSortedTxt()
            } finally {
                runOnMainSync { activity.finish() }
                waitForIdleSync()
            }
        } finally {
            val edit = settings.edit()
            for (key in listOf(resumeKey, rowsKey)) {
                val value = saved[key] as? Boolean
                if (value == null) edit.remove(key) else edit.putBoolean(key, value)
            }
            for (key in listOf(sortKey, "last_reader_shelf")) edit.putString(key, saved[key] as? String)
            edit.commit()
            for (book in fixtures) {
                library.writableDatabase.delete("books", "id = ?", arrayOf(book.id))
                library.file(book).delete()
            }
            library.close()
        }
    }

    private fun verifyNextVolumeRules(three: List<Book>) {
        val (first, middle, end) = three
        val base = "0000000001"
        fun shelf(vararg keys: String?): SeriesShelf {
            val memberships = three.zip(keys.asList()).associate { (book, key) ->
                book.id to listOf(EpubSeries("test", "Test", book.author, key?.let { EpubSeries.Position(it, it) }))
            }
            return SeriesShelf.group(three.reversed(), memberships).single()
        }
        val final = "0000000002"
        val fractional = shelf("$base.D02", "$base.D1", final)
        check(fractional.nextVolume(first.id) == middle && fractional.nextVolume(middle.id) == end)
        check(fractional.nextVolume(end.id) == null)
        val division = "$base.H0000000002"
        check(shelf(division, "$base.H0000000010", final).nextVolume(first.id) == middle)
        for (unclear in listOf(shelf(base, base, final), shelf(base, final, final),
            shelf(base, final, null), shelf("$base.D1", division, final))) {
            check(unclear.books.size == 3 && unclear.books.all { unclear.nextVolume(it.id) == null })
        }
    }

    private fun verifySeriesOverviewViewport(): String {
        val library = Library(targetContext)
        val fixtures = mutableListOf<Book>()
        val groupPrefix = "Viewport Series"
        val groupCount = 48
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val resumeKey = ShelfDisplaySettings.RESUME_KEY
        val previousResume = settings.all[resumeKey] as? Boolean
        val readerShelfKey = "last_reader_shelf"
        val previousReaderShelf = settings.getString(readerShelfKey, null)
        fun launch() = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        var activity: Activity? = null
        try {
            check(settings.edit().putBoolean(resumeKey, false).commit())
            fun addVolume(name: String, suffix: String, number: String) {
                val epub = uniqueEpubFixture("multilingual/en.epub") { path, bytes ->
                    if (!path.endsWith(".opf")) bytes else bytes.toString(Charsets.UTF_8)
                        .replace(Regex("<dc:title>.*?</dc:title>"), "<dc:title>$name $suffix</dc:title>")
                        .replace("</metadata>", "<meta name=\"calibre:series\" content=\"$name\"/>" +
                            "<meta name=\"calibre:series_index\" content=\"$number\"/></metadata>").toByteArray()
                }
                fixtures.add(library.importBook("$name $suffix.epub", epub.inputStream()))
            }
            for (name in (1..groupCount).map { "$groupPrefix ${it.toString().padStart(2, '0')}" } + "Outside Viewport") {
                // The scrolled viewport is anchored at 16. Only its target area needs extra volumes.
                val inTargetArea = (name.substringAfterLast(' ').toIntOrNull() ?: -1) in 16..20
                if (inTargetArea) addVolume(name, "Finale", "2")
                addVolume(name, "Volume", "1")
                if (inTargetArea) addVolume(name, "Interlude", "1.5")
            }
            verifyNextVolumeRules(fixtures.filter { it.title.startsWith("$groupPrefix 18 ") })
            var owner = launch()
            activity = owner
            clickMultilingualControl(owner, R.string.library)
            val seriesLabel = owner.getString(R.string.shelf_series)
            if (owner.resources.configuration.screenWidthDp < 720) {
                clickMultilingualControl(owner, R.string.shelf_picker)
                chooseVisibleReaderOption(seriesLabel)
            } else {
                clickAccessibilityNode(seriesLabel)
            }
            fun seriesList(expectedCount: Int) = waitForReaderView(owner, "$expectedCount native series rows") { view ->
                (view as? ListView)?.takeIf { it.count == expectedCount + 1 && it.childCount > 2 }
            }
            seriesList(groupCount + 1)
            clickMultilingualControl(owner, R.string.search)
            waitForAccessibilityNode(owner.getString(R.string.library_search)) { it.text != null }
            val search = checkNotNull(editableAccessibilityNode(uiAutomation.rootInActiveWindow))
            check(search.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, groupPrefix)
            }))
            clickAccessibilityNode(owner.getString(R.string.search))

            fun snapshot(list: ListView): List<Pair<String, Int>> {
                var rows = emptyList<Pair<String, Int>>()
                runOnMainSync {
                    rows = (0 until list.childCount).mapNotNull { index ->
                        val view = list.getChildAt(index) as? TextView ?: return@mapNotNull null
                        view.text.toString().takeIf { it.startsWith(groupPrefix) }?.let { it to view.top }
                    }
                }
                return rows
            }
            fun waitForDetail(title: String) {
                waitForReaderView(owner, title) { (it as? TextView)?.takeIf { view -> view.text.toString() == title } }
            }
            fun openVisibleSeries(list: ListView, expected: String) {
                val bounds = Rect()
                runOnMainSync {
                    val row = list.getChildAt(2) as TextView
                    check(row.text.toString().substringBefore(" · ") == expected)
                    check(row.getGlobalVisibleRect(bounds))
                }
                val time = SystemClock.uptimeMillis()
                for (action in listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP)) {
                    val event = MotionEvent.obtain(time, SystemClock.uptimeMillis(), action,
                        bounds.centerX().toFloat(), bounds.centerY().toFloat(), 0)
                    try { sendPointerSync(event) } finally { event.recycle() }
                }
                waitForDetail(expected)
            }
            var list = seriesList(groupCount)
            runOnMainSync { list.setSelectionFromTop(16, -11) }
            waitForIdleSync()
            val before = snapshot(list)
            check(before.size >= 4 && before.first().first.startsWith("$groupPrefix 16 · ")) { before }
            val target = before[2].first.substringBefore(" · ")
            for (useSystemBack in listOf(false, true)) {
                openVisibleSeries(list, target)
                if (useSystemBack) sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                else clickMultilingualControl(owner, R.string.series_back)
                list = seriesList(groupCount)
                waitForIdleSync()
                val after = snapshot(list)
                check(before == after) { "Series return reset the original rows: $before → $after" }
            }
            openVisibleSeries(list, target)
            val volume = "$target Volume"
            val interlude = "$target Interlude"
            check(waitForAccessibilityNode(volume) {
                it.isClickable && it.contentDescription?.startsWith(volume) == true
            }.performAction(AccessibilityNodeInfo.ACTION_CLICK))
            multilingualText(owner, "English opening marker.")
            sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
            waitForDetail(target)
            fun details() {
                val card = waitForAccessibilityNode(volume) {
                    it.isLongClickable && it.contentDescription?.startsWith(volume) == true
                }
                check(card.performAction(AccessibilityNodeInfo.ACTION_LONG_CLICK))
                chooseVisibleReaderOption(owner.getString(R.string.book_details))
                waitForAccessibilityNode(owner.getString(R.string.close)) { it.isClickable }
                waitForAccessibilityNode(volume) { it.text?.toString() == volume }
            }
            details()
            clickAccessibilityNode(owner.getString(R.string.close))
            details()
            chooseVisibleReaderOption(owner.getString(R.string.series_volume, "2") + " · $target Finale")
            multilingualText(owner, "English opening marker.")
            check(JSONObject(checkNotNull(settings.getString(readerShelfKey, null))).getString("book") ==
                fixtures.single { it.title == "$target Finale" }.id)
            sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
            waitForDetail(target)
            details()
            chooseVisibleReaderOption(owner.getString(R.string.series_next, interlude))
            multilingualText(owner, "English opening marker.")
            val checkpoint = JSONObject(checkNotNull(settings.getString(readerShelfKey, null)))
            check(checkpoint.getString("book") == fixtures.single { it.title == interlude }.id)
            check(settings.edit().putBoolean(resumeKey, true).commit())
            runOnMainSync { owner.finish() }
            waitForIdleSync()
            owner = launch()
            activity = owner
            multilingualText(owner, "English opening marker.")
            sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
            waitForDetail(target)
            sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
            list = seriesList(groupCount)
            waitForIdleSync()
            val restored = snapshot(list)
            check(before == restored) { "Reader startup restoration reset the series rows: $before → $restored" }
            return "PASS: opened volume 2 and next volume 1.5 from book details. $target retained " +
                "${before.first().first.substringBefore(" · ")} at y=${before.first().second} " +
                "and all ${before.size} visible rows after toolbar Back, system Back and reader startup restoration"
        } finally {
            activity?.let { runOnMainSync { it.finish() } }
            waitForIdleSync()
            val edit = settings.edit().putString(readerShelfKey, previousReaderShelf)
            if (previousResume == null) edit.remove(resumeKey) else edit.putBoolean(resumeKey, previousResume)
            edit.commit()
            for (book in fixtures) {
                library.writableDatabase.delete("books", "id = ?", arrayOf(book.id))
                library.file(book).delete()
            }
            library.close()
        }
    }

    private fun verifyCatalogOffline(address: String, seed: Boolean): String {
        val store = CatalogStore(targetContext)
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val downloads = "source_show_downloads"
        val resume = ShelfDisplaySettings.RESUME_KEY
        val previousDownloads = settings.all[downloads] as? Boolean
        val previousResume = settings.all[resume] as? Boolean
        val original = "Harbor Offline Original"
        val updated = "Harbor Offline Updated"
        val first = "Harbor Volume One"
        val second = "Harbor Volume Two"
        val hash = MessageDigest.getInstance("SHA-256").digest(address.toByteArray()).joinToString("") { "%02x".format(it) }
        val file = File(targetContext.noBackupFilesDir, "book-sources/$hash")
        var activity: Activity? = null
        var keepForReopen = false
        try {
            if (seed) store.remove(address)
            check(settings.edit().putBoolean(downloads, false).putBoolean(resume, false).commit())
            val owner = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            activity = owner
            clickMultilingualControl(owner, R.string.sources)
            fun heading(label: String) = waitForReaderView(owner, label) { view ->
                (view as? TextView)?.takeIf { !it.isClickable && it.text.toString() == label }
            }
            fun subscription(label: String) = waitForReaderView(owner, label) { view ->
                (view as? Button)?.takeIf { it.text.toString() == label && it.isEnabled }
            }
            fun openSubscription(label: String) {
                val button = subscription(label)
                runOnMainSync { check(button.performClick()) }
            }
            fun verifyPage(title: String, volume: String, offlineReason: String? = null) {
                if (offlineReason != null) heading(owner.getString(R.string.source_offline_catalog, offlineReason))
                heading(title)
                heading(volume)
                waitForReaderView(owner, "OPDS subcatalog link for $volume") { view ->
                    (view as? Button)?.takeIf { it.contentDescription?.toString() == "$volume · Browse" }
                }
                val action = owner.getString(if (offlineReason == null) R.string.refresh else R.string.retry)
                waitForReaderView(owner, action) { view ->
                    view.takeIf { it.isEnabled && it.isClickable && ((it as? TextView)?.text?.toString() == action ||
                        it.contentDescription?.toString() == action) }
                }
                check(store.subscriptions.getString(address, null) == title)
                val saved = checkNotNull(store.saved(address))
                check(saved.title == title && saved.entries.single().title == volume)
                val link = saved.entries.single().links.single()
                check(link.url == BookSources.address("/child", BookSources.address(address)) &&
                    link.action == CatalogLink.Action.CATALOG)
            }
            if (seed) {
                clickMultilingualControl(owner, R.string.add)
                waitForAccessibilityNode(owner.getString(R.string.source_add)) { it.text != null }
                val edit = checkNotNull(editableAccessibilityNode(uiAutomation.rootInActiveWindow))
                check(edit.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                    putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, address)
                }))
                clickAccessibilityNode(owner.getString(R.string.add))
                verifyPage(original, first)
                check(file.isFile)
                keepForReopen = true
                return "PASS: OPDS offline seed subscribed through the native dialog and saved the first catalog"
            }
            val initial = file.readBytes()
            openSubscription(original)
            val unavailable = owner.getString(R.string.source_http_failure, 503)
            verifyPage(original, first, unavailable)
            clickMultilingualControl(owner, R.string.retry)
            verifyPage(original, first, owner.getString(R.string.source_load_failed))
            check(initial.contentEquals(file.readBytes())) { "A failed refresh changed the saved catalog" }
            clickMultilingualControl(owner, R.string.retry)
            verifyPage(updated, second)
            clickMultilingualControl(owner, R.string.back)
            openSubscription(updated)
            verifyPage(updated, second, unavailable)
            clickMultilingualControl(owner, R.string.back)
            val target = subscription(updated)
            val valid = file.readBytes()
            file.writeBytes(valid.copyOf(valid.size - 1))
            check(store.saved(address) == null) { "A truncated catalog was accepted" }
            file.writeBytes(valid)
            runOnMainSync { check(target.performLongClick()) }
            waitForAccessibilityNode(owner.getString(R.string.source_remove_prompt)) { it.text != null }
            clickAccessibilityNode(owner.getString(R.string.remove))
            waitForReaderView(owner, "subscription and offline copy removed") { view ->
                view.takeIf { owner.hasWindowFocus() && !store.subscriptions.contains(address) && !file.exists() }
            }
            return "PASS: OPDS offline reopen retained the catalog after HTTP 503 and invalid XML, retried, refreshed, rejected truncation and removed the saved copy"
        } finally {
            activity?.let { owner -> runOnMainSync { owner.finish() } }
            waitForIdleSync()
            if (!keepForReopen) store.remove(address)
            settings.edit().apply {
                if (previousDownloads == null) remove(downloads) else putBoolean(downloads, previousDownloads)
                if (previousResume == null) remove(resume) else putBoolean(resume, previousResume)
            }.commit()
        }
    }

    private fun verifyCatalogRefreshPosition(address: String): String {
        val sources = targetContext.getSharedPreferences("book_sources", Context.MODE_PRIVATE)
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val downloads = "source_show_downloads"
        val previousDownloads = settings.all[downloads] as? Boolean
        val original = "Harbor Catalog Original"
        val updated = "Harbor Catalog Updated"
        check(sources.edit().putString(address, original).commit())
        check(settings.edit().putBoolean(downloads, false).commit())
        var activity: Activity? = null
        try {
            val owner = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            activity = owner
            clickMultilingualControl(owner, R.string.sources)
            val subscription = waitForReaderView(owner, original) { view ->
                (view as? Button)?.takeIf { it.text.toString() == original && it.isEnabled }
            }
            runOnMainSync { check(subscription.performClick()) }

            val rowName = Regex("Download Volume \\d{2}")
            fun catalogScroll(label: String): ScrollView {
                waitForReaderView(owner, label) { view ->
                    (view as? TextView)?.takeIf { it.text.toString() == label && !it.isClickable }
                }
                return waitForReaderView(owner, "native OPDS scroll view") { view ->
                    val scroll = view as? ScrollView ?: return@waitForReaderView null
                    val list = scroll.getChildAt(0) as? ViewGroup ?: return@waitForReaderView null
                    scroll.takeIf { it.height > 0 && (0 until list.childCount).any { index ->
                        (list.getChildAt(index) as? Button)?.text?.let(rowName::matches) == true
                    } }
                }
            }

            fun visibleRows(scroll: ScrollView): Map<String, Int> {
                val rows = linkedMapOf<String, Int>()
                runOnMainSync {
                    val list = scroll.getChildAt(0) as ViewGroup
                    val viewport = Rect()
                    check(scroll.getGlobalVisibleRect(viewport))
                    for (index in 0 until list.childCount) {
                        val button = list.getChildAt(index) as? Button ?: continue
                        val label = button.text.toString()
                        val bounds = Rect()
                        if (rowName.matches(label) && button.getGlobalVisibleRect(bounds) &&
                            viewport.top < bounds.top && bounds.bottom < viewport.bottom) rows[label] = bounds.top
                    }
                }
                return rows
            }

            val scroll = catalogScroll(original)
            val initial = visibleRows(scroll)
            runOnMainSync { scroll.scrollTo(0, scroll.height) }
            waitForIdleSync()
            val before = visibleRows(scroll)
            check(before.size >= 3 && initial.keys.first() !in before) { "The native OPDS list did not scroll: $before" }
            val refreshLabel = owner.getString(R.string.refresh)
            val refresh = waitForReaderView(owner, refreshLabel) { view ->
                view.takeIf {
                    it.isEnabled && it.isClickable && ((it as? TextView)?.text?.toString() == refreshLabel ||
                        it.contentDescription?.toString() == refreshLabel)
                }
            }
            runOnMainSync { check(refresh.performClick()) }
            val refreshed = catalogScroll(updated)
            waitForIdleSync()
            val after = visibleRows(refreshed)
            check(before.keys == after.keys && before.all { (name, top) -> kotlin.math.abs(top - after.getValue(name)) <= 2 }) {
                "Refreshing nine inserted same-title OPDS entries moved the visible books: before=$before, after=$after"
            }
            return "PASS: OPDS refresh inserted nine same-title entries and retained visible book positions $after"
        } finally {
            activity?.let { owner -> runOnMainSync { owner.finish() } }
            waitForIdleSync()
            CatalogStore(targetContext).remove(address)
            val edit = settings.edit()
            if (previousDownloads == null) edit.remove(downloads) else edit.putBoolean(downloads, previousDownloads)
            edit.commit()
        }
    }

    private fun verifyCatalogReturnFocus(address: String): String {
        val sources = targetContext.getSharedPreferences("book_sources", Context.MODE_PRIVATE)
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val downloads = "source_show_downloads"
        val resume = ShelfDisplaySettings.RESUME_KEY
        val previousDownloads = settings.all[downloads] as? Boolean
        val previousResume = settings.all[resume] as? Boolean
        val parent = "Focus Catalog Parent"
        val subscriptionLabel = "Focus Catalog Subscription"
        val actionLabel = "Browse"
        val chosen = 17
        check(sources.edit().putString(address, subscriptionLabel).commit())
        check(settings.edit().putBoolean(downloads, false).putBoolean(resume, false).commit())
        var activity: Activity? = null
        try {
            val owner = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            activity = owner
            setInTouchMode(false)
            clickMultilingualControl(owner, R.string.sources)
            fun waitForTitle(title: String) = waitForReaderView(owner, title) { view ->
                (view as? TextView)?.takeIf { !it.isClickable && it.text.toString() == title }
            }
            fun sourceButton(label: String, occurrence: Int = 0) = waitForReaderView(owner, "$label #$occurrence") { view ->
                val list = (view as? ScrollView)?.getChildAt(0) as? ViewGroup ?: return@waitForReaderView null
                (0 until list.childCount).mapNotNull { index -> list.getChildAt(index) as? Button }
                    .filter { it.text.toString() == label }.getOrNull(occurrence)
            }
            fun subscriptionButton() = waitForReaderView(owner, subscriptionLabel) { view ->
                (view as? Button)?.takeIf { it.text.toString() == subscriptionLabel }
            }
            fun focus(view: Button): Int {
                var top = 0
                runOnMainSync {
                    check(!view.isInTouchMode && view.requestFocus() && view.isFocused) { "Could not focus ${view.text}" }
                    val bounds = Rect()
                    check(view.getGlobalVisibleRect(bounds)) { "Focused source button is not visible" }
                    top = bounds.top
                }
                return top
            }
            fun openFocused() = sendKeyDownUpSync(KeyEvent.KEYCODE_DPAD_CENTER)
            fun assertFocused(button: Button, context: String): Int {
                repeat(30) {
                    var position: Int? = null
                    runOnMainSync {
                        val bounds = Rect()
                        if (owner.window.decorView.findFocus() === button && button.getGlobalVisibleRect(bounds)) {
                            position = bounds.top
                        }
                    }
                    position?.let { return it }
                    SystemClock.sleep(100)
                }
                error("OPDS source control focus was not restored: $context")
            }
            focus(subscriptionButton())
            openFocused()
            waitForTitle(parent)
            val before = focus(sourceButton(actionLabel, chosen))
            for (systemBack in listOf(false, true)) {
                openFocused()
                waitForTitle("Focus Child $chosen")
                if (systemBack) sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                else clickMultilingualControl(owner, R.string.back)
                waitForTitle(parent)
                val returned = sourceButton(actionLabel, chosen)
                val after = assertFocused(returned, if (systemBack) "system Back" else "toolbar Back")
                check(kotlin.math.abs(before - after) <= 2) { "Returning moved the original control from $before to $after" }
                check(returned.contentDescription?.toString() == "Shared Volume · Browse")
                check(sourceButton(actionLabel, chosen - 1).contentDescription?.toString() == "Focus Volume 16 · Browse")
            }
            val nextLabel = owner.getString(R.string.next_page)
            val next = sourceButton(nextLabel)
            focus(next)
            waitForIdleSync()
            val nextBefore = assertFocused(next, "before next-page activation")
            runOnMainSync { check(next.isFocused && next.performClick()) }
            waitForTitle("Focus Catalog Next")
            sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
            waitForTitle(parent)
            val nextY = assertFocused(sourceButton(nextLabel), "next-page Back")
            check(kotlin.math.abs(nextBefore - nextY) <= 2) { "Returning moved Next from $nextBefore to $nextY" }
            clickMultilingualControl(owner, R.string.back)
            val subscriptionY = assertFocused(subscriptionButton(), "subscription Back")
            return "PASS: OPDS native input focus restored entry $chosen at y=$before, next at y=$nextY, and subscription at y=$subscriptionY"
        } finally {
            activity?.let { owner -> runOnMainSync { owner.finish() } }
            setInTouchMode(true)
            waitForIdleSync()
            CatalogStore(targetContext).remove(address)
            settings.edit().apply {
                if (previousDownloads == null) remove(downloads) else putBoolean(downloads, previousDownloads)
                if (previousResume == null) remove(resume) else putBoolean(resume, previousResume)
            }.commit()
        }
    }

    private fun verifyPendingReaderBack(): String {
        val library = Library(targetContext)
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val resumeKey = ShelfDisplaySettings.RESUME_KEY
        val previousResume = settings.all[resumeKey] as? Boolean
        val previousShelf = settings.getString("last_reader_shelf", null)
        val books = mutableListOf<Book>()
        val marker = "Fresh reader body ${UUID.randomUUID()}"
        try {
            check(settings.edit().putBoolean(resumeKey, false).commit())
            for ((title, body) in listOf("Pending Home QA" to "Home reader body",
                "Pending Shelf QA" to "Shelf reader body", "Replacement QA" to marker)) {
                books.add(library.importBook("$title.txt", "$body\n\n$title".byteInputStream()))
            }
            val (home, shelf, replacement) = books
            library.setPosition(home.id, 0, reopened = true, readingPageCount = 2)
            val homeOpened = library.books().first { it.id == home.id }.opened
            val activity = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            val releaseWorker = CountDownLatch(1)
            try {
                fun card(book: Book) = waitForAccessibilityNode(book.title) {
                    it.isVisibleToUser && it.isClickable && it.contentDescription?.startsWith(book.title) == true
                }
                fun press(book: Book) = check(card(book).performAction(AccessibilityNodeInfo.ACTION_CLICK))
                fun back() {
                    sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                    waitForIdleSync()
                }
                val worker = MainActivity::class.java.getDeclaredField("worker").apply { isAccessible = true }
                    .get(activity) as ExecutorService
                val workerBlocked = CountDownLatch(1)
                worker.execute {
                    workerBlocked.countDown()
                    releaseWorker.await(45, TimeUnit.SECONDS)
                }
                check(workerBlocked.await(10, TimeUnit.SECONDS))

                press(home)
                back()
                card(home)
                clickMultilingualControl(activity, R.string.library)
                press(shelf)
                back()
                card(shelf)
                press(replacement)
                releaseWorker.countDown()

                waitForAccessibilityNode(marker) { it.text?.contains(marker) == true }
                check(library.books().first { it.id == home.id }.opened == homeOpened) { "Cancelled Home resume opened" }
                check(library.books().first { it.id == shelf.id }.opened == 0L) { "Cancelled shelf book opened" }
                back()
                card(shelf)
            } finally {
                releaseWorker.countDown()
                runOnMainSync { activity.finish() }
                waitForIdleSync()
            }
        } finally {
            val edit = settings.edit().putString("last_reader_shelf", previousShelf)
            if (previousResume == null) edit.remove(resumeKey) else edit.putBoolean(resumeKey, previousResume)
            edit.commit()
            for (book in books) {
                library.writableDatabase.delete("books", "id = ?", arrayOf(book.id))
                library.file(book).delete()
            }
            library.close()
        }
        return "PASS: Back cancelled pending Home and Library opens and the replacement opened from the same shelf"
    }

    private fun verifyHomeResumeCards() {
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val folios = targetContext.getSharedPreferences("measured_folios", Context.MODE_PRIVATE)
        val resumeKey = ShelfDisplaySettings.RESUME_KEY
        val previousResume = settings.all[resumeKey] as? Boolean
        val library = Library(targetContext)
        val books = mutableListOf<Book>()
        val titles = (1..4).map { "Home Resume Fixture $it" }
        val author = "SeaReader Test Library"
        try {
            check(settings.edit().putBoolean(resumeKey, false).commit())
            val marker = "TXT arrival at the south pier"
            val text = "A page of the harbor log.\n".repeat(70) + marker + "\n" +
                "Waiting for the tide.\n".repeat(65) + UUID.randomUUID()
            val txt = library.importBook("Harbor.txt", text.byteInputStream())
            books.add(txt)
            check(library.editBookDetails(txt.id, titles[0], author))
            library.setReadingLayout(txt.id, ReaderLayout.SINGLE)
            val offset = text.indexOf(marker)
            val txtPage = NativeDocument.open(library.file(txt), txt).use { doc ->
                val block = checkNotNull(doc.pageAtOffset(offset))
                check(block > 0 && doc.text(block)?.contains(marker) == true)
                check(library.applyCloudPosition(library.books().single { it.id == txt.id },
                    PageMark(block, "", offset), sha256OfCloudString("home-resume"), doc))
                block
            }
            // Neither the previous device's folio nor the new source block is a local screen page.
            check(folios.edit().putString(txt.id, "0,1,8").commit())
            SystemClock.sleep(5)
            for (title in titles) {
                val fixture = uniqueEpubFixture("harbor-notes.epub") { path, bytes ->
                    if (path.endsWith(".opf")) bytes.toString(Charsets.UTF_8).replace("Harbor Notes", title).toByteArray()
                    else bytes
                }
                val book = library.importBook("$title.epub", fixture.inputStream())
                books.add(book)
                if (title == titles[0]) {
                    check(book.author == author)
                    library.markFinished(book.id)
                    check(library.startReread(book.id))
                }
                // The resume card is tested at the same single-page location on phones and tablets.
                library.setReadingLayout(book.id, ReaderLayout.SINGLE)
                library.setPosition(book.id, 1, reopened = true, readingPageCount = 2)
                SystemClock.sleep(5)
            }
            val activity = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            try {
                val resume = activity.getString(R.string.continue_reading)
                fun isCard(node: AccessibilityNodeInfo, title: String): Boolean =
                    node.className == Button::class.java.name && node.isClickable && node.isVisibleToUser &&
                        node.contentDescription?.toString()?.let { it.startsWith(title) && it.endsWith(resume) } == true
                fun card(title: String): AccessibilityNodeInfo =
                    waitForAccessibilityNode(title) { isCard(it, title) }
                fun hasCard(title: String): Boolean = uiAutomation.rootInActiveWindow
                    ?.findAccessibilityNodeInfosByText(title).orEmpty().any { isCard(it, title) }
                fun clickExact(text: String) {
                    val control = waitForAccessibilityNode(text) {
                        it.isVisibleToUser && it.isClickable &&
                            (it.text?.toString().equals(text, ignoreCase = true) || it.contentDescription?.toString() == text)
                    }
                    check(control.performAction(AccessibilityNodeInfo.ACTION_CLICK))
                }

                val newest = card(titles[3])
                val strip = checkNotNull(generateSequence(newest.parent) { it.parent }
                    .firstOrNull { it.className == android.widget.HorizontalScrollView::class.java.name }) {
                    "Home does not provide a horizontal resume strip"
                }
                if (captureHomeResumeCards) {
                    val image = checkNotNull(uiAutomation.takeScreenshot())
                    File(targetContext.cacheDir, "home-multiple-resume.png").outputStream().use {
                        check(image.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it))
                    }
                    image.recycle()
                }
                if (!hasCard(titles[2])) {
                    check(strip.performAction(AccessibilityNodeInfo.ACTION_SCROLL_FORWARD))
                }
                card(titles[2])
                if (!hasCard(titles[1])) {
                    check(strip.refresh() && strip.performAction(AccessibilityNodeInfo.ACTION_SCROLL_FORWARD))
                }
                check(!hasCard(titles[0]))
                fun settledThirdCardBounds(): Rect {
                    var previous = Rect().also(card(titles[1])::getBoundsInScreen)
                    var unchanged = 0
                    repeat(30) {
                        SystemClock.sleep(100)
                        val current = Rect().also(card(titles[1])::getBoundsInScreen)
                        unchanged = if (current == previous) unchanged + 1 else 0
                        if (unchanged == 2) return current
                        previous = current
                    }
                    error("The third resume card did not settle after scrolling")
                }
                val before = settledThirdCardBounds()
                clickExact(activity.getString(R.string.library))
                clickExact(activity.getString(R.string.home))
                val after = settledThirdCardBounds()
                check(before.left == after.left) { "The resume strip lost its horizontal position: $before -> $after" }

                sendKeyDownUpSync(KeyEvent.KEYCODE_TAB)
                val keyboardCard = card(titles[1])
                check(keyboardCard.isFocused || keyboardCard.performAction(AccessibilityNodeInfo.ACTION_FOCUS))
                waitForAccessibilityNode(titles[1]) { isCard(it, titles[1]) && it.isFocused }
                sendKeyDownUpSync(KeyEvent.KEYCODE_ENTER)
                val page = activity.getString(R.string.page_of_count, "2", 2)
                waitForAccessibilityNode(page) { it.isClickable && it.contentDescription?.toString()?.contains(page) == true }
                sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                waitForAccessibilityNode(titles[1]) { isCard(it, titles[1]) && it.isFocused }

                fun openList() {
                    val title = activity.getString(R.string.all_in_progress)
                    clickExact(title)
                    waitForAccessibilityNode(title) { it.isVisibleToUser && !it.isClickable && it.text?.toString() == title }
                }
                fun row(format: String, progress: String? = null, reread: String? = null) =
                    titles[0] + "\n" + listOfNotNull(format, author, progress, reread).joinToString(" · ")
                fun revealCard(detail: String) {
                    // Returning from the list preserves the strip's viewport, even if the new first card is offscreen.
                    val match = waitForAccessibilityNode(titles[0]) {
                        it.isClickable && it.contentDescription?.toString()?.contains(detail) == true
                    }
                    if (!match.isVisibleToUser) {
                        match.performAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_SHOW_ON_SCREEN.id)
                    }
                    waitForAccessibilityNode(titles[0]) {
                        isCard(it, titles[0]) && it.contentDescription?.toString()?.contains(detail) == true
                    }
                }
                val rereading = activity.getString(R.string.rereading_rounds, 0)
                openList()
                chooseVisibleReaderOption(row("EPUB", page, rereading))
                waitForAccessibilityNode(page) { it.isClickable && it.contentDescription?.toString()?.contains(page) == true }
                waitForReaderView(activity, "second EPUB chapter from the all-in-progress list") { view ->
                    (view as? ReaderTextBlock)?.takeIf { it.sourceText.contains("Jon found the old tide ledger") }
                }
                sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                revealCard(rereading)
                openList()
                chooseVisibleReaderOption(row("TXT"))
                val txtProgress = waitForReaderView(activity, "synced TXT marker and newly measured page") { view ->
                    val block = view as? ReaderTextBlock ?: return@waitForReaderView null
                    if (!block.sourceText.contains(marker) || !block.getGlobalVisibleRect(Rect())) return@waitForReaderView null
                    val measured = folios.getString(txt.id, null)?.split(',') ?: return@waitForReaderView null
                    if (measured.size != 3 || measured[0] != offset.toString()) return@waitForReaderView null
                    activity.getString(R.string.page_of_count, measured[1], measured[2].toInt())
                }
                check(library.books().single { it.id == txt.id }.let { it.page == txtPage && it.sourceOffset == offset })
                sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                revealCard(txtProgress)
                openList()
                val measuredRow = row("TXT", txtProgress)
                waitForAccessibilityNode(titles[0]) { it.isVisibleToUser && it.isClickable && it.text?.toString() == measuredRow }
                clickExact(activity.getString(R.string.close))
                revealCard(txtProgress)
                sendStatus(1, Bundle().apply { putString("stream",
                    "\nHOME RESUME PASS EPUB 2/2 rereading, TXT $txtPage:$offset unknown → $txtProgress\n") })
            } finally {
                runOnMainSync { activity.finish() }
                waitForIdleSync()
            }
        } finally {
            val edit = settings.edit()
            if (previousResume == null) edit.remove(resumeKey) else edit.putBoolean(resumeKey, previousResume)
            edit.commit()
            val removeFolios = folios.edit()
            for (book in books) {
                removeFolios.remove(book.id)
                library.writableDatabase.delete("books", "id = ?", arrayOf(book.id))
                library.file(book).delete()
            }
            removeFolios.commit()
            library.close()
        }
    }

    private fun verifyResumeAccessibilityFocus() {
        val automation = getUiAutomation(android.app.UiAutomation.FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES)
        val manager = targetContext.getSystemService(android.view.accessibility.AccessibilityManager::class.java)
        check(manager.isTouchExplorationEnabled) { "Enable a screen reader with touch exploration before this test." }
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val resumeKey = ShelfDisplaySettings.RESUME_KEY
        val previousResume = settings.all[resumeKey] as? Boolean
        val title = "Resume Accessibility QA"
        val fixture = uniqueEpubFixture("harbor-notes.epub") { path, bytes ->
            if (path.endsWith(".opf")) bytes.toString(Charsets.UTF_8).replace("Harbor Notes", title).toByteArray()
            else bytes
        }
        val library = Library(targetContext)
        val book = library.importBook("$title.epub", fixture.inputStream())
        try {
            library.setPosition(book.id, 1, reopened = true, readingPageCount = 2)
            check(settings.edit().putBoolean(resumeKey, false).commit())
            val activity = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            try {
                fun node(label: String, predicate: (AccessibilityNodeInfo) -> Boolean): AccessibilityNodeInfo {
                    repeat(60) {
                        automation.rootInActiveWindow?.findAccessibilityNodeInfosByText(label)
                            ?.firstOrNull { it.refresh() && predicate(it) }?.let { return it }
                        SystemClock.sleep(100)
                    }
                    val focus = automation.rootInActiveWindow?.findFocus(AccessibilityNodeInfo.FOCUS_ACCESSIBILITY)
                    error("Missing expected node for $label. Accessibility focus: ${focus?.contentDescription ?: focus?.text}")
                }
                fun isResumeCard(node: AccessibilityNodeInfo): Boolean =
                    node.className == Button::class.java.name && node.isClickable &&
                        node.contentDescription?.toString()?.contains(title) == true
                // Let TalkBack finish placing its initial focus as the activity opens.
                node(title, ::isResumeCard)
                automation.waitForIdle(500, 5_000)
                val card = node(title, ::isResumeCard)
                check(card.isAccessibilityFocused || card.performAction(AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS))
                check(node(title) { isResumeCard(it) && it.isAccessibilityFocused }
                    .performAction(AccessibilityNodeInfo.ACTION_CLICK))
                val page = activity.getString(R.string.page_of_count, "2", 2)
                node(page) { it.isClickable && it.contentDescription?.toString()?.contains(page) == true }
                check(node(activity.getString(R.string.back)) { it.isClickable }
                    .performAction(AccessibilityNodeInfo.ACTION_CLICK))
                node(title, ::isResumeCard)
                val restored = node(title) { isResumeCard(it) && it.isAccessibilityFocused }
                check(restored.performAction(AccessibilityNodeInfo.ACTION_CLICK))
                node(page) { it.isClickable && it.contentDescription?.toString()?.contains(page) == true }
                check(node(activity.getString(R.string.mark_finished)) { it.isClickable && it.isEnabled }
                    .performAction(AccessibilityNodeInfo.ACTION_CLICK))
                node(activity.getString(R.string.finished)) { !it.isEnabled }
                check(node(activity.getString(R.string.back)) { it.isClickable }
                    .performAction(AccessibilityNodeInfo.ACTION_CLICK))
                node(title) {
                    it.isClickable && it.isAccessibilityFocused && !isResumeCard(it) &&
                        it.contentDescription?.toString()?.startsWith(title) == true
                }
                check(automation.rootInActiveWindow?.findAccessibilityNodeInfosByText(title)
                    .orEmpty().none(::isResumeCard))
            } finally {
                runOnMainSync { activity.finish() }
                waitForIdleSync()
            }
        } finally {
            val edit = settings.edit()
            if (previousResume == null) edit.remove(resumeKey) else edit.putBoolean(resumeKey, previousResume)
            edit.commit()
            library.writableDatabase.delete("books", "id = ?", arrayOf(book.id))
            library.file(book).delete()
            library.close()
        }
    }

    private fun verifyShelfBatchActions(): String {
        val library = Library(targetContext)
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val resumeKey = ShelfDisplaySettings.RESUME_KEY
        val rowsKey = ShelfDisplaySettings.ROWS_KEY
        val sortKey = ShelfDisplaySettings.SORT_KEY
        val previousSort = settings.getString(sortKey, null)
        val previousResume = settings.all[resumeKey] as? Boolean
        val previousRows = settings.all[rowsKey] as? Boolean
        val readerShelfKey = "last_reader_shelf"
        val previousReaderShelf = settings.getString(readerShelfKey, null)
        val fixtures = mutableListOf<Book>()
        val runTag = UUID.randomUUID().toString().take(8)
        val existingName = "Batch QA Existing $runTag"
        val createdName = "Batch QA New $runTag"
        val shelfNames = setOf(existingName, createdName)
        val marker = "Native shelf batch reading marker."
        fun launch() = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        var activity: Activity? = null
        try {
            check(settings.edit().putBoolean(resumeKey, false).putBoolean(rowsKey, false)
                .putString(sortKey, LibrarySort.TITLE.name).commit())
            // Import and tap Beta before Alpha. Both shelves must follow the visible title order.
            for (suffix in listOf("Beta", "Alpha", "Gamma", "Delta")) {
                fixtures += library.importBook("Batch QA $suffix.txt", "$marker\n\n$suffix ${UUID.randomUUID()}".byteInputStream())
            }
            val (beta, alpha, gamma, delta) = fixtures
            val chosen = setOf(alpha.id, beta.id)
            val all = fixtures.map(Book::id).toSet()
            val existingId = library.saveCollection(existingName)
            library.updateCollectionMembers(existingId, setOf(gamma.id), emptySet())
            library.setFavorite(delta.id, true)

            var owner = launch()
            activity = owner
            fun label(resource: String, baselineFallback: String? = null): String {
                val id = owner.resources.getIdentifier(resource, "string", targetContext.packageName)
                return if (id != 0) owner.getString(id) else checkNotNull(baselineFallback) { resource }
            }
            fun card(book: Book, choosing: Boolean, checked: Boolean = false) = waitForAccessibilityNode(book.title) {
                it.isVisibleToUser && it.isClickable && it.contentDescription?.startsWith(book.title) == true &&
                    it.isCheckable == choosing && it.isChecked == checked
            }
            fun selectBook(book: Book) {
                check(card(book, choosing = true).performAction(AccessibilityNodeInfo.ACTION_CLICK))
                card(book, choosing = true, checked = true)
            }
            fun selectBooks() {
                clickMultilingualControl(owner, R.string.display)
                chooseVisibleReaderOption(label("shelf_select_books", "Select Books"))
            }
            fun count(expected: Int) {
                val id = owner.resources.getIdentifier("shelf_selected_count", "plurals", targetContext.packageName)
                val text = owner.resources.getQuantityString(id, expected, expected)
                waitForAccessibilityNode(text) { it.isVisibleToUser && it.text?.toString() == text }
            }
            fun organize(option: String) {
                clickAccessibilityNode(label("shelf_organize_selection"))
                chooseVisibleReaderOption(option)
                waitForIdleSync()
            }
            fun membership(store: Library, name: String) = store.collections().single { it.name == name }.bookIDs
            fun requireOrder(name: String, vararg expected: Book) {
                val shelf = library.collections().single { it.name == name }
                val order = library.shelfOrder()[ShelfOrder.collection(shelf.id)].orEmpty()
                check(shelf.bookIDs == expected.map(Book::id).toSet() && order == expected.map(Book::id)) {
                    "Unexpected members or manual order for $name: ${shelf.bookIDs}, $order"
                }
            }
            fun visibleOrder(vararg expected: Book) {
                waitForIdleSync()
                val tops = expected.map { book ->
                    Rect().also(card(book, choosing = false)::getBoundsInScreen).top
                }
                check(tops.zipWithNext().all { (first, second) -> first < second }) {
                    "Expected ${expected.map(Book::title)} from top to bottom, got $tops"
                }
            }
            fun favorites(store: Library) = store.books().filter { it.id in all && it.favorite }.map(Book::id).toSet()
            fun chooseShelf(name: String, current: String? = null) {
                if (owner.resources.configuration.screenWidthDp < 720) {
                    if (current == null) clickMultilingualControl(owner, R.string.shelf_picker)
                    else clickAccessibilityNode(current)
                    chooseVisibleReaderOption(name)
                } else clickAccessibilityNode(name)
            }
            clickMultilingualControl(owner, R.string.library)
            card(alpha, choosing = false)
            selectBooks()
            count(0)
            selectBook(beta)
            count(1)
            clickMultilingualControl(owner, R.string.display)
            chooseVisibleReaderOption(owner.getString(R.string.library_switch_to_list))
            card(beta, choosing = true, checked = true)
            count(1)
            selectBook(alpha)
            count(2)
            organize(owner.getString(R.string.favorite_add))
            check(favorites(library) == chosen + delta.id)
            organize(owner.getString(R.string.favorite_remove))
            check(favorites(library) == setOf(delta.id))
            organize(label("shelf_add_selection"))
            chooseVisibleReaderOption(existingName)
            waitForIdleSync()
            requireOrder(existingName, gamma, alpha, beta)

            organize(label("shelf_create_with_selection"))
            val edit = checkNotNull(editableAccessibilityNode(uiAutomation.rootInActiveWindow))
            fun nameDraft(name: String) {
                check(edit.refresh() && edit.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                    putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, name)
                }))
                clickAccessibilityNode(owner.getString(R.string.save))
                waitForIdleSync()
            }
            nameDraft(existingName)
            val duplicate = owner.getString(R.string.shelf_duplicate_name)
            waitForAccessibilityNode(duplicate) { it.isVisibleToUser && it.text?.toString() == duplicate }
            check(library.collections().count { it.name in shelfNames } == 1)
            nameDraft(createdName)
            requireOrder(createdName, alpha, beta)
            count(2)

            chooseShelf(existingName)
            visibleOrder(alpha, beta, gamma)
            clickMultilingualControl(owner, R.string.display)
            chooseVisibleReaderOption(owner.getString(R.string.library_sort_summary, owner.getString(R.string.sort_title)))
            chooseVisibleReaderOption(owner.getString(R.string.sort_manual))
            visibleOrder(gamma, alpha, beta)
            selectBooks()
            selectBook(gamma)
            organize(label("shelf_remove_selection"))
            count(0)
            requireOrder(existingName, alpha, beta)
            chooseShelf(owner.getString(R.string.shelf_all), current = existingName)
            selectBooks()
            selectBook(gamma)
            organize(label("shelf_add_selection"))
            chooseVisibleReaderOption(existingName)
            waitForIdleSync()
            requireOrder(existingName, alpha, beta, gamma)
            chooseShelf(existingName)
            visibleOrder(alpha, beta, gamma)

            runOnMainSync { owner.finish() }
            waitForIdleSync()
            owner = launch()
            activity = owner
            clickMultilingualControl(owner, R.string.library)
            chooseShelf(existingName)
            check(settings.getString(sortKey, null) == LibrarySort.MANUAL.name)
            visibleOrder(alpha, beta, gamma)
            selectBooks()
            selectBook(beta)
            organize(label("shelf_remove_selection"))
            count(0)
            requireOrder(existingName, alpha, gamma)
            sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
            clickAccessibilityNode(owner.getString(R.string.shelf_book_actions, alpha.title))
            val details = owner.getString(R.string.edit_book_details)
            waitForAccessibilityNode(details) { it.isVisibleToUser && it.text?.toString() == details }
            sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
            check(card(alpha, choosing = false).performAction(AccessibilityNodeInfo.ACTION_CLICK))
            multilingualText(owner, marker)
            sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
            card(gamma, choosing = false)

            runOnMainSync { owner.finish() }
            waitForIdleSync()
            owner = launch()
            activity = owner
            clickMultilingualControl(owner, R.string.library)
            chooseShelf(createdName)
            visibleOrder(alpha, beta)
            Library(targetContext).use { reopened ->
                check(membership(reopened, existingName) == setOf(alpha.id, gamma.id))
                check(membership(reopened, createdName) == chosen)
                check(favorites(reopened) == setOf(delta.id))
                check(reopened.books().map(Book::id).toSet().containsAll(all))
            }
            return "PASS: checked grid/list cards and exact reopened IDs " +
                "existing=${alpha.id},${gamma.id} new=${alpha.id},${beta.id} favorite=${delta.id}\n" +
                "COLLECTION ORDER PASS tapped=BA displayed=AB append=GAB removed=AB readded=ABG reopened=ABG new=AB"
        } finally {
            activity?.let { runOnMainSync { it.finish() } }
            waitForIdleSync()
            settings.edit().apply {
                putString(readerShelfKey, previousReaderShelf)
                putString(sortKey, previousSort)
                if (previousResume == null) remove(resumeKey) else putBoolean(resumeKey, previousResume)
                if (previousRows == null) remove(rowsKey) else putBoolean(rowsKey, previousRows)
            }.commit()
            library.collections().filter { it.name in shelfNames }.forEach { library.removeCollection(it.id) }
            fixtures.forEach { book ->
                library.writableDatabase.delete("books", "id = ?", arrayOf(book.id))
                library.file(book).delete()
            }
            library.close()
        }
    }

    private fun waitForAccessibilityNode(label: String, automation: android.app.UiAutomation = uiAutomation,
                                         predicate: (AccessibilityNodeInfo) -> Boolean): AccessibilityNodeInfo {
        repeat(60) {
            automation.rootInActiveWindow?.findAccessibilityNodeInfosByText(label)
                ?.firstOrNull { it.refresh() && predicate(it) }?.let { return it }
            SystemClock.sleep(100)
        }
        val matching = automation.rootInActiveWindow?.findAccessibilityNodeInfosByText(label)
            ?.joinToString { "${it.text}/${it.contentDescription}: ${it.actionList}" }
        error("Reader accessibility node missing: $label ($matching)")
    }

    private fun editableAccessibilityNode(node: AccessibilityNodeInfo?): AccessibilityNodeInfo? {
        if (node == null || node.isEditable) return node
        for (index in 0 until node.childCount) {
            editableAccessibilityNode(node.getChild(index))?.let { return it }
        }
        return null
    }

    private fun verifyFixedPanInReader() {
        val fixture = context.assets.open("harbor-notes.pdf").use { it.readBytes() } +
            "\n% ${UUID.randomUUID()}\n".toByteArray()
        withResumedTestBook("Fixed Pan QA.pdf", fixture, "OFF") { activity ->
            applyAccessibleReaderZoom(activity)
            val pageLabel = activity.getString(R.string.physical_page, 1)
            val right = panAccessibleOriginalPage(pageLabel, AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_RIGHT)
            val left = panAccessibleOriginalPage(pageLabel, AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_LEFT)
            check(right.first > left.first && right.second == left.second)
            val down = panAccessibleOriginalPage(pageLabel, AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_DOWN)
            val up = panAccessibleOriginalPage(pageLabel, AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_UP)
            check(down.second > up.second && down.first == up.first)
            waitForAccessibilityNode(activity.getString(R.string.zoom_value, "230%")) { it.isClickable }
            verifyAccessibleReaderBrightness(activity)
        }
    }

    private fun clickAccessibilityNode(label: String) {
        check(waitForAccessibilityNode(label) { it.isClickable }.performAction(AccessibilityNodeInfo.ACTION_CLICK))
    }

    private fun exerciseOriginalsPanel(storage: Context, library: Library, api: CloudApiClient,
                                       blockedTitle: String, allowedTitle: String) {
        fun settings(command: String): String = android.os.ParcelFileDescriptor.AutoCloseInputStream(
            uiAutomation.executeShellCommand("settings $command")
        ).bufferedReader().use { it.readText().trim() }
        val previousScale = settings("get system font_scale").toFloatOrNull()
        settings("put system font_scale 2.0")
        try {
            val activity = startActivitySync(Intent(targetContext, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            val panel = CloudAccountPanel(activity, library, api, storage) {}
            try {
                check(activity.resources.configuration.fontScale == 2f) { "The original transfer dialog needs 200% system text" }
                runOnMainSync(panel::show)
                clickAccessibilityNode(activity.getString(R.string.cloud_originals))
                val blocked = activity.getString(R.string.cloud_original_other_account, blockedTitle)
                val allowed = activity.getString(R.string.cloud_upload_title, allowedTitle)
                val blockedRow = waitForAccessibilityNode(blocked) { it.isVisibleToUser && it.text?.toString() == blocked }
                check(!blockedRow.performAction(AccessibilityNodeInfo.ACTION_CLICK))
                var allowedRow: AccessibilityNodeInfo? = waitForAccessibilityNode(allowed) {
                    it.isVisibleToUser && it.text?.toString() == allowed
                }
                while (allowedRow != null && !allowedRow.isClickable) allowedRow = allowedRow.parent
                check(allowedRow?.performAction(AccessibilityNodeInfo.ACTION_CLICK) == true)
                val confirmation = activity.getString(R.string.cloud_upload_confirmation, allowedTitle)
                waitForAccessibilityNode(confirmation) { it.isVisibleToUser && it.text?.toString() == confirmation }
                clickAccessibilityNode(activity.getString(R.string.cancel))
            } finally {
                runOnMainSync { panel.close(); activity.finish() }
                waitForIdleSync()
            }
        } finally {
            if (previousScale == null) settings("delete system font_scale")
            else settings("put system font_scale $previousScale")
        }
    }

    private var transferHostLibrary: Library? = null

    private fun withTransferShelf(library: Library, test: (MainActivity) -> Unit) {
        val activity = startActivitySync(Intent(targetContext, MainActivity::class.java)
            .setAction("test.transfer.SHELF").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
        try {
            runOnMainSync {
                // Swap only this Activity's library. Never replace the application singleton.
                val field = MainActivity::class.java.getDeclaredField("library").apply { isAccessible = true }
                val hostLibrary = field.get(activity) as Library
                check(hostLibrary !== library)
                check(transferHostLibrary == null || transferHostLibrary === hostLibrary) {
                    "Recreating a transfer host opened another default database helper"
                }
                transferHostLibrary = hostLibrary
                field.set(activity, library)
                activity.refreshTransferredBooks()
            }
            waitForIdleSync()
            test(activity)
        } finally {
            runOnMainSync { activity.finish() }
            waitForIdleSync()
        }
    }

    private fun verifyCloudShelfProgress(): String {
        val folios = targetContext.getSharedPreferences("measured_folios", Context.MODE_PRIVATE)
        val account = sha256OfCloudString("cloud-shelf-reader")
        fun exercise(filename: String, bytes: ByteArray, anchor: CloudReadingAnchor, fixed: Boolean = false) {
            val name = "cloud-shelf-${UUID.randomUUID()}"
            val directory = File(targetContext.cacheDir, name)
            try {
                Library(targetContext, name, directory).use { library ->
                    val book = library.importBook(filename, bytes.inputStream())
                    NativeDocument.open(library.file(book), book).use { doc ->
                        val mark = checkNotNull(anchor.resolve(doc))
                        if (anchor is CloudReadingAnchor.Txt) {
                            check(doc.pageCount == 1 && doc.text(0)?.indexOf("T000050") == 400)
                            check(mark.page == 0 && mark.sourceOffset == 400)
                        } else check(mark.page == 1 && mark.sourceOffset == null)
                        library.setPosition(book.id, 0, reopened = true, readingPageCount = doc.pageCount.takeUnless { fixed })
                        check(library.applyCloudPosition(library.books().single(), mark, account, doc))
                        val synced = library.books().single()
                        check(synced.page == mark.page && synced.sourceOffset == mark.sourceOffset &&
                            synced.readingPageCount == (if (fixed) 2 else null)) { "$filename: $synced" }
                    }
                    val previous = folios.getString(book.id, null)
                    try {
                        if (book.format == "TXT") check(folios.edit().putString(book.id, "0,1,8").commit())
                        withTransferShelf(library) { activity ->
                            fun checkCard(page: Pair<Int, Int>?) {
                                val caption = page?.let { activity.getString(R.string.page_of_count, it.first.toString(), it.second) }
                                val expected = listOfNotNull(book.title, book.format, caption, activity.getString(R.string.continue_reading))
                                val card = expectResumeCard(activity, book.title, opened = true)
                                val labels = mutableListOf<String>()
                                val bars = mutableListOf<Pair<Int, Int>>()
                                var description = ""
                                runOnMainSync {
                                    description = card.contentDescription.toString()
                                    fun collect(view: View) {
                                        when (view) {
                                            is TextView -> labels.add(view.text.toString())
                                            is android.widget.ProgressBar -> bars.add(view.progress to view.max)
                                            is ViewGroup -> for (i in 0 until view.childCount) collect(view.getChildAt(i))
                                        }
                                    }
                                    collect(card)
                                }
                                check(description == expected.joinToString("，") && labels == expected && bars == listOfNotNull(page)) {
                                    "$filename expected $expected, found $description, $labels, $bars"
                                }
                            }
                            checkCard(if (fixed) 2 to 2 else null)
                            if (book.format == "TXT") {
                                check(folios.edit().putString(book.id, "400,5,8").commit())
                                runOnMainSync { activity.refreshTransferredBooks() }
                                checkCard(5 to 8)
                            }
                        }
                    } finally {
                        if (book.format == "TXT") check(folios.edit().putString(book.id, previous).commit())
                    }
                }
            } finally {
                targetContext.deleteDatabase(name)
                directory.deleteRecursively()
            }
        }
        val text = (0 until 100).joinToString("\n") { "T${it.toString().padStart(6, '0')}" }
        exercise("Cloud shelf.txt", text.toByteArray(), CloudReadingAnchor.Txt(400, "utf-8"))
        val second = CloudReadingAnchor.Chapter(1, 0, null)
        exercise("Chapters.epub", uniqueEpubFixture("harbor-notes.epub"), second)
        exercise("Sheets.epub", uniqueEpubFixture("mobile-fixed-epub.epub"), second, fixed = true)
        return "PASS: cloud shelf hides unmeasured TXT and EPUB pages, preserves matched folios and fixed sheets"
    }

    private fun verifyLegacyPagedLine(library: Library, book: Book, line: String) {
        withTransferShelf(library) { activity ->
            val card = expectResumeCard(activity, book.title, opened = true)
            runOnMainSync { check(card.performClick()) }
            waitForReaderView(activity, "restored TXT line $line in single-page layout") { view ->
                (view as? ReaderTextBlock)?.takeIf { it.isShown && it.sourceText.contains(line) }
            }
            sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
            expectResumeCard(activity, book.title, opened = true)
        }
    }

    private fun withContinuousReader(library: Library, book: Book, verify: (ListView, () -> Unit) -> Unit) =
        withTransferShelf(library) { activity ->
            val card = expectResumeCard(activity, book.title, opened = true)
            runOnMainSync { check(card.performClick()) }
            val list = waitForReaderView(activity, "${book.format} continuous text") { view ->
                (view as? ListView)?.takeIf { activity.hasWindowFocus() && it.getChildAt(0) is ReaderTextBlock }
            }
            verify(list) { sendReaderBookmarkShortcut(activity) }
            sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
            expectResumeCard(activity, book.title, opened = true)
        }

    private fun expectResumeCard(activity: Activity, title: String, opened: Boolean): View {
        val action = activity.getString(if (opened) R.string.continue_reading else R.string.start_reading)
        return waitForReaderView(activity, "$title · $action") { view ->
            val label = view.contentDescription?.toString().orEmpty()
            view.takeIf { activity.hasWindowFocus() && it.isClickable &&
                label.startsWith("$title，") && label.endsWith("，$action") }
        }
    }

    private fun expectTransferredArrival(activity: Activity, book: Book) {
        val badge = activity.getString(R.string.added_today)
        val label = activity.getString(R.string.arrival_book_description, book.title, book.format, badge)
        val list = waitForReaderView(activity, "populated shelf after transfer") { view ->
            (view as? ListView)?.takeIf { activity.hasWindowFocus() && it.count > it.headerViewsCount }
        }
        // Scroll the existing shelf past the overview on small screens. Do not rebuild it.
        runOnMainSync { list.setSelection(list.headerViewsCount) }
        waitForReaderView(activity, label) { view ->
            if (!view.isClickable || view.contentDescription?.toString() != label) return@waitForReaderView null
            val matches = arrayListOf<View>()
            view.findViewsWithText(matches, badge, View.FIND_VIEWS_WITH_TEXT)
            matches.firstOrNull { it is TextView && it.text == badge && it.isShown && it.getGlobalVisibleRect(Rect()) }
        }
    }

    private fun exerciseSingleOriginalTransfer(storage: Context, library: Library, api: CloudApiClient,
                                               title: String, scenario: CloudTransferCase) = withTransferShelf(library) { activity ->
        val download = scenario != CloudTransferCase.UPLOAD
        val failed = scenario == CloudTransferCase.DOWNLOAD_PROGRESS_FAILURE
        var refreshed = false
        val panel = CloudAccountPanel(activity, library, api, storage) {
            refreshed = true
            activity.refreshTransferredBooks()
        }
        try {
            runOnMainSync(panel::show)
            clickAccessibilityNode(activity.getString(R.string.cloud_originals))
            val label = activity.getString(if (download) R.string.cloud_download_title else R.string.cloud_upload_title, title)
            var row: AccessibilityNodeInfo? = waitForAccessibilityNode(label) { it.isVisibleToUser && it.text?.toString() == label }
            while (row != null && !row.isClickable) row = row.parent
            check(row?.performAction(AccessibilityNodeInfo.ACTION_CLICK) == true)
            if (!download) {
                val confirmation = activity.getString(R.string.cloud_upload_confirmation, title)
                waitForAccessibilityNode(confirmation) { it.isVisibleToUser }
                clickAccessibilityNode(activity.getString(R.string.cloud_upload_original))
            }
            val result = if (failed) R.string.cloud_operation_failed else R.string.cloud_transfer_complete
            waitForAccessibilityNode(activity.getString(result)) { it.isVisibleToUser }
            runOnMainSync { check(refreshed == download) }
        } finally {
            runOnMainSync(panel::close)
        }
        if (download) {
            if (!failed) expectResumeCard(activity, title, opened = true)
            expectTransferredArrival(activity, library.books().single { it.title == title })
        }
    }

    private fun exerciseProgressReviewPanel(storage: Context, library: Library, api: CloudApiClient,
                                           useCandidate: Boolean, beforeChoice: () -> Unit) = withTransferShelf(library) { activity ->
        expectResumeCard(activity, "Reading choices", opened = !useCandidate)
        var refreshed = false
        val panel = CloudAccountPanel(activity, library, api, storage) {
            refreshed = true
            activity.refreshTransferredBooks()
        }
        try {
            runOnMainSync(panel::show)
            clickAccessibilityNode(activity.getString(R.string.cloud_conflicts))
            fun offset(value: Int) = activity.getString(R.string.cloud_text_offset, value)
            val label = "TXT · Reading choices"
            fun row(position: String) = activity.getString(R.string.cloud_conflict_for_device,
                label, "Other phone", position)
            val percent = java.text.NumberFormat.getPercentInstance(activity.resources.configuration.locales[0])
                .apply { maximumFractionDigits = 1 }.format(0.125)
            val candidate = if (useCandidate) offset(12) + " · " + percent else offset(15)
            if (useCandidate) {
                waitForAccessibilityNode(offset(6)) { it.isVisibleToUser && it.text?.toString() == row(offset(6)) }
            }
            var choice: AccessibilityNodeInfo? = waitForAccessibilityNode(candidate) {
                it.isVisibleToUser && it.text?.toString() == row(candidate)
            }
            while (choice != null && !choice.isClickable) choice = choice.parent
            check(choice?.performAction(AccessibilityNodeInfo.ACTION_CLICK) == true)
            val current = if (useCandidate) offset(9) else offset(12) + " · " + percent
            val positions = activity.getString(R.string.cloud_conflict_positions, current, "Other phone", candidate)
            val scope = activity.getString(R.string.cloud_conflict_scope, if (useCandidate) 2 else 1)
            val local = if (useCandidate) "" else activity.getString(R.string.cloud_local_position, offset(12)) + "\n\n"
            val detail = label + "\n\n" + local + positions + "\n\n" + scope
            waitForAccessibilityNode(candidate) { it.isVisibleToUser && it.text?.toString() == detail }
            beforeChoice()
            clickAccessibilityNode(activity.getString(if (useCandidate) R.string.cloud_use_candidate else R.string.cloud_keep_position))
            val done = activity.getString(R.string.cloud_sync_result, 1, if (useCandidate) 1 else 0, 0, 0, 0, 0)
            waitForAccessibilityNode(done) { it.isVisibleToUser && it.text?.toString() == done }
            runOnMainSync { check(refreshed == useCandidate) }
        } finally {
            runOnMainSync(panel::close)
        }
        expectResumeCard(activity, "Reading choices", opened = true)
    }

    private fun exerciseProgressLocations(storage: Context, library: Library, api: CloudApiClient,
                                          examples: List<CloudReviewExample>) = withTransferShelf(library) { activity ->
        fun location(anchor: CloudReadingAnchor) = when (anchor) {
            is CloudReadingAnchor.Chapter -> activity.getString(R.string.cloud_chapter_offset, anchor.chapter + 1, anchor.offset)
            is CloudReadingAnchor.Txt -> activity.getString(R.string.cloud_text_offset, anchor.offset)
            is CloudReadingAnchor.Pdf -> activity.getString(R.string.cloud_page_position, anchor.page)
        }
        val panel = CloudAccountPanel(activity, library, api, storage) {}
        try {
            runOnMainSync(panel::show)
            for ((index, example) in examples.withIndex()) {
                clickAccessibilityNode(activity.getString(R.string.cloud_conflicts))
                waitForAccessibilityNode("Other phone") { it.isVisibleToUser }
                val candidate = location(example.candidate)
                chooseVisibleReaderOption(activity.getString(R.string.cloud_conflict_for_device, example.label, "Other phone", candidate))
                val warning = example.local?.let { activity.getString(R.string.cloud_local_position, location(it)) }
                    ?: activity.getString(R.string.cloud_local_position_unavailable)
                val positions = activity.getString(R.string.cloud_conflict_positions, location(example.current), "Other phone", candidate)
                val message = listOf(example.label, warning, positions, activity.getString(R.string.cloud_conflict_scope, 1))
                    .joinToString("\n\n")
                waitForAccessibilityNode(candidate) { it.isVisibleToUser && it.text?.toString() == message }
                val action = if (index == examples.lastIndex) R.string.cloud_use_candidate else R.string.cancel
                clickAccessibilityNode(activity.getString(action))
            }
            val done = activity.getString(R.string.cloud_sync_result, 1, 1, examples.size - 1, 0, 0, 1)
            waitForAccessibilityNode(done) { it.isVisibleToUser && it.text?.toString() == done }
        } finally {
            runOnMainSync(panel::close)
        }
    }

    private fun exerciseBookmarkReviewPanel(storage: Context, library: Library, api: CloudApiClient,
                                           action: Int, cloudLabel: String) {
        val activity = startActivitySync(Intent(targetContext, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        val panel = CloudAccountPanel(activity, library, api, storage) {}
        try {
            runOnMainSync(panel::show)
            val conflicts = activity.getString(R.string.cloud_bookmark_conflicts)
            clickAccessibilityNode(conflicts)
            val title = library.books().single { it.title.startsWith("Cloud bookmark conflict QA") }.title
            val offset = if (action == R.string.cloud_bookmark_delete_remote) 17 else 7
            val label = activity.getString(R.string.cloud_bookmark_review_item, "TXT · $title",
                activity.getString(R.string.cloud_text_offset, offset))
            val item = waitForAccessibilityNode(title) { it.isVisibleToUser && it.text?.toString() == label }
            val bounds = Rect().apply { item.getBoundsInScreen(this) }
            check(bounds.height() > activity.resources.displayMetrics.density * 56) { "Long bookmark title is clipped: $bounds" }
            var row: AccessibilityNodeInfo? = item
            while (row != null && !row.isClickable) row = row.parent
            check(row?.performAction(AccessibilityNodeInfo.ACTION_CLICK) == true)
            val versions = activity.getString(R.string.cloud_bookmark_versions,
                activity.getString(R.string.cloud_bookmark_deleted), cloudLabel)
            waitForAccessibilityNode(cloudLabel) { it.isVisibleToUser && it.text?.toString() == label + "\n\n" + versions }
            clickAccessibilityNode(activity.getString(action))
            val local = action == R.string.cloud_bookmark_delete_remote
            val done = activity.getString(R.string.cloud_sync_result, if (local) 1 else 0,
                if (local) 0 else 1, 0, 0, 0, 0)
            try {
                waitForAccessibilityNode(done) { it.isVisibleToUser && it.text?.toString() == done }
            } catch (failure: IllegalStateException) {
                fun labels(node: AccessibilityNodeInfo?): Sequence<String> = sequence {
                    if (node == null) return@sequence
                    if (node.isVisibleToUser) node.text?.toString()?.takeIf { it.isNotBlank() }?.let { yield(it) }
                    for (index in 0 until node.childCount) yieldAll(labels(node.getChild(index)))
                }
                error("Expected '$done' after the native bookmark action. Visible: " +
                    labels(uiAutomation.rootInActiveWindow).take(24).toList().joinToString(" | "))
            }
        } finally {
            runOnMainSync { panel.close(); activity.finish() }
            waitForIdleSync()
        }
    }

    private fun verifyUpgradeAnnotations(seed: Boolean): String {
        Library(targetContext).use { library ->
            val books = library.books()
            check(books.map { it.format }.sorted() == listOf("EPUB", "TXT", "TXT"))
            for (book in books) {
                NativeDocument.open(library.file(book), book).use { document ->
                    val text = checkNotNull(document.text(0))
                    val start = text.indexOfFirst { !it.isWhitespace() }
                    check(start >= 0 && text.length >= start + 16)
                    val highlight = TextHighlight(0, start, start + 6, text.substring(start, start + 6))
                    val selection = TextHighlight(0, start + 8, start + 16, text.substring(start + 8, start + 16))
                    val note = "Upgrade annotation QA · ${book.title}"
                    if (seed) {
                        check(library.highlightEntries(book.id).isEmpty())
                        library.saveTextSelection(book.id, listOf(highlight), PdfMarkStyle.MINT)
                        library.saveTextSelectionNote(book.id, listOf(selection), note, style = null)
                    }
                    check(library.highlightEntries(book.id).size == 2)
                    val painted = checkNotNull(library.findTextSelection(book.id, listOf(highlight)))
                    check(painted.style == PdfMarkStyle.MINT && !painted.noteOnly && painted.note.isEmpty())
                    val unpainted = checkNotNull(library.findTextSelection(book.id, listOf(selection)))
                    check(unpainted.noteOnly && unpainted.note == note)
                }
            }
        }
        return if (seed) "ANDROID UPGRADE ANNOTATIONS SEEDED" else "ANDROID UPGRADE ANNOTATIONS RESTORED"
    }

    private fun verifyCloudUpgradeSession(seed: Boolean): String {
        val store = CloudSessionStore(targetContext)
        val identity = CloudIdentity("upgrade-account", "upgrade-device", "upgrade@example.test", null)
        val token = "d".repeat(64)
        if (seed) {
            check(store.load() == null)
            store.save(CloudSession(identity, token, System.currentTimeMillis() + TimeUnit.HOURS.toMillis(1)))
        }
        val saved = checkNotNull(store.load()) { "The upgraded installation lost the stored device session" }
        check(saved.identity == identity && saved.token == token)
        val activity = startActivitySync(Intent(targetContext, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        try {
            // The same instrumentation runs against both releases. Use the public UI rather
            // than calling an internal panel constructor that can differ between versions.
            clickAccessibilityNode(activity.getString(R.string.home))
            clickAccessibilityNode(activity.getString(R.string.settings))
            val account = waitForAccessibilityNode(activity.getString(R.string.cloud_sync)) { it.isVisibleToUser }
            check(generateSequence(account) { it.parent }.first { it.isClickable }
                .performAction(AccessibilityNodeInfo.ACTION_CLICK))
            waitForAccessibilityNode(identity.email) { it.isVisibleToUser }
            waitForAccessibilityNode(activity.getString(R.string.cloud_sync_now)) { it.isVisibleToUser && it.isEnabled }
        } finally {
            runOnMainSync(activity::finish)
            if (!seed) store.clear(saved)
        }
        return if (seed) "ANDROID CLOUD UPGRADE SESSION SEEDED" else "ANDROID CLOUD UPGRADE SESSION RESTORED"
    }

    private fun verifyCloudAccountRecovery(): String {
        val name = "cloud-recovery-${UUID.randomUUID()}"
        val directory = File(targetContext.cacheDir, name).apply { check(mkdir()) }
        val storage = object : ContextWrapper(targetContext) {
            override fun getNoBackupFilesDir(): File = directory
        }
        val saved = CloudSession(CloudIdentity("recovery-account", "recovery-device", "recovery@example.test", null),
            "b".repeat(64), System.currentTimeMillis() + 120_000)
        val credentials = CloudSessionStore(storage)
        val encrypted = File(directory, "seareader-cloud-session-v1")
        val journal = File(directory, "cloud-sync-${sha256OfCloudString(saved.identity.accountId)}.json")
        val damaged = """{"local":{},"pending":"not a list"}"""
        val requests = java.util.concurrent.atomic.AtomicInteger()
        val api = CloudApiClient(connect = { url ->
            requests.incrementAndGet()
            error("Unexpected request while restoring a saved session: ${url.path}")
        })
        val activity = startActivitySync(Intent(targetContext, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        try {
            credentials.save(saved)
            val originalCredential = encrypted.readBytes()
            journal.writeText(damaged)
            Library(storage, name, File(directory, "books")).use { library ->
                val panel = CloudAccountPanel(activity, library, api, storage) {}
                try {
                    val failure = activity.getString(R.string.cloud_sync_storage_failed)
                    val signIn = activity.getString(R.string.cloud_sign_in)
                    val syncNow = activity.getString(R.string.cloud_sync_now)
                    runOnMainSync(panel::show)
                    waitForAccessibilityNode(failure) { it.isVisibleToUser }
                    check(uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(saved.identity.email).orEmpty().isEmpty())
                    check(uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(syncNow).orEmpty().isEmpty())
                    clickAccessibilityNode(signIn)
                    waitForAccessibilityNode(failure) { it.isVisibleToUser }
                    check(journal.readText() == damaged)
                    check(encrypted.readBytes().contentEquals(originalCredential))

                    journal.writeText("""{"local":{},"pending":[]}""")
                    clickAccessibilityNode(signIn)
                    waitForAccessibilityNode(saved.identity.email) { it.isVisibleToUser }
                    waitForAccessibilityNode(syncNow) { it.isVisibleToUser && it.isEnabled }
                    check(credentials.load()?.token == saved.token && requests.get() == 0)

                    journal.writeText(damaged)
                    clickAccessibilityNode(syncNow)
                    waitForAccessibilityNode(failure) { it.isVisibleToUser }
                    waitForAccessibilityNode(syncNow) { it.isVisibleToUser && it.isEnabled }
                    check(journal.readText() == damaged && encrypted.readBytes().contentEquals(originalCredential))
                    check(requests.get() == 0)
                } finally {
                    runOnMainSync(panel::close)
                }
            }
        } finally {
            credentials.clear(saved)
            storage.deleteDatabase(name)
            directory.deleteRecursively()
            runOnMainSync(activity::finish)
            waitForIdleSync()
        }
        return "ANDROID CLOUD STORAGE RECOVERY PASS preserved journal and credentials; restored the same device without reopening WorkOS"
    }

    private fun verifyCloudOfflineSignOut(): String {
        val store = CloudSessionStore(targetContext)
        val previous = store.load()
        val fixture = CloudSession(
            CloudIdentity("offline-account", "offline-device", "offline@example.test", null),
            "a".repeat(64), System.currentTimeMillis() + 120_000,
        )
        val remoteStarted = CountDownLatch(1)
        val failRemote = CountDownLatch(1)
        var clearedBeforeRemote = false
        val offline = CloudApiClient(connect = { request ->
            check(request.path == "/api/v1/auth/logout")
            clearedBeforeRemote = store.load() == null
            remoteStarted.countDown()
            check(failRemote.await(10, TimeUnit.SECONDS))
            throw java.io.IOException("Cloud sign-out transport unavailable")
        })
        val activity = startActivitySync(Intent(targetContext, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        try {
            store.save(fixture)
            Library(targetContext).use { library ->
                val panel = CloudAccountPanel(activity, library, offline) {}
                try {
                    runOnMainSync(panel::show)
                    clickAccessibilityNode(activity.getString(R.string.cloud_sign_out))
                    check(remoteStarted.await(5, TimeUnit.SECONDS))
                    check(clearedBeforeRemote) { "Expected encrypted credentials to be cleared before remote sign-out" }
                    waitForAccessibilityNode(activity.getString(R.string.cloud_signed_out)) { it.isVisibleToUser }
                    waitForAccessibilityNode(activity.getString(R.string.cloud_sign_in)) { it.isEnabled && it.isClickable }
                    failRemote.countDown()
                    waitForAccessibilityNode(activity.getString(R.string.cloud_sign_out_unconfirmed)) { it.isVisibleToUser }
                    check(CloudSessionStore(targetContext).load() == null)
                } finally {
                    failRemote.countDown()
                    runOnMainSync(panel::close)
                }
            }
        } finally {
            store.clear(fixture)
            if (previous != null) store.save(previous)
            runOnMainSync(activity::finish)
        }
        return "Device sign-out preceded networking and persisted after network failure"
    }

    private fun verifyCloudDeviceRevocation(): String {
        val store = CloudSessionStore(targetContext)
        val previous = store.load()
        val session = CloudSession(CloudIdentity("device-account", "current-device", "devices@example.test", null),
            "c".repeat(64), System.currentTimeMillis() + 120_000)
        val remote = "macOS test peer"
        val revoked = java.util.concurrent.atomic.AtomicBoolean()
        val sessionEnded = java.util.concurrent.atomic.AtomicBoolean()
        val authorizationStarts = java.util.concurrent.atomic.AtomicInteger()
        val api = CloudApiClient(connect = { url -> object : javax.net.ssl.HttpsURLConnection(url) {
            private val reply by lazy {
                when (requestMethod to url.path) {
                    "GET" to "/api/v1/devices" -> {
                        val devices = JSONArray().put(JSONObject().put("id", "current-device")
                            .put("name", "Android QA").put("isCurrent", true).put("createdAt", 1).put("lastSeenAt", 2))
                        if (!revoked.get()) devices.put(JSONObject().put("id", "peer-device").put("name", remote)
                            .put("isCurrent", false).put("createdAt", 1).put("lastSeenAt", 2))
                        JSONObject().put("devices", devices)
                    }
                    "DELETE" to "/api/v1/devices/peer-device" -> {
                        check(revoked.compareAndSet(false, true))
                        JSONObject().put("ok", true)
                    }
                    "POST" to "/api/v1/auth/native/start" -> {
                        val flow = authorizationStarts.incrementAndGet().toString().padStart(43, 'a')
                        JSONObject().put("flowId", flow)
                            .put("browserUrl", "$SEA_READER_CLOUD_ORIGIN/auth/native?flow=$flow").put("expiresIn", 600)
                    }
                    else -> error("Unexpected device request: $requestMethod ${url.path}")
                }
            }
            override fun getResponseCode() = if (sessionEnded.get() && url.path == "/api/v1/devices") 401 else 200
            override fun getOutputStream() = java.io.ByteArrayOutputStream()
            override fun getContentType() = "application/json"
            override fun getInputStream() = reply.toString().byteInputStream()
            override fun getErrorStream() = """{"error":"unauthenticated"}""".byteInputStream()
            override fun connect() = Unit
            override fun disconnect() = Unit
            override fun usingProxy() = false
            override fun getCipherSuite() = "test"
            override fun getLocalCertificates(): Array<java.security.cert.Certificate>? = null
            override fun getServerCertificates(): Array<java.security.cert.Certificate>? = null
        } })
        val activity = startActivitySync(Intent(targetContext, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        try {
            store.save(session)
            Library(targetContext).use { library ->
                val rejectBrowser = java.util.concurrent.atomic.AtomicBoolean(true)
                val panel = CloudAccountPanel(activity, library, api, launchBrowser = { intent ->
                    if (rejectBrowser.getAndSet(false)) throw android.content.ActivityNotFoundException()
                    activity.startActivity(intent)
                }) {}
                try {
                    val devices = activity.getString(R.string.cloud_devices)
                    val revoke = activity.getString(R.string.cloud_revoke_device)
                    fun choosePeer() {
                        val node = waitForAccessibilityNode(remote) { it.isVisibleToUser && it.text?.toString() == remote }
                        check(generateSequence(node) { it.parent }.first { it.isClickable }
                            .performAction(AccessibilityNodeInfo.ACTION_CLICK))
                        waitForAccessibilityNode(activity.getString(R.string.cloud_revoke_device_confirmation, remote)) {
                            it.isVisibleToUser
                        }
                    }
                    runOnMainSync(panel::show)
                    clickAccessibilityNode(devices)
                    waitForAccessibilityNode(activity.getString(R.string.cloud_current_device, "Android QA")) { it.isVisibleToUser }
                    choosePeer()
                    clickAccessibilityNode(activity.getString(R.string.cancel))
                    check(!revoked.get() && store.load()?.token == session.token)
                    clickAccessibilityNode(devices)
                    choosePeer()
                    clickAccessibilityNode(revoke)
                    waitForAccessibilityNode(activity.getString(R.string.cloud_device_revoked)) { it.isVisibleToUser }
                    check(revoked.get() && store.load()?.token == session.token)
                    clickAccessibilityNode(devices)
                    waitForAccessibilityNode(activity.getString(R.string.cloud_current_device, "Android QA")) { it.isVisibleToUser }
                    check(uiAutomation.rootInActiveWindow.findAccessibilityNodeInfosByText(remote).isEmpty())
                    clickAccessibilityNode(activity.getString(R.string.close))
                    sessionEnded.set(true)
                    clickAccessibilityNode(devices)
                    waitForAccessibilityNode(activity.getString(R.string.cloud_sign_in)) { it.isVisibleToUser && it.isEnabled }
                    check(store.load() == null)
                    val filter = android.content.IntentFilter(Intent.ACTION_VIEW).apply {
                        addCategory(Intent.CATEGORY_BROWSABLE)
                        addDataScheme("https")
                        addDataAuthority(android.net.Uri.parse(SEA_READER_CLOUD_ORIGIN).host, null)
                        addDataPath("/auth/native", android.os.PatternMatcher.PATTERN_LITERAL)
                    }
                    val browser = addMonitor(filter, null, true)
                    try {
                        val signIn = activity.getString(R.string.cloud_sign_in)
                        val reopen = activity.getString(R.string.cloud_reopen_browser)
                        val cancel = activity.getString(R.string.cloud_cancel_sign_in)
                        clickAccessibilityNode(signIn)
                        val unavailable = activity.getString(R.string.cloud_browser_unavailable)
                        waitForAccessibilityNode(unavailable) { it.isVisibleToUser }
                        waitForAccessibilityNode(reopen) { it.isVisibleToUser }
                        waitForIdleSync()
                        check(browser.hits == 0 && authorizationStarts.get() == 1)
                        clickAccessibilityNode(reopen)
                        waitForIdleSync()
                        check(browser.hits == 1 && authorizationStarts.get() == 1)
                        check(uiAutomation.rootInActiveWindow.findAccessibilityNodeInfosByText(unavailable).isEmpty())
                        clickAccessibilityNode(reopen)
                        waitForIdleSync()
                        check(browser.hits == 2 && authorizationStarts.get() == 1)
                        clickAccessibilityNode(cancel)
                        waitForAccessibilityNode(signIn) { it.isVisibleToUser && it.isEnabled }
                        clickAccessibilityNode(signIn)
                        waitForAccessibilityNode(reopen) { it.isVisibleToUser }
                        waitForIdleSync()
                        check(browser.hits == 3 && authorizationStarts.get() == 2)
                        clickAccessibilityNode(cancel)
                        waitForAccessibilityNode(signIn) { it.isVisibleToUser && it.isEnabled }
                    } finally {
                        removeMonitor(browser)
                    }
                } finally {
                    runOnMainSync(panel::close)
                }
            }
        } finally {
            store.clear(session)
            if (previous != null) store.save(previous)
            runOnMainSync(activity::finish)
        }
        return "ANDROID CLOUD DEVICE REVOCATION PASS cancel preserved peer; confirmed DELETE removed peer; " +
            "401 cleared local session; browser reopened the same flow and cancel allowed a new flow"
    }

    private fun verifyLocalizedPreviewRecovery(): String {
        val preferences = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val checkpoint = targetContext.getSharedPreferences("download_preview_checkpoint", Context.MODE_PRIVATE)
        val originalLanguage = preferences.getString("app_language", null)
        val originalPreview = checkpoint.getString("preview", null)
        val originalLocales = if (Build.VERSION.SDK_INT >= 33)
            targetContext.getSystemService(android.app.LocaleManager::class.java).applicationLocales else null
        try {
            for ((language, title, message) in listOf(
                Triple("zh-Hans", "无法恢复预览", "该下载已不可用。"),
                Triple("en", "Could not restore the preview", "This download is no longer available."),
                Triple("ja", "プレビューを復元できませんでした", "このダウンロードは利用できなくなりました。")
            )) {
                if (Build.VERSION.SDK_INT >= 33) {
                    targetContext.getSystemService(android.app.LocaleManager::class.java).applicationLocales =
                        android.os.LocaleList.forLanguageTags(language)
                } else {
                    check(preferences.edit().putString("app_language", language).commit())
                }
                check(checkpoint.edit().putString("preview", """{"id":9223372036854775807}""").commit())
                val activity = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                try {
                    waitForAccessibilityNode(title) { it.isVisibleToUser && it.text?.toString() == title }
                    waitForAccessibilityNode(message) { it.isVisibleToUser && it.text?.toString() == message }
                    clickAccessibilityNode(activity.getString(R.string.ok))
                    waitForIdleSync()
                    runOnMainSync {
                        val tabs = arrayListOf<View>()
                        activity.findViewById<View>(android.R.id.content).findViewsWithText(
                            tabs, activity.getString(R.string.downloads), View.FIND_VIEWS_WITH_TEXT)
                        check(tabs.any { it.isShown && it.isClickable }) { "Downloads tab unavailable in $language" }
                    }
                    check(!checkpoint.contains("preview")) { "Removed preview checkpoint was retained in $language" }
                } finally {
                    runOnMainSync { activity.finish() }
                    waitForIdleSync()
                }
            }
        } finally {
            if (Build.VERSION.SDK_INT >= 33 && originalLocales != null) {
                targetContext.getSystemService(android.app.LocaleManager::class.java).applicationLocales = originalLocales
            }
            check(preferences.edit().putString("app_language", originalLanguage).commit())
            check(checkpoint.edit().putString("preview", originalPreview).commit())
        }
        return "PASS: missing download preview recovered in Simplified Chinese, English, and Japanese"
    }

    private fun verifyShelfActionsAccessibility(): String {
        val automation = getUiAutomation(android.app.UiAutomation.FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES)
        val manager = targetContext.getSystemService(android.view.accessibility.AccessibilityManager::class.java)
        check(manager.isTouchExplorationEnabled) { "TalkBack touch exploration is inactive" }
        val preferences = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val rowsKey = ShelfDisplaySettings.ROWS_KEY
        val savedRows = preferences.all[rowsKey] as? Boolean
        Library(targetContext).use { library ->
            val books = mutableListOf<Pair<String, String>>()
            try {
                for ((file, title) in listOf(
                    "ar-rtl.txt" to "سجل الميناء الطويل وملاحظات القراءة SeaReader",
                    "ja-vertical.epub" to "港の縦書き日誌と夜の灯についての長い読書記録"
                )) {
                    val book = context.assets.open("multilingual/$file").use { library.importBook(file, it) }
                    books.add(book.id to title)
                    check(library.editBookDetails(book.id, title, book.author))
                }
                check(preferences.edit().putBoolean(rowsKey, true).commit())
                val activity = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                try {
                    fun click(resource: Int) {
                        val label = activity.getString(resource)
                        check(waitForAccessibilityNode(label, automation) {
                            it.isClickable && (it.text?.toString() == label || it.contentDescription?.toString() == label)
                        }.performAction(AccessibilityNodeInfo.ACTION_CLICK))
                    }
                    click(R.string.library)
                    for ((id, title) in books) {
                        val label = activity.getString(R.string.shelf_book_actions, title)
                        fun focusAction() {
                            fun isAction(node: AccessibilityNodeInfo) = node.isVisibleToUser && node.isClickable &&
                                node.contentDescription?.toString() == label
                            val action = waitForAccessibilityNode(label, automation, ::isAction)
                            check(action.isAccessibilityFocused ||
                                action.performAction(AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS))
                            val focused = waitForAccessibilityNode(label, automation) {
                                isAction(it) && it.isAccessibilityFocused
                            }
                            check(focused.performAction(AccessibilityNodeInfo.ACTION_CLICK))
                            waitForAccessibilityNode(title, automation) { it.text?.toString() == title }
                        }
                        focusAction()
                        click(R.string.favorite_add)
                        check(library.books().filter { it.favorite }.map { it.id } == listOf(id))
                        focusAction()
                        click(R.string.favorite_remove)
                        check(library.books().none { it.favorite })
                    }
                } finally {
                    runOnMainSync { activity.finish() }
                    waitForIdleSync()
                }
            } finally {
                val edit = preferences.edit()
                if (savedRows == null) edit.remove(rowsKey) else edit.putBoolean(rowsKey, savedRows)
                edit.commit()
                for ((id, _) in books) {
                    library.books().firstOrNull { it.id == id }?.let { library.file(it).delete() }
                    library.writableDatabase.delete("books", "id = ?", arrayOf(id))
                }
            }
        }
        return "PASS: TalkBack focused and activated both shelf actions with matching favorite records"
    }

    private fun probeVerticalDockAccessibility(phase: String): String {
        check(Build.VERSION.SDK_INT >= 34) { "The vertical dock diagnostic needs Android 14 or later" }
        data class Leaf(val view: android.webkit.WebView, val bounds: Rect, val range: IntRange)
        fun report(values: JSONObject) {
            sendStatus(1, Bundle().apply { putString("stream", "\nVERTICAL_DOCK_AX_DIAGNOSTIC $values\n") })
        }
        fun readyLeaves(activity: Activity, previous: List<Leaf> = emptyList()): List<Leaf> =
            waitForReaderView(activity, "drawn vertical EPUB spread at its measured width") { view ->
                if (view !== activity.findViewById<View>(android.R.id.content)) return@waitForReaderView null
                val leaves = mutableListOf<Leaf>()
                fun collect(child: View) {
                    if (child is android.webkit.WebView && child.isShown && child.isAttachedToWindow) {
                        val source = child.url
                        val bounds = Rect()
                        if (source?.contains("/vertical-screen/") == true && child.getGlobalVisibleRect(bounds) &&
                            child.javaClass.getMethod("getReadyForPageTurn").invoke(child) == true) {
                            val range = child.javaClass.getMethod("getMeasuredSourceRange").invoke(child) as? IntRange
                            if (range != null) leaves.add(Leaf(child, bounds, range))
                        }
                    }
                    if (child is ViewGroup) for (index in 0 until child.childCount) collect(child.getChildAt(index))
                }
                collect(view)
                leaves.sortedBy { it.bounds.left }.takeIf { current -> current.size == 2 &&
                    current.zip(previous).all { (leaf, old) -> leaf.range != old.range && leaf.bounds.width() > old.bounds.width() } }
            }
        fun textNodes(node: AccessibilityNodeInfo?, local: Boolean): Int {
            if (node == null || !node.isVisibleToUser) return 0
            return (if (node.text.isNullOrBlank()) 0 else 1) +
                (0 until node.childCount).sumOf { textNodes(if (local) node.getChild(it, 0) else node.getChild(it), local) }
        }
        fun systemTextNodes(root: AccessibilityNodeInfo?, leaf: Leaf): Int? {
            if (root == null || !root.isVisibleToUser) return null
            if (root.className == "android.webkit.WebView") {
                val bounds = Rect().also(root::getBoundsInScreen)
                if (kotlin.math.abs(bounds.left - leaf.bounds.left) <= 2 &&
                    kotlin.math.abs(bounds.top - leaf.bounds.top) <= 2 &&
                    kotlin.math.abs(bounds.right - leaf.bounds.right) <= 4 &&
                    kotlin.math.abs(bounds.bottom - leaf.bounds.bottom) <= 6) {
                    return textNodes(root, local = false)
                }
            }
            return (0 until root.childCount).mapNotNull { systemTextNodes(root.getChild(it), leaf) }.maxOrNull()
        }

        fun documentState(leaf: Leaf, mark: Boolean): JSONArray {
            val result = java.util.concurrent.CompletableFuture<String>()
            runOnMainSync {
                leaf.view.evaluateJavascript("""
                    (() => {
                        if ($mark) window.seaReaderDockDiagnosticBody = document.body;
                        return [document.readyState, document.visibilityState, document.body.innerText.length,
                            document.body.innerText.includes("第二章の最初の行。"),
                            window.seaReaderDockDiagnosticBody === document.body,
                            [...document.querySelectorAll('[data-source]')].map(node =>
                                node.tagName === 'IMG' ? '\ufffc' : node.textContent).join('')];
                    })()
                """.trimIndent()) { result.complete(it) }
            }
            return JSONArray(result.get(5, TimeUnit.SECONDS))
        }

        fun systemAutomationConnected(automation: android.app.UiAutomation): Boolean {
            val state = android.os.ParcelFileDescriptor.AutoCloseInputStream(
                automation.executeShellCommand("dumpsys accessibility")
            ).bufferedReader().use { it.readText() }
            check("Bound services:" in state) { "Could not read system accessibility service state" }
            return "Ui Automation[eventTypes=" in state
        }

        val bytes = context.assets.open("multilingual/ja-vertical.epub").use { it.readBytes() }
        var checked = 0
        var emptySystem = 0
        var emptyLocal = 0
        var missingSystemHost = 0
        var missingLocalHost = 0
        var reusedDocuments = 0
        var previousReadable = 0
        var lostPreviouslyReadable = 0
        // An attach phase owns one instrumentation connection lifecycle. Repeated samples share a live service instead.
        val cycles = if (phase == "continuous") 6 else 1
        withResumedTestBook("ja-vertical.epub", bytes, "OFF", ReaderLayout.FACING) { activity ->
            val manager = activity.getSystemService(android.view.accessibility.AccessibilityManager::class.java)
            clickMultilingualControl(activity, R.string.reading_tools)
            readyLeaves(activity)
            clickMultilingualControl(activity, R.string.contents)
            chooseVisibleReaderOption("第二章 夜の灯")
            waitForReaderView(activity, "second chapter folio") { view ->
                (view as? TextView)?.takeIf {
                    it.text.contains("第二章 夜の灯") && it.text.contains("23")
                }
            }
            val document = MainActivity::class.java.getDeclaredField("document").apply { isAccessible = true }
            val source = checkNotNull((document.get(activity) as Epub).screenText)
            try {
                repeat(cycles) { cycle ->
                    if (cycle > 0) clickMultilingualControl(activity, R.string.contents)
                    val previous = readyLeaves(activity)
                    val previousStates = previous.map { documentState(it, mark = true) }
                    val before = previous.map { systemTextNodes(uiAutomation.rootInActiveWindow, it) }
                    val expectedService = phase == "continuous"
                    val connection = if (expectedService) uiAutomation else
                        checkNotNull(getUiAutomation(android.app.UiAutomation.FLAG_DONT_USE_ACCESSIBILITY))
                    val deadline = SystemClock.uptimeMillis() + 3_000
                    var serviceBeforeClose = systemAutomationConnected(connection)
                    while (serviceBeforeClose != expectedService && SystemClock.uptimeMillis() < deadline) {
                        SystemClock.sleep(50)
                        serviceBeforeClose = systemAutomationConnected(connection)
                    }
                    val appAccessibilityBeforeClose = manager.isEnabled
                    check(serviceBeforeClose == expectedService) {
                        "Unexpected system automation connection before $phase attach; app accessibility=$appAccessibilityBeforeClose"
                    }
                    clickMultilingualControl(activity, R.string.close_contents)
                    if (phase == "early") checkNotNull(getUiAutomation(0))
                    val current = readyLeaves(activity, previous)
                    if (phase == "late") checkNotNull(getUiAutomation(0))
                    // Sample the independent system tree before the first in-process connection.
                    val observations = listOf(0L, 350L, 500L).map { delay ->
                        SystemClock.sleep(delay)
                        val root = uiAutomation.rootInActiveWindow
                        current.map { systemTextNodes(root, it) }
                    }
                    for ((index, leaf) in current.withIndex()) {
                        val state = documentState(leaf, mark = false)
                        var localCount: Int? = null
                        var localChildren: Int? = null
                        // Direct app-process queries can affect later Chromium accessibility initialization.
                        // Leave them until the remote-only cycles and both leaves' remote samples are complete.
                        if (cycle == cycles - 1) runOnMainSync {
                            val provider = leaf.view.accessibilityNodeProvider
                            val host = provider?.createAccessibilityNodeInfo(android.view.accessibility.AccessibilityNodeProvider.HOST_VIEW_ID)
                            if (host != null) {
                                localChildren = host.childCount
                                host.setQueryFromAppProcessEnabled(leaf.view, true)
                                try {
                                    localCount = textNodes(host, local = true)
                                } finally {
                                    host.setQueryFromAppProcessEnabled(leaf.view, false)
                                }
                            }
                        }
                        val characters = state.getInt(2)
                        check(state.getString(0) == "complete" && state.getString(1) == "visible" &&
                            characters > previousStates[index].getInt(2) && (index != 1 || state.getBoolean(3)) &&
                            state.getString(5) == source.slice(leaf.range.first, leaf.range.last + 1)) {
                            "The measured document did not show the expanded original range for $phase at ${leaf.range}: $state"
                        }
                        val systemCounts = observations.map { it[index] }
                        val settledSystemCount = systemCounts.last()
                        checked++
                        if (settledSystemCount == null) missingSystemHost++
                        if (settledSystemCount == 0) emptySystem++
                        if (cycle == cycles - 1 && localCount == null) missingLocalHost++
                        if (cycle == cycles - 1 && localCount == 0) emptyLocal++
                        if ((before[index] ?: 0) > 0) {
                            previousReadable++
                            if ((settledSystemCount ?: 0) == 0) lostPreviouslyReadable++
                        }
                        if (state.getBoolean(4)) reusedDocuments++
                        report(JSONObject().put("event", "leaf").put("attach", phase)
                            .put("cycle", cycle)
                            .put("service_before_close", serviceBeforeClose)
                            .put("app_accessibility_before_close", appAccessibilityBeforeClose)
                            .put("old_range", previous[index].range.toString()).put("new_range", leaf.range.toString())
                            .put("same_webview", previous[index].view === leaf.view).put("same_document", state.getBoolean(4))
                            .put("system_text_nodes_before", before[index] ?: JSONObject.NULL)
                            .put("bounds", leaf.bounds.toShortString()).put("dom_characters", characters)
                            .put("system_text_nodes", JSONArray(systemCounts.map { it ?: JSONObject.NULL }))
                            .put("local_host_children", localChildren ?: JSONObject.NULL)
                            .put("local_text_nodes", localCount ?: JSONObject.NULL))
                    }
                }
            } finally {
                getUiAutomation(0)
            }
        }
        report(JSONObject().put("event", "summary").put("attach", phase).put("leaves", checked)
            .put("previous_readable", previousReadable).put("lost_previously_readable", lostPreviouslyReadable)
            .put("same_documents", reusedDocuments)
            .put("webview_version", android.webkit.WebView.getCurrentWebViewPackage()?.versionName ?: JSONObject.NULL)
            .put("empty_system", emptySystem).put("empty_local", emptyLocal)
            .put("missing_system_hosts", missingSystemHost).put("missing_local_hosts", missingLocalHost))
        check(checked == cycles * 2 && previousReadable > 0 && emptySystem + emptyLocal + missingSystemHost + missingLocalHost == 0) {
            "Vertical dock diagnostic found missing text or hosts in the system or local WebView tree"
        }
        return "Vertical dock diagnostic observed accessible text in all $checked measured leaves"
    }

    private fun verifyTalkBackSplitFocus(): String {
        val automation = getUiAutomation(android.app.UiAutomation.FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES)
        val accessibility = targetContext.getSystemService(android.view.accessibility.AccessibilityManager::class.java)
        check(accessibility.isTouchExplorationEnabled)
        fun shell(command: String): String = android.os.ParcelFileDescriptor.AutoCloseInputStream(
            automation.executeShellCommand(command)
        ).bufferedReader().use { it.readText() }
        fun task(packageName: String): Int = Regex("""ActivityRecord\{[^\n]*? ${Regex.escape(packageName)}/\S+ t(\d+)\}""")
            .find(shell("dumpsys activity activities"))?.groupValues?.get(1)?.toInt()
            ?: error("No task for $packageName")
        fun split(command: String) = shell("dumpsys activity service SystemUIService WMShell splitscreen $command")
        fun focusPassage(node: AccessibilityNodeInfo?, marker: String): Boolean {
            if (node == null) return false
            if (node.isVisibleToUser && node.text?.contains(marker) == true &&
                node.performAction(AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS)) return true
            return (0 until node.childCount).any { focusPassage(node.getChild(it), marker) }
        }
        fun waitForFocus(phase: String, marker: String, allowInitialFocus: Boolean = false, width: (Int) -> Boolean) {
            var last = ""
            repeat(120) {
                val root = automation.rootInActiveWindow
                val bounds = Rect()
                root?.getBoundsInScreen(bounds)
                val focus = root?.findFocus(AccessibilityNodeInfo.FOCUS_ACCESSIBILITY)
                last = "package=${root?.packageName} bounds=$bounds focus=${focus?.text ?: focus?.contentDescription}"
                if (root?.packageName?.toString() == targetContext.packageName && width(bounds.width())) {
                    if (focus?.text?.contains(marker) == true) return
                    if (allowInitialFocus) focusPassage(root, marker)
                }
                SystemClock.sleep(100)
            }
            error("$phase: the reader did not restore the visible Japanese passage $marker ($last)")
        }
        shell("wm user-rotation lock 0")
        shell("am start -W -a android.settings.SETTINGS")
        val settings = task("com.android.settings")
        val file = "ja-vertical.epub"
        val data = context.assets.open("multilingual/$file").use { it.readBytes() }
        val sample = context.assets.open("multilingual/manifest.json").bufferedReader().use { JSONArray(it.readText()) }
        val marker = (0 until sample.length()).map(sample::getJSONObject)
            .single { it.getString("name") == "ja-vertical" }.getString("first")
        withResumedTestBook(file, data, "OFF", ReaderLayout.SINGLE) {
            val bounds = Rect()
            automation.rootInActiveWindow.getBoundsInScreen(bounds)
            val fullWidth = bounds.width()
            check(fullWidth >= 2000)
            val reader = task(targetContext.packageName)
            waitForFocus("before split", marker, allowInitialFocus = true) { it == fullWidth }
            try {
                val transition = split("moveToSideStage $settings 1")
                val focusTask = shell("am task focus $reader")
                sendStatus(1, Bundle().apply { putString("stream", "\nTALKBACK SPLIT setup: $transition $focusTask\n") })
                waitForFocus("in split", marker) { it in 1 until fullWidth - 100 }
            } finally {
                split("exitSplitScreen $reader")
            }
            waitForFocus("after split", marker) { it == fullWidth }
        }
        return "PASS: TalkBack retained Japanese text focus through system split and return"
    }

    private fun verifyMultilingualThemeAccessibility(talkBack: Boolean = false, restoreTextFocus: Boolean = false): String {
        val automation = if (talkBack) getUiAutomation(android.app.UiAutomation.FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES)
            else uiAutomation
        if (talkBack) {
            val accessibility = targetContext.getSystemService(android.view.accessibility.AccessibilityManager::class.java)
            check(accessibility.isTouchExplorationEnabled) { "TalkBack touch exploration is inactive" }
        }
        val manifest = context.assets.open("multilingual/manifest.json").bufferedReader()
            .use { JSONArray(it.readText()) }
        val prefs = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val savedPaper = prefs.getString("reader_paper", null)
        val savedTheme = prefs.all["theme"] as? Int
        fun night(mode: String = ""): String =
            android.os.ParcelFileDescriptor.AutoCloseInputStream(
                automation.executeShellCommand("cmd uimode night" + if (mode.isEmpty()) "" else " $mode")
            ).bufferedReader().use { it.readText() }
        val savedNight = night().substringAfterLast(':').trim()
        fun setNight(enabled: Boolean) {
            night(if (enabled) "yes" else "no")
            val expected = if (enabled) Configuration.UI_MODE_NIGHT_YES else Configuration.UI_MODE_NIGHT_NO
            repeat(60) {
                if ((targetContext.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == expected) {
                    waitForIdleSync()
                    return
                }
                SystemClock.sleep(100)
            }
            error("System night mode did not settle: $enabled")
        }
        fun click(resource: Int) {
            check(waitForAccessibilityNode(targetContext.getString(resource), automation) { it.isClickable }
                .performAction(AccessibilityNodeInfo.ACTION_CLICK))
        }
        fun choosePaper(resource: Int) {
            val layout = targetContext.getString(R.string.layout)
            if (automation.rootInActiveWindow?.findAccessibilityNodeInfosByText(layout)
                    .orEmpty().none { it.refresh() && it.isVisibleToUser && it.isClickable &&
                        (it.text?.toString() == layout || it.contentDescription?.toString() == layout) }) {
                click(R.string.reading_tools)
            }
            val layoutButton = waitForAccessibilityNode(layout, automation) {
                it.isVisibleToUser && it.isClickable &&
                    (it.text?.toString() == layout || it.contentDescription?.toString() == layout)
            }
            check(layoutButton.performAction(AccessibilityNodeInfo.ACTION_CLICK))
            chooseVisibleReaderOption(targetContext.getString(R.string.paper_color), automation)
            chooseVisibleReaderOption(targetContext.getString(resource), automation)
        }
        fun focusOpening(marker: String) {
            fun focus(node: AccessibilityNodeInfo?): Boolean {
                if (node == null) return false
                if (node.isVisibleToUser && node.text?.contains(marker) == true &&
                    (node.isAccessibilityFocused || node.performAction(AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS))) {
                    return true
                }
                return (0 until node.childCount).any { focus(node.getChild(it)) }
            }
            repeat(20) {
                val root = automation.rootInActiveWindow
                val current = root?.findFocus(AccessibilityNodeInfo.FOCUS_ACCESSIBILITY)
                if (current?.text?.contains(marker) == true) return
                focus(root)
                SystemClock.sleep(150)
            }
            error("TalkBack did not reach the visible body marker: $marker")
        }
        fun exposesOpening(node: AccessibilityNodeInfo?, marker: String, describe: Boolean = false): Boolean {
            if (node == null) return false
            val matches = node.text?.contains(marker) == true
            if (describe && (matches || node.className == "android.webkit.WebView")) {
                val bounds = Rect().apply { node.getBoundsInScreen(this) }
                sendStatus(1, Bundle().apply {
                    putString("stream", "\nTHEME ACCESSIBILITY NODE ${node.className} children=${node.childCount} "
                        + "opening=$matches visible=${node.isVisibleToUser} bounds=$bounds\n")
                })
            }
            if (node.isVisibleToUser && matches) return true
            return (0 until node.childCount).any { exposesOpening(node.getChild(it), marker, describe) }
        }
        try {
            val samples = if (restoreTextFocus) listOf("ar-rtl" to "txt")
                else listOf("ar-rtl" to "txt", "ja-vertical" to "epub")
            for ((name, extension) in samples) {
                val sample = (0 until manifest.length()).map(manifest::getJSONObject)
                    .single { it.getString("name") == name }
                val marker = sample.getString("first")
                val file = "$name.$extension"
                val data = context.assets.open("multilingual/$file").use { it.readBytes() }
                setNight(false)
                check(prefs.edit().putString("reader_paper", "FOLLOW").putInt("theme", 0).commit())
                withResumedTestBook(file, data, "OFF", ReaderLayout.SINGLE) { activity ->
                    fun verify(phase: String, rgb: Int) {
                        val expected = rgb or (0xff shl 24)
                        val deadline = SystemClock.elapsedRealtime() + 15_000
                        var paper = 0
                        var total = 0
                        var exposed = false
                        while (SystemClock.elapsedRealtime() < deadline) {
                            exposed = exposesOpening(automation.rootInActiveWindow, marker)
                            val screenshot = automation.takeScreenshot()
                            if (screenshot != null) {
                                paper = 0
                                total = 0
                                try {
                                    for (y in screenshot.height / 4 until screenshot.height * 3 / 4 step 8) {
                                        for (x in screenshot.width / 4 until screenshot.width * 3 / 4 step 8) {
                                            if (screenshot.getPixel(x, y) == expected) paper++
                                            total++
                                        }
                                    }
                                } finally {
                                    screenshot.recycle()
                                }
                            }
                            if (exposed && paper > total / 2 && total - paper > total / 20) {
                                if (talkBack) {
                                    if (restoreTextFocus && (phase == "dark" || phase == "sepia-in-light" || phase == "light-restored")) {
                                        val focusDeadline = SystemClock.elapsedRealtime() + 2_000
                                        var focus = automation.rootInActiveWindow?.findFocus(AccessibilityNodeInfo.FOCUS_ACCESSIBILITY)
                                        while (focus?.text?.contains(marker) != true && SystemClock.elapsedRealtime() < focusDeadline) {
                                            SystemClock.sleep(100)
                                            focus = automation.rootInActiveWindow?.findFocus(AccessibilityNodeInfo.FOCUS_ACCESSIBILITY)
                                        }
                                        check(focus?.text?.contains(marker) == true) {
                                            "$file $phase: system theme change moved focus to ${focus?.text ?: focus?.contentDescription}"
                                        }
                                        runOnMainSync {
                                            check(!activity.isDestroyed && activity.hasWindowFocus()) {
                                                "$file $phase: the focused reader window was replaced"
                                            }
                                        }
                                    } else {
                                        focusOpening(marker)
                                    }
                                }
                                sendStatus(1, Bundle().apply {
                                    putString("stream", "\nTHEME ACCESSIBILITY PASS $file $phase paper=$paper/$total"
                                        + if (talkBack) " TalkBack-focused\n" else "\n")
                                })
                                return
                            }
                            SystemClock.sleep(220)
                        }
                        exposesOpening(automation.rootInActiveWindow, marker, describe = true)
                        error("$file $phase: opening accessible=$exposed; expected paper=$paper/$total")
                    }
                    verify("light", 0xfffdf7)
                    setNight(true)
                    verify("dark", 0x252f29)
                    choosePaper(R.string.paper_sepia)
                    verify("sepia", 0xf3e6cc)
                    setNight(false)
                    verify("sepia-in-light", 0xf3e6cc)
                    choosePaper(R.string.paper_follow)
                    verify("follow-restored", 0xfffdf7)
                    if (restoreTextFocus) repeat(2) {
                        setNight(true)
                        verify("dark", 0x252f29)
                        setNight(false)
                        verify("light-restored", 0xfffdf7)
                    }
                    click(R.string.back)
                }
            }
        } finally {
            val edit = prefs.edit().putString("reader_paper", savedPaper)
            if (savedTheme == null) edit.remove("theme") else edit.putInt("theme", savedTheme)
            edit.commit()
            if (savedNight in listOf("auto", "no", "yes", "custom")) night(savedNight)
        }
        return "PASS: continuous accessibility and paper through live theme changes"
    }

    @androidx.annotation.RequiresApi(29)
    private fun verifyLibraryDrop() {
        val token = UUID.randomUUID().toString()
        val pdf = context.assets.open("mobile-outline.pdf").use { it.readBytes() } + "\n% $token\n".toByteArray()
        val text = "Library drop $token".toByteArray()
        val invalid = byteArrayOf(0x50, 0x4B, 0x03, 0x04)
        val samples = listOf(Triple("Drop.pdf", "application/pdf", pdf), Triple("Drop.txt", "text/plain", text),
            Triple("Renamed.txt", "text/plain", text), Triple("Damaged.epub", "application/epub+zip", invalid))
        val resolver = targetContext.contentResolver
        val uris = mutableListOf<android.net.Uri>()
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val resume = settings.all[ShelfDisplaySettings.RESUME_KEY] as? Boolean
        val library = Library(targetContext)
        val fixtureIDs = samples.map { (_, _, bytes) ->
            MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
        }.toSet()
        try {
            settings.edit().putBoolean(ShelfDisplaySettings.RESUME_KEY, false).commit()
            for ((name, mime, bytes) in samples) {
                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, "$token-$name")
                    put(MediaStore.MediaColumns.MIME_TYPE, mime)
                    put(MediaStore.MediaColumns.IS_PENDING, 1)
                }
                val uri = checkNotNull(resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values))
                uris += uri
                checkNotNull(resolver.openOutputStream(uri)).use { it.write(bytes) }
                resolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
            }
            val activity = startActivitySync(Intent(targetContext, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            try {
                clickAccessibilityNode(activity.getString(R.string.library))
                val bounds = Rect()
                var yTarget = 0f
                var xTarget = 0f
                runOnMainSync {
                    val drag = Button(activity).apply {
                        this.text = "Drag fixture files"
                        setOnLongClickListener {
                            val clip = ClipData.newUri(resolver, "Books", uris.first())
                            uris.drop(1).forEach { clip.addItem(ClipData.Item(it)) }
                            startDragAndDrop(clip, View.DragShadowBuilder(this), null,
                                View.DRAG_FLAG_GLOBAL or View.DRAG_FLAG_GLOBAL_URI_READ)
                        }
                    }
                    activity.addContentView(drag, FrameLayout.LayoutParams(350, 110, Gravity.BOTTOM or Gravity.END).apply {
                        bottomMargin = 240
                        marginEnd = 120
                    })
                    val window = activity.window.decorView
                    xTarget = window.width * .68f
                    yTarget = window.height * .42f
                    drag.post { drag.getGlobalVisibleRect(bounds) }
                }
                waitForIdleSync()
                check(!bounds.isEmpty)
                val down = SystemClock.uptimeMillis()
                fun touch(action: Int, x: Float, y: Float) {
                    val event = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, x, y, 0)
                    event.source = InputDevice.SOURCE_TOUCHSCREEN
                    try { check(uiAutomation.injectInputEvent(event, true)) } finally { event.recycle() }
                }
                val xStart = bounds.exactCenterX()
                val yStart = bounds.exactCenterY()
                touch(MotionEvent.ACTION_DOWN, xStart, yStart)
                SystemClock.sleep(800)
                for (step in 1..20) {
                    val fraction = step / 20f
                    touch(MotionEvent.ACTION_MOVE, xStart + (xTarget - xStart) * fraction, yStart + (yTarget - yStart) * fraction)
                    SystemClock.sleep(30)
                }
                touch(MotionEvent.ACTION_UP, xTarget, yTarget)
                waitForAccessibilityNode("$token-Damaged.epub") { it.text?.contains("$token-Damaged.epub") == true }
                val imported = library.books().filter { it.id in fixtureIDs }
                check(imported.size == 2)
                check(library.file(imported.single { it.format == "PDF" }).readBytes().contentEquals(pdf))
                check(library.file(imported.single { it.format == "TXT" }).readBytes().contentEquals(text))
            } finally {
                runOnMainSync { activity.finish() }
                waitForIdleSync()
            }
        } finally {
            for (book in library.books().filter { it.id in fixtureIDs }) {
                library.writableDatabase.delete("books", "id = ?", arrayOf(book.id))
                library.file(book).delete()
            }
            library.close()
            uris.forEach { resolver.delete(it, null, null) }
            val edit = settings.edit()
            if (resume == null) edit.remove(ShelfDisplaySettings.RESUME_KEY) else edit.putBoolean(ShelfDisplaySettings.RESUME_KEY, resume)
            edit.commit()
        }
    }

    private fun verifyAccessibleReaderBrightness(activity: Activity) {
        val settings = activity.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val initial = settings.getInt("reader_brightness", 100)
        val formatter = java.text.NumberFormat.getPercentInstance(activity.resources.configuration.locales[0])
        val modern = android.os.Build.VERSION.SDK_INT >= 30
        val title = activity.getString(R.string.reader_brightness)
        fun brightnessNode(value: Int): AccessibilityNodeInfo {
            val percent = formatter.format(value / 100.0)
            val label = if (modern) title else activity.getString(R.string.reader_brightness_value, percent)
            return waitForAccessibilityNode(label) {
                val range = it.rangeInfo
                range != null && range.min == 70f && range.max == 100f && range.current == value.toFloat() &&
                    (!modern || it.stateDescription?.toString() == percent)
            }
        }
        val tools = activity.getString(R.string.reading_tools)
        check(waitForAccessibilityNode(tools) { it.isClickable }.performAction(AccessibilityNodeInfo.ACTION_CLICK))
        clickAccessibilityNode(activity.getString(R.string.layout))
        clickAccessibilityNode(title)
        val slider = brightnessNode(initial.coerceIn(70, 100))
        val adjusted = if (initial == 76) 90 else 76
        check(slider.performAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_SET_PROGRESS.id, Bundle().apply {
            putFloat(AccessibilityNodeInfo.ACTION_ARGUMENT_PROGRESS_VALUE, adjusted.toFloat())
        }))
        brightnessNode(adjusted)
        clickAccessibilityNode(activity.getString(R.string.cancel))
        clickAccessibilityNode(activity.getString(R.string.layout))
        clickAccessibilityNode(title)
        brightnessNode(initial.coerceIn(70, 100))
        clickAccessibilityNode(activity.getString(R.string.cancel))
        check(settings.getInt("reader_brightness", 100) == initial)
    }

    private fun applyAccessibleReaderZoom(activity: Activity) {
        clickAccessibilityNode(activity.getString(R.string.zoom_value, "100%"))
        val modern = android.os.Build.VERSION.SDK_INT >= 30
        fun zoomNode(value: Int): AccessibilityNodeInfo {
            val percent = "$value%"
            val label = if (modern) activity.getString(R.string.zoom_level)
                else activity.getString(R.string.zoom_value, percent)
            return waitForAccessibilityNode(label) {
                val range = it.rangeInfo
                range != null && range.min == 50f && range.max == 300f && range.current == value.toFloat() &&
                    (!modern || it.stateDescription?.toString() == percent)
            }
        }
        val slider = zoomNode(100)
        check(slider.performAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_SET_PROGRESS.id, Bundle().apply {
            putFloat(AccessibilityNodeInfo.ACTION_ARGUMENT_PROGRESS_VALUE, 230f)
        }))
        zoomNode(230)
        clickAccessibilityNode(activity.getString(R.string.apply))
        waitForAccessibilityNode(activity.getString(R.string.zoom_value, "230%")) { it.isClickable }
    }

    private fun panAccessibleOriginalPage(label: String, action: AccessibilityNodeInfo.AccessibilityAction): Pair<Int, Int> {
        val leaf = waitForAccessibilityNode(label) { it.actionList.any { candidate -> candidate.id == action.id } }
        val event = uiAutomation.executeAndWaitForEvent({ check(leaf.performAction(action.id)) },
            { it.eventType == AccessibilityEvent.TYPE_VIEW_SCROLLED && it.contentDescription?.toString() == label }, 5_000)
        return (event.scrollX to event.scrollY).also { event.recycle() }
    }

    private fun verifyFixedPublicationWithoutWebView() {
        withResumedTestBook("Fixed EPUB Fallback.epub", uniqueEpubFixture("mobile-fixed-epub.epub"),
            "OFF", ReaderLayout.SINGLE) { activity ->
            fun text(marker: String) = waitForReaderView(activity) { view ->
                (view as? TextView)?.takeIf { it.isTextSelectable && marker in it.text }
            }
            val notice = activity.getString(R.string.epub_fixed_engine_unavailable)
            waitForAccessibilityNode(notice) { it.text?.toString() == notice && it.isVisibleToUser }
            text("Harbor ledger marker EPUB 1.")
            clickAccessibilityNode(activity.getString(R.string.page_of_count, "1", 2))
            val cancel = activity.getString(R.string.cancel)
            waitForAccessibilityNode(cancel) { it.isClickable }
            val thumbnails = activity.getString(R.string.page_thumbnails)
            check(uiAutomation.rootInActiveWindow.findAccessibilityNodeInfosByText(thumbnails).isEmpty())
            clickAccessibilityNode(cancel)
            clickMultilingualControl(activity, R.string.next_page)
            multilingualFolio(activity, 2)
            text("Harbor ledger marker EPUB 2.")
            clickMultilingualControl(activity, R.string.previous_page)
            multilingualFolio(activity, 1)
            text("Harbor ledger marker EPUB 1.")
        }
    }

    private fun verifyFixedPublicationPanInReader(fragmentLayout: ReaderLayout? = null) {
        val markerColor = 0xFFE700B7.toInt()
        val targetColor = 0xFF12C7B4.toInt()
        val contentsLabel = "Ledger destination"
        val fixture = uniqueEpubFixture("mobile-fixed-epub.epub") { path, bytes ->
            when {
                path.endsWith("/fixed.css") -> bytes + """
                    a[href='chapter-2.xhtml#ledger%20entry'] {
                        position:absolute;left:34px;top:640px;width:180px;height:30px;background:#e700b7;
                    }
                    p[id='ledger entry'] {position:absolute;left:560px;top:785px;width:50px;height:55px;
                        margin:0;overflow:hidden;background:#12c7b4;}
                """.toByteArray()
                fragmentLayout != null && path.endsWith("/nav.xhtml") -> {
                    val original = bytes.decodeToString()
                    original.replace("<a href=\"chapter-2.xhtml\">Chapter 2: The Tide Ledger</a>",
                        "<a href=\"chapter-2.xhtml#ledger%20entry\">$contentsLabel</a>")
                        .also { check(it != original) }.encodeToByteArray()
                }
                else -> bytes
            }
        }
        withResumedTestBook("Fixed Publication Pan QA.epub", fixture, "OFF",
            layout = fragmentLayout ?: ReaderLayout.SINGLE) { activity ->
            if (fragmentLayout == ReaderLayout.CONTINUOUS) {
                waitForReaderView(activity, "continuous fixed reader list") { view ->
                    Unit.takeIf { view is android.widget.AbsListView && findFixedPublication(view, 0) != null }
                }
            }
            applyAccessibleReaderZoom(activity)
            val source = activity.getString(R.string.physical_page, 1)
            val target = activity.getString(R.string.physical_page, 2)
            panAccessibleOriginalPage(source, AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_LEFT)
            panAccessibleOriginalPage(source, AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_DOWN)

            fun center(owner: Activity = activity, page: Int = 0): PointF? {
                var center: PointF? = null
                runOnMainSync { center = findFixedPublication(owner.window.decorView, page)?.captureCenter() }
                return center
            }
            val before = checkNotNull(center())
            check(before.x < .5f && before.y > .5f)
            fun translation(owner: Activity = activity): PointF {
                val offset = PointF()
                runOnMainSync {
                    val web = checkNotNull(findFixedPublication(owner.window.decorView, 0)).getChildAt(0)
                    offset.set(web.translationX, web.translationY)
                }
                return offset
            }
            val originalTranslation = translation()
            val fragmentResults = linkedMapOf<String, Boolean>()
            fun verifyReturn(expectedCenter: PointF = before, expectedTranslation: PointF = originalTranslation) {
                waitForAccessibilityNode(target) { it.contentDescription?.toString() == target }
                clickAccessibilityNode(activity.getString(R.string.return_to_origin))
                waitForAccessibilityNode(source) { it.contentDescription?.toString() == source }
                waitForAccessibilityNode(activity.getString(R.string.zoom_value, "230%")) { it.isClickable }
                val restoredTranslation = translation()
                check(kotlin.math.abs(restoredTranslation.x - expectedTranslation.x) < 1f &&
                    kotlin.math.abs(restoredTranslation.y - expectedTranslation.y) < 1f) {
                    "Rendered position changed from $expectedTranslation to $restoredTranslation"
                }
                val after = checkNotNull(center())
                check(kotlin.math.abs(expectedCenter.x - after.x) < .001f && kotlin.math.abs(expectedCenter.y - after.y) < .001f) {
                    "Fixed publication viewport changed from $expectedCenter to $after"
                }
            }
            fun verifyJump(route: String, prepare: (() -> Unit)? = null, open: () -> Unit) {
                if (fragmentLayout == null) {
                    open()
                    verifyReturn()
                    return
                }
                fragmentResults[route] = runCatching {
                    prepare?.invoke()
                    val origin = if (prepare == null) before else checkNotNull(center())
                    val originTranslation = if (prepare == null) originalTranslation else translation()
                    open()
                    multilingualFolio(activity, 2, after = route)
                    try {
                        waitForAccessibilityNode(activity.getString(R.string.zoom_value, "230%")) { it.isClickable }
                        val marker = runCatching { waitForRenderedMarker(targetColor) }.getOrNull()
                        val destination = checkNotNull(center(page = 1))
                        val focused = marker != null && destination.x > .68f && destination.y > .68f
                        sendStatus(1, Bundle().apply {
                            putString("stream", "\nFIXED FRAGMENT $fragmentLayout $route page=2 zoom=230% center=$destination marker=$marker focused=$focused\n")
                        })
                        focused
                    } finally {
                        verifyReturn(origin, originTranslation)
                    }
                }.getOrElse { failure ->
                    sendStatus(1, Bundle().apply {
                        putString("stream", "\nFIXED FRAGMENT $fragmentLayout $route failed: ${failure.message}\n")
                    })
                    false
                }
            }
            fun tapAuthoredLink() {
                var link = waitForRenderedMarker(markerColor)
                val authoredHref = "chapter-2.xhtml#ledger%20entry"
                var hit: String? = null
                for (attempt in 1..12) {
                    if (attempt > 1) link = waitForRenderedMarker(markerColor)
                    val rendered = CountDownLatch(1)
                    runOnMainSync {
                        val web = checkNotNull(findFixedPublication(activity.window.decorView, 0))
                            .getChildAt(0) as android.webkit.WebView
                        val origin = IntArray(2).also(web::getLocationOnScreen)
                        val x = (link.x - origin[0]) / (web.width * web.scaleX)
                        val y = (link.y - origin[1]) / (web.height * web.scaleY)
                        check(x in 0f..1f && y in 0f..1f) { "Source marker $link is outside the active page" }
                        web.evaluateJavascript("""(() => {
                            if (document.readyState !== 'complete') return null;
                            const viewport = window.visualViewport;
                            const width = viewport ? viewport.width : window.innerWidth;
                            const height = viewport ? viewport.height : window.innerHeight;
                            const node = document.elementFromPoint($x * width, $y * height);
                            const anchor = node && node.closest('a');
                            return anchor && anchor.getAttribute('href');
                        })()""".trimIndent()) { value -> hit = value; rendered.countDown() }
                    }
                    check(rendered.await(2, TimeUnit.SECONDS))
                    if (hit == JSONObject.quote(authoredHref)) break
                    SystemClock.sleep(100)
                }
                check(hit == JSONObject.quote(authoredHref)) { "Source marker $link hit $hit on the active page" }
                sendStatus(1, Bundle().apply {
                    putString("stream", "\nFIXED FRAGMENT $fragmentLayout authored hit=$authoredHref at $link\n")
                })
                val start = SystemClock.uptimeMillis()
                for (action in listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP)) {
                    val motion = MotionEvent.obtain(start, SystemClock.uptimeMillis(), action, link.x, link.y, 0)
                    try { sendPointerSync(motion) } finally { motion.recycle() }
                }
            }
            if (fragmentLayout != ReaderLayout.CONTINUOUS) {
                verifyJump("page-links list") {
                    clickAccessibilityNode("1 / 2")
                    clickAccessibilityNode(activity.getString(R.string.current_page_links))
                    clickAccessibilityNode("Jump to the ledger entry")
                }
                verifyJump("authored touch", open = ::tapAuthoredLink)
            }

            if (fragmentLayout != null) {
                fun openPrintedLabel() {
                    clickAccessibilityNode("1 / 2")
                    clickAccessibilityNode(activity.getString(R.string.original_pages))
                    val chapter = activity.getString(R.string.chapter_number, 2)
                    clickAccessibilityNode("2 · $chapter · Chapter 2: The Tide Ledger")
                }
                verifyJump("printed page label", open = ::openPrintedLabel)
                if (fragmentLayout == ReaderLayout.SINGLE) {
                    verifyJump("contents", prepare = {
                        clickMultilingualControl(activity, R.string.reading_tools)
                        clickMultilingualControl(activity, R.string.contents)
                        waitForAccessibilityNode(contentsLabel) { it.isVisibleToUser }
                    }) {
                        clickAccessibilityNode(contentsLabel)
                    }
                    val closeContents = activity.getString(R.string.close_contents)
                    if (uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(closeContents)
                            ?.any { it.isVisibleToUser && it.isClickable } == true) {
                        clickAccessibilityNode(closeContents)
                    }
                }
                check(fragmentResults.values.all { it }) { "Fixed EPUB arrived on the physical sheet without its fragment: $fragmentResults" }
                if (fragmentLayout == ReaderLayout.SINGLE) {
                    openPrintedLabel()
                    val marker = waitForRenderedMarker(targetColor)
                    val destination = checkNotNull(center(page = 1))
                    clickAccessibilityNode(activity.getString(R.string.back))
                    runOnMainSync { activity.finish() }
                    waitForIdleSync()
                    val reopened = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    try {
                        multilingualFolio(reopened, 2)
                        waitForAccessibilityNode(reopened.getString(R.string.zoom_value, "230%")) { it.isClickable }
                        val restoredMarker = waitForRenderedMarker(targetColor)
                        val restored = checkNotNull(center(reopened, 1))
                        check(kotlin.math.abs(restored.x - destination.x) < .001f &&
                            kotlin.math.abs(restored.y - destination.y) < .001f &&
                            kotlin.math.abs(restoredMarker.x - marker.x) <= 2f && kotlin.math.abs(restoredMarker.y - marker.y) <= 2f) {
                            "Fixed EPUB viewport changed after closing: $destination/$marker → $restored/$restoredMarker"
                        }
                        sendStatus(1, Bundle().apply {
                            putString("stream", "\nFIXED FRAGMENT REOPEN page=2 zoom=230% center=$restored marker=$restoredMarker\n")
                        })
                    } finally {
                        runOnMainSync { reopened.finish() }
                    }
                }
                return@withResumedTestBook
            }

            var rotated = activity
            try {
                rotated = rotateReader(rotated, landscape = true)
                waitForAccessibilityNode(source) { it.contentDescription?.toString() == source }
                rotated = rotateReader(rotated, landscape = false)
                waitForAccessibilityNode(source) { it.contentDescription?.toString() == source }
                waitForAccessibilityNode(activity.getString(R.string.zoom_value, "230%")) { it.isClickable }
                waitForRenderedMarker(markerColor)
                val restored = checkNotNull(center(rotated))
                check(kotlin.math.abs(before.x - restored.x) < .001f && kotlin.math.abs(before.y - restored.y) < .001f) {
                    "Fixed publication viewport changed after rotation from $before to $restored"
                }
                val restoredTranslation = translation(rotated)
                check(kotlin.math.abs(restoredTranslation.x - originalTranslation.x) < 1f &&
                    kotlin.math.abs(restoredTranslation.y - originalTranslation.y) < 1f) {
                    "Rendered position changed after rotation from $originalTranslation to $restoredTranslation"
                }
            } finally {
                if (rotated !== activity) runOnMainSync { rotated.finish() }
            }
        }
    }

    private fun findFixedPublication(view: View, page: Int): FixedPublicationView? {
        if (view is FixedPublicationView && view.originalPage == page) return view
        if (view is android.view.ViewGroup) for (index in 0 until view.childCount) {
            findFixedPublication(view.getChildAt(index), page)?.let { return it }
        }
        return null
    }

    private fun rotateReader(owner: Activity, landscape: Boolean): Activity {
        val monitor = addMonitor(MainActivity::class.java.name, null, false)
        try {
            val request = if (landscape) ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE else ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
            val expected = if (landscape) Configuration.ORIENTATION_LANDSCAPE else Configuration.ORIENTATION_PORTRAIT
            runOnMainSync { owner.requestedOrientation = request }
            val resumed = checkNotNull(monitor.waitForActivityWithTimeout(12_000))
            check(resumed.resources.configuration.orientation == expected)
            return resumed
        } finally {
            removeMonitor(monitor)
        }
    }

    private fun verifyFixedSpreadAfterNarrowing() {
        val fixture = uniqueEpubFixture("mobile-fixed-epub.epub") { path, bytes ->
            if (!path.endsWith(".opf")) bytes else bytes.toString(Charsets.UTF_8)
                .replace("rendition:page-spread-center", "page-spread-left").toByteArray()
        }
        withResumedTestBook("Fixed Spread QA.epub", fixture, "OFF", layout = ReaderLayout.FACING) { activity ->
            val first = activity.getString(R.string.physical_page, 1)
            val second = activity.getString(R.string.physical_page, 2)
            val zoom = activity.getString(R.string.zoom_value, "230%")
            var owner = activity
            try {
                fun secondLeafViewport(): Pair<PointF, PointF> {
                    lateinit var center: PointF
                    lateinit var offset: PointF
                    runOnMainSync {
                        val leaf = checkNotNull(findFixedPublication(owner.window.decorView, 1))
                        center = checkNotNull(leaf.captureCenter())
                        val web = leaf.getChildAt(0)
                        offset = PointF(web.translationX, web.translationY)
                    }
                    return center to offset
                }
                waitForAccessibilityNode(first) { it.contentDescription?.toString() == first }
                owner = rotateReader(owner, landscape = true)
                waitForAccessibilityNode(second) { it.contentDescription?.toString() == second }
                applyAccessibleReaderZoom(owner)
                panAccessibleOriginalPage(second, AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_DOWN)
                val (center, offset) = secondLeafViewport()
                check(center.y > .55f)
                fun verifySecondLeaf(action: String) {
                    waitForAccessibilityNode(second) { it.contentDescription?.toString() == second }
                    waitForAccessibilityNode(zoom) { it.isClickable }
                    val (returnedCenter, returnedOffset) = secondLeafViewport()
                    check(kotlin.math.abs(center.x - returnedCenter.x) < .001f &&
                        kotlin.math.abs(center.y - returnedCenter.y) < .001f) {
                        "Second fixed leaf center changed after $action from $center to $returnedCenter"
                    }
                    check(kotlin.math.abs(offset.x - returnedOffset.x) < 1f &&
                        kotlin.math.abs(offset.y - returnedOffset.y) < 1f) {
                        "Second fixed leaf rendered position changed after $action from $offset to $returnedOffset"
                    }
                }
                owner = rotateReader(owner, landscape = false)
                waitForAccessibilityNode(first) { it.contentDescription?.toString() == first }
                check(uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(second).isNullOrEmpty())
                waitForAccessibilityNode(zoom) { it.isClickable }
                owner = rotateReader(owner, landscape = true)
                verifySecondLeaf("rotation")

                fun chooseTypesetting(option: Int, value: Int) {
                    clickAccessibilityNode(owner.getString(R.string.layout))
                    clickAccessibilityNode(owner.getString(option))
                    clickAccessibilityNode(owner.getString(value))
                }
                clickAccessibilityNode(owner.getString(R.string.reading_tools))
                val preferences = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
                val paper = preferences.getString("reader_paper", null)
                try {
                    val choice = if (paper == "NIGHT") R.string.paper_warm else R.string.paper_night
                    chooseTypesetting(R.string.paper_color, choice)
                    verifySecondLeaf("paper change")
                    chooseTypesetting(R.string.reading_layout, R.string.single_page)
                    waitForAccessibilityNode(first) { it.contentDescription?.toString() == first }
                    check(uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(second).isNullOrEmpty())
                    chooseTypesetting(R.string.reading_layout, R.string.two_pages)
                    verifySecondLeaf("manual layout changes")
                } finally {
                    preferences.edit().putString("reader_paper", paper).commit()
                }
            } finally {
                if (owner !== activity) runOnMainSync { owner.finish() }
            }
        }
    }

    private fun verifyFixedAuthoredSpreads() {
        val sides = listOf("", "page-spread-right", "page-spread-left", "rendition:page-spread-center",
            "page-spread-right rendition:spread-landscape", "page-spread-left rendition:spread-landscape")
        val colors = listOf("#ac4833", "#2476a7", "#438554", "#765297", "#ca793b", "#396868")
        val fixture = ByteArrayOutputStream()
        ZipOutputStream(fixture).use { zip ->
            val mimetype = "application/epub+zip".toByteArray()
            zip.putNextEntry(java.util.zip.ZipEntry("mimetype").apply {
                method = java.util.zip.ZipEntry.STORED
                size = mimetype.size.toLong()
                crc = java.util.zip.CRC32().apply { update(mimetype) }.value
            })
            zip.write(mimetype)
            zip.closeEntry()
            fun entry(path: String, content: String) {
                zip.putNextEntry(java.util.zip.ZipEntry(path))
                zip.write(content.toByteArray())
                zip.closeEntry()
            }
            entry("META-INF/container.xml", """<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>""")
            val items = sides.indices.joinToString("") { """<item id="p$it" href="p$it.xhtml" media-type="application/xhtml+xml"/>""" }
            val spine = sides.withIndex().joinToString("") { (i, side) -> """<itemref idref="p$i" properties="$side"/>""" }
            entry("book.opf", """<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="id">urn:fixed-spread:${UUID.randomUUID()}</dc:identifier><dc:title>Fixed Spread QA</dc:title><dc:language>en</dc:language><meta property="dcterms:modified">2026-12-06T00:00:00Z</meta><meta property="rendition:layout">pre-paginated</meta></metadata><manifest>$items<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/></manifest><spine page-progression-direction="rtl">$spine</spine></package>""")
            entry("nav.xhtml", """<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>Contents</title></head><body><nav epub:type="toc"><ol><li><a href="p0.xhtml">Cover</a></li></ol></nav></body></html>""")
            colors.forEachIndexed { i, color ->
                entry("p$i.xhtml", """<html xmlns="http://www.w3.org/1999/xhtml"><head><meta name="viewport" content="width=640,height=900"/></head><body style="margin:0"><div style="width:640px;height:900px;background:$color;color:white;font-size:70px">LEAF ${i+1}</div></body></html>""")
            }
        }
        withResumedTestBook("Fixed Authored Spread.epub", fixture.toByteArray(), "OFF", ReaderLayout.FACING) { activity ->
            var owner = activity
            try {
                if (owner.resources.configuration.orientation != Configuration.ORIENTATION_LANDSCAPE) {
                    owner = rotateReader(owner, landscape = true)
                }
                fun folio(value: String) = waitForAccessibilityNode(owner.getString(R.string.page_of_count, value, 6)) { it.isClickable }
                fun leafX(index: Int): Int = waitForReaderView(owner) { view ->
                    (view as? FixedPublicationView)?.takeIf { it.originalPage == index && it.width > 0 }
                        ?.let { leaf -> IntArray(2).also(leaf::getLocationOnScreen)[0] + leaf.width / 2 }
                }
                folio("1")
                val coverX = leafX(0)
                clickMultilingualControl(owner, R.string.next_page)
                folio("2–3")
                val left = leafX(2)
                val right = leafX(1)
                check(left < right && kotlin.math.abs(left - coverX) < 4)
                val paintedLeft = waitForRenderedMarker(android.graphics.Color.parseColor(colors[2]))
                val paintedRight = waitForRenderedMarker(android.graphics.Color.parseColor(colors[1]))
                check(paintedLeft.x < paintedRight.x)
                val screenshot = checkNotNull(uiAutomation.takeScreenshot())
                try {
                    File(targetContext.cacheDir, "fixed-authored-rtl.png").outputStream().use {
                        check(screenshot.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it))
                    }
                } finally {
                    screenshot.recycle()
                }
                clickMultilingualControl(owner, R.string.next_page)
                folio("4")
                check(kotlin.math.abs(leafX(3) - (left + right) / 2) < 4)
                selectPaintedThumbnail(owner, 4, 6, 6)
                folio("5–6")
                check(leafX(5) < leafX(4))
                owner = rotateReader(owner, landscape = false)
                folio("6")
                leafX(5)
                owner = rotateReader(owner, landscape = true)
                folio("5–6")
                clickMultilingualControl(owner, R.string.return_to_origin)
                folio("4")
            } finally {
                if (owner !== activity) runOnMainSync { owner.finish() }
            }
        }
    }

    private fun waitForRenderedMarker(color: Int): PointF {
        repeat(20) {
            val image = uiAutomation.takeScreenshot()
            if (image != null) {
                try {
                    val pixels = IntArray(image.width * image.height)
                    image.getPixels(pixels, 0, image.width, 0, 0, image.width, image.height)
                    val bounds = Rect()
                    for (index in pixels.indices) {
                        if (pixels[index] == color) {
                            val x = index % image.width
                            val y = index / image.width
                            bounds.union(x, y, x + 1, y + 1)
                        }
                    }
                    if (!bounds.isEmpty) return PointF(bounds.exactCenterX(), bounds.exactCenterY())
                } finally {
                    image.recycle()
                }
            }
            SystemClock.sleep(200)
        }
        error("The marked EPUB link was not rendered in the viewport")
    }

    private fun verifyShelfFixedPublicationReopens() {
        val fixture = uniqueEpubFixture("mobile-fixed-epub.epub")
        withResumedTestBook("Shelf Fixed Viewport QA.epub", fixture, "OFF", layout = ReaderLayout.SINGLE) { activity ->
            val pageLabel = activity.getString(R.string.physical_page, 1)
            fun viewport(owner: Activity): Pair<PointF, PointF> {
                lateinit var result: Pair<PointF, PointF>
                runOnMainSync {
                    val view = checkNotNull(findFixedPublication(owner.window.decorView, 0))
                    val web = view.getChildAt(0)
                    result = checkNotNull(view.captureCenter()) to PointF(web.translationX, web.translationY)
                }
                return result
            }
            applyAccessibleReaderZoom(activity)
            panAccessibleOriginalPage(pageLabel, AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_LEFT)
            panAccessibleOriginalPage(pageLabel, AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_DOWN)
            val before = viewport(activity)
            clickAccessibilityNode(activity.getString(R.string.back))
            runOnMainSync { activity.finish() }
            waitForIdleSync()
            val reopened = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            try {
                waitForAccessibilityNode(pageLabel) { it.contentDescription?.toString() == pageLabel }
                waitForAccessibilityNode(reopened.getString(R.string.zoom_value, "230%")) { it.isClickable }
                val after = viewport(reopened)
                check(kotlin.math.abs(before.first.x - after.first.x) < .001f &&
                    kotlin.math.abs(before.first.y - after.first.y) < .001f &&
                    kotlin.math.abs(before.second.x - after.second.x) < 1f &&
                    kotlin.math.abs(before.second.y - after.second.y) < 1f) {
                    "Shelf EPUB viewport changed from $before to $after"
                }
            } finally {
                runOnMainSync { reopened.finish() }
            }
        }
    }

    private fun verifyReadingDisplay() {
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val key = "reading-display-awake"
        val previous = settings.all[key] as? Boolean
        val name = "Reading Display QA"
        val text = "$name ${UUID.randomUUID()}\n\n" + "Read this line.\n".repeat(300)
        fun awaitDisplay(activity: Activity, expected: Boolean) {
            repeat(50) {
                var held = false
                runOnMainSync {
                    held = (activity.window.attributes.flags and android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) != 0
                }
                if (held == expected) return
                SystemClock.sleep(100)
            }
            error("Reader display hold did not change to $expected")
        }
        fun openLayout(activity: Activity) = clickMultilingualControl(activity, R.string.layout)
        fun choose(activity: Activity, enabled: Boolean) = chooseVisibleReaderOption(activity.getString(
            R.string.layout_option_value, activity.getString(R.string.reading_display_awake),
            activity.getString(if (enabled) R.string.option_on else R.string.option_off)))
        try {
            check(settings.edit().remove(key).commit())
            withResumedTestBook("$name.txt", text.toByteArray(), "OFF", ReaderLayout.SINGLE) { activity ->
                multilingualFolio(activity, 1)
                awaitDisplay(activity, false)
                clickMultilingualControl(activity, R.string.reading_tools)
                openLayout(activity)
                choose(activity, enabled = false)
                awaitDisplay(activity, true)
                openLayout(activity)
                awaitDisplay(activity, false)
                sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                awaitDisplay(activity, true)
                check(settings.getBoolean(key, false))
                sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                awaitDisplay(activity, false)
            }
            withResumedTestBook("$name.txt", text.toByteArray(), "OFF", ReaderLayout.SINGLE) { activity ->
                multilingualFolio(activity, 1)
                awaitDisplay(activity, true)
                clickMultilingualControl(activity, R.string.reading_tools)
                openLayout(activity)
                choose(activity, enabled = true)
                awaitDisplay(activity, false)
                check(!settings.getBoolean(key, true))
            }
        } finally {
            val edit = settings.edit()
            if (previous == null) edit.remove(key) else edit.putBoolean(key, previous)
            check(edit.commit())
        }
    }

    private fun verifyReadingGuideControls() {
        val text = "Reading-guide test ${UUID.randomUUID()}\n\n" + "A line for the reading guide.\n".repeat(300)
        withResumedTestBook("Reading Guide QA.txt", text.toByteArray(), "STRONG", verify = ::assertReadingGuideControls)
    }

    private fun withResumedTestBook(name: String, data: ByteArray, guide: String, layout: ReaderLayout? = null,
                                    highlightedText: String? = null, legacyPagination: Boolean = false,
                                    restoreLegacyTextViewport: Boolean = false,
                                    prepare: (Library, Book) -> Unit = { _, _ -> },
                                    verify: (Activity) -> Unit) {
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val guideKey = "reader_line_guide"
        val resumeKey = ShelfDisplaySettings.RESUME_KEY
        val savedGuide = settings.getString(guideKey, null)
        val savedResume = settings.all[resumeKey] as? Boolean
        val savedLayout = settings.getString("reader_layout", null)
        val library = Library(targetContext)
        val book = library.importBook(name, data.inputStream())
        try {
            prepare(library, book)
            if (legacyPagination) {
                library.writableDatabase.execSQL("UPDATE books SET keep_vertical_runs = 0 WHERE id = ?", arrayOf(book.id))
            }
            var localOffset: Int? = null
            val page = if (highlightedText == null) 0 else NativeDocument.open(library.file(book),
                if (legacyPagination) book.copy(keepVerticalRunsTogether = false) else book).use { document ->
                val selectedPage = (0 until document.pageCount).single { document.text(it)?.contains(highlightedText) == true }
                val source = checkNotNull(document.text(selectedPage))
                val start = source.indexOf(highlightedText)
                localOffset = start
                library.saveHighlight(book.id, selectedPage, start, start + highlightedText.length, source)
                selectedPage
            }
            library.setPosition(book.id, page, reopened = true)
            if (restoreLegacyTextViewport) {
                library.saveReaderViewport(book.id, ReaderOrigin(page, null,
                    pagedTextOffset = checkNotNull(localOffset), pagedScroll = PagedTextScroll(480, 720, "legacy")))
            }
            val edit = settings.edit().putString(guideKey, guide).putBoolean(resumeKey, true)
            if (layout != null) edit.putString("reader_layout", layout.name)
            check(edit.commit())
            val activity = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            try {
                verify(activity)
            } finally {
                runOnMainSync { activity.finish() }
                waitForIdleSync()
            }
        } finally {
            val edit = settings.edit().putString(guideKey, savedGuide)
            if (layout != null) edit.putString("reader_layout", savedLayout)
            if (savedResume == null) edit.remove(resumeKey) else edit.putBoolean(resumeKey, savedResume)
            edit.commit()
            if (highlightedText != null) library.highlights(book.id).forEach { library.deleteHighlight(book.id, it) }
            library.writableDatabase.delete("books", "id = ?", arrayOf(book.id))
            library.file(book).delete()
            library.close()
        }
    }

    private fun uniqueEpubFixture(name: String, contents: (String, ByteArray) -> ByteArray = { _, bytes -> bytes }): ByteArray {
        // Give the fixture a unique identity while retaining the book's internal paths and links.
        val fixture = ByteArrayOutputStream()
        ZipInputStream(context.assets.open(name)).use { input ->
            ZipOutputStream(fixture).use { output ->
                output.setComment(UUID.randomUUID().toString())
                while (true) {
                    val entry = input.nextEntry ?: break
                    output.putNextEntry(ZipEntry(entry.name))
                    output.write(contents(entry.name, input.readBytes()))
                    output.closeEntry()
                }
            }
        }
        return fixture.toByteArray()
    }

    private fun verifyAccessibleEpubLinks() {
        withResumedTestBook("Accessible Links QA.epub", uniqueEpubFixture("mobile-epub-links.epub"),
            "OFF", ReaderLayout.SINGLE) { activity ->
            fun revealLink(label: String): ClickableSpan {
                val (firstPage, lastPage) = multilingualFolio(activity)
                for (page in firstPage..lastPage) {
                    visibleEpubLinkFragment(uiAutomation.rootInActiveWindow, label)?.let { return it }
                    if (page == lastPage) break
                    clickAccessibilityNode(activity.getString(R.string.next_page))
                    multilingualFolio(activity, page + 1)
                }
                error("Link never reached a visible EPUB page: $label")
            }
            waitForReaderView(activity) { view ->
                (view as? TextView)?.text?.takeIf { Regex("^\\d+ / \\d+").containsMatchIn(it) }
            }
            val label = "Jump to the ledger entry"
            val link = revealLink(label)
            val origin = multilingualFolio(activity).first
            openAccessibleEpubSpan(activity, link)
            waitForAccessibilityNode("The precise") { it.text != null }
            clickAccessibilityNode(activity.getString(R.string.return_to_origin))
            multilingualFolio(activity, origin, after = "returning from the EPUB link")
            val returned = (0 until 60).any {
                if (visibleEpubLinkFragment(uiAutomation.rootInActiveWindow, label) != null) true
                else {
                    SystemClock.sleep(100)
                    false
                }
            }
            check(returned) { "Returned to page $origin without its EPUB link: $label" }
            openAccessibleEpubSpan(activity, revealLink("Read note one"))
            waitForAccessibilityNode("Original footnote text from outside the reading order.") { it.text != null }
            sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
        }
    }

    private fun visibleEpubLinkFragment(node: AccessibilityNodeInfo?, fullLabel: String): ClickableSpan? {
        if (node == null) return null
        val text = node.text as? Spanned
        if (node.isVisibleToUser && text != null) {
            val span = text.getSpans(0, text.length, ClickableSpan::class.java).firstOrNull {
                val visible = text.subSequence(text.getSpanStart(it), text.getSpanEnd(it)).toString().trim()
                visible.length >= 4 && fullLabel.contains(visible)
            }
            if (span != null) return span
        }
        for (index in 0 until node.childCount) {
            visibleEpubLinkFragment(node.getChild(index), fullLabel)?.let { return it }
        }
        return null
    }

    private fun activateVisibleEpubLink(activity: Activity, label: String) {
        val text = waitForAccessibilityNode(label) { it.text is Spanned }.text as Spanned
        val span = text.getSpans(0, text.length, ClickableSpan::class.java).single {
            text.subSequence(text.getSpanStart(it), text.getSpanEnd(it)).toString() == label
        }
        openAccessibleEpubSpan(activity, span)
    }

    private fun openAccessibleEpubSpan(activity: Activity, span: ClickableSpan) {
        check(span.javaClass.name == "android.text.style.AccessibilityClickableSpan")
        span.onClick(activity.findViewById<View>(android.R.id.content))
    }

    private fun verifyStyledEpubFootnotes() {
        check(Build.VERSION.SDK_INT >= 29)
        val linkLabel = "Styled note reference"
        val expected = "PlainBefore StrongHarbor and SlantedTide, UnderlinedReef, StruckMarker, BoldItalicBeacon.\nPlainAfter."
        fun verifyPanel(activity: Activity, folio: Int) {
            try {
                waitForAccessibilityNode("PlainBefore") { it.isVisibleToUser && it.text?.toString() == expected }
            } catch (failure: IllegalStateException) {
                val active = uiAutomation.rootInActiveWindow
                val labels = listOf("Footnote", linkLabel, "PlainBefore").flatMap { label ->
                    active?.findAccessibilityNodeInfosByText(label).orEmpty()
                        .mapNotNull { (it.text ?: it.contentDescription)?.toString() }
                }.distinct()
                throw IllegalStateException("Footnote on page $folio did not open; active package=${active?.packageName}, labels=$labels", failure)
            }
            clickAccessibilityNode(activity.getString(R.string.epub_footnote_copy))
            waitForAccessibilityNode(activity.getString(R.string.epub_footnote_copied)) { it.isVisibleToUser }
            var panel: Result<SpannedString>? = null
            runOnMainSync {
                panel = runCatching {
                    val matches = ArrayList<View>()
                    WindowInspector.getGlobalWindowViews().forEach { it.findViewsWithText(matches, "PlainBefore", View.FIND_VIEWS_WITH_TEXT) }
                    val body = matches.filterIsInstance<TextView>().single { it.isShown && it.text.toString() == expected }
                    check(body.isTextSelectable)
                    val copied = activity.getSystemService(ClipboardManager::class.java).primaryClip?.getItemAt(0)
                    check(copied?.text?.toString() == expected && copied.htmlText == null) { "Footnote clipboard changed plain source: $copied" }
                    val styled = checkNotNull(body.text as? Spanned) { "The native footnote body had no style spans" }
                    SpannedString(styled)
                }
            }
            val styled = checkNotNull(panel).getOrThrow()
            fun styles(word: String): Int {
                val start = styled.indexOf(word)
                val end = start + word.length
                return styled.getSpans(start, end, StyleSpan::class.java)
                    .filter { styled.getSpanStart(it) <= start && styled.getSpanEnd(it) >= end }
                    .fold(0) { flags, span -> flags or span.style }
            }
            check(styles("StrongHarbor") == Typeface.BOLD) { "StrongHarbor lost its native bold style" }
            check(styles("SlantedTide") == Typeface.ITALIC)
            check(styles("BoldItalicBeacon") == Typeface.BOLD_ITALIC)
            check(styles("PlainBefore") == Typeface.NORMAL && styles("PlainAfter") == Typeface.NORMAL)
            val underline = styled.getSpans(0, styled.length, UnderlineSpan::class.java).single()
            check(styled.subSequence(styled.getSpanStart(underline), styled.getSpanEnd(underline)).toString() == "UnderlinedReef")
            val strike = styled.getSpans(0, styled.length, StrikethroughSpan::class.java).single()
            check(styled.subSequence(styled.getSpanStart(strike), styled.getSpanEnd(strike)).toString() == "StruckMarker")
            clickAccessibilityNode(activity.getString(R.string.close))
            multilingualFolio(activity, folio, after = "closing a styled EPUB footnote")
        }

        fun verticalLinkPosition(activity: Activity): PointF {
            val readyForPageTurn = Class.forName("${MainActivity::class.java.name}\$VerticalPublicationWebView")
                .getDeclaredMethod("getReadyForPageTurn").apply { isAccessible = true }
            val script = """(() => {
                if (!document.body || getComputedStyle(document.body).writingMode !== 'vertical-rl'
                    || !document.body.textContent.includes('脚注のあとの本文。')) return null;
                const link = Array.from(document.links).find(a => a.textContent === ${JSONObject.quote(linkLabel)});
                const area = link && Array.from(link.getClientRects()).find(r => r.width > 0 && r.height > 0
                    && r.right > 0 && r.bottom > 0 && r.left < innerWidth && r.top < innerHeight);
                return area ? [(Math.max(0, area.left) + Math.min(innerWidth, area.right)) / 2,
                    (Math.max(0, area.top) + Math.min(innerHeight, area.bottom)) / 2, innerWidth] : null;
            })()""".trimIndent()
            repeat(10) {
                val web = waitForReaderView(activity, "ready vertical footnote source", attempts = 300) { view ->
                    (view as? android.webkit.WebView)?.takeIf { it.url?.contains("/vertical-screen/") == true &&
                        activity.hasWindowFocus() && readyForPageTurn.invoke(it) == true }
                }
                val result = java.util.concurrent.atomic.AtomicReference<String?>()
                val rendered = CountDownLatch(1)
                runOnMainSync {
                    web.evaluateJavascript(script) { result.set(it); rendered.countDown() }
                }
                if (!rendered.await(5, TimeUnit.SECONDS)) return@repeat
                val value = result.get()
                if (value != null && value != "null") {
                    val geometry = JSONArray(value)
                    val screen = IntArray(2)
                    var width = 0
                    runOnMainSync { web.getLocationOnScreen(screen); width = web.width }
                    val scale = width / geometry.getDouble(2)
                    return PointF((screen[0] + geometry.getDouble(0) * scale).toFloat(),
                        (screen[1] + geometry.getDouble(1) * scale).toFloat())
                }
                SystemClock.sleep(100)
            }
            error("Styled footnote link was missing from the displayed vertical source")
        }

        fun tapLink(position: PointF) {
            val time = SystemClock.uptimeMillis()
            for (action in listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP)) {
                val event = MotionEvent.obtain(time, SystemClock.uptimeMillis(), action,
                    position.x, position.y, 0)
                event.source = InputDevice.SOURCE_TOUCHSCREEN
                try { check(uiAutomation.injectInputEvent(event, true)) } finally { event.recycle() }
            }
        }

        withResumedTestBook("Styled Footnote QA.epub", uniqueEpubFixture("mobile-rich-footnote.epub"), "OFF",
            ReaderLayout.SINGLE) { activity ->
            multilingualFolio(activity, 1)
            activateVisibleEpubLink(activity, linkLabel)
            verifyPanel(activity, 1)
            activateVisibleEpubLink(activity, linkLabel)
            waitForAccessibilityNode("PlainBefore") { it.isVisibleToUser }
            sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
            multilingualFolio(activity, 1)
            waitForAccessibilityNode("Horizontal source marker.") { it.isVisibleToUser }

            clickMultilingualControl(activity, R.string.next_page)
            multilingualFolio(activity, 2)
            val position = verticalLinkPosition(activity)
            tapLink(position)
            verifyPanel(activity, 2)
            check(verticalLinkPosition(activity) == position) { "Closing the footnote moved the vertical source" }
        }

        val fixedAsset = uniqueEpubFixture("mobile-rich-footnote-fixed.epub") { name, bytes ->
            if (name != "EPUB/chapter-1.xhtml") bytes else {
                // Keep a known touch target in the 480×640 fixture without relying on DOM queries.
                val source = bytes.toString(Charsets.UTF_8)
                val anchor = "<a epub:type=\"noteref\" href=\"notes.xhtml#styled-note\">"
                check(anchor in source)
                source.replace(anchor, anchor.dropLast(1) +
                    " style=\"position:absolute;display:block;left:48px;top:160px;width:384px;height:160px\">")
                    .toByteArray(Charsets.UTF_8)
            }
        }
        data class FixedViewport(val page: Int, val source: String, val bounds: Rect, val center: PointF, val scale: Float)

        withResumedTestBook("Styled Fixed Footnote QA.epub", fixedAsset, "OFF", ReaderLayout.SINGLE) { activity ->
            multilingualFolio(activity, 1)
            fun viewport() = waitForReaderView(activity, "fixed footnote viewport", attempts = 300) { view ->
                val web = view as? android.webkit.WebView ?: return@waitForReaderView null
                val source = web.url?.takeIf { it.endsWith("/chapter-1.xhtml") } ?: return@waitForReaderView null
                val page = web.parent as? FixedPublicationView ?: return@waitForReaderView null
                val bounds = Rect()
                val center = page.captureCenter() ?: return@waitForReaderView null
                if (!activity.hasWindowFocus() || web.progress != 100 ||
                    !web.getGlobalVisibleRect(bounds) || bounds.width() != web.width || bounds.height() != web.height) {
                    return@waitForReaderView null
                }
                val screen = IntArray(2).also(web::getLocationOnScreen)
                bounds.offsetTo(screen[0], screen[1])
                FixedViewport(page.originalPage, source, bounds, center, web.scaleX)
            }
            val original = viewport()
            check(original.scale == 1f)
            tapLink(PointF(original.bounds.exactCenterX(), original.bounds.top + original.bounds.height() * (240f / 640f)))
            verifyPanel(activity, 1)
            check(viewport() == original) { "Closing the footnote moved the fixed source" }
        }
    }

    private fun verifyStyledEpubLinkHighlight() {
        val label = "Return to reset"
        val fixture = uniqueEpubFixture("mobile-epub-emphasis.epub")
        withResumedTestBook("Styled Link QA.epub", fixture, "OFF", ReaderLayout.SINGLE, label,
            restoreLegacyTextViewport = true) { activity ->
            waitForAccessibilityNode(label) { it.text is Spanned }
            runOnMainSync {
                fun styledText(view: View): Spanned? {
                    val text = (view as? TextView)?.text
                    if (text is Spanned && text.contains(label)) return text
                    if (view is ViewGroup) {
                        for (index in 0 until view.childCount) {
                            styledText(view.getChildAt(index))?.let { return it }
                        }
                    }
                    return null
                }
                val text = checkNotNull(styledText(activity.findViewById(android.R.id.content)))
                check(!text.contains("CSS reset"))
                check(text.contains("Inline tilt"))
                val start = text.indexOf(label)
                val end = start + label.length
                val font = text.getSpans(start, end, StyleSpan::class.java)
                    .filter { text.getSpanStart(it) <= start && text.getSpanEnd(it) >= end }
                    .fold(0) { styles, span -> styles or span.style }
                check(font == android.graphics.Typeface.BOLD_ITALIC)
                check(text.getSpans(start, end, BackgroundColorSpan::class.java).any {
                    text.getSpanStart(it) == start && text.getSpanEnd(it) == end
                })
                check(text.getSpans(start, end, ClickableSpan::class.java).any {
                    text.getSpanStart(it) <= start && text.getSpanEnd(it) >= end
                })
            }
        }
    }

    private fun verifyLegacyVerticalResumeInReader() {
        withResumedTestBook("Migrated Vertical QA.epub", verticalBoundaryFixture(), "OFF", ReaderLayout.SINGLE,
            highlightedText = "汐", legacyPagination = true) { activity ->
            fun findWeb(view: View): android.webkit.WebView? {
                if (view is android.webkit.WebView) return view
                if (view is ViewGroup) {
                    for (index in 0 until view.childCount) {
                        findWeb(view.getChildAt(index))?.let { return it }
                    }
                }
                return null
            }
            val script = """
                (() => {
                    const ruby = document.querySelector('ruby');
                    if (!ruby) return false;
                    const mark = ruby.querySelector('.mark');
                    const annotation = ruby.querySelector('rt');
                    const beginning = ruby.querySelector('[data-source]');
                    if (!mark || !annotation || !beginning || annotation.textContent !== 'ちょうせき' ||
                        mark.textContent !== '汐' || beginning.textContent !== '潮') return false;
                    const source = Number(beginning.dataset.source);
                    if (Number(mark.dataset.source) !== source + 1) return false;
                    const range = document.createRange();
                    range.selectNodeContents(mark);
                    const selection = document.getSelection();
                    selection.removeAllRanges();
                    selection.addRange(range);
                    const selected = ${verticalSelectionScript};
                    selection.removeAllRanges();
                    return selected && selected[0] === source + 1 && selected[1] === source + 2;
                })()
            """.trimIndent()
            repeat(40) {
                val result = java.util.concurrent.atomic.AtomicReference<String>()
                val callback = java.util.concurrent.CountDownLatch(1)
                runOnMainSync {
                    val web = findWeb(activity.findViewById(android.R.id.content))
                    if (web == null) callback.countDown()
                    else web.evaluateJavascript(script) {
                        result.set(it)
                        callback.countDown()
                    }
                }
                if (callback.await(2, java.util.concurrent.TimeUnit.SECONDS) && result.get() == "true") {
                    return@withResumedTestBook
                }
                SystemClock.sleep(100)
            }
            error("Migrated reader did not display the original highlighted ruby text")
        }
    }

    private fun verifyTextSearchMarkInReader() {
        val startLabel = "Original shelf location"
        val query = "Beacón"
        val nextFragment = "o\u0301n"
        val continuation = "$nextFragment by the harbor gate."
        val excerptText = "Beac$continuation"
        val header = "$startLabel\n"
        val source = header + "x".repeat(1296 - header.length) + "$excerptText " +
            "y".repeat(1500) + " Beyond the match."
        withResumedTestBook("Search mark QA.txt", source.toByteArray(), "OFF", ReaderLayout.SINGLE) { activity ->
            fun click(label: String) {
                check(waitForAccessibilityNode(label) { it.isClickable }.performAction(AccessibilityNodeInfo.ACTION_CLICK))
            }
            waitForAccessibilityNode(startLabel) { it.text?.contains(startLabel) == true }
            click(activity.getString(R.string.reading_tools))
            click(activity.getString(R.string.find))
            waitForAccessibilityNode(activity.getString(R.string.find_in_book)) { it.text != null }
            val field = checkNotNull(editableAccessibilityNode(uiAutomation.rootInActiveWindow))
            check(field.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, query)
            }))
            click(activity.getString(R.string.find))
            val excerpt = waitForAccessibilityNode(excerptText) { it.text?.contains(excerptText) == true }
            var row: AccessibilityNodeInfo? = excerpt
            while (row != null && !row.isClickable) row = row.parent
            check(row?.performAction(AccessibilityNodeInfo.ACTION_CLICK) == true)
            val returnLabel = activity.getString(R.string.return_to_origin)
            waitForAccessibilityNode(returnLabel) { it.isClickable }
            fun visibleMatch(): String {
                val matchText = StringBuilder()
                runOnMainSync {
                    fun collect(view: View) {
                        val text = (view as? TextView)?.text
                        if (text is Spanned) {
                            val spans = text.getSpans(0, text.length, android.text.style.UnderlineSpan::class.java)
                            for (match in spans.sortedBy(text::getSpanStart)) {
                                val start = text.getSpanStart(match)
                                val end = text.getSpanEnd(match)
                                check(text.getSpans(start, end, BackgroundColorSpan::class.java).size == 1)
                                matchText.append(text.subSequence(start, end))
                            }
                        }
                        if (view is ViewGroup) for (index in 0 until view.childCount) {
                            collect(view.getChildAt(index))
                        }
                    }
                    collect(activity.findViewById(android.R.id.content))
                }
                return matchText.toString()
            }
            waitForAccessibilityNode("Beac") { it.text?.contains("Beac") == true }
            val firstFragment = visibleMatch()
            val expected = "Beac$nextFragment"
            check(firstFragment.isNotEmpty() && expected.startsWith(firstFragment)) { firstFragment }
            if (firstFragment != expected) {
                click(activity.getString(R.string.next_page))
                waitForIdleSync()
                check(firstFragment + visibleMatch() == expected)
            }
            click(returnLabel)
            waitForAccessibilityNode(startLabel) { it.text?.contains(startLabel) == true }
            check(visibleMatch().isEmpty())
        }
    }

    private fun assertReadingGuideControls(activity: Activity) {
        fun findGrip(node: AccessibilityNodeInfo?): AccessibilityNodeInfo? {
            if (node == null) return null
            if (node.className == "android.widget.SeekBar" && node.rangeInfo != null) return node
            for (index in 0 until node.childCount) {
                findGrip(node.getChild(index))?.let { return it }
            }
            return null
        }
        fun grip(): AccessibilityNodeInfo {
            repeat(40) {
                findGrip(uiAutomation.rootInActiveWindow)?.let { if (it.refresh()) return it }
                SystemClock.sleep(100)
            }
            error("Reading guide was not available in the reader")
        }
        fun assertPosition(expected: Float) {
            var actual = Float.NaN
            repeat(20) {
                actual = grip().rangeInfo.current
                if (kotlin.math.abs(actual - expected) < 0.001f) return
                SystemClock.sleep(100)
            }
            error("Expected guide position $expected, got $actual")
        }
        val bounds = Rect().also(grip()::getBoundsInScreen)
        val minSize = (48 * activity.resources.displayMetrics.density).toInt()
        check(bounds.width() >= minSize && bounds.height() >= minSize)
        val value = AccessibilityNodeInfo.ACTION_ARGUMENT_PROGRESS_VALUE
        val setProgress = AccessibilityNodeInfo.AccessibilityAction.ACTION_SET_PROGRESS.id
        check(grip().performAction(setProgress, Bundle().apply { putFloat(value, 0.68f) }))
        assertPosition(0.68f)
        check(!grip().performAction(setProgress, Bundle().apply { putFloat(value, Float.NaN) }))
        assertPosition(0.68f)
        check(grip().performAction(AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD))
        assertPosition(0.63f)
        setInTouchMode(false)
        check(grip().isFocused || grip().performAction(AccessibilityNodeInfo.ACTION_FOCUS))
        sendKeyDownUpSync(KeyEvent.KEYCODE_DPAD_DOWN)
        assertPosition(0.68f)
        sendKeyDownUpSync(KeyEvent.KEYCODE_DPAD_UP)
        assertPosition(0.63f)
        check(grip().performAction(setProgress, Bundle().apply { putFloat(value, 1f) }))
        assertPosition(1f)
        check(grip().actionList.none { it.id == AccessibilityNodeInfo.ACTION_SCROLL_FORWARD })
        check(grip().performAction(setProgress, Bundle().apply { putFloat(value, 0f) }))
        assertPosition(0f)
        check(grip().actionList.none { it.id == AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD })

        grip().getBoundsInScreen(bounds)
        val start = SystemClock.uptimeMillis()
        fun touch(action: Int, distance: Int) {
            val event = MotionEvent.obtain(start, SystemClock.uptimeMillis(), action,
                bounds.exactCenterX(), bounds.exactCenterY() + distance, 0)
            try { sendPointerSync(event) } finally { event.recycle() }
        }
        touch(MotionEvent.ACTION_DOWN, 0)
        touch(MotionEvent.ACTION_MOVE, minSize)
        touch(MotionEvent.ACTION_UP, minSize * 2)
        waitForIdleSync()
        check(grip().rangeInfo.current > 0f) { "Dragging did not move the reading guide" }
    }

    private fun verifyImportAndResume(name: String, folder: File) {
        val text = "第一章 港口\n" + "海岸潮汐。\n".repeat(500) + "END"
        val book = Library(targetContext, name, folder).use { library ->
            val bytes = text.toByteArray()
            fun concurrentImport(filename: String): Book {
                val workers = Executors.newSingleThreadExecutor()
                val barrier = CyclicBarrier(2)
                fun input() = object : ByteArrayInputStream(bytes) {
                    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
                        val count = super.read(buffer, offset, length)
                        if (count == -1) barrier.await(10, TimeUnit.SECONDS)
                        return count
                    }
                }
                return try {
                    val other = workers.submit<Book> {
                        Library(targetContext, name, folder).use { it.importBook(filename, input()) }
                    }
                    library.importBook(filename, input()).also {
                        check(other.get(10, TimeUnit.SECONDS) == it)
                        check(library.file(it).readBytes().contentEquals(bytes))
                    }
                } finally {
                    workers.shutdownNow()
                    workers.awaitTermination(10, TimeUnit.SECONDS)
                }
            }
            library.writableDatabase
            val imported = concurrentImport("潮汐.txt")
            val duplicate = library.importBook("改名.txt", text.byteInputStream())
            check(duplicate.id == imported.id)
            check(library.books().single().title == "潮汐")
            NativeDocument.open(library.file(imported)).use { document ->
                check(document.pageCount > 1)
                check((0 until document.pageCount).joinToString("") { document.text(it)!! } == text)
            }
            library.setPosition(imported.id, 1)
            library.setFavorite(imported.id, true)
            library.saveMark(imported.id, 1, "")
            library.saveMark(imported.id, 1, "Return to the harbor")
            NativeDocument.open(library.file(imported)).use { doc ->
                val body = checkNotNull(doc.text(1))
                val start = body.indexOf("海岸")
                check(start >= 0)
                library.saveHighlight(imported.id, 1, start, start + 2, body)
                library.saveHighlight(imported.id, 1, start, start + 2, body)
                check(library.highlights(imported.id, 1).size == 1)
            }
            val saved = library.books().single()
            check(library.file(saved).delete())
            check(concurrentImport("改名.txt") == saved)
            check(library.books().single() == saved)
            check(library.marks(saved.id) == listOf(PageMark(1, "Return to the harbor")))
            check(library.highlights(saved.id, 1).size == 1)
            val rejected = listOf(
                Triple("empty.txt", byteArrayOf(), R.string.document_empty),
                Triple("blank.txt", " \t\n".toByteArray(), R.string.document_empty),
                Triple("unknown.txt", byteArrayOf(0, 1, 2), R.string.document_unsupported)
            )
            for ((filename, data, expected) in rejected) {
                val failure = runCatching { library.importBook(filename, data.inputStream()) }.exceptionOrNull()
                check(failure is DocumentReadFailure && failure.messageResource == expected) { failure.toString() }
            }
            check(library.file(imported).parentFile?.listFiles()?.none { it.name.endsWith(".partial") } == true)
            val oversized = File(folder, "oversized-text.txt")
            try {
                java.io.RandomAccessFile(oversized, "rw").use { it.setLength(64L * 1024 * 1024 + 1) }
                val failure = runCatching { NativeDocument.open(oversized).close() }.exceptionOrNull()
                check(failure is DocumentReadFailure && failure.messageResource == R.string.document_text_limit)
            } finally {
                oversized.delete()
            }
            check(library.books().size == 1)
            imported
        }
        Library(targetContext, name, folder).use {
            val saved = it.books().single()
            check(saved.id == book.id && saved.page == 1 && saved.favorite && saved.opened > 0)
            check(it.marks(saved.id) == listOf(PageMark(1, "Return to the harbor")))
            it.deleteMark(saved.id, 1)
            check(it.marks(saved.id).isEmpty())
            val highlight = it.highlights(saved.id, 1).single()
            NativeDocument.open(it.file(saved)).use { doc ->
                check(highlight.matches(checkNotNull(doc.text(1))))
                check(!highlight.matches("No match"))
            }
            it.deleteHighlight(saved.id, highlight)
            check(it.highlights(saved.id).isEmpty())
        }
    }

    private fun verifyEncodingAnnotationMigration() {
        val name = "encoding-marks-${UUID.randomUUID()}.db"
        val folder = File(targetContext.cacheDir, name)
        val source = ("éZ".repeat(1600) + "END").toByteArray(TextEncoding.WINDOWS1252.charset)
        try {
            Library(targetContext, name, folder).use { store ->
                val book = store.importBook("encoding-annotations.txt", source.inputStream())
                val file = store.file(book)
                NativeDocument.open(file, encodingOverride = TextEncoding.WINDOWS1252).use { before ->
                    NativeDocument.open(file, encodingOverride = TextEncoding.GB18030).use { after ->
                        store.saveMark(book.id, 0, "first", 0)
                        store.saveMark(book.id, 1, "second", 1300)
                        store.saveHighlight(book.id, 0, 1299, 1300, checkNotNull(before.text(0)))
                        store.saveHighlightNote(book.id, store.highlightEntries(book.id).single(), "TXT selection note")
                        store.setTextEncoding(book.id, TextEncoding.WINDOWS1252.name, 2, 2600)
                        store.markFinished(book.id)
                        check(store.startReread(book.id))
                        store.remapTextEncoding(book.id, TextEncoding.GB18030.name, before, after, 0, 650)
                        val marks = store.marks(book.id)
                        check(marks.map { it.page } == listOf(0, 0))
                        check(marks.map { it.sourceOffset } == listOf(0, 650))
                        check(marks.map { it.note } == listOf("first", "second"))
                        val highlight = store.highlights(book.id).single()
                        check(highlight.start == 649 && highlight.end == 650 && highlight.matches(checkNotNull(after.text(0))))
                        check(store.highlightEntries(book.id).single().note == "TXT selection note")
                        check(store.cancelReread(book.id))
                        check(store.books().first { it.id == book.id }.sourceOffset == 1300)
                        val exported = ReadingExchange.export(store)
                        val plan = ReadingExchange.prepare(exported.bytes.inputStream(), store)
                        check(plan.changes.single().marks.map { it.sourceOffset } == listOf(0, 650))
                        check(plan.changes.single().highlightNotes[highlight] == "TXT selection note")
                        store.saveHighlightNote(book.id, store.highlightEntries(book.id).single(), "Edited local note")
                        store.applyExchange(plan.changes, plan.shelves, plan.manualOrder)
                        check(store.highlightEntries(book.id).single().note == "Edited local note")
                        check(store.marks(book.id) == marks)
                        store.deleteMark(book.id, marks.last().page, marks.last().slot)
                        check(store.marks(book.id).single().note == "first")
                    }
                }
            }
        } finally {
            targetContext.deleteDatabase(name)
            folder.deleteRecursively()
        }
    }

    private fun verifyCrossPageTxtHighlight(): String? {
        var report: String? = null
        val name = "cross-page-txt-${UUID.randomUUID()}.db"
        val folder = File(targetContext.cacheDir, name)
        val original = "éZ".repeat(1600)
        try {
            Library(targetContext, name, folder).use { store ->
                val book = store.importBook("cross-page.txt", original.toByteArray(TextEncoding.WINDOWS1252.charset).inputStream())
                store.setTextEncoding(book.id, TextEncoding.WINDOWS1252.name, 0, 0)
                NativeDocument.open(store.file(book), encodingOverride = TextEncoding.WINDOWS1252).use { before ->
                    val boundary = checkNotNull(before.sourceOffset(1))
                    val range = (boundary - 4) until (boundary + 6)
                    val quote = original.substring(range)
                    val output = JSONObject(ReadingExchange.export(store).bytes.toString(Charsets.UTF_8))
                    val position = JSONObject().put("offset", range.first).put("end", range.last + 1).put("encoding", "windows-1252")
                    output.put("annotations", org.json.JSONArray().put(JSONObject().put("id", 1).put("bookId", book.id)
                        .put("position", position.toString()).put("quotation", quote).put("note", "One note across pages")
                        .put("updatedAt", 0).put("highlight", "amber")))
                    val plan = ReadingExchange.prepare(output.toString().byteInputStream(), store)
                    check(plan.unmapped == 0)
                    repeat(2) { store.applyExchange(plan.changes) }
                    val entry = store.highlightEntries(book.id).single()
                    check(entry.segments.map(TextHighlight::page) == listOf(0, 1))
                    check(entry.quote == quote && entry.note == "One note across pages")
                    // Keep the original single-highlight fixture for older callers. The
                    // dedicated round trip also carries one page note on each side.
                    val pageNotes = if (crossPageTxtExchange) listOf(
                        PageMark(0, "独立页笔记 🌊", boundary - 12, bookmarked = false),
                        PageMark(1, "书签与页笔记 ⚓", boundary + 12, bookmarked = true)
                    ) else emptyList()
                    for (mark in pageNotes) {
                        store.saveMark(book.id, mark.page, mark.note, mark.sourceOffset, bookmarked = mark.bookmarked)
                    }
                    check(store.marks(book.id) == pageNotes)
                    fun verifyPackage(bytes: ByteArray) {
                        val data = JSONObject(bytes.toString(Charsets.UTF_8))
                        val annotations = data.getJSONArray("annotations")
                        val bookmarks = data.getJSONArray("bookmarks")
                        check(annotations.length() == 1 + pageNotes.size)
                        check(bookmarks.length() == pageNotes.count { it.bookmarked })
                        fun anchor(row: JSONObject): JSONObject {
                            check(row.getString("bookId") == book.id)
                            return JSONObject(row.getString("position")).also {
                                check(it.getString("encoding") == "windows-1252")
                            }
                        }
                        val rows = (0 until annotations.length()).map { annotations.getJSONObject(it) }
                        val highlight = rows.single { it.getString("quotation") == quote }
                        check(highlight.getString("note") == entry.note && highlight.getString("highlight") == "amber")
                        val selection = anchor(highlight)
                        check(selection.getInt("offset") == range.first && selection.getInt("end") == range.last + 1)
                        for (mark in pageNotes) {
                            val row = rows.single { it.getString("note") == mark.note }
                            check(row.getString("quotation").isEmpty() && row.getString("highlight") == "none")
                            check(anchor(row).getInt("offset") == mark.sourceOffset)
                            if (mark.bookmarked) check(anchor(bookmarks.getJSONObject(0)).getInt("offset") == mark.sourceOffset)
                        }
                    }
                    val reexported = ReadingExchange.export(store)
                    check(reexported.omitted == 0)
                    verifyPackage(reexported.bytes)
                    if (keepExchangeFixture) {
                        File(targetContext.cacheDir, "cross-page-txt-android.json").writeBytes(reexported.bytes)
                        File(targetContext.cacheDir, "cross-page-txt-android.txt").writeBytes(store.file(book).readBytes())
                    }
                    if (crossPageTxtExchange) {
                        val encode = { bytes: ByteArray -> android.util.Base64.encodeToString(bytes, android.util.Base64.NO_WRAP) }
                        report = "CROSS_PAGE_TXT ${encode(store.file(book).readBytes())}\nCROSS_PAGE_JSON ${encode(reexported.bytes)}"
                    }
                    if (verifyIOSCrossPageTxt || crossPageTxtReturn != null) {
                        val input = crossPageTxtReturn?.let {
                            android.util.Base64.decode(it, android.util.Base64.NO_WRAP)
                        } ?: File(targetContext.cacheDir, "cross-page-txt-ios.json").readBytes()
                        verifyPackage(input)
                        // Import into an empty annotation set. A merge with Android's
                        // own export could otherwise pass even when iOS lost a mark.
                        store.deleteHighlightEntry(book.id, entry)
                        for (mark in pageNotes) store.deleteMark(book.id, mark.page, mark.slot)
                        check(store.highlightEntries(book.id).isEmpty() && store.marks(book.id).isEmpty())
                        val fromIOS = input.inputStream().use { ReadingExchange.prepare(it, store) }
                        check(fromIOS.matched == 1 && fromIOS.unmapped == 0)
                        check(fromIOS.changes.single().highlightGroups.single() == entry)
                        check(fromIOS.changes.single().marks.sortedBy { it.page } == pageNotes)
                        repeat(2) {
                            store.applyExchange(fromIOS.changes)
                            check(store.highlightEntries(book.id).single() == entry)
                            check(store.marks(book.id) == pageNotes)
                        }
                        val returned = ReadingExchange.export(store)
                        check(returned.omitted == 0)
                        verifyPackage(returned.bytes)
                        if (crossPageTxtExchange) report = "PASS: iOS round trip restored both segments and one annotation" +
                            "; page notes=2, bookmarks=1, repeated import into cleared library"
                    }
                    NativeDocument.open(store.file(book), encodingOverride = TextEncoding.GB18030).use { after ->
                        store.remapTextEncoding(book.id, TextEncoding.GB18030.name, before, after, 0, 0)
                        val moved = store.highlightEntries(book.id).single()
                        check(moved.note == entry.note && moved.segments.all { it.matches(checkNotNull(after.text(it.page))) })
                    }
                }
            }
        } finally {
            targetContext.deleteDatabase(name)
            folder.deleteRecursively()
        }
        return report
    }

    private fun verifyTextEncoding(name: String, folder: File) {
        val text = "CaféZ ".repeat(700) + "MARKER"
        val source = text.toByteArray(TextEncoding.WINDOWS1252.charset)
        Library(targetContext, name, folder).use { library ->
            val hkscs = byteArrayOf(-83, -69, -76, -28, -99, -14, -92, -70, -91, 105,
                -88, -93, -112, 104, -90, 114, -95, 67)
            val hongKong = library.importBook("Hong Kong HKSCS.txt", hkscs.inputStream())
            library.setPosition(hongKong.id, 0, reopened = true)
            library.setTextEncoding(hongKong.id, TextEncoding.BIG5_HKSCS.name, 0, 2)
            val restored = library.books().single { it.id == hongKong.id }
            NativeDocument.open(library.file(restored), restored).use { document ->
                check(document.plainTextSource == "香港𨋢內可見邨字。" && restored.sourceOffset == 2)
            }
            val export = JSONObject(ReadingExchange.export(library).bytes.toString(Charsets.UTF_8))
            val positions = export.getJSONArray("readingPositions")
            check((0 until positions.length()).none { positions.getJSONObject(it).optString("bookId") == hongKong.id }) {
                "Windows v1 export included a TXT anchor requiring the HKSCS decoder"
            }
            val book = library.importBook("encoding.txt", source.inputStream())
            val file = library.file(book)
            check(runCatching { NativeDocument.open(file, encodingOverride = TextEncoding.UTF8) }.isFailure)
            NativeDocument.open(file, encodingOverride = TextEncoding.WINDOWS1252).use { west ->
                NativeDocument.open(file, encodingOverride = TextEncoding.GB18030).use { gb ->
                    val original = text.indexOf("MARKER")
                    val gbText = (0 until gb.pageCount).joinToString("") { gb.text(it).orEmpty() }
                    val changed = gbText.indexOf("MARKER")
                    check(changed >= 0 && original != changed)
                    check(gb.remapTextOffset(west, original) == changed)
                    val page = checkNotNull(west.pageAtOffset(original))
                    library.setTextEncoding(book.id, TextEncoding.WINDOWS1252.name, page, original)
                    val reopened = library.books().single { it.id == book.id }
                    check(reopened.textEncodingOverride == TextEncoding.WINDOWS1252.name && reopened.sourceOffset == original)
                }
            }
        }
    }

    private fun verifyPreviewImport(folder: File) {
        val name = "preview-import-${UUID.randomUUID()}.db"
        val file = File(folder, "encoded-preview.txt")
        file.writeBytes("CaféZ preview marker. ".repeat(300).toByteArray(TextEncoding.WINDOWS1252.charset))
        try {
            Library(targetContext, name, File(folder, "preview-books")).use { library ->
                NativeDocument.open(file, encodingOverride = TextEncoding.WINDOWS1252).use { preview ->
                    check(library.books().isEmpty())
                    val page = 2
                    val offset = checkNotNull(preview.sourceOffset(page))
                    val origin = ReaderOrigin(page, offset, continuousFraction = .23f, continuousOffset = 140,
                        continuousWidth = 676, continuousTypography = "serif", continuousTextOffset = offset + 70)
                    val imported = file.inputStream().use {
                        library.importPreview(file.name, it, preview, page, offset, TextEncoding.WINDOWS1252, origin)
                    }
                    check(imported.opened > 0 && library.books().single() == imported)
                    check(imported.textEncodingOverride == TextEncoding.WINDOWS1252.name)
                    check(imported.page == page && imported.sourceOffset == offset)
                    check(library.readerViewport(imported.id, page, offset) == origin)
                    check(library.readerViewport(imported.id, page, offset + 1) == null)
                    check(library.file(imported).readBytes().contentEquals(file.readBytes()))
                    NativeDocument.open(library.file(imported), imported).use { reopened ->
                        check(reopened.text(page) == preview.text(page))
                    }
                    val duplicate = file.inputStream().use {
                        library.importPreview(file.name, it, preview, 0, 0, TextEncoding.WINDOWS1252)
                    }
                    check(duplicate == imported && library.books().single() == imported)
                }
            }
            val viewport = FixedReaderViewport(2.3f, mapOf(1 to PointF(.31f, .72f)), .17f)
            val files = File(folder, "preview-books")
            val ids = Library(targetContext, name, files).use { library ->
                listOf("mobile-fixed-epub.epub", "harbor-notes.pdf", "harbor-notes.azw4", "harbor-notes.cbz").map { fixture ->
                    val publication = File(folder, "preview-$fixture")
                    context.assets.open(fixture).use { input -> publication.outputStream().use(input::copyTo) }
                    NativeDocument.open(publication).use { preview ->
                        publication.inputStream().use {
                            library.importPreview(publication.name, it, preview, 1, null,
                                TextEncoding.AUTOMATIC, ReaderOrigin(1, null, fixedViewport = viewport)).id
                        }
                    }
                }
            }
            Library(targetContext, name, files).use { library ->
                ids.forEach { id ->
                    check(library.publicationViewport(id, 1, null) == viewport)
                    check(library.publicationViewport(id, 0, null) == null)
                    check(library.publicationViewport(id, 1, 12) == null)
                }
            }
        } finally {
            targetContext.deleteDatabase(name)
        }
    }

    private fun chooseVisibleReaderOption(label: String, automation: android.app.UiAutomation = uiAutomation) {
        fun scroll(node: AccessibilityNodeInfo?): Boolean {
            if (node == null) return false
            if (node.isScrollable && node.performAction(AccessibilityNodeInfo.ACTION_SCROLL_FORWARD)) return true
            return (0 until node.childCount).any { scroll(node.getChild(it)) }
        }
        repeat(12) {
            val window = automation.rootInActiveWindow
            val choice = window?.findAccessibilityNodeInfosByText(label)
                ?.firstOrNull { it.isVisibleToUser && it.text?.toString() == label }
            if (choice != null) {
                if (choice.performAction(AccessibilityNodeInfo.ACTION_CLICK)) return
                val bounds = Rect().apply { choice.getBoundsInScreen(this) }
                if (!bounds.isEmpty) {
                    val down = SystemClock.uptimeMillis()
                    for (action in listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP)) {
                        val event = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action,
                            bounds.exactCenterX(), bounds.exactCenterY(), 0)
                        event.source = InputDevice.SOURCE_TOUCHSCREEN
                        try { check(automation.injectInputEvent(event, true)) } finally { event.recycle() }
                    }
                    return
                }
            }
            scroll(window)
            SystemClock.sleep(400)
        }
        error("Missing reader choice $label")
    }

    private fun <T> waitForReaderView(
        activity: Activity, expected: String = "measured reader view", attempts: Int = 100, predicate: (View) -> T?
    ): T {
        repeat(attempts) {
            var found: T? = null
            runOnMainSync {
                fun walk(view: View): T? {
                    if (view.isShown) predicate(view)?.let { return it }
                    if (view is ViewGroup) for (index in 0 until view.childCount) {
                        walk(view.getChildAt(index))?.let { return it }
                    }
                    return null
                }
                found = walk(activity.findViewById(android.R.id.content))
            }
            found?.let { return it }
            SystemClock.sleep(100)
        }
        var state = ""
        runOnMainSync {
            val controls = mutableListOf<String>()
            fun collect(view: View) {
                if (!view.isShown) return
                if (view.isClickable) {
                    val label = view.contentDescription ?: (view as? TextView)?.text
                    if (!label.isNullOrBlank()) controls.add("${label.toString().lineSequence().first()} (enabled=${view.isEnabled})")
                }
                if (view is ViewGroup) for (index in 0 until view.childCount) collect(view.getChildAt(index))
            }
            collect(activity.findViewById(android.R.id.content))
            state = "windowFocus=${activity.hasWindowFocus()}, controls=${controls.take(24)}"
        }
        error("Timed out waiting for $expected: $state")
    }

    private fun probeMultilingualBig5(): String {
        val asset = "multilingual/zh-hant-big5.txt"
        val file = "Big5 Reader Probe QA.txt"
        val expected = "繁體中文舊編碼起點。"
        var result = ""
        var id: String? = null
        try {
            val bytes = context.assets.open(asset).use { it.readBytes() }
            withResumedTestBook(file, bytes, "OFF", ReaderLayout.SINGLE) { activity ->
                Library(targetContext).use { library ->
                    val book = library.books().single { it.title == file.substringBeforeLast('.') }
                    id = book.id
                    NativeDocument.open(library.file(book), book).use { doc ->
                        val displayed = waitForReaderView(activity) { view ->
                            (view as? TextView)?.takeIf { it.isTextSelectable && it.length() > 20 && it.layout != null }
                                ?.text?.toString()
                        }
                        result = "Big5 TXT probe: automatic=${doc.textEncoding}; expected opening rendered=${expected in displayed}"
                    }
                }
            }
        } finally {
            id?.let { targetContext.getSharedPreferences("measured_folios", Context.MODE_PRIVATE).edit().remove(it).commit() }
        }
        return result
    }

    private fun verifyMultilingualReaders(selector: String): String {
        val directionVariants = selector == "direction"
        val horizontalSelection = selector == "horizontal-selection"
        val manifestName = if (directionVariants) "direction-manifest.json" else "manifest.json"
        val manifest = context.assets.open("multilingual/$manifestName").bufferedReader().use { org.json.JSONArray(it.readText()) }
        val samples = (0 until manifest.length()).map(manifest::getJSONObject)
            .filter {
                val name = it.getString("name")
                directionVariants || selector == "all" || selector == name ||
                    horizontalSelection && name in setOf("en", "ar-rtl")
            }
        val formats = if (directionVariants) listOf("epub")
            else listOf("txt", "epub").filter { multilingualFormat == null || multilingualFormat == it }
        check(samples.isNotEmpty()) { "Unknown reader sample $selector" }
        check(formats.isNotEmpty()) { "Unknown reader format $multilingualFormat" }
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val sizeKey = ReaderDisplaySettings.FONT_SIZE_KEY
        val originalSize = settings.all[sizeKey] as? Int
        val reports = mutableListOf<String>()
        try {
            check(settings.edit().putInt(sizeKey, 21).commit())
            if (selector == "all") {
                verifyUnambiguousLegacyMultilingualEncodings()
                verifyShortTraditionalAndSimplifiedChinese()
                verifyManualTextEncoding(TextEncoding.BIG5_HKSCS, "香港𨋢內可見邨字。")
                verifyManualTextEncoding(TextEncoding.EUC_KR, "항구의 오래된 도서관.")
                verifyManualTextEncoding(TextEncoding.WINDOWS1256, "خاتمة سجل الميناء SeaReader B12.", arabic = true)
            }
            for (sample in samples) for (extension in formats) {
                val name = sample.getString("name")
                if (horizontalSelection && extension != (if (name == "en") "txt" else "epub")) continue
                val result = runCatching {
                    val reading = verifyMultilingualReader(sample, extension, verifySearch = selector == "all" || directionVariants)
                    if (directionVariants) {
                        verifyVerticalSelectionAtPageEdge(name, sample.getString("epub_writing"), forwardOnLeft = false)
                        "$reading, selection dismissed before page turn"
                    } else if (horizontalSelection) {
                        verifyHorizontalSelectionAtPageEdge(sample, extension)
                        "$reading, selection dismissed before page turn"
                    } else reading
                }
                val report = if (result.isSuccess) "PASS: $name.$extension ${result.getOrThrow()}"
                    else "FAIL: $name.$extension ${result.exceptionOrNull()?.stackTraceToString()}"
                reports.add(report)
                sendStatus(1, Bundle().apply { putString("stream", "\n$report\n") })
            }
            if (directionVariants) for ((name, verticalFirst) in listOf(
                "ja-mixed-default.epub" to false, "ja-mixed-vertical-first.epub" to true
            )) {
                val result = runCatching { verifyMixedDefaultDirection(name, verticalFirst) }
                val report = result.fold({ "PASS: $name $it" },
                    { "FAIL: $name ${it.stackTraceToString()}" })
                reports.add(report)
                sendStatus(1, Bundle().apply { putString("stream", "\n$report\n") })
                if (argumentsForMixedFacing) {
                    val facing = runCatching { verifyMixedDefaultDirection(name, verticalFirst, facing = true) }
                    val facingReport = facing.fold({ "PASS: facing $name $it" },
                        { "FAIL: facing $name ${it.stackTraceToString()}" })
                    reports.add(facingReport)
                    sendStatus(1, Bundle().apply { putString("stream", "\n$facingReport\n") })
                }
            }
        } finally {
            val edit = settings.edit()
            if (originalSize == null) edit.remove(sizeKey) else edit.putInt(sizeKey, originalSize)
            edit.commit()
        }
        check(reports.all { it.startsWith("PASS:") }) { reports.filter { it.startsWith("FAIL:") }.joinToString("\n") }
        return "PASS: ${reports.size} multilingual TXT and EPUB reader sessions"
    }

    private fun verifyPageScrubber(activity: Activity, opening: Int, ending: Int, showEnding: () -> Unit) {
        check(ending > opening)
        fun draftLastPage(useTouch: Boolean) {
            clickAccessibilityNode(activity.getString(R.string.page_of_count, opening.toString(), ending))
            val slider = waitForAccessibilityNode(activity.getString(R.string.reader_page_scrubber)) {
                it.isEnabled && it.className == "android.widget.SeekBar"
            }
            val range = checkNotNull(slider.rangeInfo)
            check(range.min == 1f && range.max == ending.toFloat() && range.current == opening.toFloat())
            if (useTouch) {
                val bounds = Rect().also(slider::getBoundsInScreen)
                val endX = if (activity.resources.configuration.layoutDirection == View.LAYOUT_DIRECTION_RTL)
                    bounds.left + 2 else bounds.right - 2
                val command = "input touchscreen swipe ${bounds.centerX()} ${bounds.centerY()} $endX ${bounds.centerY()} 350"
                android.os.ParcelFileDescriptor.AutoCloseInputStream(uiAutomation.executeShellCommand(command)).use { it.readBytes() }
            } else {
                check(slider.performAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_SET_PROGRESS.id, Bundle().apply {
                    putFloat(AccessibilityNodeInfo.ACTION_ARGUMENT_PROGRESS_VALUE, ending.toFloat())
                }))
            }
            val drafted = if (useTouch) {
                waitForAccessibilityNode(activity.getString(R.string.reader_page_scrubber)) {
                    (it.rangeInfo?.current ?: 0f) >= maxOf(opening + 1, ending - 1).toFloat()
                }.rangeInfo.current.toInt()
            } else ending
            waitForAccessibilityNode(activity.getString(R.string.page_number)) {
                it.isEditable && it.text?.toString() == drafted.toString()
            }
        }

        draftLastPage(useTouch = true)
        clickAccessibilityNode(activity.getString(R.string.cancel))
        multilingualFolio(activity, opening, after = "cancelling a page-slider draft")
        draftLastPage(useTouch = false)
        clickAccessibilityNode(activity.getString(R.string.go))
        multilingualFolio(activity, ending, after = "confirming a page-slider draft")
        showEnding()
        clickMultilingualControl(activity, R.string.return_to_origin)
        multilingualFolio(activity, opening, after = "returning from a page-slider jump")
    }

    private fun verifyUnambiguousLegacyMultilingualEncodings() {
        val fixture = File.createTempFile("multilingual-legacy-", ".txt", targetContext.cacheDir)
        try {
            val gb = "图书馆沿海阅读码头的记录。"
            val shift = "日本語を読みます。\n片仮名: ｶ\n"
            for ((mode, text) in listOf(TextEncoding.GB18030 to gb, TextEncoding.SHIFT_JIS to shift)) {
                fixture.writeBytes(text.toByteArray(mode.charset))
                NativeDocument.open(fixture).use { doc ->
                    check(doc.textEncoding == mode.charset.name().lowercase() && doc.plainTextSource == text)
                }
            }
        } finally {
            fixture.delete()
        }
    }

    private fun verifyShortTraditionalAndSimplifiedChinese() {
        val samples = listOf(
            TextEncoding.BIG5 to "臺灣圖書館舊藏書目。",
            TextEncoding.GB18030 to "台湾图书馆旧藏书目。",
        )
        for ((mode, expected) in samples) {
            val name = "Short ${mode.name} QA.txt"
            withResumedTestBook(name, expected.toByteArray(mode.charset), "OFF", ReaderLayout.SINGLE) { activity ->
                Library(targetContext).use { library ->
                    val book = library.books().single { it.title == name.substringBeforeLast('.') }
                    NativeDocument.open(library.file(book), book).use { document ->
                        check(document.textEncoding == mode.charset.name().lowercase() && document.plainTextSource == expected) {
                            "$name resolved as ${document.textEncoding}: ${document.plainTextSource}"
                        }
                    }
                }
                multilingualText(activity, expected)
            }
            sendStatus(1, Bundle().apply { putString("stream", "\nPASS: short ${mode.name} TXT decoded and rendered exactly\n") })
        }
    }

    private fun verifyManualTextEncoding(mode: TextEncoding, expected: String, arabic: Boolean = false) {
        val title = "${mode.name} Encoding Menu QA"
        val displayName = checkNotNull(mode.charsetName)
        check(mode.charset.newEncoder().canEncode(expected))
        withResumedTestBook("$title.txt", expected.toByteArray(mode.charset), "OFF", ReaderLayout.SINGLE) { activity ->
            Library(targetContext).use { library ->
                val book = library.books().single { it.title == title }
                val originalEncoding = NativeDocument.open(library.file(book), book).use { document ->
                    checkNotNull(document.textEncoding).uppercase(java.util.Locale.ROOT)
                }
                multilingualFolio(activity)
                clickMultilingualControl(activity, R.string.reading_tools)
                clickMultilingualControl(activity, R.string.layout)
                chooseVisibleReaderOption(activity.getString(R.string.encoding_current, originalEncoding))
                chooseVisibleReaderOption(activity.getString(mode.titleResource))
                multilingualText(activity, expected, verifyArabic = arabic)

                runOnMainSync { activity.finish() }
                waitForIdleSync()
                val reopened = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                try {
                    multilingualText(reopened, expected, verifyArabic = arabic)
                    check(library.books().single { it.id == book.id }.textEncodingOverride == mode.name)
                    val export = JSONObject(ReadingExchange.export(library).bytes.toString(Charsets.UTF_8))
                    val positions = export.getJSONArray("readingPositions")
                    val anchor = (0 until positions.length()).map(positions::getJSONObject)
                        .singleOrNull { it.getString("bookId") == book.id }
                    if (mode == TextEncoding.BIG5_HKSCS) {
                        check(anchor == null) { "Windows v1 export included a TXT anchor requiring HKSCS" }
                    } else {
                        val location = JSONObject(checkNotNull(anchor).getString("position"))
                        check(location.getString("encoding") == mode.charset.name().lowercase())
                        check(location.getInt("offset") == 0)
                    }
                } finally {
                    runOnMainSync { reopened.finish() }
                    waitForIdleSync()
                }
            }
        }
        sendStatus(1, Bundle().apply { putString("stream", "\nPASS: $displayName selected in Layout and rendered after reopening\n") })
    }

    private fun multilingualFolio(
        activity: Activity, desired: Int? = null, after: String = "navigation", attempts: Int = 100
    ): Pair<Int, Int> =
        waitForReaderView(activity, "folio ${desired ?: "with its total"} after $after", attempts = attempts) { view ->
            val text = (view as? TextView)?.text ?: return@waitForReaderView null
            val match = Regex("^(\\d+) / (\\d+)").find(text) ?: return@waitForReaderView null
            val (position, count) = match.destructured
            (position.toInt() to count.toInt()).takeIf { desired == null || it.first == desired }
        }

    private fun clickMultilingualControl(activity: Activity, resource: Int) {
        val label = activity.getString(resource)
        val button = waitForReaderView(activity, "reader control '$label'") { view ->
            view.takeIf {
                activity.hasWindowFocus() && it.isEnabled && it.isClickable && ((it as? TextView)?.text?.toString() == label ||
                    it.contentDescription?.startsWith(label) == true)
            }
        }
        var clicked = false
        runOnMainSync { clicked = button.performClick() }
        check(clicked) { label }
    }

    private data class ReaderLineGeometry(
        val direction: Int, val latinLeftToRight: Boolean, val left: Float, val right: Float, val width: Int
    )

    private fun onReaderSide(activity: Activity, view: View, right: Boolean?): Boolean {
        if (right == null) return true
        val bounds = Rect()
        if (!view.getGlobalVisibleRect(bounds) || bounds.isEmpty) return false
        return (bounds.centerX() > activity.window.decorView.width / 2) == right
    }

    private fun multilingualText(activity: Activity, marker: String, verifyArabic: Boolean = false, right: Boolean? = null): String {
        val geometry = waitForReaderView(activity) { view ->
            val text = view as? TextView ?: return@waitForReaderView null
            if (!text.isTextSelectable || text.layout == null || !onReaderSide(activity, text, right)) return@waitForReaderView null
            val at = text.text.indexOf(marker)
            if (at < 0) return@waitForReaderView null
            val layout = text.layout
            val line = layout.getLineForOffset(at)
            val latin = if (verifyArabic) text.text.indexOf("SeaReader B12") else -1
            ReaderLineGeometry(layout.getParagraphDirection(line), latin >= 0 && !layout.isRtlCharAt(latin),
                layout.getLineLeft(line), layout.getLineRight(line), layout.width)
        }
        if (!verifyArabic) return ""
        check(geometry.direction == -1 && geometry.latinLeftToRight && geometry.left > 0 &&
            kotlin.math.abs(geometry.right - geometry.width) <= 1f) { "Unexpected Arabic line geometry: $geometry" }
        return ", Arabic line ${geometry.left}..${geometry.right} of ${geometry.width}px"
    }

    private fun multilingualVertical(
        activity: Activity, marker: String, verifyAnnotations: Boolean = true, writing: String = "vertical-rl",
        right: Boolean? = null, verifySearchMark: Boolean? = null, languageTag: String? = null,
        quotedLanguage: Boolean = false
    ) {
        val quoted = JSONObject.quote(marker)
        val script = """
            (() => {
               const ruby = document.querySelector('ruby rt');
               const upright = [...document.querySelectorAll('.upright, .upright-group')].some(n => {
                   if (n.textContent !== '2026') return false;
                   const run = n.querySelector('.upright-run');
                   if (!run) return true;
                   const cell = n.getBoundingClientRect();
                   const glyphs = run.getBoundingClientRect();
                   return glyphs.width > 0 && glyphs.left >= cell.left - 0.6 && glyphs.right <= cell.right + 0.6;
               });
               const matches = [...document.querySelectorAll('.search')];
               const visible = matches.length > 0 && matches.every(node => {
                   const range = document.createRange();
                   range.selectNodeContents(node);
                   const rects = [...range.getClientRects()].filter(r => r.width > 0 && r.height > 0);
                   return rects.length > 0 && rects.every(r =>
                       r.right > 0 && r.left < innerWidth && r.bottom > 0 && r.top < innerHeight);
               });
               return { marker: !!document.body && document.body.textContent.includes($quoted),
                   writing: getComputedStyle(document.documentElement).writingMode,
                   language: document.documentElement.lang,
                   quote: [...document.querySelectorAll('[data-source][lang="en"]')].map(node => node.textContent).join(''),
                   ruby: ruby && ruby.textContent, upright: upright,
                   search: matches.map(node => node.textContent).join(''), searchVisible: visible };
            })()
        """.trimIndent()
        var lastState = "unavailable"
        repeat(55) {
            val result = java.util.concurrent.atomic.AtomicReference<String>()
            val ready = java.util.concurrent.CountDownLatch(1)
            val web = waitForReaderView(activity) { (it as? android.webkit.WebView)?.takeIf { onReaderSide(activity, it, right) } }
            runOnMainSync { web.evaluateJavascript(script) { result.set(it); ready.countDown() } }
            if (ready.await(1, java.util.concurrent.TimeUnit.SECONDS)) {
                lastState = result.get().orEmpty()
                val state = runCatching { JSONObject(lastState) }.getOrNull()
                if (state != null && state.optBoolean("marker") && state.optString("writing") == writing &&
                    (languageTag == null || state.optString("language") == languageTag) &&
                    (!quotedLanguage || state.optString("quote").trim() == "Harbor Watch") &&
                    (!verifyAnnotations || state.optString("ruby") == "ちょうせき" && state.optBoolean("upright")) &&
                    when (verifySearchMark) {
                        true -> state.optString("search") == marker && state.optBoolean("searchVisible")
                        false -> state.getString("search").isEmpty()
                        null -> true
                    }) return
            }
            SystemClock.sleep(120)
        }
        error("Japanese EPUB render state for $marker: $lastState")
    }

    private fun swipeArabicEpubForward(activity: Activity): String {
        val bounds = waitForReaderView(activity) { view ->
            if (view !is TextView || !view.isTextSelectable || view.layout == null) return@waitForReaderView null
            val rect = Rect().takeIf { view.getGlobalVisibleRect(it) && it.width() > 0 && it.height() > 0 }
                ?: return@waitForReaderView null
            if (multilingualTraceSwipe) {
                val rootOnScreen = IntArray(2)
                view.rootView.getLocationOnScreen(rootOnScreen)
                rect.offset(rootOnScreen[0], rootOnScreen[1])
            }
            rect
        }
        val left = bounds.left + bounds.width() / 5
        val right = bounds.right - bounds.width() / 5
        val y = bounds.centerY()
        if (multilingualDirectSwipe) {
            runOnMainSync {
                val down = SystemClock.uptimeMillis()
                for (index in 0..4) {
                    val action = when (index) { 0 -> MotionEvent.ACTION_DOWN; 4 -> MotionEvent.ACTION_UP; else -> MotionEvent.ACTION_MOVE }
                    val x = left + (right - left) * index / 4f
                    val event = MotionEvent.obtain(down, down + index * 35, action, x, y.toFloat(), 0)
                    event.source = InputDevice.SOURCE_TOUCHSCREEN
                    try { activity.dispatchTouchEvent(event) } finally { event.recycle() }
                }
            }
            return ", RTL through Activity dispatcher"
        }
        if (multilingualTraceSwipe) return traceArabicOsSwipe(activity, left, right, y)
        val command = uiAutomation.executeShellCommand("input touchscreen swipe $left $y $right $y 160")
        val output = android.os.ParcelFileDescriptor.AutoCloseInputStream(command).use { it.bufferedReader().readText() }
        check(output.isBlank()) { output }
        return ", RTL through shell input"
    }

    private fun tapMultilingualPageEdge(activity: Activity, left: Boolean, vertical: Boolean): String {
        val side = if (left) "left" else "right"
        val leaf = if (vertical) {
            waitForReaderView(activity, "rendered vertical page before $side edge tap") { view ->
                val web = view as? android.webkit.WebView ?: return@waitForReaderView null
                val ready = web.javaClass.getDeclaredMethod("getReadyForPageTurn").apply { isAccessible = true }
                web.takeIf { ready.invoke(it) == true }
            }
        } else null
        var x = 0
        var y = 0
        var state = ""
        runOnMainSync {
            val content = MainActivity::class.java.getDeclaredField("readerBody").apply { isAccessible = true }
                .get(activity) as View
            val origin = IntArray(2).also(content::getLocationOnScreen)
            val inset = (14 * content.resources.displayMetrics.density).toInt()
            x = origin[0] + if (left) inset else content.width - inset
            y = origin[1] + content.height / 2
            if (leaf != null) {
                val pan = leaf.javaClass.getDeclaredMethod("canPanColumns", Int::class.javaPrimitiveType)
                    .apply { isAccessible = true }
                val edge = leaf.javaClass.getDeclaredMethod("getAllowsEdgeTap").apply { isAccessible = true }
                val bounds = Rect().also(leaf::getGlobalVisibleRect)
                state = ", leaf=$bounds, edgeEnabled=${edge.invoke(leaf)}, " +
                    "canPanLeft=${pan.invoke(leaf, -1)}, canPanRight=${pan.invoke(leaf, 1)}"
            }
        }
        val command = uiAutomation.executeShellCommand("input touchscreen tap $x $y")
        android.os.ParcelFileDescriptor.AutoCloseInputStream(command).use {
            check(it.bufferedReader().readText().isBlank())
        }
        return "$side edge tap at ($x, $y)$state"
    }

    private fun verifyReaderToolsCenterTap(activity: Activity, name: String, expectedPage: Int = 1,
                                           verifyOpening: () -> Unit) {
        val bodyField = MainActivity::class.java.getDeclaredField("readerBody").apply { isAccessible = true }
        val toolbarID = MainActivity::class.java.getDeclaredField("TOOLS_ID").apply { isAccessible = true }.getInt(null)
        val bounds = Rect()
        var centerX = 0
        var centerY = 0
        runOnMainSync {
            val body = bodyField.get(activity) as View
            val origin = IntArray(2).also(body::getLocationOnScreen)
            centerX = origin[0] + body.width / 2
            centerY = origin[1] + body.height / 2
            check(body.getGlobalVisibleRect(bounds))
            check(activity.findViewById<View>(toolbarID).visibility == View.GONE)
        }
        val initial = multilingualFolio(activity, expectedPage)
        for (visible in listOf(true, false, true, false)) {
            // Keep these separate taps; a double tap may select a word.
            SystemClock.sleep(android.view.ViewConfiguration.getDoubleTapTimeout().toLong() + 100)
            val down = SystemClock.uptimeMillis()
            for (action in listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP)) {
                // Waiting for injection can exceed the long-press threshold on a busy emulator.
                val eventTime = if (action == MotionEvent.ACTION_DOWN) down else down + 30
                val event = MotionEvent.obtain(down, eventTime, action,
                    centerX.toFloat(), centerY.toFloat(), 0)
                event.source = InputDevice.SOURCE_TOUCHSCREEN
                try { check(uiAutomation.injectInputEvent(event, false)) } finally { event.recycle() }
            }
            waitForReaderView(activity, "tools visibility for $name") { view ->
                view.takeIf {
                    it === bodyField.get(activity) &&
                        activity.findViewById<View>(toolbarID).isShown == visible
                }
            }
            val current = Rect()
            runOnMainSync { check((bodyField.get(activity) as View).getGlobalVisibleRect(current)) }
            check(current == bounds) { "$name body moved from $bounds to $current" }
            check(multilingualFolio(activity, expectedPage) == initial)
            verifyOpening()
        }
        sendStatus(1, Bundle().apply { putString("stream", "\nTOOLS GEOMETRY PASS $name $bounds\n") })
    }

    private fun swipeMixedPage(activity: Activity, rightward: Boolean, vertical: Boolean): String {
        val content = MainActivity::class.java.getDeclaredField("readerBody").apply { isAccessible = true }
        val bounds = waitForReaderView(activity, "reader body before swipe") { view ->
            if (view !== content.get(activity) || view.width <= 0 || view.height <= 0) return@waitForReaderView null
            val origin = IntArray(2).also(view::getLocationOnScreen)
            Rect(origin[0], origin[1], origin[0] + view.width, origin[1] + view.height)
        }
        val left = bounds.left + bounds.width() / 4
        val right = bounds.right - bounds.width() / 4
        val start = if (rightward) left else right
        val end = if (rightward) right else left
        val y = bounds.centerY()
        if (vertical) {
            waitForReaderView(activity, "ready vertical leaf under swipe start ($start, $y)") { view ->
                val web = view as? android.webkit.WebView ?: return@waitForReaderView null
                val origin = IntArray(2).also(web::getLocationOnScreen)
                if (start !in origin[0] until origin[0] + web.width || y !in origin[1] until origin[1] + web.height)
                    return@waitForReaderView null
                val ready = web.javaClass.getDeclaredMethod("getReadyForPageTurn").apply { isAccessible = true }
                web.takeIf { ready.invoke(it) == true }
            }
        }
        val swipe = uiAutomation.executeShellCommand("input touchscreen swipe $start $y $end $y 160")
        android.os.ParcelFileDescriptor.AutoCloseInputStream(swipe).use {
            check(it.bufferedReader().readText().isBlank())
        }
        return "system swipe ($start, $y)→($end, $y)"
    }

    private fun verifyMixedDefaultDirection(name: String, verticalFirst: Boolean, facing: Boolean = false): String {
        val source = uniqueEpubFixture("multilingual/$name")
        var report = ""
        withResumedTestBook(name, source, "OFF", if (facing) ReaderLayout.FACING else ReaderLayout.SINGLE) { activity ->
            fun folio(desired: Int? = null, after: String = "navigation"): Pair<IntRange, Int> =
                waitForReaderView(activity, "mixed EPUB folio ${desired ?: ""} after $after") { view ->
                    val text = (view as? TextView)?.text ?: return@waitForReaderView null
                    val match = Regex("^(\\d+)(?:–(\\d+))? / (\\d+)").find(text) ?: return@waitForReaderView null
                    val (first, last, total) = match.destructured
                    val start = first.toInt()
                    val range = start..(last.toIntOrNull() ?: start)
                    (range to total.toInt()).takeIf { (desired == null || start == desired) && (!facing || range.count() == 2) }
                }
            fun verifyChapter(vertical: Boolean, opening: String): String {
                fun verifyOpening() {
                    val right = vertical.takeIf { facing }
                    if (vertical) multilingualVertical(activity, opening, right = right)
                    else multilingualText(activity, opening, right = right)
                }
                verifyOpening()
                val first = folio()
                val forward = tapMultilingualPageEdge(activity, left = vertical, vertical = vertical)
                val next = folio(first.first.last + 1, after = forward)
                val back = tapMultilingualPageEdge(activity, left = !vertical, vertical = vertical)
                val returned = folio(first.first.first, after = back)
                verifyOpening()
                check(returned == first)
                val swipeForward = swipeMixedPage(activity, rightward = vertical, vertical = vertical)
                check(folio(next.first.first, after = swipeForward) == next)
                val swipeBack = swipeMixedPage(activity, rightward = !vertical, vertical = vertical)
                check(folio(first.first.first, after = swipeBack) == first)
                verifyOpening()
                fun label(folio: Pair<IntRange, Int>) =
                    if (facing) "${folio.first.first}–${folio.first.last}" else folio.first.first.toString()
                return "${if (vertical) "vertical" else "horizontal"} ${label(first)}→${label(next)}→${label(returned)} of ${first.second}"
            }
            folio(1)
            val first = verifyChapter(verticalFirst, "日本語の読み始め。")
            clickMultilingualControl(activity, R.string.reading_tools)
            clickMultilingualControl(activity, R.string.contents)
            chooseVisibleReaderOption("第二章 夜の灯")
            val label = activity.getString(R.string.close_contents)
            if (uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(label)
                    ?.any { it.isVisibleToUser && it.isClickable } == true) {
                clickMultilingualControl(activity, R.string.close_contents)
            }
            val second = verifyChapter(!verticalFirst, "第二章の最初の行。")
            report = "chapter direction matched both page edges and opposing swipes, $first, $second"
        }
        return report
    }

    private fun verifyVerticalSelectionAtPageEdge(
        name: String = "ja-vertical", writing: String = "vertical-rl", forwardOnLeft: Boolean = true
    ): String {
        val source = uniqueEpubFixture("multilingual/$name.epub")
        withResumedTestBook("$name.epub", source, "OFF", ReaderLayout.SINGLE) { activity ->
            multilingualFolio(activity, 1, after = "reopening for vertical selection", attempts = 300)
            multilingualVertical(activity, "日本語の読み始め。", writing = writing)
            val web = waitForReaderView(activity, "stable vertical WebView before selecting text") {
                val leaf = it as? android.webkit.WebView ?: return@waitForReaderView null
                val isReady = leaf.javaClass.getDeclaredMethod("getReadyForPageTurn").apply { isAccessible = true }
                leaf.takeIf { isReady.invoke(it) == true }
            }
            val script = """
                (() => {
                    const range = document.createRange();
                    const viewport = window.visualViewport || { offsetLeft: 0, offsetTop: 0,
                        width: innerWidth, height: innerHeight };
                    const candidates = [];
                    for (const span of document.querySelectorAll('span[data-source]')) {
                        const node = span.firstChild;
                        if (!node || node.nodeType !== Node.TEXT_NODE) continue;
                        for (let i = 0; i < node.length; i++) {
                            if (!/[一-龯ぁ-ゖァ-ヺ]/.test(node.data[i])) continue;
                            range.setStart(node, i);
                            range.setEnd(node, i + 1);
                            const box = range.getBoundingClientRect();
                            const x = (box.left + box.right) / 2;
                            const y = (box.top + box.bottom) / 2;
                            const rx = (x - viewport.offsetLeft) / viewport.width;
                            const ry = (y - viewport.offsetTop) / viewport.height;
                            if (!box.width || !box.height || rx <= 0.08 || rx >= 0.92 || ry <= 0.08 || ry >= 0.92 ||
                                !span.contains(document.elementFromPoint(x, y))) continue;
                            candidates.push([rx, ry]);
                        }
                    }
                    candidates.sort((a, b) => Math.abs(a[0] - 0.5) + Math.abs(a[1] - 0.5) -
                        Math.abs(b[0] - 0.5) - Math.abs(b[1] - 0.5));
                    const points = [];
                    for (const point of candidates) {
                        if (points.every(other => Math.hypot(point[0] - other[0], point[1] - other[1]) >= 0.08)) {
                            points.push(point);
                            if (points.length === 3) break;
                        }
                    }
                    return points;
                })()
            """.trimIndent()
            fun evaluate(javascript: String): String {
                val result = java.util.concurrent.atomic.AtomicReference<String>()
                val ready = java.util.concurrent.CountDownLatch(1)
                runOnMainSync { web.evaluateJavascript(javascript) { result.set(it); ready.countDown() } }
                check(ready.await(2, TimeUnit.SECONDS))
                return result.get()
            }
            val coordinates = JSONArray(evaluate(script))
            val touched = mutableListOf<Pair<Int, Int>>()
            val selected = (0 until coordinates.length()).any { index ->
                val point = coordinates.getJSONArray(index)
                val origin = IntArray(2)
                runOnMainSync { web.getLocationOnScreen(origin) }
                val x = (origin[0] + web.width * point.getDouble(0)).toInt()
                val y = (origin[1] + web.height * point.getDouble(1)).toInt()
                touched.add(x to y)
                val press = uiAutomation.executeShellCommand("input touchscreen swipe $x $y $x $y 700")
                android.os.ParcelFileDescriptor.AutoCloseInputStream(press).use { check(it.bufferedReader().readText().isBlank()) }
                runCatching {
                    waitForReaderView(activity, "active selection after long press at ($x, $y)") {
                        it.takeIf { it === web && nativeVerticalSelectionActive(web) }
                    }
                }.isSuccess
            }
            check(selected) { "No vertical selection for $name at $touched" }
            val sourceRange = JSONArray(evaluate(verticalSelectionScript))
            check(sourceRange.length() == 2 && sourceRange.getInt(0) < sourceRange.getInt(1)) {
                "The native selection for $name must include a non-empty source range: $sourceRange"
            }
            val dismissalTap = tapMultilingualPageEdge(activity, left = forwardOnLeft, vertical = true)
            waitForIdleSync()
            check(multilingualFolio(activity).first == 1) { "$dismissalTap turned the page during text selection" }
            waitForReaderView(activity) { view -> view.takeIf { view === web && !nativeVerticalSelectionActive(web) } }
            val forwardTap = tapMultilingualPageEdge(activity, left = forwardOnLeft, vertical = true)
            multilingualFolio(activity, 2, after = forwardTap)
        }
        return "PASS: a real long press selected Japanese vertical text; the edge tap dismissed selection, then advanced"
    }

    private fun nativeVerticalSelectionActive(web: android.webkit.WebView): Boolean {
        val type = web.javaClass
        val getter = runCatching { type.getDeclaredMethod("getSelectionActive") }.getOrNull()
        return if (getter != null) getter.apply { isAccessible = true }.invoke(web) == true
        else type.getDeclaredField("selectionActive").apply { isAccessible = true }.getBoolean(web)
    }

    private fun verifyHorizontalSelectionAtPageEdge(sample: JSONObject, extension: String) {
        val name = sample.getString("name")
        val asset = "multilingual/$name.$extension"
        val source = if (extension == "epub") uniqueEpubFixture(asset) else context.assets.open(asset).use { it.readBytes() }
        val marker = sample.getString("first")
        val forwardOnLeft = extension == "epub" && sample.getString("page_progression") == "rtl"
        withResumedTestBook("Selection $name.$extension", source, "OFF", ReaderLayout.SINGLE) { activity ->
            multilingualFolio(activity, 1)
            val field = longPressSelectableText(activity, marker)
            val dismissalTap = tapMultilingualPageEdge(activity, left = forwardOnLeft, vertical = false)
            waitForIdleSync()
            check(multilingualFolio(activity).first == 1) { "$dismissalTap turned the page during text selection" }
            waitForReaderView(activity, "cleared selection after $dismissalTap") {
                it.takeIf { it === field && !field.hasSelection() }
            }
            val forwardTap = tapMultilingualPageEdge(activity, left = forwardOnLeft, vertical = false)
            multilingualFolio(activity, 2, after = forwardTap)
            val backTap = tapMultilingualPageEdge(activity, left = !forwardOnLeft, vertical = false)
            multilingualFolio(activity, 1, after = backTap)
            multilingualText(activity, marker)
        }
    }

    private fun longPressSelectableText(activity: Activity, marker: String): TextView {
        val attempted = mutableListOf<Pair<Float, Float>>()
        for (duration in listOf(700L, 900L, 1_100L)) {
            val field = waitForReaderView(activity, "focused reader with selectable '$marker'") { view ->
                (view as? TextView)?.takeIf {
                    activity.hasWindowFocus() && it.isTextSelectable && it.layout != null && it.text.contains(marker)
                }
            }
            waitForIdleSync()
            var x = 0f
            var y = 0f
            runOnMainSync {
                val layout = checkNotNull(field.layout)
                val at = field.text.indexOf(marker) + marker.lastIndex.coerceIn(0, 2)
                val line = layout.getLineForOffset(at)
                val origin = IntArray(2).also(field::getLocationOnScreen)
                x = origin[0] + field.totalPaddingLeft - field.scrollX +
                    (layout.getPrimaryHorizontal(at) + layout.getPrimaryHorizontal(at + 1)) / 2
                y = (origin[1] + field.totalPaddingTop - field.scrollY +
                    (layout.getLineTop(line) + layout.getLineBottom(line)) / 2).toFloat()
            }
            attempted.add(x to y)
            val down = SystemClock.uptimeMillis()
            for (action in listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP)) {
                val event = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, x, y, 0)
                event.source = InputDevice.SOURCE_TOUCHSCREEN
                try { check(uiAutomation.injectInputEvent(event, true)) } finally { event.recycle() }
                if (action == MotionEvent.ACTION_DOWN) SystemClock.sleep(duration)
            }
            val deadline = SystemClock.elapsedRealtime() + 1_500
            while (SystemClock.elapsedRealtime() < deadline) {
                var selected = false
                runOnMainSync { selected = field.isAttachedToWindow && field.hasSelection() }
                if (selected) return field
                SystemClock.sleep(80)
            }
        }
        error("Native long presses did not select '$marker' at $attempted")
    }

    private fun traceArabicOsSwipe(activity: Activity, left: Int, right: Int, y: Int): String {
        val events = mutableListOf<String>()
        lateinit var previous: Window.Callback
        runOnMainSync {
            previous = checkNotNull(activity.window.callback)
            activity.window.callback = object : Window.Callback by previous {
                override fun dispatchTouchEvent(event: MotionEvent): Boolean {
                    val handled = previous.dispatchTouchEvent(event)
                    events.add("${event.actionMasked}@${event.rawX.toInt()},${event.rawY.toInt()} " +
                        "${event.eventTime - event.downTime}ms handled=$handled")
                    return handled
                }
            }
        }
        val result = runCatching {
            val down = SystemClock.uptimeMillis()
            for (index in 0..5) {
                val action = when (index) { 0 -> MotionEvent.ACTION_DOWN; 5 -> MotionEvent.ACTION_UP; else -> MotionEvent.ACTION_MOVE }
                val event = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, left + (right - left) * index / 5f,
                    y.toFloat(), 0)
                event.source = InputDevice.SOURCE_TOUCHSCREEN
                try { check(uiAutomation.injectInputEvent(event, false)) { "OS input rejected action $action" } }
                finally { event.recycle() }
                SystemClock.sleep(24)
            }
            multilingualFolio(activity, 2)
        }
        var trace = ""
        runOnMainSync {
            activity.window.callback = previous
            trace = events.joinToString("; ")
        }
        check(result.isSuccess) { "OS Arabic swipe $left,$y→$right,$y did not advance: $trace; ${result.exceptionOrNull()?.message}" }
        return ", OS-injected RTL with trace [$trace]"
    }

    private fun openMultilingualSearch(activity: Activity): AccessibilityNodeInfo {
        val find = activity.getString(R.string.find)
        var findVisible = false
        runOnMainSync {
            val candidates = ArrayList<View>()
            activity.findViewById<View>(android.R.id.content).findViewsWithText(
                candidates, find, View.FIND_VIEWS_WITH_TEXT or View.FIND_VIEWS_WITH_CONTENT_DESCRIPTION)
            findVisible = candidates.any { view ->
                view.isShown && view.isEnabled && view.isClickable &&
                    ((view as? TextView)?.text?.toString() == find || view.contentDescription?.toString() == find)
            }
        }
        if (!findVisible) clickMultilingualControl(activity, R.string.reading_tools)
        clickMultilingualControl(activity, R.string.find)
        waitForAccessibilityNode(activity.getString(R.string.find_in_book)) { it.text != null }
        return checkNotNull(editableAccessibilityNode(uiAutomation.rootInActiveWindow))
    }

    private fun enterMultilingualSearch(activity: Activity, term: String) {
        val field = openMultilingualSearch(activity)
        check(field.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
            putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, term)
        }))
    }

    private fun verifySelectedTextFind(): String {
        for (format in listOf("TXT", "EPUB", "VERTICAL", "PDF")) {
            val vertical = format == "VERTICAL"
            val term = if (vertical) "VerticalFindCode" else "002"
            val originText = "OpeningLedger $term local"
            val targetText = "HarborResult $term remote"
            val extension = if (vertical) "epub" else format.lowercase()
            val bytes = when (format) {
                "TXT" -> (originText + "\n\n" + "A harbor ledger lists cargo and tides.\n".repeat(110) + targetText)
                    .encodeToByteArray()
                "PDF" -> {
                    val pdf = PdfDocument()
                    try {
                        val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { textSize = 24f }
                        for ((index, line) in listOf(originText, targetText).withIndex()) {
                            val page = pdf.startPage(PdfDocument.PageInfo.Builder(612, 792, index + 1).create())
                            page.canvas.drawText(line, 56f, 120f, paint)
                            pdf.finishPage(page)
                        }
                        ByteArrayOutputStream().also(pdf::writeTo).toByteArray()
                    } finally {
                        pdf.close()
                    }
                }
                else -> uniqueEpubFixture(if (vertical) "multilingual/ja-vertical.epub" else "multilingual/en.epub") { name, contents ->
                    val marker = when (name) {
                        "EPUB/chapter-1.xhtml" -> originText
                        "EPUB/chapter-2.xhtml" -> targetText
                        else -> return@uniqueEpubFixture contents
                    }
                    contents.decodeToString().replaceFirst("</h1>", "</h1><p>$marker</p>")
                        .let { chapter ->
                            if (marker != targetText) chapter else chapter.replace("</body>",
                                "<section role=\"doc-glossary\"><dl><dt>$term</dt>" +
                                    "<dd>Authored harbor definition.</dd></dl></section></body>")
                        }.encodeToByteArray()
                }
            }
            lateinit var book: Book
            lateinit var destination: Pair<Int, Int?>
            var pdfPoint: PointF? = null
            withResumedTestBook("Selected Find $format QA.$extension", bytes, "OFF", ReaderLayout.SINGLE,
                prepare = { library, imported ->
                    book = imported
                    NativeDocument.open(library.file(book), book).use { doc ->
                        destination = if (format == "PDF") {
                            val file = checkNotNull(doc.pdfSource)
                            val hits = checkNotNull(AndroidPdfSearch.find(file, term, emptyMap(), targetContext.cacheDir)).hits
                            check(hits.map { it.page } == listOf(0, 1)) { hits }
                            val match = hits.first().bounds.first()
                            pdfPoint = PointF(match.centerX(), match.centerY())
                            1 to null
                        } else {
                            val page = (0 until doc.pageCount).single { doc.text(it)?.contains(targetText) == true }
                            val offset = checkNotNull(doc.text(page)).indexOf(targetText) + "HarborResult ".length
                            page to if (format == "TXT") checkNotNull(doc.sourceOffset(page)) + offset else offset
                        }
                    }
                }) { activity ->
                Library(targetContext).use { library ->
                    fun position() = library.books().single { it.id == book.id }.let { it.page to it.sourceOffset }
                    fun control(resource: Int) {
                        val label = activity.getString(resource)
                        val node = waitForAccessibilityNode(label) {
                            it.isVisibleToUser && it.isClickable && it.text?.toString()?.equals(label, ignoreCase = true) == true
                        }
                        check(node.performAction(AccessibilityNodeInfo.ACTION_CLICK)) { label }
                    }
                    fun resultRow(marker: String): AccessibilityNodeInfo {
                        var row: AccessibilityNodeInfo? = waitForAccessibilityNode(marker) {
                            it.isVisibleToUser && it.text?.contains(marker) == true
                        }
                        while (row != null && !row.isClickable) row = row.parent
                        return checkNotNull(row) { "No clickable result for $marker in $format" }
                    }

                    val folio = multilingualFolio(activity, 1)
                    check(folio.second > 1)
                    val origin = position()
                    if (format == "TXT") {
                        enterMultilingualSearch(activity, "Older unsubmitted draft")
                        control(R.string.cancel)
                    }
                    if (format == "PDF") {
                        longPressFixedReaderText(activity, 0, checkNotNull(pdfPoint))
                        waitForAccessibilityNode(term) { it.isVisibleToUser && it.text?.toString() == term }
                        control(R.string.find_in_book)
                    } else activateNativeTextAction(activity, term, activity.getString(R.string.find_in_book), vertical)

                    resultRow(originText)
                    check(position() == origin) { "$format Find moved before selecting a result" }
                    check(resultRow(targetText).performAction(AccessibilityNodeInfo.ACTION_CLICK))
                    waitForReaderView(activity, "$format selected literal jump to $destination") {
                        Unit.takeIf { activity.hasWindowFocus() && position() == destination }
                    }
                    if (vertical) multilingualVertical(activity, term, verifyAnnotations = false, verifySearchMark = true)
                    else if (format != "PDF") multilingualText(activity, targetText)
                    else multilingualFolio(activity, 2)

                    val query = openMultilingualSearch(activity)
                    check(query.text?.toString() == term) { "$format changed the selected Find query to ${query.text}" }
                    control(R.string.search_results)
                    val current = resultRow(targetText)
                    check(current.isSelected || current.collectionItemInfo?.isSelected == true) { "Lost current $format result" }
                    control(R.string.close)
                    clickMultilingualControl(activity, R.string.return_to_origin)
                    check(multilingualFolio(activity, folio.first) == folio && position() == origin) {
                        "$format changed the original source location: $origin → ${position()}"
                    }
                    if (format == "EPUB" || vertical) {
                        activateNativeTextAction(activity, term, activity.getString(R.string.glossary_definition), vertical)
                        waitForAccessibilityNode("Authored harbor definition.") { it.isVisibleToUser }
                        control(R.string.close)
                        check(multilingualFolio(activity, folio.first) == folio && position() == origin)
                        sendStatus(1, Bundle().apply { putString("stream", "\nSELECTED GLOSSARY PASS $format\n") })
                    }
                    sendStatus(1, Bundle().apply {
                        putString("stream", "\nSELECTED TEXT FIND PASS $format literal=$term hit=$destination origin=$origin\n")
                    })
                }
            }
        }
        return "PASS: native selected-text Find for TXT, horizontal EPUB, vertical EPUB and PDF, literal queries, exact hit and origin"
    }

    private fun longPressFixedReaderText(activity: Activity, page: Int, point: PointF) {
        val (x, y) = fixedReaderScreenPoint(activity, page, point)
        val press = uiAutomation.executeShellCommand("input touchscreen swipe $x $y $x $y 800")
        android.os.ParcelFileDescriptor.AutoCloseInputStream(press).use { check(it.bufferedReader().readText().isBlank()) }
    }

    private fun fixedReaderScreenPoint(activity: Activity, page: Int, point: PointF): Pair<Int, Int> {
        val leaf = waitForReaderView(activity, "fixed PDF leaf ready for selection") { view ->
            (view as? FixedPageView)?.takeIf {
                val keyboardHidden = Build.VERSION.SDK_INT < 30 ||
                    it.rootWindowInsets?.isVisible(android.view.WindowInsets.Type.ime()) != true
                activity.hasWindowFocus() && it.originalPage == page && it.width > 0 && keyboardHidden
            }
        }
        val coordinate = FloatArray(2)
        runOnMainSync {
            val image = checkNotNull(leaf.drawable)
            coordinate[0] = point.x * image.intrinsicWidth
            coordinate[1] = point.y * image.intrinsicHeight
            leaf.imageMatrix.mapPoints(coordinate)
            val origin = IntArray(2).also(leaf::getLocationOnScreen)
            coordinate[0] += origin[0]
            coordinate[1] += origin[1]
        }
        return coordinate[0].toInt() to coordinate[1].toInt()
    }

    private fun tapFixedReaderText(activity: Activity, page: Int, point: PointF) {
        val (x, y) = fixedReaderScreenPoint(activity, page, point)
        tapReaderScreenPoint(x, y)
    }

    private fun tapReaderScreenPoint(x: Int, y: Int) {
        val tap = uiAutomation.executeShellCommand("input touchscreen tap $x $y")
        android.os.ParcelFileDescriptor.AutoCloseInputStream(tap).use { check(it.bufferedReader().readText().isBlank()) }
    }

    private fun pdfNoteButton(activity: Activity, quote: String): AccessibilityNodeInfo {
        val description = activity.getString(R.string.pdf_open_note, quote)
        return waitForAccessibilityNode(description) { node ->
            node.isVisibleToUser && node.isClickable && node.className == "android.widget.Button" &&
                node.contentDescription?.toString() == description
        }
    }

    private fun clickFocusedPdfNote(activity: Activity, quote: String) {
        val info = uiAutomation.serviceInfo
        val oldFlags = info.flags
        info.flags = oldFlags or android.accessibilityservice.AccessibilityServiceInfo.FLAG_REQUEST_TOUCH_EXPLORATION_MODE
        uiAutomation.serviceInfo = info
        try {
            val accessibility = checkNotNull(activity.getSystemService(android.view.accessibility.AccessibilityManager::class.java))
            waitForReaderView(activity, "enabled system touch exploration") { view ->
                view.takeIf { accessibility.isTouchExplorationEnabled }
            }
            val button = pdfNoteButton(activity, quote)
            check(button.isAccessibilityFocused || button.performAction(AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS))
            val description = button.contentDescription?.toString()
            val focused = waitForAccessibilityNode(checkNotNull(description)) { it.isAccessibilityFocused }
            check(uiAutomation.rootInActiveWindow.findFocus(AccessibilityNodeInfo.FOCUS_ACCESSIBILITY)
                ?.contentDescription?.toString() == description)
            check(focused.performAction(AccessibilityNodeInfo.ACTION_CLICK))
        } finally {
            info.flags = oldFlags
            uiAutomation.serviceInfo = info
        }
    }

    private fun verifySelectionCopyWithSource(): String {
        val quote = "HarborCitation"
        val title = "The Lantern Archive"
        val author = "李 海"
        val txtPrefix = "📚 First shelf entry. "
        val action = "Copy with Source" // Also run against the older release without this resource.
        for (format in listOf("TXT", "EPUB", "VERTICAL", "PDF")) {
            val pdf = format == "PDF"
            val vertical = format == "VERTICAL"
            val bytes = when (format) {
                "TXT" -> (txtPrefix + quote + " begins the archive.\n" + "The harbor ledger.\n".repeat(145)).encodeToByteArray()
                "PDF" -> {
                    val document = PdfDocument()
                    try {
                        val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { textSize = 24f }
                        for ((index, line) in listOf("Cover sheet", "The reference $quote continues").withIndex()) {
                            val page = document.startPage(PdfDocument.PageInfo.Builder(612, 792, index + 1).create())
                            page.canvas.drawText(line, 56f, 120f, paint)
                            document.finishPage(page)
                        }
                        ByteArrayOutputStream().also(document::writeTo).toByteArray()
                    } finally { document.close() }
                }
                else -> uniqueEpubFixture(if (vertical) "multilingual/ja-vertical.epub" else "multilingual/en.epub") { path, source ->
                    if (path != "EPUB/chapter-2.xhtml") source else source.decodeToString().replaceFirst(
                        "</h1>", "</h1><p dir=\"rtl\">A source line 📚 with $quote and its context.</p>"
                    ).encodeToByteArray()
                }
            }
            lateinit var book: Book
            var pdfPoint: PointF? = null
            val extension = if (vertical) "epub" else format.lowercase()
            withResumedTestBook("Citation $format QA.$extension", bytes, "OFF", ReaderLayout.SINGLE,
                prepare = { library, imported ->
                    check(library.editBookDetails(imported.id, title, author))
                    book = library.books().single { it.id == imported.id }
                    if (pdf) NativeDocument.open(library.file(book), book).use { doc ->
                        val file = checkNotNull(doc.pdfSource)
                        val match = checkNotNull(AndroidPdfSearch.find(file, quote, emptyMap(), targetContext.cacheDir)).hits.single()
                        check(match.page == 1)
                        pdfPoint = match.bounds.first().let { PointF(it.centerX(), it.centerY()) }
                    }
                }) { activity ->
                Library(targetContext).use { library ->
                    fun position() = library.books().single { it.id == book.id }.let { it.page to it.sourceOffset }
                    fun click(label: String) {
                        val node = waitForAccessibilityNode(label) {
                            it.isVisibleToUser && it.isClickable && it.text?.toString()?.equals(label, ignoreCase = true) == true
                        }
                        check(node.performAction(AccessibilityNodeInfo.ACTION_CLICK)) { label }
                    }
                    if (format == "TXT") {
                        multilingualFolio(activity, 1)
                        multilingualText(activity, quote)
                    } else {
                        enterMultilingualSearch(activity, quote)
                        click(activity.getString(R.string.find))
                        var result: AccessibilityNodeInfo? = waitForAccessibilityNode(quote) {
                            it.isVisibleToUser && it.text?.contains(quote) == true
                        }
                        while (result != null && !result.isClickable) result = result.parent
                        check(result?.performAction(AccessibilityNodeInfo.ACTION_CLICK) == true)
                        waitForReaderView(activity, "$format at the selected source location") {
                            Unit.takeIf { activity.hasWindowFocus() && position().first > 0 }
                        }
                    }
                    if (pdf) multilingualFolio(activity, 2)
                    val before = position()
                    fun copy(label: String) {
                        if (pdf) {
                            longPressFixedReaderText(activity, 1, checkNotNull(pdfPoint))
                            waitForAccessibilityNode(quote) { it.isVisibleToUser && it.text?.toString() == quote }
                            click(label)
                        } else activateNativeTextAction(activity, quote, label, vertical)
                    }
                    fun verifyClipboard(expected: String) {
                        waitForReaderView(activity, "$format clipboard text '$expected'") {
                            val clipboard = activity.getSystemService(ClipboardManager::class.java)
                            Unit.takeIf { activity.hasWindowFocus() && clipboard.primaryClip?.getItemAt(0)?.text?.toString() == expected }
                        }
                        check(position() == before) { "$format copying changed the reader location" }
                        check(library.marks(book.id).isEmpty() && library.highlightEntries(book.id).isEmpty() &&
                            library.pdfHighlights(book.id).isEmpty()) { "$format copying saved a reading mark" }
                    }
                    val location = when (format) {
                        "TXT" -> "Source position ${txtPrefix.length + 1}"
                        "EPUB" -> "Chapter 2 · Chapter 2: The Lantern"
                        "VERTICAL" -> "Chapter 2 · 第二章 夜の灯"
                        else -> "Page 2"
                    }
                    copy(action)
                    verifyClipboard("$title\n\nAuthor: $author\n\n$location\n\n$quote")
                    copy(activity.getString(R.string.copy_selection))
                    verifyClipboard(quote)
                    sendStatus(1, Bundle().apply {
                        putString("stream", "\nCOPY WITH SOURCE PASS $format quote=$quote location=$location reader=$before\n")
                    })
                }
            }
        }
        return "PASS: exact citation and plain Copy from native TXT, horizontal EPUB, vertical EPUB and PDF selections without saving marks or moving the reader"
    }

    private fun verifyBookmarkExcerpts() {
        val fixtures = listOf("txt" to bookmarkExcerptText(),
            "epub" to uniqueEpubFixture("multilingual/en.epub", ::bookmarkExcerptChapter))
        for ((format, fixture) in fixtures) {
            val prefix = if (format == "txt") "T" else "E"
            val first = "${prefix}000000"
            val second = "${prefix}000001"
            lateinit var book: Book
            lateinit var marks: List<PageMark>
            withResumedTestBook("Scroll Ledger.$format", fixture, "OFF", ReaderLayout.SINGLE, prepare = { library, imported ->
                book = imported
                marks = seedBookmarkExcerpts(library, book, first, second)
            }) { activity ->
                multilingualFolio(activity, 1)
                sendReaderBookmarkShortcut(activity, shift = true)
                val page = activity.getString(R.string.annotation_export_page, "1")
                val firstRow = "$page · $first"
                val secondRow = "$page · $second"
                for (label in listOf(firstRow, secondRow)) {
                    waitForAccessibilityNode(label) { it.isVisibleToUser && it.text?.toString() == label }
                }
                val search = checkNotNull(editableAccessibilityNode(uiAutomation.rootInActiveWindow))
                check(search.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                    putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, second.lowercase())
                }))
                var row: AccessibilityNodeInfo? = waitForAccessibilityNode(secondRow) {
                    it.isVisibleToUser && it.text?.toString() == secondRow &&
                        uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(firstRow)?.isEmpty() == true
                }
                while (row != null && !row.isClickable) row = row.parent
                check(row?.performAction(AccessibilityNodeInfo.ACTION_CLICK) == true)
                waitForAccessibilityNode(secondRow) { it.isVisibleToUser && it.text?.toString() == secondRow }
                clickAccessibilityNode(activity.getString(R.string.annotation_jump))
                waitForReaderView(activity, "bookmark excerpt jump") { activity.takeIf { it.hasWindowFocus() } }
                multilingualFolio(activity, 1)
                Library(targetContext).use { library ->
                    val saved = library.books().single { it.id == book.id }
                    check(saved.page == marks[1].page && saved.sourceOffset == marks[1].sourceOffset) {
                        "$format opened at ${saved.page}/${saved.sourceOffset} instead of ${marks[1]}"
                    }
                    check(library.marks(book.id) == marks)
                }
                sendStatus(1, Bundle().apply {
                    putString("stream", "\nBOOKMARK EXCERPT PASS ${format.uppercase()} $first $second offset=${marks[1].sourceOffset}\n")
                })
            }
        }
    }

    private fun verifyReaderBookmarkControls(): String {
        verifyBookmarkMigration()
        verifyBookmarkExcerpts()
        val source = "Keyboard bookmark opening ${UUID.randomUUID()}.\n\n" +
            (1..90).joinToString("\n\n") { "Reading paragraph $it. " + "A lantern marks the harbor entrance. ".repeat(6) }
        val passage = "The harbor master writes down the wind direction. Sailors read the notes before the fog reaches the pier."
        val epub = uniqueEpubFixture("multilingual/en.epub") { name, contents ->
            if (!name.endsWith(".xhtml")) contents else {
                var item = 0
                Regex(Regex.escape(passage)).replace(contents.decodeToString()) {
                    item++
                    "Lantern log entry $item. The keeper records signal $item near the lighthouse. Observations follow from harbor $item."
                }.encodeToByteArray()
            }
        }
        val pdf = context.assets.open("harbor-notes.pdf").use { it.readBytes() } + "\n% ${UUID.randomUUID()}\n".toByteArray()
        val formats = listOf("txt" to source.toByteArray(), "epub" to epub, "pdf" to pdf)
        val pageNote = "Return to the lantern"
        for ((format, fixture) in formats) {
            val fileName = "Keyboard Bookmark QA.$format"
            lateinit var book: Book
            withResumedTestBook(fileName, fixture, "OFF", ReaderLayout.SINGLE, prepare = { _, imported -> book = imported }) { activity ->
                Library(targetContext).use { library ->
                    fun position() = library.books().single { it.id == book.id }.let { it.page to it.sourceOffset }
                    multilingualFolio(activity, 1)
                    clickMultilingualControl(activity, R.string.next_page)
                    multilingualFolio(activity, 2)
                    val anchor = position()
                    fun mark(bookmarked: Boolean, note: String): PageMark {
                        val actual = library.marks(book.id)
                        check(actual.size == 1) { "$format needs exactly one stored location: $actual" }
                        val row = actual.single()
                        check(row.bookmarked == bookmarked && row.note == note && (row.page to row.sourceOffset) == anchor) {
                            "$format stored unexpected bookmark or page note at $anchor: $row"
                        }
                        check(position() == anchor && multilingualFolio(activity, 2).first == 2)
                        return row
                    }
                    fun export(bookmarked: Boolean) {
                        val data = ReadingExchange.export(library)
                        check(data.omitted == 0) { "$format skipped a bookmark or page note on export" }
                        val plan = ReadingExchange.prepare(data.bytes.inputStream(), library)
                        val imported = plan.changes.single { it.id == book.id }.marks.single()
                        check(imported.bookmarked == bookmarked && imported.note == pageNote) {
                            "$format exchange changed bookmark/note presence: $imported"
                        }
                        library.applyExchange(plan.changes)
                        mark(bookmarked, pageNote)
                    }
                    fun touchBookmark(resource: Int) {
                        clickMultilingualControl(activity, R.string.reader_more)
                        clickAccessibilityNode(activity.getString(resource))
                        waitForReaderView(activity, "$format reading window after bookmark menu") { activity.takeIf { it.hasWindowFocus() } }
                    }

                    sendReaderBookmarkShortcut(activity, repeat = true)
                    val added = mark(bookmarked = true, note = "")
                    library.saveMark(book.id, added.page, pageNote, added.sourceOffset, added.slot)
                    sendReaderBookmarkShortcut(activity)
                    mark(bookmarked = false, note = pageNote)
                    export(bookmarked = false)

                    clickMultilingualControl(activity, R.string.reading_tools)
                    touchBookmark(R.string.annotation_add_bookmark)
                    mark(bookmarked = true, note = pageNote)
                    export(bookmarked = true)
                    val cloudLabel = "QA native bookmark · 舊書籤 · العربية".takeIf { format == "txt" }
                    if (cloudLabel != null) {
                        val plain = mark(bookmarked = true, note = pageNote)
                        library.removeBookmark(book.id, plain)
                        check(library.addCloudBookmark(book.id, plain.copy(bookmarkLabel = cloudLabel), null, "fixture-account")
                            ?.bookmarkLabel == cloudLabel)
                    }
                    sendReaderBookmarkShortcut(activity, shift = true)
                    val filter = activity.getString(R.string.annotation_bookmarks)
                    waitForAccessibilityNode(filter) { it.isVisibleToUser && it.text?.toString() == filter }
                    val expected = listOfNotNull(activity.getString(R.string.annotation_export_page, "2"), cloudLabel, pageNote)
                        .joinToString(" · ")
                    waitForAccessibilityNode(pageNote) { it.isVisibleToUser && it.text?.toString() == expected }
                    sendKeyDownUpSync(KeyEvent.KEYCODE_ESCAPE)
                    waitForReaderView(activity, "$format reading window after Escape") { activity.takeIf { it.hasWindowFocus() } }

                    touchBookmark(R.string.annotation_remove_bookmark)
                    check(mark(bookmarked = false, note = pageNote).bookmarkLabel.isEmpty())
                    sendStatus(1, Bundle().apply {
                        putString("stream", "\nREADER BOOKMARK PASS ${format.uppercase()} folio=2 sourcePage=${anchor.first + 1} offset=${anchor.second}\n")
                    })
                }
            }
        }
        verifyPageNoteDraftRecovery()
        return "PASS: native keyboard and touch bookmarks preserve reading positions and page notes"
    }

    private fun verifyPageNoteDraftRecovery() {
        for (scenario in listOf("retry", "recreate", "stale")) {
            val bytes = ("Page note $scenario ${UUID.randomUUID()}\n" +
                (1..340).joinToString("\n") { "Harbor entry $it. The lantern is lit." }).toByteArray()
            lateinit var book: Book
            withResumedTestBook("Page note $scenario.txt", bytes, "OFF", ReaderLayout.SINGLE,
                prepare = { _, imported -> book = imported }) { original ->
                var activity = original
                try {
                    Library(targetContext).use { library ->
                        fun position() = library.books().single { it.id == book.id }.let { it.page to it.sourceOffset }
                        multilingualFolio(activity, 1)
                        clickMultilingualControl(activity, R.string.next_page)
                        val folio = multilingualFolio(activity, 2)
                        val anchor = position()
                        val offset = checkNotNull(anchor.second)
                        val pageStart = NativeDocument.open(library.file(book), book).use { doc ->
                            val start = checkNotNull(doc.sourceOffset(anchor.first))
                            val adjacent = if (offset == start) start + 1 else start
                            check(doc.pageAtOffset(adjacent) == anchor.first)
                            library.saveMark(book.id, anchor.first, "Adjacent note", adjacent, bookmarked = false)
                            val other = if (anchor.first == 0) 1 else 0
                            library.saveMark(book.id, other, "Other note", checkNotNull(doc.sourceOffset(other)), bookmarked = false)
                            start
                        }
                        val owner = "fixture-account"
                        val before = "Original note $scenario"
                        val target = checkNotNull(library.addCloudBookmark(book.id,
                            PageMark(anchor.first, before, offset, bookmarkLabel = "燈臺 · الدفتر"), pageStart, owner))
                        check(target.slot == 1 && target.cloudBookmarkOwner == owner)
                        val rows = library.marks(book.id)
                        check(rows.size == 3 && target in rows)
                        fun expectRows(expected: PageMark) {
                            check(library.marks(book.id) == rows.map { if (it == target) expected else it }) {
                                "$scenario changed an unexpected page note, bookmark label, owner or anchor"
                            }
                        }
                        fun click(resource: Int) = clickAccessibilityNode(activity.getString(resource))
                        fun field(note: String) = waitForAccessibilityNode(note.take(15)) {
                            it.isVisibleToUser && it.isEditable && it.text?.toString() == note
                        }
                        val draft = "Changed $scenario draft\n" + "看海🌊 舊書籤 العربية. ".repeat(16) + "\nEnd of $scenario"
                        fun reject(message: Int) {
                            click(R.string.save)
                            val error = activity.getString(message)
                            waitForAccessibilityNode(error) { it.isVisibleToUser && it.text?.toString() == error }
                            click(R.string.ok)
                            field(draft)
                        }

                        sendReaderBookmarkShortcut(activity, shift = true)
                        val row = waitForAccessibilityNode(before) { it.isVisibleToUser && it.text?.contains(before) == true }
                        val button = generateSequence(row) { it.parent }.first { it.isClickable }
                        check(button.performAction(AccessibilityNodeInfo.ACTION_CLICK))
                        click(R.string.annotation_edit_note)
                        check(field(before).performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                            putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, draft)
                        }))
                        field(draft)
                        var expected = target.copy(note = draft)
                        when (scenario) {
                            "retry" -> {
                                check(book.id.matches(Regex("[0-9a-f]{64}")))
                                val db = library.writableDatabase
                                db.execSQL("""
                                    CREATE TRIGGER reject_page_note_retry BEFORE INSERT ON page_marks
                                    WHEN NEW.book_id = '${book.id}' AND NEW.page = ${target.page} AND NEW.slot = ${target.slot}
                                    BEGIN SELECT RAISE(ABORT, 'reject page note until retry'); END
                                """.trimIndent())
                                try {
                                    reject(R.string.annotation_save_failed)
                                    expectRows(target)
                                } finally {
                                    db.execSQL("DROP TRIGGER IF EXISTS reject_page_note_retry")
                                }
                            }
                            "recreate" -> {
                                activity = recreateReader(original)
                                field(draft)
                                expectRows(target)
                            }
                            "stale" -> {
                                expected = checkNotNull(library.updateCloudBookmarkLabel(book.id, target, "Renamed remotely", owner))
                                reject(R.string.annotation_page_note_changed)
                                expectRows(expected)
                            }
                        }
                        if (scenario == "stale") click(R.string.cancel) else {
                            click(R.string.save)
                            click(R.string.close)
                        }
                        waitForReaderView(activity, "reading window after page note $scenario") { activity.takeIf { it.hasWindowFocus() } }
                        expectRows(expected)
                        check(multilingualFolio(activity, 2) == folio && position() == anchor)
                        check(library.file(book).readBytes().contentEquals(bytes))
                        sendStatus(1, Bundle().apply {
                            putString("stream", "\nPAGE NOTE PASS $scenario folio=2 sourcePage=${target.page + 1} slot=${target.slot} offset=$offset\n")
                        })
                    }
                } finally {
                    if (activity !== original) {
                        runOnMainSync { activity.finish() }
                        waitForIdleSync()
                    }
                }
            }
        }
    }

    private fun verifyBookmarkMigration() {
        val name = "legacy-bookmarks-${UUID.randomUUID()}.db"
        val folder = File(targetContext.cacheDir, name)
        val pageMarks = listOf(PageMark(0, "Saved before upgrade", 0), PageMark(0, "", 20, 1))
        try {
            val id = Library(targetContext, name, folder).use { library ->
                val book = library.importBook("Legacy Bookmarks.txt", "A preserved bookmark and note. ".repeat(50).byteInputStream())
                for (mark in pageMarks) library.saveMark(book.id, mark.page, mark.note, mark.sourceOffset, mark.slot)
                book.id
            }
            android.database.sqlite.SQLiteDatabase.openDatabase(targetContext.getDatabasePath(name).path, null,
                android.database.sqlite.SQLiteDatabase.OPEN_READWRITE).use { db ->
                restoreLegacyPageMarkBookmarks(db)
                db.version = 29
            }
            Library(targetContext, name, folder).use { library ->
                check(library.readableDatabase.version == 32 && library.marks(id) == pageMarks)
                check(!library.toggleBookmark(id, 0, 0, 0))
                check(library.marks(id) == listOf(pageMarks[0].copy(bookmarked = false), pageMarks[1]))
            }
            Library(targetContext, name, folder).use { library ->
                check(library.marks(id) == listOf(pageMarks[0].copy(bookmarked = false), pageMarks[1]))
            }
            sendStatus(1, Bundle().apply { putString("stream", "\nREADER BOOKMARK PASS v29 migration\n") })
        } finally {
            targetContext.deleteDatabase(name)
            folder.deleteRecursively()
        }
    }

    private fun sendReaderBookmarkShortcut(activity: Activity, shift: Boolean = false, repeat: Boolean = false) {
        sendReaderShortcut(activity, KeyEvent.KEYCODE_D, shift, repeat, control = true)
    }

    private fun sendReaderShortcut(activity: Activity, code: Int, shift: Boolean = false, repeat: Boolean = false,
                                   control: Boolean = false) {
        waitForReaderView(activity, "focused reader for native keyboard event") { activity.takeIf { it.hasWindowFocus() } }
        val time = SystemClock.uptimeMillis()
        val modifiers = (if (control) KeyEvent.META_CTRL_ON or KeyEvent.META_CTRL_LEFT_ON else 0) or
            (if (shift) KeyEvent.META_SHIFT_ON or KeyEvent.META_SHIFT_LEFT_ON else 0)
        fun event(action: Int, count: Int) = KeyEvent(time, SystemClock.uptimeMillis(), action, code,
            count, modifiers, android.view.KeyCharacterMap.VIRTUAL_KEYBOARD, 0, 0, InputDevice.SOURCE_KEYBOARD)
        check(uiAutomation.injectInputEvent(event(KeyEvent.ACTION_DOWN, 0), true))
        if (repeat) check(uiAutomation.injectInputEvent(event(KeyEvent.ACTION_DOWN, 1), true))
        check(uiAutomation.injectInputEvent(event(KeyEvent.ACTION_UP, 0), true))
        waitForIdleSync()
    }

    private fun verifyReaderFindContinuity(): String {
        val name = "Find Continuity QA"
        val otherName = "Find Continuity Other"
        val opening = "The original reading position."
        val term = "HarborTrace"
        val firstHit = "$term result 252"
        val secondHit = "$term result 253"
        val text = buildString {
            append(opening).append("\n\n").append(UUID.randomUUID()).append("\n\n")
            for (index in 1..255) append("$term result $index. This is a separate search occurrence.\n\n")
        }
        val library = Library(targetContext)
        val other = library.importBook("$otherName.txt", "Another book opens here. ${UUID.randomUUID()}".byteInputStream())
        try {
            withResumedTestBook("$name.txt", text.toByteArray(), "OFF", ReaderLayout.SINGLE) { activity ->
                multilingualText(activity, opening)
                val id = library.books().single { it.title == name }.id
                fun find(resource: Int) = clickAccessibilityNode(activity.getString(resource))
                fun resultRow(excerpt: String): AccessibilityNodeInfo {
                    var row: AccessibilityNodeInfo? = waitForAccessibilityNode(excerpt) {
                        it.isVisibleToUser && it.text?.contains(excerpt) == true
                    }
                    while (row != null && !row.isClickable) row = row.parent
                    return checkNotNull(row) { "No selectable result row for $excerpt" }
                }
                fun openResult(excerpt: String) {
                    check(resultRow(excerpt).performAction(AccessibilityNodeInfo.ACTION_CLICK))
                    multilingualText(activity, excerpt)
                    val saved = library.books().single { it.id == id }
                    check(saved.sourceOffset == text.indexOf(excerpt)) { "Wrong source offset for $excerpt: ${saved.sourceOffset}" }
                }
                fun expectQuery(value: String) {
                    val field = checkNotNull(editableAccessibilityNode(uiAutomation.rootInActiveWindow))
                    if (value.isEmpty()) check(field.isShowingHintText || field.text.isNullOrEmpty()) { field.text.toString() }
                    else check(field.text?.toString() == value) { "Find query was lost: expected $value, got ${field.text}" }
                }
                fun hasSavedResults(): Boolean {
                    val label = activity.getString(R.string.search_results)
                    return uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(label).orEmpty().any {
                        it.isVisibleToUser && it.isClickable && it.text?.toString() == label
                    }
                }
                enterMultilingualSearch(activity, term)
                find(R.string.find)
                find(R.string.more_search_results)
                openResult(firstHit)

                openMultilingualSearch(activity)
                expectQuery(term)
                find(R.string.search_results)
                val resumedHit = resultRow(firstHit)
                check(resumedHit.isSelected || resumedHit.collectionItemInfo?.isSelected == true) {
                    "The resumed result batch did not mark its current hit"
                }
                find(R.string.close)
                openMultilingualSearch(activity)
                expectQuery(term)
                find(R.string.search_results)
                openResult(secondHit)
                clickMultilingualControl(activity, R.string.return_to_origin)
                multilingualText(activity, firstHit)
                clickMultilingualControl(activity, R.string.return_to_origin)
                multilingualText(activity, opening)

                openMultilingualSearch(activity)
                waitForAccessibilityNode(activity.getString(R.string.clear_search)) {
                    it.isClickable && it.contentDescription?.toString() == activity.getString(R.string.clear_search)
                }.also { check(it.performAction(AccessibilityNodeInfo.ACTION_CLICK)) }
                expectQuery("")
                check(!hasSavedResults())
                find(R.string.cancel)
                val draft = "A different, unsubmitted query"
                enterMultilingualSearch(activity, draft)
                find(R.string.cancel)
                openMultilingualSearch(activity)
                expectQuery(draft)
                check(!hasSavedResults())
                find(R.string.cancel)

                val currentBook = library.books().single { it.id == id }
                val encoding = NativeDocument.open(library.file(currentBook), currentBook).use { it.textEncoding.orEmpty().uppercase() }
                clickMultilingualControl(activity, R.string.layout)
                chooseVisibleReaderOption(activity.getString(R.string.encoding_current, encoding))
                chooseVisibleReaderOption(activity.getString(R.string.encoding_utf8))
                waitForReaderView(activity, "finished explicit UTF-8 reload") { view ->
                    view.takeIf { activity.hasWindowFocus() && library.books().single { it.id == id }
                        .textEncodingOverride == TextEncoding.UTF8.name }
                }
                multilingualText(activity, opening)
                openMultilingualSearch(activity)
                expectQuery("")
                check(!hasSavedResults())
                find(R.string.cancel)
                enterMultilingualSearch(activity, draft)
                find(R.string.cancel)

                clickMultilingualControl(activity, R.string.back)
                clickMultilingualControl(activity, R.string.back)
                clickMultilingualControl(activity, R.string.library)
                val card = waitForAccessibilityNode(otherName) {
                    it.isVisibleToUser && it.isClickable && it.contentDescription?.startsWith(otherName) == true
                }
                check(card.performAction(AccessibilityNodeInfo.ACTION_CLICK))
                multilingualText(activity, "Another book opens here.")
                openMultilingualSearch(activity)
                expectQuery("")
                check(!hasSavedResults())
                find(R.string.cancel)
            }
            return "PASS: Android Find restored the second batch and selected hit, preserved two source returns, " +
                "retained an unsubmitted draft and cleared search on user request, encoding change and book change"
        } finally {
            library.writableDatabase.delete("books", "id = ?", arrayOf(other.id))
            library.file(other).delete()
            library.close()
        }
    }

    private fun readerMatchButton(activity: Activity, direction: Int, enabled: Boolean): Rect {
        val title = activity.getString(if (direction < 0) R.string.previous_search_match else R.string.next_search_match)
        // On API 26 the active accessibility window can still be the dismissed results
        // dialog. Read the visible button in the resumed reader, then tap its screen bounds.
        return waitForReaderView(activity, "$title enabled=$enabled") { view ->
            if (!activity.hasWindowFocus() || !view.isClickable || view.contentDescription?.toString() != title ||
                view.isEnabled != enabled) return@waitForReaderView null
            val node = view.createAccessibilityNodeInfo()
            val bounds = Rect().also(node::getBoundsInScreen)
            bounds.takeIf { !it.isEmpty && node.isVisibleToUser && node.isEnabled == enabled &&
                node.contentDescription?.toString() == title }
        }
    }

    private fun tapReaderMatch(activity: Activity, direction: Int) {
        val bounds = readerMatchButton(activity, direction, enabled = true)
        check(!bounds.isEmpty)
        tapReaderScreenPoint(bounds.centerX(), bounds.centerY())
    }

    private fun scrollResultsTo(position: Int) {
        fun list(node: AccessibilityNodeInfo?): AccessibilityNodeInfo? {
            if (node == null || node.className == "android.widget.ListView") return node
            return (0 until node.childCount).firstNotNullOfOrNull { list(node.getChild(it)) }
        }
        // ListView accepts the action before its animated scroll completes. Wait for the
        // requested row, including when the list is short enough to fit without scrolling.
        var rows = emptyList<Int>()
        repeat(3) {
            val results = checkNotNull(list(uiAutomation.rootInActiveWindow))
            val accepted = results.performAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_TO_POSITION.id,
                Bundle().apply { putInt(AccessibilityNodeInfo.ACTION_ARGUMENT_ROW_INT, position) })
            repeat(if (accepted) 80 else 1) {
                val visible = list(uiAutomation.rootInActiveWindow)
                if (visible != null) {
                    rows = (0 until visible.childCount).mapNotNull { visible.getChild(it)?.collectionItemInfo?.rowIndex }
                    if (position in rows || (rows.isEmpty() && accepted && visible.childCount > 0)) return
                }
                SystemClock.sleep(100)
            }
        }
        error("Search result list did not scroll to position $position, visible rows: $rows")
    }

    private fun verifyPdfAdjacentFind(): String {
        // The fixture uses the PDFBox fallback before MainActivity.onCreate on older systems.
        com.tom_roush.pdfbox.android.PDFBoxResourceLoader.init(targetContext)
        val fixture = pdfSearchBatchFixture() + "\n% ${UUID.randomUUID()}\n".encodeToByteArray()
        val term = "query"
        val recognized = mapOf(1 to "scanned query")
        lateinit var bookId: String
        lateinit var hits: List<AndroidPdfSearch.Hit>
        withResumedTestBook("PDF Adjacent Find QA.pdf", fixture, "OFF", ReaderLayout.SINGLE,
            prepare = { library, book ->
                bookId = book.id
                library.saveOcr(book.id, 1, recognized.getValue(1))
                fun batch(cursor: AndroidPdfSearch.Cursor) = checkNotNull(
                    AndroidPdfSearch.find(library.file(book), term, recognized, targetContext.cacheDir, cursor))
                val first = batch(AndroidPdfSearch.Cursor())
                check(first.next == AndroidPdfSearch.Cursor(0, 251))
                hits = first.hits + batch(checkNotNull(first.next)).hits
                check(hits.size == 256 && hits.last().let { it.page == 1 && it.fromOcr && it.bounds.isEmpty() })
                check(hits.take(255).withIndex().all { (i, hit) ->
                    hit.page == 0 && hit.ordinal == i + 1 && hit.bounds.isNotEmpty()
                })
                check(hits[249].bounds.first().centerX() < hits[250].bounds.first().centerX())
            }) { original ->
            var activity = original
            fun recreate() {
                val monitor = addMonitor(MainActivity::class.java.name, null, false)
                try {
                    runOnMainSync { activity.recreate() }
                    activity = checkNotNull(monitor.waitForActivityWithTimeout(20_000))
                    check(activity !== original)
                } finally {
                    removeMonitor(monitor)
                }
            }
            fun click(resource: Int) = clickAccessibilityNode(activity.getString(resource))
            fun result(number: Int): AccessibilityNodeInfo {
                val hit = hits[number - 1]
                val kind = if (hit.fromOcr) "OCR" else activity.getString(R.string.search_match, hit.ordinal)
                val caption = "${activity.getString(R.string.physical_page, hit.page + 1)} · $kind"
                val label = waitForAccessibilityNode(caption) { it.isVisibleToUser && it.text?.toString() == caption }
                return generateSequence(label) { it.parent }.first { it.isClickable }
            }
            fun reopenSelected(number: Int) {
                check(openMultilingualSearch(activity).text?.toString() == term)
                click(R.string.search_results)
                val row = result(number)
                check(row.isSelected || row.collectionItemInfo?.isSelected == true) {
                    "PDF search reopened without selecting hit $number"
                }
            }
            try {
                PdfSearchPaint().use { paint ->
                    fun expect(number: Int?, checkList: Boolean = false) {
                        val hit = number?.let { hits[it - 1] }
                        waitForReaderView(activity, "PDF hit $number, page ${hit?.page ?: 0}, paint ${hit?.bounds}") { view ->
                            Unit.takeIf {
                                view is FixedPageView && activity.hasWindowFocus() && view.originalPage == (hit?.page ?: 0) &&
                                    view.width > 0 && view.height > 0 && paint.matches(view, hit?.bounds.orEmpty())
                            }
                        }
                        if (number == null) {
                            runOnMainSync {
                                val controls = ArrayList<View>()
                                for (resource in listOf(R.string.previous_search_match, R.string.next_search_match)) {
                                    activity.window.decorView.findViewsWithText(controls, activity.getString(resource),
                                        View.FIND_VIEWS_WITH_CONTENT_DESCRIPTION)
                                }
                                check(controls.none { it.isShown }) { "A stale PDF navigation button is still visible" }
                            }
                        } else {
                            readerMatchButton(activity, -1, enabled = number > 1)
                            readerMatchButton(activity, 1, enabled = number < hits.size)
                            if (hit?.fromOcr == true) {
                                val label = activity.getString(R.string.ocr_page, hit.page + 1)
                                waitForReaderView(activity, label) { view ->
                                    view.takeIf { it is TextView && it.text.toString() == label && it.getGlobalVisibleRect(Rect()) }
                                }
                            }
                            if (checkList) {
                                reopenSelected(number)
                                click(R.string.close)
                                waitForReaderView(activity, "PDF reader focus") { activity.takeIf { it.hasWindowFocus() } }
                            }
                        }
                    }
                    fun backTo(number: Int?) {
                        clickMultilingualControl(activity, R.string.return_to_origin)
                        expect(number, checkList = true)
                    }
                    expect(null)
                    enterMultilingualSearch(activity, term)
                    click(R.string.find)
                    result(1)
                    scrollResultsTo(249)
                    check(result(250).performAction(AccessibilityNodeInfo.ACTION_CLICK))
                    expect(250)
                    tapReaderMatch(activity, 1)
                    expect(251, checkList = true)
                    tapReaderMatch(activity, -1)
                    expect(250, checkList = true)
                    backTo(251)
                    backTo(250)
                    backTo(null)

                    reopenSelected(250)
                    scrollResultsTo(0)
                    check(result(1).performAction(AccessibilityNodeInfo.ACTION_CLICK))
                    expect(1)
                    sendReaderShortcut(activity, KeyEvent.KEYCODE_F3)
                    expect(2)
                    sendReaderShortcut(activity, KeyEvent.KEYCODE_F3, shift = true)
                    expect(1)
                    reopenSelected(1)
                    click(R.string.more_search_results)
                    result(251)
                    scrollResultsTo(4)
                    check(result(255).performAction(AccessibilityNodeInfo.ACTION_CLICK))
                    expect(255)
                    tapReaderMatch(activity, 1)
                    expect(256, checkList = true)
                    recreate()
                    expect(256, checkList = true)
                    tapReaderMatch(activity, -1)
                    expect(255, checkList = true)
                    backTo(256)
                    backTo(255)
                    backTo(1)
                    enterMultilingualSearch(activity, "queryX")
                    click(R.string.cancel)
                    waitForReaderView(activity, "draft dismissed") { activity.takeIf { it.hasWindowFocus() } }
                    clickMultilingualControl(activity, R.string.return_to_origin)
                    waitForReaderView(activity, "draft retained at hit 2") { view ->
                        Unit.takeIf { view is FixedPageView && activity.hasWindowFocus() && paint.matches(view, hits[1].bounds) }
                    }
                    enterMultilingualSearch(activity, term)
                    click(R.string.search_results)
                    val restored = result(2)
                    check(restored.isSelected || restored.collectionItemInfo?.isSelected == true)
                    click(R.string.close)
                    expect(2)
                    openMultilingualSearch(activity)
                    click(R.string.clear_search)
                    click(R.string.cancel)
                    expect(null)
                    backTo(null)

                    enterMultilingualSearch(activity, term)
                    click(R.string.find)
                    check(result(1).performAction(AccessibilityNodeInfo.ACTION_CLICK))
                    expect(1)
                    tapReaderMatch(activity, 1)
                    expect(2)
                    enterMultilingualSearch(activity, "scanned")
                    click(R.string.find)
                    result(256)
                    click(R.string.close)
                    expect(null)
                    backTo(null)
                }
            } finally {
                if (activity !== original) {
                    runOnMainSync { activity.finish() }
                    waitForIdleSync()
                }
            }
            Library(targetContext).use { library ->
                val book = library.books().single { it.id == bookId }
                check(book.page == 0 && library.pdfHighlights(bookId).isEmpty())
                check(library.recognizedPages(bookId) == recognized && library.file(book).readBytes().contentEquals(fixture))
            }
        }
        return "PASS: Android PDF adjacent matches 250↔251, F3/Shift+F3 1↔2, 255↔OCR, exact paint, recreation, drafts, clear and new query history"
    }

    private inner class PrintedFindUi(val activity: Activity, val epub: Epub) {
        private fun label(id: Int, vararg args: Any) = activity.getString(id, *args)

        fun readerFocus() = waitForReaderView(activity, "EPUB reader focus") { activity.takeIf { it.hasWindowFocus() } }

        fun enter(term: String): Int {
            readerFocus()
            val field = openMultilingualSearch(activity)
            check(field.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, term)
            }))
            return field.windowId
        }

        // A dismissed dialog can still appear in rootInActiveWindow, especially on API 26.
        // Address buttons in the editor's own window and wait for each new dialog's title.
        fun control(window: Int, resource: Int, vararg args: Any): AccessibilityNodeInfo {
            val text = label(resource, *args)
            return waitForAccessibilityNode(text) {
                it.windowId == window && it.isVisibleToUser && it.isEnabled && it.isClickable &&
                    (it.text?.toString()?.equals(text, ignoreCase = true) == true || it.contentDescription?.toString() == text)
            }
        }

        fun dialog(resource: Int): Int {
            val title = label(resource)
            return waitForAccessibilityNode(title) {
                it.isVisibleToUser && !it.isClickable && it.text?.toString() == title
            }.windowId
        }

        fun choose(term: String, entries: List<EpubPrintedPage>, index: Int) {
            check(epub.printedPageFindMatches(term) == entries) { "Unexpected original page candidates for '$term'" }
            val editor = enter(term)
            control(editor, R.string.find)
            if (term == "2") control(editor, R.string.search_go_to_page, 2)
            check(control(editor, R.string.find_printed_pages, entries.first().label, entries.size)
                .performAction(AccessibilityNodeInfo.ACTION_CLICK))
            val picker = dialog(R.string.original_pages)
            val rows = entries.mapIndexed { position, entry ->
                val text = listOfNotNull(entry.label, label(R.string.chapter_number, entry.chapter + 1),
                    entry.chapterTitle.takeIf(String::isNotBlank), entry.occurrence?.let { label(R.string.printed_page_occurrence, it) }
                ).joinToString(" · ")
                val caption = waitForAccessibilityNode(text) {
                    it.windowId == picker && it.isVisibleToUser && it.text?.toString() == text
                }
                val row = generateSequence(caption) { it.parent }.first { it.isClickable }
                row.collectionItemInfo?.let { check(it.rowIndex == position) { "Wrong order for $text" } }
                row
            }
            check(rows[index].refresh() && rows[index].performAction(AccessibilityNodeInfo.ACTION_CLICK))
            readerFocus()
        }

        fun back() {
            clickMultilingualControl(activity, R.string.return_to_origin)
            readerFocus()
        }
    }

    private fun verifyEpubPrintedFind(): String {
        fun edition(asset: String, title: String, verify: PrintedFindUi.(Library, Book) -> Unit) {
            val fixture = uniqueEpubFixture("multilingual/$asset.epub") { path, bytes ->
                // The printed edition can have more pages than the current layout.
                if (asset == "printed-find" && path == "EPUB/nav.xhtml") {
                    val nav = bytes.decodeToString()
                    val end = nav.indexOf("</ol>", nav.indexOf("""epub:type="page-list""""))
                    nav.replaceRange(end, end, """<li><a href="chapter-3.xhtml#south">9999</a></li>""").encodeToByteArray()
                } else bytes
            }
            var id: String? = null
            try {
                withResumedTestBook("$title.epub", fixture, "OFF", ReaderLayout.SINGLE,
                    prepare = { _, book -> id = book.id }) { activity ->
                    Library(targetContext).use { library ->
                        val book = library.books().single { it.id == id }
                        check(book.title == title)
                        NativeDocument.open(library.file(book), book).use { document ->
                            val reader = PrintedFindUi(activity, document as Epub)
                            reader.readerFocus()
                            reader.verify(library, book)
                        }
                        check(library.file(book).readBytes().contentEquals(fixture))
                        check(library.highlights(book.id).isEmpty() && library.pdfHighlights(book.id).isEmpty())
                    }
                }
            } finally {
                id?.let { targetContext.getSharedPreferences("measured_folios", Context.MODE_PRIVATE).edit().remove(it).commit() }
            }
        }
        fun Library.exact(book: Book, target: EpubPrintedPage? = null) {
            val saved = books().single { it.id == book.id }
            check(saved.page == (target?.page ?: 0) && (saved.sourceOffset ?: 0) == (target?.targetOffset ?: 0)) {
                "Expected ${book.title} at $target, got ${saved.page}:${saved.sourceOffset}"
            }
        }
        edition("printed-find", "Printed Tide Ledger") { library, book ->
            val pages = epub.printedPages
            check(pages.map { it.label } == listOf("2", "12", "2", "i", "I", "Plate A", "9999")) { pages }
            val twos = pages.filter { it.label == "2" }
            check(twos.map { it.chapter } == listOf(1, 2) && twos.all { it.chapterTitle == "Tide Log" && it.occurrence == null })
            check(pages.drop(3).map { it.chapter } == listOf(1, 2, 2, 2))
            check(epub.printedPageFindMatches("Plate").isEmpty() && epub.printedPageFindMatches(" ").isEmpty())
            val opening = "Harbor opening."
            fun original() {
                multilingualText(activity, opening)
                multilingualFolio(activity, 1)
                library.exact(book)
            }
            original()
            check(multilingualFolio(activity).second > 2)
            // A selection is a literal text search even when its entire contents are a page label.
            activateNativeTextAction(activity, "2", R.string.find_in_book)
            val selectedResults = dialog(R.string.search_results)
            waitForAccessibilityNode(opening) {
                it.windowId == selectedResults && it.isVisibleToUser && it.text?.contains(opening) == true
            }
            check(control(selectedResults, R.string.close).performAction(AccessibilityNodeInfo.ACTION_CLICK))
            readerFocus()
            original()
            for ((index, marker) in listOf(1 to "South pier.", 0 to "North pier.")) {
                val target = twos[index]
                check(epub.text(target.page).startsWith(marker, checkNotNull(target.targetOffset)))
                choose("2", twos, index)
                multilingualText(activity, marker)
                library.exact(book, target)
                back()
                original()
            }
            val numeric = enter("2")
            check(control(numeric, R.string.search_go_to_page, 2).performAction(AccessibilityNodeInfo.ACTION_CLICK))
            readerFocus()
            multilingualFolio(activity, 2)
            back()
            original()
            check(multilingualFolio(activity).second < 9999)
            val large = enter("9999")
            val suggestion = control(large, R.string.find_printed_pages, "9999", 1)
            val error = activity.getString(R.string.search_page_out_of_range)
            check(checkNotNull(uiAutomation.rootInActiveWindow).findAccessibilityNodeInfosByText(error)
                .none { it.isVisibleToUser }) { "Valid printed page was marked out of range" }
            check(suggestion.performAction(AccessibilityNodeInfo.ACTION_CLICK))
            check(control(dialog(R.string.original_pages), R.string.cancel).performAction(AccessibilityNodeInfo.ACTION_CLICK))
            waitForAccessibilityNode("9999") {
                it.windowId == large && it.isEditable && it.text?.toString() == "9999"
            }
            check(control(large, R.string.cancel).performAction(AccessibilityNodeInfo.ACTION_CLICK))
            readerFocus()
            original()
            choose("9999", listOf(pages.last()), 0)
            multilingualText(activity, "South pier.")
            library.exact(book, pages.last())
            back()
            original()
            for ((term, target) in listOf("12" to pages[1], "i" to pages[3], "I" to pages[4], "pLaTe  a" to pages[5])) {
                choose(term, listOf(target), 0)
                library.exact(book, target)
                back()
                original()
            }
            val editor = enter("2")
            control(editor, R.string.find_printed_pages, "2", 2)
            check(control(editor, R.string.find).performAction(AccessibilityNodeInfo.ACTION_CLICK))
            val results = dialog(R.string.search_results)
            val caption = activity.getString(R.string.search_match, 1)
            val hit = waitForAccessibilityNode(caption) {
                it.windowId == results && it.isVisibleToUser && it.text?.endsWith(" · $caption") == true
            }
            check(generateSequence(hit) { it.parent }.first { it.isClickable }.performAction(AccessibilityNodeInfo.ACTION_CLICK))
            readerFocus()
            waitForReaderView(activity, "underlined numeric text in the opening chapter") { view ->
                val text = (view as? TextView)?.text as? android.text.Spanned ?: return@waitForReaderView null
                val start = text.indexOf('2')
                Unit.takeIf { start >= 0 && text.getSpans(start, start + 1, UnderlineSpan::class.java)
                    .any { text.getSpanStart(it) == start && text.getSpanEnd(it) == start + 1 } }
            }
            readerMatchButton(activity, -1, enabled = false)
            readerMatchButton(activity, 1, enabled = false)
            val field = openMultilingualSearch(activity)
            check(field.text?.toString() == "2")
            control(field.windowId, R.string.search_results)
            check(control(field.windowId, R.string.clear_search).performAction(AccessibilityNodeInfo.ACTION_CLICK))
            check(field.refresh() && (field.isShowingHintText || field.text.isNullOrEmpty()))
            val root = checkNotNull(uiAutomation.rootInActiveWindow)
            check(root.windowId == field.windowId && listOf(activity.getString(R.string.find_printed_pages, "2", 2),
                activity.getString(R.string.search_go_to_page, 2), activity.getString(R.string.search_results)).none { label ->
                root.findAccessibilityNodeInfosByText(label).any { it.isVisibleToUser && it.isClickable }
            })
            check(control(field.windowId, R.string.cancel).performAction(AccessibilityNodeInfo.ACTION_CLICK))
            readerFocus()
            original()
        }
        edition("printed-find-vertical", "Vertical Tide Ledger") { library, book ->
            val entries = epub.printedPages
            check(entries.map { it.occurrence } == listOf(1, 2) && entries.all { it.label == "ix" && it.chapter == 1 })
            fun checkAnchor(index: Int) {
                val marker = if (index == 0) "北の灯台。" else "南の灯台。"
                multilingualVertical(activity, marker, verifyAnnotations = false)
                library.exact(book, entries[index])
            }
            choose("ix", entries, 1)
            checkAnchor(1)
            choose("ix", entries, 0)
            checkAnchor(0)
            back()
            checkAnchor(1)
            back()
            library.exact(book)
        }
        edition("printed-find-fixed", "Fixed Tide Ledger") { library, book ->
            val entries = epub.printedPages
            check(entries.map { it.fixedFragment } == listOf("upper", "lower"))
            check(entries.map { it.occurrence } == listOf(1, 2) && entries.all { it.label == "ix" && it.page == 1 })
            applyAccessibleReaderZoom(activity)
            fun fixedCenter(y: Float) {
                waitForReaderView(activity, "zoomed fixed page centered on fragment at $y") { view ->
                    if (view !is FixedPublicationView || !activity.hasWindowFocus() || view.originalPage != 1)
                        return@waitForReaderView null
                    val center = view.captureCenter() ?: return@waitForReaderView null
                    val web = (0 until view.childCount).map(view::getChildAt).filterIsInstance<FixedPublicationWebView>().single()
                    val targetY = web.y + web.pivotY + (web.height * y - web.pivotY) * web.scaleY
                    val visible = Rect()
                    Unit.takeIf { kotlin.math.abs(center.y - y) < .04f && web.scaleY > 2f &&
                        view.getLocalVisibleRect(visible) && targetY.roundToInt() in visible.top until visible.bottom }
                }
            }
            choose("ix", entries, 1)
            fixedCenter(.8f)
            choose("ix", entries, 0)
            fixedCenter(.2f)
            back()
            fixedCenter(.8f)
            back()
            multilingualFolio(activity, 1)
            library.exact(book)
        }
        return "PASS: Android EPUB printed Find distinguishes original labels, screen pages and text, exact case and whitespace, " +
            "out-of-layout labels and cancellation, repeat titles, vertical NCX and zoomed fixed fragments with return history"
    }

    private fun verifyReflowAdjacentFind(): String {
        val term = "HarborStep"
        val opening = "Opening for adjacent EPUB search."
        val ocrSource = "The original chapter containing only an OCR search result."
        val ocrMarker = "$term saved OCR to skip"
        fun passage(number: Int) = "$term entry $number."
        val fixture = uniqueEpubFixture("mobile-epub-links.epub") { path, bytes ->
            val markup = bytes.decodeToString()
            when (path) {
                "EPUB/package.opf" -> markup.replace("<itemref idref=\"ch1\"/>",
                    "<itemref idref=\"ch1\"/><itemref idref=\"footnotes\"/>").encodeToByteArray()
                "EPUB/chapter-1.xhtml", "EPUB/chapter-2.xhtml" -> {
                    val first = path.endsWith("chapter-1.xhtml")
                    val entries = (if (first) 1..250 else 251..253).joinToString("") { "<p>${passage(it)}</p>" }
                    markup.replace(Regex("<body[^>]*>[\\s\\S]*</body>"),
                        "<body>${if (first) "<p>$opening</p>" else ""}$entries</body>").encodeToByteArray()
                }
                "EPUB/notes.xhtml" -> markup.replace(Regex("<body[^>]*>[\\s\\S]*</body>"),
                    "<body><p>$ocrSource</p></body>").encodeToByteArray()
                else -> bytes
            }
        }
        lateinit var bookId: String
        lateinit var expected: List<ReaderOcr.Hit>
        withResumedTestBook("Reflow Adjacent Find QA.epub", fixture, "OFF", ReaderLayout.SINGLE,
            prepare = { library, book ->
                bookId = book.id
                NativeDocument.open(library.file(book), book).use { document ->
                    val ocrPage = (0 until document.pageCount).single {
                        document.text(it)?.contains(ocrSource) == true
                    }
                    library.saveOcr(book.id, ocrPage, ocrMarker)
                    expected = ReaderOcr.search(document, mapOf(ocrPage to ocrMarker), term)
                    check(expected.size == 254 && expected[250].fromOcr && expected[251].excerpt.contains(passage(251)))
                }
            }) { activity ->
            fun click(resource: Int) = clickAccessibilityNode(activity.getString(resource))
            fun entry(value: String): AccessibilityNodeInfo = waitForAccessibilityNode(value) {
                it.isVisibleToUser && it.text?.contains(value) == true
            }
            fun result(number: Int): AccessibilityNodeInfo {
                val caption = activity.getString(R.string.search_match, number)
                val label = waitForAccessibilityNode(caption) { it.isVisibleToUser && it.text?.endsWith(" · $caption") == true }
                return generateSequence(label) { it.parent }.first { it.isClickable }
            }
            fun checkMatch(number: Int) {
                val label = passage(number)
                waitForReaderView(activity, "painted native match for $label") { view ->
                    val text = (view as? TextView)?.text as? android.text.Spanned ?: return@waitForReaderView null
                    val start = text.indexOf(label)
                    if (start < 0 || !activity.hasWindowFocus()) return@waitForReaderView null
                    val marks = text.getSpans(start, start + term.length, android.text.style.UnderlineSpan::class.java)
                    Unit.takeIf { marks.any { text.getSpanStart(it) == start && text.getSpanEnd(it) == start + term.length } }
                }
                val hit = expected[if (number <= 250) number - 1 else number]
                Library(targetContext).use { library ->
                    val saved = library.books().single { it.id == bookId }
                    check(saved.page == hit.page && saved.sourceOffset == hit.offset) { "Wrong EPUB source for $label: $saved / $hit" }
                    check(library.highlights(bookId).isEmpty())
                }
            }
            multilingualText(activity, opening)
            enterMultilingualSearch(activity, term)
            click(R.string.find)
            result(1)
            scrollResultsTo(249)
            check(result(250).performAction(AccessibilityNodeInfo.ACTION_CLICK))
            checkMatch(250)
            tapReaderMatch(activity, 1)
            checkMatch(251)
            openMultilingualSearch(activity)
            click(R.string.search_results)
            val resumed = result(252)
            check(resumed.isSelected || resumed.collectionItemInfo?.isSelected == true)
            entry(ocrMarker)
            click(R.string.close)
            tapReaderMatch(activity, -1)
            checkMatch(250)
            click(R.string.return_to_origin)
            checkMatch(251)
            click(R.string.return_to_origin)
            checkMatch(250)
            click(R.string.return_to_origin)
            multilingualText(activity, opening)
            openMultilingualSearch(activity)
            click(R.string.search_results)
            click(R.string.more_search_results)
            val ocr = generateSequence(entry(ocrMarker)) { it.parent }.first { it.isClickable }
            check(ocr.performAction(AccessibilityNodeInfo.ACTION_CLICK))
            multilingualText(activity, ocrSource)
            fun absent() = check(listOf(R.string.previous_search_match, R.string.next_search_match).none { resource ->
                uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(activity.getString(resource)).orEmpty().any { it.isVisibleToUser }
            })
            absent()
            click(R.string.return_to_origin)
            multilingualText(activity, opening)
            enterMultilingualSearch(activity, term)
            click(R.string.find)
            waitForAccessibilityNode(activity.getString(R.string.search_results)) { it.isVisibleToUser }
            scrollResultsTo(0)
            check(result(1).performAction(AccessibilityNodeInfo.ACTION_CLICK))
            checkMatch(1)
            readerMatchButton(activity, -1, enabled = false)
            enterMultilingualSearch(activity, "No matching words here")
            click(R.string.find)
            waitForAccessibilityNode(activity.getString(R.string.no_matches)) { it.isVisibleToUser }
            click(R.string.ok)
            absent()
            Library(targetContext).use { library ->
                val book = library.books().single { it.id == bookId }
                check(library.file(book).readBytes().contentEquals(fixture))
            }
        }
        return "PASS: Native reflow EPUB match touch steps 250↔251 across batches skip available OCR; exact paint, selected row, history and query reset"
    }

    private fun verifyOcrFindInvalidation(): String {
        val oldText = "PrivateHarborOCR"
        val correctedText = "CorrectedHarborOCR"
        val otherText = "SiblingHarborOCR"
        val nativeText = "OriginalHarborText"
        val original = ByteArrayOutputStream().use { output ->
            val pdf = PdfDocument()
            try {
                val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { textSize = 30f }
                for ((index, text) in listOf(nativeText, oldText, otherText).withIndex()) {
                    val page = pdf.startPage(PdfDocument.PageInfo.Builder(500, 650, index + 1).create())
                    val scan = if (index == 0) null else
                        android.graphics.Bitmap.createBitmap(500, 650, android.graphics.Bitmap.Config.ARGB_8888)
                    try {
                        if (scan == null) page.canvas.drawText(text, 36f, 96f, paint)
                        else {
                            android.graphics.Canvas(scan).apply {
                                drawColor(android.graphics.Color.WHITE)
                                drawText(text, 36f, 96f, paint)
                            }
                            page.canvas.drawBitmap(scan, 0f, 0f, null)
                        }
                        pdf.finishPage(page)
                    } finally { scan?.recycle() }
                }
                pdf.writeTo(output)
            } finally { pdf.close() }
            output.toByteArray()
        }
        lateinit var book: Book
        withResumedTestBook("OCR Find Invalidation QA.pdf", original, "OFF", ReaderLayout.SINGLE,
            prepare = { library, imported ->
                book = imported
                library.saveOcr(book.id, 1, oldText)
                library.saveOcr(book.id, 2, otherText)
            }) { activity ->
            Library(targetContext).use { library ->
                fun click(resource: Int) = clickAccessibilityNode(activity.getString(resource))
                fun expectText(resource: Int) {
                    val text = activity.getString(resource)
                    waitForAccessibilityNode(text) { it.isVisibleToUser && it.text?.toString() == text }
                }
                fun openOcr() {
                    val control = waitForAccessibilityNode("OCR") {
                        it.isVisibleToUser && it.isClickable && (it.text?.toString() == "OCR" || it.contentDescription?.toString() == "OCR")
                    }
                    check(control.performAction(AccessibilityNodeInfo.ACTION_CLICK))
                    val title = activity.getString(R.string.ocr_page, 2)
                    waitForAccessibilityNode(title) { it.isVisibleToUser && it.text?.toString() == title }
                }
                fun awaitOcrEditor(): AccessibilityNodeInfo {
                    repeat(60) {
                        editableAccessibilityNode(uiAutomation.rootInActiveWindow)
                            ?.takeIf { it.refresh() && it.isVisibleToUser }?.let { return it }
                        SystemClock.sleep(100)
                    }
                    error("The current-page OCR editor did not become accessible")
                }
                fun editOcr(text: String) {
                    val field = awaitOcrEditor()
                    check(field.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                        putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, text)
                    }))
                    click(R.string.save)
                    expectText(R.string.ocr_saved)
                    check(library.recognizedPages(book.id) == mapOf(1 to text, 2 to otherText))
                    click(R.string.close)
                }
                fun searchAfterMutation(oldTerm: String) {
                    check(openMultilingualSearch(activity).text?.toString() == oldTerm)
                    val savedResults = activity.getString(R.string.search_results)
                    val stale = uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(savedResults).orEmpty()
                        .any { it.isVisibleToUser && it.isClickable && it.text?.toString() == savedResults }
                    check(!stale) { "Saved OCR result still offered after changing stored text: $oldTerm" }
                    click(R.string.find)
                    expectText(R.string.no_matches)
                    click(R.string.ok)
                    multilingualFolio(activity, 2, after = "editing OCR text")
                }
                multilingualFolio(activity, 1)
                findMultilingualEnding(activity, oldText)
                multilingualFolio(activity, 2, after = "opening the original OCR result")
                openOcr()
                click(R.string.ocr_clear_text)
                expectText(R.string.ocr_clear_confirmation)
                click(R.string.cancel)
                check(library.recognizedPages(book.id) == mapOf(1 to oldText, 2 to otherText))
                editOcr(oldText)
                check(openMultilingualSearch(activity).text?.toString() == oldText)
                click(R.string.search_results)
                waitForAccessibilityNode(oldText) { it.isVisibleToUser && it.text?.contains(oldText) == true }
                click(R.string.close)

                openOcr()
                click(R.string.ocr_clear_text)
                expectText(R.string.ocr_clear_confirmation)
                click(R.string.clear_query)
                expectText(R.string.ocr_cleared)
                check(library.recognizedPages(book.id) == mapOf(2 to otherText))
                click(R.string.close)
                searchAfterMutation(oldText)

                openOcr()
                editOcr(oldText)
                findMultilingualEnding(activity, oldText)
                openOcr()
                editOcr(correctedText)
                searchAfterMutation(oldText)
                findMultilingualEnding(activity, correctedText)
                multilingualFolio(activity, 2, after = "opening the corrected OCR result")
                clickMultilingualControl(activity, R.string.return_to_origin)
                multilingualFolio(activity, 1, after = "returning through the original OCR result")
                findMultilingualEnding(activity, otherText)
                multilingualFolio(activity, 3, after = "opening the unaffected OCR result")
                findMultilingualEnding(activity, nativeText)
                multilingualFolio(activity, 1, after = "opening the original PDF text result")
                check(library.file(book).readBytes().contentEquals(original))
            }
        }
        return "PASS: OCR cancellation and unchanged save kept the cached hit; clearing and replacing page 2 " +
            "removed its stale result, preserved the query and return position, and left page 3 OCR and original PDF text intact"
    }

    private fun findMultilingualEnding(activity: Activity, term: String) {
        enterMultilingualSearch(activity, term)
        clickAccessibilityNode(activity.getString(R.string.find))
        val excerpt = waitForAccessibilityNode(term) { it.isVisibleToUser && it.text?.contains(term) == true }
        var result: AccessibilityNodeInfo? = excerpt
        while (result != null && !result.isClickable) result = result.parent
        check(result?.performAction(AccessibilityNodeInfo.ACTION_CLICK) == true)
    }

    private fun recreateReader(original: Activity): Activity {
        val monitor = addMonitor(MainActivity::class.java.name, null, false)
        return try {
            runOnMainSync { original.recreate() }
            checkNotNull(monitor.waitForActivityWithTimeout(20_000)).also { check(it !== original) }
        } finally {
            removeMonitor(monitor)
        }
    }

    private fun recreateAnnotationEditor(original: Activity, draft: String, style: Int): Activity {
        fun field() = waitForAccessibilityNode(draft.take(15)) {
            it.isVisibleToUser && it.isEditable && it.text?.toString() == draft
        }
        check(field().performAction(AccessibilityNodeInfo.ACTION_SET_SELECTION, Bundle().apply {
            putInt(AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_START_INT, 1)
            putInt(AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_END_INT, 5)
        }))
        fun checkSelection() {
            val input = field()
            check(input.textSelectionStart == 1 && input.textSelectionEnd == 5) {
                "Lost note selection: ${input.textSelectionStart}..${input.textSelectionEnd}"
            }
        }
        checkSelection()
        val replacement = recreateReader(original)
        try {
            checkSelection()
            val label = replacement.getString(style)
            waitForAccessibilityNode(label) { it.isVisibleToUser && it.text?.toString() == label }
            return replacement
        } catch (failure: Throwable) {
            runOnMainSync { replacement.finish() }
            throw failure
        }
    }

    private fun chooseNoteStyle(activity: Activity, style: PdfMarkStyle) {
        val spinner = waitForAccessibilityNode(activity.getString(R.string.annotation_style)) {
            it.isVisibleToUser && it.className == "android.widget.Spinner"
        }
        check(spinner.performAction(AccessibilityNodeInfo.ACTION_CLICK))
        chooseVisibleReaderOption(activity.getString(style.titleResource))
    }

    private fun verifyReflowableNoteRetry(): String {
        val text = buildString {
            appendLine(UUID.randomUUID().toString())
            repeat(160) { appendLine("Note retry paragraph $it. A harbor ledger preserves the original quotation.") }
        }.toByteArray()
        val epub = uniqueEpubFixture("multilingual/en.epub")
        for ((format, bytes) in listOf("TXT" to text, "EPUB" to epub)) {
            lateinit var book: Book
            lateinit var entry: HighlightEntry
            val original = "Original $format note"
            val draft = "Retried $format note"
            withResumedTestBook("Note Retry QA.${format.lowercase()}", bytes, "OFF", ReaderLayout.SINGLE,
                prepare = { library, imported ->
                    book = imported
                    val segments = NativeDocument.open(library.file(book), book).use { doc ->
                        if (format == "TXT") {
                            val boundary = checkNotNull(doc.sourceOffset(1))
                            doc.textHighlightSegments(boundary - 16, boundary + 18).also { check(it.size == 2) }
                        } else {
                            val index = (0 until doc.pageCount).first { !doc.text(it).isNullOrBlank() }
                            val body = checkNotNull(doc.text(index))
                            val lower = body.indexOfFirst { !it.isWhitespace() }
                            val upper = minOf(lower + 18, body.length)
                            listOf(TextHighlight(index, lower, upper, body.substring(lower, upper)))
                        }
                    }
                    library.saveTextSelection(book.id, segments)
                    library.saveHighlightNote(book.id, library.highlightEntries(book.id).single(), original)
                    entry = library.highlightEntries(book.id).single()
                    check(entry.segments == segments && entry.note == original)
                }) { firstActivity ->
                var activity = firstActivity
                val library = Library(targetContext)
                try {
                    fun click(resource: Int) = clickAccessibilityNode(activity.getString(resource))
                    fun locateNote(note: String): AccessibilityNodeInfo = waitForAccessibilityNode(note) {
                        it.isVisibleToUser && it.text?.endsWith(" · $note") == true
                    }
                    fun editField(note: String): AccessibilityNodeInfo = waitForAccessibilityNode(note.take(15)) {
                        it.isVisibleToUser && it.isEditable && it.text?.toString() == note
                    }
                    val start = multilingualFolio(activity, 1)
                    val position = library.books().single { it.id == book.id }.let { it.page to it.sourceOffset }
                    clickMultilingualControl(activity, R.string.reading_tools)
                    clickMultilingualControl(activity, R.string.annotations)
                    fun openNote(before: String, after: String) {
                        val bounds = Rect().also(locateNote(before)::getBoundsInScreen)
                        check(!bounds.isEmpty)
                        tapReaderScreenPoint(bounds.centerX(), bounds.centerY())
                        click(R.string.annotation_edit_note)
                        check(editField(before).performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                            putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, after)
                        }))
                        editField(after)
                    }
                    openNote(original, draft)
                    val segment = entry.start
                    val table = if (entry.groupId == null) "text_highlights" else "epub_highlight_segments"
                    check(book.id.matches(Regex("[0-9a-f]{64}")))
                    val db = library.writableDatabase
                    db.execSQL("""
                        CREATE TRIGGER reject_reflowable_note_save BEFORE UPDATE OF note ON $table
                        WHEN OLD.book_id = '${book.id}' AND OLD.page = ${segment.page}
                            AND OLD.start_offset = ${segment.start} AND OLD.end_offset = ${segment.end}
                        BEGIN SELECT RAISE(ABORT, 'reject selected reflowable note update'); END
                    """.trimIndent())
                    try {
                        click(R.string.save)
                        val failure = activity.getString(R.string.annotation_save_failed)
                        waitForAccessibilityNode(failure) { it.isVisibleToUser && it.text?.toString() == failure }
                        check(library.highlightEntries(book.id).single() == entry)
                        click(R.string.ok)
                        editField(draft)
                    } finally {
                        db.execSQL("DROP TRIGGER reject_reflowable_note_save")
                    }
                    activity = recreateAnnotationEditor(activity, draft, entry.style.titleResource)
                    click(R.string.save)
                    locateNote(draft)
                    val saved = entry.copy(note = draft)
                    check(library.highlightEntries(book.id).single() == saved)
                    val secondDraft = "Edited $format again\n" + "燈臺🌊 한국어 العربية ".repeat(20)
                    openNote(draft, secondDraft)
                    chooseNoteStyle(activity, PdfMarkStyle.LAVENDER)
                    activity = recreateAnnotationEditor(activity, secondDraft, PdfMarkStyle.LAVENDER.titleResource)
                    library.saveHighlightNote(book.id, saved, "Changed elsewhere")
                    click(R.string.save)
                    val changed = activity.getString(R.string.annotation_page_note_changed)
                    waitForAccessibilityNode(changed) { it.isVisibleToUser && it.text?.toString() == changed }
                    click(R.string.ok)
                    editField(secondDraft)
                    check(library.highlightEntries(book.id).single() == saved.copy(note = "Changed elsewhere"))
                    click(R.string.cancel)
                    check(multilingualFolio(activity, start.first) == start)
                    check(library.books().single { it.id == book.id }.let { it.page to it.sourceOffset } == position)
                    check(library.file(book).readBytes().contentEquals(bytes))
                    sendStatus(1, Bundle().apply {
                        putString("stream", "\nANNOTATION DRAFT PASS $format existing retry stale segments=${entry.segments.size}\n")
                    })
                } finally {
                    library.close()
                    if (activity !== firstActivity) {
                        runOnMainSync { activity.finish() }
                        waitForIdleSync()
                    }
                }
            }
        }
        return "PASS: TXT two-segment and EPUB single-range note write failures preserved the editor draft, " +
            "reader position and original annotation; retry changed only the note"
    }

    private fun fixedSvgNoteFixture(quote: String, authoredSheet: String? = null, cover: String = "Original cover"): ByteArray {
        val fixture = ByteArrayOutputStream()
        ZipOutputStream(fixture).use { archive ->
            fun entry(path: String, content: String) {
                archive.putNextEntry(ZipEntry(path))
                archive.write(content.toByteArray(Charsets.UTF_8))
                archive.closeEntry()
            }
            archive.setComment(UUID.randomUUID().toString())
            entry("mimetype", "application/epub+zip")
            entry("META-INF/container.xml", """
                <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
                  <rootfiles><rootfile full-path="EPUB/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
                </container>
            """.trimIndent())
            entry("EPUB/content.opf", """
                <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
                  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
                    <dc:identifier id="id">urn:seareader:fixed-svg-qa</dc:identifier><dc:title>Fixed SVG QA</dc:title>
                    <dc:language>en</dc:language><meta property="rendition:layout">pre-paginated</meta>
                  </metadata>
                  <manifest><item id="cover" href="cover.xhtml" media-type="application/xhtml+xml"/>
                    <item id="sheet" href="plate.svg" media-type="image/svg+xml"/></manifest>
                  <spine page-progression-direction="ltr"><itemref idref="cover"/><itemref idref="sheet"/></spine>
                </package>
            """.trimIndent())
            entry("EPUB/cover.xhtml", """
                <html xmlns="http://www.w3.org/1999/xhtml"><head><title>Original cover</title>
                  <meta name="viewport" content="width=600,height=900"/></head><body>$cover</body></html>
            """.trimIndent())
            entry("EPUB/plate.svg", authoredSheet ?: """
                <svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink"
                   width="100%" height="100%" viewBox="10, 20, 1200, 600">
                  <title>Standalone fixed SVG plate</title>
                  <rect x="10" y="20" width="1200" height="600" fill="#f8ebbe"/>
                  <text id="other-copy" x="240" y="145" font-family="monospace" font-size="62" fill="#1d2330">${quote.take(6)}<tspan>${quote.drop(6)}</tspan> introduction</text>
                  <text id="glyphs" x="240" y="260" font-family="monospace" font-size="62" fill="#1d2330">$quote archive</text>
                  <rect id="script-marker" x="1060" y="70" width="80" height="80" fill="#1c7095"
                    onclick="this.setAttribute('fill','#ffffff')"/>
                  <script>document.getElementById('script-marker').setAttribute('fill','#ffffff');</script>
                  <a xlink:href="cover.xhtml"><rect x="890" y="460" width="180" height="80" fill="#ba3465"/></a>
                </svg>
            """.trimIndent())
        }
        return fixture.toByteArray()
    }

    private fun verifyVerticalFixedSvgDecorations(): String {
        val note = "Right-side vertical note cue"
        val background = 0xFFFCF4E5.toInt()
        val fixture = fixedSvgNoteFixture("Horizontal control", """
            <svg xmlns="http://www.w3.org/2000/svg" width="100%" height="100%" viewBox="20 40 480 640">
              <rect x="20" y="40" width="480" height="640" fill="#fcf4e5"/>
              <rect x="445" y="66" width="26" height="26" fill="#1c7095"/>
              <g font-family="serif" font-size="29" fill="#192735" xml:lang="ja">
                <g style="writing-mode:vertical-rl">
                  <text id="right" x="320" y="175">港の航海日記</text>
                  <text x="160" y="175"><tspan id="left" style="text-underline-position:under left">灯台への道順</tspan></text>
                </g>
                <text id="horizontal" x="288" y="515">I</text>
                <text id="chinese" xml:lang="zh-Hant" x="80" y="175" style="writing-mode:vertical-lr">燈塔的新航線</text>
              </g>
            </svg>
        """.trimIndent())
        lateinit var bookId: String
        withResumedTestBook("Fixed SVG Vertical Decorations QA.epub", fixture, "OFF", ReaderLayout.SINGLE,
            prepare = { _, book -> bookId = book.id }) { first ->
            multilingualFolio(first, 1)
            clickMultilingualControl(first, R.string.next_page)
            multilingualFolio(first, 2)

            fun readerWeb(owner: Activity) = waitForReaderView(owner, "fixed vertical SVG sheet") { view ->
                val publication = view as? FixedPublicationView ?: return@waitForReaderView null
                if (publication.originalPage != 1 || !owner.hasWindowFocus()) return@waitForReaderView null
                (0 until publication.childCount).map(publication::getChildAt)
                    .filterIsInstance<FixedPublicationWebView>().singleOrNull()?.takeIf { it.width > 0 }
            }
            fun screenRects(web: FixedPublicationWebView, boxes: List<RectF>): List<Rect> {
                var result = emptyList<Rect>()
                runOnMainSync {
                    val origin = IntArray(2).also(web::getLocationOnScreen)
                    result = boxes.map {
                        Rect(
                            origin[0] + kotlin.math.floor(it.left * web.width * web.scaleX).toInt(),
                            origin[1] + kotlin.math.floor(it.top * web.height * web.scaleY).toInt(),
                            origin[0] + kotlin.math.ceil(it.right * web.width * web.scaleX).toInt(),
                            origin[1] + kotlin.math.ceil(it.bottom * web.height * web.scaleY).toInt(),
                        )
                    }
                }
                return result
            }
            fun capture(rects: List<Rect>): List<IntArray> {
                val image = checkNotNull(uiAutomation.takeScreenshot())
                return try {
                    rects.map { crop ->
                        IntArray(crop.width() * crop.height()).also {
                            image.getPixels(it, 0, crop.width(), crop.left, crop.top, crop.width(), crop.height())
                        }
                    }
                } finally {
                    image.recycle()
                }
            }

            val originalWeb = readerWeb(first)
            val scriptMarker = 0xFF1C7095.toInt()
            waitForRenderedMarker(scriptMarker)
            val layout = JSONArray(evaluateNoteJavascript(originalWeb, """
                (() => {
                    const viewport = window.visualViewport;
                    return ['right', 'left', 'horizontal', 'chinese'].map(id => {
                        const text = document.getElementById(id);
                        const range = document.createRange();
                        range.selectNodeContents(text);
                        const box = range.getBoundingClientRect();
                        const style = getComputedStyle(text);
                        return [style.writingMode, style.getPropertyValue('text-underline-position'),
                            (box.left + window.scrollX) / viewport.width, (box.top + window.scrollY) / viewport.height,
                            box.width / viewport.width, box.height / viewport.height];
                    });
                })()
            """.trimIndent()))
            check((0..1).all { layout.getJSONArray(it).getString(0) == "vertical-rl" }) { layout }
            check(layout.getJSONArray(2).getString(0) == "horizontal-tb") { layout }
            check(layout.getJSONArray(3).getString(0) == "vertical-lr") { layout }
            val leftSupported = layout.getJSONArray(1).getString(1).split(' ').contains("left")
            val boxes = (0 until layout.length()).map {
                val row = layout.getJSONArray(it)
                val left = row.getDouble(2).toFloat()
                val top = row.getDouble(3).toFloat()
                RectF(left, top, left + row.getDouble(4).toFloat(), top + row.getDouble(5).toFloat()).also { rect ->
                    check(!rect.isEmpty && rect.left >= 0 && rect.right <= 1 && rect.top >= 0 && rect.bottom <= 1)
                }
            }
            val applied = screenRects(originalWeb, boxes)
            check(applied[2].width() < applied[2].height()) { "Horizontal I should have tall physical glyph bounds" }
            val before = capture(applied)
            check(before.all { pixels -> pixels.any { it == background } && pixels.any { it != background } })
            val quotations = listOf("港の航海日記", "灯台への道順", "I", "燈塔的新航線")
            val positions = boxes.map {
                JSONObject().put("page", 2).put("rects", JSONArray().put(JSONArray(
                    listOf(it.left, it.top, it.width(), it.height())
                )))
            }
            Library(targetContext).use { library ->
                val exchange = JSONObject(ReadingExchange.export(library).bytes.decodeToString())
                exchange.put("annotations", JSONArray(quotations.indices.map { index ->
                    JSONObject().put("id", index + 1).put("bookId", bookId)
                        .put("position", positions[index].toString()).put("quotation", quotations[index])
                        .put("note", if (index == 0) note else "").put("highlight", if (index == 0) "none" else "underline")
                        .put("updatedAt", 0)
                }))
                val plan = ReadingExchange.prepare(exchange.toString().byteInputStream(), library)
                check(plan.unmapped == 0)
                library.applyExchange(plan.changes)
                check(library.pdfHighlights(bookId).size == quotations.size)
            }

            runOnMainSync { first.finish() }
            waitForIdleSync()
            val second = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            try {
                multilingualFolio(second, 2)
                val reopenedWeb = readerWeb(second)
                waitForRenderedMarker(scriptMarker)
                check(screenRects(reopenedWeb, boxes) == applied)
                fun delta(after: List<IntArray>): List<Rect> = applied.indices.map { index ->
                    val width = applied[index].width()
                    Rect().apply {
                        before[index].indices.forEach { i ->
                            if (before[index][i] != after[index][i]) {
                                val x = i % width
                                val y = i / width
                                union(x, y, x + 1, y + 1)
                            }
                        }
                    }
                }
                fun positionsAreCorrect(bounds: List<Rect>): Boolean {
                    val (dots, left, bottom, chinese) = bounds
                    val nearExpectedEdge = if (leftSupported) left.right < applied[1].width() / 3
                        else left.left > applied[1].width() * 2 / 3
                    return dots.height() > dots.width() * 2 && dots.left > applied[0].width() * 2 / 3 &&
                        left.height() > left.width() * 4 && nearExpectedEdge &&
                        bottom.width() >= applied[2].width() * .75 && bottom.top > applied[2].height() * 2 / 3 &&
                        chinese.height() > chinese.width() * 4 && chinese.right < applied[3].width() / 3
                }

                val deadline = SystemClock.elapsedRealtime() + 5_000
                var painted = delta(capture(applied))
                while (!positionsAreCorrect(painted) && SystemClock.elapsedRealtime() < deadline) {
                    SystemClock.sleep(100)
                    painted = delta(capture(applied))
                }
                sendStatus(1, Bundle().apply {
                    putString("stream", "\nFIXED VERTICAL SVG PAINT dot=${painted[0]} underline=${painted[1]} horizontal=${painted[2]}" +
                        " chinese=${painted[3]} computed=$layout screen=$applied\n")
                })
                val marked = applied.first()
                tapReaderScreenPoint(marked.centerX(), marked.centerY())
                waitForAccessibilityNode(note) { it.isVisibleToUser && it.text?.toString() == "${quotations[0]}\n\n$note" }
                clickAccessibilityNode(second.getString(R.string.close))
                Library(targetContext).use { library ->
                    val book = library.books().single { it.id == bookId }
                    check(library.file(book).readBytes().contentEquals(fixture))
                    val exported = ReadingExchange.export(library)
                    check(exported.omitted == 0)
                    val marks = JSONObject(exported.bytes.decodeToString()).getJSONArray("annotations")
                    check(marks.length() == quotations.size)
                    for (index in quotations.indices) {
                        val row = (0 until marks.length()).map(marks::getJSONObject)
                            .single { it.getString("quotation") == quotations[index] }
                        val bounds = JSONObject(row.getString("position"))
                        check(bounds.getInt("page") == 2)
                        val stored = bounds.getJSONArray("rects").getJSONArray(0)
                        val original = positions[index].getJSONArray("rects").getJSONArray(0)
                        check((0..3).all { kotlin.math.abs(stored.getDouble(it) - original.getDouble(it)) < .00002 })
                        check(row.getString("highlight") == if (index == 0) "none" else "underline")
                    }
                }
                check(positionsAreCorrect(painted)) { "The fixed SVG annotation edges followed the wrong text layout: $painted" }
            } finally {
                runOnMainSync { second.finish() }
                waitForIdleSync()
            }
        }
        return "PASS: Fixed SVG vertical note and underline edges, horizontal narrow-glyph fallback, source tap and portable rectangles"
    }

    private fun verifyTalkBackFixedNoteActions(): String {
        val automation = getUiAutomation(android.app.UiAutomation.FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES)
        val manager = targetContext.getSystemService(android.view.accessibility.AccessibilityManager::class.java)
        check(manager.isTouchExplorationEnabled) { "TalkBack touch exploration is inactive" }
        val quote = "HarborArchive"
        val first = "Note at the first source occurrence"
        val second = "Note at the second source occurrence"
        val fixture = fixedSvgNoteFixture(quote)
        val highlight = "Separate fixed EPUB highlight"
        lateinit var bookId: String
        withResumedTestBook("Fixed SVG TalkBack QA.epub", fixture, "OFF", ReaderLayout.SINGLE, prepare = { library, book ->
            bookId = book.id
            library.savePdfSelectionNote(book.id, PdfHighlight(1, quote, listOf(RectF(.19f, .11f, .62f, .22f))), first, null)
            library.savePdfSelectionNote(book.id, PdfHighlight(1, quote, listOf(RectF(.19f, .31f, .62f, .42f))), second, null)
            library.savePdfHighlight(book.id, PdfHighlight(1, highlight, listOf(RectF(.4f, .66f, .56f, .78f))))
        }) { activity ->
            multilingualFolio(activity, 1)
            clickMultilingualControl(activity, R.string.next_page)
            multilingualFolio(activity, 2)
            val label = activity.getString(R.string.physical_page, 2)
            val opening = "$quote introduction"
            fun authoredText(node: AccessibilityNodeInfo?): AccessibilityNodeInfo? {
                if (node == null) return null
                if (node.isVisibleToUser && node.text?.toString() == opening) return node
                return (0 until node.childCount).firstNotNullOfOrNull { authoredText(node.getChild(it)) }
            }
            val text = (0 until 60).firstNotNullOfOrNull {
                authoredText(automation.rootInActiveWindow) ?: run { SystemClock.sleep(100); null }
            } ?: error("TalkBack did not expose the fixed SVG body")
            check(generateSequence(text.parent) { it.parent }.none { it.contentDescription?.toString() == label }) {
                "The page action label groups the authored SVG body"
            }
            fun isPage(node: AccessibilityNodeInfo) = node.isVisibleToUser && node.contentDescription?.toString() == label
            fun focusedPage(): AccessibilityNodeInfo {
                val source = waitForAccessibilityNode(label, automation, ::isPage)
                check(source.isAccessibilityFocused || source.performAction(AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS))
                return waitForAccessibilityNode(label, automation) { isPage(it) && it.isAccessibilityFocused }
            }
            fun repeatedActions(page: AccessibilityNodeInfo) = page.actionList.filter { it.label?.contains(quote) == true }
            fun click(resource: Int) {
                val title = activity.getString(resource)
                val control = waitForAccessibilityNode(title, automation) {
                    it.isVisibleToUser && it.isClickable && it.text?.toString()?.equals(title, ignoreCase = true) == true
                }
                check(control.performAction(AccessibilityNodeInfo.ACTION_CLICK))
            }
            fun details(message: String) = waitForAccessibilityNode(message, automation) {
                it.isVisibleToUser && it.text?.toString() == message
            }
            val source = focusedPage()
            val actions = repeatedActions(source)
            sendStatus(1, Bundle().apply {
                val provider = android.webkit.WebView.getCurrentWebViewPackage()?.versionName
                putString("stream", "\nTALKBACK FIXED EPUB stored=2 exposed=${actions.size} titles=${actions.map { it.label }} " +
                    "focused=${source.isAccessibilityFocused} webView=$provider\n")
            })
            if (actions.size == 1) {
                check(source.performAction(actions.single().id))
                details("$quote\n\n$second")
                error("The single fixed EPUB accessibility action opened the second note and hid the first")
            }
            check(actions.size == 2 && actions.distinctBy { it.id }.size == 2 && actions.distinctBy { it.label }.size == 2)
            val noteLabel = activity.getString(R.string.annotation_open_selection_note, quote)
            val labels = actions.map { it.label.toString() }
            check(labels == (1..2).map { activity.getString(R.string.annotation_action_occurrence, it, 2, noteLabel) })
            fun openRepeated(title: String, note: String) {
                val page = focusedPage()
                val action = repeatedActions(page).single { it.label.toString() == title }
                check(page.performAction(action.id))
                details("$quote\n\n$note")
            }
            openRepeated(labels[0], first)
            click(R.string.close)
            openRepeated(labels[1], second)
            click(R.string.close)
            val page = focusedPage()
            val highlightLabel = activity.getString(R.string.annotation_open_highlight, highlight)
            val highlightAction = page.actionList.single { it.label?.toString() == highlightLabel }
            check(page.performAction(highlightAction.id))
            details(highlight)
            click(R.string.close)
            openRepeated(labels[0], first)
            click(R.string.annotation_delete)
            Library(targetContext).use { library ->
                check(library.pdfHighlights(bookId).none { it.note == first })
            }
            val remainingPage = focusedPage()
            val remaining = repeatedActions(remainingPage).single()
            check(remaining.label.toString() == noteLabel && remainingPage.performAction(remaining.id))
            details("$quote\n\n$second")
            click(R.string.close)
            check(manager.isTouchExplorationEnabled && multilingualFolio(activity, 2).first == 2)
        }
        return "PASS: TalkBack activated both fixed EPUB notes with the same quotation, a separate highlight, and the remaining note"
    }

    private fun verifyFixedSvgViewport(createNote: Boolean = false): String {
        val quote = "HarborArchive"
        val title = "Fixed SVG Citation QA"
        val author = "李 海"
        val cover = "Cover citation for $quote"
        val note = "Desktop SVG geometry note"
        val newNote = "New note from the second SVG occurrence"
        val linkColor = 0xFFBA3465.toInt()
        val blankColor = 0xFFF8EBBE.toInt()
        val scriptColor = 0xFF1C7095.toInt()
        val fixture = fixedSvgNoteFixture(quote,
            cover = if (createNote) cover.replace(quote, "<span id=\"cover-hit\">$quote</span>") else "Original cover")
        lateinit var bookId: String
        lateinit var intrinsic: Pair<Double, Double>
        fun desktopAnchor(x: Double, y: Double, w: Double, h: Double): JSONObject = JSONObject().put("page", 2)
            .put("rects", JSONArray().put(JSONArray(listOf((x - 10) / 1200, (y - 20) / 600, w / 1200, h / 600))))
        withResumedTestBook("Fixed SVG Viewport QA.epub", fixture, "OFF", ReaderLayout.SINGLE,
            prepare = { library, book ->
                bookId = book.id
                if (createNote) check(library.editBookDetails(book.id, title, author))
                NativeDocument.open(library.file(book), book).use { document ->
                    val pages = (document as Epub).fixedSheets
                    check(pages.size == 2 && pages[0].width == 600.0 && pages[0].height == 900.0)
                    intrinsic = pages[1].width to pages[1].height
                }
                val root = JSONObject(ReadingExchange.export(library).bytes.decodeToString())
                fun row(id: Int, bounds: JSONObject, subject: String, message: String, style: String) = JSONObject()
                    .put("id", id).put("bookId", book.id).put("position", bounds.toString())
                    .put("quotation", subject).put("note", message).put("highlight", style).put("updatedAt", 0)
                root.put("annotations", JSONArray()
                    .put(row(1, desktopAnchor(470.0, 400.0, 210.0, 75.0), "Desktop SVG source", note, "mint"))
                    .put(row(2, desktopAnchor(890.0, 460.0, 180.0, 80.0), "SVG author link", "Conflicting note", "none")))
                val plan = ReadingExchange.prepare(root.toString().byteInputStream(), library)
                check(plan.unmapped == 0)
                library.applyExchange(plan.changes)
            }) { activity ->
            multilingualFolio(activity, 1)
            clickMultilingualControl(activity, R.string.next_page)
            multilingualFolio(activity, 2)
            fun sourceWeb() = waitForReaderView(activity, "finished SVG page") { view ->
                val publication = view as? FixedPublicationView ?: return@waitForReaderView null
                if (publication.originalPage != 1 || !activity.hasWindowFocus()) return@waitForReaderView null
                (0 until publication.childCount).map(publication::getChildAt).filterIsInstance<FixedPublicationWebView>()
                    .singleOrNull()?.takeIf { it.width > 0 }
            }
            val web = sourceWeb()
            val marker = waitForRenderedMarker(scriptColor)
            fun point(x: Double, y: Double): Pair<Int, Int> {
                val visible = sourceWeb()
                var screen: Pair<Int, Int>? = null
                runOnMainSync {
                    val origin = IntArray(2).also(visible::getLocationOnScreen)
                    screen = (origin[0] + x * visible.width * visible.scaleX).toInt() to
                        (origin[1] + y * visible.height * visible.scaleY).toInt()
                }
                return checkNotNull(screen)
            }
            fun viewportPoint(x: Double, y: Double) = point((x - 10) / 1200, (y - 20) / 600)
            fun pixel(screen: Pair<Int, Int>): Int {
                val image = checkNotNull(uiAutomation.takeScreenshot())
                return try { image.getPixel(screen.first, screen.second) } finally { image.recycle() }
            }
            val metrics = JSONArray(evaluateNoteJavascript(web, """
                (() => {
                    const svg = document.documentElement, text = document.getElementById('glyphs');
                    const bounds = svg.getBoundingClientRect(), matrix = text.getScreenCTM();
                    const char = text.getExtentOfChar(4), center = svg.createSVGPoint();
                    center.x = char.x + char.width / 2;
                    center.y = char.y + char.height * .57;
                    const glyph = center.matrixTransform(matrix);
                    const viewport = window.visualViewport ||
                        { offsetLeft: 0, offsetTop: 0, width: innerWidth, height: innerHeight };
                    return [bounds.width, bounds.height, viewport.width, viewport.height,
                        (glyph.x - viewport.offsetLeft) / viewport.width, (glyph.y - viewport.offsetTop) / viewport.height,
                        matrix.a, matrix.d, matrix.e, matrix.f, svg.viewBox.baseVal.x, svg.viewBox.baseVal.y];
                })()
            """.trimIndent()))
            fun holdGlyph() {
                val (x, y) = point(metrics.getDouble(4), metrics.getDouble(5))
                val press = uiAutomation.executeShellCommand("input touchscreen swipe $x $y $x $y 850")
                android.os.ParcelFileDescriptor.AutoCloseInputStream(press).use { check(it.bufferedReader().readText().isBlank()) }
                SystemClock.sleep(450)
            }
            fun selectedGlyphs() = evaluateNoteJavascript(sourceWeb(), """
                (() => {
                    const selected = window.getSelection();
                    if (!selected || !selected.rangeCount || selected.isCollapsed) return null;
                    const range = selected.getRangeAt(0), text = document.getElementById('glyphs');
                    const dimensions = box => [box.left, box.top, box.right, box.bottom];
                    const first = text.getExtentOfChar(0), last = text.getExtentOfChar(${quote.length - 1});
                    const matrix = text.getScreenCTM();
                    const corners = [[first.x, first.y], [last.x + last.width, last.y + last.height]].map(([x,y]) => {
                        const point = document.documentElement.createSVGPoint();
                        point.x = x; point.y = y;
                        return point.matrixTransform(matrix);
                    });
                    const exactNode = range.startContainer === text.firstChild && range.endContainer === text.firstChild &&
                        range.startOffset === 0 && range.endOffset === ${quote.length};
                    return [selected.toString(), dimensions(range.getBoundingClientRect()),
                        [corners[0].x, corners[0].y, corners[1].x, corners[1].y], exactNode];
                })()
            """.trimIndent(), timeoutSeconds = 8)
            holdGlyph()
            val actualSelection = selectedGlyphs()
            val nativeMode = web.selectionActive
            val selectionAction = activity.getString(R.string.annotation_add_selection_note)
            val menu = uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(selectionAction).orEmpty()
                .any { it.isVisibleToUser }
            sendStatus(1, Bundle().apply {
                val provider = android.webkit.WebView.getCurrentWebViewPackage()?.versionName
                putString("stream", "\nFIXED SVG VIEWPORT intrinsic=$intrinsic web=${web.width}x${web.height} " +
                    "metrics=$metrics nativeSelection=$actualSelection nativeMode=$nativeMode noteAction=$menu webView=$provider\n")
            })
            runOnMainSync { web.finishSelection() }
            fun tapSelectedGlyph() {
                val original = point(metrics.getDouble(4), metrics.getDouble(5))
                tapReaderScreenPoint(original.first, original.second)
            }
            fun openNewNote() {
                tapSelectedGlyph()
                waitForAccessibilityNode(newNote) { it.isVisibleToUser && it.text?.toString() == "$quote\n\n$newNote" }
                clickAccessibilityNode(activity.getString(R.string.close))
            }
            fun savedSelection(): PdfHighlight = Library(targetContext).use { library ->
                val saved = library.pdfHighlights(bookId).single { it.quote == quote }
                val glyph = JSONArray(actualSelection).getJSONArray(2)
                val actual = saved.bounds.single()
                check(saved.page == 1)
                listOf(actual.left, actual.top, actual.right, actual.bottom).forEachIndexed { index, coordinate ->
                    check(kotlin.math.abs(coordinate - glyph.getDouble(index) / metrics.getDouble(index % 2)) < .002) {
                        "Saved SVG range $actual does not match the rendered glyphs $glyph"
                    }
                }
                saved
            }
            fun checkNewNote() = savedSelection().also { check(it.note == newNote && it.noteOnly) }
            if (createNote) {
                val blank = viewportPoint(680.0, 325.0)
                tapReaderScreenPoint(blank.first, blank.second)
                fun activate(label: String) {
                    val selectionWeb = sourceWeb()
                    dispatchNativeSelectionAction(activity, label, selectionMode = {
                        selectionWeb.javaClass.getDeclaredField("selectionMode").apply { isAccessible = true }.get(selectionWeb)
                            as? android.view.ActionMode
                    }, requireVisibleToolbar = label != selectionAction) {
                        holdGlyph()
                        val selected = JSONArray(selectedGlyphs())
                        check(selected.getString(0) == quote && selected.getBoolean(3)) { "Wrong native SVG selection: $selected" }
                    }
                }
                waitForRenderedMarker(scriptColor)
                openFixedHighlightStyles(activity, ::activate)
                clickAccessibilityNode(activity.getString(R.string.cancel))
                Library(targetContext).use { check(it.pdfHighlights(bookId).none { mark -> mark.quote == quote }) }
                waitForRenderedMarker(scriptColor)
                openFixedHighlightStyles(activity, ::activate)
                chooseVisibleReaderOption(activity.getString(PdfMarkStyle.MINT.titleResource))
                val direct = savedSelection()
                check(direct.note.isEmpty() && !direct.noteOnly && direct.style == PdfMarkStyle.MINT)
                val colorPoint = direct.bounds.single().let { point(it.centerX().toDouble(), it.centerY().toDouble()) }
                check((0 until 20).any {
                    val color = pixel(colorPoint)
                    val mint = Color.green(color) > Color.red(color) + 15
                    if (!mint) SystemClock.sleep(100)
                    mint
                }) { "SVG direct highlight did not paint its saved range" }
                tapSelectedGlyph()
                waitForAccessibilityNode(quote) { it.isVisibleToUser && it.text?.toString() == quote }
                clickAccessibilityNode(activity.getString(R.string.annotation_clear_highlight))
                Library(targetContext).use { check(it.pdfHighlights(bookId).none { mark -> mark.quote == quote }) }
                verifyFixedSelectionTools(activity, bookId, title, author, quote, cover, "glyphs", ::activate)
                waitForRenderedMarker(scriptColor)
                activate(selectionAction)
                waitForAccessibilityNode(quote) { it.isVisibleToUser && it.text?.toString() == quote }
                val field = checkNotNull(editableAccessibilityNode(uiAutomation.rootInActiveWindow))
                check(field.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                    putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, newNote)
                }))
                clickAccessibilityNode(activity.getString(R.string.save))
                val noteBefore = checkNewNote()
                openFixedHighlightStyles(activity, ::activate)
                chooseVisibleReaderOption(activity.getString(PdfMarkStyle.UNDERLINE.titleResource))
                check(savedSelection() == noteBefore.copy(style = PdfMarkStyle.UNDERLINE, noteOnly = false))
                tapSelectedGlyph()
                waitForAccessibilityNode(newNote) { it.isVisibleToUser && it.text?.toString() == "$quote\n\n$newNote" }
                clickAccessibilityNode(activity.getString(R.string.annotation_clear_highlight))
                check(checkNewNote() == noteBefore)
                sendStatus(1, Bundle().apply {
                    putString("stream", "\nFIXED SVG DIRECT HIGHLIGHT PASS cancel, mint paint, same-range note preserved on apply and clear\n")
                })
                activate(activity.getString(android.R.string.copy))
                var copied: String? = null
                val deadline = SystemClock.elapsedRealtime() + 5_000
                while (copied != quote && SystemClock.elapsedRealtime() < deadline) {
                    runOnMainSync {
                        if (activity.hasWindowFocus()) {
                            copied = activity.getSystemService(ClipboardManager::class.java).primaryClip
                                ?.getItemAt(0)?.coerceToText(activity)?.toString()
                        }
                    }
                    if (copied != quote) SystemClock.sleep(100)
                }
                check(copied == quote) { "The native SVG Copy did not update the foreground clipboard" }
                val other = viewportPoint(390.0, 118.0)
                tapReaderScreenPoint(other.first, other.second)
                SystemClock.sleep(400)
                check(uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(newNote).orEmpty().none { it.isVisibleToUser })
                openNewNote()
            }
            check(intrinsic == (1200.0 to 600.0)) { "The standalone SVG used a false physical canvas: $intrinsic" }
            check(kotlin.math.abs(web.width.toDouble() / web.height - 2.0) < .02)
            check(kotlin.math.abs(metrics.getDouble(0) / metrics.getDouble(1) - 2.0) < .02)
            val markerPoint = viewportPoint(1100.0, 110.0)
            check(kotlin.math.hypot(markerPoint.first - marker.x, markerPoint.second - marker.y) <= 3.5)
            tapReaderScreenPoint(markerPoint.first, markerPoint.second)
            check(pixel(markerPoint) == scriptColor) { "The SVG authored script or click handler ran" }
            val annotation = viewportPoint(560.0, 440.0)
            val painted = pixel(annotation)
            check(android.graphics.Color.green(painted) > android.graphics.Color.red(painted) + 15) {
                "Windows geometry did not cover the intended SVG point: ${painted.toUInt().toString(16)}"
            }
            check(pixel(viewportPoint(710.0, 440.0)) == blankColor)
            tapReaderScreenPoint(annotation.first, annotation.second)
            waitForAccessibilityNode(note) { it.isVisibleToUser && it.text?.toString() == "Desktop SVG source\n\n$note" }
            clickAccessibilityNode(activity.getString(R.string.close))
            val link = waitForRenderedMarker(linkColor)
            tapReaderScreenPoint(link.x.toInt(), link.y.toInt())
            multilingualFolio(activity, 1)
            clickAccessibilityNode(activity.getString(R.string.return_to_origin))
            multilingualFolio(activity, 2)
            waitForRenderedMarker(scriptColor)
            if (createNote) {
                checkNewNote()
                openNewNote()
            }
            val blankPoint = viewportPoint(710.0, 440.0)
            val composedDeadline = SystemClock.elapsedRealtime() + 3_000
            var blankFrames = 0
            var lastBlankPixel = 0
            // The note dialog dismissal can outlast the reader window regaining focus.
            while (blankFrames < 2 && SystemClock.elapsedRealtime() < composedDeadline) {
                lastBlankPixel = pixel(blankPoint)
                blankFrames = if (lastBlankPixel == blankColor) blankFrames + 1 else 0
                if (blankFrames < 2) SystemClock.sleep(100)
            }
            check(blankFrames == 2) {
                "The adjacent SVG background did not settle to the original color: ${lastBlankPixel.toUInt().toString(16)}"
            }
            Library(targetContext).use { library ->
                val book = library.books().single { it.id == bookId }
                check(library.file(book).readBytes().contentEquals(fixture))
                val output = ReadingExchange.export(library)
                check(output.omitted == 0)
                val exported = JSONObject(output.bytes.decodeToString()).getJSONArray("annotations")
                check(exported.length() == if (createNote) 3 else 2)
                val geometry = (0 until exported.length()).asSequence().map(exported::getJSONObject)
                    .single { it.getString("note") == note }
                val position = JSONObject(geometry.getString("position"))
                val actual = position.getJSONArray("rects").getJSONArray(0)
                val expected = desktopAnchor(470.0, 400.0, 210.0, 75.0).getJSONArray("rects").getJSONArray(0)
                check(position.getInt("page") == 2 && (0..3).all {
                    kotlin.math.abs(actual.getDouble(it) - expected.getDouble(it)) < .00002
                })
            }
        }
        if (createNote) return "PASS: Genuine Android SVG selection, source citation, book search, Copy, new note, exact geometry and source reopening"
        return "PASS: Standalone fixed EPUB SVG physical viewport, native geometry note and authored link return"
    }

    private fun openFixedHighlightStyles(activity: Activity, activate: (String) -> Unit) {
        activate(activity.getString(R.string.highlight_selection))
        waitForAccessibilityNode(activity.getString(R.string.annotation_style)) { it.isVisibleToUser }
        for (style in PdfMarkStyle.entries) {
            waitForAccessibilityNode(activity.getString(style.titleResource)) { it.isVisibleToUser }
        }
        check(editableAccessibilityNode(uiAutomation.rootInActiveWindow) == null)
    }

    private fun verifyFixedSelectionTools(activity: Activity, bookId: String, title: String, author: String,
                                          quote: String, cover: String, secondElement: String, activate: (String) -> Unit) {
        Library(targetContext).use { library ->
            fun position() = library.books().single { it.id == bookId }.let { it.page to it.sourceOffset }
            val before = position()
            val marks = library.pdfHighlights(bookId)
            fun verifyClipboard(expected: String) {
                waitForReaderView(activity, "$title foreground clipboard '$expected'") {
                    val clipboard = activity.getSystemService(ClipboardManager::class.java)
                    Unit.takeIf { activity.hasWindowFocus() && clipboard.primaryClip?.getItemAt(0)?.text?.toString() == expected }
                }
                check(multilingualFolio(activity, 2).first == 2 && position() == before)
            }
            verifyFixedSelectionTranslation(activity, quote, activate)
            check(position() == before && library.pdfHighlights(bookId) == marks) {
                "Opening fixed EPUB translation changed the saved page or annotations"
            }
            activate(activity.getString(R.string.copy_selection_with_source))
            verifyClipboard("$title\n\nAuthor: $author\n\nPage 2\n\n$quote")
            activate(activity.getString(android.R.string.copy))
            verifyClipboard(quote)
            activate(activity.getString(R.string.find_in_book))
            waitForAccessibilityNode(activity.getString(R.string.search_results)) { it.isVisibleToUser }
            check(position() == before) { "Opening fixed EPUB search moved the reader" }
            val result = waitForAccessibilityNode(cover) { it.isVisibleToUser && it.text?.contains(cover) == true }
            val row = generateSequence(result) { it.parent }.first { it.isClickable }
            check(row.performAction(AccessibilityNodeInfo.ACTION_CLICK))
            multilingualFolio(activity, 1)
            clickAccessibilityNode(activity.getString(R.string.return_to_origin))
            multilingualFolio(activity, 2)
            check(position() == before) { "Returning from fixed EPUB search did not restore the original page" }
            verifyFixedSamePageSearch(activity, quote, secondElement)
            check(library.pdfHighlights(bookId) == marks) { "Copying or searching changed the underlying annotations" }
            sendStatus(1, Bundle().apply {
                putString("stream", "\nFIXED EPUB SELECTION TOOLS $title quote=$quote citation=Page 2 search=2→1→2\n")
            })
        }
    }

    private fun verifyFixedSelectionTranslation(activity: Activity, quote: String, activate: (String) -> Unit) {
        val opening = multilingualFolio(activity, 2)
        activate(activity.getString(R.string.translate))
        waitForAccessibilityNode(quote) {
            it.isVisibleToUser && it.className == "android.widget.EditText" && it.text?.toString() == quote
        }
        clickAccessibilityNode(activity.getString(R.string.close))
        waitForReaderView(activity, "fixed EPUB reader focus after closing translation") { view ->
            Unit.takeIf { activity.hasWindowFocus() && view is FixedPublicationWebView && view.isShown }
        }
        check(multilingualFolio(activity, 2) == opening) { "Closing translation moved the fixed publication" }
        sendStatus(1, Bundle().apply {
            putString("stream", "\nFIXED EPUB SELECTION TRANSLATION PASS quote=$quote folio=$opening\n")
        })
    }

    private fun verifyFixedEpubPreviewTranslation(fixture: String): String {
        val quote = "Ledger"
        val queue = SourceDownloads(targetContext)
        val job = queue.enqueue(BookSources.address(fixture), "Fixed translation preview.epub")
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val resume = settings.getBoolean(ShelfDisplaySettings.RESUME_KEY, false)
        check(settings.edit().putBoolean(ShelfDisplaySettings.RESUME_KEY, false).commit())
        try {
            awaitDownload(queue, job, DownloadManager.STATUS_SUCCESSFUL)
            Library(targetContext).use { library ->
                val original = library.books().map(Book::id).toSet()
                val activity = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                try {
                    clickMultilingualControl(activity, R.string.sources)
                    clickMultilingualControl(activity, R.string.downloads)
                    clickMultilingualControl(activity, R.string.preview)
                    multilingualFolio(activity, 1)
                    clickMultilingualControl(activity, R.string.next_page)
                    multilingualFolio(activity, 2)
                    waitForRenderedMarker(0xFFA33754.toInt())
                    val web = waitForReaderView(activity, "downloaded fixed EPUB page") { view ->
                        (view as? FixedPublicationWebView)?.takeIf {
                            it.width > 0 && activity.hasWindowFocus() && (it.parent as? FixedPublicationView)?.originalPage == 1
                        }
                    }
                    val coordinates = JSONArray(evaluateNoteJavascript(web, """
                        (() => {
                            const node = document.querySelector('h1').firstChild;
                            const start = node.data.lastIndexOf('Ledger');
                            const range = document.createRange();
                            range.setStart(node, start);
                            range.setEnd(node, start + 6);
                            const box = range.getBoundingClientRect();
                            const viewport = window.visualViewport ||
                                { offsetLeft: 0, offsetTop: 0, width: innerWidth, height: innerHeight };
                            return [(box.left + box.width / 2 - viewport.offsetLeft) / viewport.width,
                                (box.top + box.height / 2 - viewport.offsetTop) / viewport.height];
                        })()
                    """.trimIndent()))
                    verifyFixedSelectionTranslation(activity, quote) { action ->
                        dispatchNativeSelectionAction(activity, action, selectionMode = { null }, requireVisibleToolbar = true) {
                            val location = IntArray(2)
                            runOnMainSync {
                                web.getLocationOnScreen(location)
                                location[0] += (coordinates.getDouble(0) * web.width * web.scaleX).roundToInt()
                                location[1] += (coordinates.getDouble(1) * web.height * web.scaleY).roundToInt()
                            }
                            val (x, y) = location
                            val press = uiAutomation.executeShellCommand("input touchscreen swipe $x $y $x $y 850")
                            android.os.ParcelFileDescriptor.AutoCloseInputStream(press).use {
                                check(it.bufferedReader().readText().isBlank())
                            }
                            check(evaluateNoteJavascript(web, "window.getSelection().toString()") == JSONObject.quote(quote))
                        }
                    }
                    check(library.books().map(Book::id).toSet() == original)
                    check(queue.records().single { it.id == job }.libraryBookId == null)
                } finally {
                    runOnMainSync { activity.finish() }
                    waitForIdleSync()
                }
            }
        } finally {
            settings.edit().putBoolean(ShelfDisplaySettings.RESUME_KEY, resume).commit()
            queue.remove(job)
        }
        return "PASS: fixed EPUB download preview translated only the selected word from page 2 without importing"
    }

    private fun verifyFixedSamePageSearch(activity: Activity, quote: String, secondElement: String) {
        val targetField = FixedPublicationView::class.java.getDeclaredField("annotationTarget").apply { isAccessible = true }
        fun target(view: FixedPublicationView): List<RectF> = (targetField.get(view) as List<*>).filterIsInstance<RectF>()
        fun select(number: Int) {
            openMultilingualSearch(activity)
            clickAccessibilityNode(activity.getString(R.string.search_results))
            val caption = "${activity.getString(R.string.physical_page, 2)} · ${activity.getString(R.string.search_match, number)}"
            val entry = waitForAccessibilityNode(caption) { it.isVisibleToUser && it.text?.toString() == caption }
            val row = generateSequence(entry) { it.parent }.first { it.isClickable }
            check(row.performAction(AccessibilityNodeInfo.ACTION_CLICK))
            multilingualFolio(activity, 2)
        }
        fun checkPaint(element: String, originalPage: Int = 1): RectF {
            val (leaf, bounds) = waitForReaderView(activity, "painted fixed search occurrence $element", attempts = 60) {
                val page = it as? FixedPublicationView ?: return@waitForReaderView null
                if (page.originalPage != originalPage || !activity.hasWindowFocus()) return@waitForReaderView null
                target(page).takeIf(List<RectF>::isNotEmpty)?.let { regions -> page to regions }
            }
            val web = (0 until leaf.childCount).map(leaf::getChildAt).filterIsInstance<FixedPublicationWebView>().single()
            val union = RectF().apply { bounds.forEach(::union) }
            val dom = JSONArray(evaluateNoteJavascript(web, """
                (() => {
                    const element = document.getElementById(${JSONObject.quote(element)});
                    const nodes = document.createTreeWalker(element, NodeFilter.SHOW_TEXT);
                    const range = document.createRange();
                    let node = nodes.nextNode(), remaining = ${quote.length};
                    range.setStart(node, 0);
                    while (remaining > node.length) { remaining -= node.length; node = nodes.nextNode(); }
                    range.setEnd(node, remaining);
                    const box = range.getBoundingClientRect();
                    const viewport = window.visualViewport || { width: window.innerWidth, height: window.innerHeight };
                    return [range.toString(), (box.left + scrollX) / viewport.width, (box.top + scrollY) / viewport.height,
                        (box.right + scrollX) / viewport.width, (box.bottom + scrollY) / viewport.height];
                })()
            """.trimIndent()))
            check(dom.getString(0) == quote && listOf(union.left, union.top, union.right, union.bottom).withIndex().all {
                kotlin.math.abs(it.value - dom.getDouble(it.index + 1)) < .006
            }) { "The fixed search region $union did not match the authored occurrence $element: $dom" }
            val point = IntArray(2)
            runOnMainSync {
                web.getLocationOnScreen(point)
                point[0] += ((bounds.first().centerX() * web.width - web.scrollX) * web.scaleX).roundToInt()
                point[1] += ((bounds.first().top * web.height - web.scrollY) * web.scaleY).roundToInt()
            }
            check((0 until 20).any {
                val bitmap = checkNotNull(uiAutomation.takeScreenshot())
                val painted = try {
                    (-2..2).any { delta -> bitmap.getPixel(point[0], point[1] + delta) == PdfMarkStyle.UNDERLINE.pageHighlightColor }
                } finally { bitmap.recycle() }
                if (!painted) SystemClock.sleep(100)
                painted
            }) { "The fixed search target was not painted for $element" }
            return union
        }
        select(2)
        val first = checkPaint("other-copy")
        tapReaderMatch(activity, -1)
        multilingualFolio(activity, 1)
        checkPaint("cover-hit", originalPage = 0)
        readerMatchButton(activity, -1, enabled = false)
        tapReaderMatch(activity, 1)
        multilingualFolio(activity, 2)
        check(checkPaint("other-copy") == first)
        tapReaderMatch(activity, 1)
        multilingualFolio(activity, 2)
        val second = checkPaint(secondElement)
        check(!RectF.intersects(first, second)) { "Selecting a different occurrence reused the first range" }
        readerMatchButton(activity, 1, enabled = false)
        clickAccessibilityNode(activity.getString(R.string.return_to_origin))
        check(checkPaint("other-copy") == first)
        clickAccessibilityNode(activity.getString(R.string.return_to_origin))
        multilingualFolio(activity, 1)
        clickAccessibilityNode(activity.getString(R.string.return_to_origin))
        check(checkPaint("other-copy") == first)
        clickAccessibilityNode(activity.getString(R.string.return_to_origin))
        fun checkCleared() {
            waitForReaderView(activity, "original fixed leaf without paint") { view ->
                Unit.takeIf { view is FixedPublicationView && view.originalPage == 1 && activity.hasWindowFocus() && target(view).isEmpty() }
            }
        }
        checkCleared()
        select(3)
        applyAccessibleReaderZoom(activity)
        select(3)
        check(checkPaint(secondElement) == second)
        clickAccessibilityNode(activity.getString(R.string.return_to_origin))
        checkCleared()
        waitForAccessibilityNode(activity.getString(R.string.zoom_value, "100%")) { it.isClickable }
        sendStatus(1, Bundle().apply {
            putString("stream", "\nFIXED EPUB ADJACENT MATCHES first=$first second=$second touch=2→1→2→3 history=3→2→1→2→none endpoints=no-wrap zoomReselect=230%\n")
        })
    }

    private fun verifyFixedEpubSelectionNote(cold: Boolean): String {
        val quote = "HarborArchive"
        val directQuote = "BeaconMark"
        val title = "Fixed XHTML Citation QA"
        val author = "李 海"
        val cover = "Cover citation for $quote"
        val note = "Fixed EPUB note added at the second occurrence"
        val revised = "Fixed EPUB note edited in the original leaf"
        val marker = 0xFFD01572.toInt()
        val fragmentMarker = 0xFFB97631.toInt()
        val checkpoint = targetContext.getSharedPreferences("fixed_epub_selection_note_qa", Context.MODE_PRIVATE)
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        check(settings.edit().putBoolean(ShelfDisplaySettings.RESUME_KEY, true)
            .putBoolean("reader_both_edges_advance", false)
            .putString("reader_layout", ReaderLayout.SINGLE.name).commit())
        Library(targetContext).use { library ->
            val book = if (cold) library.books().single { it.id == checkpoint.getString("book", null) } else {
                val bytes = uniqueEpubFixture("mobile-fixed-epub.epub") { path, contents ->
                    if (path == "EPUB/chapter-1.xhtml") contents.decodeToString()
                        .replace("</head>", "<style>figure img { max-width: 100%; height: auto; }</style></head>")
                        .replace("</body>", "<div style=\"position:absolute;left:258px;top:384px;font:18px/25px monospace;\">" +
                            cover.replace(quote, "<span id=\"cover-hit\">$quote</span>") + "</div></body>").encodeToByteArray()
                    else if (path != "EPUB/chapter-2.xhtml") contents else contents.decodeToString().replace("</body>", """
                        <div id="highlight-only" style="position:absolute;left:128px;top:420px;font:32px/42px monospace;">$directQuote passage</div>
                        <div id="other-copy" style="position:absolute;left:128px;top:480px;font:32px/42px monospace;">${quote.take(6)}<span>${quote.drop(6)}</span> heading!&#160;</div>
                        <div id="selected-copy" style="position:absolute;left:128px;top:540px;font:32px/42px monospace;">$quote passage</div>
                        <a href="chapter-1.xhtml" style="display:block;position:absolute;left:128px;top:640px;width:192px;height:40px;background:#d01572;">Source link</a>
                        <a href="#selected-copy" style="display:block;position:absolute;left:416px;top:640px;width:146px;height:40px;background:#b97631;">Same page link</a>
                        <div id="script-check" style="position:absolute;left:448px;top:540px;width:64px;height:42px;background:#365da9;"
                            aria-label="Book marker" onclick="this.style.background='#ffffff'"></div>
                        <script>document.getElementById('script-check').style.backgroundColor='#ffffff';</script>
                        </body>
                    """.trimIndent()).encodeToByteArray()
                }
                library.importBook("Fixed EPUB Original Text QA.epub", bytes.inputStream()).also {
                    check(library.editBookDetails(it.id, title, author))
                    library.setPosition(it.id, 0, reopened = true)
                    check(checkpoint.edit().putString("book", it.id).commit())
                }
            }
            val activity = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            try {
                fun click(resource: Int) = clickAccessibilityNode(activity.getString(resource))
                fun sourceWeb(): android.webkit.WebView = waitForReaderView(activity, "original fixed EPUB leaf ready") { view ->
                    val publication = view as? FixedPublicationView ?: return@waitForReaderView null
                    if (publication.originalPage != 1 || !activity.hasWindowFocus()) return@waitForReaderView null
                    (0 until publication.childCount).map(publication::getChildAt)
                        .filterIsInstance<android.webkit.WebView>().singleOrNull()?.takeIf { it.width > 0 }
                }
                fun point(x: Float, y: Float): Pair<Int, Int> {
                    val web = sourceWeb()
                    var location: Pair<Int, Int>? = null
                    runOnMainSync {
                        val origin = IntArray(2).also(web::getLocationOnScreen)
                        location = (origin[0] + web.width * web.scaleX * x).toInt() to
                            (origin[1] + web.height * web.scaleY * y).toInt()
                    }
                    return checkNotNull(location)
                }
                fun tap(x: Float, y: Float) = point(x, y).let { tapReaderScreenPoint(it.first, it.second) }
                fun glyph(id: String = "selected-copy", word: String = quote): PointF {
                    val rectangle = JSONArray(evaluateNoteJavascript(sourceWeb(), """
                        (() => {
                            const element = document.getElementById(${JSONObject.quote(id)});
                            const nodes = document.createTreeWalker(element, NodeFilter.SHOW_TEXT);
                            const range = document.createRange();
                            let node = nodes.nextNode(), remaining = ${word.length};
                            range.setStart(node, 0);
                            while (remaining > node.length) { remaining -= node.length; node = nodes.nextNode(); }
                            range.setEnd(node, remaining);
                            const box = range.getBoundingClientRect();
                            const viewport = window.visualViewport ||
                                { offsetLeft: 0, offsetTop: 0, width: innerWidth, height: innerHeight };
                            return [(box.left + box.width * .30 - viewport.offsetLeft) / viewport.width,
                                (box.top + box.height * .54 - viewport.offsetTop) / viewport.height];
                        })()
                    """.trimIndent()))
                    return PointF(rectangle.getDouble(0).toFloat(), rectangle.getDouble(1).toFloat()).also {
                        check(it.x in 0f..1f && it.y in 0f..1f) { "Fixed EPUB glyph outside viewport: $rectangle" }
                    }
                }
                fun pixel(x: Float, y: Float): Int {
                    val (screenX, screenY) = point(x, y)
                    val image = checkNotNull(uiAutomation.takeScreenshot())
                    return try { image.getPixel(screenX, screenY) } finally { image.recycle() }
                }
                fun field(draft: String): AccessibilityNodeInfo {
                    repeat(60) {
                        val node = editableAccessibilityNode(uiAutomation.rootInActiveWindow)
                        if (node != null && node.refresh() && node.isVisibleToUser &&
                            (draft.isEmpty() || node.text?.toString() == draft)) return node
                        SystemClock.sleep(100)
                    }
                    error("Missing fixed EPUB annotation editor for '$draft'")
                }
                fun changeDraft(before: String, after: String) {
                    check(field(before).performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                        putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, after)
                    }))
                    field(after)
                }
                fun openNote(text: String) {
                    glyph().let { tap(it.x, it.y) }
                    waitForAccessibilityNode(text) { it.isVisibleToUser && it.text?.toString() == "$quote\n\n$text" }
                }
                fun activateSelection(action: String, id: String = "selected-copy", word: String = quote,
                                      requireVisibleToolbar: Boolean = false,
                                      inspect: (android.webkit.WebView) -> Unit) {
                    var web = sourceWeb()
                    dispatchNativeSelectionAction(activity, action, selectionMode = {
                        runCatching { web.javaClass.getDeclaredField("selectionMode").apply { isAccessible = true }.get(web)
                            as? android.view.ActionMode }.getOrNull()
                    }, requireVisibleToolbar = requireVisibleToolbar) {
                        val (x, y) = glyph(id, word).let { point(it.x, it.y) }
                        val press = uiAutomation.executeShellCommand("input touchscreen swipe $x $y $x $y 800")
                        android.os.ParcelFileDescriptor.AutoCloseInputStream(press).use { check(it.bufferedReader().readText().isBlank()) }
                        web = sourceWeb()
                        inspect(web)
                    }
                }
                fun addSelectionNote(inspect: (android.webkit.WebView) -> Unit = {}) =
                    activateSelection(activity.getString(R.string.annotation_add_selection_note), inspect = inspect)
                fun actualMint(id: String = "selected-copy", word: String = quote): Boolean {
                    val color = glyph(id, word).let { pixel(it.x, it.y) }
                    return android.graphics.Color.green(color) > android.graphics.Color.red(color) + 20
                }
                fun savedMark(text: String, noteOnly: Boolean): PdfHighlight = library.pdfHighlights(book.id)
                    .single { it.quote == quote }.also {
                        check(it.page == 1 && it.note == text && it.noteOnly == noteOnly) { "Wrong fixed EPUB note: $it" }
                        check(it.bounds.single().let { rect -> rect.left in 0.19f..0.21f && rect.top in 0.599f..0.622f &&
                            rect.width() in 0.34f..0.44f && rect.height() in 0.028f..0.055f }) { "Wrong physical anchor: ${it.bounds}" }
                    }
                fun savedDirect(): PdfHighlight = library.pdfHighlights(book.id).single { it.quote == directQuote }.also {
                    check(it.page == 1 && it.note.isEmpty() && !it.noteOnly && it.style == PdfMarkStyle.MINT)
                    val bounds = it.bounds.single()
                    check(bounds.left in 0.19f..0.21f && bounds.top in 0.46f..0.49f)
                    val web = sourceWeb()
                    lateinit var scroll: PointF
                    runOnMainSync { scroll = PointF(web.scrollX.toFloat() / web.width, web.scrollY.toFloat() / web.height) }
                    val samples = (1..5).flatMap { row ->
                        (1..7).map { column ->
                            point(bounds.left + bounds.width() * column / 8 - scroll.x,
                                bounds.top + bounds.height() * row / 6 - scroll.y)
                        }
                    }
                    val glyph = glyph("highlight-only", directQuote)
                    val source = point(glyph.x, glyph.y)
                    check(glyph.x + scroll.x in bounds.left..bounds.right && glyph.y + scroll.y in bounds.top..bounds.bottom) {
                        "XHTML glyph $source ($glyph + $scroll) differs from the saved page rectangle $bounds"
                    }
                    var colors = emptyList<Int>()
                    check((0 until 20).any {
                        val image = checkNotNull(uiAutomation.takeScreenshot())
                        colors = try { samples.map { (x, y) -> image.getPixel(x, y) } } finally { image.recycle() }
                        val mint = colors.count { color -> Color.green(color) > Color.red(color) + 20 } >= samples.size / 2
                        if (!mint) SystemClock.sleep(150)
                        mint
                    }) {
                        "The note-free XHTML geometry $bounds was not painted mint at $source with scroll $scroll; " +
                            "samples ${samples.first()}..${samples.last()}: ${colors.groupingBy { color -> color.toUInt().toString(16) }.eachCount()}"
                    }
                }

                if (!cold) {
                    multilingualFolio(activity, 1)
                    clickMultilingualControl(activity, R.string.next_page)
                }
                val opening = multilingualFolio(activity, 2)
                waitForRenderedMarker(marker)
                val baseBlue = 0xFF365DA9.toInt()
                check(pixel(.78f, .638f) == baseBlue) { "The book's script changed its marker on load" }
                tap(.78f, .638f)
                check(pixel(.78f, .638f) == baseBlue) { "The book's authored event handler ran" }

                if (!cold) {
                    verifyFixedSelectionTools(activity, book.id, title, author, quote, cover, "selected-copy") { action ->
                        activateSelection(action, requireVisibleToolbar = action == activity.getString(R.string.translate)) { web ->
                            check(evaluateNoteJavascript(web, "window.getSelection().toString()") == JSONObject.quote(quote))
                        }
                    }
                    waitForRenderedMarker(marker)
                    openFixedHighlightStyles(activity) { action ->
                        activateSelection(action, "highlight-only", directQuote) { web ->
                            check(evaluateNoteJavascript(web, "window.getSelection().toString()") == JSONObject.quote(directQuote))
                        }
                    }
                    chooseVisibleReaderOption(activity.getString(PdfMarkStyle.MINT.titleResource))
                    val direct = savedDirect()
                    check(checkpoint.edit().putString("directBounds", direct.encodedBounds()).commit())
                    val fragment = waitForRenderedMarker(fragmentMarker)
                    tapReaderScreenPoint(fragment.x.toInt(), fragment.y.toInt())
                    check(multilingualFolio(activity, 2) == opening)
                    check((0 until 30).any {
                        if ((evaluateNoteJavascript(sourceWeb(), "scrollY").toDoubleOrNull() ?: 0.0) > 0.5) true
                        else { SystemClock.sleep(100); false }
                    }) { "The authored fragment did not scroll within its fixed sheet" }
                    lateinit var originalRange: JSONArray
                    addSelectionNote { web ->
                        originalRange = JSONArray(evaluateNoteJavascript(web, """
                            (() => {
                                const selected = window.getSelection(), target = document.getElementById('selected-copy');
                                const range = document.createRange();
                                range.setStart(target.firstChild, 0);
                                range.setEnd(target.firstChild, ${quote.length});
                                const box = range.getBoundingClientRect();
                                const actual = selected.rangeCount ? selected.getRangeAt(0) : null;
                                const coversTarget = actual && actual.comparePoint(target.firstChild, 0) === 0 &&
                                    actual.comparePoint(target.firstChild, ${quote.length}) === 0;
                                return [selected.toString(), !!coversTarget, box.left + scrollX, box.top + scrollY,
                                    box.right + scrollX, box.bottom + scrollY, scrollY];
                            })()
                        """.trimIndent()))
                        check(originalRange.getString(0) == quote && originalRange.getBoolean(1)) { "Wrong native selection: $originalRange" }
                    }
                    waitForAccessibilityNode(quote) { it.isVisibleToUser && it.text?.toString() == quote }
                    changeDraft("", note)
                    click(R.string.save)
                    val saved = savedMark(note, noteOnly = true)
                    val actual = saved.bounds.single()
                    listOf(actual.left.toDouble(), actual.top.toDouble(), actual.right.toDouble(), actual.bottom.toDouble())
                        .forEachIndexed { index, value ->
                            val expected = originalRange.getDouble(index + 2) / if (index % 2 == 0) 640 else 900
                            check(kotlin.math.abs(value - expected) < .004) { "Selected rectangle $actual differs from DOM $originalRange" }
                        }
                    check(checkpoint.edit().putString("bounds", saved.encodedBounds()).commit())
                    sendStatus(1, Bundle().apply {
                        putString("stream", "\nFIXED EPUB SELECTION RECT ${saved.encodedBounds()} fragmentScroll=${originalRange.getDouble(6)}\n")
                    })
                    check(multilingualFolio(activity, 2) == opening)
                    check(!actualMint())
                    openNote(note)
                    click(R.string.close)
                } else {
                    val direct = savedDirect()
                    check(direct.encodedBounds() == checkpoint.getString("directBounds", null))
                    val previous = savedMark(note, noteOnly = true)
                    check(previous.encodedBounds() == checkpoint.getString("bounds", null))
                    glyph("other-copy").let { tap(it.x, it.y) }
                    SystemClock.sleep(350)
                    check(uiAutomation.rootInActiveWindow.findAccessibilityNodeInfosByText(note).orEmpty().none { it.isVisibleToUser }) {
                        "The same word at a different fixed-page position opened the note"
                    }
                    openNote(note)
                    click(R.string.annotation_edit)
                    changeDraft(note, revised)
                    val spinner = waitForAccessibilityNode(activity.getString(R.string.annotation_style)) {
                        it.isVisibleToUser && it.className == "android.widget.Spinner"
                    }
                    check(spinner.performAction(AccessibilityNodeInfo.ACTION_CLICK))
                    chooseVisibleReaderOption(activity.getString(PdfMarkStyle.MINT.titleResource))
                    click(R.string.save)
                    val saved = savedMark(revised, noteOnly = false)
                    check(saved.bounds == previous.bounds && saved.style == PdfMarkStyle.MINT)
                    check(multilingualFolio(activity, 2) == opening)
                    openNote(revised)
                    click(R.string.close)
                    val noteAction = activity.getString(R.string.annotation_open_selection_note, quote)
                    val leafLabel = activity.getString(R.string.physical_page, 2)
                    val leaf = waitForAccessibilityNode(leafLabel) { node ->
                        node.isVisibleToUser && node.actionList.any { it.label?.toString() == noteAction }
                    }
                    check(leaf.performAction(leaf.actionList.single { it.label?.toString() == noteAction }.id))
                    waitForAccessibilityNode(revised) { it.isVisibleToUser && it.text?.toString() == "$quote\n\n$revised" }
                    click(R.string.close)
                    check((0 until 20).any {
                        if (actualMint()) true else { SystemClock.sleep(150); false }
                    }) { "The selected geometry was not painted mint" }
                    applyAccessibleReaderZoom(activity)
                    addSelectionNote()
                    field(revised)
                    click(R.string.cancel)
                    check(savedMark(revised, noteOnly = false).bounds == previous.bounds)
                    clickAccessibilityNode(activity.getString(R.string.zoom_value, "230%"))
                    click(R.string.fit_page)
                    waitForAccessibilityNode(activity.getString(R.string.zoom_value, "100%")) { it.isClickable }
                    val exported = ReadingExchange.export(library)
                    check(exported.omitted == 0)
                    val annotations = JSONObject(exported.bytes.decodeToString()).getJSONArray("annotations")
                    val rows = List(annotations.length(), annotations::getJSONObject)
                    val row = rows.single { it.getString("quotation") == quote }
                    check(row.getString("note") == revised && row.getString("highlight") == "mint")
                    val position = JSONObject(row.getString("position"))
                    check(position.getInt("page") == 2 && position.getJSONArray("rects").length() == 1)
                    val directRow = rows.single { it.getString("quotation") == directQuote }
                    check(directRow.getString("note").isEmpty() && directRow.getString("highlight") == "mint")
                    val roundTrip = ReadingExchange.prepare(exported.bytes.inputStream(), library)
                    val restored = roundTrip.changes.single().pdfHighlights
                    check(roundTrip.unmapped == 0 && restored.single { it.quote == quote }.let {
                        it.page == saved.page && it.quote == saved.quote && it.note == saved.note && it.style == saved.style
                    })
                    val directRestored = restored.single { it.quote == directQuote }
                    check(directRestored.copy(bounds = direct.bounds) == direct)
                    val expected = direct.bounds.single()
                    val actual = directRestored.bounds.single()
                    check(listOf(actual.left - expected.left, actual.top - expected.top,
                        actual.right - expected.right, actual.bottom - expected.bottom).all { kotlin.math.abs(it) < .00002f })
                    sendStatus(1, Bundle().apply {
                        putString("stream", "\nFIXED XHTML DIRECT HIGHLIGHT PASS cold mint paint, blank note and exact Windows v1 geometry\n")
                    })
                }
                val link = waitForRenderedMarker(marker)
                tapReaderScreenPoint(link.x.toInt(), link.y.toInt())
                multilingualFolio(activity, 1)
                click(R.string.return_to_origin)
                check(multilingualFolio(activity, 2) == opening)
                val digest = MessageDigest.getInstance("SHA-256").digest(library.file(book).readBytes())
                    .joinToString("") { "%02x".format(it) }
                check(digest == book.id) { "Selecting an annotation modified the original EPUB" }
            } finally {
                runOnMainSync { activity.finish() }
                waitForIdleSync()
            }
        }
        return "FIXED EPUB SELECTION NOTE PASS ${if (cold) "cold" else "live"} pid=${android.os.Process.myPid()}"
    }

    private fun verifyFixedEpubGeometryNotes(): String {
        val quote = "Ledger text"
        val link = "Ledger link"
        val note = "Imported from the desktop fixed page"
        val changed = "Edited on Android at the same fixed page"
        val color = 0xFFE2E6F1.toInt()
        val epub = uniqueEpubFixture("mobile-fixed-epub.epub") { path, bytes ->
            if (path != "EPUB/chapter-2.xhtml") bytes else bytes.decodeToString().replace("</body>", """
                <div style="position:absolute;left:128px;top:540px;width:192px;height:36px;background:#e2e6f1;">$quote</div>
                <a href="chapter-1.xhtml" style="display:block;position:absolute;left:128px;top:612px;width:192px;height:36px;background:#e2e6f1;">$link</a>
                </body>
            """.trimIndent()).encodeToByteArray()
        }
        lateinit var bookId: String
        fun windowsAnchor(page: Int, top: Double) = JSONObject().put("page", page)
            .put("rects", JSONArray().put(JSONArray(listOf(.2, top, .3, .04))))

        withResumedTestBook("Fixed EPUB Geometry QA.epub", epub, "OFF", ReaderLayout.SINGLE,
            prepare = { library, book ->
                bookId = book.id
                library.setPosition(bookId, 0, reopened = true)
                val root = JSONObject(ReadingExchange.export(library).bytes.decodeToString())
                fun row(id: Int, anchor: JSONObject, quote: String, note: String, style: String) = JSONObject()
                    .put("id", id).put("bookId", bookId).put("position", anchor.toString())
                    .put("quotation", quote).put("note", note).put("highlight", style).put("updatedAt", 0)
                root.put("annotations", JSONArray().put(row(1, windowsAnchor(2, .6), quote, note, "mint"))
                    .put(row(2, windowsAnchor(2, .68), link, "Desktop note without paint", "none"))
                    .put(row(3, windowsAnchor(3, .6), quote, "Invalid third page", "mint")))
                val plan = ReadingExchange.prepare(root.toString().byteInputStream(), library)
                check(plan.unmapped == 1) { "Expected only the invalid physical page to be unmapped; got ${plan.unmapped}" }
                repeat(2) { library.applyExchange(plan.changes) }
                val rows = library.pdfHighlights(bookId)
                check(rows.size == 2 && rows.all { it.page == 1 })
            }) { activity ->
            fun details(text: String) {
                val annotations = activity.getString(R.string.annotations)
                val controls = uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(annotations).orEmpty()
                if (controls.none { it.isVisibleToUser && it.isClickable }) {
                    clickMultilingualControl(activity, R.string.reading_tools)
                }
                clickMultilingualControl(activity, R.string.annotations)
                var row: AccessibilityNodeInfo? = waitForAccessibilityNode(text) {
                    it.isVisibleToUser && it.text?.toString()?.contains(text) == true
                }
                while (row != null && !row.isClickable) row = row.parent
                check(row?.performAction(AccessibilityNodeInfo.ACTION_CLICK) == true)
            }
            fun click(resource: Int) = clickAccessibilityNode(activity.getString(resource))
            fun screenPoint(x: Float, y: Float): Pair<Int, Int> {
                repeat(50) {
                    var result: Pair<Int, Int>? = null
                    runOnMainSync {
                        val view = findFixedPublication(activity.window.decorView, 1)?.getChildAt(0)
                        if (view != null && view.width > 0 && view.height > 0) {
                            val origin = IntArray(2).also(view::getLocationOnScreen)
                            result = origin[0] + (view.width * x).toInt() to origin[1] + (view.height * y).toInt()
                        }
                    }
                    result?.let { return it }
                    SystemClock.sleep(100)
                }
                error("Fixed EPUB page 2 never appeared")
            }
            fun pixel(x: Int, y: Int): Int {
                val image = checkNotNull(uiAutomation.takeScreenshot())
                return try { image.getPixel(x, y) } finally { image.recycle() }
            }
            fun renderedLinkPoint(): Pair<Int, Int> {
                repeat(30) {
                    val point = screenPoint(.46f, .70f)
                    if (pixel(point.first, point.second) == color) return point
                    SystemClock.sleep(150)
                }
                error("The authored link did not render at its original page coordinates")
            }

            val original = multilingualFolio(activity, 1)
            details(note)
            click(R.string.annotation_jump)
            multilingualFolio(activity, 2)
            val (linkX, linkY) = screenPoint(.46f, .70f)
            val (markX, markY) = screenPoint(.46f, .62f)
            var painted = false
            repeat(25) {
                if (!painted) {
                    val markedColor = pixel(markX, markY)
                    painted = pixel(linkX, linkY) == color &&
                        android.graphics.Color.red(markedColor) < android.graphics.Color.red(color) - 15 &&
                        android.graphics.Color.green(markedColor) > android.graphics.Color.red(markedColor) + 20
                    if (!painted) SystemClock.sleep(200)
                }
            }
            check(painted) { "Fixed EPUB expected a mint region and an unpainted link, got ${pixel(markX, markY).toUInt().toString(16)} / ${pixel(linkX, linkY).toUInt().toString(16)}" }
            click(R.string.return_to_origin)
            check(multilingualFolio(activity, 1) == original)
            details(note)
            click(R.string.annotation_edit)
            val field = waitForAccessibilityNode(note) { it.isVisibleToUser && it.isEditable && it.text?.toString() == note }
            check(field.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, changed)
            }))
            click(R.string.save)
            waitForAccessibilityNode(changed) {
                it.isVisibleToUser && it.text?.toString()?.contains(changed) == true
            }
            click(R.string.close)
            clickMultilingualControl(activity, R.string.next_page)
            multilingualFolio(activity, 2)
            val currentLink = renderedLinkPoint()
            tapReaderScreenPoint(currentLink.first, currentLink.second)
            check(multilingualFolio(activity, 1) == original)
            click(R.string.return_to_origin)
            multilingualFolio(activity, 2)

            Library(targetContext).use { library ->
                val exported = ReadingExchange.export(library)
                check(exported.omitted == 0) { "Fixed EPUB export omitted ${exported.omitted} reading records" }
                val root = JSONObject(exported.bytes.decodeToString())
                val resume = root.getJSONArray("readingPositions").getJSONObject(0)
                check(resume.getString("bookId") == bookId && resume.getString("position") == "2")
                val roundTrip = ReadingExchange.prepare(exported.bytes.inputStream(), library)
                check(roundTrip.unmapped == 0 && roundTrip.changes.single { it.id == bookId }.page == 1)
                val output = root.getJSONArray("annotations")
                val rows = (0 until output.length()).map(output::getJSONObject).filter { it.getString("bookId") == bookId }
                check(rows.size == 2)
                for ((term, expected) in listOf(quote to Triple(changed, "mint", .6),
                        link to Triple("Desktop note without paint", "none", .68))) {
                    val row = rows.single { it.getString("quotation") == term }
                    val position = JSONObject(row.getString("position"))
                    check(row.getString("note") == expected.first && row.getString("highlight") == expected.second)
                    check(position.getInt("page") == 2)
                    val rects = position.getJSONArray("rects")
                    check(rects.length() == 1)
                    val bounds = rects.getJSONArray(0)
                    listOf(.2, expected.third, .3, .04).forEachIndexed { index, expectedValue ->
                        check(kotlin.math.abs(bounds.getDouble(index) - expectedValue) < .00001)
                    }
                }
            }
        }
        return "PASS: fixed EPUB Windows geometry, mint pixels, no paint, author link, precise return, edit and export"
    }

    private fun verifyPdfSelectionNote(cold: Boolean): String {
        val quote = "LanternEntry"
        val note = "PDF region note kept with its quote"
        val revised = "PDF region note edited on the same text"
        val checkpoint = targetContext.getSharedPreferences("pdf_selection_note_qa", Context.MODE_PRIVATE)
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        check(settings.edit().putBoolean(ShelfDisplaySettings.RESUME_KEY, true)
            .putBoolean("reader_both_edges_advance", false)
            .putString("reader_layout", ReaderLayout.SINGLE.name).commit())
        Library(targetContext).use { library ->
            val book = if (cold) library.books().single { it.id == checkpoint.getString("book", null) } else {
                val fixture = PdfDocument()
                val bytes = try {
                    val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { textSize = 24f }
                    for ((index, line) in listOf("Upper passage on the cover", "Open $quote in this passage").withIndex()) {
                        val page = fixture.startPage(PdfDocument.PageInfo.Builder(612, 792, index + 1).create())
                        page.canvas.drawText(line, if (index == 1) 214f else 56f, 120f, paint)
                        fixture.finishPage(page)
                    }
                    ByteArrayOutputStream().also(fixture::writeTo).toByteArray()
                } finally { fixture.close() }
                library.importBook("PDF Selection Note QA.pdf", bytes.inputStream()).also {
                    library.setPosition(it.id, 0, reopened = true)
                    check(checkpoint.edit().putString("book", it.id).commit())
                }
            }
            var activity = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            try {
                val (physicalPage, target, bounds) = NativeDocument.open(library.file(book), book).use { doc ->
                    val pdf = checkNotNull(doc.pdfSource)
                    val hit = checkNotNull(AndroidPdfSearch.find(pdf, quote, emptyMap(), targetContext.cacheDir)).hits.single()
                    check(hit.page == 1)
                    val first = hit.bounds.first()
                    val point = PointF(first.centerX(), first.centerY())
                    val selection = checkNotNull(AndroidPdfSearch.select(pdf, hit.page, point, point, targetContext.cacheDir))
                    check(selection.text == quote)
                    Triple(hit.page, point, selection.bounds)
                }
                fun click(resource: Int) {
                    val label = activity.getString(resource)
                    val control = waitForAccessibilityNode(label) { node ->
                        node.isVisibleToUser && node.isClickable &&
                            (node.text?.toString().equals(label, ignoreCase = true) ||
                                node.contentDescription?.toString().equals(label, ignoreCase = true))
                    }
                    check(control.performAction(AccessibilityNodeInfo.ACTION_CLICK))
                }
                fun openDraft() {
                    longPressFixedReaderText(activity, physicalPage, target)
                    waitForAccessibilityNode(quote) { it.isVisibleToUser && it.text?.toString() == quote }
                    click(R.string.annotation_add_selection_note)
                }
                fun field(draft: String? = null): AccessibilityNodeInfo {
                    repeat(60) {
                        val input = editableAccessibilityNode(uiAutomation.rootInActiveWindow)
                        if (input != null && input.refresh() && input.isVisibleToUser &&
                            (draft == null || input.text?.toString() == draft)) return input
                        SystemClock.sleep(100)
                    }
                    error("Missing PDF annotation text field with draft $draft")
                }
                fun type(text: String) {
                    check(field().performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                        putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, text)
                    }))
                    field(text)
                }
                fun selectionRecord(message: String, noteOnly: Boolean, color: PdfMarkStyle): PdfHighlight {
                    repeat(60) {
                        val row = library.pdfHighlights(book.id).singleOrNull()
                        if (row != null && row.page == physicalPage && row.quote == quote && row.bounds == bounds &&
                            row.note == message && row.noteOnly == noteOnly && row.style == color) return row
                        SystemClock.sleep(100)
                    }
                    error("Unexpected PDF region note: ${library.pdfHighlights(book.id)} against $bounds")
                }
                fun openMark() {
                    clickMultilingualControl(activity, R.string.annotations)
                    var row: AccessibilityNodeInfo? = waitForAccessibilityNode(revised) {
                        it.isVisibleToUser && it.text?.toString()?.contains(revised) == true
                    }
                    while (row != null && !row.isClickable) row = row.parent
                    check(row?.performAction(AccessibilityNodeInfo.ACTION_CLICK) == true)
                }
                fun inlineDetails(expected: String) {
                    waitForAccessibilityNode(expected) {
                        it.isVisibleToUser && it.text?.toString()?.contains(expected) == true
                    }
                }
                fun openInlineText(expected: String) {
                    tapFixedReaderText(activity, physicalPage, target)
                    inlineDetails(expected)
                }
                val toolbar = MainActivity::class.java.getDeclaredField("TOOLS_ID").apply { isAccessible = true }.getInt(null)
                fun toolsVisible(): Boolean {
                    repeat(100) {
                        var visible: Boolean? = null
                        runOnMainSync {
                            if (activity.hasWindowFocus()) visible = activity.findViewById<View>(toolbar)?.isShown
                        }
                        visible?.let { return it }
                        SystemClock.sleep(100)
                    }
                    error("PDF toolbar did not attach to the active reader")
                }
                if (!cold) {
                    multilingualFolio(activity, 1)
                    clickMultilingualControl(activity, R.string.next_page)
                    multilingualFolio(activity, physicalPage + 1)
                    val baseline = pdfRegionPixels(activity, physicalPage, bounds.first())
                    check(checkpoint.edit().putInt("unpainted", baseline.contentHashCode()).commit())
                    openDraft()
                    click(R.string.save)
                    check(library.pdfHighlights(book.id).isEmpty())
                    openDraft()
                    type("Canceled PDF draft")
                    click(R.string.cancel)
                    check(library.pdfHighlights(book.id).isEmpty())

                    openDraft()
                    type(note)
                    check(book.id.matches(Regex("[0-9a-f]{64}")))
                    val db = library.writableDatabase
                    db.execSQL("""
                        CREATE TRIGGER reject_pdf_selection_note BEFORE INSERT ON pdf_highlights
                        WHEN NEW.book_id = '${book.id}' AND NEW.page = $physicalPage
                        BEGIN SELECT RAISE(ABORT, 'reject PDF selected note until retry'); END
                    """.trimIndent())
                    try {
                        click(R.string.save)
                        val failure = activity.getString(R.string.annotation_save_failed)
                        waitForAccessibilityNode(failure) { it.isVisibleToUser && it.text?.toString() == failure }
                        check(library.pdfHighlights(book.id).isEmpty())
                        click(R.string.ok)
                        field(note)
                    } finally {
                        db.execSQL("DROP TRIGGER reject_pdf_selection_note")
                    }
                    activity = recreateAnnotationEditor(activity, note, R.string.annotation_no_highlight)
                    click(R.string.save)
                    selectionRecord(note, noteOnly = true, color = PdfMarkStyle.AMBER)
                    check(pdfRegionPixels(activity, physicalPage, bounds.first()).contentEquals(baseline)) {
                        "Adding the PDF note painted the selected region"
                    }
                    val originalTools = toolsVisible()
                    openInlineText(note)
                    click(R.string.close)
                    check(toolsVisible() == originalTools) { "Tapping annotated text unexpectedly toggled reader tools" }
                    val button = pdfNoteButton(activity, quote)
                    val boundsOnScreen = Rect().also(button::getBoundsInScreen)
                    check(boundsOnScreen.width() > 0 && boundsOnScreen.height() > 0)
                    tapReaderScreenPoint(boundsOnScreen.centerX(), boundsOnScreen.centerY())
                    inlineDetails(note)
                    click(R.string.close)
                    check(pdfNoteButton(activity, quote).performAction(AccessibilityNodeInfo.ACTION_CLICK))
                    inlineDetails(note)
                    click(R.string.close)
                    waitForReaderView(activity, "PDF page focused after closing the annotation") { view ->
                        (view as? FixedPageView)?.takeIf {
                            activity.hasWindowFocus() && it.isShown && it.originalPage == physicalPage
                        }
                    }
                    check(library.books().single { it.id == book.id }.page == physicalPage)
                    tapMultilingualPageEdge(activity, left = true, vertical = false)
                    multilingualFolio(activity, 1)
                    tapMultilingualPageEdge(activity, left = false, vertical = false)
                    multilingualFolio(activity, physicalPage + 1)
                    if (toolsVisible()) clickMultilingualControl(activity, R.string.reading_tools)
                    verifyReaderToolsCenterTap(activity, "PDF note blank center", physicalPage + 1) {
                        selectionRecord(note, noteOnly = true, color = PdfMarkStyle.AMBER)
                    }
                    sendStatus(1, Bundle().apply {
                        putString("stream", "\nPDF INLINE NOTE PASS text, margin badge, accessibility action and blank page edges\n")
                    })

                    openDraft()
                    field(note)
                    chooseNoteStyle(activity, PdfMarkStyle.LAVENDER)
                    activity = recreateAnnotationEditor(activity, note, PdfMarkStyle.LAVENDER.titleResource)
                    click(R.string.save)
                    selectionRecord(note, noteOnly = false, color = PdfMarkStyle.LAVENDER)
                    val lavender = pdfRegionPixels(activity, physicalPage, bounds.first())
                    check(!lavender.contentEquals(baseline)) { "The PDF note editor did not paint its explicitly selected color" }

                    longPressFixedReaderText(activity, physicalPage, target)
                    waitForAccessibilityNode(quote) { it.isVisibleToUser && it.text?.toString() == quote }
                    click(R.string.mark_selection)
                    chooseVisibleReaderOption(activity.getString(PdfMarkStyle.MINT.titleResource))
                    selectionRecord(note, noteOnly = false, color = PdfMarkStyle.MINT)
                    val painted = pdfRegionPixels(activity, physicalPage, bounds.first())
                    check(!painted.contentEquals(baseline) && !painted.contentEquals(lavender)) {
                        "Choosing mint did not repaint the PDF region"
                    }
                    openDraft()
                    field(note)
                    type(revised)
                    activity = recreateAnnotationEditor(activity, revised, PdfMarkStyle.MINT.titleResource)
                    click(R.string.save)
                    val edited = selectionRecord(revised, noteOnly = false, color = PdfMarkStyle.MINT)
                    check(pdfRegionPixels(activity, physicalPage, bounds.first()).contentEquals(painted)) {
                        "Editing the PDF note changed its existing color"
                    }

                    openDraft()
                    field(revised)
                    val staleDraft = "Another PDF draft"
                    type(staleDraft)
                    activity = recreateAnnotationEditor(activity, staleDraft, PdfMarkStyle.MINT.titleResource)
                    library.editPdfHighlight(book.id, edited, revised, PdfMarkStyle.UNDERLINE)
                    click(R.string.save)
                    val changed = activity.getString(R.string.annotation_page_note_changed)
                    waitForAccessibilityNode(changed) { it.isVisibleToUser && it.text?.toString() == changed }
                    click(R.string.ok)
                    field(staleDraft)
                    selectionRecord(revised, noteOnly = false, color = PdfMarkStyle.UNDERLINE)
                    click(R.string.cancel)
                    check(library.books().single { it.id == book.id }.page == physicalPage)
                    sendStatus(1, Bundle().apply {
                        putString("stream", "\nANNOTATION DRAFT PASS PDF new retry existing style stale bounds=${bounds.size}\n")
                    })
                    clickMultilingualControl(activity, R.string.reading_tools)
                    openMark()
                    click(R.string.annotation_clear_highlight)
                    waitForAccessibilityNode(revised) { it.isVisibleToUser && it.text?.toString()?.contains(revised) == true }
                    click(R.string.close)
                    check(pdfRegionPixels(activity, physicalPage, bounds.first()).contentEquals(baseline)) {
                        "Clearing the PDF highlight did not remove its paint"
                    }
                } else {
                    multilingualFolio(activity, physicalPage + 1)
                    val plain = pdfRegionPixels(activity, physicalPage, bounds.first())
                    check(plain.contentHashCode() == checkpoint.getInt("unpainted", 0)) { "PDF note-only paint changed after cold reopen" }
                    openInlineText(revised)
                    click(R.string.close)
                    clickMultilingualControl(activity, R.string.previous_page)
                    multilingualFolio(activity, 1)
                    clickMultilingualControl(activity, R.string.reading_tools)
                    openMark()
                    click(R.string.annotation_jump)
                    multilingualFolio(activity, physicalPage + 1)
                    check(!pdfRegionPixels(activity, physicalPage, bounds.first()).contentEquals(plain)) {
                        "The PDF annotation jump did not target the exact region"
                    }
                    clickMultilingualControl(activity, R.string.return_to_origin)
                    multilingualFolio(activity, 1)
                    clickMultilingualControl(activity, R.string.next_page)
                    multilingualFolio(activity, physicalPage + 1)
                    sendStatus(1, Bundle().apply { putString("stream", "\nPDF INLINE NOTE PASS cold reopen\n") })
                }
                val mark = selectionRecord(revised, noteOnly = true, color = PdfMarkStyle.AMBER)
                check(library.books().single { it.id == book.id }.page == physicalPage)
                verifyPdfNoteExchange(library, book, mark)
                if (cold) {
                    fun showTools() {
                        if (!toolsVisible()) clickMultilingualControl(activity, R.string.reading_tools)
                    }
                    fun center(): PointF = waitForReaderView(activity, "original PDF viewport") { view ->
                        (view as? FixedPageView)?.takeIf { activity.hasWindowFocus() && it.originalPage == physicalPage }
                            ?.captureCenter()
                    }
                    showTools()
                    applyAccessibleReaderZoom(activity)
                    panAccessibleOriginalPage(activity.getString(R.string.physical_page, physicalPage + 1),
                        AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_UP)
                    val zoomed = center()
                    openInlineText(revised)
                    click(R.string.close)
                    val afterDetails = center()
                    check(kotlin.math.abs(afterDetails.x - zoomed.x) < .01f &&
                        kotlin.math.abs(afterDetails.y - zoomed.y) < .01f) { "PDF note moved the zoomed viewport" }
                    clickFocusedPdfNote(activity, quote)
                    inlineDetails(revised)
                    sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                    val afterBack = center()
                    check(kotlin.math.abs(afterBack.x - zoomed.x) < .01f &&
                        kotlin.math.abs(afterBack.y - zoomed.y) < .01f) { "System Back moved the zoomed viewport" }
                    clickAccessibilityNode(activity.getString(R.string.zoom_value, "230%"))
                    clickAccessibilityNode(activity.getString(R.string.fit_page))
                    sendStatus(1, Bundle().apply {
                        putString("stream", "\nPDF INLINE NOTE PASS zoomed and panned viewport, virtual accessibility focus and Back\n")
                    })

                    fun chooseLayout(option: Int) {
                        showTools()
                        clickMultilingualControl(activity, R.string.layout)
                        clickAccessibilityNode(activity.getString(R.string.reading_layout))
                        chooseVisibleReaderOption(activity.getString(option))
                    }
                    chooseLayout(R.string.continuous)
                    val list = waitForReaderView(activity, "actual continuous PDF list") { it as? ListView }
                    fun offset() = waitForReaderView(activity, "original continuous PDF item offset") { view ->
                        if (view !== list || !activity.hasWindowFocus()) return@waitForReaderView null
                        val item = list.getChildAt(0) as? FixedPageView ?: return@waitForReaderView null
                        (list.firstVisiblePosition to item.top).takeIf { item.originalPage == physicalPage }
                    }
                    val continuous = offset()
                    openInlineText(revised)
                    click(R.string.close)
                    check(offset() == continuous)
                    sendStatus(1, Bundle().apply { putString("stream", "\nPDF INLINE NOTE PASS continuous scroll position\n") })

                    if (activity.resources.configuration.orientation != Configuration.ORIENTATION_LANDSCAPE) {
                        activity = rotateReader(activity, landscape = true)
                    }
                    chooseLayout(R.string.two_pages)
                    waitForReaderView(activity, "two simultaneous original PDF leaves") { view ->
                        val spread = view as? LinearLayout ?: return@waitForReaderView null
                        spread.takeIf { it.childCount == 2 && (0..1).all { side -> it.getChildAt(side) is FixedPageView } }
                    }
                    val spreadPage = library.books().single { it.id == book.id }.page
                    openInlineText(revised)
                    click(R.string.close)
                    check(library.books().single { it.id == book.id }.page == spreadPage)
                    sendStatus(1, Bundle().apply { putString("stream", "\nPDF INLINE NOTE PASS actual facing spread\n") })
                }
                val phase = if (cold) "cold" else "live"
                sendStatus(1, Bundle().apply { putString("stream", "\nPDF SELECTION NOTE PASS $phase physicalPage=2 region=$bounds\n") })
            } finally {
                runOnMainSync { activity.finish() }
                waitForIdleSync()
            }
            if (!cold) {
                val scratch = File(targetContext.cacheDir, "pdf-note-regression-${UUID.randomUUID()}").apply { mkdirs() }
                try {
                    library.file(book).copyTo(File(scratch, "pdf-search.pdf"))
                    verifyPdfHighlightPersistence(scratch)
                    verifyPdfHighlightExchange(scratch)
                    sendStatus(1, Bundle().apply { putString("stream", "\nPDF SELECTION NOTE PASS legacy four styles\n") })
                } finally { scratch.deleteRecursively() }
            }
        }
        return "PASS: native PDF selection note, painting, exact region jump and Windows v1 roundtrip" +
            "\nPDF SELECTION NOTE PID ${android.os.Process.myPid()}"
    }

    private fun pdfRegionPixels(activity: Activity, index: Int, region: RectF): IntArray {
        val leaf = waitForReaderView(activity, "focused PDF page ${index + 1}") { view ->
            (view as? FixedPageView)?.takeIf { activity.hasWindowFocus() && it.originalPage == index && it.width > 0 }
        }
        lateinit var pixels: IntArray
        runOnMainSync {
            val image = checkNotNull(leaf.drawable)
            val box = RectF(region.left * image.intrinsicWidth, region.top * image.intrinsicHeight,
                region.right * image.intrinsicWidth, region.bottom * image.intrinsicHeight)
            leaf.imageMatrix.mapRect(box)
            val rect = Rect()
            box.roundOut(rect)
            check(rect.intersect(0, 0, leaf.width, leaf.height)) { "PDF selection region is outside the viewport: $box" }
            val bitmap = Bitmap.createBitmap(rect.width(), rect.height(), Bitmap.Config.ARGB_8888)
            try {
                leaf.draw(android.graphics.Canvas(bitmap).apply { translate(-rect.left.toFloat(), -rect.top.toFloat()) })
                pixels = IntArray(bitmap.width * bitmap.height)
                bitmap.getPixels(pixels, 0, bitmap.width, 0, 0, bitmap.width, bitmap.height)
            } finally { bitmap.recycle() }
        }
        return pixels
    }

    private fun verifyPdfNoteExchange(library: Library, book: Book, mark: PdfHighlight) {
        val exported = ReadingExchange.export(library)
        check(exported.omitted == 0)
        val root = JSONObject(exported.bytes.decodeToString())
        val row = root.getJSONArray("annotations").getJSONObject(0)
        check(row.getString("bookId") == book.id && row.getString("highlight") == "none" &&
            row.getString("quotation") == mark.quote && row.getString("note") == mark.note)
        val original = JSONObject(row.getString("position"))
        check(original.getInt("page") == mark.page + 1 && original.getJSONArray("rects").length() == mark.bounds.size)
        val plan = ReadingExchange.prepare(exported.bytes.inputStream(), library)
        check(plan.unmapped == 0 && plan.changes.single().pdfHighlights == listOf(mark))
        repeat(2) { library.applyExchange(plan.changes) }
        check(library.pdfHighlights(book.id) == listOf(mark))

        val rounded = JSONArray().apply {
            // Windows' reader writes x, y, width and height rounded to five decimal places.
            for (rect in mark.bounds) put(JSONArray(listOf(rect.left.toDouble(), rect.top.toDouble(),
                rect.right.toDouble() - rect.left, rect.bottom.toDouble() - rect.top).map {
                Math.rint(it * 100_000) / 100_000
            }))
        }
        row.put("position", JSONObject().put("page", mark.page + 1).put("rects", rounded).toString())
        val name = "pdf-note-roundtrip-${UUID.randomUUID()}.db"
        val folder = File(targetContext.cacheDir, name)
        try {
            Library(targetContext, name, folder).use { target ->
                val originalBook = library.file(book).readBytes()
                val same = target.importBook("Same Original PDF.pdf", originalBook.inputStream())
                check(same.id == book.id && target.file(same).readBytes().contentEquals(originalBook))
                val fromWindows = ReadingExchange.prepare(root.toString().byteInputStream(), target)
                check(fromWindows.unmapped == 0)
                repeat(2) { target.applyExchange(fromWindows.changes) }
                val imported = target.pdfHighlights(book.id).single()
                check(imported.page == mark.page && imported.quote == mark.quote && imported.note == mark.note && imported.noteOnly)
                for (index in imported.bounds.indices) {
                    val rect = rounded.getJSONArray(index)
                    check(imported.bounds[index] == RectF(rect.getDouble(0).toFloat(), rect.getDouble(1).toFloat(),
                        (rect.getDouble(0) + rect.getDouble(2)).toFloat(), (rect.getDouble(1) + rect.getDouble(3)).toFloat()))
                }
                val echo = ReadingExchange.prepare(ReadingExchange.export(target).bytes.inputStream(), target)
                check(echo.unmapped == 0 && echo.changes.single().pdfHighlights == listOf(imported))
            }
        } finally {
            targetContext.deleteDatabase(name)
            folder.deleteRecursively()
        }
    }

    private fun verifyDirectSelectionNote(cold: Boolean, inline: Boolean = false): String {
        val quote = "ExactSelectionNote"
        val ids = targetContext.getSharedPreferences(if (inline) "inline_selection_note_qa" else "direct_selection_note_qa",
            Context.MODE_PRIVATE)
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        check(settings.edit().putBoolean(ShelfDisplaySettings.RESUME_KEY, true)
            .putString("reader_layout", ReaderLayout.SINGLE.name)
            .putString(ReaderDisplaySettings.TXT_LAYOUT_KEY, ReaderLayout.SINGLE.name)
            .putString(ReaderDisplaySettings.EPUB_LAYOUT_KEY, ReaderLayout.SINGLE.name).commit())
        Library(targetContext).use { library ->
            val formats = if (inline) listOf("TXT", "EPUB") else listOf("TXT", "EPUB", "VERTICAL")
            for (format in formats) {
                val vertical = format == "VERTICAL"
                val draft = "Direct $format selection note"
                val savedNote = if (inline) "$draft edited from source" else draft
                val book = if (cold) library.books().single { it.id == ids.getString(format, null) } else {
                    val bytes = if (format == "TXT") {
                        ("The harbor ledger. $quote belongs to this passage.\n" + "The next record.\n".repeat(180)).encodeToByteArray()
                    } else uniqueEpubFixture(if (vertical) "multilingual/ja-vertical.epub" else "multilingual/en.epub") { name, contents ->
                        if (name == "EPUB/chapter-1.xhtml") contents.decodeToString()
                            .replaceFirst("</h1>", "</h1><p>The harbor ledger. $quote belongs to this passage.</p>")
                            .encodeToByteArray() else contents
                    }
                    val extension = if (format == "TXT") "txt" else "epub"
                    library.importBook("Direct Selection Note $format QA.$extension", bytes.inputStream()).also {
                        check(ids.edit().putString(format, it.id).commit())
                    }
                }
                library.setPosition(book.id, book.page, book.sourceOffset, reopened = true)
                val expected = NativeDocument.open(library.file(book), book).use { doc ->
                    (0 until doc.pageCount).mapNotNull { index ->
                        val body = doc.text(index) ?: return@mapNotNull null
                        val start = body.indexOf(quote)
                        if (start < 0) null else TextHighlight(index, start, start + quote.length, quote, noteOnly = true)
                    }.single()
                }
                var activity = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                try {
                    multilingualFolio(activity, 1)
                    fun click(resource: Int) {
                        val title = activity.getString(resource)
                        val button = waitForAccessibilityNode(title) {
                            it.isClickable && it.text?.toString()?.equals(title, ignoreCase = true) == true
                        }
                        check(button.performAction(AccessibilityNodeInfo.ACTION_CLICK)) { "Could not press $title" }
                    }
                    fun editField(note: String): AccessibilityNodeInfo {
                        repeat(60) {
                            val field = editableAccessibilityNode(uiAutomation.rootInActiveWindow)
                            if (field != null && field.refresh() && field.isVisibleToUser &&
                                (note.isEmpty() || field.text?.toString() == note)) return field
                            SystemClock.sleep(100)
                        }
                        error("Missing editable selection note with draft '$note'")
                    }
                    fun changeDraft(note: String) {
                        check(editField("").performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                            putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, note)
                        }))
                        editField(note)
                    }
                    fun tapOriginalNote(note: String) {
                        val action = activity.getString(R.string.annotation_open_selection_note, quote)
                        waitForAccessibilityNode(quote) { node ->
                            node.isVisibleToUser && node.actionList.any { it.label?.toString() == action }
                        }
                        waitForIdleSync()
                        var x = 0
                        var y = 0
                        waitForReaderView(activity, "visible original note glyphs for '$quote'") { view ->
                            val field = (view as? ReaderTextBlock)?.takeIf { it.hasInlineNotes && activity.hasWindowFocus() }
                                ?: return@waitForReaderView null
                            val layout = field.layout ?: return@waitForReaderView null
                            val offset = field.text.indexOf(quote).takeIf { it >= 0 }?.plus(2) ?: return@waitForReaderView null
                            val line = layout.getLineForOffset(offset)
                            val origin = IntArray(2).also(field::getLocationOnScreen)
                            x = (origin[0] + field.totalPaddingLeft - field.scrollX +
                                (layout.getPrimaryHorizontal(offset) + layout.getPrimaryHorizontal(offset + 1)) / 2).toInt()
                            y = origin[1] + field.totalPaddingTop - field.scrollY +
                                (layout.getLineTop(line) + layout.getLineBottom(line)) / 2
                            val visible = Rect()
                            Unit.takeIf { field.getGlobalVisibleRect(visible) && visible.contains(x, y) }
                        }
                        tapReaderScreenPoint(x, y)
                        waitForAccessibilityNode(note) { it.isVisibleToUser && it.text?.toString() == "$quote\n\n$note" }
                    }
                    fun verifyNoteIndicator() {
                        data class Indicator(val left: Float, val baseline: Float, val density: Float, val ink: Int)
                        val indicator = waitForReaderView(activity, "unpainted note indicator under '$quote'") { view ->
                            val field = (view as? ReaderTextBlock)?.takeIf { it.hasInlineNotes && activity.hasWindowFocus() }
                                ?: return@waitForReaderView null
                            val layout = field.layout ?: return@waitForReaderView null
                            val offset = field.text.indexOf(quote).takeIf { it >= 0 } ?: return@waitForReaderView null
                            val origin = IntArray(2).also(field::getLocationOnScreen)
                            val density = field.resources.displayMetrics.density
                            Indicator(origin[0] + field.totalPaddingLeft - field.scrollX + layout.getPrimaryHorizontal(offset),
                                origin[1] + field.totalPaddingTop - field.scrollY + layout.getLineBottom(layout.getLineForOffset(offset)) - density,
                                density, field.currentTextColor)
                        }
                        val y = (indicator.baseline - 0.5f).toInt()
                        fun resemblesInk(color: Int) = listOf(0, 8, 16).all { shift ->
                            kotlin.math.abs(((color shr shift) and 255) - ((indicator.ink shr shift) and 255)) <= 24
                        }
                        repeat(24) {
                            val evidence = uiAutomation.takeScreenshot()
                            if (evidence != null) try {
                                if ((0..2).all { index ->
                                        val x = (indicator.left + (1 + 3 * index) * indicator.density - 0.5f).toInt()
                                        (-1..1).any { dx -> (-1..1).any { dy -> resemblesInk(evidence.getPixel(x + dx, y + dy)) } }
                                    }) return
                            } finally {
                                evidence.recycle()
                            }
                            SystemClock.sleep(150)
                        }
                        error("The native note indicator was not drawn under '$quote'")
                    }
                    if (!cold) {
                        val position = library.books().single { it.id == book.id }.let { it.page to it.sourceOffset }
                        fun openDraft() {
                            // The label is a literal so the same test can run on an older Release without its resource ID.
                            activateNativeTextAction(activity, quote, "Add Note", vertical)
                            waitForAccessibilityNode(quote) { it.isVisibleToUser && it.text?.toString() == quote }
                            val noHighlight = activity.getString(R.string.annotation_no_highlight)
                            waitForAccessibilityNode(noHighlight) { it.isVisibleToUser && it.text?.toString() == noHighlight }
                        }
                        openDraft()
                        changeDraft("Canceled $format note")
                        click(R.string.cancel)
                        check(library.highlightEntries(book.id).isEmpty()) { "$format wrote an annotation on Cancel" }
                        openDraft()
                        changeDraft(draft)
                        val db = library.writableDatabase
                        check(book.id.matches(Regex("[0-9a-f]{64}")))
                        db.execSQL("""
                            CREATE TRIGGER reject_direct_selection_note BEFORE INSERT ON text_highlights
                            WHEN NEW.book_id = '${book.id}' AND NEW.page = ${expected.page}
                                AND NEW.start_offset = ${expected.start} AND NEW.end_offset = ${expected.end}
                            BEGIN SELECT RAISE(ABORT, 'reject direct selected note insert'); END
                        """.trimIndent())
                        try {
                            click(R.string.save)
                            val failure = activity.getString(R.string.annotation_save_failed)
                            waitForAccessibilityNode(failure) { it.isVisibleToUser && it.text?.toString() == failure }
                            check(library.highlightEntries(book.id).isEmpty()) { "$format wrote after a rejected save" }
                            click(R.string.ok)
                            editField(draft)
                        } finally {
                            db.execSQL("DROP TRIGGER reject_direct_selection_note")
                        }
                        activity = recreateAnnotationEditor(activity, draft, R.string.annotation_no_highlight)
                        click(R.string.save)
                        check(library.books().single { it.id == book.id }.let { it.page to it.sourceOffset } == position)
                        if (inline) {
                            tapOriginalNote(draft)
                            click(R.string.annotation_edit_note)
                            editField(draft)
                            changeDraft(savedNote)
                            activity = recreateAnnotationEditor(activity, savedNote, R.string.annotation_no_highlight)
                            click(R.string.save)
                            check(library.books().single { it.id == book.id }.let { it.page to it.sourceOffset } == position)
                        }
                        sendStatus(1, Bundle().apply {
                            putString("stream", "\nANNOTATION DRAFT PASS $format new retry inline=$inline\n")
                        })
                    }
                    val entry = library.highlightEntries(book.id).single()
                    check(entry.segments == listOf(expected) && entry.note == savedNote && library.highlights(book.id).isEmpty()) {
                        "$format changed the note-only source range: $entry"
                    }
                    if (vertical) {
                        val (_, state) = waitForVerticalLeaf(activity, """
                            (() => {
                                if (!document.body?.textContent.includes(${JSONObject.quote(quote)})) return null;
                                const book = document.querySelector('.vertical-book') ?? document.documentElement;
                                return [getComputedStyle(book).writingMode, document.querySelectorAll('[class*="mark-"]').length];
                            })()
                        """.trimIndent())
                        check(state.getString(0) == "vertical-rl" && state.getInt(1) == 0) { "Unexpected vertical paint: $state" }
                    } else waitForReaderView(activity, "$format displayed $quote without annotation paint") { view ->
                        val text = (view as? TextView)?.takeIf { it.isTextSelectable && activity.hasWindowFocus() }?.text as? Spanned
                            ?: return@waitForReaderView null
                        val start = text.indexOf(quote)
                        if (start < 0) return@waitForReaderView null
                        val end = start + quote.length
                        Unit.takeIf { text.getSpans(start, end, android.text.style.BackgroundColorSpan::class.java).isEmpty() &&
                            text.getSpans(start, end, android.text.style.UnderlineSpan::class.java).isEmpty() }
                    }
                    if (inline) {
                        val position = library.books().single { it.id == book.id }.let { it.page to it.sourceOffset }
                        tapOriginalNote(savedNote)
                        sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                        multilingualFolio(activity, 1)
                        verifyNoteIndicator()
                        val actionLabel = activity.getString(R.string.annotation_open_selection_note, quote)
                        val paragraph = waitForAccessibilityNode(quote) { node ->
                            node.isVisibleToUser && node.actionList.any { it.label?.toString() == actionLabel }
                        }
                        val action = paragraph.actionList.single { it.label?.toString() == actionLabel }
                        check(paragraph.performAction(action.id)) { "Could not use the original paragraph's '$actionLabel' action" }
                        waitForAccessibilityNode(savedNote) { it.isVisibleToUser && it.text?.toString() == "$quote\n\n$savedNote" }
                        click(R.string.close)
                        check(library.books().single { it.id == book.id }.let { it.page to it.sourceOffset } == position)
                        sendStatus(1, Bundle().apply {
                            putString("stream", "\nINLINE SELECTION NOTE PASS ${if (cold) "cold" else "live"} $format\n")
                        })
                    }
                    clickMultilingualControl(activity, R.string.reading_tools)
                    clickMultilingualControl(activity, R.string.annotations)
                    waitForAccessibilityNode(savedNote) { it.isVisibleToUser && it.text?.contains(savedNote) == true }
                    click(R.string.close)
                    val exported = ReadingExchange.export(library)
                    check(exported.omitted == 0)
                    val annotations = JSONObject(exported.bytes.decodeToString()).getJSONArray("annotations")
                    val row = (0 until annotations.length()).map(annotations::getJSONObject).single {
                        it.getString("bookId") == book.id
                    }
                    check(row.getString("quotation") == quote && row.getString("highlight") == "none" && row.getString("note") == savedNote)
                    val position = JSONObject(row.getString("position").removePrefix("native-epub:"))
                    check(position.getInt("end") - position.getInt("offset") == quote.length)
                    val plan = ReadingExchange.prepare(exported.bytes.inputStream(), library)
                    check(plan.unmapped == 0)
                    library.applyExchange(plan.changes)
                    check(library.highlightEntries(book.id) == listOf(entry))
                    if (cold && inline) {
                        clickMultilingualControl(activity, R.string.layout)
                        chooseVisibleReaderOption(activity.getString(R.string.reading_layout))
                        chooseVisibleReaderOption(activity.getString(R.string.continuous))
                        waitForReaderView(activity, "$format native continuous reader") { view ->
                            view.takeIf { it is ListView && it.javaClass.simpleName == "ScrollReaderList" }
                        }
                        tapOriginalNote(savedNote)
                        click(R.string.close)
                        val layoutSetting = if (format == "TXT") settings.getString(ReaderDisplaySettings.TXT_LAYOUT_KEY, null)
                            else library.books().single { it.id == book.id }.readingLayoutOverride
                        check(layoutSetting == ReaderLayout.CONTINUOUS.name) { "$format stored continuous layout as $layoutSetting" }
                        check(library.highlightEntries(book.id) == listOf(entry))
                        sendStatus(1, Bundle().apply {
                            putString("stream", "\nINLINE SELECTION NOTE PASS continuous $format\n")
                        })
                    }
                    val phase = if (cold) "cold" else "live"
                    sendStatus(1, Bundle().apply {
                        putString("stream", "\nDIRECT SELECTION NOTE PASS $phase $format ${expected.page}:${expected.start}..${expected.end} $position\n")
                    })
                } finally {
                    runOnMainSync { activity.finish() }
                    waitForIdleSync()
                }
            }
        }
        val verification = if (inline) "inline horizontal TXT and EPUB notes, measured and continuous placement" else
            "direct TXT, horizontal EPUB and vertical EPUB notes without paint, cancel, draft retry, exact export and cold reopen"
        return "PASS: $verification\nDIRECT SELECTION NOTE PID ${android.os.Process.myPid()}"
    }

    private fun committedVerticalReader(activity: Activity, path: String): android.webkit.WebView =
        waitForReaderView(activity, "committed $path vertical reader", attempts = 200) {
            val web = it as? android.webkit.WebView ?: return@waitForReaderView null
            if (!activity.hasWindowFocus() || !web.url.orEmpty().contains(path)) return@waitForReaderView null
            val ready = web.javaClass.getDeclaredMethod("getReadyForPageTurn").apply { isAccessible = true }
            web.takeIf { ready.invoke(it) == true }
        }

    private fun manualColumnView(
        activity: Activity, writing: EpubWriting, includesSecondChapter: Boolean, restored: Int? = null
    ): android.webkit.WebView {
        val script = """
            (() => {
                const columns = document.querySelector('.vertical-scroll');
                const book = document.querySelector('.vertical-book');
                if (!columns || columns.scrollWidth <= columns.clientWidth || !book ||
                    getComputedStyle(book).writingMode !== '${writing.css}' ||
                    !book.textContent.includes('日本語の読み始め。') ||
                    book.textContent.includes('第二章の最初の行。') !== $includesSecondChapter) return null;
                const target = $restored;
                if (target !== null) {
                    const anchor = document.getElementById('$VERTICAL_READING_ANCHOR');
                    if (!anchor || Number(anchor.dataset.source) !== target) return null;
                    const rect = anchor.getBoundingClientRect();
                    if (rect.right <= 0 || rect.left >= innerWidth) return null;
                }
                return [columns.scrollLeft];
            })()
        """.trimIndent()
        repeat(50) {
            val web = committedVerticalReader(activity, "/vertical-scroll/")
            if (evaluateNoteJavascript(web, script, timeoutSeconds = 8) != "null") return web
            SystemClock.sleep(100)
        }
        error("Missing $writing columns or anchor $restored, joined chapters=$includesSecondChapter")
    }

    private fun verifyManualMixedColumns() {
        val mixed = uniqueEpubFixture("multilingual/ja-vertical.epub") { name, bytes ->
            when (name) {
                "EPUB/layout.css" -> bytes.decodeToString().replace("vertical-rl", "vertical-lr").encodeToByteArray()
                "EPUB/chapter-2.xhtml" -> bytes.decodeToString().replace("<body>",
                    "<body style=\"writing-mode:horizontal-tb\">").encodeToByteArray()
                else -> bytes
            }
        }
        withResumedTestBook("Mixed columns.epub", mixed, "OFF", prepare = { library, book ->
            library.setReadingLayout(book.id, ReaderLayout.CONTINUOUS)
        }) { activity ->
            val web = manualColumnView(activity, EpubWriting.LEFT, includesSecondChapter = false)
            swipeMixedPage(activity, rightward = false, vertical = true)
            val (scrolled, _) = waitForVerticalLeaf(activity,
                "document.querySelector('.vertical-scroll').scrollLeft > 1 ? [true] : null")
            check(scrolled === web)
            clickMultilingualControl(activity, R.string.next_chapter)
            waitForReaderView(activity, "only the horizontal chapter in the scrolling list") { view ->
                val list = view as? ListView ?: return@waitForReaderView null
                val first = list.getChildAt(0) as? ReaderTextBlock ?: return@waitForReaderView null
                list.takeIf { list.firstVisiblePosition == 0 && (list.adapter.getItem(0) as Int) > 0 &&
                    first.text.contains("第二章の最初の行。") }
            }
            clickMultilingualControl(activity, R.string.previous_chapter)
            manualColumnView(activity, EpubWriting.LEFT, includesSecondChapter = false)
        }
    }

    private fun verifyVerticalFinish(): String {
        val results = mutableListOf<String>()
        for (flow in listOf("manual", "scrolled-continuous", "scrolled-doc")) {
            val rtl = flow != "scrolled-continuous"
            val reread = flow == "scrolled-continuous"
            val finishLabel = if (reread) R.string.finished_reread else R.string.mark_finished
            val finalText = when (flow) {
                "manual" -> "<p>終章。</p>"
                // Many short columns fit in one source block but not one viewport.
                "scrolled-continuous" -> (1..135).joinToString("") { "<p>灯台$it</p>" }
                // The short final block never reaches the leading edge of a full viewport.
                else -> "<p>${"港".repeat(2610)}</p><p>終章。</p>"
            }
            val fixture = uniqueEpubFixture("multilingual/ja-vertical.epub") { name, bytes ->
                val text = bytes.decodeToString()
                when (name) {
                    "EPUB/package.opf" -> if (flow == "manual") bytes else text.replace("</metadata>",
                        "<meta property=\"rendition:flow\">$flow</meta></metadata>").encodeToByteArray()
                    "EPUB/chapter-2.xhtml" -> (text.substringBefore("</h1>") + "</h1>$finalText</body></html>").encodeToByteArray()
                    "EPUB/layout.css" -> if (rtl) bytes else text.replace("vertical-rl", "vertical-lr").encodeToByteArray()
                    else -> bytes
                }
            }
            lateinit var library: Library
            lateinit var id: String
            withResumedTestBook("$flow columns.epub", fixture, "OFF", prepare = { store, book ->
                library = store
                id = book.id
                store.setReadingLayout(id, if (flow == "manual") ReaderLayout.CONTINUOUS else ReaderLayout.AUTO)
                if (reread) {
                    store.markFinished(id)
                    check(store.startReread(id))
                }
            }) { original ->
                var activity = original
                fun stored() = library.books().single { it.id == id }
                fun position() = stored().let { it.page to it.sourceOffset }
                val last = (NativeDocument.open(library.file(stored()), stored()) as Epub).use { epub ->
                    check(epub.hasAuthoredReadingFlow == (flow != "manual"))
                    if (flow == "scrolled-continuous") check(epub.readingChapter(epub.pageCount - 1).count() == 1)
                    epub.pageCount - 1
                }
                fun web() = committedVerticalReader(activity, "/vertical-scroll/")
                fun geometry(view: android.webkit.WebView): JSONArray = JSONArray(evaluateNoteJavascript(view, """
                    (() => {
                        const host = document.querySelector('.vertical-scroll');
                        const max = host.scrollWidth - host.clientWidth;
                        return [max, ${if (rtl) "host.scrollLeft" else "max - host.scrollLeft"},
                            getComputedStyle(document.querySelector('.vertical-book')).writingMode];
                    })()
                """.trimIndent(), timeoutSeconds = 8))
                fun control(label: Int, enabled: Boolean) {
                    val title = activity.getString(label)
                    waitForReaderView(activity, "$flow control $title enabled=$enabled at ${position()}") { v ->
                        v.takeIf { v.isClickable && v.isEnabled == enabled &&
                            ((v as? TextView)?.text?.toString() == title || v.contentDescription?.toString() == title) }
                    }
                }
                fun reachEnd(view: android.webkit.WebView) {
                    val start = geometry(view)
                    check(start.getString(2) == if (rtl) "vertical-rl" else "vertical-lr")
                    check(start.getDouble(1) > 1) { "$flow must start before the last column: $start" }
                    repeat(32) {
                        swipeMixedPage(activity, rightward = rtl, vertical = true)
                        SystemClock.sleep(450)
                        if (geometry(view).getDouble(1) <= 1) {
                            SystemClock.sleep(400)
                            check(web() === view)
                            return
                        }
                    }
                    error("$flow did not reach the end: ${geometry(view)}")
                }
                try {
                    val opening = web()
                    control(R.string.next_chapter, true)
                    if (flow == "scrolled-doc") {
                        reachEnd(opening)
                        control(R.string.next_chapter, true)
                    }
                    if (flow != "manual") {
                        clickMultilingualControl(activity, R.string.next_chapter)
                        web()
                        control(R.string.previous_chapter, true)
                        control(R.string.next_chapter, false)
                        if (flow == "scrolled-continuous") {
                            check(stored().page == last)
                            val before = position()
                            activity = rotateReader(activity,
                                activity.resources.configuration.orientation != Configuration.ORIENTATION_LANDSCAPE)
                            web()
                            check(position() == before)
                            control(R.string.next_chapter, false)
                        }
                    }
                    val columns = web()
                    reachEnd(columns)
                    val first = position()
                    if (flow != "scrolled-continuous") check(first.first < last && first.second != null) {
                        "Expected the leading column before the final source block $last, got $first"
                    }
                    control(finishLabel, true)
                    swipeMixedPage(activity, rightward = !rtl, vertical = true)
                    SystemClock.sleep(650)
                    check(geometry(columns).getDouble(1) > 1)
                    control(R.string.next_chapter, flow == "manual" || stored().page < last && flow == "scrolled-continuous")
                    check(stored().eligibleForResume && stored().isRereading == reread)
                    reachEnd(columns)
                    control(finishLabel, true)
                    val anchor = position()
                    clickMultilingualControl(activity, finishLabel)
                    control(R.string.finished, false)
                    check(stored().finished != null && !stored().eligibleForResume && position() == anchor)
                    check(stored().completedRereads == if (reread) 1 else 0)
                    check(web() === columns && geometry(columns).getDouble(1) <= 1)
                    results += "$flow ${if (rtl) "vertical-rl" else "vertical-lr"} anchor=$anchor last=$last rereads=${stored().completedRereads}"
                } finally {
                    if (activity !== original) {
                        runOnMainSync { activity.finish() }
                        waitForIdleSync()
                    }
                }
            }
        }
        return "PASS: vertical EPUB finish " + results.joinToString("; ")
    }

    private fun verifyVerticalInlineNote(
        cold: Boolean, verifyAccessibility: Boolean = false, authoredScroll: Boolean = false
    ): String {
        val lead = "読書注記冒頭"
        val link = "原書リンク"
        val quote = "$lead $link 読み続き"
        val draft = "Vertical source note"
        val revised = "Vertical source note edited from the original text"
        val fixtureKey = if (authoredScroll) "authored_scroll" else "book"
        val ids = targetContext.getSharedPreferences("vertical_inline_note_qa", Context.MODE_PRIVATE)
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val layout = if (authoredScroll) ReaderLayout.AUTO else ReaderLayout.SINGLE
        check(settings.edit().putBoolean(ShelfDisplaySettings.RESUME_KEY, true)
            .putString(ReaderDisplaySettings.EPUB_LAYOUT_KEY, layout.name).commit())
        if (!cold && !authoredScroll) verifyManualMixedColumns()
        Library(targetContext).use { library ->
            val book = if (cold) library.books().single { it.id == ids.getString(fixtureKey, null) } else {
                val epub = uniqueEpubFixture("multilingual/ja-vertical.epub") { name, bytes ->
                    when {
                        name == "EPUB/chapter-1.xhtml" -> bytes.decodeToString().replaceFirst("</h1>",
                            "</h1><p>$lead <a href=\"chapter-2.xhtml#opening\">$link</a> 読み続き</p>").encodeToByteArray()
                        authoredScroll && name == "EPUB/package.opf" -> bytes.decodeToString().replaceFirst(
                            "</metadata>", "<meta property=\"rendition:flow\">scrolled-continuous</meta></metadata>").encodeToByteArray()
                        authoredScroll && name == "EPUB/chapter-2.xhtml" -> bytes.decodeToString().replaceFirst(
                            "</h1>", "</h1><p><a href=\"chapter-1.xhtml#opening\">第二章の着地点</a></p>").encodeToByteArray()
                        else -> bytes
                    }
                }
                val title = if (authoredScroll) "Vertical Authored Scroll Note QA.epub" else "Vertical Inline Note QA.epub"
                library.importBook(title, epub.inputStream()).also {
                    check(ids.edit().putString(fixtureKey, it.id).commit())
                }
            }
            val expected = (NativeDocument.open(library.file(book), book) as Epub).use { doc ->
                val page = (0 until doc.pageCount).single { doc.text(it).contains(quote) }
                check(doc.writing(page) == EpubWriting.RIGHT)
                if (authoredScroll) {
                    check(book.readingLayoutOverride == null && doc.hasAuthoredReadingFlow)
                    check(doc.readingFlow(page) == EpubReadingFlow.SCROLLED_CONTINUOUS)
                    val run = doc.scrollRun(page, doc::readingFlow)
                    check(doc.readingChapter(run.last) != doc.readingChapter(page))
                }
                val start = doc.text(page).indexOf(quote)
                TextHighlight(page, start, start + quote.length, quote, noteOnly = true)
            }
            if (!cold) library.saveTextSelectionNote(book.id, listOf(expected), draft, null)
            val automation = uiAutomation
            val accessInfo = automation.serviceInfo
            val accessFlags = accessInfo.flags
            if (verifyAccessibility) {
                // The preceding process scrolled across a canonical block and into chapter two.
                check(book.readingLayoutOverride == ReaderLayout.CONTINUOUS.name)
                val source = (NativeDocument.open(library.file(book), book) as Epub).use { doc ->
                    check(book.page > doc.readingChapter(0).last && book.sourceOffset != null)
                    checkNotNull(doc.screenText?.offset(book.page, book.sourceOffset))
                }
                val resumed = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                try {
                    manualColumnView(resumed, EpubWriting.RIGHT, includesSecondChapter = true, restored = source)
                } finally {
                    runOnMainSync { resumed.finish() }
                    waitForIdleSync()
                }
                library.setReadingLayout(book.id, ReaderLayout.SINGLE)
                accessInfo.flags = accessFlags or android.accessibilityservice.AccessibilityServiceInfo.FLAG_REQUEST_TOUCH_EXPLORATION_MODE
                automation.serviceInfo = accessInfo
            }
            library.setPosition(book.id, expected.page, 0, reopened = true)
            val activity = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            try {
                fun sourcePosition() = library.books().single { it.id == book.id }.let { it.page to it.sourceOffset }
                fun click(resource: Int) = clickAccessibilityNode(activity.getString(resource))
                val initialPath = if (authoredScroll) "/vertical-scroll/" else "/vertical-screen/"
                var presentationPath = initialPath
                var columnScroll = 0.0
                fun sourceLink(marker: String, path: String, note: Boolean): PointF {
                    val label = activity.getString(R.string.annotation_open_selection_note, quote)
                    val script = """
                        (() => {
                            const page = document.querySelector('.vertical-book') ?? document.documentElement;
                            if (!location.pathname.startsWith(${JSONObject.quote(presentationPath)}) || !document.body ||
                                    getComputedStyle(page).writingMode !== 'vertical-rl') return null;
                            const scrollHost = document.querySelector('.vertical-scroll');
                            if (location.pathname.startsWith('/vertical-scroll/') &&
                                    (!scrollHost || scrollHost.scrollWidth <= scrollHost.clientWidth)) return null;
                            const anchor = Array.from(document.links).find(a =>
                                a.href.includes(${JSONObject.quote(path)}) && a.textContent.includes(${JSONObject.quote(marker)}));
                            if (!anchor) return null;
                            if ($note && (anchor.getAttribute('aria-label') !== ${JSONObject.quote(label)} ||
                                    getComputedStyle(anchor).textDecorationStyle !== 'dotted')) return null;
                            const viewport = window.visualViewport ||
                                {offsetLeft: 0, offsetTop: 0, width: innerWidth, height: innerHeight};
                            const left = viewport.offsetLeft, top = viewport.offsetTop;
                            const right = left + viewport.width, bottom = top + viewport.height;
                            for (const text of anchor.querySelectorAll('[data-source]')) {
                                for (const r of text.getClientRects()) {
                                    if (!r.width || !r.height || r.right <= left || r.bottom <= top ||
                                            r.left >= right || r.top >= bottom) continue;
                                    const x = (Math.max(left, r.left) + Math.min(right, r.right)) / 2;
                                    const y = (Math.max(top, r.top) + Math.min(bottom, r.bottom)) / 2;
                                    if (document.elementFromPoint(x, y)?.closest('a') === anchor) {
                                        return [(x - left) / viewport.width, (y - top) / viewport.height, scrollHost?.scrollLeft ?? 0];
                                    }
                                }
                            }
                            return null;
                        })()
                    """.trimIndent()
                    repeat(50) {
                        val view = committedVerticalReader(activity, presentationPath)
                        val result = evaluateNoteJavascript(view, script)
                        if (result != "null") {
                            val geometry = JSONArray(result)
                            val origin = IntArray(2)
                            val clip = Rect()
                            var point: PointF? = null
                            runOnMainSync {
                                val decor = activity.window.decorView
                                val screen = IntArray(2).also(decor::getLocationOnScreen)
                                val window = IntArray(2).also(decor::getLocationInWindow)
                                if (view.getGlobalVisibleRect(clip)) {
                                    clip.offset(screen[0] - window[0], screen[1] - window[1])
                                    view.getLocationOnScreen(origin)
                                    val x = origin[0] + view.width * geometry.getDouble(0)
                                    val y = origin[1] + view.height * geometry.getDouble(1)
                                    if (clip.intersect(screen[0], screen[1], screen[0] + decor.width, screen[1] + decor.height) &&
                                        clip.contains(x.toInt(), y.toInt())) point = PointF(x.toFloat(), y.toFloat())
                                }
                            }
                            point?.let {
                                columnScroll = geometry.getDouble(2)
                                return it
                            }
                        }
                        SystemClock.sleep(100)
                    }
                    error("Vertical '$marker' was not available for a screen touch in $presentationPath")
                }
                fun openOriginal(note: String): PointF {
                    val hit = sourceLink(lead, "/vertical-note/", note = true)
                    tapReaderScreenPoint(hit.x.toInt(), hit.y.toInt())
                    waitForAccessibilityNode(note) { it.isVisibleToUser && it.text?.toString() == "$quote\n\n$note" }
                    return hit
                }
                if (authoredScroll) sourceLink(lead, "/vertical-note/", note = true)
                else multilingualFolio(activity, 1)
                val start = sourcePosition()
                if (verifyAccessibility) sourceLink(lead, "/vertical-note/", note = true)
                if (verifyAccessibility) {
                    val accessibility = activity.getSystemService(android.view.accessibility.AccessibilityManager::class.java)
                    waitForReaderView(activity, "vertical reader with touch exploration") {
                        it.takeIf { accessibility?.isTouchExplorationEnabled == true }
                    }
                    val label = activity.getString(R.string.annotation_open_selection_note, quote)
                    fun namedLink(root: AccessibilityNodeInfo?): AccessibilityNodeInfo? {
                        if (root == null || !root.isVisibleToUser) return null
                        if (root.isClickable && (root.text?.toString() == label || root.contentDescription?.toString() == label)) {
                            return root
                        }
                        for (index in 0 until root.childCount) {
                            namedLink(root.getChild(index))?.let { return it }
                        }
                        return null
                    }
                    var noteAction: AccessibilityNodeInfo? = null
                    repeat(60) {
                        if (noteAction == null) {
                            noteAction = namedLink(uiAutomation.rootInActiveWindow)
                            if (noteAction == null) SystemClock.sleep(100)
                        }
                    }
                    val action = checkNotNull(noteAction) {
                        var nodes = 0
                        fun outline(root: AccessibilityNodeInfo?, depth: Int = 0): String {
                            if (root == null || !root.isVisibleToUser || depth >= 12 || ++nodes > 100) return ""
                            return "${"  ".repeat(depth)}${root.className} ${root.text} ${root.contentDescription} ${root.isClickable}\n" +
                                (0 until root.childCount).joinToString("") { outline(root.getChild(it), depth + 1) }
                        }
                        "WebView note link missing from the Android accessibility tree:\n${outline(uiAutomation.rootInActiveWindow)}"
                    }
                    check(action.isAccessibilityFocused || action.performAction(AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS))
                    check(action.performAction(AccessibilityNodeInfo.ACTION_CLICK))
                    waitForAccessibilityNode(revised) { it.isVisibleToUser && it.text?.toString() == "$quote\n\n$revised" }
                    click(R.string.close)
                    check(sourcePosition() == start)
                    return "VERTICAL INLINE NOTE PASS accessibility"
                }
                val hit = openOriginal(if (cold) revised else draft)
                val originalColumnScroll = columnScroll
                if (cold) {
                    sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                } else {
                    click(R.string.annotation_edit_note)
                    val editor = waitForAccessibilityNode(draft) { it.isEditable && it.text?.toString() == draft }
                    check(editor.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                        putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, revised)
                    }))
                    click(R.string.save)
                    openOriginal(revised)
                    click(R.string.close)
                }
                check(sourcePosition() == start)
                check(sourceLink(lead, "/vertical-note/", note = true) == hit) { "Opening the note moved the original vertical source" }
                val authored = sourceLink(link, "/vertical-link/", note = false)
                tapReaderScreenPoint(authored.x.toInt(), authored.y.toInt())
                if (authoredScroll) sourceLink("第二章の着地点", "/vertical-link/", note = false)
                else multilingualVertical(activity, "第二章の最初の行。")
                check(sourcePosition().first != expected.page) { "The note consumed the authored EPUB link" }
                clickMultilingualControl(activity, R.string.return_to_origin)
                if (!authoredScroll) multilingualFolio(activity, 1)
                val returned = sourceLink(lead, "/vertical-note/", note = true)
                check(sourcePosition() == start) { "Returning from the EPUB link moved the source from $start to ${sourcePosition()}" }
                check(returned == hit) {
                    "Returning from the EPUB link moved the note from $hit to $returned " +
                        "(column scroll $originalColumnScroll to $columnScroll)"
                }
                val saved = library.highlightEntries(book.id).single()
                check(saved.segments == listOf(expected) && saved.note == revised && library.highlights(book.id).isEmpty())
                val output = ReadingExchange.export(library)
                val rows = JSONObject(output.bytes.decodeToString()).getJSONArray("annotations")
                val row = (0 until rows.length()).map(rows::getJSONObject).single { it.getString("bookId") == book.id }
                check(output.omitted == 0 && row.getString("quotation") == quote && row.getString("highlight") == "none" &&
                    row.getString("note") == revised)
                val anchor = JSONObject(row.getString("position").removePrefix("native-epub:"))
                check(anchor.getInt("end") - anchor.getInt("offset") == quote.length)
                val phase = if (cold) "cold" else "live"
                if (cold && !authoredScroll) {
                    clickMultilingualControl(activity, R.string.reading_tools)
                    clickMultilingualControl(activity, R.string.layout)
                    chooseVisibleReaderOption(activity.getString(R.string.reading_layout))
                    chooseVisibleReaderOption(activity.getString(R.string.continuous))
                    presentationPath = "/vertical-scroll/"
                    openOriginal(revised)
                    click(R.string.close)
                    check(library.books().single { it.id == book.id }.readingLayoutOverride == ReaderLayout.CONTINUOUS.name)
                    check(library.highlightEntries(book.id) == listOf(saved))
                    val firstChapter = (NativeDocument.open(library.file(book), book) as Epub).use { doc ->
                        check(!doc.hasAuthoredReadingFlow)
                        doc.readingChapter(0).also { check(it.last > 0) }
                    }
                    val web = manualColumnView(activity, EpubWriting.RIGHT, includesSecondChapter = true)
                    var swipes = 0
                    while (sourcePosition().first in firstChapter && swipes < 24) {
                        swipeMixedPage(activity, rightward = true, vertical = true)
                        SystemClock.sleep(650)
                        swipes++
                    }
                    check(sourcePosition().first > firstChapter.last && swipes > 0) {
                        "Horizontal swipes did not cross $firstChapter in a single continuous view: ${sourcePosition()}"
                    }
                    check(manualColumnView(activity, EpubWriting.RIGHT, includesSecondChapter = true) === web)
                    sendStatus(1, Bundle().apply { putString("stream",
                        "\nVERTICAL INLINE NOTE PASS continuous, mixed columns and $swipes swipes to ${sourcePosition()}\n") })
                }
                return "VERTICAL INLINE NOTE PASS $phase ${expected.page}:${expected.start}..${expected.end} $anchor path=$initialPath\n" +
                    "VERTICAL INLINE NOTE PID ${android.os.Process.myPid()}"
            } finally {
                if (verifyAccessibility) {
                    accessInfo.flags = accessFlags
                    automation.serviceInfo = accessInfo
                }
                runOnMainSync { activity.finish() }
                waitForIdleSync()
            }
        }
    }

    private fun verifySelectedTextNote(): String {
        val importedQuote = "PortableSelectedNote"
        val retainedQuote = "KeepNoteAndClearPaint"
        val discardQuote = "PaintOnlySelection"
        val importedNote = "Imported selected text note"
        val retainedNote = "Keep this exact selected note"
        val terms = listOf(importedQuote, retainedQuote, discardQuote)
        val txt = ("Selected text note fixture.\n" + terms.joinToString(" / ") + "\n\n" + "éZ".repeat(2400))
            .toByteArray(TextEncoding.WINDOWS1252.charset)
        val epub = uniqueEpubFixture("multilingual/en.epub") { name, bytes ->
            if (name == "EPUB/chapter-1.xhtml") bytes.decodeToString()
                .replaceFirst("</h1>", "</h1><p>${terms.joinToString(" · ")}</p>").encodeToByteArray() else bytes
        }
        for ((format, bytes) in listOf("TXT" to txt, "EPUB" to epub)) {
            lateinit var book: Book
            withResumedTestBook("Selected Text Note QA.${format.lowercase()}", bytes, "OFF", ReaderLayout.SINGLE,
                prepare = { library, opened ->
                    book = opened
                    if (format == "TXT") library.setTextEncoding(book.id, TextEncoding.WINDOWS1252.name, 0, 0)
                    val wire = JSONObject(ReadingExchange.export(library).bytes.decodeToString())
                    val books = wire.getJSONArray("books")
                    wire.put("books", JSONArray().put((0 until books.length()).map(books::getJSONObject)
                        .single { it.getString("id") == book.id }))
                    wire.put("readingPositions", JSONArray()).put("nativeEpubPositions", JSONArray())
                    val rows = JSONArray()
                    fun add(quote: String, position: String, highlight: String, note: String) {
                        rows.put(JSONObject().put("id", rows.length() + 1).put("bookId", book.id)
                            .put("position", position).put("quotation", quote).put("highlight", highlight)
                            .put("note", note).put("updatedAt", 0))
                    }
                    NativeDocument.open(library.file(book),
                        encodingOverride = if (format == "TXT") TextEncoding.WINDOWS1252 else TextEncoding.AUTOMATIC).use { doc ->
                        fun txtPosition(start: Int, end: Int) = JSONObject().put("encoding", "windows-1252")
                            .put("chapter", JSONObject.NULL).put("offset", start).put("lineFraction", 0).put("end", end).toString()
                        for ((index, quote) in terms.withIndex()) {
                            val position = if (doc is Epub) {
                                val (chapter, offset) = checkNotNull(doc.highlightExchangeLocation(doc.resolveHighlight(0, quote), quote))
                                "native-epub:" + JSONObject().put("chapter", chapter).put("offset", offset)
                                    .put("lineFraction", 0).put("end", offset + quote.length)
                            } else {
                                val offset = checkNotNull(doc.plainTextSource).indexOf(quote)
                                check(offset >= 0)
                                txtPosition(offset, offset + quote.length)
                            }
                            when (index) {
                                0 -> add(quote, position, "none", importedNote)
                                1 -> add(quote, position, "lavender", retainedNote)
                                else -> add(quote, position, "amber", "")
                            }
                        }
                        if (format == "TXT") {
                            val boundary = checkNotNull(doc.sourceOffset(1))
                            val source = checkNotNull(doc.plainTextSource)
                            val begin = (boundary - 5 downTo boundary - 6).first { source[it] == 'é' }
                            val end = (boundary + 5..boundary + 6).first { source[it] == 'é' }
                            add(source.substring(begin, end), txtPosition(begin, end), "none", "Grouped note without paint")
                        }
                    }
                    check(library.highlightEntries(book.id).isEmpty())
                    repeat(2) {
                        val plan = ReadingExchange.prepare(wire.put("annotations", rows).toString().byteInputStream(), library)
                        check(plan.matched == 1 && plan.unmapped == 0) {
                            "$format exact selection note import mapped ${plan.matched} books and skipped ${plan.unmapped} annotations"
                        }
                        library.applyExchange(plan.changes)
                    }
                    val originals = library.highlightEntries(book.id)
                    check(originals.size == rows.length())
                    check(originals.single { it.quote == importedQuote }.let { it.noteOnly && it.note == importedNote })
                    val conflict = JSONObject(rows.getJSONObject(0).toString()).put("highlight", "mint").put("note", "Conflicting note")
                    val plan = ReadingExchange.prepare(wire.put("annotations", JSONArray().put(conflict))
                        .toString().byteInputStream(), library)
                    check(plan.unmapped == 0)
                    library.applyExchange(plan.changes)
                    check(library.highlightEntries(book.id) == originals)
                    if (format == "TXT") {
                        val group = originals.single { it.note == "Grouped note without paint" }
                        check(group.segments.size == 2 && group.segments.all(TextHighlight::noteOnly))
                        for (segment in group.segments) {
                            val anchor = library.textNoteAnchors(book.id, segment.page).single {
                                it.groupId == group.groupId && it.mark == segment
                            }
                            check(library.textNote(book.id, anchor) == group)
                        }
                        NativeDocument.open(library.file(book), encodingOverride = TextEncoding.WINDOWS1252).use { old ->
                            NativeDocument.open(library.file(book), encodingOverride = TextEncoding.GB18030).use { replacement ->
                                library.remapTextEncoding(book.id, TextEncoding.GB18030.name, old, replacement, 0, 0)
                                val moved = library.highlightEntries(book.id).single { it.note == group.note }
                                check(moved.segments.all(TextHighlight::noteOnly) && moved.quote != group.quote)
                                library.remapTextEncoding(book.id, TextEncoding.WINDOWS1252.name, replacement, old, 0, 0)
                            }
                        }
                        check(library.highlightEntries(book.id) == originals)
                    }
                }) { activity ->
                Library(targetContext).use { library ->
                    fun click(resource: Int) = clickAccessibilityNode(activity.getString(resource))
                    fun openAnnotation(summary: String) {
                        var row: AccessibilityNodeInfo? = waitForAccessibilityNode(summary) {
                            it.isVisibleToUser && it.text?.contains(summary) == true
                        }
                        while (row != null && !row.isClickable) row = row.parent
                        check(row?.performAction(AccessibilityNodeInfo.ACTION_CLICK) == true)
                    }
                    fun isPainted(text: Spanned, quote: String): Boolean {
                        val start = text.indexOf(quote)
                        val end = start + quote.length
                        return text.getSpans(start, end, BackgroundColorSpan::class.java).isNotEmpty() ||
                            text.getSpans(start, end, UnderlineSpan::class.java).isNotEmpty()
                    }
                    fun expectPaint(retained: Boolean, discard: Boolean, importedPaint: Boolean = false) {
                        waitForReaderView(activity, "$format selection paint retained=$retained discard=$discard imported=$importedPaint") { view ->
                            val text = (view as? TextView)?.takeIf { it.isTextSelectable && activity.hasWindowFocus() }?.text as? Spanned
                                ?: return@waitForReaderView null
                            Unit.takeIf { terms.all { it in text } && isPainted(text, importedQuote) == importedPaint &&
                                isPainted(text, retainedQuote) == retained && isPainted(text, discardQuote) == discard }
                        }
                    }
                    val imported = library.highlightEntries(book.id).single { it.quote == importedQuote }
                    val original = library.highlightEntries(book.id).single { it.quote == retainedQuote }
                    val begin = library.books().single { it.id == book.id }.let { it.page to it.sourceOffset }
                    expectPaint(retained = true, discard = true)
                    clickMultilingualControl(activity, R.string.reading_tools)
                    clickMultilingualControl(activity, R.string.annotations)
                    openAnnotation(retainedNote)
                    click(R.string.annotation_clear_highlight)
                    val cleared = library.highlightEntries(book.id).single { it.quote == retainedQuote }
                    check(cleared.note == original.note && cleared.groupId == original.groupId &&
                        cleared.segments.matchesTextRanges(original.segments) && cleared.segments.all(TextHighlight::noteOnly))
                    click(R.string.close)
                    expectPaint(retained = false, discard = true)
                    clickMultilingualControl(activity, R.string.annotations)
                    openAnnotation(retainedNote)
                    click(R.string.annotation_edit_note)
                    val noHighlight = activity.getString(R.string.annotation_no_highlight)
                    waitForAccessibilityNode(noHighlight) { it.isVisibleToUser && it.text?.toString() == noHighlight }
                    click(R.string.save)
                    check(library.highlightEntries(book.id).single { it.quote == retainedQuote } == cleared)
                    openAnnotation(retainedNote)
                    click(R.string.annotation_edit_note)
                    val spinner = waitForAccessibilityNode(activity.getString(R.string.annotation_style)) {
                        it.isVisibleToUser && it.className == "android.widget.Spinner"
                    }
                    check(spinner.performAction(AccessibilityNodeInfo.ACTION_CLICK))
                    chooseVisibleReaderOption(activity.getString(PdfMarkStyle.MINT.titleResource))
                    click(R.string.save)
                    val reapplied = library.highlightEntries(book.id).single { it.quote == retainedQuote }
                    check(reapplied.note == original.note && reapplied.groupId == original.groupId &&
                        reapplied.segments.matchesTextRanges(original.segments) && reapplied.segments.all { !it.noteOnly && it.style == PdfMarkStyle.MINT })
                    openAnnotation(discardQuote)
                    click(R.string.annotation_clear_highlight)
                    check(library.highlightEntries(book.id).none { it.quote == discardQuote })
                    click(R.string.close)
                    expectPaint(retained = true, discard = false)
                    activateNativeTextAction(activity, retainedQuote, R.string.highlight_selection)
                    check(library.highlightEntries(book.id).single { it.quote == retainedQuote } == reapplied) {
                        "Quick Highlight replaced the existing custom paint"
                    }
                    activateNativeTextAction(activity, importedQuote, R.string.highlight_selection)
                    val quick = library.highlightEntries(book.id).single { it.quote == importedQuote }
                    check(quick.note == imported.note && quick.groupId == imported.groupId &&
                        quick.segments.matchesTextRanges(imported.segments) &&
                        quick.segments.all { !it.noteOnly && it.style == PdfMarkStyle.AMBER }) {
                        "Quick Highlight did not restore default Amber on the existing selection note"
                    }
                    expectPaint(retained = true, discard = false, importedPaint = true)
                    clickMultilingualControl(activity, R.string.annotations)
                    openAnnotation(importedNote)
                    click(R.string.annotation_clear_highlight)
                    click(R.string.close)
                    expectPaint(retained = true, discard = false)
                    check(library.books().single { it.id == book.id }.let { it.page to it.sourceOffset } == begin)
                    clickMultilingualControl(activity, R.string.next_page)
                    multilingualFolio(activity, 2)
                    clickMultilingualControl(activity, R.string.annotations)
                    openAnnotation(importedNote)
                    click(R.string.annotation_jump)
                    waitForReaderView(activity, "$format exact selection note location") {
                        it.takeIf { activity.hasWindowFocus() && library.books().single { it.id == book.id }.let { saved ->
                            saved.page == imported.start.page && saved.sourceOffset == imported.start.start
                        } }
                    }
                    if (format == "TXT") {
                        val group = library.highlightEntries(book.id).single { it.note == "Grouped note without paint" }
                        library.saveTextSelection(book.id, group.segments)
                        val repainted = library.highlightEntries(book.id).single { it.note == group.note }
                        check(repainted.groupId == group.groupId && repainted.segments.matchesTextRanges(group.segments) &&
                            repainted.segments.all { !it.noteOnly && it.style == PdfMarkStyle.AMBER })
                        library.clearTextHighlight(book.id, repainted)
                        check(library.highlightEntries(book.id).single { it.note == group.note } == group)
                    }
                    val output = ReadingExchange.export(library)
                    val exported = JSONObject(output.bytes.decodeToString()).getJSONArray("annotations")
                    val saved = (0 until exported.length()).map(exported::getJSONObject).filter { it.getString("bookId") == book.id }
                    check(saved.size == if (format == "TXT") 3 else 2)
                    check(saved.single { it.getString("quotation") == importedQuote }.let {
                        it.getString("highlight") == "none" && it.getString("note") == importedNote
                    })
                    check(saved.single { it.getString("quotation") == retainedQuote }.let {
                        it.getString("highlight") == "mint" && it.getString("note") == retainedNote
                    })
                    if (format == "TXT") {
                        val grouped = library.highlightEntries(book.id).single { it.note == "Grouped note without paint" }
                        check(saved.single { it.getString("quotation") == grouped.quote }.let {
                            it.getString("highlight") == "none" && it.getString("note") == grouped.note
                        })
                    }
                    val roundTrip = ReadingExchange.prepare(output.bytes.inputStream(), library)
                    check(roundTrip.unmapped == 0)
                    val before = library.highlightEntries(book.id)
                    library.applyExchange(roundTrip.changes)
                    check(library.highlightEntries(book.id) == before && library.file(book).readBytes().contentEquals(bytes))
                }
            }
            sendStatus(1, Bundle().apply { putString("stream", "\nSELECTED TEXT NOTE PASS $format\n") })
        }
        return "PASS: exact Windows v1 selected-text notes without paint in TXT and EPUB, native clear/reapply, " +
            "quick Highlight and grouped TXT encoding remap, repeat local-wins import, exact source jump and one-record re-export"
    }

    private data class ReflowableStyleFixture(val key: String, val quotes: List<String>, val asset: String? = null) {
        val vertical: Boolean get() = key == "vertical"
        fun expectedStyles(): Map<String, PdfMarkStyle> = quotes.zip(PdfMarkStyle.entries).toMap()
    }

    private fun verifyReflowableAnnotationStyles(cold: Boolean): String {
        val english = listOf("AmberLedger", "MintLedger", "LavenderLedger", "UnderlinedLedger")
        val fixtures = listOf(
            ReflowableStyleFixture("txt", english),
            ReflowableStyleFixture("horizontal", english, "multilingual/en.epub"),
            ReflowableStyleFixture("vertical", listOf("琥珀色の港帳", "薄荷色の港帳", "淡紫色の港帳", "下線入りの港帳"),
                "multilingual/ja-vertical.epub")
        )
        val ids = targetContext.getSharedPreferences("reflowable_annotation_qa", Context.MODE_PRIVATE)
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        check(settings.edit().putBoolean(ShelfDisplaySettings.RESUME_KEY, true).putString("reader_layout", ReaderLayout.SINGLE.name)
            .putString(ReaderDisplaySettings.TXT_LAYOUT_KEY, ReaderLayout.SINGLE.name)
            .putString(ReaderDisplaySettings.EPUB_LAYOUT_KEY, ReaderLayout.SINGLE.name).commit())
        Library(targetContext).use { library ->
            for (fixture in fixtures) {
                val book = if (cold) library.books().single { it.id == ids.getString(fixture.key, null) }
                    else importStyleFixture(library, fixture).also {
                        check(ids.edit().putString(fixture.key, it.id).commit())
                    }
                val expected = fixture.expectedStyles()
                val saved = library.highlightEntries(book.id)
                for ((quote, style) in expected) {
                    val entry = saved.single { it.quote == quote }
                    check(entry.note == "Original $quote" && entry.segments.all { it.style == style }) {
                        "${fixture.key} changed $quote: $entry"
                    }
                }
                val crossPage = if (fixture.asset == null) saved.single { it.note == "One styled cross-page note" } else null
                if (crossPage != null) {
                    check(crossPage.segments.size == 2 && crossPage.segments.all { it.style == PdfMarkStyle.MINT })
                }
                val locallyCreated = if (crossPage == null) emptyMap() else mapOf("LocalStyleMarker" to PdfMarkStyle.UNDERLINE)
                library.setPosition(book.id, 0, reopened = true)
                val activity = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                try {
                    verifyVisibleReflowableStyles(activity, fixture, expected + if (cold) locallyCreated else emptyMap())
                    if (!cold) {
                        clickMultilingualControl(activity, R.string.reading_tools)
                        if (crossPage != null) {
                            fun pickEncoding(current: String, encoding: TextEncoding) {
                                clickMultilingualControl(activity, R.string.layout)
                                chooseVisibleReaderOption(activity.getString(R.string.encoding_current, current))
                                chooseVisibleReaderOption(activity.getString(encoding.titleResource))
                                fun storedEncoding() = library.books().single { it.id == book.id }.textEncodingOverride
                                val deadline = SystemClock.elapsedRealtime() + 10_000
                                while (storedEncoding() != encoding.name && SystemClock.elapsedRealtime() < deadline) {
                                    SystemClock.sleep(100)
                                }
                                check(storedEncoding() == encoding.name) { "Reader did not switch to $encoding" }
                                verifyVisibleReflowableStyles(activity, fixture, expected)
                            }
                            pickEncoding("WINDOWS-1252", TextEncoding.GB18030)
                            val remapped = library.highlightEntries(book.id)
                                .single { it.note == crossPage.note }
                            check(remapped.segments.all { it.style == PdfMarkStyle.MINT } &&
                                remapped.quote != crossPage.quote) { "No styled range remap: $remapped" }
                            pickEncoding("GB18030", TextEncoding.WINDOWS1252)
                            check(library.highlightEntries(book.id) == saved)
                            editNativeTextStyle(activity, library, book, crossPage)
                            val (quote, style) = locallyCreated.entries.single()
                            createNativeTextStyle(activity, library, book, quote, style)
                            verifyVisibleReflowableStyles(activity, fixture, expected + locallyCreated)
                        } else {
                            clickMultilingualControl(activity, R.string.layout)
                            chooseVisibleReaderOption(activity.getString(R.string.reading_layout))
                            chooseVisibleReaderOption(activity.getString(R.string.continuous))
                            verifyVisibleReflowableStyles(activity, fixture, expected)
                            check(library.books().single { it.id == book.id }.readingLayoutOverride == ReaderLayout.CONTINUOUS.name)
                            check(library.highlightEntries(book.id) == saved)
                        }
                    }
                } finally {
                    runOnMainSync { activity.finish() }
                    waitForIdleSync()
                }
                val phase = if (cold) "cold" else "live"
                val crossPageStyle = if (crossPage == null) emptyMap() else mapOf(crossPage.quote to PdfMarkStyle.MINT)
                verifyTextStyleExport(library, book, expected + locallyCreated + crossPageStyle)
                sendStatus(1, Bundle().apply { putString("stream", "\nANNOTATION STYLE PASS $phase ${fixture.key}\n") })
            }
        }
        if (!cold) verifyReflowableStyleMigration()
        return "PASS: ${if (cold) "cold" else "live"} reflowable annotation styles in TXT, horizontal EPUB and vertical EPUB\n" +
            "ANNOTATION STYLE PID ${android.os.Process.myPid()}"
    }

    private fun importStyleFixture(library: Library, fixture: ReflowableStyleFixture): Book {
        val bytes = fixture.asset?.let { asset ->
            uniqueEpubFixture(asset) { name, contents ->
                if (name == "EPUB/chapter-1.xhtml") contents.decodeToString().replaceFirst(
                    "</h1>", "</h1><p>${fixture.quotes.joinToString(" · ")}</p>"
                ).encodeToByteArray() else contents
            }
        } ?: (fixture.quotes.joinToString(" / ") + "\nThis line contains LocalStyleMarker for selection.\n\n" + "éZ".repeat(2400))
            .toByteArray(TextEncoding.WINDOWS1252.charset)
        val book = library.importBook("Annotation Style ${fixture.key}.${if (fixture.asset == null) "txt" else "epub"}",
            bytes.inputStream())
        val encoding = TextEncoding.WINDOWS1252
        if (fixture.asset == null) library.setTextEncoding(book.id, encoding.name, 0, 0)
        val wire = JSONObject(ReadingExchange.export(library).bytes.decodeToString())
        val books = wire.getJSONArray("books")
        wire.put("books", JSONArray().put((0 until books.length()).map(books::getJSONObject)
            .single { it.getString("id") == book.id }))
        wire.put("readingPositions", JSONArray()).put("nativeEpubPositions", JSONArray())
        val annotations = JSONArray()
        fun add(quote: String, position: String, style: PdfMarkStyle, note: String) {
            annotations.put(JSONObject().put("id", annotations.length() + 1).put("bookId", book.id)
                .put("position", position).put("quotation", quote).put("note", note)
                .put("updatedAt", 0).put("highlight", style.exchangeName))
        }
        val encodingOverride = if (fixture.asset == null) encoding else TextEncoding.AUTOMATIC
        NativeDocument.open(library.file(book), encodingOverride = encodingOverride).use { doc ->
            fun txtPosition(offset: Int, end: Int) = JSONObject().put("encoding", "windows-1252")
                .put("offset", offset).put("end", end).toString()
            for ((quote, style) in fixture.expectedStyles()) {
                val position = if (doc is Epub) {
                    val (chapter, offset) = checkNotNull(doc.highlightExchangeLocation(doc.resolveHighlight(0, quote), quote))
                    "native-epub:" + JSONObject().put("chapter", chapter).put("offset", offset)
                        .put("lineFraction", 0).put("end", offset + quote.length)
                } else {
                    val offset = checkNotNull(doc.plainTextSource).indexOf(quote)
                    check(offset >= 0)
                    txtPosition(offset, offset + quote.length)
                }
                add(quote, position, style, "Original $quote")
            }
            if (fixture.asset == null) {
                val boundary = checkNotNull(doc.sourceOffset(1))
                val source = checkNotNull(doc.plainTextSource)
                val start = (boundary - 4 downTo boundary - 6).first { source[it] == 'é' }
                val end = (boundary + 4..boundary + 6).first { source[it] == 'é' }
                add(source.substring(start, end), txtPosition(start, end), PdfMarkStyle.MINT, "One styled cross-page note")
            }
        }
        wire.put("annotations", annotations)
        val plan = ReadingExchange.prepare(wire.toString().byteInputStream(), library)
        check(plan.matched == 1 && plan.unmapped == 0) {
            "Windows v1-compatible ${fixture.key} fixture did not map all styled annotations: ${plan.unmapped} unmapped"
        }
        repeat(2) { library.applyExchange(plan.changes) }
        val imported = library.highlightEntries(book.id)
        check(imported.size == annotations.length())
        for (index in 0 until annotations.length()) {
            val row = annotations.getJSONObject(index)
            row.put("note", "Conflicting incoming note")
            row.put("highlight", if (row.getString("highlight") == "amber") "mint" else "amber")
        }
        val conflict = ReadingExchange.prepare(wire.toString().byteInputStream(), library)
        check(conflict.matched == 1 && conflict.unmapped == 0)
        library.applyExchange(conflict.changes)
        check(library.highlightEntries(book.id) == imported) { "${fixture.key} replaced a local style, note or range" }
        return book
    }

    private fun verifyVisibleReflowableStyles(activity: Activity, fixture: ReflowableStyleFixture,
                                             expected: Map<String, PdfMarkStyle>) {
        if (!fixture.vertical) {
            waitForReaderView(activity, "${fixture.key} three distinct visible fills and separate underline") { view ->
                if (!activity.hasWindowFocus()) return@waitForReaderView null
                val text = (view as? TextView)?.takeIf { it.isTextSelectable }?.text as? Spanned
                    ?: return@waitForReaderView null
                val colors = mutableSetOf<Int>()
                for ((quote, style) in expected) {
                    val start = text.indexOf(quote)
                    if (start < 0) return@waitForReaderView null
                    val end = start + quote.length
                    val fills = text.getSpans(start, end, BackgroundColorSpan::class.java)
                        .filter { text.getSpanStart(it) == start && text.getSpanEnd(it) == end }
                    val underline = text.getSpans(start, end, UnderlineSpan::class.java)
                        .any { text.getSpanStart(it) == start && text.getSpanEnd(it) == end }
                    if (style == PdfMarkStyle.UNDERLINE) {
                        if (fills.isNotEmpty() || !underline) return@waitForReaderView null
                    } else {
                        val fill = fills.singleOrNull()?.backgroundColor ?: return@waitForReaderView null
                        if (underline || fill == 0 || !colors.add(fill)) return@waitForReaderView null
                    }
                }
                Unit
            }
            return
        }
        val script = """
            (() => {
                const colors = [];
                for (const [quote, style] of ${JSONArray(expected.map { JSONArray(listOf(it.key, it.value.exchangeName)) })}) {
                    const mark = [...document.querySelectorAll('.mark-' + style)].find(n => n.textContent === quote);
                    if (!mark) return false;
                    const box = mark.getBoundingClientRect(), css = getComputedStyle(mark);
                    if (box.width <= 0 || box.height <= 0 || box.right <= 0 || box.left >= innerWidth ||
                        box.bottom <= 0 || box.top >= innerHeight) return false;
                    const underline = css.textDecorationLine.includes('underline');
                    const transparent = css.backgroundColor === 'rgba(0, 0, 0, 0)';
                    if (style === 'underline' ? !underline || !transparent : underline || transparent) return false;
                    if (style !== 'underline') colors.push(css.backgroundColor);
                }
                const content = document.querySelector('.vertical-book') ?? document.documentElement;
                return new Set(colors).size === 3 && getComputedStyle(content).writingMode === 'vertical-rl';
            })()
        """.trimIndent()
        repeat(55) {
            val web = waitForReaderView(activity) { (it as? android.webkit.WebView)?.takeIf { activity.hasWindowFocus() } }
            val ready = CountDownLatch(1)
            var rendered = false
            runOnMainSync { web.evaluateJavascript(script) { rendered = it == "true"; ready.countDown() } }
            if (ready.await(1, TimeUnit.SECONDS) && rendered) return
            SystemClock.sleep(120)
        }
        error("Vertical EPUB did not display its three computed fills and separate underline")
    }

    private fun editNativeTextStyle(activity: Activity, library: Library, book: Book, entry: HighlightEntry) {
        clickMultilingualControl(activity, R.string.annotations)
        fun openEditor() {
            var row: AccessibilityNodeInfo? = waitForAccessibilityNode(entry.note) {
                it.isVisibleToUser && it.text?.contains(entry.note) == true
            }
            while (row != null && !row.isClickable) row = row.parent
            check(row?.performAction(AccessibilityNodeInfo.ACTION_CLICK) == true)
            clickAccessibilityNode(activity.getString(R.string.annotation_edit_note))
        }
        fun changeStyle(next: PdfMarkStyle) {
            openEditor()
            val spinner = waitForAccessibilityNode(activity.getString(R.string.annotation_style)) {
                it.isVisibleToUser && it.className == "android.widget.Spinner"
            }
            check(spinner.performAction(AccessibilityNodeInfo.ACTION_CLICK))
            chooseVisibleReaderOption(activity.getString(next.titleResource))
            clickAccessibilityNode(activity.getString(R.string.save))
            val after = library.highlightEntries(book.id).single { it.note == entry.note }
            check(after.segments == entry.segments.map { it.copy(style = next) } && after.groupId == entry.groupId)
        }
        changeStyle(PdfMarkStyle.LAVENDER)
        changeStyle(PdfMarkStyle.MINT)
        clickAccessibilityNode(activity.getString(R.string.close))
    }

    private fun activateNativeTextAction(activity: Activity, quote: String, resource: Int) =
        activateNativeTextAction(activity, quote, activity.getString(resource))

    private fun activateNativeTextAction(activity: Activity, quote: String, label: String, vertical: Boolean = false) {
        if (vertical) {
            lateinit var web: android.webkit.WebView
            dispatchNativeSelectionAction(activity, label, selectionMode = {
                web.javaClass.getDeclaredField("selectionActionMode").apply { isAccessible = true }.get(web)
                    as? android.view.ActionMode
            }) { web = longPressVerticalNoteText(activity, quote) }
        } else {
            dispatchNativeSelectionAction(activity, label, selectionMode = {
                MainActivity::class.java.getDeclaredField("readerTextSelection").apply { isAccessible = true }.get(activity)
                    as? android.view.ActionMode
            }) {
                val field = longPressSelectableText(activity, quote)
                runOnMainSync {
                    val start = minOf(field.selectionStart, field.selectionEnd)
                    val end = maxOf(field.selectionStart, field.selectionEnd)
                    check(start >= 0 && field.text.subSequence(start, end).toString() == quote) {
                        "Native selection was $start..$end instead of '$quote'"
                    }
                }
            }
        }
    }

    private fun dispatchNativeSelectionAction(activity: Activity, label: String,
                                              selectionMode: () -> android.view.ActionMode?,
                                              requireVisibleToolbar: Boolean = false, beginSelection: () -> Unit) {
        val automation = uiAutomation
        val previousFlags = automation.serviceInfo.flags
        automation.serviceInfo = automation.serviceInfo.apply {
            flags = previousFlags or android.accessibilityservice.AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS
        }
        // A reader toolbar button can have the same label as the floating selection command.
        var readerWindow = -1
        if (requireVisibleToolbar) runOnMainSync {
            readerWindow = activity.window.decorView.createAccessibilityNodeInfo().windowId
        }
        val more = android.content.res.Resources.getSystem().getIdentifier("floating_toolbar_open_overflow_description",
            "string", "android")
        check(more != 0)
        val overflow = activity.getString(more)
        val closeMore = android.content.res.Resources.getSystem().getIdentifier("floating_toolbar_close_overflow_description",
            "string", "android")

        fun toolbarRoots() = automation.windows.asSequence()
            .filter { !requireVisibleToolbar || it.id != readerWindow }.mapNotNull { it.root }

        fun action(name: String): AccessibilityNodeInfo? = toolbarRoots()
            .flatMap { it.findAccessibilityNodeInfosByText(name).asSequence() }
            .filter { name.equals(it.text?.toString(), ignoreCase = true) || it.contentDescription?.toString() == name }
            .flatMap { generateSequence(it) { node -> node.parent } }
            .firstOrNull { node ->
                // Older floating toolbars can report clipped accessibility visibility after scrolling.
                node.isClickable && (node.isVisibleToUser || requireVisibleToolbar && toolbarRoots().any { root ->
                    val button = Rect().also(node::getBoundsInScreen)
                    val popup = Rect().also(root::getBoundsInScreen)
                    root.windowId == node.windowId && !button.isEmpty && popup.contains(button)
                })
            }

        fun click(node: AccessibilityNodeInfo): Boolean {
            if (!requireVisibleToolbar) return node.performAction(AccessibilityNodeInfo.ACTION_CLICK)
            val bounds = Rect().also(node::getBoundsInScreen)
            if (bounds.isEmpty) return false
            tapReaderScreenPoint(bounds.centerX(), bounds.centerY())
            return true
        }

        fun activate() {
            var overflowOpened = false
            var overflowPolls = 0
            var previousBounds: Rect? = null
            fun overflowList(node: AccessibilityNodeInfo): AccessibilityNodeInfo? {
                if (node.className == "android.widget.ListView" && node.isVisibleToUser) return node
                return (0 until node.childCount).firstNotNullOfOrNull { node.getChild(it)?.let(::overflowList) }
            }
            repeat(20) {
                val selectedAction = action(label)
                if (selectedAction != null) {
                    val bounds = if (requireVisibleToolbar) Rect().also(selectedAction::getBoundsInScreen) else null
                    if (bounds == previousBounds && click(selectedAction)) {
                        if (requireVisibleToolbar) sendStatus(1, Bundle().apply {
                            putString("stream", "\nNATIVE SELECTION TOOLBAR $label overflow=$overflowOpened\n")
                        })
                        return
                    }
                    // The physical touch must land after the floating toolbar's overflow finishes moving.
                    previousBounds = bounds
                } else {
                    previousBounds = null
                    if (!overflowOpened) {
                        val toggle = action(overflow)
                        overflowOpened = toggle?.let(::click) == true
                    } else if (requireVisibleToolbar && ++overflowPolls % 4 == 0) {
                        val list = toolbarRoots().firstNotNullOfOrNull(::overflowList)
                        val bounds = list?.let { Rect().also(it::getBoundsInScreen) }
                            ?: if (closeMore != 0) {
                                val close = action(activity.getString(closeMore))
                                val root = close?.let { button -> toolbarRoots().firstOrNull { it.windowId == button.windowId } }
                                root?.let {
                                    val popup = Rect().also(it::getBoundsInScreen)
                                    val button = Rect().also(close::getBoundsInScreen)
                                    if (button.centerY() > popup.centerY()) popup.bottom = button.top
                                    else popup.top = button.bottom
                                    popup
                                }
                            } else null
                        if (bounds != null && !bounds.isEmpty) {
                            val x = bounds.centerX()
                            val start = bounds.bottom - bounds.height() / 6
                            val end = bounds.top + bounds.height() / 6
                            val swipe = "input touchscreen swipe $x $start $x $end 300"
                            android.os.ParcelFileDescriptor.AutoCloseInputStream(automation.executeShellCommand(swipe))
                                .use { it.readBytes() }
                        }
                    }
                }
                SystemClock.sleep(100)
            }
            if (requireVisibleToolbar) {
                var titles = emptyList<String>()
                runOnMainSync {
                    val menu = selectionMode()?.menu
                    if (menu != null) titles = (0 until menu.size()).map { menu.getItem(it).title.toString() }
                }
                val matchingNodes = automation.windows.mapNotNull { window ->
                    window.root?.findAccessibilityNodeInfosByText(label)?.takeIf { it.isNotEmpty() }?.let { nodes ->
                        "window=${window.id} ${nodes.map { node ->
                            "${node.className}: text=${node.text}, visible=${node.isVisibleToUser}, clickable=${node.isClickable}"
                        }}"
                    }
                }
                error("No visible toolbar action $label after opening overflow=$overflowOpened. " +
                    "Native menu: $titles. Reader window=$readerWindow, matches=$matchingNodes")
            }
            // Some emulator builds omit the floating toolbar window from UiAutomation.
            var dispatched = false
            runOnMainSync {
                val menu = checkNotNull(selectionMode()?.menu) { "No native selection ActionMode for $label" }
                val item = (0 until menu.size()).map(menu::getItem).singleOrNull {
                    it.title.toString() == label && it.isEnabled && it.isVisible
                }
                if (item != null) dispatched = menu.performIdentifierAction(item.itemId, 0)
            }
            check(dispatched) { "Native selection menu could not dispatch $label" }
            sendStatus(1, Bundle().apply { putString("stream", "\nNATIVE SELECTION MENU DISPATCH $label\n") })
        }

        try {
            beginSelection()
            activate()
        } finally {
            automation.serviceInfo = automation.serviceInfo.apply { flags = previousFlags }
        }
        waitForIdleSync()
    }

    private fun waitForVerticalLeaf(activity: Activity, script: String): Pair<android.webkit.WebView, JSONArray> {
        repeat(50) {
            val web = waitForReaderView(activity, "focused vertical reader leaf") { view ->
                (view as? android.webkit.WebView)?.takeIf { activity.hasWindowFocus() }
            }
            val result = evaluateNoteJavascript(web, script)
            if (result != "null") return web to JSONArray(result)
            SystemClock.sleep(100)
        }
        error("Vertical reader did not expose the expected visible content")
    }

    private fun evaluateNoteJavascript(web: android.webkit.WebView, script: String, timeoutSeconds: Long = 2): String {
        val result = java.util.concurrent.atomic.AtomicReference<String>()
        val ready = CountDownLatch(1)
        runOnMainSync { web.evaluateJavascript(script) { result.set(it); ready.countDown() } }
        check(ready.await(timeoutSeconds, TimeUnit.SECONDS)) { "Timed out waiting for the rendered selection or page state" }
        return result.get()
    }

    private fun longPressVerticalNoteText(activity: Activity, quote: String): android.webkit.WebView {
        val hitTest = """
            (() => {
                const quote = ${JSONObject.quote(quote)}, range = document.createRange();
                const viewport = window.visualViewport || { offsetLeft: 0, offsetTop: 0, width: innerWidth, height: innerHeight };
                const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
                for (let node; (node = walker.nextNode());) {
                    const start = node.data.indexOf(quote);
                    if (start < 0) continue;
                    range.setStart(node, start);
                    range.setEnd(node, start + quote.length);
                    const box = range.getBoundingClientRect();
                    const x = (box.left + box.right) / 2, y = (box.top + box.bottom) / 2;
                    if (box.width && box.height && node.parentElement.contains(document.elementFromPoint(x, y))) {
                        return [(x - viewport.offsetLeft) / viewport.width, (y - viewport.offsetTop) / viewport.height];
                    }
                }
                return null;
            })()
        """.trimIndent()
        val (leaf, _) = waitForVerticalLeaf(activity, hitTest)
        val ready = CountDownLatch(1)
        runOnMainSync {
            // JavaScript can see the new page before WebView can receive touches for it.
            leaf.postVisualStateCallback(0, object : android.webkit.WebView.VisualStateCallback() {
                override fun onComplete(requestId: Long) {
                    ready.countDown()
                }
            })
        }
        check(ready.await(5, TimeUnit.SECONDS)) { "Vertical page was not ready for touch" }
        val (web, point) = waitForVerticalLeaf(activity, hitTest)
        check(web === leaf) { "Vertical page changed before the selection gesture" }
        val origin = IntArray(2)
        runOnMainSync { web.getLocationOnScreen(origin) }
        val x = (origin[0] + web.width * point.getDouble(0)).toInt()
        val y = (origin[1] + web.height * point.getDouble(1)).toInt()
        val press = uiAutomation.executeShellCommand("input touchscreen swipe $x $y $x $y 800")
        android.os.ParcelFileDescriptor.AutoCloseInputStream(press).use { check(it.bufferedReader().readText().isBlank()) }
        waitForReaderView(activity, "native vertical selection at ($x, $y)") { it.takeIf { it === web && nativeVerticalSelectionActive(web) } }
        val selected = JSONArray(evaluateNoteJavascript(web, "[window.getSelection().toString(), $verticalSelectionScript]"))
        check(selected.getString(0) == quote && selected.getJSONArray(1).let { it.getInt(1) - it.getInt(0) } == quote.length) {
            "Native vertical selection was $selected instead of '$quote'"
        }
        return web
    }

    private fun createNativeTextStyle(activity: Activity, library: Library, book: Book, quote: String, style: PdfMarkStyle) {
        activateNativeTextAction(activity, quote, R.string.annotation_style)
        chooseVisibleReaderOption(activity.getString(style.titleResource))
        val saved = library.highlightEntries(book.id).single { it.quote == quote }
        check(saved.note.isEmpty() && saved.segments.single().style == style)
    }

    private fun verifyTextStyleExport(library: Library, book: Book, expected: Map<String, PdfMarkStyle>) {
        val exported = ReadingExchange.export(library)
        check(exported.omitted == 0)
        val annotations = JSONObject(exported.bytes.decodeToString()).getJSONArray("annotations")
        val rows = (0 until annotations.length()).map(annotations::getJSONObject).filter { it.getString("bookId") == book.id }
        val stored = library.highlightEntries(book.id).associateBy { it.quote }
        check(rows.size == expected.size && rows.associate { it.getString("quotation") to it.getString("highlight") } ==
            expected.mapValues { it.value.exchangeName })
        check(rows.all { it.getString("note") == stored.getValue(it.getString("quotation")).note })
        val plan = ReadingExchange.prepare(exported.bytes.inputStream(), library)
        check(plan.unmapped == 0)
        library.applyExchange(plan.changes)
        check(library.highlightEntries(book.id).associateBy { it.quote } == stored)
    }

    private fun verifyReflowableStyleMigration() {
        val name = "legacy-reflowable-style-${UUID.randomUUID()}.db"
        val folder = File(targetContext.cacheDir, name)
        try {
            val (id, original) = Library(targetContext, name, folder).use { library ->
                val bytes = "Legacy amber passage ".repeat(250).encodeToByteArray()
                val book = library.importBook("Legacy Amber QA.txt", bytes.inputStream())
                NativeDocument.open(library.file(book), book).use { doc ->
                    val boundary = checkNotNull(doc.sourceOffset(1))
                    library.saveTextSelection(book.id, doc.textHighlightSegments(0, 12))
                    library.saveTextSelection(book.id, doc.textHighlightSegments(boundary - 5, boundary + 9))
                }
                for (entry in library.highlightEntries(book.id)) {
                    library.saveHighlightNote(book.id, entry, if (entry.groupId == null) "Legacy single note" else "Legacy group note")
                }
                book.id to library.highlightEntries(book.id)
            }
            check(original.map { it.segments.size }.sorted() == listOf(1, 2))
            android.database.sqlite.SQLiteDatabase.openDatabase(targetContext.getDatabasePath(name).path, null,
                android.database.sqlite.SQLiteDatabase.OPEN_READWRITE).use { db ->
                restoreLegacyTextHighlightStyles(db)
                restoreLegacyPageMarkBookmarks(db)
                db.version = 28
            }
            Library(targetContext, name, folder).use { library ->
                check(library.readableDatabase.version == 32 && library.highlightEntries(id) == original &&
                    original.flatMap { it.segments }.all { it.style == PdfMarkStyle.AMBER })
            }
            sendStatus(1, Bundle().apply { putString("stream", "\nANNOTATION STYLE PASS migration v28\n") })
        } finally {
            targetContext.deleteDatabase(name)
            folder.deleteRecursively()
        }
    }

    private fun verifyMultilingualReader(sample: JSONObject, extension: String, verifySearch: Boolean): String {
        val epub = extension == "epub"
        val name = sample.getString("name")
        val asset = "multilingual/$name.$extension"
        val file = "Multilingual $name QA.$extension"
        val title = if (epub) sample.getString("title") else file.substringBeforeLast('.')
        val bytes = if (epub) uniqueEpubFixture(asset) { path, data ->
            if (name == "ja-vertical" && path in setOf("EPUB/chapter-1.xhtml", "EPUB/chapter-2.xhtml")) {
                data.toString(Charsets.UTF_8).replaceFirst("</h1>", "</h1><p><span lang=\"en\">Harbor Watch</span></p>")
                    .toByteArray(Charsets.UTF_8)
            } else data
        } else context.assets.open(asset).use { it.readBytes() }
        val languageTag = java.util.Locale.forLanguageTag(sample.getString("language")).toLanguageTag()
        val writing = sample.getString("epub_writing")
        val vertical = epub && writing.startsWith("vertical-")
        val rightToLeft = sample.getString("page_progression") == "rtl"
        val arabic = sample.getString("paragraph_direction") == "rtl"
        val first = sample.getString("first")
        val nextHeading = sample.getJSONArray("headings").getString(1)
        val second = sample.getString("second")
        val last = sample.getString("last")
        val explicitBig5 = !epub && sample.getString("encoding") == "big5"
        val chapterMarker = if (epub) second else nextHeading
        var report = ""
        var id: String? = null
        try {
            withResumedTestBook(file, bytes, "OFF", ReaderLayout.SINGLE) { activity ->
                Library(targetContext).use { library ->
                    val book = library.books().single { it.title == title && it.format == extension.uppercase() }
                    id = book.id
                    fun active() = library.books().single { it.id == book.id }
                    fun awaitEncoding(mode: TextEncoding): Book {
                        repeat(80) {
                            val saved = active()
                            if (saved.textEncodingOverride == mode.name) return saved
                            SystemClock.sleep(100)
                        }
                        error("Reader did not store ${mode.name} for $name")
                    }
                    fun show(activity: Activity, text: String, verifyArabic: Boolean = false, clearSearch: Boolean = false): String {
                        if (!vertical) return multilingualText(activity, text, verifyArabic)
                        multilingualVertical(activity, text, writing = writing, languageTag = languageTag,
                            verifySearchMark = if (clearSearch) false else null,
                            quotedLanguage = name == "ja-vertical" && text in setOf(first, second))
                        return ""
                    }
                    NativeDocument.open(library.file(book), book).use { doc ->
                        check(doc.text(0)?.contains(first) == true && doc.text(doc.pageCount - 1)?.contains(last) == true) {
                            "Opening/ending marker absent in $name.$extension using ${doc.textEncoding}"
                        }
                        if (doc is Epub) {
                            check(doc.rightToLeft == rightToLeft)
                            check(doc.navigationContents.map { it.title } == listOf(sample.getJSONArray("headings").getString(0), nextHeading))
                        } else {
                            check(doc.textEncoding == sample.getString("encoding"))
                            val heading = doc.navigationContents.single { it.title == nextHeading }
                            val offset = checkNotNull(doc.sourceOffset(heading.page)) + (heading.offset ?: 0)
                            check(offset == bytes.toString(java.nio.charset.Charset.forName(checkNotNull(doc.textEncoding)))
                                .indexOf(nextHeading)) { "Wrong chapter anchor for $name" }
                        }
                        // Cold WebView measurement can outlast a regular page turn.
                        // Wait for the new viewport's folio before looking for its text.
                        val measureAttempts = if (vertical) 300 else 100
                        val initial = multilingualFolio(activity, 1, after = "opening $name", attempts = measureAttempts)
                        val alignment = show(activity, first, arabic)
                        if (vertical && name == "ja-vertical") {
                            val quote = "Harbor Watch"
                            fun containsQuote(node: AccessibilityNodeInfo?): Boolean {
                                if (node == null || !node.isVisibleToUser) return false
                                return node.text?.toString()?.trim() == quote ||
                                    node.contentDescription?.toString()?.trim() == quote ||
                                    (0 until node.childCount).any { containsQuote(node.getChild(it)) }
                            }
                            val attempts = 0 until 35
                            check(attempts.any {
                                if (it > 0) SystemClock.sleep(150)
                                containsQuote(uiAutomation.rootInActiveWindow)
                            }) {
                                fun nodes(node: AccessibilityNodeInfo?): List<String> {
                                    if (node == null || !node.isVisibleToUser) return emptyList()
                                    return listOf("${node.className}: ${node.text}/${node.contentDescription}") +
                                        (0 until node.childCount).flatMap { nodes(node.getChild(it)) }
                                }
                                "Vertical EPUB did not expose the English quotation as its own accessibility node: " +
                                    nodes(uiAutomation.rootInActiveWindow).take(24).joinToString()
                            }
                        }
                        if (epub && !vertical) {
                            val node = waitForAccessibilityNode(first) { it.isVisibleToUser && it.text?.contains(first) == true }
                            val spoken = node.text as? Spanned
                            val locales = spoken?.getSpans(0, spoken.length, LocaleSpan::class.java)
                                ?.map { it.locales[0].toLanguageTag() }.orEmpty()
                            check(languageTag in locales) { "Accessibility language for $name: expected $languageTag, got $locales" }
                        }
                        if (verifySearch && (!epub && name == "ar-rtl" || epub && name == "ja-vertical")) {
                            verifyReaderToolsCenterTap(activity, "$name.$extension") { show(activity, first, arabic) }
                        }
                        val pageKeys = if (vertical || arabic) {
                            sendKeyDownUpSync(KeyEvent.KEYCODE_PAGE_DOWN)
                            multilingualFolio(activity, 2)
                            sendKeyDownUpSync(KeyEvent.KEYCODE_PAGE_UP)
                            multilingualFolio(activity, 1)
                            show(activity, first, arabic)
                            ", Page Down advanced and Page Up restored the opening"
                        } else ""
                        val edgeTap = if (epub && (vertical || arabic)) {
                            val forwardTap = tapMultilingualPageEdge(activity, left = rightToLeft, vertical = vertical)
                            multilingualFolio(activity, 2, after = forwardTap)
                            val backTap = tapMultilingualPageEdge(activity, left = !rightToLeft, vertical = vertical)
                            multilingualFolio(activity, 1, after = backTap)
                            show(activity, first, arabic)
                            if (rightToLeft) ", left edge advances and right edge returns"
                            else ", right edge advances and left edge returns"
                        } else ""
                        val swipe = if (epub && arabic) swipeArabicEpubForward(activity) else {
                            clickMultilingualControl(activity, R.string.next_page)
                            ""
                        }
                        val next = runCatching { multilingualFolio(activity, 2) }.getOrElse { failure ->
                            if (!epub || !arabic) throw failure
                            val shown = runCatching { multilingualFolio(activity) }.getOrNull()
                            error("Rightward Arabic EPUB swipe left folio $shown at canonical ${active().page}:${active().sourceOffset}")
                        }
                        clickMultilingualControl(activity, R.string.reading_tools)
                        clickMultilingualControl(activity, R.string.contents)
                        chooseVisibleReaderOption(nextHeading)
                        show(activity, chapterMarker)
                        if (explicitBig5) {
                            val anchor = checkNotNull(active().sourceOffset)
                            check(anchor > 0)
                            fun chooseEncoding(current: String, option: TextEncoding) {
                                clickMultilingualControl(activity, R.string.layout)
                                chooseVisibleReaderOption(activity.getString(R.string.encoding_current, current))
                                chooseVisibleReaderOption(activity.getString(option.titleResource))
                                awaitEncoding(option)
                            }
                            chooseEncoding("BIG5", TextEncoding.GB18030)
                            chooseEncoding("GB18030", TextEncoding.BIG5)
                            show(activity, chapterMarker)
                            check(active().sourceOffset == anchor) { "Big5 remap returned ${active().sourceOffset}, expected $anchor" }
                        }
                        if (uiAutomation.rootInActiveWindow
                                ?.findAccessibilityNodeInfosByText(activity.getString(R.string.close_contents))
                                ?.any { it.isVisibleToUser && it.isClickable } == true) {
                            val narrow = active()
                            clickMultilingualControl(activity, R.string.close_contents)
                            multilingualFolio(activity)
                            show(activity, chapterMarker)
                            val wide = active()
                            check(wide.page == narrow.page && wide.sourceOffset == narrow.sourceOffset)
                        }
                        val saved = active()
                        val savedFolio = multilingualFolio(activity).first
                        runOnMainSync { activity.finish() }
                        waitForIdleSync()
                        val reopened = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        try {
                            val resumed = multilingualFolio(reopened, savedFolio, after = "reopening $name", attempts = measureAttempts)
                            val restored = active()
                            check(restored.page == saved.page && restored.sourceOffset == saved.sourceOffset)
                            show(reopened, chapterMarker)
                            if (verifySearch && (vertical || epub && arabic || !epub && name == "en")) {
                                verifyPageScrubber(reopened, savedFolio, resumed.second) {
                                    if (vertical) multilingualVertical(reopened, last, verifyAnnotations = false, writing = writing)
                                    else multilingualText(reopened, last)
                                }
                                show(reopened, chapterMarker)
                                val afterScrubbing = active()
                                check(afterScrubbing.page == saved.page && afterScrubbing.sourceOffset == saved.sourceOffset)
                                sendStatus(1, Bundle().apply { putString("stream", "\nSCRUBBER PASS $name.$extension\n") })
                            }
                            clickAccessibilityNode(reopened.getString(R.string.page_of_count, savedFolio.toString(), resumed.second))
                            val number = waitForAccessibilityNode(reopened.getString(R.string.page_number)) { it.isEditable }
                            fun keyboardIsVisible(): Boolean = android.os.ParcelFileDescriptor.AutoCloseInputStream(
                                uiAutomation.executeShellCommand("dumpsys input_method")
                            ).bufferedReader().use { "mInputShown=true" in it.readText() }
                            if (requireFolioKeyboard) {
                                val bounds = Rect()
                                number.getBoundsInScreen(bounds)
                                android.os.ParcelFileDescriptor.AutoCloseInputStream(uiAutomation.executeShellCommand(
                                    "input tap ${bounds.centerX()} ${bounds.centerY()}"
                                )).use { it.readBytes() }
                                for (attempt in 0 until 10) {
                                    if (keyboardIsVisible()) break
                                    SystemClock.sleep(100)
                                }
                                check(keyboardIsVisible()) { "Page number keypad did not open" }
                            }
                            val lastPageInput = resumed.second.toString()
                            val pageDigits = if (arabic) {
                                val zero = if (epub) '۰' else '٠'
                                lastPageInput.map { zero + (it - '0') }.joinToString("")
                            } else lastPageInput
                            check(number.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                                putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, pageDigits)
                            }))
                            clickAccessibilityNode(reopened.getString(R.string.go))
                            multilingualFolio(reopened, resumed.second)
                            if (requireFolioKeyboard) check(!keyboardIsVisible()) { "Keypad still visible after Go" }
                            if (vertical) multilingualVertical(reopened, last, verifyAnnotations = false, writing = writing)
                            else multilingualText(reopened, last)
                            clickMultilingualControl(reopened, R.string.return_to_origin)
                            multilingualFolio(reopened, savedFolio)
                            val returned = active()
                            check(returned.page == saved.page && returned.sourceOffset == saved.sourceOffset)
                            val search = if (verifySearch && (vertical || arabic)) {
                                // The source block and its UTF-16 offset stay fixed when the device folio changes.
                                val lastBlock = doc.pageCount - 1
                                val lastOffset = if (vertical) checkNotNull(doc.text(lastBlock)).indexOf(last) else -1
                                findMultilingualEnding(reopened, last)
                                fun verifyEnding(owner: Activity, searchMark: Boolean = false) {
                                    if (vertical) {
                                        multilingualVertical(owner, last, verifyAnnotations = false, writing = writing,
                                            verifySearchMark = searchMark)
                                        val stored = active()
                                        check(lastOffset >= 0 && stored.page == lastBlock && stored.sourceOffset == lastOffset) {
                                            "$writing expected search hit at $lastBlock:$lastOffset, got ${stored.page}:${stored.sourceOffset}"
                                        }
                                    } else {
                                        multilingualText(owner, last)
                                        if (searchMark) waitForReaderView(owner, "underline on the Arabic search result") { view ->
                                            val text = (view as? TextView)?.text as? Spanned ?: return@waitForReaderView null
                                            view.takeIf {
                                                text.getSpans(0, text.length, android.text.style.UnderlineSpan::class.java).any { mark ->
                                                    text.subSequence(text.getSpanStart(mark), text.getSpanEnd(mark)).toString() == last
                                                }
                                            }
                                        }
                                    }
                                }
                                verifyEnding(reopened, searchMark = true)
                                val initialLandscape = reopened.resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
                                var reader = rotateReader(reopened, landscape = !initialLandscape)
                                try {
                                    if (vertical) multilingualFolio(reader, after = "rotating $name at the hit", attempts = measureAttempts)
                                    verifyEnding(reader, searchMark = true)
                                    enterMultilingualSearch(reader, "1")
                                    clickAccessibilityNode(reader.getString(R.string.search_go_to_page, 1))
                                    multilingualFolio(reader, 1)
                                    show(reader, first, clearSearch = true)
                                    reader = rotateReader(reader, landscape = initialLandscape)
                                    multilingualFolio(reader, 1, after = "rotating $name at the opening", attempts = measureAttempts)
                                    show(reader, first, clearSearch = true)

                                    clickMultilingualControl(reader, R.string.return_to_origin)
                                    verifyEnding(reader, searchMark = true)
                                    val historicalHit = active()
                                    check(historicalHit.page != saved.page || historicalHit.sourceOffset != saved.sourceOffset)
                                    clickMultilingualControl(reader, R.string.return_to_origin)
                                    multilingualFolio(reader, savedFolio, after = "returning through both search history entries")
                                    val restoredFromSearch = active()
                                    check(restoredFromSearch.page == saved.page && restoredFromSearch.sourceOffset == saved.sourceOffset)
                                    show(reader, chapterMarker, clearSearch = true)
                                    if (arabic) {
                                        enterMultilingualSearch(reader, last)
                                        clickAccessibilityNode(reader.getString(R.string.clear_search))
                                        waitForAccessibilityNode(reader.getString(R.string.find_in_book)) { it.text != null }
                                        val searchInput = checkNotNull(editableAccessibilityNode(uiAutomation.rootInActiveWindow))
                                        check(searchInput.text.isNullOrEmpty() || searchInput.isShowingHintText)
                                        check(searchInput.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                                            putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, pageDigits)
                                        }))
                                        clickAccessibilityNode(reader.getString(R.string.search_go_to_page, resumed.second))
                                        verifyEnding(reader)
                                        clickMultilingualControl(reader, R.string.return_to_origin)
                                        multilingualFolio(reader, savedFolio, after = "returning from the page number search")
                                        show(reader, chapterMarker)
                                    }
                                } finally {
                                    runOnMainSync { reader.finish() }
                                    waitForIdleSync()
                                }
                                (if (vertical) ", $writing visible search at $lastBlock:$lastOffset, returned to ${saved.page}:${saved.sourceOffset}" else "") +
                                    ", restored original-script search marking and both return points across rotation"
                            } else ""
                            val direction = if (vertical) "vertical ruby/upright" else if (arabic) "RTL with embedded Latin" else "horizontal"
                            val keyboard = if (requireFolioKeyboard) ", opened and dismissed system keypad" else ""
                            val localizedDigits = if (arabic) ", jumped to folio using $pageDigits in progress" +
                                if (verifySearch) " and find" else "" else ""
                            report = "${doc.textEncoding ?: "EPUB"}, $direction, folio ${initial.first}→${next.first}, reopened $savedFolio/${resumed.second}, rendered ending and returned to source$keyboard" +
                                (if (explicitBig5) ", manual GB18030→Big5 preserved source offset ${saved.sourceOffset}" else "") +
                                (if (epub) ", reading language $languageTag exposed" else "") +
                                (if (vertical && name == "ja-vertical") ", inline English quote language exposed" else "") +
                                alignment + pageKeys + edgeTap + swipe + search + localizedDigits
                        } finally {
                            runOnMainSync { reopened.finish() }
                            waitForIdleSync()
                        }
                    }
                }
            }
        } finally {
            id?.let { targetContext.getSharedPreferences("measured_folios", Context.MODE_PRIVATE).edit().remove(it).commit() }
        }
        return report
    }

    private fun verifyAuthoredVerticalWithoutWebView(): String {
        check(android.webkit.WebView.getCurrentWebViewPackage() == null)
        withResumedTestBook("Vertical Without WebView QA.epub", uniqueEpubFixture("mobile-authored-flow-vertical.epub"),
            "OFF", ReaderLayout.AUTO) { activity ->
            waitForReaderView(activity) {
                (it as? TextView)?.takeIf { text -> text.isTextSelectable && text.text.contains("朝の見張りの始まり。") }
            }
            clickMultilingualControl(activity, R.string.next_chapter)
            waitForReaderView<TextView>(activity) {
                (it as? TextView)?.takeIf { text -> text.isTextSelectable && text.text.contains("船橋の当直の始まり。") }
            }
        }
        return "PASS: absent WebView provider displays selectable original Japanese and advances to the next chapter"
    }

    private fun verifyAuthoredEpubFlow(writing: String): String {
        check(writing in listOf("horizontal", "vertical"))
        val vertical = writing == "vertical"
        val title = if (vertical) "港の原書順序" else "Harbor Authored Flow"
        val bridgeMarker = if (vertical) "船橋の当直の原文標識。" else "Bridge watch exact interior anchor."
        val chartMarker = if (vertical) "海図の部屋の原文標識。" else "Chart room exact interior anchor."
        val asset = "mobile-authored-flow-$writing.epub"
        var report = ""
        Library(targetContext).use { library ->
            withResumedTestBook("$title.epub", uniqueEpubFixture(asset), "OFF", ReaderLayout.AUTO) { opened ->
                var activity = opened
                val book = library.books().single { it.title == title }
                fun active() = library.books().single { it.id == book.id }
                fun press(resource: Int) = clickMultilingualControl(activity, resource)
                fun tapChoice(label: String) {
                    val option = waitForAccessibilityNode(label) { it.isVisibleToUser && it.text?.toString() == label }
                    val bounds = Rect().apply { option.getBoundsInScreen(this) }
                    check(!bounds.isEmpty)
                    val down = SystemClock.uptimeMillis()
                    for (action in listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP)) {
                        val touch = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action,
                            bounds.exactCenterX(), bounds.exactCenterY(), 0)
                        touch.source = InputDevice.SOURCE_TOUCHSCREEN
                        try { check(uiAutomation.injectInputEvent(touch, true)) } finally { touch.recycle() }
                    }
                }
                fun choose(resource: Int) = tapChoice(activity.getString(resource))
                fun readyWeb(view: View, path: String): android.webkit.WebView? =
                    (view as? android.webkit.WebView)?.takeIf { candidate ->
                        candidate.width > 0 && candidate.url?.contains(path) == true &&
                            candidate.javaClass.getDeclaredMethod("getReadyForPageTurn")
                                .apply { isAccessible = true }.invoke(candidate) == true
                    }
                fun scrollingWeb() = waitForReaderView(activity) { readyWeb(it, "/vertical-scroll/") }
                fun pagedWebs() = waitForReaderView(activity, "visible paged vertical WebViews") { root ->
                    if (root !== activity.findViewById<View>(android.R.id.content)) return@waitForReaderView null
                    buildList {
                        fun walk(view: View) {
                            if (!view.isShown) return
                            readyWeb(view, "/vertical-screen/")?.let { leaf ->
                                if (leaf.getGlobalVisibleRect(Rect())) add(leaf)
                            }
                            if (view is ViewGroup) for (index in 0 until view.childCount) walk(view.getChildAt(index))
                        }
                        walk(root)
                    }.takeIf { it.isNotEmpty() }
                }
                fun list(first: Int, count: Int) = waitForReaderView(activity) {
                    val list = it as? android.widget.ListView ?: return@waitForReaderView null
                    list.takeIf { candidate -> candidate.adapter?.count == count && candidate.adapter?.getItem(0) == first }
                }
                fun renderedMarker(marker: String, scroll: Boolean) {
                    if (!vertical) {
                        waitForReaderView(activity) {
                            val text = it as? TextView ?: return@waitForReaderView null
                            val layout = text.layout ?: return@waitForReaderView null
                            val index = text.text.indexOf(marker)
                            if (!text.isTextSelectable || index < 0) return@waitForReaderView null
                            val bounds = Rect()
                            val line = layout.getLineForOffset(index)
                            val top = layout.getLineTop(line) + text.totalPaddingTop - text.scrollY
                            text.takeIf { text.getLocalVisibleRect(bounds) && top in bounds.top until bounds.bottom }
                        }
                        return
                    }
                    val script = """
                        (() => {
                            const marker = ${JSONObject.quote(marker)};
                            const view = document.documentElement;
                            const range = document.createRange();
                            const fragments = Array.from(document.querySelectorAll('[data-source]'));
                            const source = fragments.map(span => span.tagName === 'IMG' ? '\ufffc' : span.textContent).join('');
                            const sourceOffset = source.indexOf(marker);
                            if (sourceOffset < 0) return [false, document.URL, source.slice(0, 100)];
                            const highlight = document.getElementById('${VERTICAL_READING_ANCHOR}');
                            const isAnchor = highlight && Number(highlight.dataset.source) === sourceOffset;
                            const scroller = document.querySelector('.vertical-scroll');
                            const anchoredColumns = !!isAnchor && !!scroller && window.scrollX === 0 && window.scrollY === 0;
                            if (isAnchor && $scroll) highlight.style.backgroundColor = '#ff00c1';
                            for (const span of fragments) {
                                const node = span.firstChild;
                                if (!node || node.nodeType !== Node.TEXT_NODE) continue;
                                const at = sourceOffset - Number(span.dataset.source);
                                if (at < 0 || at >= node.data.length) continue;
                                range.setStart(node, at);
                                range.setEnd(node, at + 1);
                                const box = range.getBoundingClientRect();
                                return [box.right > 0 && box.left < view.clientWidth && box.bottom > 0 && box.top < view.clientHeight,
                                    anchoredColumns,
                                    box.left, box.right, box.top, box.bottom, view.clientWidth, view.clientHeight,
                                    view.scrollWidth, window.scrollX, window.visualViewport && window.visualViewport.width,
                                    scroller && scroller.scrollLeft];
                            }
                            return [false, document.URL, document.body.textContent.slice(0, 100)];
                        })()
                    """.trimIndent()
                    var observed = ""
                    var markedView: android.webkit.WebView? = null
                    fun clearColor() {
                        val current = markedView ?: return
                        runOnMainSync {
                            current.evaluateJavascript("var marker = document.getElementById('${VERTICAL_READING_ANCHOR}');" +
                                "if (marker) marker.style.removeProperty('background-color');", null)
                        }
                    }
                    repeat(25) {
                        val leaves = if (scroll) listOf(scrollingWeb()) else pagedWebs()
                        val ready = java.util.concurrent.CountDownLatch(leaves.size)
                        val geometry = arrayOfNulls<String>(leaves.size)
                        val urls = arrayOfNulls<String>(leaves.size)
                        val nativeScroll = IntArray(leaves.size)
                        runOnMainSync {
                            leaves.forEachIndexed { index, leaf ->
                                urls[index] = leaf.url
                                nativeScroll[index] = leaf.scrollX
                                leaf.evaluateJavascript(script) { geometry[index] = it; ready.countDown() }
                            }
                        }
                        if (ready.await(2, java.util.concurrent.TimeUnit.SECONDS)) {
                            observed = leaves.indices.joinToString(" | ") { index ->
                                "${urls[index]}: ${geometry[index]} (native scroll ${nativeScroll[index]})"
                            }
                            if (!scroll && geometry.any { it?.startsWith("[true,") == true }) return
                            val continuous = geometry.singleOrNull()
                            if (scroll && (continuous?.startsWith("[true,true,") == true || continuous?.startsWith("[false,true,") == true)) {
                                val current = leaves.single()
                                markedView = current
                                val location = IntArray(2)
                                runOnMainSync { current.getLocationOnScreen(location) }
                                val screenshot = uiAutomation.takeScreenshot()
                                if (screenshot != null) {
                                    val bounds = Rect(location[0], location[1], location[0] + current.width, location[1] + current.height)
                                    val visible = bounds.intersect(0, 0, screenshot.width, screenshot.height) && run {
                                        val row = IntArray(bounds.width())
                                        (bounds.top until bounds.bottom).any { y ->
                                            screenshot.getPixels(row, 0, row.size, bounds.left, y, row.size, 1)
                                            row.any { color ->
                                                android.graphics.Color.red(color) > 245 && android.graphics.Color.green(color) < 12 &&
                                                    android.graphics.Color.blue(color) in 179..217
                                            }
                                        }
                                    }
                                    screenshot.recycle()
                                    if (visible) {
                                        clearColor()
                                        return
                                    }
                                }
                            }
                        }
                        SystemClock.sleep(120)
                    }
                    clearColor()
                    SystemClock.sleep(150)
                    uiAutomation.takeScreenshot()?.let { screenshot ->
                        val output = File(targetContext.cacheDir, "authored-flow-vertical-failure.png")
                        output.outputStream().use { screenshot.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) }
                        screenshot.recycle()
                    }
                    error("Vertical marker is outside the visible scrollport: $marker, state $observed, stored ${active().page}:${active().sourceOffset}")
                }
                fun folioMenu() {
                    val prefix = activity.getString(R.string.reader_source_section, "").trim()
                    val progress = activity.getString(R.string.reading_progress)
                    val control = waitForReaderView(activity) {
                        val text = (it as? Button)?.text?.toString() ?: return@waitForReaderView null
                        it.takeIf { activity.hasWindowFocus() && (text.startsWith(prefix) || text.startsWith(progress) ||
                            Regex("^\\d+.* / ").containsMatchIn(text)) }
                    }
                    runOnMainSync { check(control.performClick()) }
                }
                fun useLayout(resource: Int, openTools: Boolean = true) {
                    if (openTools) press(R.string.reading_tools)
                    press(R.string.layout)
                    choose(R.string.reading_layout)
                    choose(resource)
                }
                fun dragForward(view: View) {
                    val at = IntArray(2)
                    runOnMainSync { view.getLocationOnScreen(at) }
                    val down = SystemClock.uptimeMillis()
                    for (step in 0..8) {
                        val progress = step / 8f
                        val x = at[0] + view.width * if (vertical) (.14f + .72f * progress) else .44f
                        val y = at[1] + view.height * if (vertical) .42f else (.80f - .62f * progress)
                        val action = when (step) { 0 -> MotionEvent.ACTION_DOWN; 8 -> MotionEvent.ACTION_UP; else -> MotionEvent.ACTION_MOVE }
                        val touch = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, x, y, 0)
                        touch.source = InputDevice.SOURCE_TOUCHSCREEN
                        try { check(uiAutomation.injectInputEvent(touch, false)) } finally { touch.recycle() }
                        SystemClock.sleep(27)
                    }
                    SystemClock.sleep(420)
                }
                NativeDocument.open(library.file(book), book).use { openedBook ->
                    val epub = openedBook as Epub
                    val chapters = (0 until epub.pageCount).map(epub::readingChapter).distinct()
                    check(chapters.size == 6)
                    check(chapters.map { epub.readingFlow(it.first) } == listOf(EpubReadingFlow.SCROLLED_CONTINUOUS,
                        EpubReadingFlow.SCROLLED_CONTINUOUS, EpubReadingFlow.SCROLLED_DOCUMENT, EpubReadingFlow.PAGINATED,
                        EpubReadingFlow.AUTO, EpubReadingFlow.SCROLLED_CONTINUOUS))
                    check(epub.scrollRun(chapters[0].first, epub::readingFlow) == 0..chapters[1].last)
                    check(epub.scrollRun(chapters[2].first, epub::readingFlow) == chapters[2])
                    val surface = if (vertical) scrollingWeb() else list(0, chapters[1].last + 1)
                    var drags = 0
                    while (active().page in chapters[0] && drags < 30) {
                        dragForward(surface)
                        drags++
                    }
                    var previousPosition: Pair<Int, Int?>? = null
                    var settled = 0
                    repeat(12) {
                        if (settled < 3) {
                            SystemClock.sleep(170)
                            val now = active().let { it.page to it.sourceOffset }
                            settled = if (now == previousPosition) settled + 1 else 0
                            previousPosition = now
                        }
                    }
                    check(settled == 3) { "Continuous touch scrolling did not settle" }
                    check(active().page in chapters[1]) { "Scroll did not cross the first chapter: ${active().page}/$chapters" }
                    check(surface === if (vertical) scrollingWeb() else list(0, chapters[1].last + 1)) {
                        "Touch crossing recreated the joined reading surface"
                    }
                    fun exact(entry: EpubPrintedPage) {
                        repeat(30) {
                            val current = active()
                            if (current.page == entry.page && current.sourceOffset == entry.targetOffset) return
                            SystemClock.sleep(60)
                        }
                        val saved = active()
                        check(saved.page == entry.page && saved.sourceOffset == entry.targetOffset) {
                            "Expected ${entry.label} at ${entry.page}:${entry.targetOffset}, got ${saved.page}:${saved.sourceOffset}"
                        }
                    }
                    fun printed(label: String): EpubPrintedPage {
                        val entry = epub.printedPages.single { it.label == label }
                        folioMenu()
                        choose(R.string.original_pages)
                        val row = listOf(label, activity.getString(R.string.chapter_number, entry.chapter + 1),
                            entry.chapterTitle).filter(String::isNotBlank).joinToString(" · ")
                        tapChoice(row)
                        exact(entry)
                        return entry
                    }
                    val bridge = printed("17")
                    renderedMarker(bridgeMarker, scroll = true)
                    exact(bridge)
                    folioMenu()
                    choose(R.string.current_page_links)
                    tapChoice(if (vertical) "海図の標識を開く。" else "Open the chart anchor.")
                    val chart = epub.printedPages.single { it.label == "29" }
                    exact(chart)
                    check(epub.text(chart.page).startsWith(chartMarker, checkNotNull(chart.targetOffset)))
                    renderedMarker(chartMarker, scroll = true)
                    if (!vertical) list(chapters[2].first, chapters[2].last - chapters[2].first + 1)
                    press(R.string.return_to_origin)
                    renderedMarker(bridgeMarker, scroll = true)
                    exact(bridge)
                    press(R.string.next_chapter)
                    if (!vertical) list(chapters[2].first, chapters[2].last - chapters[2].first + 1)
                    press(R.string.next_chapter)
                    renderedMarker(if (vertical) "湾の外港の始まり。" else "Outer harbor begins.", scroll = false)
                    check(active().page in chapters[3])
                    press(R.string.previous_page)
                    if (vertical) scrollingWeb() else list(chapters[2].first, chapters[2].last - chapters[2].first + 1)
                    check(active().page in chapters[2])
                    printed("47")
                    renderedMarker(if (vertical) "沖合の航路の原文標識。" else "Open waters exact interior anchor.", scroll = false)
                    check(active().page in chapters[4])
                    printed("29")
                    renderedMarker(chartMarker, scroll = true)
                    val isolatedDrag = if (vertical) {
                        val chartSurface = scrollingWeb()
                        fun chartScroll(): org.json.JSONArray {
                            var result: String? = null
                            val ready = java.util.concurrent.CountDownLatch(1)
                            val script = """
                                (() => {
                                    const columns = document.querySelector('.vertical-scroll');
                                    return [columns.scrollLeft, columns.scrollWidth, columns.clientWidth];
                                })()
                            """.trimIndent()
                            runOnMainSync {
                                chartSurface.evaluateJavascript(script) { result = it; ready.countDown() }
                            }
                            check(ready.await(2, java.util.concurrent.TimeUnit.SECONDS))
                            return org.json.JSONArray(checkNotNull(result))
                        }
                        fun position() = active().let { it.page to it.sourceOffset }

                        val before = chartScroll()
                        val beforePosition = position()
                        val scrollLeft = before.getDouble(0)
                        val maxScroll = before.getInt(1) - before.getInt(2)
                        check(scrollLeft > 25 && maxScroll - scrollLeft > 25) {
                            "Original page 29 did not leave more than 25 px to scroll in both directions: $before"
                        }
                        tapMultilingualPageEdge(activity, left = true, vertical = true)
                        tapMultilingualPageEdge(activity, left = false, vertical = true)
                        waitForIdleSync()
                        check(position() == beforePosition && chartScroll().getDouble(0) == before.getDouble(0)) {
                            "A page-edge tap moved the source while reading scrollable columns"
                        }
                        dragForward(chartSurface)
                        var afterPosition = position()
                        repeat(20) {
                            if (afterPosition == beforePosition) {
                                SystemClock.sleep(100)
                                afterPosition = position()
                            }
                        }
                        check(afterPosition.first in chapters[2]) {
                            "The chart's horizontal drag left its spine item: $beforePosition to $afterPosition"
                        }
                        check(chartSurface === scrollingWeb()) { "The chart's horizontal drag replaced its WebView" }
                        val after = chartScroll()
                        check(after.getDouble(0) < before.getDouble(0) - 25 && afterPosition != beforePosition) {
                            "The chart did not scroll and save its new source position: $before to $after, $beforePosition to $afterPosition"
                        }
                        printed("29")
                        renderedMarker(chartMarker, scroll = true)
                        "\nPASS: isolated chart drag reused its WebView and saved source $beforePosition to $afterPosition, " +
                            "column scroll ${before.getDouble(0)} to ${after.getDouble(0)}"
                    } else ""
                    useLayout(R.string.single_page)
                    multilingualFolio(activity)
                    exact(chart)
                    check(active().readingLayoutOverride == ReaderLayout.SINGLE.name)
                    runOnMainSync { activity.finish() }
                    waitForIdleSync()
                    activity = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    try {
                        multilingualFolio(activity)
                        renderedMarker(chartMarker, scroll = false)
                        exact(chart)
                        useLayout(R.string.continuous)
                        renderedMarker(chartMarker, scroll = true)
                        exact(chart)
                        if (!vertical) list(0, epub.pageCount)
                        useLayout(R.string.epub_follow_book_layout, openTools = false)
                        renderedMarker(chartMarker, scroll = true)
                        exact(chart)
                        if (!vertical) list(chapters[2].first, chapters[2].last - chapters[2].first + 1)
                        check(active().readingLayoutOverride == ReaderLayout.AUTO.name)
                        check(targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
                            .getString("reader_layout", null) == ReaderLayout.AUTO.name)
                    } finally {
                        runOnMainSync { activity.finish() }
                        waitForIdleSync()
                    }
                    if (vertical) {
                        activity = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        try {
                            renderedMarker(chartMarker, scroll = true)
                            exact(chart)
                        } finally {
                            runOnMainSync { activity.finish() }
                            waitForIdleSync()
                        }
                    }
                    report = "PASS: $writing authored EPUB joined chapters with $drags native drags, isolated chart " +
                        "and link return, explicit pagination/auto, retained ${chart.page}:${chart.targetOffset} through per-book layout/reopen" +
                        isolatedDrag
                }
            }
        }
        return report
    }

    private fun verifyMeasuredVerticalEpub(direction: String): String {
        check(direction == "rtl" || direction == "ltr")
        val asset = "mobile-measured-vertical-$direction.epub"
        val title = "Measured Vertical Harbor ${direction.uppercase()}"
        val prefs = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val sizeKey = ReaderDisplaySettings.FONT_SIZE_KEY
        val oldSize = prefs.all[sizeKey] as? Int
        val library = Library(targetContext)
        var summary = ""
        try {
            check(prefs.edit().putInt(sizeKey, 21).commit())
            withResumedTestBook("$title.epub", uniqueEpubFixture(asset), "OFF", ReaderLayout.SINGLE) { activity ->
                val book = library.books().single { it.title == title }
                val pageField = MainActivity::class.java.getDeclaredField("measuredTextPages").apply { isAccessible = true }
                fun measured(): MeasuredTextPages = waitForReaderView(activity, "cold vertical pagination", attempts = 300) {
                    (pageField.get(activity) as? MeasuredTextPages)?.takeIf(MeasuredTextPages::isComplete)
                }
                fun folio(index: Int) = multilingualFolio(activity, index + 1)
                fun press(id: Int) = clickMultilingualControl(activity, id)
                fun web(): android.webkit.WebView = waitForReaderView(activity) { view ->
                    (view as? android.webkit.WebView)?.takeIf { it.isShown && it.width > 0 &&
                        it.url?.contains("/vertical-screen/") == true }
                }
                fun javascript(view: android.webkit.WebView, script: String): org.json.JSONArray {
                    val ready = java.util.concurrent.CountDownLatch(1)
                    var response: String? = null
                    runOnMainSync { view.evaluateJavascript(script) { response = it; ready.countDown() } }
                    check(ready.await(10, java.util.concurrent.TimeUnit.SECONDS))
                    return response?.takeUnless { it == "null" }?.let { org.json.JSONArray(it) } ?: org.json.JSONArray()
                }
                fun body(view: android.webkit.WebView): org.json.JSONArray {
                    repeat(60) {
                        val state = javascript(view, """(() => { if (!document.body || document.readyState !== 'complete') return []; const nodes = Array.from(document.querySelectorAll('[data-source]')); const images = nodes.filter(n => n.tagName === 'IMG'); if (images.some(n => !n.complete)) return []; return [nodes.map(n => n.tagName === 'IMG' ? '\ufffc' : n.textContent).join(''), getComputedStyle(document.body).writingMode, document.documentElement.clientWidth, document.documentElement.scrollWidth, images.filter(n => n.naturalWidth > 0).map(n => n.alt)]; })()""")
                        if (state.optString(0).isNotEmpty()) return state
                        SystemClock.sleep(50)
                    }
                    error("Vertical WebView never presented its source range")
                }
                fun tapLink(text: String) {
                    val view = web()
                    body(view)
                    val rect = javascript(view, """(() => { const link = Array.from(document.links).find(a => a.textContent === ${JSONObject.quote(text)}); const r = link && link.getClientRects()[0]; return r ? [(r.left+r.right)/2,(r.top+r.bottom)/2,innerWidth] : []; })()""")
                    check(rect.length() == 3) { "Missing vertical link: $text" }
                    val screen = IntArray(2)
                    runOnMainSync { view.getLocationOnScreen(screen) }
                    val scale = view.width / rect.getDouble(2)
                    val down = SystemClock.uptimeMillis()
                    for (action in listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP)) {
                        val event = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action,
                            (screen[0] + rect.getDouble(0) * scale).toFloat(), (screen[1] + rect.getDouble(1) * scale).toFloat(), 0)
                        event.source = InputDevice.SOURCE_TOUCHSCREEN
                        try { check(uiAutomation.injectInputEvent(event, true)) } finally { event.recycle() }
                    }
                }
                fun swipe(forward: Boolean) {
                    val view = web()
                    val ready = view.javaClass.getDeclaredMethod("getReadyForPageTurn").apply { isAccessible = true }
                    waitForReaderView(activity) { candidate ->
                        candidate.takeIf { it === view && activity.hasWindowFocus() && ready.invoke(view) == true }
                    }
                    val screen = IntArray(2)
                    runOnMainSync { view.getLocationOnScreen(screen) }
                    val left = screen[0] + view.width * .2f
                    val right = screen[0] + view.width * .8f
                    val y = screen[1] + view.height / 2f
                    val rightward = (direction == "rtl") == forward
                    val from = if (rightward) left else right
                    val to = if (rightward) right else left
                    val down = SystemClock.uptimeMillis()
                    for (step in 0..5) {
                        val action = when (step) { 0 -> MotionEvent.ACTION_DOWN; 5 -> MotionEvent.ACTION_UP; else -> MotionEvent.ACTION_MOVE }
                        val event = MotionEvent.obtain(down, down + step * 25, action, from + (to - from) * step / 5f, y, 0)
                        event.source = InputDevice.SOURCE_TOUCHSCREEN
                        try { check(uiAutomation.injectInputEvent(event, false)) } finally { event.recycle() }
                        SystemClock.sleep(25)
                    }
                }
                NativeDocument.open(library.file(book), book).use { opened ->
                    val epub = opened as Epub
                    val source = checkNotNull(epub.screenText)
                    check(epub.pageProgressionRightToLeft == (direction == "rtl"))
                    check(source.chapters.map { source.writingAt(it.first) } ==
                        listOf(EpubWriting.RIGHT, EpubWriting.HORIZONTAL, EpubWriting.RIGHT, EpubWriting.LEFT))
                    val pages = measured()
                    check(pages.count > epub.pageCount && pages.end(pages.count - 1) == source.length)
                    check(source.chapters.all { chapter -> pages.start(checkNotNull(pages.pageAt(chapter.first))) == chapter.first })
                    val origin = library.books().single { it.id == book.id }
                    check(source.writingAt(pages.start(1)) == EpubWriting.RIGHT)
                    selectPaintedThumbnail(activity, 1, pages.count, 2)
                    folio(1)
                    check(body(web()).getString(0) == source.slice(pages.start(1), pages.end(1)))
                    press(R.string.return_to_origin)
                    folio(0)
                    val returned = library.books().single { it.id == book.id }
                    check(returned.page == origin.page && returned.sourceOffset == origin.sourceOffset)
                    val spreadMethod = MainActivity::class.java.getDeclaredMethod("measuredSpread", NativeDocument::class.java,
                        MeasuredTextPages::class.java, ReaderLayout::class.java, Int::class.javaPrimitiveType).apply { isAccessible = true }
                    for (chapter in source.chapters) {
                        val first = checkNotNull(pages.pageAt(chapter.first))
                        val last = checkNotNull(pages.pageAt(chapter.last))
                        for (index in first..last) {
                            val spread = spreadMethod.invoke(activity, epub, pages, ReaderLayout.FACING, index) as IntRange
                            check(spread.first >= first && spread.last <= last && index in spread)
                        }
                        if (source.slice(chapter.first, chapter.last + 1).trim() == "\ufffc") check(first == last)
                    }
                    val labels = epub.printedPages.filter { it.label == "8" }.map {
                        pages.pageAt(checkNotNull(source.offset(it.page, it.targetOffset)))
                    }
                    check(labels.size == 2 && labels.none { it == null } && labels.distinct().size == 2)
                    if (android.os.Build.VERSION.SDK_INT >= 28) {
                        tapLink("潮汐脚注")
                    } else {
                        val progress = activity.getString(R.string.reading_progress)
                        val button = waitForReaderView(activity) { view ->
                            view.takeIf { it.isClickable && it.contentDescription?.startsWith(progress, ignoreCase = true) == true }
                        }
                        runOnMainSync { check(button.performClick()) }
                        chooseVisibleReaderOption(activity.getString(R.string.current_page_links))
                        chooseVisibleReaderOption("潮汐脚注")
                    }
                    waitForAccessibilityNode("潮の原注は読書順序の外にある。") { it.text != null }
                    sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                    swipe(forward = true)
                    folio(1)
                    swipe(forward = false)
                    folio(0)
                    var illustrations = 0
                    for (index in 0 until pages.count) {
                        folio(index)
                        val start = pages.start(index)
                        val end = pages.end(index)
                        val writing = source.writingAt(start)
                        if (writing != EpubWriting.HORIZONTAL) {
                            val view = web()
                            val presentation = body(view)
                            val expected = source.slice(start, end)
                            check(presentation.getString(0) == expected) { "Screen ${index + 1} lost source at $start..$end" }
                            check(presentation.getString(1) == writing.css)
                            val imageAlts = presentation.getJSONArray(4)
                            val expectedAlts = source.figures(start, end).map(EpubScreenSource.Figure::description)
                            check((0 until imageAlts.length()).map(imageAlts::getString) == expectedAlts) {
                                "Screen ${index + 1} did not render its figures: expected $expectedAlts, rendered $imageAlts"
                            }
                            illustrations += imageAlts.length()
                            check(presentation.getInt(3) <= presentation.getInt(2) + 1) {
                                "Screen ${index + 1}: ${presentation.getInt(3)}px overflow in ${presentation.getInt(2)}px viewport"
                            }
                        } else {
                            val expected = source.slice(start, end).removeSuffix("\n").removeSuffix("\r")
                            waitForReaderView(activity) { view ->
                                (view as? TextView)?.takeIf { it.isTextSelectable && it.text.toString() == expected }
                            }
                            val linkLabel = "Return to the original tide anchor."
                            if (linkLabel in expected) {
                                val link = source.links(start, end).single { source.slice(it.start, it.end) == linkLabel }.target
                                activateVisibleEpubLink(activity, linkLabel)
                                val target = checkNotNull(link.target)
                                val targetOffset = checkNotNull(link.targetOffset)
                                val targetSource = checkNotNull(source.offset(target, targetOffset))
                                val targetIndex = checkNotNull(pages.pageAt(targetSource))
                                folio(targetIndex)
                                val targetText = "潮の折返し標識。"
                                check(source.slice(targetSource, targetSource + targetText.length) == targetText)
                                check(body(web()).getString(0) == source.slice(pages.start(targetIndex), pages.end(targetIndex)))
                                val active = library.books().single { it.id == book.id }
                                check(active.page == target && active.sourceOffset == targetOffset)
                                press(R.string.return_to_origin)
                                folio(index)
                            }
                        }
                        if (index + 1 < pages.count) press(R.string.next_page)
                    }
                    check(illustrations == 2) { "Rendered $illustrations figures, expected two" }
                    check(body(web()).getString(0).contains("左綴じの終着点。"))
                    val before = library.books().single { it.id == book.id }
                    check(before.sourceOffset != null)
                    press(R.string.reading_tools)
                    press(R.string.layout)
                    chooseVisibleReaderOption(activity.getString(R.string.text_size))
                    chooseVisibleReaderOption("33 sp")
                    val enlarged = waitForReaderView(activity) {
                        (pageField.get(activity) as? MeasuredTextPages)?.takeIf { it.isComplete && it.count > pages.count }
                    }
                    val after = library.books().single { it.id == book.id }
                    check(before.page == after.page && before.sourceOffset == after.sourceOffset)
                    val anchor = checkNotNull(source.offset(after.page, after.sourceOffset))
                    val index = checkNotNull(enlarged.pageAt(anchor))
                    folio(index)
                    check(body(web()).getString(0) == source.slice(enlarged.start(index), enlarged.end(index)))
                    val originalBounds = IntArray(2)
                    val lastView = web()
                    var resizedCount = 0
                    runOnMainSync {
                        originalBounds[0] = activity.window.attributes.width
                        originalBounds[1] = activity.window.attributes.height
                        activity.window.setLayout(lastView.width * 4 / 5, originalBounds[1])
                    }
                    try {
                        val resized = waitForReaderView(activity) {
                            (pageField.get(activity) as? MeasuredTextPages)?.takeIf { it.isComplete && it !== enlarged }
                        }
                        check(resized.count > enlarged.count)
                        resizedCount = resized.count
                        val retained = library.books().single { it.id == book.id }
                        check(retained.page == after.page && retained.sourceOffset == after.sourceOffset)
                        val visibleIndex = checkNotNull(resized.pageAt(anchor))
                        folio(visibleIndex)
                        check(body(web()).getString(0) == source.slice(resized.start(visibleIndex), resized.end(visibleIndex)))
                    } finally {
                        runOnMainSync { activity.window.setLayout(originalBounds[0], originalBounds[1]) }
                    }
                    folio(index)
                    try {
                        runOnMainSync {
                            activity.window.setLayout((48 * activity.resources.displayMetrics.density).toInt(),
                                originalBounds[1])
                        }
                        val section = activity.getString(R.string.reader_source_section, (after.page + 1).toString())
                        waitForReaderView(activity, "source section under the measured-width limit") {
                            (it as? TextView)?.takeIf { label -> label.text.startsWith(section) && label.isShown }
                        }
                        val fallback = waitForReaderView(activity, "vertical source-section WebView") { view ->
                            (view as? android.webkit.WebView)?.takeIf { it.isShown && it.width > 0 &&
                                it.url?.contains("/vertical-page/${after.page}") == true }
                        }
                        val fallbackText = body(fallback)
                        check(fallbackText.getString(0) == epub.text(after.page)) { "Narrow view lost original section text" }
                        check(fallbackText.getString(1) == source.writingAt(anchor).css)
                        val ink = javascript(fallback, """getComputedStyle(document.body).color.match(/\d+/g).map(Number)""")
                        val color = android.graphics.Color.rgb(ink.getInt(0), ink.getInt(1), ink.getInt(2))
                        val painted = (0 until 30).any {
                            if (viewContainsPaint(fallback) { it == color }) true
                            else {
                                SystemClock.sleep(100)
                                false
                            }
                        }
                        check(painted) { "Narrow vertical section $section did not paint text pixels" }
                        val retained = library.books().single { it.id == book.id }
                        check(retained.page == after.page && retained.sourceOffset == after.sourceOffset)
                    } finally {
                        runOnMainSync { activity.window.setLayout(originalBounds[0], originalBounds[1]) }
                    }
                    val restored = measured()
                    val restoredIndex = checkNotNull(restored.pageAt(anchor))
                    folio(restoredIndex)
                    check(restored.count == enlarged.count)
                    check(body(web()).getString(0) == source.slice(restored.start(restoredIndex), restored.end(restoredIndex)))
                    val recovered = library.books().single { it.id == book.id }
                    check(recovered.page == after.page && recovered.sourceOffset == after.sourceOffset)
                    summary = "PASS: $direction measured EPUB ${pages.count} → ${enlarged.count} → $resizedCount screen pages, " +
                        "canonical ${after.page}:${after.sourceOffset}, both column directions, distinct printed labels and two rendered images, " +
                        "painted vertical thumbnail page 2 and returned to its original anchor, painted source-section fallback and measured recovery"
                }
            }
        } finally {
            val edit = prefs.edit()
            if (oldSize == null) edit.remove(sizeKey) else edit.putInt(sizeKey, oldSize)
            edit.commit()
            library.close()
        }
        return summary
    }

    private fun selectPaintedThumbnail(activity: Activity, current: Int, count: Int, target: Int) {
        clickAccessibilityNode(activity.getString(R.string.page_of_count, current.toString(), count))
        clickAccessibilityNode(activity.getString(R.string.page_thumbnails))
        val page = activity.getString(R.string.physical_page, target)
        val tile = waitForAccessibilityNode(page) { it.isVisibleToUser && it.contentDescription?.toString() == page }
        val bounds = Rect().apply { tile.getBoundsInScreen(this) }
        check(!bounds.isEmpty)
        fun hasPaintedContent(): Boolean {
            val screenshot = uiAutomation.takeScreenshot() ?: return false
            try {
                val left = bounds.left + bounds.width() / 5
                val width = bounds.width() * 3 / 5
                val pixels = IntArray(width)
                val bottom = bounds.top + bounds.height() * 2 / 3
                return (bounds.top + 8 until bottom).any { y ->
                    screenshot.getPixels(pixels, 0, width, left, y, width, 1)
                    pixels.count {
                        val r = android.graphics.Color.red(it)
                        val g = android.graphics.Color.green(it)
                        val b = android.graphics.Color.blue(it)
                        maxOf(r, g, b) < 140 || maxOf(r, g, b) - minOf(r, g, b) > 65
                    } > 3
                }
            } finally {
                screenshot.recycle()
            }
        }
        var painted = false
        for (attempt in 0 until 12) {
            if (hasPaintedContent()) {
                painted = true
                break
            }
            SystemClock.sleep(120)
        }
        check(painted) { "The thumbnail for $page did not paint page content" }

        val down = SystemClock.uptimeMillis()
        for (action in listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP)) {
            val event = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action,
                bounds.exactCenterX(), bounds.exactCenterY(), 0)
            event.source = InputDevice.SOURCE_TOUCHSCREEN
            try { check(uiAutomation.injectInputEvent(event, true)) } finally { event.recycle() }
        }
    }

    private fun verifyEpubIllustrationViewer(): String {
        val artwork = "Harbor inspection plate"
        val variants = listOf(
            "horizontal" to ReaderLayout.SINGLE,
            "horizontal" to ReaderLayout.CONTINUOUS,
            "vertical" to ReaderLayout.SINGLE,
        )
        for ((writing, layout) in variants) {
            var bookID = ""
            withResumedTestBook("Artwork $writing QA.epub", uniqueEpubFixture("mobile-epub-illustration-$writing.epub"),
                "OFF", layout, prepare = { _, book -> bookID = book.id }) { activity ->
                Library(targetContext).use { library ->
                    fun position() = library.books().single { it.id == bookID }.let { it.page to it.sourceOffset }
                    fun inlineArtwork() = waitForAccessibilityNode(artwork) {
                        it.isVisibleToUser && it.className != "android.widget.TextView" &&
                            (it.className != "android.widget.ImageButton" || it.isClickable)
                    }
                    fun artworkBounds(): Rect {
                        if (writing != "vertical") return Rect().apply { inlineArtwork().getBoundsInScreen(this) }
                        val (web, bounds) = waitForVerticalLeaf(activity, """
                            (() => {
                                const image = Array.from(document.images).find(item => item.alt === ${JSONObject.quote(artwork)});
                                if (!image || !image.complete || !image.naturalWidth) return null;
                                const position = image.getBoundingClientRect();
                                const viewport = window.visualViewport;
                                if (!viewport || !position.width || !position.height) return null;
                                const left = Math.max(position.left, viewport.offsetLeft);
                                const top = Math.max(position.top, viewport.offsetTop);
                                const right = Math.min(position.right, viewport.offsetLeft + viewport.width);
                                const bottom = Math.min(position.bottom, viewport.offsetTop + viewport.height);
                                if (right <= left || bottom <= top ||
                                    document.elementFromPoint((left + right) / 2, (top + bottom) / 2) !== image) return null;
                                return [(left - viewport.offsetLeft) / viewport.width, (top - viewport.offsetTop) / viewport.height,
                                        (right - viewport.offsetLeft) / viewport.width, (bottom - viewport.offsetTop) / viewport.height];
                            })()
                        """.trimIndent())
                        val result = Rect()
                        runOnMainSync {
                            val origin = IntArray(2).also(web::getLocationOnScreen)
                            fun x(index: Int) = (origin[0] + bounds.getDouble(index) * web.width).toInt()
                            fun y(index: Int) = (origin[1] + bounds.getDouble(index) * web.height).toInt()
                            result.set(x(0), y(1), x(2), y(3))
                        }
                        return result
                    }
                    val bounds = artworkBounds()
                    check(!bounds.isEmpty)
                    val before = position()
                    val down = SystemClock.uptimeMillis()
                    for (action in listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP)) {
                        val tap = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action,
                            bounds.exactCenterX(), bounds.exactCenterY(), 0).apply { source = InputDevice.SOURCE_TOUCHSCREEN }
                        try { check(uiAutomation.injectInputEvent(tap, true)) } finally { tap.recycle() }
                    }
                    waitForAccessibilityNode(artwork) { it.isVisibleToUser && it.className == "android.widget.TextView" &&
                        it.text?.toString() == artwork }
                    fun zoomAt(percent: Int) = waitForAccessibilityNode(activity.getString(R.string.zoom_value, "$percent%")) {
                        it.isVisibleToUser
                    }
                    zoomAt(100)
                    val zoomIn = activity.getString(R.string.illustration_zoom_in)
                    for (percent in 150..400 step 50) {
                        val button = waitForAccessibilityNode(zoomIn) { it.isEnabled && it.isClickable }
                        check(button.performAction(AccessibilityNodeInfo.ACTION_CLICK))
                        zoomAt(percent)
                    }
                    val right = panAccessibleOriginalPage(artwork, AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_RIGHT)
                    val left = panAccessibleOriginalPage(artwork, AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_LEFT)
                    check(right.first > left.first) { "Panning did not change the artwork viewport: $right to $left" }
                    clickAccessibilityNode(activity.getString(R.string.fit_page))
                    zoomAt(100)
                    if (layout == ReaderLayout.CONTINUOUS) sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                    else clickAccessibilityNode(activity.getString(R.string.close))
                    val restoredBounds = artworkBounds()
                    check(bounds == restoredBounds && position() == before) {
                        "Artwork changed the reader position: $bounds/$before, $restoredBounds/${position()}"
                    }
                    sendStatus(1, Bundle().apply { putString("stream", "\nILLUSTRATION VIEWER PASS $writing $layout $before $bounds\n") })
                }
            }
        }
        return "PASS: three EPUB illustration inspectors zoomed, panned and returned to the same reader position"
    }

    private fun verifyMeasuredEpubPages(): String {
        val title = "Measured EPUB Harbor QA"
        val asset = "measured-epub-harbor.epub"
        val styled = "Keeper’s dispatch"
        val targetText = "The precise ledger target."
        val library = Library(targetContext)
        val preferences = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val size = ReaderDisplaySettings.FONT_SIZE_KEY
        val prior = preferences.all[size] as? Int
        val temporaryBooks = mutableListOf<String>()
        var originalCount = 0
        var enlargedCount = 0
        var viewportSummary = ""
        try {
            check(preferences.edit().putInt(size, 21).commit())
            withResumedTestBook("$title.epub", uniqueEpubFixture(asset), "OFF", ReaderLayout.SINGLE, styled) { activity ->
                val book = library.books().single { it.title == title }
                temporaryBooks.add(book.id)
                fun active() = library.books().single { it.id == book.id }
                fun click(id: Int) = clickAccessibilityNode(activity.getString(id))
                fun folio(accept: (Int, Int) -> Boolean = { _, _ -> true }): Pair<Int, Int> = waitForReaderView(activity) { view ->
                    val text = (view as? TextView)?.text ?: return@waitForReaderView null
                    val match = Regex("^(\\d+) / (\\d+)").find(text) ?: return@waitForReaderView null
                    val (page, count) = match.destructured
                    (page.toInt() to count.toInt()).takeIf { accept(it.first, it.second) }
                }
                fun textVisible(label: String) = waitForReaderView(activity) { view ->
                    (view as? TextView)?.takeIf { it.isTextSelectable && it.text.contains(label) }?.let { true }
                }
                NativeDocument.open(library.file(book), book).use { opened ->
                    val doc = opened as Epub
                    val source = checkNotNull(doc.screenText)
                    fun measure(width: Int): MeasuredTextPages {
                        var result: MeasuredTextPages? = null
                        MeasuredTextPages.measureEpub(doc, source, TextPaint().apply { textSize = 28f },
                            width, 650, 5f, 0, 500, 120) { if (it.isComplete) result = it }
                        return checkNotNull(result)
                    }
                    val narrow = measure(320)
                    val wide = measure(630)
                    check(narrow.count > wide.count && narrow.end(narrow.count - 1) == source.length)
                    check(source.chapters.all { range -> narrow.start(checkNotNull(narrow.pageAt(range.first))) == range.first })
                    val picture = source.figures(0, source.length).single()
                    val imagePage = checkNotNull(narrow.pageAt(picture.start))
                    check(picture.end <= narrow.end(imagePage) && checkNotNull(narrow.illustrationHeight(picture.start)) in 1..500)
                    val duplicates = doc.printedPages.filter { it.label == "2" }
                    check(duplicates.size == 2 && duplicates.map { narrow.pageAt(checkNotNull(source.offset(it.page, it.targetOffset))) }.distinct().size == 2)
                    val boundary = checkNotNull(source.base(1))
                    val segments = source.highlights(boundary - 140, boundary + 140)
                    check(segments.map(TextHighlight::page) == listOf(0, 1))
                    val quote = segments.joinToString("") { it.quote }
                    check(quote == source.slice(boundary - 140, boundary + 140))
                    library.saveTextSelection(book.id, segments)
                    val grouped = library.highlightEntries(book.id).single { it.groupId != null }
                    check(grouped.segments == segments)
                    check(doc.highlightExchangeLocation(grouped.segments, grouped.quote) != null)
                    library.deleteHighlightEntry(book.id, grouped)

                    originalCount = folio { page, count -> page == 1 && count > 6 }.second
                    val openingOffset = active().sourceOffset
                    selectPaintedThumbnail(activity, 1, originalCount, 2)
                    check(folio { page, _ -> page == 2 }.second == originalCount)
                    click(R.string.return_to_origin)
                    folio { page, _ -> page == 1 }
                    check(active().sourceOffset == openingOffset)
                    waitForReaderView(activity) { view ->
                        val text = (view as? TextView)?.text as? Spanned ?: return@waitForReaderView null
                        val start = text.indexOf(styled)
                        if (start < 0) return@waitForReaderView null
                        val end = start + styled.length
                        val font = text.getSpans(start, end, StyleSpan::class.java)
                            .filter { text.getSpanStart(it) <= start && text.getSpanEnd(it) >= end }
                            .fold(0) { styles, span -> styles or span.style }
                        check(font == Typeface.BOLD_ITALIC)
                        check(text.getSpans(start, end, BackgroundColorSpan::class.java).isNotEmpty())
                        true
                    }
                    activateVisibleEpubLink(activity, "Read note one")
                    waitForAccessibilityNode("Original footnote text from outside the reading order.") { it.text != null }
                    sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                    if (uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(picture.description).isNullOrEmpty()) {
                        click(R.string.next_page)
                    }
                    waitForReaderView(activity) { view ->
                        (view as? ImageView)?.takeIf { it.contentDescription == picture.description && it.drawable != null && it.height > 0 }
                            ?.let { true }
                    }
                    if (folio().first > 1) click(R.string.previous_page)
                    val link = source.links(0, source.length).single { source.slice(it.start, it.end) == "Jump to the ledger entry" }.target
                    activateVisibleEpubLink(activity, "Jump to the ledger entry")
                    textVisible(targetText)
                    check(active().page == link.target && active().sourceOffset == link.targetOffset)
                    val portable = checkNotNull(doc.exchangeResumeAnchor(active().page, active().sourceOffset))
                    val restored = checkNotNull(doc.resolveResumeAnchor(portable.chapter, portable.context))
                    check(restored.page == link.target && restored.sourceOffset == link.targetOffset)

                    click(R.string.reading_tools)
                    click(R.string.layout)
                    click(R.string.text_size)
                    chooseVisibleReaderOption("33 sp")
                    enlargedCount = folio { _, count -> count > originalCount }.second
                    textVisible("The precise")
                    check(active().page == link.target && active().sourceOffset == link.targetOffset)
                    if (verifyConstrainedEpubWindow) {
                        val originalWidth = activity.window.attributes.width
                        val originalHeight = activity.window.attributes.height
                        val fallbackFolio: Pair<Int, Int>
                        try {
                            runOnMainSync {
                                val constrainedHeight = (158 * activity.resources.displayMetrics.density).toInt()
                                activity.window.setLayout(originalWidth, constrainedHeight)
                            }
                            waitForReaderView(activity) { view -> (view as? ScrollView)?.takeIf { it.height > 0 }?.let { true } }
                            fallbackFolio = folio { _, count -> count == doc.pageCount }
                            val constrained = active()
                            check(constrained.page == link.target && constrained.sourceOffset == link.targetOffset) {
                                "Constrained folio $fallbackFolio used canonical page ${constrained.page}, offset ${constrained.sourceOffset}; expected ${link.target}, ${link.targetOffset}"
                            }
                        } finally {
                            runOnMainSync { activity.window.setLayout(originalWidth, originalHeight) }
                        }
                        val restoredFolio = folio { _, count -> count == enlargedCount }
                        val expanded = active()
                        check(expanded.page == link.target && expanded.sourceOffset == link.targetOffset) {
                            "Expanded folio $restoredFolio used canonical page ${expanded.page}, offset ${expanded.sourceOffset}; expected ${link.target}, ${link.targetOffset}"
                        }
                        textVisible("The precise")
                        viewportSummary = "; window folio ${fallbackFolio.first}/${fallbackFolio.second} → ${restoredFolio.first}/${restoredFolio.second}, canonical page ${expanded.page + 1} offset ${expanded.sourceOffset} retained"
                    }
                    click(R.string.return_to_origin)
                    textVisible("Origin at the cedar gate.")
                    check(active().page == 0 && (active().sourceOffset ?: 0) == 0)
                    val (position, count) = folio()
                    clickAccessibilityNode(activity.getString(R.string.page_of_count, position.toString(), count))
                    click(R.string.original_pages)
                    val secondLabel = duplicates.last()
                    val printedChoice = "${secondLabel.label} · ${activity.getString(R.string.chapter_number, secondLabel.chapter + 1)} · ${secondLabel.chapterTitle}"
                    chooseVisibleReaderOption(printedChoice)
                    textVisible("The precise")
                    check(active().page == secondLabel.page && active().sourceOffset == secondLabel.targetOffset)
                }
            }
            withResumedTestBook("$title.epub", uniqueEpubFixture(asset), "OFF", ReaderLayout.SINGLE, targetText,
                restoreLegacyTextViewport = true) { activity ->
                val book = library.books().single { it.title == title }
                temporaryBooks.add(book.id)
                waitForReaderView(activity) { view ->
                    (view as? TextView)?.takeIf { it.isTextSelectable && it.text.contains("The precise") }?.let { true }
                }
                val legacyMark = library.highlights(book.id).single()
                val resumed = library.books().single { it.id == book.id }
                check(legacyMark.start > 0 && resumed.page == legacyMark.page && resumed.sourceOffset == legacyMark.start)
            }
            return "PASS: EPUB $originalCount to $enlargedCount measured pages, native illustration/styles/links, footnote, duplicate printed pages, canonical exchange, return history and legacy viewport resume$viewportSummary"
        } finally {
            library.close()
            val edit = preferences.edit()
            if (prior == null) edit.remove(size) else edit.putInt(size, prior)
            edit.commit()
            val folios = targetContext.getSharedPreferences("measured_folios", Context.MODE_PRIVATE).edit()
            temporaryBooks.forEach(folios::remove)
            folios.commit()
        }
    }

    private fun injectReaderPinch(activity: Activity, from: Float, to: Float, cancel: Boolean = false) {
        val bounds = Rect()
        lateinit var content: View
        runOnMainSync {
            val readerBody = MainActivity::class.java.getDeclaredField("readerBody").apply { isAccessible = true }
                .get(activity) as ViewGroup
            content = readerBody.getChildAt(0)
            val screen = IntArray(2).also(readerBody::getLocationOnScreen)
            bounds.set(screen[0], screen[1], screen[0] + readerBody.width, screen[1] + readerBody.height)
            check(activity.hasWindowFocus() && !bounds.isEmpty)
        }
        val downTime = SystemClock.uptimeMillis()
        val properties = Array(2) { index -> MotionEvent.PointerProperties().apply {
            id = index
            toolType = MotionEvent.TOOL_TYPE_FINGER
        } }
        fun send(action: Int, count: Int, span: Float) {
            val points = Array(2) { index -> MotionEvent.PointerCoords().apply {
                x = bounds.exactCenterX() + (if (index == 0) -1 else 1) * bounds.width() * span / 2
                y = bounds.top + bounds.height() * .42f
                pressure = 1f
                size = 1f
            } }
            val event = MotionEvent.obtain(downTime, SystemClock.uptimeMillis(), action, count, properties, points,
                0, 0, 1f, 1f, 0, 0, InputDevice.SOURCE_TOUCHSCREEN, 0)
            try { check(uiAutomation.injectInputEvent(event, true)) { "Pinch event $action was rejected" } }
            finally { event.recycle() }
        }
        val preferences = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val fontKey = ReaderDisplaySettings.FONT_SIZE_KEY
        val original = preferences.getInt(fontKey, -1)
        send(MotionEvent.ACTION_DOWN, 1, from)
        val secondPointer = 1 shl MotionEvent.ACTION_POINTER_INDEX_SHIFT
        send(MotionEvent.ACTION_POINTER_DOWN or secondPointer, 2, from)
        for (step in 1..9) {
            SystemClock.sleep(25)
            send(MotionEvent.ACTION_MOVE, 2, from + (to - from) * step / 9)
        }
        runOnMainSync {
            check(if (to > from) content.scaleX > 1.01f else content.scaleX < .99f) {
                "Two-finger gesture did not preview a text scale: ${content.scaleX}"
            }
        }
        check(preferences.getInt(fontKey, -1) == original) { "Pinch changed the saved size while touching the screen" }
        if (cancel) {
            send(MotionEvent.ACTION_CANCEL, 2, to)
            runOnMainSync { check(content.scaleX == 1f && content.scaleY == 1f) { "Canceled pinch left its preview" } }
        } else {
            send(MotionEvent.ACTION_POINTER_UP or secondPointer, 2, to)
            check(preferences.getInt(fontKey, -1) == original) { "Pinch committed before the last finger lifted" }
            send(MotionEvent.ACTION_UP, 1, to)
        }
        waitForIdleSync()
    }

    private fun tapPinchPrintedPage(activity: Activity, target: EpubPrintedPage) {
        val prefix = activity.getString(R.string.reader_source_section, "").trim()
        val folio = waitForReaderView(activity) {
            (it as? Button)?.takeIf { button -> button.text.startsWith(prefix) && button.isEnabled }
        }
        runOnMainSync { check(folio.performClick()) }
        chooseVisibleReaderOption(activity.getString(R.string.original_pages))
        val row = listOf(target.label, activity.getString(R.string.chapter_number, target.chapter + 1), target.chapterTitle)
            .filter(String::isNotBlank).joinToString(" · ")
        chooseVisibleReaderOption(row)
    }

    private fun verifyPinchVerticalRendering(activity: Activity, marker: String, fontSize: Int) {
        val script = """
            (() => {
                const scroll = document.querySelector('.vertical-scroll');
                const anchor = document.getElementById('${VERTICAL_READING_ANCHOR}');
                if (!scroll || !anchor) return null;
                const source = Array.from(document.querySelectorAll('[data-source]'))
                    .map(span => span.tagName === 'IMG' ? '\ufffc' : span.textContent).join('');
                const marker = ${JSONObject.quote(marker)};
                const bounds = scroll.getBoundingClientRect();
                const glyph = anchor.getBoundingClientRect();
                const style = getComputedStyle(anchor);
                const size = parseFloat(style.fontSize);
                const correctAnchor = source.indexOf(marker) === Number(anchor.dataset.source);
                const visible = glyph.right > bounds.left && glyph.left < bounds.right &&
                    glyph.bottom > bounds.top && glyph.top < bounds.bottom;
                if (correctAnchor && visible && size === $fontSize) anchor.style.backgroundColor = '#ff00c1';
                return [size, correctAnchor, visible, style.writingMode, glyph.left, glyph.right, bounds.left, bounds.right];
            })()
        """.trimIndent()
        var last = "unavailable"
        repeat(45) {
            val web = waitForReaderView(activity) { view ->
                (view as? android.webkit.WebView)?.takeIf { it.url?.contains("/vertical-scroll/") == true }
            }
            val ready = java.util.concurrent.CountDownLatch(1)
            runOnMainSync { web.evaluateJavascript(script) { last = it.orEmpty(); ready.countDown() } }
            if (ready.await(1, java.util.concurrent.TimeUnit.SECONDS)) {
                val state = runCatching { org.json.JSONArray(last) }.getOrNull()
                if (state != null && state.optDouble(0) == fontSize.toDouble() && state.optBoolean(1) &&
                    state.optBoolean(2) && state.optString(3) == "vertical-rl" && pinchProofIsPainted(web)) {
                    val unmarked = java.util.concurrent.CountDownLatch(1)
                    runOnMainSync {
                        web.evaluateJavascript("var anchor = document.getElementById('${VERTICAL_READING_ANCHOR}');" +
                            "if (anchor) anchor.style.removeProperty('background-color');") {
                            web.postVisualStateCallback(SystemClock.uptimeMillis(),
                                object : android.webkit.WebView.VisualStateCallback() {
                                    override fun onComplete(requestId: Long) { unmarked.countDown() }
                                })
                        }
                    }
                    check(unmarked.await(3, java.util.concurrent.TimeUnit.SECONDS)) { "Unmarked EPUB frame did not settle" }
                    repeat(16) {
                        SystemClock.sleep(80)
                        if (!pinchProofIsPainted(web)) return
                    }
                    error("QA glyph mark stayed on screen after being cleared")
                }
            }
            SystemClock.sleep(120)
        }
        error("Vertical EPUB did not paint the anchored glyph at ${fontSize}px: $last")
    }

    private fun pinchProofIsPainted(view: View): Boolean = viewContainsPaint(view) { color ->
        android.graphics.Color.red(color) > 245 && android.graphics.Color.green(color) < 12 &&
            android.graphics.Color.blue(color) in 179..217
    }

    private fun viewContainsPaint(view: View, matches: (Int) -> Boolean): Boolean {
        val bounds = Rect()
        runOnMainSync {
            if (view.isShown && view.isAttachedToWindow) {
                val screen = IntArray(2).also(view::getLocationOnScreen)
                bounds.set(screen[0], screen[1], screen[0] + view.width, screen[1] + view.height)
            }
        }
        if (bounds.isEmpty) return false
        val screenshot = uiAutomation.takeScreenshot() ?: return false
        try {
            if (!bounds.intersect(0, 0, screenshot.width, screenshot.height)) return false
            val row = IntArray(bounds.width())
            return (bounds.top until bounds.bottom).any { y ->
                screenshot.getPixels(row, 0, row.size, bounds.left, y, row.size, 1)
                row.any(matches)
            }
        } finally {
            screenshot.recycle()
        }
    }

    private fun savePinchFrame(name: String) {
        val screenshot = checkNotNull(uiAutomation.takeScreenshot())
        try {
            File(targetContext.cacheDir, name).outputStream().use { output ->
                check(screenshot.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, output))
            }
        } finally {
            screenshot.recycle()
        }
    }

    private fun verifyFlowableBodyPinch(format: String): String {
        val supported = listOf("txt", "horizontal", "vertical")
        val formats = if (format == "all") supported else listOf(format).also { check(format in supported) }
        val preferences = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val fontKey = ReaderDisplaySettings.FONT_SIZE_KEY
        val previousSize = preferences.all[fontKey] as? Int
        fun waitForSize(expected: Int) {
            repeat(60) {
                val size = preferences.getInt(fontKey, -1)
                if (size == expected) return
                SystemClock.sleep(100)
            }
            error("Pinch did not persist $expected sp (current ${preferences.getInt(fontKey, -1)} sp)")
        }
        try {
            return formats.joinToString("\n") { variant ->
                val initialSize = 21
                check(preferences.edit().putInt(fontKey, initialSize).commit())
                val plain = variant == "txt"
                val vertical = variant == "vertical"
                val title = when (variant) {
                    "txt" -> "Flowable Body Pinch QA"
                    "horizontal" -> "Harbor Authored Flow"
                    else -> "港の原書順序"
                }
                val txt = if (plain) buildString {
                    appendLine("Chapter 1: Begin the pinch fixture")
                    for (line in 1..150) {
                        appendLine("Harbor $line keeps an exact position on shelf $line. " +
                            "潮$line 來港灣，燈照著岸邊$line。📚 Light $line waits at pier $line.")
                    }
                } else ""
                val data = if (plain) txt.toByteArray() else uniqueEpubFixture("mobile-authored-flow-$variant.epub")
                val filename = if (plain) "$title.txt" else "$title.epub"
                var report = ""
                withResumedTestBook(filename, data, "OFF", if (plain) ReaderLayout.SINGLE else ReaderLayout.AUTO) { activity ->
                    Library(targetContext).use { library ->
                        val book = library.books().single { it.title == title }
                        fun active() = library.books().single { it.id == book.id }
                        val marker = if (vertical) "海図の部屋の原文標識。" else "Chart room exact interior anchor."
                        if (plain) {
                            multilingualFolio(activity, 1)
                            clickMultilingualControl(activity, R.string.next_page)
                            multilingualFolio(activity, 2)
                        } else NativeDocument.open(library.file(book), book).use { document ->
                            val target = (document as Epub).printedPages.single { it.label == "29" }
                            check(document.text(target.page).startsWith(marker, checkNotNull(target.targetOffset)))
                            tapPinchPrintedPage(activity, target)
                            var found = false
                            for (attempt in 0 until 45) {
                                val saved = active()
                                if (saved.page == target.page && saved.sourceOffset == target.targetOffset) {
                                    found = true
                                    break
                                }
                                SystemClock.sleep(100)
                            }
                            check(found) { "Original page 29 did not open ${target.page}:${target.targetOffset}" }
                        }
                        val initial = active()
                        val anchor = checkNotNull(initial.sourceOffset)
                        check(anchor > 0)
                        fun checkViewport(expectedSize: Int) {
                            var observed = "no selectable text laid out"
                            try {
                                if (vertical) verifyPinchVerticalRendering(activity, marker, expectedSize)
                                else waitForReaderView(activity) { view ->
                                    val field = (view as? TextView)?.takeIf { it.isTextSelectable }
                                        ?: return@waitForReaderView null
                                    val layout = field.layout ?: return@waitForReaderView null
                                    val contents = field.text.toString()
                                    val start = if (plain && contents.isNotEmpty()) {
                                        txt.indexOf(contents, (anchor - contents.length + 1).coerceAtLeast(0))
                                            .takeIf { it in 0..anchor } ?: -1
                                    } else -1
                                    val index = if (plain) anchor - start else contents.indexOf(marker)
                                    val expected = android.util.TypedValue.applyDimension(android.util.TypedValue.COMPLEX_UNIT_SP,
                                        expectedSize.toFloat(), field.resources.displayMetrics)
                                    val bounds = Rect()
                                    val hasBounds = field.getLocalVisibleRect(bounds)
                                    val validIndex = (!plain || start >= 0) && index in contents.indices
                                    val line = if (validIndex) layout.getLineForOffset(index) else -1
                                    // getLocalVisibleRect includes the view's own scroll offset.
                                    val top = if (validIndex) field.totalPaddingTop + layout.getLineTop(line) else -1
                                    val bottom = if (validIndex) field.totalPaddingTop + layout.getLineBottom(line) else -1
                                    val innerWidth = field.width - field.compoundPaddingLeft - field.compoundPaddingRight
                                    observed = "text ${field.textSize}px (expected ${expected}px), source $start..${start + contents.length}, " +
                                        "local anchor $index, visible $hasBounds/$bounds, scrollY ${field.scrollY}, " +
                                        "line $line/${layout.lineCount} at $top..$bottom, layout width ${layout.width}/$innerWidth, " +
                                        "compound padding ${field.compoundPaddingTop}/${field.compoundPaddingBottom}, begins ${contents.take(45)}"
                                    true.takeIf { validIndex && kotlin.math.abs(field.textSize - expected) < .5f &&
                                        hasBounds && top < bounds.bottom && bottom > bounds.top }
                                }
                            } catch (error: Exception) {
                                runCatching { savePinchFrame("body-pinch-$variant-${expectedSize}sp-failure.png") }
                                val current = active()
                                throw IllegalStateException("$variant at ${expectedSize}sp, expected ${initial.page}:$anchor, " +
                                    "stored ${current.page}:${current.sourceOffset}, $observed", error)
                            }
                            val current = active()
                            check(current.page == initial.page && current.sourceOffset == anchor) {
                                "$variant moved from ${initial.page}:$anchor to ${current.page}:${current.sourceOffset}"
                            }
                        }
                        checkViewport(initialSize)
                        injectReaderPinch(activity, .24f, .57f)
                        val enlarged = ReaderDisplaySettings.fontSizes.last
                        waitForSize(enlarged)
                        checkViewport(enlarged)
                        if (captureBodyPinch) savePinchFrame("body-pinch-$variant-${enlarged}sp.png")
                        injectReaderPinch(activity, .79f, .20f)
                        val reduced = ReaderDisplaySettings.fontSizes.first
                        waitForSize(reduced)
                        checkViewport(reduced)
                        injectReaderPinch(activity, .24f, .57f, cancel = true)
                        SystemClock.sleep(300)
                        check(preferences.getInt(fontKey, -1) == reduced) { "Canceled $variant pinch changed the saved size" }
                        checkViewport(reduced)
                        report = "PASS: $variant flowable body pinch $initialSize → $enlarged → $reduced sp, " +
                            "rendered source ${initial.page}:$anchor and rolled back canceled pinch"
                    }
                }
                report
            }
        } finally {
            val edit = preferences.edit()
            if (previousSize == null) edit.remove(fontKey) else edit.putInt(fontKey, previousSize)
            check(edit.commit())
        }
    }


    private fun verifyAuthoredParagraphDirections(): String {
        val expected = listOf(
            "SeaReader B12 مرحبًا." to -1,
            "مرحبا من اليسار." to 1,
            "Natural English direction." to 1,
            "النص من القسم." to 1,
            "Right within a left section." to -1,
            "هذا سطر ذو نمط." to 1,
            "Ends in the inherited direction." to -1
        )
        val variants = listOf(
            "Flowing" to "mobile-epub-paragraph-direction.epub",
            "Mixed" to "mobile-epub-mixed-paragraph-direction.epub",
        )
        for ((variant, asset) in variants) {
            val fixture = context.assets.open(asset).use { it.readBytes() }
            var source = ""
            withResumedTestBook("$variant Authored Paragraph Direction QA.epub", fixture, "OFF", ReaderLayout.SINGLE,
                prepare = { library, book ->
                    NativeDocument.open(library.file(book), book).use { document ->
                        val publication = document as Epub
                        check((publication.screenText == null) == (variant == "Mixed"))
                        source = publication.text(0).trimEnd('\r', '\n')
                    }
                }) { activity ->
                val leaf = waitForReaderView(activity, "$variant authored EPUB paragraphs with native layout") { view ->
                    (view as? ReaderTextBlock)?.takeIf {
                        it.isTextSelectable && expected.all { (label, _) -> label in it.text } && it.layout != null
                    }
                }
                val english = "Natural English direction."
                val node = waitForAccessibilityNode(english) { it.isVisibleToUser && it.text?.contains(english) == true }
                val spoken = checkNotNull(node.text as? Spanned)
                val englishStart = spoken.indexOf(english)
                val englishEnd = englishStart + english.length
                val englishSpans = spoken.getSpans(englishStart, englishEnd, LocaleSpan::class.java)
                check(englishSpans.singleOrNull()?.locales?.get(0)?.toLanguageTag() == "en") {
                    "$variant English quotation did not have its own accessibility language"
                }
                val arabicStart = spoken.indexOf(expected.first().first)
                check(spoken.getSpans(arabicStart, arabicStart + 1, LocaleSpan::class.java)
                    .singleOrNull()?.locales?.get(0)?.toLanguageTag() == "ar") {
                    "$variant Arabic paragraph did not retain its accessibility language"
                }
                runOnMainSync {
                    val layout = checkNotNull(leaf.layout)
                    check(leaf.sourceText.toString().trimEnd('\r', '\n') == source) {
                        "$variant EPUB native reader replaced the original text"
                    }
                    for ((label, direction) in expected) {
                        val index = leaf.text.indexOf(label)
                        val line = layout.getLineForOffset(index)
                        val actual = layout.getParagraphDirection(line)
                        check(actual == direction) { "$variant EPUB paragraph '$label' had direction $actual, expected $direction" }
                        check(leaf.sourceOffset(index) == source.indexOf(label)) {
                            "Display direction changed the original UTF-16 offset of '$label'"
                        }
                    }
                    check(leaf.requestFocus())
                    val end = leaf.layoutOffset(source.length)
                    Selection.setSelection(leaf.text as Spannable, 0, end)
                    check(leaf.onTextContextMenuItem(android.R.id.copy))
                    val copied = activity.getSystemService(ClipboardManager::class.java).primaryClip?.getItemAt(0)?.text
                    check(copied?.toString() == source) { "$variant EPUB copy changed the original text: $copied" }
                }
            }
        }
        return "PASS: seven authored EPUB paragraph directions in both flowing and mixed books with exact UTF-16 offsets and clipboard text; Arabic and English accessibility languages preserved"
    }

    private fun verifyMeasuredParagraphDirection(): String {
        val arabic = "هذه بداية الفقرة العربية."
        val latin = "SeaReader B12"
        val paragraph = "$arabic " + "$latin beside the harbor. ".repeat(750)
        val nextParagraph = "This independent English paragraph starts at the left edge."
        val epub = uniqueEpubFixture("multilingual/ar-rtl.epub") { path, data ->
            if (path == "EPUB/chapter-1.xhtml") {
                """<html xmlns="http://www.w3.org/1999/xhtml"><head><title>Bidi</title></head><body>
                    <p>$paragraph</p><p>$nextParagraph</p></body></html>""".toByteArray()
            } else if (path == "EPUB/package.opf") {
                data.toString(Charsets.UTF_8).replace("يوميات الميناء", "Bidi continuation QA").toByteArray()
            } else data
        }
        val txt = "$paragraph\n$nextParagraph".toByteArray()
        for ((format, data) in listOf("TXT" to txt, "EPUB" to epub)) {
            withResumedTestBook("Bidi continuation QA.${format.lowercase()}", data, "OFF", ReaderLayout.SINGLE) { activity ->
                multilingualText(activity, arabic, verifyArabic = true)
                check(multilingualFolio(activity, 1).second > 2)
                clickMultilingualControl(activity, R.string.reading_tools)
                clickMultilingualControl(activity, R.string.next_page)
                multilingualFolio(activity, 2)
                val geometry = multilingualText(activity, latin, verifyArabic = true)
                val leaf = waitForReaderView(activity) { view ->
                    (view as? TextView)?.takeIf { it.isTextSelectable && latin in it.text }
                }
                runOnMainSync {
                    val text = leaf.text.toString().trimStart('\u200e', '\u200f')
                    check(text.first().isLetter() && text.first().code < 128) { "$format continuation starts: ${text.take(28)}" }
                    val sample = text.take(32)
                    check(leaf.requestFocus())
                    Selection.setSelection(leaf.text as Spannable, 0, sample.length + leaf.length() - text.length)
                    check(leaf.onTextContextMenuItem(android.R.id.copy))
                    val copied = activity.getSystemService(ClipboardManager::class.java).primaryClip?.getItemAt(0)?.text
                    check(copied?.toString() == sample) { "$format continuation changed copied text: $copied" }
                }
                findMultilingualEnding(activity, nextParagraph)
                waitForReaderView(activity, "$format independent English paragraph") { view ->
                    val field = view as? TextView ?: return@waitForReaderView null
                    val at = field.text.indexOf(nextParagraph)
                    val layout = field.layout ?: return@waitForReaderView null
                    if (!field.isTextSelectable || at < 0) return@waitForReaderView null
                    val line = layout.getLineForOffset(at)
                    check(layout.getParagraphDirection(line) == 1 && kotlin.math.abs(layout.getLineLeft(line)) <= 1f) {
                        "$format following English paragraph did not retain its own left-to-right direction"
                    }
                    true
                }
                sendStatus(1, Bundle().apply { putString("stream", "\nPASS: $format retained the Arabic paragraph base on a Latin-starting screen$geometry\n") })
            }
        }
        return "PASS: measured paragraph direction across pages for TXT and EPUB"
    }

    private fun verifyMeasuredTextPages(): String {
        val source = buildString {
            appendLine("Chapter 1: Harbor entrance")
            for (index in 1..162) {
                if (index == 82) appendLine("Chapter 2: Harbor departure")
                append("Harbor paragraph $index. ")
                repeat(4) { append("潮來潮往，港灣的燈照著岸邊。📚 Harbor lanterns. ") }
                appendLine()
            }
            append("Last Harbor Marker ${UUID.randomUUID()}")
        }
        val anchor = source.indexOf("Harbor paragraph 35")
        fun index(width: Int, height: Int): MeasuredTextPages {
            val updates = mutableListOf<MeasuredTextPages>()
            MeasuredTextPages.measure(source, TextPaint().apply { textSize = 28f }, width, height, 6f, anchor, updates::add)
            val pages = updates.last()
            check(pages.isComplete && pages.start(0) == 0 && pages.end(pages.count - 1) == source.length)
            check(updates.dropLast(1).all { !it.isComplete && it.pageAt(anchor) != null })
            check(updates.size > 1)
            for (page in 0 until pages.count) {
                check(pages.start(page) < pages.end(page))
                check(!source[pages.start(page)].isLowSurrogate())
                check(pages.pageAt(pages.start(page)) == page)
                check(pages.pageAt(pages.end(page) - 1) == page)
            }
            return pages
        }
        check(index(320, 230).count > index(610, 690).count)

        val name = "Measured TXT Harbor QA.txt"
        val title = name.substringBeforeLast('.')
        val preferences = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val sizeKey = ReaderDisplaySettings.FONT_SIZE_KEY
        val previousSize = preferences.all[sizeKey] as? Int
        val folios = targetContext.getSharedPreferences("measured_folios", Context.MODE_PRIVATE)
        var testBookId: String? = null
        try {
            check(preferences.edit().putInt(sizeKey, 21).commit())
            var originalCount = 0
            var enlargedCount = 0
            withResumedTestBook(name, source.toByteArray(), "OFF", ReaderLayout.SINGLE) { activity ->
                fun click(label: String) {
                    val node = waitForAccessibilityNode(label) { it.isClickable && it.isEnabled }
                    check(node.performAction(AccessibilityNodeInfo.ACTION_CLICK)) { label }
                }
                fun folio(predicate: (Int, Int) -> Boolean = { _, _ -> true }): Pair<Int, Int> = waitForReaderView(activity) { view ->
                    val text = (view as? TextView)?.text ?: return@waitForReaderView null
                    val match = Regex("^(\\d+) / (\\d+)").find(text) ?: return@waitForReaderView null
                    val (page, count) = match.destructured
                    (page.toInt() to count.toInt()).takeIf { predicate(it.first, it.second) }
                }
                fun bodyContains(anchor: Int) = waitForReaderView(activity) { view ->
                    if (view !is TextView || !view.isTextSelectable || view.length() == 0) return@waitForReaderView null
                    val displayed = view.text.toString()
                    val first = if (anchor == source.lastIndex && source.endsWith(displayed)) source.length - displayed.length
                        else source.indexOf(displayed)
                    if (first < 0 || anchor !in first until first + view.length() || view.layout == null) return@waitForReaderView null
                    val room = view.height - view.totalPaddingTop - view.totalPaddingBottom
                    check(view.layout.getLineBottom(view.layout.lineCount - 1) <= room) {
                        "Measured text clips at the bottom: ${view.layout.height} px in $room px"
                    }
                    true
                }
                waitForAccessibilityNode("Chapter 1: Harbor entrance") { it.text?.contains("Harbor paragraph 1.") == true }
                originalCount = folio { page, count -> page == 1 && count > 4 }.second
                Library(targetContext).use { library ->
                    val book = library.books().single { it.title == title }
                    testBookId = book.id
                    fun saved() = library.books().single { it.id == book.id }
                    NativeDocument.open(library.file(book), book).use { document ->
                        val boundary = checkNotNull(document.sourceOffset(1))
                        val lower = boundary - 10
                        val upper = boundary + 10
                        val selection = document.textHighlightSegments(lower, upper)
                        check(selection.map(TextHighlight::page) == listOf(0, 1))
                        check(selection.joinToString("") { it.quote } == source.substring(lower, upper))
                        library.saveTextSelection(book.id, selection)
                        val entry = library.highlightEntries(book.id).single()
                        check(entry.segments == selection && entry.groupId != null)
                        library.deleteHighlightEntry(book.id, entry)

                        selectPaintedThumbnail(activity, 1, originalCount, 2)
                        folio { page, _ -> page == 2 }
                        val second = checkNotNull(saved().sourceOffset)
                        check(second > 0 && saved().page == document.pageAtOffset(second))
                        bodyContains(second)

                        click(activity.getString(R.string.reading_tools))
                        click(activity.getString(R.string.layout))
                        click(activity.getString(R.string.text_size))
                        chooseVisibleReaderOption("36 sp")
                        enlargedCount = folio { _, count -> count > originalCount }.second
                        check(saved().sourceOffset == second)
                        bodyContains(second)

                        val folioText = activity.getString(R.string.page_of_count, folio().first.toString(), enlargedCount)
                        click(folioText)
                        val number = waitForAccessibilityNode(activity.getString(R.string.page_number)) { it.isEditable }
                        check(number.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                            putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, enlargedCount.toString())
                        }))
                        click(activity.getString(R.string.go))
                        folio { page, count -> page == count && count == enlargedCount }
                        bodyContains(source.lastIndex)
                        val last = checkNotNull(saved().sourceOffset)
                        check(last > second && saved().page == document.pageAtOffset(last))
                        click(activity.getString(R.string.return_to_origin))
                        folio { page, count -> page < count && count == enlargedCount }
                        check(saved().sourceOffset == second)
                        bodyContains(second)
                    }
                }
            }
            val line = "Harbor lanterns guide the ferry past the harbor entrance.\n"
            val sample = line.repeat(14 * 1024 * 1024 / line.length)
            val started = SystemClock.elapsedRealtime()
            var firstPageTime: Long? = null
            var totalPages = 0
            MeasuredTextPages.measure(sample, TextPaint().apply { textSize = 28f }, 540, 810, 6f, 0) { pages ->
                if (firstPageTime == null) firstPageTime = SystemClock.elapsedRealtime() - started
                if (pages.isComplete) totalPages = pages.count
            }
            check(totalPages > 1000)
            val elapsed = SystemClock.elapsedRealtime() - started
            return "PASS: measured ranges cover TXT and preserve UTF-16 anchors; native text size changed $originalCount to $enlargedCount pages; display page picker, return history and cross-canonical marks retained source positions. Synthetic 14 MiB: first pages ${firstPageTime}ms, $totalPages pages in ${elapsed}ms."
        } finally {
            val edit = preferences.edit()
            if (previousSize == null) edit.remove(sizeKey) else edit.putInt(sizeKey, previousSize)
            edit.commit()
            testBookId?.let { folios.edit().remove(it).commit() }
        }
    }

    private fun verifyLargeTextPagination(folder: File, report: (String) -> Unit = {
        android.util.Log.i("SeaReaderTest", it)
    }) {
        val size = 14 * 1024 * 1024
        val file = File(folder, "large.txt")
        for (multiline in listOf(true, false)) {
            val unit = if (multiline) "text content ".repeat(8) + "\n" else "x".repeat(4096)
            val firstHeading = if (multiline) "Chapter 1: First\n" else ""
            val lastHeading = if (multiline) "\nChapter 2: Last\nEND" else "END"
            file.bufferedWriter().use { writer ->
                writer.write(firstHeading)
                repeat(size / unit.length) { writer.write(unit) }
                writer.write(lastHeading)
            }
            val start = SystemClock.elapsedRealtime()
            NativeDocument.open(file, initialTextPages = 6).use { document ->
                check(document.pageCount == 6 && document.textPaginationPending)
                val prefix = (0 until 6).map(document::text)
                check(prefix.all { !it.isNullOrEmpty() })
                val firstTime = SystemClock.elapsedRealtime() - start
                val complete = checkNotNull(document.finishTextPagination())
                check(document.pageCount == 6)
                complete()
                val completeTime = SystemClock.elapsedRealtime() - start
                check(!document.textPaginationPending && document.pageCount > 10_000)
                check((0 until 6).map(document::text) == prefix)
                val last = document.pageCount - 1
                check(document.text(last)?.endsWith("END") == true)
                check(document.pageAtOffset(checkNotNull(document.sourceOffset(last))) == last)
                if (multiline) {
                    check(document.navigationContents.map { it.title } == listOf("Chapter 1: First", "Chapter 2: Last"))
                    val heading = document.navigationContents.last()
                    check(document.text(heading.page)?.contains(heading.title) == true)
                }
                report("TXT 14 MiB multiline=$multiline: prefix ${firstTime} ms, stable index ${completeTime} ms")
            }
        }
    }

    private fun verifyCrossPageSearch(folder: File) {
        val term = "Tide🌊Ledger"
        val prefix = "x".repeat(1296)
        val body = prefix + term + " TailMarker"
        val txt = File(folder, "search-boundary.txt").apply { writeText(body) }
        val epub = File(folder, "search-boundary.epub").apply {
            writeBytes(uniqueEpubFixture("mobile-epub-links.epub") { path, bytes ->
                when (path) {
                    "EPUB/chapter-1.xhtml" -> "<html><body><p>$body</p></body></html>".toByteArray()
                    "EPUB/chapter-2.xhtml" -> "<html><body><p>NextChapter</p></body></html>".toByteArray()
                    else -> bytes
                }
            })
        }
        for (file in listOf(txt, epub)) {
            NativeDocument.open(file).use { document ->
                check(document.text(0)?.endsWith("Tide") == true)
                check(document.text(1)?.startsWith("🌊Ledger") == true)
                val hit = ReaderOcr.search(document, emptyMap(), "tide🌊ledger").single()
                check(hit.page == 0 && hit.offset == prefix.length)
                check("$term TailMarker" in hit.excerpt && "NextChapter" !in hit.excerpt)
                val match = ReaderOcr.textMatch(document, hit, "tide🌊ledger")
                check(match.map { it.page } == listOf(0, 1))
                check(match.map { it.quote } == listOf("Tide", "🌊Ledger"))
                check(match.all { it.matches(checkNotNull(document.text(it.page))) })
                check(ReaderOcr.textMatch(document, hit, "wrong").isEmpty())
                check(ReaderOcr.textMatch(document, hit.copy(fromOcr = true), term).isEmpty())
                check(ReaderOcr.search(document, emptyMap(), "TailMarker").single().page == 1)
                check(ReaderOcr.search(document, emptyMap(), "TailMarkerNextChapter").isEmpty())
            }
        }
    }

    private fun verifyCanonicalSearch(folder: File) {
        val accent = "e\u0301"
        val body = "a".repeat(1299) + "x" + accent + " at the harbor"
        val txt = File(folder, "canonical-search.txt").apply { writeText(body) }
        val epub = File(folder, "canonical-search.epub").apply {
            writeBytes(uniqueEpubFixture("mobile-epub-links.epub") { path, bytes ->
                when (path) {
                    "EPUB/chapter-1.xhtml" -> "<html><body><p>$body</p></body></html>".toByteArray()
                    "EPUB/chapter-2.xhtml" -> "<html><body><p>Next chapter</p></body></html>".toByteArray()
                    else -> bytes
                }
            })
        }
        for (file in listOf(txt, epub)) {
            NativeDocument.open(file).use { document ->
                check(document.text(0)?.endsWith("x") == true)
                check(document.text(1)?.startsWith(accent) == true)
                check(ReaderOcr.search(document, emptyMap(), "xe").isEmpty())
                val hit = ReaderOcr.search(document, emptyMap(), "XÉ").single()
                check(hit.page == 0 && hit.offset == 1299)
                check("x$accent at the harbor" in hit.excerpt && "Next chapter" !in hit.excerpt)
                val marks = ReaderOcr.textMatch(document, hit, "XÉ")
                check(marks.map { it.page to it.quote } == listOf(0 to "x", 1 to accent))
                check(ReaderOcr.textMatch(document, hit, "xe").isEmpty())
                check(ReaderOcr.search(document, mapOf(0 to "x$accent"), "XÉ").single().fromOcr.not())
            }
        }
    }

    private fun verifyTextSearchBatches(folder: File) {
        val term = "Q"
        val limit = AndroidPdfSearch.LIMIT
        val file = File(folder, "search-batches.txt").apply { writeText("q ".repeat(limit + 5)) }
        NativeDocument.open(file).use { document ->
            val recognized = mapOf(0 to "Q in OCR")
            val first = ReaderOcr.searchBatch(document, recognized, term)
            val next = checkNotNull(first.next)
            val last = ReaderOcr.searchBatch(document, recognized, term, next)
            check(first.hits.size == limit && last.hits.size == 5 && last.next == null)
            check((first.hits + last.hits).map { it.offset } == (0 until limit + 5).map { it * 2 })
            check((first.hits + last.hits).all { it.page == 0 && !it.fromOcr })
        }
    }

    private fun verifyLargeMultilingualText(folder: File) {
        val file = File(folder, "large-multilingual.txt")
        val unit = "夜港潮声　東京灯台 < 海岸𠮷。".repeat(8) + "\r\n"
        val first = "Chapter 1: 夜港\r\n"
        val last = "Chapter 2: 東京\r\n末尾𠮷"
        for (encoding in listOf(TextEncoding.UTF8, TextEncoding.GB18030, TextEncoding.UTF16LE)) {
            val charset = encoding.charset
            val repetitions = (14 * 1024 * 1024) / unit.toByteArray(charset).size
            file.bufferedWriter(charset).use { writer ->
                if (encoding == TextEncoding.UTF16LE) writer.write("\uFEFF")
                writer.write(first)
                repeat(repetitions) { writer.write(unit) }
                writer.write(last)
            }
            val expectedOffset = first.length + repetitions * unit.length
            NativeDocument.open(file, initialTextPages = 6).use { document ->
                check(document.textEncoding.equals(charset.name(), ignoreCase = true)) { document.textEncoding.orEmpty() }
                check(document.pageCount == 6 && document.textPaginationPending)
                check(document.text(0)?.startsWith(first + unit) == true)
                checkNotNull(document.finishTextPagination()).invoke()
                val heading = document.navigationContents.last()
                check(heading.title == "Chapter 2: 東京") { heading }
                check(document.pageAtOffset(expectedOffset) == heading.page)
                val pageStart = checkNotNull(document.sourceOffset(heading.page))
                val pageText = checkNotNull(document.text(heading.page))
                check(pageStart + pageText.indexOf(heading.title) == expectedOffset)
                check(document.text(document.pageCount - 1)?.endsWith("末尾𠮷") == true)
                android.util.Log.i("SeaReaderTest", "Multilingual TXT ${charset.name()}: ${file.length()} bytes, ${document.pageCount} pages")
            }
        }
    }

    private fun verifyCjkTextDirectory(folder: File) {
        val headings = listOf("引子", "第　一 巻　夜の港", "第２話 潮騒", "第三節 月明かり",
            "第貳編帰港", "第十萬話 重逢", "番外：港の灯")
        val source = headings.joinToString("\r\n" + "叙事文字と潮の音📖。".repeat(165) + "\r\n  ") +
            "\r\n第二話的內容另見附錄。\r\n第３章 主要介紹潮水。"
        val file = File(folder, "cjk-directory.txt")
        file.writeText(source)
        NativeDocument.open(file).use { document ->
            val directory = document.navigationContents
            check(directory.map { it.title } == headings) { directory }
            check(directory.map { it.depth } == listOf(0, 0, 1, 2, 1, 1, 1)) { directory }
            for (entry in directory) {
                val offset = checkNotNull(document.sourceOffset(entry.page)) + (entry.offset ?: 0)
                check(offset == source.indexOf(entry.title)) { entry }
            }
        }
        withResumedTestBook(file.name, source.toByteArray(), "OFF", ReaderLayout.SINGLE) { activity ->
            multilingualText(activity, headings.first())
            clickMultilingualControl(activity, R.string.reading_tools)
            clickMultilingualControl(activity, R.string.contents)
            chooseVisibleReaderOption("　" + headings[2])
            multilingualText(activity, headings[2])
            clickMultilingualControl(activity, R.string.return_to_origin)
            multilingualFolio(activity, 1)
            multilingualText(activity, headings.first())
        }
    }

    private fun verifyPrintedTextDirectory(folder: File) {
        val first = "Chapter 1: The Harbor"
        val second = "Chapter 2: The Lantern"
        val section = "Section IV: The Pier"
        val volume = "Book ２: The Crossing"
        val chapter = "Chapter ix: The Island"
        val front = "目次\r\n$first\r\n$second\r\nChapter 3 .... 20\r\n"
        val bridge = "本文をここから読む。📖\r\n".repeat(120)
        val source = front + bridge + "  ## $first ##\r\n" + bridge +
            "  $second\r\n$section\r\nChapter 4: https://example.invalid/\r\n  $second\r\n" +
            "Chapter IIV: Broken number\r\nChapter 8 describes the crossing.\r\n" +
            "Epilogue starts here in the original.\r\n$volume\r\n$chapter"
        val file = File(folder, "printed-directory.txt").apply { writeText(source) }
        NativeDocument.open(file).use { document ->
            val entries = document.navigationContents
            check(entries.map { it.title } == listOf(first, second, section, second, volume, chapter)) { entries }
            check(entries.map { it.depth } == listOf(0, 0, 1, 0, 0, 1)) { entries }
            val expected = listOf(source.indexOf("## $first"), source.indexOf(second, front.length),
                source.indexOf(section), source.lastIndexOf(second), source.indexOf(volume), source.indexOf(chapter))
            check(entries.map { checkNotNull(document.sourceOffset(it.page)) + (it.offset ?: 0) } == expected)
        }
        withResumedTestBook(file.name, source.toByteArray(), "OFF", ReaderLayout.SINGLE) { activity ->
            multilingualText(activity, "目次")
            clickMultilingualControl(activity, R.string.reading_tools)
            clickMultilingualControl(activity, R.string.contents)
            chooseVisibleReaderOption(first)
            check(multilingualFolio(activity).first > 1)
            multilingualText(activity, "## $first ##")
            clickMultilingualControl(activity, R.string.return_to_origin)
            multilingualFolio(activity, 1)
            multilingualText(activity, "目次")
        }
    }

    private fun verifyLocalizedPrintedTextDirectories(folder: File) {
        val samples = listOf(
            Triple("목차", "제1장 새벽 안개", "제２장 돌아오는 배"),
            Triple("جدول المحتويات", "الفصل الأول: ضباب الصباح", "الفصل الثاني: مصباح المساء")
        )
        for ((index, sample) in samples.withIndex()) {
            val (label, first, second) = sample
            val front = "$label\r\n$first\r\n$second\r\n"
            val bridge = "📖 النص هنا. 책의 본문입니다.\r\n".repeat(100)
            val bodyHeading = "## $first ##"
            val source = front + bridge + "  $bodyHeading\r\n" + bridge + second
            val file = File(folder, "localized-printed-directory-$index.txt").apply { writeText(source) }
            NativeDocument.open(file).use { document ->
                val entries = document.navigationContents
                check(entries.map { it.title } == listOf(first, second)) { entries }
                val offsets = entries.map { checkNotNull(document.sourceOffset(it.page)) + (it.offset ?: 0) }
                check(offsets == listOf(source.indexOf(bodyHeading), source.lastIndexOf(second))) { offsets }
            }
            withResumedTestBook(file.name, source.toByteArray(), "OFF", ReaderLayout.SINGLE) { activity ->
                multilingualText(activity, label)
                clickMultilingualControl(activity, R.string.reading_tools)
                clickMultilingualControl(activity, R.string.contents)
                chooseVisibleReaderOption(first)
                check(multilingualFolio(activity).first > 1)
                multilingualText(activity, bodyHeading)
                clickMultilingualControl(activity, R.string.return_to_origin)
                multilingualFolio(activity, 1)
                multilingualText(activity, label)
            }
        }
    }

    private fun verifyLargeTextEncodingRemap(folder: File) {
        val file = File(folder, "large-charset-remap.txt")
        val repetitions = 7 * 1024 * 1024 / 2
        val block = byteArrayOf(0xe9.toByte(), 'Z'.code.toByte())
        file.outputStream().buffered().use { output ->
            repeat(repetitions) { output.write(block) }
            output.write("END".toByteArray())
        }
        NativeDocument.open(file, encodingOverride = TextEncoding.WINDOWS1252).use { west ->
            NativeDocument.open(file, encodingOverride = TextEncoding.GB18030).use { gb ->
                val tail = repetitions * 2
                check(gb.remapTextOffset(west, tail) == repetitions)
                check(gb.remapTextOffset(west, tail - 1) == repetitions - 1)
                check(gb.remapTextOffset(west, tail - 1, roundUp = true) == repetitions)
                check(west.remapTextOffset(gb, repetitions) == tail)
            }
        }
        file.writeBytes(byteArrayOf(0xef.toByte(), 0xbb.toByte(), 0xbf.toByte()) + "夜港END".toByteArray())
        NativeDocument.open(file, encodingOverride = TextEncoding.UTF8).use { utf8 ->
            NativeDocument.open(file, encodingOverride = TextEncoding.WINDOWS1252).use { west ->
                check(west.remapTextOffset(utf8, 2) == 9)
                check(utf8.remapTextOffset(west, 9) == 2)
            }
        }
    }

    private fun verifyFixedPageZoom(activity: Activity) {
        val image = android.graphics.Bitmap.createBitmap(800, 1200, android.graphics.Bitmap.Config.ARGB_8888)
        var zoom = 1f
        val detailWidths = mutableListOf<Int>()
        val page = FixedPageView(activity, image, false, zoom, { _, scale -> zoom = scale }) { _, width ->
            detailWidths.add(width)
        }
        activity.setContentView(page)
        val widthSpec = android.view.View.MeasureSpec.makeMeasureSpec(800, android.view.View.MeasureSpec.EXACTLY)
        val heightSpec = android.view.View.MeasureSpec.makeMeasureSpec(1200, android.view.View.MeasureSpec.EXACTLY)
        page.measure(widthSpec, heightSpec)
        page.layout(0, 0, 800, 1200)

        fun pinch(target: android.view.View, from: Float, to: Float) {
            val start = SystemClock.uptimeMillis()
            val properties = Array(2) { id -> android.view.MotionEvent.PointerProperties().apply {
                this.id = id
                toolType = android.view.MotionEvent.TOOL_TYPE_FINGER
            } }
            fun event(action: Int, count: Int, span: Float, time: Long) {
                val points = Array(2) { index -> android.view.MotionEvent.PointerCoords().apply {
                    x = 400f + (if (index == 0) -span else span) / 2
                    y = 600f
                    pressure = 1f
                    size = 1f
                } }
                val motion = android.view.MotionEvent.obtain(start, start + time, action, count,
                    properties, points, 0, 0, 1f, 1f, 0, 0, android.view.InputDevice.SOURCE_TOUCHSCREEN, 0)
                try { target.dispatchTouchEvent(motion) } finally { motion.recycle() }
            }
            event(android.view.MotionEvent.ACTION_DOWN, 1, from, 0)
            event(android.view.MotionEvent.ACTION_POINTER_DOWN or (1 shl android.view.MotionEvent.ACTION_POINTER_INDEX_SHIFT), 2, from, 16)
            for (step in 1..6) event(android.view.MotionEvent.ACTION_MOVE, 2, from + (to - from) * step / 6, 16L + step * 16)
            event(android.view.MotionEvent.ACTION_POINTER_UP or (1 shl android.view.MotionEvent.ACTION_POINTER_INDEX_SHIFT), 2, to, 130)
            event(android.view.MotionEvent.ACTION_UP, 1, to, 145)
        }

        pinch(page, 300f, 590f)
        check(zoom > 1f && detailWidths.size == 1) { "First pinch: $zoom $detailWidths" }
        val first = zoom
        pinch(page, 300f, 700f)
        check(zoom > first && zoom <= 3f && detailWidths.size == 2) { "Second pinch: $zoom $detailWidths" }
        val anchor = PointF(.35f, .6f)
        page.restoreCenter(anchor)
        fun checkCenter(view: FixedPageView) {
            val restored = checkNotNull(view.captureCenter())
            check(kotlin.math.abs(restored.x - anchor.x) < .001f && kotlin.math.abs(restored.y - anchor.y) < .001f)
        }
        checkCenter(page)
        val viewport = FixedReaderViewport(zoom, mapOf(2 to checkNotNull(page.captureCenter())), .25f)
        val saved = android.os.Parcel.obtain()
        try {
            saved.writeBundle(viewport.save())
            saved.setDataPosition(0)
            check(FixedReaderViewport.restore(saved.readBundle(null)) == viewport)
        } finally {
            saved.recycle()
        }
        val rebuilt = FixedPageView(activity, image, false, zoom, { _, _ -> }) { _, _ -> }
        rebuilt.restoreCenter(checkNotNull(page.captureCenter()))
        rebuilt.measure(widthSpec, heightSpec)
        rebuilt.layout(0, 0, 800, 1200)
        checkCenter(rebuilt)
        val refined = android.graphics.Bitmap.createBitmap(1600, 2400, android.graphics.Bitmap.Config.ARGB_8888)
        page.installDetail(refined, detailWidths.first())
        checkCenter(page)
        val values = FloatArray(9)
        page.imageMatrix.getValues(values)
        check(kotlin.math.abs(values[android.graphics.Matrix.MSCALE_X] * 2 - zoom) < 0.01f)
        page.setZoom(10f)
        page.imageMatrix.getValues(values)
        check(kotlin.math.abs(values[android.graphics.Matrix.MSCALE_X] * 2 - 3f) < 0.01f)
        page.setZoom(0f)
        page.imageMatrix.getValues(values)
        check(kotlin.math.abs(values[android.graphics.Matrix.MSCALE_X] * 2 - .5f) < 0.01f)
        verifyFixedPageAccessibility(page)
        val web = FixedPublicationWebView(activity,
            EpubFixedSheet("chapter.xhtml", 800.0, 1200.0, null, false, false), 0,
            "https://seareader-publication.invalid/chapter.xhtml")
        var publicationZoom = 1f
        var scrolledBook = 0
        val publication = FixedPublicationView(activity, web, publicationZoom, { scrolledBook += it }) { _, scale ->
            publicationZoom = scale
        }
        publication.addView(web, android.widget.FrameLayout.LayoutParams(-1, -1))
        activity.setContentView(publication)
        publication.measure(widthSpec, heightSpec)
        publication.layout(0, 0, 800, 1200)
        pinch(publication, 300f, 590f)
        val firstPublicationZoom = publicationZoom
        check(firstPublicationZoom > 1f && web.scaleX == firstPublicationZoom)
        pinch(publication, 300f, 700f)
        check(publicationZoom > firstPublicationZoom && web.scaleX <= FixedPageView.MAX_ZOOM)
        publication.setZoom(0f)
        check(web.scaleX == FixedPageView.MIN_ZOOM && web.translationX == 0f && web.translationY == 0f)
        publication.setZoom(1f)
        check(web.scaleX == 1f)
        publication.setZoom(1.5f)
        val dragStart = SystemClock.uptimeMillis()
        fun drag(action: Int, y: Float, delay: Long) {
            val event = android.view.MotionEvent.obtain(dragStart, dragStart + delay, action, 400f, y, 0)
            try { publication.dispatchTouchEvent(event) } finally { event.recycle() }
        }
        drag(android.view.MotionEvent.ACTION_DOWN, 800f, 0)
        drag(android.view.MotionEvent.ACTION_MOVE, 700f, 40)
        check(web.translationY == -100f && scrolledBook == 0)
        drag(android.view.MotionEvent.ACTION_MOVE, 300f, 100)
        check(web.translationY == -300f && scrolledBook == 200)
        drag(android.view.MotionEvent.ACTION_UP, 300f, 140)
        publication.setZoom(1f)
        check(web.translationY == 0f && scrolledBook == 200)

        val wide = android.graphics.Bitmap.createBitmap(800, 400, android.graphics.Bitmap.Config.ARGB_8888)
        val widthFit = FixedPageView(activity, wide, false, 1f, { _, _ -> }) { _, _ -> }
        check(widthFit.fitWidthZoom() == null)
        widthFit.layout(0, 0, 800, 200)
        check(widthFit.fitWidthZoom() == 2f)
        widthFit.setZoom(checkNotNull(widthFit.fitWidthZoom()))
        widthFit.imageMatrix.getValues(values)
        check(values[android.graphics.Matrix.MSCALE_X] == 1f)
        widthFit.layout(0, 0, 800, 100)
        check(widthFit.fitWidthZoom() == FixedPageView.MAX_ZOOM)
        web.layout(200, 0, 600, 1200)
        check(publication.fitWidthZoom() == 2f)
        publication.setZoom(checkNotNull(publication.fitWidthZoom()))
        check(web.width * web.scaleX == publication.width.toFloat())
    }

    private fun verifyFixedPageAccessibility(page: FixedPageView) {
        val left = AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_LEFT.id
        val right = AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_RIGHT.id
        val up = AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_UP.id
        val down = AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_DOWN.id
        fun actions() = page.createAccessibilityNodeInfo().actionList.map { it.id }
        check(actions().none { it in setOf(left, right, up, down) })
        check(!page.performAccessibilityAction(right, null))

        page.originalPage = 2
        page.setZoom(2f)
        val center = checkNotNull(page.captureCenter())
        check(actions().containsAll(listOf(left, right, up, down)))
        check(page.performAccessibilityAction(right, null))
        check(checkNotNull(page.captureCenter()).x > center.x)
        check(right !in actions() && !page.performAccessibilityAction(right, null))
        check(page.performAccessibilityAction(left, null))
        check(checkNotNull(page.captureCenter()).x < center.x)
        check(page.performAccessibilityAction(down, null))
        check(checkNotNull(page.captureCenter()).y > center.y)
        check(page.performAccessibilityAction(up, null))
        check(checkNotNull(page.captureCenter()).y < center.y)
        val values = FloatArray(9)
        page.imageMatrix.getValues(values)
        check(kotlin.math.abs(values[android.graphics.Matrix.MSCALE_X] * 2 - 2f) < 0.01f)
        check(page.originalPage == 2)
    }

    private fun verifyPdf(name: String, folder: File) {
        val file = File(folder, "fixture.pdf")
        val pdf = PdfDocument()
        try {
            for (number in 1..2) {
                val page = pdf.startPage(PdfDocument.PageInfo.Builder(240, 360, number).create())
                page.canvas.drawColor(android.graphics.Color.BLUE)
                pdf.finishPage(page)
            }
            file.outputStream().use(pdf::writeTo)
        } finally {
            pdf.close()
        }
        Library(targetContext, name, folder).use { library ->
            val book = file.inputStream().use { library.importBook("原稿.pdf", it) }
            check(book.format == "PDF")
            NativeDocument.open(library.file(book)).use { document ->
                check(document.pageCount == 2)
                val bitmap = checkNotNull(document.render(1, 240))
                check(bitmap.width == 240 && bitmap.height == 360)
                check(bitmap.getPixel(100, 100) == android.graphics.Color.BLUE)
                bitmap.recycle()
            }
        }
    }

    private fun verifyProtectedPdfImport(folder: File) {
        val name = "protected-pdf-${UUID.randomUUID()}.db"
        val managed = File(folder, "protected-pdf-books")
        val locked = File(folder, "pdf-password-required.pdf")
        val readable = File(folder, "pdf-owner-password-only.pdf")
        for ((file, userPassword) in listOf(locked to "reader-secret", readable to "")) {
            com.tom_roush.pdfbox.pdmodel.PDDocument.load(File(folder, "pdf-outline.pdf")).use { pdf ->
                val policy = com.tom_roush.pdfbox.pdmodel.encryption.StandardProtectionPolicy(
                    "fixture-owner", userPassword, com.tom_roush.pdfbox.pdmodel.encryption.AccessPermission())
                policy.encryptionKeyLength = 128
                pdf.protect(policy)
                pdf.save(file)
            }
        }
        try {
            Library(targetContext, name, managed).use { library ->
                val protectedError = runCatching {
                    locked.inputStream().use { library.importBook(locked.name, it) }
                }.exceptionOrNull()
                check((protectedError as? PdfOpenFailure)?.messageResource == R.string.pdf_password_required) { protectedError.toString() }
                val damagedError = runCatching {
                    library.importBook("broken.pdf", "%PDF-1.4\n".byteInputStream())
                }.exceptionOrNull()
                check((damagedError as? PdfOpenFailure)?.messageResource == R.string.pdf_damaged) { damagedError.toString() }
                check(library.books().isEmpty() && managed.listFiles().orEmpty().isEmpty())
                val book = readable.inputStream().use { library.importBook(readable.name, it) }
                val stored = library.file(book)
                check(stored.readBytes().contentEquals(readable.readBytes()))
                NativeDocument.open(stored, book, outlineCache = targetContext.cacheDir).use { document ->
                    check(document.pageCount == 2)
                    check(document.navigationContents == listOf(
                        NativeDocument.ContentsEntry(0, "Start of the harbor"),
                        NativeDocument.ContentsEntry(1, "Named end of the harbor", depth = 1)
                    )) { document.navigationContents }
                    val rendered = checkNotNull(document.render(1, 240))
                    try {
                        val colors = IntArray(rendered.width * rendered.height)
                        rendered.getPixels(colors, 0, rendered.width, 0, 0, rendered.width, rendered.height)
                        check(colors.any { android.graphics.Color.red(it) < 120 })
                    } finally {
                        rendered.recycle()
                    }
                }
            }
            if (keepExchangeFixture) {
                locked.copyTo(File(targetContext.cacheDir, locked.name), overwrite = true)
                readable.copyTo(File(targetContext.cacheDir, readable.name), overwrite = true)
            }
        } finally {
            targetContext.deleteDatabase(name)
        }
    }

    private fun verifyPdfOutline(folder: File) {
        com.tom_roush.pdfbox.android.PDFBoxResourceLoader.init(targetContext)
        val file = File(folder, "pdf-outline.pdf")
        context.assets.open("mobile-outline.pdf").use { source ->
            file.outputStream().use { source.copyTo(it) }
        }
        NativeDocument.open(file, outlineCache = targetContext.cacheDir).use { doc ->
            check(doc.navigationContents == listOf(
                NativeDocument.ContentsEntry(0, "Start of the harbor"),
                NativeDocument.ContentsEntry(1, "Named end of the harbor", depth = 1)
            )) { doc.navigationContents }
            checkNotNull(doc.render(1, 120)).recycle()
        }
    }

    private fun verifyPdfOutlinePositions(): String {
        fun choose(activity: Activity, entry: String) {
            val nodes = uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(entry).orEmpty()
            if (nodes.none { it.isVisibleToUser && it.text?.toString() == entry }) {
                clickMultilingualControl(activity, R.string.contents)
            }
            chooseVisibleReaderOption(entry)
            waitForIdleSync()
        }
        fun verifySelectedOutline(title: String) {
            waitForAccessibilityNode(title) { it.contentDescription?.toString()?.contains(title) == true }
        }
        for (extension in listOf("pdf", "azw4")) {
            val bytes = context.assets.open("mobile-mixed-outline.$extension").use { it.readBytes() }
            withResumedTestBook("Positioned outline.$extension", bytes, "OFF", ReaderLayout.SINGLE) { activity ->
                fun center(page: Int = 0): PointF = waitForReaderView(activity, "rendered original page $page") { view ->
                    (view as? FixedPageView)?.takeIf { it.originalPage == page }?.captureCenter()
                }
                applyAccessibleReaderZoom(activity)
                val origin = center()
                clickMultilingualControl(activity, R.string.reading_tools)
                choose(activity, "Start of the harbor")
                val upper = center()
                check(upper.y < origin.y - .12f) { "The upper $extension outline kept its old center: origin=$origin target=$upper" }
                choose(activity, "　Named end of the harbor")
                val lower = center()
                check(lower.y > upper.y + .25f && kotlin.math.abs(lower.x - upper.x) < .03f) {
                    "The named $extension outline lost its page coordinates: upper=$upper lower=$lower"
                }
                verifySelectedOutline("Named end of the harbor")
                choose(activity, "Page one overview")
                val pageStart = center()
                check(pageStart.y < lower.y - .25f) {
                    "The page-only $extension outline kept the same-page lower viewport: lower=$lower overview=$pageStart"
                }
                verifySelectedOutline("Page one overview")
                waitForAccessibilityNode(activity.getString(R.string.zoom_value, "230%")) { it.isClickable }
                choose(activity, "Page two overview")
                val nextStart = center(1)
                check(kotlin.math.abs(nextStart.y - pageStart.y) < .03f && kotlin.math.abs(nextStart.x - pageStart.x) < .03f)
                verifySelectedOutline("Page two overview")
                clickMultilingualControl(activity, R.string.return_to_origin)
                val restoredStart = center()
                check(kotlin.math.abs(restoredStart.y - pageStart.y) < .015f && kotlin.math.abs(restoredStart.x - pageStart.x) < .015f)
                verifySelectedOutline("Page one overview")
                clickMultilingualControl(activity, R.string.return_to_origin)
                val restoredLower = center()
                check(kotlin.math.abs(restoredLower.y - lower.y) < .015f && kotlin.math.abs(restoredLower.x - lower.x) < .015f)
                verifySelectedOutline("Named end of the harbor")
                clickMultilingualControl(activity, R.string.return_to_origin)
                val restoredUpper = center()
                check(kotlin.math.abs(restoredUpper.y - upper.y) < .015f && kotlin.math.abs(restoredUpper.x - upper.x) < .015f)
                clickMultilingualControl(activity, R.string.return_to_origin)
                val restored = center()
                check(kotlin.math.abs(restored.y - origin.y) < .015f && kotlin.math.abs(restored.x - origin.x) < .015f)
                sendStatus(1, Bundle().apply {
                    putString("stream", "\nPDF OUTLINE CENTER $extension $origin → $upper → $lower → $pageStart → $nextStart → $restoredLower → $restored\n")
                })
            }
            withResumedTestBook("Positioned outline.$extension", bytes, "OFF", ReaderLayout.CONTINUOUS) { activity ->
                fun offset(expected: Int? = null) = waitForReaderView(
                    activity, "position of the first original page in the reading list (expected offset: ${expected ?: "any"})"
                ) { view ->
                    val list = view as? ListView ?: return@waitForReaderView null
                    val leaf = list.getChildAt(0) as? FixedPageView ?: return@waitForReaderView null
                    val current = list.paddingTop - leaf.top
                    if (leaf.originalPage == 0 && leaf.height > 0 && (expected == null || kotlin.math.abs(current - expected) <= 2)) {
                        current to leaf.height
                    } else null
                }
                val origin = offset().first
                clickMultilingualControl(activity, R.string.reading_tools)
                choose(activity, "Start of the harbor")
                val (upper, height) = offset()
                check(upper > origin + height * .03f) { "The upper $extension outline did not scroll the first page: $origin → $upper" }
                choose(activity, "　Named end of the harbor")
                val lower = offset().first
                check(lower > upper + height * .20f) { "The named $extension outline did not scroll to its lower section: $upper → $lower" }
                choose(activity, "Page one overview")
                val pageStart = offset(expected = origin).first
                verifySelectedOutline("Page one overview")
                clickMultilingualControl(activity, R.string.return_to_origin)
                offset(expected = lower)
                verifySelectedOutline("Named end of the harbor")
                clickMultilingualControl(activity, R.string.return_to_origin)
                offset(expected = upper)
                clickMultilingualControl(activity, R.string.return_to_origin)
                val restored = offset(expected = origin).first
                sendStatus(1, Bundle().apply { putString("stream", "\nPDF OUTLINE PASS $extension scroll=$origin → $upper → $lower → $pageStart → $lower → $restored\n") })
            }
        }
        verifyFixedOutlineGeometry()
        return "PASS: PDF and AZW4 same-page outlines and fixed viewport return"
    }

    private fun verifyFixedOutlineGeometry() {
        context.assets.open("mobile-positioned-outline.pdf").use { input ->
            PDDocument.load(input).use { pdf ->
                val page = pdf.getPage(0)
                page.cropBox = PDRectangle(10f, 20f, 400f, 740f)
                page.rotation = 90
                fun add(mode: String, vararg coordinates: Long) {
                    val destination = COSArray().apply {
                        add(page.cosObject)
                        add(COSName.getPDFName(mode))
                        coordinates.forEach { add(COSInteger.get(it)) }
                    }
                    pdf.documentCatalog.documentOutline.addLast(PDOutlineItem().apply {
                        title = mode
                        setDestination(PDDestination.create(destination))
                    })
                }
                add("FitH", 390)
                add("FitBH", 390)
                add("FitV", 110)
                add("FitBV", 110)
                add("FitR", 110, 300, 310, 575)
                add("Fit")
                val positions = PdfContents.metadata(pdf, pdf.numberOfPages).outline.associate { it.title to it.fixedPosition }
                val start = checkNotNull(positions["Start of the harbor"])
                check(kotlin.math.abs(checkNotNull(start.x) - 724f / 740f) < .001f && start.y == .11f) { start }
                for (mode in listOf("FitH", "FitBH")) check(positions[mode] == NativeDocument.FixedContentsPosition(.5f, null)) { positions }
                for (mode in listOf("FitV", "FitBV")) check(positions[mode] == NativeDocument.FixedContentsPosition(null, .25f)) { positions }
                check(positions["FitR"] == NativeDocument.FixedContentsPosition(.75f, .25f)) { positions }
                check("Fit" in positions && positions["Fit"] == null) { positions }
            }
        }
    }

    private fun verifyPdfPageLabels(folder: File) {
        val file = File(folder, "pdf-printed-labels.pdf")
        val source = File(folder, "pdf-outline.pdf")
        com.tom_roush.pdfbox.pdmodel.PDDocument.load(source).use { pdf ->
            pdf.addPage(com.tom_roush.pdfbox.pdmodel.PDPage())
            val labels = com.tom_roush.pdfbox.pdmodel.common.PDPageLabels(pdf)
            labels.setLabelItem(0, com.tom_roush.pdfbox.pdmodel.common.PDPageLabelRange().apply {
                style = com.tom_roush.pdfbox.pdmodel.common.PDPageLabelRange.STYLE_ROMAN_LOWER
                start = 4
            })
            labels.setLabelItem(1, com.tom_roush.pdfbox.pdmodel.common.PDPageLabelRange().apply {
                style = com.tom_roush.pdfbox.pdmodel.common.PDPageLabelRange.STYLE_DECIMAL
                prefix = "正文-"
            })
            labels.setLabelItem(2, com.tom_roush.pdfbox.pdmodel.common.PDPageLabelRange().apply {
                prefix = "iv"
            })
            pdf.documentCatalog.pageLabels = labels
            pdf.save(file)
        }
        NativeDocument.open(file, outlineCache = targetContext.cacheDir).use { doc ->
            check(doc.pdfPageLabels == mapOf(0 to "iv", 1 to "正文-1", 2 to "iv")) { doc.pdfPageLabels }
            check(doc.navigationContents.last().page == 1)
        }
        NativeDocument.open(source, outlineCache = targetContext.cacheDir).use { doc ->
            check(doc.pdfPageLabels.isEmpty())
        }
        if (keepExchangeFixture) file.copyTo(File(targetContext.cacheDir, file.name), overwrite = true)
    }

    private fun verifyNativePdfSearch(folder: File) {
        val file = File(folder, "pdf-search.pdf")
        val pdf = PdfDocument()
        try {
            val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { textSize = 20f }
            val text = pdf.startPage(PdfDocument.PageInfo.Builder(612, 792, 1).create())
            text.canvas.drawText("Upper passage", 60f, 85f, paint)
            text.canvas.drawText("Lower passage", 60f, 695f, paint)
            pdf.finishPage(text)
            val scan = pdf.startPage(PdfDocument.PageInfo.Builder(612, 792, 2).create())
            scan.canvas.drawRect(20f, 20f, 80f, 80f, paint)
            pdf.finishPage(scan)
            file.outputStream().use(pdf::writeTo)
        } finally {
            pdf.close()
        }
        val pageText = checkNotNull(AndroidPdfSearch.pageText(file, 0, targetContext.cacheDir))
        check("Upper passage" in pageText && "Lower passage" in pageText) { pageText }
        check(AndroidPdfSearch.pageText(file, 1, targetContext.cacheDir) == null)
        check(AndroidPdfSearch.pageText(file, 2, targetContext.cacheDir) == null)
        val recognized = mapOf(0 to "Duplicate OCR passage", 1 to "Scanned passage")
        val extracted = checkNotNull(PdfTextFallback.find(file, "PASSAGE", recognized, targetContext.cacheDir)).hits
        check(extracted.map { it.page } == listOf(0, 0, 1)) { extracted }
        check(extracted.map { it.fromOcr } == listOf(false, false, true))
        check(extracted[0].bounds.first().centerY() < .2f && extracted[1].bounds.first().centerY() > .7f)
        val firstGlyph = extracted[0].bounds.first()
        val lastGlyph = extracted[1].bounds.last()
        val wordPoint = PointF(firstGlyph.centerX(), firstGlyph.centerY())
        val lowerPoint = PointF(lastGlyph.centerX(), lastGlyph.centerY())
        val fallbackWord = checkNotNull(PdfTextFallback.select(file, 0, wordPoint, wordPoint, targetContext.cacheDir))
        check(fallbackWord.text == "passage" && fallbackWord.bounds.isNotEmpty()) { fallbackWord }
        val fallbackRange = checkNotNull(PdfTextFallback.select(file, 0, wordPoint, lowerPoint, targetContext.cacheDir))
        check(fallbackRange.text == "passage Lower passage") { fallbackRange }
        check(PdfTextFallback.select(file, 0, lowerPoint, wordPoint, targetContext.cacheDir) == fallbackRange)
        check(PdfTextFallback.select(file, 0, PointF(.95f, .5f), PointF(.95f, .5f), targetContext.cacheDir) == null)
        check(PdfTextFallback.select(file, 1, wordPoint, wordPoint, targetContext.cacheDir) == null)
        val rotatedFile = File(folder, "pdf-search-rotated.pdf")
        for (rotation in listOf(90, 180, 270)) {
            com.tom_roush.pdfbox.pdmodel.PDDocument.load(file).use { rotated ->
                rotated.getPage(0).rotation = rotation
                rotated.save(rotatedFile)
            }
            val rotatedHits = checkNotNull(PdfTextFallback.find(rotatedFile, "passage", recognized, targetContext.cacheDir)).hits
            val point = when (rotation) {
                90 -> PointF(1f - wordPoint.y, wordPoint.x)
                180 -> PointF(1f - wordPoint.x, 1f - wordPoint.y)
                else -> PointF(wordPoint.y, 1f - wordPoint.x)
            }
            check(rotatedHits.first().bounds.first().contains(point.x, point.y)) { "$rotation: $rotatedHits" }
            val selected = checkNotNull(PdfTextFallback.select(rotatedFile, 0, point, point, targetContext.cacheDir))
            check(selected.text == "passage" && selected.bounds == rotatedHits.first().bounds)
            NativeDocument.open(rotatedFile).use { document ->
                val bitmap = checkNotNull(document.render(0, 612))
                try {
                    val bounds = selected.bounds.first()
                    // Verify the selection overlaps the rendered ink, independently of text extraction.
                    val coversInk = (0 until bitmap.width).any { x ->
                        (x.toFloat() / bitmap.width) in bounds.left..bounds.right &&
                            ((bounds.top * bitmap.height).toInt() until (bounds.bottom * bitmap.height).toInt()).any { y ->
                                android.graphics.Color.red(bitmap.getPixel(x, y)) < 100
                            }
                    }
                    check(coversInk) { "Rotated selection misses rendered ink: $rotation, $bounds" }
                } finally {
                    bitmap.recycle()
                }
            }
        }
        val matches = checkNotNull(AndroidPdfSearch.find(file, "passage", recognized, targetContext.cacheDir))
        val hits = matches.hits
        check(hits.map { it.page } == listOf(0, 0, 1))
        check(hits.map { it.ordinal } == listOf(1, 2, 1))
        val upper = hits[0].bounds.first()
        val lower = hits[1].bounds.first()
        check(upper.centerY() < .2f && lower.centerY() > .7f) { "$upper, $lower" }
        check(hits[2].fromOcr && hits[2].bounds.isEmpty() && hits[2].excerpt == "Scanned passage")
        if (!AndroidPdfSearch.isAvailable) {
            check(AndroidPdfSearch.select(file, 0, wordPoint, wordPoint, targetContext.cacheDir) == fallbackWord)
            return
        }
        val point = PointF(upper.centerX(), upper.centerY())
        val word = checkNotNull(AndroidPdfSearch.select(file, 0, point, point))
        check(word.text == "passage" && word.bounds.single().contains(point.x, point.y)) { word }
        val range = checkNotNull(AndroidPdfSearch.select(file, 0,
            PointF(64f / 612f, point.y), PointF(lower.right, lower.centerY())))
        check("Upper passage" in range.text && "Lower passage" in range.text && range.bounds.size >= 2) { range }
        check(AndroidPdfSearch.select(file, 1, point, point) == null)

        if (android.os.Build.VERSION.SDK_INT >= 35 &&
            android.os.ext.SdkExtensions.getExtensionVersion(android.os.Build.VERSION_CODES.S) >= 13) {
            val extension = AndroidPdfSearch.Extension13
            val extensionHits = extension.find(file, "passage", recognized).hits
            check(extensionHits.map { it.page } == listOf(0, 0, 1))
            check(extensionHits.map { it.ordinal } == listOf(1, 2, 1))
            check(extensionHits.map { it.fromOcr } == listOf(false, false, true))
            check(extensionHits[2].excerpt == "Scanned passage")
            val upperBounds = extensionHits[0].bounds.first()
            val lowerBounds = extensionHits[1].bounds.first()
            check(upperBounds.centerY() < .2f && lowerBounds.centerY() > .7f)
            val extensionPoint = PointF(upperBounds.centerX(), upperBounds.centerY())
            val extensionWord = checkNotNull(extension.select(file, 0, extensionPoint, extensionPoint))
            check(extensionWord.text == "passage" && extensionWord.bounds.single().contains(extensionPoint.x, extensionPoint.y))
            val extensionRange = checkNotNull(extension.select(file, 0,
                PointF(64f / 612f, extensionPoint.y), PointF(lowerBounds.right, lowerBounds.centerY())))
            check("Upper passage" in extensionRange.text && "Lower passage" in extensionRange.text)
            check(extension.select(file, 1, extensionPoint, extensionPoint) == null)
            android.util.Log.i("SeaReaderTests", "PDF S Extension 13 renderer passed search, selection and OCR fallback")
        }
    }

    private fun pdfSearchBatchFixture(): ByteArray {
        val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { textSize = 12f }
        val pdf = PdfDocument()
        try {
            val first = pdf.startPage(PdfDocument.PageInfo.Builder(612, 792, 1).create())
            repeat(17) { row -> first.canvas.drawText("query ".repeat(15), 30f, 40f + row * 24, paint) }
            pdf.finishPage(first)
            val second = pdf.startPage(PdfDocument.PageInfo.Builder(612, 792, 2).create())
            second.canvas.drawRect(10f, 10f, 20f, 20f, paint)
            pdf.finishPage(second)
            return ByteArrayOutputStream().also(pdf::writeTo).toByteArray()
        } finally {
            pdf.close()
        }
    }

    private fun verifyPdfSearchBatches(folder: File) {
        val file = File(folder, "search-batches.pdf").apply { writeBytes(pdfSearchBatchFixture()) }
        val recognized = mapOf(0 to "duplicate OCR query", 1 to "scanned query")
        fun verify(search: (AndroidPdfSearch.Cursor) -> AndroidPdfSearch.Results?) {
            val first = checkNotNull(search(AndroidPdfSearch.Cursor()))
            check(first.hits.size == AndroidPdfSearch.LIMIT)
            val cursor = checkNotNull(first.next)
            check(cursor == AndroidPdfSearch.Cursor(0, 251))
            val last = checkNotNull(search(cursor))
            check(last.next == null)
            check(last.hits.map { it.ordinal } == listOf(251, 252, 253, 254, 255, 1))
            check(last.hits.take(5).all { it.page == 0 && !it.fromOcr && it.bounds.isNotEmpty() })
            check(last.hits.last().let { it.page == 1 && it.fromOcr })
            check(checkNotNull(search(AndroidPdfSearch.Cursor(1))).hits.single().page == 1)
        }
        verify { AndroidPdfSearch.find(file, "query", recognized, targetContext.cacheDir, it) }
        verify { PdfTextFallback.find(file, "query", recognized, targetContext.cacheDir, it) }
        if (android.os.Build.VERSION.SDK_INT >= 35 &&
            android.os.ext.SdkExtensions.getExtensionVersion(android.os.Build.VERSION_CODES.S) >= 13) {
            verify { AndroidPdfSearch.Extension13.find(file, "query", recognized, it) }
        }
    }

    private fun verifyRotatedPdfText(folder: File) {
        val file = File(folder, "rotated-text.pdf")
        val angles = listOf(90f, 180f, 270f)
        val pdf = PdfDocument()
        try {
            val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { textSize = 24f }
            for ((index, angle) in angles.withIndex()) {
                val page = pdf.startPage(PdfDocument.PageInfo.Builder(400, 600, index + 1).create())
                page.canvas.rotate(angle, 200f, 300f)
                page.canvas.drawText("rotated passage", 110f, 300f, paint)
                pdf.finishPage(page)
            }
            file.outputStream().use(pdf::writeTo)
        } finally {
            pdf.close()
        }
        val hits = checkNotNull(PdfTextFallback.find(file, "passage", emptyMap(), targetContext.cacheDir)).hits
        check(hits.map { it.page } == angles.indices.toList())
        NativeDocument.open(file).use { document ->
            for (hit in hits) {
                val first = hit.bounds.first()
                val last = hit.bounds.last()
                val start = PointF(first.centerX(), first.centerY())
                val end = PointF(last.centerX(), last.centerY())
                val word = checkNotNull(PdfTextFallback.select(file, hit.page, start, start, targetContext.cacheDir))
                check(word.text == "passage") { word }
                val reverse = checkNotNull(PdfTextFallback.select(file, hit.page, end, start, targetContext.cacheDir))
                check(reverse.text == "passage" && reverse.bounds == hit.bounds) { reverse }
                val bitmap = checkNotNull(document.render(hit.page, 400))
                try {
                    check(hit.bounds.any { bounds ->
                        val left = (bounds.left * bitmap.width).toInt()
                        val right = (bounds.right * bitmap.width).toInt()
                        val top = (bounds.top * bitmap.height).toInt()
                        val bottom = (bounds.bottom * bitmap.height).toInt()
                        (left until right).any { x ->
                            (top until bottom).any { y -> android.graphics.Color.red(bitmap.getPixel(x, y)) < 100 }
                        }
                    }) { "Selection misses rotated text: ${angles[hit.page]}, ${hit.bounds}" }
                } finally {
                    bitmap.recycle()
                }
            }
        }
    }

    private fun verifyVerticalPdfText(folder: File) {
        val file = File(folder, "vertical-text.pdf")
        context.assets.open("mobile-vertical-text.pdf").use { source ->
            file.outputStream().use { source.copyTo(it) }
        }
        val hit = checkNotNull(PdfTextFallback.find(file, "東京", emptyMap(), targetContext.cacheDir)).hits.single()
        check(hit.bounds.size == 2) { hit }
        val (first, second) = hit.bounds
        check(first.centerY() < second.centerY() && kotlin.math.abs(first.centerX() - second.centerX()) < .025f) { hit }
        val start = PointF(first.centerX(), first.centerY())
        val end = PointF(second.centerX(), second.centerY())
        val selected = checkNotNull(PdfTextFallback.select(file, 0, end, start, targetContext.cacheDir))
        check(selected.text == "東京" && selected.bounds == hit.bounds) { selected }
        val leftColumn = checkNotNull(PdfTextFallback.find(file, "港湾", emptyMap(), targetContext.cacheDir)).hits.single()
        check(leftColumn.bounds.size == 2 && leftColumn.bounds.first().right < first.left) { leftColumn }
        val leftEnd = leftColumn.bounds.last()
        val crossColumn = checkNotNull(PdfTextFallback.select(
            file, 0, PointF(leftEnd.centerX(), leftEnd.centerY()), start, targetContext.cacheDir
        ))
        check(crossColumn.text == "東京 港湾" && crossColumn.bounds == hit.bounds + leftColumn.bounds) { crossColumn }
        NativeDocument.open(file).use { document ->
            val bitmap = checkNotNull(document.render(0, 400))
            try {
                for (bounds in crossColumn.bounds) {
                    val left = (bounds.left * bitmap.width).toInt()
                    val right = (bounds.right * bitmap.width).toInt()
                    val top = (bounds.top * bitmap.height).toInt()
                    val bottom = (bounds.bottom * bitmap.height).toInt()
                    check((left until right).any { x ->
                        (top until bottom).any { y -> android.graphics.Color.red(bitmap.getPixel(x, y)) < 100 }
                    }) { "Vertical selection misses rendered glyph: $bounds" }
                }
            } finally {
                bitmap.recycle()
            }
        }
    }

    // Recreate fixtures using SQL supported by the minimum Android version.
    private fun restoreLegacyTable(
        db: android.database.sqlite.SQLiteDatabase, table: String, removed: Map<String, String>
    ) {
        val schema = db.rawQuery(
            "SELECT sql FROM sqlite_master WHERE tbl_name = ? AND sql IS NOT NULL ORDER BY type DESC",
            arrayOf(table)
        ).use { rows ->
            buildList { while (rows.moveToNext()) add(rows.getString(0)) }
        }
        val legacyTable = removed.values.fold(schema.first()) { sql, declaration ->
            val column = Regex(",\\s*" + Regex.escape(declaration))
            check(column.containsMatchIn(sql)) { declaration }
            sql.replace(column, "")
        }
        val columns = db.rawQuery("PRAGMA table_info($table)", null).use { rows ->
            val name = rows.getColumnIndexOrThrow("name")
            buildList {
                while (rows.moveToNext()) {
                    val column = rows.getString(name)
                    if (column !in removed) add(column)
                }
            }.joinToString(", ")
        }
        db.execSQL("CREATE TEMP TABLE legacy_fixture AS SELECT $columns FROM $table")
        db.execSQL("DROP TABLE $table")
        db.execSQL(legacyTable)
        db.execSQL("INSERT INTO $table ($columns) SELECT $columns FROM legacy_fixture")
        db.execSQL("DROP TABLE legacy_fixture")
        schema.drop(1).forEach(db::execSQL)
    }

    private fun restoreLegacyTextHighlightStyles(db: android.database.sqlite.SQLiteDatabase) {
        val style = mapOf("style" to "style TEXT NOT NULL DEFAULT 'amber'")
        restoreLegacyTable(db, "text_highlights", style)
        restoreLegacyTable(db, "epub_highlight_segments", style)
    }

    private fun restoreLegacyPageMarkBookmarks(db: android.database.sqlite.SQLiteDatabase) {
        restoreLegacyTable(db, "page_marks", mapOf("bookmarked" to "bookmarked INTEGER NOT NULL DEFAULT 1"))
        restoreLegacyCloudColumns(db)
    }

    private fun restoreLegacyCloudColumns(db: android.database.sqlite.SQLiteDatabase) {
        restoreLegacyTable(db, "page_marks", mapOf("cloud_bookmark_owner" to "cloud_bookmark_owner TEXT",
            "bookmark_label" to "bookmark_label TEXT NOT NULL DEFAULT ''"))
        restoreLegacyTable(db, "books", mapOf("cloud_original_owner" to "cloud_original_owner TEXT",
            "cloud_progress_owner" to "cloud_progress_owner TEXT"))
    }

    private fun verifyPdfHighlightPersistence(folder: File) {
        val name = "pdf-highlight-${UUID.randomUUID()}.db"
        val scratch = File(folder, name)
        val bounds = listOf(android.graphics.RectF(.125f, .15f, .32f, .18f))
        val mark = PdfHighlight(0, "Upper passage", bounds)
        val fixture = File(folder, "pdf-search.pdf").readBytes()
        try {
            val book = Library(targetContext, name, scratch).use { library ->
                val imported = library.importBook("pdf-search.pdf", fixture.inputStream())
                library.savePdfHighlight(imported.id, mark)
                library.savePdfHighlight(imported.id, mark)
                imported
            }
            android.database.sqlite.SQLiteDatabase.openDatabase(targetContext.getDatabasePath(name).path, null,
                android.database.sqlite.SQLiteDatabase.OPEN_READWRITE).use { db ->
                restoreLegacyTable(db, "pdf_highlights", mapOf(
                    "note" to "note TEXT NOT NULL DEFAULT ''",
                    "style" to "style TEXT NOT NULL DEFAULT 'amber'"
                ))
                restoreLegacyTable(db, "books", mapOf(
                    "continue_hidden" to "continue_hidden INTEGER NOT NULL DEFAULT 0",
                    "publication_viewport" to "publication_viewport TEXT",
                    "keep_vertical_runs" to "keep_vertical_runs INTEGER NOT NULL DEFAULT 0",
                    "reading_page_count" to "reading_page_count INTEGER",
                    "continue_visibility_selected" to "continue_visibility_selected INTEGER NOT NULL DEFAULT 0",
                    "original_title" to "original_title TEXT",
                    "author_edited" to "author_edited INTEGER NOT NULL DEFAULT 0",
                    "reading_layout_override" to "reading_layout_override TEXT"
                ))
                restoreLegacyTextHighlightStyles(db)
                restoreLegacyTable(db, "text_highlights", mapOf("note" to "note TEXT NOT NULL DEFAULT ''"))
                restoreLegacyTable(db, "epub_highlight_segments", mapOf("note" to "note TEXT NOT NULL DEFAULT ''"))
                restoreLegacyTable(db, "reread_rounds", mapOf("previous_viewport" to "previous_viewport TEXT"))
                restoreLegacyPageMarkBookmarks(db)
                db.version = 16
            }
            Library(targetContext, name, scratch).use { library ->
                val restored = library.pdfHighlights(book.id, 0).single()
                check(restored == mark)
                check(library.pdfHighlights(book.id, 1).isEmpty())
                check(library.file(book).readBytes().contentEquals(fixture))
                library.editPdfHighlight(book.id, restored, "Check the upper passage")
                val exported = ReadingExchange.export(library)
                check(exported.omitted == 0)
                val plan = ReadingExchange.prepare(exported.bytes.inputStream(), library)
                check(plan.unmapped == 0 && plan.changes.single().pdfHighlights.single().note == "Check the upper passage")
                library.editPdfHighlight(book.id, restored, "")
                library.applyExchange(plan.changes)
                check(library.pdfHighlights(book.id).single().note == "Check the upper passage")
                library.editPdfHighlight(book.id, restored, "Local edit")
                library.applyExchange(plan.changes)
                check(library.pdfHighlights(book.id).single().note == "Local edit")
                for (style in PdfMarkStyle.entries) {
                    library.editPdfHighlight(book.id, restored, "Local edit", style)
                    val data = ReadingExchange.export(library)
                    val row = JSONObject(data.bytes.toString(Charsets.UTF_8)).getJSONArray("annotations").getJSONObject(0)
                    check(row.getString("highlight") == style.exchangeName)
                    val imported = ReadingExchange.prepare(data.bytes.inputStream(), library)
                    check(imported.unmapped == 0)
                    library.deletePdfHighlight(book.id, restored)
                    repeat(2) { library.applyExchange(imported.changes) }
                    val actual = library.pdfHighlights(book.id).single()
                    check(actual == restored.copy(note = "Local edit", style = style))
                }
            }
            Library(targetContext, name, scratch).use { library ->
                val edited = library.pdfHighlights(book.id).single()
                check(edited.note == "Local edit" && edited.bounds == bounds && edited.style == PdfMarkStyle.UNDERLINE)
                library.deletePdfHighlight(book.id, edited)
            }
            Library(targetContext, name, scratch).use { library ->
                check(library.pdfHighlights(book.id).isEmpty())
            }
        } finally {
            targetContext.deleteDatabase(name)
            scratch.deleteRecursively()
        }
    }

    private fun verifyPdfHighlightExchange(folder: File) {
        val sourceName = "pdf-exchange-source-${UUID.randomUUID()}.db"
        val targetName = "pdf-exchange-target-${UUID.randomUUID()}.db"
        val retainedPdf = File(targetContext.cacheDir, "pdf-highlight-exchange-source.pdf")
        val fixture = if (pdfExchangeSource != null) retainedPdf.readBytes() else File(folder, "pdf-search.pdf").readBytes()
        try {
            val exported = Library(targetContext, sourceName, File(folder, sourceName)).use { library ->
                val book = library.importBook("pdf-search.pdf", fixture.inputStream())
                val snapshot = JSONObject(ReadingExchange.export(library).bytes.toString(Charsets.UTF_8))
                val rows = snapshot.getJSONArray("annotations")
                val valid = """{"page":1,"rects":[[0.125,0.15,0.195,0.03],[0.125,0.2,0.1,0.03]]}"""
                val invalid = listOf(
                    """{"page":3,"rects":[[0.125,0.15,0.195,0.03]]}""",
                    """{"page":1,"rects":[[0.9,0.15,0.195,0.03]]}""",
                    """{"page":1,"rects":[[0.125,0.15,0,0.03]]}"""
                )
                for ((index, position) in (listOf(valid) + invalid).withIndex()) {
                    rows.put(JSONObject().put("id", index + 1).put("bookId", book.id).put("position", position)
                        .put("quotation", "Upper passage").put("note", "").put("updatedAt", 0).put("highlight", "amber"))
                }
                val plan = ReadingExchange.prepare(snapshot.toString().byteInputStream(), library)
                check(plan.unmapped == invalid.size && plan.changes.single().pdfHighlights.size == 1)
                library.applyExchange(plan.changes)
                val mark = library.pdfHighlights(book.id).single()
                check(mark.page == 0 && mark.bounds.first() == android.graphics.RectF(.125f, .15f, .32f, .18f))
                library.editPdfHighlight(book.id, mark, "Android region note")
                val baseline = ReadingExchange.export(library).also { check(it.omitted == 0) }
                if (keepExchangeFixture) {
                    for (style in PdfMarkStyle.entries) {
                        library.editPdfHighlight(book.id, mark, "Android region note", style)
                        val styleExport = ReadingExchange.export(library)
                        check(styleExport.omitted == 0)
                        File(targetContext.cacheDir, "pdf-highlight-android-${style.exchangeName}.json")
                            .writeBytes(styleExport.bytes)
                    }
                }
                baseline
            }
            if (keepExchangeFixture) {
                retainedPdf.writeBytes(fixture)
                File(targetContext.cacheDir, "pdf-highlight-android-export.json").writeBytes(exported.bytes)
            }
            val packages = if (verifyPdfExchangeStyles) {
                val source = checkNotNull(pdfExchangeSource)
                PdfMarkStyle.entries.map { style ->
                    style to File(targetContext.cacheDir, "pdf-highlight-$source-${style.exchangeName}.json").readBytes()
                }
            } else {
                val bytes = pdfExchangeSource?.let { source ->
                    File(targetContext.cacheDir, "pdf-highlight-$source-export.json").readBytes()
                } ?: exported.bytes
                listOf(PdfMarkStyle.AMBER to bytes)
            }
            Library(targetContext, targetName, File(folder, targetName)).use { library ->
                val book = library.importBook("pdf-search.pdf", fixture.inputStream())
                for ((style, exchangeBytes) in packages) {
                    repeat(2) {
                        val plan = ReadingExchange.prepare(exchangeBytes.inputStream(), library)
                        check(plan.unmapped == 0)
                        library.applyExchange(plan.changes)
                    }
                    val restored = library.pdfHighlights(book.id).single()
                    check(restored.page == 0 && restored.quote == "Upper passage" && restored.style == style)
                    val expectedNote = expectedPdfExchangeNote ?: "Android region note".takeIf { pdfExchangeSource == null }
                    expectedNote?.let { check(restored.note == it) }
                    check(restored.bounds == listOf(
                        android.graphics.RectF(.125f, .15f, .32f, .18f),
                        android.graphics.RectF(.125f, .2f, .225f, .23f)
                    ))
                    library.deletePdfHighlight(book.id, restored)
                }
                check(library.file(book).readBytes().contentEquals(fixture))
            }
        } finally {
            targetContext.deleteDatabase(sourceName)
            targetContext.deleteDatabase(targetName)
        }
    }

    private fun verifySeries() {
        val name = "series-${UUID.randomUUID()}.db"
        val folder = File(targetContext.cacheDir, name)
        try {
            Library(targetContext, name, folder).use { library ->
                for (asset in listOf("series-10", "series-2", "series-1", "series-other", "harbor-notes")) {
                    val filename = "$asset.epub"
                    context.assets.open(filename).use { library.importBook(filename, it) }
                }
            }
            Library(targetContext, name, folder).use { library ->
                val books = library.books()
                val memberships = books.associate { book ->
                    book.id to java.util.zip.ZipFile(library.file(book)).use(Epub::seriesMetadata)
                }
                val groups = SeriesShelf.group(books, memberships)
                check(groups.map(SeriesShelf::name) == listOf("Harbor Stories", "Harbor Stories"))
                check(groups.map(SeriesShelf::authors) == listOf("Harbor Author", "Other Author"))
                check(groups.first().books.map { memberships[it.id]?.single()?.position?.label } == listOf("1", "2", "10"))
                check(groups.first().nextVolume(groups.first().books[1].id) == groups.first().books.last())
                check(groups.last().nextVolume(groups.last().books.single().id) == null)
                check(groups.last().books.size == 1)
                check(books.size == 5 && memberships.values.count { it.isEmpty() } == 1)
            }
        } finally {
            targetContext.deleteDatabase(name)
            folder.deleteRecursively()
        }
    }

    private fun verifyFixedPublication(folder: File) {
        val file = File(folder, "mobile-fixed-epub.epub")
        context.assets.open(file.name).use { input -> file.outputStream().use { input.copyTo(it) } }
        NativeDocument.open(file).use { document ->
            val book = document as Epub
            check(book.pageCount == 2 && book.fixedSheets.size == 2)
            val first = book.fixedSheets.first()
            check(first.width == 640.0 && first.height == 900.0 && first.side == "center")
            check(book.fixedSpreads(landscape = false) == listOf(0..0, 1..1))
            check(book.text(1).contains("The precise ledger target."))
            check(book.fixedResource("EPUB/fixed.css")?.first == "text/css")
            check(book.fixedResource("EPUB/fixed.css")?.second?.decodeToString()?.contains("#a33754") == true)
            check(book.fixedResource("outside.css") == null)
            check(book.fixedTarget("EPUB/chapter-2.xhtml", "ledger entry")?.target == 1)
        }
    }

    private fun verifyEPUBPrintedPages(folder: File) {
        for (edition in listOf("modern", "legacy")) {
            val name = "epub-printed-$edition.epub"
            val file = File(folder, name)
            context.assets.open(name).use { input -> file.outputStream().use { input.copyTo(it) } }
            NativeDocument.open(file).use { document ->
                val book = document as Epub
                check(book.printedPages.map { it.label } == listOf("2", "2", "12"))
                val duplicates = book.printedPageMatches("2").take(2)
                check(duplicates.map { it.chapter } == listOf(0, 1))
                check(duplicates.first().page == 0)
                val target = duplicates.last().page
                check(target > 1 && book.text(target).contains("The precise ledger target."))
                val offset = checkNotNull(duplicates.last().targetOffset)
                check(book.text(target).startsWith("The precise ledger target.", offset))
                check(book.printedPageMatches("missing").isEmpty())
            }
        }
        for (name in listOf("mobile-vertical.epub", "mobile-vertical-ncx.epub")) {
            val file = File(folder, name)
            context.assets.open(name).use { input -> file.outputStream().use { input.copyTo(it) } }
            (NativeDocument.open(file) as Epub).use { book ->
                val targets = book.printedPageMatches("2").take(2)
                check(targets.map { it.chapter } == listOf(0, 1))
                val right = targets.first()
                val boundary = checkNotNull(right.targetOffset)
                val before = if (name == "mobile-vertical.epub") "1" else null
                check(book.currentPrintedPage(right.page, null)?.label == before)
                check(book.currentPrintedPage(right.page, boundary - 1)?.label == before)
                check(book.currentPrintedPage(right.page, boundary)?.label == "2")
                val left = targets.last()
                check(book.currentPrintedPage(left.page, checkNotNull(left.targetOffset) - 1)?.label == "12")
                check(book.currentPrintedPage(left.page, left.targetOffset)?.label == "2")
                val outline = book.navigationContents
                check(outline.map { it.depth } == listOf(0, 1, 0, 1))
                check(outline.filter { it.depth == 1 }.map { it.title } == listOf("The top landing", "The ledger target"))
                check(outline[1].page == right.page && outline[1].offset == boundary)
                check(outline[3].page == left.page && outline[3].offset == left.targetOffset)
                check(book.sectionAt(right.page, boundary - 1)?.title == "Chapter 1: The Lighthouse")
                check(book.sectionAt(right.page, boundary)?.title == "The top landing")
                val phrases = listOf("From the top landing", "The precise ledger target.")
                targets.zip(phrases).forEach { (target, phrase) ->
                    val offset = checkNotNull(target.targetOffset)
                    check(offset > 0 && book.text(target.page).substring(offset).trimStart().startsWith(phrase))
                }
            }
        }
    }

    private fun verifyEPUBGlossary(folder: File) {
        for (variant in listOf("", "-vertical", "-fixed")) {
            val fixture = File(folder, "glossary$variant.epub")
            context.assets.open("mobile-epub-glossary$variant.epub").use { input ->
                fixture.outputStream().use { input.copyTo(it) }
            }
            (NativeDocument.open(fixture) as Epub).use { document ->
                val entries = document.glossary
                check(entries.map(EpubGlossaryEntry::term) == listOf("Tide Ledger", "Harbor Register", "Sounding"))
                check(entries[0].definition == "A daily record of the tides.\nKept at the harbor.")
                check(entries[1].definition == entries[0].definition)
                check(entries[2].definition == "A measurement of water depth.")
                check(entries.all { it.page == 1 })
                check(document.fixedSheets.isNotEmpty() == (variant == "-fixed"))
                if (variant == "-vertical") {
                    check(document.writing(1) == EpubWriting.RIGHT)
                    check(document.text(1).startsWith("Tide Ledger", checkNotNull(entries[0].offset)))
                    check(document.text(1).startsWith("A measurement of water depth.", checkNotNull(entries[2].offset)))
                }
            }
        }
    }

    private fun verifyEPUBInlineLinks(folder: File) {
        val file = File(folder, "epub-inline-links.epub")
        context.assets.open("mobile-epub-links.epub").use { input ->
            file.outputStream().use { input.copyTo(it) }
        }
        NativeDocument.open(file).use { document ->
            val book = document as Epub
            val links = book.links(0)
            val firstPage = book.text(0)
            check(links.map { firstPage.substring(it.start, it.end) } ==
                listOf("Jump to the ledger entry", "Read note one")) { links.toString() }
            val figure = book.illustrations(0).single()
            check(figure.description == "港口图 & 潮汐")
            check(figure.offset in links.first().end until links.last().start)
            val bitmap = checkNotNull(book.illustrationBitmap(figure.resource))
            check(bitmap.getPixel(1, 1) and 0xFFFFFF == 0x2d6c6a)
            bitmap.recycle()
            val chapter = checkNotNull(links.first().target)
            check(chapter > 1 && book.text(chapter).contains("The precise ledger target."))
            val match = ReaderOcr.search(book, emptyMap(), "the precise ledger target.").single()
            check(match.page == chapter && !match.fromOcr)
            val offset = checkNotNull(match.offset)
            check(offset == book.text(chapter).indexOf("The precise ledger target.") && offset > 0)
            check(links.first().targetOffset == offset)
            check(links.last().note?.toString() == "Original footnote text from outside the reading order.")
            check((0 until book.pageCount).none { book.text(it).contains('\u2060') })
        }
    }

    private fun verifyVerticalEPUB(folder: File) {
        val cascade = File(folder, "epub-vertical-cascade.epub")
        context.assets.open("mobile-vertical-cascade.epub").use { input ->
            cascade.outputStream().use { input.copyTo(it) }
        }
        (NativeDocument.open(cascade) as Epub).use { book ->
            check(book.writing(0) == EpubWriting.RIGHT) { "The body direction ignores the important parent rule" }
            val page = book.text(0)
            val combined = book.verticalSpans(0).filter { it.ruby == null }.map { page.substring(it.start, it.end) }
            check(combined == listOf("12", "56") && "34" in page && "78" in page) {
                "Expected direct-child and descendant text-combine matches: $combined"
            }
            check(book.writing(checkNotNull(book.pageAtChapterStart(1))) == EpubWriting.LEFT)
            val mixed = checkNotNull(book.pageAtChapterStart(2))
            check(book.writing(mixed) == EpubWriting.HORIZONTAL && "Horizontal chapter text." in book.text(mixed))
        }
        val file = File(folder, "epub-vertical.epub")
        context.assets.open("mobile-vertical.epub").use { input ->
            file.outputStream().use { input.copyTo(it) }
        }
        (NativeDocument.open(file) as Epub).use { book ->
            check(book.rightToLeft)
            check(book.writing(0) == EpubWriting.RIGHT)
            val left = checkNotNull(book.pageAtChapterStart(1))
            check(book.writing(left) == EpubWriting.LEFT)
            val page = book.text(0)
            val spans = book.verticalSpans(0)
            check(spans.map { page.substring(it.start, it.end) to it.ruby } ==
                listOf("潮汐" to "ちょうせき", "12" to null)) { spans.toString() }
            check(!page.contains("ちょうせき"))
            val links = book.links(0)
            val match = ReaderOcr.search(book, emptyMap(), "The precise ledger target.").single()
            check(match.excerpt.contains("The precise ledger target."))
            val offset = checkNotNull(match.offset)
            check(offset > 0 && book.text(match.page).substring(offset).startsWith("The precise ledger target."))
            check(links.first().target == match.page && links.first().targetOffset == offset)
            check(links.last().note?.toString() == "Original footnote text from outside the reading order.")
            val view = verticalPublicationHTML(page, book.writing(0), spans, links, book.illustrations(0),
                { "/book/image.png" }, "#000000", "#ffffff", "#ffdaa6", "serif", 21, 7, 25, false)
            check("writing-mode:vertical-rl" in view && "<ruby><span data-source=\"" in view && "潮汐</span><rt>ちょうせき</rt></ruby>" in view)
            check("class=\"upright\">12</span>" in view)
            val number = spans.single { it.ruby == null }.start
            val marked = verticalPublicationHTML(page, book.writing(0), spans, links, book.illustrations(0),
                { "/book/image.png" }, "#000000", "#ffffff", "#ffdaa6", "serif", 21, 7, 25, false,
                marks = listOf(TextHighlight(0, number, number + 1, "1")))
            check("<span class=\"upright-group\"><span class=\"upright-run\"" in marked)
            check("<span data-source=\"$number\" class=\"mark mark-amber\">1</span>" +
                "<span data-source=\"${number + 1}\">2</span></span></span>" in marked)
            val selected = verticalPublicationHTML(page, book.writing(0), spans, links, book.illustrations(0),
                { "/book/image.png" }, "#000000", "#ffffff", "#ffdaa6", "serif", 21, 7, 25, false,
                marks = listOf(TextHighlight(0, number, number + 1, "1")),
                searchMatches = listOf(TextHighlight(0, number + 1, number + 2, "2")))
            check("class=\"mark mark-amber\">1</span><span data-source=\"${number + 1}\" class=\"search\">2</span>" in selected)
            check("港口图 &amp; 潮汐" in view)
            check("--link:#ffdaa6;" in view && "a { color:var(--link); text-decoration:underline; }" in view)
        }
        verifyVerticalPaginationCompatibility(folder)
    }

    private fun verticalBoundaryFixture(): ByteArray {
        val first = "海".repeat(1299)
        val between = "風".repeat(1297)
        return uniqueEpubFixture("mobile-vertical.epub") { path, bytes ->
            if (path != "EPUB/chapter-1.xhtml") bytes else {
                val root = bytes.toString(Charsets.UTF_8).substringBefore("<body")
                (root + "<body class=\"right-columns\">" + first + "<ruby>潮汐<rt>ちょうせき</rt></ruby>" +
                    between + "<span class=\"tcy\">12</span>終</body></html>").toByteArray()
            }
        }
    }

    private fun verifyVerticalPaginationCompatibility(folder: File) {
        val name = "vertical-pagination.db"
        val directory = File(folder, "vertical-pagination")
        val expected = "海".repeat(1299) + "潮汐" + "風".repeat(1297) + "12終"
        val oldId = Library(targetContext, name, directory).use { store ->
            val legacy = store.importBook("Legacy ruby.epub", verticalBoundaryFixture().inputStream())
            store.setPosition(legacy.id, 1, 0, reopened = true)
            store.saveMark(legacy.id, 1, "Original annotation", 0)
            NativeDocument.open(store.file(legacy)).use { document ->
                val text = checkNotNull(document.text(1))
                check(text.startsWith("汐"))
                store.saveHighlight(legacy.id, 1, 0, 1, text)
            }
            legacy.id
        }
        android.database.sqlite.SQLiteDatabase.openDatabase(targetContext.getDatabasePath(name).path, null,
            android.database.sqlite.SQLiteDatabase.OPEN_READWRITE).use { db ->
            restoreLegacyTable(db, "books", mapOf(
                "keep_vertical_runs" to "keep_vertical_runs INTEGER NOT NULL DEFAULT 0",
                "reading_page_count" to "reading_page_count INTEGER",
                "continue_visibility_selected" to "continue_visibility_selected INTEGER NOT NULL DEFAULT 0",
                "original_title" to "original_title TEXT",
                "author_edited" to "author_edited INTEGER NOT NULL DEFAULT 0",
                "reading_layout_override" to "reading_layout_override TEXT"
            ))
            restoreLegacyTextHighlightStyles(db)
            restoreLegacyPageMarkBookmarks(db)
            db.version = 22
        }
        val newId = Library(targetContext, name, directory).use { store ->
            store.importBook("Vertical ruby.epub", verticalBoundaryFixture().inputStream()).id
        }
        val previewIds = Library(targetContext, name, directory).use { store ->
            listOf(false, true).associateWith { keepVerticalRuns ->
                val file = File(folder, "vertical-preview-$keepVerticalRuns.epub").apply { writeBytes(verticalBoundaryFixture()) }
                NativeDocument.open(file, keepVerticalRunsTogether = keepVerticalRuns).use { preview ->
                    val expectedText = if (keepVerticalRuns) "潮汐" else "汐"
                    check(checkNotNull(preview.text(1)).startsWith(expectedText))
                    val position = ReaderOrigin(1, 0, continuousFraction = .25f)
                    file.inputStream().use {
                        store.importPreview(file.name, it, preview, 1, 0, TextEncoding.AUTOMATIC, position).id
                    }
                }
            }
        }
        Library(targetContext, name, directory).use { store ->
            val books = store.books().associateBy { it.id }
            val legacy = books.getValue(oldId)
            check(!legacy.keepVerticalRunsTogether && legacy.page == 1 && legacy.sourceOffset == 0)
            check(legacy.readingPageCount == null)
            check(store.marks(oldId).single() == PageMark(1, "Original annotation", 0))
            NativeDocument.open(store.file(legacy), legacy).use { document ->
                val text = checkNotNull(document.text(legacy.page))
                check(text.startsWith("汐") && store.highlights(oldId).single().matches(text))
            }
            for ((keepVerticalRuns, id) in previewIds) {
                val promoted = books.getValue(id)
                check(promoted.keepVerticalRunsTogether == keepVerticalRuns)
                check(promoted.page == 1 && promoted.sourceOffset == 0)
                check(store.readerViewport(id, 1, 0)?.continuousFraction == .25f)
                NativeDocument.open(store.file(promoted), promoted).use { document ->
                    val expectedText = if (keepVerticalRuns) "潮汐" else "汐"
                    check(checkNotNull(document.text(promoted.page)).startsWith(expectedText))
                }
            }
            val modern = books.getValue(newId)
            check(modern.keepVerticalRunsTogether)
            (NativeDocument.open(store.file(modern), modern) as Epub).use { document ->
                val end = checkNotNull(document.pageAtChapterStart(1))
                check((0 until end).joinToString("") { document.text(it) } == expected)
                check(document.text(1).startsWith("潮汐"))
                check(document.verticalSpans(1).single() == EpubVerticalSpan(0, 2, "ちょうせき"))
                check(document.text(2) == "12終")
                check(document.verticalSpans(2).single() == EpubVerticalSpan(0, 2))
            }
            store.saveReaderViewport(oldId, ReaderOrigin(1, 0, continuousTextOffset = 2, continuousFraction = .25f))
            store.markFinished(oldId)
            check(store.startReread(oldId))
            store.setPosition(oldId, 1, 0, reopened = true)
            (NativeDocument.open(store.file(legacy), legacy) as Epub).use { before ->
                check(before.hasSplitVerticalRuns)
                (NativeDocument.open(store.file(legacy), legacy.copy(keepVerticalRunsTogether = true)) as Epub).use { after ->
                    check(!after.hasSplitVerticalRuns)
                    val invalid = TextHighlight(1, 1, 2, "X")
                    store.saveHighlight(oldId, invalid.page, invalid.start, invalid.end, "XX")
                    check(runCatching { store.upgradeVerticalPagination(oldId, before, after) }.isFailure)
                    check(!store.books().single { it.id == oldId }.keepVerticalRunsTogether)
                    check(store.marks(oldId).single() == PageMark(1, "Original annotation", 0))
                    store.deleteHighlight(oldId, invalid)
                    val moved = store.upgradeVerticalPagination(oldId, before, after)
                    check(moved.keepVerticalRunsTogether && moved.page == 1 && moved.sourceOffset == 1)
                    check(moved.readingPageCount == after.pageCount)
                    check(store.marks(oldId).single() == PageMark(1, "Original annotation", 1))
                    check(store.highlights(oldId).single().matches(after.text(1)))
                    check(store.upgradeVerticalPagination(oldId, before, after) == moved)
                }
            }
            check(store.cancelReread(oldId))
            val restored = store.books().single { it.id == oldId }
            check(restored.keepVerticalRunsTogether && restored.page == 1 && restored.sourceOffset == 1)
            val viewport = checkNotNull(store.readerViewport(oldId, restored.page, restored.sourceOffset))
            check(viewport.continuousTextOffset == 3 && viewport.continuousFraction == null)
        }
    }

    private fun verifyEpub(name: String, folder: File) {
        Library(targetContext, name, folder).use { library ->
            val book = context.assets.open("harbor-notes.epub").use { library.importBook("RENAMED.txt", it) }
            check(book.format == "EPUB" && book.title.startsWith("Harbor Notes") && book.author.isNotEmpty())
            NativeDocument.open(library.file(book)).use { document ->
                check(document.pageCount == 2)
                check(document.text(0)?.contains("The Lighthouse") == true)
                check(document.text(1)?.contains("The Tide Ledger") == true)
                check(document.sectionAt(0)?.title?.contains("The Lighthouse") == true)
                check(document.sectionAt(1)?.title?.contains("The Tide Ledger") == true)
                check(document.sectionAt(-1) == null)
            }
            val styled = context.assets.open("mobile-epub-emphasis.epub").use {
                library.importBook("mobile-epub-emphasis.epub", it)
            }
            NativeDocument.open(library.file(styled), styled).use { document ->
                val bold = (0 until document.pageCount).mapNotNull { page ->
                    val text = checkNotNull(document.text(page))
                    val fragments = document.emphasis(page).filter { it.style == android.graphics.Typeface.BOLD }
                        .map { text.substring(it.start, it.end) }
                    fragments.firstOrNull { it.contains("Bold start") || it.contains("lantern") || it.contains("Bold end") }
                }
                check(bold.size >= 2)
                check(bold.joinToString("") == "Bold start " + "lantern ".repeat(200) + "Bold end")
                val page = (0 until document.pageCount).single { document.text(it)?.contains("Harbor italic Daybreak") == true }
                val text = checkNotNull(document.text(page))
                val emphasis = document.emphasis(page).associate { text.substring(it.start, it.end) to it.style }
                check(emphasis["Harbor italic"] == android.graphics.Typeface.ITALIC)
                check(emphasis.keys.none { "Daybreak" in it })
                val styledText = (0 until document.pageCount).flatMap { index ->
                    val body = checkNotNull(document.text(index))
                    document.emphasis(index).map { body.substring(it.start, it.end).trim() to it.style }
                }
                check("CSS weight" to android.graphics.Typeface.BOLD in styledText)
                check("Inline tilt" to android.graphics.Typeface.ITALIC in styledText)
                check("Later sheet" to android.graphics.Typeface.BOLD in styledText)
                check("Later style" to android.graphics.Typeface.ITALIC in styledText)
                check(styledText.none { "CSS reset" in it.first })
                val epub = document as Epub
                val link = (0 until epub.pageCount).flatMap(epub::links).single()
                val target = checkNotNull(epub.text(checkNotNull(link.target)))
                val linkPage = (0 until epub.pageCount).single { epub.text(it)?.contains("Return to reset") == true }
                val illustration = epub.illustrations(linkPage).single()
                check(illustration.offset < checkNotNull(epub.text(linkPage)).indexOf("Return to reset"))
                check(target.substring(checkNotNull(link.targetOffset)).trimStart().startsWith("CSS reset"))
                check(document.sectionAt(page)?.title?.contains("The Lighthouse") == true)
            }
        }
    }

    private fun verifyEPUBReimportRestoresMissingOriginal() {
        val name = "epub-reimport-${UUID.randomUUID()}.db"
        val folder = File(targetContext.cacheDir, name)
        val original = context.assets.open("harbor-notes.epub").use { it.readBytes() }
        try {
            Library(targetContext, name, folder).use { library ->
                val book = library.importBook("Original.epub", original.inputStream())
                library.setPosition(book.id, 1, reopened = true, readingPageCount = 2)
                library.saveMark(book.id, 1, "Retained note")
                val expected = library.books().single()
                val stored = library.file(expected)
                check(stored.delete())
                check(library.importBook("Renamed.pdf", original.inputStream()) == expected)
                check(stored.readBytes().contentEquals(original))
                check(folder.listFiles()?.none { it.name.endsWith(".partial") } == true)
            }
            Library(targetContext, name, folder).use { reopened ->
                val book = reopened.books().single()
                check(book.page == 1 && book.readingPageCount == 2)
                check(reopened.marks(book.id).single().note == "Retained note")
                check(reopened.file(book).readBytes().contentEquals(original))
            }
        } finally {
            targetContext.deleteDatabase(name)
            folder.deleteRecursively()
        }
    }

    private fun verifyStructuredFormats(name: String, folder: File) {
        val fixtures = mapOf("fb2" to "FB2", "fb2.zip" to "FB2ZIP", "html" to "HTML", "docx" to "DOCX", "odt" to "ODT")
        Library(targetContext, name, folder).use { library ->
            for ((extension, label) in fixtures) {
                val asset = "harbor-notes.$extension"
                val book = context.assets.open(asset).use { library.importBook(asset, it) }
                check(book.format == label.replace("FB2ZIP", "FB2") && book.title == "Harbor Notes") {
                    "Unexpected metadata for $asset: ${book.format}, ${book.title}"
                }
                if (label != "HTML") check(book.author == "SeaReader Test Library")
                NativeDocument.open(library.file(book)).use { doc ->
                    val chapters = (0 until doc.pageCount).mapNotNull { page -> doc.pageTitle(page)?.takeIf { it.isNotBlank() } }
                    val text = (0 until doc.pageCount).joinToString("\n") { doc.text(it).orEmpty() }
                    check(chapters.size == 2 && text.contains("marker $label", ignoreCase = true)) {
                        "Missing chapter or readable text for $asset: $chapters"
                    }
                    check(text.indexOf(chapters.first()) in 0 until text.indexOf(chapters.last()))
                    check(!text.contains("<w:") && !text.contains("<section"))
                }
            }
        }
    }

    private fun verifyWordDocumentHeadings(name: String, folder: File) {
        val namespaces = listOf(
            "http://schemas.openxmlformats.org/wordprocessingml/2006/main",
            "http://purl.oclc.org/ooxml/wordprocessingml/main",
        )
        Library(targetContext, name, folder).use { library ->
            for (namespace in namespaces) {
                val archive = ByteArrayOutputStream()
                ZipOutputStream(archive).use { output ->
                    val parts = mapOf(
                        "[Content_Types].xml" to """<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"/>""",
                        "word/styles.xml" to """
                            <w:styles xmlns:w="$namespace">
                              <w:style w:type="paragraph" w:styleId="CustomA"><w:name w:val="Heading 1"/></w:style>
                              <w:style w:type="paragraph" w:styleId="CustomB"><w:pPr><w:outlineLvl w:val="1"/></w:pPr></w:style>
                            </w:styles>
                        """.trimIndent(),
                        "word/document.xml" to """
                            <w:document xmlns:w="$namespace"><w:body>
                              <w:p><w:pPr><w:pStyle w:val="CustomA"/></w:pPr><w:r><w:t>First custom heading</w:t></w:r></w:p>
                              <w:p><w:r><w:t xml:space="preserve">Kept </w:t></w:r><w:del><w:r><w:delText>Deleted revision</w:delText></w:r></w:del><w:ins><w:r><w:t>first paragraph.</w:t></w:r></w:ins></w:p>
                              <w:p><w:pPr><w:pStyle w:val="CustomB"/></w:pPr><w:r><w:t>Second custom heading</w:t></w:r></w:p>
                              <w:p><w:r><w:t>Second marker</w:t><w:tab/><w:t>after tab</w:t><w:br/><w:t>end.</w:t></w:r></w:p>
                            </w:body></w:document>
                        """.trimIndent(),
                    )
                    for ((path, value) in parts) {
                        output.putNextEntry(ZipEntry(path))
                        output.write(value.toByteArray(Charsets.UTF_8))
                        output.closeEntry()
                    }
                }
                val book = archive.toByteArray().inputStream().use { library.importBook("Word Headings QA.docx", it) }
                check(book.format == "DOCX")
                NativeDocument.open(library.file(book), book).use { document ->
                    check(document.pageCount == 2)
                    check(document.contents().map { it.title } == listOf("First custom heading", "Second custom heading"))
                    check(document.text(0)?.contains("Kept first paragraph.") == true)
                    check(document.text(0)?.contains("Deleted revision") == false)
                    check(document.text(1)?.contains("Second marker\tafter tab\nend.") == true)
                }
            }
        }
    }

    private fun verifyOpenDocumentVisibleText(name: String, folder: File) {
        Library(targetContext, name, folder).use { library ->
            val asset = "mobile-odt-visible-text.odt"
            val book = context.assets.open(asset).use { library.importBook(asset, it) }
            check(book.format == "ODT" && book.author == "SeaReader Test Library")
            NativeDocument.open(library.file(book), book).use { document ->
                check(document.pageCount == 2)
                check(document.contents().map { it.title } == listOf("Chapter 1: The Lighthouse", "Chapter 2: The Tide Ledger"))
                check(document.text(1)?.contains("ODT visible alpha1  omega.") == true)
                check((0 until document.pageCount).none { document.text(it)?.contains("Hidden") == true })
                val quote = "ODT visible alpha"
                val oldBody = "Hidden annotation " + quote
                library.saveHighlight(book.id, 2, oldBody.indexOf(quote), oldBody.length, oldBody)
                library.saveHighlightNote(book.id, library.highlightEntries(book.id).single(), "Retained ODT note")
                library.saveHighlight(book.id, 8, 0, 3, "the")
                library.repairOpenDocumentHighlights(book.id, document)
                val repaired = library.highlightEntries(book.id)
                val moved = repaired.single { it.quote == quote }
                check(moved.start.page == 1 && moved.start.matches(checkNotNull(document.text(1))))
                check(moved.note == "Retained ODT note")
                check(repaired.single { it.quote == "the" }.start.page == 8)
                library.repairOpenDocumentHighlights(book.id, document)
                check(library.highlightEntries(book.id) == repaired)
            }
        }
    }

    private fun verifyFB2Illustrations(name: String, folder: File) {
        Library(targetContext, name, folder).use { library ->
            val baseline = context.assets.open("mobile-cover.fb2").use {
                library.importBook("mobile-cover.fb2", it)
            }
            val expected = NativeDocument.open(library.file(baseline)).use { doc ->
                (0 until doc.pageCount).map { doc.pageTitle(it) to doc.text(it) }
            }
            for (asset in listOf("mobile-illustrated.fb2", "mobile-illustrated.fb2.zip")) {
                val book = context.assets.open(asset).use { library.importBook(asset, it) }
                NativeDocument.open(library.file(book)).use { doc ->
                    val pages = 0 until doc.pageCount
                    check(pages.map { doc.pageTitle(it) to doc.text(it) } == expected)
                    val figures = pages.flatMap { page ->
                        doc.illustrations(page).map { page to it }
                    }
                    check(figures.map { it.second.description } == listOf("行内插画", "港口插画"))
                    val (page, inline) = figures.first()
                    val paragraph = doc.text(page).orEmpty()
                    check(paragraph.substring(inline.offset).startsWith("marker FB2-cover"))
                    for ((_, figure) in figures) {
                        val bitmap = checkNotNull(doc.illustrationBitmap(figure.resource))
                        check(bitmap.width > 0 && bitmap.height > 0)
                        bitmap.recycle()
                    }
                }
            }
        }
    }

    private fun verifyFixedPageFormats(name: String, folder: File) {
        Library(targetContext, name, folder).use { library ->
            val comic = context.assets.open("harbor-notes.cbz").use { library.importBook("comic.cbz", it) }
            check(comic.format == "CBZ" && comic.title == "Harbor Notes" && comic.author == "SeaReader Test Library")
            NativeDocument.open(library.file(comic)).use { doc ->
                check(doc.pageCount == 3 && doc.text(0) == null)
                val expected = listOf(android.graphics.Color.rgb(45, 108, 106), android.graphics.Color.rgb(171, 101, 47),
                    android.graphics.Color.rgb(58, 119, 132))
                for ((page, accent) in expected.withIndex()) {
                    val image = checkNotNull(doc.render(page, 624))
                    check(image.getPixel(4, 4) == accent) { "Wrong natural page order for CBZ: $page" }
                    image.recycle()
                }
            }
            val replicaBytes = context.assets.open("harbor-notes.azw4").use { it.readBytes() }
            val replica = library.importBook("sample.azw4", replicaBytes.inputStream())
            check(replica.format == "AZW4" && replica.title == "Soundings at Low Tide")
            val replicaCache = File(folder, "replica-cache").apply { check(mkdir()) }
            val replicaMark = NativeDocument.open(library.file(replica), replica, outlineCache = replicaCache).use { doc ->
                check(doc.pageCount == 2 && doc.text(0) == null)
                check(doc.navigationContents == listOf(
                    NativeDocument.ContentsEntry(0, "Start of the harbor"),
                    NativeDocument.ContentsEntry(1, "Named end of the harbor", depth = 1)
                )) { doc.navigationContents }
                val pdf = checkNotNull(doc.pdfSource)
                val hits = checkNotNull(AndroidPdfSearch.find(pdf, "AZW4 2", mapOf(0 to "OCR-only phrase"),
                    targetContext.cacheDir)).hits
                check(hits.single().let { it.page == 1 && !it.fromOcr && it.bounds.isNotEmpty() }) { hits }
                val word = checkNotNull(AndroidPdfSearch.find(pdf, "Print", emptyMap(), targetContext.cacheDir))
                    .hits.first().bounds.first()
                val point = PointF(word.centerX(), word.centerY())
                val selected = checkNotNull(AndroidPdfSearch.select(pdf, 0, point, point, targetContext.cacheDir))
                check(selected.text == "Print" && selected.bounds.any { it.contains(point.x, point.y) }) { selected }
                val ocr = checkNotNull(AndroidPdfSearch.find(pdf, "OCR-only phrase", mapOf(0 to "OCR-only phrase"),
                    targetContext.cacheDir)).hits
                check(ocr.single().let { it.page == 0 && it.fromOcr && it.bounds.isEmpty() }) { ocr }
                val pages = (0 until doc.pageCount).map { page ->
                    val image = checkNotNull(doc.render(page, 612))
                    check(image.width == 612 && image.height == 792)
                    val pixels = IntArray(image.width * image.height)
                    image.getPixels(pixels, 0, image.width, 0, 0, image.width, image.height)
                    image.recycle()
                    check(pixels.any { it != android.graphics.Color.WHITE })
                    pixels.contentHashCode()
                }
                check(pages.distinct().size == 2)
                PdfHighlight(0, selected.text, selected.bounds, note = "Keep the first reading", style = PdfMarkStyle.MINT)
            }
            check(replicaCache.listFiles().orEmpty().isEmpty())
            val encrypted = replicaBytes.copyOf()
            val palmDoc = java.nio.ByteBuffer.wrap(encrypted).getInt(78)
            encrypted[palmDoc + 13] = 1
            val error = runCatching { library.importBook("protected.azw4", encrypted.inputStream()) }.exceptionOrNull()
            check((error as? DocumentReadFailure)?.messageResource == R.string.kindle_drm)

            val comicText = ReaderOcr.recognize(library.file(comic), 2)
            check(comicText.contains("WATER NOTES", ignoreCase = true)) { "CBZ OCR: $comicText" }
            val replicaText = ReaderOcr.recognize(library.file(replica), 1)
            check(replicaText.contains("Print Replica marker AZW4 2", ignoreCase = true)) { "AZW4 OCR: $replicaText" }
            library.saveOcr(comic.id, 2, comicText)
            library.saveOcr(replica.id, 1, replicaText)
            library.setPosition(comic.id, 2)
            library.setPosition(replica.id, 1)
            val baseline = ReadingExchange.export(library)
            library.savePdfHighlight(replica.id, replicaMark)
            val exported = ReadingExchange.export(library)
            check(exported.omitted == baseline.omitted)
            check(library.file(replica).readBytes().contentEquals(replicaBytes))
            val plan = ReadingExchange.prepare(exported.bytes.inputStream(), library)
            check(plan.changes.single { it.id == comic.id }.page == 2)
            val comicChange = plan.changes.single { it.id == comic.id }
            val replicaChange = plan.changes.single { it.id == replica.id }
            check(replicaChange.page == 1)
            check(replicaChange.pdfHighlights.single() == replicaMark)
            if (keepExchangeFixture) {
                File(targetContext.cacheDir, "azw4-highlight-android.json").writeBytes(exported.bytes)
                for (platform in listOf("ios", "macos")) {
                    val incoming = File(targetContext.cacheDir, "azw4-highlight-$platform.json")
                    if (!incoming.isFile) continue
                    val imported = incoming.inputStream().use { ReadingExchange.prepare(it, library) }
                        .changes.single { it.id == replica.id }
                    check(imported.pdfHighlights.single() == replicaMark) { platform }
                    library.applyExchange(listOf(imported, imported))
                    check(library.pdfHighlights(replica.id).single() == replicaMark) { platform }
                    println("PASS: AZW4 annotation read back from $platform")
                }
            }
            library.deletePdfHighlight(replica.id, replicaMark)
            check(comicChange.recognized == mapOf(2 to comicText))
            check(replicaChange.recognized == mapOf(1 to replicaText))
            library.saveOcr(comic.id, 2, "")
            library.saveOcr(replica.id, 1, "本机校对")
            library.applyExchange(plan.changes)
            Library(targetContext, name, folder).use { reopened ->
                NativeDocument.open(reopened.file(comic)).use { doc ->
                    ReaderOcr.search(doc, reopened.recognizedPages(comic.id), "water notes").single().let { hit ->
                        check(hit.page == 2 && hit.fromOcr && hit.excerpt.contains("water notes", ignoreCase = true))
                    }
                }
                val saved = reopened.pdfHighlights(replica.id, 0).single()
                check(saved.quote == "Print" && saved.style == PdfMarkStyle.MINT && saved.note == "Keep the first reading")
                NativeDocument.open(reopened.file(replica)).use { doc ->
                    ReaderOcr.search(doc, reopened.recognizedPages(replica.id), "本机校对").single().let { hit ->
                        check(hit.page == 1 && hit.fromOcr && hit.excerpt.contains("本机校对", ignoreCase = true))
                    }
                }
            }
        }
    }

    private fun verifyOriginalCovers(name: String, folder: File) {
        val ids = mutableListOf<String>()
        Library(targetContext, name, folder).use { library ->
            for (filename in listOf("mobile-cover-v2.epub", "mobile-cover-v3.epub", "harbor-notes.cbz", "mobile-cover.fb2", "mobile-cover.fb2.zip",
                         "mobile-cover.mobi", "mobile-cover.azw3", "mobile-cover-hybrid.mobi")) {
                val book = context.assets.open(filename).use { library.importBook(filename, it) }
                val cover = checkNotNull(library.coverFile(book))
                val image = checkNotNull(android.graphics.BitmapFactory.decodeFile(cover.path))
                check(maxOf(image.width, image.height) <= 256 && image.width < image.height)
                check(image.getPixel(1, 1) == android.graphics.Color.rgb(45, 108, 106))
                image.recycle()
                ids.add(book.id)
            }
            for (filename in listOf("harbor-notes.pdf", "harbor-notes.azw4")) {
                val book = context.assets.open(filename).use { library.importBook(filename, it) }
                val cover = checkNotNull(library.coverFile(book))
                val image = checkNotNull(android.graphics.BitmapFactory.decodeFile(cover.path))
                check(maxOf(image.width, image.height) == 256)
                NativeDocument.open(library.file(book), book).use { document ->
                    fun matches(page: Int): Boolean {
                        val rendered = checkNotNull(document.render(page, 256))
                        val expected = android.graphics.Bitmap.createScaledBitmap(rendered, image.width, image.height, true)
                        return try { image.sameAs(expected) } finally {
                            if (expected !== rendered) expected.recycle()
                            rendered.recycle()
                        }
                    }
                    check(matches(0) && !matches(1))
                }
                image.recycle()
                ids.add(book.id)
            }
            for (filename in listOf("harbor-notes.epub", "mobile-cover-missing.fb2", "mobile-cover-missing.mobi")) {
                val withoutCover = context.assets.open(filename).use { library.importBook(filename, it) }
                check(library.coverFile(withoutCover) == null && !library.canShowOriginalCover(withoutCover))
                NativeDocument.open(library.file(withoutCover), withoutCover).use { check(it.pageCount > 0) }
            }
        }
        Library(targetContext, name, folder).use { reopened ->
            for (id in ids) {
                val book = reopened.books().single { it.id == id }
                val cover = checkNotNull(reopened.coverFile(book))
                val before = cover.lastModified()
                check(reopened.coverFile(book) == cover && cover.lastModified() == before)
            }
        }
    }

    private fun verifyKindleGenIllustration(doc: NativeDocument) {
        val figures = (0 until doc.pageCount).flatMap { doc.illustrations(it) }
        check(figures.size == 1) { "${doc.format} KindleGen image references: $figures" }
        val bitmap = checkNotNull(doc.illustrationBitmap(figures.single().resource))
        try {
            check(bitmap.width == 420 && bitmap.height == 420) { "${doc.format}: ${bitmap.width}×${bitmap.height}" }
            val center = bitmap.getPixel(200, 200)
            check(kotlin.math.abs(android.graphics.Color.red(center) - 217) <= 3 &&
                kotlin.math.abs(android.graphics.Color.green(center) - 78) <= 3 &&
                kotlin.math.abs(android.graphics.Color.blue(center) - 89) <= 3)
        } finally {
            bitmap.recycle()
        }
    }

    private fun verifyKindleIllustrations(name: String, folder: File) {
        Library(targetContext, name, folder).use { library ->
            for ((filename, original) in listOf(
                "mobile-illustrated.mobi" to "Café — AAAAAA X",
                "mobile-illustrated.azw3" to "Réadable KF8 fragment 1",
                "mobile-svg-illustrated.azw3" to "Réadable KF8 fragment 1"
            )) {
                val book = context.assets.open(filename).use { library.importBook(filename, it) }
                NativeDocument.open(library.file(book), book).use { doc ->
                    val illustrated = (0 until doc.pageCount).single { doc.illustrations(it).isNotEmpty() }
                    val figure = doc.illustrations(illustrated).single()
                    val body = checkNotNull(doc.text(illustrated))
                    check(figure.description == "Harbor diagram" && figure.textLength == 1)
                    check(body.substring(0, figure.offset).contains(original))
                    check(body.substring(figure.offset + figure.textLength).contains("After illustration"))
                    val image = checkNotNull(doc.illustrationBitmap(figure.resource))
                    check(image.getPixel(1, 1) == android.graphics.Color.rgb(45, 108, 106))
                    image.recycle()
                    check(doc.navigationContents.size == 2)
                    if (filename == "mobile-svg-illustrated.azw3") {
                        val emphasis = doc.emphasis(illustrated).associate { body.substring(it.start, it.end) to it.style }
                        check(emphasis["After"] == android.graphics.Typeface.BOLD)
                        check(emphasis["illustration"] == android.graphics.Typeface.ITALIC)
                    }
                }
            }
        }
    }

    private fun verifyLegacyKindle(name: String, folder: File) {
        Library(targetContext, name, folder).use { library ->
            val mobi = context.assets.open("harbor-legacy.mobi").use { library.importBook("harbor-legacy.mobi", it) }
            check(mobi.format == "MOBI" && mobi.title == "Harbor dispatch")
            NativeDocument.open(library.file(mobi)).use { doc ->
                check(doc.pageCount == 2)
                check(doc.contents() == listOf(NativeDocument.ContentsEntry(0, "Départ du port"),
                    NativeDocument.ContentsEntry(1, "Retour au port", 1))) { "NCX: ${doc.contents()}" }
                check(doc.text(0)?.contains("Harbor dispatch") == true && doc.text(0)?.contains("Café — AAAAAA X") == true)
                val body = checkNotNull(doc.text(1))
                check(body.contains("Harbor return") && body.contains("Final entry."))
                val emphasis = doc.emphasis(1)
                for ((word, expected) in listOf(
                    "Final" to setOf(android.graphics.Typeface.BOLD, android.graphics.Typeface.ITALIC),
                    "entry." to setOf(android.graphics.Typeface.ITALIC)
                )) {
                    val start = body.indexOf(word)
                    val styles = emphasis.filter { it.start <= start && it.end >= start + word.length }.map { it.style }.toSet()
                    check(styles == expected) { "MOBI authored emphasis for $word: $styles" }
                }
            }
            val withoutIndex = context.assets.open("harbor-legacy-no-ncx.mobi").use {
                library.importBook("harbor-legacy-no-ncx.mobi", it)
            }
            NativeDocument.open(library.file(withoutIndex)).use { doc ->
                check(doc.contents().map { it.title } == listOf("Harbor dispatch", "Harbor return"))
                val body = checkNotNull(doc.text(0))
                val heading = "Harbor dispatch"
                val start = body.indexOf(heading)
                check(start >= 0 && doc.emphasis(0).any {
                    it.style == android.graphics.Typeface.ITALIC && it.start <= start && it.end >= start + heading.length
                }) { "MOBI generated contents lost authored heading emphasis" }
            }
            val cached = mapOf(
                "kindle-cp1252.mobi" to ("Libmobi test sample" to "This is a sample for testing libmobi project."),
                "kindle-ncx.azw" to ("libmobi ncx test" to "Test chapter 2"),
                "kindle-ncx.prc" to ("libmobi ncx test" to "Test chapter 2")
            )
            val bundled = context.assets.list("").orEmpty().toSet()
            for ((filename, expected) in cached) {
                if (filename !in bundled) continue
                val book = context.assets.open(filename).use { library.importBook(filename, it) }
                val expectedFormat = if (filename == "kindle-cp1252.mobi") "MOBI" else "AZW3"
                check(book.format == expectedFormat && book.title == expected.first) {
                    "$filename metadata: ${book.format}, ${book.title}"
                }
                NativeDocument.open(library.file(book)).use { doc ->
                    if (filename == "kindle-cp1252.mobi") {
                        check((0 until doc.pageCount).any { doc.text(it)?.contains(expected.second) == true }) {
                            "$filename heading text not found"
                        }
                    } else {
                        val entries = doc.contents()
                        check(entries.map { it.depth } == listOf(0, 0, 1, 1)) { "$filename nested NCX: $entries" }
                        val chapter = entries.single { it.title == "Test chapter 2" }
                        check(doc.text(chapter.page)?.contains("Test page 2") == true) { "$filename wrong NCX target: $chapter" }
                    }
                }
            }
        }
    }

    private fun verifyKf8(name: String, folder: File) {
        Library(targetContext, name, folder).use { library ->
            val styled = context.assets.open("mobile-styled-flow.azw3").use {
                library.importBook("mobile-styled-flow.azw3", it)
            }
            NativeDocument.open(library.file(styled), styled).use { doc ->
                val page = (0 until doc.pageCount).single { doc.text(it)?.contains("Beacon tide log") == true }
                fun styles(word: String, at: Int = page): Int {
                    val start = checkNotNull(doc.text(at)).indexOf(word)
                    check(start >= 0) { "Missing $word on page $at" }
                    return doc.emphasis(at).filter { it.start < start + word.length && it.end > start }
                        .fold(android.graphics.Typeface.NORMAL) { style, span -> style or span.style }
                }
                check(styles("Beacon") == android.graphics.Typeface.BOLD_ITALIC)
                check(styles("tide") == android.graphics.Typeface.NORMAL)
                check(styles("log") == android.graphics.Typeface.BOLD)
                val contents = doc.contents()
                check(contents.map { it.title } == listOf("Départ à l’aube", "Retour au crépuscule"))
                val target = contents.last().page
                check(doc.text(target)?.startsWith("chapter anchor") == true)
                check(styles("Before", target - 1) == android.graphics.Typeface.BOLD_ITALIC)
                check(styles("chapter anchor", target) == android.graphics.Typeface.BOLD_ITALIC)
                check(styles("Direct", target) == android.graphics.Typeface.NORMAL)
                check(styles("Nested", target) == android.graphics.Typeface.ITALIC)
                check(styles("Daybreak", target) == android.graphics.Typeface.NORMAL)
                check((0 until doc.pageCount).none { doc.text(it)?.contains(".signal") == true })
            }
            val priority = context.assets.open("mobile-priority-flow.azw3").use {
                library.importBook("mobile-priority-flow.azw3", it)
            }
            NativeDocument.open(library.file(priority), priority).use { doc ->
                for ((word, expected) in listOf(
                    "Réadable KF8 fragment 1" to setOf(Typeface.BOLD, Typeface.ITALIC),
                    "InheritedRoot" to setOf(Typeface.ITALIC), "RootReset" to emptySet()
                )) {
                    val page = (0 until doc.pageCount).single { doc.text(it)?.contains(word) == true }
                    val start = checkNotNull(doc.text(page)).indexOf(word)
                    val spans = doc.emphasis(page).filter { it.start < start + word.length && it.end > start }
                    val styles = spans.fold(Typeface.NORMAL) { flags, span -> flags or span.style }
                    check(styles == expected.fold(Typeface.NORMAL) { flags, style -> flags or style }) { "$word: $spans" }
                }
                for ((word, style) in listOf("Priority" to Typeface.BOLD, "Author" to Typeface.BOLD,
                    "TiltOnly" to Typeface.ITALIC, "WeightOnly" to Typeface.BOLD, "PlainChild" to null,
                    "IDWeight" to Typeface.BOLD, "RepeatedClass" to Typeface.ITALIC,
                    "ScreenOnly" to Typeface.BOLD, "AfterMedia" to Typeface.ITALIC,
                    "LinkedScreen" to Typeface.BOLD, "InlineScreen" to Typeface.ITALIC, "InlinePrint" to null, "LinkedPrint" to null,
                    "LinkedAgain" to Typeface.BOLD, "IndependentSheet" to Typeface.ITALIC,
                    "InlineURL" to Typeface.ITALIC, "QuotedStyle" to Typeface.BOLD,
                    "NestedRelay" to Typeface.BOLD, "DirectRelay" to Typeface.ITALIC, "OutsideRelay" to null)) {
                    val page = (0 until doc.pageCount).single { doc.text(it)?.contains(word) == true }
                    val start = checkNotNull(doc.text(page)).indexOf(word)
                    val spans = doc.emphasis(page).filter { it.start < start + word.length && it.end > start }
                    check(spans.map { it.style }.toSet() == setOfNotNull(style)) { "$word: $spans" }
                }
            }
            val source = context.assets.open("harbor-reflow.azw3").use { it.readBytes() }
            val book = library.importBook("harbor-reflow.azw3", source.inputStream())
            check(book.format == "AZW3" && book.title == "Harbor KF8")
            NativeDocument.open(library.file(book)).use { doc ->
                val entries = doc.contents()
                check(entries == listOf(NativeDocument.ContentsEntry(0, "Départ à l’aube"),
                    NativeDocument.ContentsEntry(2, "Retour au crépuscule", 1))) { "KF8 NCX: $entries" }
                check(doc.text(entries.first().page)?.contains("Réadable KF8 fragment 1") == true)
                check(doc.text(entries.last().page)?.contains("Réadable KF8 fragment 2") == true)
                check(doc.text(1)?.contains("Harbor dusk") == true)
                check((0 until doc.pageCount).none { doc.text(it)?.contains("exclude-from-text") == true })
            }
            val hybridBytes = context.assets.open("harbor-hybrid.mobi").use { it.readBytes() }
            val hybrid = library.importBook("harbor-hybrid.mobi", hybridBytes.inputStream())
            check(hybrid.format == "AZW3")
            NativeDocument.open(library.file(hybrid)).use { doc ->
                val contents = doc.contents()
                check(contents.map { it.title } == listOf("Départ à l’aube", "Retour au crépuscule"))
                check(doc.text(contents.last().page)?.contains("Réadable KF8 fragment 2") == true)
                check((0 until doc.pageCount).none { doc.text(it)?.contains("Legacy-only") == true })
            }
            library.writableDatabase.execSQL("UPDATE books SET format = 'MOBI' WHERE id = ?", arrayOf(hybrid.id))
            val old = library.books().single { it.id == hybrid.id }
            val savedPage = NativeDocument.open(library.file(old), old).use { legacy ->
                check(legacy.format == "MOBI")
                (0 until legacy.pageCount).first { legacy.text(it)?.contains("Legacy-only text.") == true }
            }
            check(savedPage == 1)
            library.setPosition(old.id, savedPage)
            library.saveMark(old.id, savedPage, "Saved before upgrade")
            val duplicate = library.importBook("renamed-hybrid.mobi", hybridBytes.inputStream())
            check(duplicate.id == old.id && duplicate.format == "MOBI" && duplicate.page == savedPage)
            NativeDocument.open(library.file(duplicate), duplicate).use { restored ->
                check(restored.text(duplicate.page)?.contains("Legacy-only text.") == true)
                check(library.marks(duplicate.id).single() == PageMark(savedPage, "Saved before upgrade"))
            }
            val hybridDirectory = java.nio.ByteBuffer.wrap(hybridBytes)
            val secondHeader = hybridDirectory.getInt(78 + 3 * 8)
            hybridBytes[secondHeader + 13] = 1
            val protected = runCatching { library.importBook("protected-hybrid.mobi", hybridBytes.inputStream()) }
            val failure = protected.exceptionOrNull() as? DocumentReadFailure
            check(failure?.messageResource == R.string.kindle_drm)
            val messages = listOf("zh-Hans", "en", "ja").map { language ->
                val configuration = android.content.res.Configuration(targetContext.resources.configuration)
                configuration.setLocale(java.util.Locale.forLanguageTag(language))
                targetContext.createConfigurationContext(configuration).getString(R.string.kindle_drm)
            }
            check(messages.toSet().size == 3 && messages.all { "DRM" in it })
            check(messages[1] == "This Kindle file is protected by DRM. Import a DRM-free file.")
            hybridBytes[hybridDirectory.getInt(78 + 2 * 8)] = 0
            val fallbackHybrid = library.importBook("legacy-hybrid.mobi", hybridBytes.inputStream())
            check(fallbackHybrid.format == "MOBI")
            NativeDocument.open(library.file(fallbackHybrid)).use { doc ->
                check((0 until doc.pageCount).any { doc.text(it)?.contains("Legacy-only text.") == true })
            }
            hybridFixture?.let { fixture ->
                val connection = java.net.URL(fixture).openConnection()
                connection.connectTimeout = 10_000
                connection.readTimeout = 10_000
                val book = connection.getInputStream().use { library.importBook("kindlegen-hybrid.mobi", it) }
                check(book.format == "AZW3" && book.title == "Libmobi test sample")
                NativeDocument.open(library.file(book)).use { doc ->
                    check((0 until doc.pageCount).any {
                        doc.text(it)?.contains("This is a sample for testing libmobi project.") == true
                    })
                    check(doc.contents().any { it.title.contains("Main page") })
                    verifyKindleGenIllustration(doc)
                }
                NativeDocument.open(library.file(book), book.copy(format = "MOBI")).use { legacy ->
                    check(legacy.format == "MOBI")
                    verifyKindleGenIllustration(legacy)
                }
            }
            val malformed = source.copyOf()
            val bytes = java.nio.ByteBuffer.wrap(malformed)
            val headerOffset = bytes.getInt(78)
            bytes.putInt(headerOffset + 0xF4, 0)
            val fallback = library.importBook("bad-ncx.azw3", malformed.inputStream())
            NativeDocument.open(library.file(fallback)).use { doc ->
                check(doc.contents().map { it.title } == listOf("Harbor dawn", "Harbor dusk"))
            }
            bytes.putInt(headerOffset + 0xF8, 0)
            check(runCatching { library.importBook("bad-structure.azw3", malformed.inputStream()) }.isFailure)
            if ("kindle-kf8.azw3" in context.assets.list("").orEmpty()) {
                val shared = context.assets.open("kindle-kf8.azw3").use { library.importBook("kindle-kf8.azw3", it) }
                check(shared.format == "AZW3" && shared.title == "font")
                NativeDocument.open(library.file(shared)).use { doc ->
                    val text = (0 until doc.pageCount).joinToString("\n") { doc.text(it).orEmpty() }
                    check(text.contains("Font obfuscation test"))
                    check(!text.contains("font-size: 1em"))
                }
            }
        }
    }

    private fun verifyHuffCdic(name: String, folder: File) {
        Library(targetContext, name, folder).use { library ->
            val source = context.assets.open("harbor-huff.mobi").use { it.readBytes() }
            val book = library.importBook("harbor-huff.mobi", source.inputStream())
            check(book.format == "MOBI" && book.title == "Huffman Harbor")
            NativeDocument.open(library.file(book)).use { doc ->
                check(doc.pageCount == 2 && doc.pageTitle(1) == "Return")
                check(doc.text(0)?.contains("Harbor Harbor") == true)
                check(doc.text(1)?.contains("End of the dispatch.") == true)
            }
            val cyclic = source.copyOf()
            val fields = java.nio.ByteBuffer.wrap(cyclic)
            val firstCdic = fields.getInt(78 + 3 * 8)
            val phrase = firstCdic + 16 + (fields.getShort(firstCdic + 18).toInt() and 0xffff) + 2
            cyclic[phrase] = 254.toByte()
            val error = runCatching { library.importBook("cycle.mobi", cyclic.inputStream()) }.exceptionOrNull()
            check(error?.message?.contains("循环") == true)
            val bundled = context.assets.list("").orEmpty().toSet()
            if ("sample-unicode-huffdic.mobi" in bundled && "sample-unicode-uncompressed.mobi" in bundled) {
                fun read(asset: String): List<String?> {
                    val sample = context.assets.open(asset).use { library.importBook(asset, it) }
                    return NativeDocument.open(library.file(sample)).use { doc ->
                        (0 until doc.pageCount).map(doc::text)
                    }
                }
                val compressed = read("sample-unicode-huffdic.mobi")
                val plain = read("sample-unicode-uncompressed.mobi")
                check(compressed.size > 1 && compressed == plain) { "KindleGen compressed text differs from its uncompressed twin" }
            }
        }
    }

    private fun verifySources(folder: File) {
        val base = BookSources.address("https://reader.invalid/catalog/mobile-rss.xml")
        val rss = context.assets.open("mobile-rss.xml").use { BookSources.parse(it, base) }
        check(rss.title == "Harbor Library")
        check(rss.entries.map { it.title } == listOf("harbor-notes.epub", "News", "Invalid download"))
        check(rss.entries[0].links.single().url.toString() == "https://reader.invalid/catalog/books/harbor-notes.epub")
        check(rss.entries[1].links.single().action == CatalogLink.Action.WEB && rss.entries[2].links.isEmpty())
        val opds = context.assets.open("mobile-opds.xml").use { BookSources.parse(it, base) }
        check(opds.next.toString() == "https://reader.invalid/catalog/next.xml")
        check(opds.entries.map { it.links.single().action } == listOf(CatalogLink.Action.DOWNLOAD, CatalogLink.Action.CATALOG))
        val paged = BookSources.parse(
            """
            <feed xmlns="http://www.w3.org/2005/Atom">
              <title>Paged catalog</title>
              <link rel="next" href="file:///unavailable.xml"/>
              <link rel="next" href="?page=2&amp;cursor=a%2Fb#results"/>
              <link rel="next" href="?page=3"/>
            </feed>
            """.trimIndent().byteInputStream(),
            BookSources.address("https://reader.invalid/catalog/office%20books.xml?page=1")
        )
        check(paged.next.toString() ==
            "https://reader.invalid/catalog/office%20books.xml?page=2&cursor=a%2Fb")
        val downloads = BookSources.parse(
            """
            <rss version="2.0"><channel><title>Archive</title>
              <item><title>Print Replica</title><enclosure url="books/scan.AZW4?store=1" type="application/pdf"/></item>
              <item><title>Legacy</title><enclosure url="books/notes.mobi" type="application/octet-stream"/></item>
              <item><title>Comic</title><enclosure url="books/download?id=9" type="application/vnd.comicbook+zip; version=1"/></item>
              <item><title>Kindle</title><enclosure url="books/collection" type="application/vnd.amazon.ebook"/></item>
              <item><title>PalmDOC</title><enclosure url="books/legacy" type="application/x-mobipocket-ebook"/></item>
              <item><title>Comic alias</title><enclosure url="books/comic" type="application/x-cbz"/></item>
              <item><title>FictionBook</title><enclosure url="books/fiction" type="application/fb2+xml"/></item>
              <item><title>FictionBook alias</title><enclosure url="books/fiction2" type="text/fb2+xml"/></item>
              <item><title>Unknown</title><enclosure url="books/unknown" type="application/octet-stream"/></item>
            </channel></rss>
            """.trimIndent().byteInputStream(), base
        )
        check(downloads.entries.map { it.links.single().filename } ==
            listOf("Print Replica.azw4", "Legacy.mobi", "Comic.cbz", "Kindle.azw3", "PalmDOC.mobi",
                "Comic alias.cbz", "FictionBook.fb2", "FictionBook alias.fb2", "Unknown.book"))
        for ((title, fixture) in listOf("Kindle" to "harbor-reflow.azw3", "PalmDOC" to "harbor-legacy.mobi")) {
            val link = downloads.entries.single { it.title == title }.links.single()
            val preview = File(folder, link.filename)
            context.assets.open(fixture).use { input -> preview.outputStream().use { input.copyTo(it) } }
            NativeDocument.open(preview).use { document ->
                check(document.format.equals(preview.extension, ignoreCase = true) && !document.text(0).isNullOrBlank())
            }
        }
        println("PASS: extensionless catalog MIME aliases reach native MOBI and AZW3 previews")
        val repeated = BookSources.parse(
            """
            <rss version="2.0"><channel><title>Archive</title>
              <item>
                <link>books/harbor.epub</link>
                <enclosure url="books/harbor.epub" type="application/epub+zip"/>
                <link>about.html</link>
              </item>
              <item>
                <enclosure url="books/tides.epub" type="application/epub+zip"/>
                <link>books/tides.epub</link>
              </item>
            </channel></rss>
            """.trimIndent().byteInputStream(), base
        )
        check(repeated.entries.map { it.title } == listOf("harbor.epub", "tides.epub"))
        check(repeated.entries.map { entry -> entry.links.map { it.action } } == listOf(
            listOf(CatalogLink.Action.DOWNLOAD, CatalogLink.Action.WEB), listOf(CatalogLink.Action.DOWNLOAD)
        ))
        val mixedBases = BookSources.parse(
            """
            <rss version="2.0"><channel><title>Mixed bases</title>
              <item xml:base="file:///private/"><title>Unavailable base</title>
                <enclosure xml:base="https://reader.invalid/" url="ignored.epub"/>
              </item>
              <item xml:base="books/"><title>Available book</title>
                <enclosure xml:base="https://[" url="ignored.epub"/>
                <enclosure url="harbor.epub" type="application/epub+zip"/>
              </item>
            </channel></rss>
            """.trimIndent().byteInputStream(), base
        )
        check(mixedBases.entries[0].links.isEmpty())
        check(mixedBases.entries[1].links.single().url.toString() ==
            "https://reader.invalid/catalog/books/harbor.epub")
        check(runCatching { BookSources.parse("<!DOCTYPE rss><rss/>".byteInputStream(), base) }.isFailure)
    }

    private fun verifyLibrarySort() {
        val now = 1_800_000_000_000L
        val a = Book("a", "Alpha", "TXT", now, 0, 0, false, "")
        val b = Book("b", "Bravo", "PDF", now - 30, now + 2, 0, false, "Zed")
        val c = Book("c", "Charlie", "EPUB", now - 10, 0, 0, false, "Ava")
        val books = listOf(c, a, b)
        check(LibrarySort.TITLE.apply(books).map { it.id } == listOf("a", "b", "c"))
        check(LibrarySort.AUTHOR.apply(books).map { it.id } == listOf("c", "b", "a"))
        check(LibrarySort.FORMAT.apply(books).map { it.id } == listOf("c", "b", "a"))
        check(LibrarySort.RECENT.apply(books).map { it.id } == listOf("b", "a", "c"))
        check(LibrarySort.FINISHED.apply(listOf(a, b.copy(finished = now - 20), c.copy(finished = now)))
            .map { it.id } == listOf("c", "b", "a"))
    }

    private fun verifyShelfArrivals() {
        val now = 1_800_000_000_000L
        val older = Book("older", "Older", "TXT", now - 86_400_000L, now, 0, false, "")
        val next = older.copy(id = "next", imported = now - 86_399_999L)
        val latest = older.copy(id = "latest", imported = now, opened = 0)
        val future = older.copy(id = "future", imported = now + 60_000L, opened = 0)
        val recent = listOf(future, older, next, latest)
        check(ShelfArrivals.home(recent, now).map { it.id } == listOf("latest", "next", "future", "older"))
        check(ShelfArrivals.nextChange(recent, now) == now + 1)
        check(ShelfArrivals.home(recent, now + 1).map { it.id } == listOf("latest", "future", "older", "next"))
        check(ShelfArrivals.nextChange(recent, now + 1) == future.imported)
        check(!ShelfArrivals.isNew(older, now) && !ShelfArrivals.isNew(future, now))
    }

    private fun verifyDownloadQueue(fixture: String) {
        val queue = SourceDownloads(targetContext)
        val saved = queue.wifiOnly
        val ids = mutableListOf<Long>()
        val url = BookSources.address(fixture)
        val name = "Queue test ${UUID.randomUUID()}.epub"
        try {
            queue.wifiOnly = true
            check(SourceDownloads(targetContext).wifiOnly)
            queue.wifiOnly = false
            val missing = queue.enqueue(url.resolve("missing-${UUID.randomUUID()}.epub"), name).also(ids::add)
            awaitDownload(queue, missing, DownloadManager.STATUS_FAILED)

            val cancelled = queue.enqueue(url, name).also(ids::add)
            check(SourceDownloads(targetContext).enqueue(url, "Duplicate QA.epub") == cancelled)
            queue.cancel(cancelled)
            val reopened = SourceDownloads(targetContext)
            val cancelledJob = reopened.records().single { it.id == cancelled }
            check(cancelledJob.status == SourceDownloads.CANCELLED)
            check(runCatching { reopened.open(cancelled).close() }.isFailure)
            val newer = queue.enqueue(url.resolve("missing-newer-${UUID.randomUUID()}.epub"), name).also(ids::add)
            val retry = reopened.retry(cancelledJob).also(ids::add)
            val persisted = SourceDownloads(targetContext).records()
            check(persisted.none { it.id == cancelled })
            check(persisted.single { it.id == retry }.let {
                it.url == url && it.name == name && it.queueOrder == cancelledJob.queueOrder
            })
            val relevant = persisted.filter { it.id in setOf(missing, newer, retry) }.map { it.id }
            check(relevant == listOf(newer, retry, missing)) { relevant }
            check(runCatching { reopened.retry(cancelledJob) }.isFailure)
            awaitDownload(reopened, retry, DownloadManager.STATUS_SUCCESSFUL)
            check(SourceDownloads(targetContext).enqueue(url, "Duplicate QA.epub") == retry)
            check(reopened.records().single { it.url == url }.let { it.id == retry && it.name == name })
            val previewCache = File(targetContext.cacheDir, "preview-restart-${UUID.randomUUID()}").apply {
                check(mkdir())
            }
            try {
                val orphan = File(previewCache, "seareader-preview-orphan.book").apply { writeText("old preview") }
                val retained = File(previewCache, "other.book").apply { writeText("other cache entry") }
                val first = reopened.copyPreview(retry, previewCache)
                val second = reopened.copyPreview(retry, previewCache)
                check(!orphan.exists() && retained.isFile && first.isFile && second.isFile && first != second)
                check(first.readBytes().contentEquals(second.readBytes()))
                check(first.delete() && second.isFile)
                NativeDocument.open(second).use { check(it.pageCount > 1) }
                check(second.delete())
                check(reopened.open(retry).use { it.read() } == 'P'.code)
            } finally {
                previewCache.deleteRecursively()
            }

            val db = "download-arrival-${UUID.randomUUID()}.db"
            val folder = File(targetContext.cacheDir, db)
            try {
                Library(targetContext, db, folder).use { library ->
                    check(library.books().isEmpty())
                    val before = System.currentTimeMillis()
                    val imported = reopened.open(retry).use { library.importBook(name, it) }
                    check(imported.imported >= before && ShelfArrivals.isNew(imported, System.currentTimeMillis()))
                    reopened.recordImport(retry, imported.id)
                    check(SourceDownloads(targetContext).records().single { it.id == retry }.let {
                        it.status == DownloadManager.STATUS_SUCCESSFUL && it.libraryBookId == imported.id
                    })
                    val duplicate = reopened.open(retry).use { library.importBook(name, it) }
                    check(duplicate.imported == imported.imported && library.books().size == 1)
                    val separator = if (url.query == null) "?" else "&"
                    val secondUrl = BookSources.address("$url${separator}clear=second")
                    val second = queue.enqueue(secondUrl, name).also(ids::add)
                    awaitDownload(queue, second, DownloadManager.STATUS_SUCCESSFUL)
                    reopened.removeCompleted(setOf(retry, second, missing))
                    reopened.recordImport(retry, imported.id)
                    val afterClear = SourceDownloads(targetContext).records()
                    check(afterClear.none { it.id == retry || it.id == second })
                    check(afterClear.single { it.id == missing }.status == DownloadManager.STATUS_FAILED)
                    check(runCatching { reopened.open(retry).close() }.isFailure)
                    check(runCatching { reopened.open(second).close() }.isFailure)
                    check(library.file(imported).isFile && library.books().single() == imported)
                }
            } finally {
                targetContext.deleteDatabase(db)
                folder.deleteRecursively()
            }
        } finally {
            ids.forEach { queue.remove(it) }
            queue.wifiOnly = saved
        }
    }

    private fun verifyDownloadQueueWriteFailure(fixture: String, faultFixture: String?) {
        val preferencesName = "source-downloads-write-test-${UUID.randomUUID()}"
        val preferences = targetContext.getSharedPreferences(preferencesName, Context.MODE_PRIVATE)
        val journal = targetContext.getSharedPreferences("$preferencesName-enqueue", Context.MODE_PRIVATE)
        var failCommit = false
        var interruptAfterCommit = false
        val failingPreferences = object : SharedPreferences by preferences {
            override fun edit(): SharedPreferences.Editor {
                val editor = preferences.edit()
                return object : SharedPreferences.Editor by editor {
                    override fun putString(key: String?, value: String?) = apply { editor.putString(key, value) }
                    override fun remove(key: String?) = apply { editor.remove(key) }

                    override fun commit(): Boolean {
                        if (!failCommit) {
                            val saved = editor.commit()
                            if (interruptAfterCommit) {
                                interruptAfterCommit = false
                                check(saved)
                                error("Simulated interruption after queue commit")
                            }
                            return saved
                        }
                        failCommit = false
                        // Android applies the edit to memory even when the disk write fails.
                        editor.apply()
                        return false
                    }
                }
            }
        }
        val isolated = object : ContextWrapper(targetContext) {
            override fun getSharedPreferences(name: String?, mode: Int): SharedPreferences = when (name) {
                "source_downloads" -> failingPreferences
                "source_download_settings" -> preferences
                "source_download_enqueue" -> journal
                else -> super.getSharedPreferences(name, mode)
            }
        }
        val queue = SourceDownloads(isolated)
        val manager = isolated.getSystemService(DownloadManager::class.java)
        val url = BookSources.address(fixture)
        val ids = mutableListOf<Long>()
        try {
            for (cancel in listOf(true, false)) {
                val id = queue.enqueue(url, "Queue write fault ${UUID.randomUUID()}.epub").also(ids::add)
                awaitDownload(queue, id, DownloadManager.STATUS_SUCCESSFUL)
                val original = queue.open(id).use { it.readBytes() }
                val record = queue.records().single { it.id == id }
                val change: () -> Unit = if (cancel) ({ queue.cancel(id) }) else ({ queue.remove(id) })
                failCommit = true
                check(runCatching(change).isFailure)
                val reopened = SourceDownloads(isolated)
                check(reopened.records().singleOrNull { it.id == id } == record) {
                    "Queue state changed after a failed ${if (cancel) "cancel" else "remove"} write"
                }
                check(reopened.open(id).use { it.readBytes() }.contentEquals(original))
                interruptAfterCommit = true
                check(runCatching(change).exceptionOrNull()?.message == "Simulated interruption after queue commit")
                manager.query(DownloadManager.Query().setFilterById(id)).use { check(it.moveToFirst()) }
                check(runCatching { reopened.open(id).close() }.isFailure)
                if (cancel) {
                    check(reopened.records().single { it.id == id }.status == SourceDownloads.CANCELLED)
                } else {
                    failCommit = true
                    val interruptedCleanup = reopened.snapshot()
                    check(interruptedCleanup.records.none { it.id == id })
                    check(interruptedCleanup.needsMonitoring) { "Hidden removal still needs a cleanup retry" }
                    val recovered = reopened.snapshot()
                    check(recovered.records.none { it.id == id } && !recovered.needsMonitoring)
                    check(!preferences.contains(id.toString()))
                }
                check(runCatching { reopened.open(id).close() }.isFailure)
                manager.query(DownloadManager.Query().setFilterById(id)).use { check(!it.moveToFirst()) }
            }

            val replaced = queue.enqueue(url, "Queue replacement ${UUID.randomUUID()}.epub").also(ids::add)
            awaitDownload(queue, replaced, DownloadManager.STATUS_SUCCESSFUL)
            val key = replaced.toString()
            val previous = JSONObject(checkNotNull(preferences.getString(key, null))).put("cancelled", true)
            check(preferences.edit().putString(key, previous.toString()).commit())
            val retry = queue.records().single { it.id == replaced }
            val systemIds = manager.query(DownloadManager.Query()).use { rows ->
                val column = rows.getColumnIndexOrThrow(DownloadManager.COLUMN_ID)
                buildSet { while (rows.moveToNext()) add(rows.getLong(column).toString()) }
            }
            check(journal.edit().putStringSet("knownDownloadIds", systemIds).commit())
            val uncommitted = manager.enqueue(DownloadManager.Request(android.net.Uri.parse(url.toString()))
                .setTitle("Interrupted replacement QA.epub")).also(ids::add)
            manager.query(DownloadManager.Query().setFilterById(uncommitted)).use { check(it.moveToFirst()) }
            check(SourceDownloads(isolated).records().single { it.id == replaced } == retry)
            manager.query(DownloadManager.Query().setFilterById(uncommitted)).use { check(!it.moveToFirst()) }
            manager.query(DownloadManager.Query().setFilterById(replaced)).use { check(it.moveToFirst()) }
            check(!journal.contains("knownDownloadIds"))
            val priorKeys = preferences.all.keys
            interruptAfterCommit = true
            check(runCatching { queue.retry(retry) }.exceptionOrNull()?.message == "Simulated interruption after queue commit")
            val replacement = (preferences.all.keys - priorKeys).single().toLong().also(ids::add)
            manager.query(DownloadManager.Query().setFilterById(replaced)).use { check(it.moveToFirst()) }
            check(runCatching { queue.retry(retry) }.isFailure)
            val reopened = SourceDownloads(isolated)
            awaitDownload(reopened, replacement, DownloadManager.STATUS_SUCCESSFUL)
            val records = reopened.records()
            check(records.none { it.id == replaced })
            check(records.single { it.id == replacement }.queueOrder == retry.queueOrder)
            check(reopened.open(replacement).use { it.read() } == 'P'.code)
            manager.query(DownloadManager.Query().setFilterById(replaced)).use { check(!it.moveToFirst()) }

            if (faultFixture != null) {
                val html = BookSources.address(faultFixture).resolve("/faults/${UUID.randomUUID()}/page.epub")
                val rejected = queue.enqueue(html, "Rejected response QA.epub").also(ids::add)
                val query = DownloadManager.Query().setFilterById(rejected)
                val deadline = SystemClock.elapsedRealtime() + 15_000
                var ready: Boolean
                do {
                    ready = manager.query(query).use {
                        it.moveToFirst() && it.getInt(it.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS)) ==
                            DownloadManager.STATUS_SUCCESSFUL
                    }
                    if (!ready) Thread.sleep(100)
                } while (!ready && SystemClock.elapsedRealtime() < deadline)
                check(ready)

                failCommit = true
                val deferred = queue.records().single { it.id == rejected }
                check(deferred.status == DownloadManager.STATUS_FAILED)
                check(deferred.rejection == SourceDownloads.Rejection.UNEXPECTED_HTML && deferred.needsCleanup)
                manager.query(query).use { check(it.moveToFirst()) }

                interruptAfterCommit = true
                check(runCatching { queue.records() }.exceptionOrNull()?.message == "Simulated interruption after queue commit")
                manager.query(query).use { check(it.moveToFirst()) }
                val recovered = SourceDownloads(isolated)
                check(runCatching { recovered.open(rejected).close() }.isFailure)
                val record = recovered.records().single { it.id == rejected }
                check(record.status == DownloadManager.STATUS_FAILED)
                check(record.rejection == SourceDownloads.Rejection.UNEXPECTED_HTML && !record.needsCleanup)
                manager.query(query).use { check(!it.moveToFirst()) }
            }
        } finally {
            failCommit = false
            interruptAfterCommit = false
            ids.forEach { queue.remove(it) }
            manager.remove(*ids.toLongArray())
            deleteTestPreferences(preferencesName)
            deleteTestPreferences("$preferencesName-enqueue")
        }
    }

    private fun verifyWifiOnlyDownload(fixture: String) {
        val manager = targetContext.getSystemService(DownloadManager::class.java)
        val queue = SourceDownloads(targetContext)
        val saved = queue.wifiOnly
        val url = BookSources.address(fixture)
        val ids = mutableListOf<Long>()
        fun fixtureFor(scenario: String): java.net.URI {
            val separator = if (url.query == null) "?" else "&"
            return BookSources.address("$url${separator}scenario=$scenario")
        }
        try {
            queue.wifiOnly = true
            val wifiOnly = queue.enqueue(fixtureFor("wifi-only"), "Wi-Fi-only QA.epub").also(ids::add)
            queue.wifiOnly = false
            val unrestricted = queue.enqueue(fixtureFor("unrestricted"), "Unrestricted QA.epub").also(ids::add)
            awaitDownload(queue, unrestricted, DownloadManager.STATUS_SUCCESSFUL)

            fun retryWithPolicy(original: Long, wifi: Boolean): Long {
                queue.cancel(original)
                val reopened = SourceDownloads(targetContext)
                val cancelled = reopened.records().single { it.id == original }
                check(cancelled.status == SourceDownloads.CANCELLED && cancelled.wifiOnly != wifi)
                reopened.wifiOnly = wifi
                val replacement = reopened.retry(cancelled).also(ids::add)
                val persisted = SourceDownloads(targetContext).records()
                check(persisted.none { it.id == original })
                check(persisted.single { it.id == replacement }.let {
                    it.wifiOnly == wifi && it.url == cancelled.url &&
                        it.name == cancelled.name && it.queueOrder == cancelled.queueOrder
                })
                return replacement
            }

            queue.wifiOnly = true
            val restricted = queue.enqueue(fixtureFor("retry-cellular"), "Retry with cellular QA.epub").also(ids::add)
            val cellularRetry = retryWithPolicy(restricted, wifi = false)
            awaitDownload(queue, cellularRetry, DownloadManager.STATUS_SUCCESSFUL)
            check(queue.open(cellularRetry).use { it.read() } == 'P'.code)
            val unrestrictedOriginal = queue.enqueue(fixtureFor("retry-wifi"), "Retry with Wi-Fi QA.epub").also(ids::add)
            val restrictedRetry = retryWithPolicy(unrestrictedOriginal, wifi = true)
            val savedPolicies = SourceDownloads(targetContext).records().associate { it.id to it.wifiOnly }
            check(savedPolicies[wifiOnly] == true && savedPolicies[cellularRetry] == false && savedPolicies[restrictedRetry] == true)
            // DownloadManager can leave a job pending until its initial network constraint is met.
            val end = SystemClock.elapsedRealtime() + 2_000
            do {
                for (id in listOf(wifiOnly, restrictedRetry)) {
                    val state = manager.query(DownloadManager.Query().setFilterById(id)).use {
                        check(it.moveToFirst())
                        it.getInt(it.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
                    }
                    check(state == DownloadManager.STATUS_PENDING || state == DownloadManager.STATUS_PAUSED) {
                        "Wi-Fi-only download $id unexpectedly reached state $state on cellular"
                    }
                }
                Thread.sleep(100)
            } while (SystemClock.elapsedRealtime() < end)
            for (id in listOf(wifiOnly, restrictedRetry)) {
                check(runCatching { queue.open(id).close() }.isFailure)
            }
            // The test host switches from cellular to Wi-Fi after detecting this checkpoint.
            android.util.Log.i("SeaReaderTests", "Wi-Fi-only download $wifiOnly is queued; enable Wi-Fi (retry $restrictedRetry is also queued)")
            for (id in listOf(wifiOnly, restrictedRetry)) {
                awaitDownload(queue, id, DownloadManager.STATUS_SUCCESSFUL)
                check(queue.open(id).use { it.read() } == 'P'.code)
            }
        } finally {
            ids.forEach { queue.remove(it) }
            queue.wifiOnly = saved
        }
    }

    private fun verifyResumableDownload(fixture: String, networkChange: Boolean) {
        val queue = SourceDownloads(targetContext)
        val wifiOnly = queue.wifiOnly
        val origin = BookSources.address(fixture)
        val reference = if (networkChange) "/faults/reference/resumable-complete.epub" else "/books/harbor-notes.epub"
        val expected = origin.resolve(reference).toURL().openStream().use { it.readBytes() }
        val filename = if (networkChange) "resumable-paused.epub" else "resumable.epub"
        val url = origin.resolve("/faults/${UUID.randomUUID()}/$filename")
        val cache = File(targetContext.cacheDir, "range-qa-${UUID.randomUUID()}").apply { check(mkdir()) }
        var id: Long? = null
        try {
            queue.wifiOnly = false
            val task = queue.enqueue(url, "Range QA.epub")
            id = task
            if (networkChange) {
                // The test host verifies the partial HTTP response before switching connectivity.
                android.util.Log.i("SeaReaderTests", "Network interruption fixture: $url")
            }
            awaitDownload(queue, task, DownloadManager.STATUS_SUCCESSFUL, timeout = 90_000)
            check(queue.open(task).use { it.readBytes() }.contentEquals(expected))
            NativeDocument.open(queue.copyPreview(task, cache)).use {
                check(it.format == "EPUB" && it.pageCount > 1)
            }
        } finally {
            id?.let(queue::remove)
            queue.wifiOnly = wifiOnly
            cache.deleteRecursively()
        }
    }

    private fun verifyDownloadFaults(fixture: String) {
        val queue = SourceDownloads(targetContext)
        val wifiOnly = queue.wifiOnly
        val ids = mutableListOf<Long>()
        val base = BookSources.address(fixture).resolve("/faults/${UUID.randomUUID()}/")
        val empty = base.resolve("empty.epub")
        try {
            queue.wifiOnly = false
            verifyDisguisedHtml(queue, fixture, ids)
            val interrupted = queue.enqueue(base.resolve("interrupted.epub"), "Interrupted.epub").also(ids::add)
            awaitDownload(queue, interrupted, DownloadManager.STATUS_FAILED)
            check(runCatching { queue.open(interrupted).close() }.isFailure)
            val emptyId = queue.enqueue(empty, "Empty.epub").also(ids::add)
            awaitDownload(queue, emptyId, DownloadManager.STATUS_FAILED)
            check(runCatching { queue.open(emptyId).close() }.isFailure)

            val connection = base.resolve("recover").toURL().openConnection() as java.net.HttpURLConnection
            try {
                connection.requestMethod = "POST"
                check(connection.responseCode == 204)
            } finally {
                connection.disconnect()
            }
            val failed = queue.records().single { it.id == interrupted }
            check(failed.rejection == null)
            val retry = queue.retry(failed).also(ids::add)
            awaitDownload(queue, retry, DownloadManager.STATUS_SUCCESSFUL)
            val cache = File(targetContext.cacheDir, "fault-preview-${UUID.randomUUID()}").apply { check(mkdir()) }
            try {
                NativeDocument.open(queue.copyPreview(retry, cache)).use { check(it.format == "EPUB" && it.pageCount > 1) }
                val failedEmpty = SourceDownloads(targetContext).records().single { it.id == emptyId }
                check(failedEmpty.rejection == SourceDownloads.Rejection.EMPTY)
                check(runCatching { queue.copyPreview(failedEmpty.id, cache) }.isFailure)
                retryRejectedDownloadInQueue(failedEmpty.name, R.string.download_rejected_empty)
                val replacement = queue.records().single { it.url == empty }
                val retriedEmpty = replacement.id.also(ids::add)
                check(retriedEmpty != emptyId && replacement.name == failedEmpty.name && replacement.queueOrder == failedEmpty.queueOrder)
                awaitDownload(queue, retriedEmpty, DownloadManager.STATUS_SUCCESSFUL)
                val expected = base.resolve("/books/harbor-notes.epub").toURL().openStream().use { it.readBytes() }
                val restored = queue.copyPreview(retriedEmpty, cache)
                check(restored.readBytes().contentEquals(expected))
                NativeDocument.open(restored).use { check(it.format == "EPUB" && it.pageCount > 1) }
                verifyDownloadShelfTransfer(queue.records().single { it.id == retry }, R.string.home)
                verifyDownloadShelfTransfer(queue.records().single { it.id == retriedEmpty }, R.string.library)
            } finally {
                cache.deleteRecursively()
            }

            for ((name, reason) in listOf("page.epub" to SourceDownloads.Rejection.UNEXPECTED_HTML,
                                          "oversized.epub" to SourceDownloads.Rejection.TOO_LARGE)) {
                val rejected = queue.enqueue(base.resolve(name), name).also(ids::add)
                awaitDownload(queue, rejected, DownloadManager.STATUS_FAILED)
                val record = SourceDownloads(targetContext).records().single { it.id == rejected }
                check(record.rejection == reason) { record }
                check(runCatching { queue.open(rejected).close() }.isFailure)
            }
            val html = queue.enqueue(base.resolve("page.html"), "page.html").also(ids::add)
            awaitDownload(queue, html, DownloadManager.STATUS_SUCCESSFUL)
            check(queue.open(html).use { it.read() } == '<'.code)
            verifyMissingDownloadRecovery(targetContext, fixture) { downloads, id ->
                awaitDownload(downloads, id, DownloadManager.STATUS_SUCCESSFUL)
            }
        } finally {
            ids.forEach(queue::remove)
            queue.wifiOnly = wifiOnly
        }
    }

    private fun verifyDisguisedHtml(queue: SourceDownloads, fixture: String, ids: MutableList<Long>) {
        val base = BookSources.address(fixture).resolve("/faults/${UUID.randomUUID()}/")
        val cache = File(targetContext.cacheDir, "html-response-${UUID.randomUUID()}").apply { check(mkdir()) }
        try {
            for (name in listOf("masked.epub", "masked-text.epub")) {
                val rejected = queue.enqueue(base.resolve(name), name).also(ids::add)
                if (name == "masked-text.epub") {
                    // Enter between DownloadManager completing and the app's next background poll.
                    val manager = targetContext.getSystemService(DownloadManager::class.java)
                    val query = DownloadManager.Query().setFilterById(rejected)
                    val deadline = SystemClock.elapsedRealtime() + 15_000
                    while (!manager.query(query).use { row ->
                        row.moveToFirst() && row.getInt(row.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS)) ==
                            DownloadManager.STATUS_SUCCESSFUL
                    }) {
                        check(SystemClock.elapsedRealtime() < deadline) { "System download did not complete" }
                        Thread.sleep(100)
                    }
                    runOnMainSync { check(queue.records().single { it.id == rejected }.isActive) }
                    check(runCatching { queue.copyPreview(rejected, cache) }.isFailure)
                    check(cache.list().isNullOrEmpty())
                }
                awaitDownload(queue, rejected, DownloadManager.STATUS_FAILED)
                val restarted = SourceDownloads(targetContext)
                val record = restarted.records().single { it.id == rejected }
                check(record.rejection == SourceDownloads.Rejection.UNEXPECTED_HTML && !record.needsCleanup) { record }
                check(runCatching { restarted.open(rejected).close() }.isFailure)
                check(runCatching { restarted.copyPreview(rejected, cache) }.isFailure && cache.list().isNullOrEmpty())
            }
            val failed = queue.records().single { it.url == base.resolve("masked.epub") }
            val connection = base.resolve("recover").toURL().openConnection() as java.net.HttpURLConnection
            try {
                connection.requestMethod = "POST"
                check(connection.responseCode == 204)
            } finally {
                connection.disconnect()
            }
            retryRejectedDownloadInQueue(failed.name, R.string.download_rejected_html)
            val replacement = queue.records().single { it.url == failed.url }
            ids.add(replacement.id)
            check(replacement.id != failed.id && replacement.name == failed.name && replacement.queueOrder == failed.queueOrder)
            awaitDownload(queue, replacement.id, DownloadManager.STATUS_SUCCESSFUL)
            val restored = queue.copyPreview(replacement.id, cache)
            check(restored.readBytes().contentEquals(base.resolve("/books/harbor-notes.epub").toURL().openStream().use { it.readBytes() }))
            NativeDocument.open(restored).use { check(it.format == "EPUB" && it.title == "Harbor Notes") }

            val html = queue.enqueue(base.resolve("masked.html"), "masked.html").also(ids::add)
            awaitDownload(queue, html, DownloadManager.STATUS_SUCCESSFUL)
            NativeDocument.open(queue.copyPreview(html, cache)).use {
                check(it.format == "HTML" && it.title == "Harbor Gate" && it.text(0).orEmpty().contains("Sign in to read"))
            }
            verifyDownloadShelfTransfer(queue.records().single { it.id == html }, R.string.library)
        } finally {
            cache.deleteRecursively()
        }
    }

    private fun verifyDownloadShelfTransfer(job: SourceDownloads.Download, destination: Int) {
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val previous = settings.all["source_show_downloads"] as? Boolean
        val name = "download-shelf-${UUID.randomUUID()}"
        val directory = File(targetContext.cacheDir, name)
        try {
            Library(targetContext, name, directory).use { library ->
                withTransferShelf(library) { activity ->
                    clickMultilingualControl(activity, R.string.sources)
                    clickMultilingualControl(activity, R.string.downloads)
                    val status = "${job.name} · ${activity.getString(R.string.downloaded)}"
                    val add = waitForReaderView(activity, status) { view ->
                        if ((view as? TextView)?.text?.toString() != status) return@waitForReaderView null
                        val list = view.parent as ViewGroup
                        val actions = list.getChildAt(list.indexOfChild(view) + 1) as ViewGroup
                        (0 until actions.childCount).map { actions.getChildAt(it) as Button }
                            .single { it.text == activity.getString(R.string.add_to_library) }
                    }
                    val tab = activity.getString(destination)
                    val navigate = waitForReaderView(activity, tab) { view ->
                        (view as? Button)?.takeIf { it.text == tab && it.isEnabled }
                    }
                    // Both clicks run in one main-loop turn, ahead of the import completion callback.
                    runOnMainSync {
                        check(add.isAttachedToWindow && add.performClick())
                        check(navigate.isAttachedToWindow && navigate.performClick())
                    }
                    val done = activity.getString(R.string.added_to_library)
                    waitForAccessibilityNode(done) { it.isVisibleToUser && it.text?.toString() == done }
                    clickAccessibilityNode(activity.getString(R.string.ok))
                    waitForReaderView(activity, "selected $tab") { view ->
                        (view as? Button)?.takeIf { activity.hasWindowFocus() && it.text == tab && it.isSelected }
                    }
                    val book = library.books().single()
                    check(SourceDownloads(targetContext).records().single { it.id == job.id }.libraryBookId == book.id)
                    if (destination == R.string.home) expectResumeCard(activity, book.title, opened = false)
                    expectTransferredArrival(activity, book)
                }
            }
        } finally {
            targetContext.deleteDatabase(name)
            directory.deleteRecursively()
            val edit = settings.edit()
            if (previous == null) edit.remove("source_show_downloads") else edit.putBoolean("source_show_downloads", previous)
            edit.commit()
        }
    }

    private fun retryRejectedDownloadInQueue(name: String, rejection: Int) {
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val previous = settings.all["source_show_downloads"] as? Boolean
        val activity = startActivitySync(Intent(targetContext, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        try {
            clickMultilingualControl(activity, R.string.sources)
            clickMultilingualControl(activity, R.string.downloads)
            val status = "$name · ${activity.getString(rejection)}"
            val retry = waitForReaderView(activity, status) { view ->
                if ((view as? TextView)?.text?.toString() != status) return@waitForReaderView null
                val list = view.parent as ViewGroup
                val actions = list.getChildAt(list.indexOfChild(view) + 1) as ViewGroup
                val buttons = (0 until actions.childCount).map { actions.getChildAt(it) as Button }
                check(buttons.map { it.text.toString() } == listOf(activity.getString(R.string.retry),
                    activity.getString(R.string.remove))) { "The rejected download $name offered unexpected actions" }
                buttons.first()
            }
            runOnMainSync { check(retry.performClick()) }
        } finally {
            runOnMainSync { activity.finish() }
            waitForIdleSync()
            val edit = settings.edit()
            if (previous == null) edit.remove("source_show_downloads") else edit.putBoolean("source_show_downloads", previous)
            edit.commit()
        }
    }

    private fun awaitDownload(queue: SourceDownloads, id: Long, expected: Int, timeout: Long = 15_000) {
        val end = SystemClock.elapsedRealtime() + timeout
        while (SystemClock.elapsedRealtime() < end) {
            val state = queue.records().single { it.id == id }.status
            if (state == expected) return
            check(state != DownloadManager.STATUS_FAILED && state != DownloadManager.STATUS_SUCCESSFUL) {
                "Expected download state $expected, got $state"
            }
            Thread.sleep(100)
        }
        val manager = targetContext.getSystemService(DownloadManager::class.java)
        manager.query(DownloadManager.Query().setFilterById(id)).use { row ->
            check(row.moveToFirst()) { "Download $id disappeared before reaching state $expected" }
            val status = row.getInt(row.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
            val reason = row.getInt(row.getColumnIndexOrThrow(DownloadManager.COLUMN_REASON))
            val received = row.getLong(row.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR))
            val total = row.getLong(row.getColumnIndexOrThrow(DownloadManager.COLUMN_TOTAL_SIZE_BYTES))
            error("Download $id did not reach state $expected: system status=$status reason=$reason bytes=$received/$total")
        }
    }

    private fun verifyReaderPreferenceExchange(name: String, folder: File) {
        val prefsName = "reader-settings-${UUID.randomUUID()}"
        val prefs = targetContext.getSharedPreferences(prefsName, 0)
        try {
            prefs.edit().putInt("reader_brightness", 90).putBoolean("reader_both_edges_advance", false).commit()
            Library(targetContext, name, folder).use { library ->
                val input = JSONObject(String(ReadingExchange.export(library).bytes))
                input.getJSONObject("preferences").put("reading-page-layout", "double").put("reading-appearance",
                    """{"theme":"sepia","size":27.5,"margin":36,"brightness":74,"bothPageEdgesAdvance":true,"lineGuide":"strong","pageTurnStyle":"fade","typographyPreset":"airy","font":"sans-serif","bold":true}""")
                val plan = ReadingExchange.prepare(input.toString().byteInputStream(), library)
                plan.readerDisplay.mergeInto(prefs)
                plan.readerDisplay.mergeInto(prefs)
                check(prefs.getString("reader_paper", null) == "SEPIA")
                check(prefs.getString("reader_layout", null) == "FACING")
                check(prefs.getInt("reader_brightness", 100) == 90)
                check(prefs.getInt(ReaderDisplaySettings.FONT_SIZE_KEY, 0) == 28)
                val larger = JSONObject().put("reading-appearance", """{"size":44}""")
                ReaderDisplaySettings.fromExchange(larger).mergeInto(prefs)
                check(prefs.getInt(ReaderDisplaySettings.FONT_SIZE_KEY, 0) == 28)
                for (value in listOf(true, "30", 11, 45)) {
                    val invalid = JSONObject().put("reading-appearance", JSONObject().put("size", value).toString())
                    val ignored = JSONObject()
                    ReaderDisplaySettings.fromExchange(invalid).writeExchange(ignored)
                    check(!ignored.has("reading-appearance"))
                }
                check(!prefs.getBoolean("reader_both_edges_advance", true))
                check(prefs.getString("reader_line_guide", null) == "STRONG")
                check(prefs.getString("reader_turn_motion", null) == "FADE")
                check(prefs.getString("reader_typography", null) == "AIRY")
                check(prefs.getString("reader_font_AIRY", null) == "SANS_SERIF")
                check(prefs.getBoolean("reader_bold_AIRY", false))
                check(prefs.getInt("reader_side_margin_AIRY", 0) == 36)
                check(!prefs.contains("reader_font") && !prefs.contains("reader_bold"))
                val conflictingTypography = JSONObject().put("reading-appearance",
                    """{"typographyPreset":"airy","font":"serif","bold":false,"margin":16}""")
                ReaderDisplaySettings.fromExchange(conflictingTypography).mergeInto(prefs)
                check(prefs.getString("reader_font_AIRY", null) == "SANS_SERIF")
                check(prefs.getBoolean("reader_bold_AIRY", false))
                check(prefs.getInt("reader_side_margin_AIRY", 0) == 36)
                val local = ReaderDisplaySettings.fromLocal(prefs)
                val output = ReadingExchange.export(library, readerDisplay = local)
                if (keepExchangeFixture) {
                    File(targetContext.cacheDir, "reader-preferences-exchange-fixture.json").writeBytes(output.bytes)
                }
                check(ReadingExchange.prepare(output.bytes.inputStream(), library).readerDisplay == local)
                val wire = JSONObject(String(output.bytes)).getJSONObject("preferences")
                check(wire.getString("reading-page-layout") == "double")
                val appearance = JSONObject(wire.getString("reading-appearance"))
                check(appearance.getInt("brightness") == 90 && !appearance.getBoolean("bothPageEdgesAdvance"))
                check(appearance.getInt("size") == 28)
                check(appearance.getInt("margin") == 36)
                ReaderDisplaySettings.fromExchange(JSONObject().put("reading-appearance",
                    """{"typographyPreset":"bold","margin":52}""")).mergeInto(prefs)
                check(prefs.getInt("reader_side_margin_BOLD", 0) == 48)
                for (value in listOf(true, "32", 7, 53)) {
                    val invalid = JSONObject().put("reading-appearance", JSONObject().put("margin", value).toString())
                    val ignored = JSONObject()
                    ReaderDisplaySettings.fromExchange(invalid).writeExchange(ignored)
                    check(!ignored.has("reading-appearance"))
                }
                check(appearance.getString("font") == "sans-serif" && appearance.getBoolean("bold"))
                check(prefs.edit().putString("reader_font_AIRY", "MONOSPACED").commit())
                val mono = JSONObject()
                ReaderDisplaySettings.fromLocal(prefs).writeExchange(mono)
                check(!JSONObject(mono.getString("reading-appearance")).has("font"))
                check(prefs.edit().putInt("reader_side_margin_AIRY", 8).commit())
                val narrow = JSONObject()
                ReaderDisplaySettings.fromLocal(prefs).writeExchange(narrow)
                val narrowAppearance = JSONObject(narrow.getString("reading-appearance"))
                check(narrowAppearance.getInt("margin") == 12 && narrowAppearance.getInt("size") == 28)
                check(prefs.getInt("reader_side_margin_AIRY", 0) == 8)
            }
            val legacy = JSONObject().put("reading-appearance", """{"animatePageTurns":false,"layout":"single","font":"system-ui","bold":"true"}""")
            val output = JSONObject()
            ReaderDisplaySettings.fromExchange(legacy).writeExchange(output)
            check(output.getString("reading-page-layout") == "single")
            val legacyAppearance = JSONObject(output.getString("reading-appearance"))
            check(legacyAppearance.getString("pageTurnStyle") == "none")
            check(legacyAppearance.getString("font") == "sans-serif" && !legacyAppearance.has("bold"))
        } finally {
            deleteTestPreferences(prefsName)
        }
    }

    private fun verifyEPUBBookFlowExchange(folder: File) {
        Library(targetContext, "flow-exchange-${UUID.randomUUID()}.db", folder).use { library ->
            val flowing = context.assets.open("harbor-notes.epub").use { library.importBook("flowing.epub", it) }
            val fixed = context.assets.open("mobile-fixed-epub.epub").use { library.importBook("fixed.epub", it) }
            val key = "reader-book:${flowing.id}:reading-mode"
            val fixedKey = "reader-book:${fixed.id}:reading-mode"
            val input = JSONObject(String(ReadingExchange.export(library).bytes))
            val preferences = input.getJSONObject("preferences").put(key, "scroll").put(fixedKey, "scroll")
            val plan = ReadingExchange.prepare(input.toString().byteInputStream(), library)
            check(plan.changes.first { it.id == flowing.id }.epubReadingLayout == ReaderLayout.CONTINUOUS)
            check(plan.changes.none { it.id == fixed.id && it.epubReadingLayout != null })
            library.applyExchange(plan.changes)
            check(library.books().first { it.id == flowing.id }.readingLayoutOverride == ReaderLayout.CONTINUOUS.name)
            preferences.put(key, "page")
            val conflict = ReadingExchange.prepare(input.toString().byteInputStream(), library)
            library.applyExchange(conflict.changes)
            val exported = JSONObject(String(ReadingExchange.export(library).bytes)).getJSONObject("preferences")
            check(exported.getString(key) == "scroll" && !exported.has(fixedKey))
        }
    }

    private fun verifyImportedTXTDefaultInReader() {
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val key = ReaderDisplaySettings.TXT_LAYOUT_KEY
        val previous = settings.getString(key, null)
        val field = "txt-reading-mode"
        try {
            settings.edit().remove(key).commit()
            ReaderDisplaySettings.fromExchange(JSONObject().put(field, "auto")).mergeInto(settings)
            check(!settings.contains(key))
            ReaderDisplaySettings.fromExchange(JSONObject().put(field, "scroll")).mergeInto(settings)
            ReaderDisplaySettings.fromExchange(JSONObject().put(field, "page")).mergeInto(settings)
            val data = ("TXT layout test ${UUID.randomUUID()}\n\n" + "A line for the reader.\n".repeat(300)).toByteArray()
            withResumedTestBook("Imported TXT default.txt", data, "OFF", ReaderLayout.FACING) { activity ->
                waitForReaderView(activity, "continuous layout from TXT default") { view ->
                    (view as? android.widget.ListView)?.takeIf { it.count > 2 && it.childCount > 0 }
                }
                clickMultilingualControl(activity, R.string.reading_tools)
                clickMultilingualControl(activity, R.string.layout)
                chooseVisibleReaderOption(activity.getString(R.string.reading_layout))
                chooseVisibleReaderOption(activity.getString(R.string.single_page))
                multilingualFolio(activity, 1)
                check(settings.getString("reader_layout", null) == ReaderLayout.FACING.name)
                val exported = JSONObject()
                ReaderDisplaySettings.fromLocal(settings).writeExchange(exported)
                check(exported.getString(field) == "page")
            }
        } finally {
            settings.edit().putString(key, previous).commit()
        }
    }

    private fun verifyImportedEPUBDefaultInReader() {
        val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
        val key = ReaderDisplaySettings.EPUB_LAYOUT_KEY
        val previous = settings.getString(key, null)
        try {
            settings.edit().remove(key).commit()
            val wireKey = "epub-reading-mode"
            Library(targetContext).use { library ->
                val plan = context.assets.open("epub-default-from-ios.json").use { ReadingExchange.prepare(it, library) }
                plan.readerDisplay.mergeInto(settings)
            }
            check(settings.getString(key, null) == ReaderLayout.CONTINUOUS.name)
            ReaderDisplaySettings.fromExchange(JSONObject().put(wireKey, "page")).mergeInto(settings)
            val exported = JSONObject()
            ReaderDisplaySettings.fromLocal(settings).writeExchange(exported)
            check(exported.getString(wireKey) == "scroll")
            var importedId = ""
            withResumedTestBook("Imported Default QA.epub", uniqueEpubFixture("mobile-epub-multipage.epub"),
                "OFF", ReaderLayout.SINGLE, prepare = { _, book -> importedId = book.id }) { activity ->
                waitForReaderView(activity, "continuous layout from EPUB default") { view ->
                    (view as? android.widget.ListView)?.takeIf { it.count > 2 && it.childCount > 0 }
                }
                clickMultilingualControl(activity, R.string.reading_tools)
                clickMultilingualControl(activity, R.string.layout)
                chooseVisibleReaderOption(activity.getString(R.string.reading_layout))
                chooseVisibleReaderOption(activity.getString(R.string.single_page))
                multilingualFolio(activity, 1)
                check(settings.getString(key, null) == ReaderLayout.CONTINUOUS.name)
                check(settings.getString("reader_layout", null) == ReaderLayout.SINGLE.name)
                Library(targetContext).use { library ->
                    val book = library.books().single { it.id == importedId }
                    check(book.readingLayoutOverride == ReaderLayout.SINGLE.name)
                }
            }
        } finally {
            settings.edit().putString(key, previous).commit()
        }
    }

    private fun verifyImportedEPUBFlowInReader() {
        val filename = "Imported Flow QA.epub"
        var bookId = ""
        withResumedTestBook(filename, uniqueEpubFixture("mobile-epub-multipage.epub"), "OFF",
            layout = ReaderLayout.AUTO, prepare = { library, book ->
                bookId = book.id
                val transfer = JSONObject(String(ReadingExchange.export(library).bytes))
                transfer.getJSONObject("preferences").put("reader-book:${book.id}:reading-mode", "scroll")
                val plan = ReadingExchange.prepare(transfer.toString().byteInputStream(), library)
                library.applyExchange(plan.changes)
            }) { activity ->
            val list = waitForReaderView(activity, "continuous list for imported EPUB") { view ->
                (view as? android.widget.ListView)?.takeIf { it.count > 2 && it.childCount > 0 }
            }
            val bounds = Rect()
            var initialRow = 0
            var initialOffset = 0
            runOnMainSync {
                check(list.getGlobalVisibleRect(bounds))
                initialRow = list.firstVisiblePosition
                initialOffset = list.getChildAt(0).top
            }
            val x = bounds.centerX()
            val bottom = bounds.top + bounds.height() * 3 / 4
            val top = bounds.top + bounds.height() / 4
            android.os.ParcelFileDescriptor.AutoCloseInputStream(
                uiAutomation.executeShellCommand("input swipe $x $bottom $x $top 350")
            ).use { it.readBytes() }
            waitForReaderView(activity, "EPUB list moved after a vertical swipe") { view ->
                if (view === list && (list.firstVisiblePosition > initialRow ||
                        list.getChildAt(0)?.top?.let { it < initialOffset } == true)) true else null
            }

            runOnMainSync { activity.finish() }
            waitForIdleSync()
            val resumed = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            try {
                waitForReaderView(resumed, "continuous EPUB after reopening") { view ->
                    (view as? android.widget.ListView)?.takeIf { it.count > 2 && it.childCount > 0 }
                }
                clickMultilingualControl(resumed, R.string.reading_tools)
                clickMultilingualControl(resumed, R.string.layout)
                chooseVisibleReaderOption(resumed.getString(R.string.reading_layout))
                chooseVisibleReaderOption(resumed.getString(R.string.single_page))
                multilingualFolio(resumed)
                Library(targetContext).use { library ->
                    check(library.books().first { it.id == bookId }.readingLayoutOverride == ReaderLayout.SINGLE.name)
                }
                check(targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
                    .getString("reader_layout", null) == ReaderLayout.AUTO.name)
            } finally {
                runOnMainSync { resumed.finish() }
                waitForIdleSync()
            }
        }
    }

    private fun verifyReadingExchange(name: String, folder: File) {
        Library(targetContext, name, folder).use { library ->
            val text = "Harbor exchange 🌊 e\u0301\n".repeat(400)
            val book = library.importBook("exchange.txt", text.byteInputStream())
            val other = library.books().first { it.format == "PDF" }
            val (offset, quoteOffset) = NativeDocument.open(library.file(book)).use {
                val section = checkNotNull(it.sourceOffset(1))
                val local = checkNotNull(it.text(1)).indexOf("🌊")
                check(local >= 0)
                section to (section + local)
            }
            val bookWithChapters = context.assets.open("mobile-epub-multipage.epub").use {
                library.importBook("chapters.epub", it)
            }
            val nonlinear = context.assets.open("mobile-epub-nonlinear.epub").use {
                library.importBook("nonlinear.epub", it)
            }
            val chapterStart = NativeDocument.open(library.file(bookWithChapters)).use {
                val epub = it as Epub
                check(epub.pageAtChapterStart(0) == 0)
                checkNotNull(epub.pageAtChapterStart(1)).also { page ->
                    check(page > 1 && epub.text(page).contains("Tide Ledger"))
                }
            }
            val data = org.json.JSONObject(ReadingExchange.export(library).bytes.toString(Charsets.UTF_8))
            data.put("readingPositions", org.json.JSONArray().apply {
                put(org.json.JSONObject().put("bookId", book.id).put("position", "{\"offset\":$offset,\"encoding\":\"utf-8\"}"))
                put(org.json.JSONObject().put("bookId", other.id).put("position", "2"))
            })
            val chapter = "native-epub:{\"encoding\":null,\"chapter\":1,\"offset\":0,\"lineFraction\":0,\"vertical\":null}"
            data.put("nativeEpubPositions", org.json.JSONArray().apply {
                put(org.json.JSONObject().put("bookId", bookWithChapters.id).put("position", chapter))
                put(org.json.JSONObject().put("bookId", nonlinear.id).put("position", chapter.replace("\"chapter\":1", "\"chapter\":0")))
            })
            data.put("bookmarks", org.json.JSONArray().apply {
                put(org.json.JSONObject().put("id", 1).put("bookId", bookWithChapters.id).put("position", chapter)
                    .put("createdAt", 0))
                put(org.json.JSONObject().put("id", 2).put("bookId", bookWithChapters.id)
                    .put("position", chapter.replace("\"offset\":0", "\"offset\":15")).put("createdAt", 0))
            })
            data.put("annotations", org.json.JSONArray().put(org.json.JSONObject()
                .put("id", 1).put("bookId", other.id).put("position", "2").put("quotation", "")
                .put("note", "Desktop note").put("updatedAt", 0).put("highlight", "none"))
                .put(org.json.JSONObject().put("id", 2).put("bookId", book.id)
                    .put("position", "{\"offset\":$quoteOffset,\"end\":${quoteOffset + 2},\"encoding\":\"utf-8\"}")
                    .put("quotation", "🌊").put("note", "").put("updatedAt", 0).put("highlight", "amber"))
                .put(org.json.JSONObject().put("id", 3).put("bookId", book.id)
                    .put("position", "{\"offset\":0,\"end\":2,\"encoding\":\"utf-8\"}")
                    .put("quotation", "甲乙").put("note", "").put("updatedAt", 0).put("highlight", "amber")))
            data.getJSONArray("books").put(org.json.JSONObject(data.getJSONArray("books").getJSONObject(0).toString())
                .put("id", "a".repeat(64)))
            val input = data.toString()
            val plan = ReadingExchange.prepare(input.byteInputStream(), library)
            check(plan.unmapped == 3 && plan.missing == 1)
            val dual = JSONObject(input)
            dual.getJSONArray("readingPositions").put(JSONObject().put("bookId", bookWithChapters.id)
                .put("position", """{"chapter":0,"offset":0,"lineFraction":0,"vertical":null}"""))
            val preferred = ReadingExchange.prepare(dual.toString().byteInputStream(), library)
            check(preferred.changes.first { it.id == bookWithChapters.id }.page == chapterStart)
            for (invalid in listOf(
                """native-epub:{"chapter":1,"offset":30}""",
                """native-epub:{"chapter":1,"offset":0,"vertical":{"offset":0}}""",
                """native-epub:{"chapter":1,"chapter":0,"offset":0}""",
                """native-epub:{"offset":0}"""
            )) {
                dual.getJSONArray("nativeEpubPositions").getJSONObject(0).put("position", invalid)
                val fallback = ReadingExchange.prepare(dual.toString().byteInputStream(), library)
                check(fallback.unmapped == 4 && fallback.changes.first { it.id == bookWithChapters.id }.page == 0)
            }
            check(library.books().first { it.id == book.id }.opened == 0L)
            val importedMark = plan.changes.first { it.id == other.id }.marks.single()
            val originalPDF = library.file(other)
            val offlinePDF = File(folder, "${other.id}.offline")
            val originalOrder = library.shelfOrder()
            check(originalPDF.renameTo(offlinePDF))
            try {
                library.applyExchange(plan.changes.filter { it.id == other.id }, ranks = mapOf("all" to listOf(other.id)))
                check(library.books().first { it.id == other.id } == other)
                check(library.marks(other.id).isEmpty())
                check(library.shelfOrder() == originalOrder)
            } finally {
                check(offlinePDF.renameTo(originalPDF))
            }
            library.saveMark(other.id, importedMark.page, "", importedMark.sourceOffset, slot = 3)
            library.applyExchange(plan.changes)
            check(library.books().first { it.id == book.id }.sourceOffset == offset)
            check(library.books().first { it.id == other.id }.page == 1)
            check(library.marks(other.id).single().note == "Desktop note")
            check(library.marks(other.id).single().slot == 3)
            val highlight = library.highlights(book.id).single()
            check(highlight.page == 1 && highlight.quote == "🌊" && highlight.start + offset == quoteOffset)
            check(library.books().first { it.id == bookWithChapters.id }.page == chapterStart)
            check(library.books().first { it.id == nonlinear.id }.opened == 0L)
            check(library.marks(bookWithChapters.id).single().page == chapterStart)
            library.setPosition(other.id, 0)
            library.saveMark(other.id, importedMark.page, "Local edit", importedMark.sourceOffset, slot = 3)
            library.applyExchange(plan.changes)
            val exported = ReadingExchange.export(library)
            if (keepExchangeFixture) {
                File(targetContext.cacheDir, "exchange-fixture.json").writeBytes(exported.bytes)
            }
            val roundTrip = ReadingExchange.prepare(exported.bytes.inputStream(), library)
            check(roundTrip.unmapped == 0 && roundTrip.missing == 0)
            check(roundTrip.changes.first { it.id == book.id }.highlights.single() == highlight)
            check(library.highlights(book.id).size == 1)
            check(roundTrip.changes.first { it.id == other.id }.page == 0)
            val exportedEPUB = org.json.JSONObject(exported.bytes.toString(Charsets.UTF_8))
                .getJSONArray("nativeEpubPositions").getJSONObject(0)
            check(exportedEPUB.getString("bookId") == bookWithChapters.id)
            check(roundTrip.changes.first { it.id == bookWithChapters.id }.page == chapterStart)
            val marker = NativeDocument.open(library.file(bookWithChapters)).use {
                checkNotNull(it.text(chapterStart)).indexOf("Harbor ledger marker EPUB 2.").also { index -> check(index > 0) }
            }
            library.setPosition(bookWithChapters.id, chapterStart, marker)
            val inside = ReadingExchange.export(library)
            val insidePlan = ReadingExchange.prepare(inside.bytes.inputStream(), library)
            val resumed = insidePlan.changes.first { it.id == bookWithChapters.id }
            check(resumed.page == chapterStart && resumed.offset == marker && insidePlan.unmapped == 0)
            val exact = JSONObject(inside.bytes.decodeToString())
            val wire = exact.getJSONArray("nativeEpubPositions").getJSONObject(0)
            check(wire.getString("position").contains("Harbor ledger marker EPUB 2."))
            if (keepExchangeFixture) {
                File(targetContext.cacheDir, "portable-epub-exchange-fixture.json").writeBytes(inside.bytes)
            }
            wire.put("position", """native-epub:{"encoding":"utf-8","chapter":1,"offset":42,"lineFraction":0.25,"context":"Harbor ledger marker EPUB 2."}""")
            val desktop = ReadingExchange.prepare(exact.toString().byteInputStream(), library)
            val desktopAnchor = desktop.changes.first { it.id == bookWithChapters.id }
            check(desktop.unmapped == 0 && desktopAnchor.page == chapterStart && desktopAnchor.offset == marker)
            val invalidAnchor = JSONObject(wire.getString("position").removePrefix("native-epub:"))
                .put("context", "Text not present in the declared chapter.")
            wire.put("position", "native-epub:" + invalidAnchor)
            val missingContext = ReadingExchange.prepare(exact.toString().byteInputStream(), library)
            check(missingContext.unmapped == 1 && missingContext.changes.first { it.id == bookWithChapters.id }.page == null)
            library.setPosition(bookWithChapters.id, chapterStart)
            check(roundTrip.changes.first { it.id == other.id }.marks.single().note == "Local edit")
            // Older TXT records saved only a page number. Its start and an in-page anchor are distinct.
            val existingOmissions = ReadingExchange.export(library).omitted
            val savedPageStart = NativeDocument.open(library.file(book)).use { checkNotNull(it.sourceOffset(2)) }
            library.setPosition(book.id, 2)
            library.saveMark(book.id, 1, "Local page note", slot = 3)
            val legacy = JSONObject(input)
            legacy.put("annotations", org.json.JSONArray().apply {
                for ((index, at) in listOf(offset, quoteOffset).withIndex()) {
                    put(JSONObject().put("id", index + 1).put("bookId", book.id)
                        .put("position", JSONObject().put("offset", at).put("encoding", "utf-8").toString())
                        .put("quotation", "").put("note", "Incoming note $index")
                        .put("updatedAt", 0).put("highlight", "none"))
                }
            })
            val legacyPlan = ReadingExchange.prepare(legacy.toString().byteInputStream(), library)
            repeat(2) { library.applyExchange(legacyPlan.changes) }
            val localPosition = library.books().first { it.id == book.id }
            check(localPosition.page == 2 && localPosition.sourceOffset == null)
            check(library.marks(book.id) == listOf(
                PageMark(1, "Local page note", slot = 3),
                PageMark(1, "Incoming note 1", sourceOffset = quoteOffset, slot = 4, bookmarked = false)
            ))
            val legacyExport = ReadingExchange.export(library)
            check(legacyExport.omitted == existingOmissions)
            val legacyRoundTrip = ReadingExchange.prepare(legacyExport.bytes.inputStream(), library)
            val textChange = legacyRoundTrip.changes.first { it.id == book.id }
            check(legacyRoundTrip.unmapped == 0 && textChange.page == 2 && textChange.offset == savedPageStart)
            check(textChange.marks.associate { it.sourceOffset to it.note } ==
                mapOf(offset to "Local page note", quoteOffset to "Incoming note 1"))
            val (pageStartQuote, inPageQuote) = NativeDocument.open(library.file(bookWithChapters)).use {
                val page = checkNotNull(it.text(chapterStart))
                page.take(42) to page.substring(marker).take(42)
            }
            library.saveMark(bookWithChapters.id, chapterStart, "Local chapter start", slot = 0)
            val epubUpdate = JSONObject(input)
            epubUpdate.put("annotations", org.json.JSONArray().apply {
                for ((index, quote) in listOf(pageStartQuote, inPageQuote).withIndex()) {
                    val anchor = JSONObject().put("chapter", 1).put("offset", 0).put("context", quote)
                    if (index == 1) anchor.put("textPosition",
                        JSONObject().put("offset", marker).put("sourceOffset", marker).put("fraction", 0))
                    put(JSONObject().put("id", index + 1).put("bookId", bookWithChapters.id)
                        .put("position", "native-epub:$anchor").put("quotation", "")
                        .put("note", "Incoming EPUB note $index").put("updatedAt", 0).put("highlight", "none"))
                }
            })
            val epubPlan = ReadingExchange.prepare(epubUpdate.toString().byteInputStream(), library)
            val epubChange = epubPlan.changes.single { it.id == bookWithChapters.id }
            check(epubChange.marks.map { it.sourceOffset }.toSet() == setOf(null, 0, marker))
            repeat(2) { library.applyExchange(epubPlan.changes) }
            check(library.marks(bookWithChapters.id) == listOf(
                PageMark(chapterStart, "Local chapter start"),
                PageMark(chapterStart, "Incoming EPUB note 1", sourceOffset = marker, slot = 1, bookmarked = false)
            ))
            val epubExport = ReadingExchange.export(library)
            val epubRoundTrip = ReadingExchange.prepare(epubExport.bytes.inputStream(), library)
            val exportedMarks = epubRoundTrip.changes.single { it.id == bookWithChapters.id }.marks
            check(exportedMarks.associate { it.sourceOffset to it.note } ==
                mapOf(null to "Local chapter start", marker to "Incoming EPUB note 1"))
            check(runCatching { ReadingExchange.prepare(input.replaceFirst("{", "{\"schema\":\"duplicate\",").byteInputStream(), library) }.isFailure)
            verifyTextExchangeAliases(library, TextEncoding.BIG5, byteArrayOf(),
                listOf("big5", "Big-5", "CP950", "Windows-950"), "gb18030", "big5")
            verifyTextExchangeAliases(library, TextEncoding.UTF16LE, byteArrayOf(-1, -2),
                listOf("utf-16le", "UTF-16", "Unicode"), "utf-16be", "utf-16le")
            verifyTextExchangeAliases(library, TextEncoding.UTF16BE, byteArrayOf(-2, -1),
                listOf("utf-16be", "UnicodeFFFE"), "utf-16", "utf-16be")
            verifyTextExchangeAliases(library, TextEncoding.UTF32LE, byteArrayOf(-1, -2, 0, 0),
                listOf("utf-32le", "UTF-32", "utf32"), "utf-32be", "utf-32")
        }
    }

    private fun verifyTextExchangeAliases(library: Library, mode: TextEncoding, bom: ByteArray,
                                          aliases: List<String>, wrongEncoding: String, expectedWireName: String) {
        val text = if (mode == TextEncoding.BIG5) "臺灣圖書館舊藏書目。" else "📖臺灣圖書館舊藏書目。"
        val quote = "圖書館"
        val offset = text.indexOf(quote)
        val book = library.importBook("Short ${mode.name} exchange.txt", (bom + text.toByteArray(mode.charset)).inputStream())
        val input = JSONObject(ReadingExchange.export(library).bytes.toString(Charsets.UTF_8))
        var accepted: ReadingExchange.Change? = null
        for (encoding in aliases + wrongEncoding) {
            val position = JSONObject().put("offset", offset).put("encoding", encoding)
            input.put("readingPositions", org.json.JSONArray().put(JSONObject().put("bookId", book.id)
                .put("position", position.toString())))
            input.put("bookmarks", org.json.JSONArray().put(JSONObject().put("bookId", book.id).put("id", 1)
                .put("position", position.toString()).put("createdAt", 0)))
            position.put("end", offset + quote.length)
            input.put("annotations", org.json.JSONArray().put(JSONObject().put("bookId", book.id).put("id", 1)
                .put("position", position.toString()).put("quotation", quote)
                .put("note", "Encoding note").put("updatedAt", 0).put("highlight", "amber")))
            val change = ReadingExchange.prepare(input.toString().byteInputStream(), library).changes.firstOrNull { it.id == book.id }
            if (encoding == wrongEncoding) {
                check(change?.offset == null && change?.marks.orEmpty().isEmpty() &&
                    change?.highlights.orEmpty().isEmpty()) { "Mismatched $encoding resolved against $mode" }
            } else {
                check(change?.offset == offset && change.marks.single().sourceOffset == offset &&
                    change.highlights.single().quote == quote) { "Failed to restore $mode anchors labeled $encoding" }
                accepted = change
            }
        }
        library.applyExchange(listOf(checkNotNull(accepted)))
        val exported = JSONObject(ReadingExchange.export(library).bytes.toString(Charsets.UTF_8))
        for (section in listOf("readingPositions", "bookmarks", "annotations")) {
            val rows = exported.getJSONArray(section)
            val row = (0 until rows.length()).map(rows::getJSONObject).single { it.getString("bookId") == book.id }
            val anchor = JSONObject(row.getString("position"))
            check(anchor.getString("encoding") == expectedWireName && anchor.getInt("offset") == offset)
        }
    }

    private fun verifyEPUBHighlightImport(name: String, folder: File) {
        Library(targetContext, name, folder).use { library ->
            val book = context.assets.open("mobile-vertical.epub").use {
                library.importBook("vertical-exchange.epub", it)
            }
            val data = JSONObject(ReadingExchange.export(library).bytes.toString(Charsets.UTF_8))
            val rows = org.json.JSONArray()
            val (startPage, acrossPages) = (NativeDocument.open(library.file(book)) as Epub).use { document ->
                val start = checkNotNull(document.pageAtChapterStart(1))
                start to (document.text(start) + document.text(start + 1).take(45))
            }
            listOf("""{"chapter":1,"offset":-1}""", """{"chapter":1,"offset":4,"end":2}""").forEachIndexed { index, anchor ->
                rows.put(JSONObject().put("id", 5 + index).put("bookId", book.id).put("position", "native-epub:$anchor")
                    .put("quotation", "The precise ledger target.").put("highlight", "amber")
                    .put("note", "Invalid annotation").put("updatedAt", 0))
            }
            for ((index, entry) in listOf(
                1 to "The precise ledger target.",
                1 to "Earlier ledger paragraph.",
                0 to "The precise ledger target.",
                1 to acrossPages
            ).withIndex()) {
                val (chapter, quote) = entry
                val position = "native-epub:" + JSONObject().put("chapter", chapter).put("offset", 0)
                    .put("vertical", JSONObject().put("path", "/1/2").put("offset", 2 + index))
                    .put("verticalEnd", JSONObject().put("path", "/1/2").put("offset", 28))
                rows.put(JSONObject().put("id", index + 1).put("bookId", book.id).put("position", position)
                    .put("quotation", quote).put("highlight", "amber").put("note", "").put("updatedAt", 0))
            }
            data.put("annotations", rows)
            val plan = ReadingExchange.prepare(data.toString().byteInputStream(), library)
            check(plan.unmapped == 4)
            val group = plan.changes.single { it.id == book.id }.highlightGroups.single()
            check(group.quote == acrossPages)
            val overlapping = group.start
            (NativeDocument.open(library.file(book)) as Epub).use { document ->
                library.saveHighlight(book.id, overlapping.page, overlapping.start, overlapping.end, document.text(overlapping.page))
            }
            library.applyExchange(plan.changes)
            library.applyExchange(plan.changes)
            Library(targetContext, name, folder).use { reopened ->
                val highlights = reopened.highlights(book.id)
                check(highlights.size == 3)
                val entries = reopened.highlightEntries(book.id)
                check(entries.size == 3)
                check(entries.single { it.groupId != null } == group)
                val excerpt = entries.single { it.groupId != null }.copy(note = "Cross-page note").annotationExcerpt()
                check(excerpt.page == startPage && excerpt.lastPage == startPage + 1)
                val markdown = annotationMarkdown(targetContext, book, listOf(excerpt))
                check(markdown.contains(acrossPages) && markdown.contains("Cross-page note"))
                check(excerpt.shareText(targetContext, book).contains("${startPage + 1}–${startPage + 2}"))
                check(entries.count { it.groupId == null } == 2)
                val segments = highlights.filter { it.page in startPage..startPage + 1 }
                check(segments.map { it.page } == listOf(startPage, startPage + 1))
                check(segments.joinToString("") { it.quote } == acrossPages)
                check(highlights.single { it.page > startPage + 1 }.quote == "The precise ledger target.")
                check(entries.single { it.quote == "The precise ledger target." }.note.isEmpty())
                (NativeDocument.open(reopened.file(book)) as Epub).use { document ->
                    check(highlights.all { it.matches(document.text(it.page)) })
                }
                val export = ReadingExchange.export(reopened)
                val output = JSONObject(export.bytes.toString(Charsets.UTF_8))
                val annotations = output.getJSONArray("annotations")
                val exportedMarks = (0 until annotations.length()).map(annotations::getJSONObject)
                    .filter { it.getString("bookId") == book.id }
                check(exportedMarks.size == 3) { "Unexpected EPUB exports: ${exportedMarks.map { it.getString("quotation").length }}" }
                val row = exportedMarks.single { it.getString("quotation") == acrossPages }
                val position = JSONObject(row.getString("position").removePrefix("native-epub:"))
                check(position.getInt("chapter") == 1 && position.getInt("offset") == 0)
                check(position.getInt("end") == acrossPages.length)
                output.put("annotations", org.json.JSONArray(exportedMarks))
                if (keepExchangeFixture) {
                    File(targetContext.cacheDir, "epub-highlights-android.json").writeText(output.toString())
                }
                val roundTrip = ReadingExchange.prepare(output.toString().byteInputStream(), reopened)
                check(roundTrip.unmapped == 0)
                check(roundTrip.changes.single { it.id == book.id }.highlightGroups.single() == group)
                if (verifyMacEpubHighlights) {
                    val imported = File(targetContext.cacheDir, "epub-highlights-macos.json").inputStream().use {
                        ReadingExchange.prepare(it, reopened)
                    }
                    val expected = roundTrip.changes.single { it.id == book.id }
                    val actual = imported.changes.single { it.id == book.id }
                    check(imported.unmapped == 0 && imported.missing == 0)
                    check(actual.highlights.toSet() == expected.highlights.toSet() && actual.highlightGroups == expected.highlightGroups)
                    reopened.applyExchange(imported.changes)
                    check(reopened.highlightEntries(book.id).toSet() == entries.toSet())
                }
                row.put("note", "Imported cross-page note")
                val withNote = ReadingExchange.prepare(output.toString().byteInputStream(), reopened)
                reopened.applyExchange(withNote.changes)
                val saved = reopened.highlightEntries(book.id).single { it.groupId != null }
                check(saved.note == "Imported cross-page note")
                reopened.saveHighlightNote(book.id, saved, "Edited cross-page note")
                reopened.applyExchange(withNote.changes)
                val updated = JSONObject(ReadingExchange.export(reopened).bytes.toString(Charsets.UTF_8)).getJSONArray("annotations")
                check((0 until updated.length()).map(updated::getJSONObject)
                    .single { it.getString("quotation") == acrossPages }.getString("note") == "Edited cross-page note")
                reopened.deleteHighlightEntry(book.id, group)
                check(reopened.highlightEntries(book.id).all { it.groupId == null })
                check(reopened.highlights(book.id) == listOf(overlapping, highlights.last()))
            }
        }
    }

    private fun verifyBookMetadataExchange(folder: File) {
        val name = "metadata-exchange-${UUID.randomUUID()}.db"
        val scratch = File(folder, name)
        try {
            val id = Library(targetContext, name, scratch).use { library ->
                val book = library.importBook("Original.txt", "Metadata QA".byteInputStream())
                val incoming = JSONObject(ReadingExchange.export(library).bytes.decodeToString())
                val row = incoming.getJSONArray("books").getJSONObject(0)
                row.put("title", "Desktop title").put("author", "Desktop author")
                val plan = ReadingExchange.prepare(incoming.toString().byteInputStream(), library)
                repeat(2) { library.applyExchange(plan.changes) }
                row.put("title", "Other title").put("author", "Other author")
                val newer = ReadingExchange.prepare(incoming.toString().byteInputStream(), library)
                library.applyExchange(newer.changes)
                book.id
            }
            Library(targetContext, name, scratch).use { library ->
                val book = library.books().single()
                check(book.id == id && book.title == "Desktop title" && book.author == "Desktop author")
                check(book.originalTitle == "Original" && book.opened == 0L)
                check(listOf("oRiGiNaL", "desktop title", "desktop author").all(book::matchesShelfSearch))
                check(!book.matchesShelfSearch("unrelated"))
                val accented = book.copy(title = "Renamed", originalTitle = "Café 原本", author = "Jose\u0301")
                check(listOf("CAFE", "cafe\u0301", "JOSE", "原本").all(accented::matchesShelfSearch))
                val japanese = book.copy(title = "が", author = "", originalTitle = null)
                check(japanese.matchesShelfSearch("か\u3099") && !japanese.matchesShelfSearch("か"))
                check(library.file(book).readText() == "Metadata QA")
                val exported = JSONObject(ReadingExchange.export(library).bytes.decodeToString())
                val row = exported.getJSONArray("books").getJSONObject(0)
                check(row.getString("originalTitle") == book.originalTitle && row.getString("title") == book.title)
                check(!library.editBookDetails(id, " ", "Invalid"))
                check(library.editBookDetails(id, " Local title ", " "))
                val retry = ReadingExchange.prepare(exported.toString().byteInputStream(), library)
                library.applyExchange(retry.changes)
                val edited = library.books().single()
                check(edited.title == "Local title" && edited.author.isEmpty() && edited.authorEdited)
                check(edited.originalTitle == book.originalTitle && edited.opened == 0L)
                check(library.file(edited).readText() == "Metadata QA")
            }
        } finally {
            targetContext.deleteDatabase(name)
            scratch.deleteRecursively()
        }
    }

    private fun verifyContinueVisibility(folder: File) {
        val name = "continue-visibility-${UUID.randomUUID()}.db"
        val scratch = File(folder, name)
        try {
            val (id, visible, hidden) = Library(targetContext, name, scratch).use { library ->
                val book = library.importBook("continue.txt", "Continue QA".byteInputStream())
                val visible = ReadingExchange.export(library)
                library.setContinueHidden(book.id, true)
                val hidden = ReadingExchange.export(library)
                library.setContinueHidden(book.id, false)
                Triple(book.id, visible, hidden)
            }
            android.database.sqlite.SQLiteDatabase.openDatabase(targetContext.getDatabasePath(name).path, null,
                android.database.sqlite.SQLiteDatabase.OPEN_READWRITE).use { db ->
                restoreLegacyTable(db, "books", mapOf(
                    "continue_visibility_selected" to "continue_visibility_selected INTEGER NOT NULL DEFAULT 0",
                    "original_title" to "original_title TEXT",
                    "author_edited" to "author_edited INTEGER NOT NULL DEFAULT 0",
                    "reading_layout_override" to "reading_layout_override TEXT"
                ))
                restoreLegacyTextHighlightStyles(db)
                restoreLegacyPageMarkBookmarks(db)
                db.version = 24
            }
            Library(targetContext, name, scratch).use { library ->
                check(library.books().single().showsInContinue)
                val plan = ReadingExchange.prepare(hidden.bytes.inputStream(), library)
                check(plan.changes.single().hideFromContinue)
                library.applyExchange(plan.changes)
                library.applyExchange(ReadingExchange.prepare(visible.bytes.inputStream(), library).changes)
                check(!library.books().single().showsInContinue)
                library.setPosition(id, 0, reopened = true)
                library.applyExchange(plan.changes)
                check(library.books().single().showsInContinue)
                library.setContinueHidden(id, true)
                check(!library.books().single().showsInContinue)
                library.setContinueHidden(id, false)
            }
            Library(targetContext, name, scratch).use { library ->
                library.applyExchange(ReadingExchange.prepare(hidden.bytes.inputStream(), library).changes)
                check(library.books().single().showsInContinue)
            }
        } finally {
            targetContext.deleteDatabase(name)
            scratch.deleteRecursively()
        }
    }

    private fun verifyHighlightSchemaUpgrade(folder: File) {
        val name = "highlight-upgrade-${UUID.randomUUID()}.db"
        val scratch = File(folder, name)
        try {
            val id = Library(targetContext, name, scratch).use { library ->
                val book = library.importBook("legacy-highlight.txt", "Legacy selection".byteInputStream())
                library.saveHighlight(book.id, 0, 0, 6, "Legacy selection")
                book.id
            }
            android.database.sqlite.SQLiteDatabase.openDatabase(targetContext.getDatabasePath(name).path, null,
                android.database.sqlite.SQLiteDatabase.OPEN_READWRITE).use { db ->
                db.execSQL("DROP TABLE epub_highlight_segments")
                db.execSQL("DROP TABLE pdf_highlights")
                restoreLegacyTable(db, "text_highlights", mapOf(
                    "note" to "note TEXT NOT NULL DEFAULT ''", "style" to "style TEXT NOT NULL DEFAULT 'amber'"
                ))
                restoreLegacyTable(db, "books", mapOf(
                    "continue_hidden" to "continue_hidden INTEGER NOT NULL DEFAULT 0",
                    "publication_viewport" to "publication_viewport TEXT",
                    "keep_vertical_runs" to "keep_vertical_runs INTEGER NOT NULL DEFAULT 0",
                    "reading_page_count" to "reading_page_count INTEGER",
                    "continue_visibility_selected" to "continue_visibility_selected INTEGER NOT NULL DEFAULT 0",
                    "original_title" to "original_title TEXT",
                    "author_edited" to "author_edited INTEGER NOT NULL DEFAULT 0",
                    "reading_layout_override" to "reading_layout_override TEXT"
                ))
                restoreLegacyTable(db, "reread_rounds", mapOf("previous_viewport" to "previous_viewport TEXT"))
                restoreLegacyPageMarkBookmarks(db)
                db.version = 14
            }
            Library(targetContext, name, scratch).use { library ->
                val entry = library.highlightEntries(id).single()
                check(entry.quote == "Legacy" && entry.groupId == null && entry.note.isEmpty())
                library.saveHighlightNote(id, entry, "After upgrade")
                check(library.highlightEntries(id).single().note == "After upgrade")
            }
        } finally {
            targetContext.deleteDatabase(name)
            scratch.deleteRecursively()
        }
    }

    private fun verifyReaderLayout() {
        check(contentsSidebarWidth(719) == 0)
        check(ReaderLayout.AUTO.resolve(800 - contentsSidebarWidth(800)) == ReaderLayout.SINGLE)
        check(ReaderLayout.AUTO.resolve(1100 - contentsSidebarWidth(1100)) == ReaderLayout.FACING)
        val facing = ReaderLayout.AUTO.resolve(800)
        check(facing == ReaderLayout.FACING)
        check(ReaderLayout.AUTO.resolve(393) == ReaderLayout.SINGLE)
        check(ReaderLayout.FACING.resolve(393) == ReaderLayout.SINGLE)
        check(facing.visible(1, 5).toList() == listOf(0, 1))
        check(facing.turn(1, 5, forward = true) == 2)
        check(facing.turn(2, 5, forward = true) == 4)
        check(facing.visible(4, 5).single() == 4)
        check(facing.turn(4, 5, forward = true) == 4)
        check(facing.turn(4, 5, forward = false) == 2)
        check(ReaderLayout.CONTINUOUS.resolve(393) == ReaderLayout.CONTINUOUS)
        check(ReaderLayout.CONTINUOUS.turn(3, 5, forward = true) == 4)

        val viewport = FixedReaderViewport(2f, mapOf(2 to android.graphics.PointF(.25f, .75f)), .5f)
        val bounds = listOf(android.graphics.RectF(.125f, .25f, .5f, .625f))
        val origin = ReaderOrigin(2, 17, AndroidPdfSearch.Hit(2, bounds, "match", 1), viewport, .5f,
            continuousOffset = 164, continuousWidth = 720, continuousTypography = "serif|21",
            continuousTextOffset = 83)
        val restored = checkNotNull(restoreOriginCheckpoint(org.json.JSONObject(origin.saveCheckpoint().toString())))
        check(restored.page == 2 && restored.sourceOffset == 17 && restored.continuousFraction == .5f)
        check(restored.continuousOffset == 164 && restored.continuousWidth == 720)
        check(restored.continuousTextOffset == 83)
        check(restored.offsetForLayout(720, "serif|21") == 164)
        check(restored.offsetForLayout(720, "serif|30") == null)
        check(restored.offsetForLayout(640, "serif|21") == null)
        check(restored.fixedViewport == viewport)
        check(restored.pdfHit?.page == 2 && restored.pdfHit?.bounds == bounds)
        check(restoreFixedCheckpoint(viewport.saveCheckpoint().put("zoom", -1)) == null)

        val pagedOrigin = ReaderOrigin(0, 0, pagedTextOffset = 89, pagedScroll = PagedTextScroll(314, 680, "serif|21"))
        val pagedCheckpoint = org.json.JSONObject(pagedOrigin.saveCheckpoint().toString())
        val paged = checkNotNull(restoreOriginCheckpoint(pagedCheckpoint))
        check(paged == pagedOrigin)
        check(paged.pagedScroll?.offsetForLayout(680, "serif|21") == 314)
        check(paged.pagedScroll?.offsetForLayout(640, "serif|21") == null)
        check(paged.pagedScroll?.offsetForLayout(680, "serif|30") == null)
        pagedCheckpoint.remove("pagedScroll")
        check(restoreOriginCheckpoint(pagedCheckpoint)?.pagedTextOffset == 89)

        val continuous = FixedReaderViewport(2.3f, (3..7).associateWith { page ->
            PointF(.25f, page / 10f)
        }, .375f)
        val checkpoint = org.json.JSONObject(continuous.saveCheckpoint().toString())
        check(restoreFixedCheckpoint(checkpoint) == continuous)
        val linkOrigin = ReaderOrigin(3, 17, fixedViewport = continuous)
        val savedOrigin = org.json.JSONObject(linkOrigin.saveCheckpoint().toString())
        check(restoreOriginCheckpoint(savedOrigin) == linkOrigin)
        checkpoint.getJSONArray("centers").put(.5)
        check(restoreFixedCheckpoint(checkpoint) == null)
    }

    private fun verifySwipeDirections() {
        check(horizontalPageTurn(90f, 0f, 55f, rightToLeft = true, canPanLeft = true) == null)
        check(horizontalPageTurn(90f, 0f, 55f, rightToLeft = true, canPanRight = true) == true)
        check(horizontalPageTurn(-90f, 0f, 55f, rightToLeft = false, canPanRight = true) == null)
        check(horizontalPageTurn(-90f, 0f, 55f, rightToLeft = false, canPanLeft = true) == true)
        check(pageEdgeTurn(12f, 400f, 24f, false, false) == false)
        check(pageEdgeTurn(12f, 400f, 24f, true, false) == true)
        for (rtl in listOf(false, true)) {
            check(pageEdgeTurn(12f, 400f, 24f, rtl, true) == true)
            check(pageEdgeTurn(390f, 400f, 24f, rtl, true) == true)
        }
        check(pageEdgeTurn(200f, 400f, 24f, false, true) == null)
        check(horizontalPageTurn(-200f, 10f, 55f, rightToLeft = false) == true)
        check(horizontalPageTurn(200f, 10f, 55f, rightToLeft = false) == false)
        check(horizontalPageTurn(-200f, 10f, 55f, rightToLeft = true) == false)
        check(horizontalPageTurn(200f, 10f, 55f, rightToLeft = true) == true)
        check(horizontalPageTurn(200f, 150f, 55f, rightToLeft = false) == null)
        check(horizontalPageTurn(45f, 0f, 55f, rightToLeft = false) == null)
    }

    private fun verifySampledPhotoOcr(folder: File) {
        val photo = File.createTempFile("rotated-photo-", ".jpg", folder)
        val image = android.graphics.Bitmap.createBitmap(3000, 4600, android.graphics.Bitmap.Config.ARGB_8888)
        try {
            android.graphics.Canvas(image).apply {
                drawColor(android.graphics.Color.WHITE)
                translate(1500f, 2300f)
                rotate(-90f)
                drawText("SILVER LIGHTHOUSE", -1250f, 0f, android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                    color = android.graphics.Color.BLACK
                    typeface = Typeface.DEFAULT_BOLD
                    textSize = 190f
                })
            }
            photo.outputStream().use { check(image.compress(android.graphics.Bitmap.CompressFormat.JPEG, 90, it)) }
        } finally {
            image.recycle()
        }
        android.media.ExifInterface(photo.path).apply {
            setAttribute(android.media.ExifInterface.TAG_ORIENTATION, android.media.ExifInterface.ORIENTATION_ROTATE_90.toString())
            saveAttributes()
        }
        val uri = android.net.Uri.fromFile(photo)
        val decoded = ReaderOcr.decodeImage(targetContext, uri)
        try {
            check(decoded.width in 1..2200 && decoded.height in 1 until decoded.width) {
                "Expected a bounded, upright photo, got ${decoded.width}×${decoded.height}"
            }
        } finally {
            decoded.recycle()
        }
        val text = ReaderOcr.recognizeImage(targetContext, uri, ReaderOcr.Script.LATIN)
        check(text.contains("SILVER LIGHTHOUSE", ignoreCase = true)) { "Unexpected photo OCR: $text" }
        photo.delete()
    }

    private fun verifyScannedPdfOcr(name: String, folder: File) {
        val file = File.createTempFile("scan-", ".pdf", folder)
        val pdf = PdfDocument()
        val images = mutableListOf<android.graphics.Bitmap>()
        val labels = listOf("ORANGE HARBOR", "SILVER LIGHTHOUSE", "", "海岸灯塔", "日本語の本を読みます")
        val pages = if (verifyVerticalJapaneseOcr) labels + "" else labels
        try {
            pages.forEachIndexed { index, text ->
                val image = android.graphics.Bitmap.createBitmap(600, 780, android.graphics.Bitmap.Config.ARGB_8888)
                images.add(image)
                val scan = android.graphics.Canvas(image)
                scan.drawColor(android.graphics.Color.WHITE)
                val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                    color = android.graphics.Color.BLACK
                    textSize = 35f
                    typeface = android.graphics.Typeface.DEFAULT_BOLD
                }
                if (index == 5) {
                    listOf("灯台の記録", "潮風の便り").forEachIndexed { column, line ->
                        line.forEachIndexed { row, character ->
                            scan.drawText(character.toString(), 425f - 100f * column, 100f + 36f * row, paint)
                        }
                    }
                } else {
                    scan.drawText(text, 32f, 245f, paint)
                }
                val page = pdf.startPage(PdfDocument.PageInfo.Builder(600, 780, index + 1).create())
                page.canvas.drawBitmap(image, 0f, 0f, null)
                pdf.finishPage(page)
            }
            file.outputStream().use(pdf::writeTo)
        } finally {
            pdf.close()
            images.forEach { it.recycle() }
        }

        val imported = Library(targetContext, name, folder).use { library ->
            val book = file.inputStream().use { library.importBook("Image only.pdf", it) }
            val stored = library.file(book)
            val recognized = ReaderOcr.recognize(stored, 1)
            check(recognized.contains("SILVER LIGHTHOUSE", ignoreCase = true)) { "OCR output: $recognized" }
            check(!recognized.contains("ORANGE HARBOR", ignoreCase = true))
            check(ReaderOcr.recognize(stored, 2).isEmpty())
            val chinese = ReaderOcr.recognize(stored, 3, ReaderOcr.Script.CHINESE)
            check(chinese.filterNot(Char::isWhitespace).contains("海岸灯塔")) { "Chinese OCR output: $chinese" }
            val japanese = ReaderOcr.recognize(stored, 4, ReaderOcr.Script.JAPANESE)
            check(japanese.filterNot(Char::isWhitespace).contains("日本語の本を読みます")) { "Japanese OCR output: $japanese" }
            library.saveOcr(book.id, 4, japanese)
            NativeDocument.open(stored).use {
                ReaderOcr.search(it, library.recognizedPages(book.id), "読みます").single().let { hit ->
                    check(hit.page == 4 && hit.fromOcr && hit.excerpt.contains("読みます", ignoreCase = true))
                }
            }
            library.saveOcr(book.id, 4, "")
            if (verifyVerticalJapaneseOcr) {
                val vertical = ReaderOcr.recognize(stored, 5, ReaderOcr.Script.JAPANESE)
                val verticalText = vertical.filterNot(Char::isWhitespace)
                val rightColumn = verticalText.indexOf("の記録")
                val leftColumn = verticalText.indexOf("の便り")
                check(rightColumn >= 0 && leftColumn > rightColumn) { "Vertical Japanese OCR output: $vertical" }
                library.saveOcr(book.id, 5, vertical)
                NativeDocument.open(stored).use {
                    ReaderOcr.search(it, library.recognizedPages(book.id), "の便り").single().let { hit ->
                        check(hit.page == 5 && hit.fromOcr && hit.excerpt.contains("の便り", ignoreCase = true))
                    }
                }
                library.saveOcr(book.id, 5, "")
            }
            check(runCatching { ReaderOcr.recognize(stored, pages.size) }.isFailure)
            library.saveOcr(book.id, 1, recognized)
            book
        }
        Library(targetContext, name, folder).use { library ->
            val physical = library.recognizedPages(imported.id)
            check(physical.keys == setOf(1))
            NativeDocument.open(library.file(imported)).use { document ->
                ReaderOcr.search(document, physical, " lighthouse ").single().let { hit ->
                    check(hit.page == 1 && hit.fromOcr && hit.excerpt.contains("lighthouse", ignoreCase = true))
                }
            }
            val exported = ReadingExchange.export(library)
            val rows = org.json.JSONObject(exported.bytes.toString(Charsets.UTF_8)).getJSONArray("recognizedPages")
            check(rows.getJSONObject(0).getInt("page") == 2)
            val restore = ReadingExchange.prepare(exported.bytes.inputStream(), library)
            library.saveOcr(imported.id, 1, "Edited text")
            library.applyExchange(restore.changes)
            check(library.recognizedPages(imported.id)[1] == "Edited text")
            library.saveOcr(imported.id, 1, "")
            check(library.recognizedPages(imported.id).isEmpty())
            library.applyExchange(restore.changes)
            check(library.recognizedPages(imported.id) == physical)
        }
    }

    private fun verifyTranslation() {
        val en = ReaderTranslation.Language.ENGLISH
        val zh = ReaderTranslation.Language.CHINESE
        check(runCatching { ReaderTranslation.translate("", en, zh, false) }.exceptionOrNull() is ReaderTranslation.InvalidInput)
        check(runCatching { ReaderTranslation.translate("Same language", en, en, false) }.exceptionOrNull() is ReaderTranslation.SameLanguage)
        val mode = translationFixture ?: return
        val input = "The lighthouse is on the coast."
        when (mode) {
            "uncached" -> {
                val result = runCatching { ReaderTranslation.translate(input, en, zh, allowDownload = false) }
                check(result.exceptionOrNull() is ReaderTranslation.ModelRequired) { "Expected uncached model: $result" }
            }
            "download", "cached" -> {
                val translated = ReaderTranslation.translate(input, en, zh, allowDownload = mode == "download")
                check(translated.any { it in '\u4e00'..'\u9fff' } && translated != input) { "Unexpected result: $translated" }
            }
            "japanese-download", "japanese-cached" -> {
                val ja = ReaderTranslation.Language.JAPANESE
                val translated = ReaderTranslation.translate(input, en, ja, allowDownload = mode == "japanese-download")
                check("灯台" in translated && translated.any { it in '\u3040'..'\u30ff' }) { "Unexpected Japanese result: $translated" }
                val english = ReaderTranslation.translate("灯台は海岸にあります。", ja, en, allowDownload = false)
                check("lighthouse" in english.lowercase() && "coast" in english.lowercase()) { "Unexpected English result: $english" }
            }
            else -> error("Unknown translation mode")
        }
    }

    private fun deleteTestPreferences(name: String) {
        val settings = targetContext.getSharedPreferences(name, Context.MODE_PRIVATE)
        // A synchronous edit waits for queued apply() writes before deletion.
        check(settings.edit().clear().commit()) { "Could not clear test preferences: $name" }
        check(targetContext.deleteSharedPreferences(name)) { "Could not delete test preferences: $name" }
    }

    private fun verifyReadingGoalsScreen(): String {
        val name = "reading-goals-${UUID.randomUUID()}.db"
        val folder = File(targetContext.cacheDir, name)
        try {
            Library(targetContext, name, folder).use {
                it.importBook("January.txt", "A new year on the coast.".byteInputStream())
            }
            verifyReadingGoals(name, folder)
            verifyGoalExchange(name, folder)
            verifyShelfArrivals()
        } finally {
            targetContext.deleteDatabase(name)
            folder.deleteRecursively()
        }
        // Use the disposable app's empty preferences. Never replace a reader's existing goals.
        val prefs = targetContext.getSharedPreferences("reading_goals", Context.MODE_PRIVATE)
        check(prefs.all.isEmpty()) { "Use a new emulator for the reading goals screen test" }
        val previousZone = java.util.TimeZone.getDefault()
        try {
            java.util.TimeZone.setDefault(java.util.TimeZone.getTimeZone("GMT-12:00"))
            val today = java.time.LocalDate.now()
            val goals = ReadingGoals(prefs)
            goals.daily = 10
            goals.applyExchange(listOf(
                ReadingGoals.Day(today.minusDays(95), 8_000, 15),
                ReadingGoals.Day(today.minusDays(7), 900_000, 15),
                ReadingGoals.Day(today.minusDays(6), 120_000, 12),
                ReadingGoals.Day(today.minusDays(1), 300_000, 5),
                ReadingGoals.Day(today, 7_000, 1),
                ReadingGoals.Day(today.plusDays(1), 120_000, 1)
            ), null)
            val activity = startActivitySync(Intent(targetContext, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            try {
                fun expect(text: String) = waitForAccessibilityNode(text) { it.text?.toString() == text }
                fun streak(count: Int) = activity.resources.getQuantityString(R.plurals.goal_streak, count, count)
                expect(activity.getString(R.string.goal_today_seconds, 7, 10))
                clickAccessibilityNode(activity.getString(R.string.reading_goals))
                expect(streak(1))
                val daily = checkNotNull(editableAccessibilityNode(uiAutomation.rootInActiveWindow))
                check(daily.text.toString() == "10")
                check(daily.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                    putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, "35")
                }))
                val dates = java.time.format.DateTimeFormatter.ofLocalizedDate(java.time.format.FormatStyle.MEDIUM)
                    .withLocale(activity.resources.configuration.locales[0])
                fun earlierLine(offset: Long, duration: Int, target: Int, reached: Boolean, seconds: Boolean = false): String {
                    val line = activity.getString(if (seconds) R.string.goal_day_seconds else R.string.goal_day_time,
                        dates.format(today.minusDays(offset)), duration, target)
                    return activity.getString(if (reached) R.string.goal_reached else R.string.goal_not_reached, line)
                }
                chooseVisibleReaderOption(activity.getString(R.string.goal_earlier_history))
                val recent = expect(earlierLine(7, 15, 15, true))
                val distant = expect(earlierLine(95, 8, 15, false, seconds = true))
                check(Rect().also(recent::getBoundsInScreen).top < Rect().also(distant::getBoundsInScreen).top)
                val boundary = earlierLine(6, 2, 12, false)
                check(uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(boundary).isNullOrEmpty())
                // Simulate only the app process moving forward one calendar day without changing the device clock.
                val receiver = MainActivity::class.java.getDeclaredField("shelfClockChanges")
                    .apply { isAccessible = true }.get(activity) as android.content.BroadcastReceiver
                runOnMainSync {
                    java.util.TimeZone.setDefault(java.util.TimeZone.getTimeZone("GMT+12:00"))
                    receiver.onReceive(activity, Intent(Intent.ACTION_TIMEZONE_CHANGED))
                }
                expect(boundary)
                clickAccessibilityNode(activity.getString(R.string.close))
                val parent = waitForAccessibilityNode(activity.getString(R.string.goal_earlier_history)) { it.isClickable }
                val scroll = generateSequence(parent.parent) { it.parent }.firstOrNull { it.isScrollable }
                for (step in 0 until 8) {
                    if (scroll == null || !scroll.refresh() || !scroll.performAction(AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD)) break
                    SystemClock.sleep(400)
                }
                expect(streak(0))
                check(editableAccessibilityNode(uiAutomation.rootInActiveWindow)?.text.toString() == "35")
                clickAccessibilityNode(activity.getString(R.string.close))
                expect(activity.getString(R.string.goal_today_progress, 2, 10))
                check(goals.daily == 10)
            } finally {
                runOnMainSync { activity.finish() }
                waitForIdleSync()
            }
        } finally {
            java.util.TimeZone.setDefault(previousZone)
            deleteTestPreferences("reading_goals")
        }
        return "PASS: seven calendar days, current and best streaks, annual cutoff, DST, exchange and sparse history across a time-zone change with an unsaved goal"
    }

    private fun verifyReadingGoals(name: String, folder: File) {
        val prefs = targetContext.getSharedPreferences("goals-$name", android.content.Context.MODE_PRIVATE)
        try {
            val goals = ReadingGoals(prefs)
            val clock = ReadingTimeSampler()
            val midnight = java.time.ZonedDateTime.parse("2026-12-04T00:00:00+08:00")
            val lastDay = midnight.toLocalDate().minusDays(1)
            val date = midnight.toLocalDate()
            check(clock.sample(true, 1_000, midnight.minusSeconds(5)).isEmpty())
            goals.record(clock.sample(true, 11_000, midnight.plusSeconds(5)))
            goals.record(clock.sample(false, 13_000, midnight.plusSeconds(7)))
            check(clock.sample(true, 120_000, midnight.plusSeconds(114)).isEmpty())
            goals.daily = 25
            goals.annual = 18
            check(ReadingGoals(prefs).elapsed(lastDay) == 5_000L)
            check(ReadingGoals(prefs).elapsed(date) == 7_000L)
            check(ReadingGoals(prefs).daily == 25 && ReadingGoals(prefs).annual == 18)
            Library(targetContext, name, folder).use { library ->
                val book = library.books().first()
                val finish = midnight.toInstant().toEpochMilli()
                library.setFinished(book.id, finish)
                library.setFinished(book.id, finish)
                val period = ReadingGoals.Period(midnight)
                check(period.completedBooks(library.books()).size == 1)
                check(ReadingGoals.Period(midnight.minusYears(1)).completedBooks(library.books()).isEmpty())
                library.setFinished(book.id, null)
                check(period.completedBooks(library.books()).isEmpty())
            }
            verifyReadingCalendar(name)
        } finally {
            deleteTestPreferences("goals-$name")
        }
    }

    private fun verifyReadingCalendar(name: String) {
        val key = "goal-calendar-$name"
        val prefs = targetContext.getSharedPreferences(key, Context.MODE_PRIVATE)
        try {
            val today = java.time.LocalDate.of(2025, 1, 2)
            val goals = ReadingGoals(prefs)
            goals.daily = 20
            check(goals.history(today).week == (6L downTo 0L).map { ReadingGoals.Day(today.minusDays(it), 0, 20) })
            check(goals.history(today).earlier.isEmpty())
            val days = buildList {
                for (offset in 14L downTo 11L) add(ReadingGoals.Day(today.minusDays(offset), 60_000, 1))
                add(ReadingGoals.Day(today.minusDays(8), 0, 2))
                add(ReadingGoals.Day(today.minusDays(7), 5_000, 3))
                add(ReadingGoals.Day(today.minusDays(6), 8_000, 4))
                add(ReadingGoals.Day(today.minusDays(5), 59_999, 1))
                add(ReadingGoals.Day(today.minusDays(2), 600_000, 10))
                add(ReadingGoals.Day(today.minusDays(1), 900_000, 15))
                add(ReadingGoals.Day(today, 600_000, 5))
                for (offset in 1L..5L) add(ReadingGoals.Day(today.plusDays(offset), 1_800_000, 10))
            }
            goals.applyExchange(days.reversed(), null)
            val summary = ReadingGoals(prefs).history(today)
            check(summary.week.map { it.date } == (6L downTo 0L).map { today.minusDays(it) })
            check(summary.week.map { it.targetMinutes } == listOf(4, 1, 20, 20, 10, 15, 20))
            check(summary.earlier == (days.take(4) + ReadingGoals.Day(today.minusDays(7), 5_000, 3)).reversed())
            check(goals.history(today.plusDays(1)).earlier.first() == ReadingGoals.Day(today.minusDays(6), 8_000, 4))
            check(summary.week.filter { it.reached }.map { it.date } == listOf(today.minusDays(2), today.minusDays(1)))
            check(summary.streak == 2 && summary.bestStreak == 4)
            check(goals.history(today.minusDays(3)).streak == 0)
            check(goals.exchangeSnapshot().first == days)
            goals.daily = 10
            check(goals.history(today).streak == 3)

            val zone = java.time.ZoneId.of("America/New_York")
            val period = ReadingGoals.Period(today, zone)
            val start = today.withDayOfYear(1).atStartOfDay(zone).toInstant().toEpochMilli()
            val end = period.nextMidnightMillis
            val books = listOf(start - 1, start, end - 1, end, null).mapIndexed { index, at ->
                Book("book-$index", "Book", "TXT", start, 0, 0, false, "", finished = at)
            }
            check(period.completedBooks(books) == books.slice(1..2))
            check(ReadingGoals.Period(today, java.time.ZoneOffset.UTC).completedBooks(books) == books.take(2))
            for ((day, hours) in listOf("2025-03-09" to 23, "2025-11-02" to 25)) {
                val begin = java.time.LocalDate.parse(day).atStartOfDay(zone)
                val after = ReadingGoals.Period(begin).nextMidnightMillis
                check(after - begin.toInstant().toEpochMilli() == hours * 3_600_000L)
            }
        } finally {
            deleteTestPreferences(key)
        }
    }

    private fun verifyGoalExchange(name: String, folder: File) {
        val prefsName = "goal-exchange-$name"
        val prefs = targetContext.getSharedPreferences(prefsName, android.content.Context.MODE_PRIVATE)
        val zone = java.time.ZoneOffset.ofHours(-8)
        val day = java.time.LocalDate.of(2024, 2, 29)
        val number = day.toEpochDay() - java.time.LocalDate.of(1, 1, 1).toEpochDay()
        try {
            var savedShelf = 0L
            Library(targetContext, name, folder).use { library ->
                val book = library.importBook("Goal exchange.txt", "Reading goals at the harbor".byteInputStream())
                val planned = library.importBook("Wish list.txt", "A later visit to the harbor".byteInputStream())
                val input = JSONObject(String(ReadingExchange.export(library).bytes, Charsets.UTF_8))
                val rows = input.getJSONArray("books")
                for (index in 0 until rows.length()) {
                    val row = rows.getJSONObject(index)
                    if (row.getString("id") == book.id) row.put("readingState", "finished")
                    if (row.getString("id") == planned.id) row.put("readingState", "wantToRead")
                }
                val existingFavorites = library.books().filter { it.favorite }.map { it.id }.toSet()
                val unrelated = library.books().first { it.id != book.id && !it.favorite }
                val localShelf = library.saveCollection("harbor stories")
                savedShelf = localShelf
                library.toggleCollection(localShelf, book.id)
                library.saveManualOrder(ShelfOrder.collection(localShelf), listOf(book.id))
                check(runCatching { library.saveCollection("HARBOR STORIES") }.isFailure)
                check(runCatching { library.saveCollection("收藏") }.isFailure)
                val absent = "a".repeat(64)
                rows.put(JSONObject().put("id", absent).put("format", "txt"))
                input.put("collections", org.json.JSONArray()
                    .put(JSONObject().put("id", 29).put("name", "收藏"))
                    .put(JSONObject().put("id", 40).put("name", "Harbor Stories"))
                    .put(JSONObject().put("id", 76).put("name", "空书架")))
                input.put("collectionMemberships", org.json.JSONArray()
                    .put(JSONObject().put("collectionId", 29).put("bookId", book.id))
                    .put(JSONObject().put("collectionId", 40).put("bookId", unrelated.id))
                    .put(JSONObject().put("collectionId", 40).put("bookId", absent))
                    .put(JSONObject().put("collectionId", 40).put("bookId", book.id)))
                val order = input.getJSONArray("manualOrder")
                order.put(JSONObject().put("shelf", "all").put("bookId", unrelated.id)
                    .put("rank", 0).put("collectionId", JSONObject.NULL))
                order.put(JSONObject().put("shelf", "all").put("bookId", absent)
                    .put("rank", 1).put("collectionId", JSONObject.NULL))
                order.put(JSONObject().put("shelf", "all").put("bookId", book.id)
                    .put("rank", 2).put("collectionId", JSONObject.NULL))
                order.put(JSONObject().put("shelf", "collection:40").put("bookId", unrelated.id)
                    .put("rank", 0).put("collectionId", 40))
                order.put(JSONObject().put("shelf", "collection:40").put("bookId", book.id)
                    .put("rank", 1).put("collectionId", 40))
                val completedId = "123456781234123412341234567890aa"
                val activeId = "123456781234123412341234567890bb"
                val rounds = org.json.JSONArray()
                    .put(JSONObject().put("bookId", book.id).put("roundId", completedId)
                        .put("startedAt", 1_700_000_000_000L).put("finishedDay", number))
                    .put(JSONObject().put("bookId", book.id).put("roundId", activeId)
                        .put("startedAt", 1_710_000_000_000L).put("finishedDay", JSONObject.NULL))
                input.put("rereads", rounds)
                input.getJSONArray("readingPositions").put(JSONObject().put("bookId", book.id)
                    .put("position", """{"offset":1,"encoding":"utf-8"}"""))
                val data = input.getJSONObject("readingGoals")
                data.getJSONArray("finishes").put(JSONObject().put("bookId", book.id).put("dayNumber", number))
                val days = data.getJSONArray("days")
                days.put(JSONObject().put("dayNumber", number).put("milliseconds", 25_000).put("targetMinutes", 12))
                days.put(JSONObject().put("dayNumber", number + 1).put("milliseconds", 13_000).put("targetMinutes", 12))
                input.getJSONObject("preferences").put("reading-goals",
                    """{"dailyMinutes":12,"annualBooks":1024,"enabled":false,"includePdf":false}""")
                input.getJSONObject("preferences")
                    .put("library-display-mode", "list").put("library-sort-order", "author")
                    .put("library-startup-mode", "last-read").put("library-after-single-import", "library")
                    .put("library-finished-sort-order", "finished")
                prefs.edit().putBoolean(ShelfDisplaySettings.ROWS_KEY, false)
                    .putBoolean(ShelfDisplaySettings.OPEN_IMPORT_KEY, true).apply()
                val goals = ReadingGoals(prefs)
                goals.daily = 30
                goals.record(listOf(ReadingTimeSampler.Sample(day, 9000)))

                val plan = ReadingExchange.prepare(input.toString().byteInputStream(), library, zone)
                val originalBooks = library.books()
                val originalShelves = library.collections()
                val originalOrder = library.shelfOrder()
                val database = library.writableDatabase
                database.execSQL("""
                    CREATE TEMP TRIGGER reject_exchange_order BEFORE INSERT ON shelf_order
                    WHEN NEW.shelf = 'all'
                    BEGIN SELECT RAISE(ABORT, 'exchange write failure'); END
                """.trimIndent())
                try {
                    val failed = runCatching {
                        library.applyExchange(plan.changes, plan.shelves, plan.manualOrder)
                    }.exceptionOrNull()
                    check(failed is android.database.sqlite.SQLiteConstraintException &&
                        failed.message.orEmpty().contains("exchange write failure")) {
                        failed ?: "Exchange unexpectedly committed with a failing database trigger"
                    }
                    check(library.books() == originalBooks)
                    check(library.collections() == originalShelves)
                    check(library.shelfOrder() == originalOrder)
                } finally {
                    database.execSQL("DROP TRIGGER reject_exchange_order")
                }
                repeat(2) {
                    library.applyExchange(plan.changes, plan.shelves, plan.manualOrder)
                    goals.applyExchange(plan.goalDays, plan.goalSettings)
                    plan.shelfDisplay.mergeInto(prefs)
                }
                check(library.books().single { it.id == planned.id }.isWantToRead)
                val shelves = library.collections()
                check(shelves.size == 2 && shelves.first().id == localShelf)
                check(shelves.first().name == "harbor stories" && shelves.first().bookIDs == setOf(book.id, unrelated.id))
                check(shelves.last().name == "空书架" && shelves.last().bookIDs.isEmpty())
                check(library.shelfOrder()["all"] == listOf(unrelated.id, book.id))
                check(library.shelfOrder()[ShelfOrder.collection(localShelf)] == listOf(book.id, unrelated.id))
                check(library.manuallyOrdered(library.books().filter { it.id == book.id }, "all").single().id == book.id)
                val reloaded = ReadingGoals(prefs)
                check(reloaded.daily == 30 && reloaded.annual == 1024 && !reloaded.enabled && !reloaded.countPdf)
                check(reloaded.elapsed(day) == 9000L && reloaded.target(day) == 30)
                check(reloaded.elapsed(day.plusDays(1)) == 13_000L && reloaded.target(day.plusDays(1)) == 12)
                val restored = library.books().single { it.id == book.id }
                check(restored.finished == day.atStartOfDay(zone).toInstant().toEpochMilli())
                check(restored.isRereading && restored.completedRereads == 1 && restored.sourceOffset == 1)
                check(restored.favorite && !library.books().single { it.id == unrelated.id }.favorite)
                check(ReadingGoals.Period(day, zone).completedBooks(listOf(restored)) == listOf(restored))
                val edited = day.minusDays(1).atStartOfDay(zone).toInstant().toEpochMilli()
                library.setFinished(book.id, edited)
                library.applyExchange(plan.changes, plan.shelves, plan.manualOrder)
                check(library.books().single { it.id == book.id }.finished == edited)

                val localDisplay = ShelfDisplaySettings.fromLocal(prefs)
                check(plan.shelfDisplay == ShelfDisplaySettings(true, LibrarySort.AUTHOR, true, false, LibrarySort.FINISHED))
                check(localDisplay == ShelfDisplaySettings(false, LibrarySort.AUTHOR, true, true, LibrarySort.FINISHED))
                check(ShelfDisplaySettings.fromExchange(JSONObject()
                    .put("library-sort-order", "random").put("library-display-mode", "cards")
                    .put("library-startup-mode", "open").put("library-after-single-import", "last-read")) ==
                    ShelfDisplaySettings(null, null, null, null))
                val result = ReadingExchange.export(library, reloaded, zone, localDisplay)
                if (keepExchangeFixture) {
                    File(targetContext.cacheDir, "goal-exchange-fixture.json").writeBytes(result.bytes)
                }
                val exportedPrefs = JSONObject(result.bytes.decodeToString()).getJSONObject("preferences")
                check(exportedPrefs.getString("library-startup-mode") == "last-read")
                check(exportedPrefs.getString("library-after-single-import") == "open")
                check(exportedPrefs.getString("library-finished-sort-order") == "finished")
                ShelfDisplaySettings.fromExchange(JSONObject().put("library-finished-sort-order", "title")).mergeInto(prefs)
                check(ShelfDisplaySettings.fromLocal(prefs) == localDisplay)
                val decoded = ReadingExchange.prepare(result.bytes.inputStream(), library, zone)
                check(decoded.goalDays.map { it.millis } == listOf(9000L, 13_000L))
                check(decoded.changes.single { it.id == book.id }.finished == edited)
                check(decoded.goalSettings?.daily == 30)
                check(decoded.shelfDisplay == localDisplay)
                check(decoded.manualOrder["all"] == listOf(unrelated.id, book.id))
                val wireShelf = decoded.shelves.first()
                check(decoded.manualOrder[ShelfOrder.collection(wireShelf.id)] == listOf(book.id, unrelated.id))
                check(decoded.changes.single { it.id == planned.id }.wantToRead)
                library.setWantToRead(planned.id, false)
                library.applyExchange(plan.changes, plan.shelves, plan.manualOrder)
                check(!library.books().single { it.id == planned.id }.isWantToRead)
                library.setWantToRead(planned.id, true)
                library.markFinished(planned.id)
                val completed = library.books().single { it.id == planned.id }
                check(!completed.isWantToRead && completed.finished != null)
                check(decoded.changes.filter { it.favorite }.map { it.id }.toSet() == existingFavorites + book.id)
                val exported = JSONObject(String(result.bytes, Charsets.UTF_8))
                val collections = exported.getJSONArray("collections")
                val members = exported.getJSONArray("collectionMemberships")
                check(collections.length() == 3 && collections.getJSONObject(0).getString("name") == "收藏")
                check(members.length() == existingFavorites.size + 3)
                check(decoded.shelves.map { it.name } == listOf("harbor stories", "空书架"))
                check(decoded.shelves.first().bookIDs == setOf(book.id, unrelated.id))
                val transferred = decoded.changes.single { it.id == book.id }.rounds
                check(transferred.map { it.id } == listOf(completedId, activeId))
                check(transferred.first().finished == restored.finished && transferred.last().finished == null)
                check(library.cancelReread(book.id))
                library.applyExchange(plan.changes, plan.shelves, plan.manualOrder)
                val cancelled = library.books().single { it.id == book.id }
                check(!cancelled.isRereading && cancelled.completedRereads == 1 && cancelled.sourceOffset == null)
                library.setFinished(book.id, null)
                library.setPosition(book.id, 0, sourceOffset = 3)
                library.writableDatabase.execSQL("UPDATE books SET opened = 0 WHERE id = ?", arrayOf(book.id))
                library.applyExchange(plan.changes, plan.shelves, plan.manualOrder)
                val localReading = library.books().single { it.id == book.id }
                check(localReading.finished == null && localReading.showsInContinue && localReading.sourceOffset == 3)
                check(!localReading.isRereading && localReading.completedRereads == 1)

                days.put(days.getJSONObject(0))
                check(runCatching { ReadingExchange.prepare(input.toString().byteInputStream(), library, zone) }.isFailure)
            }
            Library(targetContext, name, folder).use { reopened ->
                val before = reopened.books().map { it.id }.toSet()
                val shelf = reopened.collections().single { it.id == savedShelf }
                check(shelf.bookIDs.size == 2)
                check(reopened.shelfOrder()[ShelfOrder.collection(shelf.id)]?.size == 2)
                reopened.saveCollection("海岸故事", shelf.id)
                check(reopened.collections().first().name == "海岸故事")
                check(reopened.collections().first().bookIDs == shelf.bookIDs)
                reopened.updateCollectionMembers(shelf.id, setOf("missing"), shelf.bookIDs)
                check(reopened.collections().first().bookIDs.isEmpty())
                reopened.updateCollectionMembers(shelf.id, shelf.bookIDs, emptySet())
                check(reopened.collections().first().bookIDs == shelf.bookIDs)
                reopened.removeCollection(shelf.id)
                check(reopened.shelfOrder()[ShelfOrder.collection(shelf.id)] == null)
                check(reopened.collections().single().name == "空书架")
                check(reopened.books().map { it.id }.toSet() == before)
            }
        } finally {
            deleteTestPreferences(prefsName)
        }
    }

    private fun verifyRereading(name: String, folder: File) {
        val now = java.time.Instant.parse("2026-12-03T12:30:00Z").toEpochMilli()
        val previousViewport = ReaderOrigin(4, 500, continuousFraction = .42f, continuousTextOffset = 540)
        val id = Library(targetContext, name, folder).use { library ->
            val book = library.importBook("Reread.txt", "Return to the harbor.\n".repeat(270).byteInputStream())
            check(!library.startReread(book.id, now))
            library.setPosition(book.id, 4, 500)
            library.saveReaderViewport(book.id, previousViewport)
            library.markFinished(book.id, now)
            check(library.startReread(book.id, now + 10))
            check(!library.startReread(book.id, now + 11))
            val started = library.books().single { it.id == book.id }
            check(started.page == 0 && started.sourceOffset == null && started.eligibleForResume)
            check(library.readerViewport(book.id, 4, 500) == null)
            library.setPosition(book.id, 1, 100)
            library.saveReaderViewport(book.id, ReaderOrigin(1, 100, continuousFraction = .75f))
            book.id
        }
        Library(targetContext, name, folder).use { library ->
            val active = library.books().single { it.id == id }
            check(active.isRereading && active.page == 1 && active.sourceOffset == 100 && active.completedRereads == 0)
            check(library.cancelReread(id))
            val restored = library.books().single { it.id == id }
            check(restored.page == 4 && restored.sourceOffset == 500 && !restored.eligibleForResume)
            check(library.readerViewport(id, 4, 500) == previousViewport)
            check(library.readerViewport(id, 1, 100) == null)
            check(library.startReread(id, now + 20))
            library.markFinished(id, now + 30)
            library.markFinished(id, now + 40)
        }
        Library(targetContext, name, folder).use { library ->
            val finished = library.books().single { it.id == id }
            check(finished.completedRereads == 1 && !finished.isRereading && finished.finished == now + 30)
            val lastYear = now - 365L * 86_400_000
            library.editFinishedDate(id, lastYear, now)
            val edited = library.books().single { it.id == id }
            check(edited.finished == lastYear && edited.completedRereads == 1)
        }
    }
}
