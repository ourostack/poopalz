package com.poopalz.core

import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.roundToInt

/** This week against your own baseline, in plain words. No scores, no diagnosis. */
class GutReport(log: GutLog, now: Instant) {
    private val week = log.last(7, now)
    val weekCount: Int = week.size
    val weekMix = FormMix(week)
    private val baseline = log.last(28, now, endingDaysAgo = 7)
    private val baselineMix = FormMix(baseline)

    /** The usual drops a week over the 4 weeks before this one. Null until there's a week of history. */
    val baselinePerWeek: Double? = log.entries.firstOrNull()?.let { first ->
        val days = Duration.between(first.at, now).toMillis() / 86_400_000.0
        if (days > 7) baseline.size / ((days - 7) / 7).coerceIn(1.0, 4.0) else null
    }

    val lines: List<String> = buildList {
        val drops = if (weekCount == 1) "1 drop" else "$weekCount drops"
        val perWeek = baselinePerWeek
        if (perWeek == null) {
            add("$drops this week. Keep logging and we'll learn your usual.")
        } else {
            val usual = perWeek.roundToInt()
            add("$drops this week, " + when {
                weekCount >= perWeek * 1.5 && weekCount - usual >= 3 -> "more than your usual $usual."
                weekCount <= perWeek * 0.5 && usual - weekCount >= 3 -> "fewer than your usual $usual."
                else -> "about your usual."
            })
        }
        weekMix.leading?.let { leading ->
            val usual = baselineMix.leading
            if (usual != null && baselineMix.total >= 3 && usual != leading) {
                add("Mostly ${leading.words} this week, where you're usually ${usual.words}.")
            } else {
                add("Mostly ${leading.words}.")
            }
        }
    }
}

/** A gentle "worth getting checked" nudge. Never a diagnosis. */
sealed class RedFlag(val words: String, val source: HealthSource) {
    data class Noticed(val notice: GutNotice) :
        RedFlag("You noted ${notice.label.lowercase()} recently.", if (notice == GutNotice.Pale) HealthSource.PaleStool else HealthSource.Bleeding)

    data class PersistentChange(val form: StoolForm) :
        RedFlag("Things have been ${form.words} for more than a few days, which isn't your usual.", HealthSource.WarningSigns)

    companion object {
        /** Red-flag notices in the last 30 days, and a change in form that has lasted more than a few days. */
        fun check(log: GutLog, now: Instant, zone: ZoneId = ZoneId.systemDefault()): List<RedFlag> {
            val recent = log.last(30, now).flatMapTo(HashSet()) { it.notices }
            return GutNotice.entries.filter { it.isRedFlag && it in recent }.map(::Noticed) +
                listOfNotNull(persistentChange(log, now, zone)?.let(::PersistentChange))
        }

        /**
         * Hard or loose on at least 3 days of the last 7 and in three quarters of the week, when it was under half of the
         * 4 weeks before. Needs at least 4 forms to compare with.
         */
        private fun persistentChange(log: GutLog, now: Instant, zone: ZoneId): StoolForm? {
            val baseline = FormMix(log.last(28, now, endingDaysAgo = 7))
            if (baseline.total < 4) return null
            val week = log.last(7, now)
            val mix = FormMix(week)
            return listOf(StoolForm.Hard, StoolForm.Loose).find { form ->
                val days = week.filter { it.form == form }.distinctBy { it.at.atZone(zone).toLocalDate() }.size
                days >= 3 && mix.share(form) >= 0.75 && baseline.share(form) < 0.5
            }
        }
    }
}

/** Where the app's health facts come from. poopalz.org/sources lists the same ones. */
enum class HealthSource(val title: String, val url: String) {
    Bristol("Lewis and Heaton, 1997: the Bristol stool form scale", "https://pubmed.ncbi.nlm.nih.gov/9299672/"),
    Bleeding("NIDDK: symptoms and causes of GI bleeding", "https://www.niddk.nih.gov/health-information/digestive-diseases/gastrointestinal-bleeding/symptoms-causes"),
    Constipation("NIDDK: symptoms and causes of constipation", "https://www.niddk.nih.gov/health-information/digestive-diseases/constipation/symptoms-causes"),
    Diarrhea("NIDDK: symptoms and causes of diarrhea", "https://www.niddk.nih.gov/health-information/digestive-diseases/diarrhea/symptoms-causes"),
    PaleStool("MedlinePlus: pale or clay-colored stools", "https://medlineplus.gov/ency/article/003129.htm"),
    WarningSigns("American Cancer Society: signs of colorectal cancer", "https://www.cancer.org/cancer/types/colon-rectal-cancer/detection-diagnosis-staging/signs-and-symptoms.html"),
    Screening("USPSTF: colorectal cancer screening", "https://www.uspreventiveservicestaskforce.org/uspstf/recommendation/colorectal-cancer-screening"),
}

/** The log as a CSV for a doctor. Made on the phone, and shared only when the person chooses to. */
object LogExport {
    const val HEADER = "date,time,kind,bristol_type,form,noticed"

    fun csv(log: GutLog, zone: ZoneId = ZoneId.systemDefault()): String {
        val date = DateTimeFormatter.ofPattern("uuuu-MM-dd", Locale.US).withZone(zone)
        val time = DateTimeFormatter.ofPattern("HH:mm", Locale.US).withZone(zone)
        val rows = log.entries.map { entry ->
            listOf(
                date.format(entry.at),
                time.format(entry.at),
                entry.type.label,
                entry.bristolType?.number?.toString().orEmpty(),
                entry.form?.name?.lowercase().orEmpty(),
                GutNotice.entries.filter { it in entry.notices }.joinToString("; ") { it.label },
            ).joinToString(",", transform = ::escape)
        }
        return (listOf(HEADER) + rows).joinToString("\n", postfix = "\n")
    }

    private fun escape(field: String) = if (field.none { it in ",\"\n;" }) field else "\"" + field.replace("\"", "\"\"") + "\""
}
