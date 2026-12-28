package com.hariverse.hledger.detection

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import android.util.Log

/**
 * Cheap checks made before a message is stored at all, so that personal texts
 * never reach the queue. Whether a message is really a transaction is decided
 * by the Dart parser.
 */
object MoneyText {
    private val currency = Regex(
        "(?:\\brs\\b|\\bamt\\b|\\brs[.:]?\\s?\\d|\\binr\\b|₹|\\binr\\d|(?:debited|credited)\\s+(?:by|with|for)\\s+\\d)",
        RegexOption.IGNORE_CASE,
    )
    private val header = Regex("[A-Za-z]{3,}")

    /**
     * A message that hands over a one-time password, which often names an amount
     * too. "Never share your OTP" at the end of a real alert does not match.
     */
    private val passcode = Regex(
        "\\b(?:otp|one[\\s-]?time\\s*pass(?:word|code))\\s*(?:is|:|-|no\\.?|code)?\\s*\\d{4,8}\\b" +
            "|(?<!\\b(?:share|disclose|reveal|give|ask)\\b[^.]{0,30})" +
            "\\b(?:otp|one[\\s-]?time\\s*pass(?:word|code))\\s*(?:for|to)\\b" +
            "|\\b\\d{4,8}\\s+(?:is|as)\\b[^.]{0,40}\\b(?:otp|one[\\s-]?time|password|passcode)\\b",
        RegexOption.IGNORE_CASE,
    )

    fun mentionsMoney(text: String) =
        currency.containsMatchIn(text) && !passcode.containsMatchIn(text)

    /** Banks text from a name such as VM-HDFCBK-S; people text from a number. */
    fun isInstitution(sender: String?) = sender != null && header.containsMatchIn(sender)
}

/** Receives bank SMS whether or not the app is running. */
class SmsCaptureReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return

        val stored = Telephony.Sms.Intents.getMessagesFromIntent(intent).orEmpty()
            .filterNotNull()
            .groupBy { it.originatingAddress }
            .count { (sender, parts) ->
                // Long messages arrive in parts that split mid-word.
                val body = parts.joinToString("") { it.messageBody.orEmpty() }
                MoneyText.isInstitution(sender) && MoneyText.mentionsMoney(body) &&
                    CaptureStore.append(
                        context,
                        Capture(
                            CaptureSource.SMS, sender!!, System.currentTimeMillis(), "", body,
                        ),
                    )
            }
        if (stored == 0) return

        CaptureDispatcher.dispatchFrom(this, context)
    }
}

/** Bank SMS already on the phone, for building a history on day one. */
object SmsHistory {
    private const val LIMIT = 4_000

    fun read(context: Context, since: Long): List<Map<String, Any>> {
        val found = mutableListOf<Map<String, Any>>()
        val columns = arrayOf(
            Telephony.Sms._ID, Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE,
        )
        try {
            context.contentResolver.query(
                Telephony.Sms.Inbox.CONTENT_URI, columns,
                "${Telephony.Sms.DATE} > ?", arrayOf(since.toString()),
                "${Telephony.Sms.DATE} DESC",
            )?.use { row ->
                while (row.moveToNext() && found.size < LIMIT) {
                    val sender = row.getString(1)
                    val body = row.getString(2).orEmpty()
                    if (!MoneyText.isInstitution(sender) || !MoneyText.mentionsMoney(body)) continue
                    found += mapOf(
                        "id" to "sms${row.getLong(0)}",
                        "source" to CaptureSource.SMS.wire,
                        "origin" to sender,
                        "postedAt" to row.getLong(3),
                        "title" to "",
                        "body" to body,
                        "alerted" to true,
                    )
                }
            }
        } catch (e: Exception) {
            Log.e("HLedgerCapture", "SMS history unavailable", e)
        }
        return found
    }
}
