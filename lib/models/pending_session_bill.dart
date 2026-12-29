import 'payment_model.dart';

/// Satu tagihan gabungan untuk satu sesi. Sesi bisa punya beberapa baris
/// payment pending (awal + perpanjangan), tetapi dashboard menampilkannya
/// sebagai satu tagihan agar kasir tidak menagih berkali-kali.
class PendingSessionBill {
  final String sessionId;
  final String consoleName;
  final String customerName;
  final double amount;
  final List<PaymentModel> payments;
  final String notes;

  const PendingSessionBill({
    required this.sessionId,
    required this.consoleName,
    required this.customerName,
    required this.amount,
    required this.payments,
    required this.notes,
  });

  int get paymentCount => payments.length;
}

class SessionPendingConfirmation {
  final String sessionId;
  final int confirmedCount;
  final double totalPaid;
  final double cashReceived;
  final double changeAmount;

  const SessionPendingConfirmation({
    required this.sessionId,
    required this.confirmedCount,
    required this.totalPaid,
    required this.cashReceived,
    required this.changeAmount,
  });

  factory SessionPendingConfirmation.fromJson(Map<String, dynamic> json) {
    return SessionPendingConfirmation(
      sessionId: json['sessionId']?.toString() ?? '',
      confirmedCount: (json['confirmedCount'] as num?)?.toInt() ?? 0,
      totalPaid: (json['totalPaid'] as num?)?.toDouble() ?? 0,
      cashReceived: (json['cashReceived'] as num?)?.toDouble() ?? 0,
      changeAmount: (json['changeAmount'] as num?)?.toDouble() ?? 0,
    );
  }
}
