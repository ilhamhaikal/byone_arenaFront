class CorrectionListItem {
  final String id;
  final String consoleId;
  final String consoleName;
  final String customerName;
  final String status;
  final DateTime startTime;
  final DateTime? endTime;
  final DateTime? endScheduledAt;
  final int bookedDurationMinutes;
  final int durationMinutes;
  final double rentalAmount;
  final int extraStickCount;
  final double extraStickAmount;
  final double paidTotal;
  final int paymentCount;
  final bool canCorrect;
  final String cannotReason;

  const CorrectionListItem({
    required this.id,
    required this.consoleId,
    required this.consoleName,
    required this.customerName,
    required this.status,
    required this.startTime,
    required this.endTime,
    required this.endScheduledAt,
    required this.bookedDurationMinutes,
    required this.durationMinutes,
    required this.rentalAmount,
    required this.extraStickCount,
    required this.extraStickAmount,
    required this.paidTotal,
    required this.paymentCount,
    required this.canCorrect,
    required this.cannotReason,
  });

  factory CorrectionListItem.fromJson(Map<String, dynamic> j) {
    return CorrectionListItem(
      id: (j['id'] ?? '').toString(),
      consoleId: (j['consoleId'] ?? '').toString(),
      consoleName: (j['consoleName'] ?? '').toString(),
      customerName: (j['customerName'] ?? '').toString(),
      status: (j['status'] ?? '').toString(),
      startTime: _date(j['startTime']) ?? DateTime.now(),
      endTime: _date(j['endTime']),
      endScheduledAt: _date(j['endScheduledAt']),
      bookedDurationMinutes:
          (j['bookedDurationMinutes'] as num?)?.toInt() ?? 0,
      durationMinutes: (j['durationMinutes'] as num?)?.toInt() ?? 0,
      rentalAmount: (j['rentalAmount'] as num?)?.toDouble() ?? 0,
      extraStickCount: (j['extraStickCount'] as num?)?.toInt() ?? 0,
      extraStickAmount: (j['extraStickAmount'] as num?)?.toDouble() ?? 0,
      paidTotal: (j['paidTotal'] as num?)?.toDouble() ?? 0,
      paymentCount: (j['paymentCount'] as num?)?.toInt() ?? 0,
      canCorrect: j['canCorrect'] == true,
      cannotReason: (j['cannotReason'] ?? '').toString(),
    );
  }

  String get statusLabel {
    switch (status) {
      case 'active':
        return 'Aktif';
      case 'completed':
        return 'Selesai';
      case 'cancelled':
        return 'Dibatalkan';
      default:
        return status;
    }
  }
}

class CorrectionPayment {
  final String id;
  final double amount;
  final double totalPayment;
  final double cashReceived;
  final double changeAmount;
  final String paymentMethod;
  final String paymentStatus;
  final String paymentKind;
  final String notes;
  final DateTime? paidAt;
  final DateTime? createdAt;

  const CorrectionPayment({
    required this.id,
    required this.amount,
    required this.totalPayment,
    required this.cashReceived,
    required this.changeAmount,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.paymentKind,
    required this.notes,
    required this.paidAt,
    required this.createdAt,
  });

  factory CorrectionPayment.fromJson(Map<String, dynamic> j) {
    return CorrectionPayment(
      id: (j['id'] ?? '').toString(),
      amount: (j['amount'] as num?)?.toDouble() ?? 0,
      totalPayment: (j['totalPayment'] as num?)?.toDouble() ?? 0,
      cashReceived: (j['cashReceived'] as num?)?.toDouble() ?? 0,
      changeAmount: (j['changeAmount'] as num?)?.toDouble() ?? 0,
      paymentMethod: (j['paymentMethod'] ?? '').toString(),
      paymentStatus: (j['paymentStatus'] ?? '').toString(),
      paymentKind: (j['paymentKind'] ?? '').toString(),
      notes: (j['notes'] ?? '').toString(),
      paidAt: _date(j['paidAt']),
      createdAt: _date(j['createdAt']),
    );
  }
}

class CorrectionDetail {
  final CorrectionListItem item;
  final double pricePerHour;
  final int elapsedMinutes;
  final double stickPrice;
  final bool stickEnabled;
  final double paidRental;
  final double paidStick;
  final List<CorrectionPayment> payments;

  const CorrectionDetail({
    required this.item,
    required this.pricePerHour,
    required this.elapsedMinutes,
    required this.stickPrice,
    required this.stickEnabled,
    required this.paidRental,
    required this.paidStick,
    required this.payments,
  });

  factory CorrectionDetail.fromJson(Map<String, dynamic> j) {
    final rawPayments = (j['payments'] as List?) ?? const [];
    return CorrectionDetail(
      item: CorrectionListItem.fromJson(j),
      pricePerHour: (j['pricePerHour'] as num?)?.toDouble() ?? 0,
      elapsedMinutes: (j['elapsedMinutes'] as num?)?.toInt() ?? 0,
      stickPrice: (j['stickPrice'] as num?)?.toDouble() ?? 0,
      stickEnabled: j['stickEnabled'] == true,
      paidRental: (j['paidRental'] as num?)?.toDouble() ?? 0,
      paidStick: (j['paidStick'] as num?)?.toDouble() ?? 0,
      payments: rawPayments
          .map((e) => CorrectionPayment.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

DateTime? _date(dynamic value) {
  if (value == null) return null;
  return DateTime.tryParse(value.toString());
}
