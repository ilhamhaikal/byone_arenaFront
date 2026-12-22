import 'dart:io';

import 'package:flutter/foundation.dart';

/// Kontrol daya TV fisik lewat ADB (khusus admin PC/Linux).
///
/// Android membatasi aplikasi biasa untuk mematikan perangkat sendiri, jadi
/// tombol ON/OFF di halaman rental mengirim keyevent daya lewat ADB ke TV.
/// Di HP/APK admin, kontrol fisik tidak tersedia; status aplikasi (screensaver
/// / wake) tetap dikirim lewat API seperti biasa.
class TvPowerService {
  TvPowerService._();

  static const String _adbPath = '/opt/byone-arena/bin/adb';

  static bool get _supported => !kIsWeb && Platform.isLinux;

  /// Kirim perintah daya ke TV. [on] true = bangunkan layar, false = tidurkan.
  /// Mengembalikan pesan error, atau null jika perintah terkirim.
  static Future<String?> setPower({
    required String ipAddress,
    required bool on,
  }) async {
    if (!_supported) return null; // HP/APK: cukup kontrol aplikasi.
    final ip = ipAddress.trim();
    if (ip.isEmpty) return 'IP TV belum diisi di data konsol.';
    final target = '$ip:5555';
    try {
      // Pastikan koneksi ADB ke TV (TV harus mengaktifkan ADB over network).
      await Process.run(
        _adbPath,
        ['connect', target],
        stdoutEncoding: const SystemEncoding(),
        stderrEncoding: const SystemEncoding(),
      ).timeout(const Duration(seconds: 4));

      // 223 = SLEEP (layar mati), 224 = WAKEUP (layar menyala).
      final result = await Process.run(
        _adbPath,
        ['-s', target, 'shell', 'input', 'keyevent', on ? '224' : '223'],
        stdoutEncoding: const SystemEncoding(),
        stderrEncoding: const SystemEncoding(),
      ).timeout(const Duration(seconds: 5));

      final output = '${result.stdout} ${result.stderr}'.toLowerCase();
      if (result.exitCode != 0 ||
          output.contains('error') ||
          output.contains('not found') ||
          output.contains('offline')) {
        return 'TV tidak merespons perintah daya. Pastikan ADB TV aktif.';
      }
      return null;
    } catch (e) {
      return 'Gagal mengirim perintah daya ke TV: $e';
    }
  }
}
