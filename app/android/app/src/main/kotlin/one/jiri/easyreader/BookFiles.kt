package one.jiri.easyreader

import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.MediaStore
import java.io.File
import java.util.UUID

class BookFiles(context: Context, private val storage: File) {
    private val resolver = context.contentResolver
    private val imports = File(context.filesDir, "imports")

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
        imports.mkdirs()
        val id = UUID.randomUUID()
        val target = File(imports, "$id.epub")
        val pending = File(imports, "$id.new")
        try {
            resolver.openInputStream(uri)?.use { input ->
                pending.outputStream().use { output -> input.copyTo(output) }
            } ?: return null
            return target.path.takeIf { pending.renameTo(target) }
        } finally {
            pending.delete()
        }
    }

    fun keepImports(paths: List<String>) {
        // Without any path the history may just be unreadable.
        if (paths.isNotEmpty()) imports.listFiles()?.forEach { if (it.path !in paths) it.delete() }
    }

    private fun shared(path: String?): String? {
        if (path == null) return null
        val file = File(path).canonicalFile
        return file.path.takeIf {
            it.startsWith(storage.path + "/") && file.isFile && file.canRead()
        }
    }
}
