import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../config/platform_config.dart';
import '../config/app_theme.dart';
import 'device_service.dart';
import '../utils/app_dialog.dart';

/// Pemeriksa update APK dari server (tanpa ADB/USB).
///
/// APK diunduh ke cache aplikasi lalu sistem installer dibuka. Pengguna
/// cukup menyetujui pemasangan (sekali per versi). Untuk instalasi senyap
/// tetap diperlukan ADB/device owner — fitur ini sengaja tidak memakainya.
class AppUpdateService {
  AppUpdateService._();

  static const String _lastCheckKey = 'apk_update_last_check';
  static const int _cooldownMinutes = 10;
  static bool _checking = false;

  static Future<void> checkAndPrompt(
    BuildContext context, {
    bool force = false,
  }) async {
    if (!Platform.isAndroid || _checking) return;
    _checking = true;
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = prefs.getInt(_lastCheckKey) ?? 0;
    // now < last berarti jam perangkat mundur; jangan biarkan cooldown
    // memblokir update karena selisih jam.
    if (!force && now > last && now - last < _cooldownMinutes * 60 * 1000) {
      _checking = false;
      return;
    }
    var fetched = false;
    try {
      final origin = Uri.parse(ApiConfig.baseUrl).origin;
      // HP admin memakai kanal admin terpisah agar update admin tidak
      // memicu prompt di TV. TV tetap memakai manifest APK biasa.
      final isTv = PlatformConfig.isAndroidTV;
      final manifestUrl = isTv
          ? '$origin/api/v1/updates/latest'
          : '$origin/updates/admin-manifest.json';
      final response = await http
          .get(Uri.parse(manifestUrl))
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return;
      final manifest = jsonDecode(response.body);
      if (manifest is! Map<String, dynamic>) return;
      // Server berhasil dicek. Baru setelah ini cooldown boleh diperbarui,
      // supaya gangguan jaringan tidak mengunci percobaan berikutnya.
      fetched = true;
      final targetCode = (manifest['versionCode'] as num?)?.toInt() ?? 0;
      final current = await DeviceService.appVersion();
      if (!context.mounted) return;
      if (current == null) {
        if (force) {
          await showErrorDialog('Gagal membaca versi aplikasi.',
              title: 'Cek Update');
        }
        return;
      }
      if (targetCode <= current.versionCode) {
        if (force) {
          await showSuccessDialog(
            'Aplikasi sudah versi terbaru '
            '(${current.versionName} / ${current.versionCode}).',
            title: 'Cek Update',
          );
        }
        return;
      }

      final version = manifest['version']?.toString() ?? '';
      final go = await DeviceService.showChoiceDialog(
        title: 'Update Aplikasi',
        message:
            'Versi $version tersedia (sekarang ${current.versionName}).\n\n'
            'Unduh dan pasang sekarang?',
        positive: 'Update Sekarang',
        negative: 'Nanti',
      );
      if (go != true || !context.mounted) return;

      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/byone-update-$targetCode.apk');
      final expectedSize = (manifest['size'] as num?)?.toInt() ?? 0;
      final valid = await file.exists() &&
          (expectedSize <= 0 || await file.length() == expectedSize);
      if (!valid) {
        if (await file.exists()) await file.delete();
        if (!context.mounted) return;
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => const AlertDialog(
            backgroundColor: kSurface,
            content: Row(
              children: [
                CircularProgressIndicator(color: kPrimaryBlue),
                SizedBox(width: 16),
                Expanded(child: Text('Mengunduh update...')),
              ],
            ),
          ),
        );
        try {
          final url = '$origin${manifest['url']}';
          final client = http.Client();
          final request = http.Request('GET', Uri.parse(url));
          final responseStream = await client.send(request);
          if (responseStream.statusCode != 200) {
            throw Exception(
                'Server mengembalikan ${responseStream.statusCode}');
          }
          await responseStream.stream.pipe(file.openWrite());
          client.close();
        } catch (e) {
          if (context.mounted) {
            Navigator.of(context, rootNavigator: true).pop();
            await showDialog<void>(
              context: context,
              builder: (_) => AlertDialog(
                backgroundColor: kSurface,
                title: const Text('Gagal Mengunduh'),
                content: Text(e.toString().replaceFirst('Exception: ', '')),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('OK'),
                  ),
                ],
              ),
            );
          }
          return;
        }
        if (context.mounted) {
          Navigator.of(context, rootNavigator: true).pop();
        }
      }

      if (!context.mounted) return;
      final installed = await DeviceService.installApk(file.path);
      if (!installed && context.mounted) {
        final retry = await DeviceService.showChoiceDialog(
          title: 'Izinkan Pemasangan',
          message: 'Aktifkan "Izinkan dari sumber ini" untuk Byone Arena. '
              'Setelah kembali ke aplikasi, tekan Coba Lagi.',
          positive: 'Coba Lagi',
          negative: 'Nanti',
        );
        if (retry == true && context.mounted) {
          final started = await DeviceService.installApk(file.path);
          if (!started && context.mounted) {
            await DeviceService.showChoiceDialog(
              title: 'Izin Belum Aktif',
              message:
                  'Izinkan pemasangan dari Byone Arena di pengaturan, lalu '
                  'coba lagi.',
              positive: 'OK',
              negative: 'Tutup',
            );
          }
        }
      }
    } catch (e) {
      debugPrint('AppUpdateService: $e');
      if (force && context.mounted) {
        await showErrorDialog(
          'Gagal memeriksa update: ${e.toString().replaceFirst('Exception: ', '')}',
          title: 'Cek Update',
        );
      }
    } finally {
      _checking = false;
      if (fetched) {
        await prefs.setInt(_lastCheckKey, now);
      }
    }
  }
}
