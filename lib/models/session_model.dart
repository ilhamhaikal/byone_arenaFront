import 'console_model.dart';
import 'customer_model.dart';

class SessionModel {
  final String id;
  final String consoleId;
  final ConsoleModel? console;
  final String? customerId;
  final CustomerModel? customer;
  final String status; // active, completed, cancelled
  final DateTime startTime;
  final DateTime? endTime;
  final int? durationMinutes;
  final int? bookedDurationMinutes; // durasi yang dipesan di awal
  final DateTime? endScheduledAt; // waktu selesai yang direncanakan
  final double? totalPrice;

  /// Total pembayaran yang benar-benar lunas untuk sesi ini.
  final double paidAmount;
  final String? notes;
  // Bank Waktu & Poin Loyalitas
  final int paidDurationMinutes; // durasi yang benar-benar DIBAYAR (menit)
  final int timeBankMinutesUsed; // menit bonus dari saldo bank waktu
  final int bonusMinutesFromPoints; // menit bonus dari penukaran poin
  final int pointsRedeemed; // poin yang ditukar pada sesi ini
  final int pointsEarned; // poin yang didapat dari sesi ini
  // Bonus waktu gratis dari promo (mis. weekend 30 menit).
  final int promoBonusMinutes;
  final int promoApplyCount;
  final String? promoRuleId;
  final DateTime? promoAppliedAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final int
      timeBankEarnedMinutes; // menit yang disimpan ke bank waktu saat sesi berakhir
  // Sesi terputus / simpan waktu (non-member, 24 jam)
  final int remainingRecoveryMinutes;
  final DateTime? savedTimeExpiresAt;
  final String? interruptedReason;
  final bool isPackage;
  // Sesi tanpa jam: tarif berjalan sampai diakhiri; pause tidak dihitung.
  final bool isOpenEnded;
  final DateTime? pausedAt;
  final int pausedSeconds;
  // Stik tambahan yang sudah dibayar (flat sekali tambah).
  final int extraStickCount;
  final double extraStickAmount;

  SessionModel({
    required this.id,
    required this.consoleId,
    this.console,
    this.customerId,
    this.customer,
    required this.status,
    required this.startTime,
    this.endTime,
    this.durationMinutes,
    this.bookedDurationMinutes,
    this.endScheduledAt,
    this.totalPrice,
    this.paidAmount = 0,
    this.notes,
    this.paidDurationMinutes = 0,
    this.timeBankMinutesUsed = 0,
    this.bonusMinutesFromPoints = 0,
    this.pointsRedeemed = 0,
    this.pointsEarned = 0,
    this.promoBonusMinutes = 0,
    this.promoApplyCount = 0,
    this.promoRuleId,
    this.promoAppliedAt,
    this.createdAt,
    this.updatedAt,
    this.timeBankEarnedMinutes = 0,
    this.remainingRecoveryMinutes = 0,
    this.savedTimeExpiresAt,
    this.interruptedReason,
    this.isPackage = false,
    this.isOpenEnded = false,
    this.pausedAt,
    this.pausedSeconds = 0,
    this.extraStickCount = 0,
    this.extraStickAmount = 0,
  });

  factory SessionModel.fromJson(Map<String, dynamic> json) {
    return SessionModel(
      id: (json['id'] as String?) ?? '',
      consoleId: (json['consoleId'] as String?) ?? '',
      console: json['console'] != null
          ? ConsoleModel.fromJson(json['console'] as Map<String, dynamic>)
          : null,
      customerId: json['customerId'] as String?,
      customer: json['customer'] != null
          ? CustomerModel.fromJson(json['customer'] as Map<String, dynamic>)
          : null,
      status: (json['status'] as String?) ?? 'active',
      startTime: json['startTime'] != null
          ? DateTime.tryParse(json['startTime'].toString())?.toLocal() ??
              DateTime.now()
          : DateTime.now(),
      endTime: json['endTime'] != null
          ? DateTime.tryParse(json['endTime'].toString())?.toLocal()
          : null,
      durationMinutes: json['durationMinutes'] as int?,
      bookedDurationMinutes: json['bookedDurationMinutes'] as int?,
      endScheduledAt: json['endScheduledAt'] != null
          ? DateTime.tryParse(json['endScheduledAt'].toString())?.toLocal()
          : null,
      totalPrice: json['totalPrice'] != null
          ? (json['totalPrice'] as num).toDouble()
          : null,
      paidAmount: (json['paidAmount'] as num?)?.toDouble() ?? 0,
      notes: json['notes'] as String?,
      paidDurationMinutes: (json['paidDurationMinutes'] as int?) ?? 0,
      timeBankMinutesUsed: (json['timeBankMinutesUsed'] as int?) ?? 0,
      bonusMinutesFromPoints: (json['bonusMinutesFromPoints'] as int?) ?? 0,
      pointsRedeemed: (json['pointsRedeemed'] as int?) ?? 0,
      pointsEarned: (json['pointsEarned'] as int?) ?? 0,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString())?.toLocal() ??
              DateTime.now()
          : DateTime.now(),
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'].toString())?.toLocal() ??
              DateTime.now()
          : DateTime.now(),
      timeBankEarnedMinutes: (json['timeBankEarnedMinutes'] as int?) ?? 0,
      remainingRecoveryMinutes:
          (json['remainingMinutes'] as num?)?.toInt() ?? 0,
      savedTimeExpiresAt: json['savedTimeExpiresAt'] != null
          ? DateTime.tryParse(json['savedTimeExpiresAt'].toString())?.toLocal()
          : null,
      interruptedReason: json['interruptedReason'] as String?,
      isPackage: json['isPackage'] as bool? ?? false,
      isOpenEnded: json['isOpenEnded'] as bool? ?? false,
      pausedAt: json['pausedAt'] != null
          ? DateTime.tryParse(json['pausedAt'].toString())?.toLocal()
          : null,
      pausedSeconds: (json['pausedSeconds'] as num?)?.toInt() ?? 0,
      extraStickCount: (json['extraStickCount'] as num?)?.toInt() ?? 0,
      extraStickAmount: (json['extraStickAmount'] as num?)?.toDouble() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'consoleId': consoleId,
        'status': status,
        'startTime': startTime.toIso8601String(),
        'endTime': endTime?.toIso8601String(),
        'durationMinutes': durationMinutes,
        'totalPrice': totalPrice,
        'notes': notes,
      };

  bool get isActive => status == 'active';
  bool get isCompleted => status == 'completed';
  bool get isCancelled => status == 'cancelled';
  bool get isInterrupted => status == 'interrupted';
  bool get hasSavedTime =>
      remainingRecoveryMinutes > 0 && savedTimeExpiresAt != null;
  bool get isPaused => pausedAt != null;
  Duration get elapsed {
    var d = DateTime.now().difference(startTime);
    if (pausedSeconds > 0) d -= Duration(seconds: pausedSeconds);
    if (pausedAt != null) d -= DateTime.now().difference(pausedAt!);
    return d.isNegative ? Duration.zero : d;
  }

  // Convenience getters untuk UI
  String get consoleType => console?.consoleType ?? '';
  String get consoleName => console?.name ?? '';
  double get pricePerHour => console?.pricePerHour ?? 0;
  String? get customerName => customer?.name;
}
