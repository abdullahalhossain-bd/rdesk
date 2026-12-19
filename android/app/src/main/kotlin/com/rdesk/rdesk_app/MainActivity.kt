package com.rdesk.rdesk_app

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingTrustedPermissionResult: MethodChannel.Result? = null
    private var pendingTrustedCamera = false
    private var pendingTrustedLocation = false
    private var pendingTrustedAudio = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "rdesk/location")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { RDeskProjectionService.setLocationSink(events) }
                override fun onCancel(arguments: Any?) { RDeskProjectionService.setLocationSink(null) }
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
                    RDeskProjectionService.setLocationSharing(this, false)
                    stopService(Intent(this, RDeskProjectionService::class.java))
                    result.success(null)
                }
                "requestTrustedPermissions" -> requestTrustedPermissions(call, result)
                "trustedPermissionsGranted" -> result.success(trustedPermissionsGranted(call))
                "startLocationSharing" -> startLocationSharing(result)
                "stopLocationSharing" -> {
                    RDeskProjectionService.setLocationSharing(this, false) { error ->
                        if (error == null) result.success(null)
                        else result.error("location_stop_failed", error, null)
                    }
                }
                "setMicrophoneSharing" -> {
                    try {
                        RDeskProjectionService.setMicrophoneSharing(this, call.argument<Boolean>("enabled") == true)
                        result.success(null)
                    } catch (error: Exception) {
                        result.error("microphone_service_failed", error.message, null)
                    }
                }
                "setControlEnabled" -> {
                    RdAccessibilityService.controlAllowed = call.argument<Boolean>("v") == true
                    result.success(null)
                }
                "tap" -> result.success(svc?.tap(f("x"), f("y")) ?: false)
                "longPress" -> result.success(svc?.longPress(f("x"), f("y")) ?: false)
                "swipe" -> result.success(svc?.swipe(f("x1"), f("y1"), f("x2"), f("y2"), (call.argument<Int>("ms") ?: 300).toLong()) ?: false)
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
        RDeskProjectionService.setLocationSharing(this, true) { error ->
            if (error == null) result.success(null)
            else result.error("location_start_failed", error, null)
        }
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
        // Location tracking belongs to the foreground service, not the Activity lifecycle.
        super.onDestroy()
    }

    companion object { private const val TRUSTED_PERMISSION_REQUEST = 4203 }
}
