package com.poopalz.core

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancel
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class ModelTest {
    @get:org.junit.Rule val folder = TemporaryFolder()
    private val scope = CoroutineScope(Dispatchers.Unconfined + Job())
    private val ari = Account("me-1", "Ari", "poopalz_ari", "ari12345", listOf("google"))
    private var pushStopped = false
    private val push = object : PushTokens {
        override suspend fun token() = "fcm-token"
        override suspend fun stop() { pushStopped = true }
    }

    /** One phone: its files, its keys and an app on them. */
    private inner class Phone(name: String, val api: FakePoopalz, val keys: KeyVault = MemoryKeys()) {
        private val dir = File(folder.root, name)
        fun files() = AppFiles(File(dir, "files"), File(dir, "local"))
        fun open() = AppModel(api, files(), keys, push, scope)
        /** Someone who has an account signs in and says no to pushes. */
        suspend fun signedIn() = open().also {
            it.signIn(SignIn.Google("token", "nonce"))
            it.answeredPush()
            files().token = "token"
        }
    }

    @After fun stop() = scope.cancel()

    @Test
    fun `someone new picks a name, joins the pal who invited them and lands in the app`() = runBlocking {
        val api = FakePoopalz(FakePoopalz.Seed(invites = FakePoopalz.Seed.crowd().invites))
        val app = Phone("a", api).open()
        assertEquals(Step.Hello, app.state.value.step)
        app.installedFrom("utm_source=x&invite=oren4242")
        assertEquals(Inviter("Oren", "oren"), app.state.value.inviter)
        app.signIn(SignIn.Google("token", "nonce"), "Ari Mendelow")
        assertEquals(Step.Profile, app.state.value.step)
        assertEquals("Ari", app.state.value.suggestedName)
        app.createAccount("Ari", "poopalz_ari")
        assertEquals(Step.Duo, app.state.value.step)
        assertEquals(listOf("Oren"), app.state.value.pals.map { it.name })
        assertNull(app.state.value.pendingInvite)
        assertFalse(app.state.value.onboarded)
        app.answeredPush()
        assertTrue(app.state.value.onboarded)
        assertEquals(listOf("fcm-token"), api.devices)
        assertEquals(listOf(ProductEvent.SignupDone, ProductEvent.InviteAccepted), api.counted)
    }

    @Test
    fun `an emailed link signs in on the phone that asked for it`() = runBlocking {
        val api = FakePoopalz(account = ari)
        var link = ""
        api.onLink = { link = it }
        val app = Phone("a", api).open()
        app.sendSignInLink("ari@example.com")
        val other = Phone("b", api).open()
        other.open(link)
        assertNull(other.state.value.account)
        assertNotNull(other.state.value.stepError)
        app.open(link)
        assertEquals("Ari", app.state.value.account?.name)
        assertEquals(Step.Notifications, app.state.value.step)
    }

    @Test
    fun `an invite waits for a yes once you're in, and survives a restart`() = runBlocking {
        val phone = Phone("a", FakePoopalz(FakePoopalz.Seed.crowd(), ari))
        phone.signedIn().open("https://poopalz.com/p/oren4242")
        val app = phone.open()
        assertEquals("oren4242", app.state.value.pendingInvite)
        app.findInviter()
        assertEquals("Oren", app.state.value.inviter?.name)
        assertEquals(3, app.state.value.pals.size)
        app.open("https://poopalz.com/p/ari12345")
        assertEquals("your own link changes nothing", "oren4242", app.state.value.pendingInvite)
    }

    @Test
    fun `a drop made offline waits, then goes once`() = runBlocking {
        val api = FakePoopalz(FakePoopalz.Seed.crowd(), ari)
        val app = Phone("a", api).signedIn()
        app.refreshPals()
        api.offline = true
        assertEquals(DropOutcome.Queued, app.drop(PooType.Giant, null).second)
        assertTrue(app.state.value.offline)
        assertEquals(1, app.state.value.log.count)
        app.flushOutbox(force = true)
        assertEquals(1, app.state.value.outbox.items.size)
        api.offline = false
        app.flushOutbox(force = true)
        assertEquals(0, app.state.value.outbox.items.size)
        assertEquals(1, api.dropsMade)
        assertNotNull(app.state.value.log.entries.single().dropID)
        assertEquals(DropOutcome.Sent(3), app.drop(PooType.Coffee, null).second)
    }

    @Test
    fun `the next person on a phone never sees the last one's log, and coming back brings yours`() = runBlocking {
        val phone = Phone("a", FakePoopalz(account = ari))
        val app = phone.signedIn()
        app.drop(PooType.Perfect, null)
        app.signOut()
        assertTrue(pushStopped)
        assertEquals(0, app.state.value.log.count)
        assertEquals(Step.SignIn, app.state.value.step)
        val next = AppModel(FakePoopalz(account = ari.copy(id = "me-2", name = "Sam")), phone.files(), MemoryKeys(), push, scope)
        next.signIn(SignIn.Google("token", "nonce"))
        assertEquals(0, next.state.value.log.count)
        next.signOut()
        app.signIn(SignIn.Google("token", "nonce"))
        assertEquals(1, app.state.value.log.count)
    }

    @Test
    fun `a sign-out from the server asks to sign in again and keeps the log`() = runBlocking {
        val api = FakePoopalz(account = ari)
        val phone = Phone("a", api)
        val app = phone.signedIn()
        app.drop(PooType.Perfect, null)
        api.deleteMe()
        app.refreshPals()
        assertNull(app.state.value.account)
        assertEquals("Ari", app.state.value.name)
        assertEquals(1, phone.files().log("me-1").count)
    }

    @Test
    fun `a second phone with the key gets the log, and both keep each other's drops`() = runBlocking {
        val api = FakePoopalz(account = ari)
        val shared = MemoryKeys()
        val first = Phone("a", api, shared).signedIn()
        first.drop(PooType.Perfect, null)
        assertEquals(Backup.Off, first.state.value.backup)
        first.turnOnBackup()
        assertEquals(Backup.On, first.state.value.backup)
        val second = Phone("b", api, shared).signedIn()
        assertEquals(Backup.On, second.state.value.backup)
        assertEquals(1, second.state.value.log.count)
        second.drop(PooType.Coffee, null)
        second.turnOnBackup()
        first.refresh()
        assertEquals(listOf(PooType.Perfect, PooType.Coffee), first.state.value.log.entries.map { it.type })
    }

    @Test
    fun `a phone without the key leaves the backup alone until the key is pasted`() = runBlocking {
        val api = FakePoopalz(account = ari)
        val first = Phone("a", api).signedIn()
        first.drop(PooType.Perfect, null)
        first.turnOnBackup()
        val before = api.log()
        val second = Phone("b", api).signedIn()
        assertEquals(Backup.NeedsKey, second.state.value.backup)
        second.drop(PooType.Coffee, null)
        second.refresh()
        assertEquals(before, api.log())
        val wrong = runCatching { second.pasteBackupKey(LogKey.random().text) }.exceptionOrNull() as PoopalzError
        assertEquals("wrong_key", wrong.code)
        second.pasteBackupKey(first.backupKey()!!)
        assertEquals(Backup.On, second.state.value.backup)
        assertEquals(2, second.state.value.log.count)
    }

    @Test
    fun `a backup deleted on one phone stops on the other and stays deleted`() = runBlocking {
        val api = FakePoopalz(account = ari)
        val shared = MemoryKeys()
        val first = Phone("a", api, shared).signedIn()
        first.drop(PooType.Perfect, null)
        first.turnOnBackup()
        val second = Phone("b", api, shared).signedIn()
        first.turnOffBackup()
        second.refresh()
        assertEquals(Backup.Deleted, second.state.value.backup)
        second.refresh()
        assertNull(api.log())
        assertEquals("the log stays", 1, second.state.value.log.count)
        second.turnOnBackup()
        assertNotNull(api.log())
    }

    @Test
    fun `a pal's own drops leave with them`() = runBlocking {
        val app = Phone("a", FakePoopalz(FakePoopalz.Seed.crowd(), ari)).signedIn()
        app.refresh()
        val ethan = app.state.value.pals.first()
        app.part(ethan, Parting.Block)
        assertFalse(app.state.value.pals.contains(ethan))
        assertTrue(app.state.value.feed.none { it.from.id == ethan.id })
    }

    @Test
    fun `the same reaction twice takes it off, and a failed one goes back`() = runBlocking {
        val api = FakePoopalz(FakePoopalz.Seed.crowd(), ari)
        val app = Phone("a", api).signedIn()
        app.refresh()
        fun mine() = app.state.value.feed.first { it.id == "d3" }.reactions.map { it.emoji }
        app.react("d3", "🔥")
        app.react("d3", "👏")
        assertEquals(listOf("👏"), mine())
        api.offline = true
        assertNotNull(runCatching { app.react("d3", "👏") }.exceptionOrNull())
        assertEquals(listOf("👏"), mine())
        api.offline = false
        app.react("d3", "👏")
        assertEquals(emptyList<String>(), mine())
    }

    @Test
    fun `deleting your account leaves nothing on the phone`() = runBlocking {
        val phone = Phone("a", FakePoopalz(account = ari))
        val app = phone.signedIn()
        app.drop(PooType.Perfect, null)
        app.deleteAccount()
        assertEquals(AppState(), app.state.value)
        assertEquals(0, phone.files().log("me-1").count)
        assertNull(phone.files().token)
        assertEquals(Saved(), phone.files().saved)
    }
}
