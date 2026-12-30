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
import '../models/playback_log_models.dart';
import '../services/device_info_service.dart';
import '../services/dr_publish_api_service.dart';
import '../services/heartbeat_scheduler_service.dart';
import '../services/media_cache_service.dart';

class AppController extends ChangeNotifier {
  AppController({
    DrPublishApiService? apiService,
    KeyValueStorage? storage,
    DeviceInfoService? deviceInfoService,
    HeartbeatSchedulerService? heartbeatScheduler,
    MediaCacheService? mediaCacheService,
    this.autoStartHeartbeat = true,
  })  : _api = apiService ?? DrPublishApiService(),
        _storage = storage ?? SessionStorage(),
        _deviceInfoService = deviceInfoService ?? PlatformDeviceInfoService(),
        _heartbeatScheduler =
            heartbeatScheduler ?? PlatformHeartbeatSchedulerService(),
        _mediaCache = mediaCacheService ?? PlatformMediaCacheService() {
    _api.onApiLog = _appendApiLog;
    _heartbeatScheduler.setOnPermissionsUpdated(refreshNativeHeartbeatStats);
    _mediaCache.setOnCacheUpdated(_refreshCachedMediaPaths);
  }

  final DrPublishApiService _api;
  final KeyValueStorage _storage;
  final DeviceInfoService _deviceInfoService;
  final HeartbeatSchedulerService _heartbeatScheduler;
  final MediaCacheService _mediaCache;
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
  String _cachedHeartbeatJson = '';
  String _lastPlaylistSignature = '';
  Map<String, String> _cachedMediaPaths = const {};
  String _lastHeartbeatMessage = '';
  DateTime? _lastHeartbeatAt;
  bool _isHeartbeatActive = false;
  bool _batteryOptimizationIgnored = false;
  bool _isDefaultLauncher = false;
  bool _autoLaunchEnabled = true;
  bool _canDrawOverlays = true;
  bool _hasDismissedSettings = false;
  Map<String, String> _nativeHeartbeatStats = const {};

  PlaybackLogsResponseData? _playbackLogsData;
  List<PlaybackLogRecord> _playbackLogItems = [];
  bool _isLoadingPlaybackLogs = false;
  bool _isLoadingMorePlaybackLogs = false;
  int _playbackLogsRequestId = 0;
  String _playbackLogsMessage = '';
  String? _playbackLogsError;
  DateTime? _lastPlaybackLogsFetchedAt;
  DateTime? _selectedPlaybackLogDate;

  static DateTime _dateOnly(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  static String formatDateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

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
  String get lastPlaylistSignature => _lastPlaylistSignature;
  String? cachedMediaPath(String url) => _cachedMediaPaths[url.trim()];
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

  PlaybackLogsResponseData? get playbackLogsData => _playbackLogsData;
  PlaybackLogsPagination? get playbackLogsPagination =>
      _playbackLogsData?.pagination;
  List<PlaybackLogRecord> get playbackLogs =>
      List.unmodifiable(_playbackLogItems);
  DateTime? get selectedPlaybackLogDate => _selectedPlaybackLogDate;
  String? get selectedPlaybackLogDateKey => _selectedPlaybackLogDate == null
      ? null
      : formatDateKey(_selectedPlaybackLogDate!);
  bool get hasPlaybackLogDateFilter => _selectedPlaybackLogDate != null;
  bool get hasMorePlaybackLogs {
    if (_selectedPlaybackLogDate != null) return false;
    final pagination = _playbackLogsData?.pagination;
    if (pagination == null) return false;
    return pagination.hasMore && !pagination.isLastPage;
  }

  int get totalPlaybackLogs => _playbackLogsData?.totalLogs ?? 0;
  bool get isLoadingPlaybackLogs => _isLoadingPlaybackLogs;
  bool get isLoadingMorePlaybackLogs => _isLoadingMorePlaybackLogs;
  String get playbackLogsMessage => _playbackLogsMessage;
  String? get playbackLogsError => _playbackLogsError;
  DateTime? get lastPlaybackLogsFetchedAt => _lastPlaybackLogsFetchedAt;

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
    _cachedHeartbeatJson = data[StorageKeys.cachedHeartbeatJson] ?? '';
    _lastPlaylistSignature = data[StorageKeys.cachedPlaylistSignature] ?? '';

    if (_deviceCode.isEmpty &&
        _deviceInfo != null &&
        _deviceInfo!.deviceCode.isNotEmpty) {
      _deviceCode = _deviceInfo!.deviceCode;
      await _storage.setString(StorageKeys.deviceCode, _deviceCode);
    }

    await refreshNativeHeartbeatStats();
    await _restoreCachedHeartbeatData();
    _initialized = true;
    notifyListeners();

    if (autoStartHeartbeat && isAuthenticated && _deviceCode.isNotEmpty) {
      await ensureHeartbeatRunning(sendImmediately: false);
    }
  }

  static String buildSyncSignature(HeartbeatPlayerSync? sync) {
    if (sync == null) return '';
    return '${sync.screenStatus}|${sync.orientation}|${sync.mode}|'
        '${sync.content.map((c) => '${c.creativeId}:${c.schedulerId}:${c.type}:${c.url}:${c.duration}:${c.loopCount}:${c.loopLabel}').join(',')}';
  }

  Future<void> _restoreCachedHeartbeatData() async {
    if (_heartbeatData != null) return;
    // Prefer dedicated offline playlist DB (never overwritten by failed heartbeats),
    // falling back to native heartbeat body for older installs.
    final candidates = [
      _cachedHeartbeatJson,
      _nativeHeartbeatStats['body'] ?? '',
    ];
    for (final raw in candidates) {
      if (raw.trim().isEmpty) continue;
      try {
        final decoded = JsonParse.asMap(jsonDecode(raw));
        if (decoded == null) continue;
        final hb = HeartbeatResponseData.tryFromDynamic(decoded['data']);
        if (hb != null && hb.playerSync != null) {
          _heartbeatData = hb;
          _lastHeartbeatMessage = JsonParse.asString(decoded['message']);
          _lastPlaylistSignature = buildSyncSignature(hb.playerSync);
          if (_cachedHeartbeatJson.isEmpty) {
            _cachedHeartbeatJson = raw;
            await _storage.setString(StorageKeys.cachedHeartbeatJson, raw);
            await _storage.setString(
              StorageKeys.cachedPlaylistSignature,
              _lastPlaylistSignature,
            );
          }
          await _syncMediaCacheForCurrentPlaylist();
          return;
        }
      } catch (_) {}
    }
  }

  Future<void> _syncMediaCacheForCurrentPlaylist() async {
    final items = _heartbeatData?.playerSync?.content ?? const [];
    final videoUrls = <String>[
      for (final item in items)
        if (item.isVideo && item.url.isNotEmpty) item.url,
    ];
    final imageUrls = <String>[
      for (final item in items)
        if (item.isImage && item.url.isNotEmpty) item.url,
    ];
    _cachedMediaPaths = await _mediaCache.syncMedia(
      videoUrls: videoUrls,
      imageUrls: imageUrls,
    );
  }

  Future<void> _refreshCachedMediaPaths() async {
    final items = _heartbeatData?.playerSync?.content ?? const [];
    if (items.isEmpty) return;
    final videoUrls = <String>[
      for (final item in items)
        if (item.isVideo && item.url.isNotEmpty) item.url,
    ];
    final imageUrls = <String>[
      for (final item in items)
        if (item.isImage && item.url.isNotEmpty) item.url,
    ];
    final updated = await _mediaCache.getCachedPaths(
      videoUrls: videoUrls,
      imageUrls: imageUrls,
    );
    if (!mapEquals(updated, _cachedMediaPaths)) {
      _cachedMediaPaths = updated;
      notifyListeners();
    }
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
    _nativeHeartbeatStats = await _heartbeatScheduler.getLastNativeStats();
    _batteryOptimizationIgnored =
        await _heartbeatScheduler.isBatteryOptimizationIgnored();
    _isDefaultLauncher = await _heartbeatScheduler.isDefaultLauncher();
    _autoLaunchEnabled = await _heartbeatScheduler.isAutoLaunchEnabled();
    _canDrawOverlays = await _heartbeatScheduler.canDrawOverlays();
    _hasDismissedSettings = await _heartbeatScheduler.hasDismissedSettings();
    _isHeartbeatActive =
        _heartbeatTimer != null || await _heartbeatScheduler.isRunning();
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
      final incoming = response.data!;
      final incomingSync = incoming.playerSync;
      _lastHeartbeatAt = DateTime.now();

      if (incomingSync != null) {
        final newSig = buildSyncSignature(incomingSync);
        final rawBody = response.rawBody ?? '';
        final isChanged =
            _heartbeatData?.playerSync == null || newSig != _lastPlaylistSignature;

        if (isChanged) {
          // New playlist data from API: replace local DB and sync/replace cached files.
          _heartbeatData = incoming;
          _lastPlaylistSignature = newSig;
          if (rawBody.isNotEmpty) {
            _cachedHeartbeatJson = rawBody;
            await _storage.setString(
              StorageKeys.cachedHeartbeatJson,
              rawBody,
            );
          }
          await _storage.setString(
            StorageKeys.cachedPlaylistSignature,
            newSig,
          );
          await _syncMediaCacheForCurrentPlaylist();
        } else {
          // Same playlist data: keep playing from local DB/files, ensure nothing is missing.
          _heartbeatData = HeartbeatResponseData(
            device: incoming.device ?? _heartbeatData?.device,
            playerSync: _heartbeatData!.playerSync,
            playback: incoming.playback,
          );
          if (_cachedHeartbeatJson.isEmpty && rawBody.isNotEmpty) {
            _cachedHeartbeatJson = rawBody;
            await _storage.setString(
              StorageKeys.cachedHeartbeatJson,
              rawBody,
            );
            await _storage.setString(
              StorageKeys.cachedPlaylistSignature,
              newSig,
            );
          }
          await _syncMediaCacheForCurrentPlaylist();
        }
      } else {
        // Response had no player_sync: preserve existing local playlist for offline playback.
        _heartbeatData = HeartbeatResponseData(
          device: incoming.device ?? _heartbeatData?.device,
          playerSync: _heartbeatData?.playerSync,
          playback: incoming.playback,
        );
      }

      final device = incoming.device;
      if (device != null && device.pairedStatus.isNotEmpty) {
        _pairingStatus = device.pairedStatus;
        await _storage.setString(StorageKeys.pairingStatus, _pairingStatus);
      } else if (device?.screenId != null || incoming.playerSync != null) {
        _pairingStatus = 'paired';
        await _storage.setString(StorageKeys.pairingStatus, 'paired');
      }

      final sync = incoming.playerSync;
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
      if (msg.contains('not found') || msg.contains('unpaired')) {
        _pairingStatus = '';
        _heartbeatData = null;
        _cachedHeartbeatJson = '';
        _lastPlaylistSignature = '';
        _cachedMediaPaths = const {};
        await _storage.remove(StorageKeys.pairingStatus);
        await _storage.remove(StorageKeys.cachedHeartbeatJson);
        await _storage.remove(StorageKeys.cachedPlaylistSignature);
        await _mediaCache.clearMedia();
      }
      // On network / offline errors, keep local DB playlist and cached videos untouched.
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

      if (_deviceCode.isEmpty &&
          _deviceInfo != null &&
          _deviceInfo!.deviceCode.isNotEmpty) {
        _deviceCode = _deviceInfo!.deviceCode;
        await _storage.setString(StorageKeys.deviceCode, _deviceCode);
      }

      if (_deviceCode.isNotEmpty) {
        await registerDevice(_deviceCode);
      } else if (autoStartHeartbeat) {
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
      _pairingStatus = data.pairingStatus.isNotEmpty
          ? data.pairingStatus
          : ((data.screenId != null && data.screenId!.isNotEmpty)
              ? 'paired'
              : '');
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
        await ensureHeartbeatRunning(sendImmediately: true);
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

  Future<ApiResponse<PlaybackLogsResponseData>> setPlaybackLogDate(
    DateTime? date,
  ) async {
    final normalized = date == null ? null : _dateOnly(date);
    if (_selectedPlaybackLogDate == normalized && _playbackLogsData != null) {
      return ApiResponse<PlaybackLogsResponseData>(
        status: true,
        message: _playbackLogsMessage,
        data: _playbackLogsData,
      );
    }
    _selectedPlaybackLogDate = normalized;
    _playbackLogItems = [];
    _playbackLogsData = null;
    _playbackLogsError = null;
    _isLoadingMorePlaybackLogs = false;
    notifyListeners();
    return fetchPlaybackLogs(force: true);
  }

  void clearLogs() {
    _apiLogs.clear();
    notifyListeners();
  }

  Future<ApiResponse<PlaybackLogsResponseData>> fetchPlaybackLogs({
    bool force = false,
  }) async {
    if (!isAuthenticated || _deviceCode.isEmpty) {
      const response = ApiResponse<PlaybackLogsResponseData>(
        status: false,
        message: 'Sign in and set a device code to fetch playback logs',
      );
      _playbackLogsError = response.message;
      _playbackLogsMessage = response.message;
      notifyListeners();
      return response;
    }

    if (_isLoadingPlaybackLogs && !force) {
      return ApiResponse<PlaybackLogsResponseData>(
        status: _playbackLogsData != null,
        message: _playbackLogsMessage,
        data: _playbackLogsData,
      );
    }

    final requestId = ++_playbackLogsRequestId;
    _isLoadingPlaybackLogs = true;
    _isLoadingMorePlaybackLogs = false;
    _playbackLogsError = null;
    notifyListeners();

    final dateKey = selectedPlaybackLogDateKey;
    final response = await _api.getPlaybackLogs(
      accessToken: _accessToken,
      deviceCode: _deviceCode,
      date: dateKey,
      page: dateKey == null ? 1 : null,
    );

    if (requestId != _playbackLogsRequestId) {
      return response;
    }

    _playbackLogsMessage = response.message;
    if (response.isSuccess && response.data != null) {
      var latestData = response.data!;
      final collected = List<PlaybackLogRecord>.from(latestData.logs);
      final seenIds = collected
          .map((e) => e.playbackLogId)
          .whereType<int>()
          .toSet();

      _playbackLogsData = latestData;
      _playbackLogItems = List<PlaybackLogRecord>.from(collected);
      _playbackLogsError = null;
      _lastPlaybackLogsFetchedAt = DateTime.now();

      // When a date filter is active, automatically fetch all remaining pages
      // so the full day's logs are shown without manual pagination.
      if (dateKey != null) {
        var safetyCount = 0;
        const maxAutoPages = 50;
        while (safetyCount < maxAutoPages) {
          final pagination = latestData.pagination;
          if (pagination == null ||
              !pagination.hasMore ||
              pagination.isLastPage) {
            break;
          }
          final nextPage = pagination.nextPage ?? (pagination.currentPage + 1);
          if (nextPage <= pagination.currentPage) {
            break;
          }

          notifyListeners();
          final nextRes = await _api.getPlaybackLogs(
            accessToken: _accessToken,
            deviceCode: _deviceCode,
            date: dateKey,
            page: nextPage,
          );
          if (requestId != _playbackLogsRequestId) {
            return nextRes;
          }
          if (!nextRes.isSuccess || nextRes.data == null) {
            _playbackLogsError = nextRes.message.isNotEmpty
                ? nextRes.message
                : 'Failed to load all playback logs for $dateKey';
            break;
          }

          latestData = nextRes.data!;
          if (latestData.logs.isEmpty) {
            break;
          }
          var addedAny = false;
          for (final item in latestData.logs) {
            final id = item.playbackLogId;
            if (id == null || seenIds.add(id)) {
              collected.add(item);
              addedAny = true;
            }
          }
          _playbackLogsData = latestData;
          _playbackLogItems = List<PlaybackLogRecord>.from(collected);
          _lastPlaybackLogsFetchedAt = DateTime.now();
          if (!addedAny) {
            break;
          }
          safetyCount++;
        }
      }
    } else {
      _playbackLogsError = response.message.isNotEmpty
          ? response.message
          : 'Failed to load playback logs';
    }

    _isLoadingPlaybackLogs = false;
    notifyListeners();
    return response;
  }

  Future<ApiResponse<PlaybackLogsResponseData>> loadMorePlaybackLogs() async {
    if (!isAuthenticated ||
        _deviceCode.isEmpty ||
        _selectedPlaybackLogDate != null ||
        !hasMorePlaybackLogs ||
        _isLoadingPlaybackLogs ||
        _isLoadingMorePlaybackLogs) {
      return ApiResponse<PlaybackLogsResponseData>(
        status: _playbackLogsData != null,
        message: _playbackLogsMessage,
        data: _playbackLogsData,
      );
    }

    final pagination = _playbackLogsData?.pagination;
    final nextPage =
        pagination?.nextPage ?? ((pagination?.currentPage ?? 1) + 1);
    final requestId = ++_playbackLogsRequestId;

    _isLoadingMorePlaybackLogs = true;
    _playbackLogsError = null;
    notifyListeners();

    final response = await _api.getPlaybackLogs(
      accessToken: _accessToken,
      deviceCode: _deviceCode,
      page: nextPage,
    );

    if (requestId != _playbackLogsRequestId) {
      return response;
    }

    _playbackLogsMessage = response.message;
    if (response.isSuccess && response.data != null) {
      final existingIds = _playbackLogItems
          .map((e) => e.playbackLogId)
          .whereType<int>()
          .toSet();
      final appended = <PlaybackLogRecord>[
        ..._playbackLogItems,
        for (final item in response.data!.logs)
          if (item.playbackLogId == null ||
              !existingIds.contains(item.playbackLogId))
            item,
      ];
      _playbackLogItems = appended;
      _playbackLogsData = response.data;
      _playbackLogsError = null;
      _lastPlaybackLogsFetchedAt = DateTime.now();
    } else {
      _playbackLogsError = response.message.isNotEmpty
          ? response.message
          : 'Failed to load more playback logs';
    }

    _isLoadingMorePlaybackLogs = false;
    notifyListeners();
    return response;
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
    _cachedHeartbeatJson = '';
    _lastPlaylistSignature = '';
    _cachedMediaPaths = const {};
    _lastHeartbeatMessage = '';
    _lastHeartbeatAt = null;
    _nativeHeartbeatStats = const {};
    _playbackLogsRequestId++;
    _playbackLogsData = null;
    _playbackLogItems = [];
    _isLoadingPlaybackLogs = false;
    _isLoadingMorePlaybackLogs = false;
    _playbackLogsMessage = '';
    _playbackLogsError = null;
    _lastPlaybackLogsFetchedAt = null;
    _selectedPlaybackLogDate = null;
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
    await _storage.remove(StorageKeys.cachedHeartbeatJson);
    await _storage.remove(StorageKeys.cachedPlaylistSignature);
    await _mediaCache.clearMedia();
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
    _mediaCache.setOnCacheUpdated(null);
    super.dispose();
  }

  void _setBusy(bool value) {
    _isBusy = value;
    notifyListeners();
  }
}
