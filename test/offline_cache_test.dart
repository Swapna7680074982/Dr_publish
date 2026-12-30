import 'dart:convert';
import 'dart:io';

import 'package:dr_publish/core/storage/session_storage.dart';
import 'package:dr_publish/services/device_info_service.dart';
import 'package:dr_publish/services/dr_publish_api_service.dart';
import 'package:dr_publish/services/heartbeat_scheduler_service.dart';
import 'package:dr_publish/services/media_cache_service.dart';
import 'package:dr_publish/state/app_controller.dart';
import 'package:dr_publish/models/device_info.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeHttpTransport implements HttpTransport {
  HttpTransportResponse Function(Uri uri, Map<String, dynamic> body)? handler;

  @override
  Future<HttpTransportResponse> postJson(
    Uri uri, {
    required Map<String, String> headers,
    required Map<String, dynamic> body,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    return handler!(uri, body);
  }
}

class _FakeDeviceInfoService implements DeviceInfoService {
  @override
  Future<DeviceInfo?> loadDeviceInfo() async => const DeviceInfo(
        deviceCode: 'TESTCODE',
        hardwareId: 'hw123',
        manufacturer: 'Test',
        brand: 'Test',
        model: 'V2118A',
        device: 'ceres-aw',
        osName: 'Android',
        osVersion: '10',
        sdkLabel: 'API 29',
        packageName: 'com.azista.dr_publish',
        appName: 'dr_publish',
        appVersion: '1.0.0',
        buildNumber: '1',
      );
}

class _RecordingMediaCacheService implements MediaCacheService {
  final List<({List<String> videos, List<String> images})> syncCalls = [];
  int clearCalls = 0;
  Map<String, String> nextPaths = {};

  @override
  void setOnCacheUpdated(VoidCallback? callback) {}

  @override
  Future<Map<String, String>> syncMedia({
    required List<String> videoUrls,
    required List<String> imageUrls,
  }) async {
    syncCalls.add((
      videos: List<String>.from(videoUrls),
      images: List<String>.from(imageUrls),
    ));
    return Map<String, String>.from(nextPaths);
  }

  @override
  Future<Map<String, String>> getCachedPaths({
    required List<String> videoUrls,
    required List<String> imageUrls,
  }) async =>
      Map<String, String>.from(nextPaths);

  @override
  Future<void> clearMedia() async {
    clearCalls++;
    nextPaths = {};
  }
}

String _heartbeatJson({
  required String videoUrl,
  required String imageUrl,
  String lastSeen = '2026-12-30 10:00:00',
  String screenStatus = 'on',
}) {
  return jsonEncode({
    'status': true,
    'message': 'Heartbeat ok',
    'data': {
      'device': {
        'device_code': 'TESTCODE',
        'screen_id': 20,
        'paired_status': 'paired',
        'device_status': 'online',
        'last_seen': lastSeen,
      },
      'player_sync': {
        'device_code': 'TESTCODE',
        'screen_id': 20,
        'screen_name': 'Lobby Screen',
        'screen_status': screenStatus,
        'orientation': 'portrait',
        'mode': 'playlist',
        'content': [
          {
            'creative_id': 1,
            'scheduler_id': 10,
            'playlist_name': 'Morning',
            'play_mode': 'sequence',
            'overwrite': 0,
            'type': 'video',
            'name': 'Promo Video',
            'url': videoUrl,
            'duration': 15,
            'loop_count': 1,
          },
          {
            'creative_id': 2,
            'scheduler_id': 10,
            'playlist_name': 'Morning',
            'play_mode': 'sequence',
            'overwrite': 0,
            'type': 'image',
            'name': 'Banner',
            'url': imageUrl,
            'duration': 10,
            'loop_count': 1,
          },
        ],
      },
    },
  });
}

void main() {
  test('Persists device link + playlist locally, keeps playing offline, replaces only on new API data', () async {
    final storage = InMemoryStorage();
    final transport = _FakeHttpTransport();
    final mediaCache = _RecordingMediaCacheService();
    final scheduler = FakeHeartbeatSchedulerService();

    const v1 = 'https://wellvgo.com/media/v1.mp4';
    const i1 = 'https://wellvgo.com/media/i1.jpg';
    const v2 = 'https://wellvgo.com/media/v2.mp4';
    const i2 = 'https://wellvgo.com/media/i2.jpg';

    transport.handler = (uri, body) {
      if (uri.path.endsWith('/auth/login')) {
        return HttpTransportResponse(
          statusCode: 200,
          body: jsonEncode({
            'status': true,
            'message': 'Logged in',
            'data': {
              'access_token': 'tok_123',
              'account_id': '6',
              'username': 'admin',
            },
          }),
        );
      }
      if (uri.path.endsWith('/device/register')) {
        return HttpTransportResponse(
          statusCode: 200,
          body: jsonEncode({
            'status': true,
            'message': 'Registered',
            'data': {
              'device_id': 26,
              'device_code': 'TESTCODE',
              'pairing_status': 'paired',
              'screen_id': '20',
              'screen_name': 'Lobby Screen',
            },
          }),
        );
      }
      return HttpTransportResponse(
        statusCode: 200,
        body: _heartbeatJson(videoUrl: v1, imageUrl: i1),
      );
    };

    mediaCache.nextPaths = {
      v1: '/files/video_cache/v1.mp4',
      i1: '/files/image_cache/i1.jpg',
    };

    final controller = AppController(
      apiService: DrPublishApiService(transport: transport),
      storage: storage,
      deviceInfoService: _FakeDeviceInfoService(),
      heartbeatScheduler: scheduler,
      mediaCacheService: mediaCache,
      autoStartHeartbeat: false,
    );

    await controller.initialize();
    final loginRes = await controller.login(username: 'admin', password: 'pw');
    expect(loginRes.isSuccess, isTrue);
    expect(controller.isDevicePaired, isTrue);

    final hbRes1 = await controller.sendHeartbeatNow(silent: true);
    expect(hbRes1.isSuccess, isTrue);
    expect(controller.heartbeatData?.playerSync?.content.length, 2);
    expect(controller.cachedMediaPath(v1), '/files/video_cache/v1.mp4');
    expect(controller.cachedMediaPath(i1), '/files/image_cache/i1.jpg');
    final savedDbV1 = (await storage.loadAll())[StorageKeys.cachedHeartbeatJson];
    expect(savedDbV1, isNotNull);
    expect(savedDbV1, contains(v1));
    final firstSig = controller.lastPlaylistSignature;

    // 2) Next API call returns SAME playlist (only last_seen differs): keeps local DB untouched.
    transport.handler = (uri, body) => HttpTransportResponse(
          statusCode: 200,
          body: _heartbeatJson(
            videoUrl: v1,
            imageUrl: i1,
            lastSeen: '2026-12-30 10:05:00',
          ),
        );
    final prevSyncObject = controller.heartbeatData!.playerSync;
    await controller.sendHeartbeatNow(silent: true);
    expect(controller.lastPlaylistSignature, firstSig);
    expect(identical(controller.heartbeatData!.playerSync, prevSyncObject), isTrue);

    // 3) Next API call fails (NO INTERNET): device stays paired and playlist stays intact.
    transport.handler = (uri, body) => throw const SocketException('No route to host');
    final offlineRes = await controller.sendHeartbeatNow(silent: true);
    expect(offlineRes.isSuccess, isFalse);
    expect(controller.isDevicePaired, isTrue);
    expect(controller.heartbeatData?.playerSync?.content.first.url, v1);
    expect(mediaCache.clearCalls, 0);

    // 4) Full app restart while STILL offline: restores pairing + playlist + local paths from DB.
    final offlineRestartController = AppController(
      apiService: DrPublishApiService(transport: transport),
      storage: storage,
      deviceInfoService: _FakeDeviceInfoService(),
      heartbeatScheduler: scheduler,
      mediaCacheService: mediaCache,
      autoStartHeartbeat: false,
    );
    await offlineRestartController.initialize();
    expect(offlineRestartController.isAuthenticated, isTrue);
    expect(offlineRestartController.isDevicePaired, isTrue);
    expect(offlineRestartController.heartbeatData?.playerSync?.content.length, 2);
    expect(offlineRestartController.heartbeatData?.playerSync?.content.first.url, v1);
    expect(offlineRestartController.cachedMediaPath(v1), '/files/video_cache/v1.mp4');
    offlineRestartController.dispose();

    // 5) Response without player_sync preserves existing local playlist.
    transport.handler = (uri, body) => HttpTransportResponse(
          statusCode: 200,
          body: jsonEncode({
            'status': true,
            'message': 'Event logged',
            'data': {
              'device': {
                'device_code': 'TESTCODE',
                'screen_id': 20,
                'paired_status': 'paired',
                'device_status': 'online',
                'last_seen': '2026-12-30 10:08:00',
              },
            },
          }),
        );
    await controller.sendHeartbeatNow(silent: true);
    expect(controller.heartbeatData?.playerSync?.content.first.url, v1);

    // 6) Next API call gives NEW data: replaces local DB and syncs new media URLs.
    mediaCache.nextPaths = {
      v2: '/files/video_cache/v2.mp4',
      i2: '/files/image_cache/i2.jpg',
    };
    transport.handler = (uri, body) => HttpTransportResponse(
          statusCode: 200,
          body: _heartbeatJson(videoUrl: v2, imageUrl: i2),
        );
    await controller.sendHeartbeatNow(silent: true);
    expect(controller.lastPlaylistSignature, isNot(firstSig));
    expect(controller.heartbeatData?.playerSync?.content.first.url, v2);
    expect(controller.cachedMediaPath(v2), '/files/video_cache/v2.mp4');
    expect(mediaCache.syncCalls.last.videos, [v2]);
    expect(mediaCache.syncCalls.last.images, [i2]);
    final savedDbV2 = (await storage.loadAll())[StorageKeys.cachedHeartbeatJson];
    expect(savedDbV2, contains(v2));

    // 7) Logout clears local DB + media cache.
    await controller.logout();
    expect(controller.isDevicePaired, isFalse);
    expect(controller.heartbeatData, isNull);
    expect((await storage.loadAll())[StorageKeys.cachedHeartbeatJson], isNull);
    expect(mediaCache.clearCalls, 1);
    controller.dispose();
  });
}
