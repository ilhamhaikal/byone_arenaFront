import '../config/api_config.dart';
import 'api_service.dart';

class StickAddonSettings {
  final double price;
  final bool enabled;

  const StickAddonSettings({required this.price, required this.enabled});
}

/// Pengaturan global harga & saklar tambah stik.
class StickPriceSettingsService {
  final ApiService _api = ApiService();

  StickAddonSettings _parse(Map<String, dynamic> data,
      {double? fallbackPrice}) {
    final value = data['stickPrice'];
    double price;
    if (value is num) {
      price = value.toDouble();
    } else if (value is String) {
      price = double.tryParse(value) ?? 0;
    } else {
      price = fallbackPrice ?? 0;
    }
    return StickAddonSettings(
      price: price,
      enabled: data['stickEnabled'] as bool? ?? true,
    );
  }

  Future<StickAddonSettings> getSettings() async {
    final response = await _api.get(ApiConfig.stickPriceSettings);
    final data = response['data'];
    if (data is Map<String, dynamic>) return _parse(data);
    return const StickAddonSettings(price: 0, enabled: true);
  }

  Future<StickAddonSettings> updateSettings({
    required double price,
    required bool enabled,
  }) async {
    final response = await _api.put(ApiConfig.stickPriceSettings, {
      'stickPrice': price,
      'stickEnabled': enabled,
    });
    final data = response['data'];
    if (data is Map<String, dynamic>) {
      return _parse(data, fallbackPrice: price);
    }
    return StickAddonSettings(price: price, enabled: enabled);
  }
}
