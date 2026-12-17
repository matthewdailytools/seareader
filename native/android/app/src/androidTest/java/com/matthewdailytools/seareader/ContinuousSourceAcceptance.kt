package com.matthewdailytools.seareader

import android.app.Instrumentation
import android.graphics.Rect
import android.os.SystemClock
import android.view.InputDevice
import android.view.MotionEvent
import android.widget.ListView
import org.json.JSONObject
import java.io.File
import java.util.UUID

private const val BLOCK = 1
private val rows = (1..340).map { "Pier ${it.toString().padStart(3, '0')} 🌊 港" }

internal fun continuousSourceChapter(path: String, bytes: ByteArray): ByteArray {
    if (path != "EPUB/chapter-1.xhtml") return bytes
    val xhtml = bytes.decodeToString()
    val body = rows.joinToString("") { "<p>$it</p>" }
    return (xhtml.substringBefore("<body>") + "<body><div id=\"opening\">$body</div></body>" +
        xhtml.substringAfter("</body>")).toByteArray()
}

private data class VisibleLine(val range: IntRange, val bounds: Rect, val height: Int)

// Inspect the rendered line independently of the reader's saved offset and viewport.
private fun Instrumentation.visibleLine(list: ListView, source: String): VisibleLine {
    waitForIdleSync()
    // An injected UP may still start a fling. Measure only after the list has
    // stopped moving for a full checkpoint window, independent of stored progress.
    val started = SystemClock.uptimeMillis()
    var lastMotion = started
    var previous: Pair<Int, Int>? = null
    while (true) {
        var current: Pair<Int, Int>? = null
        runOnMainSync {
            list.getChildAt(0)?.let { current = list.firstVisiblePosition to it.top }
        }
        val now = SystemClock.uptimeMillis()
        if (current == null || current != previous) lastMotion = now
        previous = current
        if (now - lastMotion >= 450) break
        check(now - started < 5_000) { "Continuous reader did not settle: $current" }
        SystemClock.sleep(50)
    }
    var line: VisibleLine? = null
    runOnMainSync {
        val block = list.getChildAt(0) as? ReaderTextBlock ?: return@runOnMainSync
        check(previous == (list.firstVisiblePosition to block.top)) { "Continuous reader moved during sampling" }
        val layout = block.layout ?: return@runOnMainSync
        val bounds = Rect()
        if (!list.getGlobalVisibleRect(bounds) || list.firstVisiblePosition != BLOCK ||
            block.sourceText.toString() != source) return@runOnMainSync
        val index = layout.getLineForVertical(list.paddingTop - block.top - block.totalPaddingTop)
        val start = block.sourceOffset(layout.getLineStart(index))
        val end = block.sourceOffset(layout.getLineEnd(index))
        line = VisibleLine(start until end, bounds, layout.getLineBottom(index) - layout.getLineTop(index))
    }
    return checkNotNull(line) { "Expected the second source block at the top of the continuous reader" }
}

private fun Instrumentation.dragUp(line: VisibleLine) {
    val bounds = line.bounds
    val x = bounds.exactCenterX()
    val y = bounds.top + bounds.height() * .80f
    val distance = minOf(bounds.height() * .60f, line.height * 10.4f)
    val down = SystemClock.uptimeMillis()
    fun touch(action: Int, position: Float) {
        val event = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, x, position, 0)
        event.source = InputDevice.SOURCE_TOUCHSCREEN
        // Waiting for an idle window after DOWN can turn the swipe into a text
        // selection on a busy emulator. Drain the input queue on UP instead.
        try { check(uiAutomation.injectInputEvent(event, action == MotionEvent.ACTION_UP)) } finally { event.recycle() }
    }
    touch(MotionEvent.ACTION_DOWN, y)
    for (step in 1..10) {
        SystemClock.sleep(18)
        touch(MotionEvent.ACTION_MOVE, y - distance * step / 10)
    }
    // Release at rest so the gesture stays in this block even on a small screen.
    SystemClock.sleep(150)
    touch(MotionEvent.ACTION_MOVE, y - distance)
    SystemClock.sleep(30)
    touch(MotionEvent.ACTION_UP, y - distance)
}

internal fun Instrumentation.verifyContinuousSourceSync(
    epub: ByteArray,
    withReader: (Library, Book, (ListView, () -> Unit) -> Unit) -> Unit,
    verifyLegacyPagedLine: (Library, Book, String) -> Unit
): String {
    val account = sha256OfCloudString("continuous-source-reader")
    val txt = rows.joinToString("\n", prefix = "\uFEFF").toByteArray()
    return listOf("TXT" to txt, "EPUB" to epub).joinToString("\n") { (format, data) ->
        val name = "continuous-${UUID.randomUUID()}"
        val folder = File(targetContext.cacheDir, name)
        try {
            Library(targetContext, name, folder).use { library ->
                val book = library.importBook("Pier log.${format.lowercase()}", data.inputStream())
                library.setReadingLayout(book.id, ReaderLayout.CONTINUOUS)
                fun current() = library.books().single()
                NativeDocument.open(library.file(book), book).use { doc ->
                    check(doc.pageCount > 2 && doc.format == format)
                    if (doc is Epub) check(!doc.hasAuthoredReadingFlow && doc.hasHorizontalScreenText &&
                        doc.pageAtChapterStart(0) == 0 && checkNotNull(doc.pageAtChapterStart(1)) > BLOCK)
                    val source = checkNotNull(doc.text(BLOCK))
                    val base = if (doc is Epub) 0 else checkNotNull(doc.sourceOffset(BLOCK)).also { check(it > 0) }
                    val chapterBase = if (doc is Epub) doc.text(0).length else 0
                    // Use a non-line-start UTF-16 offset so initial layout must retain the exact anchor.
                    val remote = source.indexOf("港", source.length / 3)
                    check(remote > 0)
                    fun receive(anchor: CloudReadingAnchor, expected: Int) {
                        val parsed = checkNotNull(CloudReadingAnchor.parse(JSONObject(anchor.json().toString())))
                        val restored = checkNotNull(parsed.resolve(doc))
                        check(restored.page == BLOCK && restored.sourceOffset == base + expected) { "$format $restored" }
                        check(library.applyCloudPosition(current(), restored, account))
                        check(library.readerViewport(book.id, BLOCK, restored.sourceOffset) == null)
                    }
                    fun stored(local: Int): CloudReadingAnchor {
                        val saved = current()
                        check(saved.page == BLOCK && saved.sourceOffset == base + local && saved.cloudProgressOwner == account) {
                            "$format expected block $BLOCK, offset ${base + local}, got ${saved.page}:${saved.sourceOffset}"
                        }
                        val upload = checkNotNull(CloudReadingAnchor.from(doc, saved.page, saved.sourceOffset))
                        if (doc is Epub) {
                            check(upload is CloudReadingAnchor.Chapter && upload.chapter == 0 &&
                                upload.offset == chapterBase + local) { "$format $upload" }
                        } else check(upload == CloudReadingAnchor.Txt(base + local, "utf-8")) { "$format $upload" }
                        return upload
                    }

                    val incoming = if (doc is Epub) CloudReadingAnchor.Chapter(0, chapterBase + remote, null)
                        else CloudReadingAnchor.Txt(base + remote, "utf-8")
                    receive(incoming, remote)
                    // A previous release could save an unscrolled local viewport alongside
                    // a precise incoming position. Simply opening the book must not erase it.
                    library.saveReaderViewport(book.id, ReaderOrigin(BLOCK, base + remote,
                        continuousOffset = 0, continuousFraction = 0f, continuousTextOffset = 0))
                    check(library.readerViewport(book.id, BLOCK, base + remote)?.continuousTextOffset == 0)
                    withReader(library, current()) { list, _ ->
                        check(remote in visibleLine(list, source).range) { "$format used a stale empty viewport" }
                        stored(remote)
                    }
                    stored(remote) // The outgoing EPUB may also include the surrounding text.
                    receive(incoming, remote)
                    var moved = -1
                    withReader(library, current()) { list, bookmark ->
                        val opening = visibleLine(list, source)
                        check(remote in opening.range && remote > opening.range.first) {
                            "$format received $remote but opened at ${opening.range}"
                        }
                        stored(remote)
                        dragUp(opening)
                        moved = visibleLine(list, source).range.first
                        check(moved > opening.range.last) { "$format did not scroll beyond ${opening.range}" }
                        val upload = stored(moved)
                        bookmark()
                        val mark = library.marks(book.id).single()
                        check(mark.bookmarked && mark.page == BLOCK && mark.sourceOffset == base + moved &&
                            CloudReadingAnchor.from(doc, mark.page, mark.sourceOffset) == upload) { "$format $mark vs $upload" }
                    }
                    val upload = stored(moved)
                    check(library.readerViewport(book.id, BLOCK, base + moved)?.continuousTextOffset == moved)
                    fun reopen() {
                        withReader(library, current()) { list, _ ->
                            val shown = visibleLine(list, source)
                            check(shown.range.first == moved) { "$format expected $moved after reopening, got ${shown.range}" }
                            check(stored(moved) == upload)
                        }
                    }
                    reopen() // Local viewport, including the original pixel offset.
                    receive(upload, moved) // Same position with no local viewport on the receiving reader.
                    reopen()
                    if (format == "TXT") {
                        receive(CloudReadingAnchor.Txt(base, "utf-8"), 0)
                        library.saveReaderViewport(book.id, ReaderOrigin(BLOCK, base,
                            continuousFraction = moved.toFloat() / source.length, continuousTextOffset = moved))
                        library.setReadingLayout(book.id, ReaderLayout.SINGLE)
                        verifyLegacyPagedLine(library, current(), source.substring(moved).substringBefore('\n'))
                        stored(moved)
                    }
                    "PASS: continuous-source-sync $format, block=$BLOCK, received=${base + remote}, " +
                        "scrolled=${base + moved}, legacy viewport, bookmark, local and cloud reopen"
                }
            }
        } finally {
            targetContext.deleteDatabase(name)
            folder.deleteRecursively()
        }
    }
}
