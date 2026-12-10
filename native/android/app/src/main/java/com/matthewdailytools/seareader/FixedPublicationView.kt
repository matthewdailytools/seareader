package com.matthewdailytools.seareader

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.PointF
import android.graphics.RectF
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.webkit.WebView
import android.widget.FrameLayout
import kotlin.math.roundToInt

internal class FixedPublicationView(
    context: Context,
    private val web: WebView,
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
    private val highlightPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val targetPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = PdfMarkStyle.UNDERLINE.pageHighlightColor
        style = Paint.Style.STROKE
    }

    private val pinch = ScaleGestureDetector(context, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
        override fun onScale(detector: ScaleGestureDetector): Boolean {
            setZoom(zoom * detector.scaleFactor, detector.focusX, detector.focusY)
            onZoomChanged(this@FixedPublicationView, zoom)
            return true
        }
    }).apply { isQuickScaleEnabled = false }

    init {
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_YES
        accessibilityDelegate = FixedPagePanAccessibility(
            position = { FixedPagePanAccessibility.Position(panX, panY, panLimitX, panLimitY) },
            move = ::panBy,
        )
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

    fun showAnnotations(marks: List<PdfHighlight>, target: List<RectF>) {
        highlights = marks.filterNot(PdfHighlight::noteOnly)
        annotationTarget = target
        invalidate()
    }

    fun scrollOffsetForPageY(pageY: Float): Int {
        val point = floatArrayOf(0f, pageY * web.height)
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
        for (mark in highlights) {
            highlightPaint.color = mark.style.pageHighlightColor
            drawBounds(canvas, mark.bounds, highlightPaint, underline = mark.style == PdfMarkStyle.UNDERLINE)
        }
        targetPaint.strokeWidth = 2f * resources.displayMetrics.density / zoom
        drawBounds(canvas, annotationTarget, targetPaint)
        canvas.restoreToCount(state)
    }

    private fun drawBounds(canvas: Canvas, bounds: List<RectF>, paint: Paint, underline: Boolean = false) {
        for (bound in bounds) {
            val top = if (underline) bound.bottom - bound.height() * .15f else bound.top
            canvas.drawRect(bound.left * web.width, top * web.height, bound.right * web.width,
                bound.bottom * web.height, paint)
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
                lastX = event.x
                lastY = event.y
                manipulating = false
                usedPinch = false
                if (zoom > 1f) parent?.requestDisallowInterceptTouchEvent(true)
            }
            MotionEvent.ACTION_POINTER_DOWN -> {
                cancelChildTouch(event)
                manipulating = true
                usedPinch = true
                parent?.requestDisallowInterceptTouchEvent(true)
            }
        }
        pinch.onTouchEvent(event)
        if (event.actionMasked == MotionEvent.ACTION_MOVE && !usedPinch && zoom > 1f) {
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
        val handled = if (manipulating) true else super.dispatchTouchEvent(event)
        if (event.actionMasked == MotionEvent.ACTION_UP || event.actionMasked == MotionEvent.ACTION_CANCEL) {
            parent?.requestDisallowInterceptTouchEvent(false)
        }
        return handled || event.actionMasked == MotionEvent.ACTION_DOWN
    }

    private fun cancelChildTouch(event: MotionEvent) {
        val cancel = MotionEvent.obtain(event)
        cancel.action = MotionEvent.ACTION_CANCEL
        try { super.dispatchTouchEvent(cancel) } finally { cancel.recycle() }
    }
}
