import 'package:flutter/services.dart';

import '../models/device_info.dart';

abstract class DeviceInfoService {
  Future<DeviceInfo?> loadDeviceInfo();
}

class PlatformDeviceInfoService implements DeviceInfoService {
  PlatformDeviceInfoService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.azista.dr_publish/device');

  final MethodChannel _channel;

  @override
  Future<DeviceInfo?> loadDeviceInfo() async {
    try {
      final raw = await _channel
          .invokeMapMethod<String, dynamic>('getDeviceInfo')
          .timeout(const Duration(seconds: 2));
      if (raw != null && raw.isNotEmpty) {
        return DeviceInfo.fromMap(raw);
      }
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } catch (_) {
      return null;
    }
    return null;
  }
}
