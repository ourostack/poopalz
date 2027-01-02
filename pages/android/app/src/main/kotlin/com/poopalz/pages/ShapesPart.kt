package com.poopalz.pages

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import bot.ouro.ui.hx.Ouro
import bot.ouro.ui.hx.OuroScreenPart

private const val WIDE = 42f
private const val HIGH = 32f

/** `App.Shapes` in pages/parts/App.Shapes.json: the shapes under How'd it go? */
@Composable
internal fun OuroScreenPart.ShapesPart() =
    Shapes(words("label"), list("options"), list("names"), list("drawings"), props["chosen"] as? String, Modifier.focusRequester(focus)) { send("pick", mapOf("option" to it)) }

@Composable
private fun Shapes(label: String, options: List<String>, names: List<String>, drawings: List<String>, chosen: String?, modifier: Modifier, onPick: (String) -> Unit) {
    val colors = Ouro.look.colors
    BoxWithConstraints(modifier.fillMaxWidth().semantics { contentDescription = label }) {
        val least = 42.dp * maxOf(1f, LocalDensity.current.fontScale)
        val columns = ((maxWidth + 6.dp) / (least + 6.dp)).toInt().coerceIn(1, options.size.coerceAtLeast(1))
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            options.indices.chunked(columns).forEach { row ->
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    row.forEach { index ->
                        val option = options[index]
                        val on = option == chosen
                        val edge = RoundedCornerShape(12.dp)
                        Column(
                            Modifier.weight(1f).clip(edge).background(colors.card).background(colors.primary.copy(alpha = if (on) 0.2f else 0f)).border(2.dp, if (on) colors.primary else colors.border, edge)
                                .toggleable(on, role = Role.Checkbox) { onPick(option) }
                                // With anything left inside it, Android puts the name on one part and whether it's picked on another.
                                .clearAndSetSemantics { contentDescription = names[index] }.padding(vertical = 8.dp),
                            Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally,
                        ) {
                            val path = remember(drawings[index]) { PathParser().parsePathString(drawings[index]).toPath() }
                            Canvas(Modifier.padding(horizontal = 4.dp).widthIn(max = 64.dp).fillMaxWidth().aspectRatio(WIDE / HIGH)) {
                                scale(size.width / WIDE, size.height / HIGH, Offset.Zero) { drawPath(path, colors.primary) }
                            }
                            BasicText(option, style = TextStyle(colors.foreground, 14.sp, FontWeight.SemiBold))
                        }
                    }
                    repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
                }
            }
        }
    }
}
