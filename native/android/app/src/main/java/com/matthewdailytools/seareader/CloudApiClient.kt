package com.matthewdailytools.seareader

import android.net.Uri
import android.util.AtomicFile
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.URL
import java.security.MessageDigest
import java.security.SecureRandom
import javax.net.ssl.HttpsURLConnection

internal data class CloudIdentity(
    val accountId: String,
    val deviceId: String,
    val email: String,
    val reauthAt: Long?,
) {
    companion object {
        fun from(value: JSONObject): CloudIdentity {
            val accountId = value.opt("accountId") as? String
            val deviceId = value.opt("deviceId") as? String
            val email = value.opt("email") as? String
            val reauthAt = value.nullableCloudLong("reauthAt")
            if (accountId == null || !cloudIdentifier.matches(accountId) ||
                deviceId == null || !cloudIdentifier.matches(deviceId) ||
                email.isNullOrBlank() || email.length > 254 || email.any(Char::isISOControl)) {
                throw CloudApiFailure("invalid_response")
            }
            return CloudIdentity(accountId, deviceId, email, reauthAt)
        }
    }
}

internal class CloudSession(
    val identity: CloudIdentity,
    internal val token: String,
    val expiresAt: Long,
) {
    init {
        require(cloudToken.matches(token) && expiresAt > 0)
    }
}

internal data class CloudDevice(val id: String, val name: String, val createdAt: Long,
                                val lastSeenAt: Long, val isCurrent: Boolean)

internal data class CloudHistoryPage(val entries: List<JSONObject>, val cursor: String, val hasMore: Boolean)

internal class CloudWorkOsFlow(val browserUrl: String, val expiresAt: Long, internal val id: String,
                               internal val verifier: String)

internal class CloudApiFailure(val code: String, val status: Int? = null) : IOException(code)

internal const val SEA_READER_CLOUD_ORIGIN = "https://seareader-staging.onlinefreetools.org"
private const val CLOUD_COOKIE = "__Host-seareader"
private const val MAX_ORIGINAL_BYTES = 25L * 1024 * 1024
private const val MAX_SYNC_REQUEST_BYTES = 64 * 1024
private const val MAX_JSON_RESPONSE_BYTES = 16 * 1024 * 1024
private const val MAX_ERROR_BYTES = 4096
private val cloudToken = Regex("[a-f0-9]{64}")
private val cloudIdentifier = Regex("[A-Za-z0-9][A-Za-z0-9_-]{0,95}")
private val cloudFlowIdentifier = Regex("[A-Za-z0-9_-]{43}")
private val bookIdentifier = Regex("(txt|epub|pdf):[a-f0-9]{64}")
private val errorCode = Regex("[a-z0-9_]{1,80}")

/** Blocking calls are dispatched by the account screen's worker. Each request owns its cookie. */
internal class CloudApiClient(
    private val connect: (URL) -> HttpsURLConnection = { it.openConnection() as HttpsURLConnection },
    private val now: () -> Long = System::currentTimeMillis,
) {
    fun workOsAvailable(): Boolean = get("auth/availability").opt("workosAvailable") == true

    fun startWorkOs(locale: String, deviceName: String): CloudWorkOsFlow {
        val entropy = ByteArray(32).also(SecureRandom()::nextBytes)
        val verifier = entropy.urlSafeBase64()
        val challenge = MessageDigest.getInstance("SHA-256").digest(verifier.toByteArray(Charsets.US_ASCII)).urlSafeBase64()
        val value = writeJson("POST", "auth/native/start", value = JSONObject()
            .put("locale", locale).put("deviceName", deviceName).put("codeChallenge", challenge))
        val id = value.opt("flowId") as? String
        val url = value.opt("browserUrl") as? String
        val lifetime = value.cloudLong("expiresIn")
        if (id == null || !cloudFlowIdentifier.matches(id) || url != "$SEA_READER_CLOUD_ORIGIN/auth/native?flow=$id" ||
            lifetime !in 1L..900L) throw CloudApiFailure("invalid_response")
        return CloudWorkOsFlow(url, now() + lifetime * 1000, id, verifier)
    }

    fun remainingWorkOsMillis(flow: CloudWorkOsFlow): Long = flow.expiresAt - now()

    /** A null session denotes a browser sign-in still pending. */
    fun redeemWorkOs(flow: CloudWorkOsFlow): CloudSession? {
        if (remainingWorkOsMillis(flow) <= 0) throw CloudApiFailure("flow_expired", 410)
        val body = JSONObject().put("flowId", flow.id).put("codeVerifier", flow.verifier)
            .toString().toByteArray(Charsets.UTF_8)
        return request("POST", "auth/native/redeem", length = body.size.toLong(), contentType = "application/json",
            send = { it.write(body) }, read = { response ->
                val value = response.readJson()
                when (response.responseCode) {
                    202 -> {
                        if (value.opt("status") != "pending") throw CloudApiFailure("invalid_response", 202)
                        null
                    }
                    200 -> {
                        val account = value.optJSONObject("account") ?: throw CloudApiFailure("invalid_response", 200)
                        val device = value.optJSONObject("device") ?: throw CloudApiFailure("invalid_response", 200)
                        val identity = CloudIdentity.from(JSONObject().put("accountId", account.opt("id"))
                            .put("email", account.opt("email")).put("deviceId", device.opt("id"))
                            .put("reauthAt", value.opt("reauthAt")))
                        response.readSession(identity, now())
                    }
                    else -> throw CloudApiFailure("invalid_response", response.responseCode)
                }
            })
    }

    fun identity(session: CloudSession): CloudIdentity {
        val identity = CloudIdentity.from(get("me", session))
        if (identity.accountId != session.identity.accountId || identity.deviceId != session.identity.deviceId) {
            throw CloudApiFailure("session_changed", 409)
        }
        return identity
    }

    fun devices(session: CloudSession): List<CloudDevice> {
        val devices = get("devices", session).cloudArray("devices")
        val seen = mutableSetOf<String>()
        val rows = List(devices.length()) { index ->
            val item = devices.optJSONObject(index) ?: throw CloudApiFailure("invalid_response")
            val id = item.opt("id") as? String
            val name = item.opt("name") as? String
            val current = item.opt("isCurrent") as? Boolean
            if (id == null || !cloudIdentifier.matches(id) || !seen.add(id) || name == null ||
                current == null || current != (id == session.identity.deviceId)) throw CloudApiFailure("invalid_response")
            CloudDevice(id, name, item.cloudLong("createdAt"), item.cloudLong("lastSeenAt"), current)
        }
        if (session.identity.deviceId !in seen) throw CloudApiFailure("invalid_response")
        return rows
    }

    fun revokeDevice(session: CloudSession, deviceId: String) {
        require(cloudIdentifier.matches(deviceId))
        writeJson("DELETE", "devices/$deviceId", session)
    }

    fun signOut(session: CloudSession) {
        writeJson("POST", "auth/logout", session)
    }

    fun exportAccount(session: CloudSession): JSONObject = get("account/export", session)

    fun deleteAccount(session: CloudSession) {
        writeJson("DELETE", "account", session)
    }

    fun snapshot(session: CloudSession): JSONObject = get("sync/snapshot", session)

    fun conflictHistoryPage(session: CloudSession, bookId: String, cursor: String = ""): CloudHistoryPage? {
        require(bookIdentifier.matches(bookId) && (cursor.isEmpty() || cloudIdentifier.matches(cursor)))
        val response = try {
            get("sync/conflict-history?bookId=${Uri.encode(bookId)}&after=${Uri.encode(cursor)}", session)
        } catch (failure: CloudApiFailure) {
            if (failure.status == 404 && failure.code == "not_found") return null
            throw failure
        }
        val rows = response.cloudArray("entries")
        val entries = List(rows.length()) { index -> rows.optJSONObject(index) ?: throw CloudApiFailure("invalid_response") }
        val ids = entries.map { it.optString("id") }
        val next = response.opt("cursor") as? String ?: throw CloudApiFailure("invalid_response")
        val hasMore = response.opt("hasMore") as? Boolean ?: throw CloudApiFailure("invalid_response")
        if (entries.size > 100 || ids.any { !cloudIdentifier.matches(it) || it <= cursor } ||
            ids != ids.distinct().sorted() || next != (ids.lastOrNull() ?: cursor) || (hasMore && entries.isEmpty()) ||
            entries.any { !validHistoryEntry(it, bookId) }) throw CloudApiFailure("invalid_response")
        return CloudHistoryPage(entries, next, hasMore)
    }

    private fun validHistoryEntry(entry: JSONObject, bookId: String): Boolean {
        val accepted = entry.optJSONObject("accepted") ?: return false
        if (accepted.optString("bookId") != bookId || accepted.cloudLong("rev") <= 0 || entry.cloudLong("archivedAt") <= 0) return false
        fun hasAnchor(row: JSONObject) = row.optJSONObject("anchor")?.let(CloudReadingAnchor::parse) != null
        return when (entry.optString("kind")) {
            "progress" -> {
                val candidates = entry.optJSONArray("candidates") ?: return false
                if (accepted.optString("id") != bookId || !hasAnchor(accepted) || candidates.length() == 0 || !entry.isNull("incoming")) return false
                val rows = List(candidates.length()) { candidates.optJSONObject(it) ?: return false }
                val selected = entry.opt("selectedCandidateId") as? String
                (entry.isNull("selectedCandidateId") || selected != null) &&
                    rows.map { it.optString("id") }.distinct().size == rows.size &&
                    rows.all { it.optString("bookId") == bookId && cloudIdentifier.matches(it.optString("id")) && hasAnchor(it) } &&
                    (selected == null || rows.any { it.optString("id") == selected })
            }
            "bookmark" -> {
                val incoming = entry.optJSONObject("incoming") ?: return false
                incoming.optString("bookId") == bookId && incoming.optString("id") == accepted.optString("id") &&
                    cloudIdentifier.matches(accepted.optString("id")) && incoming.cloudLong("baseRev") >= 0 &&
                    entry.isNull("candidates") && (incoming.optString("action") == "delete" ||
                    (incoming.optString("action") == "upsert" && hasAnchor(incoming) && incoming.opt("label") is String)) &&
                    (accepted.optBoolean("deleted") || (hasAnchor(accepted) && accepted.opt("label") is String))
            }
            else -> false
        }
    }

    fun pull(session: CloudSession, cursor: Long): JSONObject {
        require(cursor in 0..9_007_199_254_740_991)
        return get("sync/pull?cursor=$cursor", session)
    }

    fun push(session: CloudSession, operations: JSONArray): JSONArray {
        require(operations.length() in 1..20)
        return writeJson("POST", "sync/push", session, JSONObject().put("operations", operations),
            limit = MAX_SYNC_REQUEST_BYTES).cloudArray("results")
    }

    fun uploadOriginal(session: CloudSession, bookId: String, source: File,
                       progress: ((Long, Long) -> Unit)? = null): JSONObject {
        val path = originalPath(bookId)
        val size = verifyOriginal(bookId, source)
        return request("PUT", path, session, size, "application/octet-stream",
            send = { output -> source.inputStream().use { input ->
                input.copyOriginal(output, progress = { progress?.invoke(it, size) })
            } }) { response ->
            response.readJson().optJSONObject("book") ?: throw CloudApiFailure("invalid_response")
        }
    }

    fun verifyOriginal(bookId: String, source: File): Long {
        if (!java.nio.file.Files.isRegularFile(source.toPath(), java.nio.file.LinkOption.NOFOLLOW_LINKS)) {
            throw CloudApiFailure("file_mismatch")
        }
        val size = source.length()
        if (size !in 1..MAX_ORIGINAL_BYTES) throw CloudApiFailure("file_too_large")
        val expected = bookId.substringAfter(':')
        source.inputStream().use { input ->
            val hash = MessageDigest.getInstance("SHA-256")
            val count = input.copyOriginal(null, hash)
            if (count != size || hash.hexDigest() != expected) throw CloudApiFailure("file_mismatch")
        }
        return size
    }

    fun downloadOriginal(session: CloudSession, bookId: String, destination: File,
                         progress: ((Long, Long) -> Unit)? = null) {
        val path = originalPath(bookId)
        val expected = bookId.substringAfter(':')
        request("GET", path, session, original = true) { response ->
            val expectedLength = response.contentLengthLong
            if (response.getHeaderField("X-Content-SHA256") != expected ||
                expectedLength !in 1..MAX_ORIGINAL_BYTES) throw CloudApiFailure("original_integrity")
            val storage = AtomicFile(destination)
            val output = storage.startWrite()
            try {
                val hash = MessageDigest.getInstance("SHA-256")
                val count = response.inputStream.use { input ->
                    input.copyOriginal(output, hash) { progress?.invoke(it, expectedLength) }
                }
                if (count != expectedLength || hash.hexDigest() != expected) throw CloudApiFailure("original_integrity")
                storage.finishWrite(output)
            } catch (cause: Exception) {
                storage.failWrite(output)
                throw cause
            }
        }
    }

    fun deleteOriginal(session: CloudSession, bookId: String, revision: Long): JSONObject {
        require(revision > 0)
        return writeJson("DELETE", originalPath(bookId) + "/revisions/$revision", session)
            .optJSONObject("book") ?: throw CloudApiFailure("invalid_response")
    }

    private fun get(path: String, session: CloudSession? = null): JSONObject =
        request("GET", path, session, read = HttpsURLConnection::readJson)

    private fun writeJson(method: String, path: String, session: CloudSession? = null,
                          value: JSONObject? = null, limit: Int = MAX_ERROR_BYTES): JSONObject {
        val body = value?.toString()?.toByteArray(Charsets.UTF_8)
        if (body != null && body.size > limit) throw CloudApiFailure("request_too_large")
        return request(method, path, session, body?.size?.toLong(), body?.let { "application/json" },
            send = body?.let { bytes -> { output -> output.write(bytes) } }, read = HttpsURLConnection::readJson)
    }

    private fun <T> request(method: String, path: String, session: CloudSession? = null,
                            length: Long? = null, contentType: String? = null, original: Boolean = false,
                            send: ((OutputStream) -> Unit)? = null, read: (HttpsURLConnection) -> T): T {
        if (session != null && session.expiresAt <= now()) throw CloudApiFailure("unauthenticated", 401)
        val requestUrl = URL("$SEA_READER_CLOUD_ORIGIN/api/v1/$path")
        val response = connect(requestUrl)
        try {
            response.instanceFollowRedirects = false
            response.useCaches = false
            response.connectTimeout = 15_000
            response.readTimeout = 60_000
            response.requestMethod = method
            response.setRequestProperty("Accept", if (original) "application/octet-stream" else "application/json")
            if (original) response.setRequestProperty("Accept-Encoding", "identity")
            if (method != "GET") response.setRequestProperty("Origin", SEA_READER_CLOUD_ORIGIN)
            if (session != null) {
                response.setRequestProperty("Cookie", "$CLOUD_COOKIE=${session.token}")
                response.setRequestProperty("X-SeaReader-Device", session.identity.deviceId)
            }
            if (length != null && send != null) {
                response.doOutput = true
                response.setFixedLengthStreamingMode(length)
                response.setRequestProperty("Content-Type", checkNotNull(contentType))
                response.outputStream.use(send)
            }
            val status = response.responseCode
            if (status !in 200..299) {
                val code = if (status in 300..399) "unexpected_redirect" else response.readError()
                throw CloudApiFailure(code, status)
            }
            return read(response)
        } finally {
            response.disconnect()
        }
    }

    private fun originalPath(bookId: String): String {
        require(bookIdentifier.matches(bookId))
        return "books/${Uri.encode(bookId)}/original"
    }
}

private fun ByteArray.urlSafeBase64(): String = Base64.encodeToString(this, Base64.URL_SAFE or Base64.NO_PADDING or Base64.NO_WRAP)

private fun HttpsURLConnection.readSession(identity: CloudIdentity, now: Long): CloudSession {
    val cookies = headerFields.entries.filter { it.key?.equals("Set-Cookie", ignoreCase = true) == true }
        .flatMap { it.value.orEmpty() }.filter { it.startsWith("$CLOUD_COOKIE=") }
    val cookie = cookies.singleOrNull() ?: throw CloudApiFailure("invalid_session_cookie", responseCode)
    val parts = cookie.split(';').map(String::trim)
    val token = parts.first().substringAfter('=')
    val attributes = parts.drop(1).map { it.substringBefore('=').lowercase() to it.substringAfter('=', "") }.toMap()
    val lifetime = attributes["max-age"]?.toLongOrNull()
    if (!cloudToken.matches(token) || "secure" !in attributes || "httponly" !in attributes || "domain" in attributes ||
        attributes["path"] != "/" || lifetime == null || lifetime !in 1L..90L * 24 * 60 * 60) {
        throw CloudApiFailure("invalid_session_cookie", responseCode)
    }
    return CloudSession(identity, token, now + lifetime * 1000)
}

private fun HttpsURLConnection.readJson(): JSONObject {
    if (!isJson()) throw CloudApiFailure("invalid_response", responseCode)
    val bytes = inputStream.use { it.readCloudBytes(MAX_JSON_RESPONSE_BYTES) }
    return runCatching { JSONObject(bytes.toString(Charsets.UTF_8)) }.getOrElse {
        throw CloudApiFailure("invalid_response", responseCode)
    }
}

private fun HttpsURLConnection.readError(): String {
    if (!isJson()) return "service_unavailable"
    return runCatching {
        errorStream?.use { JSONObject(it.readCloudBytes(MAX_ERROR_BYTES).toString(Charsets.UTF_8)).opt("error") as? String }
            ?.takeIf(errorCode::matches)
    }.getOrNull() ?: "service_unavailable"
}

private fun HttpsURLConnection.isJson(): Boolean =
    contentType?.substringBefore(';')?.trim()?.equals("application/json", ignoreCase = true) == true

private fun InputStream.readCloudBytes(limit: Int): ByteArray {
    val bytes = ByteArrayOutputStream()
    val buffer = ByteArray(8192)
    while (true) {
        val count = read(buffer)
        if (count < 0) return bytes.toByteArray()
        if (count > limit - bytes.size()) throw CloudApiFailure("response_too_large")
        bytes.write(buffer, 0, count)
    }
}

private fun InputStream.copyOriginal(output: OutputStream?, hash: MessageDigest? = null,
                                     progress: ((Long) -> Unit)? = null): Long {
    val buffer = ByteArray(64 * 1024)
    var size = 0L
    while (true) {
        if (Thread.currentThread().isInterrupted) throw java.io.InterruptedIOException()
        progress?.invoke(size)
        val count = read(buffer)
        if (count < 0) return size
        if (count > MAX_ORIGINAL_BYTES - size) throw CloudApiFailure("file_too_large")
        size += count
        hash?.update(buffer, 0, count)
        output?.write(buffer, 0, count)
    }
}

private fun MessageDigest.hexDigest(): String = digest().joinToString("") { "%02x".format(it) }

private fun JSONObject.cloudArray(key: String): JSONArray = optJSONArray(key) ?: throw CloudApiFailure("invalid_response")

internal fun JSONObject.cloudLong(key: String): Long = nullableCloudLong(key) ?: throw CloudApiFailure("invalid_response")

private fun JSONObject.nullableCloudLong(key: String): Long? {
    if (isNull(key)) return null
    return when (val number = opt(key)) {
        is Int -> number.toLong()
        is Long -> number
        else -> throw CloudApiFailure("invalid_response")
    }.takeIf { it >= 0L } ?: throw CloudApiFailure("invalid_response")
}
