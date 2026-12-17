package com.matthewdailytools.seareader

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.PointF
import android.graphics.RectF
import android.graphics.Rect
import android.graphics.Matrix
import android.view.GestureDetector
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.widget.ImageView
import androidx.core.view.ViewCompat
import androidx.customview.widget.ExploreByTouchHelper
import kotlin.math.roundToInt

internal val PdfMarkStyle.pageHighlightColor: Int
    get() = when (this) {
        PdfMarkStyle.AMBER -> 0x66FFCB46
        PdfMarkStyle.MINT -> 0x6662CFAB
        PdfMarkStyle.LAVENDER -> 0x669D84E8
        PdfMarkStyle.UNDERLINE -> 0xFF3665C1.toInt()
    }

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
    private var annotations: PdfAnnotationOverlay? = null
    private val selectionGesture = GestureDetector(context, object : GestureDetector.SimpleOnGestureListener() {
        private var pressedAnnotation = ExploreByTouchHelper.INVALID_ID

        override fun onDown(event: MotionEvent): Boolean {
            pressedAnnotation = annotations?.hit(event.x, event.y) ?: ExploreByTouchHelper.INVALID_ID
            return true
        }

        override fun onLongPress(event: MotionEvent) {
            pressedAnnotation = ExploreByTouchHelper.INVALID_ID
            selectionStart = pagePoint(event.x, event.y, clamp = false) ?: return
            parent.requestDisallowInterceptTouchEvent(true)
        }

        override fun onSingleTapUp(event: MotionEvent): Boolean {
            val overlay = annotations ?: return false
            return pressedAnnotation != ExploreByTouchHelper.INVALID_ID &&
                pressedAnnotation == overlay.hit(event.x, event.y) && overlay.open(pressedAnnotation)
        }
    })

    private var bitmap = image
    var highlights: List<PdfHighlight> = emptyList()
        set(value) {
            field = value
            annotations?.setMarks(value)
            annotations?.updateGeometry(transform, bitmap.width, bitmap.height)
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
    private val panAccessibility = FixedPagePanAccessibility(
        position = { FixedPagePanAccessibility.Position(panX, panY, panLimitX, panLimitY) },
        move = { dx, dy ->
            panX += dx
            panY += dy
            updateTransform()
        },
    )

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
        accessibilityDelegate = panAccessibility
    }

    fun enableSavedAnnotations(paper: Int, ink: Int, open: (PdfHighlight) -> Boolean) {
        val overlay = PdfAnnotationOverlay(this, panAccessibility, paper, ink, open)
        annotations = overlay
        ViewCompat.setAccessibilityDelegate(this, overlay)
        overlay.setMarks(highlights)
        overlay.updateGeometry(transform, bitmap.width, bitmap.height)
    }

    fun hitsSavedAnnotation(screenX: Float, screenY: Float): Boolean {
        val overlay = annotations ?: return false
        val origin = IntArray(2).also(::getLocationOnScreen)
        return overlay.hit(screenX - origin[0], screenY - origin[1]) != ExploreByTouchHelper.INVALID_ID
    }

    override fun dispatchHoverEvent(event: MotionEvent): Boolean =
        annotations?.dispatchHoverEvent(event) == true || super.dispatchHoverEvent(event)

    override fun dispatchKeyEvent(event: KeyEvent): Boolean =
        annotations?.dispatchKeyEvent(event) == true || super.dispatchKeyEvent(event)

    override fun onFocusChanged(gainFocus: Boolean, direction: Int, previouslyFocusedRect: Rect?) {
        super.onFocusChanged(gainFocus, direction, previouslyFocusedRect)
        annotations?.onFocusChanged(gainFocus, direction, previouslyFocusedRect)
    }

    fun showSearchMatch(bounds: List<RectF>, focus: Boolean = true) {
        searchBounds = bounds
        if (focus && bounds.isNotEmpty()) {
            pendingCenter = PointF(bounds.first().centerX(), bounds.first().centerY())
        }
        updateTransform()
        invalidate()
    }

    fun isShowingSearchMatch(bounds: List<RectF>): Boolean {
        if (bounds != searchBounds) return false
        val visible = Rect()
        if (!getLocalVisibleRect(visible)) return false
        // Compare in page coordinates, allowing for clipping at fractional pixels.
        val start = pagePoint(visible.left - .5f, visible.top - .5f, clamp = true) ?: return false
        val end = pagePoint(visible.right + .5f, visible.bottom + .5f, clamp = true) ?: return false
        val viewport = RectF(start.x, start.y, end.x, end.y)
        // An OCR hit targets the whole page and has no synthetic text rectangles.
        return if (bounds.isEmpty()) viewport.contains(0f, 0f, 1f, 1f) else bounds.all(viewport::contains)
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
            highlightPaint.color = mark.style.pageHighlightColor
            drawBounds(canvas, mark.bounds, highlightPaint, underline = mark.style == PdfMarkStyle.UNDERLINE)
        }
        drawBounds(canvas, searchBounds, searchPaint)
        canvas.restoreToCount(restore)
        annotations?.draw(canvas)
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
        annotations?.updateGeometry(transform, bitmap.width, bitmap.height)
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
