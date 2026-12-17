package com.matthewdailytools.seareader

import java.io.File

// PDF cursors count occurrences within a page. Reflowable books use source offsets.
internal sealed interface ReaderFindCursor

internal sealed interface ReaderFindHit {
    val page: Int
    val excerpt: String
    val fromOcr: Boolean
    val canStep: Boolean
}

internal class ReaderFindMatches(val hits: List<ReaderFindHit>, val next: ReaderFindCursor?)

internal data class ReaderFindOccurrence(val query: Long, val cursor: ReaderFindCursor, val index: Int)

internal class ReaderFindPage(val cursor: ReaderFindCursor, val displayed: Int = 0, val previous: ReaderFindPage? = null)

internal class ReaderFindResults(
    val term: String, val rows: () -> List<Pair<String, String>>,
    val more: (() -> Unit)?, val previous: (() -> Unit)?, val select: (Int) -> Unit
) {
    var selected = -1
    var firstVisible = 0
    var top = 0
}

internal class ReaderFindBatch(val page: ReaderFindPage, val matches: ReaderFindMatches, val results: ReaderFindResults) {
    val next = matches.next?.let { ReaderFindPage(it, page.displayed + matches.hits.size, page) }
}

// Keep data only while Android replaces the Activity. Results callbacks capture the old
// Activity and document handles belong to the old reader, so rebuild them on restore.
internal class RetainedReaderFind(
    val book: String?, val preview: Long?, val format: String, val encoding: String?,
    val draft: String, val query: Query?
) {
    class Query(
        val id: Long, val term: String, val recognized: Map<Int, String>, val fixed: Boolean,
        val pages: Int, val occurrence: ReaderFindOccurrence?, val hit: AndroidPdfSearch.Hit?,
        val textMatch: List<TextHighlight>, val history: ReaderJumpHistory, val batches: List<Batch>
    )
    class Batch(val page: ReaderFindPage, val matches: ReaderFindMatches, val selected: Int,
                val firstVisible: Int, val top: Int, val current: Boolean)
}

internal sealed interface ReaderFindStep {
    data class Open(val batch: ReaderFindBatch, val index: Int) : ReaderFindStep
    data class Load(val page: ReaderFindPage) : ReaderFindStep
}

internal class ReaderFindQuery(
    val id: Long, val term: String, val recognized: Map<Int, String>, val fixed: Boolean,
    private val pdf: File?
) {
    val first = ReaderFindPage(if (pdf == null) ReaderOcr.SearchCursor(0, 0) else AndroidPdfSearch.Cursor())
    val batches = mutableMapOf<ReaderFindCursor, ReaderFindBatch>()
    val failureTitle = if (pdf == null) R.string.book_search_failed else R.string.pdf_search_failed

    // Only search runs on a worker. The batches and their list positions belong to the UI thread.
    fun search(document: NativeDocument, cursor: ReaderFindCursor, cache: File): ReaderFindMatches {
        val start = when (cursor) {
            is ReaderOcr.SearchCursor -> cursor
            is AndroidPdfSearch.Cursor -> {
                AndroidPdfSearch.find(checkNotNull(pdf), term, recognized, cache, cursor)?.let {
                    return ReaderFindMatches(it.hits, it.next)
                }
                // Fall back to the saved OCR on the first request only. Never restart a partial search.
                if (cursor != first.cursor) throw DocumentReadFailure(R.string.pdf_search_failed)
                ReaderOcr.SearchCursor(0, 0)
            }
        }
        val text = ReaderOcr.searchBatch(document, recognized, term, start, fixed)
        val hits = if (pdf == null) text.hits else text.hits.map { hit ->
            if (hit.fromOcr) AndroidPdfSearch.Hit(hit.page, emptyList(), hit.excerpt, 1, fromOcr = true) else hit
        }
        return ReaderFindMatches(hits, text.next)
    }

    fun adjacent(occurrence: ReaderFindOccurrence, direction: Int): ReaderFindStep? {
        var batch = batches[occurrence.cursor] ?: return null
        var index = occurrence.index + direction
        while (true) {
            val hits = batch.matches.hits
            val indices = if (direction > 0) index until hits.size else index downTo 0
            val target = indices.firstOrNull { hits[it].canStep }
            if (target != null) return ReaderFindStep.Open(batch, target)
            val next = (if (direction > 0) batch.next else batch.page.previous) ?: return null
            batch = batches[next.cursor] ?: return ReaderFindStep.Load(next)
            index = if (direction > 0) 0 else batch.matches.hits.lastIndex
        }
    }
}
