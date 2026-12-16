package com.matthewdailytools.seareader

import android.graphics.text.LineBreaker
import android.text.Layout
import android.text.SpannableStringBuilder
import android.text.StaticLayout
import android.text.TextDirectionHeuristics
import android.text.TextPaint

/** Keep the original paragraph base direction if a layout starts partway through it. */
internal class ReaderParagraphDirections(private val text: CharSequence) {
    private var paragraph = IntRange.EMPTY
    private var rightToLeft = false

    fun markFor(start: Int, end: Int): Char? {
        if (start >= end) return null
        val heuristic = TextDirectionHeuristics.FIRSTSTRONG_LTR
        if (start !in paragraph) {
            // EPUB joins the canonical slices without adding characters, even at a chapter break.
            val chapter = (text as? EpubScreenSource)?.chapterAt(start) ?: text.indices
            val first = if (start == chapter.first) start else maxOf(chapter.first, text.lastIndexOf('\n', start - 1) + 1)
            val last = text.indexOf('\n', start).takeIf { it in chapter } ?: (chapter.last + 1)
            paragraph = first until last
            rightToLeft = (text as? EpubScreenSource)?.authoredParagraphDirection(first)
                ?: heuristic.isRtl(text, first, last - first)
        }
        val clipped = heuristic.isRtl(text, start, minOf(end, paragraph.last + 1) - start)
        return if (clipped == rightToLeft) null else if (rightToLeft) '\u200f' else '\u200e'
    }

    fun marksFor(start: Int, content: CharSequence): ReaderDirectionMarks {
        val end = start + content.length
        val leading = markFor(start, end)
        if (text !is EpubScreenSource || !text.hasAuthoredParagraphDirections) return ReaderDirectionMarks.leading(leading)
        val marks = buildList {
            if (leading != null) add(0 to leading)
            var next = content.indexOf('\n') + 1
            while (next in 1 until content.length) {
                markFor(start + next, end)?.let { add(next to it) }
                next = content.indexOf('\n', next) + 1
            }
        }
        return ReaderDirectionMarks(marks)
    }
}

internal fun CharSequence.withParagraphMark(mark: Char?): CharSequence =
    if (mark == null) this else SpannableStringBuilder().append(mark).append(this)

/** Preserve source coordinates when the layout needs display-only paragraph direction marks. */
internal class ReaderDirectionMarks(private val marks: List<Pair<Int, Char>>) {
    private val sourceStarts = IntArray(marks.size) { marks[it].first }
    private val layoutStarts = IntArray(marks.size) { sourceStarts[it] + it }
    val isEmpty get() = marks.isEmpty()

    fun decorate(source: CharSequence): CharSequence {
        if (isEmpty) return source
        return SpannableStringBuilder(source).apply {
            for ((offset, mark) in marks.asReversed()) insert(offset, mark.toString())
        }
    }

    fun sourceOffset(layoutOffset: Int): Int = layoutOffset - countBefore(layoutStarts, layoutOffset)

    fun layoutOffset(sourceOffset: Int): Int = sourceOffset + countBefore(sourceStarts, sourceOffset + 1)

    private fun countBefore(offsets: IntArray, boundary: Int): Int {
        val index = offsets.binarySearch(boundary)
        return if (index >= 0) index else -index - 1
    }

    companion object {
        val EMPTY = ReaderDirectionMarks(emptyList())

        fun leading(mark: Char?): ReaderDirectionMarks = if (mark == null) EMPTY else ReaderDirectionMarks(listOf(0 to mark))
    }
}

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
            val paragraphDirections = ReaderParagraphDirections(source)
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
                    if (limit < end && source[limit].isLowSurrogate()) limit--
                    val content = source.styled(cursor, limit)
                    val marks = paragraphDirections.marksFor(cursor, content)
                    val text = marks.decorate(content)
                    val probe = layout(text, 0, text.length, paint, width, lineSpacing)
                    val keepLines = if (limit < end) probe.lineCount - 1 else probe.lineCount
                    fun sourceOffset(line: Int) = cursor + marks.sourceOffset(probe.getLineStart(line))
                    val next = if (limit < end) sourceOffset(keepLines) else limit
                    if (cursor == next && limit < end) {
                        window += window.coerceAtMost(end - cursor - window)
                        continue
                    }
                    for (line in 0 until keepLines) {
                        val position = sourceOffset(line)
                        if (position >= limit) break
                        allocate(position, probe.getLineBottom(line) - probe.getLineTop(line))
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
                            !source[chapter.first + boundary].isLowSurrogate())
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
            anchor: Int, headingOffsets: IntArray = intArrayOf(), publish: (MeasuredTextPages) -> Unit
        ) {
            val starts = ArrayList<Int>()
            val paragraphDirections = ReaderParagraphDirections(text)
            var start = 0
            var published = 0
            var anchorPage: Int? = null
            var windowSize = 16_384
            while (start < text.length && !Thread.currentThread().isInterrupted) {
                val initial = start
                var limit = start + windowSize.coerceAtMost(text.length - start)
                if (limit < text.length && text[limit].isLowSurrogate()) limit--
                val mark = paragraphDirections.markFor(start, limit)
                val layout = if (mark == null) layout(text, start, limit, paint, width, lineSpacing) else {
                    val window = text.subSequence(start, limit).withParagraphMark(mark)
                    layout(window, 0, window.length, paint, width, lineSpacing)
                }
                val sourceBase = if (mark == null) 0 else start - 1
                var line = 0
                while (line < layout.lineCount && start < limit) {
                    val top = layout.getLineTop(line)
                    var after = line + 1
                    while (after < layout.lineCount && layout.getLineBottom(after) - top <= height) after++
                    // The last line of a window can be incomplete. Lay it out with its following text.
                    if (after == layout.lineCount && limit < text.length) break
                    var end = if (after == layout.lineCount) limit else sourceBase + layout.getLineStart(after)
                    // Keep a detected TXT heading with its opening lines. A leaf starting
                    // with the heading must still make progress on very small screens.
                    if (end < text.length && headingOffsets.isNotEmpty()) {
                        val found = headingOffsets.binarySearch(end - 1)
                        val heading = headingOffsets.getOrNull(if (found >= 0) found else -found - 2)
                        if (heading != null && heading > start) {
                            val titleLine = layout.getLineForOffset(heading - sourceBase)
                            var body = heading
                            while (body < end && text[body] != '\n' && text[body] != '\r') body++
                            while (body < end && text[body].isWhitespace()) body++
                            if (titleLine > line && (body == end ||
                                    (layout.getLineForOffset(body - sourceBase) == after - 1 && text[end - 1] != '\n'))) {
                                after = titleLine
                                end = sourceBase + layout.getLineStart(after)
                            }
                        }
                    }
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
