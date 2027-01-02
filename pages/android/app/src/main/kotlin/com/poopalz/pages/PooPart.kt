package com.poopalz.pages

import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.Shader
import android.graphics.Typeface
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.border
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathOperation
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.asAndroidPath
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.Path as ComposePath
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineBreak
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.findViewTreeLifecycleOwner
import bot.ouro.ui.hx.Ouro
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.TimeZone
import kotlin.math.PI
import kotlin.math.min
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONObject

/** `PooStage` in Packages/PoopalzPages, which decides everything: what happened goes in, and how he is comes out. */
private object PooDoor {
    init { System.loadLibrary("PagesDoor") }
    @JvmStatic external fun on(message: ByteArray): ByteArray?
}

/** What to draw, as `PooStage.Pen` in Packages/PoopalzPages wrote it. */
internal class Drawing(val numbers: FloatArray, val words: List<String>)

/** The poo in the middle of the wheel. He's drawn only as often as he asks for, so the phone rests when he does. */
internal class OnStage(private val scope: CoroutineScope) {
    var says by mutableStateOf("")
        private set
    /** How many things he has said, so the same words again are new. */
    var sayings by mutableIntStateOf(0)
        private set
    /** What a screen reader calls him. */
    var spoken by mutableStateOf("Your poo.")
        private set
    var thumps by mutableIntStateOf(0)
        private set
    var drawing by mutableStateOf<Drawing?>(null)
        private set
    /** How many of the screen's own points each hundredth of the window's radius gets. */
    var points = 1f
    /** Hears what the page should keep for him, while there's a page to. */
    var onRemember: ((String) -> Unit)? = null
    private var isOn = false
    /** Seconds until he needs drawing again. Nothing while he's asleep. */
    private var next: Double? = null
    private val told = Channel<Unit>(Channel.CONFLATED)
    private var turningTo: String? = null
    private var landing: Job? = null

    private fun ask(type: String, more: JSONObject.() -> Unit = {}): Drawing {
        val message = JSONObject().put("type", type).put("now", System.currentTimeMillis() / 1000.0).apply(more)
        val packet = unframed(checkNotNull(PooDoor.on(message.toString().encodeToByteArray())) { "The poo couldn't read a message." })
        val reply = JSONObject(packet.json)
        val state = reply.getJSONObject("state")
        says = state.getString("says")
        sayings = state.getInt("sayings")
        spoken = state.getString("spoken")
        thumps = state.getInt("thumps")
        next = if (state.has("next")) state.getDouble("next") else null
        if (reply.has("keeps")) onRemember?.invoke(reply.getString("keeps"))
        val words = reply.getJSONArray("words")
        val numbers = ByteBuffer.wrap(packet.bytes[0]).order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer()
        return Drawing(FloatArray(numbers.remaining()).also { numbers.get(it) }, List(words.length()) { words.getString(it) })
    }

    fun tell(type: String, more: JSONObject.() -> Unit = {}) {
        if (!isOn) return
        ask(type, more)
        told.trySend(Unit)
    }

    fun tell(type: String, at: Offset) = tell(type) { put("x", at.x.toDouble()).put("y", at.y.toDouble()) }

    fun show(name: String, kind: String, isAlone: Boolean, isStill: Boolean, around: String?) {
        isOn = true
        tell("show") {
            put("name", name).put("kind", kind).put("isAlone", isAlone).put("isStill", isStill)
            put("zone", TimeZone.getDefault().getOffset(System.currentTimeMillis()) / 1000.0)
            put("around", around)
        }
    }

    fun leave() {
        // Gone mid-turn. The next one starts on the kind this was on.
        land()
        tell("gone")
        isOn = false
    }

    /** The ring turned [by] this many degrees, at this many a second. */
    fun turn(kind: String, by: Double, speed: Double) {
        landing?.cancel()
        turningTo = kind
        tell("turn") { put("kind", kind).put("by", by).put("speed", speed) }
    }

    /** It's coming to rest on this one. */
    fun settle(kind: String) {
        turn(kind, 0.0, 2.0)
        landing = scope.launch {
            // Once it has stopped wobbling.
            delay(400)
            land()
        }
    }

    private fun land() {
        val kind = turningTo ?: return
        turningTo = null
        landing?.cancel()
        tell("land") { put("kind", kind) }
    }

    suspend fun run() {
        while (true) {
            if (isOn) drawing = ask("frame") { put("points", points.toDouble()) }
            val wait = if (isOn) next else null
            when {
                wait == null -> told.receive()
                wait > 0 -> withTimeoutOrNull((wait * 1000).toLong()) { told.receive() }
            }
            withFrameNanos {}
        }
    }
}

/** Keeps him going while he's on the screen. */
@Composable
internal fun rememberPoo(owner: String, isAlone: Boolean, around: String?, onRemember: (String) -> Unit, kind: () -> String): OnStage {
    val scope = rememberCoroutineScope()
    val stage = remember { OnStage(scope) }
    val isStill = Ouro.look.reduceMotion
    val lifecycle = LocalView.current.findViewTreeLifecycleOwner()?.lifecycle
    val on by rememberUpdatedState(kind)
    val remembers by rememberUpdatedState(onRemember)
    DisposableEffect(stage) {
        stage.onRemember = { remembers(it) }
        onDispose {
            stage.onRemember = null
            stage.leave()
        }
    }
    DisposableEffect(stage, lifecycle, owner, isAlone, isStill, around) {
        val look = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_START) stage.show(owner, on(), isAlone, isStill, around)
            if (event == Lifecycle.Event.ON_STOP) stage.leave()
        }
        // It hears at once where that is now.
        lifecycle?.addObserver(look)
        onDispose { lifecycle?.removeObserver(look) }
    }
    LaunchedEffect(stage) { stage.run() }
    val haptics = LocalHapticFeedback.current
    val felt = remember { intArrayOf(-1) }
    LaunchedEffect(stage.thumps) {
        if (felt[0] in 0..<stage.thumps) haptics.performHapticFeedback(HapticFeedbackType.LongPress)
        felt[0] = stage.thumps
    }
    return stage
}

/** The window's radius, of the 200 from the wheel's centre to its edge. */
private const val RADIUS = 113f

/** The window in the middle of the wheel, with him in it. Poke somebody, or pull them about. */
@Composable
internal fun PooWindow(stage: OnStage, unit: Dp) {
    val one = unit * (RADIUS / 100)
    stage.points = one.value
    val painter = remember { Painter() }
    Canvas(Modifier.requiredSize(one * 300)) {
        val drawing = stage.drawing ?: return@Canvas
        drawIntoCanvas { into ->
            val canvas = into.nativeCanvas
            canvas.save()
            canvas.translate(center.x, center.y)
            canvas.scale(size.width / 300, size.width / 300)
            painter.paint(canvas, drawing)
            canvas.restore()
        }
    }
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    // In very large text the page scrolls, and a swipe that starts on him has to scroll it. So he's poked, not pulled.
    val scrolls = LocalDensity.current.fontScale > 1.5f
    val poke = { stage.tell("poke", Offset(0f, 20f)) }
    Box(
        Modifier
            .requiredSize(one * 200)
            .clip(CircleShape)
            .then(if (focused) Modifier.border(3.dp, Ouro.look.colors.foreground, CircleShape) else Modifier)
            .onKeyEvent { event ->
                val presses = event.key == Key.Enter || event.key == Key.Spacebar || event.key == Key.DirectionCenter
                if (presses && event.type == KeyEventType.KeyUp) poke()
                presses
            }
            .focusable(interactionSource = interaction)
            .clearAndSetSemantics {
                contentDescription = stage.spoken
                role = Role.Image
                onClick("Poke") { poke(); true }
            }
            .pointerInput(stage, scrolls) {
                awaitEachGesture {
                    val down = awaitFirstDown()
                    val each = size.width / 200f
                    fun inside(at: Offset) = at / each - Offset(100f, 100f)
                    if (!scrolls) down.consume()
                    stage.tell("finger", inside(down.position))
                    var isPulling = false
                    try {
                        while (true) {
                            val change = awaitPointerEvent().changes.firstOrNull { it.id == down.id } ?: break
                            if (change.isConsumed) break
                            val by = change.position - down.position
                            val isFar = by.getDistance() > 9 * density
                            if (scrolls && isFar) break
                            if (!scrolls || !change.pressed) change.consume()
                            if (!change.pressed) {
                                if (!isPulling) stage.tell("poke", inside(change.position))
                                break
                            }
                            if (isFar && !isPulling) {
                                isPulling = true
                                stage.tell("grab", inside(down.position))
                            }
                            if (isPulling) stage.tell("pull", by / each)
                        }
                    } finally {
                        if (isPulling) stage.tell("letGo")
                    }
                }
            },
    )
}

/** What he's saying, over the wheel and pointing down at him. The room for it is always two lines, so nothing moves as he talks. */
@Composable
internal fun Bubble(stage: OnStage) {
    val density = LocalDensity.current
    val isStill = Ouro.look.reduceMotion
    val fill = if (isSystemInDarkTheme()) Color(0xFFFCF5EB) else Color.White
    val ink = remember(fill) { Paint(Paint.ANTI_ALIAS_FLAG).apply { color = fill.toArgb() } }
    // Any bigger and it's most of the page.
    CompositionLocalProvider(LocalDensity provides Density(density.density, min(density.fontScale, 1.6f))) {
        Box(Modifier.fillMaxWidth().height(with(LocalDensity.current) { 48.sp.toDp() } + 29.dp).padding(bottom = 11.dp), Alignment.BottomCenter) {
            if (stage.says.isEmpty()) return@Box
            key(stage.sayings) {
                val grown = remember { Animatable(if (isStill) 1f else 0.86f) }
                var widest by remember { mutableFloatStateOf(0f) }
                LaunchedEffect(Unit) { grown.animateTo(1f, spring(0.6f, (4 * PI * PI / (0.28 * 0.28)).toFloat())) }
                BasicText(
                    stage.says,
                    Modifier
                        .graphicsLayer { scaleX = grown.value; scaleY = grown.value; transformOrigin = TransformOrigin(0.5f, 1f) }
                        .drawBehind {
                            // Words on two lines are as wide as the page, however short each line is.
                            val wide = min(size.width, widest + 36.dp.toPx())
                            val bubble = ComposePath().apply { addRoundRect(RoundRect(Rect(center.x - wide / 2, 0f, center.x + wide / 2, size.height), CornerRadius(22.dp.toPx()))) }
                            val tail = ComposePath().apply {
                                moveTo(center.x - 11.dp.toPx(), size.height - 1)
                                lineTo(center.x, size.height + 11.dp.toPx())
                                lineTo(center.x + 11.dp.toPx(), size.height - 1)
                                close()
                            }
                            // As one shape, so the shadow goes round the tail too. Without it, a white bubble is lost on a white page.
                            ink.setShadowLayer(9.dp.toPx(), 0f, 2.dp.toPx(), 0x21000000)
                            drawIntoCanvas { it.nativeCanvas.drawPath(ComposePath.combine(PathOperation.Union, bubble, tail).asAndroidPath(), ink) }
                        }
                        .padding(18.dp, 9.dp),
                    TextStyle(Color(0xFF441400), 20.sp, FontWeight.Black, textAlign = TextAlign.Center, lineHeight = 1.2.em, lineBreak = LineBreak.Heading),
                    onTextLayout = { words -> widest = (0..<words.lineCount).maxOf { words.getLineRight(it) - words.getLineLeft(it) } },
                    maxLines = 2,
                    // His longest lines shrink, as they do on iPhone, so the end of a joke is never cut off.
                    autoSize = TextAutoSize.StepBased(12.sp, 20.sp, 1.sp),
                )
            }
        }
    }
}

/** Draws what `PooStage.Pen` in Packages/PoopalzPages wrote. */
private class Painter {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG or Paint.LINEAR_TEXT_FLAG).apply {
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
        textAlign = Paint.Align.CENTER
        typeface = Typeface.create(Typeface.DEFAULT, 900, false)
    }
    private val matrix = Matrix()
    private var numbers = FloatArray(0)
    private var at = 0

    private fun next() = numbers[at++]

    private fun color(): Int {
        val hex = next().toInt()
        return ((next() * 255).toInt().coerceIn(0, 255) shl 24) or hex
    }

    private fun path() = Path().apply {
        repeat(next().toInt()) {
            when (next().toInt()) {
                0 -> moveTo(next(), next())
                1 -> lineTo(next(), next())
                2 -> cubicTo(next(), next(), next(), next(), next(), next())
                else -> close()
            }
        }
    }

    /** How the next thing is filled, this solid, or false for not at all. */
    private fun fill(opacity: Float): Boolean {
        val kind = next().toInt()
        if (kind == 0) return false
        paint.style = Paint.Style.FILL
        if (kind == 1) {
            paint.color = color()
            paint.alpha = (paint.alpha * opacity).toInt()
            return true
        }
        val from = FloatArray(if (kind == 2) 4 else 3) { next() }
        val count = next().toInt()
        val places = FloatArray(count)
        val colors = IntArray(count)
        for (index in 0..<count) {
            places[index] = next()
            colors[index] = color()
        }
        paint.color = 0xFF000000.toInt()
        paint.alpha = (255 * opacity).toInt()
        paint.shader =
            if (kind == 2) LinearGradient(from[0], from[1], from[2], from[3], colors, places, Shader.TileMode.CLAMP)
            else RadialGradient(from[0], from[1], from[2].coerceAtLeast(0.001f), colors, places, Shader.TileMode.CLAMP)
        return true
    }

    private fun stroke(opacity: Float): Boolean {
        if (next() == 0f) return false
        paint.style = Paint.Style.STROKE
        paint.color = color()
        paint.alpha = (paint.alpha * opacity).toInt()
        paint.strokeWidth = next()
        return true
    }

    fun paint(canvas: android.graphics.Canvas, drawing: Drawing) {
        numbers = drawing.numbers
        at = 0
        if (numbers.isEmpty()) return
        val window = path()
        paint.style = Paint.Style.STROKE
        paint.strokeWidth = 13f
        paint.color = 0xFFFCF5EB.toInt()
        canvas.drawPath(window, paint)
        canvas.clipPath(window)
        paint.style = Paint.Style.FILL
        paint.color = color()
        canvas.drawPath(window, paint)
        while (at < numbers.size) {
            val isWords = next() == 1f
            val opacity = next().coerceIn(0f, 1f)
            val (a, b, c) = Triple(next(), next(), next())
            val (d, x, y) = Triple(next(), next(), next())
            matrix.setValues(floatArrayOf(a, c, x, b, d, y, 0f, 0f, 1f))
            canvas.save()
            canvas.concat(matrix)
            if (isWords) {
                val words = drawing.words[next().toInt()]
                paint.textSize = next()
                val color = color()
                val middle = (paint.ascent() + paint.descent()) / 2
                if (stroke(opacity)) canvas.drawText(words, 0f, -middle, paint)
                paint.style = Paint.Style.FILL
                paint.color = color
                paint.alpha = (paint.alpha * opacity).toInt()
                canvas.drawText(words, 0f, -middle, paint)
            } else {
                if (next() == 1f) canvas.clipPath(path())
                val shape = path()
                if (fill(opacity)) canvas.drawPath(shape, paint)
                paint.shader = null
                if (stroke(opacity)) canvas.drawPath(shape, paint)
            }
            canvas.restore()
        }
    }
}
