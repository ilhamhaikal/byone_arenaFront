import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_ps/models/rental_package_model.dart';

RentalPackageModel _pkg(String days) => RentalPackageModel(
      id: 'x',
      name: 'Paket Test',
      startTime: '21:00',
      endTime: '22:00',
      price: 1000,
      durationMinutes: 60,
      daysOfWeek: days,
    );

void main() {
  test('dayIndexes memetakan DOW dan alias 7 ke Minggu', () {
    expect(_pkg('1,3,5').dayIndexes, [1, 3, 5]);
    expect(_pkg('7').dayIndexes, [0]);
    expect(_pkg('').dayIndexes, isEmpty);
  });

  test('daysLabel mengurutkan Senin..Sabtu lalu Minggu', () {
    expect(_pkg('1,3,5').daysLabel, 'Senin, Rabu & Jumat');
    expect(_pkg('0,6').daysLabel, 'Sabtu & Minggu');
    expect(_pkg('0,1,2,3,4,5,6').daysLabel, 'Setiap hari');
    expect(_pkg('7').daysLabel, 'Minggu');
    expect(_pkg('').daysLabel, '-');
  });

  test('isAvailableToday mengikuti hari lokal', () {
    final today = DateTime.now().weekday % 7; // 0=Minggu .. 6=Sabtu
    final other = (today + 1) % 7;
    expect(_pkg('$today').isAvailableToday, isTrue);
    expect(_pkg('$other').isAvailableToday, isFalse);
    expect(_pkg('').isAvailableToday, isTrue); // kosong = semua hari
  });
}