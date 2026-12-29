import '../config/api_config.dart';
import '../models/transaction_correction_model.dart';
import 'api_service.dart';

class TransactionCorrectionService {
  final ApiService _api = ApiService();

  static String _date(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  Future<List<CorrectionListItem>> list({
    required DateTime start,
    required DateTime end,
    String status = 'all',
    String query = '',
  }) async {
    final r = await _api.get(ApiConfig.transactionCorrections, {
      'startDate': _date(start),
      'endDate': _date(end),
      if (status != 'all') 'status': status,
      if (query.trim().isNotEmpty) 'q': query.trim(),
    });
    final data = (r['data'] as List?) ?? const [];
    return data
        .map((e) => CorrectionListItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<CorrectionDetail> detail(String id) async {
    final r = await _api.get('${ApiConfig.transactionCorrections}/$id');
    return CorrectionDetail.fromJson(r['data'] as Map<String, dynamic>);
  }

  Future<CorrectionDetail> apply(
    String id, {
    required int durationMinutes,
    required double rentalAmount,
    required int extraStickCount,
    required String reason,
  }) async {
    final r = await _api.post('${ApiConfig.transactionCorrections}/$id', {
      'durationMinutes': durationMinutes,
      'rentalAmount': rentalAmount,
      'extraStickCount': extraStickCount,
      'reason': reason.trim(),
    });
    return CorrectionDetail.fromJson(r['data'] as Map<String, dynamic>);
  }
}
