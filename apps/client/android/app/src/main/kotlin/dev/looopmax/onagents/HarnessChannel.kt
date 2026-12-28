package dev.looopmax.onagents

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

// One FIFO across engine recreation. Neither library loading nor SQLite runs
// on the Android main thread. Keep Activity and FlutterEngine out of this object.
// Release the thread when idle. The Rust process slot outlives the thread.
private val worker = ThreadPoolExecutor(
    0, 1, 30, TimeUnit.SECONDS, LinkedBlockingQueue(),
) { Thread(it, "OnAgents-Harness") }
private val main = Handler(Looper.getMainLooper())

internal object NativeHarness {
    init { System.loadLibrary("onagents_mobile") }

    external fun enter(directory: ByteArray): Long
    external fun leave(owner: Long): Int
    external fun restart(owner: Long): Int
    external fun exchange(owner: Long, command: ByteArray, reply: ByteArray): Int
}

private const val INVALID = -1
private const val INACTIVE = -2
private const val STOPPED = -3
private const val STORAGE = -4
private const val INTERNAL = -5
private const val MAX_COMMAND = 64 * 1024
private const val MAX_REPLY = 1024 * 1024

private fun failure(code: Int) = when (code) {
    INVALID -> "invalid"
    INACTIVE -> "inactive"
    STOPPED -> "stopped"
    STORAGE -> "storage"
    else -> "internal"
}

// Worker-only state for one visible interval. Rust owns the process singleton.
// A directory and an ownership token are never sent over the Flutter channel.
private class Foreground(private val app: Context) {
    private var token = 0L
    private val output by lazy { ByteArray(MAX_REPLY) }

    fun enter() {
        token = try {
            val directory = app.noBackupFilesDir.absolutePath.encodeToByteArray()
            NativeHarness.enter(directory)
        } catch (_: LinkageError) {
            INTERNAL.toLong()
        } catch (_: Exception) {
            STORAGE.toLong()
        }
    }

    fun leave() {
        if (token > 0) {
            val code = NativeHarness.leave(token)
            if (code < 0 && code != INACTIVE) {
                Log.w("OnAgents", "Harness shutdown failed ($code)")
            }
        }
        token = 0
    }

    fun call(command: ByteArray?): Pair<Int, ByteArray?> {
        if (token <= 0) enter()
        if (token <= 0) return token.toInt() to null
        if (command == null) return NativeHarness.restart(token) to null
        val count = NativeHarness.exchange(token, command, output)
        // A terminal storage failure or a trapped panic retires the native
        // workspace. Let the next explicit SYNC acquire a new owner.
        if (count == STORAGE || count == INTERNAL) leave()
        return if (count in 1..MAX_REPLY) {
            0 to output.copyOf(count)
        } else {
            (if (count < 0) count else INTERNAL) to null
        }
    }
}

internal class HarnessChannel(
    private val app: Context,
    messenger: BinaryMessenger,
) {
    // Main thread only. Reject an old engine even if its first open failed
    // and it has no Rust token yet. A retry must never steal ownership.
    private companion object {
        var visible: Foreground? = null
    }

    private val channel = MethodChannel(messenger, "dev.looopmax.onagents/harness.v1")
    private var current: Foreground? = null
    private var detached = false

    init { channel.setMethodCallHandler(::handle) }

    fun enter() {
        if (detached || current != null) return
        val owner = Foreground(app)
        current = owner
        visible = owner
        worker.execute(owner::enter)
    }

    fun leave() {
        val owner = current ?: return
        current = null
        if (visible === owner) visible = null
        // Finish already accepted work before checkpointing and dropping the writer.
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
        worker.execute {
            val (code, bytes) = try {
                owner.call(command)
            } catch (_: LinkageError) {
                INTERNAL to null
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
