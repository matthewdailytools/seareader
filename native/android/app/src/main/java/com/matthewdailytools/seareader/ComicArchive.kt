package com.matthewdailytools.seareader

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.util.Xml
import org.xmlpull.v1.XmlPullParser
import java.io.File
import java.io.InputStream
import java.util.Locale
import java.util.zip.ZipEntry
import java.util.zip.ZipFile

internal class ComicArchive private constructor(
    private val archive: ZipFile,
    private val images: List<ZipEntry>,
    override val title: String?,
    override val author: String
) : NativeDocument("CBZ") {
    override val pageCount = images.size

    override fun render(page: Int, width: Int): Bitmap {
        val image = images[page]
        val bounds = dimensions(archive, image)
        val target = width.coerceIn(1, 4096)
        val ratio = maxOf(bounds.outWidth / target, bounds.outHeight / 4096, 1)
        val options = BitmapFactory.Options().apply { inSampleSize = Integer.highestOneBit(ratio) }
        val bitmap = archive.getInputStream(image).use { BitmapFactory.decodeStream(it, null, options) }
            ?: error("漫画第 ${page + 1} 页无法解码")
        return archive.getInputStream(image).use { bitmap.orientFromExif(it) }
    }

    override fun close() = archive.close()

    companion object {
        private val extensions = setOf("png", "jpg", "jpeg", "webp", "gif", "bmp")
        private val digits = Regex("[0-9]+")

        fun open(file: File): ComicArchive {
            val archive = ZipFile(file)
            try {
                val pages = archive.entries().asSequence().filter {
                    !it.isDirectory && !it.name.startsWith("__MACOSX/") &&
                        it.name.substringAfterLast('/').substringAfterLast('.', "").lowercase(Locale.ROOT) in extensions
                }.take(10_001).toList()
                if (pages.isEmpty()) throw DocumentReadFailure(R.string.document_empty)
                if (pages.size > 10_000) throw DocumentReadFailure(R.string.archive_limit)
                require(pages.distinctBy { it.name }.size == pages.size) { "漫画页文件名重复" }
                val sorted = pages.sortedWith(compareBy<ZipEntry> { naturalOrder(it.name) }.thenBy { it.name })
                dimensions(archive, sorted.first())
                val (title, writer) = metadata(archive)
                return ComicArchive(archive, sorted, title, writer)
            } catch (error: Exception) {
                archive.close()
                throw error
            }
        }

        private fun naturalOrder(name: String): String = digits.replace(name.lowercase(Locale.ROOT)) { token ->
            val number = token.value.trimStart('0').ifEmpty { "0" }
            number.length.toString().padStart(5, '0') + number
        }

        private fun dimensions(archive: ZipFile, image: ZipEntry): BitmapFactory.Options {
            require(image.size in 1..(32L * 1024 * 1024)) { "漫画图片超过读取上限" }
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            archive.getInputStream(image).use { BitmapFactory.decodeStream(it, null, bounds) }
            require(bounds.outWidth in 1..32_000 && bounds.outHeight in 1..32_000 &&
                bounds.outWidth.toLong() * bounds.outHeight <= 64_000_000) { "漫画图片尺寸无效或过大" }
            return bounds
        }

        private fun metadata(archive: ZipFile): Pair<String?, String> {
            val entry = archive.getEntry("ComicInfo.xml") ?: return null to ""
            if (entry.size !in 1..262_144) return null to ""
            var title: String? = null
            var writer = ""
            runCatching {
                val parser = Xml.newPullParser().apply {
                    setFeature(XmlPullParser.FEATURE_PROCESS_DOCDECL, false)
                    setInput(archive.readEntry(entry.name, 262_144).inputStream(), null)
                }
                while (parser.next() != XmlPullParser.END_DOCUMENT) {
                    if (parser.eventType != XmlPullParser.START_TAG) continue
                    when (parser.name) {
                        "Title" -> if (title == null) title = parser.nextText().trim().ifBlank { null }
                        "Writer" -> if (writer.isEmpty()) writer = parser.nextText().trim()
                    }
                }
            }
            return title to writer
        }
    }
}

internal fun Bitmap.orientFromExif(input: InputStream): Bitmap {
    val orientation = runCatching {
        ExifInterface(input).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
    }.getOrDefault(ExifInterface.ORIENTATION_NORMAL)
    val matrix = Matrix()
    when (orientation) {
        ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matrix.setScale(-1f, 1f)
        ExifInterface.ORIENTATION_ROTATE_180 -> matrix.setRotate(180f)
        ExifInterface.ORIENTATION_FLIP_VERTICAL -> matrix.setScale(1f, -1f)
        ExifInterface.ORIENTATION_TRANSPOSE -> { matrix.setRotate(90f); matrix.postScale(-1f, 1f) }
        ExifInterface.ORIENTATION_ROTATE_90 -> matrix.setRotate(90f)
        ExifInterface.ORIENTATION_TRANSVERSE -> { matrix.setRotate(270f); matrix.postScale(-1f, 1f) }
        ExifInterface.ORIENTATION_ROTATE_270 -> matrix.setRotate(270f)
        else -> return this
    }
    return Bitmap.createBitmap(this, 0, 0, width, height, matrix, true).also {
        if (it !== this) recycle()
    }
}
