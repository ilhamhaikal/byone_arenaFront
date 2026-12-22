import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Kontrol daya TV fisik lewat ADB + Wake-on-LAN (khusus admin PC/Linux).
///
/// Android membatasi aplikasi biasa untuk mematikan perangkat sendiri, jadi
/// tombol ON/OFF di halaman rental mengirim keyevent daya lewat ADB ke TV.
/// Saat TV tidur, koneksi ADB ikut putus; paket Wake-on-LAN dikirim lebih dulu
/// agar TV bangun, lalu perintah WAKEUP dikirim lewat ADB.
///
/// Di HP/APK admin, kontrol fisik tidak tersedia; status aplikasi
/// (screensaver/wake) tetap dikirim lewat API seperti biasa.
class TvPowerService {
  TvPowerService._();

  static const String _adbPath = '/opt/byone-arena/bin/adb';
  static final Map<String, String> _macCache = {};

  static bool get _supported => !kIsWeb && Platform.isLinux;

  /// Kirim perintah daya ke TV. [on] true = bangunkan, false = tidurkan.
  /// Mengembalikan pesan error, atau null jika perintah berhasil.
  static Future<String?> setPower({
    required String ipAddress,
    required bool on,
  }) async {
    if (!_supported) return null; // HP/APK: cukup kontrol aplikasi.
    final ip = ipAddress.trim();
    if (ip.isEmpty) return 'IP TV belum diisi di data konsol.';
    final target = '$ip:5555';

    // Simpan MAC saat TV masih terjangkau, untuk Wake-on-LAN nanti.
    await _rememberMac(ip);

    if (!on) {
      final ok = await _adbKey(target, '223'); // SLEEP
      return ok
          ? null
          : 'TV tidak merespons perintah tidur. Pastikan ADB TV aktif.';
    }

    // ON: coba ADB dulu (TV mungkin hanya layar mati), lalu WoL.
    if (await _adbKey(target, '224')) return null; // WAKEUP
    final wol = await _wakeOnLan(ip);
    if (!wol) {
      return 'TV tidak bisa dibangunkan: MAC belum diketahui. '
          'Nyalakan sekali dengan remote lalu coba lagi.';
    }
    for (var i = 0; i < 10; i++) {
      await Future.delayed(const Duration(seconds: 1));
      if (await _adbKey(target, '224')) return null;
    }
    return 'TV sudah dikirimi Wake-on-LAN tetapi belum merespons. '
        'Coba nyalakan dengan remote.';
  }

  static Future<bool> _adbKey(String target, String keycode) async {
    try {
      await Process.run(
        _adbPath,
        ['connect', target],
        stdoutEncoding: const SystemEncoding(),
        stderrEncoding: const SystemEncoding(),
      ).timeout(const Duration(seconds: 3));

      final result = await Process.run(
        _adbPath,
        ['-s', target, 'shell', 'input', 'keyevent', keycode],
        stdoutEncoding: const SystemEncoding(),
        stderrEncoding: const SystemEncoding(),
      ).timeout(const Duration(seconds: 5));

      final output = '${result.stdout} ${result.stderr}'.toLowerCase();
      return result.exitCode == 0 &&
          !output.contains('error') &&
          !output.contains('not found') &&
          !output.contains('offline') &&
          !output.contains('timeout');
    } catch (_) {
      return false;
    }
  }

  static Future<void> _rememberMac(String ip) async {
    if (_macCache[ip] != null) return;
    for (final cmd in [
      ['ip', 'neigh', 'show', ip],
      ['arp', '-n', ip],
    ]) {
      try {
        final result = await Process.run(
          cmd.first,
          cmd.sublist(1),
          stdoutEncoding: const SystemEncoding(),
          stderrEncoding: const SystemEncoding(),
        ).timeout(const Duration(seconds: 2));
        final match = RegExp(r'([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}')
            .firstMatch('${result.stdout}');
        if (match != null) {
          _macCache[ip] = match.group(0)!;
          return;
        }
      } catch (_) {
        // coba perintah berikutnya
      }
    }
  }

  static Future<bool> _wakeOnLan(String ip) async {
    final mac = _macCache[ip];
    if (mac == null) return false;
    final parts = mac.split(':').map((e) => int.parse(e, radix: 16)).toList();
    final payload = <int>[
      ...List<int>.filled(6, 0xFF),
      ...List<int>.generate(16 * 6, (i) => parts[i % 6]),
    ];
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      for (var round = 0; round < 4; round++) {
        for (final dest in ['255.255.255.255', ip]) {
          try {
            socket.send(payload, InternetAddress(dest), 9);
          } catch (_) {
            // abaikan; coba alamat/port berikutnya
          }
        }
        await Future.delayed(const Duration(milliseconds: 200));
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      socket?.close();
    }
  }
}
