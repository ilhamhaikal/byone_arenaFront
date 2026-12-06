import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Kontrol native perangkat TV (volume). Method channel yang sama dengan
/// NativeOverlayService: `byone/device`.
class DeviceControlService {
  DeviceControlService._();

  static const MethodChannel _channel = MethodChannel('byone/device');

  static Future<bool> adjustVolume(String action) async {
    try {
      return await _channel.invokeMethod<bool>('adjustVolume', action) ?? false;
    } catch (e) {
      debugPrint('DeviceControlService.adjustVolume error: $e');
      return false;
    }
  }
}
