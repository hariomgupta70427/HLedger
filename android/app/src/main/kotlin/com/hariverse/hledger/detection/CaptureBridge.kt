package com.hariverse.hledger.detection

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/** The only way the app's Dart code talks to the capture layer. */
object CaptureBridge {
    private const val METHOD_CHANNEL = "hledger/notification_capture"
    private const val EVENT_CHANNEL = "hledger/notification_capture/events"

    private var events: EventChannel.EventSink? = null
    private var inboxRequested = false
    private var sharedText: String? = null

    /** Any app can send text here, and a payment message is never this long. */
    private const val MAX_SHARED = 2_000
    private val main = Handler(Looper.getMainLooper())
    private val background = Executors.newSingleThreadExecutor()

    fun register(context: Context, engine: FlutterEngine) {
        val messenger = engine.dartExecutor.binaryMessenger
        MethodChannel(messenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result -> handle(context, call, result) }
        EventChannel(messenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, sink: EventChannel.EventSink?) {
                    events = sink
                }

                override fun onCancel(arguments: Any?) {
                    events = null
                }
            })
    }

    /**
     * Must be called when the Activity's engine goes away. Pressing back destroys
     * it without cancelling the stream, and signalling that dead engine was one
     * reason alerts went quiet until the next launch.
     */
    fun unregister() {
        events = null
    }

    /** Tells the running app to read the queue. False when nothing is running. */
    fun nudge(): Boolean {
        val sink = events ?: return false
        main.post { sink.success(true) }
        return true
    }

    fun requestInbox() {
        inboxRequested = true
        nudge()
    }

    /** Kept in memory only, until the app reads it once. */
    fun offerShared(text: String?) {
        sharedText = text?.trim()?.take(MAX_SHARED)?.ifEmpty { null }
    }

    private fun handle(context: Context, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isPermissionGranted" -> result.success(DetectionHealth.hasNotificationAccess(context))
            "health" -> result.success(DetectionHealth.read(context))
            "drain" -> result.success(CaptureStore.drain(context))
            "decisions" -> result.success(CaptureStore.decisions(context))
            "scheduleSelfTest" -> result.success(SelfTestReceiver.schedule(context))
            "takeInboxLaunch" -> {
                result.success(inboxRequested)
                inboxRequested = false
            }
            "takeSharedText" -> {
                result.success(sharedText)
                sharedText = null
            }
            "smsHistory" -> {
                val since = call.argument<Number>("since")?.toLong() ?: 0L
                background.execute {
                    val messages = SmsHistory.read(context, since)
                    main.post { result.success(messages) }
                }
            }
            else -> {
                when (call.method) {
                    "openPermissionSettings" -> DetectionHealth.openNotificationAccess(context)
                    "openBatterySettings" -> DetectionHealth.openBattery(context)
                    "openAutostartSettings" -> DetectionHealth.openAutostart(context)
                    "ensureListening" ->
                        if (DetectionHealth.hasNotificationAccess(context)) {
                            NotificationCaptureService.rebind(context)
                        }
                    "startSession" -> CaptureStore.startSession(context)
                    "endSession" -> {
                        sharedText = null
                        CaptureStore.endSession(
                            context, erase = call.argument<Boolean>("erase") ?: false,
                        )
                    }
                    "cancelAlerts" -> ids(call).forEach { AlertNotifier.cancel(context, it) }
                    "acknowledge" -> CaptureStore.acknowledge(context, ids(call))
                    "clearDecisions" -> CaptureStore.clearDecisions(context, ids(call))
                    "postAlert" -> AlertNotifier.post(
                        context,
                        call.argument<String>("id").orEmpty(),
                        call.argument<String>("title").orEmpty(),
                        call.argument<String>("body").orEmpty(),
                        actionable = call.argument<Boolean>("actionable") ?: true,
                    )
                    else -> return result.notImplemented()
                }
                result.success(null)
            }
        }
    }

    private fun ids(call: MethodCall): Set<String> =
        call.argument<List<String>>("ids").orEmpty().toSet()
}
