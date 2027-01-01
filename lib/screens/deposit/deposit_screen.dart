import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../config/app_theme.dart';
import '../../config/permissions.dart';
import '../../models/cash_deposit_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/deposit_provider.dart';
import '../../services/admin_event_service.dart';
import '../../utils/app_dialog.dart';

class DepositScreen extends StatefulWidget {
  final bool isActive;

  const DepositScreen({super.key, this.isActive = true});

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
  StreamSubscription<AdminEvent>? _eventSub;
  Timer? _eventDebounce;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _end = DateTime(now.year, now.month, now.day);
    // Default harian: samakan dengan default Laporan Setoran.
    _start = _end;
    _tab = TabController(length: 2, vsync: this);
    _tab.addListener(_onTabChanged);
    if (widget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
    _eventSub = AdminEventService.instance.events.listen(_onAdminEvent);
  }

  @override
  void didUpdateWidget(covariant DepositScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  void _onAdminEvent(AdminEvent event) {
    if (!mounted || !widget.isActive) return;
    if (!event.hasTopic('deposits') && !event.hasTopic('dashboard')) return;
    _eventDebounce?.cancel();
    _eventDebounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted && widget.isActive) _load();
    });
  }

  @override
  void dispose() {
    _eventSub?.cancel();
    _eventDebounce?.cancel();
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
        _start = today;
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

  Future<void> _createDeposit(String type, {bool all = false}) async {
    final provider = context.read<DepositProvider>();
    final summary = provider.summary(type);
    if (summary == null || !summary.canCreate) return;
    final isAdmin = context.read<AuthProvider>().user?.role == 'admin';
    final amount = all || !isAdmin
        ? (summary.outstandingAll > 0
            ? summary.outstandingAll
            : summary.outstanding)
        : summary.outstanding;
    final notes = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(all
            ? 'Setor Semua ke Superadmin'
            : (type == 'food' ? 'Setor Makanan/Minuman' : 'Setor Rental')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              all
                  ? 'Sistem akan menyetor seluruh tunai yang belum disetor, '
                      'termasuk tunai lama, ke Superadmin.'
                  : 'Nominal dihitung otomatis dari periode yang dipilih.',
              style: const TextStyle(color: kTextSecondary, fontSize: 12),
            ),
            const SizedBox(height: 10),
            Text(all ? 'Kewajiban setoran admin' : 'Jumlah setoran',
                style: const TextStyle(color: kTextSecondary, fontSize: 11)),
            Text(_rupiah(amount),
                style: const TextStyle(
                    color: kSuccessColor,
                    fontSize: 28,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            const Text('Tidak ada uang tunai yang perlu dihitung manual.',
                style: TextStyle(color: kTextSecondary, fontSize: 10)),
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
              child: Text(all ? 'Ya, Setor Semua' : 'Buat Setoran')),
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
      all: all,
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

  Widget _rangeCard(bool isCashier, String role) {
    final fmt = DateFormat('dd MMM yyyy', 'id');
    final isAdmin = role == 'admin';
    final title = isCashier
        ? 'Tanggal setoran: ${fmt.format(_end)}'
        : 'Periode laporan: ${fmt.format(_start)} – ${fmt.format(_end)}';
    final subtitle = isCashier
        ? 'Setoran dihitung otomatis oleh sistem.'
        : isAdmin
            ? 'Hanya untuk melihat rincian. Tombol Setor Semua mengambil '
                'seluruh tunai yang belum disetor.'
            : 'Periode setoran masuk dari admin.';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kCardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kBorderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.calendar_month_rounded,
                  color: kPrimaryBlue, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            color: kTextPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(subtitle,
                        style: const TextStyle(
                            color: kTextSecondary, fontSize: 10)),
                  ],
                ),
              ),
              if (isCashier)
                TextButton(
                  onPressed: () => _pickDate(isEnd: true),
                  child: const Text('Ubah', style: TextStyle(fontSize: 11)),
                ),
            ],
          ),
          if (!isCashier) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 4,
              children: [
                TextButton(
                  onPressed: () => _pickDate(isEnd: false),
                  child: const Text('Mulai', style: TextStyle(fontSize: 11)),
                ),
                TextButton(
                  onPressed: () => _pickDate(isEnd: true),
                  child: const Text('Akhir', style: TextStyle(fontSize: 11)),
                ),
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
                  child: const Text('Hari ini', style: TextStyle(fontSize: 11)),
                ),
              ],
            ),
          ],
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
    final isAdmin = role == 'admin';
    final isSuperadmin = role == 'superadmin';
    final lastDate = summary.lastConfirmedEnd?.toLocal();
    final manualAllowed = lastDate == null ||
        !_end.isBefore(DateTime(lastDate.year, lastDate.month, lastDate.day));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!isSuperadmin) _primaryDepositCard(type, summary, role, canWrite),
        if (!isSuperadmin) const SizedBox(height: 12),
        _metricGrid(summary, role),
        if (isAdmin && summary.carryOver > 0) ...[
          const SizedBox(height: 8),
          _notice(
            'Ada tunai lama ${_rupiah(summary.carryOver)} yang belum disetor. '
            'Tombol Setor Semua sudah mencakup tunai lama ini.',
            false,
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
        _rangeCard(isCashier, role),
        if (isAdmin && _manualRange) ...[
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: manualAllowed && summary.outstanding > 0 && canWrite
                ? () => _createDeposit(type, all: false)
                : null,
            icon: const Icon(Icons.date_range_rounded, size: 16),
            label: Text(
              'Setor periode manual '
              '(${DateFormat('dd MMM', 'id').format(_start)} – '
              '${DateFormat('dd MMM', 'id').format(_end)})',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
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

  Widget _primaryDepositCard(
    String type,
    DepositSummaryModel summary,
    String role,
    bool canWrite,
  ) {
    final isAdmin = role == 'admin';
    final amount = isAdmin ? summary.outstandingAll : summary.outstanding;
    final hasCash = amount > 0;
    final pending = summary.pendingAmount > 0;
    final missing = summary.missing.isNotEmpty;
    final canDeposit = summary.canCreate && canWrite && hasCash;
    final accent = missing || pending
        ? kWarningColor
        : (hasCash ? kSuccessColor : kTextSecondary);
    final lastEnd = summary.lastConfirmedEnd?.toLocal();
    final statusLabel = missing
        ? 'Setoran kasir belum selesai'
        : pending
            ? 'Menunggu konfirmasi superadmin'
            : hasCash
                ? 'Siap disetor'
                : 'Tidak ada tunai';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kCardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withAlpha(90), width: 1.2),
        boxShadow: [
          BoxShadow(
              color: accent.withAlpha(18),
              blurRadius: 16,
              offset: const Offset(0, 4)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent.withAlpha(25),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.account_balance_wallet_rounded,
                    color: accent, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isAdmin
                          ? 'Kewajiban setoran admin (semua periode)'
                          : 'Tunai belum disetor',
                      style:
                          const TextStyle(color: kTextSecondary, fontSize: 12),
                    ),
                    Text(
                      _rupiah(amount),
                      style: TextStyle(
                          color: hasCash ? kTextPrimary : kTextSecondary,
                          fontSize: 28,
                          fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: accent.withAlpha(20),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: accent.withAlpha(70)),
                ),
                child: Text(statusLabel,
                    style: TextStyle(
                        color: accent,
                        fontSize: 10,
                        fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            isAdmin
                ? (lastEnd != null
                    ? (summary.carryOver > 0
                        ? 'Periode: tunai lama + '
                            '${DateFormat('dd MMM yyyy HH:mm', 'id').format(lastEnd)}'
                            ' – ${DateFormat('dd MMM yyyy HH:mm', 'id').format(DateTime.now())}'
                        : 'Periode belum disetor: '
                            '${DateFormat('dd MMM yyyy HH:mm', 'id').format(lastEnd)}'
                            ' – ${DateFormat('dd MMM yyyy HH:mm', 'id').format(DateTime.now())}')
                    : 'Periode belum disetor: seluruh tunai sampai '
                        '${DateFormat('dd MMM yyyy HH:mm', 'id').format(DateTime.now())}')
                : 'Tunai yang belum disetor sampai '
                    '${DateFormat('dd MMM yyyy HH:mm', 'id').format(DateTime.now())}',
            style: const TextStyle(color: kTextSecondary, fontSize: 11),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: ElevatedButton.icon(
              onPressed:
                  canDeposit ? () => _createDeposit(type, all: isAdmin) : null,
              icon: const Icon(Icons.savings_rounded, size: 20),
              label: Text(
                isAdmin ? 'Setor Semua ke Superadmin' : 'Setor ke Admin',
                style:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: kSuccessColor,
                foregroundColor: Colors.white,
                disabledBackgroundColor: kBorderColor,
                disabledForegroundColor: kTextSecondary,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            missing
                ? 'Selesaikan setoran kasir terlebih dahulu.'
                : pending
                    ? 'Tunggu konfirmasi superadmin sebelum membuat setoran baru.'
                    : isAdmin
                        ? 'Sekali klik menyetor semua tunai yang belum disetor. '
                            'Tanggal tidak perlu diatur.'
                        : 'Pastikan uang tunai sudah diterima.',
            style: const TextStyle(color: kTextSecondary, fontSize: 10),
          ),
        ],
      ),
    );
  }

  Widget _metricGrid(DepositSummaryModel summary, String role) {
    final items = role == 'superadmin'
        ? [
            ('Tunai periode', summary.cashRevenue, kPrimaryBlue),
            (
              'Setoran masuk',
              summary.pendingAmount + summary.confirmedAmount,
              kAccentPurple
            ),
            (
              'Menunggu konfirmasi (periode)',
              summary.pendingAmount,
              kWarningColor
            ),
            (
              'Sudah dikonfirmasi (periode)',
              summary.confirmedAmount,
              kSuccessColor
            ),
          ]
        : role == 'admin'
            ? [
                ('Tunai periode', summary.cashRevenue, kPrimaryBlue),
                (
                  'Tunai lama (belum disetor)',
                  summary.carryOver,
                  kWarningColor
                ),
                (
                  'Menunggu konfirmasi (periode)',
                  summary.pendingAmount,
                  kAccentPurple
                ),
                (
                  'Sudah disetor (periode)',
                  summary.confirmedAmount,
                  kSuccessColor
                ),
              ]
            : [
                ('Tunai periode', summary.cashRevenue, kPrimaryBlue),
                ('Belum disetor', summary.outstanding, kWarningColor),
                (
                  'Menunggu konfirmasi (periode)',
                  summary.pendingAmount,
                  kAccentPurple
                ),
                (
                  'Sudah disetor (periode)',
                  summary.confirmedAmount,
                  kSuccessColor
                ),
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
