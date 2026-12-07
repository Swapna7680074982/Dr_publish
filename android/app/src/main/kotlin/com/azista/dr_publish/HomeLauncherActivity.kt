package com.azista.dr_publish

import android.app.Activity
import android.content.Intent
import android.os.Bundle

class HomeLauncherActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        forwardToMain()
    }

    override fun onNewIntent(intent: Intent?) {
        super.onNewIntent(intent)
        forwardToMain()
    }

    private fun forwardToMain() {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
            )
        }
        startActivity(launchIntent)
        finish()
        @Suppress("DEPRECATION")
        overridePendingTransition(0, 0)
    }
}
