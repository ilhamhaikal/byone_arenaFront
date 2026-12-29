import 'dart:typed_data';

import '../config/api_config.dart';
import '../models/cctv_camera_model.dart';
import 'api_service.dart';

/// Service kamera CCTV. Password kamera tidak pernah diterima dari API;
/// server yang menarik RTSP dan mengirim frame JPEG.
class CctvService {
  final ApiService _api = ApiService();

  Future<List<CctvCameraModel>> list() async {
    final r = await _api.get(ApiConfig.cctvCameras);
    final data = (r['data'] as List?) ?? [];
    return data
        .map((e) => CctvCameraModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<CctvCameraModel> create(CctvCameraModel camera, String password) async {
    final r = await _api.post(ApiConfig.cctvCameras, camera.toBody(password: password));
    return CctvCameraModel.fromJson(r['data'] as Map<String, dynamic>);
  }

  Future<CctvCameraModel> update(CctvCameraModel camera, String password) async {
    final r = await _api.put(
      '${ApiConfig.cctvCameras}/${camera.id}',
      camera.toBody(password: password),
    );
    return CctvCameraModel.fromJson(r['data'] as Map<String, dynamic>);
  }

  Future<void> delete(String id) async {
    await _api.delete('${ApiConfig.cctvCameras}/$id');
  }

  /// Tes koneksi memakai nilai form. Bila [cameraId] diisi dan [password]
  /// kosong, backend memakai password tersimpan.
  Future<CctvTestResult> test({
    String? cameraId,
    required String host,
    required int port,
    required String username,
    required String password,
    required String streamPath,
  }) async {
    final r = await _api.post('${ApiConfig.cctv}/test', {
      if (cameraId != null && cameraId.isNotEmpty) 'id': cameraId,
      'host': host,
      'port': port,
      'username': username,
      'password': password,
      'path': streamPath,
    });
    return CctvTestResult.fromJson((r['data'] as Map?)?.cast<String, dynamic>() ?? {});
  }

  Future<Uint8List> snapshot(String cameraId) {
    return _api.getBytes('${ApiConfig.cctvCameras}/$cameraId/snapshot');
  }
}
