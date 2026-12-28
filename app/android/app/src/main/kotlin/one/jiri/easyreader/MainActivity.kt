package one.jiri.easyreader

import android.Manifest.permission.READ_EXTERNAL_STORAGE
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.Settings
import android.view.KeyEvent
import android.view.View
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val storage = Environment.getExternalStorageDirectory()
    private val worker = Executors.newSingleThreadExecutor()
    private lateinit var host: MethodChannel
    private lateinit var dictionary: EasyDictChannel
    private var access: MethodChannel.Result? = null
    private var started = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        dictionary = EasyDictChannel(this, messenger)
        host = MethodChannel(messenger, "easyreader/host")
        host.setMethodCallHandler { call, result ->
            when (call.method) {
                "folders" -> result.success(
                    mapOf("data" to filesDir.path, "books" to File(storage, "Books").path)
                )
                "easyDictInstalled" -> result.success(
                    runCatching { packageManager.getPackageInfo("one.jiri.easydict", 0) }.isSuccess
                )
                "hasFileAccess" -> result.success(hasAccess())
                "requestFileAccess" -> requestAccess(result)
                "fontFiles" -> worker.execute {
                    val extensions = setOf("ttf", "otf")
                    val files = sequenceOf(File("/system/fonts"), File(storage, "Fonts"))
                        .flatMap { it.listFiles().orEmpty().asSequence() }
                        .filter { it.extension.lowercase() in extensions && it.isFile && it.canRead() }
                        .map { it.path }
                    result.success(files.toList())
                }
                "initialBook" -> {
                    started = true
                    open(intent, result)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        host.setMethodCallHandler(null)
        dictionary.dispose()
        worker.shutdownNow()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (started) open(intent)
    }

    private fun open(intent: Intent, initial: MethodChannel.Result? = null) {
        val uri = intent.data
        if (intent.action != Intent.ACTION_VIEW || uri == null) {
            initial?.success(null)
            return
        }
        worker.execute {
            val path = runCatching { BookFiles(this, storage).resolve(uri) }.getOrNull()
            runOnUiThread {
                if (initial != null) initial.success(path)
                else if (path != null && !isDestroyed) host.invokeMethod("openBook", path)
            }
        }
    }

    private fun hasAccess() = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
        Environment.isExternalStorageManager()
    } else {
        checkSelfPermission(READ_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
    }

    private fun requestAccess(result: MethodChannel.Result) {
        if (access != null || hasAccess()) return result.success(null)
        access = result
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val settings = Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, Uri.parse("package:$packageName"))
                try {
                    startActivityForResult(settings, FILE_ACCESS)
                } catch (_: ActivityNotFoundException) {
                    startActivityForResult(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION), FILE_ACCESS)
                }
            } else {
                requestPermissions(arrayOf(READ_EXTERNAL_STORAGE), FILE_ACCESS)
            }
        } catch (_: RuntimeException) {
            access = null
            result.error("unavailable", null, null)
        }
    }

    override fun onResume() {
        super.onResume()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) finishAccess()
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code == FILE_ACCESS) finishAccess()
    }

    private fun finishAccess() {
        access?.success(null)
        access = null
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val key = when (event.keyCode) {
            KeyEvent.KEYCODE_VOLUME_UP -> KeyEvent.KEYCODE_PAGE_UP
            KeyEvent.KEYCODE_VOLUME_DOWN -> KeyEvent.KEYCODE_PAGE_DOWN
            else -> return super.dispatchKeyEvent(event)
        }
        super.dispatchKeyEvent(KeyEvent(
            event.downTime, event.eventTime, event.action, key, event.repeatCount,
            event.metaState, event.deviceId, 0, event.flags, event.source
        ))
        return true
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        // Android focuses no view in a window opened by touch, so Flutter would get no keys.
        if (hasFocus && currentFocus == null) findViewById<View>(FLUTTER_VIEW_ID)?.requestFocus()
    }

    private companion object {
        const val FILE_ACCESS = 701
    }
}
