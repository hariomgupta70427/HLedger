package com.hariverse.hledger

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import com.hariverse.hledger.detection.CaptureBridge

/**
 * Receives a payment message from another app's Share or text menu and hands it
 * to the running app. Separate from [MainActivity], which would otherwise be
 * started a second time inside the app that shared.
 */
class ShareActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val text = when (intent?.action) {
            Intent.ACTION_SEND -> intent.getCharSequenceExtra(Intent.EXTRA_TEXT)
            Intent.ACTION_PROCESS_TEXT -> intent.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)
            else -> null
        }
        CaptureBridge.offerShared(text?.toString())
        startActivity(
            Intent(this, MainActivity::class.java).addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP,
            ),
        )
        finish()
    }
}
