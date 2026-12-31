package com.poopalz.pages

import android.app.Application
import android.os.Bundle
import android.util.Log
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import bot.ouro.ui.app.OuroApp
import bot.ouro.ui.app.OuroAppScreen
import bot.ouro.ui.app.OuroBrain
import bot.ouro.ui.app.OuroPacket
import bot.ouro.ui.hx.OuroTheme

class PagesApp : Application() {
    val pages by lazy { OuroApp(this, onProblem = { Log.e("PAGES", "problem $it") }) { SwiftBrain() } }
}

class PagesActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            OuroTheme(AppLook) {
                OuroAppScreen((application as PagesApp).pages)
            }
        }
    }
}

/** The rules and pages in Packages/PoopalzPages. */
class SwiftBrain : OuroBrain {
    override suspend fun reply(message: OuroPacket): OuroPacket =
        OuroPacket(checkNotNull(on(message.json.encodeToByteArray())) { "The Swift brain couldn't read a message." }.decodeToString(), emptyList())

    companion object {
        init { System.loadLibrary("PagesDoor") }
        @JvmStatic external fun on(message: ByteArray): ByteArray?
    }
}
