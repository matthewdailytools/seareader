package com.matthewdailytools.seareader

import android.graphics.BitmapFactory
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.charset.Charset
import kotlin.math.min

internal object KindleDocument {
    private const val DIRECTORY = 78
    private const val MAX_SOURCE = 256L * 1024 * 1024
    private const val MAX_TEXT = 128 * 1024 * 1024
    private const val HUFF_CDIC = 0x4448

    fun open(
        file: File, preferLegacyRendition: Boolean, pdfCache: File?,
        openPdf: (File, String?) -> NativeDocument
    ): NativeDocument =
        RandomAccessFile(file, "r").use { source ->
            val offsets = recordOffsets(source)
            val count = offsets.lastIndex
            source.seek(0)
            val titleBytes = ByteArray(32).also(source::readFully)
            val directoryTitle = titleBytes.takeWhile { it != 0.toByte() }.toByteArray().toString(Charsets.UTF_8).trim().ifBlank { null }
            val (headerIndex, header) = selectRendition(source, offsets, preferLegacyRendition)
            val renditionRecords = count - headerIndex
            val fields = ByteBuffer.wrap(header)
            val compression = fields.getShort(0).toInt() and 0xffff
            val length = fields.getInt(4)
            val textRecords = fields.getShort(8).toInt() and 0xffff
            val recordSize = fields.getShort(10).toInt() and 0xffff
            if (compression != 1 && compression != 2 && compression != HUFF_CDIC) throw DocumentReadFailure(R.string.kindle_compression)
            require(textRecords in 1 until renditionRecords && length in 1..MAX_TEXT &&
                length <= textRecords.toLong() * maxOf(recordSize, 4096)) { "Kindle 正文记录无效" }

            val hasMobi = isMobi(header)
            val version = if (hasMobi) fields.getInt(36) else 0
            val mobiLength = if (hasMobi) fields.getInt(20) else 0
            if (version > 8) throw DocumentReadFailure(R.string.kindle_version)
            val encoding = when (if (hasMobi) fields.getInt(28) else 1252) {
                1252 -> Charset.forName("windows-1252")
                65001 -> Charsets.UTF_8
                else -> throw DocumentReadFailure(R.string.kindle_encoding)
            }
            val extraFlags = if (mobiLength >= 0xe4 && version >= 5 && header.size >= 0xf4) {
                fields.getShort(0xf2).toInt() and 0xffff
            } else 0
            fun loadAuxiliary(index: Int): ByteArray {
                require(index in (textRecords + 1) until renditionRecords) { "Kindle 辅助记录索引无效" }
                val absolute = headerIndex + index
                val bytes = offsets[absolute + 1] - offsets[absolute]
                require(bytes in 1..(4L * 1024 * 1024)) { "Kindle 辅助记录过大" }
                source.seek(offsets[absolute])
                return ByteArray(bytes.toInt()).also(source::readFully)
            }
            val huff = if (compression == HUFF_CDIC) {
                require(hasMobi && header.size >= 0x78) { "Kindle 缺少 HUFF/CDIC 目录" }
                val first = fields.getInt(0x70)
                val records = fields.getInt(0x74)
                require(first in (textRecords + 1) until renditionRecords && records in 2..minOf(512, renditionRecords - first)) {
                    "Kindle HUFF/CDIC 目录无效"
                }
                val encoded = ArrayList<ByteArray>(records - 1)
                var dictionaryBytes = 0L
                for (index in first + 1 until first + records) {
                    val table = loadAuxiliary(index)
                    dictionaryBytes += table.size
                    require(dictionaryBytes <= 32L * 1024 * 1024) { "Kindle CDIC 词典超过读取上限" }
                    encoded.add(table)
                }
                KindleHuff(loadAuxiliary(first), encoded)
            } else null
            val payload = ByteArray(length)
            var written = 0
            for (index in (headerIndex + 1)..(headerIndex + textRecords)) {
                source.seek(offsets[index])
                val recordBytes = offsets[index + 1] - offsets[index]
                require(recordBytes in 1..(1024L * 1024)) { "Kindle 正文记录过大" }
                val record = ByteArray(recordBytes.toInt()).also(source::readFully)
                val end = trimTrailers(record, extraFlags)
                written = if (compression == 1) {
                    val bytes = min(length - written, end)
                    record.copyInto(payload, written, endIndex = bytes)
                    written + bytes
                } else if (huff != null) {
                    huff.expand(record, end, payload, written)
                } else {
                    unpackPalmDoc(record, end, payload, written)
                }
                if (written == length) break
            }
            require(written == length) { "Kindle 正文不完整" }
            val root = if (headerIndex == 0) header else readHeader(source, offsets, 0)
            val imageBase = firstImageRecord(root, 0, count) ?: firstImageRecord(header, headerIndex, count)
            val images = mutableMapOf<String, ByteArray>()
            val visitedImages = mutableSetOf<Int>()
            var imageBytes = 0L
            fun imageResource(number: Int): String? {
                val base = imageBase ?: return null
                if (number !in 1..(count - base)) return null
                val record = base + number - 1
                val key = "kindle-image-$record"
                if (key in images) return key
                if (!visitedImages.add(record)) return null
                val size = offsets[record + 1] - offsets[record]
                if (size !in 1..(6L * 1024 * 1024) || imageBytes + size > 48L * 1024 * 1024) return null
                source.seek(offsets[record])
                val data = ByteArray(size.toInt()).also(source::readFully)
                val dimensions = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(data, 0, data.size, dimensions)
                if (dimensions.outWidth < 1 || dimensions.outHeight < 1) return null
                images[key] = data
                imageBytes += size
                return key
            }
            if (version == 8) {
                val (title, author) = metadata(header, fields, mobiLength, encoding)
                val parts = Kf8Text.reassemble(payload, header, encoding, ::loadAuxiliary)
                return@use StructuredDocument.openKf8(parts, title ?: directoryTitle, author, images, ::imageResource)
            }
            if (payload.size < 4 || String(payload, 0, 4, Charsets.US_ASCII) != "%MOP") {
                require(hasMobi) { "当前 Kindle 文件缺少可读的 MOBI 正文" }
                val (title, author) = metadata(header, fields, mobiLength, encoding)
                val markup = encoding.newDecoder().decode(ByteBuffer.wrap(payload)).toString().removePrefix("\uFEFF")
                val entries = if (mobiLength >= 0xe8 && header.size >= 0xf8) {
                    val number = fields.getInt(0xf4)
                    if (number >= 0) runCatching {
                        KindleIndex.navigation(number, encoding, ::loadAuxiliary)
                    }.getOrDefault(emptyList()) else emptyList()
                } else emptyList()
                val nav = KindleIndex.characterOffsets(entries, payload, encoding, markup)
                return@use requireNotNull(StructuredDocument.openIndexedMobi(markup, title ?: directoryTitle, author, nav, images, ::imageResource)) {
                    "当前 Kindle 文件的正文格式无法读取"
                }
            }
            val title = directoryTitle
            val (offset, bytes) = pdfSection(payload)
            val temporary = File.createTempFile("kindle-replica-", ".pdf", pdfCache ?: file.parentFile)
            try {
                temporary.outputStream().use { it.write(payload, offset, bytes) }
                openPdf(temporary, title)
            } catch (error: Throwable) {
                temporary.delete()
                throw error
            }
        }

    fun coverThumbnail(file: File, preferLegacyRendition: Boolean): android.graphics.Bitmap? =
        RandomAccessFile(file, "r").use { source ->
            val offsets = recordOffsets(source)
            val (headerIndex, header) = selectRendition(source, offsets, preferLegacyRendition)
            val root = if (headerIndex == 0) header else readHeader(source, offsets, 0)
            val first = firstImageRecord(root, 0, offsets.lastIndex)
                ?: firstImageRecord(header, headerIndex, offsets.lastIndex) ?: return@use null
            val relative = exthNumber(header, 201)?.takeIf { it >= 0 }
                ?: exthNumber(root, 201)?.takeIf { it >= 0 } ?: return@use null
            if (relative >= offsets.lastIndex - first) return@use null
            val target = first + relative
            val bytes = offsets[target + 1] - offsets[target]
            if (bytes !in 1..(6L * 1024 * 1024)) return@use null
            source.seek(offsets[target])
            decodeCoverThumbnail(ByteArray(bytes.toInt()).also(source::readFully))
        }

    private fun firstImageRecord(header: ByteArray, index: Int, recordCount: Int): Int? {
        if (!isMobi(header) || header.size < 112) return null
        val fields = ByteBuffer.wrap(header)
        val relative = fields.getInt(108)
        val textRecords = fields.getShort(8).toInt() and 0xffff
        return relative.takeIf { it > textRecords && it < recordCount - index }?.plus(index)
    }

    private fun recordOffsets(source: RandomAccessFile): LongArray {
        val size = source.length()
        require(size in DIRECTORY.toLong()..MAX_SOURCE) { "Kindle 文件大小无效" }
        source.seek(60)
        if (String(ByteArray(8).also(source::readFully), Charsets.US_ASCII) != "BOOKMOBI") {
            throw DocumentReadFailure(R.string.kindle_invalid_directory)
        }
        source.seek(76)
        val count = source.readUnsignedShort()
        val directoryEnd = DIRECTORY + count * 8L
        if (count < 2 || directoryEnd > size) throw DocumentReadFailure(R.string.kindle_invalid_directory)
        val offsets = LongArray(count + 1)
        for (index in 0 until count) {
            val offset = source.readInt().toLong() and 0xffffffffL
            if (offset !in directoryEnd until size || index > 0 && offset <= offsets[index - 1]) {
                throw DocumentReadFailure(R.string.kindle_invalid_directory)
            }
            offsets[index] = offset
            source.skipBytes(4)
        }
        offsets[count] = size
        return offsets
    }

    private fun readHeader(source: RandomAccessFile, offsets: LongArray, index: Int): ByteArray {
        val bytes = offsets[index + 1] - offsets[index]
        require(bytes in 16..(4L * 1024 * 1024)) { "Kindle 记录头不完整或过大" }
        source.seek(offsets[index])
        val header = ByteArray(bytes.toInt()).also(source::readFully)
        if (ByteBuffer.wrap(header).getShort(12).toInt() != 0) {
            throw DocumentReadFailure(R.string.kindle_drm)
        }
        return header
    }

    private fun selectRendition(source: RandomAccessFile, offsets: LongArray,
                                preferLegacyRendition: Boolean): Pair<Int, ByteArray> {
        val root = readHeader(source, offsets, 0)
        val fields = ByteBuffer.wrap(root)
        val rootRecords = fields.getShort(8).toInt() and 0xffff
        require(rootRecords in 1 until offsets.lastIndex) { "Kindle 正文记录无效" }
        if (preferLegacyRendition || !isMobi(root) || fields.getInt(36) >= 8) return 0 to root
        val secondary = exthNumber(root, 121) ?: return 0 to root
        if (secondary !in (rootRecords + 2) until offsets.lastIndex ||
            offsets[secondary] - offsets[secondary - 1] < 8) return 0 to root
        source.seek(offsets[secondary - 1])
        val boundary = ByteArray(8).also(source::readFully)
        if (String(boundary, Charsets.US_ASCII) != "BOUNDARY") return 0 to root
        val candidate = readHeader(source, offsets, secondary)
        return if (isMobi(candidate) && ByteBuffer.wrap(candidate).getInt(36) == 8) secondary to candidate else 0 to root
    }

    private fun isMobi(header: ByteArray): Boolean =
        header.size >= 40 && String(header, 16, 4, Charsets.US_ASCII) == "MOBI"

    private fun exthNumber(header: ByteArray, wanted: Int): Int? {
        if (!isMobi(header)) return null
        val fields = ByteBuffer.wrap(header)
        val mobiLength = fields.getInt(20)
        if (mobiLength !in 24..(header.size - 28)) return null
        val exth = 16 + mobiLength
        if (String(header, exth, 4, Charsets.US_ASCII) != "EXTH") return null
        val length = fields.getInt(exth + 4)
        if (length !in 12..(header.size - exth)) return null
        val end = exth + length
        var cursor = exth + 12
        repeat(fields.getInt(exth + 8).coerceAtLeast(0)) {
            if (cursor + 8 > end) return null
            val tag = fields.getInt(cursor)
            val size = fields.getInt(cursor + 4)
            if (size !in 8..(end - cursor)) return null
            if (tag == wanted && size in 9..12) {
                var number = 0
                for (index in cursor + 8 until cursor + size) number = (number shl 8) or (header[index].toInt() and 0xff)
                return number
            }
            cursor += size
        }
        return null
    }

    private fun trimTrailers(record: ByteArray, flags: Int): Int {
        var end = record.size
        repeat(Integer.bitCount(flags ushr 1)) {
            var length = 0
            for (index in maxOf(0, end - 4) until end) {
                val byte = record[index].toInt() and 0xff
                if (byte and 0x80 != 0) length = 0
                length = (length shl 7) or (byte and 0x7f)
            }
            require(length in 1..end) { "Kindle 记录尾部数据无效" }
            end -= length
        }
        if (flags and 1 != 0) {
            require(end > 0) { "Kindle 字符尾部无效" }
            end -= (record[end - 1].toInt() and 3) + 1
        }
        require(end >= 0) { "Kindle 记录尾部数据无效" }
        return end
    }

    private fun unpackPalmDoc(record: ByteArray, end: Int, output: ByteArray, start: Int): Int {
        var input = 0
        var target = start
        while (input < end) {
            val token = record[input++].toInt() and 0xff
            when (token) {
                in 1..8 -> {
                    require(input + token <= end && target + token <= output.size) { "Kindle 压缩正文不完整" }
                    record.copyInto(output, target, input, input + token)
                    input += token
                    target += token
                }
                in 0..127 -> {
                    require(target < output.size) { "Kindle 正文超出声明长度" }
                    output[target++] = token.toByte()
                }
                in 128..191 -> {
                    require(input < end) { "Kindle 压缩记录缺少回溯距离" }
                    val pair = (token shl 8) or (record[input++].toInt() and 0xff)
                    val distance = (pair ushr 3) and 0x7ff
                    val length = (pair and 7) + 3
                    require(distance in 1..(target - start) && target + length <= output.size) {
                        "Kindle 压缩记录的回溯距离或长度无效"
                    }
                    repeat(length) {
                        output[target] = output[target - distance]
                        target++
                    }
                }
                else -> {
                    require(target + 2 <= output.size) { "Kindle 正文超出声明长度" }
                    output[target++] = ' '.code.toByte()
                    output[target++] = (token xor 0x80).toByte()
                }
            }
        }
        return target
    }

    private fun metadata(header: ByteArray, fields: ByteBuffer, mobiLength: Int, encoding: Charset): Pair<String?, String> {
        fun decode(offset: Int, length: Int): String? =
            if (offset >= 0 && length > 0 && offset.toLong() + length <= header.size) {
                String(header, offset, length, encoding).trim().ifBlank { null }
            } else null
        var title = if (header.size >= 92) decode(fields.getInt(84), fields.getInt(88)) else null
        var author = ""
        if (mobiLength !in 24..(header.size - 28)) return title to author
        val exth = 16 + mobiLength
        if (String(header, exth, 4, Charsets.US_ASCII) != "EXTH") return title to author
        val length = fields.getInt(exth + 4)
        if (length !in 12..(header.size - exth)) return title to author
        val end = exth + length
        var record = exth + 12
        for (index in 0 until fields.getInt(exth + 8)) {
            if (record + 8 > end) break
            val type = fields.getInt(record)
            val size = fields.getInt(record + 4)
            if (size !in 8..(end - record)) break
            if (type == 100 && author.isEmpty()) author = decode(record + 8, size - 8).orEmpty()
            if (type == 503) title = decode(record + 8, size - 8) ?: title
            record += size
        }
        return title to author
    }

    private fun pdfSection(payload: ByteArray): Pair<Int, Int> {
        require(payload.size >= 12 && String(payload, 0, 4, Charsets.US_ASCII) == "%MOP") {
            "当前 Kindle 文件没有可读取的 Print Replica 原稿"
        }
        val table = ByteBuffer.wrap(payload).apply { position(4) }
        require(table.int == 1) { "Kindle Print Replica 含有无效或多个正文表" }
        val count = table.int
        require(count in 1..4096 && 12 + count * 8 <= payload.size) { "Kindle 原稿正文表无效" }
        val tableEnd = 12 + count * 8
        val ranges = List(count) {
            val offset = table.int
            val size = table.int
            require(offset >= tableEnd && size > 0 && offset.toLong() + size <= payload.size) {
                "Kindle 原稿正文段无效"
            }
            offset to size
        }
        var end = tableEnd
        for ((offset, size) in ranges.sortedBy { it.first }) {
            require(offset >= end) { "Kindle 原稿正文段重叠" }
            end = offset + size
        }
        fun hasPdf(section: Pair<Int, Int>): Boolean {
            val (offset, size) = section
            val header = String(payload, offset, min(size, 1024), Charsets.US_ASCII)
            return PDF_HEADER.containsMatchIn(header)
        }
        require(hasPdf(ranges.first()) && ranges.drop(1).none(::hasPdf)) { "Kindle 原稿缺少唯一的主 PDF" }
        return ranges.first()
    }

    private val PDF_HEADER = Regex("%PDF-[12]\\.[0-9]")
}
