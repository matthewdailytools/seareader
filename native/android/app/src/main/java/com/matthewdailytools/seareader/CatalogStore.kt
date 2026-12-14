package com.matthewdailytools.seareader

import android.content.Context
import android.util.AtomicFile
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.io.IOException
import java.net.URI
import java.security.DigestInputStream
import java.security.DigestOutputStream
import java.security.MessageDigest

/** Only subscribed URLs have offline copies. Keep the original encoding and redirect base for relative links. */
internal class CatalogStore(context: Context) {
    val subscriptions = context.getSharedPreferences("book_sources", Context.MODE_PRIVATE)
    private val directory = File(context.noBackupFilesDir, "book-sources")

    class SaveFailure(cause: Exception) : IOException(cause)
    class Opened(val catalog: Catalog, val offlineError: Exception? = null)

    fun open(uri: URI, subscribe: Boolean = false, reload: Boolean = false): Opened {
        return try {
            Opened(load(uri, subscribe, reload))
        } catch (error: Exception) {
            if (subscribe || Thread.currentThread().isInterrupted) throw error
            val previous = saved(uri.toString()) ?: throw error
            Opened(previous, error)
        }
    }

    // Refreshing the subscription list must report failures even if an old copy is readable.
    fun load(uri: URI, subscribe: Boolean = false, reload: Boolean = false): Catalog {
        val document = BookSources.fetch(uri, reload)
        val catalog = document.parse()
        val address = uri.toString()
        synchronized(lock) {
            if (Thread.currentThread().isInterrupted || !subscribe && !subscriptions.contains(address)) return catalog
            try {
                save(address, document)
            } catch (error: Exception) {
                throw SaveFailure(error)
            }
            if (subscribe || reload) subscriptions.edit().putString(address, catalog.title).apply()
        }
        return catalog
    }

    fun remove(address: String) = synchronized(lock) {
        subscriptions.edit().remove(address).apply()
        snapshot(address).delete()
    }

    fun saved(address: String): Catalog? = runCatching {
        val document = synchronized(lock) {
            if (!subscriptions.contains(address)) return null
            snapshot(address).openRead().use { stream ->
                val digest = MessageDigest.getInstance("SHA-256")
                val input = DataInputStream(DigestInputStream(stream, digest))
                require(input.readInt() == VERSION && input.readUTF() == address)
                val base = BookSources.address(input.readUTF())
                val encoding = input.readUTF().ifEmpty { null }
                val size = input.readInt()
                require(size in 1..BookSources.CATALOG_LIMIT)
                val bytes = ByteArray(size)
                input.readFully(bytes)
                val expected = digest.digest()
                val checksum = ByteArray(expected.size)
                input.readFully(checksum)
                require(input.read() == -1 && checksum.contentEquals(expected))
                BookSources.Document(bytes, base, encoding)
            }
        }
        document.parse()
    }.getOrNull()

    private fun save(address: String, document: BookSources.Document) {
        val file = snapshot(address)
        val stream = file.startWrite()
        try {
            val digest = MessageDigest.getInstance("SHA-256")
            val output = DataOutputStream(DigestOutputStream(stream, digest))
            output.writeInt(VERSION)
            output.writeUTF(address)
            output.writeUTF(document.base.toString())
            output.writeUTF(document.encoding.orEmpty())
            output.writeInt(document.bytes.size)
            output.write(document.bytes)
            output.write(digest.digest())
            output.flush()
            file.finishWrite(stream)
        } catch (error: Exception) {
            file.failWrite(stream)
            throw error
        }
    }

    private fun snapshot(address: String): AtomicFile {
        val key = MessageDigest.getInstance("SHA-256").digest(address.toByteArray()).joinToString("") { "%02x".format(it) }
        return AtomicFile(File(directory, key))
    }

    private companion object {
        const val VERSION = 1
        // Activities can overlap while a configuration change interrupts the old network request.
        val lock = Any()
    }
}
