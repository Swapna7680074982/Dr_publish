import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dr_publish/core/constants/api_constants.dart';
import 'package:dr_publish/core/storage/session_storage.dart';
import 'package:dr_publish/main.dart';
import 'package:dr_publish/models/device_info.dart';
import 'package:dr_publish/models/heartbeat_models.dart';
import 'package:dr_publish/screens/home_screen.dart';
import 'package:dr_publish/screens/login_screen.dart';
import 'package:dr_publish/screens/player_screen.dart';
import 'package:dr_publish/services/device_info_service.dart';
import 'package:dr_publish/services/dr_publish_api_service.dart';
import 'package:dr_publish/services/heartbeat_scheduler_service.dart';
import 'package:dr_publish/state/app_controller.dart';

class FakeDeviceInfoService implements DeviceInfoService {
  FakeDeviceInfoService(this.info);

  DeviceInfo info;

  @override
  Future<DeviceInfo?> loadDeviceInfo() async => info;
}

class FakeHttpTransport implements HttpTransport {
  final List<({Uri uri, Map<String, String> headers, Map<String, dynamic> body})>
      requests = [];
  HttpTransportResponse Function(
    Uri uri,
    Map<String, String> headers,
    Map<String, dynamic> body,
  )? handler;

  @override
  Future<HttpTransportResponse> postJson(
    Uri uri, {
    required Map<String, String> headers,
    required Map<String, dynamic> body,
    Duration timeout = ApiConstants.requestTimeout,
  }) async {
    requests.add((uri: uri, headers: headers, body: body));
    if (handler != null) {
      return handler!(uri, headers, body);
    }
    return const HttpTransportResponse(
      statusCode: 200,
      body: '{"status": false, "message": "Unhandled", "data": []}',
    );
  }
}

Map<String, dynamic> _sampleHeartbeatJson({String pairedStatus = 'paired'}) => {
      'status': true,
      'message': 'Player heartbeat successful',
      'data': {
        'device': {
          'device_code': 'SONE',
          'screen_id': 9,
          'paired_status': pairedStatus,
          'device_status': 'online',
          'last_seen': '2026-12-01 09:32:04',
        },
        'player_sync': {
          'device_code': 'SONE',
          'screen_id': 9,
          'screen_name': 'SONE Screen',
          'screen_status': 'on',
          'orientation': 'portrait',
          'mode': 'scheduled',
          'content': [
            {
              'creative_id': 12,
              'scheduler_id': 16,
              'playlist_name': null,
              'play_mode': 'rotation',
              'overwrite': 0,
              'type': 'videos',
              'name': '438751_20261111115818.mp4',
              'url':
                  'https://wellvgo.com/drpublish/uploads/videos/438751_20261111115818.mp4',
              'duration': 0,
              'loop_count': 0,
            }
          ],
        },
        'playback': {
          'status': true,
          'message': 'Playback started',
          'data': {
            'playback_log_id': 184,
            'screen_id': 9,
            'creative_id': 12,
            'status': 'started',
            'db_saved': true,
          },
        },
      },
    };

void main() {
  group('DrPublishApiService', () {
    test('login parses access_token and sends JSON POST', () async {
      final transport = FakeHttpTransport()
        ..handler = (_, _, _) => HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'status': true,
                'message': 'Login successful',
                'data': {
                  'account_id': '4',
                  'username': 'newuser',
                  'access_token': 'tok_12345',
                },
              }),
            );

      final api = DrPublishApiService(transport: transport);
      final res = await api.login(username: 'newuser', password: 'welcome');

      expect(res.isSuccess, isTrue);
      expect(res.data?.accountId, '4');
      expect(res.data?.username, 'newuser');
      expect(res.data?.accessToken, 'tok_12345');
      expect(transport.requests.single.uri.toString(), ApiConstants.loginUrl);
      expect(
        transport.requests.single.headers[ApiConstants.headerContentType],
        ApiConstants.contentTypeJson,
      );
    });

    test('registerDevice sends X-API-Token and parses pairing_status', () async {
      final transport = FakeHttpTransport()
        ..handler = (_, _, _) => HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'status': true,
                'message': 'Device registered successfully',
                'data': {
                  'device_id': 8,
                  'device_code': 'ABC098',
                  'pairing_status': 'pending',
                },
              }),
            );

      final api = DrPublishApiService(transport: transport);
      final res = await api.registerDevice(
        accessToken: 'tok_12345',
        deviceCode: 'ABC098',
      );

      expect(res.isSuccess, isTrue);
      expect(res.data?.deviceId, 8);
      expect(res.data?.deviceCode, 'ABC098');
      expect(res.data?.pairingStatus, 'pending');
      expect(
        transport.requests.single.headers[ApiConstants.headerApiToken],
        'tok_12345',
      );
    });

    test('sendHeartbeat parses device, player_sync, and playback data', () async {
      final transport = FakeHttpTransport()
        ..handler = (_, _, _) => HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode(_sampleHeartbeatJson()),
            );

      final api = DrPublishApiService(transport: transport);
      final res = await api.sendHeartbeat(
        accessToken: 'tok_12345',
        deviceCode: 'SONE',
        playback: const HeartbeatPlaybackPayload(
          creativeId: 12,
          schedulerId: 16,
          event: 'started',
        ),
      );

      expect(res.isSuccess, isTrue);
      expect(res.data?.device?.pairedStatus, 'paired');
      expect(res.data?.device?.isPaired, isTrue);
      expect(res.data?.device?.deviceStatus, 'online');
      expect(res.data?.device?.lastSeen, '2026-12-01 09:32:04');
      expect(res.data?.playerSync?.screenName, 'SONE Screen');
      expect(res.data?.playerSync?.orientation, 'portrait');
      expect(res.data?.playerSync?.content.single.isVideo, isTrue);
      expect(
        res.data?.playerSync?.content.single.name,
        '438751_20261111115818.mp4',
      );
      expect(res.data?.playback?.message, 'Playback started');
      expect(res.data?.playback?.data?.playbackLogId, 184);
      expect(res.data?.playback?.data?.dbSaved, isTrue);
      expect(
        transport.requests.single.body['playback'],
        {'creative_id': 12, 'scheduler_id': 16, 'event': 'started'},
      );
      expect(
        transport.requests.single.uri.toString(),
        ApiConstants.heartbeatUrl,
      );
    });

    test('HeartbeatCreativeItem parses duration and Plays in Loop or numeric loop_count', () {
      final playsInLoopItem = HeartbeatCreativeItem.fromJson({
        'creative_id': 25,
        'scheduler_id': 26,
        'play_mode': 'rotation',
        'overwrite': 1,
        'type': 'videos',
        'name': '857431_20261215164134.mp4',
        'url': 'https://wellvgo.com/drpublish/uploads/videos/857431_20261215164134.mp4',
        'duration': 29,
        'loop_count': 'Plays in Loop',
      });
      expect(playsInLoopItem.duration, 29);
      expect(playsInLoopItem.loopCount, 0);
      expect(playsInLoopItem.playsInLoop, isTrue);
      expect(playsInLoopItem.displayLoop, 'Plays in Loop');

      final fixedLoopItem = HeartbeatCreativeItem.fromJson({
        'creative_id': 26,
        'scheduler_id': 27,
        'play_mode': 'rotation',
        'type': 'videos',
        'name': 'promo.mp4',
        'url': 'https://wellvgo.com/drpublish/uploads/videos/promo.mp4',
        'duration': 15,
        'loop_count': 3,
      });
      expect(fixedLoopItem.duration, 15);
      expect(fixedLoopItem.loopCount, 3);
      expect(fixedLoopItem.playsInLoop, isFalse);
      expect(fixedLoopItem.displayLoop, 'Loops: 3');
    });
  });

  group('AppController & UI Flows', () {
    test('AppController starts native heartbeat after login & stops on logout',
        () async {
      final scheduler = FakeHeartbeatSchedulerService();
      final transport = FakeHttpTransport()
        ..handler = (uri, _, _) {
          if (uri.toString() == ApiConstants.loginUrl) {
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'status': true,
                'message': 'Login successful',
                'data': {
                  'account_id': '4',
                  'username': 'newuser',
                  'access_token': 'tok_abc',
                },
              }),
            );
          }
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode(_sampleHeartbeatJson()),
          );
        };

      final controller = AppController(
        apiService: DrPublishApiService(transport: transport),
        storage: InMemoryStorage(),
        deviceInfoService: FakeDeviceInfoService(
          const DeviceInfo(
            deviceCode: 'HW9988AA',
            hardwareId: 'android-id-9988',
            manufacturer: 'Google',
            brand: 'google',
            model: 'Pixel Signage',
            device: 'lynx',
            osName: 'Android',
            osVersion: '14',
            sdkLabel: 'API 34',
            packageName: 'com.azista.dr_publish',
            appName: 'dr_publish',
            appVersion: '1.0.0',
            buildNumber: '1',
          ),
        ),
        heartbeatScheduler: scheduler,
      );

      await controller.initialize();
      expect(controller.deviceCode, 'HW9988AA');
      expect(scheduler.running, isFalse);

      await controller.login(username: 'newuser', password: 'welcome');
      expect(scheduler.running, isTrue);
      expect(controller.isHeartbeatActive, isTrue);

      await controller.sendHeartbeatNow();
      expect(controller.heartbeatData?.device?.deviceStatus, 'online');

      await controller.logout();
      expect(scheduler.running, isFalse);
      expect(controller.isHeartbeatActive, isFalse);
      controller.dispose();
    });

    testWidgets('Splash -> Welcome -> Login -> Home -> Heartbeat flow works',
        (tester) async {
      final scheduler = FakeHeartbeatSchedulerService();
      var heartbeatPaired = false;
      final transport = FakeHttpTransport()
        ..handler = (uri, _, _) {
          if (uri.toString() == ApiConstants.loginUrl) {
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'status': true,
                'message': 'Login successful',
                'data': {
                  'account_id': '4',
                  'username': 'newuser',
                  'access_token': 'tok_abc',
                },
              }),
            );
          }
          if (uri.toString() == ApiConstants.registerDeviceUrl) {
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'status': true,
                'message': 'Device registered successfully',
                'data': {
                  'device_id': 8,
                  'device_code': 'SONE',
                  'pairing_status': 'pending',
                },
              }),
            );
          }
          if (!heartbeatPaired) {
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'status': false,
                'message': 'Paired device not found',
                'data': [],
              }),
            );
          }
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode(_sampleHeartbeatJson()),
          );
        };

      final controller = AppController(
        apiService: DrPublishApiService(transport: transport),
        storage: InMemoryStorage(),
        deviceInfoService: FakeDeviceInfoService(
          const DeviceInfo(
            deviceCode: 'HWABC123',
            hardwareId: 'hw-1',
            manufacturer: 'Azista',
            brand: 'azista',
            model: 'SignageBox',
            device: 'box',
            osName: 'Android',
            osVersion: '13',
            sdkLabel: 'API 33',
            packageName: 'com.azista.dr_publish',
            appName: 'dr_publish',
            appVersion: '1.0.0',
            buildNumber: '1',
          ),
        ),
        heartbeatScheduler: scheduler,
        autoStartHeartbeat: false,
      );

      await tester.pumpWidget(
        DrPublishApp(
          controller: controller,
          splashDelay: const Duration(milliseconds: 10),
        ),
      );
      expect(find.text('dr_publish'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();

      // Welcome -> Login
      await tester.ensureVisible(find.text('Get Started'));
      await tester.tap(find.text('Get Started'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), 'newuser');
      await tester.enterText(find.byType(TextFormField).at(1), 'welcome');
      await tester.ensureVisible(find.text('Sign In'));
      await tester.tap(find.text('Sign In'));
      await tester.pumpAndSettle();

      // Unpaired -> lands on HomeScreen (Device Registration & Pairing)
      expect(find.text('Device Registration & Pairing'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'SONE');
      await tester.ensureVisible(find.text('Register Device'));
      await tester.tap(find.text('Register Device'));
      await tester.pumpAndSettle();
      expect(find.text('PENDING'), findsOneWidget);

      // Simulate CMS pairing now -> Content tab sync auto-opens PlayerScreen
      heartbeatPaired = true;
      await tester.tap(find.text('Content'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.sync_rounded));
      await tester.pumpAndSettle();
      expect(find.text('SONE Screen'), findsWidgets);

      // Exit PlayerScreen back to HomeScreen
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      expect(find.text('438751_20261111115818.mp4'), findsOneWidget);

      // Device tab when paired: Register Device hidden, Auto Sync Status & single Settings icon shown
      await tester.tap(find.text('Device'));
      await tester.pumpAndSettle();
      expect(find.text('Register Device'), findsNothing);
      expect(find.text('Auto Sync Status'), findsOneWidget);
      expect(find.byIcon(Icons.settings_rounded), findsOneWidget);

      // Logs tab (only Background Sync card, no activity logs list)
      scheduler.nativeStats = {
        'enabled': 'true',
        'lastAt': '2026-12-01 09:49:18',
        'status': 'ok',
        'httpCode': '200',
        'count': '1',
        'body': jsonEncode(_sampleHeartbeatJson()),
      };
      await controller.refreshNativeHeartbeatStats();
      await tester.tap(find.text('Logs'));
      await tester.pumpAndSettle();
      expect(find.text('Background Sync'), findsOneWidget);
      expect(find.text('Synced'), findsOneWidget);
      expect(find.text('Device Registration'), findsNothing);
      expect(find.text('Account Sign In'), findsNothing);

      controller.dispose();
    });

    testWidgets('Splash opens PlayerScreen directly when device is paired',
        (tester) async {
      final storage = InMemoryStorage();
      await storage.setString(StorageKeys.accessToken, 'tok_saved');
      await storage.setString(StorageKeys.deviceCode, 'SONE');
      await storage.setString(StorageKeys.pairingStatus, 'paired');
      await storage.setString(StorageKeys.onboarded, 'true');

      final transport = FakeHttpTransport()
        ..handler = (_, _, _) => HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode(_sampleHeartbeatJson()),
            );

      final controller = AppController(
        apiService: DrPublishApiService(transport: transport),
        storage: storage,
        deviceInfoService: FakeDeviceInfoService(
          const DeviceInfo(
            deviceCode: 'SONE',
            hardwareId: 'hw-1',
            manufacturer: 'Azista',
            brand: 'azista',
            model: 'SignageBox',
            device: 'box',
            osName: 'Android',
            osVersion: '13',
            sdkLabel: 'API 33',
            packageName: 'com.azista.dr_publish',
            appName: 'dr_publish',
            appVersion: '1.0.0',
            buildNumber: '1',
          ),
        ),
        heartbeatScheduler: FakeHeartbeatSchedulerService(),
        autoStartHeartbeat: false,
      );

      await tester.pumpWidget(
        DrPublishApp(
          controller: controller,
          splashDelay: const Duration(milliseconds: 10),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();

      // Directly lands on PlayerScreen playing SONE Screen without clicking Start Player
      expect(find.text('SONE Screen'), findsWidgets);
      expect(find.text('Device Registration & Pairing'), findsNothing);

      controller.dispose();
    });

    testWidgets(
        'All screens fit small phone, landscape phone, and TV/tablet without overflow',
        (tester) async {
      final viewSizes = <Size>[
        const Size(320, 568), // Small phone portrait
        const Size(640, 360), // Phone landscape
        const Size(1280, 720), // Android TV / Tablet landscape
      ];

      for (final size in viewSizes) {
        await tester.binding.setSurfaceSize(size);
        final transport = FakeHttpTransport()
          ..handler = (uri, _, _) {
            if (uri.toString() == ApiConstants.loginUrl) {
              return HttpTransportResponse(
                statusCode: 200,
                body: jsonEncode({
                  'status': true,
                  'message': 'Login successful',
                  'data': {
                    'account_id': '4',
                    'username': 'newuser',
                    'access_token': 'tok_abc',
                  },
                }),
              );
            }
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode(_sampleHeartbeatJson()),
            );
          };

        final controller = AppController(
          apiService: DrPublishApiService(transport: transport),
          storage: InMemoryStorage(),
          deviceInfoService: FakeDeviceInfoService(
            const DeviceInfo(
              deviceCode: 'HWABC123',
              hardwareId: 'hw-1',
              manufacturer: 'Azista',
              brand: 'azista',
              model: 'SignageBox',
              device: 'box',
              osName: 'Android',
              osVersion: '13',
              sdkLabel: 'API 33',
              packageName: 'com.azista.dr_publish',
              appName: 'dr_publish',
              appVersion: '1.0.0',
              buildNumber: '1',
            ),
          ),
          heartbeatScheduler: FakeHeartbeatSchedulerService(),
          autoStartHeartbeat: false,
        );

        // Welcome
        await tester.pumpWidget(
          DrPublishApp(
            controller: controller,
            splashDelay: const Duration(milliseconds: 5),
          ),
        );
        await tester.pump(const Duration(milliseconds: 20));
        await tester.pumpAndSettle();
        expect(find.text('Get Started'), findsOneWidget);

        // Login
        await tester.pumpWidget(
          MaterialApp(home: LoginScreen(controller: controller)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Welcome Back'), findsOneWidget);

        // Home
        await controller.login(username: 'newuser', password: 'welcome');
        await controller.setLocalDeviceCode('SONE');
        await tester.pumpWidget(
          MaterialApp(
            home: HomeScreen(
              controller: controller,
              autoOpenPlayerOnPair: false,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Device Registration & Pairing'), findsOneWidget);

        // Player
        await tester.pumpWidget(
          MaterialApp(home: PlayerScreen(controller: controller)),
        );
        await tester.pumpAndSettle();
        expect(find.text('SONE Screen'), findsWidgets);

        controller.dispose();
      }

      await tester.binding.setSurfaceSize(null);
    });

    testWidgets('Auto-open permission prompt shows when permissions are missing',
        (tester) async {
      final scheduler = FakeHeartbeatSchedulerService()
        ..defaultLauncher = false
        ..overlaysAllowed = false
        ..batteryIgnored = false
        ..dismissedSettings = false;

      final controller = AppController(
        apiService: DrPublishApiService(transport: FakeHttpTransport()),
        storage: InMemoryStorage(),
        deviceInfoService: FakeDeviceInfoService(
          const DeviceInfo(
            deviceCode: 'SONE',
            hardwareId: 'hw-1',
            manufacturer: 'Azista',
            brand: 'azista',
            model: 'SignageBox',
            device: 'box',
            osName: 'Android',
            osVersion: '13',
            sdkLabel: 'API 33',
            packageName: 'com.azista.dr_publish',
            appName: 'dr_publish',
            appVersion: '1.0.0',
            buildNumber: '1',
          ),
        ),
        heartbeatScheduler: scheduler,
        autoStartHeartbeat: false,
      );

      await tester.pumpWidget(
        MaterialApp(home: HomeScreen(controller: controller)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Player & Auto-Open Settings'), findsOneWidget);
      expect(find.text('Default Home App'), findsOneWidget);
      expect(find.text('Display Over Other Apps'), findsOneWidget);
      expect(find.text('Unrestricted Battery'), findsOneWidget);

      await tester.tap(find.text('Not Now'));
      await tester.pumpAndSettle();
      expect(scheduler.dismissedSettings, isTrue);

      // Verify PlayerScreen also exposes Settings even after HUD auto-hides,
      // and system back navigates to HomeScreen instead of blank screen
      await tester.pumpWidget(
        MaterialApp(home: PlayerScreen(controller: controller)),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.settings_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Player & Auto-Open Settings'), findsOneWidget);
      expect(find.text('Auto-Launch on Boot / Unlock'), findsOneWidget);
      expect(find.text('Background Auto-Sync (Every 1 Min)'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      // Trigger system Back from root PlayerScreen -> navigates to HomeScreen
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Device Registration & Pairing'), findsOneWidget);

      // System Back on HomeScreen when Default Launcher stays on HomeScreen (never blank)
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Device Registration & Pairing'), findsOneWidget);

      controller.dispose();
    });

    testWidgets('PlayerScreen repeats creative for loop_count before rotating after duration',
        (tester) async {
      final storage = InMemoryStorage();
      await storage.setString(StorageKeys.accessToken, 'tok_loop');
      await storage.setString(StorageKeys.deviceCode, 'SONE');
      await storage.setString(StorageKeys.pairingStatus, 'paired');

      final transport = FakeHttpTransport()
        ..handler = (_, _, _) => HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'status': true,
                'message': 'Player heartbeat successful',
                'data': {
                  'device': {
                    'device_code': 'SONE',
                    'screen_id': 9,
                    'paired_status': 'paired',
                    'device_status': 'online',
                    'last_seen': '2026-12-16 09:00:00',
                  },
                  'player_sync': {
                    'device_code': 'SONE',
                    'screen_id': 9,
                    'screen_name': 'Reception A',
                    'screen_status': 'on',
                    'orientation': 'portrait',
                    'mode': 'scheduled',
                    'content': [
                      {
                        'creative_id': 25,
                        'scheduler_id': 26,
                        'play_mode': 'rotation',
                        'type': 'videos',
                        'name': 'first.mp4',
                        'url': 'https://example.com/first.mp4',
                        'duration': 2,
                        'loop_count': 2,
                      },
                      {
                        'creative_id': 26,
                        'scheduler_id': 27,
                        'play_mode': 'rotation',
                        'type': 'videos',
                        'name': 'second.mp4',
                        'url': 'https://example.com/second.mp4',
                        'duration': 2,
                        'loop_count': 'Plays in Loop',
                      },
                    ],
                  },
                },
              }),
            );

      final controller = AppController(
        apiService: DrPublishApiService(transport: transport),
        storage: storage,
        deviceInfoService: FakeDeviceInfoService(
          const DeviceInfo(
            deviceCode: 'SONE',
            hardwareId: 'hw-1',
            manufacturer: 'Azista',
            brand: 'azista',
            model: 'SignageBox',
            device: 'box',
            osName: 'Android',
            osVersion: '13',
            sdkLabel: 'API 33',
            packageName: 'com.azista.dr_publish',
            appName: 'dr_publish',
            appVersion: '1.0.0',
            buildNumber: '1',
          ),
        ),
        heartbeatScheduler: FakeHeartbeatSchedulerService(),
        autoStartHeartbeat: false,
      );
      await controller.initialize();

      await tester.pumpWidget(
        MaterialApp(home: PlayerScreen(controller: controller)),
      );
      await tester.pumpAndSettle();

      // Starts on first.mp4 (Loop 1/2)
      expect(find.text('first.mp4'), findsOneWidget);
      expect(find.textContaining('Loop 1/2'), findsOneWidget);

      // After first 2s duration -> repeats first.mp4 (Loop 2/2)
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.text('first.mp4'), findsOneWidget);
      expect(find.textContaining('Loop 2/2'), findsOneWidget);

      // After second 2s duration -> rotates to second.mp4 (Plays in Loop)
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.text('second.mp4'), findsOneWidget);
      expect(find.textContaining('Plays in Loop'), findsOneWidget);

      controller.dispose();
    });
  });
}
