package com.matthewdailytools.seareader

import android.annotation.SuppressLint
import android.app.Dialog
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.RectF
import android.graphics.drawable.ColorDrawable
import android.os.Build
import android.text.TextUtils
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.Window
import android.view.WindowManager
import android.widget.Button
import android.widget.FrameLayout
import android.widget.ImageButton
import android.widget.LinearLayout
import android.widget.TextView
import kotlin.math.roundToInt

// The reader uses the platform Material theme.
@SuppressLint("AppCompatCustomView")
internal class InlineEpubArtworkButton(context: Context) : ImageButton(context, null, android.R.attr.borderlessButtonStyle) {
    fun hitsArtwork(screenX: Float, screenY: Float): Boolean {
        val origin = IntArray(2).also(::getLocationOnScreen)
        return containsArtwork(screenX - origin[0], screenY - origin[1])
    }

    private fun containsArtwork(x: Float, y: Float): Boolean {
        val bounds = drawable?.bounds ?: return false
        val painted = RectF(bounds)
        imageMatrix.mapRect(painted)
        return isClickable && painted.contains(x - paddingLeft, y - paddingTop)
    }

    override fun onTouchEvent(event: MotionEvent): Boolean =
        (event.actionMasked != MotionEvent.ACTION_DOWN || containsArtwork(event.x, event.y)) && super.onTouchEvent(event)
}

internal class EpubIllustrationDialog(
    context: Context,
    private val description: String,
    paper: Int,
    ink: Int,
    accent: Int,
) : Dialog(context) {
    private val viewport = FrameLayout(context)
    private val zoomPercent = TextView(context).apply {
        gravity = Gravity.CENTER
        setTextColor(ink)
    }
    private var artwork: FixedPageView? = null
    private var zoom = 1f
    private val zoomOut = control("−", accent) { changeZoom(zoom - ZOOM_STEP) }.apply {
        contentDescription = context.getString(R.string.illustration_zoom_out)
    }
    private val zoomIn = control("+", accent) { changeZoom(zoom + ZOOM_STEP) }.apply {
        contentDescription = context.getString(R.string.illustration_zoom_in)
    }
    private val fit = control(context.getString(R.string.fit_page), accent) { changeZoom(1f) }

    init {
        requestWindowFeature(Window.FEATURE_NO_TITLE)
        val view = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(paper)
            addView(row().apply {
                val title = TextView(context).apply {
                    text = description
                    textSize = 18f
                    maxLines = 2
                    ellipsize = TextUtils.TruncateAt.END
                    setTextColor(ink)
                    if (Build.VERSION.SDK_INT >= 28) isAccessibilityHeading = true
                    setPadding(dp(16), dp(8), dp(8), dp(8))
                }
                addView(title, LinearLayout.LayoutParams(0, -2, 1f))
                addView(control(context.getString(R.string.close), accent, ::dismiss))
            })
            addView(viewport, LinearLayout.LayoutParams(-1, 0, 1f))
            addView(row().apply {
                addView(zoomOut, LinearLayout.LayoutParams(dp(48), -2))
                addView(zoomPercent, LinearLayout.LayoutParams(0, -1, 1f))
                addView(zoomIn, LinearLayout.LayoutParams(dp(48), -2))
                addView(fit)
            })
        }
        viewport.addView(status(context.getString(R.string.illustration_loading), ink),
            FrameLayout.LayoutParams(-1, -1))
        updateZoom(1f)
        setContentView(view)
    }

    override fun onStart() {
        super.onStart()
        window?.apply {
            setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
            setLayout(WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.MATCH_PARENT)
        }
    }

    fun showArtwork(bitmap: Bitmap?) {
        val placeholder = viewport.getChildAt(0) as TextView
        if (bitmap == null) {
            placeholder.setText(R.string.illustration_unavailable)
            return
        }
        val image = FixedPageView(context, bitmap, continuous = false, initialZoom = 1f,
            onZoomChanged = { _, scale -> updateZoom(scale) }, zoomRange = ZOOM_RANGE, requestDetail = { _, _ -> })
        image.contentDescription = description
        image.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_YES
        artwork = image
        viewport.removeAllViews()
        viewport.addView(image, FrameLayout.LayoutParams(-1, -1))
        updateZoom(1f)
    }

    private fun row() = LinearLayout(context).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
    }

    private fun control(title: String, tint: Int, action: () -> Unit) =
        Button(context, null, android.R.attr.borderlessButtonStyle).apply {
            text = title
            isAllCaps = false
            minHeight = dp(48)
            minWidth = dp(48)
            setTextColor(tint)
            setOnClickListener { action() }
        }

    private fun status(message: String, ink: Int) = TextView(context).apply {
        text = message
        gravity = Gravity.CENTER
        setTextColor(ink)
        accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
    }

    private fun changeZoom(value: Float) {
        val scale = value.coerceIn(ZOOM_RANGE)
        artwork?.setZoom(scale)
        updateZoom(scale)
    }

    private fun updateZoom(scale: Float) {
        zoom = scale
        val percent = "${(scale * 100).roundToInt()}%"
        zoomPercent.text = percent
        zoomPercent.contentDescription = context.getString(R.string.zoom_value, percent)
        zoomOut.isEnabled = artwork != null && scale > ZOOM_RANGE.start
        zoomIn.isEnabled = artwork != null && scale < ZOOM_RANGE.endInclusive
        fit.isEnabled = artwork != null && scale != ZOOM_RANGE.start
    }

    private fun dp(value: Int) = (value * context.resources.displayMetrics.density).roundToInt()

    private companion object {
        val ZOOM_RANGE = 1f..4f
        const val ZOOM_STEP = .5f
    }
}
