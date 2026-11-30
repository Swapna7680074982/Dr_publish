class JsonParse {
  JsonParse._();

  static int? asInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static String asString(dynamic value) {
    if (value == null) return '';
    return value.toString();
  }

  static Map<String, dynamic>? asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), v));
    }
    return null;
  }

  static List<dynamic> asList(dynamic value) {
    if (value is List) return value;
    return const [];
  }
}

class ApiResponse<T> {
  const ApiResponse({
    required this.status,
    required this.message,
    this.data,
    this.httpStatusCode,
    this.rawBody,
  });

  final bool status;
  final String message;
  final T? data;
  final int? httpStatusCode;
  final String? rawBody;

  bool get isSuccess => status;

  factory ApiResponse.fromJson(
    Map<String, dynamic> json,
    T? Function(dynamic rawData) dataParser, {
    int? httpStatusCode,
    String? rawBody,
  }) {
    final statusRaw = json['status'];
    final status = statusRaw is bool
        ? statusRaw
        : statusRaw?.toString().toLowerCase() == 'true';
    final message = JsonParse.asString(json['message']);
    final rawData = json['data'];

    return ApiResponse<T>(
      status: status,
      message: message,
      data: rawData == null ? null : dataParser(rawData),
      httpStatusCode: httpStatusCode,
      rawBody: rawBody,
    );
  }
}

class ApiLogEntry {
  const ApiLogEntry({
    required this.timestamp,
    required this.url,
    required this.requestBody,
    required this.success,
    required this.message,
    required this.rawResponse,
    required this.durationMs,
    this.httpStatusCode,
  });

  final DateTime timestamp;
  final String url;
  final Map<String, dynamic> requestBody;
  final bool success;
  final String message;
  final String rawResponse;
  final int durationMs;
  final int? httpStatusCode;

  String get endpointPath {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.path.isEmpty) return url;
    return uri.path;
  }
}
