package one.jiri.easyreader

import android.Manifest.permission.READ_EXTERNAL_STORAGE
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.Settings
import android.view.KeyEvent
import android.view.Surface
import android.view.View
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val storage = Environment.getExternalStorageDirectory()
    private val books by lazy { BookFiles(this, storage) }
    // A provider that hangs must not hold up other books.
    private val worker = Executors.newCachedThreadPool()
    private lateinit var host: MethodChannel
    private lateinit var dictionary: EasyDictChannel
    private var access: MethodChannel.Result? = null
    private var started = false
    private var launch: Intent? = null
    private var waitingForAccess: Intent? = null
    private var request = 0
    private var sleepCover: SleepCover? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // The list of recent apps repeats the first intent after a restart of the device.
        val repeated = intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (savedInstanceState == null && !repeated) launch = intent
        super.onCreate(savedInstanceState)
    }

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
                    books.keepImports(call.arguments<List<String>>().orEmpty())
                    open(launch, result)
                    launch = null
                }
                "dropPendingBook" -> {
                    request++
                    result.success(null)
                }
                "sleepCoverState" -> result.success(SleepCover.state())
                "allowSleepCover" -> SleepCover.allow { state ->
                    sleepCover?.prepare()
                    result.success(state)
                }
                "setSleepCover" -> {
                    val book = call.argument<String>("book")
                    if (book == null || SleepCover.state() == "unsupported") {
                        sleepCover?.close()
                        sleepCover = null
                    } else {
                        val cover = sleepCover ?: SleepCover(this, flutterEngine.renderer)
                        sleepCover = cover
                        cover.load(book, call.argument("image"), call.argument("title")!!)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        host.setMethodCallHandler(null)
        dictionary.dispose()
        sleepCover?.close()
        worker.shutdownNow()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action != Intent.ACTION_VIEW) return
        setIntent(intent)
        if (started) open(intent) else launch = intent
    }

    private fun open(intent: Intent?, initial: MethodChannel.Result? = null) {
        if (intent?.action != Intent.ACTION_VIEW) {
            initial?.success(null)
            return
        }
        val id = ++request
        val uri = intent.data
        waitingForAccess = null
        if (uri?.scheme == "file" && !hasAccess()) {
            waitingForAccess = intent
            if (initial != null) initial.success(PENDING) else requestAccess(null)
            return
        }
        worker.execute {
            val local = runCatching { uri?.let(books::local) }.getOrNull()
            initial?.success(local ?: PENDING)
            if (initial != null && local != null) return@execute
            val path = local ?: runCatching {
                if (uri?.scheme == "content") books.fromProvider(uri) else null
            }.getOrNull()
            runOnUiThread {
                if (id == request && !worker.isShutdown) host.invokeMethod("openBook", path)
            }
        }
    }

    private fun hasAccess() = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
        Environment.isExternalStorageManager()
    } else {
        checkSelfPermission(READ_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
    }

    private fun requestAccess(result: MethodChannel.Result?) {
        if (access != null || hasAccess()) {
            result?.success(null)
            return
        }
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
            if (result != null) result.error("unavailable", null, null)
            else host.invokeMethod("openBook", null)
        }
    }

    override fun onResume() {
        super.onResume()
        finishAccess()
        // The user may have allowed the cover in Shizuku in the meantime.
        sleepCover?.prepare()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        sleepCover?.prepare()
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code == FILE_ACCESS) finishAccess()
    }

    private fun finishAccess() {
        access?.success(null)
        access = null
        waitingForAccess?.let { if (hasAccess()) open(it) }
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val next = when (event.keyCode) {
            KeyEvent.KEYCODE_VOLUME_UP, KeyEvent.KEYCODE_PAGE_UP -> false
            KeyEvent.KEYCODE_VOLUME_DOWN, KeyEvent.KEYCODE_PAGE_DOWN -> true
            else -> return super.dispatchKeyEvent(event)
        }
        // The Leaf2 firmware already reverses the keys it injects.
        val flip = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && event.deviceId >= 0 &&
            window.decorView.display?.rotation == Surface.ROTATION_180 &&
            event.device?.let { !it.isVirtual && !it.isExternal } == true
        val key = if (next != flip) KeyEvent.KEYCODE_PAGE_DOWN else KeyEvent.KEYCODE_PAGE_UP
        if (key == event.keyCode) return super.dispatchKeyEvent(event)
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
        val PENDING = mapOf("pending" to true)
    }
}
