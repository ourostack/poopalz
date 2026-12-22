package com.poopalz.core

import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Base64
import java.util.zip.Deflater
import java.util.zip.DeflaterOutputStream
import java.util.zip.Inflater
import java.util.zip.InflaterInputStream
import java.io.ByteArrayOutputStream
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

fun sha256Hex(bytes: ByteArray): String = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }

fun base64Url(bytes: ByteArray): String = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)

/** 32 random bytes as text, for a secret or a nonce. */
fun newSecret(): String = base64Url(randomBytes(32))

private fun randomBytes(size: Int) = ByteArray(size).also(SecureRandom()::nextBytes)

/** The key to a person's backed-up log. It stays on their phones and in their own key store. */
class LogKey(val bytes: ByteArray) {
    init {
        require(bytes.size == 32) { "A log key is 32 bytes." }
    }

    val id: String = sha256Hex(bytes).take(16)

    /** The key as something a person can copy to another phone. */
    val text: String get() = base64Url(bytes)

    fun seal(log: GutLog, accountId: String): String {
        val nonce = randomBytes(12)
        val packed = ByteArrayOutputStream()
        DeflaterOutputStream(packed, Deflater(Deflater.BEST_COMPRESSION, true)).use { it.write(PoopalzJson.encodeToString(log).toByteArray()) }
        return base64Url(byteArrayOf(FORMAT) + nonce + cipher(Cipher.ENCRYPT_MODE, nonce, accountId).doFinal(packed.toByteArray()))
    }

    /** Null when this isn't the key, or a newer app wrote it. */
    fun open(blob: String, accountId: String): GutLog? = try {
        val bytes = Base64.getUrlDecoder().decode(blob)
        require(bytes[0] == FORMAT)
        val packed = cipher(Cipher.DECRYPT_MODE, bytes.copyOfRange(1, 13), accountId).doFinal(bytes, 13, bytes.size - 13)
        val text = InflaterInputStream(packed.inputStream(), Inflater(true)).readBytes().decodeToString()
        PoopalzJson.decodeFromString<GutLog>(text)
    } catch (_: Exception) {
        null
    }

    private fun cipher(mode: Int, nonce: ByteArray, accountId: String) = Cipher.getInstance("AES/GCM/NoPadding").apply {
        init(mode, SecretKeySpec(bytes, "AES"), GCMParameterSpec(128, nonce))
        updateAAD("poopalz.log.v1:$accountId".toByteArray())
    }

    companion object {
        private const val FORMAT: Byte = 1
        fun random() = LogKey(randomBytes(32))
        fun of(text: String): LogKey? = runCatching { LogKey(Base64.getUrlDecoder().decode(text.trim())) }.getOrNull()
    }
}
