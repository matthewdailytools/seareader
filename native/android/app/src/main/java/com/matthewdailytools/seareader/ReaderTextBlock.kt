package com.matthewdailytools.seareader

import android.annotation.SuppressLint
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Region
import android.text.Selection
import android.text.Spannable
import android.text.SpannableString
import android.text.Spanned
import android.text.TextUtils
import android.text.style.LocaleSpan
import android.view.View
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.TextView
import android.widget.Toast
import androidx.core.view.ViewCompat
import kotlin.math.floor

internal class InlineTextNote(val anchor: TextNoteAnchor, val open: (View) -> Boolean)

// The reader uses the platform Material theme and native text selection.
@SuppressLint("AppCompatCustomView")
internal class ReaderTextBlock(context: Context, private val directions: ReaderDirectionMarks,
                               private val languages: List<EpubLanguageSpan>,
                               private val finishSelection: () -> Unit) : TextView(context) {
    var sourceText: CharSequence = ""
        private set
    var hasInlineNotes: Boolean = false
        private set
    private val noteAccessibilityActions = ArrayList<Int>()
    private val notePaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val notePath = Path()
    private val noteBounds = RectF()

    fun sourceOffset(layoutOffset: Int): Int = directions.sourceOffset(layoutOffset)
    fun layoutOffset(sourceOffset: Int): Int = directions.layoutOffset(sourceOffset)

    override fun onInitializeAccessibilityNodeInfo(info: AccessibilityNodeInfo) {
        super.onInitializeAccessibilityNodeInfo(info)
        if (languages.isEmpty()) return
        val spoken = info.text?.takeIf { it.isNotEmpty() } ?: return
        // The node's text has already replaced clickable spans with service-side wrappers.
        // Start from the view's original spans so Android can resolve link actions back to them.
        val original = text.takeIf { it.length >= spoken.length }?.subSequence(0, spoken.length)
        val accessibilityText = if (TextUtils.equals(original, spoken)) checkNotNull(original) else spoken
        info.text = SpannableString(accessibilityText).apply {
            for (span in languages) {
                val start = directions.layoutOffset(span.start).coerceAtMost(length)
                val end = directions.layoutOffset(span.end).coerceAtMost(length)
                if (start < end) setSpan(LocaleSpan(span.locale), start, end, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
        }
    }

    fun setSourceText(content: CharSequence) {
        sourceText = content
        setText(directions.decorate(content), BufferType.SPANNABLE)
        noteAccessibilityActions.forEach { ViewCompat.removeAccessibilityAction(this, it) }
        noteAccessibilityActions.clear()
        val displayed = text as Spanned
        val notes = displayed.getSpans(0, displayed.length, InlineTextNote::class.java).distinctBy(InlineTextNote::anchor)
        hasInlineNotes = notes.isNotEmpty()
        for (note in notes) {
            val title = context.getString(R.string.annotation_open_selection_note, note.anchor.mark.quote.trim().take(80))
            val id = ViewCompat.addAccessibilityAction(this, title) { _, _ -> !hasSelection() && note.open(this) }
            if (id != View.NO_ID) noteAccessibilityActions.add(id)
        }
    }

    fun inlineNoteAt(x: Float, y: Float): InlineTextNote? {
        if (hasSelection() || !hasInlineNotes) return null
        val body = text as? Spanned ?: return null
        val layout = layout ?: return null
        val localX = x - totalPaddingLeft + scrollX
        val localY = y - totalPaddingTop + scrollY
        if (localY < 0 || localY >= layout.height || localX < 0 || localX >= layout.width) return null
        val line = layout.getLineForVertical(localY.toInt())
        if (localX < layout.getLineLeft(line) || localX >= layout.getLineRight(line)) return null
        val lineStart = layout.getLineStart(line)
        val lineEnd = layout.getLineVisibleEnd(line)
        return body.getSpans(lineStart, lineEnd, InlineTextNote::class.java).firstOrNull { note ->
            val start = maxOf(lineStart, body.getSpanStart(note))
            val end = minOf(lineEnd, body.getSpanEnd(note))
            if (start >= end) return@firstOrNull false
            notePath.reset()
            layout.getSelectionPath(start, end, notePath)
            Region().apply { setPath(notePath, Region(0, layout.getLineTop(line), layout.width, layout.getLineBottom(line))) }
                .contains(floor(localX).toInt(), floor(localY).toInt())
        }
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        if (!hasInlineNotes) return
        val body = text as? Spanned ?: return
        val layout = layout ?: return
        val density = resources.displayMetrics.density
        notePaint.color = currentTextColor
        for (note in body.getSpans(0, body.length, InlineTextNote::class.java)) {
            if (!note.anchor.mark.noteOnly) continue
            val start = body.getSpanStart(note)
            val line = layout.getLineForOffset(start)
            val end = minOf(body.getSpanEnd(note), layout.getLineVisibleEnd(line))
            if (end <= start) continue
            val markerEnd = Character.offsetByCodePoints(body, start, minOf(3, Character.codePointCount(body, start, end)))
            notePath.reset()
            layout.getSelectionPath(start, markerEnd, notePath)
            notePath.computeBounds(noteBounds, true)
            val y = totalPaddingTop + layout.getLineBottom(line) - density
            val rtl = layout.isRtlCharAt(start)
            for (index in 0..2) {
                val distance = (1 + index * 3) * density
                if (distance + density <= noteBounds.width()) {
                    val x = if (rtl) noteBounds.right - distance else noteBounds.left + distance
                    canvas.drawCircle(totalPaddingLeft + x, y, 0.8f * density, notePaint)
                }
            }
        }
    }

    override fun onTextContextMenuItem(id: Int): Boolean {
        if (directions.isEmpty || (id != android.R.id.copy && id != android.R.id.shareText)) {
            return super.onTextContextMenuItem(id)
        }
        val displayed = text as? Spannable ?: return super.onTextContextMenuItem(id)
        val start = minOf(selectionStart, selectionEnd)
        val end = maxOf(selectionStart, selectionEnd)
        if (start < 0 || end > displayed.length) return super.onTextContextMenuItem(id)
        val lower = sourceOffset(start)
        val upper = sourceOffset(end)
        if (lower >= upper) return true
        val firstCharacter = layoutOffset(lower)
        if (end - firstCharacter == upper - lower) {
            if (firstCharacter != start) Selection.setSelection(displayed, firstCharacter, end)
            return super.onTextContextMenuItem(id)
        }

        val selected = sourceText.subSequence(lower, upper)
        if (id == android.R.id.copy) {
            val copied = runCatching {
                context.getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText(null, selected))
            }.isSuccess
            if (!copied) {
                Toast.makeText(context, R.string.copy_selection_failed, Toast.LENGTH_SHORT).show()
                return true
            }
        } else {
            val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, selected.toString())
            context.startActivity(Intent.createChooser(send, null))
        }
        finishSelection()
        return true
    }
}
