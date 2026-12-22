import 'package:package_info_plus/package_info_plus.dart';

/// Versi aplikasi dari pubspec (version+build) untuk ditampilkan di UI.
class AppInfoService {
  AppInfoService._();

  static String? _label;

  static Future<String> versionLabel() async {
    if (_label != null) return _label!;
    try {
      final info = await PackageInfo.fromPlatform();
      final build = info.buildNumber.trim();
      _label = 'v${info.version}${build.isNotEmpty ? '+$build' : ''}';
    } catch (_) {
      _label = '';
    }
    return _label!;
  }
}
