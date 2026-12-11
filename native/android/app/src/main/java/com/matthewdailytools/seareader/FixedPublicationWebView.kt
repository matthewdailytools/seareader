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

internal enum class FixedSvgDecorationEdge { BOTTOM, LEFT, RIGHT }

internal data class FixedSvgTextBox(val bounds: RectF, val edge: FixedSvgDecorationEdge)

internal class FixedPublicationWebView(
    context: Context,
    private val sheet: EpubFixedSheet,
    private val page: Int,
    pageUrl: String,
) : WebView(context) {
    private val pageAddress = Uri.parse(pageUrl)
    var onAddSelectionNote: ((PdfHighlight) -> Unit)? = null
    var onHighlightSelection: ((PdfHighlight) -> Unit)? = null
    var onCopyWithSource: ((String) -> Unit)? = null
    var onFindSelection: ((String) -> Unit)? = null
    var onTranslateSelection: ((String) -> Unit)? = null
    private var selectionMode: ActionMode? = null
    val selectionActive: Boolean get() = selectionMode != null

    fun finishSelection() = selectionMode?.finish()

    private fun attachedToPublicationPage(): Boolean = isAttachedToWindow && url?.let {
        Uri.parse(it).buildUpon().fragment(null).build() == pageAddress
    } == true

    private fun showingPage(): Boolean = isShown && attachedToPublicationPage()

    fun readFragmentPosition(fragment: String, accept: (PointF?) -> Unit) {
        if (!showingPage() || !settings.javaScriptEnabled) {
            accept(null)
            return
        }
        evaluateJavascript("""
            (() => {
                $fixedPageCoordinates
                const fragment = ${JSONObject.quote(fragment)};
                const xml = 'http://www.w3.org/XML/1998/namespace';
                let target = document.getElementById(fragment);
                if (!target) {
                    for (const candidate of document.querySelectorAll('[*|id]')) {
                        if (candidate.getAttributeNS(xml, 'id') === fragment) { target = candidate; break; }
                    }
                }
                if (!target || !target.getClientRects().length) return null;
                const box = target.getBoundingClientRect();
                const left = Math.max(0, box.left + scrollX), right = Math.min(width, box.right + scrollX);
                const top = Math.max(0, box.top + scrollY), bottom = Math.min(height, box.bottom + scrollY);
                if (left > right || top > bottom) return null;
                return [(left + right) / (2 * width), (top + bottom) / (2 * height)];
            })()
        """.trimIndent()) { result ->
            val center = if (showingPage()) runCatching {
                val position = JSONArray(result)
                require(position.length() == 2)
                val x = position.getDouble(0)
                val y = position.getDouble(1)
                require(x in 0.0..1.0 && y in 0.0..1.0)
                PointF(x.toFloat(), y.toFloat())
            }.getOrNull() else null
            accept(center)
        }
    }

    // A null response means the renderer has not supplied validated geometry.
    fun readSearchMatch(match: TextHighlight, accept: (List<RectF>?) -> Unit) {
        val source = sheet.searchText?.takeIf(match::matches)
        if (source == null || match.page != page || !settings.javaScriptEnabled) {
            accept(emptyList())
            return
        }
        if (!showingPage()) {
            accept(null)
            return
        }
        evaluateJavascript("""
            (() => {
                $fixedPageCoordinates
                ${FixedEpubSearchText.geometryScript(match.start, match.end, source.length, source.hashCode())}
            })()
        """.trimIndent()) { result ->
            val bounds = if (showingPage()) runCatching {
                val rows = JSONArray(result)
                require(rows.length() <= ReadingExchange.FIXED_PAGE_RECT_LIMIT)
                List(rows.length()) { index ->
                    val row = rows.getJSONArray(index)
                    val rect = RectF(row.getDouble(0).toFloat(), row.getDouble(1).toFloat(),
                        row.getDouble(2).toFloat(), row.getDouble(3).toFloat())
                    require(!rect.isEmpty && rect.left in 0f..1f && rect.top in 0f..1f &&
                        rect.right in 0f..1f && rect.bottom in 0f..1f)
                    rect
                }
            }.getOrNull() else null
            accept(bounds)
        }
    }

    fun readSvgDecorationLayout(accept: (List<FixedSvgTextBox>) -> Unit) {
        if (!attachedToPublicationPage() || !settings.javaScriptEnabled) {
            accept(emptyList())
            return
        }
        evaluateJavascript(svgDecorationScript) { result ->
            if (!attachedToPublicationPage()) return@evaluateJavascript
            val layout = runCatching {
                val rows = JSONArray(result)
                require(rows.length() <= SVG_RECT_LIMIT)
                List(rows.length()) { index ->
                    val row = rows.getJSONArray(index)
                    val bounds = RectF(row.getDouble(0).toFloat(), row.getDouble(1).toFloat(),
                        row.getDouble(2).toFloat(), row.getDouble(3).toFloat())
                    require(!bounds.isEmpty && bounds.left in 0f..1f && bounds.top in 0f..1f &&
                        bounds.right in 0f..1f && bounds.bottom in 0f..1f)
                    val edge = when (row.getInt(4)) {
                        1 -> FixedSvgDecorationEdge.LEFT
                        2 -> FixedSvgDecorationEdge.RIGHT
                        else -> FixedSvgDecorationEdge.BOTTOM
                    }
                    FixedSvgTextBox(bounds, edge)
                }
            }.getOrElse { emptyList() }
            accept(layout)
        }
    }

    override fun onDetachedFromWindow() {
        finishSelection()
        super.onDetachedFromWindow()
        Handler(Looper.getMainLooper()).post { if (!isAttachedToWindow) destroy() }
    }

    override fun startActionMode(callback: ActionMode.Callback, type: Int): ActionMode? {
        val addNote = onAddSelectionNote
        val highlight = onHighlightSelection
        val copyWithSource = onCopyWithSource
        val findSelection = onFindSelection
        val translateSelection = onTranslateSelection
        if (type != ActionMode.TYPE_FLOATING || !showingPage() ||
            (addNote == null && highlight == null && copyWithSource == null && findSelection == null && translateSelection == null)) {
            return super.startActionMode(callback, type)
        }
        val wrapper = object : ActionMode.Callback2() {
            override fun onCreateActionMode(mode: ActionMode, menu: Menu): Boolean {
                if (!callback.onCreateActionMode(mode, menu)) return false
                if (addNote != null) menu.add(Menu.NONE, ADD_NOTE, Menu.NONE, R.string.annotation_add_selection_note)
                if (highlight != null) menu.add(Menu.NONE, HIGHLIGHT, Menu.NONE, R.string.highlight_selection)
                if (copyWithSource != null) menu.add(Menu.NONE, COPY_WITH_SOURCE, Menu.NONE, R.string.copy_selection_with_source)
                if (findSelection != null) menu.add(Menu.NONE, FIND_SELECTION, Menu.NONE, R.string.find_in_book)
                if (translateSelection != null) menu.add(Menu.NONE, TRANSLATE_SELECTION, Menu.NONE, R.string.translate)
                selectionMode = mode
                return true
            }

            override fun onPrepareActionMode(mode: ActionMode, menu: Menu): Boolean = callback.onPrepareActionMode(mode, menu)

            override fun onActionItemClicked(mode: ActionMode, item: MenuItem): Boolean {
                when (item.itemId) {
                    ADD_NOTE, HIGHLIGHT -> evaluateSelection(mode, selectionScript) { result ->
                        val action = if (item.itemId == ADD_NOTE) addNote else highlight
                        val currentAction = if (item.itemId == ADD_NOTE) onAddSelectionNote else onHighlightSelection
                        if (action == null || currentAction !== action) return@evaluateSelection
                        val mark = result?.let { runCatching { selectionMark(it) }.getOrNull() }
                        if (mark == null) {
                            Toast.makeText(context, R.string.annotation_selection_without_geometry, Toast.LENGTH_SHORT).show()
                        } else {
                            mode.finish()
                            action(mark)
                        }
                    }
                    COPY_WITH_SOURCE, FIND_SELECTION, TRANSLATE_SELECTION -> evaluateSelection(mode, quoteScript) { result ->
                        val (action, currentAction) = when (item.itemId) {
                            COPY_WITH_SOURCE -> copyWithSource to onCopyWithSource
                            FIND_SELECTION -> findSelection to onFindSelection
                            else -> translateSelection to onTranslateSelection
                        }
                        if (action == null || currentAction !== action) return@evaluateSelection
                        val quote = result?.optString("quote")?.takeUnless(String::isBlank) ?: return@evaluateSelection
                        mode.finish()
                        action(quote)
                    }
                    else -> return callback.onActionItemClicked(mode, item)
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

    private fun evaluateSelection(mode: ActionMode, script: String, accept: (JSONObject?) -> Unit) {
        evaluateJavascript(script) { result ->
            if (showingPage() && hasWindowFocus() && selectionMode === mode) {
                accept(runCatching { JSONObject(result) }.getOrNull())
            }
        }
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

    private val fixedPageCoordinates = """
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
    """.trimIndent()

    // The saved rectangles are portable page geometry. This bounded query resolves only which
    // edge of the rendered standalone SVG text to decorate on this WebView.
    private val svgDecorationScript = """
        (() => {
            $fixedPageCoordinates
            if (!svg) return null;
            const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_CDATA_SECTION);
            const range = document.createRange();
            const layout = [];
            let inspected = 0, textLength = 0;
            for (let node = walker.nextNode(); node; node = walker.nextNode()) {
                if (++inspected > 4096) return null;
                const parent = node.parentElement;
                if (!parent || parent.namespaceURI !== root.namespaceURI ||
                    !/^(text|tspan|textPath)$/.test(parent.localName) || !node.textContent.trim()) continue;
                textLength += node.length;
                if (textLength > 131072) return null;
                const style = getComputedStyle(parent);
                if (style.visibility !== 'visible') continue;
                let edge = 0;
                if (/^vertical-(rl|lr)$/.test(style.writingMode) && !parent.closest('textPath')) {
                    const transform = parent.getScreenCTM();
                    // An axis-aligned page rectangle cannot identify a slanted or reversed glyph edge.
                    if (transform && transform.a > 0 && transform.d > 0 &&
                        Math.abs(transform.b) < .001 && Math.abs(transform.c) < .001) {
                        const position = style.getPropertyValue('text-underline-position').split(' ');
                        if (position.indexOf('left') >= 0) edge = 1;
                        else if (position.indexOf('right') >= 0 || parent.matches(':lang(ja), :lang(ko)')) edge = 2;
                        else edge = 1;
                    }
                }
                range.selectNodeContents(node);
                for (const rect of range.getClientRects()) {
                    const left = Math.max(0, rect.left + scrollX);
                    const top = Math.max(0, rect.top + scrollY);
                    const right = Math.min(width, rect.right + scrollX);
                    const bottom = Math.min(height, rect.bottom + scrollY);
                    if (!(right > left && bottom > top)) continue;
                    layout.push([left / width, top / height, right / width, bottom / height, edge]);
                    if (layout.length > $SVG_RECT_LIMIT) return null;
                }
            }
            return layout;
        })()
    """.trimIndent()

    private val selectionQuote = """
            const selection = window.getSelection();
            if (!selection || selection.isCollapsed || selection.rangeCount !== 1) return null;
            const quote = selection.toString().trim();
            if (!quote || quote.length > 65536) return null;
    """.trimIndent()

    private val quoteScript = """(() => { $selectionQuote return { quote }; })()"""

    private val selectionScript = """
        (() => {
            $selectionQuote
            $fixedPageCoordinates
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
        const val HIGHLIGHT = 0x00ABC124
        const val TRANSLATE_SELECTION = 0x00ABC125
        const val ADD_NOTE = 0x00ABC128
        const val FIND_SELECTION = 0x00ABC129
        const val COPY_WITH_SOURCE = 0x00ABC12A
        const val SVG_RECT_LIMIT = 2048
        const val visualViewportScript = """
            const viewport = window.visualViewport ||
                { offsetLeft: 0, offsetTop: 0, width: window.innerWidth, height: window.innerHeight };
        """
    }
}
