import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';

class ApiService {
  static const String _tokenKey = 'auth_token';
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  static String? _cachedToken;

  /// Client persisten untuk endpoint gambar (CCTV). Request snapshot bisa
  /// beberapa kali per detik; keep-alive menghindari membuka TCP baru terus.
  final http.Client _imageClient = http.Client();

  /// Batas waktu setiap request. Tanpa ini UI bisa menggantung selamanya
  /// ketika server mati atau kabel LAN terputus.
  static const Duration _timeout = Duration(seconds: 15);

  Future<String?> getToken() async {
    if (_cachedToken != null) return _cachedToken;
    try {
      final stored = await _secureStorage.read(key: _tokenKey);
      if (stored != null && stored.isNotEmpty) {
        _cachedToken = stored;
        return stored;
      }
    } catch (_) {
      // Secure storage tidak tersedia: jangan simpan token di tempat tidak aman.
    }

    // Migrasi token lama dari SharedPreferences sekali saja, lalu hapus.
    try {
      final prefs = await SharedPreferences.getInstance();
      final legacy = prefs.getString(_tokenKey);
      if (legacy != null && legacy.isNotEmpty) {
        try {
          await _secureStorage.write(key: _tokenKey, value: legacy);
        } catch (_) {}
        await prefs.remove(_tokenKey);
        _cachedToken = legacy;
        return legacy;
      }
    } catch (_) {}
    return null;
  }

  Future<void> saveToken(String token) async {
    _cachedToken = token;
    try {
      await _secureStorage.write(key: _tokenKey, value: token);
    } catch (_) {
      // Token tetap dipakai di memori untuk sesi ini; tidak fallback ke
      // SharedPreferences agar token tidak tersimpan dalam plaintext.
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_tokenKey);
    } catch (_) {}
  }

  Future<void> clearToken() async {
    _cachedToken = null;
    try {
      await _secureStorage.delete(key: _tokenKey);
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_tokenKey);
    } catch (_) {}
  }

  Future<Map<String, String>> _getHeaders() async {
    final token = await getToken();
    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  Uri _buildUri(String path, [Map<String, String>? queryParams]) {
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');
    if (queryParams != null && queryParams.isNotEmpty) {
      return uri.replace(queryParameters: queryParams);
    }
    return uri;
  }

  /// Menjalankan request dengan timeout dan menerjemahkan kegagalan jaringan
  /// menjadi ApiException yang bisa ditampilkan ke pengguna.
  Future<http.Response> _guard(Future<http.Response> Function() send) async {
    try {
      return await send().timeout(_timeout);
    } on TimeoutException {
      throw ApiException(
          'Server tidak merespons (${_timeout.inSeconds} detik). Periksa jaringan.',
          0);
    } on SocketException {
      throw ApiException(
          'Tidak dapat terhubung ke server. Periksa kabel/WiFi.', 0);
    } on http.ClientException catch (e) {
      throw ApiException('Koneksi ke server gagal: ${e.message}', 0);
    }
  }

  Future<Map<String, dynamic>> get(String path,
      [Map<String, String>? queryParams]) async {
    final headers = await _getHeaders();
    final response = await _guard(
        () => http.get(_buildUri(path, queryParams), headers: headers));
    return _handleResponse(response);
  }

  Future<Map<String, dynamic>> post(
      String path, Map<String, dynamic> body) async {
    final headers = await _getHeaders();
    final response = await _guard(() => http.post(
          _buildUri(path),
          headers: headers,
          body: jsonEncode(body),
        ));
    return _handleResponse(response);
  }

  Future<Map<String, dynamic>> put(
      String path, Map<String, dynamic> body) async {
    final headers = await _getHeaders();
    final response = await _guard(() => http.put(
          _buildUri(path),
          headers: headers,
          body: jsonEncode(body),
        ));
    return _handleResponse(response);
  }

  Future<Map<String, dynamic>> patch(String path,
      [Map<String, dynamic>? body]) async {
    final headers = await _getHeaders();
    final response = await _guard(() => http.patch(
          _buildUri(path),
          headers: headers,
          body: body != null ? jsonEncode(body) : null,
        ));
    return _handleResponse(response);
  }

  Future<Map<String, dynamic>> delete(String path) async {
    final headers = await _getHeaders();
    final response =
        await _guard(() => http.delete(_buildUri(path), headers: headers));
    return _handleResponse(response);
  }

  /// Mengambil respons biner (mis. frame JPEG CCTV) dengan header Authorization.
  Future<Uint8List> getBytes(String path) async {
    final headers = await _getHeaders();
    headers['Accept'] = 'image/jpeg';
    final response =
        await _guard(() => _imageClient.get(_buildUri(path), headers: headers));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response.bodyBytes;
    }

    if (response.statusCode == 401) {
      // ignore: unawaited_futures
      clearToken();
    }

    var message = _fallbackMessage(response.statusCode);
    String? code;
    var data = <String, dynamic>{};
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) {
        message = decoded['message']?.toString() ?? message;
        code = decoded['code']?.toString();
        final raw = decoded['data'];
        if (raw is Map) data = Map<String, dynamic>.from(raw);
      }
    } catch (_) {
      // Respons bukan JSON (mis. halaman error proxy); pakai pesan fallback.
    }
    throw ApiException(message, response.statusCode, code: code, data: data);
  }

  Map<String, dynamic> _handleResponse(http.Response response) {
    // Respons bisa kosong (204) atau bukan JSON (mis. halaman error proxy).
    // Jangan sampai FormatException menutupi pesan error yang sebenarnya.
    final raw = utf8.decode(response.bodyBytes).trim();
    Map<String, dynamic>? body;
    if (raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          body = decoded;
        }
      } catch (_) {
        body = null;
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return body ?? <String, dynamic>{'success': true};
    }

    // Token tidak valid/kedaluwarsa: hapus agar aplikasi meminta login ulang.
    if (response.statusCode == 401) {
      // ignore: unawaited_futures
      clearToken();
    }

    final message =
        body?['message']?.toString() ?? _fallbackMessage(response.statusCode);
    final rawData = body?['data'];
    final data = rawData is Map
        ? Map<String, dynamic>.from(rawData)
        : <String, dynamic>{};
    throw ApiException(
      message,
      response.statusCode,
      code: body?['code']?.toString(),
      data: data,
    );
  }

  String _fallbackMessage(int status) {
    switch (status) {
      case 401:
        return 'Sesi berakhir, silakan login ulang.';
      case 403:
        return 'Anda tidak memiliki akses untuk tindakan ini.';
      case 404:
        return 'Data tidak ditemukan.';
      case 429:
        return 'Terlalu banyak percobaan. Coba lagi sebentar.';
      default:
        if (status >= 500) {
          return 'Server bermasalah (kode $status). Coba lagi.';
        }
        return 'Terjadi kesalahan (kode $status).';
    }
  }
}

class ApiException implements Exception {
  final String message;
  final int statusCode;
  final String? code;
  final Map<String, dynamic> data;

  ApiException(this.message, this.statusCode, {this.code, this.data = const {}});

  /// True bila sesi tidak valid / belum login.
  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => message;
}
