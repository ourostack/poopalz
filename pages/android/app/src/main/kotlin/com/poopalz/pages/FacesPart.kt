package com.poopalz.pages

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import bot.ouro.ui.hx.Ouro
import bot.ouro.ui.hx.OuroScreenPart

private class Person(val seat: String, val name: String, val initials: String, val hue: Int, val mark: String, val asleep: Boolean)

/** `App.Faces` in pages/parts/App.Faces.json, as Poopalz/Features/Play/WhosHere.swift draws it. */
@Composable
internal fun OuroScreenPart.FacesPart() {
    val (names, initials, hues, marks, asleep) = listOf("names", "initials", "hues", "marks", "asleep").map { list(it) }
    val people = list("seats").mapIndexed { index, seat -> Person(seat, names[index], initials[index], hues[index].toInt(), marks[index], seat in asleep) }
    val label = words("label")
    val named = people.size <= 5
    val side = if (people.size > 8) 34.dp else if (named) 46.dp else 38.dp
    val gap = 6.dp
    val ink = Ouro.look.colors.foreground
    // As tall for thirty as for one.
    val height = 50.dp + with(LocalDensity.current) { 16.sp.toDp() }
    BoxWithConstraints(Modifier.fillMaxWidth().height(height).clearAndSetSemantics { contentDescription = label }, Alignment.TopCenter) {
        // A few share the whole row, so there's room for their names.
        val cell = if (named) ((maxWidth + gap) / people.size.coerceAtLeast(1) - gap).coerceIn(side, 110.dp) else side
        val fits = ((maxWidth + gap) / (cell + gap)).toInt().coerceAtLeast(2)
        val shown = if (named || people.size <= fits) people else people.take(fits - 1)
        Row(horizontalArrangement = Arrangement.spacedBy(gap)) {
            for (person in shown) key(person.seat) {
                Column(Modifier.width(cell), Arrangement.spacedBy(2.dp), Alignment.CenterHorizontally) {
                    Face(person, side, named)
                    if (named) Fitted(person.name, 12f, TextStyle(ink, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center))
                }
            }
            if (shown.size < people.size) {
                Box(Modifier.size(side), Alignment.Center) {
                    Fitted("+${people.size - shown.size}", 13f, TextStyle(ink, fontWeight = FontWeight.ExtraBold, textAlign = TextAlign.Center))
                }
            }
        }
    }
}

/** One line, as small as 0.6 of its size before it's cut off. */
@Composable
private fun Fitted(text: String, size: Float, style: TextStyle) =
    BasicText(text, style = style, maxLines = 1, overflow = TextOverflow.Ellipsis, autoSize = TextAutoSize.StepBased((size * 0.6f).sp, size.sp, 0.5.sp))

@Composable
private fun Face(person: Person, side: Dp, named: Boolean) {
    val colors = Ouro.look.colors
    val hue = with(colors) { listOf(avatar1, avatar2, avatar3, avatar4, avatar5, avatar6, avatar7, avatar8) }.let { it[(person.hue - 1) % it.size] }
    val faded = if (person.asleep) 0.5f else 1f
    Box(Modifier.size(side)) {
        Box(Modifier.fillMaxSize().alpha(faded).background(colors.card, CircleShape).background(hue.copy(alpha = 0.2f), CircleShape), Alignment.Center) {
            // Your name is under it when there's room.
            val inside = if (person.name == "You" && !named) person.name else person.initials
            if (inside.isEmpty()) {
                Canvas(Modifier.size(side * 0.4f)) {
                    drawCircle(colors.foreground, size.width * 0.25f, Offset(size.width / 2, size.height * 0.25f))
                    drawRoundRect(colors.foreground, Offset(size.width * 0.05f, size.height * 0.58f), Size(size.width * 0.9f, size.height * 0.42f), CornerRadius(size.width * 0.3f))
                }
            } else {
                Sized(inside, side * 0.36f, TextStyle(colors.foreground, fontWeight = FontWeight.ExtraBold))
            }
        }
        Box(Modifier.fillMaxSize().border(3.dp, hue, CircleShape))
        Sized(person.mark, side * 0.36f, modifier = Modifier.align(Alignment.BottomEnd).offset(side * 0.16f, side * 0.06f).alpha(faded))
        if (person.asleep) Sized("💤", side * 0.34f, modifier = Modifier.align(Alignment.TopEnd).offset(side * 0.12f, side * -0.1f))
    }
}

/** The same size whatever size of text somebody chose, because the circle stays the same too. */
@Composable
private fun Sized(text: String, size: Dp, style: TextStyle = TextStyle.Default, modifier: Modifier = Modifier) =
    BasicText(text, modifier, style.copy(fontSize = with(LocalDensity.current) { size.toSp() }), maxLines = 1, softWrap = false)
