package com.poopalz.core

import kotlinx.serialization.EncodeDefault
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.util.UUID

/** Now, as the log keeps it: to the millisecond. */
fun logNow(): Instant = Instant.now().truncatedTo(ChronoUnit.MILLIS)

/** Ids are uppercase, as the iPhone app writes them. */
fun newId(): String = UUID.randomUUID().toString().uppercase()

private fun later(a: Instant?, b: Instant?): Instant? = listOfNotNull(a, b).maxOrNull()

/** One drop in the private log. Fields stay in alphabetical order, so both apps write the same JSON. */
@OptIn(ExperimentalSerializationApi::class)
@Serializable
data class GutLogEntry(
    @Serializable(InstantSerializer::class) val at: Instant,
    val bristol: Int? = null,
    val dropID: String? = null,
    @Serializable(InstantSerializer::class) val editedAt: Instant? = null,
    val id: String = newId(),
    @EncodeDefault val notices: Set<GutNotice> = emptySet(),
    val type: PooType,
) {
    val bristolType: BristolType? get() = bristol?.let { BristolType.entries.getOrNull(it - 1) }

    /** The person's Bristol pick, else what the wheel pick hints at. */
    val form: StoolForm? get() = bristolType?.form ?: type.hint.form
}

/** The whole private log, oldest first. `api/LOG-FORMAT.md` is the contract with the iPhone app. */
@OptIn(ExperimentalSerializationApi::class)
@Serializable
data class GutLog(
    val deleted: Map<String, @Serializable(InstantSerializer::class) Instant> = emptyMap(),
    @EncodeDefault val entries: List<GutLogEntry> = emptyList(),
) {
    val count: Int get() = entries.size

    fun add(entry: GutLogEntry) = copy(entries = (entries + entry).sortedWith(ORDER))

    private fun change(id: String, change: (GutLogEntry) -> GutLogEntry) = copy(entries = entries.map { if (it.id == id) change(it) else it })

    /** Changes an entry's details. Each edit is later than the last, even when the phone's clock isn't. */
    fun edit(id: String, bristol: Int?, notices: Set<GutNotice>, now: Instant) = change(id) {
        it.copy(bristol = bristol, notices = notices, editedAt = later(now, it.editedAt?.plusMillis(1)))
    }

    fun link(id: String, dropId: String) = change(id) { it.copy(dropID = dropId) }

    fun delete(id: String, now: Instant): GutLog {
        val entry = entries.find { it.id == id } ?: return this
        return GutLog(deleted + (id to later(now, entry.editedAt)!!), entries - entry)
    }

    fun clear(now: Instant): GutLog = entries.fold(this) { log, entry -> log.delete(entry.id, now) }

    /** This phone's copy with the server's. On a tie the server's entry stays. */
    fun merge(server: GutLog): GutLog {
        val gone = (deleted.keys + server.deleted.keys).associateWith { later(deleted[it], server.deleted[it])!! }
        val merged = server.entries.associateByTo(HashMap()) { it.id }
        for (mine in entries) {
            val theirs = merged[mine.id]
            val wins = theirs == null || (mine.editedAt ?: Instant.MIN) > (theirs.editedAt ?: Instant.MIN)
            val (stays, goes) = if (wins) mine to theirs else theirs to mine
            merged[mine.id] = stays.copy(dropID = stays.dropID ?: goes?.dropID)
        }
        val kept = merged.values.filter { entry -> gone[entry.id].let { it == null || (entry.editedAt ?: Instant.MIN) > it } }
        return GutLog(gone, kept.sortedWith(ORDER))
    }

    /** Days in a row with a drop, ending today, or yesterday when today has none yet. */
    fun streak(now: Instant, zone: ZoneId = ZoneId.systemDefault()): Int {
        val days = entries.mapTo(HashSet()) { it.at.atZone(zone).toLocalDate() }
        var day = now.atZone(zone).toLocalDate()
        if (day !in days) day = day.minusDays(1)
        var streak = 0
        while (day in days) {
            streak++
            day = day.minusDays(1)
        }
        return streak
    }

    /** Entries from [days] days up to [endingDaysAgo] days before [now]. */
    fun last(days: Long, now: Instant, endingDaysAgo: Long = 0): List<GutLogEntry> {
        val end = now.minus(endingDaysAgo, ChronoUnit.DAYS)
        val start = end.minus(days, ChronoUnit.DAYS)
        return entries.filter { it.at > start && it.at <= end }
    }

    private companion object {
        val ORDER = compareBy<GutLogEntry>({ it.at }, { it.id })
    }
}

/** How many entries are in each band of form. */
class FormMix(entries: List<GutLogEntry>) {
    private val counts = entries.mapNotNull { it.form }.groupingBy { it }.eachCount()
    val total: Int = counts.values.sum()
    operator fun get(form: StoolForm): Int = counts[form] ?: 0
    fun share(form: StoolForm): Double = if (total == 0) 0.0 else this[form].toDouble() / total

    /** The band with the most entries, when one leads. */
    val leading: StoolForm?
        get() {
            val (first, second) = StoolForm.entries.sortedByDescending { this[it] }
            return first.takeIf { this[first] > this[second] }
        }
}
