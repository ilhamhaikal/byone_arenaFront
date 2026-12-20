class CashDepositModel {
  final String id;
  final String depositCode;
  final String depositType;
  final String level;
  final String fromUserId;
  final String fromName;
  final String toUserId;
  final String toName;
  final DateTime? obligationDate;
  final DateTime periodStart;
  final DateTime periodEnd;
  final double systemAmount;
  final String status;
  final String notes;
  final DateTime? confirmedAt;
  final DateTime createdAt;

  const CashDepositModel({
    required this.id,
    required this.depositCode,
    required this.depositType,
    required this.level,
    required this.fromUserId,
    required this.fromName,
    required this.toUserId,
    required this.toName,
    this.obligationDate,
    required this.periodStart,
    required this.periodEnd,
    required this.systemAmount,
    required this.status,
    required this.notes,
    this.confirmedAt,
    required this.createdAt,
  });

  factory CashDepositModel.fromJson(Map<String, dynamic> j) {
    return CashDepositModel(
      id: j['id']?.toString() ?? '',
      depositCode: j['depositCode']?.toString() ?? '',
      depositType: j['depositType']?.toString() ?? '',
      level: j['level']?.toString() ?? '',
      fromUserId: j['fromUserId']?.toString() ?? '',
      fromName: j['fromName']?.toString() ?? '',
      toUserId: j['toUserId']?.toString() ?? '',
      toName: j['toName']?.toString() ?? '',
      obligationDate: DateTime.tryParse(j['obligationDate']?.toString() ?? ''),
      periodStart: DateTime.tryParse(j['periodStart']?.toString() ?? '') ??
          DateTime.now(),
      periodEnd:
          DateTime.tryParse(j['periodEnd']?.toString() ?? '') ?? DateTime.now(),
      systemAmount: (j['systemAmount'] as num?)?.toDouble() ?? 0,
      status: j['status']?.toString() ?? 'pending',
      notes: j['notes']?.toString() ?? '',
      confirmedAt: DateTime.tryParse(j['confirmedAt']?.toString() ?? ''),
      createdAt:
          DateTime.tryParse(j['createdAt']?.toString() ?? '') ?? DateTime.now(),
    );
  }

  bool get isPending => status == 'pending';
  bool get isConfirmed => status == 'confirmed';
  String get typeLabel => depositType == 'food' ? 'Makanan/Minuman' : 'Rental';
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

class MissingCashierModel {
  final String userId;
  final String name;
  final String date;
  final double amount;

  const MissingCashierModel({
    required this.userId,
    required this.name,
    required this.date,
    required this.amount,
  });

  factory MissingCashierModel.fromJson(Map<String, dynamic> j) {
    return MissingCashierModel(
      userId: j['userId']?.toString() ?? '',
      name: j['name']?.toString() ?? '',
      date: j['date']?.toString() ?? '',
      amount: (j['amount'] as num?)?.toDouble() ?? 0,
    );
  }
}

class DepositSummaryModel {
  final String type;
  final String start;
  final String end;
  final double cashRevenue;
  final double outstanding;

  /// Seluruh tunai yang belum disetor, termasuk carry over periode lama.
  final double outstandingAll;
  final double carryOver;
  final double pendingAmount;
  final double confirmedAmount;
  final bool canCreate;
  final String message;
  final List<MissingCashierModel> missing;
  final String targetUserId;
  final String targetName;
  final String targetRole;

  /// Akhir periode setoran admin terakhir yang sudah dikonfirmasi.
  final DateTime? lastConfirmedEnd;

  const DepositSummaryModel({
    required this.type,
    required this.start,
    required this.end,
    required this.cashRevenue,
    required this.outstanding,
    this.outstandingAll = 0,
    this.carryOver = 0,
    required this.pendingAmount,
    required this.confirmedAmount,
    required this.canCreate,
    required this.message,
    required this.missing,
    this.targetUserId = '',
    this.targetName = '',
    this.targetRole = '',
    this.lastConfirmedEnd,
  });

  factory DepositSummaryModel.fromJson(Map<String, dynamic> j) {
    return DepositSummaryModel(
      type: j['type']?.toString() ?? '',
      start: j['start']?.toString() ?? '',
      end: j['end']?.toString() ?? '',
      cashRevenue: (j['cashRevenue'] as num?)?.toDouble() ?? 0,
      outstanding: (j['outstanding'] as num?)?.toDouble() ?? 0,
      outstandingAll: (j['outstandingAll'] as num?)?.toDouble() ?? 0,
      carryOver: (j['carryOver'] as num?)?.toDouble() ?? 0,
      pendingAmount: (j['pendingAmount'] as num?)?.toDouble() ?? 0,
      confirmedAmount: (j['confirmedAmount'] as num?)?.toDouble() ?? 0,
      canCreate: j['canCreate'] == true,
      message: j['message']?.toString() ?? '',
      missing: (j['missing'] as List?)
              ?.whereType<Map>()
              .map((e) =>
                  MissingCashierModel.fromJson(Map<String, dynamic>.from(e)))
              .toList() ??
          const [],
      targetUserId: j['targetUserId']?.toString() ?? '',
      targetName: j['targetName']?.toString() ?? '',
      targetRole: j['targetRole']?.toString() ?? '',
      lastConfirmedEnd:
          DateTime.tryParse(j['lastConfirmedEnd']?.toString() ?? ''),
    );
  }
}
