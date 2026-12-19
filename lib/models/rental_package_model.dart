class RentalPackageItemModel {
  final String menuItemId;
  final String menuItemName;
  final int quantity;

  RentalPackageItemModel({
    required this.menuItemId,
    this.menuItemName = '',
    required this.quantity,
  });

  factory RentalPackageItemModel.fromJson(Map<String, dynamic> j) =>
      RentalPackageItemModel(
        menuItemId: j['menuItemId'] as String,
        menuItemName: j['menuItemName'] as String? ?? '',
        quantity: (j['quantity'] as num?)?.toInt() ?? 1,
      );

  Map<String, dynamic> toJson() => {
        'menuItemId': menuItemId,
        'quantity': quantity,
      };
}

class RentalPackageModel {
  final String id;
  final String name;
  final String startTime; // "HH:MM"
  final String endTime; // "HH:MM"
  final double price;
  final int durationMinutes;
  final String? description;
  final bool isActive;
  final List<RentalPackageItemModel> items;

  /// Hari aktif paket format DOW: 0=Minggu .. 6=Sabtu, dipisah koma.
  /// Kosong = semua hari.
  final String daysOfWeek;

  RentalPackageModel({
    required this.id,
    required this.name,
    required this.startTime,
    required this.endTime,
    required this.price,
    required this.durationMinutes,
    this.description,
    this.isActive = true,
    this.items = const [],
    this.daysOfWeek = '0,6',
  });

  factory RentalPackageModel.fromJson(Map<String, dynamic> j) =>
      RentalPackageModel(
        id: j['id'] as String,
        name: j['name'] as String? ?? '',
        startTime: j['startTime'] as String? ?? '',
        endTime: j['endTime'] as String? ?? '',
        price: (j['price'] as num?)?.toDouble() ?? 0,
        durationMinutes: (j['durationMinutes'] as num?)?.toInt() ?? 0,
        description: j['description'] as String?,
        isActive: j['isActive'] as bool? ?? true,
        items: (j['items'] as List<dynamic>?)
                ?.map((e) =>
                    RentalPackageItemModel.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
        daysOfWeek: (j['daysOfWeek'] as String?) ?? '0,6',
      );

  List<int> get dayIndexes => daysOfWeek
      .split(',')
      .map((e) => int.tryParse(e.trim()))
      .whereType<int>()
      .map((d) => d == 7 ? 0 : d)
      .where((d) => d >= 0 && d <= 6)
      .toSet()
      .toList()
    ..sort();

  bool get isAvailableToday {
    final days = dayIndexes;
    if (days.isEmpty) return true; // kosong = semua hari
    return days.contains(DateTime.now().weekday % 7);
  }

  String get daysLabel {
    const names = [
      'Minggu',
      'Senin',
      'Selasa',
      'Rabu',
      'Kamis',
      'Jumat',
      'Sabtu'
    ];
    final selected = dayIndexes.toSet();
    if (selected.length == 7) return 'Setiap hari';
    // Tampilkan Senin..Sabtu, lalu Minggu.
    final ordered =
        [1, 2, 3, 4, 5, 6, 0].where(selected.contains).toList();
    if (ordered.isEmpty) return '-';
    final labels = ordered.map((d) => names[d]).toList();
    if (labels.length == 1) return labels.first;
    return '${labels.sublist(0, labels.length - 1).join(', ')} & ${labels.last}';
  }
}
