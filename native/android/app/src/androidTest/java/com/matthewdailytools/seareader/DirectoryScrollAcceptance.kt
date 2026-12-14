package com.matthewdailytools.seareader

import android.app.Activity
import android.app.Instrumentation
import android.content.Context
import android.content.Intent
import android.graphics.Rect
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.view.accessibility.AccessibilityNodeInfo
import kotlin.math.abs

private fun AccessibilityNodeInfo.bounds() = Rect().also(::getBoundsInScreen)

private data class DirectoryRows(val list: AccessibilityNodeInfo, val visible: Map<Int, AccessibilityNodeInfo>) {
    val middle: Int get() {
        val center = list.bounds().centerY()
        return visible.minBy { abs(it.value.bounds().centerY() - center) }.key
    }
}

private fun Instrumentation.directoryRows(): DirectoryRows? {
    val rows = uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText("Harbor reference ")
        .orEmpty().filter { it.isVisibleToUser && it.text?.startsWith("Chapter ") == true &&
            it.parent?.className == android.widget.ListView::class.java.name }
    val list = rows.firstOrNull()?.parent ?: return null
    return DirectoryRows(list, rows.associateBy { it.text.toString().substringAfter("Chapter ").substringBefore(':').toInt() })
}

private fun Instrumentation.awaitDirectory(chapter: Int? = null, checked: Boolean = false): DirectoryRows {
    var diagnostic = ""
    repeat(100) {
        directoryRows()?.let { rows ->
            if (chapter == null) return rows
            val item = rows.visible[chapter]
            val selected = item?.let { it.isChecked || it.collectionItemInfo?.isSelected == true } == true
            if (item != null && (!checked || selected)) return rows
            diagnostic = "rows=${rows.visible.keys}, selected=$selected"
        }
        SystemClock.sleep(100)
    }
    error("Directory missing chapter $chapter (checked=$checked): $diagnostic")
}

private fun Instrumentation.scrollDirectoryTo(chapter: Int): DirectoryRows {
    repeat(16) {
        val rows = awaitDirectory()
        if (chapter in rows.visible) return rows
        val direction = if (chapter > rows.middle) AccessibilityNodeInfo.ACTION_SCROLL_FORWARD
            else AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD
        check(rows.list.performAction(direction)) { "Could not scroll from ${rows.visible.keys} to $chapter" }
        SystemClock.sleep(500)
        waitForIdleSync()
    }
    error("Unable to scroll to chapter $chapter")
}

internal fun Instrumentation.verifyDirectoryScroll(
    press: (Activity, Int) -> Unit,
    body: (Activity, String) -> Unit
): String {
    val source = context.assets.open("multilingual/directory-viewport.txt").bufferedReader().use { it.readText() }
    val library = Library(targetContext)
    val settings = targetContext.getSharedPreferences("reading", Context.MODE_PRIVATE)
    val resumeKey = ShelfDisplaySettings.RESUME_KEY
    val previous = settings.all[resumeKey] as? Boolean
    val books = mutableListOf<Book>()
    try {
        check(settings.edit().putBoolean(resumeKey, false).commit())
        val original = library.importBook("Directory Harbor.txt", source.byteInputStream()).also(books::add)
        val other = library.importBook("Another Harbor.txt",
            source.replace("Unique harbor marker", "Second harbor marker").byteInputStream()).also(books::add)
        var activity = startActivitySync(Intent(Intent.ACTION_MAIN, null, targetContext, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        fun width() = activity.resources.configuration.screenWidthDp
        fun docked() = contentsSidebarWidth(width()) > 0
        val tablet = docked()
        fun click(id: Int) = press(activity, id)
        fun openBook(book: Book) {
            repeat(120) {
                val card = uiAutomation.rootInActiveWindow?.findAccessibilityNodeInfosByText(book.title)
                    ?.firstOrNull { it.isVisibleToUser && it.isClickable && it.contentDescription?.startsWith(book.title) == true }
                if (card?.performAction(AccessibilityNodeInfo.ACTION_CLICK) == true) return
                SystemClock.sleep(100)
            }
            error("Missing shelf card ${book.title}")
        }
        fun openDirectory() {
            click(R.string.contents)
            awaitDirectory()
        }
        fun closeDirectory() {
            if (docked()) click(R.string.close_contents) else sendKeyDownUpSync(android.view.KeyEvent.KEYCODE_BACK)
            waitForIdleSync()
        }
        val anchor = source.indexOf("Chapter 32:")
        fun requireChapter(number: Int) {
            // In the wide two-page spread chapter 32's title ends page 22. Its first paragraph starts on 23.
            body(activity, "Chapter $number: Harbor reference $number")
            if (number == 1 || !tablet) body(activity, "Unique harbor marker $number.")
            val saved = library.books().single { it.id == original.id }
            val expected = if (number == 1) 0 else anchor
            check((saved.sourceOffset ?: 0) == expected) {
                "Expected chapter $number at $expected, got ${saved.page}:${saved.sourceOffset}"
            }
        }
        fun displaySize(value: String = "") = ParcelFileDescriptor.AutoCloseInputStream(
            uiAutomation.executeShellCommand("wm size $value")
        ).bufferedReader().use { it.readText() }
        fun resize(value: String) {
            val monitor = addMonitor(MainActivity::class.java.name, null, false)
            val originalActivity = activity
            try {
                displaySize(value)
                // Android can recreate twice while resizing and rotating. Wait for the final focused window.
                var stable = 0
                repeat(120) {
                    val next = monitor.waitForActivityWithTimeout(150)
                    if (next != null && activity !== next) {
                        activity = next
                        stable = 0
                    }
                    runOnMainSync {
                        stable = if (activity !== originalActivity && !activity.isDestroyed &&
                            activity.hasWindowFocus()) stable + 1 else 0
                    }
                    if (stable >= 4) return
                }
                error("No focused reader after resize to $value")
            } finally {
                removeMonitor(monitor)
            }
        }
        try {
            waitForIdleSync()
            click(R.string.library)
            openBook(original)
            requireChapter(1)
            click(R.string.reading_tools)
            openDirectory()
            awaitDirectory(1, checked = true)
            check(scrollDirectoryTo(32).visible.getValue(32).performAction(AccessibilityNodeInfo.ACTION_CLICK))
            if (tablet) {
                awaitDirectory(32, checked = true)
                closeDirectory()
            }
            requireChapter(32)
            openDirectory()
            awaitDirectory(32, checked = true)
            val browsed = scrollDirectoryTo(52).middle
            check(browsed > 32)
            closeDirectory()
            requireChapter(32)
            val widths = mutableListOf(width())
            if (tablet) {
                val restore = Regex("Override size: (\\d+x\\d+)").find(displaySize())?.groupValues?.get(1) ?: "reset"
                try {
                    resize("1080x1300")
                    widths.add(width())
                    check(!docked())
                    requireChapter(32)
                    openDirectory()
                    awaitDirectory(browsed)
                    closeDirectory()
                    requireChapter(32)
                } finally {
                    resize(restore)
                }
                widths.add(width())
                check(docked())
                requireChapter(32)
            }
            openDirectory()
            awaitDirectory(browsed)
            closeDirectory()
            requireChapter(32)
            click(R.string.return_to_origin)
            requireChapter(1)
            openDirectory()
            awaitDirectory(1, checked = true)
            scrollDirectoryTo(32)
            closeDirectory()
            requireChapter(1)
            click(R.string.back)
            click(R.string.back)
            openBook(other)
            body(activity, "Second harbor marker 1.")
            click(R.string.reading_tools)
            openDirectory()
            awaitDirectory(1, checked = true)
            closeDirectory()
            val layout = if (tablet) "docked-compact-docked" else "compact"
            return "DIRECTORY SCROLL PASS $layout selected=32 browsed=$browsed anchor=$anchor returned=1 other=1 widths=$widths"
        } finally {
            runOnMainSync { activity.finish() }
            waitForIdleSync()
        }
    } finally {
        val edit = settings.edit()
        if (previous == null) edit.remove(resumeKey) else edit.putBoolean(resumeKey, previous)
        check(edit.commit())
        for (book in books) {
            library.writableDatabase.delete("books", "id = ?", arrayOf(book.id))
            library.file(book).delete()
        }
        library.close()
    }
}
