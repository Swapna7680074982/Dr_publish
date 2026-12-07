import 'package:flutter/services.dart';

abstract class KeyValueStorage {
  Future<Map<String, String>> loadAll();
  Future<void> setString(String key, String value);
  Future<void> remove(String key);
  Future<void> clear();
}

class InMemoryStorage implements KeyValueStorage {
  final Map<String, String> _store = {};

  @override
  Future<Map<String, String>> loadAll() async => Map<String, String>.from(_store);

  @override
  Future<void> setString(String key, String value) async {
    _store[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    _store.remove(key);
  }

  @override
  Future<void> clear() async {
    _store.clear();
  }
}

/// Bridges directly to native Android SharedPreferences via MethodChannel.
class SessionStorage implements KeyValueStorage {
  SessionStorage({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.azista.dr_publish/storage');

  final MethodChannel _channel;

  @override
  Future<Map<String, String>> loadAll() async {
    try {
      final result = await _channel
          .invokeMapMethod<String, String>('getAll')
          .timeout(const Duration(seconds: 2));
      return result ?? const <String, String>{};
    } catch (_) {
      return const <String, String>{};
    }
  }

  @override
  Future<void> setString(String key, String value) async {
    try {
      await _channel.invokeMethod<bool>('setString', {
        'key': key,
        'value': value,
      }).timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  @override
  Future<void> remove(String key) async {
    try {
      await _channel
          .invokeMethod<bool>('remove', {'key': key})
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  @override
  Future<void> clear() async {
    try {
      await _channel
          .invokeMethod<bool>('clear')
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
  }
}

class StorageKeys {
  StorageKeys._();

  static const String accessToken = 'access_token';
  static const String accountId = 'account_id';
  static const String username = 'username';
  static const String deviceCode = 'device_code';
  static const String deviceId = 'device_id';
  static const String pairingStatus = 'pairing_status';
  static const String screenId = 'screen_id';
  static const String screenName = 'screen_name';
  static const String screenStatus = 'screen_status';
  static const String screenAction = 'screen_action';
  static const String lastSyncMessage = 'last_sync_message';
  static const String contentEndpoint = 'content_endpoint';
  static const String onboarded = 'onboarded';
}
