package com.azista.dr_publish

import android.annotation.SuppressLint
import android.content.Context
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val storageChannel = "com.azista.dr_publish/storage"
    private val deviceChannel = "com.azista.dr_publish/device"
    private val prefsName = "dr_publish_prefs"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, storageChannel)
            .setMethodCallHandler { call, result ->
                val prefs = getSharedPreferences(prefsName, Context.MODE_PRIVATE)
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
