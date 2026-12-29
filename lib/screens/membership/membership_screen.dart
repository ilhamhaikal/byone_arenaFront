import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../config/app_theme.dart';
import '../../config/permissions.dart';
import '../../models/customer_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/membership_settings_provider.dart';
import 'member_form_dialog.dart';

import '../../utils/app_dialog.dart';

class MembershipScreen extends StatefulWidget {
  const MembershipScreen({super.key});
  @override
  State<MembershipScreen> createState() => _MembershipScreenState();
}

class _MembershipScreenState extends State<MembershipScreen> {
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<CustomerProvider>().loadAll();
      context.read<MembershipSettingsProvider>().loadPrice();
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openForm([CustomerModel? customer]) {
    showDialog(
        context: context, builder: (_) => MemberFormDialog(customer: customer));
  }

  Future<void> _editMembershipPrice() async {
    final auth = context.read<AuthProvider>();
    if (!canEditPermission(auth.user, 'member_price')) {
      showWarningDialog(
        'Hanya superadmin atau user dengan izin "Harga Member" '
        'yang dapat mengubah harga.',
      );
      return;
    }

    final settingsP = context.read<MembershipSettingsProvider>();
    final controller = TextEditingController(
      text: settingsP.price > 0 ? settingsP.price.toInt().toString() : '',
    );

    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Harga Membership'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Harga (Rp)',
            prefixIcon: Icon(Icons.monetization_on_outlined),
            helperText: 'Isi 0 untuk membership gratis',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () {
              final raw = controller.text.trim();
              final price = int.tryParse(raw);
              if (price == null || price < 0) {
                showWarningDialog('Masukkan harga yang valid (angka).');
                return;
              }
              Navigator.pop(ctx, price);
            },
            style: ElevatedButton.styleFrom(backgroundColor: kAccentPurple),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );

    // Harga 0 tetap boleh disimpan (mis. untuk sementara menonaktifkan
    // penjualan membership), jadi jangan pakai syarat result > 0.
    if (result != null && mounted) {
      final ok = await settingsP.updatePrice(result.toDouble());
      if (mounted) {
        if (ok) {
          showSuccessDialog('Harga membership diperbarui');
        } else {
          showErrorDialog(settingsP.error ?? 'Gagal update');
        }
      }
    }
  }

  Future<void> _editPointRules() async {
    final auth = context.read<AuthProvider>();
    if (!canEditPermission(auth.user, 'member_points')) {
      showWarningDialog(
        'Hanya superadmin atau user dengan izin "Aturan Poin" '
        'yang dapat mengubah konversi poin.',
      );
      return;
    }

    final settingsP = context.read<MembershipSettingsProvider>();
    final per10kCtrl =
        TextEditingController(text: settingsP.pointsPer10k.toString());
    final minCtrl =
        TextEditingController(text: settingsP.minimumShortfall.toString());
    String? error;

    final result = await showDialog<List<int>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Aturan Poin Paket'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Poin hanya bisa menutup kekurangan harga paket rental, '
                'bukan menambah uang tunai.',
                style: TextStyle(color: kTextSecondary, fontSize: 12),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: per10kCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Poin per Rp10.000',
                  prefixIcon: Icon(Icons.stars_rounded),
                  helperText: 'Contoh: 30 poin = Rp10.000',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: minCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Minimal kekurangan (Rp)',
                  prefixIcon: Icon(Icons.savings_outlined),
                  helperText:
                      'Poin tidak bisa dipakai jika kekurangan Rp3.000 atau kurang',
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: 10),
                Text(error!,
                    style: const TextStyle(color: kErrorColor, fontSize: 12)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () {
                final per10k = int.tryParse(per10kCtrl.text.trim());
                final minShortfall = int.tryParse(minCtrl.text.trim());
                if (per10k == null || per10k < 1 || per10k > 10000) {
                  setDialogState(
                      () => error = 'Poin per Rp10.000 harus 1 - 10.000.');
                  return;
                }
                if (minShortfall == null ||
                    minShortfall < 0 ||
                    minShortfall > 1000000) {
                  setDialogState(() =>
                      error = 'Minimal kekurangan harus 0 - Rp1.000.000.');
                  return;
                }
                Navigator.pop(ctx, [per10k, minShortfall]);
              },
              style: ElevatedButton.styleFrom(backgroundColor: kAccentPurple),
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );

    if (result == null || !mounted) return;
    final ok = await settingsP.updatePointRules(
      pointsPer10k: result[0],
      minimumShortfall: result[1],
    );
    if (!mounted) return;
    if (ok) {
      showSuccessDialog('Aturan poin diperbarui');
    } else {
      showErrorDialog(settingsP.error ?? 'Gagal update aturan poin');
    }
  }

  Future<void> _confirmDelete(CustomerModel customer) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Hapus Pelanggan'),
        content: Text('Hapus pelanggan ${customer.name}?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal')),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: kErrorColor),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      final success =
          await context.read<CustomerProvider>().delete(customer.id);
      if (mounted) {
        if (success) {
          showSuccessDialog('Pelanggan berhasil dihapus');
        } else {
          showErrorDialog('Gagal menghapus');
        }
      }
    }
  }

  Future<void> _editPoints(CustomerModel customer) async {
    final pointsCtrl =
        TextEditingController(text: customer.loyaltyPoints.toString());
    final reasonCtrl = TextEditingController();
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kSurface,
        title: Row(
          children: [
            const Icon(Icons.stars_rounded, color: kNeonPink, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text('Edit Poin — ${customer.name}',
                  style: const TextStyle(fontSize: 16)),
            ),
          ],
        ),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Poin saat ini: ${customer.loyaltyPoints}',
                style: const TextStyle(color: kTextSecondary, fontSize: 12),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: pointsCtrl,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: const TextStyle(color: kTextPrimary),
                decoration: const InputDecoration(
                  labelText: 'Poin Baru',
                  prefixIcon: Icon(Icons.stars_rounded, size: 18),
                  helperText: 'Isi 0 untuk mengosongkan poin',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: reasonCtrl,
                maxLength: 255,
                style: const TextStyle(color: kTextPrimary),
                decoration: const InputDecoration(
                  labelText: 'Alasan (opsional)',
                  prefixIcon: Icon(Icons.notes_rounded, size: 18),
                  helperText: 'Dicatat di riwayat poin member',
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Hanya admin/superadmin yang dapat mengubah poin. '
                'Perubahan langsung tersimpan.',
                style: TextStyle(color: kTextSecondary, fontSize: 10),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () {
              final raw = pointsCtrl.text.trim();
              final value = int.tryParse(raw);
              if (value == null || value < 0) {
                showWarningDialog(
                    'Masukkan jumlah poin yang valid (0 atau lebih).');
                return;
              }
              Navigator.pop(ctx, true);
            },
            style: ElevatedButton.styleFrom(backgroundColor: kAccentPurple),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );

    final points = int.tryParse(pointsCtrl.text.trim());
    final reason = reasonCtrl.text.trim();
    pointsCtrl.dispose();
    reasonCtrl.dispose();
    if (save != true || points == null || !mounted) return;

    final provider = context.read<CustomerProvider>();
    final updated =
        await provider.updatePoints(customer.id, points, reason: reason);
    if (!mounted) return;
    if (updated == null) {
      showErrorDialog(provider.error ?? 'Gagal memperbarui poin');
    } else {
      showSuccessDialog(
        'Poin ${customer.name} diperbarui menjadi ${updated.loyaltyPoints}.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final canEditPrice = canEditPermission(auth.user, 'member_price');
    final canEditPointRules = canEditPermission(auth.user, 'member_points');
    final canWrite = canWriteMenu(auth.user, 'member');
    final canDelete = canDeleteMenu(auth.user, 'member');
    final canEditPoints =
        auth.user?.role == 'admin' || auth.user?.role == 'superadmin';

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0A0F),
        title: const Text('Data Pelanggan'),
        actions: [
          if (canEditPrice)
            IconButton(
              icon: const Icon(Icons.settings_rounded,
                  size: 18, color: kTextSecondary),
              tooltip: 'Setting Harga Member',
              onPressed: _editMembershipPrice,
            ),
          if (canWrite)
            IconButton(
              icon: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  gradient: kGradientBlue,
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: [
                    BoxShadow(color: kPrimaryBlue.withAlpha(80), blurRadius: 8)
                  ],
                ),
                child: const Icon(Icons.person_add_rounded,
                    size: 16, color: Colors.white),
              ),
              tooltip: 'Tambah Pelanggan',
              onPressed: _openForm,
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          // ── Global membership price banner ──
          Consumer<MembershipSettingsProvider>(
            builder: (ctx, p, _) {
              return InkWell(
                onTap: canEditPrice
                    ? _editMembershipPrice
                    : () => showWarningDialog(
                          'Hanya superadmin atau user dengan izin "Harga Member" '
                          'yang dapat mengubah harga.',
                        ),
                child: Container(
                  color: const Color(0xFF0A0A0F),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.card_membership_rounded,
                          size: 16, color: kAccentPurple),
                      const SizedBox(width: 8),
                      const Text('Harga Member:',
                          style:
                              TextStyle(color: kTextSecondary, fontSize: 12)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: p.isLoading
                            ? const Align(
                                alignment: Alignment.centerLeft,
                                child: SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: kAccentPurple),
                                ),
                              )
                            : p.error != null
                                ? Text(
                                    p.error!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        color: kErrorColor, fontSize: 11),
                                  )
                                : Text(
                                    p.price > 0
                                        ? 'Rp ${p.price.toInt()}'
                                        : 'Gratis',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        color: kNeonPink,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700),
                                  ),
                      ),
                      const SizedBox(width: 8),
                      if (p.error != null)
                        GestureDetector(
                          onTap: () => p.loadPrice(),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.refresh_rounded,
                                  size: 16, color: kPrimaryBlue),
                              SizedBox(width: 4),
                              Text('Retry',
                                  style: TextStyle(
                                      color: kPrimaryBlue, fontSize: 11)),
                            ],
                          ),
                        )
                      else if (canEditPrice) ...[
                        const Icon(Icons.edit_rounded,
                            size: 16, color: kTextSecondary),
                        const SizedBox(width: 4),
                        const Text('Edit',
                            style:
                                TextStyle(color: kTextSecondary, fontSize: 11)),
                      ] else
                        const Icon(Icons.lock_outline_rounded,
                            size: 15, color: kTextSecondary),
                    ],
                  ),
                ),
              );
            },
          ),
          // ── Aturan poin paket ──
          Consumer<MembershipSettingsProvider>(
            builder: (ctx, p, _) {
              final fmt = NumberFormat('#,###', 'id');
              return InkWell(
                onTap: canEditPointRules
                    ? _editPointRules
                    : () => showWarningDialog(
                          'Hanya superadmin atau user dengan izin "Aturan Poin" '
                          'yang dapat mengubah konversi poin.',
                        ),
                child: Container(
                  color: const Color(0xFF0A0A0F),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Row(
                    children: [
                      const Icon(Icons.stars_rounded,
                          size: 16, color: kAccentPurple),
                      const SizedBox(width: 8),
                      const Text('Aturan Poin:',
                          style:
                              TextStyle(color: kTextSecondary, fontSize: 12)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          p.isLoading
                              ? 'Memuat...'
                              : '${p.pointsPer10k} poin = Rp10.000 • '
                                  'min. kurang Rp${fmt.format(p.minimumShortfall)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: kNeonPink,
                              fontSize: 12,
                              fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (canEditPointRules)
                        const Icon(Icons.edit_rounded,
                            size: 15, color: kTextSecondary)
                      else
                        const Icon(Icons.lock_outline_rounded,
                            size: 15, color: kTextSecondary),
                    ],
                  ),
                ),
              );
            },
          ),
          // ── Search ──
          Container(
            color: const Color(0xFF0A0A0F),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: TextField(
              controller: _searchCtrl,
              style: const TextStyle(color: kTextPrimary, fontSize: 14),
              decoration: InputDecoration(
                hintText: 'Cari nama, nomor HP, atau email...',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded,
                            size: 18, color: kTextSecondary),
                        onPressed: () {
                          _searchCtrl.clear();
                          context.read<CustomerProvider>().setSearch('');
                        },
                      )
                    : null,
                isDense: true,
              ),
              onChanged: (v) => context.read<CustomerProvider>().setSearch(v),
            ),
          ),
          const Divider(height: 1, color: kBorderColor),
          // ── List ──
          Expanded(
            child: Consumer<CustomerProvider>(
              builder: (context, p, _) {
                if (p.isLoading && p.customers.isEmpty) {
                  return const Center(
                      child: CircularProgressIndicator(color: kPrimaryBlue));
                }
                if (p.customers.isEmpty) {
                  return const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.people_outline_rounded,
                            size: 56, color: kTextSecondary),
                        SizedBox(height: 16),
                        Text('Belum ada pelanggan',
                            style: TextStyle(
                                color: kTextPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w500)),
                        SizedBox(height: 6),
                        Text('Tambahkan pelanggan baru untuk memulai',
                            style:
                                TextStyle(color: kTextSecondary, fontSize: 13)),
                      ],
                    ),
                  );
                }
                return RefreshIndicator(
                  color: kPrimaryBlue,
                  backgroundColor: kSurface,
                  onRefresh: p.loadAll,
                  child: ListView.builder(
                    key: const PageStorageKey('membership-list-scroll'),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                    itemCount: p.customers.length,
                    itemBuilder: (ctx, i) => _CustomerCard(
                      customer: p.customers[i],
                      onEdit: canWrite ? () => _openForm(p.customers[i]) : null,
                      onEditPoints: canEditPoints && p.customers[i].isMember
                          ? () => _editPoints(p.customers[i])
                          : null,
                      onDelete: canDelete
                          ? () => _confirmDelete(p.customers[i])
                          : null,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CustomerCard extends StatelessWidget {
  final CustomerModel customer;
  final VoidCallback? onEdit;
  final VoidCallback? onEditPoints;
  final VoidCallback? onDelete;

  const _CustomerCard({
    required this.customer,
    required this.onEdit,
    this.onEditPoints,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: kCardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kBorderColor, width: 0.5),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(13.5),
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: Container(width: 3, color: kPrimaryBlue),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      gradient: kGradientBlue,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                            color: kPrimaryBlue.withAlpha(80), blurRadius: 8)
                      ],
                    ),
                    child: Center(
                      child: Text(
                        customer.name.isNotEmpty
                            ? customer.name[0].toUpperCase()
                            : '?',
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 18),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(customer.name,
                                  style: const TextStyle(
                                      color: kTextPrimary,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14)),
                            ),
                            if (customer.isMember) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  gradient: kGradientPurple,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Text(
                                  'MEMBER',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 9,
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(customer.phone,
                            style: const TextStyle(
                                color: kTextSecondary, fontSize: 12)),
                        if (customer.email != null &&
                            customer.email!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(customer.email!,
                              style: const TextStyle(
                                  color: kTextSecondary, fontSize: 11)),
                        ],
                        if (customer.isMember &&
                            customer.membershipPrice != null) ...[
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              const Icon(Icons.card_membership_rounded,
                                  size: 12, color: kAccentPurple),
                              const SizedBox(width: 4),
                              Text(
                                'Harga: Rp ${customer.membershipPrice?.toInt() ?? 0}',
                                style: const TextStyle(
                                    color: kAccentPurple,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w500),
                              ),
                            ],
                          ),
                        ],
                        // Bank Waktu & Poin — SELALU tampil untuk setiap member,
                        // termasuk saat saldo/poin masih kosong (0).
                        if (customer.isMember) ...[
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 8,
                            runSpacing: 3,
                            children: [
                              _MemberStatChip(
                                icon: Icons.access_time_rounded,
                                text: customer.timeBalanceMinutes > 0
                                    ? 'Bank: ${customer.timeBalanceMinutes} mnt'
                                    : 'Bank: kosong',
                                color: customer.timeBalanceMinutes > 0
                                    ? kAccentPurple
                                    : kTextSecondary,
                              ),
                              _MemberStatChip(
                                icon: Icons.stars_rounded,
                                text: '${customer.loyaltyPoints} poin',
                                color: customer.loyaltyPoints > 0
                                    ? kNeonPink
                                    : kTextSecondary,
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (onEdit != null ||
                      onEditPoints != null ||
                      onDelete != null)
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.more_vert_rounded,
                          color: kTextSecondary, size: 20),
                      onSelected: (v) {
                        if (v == 'edit') onEdit?.call();
                        if (v == 'points') onEditPoints?.call();
                        if (v == 'delete') onDelete?.call();
                      },
                      itemBuilder: (_) => [
                        if (onEdit != null)
                          const PopupMenuItem(
                              value: 'edit',
                              child: Row(children: [
                                Icon(Icons.edit_outlined,
                                    size: 16, color: kPrimaryBlue),
                                SizedBox(width: 8),
                                Text('Edit'),
                              ])),
                        if (onEditPoints != null)
                          const PopupMenuItem(
                              value: 'points',
                              child: Row(children: [
                                Icon(Icons.stars_rounded,
                                    size: 16, color: kNeonPink),
                                SizedBox(width: 8),
                                Text('Edit Poin',
                                    style: TextStyle(color: kNeonPink)),
                              ])),
                        if (onDelete != null)
                          const PopupMenuItem(
                              value: 'delete',
                              child: Row(children: [
                                Icon(Icons.delete_outline_rounded,
                                    size: 16, color: kErrorColor),
                                SizedBox(width: 8),
                                Text('Hapus',
                                    style: TextStyle(color: kErrorColor)),
                              ])),
                      ],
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

/// Chip kecil untuk menampilkan poin / bank waktu member.
/// Warna [color] dipakai untuk teks & ikon; saat saldo kosong dipakai warna
/// redup agar tetap terbaca tetapi tidak terlihat "aktif".
class _MemberStatChip extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;

  const _MemberStatChip({
    required this.icon,
    required this.text,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 11, color: color),
        const SizedBox(width: 3),
        Text(
          text,
          style: TextStyle(
              color: color, fontSize: 10, fontWeight: FontWeight.w500),
        ),
      ],
    );
  }
}
