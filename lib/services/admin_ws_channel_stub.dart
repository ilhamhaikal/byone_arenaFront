import 'package:web_socket_channel/web_socket_channel.dart';

/// Web fallback: browser tidak bisa mengirim header kustom saat upgrade.
/// Server menerima token lewat query parameter untuk endpoint event admin.
WebSocketChannel createAdminWsChannel(Uri uri, {required String token}) {
  final authed = uri.replace(queryParameters: {
    ...uri.queryParameters,
    'token': token,
  });
  return WebSocketChannel.connect(authed);
}
