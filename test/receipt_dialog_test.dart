import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_ps/models/payment_model.dart';
import 'package:kiosk_ps/models/session_model.dart';
import 'package:kiosk_ps/models/session_payments_summary.dart';
import 'package:kiosk_ps/models/voucher_model.dart';
import 'package:kiosk_ps/screens/receipt/receipt_dialog.dart';

SessionModel _session() => SessionModel(
      id: '11111111-2222-3333-4444-555555555555',
      consoleId: 'console-1',
      status: 'completed',
      startTime: DateTime(2026, 12, 21, 10),
      totalPrice: 7000,
    );

VoucherModel _voucher(String code) => VoucherModel(
      id: 'voucher-1',
      code: code,
      name: 'Gratis',
      discountType: 'percentage',
      discountValue: 100,
      maxUsage: 0,
      usageCount: 0,
      isActive: true,
    );

PaymentModel _payment({
  required double amount,
  required double discount,
  double autoDiscount = 0,
  required double total,
  String? voucherId,
  VoucherModel? voucher,
  String status = 'paid',
}) =>
    PaymentModel(
      id: 'payment-1',
      sessionId: '11111111-2222-3333-4444-555555555555',
      voucherId: voucherId,
      voucher: voucher,
      amount: amount,
      totalPayment: total,
      cashReceived: total,
      changeAmount: 0,
      discountAmount: discount,
      autoDiscountAmount: autoDiscount,
      paymentMethod: 'cash',
      paymentStatus: status,
      createdAt: DateTime(2026, 12, 21, 10),
      updatedAt: DateTime(2026, 12, 21, 10),
      paidAt: status == 'paid' ? DateTime(2026, 12, 21, 10) : null,
    );

SessionReceiptData _data(PaymentModel payment, {double totalPaid = 0}) =>
    SessionReceiptData(
      session: _session(),
      payments: SessionPaymentsSummary(
        payments: [payment],
        totalAmount: payment.totalPayment,
        totalPaid: totalPaid,
        totalPending: totalPaid > 0 ? 0 : payment.totalPayment,
      ),
      foodOrders: const [],
    );

void main() {
  test('voucher GRATIS 100% membuat tagihan dan sisa nol', () {
    final data = _data(
      _payment(
        amount: 7000,
        discount: 7000,
        total: 0,
        voucherId: 'voucher-1',
        voucher: _voucher('GRATIS'),
      ),
    );

    expect(data.rentalSubtotal, 7000);
    expect(data.voucherDiscount, 7000);
    expect(data.rentalTotal, 0);
    expect(data.grandBill, 0);
    expect(data.totalPaid, 0);
    expect(data.remaining, 0);
    expect(data.isFullyFree, isTrue);
    expect(data.voucherLines['GRATIS'], 7000);
  });

  test('voucher + diskon otomatis mengurangi tagihan sesuai yang dibayar', () {
    final data = _data(
      _payment(
        amount: 10000,
        discount: 3000,
        autoDiscount: 1000,
        total: 6000,
        voucherId: 'voucher-1',
        voucher: _voucher('HEMAT30'),
      ),
      totalPaid: 6000,
    );

    expect(data.rentalSubtotal, 10000);
    expect(data.voucherDiscount, 3000);
    expect(data.otherDiscount, 1000);
    expect(data.discountTotal, 4000);
    expect(data.grandBill, 6000);
    expect(data.totalPaid, 6000);
    expect(data.remaining, 0);
    expect(data.isFullyFree, isFalse);
  });
}
