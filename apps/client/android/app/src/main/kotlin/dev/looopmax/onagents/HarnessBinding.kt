package dev.looopmax.onagents

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.IBinder
import android.util.Log
import java.util.concurrent.CompletableFuture

// All binding state is main-thread confined. Capture the pending Binder at
// submission, so a queued write cannot migrate to a replacement service.
internal class HarnessBinding(private val app: Context) : ServiceConnection, HarnessConnection {
    private val intent = Intent(app, HarnessService::class.java)
    private var next = CompletableFuture<IHarness>()
    private var closed = false
    private var bound = false

    init { bind() }

    private fun bind() {
        bound = try {
            app.bindService(intent, this, Context.BIND_AUTO_CREATE)
        } catch (_: RuntimeException) {
            false
        }
        if (!bound) next.completeExceptionally(IllegalStateException("Cannot bind Harness"))
    }

    override fun onServiceConnected(name: ComponentName, binder: IBinder) {
        if (closed) return
        val remote = IHarness.Stub.asInterface(binder)
        // Fail closed on manifest regressions. Never run JNI on a local stub.
        if (remote is IHarness.Stub) {
            next.completeExceptionally(IllegalStateException("Harness must be a separate process"))
            return
        }
        try {
            // A binding alone would be destroyed by client death. Start only
            // while the application is visible, never from a background timer.
            app.startService(intent)
        } catch (_: IllegalStateException) {
            Log.w("OnAgents", "Android restricted the Harness to its foreground binding")
        }
        next.complete(remote)
    }

    override fun onServiceDisconnected(name: ComponentName) {
        // Android retains the binding on process death and reconnects it.
        // A request already dispatched to the old process is never replayed.
        if (!closed) retire()
    }

    private fun retire() {
        next.completeExceptionally(IllegalStateException("Harness binding expired"))
        next = CompletableFuture()
    }

    override fun onBindingDied(name: ComponentName) {
        if (closed) return
        rebind()
    }

    private fun rebind() {
        if (bound) app.unbindService(this)
        retire()
        bind()
    }

    override fun onNullBinding(name: ComponentName) {
        next.completeExceptionally(IllegalStateException("Null Harness binding"))
    }

    override fun service(): CompletableFuture<IHarness> {
        // A failed bind must not permanently poison an explicit user retry.
        if (!closed && next.isCompletedExceptionally) rebind()
        return next
    }

    override fun close() {
        closed = true
        next.completeExceptionally(IllegalStateException("Closed Harness binding"))
        if (bound) app.unbindService(this)
        bound = false
    }
}
