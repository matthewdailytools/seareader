package com.matthewdailytools.seareader

import android.content.Context
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.PointF
import android.graphics.RectF
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.view.View
import android.view.ViewConfiguration
import android.webkit.WebView
import android.widget.FrameLayout
import androidx.core.view.ViewCompat
import kotlin.math.roundToInt

internal class FixedPublicationView(
    context: Context,
    private val web: FixedPublicationWebView,
    initialZoom: Float,
    private val scrollBook: ((Int) -> Unit)? = null,
    private val onZoomChanged: (FixedPublicationView, Float) -> Unit
) : FrameLayout(context) {
    var originalPage = -1

    fun fitWidthZoom(): Float? {
        if (width <= 0 || web.width <= 0) return null
        return (width.toFloat() / web.width).coerceIn(1f, FixedPageView.MAX_ZOOM)
    }

    private var zoom = initialZoom
    private var panX = 0f
    private var panY = 0f
    private var panLimitX = 0f
    private var panLimitY = 0f
    private var pendingCenter: PointF? = null
    private var constrainedCenterX: Float? = null
    private var constrainedCenterY: Float? = null
    private var lastX = 0f
    private var lastY = 0f
    private var manipulating = false
    private var usedPinch = false
    private var highlights: List<PdfHighlight> = emptyList()
    private var annotationTarget: List<RectF> = emptyList()
    private var searchMatch: TextHighlight? = null
    private var revealSearchMatch: ((RectF) -> Unit)? = null
    private var searchLayoutRevision = 0L
    private var decorationLayout: List<FixedSvgTextBox>? = null
    private var decorationEdges = emptyMap<RectF, FixedSvgDecorationEdge>()
    private var decorationLayoutRevision = 0L
    private var decorationQueryPending = false
    private var pageLoaded = false
    private var fragmentQuery: (() -> Unit)? = null
    var onOpenAnnotation: ((PdfHighlight) -> Boolean)? = null
    val selectionActive: Boolean get() = web.selectionActive
    private val accessibilityActions = mutableListOf<Int>()
    private var pressedMark: PdfHighlight? = null
    private var pendingTap: Runnable? = null
    private var tapRevision = 0
    private val highlightPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val notePaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val targetPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = PdfMarkStyle.UNDERLINE.pageHighlightColor
        style = Paint.Style.STROKE
    }
    private val panAccessibility = FixedPagePanAccessibility(
        position = { FixedPagePanAccessibility.Position(panX, panY, panLimitX, panLimitY) },
        move = ::panBy,
    )
    private var pageAccessibilityTarget: View = this

    private val pinch = ScaleGestureDetector(context, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
        override fun onScale(detector: ScaleGestureDetector): Boolean {
            setZoom(zoom * detector.scaleFactor, detector.focusX, detector.focusY)
            onZoomChanged(this@FixedPublicationView, zoom)
            return true
        }
    }).apply { isQuickScaleEnabled = false }

    init {
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_YES
        accessibilityDelegate = panAccessibility
    }

    fun exposePageAccessibility(label: String, standaloneSvg: Boolean) {
        if (standaloneSvg) {
            // TalkBack groups a labeled ancestor with its SVG text. Give the page actions a peer
            // behind the WebView so Chromium can expose the authored text and links independently.
            accessibilityDelegate = null
            pageAccessibilityTarget = object : View(context) {
                // Keep the page reachable by traversal without catching a touch over the WebView.
                override fun dispatchHoverEvent(event: MotionEvent): Boolean = false
            }.apply {
                importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_YES
                accessibilityDelegate = panAccessibility
            }
            addView(pageAccessibilityTarget, 0, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT))
        }
        pageAccessibilityTarget.contentDescription = label
    }

    fun captureCenter(): PointF? {
        pendingCenter?.let { return it }
        if (web.width <= 0 || web.height <= 0) return null
        return PointF(constrainedCenterX ?: (.5f - panX / (web.width * zoom)).coerceIn(0f, 1f),
            constrainedCenterY ?: (.5f - panY / (web.height * zoom)).coerceIn(0f, 1f))
    }

    fun restoreCenter(center: PointF) {
        pendingCenter = center
        updateTransform()
    }

    fun showAnnotations(marks: List<PdfHighlight>, ink: Int) {
        highlights = marks
        notePaint.color = ink
        accessibilityActions.forEach { ViewCompat.removeAccessibilityAction(pageAccessibilityTarget, it) }
        accessibilityActions.clear()
        val actions = marks.map { mark ->
            val label = if (mark.note.isBlank()) R.string.annotation_open_highlight else R.string.annotation_open_selection_note
            mark to context.getString(label, mark.quote.ifBlank { mark.note }.take(100))
        }
        val counts = actions.groupingBy { (_, title) -> title }.eachCount()
        val occurrences = mutableMapOf<String, Int>()
        for ((mark, title) in actions) {
            val count = counts.getValue(title)
            val actionTitle = if (count == 1) title else {
                // AndroidX replaces an existing action with the same label.
                val occurrence = occurrences.getOrDefault(title, 0) + 1
                occurrences[title] = occurrence
                context.getString(R.string.annotation_action_occurrence, occurrence, count, title)
            }
            val id = ViewCompat.addAccessibilityAction(pageAccessibilityTarget, actionTitle) { _, _ ->
                !selectionActive && onOpenAnnotation?.invoke(mark) == true
            }
            if (id != NO_ID) accessibilityActions.add(id)
        }
        updateDecorationEdges()
        requestDecorationLayout()
        invalidate()
    }

    fun showSearchMatch(match: TextHighlight, reveal: (RectF) -> Unit) {
        searchMatch = match
        revealSearchMatch = reveal
        requestSearchLayout()
    }

    fun findFragment(fragment: String, reveal: (PointF?) -> Unit) {
        var attempts = 0
        fun read() {
            attempts++
            web.readFragmentPosition(fragment) { point ->
                if (!isAttachedToWindow) return@readFragmentPosition
                if (point == null && attempts < 4) postDelayed({ read() }, 150)
                else reveal(point)
            }
        }
        fragmentQuery = ::read
        requestFragmentPosition()
    }

    private fun requestFragmentPosition() {
        if (!pageLoaded || !isAttachedToWindow) return
        val query = fragmentQuery ?: return
        fun read() {
            if (!isAttachedToWindow || fragmentQuery !== query) return
            fragmentQuery = null
            query()
        }
        web.postVisualStateCallback(0L, object : WebView.VisualStateCallback() {
            override fun onComplete(requestId: Long) = read()
        })
        postDelayed({ read() }, 150)
    }

    private fun requestSearchLayout() {
        val match = searchMatch ?: return
        if (!pageLoaded || !isAttachedToWindow) return
        val revision = ++searchLayoutRevision
        annotationTarget = emptyList()
        invalidate()
        var reading = false
        var attempts = 0
        var finished = false
        fun read() {
            if (revision != searchLayoutRevision || !isAttachedToWindow || reading || finished) return
            reading = true
            attempts++
            web.readSearchMatch(match) { bounds ->
                reading = false
                if (revision != searchLayoutRevision || !isAttachedToWindow) return@readSearchMatch
                // A legacy renderer may acknowledge a frame before its authored viewport settles.
                if (bounds == null && attempts < 4) {
                    postDelayed({ read() }, 150)
                    return@readSearchMatch
                }
                finished = true
                annotationTarget = bounds.orEmpty()
                annotationTarget.firstOrNull()?.let { target ->
                    revealSearchMatch?.invoke(target)
                    revealSearchMatch = null
                }
                invalidate()
            }
        }
        web.postVisualStateCallback(revision, object : WebView.VisualStateCallback() {
            override fun onComplete(requestId: Long) = read()
        })
        postDelayed({ if (attempts == 0) read() }, 150)
    }

    fun onPageLoaded() {
        pageLoaded = true
        resetDecorationLayout()
        requestSearchLayout()
        requestFragmentPosition()
    }

    fun onWebSizeChanged() {
        updateTransform()
        resetDecorationLayout()
        requestSearchLayout()
    }

    private fun resetDecorationLayout() {
        decorationLayoutRevision++
        decorationLayout = null
        decorationEdges = emptyMap()
        decorationQueryPending = false
        requestDecorationLayout()
    }

    private fun requestDecorationLayout() {
        if (!pageLoaded || !isAttachedToWindow || decorationQueryPending || decorationLayout != null ||
            highlights.none { it.noteOnly || it.style == PdfMarkStyle.UNDERLINE }) return
        val revision = decorationLayoutRevision
        decorationQueryPending = true
        web.readSvgDecorationLayout { layout ->
            if (revision != decorationLayoutRevision || !isAttachedToWindow) return@readSvgDecorationLayout
            decorationQueryPending = false
            decorationLayout = layout
            updateDecorationEdges()
            invalidate()
        }
    }

    private fun updateDecorationEdges() {
        val layout = decorationLayout.orEmpty()
        if (layout.isEmpty()) {
            decorationEdges = emptyMap()
            return
        }
        decorationEdges = buildMap {
            for (mark in highlights) {
                val bounds = when {
                    mark.noteOnly -> mark.bounds.take(1)
                    mark.style == PdfMarkStyle.UNDERLINE -> mark.bounds
                    else -> continue
                }
                for (bound in bounds) {
                    val x = bound.centerX()
                    val y = bound.centerY()
                    // An ambiguous or non-text center keeps the existing bottom-edge decoration.
                    val edge = layout.asSequence().filter { it.bounds.contains(x, y) }
                        .map { it.edge }.distinct().take(2).toList().singleOrNull()
                    if (edge != null && edge != FixedSvgDecorationEdge.BOTTOM) put(bound, edge)
                }
            }
        }
    }

    fun hitsSavedAnnotation(screenX: Float, screenY: Float): Boolean {
        if (highlights.isEmpty() || selectionActive) return false
        val origin = IntArray(2).also(::getLocationOnScreen)
        return markAt(pagePoint(screenX - origin[0], screenY - origin[1])) != null
    }

    private data class PublicationPoint(val page: PointF, val viewport: PointF)

    private fun pagePoint(x: Float, y: Float): PublicationPoint? {
        if (x < 0f || y < 0f || x >= width || y >= height || web.width <= 0 || web.height <= 0) return null
        val inverse = Matrix()
        if (!web.matrix.invert(inverse)) return null
        val point = floatArrayOf(x - web.left, y - web.top)
        inverse.mapPoints(point)
        if (point[0] !in 0f..web.width.toFloat() || point[1] !in 0f..web.height.toFloat()) return null
        return PublicationPoint(
            page = PointF((point[0] + web.scrollX) / web.width, (point[1] + web.scrollY) / web.height),
            viewport = PointF(point[0] / web.width, point[1] / web.height),
        )
    }

    private fun markAt(point: PublicationPoint?): PdfHighlight? {
        if (point == null) return null
        return highlights.firstOrNull { mark -> mark.bounds.any { it.contains(point.page.x, point.page.y) } }
    }

    fun scrollOffsetForPageY(pageY: Float): Int {
        val point = floatArrayOf(0f, pageY * web.height - web.scrollY)
        web.matrix.mapPoints(point)
        return (web.top + point[1]).roundToInt().coerceIn(0, (height - 1).coerceAtLeast(0))
    }

    override fun dispatchDraw(canvas: Canvas) {
        super.dispatchDraw(canvas)
        if (highlights.isEmpty() && annotationTarget.isEmpty()) return
        val state = canvas.save()
        canvas.translate(web.left.toFloat(), web.top.toFloat())
        canvas.concat(web.matrix)
        canvas.clipRect(0f, 0f, web.width.toFloat(), web.height.toFloat())
        canvas.translate(-web.scrollX.toFloat(), -web.scrollY.toFloat())
        for (mark in highlights) {
            if (mark.noteOnly) {
                mark.bounds.firstOrNull()?.let { drawNoteIndicator(canvas, it) }
            } else {
                highlightPaint.color = mark.style.pageHighlightColor
                drawBounds(canvas, mark.bounds, highlightPaint, underline = mark.style == PdfMarkStyle.UNDERLINE)
            }
        }
        targetPaint.strokeWidth = 2f * resources.displayMetrics.density / zoom
        drawBounds(canvas, annotationTarget, targetPaint)
        canvas.restoreToCount(state)
    }

    private fun drawBounds(canvas: Canvas, bounds: List<RectF>, paint: Paint, underline: Boolean = false) {
        for (bound in bounds) {
            val edge = if (underline) decorationEdges[bound] ?: FixedSvgDecorationEdge.BOTTOM else null
            val thickness = bound.width() * .15f
            val left = if (edge == FixedSvgDecorationEdge.RIGHT) bound.right - thickness else bound.left
            val right = if (edge == FixedSvgDecorationEdge.LEFT) bound.left + thickness else bound.right
            val top = if (edge == FixedSvgDecorationEdge.BOTTOM) bound.bottom - bound.height() * .15f else bound.top
            canvas.drawRect(left * web.width, top * web.height, right * web.width, bound.bottom * web.height, paint)
        }
    }

    private fun drawNoteIndicator(canvas: Canvas, bounds: RectF) {
        val unit = resources.displayMetrics.density / zoom
        val dot = .8f * unit
        val left = bounds.left * web.width
        val right = bounds.right * web.width
        val top = bounds.top * web.height
        val bottom = bounds.bottom * web.height
        val edge = decorationEdges[bounds] ?: FixedSvgDecorationEdge.BOTTOM
        for (index in 0..2) {
            val offset = (1 + 3 * index) * unit
            if (edge == FixedSvgDecorationEdge.BOTTOM) {
                val x = left + offset
                if (x + dot <= right) canvas.drawCircle(x, bottom - dot, dot, notePaint)
            } else {
                val x = if (edge == FixedSvgDecorationEdge.LEFT) left + dot else right - dot
                val y = top + offset
                if (y + dot <= bottom) canvas.drawCircle(x, y, dot, notePaint)
            }
        }
    }

    fun setZoom(value: Float, x: Float = width / 2f, y: Float = height / 2f) {
        val next = value.coerceIn(FixedPageView.MIN_ZOOM, FixedPageView.MAX_ZOOM)
        if (next == zoom) return
        val ratio = next / zoom
        panX = x - width / 2f - (x - width / 2f - panX) * ratio
        panY = y - height / 2f - (y - height / 2f - panY) * ratio
        zoom = next
        constrainedCenterX = null
        constrainedCenterY = null
        updateTransform(restoreConstrainedCenter = false)
    }

    private fun panBy(dx: Float, dy: Float) {
        val oldX = panX
        val oldY = panY
        panX += dx
        panY += dy
        updateTransform(restoreConstrainedCenter = false)
        if (panX != oldX) constrainedCenterX = null
        if (panY != oldY) constrainedCenterY = null
    }

    fun updateTransform(restoreConstrainedCenter: Boolean = true) {
        val scaledWidth = web.width * zoom
        val scaledHeight = web.height * zoom
        // The initial child layout may precede fitting the publication to its viewport.
        val fitted = web.width > 0 && web.height > 0 &&
            web.width == web.layoutParams?.width && web.height == web.layoutParams?.height
        val wantedX = if (fitted) pendingCenter?.x ?: constrainedCenterX.takeIf { restoreConstrainedCenter } else null
        val wantedY = if (fitted) pendingCenter?.y ?: constrainedCenterY.takeIf { restoreConstrainedCenter } else null
        if (fitted) pendingCenter = null
        panLimitX = ((scaledWidth - width) / 2).coerceAtLeast(0f)
        panLimitY = ((scaledHeight - height) / 2).coerceAtLeast(0f)
        wantedX?.let { panX = (.5f - it) * scaledWidth }
        wantedY?.let { panY = (.5f - it) * scaledHeight }
        // A wider viewport can temporarily prevent reaching the saved center on one axis.
        if (wantedX != null) constrainedCenterX = wantedX.takeIf { kotlin.math.abs(panX) > panLimitX + .5f }
        if (wantedY != null) constrainedCenterY = wantedY.takeIf { kotlin.math.abs(panY) > panLimitY + .5f }
        panX = panX.coerceIn(-panLimitX, panLimitX)
        panY = panY.coerceIn(-panLimitY, panLimitY)
        web.scaleX = zoom
        web.scaleY = zoom
        web.translationX = panX
        web.translationY = panY
        if (highlights.isNotEmpty() || annotationTarget.isNotEmpty()) invalidate()
    }

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                val duringPendingTap = pendingTap != null
                cancelAnnotationTap()
                pressedMark = if (duringPendingTap || selectionActive || highlights.isEmpty()) null
                    else markAt(pagePoint(event.x, event.y))
                lastX = event.x
                lastY = event.y
                manipulating = false
                usedPinch = false
                if (zoom > 1f || selectionActive) parent?.requestDisallowInterceptTouchEvent(true)
            }
            MotionEvent.ACTION_POINTER_DOWN -> {
                cancelAnnotationTap()
                pressedMark = null
                web.finishSelection()
                cancelChildTouch(event)
                manipulating = true
                usedPinch = true
                parent?.requestDisallowInterceptTouchEvent(true)
            }
        }
        pinch.onTouchEvent(event)
        if (event.actionMasked == MotionEvent.ACTION_MOVE && !manipulating) {
            val slop = ViewConfiguration.get(context).scaledTouchSlop
            if (kotlin.math.hypot(event.x - lastX, event.y - lastY) > slop) pressedMark = null
        }
        if (event.actionMasked == MotionEvent.ACTION_MOVE && !usedPinch && !selectionActive && zoom > 1f) {
            val dx = event.x - lastX
            val dy = event.y - lastY
            val slop = android.view.ViewConfiguration.get(context).scaledTouchSlop
            if (!manipulating && kotlin.math.hypot(dx, dy) > slop) {
                cancelChildTouch(event)
                manipulating = true
            }
            if (manipulating) {
                val previousY = panY
                lastX = event.x
                lastY = event.y
                panBy(dx, dy)
                if (kotlin.math.abs(dy) > kotlin.math.abs(dx)) {
                    // The page owns this gesture. Pass only motion beyond its edge to the book.
                    val remaining = (panY - previousY - dy).roundToInt()
                    if (remaining != 0) scrollBook?.invoke(remaining)
                }
            }
        }
        val point = if (event.actionMasked == MotionEvent.ACTION_UP && pressedMark != null) pagePoint(event.x, event.y) else null
        val tapped = pressedMark?.takeIf {
            !manipulating && !selectionActive && event.eventTime - event.downTime < ViewConfiguration.getLongPressTimeout() &&
                markAt(point) == it
        }
        val handled = if (manipulating) true else super.dispatchTouchEvent(event)
        if (tapped != null && point != null) scheduleAnnotationTap(tapped, point.viewport)
        if (event.actionMasked == MotionEvent.ACTION_UP || event.actionMasked == MotionEvent.ACTION_CANCEL) {
            pressedMark = null
            parent?.requestDisallowInterceptTouchEvent(false)
        }
        return handled || event.actionMasked == MotionEvent.ACTION_DOWN
    }

    private fun scheduleAnnotationTap(mark: PdfHighlight, point: PointF) {
        val revision = tapRevision
        val scrollX = web.scrollX
        val scrollY = web.scrollY
        val tap = Runnable {
            pendingTap = null
            if (web.scrollX == scrollX && web.scrollY == scrollY) {
                web.afterUnlinkedTap(point) {
                    if (revision == tapRevision && mark in highlights && web.scrollX == scrollX && web.scrollY == scrollY) {
                        onOpenAnnotation?.invoke(mark)
                    }
                }
            }
        }
        pendingTap = tap
        postDelayed(tap, ViewConfiguration.getDoubleTapTimeout().toLong())
    }

    private fun cancelAnnotationTap() {
        tapRevision++
        pendingTap?.let(::removeCallbacks)
        pendingTap = null
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        requestDecorationLayout()
        requestSearchLayout()
        requestFragmentPosition()
    }

    override fun onDetachedFromWindow() {
        decorationLayoutRevision++
        decorationQueryPending = false
        searchLayoutRevision++
        fragmentQuery = null
        cancelAnnotationTap()
        super.onDetachedFromWindow()
    }

    private fun cancelChildTouch(event: MotionEvent) {
        val cancel = MotionEvent.obtain(event)
        cancel.action = MotionEvent.ACTION_CANCEL
        try { super.dispatchTouchEvent(cancel) } finally { cancel.recycle() }
    }
}
