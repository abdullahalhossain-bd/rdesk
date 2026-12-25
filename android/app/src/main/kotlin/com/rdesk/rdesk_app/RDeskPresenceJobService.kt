package com.rdesk.rdesk_app

import android.app.job.JobParameters
import android.app.job.JobService

/**
 * Periodic/network-triggered JobService that wakes only the lightweight
 * native process when Data/Wi-Fi is connected to refresh reachability.
 */
class RDeskPresenceJobService : JobService() {
    override fun onStartJob(params: JobParameters?): Boolean {
        RDeskPresenceManager.registerNetworkCallback(this)
        RDeskPresenceManager.sendPresencePingAsync(
            context = this,
            source = "job_scheduler",
            force = true
        ) {
            jobFinished(params, false)
        }
        return true
    }

    override fun onStopJob(params: JobParameters?): Boolean {
        return true
    }
}
