package com.matthewdailytools.seareader

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import org.json.JSONException
import org.json.JSONObject
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.security.GeneralSecurityException
import java.security.KeyStore
import javax.crypto.AEADBadTagException
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

internal class CloudSessionStore(context: Context, private val now: () -> Long = System::currentTimeMillis) {
    private val file = AtomicFile(File(context.noBackupFilesDir, "seareader-cloud-session-v1"))
    private val alias = "${context.packageName}.cloud.session.staging.v1"

    fun load(): CloudSession? = synchronized(sessionLock) { read() }

    fun save(session: CloudSession) = synchronized(sessionLock) {
        if (session.expiresAt <= now()) throw CloudApiFailure("unauthenticated", 401)
        storage {
            val body = JSONObject()
                .put("accountId", session.identity.accountId)
                .put("deviceId", session.identity.deviceId)
                .put("email", session.identity.email)
                .put("reauthAt", session.identity.reauthAt ?: JSONObject.NULL)
                .put("token", session.token)
                .put("expiresAt", session.expiresAt)
                .toString().toByteArray(Charsets.UTF_8)
            val cipher = Cipher.getInstance(TRANSFORM)
            val sealed = try {
                cipher.init(Cipher.ENCRYPT_MODE, checkNotNull(key(create = true)))
                cipher.updateAAD(associatedData)
                require(cipher.iv.size == NONCE_BYTES)
                cipher.doFinal(body)
            } finally {
                body.fill(0)
            }
            val output = file.startWrite()
            try {
                output.write(FORMAT_VERSION)
                output.write(cipher.iv)
                output.write(sealed)
                file.finishWrite(output)
            } catch (error: IOException) {
                file.failWrite(output)
                throw error
            }
        }
    }

    /** A stale network response must not revoke a more recent sign-in. */
    fun clear(expected: CloudSession? = null): Boolean = synchronized(sessionLock) {
        if (expected != null && read()?.token != expected.token) return@synchronized false
        file.delete()
        if (file.baseFile.exists()) throw CloudApiFailure("session_storage_unavailable")
        true
    }

    private fun read(): CloudSession? = storage {
        val sealed = try {
            file.openRead().use { input ->
                val buffer = ByteArray(MAX_FILE_BYTES + 1)
                var size = 0
                while (size < buffer.size) {
                    val count = input.read(buffer, size, buffer.size - size)
                    if (count < 0) break
                    size += count
                }
                buffer.copyOf(size)
            }
        } catch (_: FileNotFoundException) {
            return@storage null
        }
        if (sealed.size !in (2 + NONCE_BYTES + TAG_BITS / 8)..MAX_FILE_BYTES ||
            sealed[0].toInt() != FORMAT_VERSION) return@storage discard()
        val key = key(create = false) ?: return@storage discard()
        val cipher = Cipher.getInstance(TRANSFORM)
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(TAG_BITS, sealed, 1, NONCE_BYTES))
        cipher.updateAAD(associatedData)
        val body = try {
            cipher.doFinal(sealed, 1 + NONCE_BYTES, sealed.size - 1 - NONCE_BYTES)
        } catch (_: AEADBadTagException) {
            return@storage discard()
        }
        val session = try {
            val value = JSONObject(body.toString(Charsets.UTF_8))
            val identity = CloudIdentity.from(value)
            val token = value.opt("token") as? String ?: return@storage discard()
            CloudSession(identity, token, value.cloudLong("expiresAt"))
        } catch (_: JSONException) {
            return@storage discard()
        } catch (_: CloudApiFailure) {
            return@storage discard()
        } catch (_: IllegalArgumentException) {
            return@storage discard()
        } finally {
            body.fill(0)
        }
        if (session.expiresAt > now()) session else discard()
    }

    private fun discard(): CloudSession? {
        file.delete()
        if (file.baseFile.exists()) throw CloudApiFailure("session_storage_unavailable")
        return null
    }

    private fun key(create: Boolean): SecretKey? {
        val keys = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val present = keys.getKey(alias, null)
        if (present is SecretKey || !create) return present as? SecretKey
        if (present != null) throw GeneralSecurityException("Unexpected Android Keystore key type")
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
            init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build())
            generateKey()
        }
    }

    private inline fun <T> storage(work: () -> T): T = try {
        work()
    } catch (cause: CloudApiFailure) {
        throw cause
    } catch (cause: GeneralSecurityException) {
        throw CloudApiFailure("session_storage_unavailable").apply { initCause(cause) }
    } catch (cause: IOException) {
        throw CloudApiFailure("session_storage_unavailable").apply { initCause(cause) }
    }

    private companion object {
        const val FORMAT_VERSION = 1
        const val NONCE_BYTES = 12
        const val TAG_BITS = 128
        const val MAX_FILE_BYTES = 4096
        const val TRANSFORM = "AES/GCM/NoPadding"
        val associatedData = "SeaReader Session v1 $SEA_READER_CLOUD_ORIGIN".toByteArray(Charsets.UTF_8)
        val sessionLock = Any()
    }
}
