package dev.looopmax.onagents

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.security.MessageDigest
import java.util.Locale
import java.util.concurrent.Executors

internal class UpdateChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "dev.looopmax.onagents/update.v1")
    private val worker = Executors.newSingleThreadExecutor()
    private var attached = true

    private class InstallFailure(val code: String, detail: String) : Exception(detail)

    init {
        channel.setMethodCallHandler(::handle)
    }

    fun detach() {
        attached = false
        channel.setMethodCallHandler(null)
        worker.shutdown()
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "info" -> worker.execute {
                try {
                    val info = readInfo()
                    activity.runOnUiThread { if (attached) result.success(info) }
                } catch (_: Exception) {
                    activity.runOnUiThread { if (attached) result.error("io", null, null) }
                }
            }
            "openExternalUrl" -> openExternalUrl(call.arguments as? String, result)
            "openPath" -> openPath(call.arguments as? String, result)
            "installApk" -> installApk(call.arguments as? Map<*, *>, result)
            else -> result.notImplemented()
        }
    }

    @Suppress("DEPRECATION")
    private fun versionCodeOf(pi: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) pi.longVersionCode else pi.versionCode.toLong()

    private fun readPackageInfo(path: String? = null): PackageInfo? {
        val pm = activity.packageManager
        return when {
            path == null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU ->
                pm.getPackageInfo(
                    activity.packageName,
                    PackageManager.PackageInfoFlags.of(PackageManager.GET_SIGNING_CERTIFICATES.toLong()),
                )
            path == null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P ->
                @Suppress("DEPRECATION")
                pm.getPackageInfo(activity.packageName, PackageManager.GET_SIGNING_CERTIFICATES)
            path == null ->
                @Suppress("DEPRECATION")
                pm.getPackageInfo(activity.packageName, PackageManager.GET_SIGNATURES)
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU ->
                pm.getPackageArchiveInfo(
                    path,
                    PackageManager.PackageInfoFlags.of(PackageManager.GET_SIGNING_CERTIFICATES.toLong()),
                )
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.P ->
                @Suppress("DEPRECATION")
                pm.getPackageArchiveInfo(path, PackageManager.GET_SIGNING_CERTIFICATES)
            else ->
                @Suppress("DEPRECATION")
                pm.getPackageArchiveInfo(path, PackageManager.GET_SIGNATURES)
        }
    }

    private fun certSha256(pi: PackageInfo): String? {
        val cert = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            pi.signingInfo?.apkContentsSigners?.firstOrNull()
        } else {
            @Suppress("DEPRECATION") pi.signatures?.firstOrNull()
        } ?: return null
        return sha256Hex(cert.toByteArray())
    }

    private fun sha256Hex(bytes: ByteArray): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(bytes)
        val out = StringBuilder(64)
        for (b in digest) {
            val v = b.toInt() and 0xff
            out.append(HEX[v ushr 4]).append(HEX[v and 0xf])
        }
        return out.toString()
    }

    private fun streamSha256Hex(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        FileInputStream(file).use { input ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val read = input.read(buffer)
                if (read <= 0) break
                digest.update(buffer, 0, read)
            }
        }
        val bytes = digest.digest()
        val out = StringBuilder(64)
        for (b in bytes) {
            val v = b.toInt() and 0xff
            out.append(HEX[v ushr 4]).append(HEX[v and 0xf])
        }
        return out.toString()
    }

    private fun readInfo(): Map<String, Any?> {
        val pi = readPackageInfo() ?: throw IllegalStateException("no package info")
        val versionCode = versionCodeOf(pi)
        val mod = (versionCode % 1000L).toInt()
        val build = if (versionCode >= 1000L && mod > 0) mod else versionCode.toInt()
        return mapOf(
            "version" to (pi.versionName ?: "0.0.0"),
            "build" to build,
            "installKind" to "androidApk",
            "supportedAbis" to Build.SUPPORTED_ABIS.toList(),
            "certificateSha256" to certSha256(pi),
            "filesDir" to activity.filesDir.absolutePath,
        )
    }

    private fun isHttpsUrl(raw: String?): Uri? {
        if (raw.isNullOrBlank() || raw.length > 16384 || raw.any { it.code < 33 }) return null
        val uri = try {
            Uri.parse(raw)
        } catch (_: Exception) {
            return null
        }
        return if (uri.scheme == "https" && !uri.host.isNullOrEmpty()) uri else null
    }

    private fun openExternalUrl(raw: String?, result: MethodChannel.Result) {
        val uri = isHttpsUrl(raw)
        if (uri == null) {
            result.success(false)
            return
        }
        try {
            activity.startActivity(
                Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE),
            )
            result.success(true)
        } catch (_: Exception) {
            result.success(false)
        }
    }

    private fun stageFile(source: File, targetName: String): File {
        val dir = File(activity.filesDir, UpdateFileProvider.DIR_NAME)
        if (!dir.isDirectory && !dir.mkdirs()) throw IllegalStateException("cannot create stage dir")
        val dest = File(dir, targetName)
        if (source.canonicalFile == dest.canonicalFile) return dest
        val tmp = File(dir, "$targetName.${System.nanoTime()}.tmp")
        try {
            FileInputStream(source).use { input ->
                tmp.outputStream().use { output ->
                    input.copyTo(output, 64 * 1024)
                    output.fd.sync()
                }
            }
            if (dest.exists() && !dest.delete()) throw IllegalStateException("cannot replace stage file")
            if (!tmp.renameTo(dest)) throw IllegalStateException("cannot rename stage file")
        } finally {
            if (tmp.exists()) tmp.delete()
        }
        dir.listFiles()?.forEach { child ->
            if (child.isFile && child.name.endsWith(".tmp")) child.delete()
        }
        return dest
    }

    private fun openPath(raw: String?, result: MethodChannel.Result) {
        if (raw.isNullOrBlank() || raw.any { it.code < 32 }) {
            result.success(false)
            return
        }
        val file = File(raw)
        if (!file.isFile) {
            result.success(false)
            return
        }
        worker.execute {
            try {
                val safeName = file.name.replace(Regex("[^A-Za-z0-9._-]"), "_")
                val staged = stageFile(file, safeName.ifEmpty { "file.bin" })
                val uri = UpdateFileProvider.uriFor(activity, staged)
                activity.runOnUiThread {
                    if (!attached) return@runOnUiThread
                    try {
                        activity.startActivity(
                            Intent(Intent.ACTION_VIEW)
                                .setDataAndType(uri, UpdateFileProvider.mimeFor(staged.name))
                                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK),
                        )
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
            } catch (_: Exception) {
                activity.runOnUiThread { if (attached) result.success(false) }
            }
        }
    }

    private fun installApk(args: Map<*, *>?, result: MethodChannel.Result) {
        if (args == null) {
            result.error("invalid", "arguments required", null)
            return
        }
        val path = args["path"] as? String
        val expectedSha = args["expectedSha256"] as? String
        val expectedCert = (args["expectedCertSha256"] as? String) ?: ""
        val expectedCode = (args["expectedVersionCode"] as? Number)?.toLong()
        val shaPattern = Regex("^[0-9a-fA-F]{64}$")
        if (path.isNullOrBlank() || path.any { it.code < 32 } ||
            expectedSha == null || !shaPattern.matches(expectedSha) ||
            expectedCert == null || (expectedCert.isNotEmpty() && !shaPattern.matches(expectedCert)) ||
            expectedCode == null || expectedCode <= 0L
        ) {
            result.error("invalid", "invalid arguments", null)
            return
        }
        worker.execute {
            try {
                val file = File(path)
                val canonical = file.canonicalFile
                val filesRoot = activity.filesDir.canonicalFile
                val cacheRoot = activity.cacheDir.canonicalFile
                val inPrivate = canonical.path.startsWith(filesRoot.path + File.separator) ||
                    canonical.path.startsWith(cacheRoot.path + File.separator)
                if (!inPrivate || !canonical.isFile || canonical.length() <= 0L ||
                    canonical.length() > MAX_APK_BYTES
                ) {
                    throw InstallFailure("invalid", "apk outside private storage or bad size")
                }
                if (streamSha256Hex(canonical) != expectedSha.lowercase(Locale.US)) {
                    throw InstallFailure("hash", "sha256 mismatch")
                }
                val archiveInfo = readPackageInfo(canonical.absolutePath)
                    ?: throw InstallFailure("package", "not a valid apk")
                archiveInfo.applicationInfo?.apply {
                    sourceDir = canonical.absolutePath
                    publicSourceDir = canonical.absolutePath
                }
                if (archiveInfo.packageName != activity.packageName) {
                    throw InstallFailure("package", "package name mismatch")
                }
                val installed = readPackageInfo()
                    ?: throw InstallFailure("package", "installed package missing")
                val apkCode = versionCodeOf(archiveInfo)
                if (apkCode != expectedCode || apkCode <= versionCodeOf(installed)) {
                    throw InstallFailure("version", "versionCode must match and be newer")
                }
                val installedCert = certSha256(installed)
                    ?: throw InstallFailure("certificate", "installed certificate missing")
                val apkCert = certSha256(archiveInfo)
                    ?: throw InstallFailure("certificate", "apk certificate missing")
                if (!apkCert.equals(installedCert, ignoreCase = true) ||
                    (expectedCert.isNotEmpty() && !apkCert.equals(expectedCert, ignoreCase = true))
                ) {
                    throw InstallFailure("certificate", "signing certificate mismatch")
                }
                val staged = stageFile(canonical, STAGED_APK_NAME)
                activity.runOnUiThread {
                    if (!attached) return@runOnUiThread
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                            !activity.packageManager.canRequestPackageInstalls()
                        ) {
                            activity.startActivity(
                                Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:${activity.packageName}"),
                                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                            )
                            result.success("permissionRequired")
                            return@runOnUiThread
                        }
                        val uri = UpdateFileProvider.uriFor(activity, staged)
                        activity.startActivity(
                            Intent(Intent.ACTION_VIEW)
                                .setDataAndType(uri, "application/vnd.android.package-archive")
                                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK),
                        )
                        result.success("started")
                    } catch (_: Exception) {
                        result.error("io", "unable to start package installer", null)
                    }
                }
            } catch (e: Exception) {
                val code = (e as? InstallFailure)?.code ?: "io"
                activity.runOnUiThread {
                    if (attached) result.error(code, e.message ?: "install failed", null)
                }
            }
        }
    }

    private companion object {
        const val STAGED_APK_NAME = "update.apk"
        const val MAX_APK_BYTES = 512L * 1024L * 1024L
        val HEX = "0123456789abcdef".toCharArray()
    }
}
