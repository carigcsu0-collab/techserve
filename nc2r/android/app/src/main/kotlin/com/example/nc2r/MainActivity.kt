package com.example.nc2r

import android.Manifest
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingStart: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "techserve/download")
        DownloadForegroundService.timeoutHandler = { channel.invokeMethod("timeout", null) }
        channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        if (pendingStart != null) {
                            result.error("busy", "A download is already starting.", null)
                        } else if (Build.VERSION.SDK_INT >= 33 &&
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                        ) {
                            pendingStart = result
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7821)
                        } else {
                            pendingStart = result
                            startDownloadService(result)
                        }
                    }
                    "update" -> {
                        val service = DownloadForegroundService.instance
                        if (service == null) {
                            result.error("not_running", "The download service is not running.", null)
                        } else {
                            service.update(
                                call.argument<String>("text") ?: "Downloading",
                                call.argument<Int>("progress") ?: -1
                            )
                            result.success(null)
                        }
                    }
                    "stop" -> {
                        DownloadForegroundService.stopHandler = { result.success(null) }
                        if (!stopService(Intent(this, DownloadForegroundService::class.java))) {
                            DownloadForegroundService.stopHandler = null
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun startDownloadService(result: MethodChannel.Result) {
        try {
            DownloadForegroundService.startHandler = { error ->
                pendingStart = null
                if (error == null) {
                    val manager = getSystemService(NotificationManager::class.java)
                    val notificationsEnabled = manager.areNotificationsEnabled() &&
                        (Build.VERSION.SDK_INT < 26 ||
                            manager.getNotificationChannel(DownloadForegroundService.CHANNEL)?.importance !=
                            NotificationManager.IMPORTANCE_NONE)
                    result.success(notificationsEnabled)
                } else {
                    result.error("start_failed", error, null)
                }
            }
            val intent = Intent(this, DownloadForegroundService::class.java).apply {
                action = DownloadForegroundService.START
            }
            if (Build.VERSION.SDK_INT >= 26) startForegroundService(intent) else startService(intent)
        } catch (error: RuntimeException) {
            DownloadForegroundService.startHandler = null
            pendingStart = null
            result.error("start_failed", error.message, null)
        }
    }

    @Deprecated("Deprecated in Android")
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 7821) {
            val result = pendingStart ?: return
            startDownloadService(result)
        }
    }

    override fun onDestroy() {
        DownloadForegroundService.timeoutHandler = null
        DownloadForegroundService.startHandler = null
        DownloadForegroundService.stopHandler = null
        stopService(Intent(this, DownloadForegroundService::class.java))
        super.onDestroy()
    }
}
