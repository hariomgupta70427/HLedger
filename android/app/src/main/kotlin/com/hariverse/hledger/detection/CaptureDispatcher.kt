package com.hariverse.hledger.detection

import android.content.BroadcastReceiver
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * Gets a fresh capture in front of the user.
 *
 * With the app running, its own Dart code is nudged to read the queue. With the
 * app closed there is no Dart, and previously that meant silence until the next
 * launch. Now a bare engine is started just long enough to run the same parser
 * and post the alert.
 */
object CaptureDispatcher {
    private const val TAG = "HLedgerCapture"
    private const val CHANNEL = "hledger/headless"
    private const val TIMEOUT_MS = 20_000L

    /** Android may kill an app whose receiver is still busy after ten seconds. */
    private const val RECEIVER_BUDGET_MS = 8_000L
    private const val MAX_RUNS = 3

    private val main = Handler(Looper.getMainLooper())
    private var engine: FlutterEngine? = null
    private val waiting = mutableListOf<() -> Unit>()
    private var runs = 0

    /** [done] runs on the main thread once the alert is posted, or given up on. */
    fun dispatch(context: Context, done: () -> Unit = {}) {
        val app = context.applicationContext
        main.post {
            if (CaptureBridge.nudge()) {
                done()
                return@post
            }
            waiting += done
            if (engine == null) start(app)
        }
    }

    /**
     * As [dispatch], keeping the process alive for a broadcast. The broadcast is
     * released in time even if the engine is still working; anything left
     * unfinished stays queued for the next run.
     */
    fun dispatchFrom(receiver: BroadcastReceiver, context: Context) {
        val broadcast = receiver.goAsync()
        var released = false
        val release = {
            if (!released) {
                released = true
                broadcast.finish()
            }
        }
        main.postDelayed(release, RECEIVER_BUDGET_MS)
        dispatch(context, release)
    }

    private fun start(context: Context) {
        runs++
        try {
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(context)
            loader.ensureInitializationComplete(context, null)

            // Plugins stay unregistered: several assume an Activity and crash
            // without one, and the parser needs none of them.
            val headless = FlutterEngine(context, null, false)
            engine = headless

            MethodChannel(headless.dartExecutor.binaryMessenger, CHANNEL)
                .setMethodCallHandler { call, result ->
                    when (call.method) {
                        "pending" -> result.success(
                            CaptureStore.recentlySettled(context) + CaptureStore.drain(context),
                        )
                        "finish" -> {
                            val progressed = finish(context, call.arguments as? Map<*, *>)
                            result.success(null)
                            main.post { stop(context, retry = progressed) }
                        }
                        else -> result.notImplemented()
                    }
                }
            headless.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "captureHeadlessMain")
            )
            main.postDelayed({
                if (engine === headless) {
                    Log.w(TAG, "Headless parse timed out")
                    stop(context, retry = false)
                }
            }, TIMEOUT_MS)
        } catch (e: Exception) {
            Log.e(TAG, "Headless parse could not start", e)
            stop(context, retry = false)
        }
    }

    /** Returns whether anything in the queue was dealt with. */
    private fun finish(context: Context, plan: Map<*, *>?): Boolean {
        val handled = mutableSetOf<String>()
        // The app may have been opened, or signed out, while this run was reading.
        val unannounced = CaptureStore.drain(context)
            .filter { it["alerted"] == false }.map { it["id"] }.toSet()
        for (entry in plan?.get("announce") as? List<*> ?: emptyList<Any>()) {
            val alert = entry as? Map<*, *> ?: continue
            val id = alert["id"] as? String ?: continue
            if (id !in unannounced) continue
            AlertNotifier.post(
                context, id, alert["title"] as? String ?: "", alert["body"] as? String ?: "",
                actionable = alert["kind"] != "test",
            )
            handled += id
        }
        handled += ids(plan?.get("repeats"))
        CaptureStore.markAlerted(context, handled)
        val discarded = ids(plan?.get("discard"))
        CaptureStore.acknowledge(context, discarded)
        return handled.isNotEmpty() || discarded.isNotEmpty()
    }

    private fun ids(value: Any?): Set<String> =
        (value as? List<*>)?.filterIsInstance<String>()?.toSet() ?: emptySet()

    private fun stop(context: Context, retry: Boolean) {
        engine?.destroy()
        engine = null
        // Another alert may have landed after this run read the queue. Bounded, so
        // that a record nothing can clear does not restart the engine for ever.
        if (retry && runs < MAX_RUNS && CaptureStore.hasUnannounced(context)) {
            start(context)
            return
        }
        runs = 0
        val callbacks = waiting.toList()
        waiting.clear()
        callbacks.forEach { it() }
    }
}
