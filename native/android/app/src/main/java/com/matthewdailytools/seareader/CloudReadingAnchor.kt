package com.matthewdailytools.seareader

import org.json.JSONArray
import org.json.JSONObject
import java.security.MessageDigest

internal sealed interface CloudReadingAnchor {
    val format: String
    fun json(): JSONObject
    fun key(): JSONArray
    fun resolve(document: NativeDocument): PageMark?

    data class Txt(val offset: Int, val encoding: String) : CloudReadingAnchor {
        override val format = "txt"
        override fun json() = JSONObject().put("type", format).put("offset", offset).put("encoding", encoding)
        override fun key() = JSONArray().put(format).put(offset).put(encoding)
        override fun resolve(document: NativeDocument): PageMark? {
            val documentEncoding = document.textEncoding?.let(::canonicalCloudEncoding)
            if (document.format != "TXT" || documentEncoding != encoding) return null
            if (document.plainTextSource?.getOrNull(offset)?.isLowSurrogate() == true) return null
            return document.pageAtOffset(offset)?.let { PageMark(it, "", offset) }
        }
    }

    data class Chapter(val chapter: Int, val offset: Int, val context: String?) : CloudReadingAnchor {
        override val format = "epub"
        override fun json() = JSONObject().put("type", format).put("chapter", chapter).put("offset", offset)
            .apply { if (!context.isNullOrEmpty()) put("context", context) }
        override fun key() = JSONArray().put(format).put(chapter).put(context?.takeIf(String::isNotEmpty) ?: offset)
        override fun resolve(document: NativeDocument): PageMark? {
            if (offset < 0 || chapter < 0) return null
            val epub = document as? Epub ?: return null
            if (epub.fixedSheets.isNotEmpty()) {
                return PageMark(chapter, "").takeIf { chapter in epub.fixedSheets.indices && offset == 0 && context.isNullOrEmpty() }
            }
            val first = epub.pageAtChapterStart(chapter) ?: return null
            if (offset == 0 && context.isNullOrEmpty()) return PageMark(first, "")
            val end = epub.pageAtChapterStart(chapter + 1) ?: epub.pageCount
            var remaining = offset
            if (!context.isNullOrEmpty()) {
                val chapterText = (first until end).joinToString(separator = "", transform = epub::text)
                if (!chapterText.startsWith(context, offset)) {
                    // The cloud contract permits 240 UTF-16 units. Two passages may
                    // share the entire 96-unit excerpt used for local file exchange.
                    if (context.isBlank()) return null
                    val match = chapterText.indexOf(context)
                    if (match < 0 || chapterText.indexOf(context, match + 1) >= 0) return null
                    remaining = match
                }
            }
            for (page in first until end) {
                val text = epub.text(page)
                if (remaining < text.length) return if (text[remaining].isLowSurrogate()) null else PageMark(page, "", remaining)
                remaining -= text.length
            }
            return null
        }
    }

    data class Pdf(val page: Int) : CloudReadingAnchor {
        override val format = "pdf"
        override fun json() = JSONObject().put("type", format).put("page", page)
        override fun key() = JSONArray().put(format).put(page)
        override fun resolve(document: NativeDocument): PageMark? =
            PageMark(page - 1, "").takeIf { document.format == "PDF" && page in 1..document.pageCount }
    }

    fun bookmarkId(bookId: String): String =
        sha256OfCloudString(JSONArray().put(bookId).put(cloudKeyString()).toString().replace("\\/", "/")).take(32)

    fun cloudKeyString(): String = key().toString().replace("\\/", "/")

    companion object {
        fun parse(value: JSONObject): CloudReadingAnchor? = runCatching {
            when (value.optString("type")) {
                "txt" -> {
                    val encoding = canonicalCloudEncoding(value.optString("encoding"))
                    if (Regex("[a-z0-9][a-z0-9_.-]{0,47}").matches(encoding)) Txt(value.anchorInt("offset"), encoding) else null
                }
                "epub" -> {
                    val context = value.opt("context") as? String
                    if (context != null && (context.length > 240 || '\u0000' in context)) return null
                    Chapter(value.anchorInt("chapter"), value.anchorInt("offset"), context?.takeIf(String::isNotEmpty))
                }
                "pdf" -> value.anchorInt("page").takeIf { it > 0 }?.let(::Pdf)
                else -> null
            }
        }.getOrNull()

        fun from(document: NativeDocument, page: Int, sourceOffset: Int?): CloudReadingAnchor? {
            if (page !in 0 until document.pageCount) return null
            return when {
                document is Epub && document.fixedSheets.isNotEmpty() -> {
                    // Fixed sheets have no reflow chapters. Keep any source fragment on this device.
                    Chapter(page, 0, null).takeIf { page in document.fixedSheets.indices && (sourceOffset ?: 0) >= 0 }
                }
                document is Epub -> {
                    val (chapter, first) = document.chapterAtPage(page) ?: return null
                    val localOffset = sourceOffset ?: 0
                    val text = document.text(page)
                    if (localOffset !in 0..text.length || text.getOrNull(localOffset)?.isLowSurrogate() == true) return null
                    val offset = (first until page).sumOf { document.text(it).length } + localOffset
                    Chapter(chapter, offset, document.exchangeResumeAnchor(page, sourceOffset)?.context)
                }
                document.format == "PDF" -> Pdf(page + 1)
                document.format == "TXT" -> {
                    val offset = sourceOffset ?: document.sourceOffset(page) ?: return null
                    val encoding = document.textEncoding ?: return null
                    if (document.pageAtOffset(offset) != page ||
                        document.plainTextSource?.getOrNull(offset)?.isLowSurrogate() == true) return null
                    Txt(offset, canonicalCloudEncoding(encoding))
                }
                else -> null
            }
        }
    }
}

private fun JSONObject.anchorInt(key: String): Int {
    val value = cloudLong(key)
    if (value > Int.MAX_VALUE) throw CloudApiFailure("invalid_response")
    return value.toInt()
}

private fun canonicalCloudEncoding(value: String): String = when (val lower = value.lowercase()) {
    "big-5", "cp950", "windows-950" -> "big5"
    "utf8", "utf_8" -> "utf-8"
    "utf32", "utf-32le" -> "utf-32"
    else -> lower
}

internal fun cloudTextLimit(text: String, maxLength: Int = 240): String {
    if (text.length <= maxLength) return text
    val end = if (text[maxLength].isLowSurrogate() && text[maxLength - 1].isHighSurrogate()) maxLength - 1 else maxLength
    return text.substring(0, end)
}

internal fun sha256OfCloudString(value: String): String =
    MessageDigest.getInstance("SHA-256").digest(value.toByteArray(Charsets.UTF_8)).joinToString("") { "%02x".format(it) }
