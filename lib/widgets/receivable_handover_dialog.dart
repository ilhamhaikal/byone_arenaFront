import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../config/app_theme.dart';
import '../models/receivable_model.dart';
import '../services/receivable_service.dart';
import '../utils/app_dialog.dart';

final _rupiahFmt = NumberFormat.currency(
    locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);

String _rupiah(num value) => _rupiahFmt.format(value);

Future<bool> showReceivableHandoverDialog(
  BuildContext context, {
  String? suggestedTargetId,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        ReceivableHandoverDialog(suggestedTargetId: suggestedTargetId),
  );
  return result == true;
}

class ReceivableHandoverDialog extends StatefulWidget {
  final String? suggestedTargetId;

  const ReceivableHandoverDialog({super.key, this.suggestedTargetId});

  @override
  State<ReceivableHandoverDialog> createState() =>
      _ReceivableHandoverDialogState();
}

class _ReceivableHandoverDialogState extends State<ReceivableHandoverDialog> {
  final ReceivableService _service = ReceivableService();
  final TextEditingController _notes = TextEditingController();
  final Set<String> _selected = {};

  List<ReceivableItem> _items = [];
  List<ReceivableTarget> _targets = [];
  String? _toUserId;
  bool _loading = true;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _service.list(),
        _service.targets(),
      ]);
      if (!mounted) return;
      final list = results[0] as ReceivableListModel;
      final targets = results[1] as ReceivableTargetsModel;
      setState(() {
        _items = list.items;
        _selected
          ..clear()
          ..addAll(_items.map((e) => e.paymentId));
        _targets = targets.targets;
        final suggested = targets.suggested?.id;
        final preferred = widget.suggestedTargetId ?? suggested;
        _toUserId = _targets.any((t) => t.id == preferred)
            ? preferred
            : (_targets.isNotEmpty ? _targets.first.id : null);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  double get _selectedTotal => _items
      .where((e) => _selected.contains(e.paymentId))
      .fold(0, (sum, e) => sum + e.amount);

  Future<void> _submit() async {
    if (_selected.isEmpty || _toUserId == null) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await _service.handover(
        paymentIds: _selected.toList(),
        toUserId: _toUserId!,
        notes: _notes.text.trim(),
      );
      if (!mounted) return;
      await showSuccessDialog(
        '${_selected.length} piutang senilai ${_rupiah(_selectedTotal)} '
        'berhasil diserahterimakan.',
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _showHistory() async {
    await showDialog<void>(
      context: context,
      builder: (_) => const _HandoverHistoryDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: kSurface,
      title: Row(
        children: [
          const Icon(Icons.swap_horiz_rounded, color: kAccentPurple, size: 22),
          const SizedBox(width: 8),
          const Expanded(
            child: Text('Serah Terima Piutang',
                style: TextStyle(color: kTextPrimary, fontSize: 16)),
          ),
          IconButton(
            tooltip: 'Riwayat serah terima',
            onPressed: _showHistory,
            icon: const Icon(Icons.history_rounded,
                color: kTextSecondary, size: 20),
          ),
        ],
      ),
      content: SizedBox(
        width: 560,
        child: _loading
            ? const Padding(
                padding: EdgeInsets.all(28),
                child: Center(
                    child: CircularProgressIndicator(color: kPrimaryBlue)),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Piutang belum dibayar bukan kas. Serah terima hanya '
                    'memindahkan tanggung jawab penagihan ke kasir berikutnya '
                    'atau admin.',
                    style: TextStyle(color: kTextSecondary, fontSize: 11),
                  ),
                  const SizedBox(height: 10),
                  if (_items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 18),
                      child: Text('Tidak ada piutang pending.',
                          style: TextStyle(color: kTextSecondary)),
                    )
                  else ...[
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 260),
                      child: ListView(
                        shrinkWrap: true,
                        children: _items.map(_itemTile).toList(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Text('Dipilih: ${_selected.length}',
                            style: const TextStyle(
                                color: kTextSecondary, fontSize: 11)),
                        const Spacer(),
                        Text(_rupiah(_selectedTotal),
                            style: const TextStyle(
                                color: kSuccessColor,
                                fontWeight: FontWeight.bold,
                                fontSize: 14)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _toUserId,
                      decoration: const InputDecoration(
                        labelText: 'Serahkan kepada',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: _targets
                          .map((t) => DropdownMenuItem(
                                value: t.id,
                                child: Text('${t.name} (${t.roleLabel})'),
                              ))
                          .toList(),
                      onChanged: (value) => setState(() => _toUserId = value),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _notes,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Catatan (opsional)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ],
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_error!,
                          style: const TextStyle(
                              color: kErrorColor, fontSize: 11)),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.pop(context, false),
          child: const Text('Batal'),
        ),
        ElevatedButton(
          onPressed: _submitting ||
                  _items.isEmpty ||
                  _selected.isEmpty ||
                  _toUserId == null
              ? null
              : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : Text('Serah Terima (${_selected.length})'),
        ),
      ],
    );
  }

  Widget _itemTile(ReceivableItem item) {
    final checked = _selected.contains(item.paymentId);
    final who = item.consoleName.isNotEmpty ? item.consoleName : 'Sesi';
    final customer =
        item.customerName.isNotEmpty ? ' • ${item.customerName}' : '';
    return CheckboxListTile(
      value: checked,
      onChanged: _submitting
          ? null
          : (value) => setState(() {
                if (value == true) {
                  _selected.add(item.paymentId);
                } else {
                  _selected.remove(item.paymentId);
                }
              }),
      dense: true,
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      title: Text('$who$customer',
          style: const TextStyle(color: kTextPrimary, fontSize: 12)),
      subtitle: Text(
        '${_rupiah(item.amount)} • ${item.responsibleName.isEmpty ? item.createdByName : item.responsibleName}'
        ' • ${DateFormat('dd MMM HH:mm', 'id').format(item.createdAt)}',
        style: const TextStyle(color: kTextSecondary, fontSize: 10),
      ),
    );
  }
}

class _HandoverHistoryDialog extends StatefulWidget {
  const _HandoverHistoryDialog();

  @override
  State<_HandoverHistoryDialog> createState() => _HandoverHistoryDialogState();
}

class _HandoverHistoryDialogState extends State<_HandoverHistoryDialog> {
  final ReceivableService _service = ReceivableService();
  List<HandoverHistoryItem> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await _service.history();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: kSurface,
      title: const Text('Riwayat Serah Terima',
          style: TextStyle(color: kTextPrimary, fontSize: 16)),
      content: SizedBox(
        width: 480,
        child: _loading
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                    child: CircularProgressIndicator(color: kPrimaryBlue)),
              )
            : _error != null
                ? Text(_error!, style: const TextStyle(color: kErrorColor))
                : _items.isEmpty
                    ? const Text('Belum ada serah terima.',
                        style: TextStyle(color: kTextSecondary))
                    : ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 360),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: _items.length,
                          separatorBuilder: (_, __) =>
                              const Divider(color: kBorderColor, height: 12),
                          itemBuilder: (_, index) {
                            final item = _items[index];
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${item.fromName} → ${item.toName}',
                                  style: const TextStyle(
                                      color: kTextPrimary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600),
                                ),
                                Text(
                                  '${_rupiah(item.amount)} • ${item.statusLabel} • '
                                  '${DateFormat('dd MMM yyyy HH:mm', 'id').format(item.createdAt)}',
                                  style: const TextStyle(
                                      color: kTextSecondary, fontSize: 10),
                                ),
                                if (item.notes.isNotEmpty)
                                  Text(item.notes,
                                      style: const TextStyle(
                                          color: kTextSecondary, fontSize: 10)),
                              ],
                            );
                          },
                        ),
                      ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Tutup'),
        ),
      ],
    );
  }
}
