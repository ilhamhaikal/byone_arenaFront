import '../models/receivable_model.dart';
import 'api_service.dart';

class ReceivableService {
  final ApiService _api = ApiService();

  Future<ReceivableListModel> list() async {
    final res = await _api.get('/receivables');
    return ReceivableListModel.fromJson(
        Map<String, dynamic>.from(res['data'] as Map? ?? const {}));
  }

  Future<ReceivableTargetsModel> targets() async {
    final res = await _api.get('/receivables/targets');
    return ReceivableTargetsModel.fromJson(
        Map<String, dynamic>.from(res['data'] as Map? ?? const {}));
  }

  Future<void> handover({
    required List<String> paymentIds,
    required String toUserId,
    String notes = '',
  }) async {
    await _api.post('/receivables/handover', {
      'paymentIds': paymentIds,
      'toUserId': toUserId,
      'notes': notes,
    });
  }

  Future<List<HandoverHistoryItem>> history() async {
    final res = await _api.get('/receivables/handovers');
    final data = Map<String, dynamic>.from(res['data'] as Map? ?? const {});
    return (data['items'] as List? ?? const [])
        .whereType<Map>()
        .map((e) =>
            HandoverHistoryItem.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }
}
