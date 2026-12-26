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
        BootReceiver.moveExistingTaskToFront(this)
        startActivity(BootReceiver.buildMainIntent(this))
        finish()
        @Suppress("DEPRECATION")
        overridePendingTransition(0, 0)
    }
}
