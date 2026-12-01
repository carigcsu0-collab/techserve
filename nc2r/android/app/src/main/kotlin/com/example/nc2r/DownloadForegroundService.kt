package com.example.nc2r

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

class DownloadForegroundService : Service() {
    companion object {
        const val START = "techserve.download.START"
        var timeoutHandler: (() -> Unit)? = null
        var startHandler: ((String?) -> Unit)? = null
        var stopHandler: (() -> Unit)? = null
        var instance: DownloadForegroundService? = null
            private set
        const val CHANNEL = "offline_downloads"
        private const val NOTIFICATION_ID = 17821
    }

    private var wakeLock: PowerManager.WakeLock? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
        if (Build.VERSION.SDK_INT >= 26) {
            val channel = NotificationChannel(CHANNEL, "Offline downloads", NotificationManager.IMPORTANCE_LOW)
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            START -> try {
                startForeground(NOTIFICATION_ID, notification("Preparing download", -1))
                val power = getSystemService(Context.POWER_SERVICE) as PowerManager
                wakeLock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "techserve:offlineDownload").apply {
                    acquire(6 * 60 * 60 * 1000L)
                }
                startHandler?.invoke(null)
                startHandler = null
            } catch (error: RuntimeException) {
                startHandler?.invoke(error.message ?: "Could not start the download service.")
                startHandler = null
                stopSelf()
            }
        }
        return START_NOT_STICKY
    }

    fun update(text: String, progress: Int) {
        getSystemService(NotificationManager::class.java)
            .notify(NOTIFICATION_ID, notification(text, progress))
    }

    private fun notification(text: String, progress: Int): Notification {
        val openApp = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL)
            else Notification.Builder(this)
        return builder
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle("TechServe offline download")
            .setContentText(text)
            .setContentIntent(openApp)
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .setProgress(100, progress.coerceAtLeast(0), progress < 0)
            .build()
    }

    override fun onDestroy() {
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        instance = null
        stopHandler?.invoke()
        stopHandler = null
        super.onDestroy()
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        timeoutHandler?.invoke()
        stopSelf()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
