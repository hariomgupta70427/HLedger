package com.hariverse.hledger.detection

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import com.hariverse.hledger.MainActivity
import com.hariverse.hledger.R

/** Posts the "spent / received" alert, with buttons that work without opening the app. */
object AlertNotifier {
    const val EXTRA_OPEN_INBOX = "hledger.open_inbox"
    private const val CHANNEL = "hledger_txn_detected"
    private const val TAG = "HLedgerCapture"
    private const val PEACOCK = 0xFF006A5E.toInt()

    fun canPost(context: Context): Boolean =
        NotificationManagerCompat.from(context).areNotificationsEnabled()

    /** [actionable] is false for the self test, which has nothing to add. */
    fun post(context: Context, id: String, title: String, body: String, actionable: Boolean) {
        val alert = builder(context)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setContentIntent(openInbox(context, id))
            .setAutoCancel(true)
        if (actionable) {
            alert.addAction(0, "Add", action(context, id, title, AlertActionReceiver.ADD))
                .addAction(0, "Ignore", action(context, id, title, AlertActionReceiver.IGNORE))
        }
        show(context, id, alert)
    }

    /** Replaces the alert with a short, silent acknowledgement of the button. */
    fun confirm(context: Context, id: String, title: String) {
        show(
            context, id,
            builder(context)
                .setContentTitle("Adding $title")
                .setContentText("It will be in your ledger when you next open HLedger.")
                .setSilent(true)
                .setTimeoutAfter(4_000),
        )
    }

    fun cancel(context: Context, id: String) =
        NotificationManagerCompat.from(context).cancel(id.hashCode())

    private fun builder(context: Context) = NotificationCompat.Builder(context, CHANNEL)
        .setSmallIcon(R.drawable.ic_stat_hledger)
        .setColor(PEACOCK)

    private fun show(context: Context, id: String, alert: NotificationCompat.Builder) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.getSystemService(NotificationManager::class.java)
                .createNotificationChannel(
                    NotificationChannel(
                        CHANNEL, "Transaction alerts", NotificationManager.IMPORTANCE_HIGH,
                    ).apply { description = "A payment was spotted and can be added" }
                )
        }
        try {
            NotificationManagerCompat.from(context).notify(id.hashCode(), alert.build())
        } catch (e: SecurityException) {
            Log.w(TAG, "Notifications are not allowed", e)
        }
    }

    private fun openInbox(context: Context, id: String): PendingIntent =
        PendingIntent.getActivity(
            context, id.hashCode(),
            Intent(context, MainActivity::class.java)
                .putExtra(EXTRA_OPEN_INBOX, true)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    private fun action(context: Context, id: String, title: String, decision: String): PendingIntent =
        PendingIntent.getBroadcast(
            context, "$id$decision".hashCode(),
            Intent(context, AlertActionReceiver::class.java)
                .setAction(decision)
                .putExtra(AlertActionReceiver.ID, id)
                .putExtra(AlertActionReceiver.TITLE, title),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
}

class AlertActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getStringExtra(ID) ?: return
        val decision = intent.action ?: return
        CaptureStore.decide(context, id, decision)
        if (CaptureBridge.nudge() || decision == IGNORE) {
            AlertNotifier.cancel(context, id)
        } else {
            AlertNotifier.confirm(context, id, intent.getStringExtra(TITLE).orEmpty())
        }
    }

    companion object {
        const val ADD = "add"
        const val IGNORE = "ignore"
        const val ID = "id"
        const val TITLE = "title"
    }
}
