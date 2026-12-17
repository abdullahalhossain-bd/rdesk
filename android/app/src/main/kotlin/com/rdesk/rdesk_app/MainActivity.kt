package com.rdesk.rdesk_app

import android.content.Intent
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
                    val intent = Intent(this, RDeskProjectionService::class.java)
                    if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
                        startForegroundService(intent)
                    } else {
                        startService(intent)
                    }
                    result.success(null)
                }
                "stopProjectionService" -> {
                    stopService(Intent(this, RDeskProjectionService::class.java))
                    result.success(null)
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
}
