class DeviceInfo {
  const DeviceInfo({
    required this.deviceCode,
    required this.hardwareId,
    required this.manufacturer,
    required this.brand,
    required this.model,
    required this.device,
    required this.osName,
    required this.osVersion,
    required this.sdkLabel,
    required this.packageName,
    required this.appName,
    required this.appVersion,
    required this.buildNumber,
  });

  final String deviceCode;
  final String hardwareId;
  final String manufacturer;
  final String brand;
  final String model;
  final String device;
  final String osName;
  final String osVersion;
  final String sdkLabel;
  final String packageName;
  final String appName;
  final String appVersion;
  final String buildNumber;

  String get displayModel {
    final parts = [
      manufacturer.trim(),
      model.trim(),
    ].where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return device.trim();
    if (parts.length == 2 &&
        parts[1].toLowerCase().startsWith(parts[0].toLowerCase())) {
      return parts[1];
    }
    return parts.join(' ');
  }

  String get displayOs {
    final parts = [
      osName.trim(),
      osVersion.trim(),
      if (sdkLabel.trim().isNotEmpty) '($sdkLabel)',
    ].where((p) => p.isNotEmpty).toList();
    return parts.join(' ');
  }

  String get displayAppVersion {
    if (appVersion.isEmpty && buildNumber.isEmpty) return '';
    if (buildNumber.isEmpty) return appVersion;
    if (appVersion.isEmpty) return buildNumber;
    return '$appVersion+$buildNumber';
  }

  factory DeviceInfo.fromMap(Map<String, dynamic> map) {
    final rawCode = (map['deviceCode'] ?? '').toString().trim().toUpperCase();
    final shortCode = rawCode.length > 8 ? rawCode.substring(0, 8) : rawCode;
    return DeviceInfo(
      deviceCode: shortCode,
      hardwareId: (map['hardwareId'] ?? '').toString(),
      manufacturer: (map['manufacturer'] ?? '').toString(),
      brand: (map['brand'] ?? '').toString(),
      model: (map['model'] ?? '').toString(),
      device: (map['device'] ?? '').toString(),
      osName: (map['osName'] ?? '').toString(),
      osVersion: (map['osVersion'] ?? '').toString(),
      sdkLabel: (map['sdkLabel'] ?? '').toString(),
      packageName: (map['packageName'] ?? '').toString(),
      appName: (map['appName'] ?? '').toString(),
      appVersion: (map['appVersion'] ?? '').toString(),
      buildNumber: (map['buildNumber'] ?? '').toString(),
    );
  }
}
