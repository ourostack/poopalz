package com.poopalz.speed

import android.app.Application
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.util.Log
import android.view.FrameMetrics
import android.view.MotionEvent
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.verticalScroll
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import bot.ouro.ui.app.OuroApp
import bot.ouro.ui.app.OuroAppPart
import bot.ouro.ui.app.OuroAppScreen
import bot.ouro.ui.app.OuroBrain
import bot.ouro.ui.hx.OuroTheme
import bot.ouro.ui.hx.composed.Tune
import bot.ouro.ui.hx.tokens.OuroThemeName
import java.util.concurrent.ConcurrentHashMap

private fun log(line: String) { Log.i("TAP", line) }

/** Times along one tap's way, all by the phone's one steady clock, in nanoseconds. */
private class Way(val touched: Long, val brainFrom: Long, val brainTo: Long, val saving: Boolean) {
    @Volatile var drawn = 0L
    /** When each part of the kit's work on the answer was done. */
    val stages = ConcurrentHashMap<String, Long>()
}

private object Marks {
    @Volatile var touched = 0L
    @Volatile private var pressed = 0L
    @Volatile private var latest: Way? = null

    fun stage(name: String) {
        val now = System.nanoTime()
        if (name == "pressed") pressed = now else latest?.stages?.putIfAbsent(name, now)
    }

    private var taps = 0
    private val ways = ConcurrentHashMap<Int, Way>()
    private val brain = HashMap<String, MutableList<Long>>()

    /** The Swift brain answered a message. Only the brain's own thread comes here. */
    fun answered(message: String, from: Long, to: Long, saving: Boolean) {
        val head = message.take(160)
        val kind = Regex("\"type\":\"([a-z]+)\"").find(head)?.groupValues?.get(1) ?: "?"
        if (kind == "event" && "\"id\":\"react-" in message) Way(touched, from, to, saving).let { it.stages["pressed"] = pressed; latest = it; ways[++taps] = it }
        val name = if (kind == "answer") "answer ${if ("file-write" in head) "write" else "read"}" else kind
        brain.getOrPut(name) { mutableListOf() } += to - from
        if (kind == "event" && "\"id\":\"react-" !in message) {
            for ((k, all) in brain) all.sorted().let { log("brain $k ${it.size} ${it[it.size / 2]} ${it.last()}") }
            brain.clear()
        }
    }

    fun drawn(tap: Int) { ways[tap]?.let { if (it.drawn == 0L) it.drawn = System.nanoTime() } }

    fun frame(begun: Long, ended: Long) {
        for ((tap, way) in ways) if (way.drawn in begun..ended) {
            ways.remove(tap)
            log("tap $tap ${way.touched} ${way.brainFrom} ${way.brainTo} ${way.drawn} $ended ${if (way.saving) 1 else 0} ${way.stages.entries.joinToString(" ") { "${it.key}=${it.value}" }}")
        }
    }
}

class SwiftBrain : OuroBrain {
    override suspend fun reply(message: String): String {
        val from = System.nanoTime()
        val before = saving()
        val reply = on(message.encodeToByteArray()).decodeToString()
        Marks.answered(message, from, System.nanoTime(), before)
        return reply
    }

    companion object {
        init { System.loadLibrary("Tap") }
        @JvmStatic external fun on(message: ByteArray): ByteArray
        @JvmStatic external fun saving(): Boolean
        @JvmStatic external fun saves(): Int
    }
}

class SpeedApp : Application() {
    val poopalz by lazy { OuroApp(this, parts = parts, onProblem = { log("problem $it") }) { SwiftBrain() } }
}

private fun words(description: String) = mapOf("description" to description, "required" to true, "type" to mapOf("kind" to "string"))
private val inside = "children" to mapOf("description" to "What is in it.", "type" to mapOf("kind" to "children"))
private val tints = listOf(0xFFFFD6E0, 0xFFFFE8B8, 0xFFD5F0D0, 0xFFD2E6FF, 0xFFE6D9FF).map { Color(it) }

private val parts = mapOf(
    "App.Page" to OuroAppPart(mapOf("description" to "The page.", "props" to mapOf("taps" to words("How many taps it answers."), inside))) {
        val tap = (props["taps"] as String).toInt()
        // Runs in the frame that shows this tap's change.
        Column(
            Modifier.fillMaxSize().drawBehind { Marks.drawn(tap) }.verticalScroll(rememberScrollState()).safeDrawingPadding().padding(16.dp),
            Arrangement.spacedBy(12.dp),
        ) { children() }
    },
    "App.Drop" to OuroAppPart(mapOf("description" to "One drop.", "props" to mapOf("face" to words("Its emoji."), "tint" to words("Which colour."), inside))) {
        Row(
            (if (Tune.on) Modifier.graphicsLayer() else Modifier).fillMaxWidth().background(tints[(props["tint"] as String).toInt()], RoundedCornerShape(24.dp)).padding(16.dp),
            Arrangement.spacedBy(12.dp),
        ) {
            BasicText(props["face"] as String, style = TextStyle(fontSize = 40.sp))
            Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) { children() }
        }
    },
)

class TapActivity : ComponentActivity() {
    private val aside = HandlerThread("frames").apply { start() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        Tune.on = intent.getBooleanExtra("on", false)
        Tune.mark = Marks::stage
        window.addOnFrameMetricsAvailableListener({ _, m, _ ->
            val begun = m.getMetric(FrameMetrics.INTENDED_VSYNC_TIMESTAMP)
            Marks.frame(begun, begun + m.getMetric(FrameMetrics.TOTAL_DURATION))
        }, Handler(aside.looper))
        setContent { OuroTheme(OuroThemeName.Pearl, dark = false) { OuroAppScreen((application as SpeedApp).poopalz) } }
    }

    override fun dispatchTouchEvent(e: MotionEvent): Boolean {
        if (e.actionMasked == MotionEvent.ACTION_UP) Marks.touched = e.eventTime * 1_000_000
        return super.dispatchTouchEvent(e)
    }
}
