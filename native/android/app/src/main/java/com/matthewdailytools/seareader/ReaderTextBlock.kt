package com.matthewdailytools.seareader

import android.annotation.SuppressLint
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.text.Selection
import android.text.Spannable
import android.widget.TextView
import android.widget.Toast

// The reader uses the platform Material theme and native text selection.
@SuppressLint("AppCompatCustomView")
internal class ReaderTextBlock(context: Context, private val directions: ReaderDirectionMarks,
                               private val finishSelection: () -> Unit) : TextView(context) {
    var sourceText: CharSequence = ""
        private set

    fun sourceOffset(layoutOffset: Int): Int = directions.sourceOffset(layoutOffset)
    fun layoutOffset(sourceOffset: Int): Int = directions.layoutOffset(sourceOffset)

    fun setSourceText(content: CharSequence) {
        sourceText = content
        setText(directions.decorate(content), BufferType.SPANNABLE)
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
