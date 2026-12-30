package com.poopalz.speed

import android.app.Application
import android.os.Bundle
import android.os.Debug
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
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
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
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import bot.ouro.ui.app.OuroApp
import bot.ouro.ui.app.OuroAppPart
import bot.ouro.ui.app.OuroAppScreen
import bot.ouro.ui.app.OuroBrain
import bot.ouro.ui.app.OuroPacket
import bot.ouro.ui.hx.OuroBadge
import bot.ouro.ui.hx.OuroButton
import bot.ouro.ui.hx.OuroSize
import bot.ouro.ui.hx.OuroTheme
import bot.ouro.ui.hx.OuroVariant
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
    /** What happened before the brain heard of the latest tap. */
    private val early = ConcurrentHashMap<String, Long>()
    @Volatile private var latest: Way? = null

    fun stage(name: String) {
        val now = System.nanoTime()
        if (name in EARLY) early[name] = now else latest?.stages?.putIfAbsent(name, now)
    }

    private val EARLY = setOf("delivered", "pressed", "taken", "sent", "turn")
    fun note(name: String, long: Long) { early[name] = long }
    private var taps = 0
    private val ways = ConcurrentHashMap<Int, Way>()
    private class Turn(val took: Long, val working: Long, val speed: Int)
    private val brain = HashMap<String, MutableList<Turn>>()

    /** A tap on the page written by hand, which has no brain. */
    fun byHand() { ways[++taps] = Way(touched, System.nanoTime(), System.nanoTime(), false).also { it.stages += early; latest = it } }

    /** The Swift brain answered a message. Only the brain's own thread comes here. */
    fun answered(message: String, reply: String, from: Long, to: Long, working: Long, saving: Boolean) {
        val head = message.take(160)
        val kind = Regex("\"type\":\"([a-z]+)\"").find(head)?.groupValues?.get(1) ?: "?"
        if (kind == "event" && "\"id\":\"react-" in message) Way(touched, from, to, saving).let { it.stages += early; latest = it; ways[++taps] = it }
        // What this core's clock is doing, in MHz, for a turn that may have been slow.
        val speed = if (kind != "wake" || to - from > 8_000_000) runCatching {
            java.io.File("/sys/devices/system/cpu/cpu${SwiftBrain.core()}/cpufreq/scaling_cur_freq").readText().trim().toInt() / 1000
        }.getOrDefault(0) else 0
        val name = if (kind == "answer") "answer ${if ("file-write" in head) "write" else "read"}" else if (kind == "wake" && "\"kind\":\"file-write\"" in reply.take(200)) "wake that hands the file over" else kind
        brain.getOrPut(name) { mutableListOf() } += Turn(to - from, working, speed)
        if (kind == "event" && "\"id\":\"react-" !in message) {
            for ((k, all) in brain) all.sortedBy { it.took }.let { for (t in listOf(it[it.size / 2], it[it.size - 1 - it.size / 20], it.last())) log("brain $k|${it.size}|${it.count { b -> b.took > 16_000_000 }}|${t.took}|${t.working}|${t.speed}") }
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
    override suspend fun reply(message: String) = reply(OuroPacket(message, emptyList()), false).json
    override suspend fun reply(packet: OuroPacket) = reply(packet, true)

    private fun reply(packet: OuroPacket, beside: Boolean): OuroPacket {
        val message = packet.json
        val from = System.nanoTime()
        val before = saving()
        val busy = Debug.threadCpuTimeNanos()
        val reply = on(message.encodeToByteArray(), packet.bytes.firstOrNull(), beside).decodeToString()
        val bytes = listOfNotNull(if (beside) beside() else null)
        val to = System.nanoTime()
        Marks.answered(message, reply, from, to, Debug.threadCpuTimeNanos() - busy, before)
        return OuroPacket(reply, bytes)
    }

    companion object {
        init { System.loadLibrary("Tap") }
        @JvmStatic external fun on(message: ByteArray, file: ByteArray?, beside: Boolean): ByteArray
        @JvmStatic external fun beside(): ByteArray?
        @JvmStatic external fun saving(): Boolean
        @JvmStatic external fun saves(): Int
        @JvmStatic external fun core(): Int
    }
}

class SpeedApp : Application() {
    val poopalz by lazy { OuroApp(this, parts = parts, onProblem = { log("problem $it") }) { SwiftBrain() } }
}

private fun words(description: String) = mapOf("description" to description, "required" to true, "type" to mapOf("kind" to "string"))
private val inside = "children" to mapOf("description" to "What is in it.", "type" to mapOf("kind" to "children"))
/** Whether each drop draws in a layer of its own. */
@Volatile private var layers = false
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
            (if (layers) Modifier.graphicsLayer() else Modifier).fillMaxWidth().background(tints[(props["tint"] as String).toInt()], RoundedCornerShape(24.dp)).padding(16.dp),
            Arrangement.spacedBy(12.dp),
        ) {
            BasicText(props["face"] as String, style = TextStyle(fontSize = 40.sp))
            Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) { children() }
        }
    },
)

/** The same 50 drops as a Compose app would be written, with Ouro HX's own button and badge, and no tree, brain or host. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ByHand() {
    val mine = remember { mutableStateListOf(*Array(50) { false }) }
    var tap by remember { mutableIntStateOf(0) }
    Column(
        Modifier.fillMaxSize().drawBehind { Marks.drawn(tap) }.verticalScroll(rememberScrollState()).safeDrawingPadding().padding(16.dp),
        Arrangement.spacedBy(12.dp),
    ) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            for (name in listOf("Rest", "Save", "Save full")) OuroButton(name, {}, variant = OuroVariant.Outline, size = OuroSize.Sm)
        }
        for (i in 0 until 50) key(i) {
            HandDrop(i, mine[i]) {
                Marks.stage("pressed")
                mine[i] = !mine[i]
                Marks.byHand()
                tap++
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun HandDrop(i: Int, mine: Boolean, react: () -> Unit) {
    Row(Modifier.graphicsLayer().fillMaxWidth().background(tints[i % 5], RoundedCornerShape(24.dp)).padding(16.dp), Arrangement.spacedBy(12.dp)) {
        BasicText("💩", style = TextStyle(fontSize = 40.sp))
        Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) {
            BasicText("Pal ${i % 9}", style = TextStyle(fontSize = 20.sp, lineHeight = 26.sp, fontWeight = FontWeight.SemiBold))
            BasicText("Dropped a stanky one, ${i * 10 + 1} minutes ago", style = TextStyle(fontSize = 16.sp, lineHeight = 22.sp))
            if (i % 3 == 0) BasicText("“Ten out of ten. I'd like to thank the porridge.”", style = TextStyle(color = Color.Gray, fontSize = 16.sp, lineHeight = 22.sp))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OuroBadge("😂 2")
                OuroBadge("🙌 1")
                OuroBadge(if (mine) "🔥 2" else "🔥 1")
            }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OuroButton("Me too!", {}, variant = OuroVariant.Soft, size = OuroSize.Sm)
                OuroButton("React", react, variant = OuroVariant.Soft, size = OuroSize.Sm)
            }
        }
    }
}

class TapActivity : ComponentActivity() {
    private val aside = HandlerThread("frames").apply { start() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        Tune.on = intent.getBooleanExtra("on", false)
        Tune.fix = intent.getBooleanExtra("fix", false)
        Tune.beside = Tune.on && !intent.getBooleanExtra("base64", false)
        Tune.mark = Marks::stage
        Tune.note = Marks::note
        layers = intent.getBooleanExtra("layers", false)
        window.addOnFrameMetricsAvailableListener({ _, m, _ ->
            val begun = m.getMetric(FrameMetrics.INTENDED_VSYNC_TIMESTAMP)
            Marks.frame(begun, begun + m.getMetric(FrameMetrics.TOTAL_DURATION))
        }, Handler(aside.looper))
        setContent { OuroTheme(OuroThemeName.Pearl, dark = false) { if (intent.getBooleanExtra("hand", false)) ByHand() else OuroAppScreen((application as SpeedApp).poopalz) } }
    }

    override fun dispatchTouchEvent(e: MotionEvent): Boolean {
        if (e.actionMasked == MotionEvent.ACTION_UP) {
            Marks.touched = e.eventTime * 1_000_000
            Marks.stage("delivered")
        }
        return super.dispatchTouchEvent(e)
    }
}
