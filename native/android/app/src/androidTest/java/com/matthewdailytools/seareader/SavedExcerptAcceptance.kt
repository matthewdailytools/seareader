package com.matthewdailytools.seareader

import android.app.Instrumentation
import android.content.Context
import android.graphics.RectF
import android.os.Build
import android.os.LocaleList
import java.util.UUID

/** Expected values are independent of the app's annotation formatter. */
internal data class SavedExcerptSample(
    val kind: String, val language: String, val file: String, val bytes: ByteArray,
    val pages: String, val note: String, val author: String = "李 海"
) {
    val title = "Lantern Archive · $kind"
    val copyLabel = when (language) {
        "zh-Hans" -> "复制摘录"
        "ja" -> "抜粋をコピー"
        else -> "Copy Excerpt"
    }

    fun expected(quote: String): String {
        val source = when (language) {
            "zh-Hans" -> "作者：$author" to "第 $pages 页"
            "ja" -> "著者：$author" to "第 $pages ページ"
            else -> "Author: $author" to "Page $pages"
        }
        return listOf(title, source.first.takeIf { author.isNotEmpty() }, source.second, quote, note)
            .filterNotNull().filter(String::isNotEmpty).joinToString("\n\n")
    }

    fun seed(library: Library, book: Book): String {
        check(library.editBookDetails(book.id, title, author))
        return when (kind) {
            "PAGE" -> {
                library.saveMark(book.id, 0, "", 0)
                library.saveMark(book.id, 0, note, "Plain bookmark\n".length, slot = 1)
                ""
            }
            "TXT" -> NativeDocument.open(library.file(book), book).use { doc ->
                val offset = checkNotNull(doc.sourceOffset(1))
                val parts = doc.textHighlightSegments(offset - 7, offset + 11)
                check(parts.map { it.page } == listOf(0, 1))
                library.saveTextSelectionNote(book.id, parts, note, null)
                checkNotNull(doc.plainTextSource).substring(offset - 7, offset + 11)
            }
            "EPUB" -> NativeDocument.open(library.file(book), book).use { doc ->
                val text = checkNotNull(doc.text(0))
                val quote = "English opening marker."
                val start = text.indexOf(quote)
                check(start >= 0)
                library.saveHighlight(book.id, 0, start, start + quote.length, text)
                quote
            }
            "FIXED", "PDF" -> {
                val quote = "The Tide Ledger"
                library.savePdfHighlight(book.id, PdfHighlight(1, quote, listOf(RectF(.27f, .08f, .53f, .12f)), note))
                quote
            }
            else -> error("Unexpected sample $kind")
        }
    }
}

internal fun Instrumentation.forEachSavedExcerpt(verify: (SavedExcerptSample) -> Unit) {
    fun asset(path: String) = context.assets.open(path).use { it.readBytes() }
    val samples = listOf(
        SavedExcerptSample("TXT", "zh-Hans", "Excerpt.txt", ("harbor".repeat(950) + UUID.randomUUID()).toByteArray(),
            "1–2", "跨页笔记 🌊\nالسطر الثاني"),
        SavedExcerptSample("EPUB", "en", "Excerpt.epub", asset("multilingual/en.epub"), "1", "", author = ""),
        SavedExcerptSample("FIXED", "ja", "Fixed excerpt.epub", asset("mobile-fixed-epub.epub"), "2", "固定ページのメモ"),
        SavedExcerptSample("PDF", "en", "Excerpt.pdf", asset("harbor-notes.pdf"), "2", ""),
        SavedExcerptSample("PAGE", "en", "Page note.txt", "Plain bookmark\nBookmark source ${UUID.randomUUID()}".toByteArray(),
            "1", "Bookmark note · 舊書籤")
    )
    val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
    val previous = settings.getString("app_language", null)
    val manager = if (Build.VERSION.SDK_INT >= 33) targetContext.getSystemService(android.app.LocaleManager::class.java) else null
    val locales = if (Build.VERSION.SDK_INT >= 33) manager?.applicationLocales else null
    try {
        for (sample in samples) {
            if (Build.VERSION.SDK_INT >= 33) {
                checkNotNull(manager).applicationLocales = LocaleList.forLanguageTags(sample.language)
            } else check(settings.edit().putString("app_language", sample.language).commit())
            verify(sample)
        }
    } finally {
        if (Build.VERSION.SDK_INT >= 33) checkNotNull(manager).applicationLocales = checkNotNull(locales)
        else check(settings.edit().putString("app_language", previous).commit())
    }
}
