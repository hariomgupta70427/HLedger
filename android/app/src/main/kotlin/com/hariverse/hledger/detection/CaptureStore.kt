package com.hariverse.hledger.detection

import android.content.Context
import android.content.SharedPreferences
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

enum class CaptureSource(val wire: String) {
    NOTIFICATION("notification"),
    SMS("sms"),
    SELF_TEST("test"),
}

/** One captured alert, exactly as its sender worded it. */
data class Capture(
    val source: CaptureSource,
    /** Package name for a notification, sender header for an SMS. */
    val origin: String,
    val postedAt: Long,
    val title: String,
    val body: String,
)

/**
 * Disk-backed queue of captured alerts.
 *
 * Written by components that routinely run with no Flutter engine and can be
 * killed between any two alerts, so every write is committed synchronously.
 * Records leave only once Dart confirms it stored them; clearing on read would
 * lose the queue whenever the app died mid-way, or nobody had signed in yet.
 */
object CaptureStore {
    private const val FILE = "hledger_notification_capture"
    private const val KEY_QUEUE = "queue"
    private const val KEY_SEEN = "seen"
    private const val KEY_DECISIONS = "decisions"
    private const val KEY_LAST = "last_capture_at"
    private const val KEY_SETTLED = "settled"
    private const val KEY_SIGNED_IN = "signed_in"

    /** App names that earlier versions noted. No longer kept. */
    private const val KEY_LEGACY_SKIPPED = "skipped_sources"
    private const val MAX_QUEUE = 300
    private const val MAX_SEEN = 300
    private const val TAG = "HLedgerCapture"

    /** An app updating its own notification re-posts the same words within this. */
    private const val REPOST_WINDOW_MS = 2 * 60 * 1000L

    /** A little over the longest gap at which two alerts count as one payment. */
    private const val SETTLED_WINDOW_MS = 12 * 60 * 1000L

    private val lock = Any()

    private fun prefs(context: Context): SharedPreferences =
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE)

    /** Queues [capture]; returns whether it was new. */
    fun append(context: Context, capture: Capture): Boolean = synchronized(lock) {
        try {
            val store = prefs(context)
            // Missing means an update from a version without this flag, where
            // the user is most likely signed in.
            if (!store.getBoolean(KEY_SIGNED_IN, true)) return false
            val seen = array(store, KEY_SEEN)
            val print = listOf(capture.origin, capture.title, capture.body)
                .joinToString("\u0000").hashCode()

            // Remembered beyond the queue's own lifetime: when the listener
            // reconnects it re-reads notifications still on screen, most of
            // which were captured and acknowledged long ago.
            for (i in 0 until seen.length()) {
                val entry = seen.optJSONArray(i) ?: continue
                val gap = kotlin.math.abs(entry.optLong(1) - capture.postedAt)
                if (entry.optInt(0) == print && gap < REPOST_WINDOW_MS) return false
            }
            seen.put(JSONArray().put(print).put(capture.postedAt))
            while (seen.length() > MAX_SEEN) seen.remove(0)

            val queue = array(store, KEY_QUEUE)
            queue.put(
                JSONObject()
                    .put("id", UUID.randomUUID().toString())
                    .put("source", capture.source.wire)
                    .put("origin", capture.origin)
                    .put("postedAt", capture.postedAt)
                    .put("title", capture.title)
                    .put("body", capture.body)
                    .put("alerted", false)
            )
            while (queue.length() > MAX_QUEUE) queue.remove(0)

            store.edit()
                .putString(KEY_QUEUE, queue.toString())
                .putString(KEY_SEEN, seen.toString())
                .putLong(KEY_LAST, System.currentTimeMillis())
                .commit()
        } catch (e: Exception) {
            Log.e(TAG, "Capture write failed", e)
            false
        }
    }

    fun startSession(context: Context): Unit = synchronized(lock) {
        prefs(context).edit()
            .putBoolean(KEY_SIGNED_IN, true)
            .remove(KEY_LEGACY_SKIPPED)
            .commit()
    }

    /**
     * Stops capture until someone signs in. With [erase], also drops what is
     * waiting: it belongs to the account that just left, and would otherwise be
     * filed under the next person to use this phone.
     */
    fun endSession(context: Context, erase: Boolean): Unit = synchronized(lock) {
        val edit = prefs(context).edit().putBoolean(KEY_SIGNED_IN, false)
        if (erase) {
            drain(context).forEach { AlertNotifier.cancel(context, it["id"] as String) }
            edit.remove(KEY_QUEUE).remove(KEY_SETTLED).remove(KEY_DECISIONS).remove(KEY_SEEN)
                .remove(KEY_LAST).remove(KEY_LEGACY_SKIPPED)
        }
        edit.commit()
    }

    /** Records from before ids existed carry only the system key. */
    private fun idOf(record: JSONObject): String =
        record.optString("id", record.optString("key"))

    /** Everything queued. Does not remove; see [acknowledge]. */
    fun drain(context: Context): List<Map<String, Any>> = synchronized(lock) {
        forgetSettled(context)
        records(array(prefs(context), KEY_QUEUE))
    }

    /** The text of a payment already dealt with is not kept past its window. */
    private fun forgetSettled(context: Context) {
        val store = prefs(context)
        val settled = array(store, KEY_SETTLED)
        val kept = recent(settled)
        if (kept.length() < settled.length()) {
            store.edit().putString(KEY_SETTLED, kept.toString()).commit()
        }
    }

    /**
     * What the app has taken over in the last few minutes, marked as announced.
     * The bank's SMS often follows the payment app's alert, and a closed app
     * would announce that payment again without knowing about the first.
     */
    fun recentlySettled(context: Context): List<Map<String, Any>> = synchronized(lock) {
        records(recent(array(prefs(context), KEY_SETTLED)))
    }

    private fun recent(settled: JSONArray): JSONArray {
        val cutoff = System.currentTimeMillis() - SETTLED_WINDOW_MS
        val kept = JSONArray()
        for (i in 0 until settled.length()) {
            settled.optJSONObject(i)?.takeIf { it.optLong("postedAt") > cutoff }?.let(kept::put)
        }
        return kept
    }

    private fun records(from: JSONArray): List<Map<String, Any>> =
        (0 until from.length()).mapNotNull { from.optJSONObject(it) }.map {
            mapOf(
                "id" to idOf(it),
                "source" to it.optString("source", CaptureSource.NOTIFICATION.wire),
                "origin" to it.optString("origin", it.optString("package")),
                "postedAt" to it.optLong("postedAt"),
                "title" to it.optString("title"),
                "body" to it.optString("body"),
                "alerted" to it.optBoolean("alerted"),
            )
        }

    fun acknowledge(context: Context, ids: Set<String>): Unit = synchronized(lock) {
        val settled = recent(array(prefs(context), KEY_SETTLED))
        rewriteQueue(context) {
            if (idOf(it) !in ids) return@rewriteQueue it
            settled.put(it.put("alerted", true))
            null
        }
        prefs(context).edit().putString(KEY_SETTLED, recent(settled).toString()).commit()
    }

    fun markAlerted(context: Context, ids: Set<String>) = rewriteQueue(context) {
        if (idOf(it) in ids) it.put("alerted", true) else it
    }

    fun hasUnannounced(context: Context): Boolean =
        drain(context).any { it["alerted"] == false }

    fun lastCaptureAt(context: Context): Long = prefs(context).getLong(KEY_LAST, 0)

    /** Remembers a button pressed on an alert until Dart can act on it. */
    fun decide(context: Context, id: String, decision: String): Unit = synchronized(lock) {
        val store = prefs(context)
        val all = JSONObject(store.getString(KEY_DECISIONS, null) ?: "{}")
        store.edit().putString(KEY_DECISIONS, all.put(id, decision).toString()).commit()
    }

    fun decisions(context: Context): Map<String, String> = synchronized(lock) {
        val all = JSONObject(prefs(context).getString(KEY_DECISIONS, null) ?: "{}")
        all.keys().asSequence().associateWith { all.optString(it) }
    }

    fun clearDecisions(context: Context, ids: Set<String>): Unit = synchronized(lock) {
        val store = prefs(context)
        val all = JSONObject(store.getString(KEY_DECISIONS, null) ?: "{}")
        ids.forEach(all::remove)
        store.edit().putString(KEY_DECISIONS, all.toString()).commit()
    }

    private fun rewriteQueue(context: Context, transform: (JSONObject) -> JSONObject?) {
        synchronized(lock) {
            val store = prefs(context)
            val queue = array(store, KEY_QUEUE)
            val kept = JSONArray()
            for (i in 0 until queue.length()) {
                queue.optJSONObject(i)?.let(transform)?.let(kept::put)
            }
            store.edit().putString(KEY_QUEUE, kept.toString()).commit()
        }
    }

    private fun array(store: SharedPreferences, key: String): JSONArray = try {
        JSONArray(store.getString(key, null) ?: "[]")
    } catch (e: Exception) {
        Log.e(TAG, "$key corrupt, starting over", e)
        JSONArray()
    }
}
