package com.rdesk.rdesk_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

class RDeskProjectionService : Service() {
    companion object {
        private const val CHANNEL_ID = "rdesk_screen_capture"
        private const val NOTIFICATION_ID = 4201
        private const val PREFS_NAME = "rdesk_foreground_service"
        private const val PREF_CAMERA_PREPARED = "trusted_camera_prepared"
        private const val PREF_LOCATION_PREPARED = "trusted_location_prepared"
        private const val PREF_MICROPHONE_PREPARED = "trusted_microphone_prepared"
        const val ACTION_STOP_STANDBY = "com.rdesk.rdesk_app.ACTION_STOP_STANDBY"
        private val mainHandler = android.os.Handler(android.os.Looper.getMainLooper())
        @Volatile private var pendingStart: ((String?) -> Unit)? = null
        @Volatile private var screenSharing = false
        @Volatile private var locationSharing = false
        @Volatile private var microphoneSharing = false
        @Volatile private var cameraSharing = false
        @Volatile private var cameraPrepared = false
        @Volatile private var locationPrepared = false
        @Volatile private var microphonePrepared = false
        @Volatile private var appContext: android.content.Context? = null
        @Volatile private var running: RDeskProjectionService? = null
        private val startTimeout = Runnable {
            val callback = pendingStart
            pendingStart = null
            screenSharing = false
            locationSharing = false
            microphoneSharing = false
            cameraSharing = false
            cameraPrepared = false
            locationPrepared = false
            microphonePrepared = false
            appContext?.getSharedPreferences(PREFS_NAME, android.content.Context.MODE_PRIVATE)
                ?.edit()?.putBoolean(PREF_CAMERA_PREPARED, false)
                ?.putBoolean(PREF_LOCATION_PREPARED, false)
                ?.putBoolean(PREF_MICROPHONE_PREPARED, false)?.apply()
            running?.stopSelf()
            callback?.invoke("Android did not start the RDesk foreground service in time")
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

        fun setLocationSharing(
            context: android.content.Context,
            enabled: Boolean,
            callback: (String?) -> Unit = {}
        ) {
            locationSharing = enabled
            if (enabled && running == null) {
                pendingStart = { error ->
                    if (error != null) locationSharing = false
                    callback(error)
                }
                mainHandler.removeCallbacks(startTimeout)
                mainHandler.postDelayed(startTimeout, 7000)
                val intent = Intent(context, RDeskProjectionService::class.java)
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        context.startForegroundService(intent)
                    } else {
                        context.startService(intent)
                    }
                } catch (error: Exception) {
                    locationSharing = false
                    mainHandler.removeCallbacks(startTimeout)
                    pendingStart = null
                    callback(error.message ?: error.javaClass.simpleName)
                }
            } else {
                mainHandler.post {
                    val service = running
                    val ok = if (service == null) !enabled else service.refreshNotification()
                    if (!ok) locationSharing = false
                    if (!screenSharing && !locationSharing &&
                        !microphoneSharing && !cameraSharing && !cameraPrepared && !locationPrepared && !microphonePrepared) {
                        service?.stopSelf()
                    }
                    callback(if (ok) null else "Android could not update the location foreground service")
                }
            }
        }

        fun setCameraPrepared(
            context: android.content.Context,
            enabled: Boolean,
            callback: (String?) -> Unit
        ) {
            appContext = context.applicationContext
            cameraPrepared = enabled
            context.getSharedPreferences(PREFS_NAME, android.content.Context.MODE_PRIVATE)
                .edit().putBoolean(PREF_CAMERA_PREPARED, enabled).apply()
            if (enabled && running == null) {
                pendingStart = { error ->
                    if (error != null) {
                        cameraPrepared = false
                        context.getSharedPreferences(PREFS_NAME, android.content.Context.MODE_PRIVATE)
                            .edit().putBoolean(PREF_CAMERA_PREPARED, false).apply()
                    }
                    callback(error)
                }
                mainHandler.removeCallbacks(startTimeout)
                mainHandler.postDelayed(startTimeout, 7000)
                try {
                    val intent = Intent(context, RDeskProjectionService::class.java)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent)
                    else context.startService(intent)
                } catch (error: Exception) {
                    cameraPrepared = false
                    context.getSharedPreferences(PREFS_NAME, android.content.Context.MODE_PRIVATE)
                        .edit().putBoolean(PREF_CAMERA_PREPARED, false).apply()
                    mainHandler.removeCallbacks(startTimeout)
                    pendingStart = null
                    callback(error.message ?: error.javaClass.simpleName)
                }
            } else {
                mainHandler.post {
                    val service = running
                    val ok = if (service == null) !enabled else service.refreshNotification()
                    if (!ok) {
                        cameraPrepared = false
                        context.getSharedPreferences(PREFS_NAME, android.content.Context.MODE_PRIVATE)
                            .edit().putBoolean(PREF_CAMERA_PREPARED, false).apply()
                    }
                    if (!screenSharing && !locationSharing && !microphoneSharing &&
                        !cameraSharing && !cameraPrepared && !locationPrepared && !microphonePrepared) service?.stopSelf()
                    callback(if (ok) null else "Android could not update the trusted camera standby notification")
                }
            }
        }

        fun setLocationPrepared(
            context: android.content.Context,
            enabled: Boolean,
            callback: (String?) -> Unit
        ) {
            appContext = context.applicationContext
            locationPrepared = enabled
            context.getSharedPreferences(PREFS_NAME, android.content.Context.MODE_PRIVATE)
                .edit().putBoolean(PREF_LOCATION_PREPARED, enabled).apply()
            if (enabled && running == null) {
                pendingStart = { error ->
                    if (error != null) {
                        locationPrepared = false
                        context.getSharedPreferences(PREFS_NAME, android.content.Context.MODE_PRIVATE)
                            .edit().putBoolean(PREF_LOCATION_PREPARED, false).apply()
                    }
                    callback(error)
                }
                mainHandler.removeCallbacks(startTimeout)
                mainHandler.postDelayed(startTimeout, 7000)
                try {
                    val intent = Intent(context, RDeskProjectionService::class.java)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent)
                    else context.startService(intent)
                } catch (error: Exception) {
                    locationPrepared = false
                    context.getSharedPreferences(PREFS_NAME, android.content.Context.MODE_PRIVATE)
                        .edit().putBoolean(PREF_LOCATION_PREPARED, false).apply()
                    mainHandler.removeCallbacks(startTimeout)
                    pendingStart = null
                    callback(error.message ?: error.javaClass.simpleName)
                }
            } else {
                mainHandler.post {
                    val service = running
                    val ok = if (service == null) !enabled else service.refreshNotification()
                    if (!ok) {
                        locationPrepared = false
                        context.getSharedPreferences(PREFS_NAME, android.content.Context.MODE_PRIVATE)
                            .edit().putBoolean(PREF_LOCATION_PREPARED, false).apply()
                    }
                    if (!screenSharing && !locationSharing && !microphoneSharing &&
                        !cameraSharing && !cameraPrepared && !locationPrepared && !microphonePrepared) service?.stopSelf()
                    callback(if (ok) null else "Android could not update the trusted location standby notification")
                }
            }
        }

        fun stopScreenSharing(context: android.content.Context) {
            screenSharing = false
            mainHandler.post {
                val service = running
                val ok = service?.refreshNotification() ?: true
                if (!ok) android.util.Log.e("RDesk", "Could not refresh foreground notification after screen capture")
                if (!locationSharing && !microphoneSharing && !cameraSharing && !cameraPrepared && !locationPrepared && !microphonePrepared) {
                    service?.stopSelf()
                }
            }
        }

        fun setCameraSharing(
            context: android.content.Context,
            enabled: Boolean,
            callback: (String?) -> Unit
        ) {
            cameraSharing = enabled
            if (enabled && running == null) {
                pendingStart = callback
                mainHandler.removeCallbacks(startTimeout)
                mainHandler.postDelayed(startTimeout, 7000)
                val intent = Intent(context, RDeskProjectionService::class.java)
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        context.startForegroundService(intent)
                    } else {
                        context.startService(intent)
                    }
                } catch (error: Exception) {
                    cameraSharing = false
                    mainHandler.removeCallbacks(startTimeout)
                    pendingStart = null
                    callback(error.message ?: error.javaClass.simpleName)
                }
            } else {
                mainHandler.post {
                    val service = running
                    val ok = if (service == null) !enabled else service.refreshNotification()
                    if (!ok) cameraSharing = false
                    if (!screenSharing && !locationSharing &&
                        !microphoneSharing && !cameraSharing && !cameraPrepared && !locationPrepared && !microphonePrepared) {
                        service?.stopSelf()
                    }
                    callback(if (ok) null else "Android could not update the camera foreground service")
                }
            }
        }

        fun setMicrophoneSharing(
            context: android.content.Context,
            enabled: Boolean,
            callback: (String?) -> Unit = {}
        ) {
            microphoneSharing = enabled
            if (enabled && running == null) {
                pendingStart = { error ->
                    if (error != null) microphoneSharing = false
                    callback(error)
                }
                mainHandler.removeCallbacks(startTimeout)
                mainHandler.postDelayed(startTimeout, 7000)
                val intent = Intent(context, RDeskProjectionService::class.java)
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        context.startForegroundService(intent)
                    } else {
                        context.startService(intent)
                    }
                } catch (error: Exception) {
                    microphoneSharing = false
                    mainHandler.removeCallbacks(startTimeout)
                    pendingStart = null
                    callback(error.message ?: error.javaClass.simpleName)
                }
            } else {
                mainHandler.post {
                    val service = running
                    val ok = if (service == null) !enabled else service.refreshNotification()
                    if (!ok) microphoneSharing = false
                    if (!screenSharing && !locationSharing &&
                        !microphoneSharing && !cameraSharing && !cameraPrepared && !locationPrepared && !microphonePrepared) {
                        service?.stopSelf()
                    }
                    callback(if (ok) null else "Android could not update the microphone foreground service")
                }
            }
        }
        fun setMicrophonePrepared(
            context: android.content.Context,
            enabled: Boolean,
            callback: (String?) -> Unit
        ) {
            appContext = context.applicationContext
            microphonePrepared = enabled
            context.getSharedPreferences(PREFS_NAME, android.content.Context.MODE_PRIVATE)
                .edit().putBoolean(PREF_MICROPHONE_PREPARED, enabled).apply()
            if (enabled && running == null) {
                pendingStart = { error ->
                    if (error != null) {
                        microphonePrepared = false
                        context.getSharedPreferences(PREFS_NAME, android.content.Context.MODE_PRIVATE)
                            .edit().putBoolean(PREF_MICROPHONE_PREPARED, false).apply()
                    }
                    callback(error)
                }
                mainHandler.removeCallbacks(startTimeout)
                mainHandler.postDelayed(startTimeout, 7000)
                try {
                    val intent = Intent(context, RDeskProjectionService::class.java)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent)
                    else context.startService(intent)
                } catch (error: Exception) {
                    microphonePrepared = false
                    context.getSharedPreferences(PREFS_NAME, android.content.Context.MODE_PRIVATE)
                        .edit().putBoolean(PREF_MICROPHONE_PREPARED, false).apply()
                    mainHandler.removeCallbacks(startTimeout)
                    pendingStart = null
                    callback(error.message ?: error.javaClass.simpleName)
                }
            } else {
                mainHandler.post {
                    val service = running
                    val ok = if (service == null) !enabled else service.refreshNotification()
                    if (!ok) {
                        microphonePrepared = false
                        context.getSharedPreferences(PREFS_NAME, android.content.Context.MODE_PRIVATE)
                            .edit().putBoolean(PREF_MICROPHONE_PREPARED, false).apply()
                    }
                    if (!screenSharing && !locationSharing && !microphoneSharing &&
                        !cameraSharing && !cameraPrepared && !locationPrepared && !microphonePrepared) {
                        service?.stopSelf()
                    }
                    callback(if (ok) null else "Android could not update trusted microphone standby")
                }
            }
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    private fun acquireLocks() {
        try {
            if (wakeLock == null) {
                val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "RDesk:StandbyWakeLock").apply {
                    setReferenceCounted(false)
                }
            }
            if (wakeLock?.isHeld == false) {
                wakeLock?.acquire()
            }
        } catch (e: Exception) {
            android.util.Log.w("RDesk", "WakeLock acquire failed", e)
        }
        try {
            if (wifiLock == null) {
                val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    WifiManager.WIFI_MODE_FULL_LOW_LATENCY
                } else {
                    @Suppress("DEPRECATION")
                    WifiManager.WIFI_MODE_FULL_HIGH_PERF
                }
                wifiLock = wm.createWifiLock(mode, "RDesk:StandbyWifiLock").apply {
                    setReferenceCounted(false)
                }
            }
            if (wifiLock?.isHeld == false) {
                wifiLock?.acquire()
            }
        } catch (e: Exception) {
            android.util.Log.w("RDesk", "WifiLock acquire failed", e)
        }
    }

    private fun releaseLocks() {
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: Exception) {}
        wakeLock = null
        try {
            if (wifiLock?.isHeld == true) wifiLock?.release()
        } catch (_: Exception) {}
        wifiLock = null
    }

    override fun onCreate() {
        super.onCreate()
        cameraPrepared = getSharedPreferences(PREFS_NAME, android.content.Context.MODE_PRIVATE)
            .getBoolean(PREF_CAMERA_PREPARED, false)
        locationPrepared = getSharedPreferences(PREFS_NAME, android.content.Context.MODE_PRIVATE)
            .getBoolean(PREF_LOCATION_PREPARED, false)
        microphonePrepared = getSharedPreferences(PREFS_NAME, android.content.Context.MODE_PRIVATE)
            .getBoolean(PREF_MICROPHONE_PREPARED, false)
        running = this
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID, "RDesk active sharing", NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Shown while RDesk shares screen, camera, location or microphone audio"
                setShowBadge(false)
            }
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        appContext = applicationContext
        if (intent?.action == ACTION_STOP_STANDBY) {
            screenSharing = false
            locationSharing = false
            microphoneSharing = false
            cameraSharing = false
            cameraPrepared = false
            locationPrepared = false
            microphonePrepared = false
            getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putBoolean(PREF_CAMERA_PREPARED, false)
                .putBoolean(PREF_LOCATION_PREPARED, false)
                .putBoolean(PREF_MICROPHONE_PREPARED, false)
                .apply()
            releaseLocks()
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf(startId)
            return START_NOT_STICKY
        }
        cameraPrepared = cameraPrepared || getSharedPreferences(PREFS_NAME, android.content.Context.MODE_PRIVATE).getBoolean(PREF_CAMERA_PREPARED, false)
        locationPrepared = locationPrepared || getSharedPreferences(PREFS_NAME, android.content.Context.MODE_PRIVATE).getBoolean(PREF_LOCATION_PREPARED, false)
        microphonePrepared = microphonePrepared || getSharedPreferences(PREFS_NAME, android.content.Context.MODE_PRIVATE).getBoolean(PREF_MICROPHONE_PREPARED, false)
        if (pendingStart == null && !screenSharing && !locationSharing && !microphoneSharing && !cameraSharing && !cameraPrepared && !locationPrepared && !microphonePrepared) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        val notificationStarted = refreshNotification()
        mainHandler.removeCallbacks(startTimeout)
        val callback = pendingStart
        pendingStart = null
        if (!notificationStarted) {
            screenSharing = false
            locationSharing = false
            microphoneSharing = false
            cameraSharing = false
            cameraPrepared = false
            locationPrepared = false
            microphonePrepared = false
            getSharedPreferences(PREFS_NAME, android.content.Context.MODE_PRIVATE)
                .edit().putBoolean(PREF_CAMERA_PREPARED, false)
                .putBoolean(PREF_LOCATION_PREPARED, false)
                .putBoolean(PREF_MICROPHONE_PREPARED, false).apply()
            callback?.invoke("Android could not start the RDesk foreground notification")
            stopSelf(startId)
            return START_NOT_STICKY
        }
        if (cameraPrepared || locationPrepared || microphonePrepared || screenSharing || cameraSharing || locationSharing || microphoneSharing) {
            acquireLocks()
        }
        callback?.invoke(null)
        return if (cameraPrepared || locationPrepared || microphonePrepared) START_STICKY else START_NOT_STICKY
    }

    private fun refreshNotification(): Boolean {
        val active = buildList {
            if (screenSharing) add("screen")
            if (cameraSharing) add("camera")
            if (locationSharing) add("live location")
            if (microphoneSharing) add("microphone")
        }
        val activeDetail = when {
            active.isEmpty() -> "RDesk session is active"
            active.size == 1 -> "RDesk is sharing your " + active.first()
            else -> "RDesk is sharing your " + active.dropLast(1).joinToString() + " and " + active.last()
        }
        val preparedSources = buildList {
            if (cameraPrepared) add("camera")
            if (locationPrepared) add("location")
            if (microphonePrepared) add("voice")
        }
        val detail = if (preparedSources.isNotEmpty()) {
            if (active.isEmpty()) {
                "${preparedSources.joinToString().replaceFirstChar { it.uppercase() }} standby ready for trusted sessions"
            } else "$activeDetail · Trusted standby ready"
        } else activeDetail
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPending = PendingIntent.getActivity(this, 0, openIntent, piFlags)
        val stopIntent = Intent(this, RDeskProjectionService::class.java).apply {
            action = ACTION_STOP_STANDBY
        }
        val stopPending = PendingIntent.getService(this, 1, stopIntent, piFlags)
        val notification: Notification =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(this, CHANNEL_ID)
                    .setSmallIcon(android.R.drawable.ic_menu_view)
                    .setContentTitle("RDesk standby & sharing")
                    .setContentText(detail)
                    .setOngoing(true)
                    .setContentIntent(openPending)
                    .addAction(
                        Notification.Action.Builder(
                            null,
                            "Stop",
                            stopPending
                        ).build()
                    )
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
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && (locationSharing || locationPrepared)) {
                type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && (microphoneSharing || microphonePrepared)) {
                type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && (cameraSharing || cameraPrepared)) {
                type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && type != 0) {
                startForeground(NOTIFICATION_ID, notification, type)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            return true
        } catch (error: Exception) {
            android.util.Log.e("RDesk", "Could not update sharing notification", error)
            return false
        }
    }

    override fun onDestroy() {
        releaseLocks()
        screenSharing = false
        locationSharing = false
        microphoneSharing = false
        cameraSharing = false
        cameraPrepared = false
        locationPrepared = false
        microphonePrepared = false
        running = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
