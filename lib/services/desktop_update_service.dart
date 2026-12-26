import 'dart:io';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../config/app_theme.dart';
import '../utils/app_dialog.dart';

/// Cek update aplikasi Admin Linux dari folder update produksi.
///
/// Mobile memakai APK + manifest HTTP; desktop Linux memakai bundle tar.gz
/// yang dipasang oleh `update-agent.sh`. Tombol "Cek Update" di sidebar
/// menampilkan versi terpasang vs versi terbaru yang tersedia.
class DesktopUpdateService {
  DesktopUpdateService._();

  static const String _updateDir = '/opt/byone-arena/shared/updates';
  static final RegExp _pattern = RegExp(
    r'^byone-arena-admin-linux-(\d+\.\d+\.\d+)-b(\d+)\.tar\.gz$',
  );

  static Future<void> checkAndPrompt(BuildContext context) async {
    if (!Platform.isLinux) return;

    final PackageInfo info;
    try {
      info = await PackageInfo.fromPlatform();
    } catch (_) {
      if (context.mounted) {
        await showErrorDialog('Gagal membaca versi aplikasi.',
            title: 'Cek Update');
      }
      return;
    }

    final currentBuild = int.tryParse(info.buildNumber.trim()) ?? 0;
    final currentLabel = 'v${info.version}'
        '${info.buildNumber.trim().isNotEmpty ? '+${info.buildNumber.trim()}' : ''}';

    final dir = Directory(_updateDir);
    if (!dir.existsSync()) {
      if (context.mounted) {
        await showErrorDialog(
          'Folder update tidak ditemukan:\n$_updateDir',
          title: 'Cek Update',
        );
      }
      return;
    }

    int bestBuild = 0;
    String? bestVersion;
    for (final entity in dir.listSync()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      final match = _pattern.firstMatch(name);
      if (match == null) continue;
      final build = int.tryParse(match.group(2) ?? '') ?? 0;
      if (build > bestBuild) {
        bestBuild = build;
        bestVersion = match.group(1);
      }
    }

    if (!context.mounted) return;
    if (bestBuild <= currentBuild) {
      await showSuccessDialog(
        'Aplikasi sudah versi terbaru ($currentLabel).',
        title: 'Cek Update',
      );
      return;
    }

    final latestLabel = 'v$bestVersion+$bestBuild';
    final install = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kSurface,
        title: const Row(
          children: [
            Icon(Icons.system_update_alt_rounded,
                color: kPrimaryBlue, size: 22),
            SizedBox(width: 8),
            Expanded(
              child: Text('Update Tersedia', style: TextStyle(fontSize: 17)),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Terpasang: $currentLabel',
                style: const TextStyle(color: kTextSecondary, fontSize: 12)),
            const SizedBox(height: 4),
            Text('Terbaru: $latestLabel',
                style: const TextStyle(
                    color: kSuccessColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            const Text(
              'Update dipasang dari folder update server. Aplikasi akan '
              'dibuka ulang otomatis setelah update selesai.',
              style: TextStyle(color: kTextSecondary, fontSize: 11),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Nanti'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Pasang Sekarang'),
          ),
        ],
      ),
    );
    if (install != true || !context.mounted) return;

    final home = Platform.environment['HOME'] ?? '';
    final agent = File('$home/byone-arena-admin/update-agent.sh');
    if (!agent.existsSync()) {
      await showErrorDialog(
        'Script updater tidak ditemukan:\n${agent.path}',
        title: 'Cek Update',
      );
      return;
    }

    try {
      final result = await Process.run(
        'bash',
        [agent.path],
        environment: {'HOME': home},
      );
      if (result.exitCode != 0) {
        final err = (result.stderr as String?)?.trim() ?? '';
        await showErrorDialog(
          'Updater gagal dijalankan.'
          '${err.isNotEmpty ? '\n\n$err' : ''}',
          title: 'Cek Update',
        );
        return;
      }
      if (context.mounted) {
        await showSuccessDialog(
          'Perintah update selesai. Jika versi baru tersedia, aplikasi '
          'akan dibuka ulang otomatis.',
          title: 'Cek Update',
        );
      }
    } catch (e) {
      if (context.mounted) {
        await showErrorDialog(
          'Gagal menjalankan updater: $e',
          title: 'Cek Update',
        );
      }
    }
  }
}
