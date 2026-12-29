import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../config/app_theme.dart';
import '../../config/brand_config.dart';
import '../../models/food_order_model.dart';
import '../../models/payment_model.dart';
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

  /// Tanggal transaksi yang dipilih dari Riwayat Rental. Null = struk
  /// sesi penuh (bukan per tanggal transaksi).
  final DateTime? receiptDate;

  const SessionReceiptData({
    required this.session,
    required this.payments,
    required this.foodOrders,
    this.receiptDate,
  });

  List<PaymentModel> get activePayments =>
      payments.payments.where((p) => p.paymentStatus != 'refunded').toList();

  bool get hasPayments => activePayments.isNotEmpty;

  double get foodTotal => foodOrders
      .where((o) => o.status != 'cancelled')
      .fold(0.0, (sum, o) => sum + (o.totalAmount - o.discountAmount));

  /// Subtotal rental SEBELUM diskon. Payment adalah sumber kebenaran; jika
  /// belum ada payment (mis. sesi gratis tanpa baris pembayaran), pakai
  /// total_price sesi sebagai fallback.
  double get rentalSubtotal {
    if (!hasPayments) {
      return (session.totalPrice ?? 0) + session.extraStickAmount;
    }
    return activePayments.fold(0.0, (sum, p) => sum + p.amount);
  }

  /// Diskon dari voucher (termasuk voucher GRATIS 100%).
  double get voucherDiscount => activePayments
      .where((p) => p.voucherId != null)
      .fold(0.0, (sum, p) => sum + p.discountAmount);

  /// Diskon manual + diskon otomatis (happy hour/member, dsb).
  double get otherDiscount => activePayments.fold(0.0, (sum, p) {
        final manual = p.voucherId == null ? p.discountAmount : 0.0;
        return sum + manual + p.autoDiscountAmount;
      });

  double get discountTotal => voucherDiscount + otherDiscount;

  double get rentalTotal =>
      (rentalSubtotal - discountTotal).clamp(0, double.infinity);

  double get grandBill => rentalTotal + foodTotal;

  double get totalPaid => payments.totalPaid + foodTotal;

  double get remaining => (grandBill - totalPaid).clamp(0, double.infinity);

  /// Voucher yang dipakai, dikelompokkan per kode untuk baris ringkasan.
  Map<String, double> get voucherLines {
    final map = <String, double>{};
    for (final p in activePayments) {
      if (p.voucherId == null || p.discountAmount <= 0) continue;
      final code = p.voucher?.code;
      final label = (code != null && code.isNotEmpty)
          ? code
          : (p.voucher?.name ?? 'Voucher');
      map[label] = (map[label] ?? 0) + p.discountAmount;
    }
    return map;
  }

  /// Tagihan nol karena voucher GRATIS / diskon penuh.
  bool get isFullyFree => grandBill <= 0 && totalPaid <= 0;

  /// Satu payment = struk per transaksi (dari Riwayat Rental). Null berarti
  /// struk sesi penuh (mis. setelah sesi selesai) yang boleh memuat semua
  /// pembayaran sesi.
  PaymentModel? get selectedPayment =>
      activePayments.length == 1 ? activePayments.first : null;

  String get transactionKindLabel {
    switch (selectedPayment?.paymentKind) {
      case 'stick':
        return 'Tambah stik';
      case 'extension':
        return 'Perpanjangan';
      case 'rental':
        return 'Pembayaran sewa';
      default:
        return 'Transaksi';
    }
  }

  DateTime? get transactionDate =>
      selectedPayment?.paidAt ?? selectedPayment?.createdAt;

  String get transactionRef {
    final p = selectedPayment;
    if (p == null) return '';
    final compact = p.id.replaceAll('-', '').toUpperCase();
    return compact.length >= 8 ? compact.substring(0, 8) : compact;
  }

  String get invoiceNumber {
    final base =
        'INV-${session.id.replaceAll('-', '').substring(0, 8).toUpperCase()}';
    final p = selectedPayment;
    if (p == null) return base;
    final compact = p.id.replaceAll('-', '').toUpperCase();
    final suffix = compact.length >= 4 ? compact.substring(0, 4) : compact;
    return '$base-$suffix';
  }
}

Future<SessionReceiptData> loadSessionReceipt(
  String sessionId, {
  String? paymentId,
  DateTime? receiptDate,
}) async {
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

  // Struk dari Riwayat Rental harus hanya memuat transaksi pada tanggal
  // yang dipilih, bukan seluruh pembayaran sesi sebelumnya. Ini penting
  // untuk audit. Jika receiptDate null, paymentId dipakai sebagai fallback.
  if (receiptDate != null) {
    final target = DateFormat('yyyy-MM-dd').format(receiptDate.toLocal());
    final selected = payments.payments
        .where((p) =>
            DateFormat('yyyy-MM-dd').format(p.createdAt.toLocal()) == target)
        .toList();
    final totalAmount =
        selected.fold<double>(0, (sum, p) => sum + p.totalPayment);
    final totalPaid = selected
        .where((p) => p.paymentStatus == 'paid')
        .fold<double>(0, (sum, p) => sum + p.totalPayment);
    final totalPending = selected
        .where((p) => p.paymentStatus == 'pending')
        .fold<double>(0, (sum, p) => sum + p.totalPayment);
    payments = SessionPaymentsSummary(
      payments: selected,
      totalAmount: totalAmount,
      totalPaid: totalPaid,
      totalPending: totalPending,
    );
    foodOrders = const [];
  } else if (paymentId != null && paymentId.isNotEmpty) {
    final selected = payments.payments.where((p) => p.id == paymentId).toList();
    final totalAmount =
        selected.fold<double>(0, (sum, p) => sum + p.totalPayment);
    final totalPaid = selected
        .where((p) => p.paymentStatus == 'paid')
        .fold<double>(0, (sum, p) => sum + p.totalPayment);
    final totalPending = selected
        .where((p) => p.paymentStatus == 'pending')
        .fold<double>(0, (sum, p) => sum + p.totalPayment);
    payments = SessionPaymentsSummary(
      payments: selected,
      totalAmount: totalAmount,
      totalPaid: totalPaid,
      totalPending: totalPending,
    );
    // Pesanan makanan adalah transaksi terpisah; jangan ikut di struk
    // transaksi rental.
    foodOrders = const [];
  }

  return SessionReceiptData(
      session: session,
      payments: payments,
      foodOrders: foodOrders,
      receiptDate: receiptDate);
}

/// Tampilkan struk transaksi (sesi) dengan opsi cetak dan simpan PDF.
Future<void> showSessionReceiptDialog(
  BuildContext context, {
  required String sessionId,
  String? paymentId,
  DateTime? receiptDate,
  String title = 'Struk Transaksi',
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _SessionReceiptDialog(
      sessionId: sessionId,
      paymentId: paymentId,
      receiptDate: receiptDate,
      title: title,
    ),
  );
}

class _SessionReceiptDialog extends StatefulWidget {
  final String sessionId;
  final String? paymentId;
  final DateTime? receiptDate;
  final String title;
  const _SessionReceiptDialog({
    required this.sessionId,
    this.paymentId,
    this.receiptDate,
    required this.title,
  });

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
      final data = await loadSessionReceipt(
        widget.sessionId,
        paymentId: widget.paymentId,
        receiptDate: widget.receiptDate,
      );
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
      if (data.receiptDate != null || data.selectedPayment != null) ...[
        _infoRow('Jenis Transaksi', data.transactionKindLabel),
        if (data.transactionDate != null)
          _infoRow('Tanggal Transaksi',
              dateFmt.format(data.transactionDate!.toLocal())),
        _infoRow('Ref. Pembayaran', data.transactionRef),
      ],
      _infoRow('Tanggal Sesi', dateFmt.format(s.startTime.toLocal())),
      _infoRow('Konsol', s.consoleName.isEmpty ? '-' : s.consoleName),
      _infoRow('Pelanggan', s.customerName ?? 'Umum'),
      _infoRow('Mulai', dateFmt.format(s.startTime.toLocal())),
      if (s.endTime != null)
        _infoRow('Selesai', dateFmt.format(s.endTime!.toLocal())),
      _infoRow('Durasi',
          '${s.durationMinutes ?? 0} menit (booking ${s.bookedDurationMinutes ?? 0} menit)'),
      if (s.extraStickCount > 0 &&
          (data.receiptDate == null ||
              data.activePayments.any((p) => p.paymentKind == 'stick')))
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
          if (data.activePayments.isNotEmpty) ...[
            const Divider(color: kBorderColor, height: 18),
            const Text('PEMBAYARAN',
                style: TextStyle(
                    color: kTextSecondary,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1)),
            for (var i = 0; i < data.activePayments.length; i++)
              _paymentBlock(data.activePayments[i], i, fmt),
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
          if (data.discountTotal > 0) ...[
            _totalRow('Subtotal rental', data.rentalSubtotal, fmt),
            for (final v in data.voucherLines.entries)
              _totalRow('Voucher ${v.key}', -v.value, fmt,
                  color: kSuccessColor),
            if (data.otherDiscount > 0)
              _totalRow('Diskon', -data.otherDiscount, fmt,
                  color: kSuccessColor),
            _totalRow('Total rental', data.rentalTotal, fmt),
          ] else
            _totalRow('Tagihan rental', data.rentalTotal, fmt),
          if (data.foodTotal > 0)
            _totalRow('Makanan/Minuman', data.foodTotal, fmt),
          _totalRow('Total tagihan', data.grandBill, fmt, bold: true),
          if (data.isFullyFree)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: kSuccessColor.withAlpha(20),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: kSuccessColor.withAlpha(80)),
                  ),
                  child: const Text('GRATIS',
                      style: TextStyle(
                          color: kSuccessColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1)),
                ),
              ),
            ),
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

  Widget _paymentBlock(PaymentModel p, int index, NumberFormat fmt) {
    final paid = p.paymentStatus == 'paid';
    final statusColor = paid ? kSuccessColor : kWarningColor;
    final method = switch (p.paymentMethod.toLowerCase()) {
      'cash' => 'Tunai',
      'qris' => 'QRIS',
      'transfer' => 'Transfer',
      'points' => 'Poin',
      final m => m.toUpperCase(),
    };
    final time = p.paidAt != null
        ? DateFormat('dd/MM HH:mm').format(p.paidAt!.toLocal())
        : DateFormat('dd/MM HH:mm').format(p.createdAt.toLocal());
    final hasAdj = p.discountAmount > 0 || p.autoDiscountAmount > 0;
    final voucherLabel = p.voucher?.code.isNotEmpty == true
        ? 'Voucher ${p.voucher!.code}'
        : 'Voucher';

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                    '#${index + 1} ${_paymentKindLabel(p)} • $method • $time',
                    style: const TextStyle(
                        color: kTextPrimary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600)),
              ),
              Text(paid ? 'LUNAS' : 'PENDING',
                  style: TextStyle(
                      color: statusColor,
                      fontSize: 9,
                      fontWeight: FontWeight.w700)),
            ],
          ),
          if (hasAdj) ...[
            const SizedBox(height: 3),
            _totalRow('Tagihan', p.amount, fmt),
            if (p.voucherId != null && p.discountAmount > 0)
              _totalRow(voucherLabel, -p.discountAmount, fmt,
                  color: kSuccessColor),
            if (p.voucherId == null && p.discountAmount > 0)
              _totalRow('Diskon', -p.discountAmount, fmt, color: kSuccessColor),
            if (p.autoDiscountAmount > 0)
              _totalRow('Diskon otomatis', -p.autoDiscountAmount, fmt,
                  color: kSuccessColor),
          ],
          _totalRow(paid ? 'Dibayar' : 'Tagihan', p.totalPayment, fmt,
              color: statusColor, bold: hasAdj),
          if (p.notes?.isNotEmpty == true)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(p.notes!,
                  style: const TextStyle(color: kTextSecondary, fontSize: 9)),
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
    if (data.receiptDate != null || data.selectedPayment != null) ...[
      ['Jenis Transaksi', data.transactionKindLabel],
      if (data.transactionDate != null)
        ['Tanggal Transaksi', dateFmt.format(data.transactionDate!.toLocal())],
      ['Ref. Pembayaran', data.transactionRef],
    ],
    ['Tanggal Sesi', dateFmt.format(s.startTime.toLocal())],
    ['Konsol', s.consoleName.isEmpty ? '-' : s.consoleName],
    ['Pelanggan', s.customerName ?? 'Umum'],
    ['Durasi', '${s.durationMinutes ?? 0} menit'],
    if (s.extraStickCount > 0 &&
        (data.receiptDate == null ||
            data.activePayments.any((p) => p.paymentKind == 'stick')))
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
        if (data.activePayments.isNotEmpty) ...[
          pw.SizedBox(height: 10),
          pw.Text('PEMBAYARAN',
              style: const pw.TextStyle(
                  fontSize: 9, fontWeight: pw.FontWeight.bold)),
          for (var i = 0; i < data.activePayments.length; i++)
            ..._pdfPayment(data.activePayments[i], i, fmt),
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
        if (data.discountTotal > 0) ...[
          _pdfTotal('Subtotal rental', data.rentalSubtotal, fmt),
          for (final v in data.voucherLines.entries)
            _pdfTotal('Voucher ${v.key}', -v.value, fmt),
          if (data.otherDiscount > 0)
            _pdfTotal('Diskon', -data.otherDiscount, fmt),
          _pdfTotal('Total rental', data.rentalTotal, fmt),
        ] else
          _pdfTotal('Tagihan rental', data.rentalTotal, fmt),
        if (data.foodTotal > 0)
          _pdfTotal('Makanan/Minuman', data.foodTotal, fmt),
        _pdfTotal('Total tagihan', data.grandBill, fmt, bold: true),
        if (data.isFullyFree) ...[
          pw.SizedBox(height: 4),
          pw.Center(
            child: pw.Text('GRATIS',
                style: const pw.TextStyle(
                    fontSize: 10, fontWeight: pw.FontWeight.bold)),
          ),
        ],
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

String _paymentKindLabel(PaymentModel p) => switch (p.paymentKind) {
      'stick' => 'Tambah stik',
      'extension' => 'Perpanjangan',
      _ => 'Pembayaran',
    };

Iterable<pw.Widget> _pdfPayment(
    PaymentModel p, int index, NumberFormat fmt) sync* {
  final paid = p.paymentStatus == 'paid';
  final method = switch (p.paymentMethod.toLowerCase()) {
    'cash' => 'Tunai',
    'qris' => 'QRIS',
    'transfer' => 'Transfer',
    final m => m.toUpperCase(),
  };
  final time = p.paidAt != null
      ? DateFormat('dd/MM HH:mm').format(p.paidAt!.toLocal())
      : DateFormat('dd/MM HH:mm').format(p.createdAt.toLocal());
  final hasAdj = p.discountAmount > 0 || p.autoDiscountAmount > 0;
  final voucherLabel = p.voucher?.code.isNotEmpty == true
      ? 'Voucher ${p.voucher!.code}'
      : 'Voucher';

  yield pw.SizedBox(height: 6);
  yield pw.Row(
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    children: [
      pw.Text('#${index + 1} ${_paymentKindLabel(p)} • $method • $time',
          style:
              const pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
      pw.Text(paid ? 'LUNAS' : 'PENDING',
          style: const pw.TextStyle(fontSize: 8)),
    ],
  );
  if (hasAdj) {
    yield _pdfTotal('Tagihan', p.amount, fmt);
    if (p.voucherId != null && p.discountAmount > 0) {
      yield _pdfTotal(voucherLabel, -p.discountAmount, fmt);
    }
    if (p.voucherId == null && p.discountAmount > 0) {
      yield _pdfTotal('Diskon', -p.discountAmount, fmt);
    }
    if (p.autoDiscountAmount > 0) {
      yield _pdfTotal('Diskon otomatis', -p.autoDiscountAmount, fmt);
    }
  }
  yield _pdfTotal(paid ? 'Dibayar' : 'Tagihan', p.totalPayment, fmt,
      bold: hasAdj);
  if (p.notes?.isNotEmpty == true) {
    yield pw.Text(p.notes!, style: const pw.TextStyle(fontSize: 7));
  }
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
        pw.Text(
            value < 0
                ? '-Rp ${fmt.format((-value).toInt())}'
                : 'Rp ${fmt.format(value.toInt())}',
            style: pw.TextStyle(
                fontSize: bold ? 10 : 8,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
      ],
    ),
  );
}
