import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_theme.dart';
import '../../config/permissions.dart';
import '../../models/cctv_camera_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/admin_event_service.dart';
import '../../services/cctv_service.dart';
import '../../utils/app_dialog.dart';
import '../../utils/responsive.dart';
import '../../widgets/cctv_snapshot.dart';
import 'cctv_form_dialog.dart';
import 'cctv_live_dialog.dart';

/// Menu monitoring CCTV. Hanya aktif saat halaman dipilih agar grid tidak
/// melakukan polling saat pengguna berada di menu lain.
class CctvScreen extends StatefulWidget {
  final bool isActive;

  const CctvScreen({super.key, this.isActive = true});

  @override
  State<CctvScreen> createState() => _CctvScreenState();
}

class _CctvScreenState extends State<CctvScreen> {
  final CctvService _service = CctvService();
  List<CctvCameraModel> _cameras = [];
  bool _loading = false;
  String? _error;
  bool _hasLoaded = false;
  StreamSubscription<AdminEvent>? _eventSub;
  Timer? _eventDebounce;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) _load();
    _eventSub = AdminEventService.instance.events.listen(_onAdminEvent);
  }

  void _onAdminEvent(AdminEvent event) {
    if (!mounted || !widget.isActive) return;
    if (!event.hasTopic('cctv')) return;
    _eventDebounce?.cancel();
    _eventDebounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted && widget.isActive) _load();
    });
  }

  @override
  void didUpdateWidget(covariant CctvScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final cameras = await _service.list();
      if (!mounted) return;
      setState(() {
        _cameras = cameras;
        _hasLoaded = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
      if (_cameras.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal memuat CCTV: ${e.toString()}'),
            backgroundColor: kErrorColor,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openForm([CctvCameraModel? camera]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => CctvFormDialog(camera: camera, service: _service),
    );
    if (saved == true && mounted) {
      await _load();
      if (mounted) {
        showSuccessDialog(camera == null
            ? 'Kamera CCTV ditambahkan'
            : 'Kamera CCTV diperbarui');
      }
    }
  }

  Future<void> _delete(CctvCameraModel camera) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kSurface,
        title: const Text('Hapus Kamera CCTV'),
        content: Text(
          'Hapus "${camera.name}"? Kamera tidak akan dimonitor lagi. '
          'Pengaturan kamera di perangkat tidak berubah.',
          style: const TextStyle(color: kTextSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: kErrorColor),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _service.delete(camera.id);
      if (!mounted) return;
      await _load();
      if (mounted) showSuccessDialog('Kamera CCTV dihapus');
    } catch (e) {
      if (mounted) showErrorDialog(e.toString());
    }
  }

  void _openLive(CctvCameraModel camera) {
    if (!camera.enabled) {
      showWarningDialog(
          'Kamera "${camera.name}" sedang dinonaktifkan. Aktifkan lewat menu Ubah.');
      return;
    }
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withAlpha(200),
      builder: (_) => CctvLiveDialog(camera: camera, service: _service),
    );
  }

  void _showHelp() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kSurface,
        title: const Row(
          children: [
            Icon(Icons.info_outline_rounded, color: kPrimaryBlue),
            SizedBox(width: 8),
            Text('Tentang CCTV'),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _HelpLine(
                icon: Icons.lan_outlined,
                text: 'Kamera harus berada di jaringan yang sama dengan server. '
                    'Server yang menarik stream, bukan aplikasi.',
              ),
              _HelpLine(
                icon: Icons.key_outlined,
                text: 'Gunakan password perangkat kamera, bukan akun aplikasi '
                    'Yoosee. Password disimpan terenkripsi dan tidak dikirim ke aplikasi.',
              ),
              _HelpLine(
                icon: Icons.link_rounded,
                text: 'Path Yoosee biasanya /onvif1. Hikvision '
                    '/Streaming/Channels/101, Dahua '
                    '/cam/realmonitor?channel=1&subtype=0.',
              ),
              _HelpLine(
                icon: Icons.speed_rounded,
                text: 'Satu kamera memakai satu sesi RTSP. Grid dan fullscreen '
                    'membaca frame yang sama agar kamera tidak kehabisan koneksi.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Mengerti')),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _eventSub?.cancel();
    _eventDebounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final canWrite = canWriteMenu(user, 'cctv');
    final canDelete = canDeleteMenu(user, 'cctv');

    if (!widget.isActive) return const SizedBox.shrink();

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: kSecondaryColor,
        titleSpacing: 44,
        title: const Text('CCTV',
            style: TextStyle(color: kTextPrimary, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            tooltip: 'Tentang CCTV',
            icon: const Icon(Icons.info_outline_rounded, color: kTextSecondary),
            onPressed: _showHelp,
          ),
          IconButton(
            tooltip: 'Muat ulang daftar',
            icon: const Icon(Icons.refresh_rounded, color: kTextSecondary),
            onPressed: _loading ? null : _load,
          ),
          if (canWrite)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: IconButton(
                tooltip: 'Tambah Kamera',
                icon: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    gradient: kGradientBlue,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.add_rounded,
                      size: 16, color: Colors.white),
                ),
                onPressed: () => _openForm(),
              ),
            ),
        ],
      ),
      floatingActionButton: canWrite
          ? FloatingActionButton.extended(
              onPressed: () => _openForm(),
              backgroundColor: kPrimaryBlue,
              icon: const Icon(Icons.videocam_rounded),
              label: const Text('Tambah Kamera'),
            )
          : null,
      body: _buildBody(canWrite, canDelete),
    );
  }

  Widget _buildBody(bool canWrite, bool canDelete) {
    if (_error != null && _cameras.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: kErrorColor, size: 48),
              const SizedBox(height: 12),
              Text(_error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: kTextSecondary)),
              const SizedBox(height: 16),
              ElevatedButton(
                  onPressed: _load, child: const Text('Coba Lagi')),
            ],
          ),
        ),
      );
    }
    if ((_loading || !_hasLoaded) && _cameras.isEmpty) {
      return const Center(child: CircularProgressIndicator(color: kPrimaryBlue));
    }
    if (_hasLoaded && _cameras.isEmpty) {
      return _EmptyCctv(canWrite: canWrite, onAdd: () => _openForm());
    }

    final active = _cameras.where((c) => c.enabled).length;
    final wide = MediaQuery.sizeOf(context).width >= 760;

    return Column(
      children: [
        Padding(
          padding: Responsive.pagePadding(context).copyWith(bottom: 0),
          child: Row(
            children: [
              _CountChip(
                icon: Icons.videocam_outlined,
                text: '${_cameras.length} kamera',
                color: kPrimaryBlue,
              ),
              const SizedBox(width: 8),
              _CountChip(
                icon: Icons.sensors_rounded,
                text: '$active aktif',
                color: kSuccessColor,
              ),
              const Spacer(),
              if (wide)
                const Text(
                  'Klik kamera untuk memperbesar',
                  style: TextStyle(color: kTextSecondary, fontSize: 11),
                ),
            ],
          ),
        ),
        Expanded(
          child: _cameras.length == 1
              ? _buildSingle(_cameras.first, canWrite, canDelete)
              : _buildGrid(canWrite, canDelete),
        ),
      ],
    );
  }

  Widget _buildSingle(
      CctvCameraModel camera, bool canWrite, bool canDelete) {
    return RefreshIndicator(
      color: kPrimaryBlue,
      onRefresh: _load,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: AspectRatio(
              aspectRatio: 1.3,
              child: _CameraCard(
                camera: camera,
                service: _service,
                canWrite: canWrite,
                canDelete: canDelete,
                onOpen: () => _openLive(camera),
                onEdit: () => _openForm(camera),
                onDelete: () => _delete(camera),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGrid(bool canWrite, bool canDelete) {
    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 1180 ? 3 : (width >= 760 ? 2 : 1);
    return RefreshIndicator(
      color: kPrimaryBlue,
      onRefresh: _load,
      child: GridView.builder(
        key: const PageStorageKey('cctv-grid-scroll'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        itemCount: _cameras.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: 14,
          mainAxisSpacing: 14,
          childAspectRatio: 1.38,
        ),
        itemBuilder: (_, i) {
          final camera = _cameras[i];
          return _CameraCard(
            camera: camera,
            service: _service,
            canWrite: canWrite,
            canDelete: canDelete,
            onOpen: () => _openLive(camera),
            onEdit: () => _openForm(camera),
            onDelete: () => _delete(camera),
          );
        },
      ),
    );
  }
}

class _CameraCard extends StatelessWidget {
  final CctvCameraModel camera;
  final CctvService service;
  final bool canWrite;
  final bool canDelete;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _CameraCard({
    required this.camera,
    required this.service,
    required this.canWrite,
    required this.canDelete,
    required this.onOpen,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: kCardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: camera.enabled ? kBorderColor : kBorderColor.withAlpha(90),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onOpen,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: camera.enabled
                    ? CctvSnapshot(
                        cameraId: camera.id,
                        service: service,
                        fps: 2,
                        cacheWidth: 640,
                        fit: BoxFit.contain,
                      )
                    : const _DisabledPreview(),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 9, 4, 9),
                decoration: const BoxDecoration(
                  color: kSecondaryColor,
                  border: Border(top: BorderSide(color: kBorderColor)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  camera.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: kTextPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (!camera.enabled) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: kTextSecondary.withAlpha(30),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: const Text('NONAKTIF',
                                      style: TextStyle(
                                          color: kTextSecondary,
                                          fontSize: 8,
                                          fontWeight: FontWeight.w700)),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 1),
                          Text(
                            [
                              if (camera.location.isNotEmpty) camera.location,
                              camera.endpointLabel,
                            ].join(' • '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: kTextSecondary, fontSize: 10),
                          ),
                        ],
                      ),
                    ),
                    if (canWrite || canDelete)
                      PopupMenuButton<String>(
                        tooltip: 'Menu kamera',
                        color: kSurface,
                        icon: const Icon(Icons.more_vert_rounded,
                            color: kTextSecondary, size: 20),
                        onSelected: (value) {
                          if (value == 'edit') onEdit();
                          if (value == 'delete') onDelete();
                        },
                        itemBuilder: (_) => [
                          if (canWrite)
                            const PopupMenuItem(
                              value: 'edit',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.edit_outlined,
                                    size: 18, color: kTextSecondary),
                                title: Text('Ubah',
                                    style: TextStyle(fontSize: 13)),
                              ),
                            ),
                          if (canDelete)
                            const PopupMenuItem(
                              value: 'delete',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.delete_outline,
                                    size: 18, color: kErrorColor),
                                title: Text('Hapus',
                                    style: TextStyle(
                                        fontSize: 13, color: kErrorColor)),
                              ),
                            ),
                        ],
                      )
                    else
                      const Icon(Icons.chevron_right_rounded,
                          color: kTextSecondary, size: 20),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DisabledPreview extends StatelessWidget {
  const _DisabledPreview();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: Colors.black,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.videocam_off_rounded, color: kTextSecondary, size: 34),
            SizedBox(height: 6),
            Text('Kamera dinonaktifkan',
                style: TextStyle(color: kTextSecondary, fontSize: 11)),
          ],
        ),
      ),
    );
  }
}

class _EmptyCctv extends StatelessWidget {
  final bool canWrite;
  final VoidCallback onAdd;

  const _EmptyCctv({required this.canWrite, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: kPrimaryBlue.withAlpha(18),
                shape: BoxShape.circle,
                border: Border.all(color: kPrimaryBlue.withAlpha(50)),
              ),
              child: const Icon(Icons.videocam_outlined,
                  color: kPrimaryBlue, size: 42),
            ),
            const SizedBox(height: 16),
            const Text('Belum ada kamera CCTV',
                style: TextStyle(
                    color: kTextPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            const Text(
              'Tambahkan kamera IP yang berada di jaringan yang sama dengan server.',
              textAlign: TextAlign.center,
              style: TextStyle(color: kTextSecondary, fontSize: 12),
            ),
            if (canWrite) ...[
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: onAdd,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Tambah Kamera'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;

  const _CountChip({
    required this.icon,
    required this.text,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withAlpha(16),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withAlpha(50)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 13),
          const SizedBox(width: 4),
          Text(text,
              style: TextStyle(
                  color: color, fontSize: 10, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _HelpLine extends StatelessWidget {
  final IconData icon;
  final String text;

  const _HelpLine({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: kPrimaryBlue, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text,
                style: const TextStyle(
                    color: kTextSecondary, fontSize: 12, height: 1.4)),
          ),
        ],
      ),
    );
  }
}
