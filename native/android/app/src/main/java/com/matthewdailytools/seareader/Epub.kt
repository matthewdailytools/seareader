package com.matthewdailytools.seareader

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Typeface
import android.text.Html
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.SpannedString
import android.text.style.CharacterStyle
import android.text.style.ImageSpan
import android.text.style.StrikethroughSpan
import android.text.style.StyleSpan
import android.text.style.UnderlineSpan
import android.text.style.URLSpan
import android.util.Xml
import org.xmlpull.v1.XmlPullParser
import java.net.URI
import java.text.Normalizer
import java.util.Locale
import java.util.zip.ZipFile

internal data class EpubSeries(val key: String, val name: String, val author: String, val position: Position?) {
    data class Position(val label: String, val sortKey: String)
}

internal data class SeriesShelf(
    val key: String, val name: String, val authors: String, val books: List<Book>,
    val positions: Map<String, EpubSeries.Position?>
) {
    fun nextVolume(after: String): Book? {
        val index = books.indexOfFirst { it.id == after }
        if (index < 0 || index == books.lastIndex) return null
        val keys = books.map { positions[it.id]?.sortKey ?: return null }
        val current = keys[index]
        val next = keys[index + 1]
        // Calibre fractions and EPUB subdivisions of the same whole number are incomparable.
        fun ambiguous(key: String): Boolean {
            val whole = key.take(10)
            return keys.any { it.startsWith("$whole.D") } && keys.any { it.startsWith("$whole.H") }
        }
        if (current == next || keys.getOrNull(index - 1) == current || keys.getOrNull(index + 2) == next ||
            ambiguous(current) || ambiguous(next)) return null
        return books[index + 1]
    }

    companion object {
        fun group(books: List<Book>, memberships: Map<String, List<EpubSeries>>): List<SeriesShelf> =
            books.flatMap { book -> memberships[book.id].orEmpty().map { book to it } }
                .groupBy { it.second.key }
                .map { (key, members) ->
                    val ordered = members.sortedWith(compareBy({ it.second.position?.sortKey ?: "~" }, { it.first.title }, { it.first.id }))
                    val authors = members.map { it.second.author }.filter(String::isNotEmpty).distinct().sorted()
                    SeriesShelf(key, ordered.first().second.name, authors.joinToString("、"), ordered.map { it.first },
                        ordered.associate { it.first.id to it.second.position })
                }
                .sortedWith(compareBy(SeriesShelf::name, SeriesShelf::authors, SeriesShelf::key))
    }
}

internal data class EpubInlineLink(val start: Int, val end: Int, val target: Int? = null, val note: SpannedString? = null,
                                  val targetOffset: Int? = null, val fixedFragment: String? = null)

internal data class EpubPrintedPage(
    val label: String, val page: Int, val chapter: Int, val chapterTitle: String, val targetOffset: Int? = null,
    val fixedFragment: String? = null, val occurrence: Int? = null
)

internal data class EpubFixedSheet(val path: String, val width: Double, val height: Double,
                                   val side: String?, val allowsSpread: Boolean, val landscapeSpreadOnly: Boolean,
                                   val searchText: String? = null) {
    fun permitsSpread(landscape: Boolean): Boolean = allowsSpread && (!landscapeSpreadOnly || landscape)
}

internal data class EpubGlossaryEntry(val term: String, val definition: String, val page: Int, val offset: Int?,
                                      val fixedFragment: String? = null)

internal enum class EpubReadingFlow(val property: String) {
    AUTO("auto"), PAGINATED("paginated"),
    SCROLLED_DOCUMENT("scrolled-doc"), SCROLLED_CONTINUOUS("scrolled-continuous");

    val scrolls: Boolean get() = this == SCROLLED_DOCUMENT || this == SCROLLED_CONTINUOUS

    companion object {
        fun parse(value: String?): EpubReadingFlow? = entries.firstOrNull { it.property == value }
    }
}

internal data class EpubLanguageSpan(val start: Int, val end: Int, val locale: Locale) {
    fun relativeTo(low: Int, high: Int): EpubLanguageSpan? {
        val first = maxOf(start, low)
        val last = minOf(end, high)
        return if (first < last) copy(start = first - low, end = last - low) else null
    }
}

private data class EpubPage(
    val title: String, val text: String, val chapterStart: Int?,
    val links: List<EpubInlineLink> = emptyList(), val figures: List<NativeDocument.Illustration> = emptyList(),
    val writing: EpubWriting = EpubWriting.HORIZONTAL, val verticalSpans: List<EpubVerticalSpan> = emptyList(),
    val continuesChapter: Boolean,
    val emphasis: List<NativeDocument.Emphasis> = emptyList(),
    val paragraphDirections: List<EpubParagraphDirectionSpan> = emptyList(),
    val languages: List<EpubLanguageSpan> = emptyList(),
    val readingFlow: EpubReadingFlow = EpubReadingFlow.AUTO,
    val reflowable: Boolean = true
)

internal class Epub private constructor(
    override val title: String?,
    override val author: String,
    override val rightToLeft: Boolean,
    val pageProgressionRightToLeft: Boolean?,
    private val pages: List<EpubPage>,
    private val authoredContents: List<ContentsEntry>,
    val printedPages: List<EpubPrintedPage>,
    val fixedSheets: List<EpubFixedSheet>,
    val glossary: List<EpubGlossaryEntry>,
    private val archivePath: String,
    private val assetTypes: Map<String, String>,
    private val linkTargets: Map<Pair<String, String?>, EpubInlineLink>,
    val keepVerticalRunsTogether: Boolean, val hasSplitVerticalRuns: Boolean,
    private val hasAuthoredFixedSheets: Boolean,
    val commonChapterLocale: Locale?
) : NativeDocument("EPUB") {
    val hasFlowingScreenText = !hasAuthoredFixedSheets
    val hasVerticalScreenText = hasFlowingScreenText && pages.any { it.writing != EpubWriting.HORIZONTAL }
    val hasHorizontalScreenText = hasFlowingScreenText && !hasVerticalScreenText
    val hasAuthoredParagraphDirections = pages.any { it.paragraphDirections.isNotEmpty() }
    val hasAuthoredReadingFlow = pages.any { it.readingFlow != EpubReadingFlow.AUTO }
    val hasAuthoredScrollFlow = pages.any { it.readingFlow.scrolls }
    val screenText by lazy { if (hasFlowingScreenText || hasAuthoredReadingFlow) EpubScreenSource(this) else null }
    val paragraphText by lazy { screenText ?: if (hasAuthoredParagraphDirections) EpubScreenSource(this) else null }

    private val readingChapterStarts = pages.indices.filter { !pages[it].continuesChapter }
    private val chapterStarts = pages.mapIndexedNotNull { page, entry ->
        entry.chapterStart?.let { it to page }
    }.toMap()
    private val pageOffsets by lazy {
        IntArray(pages.size + 1).apply {
            pages.forEachIndexed { page, leaf -> this[page + 1] = this[page] + leaf.text.length }
        }
    }

    internal fun hasSamePaginationText(other: Epub): Boolean {
        if (pageOffsets.last() != other.pageOffsets.last()) return false
        var targetPage = 0
        var targetOffset = 0
        for (leaf in pages) {
            var offset = 0
            while (offset < leaf.text.length) {
                val target = other.pages.getOrNull(targetPage)?.text ?: return false
                if (targetOffset == target.length) {
                    targetPage++
                    targetOffset = 0
                    continue
                }
                val count = minOf(leaf.text.length - offset, target.length - targetOffset)
                if (!leaf.text.regionMatches(offset, target, targetOffset, count)) return false
                offset += count
                targetOffset += count
            }
        }
        return true
    }

    internal fun paginationOffset(page: Int, local: Int): Int? {
        val text = pages.getOrNull(page)?.text ?: return null
        if (text.isEmpty() || local !in 0..text.length) return null
        return pageOffsets[page] + local
    }

    internal fun paginationPosition(offset: Int): Pair<Int, Int>? {
        if (offset !in 0..pageOffsets.last()) return null
        var lower = 0
        var upper = pages.size
        while (lower < upper) {
            val middle = (lower + upper) / 2
            if (pageOffsets[middle + 1] <= offset) lower = middle + 1 else upper = middle
        }
        val page = lower.coerceAtMost(pages.lastIndex)
        return page to (offset - pageOffsets[page])
    }

    override val pageCount: Int = pages.size
    override fun text(page: Int): String = pages[page].text
    override fun emphasis(page: Int) = pages[page].emphasis
    fun paragraphDirections(page: Int) = pages[page].paragraphDirections
    fun languages(page: Int) = pages[page].languages
    override fun textSearchWindow(page: Int, lookahead: Int): TextSearchWindow {
        val body = pages[page].text
        if (lookahead == 0 || pages.getOrNull(page + 1)?.continuesChapter != true) {
            return TextSearchWindow(body, body.length)
        }
        val window = StringBuilder(body)
        var remaining = lookahead
        var nextPage = page + 1
        while (remaining > 0) {
            val next = pages.getOrNull(nextPage++)?.takeIf { it.continuesChapter } ?: break
            var end = minOf(remaining, next.text.length)
            if (end < next.text.length && next.text[end].isLowSurrogate()) end++
            window.append(next.text, 0, end)
            remaining -= end
        }
        return TextSearchWindow(window.toString(), body.length)
    }
    override fun pageTitle(page: Int): String = pages[page].title
    override fun contents(): List<ContentsEntry> = authoredContents.ifEmpty { super.contents() }
    override fun illustrations(page: Int): List<Illustration> = pages[page].figures
    override fun illustrationBitmap(resource: String): Bitmap? =
        fixedResource(resource)?.let { (_, bytes) -> decodeCoverThumbnail(bytes, maximumPixels = 900) }

    fun illustrationSize(resource: String): Pair<Int, Int>? {
        val (_, bytes) = fixedResource(resource) ?: return null
        val bounds = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
        android.graphics.BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        return (bounds.outWidth to bounds.outHeight).takeIf { (width, height) -> width > 0 && height > 0 }
    }

    fun continuesChapter(page: Int): Boolean = pages[page].continuesChapter

    fun readingFlow(page: Int): EpubReadingFlow = pages[page].readingFlow

    fun isReflowable(page: Int): Boolean = pages[page].reflowable

    private fun readingChapterIndex(page: Int): Int {
        val match = readingChapterStarts.binarySearch(page)
        return if (match >= 0) match else -match - 2
    }

    fun readingChapterLabel(page: Int): Pair<Int, String> {
        val chapter = readingChapterIndex(page)
        return chapter + 1 to pageTitle(readingChapterStarts[chapter])
    }

    fun readingChapter(page: Int): IntRange {
        val chapter = readingChapterIndex(page)
        return readingChapterStarts[chapter] until (readingChapterStarts.getOrNull(chapter + 1) ?: pageCount)
    }

    fun scrollRun(page: Int, flowAt: (Int) -> EpubReadingFlow): IntRange {
        val chapter = readingChapter(page)
        if (flowAt(page) != EpubReadingFlow.SCROLLED_CONTINUOUS) return chapter
        val writing = writing(page)
        fun joins(index: Int) = index in pages.indices && flowAt(index) == EpubReadingFlow.SCROLLED_CONTINUOUS &&
            writing(index) == writing
        var first = chapter.first
        var last = chapter.last
        while (joins(first - 1)) first = readingChapter(first - 1).first
        while (joins(last + 1)) last = readingChapter(last + 1).last
        return first..last
    }

    fun writing(page: Int): EpubWriting = pages[page].writing

    fun pageTurnIsRightToLeft(page: Int): Boolean =
        pageProgressionRightToLeft ?: if (fixedSheets.isNotEmpty()) rightToLeft
        else pages.getOrNull(page)?.let { it.writing == EpubWriting.RIGHT } ?: rightToLeft

    fun verticalAnchor(page: Int, offset: Int): Int? = pages.getOrNull(page)?.let {
        offset.takeIf { index -> it.writing != EpubWriting.HORIZONTAL && index in it.text.indices }
    }

    fun verticalSpans(page: Int): List<EpubVerticalSpan> = pages[page].verticalSpans

    fun links(page: Int): List<EpubInlineLink> = pages.getOrNull(page)?.links.orEmpty()

    private val portraitFixedSpreads = planFixedSpreads(landscape = false)
    private val landscapeFixedSpreads = planFixedSpreads(landscape = true)

    fun fixedSpreads(landscape: Boolean): List<IntRange> =
        if (landscape) landscapeFixedSpreads else portraitFixedSpreads

    private fun planFixedSpreads(landscape: Boolean): List<IntRange> = buildList {
        val first = if (rightToLeft) "right" else "left"
        val second = if (rightToLeft) "left" else "right"
        var index = 0
        while (index < fixedSheets.size) {
            val sheet = fixedSheets[index]
            val next = fixedSheets.getOrNull(index + 1)
            val paired = next != null && sheet.permitsSpread(landscape) && next.permitsSpread(landscape) &&
                (sheet.side == first || (index > 0 && sheet.side == null)) && (next.side == null || next.side == second)
            add(index..if (paired) index + 1 else index)
            index += if (paired) 2 else 1
        }
    }

    fun fixedSlots(visible: IntRange, landscape: Boolean): List<Int?> {
        if (visible.first != visible.last) return if (rightToLeft) visible.reversed().toList() else visible.toList()
        val page = visible.first
        val sheet = fixedSheets[page]
        if (!sheet.permitsSpread(landscape) || sheet.side == "center") return listOf(page)
        val left = sheet.side == "left" || (sheet.side == null && ((page == 0) == rightToLeft))
        return if (left) listOf(page, null) else listOf(null, page)
    }

    fun fixedTarget(path: String, fragment: String?): EpubInlineLink? = linkTargets[path to fragment]

    fun isStandaloneFixedSvg(path: String): Boolean = assetTypes[path] == "image/svg+xml"

    fun fixedResource(path: String): Pair<String, ByteArray>? {
        val media = assetTypes[path] ?: return null
        return runCatching { media to ZipFile(archivePath).use { it.readEntry(path, 12 * 1024 * 1024) } }.getOrNull()
    }

    fun currentPrintedPage(page: Int, offset: Int?): EpubPrintedPage? {
        val position = offset?.let { verticalAnchor(page, it) } ?: 0
        return printedPages.asSequence()
            .filter { it.page < page || (it.page == page && (it.targetOffset ?: 0) <= position) }
            .maxWithOrNull(compareBy<EpubPrintedPage> { it.page }.thenBy { it.targetOffset ?: 0 })
    }

    fun printedPageMatches(query: String): List<EpubPrintedPage> {
        val term = query.trim()
        if (term.isEmpty()) return printedPages
        val matches = printedPages.filter { it.label.contains(term, ignoreCase = true) }
        return matches.sortedBy { !it.label.equals(term, ignoreCase = true) }
    }

    // Find suggests a whole label. The dedicated page list still supports partial filtering.
    fun printedPageFindMatches(query: String): List<EpubPrintedPage> {
        if (printedPages.isEmpty()) return emptyList()
        val label = normalizedPageLabel(query)
        if (label.isEmpty()) return emptyList()
        return printedPages.filter { it.label == label }.ifEmpty {
            printedPages.filter { it.label.equals(label, ignoreCase = true) }
        }
    }

    fun pageAtChapterStart(chapter: Int): Int? = chapterStarts[chapter]

    internal fun chapterAtPage(page: Int): Map.Entry<Int, Int>? = chapterStarts.entries.lastOrNull { it.value <= page }

    data class ResumeAnchor(val chapter: Int, val context: String?)

    fun exchangeResumeAnchor(page: Int, offset: Int?): ResumeAnchor? {
        val (chapter, first) = chapterAtPage(page) ?: return null
        val localOffset = offset ?: 0
        if (page == first && localOffset == 0) return ResumeAnchor(chapter, null)
        if (localOffset !in 0..pages[page].text.length) return null
        val start = (first until page).sumOf { pages[it].text.length } + localOffset
        val context = resumeContext(chapterText(chapter, first), start, cloud = false) ?: return null
        return ResumeAnchor(chapter, context)
    }

    fun cloudResumeContext(chapter: Int, first: Int, start: Int): String? =
        if (start == 0) null else resumeContext(chapterText(chapter, first), start, cloud = true)

    private fun resumeContext(text: String, start: Int, cloud: Boolean): String? {
        if (start !in text.indices || text[start].isLowSurrogate()) return null
        fun endAt(limit: Int): Int {
            val end = start + minOf(limit, text.length - start)
            return if (text.getOrNull(end)?.isLowSurrogate() == true) end - 1 else end
        }
        val end = endAt(96)
        val lineEnd = text.indexOf('\n', start).takeIf { it in start + 12 until end }
        val short = text.substring(start, lineEnd ?: end)
        if (uniqueContextOffset(text, short) == start) return short
        if (!cloud) return null
        // Keep existing short IDs. Only the cloud protocol supports longer quotes.
        if (lineEnd != null) {
            val full = text.substring(start, end)
            if (uniqueContextOffset(text, full) == start) return full
        }
        if (end == text.length) return null
        val extended = text.substring(start, endAt(240))
        return extended.takeIf { uniqueContextOffset(text, it, 240) == start }
    }

    fun resolveResumeAnchor(chapter: Int, context: String?): PageMark? {
        val first = pageAtChapterStart(chapter) ?: return null
        if (context == null) return PageMark(first, "")
        var offset = uniqueContextOffset(chapterText(chapter, first), context) ?: return null
        val end = pageAtChapterStart(chapter + 1) ?: pages.size
        for (page in first until end) {
            val length = pages[page].text.length
            if (offset < length) return PageMark(page, "", offset)
            offset -= length
        }
        return null
    }

    private fun chapterText(chapter: Int, first: Int): String {
        val end = pageAtChapterStart(chapter + 1) ?: pages.size
        return pages.subList(first, end).joinToString("") { it.text }
    }

    private fun uniqueContextOffset(text: String, context: String, limit: Int = 96): Int? {
        if (context.isBlank() || context.length > limit) return null
        val start = text.indexOf(context)
        return start.takeIf { it >= 0 && text.indexOf(context, it + 1) < 0 }
    }

    fun highlightExchangeLocation(segments: List<TextHighlight>, quote: String): Pair<Int, Int>? {
        val selection = segments.firstOrNull() ?: return null
        val (chapter, first) = chapterStarts.entries.lastOrNull { it.value <= selection.page } ?: return null
        if (!resolveHighlight(chapter, quote).matchesTextRanges(segments)) return null
        val offset = (first until selection.page).sumOf { pages[it].text.length } + selection.start
        return chapter to offset
    }

    fun resolveHighlight(chapter: Int, quote: String): List<TextHighlight> {
        if (fixedSheets.isNotEmpty() || quote.isBlank()) return emptyList()
        val first = pageAtChapterStart(chapter) ?: return emptyList()
        val end = pageAtChapterStart(chapter + 1) ?: pages.size
        val text = pages.subList(first, end).joinToString("") { it.text }
        val start = text.indexOf(quote)
        if (start < 0 || text.indexOf(quote, start + 1) >= 0) return emptyList()
        val finish = start + quote.length
        return buildList {
            var base = 0
            for (page in first until end) {
                val body = pages[page].text
                val from = maxOf(0, start - base)
                val to = minOf(body.length, finish - base)
                if (from < to) add(TextHighlight(page, from, to, body.substring(from, to)))
                base += body.length
                if (base >= finish) break
            }
        }
    }

    companion object {
        private val labelSpace = Regex("[\\s\\p{Z}]+")
        private fun normalizedPageLabel(text: String) = text.trim().replace(labelSpace, " ")

        private fun distinguishRepeatedPages(pages: List<EpubPrintedPage>): List<EpubPrintedPage> {
            val counts = pages.groupingBy { it.chapter to it.label }.eachCount()
            if (counts.size == pages.size) return pages
            val seen = mutableMapOf<Pair<Int, String>, Int>()
            return pages.map { page ->
                val key = page.chapter to page.label
                if (counts.getValue(key) == 1) page else {
                    val ordinal = seen.getOrDefault(key, 0) + 1
                    seen[key] = ordinal
                    page.copy(occurrence = ordinal)
                }
            }
        }

        private fun packageName(zip: ZipFile): String {
            val container = xml(zip.readEntry("META-INF/container.xml", 128 * 1024))
            var packagePath: String? = null
            visit(container) {
                if (it.name == "rootfile" && packagePath == null) packagePath = it.attribute("full-path")
            }
            return checkNotNull(packagePath) { "EPUB 缺少书籍清单" }
        }

        fun load(zip: ZipFile, keepVerticalRunsTogether: Boolean): Epub {
            val packageName = packageName(zip)
            val packageXML = xml(zip.readEntry(packageName, 4 * 1024 * 1024))
            val resources = mutableMapOf<String, String>()
            val assets = mutableMapOf<String, String>()
            val ncxResources = mutableMapOf<String, String>()
            var ncxID: String? = null
            var navPath: String? = null
            val spine = mutableListOf<Pair<String, Set<String>>>()
            val rendition = mutableMapOf<String, String>()
            var title: String? = null
            var author = ""
            var progression: String? = null
            var sharedChapterOrder = true
            var inMetadata = false
            visit(packageXML) {
                if (it.depth <= 2) inMetadata = it.depth == 2 && it.name == "metadata"
                when (it.name) {
                    "item" -> {
                        val id = it.attribute("id")
                        val href = it.attribute("href")
                        val media = it.attribute("media-type")
                        if (id != null && href != null && media != null && media in assetTypesAllowed) {
                            val path = resolve(packageName, href)
                            assets[path] = media
                            if (media in readingContent) {
                                resources[id] = path
                                if ("nav" in it.attribute("properties").orEmpty().split(Regex("\\s+"))) navPath = path
                            } else if (media == "application/x-dtbncx+xml") {
                                ncxResources[id] = path
                            }
                        }
                    }
                    "itemref" -> {
                        val properties = it.attribute("properties").orEmpty().split(Regex("\\s+")).toSet()
                        val id = it.attribute("idref")
                        if (it.attribute("linear")?.trim() == "no" || id == null) sharedChapterOrder = false
                        else spine.add(id to properties)
                    }
                    "meta" -> {
                        val property = it.attribute("property")
                        if (property == "rendition:flow" && inMetadata && it.depth == 3 && it.attribute("refines") == null) {
                            rendition.putIfAbsent(property, it.nextText().trim())
                        } else if (property in listOf("rendition:layout", "rendition:orientation", "rendition:spread", "rendition:writing-mode") &&
                            it.attribute("refines") == null) {
                            rendition[checkNotNull(property)] = it.nextText().trim()
                        }
                    }
                    "spine" -> {
                        progression = it.attribute("page-progression-direction")
                        ncxID = it.attribute("toc")
                    }
                    "title" -> if (title == null) title = it.nextText().trim().ifEmpty { null }
                    "creator" -> if (author.isEmpty()) author = it.nextText().trim()
                }
            }
            if (spine.isEmpty()) throw DocumentReadFailure(R.string.document_empty)
            if (spine.size > 10_000) throw DocumentReadFailure(R.string.archive_limit)
            val defaultFixed = rendition["rendition:layout"] == "pre-paginated"
            val defaultFlow = EpubReadingFlow.parse(rendition["rendition:flow"]) ?: EpubReadingFlow.AUTO
            val fixed = spine.all { (_, properties) ->
                "rendition:layout-reflowable" !in properties && (defaultFixed || "rendition:layout-pre-paginated" in properties)
            }
            val hasAuthoredFixedSheets = fixed || defaultFixed || spine.any {
                    "rendition:layout-pre-paginated" in it.second || resources[it.first]?.let(assets::get) == "image/svg+xml"
                }
            if (hasAuthoredFixedSheets) sharedChapterOrder = false
            var totalBytes = 0
            val fixedSheets = mutableListOf<EpubFixedSheet>()
            val pages = mutableListOf<EpubPage>()
            val glossary = mutableListOf<EpubGlossaryEntry>()
            var glossaryCharacters = 0
            val destinations = mutableMapOf<String, Map<String, Pair<Int, Int>>>()
            val starts = mutableMapOf<String, Int>()
            val chapterNames = mutableMapOf<String, Pair<Int, String>>()
            val links = mutableListOf<PendingLink>()
            val manifestPaths = resources.values.toSet()
            val notes = mutableMapOf<String, Map<String, SpannedString>>()
            val stylesheets = mutableMapOf<String, String>()
            fun stylesheet(path: String, active: Set<String> = emptySet()): String {
                if (assets[path] != "text/css" || active.size >= 4 || path in active) return ""
                val css = stylesheets[path] ?: run {
                    if (stylesheets.size >= 96) return ""
                    runCatching { zip.readEntry(path, 128 * 1024).toString(Charsets.UTF_8) }
                        .getOrDefault("").also { stylesheets[path] = it }
                }
                val expanded = StringBuilder()
                var head = 0
                for (match in cssImports.findAll(css).take(4)) {
                    expanded.append(css, head, match.range.first)
                    val imported = bookLink(path, match.groupValues[1])?.first?.let { stylesheet(it, active + path) }
                    if (imported != null) expanded.append(imported.take((256 * 1024 - expanded.length).coerceAtLeast(0)))
                    head = match.range.last + 1
                    if (expanded.length >= 256 * 1024) break
                }
                expanded.append(css, head, css.length)
                return expanded.take(256 * 1024).toString()
            }
            var hasSplitVerticalRuns = false
            var commonLocale: Locale? = null
            for ((chapter, entry) in spine.withIndex()) {
                val (id, properties) = entry
                val name = checkNotNull(resources[id]) { "EPUB 章节资源缺失或格式不受支持" }
                val reflowable = assets[name] != "image/svg+xml" && when {
                    "rendition:layout-pre-paginated" in properties -> false
                    "rendition:layout-reflowable" in properties -> true
                    else -> !defaultFixed
                }
                val flow = if (reflowable) {
                    properties.firstNotNullOfOrNull {
                        if (it.startsWith("rendition:flow-")) EpubReadingFlow.parse(it.substringAfter("rendition:flow-")) else null
                    } ?: defaultFlow
                } else EpubReadingFlow.AUTO
                val bytes = zip.readEntry(name, minOf(4 * 1024 * 1024, 48 * 1024 * 1024 - totalBytes))
                totalBytes += bytes.size
                val markup = bytes.toString(Charsets.UTF_8)
                val chapterTitle = heading.find(markup)?.groupValues?.get(1)
                    ?.let { Html.fromHtml(it, Html.FROM_HTML_MODE_COMPACT).toString().trim() }.orEmpty()
                val body = markup.replace(nonBody, "")
                val locale = chapterLocale(body)
                if (chapter == 0 || commonLocale != null) {
                    commonLocale = if (chapter == 0 || commonLocale == locale) locale else null
                }
                val styles = if (fixed) null else writingStyles(markup) { href ->
                    bookLink(name, href)?.first?.let { stylesheet(it) }.orEmpty()
                }
                val writing = styles?.let {
                    chapterWriting(body, it, EpubWriting.parse(rendition["rendition:writing-mode"]))
                } ?: EpubWriting.HORIZONTAL
                val parsed = parseBody(body, styles, writing, locale)
                val leaves = when {
                    fixed -> listOf(parsed.text)
                    keepVerticalRunsTogether && writing != EpubWriting.HORIZONTAL ->
                        paginateVerticalText(parsed.text, parsed.paginationSpans)
                    else -> paginateText(parsed.text)
                }
                if (fixed) fixedSheets.add(fixedSheet(name, bytes, properties, rendition, fixedSheets.lastOrNull()))
                val offsets = IntArray(leaves.size + 1)
                leaves.forEachIndexed { index, text -> offsets[index + 1] = offsets[index] + text.length }
                val base = pages.size
                fun pageAt(offset: Int): Int {
                    val index = offsets.binarySearch(offset)
                    return base + (if (index >= 0) index else -index - 2).coerceIn(0, leaves.lastIndex)
                }
                if (glossary.size < 1024 && glossaryCharacters < 1_048_576 &&
                    markup.contains("glossary", ignoreCase = true)) {
                    val definitions = runCatching { readGlossary(bytes, 1024 - glossary.size) }.getOrDefault(emptyList())
                    for ((term, definition, termId, definitionId) in definitions) {
                        val size = term.length + definition.length
                        if (glossaryCharacters + size > 1_048_576) break
                        val anchor = termId?.takeIf(parsed.anchors::containsKey)
                            ?: definitionId?.takeIf(parsed.anchors::containsKey)
                        val offset = anchor?.let(parsed.anchors::getValue) ?: 0
                        val page = pageAt(offset)
                        val local = (offset - offsets[page - base]).takeUnless { fixed }
                        glossary.add(EpubGlossaryEntry(term, definition, page, local, anchor?.takeIf { fixed }))
                        glossaryCharacters += size
                    }
                }
                starts.putIfAbsent(name, base)
                chapterNames.putIfAbsent(name, chapter to chapterTitle)
                destinations.putIfAbsent(name, parsed.anchors.mapValues { (_, offset) ->
                    val page = pageAt(offset)
                    page to (offset - offsets[page - base])
                })
                for (link in parsed.links) {
                    if (links.size >= 16_384) break
                    val target = bookLink(name, link.href) ?: continue
                    if (target.first !in manifestPaths) continue
                    for (page in pageAt(link.start)..pageAt(link.end - 1)) {
                        val start = (link.start - offsets[page - base]).coerceAtLeast(0)
                        val end = (link.end - offsets[page - base]).coerceAtMost(leaves[page - base].length)
                        if (start < end) links.add(PendingLink(page, start, end, target.first, target.second))
                    }
                }
                val figures = if (fixed) emptyMap() else parsed.images.mapNotNull { image ->
                    val resource = bookLink(name, image.resource)?.first ?: return@mapNotNull null
                    if (assets[resource] !in rasterTypes || zip.getEntry(resource) == null) return@mapNotNull null
                    val page = pageAt(image.offset)
                    page to image.copy(offset = image.offset - offsets[page - base], resource = resource)
                }.groupBy({ it.first }, { it.second })
                val spans = parsed.verticalSpans.groupBy { pageAt(it.start) }
                hasSplitVerticalRuns = hasSplitVerticalRuns || parsed.paginationSpans.any {
                    pageAt(it.start) != pageAt(it.end - 1) && it.end - it.start <= 1300
                }
                val emphasisByPage = mutableMapOf<Int, MutableList<Emphasis>>()
                if (!fixed && writing == EpubWriting.HORIZONTAL) {
                    for (span in parsed.emphasis) {
                        for (page in pageAt(span.start)..pageAt(span.end - 1)) {
                            val start = offsets[page - base]
                            val end = offsets[page - base + 1]
                            val local = Emphasis(maxOf(span.start, start) - start, minOf(span.end, end) - start, span.style)
                            if (local.start < local.end) emphasisByPage.getOrPut(page) { mutableListOf() }.add(local)
                        }
                    }
                }
                val directionsByPage = mutableMapOf<Int, MutableList<EpubParagraphDirectionSpan>>()
                for (span in parsed.paragraphDirections) {
                    for (page in pageAt(span.start)..pageAt(span.end - 1)) {
                        val start = offsets[page - base]
                        val end = offsets[page - base + 1]
                        val local = span.copy(start = maxOf(span.start, start) - start, end = minOf(span.end, end) - start)
                        if (local.start < local.end) directionsByPage.getOrPut(page) { mutableListOf() }.add(local)
                    }
                }
                val languagesByPage = mutableMapOf<Int, MutableList<EpubLanguageSpan>>()
                for (span in parsed.languages) {
                    for (page in pageAt(span.start)..pageAt(span.end - 1)) {
                        val local = span.relativeTo(offsets[page - base], offsets[page - base + 1]) ?: continue
                        languagesByPage.getOrPut(page) { mutableListOf() }.add(local)
                    }
                }
                leaves.forEachIndexed { index, value ->
                    pages.add(EpubPage(if (index == 0) chapterTitle else "", value,
                        if (sharedChapterOrder && index == 0) chapter else null,
                        figures = figures[base + index].orEmpty(), writing = writing, continuesChapter = index > 0,
                        emphasis = emphasisByPage[base + index].orEmpty(), paragraphDirections = directionsByPage[base + index].orEmpty(),
                        languages = languagesByPage[base + index].orEmpty(), readingFlow = flow, reflowable = reflowable,
                        verticalSpans = spans[base + index].orEmpty().filter { it.end <= offsets[index + 1] }
                            .map { it.copy(start = it.start - offsets[index], end = it.end - offsets[index]) }))
                }
            }
            if (!fixed && pages.none { it.text.isNotBlank() }) throw DocumentReadFailure(R.string.document_empty)
            val requested = links.filter { it.fragment != null }.groupBy(PendingLink::path)
            for ((path, references) in requested.entries.take(128)) {
                notes[path] = runCatching {
                    val budget = minOf(4 * 1024 * 1024, 56 * 1024 * 1024 - totalBytes)
                    val bytes = zip.readEntry(path, budget)
                    totalBytes += bytes.size
                    readFootnotes(bytes, references.mapNotNull(PendingLink::fragment).toSet())
                }.getOrDefault(emptyMap())
            }
            fun destinationOffset(fragment: Pair<Int, Int>?): Int? = fragment?.let { (page, at) ->
                at.takeIf { it in pages[page].text.indices }
            }

            for ((sourcePage, candidates) in links.groupBy(PendingLink::page)) {
                val resolved = candidates.mapNotNull { link ->
                    val note = notes[link.path]?.get(link.fragment)
                    val fragment = destinations[link.path]?.get(link.fragment)
                    val target = if (link.fragment == null) starts[link.path] else fragment?.first
                    val offset = destinationOffset(fragment)
                    if (note == null && target == null) null else EpubInlineLink(link.start, link.end, target, note, offset,
                        link.fragment.takeIf { fixed && target != null && note == null })
                }
                pages[sourcePage] = pages[sourcePage].copy(links = resolved)
            }
            fun printed(path: String?, ncx: Boolean): List<EpubPrintedPage> {
                if (path == null) return emptyList()
                val references = runCatching { readPageList(zip.readEntry(path, 4 * 1024 * 1024), ncx) }
                    .getOrDefault(emptyList())
                return references.mapNotNull { (label, href) ->
                    val (resource, fragment) = bookLink(path, href) ?: return@mapNotNull null
                    val destination = destinations[resource]?.get(fragment)
                    val target = (if (fragment == null) starts[resource] else destination?.first) ?: return@mapNotNull null
                    val (chapter, name) = chapterNames.getValue(resource)
                    EpubPrintedPage(label, target, chapter, name, destinationOffset(destination), fragment.takeIf { fixed })
                }
            }
            fun contents(path: String?, ncx: Boolean): List<ContentsEntry> {
                if (path == null) return emptyList()
                val references = runCatching { readContents(zip.readEntry(path, 4 * 1024 * 1024), ncx) }
                    .getOrDefault(emptyList())
                return references.mapNotNull { entry ->
                    val (resource, fragment) = bookLink(path, entry.href) ?: return@mapNotNull null
                    val destination = destinations[resource]?.get(fragment)
                    val page = (if (fragment == null) starts[resource] else destination?.first) ?: return@mapNotNull null
                    ContentsEntry(page, entry.title, entry.level, destinationOffset(destination),
                        fixedEpubFragment = fragment.takeIf { fixed })
                }
            }
            val outline = contents(navPath, false).ifEmpty { contents(ncxResources[ncxID], true) }
            val originalPages = distinguishRepeatedPages(printed(navPath, false).ifEmpty { printed(ncxResources[ncxID], true) })
            val targets = if (fixed) buildMap<Pair<String, String?>, EpubInlineLink> {
                for ((path, target) in starts) put(path to null, EpubInlineLink(0, 0, target))
                for ((path, anchors) in destinations) for ((fragment, target) in anchors) {
                    put(path to fragment, EpubInlineLink(0, 0, target.first, fixedFragment = fragment))
                }
                for ((path, footnotes) in notes) for ((fragment, note) in footnotes) {
                    put(path to fragment, EpubInlineLink(0, 0, note = note))
                }
            } else emptyMap()
            val explicitDirection = when (progression) {
                "rtl" -> true
                "ltr" -> false
                else -> null
            }
            val rtl = explicitDirection ?: (pages.firstOrNull()?.writing == EpubWriting.RIGHT)
            return Epub(title, author, rtl, explicitDirection, pages, outline, originalPages, fixedSheets, glossary, zip.name, assets,
                targets, keepVerticalRunsTogether, hasSplitVerticalRuns, hasAuthoredFixedSheets, commonLocale)
        }

        private val readingContent = setOf("application/xhtml+xml", "text/html", "image/svg+xml")
        private val rasterTypes = setOf("image/png", "image/jpeg", "image/gif", "image/webp")
        private val assetTypesAllowed = readingContent + rasterTypes + setOf("text/css",
            "font/ttf", "font/otf", "font/woff", "font/woff2", "application/font-woff", "application/vnd.ms-opentype",
            "application/x-dtbncx+xml")
        private val svgViewBoxSeparators = Regex("[,\\s]+")

        private fun svgPageDimensions(viewBox: String?): Pair<Double, Double>? {
            val components = viewBox?.trim()?.split(svgViewBoxSeparators, limit = 5) ?: return null
            if (components.size != 4) return null
            val values = components.map { it.toDoubleOrNull()?.takeIf(Double::isFinite) ?: return null }
            val width = values[2]
            val height = values[3]
            return (width to height).takeIf { width in 1.0..32768.0 && height in 1.0..32768.0 }
        }

        private fun fixedSheet(path: String, bytes: ByteArray, properties: Set<String>, rendition: Map<String, String>,
                               previous: EpubFixedSheet?): EpubFixedSheet {
            var dimensions = emptyMap<String, String>()
            var svgAttributes = emptyMap<String, String>()
            var svgViewport: Pair<Double, Double>? = null
            runCatching {
                visit(xml(bytes)) {
                    if (it.name == "meta" && it.attribute("name").equals("viewport", ignoreCase = true)) {
                        dimensions = it.attribute("content").orEmpty().split(',', ';').mapNotNull { entry ->
                            val pieces = entry.split('=', limit = 2)
                            if (pieces.size == 2) pieces[0].trim().lowercase() to pieces[1].trim() else null
                        }.toMap()
                    }
                    if (it.name == "svg" && it.depth == 1) {
                        svgViewport = svgPageDimensions(it.attribute("viewBox"))
                        svgAttributes = mapOf("width" to it.attribute("width").orEmpty(),
                            "height" to it.attribute("height").orEmpty())
                    }
                }
            }
            fun dimension(axis: String, fallback: Double): Double =
                (dimensions[axis] ?: svgAttributes[axis])?.removeSuffix("px")?.toDoubleOrNull()
                    ?.takeIf { it in 1.0..32768.0 } ?: fallback
            val landscape = "rendition:orientation-landscape" in properties ||
                ("rendition:orientation-portrait" !in properties && rendition["rendition:orientation"] == "landscape")
            val side = listOf("left", "right", "center").firstOrNull { "page-spread-$it" in properties || "rendition:page-spread-$it" in properties }
            val spread = properties.firstOrNull { it.startsWith("rendition:spread-") }?.removePrefix("rendition:spread-")
                ?: rendition["rendition:spread"]
            val (width, height) = svgViewport ?: (
                dimension("width", previous?.width ?: if (landscape) 900.0 else 600.0) to
                    dimension("height", previous?.height ?: if (landscape) 600.0 else 900.0))
            return EpubFixedSheet(path, width, height, side, spread != "none",
                landscapeSpreadOnly = spread == "landscape",
                searchText = runCatching { FixedEpubSearchText.read(xml(bytes)) }.getOrNull())
        }

        private data class OutlineReference(val title: String, val href: String, val level: Int)

        private fun readContents(bytes: ByteArray, ncx: Boolean): List<OutlineReference> {
            val parser = xml(bytes)
            class Entry(val depth: Int, val level: Int, var href: String?) {
                val title = StringBuilder()
            }
            val entries = mutableListOf<Entry>()
            val open = ArrayDeque<Entry>()
            var collection = 0
            var level = 0
            var labelDepth = 0
            while (parser.next() != XmlPullParser.END_DOCUMENT && entries.size < 10_000) {
                when (parser.eventType) {
                    XmlPullParser.START_TAG -> {
                        if (collection == 0) {
                            val type = parser.getAttributeValue(epubNamespace, "type") ?: parser.attribute("type")
                            if (ncx && parser.name == "navMap" ||
                                !ncx && parser.name == "nav" && "toc" in type.orEmpty().split(Regex("""\s+"""))) {
                                collection = parser.depth
                            }
                        } else if (!ncx && parser.name in setOf("ol", "ul")) {
                            level++
                        } else if (ncx && parser.name == "navPoint" || !ncx && parser.name == "a") {
                            val depth = if (ncx) open.size else (level - 1).coerceAtLeast(0)
                            val entry = Entry(parser.depth, depth.coerceAtMost(8), if (ncx) null else parser.attribute("href"))
                            open.addLast(entry)
                            entries.add(entry)
                        } else if (ncx) {
                            val entry = open.lastOrNull()
                            if (entry != null && parser.depth == entry.depth + 1) {
                                if (parser.name == "content") entry.href = parser.attribute("src")
                                if (parser.name == "navLabel") labelDepth = parser.depth
                            }
                        }
                    }
                    XmlPullParser.TEXT -> if (!ncx || labelDepth != 0) {
                        open.lastOrNull()?.title?.let { title ->
                            if (title.length < 256) title.append(parser.text.take(256 - title.length))
                        }
                    }
                    XmlPullParser.END_TAG -> {
                        if (labelDepth == parser.depth) labelDepth = 0
                        if (open.lastOrNull()?.depth == parser.depth) open.removeLast()
                        if (collection != 0 && !ncx && parser.name in setOf("ol", "ul")) level--
                        if (collection == parser.depth) collection = 0
                    }
                }
            }
            return entries.mapNotNull { entry ->
                val title = entry.title.toString().trim().replace(Regex("""\s+"""), " ")
                entry.href?.takeIf { title.isNotEmpty() }?.let { OutlineReference(title, it, entry.level) }
            }
        }

        private fun readPageList(bytes: ByteArray, ncx: Boolean): List<Pair<String, String>> {
            val parser = xml(bytes)
            val entries = mutableListOf<Pair<String, String>>()
            val collectionName = if (ncx) "pageList" else "nav"
            val itemName = if (ncx) "pageTarget" else "a"
            var collectionDepth = 0
            var itemDepth = 0
            var href: String? = null
            var fallback = ""
            val name = StringBuilder()
            while (parser.next() != XmlPullParser.END_DOCUMENT && entries.size < 10_000) {
                when (parser.eventType) {
                    XmlPullParser.START_TAG -> {
                        if (collectionDepth == 0 && parser.name.equals(collectionName, ignoreCase = true)) {
                            val type = parser.getAttributeValue(epubNamespace, "type") ?: parser.attribute("type")
                            if (ncx || "page-list" in type.orEmpty().split(Regex("\\s+"))) collectionDepth = parser.depth
                        } else if (collectionDepth != 0 && itemDepth == 0 && parser.name.equals(itemName, ignoreCase = true)) {
                            itemDepth = parser.depth
                            href = if (ncx) null else parser.attribute("href")
                            fallback = if (ncx) parser.attribute("value").orEmpty() else ""
                            name.setLength(0)
                        } else if (ncx && itemDepth != 0 && parser.name == "content") {
                            href = parser.attribute("src")
                        }
                    }
                    XmlPullParser.TEXT -> if (itemDepth != 0 && name.length < 256) name.append(parser.text.take(256 - name.length))
                    XmlPullParser.END_TAG -> {
                        if (itemDepth != 0 && parser.depth == itemDepth) {
                            val label = normalizedPageLabel(name.toString()).ifEmpty { normalizedPageLabel(fallback.take(256)) }
                            val target = href
                            if (target != null && label.isNotEmpty()) entries.add(label to target)
                            itemDepth = 0
                        }
                        if (collectionDepth != 0 && parser.depth == collectionDepth) collectionDepth = 0
                    }
                }
            }
            return entries
        }

        private data class PendingLink(val page: Int, val start: Int, val end: Int, val path: String, val fragment: String?)
        private data class MarkupLink(val start: Int, val end: Int, val href: String)
        private data class ParsedBody(val text: String, val links: List<MarkupLink>,
                                      val anchors: Map<String, Int>, val images: List<Illustration>,
                                      val verticalSpans: List<EpubVerticalSpan>, val paginationSpans: List<EpubVerticalSpan>,
                                      val emphasis: List<Emphasis>,
                                      val paragraphDirections: List<EpubParagraphDirectionSpan>,
                                      val languages: List<EpubLanguageSpan>)
        private const val anchorScheme = "seareader-internal-anchor:"
        private const val epubNamespace = "http://www.idpf.org/2007/ops"
        private val heading = Regex("<(?:title|h[1-3])(?:\\s[^>]*)?>(.*?)</(?:title|h[1-3])>",
            setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL))
        private val nonBody = Regex("<(head|script|style)\\b[^>]*>.*?</\\1\\s*>",
            setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL))
        private const val tagAttributes = """[^>"']*(?:"[^"]*"[^>"']*|'[^']*'[^>"']*)*"""
        private val markupTag = Regex("""<!--[\s\S]*?-->|<(/?)([A-Za-z][\w:.-]*)($tagAttributes)>""")
        private val attributedTag = Regex("""<!--[\s\S]*?-->|<([A-Za-z][\w:.-]*)(?=\s)($tagAttributes)>""")
        private val attributeToken = Regex("""\s+([\w:.-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')""")
        private val voidTags = setOf("area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "wbr")

        private val cssImports = Regex("""@import\s+(?:url\(\s*)?['"]?([^\s\)'";]+)['"]?\s*\)?[^;]*;""",
            RegexOption.IGNORE_CASE)
        private val stylesheetTag = Regex(
            """<!--[\s\S]*?-->|<style\b[^>]*>([\s\S]*?)</style\s*>|<link\b((?:"[^"]*"|'[^']*'|[^'">])*)>""",
            RegexOption.IGNORE_CASE)
        private val inlineEmphasis = Regex("""(?i)font-(weight|style)\s*:""")
        private val rubyTag = Regex("""<ruby\b[^>]*>([\s\S]*?)</ruby\s*>""", RegexOption.IGNORE_CASE)
        private val annotation = Regex("""<rt\b[^>]*>([\s\S]*?)</rt\s*>""", RegexOption.IGNORE_CASE)
        private val rubyFallback = Regex("""<rp\b[^>]*>[\s\S]*?</rp\s*>""", RegexOption.IGNORE_CASE)
        private val combineTags = setOf("span", "b", "strong", "i", "em")

        private fun markupAttributes(attrs: String) = attributeToken.findAll(attrs).associate {
            it.groupValues[1].lowercase() to epubMarkupText(it.groups[2]?.value ?: it.groupValues[3])
        }

        private fun chapterLocale(markup: String): Locale? {
            var language: String? = null
            for (tag in markupTag.findAll(markup)) {
                if (tag.groupValues[1].isNotEmpty()) continue
                val name = tag.groupValues[2].substringAfterLast(':').lowercase()
                if (name != "html" && name != "body") continue
                val attributes = markupAttributes(tag.groupValues[3])
                language = attributes["xml:lang"] ?: attributes["lang"] ?: language
                if (name == "body") break
            }
            return readingLocale(language)
        }

        private fun readingLocale(language: String?): Locale? {
            val tag = language?.trim()?.takeIf { it.isNotEmpty() && it.length <= 63 } ?: return null
            return runCatching { Locale.Builder().setLanguageTag(tag).build() }.getOrNull()
                ?.takeIf { it.language.isNotEmpty() && it.language != "und" }
        }

        private fun writingStyles(markup: String, stylesheet: (String) -> String): EpubWritingStyles {
            val css = buildString {
                var embeddedCount = 0
                var linkedCount = 0
                for (tag in stylesheetTag.findAll(markup)) {
                    val remaining = 512 * 1024 - length
                    if (remaining <= 1) break
                    val embedded = tag.groups[1]?.value
                    val linked = tag.groups[2]?.value
                    if (embedded != null && embeddedCount < 12) {
                        embeddedCount++
                        appendLine(embedded.take(remaining - 1))
                    } else if (linked != null && linkedCount < 12) {
                        val attrs = markupAttributes(linked)
                        val href = attrs["href"] ?: continue
                        if (!attrs["rel"].equals("stylesheet", true)) continue
                        linkedCount++
                        appendLine(stylesheet(href).take(remaining - 1))
                    }
                }
            }
            return EpubWritingStyles(css)
        }

        private fun chapterWriting(body: String, styles: EpubWritingStyles, fallback: EpubWriting?): EpubWriting {
            var writing = fallback ?: EpubWriting.HORIZONTAL
            val ancestors = mutableListOf<EpubWritingStyles.Element>()
            for (tag in markupTag.findAll(body)) {
                if (tag.groupValues[1] == "/") continue
                val name = tag.groupValues[2].lowercase()
                if (name.isEmpty()) continue
                val element = EpubWritingStyles.Element(name, markupAttributes(tag.groupValues[3]))
                if (name == "html" || name == "body") {
                    writing = styles.writing(element, ancestors) ?: writing
                    ancestors.add(element)
                } else {
                    if (name in setOf("section", "div", "main", "article")) {
                        val declared = styles.writing(element, ancestors)
                        if (declared != null && hasSoleBodyElement(body)) writing = declared
                    }
                    break
                }
            }
            return writing
        }

        private fun hasSoleBodyElement(markup: String): Boolean = runCatching {
            val parser = xml(markup.toByteArray())
            var bodyDepth = 0
            var children = 0
            while (parser.next() != XmlPullParser.END_DOCUMENT) {
                when (parser.eventType) {
                    XmlPullParser.START_TAG -> {
                        if (bodyDepth == 0 && parser.name == "body") bodyDepth = parser.depth
                        else if (bodyDepth > 0 && parser.depth == bodyDepth + 1 && ++children > 1) return false
                    }
                    XmlPullParser.END_TAG -> if (bodyDepth > 0 && parser.depth == bodyDepth) return children == 1
                }
            }
            // Fragments without a body keep the existing first-container fallback.
            bodyDepth == 0
        }.getOrDefault(true)

        private data class OpenElement(val selector: EpubWritingStyles.Element, val contentStart: Int)

        private fun markCombinedText(markup: String, styles: EpubWritingStyles, mark: (String) -> String): String {
            val open = mutableListOf<OpenElement>()
            var previousTagEnd = 0
            var copied = 0
            return buildString {
                for (token in markupTag.findAll(markup)) {
                    val name = token.groupValues[2].lowercase()
                    val end = token.range.last + 1
                    if (token.groupValues[1] == "/") {
                        val index = open.indexOfLast { it.selector.tag == name }
                        val leaf = open.lastOrNull()
                        val finish = token.range.first
                        if (index >= 0 && index == open.lastIndex && leaf != null && name in combineTags &&
                            leaf.contentStart == previousTagEnd && leaf.contentStart < finish &&
                            styles.upright(leaf.selector, open.subList(0, index).map { it.selector })) {
                            append(markup, copied, leaf.contentStart)
                            append(mark(markup.substring(leaf.contentStart, finish)))
                            copied = finish
                        }
                        if (index >= 0) open.subList(index, open.size).clear()
                    } else if (name.isNotEmpty() && name !in voidTags && !token.value.endsWith("/>")) {
                        if (open.size >= 256) break
                        open.add(OpenElement(EpubWritingStyles.Element(name, markupAttributes(token.groupValues[3])), end))
                    }
                    previousTagEnd = end
                }
                append(markup, copied, markup.length)
            }
        }

        private data class LanguageChange(val ordinal: Int, val locale: Locale?)
        private val languageAttribute = Regex("""\s(?:xml:)?lang\s*=""", RegexOption.IGNORE_CASE)

        private fun attachLanguages(source: String, canonical: SpannableStringBuilder, chapterLocale: Locale?) {
            if (!languageAttribute.containsMatchIn(source) || source.contains("<seareader-language-", ignoreCase = true)) return
            val scopes = mutableListOf<Pair<String, Locale?>>()
            val changes = mutableListOf<LanguageChange>()
            var emitted = chapterLocale
            val marked = buildString {
                var cursor = 0
                fun emitText(end: Int) {
                    if (cursor == end) return
                    val locale = if (scopes.isEmpty()) chapterLocale else scopes.last().second
                    if (locale != emitted && (cursor until end).any { !source[it].isWhitespace() }) {
                        val tag = "seareader-language-${changes.size}"
                        changes.add(LanguageChange(changes.size, locale))
                        append("<$tag></$tag>")
                        emitted = locale
                    }
                    append(source, cursor, end)
                }
                for (match in markupTag.findAll(source)) {
                    emitText(match.range.first)
                    cursor = match.range.last + 1
                    append(match.value)
                    val name = match.groupValues[2].lowercase()
                    if (name.isEmpty()) continue
                    if (match.groupValues[1] == "/") {
                        val close = scopes.indexOfLast { it.first == name }
                        if (close >= 0) scopes.subList(close, scopes.size).clear()
                    } else if (name !in voidTags && !match.value.endsWith("/>")) {
                        if (scopes.size >= 256 || changes.size >= 16_384) return
                        val parent = if (scopes.isEmpty()) chapterLocale else scopes.last().second
                        val attributes = markupAttributes(match.groupValues[3])
                        val declared = attributes["xml:lang"] ?: attributes["lang"]
                        val language = if (name == "html" || name == "body" || declared == null) parent
                            else readingLocale(declared) ?: Locale.ROOT
                        scopes.add(name to language)
                    }
                }
                emitText(source.length)
            }
            if (changes.isEmpty()) return
            val parsed = Html.fromHtml(marked, Html.FROM_HTML_MODE_COMPACT, null) { opening, tag, output, _ ->
                if (opening && tag.startsWith("seareader-language-")) {
                    val change = tag.substringAfterLast('-').toIntOrNull()?.let(changes::getOrNull)
                    if (change != null) output.setSpan(change, output.length, output.length, Spanned.SPAN_MARK_MARK)
                }
            }
            if (parsed.toString() != canonical.toString()) return
            for (change in changes) {
                val offset = parsed.getSpanStart(change)
                if (offset >= 0) canonical.setSpan(change, offset, offset, Spanned.SPAN_MARK_MARK)
            }
        }

        private fun languageSpans(text: Spanned, leading: Int, length: Int, chapterLocale: Locale?): List<EpubLanguageSpan> {
            val end = leading + length
            val changes = text.getSpans(0, text.length, LanguageChange::class.java)
                .sortedWith(compareBy({ text.getSpanStart(it) }, LanguageChange::ordinal))
            var start = leading
            var current = chapterLocale
            return buildList {
                for (change in changes) {
                    val offset = text.getSpanStart(change).coerceIn(leading, end)
                    val locale = current
                    if (locale != null && start < offset) add(EpubLanguageSpan(start - leading, offset - leading, locale))
                    start = offset
                    current = change.locale
                }
                val locale = current
                if (locale != null && start < end) add(EpubLanguageSpan(start - leading, length, locale))
            }
        }

        private class RubyBoundary(val reading: String)

        private fun rubyReadings(group: EpubVerticalSpan, stops: List<RubyBoundary>,
                                 text: Spanned, leading: Int, plain: String): List<EpubVerticalSpan> {
            var cursor = group.start
            val spans = mutableListOf<EpubVerticalSpan>()
            for (stop in stops) {
                val next = minOf(text.getSpanStart(stop) - leading, plain.length)
                if (next > group.end) return listOf(group)
                var limit = next
                while (cursor < limit && plain[cursor].isWhitespace()) cursor++
                while (cursor < limit && plain[limit - 1].isWhitespace()) limit--
                // Consecutive rt elements without intervening bases share one reading.
                if (limit <= cursor) return listOf(group)
                if (stop.reading.isNotBlank()) spans.add(EpubVerticalSpan(cursor, limit, stop.reading))
                cursor = next
            }
            return spans
        }

        private fun parseBody(body: String, styles: EpubWritingStyles?, writing: EpubWriting,
                              chapterLocale: Locale? = null): ParsedBody {
            val ids = mutableListOf<String>()
            val descriptions = mutableMapOf<String, ArrayDeque<String>>()
            // Only opening tags with attributes can carry anchors or image sources.
            val marked = attributedTag.replace(body) { tag ->
                val name = tag.groupValues[1].lowercase()
                if (name.isEmpty()) return@replace tag.value
                if (name == "img") {
                    val attributes = attributeToken.findAll(tag.groupValues[2]).associate {
                        it.groupValues[1].lowercase() to Html.fromHtml(it.groups[2]?.value ?: it.groupValues[3],
                            Html.FROM_HTML_MODE_COMPACT).toString()
                    }
                    attributes["src"]?.let { source ->
                        descriptions.getOrPut(source) { ArrayDeque() }.addLast(attributes["alt"].orEmpty())
                    }
                }
                if (ids.size >= 16_384) return@replace tag.value
                val id = attributeToken.findAll(tag.groupValues[2]).firstOrNull {
                    it.groupValues[1] == "id" || it.groupValues[1] == "xml:id"
                } ?: return@replace tag.value
                val identifier = id.groups[2]?.value ?: id.groupValues[3]
                if (identifier.isEmpty() || identifier.length > 512) return@replace tag.value
                val token = "<a href=\"$anchorScheme${ids.size}\">&#8288;</a>"
                ids.add(Html.fromHtml(identifier, Html.FROM_HTML_MODE_COMPACT).toString())
                if (name in voidTags || tag.value.endsWith("/>")) token + tag.value
                else tag.value + token
            }
            val annotations = mutableListOf<Triple<String, String, String?>>()
            val rubyParts = mutableMapOf<Int, List<RubyBoundary>>()
            val boundaries = mutableListOf<RubyBoundary>()
            fun addVerticalSpan(base: String, reading: String?): String {
                if (annotations.size >= 8192) return base
                val start = "seareader-generated-vertical-start-${annotations.size}"
                val end = "seareader-generated-vertical-end-${annotations.size}"
                fun marker(name: String): String {
                    val ordinal = ids.size
                    ids.add(name)
                    return "<a href=\"$anchorScheme$ordinal\">&#8288;</a>"
                }
                annotations.add(Triple(start, end, reading))
                return marker(start) + base + marker(end)
            }
            fun markRuby(contents: String): String {
                val matches = annotation.toPattern().matcher(contents)
                if (!matches.find()) return contents
                if (annotations.size >= 8192) return matches.replaceAll("")
                val first = matches.group(1).orEmpty()
                if (!matches.find()) {
                    val reading = epubMarkupText(first)
                    val base = matches.replaceAll("")
                    return if (reading.isBlank()) base else addVerticalSpan(base, reading)
                }
                // Never split only a prefix of a group when the chapter reaches its
                // boundary budget. Keep the original grouped reading and page range.
                val remaining = 16_384 - boundaries.size
                var count = 2
                while (count <= remaining && matches.find()) count++
                matches.reset()
                if (count > remaining) {
                    val labels = buildString {
                        while (matches.find()) {
                            if (matches.start(1) == matches.end(1)) continue
                            if (isNotEmpty()) append(' ')
                            append(contents, matches.start(1), matches.end(1))
                        }
                    }
                    val reading = epubMarkupText(labels).trim()
                    val base = matches.replaceAll("")
                    return if (reading.isBlank()) base else addVerticalSpan(base, reading)
                }
                val parts = mutableListOf<RubyBoundary>()
                // Zero-width tags let Android decode entities and collapse whitespace
                // exactly as before, including spaces on both sides of an rt.
                val base = buildString {
                    var copied = 0
                    while (matches.find()) {
                        append(contents, copied, matches.start())
                        val tag = "seareader-ruby-${boundaries.size}"
                        val label = matches.group(1).orEmpty()
                        val stop = RubyBoundary(if (label.isBlank()) "" else epubMarkupText(label).trim())
                        boundaries.add(stop)
                        parts.add(stop)
                        append("<$tag></$tag>")
                        copied = matches.end()
                    }
                    append(contents, copied, contents.length)
                }
                val reading = parts.joinToString(" ") { it.reading }
                if (reading.isBlank()) return base
                rubyParts[annotations.size] = parts
                return addVerticalSpan(base, reading)
            }
            val source = if (styles != null && writing != EpubWriting.HORIZONTAL) {
                val ruby = rubyTag.replace(marked) { match ->
                    val contents = rubyFallback.replace(match.groupValues[1], "")
                    val annotated = markRuby(contents)
                    val opening = match.value.substring(0, checkNotNull(match.groups[1]).range.first - match.range.first)
                    if (languageAttribute.containsMatchIn(opening)) "$opening$annotated</ruby>" else annotated
                }
                markCombinedText(ruby, styles) { addVerticalSpan(it, null) }
            } else if (styles != null && (styles.hasEmphasis || inlineEmphasis.containsMatchIn(body))) {
                AuthoredEmphasisMarkup(styles).rewrite(marked)
            } else marked
            val text = SpannableStringBuilder(Html.fromHtml(source, Html.FROM_HTML_MODE_COMPACT, null) { opening, tag, output, _ ->
                if (opening && tag.startsWith("seareader-ruby-")) {
                    val stop = tag.substringAfterLast('-').toIntOrNull()?.let(boundaries::getOrNull)
                    if (stop != null) output.setSpan(stop, output.length, output.length, Spanned.SPAN_MARK_MARK)
                }
            })
            val paragraphs = styles?.let { EpubParagraphMarkup.create(body, it, writing) }
            paragraphs?.attach(source, text)
            if (styles != null) attachLanguages(source, text, chapterLocale)
            val spans = text.getSpans(0, text.length, URLSpan::class.java)
            val markerRanges = spans.mapNotNull { span ->
                val ordinal = span.url.takeIf { it.startsWith(anchorScheme) }?.removePrefix(anchorScheme)?.toIntOrNull()
                if (ordinal != null && ordinal in ids.indices && text.getSpanEnd(span) - text.getSpanStart(span) == 1 &&
                    text[text.getSpanStart(span)] == '\u2060') {
                    Triple(text.getSpanStart(span), text.getSpanEnd(span), ordinal)
                } else null
            }.sortedBy { it.first }
            val anchors = linkedMapOf<String, Int>()
            markerRanges.forEachIndexed { removed, (start, end, ordinal) ->
                anchors.putIfAbsent(ids[ordinal], start - removed)
                text.delete(start - removed, end - removed)
            }
            val full = text.toString()
            val leading = full.indexOfFirst { !it.isWhitespace() }.coerceAtLeast(0)
            val plain = full.trim()
            val links = text.getSpans(0, text.length, URLSpan::class.java).mapNotNull { span ->
                if (span.url.startsWith(anchorScheme)) return@mapNotNull null
                val start = (text.getSpanStart(span) - leading).coerceAtLeast(0)
                val end = (text.getSpanEnd(span) - leading).coerceAtMost(plain.length)
                if (start < end) MarkupLink(start, end, span.url) else null
            }.sortedBy(MarkupLink::start)
            val images = text.getSpans(0, text.length, ImageSpan::class.java)
                .sortedBy { text.getSpanStart(it) }.mapNotNull { span ->
                    val source = span.source ?: return@mapNotNull null
                    val start = text.getSpanStart(span) - leading
                    val end = text.getSpanEnd(span) - leading
                    if (start !in plain.indices || end != start + 1 || plain[start] != '\uFFFC') return@mapNotNull null
                    val alt = descriptions[source]?.removeFirstOrNull()?.takeIf { it.isNotBlank() } ?: "插图"
                    Illustration(start, source, alt, textLength = 1)
                }
            val offsets = anchors.mapValues { (_, offset) -> (offset - leading).coerceIn(0, plain.length) }
            // Keep the whole ruby protected at source page boundaries, as in older
            // books. Only the rendered readings split at individual rt boundaries.
            val paginationSpans = mutableListOf<EpubVerticalSpan>()
            val verticalSpans = mutableListOf<EpubVerticalSpan>()
            annotations.forEachIndexed { index, (begin, finish, reading) ->
                val start = offsets[begin] ?: return@forEachIndexed
                val end = offsets[finish] ?: return@forEachIndexed
                if (start >= end) return@forEachIndexed
                val group = EpubVerticalSpan(start, end, reading)
                paginationSpans.add(group)
                val parts = rubyParts[index]
                if (parts == null) verticalSpans.add(group)
                else verticalSpans.addAll(rubyReadings(group, parts, text, leading, plain))
            }
            val emphasis = text.getSpans(leading, leading + plain.length, StyleSpan::class.java).mapNotNull { span ->
                val start = (text.getSpanStart(span) - leading).coerceAtLeast(0)
                val end = (text.getSpanEnd(span) - leading).coerceAtMost(plain.length)
                if (start < end) Emphasis(start, end, span.style) else null
            }
            return ParsedBody(plain, links, offsets.filterKeys { !it.startsWith("seareader-generated-vertical-") },
                images, verticalSpans, paginationSpans, emphasis, paragraphs?.spans(text, leading, plain).orEmpty(),
                if (styles != null) languageSpans(text, leading, plain.length, chapterLocale)
                else emptyList())
        }

        private data class GlossaryPair(val term: String, val definition: String, val termId: String?, val definitionId: String?)

        private fun readGlossary(bytes: ByteArray, limit: Int): List<GlossaryPair> {
            val parser = xml(bytes)
            val entries = mutableListOf<GlossaryPair>()
            val scopes = ArrayDeque<Int>()
            val terms = mutableListOf<Pair<String, String?>>()
            val definition = StringBuilder()
            var firstDefinitionId: String? = null
            var listDepth: Int? = null
            val whitespace = Regex("\\s+")
            fun finishGroup() {
                if (definition.isNotBlank()) {
                    val body = definition.toString()
                    for ((term, id) in terms.take(limit - entries.size)) {
                        entries.add(GlossaryPair(term, body, id, firstDefinitionId))
                    }
                }
                terms.clear()
                definition.setLength(0)
                firstDefinitionId = null
            }
            fun readField(maximum: Int): String {
                val depth = parser.depth
                val text = StringBuilder()
                while (parser.next() != XmlPullParser.END_DOCUMENT) {
                    if (parser.eventType == XmlPullParser.END_TAG && parser.depth == depth) break
                    if (parser.eventType == XmlPullParser.TEXT && text.length < maximum) {
                        text.append(parser.text.take(maximum - text.length))
                    }
                }
                return text.toString().replace(whitespace, " ").trim()
            }
            while (entries.size < limit && parser.next() != XmlPullParser.END_DOCUMENT) {
                if (parser.eventType == XmlPullParser.START_TAG) {
                    val semantic = parser.getAttributeValue(epubNamespace, "type") ?: parser.attribute("type")
                    val role = parser.attribute("role")
                    if ("glossary" in semantic.orEmpty().split(whitespace) || "doc-glossary" in role.orEmpty().split(whitespace)) {
                        scopes.addLast(parser.depth)
                    }
                    val depth = listDepth
                    if (depth == null && scopes.isNotEmpty() && parser.name == "dl") {
                        listDepth = parser.depth
                    } else if (depth != null && parser.depth == depth + 1) {
                        when (parser.name) {
                            "dt" -> {
                                if (definition.isNotEmpty()) finishGroup()
                                val id = parser.attribute("id")
                                val term = readField(256)
                                if (term.isNotEmpty() && terms.size < limit - entries.size) terms.add(term to id)
                            }
                            "dd" -> {
                                if (definition.isEmpty()) firstDefinitionId = parser.attribute("id")
                                val text = readField(8192 - definition.length)
                                if (text.isNotEmpty()) {
                                    if (definition.isNotEmpty()) definition.append('\n')
                                    definition.append(text.take(8192 - definition.length))
                                }
                            }
                        }
                    }
                }
                if (parser.eventType == XmlPullParser.END_TAG) {
                    if (parser.depth == listDepth) {
                        finishGroup()
                        listDepth = null
                    }
                    if (scopes.lastOrNull() == parser.depth) scopes.removeLast()
                }
            }
            return entries
        }

        private enum class FootnoteStyle(val createSpan: () -> CharacterStyle) {
            BOLD({ StyleSpan(Typeface.BOLD) }), ITALIC({ StyleSpan(Typeface.ITALIC) }),
            UNDERLINE(::UnderlineSpan), STRIKE(::StrikethroughSpan)
        }

        private val footnoteStyles = mapOf(
            "b" to FootnoteStyle.BOLD, "strong" to FootnoteStyle.BOLD,
            "i" to FootnoteStyle.ITALIC, "em" to FootnoteStyle.ITALIC, "cite" to FootnoteStyle.ITALIC,
            "dfn" to FootnoteStyle.ITALIC, "var" to FootnoteStyle.ITALIC,
            "u" to FootnoteStyle.UNDERLINE, "ins" to FootnoteStyle.UNDERLINE,
            "s" to FootnoteStyle.STRIKE, "strike" to FootnoteStyle.STRIKE, "del" to FootnoteStyle.STRIKE
        )
        private data class FootnoteStyleScope(val depth: Int, val start: Int, val style: FootnoteStyle)

        private fun readFootnotes(bytes: ByteArray, requested: Set<String>): Map<String, SpannedString> {
            val found = linkedMapOf<String, SpannedString>()
            val parser = xml(bytes)
            var active: String? = null
            var depth = 0
            val note = SpannableStringBuilder()
            val styles = ArrayDeque<FootnoteStyleScope>()
            while (parser.next() != XmlPullParser.END_DOCUMENT) {
                when (parser.eventType) {
                    XmlPullParser.START_TAG -> {
                        if (active == null) {
                            val id = parser.attribute("id")
                            if (id !in requested) continue
                            val semantic = parser.getAttributeValue(epubNamespace, "type").orEmpty().split(Regex("\\s+"))
                            if (semantic.none { it in setOf("footnote", "endnote", "rearnote") } &&
                                parser.attribute("role") != "doc-footnote") continue
                            active = id
                            depth = parser.depth
                            note.clear()
                            note.clearSpans()
                        }
                        val style = footnoteStyles[parser.name.lowercase(Locale.ROOT)]
                        if (style != null && note.length < 8192 && styles.none { it.style == style }) {
                            styles.addLast(FootnoteStyleScope(parser.depth, note.length, style))
                        }
                    }
                    XmlPullParser.TEXT -> if (active != null && note.length < 8192) {
                        val source = parser.text
                        note.append(source, 0, minOf(source.length, 8192 - note.length))
                    }
                    XmlPullParser.END_TAG -> {
                        val id = active ?: continue
                        if (styles.lastOrNull()?.depth == parser.depth) {
                            val scope = styles.removeLast()
                            if (scope.start < note.length) {
                                note.setSpan(scope.style.createSpan(), scope.start, note.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                            }
                        }
                        if (parser.depth == depth) {
                            val content = note.trim()
                            if (content.isNotEmpty()) found.putIfAbsent(id, SpannedString(content))
                            active = null
                        } else if (parser.name in listOf("p", "li", "br") && note.isNotEmpty() && note.length < 8192) {
                            note.append('\n')
                        }
                    }
                }
            }
            return found
        }

        private fun bookLink(base: String, href: String): Pair<String, String?>? = runCatching {
            val uri = URI(href)
            val path = uri.path.orEmpty()
            require(!uri.isAbsolute && uri.authority == null && !path.startsWith('/') && !path.contains('\\') && !path.contains('\u0000'))
            val target = if (path.isEmpty()) base else resolve(base, href)
            target to uri.fragment
        }.getOrNull()

        private data class SeriesMeta(val id: String?, val property: String?, val refines: String?, val value: String)

        fun seriesMetadata(zip: ZipFile): List<EpubSeries> {
            val parser = xml(zip.readEntry(packageName(zip), 4 * 1024 * 1024))
            var metadataDepth = 0
            var enteredMetadata = false
            val authors = linkedSetOf<String>()
            val properties = mutableListOf<SeriesMeta>()
            val legacy = mutableMapOf<String, String>()
            visit(parser) {
                if (it.depth <= metadataDepth) metadataDepth = 0
                if (!enteredMetadata && it.name == "metadata" && it.depth == 2) {
                    metadataDepth = it.depth
                    enteredMetadata = true
                }
                if (metadataDepth == 0 || it.depth != metadataDepth + 1) return@visit
                if (it.name == "creator" && it.namespace == "http://purl.org/dc/elements/1.1/" && authors.size < 4) {
                    normalizeSeriesText(it.nextText(), 128).takeIf(String::isNotEmpty)?.let(authors::add)
                    return@visit
                }
                if (it.name != "meta") return@visit
                val name = it.attribute("name")
                val content = it.attribute("content")
                if (name != null && content != null) legacy.putIfAbsent(name, content)
                val property = it.attribute("property") ?: return@visit
                val id = it.attribute("id")
                val refines = it.attribute("refines")
                properties.add(SeriesMeta(id, property, refines, it.nextText()))
            }
            val author = authors.joinToString(", ")
            fun folded(value: String) = Normalizer.normalize(value, Normalizer.Form.NFKC).uppercase(Locale.ROOT)
            fun key(name: String) = "name:${folded(name)}\n${folded(author)}"
            val refinements = properties.groupBy(SeriesMeta::refines)
            val series = properties.mapNotNull { meta ->
                if (meta.property != "belongs-to-collection" || meta.refines != null || meta.id.isNullOrBlank()) return@mapNotNull null
                val details = refinements["#" + meta.id].orEmpty()
                fun property(name: String) = details.firstOrNull { it.property == name }?.value.orEmpty()
                if (!property("collection-type").trim().equals("series", ignoreCase = true)) return@mapNotNull null
                val name = normalizeSeriesText(meta.value).ifEmpty { return@mapNotNull null }
                val identifier = normalizeSeriesText(property("dcterms:identifier"))
                val seriesKey = if (identifier.isEmpty()) key(name) else "id:" + Normalizer.normalize(identifier, Normalizer.Form.NFC)
                EpubSeries(seriesKey, name, author, seriesPosition(property("group-position"), calibre = false))
            }
            if (series.isEmpty()) {
                val name = normalizeSeriesText(legacy["calibre:series"].orEmpty()).ifEmpty { return emptyList() }
                return listOf(EpubSeries(key(name), name, author, seriesPosition(legacy["calibre:series_index"].orEmpty(), calibre = true)))
            }
            return series.groupBy(EpubSeries::key).values.map { matches ->
                val first = matches.first()
                if (matches.all { it.position == first.position }) first else first.copy(position = null)
            }
        }

        private fun normalizeSeriesText(value: String, limit: Int = 512) = value.trim().split(Regex("[\\s\\p{Z}]+"))
            .joinToString(" ").take(limit).trimEnd()

        private fun seriesPosition(raw: String, calibre: Boolean): EpubSeries.Position? {
            val value = raw.trim()
            if (value.length !in 1..96) return null
            val parts = value.split('.')
            if (parts.any { it.isEmpty() || it.any { digit -> digit !in '0'..'9' } }) return null
            val first = parts.first().toUIntOrNull()?.toString() ?: return null
            val key = first.padStart(10, '0')
            if (parts.size == 1) return EpubSeries.Position(first, key)
            if (calibre) {
                if (parts.size != 2) return null
                val fraction = parts[1].trimEnd('0')
                return if (fraction.isEmpty()) EpubSeries.Position(first, key)
                    else EpubSeries.Position("$first.$fraction", "$key.D$fraction")
            }
            val subdivisions = parts.drop(1).map { it.toUIntOrNull()?.toString() ?: return null }
            return EpubSeries.Position(
                (listOf(first) + subdivisions).joinToString("."),
                "$key.H" + subdivisions.joinToString(".") { it.padStart(10, '0') }
            )
        }

        fun coverThumbnail(zip: ZipFile): Bitmap? {
            val packageName = packageName(zip)
            val packageXML = xml(zip.readEntry(packageName, 4 * 1024 * 1024))
            val images = mutableMapOf<String, String>()
            var coverID: String? = null
            var legacyCoverID: String? = null
            visit(packageXML) { parser ->
                when (parser.name) {
                    "item" -> {
                        val id = parser.attribute("id")
                        val path = parser.attribute("href")
                        if (id != null && path != null && parser.attribute("media-type") in coverTypes) {
                            images[id] = path
                            if ("cover-image" in parser.attribute("properties").orEmpty().split(Regex("\\s+"))) coverID = id
                        }
                    }
                    "meta" -> if (parser.attribute("name") == "cover") legacyCoverID = parser.attribute("content")
                }
            }
            return listOfNotNull(coverID, legacyCoverID).firstNotNullOfOrNull { id ->
                images[id]?.let { path ->
                    runCatching {
                        val bytes = zip.readEntry(resolve(packageName, path), 6 * 1024 * 1024)
                        decodeCoverThumbnail(bytes)
                    }.getOrNull()
                }
            }
        }

        private val coverTypes = setOf("image/jpeg", "image/png", "image/webp", "image/gif")

        private fun xml(bytes: ByteArray): XmlPullParser = Xml.newPullParser().apply {
            setFeature(XmlPullParser.FEATURE_PROCESS_NAMESPACES, true)
            setFeature(XmlPullParser.FEATURE_PROCESS_DOCDECL, false)
            setInput(bytes.inputStream(), null)
        }

        private fun visit(parser: XmlPullParser, handle: (XmlPullParser) -> Unit) {
            while (parser.next() != XmlPullParser.END_DOCUMENT) {
                if (parser.eventType == XmlPullParser.START_TAG) handle(parser)
            }
        }

        private fun XmlPullParser.attribute(name: String): String? = getAttributeValue(null, name)

        private fun resolve(base: String, path: String): String {
            val relative = URI(path)
            require(!relative.isAbsolute && relative.authority == null) { "EPUB 正文必须来自书内资源" }
            val resolved = URI(null, null, "/$base", null).resolve(relative).normalize().path.removePrefix("/")
            require(resolved.split('/').none { it == ".." }) { "EPUB 资源路径无效" }
            return resolved
        }


    }
}

internal fun decodeCoverThumbnail(bytes: ByteArray, maximumPixels: Int = 256): Bitmap? {
    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
    if (bounds.outWidth !in 1..32_000 || bounds.outHeight !in 1..32_000 ||
        bounds.outWidth.toLong() * bounds.outHeight > 64_000_000) return null
    val largest = maxOf(bounds.outWidth, bounds.outHeight)
    val options = BitmapFactory.Options().apply { inSampleSize = Integer.highestOneBit(maxOf(1, largest / maximumPixels)) }
    return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
}

internal fun ZipFile.readEntry(path: String, limit: Int): ByteArray {
    val entry = getEntry(path) ?: throw DocumentReadFailure(R.string.archive_missing_resource)
    if (entry.size !in 0..limit.toLong()) throw DocumentReadFailure(R.string.archive_limit)
    return getInputStream(entry).use { source ->
        val bytes = ByteArray(entry.size.toInt())
        var offset = 0
        while (offset < bytes.size) {
            val count = source.read(bytes, offset, bytes.size - offset)
            if (count <= 0) throw DocumentReadFailure(R.string.archive_damaged)
            offset += count
        }
        if (source.read() != -1) throw DocumentReadFailure(R.string.archive_damaged)
        bytes
    }
}

internal fun textPageEnd(text: String, start: Int): Int {
    if (text.length - start <= 1300) return text.length
    val limit = start + 1300
    for (candidate in limit downTo start + 651) {
        if (text[candidate] == '\n') return candidate + 1
    }
    return if (text[limit].isLowSurrogate()) limit - 1 else limit
}

internal fun paginateText(text: String): List<String> {
    val pages = mutableListOf<String>()
    var start = 0
    while (text.length - start > 1300) {
        val end = textPageEnd(text, start)
        pages.add(text.substring(start, end))
        start = end
    }
    pages.add(text.substring(start))
    return pages
}


private fun paginateVerticalText(text: String, spans: List<EpubVerticalSpan>): List<String> {
    if (spans.isEmpty()) return paginateText(text)
    val ranges = mutableListOf<EpubVerticalSpan>()
    for (span in spans.sortedBy { it.start }) {
        val last = ranges.lastOrNull()
        if (last != null && span.start < last.end) {
            ranges[ranges.lastIndex] = last.copy(end = maxOf(last.end, span.end))
        } else {
            ranges.add(span)
        }
    }
    val protectedRuns = ranges.filter { it.end - it.start <= 1300 }
    val pages = mutableListOf<String>()
    var start = 0
    var runIndex = 0
    while (text.length - start > 1300) {
        var end = textPageEnd(text, start)
        while (runIndex < protectedRuns.size && protectedRuns[runIndex].end <= end) runIndex++
        val run = protectedRuns.getOrNull(runIndex)
        if (run != null && run.start < end) end = if (run.start > start) run.start else run.end
        pages.add(text.substring(start, end))
        start = end
    }
    pages.add(text.substring(start))
    return pages
}
