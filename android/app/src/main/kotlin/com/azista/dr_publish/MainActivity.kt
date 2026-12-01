package com.azista.dr_publish

import android.Manifest
import android.annotation.SuppressLint
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val storageChannel = "com.azista.dr_publish/storage"
    private val deviceChannel = "com.azista.dr_publish/device"
    private val heartbeatChannel = "com.azista.dr_publish/heartbeat"
    private val videoViewType = "com.azista.dr_publish/video_view"

    override fun onCreate(savedInstanceState: Bundle?) {
        configureShowWhenLocked()
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        configureShowWhenLocked()
    }

    private fun configureShowWhenLocked() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
            val keyguardManager =
                getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
            keyguardManager?.requestDismissKeyguard(this, null)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                    WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD
            )
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        flutterEngine.platformViewsController.registry.registerViewFactory(
            videoViewType,
            NativeVideoViewFactory()
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, storageChannel)
            .setMethodCallHandler { call, result ->
                val prefs = getSharedPreferences(HeartbeatHelper.PREFS_NAME, Context.MODE_PRIVATE)
                when (call.method) {
                    "getAll" -> {
                        val map = mutableMapOf<String, String>()
                        for ((key, value) in prefs.all) {
                            if (value is String) {
                                map[key] = value
                            }
                        }
                        result.success(map)
                    }
                    "setString" -> {
                        val key = call.argument<String>("key")
                        val value = call.argument<String>("value")
                        if (key != null && value != null) {
                            prefs.edit().putString(key, value).apply()
                            result.success(true)
                        } else {
                            result.error("INVALID_ARGS", "Missing key or value", null)
                        }
                    }
                    "remove" -> {
                        val key = call.argument<String>("key")
                        if (key != null) {
                            prefs.edit().remove(key).apply()
                            result.success(true)
                        } else {
                            result.error("INVALID_ARGS", "Missing key", null)
                        }
                    }
                    "clear" -> {
                        prefs.edit().clear().apply()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, deviceChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getDeviceInfo" -> result.success(readDeviceInfo())
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, heartbeatChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startHeartbeat" -> {
                        requestNotificationPermissionIfNeeded()
                        HeartbeatHelper.startPersistentHeartbeat(this)
                        result.success(true)
                    }
                    "stopHeartbeat" -> {
                        HeartbeatHelper.stopPersistentHeartbeat(this)
                        result.success(true)
                    }
                    "isHeartbeatRunning" -> {
                        result.success(HeartbeatHelper.isEnabled(this))
                    }
                    "getLastNativeHeartbeat" -> {
                        result.success(HeartbeatHelper.readLastHeartbeatStats(this))
                    }
                    "isBatteryOptimizationIgnored" -> {
                        result.success(isBatteryOptimizationIgnored())
                    }
                    "requestIgnoreBatteryOptimization" -> {
                        openBatteryOptimizationSettings()
                        result.success(true)
                    }
                    "openBatteryAppSettings" -> {
                        openBatteryAppDetailsSettings()
                        result.success(true)
                    }
                    "isDefaultLauncher" -> {
                        result.success(isDefaultLauncher())
                    }
                    "openHomeSettings" -> {
                        openHomeSettings()
                        result.success(true)
                    }
                    "isAutoLaunchEnabled" -> {
                        result.success(HeartbeatHelper.isAutoLaunchEnabled(this))
                    }
                    "setAutoLaunchEnabled" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: true
                        HeartbeatHelper.setAutoLaunchEnabled(this, enabled)
                        result.success(true)
                    }
                    "canDrawOverlays" -> {
                        result.success(canDrawOverlays())
                    }
                    "openOverlaySettings" -> {
                        openOverlaySettings()
                        result.success(true)
                    }
                    "hasDismissedSettings" -> {
                        result.success(HeartbeatHelper.hasDismissedSettings(this))
                    }
                    "setDismissedSettings" -> {
                        val dismissed = call.argument<Boolean>("dismissed") ?: false
                        HeartbeatHelper.setDismissedSettings(this, dismissed)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun isDefaultLauncher(): Boolean {
        val intent = Intent(Intent.ACTION_MAIN).apply {
            addCategory(Intent.CATEGORY_HOME)
        }
        val resolveInfo = packageManager.resolveActivity(
            intent,
            PackageManager.MATCH_DEFAULT_ONLY
        )
        return resolveInfo?.activityInfo?.packageName == packageName
    }

    private fun openHomeSettings() {
        try {
            startActivity(
                Intent(Settings.ACTION_HOME_SETTINGS).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
            )
        } catch (_: Exception) {
            try {
                startActivity(
                    Intent(Settings.ACTION_SETTINGS).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                )
            } catch (_: Exception) {
            }
        }
    }

    private fun canDrawOverlays(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            return Settings.canDrawOverlays(this)
        }
        return true
    }

    private fun openOverlaySettings() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            try {
                startActivity(
                    Intent(
                        Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                        Uri.parse("package:$packageName")
                    ).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                )
            } catch (_: Exception) {
            }
        }
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                PackageManager.PERMISSION_GRANTED
            ) {
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 2001)
            }
        }
    }

    private fun isBatteryOptimizationIgnored(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
            return pm?.isIgnoringBatteryOptimizations(packageName) ?: false
        }
        return true
    }

    @SuppressLint("BatteryLife")
    private fun openBatteryOptimizationSettings() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            try {
                val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                    data = Uri.parse("package:$packageName")
                }
                startActivity(intent)
            } catch (_: Exception) {
                openBatteryAppDetailsSettings()
            }
        }
    }

    private fun openBatteryAppDetailsSettings() {
        try {
            startActivity(
                Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.parse("package:$packageName")
                ).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
            )
        } catch (_: Exception) {
            try {
                startActivity(
                    Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                )
            } catch (_: Exception) {
            }
        }
    }

    @SuppressLint("HardwareIds")
    private fun readDeviceInfo(): Map<String, Any> {
        val androidId = Settings.Secure.getString(
            contentResolver,
            Settings.Secure.ANDROID_ID
        ) ?: ""

        val packageInfo = packageManager.getPackageInfo(packageName, 0)
        val versionName = packageInfo.versionName ?: ""
        val buildNumber = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            packageInfo.longVersionCode.toString()
        } else {
            @Suppress("DEPRECATION")
            packageInfo.versionCode.toString()
        }
        val appLabel = applicationInfo.loadLabel(packageManager)?.toString() ?: ""

        return mapOf(
            "deviceCode" to androidId.uppercase(),
            "hardwareId" to androidId,
            "manufacturer" to (Build.MANUFACTURER ?: ""),
            "brand" to (Build.BRAND ?: ""),
            "model" to (Build.MODEL ?: ""),
            "device" to (Build.DEVICE ?: ""),
            "osName" to "Android",
            "osVersion" to (Build.VERSION.RELEASE ?: ""),
            "sdkLabel" to "API ${Build.VERSION.SDK_INT}",
            "packageName" to (packageName ?: ""),
            "appName" to appLabel,
            "appVersion" to versionName,
            "buildNumber" to buildNumber
        )
    }
}
