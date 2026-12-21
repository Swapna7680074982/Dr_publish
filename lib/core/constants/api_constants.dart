class ApiConstants {
  ApiConstants._();

  static const String baseUrl = 'https://wellvgo.com/drpublish/api';

  static const String loginUrl = '$baseUrl/auth/login';
  static const String registerDeviceUrl = '$baseUrl/device/register';
  static const String heartbeatUrl = '$baseUrl/player/heartbeat';
  static const String playbackLogsUrl = '$baseUrl/get_playback_logs';
  // Will be replaced or unused while unified Heartbeat API is active
  // static const String defaultPlayerContentUrl = '$baseUrl/player/content';
  // static const String playbackLogUrl = '$baseUrl/player/playback-log';

  static const String headerContentType = 'Content-Type';
  static const String contentTypeJson = 'application/json';
  static const String headerApiToken = 'X-API-Token';

  static const Duration requestTimeout = Duration(seconds: 20);
  static const Duration heartbeatInterval = Duration(minutes: 1);
  static const Duration defaultSyncInterval = Duration(minutes: 1);
}
