package com.matthewdailytools.seareader

import android.content.Context

internal data class AnnotationExcerpt(
    val page: Int,
    val offset: Int,
    val quote: String = "",
    val note: String = "",
    val lastPage: Int = page
) {
    fun location(context: Context): String {
        val pages = if (page == lastPage) "${page + 1}" else "${page + 1}–${lastPage + 1}"
        return context.getString(R.string.annotation_export_page, pages)
    }

    fun shareText(context: Context, book: Book): String =
        annotationCitationText(context, book, location(context), quote, note)
}

internal fun annotationCitationText(context: Context, book: Book, location: String, quote: String, note: String = ""): String =
    listOf(book.title, author(context, book), location, quote, note).filter(String::isNotEmpty).joinToString("\n\n")

internal fun HighlightEntry.annotationExcerpt() =
    AnnotationExcerpt(start.page, start.start, quote, note, lastPage = end.page)

internal fun annotationMarkdown(context: Context, book: Book, excerpts: List<AnnotationExcerpt>): String = buildString {
    fun heading(value: String) {
        for (character in value) {
            if (character in "!\"#\$%&'()*+,-./:;<=>?@[\\]^`_{|}~") append('\\')
            append(if (character == '\r' || character == '\n') ' ' else character)
        }
    }

    fun literal(label: Int, value: String) {
        if (value.isEmpty()) return
        val text = value.replace("\r\n", "\n").replace('\r', '\n')
        var longest = 2
        var count = 0
        for (character in text) {
            count = if (character == '`') count + 1 else 0
            longest = maxOf(longest, count)
        }
        val fence = "`".repeat(longest + 1)
        append("\n### ").appendLine(context.getString(label)).appendLine()
        appendLine(fence).append(text)
        if (!text.endsWith('\n')) appendLine()
        appendLine(fence)
    }

    append("# ")
    heading(book.title)
    appendLine()
    author(context, book).takeIf(String::isNotEmpty)?.let {
        appendLine()
        heading(it)
        appendLine()
    }
    for (excerpt in excerpts.sortedWith(compareBy(AnnotationExcerpt::page, AnnotationExcerpt::offset))) {
        append("\n## ")
        heading(excerpt.location(context))
        appendLine()
        literal(R.string.annotation_excerpt, excerpt.quote)
        literal(R.string.annotation_note, excerpt.note)
    }
}

internal fun annotationFilename(context: Context, title: String): String {
    val stem = buildString {
        title.codePoints().limit(60).forEach { code ->
            if (Character.isISOControl(code) || code in intArrayOf('/'.code, '\\'.code, ':'.code)) append('_')
            else appendCodePoint(code)
        }
    }.trim { it.isWhitespace() || it == '.' }
    val suffix = context.getString(R.string.annotation_filename)
    return if (stem.isEmpty()) "$suffix.md" else "$stem - $suffix.md"
}

private fun author(context: Context, book: Book): String =
    if (book.author.isBlank()) "" else context.getString(R.string.annotation_author, book.author)
