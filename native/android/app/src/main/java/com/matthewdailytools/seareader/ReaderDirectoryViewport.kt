package com.matthewdailytools.seareader

import android.widget.AbsListView
import android.widget.ListView
import kotlin.math.abs

/** A browse position belongs to one chapter in one open reader, independent of the reading anchor. */
internal class ReaderDirectoryViewport(val chapter: Int, var center: Int = -1) {
    fun bind(list: ListView) {
        if (list.tag === this) return
        list.tag = this
        if (chapter >= 0) list.setItemChecked(chapter, true) else list.clearChoices()
        val target = center.takeIf { it in 0 until list.count } ?: chapter
        if (target >= 0) {
            list.setSelection(target)
            list.post {
                if (list.tag !== this || !list.isAttachedToWindow) return@post
                val row = list.getChildAt(0) ?: return@post
                val space = list.height - list.paddingTop - list.paddingBottom - row.height
                list.setSelectionFromTop(target, maxOf(0, space / 2))
            }
        }
        // Initial layout and automatic centering must not become a manual browse on a narrower screen.
        list.setOnScrollListener(object : AbsListView.OnScrollListener {
            private var browsing = false

            override fun onScrollStateChanged(view: AbsListView, state: Int) {
                if (browsing) remember(view)
                browsing = state != AbsListView.OnScrollListener.SCROLL_STATE_IDLE
            }

            override fun onScroll(view: AbsListView, first: Int, visible: Int, total: Int) {
                if (browsing) remember(view)
            }

            private fun remember(view: AbsListView) {
                val middle = (0 until view.childCount).minByOrNull {
                    val row = view.getChildAt(it)
                    abs(row.top + row.bottom - view.height)
                } ?: return
                center = view.firstVisiblePosition + middle
            }
        })
    }
}
