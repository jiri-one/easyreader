package one.jiri.easyreader

import android.content.ActivityNotFoundException
import android.content.ContentProviderClient
import android.content.Context
import android.content.Intent
import android.os.RemoteException
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import org.json.JSONObject

class EasyDictChannel(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "easyreader/easydict")
    private val resolver = context.contentResolver
    private val workers = Executors.newCachedThreadPool()
    private var reading = false
    private var warm: ContentProviderClient? = null

    init {
        channel.setMethodCallHandler(::handle)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "reading" -> {
                setReading(call.arguments == true)
                result.success(null)
            }
            "openWord", "openTranslator" -> {
                val text = call.arguments as String
                val intent = if (call.method == "openWord") {
                    Intent(Intent.ACTION_PROCESS_TEXT)
                        .setType("text/plain")
                        .putExtra(Intent.EXTRA_PROCESS_TEXT, text)
                        .putExtra(Intent.EXTRA_PROCESS_TEXT_READONLY, true)
                } else {
                    Intent("one.jiri.easydict.action.TRANSLATE")
                        .putExtra(Intent.EXTRA_TEXT, text)
                }
                try {
                    context.startActivity(intent.setPackage("one.jiri.easydict"))
                    result.success(null)
                } catch (_: ActivityNotFoundException) {
                    result.error("not_installed", null, null)
                }
            }
            "lookup", "translate", "cancel", "status" -> workers.execute {
                try {
                    request(call, result)
                } catch (e: Exception) {
                    result.error("failed", e.message, null)
                }
            }
            else -> result.notImplemented()
        }
    }

    @Synchronized
    private fun setReading(active: Boolean) {
        if (reading == active) return
        reading = active
        if (active) {
            workers.execute {
                runCatching { acquire()?.let(::release) }
            }
        } else {
            warm?.let { workers.execute { it.close() } }
            warm = null
        }
    }

    // ContentProviderClient isn't thread safe. Lend it to one request at a time.
    private fun acquire(): ContentProviderClient? =
        synchronized(this) { warm.also { warm = null } }
            ?: resolver.acquireUnstableContentProviderClient("one.jiri.easydict.api")

    @Synchronized
    private fun release(client: ContentProviderClient) {
        if (reading && warm == null) warm = client else client.close()
    }

    private fun request(call: MethodCall, result: MethodChannel.Result) {
        repeat(2) { attempt ->
            val client = acquire() ?: return result.error("not_installed", null, null)
            val reply = try {
                client.call(call.method, call.arguments as String, null)
            } catch (e: RemoteException) {
                client.close()
                if (attempt == 0) return@repeat
                throw e
            } catch (e: Exception) {
                client.close()
                throw e
            }
            release(client)
            val error = reply?.getString("error")
            val data = reply?.getString("result")
            when {
                error != null -> {
                    val json = JSONObject(error)
                    result.error(json.getString("code"), json.optString("message"), null)
                }
                data != null -> result.success(data)
                else -> result.error("not_installed", null, null)
            }
            return
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        setReading(false)
        workers.shutdown()
    }
}
