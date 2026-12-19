import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../config/app_theme.dart';
import '../../providers/stick_price_provider.dart';
import '../../utils/app_dialog.dart';

/// Dialog pengaturan global harga tambah stik.
Future<void> showStickPriceDialog(BuildContext context) async {
  final provider = context.read<StickPriceProvider>();
  if (provider.price <= 0) {
    await provider.load();
  }
  if (!context.mounted) return;

  final fmt = NumberFormat('#,###', 'id');
  final ctrl = TextEditingController(
    text: provider.price > 0 ? provider.price.toInt().toString() : '1000',
  );
  String? error;

  final value = await showDialog<double>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSt) {
        final price = double.tryParse(ctrl.text.trim()) ?? 0;
        return AlertDialog(
          backgroundColor: kSurface,
          title: const Row(
            children: [
              Icon(Icons.price_change_rounded, color: kSuccessColor, size: 22),
              SizedBox(width: 8),
              Expanded(
                child:
                    Text('Harga Tambah Stik', style: TextStyle(fontSize: 17)),
              ),
            ],
          ),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Berlaku global untuk semua konsol. Biaya bersifat flat '
                  'sekali tambah dan tidak ditagih ulang saat waktu diperpanjang.',
                  style: TextStyle(color: kTextSecondary, fontSize: 11),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ctrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Harga per stik tambahan (Rp)',
                    prefixIcon: const Icon(Icons.payments_outlined, size: 18),
                    errorText: error,
                  ),
                  onChanged: (_) => setSt(() => error = null),
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: kSuccessColor.withAlpha(18),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: kSuccessColor.withAlpha(60)),
                  ),
                  child: Text(
                    'Harga saat ini: Rp ${fmt.format(provider.price.toInt())}/stik',
                    style: const TextStyle(
                        color: kTextPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600),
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
                if (price <= 0) {
                  setSt(() => error = 'Harga harus lebih dari 0');
                  return;
                }
                Navigator.pop(ctx, price);
              },
              child: const Text('Simpan'),
            ),
          ],
        );
      },
    ),
  );

  ctrl.dispose();
  if (value == null || !context.mounted) return;

  final ok = await provider.update(value);
  if (!context.mounted) return;
  if (!ok) {
    await showErrorDialog(provider.error ?? 'Gagal menyimpan harga stik');
    return;
  }
  await showSuccessDialog(
    'Harga tambah stik menjadi Rp ${fmt.format(provider.price.toInt())}/stik.',
    title: 'Harga Stik Disimpan',
  );
}
