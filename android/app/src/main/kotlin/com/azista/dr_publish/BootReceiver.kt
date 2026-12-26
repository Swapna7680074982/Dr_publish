package com.azista.dr_publish

import android.app.ActivityManager
import android.app.ActivityOptions
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.SystemClock
import android.util.Log
import java.util.concurrent.Executors

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        val isBootBroadcast =
            action == Intent.ACTION_BOOT_COMPLETED ||
                action == Intent.ACTION_LOCKED_BOOT_COMPLETED ||
                action == "android.intent.action.QUICKBOOT_POWERON" ||
                action == "com.htc.intent.action.QUICKBOOT_POWERON"
        val shouldStart =
            isBootBroadcast ||
                action == Intent.ACTION_MY_PACKAGE_REPLACED ||
                action == Intent.ACTION_POWER_CONNECTED ||
                action == Intent.ACTION_POWER_DISCONNECTED ||
                action == Intent.ACTION_USER_UNLOCKED
        if (!shouldStart) return

        val unlocked = HeartbeatHelper.isUserUnlocked(context)
        // Credential-encrypted SharedPreferences crash before user unlock (Direct Boot).
        if (!unlocked) {
            Log.i(TAG, "Skipping CE storage access on $action until user is unlocked")
            return
        }

        // Keep 1-minute background heartbeat active if configured
        try {
            if (HeartbeatHelper.hasCredentials(context) || HeartbeatHelper.isEnabled(context)) {
                HeartbeatHelper.startPersistentHeartbeat(context, fromBoot = isBootBroadcast)
                val pendingResult = goAsync()
                Executors.newSingleThreadExecutor().execute {
                    try {
                        HeartbeatHelper.executeHeartbeatNow(context)
                    } finally {
                        pendingResult.finish()
                    }
                }
            }
        } catch (e: Exception) {
            Log.w(TAG, "Heartbeat boot setup failed: ${e.message}")
        }

        // Auto-launch MainActivity when auto-launch is enabled (enabled by default)
        if (HeartbeatHelper.isAutoLaunchEnabled(context)) {
            launchMainActivity(context)
        }
    }

    companion object {
        private const val TAG = "DrPublishBoot"
        private const val WAKE_CHANNEL_ID = "dr_publish_wake"
        private const val WAKE_NOTIFICATION_ID = 1002
        private const val WAKE_REQUEST_CODE = 4209
        private const val LAUNCH_DEBOUNCE_MS = 1_500L

        @Volatile
        private var lastLaunchAttemptElapsedMs = 0L

        fun buildMainIntent(context: Context): Intent =
            Intent(context, MainActivity::class.java).apply {
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or
                        Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
                )
            }

        fun moveExistingTaskToFront(context: Context): Boolean {
            return try {
                val am = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
                    ?: return false
                val mainName = MainActivity::class.java.name
                for (appTask in am.appTasks) {
                    val info = appTask.taskInfo ?: continue
                    if (info.numActivities <= 0) continue
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && !info.isRunning) continue
                    val matchesTop = info.topActivity?.className == mainName
                    val matchesBase = info.baseActivity?.className == mainName
                    if (matchesTop || matchesBase) {
                        appTask.moveToFront()
                        return true
                    }
                }
                false
            } catch (e: Exception) {
                Log.w(TAG, "moveExistingTaskToFront failed: ${e.message}")
                false
            }
        }

        fun launchMainActivity(context: Context, useFullScreenFallback: Boolean = true) {
            val now = SystemClock.elapsedRealtime()
            if (lastLaunchAttemptElapsedMs != 0L &&
                now - lastLaunchAttemptElapsedMs < LAUNCH_DEBOUNCE_MS
            ) {
                return
            }
            lastLaunchAttemptElapsedMs = now

            val launchIntent = buildMainIntent(context)
            var launched = moveExistingTaskToFront(context)

            val options = ActivityOptions.makeBasic()
            if (Build.VERSION.SDK_INT >= 34) {
                options.setPendingIntentBackgroundActivityStartMode(
                    ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED
                )
            }
            val bundle = options.toBundle()

            if (!launched) {
                try {
                    context.startActivity(launchIntent, bundle)
                    launched = true
                } catch (e: Exception) {
                    Log.w(TAG, "Direct startActivity failed: ${e.message}")
                }
            }

            val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            val pendingIntent = PendingIntent.getActivity(
                context,
                WAKE_REQUEST_CODE,
                launchIntent,
                pendingFlags
            )

            if (!launched) {
                try {
                    if (Build.VERSION.SDK_INT >= 34) {
                        pendingIntent.send(
                            context,
                            0,
                            launchIntent,
                            null,
                            null,
                            null,
                            bundle
                        )
                    } else {
                        pendingIntent.send()
                    }
                    launched = true
                } catch (e: Exception) {
                    Log.w(TAG, "PendingIntent launch failed: ${e.message}")
                }
            }

            val keyguardLocked = try {
                val km = context.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
                km?.isKeyguardLocked == true
            } catch (_: Exception) {
                false
            }
            if (useFullScreenFallback && (!launched || keyguardLocked)) {
                postFullScreenWakeNotification(context, pendingIntent)
            }
        }

        private fun postFullScreenWakeNotification(
            context: Context,
            pendingIntent: PendingIntent
        ) {
            try {
                val manager =
                    context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                        ?: return
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    if (manager.getNotificationChannel(WAKE_CHANNEL_ID) == null) {
                        val channel = NotificationChannel(
                            WAKE_CHANNEL_ID,
                            "Dr Publish Auto-Open",
                            NotificationManager.IMPORTANCE_HIGH
                        ).apply {
                            description = "Brings signage display window to the front on wake"
                            setSound(null, null)
                            enableVibration(false)
                            setShowBadge(false)
                        }
                        manager.createNotificationChannel(channel)
                    }
                }
                val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    Notification.Builder(context, WAKE_CHANNEL_ID)
                } else {
                    @Suppress("DEPRECATION")
                    Notification.Builder(context)
                }
                val notification = builder
                    .setContentTitle("dr_publish")
                    .setContentText("Opening signage display")
                    .setSmallIcon(R.mipmap.ic_launcher)
                    .setCategory(Notification.CATEGORY_CALL)
                    .setContentIntent(pendingIntent)
                    .setFullScreenIntent(pendingIntent, true)
                    .setAutoCancel(true)
                    .build()
                manager.notify(WAKE_NOTIFICATION_ID, notification)
            } catch (e: Exception) {
                Log.w(TAG, "Unable to post full-screen wake notification: ${e.message}")
            }
        }

        fun cancelWakeNotification(context: Context) {
            try {
                val manager =
                    context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                        ?: return
                manager.cancel(WAKE_NOTIFICATION_ID)
            } catch (_: Exception) {
            }
        }
    }
}
