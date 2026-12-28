package one.jiri.easyreader

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager.PERMISSION_GRANTED
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.ImageDecoder
import android.graphics.PixelFormat
import android.graphics.Rect
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Parcel
import android.os.PowerManager
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.view.Display
import android.view.Surface
import android.view.SurfaceControl
import androidx.annotation.RequiresApi
import androidx.lifecycle.Lifecycle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.renderer.FlutterRenderer
import io.flutter.embedding.engine.renderer.FlutterUiDisplayListener
import rikka.shizuku.Shizuku
import rikka.shizuku.ShizukuBinderWrapper
import rikka.shizuku.SystemServiceHelper
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.ZipFile
import kotlin.concurrent.thread
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Leaves the cover on the sleeping screen. The cover waits in a hidden layer above everything else,
 * because Android starts to fade the display to black within 20 ms. The firmware draws its own
 * picture when the display goes straight from on to off, but not when it dozes in between.
 */
@RequiresApi(Build.VERSION_CODES.R)
class SleepCover(private val activity: FlutterActivity, private val renderer: FlutterRenderer) :
    BroadcastReceiver(), FlutterUiDisplayListener, Shizuku.OnBinderReceivedListener {
    private data class Cover(val book: String, val image: String?, val title: String, val screen: Rect)

    // The display turns off within 200 ms, so a busy main thread must not delay this.
    private val handler = Handler(HandlerThread("sleep").apply { start() }.looper)
    private val power = activity.getSystemService(PowerManager::class.java)
    private val flinger = SystemServiceHelper.getSystemService("SurfaceFlinger")
    private val display by lazy {
        val ids = flinger.call(DISPLAY_IDS) { createLongArray()!! }
        flinger.call(DISPLAY_TOKEN, { writeLong(ids.first()) }) { readStrongBinder() }
    }
    private var cover: Cover? = null
    private var layer: SurfaceControl? = null
    private var drawing = false
    private var asleep = false
    private var reading = false

    private val wake = Runnable {
        if (!asleep || !power.isInteractive) return@Runnable
        asleep = false
        display(ON)
        // The second frame without the cover ends the hold with a full refresh.
        hold(SHOWN, REFRESH)
        show(false)
        later(40) {
            flinger.send(REPAINT) {}
            // The doze also ends the regular refresh against ghosting. The firmware starts it again
            // for the app in front when it hears that a system window has gone.
            activity.sendBroadcast(Intent(WINDOW).setPackage("android").putExtra("args_status", false))
        }
    }

    init {
        val events = IntentFilter(GOING_TO_SLEEP).apply { addAction(Intent.ACTION_SCREEN_ON) }
        activity.registerReceiver(this, events, null, handler)
        renderer.addIsDisplayingFlutterUiListener(this)
        Shizuku.addBinderReceivedListener(this)
    }

    fun close() {
        Shizuku.removeBinderReceivedListener(this)
        renderer.removeIsDisplayingFlutterUiListener(this)
        activity.unregisterReceiver(this)
        handler.post {
            wake.run()
            cover = null
            // Waking has one more step after 40 ms.
            handler.postDelayed({
                layer?.let(::drop)
                handler.looper.quitSafely()
            }, 100)
        }
    }

    fun load(book: String, image: String?, title: String) {
        handler.post { prepare(Cover(book, image, title, screen())) }
    }

    fun prepare() {
        handler.post { cover?.let { prepare(it.copy(screen = screen())) } }
    }

    override fun onBinderReceived() = prepare()

    private fun prepare(wanted: Cover) {
        if (wanted == cover && (layer != null || drawing)) return
        cover = wanted
        layer?.let(::drop)
        layer = null
        drawing = state() == READY
        if (!drawing) return
        thread(priority = Thread.MIN_PRIORITY) {
            val ready = runCatching { draw(wanted) }.getOrNull()
            val taken = handler.post {
                // Another book may have been opened in the meantime.
                if (wanted == cover && layer == null) {
                    layer = ready
                    drawing = false
                } else {
                    ready?.let(::drop)
                }
            }
            if (!taken) ready?.let(::drop)
        }
    }

    private fun drop(layer: SurfaceControl) {
        SurfaceControl.Transaction().reparent(layer, null).apply()
        layer.release()
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == GOING_TO_SLEEP) sleep()
        // Flutter usually tells sooner that the page is back.
        else if (asleep) later(if (reading) 1000 else 50, wake)
    }

    /** Also cancels what is left from the last sleep, so that it cannot disturb this one. */
    private fun later(delay: Long, step: Runnable) {
        handler.removeCallbacksAndMessages(this)
        handler.postDelayed(step, this, delay)
    }

    private fun sleep() {
        if (layer == null || screen() != cover?.screen) return
        asleep = true
        reading = activity.lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)
        // The hidden fade would redraw the cover in the fast mode of the last app.
        hold(ONCE_SHOWN, NO_REFRESH)
        flinger.send(REFRESH_NEW_LAYER) { writeInt(1) }
        show(true)
        display(DOZE)
        // A slow answer must not leave the display half awake.
        if (activity.display?.state == Display.STATE_OFF) display(OFF)
        later(1000) {
            // A cancelled sleep may end without any event.
            if (power.isInteractive) later(1000, wake)
            // The hold ends too soon when the display wakes up with empty frames.
            else flinger.send(SKIP) { writeInt(8) }
        }
    }

    private fun show(visible: Boolean) {
        SurfaceControl.Transaction().setVisibility(layer ?: return, visible).apply()
    }

    /** The panel draws nothing until the cover is gone. This ends even if the app dies. */
    private fun hold(since: Int, end: Int) = flinger.send(HOLD) {
        writeInt(since)
        writeString(LAYER_NAME)
        writeInt(end)
    }

    override fun onFlutterUiDisplayed() {
        handler.post(wake)
    }

    override fun onFlutterUiNoLongerDisplayed() = Unit

    private fun display(mode: Int) {
        runCatching {
            ShizukuBinderWrapper(flinger).send(DISPLAY_MODE) {
                writeStrongBinder(display)
                writeInt(mode)
            }
        }
    }

    private fun screen() = activity.windowManager.maximumWindowMetrics.bounds

    private fun draw(cover: Cover): SurfaceControl {
        val picture = runCatching { cover.image?.let { decode(cover.book, it, cover.screen) } }.getOrNull()
        val width = cover.screen.width()
        val height = cover.screen.height()
        val layer = createLayer(width, height)
        val surface = Surface(layer)
        val canvas = surface.lockCanvas(null)
        canvas.drawColor(Color.WHITE)
        if (picture != null) {
            canvas.drawBitmap(picture, (width - picture.width) / 2f, (height - picture.height) / 2f, null)
            picture.recycle()
        } else {
            val paint = TextPaint(TextPaint.ANTI_ALIAS_FLAG).apply { textSize = width / 14f }
            val text = StaticLayout.Builder.obtain(cover.title, 0, cover.title.length, paint, width * 3 / 4)
                .setAlignment(Layout.Alignment.ALIGN_CENTER).build()
            canvas.translate(width / 8f, (height - text.height) / 2f)
            text.draw(canvas)
        }
        surface.unlockCanvasAndPost(canvas)
        surface.release()
        SurfaceControl.Transaction().setLayer(layer, Int.MAX_VALUE).apply()
        return layer
    }

    /** Android lets only the shell place a layer outside of all windows. */
    private fun createLayer(width: Int, height: Int): SurfaceControl {
        val client = flinger.call(CONNECT) { readStrongBinder() }
        return ShizukuBinderWrapper(client).call(CREATE_LAYER, {
            writeString8(LAYER_NAME)
            writeInt(width)
            writeInt(height)
            writeInt(PixelFormat.RGB_565)
            writeInt(HIDDEN or OPAQUE)
            writeStrongBinder(null)
            writeInt(1)
            writeInt(0)
        }, "android.ui.ISurfaceComposerClient") {
            val answer = this
            val parcel = Parcel.obtain()
            try {
                parcel.writeString8(LAYER_NAME)
                parcel.writeInt(width)
                parcel.writeInt(height)
                parcel.writeInt(1)
                parcel.writeStrongBinder(client)
                parcel.appendFrom(answer, 0, answer.dataSize())
                parcel.setDataPosition(0)
                SurfaceControl.CREATOR.createFromParcel(parcel).also { check(it.isValid) }
            } finally {
                parcel.recycle()
            }
        }
    }

    private fun Parcel.writeString8(text: String) {
        writeInt(text.length)
        val bytes = ByteBuffer.wrap(text.toByteArray().copyOf(text.length / 4 * 4 + 4))
        bytes.order(ByteOrder.nativeOrder())
        while (bytes.hasRemaining()) writeInt(bytes.int)
    }

    private fun IBinder.send(code: Int, write: Parcel.() -> Unit) = call(code, write) {}

    private fun <T> IBinder.call(
        code: Int,
        write: Parcel.() -> Unit = {},
        service: String = "android.ui.ISurfaceComposer",
        read: Parcel.() -> T,
    ): T {
        val data = Parcel.obtain()
        val reply = Parcel.obtain()
        try {
            data.writeInterfaceToken(service)
            data.write()
            transact(code, data, reply, 0)
            return reply.read()
        } finally {
            reply.recycle()
            data.recycle()
        }
    }

    private fun decode(book: String, image: String, screen: Rect): Bitmap {
        val bytes = ZipFile(book).use { zip -> zip.getInputStream(zip.getEntry(image)).use { it.readBytes() } }
        val source = ImageDecoder.createSource(ByteBuffer.wrap(bytes))
        return ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
            val size = info.size
            val scale = min(screen.width() / size.width.toFloat(), screen.height() / size.height.toFloat())
            decoder.setTargetSize((size.width * scale).roundToInt(), (size.height * scale).roundToInt())
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            decoder.isMutableRequired = true
        }.also(::dither)
    }

    /** The panel has only 16 greys, so each pixel hands its rounding error to its neighbours. */
    private fun dither(picture: Bitmap) {
        val row = IntArray(picture.width)
        var errors = IntArray(row.size + 2)
        var below = IntArray(row.size + 2)
        for (y in 0 until picture.height) {
            picture.getPixels(row, 0, row.size, 0, y, row.size, 1)
            for (x in row.indices) {
                val color = row[x]
                val dark = 255 - (77 * Color.red(color) + 150 * Color.green(color) + 29 * Color.blue(color) shr 8)
                val wanted = 255 - dark * Color.alpha(color) / 255 + errors[x + 1] / 16
                val grey = ((wanted + 8) / 17).coerceIn(0, 15) * 17
                row[x] = Color.rgb(grey, grey, grey)
                val error = wanted - grey
                errors[x + 2] += error * 7
                below[x] += error * 3
                below[x + 1] += error * 5
                below[x + 2] += error
            }
            picture.setPixels(row, 0, row.size, 0, y, row.size, 1)
            errors = below.also { below = errors.apply { fill(0) } }
        }
    }

    companion object {
        // The numbers of the calls below belong to this build of the firmware.
        private const val FIRMWARE = "2025-06-21_19-01_4.0.2-rel_0621_da686c4b1"
        private const val GOING_TO_SLEEP = "com.onyx.action.ONYX_SYSTEM_GOING_TO_SLEEP"
        private const val WINDOW = "onyx.action.sys.window.visibility.changed"
        private const val LAYER_NAME = "EasyReader cover"
        private const val CONNECT = 2
        private const val DISPLAY_TOKEN = 7
        private const val DISPLAY_MODE = 18
        private const val DISPLAY_IDS = 35
        private const val HOLD = 1048662
        private const val ONCE_SHOWN = 1
        private const val SHOWN = 2
        private const val NO_REFRESH = 0
        private const val REFRESH = 1
        private const val REFRESH_NEW_LAYER = 1048657
        private const val SKIP = 1048621
        private const val REPAINT = 16711700
        private const val CREATE_LAYER = 1
        private const val HIDDEN = 0x4
        private const val OPAQUE = 0x400
        private const val OFF = 0
        private const val DOZE = 1
        private const val ON = 2
        private const val READY = "ready"

        fun state() = when {
            Build.DISPLAY != FIRMWARE -> "unsupported"
            Shizuku.getBinder() == null -> "stopped"
            runCatching { Shizuku.checkSelfPermission() }.getOrNull() != PERMISSION_GRANTED -> "denied"
            else -> READY
        }

        fun allow(done: (String) -> Unit) {
            if (state() != "denied") return done(state())
            val answer = object : Shizuku.OnRequestPermissionResultListener {
                override fun onRequestPermissionResult(requestCode: Int, grantResult: Int) {
                    Shizuku.removeRequestPermissionResultListener(this)
                    done(state())
                }
            }
            Shizuku.addRequestPermissionResultListener(answer)
            // Shizuku may have stopped just now.
            runCatching { Shizuku.requestPermission(0) }.onFailure { answer.onRequestPermissionResult(0, 0) }
        }
    }
}
