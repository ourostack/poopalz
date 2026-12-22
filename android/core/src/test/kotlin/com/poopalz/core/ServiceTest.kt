package com.poopalz.core

import com.sun.net.httpserver.HttpServer
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.net.InetSocketAddress
import java.time.Instant

private suspend fun failure(call: suspend () -> Unit): PoopalzError {
    try {
        call()
    } catch (error: PoopalzError) {
        return error
    }
    fail("It should have failed.")
    throw AssertionError()
}

class LinksTest {
    @Test fun `invite links give their code`() {
        for (link in listOf("https://poopalz.com/p/k3x9qa2m", "https://www.poopalz.com/p/K3X9QA2M/", "http://poopalz.com/p/k3x9qa2m?ref=x", "poopalz://p/k3x9qa2m")) {
            assertEquals(link, "k3x9qa2m", Links.inviteCode(link))
        }
        for (link in listOf("https://example.com/p/ABC123", "https://poopalz.com/q/ABC123", "https://poopalz.com/p/", "https://poopalz.org/p/ABC")) {
            assertNull(link, Links.inviteCode(link))
        }
    }

    @Test fun `typed and pasted codes`() {
        assertEquals("abcd1234", Links.codeFromInput("  ABCD1234 \n"))
        assertEquals("xyz78901", Links.codeFromInput("poopalz.com/p/xyz78901"))
        for (input in listOf("no spaces please", "💩💩💩", "")) assertNull(input, Links.codeFromInput(input))
    }

    @Test fun `the invite survives an install from Google Play`() {
        assertEquals("k3x9qa2m", Links.codeFromReferrer("invite=k3x9qa2m"))
        assertEquals("k3x9qa2m", Links.codeFromReferrer("utm_source=poopalz&invite=k3x9qa2m"))
        assertNull(Links.codeFromReferrer("utm_source=google-play&utm_medium=organic"))
    }

    @Test fun `only our sign-in links carry a secret`() {
        val secret = "a".repeat(43)
        assertEquals(secret, Links.signInToken("https://poopalz.com/signin#$secret"))
        assertNull(Links.signInToken("https://example.com/signin#$secret"))
        assertNull(Links.signInToken("https://poopalz.com/signin"))
    }
}

class HandleTest {
    @Test fun `cleaned as stored`() {
        for ((input, handle) in listOf("@Turd_Ferguson " to "turd_ferguson", "ARI" to "ari", "ari-7k2" to "ari-7k2")) {
            assertEquals(handle, Handle.clean(input))
            assertNull(Handle.problem(handle))
        }
        for (bad in listOf("", "ab", "-ari", "ari_", "a b c", "ärï", "💩💩💩", "x".repeat(21))) assertNotNull(bad, Handle.problem(bad))
    }

    @Test fun `a first guess from the name`() {
        assertEquals("arimendelow", Handle.suggestion("Ari Mendelow"))
        assertEquals("zoe", Handle.suggestion("Zoë"))
        assertEquals("", Handle.suggestion("💩"))
        assertEquals("", Handle.suggestion("Al"))
    }
}

class PushRouteTest {
    @Test fun `routes to a drop, or to pals`() {
        assertEquals(PushRoute(PushRoute.Kind.Drop, "d1"), PushRoute.of("drop", "d1"))
        assertEquals(PushRoute(PushRoute.Kind.Pal, null), PushRoute.of("pal", null))
        assertNull(PushRoute.of("party", "d2"))
        assertNull(PushRoute.of("drop", null))
    }
}

class OutboxTest {
    private val now = Instant.parse("2026-12-20T18:00:00Z")
    private fun drop(id: String, secondsAgo: Long = 0) = OutboxDrop(PooType.Baby, null, now.minusSeconds(secondsAgo), id = id)

    @Test fun `adding twice keeps one, and stale drops are let go`() {
        val outbox = Outbox().add(drop("new", 60)).add(drop("new", 60)).add(drop("old", 90_000))
        assertEquals(2, outbox.items.size)
        assertEquals(listOf("new"), outbox.fresh(now).items.map { it.id })
    }

    @Test fun `a failure waits longer each time, up to fifteen minutes`() {
        assertEquals(listOf(5L, 10L, 40L, 900L), listOf(1, 2, 4, 30).map { Outbox.backoff(it).seconds })
        assertEquals(now.plusSeconds(10), Outbox().add(drop("a")).failed("a", now).failed("a", now).nextAttempt)
    }

    @Test fun `only what the API might take later is retried`() {
        for (status in listOf(0, 401, 429, 503)) assertTrue("$status", Outbox.shouldRetry(PoopalzError(status, "", "")))
        assertFalse(Outbox.shouldRetry(PoopalzError(400, "stale_drop", "")))
    }

    @Test fun `survives a restart`() {
        val outbox = Outbox().add(drop("a")).add(OutboxDrop(PooType.Giant, listOf("x"), now, logEntry = "E")).failed("a", now)
        assertEquals(outbox, PoopalzJson.decodeFromString<Outbox>(PoopalzJson.encodeToString(outbox)))
    }
}

/** The live client against a real local server. */
class HttpPoopalzTest {
    private class Asked(val method: String, val path: String, val authorization: String?, val body: String)
    private class Tokens(override var token: String?) : TokenStore

    private val asked = ArrayList<Asked>()
    private var answer = 200 to "{}"
    private val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0).apply {
        createContext("/") { http ->
            asked += Asked(http.requestMethod, http.requestURI.toString(), http.requestHeaders.getFirst("Authorization"), http.requestBody.readBytes().decodeToString())
            val bytes = answer.second.toByteArray()
            http.sendResponseHeaders(answer.first, bytes.size.toLong())
            http.responseBody.use { it.write(bytes) }
        }
        start()
    }
    private val tokens = Tokens("t0k")
    private val api = HttpPoopalz(tokens, "http://127.0.0.1:${server.address.port}")

    @After fun stop() = server.stop(0)

    @Test fun `signing in keeps the token, and someone new gets a proof instead`() = runBlocking {
        tokens.token = null
        answer = 200 to """{"proof":"p1"}"""
        assertEquals(SignInResult.New("p1"), api.signIn(SignIn.Link("l", "v")))
        assertEquals("""{"link":"l","verifier":"v"}""", asked[0].body)
        assertNull(tokens.token)
        answer = 200 to """{"token":"new","me":{"id":"u1","name":"Ari","handle":"ari","inviteCode":"ARI1","pooCount":0,"signIns":["google"]}}"""
        assertEquals("u1", (api.signIn(SignIn.Google("t", "n")) as SignInResult.SignedIn).account.id)
        assertEquals("""{"google":{"idToken":"t","nonce":"n"}}""", asked[1].body)
        assertEquals("new", tokens.token)
    }

    @Test fun `counts and reports never carry the token`() = runBlocking {
        answer = 202 to """{"ok":true}"""
        api.count(ProductEvent.DropLogged, "12")
        assertEquals(202, api.sendDiagnostic("{}"))
        assertEquals(listOf(null, null), asked.map { it.authorization })
        assertEquals("""{"name":"drop_logged","build":"12"}""", asked[0].body)
    }

    @Test fun `drops say who they're for and when`() = runBlocking {
        answer = 201 to """{"drop":{"id":"d1","type":"spicy","at":"2026-12-20T17:00:00Z","recipientCount":3}}"""
        assertEquals(3, api.sendDrop(PooType.Spicy, null, "c1").recipientCount)
        api.sendDrop(PooType.Spicy, listOf("p1"), "c2", Instant.EPOCH)
        assertEquals("Bearer t0k", asked[0].authorization)
        assertEquals("""{"type":"spicy","to":"all","clientId":"c1"}""", asked[0].body)
        assertEquals("""{"type":"spicy","to":["p1"],"clientId":"c2","at":"1970-01-01T00:00:00.000Z"}""", asked[1].body)
    }

    @Test fun `errors carry their words, and server trouble reads as unreachable`() = runBlocking {
        answer = 404 to """{"error":{"code":"not_found","message":"No pal has that code."}}"""
        assertEquals("No pal has that code.", failure { api.addPal("nope") }.message)
        answer = 503 to "<html>"
        assertEquals(PoopalzError.UNREACHABLE, failure { api.pals() }.code)
        answer = 200 to "<html>"
        assertEquals("bad_response", failure { api.pals() }.code)
    }

    @Test fun `no token, no call`() = runBlocking {
        tokens.token = null
        assertEquals("signed_out", failure { api.pals() }.code)
        assertTrue(asked.isEmpty())
    }

    @Test fun `deleting the account forgets its token`() = runBlocking {
        api.deleteMe()
        assertEquals("DELETE", asked[0].method)
        assertNull(tokens.token)
    }

    @Test fun `the backed-up log`() = runBlocking {
        answer = 200 to """{"log":null}"""
        assertNull(api.log())
        answer = 200 to """{"version":8}"""
        assertEquals(8L, api.saveLog(7, "k", "b"))
        assertEquals("""{"baseVersion":7,"keyId":"k","blob":"b"}""", asked[1].body)
        api.deleteLog(8)
        assertEquals("/v1/log?version=8", asked[2].path)
    }

    @Test fun `the feed reads and pages`() = runBlocking {
        answer = 200 to """{"items":[{"id":"d1","from":{"id":"u1","name":"Ethan"},"type":"goodOl","at":"2026-12-20T17:00:00.123Z","mine":false,
            "reactions":[{"from":{"id":"me","name":"Me"},"emoji":"🧻","at":"2026-12-20T17:01:00Z"},{"from":{"id":"x","name":"X"},"emoji":"🙌","at":"2026-12-20T17:01:00Z"}]}],
            "nextBefore":"2026-12-20T17:00:00.123Z"}"""
        val page = api.feed("2026-12-20T18:00:00.000Z", 50)
        assertEquals("/v1/feed?limit=50&before=2026-12-20T18%3A00%3A00.000Z", asked[0].path)
        assertEquals(listOf(Tally("🙌", 1, false), Tally("🧻", 1, true)), page.items.single().tally("me"))
    }
}

class FakePoopalzTest {
    @Test fun `a whole journey`() = runBlocking {
        val fake = FakePoopalz(FakePoopalz.Seed.crowd())
        assertEquals("ari2", fake.checkHandle("ari").suggestion)
        fake.createAccount("Ari", "ari2", "p")
        val oren = fake.addPal("OREN4242")
        val at = logNow().minusSeconds(60)
        val drop = fake.sendDrop(PooType.GoodOl, null, "c1", at)
        assertEquals(drop, fake.sendDrop(PooType.GoodOl, null, "c1", at))
        assertEquals(4, drop.recipientCount)
        assertEquals(1, fake.dropsMade)
        fake.react("d1", "🔥")
        fake.react("d1", "🙌")
        assertEquals(listOf("🤢", "😂", "🙌"), fake.feed(null, 50).items.first { it.id == "d1" }.reactions.map { it.emoji })
        fake.removePal(oren.id)
        assertFalse(oren in fake.pals())
        val first = fake.feed(null, 2)
        assertEquals(listOf("d2", "d3"), fake.feed(first.nextBefore, 3).items.map { it.id })
        fake.offline = true
        assertEquals(PoopalzError.UNREACHABLE, failure { fake.pals() }.code)
    }

    @Test fun `two phones can't overwrite each other's backup`() = runBlocking {
        val fake = FakePoopalz()
        fake.createAccount("Ari", "ari2", "p")
        val version = fake.saveLog(0, "k", "one")
        assertEquals("log_conflict", failure { fake.saveLog(0, "k", "two") }.code)
        assertEquals("log_conflict", failure { fake.saveLog(version, "other", "two") }.code)
        assertEquals("one", fake.log()?.blob)
    }
}
