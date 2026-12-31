/// Satu baris tagihan rental untuk halaman Riwayat.
///
/// Satu sesi = satu baris. Pembayaran awal, perpanjangan, dan poin digabung;
/// status pembayaran (pending/paid) menjadi dasar label Pending/Berjalan/
/// Selesai.
class RentalTransactionModel {
  final String paymentId;
  final String sessionId;
  final DateTime? paidAt;
  final DateTime? createdAt;
  final double sessionTotal;
  final double amount;
  final double discountAmount;
  final double autoDiscountAmount;
  final double totalPayment;
  final String paymentMethod;
  final String paymentKind;
  final String paymentStatus;
  final double paidAmount;
  final double pendingAmount;
  final int paymentCount;
  final String notes;
  final String consoleName;
  final String consoleType;
  final String customerName;
  final String sessionStatus;
  final DateTime? startTime;
  final DateTime? endTime;
  final int bookedDurationMinutes;
  final bool isOpenEnded;
  final int paymentSeq;
  final int transactionNo;
  final bool isExtension;

  const RentalTransactionModel({
    required this.paymentId,
    required this.sessionId,
    this.paidAt,
    this.createdAt,
    this.sessionTotal = 0,
    this.amount = 0,
    this.discountAmount = 0,
    this.autoDiscountAmount = 0,
    this.totalPayment = 0,
    this.paymentMethod = 'cash',
    this.paymentKind = 'rental',
    this.paymentStatus = 'paid',
    this.paidAmount = 0,
    this.pendingAmount = 0,
    this.paymentCount = 1,
    this.notes = '',
    this.consoleName = '',
    this.consoleType = '',
    this.customerName = 'Umum',
    this.sessionStatus = '',
    this.startTime,
    this.endTime,
    this.bookedDurationMinutes = 0,
    this.isOpenEnded = false,
    this.paymentSeq = 1,
    this.transactionNo = 0,
    this.isExtension = false,
  });

  factory RentalTransactionModel.fromJson(Map<String, dynamic> json) {
    return RentalTransactionModel(
      paymentId: json['paymentId']?.toString() ?? '',
      sessionId: json['sessionId']?.toString() ?? '',
      paidAt: json['paidAt'] != null
          ? DateTime.tryParse(json['paidAt'].toString())?.toLocal()
          : null,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString())?.toLocal()
          : null,
      sessionTotal: (json['sessionTotal'] as num?)?.toDouble() ?? 0,
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
      discountAmount: (json['discountAmount'] as num?)?.toDouble() ?? 0,
      autoDiscountAmount: (json['autoDiscountAmount'] as num?)?.toDouble() ?? 0,
      totalPayment: (json['totalPayment'] as num?)?.toDouble() ?? 0,
      paymentMethod: json['paymentMethod'] as String? ?? 'cash',
      paymentKind: json['paymentKind'] as String? ?? 'rental',
      paymentStatus: json['paymentStatus'] as String? ?? 'paid',
      paidAmount: (json['paidAmount'] as num?)?.toDouble() ?? 0,
      pendingAmount: (json['pendingAmount'] as num?)?.toDouble() ?? 0,
      paymentCount: (json['paymentCount'] as num?)?.toInt() ?? 1,
      notes: json['notes'] as String? ?? '',
      consoleName: json['consoleName'] as String? ?? '',
      consoleType: json['consoleType'] as String? ?? '',
      customerName: json['customerName'] as String? ?? 'Umum',
      sessionStatus: json['sessionStatus'] as String? ?? '',
      startTime: json['startTime'] != null
          ? DateTime.tryParse(json['startTime'].toString())?.toLocal()
          : null,
      endTime: json['endTime'] != null
          ? DateTime.tryParse(json['endTime'].toString())?.toLocal()
          : null,
      bookedDurationMinutes:
          (json['bookedDurationMinutes'] as num?)?.toInt() ?? 0,
      isOpenEnded: json['isOpenEnded'] as bool? ?? false,
      paymentSeq: (json['paymentSeq'] as num?)?.toInt() ?? 1,
      transactionNo: (json['transactionNo'] as num?)?.toInt() ?? 0,
      isExtension: json['isExtension'] as bool? ?? false,
    );
  }

  String get transactionLabel {
    if (isOpenEnded && sessionStatus == 'active' && totalPayment <= 0) {
      return 'Sesi tanpa jam';
    }
    if (paymentStatus == 'pending') return 'Tagihan sesi';
    if (paymentCount > 1) return 'Tagihan sesi (gabungan)';
    if (isOpenEnded) return 'Sesi tanpa jam';
    return 'Pembayaran sesi';
  }

  bool get isPending => paymentStatus == 'pending';

  bool get isRunningOpenSession =>
      isOpenEnded && sessionStatus == 'active' && pendingAmount <= 0.005;

  /// Label status yang dilihat kasir di Riwayat.
  String get displayStatusLabel {
    if (isPending && !isRunningOpenSession) return 'Pending';
    switch (sessionStatus) {
      case 'active':
        return 'Berjalan';
      case 'completed':
        return 'Selesai';
      case 'cancelled':
        return 'Dibatalkan';
      case 'interrupted':
        return 'Disimpan';
      case 'recovered':
        return 'Dipulihkan';
      default:
        return sessionStatus;
    }
  }

  String get methodLabel {
    switch (paymentMethod.toLowerCase()) {
      case 'cash':
        return 'Tunai';
      case 'qris':
        return 'QRIS';
      case 'transfer':
        return 'Transfer';
      case 'points':
        return 'Poin';
      case 'mixed':
        return 'Campuran';
      default:
        return paymentMethod.toUpperCase();
    }
  }

  String get sessionStatusLabel {
    switch (sessionStatus) {
      case 'completed':
        return 'Selesai';
      case 'active':
        return 'Berjalan';
      case 'interrupted':
        return 'Disimpan';
      case 'recovered':
        return 'Dipulihkan';
      case 'cancelled':
        return 'Dibatalkan';
      default:
        return sessionStatus;
    }
  }
}
