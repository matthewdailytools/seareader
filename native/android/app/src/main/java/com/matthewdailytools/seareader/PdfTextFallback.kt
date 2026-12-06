package com.matthewdailytools.seareader

import android.graphics.PointF
import android.graphics.RectF
import com.tom_roush.pdfbox.io.MemoryUsageSetting
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.pdmodel.font.PDType0Font
import com.tom_roush.pdfbox.text.PDFTextStripper
import com.tom_roush.pdfbox.text.TextPosition
import java.io.CharArrayWriter
import java.io.File
import java.io.IOException
import java.text.BreakIterator
import kotlin.math.hypot

internal object PdfTextFallback {
    fun find(file: File, term: String, recognized: Map<Int, String>, cache: File,
             cursor: AndroidPdfSearch.Cursor = AndroidPdfSearch.Cursor()): AndroidPdfSearch.Results? =
        withPdf(file, cache) { pdf ->
            val results = AndroidPdfSearch.Accumulator(term, recognized)
            var nextPage = cursor.page
            fun startOrdinal(page: Int) = if (page == cursor.page) cursor.ordinal else 1
            fun complete(end: Int) {
                while (nextPage < end) {
                    if (Thread.currentThread().isInterrupted || results.next != null) throw SearchStopped()
                    results.add(nextPage, emptyList(), startOrdinal(nextPage))
                    nextPage++
                }
            }
            val writer = CharArrayWriter()
            val reader = PageReader(writer) { index, body, glyphs ->
                complete(index)
                val hits = mutableListOf<AndroidPdfSearch.Hit>()
                var start = body.indexOf(term, ignoreCase = true)
                val first = startOrdinal(index)
                var ordinal = 1
                var glyphIndex = 0
                while (start >= 0 && hits.size < results.capacity) {
                    if (Thread.currentThread().isInterrupted) throw SearchStopped()
                    val end = start + term.length
                    if (ordinal >= first) {
                        while (glyphIndex < glyphs.size && glyphs[glyphIndex].end <= start) glyphIndex++
                        val bounds = glyphs.subList(glyphIndex, glyphs.size).takeWhile { it.start < end }.map { it.bounds }
                        hits.add(AndroidPdfSearch.Hit(index, bounds, searchExcerpt(body, start, term), ordinal))
                    }
                    ordinal++
                    start = body.indexOf(term, end, ignoreCase = true)
                }
                results.add(index, hits, first)
                nextPage = index + 1
                if (results.next != null) throw SearchStopped()
            }
            reader.startPage = cursor.page + 1
            try {
                reader.writeText(pdf, writer)
                complete(pdf.numberOfPages)
            } catch (_: SearchStopped) {
                // A cancellation or result limit can end extraction between pages.
            }
            results.result()
        }

    fun pageText(file: File, page: Int, cache: File): String? = withPdf(file, cache) { pdf ->
        if (page !in 0 until pdf.numberOfPages) return@withPdf null
        PDFTextStripper().apply {
            startPage = page + 1
            endPage = page + 1
            sortByPosition = true
        }.getText(pdf).trim().takeIf { it.isNotEmpty() }
    }

    fun select(file: File, page: Int, start: PointF, end: PointF, cache: File): AndroidPdfSearch.SelectedText? =
        withPdf(file, cache) { pdf ->
            if (page !in 0 until pdf.numberOfPages) return@withPdf null
            val writer = CharArrayWriter()
            var selected: AndroidPdfSearch.SelectedText? = null
            val reader = PageReader(writer) { _, body, glyphs ->
                selected = selection(body, glyphs, start, end)
            }
            reader.startPage = page + 1
            reader.endPage = page + 1
            reader.writeText(pdf, writer)
            selected
        }

    private fun selection(body: String, glyphs: List<Glyph>, start: PointF, end: PointF): AndroidPdfSearch.SelectedText? {
        val anchor = nearest(glyphs, start) ?: return null
        val from: Int
        val to: Int
        if (hypot(start.x - end.x, start.y - end.y) < .008f) {
            val words = BreakIterator.getWordInstance().apply { setText(body) }
            from = words.preceding(anchor.start + 1).takeUnless { it == BreakIterator.DONE } ?: anchor.start
            to = words.following(anchor.start).takeUnless { it == BreakIterator.DONE } ?: anchor.end
        } else {
            val target = nearest(glyphs, end, requireProximity = false) ?: return null
            from = minOf(anchor.start, target.start)
            to = maxOf(anchor.end, target.end)
        }
        val text = body.substring(from, to).trim()
        val bounds = glyphs.filter { it.end > from && it.start < to }.map { it.bounds }
        return AndroidPdfSearch.SelectedText(text, bounds).takeIf { text.isNotBlank() && bounds.isNotEmpty() }
    }

    private fun nearest(glyphs: List<Glyph>, point: PointF, requireProximity: Boolean = true): Glyph? {
        fun distance(box: RectF): Float {
            val dx = point.x - point.x.coerceIn(box.left, box.right)
            val dy = point.y - point.y.coerceIn(box.top, box.bottom)
            return hypot(dx, dy)
        }
        val closest = glyphs.minByOrNull { distance(it.bounds) } ?: return null
        return closest.takeIf { !requireProximity || distance(it.bounds) <= it.lineHeight * 1.25f }
    }

    private fun <T> withPdf(file: File, cache: File, read: (PDDocument) -> T?): T? = try {
        val memory = MemoryUsageSetting.setupMixed(8L * 1024 * 1024, 128L * 1024 * 1024).setTempDir(cache)
        PDDocument.load(file, memory).use(read)
    } catch (_: IOException) {
        null
    } catch (_: RuntimeException) {
        null
    }

    private class SearchStopped : IOException()
    private data class Glyph(val start: Int, val end: Int, val bounds: RectF, val lineHeight: Float)

    private class PageReader(
        private val writer: CharArrayWriter, private val outputPage: (Int, String, List<Glyph>) -> Unit
    ) : PDFTextStripper() {
        private val glyphs = mutableListOf<Glyph>()
        private val verticalText = mutableListOf<TextPosition>()
        private val verticalOutlines = mutableMapOf<Pair<PDType0Font, Int>, RectF>()
        private var acceptedGlyphs = 0
        private var rotation = 0
        private var width = 0f
        private var height = 0f

        init {
            sortByPosition = true
            lineSeparator = " "
        }

        override fun startPage(page: PDPage) {
            writer.reset()
            glyphs.clear()
            verticalText.clear()
            verticalOutlines.clear()
            acceptedGlyphs = 0
            val frame = page.cropBox
            rotation = page.rotation
            width = frame.width
            height = frame.height
        }

        override fun processTextPosition(text: TextPosition) {
            if (Thread.currentThread().isInterrupted) throw SearchStopped()
            if (acceptedGlyphs++ >= 200_000) return
            if (text.font is PDType0Font && text.font.isVertical) {
                verticalText.add(text)
            } else {
                super.processTextPosition(text)
            }
        }

        override fun writeString(text: String, positions: MutableList<TextPosition>) {
            if (width > 0 && height > 0 && positions.joinToString("") { it.unicode } == text) {
                var offset = writer.size()
                for (position in positions) {
                    val end = offset + position.unicode.length
                    rectangle(position)?.let {
                        val directionHeight = if (position.dir == 90f || position.dir == 270f) width else height
                        glyphs.add(Glyph(offset, end, it, position.height / directionHeight))
                    }
                    offset = end
                }
            }
            super.writeString(text, positions)
        }

        override fun endPage(page: PDPage) {
            appendVerticalColumns()
            outputPage(currentPageNo - 1, writer.toString(), glyphs)
        }

        private fun appendVerticalColumns() {
            val ordered = verticalText.sortedByDescending { it.textMatrix.translateX }
            var start = 0
            while (start < ordered.size) {
                val first = ordered[start].textMatrix
                val halfEm = hypot(first.scaleX, first.shearY) / 2
                var end = start + 1
                while (end < ordered.size && first.translateX - ordered[end].textMatrix.translateX < halfEm) end++
                if (writer.size() > 0) writer.write(" ")
                // Vertical CJK columns advance top to bottom and right to left.
                for (position in ordered.subList(start, end).sortedByDescending { it.textMatrix.translateY }) {
                    val text = position.unicode
                    val offset = writer.size()
                    writer.write(text)
                    verticalRectangle(position, position.font as PDType0Font)?.let {
                        glyphs.add(Glyph(offset, offset + text.length, it, minOf(it.width(), it.height())))
                    }
                }
                start = end
            }
        }

        private fun verticalRectangle(glyph: TextPosition, font: PDType0Font): RectF? {
            val code = glyph.characterCodes.singleOrNull() ?: return null
            val outline = verticalOutlines.getOrPut(font to code) {
                val bounds = RectF()
                try {
                    font.getPath(code)?.computeBounds(bounds, true)
                } catch (_: IOException) {
                    // A missing glyph outline leaves text searchable without a guessed rectangle.
                }
                bounds
            }
            if (outline.isEmpty) return null
            val matrix = font.fontMatrix.multiply(glyph.textMatrix)
            val corners = listOf(
                matrix.transformPoint(outline.left, outline.top),
                matrix.transformPoint(outline.right, outline.top),
                matrix.transformPoint(outline.left, outline.bottom),
                matrix.transformPoint(outline.right, outline.bottom)
            )
            return displayRectangle(
                corners.minOf { it.x } / width, 1f - corners.maxOf { it.y } / height,
                corners.maxOf { it.x } / width, 1f - corners.minOf { it.y } / height, rotation
            )
        }

        private fun rectangle(glyph: TextPosition): RectF? {
            val direction = glyph.dir.toInt()
            val sideways = direction == 90 || direction == 270
            val glyphWidth = if (sideways) height else width
            val glyphHeight = if (sideways) width else height
            // PDFBox normalizes to the text direction. Undo it before applying display rotation.
            val left = glyph.xDirAdj / glyphWidth
            val right = (glyph.xDirAdj + glyph.widthDirAdj) / glyphWidth
            val top = (glyph.yDirAdj - glyph.height) / glyphHeight
            val bottom = glyph.yDirAdj / glyphHeight
            return displayRectangle(left, top, right, bottom, (rotation - direction + 360) % 360)
        }

        private fun displayRectangle(left: Float, top: Float, right: Float, bottom: Float, angle: Int): RectF? {
            val bounds = when (angle) {
                90 -> RectF(1f - bottom, left, 1f - top, right)
                180 -> RectF(1f - right, 1f - bottom, 1f - left, 1f - top)
                270 -> RectF(top, 1f - right, bottom, 1f - left)
                else -> RectF(left, top, right, bottom)
            }
            return bounds.takeIf { !it.isEmpty && it.intersect(0f, 0f, 1f, 1f) }
        }
    }
}
