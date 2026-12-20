import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../config/app_theme.dart';
import '../../providers/session_provider.dart';
import '../../providers/stick_price_provider.dart';
import '../../utils/app_dialog.dart';

import '../../utils/responsive.dart';

/// Dialog tambah stik/controller pada sesi aktif.
///
/// Biaya stik bersifat flat sekali tambah dan dibayar langsung (tunai).
/// Backend menyimpan harga pada saat transaksi, sehingga perubahan tarif
/// di menu Konsol tidak mengubah tagihan sesi yang sudah berjalan.
Future<void> showAddStickDialog(
  BuildContext context, {
  required String sessionId,
  required String consoleName,
  required String customerName,
  required int includedSticks,
  required int extraStickCount,
  VoidCallback? onChanged,
}) async {
  final priceProvider = context.read<StickPriceProvider>();
  await priceProvider.load();
  if (!context.mounted) return;
  final pricePerStick = priceProvider.price;

  if (!priceProvider.enabled) {
    await showWarningDialog(
      'Fitur tambah stik sedang dinonaktifkan.\n\n'
      'Aktifkan kembali di menu Konsol → Harga Tambah Stik.',
      title: 'Tambah Stik Nonaktif',
    );
    return;
  }

  if (pricePerStick <= 0) {
    await showWarningDialog(
      'Harga tambah stik belum diatur atau gagal dimuat.\n\n'
      'Atur di menu Konsol → Harga Tambah Stik.',
      title: 'Harga Stik Belum Diatur',
    );
    return;
  }

  final fmt = NumberFormat('#,###', 'id');
  final qtyCtrl = TextEditingController(text: '1');
  final cashCtrl = TextEditingController();
  String? error;

  final result = await showDialog<Map<String, dynamic>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSt) {
        final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
        final validQty = qty >= 1 && qty <= 10;
        final total = pricePerStick * (validQty ? qty : 0);
        final cash = double.tryParse(cashCtrl.text.trim()) ?? 0;
        final change = cash - total;

        return AlertDialog(
          backgroundColor: kSurface,
          title: const Row(
            children: [
              Icon(Icons.sports_esports_rounded,
                  color: kSuccessColor, size: 22),
              SizedBox(width: 8),
              Expanded(
                  child: Text('Tambah Stik', style: TextStyle(fontSize: 17))),
            ],
          ),
          content: SizedBox(
            width: Responsive.dialogWidth(context, max: 380.0),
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
                  'Stik bawaan: $includedSticks • '
                  'stik tambahan saat ini: $extraStickCount '
                  '(total ${includedSticks + extraStickCount} stik)',
                  style: const TextStyle(color: kTextSecondary, fontSize: 11),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: qtyCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Jumlah stik tambahan',
                    helperText: 'Maksimal 10 stik per transaksi',
                    prefixIcon: Icon(Icons.add_circle_outline, size: 18),
                  ),
                  onChanged: (_) => setSt(() => error = null),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: kSuccessColor.withAlpha(18),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: kSuccessColor.withAlpha(60)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Biaya: Rp ${fmt.format(total.toInt())}',
                        style: const TextStyle(
                            color: kTextPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Rp ${fmt.format(pricePerStick.toInt())}/stik • '
                        'flat sekali tambah, tidak ditagih lagi saat tambah waktu.',
                        style: const TextStyle(
                            color: kTextSecondary, fontSize: 10),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: cashCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'Uang Diterima (Rp)',
                    prefixIcon: const Icon(Icons.payments_outlined, size: 18),
                    errorText: error,
                  ),
                  onChanged: (_) => setSt(() => error = null),
                ),
                const SizedBox(height: 6),
                Text(
                  cash > 0 && change >= 0
                      ? 'Kembalian: Rp ${fmt.format(change.toInt())}'
                      : 'Masukkan uang tunai yang diterima.',
                  style: TextStyle(
                    color: cash > 0 && change >= 0
                        ? kSuccessColor
                        : kTextSecondary,
                    fontSize: 11,
                  ),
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
              style: ElevatedButton.styleFrom(backgroundColor: kSuccessColor),
              onPressed: () {
                if (!validQty) {
                  setSt(() => error = 'Jumlah stik harus 1–10');
                  return;
                }
                if (cash < total) {
                  setSt(() => error =
                      'Uang kurang — minimal Rp ${fmt.format(total.toInt())}');
                  return;
                }
                Navigator.pop(ctx, {'qty': qty, 'cash': cash});
              },
              child: const Text('Tambah & Bayar'),
            ),
          ],
        );
      },
    ),
  );

  qtyCtrl.dispose();
  cashCtrl.dispose();
  if (result == null || !context.mounted) return;

  final provider = context.read<SessionProvider>();
  final added = await provider.addStick(
    sessionId,
    quantity: result['qty'] as int,
    cashReceived: result['cash'] as double,
  );
  if (!context.mounted) return;

  if (added == null) {
    await showErrorDialog(provider.error ?? 'Gagal menambah stik');
    return;
  }

  onChanged?.call();
  await showSuccessDialog(
    '${result['qty']} stik ditambahkan.\n\n'
    'Total stik: ${added.totalStickCount} '
    '(${added.includedSticks} bawaan + ${added.extraStickCount} tambahan)\n'
    'Dibayar: Rp ${fmt.format(added.paymentAmount.toInt())}\n'
    'Kembalian: Rp ${fmt.format(added.changeAmount.toInt())}\n\n'
    'Biaya stik tidak akan ditagih lagi saat waktu diperpanjang.',
    title: 'Stik Ditambahkan',
  );
}
