package com.rdesk.rdesk_app

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.content.Intent
import android.graphics.Path
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo

class RdAccessibilityService : AccessibilityService() {
    companion object {
        @Volatile var instance: RdAccessibilityService? = null
        @Volatile var controlAllowed: Boolean = false
    }

    override fun onServiceConnected() { instance = this }
    override fun onUnbind(intent: Intent?): Boolean {
        instance = null
        controlAllowed = false
        return super.onUnbind(intent)
    }
    override fun onDestroy() {
        instance = null
        controlAllowed = false
        super.onDestroy()
    }
    override fun onAccessibilityEvent(event: AccessibilityEvent?) {}
    override fun onInterrupt() {}

    private fun screen(): Pair<Int, Int> {
        val wm = getSystemService(WINDOW_SERVICE) as WindowManager
        return if (Build.VERSION.SDK_INT >= 30) {
            val bounds = wm.currentWindowMetrics.bounds
            bounds.width() to bounds.height()
        } else {
            val metrics = android.util.DisplayMetrics()
            @Suppress("DEPRECATION")
            wm.defaultDisplay.getRealMetrics(metrics)
            metrics.widthPixels to metrics.heightPixels
        }
    }

    private fun dispatch(path: Path, ms: Long): Boolean {
        if (!controlAllowed) return false
        return try {
            val gesture = GestureDescription.Builder()
                .addStroke(GestureDescription.StrokeDescription(path, 0, ms.coerceIn(50, 3000)))
                .build()
            dispatchGesture(gesture, null, null)
        } catch (_: IllegalArgumentException) {
            false
        } catch (_: IllegalStateException) {
            false
        }
    }

    // Android requires a stroke with non-zero path length. A moveTo-only path
    // has zero length and can be rejected, so use a one-pixel segment for taps.
    private fun pointStroke(x: Float, y: Float, w: Int, h: Int): Path {
        val endX = if (x + 1f < w) x + 1f else (x - 1f).coerceAtLeast(0f)
        return Path().apply {
            moveTo(x, y)
            lineTo(endX, y)
        }
    }

    fun tap(nx: Float, ny: Float): Boolean {
        val (w, h) = screen()
        val x = (nx.coerceIn(0f, 1f) * (w - 1)).coerceAtLeast(0f)
        val y = (ny.coerceIn(0f, 1f) * (h - 1)).coerceAtLeast(0f)
        return dispatch(pointStroke(x, y, w, h), 80)
    }

    fun longPress(nx: Float, ny: Float): Boolean {
        val (w, h) = screen()
        val x = (nx.coerceIn(0f, 1f) * (w - 1)).coerceAtLeast(0f)
        val y = (ny.coerceIn(0f, 1f) * (h - 1)).coerceAtLeast(0f)
        return dispatch(pointStroke(x, y, w, h), 700)
    }

    fun swipe(x1: Float, y1: Float, x2: Float, y2: Float, ms: Long): Boolean {
        val (w, h) = screen()
        val sx = x1.coerceIn(0f, 1f) * (w - 1).coerceAtLeast(1)
        val sy = y1.coerceIn(0f, 1f) * (h - 1).coerceAtLeast(1)
        val ex = x2.coerceIn(0f, 1f) * (w - 1).coerceAtLeast(1)
        val ey = y2.coerceIn(0f, 1f) * (h - 1).coerceAtLeast(1)
        return dispatch(Path().apply {
            moveTo(sx, sy)
            lineTo(ex, ey)
        }, ms)
    }

    fun nav(action: String): Boolean {
        if (!controlAllowed) return false
        return performGlobalAction(when (action) {
            "back" -> GLOBAL_ACTION_BACK
            "home" -> GLOBAL_ACTION_HOME
            "recents" -> GLOBAL_ACTION_RECENTS
            else -> return false
        })
    }

    fun text(text: String): Boolean {
        if (!controlAllowed) return false
        val node = findFocus(AccessibilityNodeInfo.FOCUS_INPUT) ?: return false
        val current = if (node.isShowingHintText) "" else (node.text?.toString() ?: "")
        val args = Bundle().apply {
            putCharSequence(
                AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE,
                current + text
            )
        }
        return node.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)
    }
}
