import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../config/app_theme.dart';
import '../../models/console_model.dart';
import '../../providers/session_provider.dart';
import '../../utils/app_dialog.dart';

import '../../utils/responsive.dart';

/// Dialog pindah sesi aktif ke konsol kosong.
Future<void> showMoveSessionDialog(
  BuildContext context, {
  required String sessionId,
  required String sourceConsoleName,
  required bool isPackage,
  VoidCallback? onChanged,
}) async {
  final sessionProvider = context.read<SessionProvider>();
  List<ConsoleModel>? targets;
  String? error;
  String? selectedId;
  bool loading = true;
  bool submitting = false;
  bool started = false;

  final moved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSt) {
        Future<void> load() async {
          setSt(() {
            loading = true;
            error = null;
          });
          final result = await sessionProvider.getMoveTargets(sessionId);
          if (!ctx.mounted) return;
          setSt(() {
            loading = false;
            targets = result;
            error = result == null
                ? (sessionProvider.error ?? 'Gagal mengambil konsol tujuan')
                : null;
            if (result != null && result.isNotEmpty) {
              final stillValid =
                  selectedId != null && result.any((c) => c.id == selectedId);
              if (!stillValid) selectedId = result.first.id;
            }
          });
        }

        if (!started) {
          started = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (ctx.mounted) load();
          });
        }

        final fmt = NumberFormat('#,###', 'id');
        final list = targets ?? const <ConsoleModel>[];

        return AlertDialog(
          backgroundColor: kSurface,
          title: const Row(
            children: [
              Icon(Icons.swap_horiz_rounded, color: kPrimaryBlue, size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text('Pindah Konsol', style: TextStyle(fontSize: 17)),
              ),
            ],
          ),
          content: SizedBox(
            width: Responsive.dialogWidth(context, max: 440.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sesi aktif di $sourceConsoleName',
                  style: const TextStyle(
                      color: kTextPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  isPackage
                      ? 'Harga paket tetap. Semua konsol kosong bisa dipilih.'
                      : 'Hanya konsol kosong dengan harga/tier sama yang ditampilkan. '
                          'Unit yang masih menyimpan waktu pelanggan lain tetap '
                          'bisa dipilih; waktu simpan tersebut tidak hilang.',
                  style: const TextStyle(color: kTextSecondary, fontSize: 11),
                ),
                const SizedBox(height: 12),
                if (error != null) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: kErrorColor.withAlpha(15),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: kErrorColor.withAlpha(50)),
                    ),
                    child: Text(error!,
                        style:
                            const TextStyle(color: kErrorColor, fontSize: 11)),
                  ),
                  if (targets == null)
                    OutlinedButton(
                        onPressed: load, child: const Text('Coba Lagi')),
                ],
                if (loading)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                        child: CircularProgressIndicator(color: kPrimaryBlue)),
                  )
                else if (list.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: kWarningColor.withAlpha(15),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: kWarningColor.withAlpha(50)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Tidak ada konsol kosong yang bisa menjadi tujuan.',
                          style: TextStyle(color: kWarningColor, fontSize: 12),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Unit yang sedang dipakai tidak bisa dipilih. '
                          'Tekan Cek Ulang setelah sesi di unit tujuan selesai.',
                          style: TextStyle(color: kTextSecondary, fontSize: 10),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: submitting ? null : load,
                          icon: const Icon(Icons.refresh_rounded, size: 14),
                          label: const Text('Cek Ulang',
                              style: TextStyle(fontSize: 11)),
                        ),
                      ],
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 320),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final c = list[i];
                        final selected = selectedId == c.id;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          decoration: BoxDecoration(
                            color: selected
                                ? kPrimaryBlue.withAlpha(18)
                                : kCardColor,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: selected ? kPrimaryBlue : kBorderColor,
                              width: selected ? 1.2 : 0.6,
                            ),
                          ),
                          child: InkWell(
                            onTap: submitting
                                ? null
                                : () => setSt(() => selectedId = c.id),
                            borderRadius: BorderRadius.circular(8),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 10),
                              child: Row(
                                children: [
                                  Icon(
                                    selected
                                        ? Icons.radio_button_checked_rounded
                                        : Icons.radio_button_off_rounded,
                                    size: 18,
                                    color: selected
                                        ? kPrimaryBlue
                                        : kTextSecondary,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(c.name,
                                            style: const TextStyle(
                                                color: kTextPrimary,
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600)),
                                        Text(
                                          '${c.consoleType} • '
                                          'Rp ${fmt.format(c.pricePerHour.toInt())}/jam',
                                          style: const TextStyle(
                                              color: kTextSecondary,
                                              fontSize: 10),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: submitting || loading || selectedId == null
                  ? null
                  : () async {
                      setSt(() => submitting = true);
                      final result = await sessionProvider.moveSession(
                          sessionId, selectedId!);
                      if (!ctx.mounted) return;
                      if (result == null) {
                        setSt(() {
                          submitting = false;
                          error =
                              sessionProvider.error ?? 'Gagal memindahkan sesi';
                        });
                        return;
                      }
                      Navigator.pop(ctx, true);
                    },
              child: submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : const Text('Pindahkan'),
            ),
          ],
        );
      },
    ),
  );

  if (moved == true && context.mounted) {
    onChanged?.call();
    await showSuccessDialog(
      'Sesi berhasil dipindahkan ke konsol tujuan.\n\n'
      'Waktu, pelanggan, poin, dan pembayaran tidak berubah.',
      title: 'Sesi Dipindahkan',
    );
  }
}
