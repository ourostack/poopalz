package com.poopalz.core

import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.serializer
import java.io.File
import java.net.URLEncoder
import java.nio.file.Files
import java.nio.file.StandardCopyOption.ATOMIC_MOVE
import java.nio.file.StandardCopyOption.REPLACE_EXISTING

/** What the app remembers, and the phone's own backup may carry to the next one. */
@Serializable
data class Saved(
    val account: Account? = null,
    /** Kept after signing out, to say hello by. */
    val name: String? = null,
    val pals: List<Pal> = emptyList(),
    val onboarded: Boolean = false,
    val pushAsked: Boolean = false,
    val telemetryOff: Boolean = false,
    val backupOn: Boolean = false,
    /** This phone has saved the log before, so a backup that's gone was deleted. */
    val backedUp: Boolean = false,
    val pendingInvite: String? = null,
)

/** What belongs to this install alone. Kept out of the phone's backup. */
@Serializable
data class Install(
    val token: String? = null,
    /** Opens the sign-in link this phone asked for. */
    val linkSecret: String? = null,
    val pushToken: String? = null,
    val referrerRead: Boolean = false,
)

/** The app's files. `local` is a folder the phone's backup leaves out. */
class AppFiles(private val folder: File, private val local: File) : TokenStore {
    var saved: Saved = read(File(folder, "saved.json")) ?: Saved()
        set(value) {
            field = value
            write(File(folder, "saved.json"), value)
        }

    var install: Install = read(File(local, "install.json")) ?: Install()
        set(value) {
            field = value
            write(File(local, "install.json"), value)
        }

    override var token: String?
        get() = install.token
        set(value) { install = install.copy(token = value) }

    var outbox: Outbox = read(File(folder, "outbox.json")) ?: Outbox()
        set(value) {
            field = value
            write(File(folder, "outbox.json"), value)
        }

    /** Each account has its own log, so the next person to sign in never sees the last one's. */
    private fun logFile(accountId: String) = File(folder, "log-${URLEncoder.encode(accountId, "UTF-8")}.json")

    fun log(accountId: String): GutLog = read(logFile(accountId)) ?: GutLog()
    fun saveLog(accountId: String, log: GutLog) = write(logFile(accountId), log)
    fun deleteLog(accountId: String) { logFile(accountId).delete() }

    private inline fun <reified T> read(file: File): T? = read(file, serializer<T>())
    private inline fun <reified T> write(file: File, value: T) = write(file, serializer<T>(), value)

    private fun <T> read(file: File, type: KSerializer<T>): T? {
        if (!file.exists()) return null
        return try {
            PoopalzJson.decodeFromString(type, file.readText())
        } catch (_: Exception) {
            // Keep what can't be read, for a newer app to read or us to rescue.
            file.renameTo(File(file.path + ".unreadable"))
            null
        }
    }

    private fun <T> write(file: File, type: KSerializer<T>, value: T) {
        file.parentFile?.mkdirs()
        val next = File(file.path + ".new")
        next.writeText(PoopalzJson.encodeToString(type, value))
        Files.move(next.toPath(), file.toPath(), ATOMIC_MOVE, REPLACE_EXISTING)
    }
}

/** Keeps the log's keys on this phone, and in the person's own key store when nobody else can read it. */
interface KeyVault {
    suspend fun keys(accountId: String): List<LogKey>
    suspend fun save(accountId: String, key: LogKey)
    suspend fun forget(accountId: String)
}

/** For tests and the demo. */
class MemoryKeys : KeyVault {
    private val held = HashMap<String, List<LogKey>>()
    override suspend fun keys(accountId: String) = held[accountId].orEmpty()
    override suspend fun save(accountId: String, key: LogKey) { held[accountId] = keys(accountId) + key }
    override suspend fun forget(accountId: String) { held.remove(accountId) }
}
