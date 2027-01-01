import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../config/app_theme.dart';
import '../../models/deposit_report_model.dart';
import '../../providers/report_provider.dart';

class DepositReportScreen extends StatefulWidget {
  const DepositReportScreen({super.key});

  @override
  State<DepositReportScreen> createState() => _DepositReportScreenState();
}

class _DepositReportScreenState extends State<DepositReportScreen> {
  late DateTime _start;
  late DateTime _end;
  String _type = '';
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _end = DateTime(now.year, now.month, now.day);
    // Default harian: samakan dengan halaman Setoran.
    _start = _end;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      await context.read<ReportProvider>().loadDepositReport(
            startDate: DateFormat('yyyy-MM-dd').format(_start),
            endDate: DateFormat('yyyy-MM-dd').format(_end),
            type: _type,
          );
    } finally {
      if (mounted) setState(() => _refreshing = false);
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
    if (range == null) return;
    setState(() {
      _start = range.start;
      _end = range.end;
    });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<ReportProvider>();
    final report = p.depositReport;
    final fmt = DateFormat('dd MMM yyyy', 'id');
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0A0F),
        title: const Text('Laporan Setoran'),
        actions: [
          IconButton(
            tooltip: 'Muat ulang',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded, color: kTextSecondary),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: kPrimaryBlue,
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
          children: [
            _filterBar(fmt),
            const SizedBox(height: 14),
            if (p.isDepositLoading && report == null)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(
                    child: CircularProgressIndicator(color: kPrimaryBlue)),
              )
            else if (p.depositError != null)
              _error(p.depositError!)
            else if (report == null)
              _empty('Belum ada data setoran')
            else ...[
              _summaryCard(
                  'Rental', report.rental, Icons.sports_esports_rounded),
              const SizedBox(height: 10),
              _summaryCard('Makanan/Minuman', report.food,
                  Icons.restaurant_menu_rounded),
              const SizedBox(height: 14),
              const Text('Rincian Setoran',
                  style: TextStyle(
                      color: kTextPrimary,
                      fontWeight: FontWeight.bold,
                      fontSize: 14)),
              const SizedBox(height: 8),
              if (report.deposits.isEmpty)
                _empty('Tidak ada setoran pada rentang tanggal ini')
              else
                ...report.deposits.map((row) => _depositTile(row)),
              if (report.handovers.isNotEmpty) ...[
                const SizedBox(height: 14),
                const Text('Serah Terima Piutang',
                    style: TextStyle(
                        color: kTextPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: 14)),
                const SizedBox(height: 8),
                ...report.handovers.map((row) => _handoverTile(row)),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _filterBar(DateFormat fmt) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kCardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kBorderColor),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          OutlinedButton.icon(
            onPressed: _pickRange,
            icon: const Icon(Icons.date_range_rounded, size: 16),
            label: Text(
              '${fmt.format(_start)} – ${fmt.format(_end)}',
              style: const TextStyle(fontSize: 12),
            ),
          ),
          SizedBox(
            width: 180,
            child: DropdownButtonFormField<String>(
              initialValue: _type,
              decoration: const InputDecoration(
                labelText: 'Jenis',
                isDense: true,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              ),
              items: const [
                DropdownMenuItem(value: '', child: Text('Semua')),
                DropdownMenuItem(value: 'rental', child: Text('Rental')),
                DropdownMenuItem(value: 'food', child: Text('Makanan')),
              ],
              onChanged: (value) {
                setState(() => _type = value ?? '');
                _load();
              },
            ),
          ),
          OutlinedButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('Muat Ulang', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _summaryCard(String title, DepositReportTypeSummary s, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(14),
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
              Icon(icon, size: 16, color: kPrimaryBlue),
              const SizedBox(width: 6),
              Text(title,
                  style: const TextStyle(
                      color: kTextPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 13)),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 16,
            runSpacing: 10,
            children: [
              _metric('Tunai periode', s.cashRevenue, kPrimaryBlue),
              _metric('Diterima dari kasir (periode)', s.cashierDeposits,
                  kSuccessColor),
              _metric('Sudah disetor ke superadmin (periode)', s.adminDeposits,
                  kAccentPurple),
              _metric('Kewajiban setoran saat ini', s.adminOutstanding,
                  kWarningColor),
              _metric('Menunggu konfirmasi (periode)', s.pendingDeposits,
                  kWarningColor),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Kasir confirmed: ${s.cashierConfirmed} • Admin confirmed: ${s.adminConfirmed} '
            '• Pending: ${s.pendingCount}',
            style: const TextStyle(color: kTextSecondary, fontSize: 9),
          ),
        ],
      ),
    );
  }

  Widget _metric(String label, double value, Color color) {
    return SizedBox(
      width: 145,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(color: kTextSecondary, fontSize: 9)),
          Text(_rupiah(value),
              style: TextStyle(
                  color: color, fontWeight: FontWeight.bold, fontSize: 13)),
        ],
      ),
    );
  }

  Widget _depositTile(DepositReportRow row) {
    final color = row.status == 'confirmed'
        ? kSuccessColor
        : row.status == 'rejected'
            ? kErrorColor
            : kWarningColor;
    final fmt = DateFormat('dd MMM yyyy HH:mm', 'id');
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
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: (row.type == 'food' ? kAccentPurple : kPrimaryBlue)
                      .withAlpha(20),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(row.typeLabel,
                    style: TextStyle(
                        color:
                            row.type == 'food' ? kAccentPurple : kPrimaryBlue,
                        fontSize: 8,
                        fontWeight: FontWeight.bold)),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${row.code} • ${row.levelLabel}',
                  style: const TextStyle(
                      color: kTextPrimary,
                      fontSize: 11,
                      fontWeight: FontWeight.w600),
                ),
              ),
              Text(row.statusLabel,
                  style: TextStyle(
                      color: color, fontSize: 9, fontWeight: FontWeight.bold)),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            '${row.fromName} → ${row.toName} • ${fmt.format(row.createdAt.toLocal())}',
            style: const TextStyle(color: kTextSecondary, fontSize: 10),
          ),
          Text(
            'Periode: ${fmt.format(row.periodStart.toLocal())} – ${fmt.format(row.periodEnd.toLocal())}',
            style: const TextStyle(color: kTextSecondary, fontSize: 9),
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              Text(_rupiah(row.amount),
                  style: TextStyle(
                      color: color, fontSize: 15, fontWeight: FontWeight.bold)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${row.sourceCount} sumber • kas sendiri ${_rupiah(row.ownCash)}'
                  '${row.cashierCash > 0 ? ' • setoran kasir ${_rupiah(row.cashierCash)}' : ''}',
                  style: const TextStyle(color: kTextSecondary, fontSize: 9),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          if (row.confirmedByName.isNotEmpty)
            Text(
              'Dikonfirmasi: ${row.confirmedByName}'
              '${row.confirmedAt != null ? ' • ${fmt.format(row.confirmedAt!.toLocal())}' : ''}',
              style: const TextStyle(color: kTextSecondary, fontSize: 9),
            ),
          if (row.notes.isNotEmpty)
            Text(row.notes,
                style: const TextStyle(color: kTextSecondary, fontSize: 9)),
        ],
      ),
    );
  }

  Widget _handoverTile(DepositHandoverItem row) {
    final fmt = DateFormat('dd MMM yyyy HH:mm', 'id');
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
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
                        fontSize: 11,
                        fontWeight: FontWeight.w600)),
              ),
              Text(row.statusLabel,
                  style: const TextStyle(color: kTextSecondary, fontSize: 9)),
            ],
          ),
          Text(
            '${_rupiah(row.amount)} • ${fmt.format(row.createdAt.toLocal())}',
            style: const TextStyle(color: kTextSecondary, fontSize: 10),
          ),
          if (row.notes.isNotEmpty)
            Text(row.notes,
                style: const TextStyle(color: kTextSecondary, fontSize: 9)),
        ],
      ),
    );
  }

  Widget _error(String message) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const Icon(Icons.error_outline, color: kErrorColor, size: 40),
            const SizedBox(height: 10),
            Text(message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: kTextSecondary)),
            const SizedBox(height: 12),
            ElevatedButton(onPressed: _load, child: const Text('Coba Lagi')),
          ],
        ),
      );

  Widget _empty(String message) => Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Text(message,
              style: const TextStyle(color: kTextSecondary, fontSize: 12)),
        ),
      );
}

final _rupiahFmt =
    NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);
String _rupiah(num value) => _rupiahFmt.format(value);
