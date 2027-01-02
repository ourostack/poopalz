package com.poopalz.pages

import android.app.Application
import android.os.Bundle
import android.util.Log
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.imePadding
import androidx.compose.ui.Modifier
import bot.ouro.ui.app.OuroApp
import bot.ouro.ui.app.OuroAppScreen
import bot.ouro.ui.app.OuroBrain
import bot.ouro.ui.app.OuroCrashReports
import bot.ouro.ui.app.OuroPacket
import bot.ouro.ui.hx.OuroTheme
import java.nio.ByteBuffer
import java.nio.ByteOrder

class PagesApp : Application() {
    lateinit var pages: OuroApp
        private set

    /** Made here, and not when its first page opens, so a crash before then is reported too. */
    override fun onCreate() {
        super.onCreate()
        pages = OuroApp(
            this, parts = appParts(this), jobs = appJobs(this), onProblem = { Log.e("PAGES", "problem $it") },
            // The setting is the switch in Settings.swift.
            crashReports = OuroCrashReports(getString(R.string.reports_to), "poopalz.countingOff"),
        ) { SwiftBrain() }
    }
}

class PagesActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) ownJobs.values.forEach { it.opened(this) }
        enableEdgeToEdge()
        setContent {
            OuroTheme(AppLook) {
                // Above the keyboard, so all of a page can still be scrolled to while it's up.
                OuroAppScreen((application as PagesApp).pages, Modifier.imePadding())
            }
        }
    }
}

/** The rules and pages in Packages/PoopalzPages. */
class SwiftBrain : OuroBrain {
    override suspend fun reply(message: OuroPacket): OuroPacket =
        unframed(checkNotNull(on(framed(message))) { "The Swift brain couldn't read a message." })

    companion object {
        init { System.loadLibrary("PagesDoor") }
        @JvmStatic external fun on(message: ByteArray): ByteArray?
    }
}

/** One run of bytes, as `Packet(framed:)` in Packages/PoopalzPages has it. */
private fun framed(packet: OuroPacket): ByteArray {
    val parts = listOf(packet.json.encodeToByteArray()) + packet.bytes
    val all = ByteBuffer.allocate(parts.sumOf { 4 + it.size }).order(ByteOrder.LITTLE_ENDIAN)
    parts.forEach { all.putInt(it.size).put(it) }
    return all.array()
}

internal fun unframed(framed: ByteArray): OuroPacket {
    val all = ByteBuffer.wrap(framed).order(ByteOrder.LITTLE_ENDIAN)
    val parts = buildList { while (all.hasRemaining()) add(ByteArray(all.getInt()).also { all.get(it) }) }
    return OuroPacket(parts.first().decodeToString(), parts.drop(1))
}
