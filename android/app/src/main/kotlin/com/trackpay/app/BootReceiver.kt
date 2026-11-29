package com.trackpay.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Turns shake-to-add back on after the phone restarts or the app is updated. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED && intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        if (QuickStore.enabled(c)) {
            try { MainActivity.startShake(c) } catch (_: Exception) {}
        }
    }
}
