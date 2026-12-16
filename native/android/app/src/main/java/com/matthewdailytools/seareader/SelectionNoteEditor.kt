package com.matthewdailytools.seareader

import android.app.Activity
import android.app.AlertDialog
import android.database.sqlite.SQLiteException
import android.view.ActionMode
import android.view.Gravity
import android.view.View
import android.widget.EditText
import android.widget.Spinner

// The anchor, original version and typed input survive together. No window, WebView or
// inline refresh callback from the previous activity is reachable from this value.
internal data class SelectionNoteDraft(
    val book: Book,
    val target: SelectionAnnotation,
    val creating: Boolean = false,
    val returnToList: Boolean = false,
    val refreshSource: Boolean = true,
    val text: String = target.note,
    val style: PdfMarkStyle? = target.style.takeUnless { target.noteOnly },
    val start: Int = -1,
    val end: Int = -1
) : ReaderNoteDraft {
    override val bookId get() = book.id
}

internal class SelectionNoteEditor(
    private val activity: Activity,
    private val draft: SelectionNoteDraft,
    private val styles: Spinner,
    form: (EditText) -> View
) : ReaderNoteEditor {
    private val title = when {
        draft.creating -> R.string.annotation_add_selection_note
        draft.target is PdfHighlight -> R.string.annotation_edit
        else -> R.string.annotation_edit_note
    }
    // Selection action modes can be requested asynchronously after a restored
    // EditText has lost its window. Track the mode at its source so it cannot
    // leave a floating menu above the reader when the dialog closes.
    private var closing = false
    private var selectionMode: ActionMode? = null
    // Use the platform Material dialog's native EditText, as in ReaderTextBlock.
    @android.annotation.SuppressLint("AppCompatCustomView")
    private val field = object : EditText(activity) {
        override fun startActionMode(callback: ActionMode.Callback, type: Int): ActionMode? {
            if (closing || !isAttachedToWindow) return null
            return super.startActionMode(callback, type)?.also {
                if (type == ActionMode.TYPE_FLOATING) selectionMode = it
            }
        }
    }.apply {
        setHint(R.string.annotation_note)
        setText(draft.text)
        if (draft.start in 0..length() && draft.end in 0..length()) setSelection(draft.start, draft.end)
        minLines = 3
        gravity = Gravity.TOP or Gravity.START
    }
    private val dialog = object : AlertDialog(activity) {
        override fun onActionModeFinished(mode: ActionMode) {
            if (selectionMode === mode) selectionMode = null
            super.onActionModeFinished(mode)
        }

        override fun dismiss() {
            closing = true
            if (field.hasSelection()) field.setSelection(field.selectionEnd)
            field.clearFocus()
            selectionMode?.finish()
            selectionMode = null
            super.dismiss()
        }
    }.apply {
        setTitle(this@SelectionNoteEditor.title)
        setView(form(field))
        setButton(AlertDialog.BUTTON_NEGATIVE, activity.getString(R.string.cancel)) { _, _ -> }
        setButton(AlertDialog.BUTTON_POSITIVE, activity.getString(R.string.save)) { _, _ -> }
    }
    private var failure: AlertDialog? = null

    private val selectedStyle: PdfMarkStyle?
        get() = PdfMarkStyle.entries.getOrNull(styles.selectedItemPosition - if (draft.target.noteOnly) 1 else 0)

    override fun snapshot(): SelectionNoteDraft? = if (dialog.isShowing) {
        draft.copy(text = field.text.toString(), style = selectedStyle, start = field.selectionStart, end = field.selectionEnd)
    } else null

    fun show(library: Library, onClosed: () -> Unit, onSaved: (String, PdfMarkStyle?) -> Unit) {
        dialog.setOnDismissListener { onClosed() }
        dialog.show()
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
            val note = field.text.toString().trim()
            if (draft.creating && note.isBlank()) {
                dialog.dismiss()
                return@setOnClickListener
            }
            val style = selectedStyle.takeUnless { !draft.target.noteOnly && it == draft.target.style }
            val error = try {
                if (library.saveSelectionDraft(draft.book, draft.target, draft.creating, note, style)) null
                else R.string.annotation_page_note_changed
            } catch (_: SQLiteException) {
                R.string.annotation_save_failed
            }
            if (error == null) {
                dialog.dismiss()
                onSaved(note, style)
            } else {
                failure = AlertDialog.Builder(activity).setTitle(title)
                    .setMessage(error).setPositiveButton(R.string.ok, null).show()
            }
        }
    }

    override fun dismiss() {
        failure?.dismiss()
        dialog.dismiss()
    }
}
