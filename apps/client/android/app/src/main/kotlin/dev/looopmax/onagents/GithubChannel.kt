package dev.looopmax.onagents

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** OAuth belongs to the client. Never give the Harness service an Intent or session. */
internal class GithubChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "dev.looopmax.onagents/github.v1")
    private val storage = AuthStorage(activity.applicationContext)
    private val worker = Executors.newSingleThreadExecutor()
    private var callback: String? = null
    private var attached = true

    private companion object {
        const val APP_RETURN = "dev.looopmax.onagents://auth/callback"
        const val LOCAL_RETURN = "http://127.0.0.1:53682/auth/callback"
    }

    init {
        channel.setMethodCallHandler(::handle)
    }

    fun receive(intent: Intent?) {
        if (intent?.action != Intent.ACTION_VIEW) return
        val uri = intent.data ?: return
        if (uri.scheme != "dev.looopmax.onagents" || uri.encodedAuthority != "auth" ||
            uri.encodedPath != "/callback" || uri.toString().length > 8192
        ) return
        intent.data = null
        // Supabase repeats denials in the query and fragment. Accept only a
        // normalized error. A bare link just brings the existing window back.
        callback = when {
            uri.getQueryParameter("error") != null || uri.getQueryParameter("error_code") != null ->
                "$APP_RETURN?error=access_denied"
            uri.fragment == null && uri.getQueryParameter("code") != null -> uri.toString()
            else -> return
        }
        channel.invokeMethod("callbackReady", null)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "open" -> {
                val uri = Uri.parse(call.arguments as? String ?: "")
                if (uri.scheme != "https" || uri.host.isNullOrEmpty() ||
                    uri.path != "/auth/v1/authorize" || uri.getQueryParameter("provider") != "github" ||
                    uri.getQueryParameter("redirect_to") !in setOf(APP_RETURN, LOCAL_RETURN)
                ) {
                    result.error("invalid", null, null)
                    return
                }
                callback = null
                try {
                    activity.startActivity(Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE))
                    result.success(null)
                } catch (_: Exception) {
                    result.error("browser", null, null)
                }
            }
            "takeCallback" -> {
                result.success(callback)
                callback = null
            }
            "read", "save" -> worker.execute {
                try {
                    val value = if (call.method == "read") {
                        storage.read(call.arguments as String)
                    } else {
                        storage.save(requireNotNull(call.argument<String>("name")), call.argument("value"))
                        null
                    }
                    activity.runOnUiThread { if (attached) result.success(value) }
                } catch (_: Exception) {
                    activity.runOnUiThread { if (attached) result.error("storage", null, null) }
                }
            }
            else -> result.notImplemented()
        }
    }

    fun detach() {
        attached = false
        callback = null
        channel.setMethodCallHandler(null)
        worker.shutdown()
    }
}

/** Single-threaded, private, non-backed-up storage. Only ciphertext is persisted. */
private class AuthStorage(context: Context) {
    private val prefs = context.getSharedPreferences("github_auth", Context.MODE_PRIVATE)
    private val alias = "dev.looopmax.onagents.github.v1"

    private fun key(): SecretKey {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (keyStore.getKey(alias, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .build()
        )
        return generator.generateKey()
    }

    fun save(name: String, value: String?) {
        require(name == "session" || name == "pending")
        if (value == null) {
            check(prefs.edit().remove(name).commit())
            return
        }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        cipher.updateAAD(name.toByteArray())
        val bytes = cipher.iv + cipher.doFinal(value.toByteArray())
        check(prefs.edit().putString(name, Base64.encodeToString(bytes, Base64.NO_WRAP)).commit())
    }

    fun read(name: String): String? {
        require(name == "session" || name == "pending")
        val data = prefs.getString(name, null) ?: return null
        val raw = Base64.decode(data, Base64.NO_WRAP)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, raw, 0, 12))
        cipher.updateAAD(name.toByteArray())
        return cipher.doFinal(raw, 12, raw.size - 12).toString(Charsets.UTF_8)
    }
}
