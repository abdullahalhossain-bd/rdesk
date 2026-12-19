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
        @Volatile private var locationSharing = false
        @Volatile private var running: RDeskProjectionService? = null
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
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent)
                else context.startService(intent)
            } catch (error: Exception) {
                mainHandler.removeCallbacks(startTimeout)
                pendingStart = null
                callback(error.message ?: error.javaClass.simpleName)
            }
        }

        fun setLocationSharing(context: android.content.Context, enabled: Boolean) {
            locationSharing = enabled
            mainHandler.post { running?.refreshNotification() }
        }
    }

    override fun onCreate() {
        super.onCreate()
        running = this
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID, "Screen and location sharing", NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Shown while RDesk shares this device's screen or live location"
                setShowBadge(false)
            }
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (pendingStart == null) { stopSelf(startId); return START_NOT_STICKY }
        refreshNotification()
        mainHandler.removeCallbacks(startTimeout)
        val callback = pendingStart
        pendingStart = null
        callback?.invoke(null)
        return START_NOT_STICKY
    }

    private fun refreshNotification() {
        val notification: Notification =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(this, CHANNEL_ID)
                    .setSmallIcon(android.R.drawable.ic_menu_view)
                    .setContentTitle(if (locationSharing) "RDesk screen and location sharing" else "RDesk screen sharing")
                    .setContentText(if (locationSharing) "Your screen and live GPS location are shared with an approved device" else "Your screen is being shared with an approved device")
                    .setOngoing(true)
                    .setCategory(Notification.CATEGORY_SERVICE)
                    .build()
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(this)
                    .setSmallIcon(android.R.drawable.ic_menu_view)
                    .setContentTitle(if (locationSharing) "RDesk screen and location sharing" else "RDesk screen sharing")
                    .setContentText(if (locationSharing) "Your screen and live GPS location are shared with an approved device" else "Your screen is being shared with an approved device")
                    .setOngoing(true)
                    .build()
            }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val type = ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION or
                    (if (locationSharing) ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION else 0)
                startForeground(NOTIFICATION_ID, notification, type)
            } else startForeground(NOTIFICATION_ID, notification)
        } catch (error: Exception) {
            android.util.Log.e("RDesk", "Could not update sharing notification", error)
        }
    }

    override fun onDestroy() {
        locationSharing = false
        running = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
