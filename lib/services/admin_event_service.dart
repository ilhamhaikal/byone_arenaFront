import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/status.dart' as ws_status;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../config/api_config.dart';
import 'admin_ws_channel.dart';
import 'api_service.dart';

/// Sinyal perubahan data dari server. Bukan data bisnis; topik dipakai untuk
/// memilih layar mana yang perlu dimuat ulang.
class AdminEvent {
  final String type;
  final Set<String> topics;
  final DateTime timestamp;

  const AdminEvent({
    required this.type,
    this.topics = const {},
    required this.timestamp,
  });

  bool hasTopic(String topic) => topics.contains('*') || topics.contains(topic);

  factory AdminEvent.fromJson(Map<String, dynamic> json) {
    final rawTopics = json['topics'];
    return AdminEvent(
      type: (json['type'] ?? '').toString(),
      topics: rawTopics is List
          ? rawTopics.map((e) => e.toString()).toSet()
          : <String>{},
      timestamp: DateTime.tryParse((json['timestamp'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

/// Client WebSocket event admin dengan auto-reconnect.
///
/// Satu koneksi dipakai seluruh aplikasi admin. Dashboard, Setoran, dan
/// Laporan mendengarkan stream yang sama; tidak ada polling periodik.
class AdminEventService {
  AdminEventService._internal();
  static final AdminEventService instance = AdminEventService._internal();

  final StreamController<AdminEvent> _events =
      StreamController<AdminEvent>.broadcast();
  final ApiService _api = ApiService();

  WebSocketChannel? _channel;
  StreamSubscription? _sub;
  Timer? _reconnectTimer;
  int _attempt = 0;
  bool _connecting = false;
  bool _manualDisconnect = false;

  Stream<AdminEvent> get events => _events.stream;
  bool get isConnected => _channel != null;

  /// Buka koneksi. Aman dipanggil berkali-kali (no-op bila sudah tersambung).
  Future<void> connect() async {
    if (_channel != null || _connecting) return;
    _connecting = true;
    _manualDisconnect = false;
    try {
      final token = await _api.getToken();
      if (token == null || token.isEmpty) {
        _scheduleReconnect();
        return;
      }
      final base = Uri.parse(ApiConfig.baseUrl);
      final path = base.path.endsWith('/')
          ? '${base.path}events/ws'
          : '${base.path}/events/ws';
      final wsUri = base.replace(
        scheme: base.scheme == 'https' ? 'wss' : 'ws',
        path: path,
        query: '',
      );
      final channel = createAdminWsChannel(wsUri, token: token);
      await channel.ready.timeout(const Duration(seconds: 10));

      _channel = channel;
      _attempt = 0;
      _sub = channel.stream.listen(
        _onMessage,
        onError: (_) => _handleDisconnect(),
        onDone: _handleDisconnect,
        cancelOnError: true,
      );
      _events.add(AdminEvent(
        type: 'CONNECTED',
        topics: const {'*'},
        timestamp: DateTime.now(),
      ));
      debugPrint('[AdminEvent] Terhubung ke $wsUri');
    } catch (e) {
      debugPrint('[AdminEvent] Gagal konek: $e');
      _cleanup();
      _scheduleReconnect();
    } finally {
      _connecting = false;
    }
  }

  void _onMessage(dynamic raw) {
    try {
      final map = jsonDecode(raw as String) as Map<String, dynamic>;
      final event = AdminEvent.fromJson(map);
      if (event.type == 'PING') return;
      _events.add(event);
    } catch (e) {
      debugPrint('[AdminEvent] Pesan tidak valid: $e');
    }
  }

  void _handleDisconnect() {
    _cleanup();
    if (!_manualDisconnect) _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_manualDisconnect) return;
    _reconnectTimer?.cancel();
    _attempt++;
    final delay = Duration(seconds: (2 * _attempt).clamp(1, 30));
    _reconnectTimer = Timer(delay, connect);
  }

  void _cleanup() {
    _sub?.cancel();
    _sub = null;
    final channel = _channel;
    _channel = null;
    if (channel == null) return;
    // Status 1001 tidak diterima package web_socket (hanya 1000 atau
    // 3000-4999). Gunakan normalClosure dan tangkap error async-nya agar
    // logout tidak memunculkan unhandled exception.
    unawaited(
      channel.sink.close(ws_status.normalClosure).catchError((Object _) {}),
    );
  }

  /// Tutup koneksi secara sengaja (logout/app dispose). Tidak reconnect.
  void disconnect() {
    _manualDisconnect = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _cleanup();
  }
}
