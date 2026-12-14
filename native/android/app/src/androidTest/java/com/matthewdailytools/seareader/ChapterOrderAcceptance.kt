package com.matthewdailytools.seareader

import android.app.Activity
import android.app.Instrumentation
import android.graphics.Rect
import android.os.SystemClock
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.widget.ListView
import android.widget.TextView

private const val BRIDGE = "Bridge000"
private val ledger = (0..51).map { "P${it.toString().padStart(6, '0')}" } + BRIDGE +
    (0..154).map { "E${it.toString().padStart(6, '0')}" }
private val markerPattern = Regex("[PE][0-9]{6}|$BRIDGE")
private val pagePattern = Regex("""(\d+)(?:–(\d+))? / (\d+)""")

private data class OrderFrame(
    val pages: IntRange, val total: Int, val leaves: List<List<String>>,
    val scrollBounds: Rect?, val atTop: Boolean, val atBottom: Boolean
)

// Read only lines whose centers are actually on screen. A continuous TextView can
// contain several screens of text, including markers not yet scrolled into view.
private fun visibleRows(block: ReaderTextBlock): List<String> {
    val visible = Rect()
    val layout = block.layout ?: return emptyList()
    if (!block.getLocalVisibleRect(visible)) return emptyList()
    return markerPattern.findAll(block.sourceText).mapNotNull { match ->
        val line = layout.getLineForOffset(block.layoutOffset(match.range.first))
        val center = block.totalPaddingTop + (layout.getLineTop(line) + layout.getLineBottom(line)) / 2
        match.value.takeIf { center in visible.top until visible.bottom }
    }.toList()
}

private fun orderFrame(activity: Activity, continuous: Boolean): OrderFrame? {
    if (!activity.hasWindowFocus()) return null
    var folio: MatchResult? = null
    val columns = mutableListOf<Pair<Rect, List<String>>>()
    var scroll: ListView? = null
    fun visit(view: View) {
        if (!view.isShown || view.alpha < .99f || view.translationX != 0f) return
        when (view) {
            is ReaderTextBlock -> {
                val bounds = Rect()
                if (view.getGlobalVisibleRect(bounds)) columns += bounds to visibleRows(view)
            }
            is TextView -> pagePattern.matchEntire(view.text.toString().substringBefore('\n'))?.let { folio = it }
            is ViewGroup -> {
                if (view is ListView && view.getChildAt(0) is ReaderTextBlock) scroll = view
                for (i in 0 until view.childCount) visit(view.getChildAt(i))
            }
        }
    }
    visit(activity.findViewById(android.R.id.content))
    val (start, end, total) = (folio ?: return null).destructured
    val pages = start.toInt()..(end.toIntOrNull() ?: start.toInt())
    val list = scroll
    if (continuous != (list != null) || columns.isEmpty()) return null
    val ordered = columns.sortedBy { if (continuous) it.first.top else it.first.left }
    if (!continuous) {
        if (columns.size != pages.count() || columns.any { it.second.isEmpty() }) return null
        if (columns.size == 2 && ordered.first().first.right > ordered.last().first.left) return null
    }
    val bounds = if (list == null) null else Rect().also { if (!list.getGlobalVisibleRect(it)) return null }
    return OrderFrame(pages, total.toInt(), ordered.map { it.second }, bounds,
        list?.canScrollVertically(-1) == false, list?.canScrollVertically(1) == false)
}

private fun Instrumentation.awaitOrderFrame(activity: Activity, first: Int? = null): OrderFrame {
    var seen: OrderFrame? = null
    repeat(160) {
        runOnMainSync { seen = orderFrame(activity, continuous = first == null) }
        seen?.let { if (first == null || it.pages.first == first) return it }
        SystemClock.sleep(50)
    }
    error("Expected ${first?.let { "first folio $it" } ?: "continuous chapter text"}, saw $seen")
}

private fun Instrumentation.verifyPagedOrder(activity: Activity, paired: Boolean): String {
    val frames = mutableListOf<OrderFrame>()
    var shown = awaitOrderFrame(activity, 1)
    val total = shown.total
    check(total in 3..ledger.size)
    while (true) {
        val last = minOf(shown.pages.first + if (paired) 1 else 0, total)
        check(shown.total == total && shown.pages.last == last) { "Unexpected spread $shown, paired=$paired" }
        frames += shown
        if (last == total) break
        sendKeyDownUpSync(KeyEvent.KEYCODE_PAGE_DOWN)
        shown = awaitOrderFrame(activity, last + 1)
    }
    val leaves = frames.flatMap { it.leaves }
    val read = leaves.flatten()
    check(read == ledger) { "Expected 208 ordered markers across $total pages, saw $read" }
    val bridge = leaves.indexOf(listOf(BRIDGE))
    check(bridge in 1 until leaves.lastIndex && leaves[bridge - 1].last() == "P000051" &&
        leaves[bridge + 1].first() == "E000000") { "The one-line chapter was not preserved: $leaves" }
    for (prior in frames.dropLast(1).asReversed()) {
        sendKeyDownUpSync(KeyEvent.KEYCODE_PAGE_UP)
        val restored = awaitOrderFrame(activity, prior.pages.first)
        check(restored == prior) { "Expected to return to $prior, got $restored" }
    }
    return "${read.size} markers, $total pages, ${frames.size} views both ways, Bridge000 page ${bridge + 1}"
}

private fun Instrumentation.dragChapter(bounds: Rect, forward: Boolean) {
    val down = SystemClock.uptimeMillis()
    fun touch(action: Int, step: Int) {
        val portion = (if (forward) step else 8 - step) / 8f
        val y = bounds.top + bounds.height() * (.80f - .60f * portion)
        val event = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, bounds.exactCenterX(), y, 0)
        event.source = InputDevice.SOURCE_TOUCHSCREEN
        try { check(uiAutomation.injectInputEvent(event, true)) } finally { event.recycle() }
    }
    touch(MotionEvent.ACTION_DOWN, 0)
    for (step in 1..8) {
        SystemClock.sleep(16)
        touch(MotionEvent.ACTION_MOVE, step)
    }
    // A lift alone need not contribute a sample to Android's velocity tracker.
    // Send a stationary move before release to keep consecutive screens overlapping.
    SystemClock.sleep(125)
    touch(MotionEvent.ACTION_MOVE, 8)
    SystemClock.sleep(30)
    touch(MotionEvent.ACTION_UP, 8)
    waitForIdleSync()
}

private fun Instrumentation.verifyScrollingOrder(activity: Activity): String {
    fun traverse(forward: Boolean): Int {
        val expected = if (forward) ledger else ledger.asReversed()
        var covered = 0
        var frames = 0
        var idle = 0
        while (true) {
            val screen = awaitOrderFrame(activity)
            val rows = screen.leaves.flatten().let { if (forward) it else it.asReversed() }
            check(rows.isNotEmpty()) { "Blank continuous reader: $screen" }
            val start = expected.indexOf(rows.first())
            val end = start + rows.size
            // Repeated observations are valid only where two successive viewports overlap.
            check(start >= 0 && (if (covered == 0) start == 0 else start < covered) &&
                end in covered..expected.size && expected.subList(start, end) == rows) {
                "Broken scroll sequence forward=$forward after $covered markers, visible=$rows"
            }
            idle = if (end == covered) idle + 1 else 0
            covered = end
            frames++
            if (if (forward) screen.atBottom else screen.atTop) break
            check(idle < 3) { "Scroll stuck at $screen" }
            dragChapter(checkNotNull(screen.scrollBounds), forward)
        }
        check(covered == expected.size) { "Scroll ended after $covered markers, forward=$forward" }
        return frames
    }
    val down = traverse(true)
    val up = traverse(false)
    return "${ledger.size} markers including Bridge000, $down forward and $up reverse views"
}

internal fun Instrumentation.verifyChapterReadingOrder(
    open: (ReaderLayout, (Activity) -> Unit) -> Unit
): String {
    val modes = mutableListOf(ReaderLayout.SINGLE)
    if (targetContext.resources.configuration.screenWidthDp >= 640) modes += ReaderLayout.FACING
    modes += ReaderLayout.CONTINUOUS
    return modes.joinToString("\n") { layout ->
        lateinit var proof: String
        open(layout) { activity ->
            proof = if (layout == ReaderLayout.CONTINUOUS) verifyScrollingOrder(activity)
                else verifyPagedOrder(activity, layout == ReaderLayout.FACING)
        }
        "PASS: chapter-reading-order $layout, $proof"
    }
}
