import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../config/app_theme.dart';
import '../../config/permissions.dart';
import '../../models/cash_deposit_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/deposit_provider.dart';
import '../../utils/app_dialog.dart';

class DepositScreen extends StatefulWidget {
  const DepositScreen({super.key});

  @override
  State<DepositScreen> createState() => _DepositScreenState();
}

class _DepositScreenState extends State<DepositScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;
  late DateTime _start;
  late DateTime _end;
  // True kalau admin sudah memilih tanggal sendiri. Kalau false, rentang
  // default otomatis mengikuti hari ini (mencegah tanggal basi saat app
  // dibiarkan terbuka melewati tengah malam).
  bool _manualRange = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _end = DateTime(now.year, now.month, now.day);
    _start = _end.subtract(const Duration(days: 6));
    _tab = TabController(length: 2, vsync: this);
    _tab.addListener(_onTabChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _tab.removeListener(_onTabChanged);
    _tab.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (!_tab.indexIsChanging) setState(() {});
  }

  String get _type => _tab.index == 0 ? 'rental' : 'food';

  Future<void> _load() async {
    final user = context.read<AuthProvider>().user;
    if (user == null) return;
    if (!_manualRange) {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      if (_end.isBefore(today)) {
        _end = today;
        _start = today.subtract(const Duration(days: 6));
      }
    }
    await context.read<DepositProvider>().load(
          isAdmin: user.role != 'kasir',
          isCashier: user.role == 'kasir',
          start: _start,
          end: _end,
        );
  }

  Future<void> _pickDate({required bool isEnd}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isEnd ? _end : _start,
      firstDate: DateTime(2024),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked == null) return;
    setState(() {
      _manualRange = true;
      if (isEnd) {
        _end = DateTime(picked.year, picked.month, picked.day);
        if (_start.isAfter(_end)) _start = _end;
      } else {
        _start = DateTime(picked.year, picked.month, picked.day);
        if (_end.isBefore(_start)) _end = _start;
      }
    });
    await _load();
  }

  Future<void> _createDeposit(String type) async {
    final provider = context.read<DepositProvider>();
    final summary = provider.summary(type);
    if (summary == null || !summary.canCreate) return;
    final notes = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(type == 'food' ? 'Setor Makanan/Minuman' : 'Setor Rental'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Nominal dihitung otomatis oleh sistem.',
                style: TextStyle(color: kTextSecondary, fontSize: 12)),
            const SizedBox(height: 10),
            Text(_rupiah(summary.outstanding),
                style: const TextStyle(
                    color: kSuccessColor,
                    fontSize: 26,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TextField(
              controller: notes,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Catatan (opsional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Buat Setoran')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final success = await provider.create(
      type: type,
      date: _end,
      start: _start,
      end: _end,
      notes: notes.text.trim(),
    );
    if (!mounted) return;
    if (success) {
      await _load();
      if (mounted) showSuccessDialog('Setoran dibuat dan menunggu konfirmasi.');
    } else {
      showErrorDialog(provider.error ?? 'Gagal membuat setoran.');
    }
  }

  Future<void> _confirm(CashDepositModel row) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Konfirmasi Setoran'),
        content: Text(
            'Konfirmasi setoran ${_rupiah(row.systemAmount)} dari ${row.fromName}?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Konfirmasi')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final provider = context.read<DepositProvider>();
    final success = await provider.confirm(row.id);
    if (!mounted) return;
    if (success) {
      await _load();
      if (mounted) showSuccessDialog('Setoran dikonfirmasi.');
    } else {
      showErrorDialog(provider.error ?? 'Gagal mengonfirmasi setoran.');
    }
  }

  Future<void> _reject(CashDepositModel row) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tolak Setoran'),
        content: TextField(
          controller: reason,
          maxLines: 2,
          decoration: const InputDecoration(
              labelText: 'Alasan penolakan', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal')),
          ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: kErrorColor),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Tolak')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final provider = context.read<DepositProvider>();
    final success = await provider.reject(row.id, reason.text.trim());
    if (!mounted) return;
    if (success) {
      await _load();
      if (mounted) showSuccessDialog('Setoran ditolak dan sumber dibebaskan.');
    } else {
      showErrorDialog(provider.error ?? 'Gagal menolak setoran.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final provider = context.watch<DepositProvider>();
    final isCashier = user?.role == 'kasir';
    final isSuperadmin = user?.role == 'superadmin';

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: kSecondaryColor,
        title: Text(isSuperadmin ? 'Setoran Masuk' : 'Setoran',
            style: const TextStyle(
                color: kTextPrimary, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            tooltip: 'Muat ulang',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded, color: kTextSecondary),
          ),
        ],
        bottom: TabBar(
          controller: _tab,
          tabs: const [Tab(text: 'Rental'), Tab(text: 'Makanan/Minuman')],
        ),
      ),
      body: provider.loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 32),
                children: [
                  _rangeCard(isCashier),
                  if (!isCashier && !isSuperadmin)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: _notice(
                        'Setoran menghitung tunai yang belum disetor sampai '
                        'waktu setoran. Transaksi setelah setoran otomatis '
                        'masuk periode berikutnya.',
                        false,
                      ),
                    ),
                  if (provider.error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(provider.error!,
                          style: const TextStyle(color: kErrorColor)),
                    ),
                  const SizedBox(height: 10),
                  _summaryTab(_type, isCashier),
                ],
              ),
            ),
    );
  }

  Widget _rangeCard(bool isCashier) {
    final fmt = DateFormat('dd MMM yyyy', 'id');
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kCardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kBorderColor),
      ),
      child: Row(
        children: [
          const Icon(Icons.calendar_month_rounded,
              color: kPrimaryBlue, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isCashier
                  ? 'Tanggal setoran: ${fmt.format(_end)}'
                  : 'Periode: ${fmt.format(_start)} – ${fmt.format(_end)}',
              style: const TextStyle(color: kTextPrimary, fontSize: 12),
            ),
          ),
          if (!isCashier)
            TextButton(
                onPressed: () => _pickDate(isEnd: false),
                child: const Text('Mulai')),
          TextButton(
              onPressed: () => _pickDate(isEnd: true),
              child: Text(isCashier ? 'Ubah' : 'Akhir')),
          if (!isCashier)
            TextButton(
              onPressed: () {
                final now = DateTime.now();
                final today = DateTime(now.year, now.month, now.day);
                setState(() {
                  _manualRange = false;
                  _end = today;
                  _start = today.subtract(const Duration(days: 6));
                });
                _load();
              },
              child: const Text('Hari ini'),
            ),
        ],
      ),
    );
  }

  Widget _summaryTab(String type, bool isCashier) {
    final provider = context.watch<DepositProvider>();
    final summary = provider.summary(type);
    if (summary == null) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final history = provider.history(type);
    final user = context.watch<AuthProvider>().user;
    final role = user?.role ?? '';
    final canWrite = canWriteMenu(user, 'deposit');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _metricGrid(summary, role),
        if (summary.carryOver > 0) ...[
          const SizedBox(height: 8),
          _notice(
            'Ada tunai lama di luar periode ini yang belum disetor: '
            '${_rupiah(summary.carryOver)}. Pilih tanggal mulai lebih awal '
            'jika ingin menyetorkannya sekarang.',
            true,
          ),
        ],
        const SizedBox(height: 10),
        if (summary.message.isNotEmpty)
          _notice(summary.message, summary.missing.isNotEmpty),
        if (summary.missing.isNotEmpty) ...[
          const SizedBox(height: 8),
          _missingCard(summary.missing),
        ],
        const SizedBox(height: 12),
        if (isCashier)
          ElevatedButton.icon(
            onPressed: summary.canCreate && canWrite
                ? () => _createDeposit(type)
                : null,
            icon: const Icon(Icons.savings_rounded),
            label: Text(summary.targetRole == 'superadmin'
                ? 'Setor ke Superadmin'
                : 'Setor ke Admin'),
          ),
        if (!isCashier && role != 'superadmin')
          ElevatedButton.icon(
            onPressed: summary.canCreate && canWrite
                ? () => _createDeposit(type)
                : null,
            icon: const Icon(Icons.savings_rounded),
            label: Text(type == 'food'
                ? 'Setor Makanan/Minuman ke Superadmin'
                : 'Setor Rental ke Superadmin'),
          ),
        const SizedBox(height: 16),
        Text('Riwayat ${type == 'food' ? 'Makanan/Minuman' : 'Rental'}',
            style: const TextStyle(
                color: kTextPrimary,
                fontWeight: FontWeight.bold,
                fontSize: 14)),
        const SizedBox(height: 8),
        if (history.isEmpty)
          const Text('Belum ada setoran.',
              style: TextStyle(color: kTextSecondary, fontSize: 12))
        else
          ...history.map((row) => _depositTile(
                row,
                canConfirm: _canConfirmRow(row, role, user?.id),
              )),
      ],
    );
  }

  Widget _metricGrid(DepositSummaryModel summary, String role) {
    // Superadmin adalah penerima setoran dari admin, bukan pembuat setoran.
    // Jangan tampilkan "Belum disetor" yang bisa terbaca sebagai kewajiban.
    final items = role == 'superadmin'
        ? [
            ('Setoran masuk', summary.cashRevenue, kPrimaryBlue),
            ('Menunggu konfirmasi', summary.pendingAmount, kWarningColor),
            ('Dikonfirmasi', summary.confirmedAmount, kSuccessColor),
          ]
        : [
            ('Tunai periode', summary.cashRevenue, kPrimaryBlue),
            ('Belum disetor', summary.outstanding, kWarningColor),
            ('Menunggu', summary.pendingAmount, kAccentPurple),
            ('Dikonfirmasi', summary.confirmedAmount, kSuccessColor),
          ];
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 2.1,
      children: items
          .map((item) => Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: kCardColor,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: kBorderColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(item.$1,
                        style: const TextStyle(
                            color: kTextSecondary, fontSize: 10)),
                    const SizedBox(height: 4),
                    Text(_rupiah(item.$2),
                        style: TextStyle(
                            color: item.$3,
                            fontSize: 16,
                            fontWeight: FontWeight.bold)),
                  ],
                ),
              ))
          .toList(),
    );
  }

  Widget _notice(String message, bool warning) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: (warning ? kWarningColor : kPrimaryBlue).withAlpha(18),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
              color: (warning ? kWarningColor : kPrimaryBlue).withAlpha(80)),
        ),
        child: Text(message,
            style: TextStyle(
                color: warning ? kWarningColor : kTextSecondary, fontSize: 11)),
      );

  Widget _missingCard(List<MissingCashierModel> missing) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: kWarningColor.withAlpha(14),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: kWarningColor.withAlpha(80)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Setoran kasir yang belum dikonfirmasi',
                style: TextStyle(
                    color: kWarningColor,
                    fontSize: 12,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            ...missing.take(8).map((row) => Text(
                  '${row.name} • ${row.date} • ${_rupiah(row.amount)}',
                  style: const TextStyle(color: kTextSecondary, fontSize: 11),
                )),
          ],
        ),
      );

  Widget _depositTile(CashDepositModel row, {required bool canConfirm}) {
    final color = row.isConfirmed
        ? kSuccessColor
        : row.status == 'rejected'
            ? kErrorColor
            : kWarningColor;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: kCardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kBorderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('${row.fromName} → ${row.toName}',
                    style: const TextStyle(
                        color: kTextPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
              ),
              Text(row.statusLabel,
                  style: TextStyle(
                      color: color, fontSize: 10, fontWeight: FontWeight.bold)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
              '${row.depositCode} • ${DateFormat('dd MMM yyyy HH:mm', 'id').format(row.createdAt)}',
              style: const TextStyle(color: kTextSecondary, fontSize: 10)),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(_rupiah(row.systemAmount),
                  style: TextStyle(
                      color: color, fontSize: 16, fontWeight: FontWeight.bold)),
              const Spacer(),
              if (canConfirm) ...[
                TextButton(
                    onPressed: () => _reject(row),
                    child: const Text('Tolak',
                        style: TextStyle(color: kErrorColor, fontSize: 11))),
                FilledButton(
                    onPressed: () => _confirm(row),
                    child: const Text('Konfirmasi',
                        style: TextStyle(fontSize: 11))),
              ],
            ],
          ),
          if (row.notes.isNotEmpty)
            Text(row.notes,
                style: const TextStyle(color: kTextSecondary, fontSize: 10)),
        ],
      ),
    );
  }
}

bool _canConfirmRow(CashDepositModel row, String role, String? userId) {
  if (!row.isPending || row.fromUserId == userId) return false;
  if (row.level == 'cashier_admin') {
    return role == 'admin' || role == 'superadmin';
  }
  if (row.level == 'admin_superadmin') {
    return role == 'superadmin';
  }
  return false;
}

String _rupiah(num value) =>
    NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0)
        .format(value);
