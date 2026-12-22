package com.matthewdailytools.seareader

import android.content.Context
import org.json.JSONObject
import java.io.File
import java.util.UUID

internal object WindowsNativeRoundtripAcceptance {
    fun run(testContext: Context, targetContext: Context): String {
        val results = mutableListOf<String>()
        for (key in listOf("txt", "epub", "pdf", "fixed")) {
            val prefix = "windows-r1/$key"
            val expected = JSONObject(testContext.assets.open("$prefix/windows.json").bufferedReader().use { it.readText() })
            val name = "windows-roundtrip-${UUID.randomUUID()}.db"
            val folder = File(targetContext.cacheDir, name)
            try {
                Library(targetContext, name, folder).use { library ->
                    val filename = testContext.assets.list(prefix)!!.single { it.startsWith("book.") }
                    val book = testContext.assets.open("$prefix/$filename").use { library.importBook(filename, it) }
                    check(book.id == expected.getJSONArray("books").getJSONObject(0).getString("id"))
                    repeat(2) {
                        val plan = testContext.assets.open("$prefix/windows.json").use { ReadingExchange.prepare(it, library) }
                        check(plan.matched == 1 && plan.missing == 0 && plan.unmapped == 0) { "Unmapped Windows $key input" }
                        plan.applyTo(library)
                    }
                }
                Library(targetContext, name, folder).use { reopened ->
                    val saved = reopened.books().single()
                    NativeDocument.open(reopened.file(saved), saved).use { document ->
                        when (key) {
                            "txt" -> check(saved.page == 0 && saved.sourceOffset == 8)
                            "epub" -> {
                                check(document is Epub)
                                val point = checkNotNull(document.resolveResumeAnchor(1, "The lantern chapter begins here."))
                                check(saved.page == point.page && saved.sourceOffset == point.sourceOffset)
                            }
                            else -> check(saved.page == 1)
                        }
                    }
                    if (key == "fixed") {
                        for (raw in listOf("0", "999", "native-page-view:{\"page\":1.5}",
                            "native-page-view:{\"page\":2,\"x\":-1}", "native-page-view:{\"page\":true}",
                            "native-page-view:{\"page\":2,\"y\":2}")) {
                            val invalid = JSONObject(expected.toString())
                            invalid.getJSONArray("nativeEpubPositions").getJSONObject(0).put("position", raw)
                            invalid.getJSONArray("bookmarks").getJSONObject(0).put("position", raw)
                            val rejected = invalid.toString().byteInputStream().use { ReadingExchange.prepare(it, reopened) }
                            check(rejected.unmapped >= 2) { "Accepted invalid fixed anchor: $raw" }
                        }
                    }
                    val echo = JSONObject(ReadingExchange.export(reopened).bytes.toString(Charsets.UTF_8))
                    check(echo.getJSONArray("books").length() == 1)
                    check(echo.getJSONArray("bookmarks").length() == expected.getJSONArray("bookmarks").length())
                    val notes = echo.getJSONArray("annotations")
                    val incoming = expected.getJSONArray("annotations")
                    check(notes.length() == incoming.length()) { "Lost or duplicated Windows $key notes" }
                    for (index in 0 until incoming.length()) {
                        val actual = notes.getJSONObject(index)
                        val wanted = incoming.getJSONObject(index)
                        for (field in listOf("quotation", "note", "highlight"))
                            check(actual.getString(field) == wanted.getString(field)) { "Windows $key $field changed" }
                    }
                    check(echo.getJSONArray("readingPositions").length() + echo.getJSONArray("nativeEpubPositions").length() > 0)
                    results += "ANDROID_WINDOWS_NATIVE_ROUNDTRIP_PASS $key"
                }
            } finally {
                targetContext.deleteDatabase(name)
                folder.deleteRecursively()
            }
        }
        return results.joinToString("\n")
    }
}
