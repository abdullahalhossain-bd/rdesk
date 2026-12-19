package com.rdesk.rdesk_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.Looper
import io.flutter.plugin.common.EventChannel

class RDeskProjectionService : Service() {
    companion object {
        private const val CHANNEL_ID = "rdesk_screen_capture"
        private const val NOTIFICATION_ID = 4201
        private val mainHandler = android.os.Handler(android.os.Looper.getMainLooper())
        @Volatile private var pendingStart: ((String?) -> Unit)? = null
        @Volatile private var pendingLocationStart: ((String?) -> Unit)? = null
        @Volatile private var locationSink: EventChannel.EventSink? = null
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

        private val locationStartTimeout = Runnable {
            val callback = pendingLocationStart
            pendingLocationStart = null
            locationSharing = false
            running?.refreshNotificationSafely()
            if (!screenSharing && !microphoneSharing) running?.stopSelf()
            callback?.invoke("Android did not start the location foreground service in time")
        }

        fun setLocationSink(sink: EventChannel.EventSink?) {
            locationSink = sink
            if (sink != null && locationSharing) running?.emitLastKnownLocation()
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
            callback: ((String?) -> Unit)? = null
        ) {
            if (!enabled) {
                locationSharing = false
                mainHandler.removeCallbacks(locationStartTimeout)
                val service = running
                if (service == null) {
                    callback?.invoke(null)
                } else {
                    mainHandler.post {
                        service.stopLocationUpdates()
                        service.refreshNotificationSafely()
                        if (!screenSharing && !microphoneSharing) service.stopSelf()
                        callback?.invoke(null)
                    }
                }
                return
            }

            locationSharing = true
            val service = running
            if (service != null) {
                mainHandler.post {
                    try {
                        service.refreshNotification()
                        val error = service.startLocationUpdates()
                        if (error != null) {
                            locationSharing = false
                            service.refreshNotificationSafely()
                        }
                        callback?.invoke(error)
                    } catch (error: Exception) {
                        locationSharing = false
                        service.refreshNotificationSafely()
                        callback?.invoke(error.message ?: error.javaClass.simpleName)
                    }
                }
                return
            }

            pendingLocationStart = callback
            mainHandler.removeCallbacks(locationStartTimeout)
            mainHandler.postDelayed(locationStartTimeout, 7000)
            try {
                val intent = Intent(context, RDeskProjectionService::class.java)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent)
                else context.startService(intent)
            } catch (error: Exception) {
                locationSharing = false
                mainHandler.removeCallbacks(locationStartTimeout)
                pendingLocationStart = null
                callback?.invoke(error.message ?: error.javaClass.simpleName)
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
                    running?.refreshNotificationSafely()
                    if (!screenSharing && !locationSharing && !microphoneSharing) running?.stopSelf()
                }
            }
        }
    }

    private var locationListener: LocationListener? = null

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
        if (!screenSharing && !locationSharing && !microphoneSharing) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        try {
            refreshNotification()
        } catch (error: Exception) {
            val detail = error.message ?: error.javaClass.simpleName
            val screenCallback = pendingStart
            pendingStart = null
            mainHandler.removeCallbacks(startTimeout)
            val locationCallback = pendingLocationStart
            pendingLocationStart = null
            mainHandler.removeCallbacks(locationStartTimeout)
            screenSharing = false
            locationSharing = false
            microphoneSharing = false
            screenCallback?.invoke(detail)
            locationCallback?.invoke(detail)
            stopSelf(startId)
            return START_NOT_STICKY
        }

        mainHandler.removeCallbacks(startTimeout)
        pendingStart?.let {
            pendingStart = null
            it.invoke(null)
        }

        mainHandler.removeCallbacks(locationStartTimeout)
        val locationCallback = pendingLocationStart
        pendingLocationStart = null
        if (locationSharing) {
            val error = startLocationUpdates()
            if (error != null) {
                locationSharing = false
                refreshNotificationSafely()
            }
            locationCallback?.invoke(error)
        } else {
            locationCallback?.invoke("Location sharing was cancelled before the service started")
        }
        return START_NOT_STICKY
    }

    private fun startLocationUpdates(): String? {
        if (locationListener != null) return null
        return try {
            val manager = getSystemService(LOCATION_SERVICE) as LocationManager
            val providers = listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
                .filter { manager.isProviderEnabled(it) }
            if (providers.isEmpty()) return "Enable device location services and try again"

            val listener = object : LocationListener {
                override fun onLocationChanged(location: Location) {
                    locationSink?.success(locationPayload(location, false))
                }

                @Deprecated("Deprecated in Android API")
                override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}

                override fun onProviderEnabled(provider: String) {}
                override fun onProviderDisabled(provider: String) {}
            }

            var registered = false
            for (provider in providers) {
                try {
                    manager.requestLocationUpdates(provider, 5000L, 5f, listener, Looper.getMainLooper())
                    registered = true
                } catch (error: SecurityException) {
                    android.util.Log.w("RDesk", "Location provider " + provider + " unavailable", error)
                }
            }
            if (!registered) return "Android could not register a location provider"
            locationListener = listener
            emitLastKnownLocation()
            null
        } catch (error: SecurityException) {
            "Location permission is unavailable: " + (error.message ?: "permission denied")
        } catch (error: Exception) {
            error.message ?: error.javaClass.simpleName
        }
    }

    private fun locationPayload(location: Location, lastKnown: Boolean): Map<String, Any> = mapOf(
        "k" to "location",
        "lat" to location.latitude,
        "lon" to location.longitude,
        "accuracy" to location.accuracy.toDouble(),
        "timestamp" to location.time,
        "lastKnown" to lastKnown
    )

    private fun emitLastKnownLocation() {
        val manager = getSystemService(LOCATION_SERVICE) as? LocationManager ?: return
        val location = try {
            listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
                .filter { manager.isProviderEnabled(it) }
                .mapNotNull { provider ->
                    try { manager.getLastKnownLocation(provider) } catch (_: SecurityException) { null }
                }
                .maxByOrNull { it.time }
        } catch (_: Exception) {
            null
        }
        if (location != null) locationSink?.success(locationPayload(location, true))
    }

    private fun stopLocationUpdates() {
        val listener = locationListener ?: return
        try {
            (getSystemService(LOCATION_SERVICE) as LocationManager).removeUpdates(listener)
        } catch (_: Exception) {}
        locationListener = null
    }

    private fun refreshNotificationSafely() {
        try {
            if (screenSharing || locationSharing || microphoneSharing) refreshNotification()
        } catch (error: Exception) {
            android.util.Log.e("RDesk", "Could not update sharing notification", error)
        }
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
    }

    override fun onDestroy() {
        stopLocationUpdates()
        screenSharing = false
        locationSharing = false
        microphoneSharing = false
        running = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
