package com.matthewdailytools.seareader

import android.content.Context
import android.graphics.PointF
import android.graphics.Rect
import android.graphics.RectF
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.view.ActionMode
import android.view.Menu
import android.view.MenuItem
import android.view.View
import android.webkit.WebView
import android.widget.Toast
import org.json.JSONArray
import org.json.JSONObject

internal class FixedPublicationWebView(
    context: Context,
    private val sheet: EpubFixedSheet,
    private val page: Int,
    pageUrl: String,
) : WebView(context) {
    private val pageAddress = Uri.parse(pageUrl)
    var onAddSelectionNote: ((PdfHighlight) -> Unit)? = null
    private var selectionMode: ActionMode? = null
    val selectionActive: Boolean get() = selectionMode != null

    fun finishSelection() = selectionMode?.finish()

    private fun showingPage(): Boolean = isAttachedToWindow && isShown && url?.let {
        Uri.parse(it).buildUpon().fragment(null).build() == pageAddress
    } == true

    override fun onDetachedFromWindow() {
        finishSelection()
        super.onDetachedFromWindow()
        Handler(Looper.getMainLooper()).post { if (!isAttachedToWindow) destroy() }
    }

    override fun startActionMode(callback: ActionMode.Callback, type: Int): ActionMode? {
        val addNote = onAddSelectionNote
        if (type != ActionMode.TYPE_FLOATING || addNote == null || !showingPage()) return super.startActionMode(callback, type)
        val wrapper = object : ActionMode.Callback2() {
            override fun onCreateActionMode(mode: ActionMode, menu: Menu): Boolean {
                if (!callback.onCreateActionMode(mode, menu)) return false
                menu.add(Menu.NONE, ADD_NOTE, Menu.NONE, R.string.annotation_add_selection_note)
                selectionMode = mode
                return true
            }

            override fun onPrepareActionMode(mode: ActionMode, menu: Menu): Boolean = callback.onPrepareActionMode(mode, menu)

            override fun onActionItemClicked(mode: ActionMode, item: MenuItem): Boolean {
                if (item.itemId != ADD_NOTE) return callback.onActionItemClicked(mode, item)
                evaluateJavascript(selectionScript) { result ->
                    if (!showingPage() || !hasWindowFocus() || selectionMode !== mode || onAddSelectionNote !== addNote) {
                        return@evaluateJavascript
                    }
                    val mark = runCatching { selectionMark(JSONObject(result)) }.getOrNull()
                    if (mark == null) {
                        Toast.makeText(context, R.string.annotation_selection_without_geometry, Toast.LENGTH_SHORT).show()
                    } else {
                        mode.finish()
                        addNote(mark)
                    }
                }
                return true
            }

            override fun onDestroyActionMode(mode: ActionMode) {
                if (selectionMode === mode) selectionMode = null
                callback.onDestroyActionMode(mode)
            }

            override fun onGetContentRect(mode: ActionMode, view: View, outRect: Rect) {
                if (callback is ActionMode.Callback2) callback.onGetContentRect(mode, view, outRect)
                else super.onGetContentRect(mode, view, outRect)
            }
        }
        return super.startActionMode(wrapper, type)
    }

    fun afterUnlinkedTap(point: PointF, action: () -> Unit) {
        if (!showingPage() || !hasWindowFocus() || selectionActive) return
        evaluateJavascript("""
            (() => {
                const selection = window.getSelection();
                if (!selection || !selection.isCollapsed) return false;
                $visualViewportScript
                const x = viewport.offsetLeft + ${point.x} * viewport.width;
                const y = viewport.offsetTop + ${point.y} * viewport.height;
                let element = document.elementFromPoint(x, y);
                if (!element) return false;
                for (; element; element = element.parentElement) {
                    if (element.localName.toLowerCase() === 'a' &&
                        (element.hasAttribute('href') || element.hasAttributeNS('http://www.w3.org/1999/xlink', 'href'))) {
                        return false;
                    }
                }
                return true;
            })()
        """.trimIndent()) { result ->
            if (result == "true" && showingPage() && hasWindowFocus() && !selectionActive) action()
        }
    }

    private fun selectionMark(selection: JSONObject): PdfHighlight? {
        val quote = selection.getString("quote").trim()
        if (quote.isEmpty()) return null
        val rectangles = selection.getJSONArray("rectangles")
        if (rectangles.length() !in 1..ReadingExchange.FIXED_PAGE_RECT_LIMIT) return null
        val bounds = List(rectangles.length()) { index ->
            val values = rectangles.getJSONArray(index)
            val left = values.pageCoordinate(0)
            val top = values.pageCoordinate(1)
            val width = values.pageCoordinate(2)
            val height = values.pageCoordinate(3)
            RectF(left.toFloat(), top.toFloat(), (left + width).coerceAtMost(1.0).toFloat(),
                (top + height).coerceAtMost(1.0).toFloat())
        }
        if (bounds.any(RectF::isEmpty)) return null
        return PdfHighlight(page, quote, bounds.distinct(), noteOnly = true)
    }

    private fun JSONArray.pageCoordinate(index: Int): Double {
        val coordinate = getDouble(index)
        require(coordinate in 0.0..1.0)
        return ReadingExchange.windowsPageCoordinate(coordinate)
    }

    private val selectionScript = """
        (() => {
            const selection = window.getSelection();
            if (!selection || selection.isCollapsed || selection.rangeCount !== 1) return null;
            const quote = selection.toString().trim();
            if (!quote || quote.length > 65536) return null;
            $visualViewportScript
            if (!viewport.width || !viewport.height || Math.abs(viewport.offsetLeft) > 1 ||
                Math.abs(viewport.offsetTop) > 1) return null;
            const scrollX = window.scrollX, scrollY = window.scrollY;
            const root = document.documentElement;
            const svg = root.namespaceURI === 'http://www.w3.org/2000/svg';
            const close = (actual, expected) => Math.abs(actual - expected) <= Math.max(2, expected * .005);
            let width = ${sheet.width}, height = ${sheet.height};
            if (svg) {
                const box = root.getBoundingClientRect();
                const viewBox = root.viewBox && root.viewBox.baseVal;
                if (!close(box.left + scrollX, 0) || !close(box.top + scrollY, 0) || !close(box.width, viewport.width) ||
                    !close(box.height, viewport.height) || !close(box.width / box.height * height, width) ||
                    (viewBox && viewBox.width > 0 && viewBox.height > 0 && !close(viewBox.width / viewBox.height * height, width))) return null;
                width = box.width;
                height = box.height;
            } else if (!close(viewport.width, width) || !close(viewport.height, height)) {
                return null;
            }
            const range = selection.getRangeAt(0);
            const ancestor = range.commonAncestorContainer;
            const walker = document.createTreeWalker(ancestor, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_CDATA_SECTION);
            const textRange = document.createRange();
            const rectangles = [];
            let node = ancestor.nodeType === Node.TEXT_NODE || ancestor.nodeType === Node.CDATA_SECTION_NODE ?
                ancestor : walker.nextNode();
            for (let inspected = 0; node; node = walker.nextNode()) {
                if (++inspected > 8192) return null;
                if (!range.intersectsNode(node)) continue;
                const start = node === range.startContainer ? range.startOffset : 0;
                const end = node === range.endContainer ? range.endOffset : node.length;
                if (end <= start) continue;
                textRange.setStart(node, start);
                textRange.setEnd(node, end);
                for (const rect of textRange.getClientRects()) {
                    if (rect.width <= 0 || rect.height <= 0) continue;
                    const left = Math.max(0, rect.left + scrollX);
                    const right = Math.min(width, rect.right + scrollX);
                    const top = Math.max(0, rect.top + scrollY);
                    const bottom = Math.min(height, rect.bottom + scrollY);
                    if (right <= left || bottom <= top) return null;
                    rectangles.push([left / width, top / height, (right - left) / width, (bottom - top) / height]);
                    if (rectangles.length > ${ReadingExchange.FIXED_PAGE_RECT_LIMIT}) return null;
                }
            }
            return rectangles.length ? { quote, rectangles } : null;
        })()
    """.trimIndent()

    private companion object {
        const val ADD_NOTE = 0x00ABC128
        const val visualViewportScript = """
            const viewport = window.visualViewport ||
                { offsetLeft: 0, offsetTop: 0, width: window.innerWidth, height: window.innerHeight };
        """
    }
}
