package com.matthewdailytools.seareader

import java.nio.ByteBuffer
import java.nio.charset.Charset

internal object Kf8Text {
    data class Part(val markup: String, val navigation: List<KindleIndex.Navigation>, val stylesheets: List<String>)


    fun reassemble(
        payload: ByteArray,
        header: ByteArray,
        charset: Charset,
        record: (Int) -> ByteArray
    ): Sequence<Part> {
        val fields = ByteBuffer.wrap(header)
        require(header.size >= 0x100 && fields.getInt(20) >= 0xf0) { "KF8 文件头不完整" }
        val flow = if (fields.getInt(0xc4) > 1) record(fields.getInt(0xc0)) else null
        val flowFields = flow?.let { ByteBuffer.wrap(it) }
        val bodyEnd = if (flow != null && flowFields != null) {
            require(flow.hasMarker(0, "FDST") && flow.size >= 20) { "KF8 正文流表无效" }
            val map = flowFields
            val start = map.getInt(12)
            val end = map.getInt(16)
            require(start == 0 && end in 1..payload.size) { "KF8 正文流范围无效" }
            end
        } else payload.size

        fun stylesheet(index: Int): String? {
            val map = flowFields ?: return null
            if (index <= 0 || index >= minOf(map.getInt(8), (map.limit() - 12) / 8)) return null
            val start = map.getInt(12 + index * 8)
            val end = map.getInt(16 + index * 8)
            if (start < bodyEnd || end <= start || end > payload.size || end - start > 1024 * 1024) return null
            return charset.decode(ByteBuffer.wrap(payload, start, end - start)).toString()
        }

        val skeletons = KindleIndex.entries(fields.getInt(0xfc), record)
        val fragmentIndex = fields.getInt(0xf8)
        val fragments = if (fragmentIndex < 0) emptyList() else KindleIndex.entries(fragmentIndex, record)
        require(skeletons.isNotEmpty()) { "KF8 文件没有可读取的正文骨架" }
        val navigation = fields.getInt(0xf4).takeIf { it >= 0 }?.let { index ->
            runCatching { KindleIndex.navigation(index, charset, record, kf8 = true) }.getOrDefault(emptyList())
        }.orEmpty()
        val byFragment = navigation.filter { it.fragment?.let { id -> id in fragments.indices } == true }.groupBy { it.fragment }
        val byPosition = navigation.filter { it.fragment == null }.sortedBy { it.position }
        return sequence {
            var fragmentIndexInTable = 0
            var previousEnd = 0
            var copied = 0L
            var positionEntry = 0
            for ((partIndex, skeleton) in skeletons.withIndex()) {
                val start = skeleton.value(6)
                val size = skeleton.value(6, 1)
                require(start >= previousEnd && size in 1..(bodyEnd - start)) { "KF8 正文骨架范围无效" }
                var source = start + size
                var part = payload.copyOfRange(start, source)
                val count = skeleton.value(1)
                require(count <= fragments.size - fragmentIndexInTable) { "KF8 片段数无效" }
                val fragmentStarts = mutableMapOf<Int, Int>()
                repeat(count) {
                    val index = fragmentIndexInTable++
                    val fragment = fragments[index]
                    val target = fragment.key.toIntOrNull()?.minus(start) ?: -1
                    val length = fragment.value(6, 1)
                    require(fragment.value(3) == partIndex && target in 0..part.size && length in 1..(bodyEnd - source)) {
                        "KF8 正文片段范围无效"
                    }
                    copied += part.size.toLong() + length
                    require(copied <= 256L * 1024 * 1024) { "KF8 正文重组超过读取上限" }
                    part = ByteArray(part.size + length).also { next ->
                        part.copyInto(next, endIndex = target)
                        payload.copyInto(next, target, source, source + length)
                        part.copyInto(next, target + length, target)
                    }
                    for (entry in fragmentStarts.entries) {
                        if (entry.value >= target) entry.setValue(entry.value + length)
                    }
                    if (index in byFragment) fragmentStarts[index] = target
                    source += length
                }
                val anchors = mutableListOf<KindleIndex.Navigation>()
                for ((fragment, at) in fragmentStarts) {
                    for (entry in byFragment[fragment].orEmpty()) {
                        if (entry.position in 0 until (part.size - at)) {
                            anchors.add(entry.copy(position = at + entry.position))
                        }
                    }
                }
                while (positionEntry < byPosition.size && byPosition[positionEntry].position < source) {
                    val entry = byPosition[positionEntry++]
                    if (entry.position >= start) anchors.add(entry.copy(position = entry.position - start))
                }
                previousEnd = source
                val markup = charset.newDecoder().decode(ByteBuffer.wrap(part)).toString().removePrefix("\uFEFF")
                yield(Part(markup, KindleIndex.characterOffsets(anchors, part, charset, markup), kindleStylesheets(markup, ::stylesheet)))
            }
            require(fragmentIndexInTable == fragments.size) { "KF8 正文片段数不匹配" }
        }
    }

    private fun ByteArray.hasMarker(offset: Int, marker: String): Boolean =
        offset in 0..(size - marker.length) && marker.indices.all { (this[offset + it].toInt() and 255) == marker[it].code }
}
