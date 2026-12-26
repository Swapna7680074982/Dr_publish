package com.azista.dr_publish

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit

class HeartbeatService : Service() {
    private var executor: ScheduledExecutorService? = null
    private var screenUnlockReceiver: BroadcastReceiver? = null

    override fun onCreate() {
        super.onCreate()
        if (!startAsForeground()) {
            stopSelf()
            return
        }
        startTicker()
        registerScreenUnlockReceiver()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!startAsForeground()) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (HeartbeatHelper.isUserUnlocked(this)) {
            HeartbeatHelper.scheduleNextAlarm(this)
        }
        if (executor == null || executor?.isShutdown == true) {
            startTicker()
        }
        return START_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        super.onTaskRemoved(rootIntent)
        if (HeartbeatHelper.isUserUnlocked(this) && HeartbeatHelper.isEnabled(this)) {
            HeartbeatHelper.scheduleServiceRestart(this, 1000L)
        }
    }

    override fun onDestroy() {
        unregisterScreenUnlockReceiver()
        executor?.shutdownNow()
        executor = null
        if (HeartbeatHelper.isUserUnlocked(this) && HeartbeatHelper.isEnabled(this)) {
            HeartbeatHelper.scheduleServiceRestart(this, 2000L)
        }
        super.onDestroy()
    }

    private fun registerScreenUnlockReceiver() {
        if (screenUnlockReceiver != null) return
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_USER_PRESENT)
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_SCREEN_OFF)
        }
        screenUnlockReceiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent?) {
                when (intent?.action) {
                    Intent.ACTION_SCREEN_OFF -> {
                        NativeVideoPlaybackController.setScreenOn(false)
                    }
                    Intent.ACTION_SCREEN_ON, Intent.ACTION_USER_PRESENT -> {
                        NativeVideoPlaybackController.setScreenOn(true)
                        if (HeartbeatHelper.isAutoLaunchEnabled(context)) {
                            BootReceiver.launchMainActivity(context)
                        }
                    }
                }
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(screenUnlockReceiver, filter, RECEIVER_EXPORTED)
        } else {
            registerReceiver(screenUnlockReceiver, filter)
        }
    }

    private fun unregisterScreenUnlockReceiver() {
        screenUnlockReceiver?.let {
            try {
                unregisterReceiver(it)
            } catch (_: Exception) {
            }
        }
        screenUnlockReceiver = null
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun startTicker() {
        executor?.shutdownNow()
        executor = Executors.newSingleThreadScheduledExecutor().also { exec ->
            exec.scheduleAtFixedRate({
                if (HeartbeatHelper.isEnabled(this) && HeartbeatHelper.hasCredentials(this)) {
                    HeartbeatHelper.executeHeartbeatNow(this)
                }
            }, 0L, 60L, TimeUnit.SECONDS)
        }
    }

    private fun startAsForeground(): Boolean {
        createNotificationChannel()
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val pendingIntent = PendingIntent.getActivity(this, 0, launchIntent, pendingFlags)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        val notification = builder
            .setContentTitle("dr_publish active")
            .setContentText("Sending 1-minute device heartbeat")
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .build()

        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            true
        } catch (e: Exception) {
            // Prevents ForegroundServiceStartNotAllowedException crash on Android 15+ boot.
            Log.w(TAG, "Unable to promote HeartbeatService to foreground: ${e.message}")
            false
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            if (manager?.getNotificationChannel(CHANNEL_ID) == null) {
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    "Dr Publish Background Service",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Keeps 1-minute signage heartbeat running in background"
                    setShowBadge(false)
                }
                manager?.createNotificationChannel(channel)
            }
        }
    }

    companion object {
        private const val TAG = "DrPublishHeartbeatSvc"
        private const val CHANNEL_ID = "dr_publish_heartbeat"
        private const val NOTIFICATION_ID = 1001
    }
}
