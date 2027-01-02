package com.poopalz.pages

import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.dp
import bot.ouro.ui.hx.Ouro
import bot.ouro.ui.hx.OuroScreenPart

/** The iPhone app's pictures, which app/build.gradle.kts turns into Android's. */
private val poses = mapOf(
    "stand" to R.drawable.pose_stand, "wave" to R.drawable.pose_wave, "cheer" to R.drawable.pose_cheer,
    "sleepy" to R.drawable.pose_sleepy, "point" to R.drawable.pose_point, "send" to R.drawable.pose_send,
    "proud" to R.drawable.pose_proud, "oh" to R.drawable.pose_oh, "highFive" to R.drawable.pose_high_five,
)
private val easeInOut = CubicBezierEasing(0.42f, 0f, 0.58f, 1f)

/** `App.Pal` in pages/parts/App.Pal.json, as Poopalz/Design/PalArt.swift draws it. */
@Composable
internal fun OuroScreenPart.PalPart() {
    val density = LocalDensity.current
    val room = LocalWindowInfo.current.containerSize.height / density.density / density.fontScale
    if (props["givesWay"] == true && room < 700) return
    val height = when (words("size")) { "sm" -> 110.dp; "lg" -> 200.dp; else -> 140.dp }
    // From 0, down, to 1, up. Halfway is the picture as it is.
    val up = if (Ouro.look.reduceMotion) null else rememberInfiniteTransition(label = "pal")
        .animateFloat(0f, 1f, infiniteRepeatable(tween(1100, easing = easeInOut), RepeatMode.Reverse), label = "pal")
    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
        Image(
            painterResource(poses[words("pose")] ?: R.drawable.pose_stand), contentDescription = null,
            modifier = Modifier.height(height).graphicsLayer {
                val at = up?.value ?: return@graphicsLayer
                transformOrigin = TransformOrigin(0.5f, 1f)
                translationY = (3 - 8 * at).dp.toPx()
                rotationZ = 3 * at - 1.5f
                scaleX = 1.015f - 0.03f * at
                scaleY = 0.98f + 0.04f * at
            },
        )
    }
}
