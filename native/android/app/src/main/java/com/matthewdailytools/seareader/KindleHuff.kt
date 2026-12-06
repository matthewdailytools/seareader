package com.matthewdailytools.seareader

import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer

internal class KindleHuff(header: ByteArray, dictionaries: List<ByteArray>) {
    private data class Prefix(val bits: Int, val terminal: Boolean, val maximum: Long)
    private data class Phrase(val bytes: ByteArray, val literal: Boolean)

    private val prefixes: List<Prefix>
    private val minimum = LongArray(33)
    private val maximum = LongArray(33)
    private val phrases = mutableListOf<Phrase>()
    private var cachedBytes = 0L

    init {
        val fields = ByteBuffer.wrap(header)
        require(header.size >= 24 && header.startsWith("HUFF") && fields.getInt(4) == 24) {
            "Kindle HUFF 表头无效"
        }
        val fast = fields.getInt(8)
        val ranges = fields.getInt(12)
        require(fast in 24..(header.size - 1024) && ranges in 24..(header.size - 256)) {
            "Kindle HUFF 查找表范围无效"
        }
        prefixes = List(256) { i ->
            val packed = fields.getInt(fast + i * 4)
            val count = packed and 31
            val terminal = packed and 128 != 0
            require(count in 1..32 && (count > 8 || terminal)) { "Kindle HUFF 码长无效" }
            Prefix(count, terminal, ceiling((packed ushr 8).toLong(), count))
        }
        for (count in 1..32) {
            val row = ranges + (count - 1) * 8
            minimum[count] = unsigned(fields.getInt(row)) shl (32 - count)
            maximum[count] = ceiling(unsigned(fields.getInt(row + 4)), count)
        }
        var expected = 0
        var bucketBits = 0
        for (record in dictionaries) {
            val table = ByteBuffer.wrap(record)
            require(record.size >= 16 && record.startsWith("CDIC") && table.getInt(4) == 16) {
                "Kindle CDIC 词典表头无效"
            }
            val total = table.getInt(8)
            val bits = table.getInt(12)
            require(total in 1..262_144 && bits in 1..16) { "Kindle CDIC 词典大小无效" }
            if (expected == 0) {
                expected = total
                bucketBits = bits
            }
            require(total == expected && bits == bucketBits && phrases.size < expected) { "Kindle CDIC 词典记录不一致" }
            val count = minOf(1 shl bits, expected - phrases.size)
            val indexEnd = 16 + count * 2
            require(indexEnd <= record.size) { "Kindle CDIC 词典索引不完整" }
            repeat(count) { index ->
                val location = 16 + (table.getShort(16 + index * 2).toInt() and 0xffff)
                require(location in indexEnd..(record.size - 2)) { "Kindle CDIC 短语位置无效" }
                val info = table.getShort(location).toInt() and 0xffff
                val length = info and 0x7fff
                require(length <= record.size - location - 2) { "Kindle CDIC 短语不完整" }
                phrases.add(Phrase(record.copyOfRange(location + 2, location + 2 + length), info and 0x8000 != 0))
            }
        }
        require(expected > 0 && phrases.size == expected) { "Kindle CDIC 词典不完整" }
    }

    fun expand(record: ByteArray, end: Int, output: ByteArray, start: Int): Int {
        var cursor = start
        val path = mutableSetOf<Int>()
        visitCodes(record, end) { index ->
            val text = phrase(index, path)
            require(text.size <= output.size - cursor) { "Kindle HUFF 正文超出声明长度" }
            text.copyInto(output, cursor)
            cursor += text.size
        }
        return cursor
    }

    private fun phrase(index: Int, path: MutableSet<Int>): ByteArray {
        val entry = phrases[index]
        if (entry.literal) return entry.bytes
        require(path.size < 64 && path.add(index)) { "Kindle CDIC 词典含有循环或过深引用" }
        val expanded = ByteArrayOutputStream()
        visitCodes(entry.bytes, entry.bytes.size) { symbol ->
            val bytes = phrase(symbol, path)
            require(bytes.size <= 1_048_576 - expanded.size()) { "Kindle CDIC 短语解压过大" }
            expanded.write(bytes)
        }
        path.remove(index)
        val bytes = expanded.toByteArray()
        cachedBytes += bytes.size
        require(cachedBytes <= 32L * 1024 * 1024) { "Kindle CDIC 解压词典超出上限" }
        phrases[index] = Phrase(bytes, true)
        return bytes
    }

    private fun visitCodes(input: ByteArray, end: Int, use: (Int) -> Unit) {
        var position = 0
        val limit = end * 8
        while (position < limit) {
            val offset = position / 8
            var window = 0L
            for (i in offset until offset + 5) {
                window = (window shl 8) or if (i < end) (input[i].toLong() and 255) else 0
            }
            val code = (window ushr (8 - position % 8)) and 0xffffffffL
            val prefix = prefixes[(code ushr 24).toInt()]
            var bits = prefix.bits
            if (!prefix.terminal) {
                while (bits < 32 && code < minimum[bits]) bits++
                require(code >= minimum[bits]) { "Kindle HUFF 码超出词典范围" }
            }
            if (bits > limit - position) break
            val upper = if (prefix.terminal) prefix.maximum else maximum[bits]
            require(code <= upper) { "Kindle HUFF 码超出词典范围" }
            val index = (upper - code) ushr (32 - bits)
            require(index < phrases.size) { "Kindle HUFF 短语索引无效" }
            use(index.toInt())
            position += bits
        }
    }

    private fun ceiling(code: Long, bits: Int) = ((code + 1) shl (32 - bits)) - 1
    private fun unsigned(value: Int) = value.toLong() and 0xffffffffL
    private fun ByteArray.startsWith(marker: String) = marker.indices.all { this[it].toInt() == marker[it].code }
}
