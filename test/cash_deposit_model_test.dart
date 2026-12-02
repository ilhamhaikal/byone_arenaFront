import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_ps/models/cash_deposit_model.dart';

void main() {
  group('CashDepositModel', () {
    test('parses deposit fields and derives labels', () {
      final model = CashDepositModel.fromJson({
        'id': 'd1',
        'depositCode': 'DEP-20261202-ABC123',
        'depositType': 'food',
        'level': 'cashier_admin',
        'fromUserId': 'u1',
        'fromName': 'Kasir Satu',
        'toUserId': 'u2',
        'toName': 'Admin',
        'periodStart': '2026-12-02T00:00:00+07:00',
        'periodEnd': '2026-12-03T00:00:00+07:00',
        'systemAmount': 125000,
        'status': 'pending',
        'notes': 'setoran pagi',
        'createdAt': '2026-12-02T10:15:00+07:00',
      });

      expect(model.depositType, 'food');
      expect(model.typeLabel, 'Makanan/Minuman');
      expect(model.statusLabel, 'Menunggu');
      expect(model.isPending, isTrue);
      expect(model.isConfirmed, isFalse);
      expect(model.systemAmount, 125000);
      expect(model.fromName, 'Kasir Satu');
      expect(model.notes, 'setoran pagi');
    });

    test('labels confirmed and rejected status', () {
      CashDepositModel build(String status) => CashDepositModel.fromJson({
            'id': 'd1',
            'depositCode': 'DEP',
            'depositType': 'rental',
            'level': 'admin_superadmin',
            'fromUserId': 'u1',
            'fromName': 'Admin',
            'toUserId': 'u2',
            'toName': 'Owner',
            'periodStart': '2026-12-01T00:00:00+07:00',
            'periodEnd': '2026-12-08T00:00:00+07:00',
            'systemAmount': 0,
            'status': status,
            'notes': '',
            'createdAt': '2026-12-02T10:15:00+07:00',
          });

      expect(build('confirmed').statusLabel, 'Dikonfirmasi');
      expect(build('confirmed').isConfirmed, isTrue);
      expect(build('rejected').statusLabel, 'Ditolak');
      expect(build('rental').typeLabel, 'Rental');
    });
  });

  group('DepositSummaryModel', () {
    test('parses amounts, missing cashiers, and admin period', () {
      final summary = DepositSummaryModel.fromJson({
        'type': 'rental',
        'start': '2026-12-01',
        'end': '2026-12-07',
        'cashRevenue': 500000,
        'outstanding': 200000,
        'pendingAmount': 100000,
        'confirmedAmount': 200000,
        'canCreate': false,
        'message': 'Masih ada setoran kasir yang belum dikonfirmasi.',
        'missing': [
          {
            'userId': 'u3',
            'name': 'Kasir Dua',
            'date': '2026-12-06',
            'amount': 75000,
          }
        ],
      });

      expect(summary.cashRevenue, 500000);
      expect(summary.outstanding, 200000);
      expect(summary.canCreate, isFalse);
      expect(summary.missing, hasLength(1));
      expect(summary.missing.first.name, 'Kasir Dua');
      expect(summary.missing.first.amount, 75000);
    });

    test('defaults are safe when fields are absent', () {
      final summary = DepositSummaryModel.fromJson(const {});

      expect(summary.cashRevenue, 0);
      expect(summary.outstanding, 0);
      expect(summary.canCreate, isFalse);
      expect(summary.missing, isEmpty);
    });
  });
}
