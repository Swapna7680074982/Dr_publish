package com.azista.dr_publish

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.PowerManager
import android.os.SystemClock
import android.os.UserManager
import android.util.Log
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

object HeartbeatHelper {
    const val PREFS_NAME = "dr_publish_prefs"
    private const val DP_PREFS_NAME = "dr_publish_dp_prefs"
    const val KEY_ACCESS_TOKEN = "access_token"
    const val KEY_DEVICE_CODE = "device_code"
    const val KEY_HEARTBEAT_ENABLED = "heartbeat_enabled"
    const val KEY_AUTO_LAUNCH_ENABLED = "auto_launch_on_unlock"
    const val KEY_DISMISSED_SETTINGS = "has_dismissed_settings"
    const val KEY_LAST_AT = "last_native_heartbeat_at"
    const val KEY_LAST_STATUS = "last_native_heartbeat_status"
    const val KEY_LAST_HTTP = "last_native_heartbeat_http"
    const val KEY_LAST_BODY = "last_native_heartbeat_body"
    const val KEY_LAST_COUNT = "last_native_heartbeat_count"

    private const val HEARTBEAT_URL = "https://wellvgo.com/drpublish/api/player/heartbeat"
    private const val TAG = "DrPublishHeartbeat"
    private const val INTERVAL_MS = 60_000L
    private const val ALARM_REQUEST_CODE = 4201
    private const val RESTART_REQUEST_CODE = 4202

    fun isUserUnlocked(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            val um = context.getSystemService(Context.USER_SERVICE) as? UserManager
            return um?.isUserUnlocked != false
        }
        return true
    }

    private fun getDeviceProtectedPrefs(context: Context) =
        (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            context.createDeviceProtectedStorageContext()
        } else {
            context
        }).getSharedPreferences(DP_PREFS_NAME, Context.MODE_PRIVATE)

    fun isEnabled(context: Context): Boolean {
        if (!isUserUnlocked(context)) return false
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getString(KEY_HEARTBEAT_ENABLED, "false") == "true"
    }

    fun isAutoLaunchEnabled(context: Context): Boolean {
        if (!isUserUnlocked(context)) {
            return getDeviceProtectedPrefs(context).getBoolean(KEY_AUTO_LAUNCH_ENABLED, true)
        }
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val enabled = prefs.getBoolean(KEY_AUTO_LAUNCH_ENABLED, true)
        getDeviceProtectedPrefs(context).edit().putBoolean(KEY_AUTO_LAUNCH_ENABLED, enabled).apply()
        return enabled
    }

    fun setAutoLaunchEnabled(context: Context, enabled: Boolean) {
        getDeviceProtectedPrefs(context).edit().putBoolean(KEY_AUTO_LAUNCH_ENABLED, enabled).apply()
        if (isUserUnlocked(context)) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit().putBoolean(KEY_AUTO_LAUNCH_ENABLED, enabled).apply()
        }
    }

    fun hasDismissedSettings(context: Context): Boolean {
        if (!isUserUnlocked(context)) return false
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getBoolean(KEY_DISMISSED_SETTINGS, false)
    }

    fun setDismissedSettings(context: Context, dismissed: Boolean) {
        if (!isUserUnlocked(context)) return
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putBoolean(KEY_DISMISSED_SETTINGS, dismissed).apply()
    }

    fun hasCredentials(context: Context): Boolean {
        if (!isUserUnlocked(context)) return false
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val token = prefs.getString(KEY_ACCESS_TOKEN, "") ?: ""
        val code = prefs.getString(KEY_DEVICE_CODE, "") ?: ""
        return token.isNotEmpty() && code.isNotEmpty()
    }

    fun startPersistentHeartbeat(context: Context, fromBoot: Boolean = false) {
        val appContext = context.applicationContext
        if (!isUserUnlocked(appContext)) return
        val prefs = appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putString(KEY_HEARTBEAT_ENABLED, "true").apply()

        // Android 15 (API 35+) forbids starting FGS type dataSync from BOOT_COMPLETED.
        if (!fromBoot || Build.VERSION.SDK_INT < 35) {
            startForegroundServiceSafe(appContext)
        }
        scheduleNextAlarm(appContext, INTERVAL_MS)
    }

    fun stopPersistentHeartbeat(context: Context) {
        val appContext = context.applicationContext
        if (isUserUnlocked(appContext)) {
            val prefs = appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit().putString(KEY_HEARTBEAT_ENABLED, "false").apply()
        }

        cancelAlarms(appContext)
        appContext.stopService(Intent(appContext, HeartbeatService::class.java))
    }

    fun startForegroundServiceSafe(context: Context) {
        val serviceIntent = Intent(context, HeartbeatService::class.java)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(serviceIntent)
            } else {
                context.startService(serviceIntent)
            }
        } catch (e: Exception) {
            Log.w(TAG, "Unable to start foreground service immediately: ${e.message}")
        }
    }

    fun scheduleNextAlarm(context: Context, delayMs: Long = INTERVAL_MS) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val intent = Intent(context, HeartbeatAlarmReceiver::class.java)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val pendingIntent = PendingIntent.getBroadcast(context, ALARM_REQUEST_CODE, intent, flags)
        val triggerAt = SystemClock.elapsedRealtime() + delayMs

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                if (alarmManager.canScheduleExactAlarms()) {
                    alarmManager.setExactAndAllowWhileIdle(
                        AlarmManager.ELAPSED_REALTIME_WAKEUP,
                        triggerAt,
                        pendingIntent
                    )
                } else {
                    alarmManager.setAndAllowWhileIdle(
                        AlarmManager.ELAPSED_REALTIME_WAKEUP,
                        triggerAt,
                        pendingIntent
                    )
                }
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmManager.setExactAndAllowWhileIdle(
                    AlarmManager.ELAPSED_REALTIME_WAKEUP,
                    triggerAt,
                    pendingIntent
                )
            } else {
                alarmManager.setExact(
                    AlarmManager.ELAPSED_REALTIME_WAKEUP,
                    triggerAt,
                    pendingIntent
                )
            }
        } catch (e: SecurityException) {
            Log.w(TAG, "Exact alarm fallback to inexact: ${e.message}")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmManager.setAndAllowWhileIdle(
                    AlarmManager.ELAPSED_REALTIME_WAKEUP,
                    triggerAt,
                    pendingIntent
                )
            } else {
                alarmManager.set(
                    AlarmManager.ELAPSED_REALTIME_WAKEUP,
                    triggerAt,
                    pendingIntent
                )
            }
        }
    }

    fun scheduleServiceRestart(context: Context, delayMs: Long = 1500L) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val intent = Intent(context, HeartbeatAlarmReceiver::class.java).apply {
            putExtra("restart_only", true)
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val pendingIntent = PendingIntent.getBroadcast(context, RESTART_REQUEST_CODE, intent, flags)
        val triggerAt = SystemClock.elapsedRealtime() + delayMs

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmManager.setAndAllowWhileIdle(
                    AlarmManager.ELAPSED_REALTIME_WAKEUP,
                    triggerAt,
                    pendingIntent
                )
            } else {
                alarmManager.set(
                    AlarmManager.ELAPSED_REALTIME_WAKEUP,
                    triggerAt,
                    pendingIntent
                )
            }
        } catch (e: Exception) {
            Log.w(TAG, "Failed to schedule service restart: ${e.message}")
        }
    }

    private fun cancelAlarms(context: Context) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val flags = PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        PendingIntent.getBroadcast(
            context,
            ALARM_REQUEST_CODE,
            Intent(context, HeartbeatAlarmReceiver::class.java),
            flags
        )?.let { alarmManager.cancel(it) }

        PendingIntent.getBroadcast(
            context,
            RESTART_REQUEST_CODE,
            Intent(context, HeartbeatAlarmReceiver::class.java),
            flags
        )?.let { alarmManager.cancel(it) }
    }

    fun executeHeartbeatNow(context: Context) {
        val appContext = context.applicationContext
        if (!isUserUnlocked(appContext)) return
        val prefs = appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val token = prefs.getString(KEY_ACCESS_TOKEN, "") ?: ""
        val deviceCode = prefs.getString(KEY_DEVICE_CODE, "") ?: ""

        if (token.isEmpty() || deviceCode.isEmpty()) {
            Log.d(TAG, "Skipping native heartbeat: missing token or device_code")
            return
        }

        val pm = appContext.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val wakeLock = pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "$TAG:WakeLock")
        wakeLock?.setReferenceCounted(false)
        wakeLock?.acquire(25_000L)

        var connection: HttpURLConnection? = null
        try {
            val url = URL(HEARTBEAT_URL)
            connection = (url.openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                connectTimeout = 15_000
                readTimeout = 15_000
                doOutput = true
                setRequestProperty("Content-Type", "application/json")
                setRequestProperty("X-API-Token", token)
            }

            val payload = JSONObject().put("device_code", deviceCode).toString()
            OutputStreamWriter(connection.outputStream, Charsets.UTF_8).use { writer ->
                writer.write(payload)
                writer.flush()
            }

            val statusCode = connection.responseCode
            val stream = if (statusCode in 200..299) {
                connection.inputStream
            } else {
                connection.errorStream ?: connection.inputStream
            }
            val body = stream?.let {
                BufferedReader(InputStreamReader(it, Charsets.UTF_8)).use { reader ->
                    reader.readText()
                }
            } ?: ""

            val timestamp = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).format(Date())
            val prevCount = (prefs.getString(KEY_LAST_COUNT, "0") ?: "0").toIntOrNull() ?: 0
            val ok = statusCode in 200..299

            prefs.edit()
                .putString(KEY_LAST_AT, timestamp)
                .putString(KEY_LAST_STATUS, if (ok) "ok" else "error")
                .putString(KEY_LAST_HTTP, statusCode.toString())
                .putString(KEY_LAST_BODY, body)
                .putString(KEY_LAST_COUNT, (prevCount + 1).toString())
                .apply()

            Log.i(TAG, "[NATIVE HEARTBEAT] HTTP $statusCode | code=$deviceCode | resp=$body")
        } catch (e: Exception) {
            val timestamp = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).format(Date())
            val prevCount = (prefs.getString(KEY_LAST_COUNT, "0") ?: "0").toIntOrNull() ?: 0
            prefs.edit()
                .putString(KEY_LAST_AT, timestamp)
                .putString(KEY_LAST_STATUS, "error")
                .putString(KEY_LAST_HTTP, "")
                .putString(KEY_LAST_BODY, e.message ?: "Heartbeat request failed")
                .putString(KEY_LAST_COUNT, (prevCount + 1).toString())
                .apply()
            Log.e(TAG, "[NATIVE HEARTBEAT] Error: ${e.message}")
        } finally {
            connection?.disconnect()
            if (wakeLock?.isHeld == true) {
                wakeLock.release()
            }
        }
    }

    fun readLastHeartbeatStats(context: Context): Map<String, String> {
        if (!isUserUnlocked(context)) {
            return mapOf(
                "enabled" to "false",
                "lastAt" to "",
                "status" to "",
                "httpCode" to "",
                "body" to "",
                "count" to "0"
            )
        }
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return mapOf(
            "enabled" to (prefs.getString(KEY_HEARTBEAT_ENABLED, "false") ?: "false"),
            "lastAt" to (prefs.getString(KEY_LAST_AT, "") ?: ""),
            "status" to (prefs.getString(KEY_LAST_STATUS, "") ?: ""),
            "httpCode" to (prefs.getString(KEY_LAST_HTTP, "") ?: ""),
            "body" to (prefs.getString(KEY_LAST_BODY, "") ?: ""),
            "count" to (prefs.getString(KEY_LAST_COUNT, "0") ?: "0")
        )
    }
}
