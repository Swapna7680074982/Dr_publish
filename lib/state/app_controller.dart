import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/constants/api_constants.dart';
import '../core/storage/session_storage.dart';
import '../models/api_response.dart';
import '../models/auth_models.dart';
import '../models/device_info.dart';
import '../models/device_models.dart';
import '../models/heartbeat_models.dart';
import '../services/device_info_service.dart';
import '../services/dr_publish_api_service.dart';
import '../services/heartbeat_scheduler_service.dart';

class AppController extends ChangeNotifier {
  AppController({
    DrPublishApiService? apiService,
    KeyValueStorage? storage,
    DeviceInfoService? deviceInfoService,
    HeartbeatSchedulerService? heartbeatScheduler,
    this.autoStartHeartbeat = true,
  })  : _api = apiService ?? DrPublishApiService(),
        _storage = storage ?? SessionStorage(),
        _deviceInfoService = deviceInfoService ?? PlatformDeviceInfoService(),
        _heartbeatScheduler =
            heartbeatScheduler ?? PlatformHeartbeatSchedulerService() {
    _api.onApiLog = _appendApiLog;
    _heartbeatScheduler.setOnPermissionsUpdated(refreshNativeHeartbeatStats);
  }

  final DrPublishApiService _api;
  final KeyValueStorage _storage;
  final DeviceInfoService _deviceInfoService;
  final HeartbeatSchedulerService _heartbeatScheduler;
  final bool autoStartHeartbeat;

  Timer? _heartbeatTimer;

  bool _initialized = false;
  bool _isBusy = false;
  String? _lastError;

  String _accessToken = '';
  String _accountId = '';
  String _username = '';
  bool _onboarded = false;

  DeviceInfo? _deviceInfo;
  String _deviceCode = '';
  int? _deviceId;
  String _pairingStatus = '';
  String _lastRegisterMessage = '';

  HeartbeatResponseData? _heartbeatData;
  String _lastHeartbeatMessage = '';
  DateTime? _lastHeartbeatAt;
  bool _isHeartbeatActive = false;
  bool _batteryOptimizationIgnored = false;
  bool _isDefaultLauncher = false;
  bool _autoLaunchEnabled = true;
  bool _canDrawOverlays = true;
  bool _hasDismissedSettings = false;
  Map<String, String> _nativeHeartbeatStats = const {};

  final List<ApiLogEntry> _apiLogs = [];

  bool get isInitialized => _initialized;
  bool get isBusy => _isBusy;
  String? get lastError => _lastError;

  bool get isAuthenticated => _accessToken.isNotEmpty;
  bool get isOnboarded => _onboarded;

  String get accessToken => _accessToken;
  String get accountId => _accountId;
  String get username => _username;

  DeviceInfo? get deviceInfo => _deviceInfo;
  String get deviceCode => _deviceCode;
  int? get deviceId => _deviceId;
  String get pairingStatus => _pairingStatus;
  String get lastRegisterMessage => _lastRegisterMessage;

  bool get isDevicePaired {
    final hbPaired = _heartbeatData?.device?.pairedStatus ?? '';
    if (hbPaired.isNotEmpty) {
      return hbPaired.toLowerCase().trim() == 'paired';
    }
    return _pairingStatus.toLowerCase().trim() == 'paired';
  }

  HeartbeatResponseData? get heartbeatData => _heartbeatData;
  String get lastHeartbeatMessage => _lastHeartbeatMessage;
  DateTime? get lastHeartbeatAt => _lastHeartbeatAt;
  bool get isHeartbeatActive => _isHeartbeatActive;
  bool get batteryOptimizationIgnored => _batteryOptimizationIgnored;
  bool get isDefaultLauncher => _isDefaultLauncher;
  bool get autoLaunchEnabled => _autoLaunchEnabled;
  bool get canDrawOverlays => _canDrawOverlays;
  bool get hasDismissedSettings => _hasDismissedSettings;
  bool get needsAutoLaunchSetup =>
      !_isDefaultLauncher || !_canDrawOverlays || !_batteryOptimizationIgnored;
  Map<String, String> get nativeHeartbeatStats => _nativeHeartbeatStats;

  List<ApiLogEntry> get apiLogs => List.unmodifiable(_apiLogs);

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      final results = await Future.wait([
        _storage.loadAll(),
        _deviceInfoService.loadDeviceInfo(),
      ]);
      final data = results[0] as Map<String, String>;
      _deviceInfo = results[1] as DeviceInfo?;

      _accessToken = data[StorageKeys.accessToken] ?? '';
      _accountId = data[StorageKeys.accountId] ?? '';
      _username = data[StorageKeys.username] ?? '';
      _deviceCode = data[StorageKeys.deviceCode] ?? '';
      _deviceId = int.tryParse(data[StorageKeys.deviceId] ?? '');
      _pairingStatus = data[StorageKeys.pairingStatus] ?? '';
      _onboarded = data[StorageKeys.onboarded] == 'true';

      if (_deviceCode.isEmpty &&
          _deviceInfo != null &&
          _deviceInfo!.deviceCode.isNotEmpty) {
        _deviceCode = _deviceInfo!.deviceCode;
        await _storage.setString(StorageKeys.deviceCode, _deviceCode);
      }

      await refreshNativeHeartbeatStats()
          .timeout(const Duration(seconds: 2), onTimeout: () {});
      _restoreCachedHeartbeatData();
    } catch (_) {
      // Proceed cleanly even if platform channels fail on startup.
    } finally {
      _initialized = true;
      notifyListeners();
    }

    if (autoStartHeartbeat && isAuthenticated && _deviceCode.isNotEmpty) {
      unawaited(ensureHeartbeatRunning(sendImmediately: false));
    }
  }

  void _restoreCachedHeartbeatData() {
    if (_heartbeatData != null) return;
    final raw = _nativeHeartbeatStats['body'] ?? '';
    if (raw.trim().isEmpty) return;
    try {
      final decoded = JsonParse.asMap(jsonDecode(raw));
      if (decoded == null) return;
      final hb = HeartbeatResponseData.tryFromDynamic(decoded['data']);
      if (hb != null) {
        _heartbeatData = hb;
        _lastHeartbeatMessage = JsonParse.asString(decoded['message']);
      }
    } catch (_) {}
  }

  Future<void> checkPairingAndSyncForLaunch() async {
    if (!isAuthenticated || _deviceCode.isEmpty) return;
    try {
      await sendHeartbeatNow(silent: true)
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      // Offline / slow network: rely on cached pairingStatus / heartbeatData.
    }
  }

  Future<void> markOnboarded() async {
    _onboarded = true;
    await _storage.setString(StorageKeys.onboarded, 'true');
    notifyListeners();
  }

  Future<String> detectHardwareDeviceCode() async {
    _deviceInfo = await _deviceInfoService.loadDeviceInfo();
    final detected = _deviceInfo?.deviceCode ?? '';
    if (detected.isNotEmpty) {
      _deviceCode = detected;
      await _storage.setString(StorageKeys.deviceCode, _deviceCode);
    }
    notifyListeners();
    return _deviceCode;
  }

  Future<void> refreshDeviceInfo() async {
    _deviceInfo = await _deviceInfoService.loadDeviceInfo();
    if (_deviceCode.isEmpty &&
        _deviceInfo != null &&
        _deviceInfo!.deviceCode.isNotEmpty) {
      _deviceCode = _deviceInfo!.deviceCode;
      await _storage.setString(StorageKeys.deviceCode, _deviceCode);
    }
    await refreshNativeHeartbeatStats();
    notifyListeners();
  }

  Future<void> refreshNativeHeartbeatStats() async {
    final results = await Future.wait<dynamic>([
      _heartbeatScheduler.getLastNativeStats(),
      _heartbeatScheduler.isBatteryOptimizationIgnored(),
      _heartbeatScheduler.isDefaultLauncher(),
      _heartbeatScheduler.isAutoLaunchEnabled(),
      _heartbeatScheduler.canDrawOverlays(),
      _heartbeatScheduler.hasDismissedSettings(),
      _heartbeatScheduler.isRunning(),
    ]);
    _nativeHeartbeatStats = results[0] as Map<String, String>;
    _batteryOptimizationIgnored = results[1] as bool;
    _isDefaultLauncher = results[2] as bool;
    _autoLaunchEnabled = results[3] as bool;
    _canDrawOverlays = results[4] as bool;
    _hasDismissedSettings = results[5] as bool;
    _isHeartbeatActive = _heartbeatTimer != null || (results[6] as bool);
    notifyListeners();
  }

  Future<void> setDismissedSettings(bool dismissed) async {
    await _heartbeatScheduler.setDismissedSettings(dismissed);
    _hasDismissedSettings = dismissed;
    notifyListeners();
  }

  Future<void> requestIgnoreBatteryOptimization() async {
    await _heartbeatScheduler.requestIgnoreBatteryOptimization();
    await refreshNativeHeartbeatStats();
  }

  Future<void> openBatteryAppSettings() async {
    await _heartbeatScheduler.openBatteryAppSettings();
    await refreshNativeHeartbeatStats();
  }

  Future<void> setBackgroundHeartbeatEnabled(bool enabled) async {
    if (enabled) {
      await ensureHeartbeatRunning(sendImmediately: false);
    } else {
      _heartbeatTimer?.cancel();
      _heartbeatTimer = null;
      await _heartbeatScheduler.stop();
      _isHeartbeatActive = false;
      notifyListeners();
    }
  }

  Future<void> openHomeSettings() async {
    await _heartbeatScheduler.openHomeSettings();
    await refreshNativeHeartbeatStats();
  }

  Future<void> setAutoLaunchEnabled(bool enabled) async {
    await _heartbeatScheduler.setAutoLaunchEnabled(enabled);
    _autoLaunchEnabled = enabled;
    notifyListeners();
  }

  Future<void> openOverlaySettings() async {
    await _heartbeatScheduler.openOverlaySettings();
    await refreshNativeHeartbeatStats();
  }

  Future<void> ensureHeartbeatRunning({bool sendImmediately = true}) async {
    if (!isAuthenticated || _deviceCode.isEmpty) return;

    await _heartbeatScheduler.start();
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(ApiConstants.heartbeatInterval, (_) {
      sendHeartbeatNow(silent: true);
    });
    _isHeartbeatActive = true;
    notifyListeners();

    if (sendImmediately) {
      await sendHeartbeatNow(silent: true);
    }
  }

  Future<ApiResponse<HeartbeatResponseData>> sendHeartbeatNow({
    bool silent = false,
    HeartbeatPlaybackPayload? playback,
  }) async {
    if (!isAuthenticated || _deviceCode.isEmpty) {
      return const ApiResponse(
        status: false,
        message: 'Sign in and set a device code before sending heartbeat',
      );
    }

    if (!silent) _setBusy(true);

    final response = await _api.sendHeartbeat(
      accessToken: _accessToken,
      deviceCode: _deviceCode,
      playback: playback,
    );

    _lastHeartbeatMessage = response.message;
    if (response.isSuccess && response.data != null) {
      _heartbeatData = response.data;
      _lastHeartbeatAt = DateTime.now();

      final device = response.data!.device;
      if (device != null && device.pairedStatus.isNotEmpty) {
        _pairingStatus = device.pairedStatus;
        await _storage.setString(StorageKeys.pairingStatus, _pairingStatus);
      } else if (device?.screenId != null || response.data!.playerSync != null) {
        _pairingStatus = 'paired';
        await _storage.setString(StorageKeys.pairingStatus, 'paired');
      }

      final sync = response.data!.playerSync;
      if (sync != null) {
        if (sync.screenId != null) {
          await _storage.setString(StorageKeys.screenId, '${sync.screenId}');
        }
        if (sync.screenName.isNotEmpty) {
          await _storage.setString(StorageKeys.screenName, sync.screenName);
        }
        if (sync.screenStatus.isNotEmpty) {
          await _storage.setString(StorageKeys.screenStatus, sync.screenStatus);
        }
      }
    } else if (!response.isSuccess) {
      final msg = response.message.toLowerCase();
      if (msg.contains('not found') ||
          msg.contains('unpaired') ||
          msg.contains('not linked')) {
        _heartbeatData = null;
        if (msg.contains('not linked') && _deviceId != null) {
          _pairingStatus = 'pending';
          await _storage.setString(StorageKeys.pairingStatus, 'pending');
        } else {
          _pairingStatus = '';
          await _storage.remove(StorageKeys.pairingStatus);
        }
      }
    }

    await refreshNativeHeartbeatStats();

    if (!silent) {
      _setBusy(false);
    } else {
      notifyListeners();
    }
    return response;
  }

  Future<ApiResponse<LoginResponseData>> login({
    required String username,
    required String password,
  }) async {
    _setBusy(true);
    _lastError = null;

    final response = await _api.login(
      username: username.trim(),
      password: password,
    );

    if (response.isSuccess && response.data != null) {
      final data = response.data!;
      _accessToken = data.accessToken;
      _accountId = data.accountId;
      _username = data.username.isNotEmpty ? data.username : username.trim();
      _onboarded = true;

      await _storage.setString(StorageKeys.accessToken, _accessToken);
      await _storage.setString(StorageKeys.accountId, _accountId);
      await _storage.setString(StorageKeys.username, _username);
      await _storage.setString(StorageKeys.onboarded, 'true');

      if (autoStartHeartbeat && _deviceCode.isNotEmpty) {
        await ensureHeartbeatRunning(sendImmediately: false);
      }
    } else {
      _lastError =
          response.message.isNotEmpty ? response.message : 'Login failed';
    }

    _setBusy(false);
    return response;
  }

  Future<ApiResponse<DeviceRegistrationData>> registerDevice(
    String code,
  ) async {
    final normalized = code.trim().toUpperCase();
    if (normalized.isEmpty) {
      return const ApiResponse(
        status: false,
        message: 'Device code is required',
      );
    }

    _setBusy(true);
    _lastError = null;

    final response = await _api.registerDevice(
      accessToken: _accessToken,
      deviceCode: normalized,
    );

    _deviceCode = normalized;
    await _storage.setString(StorageKeys.deviceCode, _deviceCode);
    _lastRegisterMessage = response.message;

    if (response.isSuccess && response.data != null) {
      final data = response.data!;
      _deviceId = data.deviceId;
      _pairingStatus = data.pairingStatus;
      if (data.deviceCode.isNotEmpty) {
        _deviceCode = data.deviceCode;
        await _storage.setString(StorageKeys.deviceCode, _deviceCode);
      }
      await _storage.setString(StorageKeys.deviceId, '${data.deviceId}');
      await _storage.setString(StorageKeys.pairingStatus, _pairingStatus);
      if (data.screenId != null && data.screenId!.isNotEmpty) {
        await _storage.setString(StorageKeys.screenId, data.screenId!);
      }
      if (data.screenName != null && data.screenName!.isNotEmpty) {
        await _storage.setString(StorageKeys.screenName, data.screenName!);
      }

      if (autoStartHeartbeat) {
        await ensureHeartbeatRunning(sendImmediately: false);
      }
    } else {
      _lastError = response.message.isNotEmpty
          ? response.message
          : 'Device registration failed';
    }

    _setBusy(false);
    return response;
  }

  Future<void> setLocalDeviceCode(String code) async {
    _deviceCode = code.trim().toUpperCase();
    await _storage.setString(StorageKeys.deviceCode, _deviceCode);
    notifyListeners();
  }

  void _appendApiLog(ApiLogEntry entry) {
    _apiLogs.insert(0, entry);
    if (_apiLogs.length > 50) {
      _apiLogs.removeRange(50, _apiLogs.length);
    }
    notifyListeners();
  }

  void clearLogs() {
    _apiLogs.clear();
    notifyListeners();
  }

  Future<void> logout() async {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _isHeartbeatActive = false;
    await _heartbeatScheduler.stop();

    _accessToken = '';
    _accountId = '';
    _username = '';
    _deviceId = null;
    _pairingStatus = '';
    _lastRegisterMessage = '';
    _heartbeatData = null;
    _lastHeartbeatMessage = '';
    _lastHeartbeatAt = null;
    _nativeHeartbeatStats = const {};
    _lastError = null;
    _apiLogs.clear();

    _deviceCode = _deviceInfo?.deviceCode ?? '';

    await _storage.remove(StorageKeys.accessToken);
    await _storage.remove(StorageKeys.accountId);
    await _storage.remove(StorageKeys.username);
    await _storage.remove(StorageKeys.deviceId);
    await _storage.remove(StorageKeys.pairingStatus);
    await _storage.remove(StorageKeys.screenId);
    await _storage.remove(StorageKeys.screenName);
    await _storage.remove(StorageKeys.screenStatus);
    if (_deviceCode.isNotEmpty) {
      await _storage.setString(StorageKeys.deviceCode, _deviceCode);
    } else {
      await _storage.remove(StorageKeys.deviceCode);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _heartbeatTimer?.cancel();
    _heartbeatScheduler.setOnPermissionsUpdated(null);
    super.dispose();
  }

  void _setBusy(bool value) {
    _isBusy = value;
    notifyListeners();
  }
}
