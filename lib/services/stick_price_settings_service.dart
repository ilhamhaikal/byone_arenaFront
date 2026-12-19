import '../config/api_config.dart';
import 'api_service.dart';

/// Pengaturan global harga tambah stik.
class StickPriceSettingsService {
  final ApiService _api = ApiService();

  Future<double> getPrice() async {
    final response = await _api.get(ApiConfig.stickPriceSettings);
    final data = response['data'];
    if (data is Map<String, dynamic>) {
      final value = data['stickPrice'];
      if (value is num) return value.toDouble();
      if (value is String) return double.tryParse(value) ?? 0;
    }
    return 0;
  }

  Future<double> updatePrice(double price) async {
    final response = await _api.put(ApiConfig.stickPriceSettings, {
      'stickPrice': price,
    });
    final data = response['data'];
    if (data is Map<String, dynamic>) {
      final value = data['stickPrice'];
      if (value is num) return value.toDouble();
      if (value is String) return double.tryParse(value) ?? price;
    }
    return price;
  }
}
