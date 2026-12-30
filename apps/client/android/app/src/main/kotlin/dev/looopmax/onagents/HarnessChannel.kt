package dev.looopmax.onagents

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.CompletableFuture
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

// Client process only. Serialize IPC across engine replacement without
// blocking the Flutter or Android main thread. Holds no native writer.
private val worker = ThreadPoolExecutor(
    0, 1, 30, TimeUnit.SECONDS, LinkedBlockingQueue(),
) { Thread(it, "OnAgents-IPC") }
private val main = Handler(Looper.getMainLooper())

internal const val INVALID = -1
internal const val INACTIVE = -2
internal const val STOPPED = -3
internal const val STORAGE = -4
internal const val INTERNAL = -5
private const val BIND_TIMEOUT = -6
internal const val MAX_COMMAND = 64 * 1024
internal const val MAX_REPLY = 1024 * 1024
internal const val CHUNK = 48 * 1024

private fun failure(code: Int) = when (code) {
    BIND_TIMEOUT -> "binding_timeout"
    INVALID -> "invalid"
    INACTIVE -> "inactive"
    STOPPED -> "stopped"
    STORAGE -> "storage"
    else -> "internal"
}

internal interface HarnessConnection {
    fun service(): CompletableFuture<IHarness>
    fun close()
}

// Worker only. Tokens belong to a particular Binder instance. On reconnect,
// acquire a new one, even if a restarted process reuses the same token number.
private class Foreground(val connection: HarnessConnection) {
    private var remote: IHarness? = null
    private var token = 0L

    fun leave() {
        try {
            if (token > 0) remote?.detach(token)
        } catch (_: Exception) {
            // A dead process has already released its file locks.
        } finally {
            main.post { connection.close() }
        }
    }

    fun call(service: IHarness, command: ByteArray?): Pair<Int, ByteArray?> {
        if (service !== remote || token <= 0) {
            remote = service
            token = service.attach()
            if (token <= 0) return token.toInt() to null
        }
        if (command == null) return service.restart(token) to null
        val size = service.exchange(token, command)
        if (size !in 1..MAX_REPLY) {
            if (size == INTERNAL || size == STORAGE) token = 0
            return (if (size < 0) size else INTERNAL) to null
        }
        val bytes = ByteArray(size)
        var offset = 0
        while (offset < size) {
            val chunk = service.read(token, offset)
            if (chunk.size != minOf(size - offset, CHUNK)) return INTERNAL to null
            chunk.copyInto(bytes, offset)
            offset += chunk.size
        }
        return 0 to bytes
    }
}

internal class HarnessChannel(
    messenger: BinaryMessenger,
    private val connect: () -> HarnessConnection,
) {
    // Main thread only. A failed or replaced engine cannot steal ownership.
    private companion object {
        var visible: Foreground? = null
    }

    private val channel = MethodChannel(messenger, "dev.looopmax.onagents/harness.v1")
    private var current: Foreground? = null
    private var detached = false

    init { channel.setMethodCallHandler(::handle) }

    fun enter() {
        if (detached || current != null) return
        val owner = Foreground(connect())
        current = owner
        visible = owner
    }

    fun leave() {
        val owner = current ?: return
        current = null
        if (visible === owner) visible = null
        // Drain accepted calls before relinquishing the foreground lease.
        worker.execute(owner::leave)
    }

    fun detach() {
        detached = true
        channel.setMethodCallHandler(null)
        leave()
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val owner = current ?: return result.error("inactive", null, null)
        if (visible !== owner) return result.error("inactive", null, null)
        val command = when (call.method) {
            "start" -> {
                if (call.arguments != null) return result.error("invalid", null, null)
                null
            }
            "exchange" -> {
                val bytes = call.arguments as? ByteArray
                if (bytes == null || bytes.size !in 1..MAX_COMMAND) {
                    return result.error("invalid", null, null)
                }
                bytes
            }
            else -> return result.notImplemented()
        }
        val service = owner.connection.service()
        worker.execute {
            val (code, bytes) = try {
                owner.call(service.get(7, TimeUnit.SECONDS), command)
            } catch (_: java.util.concurrent.TimeoutException) {
                // Slow cold start. The caller may retry a read-only probe.
                BIND_TIMEOUT to null
            } catch (_: Exception) {
                INTERNAL to null
            }
            main.post {
                when {
                    detached -> Unit
                    visible !== owner -> result.error("inactive", null, null)
                    code < 0 -> result.error(failure(code), null, null)
                    else -> result.success(bytes)
                }
            }
        }
    }
}
