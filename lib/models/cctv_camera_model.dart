class CctvCameraModel {
  final String id;
  final String name;
  final String location;
  final String host;
  final int port;
  final String username;
  final bool hasPassword;
  final String streamPath;
  final bool enabled;
  final int sortOrder;

  const CctvCameraModel({
    required this.id,
    required this.name,
    required this.location,
    required this.host,
    required this.port,
    required this.username,
    required this.hasPassword,
    required this.streamPath,
    required this.enabled,
    required this.sortOrder,
  });

  factory CctvCameraModel.fromJson(Map<String, dynamic> json) {
    return CctvCameraModel(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      location: (json['location'] ?? '').toString(),
      host: (json['host'] ?? '').toString(),
      port: (json['port'] as num?)?.toInt() ?? 554,
      username: (json['username'] ?? '').toString(),
      hasPassword: json['hasPassword'] == true,
      streamPath: (json['streamPath'] ?? '/onvif1').toString(),
      enabled: json['enabled'] != false,
      sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toBody({String? password}) {
    return {
      'name': name,
      'location': location,
      'host': host,
      'port': port,
      'username': username,
      'password': password ?? '',
      'streamPath': streamPath,
      'enabled': enabled,
    };
  }

  String get endpointLabel {
    final p = port == 554 ? '' : ':$port';
    return '$host$p';
  }
}

class CctvTestResult {
  final bool ok;
  final String message;
  final String codecLabel;
  final int width;
  final int height;
  final double fps;

  const CctvTestResult({
    required this.ok,
    required this.message,
    this.codecLabel = '',
    this.width = 0,
    this.height = 0,
    this.fps = 0,
  });

  factory CctvTestResult.fromJson(Map<String, dynamic> json) {
    return CctvTestResult(
      ok: json['ok'] == true,
      message: (json['message'] ?? '').toString(),
      codecLabel: (json['codecLabel'] ?? '').toString(),
      width: (json['width'] as num?)?.toInt() ?? 0,
      height: (json['height'] as num?)?.toInt() ?? 0,
      fps: (json['fps'] as num?)?.toDouble() ?? 0,
    );
  }
}
