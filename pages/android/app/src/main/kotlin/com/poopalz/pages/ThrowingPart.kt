package com.poopalz.pages

import android.graphics.Paint
import android.graphics.Typeface
import android.os.SystemClock
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.border
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import bot.ouro.ui.hx.Ouro
import bot.ouro.ui.hx.OuroScreenPart
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.max
import kotlinx.coroutines.flow.first
import org.json.JSONArray
import org.json.JSONObject

/** `Throwing` in Packages/PoopalzPages, which decides everything: what happened goes in, and what to draw comes out. */
private object ThrowingDoor {
    init { System.loadLibrary("PagesDoor") }
    @JvmStatic external fun play(message: ByteArray): ByteArray?
}

/** What to draw, as `Throwing.Scene` has it, in dp. */
private class Scene(packed: ByteArray) {
    private val packet = unframed(packed)
    private val json = JSONObject(packet.json)
    val emoji = json.getJSONArray("emoji").let { list -> List(list.length()) { list.getString(it) } }
    val size = json.getDouble("size").toFloat()
    val tag: JSONObject? = json.optJSONObject("tag")
    val isMoving = json.getBoolean("isMoving")
    val value: String = json.getString("value")
    val buzz: String = json.optString("buzz")
    val news = json.getJSONArray("news").let { list -> List(list.length()) { list.getJSONObject(it) } }
    /** Nine for each: which emoji, x, y, width and height it's squashed to, turn, scale, opacity, and 1 if it's lifted. */
    val sprites = ByteBuffer.wrap(packet.bytes[0]).order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer().let { from -> FloatArray(from.remaining()).also { from.get(it) } }
}

private const val CREAM = 0xFFFCF5EB.toInt()
private const val BROWN = 0xFF71421D.toInt()

/** `App.Throwing` in pages/parts/App.Throwing.json. */
@Composable
internal fun OuroScreenPart.ThrowingPart() = Throwing(
    words("label"), words("lob"), words("room"), words("kind"), words("seat"), list("seats"), words("start"),
    props["landed"] == true, props["over"] == true, Modifier.focusRequester(focus),
) { name, count -> send(name, mapOf("count" to count)) }

/** It passes on the finger and draws. */
@Composable
private fun Throwing(
    label: String, lob: String, room: String, kind: String, seat: String, seats: List<String>, start: String, landed: Boolean, over: Boolean,
    modifier: Modifier, onNews: (String, Int) -> Unit,
) {
    val density = LocalDensity.current.density
    val haptics = LocalHapticFeedback.current
    val still = Ouro.look.reduceMotion
    val news by rememberUpdatedState(onNews)
    val isOver by rememberUpdatedState(over)
    var scene by remember { mutableStateOf<Scene?>(null) }
    var size by remember { mutableStateOf(IntSize.Zero) }

    // The same clock as a touch's time and a frame's.
    fun tell(type: String, now: Double = SystemClock.uptimeMillis() / 1000.0, more: JSONObject.() -> Unit = {}) {
        val message = JSONObject().put("type", type).put("now", now).apply(more)
        val next = Scene(checkNotNull(ThrowingDoor.play(message.toString().encodeToByteArray())) { "The throwing couldn't read a message." })
        scene = next
        if (next.buzz == "light") haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
        if (next.buzz == "medium") haptics.performHapticFeedback(HapticFeedbackType.LongPress)
        next.news.forEach { news(it.getString("name"), it.getInt("count")) }
    }

    fun point(type: String, at: Offset, millis: Long) = tell(type, millis / 1000.0) { put("x", at.x / density).put("y", at.y / density) }

    LaunchedEffect(room, kind, seat, seats, start, landed, over, still, size, density) {
        if (size == IntSize.Zero) return@LaunchedEffect
        tell("show") {
            put("width", size.width / density).put("height", size.height / density).put("still", still)
            put("room", JSONObject().put("id", room).put("kind", kind).put("seat", seat).put("seats", JSONArray(seats)).put("start", start).put("landed", landed).put("over", over))
        }
    }
    // Only while something flies: a still screen costs nothing and lets the phone rest.
    LaunchedEffect(Unit) {
        while (true) {
            snapshotFlow { scene?.isMoving == true }.first { it }
            tell("frame", withFrameNanos { it } / 1e9)
        }
    }
    DisposableEffect(Unit) { onDispose { tell("lost") } }

    val window = with(LocalDensity.current) { LocalWindowInfo.current.containerSize.height.toDp() }
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val paint = remember { Paint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.CENTER } }
    val bold = remember { Typeface.create(Typeface.DEFAULT, Typeface.BOLD) }
    Canvas(
        modifier
            .fillMaxWidth()
            .height(min(360.dp, window * 0.42f))
            .then(if (focused) Modifier.border(3.dp, Ouro.look.colors.foreground, RoundedCornerShape(24.dp)) else Modifier)
            .onSizeChanged { size = it }
            .onKeyEvent { event ->
                val presses = event.key == Key.Enter || event.key == Key.Spacebar || event.key == Key.DirectionCenter
                if (presses && event.type == KeyEventType.KeyUp) tell("chuck")
                presses
            }
            .focusable(!over, interaction)
            .clearAndSetSemantics {
                contentDescription = label
                stateDescription = scene?.value.orEmpty()
                role = Role.Button
                if (over) return@clearAndSetSemantics disabled()
                onClick { tell("chuck"); true }
                customActions = listOf(CustomAccessibilityAction(lob) { tell("lob"); true })
            }
            .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown()
                    if (isOver) return@awaitEachGesture
                    down.consume()
                    point("down", down.position, down.uptimeMillis)
                    var lifted = false
                    try {
                        while (!lifted) {
                            val change = awaitPointerEvent().changes.firstOrNull { it.id == down.id }
                            if (change == null || change.isConsumed) break
                            change.consume()
                            lifted = !change.pressed
                            point(if (lifted) "up" else "move", change.position, change.uptimeMillis)
                        }
                    } finally {
                        if (!lifted) tell("lost")
                    }
                }
            },
    ) {
        val now = scene ?: return@Canvas
        drawIntoCanvas { into ->
            val canvas = into.nativeCanvas
            fun middle() = (paint.ascent() + paint.descent()) / 2
            val count = now.sprites.size / 9
            for (index in 0..count) {
                now.tag?.takeIf { it.getInt("after") == index }?.let { tag ->
                    // On cream of its own, or it's lost against the pile.
                    val words = tag.getString("words")
                    paint.typeface = bold
                    paint.textSize = 22 * density
                    val tall = 28 * density
                    val long = max(tall, paint.measureText(words) + 16 * density)
                    val x = tag.getDouble("x").toFloat() * density
                    val y = tag.getDouble("y").toFloat() * density
                    paint.color = CREAM
                    canvas.drawRoundRect(x, y - tall / 2, x + long, y + tall / 2, tall / 2, tall / 2, paint)
                    paint.color = BROWN
                    canvas.drawText(words, x + long / 2, y - middle(), paint)
                }
                if (index == count) break
                val at = index * 9
                val one = now.sprites
                paint.typeface = null
                paint.textSize = now.size * density
                paint.color = 0xFF000000.toInt()
                paint.alpha = (255 * one[at + 7]).toInt()
                if (one[at + 8] > 0) paint.setShadowLayer(8 * density, 0f, 6 * density, 0x4D000000) else paint.clearShadowLayer()
                canvas.save()
                canvas.translate(one[at + 1] * density, one[at + 2] * density)
                canvas.scale(one[at + 3], one[at + 4])
                canvas.rotate(Math.toDegrees(one[at + 5].toDouble()).toFloat())
                canvas.scale(one[at + 6], one[at + 6])
                canvas.drawText(now.emoji[one[at].toInt()], 0f, -middle(), paint)
                canvas.restore()
            }
            paint.clearShadowLayer()
        }
    }
}
