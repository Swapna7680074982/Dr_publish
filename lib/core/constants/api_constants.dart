class ApiConstants {
  ApiConstants._();

  static const String baseUrl = 'https://wellvgo.com/drpublish/api';

  static const String loginUrl = '$baseUrl/auth/login';
  static const String registerDeviceUrl = '$baseUrl/device/register';
  // Will be replaced by a single unified API later
  // static const String defaultPlayerContentUrl = '$baseUrl/player/content';
  // static const String playbackLogUrl = '$baseUrl/player/playback-log';

  static const String headerContentType = 'Content-Type';
  static const String contentTypeJson = 'application/json';
  static const String headerApiToken = 'X-API-Token';

  static const Duration requestTimeout = Duration(seconds: 20);
  static const Duration defaultSyncInterval = Duration(seconds: 30);
}
