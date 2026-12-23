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

  static Future<void> setDialogOpen(bool open) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('setDialogOpen', open);
    } catch (_) {}
  }

  static Future<AppVersionInfo?> appVersion() async {
    if (!Platform.isAndroid) return null;
    try {
      final data =
          await _channel.invokeMapMethod<String, dynamic>('getAppVersion');
      if (data == null) return null;
      return AppVersionInfo(
        versionCode: (data['versionCode'] as num?)?.toInt() ?? 0,
        versionName: data['versionName']?.toString() ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  static Future<bool> isAccessibilityEnabled() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('isAccessibilityEnabled') ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Dialog pilihan native Android (ramah remote TV).
  static Future<bool?> showChoiceDialog({
    required String title,
    required String message,
    required String positive,
    String negative = 'Batal',
  }) async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<bool>('showChoiceDialog', {
        'title': title,
        'message': message,
        'positive': positive,
        'negative': negative,
      });
    } catch (_) {
      return null;
    }
  }

  static Future<bool> openTvSettings() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('openTvSettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openAccessibilitySettings() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('openAccessibilitySettings') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isDefaultHome() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('isDefaultHome') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestHomeRole() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('requestHomeRole') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Buka sistem installer untuk APK yang sudah diunduh. Mengembalikan false
  /// bila izin "install unknown apps" belum diberikan (Settings dibuka).
  static Future<bool> installApk(String path) async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('installApk', path) ?? false;
    } catch (_) {
      return false;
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

class AppVersionInfo {
  final int versionCode;
  final String versionName;
  const AppVersionInfo({required this.versionCode, required this.versionName});
}
