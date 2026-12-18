package com.rdesk.rdesk_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

class RDeskProjectionService : Service() {
    companion object {
        private const val CHANNEL_ID = "rdesk_screen_capture"
        private const val NOTIFICATION_ID = 4201
        private val mainHandler = android.os.Handler(android.os.Looper.getMainLooper())
        @Volatile private var pendingStart: ((String?) -> Unit)? = null
        private val startTimeout = Runnable {
            val callback = pendingStart
            pendingStart = null
            callback?.invoke("Android did not start the screen-sharing foreground service in time")
        }

        fun start(context: android.content.Context, callback: (String?) -> Unit) {
            pendingStart = callback
            mainHandler.removeCallbacks(startTimeout)
            mainHandler.postDelayed(startTimeout, 7000)
            try {
                val intent = Intent(context, RDeskProjectionService::class.java)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            } catch (error: Exception) {
                mainHandler.removeCallbacks(startTimeout)
                pendingStart = null
                callback(error.message ?: error.javaClass.simpleName)
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Screen sharing",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Shown while RDesk is sharing this device's screen"
                setShowBadge(false)
            }
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (pendingStart == null) { stopSelf(startId); return START_NOT_STICKY }
        val notification: Notification =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(this, CHANNEL_ID)
                    .setSmallIcon(android.R.drawable.ic_menu_view)
                    .setContentTitle("RDesk screen sharing")
                    .setContentText("Your screen is being shared with an approved device")
                    .setOngoing(true)
                    .setCategory(Notification.CATEGORY_SERVICE)
                    .build()
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(this)
                    .setSmallIcon(android.R.drawable.ic_menu_view)
                    .setContentTitle("RDesk screen sharing")
                    .setContentText("Your screen is being shared with an approved device")
                    .setOngoing(true)
                    .build()
            }

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            mainHandler.removeCallbacks(startTimeout)
            val callback = pendingStart
            pendingStart = null
            callback?.invoke(null)
        } catch (error: Exception) {
            mainHandler.removeCallbacks(startTimeout)
            val callback = pendingStart
            pendingStart = null
            callback?.invoke(error.message ?: error.javaClass.simpleName)
            stopSelf()
        }
        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
