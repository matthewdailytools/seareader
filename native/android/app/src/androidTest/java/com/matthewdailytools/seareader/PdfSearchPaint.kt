package com.matthewdailytools.seareader

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.drawable.BitmapDrawable

/** Measure the reader's actual search overlay in the monochrome fixture's PDF coordinates. */
internal class PdfSearchPaint : java.io.Closeable {
    private val image = Bitmap.createBitmap(612, 792, Bitmap.Config.ARGB_8888)
    private val pixels = IntArray(image.width * image.height)

    fun matches(view: FixedPageView, bounds: List<RectF>): Boolean {
        val visible = Rect()
        if (!view.getLocalVisibleRect(visible)) return false
        val source = (view.drawable as BitmapDrawable).bitmap
        val frame = RectF(0f, 0f, source.width.toFloat(), source.height.toFloat())
        view.imageMatrix.mapRect(frame)
        if (frame.isEmpty) return false
        image.eraseColor(Color.WHITE)
        Canvas(image).apply {
            scale(width / frame.width(), height / frame.height())
            translate(-frame.left, -frame.top)
            clipRect(visible)
            view.draw(this)
        }
        image.getPixels(pixels, 0, image.width, 0, 0, image.width, image.height)
        // Union every teal pixel so a stale rectangle left behind also fails the assertion.
        val actual = Rect()
        for (index in pixels.indices) {
            val color = pixels[index]
            if (Color.green(color) - Color.red(color) < 35 || Color.blue(color) - Color.red(color) < 30) continue
            val x = index % image.width
            val y = index / image.width
            actual.union(x, y, x + 1, y + 1)
        }
        if (bounds.isEmpty()) return actual.isEmpty
        val expected = RectF().apply { bounds.forEach(::union) }
        return !actual.isEmpty && kotlin.math.abs(expected.left * image.width - actual.left) <= 2 &&
            kotlin.math.abs(expected.top * image.height - actual.top) <= 2 &&
            kotlin.math.abs(expected.right * image.width - actual.right) <= 2 &&
            kotlin.math.abs(expected.bottom * image.height - actual.bottom) <= 2
    }

    override fun close() = image.recycle()
}
