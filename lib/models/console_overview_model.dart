import 'pricing_tier_model.dart';

/// Model untuk response GET /api/v1/consoles/overview
/// Berisi data konsol + sesi aktif (jika ada)

class ActiveSessionInfo {
  final String id;
  final DateTime startTime;
  final int bookedDurationMinutes; // menit yang dipesan (min: 60)
  final int paidDurationMinutes; // menit yang dibayar
  final int promoBonusMinutes; // menit bonus dari promo (gratis)
  final int promoApplyCount; // berapa kali bonus diterapkan
  final DateTime? endScheduledAt; // startTime + bookedDurationMinutes
  final int remainingMinutes; // -1 = open-ended
  final int
      remainingSeconds; // -1 = open-ended (presisi detik, untuk countdown client)
  final String? customerId;
  final String? customerName;
  final bool isMember;
  final bool isPackage;
  final bool isOpenEnded;
  final DateTime? pausedAt;
  final int pausedSeconds;
  final String? notes;
  final int extraStickCount; // stik tambahan yang sudah dibayar

  ActiveSessionInfo({
    required this.id,
    required this.startTime,
    required this.bookedDurationMinutes,
    this.paidDurationMinutes = 0,
    this.promoBonusMinutes = 0,
    this.promoApplyCount = 0,
    this.endScheduledAt,
    required this.remainingMinutes,
    this.remainingSeconds = -1,
    this.customerId,
    this.customerName,
    this.isMember = false,
    this.isPackage = false,
    this.isOpenEnded = false,
    this.pausedAt,
    this.pausedSeconds = 0,
    this.notes,
    this.extraStickCount = 0,
  });

  factory ActiveSessionInfo.fromJson(Map<String, dynamic> json) {
    return ActiveSessionInfo(
      id: json['id'] as String,
      startTime: DateTime.parse(json['startTime'] as String).toLocal(),
      bookedDurationMinutes: (json['bookedDurationMinutes'] as int?) ?? 60,
      paidDurationMinutes: (json['paidDurationMinutes'] as num?)?.toInt() ?? 0,
      promoBonusMinutes: (json['promoBonusMinutes'] as num?)?.toInt() ?? 0,
      promoApplyCount: (json['promoApplyCount'] as num?)?.toInt() ?? 0,
      endScheduledAt: json['endScheduledAt'] != null
          ? DateTime.parse(json['endScheduledAt'] as String).toLocal()
          : null,
      remainingMinutes: (json['remainingMinutes'] as int?) ?? -1,
      remainingSeconds: (json['remainingSeconds'] as int?) ?? -1,
      customerId: json['customerId'] as String?,
      customerName: json['customerName'] as String?,
      isMember: json['isMember'] as bool? ?? false,
      isPackage: json['isPackage'] as bool? ?? false,
      isOpenEnded: json['isOpenEnded'] as bool? ?? false,
      pausedAt: json['pausedAt'] != null
          ? DateTime.tryParse(json['pausedAt'].toString())?.toLocal()
          : null,
      pausedSeconds: (json['pausedSeconds'] as num?)?.toInt() ?? 0,
      notes: json['notes'] as String?,
      extraStickCount: (json['extraStickCount'] as num?)?.toInt() ?? 0,
    );
  }

  bool get isPaused => pausedAt != null;

  /// Durasi bermain sejak startTime, tidak termasuk waktu pause.
  /// Saat setup grace, startTime bisa sedikit di depan; jangan tampilkan
  /// durasi negatif.
  Duration get elapsed {
    var d = DateTime.now().difference(startTime);
    if (pausedSeconds > 0) d -= Duration(seconds: pausedSeconds);
    if (pausedAt != null) d -= DateTime.now().difference(pausedAt!);
    return d.isNegative ? Duration.zero : d;
  }

  /// Sisa waktu dari endScheduledAt. Null jika open-ended.
  Duration? get remaining {
    if (endScheduledAt == null) return null;
    final r = endScheduledAt!.difference(DateTime.now());
    return r.isNegative ? Duration.zero : r;
  }

  /// True jika sudah melewati waktu yang dipesan.
  /// Deteksi ganda: (1) jam device sudah melewati endScheduledAt, ATAU
  /// (2) clock-safe — backend melaporkan remainingSeconds == 0 (waktu habis),
  /// sehingga tetap akurat walau jam device TV tidak sinkron dengan server.
  bool get isOvertime {
    if (endScheduledAt != null && DateTime.now().isAfter(endScheduledAt!)) {
      return true;
    }
    return remainingSeconds == 0;
  }

  /// Progress 0.0–1.0 (bisa lebih jika overtime)
  double get progress {
    if (bookedDurationMinutes <= 0) return 0;
    return elapsed.inSeconds / (bookedDurationMinutes * 60);
  }
}

class ConsoleOverviewModel {
  final String id;
  final String name;
  final String consoleType; // PS3, PS4, PS5, AndroidTV
  final double pricePerHour;
  final String status; // available, in_use, maintenance
  final String? description;
  final String? ipAddress;
  final String screenStatus;
  final bool manualLive;
  final List<PricingTierEntry> pricingTiers; // tarif bertingkat
  final int includedSticks;
  final DateTime createdAt;
  final DateTime updatedAt;
  final ActiveSessionInfo? activeSession;

  ConsoleOverviewModel({
    required this.id,
    required this.name,
    required this.consoleType,
    required this.pricePerHour,
    required this.status,
    this.description,
    this.ipAddress,
    this.screenStatus = 'off',
    this.manualLive = false,
    this.pricingTiers = const [],
    this.includedSticks = 2,
    required this.createdAt,
    required this.updatedAt,
    this.activeSession,
  });

  factory ConsoleOverviewModel.fromJson(Map<String, dynamic> json) {
    return ConsoleOverviewModel(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      consoleType: (json['consoleType'] as String?) ?? 'PS4',
      pricePerHour: ((json['pricePerHour'] as num?) ?? 0).toDouble(),
      status: (json['status'] as String?) ?? 'available',
      description: json['description'] as String?,
      ipAddress: json['ipAddress'] as String?,
      screenStatus: (json['screenStatus'] as String?) ?? 'off',
      manualLive: json['manualLive'] as bool? ?? false,
      pricingTiers: (json['pricingTiers'] as List<dynamic>?)
              ?.map((e) => PricingTierEntry.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      includedSticks: (json['includedSticks'] as num?)?.toInt() ?? 2,
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'] as String).toLocal()
          : DateTime.now(),
      updatedAt: json['updatedAt'] != null
          ? DateTime.parse(json['updatedAt'] as String).toLocal()
          : DateTime.now(),
      activeSession: json['activeSession'] != null
          ? ActiveSessionInfo.fromJson(
              json['activeSession'] as Map<String, dynamic>)
          : null,
    );
  }

  bool get isAvailable => status == 'available';
  bool get isInUse => status == 'in_use';
  bool get isMaintenance => status == 'maintenance';
  bool get isAndroidTV => consoleType == 'AndroidTV';
}
