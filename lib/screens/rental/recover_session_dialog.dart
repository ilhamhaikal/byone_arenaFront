import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../config/app_theme.dart';
import '../../models/console_model.dart';
import '../../models/dashboard_summary_model.dart';
import '../../models/session_model.dart';
import '../../services/session_service.dart';
import '../../utils/responsive.dart';

/// Dialog memilih unit tujuan saat melanjutkan sesi yang waktunya disimpan.
///
/// Jika konsol asal sedang dipakai, kasir/admin dapat memilih unit lain yang
/// harga/tier-nya sama. Sesi paket boleh dipulihkan di unit kosong mana pun
/// karena harga paketnya tetap.
Future<SessionModel?> showRecoverSessionDialog(
  BuildContext context, {
  required InterruptedSessionSummary item,
  required String reasonLabel,
}) {
  final service = SessionService();
  List<ConsoleModel>? targets;
  String? error;
  String? selectedId;
  bool loading = true;
  bool submitting = false;
  bool started = false;

  final fmt = NumberFormat('#,###', 'id');
  final savedAt = item.interruptedAt == null
      ? ''
      : DateFormat('dd/MM/yyyy HH:mm').format(item.interruptedAt!.toLocal());
  final expiry = item.savedTimeExpiresAt == null
      ? ''
      : DateFormat('dd/MM/yyyy HH:mm')
          .format(item.savedTimeExpiresAt!.toLocal());

  return showDialog<SessionModel>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSt) {
        Future<void> load() async {
          setSt(() {
            loading = true;
            error = null;
          });
          try {
            final result = await service.getRecoveryTargets(item.sessionId);
            if (!ctx.mounted) return;
            setSt(() {
              loading = false;
              targets = result;
              if (result.isNotEmpty) {
                final stillValid =
                    selectedId != null && result.any((c) => c.id == selectedId);
                if (!stillValid) {
                  // Utamakan konsol asal bila masih kosong.
                  final source = result.where((c) => c.id == item.consoleId);
                  selectedId =
                      source.isNotEmpty ? source.first.id : result.first.id;
                }
              }
            });
          } catch (e) {
            if (!ctx.mounted) return;
            setSt(() {
              loading = false;
              targets = null;
              error = e.toString().replaceFirst('Exception: ', '');
            });
          }
        }

        if (!started) {
          started = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (ctx.mounted) load();
          });
        }

        final list = targets ?? const <ConsoleModel>[];
        final sourceAvailable = list.any((c) => c.id == item.consoleId);

        return AlertDialog(
          backgroundColor: kSurface,
          title: const Row(
            children: [
              Icon(Icons.restore_rounded, color: kWarningColor, size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text('Lanjutkan Waktu Simpan',
                    style: TextStyle(fontSize: 17)),
              ),
            ],
          ),
          content: SizedBox(
            width: Responsive.dialogWidth(context, max: 480.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sesi lama: ${item.consoleName} • ${item.customerName}',
                  style: const TextStyle(
                      color: kTextPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600),
                ),
                if (savedAt.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    'Disimpan: $savedAt'
                    '${reasonLabel.isNotEmpty ? ' • $reasonLabel' : ''}',
                    style: const TextStyle(color: kTextSecondary, fontSize: 11),
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  'Sisa waktu: ${item.remainingMinutes} menit',
                  style: const TextStyle(
                      color: kWarningColor,
                      fontSize: 14,
                      fontWeight: FontWeight.w700),
                ),
                if (expiry.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text('Berlaku sampai: $expiry',
                      style:
                          const TextStyle(color: kTextSecondary, fontSize: 11)),
                ],
                const SizedBox(height: 12),
                Text(
                  item.isPackage
                      ? 'Sesi paket: harga paket tetap, jadi semua unit kosong '
                          'bisa dipilih.'
                      : 'Hanya unit kosong dengan harga/tier yang sama yang '
                          'ditampilkan.',
                  style: const TextStyle(color: kTextSecondary, fontSize: 11),
                ),
                if (!loading && targets != null && !sourceAvailable) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: kWarningColor.withAlpha(15),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: kWarningColor.withAlpha(50)),
                    ),
                    child: const Text(
                      'Konsol asal sedang dipakai. Pilih unit lain dengan '
                      'harga/tier yang sama.',
                      style: TextStyle(color: kWarningColor, fontSize: 11),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                if (error != null) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: kErrorColor.withAlpha(15),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: kErrorColor.withAlpha(50)),
                    ),
                    child: Text(error!,
                        style:
                            const TextStyle(color: kErrorColor, fontSize: 11)),
                  ),
                  const SizedBox(height: 6),
                  OutlinedButton(
                    onPressed: submitting ? null : load,
                    child: const Text('Coba Lagi'),
                  ),
                ] else if (loading)
                  const Padding(
                    padding: EdgeInsets.all(22),
                    child: Center(
                      child: CircularProgressIndicator(color: kPrimaryBlue),
                    ),
                  )
                else if (list.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: kWarningColor.withAlpha(15),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: kWarningColor.withAlpha(50)),
                    ),
                    child: const Text(
                      'Tidak ada unit kosong dengan harga/tier yang sama. '
                      'Akhiri sesi di unit lain terlebih dahulu.',
                      style: TextStyle(color: kWarningColor, fontSize: 11),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 300),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final c = list[i];
                        final selected = selectedId == c.id;
                        final isSource = c.id == item.consoleId;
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
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(c.name,
                                                  style: const TextStyle(
                                                      color: kTextPrimary,
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w600)),
                                            ),
                                            if (isSource) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 5,
                                                        vertical: 1),
                                                decoration: BoxDecoration(
                                                  color: kSuccessColor
                                                      .withAlpha(20),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: const Text(
                                                  'Konsol asal',
                                                  style: TextStyle(
                                                      color: kSuccessColor,
                                                      fontSize: 8),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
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
              onPressed: submitting ? null : () => Navigator.pop(ctx, null),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: submitting || loading || selectedId == null
                  ? null
                  : () async {
                      setSt(() {
                        submitting = true;
                        error = null;
                      });
                      try {
                        final session = await service.recover(
                          item.sessionId,
                          targetConsoleId: selectedId,
                        );
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx, session);
                      } catch (e) {
                        if (!ctx.mounted) return;
                        setSt(() {
                          submitting = false;
                          error = e.toString().replaceFirst('Exception: ', '');
                        });
                      }
                    },
              child: submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Lanjutkan'),
            ),
          ],
        );
      },
    ),
  );
}
