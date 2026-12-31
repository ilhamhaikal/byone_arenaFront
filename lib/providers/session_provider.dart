import 'package:flutter/material.dart';
import '../models/console_model.dart';
import '../models/session_model.dart';
import '../services/session_service.dart';

class SessionProvider extends ChangeNotifier {
  final SessionService _service = SessionService();

  List<SessionModel> _activeSessions = [];
  List<SessionModel> _allSessions = [];
  bool _isLoading = false;
  String? _error;

  List<SessionModel> get activeSessions => _activeSessions;
  List<SessionModel> get allSessions => _allSessions;
  bool get isLoading => _isLoading;
  String? get error => _error;

  int get activeCount => _activeSessions.length;

  Future<void> loadActive() async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      _activeSessions = await _service.getActive();
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> loadAll() async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      _allSessions = await _service.getAll();
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Pastikan sesi juga masuk ke daftar lengkap agar Riwayat langsung
  /// menampilkan transaksi yang baru dimulai/diakhiri tanpa menunggu polling.
  void _upsertAll(SessionModel session) {
    final idx = _allSessions.indexWhere((s) => s.id == session.id);
    if (idx == -1) {
      _allSessions.insert(0, session);
    } else {
      _allSessions[idx] = session;
    }
  }

  Future<SessionModel?> start({
    required String consoleId,
    required int bookedDurationMinutes,
    required double cashReceived,
    String? customerId,
    String? notes,
    String? voucherCode,
    int useTimeBankMinutes = 0,
    int redeemPointUnits = 0,
    bool usePromoBonus = false,
    String paymentMethod = 'cash',
    bool payNow = true,
  }) async {
    try {
      final session = await _service.start(
        consoleId: consoleId,
        bookedDurationMinutes: bookedDurationMinutes,
        cashReceived: cashReceived,
        customerId: customerId,
        notes: notes,
        voucherCode: voucherCode,
        useTimeBankMinutes: useTimeBankMinutes,
        redeemPointUnits: redeemPointUnits,
        usePromoBonus: usePromoBonus,
        paymentMethod: paymentMethod,
        payNow: payNow,
      );
      _activeSessions.insert(0, session);
      _upsertAll(session);
      notifyListeners();
      return session;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  void _replaceActive(SessionModel session) {
    final idx = _activeSessions.indexWhere((s) => s.id == session.id);
    if (idx == -1) {
      _activeSessions.insert(0, session);
    } else {
      _activeSessions[idx] = session;
    }
    _upsertAll(session);
    notifyListeners();
  }

  Future<SessionModel?> startOpen({
    required String consoleId,
    String? customerId,
    String? notes,
  }) async {
    try {
      final session = await _service.startOpen(
        consoleId: consoleId,
        customerId: customerId,
        notes: notes,
      );
      _activeSessions.insert(0, session);
      _upsertAll(session);
      notifyListeners();
      return session;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  Future<SessionModel?> pause(String id) async {
    try {
      final session = await _service.pause(id);
      _replaceActive(session);
      return session;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  Future<SessionModel?> resume(String id) async {
    try {
      final session = await _service.resume(id);
      _replaceActive(session);
      return session;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  Future<SessionModel?> endOpen(
    String id, {
    required double cashReceived,
    required String paymentMethod,
  }) async {
    try {
      final session = await _service.endOpen(
        id,
        cashReceived: cashReceived,
        paymentMethod: paymentMethod,
      );
      _activeSessions.removeWhere((s) => s.id == id);
      _upsertAll(session);
      notifyListeners();
      return session;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  Future<SessionModel?> end(String id) async {
    try {
      final session = await _service.end(id);
      _activeSessions.removeWhere((s) => s.id == id);
      _upsertAll(session);
      notifyListeners();
      return session;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  Future<String?> resolveInterrupted(String id, String action) async {
    try {
      final message = await _service.resolveInterrupted(id, action);
      await loadAll();
      await loadActive();
      notifyListeners();
      return message;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  Future<SessionModel?> cancel(String id, {bool writeOff = true}) async {
    try {
      final session = await _service.cancel(id, writeOff: writeOff);
      _activeSessions.removeWhere((s) => s.id == id);
      _upsertAll(session);
      notifyListeners();
      return session;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  /// Simpan sisa waktu sesi non-member (24 jam). Sesi berakhir dan konsol
  /// dibebaskan; sisa menit dapat dipulihkan dari panel Sesi Terputus.
  Future<SessionModel?> saveTime(String id) async {
    try {
      final session = await _service.saveTime(id);
      _activeSessions.removeWhere((s) => s.id == id);
      _upsertAll(session);
      notifyListeners();
      return session;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  /// Kirim notifikasi sisa waktu sesi aktif ke TV client.
  Future<RemainingNotificationResult?> notifyRemaining(String id) async {
    _error = null;
    try {
      return await _service.notifyRemaining(id);
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  /// Ubah (kurangi) durasi sesi aktif yang belum dibayar.
  Future<ChangeDurationResult?> changeDuration(
      String id, int newDurationMinutes) async {
    _error = null;
    try {
      final result = await _service.changeDuration(id, newDurationMinutes);
      final idx = _activeSessions.indexWhere((s) => s.id == id);
      if (idx != -1) _activeSessions[idx] = result.session;
      final allIdx = _allSessions.indexWhere((s) => s.id == id);
      if (allIdx != -1) _allSessions[allIdx] = result.session;
      notifyListeners();
      return result;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  /// Tambah stik/controller pada sesi aktif. Biaya flat dibayar langsung.
  Future<AddStickResult?> addStick(
    String id, {
    int quantity = 1,
    required double cashReceived,
    String? notes,
  }) async {
    _error = null;
    try {
      final result = await _service.addStick(
        id,
        quantity: quantity,
        cashReceived: cashReceived,
        notes: notes,
      );
      final idx = _activeSessions.indexWhere((s) => s.id == id);
      if (idx != -1) _activeSessions[idx] = result.session;
      final allIdx = _allSessions.indexWhere((s) => s.id == id);
      if (allIdx != -1) _allSessions[allIdx] = result.session;
      notifyListeners();
      return result;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  /// Konsol tujuan pindah sesi aktif.
  Future<List<ConsoleModel>?> getMoveTargets(String id) async {
    _error = null;
    try {
      return await _service.getMoveTargets(id);
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  /// Pindahkan sesi aktif ke konsol lain.
  Future<MoveSessionResult?> moveSession(
      String id, String targetConsoleId) async {
    _error = null;
    try {
      final result = await _service.move(id, targetConsoleId);
      final idx = _activeSessions.indexWhere((s) => s.id == id);
      if (idx != -1) _activeSessions[idx] = result.session;
      final allIdx = _allSessions.indexWhere((s) => s.id == id);
      if (allIdx != -1) _allSessions[allIdx] = result.session;
      notifyListeners();
      return result;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  /// Mulai sesi rental dengan paket (begadang dll).
  Future<SessionModel?> startWithPackage({
    required String consoleId,
    required String packageId,
    required double cashReceived,
    String? customerId,
    String? notes,
    bool usePoints = false,
  }) async {
    try {
      final session = await _service.startWithPackage(
        consoleId: consoleId,
        packageId: packageId,
        cashReceived: cashReceived,
        customerId: customerId,
        notes: notes,
        usePoints: usePoints,
      );
      _activeSessions.insert(0, session);
      _upsertAll(session);
      notifyListeners();
      return session;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  /// Tambah durasi sewa untuk sesi aktif (extend).
  /// Membuat pembayaran pending yang perlu dikonfirmasi admin.
  Future<SessionModel?> extend({
    required String id,
    required int additionalMinutes,
    required bool payNow,
    double cashReceived = 0,
    String? notes,
    String? voucherCode,
    String paymentMethod = 'cash',
  }) async {
    try {
      final session = await _service.extend(
        id: id,
        additionalMinutes: additionalMinutes,
        payNow: payNow,
        cashReceived: cashReceived,
        notes: notes,
        voucherCode: voucherCode,
        paymentMethod: paymentMethod,
      );
      if (session != null) {
        // Update sesi di list aktif
        final idx = _activeSessions.indexWhere((s) => s.id == id);
        if (idx != -1) _activeSessions[idx] = session;
        _upsertAll(session);
        notifyListeners();
      }
      return session;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return null;
    }
  }
}
