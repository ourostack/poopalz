package com.poopalz.core

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import java.time.Duration
import java.time.Instant
import java.time.temporal.ChronoUnit

enum class Tab { Drop, Feed, Pals, Me }
enum class Step { Hello, SignIn, Profile, Duo, Notifications }

/** A row in the feed: a drop, or a pal who joined you. */
sealed interface FeedEntry {
    val id: String
    val at: Instant

    data class Dropped(val item: FeedItem) : FeedEntry {
        override val id get() = item.id
        override val at get() = item.at
    }

    data class Joined(val pal: Pal, override val at: Instant) : FeedEntry {
        override val id get() = "joined-${pal.id}"
    }
}

/** Everything the screens draw. */
data class AppState(
    val account: Account? = null,
    val name: String? = null,
    /** Signed in, with the first-run steps behind you. */
    val onboarded: Boolean = false,
    val step: Step = Step.Hello,
    /** What Google calls you, to fill in for you. */
    val suggestedName: String = "",
    /** Why the last sign-in or invite link didn't work, for the step you're on. */
    val stepError: String? = null,
    /** An invite waiting for a yes, and who sent it. */
    val pendingInvite: String? = null,
    val inviter: Inviter? = null,
    val log: GutLog = GutLog(),
    val outbox: Outbox = Outbox(),
    val pals: List<Pal> = emptyList(),
    val feed: List<FeedItem> = emptyList(),
    val feedLoaded: Boolean = false,
    val feedEnded: Boolean = false,
    /** The drop a tapped notification asked to show. */
    val focusedDrop: String? = null,
    /** The last call couldn't reach the API. */
    val offline: Boolean = false,
    val tab: Tab = Tab.Drop,
    val telemetryOn: Boolean = true,
    val backup: Backup = Backup.Off,
) {
    /** The feed with "Sam joined" in its place among the drops, newest first. */
    val feedEntries: List<FeedEntry>
        get() {
            // Pals from before the oldest loaded drop wait for their page.
            val oldest = if (feedEnded) Instant.MIN else feed.minOfOrNull { it.at } ?: Instant.MIN
            val joins = pals.mapNotNull { pal -> pal.since?.takeIf { it >= oldest }?.let { FeedEntry.Joined(pal, it) } }
            return (feed.map(FeedEntry::Dropped) + joins).sortedByDescending { it.at }
        }
}

sealed interface DropOutcome {
    /** Sent; `recipients` is how many pals it reached. */
    data class Sent(val recipients: Int) : DropOutcome

    /** In the log, and waiting to tell your pals. */
    data object Queued : DropOutcome

    /** In the log, but the API refused to share it. */
    data class LoggedOnly(val words: String) : DropOutcome
}

/** Ways to part with a pal. A report blocks them too. */
enum class Parting { Remove, Block, Report }

/** What the phone does for pushes. */
interface PushTokens {
    /** This phone's token, or null when pushes aren't allowed or can't work here. */
    suspend fun token(): String?
    suspend fun stop()
}

/** What the app knows and does. The screens read `state`. Use it from one thread. */
class AppModel(
    val api: PoopalzService,
    private val files: AppFiles,
    private val keys: KeyVault,
    private val push: PushTokens,
    private val scope: CoroutineScope,
    private val build: String = "0",
    private val now: () -> Instant = ::logNow,
) {
    private val backup = LogBackup(api, keys)
    private var saved by files::saved
    private val mutable: MutableStateFlow<AppState>
    val state: StateFlow<AppState>
    private val current: AppState get() = mutable.value
    private var nextBefore: String? = null
    /** Proves who you are while you pick a name and handle. */
    private var proof: String? = null
    private var flushing = false
    private var retry: Job? = null
    private var backingUp: Job? = null

    init {
        // A backup restored to a new phone has the account but not its token: sign in again.
        val account = saved.account.takeIf { files.token != null }
        mutable = MutableStateFlow(
            AppState(
                account = account,
                name = saved.name,
                onboarded = account != null && saved.onboarded,
                step = if (account != null) Step.Duo else if (saved.name != null) Step.SignIn else Step.Hello,
                pendingInvite = saved.pendingInvite,
                log = account?.let { files.log(it.id) } ?: GutLog(),
                outbox = files.outbox,
                pals = if (account != null) saved.pals else emptyList(),
                telemetryOn = !saved.telemetryOff,
                backup = if (saved.backupOn) Backup.On else Backup.Off,
            ),
        )
        state = mutable.asStateFlow()
    }

    private fun set(change: AppState.() -> AppState) { mutable.value = current.change() }

    fun open(tab: Tab) = set { copy(tab = tab) }
    fun go(step: Step) = set { copy(step = step, stepError = null) }

    /** On launch, and each time the app comes back: sends what's waiting and reads what's new. */
    suspend fun refresh() {
        if (!current.onboarded) return
        flushOutbox(force = true)
        refreshPals()
        refreshFeed()
        syncBackup()
        registerForPush()
    }

    // Account

    suspend fun signIn(signIn: SignIn, name: String = "") {
        val result = api.signIn(signIn)
        set { copy(stepError = null, offline = false) }
        when (result) {
            is SignInResult.SignedIn -> {
                setAccount(result.account)
                if (saved.pushAsked) finishOnboarding() else set { copy(step = Step.Notifications) }
                acceptInvite()
                refreshPals()
                findBackup()
            }
            is SignInResult.New -> {
                // Whatever this phone remembers belongs to an account that's gone.
                forgetAccount()
                proof = result.proof
                set { copy(suggestedName = name.trim().substringBefore(" "), step = Step.Profile) }
            }
        }
    }

    /** Emails a link that works only on this phone, because only this phone has the secret it's opened with. */
    suspend fun sendSignInLink(email: String) {
        val secret = files.install.linkSecret ?: newSecret().also { files.install = files.install.copy(linkSecret = it) }
        set { copy(stepError = null) }
        api.sendSignInLink(email, sha256Hex(secret.toByteArray()))
    }

    private suspend fun openSignInLink(link: String) {
        if (current.account != null) return
        // Tapping a used link again mustn't take you out of picking your name.
        if (proof == null) go(Step.SignIn)
        try {
            signIn(SignIn.Link(link, files.install.linkSecret.orEmpty()))
            files.install = files.install.copy(linkSecret = null)
        } catch (error: PoopalzError) {
            set { copy(stepError = error.message) }
        }
    }

    /** Makes your account once you've signed in, then adds the pal whose invite brought you here. */
    suspend fun createAccount(name: String, handle: String) {
        val proof = proof ?: return go(Step.SignIn)
        try {
            setAccount(api.createAccount(name, handle, proof))
        } catch (error: PoopalzError) {
            if (error.isProofExpired) {
                this.proof = null
                set { copy(step = Step.SignIn, stepError = error.message) }
            }
            throw error
        }
        this.proof = null
        set { copy(offline = false, step = Step.Duo) }
        count(ProductEvent.SignupDone)
        acceptInvite()
    }

    /** Someone who came from an invite said yes by joining. If it can't be added yet, Pals asks again later. */
    private suspend fun acceptInvite() {
        val code = current.pendingInvite ?: return
        try {
            addPal(code)
            setInvite(null)
        } catch (error: PoopalzError) {
            set { copy(stepError = error.message) }
            if (!Outbox.shouldRetry(error)) setInvite(null)
        }
    }

    fun finishOnboarding() {
        saved = saved.copy(onboarded = true)
        set { copy(onboarded = true) }
        scope.launch { registerForPush() }
    }

    /** Signs this phone out. Your account, pals and the log on this phone stay. */
    suspend fun signOut() {
        try { api.signOut(files.install.pushToken) } catch (_: PoopalzError) {}
        push.stop()
        forgetAccount()
    }

    private fun forgetAccount() {
        retry?.cancel()
        backingUp?.cancel()
        // Whoever signs in next must not send the waiting drops as themselves.
        files.outbox = Outbox()
        files.install = files.install.copy(token = null, pushToken = null)
        saved = Saved(name = saved.name, pushAsked = saved.pushAsked, telemetryOff = saved.telemetryOff, pendingInvite = saved.pendingInvite)
        nextBefore = null
        mutable.value = AppState(name = saved.name, step = Step.SignIn, telemetryOn = !saved.telemetryOff, pendingInvite = current.pendingInvite, inviter = current.inviter)
    }

    private fun setAccount(account: Account) {
        saved = saved.copy(account = account, name = account.name)
        set { copy(account = account, name = account.name, log = files.log(account.id)) }
    }

    suspend fun updateProfile(name: String, handle: String) = setAccount(api.updateMe(name, handle))

    /** Deletes your account on the server and everything on this phone. */
    suspend fun deleteAccount() {
        try {
            api.deleteMe()
        } catch (error: PoopalzError) {
            if (!error.isUnauthorized) throw error // Unauthorized: it's gone already.
        }
        current.account?.let {
            files.deleteLog(it.id)
            keys.forget(it.id)
        }
        push.stop()
        forgetAccount()
        saved = Saved()
        set { AppState() }
    }

    // Drops

    /** Logs the drop first, then tells your pals (null for all of them). If that can't happen now, it waits. */
    suspend fun drop(type: PooType, to: List<String>?): Pair<String, DropOutcome> {
        val entry = GutLogEntry(type = type, at = now())
        changeLog { add(entry) }
        count(ProductEvent.DropLogged)
        val waiting = OutboxDrop(type, to, entry.at, entry.id)
        return entry.id to try {
            val drop = api.sendDrop(type, to, waiting.id)
            delivered(drop, entry.id)
            DropOutcome.Sent(drop.recipientCount ?: to?.size ?: current.pals.size)
        } catch (error: PoopalzError) {
            noteFailure(error)
            if (Outbox.shouldRetry(error) && current.account != null) {
                setOutbox(current.outbox.add(waiting).failed(waiting.id, now()))
                DropOutcome.Queued
            } else {
                DropOutcome.LoggedOnly("Logged privately. ${error.message}")
            }
        }
    }

    private fun delivered(drop: Drop, logEntry: String?) {
        if (logEntry != null) changeLog { link(logEntry, drop.id) }
        val me = current.account ?: return
        val item = FeedItem(drop.id, Person(me.id, me.name, me.handle), drop.type, drop.at, mine = true)
        set { copy(offline = false, feed = if (feed.any { it.id == drop.id }) feed else (feed + item).sortedByDescending { it.at }) }
    }

    private fun setOutbox(outbox: Outbox) {
        files.outbox = outbox
        set { copy(outbox = outbox) }
        retry?.cancel()
        val next = outbox.nextAttempt ?: return
        retry = scope.launch {
            delay(Duration.between(now(), next).toMillis().coerceAtLeast(1_000))
            retry = null // This round reschedules itself, and mustn't cancel itself doing so.
            flushOutbox()
        }
    }

    /** Sends what's waiting. `force` when the network or the app just came back. A resend never makes a second drop. */
    suspend fun flushOutbox(force: Boolean = false) {
        if (flushing || current.account == null || current.outbox.items.isEmpty()) return
        flushing = true
        try {
            val started = current.outbox.items.mapTo(HashSet()) { it.id }
            var left = current.outbox.fresh(now())
            for (item in left.items.filter { force || it.nextAttempt <= now() }) {
                try {
                    delivered(api.sendDrop(item.type, item.to, item.id, item.at), item.logEntry)
                    left = left.remove(item.id)
                } catch (error: PoopalzError) {
                    noteFailure(error)
                    if (current.account == null) return
                    left = if (Outbox.shouldRetry(error)) left.failed(item.id, now()) else left.remove(item.id)
                    if (error.code == PoopalzError.UNREACHABLE) break
                }
            }
            // A drop made while this ran waits too.
            setOutbox(Outbox(left.items + current.outbox.items.filter { it.id !in started }))
        } finally {
            flushing = false
        }
    }

    /** Adds the private details to a logged drop. Pals never see them. */
    fun addDetails(entry: String, bristol: BristolType?, notices: Set<GutNotice>) = changeLog { edit(entry, bristol?.number, notices, now()) }

    /** Forgets every drop and detail, here and in the backup. */
    fun clearLog() = changeLog { clear(now()) }

    private fun changeLog(change: GutLog.() -> GutLog) {
        val account = current.account ?: return
        val log = current.log.change()
        files.saveLog(account.id, log)
        set { copy(log = log) }
        backUpSoon()
    }

    // The backup

    private fun setBackup(state: Backup) {
        saved = saved.copy(backupOn = state != Backup.Off && state != Backup.Deleted, backedUp = saved.backedUp && state != Backup.Deleted && state != Backup.Off)
        set { copy(backup = state) }
    }

    private fun backUpSoon() {
        if (current.backup != Backup.On) return
        backingUp?.cancel()
        backingUp = scope.launch {
            delay(3_000)
            syncBackup()
        }
    }

    /** Signing in on a phone when there's a backup brings the log back. */
    private suspend fun findBackup() {
        try {
            if (api.log() != null) turnOnBackup()
        } catch (error: PoopalzError) {
            noteFailure(error)
        }
    }

    suspend fun turnOnBackup() {
        saved = saved.copy(backedUp = false)
        syncBackup(force = true)
    }

    /** Stops, and deletes the backup. The log on this phone stays. */
    suspend fun turnOffBackup() {
        backup.delete()
        setBackup(Backup.Off)
    }

    /** Deletes a backup nobody has the key to any more, and makes a new one from this phone. */
    suspend fun startBackupOver() {
        turnOffBackup()
        turnOnBackup()
    }

    suspend fun pasteBackupKey(text: String) {
        val account = current.account ?: return
        backup.paste(account.id, text)
        turnOnBackup()
    }

    /** The key to copy to another phone. */
    suspend fun backupKey(): String? {
        val account = current.account ?: return null
        val server = api.log() ?: return null
        return keys.keys(account.id).find { it.id == server.keyId }?.text
    }

    private suspend fun syncBackup(force: Boolean = false) {
        val account = current.account ?: return
        if (!force && !saved.backupOn) return
        val round = try {
            backup.sync(account.id, current.log, saved.backedUp)
        } catch (error: PoopalzError) {
            noteFailure(error)
            if (force) throw error
            return
        }
        // Someone may have signed out meanwhile.
        if (current.account?.id != account.id) return
        round.log?.let { theirs ->
            val log = current.log.merge(theirs)
            files.saveLog(account.id, log)
            set { copy(log = log) }
            saved = saved.copy(backedUp = true)
        }
        setBackup(round.state)
    }

    // Pals

    suspend fun refreshPals() {
        if (current.account == null) return
        try {
            setPals(api.pals())
            set { copy(offline = false) }
        } catch (error: PoopalzError) {
            noteFailure(error)
        }
    }

    private fun setPals(pals: List<Pal>) {
        saved = saved.copy(pals = pals)
        set { copy(pals = pals) }
    }

    suspend fun addPal(input: String): Pal {
        val code = Links.codeFromInput(input) ?: throw PoopalzError(400, "bad_code", "That doesn't look like a pal code.")
        val pal = api.addPal(code)
        set { copy(stepError = null) }
        if (current.pals.none { it.id == pal.id }) {
            setPals(current.pals + pal)
            count(ProductEvent.InviteAccepted)
        }
        return pal
    }

    suspend fun part(pal: Pal, way: Parting) {
        if (way == Parting.Remove) api.removePal(pal.id) else api.block(pal.id, report = way == Parting.Report)
        setPals(current.pals.filter { it.id != pal.id })
        set { copy(feed = feed.filter { it.from.id != pal.id }) }
    }

    private fun setInvite(code: String?) {
        saved = saved.copy(pendingInvite = code)
        set { copy(pendingInvite = code, inviter = null) }
    }

    fun dismissInvite() = setInvite(null)

    /** A link opened the app: an emailed sign-in, or a pal's invite, which waits for a yes here or by finishing first run. */
    fun open(link: String) {
        Links.signInToken(link)?.let { token ->
            scope.launch { openSignInLink(token) }
            return
        }
        Links.inviteCode(link)?.let(::invited)
    }

    /** Google Play said an invite brought this install. */
    fun installedFrom(referrer: String?) {
        files.install = files.install.copy(referrerRead = true)
        if (current.pendingInvite == null) referrer?.let(Links::codeFromReferrer)?.let(::invited)
    }

    val referrerRead: Boolean get() = files.install.referrerRead

    private fun invited(code: String) {
        if (code == current.account?.inviteCode) return
        setInvite(code)
        if (current.onboarded) open(Tab.Pals)
        scope.launch { if (current.account != null && !current.onboarded) acceptInvite() else findInviter() }
    }

    /** Learns who the waiting invite is from. */
    suspend fun findInviter() {
        val code = current.pendingInvite ?: return
        if (current.inviter != null) return
        val inviter = try { api.inviter(code) } catch (_: PoopalzError) { return }
        if (current.pendingInvite == code) set { copy(inviter = inviter) }
    }

    // Feed

    suspend fun refreshFeed() {
        if (current.account == null) return
        try {
            val page = api.feed(null, PAGE)
            nextBefore = page.nextBefore
            set { copy(feed = page.items, feedEnded = page.nextBefore == null, offline = false) }
        } catch (error: PoopalzError) {
            noteFailure(error)
        }
        set { copy(feedLoaded = true) }
    }

    suspend fun loadMoreFeed() {
        val before = nextBefore ?: return
        nextBefore = null // So two rows coming into view ask once.
        try {
            val page = api.feed(before, PAGE)
            nextBefore = page.nextBefore
            set { copy(feed = (feed + page.items).distinctBy { it.id }, feedEnded = page.nextBefore == null) }
        } catch (error: PoopalzError) {
            nextBefore = before
            noteFailure(error)
        }
    }

    /** Your one reaction on a drop: a new emoji replaces your old one, and the same emoji again takes it off. */
    suspend fun react(dropId: String, emoji: String) {
        val me = current.account ?: return
        val before = current.feed.find { it.id == dropId }?.reactions ?: return
        val removing = before.any { it.from.id == me.id && it.emoji == emoji }
        val others = before.filter { it.from.id != me.id }
        setReactions(dropId, if (removing) others else others + Reaction(Person(me.id, me.name), emoji, now()))
        try {
            if (removing) api.unreact(dropId) else api.react(dropId, emoji)
        } catch (error: PoopalzError) {
            setReactions(dropId, before)
            noteFailure(error)
            throw error
        }
    }

    private fun setReactions(dropId: String, reactions: List<Reaction>) =
        set { copy(feed = feed.map { if (it.id == dropId) it.copy(reactions = reactions) else it }) }

    /** A tapped notification: show its drop in the feed. */
    fun open(push: PushRoute) {
        set { copy(tab = Tab.Feed, focusedDrop = push.dropId) }
        scope.launch {
            refreshPals()
            refreshFeed()
        }
    }

    fun dropShown() = set { copy(focusedDrop = null) }

    // Pushes

    /** The person answered whether they want pushes. */
    fun answeredPush() {
        saved = saved.copy(pushAsked = true)
        finishOnboarding()
    }

    suspend fun registerForPush() {
        if (current.account == null) return
        val token = push.token() ?: return
        files.install = files.install.copy(pushToken = token)
        try { api.registerDevice(token) } catch (_: PoopalzError) {} // The next launch tries again.
    }

    // What the app tells us about itself

    fun setTelemetry(on: Boolean) {
        saved = saved.copy(telemetryOff = !on)
        set { copy(telemetryOn = on) }
    }

    /** Adds one to today's count. A count lost while offline stays lost. */
    fun count(event: ProductEvent) {
        if (!current.telemetryOn) return
        scope.launch { try { api.count(event, build) } catch (_: PoopalzError) {} }
    }

    private fun noteFailure(error: PoopalzError) {
        if (error.code == PoopalzError.UNREACHABLE) set { copy(offline = true) }
        // This phone was signed out, or the account is gone: keep the name and log, and ask to sign in again.
        if (error.isUnauthorized) forgetAccount()
    }

    /** A few weeks of drops, for screenshots. */
    fun seedDemoLog() {
        if (current.log.count > 0) return
        val types = listOf(PooType.GoodOl, PooType.Perfect, PooType.Coffee, PooType.GoodOl, PooType.Pizza, PooType.Giant, PooType.GoodOl, PooType.Beer, PooType.Perfect, PooType.Spicy, PooType.GoodOl, PooType.Gassy)
        val start = now()
        changeLog {
            (1L..29L).fold(add(GutLogEntry(type = PooType.Watery, at = start.minus(3, ChronoUnit.HOURS), bristol = 6))) { log, day ->
                val bristol = if (day % 3 == 0L) (if (day % 2 == 0L) 4 else 3) else null
                log.add(GutLogEntry(type = types[(day % types.size).toInt()], at = start.minus(day * 24 - 1, ChronoUnit.HOURS), bristol = bristol))
            }
        }
    }

    private companion object { const val PAGE = 30 }
}
