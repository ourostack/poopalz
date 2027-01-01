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
fun pingsJob(context: Context): suspend OuroAppJobScope.(Any?) -> Any? {
    val kept = context.getSharedPreferences("pings", Context.MODE_PRIVATE)
    fun now(): String = when {
        context.getSystemService(NotificationManager::class.java).areNotificationsEnabled() -> "on"
        // Before Android 13 they're on until somebody turns them off. After it, Android doesn't say whether it has asked.
        Build.VERSION.SDK_INT < 33 || kept.getBoolean("asked", false) -> "off"
        else -> "neverAsked"
    }
    return { input ->
        when ((input as? Map<*, *>)?.get("do")) {
            "look" -> {}
            "ask" -> if (Build.VERSION.SDK_INT >= 33) {
                ask(RequestPermission(), Manifest.permission.POST_NOTIFICATIONS)
                kept.edit().putBoolean("asked", true).apply()
            }
            else -> throw OuroJobFailed(OuroJobFailure.Unsupported)
        }
        mapOf("pings" to now())
    }
}
