import '../config/api_config.dart';
import '../models/user_model.dart';
import 'api_service.dart';

class AuthService {
  final ApiService _api = ApiService();

  /// Login → returns (UserModel, token)
  Future<(UserModel, String)> login(String username, String password) async {
    final response = await _api.post(ApiConfig.login, {
      'username': username,
      'password': password,
    });
    final data = response['data'] as Map<String, dynamic>;
    final token = data['token'] as String;
    final user = UserModel.fromJson(data['user'] as Map<String, dynamic>);
    await _api.saveToken(token);
    return (user, token);
  }

  /// Register pengguna baru
  Future<UserModel> register({
    required String username,
    required String password,
    required String fullName,
    required String role,
  }) async {
    final response = await _api.post(ApiConfig.register, {
      'username': username,
      'password': password,
      'fullName': fullName,
      'role': role,
    });
    return UserModel.fromJson(response['data'] as Map<String, dynamic>);
  }

  /// Profil pemilik token — sekaligus memvalidasi sesi ke server.
  Future<UserModel> me() async {
    final response = await _api.get(ApiConfig.me);
    return UserModel.fromJson(response['data'] as Map<String, dynamic>);
  }

  Future<void> logout() async {
    try {
      // Tutup sesi login di server untuk laporan login–logout.
      await _api.post(ApiConfig.logout, {});
    } on ApiException catch (e) {
      // Kasir dengan tunai belum disetor harus diarahkan ke menu Setoran.
      if (e.code == 'DEPOSIT_REQUIRED' || e.code == 'RECEIVABLE_HANDOVER_REQUIRED') rethrow;
      // Error lain (server mati) tetap boleh logout lokal.
    } catch (_) {
      // Token tetap dibersihkan secara lokal walau server tidak terjangkau.
    }
    await _api.clearToken();
  }

  Future<bool> isLoggedIn() async {
    final token = await _api.getToken();
    return token != null;
  }
}
