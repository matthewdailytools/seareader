package com.matthewdailytools.seareader

import android.content.SharedPreferences
import android.os.Build
import android.graphics.RectF
import android.util.JsonReader
import android.util.JsonToken
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.io.StringReader
import java.nio.ByteBuffer
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import kotlin.math.round
import kotlin.math.roundToInt

internal data class ShelfDisplaySettings(
    val rows: Boolean?,
    val sort: LibrarySort?,
    val resumeOnLaunch: Boolean?,
    val openAfterImport: Boolean?,
    val finishedSort: LibrarySort? = null
) {
    fun mergeInto(settings: SharedPreferences) {
        val edit = settings.edit()
        if (rows != null && !settings.contains(ROWS_KEY)) edit.putBoolean(ROWS_KEY, rows)
        if (sort != null && !settings.contains(SORT_KEY)) edit.putString(SORT_KEY, sort.name)
        if (finishedSort != null && !settings.contains(FINISHED_SORT_KEY)) edit.putString(FINISHED_SORT_KEY, finishedSort.name)
        if (resumeOnLaunch != null && !settings.contains(RESUME_KEY)) edit.putBoolean(RESUME_KEY, resumeOnLaunch)
        if (openAfterImport != null && !settings.contains(OPEN_IMPORT_KEY)) edit.putBoolean(OPEN_IMPORT_KEY, openAfterImport)
        edit.apply()
    }

    fun writeExchange(output: JSONObject) {
        if (rows != null) output.put(MODE_FIELD, if (rows) "rows" else "grid")
        if (sort != null) output.put(SORT_FIELD, sort.name.lowercase())
        if (finishedSort != null) output.put(FINISHED_SORT_FIELD, finishedSort.name.lowercase())
        if (resumeOnLaunch != null) output.put(STARTUP_FIELD, if (resumeOnLaunch) "last-read" else "library")
        if (openAfterImport != null) output.put(IMPORT_FIELD, if (openAfterImport) "open" else "library")
    }

    companion object {
        const val ROWS_KEY = "libraryRows"
        const val SORT_KEY = "librarySort"
        const val FINISHED_SORT_KEY = "libraryFinishedSort"
        private const val FINISHED_SORT_FIELD = "library-finished-sort-order"
        const val RESUME_KEY = "resume_on_launch"
        const val OPEN_IMPORT_KEY = "open_after_single_import"
        private const val STARTUP_FIELD = "library-startup-mode"
        private const val IMPORT_FIELD = "library-after-single-import"
        private const val MODE_FIELD = "library-display-mode"
        private const val SORT_FIELD = "library-sort-order"

        fun fromLocal(settings: SharedPreferences) = ShelfDisplaySettings(
            settings.getBoolean(ROWS_KEY, false).takeIf { settings.contains(ROWS_KEY) },
            LibrarySort.entries.firstOrNull { it != LibrarySort.FINISHED && it.name == settings.getString(SORT_KEY, null) },
            settings.getBoolean(RESUME_KEY, false).takeIf { settings.contains(RESUME_KEY) },
            settings.getBoolean(OPEN_IMPORT_KEY, false).takeIf { settings.contains(OPEN_IMPORT_KEY) },
            LibrarySort.entries.firstOrNull { it.name == settings.getString(FINISHED_SORT_KEY, null) }
        )

        fun fromExchange(input: JSONObject) = ShelfDisplaySettings(
            when (input.opt(MODE_FIELD)) {
                "rows", "list" -> true
                "grid" -> false
                else -> null
            },
            LibrarySort.entries.firstOrNull { it != LibrarySort.FINISHED && it.name.lowercase() == input.opt(SORT_FIELD) },
            workflowFlag(input.opt(STARTUP_FIELD), "last-read"),
            workflowFlag(input.opt(IMPORT_FIELD), "open"),
            LibrarySort.entries.firstOrNull { it.name.lowercase() == input.opt(FINISHED_SORT_FIELD) }
        )

        private fun workflowFlag(value: Any?, enabled: String): Boolean? = when (value) {
            enabled -> true
            "library" -> false
            else -> null
        }
    }
}

private val epubFlowExchange = mapOf("auto" to ReaderLayout.AUTO, "page" to ReaderLayout.SINGLE,
    "scroll" to ReaderLayout.CONTINUOUS)

internal data class ReaderDisplaySettings(private val values: Map<String, Any>) {
    fun mergeInto(settings: SharedPreferences) {
        val editor = settings.edit()
        for ((key, value) in values) {
            if (settings.contains(key)) continue
            when (value) {
                is String -> editor.putString(key, value)
                is Int -> editor.putInt(key, value)
                is Boolean -> editor.putBoolean(key, value)
            }
        }
        editor.apply()
    }

    fun writeExchange(output: JSONObject) {
        val objectValue = JSONObject()
        for ((key, choices) in appearanceChoices) {
            val value = values[key]
            choices.second.entries.firstOrNull { it.value == value }?.let { objectValue.put(choices.first, it.key) }
        }
        values[FONT_SIZE_KEY]?.let { objectValue.put("size", it) }
        values["reader_brightness"]?.let { objectValue.put("brightness", it) }
        values["reader_both_edges_advance"]?.let { objectValue.put("bothPageEdgesAdvance", it) }
        val preset = values[PRESET_LOCAL] as? String ?: "CLASSIC"
        val font = values[presetKey("reader_font", preset)]
        fonts.entries.firstOrNull { it.value == font }?.let { objectValue.put("font", it.key) }
        (values[presetKey("reader_side_margin", preset)] as? Int)?.let { objectValue.put("margin", it.coerceAtLeast(12)) }
        values[presetKey("reader_bold", preset)]?.let { objectValue.put("bold", it) }
        if (objectValue.length() > 0) output.put(APPEARANCE, objectValue.toString())
        layouts.entries.firstOrNull { it.value == values[LAYOUT_LOCAL] }?.let { output.put(LAYOUT, it.key) }
        epubFlowExchange.entries.firstOrNull { it.value.name == values[EPUB_LAYOUT_KEY] }
            ?.let { output.put(EPUB_LAYOUT, it.key) }
        values[TXT_LAYOUT_KEY]?.let { output.put(TXT_LAYOUT, if (it == ReaderLayout.CONTINUOUS.name) "scroll" else "page") }
    }

    companion object {
        const val FONT_SIZE_KEY = "size"
        const val EPUB_LAYOUT_KEY = "reader_epub_default_layout"
        const val TXT_LAYOUT_KEY = "reader_txt_default_layout"
        val fontSizes = 12..44
        private const val APPEARANCE = "reading-appearance"
        private const val LAYOUT = "reading-page-layout"
        private const val LAYOUT_LOCAL = "reader_layout"
        private const val EPUB_LAYOUT = "epub-reading-mode"
        private const val TXT_LAYOUT = "txt-reading-mode"
        private const val PRESET_LOCAL = "reader_typography"
        private val fonts = mapOf("serif" to "SERIF", "sans-serif" to "SANS_SERIF")

        fun presetKey(field: String, preset: String): String =
            if (preset == "CLASSIC") field else "${field}_$preset"

        private val layouts = mapOf("auto" to "AUTO", "single" to "SINGLE", "double" to "FACING")
        private val appearanceChoices = mapOf(
            "reader_paper" to ("theme" to mapOf("system" to "FOLLOW", "light" to "WARM", "cool" to "COOL",
                "sepia" to "SEPIA", "dark" to "NIGHT")),
            "reader_line_guide" to ("lineGuide" to mapOf("off" to "OFF", "soft" to "SOFT", "strong" to "STRONG")),
            "reader_turn_motion" to ("pageTurnStyle" to mapOf("none" to "NONE", "fade" to "FADE", "paper" to "PAPER")),
            PRESET_LOCAL to ("typographyPreset" to mapOf("classic" to "CLASSIC", "airy" to "AIRY", "bold" to "BOLD"))
        )

        fun fromLocal(settings: SharedPreferences): ReaderDisplaySettings {
            val local = settings.all
            return ReaderDisplaySettings(buildMap {
                for ((key, choices) in appearanceChoices) {
                    (local[key] as? String)?.takeIf(choices.second::containsValue)?.let { put(key, it) }
                }
                val preset = get(PRESET_LOCAL) as? String ?: "CLASSIC"
                val fontKey = presetKey("reader_font", preset)
                val boldKey = presetKey("reader_bold", preset)
                val marginKey = presetKey("reader_side_margin", preset)
                (local[marginKey] as? Int)?.takeIf { it in 8..48 }?.let { put(marginKey, it) }
                (local[fontKey] as? String)?.takeIf(fonts::containsValue)?.let { put(fontKey, it) }
                (local[boldKey] as? Boolean)?.let { put(boldKey, it) }
                (local[LAYOUT_LOCAL] as? String)?.takeIf(layouts::containsValue)?.let { put(LAYOUT_LOCAL, it) }
                (local[EPUB_LAYOUT_KEY] as? String)?.takeIf { stored -> epubFlowExchange.values.any { it.name == stored } }
                    ?.let { put(EPUB_LAYOUT_KEY, it) }
                (local[TXT_LAYOUT_KEY] as? String)?.takeIf { stored -> ReaderLayout.entries.any { it.name == stored } }
                    ?.let { put(TXT_LAYOUT_KEY, it) }
                (local[FONT_SIZE_KEY] as? Int)?.takeIf { it in fontSizes }?.let { put(FONT_SIZE_KEY, it) }
                (local["reader_brightness"] as? Int)?.takeIf { it in 70..100 }?.let { put("reader_brightness", it) }
                (local["reader_both_edges_advance"] as? Boolean)?.let { put("reader_both_edges_advance", it) }
            })
        }

        fun fromExchange(input: JSONObject): ReaderDisplaySettings {
            val appearance = (input.opt(APPEARANCE) as? String)?.let { source ->
                runCatching { JSONObject(source) }.getOrNull()
            }
            return ReaderDisplaySettings(buildMap {
                val layout = (input.opt(LAYOUT) ?: appearance?.opt("layout")) as? String
                layouts[layout]?.let { put(LAYOUT_LOCAL, it) }
                epubFlowExchange[input.opt(EPUB_LAYOUT) as? String]?.let { put(EPUB_LAYOUT_KEY, it.name) }
                (input.opt(TXT_LAYOUT) as? String)?.takeUnless { it == "auto" }
                    ?.let { epubFlowExchange[it] }?.let { put(TXT_LAYOUT_KEY, it.name) }
                for ((key, choices) in appearanceChoices) {
                    val wireValue = appearance?.opt(choices.first) as? String
                    choices.second[wireValue]?.let { put(key, it) }
                }
                val preset = get(PRESET_LOCAL) as? String ?: "CLASSIC"
                val font = (appearance?.opt("font") as? String)?.let { if (it == "system-ui") "sans-serif" else it }
                fonts[font]?.let { put(presetKey("reader_font", preset), it) }
                (appearance?.opt("bold") as? Boolean)?.let { put(presetKey("reader_bold", preset), it) }
                (appearance?.opt("margin") as? Number)?.toDouble()?.let {
                    if (it in 8.0..52.0) put(presetKey("reader_side_margin", preset), it.roundToInt().coerceAtMost(48))
                }
                if (!containsKey("reader_turn_motion")) {
                    (appearance?.opt("animatePageTurns") as? Boolean)?.let {
                        put("reader_turn_motion", if (it) "PAPER" else "NONE")
                    }
                }
                (appearance?.opt("size") as? Number)?.toDouble()?.let {
                    if (it >= fontSizes.first && it <= fontSizes.last) put(FONT_SIZE_KEY, it.roundToInt())
                }
                (appearance?.opt("brightness") as? Number)?.toDouble()?.let {
                    if (it in 70.0..100.0 && it == it.toInt().toDouble()) put("reader_brightness", it.toInt())
                }
                (appearance?.opt("bothPageEdgesAdvance") as? Boolean)?.let { put("reader_both_edges_advance", it) }
            })
        }
    }
}

internal object ReadingExchange {
    const val FIXED_PAGE_RECT_LIMIT = 80
    private const val SCHEMA = "seareader.windows.reading-data"
    private const val EPUB_ANCHOR_PREFIX = "native-epub:"
    private const val MAX_BYTES = 64 * 1024 * 1024
    private val sections = listOf("books", "readingPositions", "nativeEpubPositions", "bookmarks", "annotations",
        "recognizedPages", "collections", "collectionMemberships", "manualOrder")
    private val digest = Regex("[0-9a-f]{64}")
    private val formats = setOf("txt", "epub", "pdf", "fb2", "html", "docx", "odt", "cbz", "mobi", "azw3", "azw4")

    private val firstDay = LocalDate.of(1, 1, 1)
    private val lastDayNumber = LocalDate.of(9999, 12, 31).toEpochDay() - firstDay.toEpochDay()

    data class Round(val id: String, val started: Long, val finished: Long?)

    data class Change(val id: String, val page: Int?, val offset: Int?, val opened: Long?, val marks: List<PageMark>,
                      val highlights: List<TextHighlight>, val recognized: Map<Int, String>, val finished: Long?, val rounds: List<Round>,
                      val favorite: Boolean, val wantToRead: Boolean,
                      val highlightGroups: List<HighlightEntry> = emptyList(),
                      val pdfHighlights: List<PdfHighlight> = emptyList(), val hideFromContinue: Boolean = false,
                      val highlightNotes: Map<TextHighlight, String> = emptyMap(),
                      val markPageStarts: Map<Int, Int> = emptyMap(), val title: String? = null, val author: String? = null,
                      val epubReadingLayout: ReaderLayout? = null, val physicalPageCount: Int? = null)
    private fun matchesOriginal(library: Library, book: Book) =
        try { library.originalMatches(book) } catch (_: java.io.IOException) { false }

    data class Plan(val originals: Map<String, OriginalSnapshot>, val unverified: List<String>,
                    val missing: Int, val unmapped: Int, val changes: List<Change>,
                    val shelves: List<CollectionShelf>, val manualOrder: Map<String, List<String>>,
                    val goalDays: List<ReadingGoals.Day>, val goalSettings: ReadingGoals.Settings?,
                    val shelfDisplay: ShelfDisplaySettings, val readerDisplay: ReaderDisplaySettings,
                    val noteConflicts: Int) {
        val matched get() = originals.size

        fun applyTo(library: Library) {
            val local = library.books().associateBy { it.id }
            // A repair may have replaced a file while the preview was on screen.
            for ((id, verified) in originals) {
                val book = local[id] ?: throw Failure(R.string.exchange_original_changed)
                // API 26 only reports whole seconds, so recheck the bytes before writing.
                if (library.originalSnapshot(book) != verified ||
                    (Build.VERSION.SDK_INT < 27 && !matchesOriginal(library, book))) {
                    throw Failure(R.string.exchange_original_changed)
                }
            }
            library.applyExchange(changes, shelves, manualOrder)
        }
    }
    class Failure(val messageResource: Int) : java.io.IOException()

    data class Export(val bytes: ByteArray, val omitted: Int)

    fun requireSupportedSize(bytes: Long) {
        if (bytes > MAX_BYTES) throw Failure(R.string.exchange_too_large)
    }

    fun prepare(input: InputStream, library: Library, zone: ZoneId = ZoneId.systemDefault()): Plan {
        val stream = ByteArrayOutputStream()
        val chunk = ByteArray(8192)
        while (true) {
            val count = input.read(chunk)
            if (count < 0) break
            requireSupportedSize(stream.size().toLong() + count)
            stream.write(chunk, 0, count)
        }
        val text = Charsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(stream.toByteArray())).toString()
        validateJson(text)
        val root = JSONObject(text)
        if (root.opt("schema") != SCHEMA || root.opt("version") != 1) {
            throw Failure(R.string.exchange_version)
        }
        Instant.parse(root.getString("exportedAt"))
        val books = rows(root, "books")
        val bookIndex = books.associateBy { row ->
            val id = row.get("id") as String
            require(digest.matches(id) && row.get("format") in formats) { "无效书籍身份" }
            id
        }
        require(bookIndex.size == books.size) { "书目重复" }
        val positions = rows(root, "readingPositions").associateByKey(bookIndex, "bookId")
        val nativePositions = rows(root, "nativeEpubPositions").associateByKey(bookIndex, "bookId")
        require(nativePositions.keys.all { bookIndex.getValue(it).getString("format") == "epub" }) {
            "原生 EPUB 位置关联了其他格式"
        }
        val bookmarks = marks(root, "bookmarks", bookIndex)
        val annotations = marks(root, "annotations", bookIndex)
        val recognizedPositions = mutableSetOf<Pair<String, Int>>()
        val recognized = rows(root, "recognizedPages").groupBy { row ->
            val id = row.get("bookId") as String
            val page = number(row.get("page"))?.takeIf { it in 1..Int.MAX_VALUE }?.toInt()
            val text = row.get("text") as String
            require(id in bookIndex && page != null && recognizedPositions.add(id to page) &&
                text.length <= 4_194_304 && '\u0000' !in text) { "无效或重复的 OCR 页" }
            id
        }
        val goalData = root.getJSONObject("readingGoals")
        val goalDays = rows(goalData, "days").map { row ->
            val day = goalDate(row.get("dayNumber"))
            val millis = number(row.get("milliseconds"))?.takeIf { it in 0..922_337_203_685_477 }
            val target = number(row.get("targetMinutes"))?.takeIf { it in 1..1440 }
            require(millis != null && target != null) { "无效阅读时长" }
            ReadingGoals.Day(day, millis, target.toInt())
        }
        require(goalDays.distinctBy { it.date }.size == goalDays.size) { "阅读时长日期重复" }
        val finishes = mutableMapOf<String, Long>()
        for (row in rows(goalData, "finishes")) {
            val id = row.get("bookId") as String
            val date = goalDate(row.get("dayNumber")).atStartOfDay(zone).toInstant().toEpochMilli()
            require(id in bookIndex && finishes.putIfAbsent(id, date) == null) { "无效或重复的完成日期" }
        }
        val knownRounds = mutableSetOf<Pair<String, String>>()
        val activeBooks = mutableSetOf<String>()
        val roundId = Regex("[0-9a-f]{32}")
        val rounds = if (root.isNull("rereads")) emptyMap() else rows(root, "rereads").groupBy({ row ->
            row.get("bookId") as String
        }, { row ->
            val book = row.get("bookId") as String
            val id = row.get("roundId") as String
            val started = number(row.get("startedAt"))
            val finish = row.get("finishedDay").takeUnless { it == JSONObject.NULL }
                ?.let { goalDate(it).atStartOfDay(zone).toInstant().toEpochMilli() }
            require(book in bookIndex && roundId.matches(id) && knownRounds.add(book to id) &&
                started != null && started in -62_135_596_800_000..253_402_300_799_999 &&
                (finish != null || (bookIndex.getValue(book).opt("readingState") == "finished" && activeBooks.add(book)))) {
                "无效或重复的重读轮次"
            }
            Round(id, started, finish)
        })
        val preferences = root.getJSONObject("preferences")
        val goalSettings = goalSettings(preferences.opt("reading-goals"))
        val shelfDisplay = ShelfDisplaySettings.fromExchange(preferences)
        val readerDisplay = ReaderDisplaySettings.fromExchange(preferences)
        val names = linkedMapOf<Long, String>()
        val collectionKeys = mutableSetOf<String>()
        var favoritesID: Long? = null
        for (row in rows(root, "collections")) {
            val id = number(row.get("id"))
            val rawName = row.get("name") as String
            val name = rawName.trim()
            val key = collectionKey(name)
            require(id != null && id > 0 && rawName.length in 1..80 && rawName.none { it.isISOControl() } &&
                key.isNotEmpty() && id !in names && collectionKeys.add(key)) { "无效或重复的收藏" }
            names[id] = name
            if (key == FAVORITE_COLLECTION) favoritesID = id
        }
        val members = mutableMapOf<Long, MutableSet<String>>()
        for (row in rows(root, "collectionMemberships")) {
            val collection = number(row.get("collectionId"))
            val book = row.get("bookId") as String
            require(collection != null && collection in names && book in bookIndex &&
                members.getOrPut(collection) { linkedSetOf() }.add(book)) { "无效或重复的收藏成员" }
        }
        val seenRankBooks = mutableSetOf<Pair<String, String>>()
        val seenRanks = mutableSetOf<Pair<String, Long>>()
        val manualRows = rows(root, "manualOrder").mapNotNull { row ->
            val shelf = row.get("shelf") as String
            val id = row.get("bookId") as String
            val rank = number(row.get("rank"))
            val collection = row.get("collectionId")
            val collectionId = if (collection == JSONObject.NULL) null
                else requireNotNull(number(collection)) { "无效书架顺序" }
            require(rank != null && rank in 0 until Int.MAX_VALUE.toLong() && id in bookIndex &&
                seenRanks.add(shelf to rank) && seenRankBooks.add(shelf to id)) { "无效或重复的书架顺序" }
            val key = if (collectionId != null) {
                require(collectionId in names && shelf == ShelfOrder.collection(collectionId) &&
                    id in members[collectionId].orEmpty()) { "无效书架成员顺序" }
                if (collectionId == favoritesID) "favorites" else shelf
            } else {
                require((shelf in ShelfOrder.builtIn && shelf != "favorites") || shelf in formats) {
                    "无效书架顺序"
                }
                shelf.takeIf { it in ShelfOrder.builtIn }
            }
            key?.let { Triple(it, id, rank) }
        }
        val favorites = members[favoritesID].orEmpty()
        val originals = mutableMapOf<String, OriginalSnapshot>()
        val unverified = mutableListOf<String>()
        val local = library.books().associateBy { it.id }
        var missing = 0
        var unmapped = 0
        var noteConflicts = 0
        val changes = mutableListOf<Change>()
        for ((id, incoming) in bookIndex) {
            val book = local[id]
            if (book == null || !book.format.equals(incoming.getString("format"), ignoreCase = true) || !library.file(book).isFile) {
                missing++
                continue
            }
            val verified = library.originalSnapshot(book)
            val matches = matchesOriginal(library, book)
            if (verified == null || !matches || library.originalSnapshot(book) != verified) {
                unverified.add(book.title)
                continue
            }
            originals[id] = verified
            val resume = listOfNotNull(nativePositions[id], positions[id])
            val bookMarks = bookmarks[id].orEmpty()
            val bookNotes = annotations[id].orEmpty()
            val bookOcr = recognized[id].orEmpty()
            val finished = finishes[id].takeIf { incoming.opt("readingState") == "finished" }
            val bookRounds = rounds[id].orEmpty()
            val favorite = id in favorites
            val wantToRead = incoming.opt("readingState") == "wantToRead"
            val hideFromContinue = incoming.opt("continueHidden") == true
            val original = (incoming.opt("originalTitle") as? String)?.trim()
            val title = metadataText(incoming, "title")?.takeIf {
                original != null && it != original && book.originalTitle == null && it != book.title
            }
            val author = metadataText(incoming, "author")?.takeIf { book.author.isBlank() && !book.authorEdited }
            val requestedLayout = if (book.format == "EPUB" && book.readingLayoutOverride == null) {
                epubFlowExchange[preferences.opt("reader-book:$id:reading-mode") as? String]
            } else null
            val hasBookChange = wantToRead || hideFromContinue || favorite || finished != null ||
                bookRounds.isNotEmpty() || title != null || author != null
            if (requestedLayout == null && resume.isEmpty() && bookMarks.isEmpty() && bookNotes.isEmpty() && bookOcr.isEmpty()) {
                if (hasBookChange) changes.add(
                    Change(id, null, null, null, emptyList(), emptyList(), emptyMap(), finished, bookRounds, favorite,
                        wantToRead, hideFromContinue = hideFromContinue, title = title, author = author))
                continue
            }
            val opened = incoming.opt("openedAt").let { if (it == null || it == JSONObject.NULL) null else number(it) }
            val document = runCatching { NativeDocument.open(library.file(book), book) }.getOrNull()
            if (document == null) {
                unmapped += bookMarks.size + bookNotes.size + bookOcr.size + resume.size
                if (hasBookChange) changes.add(
                    Change(id, null, null, null, emptyList(), emptyList(), emptyMap(), finished, bookRounds, favorite,
                        wantToRead, hideFromContinue = hideFromContinue, title = title, author = author))
                continue
            }
            document.use { doc ->
                val targets = resume.map { resolve(doc, it.getString("position")) }
                val target = targets.firstOrNull { it != null }
                unmapped += targets.count { it == null }
                val mapped = linkedMapOf<Pair<Int, Int?>, PageMark>()
                val highlights = mutableListOf<TextHighlight>()
                val highlightNotes = mutableMapOf<TextHighlight, String>()
                val highlightGroups = mutableListOf<HighlightEntry>()
                val pdfHighlights = mutableListOf<PdfHighlight>()
                for (row in bookMarks) {
                    val mark = resolve(doc, row.getString("position"))
                    if (mark != null) mapped.putIfAbsent(mark.page to mark.sourceOffset, mark) else unmapped++
                }
                for (row in bookNotes) {
                    val pdfHighlight = resolvePageGeometryHighlight(doc, row)
                    if (pdfHighlight != null) {
                        pdfHighlights.add(pdfHighlight)
                        continue
                    }
                    val segments = resolveHighlights(doc, row)
                    if (segments.size == 1) {
                        val highlight = segments.single()
                        highlights.add(highlight)
                        row.getString("note").takeIf(String::isNotEmpty)?.let { highlightNotes.putIfAbsent(highlight, it) }
                        continue
                    }
                    if (segments.size > 1) {
                        highlightGroups.add(HighlightEntry.fromSegments(segments, row.getString("note")))
                        continue
                    }
                    val mark = if (row.getString("highlight") == "none" && row.getString("quotation").isEmpty())
                        resolve(doc, row.getString("position")) else null
                    val note = row.getString("note")
                    if (mark == null || note.isEmpty()) unmapped++
                    else {
                        val key = mark.page to mark.sourceOffset
                        val existing = mapped[key]
                        // Different serialized positions can resolve to the same source anchor.
                        if (existing?.note.isNullOrEmpty()) {
                            mapped[key] = mark.copy(note = note, bookmarked = existing?.bookmarked == true)
                        } else if (existing.note != note) {
                            noteConflicts++
                        }
                    }
                }
                val ocr = mutableMapOf<Int, String>()
                for (row in bookOcr) {
                    val physical = row.getInt("page") - 1
                    val text = row.getString("text")
                    if (doc.hasFixedPages && physical in 0 until doc.pageCount && text.isNotBlank()) ocr[physical] = text
                    else unmapped++
                }
                val markPageStarts = when {
                    doc is Epub -> mapped.values.associate { it.page to 0 }
                    doc.format == "TXT" -> mapped.values.mapNotNull { mark ->
                        doc.sourceOffset(mark.page)?.let { mark.page to it }
                    }.toMap()
                    else -> emptyMap()
                }
                changes.add(Change(id, target?.page, target?.sourceOffset, opened, mapped.values.toList(), highlights,
                    ocr, finished, bookRounds, favorite, wantToRead, highlightGroups, pdfHighlights, hideFromContinue,
                    highlightNotes, markPageStarts, title, author,
                    requestedLayout?.takeIf { doc is Epub && doc.fixedSheets.isEmpty() },
                    physicalPageCount = target?.let { doc.physicalPageCount }))
            }
        }
        val matchedIDs = originals.keys
        val shelves = names.filterKeys { it != favoritesID }.map { (id, name) ->
            CollectionShelf(id, name, members[id].orEmpty().intersect(matchedIDs))
        }
        val manualOrder = manualRows.filter { it.second in matchedIDs }.sortedBy { it.third }
            .groupBy({ it.first }, { it.second })
        return Plan(originals, unverified, missing, unmapped, changes, shelves, manualOrder,
            goalDays, goalSettings, shelfDisplay, readerDisplay, noteConflicts)
    }

    fun export(library: Library, goals: ReadingGoals? = null, zone: ZoneId = ZoneId.systemDefault(),
               shelfDisplay: ShelfDisplaySettings? = null, readerDisplay: ReaderDisplaySettings? = null): Export {
        val root = JSONObject().put("schema", SCHEMA).put("version", 1).put("exportedAt", Instant.now().toString())
            .put("readingGoals", JSONObject().put("days", JSONArray()).put("finishes", JSONArray()))
            .put("preferences", JSONObject())
        sections.forEach { root.put(it, JSONArray()) }
        shelfDisplay?.writeExchange(root.getJSONObject("preferences"))
        readerDisplay?.writeExchange(root.getJSONObject("preferences"))
        val goalData = root.getJSONObject("readingGoals")
        goals?.exchangeSnapshot()?.let { (days, settings) ->
            for (day in days) {
                goalData.getJSONArray("days").put(JSONObject().put("dayNumber", day.date.toEpochDay() - firstDay.toEpochDay())
                    .put("milliseconds", day.millis).put("targetMinutes", day.targetMinutes))
            }
            root.getJSONObject("preferences").put("reading-goals", JSONObject()
                .put("dailyMinutes", settings.daily).put("annualBooks", settings.annual)
                .put("enabled", settings.enabled).put("includePdf", settings.countPdf).toString())
        }
        val bookmarks = root.getJSONArray("bookmarks")
        val notes = root.getJSONArray("annotations")
        var omitted = 0
        val books = library.books()
        val ranks = library.shelfOrder()
        val manual = root.getJSONArray("manualOrder")
        fun writeOrder(key: String, wireKey: String, collectionId: Int?, eligible: Set<String>) {
            ranks[key].orEmpty().filter { it in eligible }.forEachIndexed { rank, id ->
                manual.put(JSONObject().put("shelf", wireKey).put("bookId", id).put("rank", rank)
                    .put("collectionId", collectionId ?: JSONObject.NULL))
            }
        }
        val shelves = library.collections().toMutableList()
        val starred = books.filter { it.favorite }.map { it.id }.toSet()
        if (starred.isNotEmpty()) shelves.add(0, CollectionShelf(0, FAVORITE_COLLECTION, starred))
        val bookIDs = books.map { it.id }.toSet()
        for ((index, shelf) in shelves.withIndex()) {
            val collectionId = index + 1
            root.getJSONArray("collections").put(JSONObject().put("id", collectionId).put("name", shelf.name))
            val eligible = shelf.bookIDs.intersect(bookIDs)
            val key = if (shelf.id == 0L) "favorites" else ShelfOrder.collection(shelf.id)
            writeOrder(key, ShelfOrder.collection(collectionId.toLong()), collectionId, eligible)
            for (book in eligible.sorted()) {
                root.getJSONArray("collectionMemberships").put(JSONObject().put("collectionId", collectionId).put("bookId", book))
            }
        }
        for (key in (ShelfOrder.builtIn - "favorites").sorted()) {
            if (key in ranks) writeOrder(key, key, null, books.filter { ShelfOrder.includes(it, key) }.map { it.id }.toSet())
        }
        for (book in books) {
            if (book.format == "EPUB") {
                val stored = book.readingLayoutOverride
                val mode = if (stored == ReaderLayout.FACING.name) "page"
                    else epubFlowExchange.entries.firstOrNull { it.value.name == stored }?.key
                if (mode != null) root.getJSONObject("preferences").put("reader-book:${book.id}:reading-mode", mode)
            }
            val state = when {
                book.finished != null -> "finished"
                book.isWantToRead -> "wantToRead"
                else -> "none"
            }
            root.getJSONArray("books").put(JSONObject().put("id", book.id).put("originalTitle", book.originalTitle ?: book.title)
                .put("title", book.title).put("author", book.author).put("format", book.format.lowercase())
                .put("importedAt", book.imported).put("openedAt", book.opened.takeIf { it != 0L } ?: JSONObject.NULL)
                .put("readingState", state).put("continueHidden", book.hiddenFromContinue))
            book.finished?.let {
                val date = Instant.ofEpochMilli(it).atZone(zone).toLocalDate()
                goalData.getJSONArray("finishes").put(JSONObject().put("bookId", book.id)
                    .put("dayNumber", date.toEpochDay() - firstDay.toEpochDay()))
            }
            for (round in library.rereads(book.id)) {
                if (round.finished == null && book.finished == null) continue
                val finished = round.finished?.let {
                    Instant.ofEpochMilli(it).atZone(zone).toLocalDate().toEpochDay() - firstDay.toEpochDay()
                }
                val exportedRounds = root.optJSONArray("rereads") ?: JSONArray().also { root.put("rereads", it) }
                exportedRounds.put(JSONObject().put("bookId", book.id).put("roundId", round.id)
                    .put("startedAt", round.started).put("finishedDay", finished ?: JSONObject.NULL))
            }
            val marks = library.marks(book.id)
            val highlights = library.highlightEntries(book.id)
            val pdfHighlights = library.pdfHighlights(book.id)
            val recognizedPages = library.recognizedPages(book.id)
            if (book.opened == 0L && marks.isEmpty() && highlights.isEmpty() && pdfHighlights.isEmpty() && recognizedPages.isEmpty()) continue
            val document = runCatching { NativeDocument.open(library.file(book), book) }.getOrNull()
            document.use { doc ->
                if (book.opened != 0L) {
                    val position = encode(doc, book.page, book.sourceOffset)
                    if (position == null) omitted++
                    else {
                        val section = if (position.startsWith(EPUB_ANCHOR_PREFIX)) "nativeEpubPositions" else "readingPositions"
                        root.getJSONArray(section).put(JSONObject().put("bookId", book.id).put("position", position))
                    }
                }
                for (mark in marks) {
                    val position = encode(doc, mark.page, mark.sourceOffset)
                    if (position == null) { omitted++; continue }
                    if (mark.bookmarked) bookmarks.put(JSONObject().put("id", bookmarks.length() + 1).put("bookId", book.id)
                        .put("position", position).put("createdAt", book.imported))
                    if (mark.note.isNotEmpty()) notes.put(JSONObject().put("id", notes.length() + 1).put("bookId", book.id)
                        .put("position", position).put("quotation", "").put("note", mark.note)
                        .put("updatedAt", book.imported).put("highlight", "none"))
                }
                for ((page, text) in recognizedPages) {
                    if (doc?.hasFixedPages == true && page in 0 until doc.pageCount) {
                        root.getJSONArray("recognizedPages").put(JSONObject().put("bookId", book.id)
                            .put("page", page + 1).put("text", text))
                    } else omitted++
                }
                for (entry in highlights) {
                    val position = if (doc is Epub) {
                        doc.highlightExchangeLocation(entry.segments, entry.quote)?.let { (chapter, offset) ->
                            EPUB_ANCHOR_PREFIX + JSONObject().put("chapter", chapter).put("offset", offset)
                                .put("lineFraction", 0).put("end", offset + entry.quote.length)
                        }
                    } else encodeHighlight(doc, entry)
                    if (position == null) { omitted++; continue }
                    notes.put(JSONObject().put("id", notes.length() + 1).put("bookId", book.id)
                        .put("position", position).put("quotation", entry.quote).put("note", entry.note)
                        .put("updatedAt", book.imported).put("highlight", entry.start.exchangeStyle))
                }
                for (mark in pdfHighlights) {
                    if (mark.page !in 0 until pageGeometryCount(doc)) { omitted++; continue }
                    val rects = JSONArray().apply {
                        for (rect in mark.bounds) {
                            val coordinates = listOf(rect.left.toDouble(), rect.top.toDouble(),
                                rect.right.toDouble() - rect.left, rect.bottom.toDouble() - rect.top)
                            // Windows keys fixed EPUB annotations by their serialized, five-decimal position.
                            put(JSONArray(if (doc is Epub) coordinates.map(::windowsPageCoordinate) else coordinates))
                        }
                    }
                    val position = JSONObject().put("page", mark.page + 1).put("rects", rects).toString()
                    notes.put(JSONObject().put("id", notes.length() + 1).put("bookId", book.id)
                        .put("position", position).put("quotation", mark.quote).put("note", mark.note)
                        .put("updatedAt", book.imported).put("highlight", mark.exchangeStyle))
                }
            }
        }
        val bytes = root.toString(2).toByteArray(Charsets.UTF_8)
        if (bytes.size > MAX_BYTES) throw Failure(R.string.exchange_too_large)
        return Export(bytes, omitted)
    }

    private fun pageGeometryCount(doc: NativeDocument?): Int = when {
        doc is Epub -> doc.fixedSheets.size
        doc?.pdfSource != null -> doc.pageCount
        else -> 0
    }

    fun windowsPageCoordinate(value: Double): Double = round(value * 100_000) / 100_000

    private fun resolvePageGeometryHighlight(doc: NativeDocument, row: JSONObject): PdfHighlight? {
        val pageCount = pageGeometryCount(doc)
        if (pageCount == 0) return null
        val decoration = row.getString("highlight")
        val note = row.getString("note")
        val noteOnly = decoration == "none"
        if (noteOnly && note.isBlank()) return null
        val style = if (noteOnly) PdfMarkStyle.AMBER else PdfMarkStyle.fromExchange(decoration) ?: return null
        val quote = row.getString("quotation").takeIf { it.isNotBlank() } ?: return null
        val raw = row.getString("position")
        val anchor = runCatching { validateJson(raw); JSONObject(raw) }.getOrNull() ?: return null
        val supported = setOf("page", "rects", "x", "y")
        if (anchor.keys().asSequence().any { it !in supported && !anchor.isNull(it) }) return null
        for (key in listOf("x", "y")) {
            if (!anchor.isNull(key) && (anchor.opt(key) as? Number)?.toDouble() != 0.0) return null
        }
        val page = number(anchor.opt("page"))?.takeIf { it in 1..pageCount.toLong() }?.toInt() ?: return null
        val rects = anchor.optJSONArray("rects")?.takeIf { it.length() > 0 && (doc !is Epub || it.length() <= FIXED_PAGE_RECT_LIMIT) }
            ?: return null
        val edgeTolerance = if (doc is Epub) 1.00001 else 1.000001
        val bounds = ArrayList<RectF>(rects.length())
        for (index in 0 until rects.length()) {
            val rect = rects.optJSONArray(index)?.takeIf { it.length() == 4 } ?: return null
            val values = (0..3).map { (rect.opt(it) as? Number)?.toDouble()?.takeIf { value -> value in 0.0..1.0 } ?: return null }
            val (x, y, width, height) = if (doc is Epub) values.map(::windowsPageCoordinate) else values
            if (width <= 0 || height <= 0 || x + width > edgeTolerance || y + height > edgeTolerance) return null
            val normalized = RectF(x.toFloat(), y.toFloat(), (x + width).coerceAtMost(1.0).toFloat(),
                (y + height).coerceAtMost(1.0).toFloat())
            if (normalized.isEmpty) return null
            bounds.add(normalized)
        }
        return PdfHighlight(page - 1, quote, bounds, note, style, noteOnly = noteOnly)
    }

    private fun resolveHighlights(doc: NativeDocument, row: JSONObject): List<TextHighlight> {
        val highlight = row.getString("highlight")
        val noteOnly = highlight == "none"
        if (noteOnly && row.getString("note").isBlank()) return emptyList()
        val style = if (noteOnly) PdfMarkStyle.AMBER else PdfMarkStyle.fromExchange(highlight) ?: return emptyList()
        val raw = row.getString("position")
        val quote = row.getString("quotation")
        if (quote.isBlank()) return emptyList()
        if (doc is Epub) {
            if (!raw.startsWith(EPUB_ANCHOR_PREFIX)) return emptyList()
            val payload = raw.removePrefix(EPUB_ANCHOR_PREFIX)
            val fields = runCatching { validateJson(payload); JSONObject(payload) }.getOrNull() ?: return emptyList()
            val chapter = number(fields.opt("chapter"))?.takeIf { it in 0..Int.MAX_VALUE }?.toInt() ?: return emptyList()
            val offset = number(fields.opt("offset"))?.takeIf { it in 0..Int.MAX_VALUE } ?: return emptyList()
            if (!fields.isNull("end") && number(fields.opt("end"))?.let { it in offset..Int.MAX_VALUE.toLong() } != true) {
                return emptyList()
            }
            return doc.resolveHighlight(chapter, quote).map { it.copy(style = style, noteOnly = noteOnly) }
        }
        if (doc.format != "TXT" || !raw.startsWith('{')) return emptyList()
        val anchor = runCatching { validateJson(raw); JSONObject(raw) }.getOrNull() ?: return emptyList()
        val supported = setOf("chapter", "offset", "encoding", "lineFraction", "end")
        if (anchor.keys().asSequence().any { it !in supported && !anchor.isNull(it) }) return emptyList()
        if (!anchor.isNull("chapter") && number(anchor.opt("chapter")) != 0L) return emptyList()
        if (!anchor.isNull("lineFraction") && (anchor.opt("lineFraction") as? Number)?.toDouble() != 0.0) return emptyList()
        val encoding = textAnchorEncoding(anchor.opt("encoding"))
        if (!anchor.isNull("encoding") && (encoding == null || encoding != doc.textEncoding)) return emptyList()
        val offset = number(anchor.opt("offset"))?.takeIf { it in 0..Int.MAX_VALUE }?.toInt() ?: return emptyList()
        val end = offset.toLong() + quote.length
        if (end > Int.MAX_VALUE || !anchor.isNull("end") && number(anchor.opt("end")) != end) return emptyList()
        val segments = doc.textHighlightSegments(offset, end.toInt())
        if (segments.joinToString("") { it.quote } != quote) return emptyList()
        return segments.map { it.copy(style = style, noteOnly = noteOnly) }
    }

    private fun encodeHighlight(doc: NativeDocument?, entry: HighlightEntry): String? {
        if (doc?.format != "TXT" || doc.textEncoding == "big5-hkscs") return null
        val start = (doc.sourceOffset(entry.start.page) ?: return null) + entry.start.start
        val end = (doc.sourceOffset(entry.end.page) ?: return null) + entry.end.end
        if (!doc.textHighlightSegments(start, end).matchesTextRanges(entry.segments)) return null
        return JSONObject().put("encoding", exchangeTextEncoding(doc.textEncoding)).put("offset", start)
            .put("lineFraction", 0).put("end", end).toString()
    }

    private fun textAnchorEncoding(value: Any?): String? {
        val name = (value as? String)?.lowercase() ?: return null
        return when (name) {
            "big-5", "cp950", "windows-950" -> "big5"
            "unicode", "utf16", "utf-16" -> "utf-16le"
            "unicodefffe" -> "utf-16be"
            "utf32", "utf-32" -> "utf-32le"
            else -> runCatching { java.nio.charset.Charset.forName(name).name().lowercase() }.getOrNull()
        }
    }

    private fun exchangeTextEncoding(encoding: String?): String? =
        if (encoding == "utf-32le") "utf-32" else encoding

    private fun resolve(doc: NativeDocument, raw: String): PageMark? {
        if (doc.hasFixedPages) {
            val page = raw.toIntOrNull() ?: return null
            return if (page in 1..doc.pageCount) PageMark(page - 1, "") else null
        }
        if (doc is Epub) {
            if (doc.fixedSheets.isNotEmpty()) {
                val page = if (raw.startsWith("native-page-view:")) {
                    val anchor = runCatching { validateJson(raw.removePrefix("native-page-view:"));
                        JSONObject(raw.removePrefix("native-page-view:")) }.getOrNull() ?: return null
                    if (anchor.keys().asSequence().any { it !in setOf("page", "x", "y") }) return null
                    for (key in listOf("x", "y")) if (anchor.has(key)) {
                        val coordinate = (anchor.opt(key) as? Number)?.toDouble() ?: return null
                        if (!coordinate.isFinite() || coordinate !in 0.0..1.0) return null
                    }
                    number(anchor.opt("page"))?.takeIf { it in 1..doc.fixedSheets.size.toLong() }?.toInt()
                } else raw.toIntOrNull()
                return page?.takeIf { it in 1..doc.fixedSheets.size }?.let { PageMark(it - 1, "") }
            }
            return resolveEpub(doc, raw)
        }
        if (doc.format != "TXT" || !raw.startsWith('{')) return null
        val anchor = runCatching { validateJson(raw); JSONObject(raw) }.getOrNull() ?: return null
        val supported = setOf("chapter", "offset", "encoding", "lineFraction")
        if (anchor.keys().asSequence().any { it !in supported }) return null
        if (anchor.has("chapter") && number(anchor.opt("chapter")) != 0L) return null
        if (anchor.has("lineFraction") && (anchor.opt("lineFraction") as? Number)?.toDouble() != 0.0) return null
        val encoding = textAnchorEncoding(anchor.opt("encoding")) ?: return null
        if (encoding != doc.textEncoding) return null
        val offset = number(anchor.opt("offset"))?.takeIf { it in 0..Int.MAX_VALUE }?.toInt() ?: return null
        return doc.pageAtOffset(offset)?.let { PageMark(it, "", offset) }
    }

    private fun resolveEpub(doc: Epub, raw: String): PageMark? {
        val position = raw.removePrefix(EPUB_ANCHOR_PREFIX)
        if (!position.startsWith('{')) return null
        val anchor = runCatching { validateJson(position); JSONObject(position) }.getOrNull() ?: return null
        val supported = setOf("chapter", "offset", "lineFraction", "context", "encoding", "textPosition")
        // Only a plain Windows pagination point with an original quotation is portable.
        if (anchor.keys().asSequence().any { it !in supported && !anchor.isNull(it) }) return null
        val context = if (anchor.has("context")) anchor.opt("context") as? String ?: return null else null
        val offset = number(anchor.opt("offset"))?.takeIf { it in 0..Int.MAX_VALUE } ?: return null
        if (context == null && offset != 0L) return null
        if (!anchor.isNull("textPosition")) {
            val point = anchor.optJSONObject("textPosition") ?: return null
            if (context == null || point.keys().asSequence().any { it !in setOf("offset", "sourceOffset", "fraction") }) return null
            if (listOf("offset", "sourceOffset").any { number(point.opt(it))?.let { value -> value in 0..Int.MAX_VALUE } != true }) return null
            val fraction = (point.opt("fraction") as? Number)?.toDouble() ?: return null
            if (fraction !in 0.0..1.0) return null
        }
        if (!anchor.isNull("encoding") && (anchor.opt("encoding") as? String)?.lowercase() != "utf-8") return null
        if (anchor.has("lineFraction")) {
            val fraction = (anchor.opt("lineFraction") as? Number)?.toDouble() ?: return null
            if (fraction !in 0.0..1.0 || (context == null && fraction != 0.0)) return null
        }
        val chapter = number(anchor.opt("chapter"))?.takeIf { it in 0..Int.MAX_VALUE }?.toInt() ?: return null
        return doc.resolveResumeAnchor(chapter, context)
    }

    private fun encode(doc: NativeDocument?, page: Int, offset: Int?): String? {
        if (doc == null || page !in 0 until doc.pageCount) return null
        return when {
            doc.hasFixedPages || (doc is Epub && page in doc.fixedSheets.indices) -> (page + 1).toString()
            doc is Epub -> doc.exchangeResumeAnchor(page, offset)?.let { anchor ->
                val position = JSONObject().put("chapter", anchor.chapter).put("offset", 0).put("lineFraction", 0)
                anchor.context?.let { position.put("context", it) }
                EPUB_ANCHOR_PREFIX + position
            }
            doc.format == "TXT" -> {
                if (doc.textEncoding == "big5-hkscs") return null
                val position = offset ?: doc.sourceOffset(page) ?: return null
                if (doc.pageAtOffset(position) != page) return null
                JSONObject().put("encoding", exchangeTextEncoding(doc.textEncoding)).put("offset", position).put("lineFraction", 0).toString()
            }
            else -> null
        }
    }

    private fun goalDate(value: Any): LocalDate {
        val day = number(value)?.takeIf { it in 0..lastDayNumber } ?: error("无效阅读日期")
        return firstDay.plusDays(day)
    }

    private fun goalSettings(raw: Any?): ReadingGoals.Settings? {
        if (raw !is String || raw.length > 65_536) return null
        val value = runCatching { validateJson(raw); JSONObject(raw) }.getOrNull() ?: return null
        val daily = number(value.opt("dailyMinutes"))?.takeIf { it in 1..1440 }?.toInt()
        val annual = number(value.opt("annualBooks"))?.takeIf { it in 1..9999 }?.toInt()
        val enabled = value.opt("enabled") as? Boolean
        val countPdf = value.opt("includePdf") as? Boolean
        if (value.keys().asSequence().any {
            when (it) {
                "dailyMinutes" -> daily == null
                "annualBooks" -> annual == null
                "enabled" -> enabled == null
                "includePdf" -> countPdf == null
                else -> true
            }
        }) return null
        return ReadingGoals.Settings(daily, annual, enabled, countPdf)
    }

    private fun rows(obj: JSONObject, key: String): List<JSONObject> {
        val array = obj.getJSONArray(key)
        require(array.length() <= 250_000) { "阅读数据条目过多" }
        return (0 until array.length()).map(array::getJSONObject)
    }

    private fun List<JSONObject>.associateByKey(books: Map<String, JSONObject>, key: String): Map<String, JSONObject> {
        val indexed = associateBy { row ->
            val id = row.get(key) as String
            validatePosition(row)
            require(id in books) { "位置关联了未知书籍" }
            id
        }
        require(indexed.size == size) { "阅读位置重复" }
        return indexed
    }

    private fun marks(root: JSONObject, key: String, books: Map<String, JSONObject>): Map<String, List<JSONObject>> {
        val ids = mutableSetOf<Long>()
        val locations = mutableSetOf<Pair<String, String>>()
        return rows(root, key).groupBy { row ->
            val id = row.get("bookId") as String
            val markId = number(row.get("id"))
            val position = validatePosition(row)
            require(id in books && markId != null && markId > 0 && ids.add(markId) && locations.add(id to position)) {
                "无效或重复的标注"
            }
            if (key == "annotations") {
                for (field in listOf("note", "quotation", "highlight")) require(row.get(field) is String)
                require(row.getString("note").length <= 4_194_304 && !row.getString("note").contains('\u0000'))
            }
            id
        }
    }

    private fun metadataText(row: JSONObject, field: String): String? =
        (row.opt(field) as? String)?.trim()?.takeIf { it.isNotEmpty() && it.length <= 65_536 && '\u0000' !in it }

    private fun validatePosition(row: JSONObject): String {
        val raw = row.get("position") as String
        require(raw.isNotBlank() && raw.length <= 262_144 && !raw.contains('\u0000')) { "无效阅读位置" }
        return raw
    }

    private fun number(value: Any?): Long? = when (value) {
        is Int -> value.toLong()
        is Long -> value
        else -> null
    }

    private fun validateJson(text: String) {
        JsonReader(StringReader(text)).use { reader ->
            scan(reader, 0)
            require(reader.peek() == JsonToken.END_DOCUMENT) { "JSON 含有多余数据" }
        }
    }

    private fun scan(reader: JsonReader, depth: Int) {
        require(depth <= 32) { "JSON 嵌套过深" }
        when (reader.peek()) {
            JsonToken.BEGIN_OBJECT -> {
                reader.beginObject()
                val keys = mutableSetOf<String>()
                while (reader.hasNext()) {
                    require(keys.add(reader.nextName())) { "JSON 含有重复字段" }
                    scan(reader, depth + 1)
                }
                reader.endObject()
            }
            JsonToken.BEGIN_ARRAY -> {
                reader.beginArray()
                while (reader.hasNext()) scan(reader, depth + 1)
                reader.endArray()
            }
            else -> reader.skipValue()
        }
    }
}
