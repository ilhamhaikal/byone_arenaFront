class ReceivableItem {
  final String paymentId;
  final String? sessionId;
  final double amount;
  final double totalPayment;
  final String paymentMethod;
  final DateTime createdAt;
  final String createdByName;
  final String? responsibleUserId;
  final String responsibleName;
  final String consoleName;
  final String customerName;
  final String sessionStatus;

  const ReceivableItem({
    required this.paymentId,
    this.sessionId,
    required this.amount,
    required this.totalPayment,
    required this.paymentMethod,
    required this.createdAt,
    required this.createdByName,
    this.responsibleUserId,
    required this.responsibleName,
    required this.consoleName,
    required this.customerName,
    required this.sessionStatus,
  });

  factory ReceivableItem.fromJson(Map<String, dynamic> j) {
    return ReceivableItem(
      paymentId: j['paymentId']?.toString() ?? '',
      sessionId: j['sessionId']?.toString(),
      amount: (j['amount'] as num?)?.toDouble() ?? 0,
      totalPayment: (j['totalPayment'] as num?)?.toDouble() ?? 0,
      paymentMethod: j['paymentMethod']?.toString() ?? 'cash',
      createdAt: DateTime.tryParse(j['createdAt']?.toString() ?? '') ??
          DateTime.now(),
      createdByName: j['createdByName']?.toString() ?? '',
      responsibleUserId: j['responsibleUserId']?.toString(),
      responsibleName: j['responsibleName']?.toString() ?? '',
      consoleName: j['consoleName']?.toString() ?? '',
      customerName: j['customerName']?.toString() ?? '',
      sessionStatus: j['sessionStatus']?.toString() ?? '',
    );
  }
}

class ReceivableTarget {
  final String id;
  final String name;
  final String role;

  const ReceivableTarget({
    required this.id,
    required this.name,
    required this.role,
  });

  factory ReceivableTarget.fromJson(Map<String, dynamic> j) {
    return ReceivableTarget(
      id: j['id']?.toString() ?? '',
      name: j['name']?.toString() ?? '',
      role: j['role']?.toString() ?? '',
    );
  }

  String get roleLabel {
    switch (role) {
      case 'kasir':
        return 'Kasir';
      case 'admin':
        return 'Admin';
      case 'superadmin':
        return 'Superadmin';
      default:
        return role;
    }
  }
}

class ReceivableListModel {
  final int count;
  final double total;
  final List<ReceivableItem> items;

  const ReceivableListModel({
    required this.count,
    required this.total,
    required this.items,
  });

  factory ReceivableListModel.fromJson(Map<String, dynamic> j) {
    return ReceivableListModel(
      count: (j['count'] as num?)?.toInt() ?? 0,
      total: (j['total'] as num?)?.toDouble() ?? 0,
      items: (j['items'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => ReceivableItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

class ReceivableTargetsModel {
  final List<ReceivableTarget> targets;
  final ReceivableTarget? suggested;

  const ReceivableTargetsModel({required this.targets, this.suggested});

  factory ReceivableTargetsModel.fromJson(Map<String, dynamic> j) {
    return ReceivableTargetsModel(
      targets: (j['targets'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => ReceivableTarget.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      suggested: j['suggested'] is Map
          ? ReceivableTarget.fromJson(
              Map<String, dynamic>.from(j['suggested'] as Map))
          : null,
    );
  }
}

class HandoverHistoryItem {
  final String id;
  final String paymentId;
  final double amount;
  final String status;
  final String notes;
  final String fromName;
  final String toName;
  final DateTime createdAt;
  final DateTime? collectedAt;

  const HandoverHistoryItem({
    required this.id,
    required this.paymentId,
    required this.amount,
    required this.status,
    required this.notes,
    required this.fromName,
    required this.toName,
    required this.createdAt,
    this.collectedAt,
  });

  factory HandoverHistoryItem.fromJson(Map<String, dynamic> j) {
    return HandoverHistoryItem(
      id: j['id']?.toString() ?? '',
      paymentId: j['paymentId']?.toString() ?? '',
      amount: (j['amount'] as num?)?.toDouble() ?? 0,
      status: j['status']?.toString() ?? '',
      notes: j['notes']?.toString() ?? '',
      fromName: j['fromName']?.toString() ?? '',
      toName: j['toName']?.toString() ?? '',
      createdAt: DateTime.tryParse(j['createdAt']?.toString() ?? '') ??
          DateTime.now(),
      collectedAt: DateTime.tryParse(j['collectedAt']?.toString() ?? ''),
    );
  }

  String get statusLabel {
    switch (status) {
      case 'collected':
        return 'Sudah ditagih';
      case 'cancelled':
        return 'Dibatalkan';
      default:
        return 'Diserahterimakan';
    }
  }
}
