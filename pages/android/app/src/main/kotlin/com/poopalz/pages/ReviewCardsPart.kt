package com.poopalz.pages

import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.focusable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.FileProvider
import bot.ouro.ui.hx.Ouro
import bot.ouro.ui.hx.OuroButton
import bot.ouro.ui.hx.OuroScreenPart
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Lets another app read a picture that was shared. Android keeps one provider of each class. */
class ReviewFiles : FileProvider()

private class ReviewCard(val mark: String, val title: String, val words: String, val fill: Color)

private val round = RoundedCornerShape(32.dp)

/** `App.ReviewCards` in pages/parts/App.ReviewCards.json, as Poopalz/Features/Me/ReviewSheet.swift draws it. */
@Composable
internal fun OuroScreenPart.ReviewCardsPart() {
    val (marks, words, fills) = listOf(list("marks"), list("words"), list("fills"))
    val cards = list("titles").mapIndexed { index, title -> ReviewCard(marks[index], title, words[index], color(fills[index])) }
    val places = props["places"] as? String
    val count = cards.size + if (places == null) 0 else 1
    val pager = rememberPagerState { count }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val colors = Ouro.look.colors
    val still = Ouro.look.reduceMotion
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val footer = words("footer")
    val picture = words("picture")
    val label = words("label")

    fun go(to: Int): Boolean {
        if (to !in 0 until count) return false
        scope.launch { if (still) pager.scrollToPage(to) else pager.animateScrollToPage(to) }
        return true
    }

    val room = with(LocalDensity.current) { LocalWindowInfo.current.containerSize.height.toDp() }
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp), Alignment.CenterHorizontally) {
        HorizontalPager(
            pager,
            Modifier
                .focusRequester(focus)
                .onKeyEvent { event ->
                    event.type == KeyEventType.KeyDown && when (event.key) {
                        Key.DirectionRight -> go(pager.targetPage + 1)
                        Key.DirectionLeft -> go(pager.targetPage - 1)
                        else -> false
                    }
                }
                .focusable(interactionSource = interaction)
                .semantics { contentDescription = label }
                .fillMaxWidth()
                .height((room * 0.55f).coerceIn(280.dp, 450.dp))
                .then(if (focused) Modifier.border(3.dp, colors.ring, round) else Modifier),
            pageSpacing = 16.dp,
        ) { index ->
            val card = cards.getOrNull(index)
            if (card != null) {
                Card(card.fill, "${card.title}, ${card.words}, $footer") {
                    val shadow = Shadow(Color.Black.copy(alpha = 0.22f), Offset(0f, with(LocalDensity.current) { 1.dp.toPx() }), with(LocalDensity.current) { 1.5.dp.toPx() })
                    fun style(size: Int, weight: Int) = TextStyle(Color.White, size.sp, FontWeight(weight), shadow = shadow, textAlign = TextAlign.Center)
                    Spacer(Modifier.weight(1f))
                    // The same size whatever size of text somebody chose, as in today's app.
                    BasicText(card.mark, style = TextStyle(fontSize = with(LocalDensity.current) { 96.dp.toSp() }))
                    BasicText(card.title, style = style(34, 800))
                    BasicText(card.words, style = style(20, 600))
                    Spacer(Modifier.weight(1f))
                    BasicText(footer, style = style(13, 800))
                }
            } else {
                val spots = list("spotWords")
                Card(colors.card, (listOf(places.orEmpty()) + spots).joinToString()) {
                    Spacer(Modifier.weight(1f))
                    BasicText(places.orEmpty(), style = TextStyle(colors.cardForeground, 24.sp, FontWeight.ExtraBold, textAlign = TextAlign.Center))
                    for (spot in spots) {
                        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
                            BasicText("💩", style = TextStyle(fontSize = 16.sp))
                            BasicText(spot, style = TextStyle(colors.cardForeground, 16.sp, FontWeight.SemiBold))
                        }
                    }
                    Spacer(Modifier.weight(1f))
                }
            }
        }
        Row(Modifier.clearAndSetSemantics {}, Arrangement.spacedBy(8.dp)) {
            repeat(count) { Box(Modifier.size(8.dp).background(colors.primary.copy(alpha = if (it == pager.currentPage) 1f else 0.25f), CircleShape)) }
        }
        val card = cards.getOrNull(pager.currentPage)
        if (card != null) {
            OuroButton(words("share"), { scope.launch { share(context, card, footer, picture) } }, Modifier.fillMaxWidth())
        } else {
            Row(Modifier.heightIn(min = 48.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
                val style = TextStyle(colors.mutedForeground, 15.sp, FontWeight.SemiBold)
                BasicText("🔒", Modifier.clearAndSetSemantics {}, style)
                BasicText(words("private"), style = style)
            }
        }
    }
}

/** With big words, or on a short screen, it scrolls rather than cut anything off. */
@Composable
private fun Card(fill: Color, says: String, content: @Composable ColumnScope.() -> Unit) = BoxWithConstraints(Modifier.fillMaxSize().clip(round).background(fill)) {
    Column(
        Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).heightIn(min = maxHeight).padding(24.dp).clearAndSetSemantics { contentDescription = says },
        Arrangement.spacedBy(14.dp), Alignment.CenterHorizontally, content,
    )
}

private suspend fun share(context: Context, card: ReviewCard, footer: String, name: String) {
    val picture = withContext(Dispatchers.IO) {
        // One folder a card, so sharing another doesn't change a picture some app is still reading.
        val file = File(context.cacheDir, "shared/${card.title.hashCode()}/${name.replace('/', '-')}.png")
        file.parentFile?.mkdirs()
        file.outputStream().use { draw(card, footer).compress(Bitmap.CompressFormat.PNG, 100, it) }
        FileProvider.getUriForFile(context, "${context.packageName}.shared", file)
    }
    val send = Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM, picture).putExtra(Intent.EXTRA_TITLE, name).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    send.clipData = ClipData.newRawUri(name, picture)
    context.startActivity(Intent.createChooser(send, null))
}

/** The card as a picture, 360 by 450 at three times the size, as today's app shares it. */
private fun draw(card: ReviewCard, footer: String): Bitmap {
    val picture = Bitmap.createBitmap(1080, 1350, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(picture)
    canvas.drawColor(card.fill.toArgb())
    fun lines(text: String, size: Int, bold: Boolean): StaticLayout {
        val paint = TextPaint(TextPaint.ANTI_ALIAS_FLAG).apply {
            color = Color.White.toArgb()
            textSize = size * 3f
            if (bold) typeface = Typeface.DEFAULT_BOLD
            if (bold) setShadowLayer(4.5f, 0f, 3f, Color.Black.copy(alpha = 0.22f).toArgb())
        }
        return StaticLayout.Builder.obtain(text, 0, text.length, paint, 312 * 3).setAlignment(Layout.Alignment.ALIGN_CENTER).build()
    }
    fun put(lines: StaticLayout, y: Float) {
        canvas.save()
        canvas.translate(24 * 3f, y)
        lines.draw(canvas)
        canvas.restore()
    }
    val foot = lines(footer, 13, true)
    val end = 1350 - 24 * 3f - foot.height
    put(foot, end)
    val parts = listOf(lines(card.mark, 96, false), lines(card.title, 34, true), lines(card.words, 20, true))
    var y = (24 * 3 + end - parts.sumOf { it.height } - 2 * 14 * 3) / 2
    for (part in parts) {
        put(part, y)
        y += part.height + 14 * 3
    }
    return picture
}
