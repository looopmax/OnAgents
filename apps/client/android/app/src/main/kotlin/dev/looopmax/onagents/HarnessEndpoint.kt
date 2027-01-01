package dev.looopmax.onagents

import android.content.Context
import android.util.Log

// Loaded exclusively by the private :harness service.
private object NativeHarness {
    init { System.loadLibrary("onagents_mobile") }

    external fun enter(application: Context, directory: ByteArray): Long
    external fun leave(owner: Long): Int
    external fun restart(owner: Long): Int
    external fun exchange(owner: Long, command: ByteArray, reply: ByteArray): Int
}

// Binder dispatches remote calls on its own pool. Serialize the native owner,
// writer and reply buffer here. No outbound call or wait for a reader occurs
// while this lock is held, even if the client freezes halfway through a read.
internal class HarnessEndpoint(private val app: Context) : IHarness.Stub() {
    private var token = 0L
    private val output by lazy { ByteArray(MAX_REPLY) }
    private var size = 0
    private var cursor = 0

    @Synchronized
    override fun attach(): Long {
        val next = try {
            NativeHarness.enter(app, app.noBackupFilesDir.absolutePath.encodeToByteArray())
        } catch (_: LinkageError) {
            INTERNAL.toLong()
        } catch (_: Exception) {
            STORAGE.toLong()
        }
        if (next > 0) {
            token = next
            size = 0
        }
        return next
    }

    @Synchronized
    override fun detach(owner: Long) {
        if (owner <= 0 || owner != token) return
        val code = NativeHarness.leave(owner)
        token = 0
        size = 0
        if (code < 0 && code != INACTIVE) {
            Log.w("OnAgents", "Harness shutdown failed ($code)")
        }
    }

    @Synchronized
    fun shutdown() = detach(token)

    @Synchronized
    override fun restart(owner: Long): Int {
        if (owner <= 0 || owner != token) return INACTIVE
        size = 0
        return NativeHarness.restart(owner)
    }

    @Synchronized
    override fun exchange(owner: Long, command: ByteArray?): Int {
        if (owner <= 0 || owner != token) return INACTIVE
        size = 0
        if (command == null || command.size !in 1..MAX_COMMAND) return INVALID
        val count = NativeHarness.exchange(owner, command, output)
        if (count !in 1..MAX_REPLY) {
            if (count == STORAGE || count == INTERNAL) detach(owner)
            return if (count < 0) count else INTERNAL
        }
        size = count
        cursor = 0
        return count
    }

    @Synchronized
    override fun read(owner: Long, offset: Int): ByteArray {
        if (owner <= 0 || owner != token || offset != cursor || cursor >= size) {
            return byteArrayOf()
        }
        cursor = minOf(size, offset + CHUNK)
        return output.copyOfRange(offset, cursor)
    }
}
