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

class PlaybackLogsRequest {
  const PlaybackLogsRequest({
    required this.deviceCode,
    this.date,
    this.page,
  });

  final String deviceCode;
  final String? date;
  final int? page;

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'device_code': deviceCode,
    };
    final trimmedDate = date?.trim() ?? '';
    if (trimmedDate.isNotEmpty) {
      map['date'] = trimmedDate;
    }
    if (page != null && page! > 0) {
      map['page'] = page;
    }
    return map;
  }
}

class PlaybackLogsPagination {
  const PlaybackLogsPagination({
    this.currentPage = 1,
    this.perPage = 20,
    this.totalRecords = 0,
    this.totalPages = 1,
    this.hasMore = false,
    this.nextPage,
    this.isLastPage = true,
  });

  final int currentPage;
  final int perPage;
  final int totalRecords;
  final int totalPages;
  final bool hasMore;
  final int? nextPage;
  final bool isLastPage;

  static PlaybackLogsPagination? tryFromDynamic(dynamic raw) {
    final map = JsonParse.asMap(raw);
    if (map == null) return null;

    final currentPage = JsonParse.asInt(map['current_page']) ?? 1;
    final totalPages = JsonParse.asInt(map['total_pages']) ?? 1;
    final hasMoreRaw = map['has_more'];
    final isLastRaw = map['is_last_page'];
    final hasMore = hasMoreRaw is bool
        ? hasMoreRaw
        : hasMoreRaw?.toString().toLowerCase() == 'true';
    final isLastPage = isLastRaw is bool
        ? isLastRaw
        : (isLastRaw?.toString().toLowerCase() == 'true' ||
            (!hasMore && currentPage >= totalPages));

    return PlaybackLogsPagination(
      currentPage: currentPage,
      perPage: JsonParse.asInt(map['per_page']) ?? 20,
      totalRecords: JsonParse.asInt(map['total_records']) ?? 0,
      totalPages: totalPages,
      hasMore: hasMore,
      nextPage: JsonParse.asInt(map['next_page']),
      isLastPage: isLastPage,
    );
  }
}

class PlaybackLogRecord {
  const PlaybackLogRecord({
    this.playbackLogId,
    this.accountId,
    this.deviceId,
    this.screenId,
    this.creativeId,
    this.schedulerId,
    this.status = '',
    this.startedOn = '',
    this.completedOn,
    this.playedSeconds = 0,
    this.createdOn = '',
    this.updatedOn,
  });

  final int? playbackLogId;
  final int? accountId;
  final int? deviceId;
  final int? screenId;
  final int? creativeId;
  final int? schedulerId;
  final String status;
  final String startedOn;
  final String? completedOn;
  final int playedSeconds;
  final String createdOn;
  final String? updatedOn;

  /// Returns the YYYY-MM-DD date portion from [startedOn], falling back to [createdOn].
  String get dateKey {
    final source = startedOn.trim().isNotEmpty ? startedOn.trim() : createdOn.trim();
    if (source.isEmpty) return '';
    return source.split(RegExp(r'[ T]')).first;
  }

  factory PlaybackLogRecord.fromJson(Map<String, dynamic> json) {
    final completedRaw = json['drp_play_completed_on'];
    final updatedRaw = json['drp_playback_updated_on'];
    return PlaybackLogRecord(
      playbackLogId: JsonParse.asInt(json['drp_playback_log_id']),
      accountId: JsonParse.asInt(json['drp_account_id']),
      deviceId: JsonParse.asInt(json['drp_device_id']),
      screenId: JsonParse.asInt(json['drp_screen_id']),
      creativeId: JsonParse.asInt(json['drp_creative_id']),
      schedulerId: JsonParse.asInt(json['drp_scheduler_id']),
      status: JsonParse.asString(json['drp_playback_status']),
      startedOn: JsonParse.asString(json['drp_play_started_on']),
      completedOn: completedRaw?.toString(),
      playedSeconds: JsonParse.asInt(json['drp_played_seconds']) ?? 0,
      createdOn: JsonParse.asString(json['drp_playback_created_on']),
      updatedOn: updatedRaw?.toString(),
    );
  }
}

class PlaybackLogsResponseData {
  const PlaybackLogsResponseData({
    required this.deviceCode,
    this.deviceId,
    this.date,
    required this.totalLogs,
    required this.logs,
    this.pagination,
  });

  final String deviceCode;
  final int? deviceId;
  final String? date;
  final int totalLogs;
  final List<PlaybackLogRecord> logs;
  final PlaybackLogsPagination? pagination;

  static PlaybackLogsResponseData? tryFromDynamic(dynamic raw) {
    final map = JsonParse.asMap(raw);
    if (map == null) return null;

    final rawLogs = JsonParse.asList(map['logs']);
    final logs = rawLogs
        .map(JsonParse.asMap)
        .whereType<Map<String, dynamic>>()
        .map(PlaybackLogRecord.fromJson)
        .toList();
    final pagination = PlaybackLogsPagination.tryFromDynamic(map['pagination']);
    final rawDate = map['date']?.toString().trim();

    return PlaybackLogsResponseData(
      deviceCode: JsonParse.asString(map['device_code']),
      deviceId: JsonParse.asInt(map['device_id']),
      date: (rawDate == null || rawDate.isEmpty) ? null : rawDate,
      totalLogs: JsonParse.asInt(map['total_logs']) ??
          pagination?.totalRecords ??
          logs.length,
      logs: logs,
      pagination: pagination,
    );
  }
}
