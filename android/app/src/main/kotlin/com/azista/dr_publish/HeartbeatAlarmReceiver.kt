package com.azista.dr_publish

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.concurrent.Executors

class HeartbeatAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (!HeartbeatHelper.isUserUnlocked(context)) return
        if (!HeartbeatHelper.isEnabled(context)) return

        if (Build.VERSION.SDK_INT < 35) {
            HeartbeatHelper.startForegroundServiceSafe(context)
        }
        HeartbeatHelper.scheduleNextAlarm(context)

        val restartOnly = intent?.getBooleanExtra("restart_only", false) ?: false
        if (restartOnly) return

        val pendingResult = goAsync()
        Executors.newSingleThreadExecutor().execute {
            try {
                HeartbeatHelper.executeHeartbeatNow(context)
            } finally {
                pendingResult.finish()
            }
        }
    }
}
