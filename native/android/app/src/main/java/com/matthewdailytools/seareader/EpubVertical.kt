package com.matthewdailytools.seareader

import android.icu.text.BreakIterator
import android.text.Html
import android.text.TextUtils
import java.util.Locale

internal enum class EpubWriting(val css: String) {
    HORIZONTAL("horizontal-tb"), RIGHT("vertical-rl"), LEFT("vertical-lr");

    companion object {
        fun parse(value: String?) = when (value?.trim()?.lowercase()) {
            "vertical-rl", "sideways-rl", "tb-rl", "tb" -> RIGHT
            "vertical-lr", "sideways-lr", "tb-lr" -> LEFT
            "horizontal-tb", "lr-tb", "rl-tb" -> HORIZONTAL
            else -> null
        }
    }
}

internal data class EpubVerticalSpan(val start: Int, val end: Int, val ruby: String? = null)

internal class EpubWritingStyles(stylesheets: List<String>) {
    constructor(css: String) : this(listOf(css))

    private sealed interface CssBlock {
        data object Group : CssBlock
        data object Ignored : CssBlock
        data class Rule(val selectors: String, val bodyStart: Int) : CssBlock
    }

    private val rules = stylesheets.asSequence()
        .flatMap { screenRules(it.removePrefix("\uFEFF").replace(cssComments, " ")) }
        .take(2048).toList()

    private fun screenRules(css: String): Sequence<Pair<String, String>> = sequence {
        val blocks = mutableListOf<CssBlock>(CssBlock.Group)
        var preludeStart = 0
        var functionDepth = 0
        for (token in cssTokens.findAll(css)) {
            val symbol = token.value
            if (symbol == "(") {
                functionDepth++
                continue
            }
            if (symbol == ")" && functionDepth > 0) {
                functionDepth--
                continue
            }
            if (functionDepth > 0) continue
            val end = token.range.last + 1
            when (symbol) {
                "{" -> {
                    val prelude = css.substring(preludeStart, token.range.first).trim()
                    val block = when (blocks.last()) {
                        CssBlock.Group -> when {
                            !prelude.startsWith('@') -> CssBlock.Rule(prelude, end)
                            screenMedia(prelude) -> CssBlock.Group
                            else -> CssBlock.Ignored
                        }
                        is CssBlock.Rule -> {
                            blocks[blocks.lastIndex] = CssBlock.Ignored
                            CssBlock.Ignored
                        }
                        CssBlock.Ignored -> CssBlock.Ignored
                    }
                    blocks.add(block)
                    preludeStart = end
                }
                "}" -> {
                    val block = if (blocks.size > 1) blocks.removeAt(blocks.lastIndex) else null
                    if (block is CssBlock.Rule) {
                        val body = css.substring(block.bodyStart, token.range.first)
                        for (selector in block.selectors.split(',')) yield(selector.trim() to body)
                    }
                    preludeStart = end
                }
                ";" -> if (blocks.last() == CssBlock.Group) preludeStart = end
            }
        }
    }

    private fun screenMedia(prelude: String): Boolean {
        val parts = prelude.lowercase().split(whitespace, limit = 2)
        if (parts.size != 2 || parts[0] != "@media") return false
        return matchesScreenMedia(parts[1])
    }

    fun writing(element: Element, ancestors: List<Element>): EpubWriting? =
        value(element, ancestors, writingNames) { EpubWriting.parse(it) }

    val hasParagraphDirection: Boolean get() = rules.any { (_, declarations) -> paragraphDirectionDeclaration.containsMatchIn(declarations) }

    fun paragraphDirection(element: Element, ancestors: List<Element>,
                           inherited: EpubParagraphDirection): EpubParagraphDirection =
        value(element, ancestors, directionNames) {
            when (it) {
                "rtl" -> EpubParagraphDirection.RTL
                "ltr", "initial" -> EpubParagraphDirection.LTR
                "inherit", "unset" -> inherited
                else -> null
            }
        } ?: when (element.attributes["dir"]?.trim()?.lowercase()) {
            "rtl" -> EpubParagraphDirection.RTL
            "ltr" -> EpubParagraphDirection.LTR
            "auto" -> EpubParagraphDirection.AUTO
            else -> inherited
        }

    fun upright(element: Element, ancestors: List<Element>): Boolean =
        value(element, ancestors, combineNames) {
            when (it) {
                "all", "horizontal" -> true
                "none" -> false
                else -> null
            }
        } == true

    data class Element(val tag: String, val attributes: Map<String, String>) {
        val classes = attributes["class"].orEmpty().split(whitespace).toSet()
    }

    private data class Compound(val tag: String, val classes: List<String>, val ids: List<String>) {
        // Selectors are limited to 256 characters, so each specificity tier fits below the next.
        val rank = ids.size * 1_000_000 + classes.size * 1_000 + if (tag.isNotEmpty()) 1 else 0

        fun matches(element: Element): Boolean =
            (tag.isEmpty() || element.tag == tag) &&
                ids.all { it == element.attributes["id"] } && element.classes.containsAll(classes)
    }

    private data class Selector(val compounds: List<Compound>, val children: List<Boolean>) {
        val rank = compounds.sumOf { it.rank }

        fun matches(element: Element, ancestors: List<Element>): Boolean {
            if (!compounds.last().matches(element)) return false
            if (compounds.size == 1) return true
            val last = ancestors.lastIndex
            if (last < 0) return false
            var previous = BooleanArray(ancestors.size) { compounds[0].matches(ancestors[it]) }
            for (index in 1 until compounds.lastIndex) {
                var ancestorMatches = false
                val next = BooleanArray(ancestors.size)
                for (ancestor in 1..last) {
                    ancestorMatches = ancestorMatches || previous[ancestor - 1]
                    val connected = if (children[index - 1]) previous[ancestor - 1] else ancestorMatches
                    next[ancestor] = connected && compounds[index].matches(ancestors[ancestor])
                }
                previous = next
            }
            return if (children.last()) previous[last] else previous.any { it }
        }
    }

    private data class EmphasisValue(val enabled: Boolean?, val important: Boolean)

    private val parsedRules by lazy {
        rules.mapNotNull { (selector, declarations) -> parseSelector(selector)?.let { it to declarations } }
    }

    private val emphasisRules by lazy {
        parsedRules.asReversed().mapNotNull { (selector, declarations) ->
            val bold = emphasisDeclaration(declarations, "font-weight", ::parseBold)
            val italic = emphasisDeclaration(declarations, "font-style", ::parseItalic)
            if (bold == null && italic == null) return@mapNotNull null
            Triple(selector, bold, italic)
        }.sortedByDescending { it.first.rank }
    }

    val hasEmphasis: Boolean get() = emphasisRules.isNotEmpty()

    fun emphasis(element: Element, ancestors: List<Element>, inheritedBold: Boolean,
                 inheritedItalic: Boolean): Pair<Boolean?, Boolean?> {
        val inline = element.attributes["style"]
        val inlineBold = emphasisDeclaration(inline, "font-weight", ::parseBold)
        val inlineItalic = emphasisDeclaration(inline, "font-style", ::parseItalic)
        var bold = inlineBold
        var italic = inlineItalic
        for ((selector, weight, slant) in emphasisRules) {
            if (bold?.important == true && italic?.important == true) break
            val applyWeight = weight != null && (bold == null || weight.important && !bold.important)
            val applySlant = slant != null && (italic == null || slant.important && !italic.important)
            if ((applyWeight || applySlant) && selector.matches(element, ancestors)) {
                if (applyWeight) bold = weight
                if (applySlant) italic = slant
            }
        }
        return bold?.let { it.enabled ?: inheritedBold } to italic?.let { it.enabled ?: inheritedItalic }
    }

    private fun declarationClauses(css: String): List<String> = buildList {
        var start = 0
        var depth = 0
        for (token in cssTokens.findAll(css)) {
            when (token.value) {
                "(" -> depth++
                ")" -> depth = (depth - 1).coerceAtLeast(0)
                ";" -> if (depth == 0) {
                    add(css.substring(start, token.range.first))
                    start = token.range.last + 1
                }
            }
        }
        add(css.substring(start))
    }

    private fun emphasisDeclaration(style: String?, name: String, parse: (String?) -> Boolean?): EmphasisValue? {
        var selected: EmphasisValue? = null
        for (clause in declarationClauses(style.orEmpty())) {
            if (!clause.substringBefore(':').trim().equals(name, ignoreCase = true)) continue
            val raw = clause.substringAfter(':', "").trim().lowercase()
            val priority = importantSuffix.find(raw)
            val content = if (priority == null) raw else raw.substring(0, priority.range.first).trim()
            val value = when (content) {
                "inherit", "unset" -> null
                "initial" -> false
                else -> parse(content) ?: continue
            }
            if (priority != null || selected?.important != true) selected = EmphasisValue(value, priority != null)
        }
        return selected
    }

    private fun parseSelector(source: String): Selector? {
        if (source.isEmpty() || source.length > 256) return null
        val compounds = mutableListOf<Compound>()
        val children = mutableListOf<Boolean>()
        var direct = false
        for (part in source.replace(">", " > ").trim().split(whitespace)) {
            if (part == ">") {
                if (direct || compounds.isEmpty()) return null
                direct = true
                continue
            }
            val match = compoundSelector.matchEntire(part) ?: return null
            val qualifiers = qualifier.findAll(match.groupValues[2]).toList()
            if (compounds.size >= 16) return null
            if (compounds.isNotEmpty()) children.add(direct)
            compounds.add(Compound(match.groupValues[1].lowercase().removePrefix("*"),
                qualifiers.filter { it.groupValues[1] == "." }.map { it.groupValues[2] },
                qualifiers.filter { it.groupValues[1] == "#" }.map { it.groupValues[2] }))
            direct = false
        }
        return if (direct || compounds.isEmpty()) null else Selector(compounds, children)
    }

    private fun parseBold(weight: String?): Boolean? = when (weight) {
        "bold" -> true
        "normal" -> false
        else -> weight?.toIntOrNull()?.takeIf { it in 1..1000 }?.let { it >= 600 }
    }

    private fun parseItalic(slant: String?): Boolean? = when (slant) {
        "italic", "oblique" -> true
        "normal" -> false
        else -> null
    }

    private data class LayoutDeclaration<T>(val value: T, val important: Boolean)

    private fun <T> layoutDeclaration(style: String?, names: Set<String>, parse: (String) -> T?): LayoutDeclaration<T>? {
        var best: LayoutDeclaration<T>? = null
        for (clause in declarationClauses(style.orEmpty())) {
            if (clause.substringBefore(':').trim().lowercase() !in names) continue
            val raw = clause.substringAfter(':', "").trim().lowercase()
            val priority = importantSuffix.find(raw)
            val content = if (priority == null) raw else raw.substring(0, priority.range.first).trim()
            val value = parse(content) ?: continue
            if (priority != null || best?.important != true) best = LayoutDeclaration(value, priority != null)
        }
        return best
    }

    private fun <T> value(element: Element, ancestors: List<Element>, names: Set<String>, parse: (String) -> T?): T? {
        val inline = layoutDeclaration(element.attributes["style"], names, parse)
        if (inline?.important == true) return inline.value
        var best = inline
        var bestRank = Int.MAX_VALUE
        for ((selector, style) in parsedRules) {
            if (!selector.matches(element, ancestors)) continue
            val candidate = layoutDeclaration(style, names, parse) ?: continue
            if (best == null || (candidate.important && !best.important) ||
                (candidate.important == best.important && selector.rank >= bestRank)) {
                best = candidate
                bestRank = selector.rank
            }
        }
        return best?.value
    }

    companion object {
        private val cssTokens = Regex("""["](?:\\.|[^"\\])*["]|'(?:\\.|[^'\\])*'|\\.|[{}();]""")
        private val cssComments = Regex("""/\*[\s\S]*?\*/""")
        private val whitespace = Regex("""\s+""")

        private val compoundSelector = Regex("""([a-zA-Z][\w-]*|\*)?((?:[.#][\w-]+)*)""")
        private val qualifier = Regex("""([.#])([\w-]+)""")
        private val importantSuffix = Regex("""!\s*important$""")
        private val writingNames = setOf("writing-mode", "-epub-writing-mode", "-webkit-writing-mode")
        private val directionNames = setOf("direction")
        private val paragraphDirectionDeclaration = Regex("(?:^|;)\\s*direction\\s*:", RegexOption.IGNORE_CASE)
        private val combineNames = setOf("text-combine-upright", "-epub-text-combine", "-webkit-text-combine",
            "-epub-text-combine-horizontal")

        fun matchesScreenMedia(query: String?): Boolean {
            val media = query.orEmpty().trim()
            if (media.isEmpty()) return true
            return media.lowercase().split(',').any { item ->
                when (item.trim().split(whitespace).joinToString(" ")) {
                    "screen", "all", "only screen", "only all", "not print" -> true
                    else -> false
                }
            }
        }
    }
}

internal const val VERTICAL_READING_ANCHOR = "seareader-reading-anchor"

internal const val VERTICAL_PUBLICATION_ORIGIN = "https://seareader-publication.invalid"

internal data class EpubVerticalNote(
    val start: Int, val end: Int, val anchor: TextNoteAnchor, val label: String
)

internal fun verticalPublicationBodyHTML(
    text: String, spans: List<EpubVerticalSpan>, links: List<EpubInlineLink>, images: List<NativeDocument.Illustration>,
    imageURL: (String) -> String, marks: List<TextHighlight> = emptyList(),
    searchMatches: List<TextHighlight> = emptyList(), paged: Boolean = false, chapterBreaks: Set<Int> = emptySet(),
    scrollAnchor: Int? = null, linkGeneration: Long? = null, inspectImages: Boolean = false,
    notes: List<EpubVerticalNote> = emptyList(), languages: List<EpubLanguageSpan> = emptyList(), languageTag: String? = null
): String {
    val boundaries = sortedSetOf(0, text.length)
    boundaries.addAll(chapterBreaks)
    val specificLanguages = languages.filter { it.locale.toLanguageTag() != languageTag }
    val mixedLanguages = languages.firstOrNull()?.let { first -> languages.any { it.locale != first.locale } } == true
    specificLanguages.forEach {
        boundaries.add(it.start)
        boundaries.add(it.end)
    }
    val anchorStart = scrollAnchor?.takeIf { it > 0 && it in text.indices }?.let { offset ->
        val graphemes = BreakIterator.getCharacterInstance(Locale.ROOT).apply { setText(text) }
        val start = if (graphemes.isBoundary(offset)) offset else graphemes.preceding(offset)
        boundaries.add(start)
        boundaries.add(graphemes.following(start))
        start
    }
    spans.forEach { boundaries.add(it.start); boundaries.add(it.end) }
    links.forEach { boundaries.add(it.start); boundaries.add(it.end) }
    notes.forEach { boundaries.add(it.start); boundaries.add(it.end) }
    images.forEach { boundaries.add(it.offset); boundaries.add(it.offset + 1) }
    val visibleMarks = marks.filter { it.matches(text) }
    visibleMarks.forEach { boundaries.add(it.start); boundaries.add(it.end) }
    val visibleSearch = searchMatches.filter { it.matches(text) }
    visibleSearch.forEach { boundaries.add(it.start); boundaries.add(it.end) }
    val groupedUpright = spans.filter { span ->
        span.ruby == null && (paged || boundaries.higher(span.start)?.let { it < span.end } == true) &&
            spans.none { it.ruby != null && it.start < span.end && it.end > span.start }
    }
    val content = buildString {
        var languageIndex = 0
        for ((start, end) in boundaries.zipWithNext()) {
            while (languageIndex < specificLanguages.size && specificLanguages[languageIndex].end <= start) languageIndex++
            val language = specificLanguages.getOrNull(languageIndex)?.takeIf { start >= it.start }
                ?.locale?.toLanguageTag()?.let { " lang=\"${TextUtils.htmlEncode(it)}\"" }.orEmpty()
            if (start in chapterBreaks) append("<br>")
            val anchor = if (start == anchorStart) " id=\"$VERTICAL_READING_ANCHOR\"" else ""
            val group = groupedUpright.firstOrNull { start in it.start until it.end }
            if (group?.start == start) {
                append("<span class=\"upright-group\"")
                if (paged) append(" data-atomic-source=\"").append(start).append('"')
                // Thumbnails have JavaScript disabled and use an approximate fit for the run.
                val count = text.codePointCount(group.start, group.end)
                val thumbnailScale = 1.0 / maxOf(1.0, count * 0.6)
                append("><span class=\"upright-run\" style=\"--upright-scale:").append(thumbnailScale).append("\">")
            }
            val ruby = spans.firstOrNull { it.ruby != null && start >= it.start && start < it.end }
            if (ruby?.start == start) {
                append("<ruby")
                if (paged) append(" data-atomic-source=\"").append(start).append('"')
                append('>')
            }
            val imageIndex = images.indexOfFirst { it.offset == start }
            val image = images.getOrNull(imageIndex)
            if (image != null) {
                if (inspectImages) {
                    append("<a href=\"").append(VERTICAL_PUBLICATION_ORIGIN).append("/vertical-illustration/")
                    if (linkGeneration != null) append(linkGeneration).append('/')
                    append(imageIndex).append("\">")
                }
                append("<img").append(anchor).append(language).append(" data-source=\"").append(start).append("\" src=\"")
                    .append(TextUtils.htmlEncode(imageURL(image.resource)))
                    .append("\" alt=\"").append(TextUtils.htmlEncode(image.description)).append("\">")
                if (inspectImages) append("</a>")
            } else {
                val link = links.indexOfFirst { start in it.start until it.end }
                val note = if (link < 0) notes.indexOfFirst { start in it.start until it.end } else -1
                if (link >= 0) {
                    append("<a href=\"").append(VERTICAL_PUBLICATION_ORIGIN).append("/vertical-link/")
                    if (linkGeneration != null) append(linkGeneration).append('/')
                    append(link).append('"').append(language).append('>')
                } else if (note >= 0) {
                    val target = notes[note]
                    append("<a class=\"reader-note")
                    if (target.anchor.mark.noteOnly) append(" reader-note-unpainted")
                    append("\" aria-label=\"").append(TextUtils.htmlEncode(target.label))
                        .append("\" href=\"").append(VERTICAL_PUBLICATION_ORIGIN).append("/vertical-note/")
                    if (linkGeneration != null) append(linkGeneration).append('/')
                    append(note).append("\">")
                }
                val upright = group == null && spans.any { it.ruby == null && start in it.start until it.end }
                val spokenText = TextUtils.htmlEncode(text.substring(start, end))
                append("<span").append(anchor).append(language).append(" data-source=\"").append(start).append('"')
                if (mixedLanguages && language.isNotEmpty() && link < 0 && note < 0 && group == null &&
                    ruby == null && !upright && spokenText.isNotBlank()) {
                    // Older WebView merges inline static text and applies a single locale to the result.
                    append(" tabindex=\"-1\" role=\"group\" aria-label=\"").append(spokenText).append('"')
                }
                val background = visibleMarks.lastOrNull {
                    it.style != PdfMarkStyle.UNDERLINE && start in it.start until it.end
                }?.style
                val underlined = visibleMarks.any { it.style == PdfMarkStyle.UNDERLINE && start in it.start until it.end }
                val classes = listOfNotNull(
                    "upright".takeIf { upright },
                    "mark".takeIf { background != null || underlined },
                    background?.let { "mark-${it.exchangeName}" },
                    "mark-underline".takeIf { underlined },
                    "search".takeIf { visibleSearch.any { match -> start in match.start until match.end } }
                )
                if (classes.isNotEmpty()) append(" class=\"").append(classes.joinToString(" ")).append('"')
                append('>').append(spokenText).append("</span>")
                if (link >= 0 || note >= 0) append("</a>")
            }
            if (ruby?.end == end) append("<rt>").append(TextUtils.htmlEncode(ruby.ruby.orEmpty())).append("</rt></ruby>")
            if (group?.end == end) append("</span></span>")
        }
    }
    return if (scrollAnchor != null) "<div class=\"vertical-scroll\"><main class=\"vertical-book\">$content</main></div>"
    else content
}

internal fun verticalPublicationHTML(
    text: String, writing: EpubWriting, spans: List<EpubVerticalSpan>, links: List<EpubInlineLink>,
    images: List<NativeDocument.Illustration>, imageURL: (String) -> String, ink: String, paper: String, linkColor: String,
    font: String, size: Int, spacing: Int, margin: Int, bold: Boolean, marks: List<TextHighlight> = emptyList(),
    searchMatches: List<TextHighlight> = emptyList(), paged: Boolean = false, chapterBreaks: Set<Int> = emptySet(),
    scrollAnchor: Int? = null, inspectImages: Boolean = false, notes: List<EpubVerticalNote> = emptyList(),
    languageTag: String? = null, languages: List<EpubLanguageSpan> = emptyList()
): String {
    val markup = verticalPublicationBodyHTML(text, spans, links, images, imageURL, marks, searchMatches, paged,
        chapterBreaks, scrollAnchor, inspectImages = inspectImages, notes = notes, languages = languages, languageTag = languageTag)
    val authoredScroll = scrollAnchor != null
    // A vertical body propagates its writing mode to the window. Keep the scrolling element in physical LTR coordinates.
    val rootWriting = if (authoredScroll) "writing-mode:horizontal-tb; direction:ltr;" else "writing-mode:${writing.css};"
    val bodyPadding = if (authoredScroll) 0 else margin
    val horizontalOverflow = if (authoredScroll) "hidden" else "auto"
    val bookStyle = if (authoredScroll) """
        .vertical-scroll { position:absolute; top:0; right:0; bottom:0; left:0;
                           overflow-x:auto; overflow-y:hidden; white-space:nowrap; }
        .vertical-book { display:inline-block; vertical-align:top; height:100%; box-sizing:border-box;
                         padding:${margin}px; writing-mode:${writing.css}; direction:ltr; white-space:pre-wrap; }
    """.trimIndent() else ""
    return """
        <!doctype html><html${languageTag?.let { " lang=\"${TextUtils.htmlEncode(it)}\"" }.orEmpty()}><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src https://seareader-publication.invalid; style-src 'unsafe-inline'; form-action 'none'">
        <style>
        html { height:100%; overflow-y:hidden; overflow-x:$horizontalOverflow; $rootWriting ${verticalThemeProperties(ink, paper, linkColor)} }
        body { height:100%; box-sizing:border-box; padding:${bodyPadding}px; margin:0; background:var(--paper); color:var(--ink);
               font-family:$font; font-size:${size}px; line-height:${size + spacing}px; font-weight:${if (bold) 700 else 400};
               white-space:pre-wrap; overflow-wrap:anywhere; }
        $bookStyle
        .upright { text-combine-upright:all; }
        .upright-group { display:inline-block; position:relative; writing-mode:horizontal-tb; width:1em; height:1em;
                         line-height:1; vertical-align:middle; white-space:nowrap; }
        .upright-run { position:absolute; left:50%; top:0; font-size:0.8em;
                       transform:translateX(-50%) scaleX(var(--upright-scale,1)); }
        .mark-amber { background:var(--mark); }
        .mark-mint { background:var(--mark-mint); }
        .mark-lavender { background:var(--mark-lavender); }
        .mark-underline { text-decoration-line:underline; text-underline-position:under; }
        .search { background:var(--search);
                  text-decoration: underline; }
        rt { user-select:none; }
        ${if (paged) "ruby { white-space:nowrap; }" else ""}
        a { color:var(--link); text-decoration:underline; }
        .reader-note { color:inherit; text-decoration:none; }
        .reader-note-unpainted { text-decoration-line:underline; text-decoration-style:dotted; text-underline-position:under; }
        img { object-fit:contain; max-height:75vh; max-width:60vw; max-inline-size:75vh; max-block-size:60vw; }
        </style></head><body>$markup</body></html>
    """.trimIndent()
}

internal fun verticalThemeProperties(ink: String, paper: String, link: String): String {
    val dark = ink.equals("#f3eadb", ignoreCase = true)
    val amber = if (dark) "#715524" else "#ffe394"
    val mint = if (dark) "#2e594d" else "#b8e8d2"
    val lavender = if (dark) "#50446f" else "#ded0f7"
    val search = if (dark) "#565946" else "#d0e2d8"
    return "--ink:$ink; --paper:$paper; --link:$link; --mark:$amber; --mark-mint:$mint; " +
        "--mark-lavender:$lavender; --search:$search;"
}

/** Keeps an authored horizontal run inside its vertical character cell without shrinking its height. */
internal val verticalFitUprightGroupsScript = """
    (() => {
        for (const run of document.querySelectorAll('.upright-run')) {
            const width = run.offsetWidth;
            if (width > 0) {
                const available = run.parentElement.getBoundingClientRect().width;
                run.style.setProperty('--upright-scale', Math.min(1, available / width));
            }
        }
    })()
""".trimIndent()

/** Gets screen starts from the same generated DOM and logical padding used for reading. */
internal val verticalScreenStartsScript = """
    (() => {
        const style = getComputedStyle(document.body);
        const viewport = document.documentElement.clientWidth;
        if (!viewport) return null;
        const padding = parseFloat(style.paddingLeft) + parseFloat(style.paddingRight);
        const leading = Math.max(0, parseFloat(style.lineHeight) - parseFloat(style.fontSize));
        const available = Math.max(1, viewport - padding - leading);
        const inline = document.documentElement.clientHeight - parseFloat(style.paddingTop) - parseFloat(style.paddingBottom);
        const stops = [0];
        let left = Infinity;
        let right = -Infinity;
        const range = document.createRange();
        const handled = new Set();
        let mark;
        try { mark = new RegExp('\\p{Mark}', 'u'); }
        catch (_) { mark = /[\u0300-\u036f\u3099\u309a\ufe00-\ufe0f]/; }
        const segmenter = typeof Intl.Segmenter === 'function'
            ? new Intl.Segmenter(undefined, {granularity: 'grapheme'}) : null;

        function consider(rect, offset) {
            if (!rect.width || !rect.height) return;
            const span = Math.max(right, rect.right) - Math.min(left, rect.left);
            if (left !== Infinity && span > available + 0.5 && offset > stops[stops.length - 1]) {
                stops.push(offset);
                left = Infinity;
                right = -Infinity;
            }
            left = Math.min(left, rect.left);
            right = Math.max(right, rect.right);
        }

        function clusterEnd(text, start) {
            const first = text.codePointAt(start);
            let end = start + (first > 0xffff ? 2 : 1);
            const next = text.codePointAt(end);
            if (first >= 0x1f1e6 && first <= 0x1f1ff && next >= 0x1f1e6 && next <= 0x1f1ff) end += 2;
            let join = first === 0x200d;
            while (end < text.length) {
                const code = text.codePointAt(end);
                const part = String.fromCodePoint(code);
                const extend = mark.test(part) || code === 0x200d ||
                    (code >= 0x1f3fb && code <= 0x1f3ff) || (code >= 0xe0100 && code <= 0xe01ef);
                if (!extend && !join) break;
                join = code === 0x200d;
                end += part.length;
            }
            return end;
        }

        for (const span of document.querySelectorAll('[data-source]')) {
            const start = Number(span.dataset.source);
            const atomic = span.closest('[data-atomic-source]');
            if (atomic) {
                if (!handled.has(atomic)) {
                    handled.add(atomic);
                    const bounds = atomic.getBoundingClientRect();
                    if (bounds.height > inline + 0.5 || bounds.width > available + 0.5) return null;
                    consider(bounds, Number(atomic.dataset.atomicSource));
                }
            } else if (span.tagName === 'IMG') {
                consider(span.getBoundingClientRect(), start);
            } else {
                const node = span.firstChild;
                if (!node || node.nodeType !== Node.TEXT_NODE) continue;
                const rect = (index, end) => {
                    range.setStart(node, index);
                    range.setEnd(node, end);
                    return range.getBoundingClientRect();
                };
                let clusterStart = 0;
                const ends = [];
                const flush = () => {
                    if (!ends.length) return;
                    const end = ends[ends.length - 1];
                    const bounds = rect(clusterStart, end);
                    if (Math.max(right, bounds.right) - Math.min(left, bounds.left) <= available + 0.5) {
                        if (!/^\s+${'$'}/.test(node.data.substring(clusterStart, end))) consider(bounds, start + clusterStart);
                    } else {
                        let index = clusterStart;
                        for (const next of ends) {
                            if (!/^\s+${'$'}/.test(node.data.substring(index, next))) consider(rect(index, next), start + index);
                            index = next;
                        }
                    }
                    clusterStart = end;
                    ends.length = 0;
                };
                if (segmenter) {
                    for (const part of segmenter.segment(node.data)) {
                        ends.push(part.index + part.segment.length);
                        if (ends.length === 64) flush();
                    }
                } else {
                    for (let index = 0; index < node.length;) {
                        index = clusterEnd(node.data, index);
                        ends.push(index);
                        if (ends.length === 64) flush();
                    }
                }
                flush();
            }
        }
        return stops;
    })()
""".trimIndent()

internal fun epubMarkupText(value: String) = Html.fromHtml(value, Html.FROM_HTML_MODE_COMPACT).toString()


internal val verticalVisibleOffsetScript = """
    (() => {
        const style = getComputedStyle(document.querySelector('.vertical-book') || document.body);
        const rtl = style.writingMode === 'vertical-rl';
        const viewport = window.visualViewport ||
            {offsetLeft: 0, offsetTop: 0, width: window.innerWidth, height: window.innerHeight};
        const inset = Math.min(parseFloat(style.paddingLeft) || 0, viewport.width * 0.2);
        const left = viewport.offsetLeft + inset;
        const right = viewport.offsetLeft + viewport.width - inset;
        const top = viewport.offsetTop;
        const bottom = top + viewport.height;
        const range = document.createRange();
        let bestEdge = Infinity;
        let bestOffset = null;
        function consider(rect, offset) {
            if (!rect.width || !rect.height || rect.bottom <= top || rect.top >= bottom ||
                rect.left < left - 1 || rect.right > right + 1) return;
            const edge = rtl ? right - rect.right : rect.left - left;
            if (edge + 1 < bestEdge || (Math.abs(edge - bestEdge) <= 1 && offset < bestOffset)) {
                bestEdge = edge;
                bestOffset = offset;
            }
        }
        for (const span of document.querySelectorAll('[data-source]')) {
            const start = Number(span.dataset.source);
            const bounds = span.getBoundingClientRect();
            if (bounds.right <= left || bounds.left >= right) continue;
            if (span.tagName === 'IMG') {
                consider(bounds, start);
                continue;
            }
            const node = span.firstChild;
            if (!node || node.nodeType !== Node.TEXT_NODE) continue;
            for (let index = 0; index < node.length;) {
                const code = node.data.codePointAt(index);
                const width = code > 0xFFFF ? 2 : 1;
                if (!/\s/u.test(node.data[index])) {
                    range.setStart(node, index);
                    range.setEnd(node, index + width);
                    consider(range.getBoundingClientRect(), start + index);
                }
                index += width;
            }
        }
        return bestOffset;
    })()
""".trimIndent()

internal fun verticalRestoreOffsetScript(offset: Int) = """
    (() => {
        const nodes = document.querySelectorAll('[data-source]');
        let span;
        for (const node of nodes) {
            if (Number(node.dataset.source) > $offset) break;
            span = node;
        }
        if (!span) return;
        let rect = span.getBoundingClientRect();
        const text = span.firstChild;
        if (text && text.nodeType === Node.TEXT_NODE && text.length > 0) {
            const index = Math.min($offset - Number(span.dataset.source), text.length - 1);
            const range = document.createRange();
            range.setStart(text, index);
            range.setEnd(text, index + 1);
            rect = range.getBoundingClientRect();
        }
        const style = getComputedStyle(document.body);
        const viewport = window.visualViewport ||
            {offsetLeft: 0, offsetTop: 0, width: window.innerWidth, height: window.innerHeight};
        const inset = Math.min(parseFloat(style.paddingLeft) || 0, viewport.width * 0.2);
        const edge = style.writingMode === 'vertical-rl'
            ? rect.right - (viewport.offsetLeft + viewport.width - inset)
            : rect.left - (viewport.offsetLeft + inset);
        return edge / viewport.width;
    })()
""".trimIndent()

internal fun verticalRestoreAuthoredAnchorScript(rightToLeft: Boolean, restoreEnd: Boolean) = """
    (() => {
        const scroller = document.querySelector('.vertical-scroll');
        if (!scroller) return;
        const anchor = document.getElementById('$VERTICAL_READING_ANCHOR');
        if ($restoreEnd) {
            scroller.scrollLeft = ${if (rightToLeft) "0" else "scroller.scrollWidth"};
        } else if (anchor) {
            const rect = anchor.getBoundingClientRect();
            scroller.scrollLeft += (rect.left + rect.right) / 2
                - (scroller.getBoundingClientRect().left + scroller.clientWidth / 2);
        } else {
            scroller.scrollLeft = ${if (rightToLeft) "scroller.scrollWidth" else "0"};
        }
        function reportColumnScroll() {
            if (!scroller.clientWidth || !scroller.clientHeight) return;
            const left = scroller.scrollLeft;
            const maximum = scroller.scrollWidth - scroller.clientWidth;
            SeaReaderColumnScroll.didScroll(left > 1, left + 1 < maximum);
        }
        scroller.addEventListener('scroll', reportColumnScroll);
        scroller.addEventListener('load', reportColumnScroll, true);
        window.addEventListener('resize', reportColumnScroll);
        reportColumnScroll();
    })()
""".trimIndent()

// A fling may have moved the columns after the last bridge callback. Reject stale taps,
// and take the pending leading-column sample in the same layout pass as the edge check.
internal fun verticalConfirmEndScript(rightToLeft: Boolean, sampleAnchor: Boolean) = """
    (() => {
        const host = document.querySelector('.vertical-scroll');
        if (!host || !host.clientWidth || !host.clientHeight) return null;
        const remaining = ${if (rightToLeft) "host.scrollLeft" else "host.scrollWidth - host.clientWidth - host.scrollLeft"};
        if (remaining > 1) return null;
        const leading = ${if (sampleAnchor) verticalVisibleOffsetScript else "null"};
        return Number.isInteger(leading) ? leading : -1;
    })()
""".trimIndent()


internal val verticalSelectionScript = """
    (() => {
        const selection = document.getSelection();
        if (!selection || selection.isCollapsed || !selection.rangeCount) return null;
        const range = selection.getRangeAt(0);
        let start = null, end = null;
        for (const span of document.querySelectorAll('span[data-source]')) {
            const text = span.firstChild;
            if (!text || text.nodeType !== Node.TEXT_NODE || !range.intersectsNode(text)) continue;
            const lower = range.startContainer === text ? range.startOffset : 0;
            const upper = range.endContainer === text ? range.endOffset : text.length;
            if (lower >= upper) continue;
            const offset = Number(span.dataset.source);
            if (start === null) start = offset + lower;
            end = offset + upper;
        }
        return start === null || end <= start ? null : [start, end];
    })()
""".trimIndent()
