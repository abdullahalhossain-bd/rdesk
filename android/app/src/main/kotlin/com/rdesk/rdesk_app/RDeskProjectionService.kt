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
        @Volatile private var screenSharing = false
        @Volatile private var locationSharing = false
        @Volatile private var microphoneSharing = false
        @Volatile private var running: RDeskProjectionService? = null
        private val startTimeout = Runnable {
            val callback = pendingStart
            pendingStart = null
            screenSharing = false
            if (!locationSharing && !microphoneSharing) running?.stopSelf()
            callback?.invoke("Android did not start the screen-sharing foreground service in time")
        }

        fun start(context: android.content.Context, callback: (String?) -> Unit) {
            pendingStart = callback
            screenSharing = true
            mainHandler.removeCallbacks(startTimeout)
            mainHandler.postDelayed(startTimeout, 7000)
            try {
                val intent = Intent(context, RDeskProjectionService::class.java)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent)
                else context.startService(intent)
            } catch (error: Exception) {
                screenSharing = false
                mainHandler.removeCallbacks(startTimeout)
                pendingStart = null
                callback(error.message ?: error.javaClass.simpleName)
            }
        }

        fun setLocationSharing(context: android.content.Context, enabled: Boolean) {
            locationSharing = enabled
            if (enabled && running == null) {
                val intent = Intent(context, RDeskProjectionService::class.java)
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent)
                    else context.startService(intent)
                } catch (error: Exception) {
                    locationSharing = false
                    throw error
                }
            } else {
                mainHandler.post {
                    running?.refreshNotification()
                    if (!screenSharing && !locationSharing && !microphoneSharing) running?.stopSelf()
                }
            }
        }

        fun setMicrophoneSharing(context: android.content.Context, enabled: Boolean) {
            microphoneSharing = enabled
            if (enabled && running == null) {
                val intent = Intent(context, RDeskProjectionService::class.java)
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent)
                    else context.startService(intent)
                } catch (error: Exception) {
                    microphoneSharing = false
                    throw error
                }
            } else {
                mainHandler.post {
                    running?.refreshNotification()
                    if (!screenSharing && !locationSharing && !microphoneSharing) running?.stopSelf()
                }
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        running = this
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID, "RDesk active sharing", NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Shown while RDesk shares screen, location or microphone audio"
                setShowBadge(false)
            }
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (pendingStart == null && !screenSharing && !locationSharing && !microphoneSharing) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        refreshNotification()
        mainHandler.removeCallbacks(startTimeout)
        val callback = pendingStart
        pendingStart = null
        callback?.invoke(null)
        return START_NOT_STICKY
    }

    private fun refreshNotification() {
        val active = buildList {
            if (screenSharing) add("screen")
            if (locationSharing) add("live location")
            if (microphoneSharing) add("microphone")
        }
        val detail = when {
            active.isEmpty() -> "RDesk session is active"
            active.size == 1 -> "RDesk is sharing your " + active.first()
            else -> "RDesk is sharing your " + active.dropLast(1).joinToString() + " and " + active.last()
        }
        val notification: Notification =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(this, CHANNEL_ID)
                    .setSmallIcon(android.R.drawable.ic_menu_view)
                    .setContentTitle("RDesk active session")
                    .setContentText(detail)
                    .setOngoing(true)
                    .setCategory(Notification.CATEGORY_SERVICE)
                    .build()
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(this)
                    .setSmallIcon(android.R.drawable.ic_menu_view)
                    .setContentTitle("RDesk active session")
                    .setContentText(detail)
                    .setOngoing(true)
                    .build()
            }
        try {
            var type = 0
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && screenSharing) {
                type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && locationSharing) {
                type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && microphoneSharing) {
                type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && type != 0) {
                startForeground(NOTIFICATION_ID, notification, type)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (error: Exception) {
            android.util.Log.e("RDesk", "Could not update sharing notification", error)
        }
    }

    override fun onDestroy() {
        screenSharing = false
        locationSharing = false
        microphoneSharing = false
        running = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
