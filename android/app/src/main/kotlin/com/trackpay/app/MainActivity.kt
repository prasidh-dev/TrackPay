package com.trackpay.app

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "trackpay/quick").setMethodCallHandler { call, result ->
            when (call.method) {
                "canOverlay" -> result.success(Settings.canDrawOverlays(this))
                "openOverlaySettings" -> {
                    startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))
                    result.success(null)
                }
                "isOn" -> result.success(QuickStore.enabled(this))
                "setOn" -> {
                    val on = call.arguments as Boolean
                    QuickStore.setEnabled(this, on)
                    if (on) startShake(this) else stopService(Intent(this, ShakeService::class.java))
                    result.success(null)
                }
                "setOptions" -> { QuickStore.setOptions(this, call.arguments as String); result.success(null) }
                "takePending" -> result.success(QuickStore.takePending(this))
                "openUrl" -> {
                    startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(call.arguments as String)))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onResume() {
        super.onResume()
        // keep the shake service alive if it was turned on (e.g. after the system stopped it)
        if (QuickStore.enabled(this) && !ShakeService.running) startShake(this)
    }

    companion object {
        fun startShake(c: Context) {
            val i = Intent(c, ShakeService::class.java)
            if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i) else c.startService(i)
        }
    }
}
