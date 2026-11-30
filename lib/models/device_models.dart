import 'api_response.dart';

class DeviceRegisterRequest {
  const DeviceRegisterRequest({required this.deviceCode});

  final String deviceCode;

  Map<String, dynamic> toJson() => {
        'device_code': deviceCode,
      };
}

class DeviceRegistrationData {
  const DeviceRegistrationData({
    required this.deviceId,
    required this.deviceCode,
    required this.pairingStatus,
    this.screenId,
    this.screenName,
  });

  final int deviceId;
  final String deviceCode;
  final String pairingStatus;
  final String? screenId;
  final String? screenName;

  bool get isPaired => pairingStatus.toLowerCase() == 'paired';

  static DeviceRegistrationData? tryFromDynamic(dynamic raw) {
    final map = JsonParse.asMap(raw);
    if (map == null) return null;
    return DeviceRegistrationData(
      deviceId: JsonParse.asInt(map['device_id']) ?? 0,
      deviceCode: JsonParse.asString(map['device_code']),
      pairingStatus: JsonParse.asString(map['pairing_status']),
      screenId: map['screen_id']?.toString(),
      screenName: map['screen_name']?.toString(),
    );
  }
}
