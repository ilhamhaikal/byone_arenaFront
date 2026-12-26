import 'payment_model.dart';

class PendingPaymentsResponse {
  final int pendingCount;
  final List<PaymentModel> payments;

  PendingPaymentsResponse({
    required this.pendingCount,
    required this.payments,
  });

  factory PendingPaymentsResponse.fromJson(Map<String, dynamic> json) {
    final payments = <PaymentModel>[];
    final raw = json['payments'];
    if (raw is List) {
      for (final item in raw) {
        if (item is! Map<String, dynamic>) continue;
        try {
          payments.add(PaymentModel.fromJson(item));
        } catch (_) {
          // Lewati satu baris rusak; pendingCount dari server tetap dipakai.
        }
      }
    }
    return PendingPaymentsResponse(
      pendingCount: (json['pendingCount'] as num?)?.toInt() ?? 0,
      payments: payments,
    );
  }
}
