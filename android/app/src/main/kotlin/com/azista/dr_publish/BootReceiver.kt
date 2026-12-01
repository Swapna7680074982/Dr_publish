package com.azista.dr_publish

import android.app.ActivityOptions
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import java.util.concurrent.Executors

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        val shouldStart =
            action == Intent.ACTION_BOOT_COMPLETED ||
                action == Intent.ACTION_LOCKED_BOOT_COMPLETED ||
                action == Intent.ACTION_MY_PACKAGE_REPLACED ||
                action == Intent.ACTION_POWER_CONNECTED ||
                action == Intent.ACTION_POWER_DISCONNECTED ||
                action == Intent.ACTION_USER_UNLOCKED ||
                action == "android.intent.action.QUICKBOOT_POWERON" ||
                action == "com.htc.intent.action.QUICKBOOT_POWERON"
        if (!shouldStart) return

        // Keep 1-minute background heartbeat active if configured
        if (HeartbeatHelper.hasCredentials(context) || HeartbeatHelper.isEnabled(context)) {
            HeartbeatHelper.startPersistentHeartbeat(context)
            val pendingResult = goAsync()
            Executors.newSingleThreadExecutor().execute {
                try {
                    HeartbeatHelper.executeHeartbeatNow(context)
                } finally {
                    pendingResult.finish()
                }
            }
        }

        // Auto-launch MainActivity when auto-launch is enabled (enabled by default)
        if (HeartbeatHelper.isAutoLaunchEnabled(context)) {
            launchMainActivity(context)
        }
    }

    companion object {
        fun launchMainActivity(context: Context) {
            val launchIntent = Intent(context, MainActivity::class.java).apply {
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP
                )
            }
            try {
                val options = ActivityOptions.makeBasic()
                if (Build.VERSION.SDK_INT >= 34) {
                    options.setPendingIntentBackgroundActivityStartMode(
                        ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED
                    )
                }
                context.startActivity(launchIntent, options.toBundle())
            } catch (e: Exception) {
                Log.w("DrPublishBoot", "Unable to auto-launch MainActivity: ${e.message}")
            }
        }
    }
}
