package com.matthewdailytools.seareader

import com.tom_roush.pdfbox.cos.COSDictionary
import com.tom_roush.pdfbox.io.MemoryUsageSetting
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.encryption.InvalidPasswordException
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
                val destination = try { item.findDestinationPage(pdf) } catch (_: IOException) { null }
                val index = destination?.let { pages[it.cosObject] } ?: continue
                add(NativeDocument.ContentsEntry(index, title.take(512), depth))
            }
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
