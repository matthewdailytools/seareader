package com.matthewdailytools.seareader

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.PointF
import android.graphics.RectF
import android.graphics.Matrix
import android.view.GestureDetector
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.widget.ImageView
import kotlin.math.roundToInt

@SuppressLint("AppCompatCustomView")
internal class FixedPageView(
    context: Context,
    image: Bitmap,
    private val continuous: Boolean,
    initialZoom: Float,
    private val onZoomChanged: (FixedPageView, Float) -> Unit,
    private val zoomRange: ClosedFloatingPointRange<Float> = MIN_ZOOM..MAX_ZOOM,
    private val requestDetail: (FixedPageView, Int) -> Unit
) : ImageView(context) {
    var onSelectText: ((PointF, PointF) -> Unit)? = null
    private var selectionStart: PointF? = null
    private val selectionGesture = GestureDetector(context, object : GestureDetector.SimpleOnGestureListener() {
        override fun onDown(event: MotionEvent) = true

        override fun onLongPress(event: MotionEvent) {
            selectionStart = pagePoint(event.x, event.y, clamp = false) ?: return
            parent.requestDisallowInterceptTouchEvent(true)
        }
    })

    private var bitmap = image
    var highlights: List<PdfHighlight> = emptyList()
        set(value) {
            field = value
            invalidate()
        }
    private val highlightPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private var searchBounds = emptyList<RectF>()
    private var pendingCenter: PointF? = null
    var originalPage = -1
    private val searchPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0x7750C9BB }

    private val transform = Matrix()
    private var zoom = initialZoom
    private var panX = 0f
    private var panY = 0f
    private var panLimitX = 0f
    private var panLimitY = 0f
    private var lastX = 0f
    private var lastY = 0f
    private var hadMultiplePointers = false
    private var requestedWidth = image.width
    private var renderedWidth = image.width

    private val pinch = ScaleGestureDetector(context, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
        override fun onScaleBegin(detector: ScaleGestureDetector) = true

        override fun onScale(detector: ScaleGestureDetector): Boolean {
            setZoom(zoom * detector.scaleFactor, detector.focusX, detector.focusY)
            onZoomChanged(this@FixedPageView, zoom)
            return true
        }

        override fun onScaleEnd(detector: ScaleGestureDetector) {
            requestSharperPage()
        }
    }).apply { isQuickScaleEnabled = false }

    init {
        adjustViewBounds = continuous
        scaleType = ScaleType.MATRIX
        image.density = Bitmap.DENSITY_NONE
        setImageBitmap(image)
        accessibilityDelegate = FixedPagePanAccessibility(
            position = { FixedPagePanAccessibility.Position(panX, panY, panLimitX, panLimitY) },
            move = { dx, dy ->
                panX += dx
                panY += dy
                updateTransform()
            },
        )
    }

    fun showSearchMatch(bounds: List<RectF>, focus: Boolean = true) {
        searchBounds = bounds
        if (focus && bounds.isNotEmpty()) {
            pendingCenter = PointF(bounds.first().centerX(), bounds.first().centerY())
        }
        updateTransform()
        invalidate()
    }

    fun captureCenter(): PointF? =
        if (width > 0 && height > 0) pagePoint(width / 2f, height / 2f, clamp = true) else null

    fun restoreCenter(center: PointF) {
        pendingCenter = center
        updateTransform()
    }

    fun scrollOffsetForPageY(pageY: Float): Int {
        val point = floatArrayOf(0f, pageY * bitmap.height)
        transform.mapPoints(point)
        return point[1].roundToInt().coerceIn(0, (height - 1).coerceAtLeast(0))
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        if (searchBounds.isEmpty() && highlights.isEmpty()) return
        val restore = canvas.save()
        canvas.concat(transform)
        for (mark in highlights) {
            if (mark.noteOnly) continue
            highlightPaint.color = when (mark.style) {
                PdfMarkStyle.AMBER -> 0x66FFCB46
                PdfMarkStyle.MINT -> 0x6662CFAB
                PdfMarkStyle.LAVENDER -> 0x669D84E8
                PdfMarkStyle.UNDERLINE -> 0xFF3665C1.toInt()
            }
            drawBounds(canvas, mark.bounds, highlightPaint, underline = mark.style == PdfMarkStyle.UNDERLINE)
        }
        drawBounds(canvas, searchBounds, searchPaint)
        canvas.restoreToCount(restore)
    }

    private fun drawBounds(canvas: Canvas, bounds: List<RectF>, paint: Paint, underline: Boolean = false) {
        for (bound in bounds) {
            val top = if (underline) bound.bottom - bound.height() * .15f else bound.top
            canvas.drawRect(bound.left * bitmap.width, top * bitmap.height,
                bound.right * bitmap.width, bound.bottom * bitmap.height, paint)
        }
    }

    fun setZoom(value: Float, x: Float = width / 2f, y: Float = height / 2f) {
        val next = value.coerceIn(zoomRange)
        if (next == zoom) return
        val ratio = next / zoom
        panX = x - width / 2f - (x - width / 2f - panX) * ratio
        panY = y - height / 2f - (y - height / 2f - panY) * ratio
        zoom = next
        updateTransform()
    }

    fun requestSharperPage() {
        val target = (width * zoom).toInt().coerceIn(1, 4096)
        if (zoom <= 1f || target <= requestedWidth) return
        requestedWidth = target
        requestDetail(this, target)
    }

    fun installDetail(image: Bitmap, width: Int) {
        if (!isAttachedToWindow || width <= renderedWidth) {
            image.recycle()
            return
        }
        pendingCenter = captureCenter() ?: pendingCenter
        renderedWidth = width
        bitmap = image
        image.density = Bitmap.DENSITY_NONE
        setImageBitmap(image)
        updateTransform()
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        super.onMeasure(widthMeasureSpec, heightMeasureSpec)
        if (continuous && measuredHeight < minimumHeight) {
            setMeasuredDimension(measuredWidth, resolveSize(minimumHeight, heightMeasureSpec))
        }
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        updateTransform()
    }

    fun fitWidthZoom(): Float? {
        if (width <= 0 || height <= 0) return null
        val widthScale = width.toFloat() / bitmap.width
        val fitScale = minOf(widthScale, height.toFloat() / bitmap.height)
        return (widthScale / fitScale).coerceIn(zoomRange)
    }

    private fun updateTransform() {
        if (width == 0 || height == 0) return
        val scale = minOf(width.toFloat() / bitmap.width, height.toFloat() / bitmap.height) * zoom
        val imageWidth = bitmap.width * scale
        val imageHeight = bitmap.height * scale
        pendingCenter?.let { center ->
            panX = (0.5f - center.x) * imageWidth
            panY = (0.5f - center.y) * imageHeight
            pendingCenter = null
        }
        panLimitX = ((imageWidth - width) / 2).coerceAtLeast(0f)
        panLimitY = ((imageHeight - height) / 2).coerceAtLeast(0f)
        panX = panX.coerceIn(-panLimitX, panLimitX)
        panY = panY.coerceIn(-panLimitY, panLimitY)
        transform.setScale(scale, scale)
        transform.postTranslate((width - imageWidth) / 2 + panX, (height - imageHeight) / 2 + panY)
        imageMatrix = transform
    }

    private fun pagePoint(x: Float, y: Float, clamp: Boolean): PointF? {
        val inverse = Matrix()
        if (!transform.invert(inverse)) return null
        val points = floatArrayOf(x, y)
        inverse.mapPoints(points)
        val sx = points[0] / bitmap.width
        val sy = points[1] / bitmap.height
        if (!clamp && (sx !in 0f..1f || sy !in 0f..1f)) return null
        return PointF(sx.coerceIn(0f, 1f), sy.coerceIn(0f, 1f))
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (event.actionMasked == MotionEvent.ACTION_DOWN) {
            hadMultiplePointers = false
            selectionStart = null
            lastX = event.x
            lastY = event.y
            if (zoom > 1f) parent.requestDisallowInterceptTouchEvent(true)
        }
        if (event.actionMasked == MotionEvent.ACTION_POINTER_DOWN) {
            hadMultiplePointers = true
            selectionStart = null
            parent.requestDisallowInterceptTouchEvent(true)
        }
        if (onSelectText != null) {
            if (event.actionMasked == MotionEvent.ACTION_POINTER_DOWN) {
                val canceled = MotionEvent.obtain(event)
                canceled.action = MotionEvent.ACTION_CANCEL
                selectionGesture.onTouchEvent(canceled)
                canceled.recycle()
            } else if (!hadMultiplePointers) {
                selectionGesture.onTouchEvent(event)
            }
        }
        val start = selectionStart
        if (start != null) {
            if (event.actionMasked == MotionEvent.ACTION_UP || event.actionMasked == MotionEvent.ACTION_CANCEL) {
                selectionStart = null
                parent.requestDisallowInterceptTouchEvent(false)
                if (event.actionMasked == MotionEvent.ACTION_UP) {
                    pagePoint(event.x, event.y, clamp = true)?.let { onSelectText?.invoke(start, it) }
                }
            }
            return true
        }
        pinch.onTouchEvent(event)
        if (event.actionMasked == MotionEvent.ACTION_MOVE && !hadMultiplePointers && zoom > 1f) {
            val dx = event.x - lastX
            val dy = event.y - lastY
            val previousY = panY
            panX += dx
            panY += dy
            lastX = event.x
            lastY = event.y
            updateTransform()
            if (continuous && kotlin.math.abs(dy) > kotlin.math.abs(dx) && panY == previousY) {
                parent.requestDisallowInterceptTouchEvent(false)
            }
        }
        if (event.actionMasked == MotionEvent.ACTION_UP || event.actionMasked == MotionEvent.ACTION_CANCEL) {
            parent.requestDisallowInterceptTouchEvent(false)
        }
        return true
    }

    companion object {
        const val MIN_ZOOM = 0.5f
        const val MAX_ZOOM = 3f
    }
}
