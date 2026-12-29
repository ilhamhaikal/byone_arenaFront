import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Native (desktop/Android): kirim JWT lewat header saat upgrade.
WebSocketChannel createAdminWsChannel(Uri uri, {required String token}) {
  return IOWebSocketChannel.connect(
    uri,
    headers: {'Authorization': 'Bearer $token'},
  );
}
