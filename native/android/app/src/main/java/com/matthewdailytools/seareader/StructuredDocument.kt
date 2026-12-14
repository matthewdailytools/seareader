package com.matthewdailytools.seareader

import android.graphics.Bitmap
import android.text.Html
import android.text.Spannable
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ImageSpan
import android.text.style.StyleSpan
import android.util.Base64
import android.util.Xml
import org.xmlpull.v1.XmlPullParser
import java.io.File
import java.util.zip.ZipFile
import java.util.zip.ZipEntry

internal class StructuredDocument private constructor(
    format: String,
    override val title: String?,
    override val author: String,
    private val pages: List<Page>,
    private val indexedContents: List<ContentsEntry>,
    private val imageResources: Map<String, ByteArray>
) : NativeDocument(format) {
    private data class Page(val heading: String, val body: String, val figures: List<Illustration>,
                            val emphasis: List<Emphasis> = emptyList())

    override val pageCount = pages.size
    override fun text(page: Int) = pages[page].body
    override fun emphasis(page: Int) = pages[page].emphasis
    override fun pageTitle(page: Int) = pages[page].heading
    override fun contents() = indexedContents.ifEmpty { super.contents() }
    override fun illustrations(page: Int) = pages[page].figures.filter { it.resource in imageResources }
    override fun illustrationBitmap(resource: String): Bitmap? =
        imageResources[resource]?.let { decodeCoverThumbnail(it, maximumPixels = 900) }

    private class TextSections {
        private val pages = mutableListOf<Page>()
        private var heading = ""
        private val pending = mutableListOf<Pair<String, Int>>()
        private val contents = mutableListOf<ContentsEntry>()
        private val text = SpannableStringBuilder()
        private val images = mutableListOf<Illustration>()
        private var total = 0

        fun add(value: CharSequence, isHeading: Boolean = false, figures: List<Illustration> = emptyList()) {
            if (value.isBlank()) {
                figures.forEach(::image)
                return
            }
            total += value.length + 2
            require(total <= DOCUMENT_LIMIT) { "正文超过读取上限" }
            if (isHeading) {
                flush()
                heading = value.trim().toString()
            }
            if (text.isNotEmpty()) text.append("\n\n")
            val trimStart = value.indexOfFirst { !it.isWhitespace() }
            val trimmed = value.trim()
            figures.forEach { images.add(it.copy(offset = text.length + (it.offset - trimStart).coerceIn(0, trimmed.length))) }
            val start = text.length
            text.append(trimmed.toString())
            if (value is Spanned) {
                for (span in value.getSpans(trimStart, trimStart + trimmed.length, StyleSpan::class.java)) {
                    val from = (value.getSpanStart(span) - trimStart).coerceIn(0, trimmed.length)
                    val to = (value.getSpanEnd(span) - trimStart).coerceIn(0, trimmed.length)
                    if (from < to) text.setSpan(StyleSpan(span.style), start + from, start + to, Spannable.SPAN_EXCLUSIVE_EXCLUSIVE)
                }
            }
        }

        fun image(figure: Illustration) { images.add(figure.copy(offset = text.length)) }

        fun beginPart() = flush()

        fun beginNavigation(label: String, depth: Int) {
            flush()
            if (pending.isEmpty()) heading = label
            pending.add(label to depth)
        }

        private fun flush() {
            if (text.isEmpty()) return
            pending.forEach { (title, depth) -> contents.add(ContentsEntry(pages.size, title, depth)) }
            pending.clear()
            var start = 0
            var image = 0
            paginateText(text.toString()).forEachIndexed { index, body ->
                val end = start + body.length
                val figures = buildList {
                    while (image < images.size) {
                        val next = images[image]
                        if (next.offset >= end && end < text.length) break
                        add(next.copy(offset = next.offset - start))
                        image++
                    }
                }
                val emphasis = text.getSpans(start, end, StyleSpan::class.java).mapNotNull { span ->
                    val from = maxOf(start, text.getSpanStart(span))
                    val to = minOf(end, text.getSpanEnd(span))
                    if (from < to) Emphasis(from - start, to - start, span.style) else null
                }
                pages.add(Page(if (index == 0) heading else "", body, figures, emphasis))
                start = end
            }
            images.clear()
            text.clear()
            heading = ""
        }

        fun finish(format: String, title: String?, author: String, resources: Map<String, ByteArray> = emptyMap()): NativeDocument {
            flush()
            val trailing = images.filter { it.resource in resources }
            if (trailing.isNotEmpty()) {
                if (pages.isEmpty()) pages.add(Page(heading, "", trailing))
                else {
                    val last = pages.last()
                    pages[pages.lastIndex] = last.copy(figures = last.figures + trailing.map { it.copy(offset = last.body.length) })
                }
            }
            require(pages.isNotEmpty()) { "$format 没有可阅读的正文" }
            return StructuredDocument(format, title, author, pages.toList(), contents.toList(), resources)
        }
    }

    companion object {
        private const val DOCUMENT_LIMIT = 32 * 1024 * 1024
        private const val METADATA_LIMIT = 256 * 1024
        private const val DOCX = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
        private const val DOCX_STRICT = "http://purl.oclc.org/ooxml/wordprocessingml/main"
        private const val ODT = "urn:oasis:names:tc:opendocument:xmlns:text:1.0"
        private const val ODT_OFFICE = "urn:oasis:names:tc:opendocument:xmlns:office:1.0"
        private const val ODT_DRAW = "urn:oasis:names:tc:opendocument:xmlns:drawing:1.0"
        private const val ODT_META = "urn:oasis:names:tc:opendocument:xmlns:meta:1.0"
        private const val DC = "http://purl.org/dc/elements/1.1/"
        private val fictionRoot = Regex("(?is)^\\s*(?:<\\?xml[^>]*>\\s*)?(?:<!--.*?-->\\s*)*<(?:[\\w.-]+:)?FictionBook\\b")
        private val htmlRoot = Regex("(?is)^\\s*(?:<\\?xml[^>]*>\\s*)?(?:<!--.*?-->\\s*)*<(?:!doctype\\s+html\\b|html\\b|head\\b|body\\b)")
        private val hiddenHtml = Regex("(?is)<(head|script|style)\\b[^>]*>.*?</\\1\\s*>")
        private val htmlHeading = Regex("(?is)<(h[1-6])\\b[^>]*>(.*?)</\\1\\s*>")
        private val htmlTitle = Regex("(?is)<title\\b[^>]*>(.*?)</title\\s*>")

        fun openArchive(zip: ZipFile, keepVerticalRunsTogether: Boolean = false): NativeDocument? {
            if (zip.getEntry("META-INF/container.xml") != null) return Epub.load(zip, keepVerticalRunsTogether)
            if (zip.getEntry("word/document.xml") != null && zip.getEntry("[Content_Types].xml") != null) {
                return openOffice(zip, "DOCX", "word/document.xml", "docProps/core.xml")
            }
            if (zip.getEntry("content.xml") != null && (zip.getEntry("mimetype")?.size ?: -1) in 1L..256L) {
                val type = zip.readEntry("mimetype", 256).toString(Charsets.UTF_8).trim()
                if (type == "application/vnd.oasis.opendocument.text") {
                    return openOffice(zip, "ODT", "content.xml", "meta.xml")
                }
            }
            val entry = fictionBookEntry(zip) ?: return null
            return requireNotNull(openFictionBook(zip.readEntry(entry.name, DOCUMENT_LIMIT))) { "无效 FB2 压缩书" }
        }

        private fun fictionBookEntry(zip: ZipFile): ZipEntry? =
            zip.entries().asSequence().filter { !it.isDirectory && it.name.endsWith(".fb2", true) }.take(2).toList().singleOrNull()

        fun fictionBookCover(file: File): Bitmap? {
            if (file.length() !in 1..(64L * 1024 * 1024)) return null
            val compressed = file.inputStream().use { it.read() == 0x50 && it.read() == 0x4b }
            val bytes = if (compressed) ZipFile(file).use { zip ->
                val entry = fictionBookEntry(zip) ?: return null
                zip.readEntry(entry.name, DOCUMENT_LIMIT)
            } else file.readBytes()
            val parser = xml(bytes)
            var description = false
            var titleInfo = false
            var coverpage = false
            var target: String? = null
            while (parser.next() != XmlPullParser.END_DOCUMENT) {
                if (parser.eventType != XmlPullParser.START_TAG) continue
                when (parser.depth) {
                    2 -> {
                        if (parser.name == "binary" && target != null && parser.getAttributeValue(null, "id") == target) {
                            val encoded = parser.nextText()
                            if (encoded.length > 8 * 1024 * 1024) return null
                            return decodeCoverThumbnail(Base64.decode(encoded, Base64.DEFAULT))
                        }
                        description = parser.name == "description"
                        titleInfo = false
                        coverpage = false
                    }
                    3 -> {
                        titleInfo = description && parser.name == "title-info"
                        coverpage = false
                    }
                    4 -> coverpage = titleInfo && parser.name == "coverpage"
                    5 -> if (coverpage && target == null && parser.name == "image") {
                        target = fictionImageReference(parser)
                    }
                }
            }
            return null
        }

        fun openHtml(markup: String, format: String = "HTML", bookTitle: String? = null, author: String = ""): NativeDocument? {
            if (!htmlRoot.containsMatchIn(markup)) return null
            val title = bookTitle ?: htmlTitle.find(markup)?.groupValues?.get(1)?.let(::htmlText)?.takeIf { it.isNotBlank() }
            val sections = TextSections()
            appendHtml(sections, markup)
            return sections.finish(format, title, author)
        }

        fun openIndexedMobi(markup: String, title: String?, author: String,
                            entries: List<KindleIndex.Navigation>, resources: Map<String, ByteArray>,
                            image: (Int) -> String?): NativeDocument? {
            if (!htmlRoot.containsMatchIn(markup)) return null
            val sections = TextSections()
            val styles = kindleEmphasisStyles(markup, kindleStylesheets(markup) { null })
            val indexedMarkup = markup.takeIf { entries.isNotEmpty() }
            val add = kindleHtmlAppender(sections, image, styles, indexedMarkup)
            if (entries.isEmpty()) appendHtml(sections, markup, add, preserveHeadingMarkup = styles != null)
            else appendIndexedHtml(sections, markup, entries, add)
            return sections.finish("MOBI", title, author, resources)
        }

        private fun appendIndexedHtml(sections: TextSections, markup: String, entries: List<KindleIndex.Navigation>,
                                      add: (String, Boolean) -> Unit) {
            val bodyStart = Regex("(?is)<body\\b[^>]*>").find(markup)?.range?.last?.plus(1) ?: 0
            val bodyEnd = Regex("(?is)</body\\s*>").find(markup, bodyStart)?.range?.first ?: markup.length
            val hidden = hiddenHtml.findAll(markup).map { it.range }.toList()
            var cursor = bodyStart
            for (entry in entries.sortedBy { it.position }) {
                val label = htmlText(entry.title)
                if (label.isBlank()) continue
                var position = entry.position.coerceIn(bodyStart, bodyEnd)
                val tag = markup.lastIndexOf('<', position)
                val close = markup.lastIndexOf('>', position - 1)
                if (tag > close) position = tag.coerceAtLeast(bodyStart)
                hidden.firstOrNull { position in it }?.let { position = it.first.coerceAtLeast(bodyStart) }
                position = position.coerceAtLeast(cursor)
                add(hiddenHtml.replace(markup.substring(cursor, position), ""), false)
                sections.beginNavigation(label, entry.depth)
                cursor = position
            }
            add(hiddenHtml.replace(markup.substring(cursor, bodyEnd), ""), false)
        }

        fun openKf8(parts: Sequence<Kf8Text.Part>, title: String?, author: String,
                    resources: Map<String, ByteArray>, image: (Int) -> String?): NativeDocument {
            val sections = TextSections()
            parts.forEach { part ->
                require(htmlRoot.containsMatchIn(part.markup)) { "KF8 章节缺少有效正文" }
                sections.beginPart()
                val styles = kindleEmphasisStyles(part.markup, part.stylesheets)
                val indexedMarkup = part.markup.takeIf { part.navigation.isNotEmpty() }
                val add = kindleHtmlAppender(sections, image, styles, indexedMarkup)
                if (part.navigation.isEmpty()) appendHtml(sections, part.markup, add, preserveHeadingMarkup = styles != null)
                else appendIndexedHtml(sections, part.markup, part.navigation, add)
            }
            return sections.finish("AZW3", title, author, resources)
        }

        private fun appendHtml(sections: TextSections, markup: String,
                               add: (String, Boolean) -> Unit = { fragment, heading ->
                                   sections.add(htmlText(fragment), isHeading = heading)
                               },
                               preserveHeadingMarkup: Boolean = false) {
            val body = hiddenHtml.replace(markup, "")
            var end = 0
            for (heading in htmlHeading.findAll(body)) {
                add(body.substring(end, heading.range.first), false)
                add(if (preserveHeadingMarkup) heading.value else heading.groupValues[2], true)
                end = heading.range.last + 1
            }
            add(body.substring(end), false)
        }

        private val imageTag = Regex("""(?is)<(?:img|image)\b(?:"[^"]*"|'[^']*'|[^'">])*>""")
        private val imageAttribute = Regex("""(?i)\s(recindex|src|href|xlink:href|alt|aria-label)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))""")

        private fun kindleHtmlAppender(sections: TextSections, image: (Int) -> String?,
                                       styles: EpubWritingStyles? = null,
                                       indexedMarkup: String? = null): (String, Boolean) -> Unit {
            val emphasis = styles?.let(::AuthoredEmphasisMarkup)
            if (indexedMarkup != null) emphasis?.seedDocument(indexedMarkup)
            return { markup, heading ->
                val descriptions = mutableListOf<Pair<String, String>>()
                val rewritten = imageTag.replace(markup) { tag ->
                    val attributes = imageAttribute.findAll(tag.value).associate { attr ->
                        attr.groupValues[1].lowercase() to attr.groupValues.drop(2).firstOrNull { it.isNotEmpty() }.orEmpty()
                    }
                    val embedded = (attributes["src"] ?: attributes["href"] ?: attributes["xlink:href"])?.lowercase()?.takeIf { it.startsWith("kindle:embed:") }
                        ?.removePrefix("kindle:embed:")?.substringBefore('?')?.toIntOrNull(32)
                    val number = attributes["recindex"]?.toIntOrNull() ?: embedded
                    val resource = number?.let(image)
                    if (resource == null) tag.value else {
                        val slot = descriptions.size
                        val description = (attributes["alt"] ?: attributes["aria-label"])?.let(::htmlText).orEmpty()
                        descriptions.add(resource to description.ifBlank { "插图" })
                        "<img src=\"seareader-image-$slot\">"
                    }
                }
                val styled = emphasis?.rewrite(rewritten) ?: rewritten
                // The native reader supplies heading typography; keep only the authored inline styles.
                val source = if (heading && emphasis != null) htmlHeading.replace(styled) { it.groupValues[2] } else styled
                val parsed = Html.fromHtml(source, Html.FROM_HTML_MODE_COMPACT)
                val figures = parsed.getSpans(0, parsed.length, ImageSpan::class.java).mapNotNull { span ->
                    val source = span.source?.takeIf { it.startsWith("seareader-image-") } ?: return@mapNotNull null
                    val slot = source.removePrefix("seareader-image-").toIntOrNull() ?: return@mapNotNull null
                    val (resource, description) = descriptions.getOrNull(slot) ?: return@mapNotNull null
                    Illustration(parsed.getSpanStart(span), resource, description, textLength = 1)
                }.sortedBy { it.offset }
                sections.add(parsed, isHeading = heading, figures = figures)
            }
        }

        private fun htmlText(markup: String) = Html.fromHtml(markup, Html.FROM_HTML_MODE_COMPACT).toString().trim()

        fun isFictionBookPrefix(prefix: ByteArray) = fictionRoot.containsMatchIn(markupPrefix(prefix))

        fun isHtmlPrefix(prefix: ByteArray) = htmlRoot.containsMatchIn(markupPrefix(prefix))

        private fun markupPrefix(prefix: ByteArray): String {
            // The parser detects the document's XML encoding; this probe only identifies the root.
            val charset = when {
                prefix.getOrNull(0) == 0xFF.toByte() && prefix.getOrNull(1) == 0xFE.toByte() -> Charsets.UTF_16LE
                prefix.getOrNull(0) == 0xFE.toByte() && prefix.getOrNull(1) == 0xFF.toByte() -> Charsets.UTF_16BE
                else -> Charsets.UTF_8
            }
            return prefix.toString(charset).removePrefix("\uFEFF")
        }

        fun openFictionBook(bytes: ByteArray): NativeDocument? {
            if (!isFictionBookPrefix(bytes.copyOf(minOf(bytes.size, 4096)))) return null
            val parser = xml(bytes)
            val sections = TextSections()
            var title: String? = null
            var author = ""
            var bodyDepth = 0
            var headingDepth = 0
            var mainMetadata = 0
            val names = mutableListOf<String>()
            val references = mutableSetOf<String>()
            val resources = mutableMapOf<String, ByteArray>()
            var remaining = 24 * 1024 * 1024
            fun figure(at: Int): Illustration? {
                val id = fictionImageReference(parser) ?: return null
                references.add(id)
                return Illustration(at, id, parser.getAttributeValue(null, "alt")?.takeIf { it.isNotBlank() } ?: "插图")
            }
            while (parser.next() != XmlPullParser.END_DOCUMENT) {
                if (parser.eventType == XmlPullParser.START_TAG) {
                    when (parser.name) {
                        "title-info" -> mainMetadata = parser.depth
                        "book-title" -> if (mainMetadata > 0 && title == null) title = readText(parser)
                        "first-name", "middle-name", "last-name", "nickname" -> if (mainMetadata > 0 && author.isEmpty()) {
                            names.add(readText(parser))
                        }
                        "body" -> if (bodyDepth == 0 && parser.getAttributeValue(null, "name") != "notes") bodyDepth = parser.depth
                        "title" -> if (bodyDepth > 0) headingDepth = parser.depth
                        "image" -> if (bodyDepth > 0) figure(0)?.let(sections::image)
                        "p", "v", "subtitle" -> if (bodyDepth > 0) {
                            val heading = headingDepth > 0 || parser.name == "subtitle"
                            val figures = mutableListOf<Illustration>()
                            val text = readText(parser, onImage = { at -> figure(at)?.let(figures::add) })
                            sections.add(text, heading, figures)
                        }
                        "binary" -> if (parser.depth == 2) {
                            val id = parser.getAttributeValue(null, "id")
                            val type = parser.getAttributeValue(null, "content-type")?.lowercase()
                            if (id != null && id in references && id !in resources &&
                                type in setOf("image/png", "image/jpeg", "image/gif", "image/webp")) {
                                val encoded = readText(parser)
                                if (encoded.length <= 8 * 1024 * 1024) {
                                    val data = runCatching { Base64.decode(encoded, Base64.DEFAULT) }.getOrNull()
                                    if (data != null && data.isNotEmpty() && data.size <= remaining) {
                                        resources[id] = data
                                        remaining -= data.size
                                    }
                                }
                            }
                        }
                    }
                } else if (parser.eventType == XmlPullParser.END_TAG) {
                    if (parser.depth == bodyDepth) bodyDepth = 0
                    if (parser.depth == headingDepth) headingDepth = 0
                    if (parser.depth == mainMetadata) {
                        author = names.filter { it.isNotBlank() }.joinToString(" ")
                        mainMetadata = 0
                    }
                }
            }
            return sections.finish("FB2", title, author, resources)
        }

        private fun openOffice(zip: ZipFile, format: String, content: String, metadata: String): NativeDocument {
            var title: String? = null
            var author = ""
            var initialAuthor = ""
            if (zip.getEntry(metadata) != null) {
                val parser = xml(zip.readEntry(metadata, METADATA_LIMIT))
                while (parser.next() != XmlPullParser.END_DOCUMENT) {
                    if (parser.eventType != XmlPullParser.START_TAG) continue
                    when (parser.namespace) {
                        DC -> when (parser.name) {
                            "title" -> if (title == null) title = readText(parser)
                            "creator" -> if (author.isEmpty()) author = readText(parser)
                        }
                        ODT_META -> if (format == "ODT" && parser.name == "initial-creator" && initialAuthor.isEmpty()) {
                            initialAuthor = readText(parser)
                        }
                    }
                }
            }
            val sections = TextSections()
            val parser = xml(zip.readEntry(content, DOCUMENT_LIMIT))
            if (format == "DOCX") {
                appendWordDocument(parser, zip, sections)
            } else {
                appendOpenDocument(parser, sections)
            }
            return sections.finish(format, title, author.ifEmpty { initialAuthor })
        }

        private fun appendOpenDocument(parser: XmlPullParser, sections: TextSections) {
            parser.nextTag()
            if (parser.namespace != ODT_OFFICE || parser.name != "document-content") {
                throw DocumentReadFailure(R.string.document_unsupported)
            }
            var inBody = false
            var inText = false
            while (parser.next() != XmlPullParser.END_DOCUMENT) {
                if (parser.namespace == ODT_OFFICE) {
                    if (parser.depth == 2 && parser.name == "body") inBody = parser.eventType == XmlPullParser.START_TAG
                    if (inBody && parser.depth == 3 && parser.name == "text") inText = parser.eventType == XmlPullParser.START_TAG
                }
                if (!inBody || !inText || parser.eventType != XmlPullParser.START_TAG) continue
                if (isHiddenOpenDocumentElement(parser)) {
                    skipElement(parser)
                } else if (parser.namespace == ODT && (parser.name == "p" || parser.name == "h")) {
                    val heading = parser.name == "h"
                    sections.add(readText(parser, odt = true), heading)
                }
            }
        }

        private fun isHiddenOpenDocumentElement(parser: XmlPullParser): Boolean =
            parser.namespace == ODT_DRAW ||
                parser.namespace == ODT_OFFICE && parser.name == "annotation" ||
                parser.namespace == ODT && (parser.name == "tracked-changes" || parser.name == "note-body")

        private fun appendWordDocument(parser: XmlPullParser, zip: ZipFile, sections: TextSections) {
            parser.nextTag()
            val namespace = parser.namespace
            if (parser.name != "document" || (namespace != DOCX && namespace != DOCX_STRICT)) {
                throw DocumentReadFailure(R.string.document_unsupported)
            }
            val headings = wordHeadingStyles(zip, namespace)
            var inBody = false
            while (parser.next() != XmlPullParser.END_DOCUMENT) {
                if (parser.namespace != namespace) continue
                if (parser.depth == 2 && parser.name == "body") {
                    inBody = parser.eventType == XmlPullParser.START_TAG
                }
                if (!inBody || parser.eventType != XmlPullParser.START_TAG) continue
                when (parser.name) {
                    "del" -> skipElement(parser)
                    "p" -> {
                        val (text, heading) = wordParagraph(parser, namespace, headings)
                        sections.add(text, heading)
                    }
                }
            }
        }

        private fun wordHeadingStyles(zip: ZipFile, namespace: String): Set<String> {
            val builtIn = setOf("heading1", "heading2", "heading3")
            if (zip.getEntry("word/styles.xml") == null) return builtIn
            val parser = xml(zip.readEntry("word/styles.xml", DOCUMENT_LIMIT))
            val headings = builtIn.toMutableSet()
            while (parser.next() != XmlPullParser.END_DOCUMENT) {
                if (parser.eventType != XmlPullParser.START_TAG || parser.namespace != namespace || parser.name != "style") continue
                val id = parser.getAttributeValue(namespace, "styleId")?.lowercase() ?: continue
                val depth = parser.depth
                var heading = false
                while (parser.next() != XmlPullParser.END_DOCUMENT) {
                    if (parser.eventType == XmlPullParser.END_TAG && parser.depth == depth) break
                    if (parser.eventType != XmlPullParser.START_TAG || parser.namespace != namespace) continue
                    val value = parser.getAttributeValue(namespace, "val")
                    if (parser.name == "name" && value?.lowercase()?.replace(" ", "") in builtIn ||
                        parser.name == "outlineLvl" && value?.toIntOrNull() in 0..2) {
                        heading = true
                    }
                }
                if (heading) headings.add(id)
            }
            return headings
        }

        private fun skipElement(parser: XmlPullParser) {
            val depth = parser.depth
            while (parser.next() != XmlPullParser.END_DOCUMENT) {
                if (parser.eventType == XmlPullParser.END_TAG && parser.depth == depth) return
            }
        }

        private fun wordParagraph(parser: XmlPullParser, namespace: String, headings: Set<String>): Pair<String, Boolean> {
            val depth = parser.depth
            val text = StringBuilder()
            var heading = false
            while (parser.next() != XmlPullParser.END_DOCUMENT) {
                if (parser.eventType == XmlPullParser.END_TAG && parser.depth == depth) break
                if (parser.eventType != XmlPullParser.START_TAG || parser.namespace != namespace) continue
                when (parser.name) {
                    "del" -> skipElement(parser)
                    "pStyle" -> {
                        val style = parser.getAttributeValue(namespace, "val").orEmpty().lowercase()
                        if (style in headings || style.startsWith("heading")) heading = true
                    }
                    "outlineLvl" -> if (parser.getAttributeValue(namespace, "val")?.toIntOrNull() in 0..8) heading = true
                    "t" -> text.append(readText(parser))
                    "tab" -> text.append('\t')
                    "br", "cr" -> text.append('\n')
                }
            }
            return text.toString() to heading
        }

        private fun fictionImageReference(parser: XmlPullParser): String? =
            (0 until parser.attributeCount).firstOrNull { parser.getAttributeName(it) == "href" }
                ?.let(parser::getAttributeValue)?.takeIf { it.startsWith("#") && it.length > 1 }?.substring(1)

        private fun readText(parser: XmlPullParser, odt: Boolean = false, onImage: ((Int) -> Unit)? = null): String {
            val depth = parser.depth
            val text = StringBuilder()
            while (parser.next() != XmlPullParser.END_DOCUMENT) {
                if (parser.eventType == XmlPullParser.END_TAG && parser.depth == depth) break
                if (odt && parser.eventType == XmlPullParser.START_TAG && isHiddenOpenDocumentElement(parser)) {
                    skipElement(parser)
                    continue
                }
                if (parser.eventType == XmlPullParser.TEXT) text.append(parser.text)
                if (onImage != null && parser.eventType == XmlPullParser.START_TAG && parser.name == "image") onImage(text.length)
                if (odt && parser.eventType == XmlPullParser.START_TAG && parser.namespace == ODT) {
                    when (parser.name) {
                        "tab" -> text.append('\t')
                        "line-break" -> text.append('\n')
                        "s" -> text.append(" ".repeat(parser.getAttributeValue(ODT, "c")?.toIntOrNull()?.coerceIn(1, 1024) ?: 1))
                    }
                }
                require(text.length <= DOCUMENT_LIMIT) { "正文超过读取上限" }
            }
            return text.toString()
        }

        private fun xml(bytes: ByteArray): XmlPullParser = Xml.newPullParser().apply {
            setFeature(XmlPullParser.FEATURE_PROCESS_NAMESPACES, true)
            setFeature(XmlPullParser.FEATURE_PROCESS_DOCDECL, false)
            setInput(bytes.inputStream(), null)
        }
    }
}
