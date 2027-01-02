package com.poopalz.pages

import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import bot.ouro.ui.hx.Ouro
import bot.ouro.ui.hx.OuroScreenPart

private val light = listOf(Color(0xFF5A3418), Color(0xFFC8874A), Color(0xFFE8C9A0))
private val dark = listOf(Color(0xFFA86F45), Color(0xFFE1B07F), Color(0xFF7D5A40))

/** `App.FormMixes` in pages/parts/App.FormMixes.json, as `FormMixBar` in Poopalz/Features/Me/MeView.swift draws it. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun OuroScreenPart.FormMixesPart() {
    val fills = if (isSystemInDarkTheme()) dark else light
    val small = TextStyle(Ouro.look.colors.mutedForeground, 12.sp)
    val words = list("words")
    val mixes = list("mixes")
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        list("titles").forEachIndexed { index, title ->
            Column(Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = words[index] }, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                BasicText(title, style = small.copy(fontWeight = FontWeight.SemiBold))
                val counts = mixes[index].split(",").map { it.toFloat() }
                // A lone poo among many still shows.
                val least = counts.sum() / 50
                Row(Modifier.fillMaxWidth().height(12.dp).clip(CircleShape), horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                    counts.zip(fills).forEach { (count, fill) -> if (count > 0) Box(Modifier.weight(maxOf(count, least)).fillMaxHeight().background(fill)) }
                }
            }
        }
        FlowRow(Modifier.clearAndSetSemantics {}, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            list("forms").zip(fills).forEach { (form, fill) ->
                Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(8.dp).background(fill, CircleShape))
                    BasicText(form, style = small)
                }
            }
        }
    }
}
