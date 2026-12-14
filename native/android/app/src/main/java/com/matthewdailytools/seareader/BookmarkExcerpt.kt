package com.matthewdailytools.seareader

import android.icu.text.BreakIterator
import java.util.Locale

private const val BOOKMARK_PREVIEW_LIMIT = 72
private const val BOOKMARK_SCAN_LIMIT = 256

/** The displayed excerpt is derived from the open book, never saved in a bookmark or note. */
internal fun NativeDocument.bookmarkExcerpt(mark: PageMark): String? {
    if (!mark.bookmarked) return null
    plainTextSource?.let { source ->
        val offset = mark.sourceOffset ?: sourceOffset(mark.page) ?: return null
        return bookmarkLine(source, offset)
    }
    if (this !is Epub || mark.page !in 0 until pageCount || !isReflowable(mark.page)) return null
    val body = text(mark.page)
    val offset = mark.sourceOffset ?: 0
    if (offset !in 0..body.length) return null
    // EPUB offsets are local to a source block. Only look ahead within this chapter.
    val extra = BOOKMARK_SCAN_LIMIT + 1 - (body.length - offset)
    val source = if (extra > 0) textSearchWindow(mark.page, extra).text else body
    return bookmarkLine(source, offset)
}

private fun bookmarkLine(source: String, offset: Int): String? {
    if (offset !in source.indices) return null
    // Keep a small amount of context for imported offsets inside a composed character.
    val base = maxOf(0, offset - 32)
    val window = source.substring(base, offset + minOf(BOOKMARK_SCAN_LIMIT + 1, source.length - offset))
    val characters = BreakIterator.getCharacterInstance(Locale.ROOT).apply { setText(window) }
    var index = offset - base
    if (index > 0 && window[index].isLowSurrogate() && window[index - 1].isHighSurrogate()) index--
    if (!characters.isBoundary(index)) index = characters.preceding(index)
    val end = minOf(window.length, index + BOOKMARK_SCAN_LIMIT)
    var clipped = end < window.length
    val preview = StringBuilder(BOOKMARK_PREVIEW_LIMIT)
    var space = false
    while (index < end) {
        val start = index
        index = characters.next()
        if (index == BreakIterator.DONE || index > end) break
        val point = window.codePointAt(start)
        when (point) {
            0x0a, 0x0d, 0x85, 0x2028, 0x2029 -> {
                if (preview.isNotEmpty()) return preview.toString()
                continue
            }
            // Don't let direction overrides in the source reorder the surrounding bookmark label.
            in 0x202a..0x202e, in 0x2066..0x2069, in 0xd800..0xdfff, 0xfeff -> continue
        }
        if (Character.isWhitespace(point) || Character.isSpaceChar(point) || Character.isISOControl(point)) {
            space = preview.isNotEmpty()
            continue
        }
        val needed = index - start + if (space) 1 else 0
        if (preview.length + needed > BOOKMARK_PREVIEW_LIMIT) {
            clipped = true
            break
        }
        if (space) preview.append(' ')
        preview.append(window, start, index)
        space = false
    }
    if (preview.isEmpty()) return null
    if (clipped) preview.append('…')
    return preview.toString()
}
