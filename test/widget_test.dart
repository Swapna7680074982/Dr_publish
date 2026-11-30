import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dr_publish/core/constants/api_constants.dart';
import 'package:dr_publish/core/storage/session_storage.dart';
import 'package:dr_publish/main.dart';
import 'package:dr_publish/models/device_info.dart';
import 'package:dr_publish/screens/home_screen.dart';
import 'package:dr_publish/screens/login_screen.dart';
import 'package:dr_publish/screens/player_screen.dart';
import 'package:dr_publish/services/device_info_service.dart';
import 'package:dr_publish/services/dr_publish_api_service.dart';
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
  });

  group('AppController & UI Flows', () {
    test('AppController populates deviceCode and hardware info dynamically',
        () async {
      final deviceService = FakeDeviceInfoService(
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
      );

      final controller = AppController(
        apiService: DrPublishApiService(transport: FakeHttpTransport()),
        storage: InMemoryStorage(),
        deviceInfoService: deviceService,
      );

      await controller.initialize();
      expect(controller.deviceCode, 'HW9988AA');
      expect(controller.deviceInfo?.displayModel, 'Google Pixel Signage');
      expect(controller.deviceInfo?.displayOs, 'Android 14 (API 34)');
    });

    testWidgets('Splash -> Welcome -> Login -> Home flow works', (tester) async {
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

      // Welcome screen
      expect(find.text('Get Started'), findsOneWidget);
      await tester.ensureVisible(find.text('Get Started'));
      await tester.tap(find.text('Get Started'));
      await tester.pumpAndSettle();

      // Login screen
      expect(find.text('Welcome Back'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).at(0), 'newuser');
      await tester.enterText(find.byType(TextFormField).at(1), 'welcome');
      await tester.ensureVisible(find.text('Sign In'));
      await tester.tap(find.text('Sign In'));
      await tester.pumpAndSettle();

      // Home screen (Device tab)
      expect(find.byIcon(Icons.tune_rounded), findsNothing);
      expect(find.textContaining('Account #'), findsNothing);
      expect(find.textContaining('Token:'), findsNothing);
      expect(find.text('Device Registration & Pairing'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'ABC098');
      await tester.ensureVisible(find.text('Register Device'));
      await tester.tap(find.text('Register Device'));
      await tester.pumpAndSettle();

      expect(find.text('PENDING'), findsOneWidget);
      expect(find.textContaining('Registered Device ID: 8'), findsOneWidget);

      // Verify API response logs recorded and visible in Logs tab
      expect(controller.apiLogs.length, 2);
      expect(controller.apiLogs.last.requestBody['password'], '***');
      await tester.tap(find.text('Logs'));
      await tester.pumpAndSettle();
      expect(find.textContaining('API Responses (2)'), findsOneWidget);

      // Tap global AppBar refresh button and verify re-registration refreshes log
      await tester.tap(find.byIcon(Icons.refresh_rounded));
      await tester.pumpAndSettle();
      expect(controller.apiLogs.length, 3);
      expect(find.textContaining('API Responses (3)'), findsOneWidget);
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
          ..handler = (_, _, _) => HttpTransportResponse(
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
        await controller.setLocalDeviceCode('ABC098');
        await tester.pumpWidget(
          MaterialApp(home: HomeScreen(controller: controller)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Device Registration & Pairing'), findsOneWidget);

        // Player
        await tester.pumpWidget(
          MaterialApp(home: PlayerScreen(controller: controller)),
        );
        await tester.pumpAndSettle();
        expect(find.text('dr_publish'), findsOneWidget);
      }

      await tester.binding.setSurfaceSize(null);
    });
  });
}
