package com.poopalz.core

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.time.Instant
import java.time.ZoneOffset.UTC

private val NOW: Instant = Instant.parse("2026-12-20T18:00:00Z")
private fun daysAgo(days: Double) = NOW.minusSeconds((days * 86_400).toLong())
private fun entry(days: Double, type: PooType, bristol: Int? = null, vararg notices: GutNotice) =
    GutLogEntry(at = daysAgo(days), bristol = bristol, notices = notices.toSet(), type = type)
private fun log(vararg entries: GutLogEntry) = entries.fold(GutLog(), GutLog::add)
/** One [type] a day, half way through each day. */
private fun daily(days: IntRange, type: PooType) = days.map { entry(it + 0.5, type) }.toTypedArray()

@Serializable private class Vectors(val seal: Seal, val merges: List<Merge>)
@Serializable private class Seal(val accountId: String, val key: String, val keyId: String, val plaintext: String, val blob: String)
@Serializable private class Merge(val name: String, val phone: GutLog, val server: GutLog, val merged: GutLog)

/** The examples in api/test/log-vectors.json, which the iPhone app's tests read too. */
class SharedFormatTest {
    private val vectors = PoopalzJson.decodeFromString<Vectors>(File(System.getProperty("poopalz.vectors")!!).readText())

    @Test fun `opens a log another app sealed`() {
        val seal = vectors.seal
        val key = LogKey.of(seal.key)!!
        assertEquals(seal.keyId, key.id)
        assertEquals(PoopalzJson.decodeFromString<GutLog>(seal.plaintext), key.open(seal.blob, seal.accountId))
        assertNull("another account", key.open(seal.blob, "someone-else"))
        assertNull("another key", LogKey.random().open(seal.blob, seal.accountId))
        assertNull("a newer format", key.open("Ag" + seal.blob.drop(2), seal.accountId))
    }

    @Test fun `seals a log it can open, differently every time`() {
        val key = LogKey.random()
        val log = log(entry(1.0, PooType.Giant, 2, GutNotice.Blood), entry(0.0, PooType.GoodOl))
        val blob = key.seal(log, "me")
        assertEquals(log, key.open(blob, "me"))
        assertNotEquals(blob, key.seal(log, "me"))
        assertEquals(key.id, LogKey.of(" ${key.text}\n")!!.id)
        assertNull(LogKey.of("not a key"))
    }

    @Test fun `merges as every app must`() {
        assertTrue(vectors.merges.isNotEmpty())
        for (merge in vectors.merges) assertEquals(merge.name, merge.merged, merge.phone.merge(merge.server))
    }

    @Test fun `writes dates with three decimals and leaves out what's empty`() {
        val json = PoopalzJson.encodeToString(log(GutLogEntry(at = NOW, id = "X", type = PooType.GoodOl)))
        assertEquals("""{"entries":[{"at":"2026-12-20T18:00:00.000Z","id":"X","notices":[],"type":"goodOl"}]}""", json)
    }
}

class GutLogTest {
    @Test fun `entries stay sorted, oldest first`() {
        val log = log(entry(1.0, PooType.GoodOl), entry(3.0, PooType.Baby), entry(2.0, PooType.Watery))
        assertEquals(listOf(PooType.Baby, PooType.Watery, PooType.GoodOl), log.entries.map { it.type })
    }

    @Test fun `an edit beats the last one even when the clock went back`() {
        val first = entry(1.0, PooType.GoodOl)
        val once = log(first).edit(first.id, 4, setOf(GutNotice.Pain), NOW)
        val twice = once.edit(first.id, 5, emptySet(), NOW.minusSeconds(60))
        assertEquals(5, once.merge(twice).entries.single().bristol)
        assertEquals(5, twice.merge(once).entries.single().bristol)
    }

    @Test fun `a delete stays deleted when another phone still has the entry`() {
        val edited = log(entry(1.0, PooType.GoodOl)).let { it.edit(it.entries[0].id, 4, emptySet(), NOW) }
        val behind = NOW.minusSeconds(300)
        assertEquals(0, edited.delete(edited.entries[0].id, behind).merge(edited).count)
        assertEquals(0, edited.merge(edited.clear(behind)).count)
    }

    @Test fun `a streak counts days in a row, and lasts until today's drop`() {
        fun streak(vararg days: Double) = log(*days.map { entry(it, PooType.GoodOl) }.toTypedArray()).streak(NOW, UTC)
        assertEquals(0, streak())
        assertEquals(3, streak(0.0, 0.1, 1.0, 2.0, 4.0))
        assertEquals(2, streak(1.0, 2.0))
        assertEquals(0, streak(2.0, 3.0))
    }

    @Test fun `your own Bristol pick beats the wheel's hint`() {
        assertEquals(StoolForm.Loose, entry(0.0, PooType.Baby, 6).form)
        assertEquals(StoolForm.Hard, entry(0.0, PooType.Baby).form)
        assertNull(entry(0.0, PooType.Stanky).form)
        assertNull(entry(0.0, PooType.Explosive).form)
    }

    @Test fun `form bands follow Rome IV`() {
        assertEquals("HHMMMLL", BristolType.entries.joinToString("") { it.form.name.take(1) })
        assertEquals(13, PooType.entries.map { it.emoji }.toSet().size)
    }
}

class GutReportTest {
    private fun lines(vararg entries: GutLogEntry) = GutReport(log(*entries), NOW).lines

    @Test fun `a new log has no usual yet`() = assertEquals(
        listOf("2 drops this week. Keep logging and we'll learn your usual.", "Mostly in the comfy middle."),
        lines(entry(1.0, PooType.GoodOl), entry(2.0, PooType.Perfect)),
    )

    @Test fun `a usual week`() = assertEquals("7 drops this week, about your usual.", lines(*daily(0..35, PooType.GoodOl)).first())

    @Test fun `a quiet week is fewer`() = assertEquals(
        "1 drop this week, fewer than your usual 7.",
        lines(*daily(7..34, PooType.GoodOl), entry(1.0, PooType.GoodOl)).first(),
    )

    @Test fun `a shift in form is said plainly`() = assertEquals(
        "Mostly on the loose side this week, where you're usually in the comfy middle.",
        lines(*daily(7..34, PooType.GoodOl), *daily(0..4, PooType.Watery)).last(),
    )
}

class RedFlagTest {
    private fun flags(vararg entries: GutLogEntry) = RedFlag.check(log(*entries), NOW, UTC)
    private val usual = daily(7..29, PooType.GoodOl)

    @Test fun `blood, black and pale are flagged, pain alone isn't, and old notices age`() {
        assertEquals(
            listOf(GutNotice.Blood, GutNotice.Black, GutNotice.Pale).map { RedFlag.Noticed(it) },
            flags(entry(2.0, PooType.GoodOl, 4, GutNotice.Blood, GutNotice.Pain), entry(3.0, PooType.GoodOl, null, GutNotice.Black), entry(4.0, PooType.GoodOl, null, GutNotice.Pale)),
        )
        assertEquals(emptyList<RedFlag>(), flags(entry(1.0, PooType.Spicy, null, GutNotice.Pain), entry(31.0, PooType.GoodOl, null, GutNotice.Blood)))
    }

    @Test fun `a change that lasts is flagged`() = assertEquals(
        listOf(RedFlag.PersistentChange(StoolForm.Loose)),
        flags(*usual, entry(0.5, PooType.Watery), entry(1.5, PooType.Watery), entry(2.5, PooType.GoodOl, 6), entry(3.5, PooType.Watery)),
    )

    @Test fun `one odd day, no history, or your usual isn't`() {
        assertEquals(emptyList<RedFlag>(), flags(*usual, entry(0.5, PooType.Watery), entry(0.6, PooType.Watery), entry(0.7, PooType.Watery)))
        assertEquals(emptyList<RedFlag>(), flags(*daily(0..2, PooType.Baby)))
        assertEquals(emptyList<RedFlag>(), flags(*daily(0..29, PooType.Baby)))
    }
}

class LogExportTest {
    @Test fun `a header and a row for each drop`() = assertEquals(
        "${LogExport.HEADER}\n2026-12-19,18:00,Good ol',4,middle,\"Blood; Pain\"\n2026-12-20,18:00,Baby,,hard,\n",
        LogExport.csv(log(entry(1.0, PooType.GoodOl, 4, GutNotice.Pain, GutNotice.Blood), entry(0.0, PooType.Baby)), UTC),
    )
}
