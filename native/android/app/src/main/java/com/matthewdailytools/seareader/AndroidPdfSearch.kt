package com.matthewdailytools.seareader

import android.annotation.SuppressLint
import android.annotation.TargetApi
import android.graphics.Point
import android.graphics.PointF
import android.graphics.RectF
import android.graphics.pdf.PdfRenderer
import android.graphics.pdf.PdfRendererPreV
import android.graphics.pdf.models.PageMatchBounds
import android.graphics.pdf.models.selection.PageSelection
import android.graphics.pdf.models.selection.SelectionBoundary
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.ext.SdkExtensions
import androidx.annotation.ChecksSdkIntAtLeast
import androidx.annotation.RequiresExtension
import java.io.File

internal object AndroidPdfSearch {
    data class Hit(
        override val page: Int, val bounds: List<RectF>, override val excerpt: String, val ordinal: Int,
        override val fromOcr: Boolean = false, val annotation: Boolean = false
    ) : ReaderFindHit {
        override val canStep get() = fromOcr || bounds.isNotEmpty()
    }
    data class Cursor(val page: Int = 0, val ordinal: Int = 1) : ReaderFindCursor
    data class Results(val hits: List<Hit>, val next: Cursor? = null)

    val isAvailable: Boolean
        get() = Build.VERSION.SDK_INT >= 35 || hasPdfExtension()

    @ChecksSdkIntAtLeast(extension = Build.VERSION_CODES.S, api = 13)
    private fun hasPdfExtension(): Boolean =
        Build.VERSION.SDK_INT >= 31 && SdkExtensions.getExtensionVersion(Build.VERSION_CODES.S) >= 13

    fun find(file: File, query: String, recognized: Map<Int, String>, cache: File? = null,
             cursor: Cursor = Cursor()): Results? {
        val term = query.trim()
        if (term.isEmpty()) return Results(emptyList())
        return when {
            Build.VERSION.SDK_INT >= 35 -> Api35.find(file, term, recognized, cursor)
            hasPdfExtension() -> Extension13.find(file, term, recognized, cursor)
            cache != null -> PdfTextFallback.find(file, term, recognized, cache, cursor)
            else -> null
        }
    }

    fun pageText(file: File, page: Int, cache: File): String? = when {
        Build.VERSION.SDK_INT >= 35 -> Api35.pageText(file, page)
        hasPdfExtension() -> Extension13.pageText(file, page)
        else -> PdfTextFallback.pageText(file, page, cache)
    }

    data class SelectedText(val text: String, val bounds: List<RectF>)

    fun select(file: File, page: Int, start: PointF, end: PointF, cache: File? = null): SelectedText? = when {
        Build.VERSION.SDK_INT >= 35 -> Api35.select(file, page, start, end)
        hasPdfExtension() -> Extension13.select(file, page, start, end)
        cache != null -> PdfTextFallback.select(file, page, start, end, cache)
        else -> null
    }

    @RequiresExtension(extension = Build.VERSION_CODES.S, version = 13)
    private fun boundary(position: PointF, width: Int, height: Int) = SelectionBoundary(
        Point((position.x * width).toInt().coerceIn(0, width - 1),
            (position.y * height).toInt().coerceIn(0, height - 1))
    )

    @RequiresExtension(extension = Build.VERSION_CODES.S, version = 13)
    private fun selection(result: PageSelection?, width: Int, height: Int): SelectedText? {
        val contents = result?.selectedTextContents ?: return null
        val text = contents.joinToString("\n") { it.text }.trim()
        val bounds = contents.flatMap { it.bounds }.mapNotNull { normalized(it, width, height) }
        return SelectedText(text, bounds).takeIf { text.isNotBlank() && bounds.isNotEmpty() }
    }

    private fun normalized(rect: RectF, width: Int, height: Int): RectF? =
        RectF(rect.left / width, rect.top / height, rect.right / width, rect.bottom / height)
            .takeIf { !it.isEmpty && it.intersect(0f, 0f, 1f, 1f) }

    // The renderer owns its descriptor after construction and releases it on close.
    private inline fun <T> open(file: File, create: (ParcelFileDescriptor) -> T): T {
        val descriptor = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        try {
            return create(descriptor)
        } catch (error: Throwable) {
            descriptor.close()
            throw error
        }
    }

    // Android 15 includes the shared PDF types even without the S extension.
    @SuppressLint("NewApi")
    @TargetApi(35)
    private object Api35 {
        fun pageText(file: File, index: Int): String? = open(file, ::PdfRenderer).use { renderer ->
            if (index !in 0 until renderer.pageCount) return@use null
            renderer.openPage(index).use { page ->
                page.textContents.joinToString("\n") { it.text }.trim().takeIf { it.isNotEmpty() }
            }
        }

        fun select(file: File, index: Int, start: PointF, end: PointF) =
            open(file, ::PdfRenderer).use { renderer ->
                renderer.openPage(index).use { page ->
                    val width = page.width
                    val height = page.height
                    val result = page.selectContent(boundary(start, width, height), boundary(end, width, height))
                    selection(result, width, height)
                }
            }

        fun find(file: File, term: String, recognized: Map<Int, String>, cursor: Cursor) = open(file, ::PdfRenderer).use { renderer ->
            scan(renderer.pageCount, term, recognized, cursor) { index, start, capacity ->
                renderer.openPage(index).use { page ->
                    val matches = page.searchText(term)
                    hits(index, page.width, page.height, matches, term, start, capacity) {
                        page.textContents.joinToString("") { it.text }
                    }
                }
            }
        }
    }

    @RequiresExtension(extension = Build.VERSION_CODES.S, version = 13)
    internal object Extension13 {
        fun pageText(file: File, index: Int): String? = open(file, ::PdfRendererPreV).use { renderer ->
            if (index !in 0 until renderer.pageCount) return@use null
            renderer.openPage(index).use { page ->
                page.textContents.joinToString("\n") { it.text }.trim().takeIf { it.isNotEmpty() }
            }
        }

        fun select(file: File, index: Int, start: PointF, end: PointF) =
            open(file, ::PdfRendererPreV).use { renderer ->
                renderer.openPage(index).use { page ->
                    val width = page.width
                    val height = page.height
                    val result = page.selectContent(boundary(start, width, height), boundary(end, width, height))
                    selection(result, width, height)
                }
            }

        fun find(file: File, term: String, recognized: Map<Int, String>, cursor: Cursor = Cursor()) =
            open(file, ::PdfRendererPreV).use { renderer ->
                scan(renderer.pageCount, term, recognized, cursor) { index, start, capacity ->
                    renderer.openPage(index).use { page ->
                        val matches = page.searchText(term)
                        hits(index, page.width, page.height, matches, term, start, capacity) {
                            page.textContents.joinToString("") { it.text }
                        }
                    }
                }
            }
    }

    @RequiresExtension(extension = Build.VERSION_CODES.S, version = 13)
    private fun hits(
        page: Int, width: Int, height: Int, matches: List<PageMatchBounds>, term: String,
        start: Int, capacity: Int, text: () -> String
    ): List<Hit> {
        if (matches.isEmpty()) return emptyList()
        val body = runCatching(text).getOrDefault("")
        return matches.asSequence().withIndex().drop(start - 1).mapNotNull { (index, match) ->
            val bounds = match.bounds.mapNotNull { normalized(it, width, height) }
            if (bounds.isEmpty()) null else Hit(page, bounds, searchExcerpt(body, match.textStartIndex, term), index + 1)
        }.take(capacity).toList()
    }

    private inline fun scan(count: Int, term: String, recognized: Map<Int, String>, cursor: Cursor,
                            page: (Int, Int, Int) -> List<Hit>): Results {
        val results = Accumulator(term, recognized)
        for (index in cursor.page until count) {
            if (Thread.currentThread().isInterrupted) break
            val start = if (index == cursor.page) cursor.ordinal else 1
            results.add(index, runCatching { page(index, start, results.capacity) }.getOrDefault(emptyList()), start)
            if (results.next != null) break
        }
        return results.result()
    }

    internal class Accumulator(private val term: String, private val recognized: Map<Int, String>) {
        private val hits = mutableListOf<Hit>()
        val capacity: Int get() = LIMIT - hits.size + 1
        var next: Cursor? = null
            private set

        fun add(page: Int, found: List<Hit>, start: Int = 1) {
            val remaining = capacity - 1
            if (found.isNotEmpty()) {
                hits.addAll(found.take(remaining))
                next = found.getOrNull(remaining)?.let { Cursor(it.page, it.ordinal) }
            } else if (start == 1) {
                val ocr = recognized[page].orEmpty()
                val offset = ocr.indexOf(term, ignoreCase = true)
                if (offset >= 0) {
                    if (remaining == 0) next = Cursor(page)
                    else hits.add(Hit(page, emptyList(), searchExcerpt(ocr, offset, term), ordinal = 1, fromOcr = true))
                }
            }
        }

        fun result() = Results(hits, next)
    }

    const val LIMIT = 250
}

internal const val SEARCH_EXCERPT_TRAILING_CONTEXT = 36

private val excerptWhitespace = Regex("""\s+""")

internal fun searchExcerpt(body: String, offset: Int, term: String): String {
    if (offset < 0 || !body.regionMatches(offset, term, 0, term.length, ignoreCase = true)) return term
    return searchExcerpt(body, offset until (offset + term.length))
}

internal fun searchExcerpt(body: String, match: IntRange): String {
    var start = (match.first - 24).coerceAtLeast(0)
    var end = (match.last + 1 + SEARCH_EXCERPT_TRAILING_CONTEXT).coerceAtMost(body.length)
    if (start > 0 && body[start].isLowSurrogate() && body[start - 1].isHighSurrogate()) start--
    if (end < body.length && end > 0 && body[end].isLowSurrogate() && body[end - 1].isHighSurrogate()) end++
    return body.substring(start, end).replace(excerptWhitespace, " ").trim()
}
