import 'api_response.dart';

class CreativeItem {
  const CreativeItem({
    required this.creativeId,
    required this.schedulerId,
    required this.playlistName,
    required this.playMode,
    required this.overwrite,
    required this.type,
    required this.name,
    required this.url,
    required this.duration,
    required this.loopCount,
  });

  final int? creativeId;
  final int? schedulerId;
  final String playlistName;
  final String playMode;
  final int overwrite;
  final String type;
  final String name;
  final String url;
  final int duration;
  final int loopCount;

  bool get isImage {
    final normalized = type.toLowerCase().trim();
    return normalized == 'imgs' ||
        normalized == 'img' ||
        normalized == 'image' ||
        normalized == 'images';
  }

  bool get isVideo {
    final normalized = type.toLowerCase().trim();
    return normalized == 'video' ||
        normalized == 'videos' ||
        normalized == 'mp4';
  }

  /// Screensaver / unscheduled items have null creativeId or schedulerId.
  bool get canReportPlaybackLog => creativeId != null && schedulerId != null;

  String get displayName => name.trim();

  factory CreativeItem.fromJson(Map<String, dynamic> json) {
    return CreativeItem(
      creativeId: JsonParse.asInt(json['creative_id']),
      schedulerId: JsonParse.asInt(json['scheduler_id']),
      playlistName: JsonParse.asString(json['playlist_name']),
      playMode: JsonParse.asString(json['play_mode']),
      overwrite: JsonParse.asInt(json['overwrite']) ?? 0,
      type: JsonParse.asString(json['type']),
      name: JsonParse.asString(json['name']),
      url: JsonParse.asString(json['url']),
      duration: JsonParse.asInt(json['duration']) ?? 0,
      loopCount: JsonParse.asInt(json['loop_count']) ?? 0,
    );
  }
}

class ScreenContentData {
  const ScreenContentData({
    required this.deviceCode,
    required this.screenId,
    required this.screenName,
    required this.screenStatus,
    required this.action,
    required this.content,
    this.pairingStatus,
  });

  final String deviceCode;
  final String screenId;
  final String screenName;
  final String screenStatus;
  final String action;
  final List<CreativeItem> content;
  final String? pairingStatus;

  bool get isScreenOff =>
      screenStatus.toLowerCase() == 'off' ||
      action.toLowerCase() == 'stop';

  bool get isScreensaver => !isScreenOff && content.isEmpty;

  static ScreenContentData? tryFromDynamic(dynamic raw) {
    if (raw is List) {
      final items = raw
          .map(JsonParse.asMap)
          .whereType<Map<String, dynamic>>()
          .map(CreativeItem.fromJson)
          .toList();
      return ScreenContentData(
        deviceCode: '',
        screenId: '',
        screenName: '',
        screenStatus: '',
        action: '',
        content: items,
      );
    }

    final map = JsonParse.asMap(raw);
    if (map == null) return null;

    final rawList = JsonParse.asList(map['content']);
    final items = rawList
        .map(JsonParse.asMap)
        .whereType<Map<String, dynamic>>()
        .map(CreativeItem.fromJson)
        .toList();

    return ScreenContentData(
      deviceCode: JsonParse.asString(map['device_code']),
      screenId: JsonParse.asString(map['screen_id']),
      screenName: JsonParse.asString(map['screen_name']),
      screenStatus: JsonParse.asString(map['screen_status']),
      action: JsonParse.asString(map['action']),
      pairingStatus: map['pairing_status']?.toString(),
      content: items,
    );
  }
}
