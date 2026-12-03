import 'package:flutter/services.dart';

abstract class HeartbeatSchedulerService {
  void setOnPermissionsUpdated(VoidCallback? callback);
  Future<bool> start();
  Future<bool> stop();
  Future<bool> isRunning();
  Future<Map<String, String>> getLastNativeStats();
  Future<bool> isBatteryOptimizationIgnored();
  Future<void> requestIgnoreBatteryOptimization();
  Future<void> openBatteryAppSettings();
  Future<bool> isDefaultLauncher();
  Future<void> openHomeSettings();
  Future<bool> isAutoLaunchEnabled();
  Future<void> setAutoLaunchEnabled(bool enabled);
  Future<bool> canDrawOverlays();
  Future<void> openOverlaySettings();
  Future<bool> hasDismissedSettings();
  Future<void> setDismissedSettings(bool dismissed);
}

class PlatformHeartbeatSchedulerService implements HeartbeatSchedulerService {
  PlatformHeartbeatSchedulerService({MethodChannel? channel})
      : _channel =
            channel ?? const MethodChannel('com.azista.dr_publish/heartbeat');

  final MethodChannel _channel;
  VoidCallback? _onPermissionsUpdated;

  @override
  void setOnPermissionsUpdated(VoidCallback? callback) {
    _onPermissionsUpdated = callback;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onPermissionsUpdated') {
        _onPermissionsUpdated?.call();
      }
    });
  }

  @override
  Future<bool> start() async {
    try {
      return await _channel.invokeMethod<bool>('startHeartbeat') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> stop() async {
    try {
      return await _channel.invokeMethod<bool>('stopHeartbeat') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> isRunning() async {
    try {
      return await _channel.invokeMethod<bool>('isHeartbeatRunning') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<Map<String, String>> getLastNativeStats() async {
    try {
      final raw = await _channel
          .invokeMapMethod<String, String>('getLastNativeHeartbeat');
      return raw ?? const {};
    } catch (_) {
      return const {};
    }
  }

  @override
  Future<bool> isBatteryOptimizationIgnored() async {
    try {
      return await _channel.invokeMethod<bool>('isBatteryOptimizationIgnored') ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> requestIgnoreBatteryOptimization() async {
    try {
      await _channel.invokeMethod<bool>('requestIgnoreBatteryOptimization');
    } catch (_) {}
  }

  @override
  Future<void> openBatteryAppSettings() async {
    try {
      await _channel.invokeMethod<bool>('openBatteryAppSettings');
    } catch (_) {}
  }

  @override
  Future<bool> isDefaultLauncher() async {
    try {
      return await _channel.invokeMethod<bool>('isDefaultLauncher') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> openHomeSettings() async {
    try {
      await _channel.invokeMethod<bool>('openHomeSettings');
    } catch (_) {}
  }

  @override
  Future<bool> isAutoLaunchEnabled() async {
    try {
      return await _channel.invokeMethod<bool>('isAutoLaunchEnabled') ?? true;
    } catch (_) {
      return true;
    }
  }

  @override
  Future<void> setAutoLaunchEnabled(bool enabled) async {
    try {
      await _channel.invokeMethod<bool>('setAutoLaunchEnabled', {
        'enabled': enabled,
      });
    } catch (_) {}
  }

  @override
  Future<bool> canDrawOverlays() async {
    try {
      return await _channel.invokeMethod<bool>('canDrawOverlays') ?? true;
    } catch (_) {
      return true;
    }
  }

  @override
  Future<void> openOverlaySettings() async {
    try {
      await _channel.invokeMethod<bool>('openOverlaySettings');
    } catch (_) {}
  }

  @override
  Future<bool> hasDismissedSettings() async {
    try {
      return await _channel.invokeMethod<bool>('hasDismissedSettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> setDismissedSettings(bool dismissed) async {
    try {
      await _channel.invokeMethod<bool>('setDismissedSettings', {
        'dismissed': dismissed,
      });
    } catch (_) {}
  }
}

class FakeHeartbeatSchedulerService implements HeartbeatSchedulerService {
  bool running = false;
  bool batteryIgnored = true;
  bool defaultLauncher = true;
  bool autoLaunch = true;
  bool overlaysAllowed = true;
  bool dismissedSettings = true;
  Map<String, String> nativeStats = const {};

  @override
  void setOnPermissionsUpdated(VoidCallback? callback) {}

  @override
  Future<bool> start() async {
    running = true;
    return true;
  }

  @override
  Future<bool> stop() async {
    running = false;
    return true;
  }

  @override
  Future<bool> isRunning() async => running;

  @override
  Future<Map<String, String>> getLastNativeStats() async => nativeStats;

  @override
  Future<bool> isBatteryOptimizationIgnored() async => batteryIgnored;

  @override
  Future<void> requestIgnoreBatteryOptimization() async {
    batteryIgnored = true;
  }

  @override
  Future<void> openBatteryAppSettings() async {
    batteryIgnored = !batteryIgnored;
  }

  @override
  Future<bool> isDefaultLauncher() async => defaultLauncher;

  @override
  Future<void> openHomeSettings() async {
    defaultLauncher = true;
  }

  @override
  Future<bool> isAutoLaunchEnabled() async => autoLaunch;

  @override
  Future<void> setAutoLaunchEnabled(bool enabled) async {
    autoLaunch = enabled;
  }

  @override
  Future<bool> canDrawOverlays() async => overlaysAllowed;

  @override
  Future<void> openOverlaySettings() async {
    overlaysAllowed = true;
  }

  @override
  Future<bool> hasDismissedSettings() async => dismissedSettings;

  @override
  Future<void> setDismissedSettings(bool dismissed) async {
    dismissedSettings = dismissed;
  }
}
