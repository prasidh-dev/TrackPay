package com.trackpay.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.IBinder
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.provider.Settings
import kotlin.math.sqrt

/**
 * Runs in the background while "Shake to add" is on. A firm shake opens the quick-add box
 * over whatever app is in front. The ongoing notification also has an "Add" button.
 */
class ShakeService : Service(), SensorEventListener {
    private var sensors: SensorManager? = null
    private val peaks = ArrayList<Long>()
    private var lastTrigger = 0L
    private var overlay: QuickAddOverlay? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        startInForeground()
        sensors = getSystemService(Context.SENSOR_SERVICE) as SensorManager
        sensors?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)?.let {
            sensors?.registerListener(this, it, SensorManager.SENSOR_DELAY_UI)
        }
        running = true
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_SHOW) showBox()
        return START_STICKY
    }

    override fun onDestroy() {
        sensors?.unregisterListener(this)
        overlay?.close()
        running = false
        super.onDestroy()
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    override fun onSensorChanged(e: SensorEvent) {
        val x = e.values[0] / SensorManager.GRAVITY_EARTH
        val y = e.values[1] / SensorManager.GRAVITY_EARTH
        val z = e.values[2] / SensorManager.GRAVITY_EARTH
        val g = sqrt(x * x + y * y + z * z)
        if (g < THRESHOLD_G) return
        val now = SystemClock.elapsedRealtime()
        if (now - lastTrigger < COOLDOWN_MS) return
        // a shake is several hard jolts close together; one bump (walking, a pothole) is not
        if (peaks.isNotEmpty() && now - peaks.last() < 120) return
        peaks.add(now)
        peaks.removeAll { now - it > WINDOW_MS }
        if (peaks.size >= PEAKS_NEEDED) {
            peaks.clear()
            lastTrigger = now
            showBox()
        }
    }

    private fun showBox() {
        if (!Settings.canDrawOverlays(this)) return
        if (overlay?.isShowing == true) return
        buzz()
        overlay = QuickAddOverlay(this).also { it.show() }
    }

    private fun buzz() {
        val v = getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator ?: return
        if (Build.VERSION.SDK_INT >= 26) v.vibrate(VibrationEffect.createOneShot(40, VibrationEffect.DEFAULT_AMPLITUDE))
    }

    private fun startInForeground() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            val ch = NotificationChannel(CHANNEL, "Shake to add", NotificationManager.IMPORTANCE_MIN)
            ch.setShowBadge(false)
            nm.createNotificationChannel(ch)
        }
        val add = PendingIntent.getService(
            this, 1, Intent(this, ShakeService::class.java).setAction(ACTION_SHOW),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val open = PendingIntent.getActivity(
            this, 2, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL) else Notification.Builder(this)
        val n = b.setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Shake to add an expense")
            .setContentText("Or tap Add")
            .setOngoing(true)
            .setContentIntent(open)
            .addAction(Notification.Action.Builder(null, "Add", add).build())
            .build()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIF_ID, n, 0x40000000 /* FOREGROUND_SERVICE_TYPE_SPECIAL_USE */)
        } else {
            startForeground(NOTIF_ID, n)
        }
    }

    companion object {
        const val ACTION_SHOW = "com.trackpay.app.SHOW_QUICK_ADD"
        private const val CHANNEL = "shake"
        private const val NOTIF_ID = 7
        private const val THRESHOLD_G = 2.6f
        private const val WINDOW_MS = 1200L
        private const val PEAKS_NEEDED = 3
        private const val COOLDOWN_MS = 2500L
        var running = false
    }
}
