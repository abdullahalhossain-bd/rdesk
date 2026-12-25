package com.rdesk.rdesk_app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Re-arms the native NetworkCallback and persisted JobScheduler presence
 * job after device reboot or app update.
 */
class RDeskBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        if (action == Intent.ACTION_BOOT_COMPLETED ||
            action == Intent.ACTION_MY_PACKAGE_REPLACED
        ) {
            RDeskPresenceManager.registerNetworkCallback(context)
            RDeskPresenceManager.scheduleJob(context)
            RDeskPresenceManager.sendPresencePingAsync(context, action, force = true)
        }
    }
}
