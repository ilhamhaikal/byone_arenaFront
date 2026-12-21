import 'dart:io';

import 'package:flutter/services.dart';

class DeviceService {
  static const MethodChannel _channel = MethodChannel('byone/device');

  /// Terapkan mode kiosk TV: cegah layar tidur dan matikan screensaver
  /// (butuh izin WRITE_SECURE_SETTINGS untuk efek penuh).
  static Future<void> applyKioskMode() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('applyKioskMode');
    } catch (_) {
      // Abaikan — FLAG_KEEP_SCREEN_ON di sisi native tetap aktif.
    }
  }

  static Future<bool> isAndroidTV() async {
    if (!Platform.isAndroid) {
      return false;
    }

    try {
      final bool? result = await _channel.invokeMethod<bool>('isAndroidTV');

      return result ?? false;
    } catch (_) {
      return false;
    }
  }
}
