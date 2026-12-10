package com.matthewdailytools.seareader

import android.annotation.TargetApi
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityNodeProvider
import android.webkit.WebView

internal object VerticalReadingAccessibility {
    data class Anchor(val book: String, val viewport: Int, val offset: Int, val text: String) {
        fun save() = Bundle().apply {
            putString("book", book)
            putInt("viewport", viewport)
            putInt("offset", offset)
            putString("text", text)
        }

        companion object {
            fun restore(state: Bundle): Anchor? {
                val book = state.getString("book") ?: return null
                val text = state.getString("text") ?: return null
                return Anchor(book, state.getInt("viewport"), state.getInt("offset"), text)
            }
        }
    }

    enum class Result { PENDING, EMPTY_TREE, FINISHED }

    fun capture(
        panes: List<Pair<WebView, IntRange>>, source: EpubScreenSource, book: String, viewport: Int
    ): Anchor? {
        for ((view, range) in panes) {
            val quote = query(view) { root ->
                val focused = root.findFocus(AccessibilityNodeInfo.FOCUS_ACCESSIBILITY)
                focused?.takeIf { it.isVisibleToUser && it.className == "android.widget.TextView" }?.text
                    ?.lineSequence()?.map { it.trim().take(100) }?.firstOrNull { it.length >= 2 }
            } ?: continue
            val text = source.slice(range.first, range.last + 1)
            val start = text.indexOf(quote)
            if (start >= 0 && text.indexOf(quote, start + 1) == -1) {
                return Anchor(book, viewport, range.first + start, quote)
            }
        }
        return null
    }

    @TargetApi(34)
    fun restore(anchor: Anchor, body: View, back: View, pane: WebView): Result {
        if (Build.VERSION.SDK_INT < 34) return Result.FINISHED
        // TalkBack can give the new window's first control provisional focus during recreation.
        // Leave any other focused element in place.
        val current = query(body) { it.findFocus(AccessibilityNodeInfo.FOCUS_ACCESSIBILITY) }
        if (current != null && !back.isAccessibilityFocused) return Result.FINISHED
        return query(pane) { root ->
            var hasText = false
            val nodes = mutableListOf<AccessibilityNodeInfo>()
            hasVisibleText(root) { node ->
                hasText = true
                if (node.text?.contains(anchor.text) == true) nodes.add(node)
                nodes.size > 1
            }
            if (!hasText) return@query Result.EMPTY_TREE
            val target = nodes.singleOrNull() ?: return@query Result.PENDING
            if (target.isAccessibilityFocused ||
                target.performAction(AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS)) Result.FINISHED
            else Result.PENDING
        } ?: Result.PENDING
    }

    @TargetApi(34)
    fun hasEmptyUnfocusedTree(pane: WebView): Boolean? {
        if (Build.VERSION.SDK_INT < 34) return null
        return query(pane) { root ->
            root.findFocus(AccessibilityNodeInfo.FOCUS_ACCESSIBILITY) == null &&
                !hasVisibleText(root) { true }
        }
    }

    @TargetApi(34)
    private fun hasVisibleText(node: AccessibilityNodeInfo?, match: (AccessibilityNodeInfo) -> Boolean): Boolean {
        if (node == null || !node.isVisibleToUser) return false
        if (node.childCount == 0 && node.className == "android.widget.TextView" && !node.text.isNullOrBlank()) {
            return match(node)
        }
        return (0 until node.childCount).any { hasVisibleText(node.getChild(it, 0), match) }
    }

    private inline fun <T> query(view: View, action: (AccessibilityNodeInfo) -> T): T? {
        if (Build.VERSION.SDK_INT < 34 || !view.isAttachedToWindow || !view.isShown) return null
        val node = if (view is WebView) {
            view.accessibilityNodeProvider?.createAccessibilityNodeInfo(AccessibilityNodeProvider.HOST_VIEW_ID)
        } else {
            view.createAccessibilityNodeInfo()
        } ?: return null
        node.setQueryFromAppProcessEnabled(view, true)
        try {
            return action(node)
        } finally {
            node.setQueryFromAppProcessEnabled(view, false)
        }
    }
}
