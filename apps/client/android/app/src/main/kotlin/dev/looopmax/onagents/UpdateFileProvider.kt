package dev.looopmax.onagents

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import java.io.File
import java.io.FileNotFoundException
import java.net.URLDecoder

/** Read-only provider for verified APKs staged in filesDir/updates-apk. */
class UpdateFileProvider : ContentProvider() {
    override fun onCreate(): Boolean = context != null

    private fun fileFor(uri: Uri): File {
        val context = context ?: throw FileNotFoundException("no context")
        val segments = uri.pathSegments
        if (segments == null || segments.size != 2 || segments[0] != "apk") {
            throw FileNotFoundException("unsupported path")
        }
        val name = try {
            URLDecoder.decode(segments[1], "UTF-8")
        } catch (_: Exception) {
            throw FileNotFoundException("invalid name")
        }
        if (name.isEmpty() || name == "." || name == ".." ||
            name.contains('/') || name.contains('\\') || name.contains("..") ||
            name.any { it.code < 32 }
        ) {
            throw FileNotFoundException("invalid name")
        }
        val root = File(context.filesDir, DIR_NAME).canonicalFile
        val file = File(root, name).canonicalFile
        if (file.parentFile != root) throw FileNotFoundException("outside root")
        return file
    }

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?,
    ): Cursor {
        val file = fileFor(uri)
        if (!file.isFile) throw FileNotFoundException("missing file")
        val columns = projection?.toList() ?: listOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)
        val cursor = MatrixCursor(columns.toTypedArray(), 1)
        val row = cursor.newRow()
        for ((index, column) in columns.withIndex()) {
            when (column) {
                OpenableColumns.DISPLAY_NAME -> row.set(index, file.name)
                OpenableColumns.SIZE -> row.set(index, file.length())
                else -> row.set(index, null)
            }
        }
        return cursor
    }

    override fun getType(uri: Uri): String = mimeFor(fileFor(uri).name)

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (mode != "r") throw FileNotFoundException("read-only")
        val file = fileFor(uri)
        if (!file.isFile) throw FileNotFoundException("missing file")
        return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
    }

    override fun insert(uri: Uri, values: ContentValues?): Uri =
        throw UnsupportedOperationException()

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int =
        throw UnsupportedOperationException()

    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<out String>?,
    ): Int = throw UnsupportedOperationException()

    companion object {
        const val DIR_NAME = "updates-apk"
        private const val APK_MIME = "application/vnd.android.package-archive"
        private const val DEFAULT_MIME = "application/octet-stream"

        fun uriFor(context: android.content.Context, file: File): Uri =
            Uri.Builder()
                .scheme("content")
                .authority("${context.packageName}.updates")
                .appendPath("apk")
                .appendPath(file.name)
                .build()

        fun mimeFor(name: String): String =
            if (name.lowercase(java.util.Locale.US).endsWith(".apk")) APK_MIME else DEFAULT_MIME
    }
}
