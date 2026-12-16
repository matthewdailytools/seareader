package com.matthewdailytools.seareader

import android.app.Activity
import android.app.AlertDialog
import android.widget.EditText

// Retain only values across a configuration change. Neither the old window nor the note
// text belongs in the activity's saved-state bundle.
internal sealed interface ReaderNoteDraft {
    val bookId: String
}

internal interface ReaderNoteEditor {
    fun snapshot(): ReaderNoteDraft?
    fun dismiss()
}

internal data class PageNoteDraft(
    override val bookId: String,
    val target: PageMark,
    val creating: Boolean,
    val text: String = target.note,
    val start: Int = -1,
    val end: Int = -1
) : ReaderNoteDraft

internal class PageNoteEditor(
    private val activity: Activity,
    private val draft: PageNoteDraft
) : ReaderNoteEditor {
    private val field = EditText(activity).apply {
        setHint(R.string.annotation_page_note)
        setText(draft.text)
        if (draft.start in 0..length() && draft.end in 0..length()) setSelection(draft.start, draft.end)
    }
    private val dialog = AlertDialog.Builder(activity)
        .setTitle(if (draft.creating) R.string.annotation_add_bookmark else R.string.annotation_edit_note)
        .setView(field)
        .setNegativeButton(R.string.cancel, null)
        .setPositiveButton(R.string.save, null)
        .create()
    private var failure: AlertDialog? = null

    override fun snapshot(): PageNoteDraft? = if (dialog.isShowing) {
        draft.copy(text = field.text.toString(), start = field.selectionStart, end = field.selectionEnd)
    } else null

    fun show(library: Library, onClosed: () -> Unit, onSaved: () -> Unit) {
        dialog.setOnDismissListener { onClosed() }
        dialog.window?.setSoftInputMode(android.view.WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        // Older floating windows can stay centered partly under a tall IME.
        // Keep a scrollable multiline field and reserve room for both actions.
        if (activity.resources.configuration.fontScale >= 1.5f &&
            activity.resources.configuration.smallestScreenWidthDp < 600) {
            field.maxLines = 2
            field.isVerticalScrollBarEnabled = true
            dialog.window?.setGravity(android.view.Gravity.TOP or android.view.Gravity.CENTER_HORIZONTAL)
        }
        dialog.show()
        // A default positive listener always dismisses the dialog, even when SQLite rejects the edit.
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
            val error = try {
                if (library.savePageNote(draft.bookId, draft.target, draft.creating, field.text.toString().trim())) {
                    null
                } else R.string.annotation_page_note_changed
            } catch (_: Exception) {
                R.string.annotation_save_failed
            }
            if (error == null) {
                dialog.dismiss()
                onSaved()
            } else {
                failure = AlertDialog.Builder(activity).setTitle(R.string.annotations)
                    .setMessage(error).setPositiveButton(R.string.ok, null).show()
            }
        }
    }

    override fun dismiss() {
        failure?.dismiss()
        dialog.dismiss()
    }
}
