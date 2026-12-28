package one.jiri.easyreader

import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.MediaStore
import java.io.File
import java.util.UUID

class BookFiles(private val context: Context, private val storage: File) {
    private val resolver = context.contentResolver

    fun resolve(uri: Uri): String? {
        if (uri.scheme == "file") return shared(uri.path)
        if (uri.scheme != "content") return null
        shared(uri.path)?.let { return it }
        if (uri.authority == "com.android.externalstorage.documents" &&
            DocumentsContract.isDocumentUri(context, uri)
        ) {
            val id = DocumentsContract.getDocumentId(uri)
            if (id.startsWith("primary:")) {
                shared(File(storage, id.substringAfter(':')).path)?.let { return it }
            }
        }
        runCatching {
            resolver.query(uri, arrayOf(MediaStore.MediaColumns.DATA), null, null, null)?.use {
                if (it.moveToFirst()) shared(it.getString(0))?.let { path -> return path }
            }
        }
        val folder = File(context.filesDir, "imports").apply { mkdirs() }
        val id = UUID.nameUUIDFromBytes(uri.toString().toByteArray())
        val target = File(folder, "$id.epub")
        val pending = File(folder, "$id.new")
        try {
            resolver.openInputStream(uri)?.use { input ->
                pending.outputStream().use { output -> input.copyTo(output) }
            } ?: return null
            return if (pending.renameTo(target)) target.path else null
        } finally {
            pending.delete()
        }
    }

    private fun shared(path: String?): String? {
        if (path == null) return null
        val file = File(path).canonicalFile
        return file.path.takeIf {
            it.startsWith(storage.path + "/") && file.isFile && file.canRead()
        }
    }
}
