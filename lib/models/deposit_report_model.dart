class DepositReportTypeSummary {
  final double cashRevenue;
  final double cashierDeposits;
  final double adminDeposits;
  final double pendingDeposits;
  final double outstanding;
  final double adminOutstanding;
  final int cashierConfirmed;
  final int adminConfirmed;
  final int pendingCount;

  const DepositReportTypeSummary({
    this.cashRevenue = 0,
    this.cashierDeposits = 0,
    this.adminDeposits = 0,
    this.pendingDeposits = 0,
    this.outstanding = 0,
    this.adminOutstanding = 0,
    this.cashierConfirmed = 0,
    this.adminConfirmed = 0,
    this.pendingCount = 0,
  });

  factory DepositReportTypeSummary.fromJson(Map<String, dynamic> j) =>
      DepositReportTypeSummary(
        cashRevenue: (j['cashRevenue'] as num?)?.toDouble() ?? 0,
        cashierDeposits: (j['cashierDeposits'] as num?)?.toDouble() ?? 0,
        adminDeposits: (j['adminDeposits'] as num?)?.toDouble() ?? 0,
        pendingDeposits: (j['pendingDeposits'] as num?)?.toDouble() ?? 0,
        outstanding: (j['outstanding'] as num?)?.toDouble() ?? 0,
        adminOutstanding: (j['adminOutstanding'] as num?)?.toDouble() ?? 0,
        cashierConfirmed: (j['cashierConfirmed'] as num?)?.toInt() ?? 0,
        adminConfirmed: (j['adminConfirmed'] as num?)?.toInt() ?? 0,
        pendingCount: (j['pendingCount'] as num?)?.toInt() ?? 0,
      );
}

class DepositReportRow {
  final String id;
  final String code;
  final String type;
  final String level;
  final String fromName;
  final String toName;
  final DateTime periodStart;
  final DateTime periodEnd;
  final DateTime? obligationDate;
  final double amount;
  final String status;
  final String notes;
  final String confirmedByName;
  final DateTime? confirmedAt;
  final DateTime createdAt;
  final int sourceCount;
  final double ownCash;
  final double cashierCash;

  const DepositReportRow({
    required this.id,
    required this.code,
    required this.type,
    required this.level,
    required this.fromName,
    required this.toName,
    required this.periodStart,
    required this.periodEnd,
    this.obligationDate,
    required this.amount,
    required this.status,
    required this.notes,
    required this.confirmedByName,
    this.confirmedAt,
    required this.createdAt,
    required this.sourceCount,
    required this.ownCash,
    required this.cashierCash,
  });

  factory DepositReportRow.fromJson(Map<String, dynamic> j) => DepositReportRow(
        id: j['id']?.toString() ?? '',
        code: j['code']?.toString() ?? '',
        type: j['type']?.toString() ?? '',
        level: j['level']?.toString() ?? '',
        fromName: j['fromName']?.toString() ?? '',
        toName: j['toName']?.toString() ?? '',
        periodStart: DateTime.tryParse(j['periodStart']?.toString() ?? '') ??
            DateTime.now(),
        periodEnd: DateTime.tryParse(j['periodEnd']?.toString() ?? '') ??
            DateTime.now(),
        obligationDate:
            DateTime.tryParse(j['obligationDate']?.toString() ?? ''),
        amount: (j['amount'] as num?)?.toDouble() ?? 0,
        status: j['status']?.toString() ?? '',
        notes: j['notes']?.toString() ?? '',
        confirmedByName: j['confirmedByName']?.toString() ?? '',
        confirmedAt: DateTime.tryParse(j['confirmedAt']?.toString() ?? ''),
        createdAt: DateTime.tryParse(j['createdAt']?.toString() ?? '') ??
            DateTime.now(),
        sourceCount: (j['sourceCount'] as num?)?.toInt() ?? 0,
        ownCash: (j['ownCash'] as num?)?.toDouble() ?? 0,
        cashierCash: (j['cashierCash'] as num?)?.toDouble() ?? 0,
      );

  String get typeLabel => type == 'food' ? 'Makanan' : 'Rental';
  String get levelLabel =>
      level == 'admin_superadmin' ? 'Admin → Superadmin' : 'Kasir → Admin';
  String get statusLabel {
    switch (status) {
      case 'confirmed':
        return 'Dikonfirmasi';
      case 'rejected':
        return 'Ditolak';
      default:
        return 'Menunggu';
    }
  }
}

class DepositHandoverItem {
  final String id;
  final String paymentId;
  final double amount;
  final String status;
  final String notes;
  final String fromName;
  final String toName;
  final DateTime createdAt;
  final DateTime? collectedAt;

  const DepositHandoverItem({
    required this.id,
    required this.paymentId,
    required this.amount,
    required this.status,
    required this.notes,
    required this.fromName,
    required this.toName,
    required this.createdAt,
    this.collectedAt,
  });

  factory DepositHandoverItem.fromJson(Map<String, dynamic> j) =>
      DepositHandoverItem(
        id: j['id']?.toString() ?? '',
        paymentId: j['paymentId']?.toString() ?? '',
        amount: (j['amount'] as num?)?.toDouble() ?? 0,
        status: j['status']?.toString() ?? '',
        notes: j['notes']?.toString() ?? '',
        fromName: j['fromName']?.toString() ?? '',
        toName: j['toName']?.toString() ?? '',
        createdAt: DateTime.tryParse(j['createdAt']?.toString() ?? '') ??
            DateTime.now(),
        collectedAt: DateTime.tryParse(j['collectedAt']?.toString() ?? ''),
      );

  String get statusLabel {
    switch (status) {
      case 'collected':
        return 'Sudah ditagih';
      case 'cancelled':
        return 'Dibatalkan';
      default:
        return 'Diserahterimakan';
    }
  }
}

class DepositReportModel {
  final String startDate;
  final String endDate;
  final int totalDays;
  final DepositReportTypeSummary rental;
  final DepositReportTypeSummary food;
  final List<DepositReportRow> deposits;
  final List<DepositHandoverItem> handovers;

  const DepositReportModel({
    required this.startDate,
    required this.endDate,
    required this.totalDays,
    required this.rental,
    required this.food,
    required this.deposits,
    required this.handovers,
  });

  factory DepositReportModel.fromJson(Map<String, dynamic> j) {
    final period = (j['period'] as Map?) ?? const {};
    final summary = (j['summary'] as Map?) ?? const {};
    return DepositReportModel(
      startDate: period['startDate']?.toString() ?? '',
      endDate: period['endDate']?.toString() ?? '',
      totalDays: (period['totalDays'] as num?)?.toInt() ?? 0,
      rental: DepositReportTypeSummary.fromJson(
          Map<String, dynamic>.from((summary['rental'] as Map?) ?? const {})),
      food: DepositReportTypeSummary.fromJson(
          Map<String, dynamic>.from((summary['food'] as Map?) ?? const {})),
      deposits: (j['deposits'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => DepositReportRow.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      handovers: (j['handovers'] as List? ?? const [])
          .whereType<Map>()
          .map(
              (e) => DepositHandoverItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}
