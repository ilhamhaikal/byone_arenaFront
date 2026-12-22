import '../config/api_config.dart';
import 'api_service.dart';

/// Pengaturan toleransi waktu persiapan konsol di awal sesi.
class SetupGraceSettings {
  final bool enabled;
  final int minutes;

  const SetupGraceSettings({required this.enabled, required this.minutes});

  factory SetupGraceSettings.fromJson(Map<String, dynamic> data) {
    return SetupGraceSettings(
      enabled: data['enabled'] as bool? ?? true,
      minutes: (data['minutes'] as num?)?.toInt() ?? 2,
    );
  }
}

class SetupGraceService {
  final ApiService _api = ApiService();

  Future<SetupGraceSettings> get() async {
    final response = await _api.get(ApiConfig.setupGraceSettings);
    final data = response['data'];
    if (data is Map<String, dynamic>) return SetupGraceSettings.fromJson(data);
    return const SetupGraceSettings(enabled: true, minutes: 2);
  }

  Future<SetupGraceSettings> update({
    required bool enabled,
    required int minutes,
  }) async {
    final response = await _api.put(ApiConfig.setupGraceSettings, {
      'enabled': enabled,
      'minutes': minutes.clamp(0, 5),
    });
    final data = response['data'];
    if (data is Map<String, dynamic>) return SetupGraceSettings.fromJson(data);
    return SetupGraceSettings(enabled: enabled, minutes: minutes.clamp(0, 5));
  }
}
