package com.matthewdailytools.seareader

import android.app.DownloadManager
import android.content.Context
import android.os.Looper
import android.os.ParcelFileDescriptor
import java.io.File
import java.io.FileNotFoundException
import java.net.HttpURLConnection
import java.util.UUID

internal fun verifyMissingDownloadRecovery(
    context: Context, fixture: String, awaitSuccess: (SourceDownloads, Long) -> Unit
) {
    val base = BookSources.address(fixture).resolve("/faults/${UUID.randomUUID()}/")
    val url = base.resolve("swap.epub")
    val name = "Replaced download.epub"
    val db = "download-replacement-${UUID.randomUUID()}.db"
    val folder = File(context.cacheDir, db).apply { check(mkdir()) }
    val system = SourceDownloads(context)
    val ids = mutableListOf<Long>()
    try {
        val first = system.enqueue(url, name).also(ids::add)
        awaitSuccess(system, first)
        val original = system.open(first).use { it.readBytes() }

        // Keep the successful DownloadManager row, but control its backing file without
        // deleting anything in the system provider's private cache.
        val copy = File(folder, "download.epub").apply { writeBytes(original) }
        var providerError: Exception? = null
        val queue = SourceDownloads(context) { manager, id ->
            if (id == first) {
                check(Looper.myLooper() !== Looper.getMainLooper())
                providerError?.let { throw it }
                ParcelFileDescriptor.open(copy, ParcelFileDescriptor.MODE_READ_ONLY)
            } else manager.openDownloadedFile(id)
        }
        Library(context, db, File(folder, "library")).use { library ->
            val oldBook = queue.open(first).use { library.importBook(name, it) }
            check(oldBook.title == "Harbor Notes")
            library.setPosition(oldBook.id, 1)
            queue.recordImport(first, oldBook.id)
            val imported = queue.records().single { it.id == first }
            check(imported.libraryBookId == oldBook.id)
            for (error in listOf(SecurityException(), FileNotFoundException("open failed: EACCES"),
                                 FileNotFoundException("provider temporarily unavailable"))) {
                providerError = error
                check(queue.snapshot().records.single { it.id == first } == imported)
            }
            providerError = null
            check(copy.delete())
            val failed = queue.snapshot().records.single { it.id == first }
            check(failed.status == DownloadManager.STATUS_FAILED && failed.rejection == null)
            check(queue.records().single { it.id == first } == failed)
            check(system.records().single { it.id == first } == imported)
            copy.writeBytes(original)
            check(queue.snapshot().records.single { it.id == first } == imported)
            check(copy.delete())
            check(runCatching { queue.copyPreview(first, folder) }.exceptionOrNull() is FileNotFoundException)
            check(queue.records().single { it.id == first } == failed)

            val connection = base.resolve("recover").toURL().openConnection() as HttpURLConnection
            try {
                connection.requestMethod = "POST"
                check(connection.responseCode == 204)
            } finally {
                connection.disconnect()
            }
            val next = queue.retry(failed).also(ids::add)
            check(next != first)
            queue.recordImport(first, oldBook.id)
            awaitSuccess(queue, next)
            val restarted = SourceDownloads(context)
            val replacement = restarted.records().single { it.url == url }
            check(replacement.id == next && replacement.queueOrder == imported.queueOrder)
            check(replacement.libraryBookId == null && replacement.status == DownloadManager.STATUS_SUCCESSFUL)
            val preview = restarted.copyPreview(next, folder)
            check(preview.readBytes().contentEquals(url.toURL().openStream().use { it.readBytes() }))
            NativeDocument.open(preview).use { check(it.title == "Styled Footnote") }
            val newBook = restarted.open(next).use { library.importBook(name, it) }
            check(newBook.id != oldBook.id && newBook.title == "Styled Footnote")
            restarted.recordImport(next, newBook.id)
            check(queue.records().single { it.id == next }.libraryBookId == newBook.id)
            check(library.books().single { it.id == oldBook.id }.page == 1)
            check(library.file(oldBook).readBytes().contentEquals(original))
            context.getSystemService(DownloadManager::class.java).remove(next)
            check(queue.records().single { it.id == next }.status == DownloadManager.STATUS_FAILED)
            check(library.file(newBook).readBytes().contentEquals(preview.readBytes()))
        }
    } finally {
        ids.forEach(system::remove)
        context.deleteDatabase(db)
        folder.deleteRecursively()
    }
}
