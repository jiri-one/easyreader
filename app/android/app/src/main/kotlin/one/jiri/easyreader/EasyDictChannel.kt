package one.jiri.easyreader

import android.content.ActivityNotFoundException
import android.content.ContentProviderClient
import android.content.Context
import android.content.Intent
import android.os.RemoteException
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.CountDownLatch
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import org.json.JSONObject

class EasyDictChannel(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "easyreader/easydict")
    private val resolver = context.contentResolver
    private val queries = worker()
    private val translations = worker()
    private val cancellations = worker()
    private var latest: Translation? = null
    private var lastCancelledId: String? = null
    private var reading = false
    private var warm: ContentProviderClient? = null

    private class Translation(val id: String) {
        @Volatile var cancelled = false
        @Volatile var sending = false
        val finished = CountDownLatch(1)
    }

    private fun worker() = ThreadPoolExecutor(
        1, 1, 30, TimeUnit.SECONDS, ArrayBlockingQueue(4)
    ).apply { allowCoreThreadTimeOut(true) }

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
            "lookup", "status" -> submit(queries, result) { request(call, result, it) }
            "translate" -> {
                val id = JSONObject(call.arguments as String).getString("request")
                if (id == lastCancelledId) return result.error("cancelled", null, null)
                val job = Translation(id)
                latest = job
                submit(translations, result) { deadline ->
                    try {
                        request(call, result, deadline, job)
                    } finally {
                        job.finished.countDown()
                    }
                }
            }
            "cancel" -> {
                val params = call.arguments as String
                lastCancelledId = JSONObject(params).getString("request")
                val job = latest?.takeIf { it.id == lastCancelledId } ?: return result.success("{}")
                job.cancelled = true
                if (!job.sending) return result.success("{}")
                submit(cancellations, result) { deadline ->
                    cancel(job, params, deadline)
                    result.success("{}")
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun submit(worker: ThreadPoolExecutor, result: MethodChannel.Result, run: (Long) -> Unit) {
        val deadline = SystemClock.elapsedRealtime() + if (worker == translations) 60_000 else 5_000
        try {
            worker.execute {
                try {
                    run(deadline)
                } catch (e: Exception) {
                    result.error("failed", e.message, null)
                }
            }
        } catch (_: RejectedExecutionException) {
            result.error("failed", "EasyDict is busy", null)
        }
    }

    private fun cancel(job: Translation, params: String, deadline: Long) {
        if (job.finished.count == 0L || SystemClock.elapsedRealtime() >= deadline) return
        val client = acquire() ?: return
        try {
            // EasyDict can receive cancel before the translation reaches its queue.
            var wait = 50L
            while (job.finished.count > 0 && SystemClock.elapsedRealtime() < deadline) {
                client.call("cancel", params, null)
                val remaining = deadline - SystemClock.elapsedRealtime()
                if (job.finished.await(minOf(wait, remaining), TimeUnit.MILLISECONDS)) break
                wait = minOf(wait * 2, 1000)
            }
        } finally {
            client.close()
        }
    }

    private fun setReading(active: Boolean) {
        val client = synchronized(this) {
            if (reading == active) return
            reading = active
            if (active) null else warm.also { warm = null } ?: return
        }
        try {
            queries.execute {
                if (client != null) client.close()
                else runCatching { acquire()?.let(::release) }
            }
        } catch (_: RejectedExecutionException) {
            client?.close()
        }
    }

    // A ContentProviderClient cannot serve concurrent calls.
    private fun acquire(): ContentProviderClient? =
        synchronized(this) { warm.also { warm = null } }
            ?: resolver.acquireUnstableContentProviderClient("one.jiri.easydict.api")

    private fun release(client: ContentProviderClient) {
        synchronized(this) {
            if (reading && warm == null) {
                warm = client
                return
            }
        }
        client.close()
    }

    private fun request(
        call: MethodCall, result: MethodChannel.Result, deadline: Long, job: Translation? = null
    ) {
        fun stopped(): Boolean {
            val reason = when {
                job?.cancelled == true -> "cancelled"
                SystemClock.elapsedRealtime() >= deadline -> "failed"
                else -> return false
            }
            result.error(reason, null, null)
            return true
        }

        repeat(2) { attempt ->
            if (stopped()) return
            val client = acquire() ?: return result.error("not_installed", null, null)
            job?.sending = true
            if (stopped()) {
                release(client)
                return
            }
            val reply = try {
                client.call(call.method, call.arguments as String, null)
            } catch (e: Exception) {
                client.close()
                if (attempt == 0 && e is RemoteException) return@repeat
                throw e
            }
            if (stopped()) return client.close()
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
        latest?.cancelled = true
        setReading(false)
        queries.shutdown()
        translations.shutdown()
        cancellations.shutdown()
    }
}
