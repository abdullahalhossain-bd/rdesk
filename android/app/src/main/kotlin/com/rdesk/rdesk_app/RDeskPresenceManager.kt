package com.rdesk.rdesk_app

import android.app.job.JobInfo
import android.app.job.JobScheduler
import android.content.ComponentName
import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.util.Log
import org.json.JSONObject
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicLong

/**
 * Lightweight native presence keeper inspired by WhatsApp/Telegram's
 * non-UI wake-up model. Sends an HTTP heartbeat whenever Data/Wi-Fi
 * turns ON or a scheduled network job fires — without starting Flutter.
 */
object RDeskPresenceManager {
    private const val TAG = "RDeskPresence"
    private const val PREFS = "rdesk_presence_prefs"
    private const val KEY_DEVICE_ID = "device_id"
    private const val KEY_BASE_URL = "base_url"
    private const val KEY_LAST_LAT = "last_lat"
    private const val KEY_LAST_LON = "last_lon"
    private const val KEY_LAST_ACC = "last_acc"
    private const val KEY_LAST_TS = "last_ts"
    private const val JOB_ID = 4701
    private const val DEFAULT_BASE_URL = "https://rdesk-signaling.mda403159.workers.dev"
    private const val MIN_PING_GAP_MS = 10_000L

    private val executor = Executors.newSingleThreadExecutor()
    private val lastPingMs = AtomicLong(0L)
    @Volatile
    private var networkCallbackRegistered = false

    fun saveConfig(context: Context, deviceId: String, baseUrl: String?) {
        val cleanId = deviceId.replace(Regex("[^0-9]"), "")
        if (cleanId.length != 9) return
        val cleanUrl = (baseUrl?.trim()?.trimEnd('/')?.takeIf { it.startsWith("https://") })
            ?: DEFAULT_BASE_URL
        context.applicationContext
            .getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_DEVICE_ID, cleanId)
            .putString(KEY_BASE_URL, cleanUrl)
            .apply()
        registerNetworkCallback(context)
        scheduleJob(context)
        sendPresencePingAsync(context, "config_saved", force = true)
    }

    fun clearConfig(context: Context) {
        context.applicationContext
            .getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .clear()
            .apply()
        try {
            val scheduler = context.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler
            scheduler.cancel(JOB_ID)
        } catch (_: Throwable) {}
    }

    fun saveLastLocation(
        context: Context,
        lat: Double,
        lon: Double,
        accuracy: Double,
        timestamp: Long
    ) {
        if (!lat.isFinite() || !lon.isFinite()) return
        context.applicationContext
            .getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_LAST_LAT, lat.toString())
            .putString(KEY_LAST_LON, lon.toString())
            .putString(KEY_LAST_ACC, accuracy.toString())
            .putLong(KEY_LAST_TS, timestamp)
            .apply()
    }

    fun getLastLocationMap(context: Context): Map<String, Any>? {
        val prefs = context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val lat = prefs.getString(KEY_LAST_LAT, null)?.toDoubleOrNull()
        val lon = prefs.getString(KEY_LAST_LON, null)?.toDoubleOrNull()
        val acc = prefs.getString(KEY_LAST_ACC, null)?.toDoubleOrNull() ?: 0.0
        val ts = prefs.getLong(KEY_LAST_TS, 0L)
        if (lat != null && lon != null && ts > 0L) {
            return mapOf("lat" to lat, "lon" to lon, "accuracy" to acc, "timestamp" to ts)
        }
        return readSystemLastKnownLocation(context)
    }

    private fun readSystemLastKnownLocation(context: Context): Map<String, Any>? {
        val appCtx = context.applicationContext
        val hasFine = appCtx.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        val hasCoarse = appCtx.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
        if (!hasFine && !hasCoarse) return null
        return try {
            val lm = appCtx.getSystemService(Context.LOCATION_SERVICE) as LocationManager
            val best = listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
                .mapNotNull { provider ->
                    try { lm.getLastKnownLocation(provider) } catch (_: Throwable) { null }
                }
                .maxByOrNull { it.time }
            if (best != null) {
                saveLastLocation(appCtx, best.latitude, best.longitude, best.accuracy.toDouble(), best.time)
                mapOf(
                    "lat" to best.latitude,
                    "lon" to best.longitude,
                    "accuracy" to best.accuracy.toDouble(),
                    "timestamp" to best.time
                )
            } else null
        } catch (_: Throwable) {
            null
        }
    }

    fun getLastLocationJson(context: Context): JSONObject? {
        val map = getLastLocationMap(context) ?: return null
        return JSONObject()
            .put("lat", map["lat"])
            .put("lon", map["lon"])
            .put("accuracy", map["accuracy"])
            .put("timestamp", map["timestamp"])
    }

    fun getDeviceId(context: Context): String? {
        val id = context.applicationContext
            .getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY_DEVICE_ID, null)
            ?.trim()
        return id?.takeIf { it.length == 9 }
    }

    fun getBaseUrl(context: Context): String {
        val url = context.applicationContext
            .getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY_BASE_URL, null)
            ?.trim()
            ?.trimEnd('/')
        return url?.takeIf { it.startsWith("https://") } ?: DEFAULT_BASE_URL
    }

    fun registerNetworkCallback(context: Context) {
        if (networkCallbackRegistered) return
        val appCtx = context.applicationContext
        try {
            val cm = appCtx.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            val request = NetworkRequest.Builder()
                .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                .build()
            cm.registerNetworkCallback(request, object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    sendPresencePingAsync(appCtx, "network_available")
                }

                override fun onCapabilitiesChanged(
                    network: Network,
                    networkCapabilities: NetworkCapabilities
                ) {
                    if (networkCapabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)) {
                        sendPresencePingAsync(appCtx, "network_validated")
                    }
                }
            })
            networkCallbackRegistered = true
        } catch (t: Throwable) {
            Log.w(TAG, "registerNetworkCallback failed: ${t.message}")
        }
    }

    fun scheduleJob(context: Context) {
        val appCtx = context.applicationContext
        if (getDeviceId(appCtx) == null) return
        try {
            val scheduler = appCtx.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler
            val component = ComponentName(appCtx, RDeskPresenceJobService::class.java)
            val job = JobInfo.Builder(JOB_ID, component)
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setPersisted(true)
                .setPeriodic(15 * 60_000L)
                .build()
            scheduler.schedule(job)
        } catch (t: Throwable) {
            Log.w(TAG, "scheduleJob failed: ${t.message}")
        }
    }

    fun sendPresencePingAsync(
        context: Context,
        source: String,
        force: Boolean = false,
        onComplete: (() -> Unit)? = null
    ) {
        val appCtx = context.applicationContext
        val deviceId = getDeviceId(appCtx)
        if (deviceId == null) {
            onComplete?.invoke()
            return
        }
        val now = System.currentTimeMillis()
        val prev = lastPingMs.get()
        if (!force && now - prev < MIN_PING_GAP_MS) {
            onComplete?.invoke()
            return
        }
        lastPingMs.set(now)

        val baseUrl = getBaseUrl(appCtx)
        executor.execute {
            var conn: HttpURLConnection? = null
            try {
                val url = URL("$baseUrl/presence/ping")
                conn = (url.openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"
                    connectTimeout = 5000
                    readTimeout = 5000
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json; charset=utf-8")
                }
                val payloadObj = JSONObject()
                    .put("deviceId", deviceId)
                    .put("state", "reachable")
                    .put("source", source)
                    .put("ts", System.currentTimeMillis())
                val lastLoc = getLastLocationJson(appCtx)
                if (lastLoc != null) {
                    payloadObj.put("lastLocation", lastLoc)
                }
                val payload = payloadObj.toString()
                OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { writer ->
                    writer.write(payload)
                    writer.flush()
                }
                val code = conn.responseCode
                Log.d(TAG, "presence ping ($source) -> HTTP $code")
            } catch (t: Throwable) {
                Log.w(TAG, "presence ping failed ($source): ${t.message}")
            } finally {
                try { conn?.disconnect() } catch (_: Throwable) {}
                onComplete?.invoke()
            }
        }
    }
}
