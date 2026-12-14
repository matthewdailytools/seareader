package com.matthewdailytools.seareader

import android.util.Xml
import org.xmlpull.v1.XmlPullParser
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URI
import java.nio.charset.Charset

internal data class Catalog(val title: String, val entries: List<CatalogEntry>, val next: URI?)
internal data class CatalogEntry(val title: String, val links: List<CatalogLink>)
internal data class CatalogLink(val url: URI, val action: Action, val title: String?, val filename: String) {
    enum class Action { DOWNLOAD, CATALOG, WEB }
}

internal object BookSources {
    class InvalidAddress(cause: Throwable) : IllegalArgumentException(cause)
    class HttpFailure(val status: Int) : IllegalStateException("HTTP $status")

    const val CATALOG_LIMIT = 4 * 1024 * 1024
    class Document(val bytes: ByteArray, val base: URI, val encoding: String?) {
        fun parse(): Catalog = BookSources.parse(bytes.inputStream(), base, encoding)
    }
    private val mediaParameters = Regex(""";\s*([^=;\s]+)\s*=\s*(?:"((?:\\.|[^"\\])*)"|([^";\s]+))""")
    private val quotedPair = Regex("""\\(.)""")
    private val xmlByteOrderMarks = listOf(
        byteArrayOf(0xef.toByte(), 0xbb.toByte(), 0xbf.toByte()),
        byteArrayOf(0xfe.toByte(), 0xff.toByte()),
        byteArrayOf(0xff.toByte(), 0xfe.toByte()), // Also prefixes the UTF-32LE mark.
        byteArrayOf(0, 0, 0xfe.toByte(), 0xff.toByte())
    )
    val bookExtensions = setOf(
        "epub", "pdf", "txt", "fb2", "zip", "html", "xhtml", "docx", "odt", "cbz",
        "mobi", "azw", "prc", "azw3", "azw4"
    )
    private val mediaExtensions = mapOf(
        "application/epub+zip" to "epub",
        "application/pdf" to "pdf",
        "text/plain" to "txt",
        "application/fb2+xml" to "fb2",
        "application/x-fictionbook+xml" to "fb2",
        "text/fb2+xml" to "fb2",
        "application/vnd.openxmlformats-officedocument.wordprocessingml.document" to "docx",
        "application/vnd.oasis.opendocument.text" to "odt",
        "application/vnd.comicbook+zip" to "cbz",
        "application/x-cbz" to "cbz",
        "application/x-mobipocket-ebook" to "mobi",
        "application/vnd.amazon.ebook" to "azw3",
        "text/html" to "html",
        "application/xhtml+xml" to "xhtml"
    )

    fun address(value: String, base: URI? = null): URI {
        val relative = URI(value.trim())
        val url = base?.resolve(relative) ?: relative
        require(url.scheme?.lowercase() in listOf("http", "https") && url.host != null &&
            url.userInfo == null && url.toString().length <= 4096) { "请输入有效的 HTTP 或 HTTPS 地址" }
        return URI(url.toString().substringBefore('#'))
    }

    fun fetch(uri: URI, reload: Boolean = false): Document {
        val connection = address(uri.toString()).toURL().openConnection() as HttpURLConnection
        try {
            if (reload) connection.useCaches = false
            connection.connectTimeout = 15_000
            connection.readTimeout = 15_000
            connection.setRequestProperty("Accept", "application/atom+xml,application/rss+xml,application/xml,text/xml")
            val status = connection.responseCode
            if (status !in 200..299) throw HttpFailure(status)
            require(connection.contentLengthLong <= CATALOG_LIMIT) { "书源超过容量上限" }
            return connection.inputStream.use { input ->
                val output = java.io.ByteArrayOutputStream()
                val buffer = ByteArray(8192)
                while (true) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    require(output.size() + count <= CATALOG_LIMIT) { "书源超过容量上限" }
                    output.write(buffer, 0, count)
                }
                val bytes = output.toByteArray()
                Document(bytes, address(connection.url.toString()), catalogEncoding(connection.contentType, bytes))
            }
        } finally { connection.disconnect() }
    }

    private fun catalogEncoding(contentType: String?, bytes: ByteArray): String? {
        if (contentType == null) return null
        // A byte-order mark takes precedence over the HTTP charset for XML.
        if (xmlByteOrderMarks.any { mark -> bytes.size >= mark.size && mark.indices.all { bytes[it] == mark[it] } })
            return null
        val parameter = mediaParameters.findAll(contentType)
            .firstOrNull { it.groupValues[1].equals("charset", ignoreCase = true) } ?: return null
        val encoding = parameter.groups[2]?.value?.let { quotedPair.replace(it) { pair -> pair.groupValues[1] } }
            ?: parameter.groupValues[3]
        return try { Charset.forName(encoding.trim()).name() }
        catch (_: IllegalArgumentException) { null }
    }

    fun parse(input: InputStream, address: URI, encoding: String? = null): Catalog {
        val parser = Xml.newPullParser().apply {
            setFeature(XmlPullParser.FEATURE_PROCESS_NAMESPACES, true)
            setFeature(XmlPullParser.FEATURE_PROCESS_DOCDECL, false)
            setInput(input, encoding)
        }
        var root: Element? = null
        val stack = mutableListOf<Element>()
        while (parser.nextToken() != XmlPullParser.END_DOCUMENT) {
            when (parser.eventType) {
                XmlPullParser.DOCDECL -> error("书源不能包含文档类型声明")
                XmlPullParser.START_TAG -> {
                    require(stack.size < 64) { "书源目录嵌套过深" }
                    val parent = stack.lastOrNull()
                    val inherited = if (parent == null) address else parent.base
                    val declared = parser.getAttributeValue("http://www.w3.org/XML/1998/namespace", "base")
                    val base = inherited?.let {
                        if (declared == null) it else runCatching { address(declared, it) }.getOrNull()
                    }
                    val element = Element(parser.name, base, (0 until parser.attributeCount).associate {
                        parser.getAttributeName(it) to parser.getAttributeValue(it)
                    })
                    if (parent == null) root = element else parent.children.add(element)
                    stack.add(element)
                }
                XmlPullParser.END_TAG -> stack.removeAt(stack.lastIndex)
                XmlPullParser.TEXT, XmlPullParser.CDSECT, XmlPullParser.ENTITY_REF ->
                    stack.lastOrNull()?.value?.append(parser.text.orEmpty())
            }
        }
        val feed = requireNotNull(root) { "书源为空" }
        return when (feed.name) {
            "rss" -> {
                val channel = requireNotNull(feed.children.firstOrNull { it.name == "channel" }) { "RSS 缺少频道" }
                val items = channel.children.filter { it.name == "item" }.map { item ->
                    val title = item.title
                    val downloads = item.children.filter { it.name == "enclosure" }.mapNotNull {
                        link(it, it.attributes["url"], CatalogLink.Action.DOWNLOAD, title)
                    }
                    val pages = item.children.filter { it.name == "link" }.mapNotNull {
                        link(it, it.value.toString(), CatalogLink.Action.WEB, null)
                    }
                    val links = (downloads + pages).distinctBy { it.url }
                    CatalogEntry(title ?: downloads.firstOrNull()?.filename ?: "未命名条目", links)
                }
                Catalog(channel.title ?: address.toString(), items, null)
            }
            "feed" -> {
                val next = feed.children.asSequence().filter { it.name == "link" && "next" in it.relations }
                    .firstNotNullOfOrNull { link(it, it.attributes["href"], CatalogLink.Action.CATALOG, null)?.url }
                val items = feed.children.filter { it.name == "entry" }.map { item ->
                    val links = item.children.filter { it.name == "link" }.mapNotNull { node ->
                        val action = when {
                            node.relations.any { it.startsWith("http://opds-spec.org/acquisition") ||
                                it.startsWith("https://opds-spec.org/acquisition") } -> CatalogLink.Action.DOWNLOAD
                            node.attributes["type"].orEmpty().contains("application/atom+xml") -> CatalogLink.Action.CATALOG
                            "alternate" in node.relations -> CatalogLink.Action.WEB
                            else -> return@mapNotNull null
                        }
                        link(node, node.attributes["href"], action, null)
                    }
                    CatalogEntry(item.title ?: "未命名条目", links)
                }
                Catalog(feed.title ?: address.toString(), items, next)
            }
            else -> error("此地址未返回有效的 RSS 或 OPDS 书源")
        }
    }

    private fun link(node: Element, href: String?, action: CatalogLink.Action, title: String?): CatalogLink? {
        if (href.isNullOrBlank()) return null
        val base = node.base ?: return null
        val url = runCatching { address(href, base) }.getOrNull() ?: return null
        val original = url.path.substringAfterLast('/')
        val originalExt = original.substringAfterLast('.', "").lowercase()
        val type = node.attributes["type"].orEmpty().substringBefore(';').trim().lowercase()
        val pathFormat = originalExt.takeIf(bookExtensions::contains)
        val declaredFormat = mediaExtensions[type]
        val htmlEndpoint = action == CatalogLink.Action.DOWNLOAD && (pathFormat == "html" || pathFormat == "xhtml")
        val ext = (if (htmlEndpoint) declaredFormat ?: pathFormat else pathFormat ?: declaredFormat) ?: "book"
        val stem = (title ?: original.substringBeforeLast('.', original)).replace('/', '_').take(150).ifBlank { "书籍" }
        return CatalogLink(url, action, node.attributes["title"], "$stem.$ext")
    }

    private data class Element(val name: String, val base: URI?, val attributes: Map<String, String>) {
        val children = mutableListOf<Element>()
        val value = StringBuilder()
        val title get() = children.firstOrNull { it.name == "title" }?.value?.toString()?.trim()?.takeIf { it.isNotEmpty() }
        val relations get() = attributes.getOrDefault("rel", "alternate").lowercase().split(Regex("\\s+"))
    }
}
