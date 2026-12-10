package com.matthewdailytools.seareader

import android.text.Html
import android.text.Spannable
import android.text.Spanned

internal enum class EpubParagraphDirection { AUTO, LTR, RTL }

internal data class EpubParagraphDirectionSpan(val start: Int, val end: Int, val rightToLeft: Boolean)

/** Map the book's block direction to the offsets emitted by Android's HTML parser. */
internal class EpubParagraphMarkup(private val styles: EpubWritingStyles) {
    private data class Scope(val element: EpubWritingStyles.Element, val direction: EpubParagraphDirection)
    private data class Mark(val index: Int, val direction: EpubParagraphDirection)

    private val scopes = mutableListOf<Scope>()
    private var markIndex = 0
    private var emittedDirection = EpubParagraphDirection.AUTO

    private val tagHandler = Html.TagHandler { opening, tag, output, _ ->
        val direction = if (opening) markerDirections[tag] else null
        if (direction != null) output.setSpan(Mark(markIndex++, direction), output.length, output.length, Spanned.SPAN_MARK_MARK)
    }

    fun attach(markup: String, canonical: Spannable) {
        val marked = Html.fromHtml(markText(markup), Html.FROM_HTML_MODE_COMPACT, null, tagHandler)
        // Keep the original parser's whitespace, link ranges, and canonical UTF-16 positions.
        if (!marked.toString().contentEquals(canonical)) return
        for (mark in marked.getSpans(0, marked.length, Mark::class.java)) {
            val offset = marked.getSpanStart(mark)
            canonical.setSpan(mark, offset, offset, Spanned.SPAN_MARK_MARK)
        }
    }

    private fun markText(markup: String): String = buildString {
        var cursor = 0
        for (tag in markupTag.findAll(markup)) {
            appendMarkedText(markup, cursor, tag.range.first)
            cursor = tag.range.last + 1
            append(tag.value)
            val name = tag.groupValues[2].lowercase()
            if (name.isEmpty()) continue
            if (tag.groupValues[1] == "/") {
                val close = scopes.indexOfLast { it.element.tag == name }
                if (close >= 0) scopes.subList(close, scopes.size).clear()
            } else if (name !in voidTags && !tag.value.endsWith("/>")) {
                if (scopes.size == 256) return markup
                val element = EpubWritingStyles.Element(name, markupAttributes(tag.groupValues[3]))
                val inherited = scopes.lastOrNull()?.direction ?: EpubParagraphDirection.AUTO
                val direction = if (name in containers) {
                    styles.paragraphDirection(element, scopes.map { it.element }, inherited)
                } else inherited
                scopes.add(Scope(element, direction))
            }
        }
        appendMarkedText(markup, cursor, markup.length)
    }

    private fun StringBuilder.appendMarkedText(markup: String, start: Int, end: Int) {
        if (start == end) return
        val direction = scopes.lastOrNull()?.direction ?: EpubParagraphDirection.AUTO
        if (direction != emittedDirection && (start until end).any { !markup[it].isWhitespace() }) {
            val tag = markerNames.getValue(direction)
            append('<').append(tag).append("></").append(tag).append('>')
            emittedDirection = direction
        }
        append(markup, start, end)
    }

    fun spans(text: Spanned, leading: Int, plain: String): List<EpubParagraphDirectionSpan> {
        val marks = text.getSpans(0, text.length, Mark::class.java)
            .sortedWith(compareBy({ text.getSpanStart(it) }, Mark::index))
        if (marks.isEmpty()) return emptyList()
        return buildList {
            var index = 0
            var start = 0
            var direction = EpubParagraphDirection.AUTO
            while (start < plain.length) {
                val end = plain.indexOf('\n', start).let { if (it < 0) plain.length else it }
                var first = start
                while (first < end && plain[first].isWhitespace()) first++
                while (index < marks.size && text.getSpanStart(marks[index]) <= leading + first) {
                    direction = marks[index++].direction
                }
                if (first < end && direction != EpubParagraphDirection.AUTO) {
                    add(EpubParagraphDirectionSpan(start, end, direction == EpubParagraphDirection.RTL))
                }
                start = end + 1
            }
        }
    }

    companion object {
        private val markerNames = EpubParagraphDirection.entries.associateWith { "seareader-paragraph-${it.name.lowercase()}" }
        private val markerDirections = markerNames.entries.associate { (direction, tag) -> tag to direction }
        private val markupTag = Regex("""<!--[\s\S]*?-->|<(/?)([A-Za-z][\w:.-]*)([^>"']*(?:"[^"]*"[^>"']*|'[^']*'[^>"']*)*)>""")
        private val attribute = Regex("""\s+([\w:.-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))""")
        private val declaredDirection = Regex("""\sdir\s*=|\bdirection\s*:""", RegexOption.IGNORE_CASE)
        private val voidTags = setOf("area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr")
        private val containers = setOf("html", "body", "address", "article", "aside", "blockquote", "caption", "dd", "div", "dl",
            "dt", "figcaption", "figure", "footer", "header", "h1", "h2", "h3", "h4", "h5", "h6", "li", "main", "nav", "ol", "p",
            "pre", "section", "table", "tbody", "td", "tfoot", "th", "thead", "tr", "ul")

        private fun markupAttributes(markup: String): Map<String, String> = attribute.findAll(markup).associate { match ->
            match.groupValues[1].lowercase() to epubMarkupText((match.groups[2] ?: match.groups[3] ?: match.groups[4])!!.value)
        }

        fun create(body: String, styles: EpubWritingStyles, writing: EpubWriting): EpubParagraphMarkup? =
            if (writing == EpubWriting.HORIZONTAL && (declaredDirection.containsMatchIn(body) || styles.hasParagraphDirection)) {
                EpubParagraphMarkup(styles)
            } else null
    }
}
