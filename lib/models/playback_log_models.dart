import 'api_response.dart';

enum PlaybackEvent {
  started('started'),
  completed('completed'),
  failed('failed');

  const PlaybackEvent(this.value);
  final String value;
}

class PlaybackLogRequest {
  const PlaybackLogRequest({
    required this.deviceCode,
    required this.creativeId,
    required this.schedulerId,
    required this.event,
    this.playbackLogId,
    this.playedSeconds,
  });

  final String deviceCode;
  final int creativeId;
  final int schedulerId;
  final PlaybackEvent event;
  final int? playbackLogId;
  final int? playedSeconds;

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'device_code': deviceCode,
      'creative_id': creativeId,
      'scheduler_id': schedulerId,
      'event': event.value,
    };
    if (playbackLogId != null) {
      map['playback_log_id'] = playbackLogId;
    }
    if (playedSeconds != null) {
      map['played_seconds'] = playedSeconds;
    }
    return map;
  }
}

class PlaybackLogData {
  const PlaybackLogData({
    required this.playbackLogId,
    required this.status,
    this.screenId,
    this.creativeId,
    this.playedSeconds,
  });

  final int? playbackLogId;
  final String status;
  final String? screenId;
  final int? creativeId;
  final int? playedSeconds;

  static PlaybackLogData? tryFromDynamic(dynamic raw) {
    final map = JsonParse.asMap(raw);
    if (map == null) return null;
    return PlaybackLogData(
      playbackLogId: JsonParse.asInt(map['playback_log_id']),
      status: JsonParse.asString(map['status']),
      screenId: map['screen_id']?.toString(),
      creativeId: JsonParse.asInt(map['creative_id']),
      playedSeconds: JsonParse.asInt(map['played_seconds']),
    );
  }
}

class PlaybackLogEntry {
  const PlaybackLogEntry({
    required this.timestamp,
    required this.event,
    required this.creativeName,
    required this.success,
    required this.message,
    this.playbackLogId,
    this.creativeId,
    this.playedSeconds,
  });

  final DateTime timestamp;
  final String event;
  final String creativeName;
  final bool success;
  final String message;
  final int? playbackLogId;
  final int? creativeId;
  final int? playedSeconds;
}
