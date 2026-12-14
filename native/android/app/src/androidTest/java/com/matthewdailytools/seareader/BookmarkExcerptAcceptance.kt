package com.matthewdailytools.seareader

import java.util.UUID

/** Scroll Ledger's first two lines share a displayed page. Later lines exercise UTF-16 boundaries. */
internal fun bookmarkExcerptText(): ByteArray {
    val ledger = (0 until 340).joinToString("\n") { "T${it.toString().padStart(6, '0')}" }
    return (ledger + "\n\n  \u2066🌊\u2069  港\t口\n" + "x".repeat(71) + "🌊\n" + "z".repeat(69) + "👋🏽 bay\n" +
        " ".repeat(260) + "Beyond the scan limit\n${UUID.randomUUID()}").toByteArray()
}

internal fun bookmarkExcerptChapter(path: String, bytes: ByteArray): ByteArray {
    if (path != "EPUB/chapter-1.xhtml") return bytes
    val xhtml = bytes.decodeToString()
    val body = "<p>E000000</p><p>E000001</p><p>${"x".repeat(2600)}</p>"
    return (xhtml.substringBefore("<body>") + "<body><div id=\"opening\">$body</div></body>" +
        xhtml.substringAfter("</body>")).toByteArray()
}

internal fun seedBookmarkExcerpts(library: Library, book: Book, first: String, second: String): List<PageMark> =
    NativeDocument.open(library.file(book), book).use { doc ->
        if (doc is Epub) {
            check(doc.continuesChapter(1))
            val across = PageMark(0, "", doc.text(0).length - 4)
            check(doc.bookmarkExcerpt(across) == "x".repeat(72) + "…")
            val end = checkNotNull(doc.pageAtChapterStart(1)) - 1
            check(doc.bookmarkExcerpt(PageMark(end, "", doc.text(end).length)) == null)
            check(doc.bookmarkExcerpt(PageMark(0, "", doc.text(0).length + 1)) == null)
        } else {
            val source = checkNotNull(doc.plainTextSource)
            fun excerpt(offset: Int): String? = doc.bookmarkExcerpt(PageMark(checkNotNull(doc.pageAtOffset(offset)), "", offset))
            check(excerpt(source.indexOf("\n\n")) == "🌊 港 口")
            check(excerpt(source.indexOf("🌊") + 1) == "🌊 港 口")
            check(excerpt(source.indexOf('x')) == "x".repeat(71) + "…")
            check(excerpt(source.indexOf('z')) == "z".repeat(69) + "…")
            check(excerpt(source.indexOf("🏽")) == "👋🏽 bay")
            check(excerpt(source.indexOf(" ".repeat(260))) == null)
            check(excerpt(source.length) == null)
        }
        val body = checkNotNull(doc.text(0))
        val marks = listOf(first, second).mapIndexed { slot, line ->
            val offset = body.indexOf(line)
            check(offset >= 0 && (doc is Epub || offset == slot * 8))
            val mark = PageMark(0, "", offset, slot)
            check(doc.bookmarkExcerpt(mark) == line)
            check(doc.bookmarkExcerpt(mark.copy(bookmarked = false, note = "Page note")) == null)
            library.saveMark(book.id, mark.page, mark.note, mark.sourceOffset, mark.slot)
            mark
        }
        check(library.marks(book.id) == marks)
        marks
    }
