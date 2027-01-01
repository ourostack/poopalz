package com.poopalz.pages

import android.content.Context
import androidx.compose.ui.graphics.Color
import bot.ouro.ui.app.OuroAppJobScope
import bot.ouro.ui.app.OuroAppPart
import bot.ouro.ui.hx.OuroScreenPart
import org.json.JSONArray
import org.json.JSONObject

/** The parts only Poopalz has, which the host checks each page against. */
fun appParts(context: Context): Map<String, OuroAppPart> {
    val parts = JSONObject(context.assets.open("parts.json").bufferedReader().use { it.readText() })
    return ownParts { plain(parts.getJSONObject(it)) }
}

private fun plain(json: JSONObject): Map<String, Any?> = json.keys().asSequence().associateWith { plain(json.get(it)) }

private fun plain(value: Any): Any = when (value) {
    is JSONObject -> plain(value)
    is JSONArray -> List(value.length()) { plain(value.get(it)) }
    else -> value
}

internal fun OuroScreenPart.words(name: String) = props[name] as? String ?: ""
internal fun OuroScreenPart.list(name: String) = (props[name] as? List<*>).orEmpty().filterIsInstance<String>()

/** One of a part's colours, such as #4eac63. */
internal fun color(hex: String) = Color(0xFF000000 or hex.drop(1).toLong(16))

/** What a page asks this phone for. Each file in `jobs/` is one, named after it: `App.Pings` is the object `Pings` in `Pings.kt`. */
interface PageJob {
    suspend fun OuroAppJobScope.answer(context: Context, input: Any?): Any?
    /** Somebody has opened the app, and not only turned the phone. */
    fun opened(context: Context) {}
}

fun appJobs(context: Context): Map<String, suspend OuroAppJobScope.(Any?) -> Any?> =
    ownJobs.mapValues { (_, job) -> { input -> with(job) { answer(context, input) } } }
