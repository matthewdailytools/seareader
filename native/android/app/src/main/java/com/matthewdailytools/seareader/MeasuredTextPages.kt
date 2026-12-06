package com.matthewdailytools.seareader

import android.graphics.text.LineBreaker
import android.text.Layout
import android.text.StaticLayout
import android.text.TextDirectionHeuristics
import android.text.TextPaint

/** Screen pages over immutable text, separate from persistent publication positions. */
internal class MeasuredTextPages private constructor(
    private val starts: IntArray,
    private val end: Int,
    val isComplete: Boolean,
    private val illustrationHeights: Map<Int, Int> = emptyMap()
) {
    val count get() = starts.size
    fun start(index: Int) = starts[index]
    fun end(index: Int) = starts.getOrNull(index + 1) ?: end
    fun illustrationHeight(offset: Int): Int? = illustrationHeights[offset]

    fun pageAt(offset: Int): Int? {
        if (offset < 0 || offset > end || offset == end && !isComplete) return null
        val index = starts.binarySearch(offset)
        return if (index >= 0) index else (-index - 2).coerceAtLeast(0)
    }

    companion object {
        private fun layout(text: CharSequence, start: Int, end: Int, paint: TextPaint, width: Int, spacing: Float): StaticLayout =
            StaticLayout.Builder.obtain(text, start, end, paint, width)
                .setAlignment(Layout.Alignment.ALIGN_NORMAL)
                .setTextDirection(TextDirectionHeuristics.FIRSTSTRONG_LTR)
                .setIncludePad(false)
                .setLineSpacing(spacing, 1f)
                .setBreakStrategy(LineBreaker.BREAK_STRATEGY_SIMPLE)
                .setHyphenationFrequency(Layout.HYPHENATION_FREQUENCY_NONE)
                .build()

        fun measureEpub(
            publication: Epub, source: EpubScreenSource, paint: TextPaint, width: Int, height: Int,
            lineSpacing: Float, anchor: Int, imageLimit: Int, fallbackImageHeight: Int,
            measureVertical: ((IntRange, EpubWriting) -> IntArray)? = null,
            followAuthoredFlow: Boolean = false,
            publish: (MeasuredTextPages) -> Unit
        ) {
            val starts = ArrayList<Int>()
            val imageHeights = mutableMapOf<Int, Int>()
            val sizes = mutableMapOf<String, Pair<Int, Int>?>()
            var pageStart = 0
            var allocated = 0
            var published = 0
            var anchorPage: Int? = null

            fun seal(end: Int) {
                if (end <= pageStart) return
                if (anchor in pageStart until end) anchorPage = starts.size
                starts.add(pageStart)
                pageStart = end
                allocated = 0
                val complete = end == source.length
                val firstReady = published == 0 && anchorPage?.let {
                    starts.size >= it + if (measureVertical == null) 3 else 2
                } == true
                if (complete || firstReady || (published > 0 && starts.size - published >= maxOf(128, published / 2))) {
                    publish(MeasuredTextPages(starts.toIntArray(), end, complete, imageHeights.toMap()))
                    published = starts.size
                }
            }

            fun allocate(start: Int, pixels: Int) {
                if (allocated > 0 && pixels > height - allocated) seal(start)
                allocated += pixels
            }

            fun addText(start: Int, end: Int) {
                if (start >= end) return
                var cursor = start
                var window = 16_384
                while (cursor < end && !Thread.currentThread().isInterrupted) {
                    var limit = cursor + minOf(window, end - cursor)
                    if (limit < end && source.charAt(limit).isLowSurrogate()) limit--
                    val text = source.styled(cursor, limit)
                    val probe = layout(text, 0, text.length, paint, width, lineSpacing)
                    val keepLines = if (limit < end) probe.lineCount - 1 else probe.lineCount
                    val next = if (limit < end) cursor + probe.getLineStart(keepLines) else limit
                    if (cursor == next && limit < end) {
                        window += window.coerceAtMost(end - cursor - window)
                        continue
                    }
                    for (line in 0 until keepLines) {
                        val position = probe.getLineStart(line)
                        if (position >= text.length) break
                        allocate(cursor + position, probe.getLineBottom(line) - probe.getLineTop(line))
                    }
                    cursor = next
                    window = 16_384
                }
            }

            for (chapter in source.chapters) {
                if (Thread.currentThread().isInterrupted) return
                var cursor = chapter.first
                val end = chapter.last + 1
                // Keep navigation adjacency across scrolling chapters without assigning them device folios.
                if (followAuthoredFlow && source.position(cursor)?.first?.let(publication::readingFlow)?.scrolls == true) {
                    seal(end)
                    continue
                }
                val writing = source.writingAt(cursor)
                if (writing != EpubWriting.HORIZONTAL) {
                    val boundaries = checkNotNull(measureVertical)(chapter, writing)
                    check(boundaries.firstOrNull() == 0)
                    val atomic = source.verticalSpans(chapter.first, end).sortedBy(EpubVerticalSpan::start)
                    var spanIndex = 0
                    var spanEnd = 0
                    var previous = 0
                    for (index in 1 until boundaries.size) {
                        val boundary = boundaries[index]
                        while (spanIndex < atomic.size && atomic[spanIndex].start < boundary) {
                            spanEnd = maxOf(spanEnd, atomic[spanIndex++].end)
                        }
                        check(boundary > previous && boundary <= chapter.last - chapter.first && boundary >= spanEnd &&
                            !source.charAt(chapter.first + boundary).isLowSurrogate())
                        previous = boundary
                    }
                    for (index in 1 until boundaries.size) seal(chapter.first + boundaries[index])
                    seal(end)
                    continue
                }
                for (figure in source.figures(cursor, end)) {
                    addText(cursor, figure.start)
                    if (Thread.currentThread().isInterrupted) return
                    if (figure.resource !in sizes) sizes[figure.resource] = publication.illustrationSize(figure.resource)
                    val aspect = sizes[figure.resource]
                    val naturalHeight = aspect?.let { (width.toDouble() * it.second / it.first).toInt() } ?: fallbackImageHeight
                    val pixels = naturalHeight.coerceIn(1, minOf(height, imageLimit))
                    allocate(figure.start, pixels)
                    imageHeights[figure.start] = pixels
                    cursor = figure.end
                }
                addText(cursor, end)
                if (Thread.currentThread().isInterrupted) return
                seal(end)
            }
        }

        fun measure(
            text: String, paint: TextPaint, width: Int, height: Int, lineSpacing: Float,
            anchor: Int, publish: (MeasuredTextPages) -> Unit
        ) {
            val starts = ArrayList<Int>()
            var start = 0
            var published = 0
            var anchorPage: Int? = null
            var windowSize = 16_384
            while (start < text.length && !Thread.currentThread().isInterrupted) {
                val initial = start
                var limit = start + windowSize.coerceAtMost(text.length - start)
                if (limit < text.length && text[limit].isLowSurrogate()) limit--
                val layout = layout(text, start, limit, paint, width, lineSpacing)
                var line = 0
                while (line < layout.lineCount && start < limit) {
                    val top = layout.getLineTop(line)
                    var after = line + 1
                    while (after < layout.lineCount && layout.getLineBottom(after) - top <= height) after++
                    // The last line of a window can be incomplete. Lay it out with its following text.
                    if (after == layout.lineCount && limit < text.length) break
                    val end = if (after == layout.lineCount) limit else layout.getLineStart(after)
                    if (end <= start) break
                    if (anchor in start until end) anchorPage = starts.size
                    starts.add(start)
                    start = end
                    line = after
                }
                if (start == initial && limit < text.length) {
                    windowSize += windowSize.coerceAtMost(text.length - start - windowSize)
                    continue
                }
                check(start > initial) { "Text pagination stalled at source offset $start" }
                windowSize = 16_384
                val complete = start >= text.length
                val firstReady = published == 0 && anchorPage?.let { starts.size >= it + 3 } == true
                if (complete || firstReady || (published > 0 && starts.size - published >= maxOf(128, published / 2))) {
                    publish(MeasuredTextPages(starts.toIntArray(), start, complete))
                    published = starts.size
                }
            }
        }
    }
}
