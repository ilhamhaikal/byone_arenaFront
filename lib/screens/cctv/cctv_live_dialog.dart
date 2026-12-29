import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../models/cctv_camera_model.dart';
import '../../services/cctv_service.dart';
import '../../widgets/cctv_snapshot.dart';

/// Tampilan live satu kamera. Memakai stream yang sama dengan grid; yang
/// berbeda hanya frekuensi polling (8 fps vs 2 fps).
class CctvLiveDialog extends StatefulWidget {
  final CctvCameraModel camera;
  final CctvService service;

  const CctvLiveDialog({super.key, required this.camera, required this.service});

  @override
  State<CctvLiveDialog> createState() => _CctvLiveDialogState();
}

class _CctvLiveDialogState extends State<CctvLiveDialog> {
  int _reload = 0;

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final width = math.min(screen.width * 0.92, 780.0);
    final height = math.min(screen.height * 0.88, 900.0);

    return Dialog(
      backgroundColor: kSurface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: kBorderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: width,
        height: height,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
              decoration: const BoxDecoration(
                color: kSecondaryColor,
                border: Border(bottom: BorderSide(color: kBorderColor)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      gradient: kGradientBlue,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(Icons.videocam_rounded,
                        color: Colors.white, size: 18),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.camera.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: kTextPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          [
                            if (widget.camera.location.isNotEmpty)
                              widget.camera.location,
                            widget.camera.endpointLabel,
                          ].join(' • '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: kTextSecondary, fontSize: 10),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Muat ulang',
                    onPressed: () => setState(() => _reload++),
                    icon: const Icon(Icons.refresh_rounded,
                        color: kTextSecondary, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Tutup',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded,
                        color: kTextSecondary, size: 20),
                  ),
                ],
              ),
            ),
            Expanded(
              child: CctvSnapshot(
                key: ValueKey('live-${widget.camera.id}-$_reload'),
                cameraId: widget.camera.id,
                service: widget.service,
                fps: 8,
                cacheWidth: 1280,
                fit: BoxFit.contain,
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: const BoxDecoration(
                color: kSecondaryColor,
                border: Border(top: BorderSide(color: kBorderColor)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.shield_outlined, color: kTextSecondary, size: 13),
                  SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      'Stream ditarik oleh server. Password kamera tidak dikirim '
                      'ke aplikasi. Tekan Muat ulang jika gambar berhenti.',
                      style: TextStyle(color: kTextSecondary, fontSize: 9),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
