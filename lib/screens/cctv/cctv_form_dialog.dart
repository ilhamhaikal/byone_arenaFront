import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/app_theme.dart';
import '../../models/cctv_camera_model.dart';
import '../../services/cctv_service.dart';
import '../../utils/responsive.dart';

/// Form tambah/ubah kamera CCTV. Default nilai sudah disiapkan untuk kamera
/// Yoosee (admin / 554 / onvif1), sehingga pengguna cukup mengisi IP + password.
class CctvFormDialog extends StatefulWidget {
  final CctvCameraModel? camera;
  final CctvService service;

  const CctvFormDialog({super.key, this.camera, required this.service});

  @override
  State<CctvFormDialog> createState() => _CctvFormDialogState();
}

class _CctvFormDialogState extends State<CctvFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _locationCtrl = TextEditingController();
  final _hostCtrl = TextEditingController();
  final _portCtrl = TextEditingController(text: '554');
  final _usernameCtrl = TextEditingController(text: 'admin');
  final _passwordCtrl = TextEditingController();
  final _pathCtrl = TextEditingController(text: '/onvif1');

  bool _enabled = true;
  bool _obscurePassword = true;
  bool _saving = false;
  bool _testing = false;
  String? _error;
  CctvTestResult? _testResult;

  bool get _isEdit => widget.camera != null;

  @override
  void initState() {
    super.initState();
    final c = widget.camera;
    if (c != null) {
      _nameCtrl.text = c.name;
      _locationCtrl.text = c.location;
      _hostCtrl.text = c.host;
      _portCtrl.text = c.port.toString();
      _usernameCtrl.text = c.username;
      _pathCtrl.text = c.streamPath;
      _enabled = c.enabled;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _locationCtrl.dispose();
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    _pathCtrl.dispose();
    super.dispose();
  }

  int? get _port => int.tryParse(_portCtrl.text.trim());

  String get _path {
    var p = _pathCtrl.text.trim();
    if (p.isEmpty) p = '/onvif1';
    if (!p.startsWith('/')) p = '/$p';
    return p;
  }

  Future<void> _testConnection() async {
    final host = _hostCtrl.text.trim();
    final port = _port;
    if (host.isEmpty) {
      setState(() => _error = 'Isi IP/host kamera terlebih dahulu');
      return;
    }
    if (host.contains('://') || host.contains('/')) {
      setState(() => _error = 'Masukkan IP/host saja, tanpa rtsp:// atau path');
      return;
    }
    if (port == null || port < 1 || port > 65535) {
      setState(() => _error = 'Port harus 1-65535');
      return;
    }
    setState(() {
      _testing = true;
      _error = null;
      _testResult = null;
    });
    try {
      final result = await widget.service.test(
        cameraId: widget.camera?.id,
        host: host,
        port: port,
        username: _usernameCtrl.text.trim(),
        password: _passwordCtrl.text,
        streamPath: _path,
      );
      if (!mounted) return;
      setState(() => _testResult = result);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final port = _port!;
    final now = CctvCameraModel(
      id: widget.camera?.id ?? '',
      name: _nameCtrl.text.trim(),
      location: _locationCtrl.text.trim(),
      host: _hostCtrl.text.trim(),
      port: port,
      username: _usernameCtrl.text.trim(),
      hasPassword: widget.camera?.hasPassword == true ||
          _passwordCtrl.text.isNotEmpty,
      streamPath: _path,
      enabled: _enabled,
      sortOrder: widget.camera?.sortOrder ?? 0,
    );

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_isEdit) {
        await widget.service.update(now, _passwordCtrl.text);
      } else {
        await widget.service.create(now, _passwordCtrl.text);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.9;
    final width = Responsive.dialogWidth(context, max: 600, inset: 32);

    return Dialog(
      backgroundColor: kSurface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: kBorderColor),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width, maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      gradient: kGradientBlue,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.videocam_rounded,
                        color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isEdit ? 'Ubah Kamera CCTV' : 'Tambah Kamera CCTV',
                          style: const TextStyle(
                            color: kTextPrimary,
                            fontWeight: FontWeight.w600,
                            fontSize: 16,
                          ),
                        ),
                        const Text(
                          'Kamera harus berada di jaringan yang sama dengan server',
                          style: TextStyle(color: kTextSecondary, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tutup',
                    onPressed: _saving ? null : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, color: kTextSecondary),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: kBorderColor),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _label('Nama Kamera'),
                      TextFormField(
                        controller: _nameCtrl,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          hintText: 'Contoh: Kamera Depan',
                          prefixIcon: Icon(Icons.label_outline_rounded, size: 19),
                        ),
                        validator: (v) {
                          if (v == null || v.trim().length < 2) {
                            return 'Nama minimal 2 karakter';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      _label('Lokasi (opsional)'),
                      TextFormField(
                        controller: _locationCtrl,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          hintText: 'Contoh: Area Parkir / Kasir',
                          prefixIcon: Icon(Icons.place_outlined, size: 19),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _label('IP / Host'),
                                TextFormField(
                                  controller: _hostCtrl,
                                  keyboardType: TextInputType.url,
                                  textInputAction: TextInputAction.next,
                                  decoration: const InputDecoration(
                                    hintText: '192.168.100.64',
                                    prefixIcon: Icon(Icons.lan_outlined, size: 19),
                                  ),
                                  validator: (v) {
                                    final s = v?.trim() ?? '';
                                    if (s.isEmpty) return 'IP/host wajib diisi';
                                    if (s.contains('://') || s.contains('/')) {
                                      return 'Tanpa rtsp:// atau path';
                                    }
                                    return null;
                                  },
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 108,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _label('Port'),
                                TextFormField(
                                  controller: _portCtrl,
                                  keyboardType: TextInputType.number,
                                  textInputAction: TextInputAction.next,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly
                                  ],
                                  decoration: const InputDecoration(
                                    hintText: '554',
                                  ),
                                  validator: (v) {
                                    final p = int.tryParse(v?.trim() ?? '');
                                    if (p == null || p < 1 || p > 65535) {
                                      return '1-65535';
                                    }
                                    return null;
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final userField = Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _label('Username perangkat'),
                              TextFormField(
                                controller: _usernameCtrl,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  hintText: 'admin',
                                  prefixIcon:
                                      Icon(Icons.person_outline, size: 19),
                                ),
                              ),
                            ],
                          );
                          final passwordField = Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _label('Password perangkat'),
                              TextFormField(
                                controller: _passwordCtrl,
                                obscureText: _obscurePassword,
                                textInputAction: TextInputAction.next,
                                decoration: InputDecoration(
                                  hintText: _isEdit
                                      ? 'Kosongkan jika tidak diubah'
                                      : 'Password kamera',
                                  prefixIcon: const Icon(
                                      Icons.lock_outline_rounded,
                                      size: 19),
                                  suffixIcon: IconButton(
                                    tooltip: _obscurePassword
                                        ? 'Lihat password'
                                        : 'Sembunyikan password',
                                    icon: Icon(
                                      _obscurePassword
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                      size: 19,
                                      color: kTextSecondary,
                                    ),
                                    onPressed: () => setState(() =>
                                        _obscurePassword = !_obscurePassword),
                                  ),
                                ),
                              ),
                            ],
                          );
                          if (constraints.maxWidth < 460) {
                            return Column(
                              children: [
                                userField,
                                const SizedBox(height: 12),
                                passwordField,
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: userField),
                              const SizedBox(width: 10),
                              Expanded(child: passwordField),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Gunakan password perangkat kamera (bukan akun aplikasi '
                        'Yoosee). Password disimpan terenkripsi di server.',
                        style: TextStyle(color: kTextSecondary, fontSize: 10),
                      ),
                      const SizedBox(height: 12),
                      _label('Path stream'),
                      TextFormField(
                        controller: _pathCtrl,
                        textInputAction: TextInputAction.done,
                        decoration: const InputDecoration(
                          hintText: '/onvif1',
                          prefixIcon: Icon(Icons.link_rounded, size: 19),
                        ),
                        validator: (v) {
                          if ((v ?? '').trim().isEmpty) return 'Path wajib diisi';
                          return null;
                        },
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Yoosee: /onvif1  •  Hikvision: /Streaming/Channels/101  •  '
                        'Dahua: /cam/realmonitor?channel=1&subtype=0',
                        style: TextStyle(color: kTextSecondary, fontSize: 10),
                      ),
                      const SizedBox(height: 10),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Aktif',
                            style: TextStyle(
                                color: kTextPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w500)),
                        subtitle: const Text(
                          'Kamera nonaktif tidak dihubungi dan tidak tampil live.',
                          style: TextStyle(color: kTextSecondary, fontSize: 10),
                        ),
                        value: _enabled,
                        onChanged: (v) => setState(() => _enabled = v),
                      ),
                      if (_testResult != null) ...[
                        const SizedBox(height: 8),
                        _TestResultBox(result: _testResult!),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: kErrorColor.withAlpha(20),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: kErrorColor.withAlpha(80)),
                          ),
                          child: Text(
                            _error!,
                            style: const TextStyle(
                                color: kErrorColor, fontSize: 11),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const Divider(height: 1, color: kBorderColor),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _testing || _saving ? null : _testConnection,
                    icon: _testing
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: kTextSecondary))
                        : const Icon(Icons.wifi_tethering_rounded, size: 17),
                    label: Text(_testing ? 'Menguji...' : 'Tes Koneksi'),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: _saving ? null : () => Navigator.of(context).pop(),
                    child: const Text('Batal'),
                  ),
                  const SizedBox(width: 6),
                  ElevatedButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.save_rounded, size: 17),
                    label: Text(_saving ? 'Menyimpan...' : 'Simpan'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _label(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: const TextStyle(
          color: kTextSecondary,
          fontSize: 11,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

class _TestResultBox extends StatelessWidget {
  final CctvTestResult result;

  const _TestResultBox({required this.result});

  @override
  Widget build(BuildContext context) {
    final color = result.ok ? kSuccessColor : kErrorColor;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withAlpha(20),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withAlpha(80)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(result.ok ? Icons.check_circle_rounded : Icons.error_outline_rounded,
              color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              result.message,
              style: TextStyle(color: color, fontSize: 11, height: 1.3),
            ),
          ),
        ],
      ),
    );
  }
}
