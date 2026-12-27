package com.matthewdailytools.seareader

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.graphics.Bitmap
import android.graphics.RectF
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import android.util.AtomicFile
import org.json.JSONArray
import java.io.File
import java.io.FilterInputStream
import java.io.InputStream
import java.io.InputStreamReader
import java.nio.ByteBuffer
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import android.os.Build
import java.nio.file.Files
import java.nio.file.LinkOption.NOFOLLOW_LINKS
import java.nio.file.StandardCopyOption.ATOMIC_MOVE
import java.nio.file.StandardCopyOption.REPLACE_EXISTING
import java.nio.CharBuffer
import java.nio.charset.Charset
import java.security.DigestInputStream
import java.security.MessageDigest
import java.util.UUID
import java.text.Normalizer
import java.util.Locale

internal const val MAX_IMPORT_BYTES = 512L * 1024 * 1024

internal data class MeasuredFolio(val number: Int, val total: Int)

// Only a completed layout for this exact reading position describes a screen page.
// Reflowable books also have a block index which must not become a percentage.
internal fun Book.measuredFolio(encoded: String?): MeasuredFolio? {
    val values = encoded?.split(',')?.map { it.toIntOrNull() ?: return null } ?: return null
    val matches = when (format) {
        "TXT" -> values.size == 3 && values[0] == (sourceOffset ?: if (page == 0) 0 else return null)
        "EPUB" -> values.size == 4 && values[0] == page && values[1] == (sourceOffset ?: 0)
        else -> false
    }
    if (!matches) return null
    val number = values[values.lastIndex - 1]
    val total = values.last()
    return if (number in 1..total) MeasuredFolio(number, total) else null
}

data class Book(
    val id: String, val title: String, val format: String, val imported: Long,
    val opened: Long, val page: Int, val favorite: Boolean, val author: String, val sourceOffset: Int? = null, val finished: Long? = null,
    val isRereading: Boolean = false, val completedRereads: Int = 0, val wantToRead: Boolean? = null, val textEncodingOverride: String? = null,
    val hiddenFromContinue: Boolean = false, val keepVerticalRunsTogether: Boolean = false,
    val readingPageCount: Int? = null, val originalTitle: String? = null, val authorEdited: Boolean = false,
    val readingLayoutOverride: String? = null, val cloudOriginalOwner: String? = null, val cloudProgressOwner: String? = null
) {
    val isWantToRead get() = finished == null && wantToRead == true
    val eligibleForResume get() = finished == null || isRereading
    val showsInContinue get() = eligibleForResume && !hiddenFromContinue

    internal fun originalAvailableTo(account: String) = cloudOriginalOwner == null || cloudOriginalOwner == account
    internal fun progressAvailableTo(account: String) = cloudProgressOwner == null || cloudProgressOwner == account

    fun matchesShelfSearch(query: String): Boolean {
        if (query.isEmpty()) return true
        val term = shelfSearchKey(query)
        return shelfSearchKey(title).contains(term, ignoreCase = true) ||
            shelfSearchKey(author).contains(term, ignoreCase = true) ||
            originalTitle?.let { shelfSearchKey(it).contains(term, ignoreCase = true) } == true
    }
}

internal fun shelfSearchKey(value: String): String {
    if (value.all { it.code < 128 }) return value
    val decomposed = Normalizer.normalize(value, Normalizer.Form.NFD)
    val folded = StringBuilder(decomposed.length)
    var followsLatin = false
    var offset = 0
    while (offset < decomposed.length) {
        val point = decomposed.codePointAt(offset)
        val kind = Character.getType(point)
        val combining = kind == Character.NON_SPACING_MARK.toInt() ||
            kind == Character.COMBINING_SPACING_MARK.toInt() || kind == Character.ENCLOSING_MARK.toInt()
        // Preserve marks in non-Latin writing systems, such as Japanese dakuten.
        if (!combining) followsLatin = Character.UnicodeScript.of(point) == Character.UnicodeScript.LATIN
        if (!combining || !followsLatin) folded.appendCodePoint(point)
        offset += Character.charCount(point)
    }
    return Normalizer.normalize(folded, Normalizer.Form.NFC)
}

data class TextHighlight(val page: Int, val start: Int, val end: Int, val quote: String,
                         val style: PdfMarkStyle = PdfMarkStyle.AMBER, val noteOnly: Boolean = false) {
    internal val exchangeStyle: String get() = if (noteOnly) "none" else style.exchangeName

    fun matches(text: String): Boolean =
        start >= 0 && end > start && end <= text.length && text.substring(start, end) == quote

    internal fun hasSameTextRange(other: TextHighlight): Boolean =
        page == other.page && start == other.start && end == other.end && quote == other.quote
}

internal fun List<TextHighlight>.matchesTextRanges(other: List<TextHighlight>): Boolean =
    size == other.size && indices.all { this[it].hasSameTextRange(other[it]) }

internal data class TextNoteAnchor(val mark: TextHighlight, val groupId: String?)

internal sealed interface SelectionAnnotation {
    val quote: String
    val note: String
    val style: PdfMarkStyle
    val noteOnly: Boolean
}

internal data class HighlightEntry(val segments: List<TextHighlight>, val groupId: String? = null,
                                   override val note: String = "") : SelectionAnnotation {
    val start: TextHighlight get() = segments.first()
    val end: TextHighlight get() = segments.last()
    override val quote: String get() = segments.joinToString("") { it.quote }
    override val style: PdfMarkStyle get() = start.style
    override val noteOnly: Boolean get() = start.noteOnly

    companion object {
        fun fromSegments(segments: List<TextHighlight>, note: String): HighlightEntry {
            val first = segments.first()
            val last = segments.last()
            val group = if (segments.size == 1) null else "${first.page}:${first.start}:${last.page}:${last.end}"
            return HighlightEntry(segments, group, note)
        }
    }
}

internal fun NativeDocument.textHighlightSegments(start: Int, end: Int): List<TextHighlight> {
    if (start < 0 || end <= start) return emptyList()
    val first = pageAtOffset(start) ?: return emptyList()
    val last = pageAtOffset(end - 1) ?: return emptyList()
    val segments = ArrayList<TextHighlight>()
    var cursor = start
    for (page in first..last) {
        val base = sourceOffset(page) ?: return emptyList()
        val body = text(page) ?: return emptyList()
        val lower = cursor - base
        val upper = (end - base).coerceAtMost(body.length)
        if (lower < 0 || lower >= upper) return emptyList()
        segments.add(TextHighlight(page, lower, upper, body.substring(lower, upper)))
        cursor = base + upper
    }
    return if (cursor == end) segments else emptyList()
}

data class PageMark(val page: Int, val note: String, val sourceOffset: Int? = null, val slot: Int = 0,
                    val bookmarked: Boolean = true, val cloudBookmarkOwner: String? = null,
                    val bookmarkLabel: String = "") {
    internal fun bookmarkAvailableTo(account: String) = cloudBookmarkOwner == null || cloudBookmarkOwner == account
}

internal class CollectionNameFailure(val messageResource: Int) : IllegalArgumentException()

internal enum class LibrarySort(val labelResource: Int) {
    RECENT(R.string.sort_recent), TITLE(R.string.sort_title), AUTHOR(R.string.sort_author),
    FORMAT(R.string.sort_format), MANUAL(R.string.sort_manual), FINISHED(R.string.sort_finished);

    fun apply(books: List<Book>): List<Book> {
        val collation = java.text.Collator.getInstance()
        val title = compareBy<Book, String>(collation) { it.title }.thenBy { it.id }
        val order = when (this) {
            RECENT -> compareByDescending<Book> { maxOf(it.imported, it.opened) }.thenBy { it.id }
            MANUAL -> compareBy<Book> { it.imported }.thenBy { it.id }
            FINISHED -> compareByDescending<Book> { it.finished ?: Long.MIN_VALUE }.then(title)
            TITLE -> title
            AUTHOR -> compareBy<Book> { it.author.isBlank() }
                .then(compareBy<Book, String>(collation) { it.author }).then(title)
            FORMAT -> compareBy<Book> { it.format }.then(title)
        }
        return books.sortedWith(order)
    }
}

internal object ShelfArrivals {
    private const val WINDOW_MS = 86_400_000L

    fun isNew(book: Book, now: Long): Boolean = book.imported <= now && book.imported > now - WINDOW_MS

    fun home(books: List<Book>, now: Long): List<Book> {
        val (arrivals, rest) = books.partition { isNew(it, now) }
        return arrivals.sortedWith(compareByDescending<Book> { it.imported }.thenBy { it.id }) + rest
    }

    fun nextChange(books: List<Book>, now: Long): Long? = books.mapNotNull {
        when {
            it.imported > now -> it.imported
            isNew(it, now) -> it.imported + WINDOW_MS
            else -> null
        }
    }.minOrNull()
}

internal data class CollectionShelf(val id: Long, val name: String, val bookIDs: Set<String>)

internal object ShelfOrder {
    val builtIn = setOf("all", "want-to-read", "finished", "favorites")
    fun collection(id: Long) = "collection:$id"

    fun includes(book: Book, shelf: String): Boolean = when (shelf) {
        "all" -> true
        "want-to-read" -> book.isWantToRead
        "finished" -> book.finished != null
        "favorites" -> book.favorite
        else -> false
    }
}

internal const val FAVORITE_COLLECTION = "收藏"

internal fun collectionKey(name: String) = Normalizer.normalize(name, Normalizer.Form.NFKC).trim().uppercase(Locale.ROOT)

enum class PdfMarkStyle(val exchangeName: String, val titleResource: Int) {
    AMBER("amber", R.string.annotation_style_amber), MINT("mint", R.string.annotation_style_mint), LAVENDER("lavender", R.string.annotation_style_lavender),
    UNDERLINE("underline", R.string.annotation_style_underline);

    companion object {
        fun fromExchange(name: String) = entries.firstOrNull { it.exchangeName == name }
    }
}

internal data class PdfHighlight(
    val page: Int, override val quote: String, val bounds: List<RectF>, override val note: String = "",
    override val style: PdfMarkStyle = PdfMarkStyle.AMBER, override val noteOnly: Boolean = false
) : SelectionAnnotation {
    val exchangeStyle: String get() = if (noteOnly) "none" else style.exchangeName

    fun encodedBounds() = JSONArray().apply {
        for (rect in bounds) put(JSONArray(listOf(rect.left, rect.top, rect.right, rect.bottom)))
    }.toString()

    companion object {
        fun decode(page: Int, quote: String, encoded: String, note: String, style: String): PdfHighlight {
            val rows = JSONArray(encoded)
            val bounds = List(rows.length()) { index ->
                val row = rows.getJSONArray(index)
                RectF(row.getDouble(0).toFloat(), row.getDouble(1).toFloat(),
                    row.getDouble(2).toFloat(), row.getDouble(3).toFloat())
            }
            return PdfHighlight(page, quote, bounds, note, PdfMarkStyle.fromExchange(style) ?: PdfMarkStyle.AMBER,
                noteOnly = style == "none")
        }
    }
}

internal data class OriginalSnapshot(val format: String, val inode: Long, val size: Long, val changed: Long, val nanos: Long)

class Library(
    context: Context,
    name: String = "library.db",
    private val files: File = File(context.filesDir, "books")
) : SQLiteOpenHelper(context, name, null, 32), java.io.Closeable {
    init { files.mkdirs() }
    internal val cloudBackupScope = sha256OfCloudString(context.getDatabasePath(name).absolutePath + "|" + files.absolutePath)


    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            """CREATE TABLE books (
                id TEXT PRIMARY KEY, title TEXT NOT NULL, format TEXT NOT NULL, imported INTEGER NOT NULL,
                opened INTEGER NOT NULL DEFAULT 0, page INTEGER NOT NULL DEFAULT 0,
                favorite INTEGER NOT NULL DEFAULT 0, author TEXT NOT NULL DEFAULT '', source_offset INTEGER, finished INTEGER, want_to_read INTEGER, text_encoding_override TEXT,
                continue_hidden INTEGER NOT NULL DEFAULT 0, publication_viewport TEXT,
                keep_vertical_runs INTEGER NOT NULL DEFAULT 0, reading_page_count INTEGER,
                continue_visibility_selected INTEGER NOT NULL DEFAULT 0, original_title TEXT, author_edited INTEGER NOT NULL DEFAULT 0,
                reading_layout_override TEXT
            )"""
        )
        createMarks(db, includeOffsets = true, includeSlots = true)
        addPageMarkBookmark(db)
        addCloudOwners(db)
        addBookmarkLabel(db)
        createHighlights(db)
        createHighlightSegments(db)
        addHighlightNotes(db)
        addHighlightStyles(db)
        createPdfHighlights(db)
        createRecognizedPages(db)
        createRereads(db)
        createCollections(db)
        createShelfOrder(db)
    }

    private fun createMarks(db: SQLiteDatabase, includeOffsets: Boolean, includeSlots: Boolean = false) {
        db.execSQL(
            """CREATE TABLE page_marks (
                book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
                page INTEGER NOT NULL, note TEXT NOT NULL,
                ${if (includeOffsets) "source_offset INTEGER," else ""}
                ${if (includeSlots) "slot INTEGER NOT NULL DEFAULT 0," else ""}
                PRIMARY KEY(book_id, page${if (includeSlots) ", slot" else ""})
            )"""
        )
    }

    private fun addPageMarkBookmark(db: SQLiteDatabase) {
        db.execSQL("ALTER TABLE page_marks ADD COLUMN bookmarked INTEGER NOT NULL DEFAULT 1")
    }

    private fun addCloudOwners(db: SQLiteDatabase) {
        db.execSQL("ALTER TABLE books ADD COLUMN cloud_original_owner TEXT")
        db.execSQL("ALTER TABLE books ADD COLUMN cloud_progress_owner TEXT")
        db.execSQL("ALTER TABLE page_marks ADD COLUMN cloud_bookmark_owner TEXT")
    }

    private fun addBookmarkLabel(db: SQLiteDatabase) {
        db.execSQL("ALTER TABLE page_marks ADD COLUMN bookmark_label TEXT NOT NULL DEFAULT ''")
    }

    private fun createHighlights(db: SQLiteDatabase) {
        db.execSQL(
            """CREATE TABLE text_highlights (
                book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
                page INTEGER NOT NULL, start_offset INTEGER NOT NULL, end_offset INTEGER NOT NULL, quote TEXT NOT NULL,
                PRIMARY KEY(book_id, page, start_offset, end_offset)
            )"""
        )
    }

    private fun createHighlightSegments(db: SQLiteDatabase) {
        db.execSQL(
            """CREATE TABLE epub_highlight_segments (
                book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
                group_id TEXT NOT NULL, page INTEGER NOT NULL, start_offset INTEGER NOT NULL,
                end_offset INTEGER NOT NULL, quote TEXT NOT NULL,
                PRIMARY KEY(book_id, group_id, page)
            )"""
        )
        db.execSQL("CREATE INDEX epub_highlight_segments_page ON epub_highlight_segments(book_id, page)")
    }

    private fun addHighlightNotes(db: SQLiteDatabase) {
        db.execSQL("ALTER TABLE text_highlights ADD COLUMN note TEXT NOT NULL DEFAULT ''")
        db.execSQL("ALTER TABLE epub_highlight_segments ADD COLUMN note TEXT NOT NULL DEFAULT ''")
    }

    private fun addHighlightStyles(db: SQLiteDatabase) {
        db.execSQL("ALTER TABLE text_highlights ADD COLUMN style TEXT NOT NULL DEFAULT 'amber'")
        db.execSQL("ALTER TABLE epub_highlight_segments ADD COLUMN style TEXT NOT NULL DEFAULT 'amber'")
    }

    private fun createPdfHighlights(db: SQLiteDatabase) {
        db.execSQL("""CREATE TABLE pdf_highlights (
            book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
            page INTEGER NOT NULL, quote TEXT NOT NULL, bounds TEXT NOT NULL, note TEXT NOT NULL DEFAULT '',
            style TEXT NOT NULL DEFAULT 'amber',
            PRIMARY KEY(book_id, page, bounds)
        )""")
    }

    internal fun pdfHighlights(id: String, page: Int? = null): List<PdfHighlight> {
        val where = if (page == null) "book_id = ?" else "book_id = ? AND page = ?"
        val args = if (page == null) arrayOf(id) else arrayOf(id, page.toString())
        return readableDatabase.query("pdf_highlights", arrayOf("page", "quote", "bounds", "note", "style"),
            where, args, null, null, "page, rowid").use { rows ->
            buildList {
                while (rows.moveToNext()) {
                    add(PdfHighlight.decode(rows.getInt(0), rows.getString(1), rows.getString(2), rows.getString(3), rows.getString(4)))
                }
            }
        }
    }

    internal fun savePdfHighlight(id: String, mark: PdfHighlight) {
        insertPdfHighlight(writableDatabase, id, mark)
    }

    internal fun savePdfSelectionHighlight(id: String, selection: PdfHighlight, style: PdfMarkStyle): Unit = bookTransaction {
        require(selection.quote.isNotBlank() && selection.bounds.isNotEmpty())
        val updated = update("pdf_highlights", ContentValues().apply { put("style", style.exchangeName) },
            "book_id = ? AND page = ? AND bounds = ?", pdfHighlightKey(id, selection))
        if (updated == 0) insertPdfHighlight(this, id, selection.copy(note = "", style = style, noteOnly = false))
    }

    internal fun savePdfSelectionNote(id: String, selection: PdfHighlight, note: String,
                                      style: PdfMarkStyle?): Unit = bookTransaction {
        require(note.isNotBlank() && selection.quote.isNotBlank() && selection.bounds.isNotEmpty())
        val existing = pdfHighlights(id, selection.page).firstOrNull { it.bounds == selection.bounds }
        if (existing == null) {
            insertPdfHighlight(this, id, selection.copy(note = note, style = style ?: PdfMarkStyle.AMBER,
                noteOnly = style == null))
        } else {
            updatePdfNote(this, id, existing, note, style)
        }
    }

    private fun insertPdfHighlight(db: SQLiteDatabase, id: String, mark: PdfHighlight) {
        db.insertWithOnConflict("pdf_highlights", null, ContentValues().apply {
            put("book_id", id)
            put("page", mark.page)
            put("quote", mark.quote)
            put("bounds", mark.encodedBounds())
            put("note", mark.note)
            put("style", mark.exchangeStyle)
        }, SQLiteDatabase.CONFLICT_IGNORE)
        if (mark.note.isNotEmpty()) {
            db.update("pdf_highlights", ContentValues().apply { put("note", mark.note) },
                "book_id = ? AND page = ? AND bounds = ? AND note = ''",
                arrayOf(id, mark.page.toString(), mark.encodedBounds()))
        }
    }

    internal fun editPdfHighlight(id: String, mark: PdfHighlight, note: String,
                                  style: PdfMarkStyle? = null): Unit = bookTransaction {
        if (style == null && mark.noteOnly && note.isBlank()) deletePdfHighlight(id, mark)
        else updatePdfNote(this, id, mark, note, style)
    }

    private fun updatePdfNote(db: SQLiteDatabase, id: String, mark: PdfHighlight, note: String,
                              style: PdfMarkStyle?) {
        db.update("pdf_highlights", ContentValues().apply {
            put("note", note)
            if (style != null) put("style", style.exchangeName)
        }, "book_id = ? AND page = ? AND bounds = ?", pdfHighlightKey(id, mark))
    }

    internal fun clearPdfHighlight(id: String, mark: PdfHighlight): Unit = bookTransaction {
        val key = "book_id = ? AND page = ? AND bounds = ? AND style != 'none'"
        val args = pdfHighlightKey(id, mark)
        if (delete("pdf_highlights", "$key AND note = ''", args) == 0) {
            update("pdf_highlights", ContentValues().apply { put("style", "none") }, "$key AND note != ''", args)
        }
    }

    internal fun deletePdfHighlight(id: String, mark: PdfHighlight) {
        writableDatabase.delete("pdf_highlights", "book_id = ? AND page = ? AND bounds = ?",
            pdfHighlightKey(id, mark))
    }

    private fun pdfHighlightKey(id: String, mark: PdfHighlight) = arrayOf(id, mark.page.toString(), mark.encodedBounds())

    private fun createRecognizedPages(db: SQLiteDatabase) {
        db.execSQL(
            """CREATE TABLE recognized_pages (
                book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
                page INTEGER NOT NULL, text TEXT NOT NULL,
                PRIMARY KEY(book_id, page)
            )"""
        )
    }

    private fun createRereads(db: SQLiteDatabase) {
        db.execSQL(
            """CREATE TABLE reread_rounds (
                id INTEGER PRIMARY KEY,
                book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
                started INTEGER NOT NULL, finished INTEGER,
                previous_page INTEGER NOT NULL, previous_offset INTEGER, exchange_id TEXT NOT NULL,
                previous_viewport TEXT
            )"""
        )
        db.execSQL("CREATE INDEX reread_book ON reread_rounds(book_id, finished)")
        db.execSQL("CREATE UNIQUE INDEX reread_exchange ON reread_rounds(book_id, exchange_id)")
        db.execSQL("CREATE UNIQUE INDEX reread_active ON reread_rounds(book_id) WHERE finished IS NULL")
    }

    private fun createCollections(db: SQLiteDatabase) {
        db.execSQL("""CREATE TABLE collection_shelves (
            id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, name_key TEXT NOT NULL UNIQUE
        )""")
        db.execSQL("""CREATE TABLE collection_books (
            collection_id INTEGER NOT NULL REFERENCES collection_shelves(id) ON DELETE CASCADE,
            book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
            PRIMARY KEY (collection_id, book_id)
        )""")
    }

    private fun createShelfOrder(db: SQLiteDatabase) {
        db.execSQL("""CREATE TABLE shelf_order (
            shelf TEXT NOT NULL,
            book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
            rank INTEGER NOT NULL,
            PRIMARY KEY (shelf, book_id), UNIQUE (shelf, rank)
        )""")
    }

    override fun onConfigure(db: SQLiteDatabase) {
        db.setForeignKeyConstraintsEnabled(true)
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        if (oldVersion < 2) db.execSQL("ALTER TABLE books ADD COLUMN author TEXT NOT NULL DEFAULT ''")
        if (oldVersion < 3) createMarks(db, includeOffsets = false)
        if (oldVersion < 4) {
            db.execSQL("ALTER TABLE books ADD COLUMN source_offset INTEGER")
            db.execSQL("ALTER TABLE page_marks ADD COLUMN source_offset INTEGER")
        }
        if (oldVersion < 5) createHighlights(db)
        if (oldVersion < 6) createRecognizedPages(db)
        if (oldVersion < 7) db.execSQL("ALTER TABLE books ADD COLUMN finished INTEGER")
        if (oldVersion < 8) {
            createRereads(db)
        } else if (oldVersion < 9) {
            db.execSQL("ALTER TABLE reread_rounds ADD COLUMN exchange_id TEXT")
            db.execSQL("UPDATE reread_rounds SET exchange_id = lower(hex(randomblob(16)))")
            db.execSQL("CREATE UNIQUE INDEX reread_exchange ON reread_rounds(book_id, exchange_id)")
        }
        if (oldVersion < 10) createCollections(db)
        if (oldVersion < 11) db.execSQL("ALTER TABLE books ADD COLUMN want_to_read INTEGER")
        if (oldVersion < 12) createShelfOrder(db)
        if (oldVersion < 13) db.execSQL("ALTER TABLE books ADD COLUMN text_encoding_override TEXT")
        if (oldVersion < 14) {
            db.execSQL("ALTER TABLE page_marks RENAME TO old_page_marks")
            createMarks(db, includeOffsets = true, includeSlots = true)
            db.execSQL("INSERT INTO page_marks(book_id,page,note,source_offset) SELECT book_id,page,note,source_offset FROM old_page_marks")
            db.execSQL("DROP TABLE old_page_marks")
        }
        if (oldVersion < 15) createHighlightSegments(db)
        if (oldVersion < 16) createPdfHighlights(db)
        else {
            if (oldVersion < 17) db.execSQL("ALTER TABLE pdf_highlights ADD COLUMN note TEXT NOT NULL DEFAULT ''")
            if (oldVersion < 18) db.execSQL("ALTER TABLE pdf_highlights ADD COLUMN style TEXT NOT NULL DEFAULT 'amber'")
        }
        if (oldVersion < 19) db.execSQL("ALTER TABLE books ADD COLUMN continue_hidden INTEGER NOT NULL DEFAULT 0")
        if (oldVersion < 20) addHighlightNotes(db)
        if (oldVersion < 21) db.execSQL("ALTER TABLE books ADD COLUMN publication_viewport TEXT")
        if (oldVersion in 8..21) db.execSQL("ALTER TABLE reread_rounds ADD COLUMN previous_viewport TEXT")
        if (oldVersion < 23) db.execSQL("ALTER TABLE books ADD COLUMN keep_vertical_runs INTEGER NOT NULL DEFAULT 0")
        if (oldVersion < 24) db.execSQL("ALTER TABLE books ADD COLUMN reading_page_count INTEGER")
        if (oldVersion < 25) db.execSQL("ALTER TABLE books ADD COLUMN continue_visibility_selected INTEGER NOT NULL DEFAULT 0")
        if (oldVersion < 26) db.execSQL("ALTER TABLE books ADD COLUMN original_title TEXT")
        if (oldVersion < 27) db.execSQL("ALTER TABLE books ADD COLUMN author_edited INTEGER NOT NULL DEFAULT 0")
        if (oldVersion < 28) db.execSQL("ALTER TABLE books ADD COLUMN reading_layout_override TEXT")
        if (oldVersion < 29) addHighlightStyles(db)
        if (oldVersion < 30) addPageMarkBookmark(db)
        if (oldVersion < 31) addCloudOwners(db)
        if (oldVersion < 32) addBookmarkLabel(db)
    }

    private val coverDirectory get() = File(files, "thumbnails")
    private fun thumbnailFile(book: Book) = File(coverDirectory, book.id + ".png")
    private fun absentThumbnail(book: Book) = File(coverDirectory, book.id + ".none")

    internal fun canShowOriginalCover(book: Book): Boolean =
        book.format in setOf("EPUB", "CBZ", "PDF", "AZW4", "FB2", "MOBI", "AZW3") && !absentThumbnail(book).isFile

    @Synchronized
    internal fun coverFile(book: Book): File? {
        val target = thumbnailFile(book)
        if (target.isFile) return target
        val source = file(book)
        if (!canShowOriginalCover(book) || !source.isFile) return null
        val bitmap = runCatching {
            when (book.format) {
                "EPUB" -> java.util.zip.ZipFile(source).use(Epub::coverThumbnail)
                "CBZ" -> ComicArchive.open(source).use { it.render(0, 256) }
                "FB2" -> StructuredDocument.fictionBookCover(source)
                "MOBI", "AZW3" -> KindleDocument.coverThumbnail(source, preferLegacyRendition = book.format == "MOBI")
                "PDF", "AZW4" -> NativeDocument.open(source, book).use { it.render(0, 256) }
                else -> null
            }
        }.getOrNull()
        coverDirectory.mkdirs()
        if (bitmap == null) {
            runCatching { absentThumbnail(book).createNewFile() }
            return null
        }
        val scale = minOf(1f, 256f / maxOf(bitmap.width, bitmap.height))
        val thumbnail = if (scale < 1f) Bitmap.createScaledBitmap(bitmap,
            (bitmap.width * scale).toInt().coerceAtLeast(1), (bitmap.height * scale).toInt().coerceAtLeast(1), true) else bitmap
        val output = AtomicFile(target)
        try {
            val stream = output.startWrite()
            try {
                check(thumbnail.compress(Bitmap.CompressFormat.PNG, 100, stream))
                output.finishWrite(stream)
            } catch (error: Exception) {
                output.failWrite(stream)
                throw error
            }
        } catch (_: Exception) {
            return null
        } finally {
            if (thumbnail !== bitmap) thumbnail.recycle()
            bitmap.recycle()
        }
        return target
    }

    @Synchronized
    internal fun evictCloudOriginal(book: Book, account: String) {
        bookTransaction {
            val current = books().firstOrNull { it.id == book.id && it.originalAvailableTo(account) }
                ?: throw CloudApiFailure("book_missing")
            if (!verifiedOriginal(current)) throw CloudApiFailure("file_mismatch")
            update("books", ContentValues().apply { put("cloud_original_owner", account) }, "id = ?", arrayOf(book.id))
            if (!file(current).delete()) throw java.io.IOException("Could not remove local original")
        }
        verifiedOriginals.remove(book.id)
    }

    fun file(book: Book) = File(files, book.id)

    internal fun originalSnapshot(book: Book): OriginalSnapshot? = try {
        val file = Os.lstat(file(book).path)
        if (OsConstants.S_ISREG(file.st_mode)) OriginalSnapshot(book.format, file.st_ino, file.st_size,
            file.st_ctime, if (Build.VERSION.SDK_INT >= 27) file.st_ctim.tv_nsec else 0L)
        else null
    } catch (_: ErrnoException) {
        null
    }

    // Only a stable file can reuse a digest. API 26 exposes ctime in whole seconds.
    private val verifiedOriginals = java.util.concurrent.ConcurrentHashMap<String, OriginalSnapshot>()

    internal fun verifiedOriginal(book: Book): Boolean {
        val stamp = originalSnapshot(book) ?: return false
        if (Build.VERSION.SDK_INT >= 27 && verifiedOriginals[book.id] == stamp) return true
        val valid = try { originalMatches(book) } catch (_: java.io.IOException) { false }
        if (!valid || originalSnapshot(book) != stamp) return false
        if (Build.VERSION.SDK_INT >= 27) verifiedOriginals[book.id] = stamp
        return true
    }

    internal fun originalMatches(book: Book): Boolean {
        val source = file(book)
        if (!Files.isRegularFile(source.toPath(), NOFOLLOW_LINKS)) return false
        val digest = MessageDigest.getInstance("SHA-256")
        source.inputStream().use { input ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val size = input.read(buffer)
                if (size < 0) break
                digest.update(buffer, 0, size)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) } == book.id
    }

    fun books(): List<Book> = readableDatabase.rawQuery(
        """SELECT id,title,format,imported,opened,page,favorite,author,source_offset,finished,
           EXISTS(SELECT 1 FROM reread_rounds WHERE book_id = books.id AND reread_rounds.finished IS NULL),
           (SELECT COUNT(*) FROM reread_rounds WHERE book_id = books.id AND reread_rounds.finished IS NOT NULL), want_to_read, text_encoding_override, continue_hidden, keep_vertical_runs, reading_page_count, original_title, author_edited, reading_layout_override, cloud_original_owner, cloud_progress_owner
           FROM books ORDER BY max(imported,opened) DESC,id""",
        null
    ).use { cursor ->
        buildList {
            while (cursor.moveToNext()) {
                add(Book(cursor.getString(0), cursor.getString(1), cursor.getString(2), cursor.getLong(3),
                    cursor.getLong(4), cursor.getInt(5), cursor.getInt(6) != 0, cursor.getString(7), if (cursor.isNull(8)) null else cursor.getInt(8),
                    if (cursor.isNull(9)) null else cursor.getLong(9), cursor.getInt(10) != 0, cursor.getInt(11),
                    if (cursor.isNull(12)) null else cursor.getInt(12) != 0, cursor.getString(13), cursor.getInt(14) != 0, cursor.getInt(15) != 0,
                    if (cursor.isNull(16)) null else cursor.getInt(16), cursor.getString(17), cursor.getInt(18) != 0,
                    cursor.getString(19), cursor.getString(20), cursor.getString(21)))
            }
        }
    }

    private data class ImportDetails(
        val format: String, val title: String?, val author: String,
        val page: Int = 0, val sourceOffset: Int? = null, val encoding: String? = null,
        val viewport: ReaderOrigin? = null, val keepVerticalRunsTogether: Boolean = false,
        val readingLayout: ReaderLayout? = null, val physicalPageCount: Int? = null
    )

    fun importBook(name: String, input: InputStream): Book = importBook(name, input, null)

    internal fun importCloudBook(original: CloudOriginal, input: InputStream, account: String): Book =
        importBook("${original.title}.${original.id.substringBefore(':')}", input, null, account, original)

    internal fun importPreview(
        name: String, input: InputStream, document: NativeDocument, page: Int,
        sourceOffset: Int?, encoding: TextEncoding, viewport: ReaderOrigin? = null,
        readingLayout: ReaderLayout? = null
    ): Book = importBook(name, input, ImportDetails(document.format, document.title, document.author,
        page, sourceOffset, encoding.name.takeUnless { encoding == TextEncoding.AUTOMATIC },
        viewport?.takeIf { it.page == page && it.sourceOffset == sourceOffset },
        (document as? Epub)?.keepVerticalRunsTogether == true, readingLayout, document.physicalPageCount))

    @Synchronized
    private fun importBook(name: String, input: InputStream, preview: ImportDetails?, cloudAccount: String? = null,
                           cloudOriginal: CloudOriginal? = null): Book {
        val stage = File.createTempFile("import-", ".partial", files)
        try {
            val digest = MessageDigest.getInstance("SHA-256")
            stage.outputStream().use { output ->
                DigestInputStream(input, digest).use { source ->
                    val buffer = ByteArray(64 * 1024)
                    var total = 0L
                    while (true) {
                        val count = source.read(buffer)
                        if (count == -1) break
                        total += count
                        if (total > MAX_IMPORT_BYTES) throw DocumentReadFailure(R.string.document_import_limit)
                        output.write(buffer, 0, count)
                    }
                }
            }
            val id = digest.digest().joinToString("") { "%02x".format(it) }
            val unowned = if (cloudAccount == null) null else books().firstOrNull { it.id == id && it.cloudOriginalOwner == null }
            val before = unowned?.let { originalSnapshot(it) }
            if (unowned != null && verifiedOriginal(unowned)) throw CloudApiFailure("original_changed")
            fun SQLiteDatabase.reuseImportedBook(): Book? {
                val existing = books().firstOrNull { it.id == id } ?: return null
                if (cloudAccount != null && !existing.originalAvailableTo(cloudAccount)) throw CloudApiFailure("book_missing")
                if (cloudAccount != null && existing.cloudOriginalOwner == null) {
                    if (unowned == null || originalSnapshot(existing) != before ||
                        (before == null && !Files.notExists(file(existing).toPath(), NOFOLLOW_LINKS))) {
                        throw CloudApiFailure("original_changed")
                    }
                    update("books", ContentValues().apply { put("cloud_original_owner", cloudAccount) }, "id = ?", arrayOf(id))
                    return existing.copy(cloudOriginalOwner = cloudAccount)
                }
                return existing
            }
            fun installOriginal(destination: File, failureMessage: Int) {
                val path = destination.toPath()
                if (!Files.notExists(path, NOFOLLOW_LINKS) && !Files.isRegularFile(path, NOFOLLOW_LINKS)) {
                    throw DocumentReadFailure(failureMessage)
                }
                // The verified stage and the original are in the same private directory.
                try {
                    Files.move(stage.toPath(), path, ATOMIC_MOVE, REPLACE_EXISTING)
                } catch (_: java.io.IOException) {
                    throw DocumentReadFailure(failureMessage)
                }
            }
            fun restoreOriginal(book: Book): Book {
                // Ownership is already committed. A fresh import has moved its stage into place.
                if (!stage.exists()) return book
                try {
                    if (originalMatches(book)) return book
                } catch (_: java.io.IOException) {
                    throw DocumentReadFailure(R.string.document_restore_failed)
                }
                installOriginal(file(book), R.string.document_restore_failed)
                absentThumbnail(book).delete()
                return book
            }

            bookTransaction { reuseImportedBook() }?.let { return restoreOriginal(it) }
            val details = preview ?: NativeDocument.open(stage, initialTextPages = 1).use {
                ImportDetails(it.format, it.title, it.author)
            }
            val imported = bookTransaction {
                // Another Library instance may have imported the same bytes during parsing.
                reuseImportedBook()?.let { return@bookTransaction it }
                // Persist the pagination that produced the preview's saved position.
                val keepVerticalRuns = preview?.keepVerticalRunsTogether ?: (details.format == "EPUB")
                // Preserve the embedded title for search when another device renamed the book.
                val sourceTitle = details.title ?: name.substringBeforeLast('.', name).trim().ifEmpty { "未命名书籍" }
                val title = cloudOriginal?.title?.takeIf { it.isNotBlank() } ?: sourceTitle
                val originalTitle = sourceTitle.takeIf { it != title }
                val author = cloudOriginal?.author ?: details.author
                val now = System.currentTimeMillis()
                insertOrThrow("books", null, ContentValues().apply {
                    put("id", id)
                    put("title", title)
                    put("format", details.format)
                    put("imported", now)
                    put("original_title", originalTitle)
                    put("author", author)
                    put("author_edited", author != details.author)
                    put("cloud_original_owner", cloudAccount)
                    put("keep_vertical_runs", if (keepVerticalRuns) 1 else 0)
                    if (preview != null) {
                        put("opened", now)
                        put("page", details.page)
                        put("source_offset", details.sourceOffset)
                        put("reading_page_count", details.physicalPageCount)
                        put("text_encoding_override", details.encoding)
                        put("reading_layout_override", details.readingLayout?.name)
                        details.viewport?.let { put("publication_viewport", it.saveCheckpoint().toString()) }
                    }
                })
                // Insert first so a rejected row cannot destroy a pre-existing file. A failed
                // move aborts the transaction before the new book becomes visible.
                installOriginal(File(files, id), R.string.document_save_failed)
                Book(id, title, details.format, now, if (preview != null) now else 0, details.page,
                    false, author, sourceOffset = details.sourceOffset, textEncodingOverride = details.encoding,
                    originalTitle = originalTitle, authorEdited = author != details.author,
                    keepVerticalRunsTogether = keepVerticalRuns, readingLayoutOverride = details.readingLayout?.name,
                    readingPageCount = details.physicalPageCount, cloudOriginalOwner = cloudAccount)
            }
            return restoreOriginal(imported)
        } finally {
            stage.delete()
        }
    }

    private data class HighlightRow(val groupId: String?, val highlight: TextHighlight, val note: String)

    private fun highlightRows(id: String, page: Int?, notesOnly: Boolean = false): List<HighlightRow> {
        val where = "book_id = ?" + (if (page == null) "" else " AND page = ?")
        val args = if (page == null) arrayOf(id) else arrayOf(id, page.toString())
        val standalone = if (notesOnly) " AND TRIM(note) <> ''" else ""
        // Group notes are stored on the first segment. Their continuation pages still belong to the note.
        val grouped = if (notesOnly) """ AND EXISTS (SELECT 1 FROM epub_highlight_segments AS annotation
            WHERE annotation.book_id = segment.book_id AND annotation.group_id = segment.group_id
            AND TRIM(annotation.note) <> '')""" else ""
        return readableDatabase.rawQuery(
            """SELECT NULL AS group_id,page,start_offset,end_offset,quote,note,style FROM text_highlights WHERE $where$standalone
               UNION ALL SELECT group_id,page,start_offset,end_offset,quote,note,style
               FROM epub_highlight_segments AS segment WHERE $where$grouped
               ORDER BY page,start_offset,end_offset,group_id""", args + args
        ).use { rows ->
            buildList {
                while (rows.moveToNext()) {
                    val storedStyle = rows.getString(6)
                    val style = PdfMarkStyle.fromExchange(storedStyle) ?: PdfMarkStyle.AMBER
                    add(HighlightRow(rows.getString(0),
                        TextHighlight(rows.getInt(1), rows.getInt(2), rows.getInt(3), rows.getString(4),
                            style, noteOnly = storedStyle == "none"), rows.getString(5)))
                }
            }
        }
    }

    fun highlights(id: String, page: Int? = null): List<TextHighlight> =
        highlightRows(id, page).map(HighlightRow::highlight).filterNot(TextHighlight::noteOnly).distinct()

    internal fun textNoteAnchors(id: String, page: Int): List<TextNoteAnchor> =
        highlightRows(id, page, notesOnly = true).map { TextNoteAnchor(it.highlight, it.groupId) }

    internal fun textNote(id: String, anchor: TextNoteAnchor): HighlightEntry? =
        (if (anchor.groupId == null) findTextSelection(id, listOf(anchor.mark)) else highlightEntries(id).firstOrNull { entry ->
            entry.groupId == anchor.groupId && entry.segments.any { it.hasSameTextRange(anchor.mark) }
        })?.takeIf { it.note.isNotBlank() }

    internal fun highlightEntries(id: String): List<HighlightEntry> {
        val rows = highlightRows(id, null)
        val standalone = rows.filter { it.groupId == null }.map { HighlightEntry(listOf(it.highlight), note = it.note) }
        val groups = rows.filter { it.groupId != null }.groupBy { checkNotNull(it.groupId) }
        return (standalone + groups.map { (key, segments) ->
            HighlightEntry(segments.map(HighlightRow::highlight), key, segments.first().note)
        })
            .sortedWith(compareBy<HighlightEntry> { it.start.page }.thenBy { it.start.start })
    }

    internal fun repairOpenDocumentHighlights(id: String, document: NativeDocument) {
        if (document.format != "ODT") return
        val marks = highlightRows(id, null).filter { it.groupId == null }
        if (marks.isEmpty()) return
        val pages = List(document.pageCount) { document.text(it).orEmpty() }
        bookTransaction {
            for (row in marks) {
                val mark = row.highlight
                if (mark.quote.isEmpty() || pages.getOrNull(mark.page)?.let(mark::matches) == true) continue
                var match: TextHighlight? = null
                var ambiguous = false
                for ((page, text) in pages.withIndex()) {
                    val start = text.indexOf(mark.quote)
                    if (start < 0) continue
                    if (match != null || text.indexOf(mark.quote, start + 1) >= 0) {
                        ambiguous = true
                        break
                    }
                    match = TextHighlight(page, start, start + mark.quote.length, mark.quote)
                }
                val target = match ?: continue
                if (ambiguous) continue
                updateWithOnConflict("text_highlights", ContentValues().apply {
                    put("page", target.page)
                    put("start_offset", target.start)
                    put("end_offset", target.end)
                }, "book_id = ? AND page = ? AND start_offset = ? AND end_offset = ? AND quote = ?",
                    arrayOf(id, mark.page.toString(), mark.start.toString(), mark.end.toString(), mark.quote),
                    SQLiteDatabase.CONFLICT_IGNORE)
            }
        }
    }

    private enum class HighlightStyleUpdate(val filter: String) {
        KEEP(""), RESTORE_PAINT(" AND style = 'none'"), REPLACE("")
    }

    fun saveHighlight(id: String, page: Int, start: Int, end: Int, source: String, style: PdfMarkStyle? = null) {
        require(page >= 0 && start >= 0 && end > start && end <= source.length)
        val quote = source.substring(start, end)
        require(quote.isNotBlank())
        bookTransaction {
            val update = if (style == null) HighlightStyleUpdate.RESTORE_PAINT else HighlightStyleUpdate.REPLACE
            insertHighlight(this, id, TextHighlight(page, start, end, quote, style ?: PdfMarkStyle.AMBER),
                styleUpdate = update)
        }
    }

    internal fun saveTextSelection(id: String, segments: List<TextHighlight>, style: PdfMarkStyle? = null) = bookTransaction {
        require(segments.isNotEmpty() && segments.any { it.quote.isNotBlank() })
        val styled = segments.map { it.copy(style = style ?: it.style, noteOnly = false) }
        val entry = HighlightEntry.fromSegments(styled, "")
        val update = if (style == null) HighlightStyleUpdate.RESTORE_PAINT else HighlightStyleUpdate.REPLACE
        if (entry.groupId == null) insertHighlight(this, id, entry.start, styleUpdate = update)
        else insertHighlightGroup(this, id, entry, styleUpdate = update)
    }

    internal fun findTextSelection(id: String, segments: List<TextHighlight>): HighlightEntry? {
        val segment = segments.singleOrNull()
        if (segment == null) return highlightEntries(id).firstOrNull { it.segments.matchesTextRanges(segments) }
        val row = highlightRows(id, segment.page).firstOrNull {
            it.groupId == null && it.highlight.hasSameTextRange(segment)
        } ?: return null
        return HighlightEntry(listOf(row.highlight), note = row.note)
    }

    internal fun saveTextSelectionNote(id: String, segments: List<TextHighlight>, note: String,
                                       style: PdfMarkStyle?): Unit = bookTransaction {
        require(segments.isNotEmpty() && segments.any { it.quote.isNotBlank() } && note.isNotBlank())
        val existing = findTextSelection(id, segments)
        if (existing != null) {
            updateHighlightNote(this, id, existing, note, style)
        } else {
            insertTextNote(this, id, segments, note, style)
        }
    }

    private fun insertTextNote(db: SQLiteDatabase, id: String, segments: List<TextHighlight>, note: String, style: PdfMarkStyle?) {
        val entry = HighlightEntry.fromSegments(segments.map {
            it.copy(style = style ?: PdfMarkStyle.AMBER, noteOnly = style == null)
        }, note)
        if (entry.groupId == null) insertHighlight(db, id, entry.start, note)
        else insertHighlightGroup(db, id, entry)
    }

    // A restored editor still owns the original version. Check the actual primary key, including
    // all segments of a group, before an edit, deletion or first insert at a formerly empty range.
    internal fun saveSelectionDraft(book: Book, target: SelectionAnnotation, creating: Boolean,
                                    note: String, style: PdfMarkStyle?): Boolean = bookTransaction {
        val id = book.id
        if (!rawQuery("SELECT imported, text_encoding_override, keep_vertical_runs FROM books WHERE id = ?",
                arrayOf(id)).use { it.moveToFirst() && it.getLong(0) == book.imported &&
                    it.getString(1) == book.textEncodingOverride && (it.getInt(2) != 0) == book.keepVerticalRunsTogether }
        ) return@bookTransaction false
        val remove = target.noteOnly && note.isBlank() && style == null
        when (target) {
            is HighlightEntry -> {
                if (!matchesTextDraft(id, target, creating)) return@bookTransaction false
                when {
                    creating -> insertTextNote(this, id, target.segments, note, style)
                    remove -> deleteHighlightEntry(id, target)
                    else -> updateHighlightNote(this, id, target, note, style)
                }
            }
            is PdfHighlight -> {
                val same = rawQuery("""SELECT quote, note, style FROM pdf_highlights
                    WHERE book_id = ? AND page = ? AND bounds = ?""", pdfHighlightKey(id, target)).use {
                    if (!it.moveToFirst()) creating else !creating && it.getString(0) == target.quote &&
                        it.getString(1) == target.note && it.getString(2) == target.exchangeStyle
                }
                if (!same) return@bookTransaction false
                when {
                    creating -> insertPdfHighlight(this, id, target.copy(note = note, style = style ?: PdfMarkStyle.AMBER,
                        noteOnly = style == null))
                    remove -> deletePdfHighlight(id, target)
                    else -> updatePdfNote(this, id, target, note, style)
                }
            }
        }
        true
    }

    private fun SQLiteDatabase.matchesTextDraft(id: String, entry: HighlightEntry, creating: Boolean): Boolean {
        val columns = "page, start_offset, end_offset, quote, note, style"
        val mark = entry.start
        val rows = if (entry.groupId == null) {
            rawQuery("""SELECT $columns FROM text_highlights
                WHERE book_id = ? AND page = ? AND start_offset = ? AND end_offset = ?""",
                arrayOf(id, mark.page.toString(), mark.start.toString(), mark.end.toString()))
        } else {
            rawQuery("SELECT $columns FROM epub_highlight_segments WHERE book_id = ? AND group_id = ? ORDER BY page",
                arrayOf(id, entry.groupId))
        }
        return rows.use {
            if (creating) return@use it.count == 0
            it.count == entry.segments.size && entry.segments.all { part ->
                it.moveToNext() && it.getInt(0) == part.page && it.getInt(1) == part.start && it.getInt(2) == part.end &&
                    it.getString(3) == part.quote && it.getString(4) == (if (it.isFirst) entry.note else "") &&
                    it.getString(5) == part.exchangeStyle
            }
        }
    }

    private fun insertHighlight(db: SQLiteDatabase, id: String, highlight: TextHighlight, note: String = "",
                                styleUpdate: HighlightStyleUpdate = HighlightStyleUpdate.KEEP) {
        val inserted = db.insertWithOnConflict("text_highlights", null, ContentValues().apply {
            put("book_id", id)
            put("page", highlight.page)
            put("start_offset", highlight.start)
            put("end_offset", highlight.end)
            put("quote", highlight.quote)
            put("note", note)
            put("style", highlight.exchangeStyle)
        }, SQLiteDatabase.CONFLICT_IGNORE)
        if (inserted != -1L) return
        val key = "book_id = ? AND page = ? AND start_offset = ? AND end_offset = ? AND quote = ?"
        val args = arrayOf(id, highlight.page.toString(), highlight.start.toString(), highlight.end.toString(), highlight.quote)
        if (styleUpdate != HighlightStyleUpdate.KEEP) db.update(
            "text_highlights", ContentValues().apply { put("style", highlight.exchangeStyle) }, key + styleUpdate.filter, args)
        if (note.isNotEmpty()) db.update("text_highlights", ContentValues().apply { put("note", note) }, "$key AND note = ''", args)
    }

    internal fun saveHighlightNote(id: String, entry: HighlightEntry, note: String, style: PdfMarkStyle? = null): Unit = bookTransaction {
        if (style == null && entry.noteOnly && note.isBlank()) {
            deleteHighlightEntry(id, entry)
            return@bookTransaction
        }
        updateHighlightNote(this, id, entry, note, style)
    }

    private fun updateHighlightNote(db: SQLiteDatabase, id: String, entry: HighlightEntry, note: String, style: PdfMarkStyle?) {
        val values = ContentValues().apply { put("note", note) }
        val group = entry.groupId
        if (group == null) {
            val mark = entry.start
            if (style != null) values.put("style", style.exchangeName)
            db.update("text_highlights", values,
                "book_id = ? AND page = ? AND start_offset = ? AND end_offset = ? AND quote = ?",
                arrayOf(id, mark.page.toString(), mark.start.toString(), mark.end.toString(), mark.quote))
        } else {
            db.update("epub_highlight_segments", values, "book_id = ? AND group_id = ? AND page = ?",
                arrayOf(id, group, entry.start.page.toString()))
            if (style != null) updateGroupStyle(db, id, group, style.exchangeName)
        }
    }

    internal fun clearTextHighlight(id: String, entry: HighlightEntry): Unit = bookTransaction {
        val mark = entry.start
        val saved = highlightRows(id, mark.page).firstOrNull {
            it.groupId == entry.groupId && it.highlight.hasSameTextRange(mark)
        } ?: return@bookTransaction
        if (saved.highlight.noteOnly) return@bookTransaction
        if (saved.note.isBlank()) {
            deleteHighlightEntry(id, entry)
        } else if (entry.groupId != null) {
            updateGroupStyle(this, id, entry.groupId, "none")
        } else {
            update("text_highlights", ContentValues().apply { put("style", "none") },
                "book_id = ? AND page = ? AND start_offset = ? AND end_offset = ? AND quote = ?",
                arrayOf(id, mark.page.toString(), mark.start.toString(), mark.end.toString(), mark.quote))
        }
    }

    fun deleteHighlight(id: String, mark: TextHighlight) {
        writableDatabase.delete("text_highlights", "book_id = ? AND page = ? AND start_offset = ? AND end_offset = ?",
            arrayOf(id, mark.page.toString(), mark.start.toString(), mark.end.toString()))
    }

    internal fun deleteHighlightEntry(id: String, entry: HighlightEntry) {
        val group = entry.groupId
        if (group == null) deleteHighlight(id, entry.start)
        else writableDatabase.delete("epub_highlight_segments", "book_id = ? AND group_id = ?", arrayOf(id, group))
    }

    private fun insertHighlightGroup(db: SQLiteDatabase, id: String, group: HighlightEntry,
                                     styleUpdate: HighlightStyleUpdate = HighlightStyleUpdate.KEEP) {
        val groupId = checkNotNull(group.groupId)
        for ((index, segment) in group.segments.withIndex()) {
            db.insertWithOnConflict("epub_highlight_segments", null, ContentValues().apply {
                put("book_id", id)
                put("group_id", groupId)
                put("page", segment.page)
                put("start_offset", segment.start)
                put("end_offset", segment.end)
                put("quote", segment.quote)
                put("note", if (index == 0) group.note else "")
                put("style", group.start.exchangeStyle)
            }, SQLiteDatabase.CONFLICT_IGNORE)
        }
        if (styleUpdate != HighlightStyleUpdate.KEEP) updateGroupStyle(db, id, groupId, group.start.exchangeStyle, styleUpdate.filter)
        if (group.note.isNotEmpty()) db.update("epub_highlight_segments", ContentValues().apply { put("note", group.note) },
            "book_id = ? AND group_id = ? AND page = ? AND note = ''",
            arrayOf(id, groupId, group.start.page.toString()))
    }

    private fun updateGroupStyle(db: SQLiteDatabase, id: String, group: String, style: String, filter: String = "") {
        db.update("epub_highlight_segments", ContentValues().apply { put("style", style) },
            "book_id = ? AND group_id = ?$filter", arrayOf(id, group))
    }

    fun marks(id: String): List<PageMark> = readMarks(readableDatabase, "book_id = ?", arrayOf(id))

    private fun readMarks(db: SQLiteDatabase, where: String, args: Array<String>): List<PageMark> = db.rawQuery(
        "SELECT page,note,source_offset,slot,bookmarked,cloud_bookmark_owner,bookmark_label FROM page_marks WHERE $where ORDER BY page,slot",
        args
    ).use { rows ->
        buildList {
            while (rows.moveToNext()) add(PageMark(rows.getInt(0), rows.getString(1),
                if (rows.isNull(2)) null else rows.getInt(2), rows.getInt(3), rows.getInt(4) != 0,
                rows.getString(5), rows.getString(6)))
        }
    }

    fun saveMark(id: String, page: Int, note: String, sourceOffset: Int? = null, slot: Int = 0,
                 bookmarked: Boolean = true) = bookTransaction {
        val existing = pageMarks(this, id, page).firstOrNull { it.slot == slot }
        val label = if (bookmarked) existing?.bookmarkLabel.orEmpty() else ""
        insertMark(this, id, PageMark(page, note, sourceOffset, slot, bookmarked, existing?.cloudBookmarkOwner, label),
            SQLiteDatabase.CONFLICT_REPLACE)
    }

    internal fun savePageNote(id: String, target: PageMark, creating: Boolean, note: String): Boolean = bookTransaction {
        // A sync or re-import can replace a slot while the editor is open. Compare and write atomically.
        val current = pageMarks(this, id, target.page).firstOrNull { it.slot == target.slot }
        if (current != target.takeUnless { creating }) return@bookTransaction false
        if (!target.bookmarked && note.isEmpty()) {
            delete("page_marks", "book_id = ? AND page = ? AND slot = ?", markKey(id, target)) == 1
        } else {
            insertMark(this, id, target.copy(note = note), SQLiteDatabase.CONFLICT_REPLACE)
            true
        }
    }

    internal fun renameBookmark(id: String, target: PageMark, name: String): Boolean = bookTransaction {
        val label = name.trim()
        require(label.length <= 240)
        if (!target.bookmarked || pageMarks(this, id, target.page).none { it == target }) return@bookTransaction false
        if (target.bookmarkLabel == label) return@bookTransaction true
        // A local name edit must neither claim another account's bookmark nor rewrite its page note.
        update("page_marks", ContentValues().apply { put("bookmark_label", label) },
            "book_id = ? AND page = ? AND slot = ?", markKey(id, target)) == 1
    }

    fun bookmarkAt(id: String, page: Int, offset: Int?, pageStart: Int?): Boolean =
        pageMarks(readableDatabase, id, page).any { it.bookmarked && sameMarkOffset(it, offset, pageStart) }

    fun toggleBookmark(id: String, page: Int, offset: Int?, pageStart: Int?): Boolean {
        val db = writableDatabase
        db.beginTransaction()
        try {
            val marks = pageMarks(db, id, page)
            val existing = marks.filter { sameMarkOffset(it, offset, pageStart) }
            val marked = existing.firstOrNull(PageMark::bookmarked)
            val added = marked == null
            if (marked != null) {
                removeBookmark(db, id, marked)
            } else {
                val target = existing.firstOrNull()
                if (target != null) {
                    db.update("page_marks", ContentValues().apply { put("bookmarked", true) },
                        "book_id = ? AND page = ? AND slot = ?", markKey(id, target))
                } else {
                    val slot = (marks.maxOfOrNull(PageMark::slot) ?: -1) + 1
                    insertMark(db, id, PageMark(page, "", offset, slot), SQLiteDatabase.CONFLICT_ABORT)
                }
            }
            db.setTransactionSuccessful()
            return added
        } finally {
            db.endTransaction()
        }
    }

    fun removeBookmark(id: String, mark: PageMark): Boolean = bookTransaction {
        // The list may outlive a sync or an import that reused this slot.
        if (!mark.bookmarked || pageMarks(this, id, mark.page).firstOrNull { it.slot == mark.slot } != mark)
            return@bookTransaction false
        removeBookmark(this, id, mark)
        true
    }

    internal fun addCloudBookmark(id: String, position: PageMark, pageStart: Int?, account: String): PageMark? = bookTransaction {
        if (!canUseCloudOriginal(id, account)) return@bookTransaction null
        storeCloudBookmark(id, position, pageStart, account)
    }

    private fun SQLiteDatabase.storeCloudBookmark(id: String, position: PageMark, pageStart: Int?, account: String): PageMark? {
        val all = pageMarks(this, id, position.page)
        val matches = all.filter { sameMarkOffset(it, position.sourceOffset, pageStart) }
        if (matches.any(PageMark::bookmarked)) return null
        val existing = matches.firstOrNull { it.bookmarkAvailableTo(account) }
        return if (existing != null) {
            update("page_marks", ContentValues().apply {
                put("bookmarked", true)
                put("cloud_bookmark_owner", account)
                put("bookmark_label", position.bookmarkLabel)
            },
                "book_id = ? AND page = ? AND slot = ?", markKey(id, existing))
            existing.copy(bookmarked = true, cloudBookmarkOwner = account, bookmarkLabel = position.bookmarkLabel)
        } else {
            val slot = (all.maxOfOrNull(PageMark::slot) ?: -1) + 1
            val marked = position.copy(slot = slot, cloudBookmarkOwner = account)
            insertMark(this, id, marked, SQLiteDatabase.CONFLICT_ABORT)
            marked
        }
    }

    internal fun acceptCloudBookmark(book: Book, expected: PageMark?, position: PageMark, pageStart: Int?, account: String,
                                     observedMarks: Set<PageMark>): PageMark? = bookTransaction {
        if (!matchesCloudBookmarkBook(book, account)) return@bookTransaction null
        val current = readMarks(this, "book_id = ?", arrayOf(book.id))
            .filter { it.bookmarked && it.bookmarkAvailableTo(account) }.toSet()
        if (current != observedMarks) return@bookTransaction null
        val latest = expected?.let { currentCloudBookmark(this, book.id, it, account) ?: return@bookTransaction null }
        if (latest != null && latest.page == position.page && sameMarkOffset(latest, position.sourceOffset, pageStart)) {
            return@bookTransaction writeCloudBookmarkLabel(book.id, latest, position.bookmarkLabel, account)
        }
        val stored = storeCloudBookmark(book.id, position, pageStart, account) ?: return@bookTransaction null
        if (latest != null) removeBookmark(this, book.id, latest)
        stored
    }

    internal fun updateCloudBookmarkLabel(id: String, expected: PageMark, label: String, account: String): PageMark? = bookTransaction {
        if (!canUseCloudOriginal(id, account)) return@bookTransaction null
        val latest = currentCloudBookmark(this, id, expected, account) ?: return@bookTransaction null
        writeCloudBookmarkLabel(id, latest, label, account)
    }

    // Both callers revalidate the slot inside the same transaction. Bind the incoming
    // name to its source account without replacing a note edited during the pull.
    private fun SQLiteDatabase.writeCloudBookmarkLabel(id: String, latest: PageMark, label: String, account: String): PageMark? {
        val changed = update("page_marks", ContentValues().apply {
            put("bookmark_label", label)
            put("cloud_bookmark_owner", account)
        }, "book_id = ? AND page = ? AND slot = ?", markKey(id, latest))
        return if (changed == 1) latest.copy(bookmarkLabel = label, cloudBookmarkOwner = account) else null
    }

    internal fun removeCloudBookmark(id: String, expected: PageMark, account: String, book: Book? = null): Boolean = bookTransaction {
        if (book == null) {
            if (!canUseCloudOriginal(id, account)) return@bookTransaction false
        } else if (book.id != id || !matchesCloudBookmarkBook(book, account)) return@bookTransaction false
        val latest = currentCloudBookmark(this, id, expected, account) ?: return@bookTransaction false
        removeBookmark(this, id, latest)
        true
    }

    private fun SQLiteDatabase.matchesCloudBookmarkBook(book: Book, account: String): Boolean = rawQuery(
        "SELECT text_encoding_override FROM books WHERE id = ? AND (cloud_original_owner IS NULL OR cloud_original_owner = ?)",
        arrayOf(book.id, account)
    ).use { it.moveToFirst() && it.getString(0) == book.textEncodingOverride }

    private fun currentCloudBookmark(db: SQLiteDatabase, id: String, expected: PageMark, account: String): PageMark? =
        pageMarks(db, id, expected.page).firstOrNull {
            it.slot == expected.slot && it.bookmarked && it.sourceOffset == expected.sourceOffset &&
                it.bookmarkLabel == expected.bookmarkLabel && it.cloudBookmarkOwner == expected.cloudBookmarkOwner &&
                it.bookmarkAvailableTo(account)
        }

    internal fun applyCloudPosition(expected: Book, position: PageMark, account: String,
                                    document: NativeDocument? = null): Boolean = bookTransaction {
        update("books", ContentValues().apply {
            put("page", position.page)
            put("source_offset", position.sourceOffset)
            put("reading_page_count", document?.physicalPageCount)
            put("opened", System.currentTimeMillis())
            put("cloud_progress_owner", account)
            putNull("publication_viewport")
        }, """id = ? AND page = ? AND opened = ? AND source_offset IS ? AND text_encoding_override IS ?
            AND (cloud_original_owner IS NULL OR cloud_original_owner = ?)
            AND (cloud_progress_owner IS NULL OR cloud_progress_owner = ?)""",
            arrayOf(expected.id, expected.page.toString(), expected.opened.toString(), expected.sourceOffset?.toString(),
                expected.textEncodingOverride, account, account)) == 1
    }

    private fun SQLiteDatabase.canUseCloudOriginal(id: String, account: String): Boolean = rawQuery(
        "SELECT 1 FROM books WHERE id = ? AND (cloud_original_owner IS NULL OR cloud_original_owner = ?)",
        arrayOf(id, account)
    ).use { it.moveToFirst() }

    private fun removeBookmark(db: SQLiteDatabase, id: String, mark: PageMark) {
        val where = "book_id = ? AND page = ? AND slot = ?"
        val args = markKey(id, mark)
        val removed = db.delete("page_marks", "$where AND note = ''", args)
        if (removed == 0) db.update("page_marks", ContentValues().apply {
            put("bookmarked", false)
            put("bookmark_label", "")
        }, where, args)
    }

    private fun pageMarks(db: SQLiteDatabase, id: String, page: Int) =
        readMarks(db, "book_id = ? AND page = ?", arrayOf(id, page.toString()))

    private fun sameMarkOffset(mark: PageMark, offset: Int?, pageStart: Int?) =
        (mark.sourceOffset ?: pageStart) == (offset ?: pageStart)

    private fun markKey(id: String, mark: PageMark) = arrayOf(id, mark.page.toString(), mark.slot.toString())

    private fun insertMark(db: SQLiteDatabase, id: String, mark: PageMark, conflict: Int) {
        db.insertWithOnConflict("page_marks", null, ContentValues().apply {
            put("book_id", id)
            put("page", mark.page)
            put("note", mark.note)
            put("source_offset", mark.sourceOffset)
            put("slot", mark.slot)
            put("bookmarked", mark.bookmarked)
            put("cloud_bookmark_owner", mark.cloudBookmarkOwner)
            put("bookmark_label", mark.bookmarkLabel)
        }, conflict).also { if (conflict != SQLiteDatabase.CONFLICT_IGNORE) check(it != -1L) }
    }

    fun deleteMark(id: String, page: Int, slot: Int = 0) {
        writableDatabase.delete("page_marks", "book_id = ? AND page = ? AND slot = ?", arrayOf(id, page.toString(), slot.toString()))
    }

    fun setContinueHidden(id: String, hidden: Boolean) = update(id, ContentValues().apply {
        put("continue_hidden", hidden)
        put("continue_visibility_selected", true)
    })

    fun setPosition(id: String, page: Int, sourceOffset: Int? = null, reopened: Boolean = false,
                    readingPageCount: Int? = null) {
        val values = ContentValues().apply {
            if (reopened && readingPageCount == null) putNull("reading_page_count")
            readingPageCount?.takeIf { it > 0 }?.let { put("reading_page_count", it) }
            put("opened", System.currentTimeMillis())
            put("page", page)
            put("source_offset", sourceOffset)
        }
        if (reopened) {
            bookTransaction {
                execSQL("""UPDATE books SET continue_hidden = 0, continue_visibility_selected = 1
                           WHERE id = ? AND continue_hidden = 1""", arrayOf(id))
                update("books", values, "id = ?", arrayOf(id))
            }
        } else {
            update(id, values)
        }
    }

    internal fun saveReaderViewport(id: String, origin: ReaderOrigin) {
        val saved = origin.saveCheckpoint().toString()
        writableDatabase.execSQL(
            "UPDATE books SET publication_viewport = ? WHERE id = ? AND page = ? AND source_offset IS ?",
            arrayOf(saved, id, origin.page, origin.sourceOffset)
        )
    }

    internal fun setReadingLayout(id: String, layout: ReaderLayout) = update(id, ContentValues().apply {
        put("reading_layout_override", layout.name)
    })

    internal fun publicationViewport(id: String, page: Int, offset: Int?): FixedReaderViewport? =
        readerViewport(id, page, offset)?.fixedViewport

    internal fun readerViewport(id: String, page: Int, offset: Int?): ReaderOrigin? =
        readableDatabase.rawQuery("SELECT publication_viewport FROM books WHERE id = ?", arrayOf(id)).use { row ->
            if (!row.moveToFirst() || row.isNull(0)) return@use null
            val origin = runCatching { restoreOriginCheckpoint(org.json.JSONObject(row.getString(0))) }.getOrNull()
            origin?.takeIf { it.page == page && it.sourceOffset == offset }
        }

    fun setTextEncoding(id: String, encoding: String?, page: Int, sourceOffset: Int, readingPageCount: Int? = null) =
        update(id, ContentValues().apply {
            put("text_encoding_override", encoding)
            put("reading_page_count", readingPageCount)
            put("page", page)
            put("source_offset", sourceOffset)
        })

    fun remapTextEncoding(
        id: String, encoding: String?, previous: NativeDocument, replacement: NativeDocument,
        page: Int, sourceOffset: Int
    ) = bookTransaction {
        if (previous.textEncoding != replacement.textEncoding) {
            val slots = mutableMapOf<Int, Int>()
            val migratedMarks = marks(id).map { mark ->
                val old = mark.sourceOffset ?: checkNotNull(previous.sourceOffset(mark.page))
                val moved = replacement.remapTextOffset(previous, old)
                val targetPage = checkNotNull(replacement.pageAtOffset(moved))
                val slot = slots.getOrDefault(targetPage, 0)
                slots[targetPage] = slot + 1
                mark.copy(page = targetPage, sourceOffset = moved, slot = slot)
            }
            val migratedHighlights = highlightEntries(id).map { entry ->
                val start = checkNotNull(previous.sourceOffset(entry.start.page)) + entry.start.start
                val end = checkNotNull(previous.sourceOffset(entry.end.page)) + entry.end.end
                if (!previous.textHighlightSegments(start, end).matchesTextRanges(entry.segments)) {
                    throw TextEncodingFailure(R.string.encoding_highlight_unverified)
                }
                val lower = replacement.remapTextOffset(previous, start)
                val upper = replacement.remapTextOffset(previous, end, roundUp = true)
                val segments = replacement.textHighlightSegments(lower, upper)
                if (segments.isEmpty()) throw TextEncodingFailure(R.string.encoding_highlight_unmapped)
                HighlightEntry.fromSegments(segments.map { it.copy(style = entry.style, noteOnly = entry.noteOnly) }, entry.note)
            }
            val prior = rawQuery("SELECT id,previous_page,previous_offset FROM reread_rounds WHERE book_id = ? AND finished IS NULL",
                arrayOf(id)).use { rows ->
                if (!rows.moveToFirst()) null else Triple(rows.getLong(0), rows.getInt(1), if (rows.isNull(2)) null else rows.getInt(2))
            }
            if (prior != null) {
                val moved = replacement.remapTextOffset(previous, prior.third ?: previous.sourceOffset(prior.second) ?: 0)
                update("reread_rounds", ContentValues().apply {
                    put("previous_page", checkNotNull(replacement.pageAtOffset(moved)))
                    put("previous_offset", moved)
                    putNull("previous_viewport")
                }, "id = ?", arrayOf(prior.first.toString()))
            }
            delete("page_marks", "book_id = ?", arrayOf(id))
            migratedMarks.forEach { insertMark(this, id, it, SQLiteDatabase.CONFLICT_ABORT) }
            delete("text_highlights", "book_id = ?", arrayOf(id))
            delete("epub_highlight_segments", "book_id = ?", arrayOf(id))
            for (entry in migratedHighlights) {
                if (entry.groupId == null) insertHighlight(this, id, entry.start, entry.note)
                else insertHighlightGroup(this, id, entry)
            }
        }
        setTextEncoding(id, encoding, page, sourceOffset, replacement.pageCount)
    }

    internal fun upgradeVerticalPagination(id: String, old: Epub, replacement: Epub): Book = bookTransaction {
        val book = books().first { it.id == id }
        if (book.keepVerticalRunsTogether) return@bookTransaction book
        check(!old.keepVerticalRunsTogether && replacement.keepVerticalRunsTogether && old.hasSamePaginationText(replacement))
        check(recognizedPages(id).isEmpty() && pdfHighlights(id).isEmpty())

        fun position(page: Int, offset: Int?): Pair<Int, Int> {
            val source = checkNotNull(old.paginationOffset(page, offset ?: 0))
            return checkNotNull(replacement.paginationPosition(source))
        }

        fun readingOrigin(page: Int, offset: Int?, viewport: ReaderOrigin?): ReaderOrigin {
            val (newPage, newOffset) = position(page, offset ?: viewport?.continuousTextOffset ?: viewport?.pagedTextOffset)
            if (viewport == null) return ReaderOrigin(newPage, newOffset)
            if (old.text(page) == replacement.text(newPage)) return viewport.copy(page = newPage, sourceOffset = newOffset)
            fun movedOffset(value: Int?): Int? =
                value?.let { position(page, it) }?.takeIf { it.first == newPage }?.second
            return ReaderOrigin(newPage, newOffset,
                continuousTextOffset = movedOffset(viewport.continuousTextOffset),
                pagedTextOffset = movedOffset(viewport.pagedTextOffset))
        }

        val origin = readingOrigin(book.page, book.sourceOffset, readerViewport(id, book.page, book.sourceOffset))
        val slots = mutableMapOf<Int, Int>()
        val newMarks = marks(id).map { mark ->
            val (page, offset) = position(mark.page, mark.sourceOffset)
            val slot = slots.getOrDefault(page, 0)
            slots[page] = slot + 1
            mark.copy(page = page, sourceOffset = offset, slot = slot)
        }
        val newHighlights = highlightEntries(id).map { entry ->
            val start = checkNotNull(old.paginationOffset(entry.start.page, entry.start.start))
            val end = checkNotNull(old.paginationOffset(entry.end.page, entry.end.end))
            check(entry.segments.all { it.matches(old.text(it.page)) })
            val first = checkNotNull(replacement.paginationPosition(start)).first
            val last = checkNotNull(replacement.paginationPosition(end - 1)).first
            val segments = (first..last).map { page ->
                val pageStart = checkNotNull(replacement.paginationOffset(page, 0))
                val text = replacement.text(page)
                val lower = (start - pageStart).coerceAtLeast(0)
                val upper = (end - pageStart).coerceAtMost(text.length)
                TextHighlight(page, lower, upper, text.substring(lower, upper), entry.style, entry.noteOnly)
            }
            check(segments.joinToString("") { it.quote } == entry.quote)
            HighlightEntry.fromSegments(segments, entry.note)
        }
        check(newHighlights.distinctBy { entry -> entry.segments.map {
            it.copy(style = PdfMarkStyle.AMBER, noteOnly = false)
        } }.size == newHighlights.size)
        val rereads = rawQuery("SELECT id,previous_page,previous_offset,previous_viewport FROM reread_rounds WHERE book_id = ?",
            arrayOf(id)).use { rows ->
            buildList {
                while (rows.moveToNext()) {
                    val page = rows.getInt(1)
                    val offset = if (rows.isNull(2)) null else rows.getInt(2)
                    val viewport = rows.getString(3)?.let { restoreOriginCheckpoint(org.json.JSONObject(it)) }
                        ?.takeIf { it.page == page && it.sourceOffset == offset }
                    add(rows.getLong(0) to readingOrigin(page, offset, viewport))
                }
            }
        }
        delete("page_marks", "book_id = ?", arrayOf(id))
        newMarks.forEach { insertMark(this, id, it, SQLiteDatabase.CONFLICT_ABORT) }
        delete("text_highlights", "book_id = ?", arrayOf(id))
        delete("epub_highlight_segments", "book_id = ?", arrayOf(id))
        for (entry in newHighlights) {
            if (entry.groupId == null) insertHighlight(this, id, entry.start, entry.note)
            else insertHighlightGroup(this, id, entry)
        }
        for ((round, mapped) in rereads) {
            update("reread_rounds", ContentValues().apply {
                put("previous_page", mapped.page)
                put("previous_offset", mapped.sourceOffset)
                put("previous_viewport", mapped.saveCheckpoint().toString())
            }, "id = ?", arrayOf(round.toString()))
        }
        update("books", ContentValues().apply {
            put("page", origin.page)
            put("source_offset", origin.sourceOffset)
            put("keep_vertical_runs", 1)
            put("reading_page_count", replacement.pageCount)
            put("publication_viewport", origin.saveCheckpoint().toString())
        }, "id = ?", arrayOf(id))
        book.copy(page = origin.page, sourceOffset = origin.sourceOffset, keepVerticalRunsTogether = true,
            readingPageCount = replacement.pageCount)
    }

    fun recognizedPages(id: String): Map<Int, String> = readableDatabase.rawQuery(
        "SELECT page,text FROM recognized_pages WHERE book_id = ? ORDER BY page", arrayOf(id)
    ).use { rows ->
        buildMap { while (rows.moveToNext()) put(rows.getInt(0), rows.getString(1)) }
    }

    fun saveOcr(id: String, page: Int, text: String) {
        require(page >= 0 && text.length <= 4_194_304 && '\u0000' !in text)
        if (text.isEmpty()) writableDatabase.delete("recognized_pages", "book_id = ? AND page = ?", arrayOf(id, page.toString()))
        else insertOcr(writableDatabase, id, page, text, SQLiteDatabase.CONFLICT_REPLACE)
    }

    private fun insertOcr(db: SQLiteDatabase, id: String, page: Int, text: String, conflict: Int) {
        db.insertWithOnConflict("recognized_pages", null, ContentValues().apply {
            put("book_id", id)
            put("page", page)
            put("text", text)
        }, conflict)
    }

    internal fun rereads(id: String): List<ReadingExchange.Round> = readableDatabase.rawQuery(
        "SELECT exchange_id, started, finished FROM reread_rounds WHERE book_id = ? ORDER BY id", arrayOf(id)
    ).use { cursor ->
        buildList {
            while (cursor.moveToNext()) {
                add(ReadingExchange.Round(cursor.getString(0), cursor.getLong(1),
                    if (cursor.isNull(2)) null else cursor.getLong(2)))
            }
        }
    }

    internal fun collections(): List<CollectionShelf> {
        val shelves = linkedMapOf<Long, Pair<String, MutableSet<String>>>()
        readableDatabase.rawQuery(
            """SELECT s.id, s.name, b.book_id FROM collection_shelves s
               LEFT JOIN collection_books b ON b.collection_id = s.id ORDER BY s.id, b.book_id""", null
        ).use { cursor ->
            while (cursor.moveToNext()) {
                val item = shelves.getOrPut(cursor.getLong(0)) { cursor.getString(1) to linkedSetOf() }
                if (!cursor.isNull(2)) item.second.add(cursor.getString(2))
            }
        }
        return shelves.map { (id, item) -> CollectionShelf(id, item.first, item.second) }
    }

    internal fun saveCollection(rawName: String, id: Long? = null) = saveCollection(rawName, id, emptySet())

    internal fun saveCollection(rawName: String, id: Long?, bookIDs: Set<String>) = bookTransaction {
        val name = rawName.trim()
        val key = collectionKey(name)
        if (key.isEmpty() || name.length > 80 || name.any { it.isISOControl() }) {
            throw CollectionNameFailure(R.string.shelf_invalid_name)
        }
        val existing = collectionID(this, key)
        if (key == FAVORITE_COLLECTION || (existing != null && existing != id)) {
            throw CollectionNameFailure(R.string.shelf_duplicate_name)
        }
        val values = collectionValues(name, key)
        if (id == null) insertOrThrow("collection_shelves", null, values).also { created ->
            if (bookIDs.isNotEmpty()) appendCollectionMembers(this, created, bookIDs)
        } else update("collection_shelves", values, "id = ?", arrayOf(id.toString())).toLong()
    }

    internal fun removeCollection(id: Long) = bookTransaction {
        delete("shelf_order", "shelf = ?", arrayOf(ShelfOrder.collection(id)))
        delete("collection_shelves", "id = ?", arrayOf(id.toString()))
    }

    internal fun toggleCollection(id: Long, bookID: String) = bookTransaction {
        if (delete("collection_books", "collection_id = ? AND book_id = ?", arrayOf(id.toString(), bookID)) == 0) {
            appendCollectionMembers(this, id, setOf(bookID))
        } else {
            delete("shelf_order", "shelf = ? AND book_id = ?", arrayOf(ShelfOrder.collection(id), bookID))
        }
        Unit
    }

    internal fun updateCollectionMembers(id: Long, adding: Set<String>, removing: Set<String>) = bookTransaction {
        for (bookID in removing) {
            delete("collection_books", "collection_id = ? AND book_id = ?", arrayOf(id.toString(), bookID))
        }
        appendCollectionMembers(this, id, adding)
    }

    private fun pruneCollectionRanks(db: SQLiteDatabase, id: Long) {
        // Older versions kept ranks for removed members. Drop them before a re-add can revive them.
        db.delete("shelf_order", "shelf = ? AND book_id NOT IN (SELECT book_id FROM collection_books WHERE collection_id = ?)",
            arrayOf(ShelfOrder.collection(id), id.toString()))
    }

    private fun appendCollectionMembers(db: SQLiteDatabase, id: Long, adding: Set<String>) {
        pruneCollectionRanks(db, id)
        if (adding.isEmpty()) return
        val shelf = ShelfOrder.collection(id)
        val members = db.rawQuery(
            """SELECT m.book_id, r.rank FROM collection_books m
               JOIN books b ON b.id = m.book_id
               LEFT JOIN shelf_order r ON r.shelf = ? AND r.book_id = m.book_id
               WHERE m.collection_id = ? ORDER BY b.imported, b.id""", arrayOf(shelf, id.toString())
        ).use { cursor ->
            buildMap {
                while (cursor.moveToNext()) put(cursor.getString(0), if (cursor.isNull(1)) null else cursor.getLong(1))
            }
        }
        val append = CollectionOrder.append(members, adding)
        for ((bookID, rank) in append) {
            if (bookID !in members) addCollectionMember(db, id, bookID)
            db.execSQL("""INSERT INTO shelf_order(shelf, book_id, rank)
                SELECT ?, book_id, ? FROM collection_books WHERE collection_id = ? AND book_id = ?""",
                arrayOf<Any>(shelf, rank, id, bookID))
        }
    }

    private fun collectionID(db: SQLiteDatabase, key: String): Long? = db.rawQuery(
        "SELECT id FROM collection_shelves WHERE name_key = ?", arrayOf(key)
    ).use { if (it.moveToFirst()) it.getLong(0) else null }

    private fun collectionValues(name: String, key: String) = ContentValues().apply {
        put("name", name)
        put("name_key", key)
    }

    private fun addCollectionMember(db: SQLiteDatabase, id: Long, bookID: String) {
        db.execSQL("""INSERT OR IGNORE INTO collection_books(collection_id, book_id)
            SELECT ?, id FROM books WHERE id = ? AND EXISTS (SELECT 1 FROM collection_shelves WHERE id = ?)""",
            arrayOf(id, bookID, id))
    }

    internal fun shelfOrder(): Map<String, List<String>> = readableDatabase.rawQuery(
        "SELECT shelf, book_id FROM shelf_order ORDER BY shelf, rank", null
    ).use { cursor ->
        val ranks = linkedMapOf<String, MutableList<String>>()
        while (cursor.moveToNext()) ranks.getOrPut(cursor.getString(0)) { mutableListOf() }.add(cursor.getString(1))
        ranks
    }

    internal fun manuallyOrdered(candidates: List<Book>, shelf: String): List<Book> {
        val ranks = shelfOrder()[shelf].orEmpty()
        val byID = candidates.associateBy { it.id }
        val ranked = ranks.toHashSet()
        val appended = LibrarySort.MANUAL.apply(candidates.filterNot { it.id in ranked })
        return ranks.mapNotNull { byID[it] } + appended
    }

    internal fun saveManualOrder(shelf: String, ids: List<String>) = bookTransaction {
        replaceShelfOrder(this, shelf, ids.distinct())
    }

    private fun replaceShelfOrder(db: SQLiteDatabase, shelf: String, ids: List<String>) {
        db.delete("shelf_order", "shelf = ?", arrayOf(shelf))
        ids.forEachIndexed { rank, id ->
            db.execSQL("""INSERT INTO shelf_order(shelf, book_id, rank)
                SELECT ?, id, ? FROM books WHERE id = ?""", arrayOf(shelf, rank, id))
        }
    }

    internal fun applyExchange(changes: List<ReadingExchange.Change>, shelves: List<CollectionShelf> = emptyList(),
                               ranks: Map<String, List<String>> = emptyMap()) {
        val db = writableDatabase
        db.beginTransaction()
        try {
            val availableIDs = books().filter { file(it).isFile }.mapTo(mutableSetOf(), Book::id)
            val withoutProgress = "opened = 0 AND page = 0 AND source_offset IS NULL"
            for (change in changes) {
                if (change.id !in availableIDs) continue
                change.title?.let { title ->
                    db.execSQL("UPDATE books SET original_title = title, title = ? WHERE id = ? AND original_title IS NULL AND title != ?",
                        arrayOf(title, change.id, title))
                }
                change.author?.let { author ->
                    val current = db.rawQuery("SELECT author FROM books WHERE id = ? AND author_edited = 0", arrayOf(change.id)).use {
                        if (it.moveToFirst()) it.getString(0) else null
                    }
                    if (current?.isBlank() == true) {
                        db.update("books", ContentValues().apply { put("author", author) }, "id = ?", arrayOf(change.id))
                    }
                }
                change.epubReadingLayout?.let { layout ->
                    db.update("books", ContentValues().apply { put("reading_layout_override", layout.name) },
                        "id = ? AND reading_layout_override IS NULL", arrayOf(change.id))
                }
                if (change.favorite) {
                    db.update("books", ContentValues().apply { put("favorite", true) }, "id = ?", arrayOf(change.id))
                }
                change.finished?.let { date ->
                    db.update("books", ContentValues().apply { put("finished", date) },
                        "id = ? AND $withoutProgress AND finished IS NULL AND COALESCE(want_to_read, 0) = 0", arrayOf(change.id))
                }
                if (change.hideFromContinue) {
                    db.update("books", ContentValues().apply { put("continue_hidden", true) },
                        "id = ? AND continue_visibility_selected = 0", arrayOf(change.id))
                }
                if (change.wantToRead) {
                    db.update("books", ContentValues().apply { put("want_to_read", true) },
                        "id = ? AND $withoutProgress AND finished IS NULL AND want_to_read IS NULL", arrayOf(change.id))
                }
                val incomingActive = change.rounds.firstOrNull { it.finished == null }
                val acceptsActive = incomingActive != null && db.rawQuery(
                    """SELECT 1 FROM books WHERE id = ? AND $withoutProgress AND finished IS NOT NULL
                       AND NOT EXISTS (SELECT 1 FROM reread_rounds WHERE book_id = books.id
                           AND (finished IS NULL OR exchange_id = ?))""",
                    arrayOf(change.id, incomingActive.id)
                ).use { it.moveToFirst() }
                if ((change.page != null && incomingActive == null) || acceptsActive) {
                    db.update("books", ContentValues().apply {
                        put("opened", change.opened ?: incomingActive?.started ?: System.currentTimeMillis())
                        put("page", change.page ?: 0)
                        put("source_offset", change.offset)
                        put("reading_page_count", change.physicalPageCount)
                    }, """id = ? AND $withoutProgress AND NOT EXISTS (
                        SELECT 1 FROM reread_rounds WHERE book_id = books.id AND finished IS NULL
                    )""", arrayOf(change.id))
                }
                for (round in change.rounds) {
                    if (round.finished == null && !acceptsActive) continue
                    db.insertWithOnConflict("reread_rounds", null, ContentValues().apply {
                        put("book_id", change.id)
                        put("exchange_id", round.id)
                        put("started", round.started)
                        put("finished", round.finished)
                        put("previous_page", 0)
                    }, SQLiteDatabase.CONFLICT_IGNORE)
                }
                if (change.marks.isNotEmpty()) {
                    val current = marks(change.id).groupBy(PageMark::page).mapValues { it.value.toMutableList() }.toMutableMap()
                    for (mark in change.marks) {
                        val pageMarks = current.getOrPut(mark.page) { mutableListOf() }
                        val pageStart = change.markPageStarts[mark.page]
                        val exact = pageMarks.indexOfFirst { it.sourceOffset == mark.sourceOffset }
                            .takeIf { it >= 0 } ?: pageMarks.indexOfFirst {
                            (it.sourceOffset ?: pageStart) == (mark.sourceOffset ?: pageStart)
                        }
                        if (exact >= 0) {
                            val local = pageMarks[exact]
                            val combined = local.copy(note = local.note.ifEmpty { mark.note },
                                bookmarked = local.bookmarked || mark.bookmarked)
                            if (local != combined) {
                                db.update("page_marks", ContentValues().apply {
                                    put("note", combined.note)
                                    put("bookmarked", combined.bookmarked)
                                },
                                    "book_id = ? AND page = ? AND slot = ?",
                                    markKey(change.id, local))
                                pageMarks[exact] = combined
                            }
                            continue
                        }
                        if (pageStart == null && pageMarks.isNotEmpty() &&
                            (mark.sourceOffset == null || pageMarks.any { it.sourceOffset == null })) continue
                        val inserted = mark.copy(slot = (pageMarks.maxOfOrNull(PageMark::slot) ?: -1) + 1)
                        insertMark(db, change.id, inserted, SQLiteDatabase.CONFLICT_IGNORE)
                        pageMarks.add(inserted)
                    }
                }
                for (highlight in change.highlights) insertHighlight(db, change.id, highlight, change.highlightNotes[highlight].orEmpty())
                for (group in change.highlightGroups) insertHighlightGroup(db, change.id, group)
                for (mark in change.pdfHighlights) insertPdfHighlight(db, change.id, mark)
                for ((page, text) in change.recognized) insertOcr(db, change.id, page, text, SQLiteDatabase.CONFLICT_IGNORE)
            }
            fun appendOrder(wireKey: String, localKey: String, eligible: Set<String>) {
                if (ranks[wireKey].isNullOrEmpty()) return
                val current = db.rawQuery("SELECT book_id FROM shelf_order WHERE shelf = ? ORDER BY rank",
                    arrayOf(localKey)).use { cursor ->
                    buildList { while (cursor.moveToNext()) add(cursor.getString(0)) }
                }
                val ranked = current.toHashSet()
                val additions = ranks[wireKey].orEmpty().filter { it in eligible && ranked.add(it) }
                if (additions.isNotEmpty()) replaceShelfOrder(db, localKey, current + additions)
            }
            for (shelf in shelves) {
                val key = collectionKey(shelf.name)
                val target = collectionID(db, key)
                    ?: db.insertOrThrow("collection_shelves", null, collectionValues(shelf.name, key))
                val members = shelf.bookIDs.intersect(availableIDs)
                pruneCollectionRanks(db, target)
                for (bookID in members) addCollectionMember(db, target, bookID)
                appendOrder(ShelfOrder.collection(shelf.id), ShelfOrder.collection(target), members)
            }
            if (ranks.keys.any { it in ShelfOrder.builtIn }) {
                val currentBooks = books()
                for (key in ShelfOrder.builtIn.intersect(ranks.keys)) {
                    val eligible = currentBooks.filter { it.id in availableIDs && ShelfOrder.includes(it, key) }
                    appendOrder(key, key, eligible.mapTo(mutableSetOf(), Book::id))
                }
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    fun startReread(id: String, now: Long = System.currentTimeMillis()): Boolean =
        beginReread(id, now, restarting = false)

    fun restartReread(id: String, now: Long = System.currentTimeMillis()): Boolean =
        beginReread(id, now, restarting = true)

    private fun beginReread(id: String, now: Long, restarting: Boolean): Boolean = bookTransaction {
        val book = books().firstOrNull { it.id == id && it.finished != null && it.isRereading == restarting }
            ?: return@bookTransaction false
        if (restarting) {
            // Keep the same exchange ID and the snapshot taken before this round.
            check(update("reread_rounds", ContentValues().apply { put("started", now) },
                "book_id = ? AND finished IS NULL", arrayOf(id)) == 1)
        } else {
            insertOrThrow("reread_rounds", null, ContentValues().apply {
                put("book_id", id)
                put("started", now)
                put("exchange_id", UUID.randomUUID().toString().replace("-", ""))
                put("previous_page", book.page)
                put("previous_offset", book.sourceOffset)
                put("previous_viewport", readerViewport(id, book.page, book.sourceOffset)?.saveCheckpoint()?.toString())
            })
        }
        update("books", ContentValues().apply {
            put("page", 0)
            putNull("publication_viewport")
            putNull("source_offset")
            put("opened", now)
            if (book.hiddenFromContinue) {
                put("continue_hidden", false)
                put("continue_visibility_selected", true)
            }
        }, "id = ?", arrayOf(id))
        true
    }

    fun markFinished(id: String, now: Long = System.currentTimeMillis()) = bookTransaction {
        val completedRound = update("reread_rounds", ContentValues().apply {
            put("finished", now)
            putNull("previous_viewport")
        }, "book_id = ? AND finished IS NULL", arrayOf(id)) > 0
        update("books", ContentValues().apply { put("finished", now); putNull("want_to_read") },
            if (completedRound) "id = ?" else "id = ? AND finished IS NULL", arrayOf(id))
    }

    fun cancelReread(id: String): Boolean = bookTransaction {
        val prior = rawQuery(
            "SELECT previous_page,previous_offset,previous_viewport FROM reread_rounds WHERE book_id = ? AND finished IS NULL",
            arrayOf(id)
        ).use { row ->
            if (!row.moveToFirst()) return@use null
            ContentValues().apply {
                put("page", row.getInt(0))
                if (row.isNull(1)) putNull("source_offset") else put("source_offset", row.getInt(1))
                put("publication_viewport", row.getString(2))
            }
        } ?: return@bookTransaction false
        delete("reread_rounds", "book_id = ? AND finished IS NULL", arrayOf(id))
        update("books", prior, "id = ?", arrayOf(id))
        true
    }

    fun editFinishedDate(id: String, date: Long, now: Long = System.currentTimeMillis()) {
        if (date <= now) writableDatabase.update("books", ContentValues().apply { put("finished", date) },
            "id = ? AND finished IS NOT NULL", arrayOf(id))
    }

    private fun <T> bookTransaction(block: SQLiteDatabase.() -> T): T {
        val db = writableDatabase
        db.beginTransaction()
        try {
            val result = db.block()
            db.setTransactionSuccessful()
            return result
        } finally { db.endTransaction() }
    }

    fun setWantToRead(id: String, value: Boolean) {
        writableDatabase.update("books", ContentValues().apply { put("want_to_read", value) },
            "id = ? AND finished IS NULL", arrayOf(id))
    }

    fun editBookDetails(id: String, rawTitle: String, rawAuthor: String): Boolean {
        val title = rawTitle.trim()
        val author = rawAuthor.trim()
        if (title.isEmpty() || listOf(title, author).any { it.length > 65_536 || '\u0000' in it }) return false
        writableDatabase.execSQL(
            """UPDATE books SET original_title = CASE WHEN title != ? THEN COALESCE(original_title, title) ELSE original_title END,
               author_edited = CASE WHEN author != ? THEN 1 ELSE author_edited END, title = ?, author = ?
               WHERE id = ?""", arrayOf(title, author, title, author, id)
        )
        return true
    }

    fun setFinished(id: String, date: Long?) = update(id, ContentValues().apply { put("finished", date) })

    fun setFavorite(id: String, favorite: Boolean) = update(id, ContentValues().apply { put("favorite", favorite) })

    internal fun setFavorites(ids: Set<String>, favorite: Boolean) = bookTransaction {
        val values = ContentValues().apply { put("favorite", favorite) }
        for (id in ids) update("books", values, "id = ?", arrayOf(id))
    }

    private fun update(id: String, values: ContentValues) {
        writableDatabase.update("books", values, "id = ?", arrayOf(id))
    }
}

enum class TextEncoding(val titleResource: Int, val charsetName: String?) {
    AUTOMATIC(R.string.encoding_automatic, null), UTF8(R.string.encoding_utf8, "UTF-8"),
    UTF16LE(R.string.encoding_utf16le, "UTF-16LE"), UTF16BE(R.string.encoding_utf16be, "UTF-16BE"),
    UTF32LE(R.string.encoding_utf32le, "UTF-32LE"), UTF32BE(R.string.encoding_utf32be, "UTF-32BE"),
    GB18030(R.string.encoding_gb18030, "GB18030"), BIG5(R.string.encoding_big5, "Big5"),
    WINDOWS1252(R.string.encoding_windows1252, "windows-1252"),
    SHIFT_JIS(R.string.encoding_shift_jis, "Shift_JIS"),
    BIG5_HKSCS(R.string.encoding_big5_hkscs, "Big5-HKSCS"),
    EUC_KR(R.string.encoding_euc_kr, "EUC-KR"),
    WINDOWS1256(R.string.encoding_windows1256, "windows-1256");

    val charset: Charset get() = Charset.forName(checkNotNull(charsetName))
    val isAvailable: Boolean get() = charsetName?.let(Charset::isSupported) ?: true

    companion object {
        fun fromStored(value: String?): TextEncoding = entries.firstOrNull { it.name == value } ?: AUTOMATIC
    }
}

internal class DocumentReadFailure(val messageResource: Int) : IllegalArgumentException()
internal class PdfOpenFailure(val messageResource: Int, cause: Exception) : java.io.IOException(cause)
internal class TextEncodingFailure(val messageResource: Int, val encoding: TextEncoding? = null) : IllegalStateException()

sealed class NativeDocument(val format: String) : AutoCloseable {
    data class FixedContentsPosition(val x: Float?, val y: Float?)

    data class ContentsEntry(val page: Int, val title: String, val depth: Int = 0, val offset: Int? = null,
                             val fixedPosition: FixedContentsPosition? = null, val fixedEpubFragment: String? = null)

    open fun contents(): List<ContentsEntry> = (0 until pageCount).mapNotNull { page ->
        pageTitle(page).takeIf { it.isNotBlank() }?.let { ContentsEntry(page, it) }
    }

    open val navigationContents: List<ContentsEntry> by lazy { contents() }
    open val textPaginationPending: Boolean get() = false
    open fun finishTextPagination(): (() -> Unit)? = null

    fun sectionAt(page: Int, offset: Int? = null): ContentsEntry? =
        navigationContents.asSequence()
            .filter { it.page < page || (it.page == page && (it.offset ?: 0) <= (offset ?: 0)) }
            .maxWithOrNull(compareBy<ContentsEntry> { it.page }.thenBy { it.offset ?: 0 })

    data class Illustration(val offset: Int, val resource: String, val description: String, val textLength: Int = 0)
    open fun illustrations(page: Int): List<Illustration> = emptyList()
    open fun illustrationBitmap(resource: String): Bitmap? = null
    abstract val pageCount: Int
    internal open val plainTextSource: String? get() = null
    internal val readerParagraphDirections by lazy {
        (plainTextSource ?: (this as? Epub)?.paragraphText)?.let(::ReaderParagraphDirections)
    }
    val hasFixedPages get() = format == "PDF" || format == "CBZ" || format == "AZW4"
    // Reflowable counts describe source blocks, even at a chapter start with no offset.
    internal val physicalPageCount: Int?
        get() = if (hasFixedPages || this is Epub && fixedSheets.isNotEmpty()) pageCount else null
    open val title: String? = null
    open val author: String = ""
    open val rightToLeft: Boolean = false
    open fun pageTitle(page: Int): String = ""
    open fun sourceOffset(page: Int): Int? = null
    open fun pageAtOffset(offset: Int): Int? = null
    open val textEncoding: String? = null
    open fun remapTextOffset(previous: NativeDocument, offset: Int, roundUp: Boolean = false): Int = offset
    open fun text(page: Int): String? = null
    data class Emphasis(val start: Int, val end: Int, val style: Int)
    open fun emphasis(page: Int): List<Emphasis> = emptyList()
    internal data class TextSearchWindow(val text: String, val pageLength: Int)
    internal open fun textSearchWindow(page: Int, lookahead: Int): TextSearchWindow {
        val body = text(page).orEmpty()
        return TextSearchWindow(body, body.length)
    }
    open val pdfSource: File? = null
    open val pdfPageLabels: Map<Int, String> = emptyMap()
    open fun render(page: Int, width: Int): Bitmap? = null
    override fun close() {}

    private class TextDocument(
        private val source: String, private val encoding: TextEncoding, initialPageLimit: Int,
        private val file: File, private val bomBytes: Int
    ) : NativeDocument("TXT") {
        override val plainTextSource get() = source
        private var offsets = pageStarts(initialPageLimit)
        private var pending = source.length - offsets.last() > 1300
        @Volatile private var closed = false
        private var headings = if (pending) emptyList() else detectHeadings(offsets)

        override val textEncoding get() = encoding.charset.name().lowercase()
        override val pageCount get() = offsets.size
        override val textPaginationPending get() = pending
        override val navigationContents get() = headings
        override fun contents() = headings
        override fun sourceOffset(page: Int) = offsets.getOrNull(page)
        override fun pageAtOffset(offset: Int): Int? {
            if (offset !in 0..source.length) return null
            val search = offsets.binarySearch(offset)
            return if (search >= 0) search else -search - 2
        }

        override fun text(page: Int): String {
            val start = offsets[page]
            val end = offsets.getOrNull(page + 1) ?: textPageEnd(source, start)
            return source.substring(start, end)
        }

        override fun textSearchWindow(page: Int, lookahead: Int): TextSearchWindow {
            val start = offsets[page]
            val end = offsets.getOrNull(page + 1) ?: textPageEnd(source, start)
            var searchEnd = end + lookahead.coerceAtMost(source.length - end)
            if (searchEnd < source.length && source[searchEnd].isLowSurrogate()) searchEnd++
            return TextSearchWindow(source.substring(start, searchEnd), end - start)
        }

        override fun remapTextOffset(previous: NativeDocument, offset: Int, roundUp: Boolean): Int {
            val old = previous as? TextDocument ?: return offset.coerceIn(0, source.length)
            val from = offset.coerceIn(0, old.source.length)
            if (from == 0 || old.encoding == encoding) return from.coerceAtMost(source.length)
            val boundary = if (from < old.source.length && old.source[from].isLowSurrogate()) from + (if (roundUp) 1 else -1) else from
            val fallback = from.coerceAtMost(source.length)
            if (old.file != file) return fallback
            val prefixEnd = runCatching { old.bomBytes + old.encodedLength(boundary) }.getOrNull() ?: return fallback
            val tail = if (roundUp && boundary < old.source.length) {
                val end = boundary + Character.charCount(old.source.codePointAt(boundary))
                old.source.substring(boundary, end).toByteArray(old.encoding.charset).size
            } else 0
            for (difference in 0..minOf(4, if (roundUp) tail else prefixEnd)) {
                val end = if (roundUp) prefixEnd + difference else prefixEnd - difference
                if (end <= bomBytes) return 0
                val offsetInNewText = runCatching { decodePrefix(end - bomBytes) }.getOrNull()
                if (offsetInNewText != null) return offsetInNewText
            }
            return fallback
        }

        private fun encodedLength(end: Int): Int {
            val encoder = encoding.charset.newEncoder()
            val input = CharArray(4096)
            val buffer = ByteBuffer.allocate(8192)
            var count = 0
            var start = 0
            do {
                var limit = minOf(start + input.size, end)
                if (limit < end && source[limit].isLowSurrogate()) limit--
                source.toCharArray(input, 0, start, limit)
                val chars = CharBuffer.wrap(input, 0, limit - start)
                while (true) {
                    val result = encoder.encode(chars, buffer, limit == end)
                    if (result.isError) result.throwException()
                    count += buffer.position()
                    buffer.clear()
                    if (result.isUnderflow) break
                }
                check(!chars.hasRemaining())
                start = limit
            } while (start < end)
            val result = encoder.flush(buffer)
            if (result.isError) result.throwException()
            check(result.isUnderflow)
            return count + buffer.position()
        }

        private fun decodePrefix(byteCount: Int): Int? {
            return file.inputStream().use { input ->
                input.channel.position(bomBytes.toLong())
                val prefix = object : FilterInputStream(input) {
                    var remaining = byteCount

                    override fun read(): Int {
                        if (remaining == 0) return -1
                        val value = super.read()
                        if (value >= 0) remaining--
                        return value
                    }

                    override fun read(bytes: ByteArray, offset: Int, length: Int): Int {
                        if (length == 0) return 0
                        if (remaining == 0) return -1
                        val count = super.read(bytes, offset, minOf(length, remaining))
                        if (count > 0) remaining -= count
                        return count
                    }
                }
                InputStreamReader(prefix, encoding.charset.newDecoder()).use { reader ->
                    val chars = CharArray(4096)
                    var decoded = 0
                    while (true) {
                        val count = reader.read(chars)
                        if (count < 0) break
                        if (decoded + count > source.length) return null
                        for (index in 0 until count) if (chars[index] != source[decoded + index]) return null
                        decoded += count
                    }
                    decoded.takeIf { prefix.remaining == 0 }
                }
            }
        }

        override fun finishTextPagination(): (() -> Unit)? {
            if (!pending || closed) return null
            val complete = pageStarts(Int.MAX_VALUE)
            if (closed) return null
            val contents = detectHeadings(complete)
            return {
                offsets = complete
                headings = contents
                pending = false
            }
        }

        override fun close() { closed = true }

        private fun pageStarts(limit: Int): IntArray {
            var start = 0
            val positions = ArrayList<Int>(minOf(limit, source.length / 1300 + 1))
            while (positions.size < limit && !closed) {
                positions.add(start)
                if (source.length - start <= 1300) break
                start = textPageEnd(source, start)
            }
            return positions.toIntArray()
        }

        private fun detectHeadings(starts: IntArray): List<ContentsEntry> {
            val numberedCjk = Regex(
                """第\h*[0-9０-９〇○零一二两兩三四五六七八九十百千万萬亿億壹贰貳叁參壱弐参肆伍陆陸柒捌玖拾佰仟廿卅卌]{1,12}\h*([章回话話篇編卷巻部节節])(.*)"""
            )
            val numberedEnglish = Regex("""(Chapter|Part|Book|Section)\h+([0-9０-９]{1,8}|[IVXLCDM]{1,15})(.*)""",
                RegexOption.IGNORE_CASE)
            val romanNumber = Regex("""M{0,3}(?:CM|CD|D?C{0,3})(?:XC|XL|L?X{0,3})(?:IX|IV|V?I{0,3})""",
                RegexOption.IGNORE_CASE)
            val specialEnglish = Regex("""(?:Prologue|Epilogue)(.*)""", RegexOption.IGNORE_CASE)
            val specialCjk = Regex("""(?:序章|序言|楔子|引子|番外|终章|終章|尾声|尾聲|后记|後記)(?:[ \t:：—–.·、「『《-].*|$)""")
            val localizedChapter = Regex(
                """(?:제\h*\p{Nd}{1,8}\h*장(?:\h+.*|[:：—.-].*|)|الفصل\h+(?:\p{Nd}{1,8}|الأول|الثاني|الثالث|الرابع|الخامس|السادس|السابع|الثامن|التاسع|العاشر)(?:\h*[:：—.-].*|))"""
            )
            val separators = ":：—–-·.、「『《"
            val proseBeginnings = listOf("讲述", "講述", "介绍", "介紹", "主要", "写到", "寫到",
                "提到", "还有", "還有", "的内容", "的內容")
            fun isCjkTitleSuffix(suffix: String): Boolean {
                val title = suffix.trimStart()
                val first = title.firstOrNull() ?: return true
                if (first in separators) return true
                if (first in "的中里裡内內是" || proseBeginnings.any(title::startsWith)) return false
                return title.length != suffix.length || (title.length <= 18 &&
                    first in '\u3040'..'\u9fff' && title.none { it in "。！？；，.!?;," })
            }
            fun isEnglishTitleSuffix(suffix: String): Boolean {
                val title = suffix.trimStart()
                val first = title.firstOrNull() ?: return true
                return first in separators || (title.length != suffix.length && first !in 'a'..'z')
            }
            data class Heading(val offset: Int, val title: String, val volume: Boolean, val section: Boolean)
            val headings = ArrayList<Heading>()
            val frontTitles = HashSet<String>()
            var frontIndex = false
            var frontCount = 0
            val frontLabels = setOf("目录", "目錄", "目次", "contents", "table of contents",
                "목차", "جدول المحتويات", "فهرس المحتويات")
            val headingInitials = "第序楔引番终終尾后後CPBEScpbes제ا"
            val markdown = Regex("""#{1,6}\h+(.+)""")
            val trailingHashes = Regex("""\h+#+$""")
            val horizontalSpace = Regex("""\h+""")
            fun contentsKey(title: String) = title.lowercase().replace(horizontalSpace, " ")

            var start = 0
            while (start < source.length && !closed && headings.size < 10_000) {
                val lineStart = start
                var end = start
                while (end < source.length && source[end] != '\n' && source[end] != '\r') end++
                start = if (end + 1 < source.length && source[end] == '\r' && source[end + 1] == '\n') end + 2 else end + 1
                if (end - lineStart > 256) {
                    frontIndex = false
                    continue
                }
                var first = lineStart
                while (first < end && source[first].isWhitespace()) first++
                if (first == end) continue
                val inFrontMatter = headings.isEmpty() && lineStart < 16 * 1024
                if (!inFrontMatter && !frontIndex && source[first] != '#' && source[first] !in headingInitials) continue
                val raw = source.substring(first, end).trimEnd()
                val title = if (raw.first() == '#')
                    markdown.matchEntire(raw)?.groupValues?.get(1)?.replace(trailingHashes, "")?.trim() ?: raw else raw
                if (title.isEmpty()) continue
                val dotLeader = title.contains("...") || title.contains("……") ||
                    title.contains("···") || title.contains("．．．")
                if (inFrontMatter && contentsKey(title) in frontLabels) {
                    frontIndex = true
                    continue
                }
                if (dotLeader) continue
                if (title.length !in 2..160 || title.first() !in headingInitials ||
                    title.contains("://") || title.contains("](") ||
                    title.contains("www.", ignoreCase = true) || title.contains("href=", ignoreCase = true)) {
                    frontIndex = false
                    continue
                }
                val cjk = if (title.first() == '第') numberedCjk.matchEntire(title) else null
                val english = if (title.first() in "CPBEScpbes") numberedEnglish.matchEntire(title) else null
                val heading = when (title.first()) {
                    '第' -> cjk != null && isCjkTitleSuffix(cjk.groupValues[2])
                    '제', 'ا' -> localizedChapter.matches(title)
                    in "CPBEScpbes" -> if (english != null) {
                        val number = english.groupValues[2]
                        (number.first() in '0'..'9' || number.first() in '０'..'９' || romanNumber.matches(number)) &&
                            isEnglishTitleSuffix(english.groupValues[3])
                    } else specialEnglish.matchEntire(title)?.let { isEnglishTitleSuffix(it.groupValues[1]) } == true
                    else -> specialCjk.matches(title)
                }
                if (!heading) {
                    frontIndex = false
                    continue
                }
                if (frontIndex) {
                    if (frontTitles.add(contentsKey(title))) frontCount++ else frontIndex = false
                }
                val unit = cjk?.groupValues?.get(1)
                val prefix = english?.groupValues?.get(1).orEmpty().lowercase()
                val volume = unit == "卷" || unit == "巻" || unit == "部" || prefix == "part" || prefix == "book"
                val section = unit == "节" || unit == "節" || prefix == "section"
                headings.add(Heading(first, title, volume, section))
            }

            // Keep ordinary repeated chapter names and hide only a confirmed printed front index.
            val body = if (frontCount >= 2 && headings.asSequence().drop(frontCount)
                    .any { contentsKey(it.title) in frontTitles }) headings.subList(frontCount, headings.size) else headings
            var insideVolume = false
            var insideChapter = false
            return body.mapNotNull { heading ->
                if (heading.volume) {
                    insideVolume = true
                    insideChapter = false
                } else if (!heading.section) {
                    insideChapter = true
                }
                val depth = if (heading.volume) 0 else
                    (if (insideVolume) 1 else 0) + (if (heading.section && insideChapter) 1 else 0)
                val found = starts.binarySearch(heading.offset)
                val page = if (found >= 0) found else -found - 2
                if (page < 0) null else ContentsEntry(page, heading.title, depth,
                    (heading.offset - starts[page]).takeIf { it > 0 })
            }
        }
    }

    private class PDF(
        format: String,
        override val title: String?,
        override val pdfSource: File,
        override val pageCount: Int,
        private val metadata: PdfContents.Metadata,
        private val renderPage: (Int, Int) -> Bitmap,
        private val closeRenderer: () -> Unit
    ) : NativeDocument(format) {
        override fun contents() = metadata.outline
        override val pdfPageLabels = metadata.labels
        override fun render(page: Int, width: Int): Bitmap = renderPage(page, width)
        override fun close() {
            try {
                closeRenderer()
            } finally {
                if (format == "AZW4") pdfSource.delete()
            }
        }
    }

    companion object {
        private fun openPdf(file: File, format: String = "PDF", title: String? = null, outlineCache: File? = null): NativeDocument {
            val descriptor = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
            val renderer = try {
                PdfRenderer(descriptor)
            } catch (error: SecurityException) {
                descriptor.close()
                val pdf = PdfContents.openForFallbackRendering(file, outlineCache, error)
                return try {
                    val fallback = com.tom_roush.pdfbox.rendering.PDFRenderer(pdf).apply { isSubsamplingAllowed = true }
                    val count = pdf.numberOfPages
                    PDF(format, title, file, count, PdfContents.metadata(pdf, count),
                        { page, width -> synchronized(pdf) { PdfContents.renderFallbackPage(pdf, fallback, page, width) } },
                        { synchronized(pdf) { pdf.close() } })
                } catch (failure: Throwable) {
                    pdf.close()
                    throw failure
                }
            } catch (error: java.io.IOException) {
                descriptor.close()
                throw PdfOpenFailure(R.string.pdf_damaged, error)
            } catch (error: Exception) {
                descriptor.close()
                throw error
            }
            return try {
                val metadata = outlineCache?.let { PdfContents.read(file, it, renderer.pageCount) } ?: PdfContents.Metadata()
                PDF(format, title, file, renderer.pageCount, metadata, { page, width ->
                    renderer.openPage(page).use {
                        val scale = minOf(width.toFloat() / it.width, 4096f / it.height)
                        Bitmap.createBitmap((it.width * scale).toInt().coerceAtLeast(1),
                            (it.height * scale).toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888).apply {
                            eraseColor(android.graphics.Color.WHITE)
                            it.render(this, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                        }
                    }
                }, renderer::close)
            } catch (error: Throwable) {
                renderer.close()
                throw error
            }
        }

        private data class DecodedText(val text: String, val encoding: TextEncoding, val bomBytes: Int)

        private fun prefersBig5(header: ByteArray): Boolean {
            fun decodePrefix(encoding: TextEncoding): String? {
                val output = CharBuffer.allocate(header.size)
                val status = encoding.charset.newDecoder().decode(ByteBuffer.wrap(header), output, false)
                if (status.isError) return null
                output.flip()
                return output.toString()
            }
            val traditional = "體灣臺舊編碼點圖書館員著開頁寫邊風霧聲響歸這個為時來國會與麼於說對讓還嗎妳聽見學門讀雲將給隻後裡裏長經過請問處畫樂帶選種實語錄線機發動燈漁萬應從權實關係無當電氣產轉進顧覺醫藝運達數現層歲觀"
            val big5 = decodePrefix(TextEncoding.BIG5) ?: return false
            if (big5.count { it in traditional } < maxOf(3, big5.length / 20)) return false
            val japanese = decodePrefix(TextEncoding.SHIFT_JIS)
            if (japanese != null && japanese.count { it in '\u3041'..'\u30FF' } >= maxOf(5, japanese.length / 10)) return false
            val gb = decodePrefix(TextEncoding.GB18030) ?: return true
            // Big5 and GB18030 share byte ranges. Prefer Big5 when GB18030 yields private-use glyphs in ordinary prose.
            return big5.none { it in '\uE000'..'\uF8FF' } &&
                gb.count { it in '\uE000'..'\uF8FF' } >= maxOf(3, gb.length / 35)
        }

        private fun decodePlainText(file: File, header: ByteArray, length: Long, preferred: TextEncoding): DecodedText {
            val signatures = listOf(
                listOf(0, 0, 0xFE, 0xFF) to TextEncoding.UTF32BE,
                listOf(0xFF, 0xFE, 0, 0) to TextEncoding.UTF32LE,
                listOf(0xFE, 0xFF) to TextEncoding.UTF16BE,
                listOf(0xFF, 0xFE) to TextEncoding.UTF16LE,
                listOf(0xEF, 0xBB, 0xBF) to TextEncoding.UTF8
            )
            val signature = signatures.firstOrNull { (prefix, _) ->
                header.size >= prefix.size && prefix.indices.all { (header[it].toInt() and 255) == prefix[it] }
            }
            fun bomLength(encoding: TextEncoding) = if (signature?.second == encoding) signature.first.size else 0
            fun decode(encoding: TextEncoding): String? {
                if (!encoding.isAvailable) return null
                val skip = bomLength(encoding)
                return try {
                    fun reader(): InputStreamReader {
                        val decoder = encoding.charset.newDecoder()
                        val source = file.inputStream()
                        return try {
                            source.channel.position(skip.toLong())
                            InputStreamReader(source, decoder)
                        } catch (error: Exception) {
                            source.close()
                            throw error
                        }
                    }
                    if (length < 1024 * 1024) return reader().use { it.readText() }
                    // Count UTF-16 units before allocating the final buffer. Keep encoded bytes on disk.
                    val count = reader().use { input ->
                        val buffer = CharArray(8192)
                        var total = 0
                        while (true) {
                            val read = input.read(buffer)
                            if (read < 0) break
                            total += read
                        }
                        total
                    }
                    val text = CharArray(count)
                    reader().use { input ->
                        var offset = 0
                        while (offset < text.size) {
                            val read = input.read(text, offset, text.size - offset)
                            if (read < 0) throw java.io.EOFException("Text changed while reading")
                            offset += read
                        }
                        if (input.read() != -1) throw java.io.IOException("Text changed while reading")
                    }
                    String(text)
                } catch (_: java.nio.charset.CharacterCodingException) { null }
            }
            if (preferred != TextEncoding.AUTOMATIC || signature != null) {
                val mode = if (preferred != TextEncoding.AUTOMATIC) preferred else checkNotNull(signature).second
                val text = decode(mode) ?: throw TextEncodingFailure(R.string.encoding_cannot_decode, mode)
                return DecodedText(text, mode, bomLength(mode))
            }
            val legacy = if (prefersBig5(header)) listOf(TextEncoding.BIG5, TextEncoding.GB18030, TextEncoding.SHIFT_JIS)
                else listOf(TextEncoding.GB18030, TextEncoding.SHIFT_JIS, TextEncoding.BIG5)
            val candidates = (listOf(TextEncoding.UTF8) + legacy + TextEncoding.WINDOWS1252).toMutableList()
            val probe = header.size
            if (probe >= 4 && length % 2 == 0L) {
                val even = (0 until probe step 2).count { header[it] == 0.toByte() }
                val odd = (1 until probe step 2).count { header[it] == 0.toByte() }
                if (odd * 4 > probe && even * 16 < probe) candidates.add(0, TextEncoding.UTF16LE)
                if (even * 4 > probe && odd * 16 < probe) candidates.add(0, TextEncoding.UTF16BE)
            }
            return candidates.firstNotNullOfOrNull { mode -> decode(mode)?.let { DecodedText(it, mode, bomLength(mode)) } }
                ?: throw TextEncodingFailure(R.string.encoding_unknown)
        }

        // Saved MOBI positions refer to the legacy edition of a hybrid file.
        fun open(file: File, book: Book, initialTextPages: Int = Int.MAX_VALUE, outlineCache: File? = null): NativeDocument =
            open(file, initialTextPages, TextEncoding.fromStored(book.textEncodingOverride), book.format == "MOBI",
                outlineCache, book.keepVerticalRunsTogether)

        fun open(
            file: File, initialTextPages: Int = Int.MAX_VALUE,
            encodingOverride: TextEncoding = TextEncoding.AUTOMATIC, preferLegacyKindle: Boolean = false,
            outlineCache: File? = null, keepVerticalRunsTogether: Boolean = false
        ): NativeDocument {
            val header = file.inputStream().use { source ->
                val probe = ByteArray(4096)
                var size = 0
                while (size < probe.size) {
                    val count = source.read(probe, size, probe.size - size)
                    if (count < 0) break
                    size += count
                }
                probe.copyOf(size)
            }
            if (header.size >= 4 && header[0] == 0x50.toByte() && header[1] == 0x4B.toByte()) {
                return java.util.zip.ZipFile(file).use { StructuredDocument.openArchive(it, keepVerticalRunsTogether) }
                    ?: ComicArchive.open(file)
            }
            if (String(header, Charsets.ISO_8859_1).startsWith("%PDF-")) {
                return openPdf(file, outlineCache = outlineCache)
            }
            if (header.size >= 68 && String(header, 60, 8, Charsets.US_ASCII) == "BOOKMOBI") {
                return KindleDocument.open(file, preferLegacyKindle, outlineCache) { pdf, title -> openPdf(pdf, "AZW4", title, outlineCache) }
            }
            val length = file.length()
            if (length == 0L) throw DocumentReadFailure(R.string.document_empty)
            if (length > 64L * 1024 * 1024) throw DocumentReadFailure(R.string.document_text_limit)
            if (StructuredDocument.isFictionBookPrefix(header)) {
                StructuredDocument.openFictionBook(file.readBytes())?.let { return it }
            }
            val (text, encoding, bomBytes) = decodePlainText(file, header, length, encodingOverride)
            if (encodingOverride == TextEncoding.AUTOMATIC) StructuredDocument.openHtml(text)?.let { return it }
            val probe = text.take(16_384)
            if (probe.any { it.code < 32 && it !in "\t\r\n\u000c" }) {
                throw DocumentReadFailure(R.string.document_unsupported)
            }
            if (text.isBlank()) throw DocumentReadFailure(R.string.document_empty)
            val limit = if (text.length >= 96 * 1024) initialTextPages.coerceAtLeast(1) else Int.MAX_VALUE
            return TextDocument(text, encoding, limit, file, bomBytes)
        }
    }
}
