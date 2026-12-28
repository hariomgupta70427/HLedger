package com.hariverse.hledger

import android.content.Intent
import android.os.Bundle
import com.hariverse.hledger.detection.AlertNotifier
import com.hariverse.hledger.detection.CaptureBridge
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // A recreated Activity keeps its original intent, so only a real launch
        // counts as a tap on the alert.
        if (savedInstanceState == null) noteAlertTap(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        noteAlertTap(intent)
    }

    private fun noteAlertTap(intent: Intent?) {
        if (intent?.getBooleanExtra(AlertNotifier.EXTRA_OPEN_INBOX, false) == true) {
            intent.removeExtra(AlertNotifier.EXTRA_OPEN_INBOX)
            CaptureBridge.requestInbox()
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // The application context: the capture layer outlives this Activity.
        CaptureBridge.register(applicationContext, flutterEngine)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        CaptureBridge.unregister()
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
