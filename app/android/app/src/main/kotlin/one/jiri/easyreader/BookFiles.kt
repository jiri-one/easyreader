package one.jiri.easyreader

import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.MediaStore
import java.io.File
import java.util.UUID

class BookFiles(private val context: Context, private val storage: File) {
    private val resolver = context.contentResolver
    private var imported: File? = null

    fun local(uri: Uri): String? {
        if (uri.scheme == "file") return shared(uri.path)
        if (uri.scheme != "content") return null
        shared(uri.path)?.let { return it }
        if (uri.authority == "com.android.externalstorage.documents") {
            val id = DocumentsContract.getDocumentId(uri)
            if (id.startsWith("primary:")) {
                return shared(File(storage, id.substringAfter(':')).path)
            }
        }
        return null
    }

    fun fromProvider(uri: Uri): String? {
        runCatching {
            resolver.query(uri, arrayOf(MediaStore.MediaColumns.DATA), null, null, null)?.use {
                if (it.moveToFirst()) shared(it.getString(0))?.let { path -> return path }
            }
        }
        val folder = File(context.filesDir, "imports").apply { mkdirs() }
        val id = UUID.randomUUID()
        val target = File(folder, "$id.epub")
        val pending = File(folder, "$id.new")
        try {
            resolver.openInputStream(uri)?.use { input ->
                pending.outputStream().use { output -> input.copyTo(output) }
            } ?: return null
            if (!pending.renameTo(target)) return null
            imported = target
            return target.path
        } finally {
            pending.delete()
        }
    }

    fun finishImport(path: String, opened: Boolean) {
        val book = imported?.takeIf { it.path == path } ?: return
        imported = null
        if (opened) {
            book.parentFile?.listFiles()?.forEach {
                if (it != book && it.isFile) it.delete()
            }
        } else {
            book.delete()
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
