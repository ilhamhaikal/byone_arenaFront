import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../config/app_theme.dart';
import '../../config/permissions.dart';
import '../../models/console_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/console_provider.dart';
import '../../providers/license_provider.dart';
import '../../providers/stick_price_provider.dart';
import '../../services/admin_event_service.dart';
import '../../services/setup_grace_service.dart';
import 'console_form_dialog.dart';
import 'connect_tv_dialog.dart';
import 'stick_price_dialog.dart';

import '../../utils/app_dialog.dart';

class ConsoleScreen extends StatefulWidget {
  final bool isActive;

  const ConsoleScreen({super.key, this.isActive = true});

  @override
  State<ConsoleScreen> createState() => _ConsoleScreenState();
}

class _ConsoleScreenState extends State<ConsoleScreen> {
  // Filter: 'all' | 'available' | 'in_use' | 'maintenance'
  String _filter = 'all';
  SetupGraceSettings? _grace;
  StreamSubscription<AdminEvent>? _eventSub;
  Timer? _eventDebounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ConsoleProvider>().loadAll();
      context.read<StickPriceProvider>().load();
      _loadGrace();
    });
    // Status konsol berubah karena sesi mulai/selesai di perangkat lain.
    // Dashboard mengirim event push; tidak perlu timer polling.
    _eventSub = AdminEventService.instance.events.listen(_onAdminEvent);
  }

  @override
  void didUpdateWidget(covariant ConsoleScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      final provider = context.read<ConsoleProvider>();
      if (!provider.isLoading) provider.loadAll();
    }
  }

  void _onAdminEvent(AdminEvent event) {
    if (!mounted || !widget.isActive) return;
    if (!event.hasTopic('consoles') && !event.hasTopic('dashboard')) return;
    _eventDebounce?.cancel();
    _eventDebounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted || !widget.isActive) return;
      final provider = context.read<ConsoleProvider>();
      if (!provider.isLoading) provider.loadAll();
    });
  }

  @override
  void dispose() {
    _eventSub?.cancel();
    _eventDebounce?.cancel();
    super.dispose();
  }

  Future<void> _loadGrace() async {
    try {
      final value = await SetupGraceService().get();
      if (mounted) setState(() => _grace = value);
    } catch (_) {
      // biarkan nilai default jika gagal memuat
    }
  }

  List<ConsoleModel> _filtered(List<ConsoleModel> all) {
    if (_filter == 'all') return all;
    return all.where((c) => c.status == _filter).toList();
  }

  Future<void> _editGrace() async {
    var enabled = _grace?.enabled ?? true;
    var minutes = _grace?.minutes ?? 2;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          backgroundColor: kSurface,
          title: const Text('Toleransi Awal Sesi'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Waktu persiapan konsol di awal sesi yang tidak dihitung '
                  'sebagai waktu bermain. Bisa dimatikan atau diatur 0-5 menit.',
                  style: TextStyle(color: kTextSecondary, fontSize: 12),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Aktifkan toleransi',
                      style: TextStyle(fontSize: 13)),
                  value: enabled,
                  onChanged: (v) => setSt(() => enabled = v),
                ),
                DropdownButtonFormField<int>(
                  initialValue: minutes,
                  decoration: const InputDecoration(
                    labelText: 'Durasi toleransi',
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                  items: const [0, 1, 2, 3, 4, 5]
                      .map((m) => DropdownMenuItem(
                            value: m,
                            child:
                                Text(m == 0 ? 'Tanpa toleransi' : '$m menit'),
                          ))
                      .toList(),
                  onChanged:
                      enabled ? (v) => setSt(() => minutes = v ?? 0) : null,
                ),
                const SizedBox(height: 6),
                const Text('Maksimal 5 menit.',
                    style: TextStyle(color: kTextSecondary, fontSize: 10)),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Batal')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
    if (saved != true || !mounted) return;
    try {
      final result = await SetupGraceService()
          .update(enabled: enabled, minutes: minutes.clamp(0, 5));
      if (!mounted) return;
      setState(() => _grace = result);
      await showSuccessDialog('Toleransi awal sesi disimpan: '
          '${result.enabled ? '${result.minutes} menit' : 'nonaktif'}.');
    } catch (e) {
      if (mounted) {
        showErrorDialog(
            'Gagal menyimpan toleransi: ${e.toString().replaceFirst('Exception: ', '')}');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final canManage = canWriteMenu(user, 'console');
    // Membuat konsol berarti menentukan harga awal; backend mewajibkan
    // console.price. Sembunyikan tombol tambah bila izin itu tidak ada.
    final canCreate = canManage && canEditPermission(user, 'console.price');
    final canEditPrice = canEditPermission(user, 'console.price');
    final canDelete = canDeleteMenu(user, 'console');
    final license = context.watch<LicenseProvider>().status;
    final stickPriceProvider = context.watch<StickPriceProvider>();
    final stickPrice = stickPriceProvider.price;
    final stickEnabled = stickPriceProvider.enabled;

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: kSecondaryColor,
        title: const Text('Manajemen Konsol',
            style: TextStyle(color: kTextPrimary, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon:
                const Icon(Icons.cast_connected_rounded, color: kAccentPurple),
            tooltip: 'Hubungkan TV (kode pairing)',
            onPressed: canManage
                ? () => showDialog(
                      context: context,
                      builder: (_) => const ConnectTvDialog(),
                    )
                : null,
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: kTextSecondary),
            onPressed: () => context.read<ConsoleProvider>().loadAll(),
          ),
        ],
      ),
      body: Consumer<ConsoleProvider>(
        builder: (context, provider, _) {
          if (provider.isLoading && provider.consoles.isEmpty) {
            return const Center(
                child: CircularProgressIndicator(color: kPrimaryBlue));
          }
          if (provider.error != null && provider.consoles.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, color: kErrorColor, size: 48),
                  const SizedBox(height: 12),
                  Text(provider.error!,
                      style: const TextStyle(color: kErrorColor)),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: () {
                      provider.clearError();
                      provider.loadAll();
                    },
                    child: const Text('Coba Lagi'),
                  ),
                ],
              ),
            );
          }

          final filtered = _filtered(provider.consoles);

          return Column(
            children: [
              // ─── Status summary bar ──────────────────────────────────────
              _SummaryBar(consoles: provider.consoles),

              // ─── Harga tambah stik (global) ─────────────────────────────
              Container(
                color: kSecondaryColor,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: (stickEnabled ? kSuccessColor : kTextSecondary)
                        .withAlpha(12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                        color: (stickEnabled ? kSuccessColor : kTextSecondary)
                            .withAlpha(50)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.sports_esports_rounded,
                          size: 16,
                          color: stickEnabled ? kSuccessColor : kTextSecondary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Harga tambah stik: '
                          '${stickPrice > 0 ? 'Rp ${NumberFormat('#,###', 'id').format(stickPrice.toInt())}/stik' : 'memuat...'}'
                          ' • ${stickEnabled ? 'Aktif' : 'Nonaktif'}'
                          ' • 2 stik bawaan per konsol',
                          style: const TextStyle(
                              color: kTextPrimary, fontSize: 11),
                        ),
                      ),
                      if (canEditPrice)
                        TextButton.icon(
                          onPressed: () => showStickPriceDialog(context),
                          icon: const Icon(Icons.edit_rounded, size: 14),
                          label: const Text('Ubah',
                              style: TextStyle(fontSize: 11)),
                          style: TextButton.styleFrom(
                            foregroundColor: kSuccessColor,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                    ],
                  ),
                ),
              ),

              // ─── Toleransi awal sesi ─────────────────────────────────────
              Container(
                color: kSecondaryColor,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: (_grace?.enabled ?? true)
                        ? kPrimaryBlue.withAlpha(12)
                        : kTextSecondary.withAlpha(12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                        color: (_grace?.enabled ?? true)
                            ? kPrimaryBlue.withAlpha(50)
                            : kTextSecondary.withAlpha(50)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.timer_outlined,
                          size: 16,
                          color: (_grace?.enabled ?? true)
                              ? kPrimaryBlue
                              : kTextSecondary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Toleransi awal sesi (global): '
                          '${_grace == null ? 'memuat...' : '${_grace!.minutes} menit'}'
                          ' • ${(_grace?.enabled ?? true) ? 'Aktif' : 'Nonaktif'}',
                          style: const TextStyle(
                              color: kTextPrimary, fontSize: 11),
                        ),
                      ),
                      if (canManage)
                        TextButton.icon(
                          onPressed: _editGrace,
                          icon: const Icon(Icons.edit_rounded, size: 14),
                          label: const Text('Ubah',
                              style: TextStyle(fontSize: 11)),
                          style: TextButton.styleFrom(
                            foregroundColor: kPrimaryBlue,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                    ],
                  ),
                ),
              ),

              // ─── Filter chips ────────────────────────────────────────────
              Container(
                color: kSecondaryColor,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _FilterChip(
                          label: 'Semua',
                          value: 'all',
                          current: _filter,
                          onTap: (v) => setState(() => _filter = v)),
                      const SizedBox(width: 8),
                      _FilterChip(
                          label: 'Tersedia',
                          value: 'available',
                          current: _filter,
                          onTap: (v) => setState(() => _filter = v)),
                      const SizedBox(width: 8),
                      _FilterChip(
                          label: 'Dalam Sesi',
                          value: 'in_use',
                          current: _filter,
                          onTap: (v) => setState(() => _filter = v)),
                      const SizedBox(width: 8),
                      _FilterChip(
                          label: 'Maintenance',
                          value: 'maintenance',
                          current: _filter,
                          onTap: (v) => setState(() => _filter = v)),
                    ],
                  ),
                ),
              ),

              // ─── Console list ────────────────────────────────────────────
              Expanded(
                child: filtered.isEmpty
                    ? const Center(
                        child: Text('Tidak ada konsol ditemukan',
                            style: TextStyle(color: kTextSecondary)))
                    : ListView.builder(
                        key: const PageStorageKey('console-list-scroll'),
                        padding: const EdgeInsets.all(12),
                        itemCount: filtered.length,
                        itemBuilder: (_, i) => _ConsoleCard(
                          console: filtered[i],
                          canManage: canManage,
                          canDelete: canDelete,
                          onEdit: () => _openForm(console: filtered[i]),
                          onDelete: () => _confirmDelete(filtered[i]),
                        ),
                      ),
              ),
            ],
          );
        },
      ),
      floatingActionButton: canCreate
          ? FloatingActionButton.extended(
              onPressed: () {
                final status = license;
                if (status != null && !status.canAddUnit) {
                  showErrorDialog(
                    status.message.isNotEmpty
                        ? status.message
                        : 'Batas unit lisensi tercapai '
                            '(${status.unitsUsed}/${status.maxUnits} konsol). '
                            'Upgrade lisensi untuk menambah konsol.',
                  );
                  return;
                }
                _openForm();
              },
              backgroundColor: kPrimaryBlue,
              icon: const Icon(Icons.add),
              label: const Text('Tambah Konsol'),
            )
          : null,
    );
  }

  void _openForm({ConsoleModel? console}) {
    showDialog(
      context: context,
      builder: (_) => ConsoleFormDialog(console: console),
    );
  }

  void _confirmDelete(ConsoleModel console) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Konsol'),
        content: Text(
            'Hapus "${console.name}"? Tindakan ini tidak dapat dibatalkan.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: kErrorColor),
            onPressed: () async {
              Navigator.pop(ctx);
              final ok =
                  await context.read<ConsoleProvider>().delete(console.id);
              if (mounted) {
                if (ok) {
                  showSuccessDialog('Konsol dihapus');
                } else {
                  showErrorDialog('Gagal menghapus');
                }
              }
            },
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
  }
}

// ─── Summary bar ────────────────────────────────────────────────────────────
class _SummaryBar extends StatelessWidget {
  final List<ConsoleModel> consoles;
  const _SummaryBar({required this.consoles});

  @override
  Widget build(BuildContext context) {
    final available = consoles.where((c) => c.isAvailable).length;
    final inUse = consoles.where((c) => c.isInUse).length;
    final maintenance = consoles.where((c) => c.isMaintenance).length;
    final total = consoles.length;

    return Container(
      color: kSecondaryColor,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _StatBadge(label: 'Total', count: total, color: kPrimaryBlue),
            const SizedBox(width: 12),
            _StatBadge(
                label: 'Tersedia', count: available, color: kSuccessColor),
            const SizedBox(width: 12),
            _StatBadge(label: 'Dalam Sesi', count: inUse, color: kWarningColor),
            const SizedBox(width: 12),
            _StatBadge(
                label: 'Maintenance', count: maintenance, color: kErrorColor),
          ],
        ),
      ),
    );
  }
}

class _StatBadge extends StatelessWidget {
  final String label;
  final int count;
  final Color color;
  const _StatBadge(
      {required this.label, required this.count, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withAlpha(60)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$count',
              style: TextStyle(
                  color: color, fontSize: 18, fontWeight: FontWeight.bold)),
          Text(label,
              style: const TextStyle(color: kTextSecondary, fontSize: 11)),
        ],
      ),
    );
  }
}

// ─── Filter chip ─────────────────────────────────────────────────────────────
class _FilterChip extends StatelessWidget {
  final String label;
  final String value;
  final String current;
  final ValueChanged<String> onTap;
  const _FilterChip(
      {required this.label,
      required this.value,
      required this.current,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    final selected = value == current;
    return GestureDetector(
      onTap: () => onTap(value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? kPrimaryBlue.withAlpha(40) : kCardColor,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
              color: selected ? kPrimaryBlue : kBorderColor, width: 1),
        ),
        child: Text(label,
            style: TextStyle(
                color: selected ? kPrimaryBlue : kTextSecondary,
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal)),
      ),
    );
  }
}

// ─── Console card ────────────────────────────────────────────────────────────
class _ConsoleCard extends StatelessWidget {
  final ConsoleModel console;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final bool canManage;
  final bool canDelete;

  const _ConsoleCard(
      {required this.console,
      required this.onEdit,
      required this.onDelete,
      this.canManage = true,
      this.canDelete = true});

  Color get _statusColor {
    switch (console.status) {
      case 'available':
        return kSuccessColor;
      case 'in_use':
        return kWarningColor;
      case 'maintenance':
        return kErrorColor;
      default:
        return kTextSecondary;
    }
  }

  String get _statusLabel {
    switch (console.status) {
      case 'available':
        return 'Tersedia';
      case 'in_use':
        return 'Dalam Sesi';
      case 'maintenance':
        return 'Maintenance';
      default:
        return console.status;
    }
  }

  Color get _typeColor {
    switch (console.consoleType) {
      case 'PS5':
        return kPrimaryBlue;
      case 'PS4':
        return kAccentPurple;
      case 'PS3':
        return kNeonPink;
      case 'AndroidTV':
        return kSuccessColor;
      default:
        return kTextSecondary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final fmt =
        NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: kCardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kBorderColor, width: 0.5),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            // Console type icon
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: _typeColor.withAlpha(25),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _typeColor.withAlpha(60)),
              ),
              child: Center(
                child: Text(console.consoleType,
                    style: TextStyle(
                        color: _typeColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 12)),
              ),
            ),
            const SizedBox(width: 14),

            // Info
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(console.name,
                      style: const TextStyle(
                          color: kTextPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 15)),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _Badge(label: _statusLabel, color: _statusColor),
                      Text(
                          console.pricingTiers.isNotEmpty
                              ? '${console.pricingTiers.length} tier tarif'
                              : '${fmt.format(console.pricePerHour)}/jam',
                          style: const TextStyle(
                              color: kTextSecondary, fontSize: 12)),
                    ],
                  ),
                  if (console.dailyPrice > 0) ...[
                    const SizedBox(height: 2),
                    Text(
                        'Sewa harian: ${fmt.format(console.dailyPrice.toInt())}/hari',
                        style:
                            const TextStyle(color: kPrimaryBlue, fontSize: 10)),
                  ],
                  if (console.pricingTiers.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      console.pricingTiers
                          .take(2)
                          .map((t) => '${t.label}: Rp ${t.price.toInt()}')
                          .join(' | '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          const TextStyle(color: kAccentPurple, fontSize: 10),
                    ),
                  ],
                  if (console.description != null &&
                      console.description!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(console.description!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: kTextSecondary, fontSize: 12)),
                  ],
                  if (console.ipAddress != null &&
                      console.ipAddress!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(Icons.router_outlined,
                            size: 12, color: kTextSecondary),
                        const SizedBox(width: 4),
                        Text(console.ipAddress!,
                            style: const TextStyle(
                                color: kTextSecondary, fontSize: 12)),
                      ],
                    ),
                  ],
                ],
              ),
            ),

            // Actions — hanya admin (harga konsol = data sensitif)
            if (canManage)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.edit_outlined, size: 20),
                    color: kPrimaryBlue,
                    tooltip: 'Edit',
                    onPressed: onEdit,
                  ),
                  if (canDelete)
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 20),
                      color: kErrorColor,
                      tooltip: 'Hapus',
                      onPressed: onDelete,
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String label;
  final Color color;
  const _Badge({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withAlpha(30),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withAlpha(80)),
      ),
      child: Text(label,
          style: TextStyle(
              color: color, fontSize: 11, fontWeight: FontWeight.w600)),
    );
  }
}
