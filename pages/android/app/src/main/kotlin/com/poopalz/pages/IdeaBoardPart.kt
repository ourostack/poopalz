package com.poopalz.pages

import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.sp
import bot.ouro.ui.hx.Ouro
import bot.ouro.ui.hx.OuroScreenPart

/** `App.IdeaBoard` in pages/parts/App.IdeaBoard.json. Ouro UI has no board for Android yet (ourostack/ouro-ui-android#260), so it says that. */
@Composable
internal fun OuroScreenPart.IdeaBoardPart() {
    BasicText(words("missing"), style = TextStyle(color = Ouro.look.colors.mutedForeground, fontSize = 16.sp, lineHeight = 22.sp))
}
