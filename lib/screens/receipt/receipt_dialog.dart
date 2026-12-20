import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../config/app_theme.dart';
import '../../config/brand_config.dart';
import '../../models/food_order_model.dart';
import '../../models/session_model.dart';
import '../../models/session_payments_summary.dart';
import '../../services/food_order_service.dart';
import '../../services/payment_service.dart';
import '../../services/session_service.dart';
import '../../utils/responsive.dart';

class SessionReceiptData {
  final SessionModel session;
  final SessionPaymentsSummary payments;
  final List<FoodOrderModel> foodOrders;

  const SessionReceiptData({
    required this.session,
    required this.payments,
    required this.foodOrders,
  });

  double get foodTotal => foodOrders
      .where((o) => o.status != 'cancelled')
      .fold(0.0, (sum, o) => sum + (o.totalAmount - o.discountAmount));

  double get rentalBill => (session.totalPrice ?? 0) + session.extraStickAmount;

  double get grandBill => rentalBill + foodTotal;

  double get totalPaid => payments.totalPaid + foodTotal;

  double get remaining => (grandBill - totalPaid).clamp(0, double.infinity);

  String get invoiceNumber =>
      'INV-${session.id.replaceAll('-', '').substring(0, 8).toUpperCase()}';
}

Future<SessionReceiptData> loadSessionReceipt(String sessionId) async {
  final sessionService = SessionService();
  final paymentService = PaymentService();
  final foodService = FoodOrderService();

  final session = await sessionService.getById(sessionId);
  SessionPaymentsSummary payments;
  try {
    payments = await paymentService.getAllBySession(sessionId);
  } catch (_) {
    payments = SessionPaymentsSummary(
        payments: const [], totalAmount: 0, totalPaid: 0, totalPending: 0);
  }
  List<FoodOrderModel> foodOrders;
  try {
    foodOrders = await foodService.getFoodOrdersBySession(sessionId);
  } catch (_) {
    foodOrders = const [];
  }
  return SessionReceiptData(
      session: session, payments: payments, foodOrders: foodOrders);
}

/// Tampilkan struk transaksi (sesi) dengan opsi cetak dan simpan PDF.
Future<void> showSessionReceiptDialog(
  BuildContext context, {
  required String sessionId,
  String title = 'Struk Transaksi',
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _SessionReceiptDialog(sessionId: sessionId, title: title),
  );
}

class _SessionReceiptDialog extends StatefulWidget {
  final String sessionId;
  final String title;
  const _SessionReceiptDialog({required this.sessionId, required this.title});

  @override
  State<_SessionReceiptDialog> createState() => _SessionReceiptDialogState();
}

class _SessionReceiptDialogState extends State<_SessionReceiptDialog> {
  SessionReceiptData? _data;
  String? _error;
  bool _loading = true;
  bool _printing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await loadSessionReceipt(widget.sessionId);
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _print() async {
    final data = _data;
    if (data == null || _printing) return;
    setState(() => _printing = true);
    try {
      final bytes = await _buildPdf(data);
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: 'Struk-${data.invoiceNumber}',
      );
    } catch (e) {
      if (mounted) _showError('Gagal mencetak: $e');
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Future<void> _download() async {
    final data = _data;
    if (data == null || _printing) return;
    setState(() => _printing = true);
    try {
      final bytes = await _buildPdf(data);
      await Printing.sharePdf(
        bytes: bytes,
        filename: 'struk-${data.invoiceNumber}.pdf',
      );
    } catch (e) {
      if (mounted) _showError('Gagal menyimpan struk: $e');
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  void _showError(String message) {
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Gagal'),
        content: Text(message),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('OK')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxWidth = Responsive.dialogWidth(context, max: 520.0);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    return Dialog(
      backgroundColor: kSurface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
              child: Row(
                children: [
                  const Icon(Icons.receipt_long_rounded,
                      color: kPrimaryBlue, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(widget.title,
                        style: const TextStyle(
                            color: kTextPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w700)),
                  ),
                  IconButton(
                    tooltip: 'Tutup',
                    onPressed: () => Navigator.pop(context),
                    icon:
                        const Icon(Icons.close_rounded, color: kTextSecondary),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: kBorderColor),
            Expanded(
              child: _loading
                  ? const Center(
                      child: CircularProgressIndicator(color: kPrimaryBlue))
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.error_outline,
                                    color: kErrorColor, size: 40),
                                const SizedBox(height: 8),
                                Text(_error!,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(color: kErrorColor)),
                                const SizedBox(height: 10),
                                OutlinedButton(
                                    onPressed: _load,
                                    child: const Text('Coba Lagi')),
                              ],
                            ),
                          ),
                        )
                      : SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: _ReceiptView(data: _data!),
                        ),
            ),
            if (_data != null && !_loading)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _printing ? null : _download,
                        icon: const Icon(Icons.download_rounded, size: 18),
                        label: const Text('Download PDF'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _printing ? null : _print,
                        icon: _printing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white))
                            : const Icon(Icons.print_rounded, size: 18),
                        label: const Text('Cetak'),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ReceiptView extends StatelessWidget {
  final SessionReceiptData data;
  const _ReceiptView({required this.data});

  @override
  Widget build(BuildContext context) {
    final s = data.session;
    final fmt = NumberFormat('#,###', 'id');
    final dateFmt = DateFormat('dd MMM yyyy HH:mm', 'id');
    final rows = <Widget>[
      _infoRow('No. Struk', data.invoiceNumber),
      _infoRow('Tanggal', dateFmt.format(s.startTime.toLocal())),
      _infoRow('Konsol', s.consoleName.isEmpty ? '-' : s.consoleName),
      _infoRow('Pelanggan', s.customerName ?? 'Umum'),
      _infoRow('Mulai', dateFmt.format(s.startTime.toLocal())),
      if (s.endTime != null)
        _infoRow('Selesai', dateFmt.format(s.endTime!.toLocal())),
      _infoRow('Durasi',
          '${s.durationMinutes ?? 0} menit (booking ${s.bookedDurationMinutes ?? 0} menit)'),
      if (s.extraStickCount > 0)
        _infoRow('Stik tambahan',
            '${s.extraStickCount} • Rp ${fmt.format(s.extraStickAmount.toInt())}'),
    ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF0F0F1A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kBorderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(
            child: Column(
              children: [
                Text(BrandConfig.appName,
                    style: TextStyle(
                        color: kPrimaryBlue,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.5)),
                Text('STRUK TRANSAKSI',
                    style: TextStyle(
                        color: kTextSecondary, fontSize: 10, letterSpacing: 2)),
              ],
            ),
          ),
          const Divider(color: kBorderColor, height: 18),
          ...rows,
          if (data.payments.payments.isNotEmpty) ...[
            const Divider(color: kBorderColor, height: 18),
            const Text('PEMBAYARAN',
                style: TextStyle(
                    color: kTextSecondary,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1)),
            const SizedBox(height: 4),
            ...data.payments.payments
                .where((p) => p.paymentStatus != 'refunded')
                .map(
                  (p) => Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            p.notes?.isNotEmpty == true
                                ? p.notes!
                                : (p.paymentMethod == 'cash'
                                    ? 'Tunai'
                                    : p.paymentMethod.toUpperCase()),
                            style: const TextStyle(
                                color: kTextPrimary, fontSize: 11),
                          ),
                        ),
                        Text('Rp ${fmt.format(p.totalPayment.toInt())}',
                            style: TextStyle(
                                color: p.paymentStatus == 'paid'
                                    ? kSuccessColor
                                    : kWarningColor,
                                fontSize: 11,
                                fontWeight: FontWeight.w600)),
                        const SizedBox(width: 6),
                        Text(p.paymentStatus == 'paid' ? 'LUNAS' : 'PENDING',
                            style: TextStyle(
                                color: p.paymentStatus == 'paid'
                                    ? kSuccessColor
                                    : kWarningColor,
                                fontSize: 9,
                                fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ),
          ],
          if (data.foodOrders.isNotEmpty) ...[
            const Divider(color: kBorderColor, height: 18),
            const Text('PESANAN MAKANAN/MINUMAN',
                style: TextStyle(
                    color: kTextSecondary,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1)),
            for (final order
                in data.foodOrders.where((o) => o.status != 'cancelled')) ...[
              const SizedBox(height: 4),
              Text(order.orderNumber,
                  style: const TextStyle(
                      color: kTextPrimary,
                      fontSize: 11,
                      fontWeight: FontWeight.w600)),
              for (final item in order.items)
                Padding(
                  padding: const EdgeInsets.only(left: 8, top: 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                            '${item.quantity}× ${item.menuItem?.name ?? item.menuItemId}',
                            style: const TextStyle(
                                color: kTextSecondary, fontSize: 10)),
                      ),
                      Text('Rp ${fmt.format(item.subtotal.toInt())}',
                          style: const TextStyle(
                              color: kTextSecondary, fontSize: 10)),
                    ],
                  ),
                ),
            ],
          ],
          const Divider(color: kBorderColor, height: 18),
          _totalRow('Tagihan rental', data.rentalBill, fmt),
          if (data.foodTotal > 0)
            _totalRow('Makanan/Minuman', data.foodTotal, fmt),
          _totalRow('Total tagihan', data.grandBill, fmt, bold: true),
          _totalRow('Total dibayar', data.totalPaid, fmt, color: kSuccessColor),
          if (data.remaining > 0)
            _totalRow('Sisa tagihan', data.remaining, fmt,
                color: kWarningColor),
          const SizedBox(height: 10),
          const Center(
            child: Text('Terima kasih telah bermain di Byone Arena',
                style: TextStyle(color: kTextSecondary, fontSize: 9)),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
                width: 92,
                child: Text(label,
                    style:
                        const TextStyle(color: kTextSecondary, fontSize: 10))),
            Expanded(
                child: Text(value,
                    style: const TextStyle(color: kTextPrimary, fontSize: 10))),
          ],
        ),
      );

  Widget _totalRow(String label, double value, NumberFormat fmt,
          {bool bold = false, Color? color}) =>
      Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(
          children: [
            Expanded(
              child: Text(label,
                  style: TextStyle(
                      color: color ?? kTextSecondary,
                      fontSize: bold ? 12 : 10,
                      fontWeight: bold ? FontWeight.w700 : FontWeight.normal)),
            ),
            Text('Rp ${fmt.format(value.toInt())}',
                style: TextStyle(
                    color: color ?? kTextPrimary,
                    fontSize: bold ? 13 : 10,
                    fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
          ],
        ),
      );
}

Future<Uint8List> _buildPdf(SessionReceiptData data) async {
  final doc = pw.Document();
  final s = data.session;
  final fmt = NumberFormat('#,###', 'id');
  final dateFmt = DateFormat('dd MMM yyyy HH:mm', 'id');
  final lines = <List<String>>[
    ['No. Struk', data.invoiceNumber],
    ['Tanggal', dateFmt.format(s.startTime.toLocal())],
    ['Konsol', s.consoleName.isEmpty ? '-' : s.consoleName],
    ['Pelanggan', s.customerName ?? 'Umum'],
    ['Durasi', '${s.durationMinutes ?? 0} menit'],
    if (s.extraStickCount > 0)
      [
        'Stik tambahan',
        '${s.extraStickCount} • Rp ${fmt.format(s.extraStickAmount.toInt())}'
      ],
  ];

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a5,
      margin: const pw.EdgeInsets.all(24),
      build: (context) => [
        pw.Center(
          child: pw.Column(children: [
            pw.Text(BrandConfig.appName,
                style: const pw.TextStyle(
                    fontSize: 16, fontWeight: pw.FontWeight.bold)),
            pw.Text('STRUK TRANSAKSI', style: const pw.TextStyle(fontSize: 9)),
          ]),
        ),
        pw.SizedBox(height: 12),
        pw.TableHelper.fromTextArray(
          data: lines,
          border: null,
          headerCount: 0,
          cellStyle: const pw.TextStyle(fontSize: 9),
          columnWidths: {
            0: const pw.FixedColumnWidth(90),
            1: const pw.FlexColumnWidth(),
          },
        ),
        if (data.payments.payments.isNotEmpty) ...[
          pw.SizedBox(height: 10),
          pw.Text('PEMBAYARAN',
              style: const pw.TextStyle(
                  fontSize: 9, fontWeight: pw.FontWeight.bold)),
          pw.TableHelper.fromTextArray(
            headers: const ['Keterangan', 'Nominal', 'Status'],
            data: data.payments.payments
                .where((p) => p.paymentStatus != 'refunded')
                .map((p) => [
                      p.notes?.isNotEmpty == true
                          ? p.notes!
                          : (p.paymentMethod == 'cash'
                              ? 'Tunai'
                              : p.paymentMethod.toUpperCase()),
                      'Rp ${fmt.format(p.totalPayment.toInt())}',
                      p.paymentStatus == 'paid' ? 'LUNAS' : 'PENDING',
                    ])
                .toList(),
            border: null,
            headerStyle:
                const pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
            cellStyle: const pw.TextStyle(fontSize: 8),
          ),
        ],
        if (data.foodOrders.isNotEmpty) ...[
          pw.SizedBox(height: 10),
          pw.Text('PESANAN MAKANAN/MINUMAN',
              style: const pw.TextStyle(
                  fontSize: 9, fontWeight: pw.FontWeight.bold)),
          for (final order
              in data.foodOrders.where((o) => o.status != 'cancelled')) ...[
            pw.SizedBox(height: 4),
            pw.Text(order.orderNumber,
                style: const pw.TextStyle(
                    fontSize: 9, fontWeight: pw.FontWeight.bold)),
            for (final item in order.items)
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                      '${item.quantity}× ${item.menuItem?.name ?? item.menuItemId}',
                      style: const pw.TextStyle(fontSize: 8)),
                  pw.Text('Rp ${fmt.format(item.subtotal.toInt())}',
                      style: const pw.TextStyle(fontSize: 8)),
                ],
              ),
          ],
        ],
        pw.SizedBox(height: 12),
        pw.Divider(),
        _pdfTotal('Tagihan rental', data.rentalBill, fmt),
        if (data.foodTotal > 0)
          _pdfTotal('Makanan/Minuman', data.foodTotal, fmt),
        _pdfTotal('Total tagihan', data.grandBill, fmt, bold: true),
        _pdfTotal('Total dibayar', data.totalPaid, fmt),
        if (data.remaining > 0) _pdfTotal('Sisa tagihan', data.remaining, fmt),
        pw.SizedBox(height: 12),
        pw.Center(
            child: pw.Text('Terima kasih telah bermain di Byone Arena',
                style: const pw.TextStyle(fontSize: 8))),
      ],
    ),
  );
  return doc.save();
}

pw.Widget _pdfTotal(String label, double value, NumberFormat fmt,
    {bool bold = false}) {
  return pw.Padding(
    padding: const pw.EdgeInsets.only(top: 3),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(label,
            style: pw.TextStyle(
                fontSize: bold ? 10 : 8,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
        pw.Text('Rp ${fmt.format(value.toInt())}',
            style: pw.TextStyle(
                fontSize: bold ? 10 : 8,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
      ],
    ),
  );
}
