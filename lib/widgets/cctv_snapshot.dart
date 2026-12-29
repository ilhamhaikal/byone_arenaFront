import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../services/cctv_service.dart';

/// Menampilkan frame CCTV terbaru dengan polling ringan.
///
/// Server menyimpan frame terakhir per kamera, jadi polling 2 fps untuk grid
/// dan 8 fps untuk fullscreen tidak membuka koneksi RTSP baru.
class CctvSnapshot extends StatefulWidget {
  final String cameraId;
  final CctvService service;
  final int fps;
  final BoxFit fit;
  final int? cacheWidth;
  final bool active;
  final bool showStatus;

  const CctvSnapshot({
    super.key,
    required this.cameraId,
    required this.service,
    this.fps = 2,
    this.fit = BoxFit.contain,
    this.cacheWidth,
    this.active = true,
    this.showStatus = true,
  });

  @override
  State<CctvSnapshot> createState() => CctvSnapshotState();
}

class CctvSnapshotState extends State<CctvSnapshot> {
  Uint8List? _frame;
  String? _error;
  Timer? _timer;
  bool _busy = false;
  int _failures = 0;

  @override
  void initState() {
    super.initState();
    _restart();
  }

  @override
  void didUpdateWidget(covariant CctvSnapshot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cameraId != widget.cameraId ||
        oldWidget.fps != widget.fps ||
        oldWidget.active != widget.active) {
      if (oldWidget.cameraId != widget.cameraId) {
        _frame = null;
        _error = null;
        _failures = 0;
      }
      _restart();
    }
  }

  void _restart() {
    _timer?.cancel();
    _timer = null;
    if (!widget.active) return;
    _fetch();
    final interval = Duration(milliseconds: (1000 / widget.fps.clamp(1, 15)).round());
    _timer = Timer.periodic(interval, (_) => _fetch());
  }

  Future<void> _fetch() async {
    if (!mounted || !widget.active || _busy) return;
    _busy = true;
    try {
      final bytes = await widget.service.snapshot(widget.cameraId);
      if (!mounted) return;
      setState(() {
        _frame = bytes;
        _error = null;
        _failures = 0;
      });
    } catch (e) {
      if (!mounted) return;
      _failures++;
      // Jangan langsung menghapus frame terakhir; gangguan sesaat lebih baik
      // ditampilkan sebagai gambar beku + badge offline.
      if (_failures >= 1) {
        setState(() => _error = e.toString());
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> refresh() async {
    _failures = 0;
    _error = null;
    await _fetch();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(
          child: Icon(Icons.videocam_off_rounded, color: kTextSecondary, size: 32),
        ),
      );
    }

    final frame = _frame;
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (frame != null)
            Image.memory(
              frame,
              fit: widget.fit,
              gaplessPlayback: true,
              cacheWidth: widget.cacheWidth,
              filterQuality: FilterQuality.low,
              errorBuilder: (_, __, ___) => const _Connecting(),
            )
          else if (_error == null)
            const _Connecting()
          else
            _Offline(message: _error!, onRetry: refresh),
          if (widget.showStatus)
            Positioned(
              right: 8,
              top: 8,
              child: _StatusBadge(
                hasFrame: frame != null,
                error: _error,
              ),
            ),
        ],
      ),
    );
  }
}

class _Connecting extends StatelessWidget {
  const _Connecting();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: Colors.black,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: kPrimaryBlue,
              ),
            ),
            SizedBox(height: 8),
            Text('Menghubungkan...',
                style: TextStyle(color: kTextSecondary, fontSize: 11)),
          ],
        ),
      ),
    );
  }
}

class _Offline extends StatelessWidget {
  final String message;
  final Future<void> Function() onRetry;

  const _Offline({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.videocam_off_rounded,
                  color: kErrorColor, size: 30),
              const SizedBox(height: 6),
              const Text('Kamera tidak terhubung',
                  style: TextStyle(
                      color: kTextPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(
                message,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: kTextSecondary, fontSize: 10),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: onRetry,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 28),
                ),
                child: const Text('Coba Lagi', style: TextStyle(fontSize: 11)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final bool hasFrame;
  final String? error;

  const _StatusBadge({required this.hasFrame, required this.error});

  @override
  Widget build(BuildContext context) {
    final Color color;
    final String label;
    if (error != null && hasFrame) {
      color = kWarningColor;
      label = 'TERPUTUS';
    } else if (hasFrame) {
      color = kSuccessColor;
      label = 'LIVE';
    } else if (error != null) {
      color = kErrorColor;
      label = 'OFFLINE';
    } else {
      color = kWarningColor;
      label = 'MENGHUBUNGKAN';
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withAlpha(150),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withAlpha(120)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 8,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }
}
