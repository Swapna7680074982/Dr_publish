package com.azista.dr_publish

import android.app.Activity
import android.os.Bundle

class HomeLauncherActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        forwardToMain()
    }

    override fun onNewIntent(intent: android.content.Intent?) {
        super.onNewIntent(intent)
        forwardToMain()
    }

    private fun forwardToMain() {
        // Use startActivity directly instead of appTask.moveToFront(), which Android 10 can
        // silently suppress with "Move to front request stopped". MainActivity is singleTask,
        // so this brings the existing task forward without creating duplicates.
        startActivity(BootReceiver.buildMainIntent(this))
        finish()
        @Suppress("DEPRECATION")
        overridePendingTransition(0, 0)
    }
}
