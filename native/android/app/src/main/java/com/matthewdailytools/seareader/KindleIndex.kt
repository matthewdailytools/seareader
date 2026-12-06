package com.matthewdailytools.seareader

import java.nio.ByteBuffer
import java.nio.charset.Charset

internal object KindleIndex {
    private data class Field(val tag: Int, val size: Int, val mask: Int, val nextControl: Boolean)
    data class Entry(val key: String, val values: Map<Int, List<Int>>) {
        fun value(tag: Int, index: Int = 0): Int =
            values[tag]?.getOrNull(index) ?: error("KF8 索引缺少必要字段")
    }

    data class Navigation(val title: String, val position: Int, val depth: Int, val fragment: Int? = null)

    fun navigation(number: Int, charset: Charset, record: (Int) -> ByteArray, kf8: Boolean = false): List<Navigation> {
        val entries = entries(number, record)
        val header = record(number)
        require(header.size >= 56) { "Kindle 目录索引头不完整" }
        val fields = ByteBuffer.wrap(header)
        val first = number + 1 + fields.getInt(24)
        val count = fields.getInt(52)
        require(count in 0..256) { "Kindle 目录名称记录数无效" }
        val labels = mutableMapOf<Int, String>()
        for (section in 0 until count) {
            val data = record(first + section)
            require(data.size <= 65_536) { "Kindle 目录名称记录过大" }
            var cursor = 0
            while (cursor < data.size && data[cursor] != 0.toByte()) {
                val key = cursor + section * 65_536
                var length = 0
                var bytes = 0
                do {
                    require(cursor < data.size && bytes++ < 3) { "Kindle 目录名称长度无效" }
                    val value = data.unsigned(cursor++)
                    length = (length shl 7) or (value and 127)
                } while (value < 128)
                require(length in 0..(data.size - cursor)) { "Kindle 目录名称不完整" }
                labels[key] = String(data, cursor, length, charset)
                cursor += length
            }
        }
        return entries.mapNotNull { entry ->
            val name = labels[entry.values[3]?.firstOrNull()] ?: return@mapNotNull null
            val target = entry.values[6].takeIf { kf8 && it?.size == 2 }
            val position = target?.get(1) ?: entry.values[1]?.firstOrNull() ?: return@mapNotNull null
            Navigation(name, position, entry.values[4]?.firstOrNull()?.coerceAtMost(6) ?: 0, target?.first())
        }
    }

    fun characterOffsets(entries: List<Navigation>, payload: ByteArray, encoding: Charset,
                                  markup: String): List<Navigation> {
        if (entries.isEmpty()) return emptyList()
        var previousByte = 0
        var previousChar = 0
        val bom = if (encoding == Charsets.UTF_8 && payload.size >= 3 &&
            payload[0] == 0xEF.toByte() && payload[1] == 0xBB.toByte() && payload[2] == 0xBF.toByte()) 1 else 0
        return entries.filter { it.position in payload.indices }.sortedBy { it.position }.mapNotNull { entry ->
            val byte = entry.position
            if (encoding == Charsets.UTF_8 && payload[byte].toInt() and 0xC0 == 0x80) return@mapNotNull null
            previousChar += String(payload, previousByte, byte - previousByte, encoding).length
            previousByte = byte
            val character = (previousChar - bom).coerceAtLeast(0)
            entry.copy(position = character).takeIf { character <= markup.length }
        }
    }

    fun entries(number: Int, record: (Int) -> ByteArray): List<Entry> {
        val header = record(number)
        require(header.size >= 28 && header.hasMarker(0, "INDX")) { "KF8 索引头无效" }
        val words = ByteBuffer.wrap(header)
        val tagStart = words.getInt(4)
        val count = words.getInt(24)
        require(tagStart in 28..(header.size - 12) && header.hasMarker(tagStart, "TAGX") && count in 1..512) {
            "KF8 字段表无效"
        }
        val length = words.getInt(tagStart + 4)
        val controls = words.getInt(tagStart + 8)
        require(length in 16..(header.size - tagStart) && length % 4 == 0 && controls in 1..32) {
            "KF8 字段表长度无效"
        }
        val fields = (tagStart + 12 until tagStart + length step 4).map { i ->
            Field(header.unsigned(i), header.unsigned(i + 1), header.unsigned(i + 2), header.unsigned(i + 3) == 1)
        }
        val entries = mutableListOf<Entry>()
        for (step in 1..count) {
            val section = record(number + step)
            require(section.size >= 28 && section.hasMarker(0, "INDX")) { "KF8 目录记录无效" }
            val sectionWords = ByteBuffer.wrap(section)
            val table = sectionWords.getInt(20)
            val rows = sectionWords.getInt(24)
            require(table in 28..(section.size - 4) && section.hasMarker(table, "IDXT") &&
                rows in 0..(minOf(20_000 - entries.size, (section.size - table - 4) / 2))) {
                "KF8 目录位置表无效"
            }
            val offsets = IntArray(rows + 1) { row ->
                if (row == rows) table else sectionWords.getShort(table + 4 + row * 2).toInt() and 0xffff
            }
            for (row in 0 until rows) {
                val start = offsets[row]
                val end = offsets[row + 1]
                require(start in 28 until end && end <= table) { "KF8 目录条目范围无效" }
                val keyEnd = start + 1 + section.unsigned(start)
                require(keyEnd + controls <= end) { "KF8 目录条目不完整" }
                val key = String(section, start + 1, keyEnd - start - 1, Charsets.US_ASCII)
                entries.add(Entry(key, values(section, keyEnd, end, controls, fields)))
            }
        }
        return entries
    }

    private fun values(data: ByteArray, start: Int, end: Int, controls: Int, fields: List<Field>): Map<Int, List<Int>> {
        data class ValueLength(val field: Field, val length: Int, val usesBytes: Boolean)
        var cursor = start + controls
        fun readNumber(limit: Int): Int {
            var result = 0L
            repeat(5) {
                require(cursor < limit) { "KF8 目录数值不完整" }
                val next = data.unsigned(cursor++)
                result = (result shl 7) or (next and 127).toLong()
                require(result <= Int.MAX_VALUE) { "KF8 目录数值超限" }
                if (next >= 128) return result.toInt()
            }
            error("KF8 目录数值无效")
        }

        var control = 0
        val lengths = mutableListOf<ValueLength>()
        for (field in fields) {
            if (field.nextControl) {
                control++
                continue
            }
            require(control < controls && field.mask != 0 && field.size in 1..32) { "KF8 目录字段无效" }
            val selected = data.unsigned(start + control) and field.mask
            if (selected == 0) continue
            val variable = selected == field.mask && Integer.bitCount(field.mask) > 1
            val length = if (variable) readNumber(end) else
                (selected ushr Integer.numberOfTrailingZeros(field.mask)) * field.size
            lengths.add(ValueLength(field, length, variable))
        }
        return lengths.associate { value ->
            require(value.length <= end - cursor) { "KF8 目录字段长度无效" }
            val numbers = if (value.usesBytes) {
                val limit = cursor + value.length
                buildList { while (cursor < limit) add(readNumber(limit)) }
            } else List(value.length) { readNumber(end) }
            value.field.tag to numbers
        }
    }

    private fun ByteArray.hasMarker(offset: Int, marker: String): Boolean =
        offset in 0..(size - marker.length) && marker.indices.all { unsigned(offset + it) == marker[it].code }

    private fun ByteArray.unsigned(index: Int) = this[index].toInt() and 255
}
