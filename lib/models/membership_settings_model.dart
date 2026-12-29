class MembershipSettingsModel {
  final double membershipPrice;
  final int pointsPer10k;
  final int minimumShortfall;
  final DateTime? updatedAt;

  MembershipSettingsModel({
    required this.membershipPrice,
    this.pointsPer10k = 30,
    this.minimumShortfall = 3000,
    this.updatedAt,
  });

  factory MembershipSettingsModel.fromJson(Map<String, dynamic> json) {
    final raw = json['membershipPrice'];
    double price;
    if (raw is num) {
      price = raw.toDouble();
    } else if (raw is String) {
      price = double.tryParse(raw) ?? 0;
    } else {
      price = 0;
    }
    return MembershipSettingsModel(
      membershipPrice: price,
      pointsPer10k: (json['pointsPer10k'] as num?)?.toInt() ?? 30,
      minimumShortfall: (json['minimumShortfall'] as num?)?.toInt() ?? 3000,
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'].toString())
          : null,
    );
  }
}
