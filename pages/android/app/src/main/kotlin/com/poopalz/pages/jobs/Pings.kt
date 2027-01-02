package com.poopalz.pages

import android.Manifest
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import androidx.activity.result.contract.ActivityResultContracts.RequestPermission
import bot.ouro.ui.app.OuroAppJobScope
import bot.ouro.ui.app.OuroJobFailed
import bot.ouro.ui.app.OuroJobFailure

/** Whether this phone lets Poopalz ping, and Android's own question. What it's asked and answers is at the top of PushAsking.swift. */
object Pings : PageJob {
    override suspend fun OuroAppJobScope.answer(context: Context, input: Any?): Any? {
        when ((input as? Map<*, *>)?.get("do")) {
            "look" -> {}
            "ask" -> if (Build.VERSION.SDK_INT >= 33) {
                ask(RequestPermission(), Manifest.permission.POST_NOTIFICATIONS)
                kept(context).edit().putBoolean("asked", true).apply()
            }
            else -> throw OuroJobFailed(OuroJobFailure.Unsupported)
        }
        return mapOf("pings" to now(context))
    }

    private fun kept(context: Context) = context.getSharedPreferences("pings", Context.MODE_PRIVATE)

    private fun now(context: Context): String = when {
        context.getSystemService(NotificationManager::class.java).areNotificationsEnabled() -> "on"
        // Before Android 13 they're on until somebody turns them off. After it, Android doesn't say whether it has asked.
        Build.VERSION.SDK_INT < 33 || kept(context).getBoolean("asked", false) -> "off"
        else -> "neverAsked"
    }
}
