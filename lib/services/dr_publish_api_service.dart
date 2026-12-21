import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/constants/api_constants.dart';
import '../models/api_response.dart';
import '../models/auth_models.dart';
import '../models/device_models.dart';
import '../models/heartbeat_models.dart';
import '../models/playback_log_models.dart';

class HttpTransportResponse {
  const HttpTransportResponse({
    required this.statusCode,
    required this.body,
  });

  final int statusCode;
  final String body;
}

abstract class HttpTransport {
  Future<HttpTransportResponse> postJson(
    Uri uri, {
    required Map<String, String> headers,
    required Map<String, dynamic> body,
    Duration timeout,
  });
}

class DartIoHttpTransport implements HttpTransport {
  DartIoHttpTransport({HttpClient? client}) : _client = client;

  final HttpClient? _client;

  @override
  Future<HttpTransportResponse> postJson(
    Uri uri, {
    required Map<String, String> headers,
    required Map<String, dynamic> body,
    Duration timeout = ApiConstants.requestTimeout,
  }) async {
    final client = _client ?? HttpClient();
    client.connectionTimeout = timeout;
    final ownsClient = _client == null;

    try {
      final request = await client.postUrl(uri).timeout(timeout);
      headers.forEach((key, value) {
        request.headers.set(key, value);
      });
      final encoded = utf8.encode(jsonEncode(body));
      request.contentLength = encoded.length;
      request.add(encoded);

      final response = await request.close().timeout(timeout);
      final responseBody =
          await response.transform(utf8.decoder).join().timeout(timeout);
      return HttpTransportResponse(
        statusCode: response.statusCode,
        body: responseBody,
      );
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }
}

class DrPublishApiService {
  DrPublishApiService({
    HttpTransport? transport,
    this.onApiLog,
  }) : _transport = transport ?? DartIoHttpTransport();

  final HttpTransport _transport;
  void Function(ApiLogEntry entry)? onApiLog;

  Future<ApiResponse<LoginResponseData>> login({
    required String username,
    required String password,
  }) async {
    return _post<LoginResponseData>(
      url: ApiConstants.loginUrl,
      body: LoginRequest(username: username, password: password).toJson(),
      parser: LoginResponseData.tryFromDynamic,
    );
  }

  Future<ApiResponse<DeviceRegistrationData>> registerDevice({
    required String accessToken,
    required String deviceCode,
  }) async {
    return _post<DeviceRegistrationData>(
      url: ApiConstants.registerDeviceUrl,
      accessToken: accessToken,
      body: DeviceRegisterRequest(deviceCode: deviceCode).toJson(),
      parser: DeviceRegistrationData.tryFromDynamic,
    );
  }

  Future<ApiResponse<HeartbeatResponseData>> sendHeartbeat({
    required String accessToken,
    required String deviceCode,
    HeartbeatPlaybackPayload? playback,
  }) async {
    return _post<HeartbeatResponseData>(
      url: ApiConstants.heartbeatUrl,
      accessToken: accessToken,
      body: HeartbeatRequest(
        deviceCode: deviceCode,
        playback: playback,
      ).toJson(),
      parser: HeartbeatResponseData.tryFromDynamic,
    );
  }

  Future<ApiResponse<PlaybackLogsResponseData>> getPlaybackLogs({
    required String accessToken,
    required String deviceCode,
    String? date,
    int? page,
  }) async {
    return _post<PlaybackLogsResponseData>(
      url: ApiConstants.playbackLogsUrl,
      accessToken: accessToken,
      body: PlaybackLogsRequest(
        deviceCode: deviceCode,
        date: date,
        page: page,
      ).toJson(),
      parser: PlaybackLogsResponseData.tryFromDynamic,
    );
  }

  Future<ApiResponse<T>> _post<T>({
    required String url,
    required Map<String, dynamic> body,
    required T? Function(dynamic rawData) parser,
    String? accessToken,
  }) async {
    final stopwatch = Stopwatch()..start();
    final safeRequestBody = _sanitizeRequestBody(body);

    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) {
      stopwatch.stop();
      final result = ApiResponse<T>(
        status: false,
        message: 'Invalid API URL: $url',
      );
      _recordLog(
        url: url,
        requestBody: safeRequestBody,
        success: false,
        message: result.message,
        rawResponse: '',
        durationMs: stopwatch.elapsedMilliseconds,
      );
      return result;
    }

    final headers = <String, String>{
      ApiConstants.headerContentType: ApiConstants.contentTypeJson,
    };
    if (accessToken != null && accessToken.isNotEmpty) {
      headers[ApiConstants.headerApiToken] = accessToken;
    }

    try {
      final response = await _transport.postJson(
        uri,
        headers: headers,
        body: body,
        timeout: ApiConstants.requestTimeout,
      );
      stopwatch.stop();

      final decoded = _tryDecodeJsonMap(response.body);
      if (decoded != null) {
        final parsed = ApiResponse<T>.fromJson(
          decoded,
          parser,
          httpStatusCode: response.statusCode,
          rawBody: response.body,
        );
        _recordLog(
          url: url,
          requestBody: safeRequestBody,
          httpStatusCode: response.statusCode,
          success: parsed.isSuccess,
          message: parsed.message,
          rawResponse: response.body,
          durationMs: stopwatch.elapsedMilliseconds,
        );
        return parsed;
      }

      final message =
          'Unexpected server response (HTTP ${response.statusCode}).';
      _recordLog(
        url: url,
        requestBody: safeRequestBody,
        httpStatusCode: response.statusCode,
        success: false,
        message: message,
        rawResponse: response.body,
        durationMs: stopwatch.elapsedMilliseconds,
      );
      return ApiResponse<T>(
        status: false,
        message: message,
        httpStatusCode: response.statusCode,
        rawBody: response.body,
      );
    } on TimeoutException {
      stopwatch.stop();
      const message = 'Request timed out. Please check your connection.';
      _recordLog(
        url: url,
        requestBody: safeRequestBody,
        success: false,
        message: message,
        rawResponse: '',
        durationMs: stopwatch.elapsedMilliseconds,
      );
      return const ApiResponse(
        status: false,
        message: message,
      );
    } on SocketException catch (e) {
      stopwatch.stop();
      final message = 'Network error: ${e.message}';
      _recordLog(
        url: url,
        requestBody: safeRequestBody,
        success: false,
        message: message,
        rawResponse: '',
        durationMs: stopwatch.elapsedMilliseconds,
      );
      return ApiResponse(
        status: false,
        message: message,
      );
    } on HandshakeException catch (e) {
      stopwatch.stop();
      final message = 'TLS handshake failed: ${e.message}';
      _recordLog(
        url: url,
        requestBody: safeRequestBody,
        success: false,
        message: message,
        rawResponse: '',
        durationMs: stopwatch.elapsedMilliseconds,
      );
      return ApiResponse(
        status: false,
        message: message,
      );
    } catch (e) {
      stopwatch.stop();
      final message = 'Request failed: $e';
      _recordLog(
        url: url,
        requestBody: safeRequestBody,
        success: false,
        message: message,
        rawResponse: '',
        durationMs: stopwatch.elapsedMilliseconds,
      );
      return ApiResponse(
        status: false,
        message: message,
      );
    }
  }

  Map<String, dynamic> _sanitizeRequestBody(Map<String, dynamic> body) {
    final copy = Map<String, dynamic>.from(body);
    if (copy.containsKey('password')) {
      copy['password'] = '***';
    }
    return copy;
  }

  void _recordLog({
    required String url,
    required Map<String, dynamic> requestBody,
    required bool success,
    required String message,
    required String rawResponse,
    required int durationMs,
    int? httpStatusCode,
  }) {
    final entry = ApiLogEntry(
      timestamp: DateTime.now(),
      url: url,
      requestBody: requestBody,
      httpStatusCode: httpStatusCode,
      success: success,
      message: message,
      rawResponse: rawResponse,
      durationMs: durationMs,
    );

    final reqJson = jsonEncode(requestBody);
    final respPreview = rawResponse.isNotEmpty ? rawResponse : message;
    final logLine =
        '[API] POST $url | HTTP ${httpStatusCode ?? '-'} | ${durationMs}ms | '
        'status=$success | req=$reqJson | resp=$respPreview';

    developer.log(logLine, name: 'dr_publish.api');
    if (kDebugMode) {
      debugPrint(logLine);
    }

    onApiLog?.call(entry);
  }

  Map<String, dynamic>? _tryDecodeJsonMap(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return JsonParse.asMap(decoded);
    } catch (_) {
      return null;
    }
  }
}
