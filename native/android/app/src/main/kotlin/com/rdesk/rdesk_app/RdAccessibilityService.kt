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

/**
 * Executes touch gestures requested by an approved remote viewer.
 * - Enabled by the user manually in Android Settings; the app never turns it on.
 * - Ignores every command unless Dart set [controlAllowed] (only during an approved 'control' session).
 * - Does not read or store screen content; it only looks up the focused input field for text entry.
 */
class RdAccessibilityService : AccessibilityService() {
    companion object {
        @Volatile var instance: RdAccessibilityService? = null
        @Volatile var controlAllowed: Boolean = false
    }

    override fun onServiceConnected() { instance = this }
    override fun onUnbind(intent: Intent?): Boolean { instance = null; controlAllowed = false; return super.onUnbind(intent) }
    override fun onDestroy() { instance = null; controlAllowed = false; super.onDestroy() }
    override fun onAccessibilityEvent(event: AccessibilityEvent?) {}
    override fun onInterrupt() {}

    private fun screen(): Pair<Int, Int> {
        val wm = getSystemService(WINDOW_SERVICE) as WindowManager
        return if (Build.VERSION.SDK_INT >= 30) {
            val b = wm.currentWindowMetrics.bounds; b.width() to b.height()
        } else {
            val m = android.util.DisplayMetrics()
            @Suppress("DEPRECATION") wm.defaultDisplay.getRealMetrics(m); m.widthPixels to m.heightPixels
        }
    }

    private fun dispatch(path: Path, ms: Long): Boolean {
        if (!controlAllowed) return false
        val g = GestureDescription.Builder().addStroke(GestureDescription.StrokeDescription(path, 0, ms)).build()
        return dispatchGesture(g, null, null)
    }

    fun tap(nx: Float, ny: Float): Boolean {
        val (w, h) = screen()
        return dispatch(Path().apply { moveTo(nx * w, ny * h) }, 50)
    }

    fun longPress(nx: Float, ny: Float): Boolean {
        val (w, h) = screen()
        return dispatch(Path().apply { moveTo(nx * w, ny * h) }, 700)
    }

    fun swipe(x1: Float, y1: Float, x2: Float, y2: Float, ms: Long): Boolean {
        val (w, h) = screen()
        return dispatch(Path().apply { moveTo(x1 * w, y1 * h); lineTo(x2 * w, y2 * h) }, ms)
    }

    fun nav(a: String): Boolean {
        if (!controlAllowed) return false
        return performGlobalAction(when (a) {
            "back" -> GLOBAL_ACTION_BACK
            "home" -> GLOBAL_ACTION_HOME
            "recents" -> GLOBAL_ACTION_RECENTS
            else -> return false
        })
    }

    /** Appends text to the focused input field (not possible in secure/password-protected fields on some apps). */
    fun text(s: String): Boolean {
        if (!controlAllowed) return false
        val node = findFocus(AccessibilityNodeInfo.FOCUS_INPUT) ?: return false
        val cur = if (node.isShowingHintText) "" else (node.text?.toString() ?: "")
        val args = Bundle().apply {
            putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, cur + s)
        }
        return node.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)
    }
}
