import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../config/app_theme.dart';
import '../../config/permissions.dart';
import '../../models/transaction_correction_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/transaction_correction_service.dart';
import '../../utils/app_dialog.dart';
import '../../utils/responsive.dart';

/// Menu koreksi transaksi rental. Default hanya superadmin; admin dapat
/// diberi akses lewat Manajemen User. Total pembayaran wajib tetap sama.
class TransactionCorrectionScreen extends StatefulWidget {
  final bool isActive;

  const TransactionCorrectionScreen({super.key, this.isActive = true});

  @override
  State<TransactionCorrectionScreen> createState() =>
      _TransactionCorrectionScreenState();
}

class _TransactionCorrectionScreenState
    extends State<TransactionCorrectionScreen> {
  final TransactionCorrectionService _service = TransactionCorrectionService();
  final TextEditingController _searchCtrl = TextEditingController();

  List<CorrectionListItem> _items = [];
  bool _loading = false;
  bool _hasLoaded = false;
  String? _error;
  late DateTime _start;
  late DateTime _end;
  String _status = 'all';

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _end = DateTime(now.year, now.month, now.day);
    _start = _end.subtract(const Duration(days: 6));
    if (widget.isActive) _load();
  }

  @override
  void didUpdateWidget(covariant TransactionCorrectionScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await _service.list(
        start: _start,
        end: _end,
        status: _status,
        query: _searchCtrl.text,
      );
      if (!mounted) return;
      setState(() {
        _items = items;
        _hasLoaded = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickRange() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024),
      lastDate: DateTime.now(),
      initialDateRange: DateTimeRange(start: _start, end: _end),
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: const ColorScheme.dark(primary: kPrimaryBlue),
        ),
        child: child!,
      ),
    );
    if (range == null || !mounted) return;
    setState(() {
      _start = range.start;
      _end = range.end;
    });
    await _load();
  }

  Future<void> _openCorrection(CorrectionListItem item) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CorrectionDialog(service: _service, id: item.id),
    );
    if (saved == true && mounted) {
      await _load();
      if (mounted) showSuccessDialog('Transaksi berhasil dikoreksi');
    }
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
            Text('Tentang Koreksi Transaksi'),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: const _CorrectionHelp(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Mengerti'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final canWrite = canWriteMenu(user, 'transaction_correction');

    if (!widget.isActive) return const SizedBox.shrink();

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: kSecondaryColor,
        title: const Text(
          'Koreksi Transaksi',
          style: TextStyle(color: kTextPrimary, fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            tooltip: 'Tentang koreksi',
            icon: const Icon(Icons.info_outline_rounded, color: kTextSecondary),
            onPressed: _showHelp,
          ),
          IconButton(
            tooltip: 'Muat ulang',
            icon: const Icon(Icons.refresh_rounded, color: kTextSecondary),
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: _buildBody(canWrite),
    );
  }

  Widget _buildBody(bool canWrite) {
    if (_error != null && _items.isEmpty) {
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
              ElevatedButton(onPressed: _load, child: const Text('Coba Lagi')),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: Responsive.pagePadding(context).copyWith(bottom: 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _FilterBar(
                start: _start,
                end: _end,
                status: _status,
                searchCtrl: _searchCtrl,
                loading: _loading,
                onPickRange: _pickRange,
                onStatusChanged: (v) {
                  if (v == null) return;
                  setState(() => _status = v);
                  _load();
                },
                onSearch: _load,
                onRefresh: _load,
              ),
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: kPrimaryBlue.withAlpha(14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: kPrimaryBlue.withAlpha(40)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.shield_outlined, color: kPrimaryBlue, size: 15),
                    SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'Total pembayaran harus tetap sama. Koreksi ini '
                        'mengubah komposisi rental/stik dan waktu; refund/selisih '
                        'belum didukung.',
                        style: TextStyle(color: kTextSecondary, fontSize: 10),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: (_loading && _items.isEmpty)
              ? const Center(
                  child: CircularProgressIndicator(color: kPrimaryBlue))
              : (!_hasLoaded && _items.isEmpty)
                  ? const Center(
                      child: CircularProgressIndicator(color: kPrimaryBlue))
                  : _items.isEmpty
                      ? const _EmptyCorrections()
                      : RefreshIndicator(
                          color: kPrimaryBlue,
                          onRefresh: _load,
                          child: ListView.builder(
                            key: const PageStorageKey('correction-list-scroll'),
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
                            itemCount: _items.length,
                            itemBuilder: (_, i) => _CorrectionCard(
                              item: _items[i],
                              canWrite: canWrite,
                              onCorrect: () => _openCorrection(_items[i]),
                            ),
                          ),
                        ),
        ),
      ],
    );
  }
}

class _FilterBar extends StatelessWidget {
  final DateTime start;
  final DateTime end;
  final String status;
  final TextEditingController searchCtrl;
  final bool loading;
  final VoidCallback onPickRange;
  final ValueChanged<String?> onStatusChanged;
  final VoidCallback onSearch;
  final VoidCallback onRefresh;

  const _FilterBar({
    required this.start,
    required this.end,
    required this.status,
    required this.searchCtrl,
    required this.loading,
    required this.onPickRange,
    required this.onStatusChanged,
    required this.onSearch,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final dateFmt = DateFormat('dd/MM/yyyy', 'id');
    final compact = MediaQuery.sizeOf(context).width < 600;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton.icon(
          onPressed: onPickRange,
          icon: const Icon(Icons.date_range_rounded, size: 16),
          label: Text(
            '${dateFmt.format(start)} – ${dateFmt.format(end)}',
            style: const TextStyle(fontSize: 12),
          ),
        ),
        SizedBox(
          width: 160,
          child: DropdownButtonFormField<String>(
            initialValue: status,
            isDense: true,
            isExpanded: true,
            decoration: const InputDecoration(
              contentPadding:
                  EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              isDense: true,
            ),
            items: const [
              DropdownMenuItem(value: 'all', child: Text('Semua')),
              DropdownMenuItem(value: 'active', child: Text('Aktif')),
              DropdownMenuItem(value: 'completed', child: Text('Selesai')),
            ],
            onChanged: onStatusChanged,
          ),
        ),
        SizedBox(
          width: compact ? 220 : 270,
          child: TextField(
            controller: searchCtrl,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => onSearch(),
            decoration: InputDecoration(
              hintText: 'Cari konsol / pelanggan / ID',
              isDense: true,
              prefixIcon: const Icon(Icons.search_rounded, size: 18),
              suffixIcon: IconButton(
                tooltip: 'Cari',
                icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                onPressed: onSearch,
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Muat ulang',
          onPressed: loading ? null : onRefresh,
          icon: const Icon(Icons.refresh_rounded, color: kTextSecondary),
        ),
      ],
    );
  }
}

class _CorrectionCard extends StatelessWidget {
  final CorrectionListItem item;
  final bool canWrite;
  final VoidCallback onCorrect;

  const _CorrectionCard({
    required this.item,
    required this.canWrite,
    required this.onCorrect,
  });

  @override
  Widget build(BuildContext context) {
    final f = NumberFormat('#,###', 'id');
    final dt = DateFormat('dd MMM yyyy • HH:mm', 'id');
    final active = item.status == 'active';
    final statusColor = active ? kSuccessColor : kPrimaryBlue;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kCardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: item.canCorrect ? kBorderColor : kWarningColor.withAlpha(70),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: statusColor.withAlpha(20),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  active
                      ? Icons.play_circle_rounded
                      : Icons.check_circle_rounded,
                  color: statusColor,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.consoleName,
                        style: const TextStyle(
                            color: kTextPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600)),
                    Text(
                      [
                        if (item.customerName.isNotEmpty) item.customerName,
                        dt.format(item.startTime.toLocal()),
                      ].join(' • '),
                      style:
                          const TextStyle(color: kTextSecondary, fontSize: 10),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withAlpha(18),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: statusColor.withAlpha(50)),
                ),
                child: Text(item.statusLabel,
                    style: TextStyle(
                        color: statusColor,
                        fontSize: 9,
                        fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              _Metric('Rental', 'Rp ${f.format(item.rentalAmount.toInt())}'),
              _Metric('Stik',
                  '${item.extraStickCount} • Rp ${f.format(item.extraStickAmount.toInt())}'),
              _Metric('Total bayar', 'Rp ${f.format(item.paidTotal.toInt())}',
                  color: kSuccessColor),
              _Metric('Durasi', '${item.bookedDurationMinutes} menit'),
              if (!active && item.durationMinutes > 0)
                _Metric('Aktual', '${item.durationMinutes} menit'),
            ],
          ),
          if (!item.canCorrect && item.cannotReason.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.warning_amber_rounded,
                    color: kWarningColor, size: 14),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(item.cannotReason,
                      style:
                          const TextStyle(color: kWarningColor, fontSize: 10)),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: canWrite
                ? OutlinedButton.icon(
                    onPressed: onCorrect,
                    icon: const Icon(Icons.edit_note_rounded, size: 17),
                    label:
                        const Text('Koreksi', style: TextStyle(fontSize: 12)),
                  )
                : const Text('Hanya lihat',
                    style: TextStyle(color: kTextSecondary, fontSize: 10)),
          ),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _Metric(this.label, this.value, {this.color = kTextPrimary});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value,
            style: TextStyle(
                color: color, fontSize: 12, fontWeight: FontWeight.w600)),
        Text(label, style: const TextStyle(color: kTextSecondary, fontSize: 9)),
      ],
    );
  }
}

class _EmptyCorrections extends StatelessWidget {
  const _EmptyCorrections();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.receipt_long_outlined, color: kTextSecondary, size: 44),
            SizedBox(height: 10),
            Text('Tidak ada transaksi pada filter ini',
                style: TextStyle(color: kTextPrimary, fontSize: 14)),
            SizedBox(height: 4),
            Text('Coba ubah rentang tanggal atau kata pencarian.',
                style: TextStyle(color: kTextSecondary, fontSize: 11)),
          ],
        ),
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

class _CorrectionHelp extends StatelessWidget {
  const _CorrectionHelp();

  @override
  Widget build(BuildContext context) {
    return const Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _HelpLine(
          icon: Icons.verified_user_outlined,
          text: 'Menu ini default hanya untuk superadmin. Admin dapat '
              'diberi akses lewat Manajemen User.',
        ),
        _HelpLine(
          icon: Icons.receipt_long_outlined,
          text: 'Koreksi mengubah durasi/harga rental dan jumlah stik. '
              'Total pembayaran harus tetap sama agar tidak ada refund/selisih.',
        ),
        _HelpLine(
          icon: Icons.history_rounded,
          text: 'Setiap koreksi wajib memberi alasan dan dicatat di audit log. '
              'Sesi aktif akan mengirim jadwal baru ke TV.',
        ),
        _HelpLine(
          icon: Icons.warning_amber_rounded,
          text: 'Sesi paket, bank waktu/poin/promo, diskon/voucher, pembayaran '
              'pending, atau beberapa pembayaran rental tidak bisa dikoreksi '
              'lewat menu ini.',
        ),
      ],
    );
  }
}

// ── Dialog koreksi ─────────────────────────────────────────────────────────

class _CorrectionDialog extends StatefulWidget {
  final TransactionCorrectionService service;
  final String id;

  const _CorrectionDialog({required this.service, required this.id});

  @override
  State<_CorrectionDialog> createState() => _CorrectionDialogState();
}

class _CorrectionDialogState extends State<_CorrectionDialog> {
  final _formKey = GlobalKey<FormState>();
  final _durationCtrl = TextEditingController();
  final _rentalCtrl = TextEditingController();
  final _stickCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();

  CorrectionDetail? _detail;
  String? _error;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _durationCtrl.dispose();
    _rentalCtrl.dispose();
    _stickCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final detail = await widget.service.detail(widget.id);
      if (!mounted) return;
      final d = detail.item.bookedDurationMinutes > 0
          ? detail.item.bookedDurationMinutes
          : detail.item.durationMinutes;
      _durationCtrl.text = d > 0 ? d.toString() : '';
      final rental =
          detail.paidRental > 0 ? detail.paidRental : detail.item.rentalAmount;
      _rentalCtrl.text = rental.toInt().toString();
      _stickCtrl.text = detail.item.extraStickCount.toString();
      setState(() {
        _detail = detail;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  int get _duration => int.tryParse(_durationCtrl.text.trim()) ?? 0;
  double get _rental => double.tryParse(_rentalCtrl.text.trim()) ?? 0;
  int get _stick => int.tryParse(_stickCtrl.text.trim()) ?? 0;

  double get _stickAmount => (_detail?.stickPrice ?? 0) * _stick;
  double get _newTotal => _rental + _stickAmount;
  bool get _totalMatches =>
      _detail != null && (_newTotal - _detail!.item.paidTotal).abs() < 0.01;
  bool get _stickValid =>
      _detail != null && (_stick == 0 || _detail!.stickEnabled);
  int get _minDuration {
    if (_detail == null) return 1;
    return _detail!.item.status == 'active' ? _detail!.elapsedMinutes : 1;
  }

  DateTime? get _newEnd {
    final d = _detail;
    if (d == null || _duration <= 0) return null;
    return d.item.startTime.add(Duration(minutes: _duration));
  }

  bool get _canSave {
    final d = _detail;
    if (d == null || !d.item.canCorrect || _saving) return false;
    if (_duration < _minDuration || _duration <= 0) return false;
    if (_rental <= 0) return false;
    if (_stick < 0 || _stick > 10 || !_stickValid) return false;
    if (!_totalMatches) return false;
    if (_reasonCtrl.text.trim().length < 5) return false;
    return true;
  }

  Future<void> _save() async {
    final d = _detail;
    if (d == null || !_canSave) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final f = NumberFormat('#,###', 'id');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kSurface,
        title: const Text('Konfirmasi Koreksi'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${d.item.consoleName} • ${d.item.statusLabel}',
                style: const TextStyle(
                    color: kTextPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Text('Rental: Rp ${f.format(d.paidRental.toInt())} → '
                'Rp ${f.format(_rental.toInt())}'),
            Text('Stik: ${d.item.extraStickCount} → $_stick '
                '(Rp ${f.format(_stickAmount.toInt())})'),
            Text('Total: Rp ${f.format(d.item.paidTotal.toInt())} → '
                'Rp ${f.format(_newTotal.toInt())}'),
            const SizedBox(height: 8),
            Text('Alasan: ${_reasonCtrl.text.trim()}',
                style: const TextStyle(color: kTextSecondary, fontSize: 11)),
            const SizedBox(height: 8),
            const Text(
              'Pastikan komposisi sudah benar. Tindakan ini dicatat di audit log.',
              style: TextStyle(color: kWarningColor, fontSize: 10),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Ya, Koreksi'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _saving = true);
    try {
      await widget.service.apply(
        widget.id,
        durationMinutes: _duration,
        rentalAmount: _rental,
        extraStickCount: _stick,
        reason: _reasonCtrl.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
      showErrorDialog(e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.92;
    final width = Responsive.dialogWidth(context, max: 720, inset: 32);

    return Dialog(
      backgroundColor: kSurface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: kBorderColor),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width, maxHeight: maxHeight),
        child: _loading
            ? const SizedBox(
                height: 220,
                child: Center(
                    child: CircularProgressIndicator(color: kPrimaryBlue)),
              )
            : _detail == null
                ? _buildLoadError()
                : _buildContent(_detail!),
      ),
    );
  }

  Widget _buildLoadError() {
    return SizedBox(
      height: 260,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, color: kErrorColor, size: 38),
            const SizedBox(height: 10),
            Text(_error ?? 'Gagal memuat transaksi',
                textAlign: TextAlign.center,
                style: const TextStyle(color: kTextSecondary)),
            const SizedBox(height: 14),
            TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Tutup')),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(CorrectionDetail d) {
    final f = NumberFormat('#,###', 'id');
    final dt = DateFormat('dd/MM/yyyy HH:mm', 'id');
    final statusColor =
        d.item.status == 'active' ? kSuccessColor : kPrimaryBlue;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(18, 14, 10, 12),
          decoration: const BoxDecoration(
            color: kSecondaryColor,
            border: Border(bottom: BorderSide(color: kBorderColor)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  gradient: kGradientBlue,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.edit_note_rounded,
                    color: Colors.white, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Koreksi ${d.item.consoleName}',
                        style: const TextStyle(
                            color: kTextPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w600)),
                    Text(
                      [
                        if (d.item.customerName.isNotEmpty) d.item.customerName,
                        d.item.statusLabel,
                        dt.format(d.item.startTime.toLocal()),
                      ].join(' • '),
                      style:
                          const TextStyle(color: kTextSecondary, fontSize: 10),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withAlpha(18),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: statusColor.withAlpha(50)),
                ),
                child: Text(d.item.statusLabel,
                    style: TextStyle(
                        color: statusColor,
                        fontSize: 9,
                        fontWeight: FontWeight.w700)),
              ),
              IconButton(
                onPressed: _saving ? null : () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded, color: kTextSecondary),
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _SectionLabel('Transaksi Saat Ini'),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: kCardColor,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: kBorderColor),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 16,
                          runSpacing: 6,
                          children: [
                            _Metric('Rental',
                                'Rp ${f.format(d.paidRental.toInt())}'),
                            _Metric('Stik',
                                '${d.item.extraStickCount} • Rp ${f.format(d.paidStick.toInt())}'),
                            _Metric('Total bayar',
                                'Rp ${f.format(d.item.paidTotal.toInt())}',
                                color: kSuccessColor),
                            _Metric('Durasi',
                                '${d.item.bookedDurationMinutes} menit'),
                            if (d.item.status == 'completed')
                              _Metric(
                                  'Aktual', '${d.item.durationMinutes} menit'),
                          ],
                        ),
                        if (d.payments.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          const Text('Pembayaran',
                              style: TextStyle(
                                  color: kTextSecondary, fontSize: 9)),
                          const SizedBox(height: 2),
                          ...d.payments.map((p) => Text(
                                '${p.paymentKind == 'stick' ? 'Stik' : 'Rental'}'
                                ' • ${p.paymentStatus} • '
                                'Rp ${f.format(p.totalPayment.toInt())}'
                                '${p.notes.isNotEmpty ? ' • ${p.notes}' : ''}',
                                style: const TextStyle(
                                    color: kTextSecondary, fontSize: 10),
                              )),
                        ],
                      ],
                    ),
                  ),
                  if (!d.item.canCorrect) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: kErrorColor.withAlpha(18),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: kErrorColor.withAlpha(70)),
                      ),
                      child: Text(
                        d.item.cannotReason.isEmpty
                            ? 'Transaksi ini tidak dapat dikoreksi.'
                            : d.item.cannotReason,
                        style:
                            const TextStyle(color: kErrorColor, fontSize: 11),
                      ),
                    ),
                  ],
                  if (d.item.canCorrect) ...[
                    const SizedBox(height: 14),
                    const _SectionLabel('Koreksi'),
                    const SizedBox(height: 6),
                    LayoutBuilder(
                      builder: (context, c) {
                        final wide = c.maxWidth >= 480;
                        final duration = TextFormField(
                          controller: _durationCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly
                          ],
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: 'Durasi (menit)',
                            helperText: d.item.status == 'active'
                                ? 'Minimal $_minDuration menit (sudah berjalan)'
                                : 'Durasi aktual & laporan ikut diubah',
                          ),
                          validator: (v) {
                            final n = int.tryParse(v?.trim() ?? '');
                            if (n == null || n <= 0) return 'Isi durasi';
                            if (n < _minDuration) {
                              return 'Minimal $_minDuration menit';
                            }
                            return null;
                          },
                        );
                        final rental = TextFormField(
                          controller: _rentalCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly
                          ],
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: 'Harga rental (Rp)',
                            helperText:
                                'Tarif Rp ${f.format(d.pricePerHour.toInt())}/jam',
                          ),
                          validator: (v) {
                            final n = double.tryParse(v?.trim() ?? '');
                            if (n == null || n <= 0) return 'Isi harga rental';
                            return null;
                          },
                        );
                        if (!wide) {
                          return Column(
                            children: [
                              duration,
                              const SizedBox(height: 10),
                              rental,
                            ],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: duration),
                            const SizedBox(width: 10),
                            Expanded(child: rental),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _stickCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly
                            ],
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              labelText: 'Tambah stik',
                              helperText: d.stickEnabled
                                  ? 'Rp ${f.format(d.stickPrice.toInt())} per stik'
                                  : 'Fitur stik sedang nonaktif',
                            ),
                            validator: (v) {
                              final n = int.tryParse(v?.trim() ?? '0');
                              if (n == null || n < 0 || n > 10) {
                                return '0-10 stik';
                              }
                              if (n > 0 && !d.stickEnabled) {
                                return 'Fitur stik nonaktif';
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: kCardColor,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: kBorderColor),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Total baru',
                                    style: TextStyle(
                                        color: kTextSecondary, fontSize: 9)),
                                Text('Rp ${f.format(_newTotal.toInt())}',
                                    style: TextStyle(
                                        color: _totalMatches
                                            ? kSuccessColor
                                            : kErrorColor,
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold)),
                                Text(
                                  _totalMatches
                                      ? 'Sama dengan pembayaran'
                                      : 'Harus Rp ${f.format(d.item.paidTotal.toInt())}',
                                  style: TextStyle(
                                      color: _totalMatches
                                          ? kTextSecondary
                                          : kErrorColor,
                                      fontSize: 9),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (_newEnd != null)
                      Text(
                        'Jadwal selesai baru: '
                        '${dt.format(_newEnd!.toLocal())}'
                        '${d.item.status == 'active' ? ' • sisa ±${_remainingMinutes(d)} menit' : ''}',
                        style: TextStyle(
                            color: _duration >= _minDuration
                                ? kTextSecondary
                                : kErrorColor,
                            fontSize: 10),
                      ),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: _reasonCtrl,
                      maxLines: 2,
                      maxLength: 500,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Alasan koreksi (wajib)',
                        hintText:
                            'Contoh: salah input durasi, pelanggan tambah 1 stik',
                      ),
                      validator: (v) {
                        if ((v ?? '').trim().length < 5) {
                          return 'Alasan minimal 5 karakter';
                        }
                        return null;
                      },
                    ),
                    if (!_totalMatches || (_stick > 0 && !_stickValid))
                      Container(
                        margin: const EdgeInsets.only(top: 4),
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: kErrorColor.withAlpha(16),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: kErrorColor.withAlpha(60)),
                        ),
                        child: Text(
                          !_stickValid
                              ? 'Tambah stik tidak aktif. Set jumlah stik 0 atau aktifkan fitur stik.'
                              : 'Total baru harus sama dengan total pembayaran saat ini. '
                                  'Menu ini belum mendukung refund/selisih.',
                          style:
                              const TextStyle(color: kErrorColor, fontSize: 10),
                        ),
                      ),
                    if (_error != null) ...[
                      const SizedBox(height: 6),
                      Text(_error!,
                          style: const TextStyle(
                              color: kErrorColor, fontSize: 11)),
                    ],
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
              const Expanded(
                child: Text(
                  'Tindakan dicatat di audit log',
                  style: TextStyle(color: kTextSecondary, fontSize: 9),
                ),
              ),
              TextButton(
                onPressed: _saving ? null : () => Navigator.of(context).pop(),
                child: const Text('Batal'),
              ),
              const SizedBox(width: 6),
              ElevatedButton.icon(
                onPressed: _canSave ? _save : null,
                icon: _saving
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.save_rounded, size: 17),
                label: Text(_saving ? 'Menyimpan...' : 'Simpan Koreksi'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  int _remainingMinutes(CorrectionDetail d) {
    final end = _newEnd;
    if (end == null) return 0;
    final m = end.difference(DateTime.now()).inMinutes;
    return m < 0 ? 0 : m;
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;

  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: const TextStyle(
        color: kTextSecondary,
        fontSize: 10,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
      ),
    );
  }
}
