package com.matthewdailytools.seareader

import android.text.Spannable
import android.text.SpannableString
import android.text.style.StyleSpan

/** Screen-only coordinates over EPUB's canonical pages and their local UTF-16 offsets. */
internal class EpubScreenSource(private val publication: Epub) : CharSequence {
    data class Figure(val start: Int, val end: Int, val resource: String, val description: String)
    data class Link(val start: Int, val end: Int, val target: EpubInlineLink)

    private val offsets = IntArray(publication.pageCount + 1).apply {
        for (page in 0 until publication.pageCount) this[page + 1] = this[page] + publication.text(page).length.coerceAtLeast(1)
    }
    override val length: Int get() = offsets.last()
    val hasAuthoredParagraphDirections get() = publication.hasAuthoredParagraphDirections
    val chapters = buildList {
        var start = 0
        for (page in 1 until publication.pageCount) if (!publication.continuesChapter(page)) {
            add(start until offsets[page])
            start = offsets[page]
        }
        add(start until length)
    }

    fun base(page: Int): Int? = offsets.getOrNull(page)?.takeIf { page < publication.pageCount }

    fun offset(page: Int, local: Int?): Int? = base(page)?.plus(
        (local ?: 0).coerceIn(0, (publication.text(page).length - 1).coerceAtLeast(0))
    )

    fun position(offset: Int): Pair<Int, Int>? {
        if (offset !in 0 until length) return null
        val exact = offsets.binarySearch(offset)
        val page = if (exact >= 0) exact else -exact - 2
        return page to (offset - offsets[page])
    }

    fun writingAt(offset: Int): EpubWriting = publication.writing(checkNotNull(position(offset)).first)

    fun authoredParagraphDirection(offset: Int): Boolean? {
        val (page, local) = position(offset) ?: return null
        val spans = publication.paragraphDirections(page)
        val index = spans.binarySearch { it.start.compareTo(local) }
        return spans.getOrNull(if (index >= 0) index else -index - 2)?.takeIf { local < it.end }?.rightToLeft
    }

    fun chapterAt(offset: Int): IntRange {
        val index = chapters.binarySearch { it.first.compareTo(offset) }
        return chapters[if (index >= 0) index else -index - 2]
    }

    private fun pages(start: Int, end: Int): IntRange {
        val first = position(start)?.first ?: return IntRange.EMPTY
        val last = position(end - 1)?.first ?: return IntRange.EMPTY
        return first..last
    }

    override fun get(index: Int): Char {
        val (page, local) = checkNotNull(position(index))
        return publication.text(page).getOrNull(local) ?: '\u200B'
    }

    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = slice(startIndex, endIndex)

    fun slice(start: Int, end: Int): String = buildString(end - start) {
        for (page in pages(start, end)) {
            val body = publication.text(page).ifEmpty { "\u200B" }
            append(body, maxOf(0, start - offsets[page]), minOf(body.length, end - offsets[page]))
        }
    }

    fun styled(start: Int, end: Int): SpannableString = SpannableString(slice(start, end)).apply {
        for (page in pages(start, end)) for (span in publication.emphasis(page)) {
            val low = maxOf(start, offsets[page] + span.start)
            val high = minOf(end, offsets[page] + span.end)
            if (low < high) setSpan(StyleSpan(span.style), low - start, high - start, Spannable.SPAN_EXCLUSIVE_EXCLUSIVE)
        }
    }

    fun languages(start: Int, end: Int): List<EpubLanguageSpan> = buildList {
        for (page in pages(start, end)) for (span in publication.languages(page)) {
            val base = offsets[page]
            val local = span.copy(start = base + span.start, end = base + span.end).relativeTo(start, end) ?: continue
            val previous = lastOrNull()
            if (previous?.end == local.start && previous.locale == local.locale) {
                this[lastIndex] = previous.copy(end = local.end)
            } else add(local)
        }
    }

    fun figures(start: Int, end: Int): List<Figure> = buildList {
        for (page in pages(start, end)) for (figure in publication.illustrations(page)) {
            val offset = offsets[page] + figure.offset
            if (offset in start until end) add(Figure(offset, offset + figure.textLength, figure.resource, figure.description))
        }
    }

    fun links(start: Int, end: Int): List<Link> = buildList {
        for (page in pages(start, end)) for (link in publication.links(page)) {
            val low = maxOf(start, offsets[page] + link.start)
            val high = minOf(end, offsets[page] + link.end)
            if (low < high) add(Link(low, high, link))
        }
    }

    fun verticalSpans(start: Int, end: Int): List<EpubVerticalSpan> = buildList {
        for (page in pages(start, end)) for (span in publication.verticalSpans(page)) {
            val low = maxOf(start, offsets[page] + span.start)
            val high = minOf(end, offsets[page] + span.end)
            if (low < high) add(span.copy(start = low - start, end = high - start))
        }
    }

    fun localMarks(start: Int, end: Int, marks: (Int) -> List<TextHighlight>): List<TextHighlight> = buildList {
        for (page in pages(start, end)) for (mark in marks(page)) {
            val text = publication.text(page)
            if (!mark.matches(text)) continue
            val low = maxOf(start, offsets[page] + mark.start)
            val high = minOf(end, offsets[page] + mark.end)
            if (low < high) add(mark.copy(start = low - start, end = high - start,
                quote = text.substring(low - offsets[page], high - offsets[page])))
        }
    }

    fun highlights(start: Int, end: Int): List<TextHighlight> = buildList {
        for (page in pages(start, end)) {
            val body = publication.text(page)
            val low = maxOf(0, start - offsets[page])
            val high = minOf(body.length, end - offsets[page])
            if (low < high) add(TextHighlight(page, low, high, body.substring(low, high)))
        }
    }
}
