import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../config/app_theme.dart';
import '../../providers/session_provider.dart';
import '../../utils/app_dialog.dart';

import '../../utils/responsive.dart';

String _durationLabel(int minutes) {
  if (minutes < 60) return '$minutes menit';
  final h = minutes ~/ 60;
  final rem = minutes % 60;
  return rem == 0 ? '$h jam' : '$h jam $rem menit';
}

/// Dialog untuk mengurangi durasi sesi aktif yang belum dibayar.
///
/// Tagihan pending disesuaikan oleh backend (stored procedure). Fitur ini
/// hanya untuk sesi non-paket yang belum dibayar, tanpa bonus/diskon.
Future<void> showChangeDurationDialog(
  BuildContext context, {
  required String sessionId,
  required String consoleName,
  required String customerName,
  required int currentDurationMinutes,
  required int elapsedMinutes,
  required double pricePerHour,
  VoidCallback? onChanged,
}) async {
  if (currentDurationMinutes <= 0) {
    await showWarningDialog('Sesi ini tidak memiliki durasi booking.');
    return;
  }
  final rawMin = elapsedMinutes - 10;
  if (rawMin >= currentDurationMinutes) {
    await showWarningDialog(
      'Sesi sudah berjalan $elapsedMinutes menit, sehingga tidak bisa '
      'dikurangi menjadi lebih kecil dari $currentDurationMinutes menit. '
      'Gunakan tombol Akhiri seperti biasa.',
    );
    return;
  }
  final minAllowed = rawMin.clamp(1, currentDurationMinutes - 1);

  final fmt = NumberFormat('#,###', 'id');
  final ctrl = TextEditingController(text: '$currentDurationMinutes');
  String? error;

  double estimate(int minutes) => pricePerHour * minutes / 60.0;

  final selected = await showDialog<int>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSt) {
        final minutes = int.tryParse(ctrl.text.trim()) ?? 0;
        final valid = minutes >= minAllowed && minutes < currentDurationMinutes;
        final estimateValue =
            estimate(valid ? minutes : currentDurationMinutes);
        final presets = <int>[30, 60, 90, 120, 150, 180, 240]
            .where((m) => m >= minAllowed && m < currentDurationMinutes)
            .toSet()
            .toList()
          ..sort();

        return AlertDialog(
          backgroundColor: kSurface,
          title: const Row(
            children: [
              Icon(Icons.edit_calendar_rounded, color: kPrimaryBlue, size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text('Ubah Durasi Sesi', style: TextStyle(fontSize: 17)),
              ),
            ],
          ),
          content: SizedBox(
            width: Responsive.dialogWidth(context, max: 400.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$consoleName • $customerName',
                  style: const TextStyle(
                      color: kTextPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Text(
                  'Durasi saat ini: ${_durationLabel(currentDurationMinutes)}'
                  ' • sudah berjalan $elapsedMinutes menit',
                  style: const TextStyle(color: kTextSecondary, fontSize: 12),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: ctrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Durasi baru (menit)',
                    helperText:
                        'Minimal $minAllowed menit, maksimal ${currentDurationMinutes - 1} menit',
                    errorText: error,
                  ),
                  onChanged: (_) => setSt(() => error = null),
                ),
                if (presets.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: presets
                        .map((m) => ChoiceChip(
                              label: Text('$m mnt',
                                  style: const TextStyle(fontSize: 11)),
                              selected: minutes == m,
                              onSelected: (_) {
                                ctrl.text = '$m';
                                setSt(() => error = null);
                              },
                            ))
                        .toList(),
                  ),
                ],
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: kPrimaryBlue.withAlpha(18),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: kPrimaryBlue.withAlpha(60)),
                  ),
                  child: Text(
                    'Perkiraan tagihan baru: '
                    'Rp ${fmt.format(estimateValue.toInt())}',
                    style: const TextStyle(
                        color: kTextPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Tagihan pending akan disesuaikan otomatis. Fitur ini hanya '
                  'untuk sesi yang belum dibayar; sesi yang sudah dibayar '
                  'memerlukan refund.',
                  style: TextStyle(color: kTextSecondary, fontSize: 11),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () {
                if (valid) {
                  Navigator.pop(ctx, minutes);
                  return;
                }
                setSt(() {
                  if (minutes < minAllowed) {
                    error = 'Minimal $minAllowed menit (sudah berjalan '
                        '$elapsedMinutes menit)';
                  } else {
                    error = 'Harus lebih kecil dari durasi saat ini '
                        '($currentDurationMinutes menit)';
                  }
                });
              },
              child: const Text('Simpan'),
            ),
          ],
        );
      },
    ),
  );

  ctrl.dispose();
  if (selected == null) return;
  if (!context.mounted) return;

  final provider = context.read<SessionProvider>();
  final result = await provider.changeDuration(sessionId, selected);
  if (!context.mounted) return;
  if (result == null) {
    await showErrorDialog(provider.error ?? 'Gagal mengubah durasi sesi');
    return;
  }

  onChanged?.call();
  await showSuccessDialog(
    'Durasi diubah dari ${_durationLabel(result.oldDurationMinutes)} '
    'menjadi ${_durationLabel(result.newDurationMinutes)}.\n\n'
    'Tagihan baru: Rp ${fmt.format(result.totalPrice.toInt())} (pending).',
    title: 'Durasi Diubah',
  );
}
