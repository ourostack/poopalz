package com.poopalz.core

import java.time.Instant
import java.time.temporal.ChronoUnit

/** An in-memory Poopalz API for tests, previews and the demo. Behaves like the contract. Use it from one thread. */
class FakePoopalz(seed: Seed = Seed(), private var account: Account? = null) : PoopalzService {
    /** `invites` are the codes that find a pal. */
    data class Seed(val pals: List<Pal> = emptyList(), val feed: List<FeedItem> = emptyList(), val invites: Map<String, Pal> = emptyMap()) {
        companion object {
            /** A friendly crowd for screenshots and previews. */
            fun crowd(now: Instant = logNow()): Seed {
                val ethan = Pal("pal-ethan", "Ethan", "ethangoldshitz")
                val maya = Pal("pal-maya", "Maya", "mayadays")
                val josh = Pal("pal-josh", "Josh", "joshm")
                fun ago(minutes: Long) = now.minus(minutes, ChronoUnit.MINUTES)
                fun reaction(pal: Pal, emoji: String, minutes: Long) = Reaction(Person(pal.id, pal.name), emoji, ago(minutes))
                fun item(id: String, pal: Pal, type: PooType, minutes: Long, vararg reactions: Reaction) =
                    FeedItem(id, Person(pal.id, pal.name, pal.handle), type, ago(minutes), mine = false, reactions.toList())
                return Seed(
                    pals = listOf(ethan, maya, josh),
                    feed = listOf(
                        item("d1", ethan, PooType.Stanky, 6, reaction(maya, "🤢", 5), reaction(josh, "😂", 4)),
                        item("d2", maya, PooType.Perfect, 52, reaction(ethan, "🙌", 50), reaction(josh, "🙌", 49), reaction(josh, "🫡", 48)),
                        item("d3", josh, PooType.Coffee, 180),
                    ),
                    invites = mapOf("oren4242" to Pal("pal-oren", "Oren", "oren")),
                )
            }
        }
    }

    private var pals = seed.pals
    private var items = seed.feed
    private val invites = seed.invites
    private var nextId = 100
    private val drops = HashMap<String, Drop>()
    private val challenges = HashSet<String>()
    private var saved: SealedLog? = null

    val devices = ArrayList<String>()
    val counted = ArrayList<ProductEvent>()
    /** Drops made, retries excluded. */
    val dropsMade: Int get() = drops.size
    /** When true, every call fails as if offline. */
    var offline = false
    /** This many of the next drops fail as unreachable. */
    var failNextDrops = 0
    /** Gets a sign-in link instead of an inbox. */
    var onLink: (String) -> Unit = {}

    /** Someone accepts your invite. */
    fun palJoins(pal: Pal) { pals = pals + pal.copy(since = logNow()) }

    private fun online() { if (offline) throw PoopalzError.unreachable() }
    private fun me(): Account {
        online()
        return account ?: throw PoopalzError(401, "unauthorized", "Sign in first.")
    }

    private fun makeId(prefix: String) = "$prefix-${++nextId}"

    override suspend fun signIn(signIn: SignIn): SignInResult {
        online()
        if (signIn is SignIn.Link && sha256Hex(signIn.verifier.toByteArray()) !in challenges) {
            throw PoopalzError(401, "proof_expired", "That link is used up, or it was for another phone. Ask for a new one here.")
        }
        val found = account ?: return SignInResult.New("fake-proof")
        return SignInResult.SignedIn(found.copy(signIns = listOf(if (signIn is SignIn.Google) "google" else "email")).also { account = it })
    }

    override suspend fun sendSignInLink(email: String, challenge: String) {
        online()
        challenges += challenge
        onLink("https://${Links.HOST}/signin#${"a".repeat(43)}")
    }

    override suspend fun signOut(pushToken: String?) { me() }

    override suspend fun createAccount(name: String, handle: String, proof: String): Account {
        online()
        if (name.isBlank()) throw PoopalzError(400, "invalid_name", "Pick a name first.")
        checkFree(handle)
        return Account(makeId("me"), name.trim(), handle, "poopal${nextId % 100}", listOf("email")).also { account = it }
    }

    override suspend fun count(event: ProductEvent, build: String) { counted += event }
    override suspend fun sendDiagnostic(report: String): Int? = if (offline) null else 202

    private fun checkFree(handle: String) {
        Handle.problem(handle)?.let { throw PoopalzError(400, "invalid_handle", it) }
        if (handle in TAKEN && handle != account?.handle) throw PoopalzError(409, "handle_taken", "@$handle is taken.")
    }

    override suspend fun checkHandle(handle: String): HandleCheck {
        online()
        return try {
            checkFree(handle)
            HandleCheck(true)
        } catch (error: PoopalzError) {
            HandleCheck(false, error.message, if (error.code == "handle_taken") "${handle}2" else null)
        }
    }

    private fun invited(code: String): Pal {
        online()
        return invites[code.lowercase()] ?: throw PoopalzError(404, "invite_not_found", "No pal has that invite code.")
    }

    override suspend fun inviter(code: String) = invited(code).let { Inviter(it.name, it.handle.orEmpty()) }

    override suspend fun updateMe(name: String, handle: String): Account {
        val me = me()
        checkFree(handle)
        return me.copy(name = name, handle = handle).also { account = it }
    }

    override suspend fun deleteMe() {
        me()
        account = null
        pals = emptyList()
        items = emptyList()
        saved = null
    }

    override suspend fun registerDevice(pushToken: String) {
        me()
        devices += pushToken
    }

    override suspend fun addPal(code: String): Pal {
        if (code.lowercase() == me().inviteCode) throw PoopalzError(400, "cannot_pal_self", "That's your own code, silly.")
        val pal = invited(code).copy(since = logNow())
        if (pals.none { it.id == pal.id }) pals = pals + pal
        return pal
    }

    override suspend fun pals(): List<Pal> {
        me()
        return pals
    }

    override suspend fun removePal(id: String) {
        me()
        pals = pals.filter { it.id != id }
        items = items.filter { it.from.id != id }
    }

    override suspend fun block(id: String, report: Boolean) = removePal(id)

    override suspend fun sendDrop(type: PooType, to: List<String>?, clientId: String, at: Instant?): Drop {
        val me = me()
        if (failNextDrops > 0) {
            failNextDrops--
            throw PoopalzError.unreachable()
        }
        drops[clientId]?.let { return it }
        val now = logNow()
        if (at != null && at < now.minus(1, ChronoUnit.DAYS)) throw PoopalzError(400, "stale_drop", "That drop is more than a day old.")
        val drop = Drop(makeId("drop"), type, minOf(at ?: now, now), pals.count { to == null || it.id in to })
        drops[clientId] = drop
        items = listOf(FeedItem(drop.id, Person(me.id, me.name, me.handle), type, drop.at, mine = true)) + items
        return drop
    }

    override suspend fun feed(before: String?, limit: Int): FeedPage {
        me()
        val cutoff = before?.let(Instant::parse)
        val page = items.sortedByDescending { it.at }.filter { cutoff == null || it.at < cutoff }.take(limit)
        return FeedPage(page, if (page.size == limit) InstantSerializer.text(page.last().at) else null)
    }

    private fun changeReactions(dropId: String, change: (List<Reaction>) -> List<Reaction>) {
        val me = me().id
        items = items.map { item -> if (item.id == dropId) item.copy(reactions = change(item.reactions.filter { it.from.id != me })) else item }
    }

    override suspend fun react(dropId: String, emoji: String) {
        val me = me()
        if (items.none { it.id == dropId }) throw PoopalzError(404, "drop_not_found", "That drop is gone.")
        changeReactions(dropId) { it + Reaction(Person(me.id, me.name), emoji, logNow()) }
    }

    override suspend fun unreact(dropId: String) = changeReactions(dropId) { it }

    override suspend fun log(): SealedLog? {
        me()
        return saved
    }

    override suspend fun saveLog(baseVersion: Long, keyId: String, blob: String): Long {
        me()
        val current = saved
        if (baseVersion != (current?.version ?: 0L) || (current != null && current.keyId != keyId)) throw conflict()
        return (baseVersion + 1).also { saved = SealedLog(it, keyId, blob) }
    }

    override suspend fun deleteLog(version: Long) {
        me()
        if (saved?.version == version) saved = null
        if (saved != null) throw conflict()
    }

    private fun conflict() = PoopalzError(409, "log_conflict", "Another phone saved this log first. Read it again.")

    companion object {
        /** Handles somebody else has. */
        val TAKEN = setOf("ari", "ethangoldshitz", "mayadays", "joshm", "oren")
    }
}
