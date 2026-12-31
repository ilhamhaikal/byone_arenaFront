import '../config/api_config.dart';
import '../models/console_model.dart';
import '../models/session_model.dart';
import 'api_service.dart';

/// Hasil endpoint kirim notifikasi sisa waktu sesi ke TV.
class RemainingNotificationResult {
  final String message;
  final int remainingMinutes;
  final int remainingSeconds;

  const RemainingNotificationResult({
    required this.message,
    required this.remainingMinutes,
    required this.remainingSeconds,
  });

  factory RemainingNotificationResult.fromJson(Map<String, dynamic> json) {
    return RemainingNotificationResult(
      message: json['message'] as String? ?? '',
      remainingMinutes: (json['remainingMinutes'] as num?)?.toInt() ?? 0,
      remainingSeconds: (json['remainingSeconds'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Hasil endpoint ubah durasi sesi (pengurangan booking + penyesuaian tagihan).
class ChangeDurationResult {
  final SessionModel session;
  final int oldDurationMinutes;
  final int newDurationMinutes;
  final double oldTotalPrice;
  final double totalPrice;
  final double pendingAmount;
  final String message;

  const ChangeDurationResult({
    required this.session,
    required this.oldDurationMinutes,
    required this.newDurationMinutes,
    required this.oldTotalPrice,
    required this.totalPrice,
    required this.pendingAmount,
    required this.message,
  });

  factory ChangeDurationResult.fromJson(Map<String, dynamic> json) {
    return ChangeDurationResult(
      session: SessionModel.fromJson(json['session'] as Map<String, dynamic>),
      oldDurationMinutes: (json['oldDurationMinutes'] as num?)?.toInt() ?? 0,
      newDurationMinutes: (json['newDurationMinutes'] as num?)?.toInt() ?? 0,
      oldTotalPrice: (json['oldTotalPrice'] as num?)?.toDouble() ?? 0,
      totalPrice: (json['totalPrice'] as num?)?.toDouble() ?? 0,
      pendingAmount: (json['pendingAmount'] as num?)?.toDouble() ?? 0,
      message: json['message'] as String? ?? '',
    );
  }
}

class AddStickResult {
  final SessionModel session;
  final int includedSticks;
  final int extraStickCount;
  final int totalStickCount;
  final double extraStickAmount;
  final double paymentAmount;
  final double cashReceived;
  final double changeAmount;
  final String message;

  const AddStickResult({
    required this.session,
    required this.includedSticks,
    required this.extraStickCount,
    required this.totalStickCount,
    required this.extraStickAmount,
    required this.paymentAmount,
    required this.cashReceived,
    required this.changeAmount,
    required this.message,
  });

  factory AddStickResult.fromJson(Map<String, dynamic> json) {
    final payment = (json['payment'] as Map<String, dynamic>?) ?? const {};
    return AddStickResult(
      session: SessionModel.fromJson(json['session'] as Map<String, dynamic>),
      includedSticks: (json['includedSticks'] as num?)?.toInt() ?? 2,
      extraStickCount: (json['extraStickCount'] as num?)?.toInt() ?? 0,
      totalStickCount: (json['totalStickCount'] as num?)?.toInt() ?? 0,
      extraStickAmount: (json['extraStickAmount'] as num?)?.toDouble() ?? 0,
      paymentAmount: (payment['amount'] as num?)?.toDouble() ?? 0,
      cashReceived: (payment['cashReceived'] as num?)?.toDouble() ?? 0,
      changeAmount: (payment['changeAmount'] as num?)?.toDouble() ?? 0,
      message: json['message'] as String? ?? '',
    );
  }
}

class MoveSessionResult {
  final SessionModel session;
  final String sourceConsoleId;
  final String targetConsoleId;
  final String message;

  const MoveSessionResult({
    required this.session,
    required this.sourceConsoleId,
    required this.targetConsoleId,
    required this.message,
  });

  factory MoveSessionResult.fromJson(Map<String, dynamic> json) {
    return MoveSessionResult(
      session: SessionModel.fromJson(json['session'] as Map<String, dynamic>),
      sourceConsoleId: json['sourceConsoleId'] as String? ?? '',
      targetConsoleId: json['targetConsoleId'] as String? ?? '',
      message: json['message'] as String? ?? '',
    );
  }
}

class SessionService {
  final ApiService _api = ApiService();

  Future<List<SessionModel>> getAll() async {
    final response = await _api.get(ApiConfig.sessions);
    final list = response['data'] as List<dynamic>;
    return list
        .map((e) => SessionModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<SessionModel>> getActive() async {
    final response = await _api.get(ApiConfig.activeSessions);
    final list = response['data'] as List<dynamic>;
    return list
        .map((e) => SessionModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<SessionModel> getById(String id) async {
    final response = await _api.get('${ApiConfig.sessions}/$id');
    return SessionModel.fromJson(response['data'] as Map<String, dynamic>);
  }

  Future<SessionModel> start({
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
    final response = await _api.post(ApiConfig.startSession, {
      'consoleId': consoleId,
      'bookedDurationMinutes': bookedDurationMinutes,
      'cashReceived': payNow ? cashReceived : 0,
      'payNow': payNow,
      if (customerId != null) 'customerId': customerId,
      if (notes != null && notes.isNotEmpty) 'notes': notes,
      if (voucherCode != null && voucherCode.isNotEmpty)
        'voucherCode': voucherCode,
      if (useTimeBankMinutes > 0) 'useTimeBankMinutes': useTimeBankMinutes,
      if (redeemPointUnits > 0) 'redeemPointUnits': redeemPointUnits,
      if (usePromoBonus) 'usePromoBonus': true,
      if (paymentMethod.isNotEmpty) 'paymentMethod': paymentMethod,
    });
    // StartSessionResponse returns { session, payment }
    final data = response['data'] as Map<String, dynamic>;
    return SessionModel.fromJson(data['session'] as Map<String, dynamic>);
  }

  /// Mulai sesi tanpa jam (bebas main). Tidak ada pembayaran di awal.
  Future<SessionModel> startOpen({
    required String consoleId,
    String? customerId,
    String? notes,
  }) async {
    final response = await _api.post(ApiConfig.startSessionOpen, {
      'consoleId': consoleId,
      if (customerId != null) 'customerId': customerId,
      if (notes != null && notes.isNotEmpty) 'notes': notes,
    });
    final data = response['data'] as Map<String, dynamic>;
    return SessionModel.fromJson(data['session'] as Map<String, dynamic>);
  }

  Future<SessionModel> pause(String id) async {
    final response = await _api.post('${ApiConfig.sessions}/$id/pause', {});
    return SessionModel.fromJson(response['data'] as Map<String, dynamic>);
  }

  Future<SessionModel> resume(String id) async {
    final response = await _api.post('${ApiConfig.sessions}/$id/resume', {});
    return SessionModel.fromJson(response['data'] as Map<String, dynamic>);
  }

  /// Akhiri sesi tanpa jam dan catat pembayaran lunas sekaligus.
  Future<SessionModel> endOpen(
    String id, {
    required double cashReceived,
    required String paymentMethod,
  }) async {
    final response =
        await _api.post('${ApiConfig.endSessionOpen}/$id/end-open', {
      'cashReceived': cashReceived,
      'paymentMethod': paymentMethod,
    });
    final data = response['data'] as Map<String, dynamic>;
    return SessionModel.fromJson(data['session'] as Map<String, dynamic>);
  }

  Future<SessionModel> end(String id) async {
    final response = await _api.patch('${ApiConfig.sessions}/$id/end', {});
    return SessionModel.fromJson(response['data'] as Map<String, dynamic>);
  }

  Future<SessionModel> cancel(String id, {bool writeOff = true}) async {
    // Endpoint cancel tidak selalu mengembalikan objek sesi; ambil ulang
    // setelah pembatalan agar status/total_price terbaru terbaca.
    await _api.patch(
      '${ApiConfig.sessions}/$id/cancel',
      {'writeOff': writeOff},
    );
    return getById(id);
  }

  /// Simpan sisa waktu sesi non-member (24 jam). Sesi diakhiri dan konsol
  /// dibebaskan; sisa waktu bisa dipulihkan dari panel "Sesi Terputus".
  Future<SessionModel> saveTime(String id) async {
    final response = await _api.post('${ApiConfig.sessions}/$id/save-time', {});
    return SessionModel.fromJson(response['data'] as Map<String, dynamic>);
  }

  /// Kirim notifikasi "Sisa Waktu" ke TV client yang terhubung dengan sesi.
  Future<RemainingNotificationResult> notifyRemaining(String id) async {
    final response = await _api.post(
      '${ApiConfig.sessions}/$id/notify-remaining',
      {},
    );
    return RemainingNotificationResult.fromJson(
      response['data'] as Map<String, dynamic>,
    );
  }

  /// Ubah (kurangi) durasi sesi aktif yang belum dibayar + sesuaikan tagihan.
  Future<ChangeDurationResult> changeDuration(
    String id,
    int newDurationMinutes,
  ) async {
    final response = await _api.post(
      '${ApiConfig.sessions}/$id/change-duration',
      {'durationMinutes': newDurationMinutes},
    );
    return ChangeDurationResult.fromJson(
      response['data'] as Map<String, dynamic>,
    );
  }

  /// Tambah stik/controller pada sesi aktif. Biaya flat dibayar langsung.
  Future<AddStickResult> addStick(
    String id, {
    int quantity = 1,
    required double cashReceived,
    String? notes,
  }) async {
    final response = await _api.post(
      '${ApiConfig.sessions}/$id/sticks',
      {
        'quantity': quantity,
        'cashReceived': cashReceived,
        if (notes != null && notes.isNotEmpty) 'notes': notes,
      },
    );
    return AddStickResult.fromJson(
      response['data'] as Map<String, dynamic>,
    );
  }

  /// Konsol kosong yang boleh menjadi tujuan pindah sesi aktif.
  Future<List<ConsoleModel>> getMoveTargets(String id) async {
    final response = await _api.get('${ApiConfig.sessions}/$id/move-targets');
    final data = response['data'];
    if (data is! List) return const [];
    return data
        .map((e) => ConsoleModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Pindahkan sesi aktif ke konsol lain tanpa mengubah waktu/pembayaran.
  Future<MoveSessionResult> move(String id, String targetConsoleId) async {
    final response = await _api.post(
      '${ApiConfig.sessions}/$id/move',
      {'targetConsoleId': targetConsoleId},
    );
    return MoveSessionResult.fromJson(
      response['data'] as Map<String, dynamic>,
    );
  }

  /// Konsol kosong yang boleh menjadi tujuan pemulihan sesi tersimpan.
  /// Sesi non-paket hanya mendapat konsol dengan harga/tier sama.
  Future<List<ConsoleModel>> getRecoveryTargets(String id) async {
    final response =
        await _api.get('${ApiConfig.sessions}/$id/recover-targets');
    final data = response['data'];
    // API mengembalikan null bila tidak ada unit tujuan yang memenuhi syarat.
    // Jangan di-cast langsung: null bukan List dan akan melempar TypeError.
    if (data is! List) return const [];
    return data
        .map((e) => ConsoleModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Pulihkan sesi yang terputus (listrik mati / TV offline) memakai voucher
  /// GRATIS. Backend membuat sesi baru dengan sisa waktu dari sesi asal.
  /// [targetConsoleId] opsional: pulihkan di unit lain yang harganya sama.
  /// Selesaikan atau batalkan sesi yang waktunya disimpan.
  /// action: 'complete' atau 'cancel'. Mengembalikan pesan server.
  Future<String> resolveInterrupted(String id, String action) async {
    final response = await _api.post(
      '${ApiConfig.sessions}/$id/resolve-interrupted',
      {'action': action},
    );
    final data = response['data'];
    if (data is Map<String, dynamic>) {
      return data['message']?.toString() ??
          response['message']?.toString() ??
          '';
    }
    return response['message']?.toString() ?? '';
  }

  Future<SessionModel> recover(String id, {String? targetConsoleId}) async {
    final response = await _api.post(
      '${ApiConfig.sessions}/$id/recover',
      {
        if (targetConsoleId != null && targetConsoleId.isNotEmpty)
          'targetConsoleId': targetConsoleId,
      },
    );
    final data = response['data'];
    if (data is Map<String, dynamic>) {
      final session = data['session'];
      if (session is Map<String, dynamic>) {
        return SessionModel.fromJson(session);
      }
      return SessionModel.fromJson(data);
    }
    return getById(id);
  }

  /// Mulai sesi rental dengan paket (harga flat paket + konsumsi bundling).
  Future<SessionModel> startWithPackage({
    required String consoleId,
    required String packageId,
    required double cashReceived,
    String? customerId,
    String? notes,
    bool usePoints = false,
  }) async {
    final response = await _api.post(ApiConfig.startSessionPackage, {
      'consoleId': consoleId,
      'packageId': packageId,
      'cashReceived': cashReceived,
      'usePoints': usePoints,
      if (customerId != null) 'customerId': customerId,
      if (notes != null && notes.isNotEmpty) 'notes': notes,
    });
    final data = response['data'] as Map<String, dynamic>;
    return SessionModel.fromJson(data['session'] as Map<String, dynamic>);
  }

  /// Tambah durasi sewa untuk sesi yang sedang aktif.
  /// Membuat pembayaran baru dengan status pending.
  /// Response bisa mengembalikan SessionModel atau string message.
  Future<SessionModel?> extend({
    required String id,
    required int additionalMinutes,
    required bool payNow,
    double cashReceived = 0,
    String? notes,
    String? voucherCode,
    String paymentMethod = 'cash',
  }) async {
    final body = <String, dynamic>{
      'additionalMinutes': additionalMinutes,
      'payNow': payNow,
    };
    if (payNow) {
      body['cashReceived'] = cashReceived;
    }
    if (notes != null && notes.isNotEmpty) body['notes'] = notes;
    if (voucherCode != null && voucherCode.isNotEmpty) {
      body['voucherCode'] = voucherCode;
    }
    final response = await _api.post('${ApiConfig.sessions}/$id/extend', body);
    final data = response['data'];
    if (data is Map<String, dynamic>) {
      return SessionModel.fromJson(data);
    }
    return getById(id);
  }
}
