package com.poopalz.core

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runInterruptible
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject
import kotlinx.serialization.json.add
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI
import java.net.URLEncoder
import java.time.Instant

/** Everything the app asks the Poopalz API. Each call throws [PoopalzError]. */
interface PoopalzService {
    suspend fun signIn(signIn: SignIn): SignInResult
    /** `challenge` is the SHA-256 of the secret the link is opened with. */
    suspend fun sendSignInLink(email: String, challenge: String)
    /** Signs this phone out and stops pushes to it. The account stays. */
    suspend fun signOut(pushToken: String?)
    suspend fun createAccount(name: String, handle: String, proof: String): Account
    suspend fun count(event: ProductEvent, build: String)
    /** The HTTP status, or null when offline. */
    suspend fun sendDiagnostic(report: String): Int?
    suspend fun checkHandle(handle: String): HandleCheck
    /** Who an invite is from. */
    suspend fun inviter(code: String): String
    suspend fun updateMe(name: String, handle: String): Account
    suspend fun deleteMe()
    suspend fun registerDevice(pushToken: String)
    suspend fun addPal(code: String): Pal
    suspend fun pals(): List<Pal>
    suspend fun removePal(id: String)
    /** Ends the pal link for good. `report` also flags them to us. */
    suspend fun block(id: String, report: Boolean)
    /** `to` is pal ids, or null for every pal. `at` is when it happened, for a drop sent late. */
    suspend fun sendDrop(type: PooType, to: List<String>?, clientId: String, at: Instant? = null): Drop
    suspend fun feed(before: String?, limit: Int): FeedPage
    suspend fun react(dropId: String, emoji: String)
    suspend fun unreact(dropId: String)
    suspend fun log(): SealedLog?
    /** The new version. Throws `log_conflict` when another phone saved first. */
    suspend fun saveLog(baseVersion: Long, keyId: String, blob: String): Long
    /** Deletes that version of the backup, never one saved since. */
    suspend fun deleteLog(version: Long)
}

/** Where the account's token is kept. */
interface TokenStore {
    var token: String?
}

/** The live client for api.poopalz.com. */
class HttpPoopalz(private val tokens: TokenStore, private val base: String = "https://api.poopalz.com") : PoopalzService {
    @Serializable private class SignInAnswer(val token: String? = null, val me: Account? = null, val proof: String? = null)

    override suspend fun signIn(signIn: SignIn): SignInResult {
        val answer = call("POST", "/v1/signin", authorized = false) {
            when (signIn) {
                is SignIn.Google -> putJsonObject("google") { put("idToken", signIn.idToken); put("nonce", signIn.nonce) }
                is SignIn.Link -> { put("link", signIn.link); put("verifier", signIn.verifier) }
            }
        }.read<SignInAnswer>()
        answer.proof?.let { return SignInResult.New(it) }
        tokens.token = answer.token ?: throw PoopalzError.badResponse()
        return SignInResult.SignedIn(answer.me ?: throw PoopalzError.badResponse())
    }

    override suspend fun sendSignInLink(email: String, challenge: String) {
        call("POST", "/v1/signin/email", authorized = false) { put("email", email); put("challenge", challenge) }
    }

    override suspend fun signOut(pushToken: String?) {
        call("DELETE", "/v1/session" + pushToken?.let { "?device=${escape(it)}" }.orEmpty())
    }

    override suspend fun createAccount(name: String, handle: String, proof: String): Account {
        val account = call("POST", "/v1/accounts", authorized = false) { put("name", name); put("handle", handle); put("proof", proof) }.read<Account>()
        tokens.token = account.token ?: throw PoopalzError.badResponse()
        return account.copy(token = null)
    }

    override suspend fun count(event: ProductEvent, build: String) {
        call("POST", "/v1/events", authorized = false) { put("name", event.id); put("build", build) }
    }

    override suspend fun sendDiagnostic(report: String): Int? =
        try { send("POST", "/v1/diagnostics", report, authorized = false).first } catch (_: PoopalzError) { null }

    override suspend fun checkHandle(handle: String) = call("GET", "/v1/handles/${escape(handle)}", authorized = false).read<HandleCheck>()
    override suspend fun inviter(code: String) = call("GET", "/v1/invites/${escape(code)}", authorized = false).field("from").read<InviterName>().name
    @Serializable private class InviterName(val name: String)

    override suspend fun updateMe(name: String, handle: String) = call("PATCH", "/v1/me") { put("name", name); put("handle", handle) }.read<Account>()
    override suspend fun deleteMe() {
        call("DELETE", "/v1/me")
        tokens.token = null
    }

    override suspend fun registerDevice(pushToken: String) { call("POST", "/v1/devices") { put("fcmToken", pushToken) } }
    override suspend fun addPal(code: String) = call("POST", "/v1/pals") { put("inviteCode", code) }.field("pal").read<Pal>()
    override suspend fun pals() = call("GET", "/v1/pals").field("pals").read<List<Pal>>()
    override suspend fun removePal(id: String) { call("DELETE", "/v1/pals/${escape(id)}") }
    override suspend fun block(id: String, report: Boolean) { call("POST", "/v1/blocks") { put("id", id); put("report", report) } }

    override suspend fun sendDrop(type: PooType, to: List<String>?, clientId: String, at: Instant?) = call("POST", "/v1/drops") {
        put("type", type.id)
        if (to == null) put("to", "all") else putJsonArray("to") { to.forEach { add(it) } }
        put("clientId", clientId)
        if (at != null) put("at", InstantSerializer.text(at))
    }.field("drop").read<Drop>()

    override suspend fun feed(before: String?, limit: Int) =
        call("GET", "/v1/feed?limit=$limit" + before?.let { "&before=${escape(it)}" }.orEmpty()).read<FeedPage>()

    override suspend fun react(dropId: String, emoji: String) { call("POST", "/v1/drops/${escape(dropId)}/reactions") { put("emoji", emoji) } }
    override suspend fun unreact(dropId: String) { call("DELETE", "/v1/drops/${escape(dropId)}/reactions") }

    @Serializable private class LogAnswer(val log: SealedLog? = null)
    override suspend fun log(): SealedLog? = call("GET", "/v1/log").read<LogAnswer>().log
    override suspend fun saveLog(baseVersion: Long, keyId: String, blob: String): Long =
        call("PUT", "/v1/log") { put("baseVersion", baseVersion); put("keyId", keyId); put("blob", blob) }.read<LogSaved>().version
    @Serializable private class LogSaved(val version: Long)
    override suspend fun deleteLog(version: Long) { call("DELETE", "/v1/log?version=$version") }

    // Plumbing

    @Serializable private class ErrorBody(val error: Inner) { @Serializable class Inner(val code: String, val message: String) }

    private suspend fun call(method: String, path: String, authorized: Boolean = true, body: (kotlinx.serialization.json.JsonObjectBuilder.() -> Unit)? = null): JsonElement {
        val (status, text) = send(method, path, body?.let { buildJsonObject(it).toString() }, authorized)
        if (status in 200..299) return runCatching { PoopalzJson.parseToJsonElement(text) }.getOrElse { throw PoopalzError.badResponse() }
        val error = runCatching { PoopalzJson.decodeFromString<ErrorBody>(text).error }.getOrNull()
        throw when {
            error != null -> PoopalzError(status, error.code, error.message)
            status >= 500 -> PoopalzError.unreachable()
            else -> PoopalzError(status, "http_$status", "Something went wrong ($status).")
        }
    }

    private suspend fun send(method: String, path: String, body: String?, authorized: Boolean): Pair<Int, String> {
        val token = if (authorized) tokens.token ?: throw PoopalzError.signedOut() else null
        return try {
            runInterruptible(Dispatchers.IO) {
                val http = URI(base + path).toURL().openConnection() as HttpURLConnection
                try {
                    // Android's own HttpURLConnection takes PATCH; a desktop JVM's doesn't.
                    http.requestMethod = method
                    http.connectTimeout = 15_000
                    http.readTimeout = 15_000
                    http.setRequestProperty("Accept", "application/json")
                    if (token != null) http.setRequestProperty("Authorization", "Bearer $token")
                    if (body != null) {
                        http.doOutput = true
                        http.setRequestProperty("Content-Type", "application/json")
                        http.outputStream.use { it.write(body.toByteArray()) }
                    }
                    val status = http.responseCode
                    val stream = if (status < 400) http.inputStream else http.errorStream
                    status to stream?.use { it.readBytes().decodeToString() }.orEmpty()
                } finally {
                    http.disconnect()
                }
            }
        } catch (_: IOException) {
            throw PoopalzError.unreachable()
        }
    }

    private fun JsonElement.field(name: String): JsonElement = (this as? JsonObject)?.get(name) ?: throw PoopalzError.badResponse()
    private inline fun <reified T> JsonElement.read(): T = runCatching { PoopalzJson.decodeFromJsonElement(kotlinx.serialization.serializer<T>(), this) }.getOrElse { throw PoopalzError.badResponse() }
    private fun escape(part: String): String = URLEncoder.encode(part, "UTF-8").replace("+", "%20")
}
