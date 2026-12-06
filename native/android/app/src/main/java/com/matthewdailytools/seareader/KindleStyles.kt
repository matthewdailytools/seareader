package com.matthewdailytools.seareader

private val htmlToken = Regex("""(?s)<!--.*?-->|<(/?)([a-zA-Z][\w:-]*)\b((?:"[^"]*"|'[^']*'|[^'">])*)>""")
private val cssNode = Regex("""(?is)<style\b((?:"[^"]*"|'[^']*'|[^'">])*)>(.*?)</style\s*>|<link\b((?:"[^"]*"|'[^']*'|[^'">])*)>""")
private val head = Regex("""(?is)<head\b[^>]*>(.*?)</head\s*>""")
private val inlineStyle = Regex("""(?i)\sstyle\s*=""")
private val attribute = Regex("""\s([\w:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))""")
private val emptyTags = setOf("area", "base", "br", "col", "hr", "img", "input", "link", "meta",
    "param", "source", "track", "wbr")
private val boldTags = setOf("b", "strong")
private val italicTags = setOf("i", "em")

private fun attributes(markup: String): Map<String, String> = attribute.findAll(markup).associate { match ->
    match.groupValues[1].lowercase() to (match.groups[2] ?: match.groups[3] ?: match.groups[4])!!.value
}

internal fun kindleEmphasisStyles(markup: String, stylesheets: List<String>): EpubWritingStyles? =
    if (stylesheets.isNotEmpty() || inlineStyle.containsMatchIn(markup)) EpubWritingStyles(stylesheets) else null

internal fun kindleStylesheets(markup: String, flow: (Int) -> String?): List<String> {
    val header = head.find(markup)?.groupValues?.get(1) ?: return emptyList()
    return buildList {
        var activeNodes = 0
        var remaining = 1024 * 1024
        for (node in cssNode.findAll(header)) {
            val style = node.groups[2]?.value
            val attrs = attributes(node.groupValues[if (style != null) 1 else 3])
            if (!EpubWritingStyles.matchesScreenMedia(attrs["media"])) continue
            if (activeNodes == 16) break
            activeNodes++
            val source = style ?: run {
                val href = attrs["href"]?.lowercase()?.takeIf { it.startsWith("kindle:flow:") }
                val index = href?.removePrefix("kindle:flow:")?.substringBefore('?')?.toIntOrNull(32)
                if (index != null && attrs["rel"].equals("stylesheet", true)) flow(index) else null
            }
            if (source != null && source.length + 1 <= remaining) {
                // Keep repeated references in order and parse each sheet independently.
                add(source)
                remaining -= source.length + 1
            }
        }
    }
}

private data class EmphasisTag(val element: EpubWritingStyles.Element, val bold: Boolean, val italic: Boolean)

/** Convert authored emphasis to the native HTML reader's supported inline tags. */
internal class AuthoredEmphasisMarkup(private val styles: EpubWritingStyles) {
    // Each fragment is parsed separately, but a directory anchor can fall inside an open element.
    private val stack = mutableListOf<EmphasisTag>()
    private var enabled = true

    fun seedDocument(markup: String) {
        var root = ""
        for (tag in htmlToken.findAll(markup)) {
            if (tag.groupValues[1].isNotEmpty()) continue
            when (tag.groupValues[2].lowercase()) {
                "html" -> root = tag.value
                "body" -> {
                    rewrite(root + tag.value)
                    return
                }
            }
        }
    }

    fun rewrite(markup: String): String {
        if (!enabled) return markup
        var cursor = 0
        return buildString {
            fun appendText(end: Int) {
                if (end <= cursor) return
                val active = stack.lastOrNull()
                if (active?.bold == true) append("<b>")
                if (active?.italic == true) append("<i>")
                append(markup, cursor, end)
                if (active?.italic == true) append("</i>")
                if (active?.bold == true) append("</b>")
            }

            for (token in htmlToken.findAll(markup)) {
                appendText(token.range.first)
                cursor = token.range.last + 1
                val name = token.groupValues[2].lowercase()
                if (name in boldTags || name in italicTags) {
                    append("<").append(token.groupValues[1]).append("span").append(token.groupValues[3]).append(">")
                } else append(token.value)
                if (name.isEmpty()) continue
                if (token.groupValues[1] == "/") {
                    val start = stack.indexOfLast { it.element.tag == name }
                    if (start >= 0) stack.subList(start, stack.size).clear()
                } else if (name !in emptyTags && !token.value.endsWith("/>")) {
                    if (stack.size >= 256) {
                        enabled = false
                        stack.clear()
                        return markup
                    }
                    val element = EpubWritingStyles.Element(name, attributes(token.groupValues[3]))
                    val parent = stack.lastOrNull()
                    val (bold, italic) = styles.emphasis(element, stack.map { it.element },
                        inheritedBold = parent?.bold == true, inheritedItalic = parent?.italic == true)
                    stack.add(EmphasisTag(element, bold ?: (name in boldTags || parent?.bold == true),
                        italic ?: (name in italicTags || parent?.italic == true)))
                }
            }
            appendText(markup.length)
        }
    }
}
