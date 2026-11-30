import 'package:flutter/foundation.dart';

import '../core/storage/session_storage.dart';
import '../models/api_response.dart';
import '../models/auth_models.dart';
import '../models/device_info.dart';
import '../models/device_models.dart';
import '../services/device_info_service.dart';
import '../services/dr_publish_api_service.dart';

class AppController extends ChangeNotifier {
  AppController({
    DrPublishApiService? apiService,
    KeyValueStorage? storage,
    DeviceInfoService? deviceInfoService,
  })  : _api = apiService ?? DrPublishApiService(),
        _storage = storage ?? SessionStorage(),
        _deviceInfoService = deviceInfoService ?? PlatformDeviceInfoService() {
    _api.onApiLog = _appendApiLog;
  }

  final DrPublishApiService _api;
  final KeyValueStorage _storage;
  final DeviceInfoService _deviceInfoService;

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

  List<ApiLogEntry> get apiLogs => List.unmodifiable(_apiLogs);

  Future<void> initialize() async {
    if (_initialized) return;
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

    _initialized = true;
    notifyListeners();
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
    notifyListeners();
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
    _accessToken = '';
    _accountId = '';
    _username = '';
    _deviceId = null;
    _pairingStatus = '';
    _lastRegisterMessage = '';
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
    if (_deviceCode.isNotEmpty) {
      await _storage.setString(StorageKeys.deviceCode, _deviceCode);
    } else {
      await _storage.remove(StorageKeys.deviceCode);
    }
    notifyListeners();
  }

  void _setBusy(bool value) {
    _isBusy = value;
    notifyListeners();
  }
}
