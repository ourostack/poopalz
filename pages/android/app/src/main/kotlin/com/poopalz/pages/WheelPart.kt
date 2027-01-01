package com.poopalz.pages

import android.content.Context
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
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
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.coerceIn
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.min
import bot.ouro.ui.app.OuroAppPart
import bot.ouro.ui.hx.Ouro
import bot.ouro.ui.hx.OuroScreenPart
import bot.ouro.ui.hx.OuroTurn
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject

/** The parts only Poopalz has, which the host checks each page against. */
fun appParts(context: Context): Map<String, OuroAppPart> {
    val parts = JSONObject(context.assets.open("parts.json").bufferedReader().use { it.readText() })
    return mapOf(
        "App.IdeaBoard" to OuroAppPart(plain(parts.getJSONObject("App.IdeaBoard"))) { IdeaBoard(words("missing")) },
        "App.ReviewCards" to OuroAppPart(plain(parts.getJSONObject("App.ReviewCards"))) { ReviewCards() },
        "App.Throwing" to OuroAppPart(plain(parts.getJSONObject("App.Throwing"))) {
            Throwing(
                words("label"), words("lob"), words("room"), words("kind"), words("seat"), list("seats"), words("start"),
                props["landed"] == true, props["over"] == true, Modifier.focusRequester(focus),
            ) { name, count -> send(name, mapOf("count" to count)) }
        },
        "App.Wheel" to OuroAppPart(plain(parts.getJSONObject("App.Wheel"))) {
            Wheel(
                words("label"), list("options"), list("names"), list("marks"), list("tags"), list("fills"), words("chosen"), words("action"), props["prompt"] as? String, props["poo"] as? String, props["alone"] == true, Modifier.focusRequester(focus),
                onPick = { send("pick", mapOf("option" to it)) }, onSend = { send("send") },
            )
        },
    )
}

internal fun OuroScreenPart.words(name: String) = props[name] as? String ?: ""
internal fun OuroScreenPart.list(name: String) = (props[name] as? List<*>).orEmpty().filterIsInstance<String>()

/** One of a part's colours, such as #4eac63. */
internal fun color(hex: String) = Color(0xFF000000 or hex.drop(1).toLong(16))

private fun plain(json: JSONObject): Map<String, Any?> = json.keys().asSequence().associateWith { plain(json.get(it)) }

private fun plain(value: Any): Any = when (value) {
    is JSONObject -> plain(value)
    is JSONArray -> List(value.length()) { plain(value.get(it)) }
    else -> value
}

private val cream = Color(0xFFFCF5EB)
private val teal = Color(0xFF61AFAE)
private val brown = Color(0xFF71421D)
private val tan = Color(0xFFD9A272)

/** The ring's edges and the middle's, of the 200 from the centre that the wheel has. */
private const val OUTER = 188f
private const val INNER = OUTER * 0.66f
private const val MIDDLE = 104f

/** Where the ring is, and what turns it: a finger, a flick that's running out, or a spring. */
private class Turner(private val options: List<String>, chosen: String, private val scope: CoroutineScope) {
    private val count = options.size
    var rotation by mutableDoubleStateOf(OuroTurn.stopFor(max(0, options.indexOf(chosen)), 0.0, count))
        private set
    /** Where it's settling, which is already the one that's picked. */
    private var rest by mutableStateOf<Double?>(rotation)
    val top get() = OuroTurn.onTop(rest ?: rotation, count)
    var held: OuroTurn.Turning? = null
        private set
    var isCoasting = false
        private set
    var reduced = false
    /** The middle waits for a pick, so choosing the one it's on is one too. */
    var waits = false
    var onPick: (String) -> Unit = {}
    /** Who's in the middle and sees it turn. */
    var poo: OnStage? = null
    private var moving: Job? = null
    private var picked = chosen

    /** What the app has been told and hasn't said back. */
    private val told = mutableListOf<String>()

    /** The kind a ring turned this far is on. */
    fun kind(at: Double = rotation) = options[OuroTurn.onTop(at, count)]

    fun hear(chosen: String) {
        // An answer to an earlier turn doesn't turn it back.
        val answered = told.indexOf(chosen)
        if (answered >= 0) return told.subList(0, answered + 1).clear()
        val index = options.indexOf(chosen)
        // The finger on it wins, and the app hears where it ends up.
        if (held != null) {
            picked = chosen
            return
        }
        if (index >= 0 && chosen != picked) settle(OuroTurn.stopFor(index, rotation, count), tells = false)
    }

    fun land(angle: Double, at: Double) {
        halt()
        poo?.tell("touch")
        rest = null
        held = OuroTurn.grab(rotation, angle, at)
    }

    fun follow(angle: Double, at: Double) {
        val turning = OuroTurn.follow(held ?: return, angle, at)
        val by = turning.rotation - rotation
        held = turning
        rotation = turning.rotation
        poo?.turn(kind(), by, turning.speed)
    }

    fun tap(angle: Double) {
        held = null
        go(OuroTurn.under(angle, rotation, count))
    }

    fun lift(at: Double) {
        val turning = held ?: return
        held = null
        val end = OuroTurn.release(turning, at, count, reduced)
        if (end.coastFor == 0.0) return settle(end.rest, means = true)
        isCoasting = true
        val rules = OuroTurn.defaults
        val speed = turning.speed.coerceIn(-rules.fastest, rules.fastest)
        val coast = { time: Double ->
            OuroTurn.coast(turning, time).also { poo?.turn(kind(it), it - rotation, speed * rules.friction.pow(time)) }
        }
        run(end.coastFor, coast) { settle(end.rest, means = true) }
    }

    fun stop() {
        held = null
        settle(OuroTurn.nearestStop(rotation, count), means = isCoasting)
    }

    fun go(index: Int) = settle(OuroTurn.stopFor(Math.floorMod(index, count), rest ?: rotation, count), means = true)

    /** By a key or a screen reader, with no finger on it. */
    fun move(index: Int) {
        poo?.tell("touch")
        go(index)
    }

    private fun halt() {
        moving?.cancel()
        isCoasting = false
    }

    /** [means] it: the person chose this one. */
    private fun settle(to: Double, tells: Boolean = true, means: Boolean = false) {
        halt()
        val from = rotation
        val eases = reduced
        rest = to
        val option = kind(to)
        poo?.settle(option)
        if (tells && option != picked) told += option
        if (tells && (option != picked || means && waits)) onPick(option)
        picked = option
        val lasts = if (eases) OuroTurn.defaults.reducedFor else 1.0
        run(lasts, { from + (to - from) * if (eases) 1 - (1 - it / lasts) * (1 - it / lasts) else spring(it) }) { rotation = to }
    }

    private fun run(lasts: Double, to: (Double) -> Double, then: () -> Unit) {
        moving = scope.launch {
            val began = withFrameNanos { it }
            while (true) {
                val time = withFrameNanos { (it - began) / 1e9 }
                if (time >= lasts) break
                rotation = to(time)
            }
            then()
        }
    }

    /** How far along Turn's spring is after [time], from 0 to 1. */
    private fun spring(time: Double): Double {
        val damping = OuroTurn.defaults.springDamping
        val speed = 2 * PI / OuroTurn.defaults.springResponse
        val fades = damping * speed
        val swings = speed * sqrt(1 - damping * damping)
        return 1 - exp(-fades * time) * (cos(swings * time) + fades / swings * sin(swings * time))
    }
}

/** `App.Wheel` in pages/parts/parts.json, as Poopalz/Features/Wheel/PooWheel.swift turns and draws it. */
@Composable
private fun Wheel(
    label: String, options: List<String>, names: List<String>, marks: List<String>, tags: List<String>, fills: List<String>, chosen: String, action: String, prompt: String?,
    poo: String?, alone: Boolean, modifier: Modifier, onPick: (String) -> Unit, onSend: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    val turner = remember(options) { Turner(options, chosen, scope) }
    turner.reduced = Ouro.look.reduceMotion
    turner.waits = prompt != null
    turner.onPick = onPick
    val stage = if (poo == null) null else rememberPoo(poo, alone) { turner.kind() }
    turner.poo = stage
    val send by rememberUpdatedState(onSend)
    LaunchedEffect(turner, chosen) { turner.hear(chosen) }
    val top = turner.top
    val haptics = LocalHapticFeedback.current
    val passed = remember(turner) { intArrayOf(top) }
    LaunchedEffect(top) {
        if (passed[0] != top) haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
        passed[0] = top
    }

    /** There's no untelling them, so a press that begins while it's going round only stops it. Says whether it did. */
    fun land(): Boolean {
        if (turner.isCoasting) turner.stop() else return turner.held != null
        return true
    }

    val room = with(LocalDensity.current) { LocalWindowInfo.current.containerSize.height.toDp() } / 2
    Column {
        if (stage != null) Bubble(stage)
        BoxWithConstraints(Modifier.fillMaxWidth(), Alignment.Center) {
            val side = min(maxWidth, min(400.dp, room))
            val unit = side / 400
            Box(Modifier.size(side), Alignment.Center) {
                val interaction = remember { MutableInteractionSource() }
                val focused by interaction.collectIsFocusedAsState()
                Box(
                    modifier
                        .size(side)
                        .onKeyEvent { event ->
                            if (event.type != KeyEventType.KeyDown || turner.held != null) return@onKeyEvent false
                            when (event.key) {
                                Key.DirectionRight, Key.DirectionUp -> turner.move(top + 1)
                                Key.DirectionLeft, Key.DirectionDown -> turner.move(top - 1)
                                Key.Enter, Key.Spacebar, Key.DirectionCenter -> if (prompt != null) turner.go(top) else return@onKeyEvent false
                                else -> return@onKeyEvent false
                            }
                            true
                        }
                        .focusable(interactionSource = interaction)
                        .clearAndSetSemantics {
                            contentDescription = label
                            stateDescription = names[top]
                            // One past each end, so TalkBack offers both ways from every kind: a wheel goes round.
                            progressBarRangeInfo = ProgressBarRangeInfo(top.toFloat(), -1f..options.size.toFloat(), options.size)
                            setProgress { to ->
                                if (to.isNaN() || turner.held != null) return@setProgress false
                                turner.move(to.roundToInt())
                                true
                            }
                            if (prompt != null) onClick("Pick ${names[top]}") { turner.go(top); true }
                        }
                        .pointerInput(turner) {
                            awaitEachGesture {
                                val down = awaitFirstDown()
                                val centre = Offset(size.width / 2f, size.height / 2f)
                                fun angle(at: Offset) = OuroTurn.angleOf((at.x - centre.x).toDouble(), (at.y - centre.y).toDouble())
                                if ((down.position - centre).getDistance() > centre.x) return@awaitEachGesture
                                down.consume()
                                turner.land(angle(down.position), down.uptimeMillis / 1000.0)
                                var was = down.position
                                var moved = 0f
                                var over = false
                                try {
                                    while (!over) {
                                        val change = awaitPointerEvent().changes.firstOrNull { it.id == down.id }
                                        if (change == null || change.isConsumed) break
                                        change.consume()
                                        val at = change.uptimeMillis / 1000.0
                                        if (!change.pressed) {
                                            over = true
                                            when {
                                                moved / density >= OuroTurn.defaults.tapWithin -> turner.lift(at)
                                                // The gap round the middle is nobody's, and the nearest kind to it is anybody's guess.
                                                (change.position - centre).getDistance() < centre.x * INNER / 200 -> turner.stop()
                                                else -> turner.tap(angle(change.position))
                                            }
                                        } else if (change.position != was) {
                                            // Another finger's report says nothing of this one, and would make a held finger look like a flick.
                                            was = change.position
                                            moved = max(moved, (was - down.position).getDistance())
                                            turner.follow(angle(was), at)
                                        }
                                    }
                                } finally {
                                    if (!over) turner.stop()
                                }
                            }
                        },
                    Alignment.Center,
                ) {
                    Box(Modifier.size(unit * 384).shadow(8.dp, CircleShape, ambientColor = brown, spotColor = brown).background(cream, CircleShape))
                    if (focused) Box(Modifier.size(side).border(3.dp, Ouro.look.colors.foreground, CircleShape))
                    Ring(turner, marks, fills, top, side)
                }
                if (stage != null) PooWindow(stage, unit)
                Middle(marks[top], tags[top], action, prompt, stage != null, unit, ::land) { if (turner.held == null) send() }
            }
        }
    }
}

@Composable
private fun Ring(turner: Turner, marks: List<String>, fills: List<String>, top: Int, side: Dp) {
    val colors = remember(fills) { fills.map(::color) }
    val still = Ouro.look.reduceMotion
    // How far each slice stands out, from 0 to 1.
    val out = marks.indices.map { animateFloatAsState(if (it == top) 1f else 0f, if (still) snap() else tween(180), label = "slice").value }
    val wide = 360f / marks.size
    Canvas(Modifier.size(side)) {
        val unit = size.width / 400
        fun circle(radius: Float) = Rect(center, radius * unit)
        val slice = Path().apply {
            arcTo(circle(OUTER), -90 - wide / 2, wide, true)
            arcTo(circle(INNER), -90 + wide / 2, -wide, false)
            close()
        }
        for (index in marks.indices.sortedBy { it == top }) {
            rotate(index * wide + turner.rotation.toFloat()) {
                scale(1 + 0.055f * out[index]) {
                    drawPath(slice, colors[index])
                    drawPath(slice, cream, style = Stroke(4 * unit, join = StrokeJoin.Round))
                }
            }
        }
    }
    val unit = side / 400
    marks.forEachIndexed { index, mark ->
        Mark(
            mark, unit * 31,
            Modifier
                .offset {
                    val angle = (index * wide + turner.rotation) * PI / 180
                    val away = ((OUTER + INNER) / 2 + 11 * out[index]) * unit.toPx()
                    IntOffset((sin(angle) * away).roundToInt(), (-cos(angle) * away).roundToInt())
                }
                .graphicsLayer { scaleX = 1 + 0.3f * out[index]; scaleY = scaleX },
        )
    }
}

/** Sized by the wheel. */
@Composable
private fun Mark(words: String, size: Dp, modifier: Modifier = Modifier, style: TextStyle = TextStyle()) =
    BasicText(words, modifier, style.copy(fontSize = with(LocalDensity.current) { size.toSp() }), maxLines = 1, softWrap = false)

@Composable
private fun Middle(mark: String, tag: String, action: String, prompt: String?, isPill: Boolean, unit: Dp, onLand: () -> Boolean, onPress: () -> Unit) {
    val land by rememberUpdatedState(onLand)
    val press by rememberUpdatedState { if (prompt == null) onPress() }
    // What the key that's down did when it went down.
    val key = remember { arrayOf<Boolean?>(null) }
    var isDown by remember { mutableStateOf(false) }
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val ring = Ouro.look.colors.foreground
    // For the size of text somebody chose. Any bigger and they spill out of the disc.
    val grows = LocalDensity.current.fontScale.coerceIn(1f, 1.5f)
    val dark = isSystemInDarkTheme()
    val high = (unit * 57).coerceIn(44.dp, 50.dp)
    Box(
        // Across the bottom of his window, so the rest of it is his to be poked in.
        (if (isPill) Modifier.offset(y = unit * 123 - high / 2).size(unit * 168, high) else Modifier.size(unit * (2 * MIDDLE)))
            .graphicsLayer { scaleX = if (isDown && prompt == null) 0.97f else 1f; scaleY = scaleX }
            .then(if (isPill) Modifier.shadow(3.dp, CircleShape).background(if (dark) tan else brown) else Modifier.drawBehind {
                val one = size.width / (2 * MIDDLE)
                fun x(at: Float) = center.x + at * one
                fun y(at: Float) = center.y + at * one
                // The same numbers as sites/app/src/wheel.tsx.
                val drop = Path().apply {
                    arcTo(Rect(center, MIDDLE * one), -54f, 288f, true)
                    cubicTo(x(-30.6f), y(-106.3f), x(-11.6f), y(-113.4f), x(0f), y(-130f))
                    cubicTo(x(11.6f), y(-113.4f), x(30.6f), y(-106.3f), x(61.1f), y(-84.1f))
                    close()
                }
                drawPath(drop, teal)
                drawPath(drop, if (focused) ring else cream, style = Stroke(6 * one, join = StrokeJoin.Round))
            })
            // Round to a finger too, so the ring gets the taps at its corners.
            .clip(CircleShape)
            .onKeyEvent { event ->
                val presses = event.key == Key.Enter || event.key == Key.Spacebar || event.key == Key.DirectionCenter
                if (presses && event.type == KeyEventType.KeyDown && key[0] == null) key[0] = land()
                if (presses && event.type == KeyEventType.KeyUp) {
                    if (key[0] == false) press()
                    key[0] = null
                }
                presses
            }
            .then(if (isPill && focused) Modifier.border(3.dp, ring, CircleShape) else Modifier)
            .focusable(interactionSource = interaction)
            .clearAndSetSemantics {
                contentDescription = prompt ?: "$action, with $tag"
                role = Role.Button
                if (prompt == null) onClick { if (!land()) press(); true } else disabled()
            }
            .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown()
                    down.consume()
                    isDown = true
                    val stopped = land()
                    var slid = false
                    try {
                        while (true) {
                            val change = awaitPointerEvent().changes.firstOrNull { it.id == down.id } ?: break
                            if (change.isConsumed) break
                            change.consume()
                            // A finger that slid across it, as if to turn it, doesn't count.
                            if ((change.position - down.position).getDistance() > 20 * density) slid = true
                            if (!change.pressed) {
                                if (!slid && !stopped) press()
                                break
                            }
                        }
                    } finally {
                        isDown = false
                    }
                }
            },
        Alignment.Center,
    ) {
        if (isPill) return@Box Column(horizontalAlignment = Alignment.CenterHorizontally) {
            val ink = if (dark) Color(0xFF1E140E) else cream
            Mark(action, (unit * 21).coerceIn(14.dp, 17.dp), style = TextStyle(color = ink, fontWeight = FontWeight.ExtraBold))
            Mark(tag, (unit * 16).coerceIn(11.dp, 13.dp), style = TextStyle(color = ink, fontWeight = FontWeight.Bold))
        }
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(unit * 2)) {
            val says = prompt ?: tag
            if (prompt == null) Mark(mark, unit * 48)
            Mark(says, unit * minOf(26 * grows, 170 / (0.62f * says.length)), style = TextStyle(color = brown, fontWeight = FontWeight.SemiBold))
            if (prompt == null) Mark(
                action.uppercase(), unit * (18 * grows), Modifier.background(cream, CircleShape).padding(horizontal = unit * 16, vertical = unit * 4),
                TextStyle(color = brown, fontWeight = FontWeight.ExtraBold, letterSpacing = 0.05.em),
            )
        }
    }
}
