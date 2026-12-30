package com.azista.dr_publish

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.KeyguardManager
import android.app.role.RoleManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.view.WindowManager
import java.security.SecureRandom
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val REQUEST_CODE_HOME_ROLE = 3001
        private const val REQUEST_CODE_SETTINGS_RETURN = 3002
    }

    private val storageChannel = "com.azista.dr_publish/storage"
    private val deviceChannel = "com.azista.dr_publish/device"
    private val heartbeatChannelName = "com.azista.dr_publish/heartbeat"
    private val mediaCacheChannelName = "com.azista.dr_publish/media_cache"
    private val videoViewType = "com.azista.dr_publish/video_view"
    private val pdfViewType = "com.azista.dr_publish/pdf_view"
    private val documentViewType = "com.azista.dr_publish/document_view"
    private var heartbeatMethodChannel: MethodChannel? = null
    private var mediaCacheMethodChannel: MethodChannel? = null
    private var hasPausedOnce = false

    override fun getRenderMode(): RenderMode = RenderMode.texture

    override fun onFlutterUiDisplayed() {
        super.onFlutterUiDisplayed()
        window.setBackgroundDrawable(ColorDrawable(Color.parseColor("#121218")))
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        configureShowWhenLocked()
        super.onCreate(savedInstanceState)
        window.setBackgroundDrawableResource(R.color.launch_bg)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        configureShowWhenLocked()
        window?.decorView?.requestLayout()
        notifyPermissionsUpdated()
    }

    override fun onPause() {
        hasPausedOnce = true
        NativeVideoPlaybackController.setActivityResumed(false)
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        configureShowWhenLocked()
        BootReceiver.cancelWakeNotification(this)
        NativeVideoPlaybackController.setActivityResumed(true)
        window?.decorView?.requestLayout()
        if (HeartbeatHelper.isEnabled(this) && HeartbeatHelper.hasCredentials(this)) {
            HeartbeatHelper.startForegroundServiceSafe(this)
        }
        if (hasPausedOnce) {
            hasPausedOnce = false
            notifyPermissionsUpdated()
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_CODE_HOME_ROLE || requestCode == REQUEST_CODE_SETTINGS_RETURN) {
            if (requestCode == REQUEST_CODE_HOME_ROLE && resultCode == Activity.RESULT_OK) {
                configureShowWhenLocked()
            }
            notifyPermissionsUpdated()
        }
    }

    private fun notifyPermissionsUpdated() {
        heartbeatMethodChannel?.invokeMethod("onPermissionsUpdated", null)
    }

    private fun configureShowWhenLocked() {
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
            val keyguardManager =
                getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
            if (keyguardManager?.isKeyguardLocked == true) {
                keyguardManager.requestDismissKeyguard(this, null)
            }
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
        flutterEngine.platformViewsController.registry.registerViewFactory(
            pdfViewType,
            NativePdfViewFactory()
        )
        flutterEngine.platformViewsController.registry.registerViewFactory(
            documentViewType,
            NativeDocumentViewFactory()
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

        val mediaChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, mediaCacheChannelName)
        mediaCacheMethodChannel = mediaChannel
        mediaChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "syncMedia" -> {
                    val videoUrls = call.argument<List<String>>("videoUrls") ?: emptyList()
                    val imageUrls = call.argument<List<String>>("imageUrls") ?: emptyList()
                    val cached = VideoCacheCompressor.syncPlaylistMedia(
                        this,
                        videoUrls,
                        imageUrls
                    ) {
                        mediaCacheMethodChannel?.invokeMethod("onMediaCacheUpdated", null)
                    }
                    result.success(cached)
                }
                "getCachedPaths" -> {
                    val videoUrls = call.argument<List<String>>("videoUrls") ?: emptyList()
                    val imageUrls = call.argument<List<String>>("imageUrls") ?: emptyList()
                    result.success(VideoCacheCompressor.getCachedMediaPaths(this, videoUrls, imageUrls))
                }
                "clearMedia" -> {
                    VideoCacheCompressor.clearAllMedia(this)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, heartbeatChannelName)
        heartbeatMethodChannel = channel
        channel.setMethodCallHandler { call, result ->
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
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val roleManager = getSystemService(RoleManager::class.java)
            if (roleManager != null && roleManager.isRoleAvailable(RoleManager.ROLE_HOME)) {
                return roleManager.isRoleHeld(RoleManager.ROLE_HOME)
            }
        }
        val intent = Intent(Intent.ACTION_MAIN).apply {
            addCategory(Intent.CATEGORY_HOME)
        }
        val resolveInfo = packageManager.resolveActivity(
            intent,
            PackageManager.MATCH_DEFAULT_ONLY
        )
        return resolveInfo?.activityInfo?.packageName == packageName
    }

    private fun startSettingsForResult(intent: Intent, requestCode: Int = REQUEST_CODE_SETTINGS_RETURN): Boolean {
        return try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, requestCode)
            true
        } catch (_: Exception) {
            try {
                startActivity(intent.apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) })
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    private fun openHomeSettings() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && !isDefaultLauncher()) {
            try {
                val roleManager = getSystemService(RoleManager::class.java)
                if (roleManager != null &&
                    roleManager.isRoleAvailable(RoleManager.ROLE_HOME) &&
                    !roleManager.isRoleHeld(RoleManager.ROLE_HOME)
                ) {
                    @Suppress("DEPRECATION")
                    startActivityForResult(
                        roleManager.createRequestRoleIntent(RoleManager.ROLE_HOME),
                        REQUEST_CODE_HOME_ROLE
                    )
                    return
                }
            } catch (_: Exception) {
            }
        }
        if (!startSettingsForResult(Intent(Settings.ACTION_HOME_SETTINGS))) {
            startSettingsForResult(Intent(Settings.ACTION_SETTINGS))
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
            startSettingsForResult(
                Intent(
                    Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                    Uri.parse("package:$packageName")
                )
            )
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
            val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                data = Uri.parse("package:$packageName")
            }
            if (!startSettingsForResult(intent)) {
                openBatteryAppDetailsSettings()
            }
        }
    }

    private fun openBatteryAppDetailsSettings() {
        val detailsIntent = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.parse("package:$packageName")
        )
        if (!startSettingsForResult(detailsIntent)) {
            startSettingsForResult(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
        }
    }

    private fun getOrCreateInstallDeviceCode(): String {
        val prefs = getSharedPreferences(HeartbeatHelper.PREFS_NAME, Context.MODE_PRIVATE)
        val existing = prefs.getString(HeartbeatHelper.KEY_DEVICE_CODE, "")
            ?.trim()
            ?.uppercase()
            ?: ""
        if (existing.isNotEmpty()) {
            return existing
        }

        val alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
        val random = SecureRandom()
        val generated = buildString(8) {
            repeat(8) {
                append(alphabet[random.nextInt(alphabet.length)])
            }
        }
        prefs.edit().putString(HeartbeatHelper.KEY_DEVICE_CODE, generated).apply()
        return generated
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

        val generatedDeviceCode = getOrCreateInstallDeviceCode()

        return mapOf(
            "deviceCode" to generatedDeviceCode,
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
