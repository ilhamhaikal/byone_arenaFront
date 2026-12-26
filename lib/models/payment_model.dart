import 'session_model.dart';
import 'voucher_model.dart';

class PaymentModel {
  final String id;
  final String sessionId;
  final SessionModel? session;
  final String? voucherId;
  final VoucherModel? voucher;
  final double amount;

  /// Jumlah final yang dibayar (setelah diskon). Backend mengirim totalPayment.
  final double totalPayment;
  final double cashReceived;
  final double changeAmount;
  final double discountAmount; // diskon voucher / manual
  final double autoDiscountAmount; // diskon otomatis (happy hour, member, dll)
  final String paymentMethod; // cash
  final String paymentStatus; // pending, paid, refunded
  final String paymentKind; // rental, extension, stick
  final String? notes;
  final DateTime? paidAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  PaymentModel({
    required this.id,
    required this.sessionId,
    this.session,
    this.voucherId,
    this.voucher,
    required this.amount,
    this.totalPayment = 0,
    required this.cashReceived,
    required this.changeAmount,
    this.discountAmount = 0,
    this.autoDiscountAmount = 0,
    required this.paymentMethod,
    required this.paymentStatus,
    this.paymentKind = 'rental',
    this.notes,
    this.paidAt,
    required this.createdAt,
    required this.updatedAt,
  });

  factory PaymentModel.fromJson(Map<String, dynamic> json) {
    // Relasi session/voucher bisa saja berbentuk data lama/tidak lengkap.
    // Jangan sampai satu relasi yang gagal di-parse membuat SELURUH daftar
    // pembayaran pending gagal dimuat (banner dashboard hanya menampilkan
    // angka lama). Pembayaran tetap ditampilkan meski detail sesi null.
    SessionModel? session;
    final rawSession = json['session'];
    if (rawSession is Map<String, dynamic>) {
      try {
        session = SessionModel.fromJson(rawSession);
      } catch (_) {
        session = null;
      }
    }
    VoucherModel? voucher;
    final rawVoucher = json['voucher'];
    if (rawVoucher is Map<String, dynamic>) {
      try {
        voucher = VoucherModel.fromJson(rawVoucher);
      } catch (_) {
        voucher = null;
      }
    }
    return PaymentModel(
      id: (json['id'] as String?) ?? '',
      sessionId: (json['sessionId'] as String?) ?? '',
      session: session,
      voucherId: json['voucherId'] as String?,
      voucher: voucher,
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
      totalPayment: (json['totalPayment'] as num?)?.toDouble() ??
          (json['amount'] as num?)?.toDouble() ??
          0,
      cashReceived: (json['cashReceived'] as num?)?.toDouble() ?? 0,
      changeAmount: (json['changeAmount'] as num?)?.toDouble() ?? 0,
      discountAmount: (json['discountAmount'] as num?)?.toDouble() ?? 0,
      autoDiscountAmount: (json['autoDiscountAmount'] as num?)?.toDouble() ?? 0,
      paymentMethod: (json['paymentMethod'] as String?) ?? 'cash',
      paymentStatus: (json['paymentStatus'] as String?) ?? 'pending',
      paymentKind: (json['paymentKind'] as String?) ?? 'rental',
      notes: json['notes'] as String?,
      paidAt: json['paidAt'] != null
          ? DateTime.tryParse(json['paidAt'].toString())
          : null,
      createdAt: json['createdAt'] != null
          ? (DateTime.tryParse(json['createdAt'].toString()) ?? DateTime.now())
          : DateTime.now(),
      updatedAt: json['updatedAt'] != null
          ? (DateTime.tryParse(json['updatedAt'].toString()) ?? DateTime.now())
          : DateTime.now(),
    );
  }

  bool get isPaid => paymentStatus == 'paid';
  bool get isPending => paymentStatus == 'pending';
  bool get isRefunded => paymentStatus == 'refunded';
  bool get hasDiscount => discountAmount > 0;
}
