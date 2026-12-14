package com.matthewdailytools.seareader

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.icu.text.Normalizer2
import android.net.Uri
import android.os.Build
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import com.google.mlkit.vision.text.chinese.ChineseTextRecognizerOptions
import com.google.mlkit.vision.text.japanese.JapaneseTextRecognizerOptions
import java.io.File
import kotlin.math.roundToInt

internal object ReaderOcr {
    private const val MAX_IMAGE_EDGE = 2200
    enum class Script(val titleResource: Int) {
        LATIN(R.string.ocr_latin),
        CHINESE(R.string.ocr_chinese),
        JAPANESE(R.string.ocr_japanese)
    }

    /** Called on the reader's background executor. A separate document owns the rasterizer. */
    fun recognize(file: File, page: Int, script: Script = Script.LATIN): String {
        val image = NativeDocument.open(file).use { document ->
            require(document.hasFixedPages && page in 0 until document.pageCount) { "无法读取当前原稿页" }
            checkNotNull(document.render(page, 1800)) { "无法渲染当前原稿页" }
        }
        try {
            return recognize(InputImage.fromBitmap(image, 0), script)
        } finally {
            image.recycle()
        }
    }

    fun recognizeImage(context: Context, uri: Uri, script: Script): String {
        val image = decodeImage(context, uri)
        try {
            return recognize(InputImage.fromBitmap(image, 0), script)
        } finally {
            image.recycle()
        }
    }

    internal fun decodeImage(context: Context, uri: Uri): Bitmap {
        if (Build.VERSION.SDK_INT < 28) return decodeSampledImage(context, uri)
        val source = ImageDecoder.createSource(context.contentResolver, uri)
        return ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
            val width = info.size.width
            val height = info.size.height
            val scale = MAX_IMAGE_EDGE.toDouble() / maxOf(width, height)
            if (scale < 1) decoder.setTargetSize(maxOf(1, (width * scale).roundToInt()),
                maxOf(1, (height * scale).roundToInt()))
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
        }
    }

    private fun decodeSampledImage(context: Context, uri: Uri): Bitmap {
        val resolver = context.contentResolver
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        checkNotNull(resolver.openInputStream(uri)).use { BitmapFactory.decodeStream(it, null, bounds) }
        require(bounds.outWidth > 0 && bounds.outHeight > 0)
        val longest = maxOf(bounds.outWidth, bounds.outHeight)
        val options = BitmapFactory.Options().apply {
            inSampleSize = 1
            while ((longest - 1) / inSampleSize >= MAX_IMAGE_EDGE) inSampleSize *= 2
        }
        val bitmap = checkNotNull(resolver.openInputStream(uri)).use {
            checkNotNull(BitmapFactory.decodeStream(it, null, options))
        }
        return try {
            resolver.openInputStream(uri)?.use { bitmap.orientFromExif(it) } ?: bitmap
        } catch (error: Exception) {
            bitmap.recycle()
            throw error
        }
    }

    private fun recognize(image: InputImage, script: Script): String {
        val recognizer = when (script) {
            Script.LATIN -> TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
            Script.CHINESE -> TextRecognition.getClient(ChineseTextRecognizerOptions.Builder().build())
            Script.JAPANESE -> TextRecognition.getClient(JapaneseTextRecognizerOptions.Builder().build())
        }
        try {
            val result = Tasks.await(recognizer.process(image))
            if (script == Script.JAPANESE && result.textBlocks.size > 1 &&
                result.textBlocks.all { block ->
                    block.boundingBox?.let { it.height() >= it.width() * 2 } == true &&
                        block.lines.all { line -> line.boundingBox?.let { it.height() > it.width() } == true }
                }) {
                return result.textBlocks.sortedByDescending { it.boundingBox?.centerX() ?: 0 }
                    .joinToString("\n") { it.text.filterNot(Char::isWhitespace) }.trim()
            }
            return result.text.trim()
        } finally {
            recognizer.close()
        }
    }

    private val canonicalText = Normalizer2.getNFCInstance()
    private val decomposedText = Normalizer2.getNFDInstance()

    private class TextQuery(term: String) {
        private val normalized = canonicalText.normalize(term)
        val lookahead = decomposedText.normalize(term).length - 1 + SEARCH_EXCERPT_TRAILING_CONTEXT

        fun matches(body: String): Sequence<IntRange> = sequence {
            if (body.isEmpty()) return@sequence
            val source: String
            val originalOffsets: IntArray?
            if (body.all { it.code < 128 }) {
                source = body
                originalOffsets = null
            } else {
                // Keep each canonical sequence intact and remember its original UTF-16 boundaries.
                source = canonicalText.normalize(body)
                val unchanged = source == body
                val offsets = IntArray(source.length + 1) { -1 }
                offsets[0] = 0
                var start = 0
                var normalizedEnd = 0
                while (start < body.length) {
                    var end = start
                    do {
                        end += Character.charCount(body.codePointAt(end))
                    } while (end < body.length && !canonicalText.hasBoundaryBefore(body.codePointAt(end)))
                    normalizedEnd = if (unchanged) end else
                        normalizedEnd + canonicalText.normalize(body.subSequence(start, end)).length
                    offsets[normalizedEnd] = end
                    start = end
                }
                originalOffsets = offsets
            }

            var cursor = 0
            while (cursor <= source.length - normalized.length) {
                val matchStart = source.indexOf(normalized, startIndex = cursor, ignoreCase = true)
                if (matchStart < 0) break
                val matchEnd = matchStart + normalized.length
                val originalStart = originalOffsets?.get(matchStart) ?: matchStart
                val originalEnd = originalOffsets?.get(matchEnd) ?: matchEnd
                if (originalStart >= 0 && originalEnd >= 0) {
                    yield(originalStart until originalEnd)
                    cursor = matchEnd
                } else {
                    cursor = matchStart + 1
                }
            }
        }
    }

    data class Hit(override val page: Int, override val fromOcr: Boolean, override val excerpt: String,
                   val offset: Int? = null) : ReaderFindHit {
        override val canStep get() = !fromOcr && offset != null
    }
    internal fun textMatch(document: NativeDocument, hit: Hit, term: String, fixedProjection: Boolean = false): List<TextHighlight> {
        val start = hit.offset ?: return emptyList()
        val query = if (fixedProjection) FixedEpubSearchText.normalize(term) else term.trim()
        if (hit.fromOcr || query.isEmpty() || hit.page !in 0 until document.pageCount) return emptyList()
        val matching = TextQuery(query)
        val (window, pageLength) = searchWindow(document, hit.page, matching.lookahead, fixedProjection)
        if (start !in 0 until pageLength) return emptyList()
        val match = matching.matches(window).firstOrNull { it.first >= start }?.takeIf { it.first == start }
            ?: return emptyList()
        if (fixedProjection) {
            return listOf(TextHighlight(hit.page, match.first, match.last + 1, window.substring(match)))
        }
        val length = match.last + 1 - match.first
        return buildList {
            var offset = start
            var remaining = length
            for (page in hit.page until document.pageCount) {
                if (remaining == 0) break
                val text = document.text(page) ?: break
                val count = minOf(remaining, text.length - offset)
                if (count > 0) add(TextHighlight(page, offset, offset + count, text.substring(offset, offset + count)))
                remaining -= count
                offset = 0
            }
        }.takeIf { it.sumOf { part -> part.quote.length } == length }.orEmpty()
    }

    data class SearchCursor(val page: Int, val offset: Int) : ReaderFindCursor
    data class SearchBatch(val hits: List<Hit>, val next: SearchCursor?)

    fun search(document: NativeDocument, recognized: Map<Int, String>, term: String): List<Hit> =
        searchHits(document, recognized, term, SearchCursor(0, 0)).toList()

    fun searchBatch(document: NativeDocument, recognized: Map<Int, String>, term: String,
                    start: SearchCursor = SearchCursor(0, 0), fixedProjection: Boolean = false): SearchBatch {
        val hits = searchHits(document, recognized, term, start, fixedProjection).take(AndroidPdfSearch.LIMIT + 1).toList()
        val next = hits.getOrNull(AndroidPdfSearch.LIMIT)?.let { SearchCursor(it.page, it.offset ?: 0) }
        return SearchBatch(hits.take(AndroidPdfSearch.LIMIT), next)
    }

    private fun searchHits(document: NativeDocument, recognized: Map<Int, String>, term: String,
                           start: SearchCursor, fixedProjection: Boolean = false): Sequence<Hit> = sequence {
        val query = if (fixedProjection) FixedEpubSearchText.normalize(term) else term.trim()
        if (query.isEmpty()) return@sequence
        val matching = TextQuery(query)
        for (page in start.page until document.pageCount) {
            if (Thread.currentThread().isInterrupted) throw InterruptedException()
            val (text, pageLength) = searchWindow(document, page, matching.lookahead, fixedProjection)
            val matches = matching.matches(text).takeWhile { it.first < pageLength }.iterator()
            if (matches.hasNext()) {
                val resume = if (page == start.page) start.offset else 0
                for (match in matches) {
                    if (Thread.currentThread().isInterrupted) throw InterruptedException()
                    if (match.first >= resume) yield(Hit(page, false, searchExcerpt(text, match), match.first))
                }
            } else {
                val ocr = recognized[page].orEmpty()
                val match = matching.matches(ocr).firstOrNull()
                if (match != null) yield(Hit(page, true, searchExcerpt(ocr, match)))
            }
        }
    }

    private fun searchWindow(document: NativeDocument, page: Int, lookahead: Int, fixedProjection: Boolean): NativeDocument.TextSearchWindow {
        val source = (document as? Epub)?.fixedSheets?.getOrNull(page)?.searchText?.takeIf { fixedProjection }
        return source?.let { NativeDocument.TextSearchWindow(it, it.length) } ?: document.textSearchWindow(page, lookahead)
    }
}
