import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_ps/config/permissions.dart';

void main() {
  group('defaultPermissionsForRole', () {
    test('kasir mendapat menu dan aksi setoran', () {
      final perms = defaultPermissionsForRole('kasir');

      expect(perms, contains('deposit'));
      expect(perms, contains('deposit.write'));
      expect(perms, isNot(contains('deposit.delete')));
    });

    test('admin dan superadmin mendapat setoran', () {
      for (final role in ['admin', 'superadmin']) {
        final perms = defaultPermissionsForRole(role);
        expect(perms, contains('deposit'), reason: 'role $role');
        expect(perms, contains('deposit.write'), reason: 'role $role');
      }
    });

    test('menu setoran dikenali sebagai menu yang bisa diakses', () {
      expect(kMenuPermissions.any((p) => p.key == 'deposit'), isTrue);
      expect(kWritableMenuKeys, contains('deposit'));
      expect(kDeletableMenuKeys, isNot(contains('deposit')));
    });
  });
}