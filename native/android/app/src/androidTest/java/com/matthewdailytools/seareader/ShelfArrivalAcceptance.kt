package com.matthewdailytools.seareader

import android.app.Instrumentation
import android.content.Intent
import android.graphics.Rect
import android.os.SystemClock
import android.view.View
import android.view.ViewGroup
import android.widget.TextView
import java.time.Instant

private const val DAY = 86_400_000L
private val titles = listOf("Orchard", "Harbor", "Signal", "Tide")

private fun seedArrivals(library: Library) {
    check(library.books().isEmpty()) { "Arrival test requires a new emulator" }
    val books = titles.map { library.importBook("$it.txt", "A passage from $it.".byteInputStream()) }
    library.saveManualOrder("all", listOf(books[1].id, books[0].id))
    val now = System.currentTimeMillis()
    // Cold starts on a busy emulator can take longer than the foreground test window.
    val imported = listOf(now - 6 * DAY, now - 5 * DAY, now - 3 * DAY, now - DAY + 30 * 60_000)
    books.forEachIndexed { i, book ->
        // Signal was opened last. Hide its separate Continue card to check only the home grid.
        library.writableDatabase.execSQL(
            "UPDATE books SET imported=?, opened=?, continue_hidden=1 WHERE id=?",
            arrayOf(imported[i], if (i == 2) now else 0L, book.id)
        )
    }
}

private fun checkOrders(library: Library): Long {
    val books = library.books()
    val (a, b, c, d) = titles.map { title -> books.single { it.title == title } }
    check(books.map { it.id } == listOf(c.id, d.id, b.id, a.id))
    check(library.manuallyOrdered(books.reversed(), "all") == listOf(b, a, c, d))
    check(library.manuallyOrdered(listOf(d, c, a), "all") == listOf(a, c, d))
    check(library.manuallyOrdered(listOf(c, d.copy(opened = c.opened + 1)), "all").first() == c)
    val tied = listOf(c, d.copy(imported = c.imported)).sortedBy { it.id }
    check(library.manuallyOrdered(tied.reversed(), "all") == tied)
    val duplicate = library.importBook("renamed.txt", "A passage from Tide.".byteInputStream())
    check(duplicate.id == d.id && duplicate.imported == d.imported)

    val midnight = Instant.parse("2026-12-15T00:00:00Z").toEpochMilli()
    val old = a.copy(imported = midnight - 2 * DAY)
    val earlier = c.copy(imported = midnight - 1_000L)
    val later = d.copy(imported = midnight - 1L)
    val recent = listOf(old, earlier, later)
    for (t in listOf(midnight - 1, midnight, earlier.imported + DAY - 1)) {
        check(ShelfArrivals.home(recent, t) == listOf(later, earlier, old))
        check(ShelfArrivals.nextChange(recent, t) == earlier.imported + DAY)
    }
    check(ShelfArrivals.home(recent, earlier.imported + DAY) == listOf(later, old, earlier))
    check(ShelfArrivals.home(recent, later.imported + DAY) == recent)
    return d.imported + DAY
}

private data class HomeCard(val title: String, val left: Int, val badge: Boolean, val announced: Boolean)

private fun homeCards(root: View, label: String): List<HomeCard> {
    val cards = mutableListOf<HomeCard>()
    fun visit(view: View) {
        if (!view.isShown) return
        val description = view.contentDescription?.toString().orEmpty()
        val title = titles.takeLast(2).firstOrNull { description.startsWith(it) }
        if (title != null && view.isClickable) {
            val bounds = Rect()
            if (view.getGlobalVisibleRect(bounds)) {
                val matches = arrayListOf<View>()
                view.findViewsWithText(matches, label, View.FIND_VIEWS_WITH_TEXT)
                val badge = matches.any { it is TextView && it.text == label && it.isShown && it.getGlobalVisibleRect(Rect()) }
                cards += HomeCard(title, bounds.left, badge, description.contains(label))
            }
        } else if (view is ViewGroup) {
            for (i in 0 until view.childCount) visit(view.getChildAt(i))
        }
    }
    visit(root)
    return cards.sortedBy { it.left }
}

internal fun Instrumentation.verifyShelfArrivalScreen(phase: String): String {
    var expiry = Library(targetContext).use { library ->
        if (phase == "shelf-arrival-seed") seedArrivals(library)
        checkOrders(library)
    }
    fun launch() = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    var activity = launch()
    try {
        val label = activity.getString(R.string.added_today)
        fun expect(fresh: Boolean) {
            val order = if (fresh) listOf("Tide", "Signal") else listOf("Signal", "Tide")
            val until = SystemClock.elapsedRealtime() + 12_000
            var seen = emptyList<HomeCard>()
            do {
                runOnMainSync { seen = homeCards(activity.window.decorView, label) }
                if (seen.map { it.title } == order && seen.all {
                        val expected = fresh && it.title == "Tide"
                        it.badge == expected && it.announced == expected
                    }) {
                    check((System.currentTimeMillis() < expiry) == fresh)
                    return
                }
                SystemClock.sleep(150)
            } while (SystemClock.elapsedRealtime() < until)
            error("Expected $order, fresh=$fresh. Saw $seen, time left ${expiry - System.currentTimeMillis()} ms")
        }
        expect(phase != "shelf-arrival-reopen")
        if (phase == "shelf-arrival-expire") {
            // After the cold check, move only the fixture's first-import time while the screen is closed.
            runOnMainSync { activity.finish() }
            waitForIdleSync()
            expiry = Library(targetContext).use { library ->
                val book = library.books().single { it.title == "Tide" }
                val deadline = System.currentTimeMillis() + 35_000
                library.writableDatabase.execSQL("UPDATE books SET imported=? WHERE id=?",
                    arrayOf(deadline - DAY, book.id))
                deadline
            }
            activity = launch()
            expect(true)
            SystemClock.sleep((expiry - System.currentTimeMillis() - 3_000).coerceAtLeast(0))
            expect(true)
            SystemClock.sleep((expiry - System.currentTimeMillis()).coerceAtLeast(0))
            expect(false)
        }
        return "PASS: $phase, manual order, reimport, midnight, visible badge, accessibility and grid order, expiry=$expiry"
    } finally {
        runOnMainSync { activity.finish() }
    }
}
