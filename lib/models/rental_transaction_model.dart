/// Satu baris transaksi pembayaran rental untuk halaman Riwayat.
///
/// Berbeda dari [SessionModel], satu sesi dapat menghasilkan beberapa baris
/// transaksi (pembayaran awal, perpanjangan, pelunasan, dan koreksi). Dengan
/// begitu jumlah baris Riwayat sama dengan jumlah transaksi.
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
  final String notes;
  final String consoleName;
  final String consoleType;
  final String customerName;
  final String sessionStatus;
  final DateTime? startTime;
  final DateTime? endTime;
  final int bookedDurationMinutes;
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
    this.notes = '',
    this.consoleName = '',
    this.consoleType = '',
    this.customerName = 'Umum',
    this.sessionStatus = '',
    this.startTime,
    this.endTime,
    this.bookedDurationMinutes = 0,
    this.paymentSeq = 1,
    this.transactionNo = 0,
    this.isExtension = false,
  });

  factory RentalTransactionModel.fromJson(Map<String, dynamic> json) {
    return RentalTransactionModel(
      paymentId: json['paymentId']?.toString() ?? '',
      sessionId: json['sessionId']?.toString() ?? '',
      paidAt: json['paidAt'] != null
          ? DateTime.tryParse(json['paidAt'].toString())
          : null,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString())
          : null,
      sessionTotal: (json['sessionTotal'] as num?)?.toDouble() ?? 0,
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
      discountAmount: (json['discountAmount'] as num?)?.toDouble() ?? 0,
      autoDiscountAmount: (json['autoDiscountAmount'] as num?)?.toDouble() ?? 0,
      totalPayment: (json['totalPayment'] as num?)?.toDouble() ?? 0,
      paymentMethod: json['paymentMethod'] as String? ?? 'cash',
      paymentKind: json['paymentKind'] as String? ?? 'rental',
      notes: json['notes'] as String? ?? '',
      consoleName: json['consoleName'] as String? ?? '',
      consoleType: json['consoleType'] as String? ?? '',
      customerName: json['customerName'] as String? ?? 'Umum',
      sessionStatus: json['sessionStatus'] as String? ?? '',
      startTime: json['startTime'] != null
          ? DateTime.tryParse(json['startTime'].toString())
          : null,
      endTime: json['endTime'] != null
          ? DateTime.tryParse(json['endTime'].toString())
          : null,
      bookedDurationMinutes:
          (json['bookedDurationMinutes'] as num?)?.toInt() ?? 0,
      paymentSeq: (json['paymentSeq'] as num?)?.toInt() ?? 1,
      transactionNo: (json['transactionNo'] as num?)?.toInt() ?? 0,
      isExtension: json['isExtension'] as bool? ?? false,
    );
  }

  String get transactionLabel {
    if (paymentKind == 'stick') return 'Tambah stik';
    if (paymentKind == 'extension' || isExtension) return 'Perpanjangan';
    if (paymentSeq > 1) return 'Pembayaran ke-$paymentSeq';
    return 'Pembayaran awal';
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
