package com.matthewdailytools.seareader

import android.content.Context
import android.view.Gravity
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.view.View
import android.widget.FrameLayout
import android.widget.TextView
import kotlin.math.roundToInt

internal class ReaderFontPinch(context: Context) {
    private class Preview(
        val body: FrameLayout, val content: View, val fontSize: Int, val indicator: TextView,
        val commit: (Int) -> Unit
    ) {
        val originalPivotX = content.pivotX
        val originalPivotY = content.pivotY
        var span = 0f
        var recognized = false
        var size = fontSize.toFloat()

        fun show(event: MotionEvent) {
            val origin = IntArray(2)
            content.getLocationInWindow(origin)
            content.pivotX = ((event.x + event.getX(1)) / 2f - origin[0]).coerceIn(0f, content.width.toFloat())
            content.pivotY = ((event.y + event.getY(1)) / 2f - origin[1]).coerceIn(0f, content.height.toFloat())
            body.addView(indicator, FrameLayout.LayoutParams(-2, -2, Gravity.CENTER))
        }

        fun remove() {
            content.scaleX = 1f
            content.scaleY = 1f
            content.pivotX = originalPivotX
            content.pivotY = originalPivotY
            body.removeView(indicator)
        }
    }

    private var candidate: FrameLayout? = null
    private var preview: Preview? = null
    private var claimed = false
    private val sizes = ReaderDisplaySettings.fontSizes
    private val detector = ScaleGestureDetector(context, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
        override fun onScaleBegin(detector: ScaleGestureDetector): Boolean {
            val active = preview ?: return false
            if (active.span <= 0f) return false
            active.recognized = true
            return true
        }
    }).apply {
        isQuickScaleEnabled = false
        isStylusScaleEnabled = false
    }

    fun dispatch(
        event: MotionEvent, target: FrameLayout?, fontSize: () -> Int, insideBody: (Int) -> Boolean,
        cancelChild: () -> Unit, indicator: () -> TextView, commit: (Int) -> Unit
    ): Boolean {
        val action = event.actionMasked
        if (action == MotionEvent.ACTION_DOWN) {
            cancel()
            claimed = false
            candidate = target?.takeIf { insideBody(0) }
        }
        if (candidate == null && !claimed) return false
        if (action == MotionEvent.ACTION_POINTER_DOWN) {
            if (claimed) {
                cancel()
            } else if (event.pointerCount == 2 && target != null && target === candidate && insideBody(0) && insideBody(1)) {
                val content = target.getChildAt(0)
                if (content != null && content.width > 0 && content.height > 0) {
                    cancelChild()
                    claimed = true
                    val start = fontSize().coerceIn(sizes)
                    preview = Preview(target, content, start, indicator(), commit).apply {
                        this.indicator.text = this.indicator.context.getString(R.string.text_size_sp, start)
                        show(event)
                    }
                }
            } else candidate = null
        }
        detector.onTouchEvent(event)
        when (action) {
            MotionEvent.ACTION_POINTER_DOWN -> preview?.span = detector.currentSpan
            MotionEvent.ACTION_MOVE -> if (event.pointerCount == 2) updatePreview()
        }
        if (event.flags and MotionEvent.FLAG_CANCELED != 0) cancel()
        val consumed = claimed
        if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) {
            val finished = preview
            cancel()
            claimed = false
            if (action == MotionEvent.ACTION_UP && finished != null) {
                val size = finished.size.roundToInt()
                if (size != finished.fontSize) finished.commit(size)
            }
        }
        return consumed
    }

    private fun updatePreview() {
        val active = preview?.takeIf { it.recognized } ?: return
        // Keep tracking the two fingers after Android's detector falls below its minimum span.
        val size = (active.fontSize * detector.currentSpan / active.span)
            .coerceIn(sizes.first.toFloat(), sizes.last.toFloat())
        val scale = size / active.fontSize
        val roundedSize = size.roundToInt()
        if (active.size.roundToInt() != roundedSize) {
            active.indicator.text = active.indicator.context.getString(R.string.text_size_sp, roundedSize)
        }
        active.size = size
        active.content.scaleX = scale
        active.content.scaleY = scale
    }

    fun cancel() {
        candidate = null
        preview?.remove()
        preview = null
    }
}
