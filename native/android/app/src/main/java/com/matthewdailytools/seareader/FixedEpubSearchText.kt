package com.matthewdailytools.seareader

import org.xmlpull.v1.XmlPullParser
import java.util.Locale

/** The fixed-page index and the renderer use the same UTF-16 text projection. */
internal object FixedEpubSearchText {
    private const val MAX_TEXT = 524_288
    private const val MAX_DEPTH = 128
    private const val MAX_ELEMENTS = 32_768
    private val whitespace = Regex("[\\t\\n\\u000B\\f\\r \\u00A0]+")
    private val excluded = ("head script style template noscript title desc metadata defs symbol pattern mask clippath").split(' ').toSet()
    private val blocks = ("address article aside blockquote br caption dd div dl dt figcaption figure footer h1 h2 h3 h4 h5 h6 " +
        "header hr li main nav ol p pre section table tbody td text tfoot th thead tr ul").split(' ').toSet()

    fun normalize(text: String): String = text.replace(whitespace, " ").trim(' ')

    fun read(parser: XmlPullParser): String? {
        val source = StringBuilder()
        var skipped = -1
        var elements = 0
        while (parser.next() != XmlPullParser.END_DOCUMENT) {
            if (parser.depth > MAX_DEPTH) return null
            when (parser.eventType) {
                XmlPullParser.START_TAG -> {
                    if (++elements > MAX_ELEMENTS) return null
                    if (skipped >= 0) continue
                    val name = parser.name.lowercase(Locale.ROOT)
                    if (name in excluded || parser.getAttributeValue(null, "hidden") != null) skipped = parser.depth
                    else if (name in blocks) source.append(' ')
                }
                XmlPullParser.END_TAG -> {
                    if (skipped == parser.depth) skipped = -1
                    else if (skipped < 0 && parser.name.lowercase(Locale.ROOT) in blocks) source.append(' ')
                }
                XmlPullParser.TEXT -> if (skipped < 0) source.append(parser.text)
            }
            if (source.length > MAX_TEXT) return null
        }
        return normalize(source.toString())
    }

    fun geometryScript(start: Int, end: Int, length: Int, hash: Int): String = """
        const excluded = new Set('${excluded.joinToString(" ")}'.split(' '));
        const blocks = new Set('${blocks.joinToString(" ")}'.split(' '));
        const whitespace = /[\t\n\v\f\r \u00a0]/;
        const spans = [];
        let size = 0, checksum = 0, sourceSize = 0, elements = 0, space = false;
        function emit(code) {
            checksum = (Math.imul(checksum, 31) + code) | 0;
            size++;
        }
        function append(value, node) {
            sourceSize += value.length;
            if (sourceSize > $MAX_TEXT) throw new Error();
            let first = -1, last = -1;
            for (let index = 0; index < value.length; index++) {
                if (whitespace.test(value[index])) {
                    space = size > 0;
                    continue;
                }
                if (space) emit(32);
                space = false;
                if (node && size >= $start && size < $end) {
                    if (first < 0) first = index;
                    last = index + 1;
                }
                emit(value.charCodeAt(index));
            }
            if (first >= 0) spans.push([node, first, last]);
        }
        function scan(node, depth) {
            if (depth > $MAX_DEPTH) throw new Error();
            if (node.nodeType === Node.TEXT_NODE || node.nodeType === Node.CDATA_SECTION_NODE) {
                append(node.data, node);
                return;
            }
            if (node.nodeType !== Node.ELEMENT_NODE) return;
            if (++elements > $MAX_ELEMENTS) throw new Error();
            const tag = node.localName.toLowerCase();
            if (excluded.has(tag) || node.hasAttribute('hidden')) return;
            const block = blocks.has(tag);
            if (block) append(' ', null);
            for (let child = node.firstChild; child; child = child.nextSibling) scan(child, depth + 1);
            if (block) append(' ', null);
        }
        try { scan(root, 1); } catch (error) { return null; }
        // Do not use an occurrence ordinal when XML and browser text differ.
        if (size !== $length || checksum !== $hash) return null;
        const range = document.createRange();
        const rectangles = [];
        for (const [node, first, last] of spans) {
            if (getComputedStyle(node.parentElement).visibility !== 'visible') continue;
            range.setStart(node, first);
            range.setEnd(node, last);
            for (const rect of range.getClientRects()) {
                const left = Math.max(0, rect.left + scrollX), top = Math.max(0, rect.top + scrollY);
                const right = Math.min(width, rect.right + scrollX), bottom = Math.min(height, rect.bottom + scrollY);
                if (right <= left || bottom <= top) continue;
                rectangles.push([left / width, top / height, right / width, bottom / height]);
                if (rectangles.length > ${ReadingExchange.FIXED_PAGE_RECT_LIMIT}) return null;
            }
        }
        return rectangles;
    """.trimIndent()
}
