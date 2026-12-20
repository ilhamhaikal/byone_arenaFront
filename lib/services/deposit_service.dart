import '../models/cash_deposit_model.dart';
import 'api_service.dart';

class DepositService {
  final ApiService _api = ApiService();

  Future<DepositSummaryModel> summary({
    required String type,
    required DateTime start,
    required DateTime end,
  }) async {
    final res = await _api.get('/deposits/summary', {
      'type': type,
      'start': _date(start),
      'end': _date(end),
    });
    return DepositSummaryModel.fromJson(
        Map<String, dynamic>.from(res['data'] as Map? ?? const {}));
  }

  Future<List<CashDepositModel>> list({
    required String type,
    String? status,
    int page = 1,
  }) async {
    final res = await _api.get('/deposits', {
      'type': type,
      if (status != null && status.isNotEmpty) 'status': status,
      'page': '$page',
      'perPage': '50',
    });
    final data = Map<String, dynamic>.from(res['data'] as Map? ?? const {});
    return (data['items'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => CashDepositModel.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<CashDepositModel> create({
    required String type,
    required DateTime date,
    required DateTime start,
    required DateTime end,
    String notes = '',
    bool all = false,
  }) async {
    final res = await _api.post('/deposits', {
      'type': type,
      'date': _date(date),
      'start': _date(start),
      'end': _date(end),
      'notes': notes,
      if (all) 'all': true,
    });
    return CashDepositModel.fromJson(
        Map<String, dynamic>.from(res['data'] as Map? ?? const {}));
  }

  Future<void> confirm(String id) =>
      _api.post('/deposits/$id/confirm', const {});

  Future<void> reject(String id, String reason) =>
      _api.post('/deposits/$id/reject', {'reason': reason});

  String _date(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}
