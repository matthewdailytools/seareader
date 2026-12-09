package com.matthewdailytools.seareader

import com.tom_roush.pdfbox.cos.COSDictionary
import com.tom_roush.pdfbox.cos.COSName
import com.tom_roush.pdfbox.cos.COSNumber
import com.tom_roush.pdfbox.io.MemoryUsageSetting
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.pdmodel.encryption.InvalidPasswordException
import com.tom_roush.pdfbox.pdmodel.interactive.action.PDActionGoTo
import com.tom_roush.pdfbox.pdmodel.interactive.documentnavigation.destination.PDNamedDestination
import com.tom_roush.pdfbox.pdmodel.interactive.documentnavigation.destination.PDPageDestination
import com.tom_roush.pdfbox.pdmodel.interactive.documentnavigation.outline.PDOutlineItem
import com.tom_roush.pdfbox.rendering.PDFRenderer
import java.io.File
import java.io.IOException
import java.util.Collections
import java.util.IdentityHashMap

internal object PdfContents {
    data class Metadata(
        val outline: List<NativeDocument.ContentsEntry> = emptyList(),
        val labels: Map<Int, String> = emptyMap()
    )

    fun read(file: File, cache: File, pageCount: Int): Metadata = try {
        val memory = MemoryUsageSetting.setupMixed(8L * 1024 * 1024, 128L * 1024 * 1024).setTempDir(cache)
        PDDocument.load(file, memory).use { pdf -> metadata(pdf, pageCount) }
    } catch (_: IOException) {
        Metadata()
    } catch (_: RuntimeException) {
        Metadata()
    }

    // Older PdfRenderer versions sometimes report readable PDFs as password failures.
    fun openForFallbackRendering(file: File, cache: File?, failure: SecurityException): PDDocument = try {
        val memory = MemoryUsageSetting.setupMixed(8L * 1024 * 1024, 128L * 1024 * 1024).setTempDir(cache)
        val pdf = PDDocument.load(file, memory)
        try {
            if (pdf.numberOfPages == 0) throw PdfOpenFailure(R.string.pdf_damaged, failure)
            pdf
        } catch (error: Throwable) {
            runCatching { pdf.close() }
            throw error
        }
    } catch (error: PdfOpenFailure) {
        throw error
    } catch (error: InvalidPasswordException) {
        throw PdfOpenFailure(R.string.pdf_password_required, error)
    } catch (error: IOException) {
        throw PdfOpenFailure(R.string.pdf_damaged, error)
    } catch (error: RuntimeException) {
        throw PdfOpenFailure(R.string.pdf_damaged, error)
    }

    fun metadata(pdf: PDDocument, pageCount: Int): Metadata = Metadata(
        runCatching { outline(pdf, pageCount) }.getOrDefault(emptyList()),
        runCatching { labels(pdf, pageCount) }.getOrDefault(emptyMap())
    )

    fun renderFallbackPage(pdf: PDDocument, renderer: PDFRenderer, page: Int, width: Int): android.graphics.Bitmap {
        val source = pdf.getPage(page)
        val crop = source.cropBox
        val rotated = source.rotation == 90 || source.rotation == 270
        val pageWidth = if (rotated) crop.height else crop.width
        val pageHeight = if (rotated) crop.width else crop.height
        require(pageWidth.isFinite() && pageWidth > 0 && pageHeight.isFinite() && pageHeight > 0)
        return renderer.renderImage(page, minOf(width.toFloat() / pageWidth, 4096f / pageHeight))
    }

    private fun outline(pdf: PDDocument, pageCount: Int): List<NativeDocument.ContentsEntry> {
        val first = pdf.documentCatalog.documentOutline?.firstChild ?: return emptyList()
        val pages = IdentityHashMap<COSDictionary, Int>()
        for ((index, page) in pdf.pages.withIndex()) {
            if (index >= pageCount) break
            pages[page.cosObject] = index
        }
        val visited = Collections.newSetFromMap(IdentityHashMap<COSDictionary, Boolean>())
        val pending = ArrayDeque<Pair<PDOutlineItem, Int>>()
        pending.addLast(first to 0)
        return buildList {
            while (pending.isNotEmpty() && visited.size < 10_000) {
                val (item, depth) = pending.removeLast()
                if (!visited.add(item.cosObject)) continue
                item.nextSibling?.let { pending.addLast(it to depth) }
                if (depth < 64) item.firstChild?.let { pending.addLast(it to depth + 1) }
                val title = item.title?.trim()?.takeIf { it.isNotEmpty() } ?: continue
                val destination = (try { item.findDestinationPage(pdf) } catch (_: IOException) { null }) ?: continue
                val index = pages[destination.cosObject] ?: continue
                val position = runCatching { outlinePosition(pdf, item, destination) }.getOrNull()
                add(NativeDocument.ContentsEntry(index, title.take(512), depth, fixedPosition = position))
            }
        }
    }

    private fun outlinePosition(pdf: PDDocument, item: PDOutlineItem, page: PDPage): NativeDocument.FixedContentsPosition? {
        val destination = item.destination ?: (item.action as? PDActionGoTo)?.destination
        val resolved = if (destination is PDNamedDestination) pdf.documentCatalog.findNamedDestinationPage(destination) else destination
        val operands = (resolved as? PDPageDestination)?.cosObject ?: return null
        val mode = (operands.getObject(1) as? COSName)?.name
        // Read operands directly to retain fractional values and distinguish PDF null from -1.
        fun coordinate(index: Int): Float? = if (index < operands.size())
            (operands.getObject(index) as? COSNumber)?.floatValue()?.takeIf(Float::isFinite) else null
        val (left, top) = when (mode) {
            "XYZ" -> coordinate(2) to coordinate(3)
            "FitH", "FitBH" -> null to coordinate(2)
            "FitV", "FitBV" -> coordinate(2) to null
            "FitR" -> coordinate(2) to coordinate(5)
            else -> return null
        }
        val crop = page.cropBox
        if (!crop.width.isFinite() || !crop.height.isFinite() || crop.width <= 0f || crop.height <= 0f) return null
        val x = left?.let { ((it - crop.lowerLeftX) / crop.width).coerceIn(0f, 1f) }
        val y = top?.let { ((crop.upperRightY - it) / crop.height).coerceIn(0f, 1f) }
        if (x == null && y == null) return null
        fun flipped(value: Float?) = value?.let { 1f - it }
        return when (page.rotation) {
            90 -> NativeDocument.FixedContentsPosition(flipped(y), x)
            180 -> NativeDocument.FixedContentsPosition(flipped(x), flipped(y))
            270 -> NativeDocument.FixedContentsPosition(y, flipped(x))
            else -> NativeDocument.FixedContentsPosition(x, y)
        }
    }

    private fun labels(pdf: PDDocument, pageCount: Int): Map<Int, String> {
        // PDFBox expands every range into an array. Bound the page and range sizes before expansion.
        if (pageCount !in 1..20_000 || pdf.numberOfPages != pageCount) return emptyMap()
        val labels = pdf.documentCatalog.pageLabels ?: return emptyMap()
        if (labels.pageIndices.any { index ->
                val range = labels.getPageLabelRange(index)
                val maximumStart = if (range.style == "D") 1_000_000 else 10_000
                index !in 0 until pageCount || range.start !in 1..maximumStart ||
                    (range.prefix?.length ?: 0) > 256
            }) return emptyMap()
        val result = buildMap {
            labels.labelsByPageIndices.forEachIndexed { index, label ->
                if (!label.isNullOrBlank()) put(index, label)
            }
        }
        return result.takeIf { it.any { (page, label) -> label != (page + 1).toString() } }.orEmpty()
    }
}
