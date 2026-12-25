package com.rdesk.rdesk_app

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Looper
import android.os.Bundle
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var locationSink: EventChannel.EventSink? = null
    private var locationListener: LocationListener? = null
    private var pendingTrustedPermissionResult: MethodChannel.Result? = null
    private var pendingTrustedCamera = false
    private var pendingTrustedLocation = false
    private var pendingTrustedAudio = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        RDeskPresenceManager.registerNetworkCallback(this)
        RDeskPresenceManager.scheduleJob(this)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "rdesk/location")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { locationSink = events }
                override fun onCancel(arguments: Any?) { locationSink = null }
            })
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rdesk/native").setMethodCallHandler { call, result ->
            val svc = RdAccessibilityService.instance
            fun f(k: String) = call.argument<Double>(k)!!.toFloat()
            when (call.method) {
                "accessibilityEnabled" -> result.success(svc != null)
                "openAccessibilitySettings" -> {
                    startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    result.success(null)
                }
                "startProjectionService" -> {
                    RDeskProjectionService.start(this) { error ->
                        if (error == null) result.success(null)
                        else result.error("projection_service_start_failed", error, null)
                    }
                }
                "stopProjectionService" -> {
                    RDeskProjectionService.stopScreenSharing(this)
                    result.success(null)
                }
                "requestTrustedPermissions" -> requestTrustedPermissions(call, result)
                "trustedPermissionsGranted" -> result.success(trustedPermissionsGranted(call))
                "startLocationSharing" -> startLocationSharing(result)
                "stopLocationSharing" -> {
                    stopLocationUpdates()
                    result.success(null)
                }
                "setMicrophoneSharing" -> {
                    RDeskProjectionService.setMicrophoneSharing(
                        this,
                        call.argument<Boolean>("enabled") == true
                    ) { error ->
                        if (error == null) result.success(null)
                        else result.error("microphone_service_failed", error, null)
                    }
                }
                "setCameraSharing" -> {
                    RDeskProjectionService.setCameraSharing(
                        this,
                        call.argument<Boolean>("enabled") == true
                    ) { error ->
                        if (error == null) result.success(null)
                        else result.error("camera_service_failed", error, null)
                    }
                }
                "setLocationPrepared" -> {
                    RDeskProjectionService.setLocationPrepared(
                        this,
                        call.argument<Boolean>("enabled") == true
                    ) { error ->
                        if (error == null) result.success(null)
                        else result.error("location_standby_failed", error, null)
                    }
                }
                "prepareTrustedLocation" -> {
                    val hasLocationPermission =
                        checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
                        checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
                    if (!hasLocationPermission) {
                        result.error("location_permission_missing", "Grant Location permission during unattended-access setup", null)
                    } else {
                        RDeskProjectionService.setLocationPrepared(this, true) { error ->
                            if (error == null) result.success(null)
                            else result.error("location_standby_failed", error, null)
                        }
                    }
                }
                "prepareTrustedAudio" -> {
                    if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
                        result.error("audio_permission_missing", "Grant Microphone permission during unattended-access setup", null)
                    } else {
                        RDeskProjectionService.setMicrophonePrepared(this, true) { error ->
                            if (error == null) result.success(null)
                            else result.error("microphone_standby_failed", error, null)
                        }
                    }
                }
                "setMicrophonePrepared" -> {
                    RDeskProjectionService.setMicrophonePrepared(
                        this,
                        call.argument<Boolean>("enabled") == true
                    ) { error ->
                        if (error == null) result.success(null)
                        else result.error("microphone_standby_failed", error, null)
                    }
                }
                "prepareTrustedCamera" -> {
                    if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
                        result.error("camera_permission_missing", "Grant Camera permission during unattended-access setup", null)
                    } else {
                        RDeskProjectionService.setCameraPrepared(this, true) { error ->
                            if (error == null) result.success(null)
                            else result.error("camera_standby_failed", error, null)
                        }
                    }
                }
                "setCameraPrepared" -> {
                    RDeskProjectionService.setCameraPrepared(
                        this,
                        call.argument<Boolean>("enabled") == true
                    ) { error ->
                        if (error == null) result.success(null)
                        else result.error("camera_standby_failed", error, null)
                    }
                }
                "setControlEnabled" -> {
                    RdAccessibilityService.controlAllowed = call.argument<Boolean>("v") == true
                    result.success(null)
                }
                "tap" -> result.success(svc?.tap(f("x"), f("y")) ?: false)
                "longPress" -> result.success(svc?.longPress(f("x"), f("y")) ?: false)
                "swipe" -> result.success(svc?.swipe(f("x1"), f("y1"), f("x2"), f("y2"), (call.argument<Int>("ms") ?: 300).toLong()) ?: false)
                "savePresenceConfig" -> {
                    val deviceId = call.argument<String>("deviceId") ?: ""
                    val baseUrl = call.argument<String>("baseUrl")
                    RDeskPresenceManager.saveConfig(this, deviceId, baseUrl)
                    result.success(null)
                }
                "clearPresenceConfig" -> {
                    RDeskPresenceManager.clearConfig(this)
                    result.success(null)
                }
                "getLastLocation" -> {
                    result.success(RDeskPresenceManager.getLastLocationMap(this))
                }
                "nav" -> result.success(svc?.nav(call.argument<String>("a") ?: "") ?: false)
                "text" -> result.success(svc?.text(call.argument<String>("s") ?: "") ?: false)
                else -> result.notImplemented()
            }
        }
    }

    private fun requestTrustedPermissions(call: io.flutter.plugin.common.MethodCall, result: MethodChannel.Result) {
        if (pendingTrustedPermissionResult != null) {
            result.error("permission_request_pending", "A permission request is already pending", null)
            return
        }
        val requested = mutableListOf<String>()
        if (call.argument<Boolean>("camera") == true &&
            checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            requested.add(Manifest.permission.CAMERA)
        }
        if (call.argument<Boolean>("audio") == true &&
            checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            requested.add(Manifest.permission.RECORD_AUDIO)
        }
        if (call.argument<Boolean>("location") == true) {
            if (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
                requested.add(Manifest.permission.ACCESS_FINE_LOCATION)
            }
            if (checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
                requested.add(Manifest.permission.ACCESS_COARSE_LOCATION)
            }
        }
        val needsForegroundNotification =
            call.argument<Boolean>("unattendedSetup") == true &&
                (call.argument<Boolean>("camera") == true ||
                    call.argument<Boolean>("location") == true ||
                    call.argument<Boolean>("audio") == true)
        if (Build.VERSION.SDK_INT >= 33 && needsForegroundNotification &&
            call.argument<Boolean>("requestNotificationPermission") == true &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            requested.add(Manifest.permission.POST_NOTIFICATIONS)
        }
        if (requested.isEmpty()) {
            result.success(true)
            return
        }
        pendingTrustedCamera = call.argument<Boolean>("camera") == true
        pendingTrustedLocation = call.argument<Boolean>("location") == true
        pendingTrustedAudio = call.argument<Boolean>("audio") == true
        pendingTrustedPermissionResult = result
        requestPermissions(requested.toTypedArray(), TRUSTED_PERMISSION_REQUEST)
    }

    private fun trustedPermissionsGranted(call: io.flutter.plugin.common.MethodCall): Boolean {
        val cameraOk = call.argument<Boolean>("camera") != true ||
            checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
        val audioOk = call.argument<Boolean>("audio") != true ||
            checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
        val locationOk = call.argument<Boolean>("location") != true ||
            checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
        return cameraOk && audioOk && locationOk
    }

    private fun startLocationSharing(result: MethodChannel.Result) {
        // Permission prompts are only shown during the explicit trusted-device setup.
        // A later OS revocation must never trigger another prompt from a session.
        if (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED &&
            checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            result.error("location_permission_missing", "Location permission was revoked. Re-enable it in Android Settings.", null)
            return
        }
        beginLocationUpdates(result)
    }

    private fun beginLocationUpdates(result: MethodChannel.Result) {
        try {
            val manager = getSystemService(LOCATION_SERVICE) as LocationManager
            val providers = listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
                .filter { manager.isProviderEnabled(it) }
            if (providers.isEmpty()) {
                result.error("location_unavailable", "Enable device location services and try again", null)
                return
            }
            stopLocationUpdates()
            val listener = object : LocationListener {
                override fun onLocationChanged(location: Location) {
                    RDeskPresenceManager.saveLastLocation(
                        this@MainActivity,
                        location.latitude,
                        location.longitude,
                        location.accuracy.toDouble(),
                        location.time
                    )
                    locationSink?.success(mapOf(
                        "k" to "location",
                        "lat" to location.latitude,
                        "lon" to location.longitude,
                        "accuracy" to location.accuracy.toDouble(),
                        "timestamp" to location.time
                    ))
                }

                @Deprecated("Deprecated in Android API")
                override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}

                override fun onProviderEnabled(provider: String) {}
                override fun onProviderDisabled(provider: String) {}
            }
            locationListener = listener
            // Emit the best cached fix immediately; fresh fixes follow through the same stream.
            val lastKnown = providers.mapNotNull { provider ->
                try { manager.getLastKnownLocation(provider) } catch (_: SecurityException) { null }
            }.maxByOrNull { it.time }
            if (lastKnown != null) {
                RDeskPresenceManager.saveLastLocation(
                    this,
                    lastKnown.latitude,
                    lastKnown.longitude,
                    lastKnown.accuracy.toDouble(),
                    lastKnown.time
                )
                locationSink?.success(mapOf(
                    "k" to "location",
                    "lat" to lastKnown.latitude,
                    "lon" to lastKnown.longitude,
                    "accuracy" to lastKnown.accuracy.toDouble(),
                    "timestamp" to lastKnown.time,
                    "lastKnown" to true
                ))
            }
            providers.forEach { provider ->
                manager.requestLocationUpdates(provider, 5000L, 5f, listener, Looper.getMainLooper())
            }
            RDeskProjectionService.setLocationSharing(this, true) { error ->
                if (error == null) {
                    result.success(null)
                } else {
                    stopLocationUpdates()
                    result.error("location_service_failed", error, null)
                }
            }
        } catch (error: SecurityException) {
            stopLocationUpdates()
            result.error("location_permission_denied", error.message, null)
        } catch (error: Exception) {
            stopLocationUpdates()
            result.error("location_start_failed", error.message ?: error.javaClass.simpleName, null)
        }
    }

    private fun stopLocationUpdates() {
        val listener = locationListener
        if (listener != null) {
            try {
                (getSystemService(LOCATION_SERVICE) as LocationManager).removeUpdates(listener)
            } catch (_: Exception) {}
        }
        locationListener = null
        RDeskProjectionService.setLocationSharing(this, false)
    }

    @Deprecated("Deprecated in Android API")
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == TRUSTED_PERMISSION_REQUEST) {
            val result = pendingTrustedPermissionResult ?: return
            pendingTrustedPermissionResult = null
            val cameraOk = !pendingTrustedCamera ||
                checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
            val audioOk = !pendingTrustedAudio ||
                checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
            pendingTrustedAudio = false
            val locationOk = !pendingTrustedLocation ||
                checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
                checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
            pendingTrustedCamera = false
            pendingTrustedLocation = false
            result.success(cameraOk && locationOk && audioOk)
            return
        }
    }

    override fun onDestroy() {
        stopLocationUpdates()
        super.onDestroy()
    }

    companion object { private const val TRUSTED_PERMISSION_REQUEST = 4203 }
}
