package dev.looopmax.onagents

import android.app.Service
import android.content.Intent
import android.os.Handler
import android.os.IBinder
import android.os.Looper

// A started and bound service. A crashed client loses its binding without
// immediately destroying the workspace. Android may still reclaim the process.
class HarnessService : Service() {
    private val main = Handler(Looper.getMainLooper())
    private val endpoint by lazy { HarnessEndpoint(applicationContext) }
    private var bound = false
    private val idle = Runnable { if (!bound) stopSelf() }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!bound) scheduleStop()
        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent): IBinder {
        connected()
        return endpoint
    }

    override fun onRebind(intent: Intent) = connected()

    private fun connected() {
        bound = true
        main.removeCallbacks(idle)
    }

    override fun onUnbind(intent: Intent): Boolean {
        bound = false
        scheduleStop()
        return true
    }

    private fun scheduleStop() {
        main.removeCallbacks(idle)
        main.postDelayed(idle, 60_000L)
    }

    override fun onDestroy() {
        main.removeCallbacks(idle)
        // Wait for any accepted transaction off the service main thread.
        // Native generation checks protect a newer endpoint on rapid restart.
        val previous = endpoint
        Thread({ previous.shutdown() }, "OnAgents-Shutdown").start()
        super.onDestroy()
    }
}
