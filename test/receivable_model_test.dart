import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_ps/models/receivable_model.dart';

void main() {
  test('parses receivable list and targets', () {
    final list = ReceivableListModel.fromJson({
      'count': 1,
      'total': 5000,
      'items': [
        {
          'paymentId': 'p1',
          'sessionId': 's1',
          'amount': 5000,
          'totalPayment': 5000,
          'paymentMethod': 'cash',
          'createdAt': '2026-12-02T21:31:59+07:00',
          'createdBy': 'u1',
          'createdByName': 'Kasir',
          'responsibleUserId': 'u1',
          'responsibleName': 'Kasir',
          'consoleName': 'PS 4',
          'customerName': 'Ilham',
          'sessionStatus': 'active',
        }
      ],
    });
    expect(list.count, 1);
    expect(list.total, 5000);
    expect(list.items.single.consoleName, 'PS 4');
    expect(list.items.single.responsibleName, 'Kasir');

    final targets = ReceivableTargetsModel.fromJson({
      'targets': [
        {'id': 'u2', 'name': 'Admin', 'role': 'admin'}
      ],
      'suggested': {'id': 'u2', 'name': 'Admin', 'role': 'admin'},
    });
    expect(targets.targets.single.roleLabel, 'Admin');
    expect(targets.suggested?.id, 'u2');
  });

  test('parses handover history status', () {
    final row = HandoverHistoryItem.fromJson({
      'id': 'h1',
      'paymentId': 'p1',
      'amount': 5000,
      'status': 'handed_over',
      'notes': 'shift malam',
      'fromName': 'Kasir A',
      'toName': 'Admin',
      'createdAt': '2026-12-02T21:40:00+07:00',
    });
    expect(row.fromName, 'Kasir A');
    expect(row.toName, 'Admin');
    expect(row.statusLabel, 'Diserahterimakan');
  });
}
