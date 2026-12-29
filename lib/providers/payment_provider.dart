import 'dart:async';
import 'package:flutter/material.dart';
import '../models/payment_model.dart';
import '../models/pending_session_bill.dart';
import '../models/session_payments_summary.dart';
import '../services/payment_service.dart';

class PaymentProvider extends ChangeNotifier {
  final PaymentService _service = PaymentService();

  PaymentModel? _current;
  bool _isLoading = false;
  String? _error;

  // ── Pending payments (dashboard banner) ──
  List<PaymentModel> _pendingPayments = [];
  int _pendingCount = 0;
  Timer? _pendingPollTimer;
  int _pendingFailures = 0;
  bool _pendingLoggedDown = false;

  PaymentModel? get current => _current;
  bool get isLoading => _isLoading;
  String? get error => _error;
  List<PaymentModel> get pendingPayments => _pendingPayments;
  int get pendingCount => _pendingCount;
  bool get hasPendingPayments => _pendingCount > 0;

  /// Tagihan pending digabung per sesi (awal + semua perpanjangan).
  List<PendingSessionBill> get pendingSessionBills {
    final grouped = <String, List<PaymentModel>>{};
    for (final payment in _pendingPayments) {
      grouped.putIfAbsent(payment.sessionId, () => []).add(payment);
    }
    final bills = grouped.entries.map((entry) {
      final rows = entry.value
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      final first = rows.first;
      final amount = rows.fold<double>(0,
          (sum, p) => sum + (p.totalPayment > 0 ? p.totalPayment : p.amount));
      final notes = <String>{};
      for (final row in rows) {
        final note = row.notes?.trim() ?? '';
        if (note.isNotEmpty) notes.add(note);
      }
      return PendingSessionBill(
        sessionId: entry.key,
        consoleName: first.session?.console?.name ?? 'Konsol',
        customerName: first.session?.customer?.name ?? 'Umum',
        amount: amount,
        payments: rows,
        notes: notes.join(' | '),
      );
    }).toList()
      ..sort((a, b) => b.amount.compareTo(a.amount));
    return bills;
  }

  int get pendingSessionCount => pendingSessionBills.length;

  void clearError() {
    _error = null;
    notifyListeners();
  }

  // ── Pending payments polling ────────────────────────────────────────────
  void startPendingPolling({int interval = 10}) {
    _loadPendingPayments();
    _pendingPollTimer?.cancel();
    _pendingPollTimer = Timer.periodic(
        Duration(seconds: interval), (_) => _loadPendingPayments());
  }

  void stopPendingPolling() {
    _pendingPollTimer?.cancel();
    _pendingPollTimer = null;
  }

  /// Paksa muat ulang daftar pending saat dashboard dibuka/di-refresh.
  Future<void> refreshPending() => _loadPendingPayments();

  Future<void> _loadPendingPayments() async {
    try {
      final response = await _service.getPending();
      _pendingPayments = response.payments;
      _pendingCount = response.pendingCount;
      _pendingFailures = 0;
      if (_pendingLoggedDown) {
        _pendingLoggedDown = false;
        debugPrint('PendingPayments: koneksi ke server pulih');
      }
      notifyListeners();
    } catch (e) {
      _pendingFailures++;
      // Jangan spam log/UI saat server restart atau kabel putus: cukup catat
      // sekali sampai koneksi pulih. Polling tetap berjalan otomatis.
      if (!_pendingLoggedDown) {
        _pendingLoggedDown = true;
        debugPrint(
            'PendingPayments: server tidak terjangkau, mencoba ulang otomatis ($e)');
      }
    }
  }

  /// True bila polling terakhir gagal (dipakai banner untuk status ringan).
  bool get pendingServerUnreachable => _pendingFailures > 0;

  /// Optimistic: hapus pembayaran dari list segera + refresh dari server.
  void removePendingOptimistic(String paymentId) {
    _pendingPayments.removeWhere((p) => p.id == paymentId);
    _pendingCount = _pendingPayments.length;
    notifyListeners();
    // Refresh dari server untuk sinkronisasi
    _loadPendingPayments();
  }

  @override
  void dispose() {
    stopPendingPolling();
    super.dispose();
  }

  Future<PaymentModel?> getBySession(String sessionId) async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      _current = await _service.getBySession(sessionId);
      return _current;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      return null;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Ambil ringkasan SELURUH payment sebuah sesi (base + semua perpanjangan).
  /// Gunakan ini (bukan [getBySession]) saat mengakhiri sesi, supaya total
  /// tagihan/pending yang ditampilkan benar walau sesi sudah di-extend > 1×.
  Future<SessionPaymentsSummary?> getAllBySession(String sessionId) async {
    _error = null;
    try {
      return await _service.getAllBySession(sessionId);
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  Future<PaymentModel?> getById(String id) async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      _current = await _service.getById(id);
      return _current;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      return null;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// [voucherCode] opsional — kode voucher diskon
  /// [paymentMethod] cash (default) | qris | transfer
  Future<PaymentModel?> createCash({
    required String sessionId,
    required double cashReceived,
    String paymentMethod = 'cash',
    String? voucherCode,
    String? notes,
  }) async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      final payment = await _service.createCash(
        sessionId: sessionId,
        cashReceived: cashReceived,
        paymentMethod: paymentMethod,
        voucherCode: voucherCode,
        notes: notes,
      );
      _current = payment;
      notifyListeners();
      return payment;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return null;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> refund(String id) async {
    _error = null;
    try {
      final updated = await _service.refund(id);
      if (_current?.id == id) _current = updated;
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  /// Lunasi seluruh pending satu sesi dengan satu uang tunai/metode.
  Future<SessionPendingConfirmation?> confirmSessionPending({
    required String sessionId,
    double? cashReceived,
    String paymentMethod = 'cash',
  }) async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      final result = await _service.confirmSessionPending(
        sessionId: sessionId,
        cashReceived: cashReceived,
        paymentMethod: paymentMethod,
      );
      await _loadPendingPayments();
      return result;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return null;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Konfirmasi pembayaran pending (admin input cash — opsional).
  /// [paymentMethod] cash (default) | qris | transfer.
  Future<PaymentModel?> confirmPayment({
    required String paymentId,
    double? cashReceived,
    String paymentMethod = 'cash',
  }) async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      final payment = await _service.confirm(paymentId,
          cashReceived: cashReceived, paymentMethod: paymentMethod);
      _current = payment;
      notifyListeners();
      return payment;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return null;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
}
