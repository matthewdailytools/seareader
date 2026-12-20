package com.matthewdailytools.seareader

import android.graphics.PointF
import android.graphics.RectF
import android.os.Bundle
import org.json.JSONArray
import org.json.JSONObject

internal enum class ReaderLayout(val title: String) {
    AUTO("自动"), SINGLE("单页"), FACING("双页"), CONTINUOUS("连续滚动");

    fun resolve(widthDp: Int): ReaderLayout = when {
        this == AUTO -> if (widthDp >= 720) FACING else SINGLE
        this == FACING && widthDp < 640 -> SINGLE
        else -> this
    }

    fun visible(page: Int, count: Int): IntRange {
        require(page in 0 until count)
        val first = if (this == FACING) page / 2 * 2 else page
        return first until minOf(count, first + if (this == FACING) 2 else 1)
    }

    fun turn(page: Int, count: Int, forward: Boolean): Int {
        val visible = visible(page, count)
        return if (forward) {
            (visible.last + 1).takeIf { it < count } ?: page
        } else {
            if (visible.first == 0) page else maxOf(0, visible.first - if (this == FACING) 2 else 1)
        }
    }
}

internal fun contentsSidebarWidth(widthDp: Int): Int = if (widthDp >= 720) 248 else 0

internal data class FixedReaderViewport(
    val zoom: Float, val centers: Map<Int, PointF>, val continuousPageFraction: Float?, val outlineIndex: Int? = null
) {
    fun save() = Bundle().apply {
        putFloat("zoom", zoom)
        continuousPageFraction?.let { putFloat("continuousPageFraction", it) }
        outlineIndex?.let { putInt("outlineIndex", it) }
        putIntArray("pages", centers.keys.toIntArray())
        putFloatArray("centers", centers.values.flatMap { listOf(it.x, it.y) }.toFloatArray())
    }

    companion object {
        fun restore(state: Bundle?): FixedReaderViewport? {
            state ?: return null
            val pages = state.getIntArray("pages") ?: return null
            val coordinates = state.getFloatArray("centers") ?: return null
            if (coordinates.size != pages.size * 2 || coordinates.any { it !in 0f..1f }) return null
            val zoom = state.getFloat("zoom")
            if (zoom !in FixedPageView.MIN_ZOOM..FixedPageView.MAX_ZOOM) return null
            val centers = pages.withIndex().associate { (index, page) ->
                page to PointF(coordinates[index * 2], coordinates[index * 2 + 1])
            }
            val fraction = state.getFloat("continuousPageFraction", Float.NaN).takeIf { it in 0f..1f }
            val outline = state.getInt("outlineIndex", -1).takeIf { it >= 0 }
            return FixedReaderViewport(zoom, centers, fraction, outline)
        }
    }
}

internal data class ReaderOrigin(
    val page: Int, val sourceOffset: Int?, val pdfHit: AndroidPdfSearch.Hit? = null,
    val fixedViewport: FixedReaderViewport? = null,
    val continuousFraction: Float? = null,
    val continuousOffset: Int? = null,
    val continuousWidth: Int? = null,
    val continuousTypography: String? = null,
    val continuousTextOffset: Int? = null,
    val pagedTextOffset: Int? = null,
    val pagedScroll: PagedTextScroll? = null,
    val textMatch: List<TextHighlight> = emptyList(),
    val findOccurrence: ReaderFindOccurrence? = null,
    val verticalEnd: Boolean = false
) {
    fun offsetForLayout(width: Int, typography: String): Int? =
        continuousOffset?.takeIf { continuousWidth == width && continuousTypography == typography }
}

// The current viewport is live. Points before the cursor are behind it and the
// rest are ahead. Both directions share the same bounded saved-state budget.
internal data class ReaderJumpHistory(val points: List<ReaderOrigin> = emptyList(), val cursor: Int = points.size) {
    val canReturn get() = cursor > 0
    val canAdvance get() = cursor < points.size

    fun recording(current: ReaderOrigin) = ReaderJumpHistory((points.take(cursor) + current).takeLast(CAPACITY))

    private fun index(forward: Boolean) = if (forward) cursor else cursor - 1
    fun target(forward: Boolean) = points.getOrNull(index(forward))

    fun moving(forward: Boolean, current: ReaderOrigin): ReaderJumpHistory {
        val slot = index(forward)
        return ReaderJumpHistory(points.toMutableList().apply { this[slot] = current }, if (forward) cursor + 1 else cursor - 1)
    }

    companion object { const val CAPACITY = 32 }
}

internal data class PagedTextScroll(val y: Int, val width: Int, val typography: String) {
    fun offsetForLayout(width: Int, typography: String): Int? =
        y.takeIf { this.width == width && this.typography == typography }
}

// Retain the drawable regions without carrying unbounded text into activity state.
private const val MAX_SAVED_MATCH_REGIONS = 512

internal fun AndroidPdfSearch.Hit.saveMatch() = Bundle().apply {
    putInt("page", page)
    putBoolean("annotation", annotation)
    val regions = bounds.take(MAX_SAVED_MATCH_REGIONS)
    val coordinates = FloatArray(regions.size * 4)
    regions.forEachIndexed { index, rect ->
        val offset = index * 4
        coordinates[offset] = rect.left
        coordinates[offset + 1] = rect.top
        coordinates[offset + 2] = rect.right
        coordinates[offset + 3] = rect.bottom
    }
    putFloatArray("regions", coordinates)
}

internal fun restorePdfMatch(state: Bundle?): AndroidPdfSearch.Hit? {
    state ?: return null
    val page = state.getInt("page", -1)
    val coordinates = state.getFloatArray("regions") ?: return null
    if (page < 0 || coordinates.isEmpty() || coordinates.size % 4 != 0 ||
        coordinates.size > MAX_SAVED_MATCH_REGIONS * 4 || coordinates.any { it !in 0f..1f }) return null
    val regions = (coordinates.indices step 4).map { offset ->
        RectF(coordinates[offset], coordinates[offset + 1], coordinates[offset + 2], coordinates[offset + 3])
    }
    if (regions.any { it.isEmpty }) return null
    return AndroidPdfSearch.Hit(page, regions, "", 1, annotation = state.getBoolean("annotation"))
}

private const val MAX_SAVED_TEXT_MATCH_PARTS = 32
private const val MAX_SAVED_TEXT_MATCH_LENGTH = 1024

internal fun List<TextHighlight>.saveTextMatch(): Bundle? {
    if (isEmpty() || size > MAX_SAVED_TEXT_MATCH_PARTS || sumOf { it.quote.length } > MAX_SAVED_TEXT_MATCH_LENGTH) return null
    return Bundle().apply {
        putIntArray("ranges", flatMap { listOf(it.page, it.start, it.end) }.toIntArray())
        putStringArrayList("quotes", ArrayList(map(TextHighlight::quote)))
    }
}

internal fun restoreTextMatch(state: Bundle?): List<TextHighlight> {
    val ranges = state?.getIntArray("ranges") ?: return emptyList()
    val quotes = state.getStringArrayList("quotes") ?: return emptyList()
    if (quotes.size > MAX_SAVED_TEXT_MATCH_PARTS || ranges.size != quotes.size * 3 ||
        quotes.sumOf(String::length) > MAX_SAVED_TEXT_MATCH_LENGTH) return emptyList()
    val result = quotes.mapIndexed { index, quote ->
        val page = ranges[index * 3]
        val start = ranges[index * 3 + 1]
        val end = ranges[index * 3 + 2]
        if (page < 0 || start < 0 || end <= start || end - start != quote.length) return emptyList()
        TextHighlight(page, start, end, quote)
    }
    return result
}

// Continuous scrolling can keep several short original pages in the viewport.
private const val MAX_CHECKPOINT_PAGE_CENTERS = 64

internal fun FixedReaderViewport.saveCheckpoint(): JSONObject {
    val pages = centers.entries.take(MAX_CHECKPOINT_PAGE_CENTERS)
    return JSONObject()
        .put("zoom", zoom.toDouble())
        .put("fraction", continuousPageFraction?.toDouble())
        .put("outlineIndex", outlineIndex)
        .put("pages", JSONArray(pages.map { it.key }))
        .put("centers", JSONArray(pages.flatMap { listOf(it.value.x.toDouble(), it.value.y.toDouble()) }))
}

internal fun restoreFixedCheckpoint(checkpoint: JSONObject?): FixedReaderViewport? {
    checkpoint ?: return null
    val pages = checkpoint.optJSONArray("pages") ?: return null
    if (pages.length() > MAX_CHECKPOINT_PAGE_CENTERS) return null
    val indices = IntArray(pages.length()) { pages.optInt(it, -1) }
    if (indices.any { it < 0 }) return null
    val centers = checkpoint.optJSONArray("centers").readCoordinates(MAX_CHECKPOINT_PAGE_CENTERS * 2) ?: return null
    return FixedReaderViewport.restore(Bundle().apply {
        putFloat("zoom", checkpoint.optDouble("zoom").toFloat())
        putFloat("continuousPageFraction", checkpoint.optDouble("fraction").toFloat())
        putInt("outlineIndex", checkpoint.optInt("outlineIndex", -1))
        putIntArray("pages", indices)
        putFloatArray("centers", centers)
    })
}

internal fun AndroidPdfSearch.Hit.saveCheckpoint() = JSONObject()
    .put("page", page)
    .put("annotation", annotation)
    .put("regions", JSONArray(bounds.take(MAX_SAVED_MATCH_REGIONS).flatMap { region ->
        listOf(region.left.toDouble(), region.top.toDouble(), region.right.toDouble(), region.bottom.toDouble())
    }))

internal fun restoreMatchCheckpoint(checkpoint: JSONObject?): AndroidPdfSearch.Hit? {
    checkpoint ?: return null
    val coordinates = checkpoint.optJSONArray("regions").readCoordinates(MAX_SAVED_MATCH_REGIONS * 4) ?: return null
    return restorePdfMatch(Bundle().apply {
        putInt("page", checkpoint.optInt("page", -1))
        putBoolean("annotation", checkpoint.optBoolean("annotation"))
        putFloatArray("regions", coordinates)
    })
}

private fun JSONArray?.readCoordinates(limit: Int): FloatArray? {
    if (this == null || length() > limit) return null
    return FloatArray(length()) { optDouble(it).toFloat() }
}

internal fun ReaderOrigin.saveCheckpoint() = JSONObject()
    .put("page", page)
    .put("offset", sourceOffset)
    .put("verticalEnd", true.takeIf { verticalEnd })
    .put("match", pdfHit?.saveCheckpoint())
    .put("viewport", fixedViewport?.saveCheckpoint())
    .put("fraction", continuousFraction?.toDouble())
    .put("continuousOffset", continuousOffset)
    .put("continuousWidth", continuousWidth)
    .put("continuousTypography", continuousTypography)
    .put("continuousTextOffset", continuousTextOffset)
    .put("pagedTextOffset", pagedTextOffset)
    .put("pagedScroll", pagedScroll?.let { JSONObject().put("y", it.y).put("width", it.width).put("typography", it.typography) })

internal fun restoreOriginCheckpoint(checkpoint: JSONObject): ReaderOrigin? {
    val page = checkpoint.optInt("page", -1).takeIf { it >= 0 } ?: return null
    return ReaderOrigin(page, checkpoint.optInt("offset", -1).takeIf { it >= 0 },
        verticalEnd = checkpoint.optBoolean("verticalEnd"),
        pdfHit = restoreMatchCheckpoint(checkpoint.optJSONObject("match")),
        fixedViewport = restoreFixedCheckpoint(checkpoint.optJSONObject("viewport")),
        continuousFraction = checkpoint.optDouble("fraction").toFloat().takeIf { it in 0f..1f },
        continuousOffset = checkpoint.optInt("continuousOffset", -1).takeIf { it >= 0 },
        continuousWidth = checkpoint.optInt("continuousWidth", -1).takeIf { it > 0 },
        continuousTypography = checkpoint.optString("continuousTypography").takeIf { it.isNotEmpty() },
        continuousTextOffset = checkpoint.optInt("continuousTextOffset", -1).takeIf { it >= 0 },
        pagedTextOffset = checkpoint.optInt("pagedTextOffset", -1).takeIf { it >= 0 },
        pagedScroll = checkpoint.optJSONObject("pagedScroll")?.let {
            val y = it.optInt("y", -1)
            val width = it.optInt("width", -1)
            val typography = it.optString("typography")
            if (y >= 0 && width > 0 && typography.isNotEmpty()) PagedTextScroll(y, width, typography) else null
        })
}

internal fun horizontalPageTurn(
    deltaX: Float, deltaY: Float, threshold: Float, rightToLeft: Boolean,
    canPanLeft: Boolean = false, canPanRight: Boolean = false
): Boolean? {
    val horizontal = kotlin.math.abs(deltaX)
    if (horizontal < threshold || horizontal <= kotlin.math.abs(deltaY) * 1.6f) return null
    if (if (deltaX > 0) canPanLeft else canPanRight) return null
    return (deltaX < 0) != rightToLeft
}

internal fun pageEdgeTurn(x: Float, width: Float, maximumEdge: Float, rightToLeft: Boolean, bothAdvance: Boolean): Boolean? {
    if (width <= 0 || x !in 0f..width) return null
    val edge = minOf(maximumEdge, width * 0.08f)
    if (x > edge && x < width - edge) return null
    return bothAdvance || ((x >= width - edge) != rightToLeft)
}
