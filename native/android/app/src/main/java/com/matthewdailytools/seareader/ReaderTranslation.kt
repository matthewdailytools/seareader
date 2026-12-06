package com.matthewdailytools.seareader

import com.google.android.gms.tasks.Tasks
import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.common.model.RemoteModelManager
import com.google.mlkit.nl.translate.TranslateLanguage
import com.google.mlkit.nl.translate.TranslateRemoteModel
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.TranslatorOptions
import java.util.concurrent.TimeUnit

internal object ReaderTranslation {
    const val MAX_INPUT = 8000

    enum class Language(val tag: String, val titleResource: Int) {
        CHINESE(TranslateLanguage.CHINESE, R.string.ocr_chinese),
        ENGLISH(TranslateLanguage.ENGLISH, R.string.translation_english),
        JAPANESE(TranslateLanguage.JAPANESE, R.string.ocr_japanese)
    }

    class ModelRequired : Exception()
    class InvalidInput : IllegalArgumentException()
    class SameLanguage : IllegalArgumentException()

    /** Runs on a worker thread. Existing models remain available without network access. */
    fun translate(text: String, source: Language, target: Language, allowDownload: Boolean): String {
        val input = text.trim()
        if (input.isEmpty() || input.length > MAX_INPUT) throw InvalidInput()
        if (source == target) throw SameLanguage()
        val manager = RemoteModelManager.getInstance()
        val models = listOf(source, target).filter { it != Language.ENGLISH }
            .map { TranslateRemoteModel.Builder(it.tag).build() }
        val missing = models.any { !Tasks.await(manager.isModelDownloaded(it), 10, TimeUnit.SECONDS) }
        if (missing && !allowDownload) throw ModelRequired()
        val translator = Translation.getClient(TranslatorOptions.Builder()
            .setSourceLanguage(source.tag).setTargetLanguage(target.tag).build())
        try {
            if (missing) {
                Tasks.await(translator.downloadModelIfNeeded(DownloadConditions.Builder().build()), 90, TimeUnit.SECONDS)
            }
            return Tasks.await(translator.translate(input), 20, TimeUnit.SECONDS)
        } finally { translator.close() }
    }
}
