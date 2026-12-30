import 'package:flutter/services.dart';

abstract class MediaCacheService {
  void setOnCacheUpdated(VoidCallback? callback);
  Future<Map<String, String>> syncMedia({
    required List<String> videoUrls,
    required List<String> imageUrls,
  });
  Future<Map<String, String>> getCachedPaths({
    required List<String> videoUrls,
    required List<String> imageUrls,
  });
  Future<void> clearMedia();
}

class PlatformMediaCacheService implements MediaCacheService {
  PlatformMediaCacheService({MethodChannel? channel})
      : _channel =
            channel ?? const MethodChannel('com.azista.dr_publish/media_cache');

  final MethodChannel _channel;
  VoidCallback? _onCacheUpdated;

  @override
  void setOnCacheUpdated(VoidCallback? callback) {
    _onCacheUpdated = callback;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onMediaCacheUpdated') {
        _onCacheUpdated?.call();
      }
    });
  }

  @override
  Future<Map<String, String>> syncMedia({
    required List<String> videoUrls,
    required List<String> imageUrls,
  }) async {
    try {
      final raw = await _channel.invokeMapMethod<String, String>('syncMedia', {
        'videoUrls': videoUrls,
        'imageUrls': imageUrls,
      });
      return raw ?? const {};
    } catch (_) {
      return const {};
    }
  }

  @override
  Future<Map<String, String>> getCachedPaths({
    required List<String> videoUrls,
    required List<String> imageUrls,
  }) async {
    try {
      final raw =
          await _channel.invokeMapMethod<String, String>('getCachedPaths', {
        'videoUrls': videoUrls,
        'imageUrls': imageUrls,
      });
      return raw ?? const {};
    } catch (_) {
      return const {};
    }
  }

  @override
  Future<void> clearMedia() async {
    try {
      await _channel.invokeMethod<bool>('clearMedia');
    } catch (_) {}
  }
}

class FakeMediaCacheService implements MediaCacheService {
  @override
  void setOnCacheUpdated(VoidCallback? callback) {}

  @override
  Future<Map<String, String>> syncMedia({
    required List<String> videoUrls,
    required List<String> imageUrls,
  }) async =>
      const {};

  @override
  Future<Map<String, String>> getCachedPaths({
    required List<String> videoUrls,
    required List<String> imageUrls,
  }) async =>
      const {};

  @override
  Future<void> clearMedia() async {}
}
