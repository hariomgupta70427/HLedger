package com.hariverse.hledger.detection

import android.app.Notification
import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log

/**
 * Captures payment-app alerts and writes each one to disk as it arrives.
 *
 * Android keeps this service bound long after the UI is gone, so nothing here
 * may assume a Flutter engine exists.
 */
class NotificationCaptureService : NotificationListenerService() {

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        if (capture(sbn)) CaptureDispatcher.dispatch(applicationContext)
    }

    private fun capture(sbn: StatusBarNotification): Boolean {
        // Checked before anything is read. This service can see every
        // notification on the device, and a private message must not be opened.
        if (!TransactionSources.isTrusted(sbn.packageName)) return false

        val notification = sbn.notification ?: return false
        if (notification.flags and Notification.FLAG_ONGOING_EVENT != 0) return false
        if (isRedundantSummary(sbn)) return false

        val extras = notification.extras ?: return false
        val title = (extras.getCharSequence(Notification.EXTRA_TITLE_BIG)
            ?: extras.getCharSequence(Notification.EXTRA_TITLE))?.toString().orEmpty()
        val body = listOfNotNull(
            extras.getCharSequence(Notification.EXTRA_BIG_TEXT),
            extras.getCharSequence(Notification.EXTRA_TEXT),
            extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)?.joinToString("\n"),
        ).map { it.toString() }.maxByOrNull { it.length }.orEmpty()

        // An alert without a figure cannot be a transaction, so it is not kept.
        if (!MoneyText.mentionsMoney("$title $body")) return false

        return CaptureStore.append(
            applicationContext,
            Capture(CaptureSource.NOTIFICATION, sbn.packageName, sbn.postTime, title, body),
        )
    }

    /**
     * A group summary repeats its children, but some apps post only the summary.
     * Skipping every summary lost those alerts altogether.
     */
    private fun isRedundantSummary(sbn: StatusBarNotification): Boolean {
        if (sbn.notification.flags and Notification.FLAG_GROUP_SUMMARY == 0) return false
        return try {
            activeNotifications.orEmpty().any { it.key != sbn.key && it.groupKey == sbn.groupKey }
        } catch (e: Exception) {
            true
        }
    }

    /** Picks up anything posted while the service was unbound. */
    override fun onListenerConnected() {
        isConnected = true
        val missed = try {
            activeNotifications.orEmpty().count(::capture)
        } catch (e: Exception) {
            Log.w(TAG, "Could not read active notifications", e)
            0
        }
        if (missed > 0) CaptureDispatcher.dispatch(applicationContext)
    }

    override fun onListenerDisconnected() {
        isConnected = false
        rebind(this)
    }

    override fun onDestroy() {
        isConnected = false
        super.onDestroy()
    }

    companion object {
        private const val TAG = "HLedgerCapture"

        @Volatile
        var isConnected = false
            private set

        fun component(context: Context) =
            ComponentName(context, NotificationCaptureService::class.java)

        /** Android does not always restore the binding after an update or a kill. */
        fun rebind(context: Context) {
            if (isConnected || Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return
            try {
                requestRebind(component(context))
            } catch (e: Exception) {
                Log.w(TAG, "Rebind request failed", e)
            }
        }
    }
}
