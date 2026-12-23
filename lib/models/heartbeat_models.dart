import 'api_response.dart';

class HeartbeatPlaybackPayload {
  const HeartbeatPlaybackPayload({
    required this.creativeId,
    required this.schedulerId,
    required this.event,
    this.playbackLogId,
    this.playedSeconds,
  });

  final int creativeId;
  final int schedulerId;
  final String event; // 'started' | 'completed' | 'failed'
  final int? playbackLogId;
  final int? playedSeconds;

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'creative_id': creativeId,
      'scheduler_id': schedulerId,
      'event': event,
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

class HeartbeatRequest {
  const HeartbeatRequest({
    required this.deviceCode,
    this.playback,
  });

  final String deviceCode;
  final HeartbeatPlaybackPayload? playback;

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'device_code': deviceCode,
    };
    if (playback != null) {
      map['playback'] = playback!.toJson();
    }
    return map;
  }
}

class HeartbeatDeviceStatus {
  const HeartbeatDeviceStatus({
    required this.deviceCode,
    required this.screenId,
    required this.pairedStatus,
    required this.deviceStatus,
    required this.lastSeen,
  });

  final String deviceCode;
  final int? screenId;
  final String pairedStatus;
  final String deviceStatus;
  final String lastSeen;

  bool get isPaired => pairedStatus.toLowerCase().trim() == 'paired';

  static HeartbeatDeviceStatus? tryFromDynamic(dynamic raw) {
    final map = JsonParse.asMap(raw);
    if (map == null) return null;
    return HeartbeatDeviceStatus(
      deviceCode: JsonParse.asString(map['device_code']),
      screenId: JsonParse.asInt(map['screen_id']),
      pairedStatus: JsonParse.asString(map['paired_status']),
      deviceStatus: JsonParse.asString(map['device_status']),
      lastSeen: JsonParse.asString(map['last_seen']),
    );
  }
}

class HeartbeatCreativeItem {
  const HeartbeatCreativeItem({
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
    this.loopLabel = '',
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
  final String loopLabel;

  String get _urlPathLower {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return '';
    return Uri.tryParse(trimmed)?.path.toLowerCase() ?? trimmed.toLowerCase();
  }

  static const Set<String> _imageExtensions = {
    '.jpg',
    '.jpeg',
    '.png',
    '.gif',
    '.webp',
  };

  static const Set<String> _videoExtensions = {
    '.mp4',
    '.mov',
    '.avi',
    '.mkv',
    '.webm',
  };

  static const Set<String> _documentExtensions = {
    '.doc',
    '.docx',
    '.ppt',
    '.pptx',
  };

  static bool _matchesExtension(String path, Set<String> extensions) =>
      extensions.any(path.endsWith);

  bool get isImage {
    final path = _urlPathLower;
    if (_matchesExtension(path, _imageExtensions)) return true;
    if (_matchesExtension(path, _videoExtensions) ||
        _matchesExtension(path, _documentExtensions) ||
        path.endsWith('.pdf')) {
      return false;
    }
    final normalized = type.toLowerCase().trim();
    return normalized == 'imgs' ||
        normalized == 'img' ||
        normalized == 'image' ||
        normalized == 'images' ||
        normalized == 'jpg' ||
        normalized == 'jpeg' ||
        normalized == 'png' ||
        normalized == 'gif' ||
        normalized == 'webp';
  }

  bool get isVideo {
    final path = _urlPathLower;
    if (_matchesExtension(path, _videoExtensions)) return true;
    if (_matchesExtension(path, _imageExtensions) ||
        _matchesExtension(path, _documentExtensions) ||
        path.endsWith('.pdf')) {
      return false;
    }
    final normalized = type.toLowerCase().trim();
    return normalized == 'video' ||
        normalized == 'videos' ||
        normalized == 'mp4' ||
        normalized == 'mov' ||
        normalized == 'avi' ||
        normalized == 'mkv' ||
        normalized == 'webm';
  }

  bool get isPdf {
    final path = _urlPathLower;
    if (path.endsWith('.pdf')) return true;
    // Do not treat non-PDF document extensions (e.g. .docx, .pptx) as PDFs.
    if (_matchesExtension(path, _documentExtensions) ||
        _matchesExtension(path, _imageExtensions) ||
        _matchesExtension(path, _videoExtensions)) {
      return false;
    }
    final normalized = type.toLowerCase().trim();
    return normalized == 'pdf' || normalized == 'pdfs';
  }

  bool get isDocument {
    final path = _urlPathLower;
    if (_matchesExtension(path, _documentExtensions)) return true;
    if (path.endsWith('.pdf') ||
        _matchesExtension(path, _imageExtensions) ||
        _matchesExtension(path, _videoExtensions)) {
      return false;
    }
    final normalized = type.toLowerCase().trim();
    return normalized == 'document' ||
        normalized == 'documents' ||
        normalized == 'doc' ||
        normalized == 'docx' ||
        normalized == 'ppt' ||
        normalized == 'pptx';
  }

  bool get canReportPlayback => creativeId != null && schedulerId != null;

  bool get playsInLoop {
    final normalized = loopLabel.toLowerCase().trim();
    if (normalized.contains('loop')) return true;
    return loopCount <= 0;
  }

  String get displayLoop {
    final trimmed = loopLabel.trim();
    if (trimmed.isNotEmpty && int.tryParse(trimmed) == null) {
      return trimmed;
    }
    if (loopCount <= 0) {
      return 'Plays in Loop';
    }
    return 'Loops: $loopCount';
  }

  String get displayName => name.trim();

  factory HeartbeatCreativeItem.fromJson(Map<String, dynamic> json) {
    final rawLoop = json['loop_count'];
    final loopLabel = rawLoop == null ? '' : rawLoop.toString().trim();
    final parsedLoop = JsonParse.asInt(rawLoop) ?? 0;

    return HeartbeatCreativeItem(
      creativeId: JsonParse.asInt(json['creative_id']),
      schedulerId: JsonParse.asInt(json['scheduler_id']),
      playlistName: JsonParse.asString(json['playlist_name']),
      playMode: JsonParse.asString(json['play_mode']),
      overwrite: JsonParse.asInt(json['overwrite']) ?? 0,
      type: JsonParse.asString(json['type']),
      name: JsonParse.asString(json['name']),
      url: JsonParse.asString(json['url']).trim(),
      duration: JsonParse.asInt(json['duration']) ?? 0,
      loopCount: parsedLoop < 0 ? 0 : parsedLoop,
      loopLabel: loopLabel,
    );
  }
}

class HeartbeatPlayerSync {
  const HeartbeatPlayerSync({
    required this.deviceCode,
    required this.screenId,
    required this.screenName,
    required this.screenStatus,
    required this.orientation,
    required this.mode,
    required this.content,
  });

  final String deviceCode;
  final int? screenId;
  final String screenName;
  final String screenStatus;
  final String orientation;
  final String mode;
  final List<HeartbeatCreativeItem> content;

  bool get isScreenOff => screenStatus.toLowerCase().trim() == 'off';
  bool get isPortrait => orientation.toLowerCase().trim() == 'portrait';

  static HeartbeatPlayerSync? tryFromDynamic(dynamic raw) {
    final map = JsonParse.asMap(raw);
    if (map == null) return null;

    final rawList = JsonParse.asList(map['content']);
    final items = rawList
        .map(JsonParse.asMap)
        .whereType<Map<String, dynamic>>()
        .map(HeartbeatCreativeItem.fromJson)
        .toList();

    return HeartbeatPlayerSync(
      deviceCode: JsonParse.asString(map['device_code']),
      screenId: JsonParse.asInt(map['screen_id']),
      screenName: JsonParse.asString(map['screen_name']),
      screenStatus: JsonParse.asString(map['screen_status']),
      orientation: JsonParse.asString(map['orientation']),
      mode: JsonParse.asString(map['mode']),
      content: items,
    );
  }
}

class HeartbeatPlaybackData {
  const HeartbeatPlaybackData({
    this.playbackLogId,
    this.screenId,
    this.creativeId,
    this.status = '',
    this.dbSaved = false,
  });

  final int? playbackLogId;
  final int? screenId;
  final int? creativeId;
  final String status;
  final bool dbSaved;

  static HeartbeatPlaybackData? tryFromDynamic(dynamic raw) {
    final map = JsonParse.asMap(raw);
    if (map == null) return null;
    final savedRaw = map['db_saved'];
    return HeartbeatPlaybackData(
      playbackLogId: JsonParse.asInt(map['playback_log_id']),
      screenId: JsonParse.asInt(map['screen_id']),
      creativeId: JsonParse.asInt(map['creative_id']),
      status: JsonParse.asString(map['status']),
      dbSaved: savedRaw is bool
          ? savedRaw
          : savedRaw?.toString().toLowerCase() == 'true',
    );
  }
}

class HeartbeatPlaybackStatus {
  const HeartbeatPlaybackStatus({
    required this.status,
    required this.message,
    this.data,
  });

  final bool status;
  final String message;
  final HeartbeatPlaybackData? data;

  static HeartbeatPlaybackStatus? tryFromDynamic(dynamic raw) {
    final map = JsonParse.asMap(raw);
    if (map == null) return null;
    final statusRaw = map['status'];
    final status = statusRaw is bool
        ? statusRaw
        : statusRaw?.toString().toLowerCase() == 'true';
    return HeartbeatPlaybackStatus(
      status: status,
      message: JsonParse.asString(map['message']),
      data: HeartbeatPlaybackData.tryFromDynamic(map['data']),
    );
  }
}

class HeartbeatResponseData {
  const HeartbeatResponseData({
    this.device,
    this.playerSync,
    this.playback,
  });

  final HeartbeatDeviceStatus? device;
  final HeartbeatPlayerSync? playerSync;
  final HeartbeatPlaybackStatus? playback;

  static HeartbeatResponseData? tryFromDynamic(dynamic raw) {
    final map = JsonParse.asMap(raw);
    if (map == null) return null;
    return HeartbeatResponseData(
      device: HeartbeatDeviceStatus.tryFromDynamic(map['device']),
      playerSync: HeartbeatPlayerSync.tryFromDynamic(map['player_sync']),
      playback: HeartbeatPlaybackStatus.tryFromDynamic(map['playback']),
    );
  }
}
