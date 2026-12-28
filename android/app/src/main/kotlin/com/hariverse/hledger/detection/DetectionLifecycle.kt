package com.hariverse.hledger.detection

import android.Manifest
import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat

/** Restores the listener after a reboot or an app update. */
class DetectionBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (DetectionHealth.hasNotificationAccess(context)) {
            NotificationCaptureService.rebind(context)
        }
        if (CaptureStore.hasUnannounced(context)) {
            CaptureDispatcher.dispatchFrom(this, context)
        }
    }
}

/** Delivers the harmless capture behind "test with the app closed". */
class SelfTestReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val now = System.currentTimeMillis()
        // Worded differently each time, or a second try would be dropped as a repost.
        val capture = Capture(CaptureSource.SELF_TEST, context.packageName, now, "", "test $now")
        if (!CaptureStore.append(context, capture)) return
        CaptureDispatcher.dispatchFrom(this, context)
    }

    companion object {
        private const val DELAY_MS = 10_000L

        fun schedule(context: Context): Boolean = try {
            context.getSystemService(AlarmManager::class.java).setAndAllowWhileIdle(
                AlarmManager.ELAPSED_REALTIME_WAKEUP,
                SystemClock.elapsedRealtime() + DELAY_MS,
                PendingIntent.getBroadcast(
                    context, 0, Intent(context, SelfTestReceiver::class.java),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                ),
            )
            true
        } catch (e: Exception) {
            Log.e("HLedgerCapture", "Self test could not be scheduled", e)
            false
        }
    }
}

/** What stands between a payment and an alert when the app is closed. */
object DetectionHealth {
    private const val TAG = "HLedgerCapture"

    /**
     * Vendor screens that decide whether a closed app may start. Undocumented and
     * they move between versions, so each is tried and the app's own settings
     * page is the fallback.
     */
    private val autostartScreens = listOf(
        "com.vivo.permissionmanager" to
            "com.vivo.permissionmanager.activity.BgStartUpManagerActivity",
        "com.iqoo.secure" to "com.iqoo.secure.ui.phoneoptimize.BgStartUpManager",
        "com.miui.securitycenter" to
            "com.miui.permcenter.autostart.AutoStartManagementActivity",
        "com.coloros.safecenter" to
            "com.coloros.safecenter.startupapp.StartupAppListActivity",
        "com.oplus.safecenter" to
            "com.oplus.safecenter.startupapp.StartupAppListActivity",
        "com.oneplus.security" to
            "com.oneplus.security.chainlaunch.view.ChainLaunchAppListActivity",
        "com.huawei.systemmanager" to
            "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
    )

    private val restrictiveMakers =
        setOf("vivo", "iqoo", "xiaomi", "redmi", "poco", "oppo", "realme", "oneplus", "huawei", "honor")

    fun hasNotificationAccess(context: Context): Boolean =
        NotificationManagerCompat.getEnabledListenerPackages(context).contains(context.packageName)

    fun read(context: Context): Map<String, Any> = mapOf(
        "notificationAccess" to hasNotificationAccess(context),
        "listenerConnected" to NotificationCaptureService.isConnected,
        "smsAccess" to (ContextCompat.checkSelfPermission(context, Manifest.permission.RECEIVE_SMS)
            == PackageManager.PERMISSION_GRANTED),
        "canPostAlerts" to AlertNotifier.canPost(context),
        "batteryUnrestricted" to context.getSystemService(PowerManager::class.java)
            .isIgnoringBatteryOptimizations(context.packageName),
        "hasAutostartSetting" to (Build.MANUFACTURER.lowercase() in restrictiveMakers),
        "lastCaptureAt" to CaptureStore.lastCaptureAt(context),
    )

    /** On Android 11+ this app's own entry can be opened directly. */
    fun openNotificationAccess(context: Context) {
        val intents = mutableListOf<Intent>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            intents += Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS).putExtra(
                Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME,
                NotificationCaptureService.component(context).flattenToString(),
            )
        }
        intents += Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
        openFirst(context, intents)
    }

    /**
     * The list, not the one-tap dialog. The dialog needs a permission that Play
     * reserves for a few categories of app, and this is not one of them.
     */
    fun openBattery(context: Context) = openFirst(
        context,
        listOf(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS), appDetails(context)),
    )

    fun openAutostart(context: Context) = openFirst(
        context,
        autostartScreens.map { (pkg, cls) -> Intent().setComponent(ComponentName(pkg, cls)) } +
            appDetails(context),
    )

    private fun appDetails(context: Context) = Intent(
        Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${context.packageName}"),
    )

    private fun openFirst(context: Context, intents: List<Intent>) {
        for (intent in intents) {
            try {
                context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return
            } catch (e: Exception) {
                Log.i(TAG, "Not available here: ${intent.component ?: intent.action}")
            }
        }
    }
}
