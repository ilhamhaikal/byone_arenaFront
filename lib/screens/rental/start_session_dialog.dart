import 'package:flutter/material.dart';
import '../receipt/receipt_dialog.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../config/app_theme.dart';
import '../../models/console_model.dart';
import '../../models/console_overview_model.dart';
import '../../models/customer_model.dart';
import '../../models/price_preview_model.dart';
import '../../providers/console_provider.dart';
import '../../providers/promo_provider.dart';
import '../../widgets/payment_method_selector.dart';
import '../../providers/customer_provider.dart';
import '../../providers/session_provider.dart';
import '../../providers/voucher_provider.dart';
import '../../providers/rental_package_provider.dart';
import '../../services/console_service.dart';
import '../../models/voucher_model.dart';
import '../../models/rental_package_model.dart';

import '../../utils/app_dialog.dart';

import '../../utils/responsive.dart';

class StartSessionDialog extends StatefulWidget {
  /// Jika diisi, konsol sudah terpilih dari panel (skip dropdown)
  final ConsoleOverviewModel? preselectedConsole;

  const StartSessionDialog({super.key, this.preselectedConsole});

  @override
  State<StartSessionDialog> createState() => _StartSessionDialogState();
}

class _StartSessionDialogState extends State<StartSessionDialog> {
  final _formKey = GlobalKey<FormState>();
  final _customerSearchCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _cashCtrl = TextEditingController();
  final _voucherCodeCtrl = TextEditingController();
  final _hoursCtrl = TextEditingController(text: '0');
  final _minutesCtrl = TextEditingController(text: '0');

  ConsoleModel? _selectedConsole;
  CustomerModel? _selectedCustomer;
  bool _isLoading = false;
  bool _loadingConsoles = false;
  bool _isValidatingVoucher = false;
  List<ConsoleModel> _availableConsoles = [];
  VoucherModel? _voucher;
  String? _voucherError;

  // ── Bank Waktu & Poin Loyalitas ──
  Map<String, dynamic>? _loyaltyData;
  bool _loadingLoyalty = false;
  int _useTimeBankMinutes = 0;
  int _redeemPointUnits = 0;

  // ── Price preview dari backend ──
  final ConsoleService _consoleService = ConsoleService();
  PricePreviewModel? _pricePreview;
  bool _loadingPrice = false;

  // ── Mode paket (begadang dll) ──
  bool _usePackage = false;
  RentalPackageModel? _selectedPackage;
  bool _usePackagePoints = false;

  // ── Mode tanpa jam (bebas main, tagihan pending saat selesai) ──
  bool _openEnded = false;

  // ── Promo bonus waktu (mis. weekend) ──
  bool _usePromoBonus = false;

  // ── Metode pembayaran: cash (default) atau qris ──
  String _paymentMethod = PaymentMethodSelector.cash;

  // ── Bayar di awal atau bayar nanti (pending/piutang) ──
  bool _payNow = true;

  bool get _hasPreselected => widget.preselectedConsole != null;

  /// Durasi dalam menit dari input jam & menit (boleh 0 — kalau pakai bank waktu / poin saja)
  int get _bookedDurationMinutes {
    final h = int.tryParse(_hoursCtrl.text) ?? 0;
    final m = int.tryParse(_minutesCtrl.text) ?? 0;
    final mins = h * 60 + m;
    return mins.clamp(0, 10080); // max 7 hari
  }

  /// Promo bonus hanya berlaku untuk sesi biasa (bukan paket) dan bila durasi
  /// yang dibayar memenuhi syarat minimal.
  bool get _promoEligible {
    final rule = context.read<PromoProvider>().activeFor(
          isMember: _selectedCustomer?.isMember ?? false,
        );
    return rule != null &&
        !_usePackage &&
        !_openEnded &&
        _bookedDurationMinutes >= rule.minPaidMinutes;
  }

  /// Label durasi untuk tampilan
  String get _durationLabel {
    final m = _bookedDurationMinutes;
    if (m == 0) return '0 menit';
    if (m < 60) return '$m menit';
    final h = m ~/ 60;
    final rem = m % 60;
    return rem > 0 ? '$h jam $rem menit' : '$h jam';
  }

  double get _pricePerHour => _hasPreselected
      ? widget.preselectedConsole!.pricePerHour
      : (_selectedConsole?.pricePerHour ?? 0);

  /// Gunakan harga dari backend (tier-aware), fallback ke kalkulasi manual.
  /// Saat mode paket, harga flat dari paket.
  double get _baseAmount {
    if (_usePackage && _selectedPackage != null) return _selectedPackage!.price;
    return _pricePreview?.baseAmount ?? _subtotal;
  }

  /// Subtotal manual (flat rate) — hanya fallback
  double get _subtotal => _pricePerHour * (_bookedDurationMinutes / 60);

  /// Diskon otomatis dari aturan diskon (happy hour, member, dll)
  double get _autoDiscountAmount => _pricePreview?.autoDiscount ?? 0;

  /// Hitung diskon dari voucher (jika valid dan memenuhi minPurchase)
  double get _discountAmount {
    if (_voucher == null) return 0;
    final base = _baseAmount;
    if (_voucher!.minPurchase != null && base < _voucher!.minPurchase!) {
      return 0;
    }
    switch (_voucher!.discountType) {
      case 'fixed_amount':
        return _voucher!.discountValue;
      case 'percentage':
        final d = base * _voucher!.discountValue / 100;
        if (_voucher!.maxDiscount != null &&
            _voucher!.maxDiscount! > 0 &&
            d > _voucher!.maxDiscount!) {
          return _voucher!.maxDiscount!;
        }
        return d;
      default:
        return 0;
    }
  }

  double get _finalPrice {
    if (_isUnlimited) return _voucher?.discountValue ?? 0;
    // Mode paket → harga flat paket (tanpa diskon per jam)
    if (_usePackage && _selectedPackage != null) return _selectedPackage!.price;
    // Dibulatkan ke rupiah utuh — konsisten dengan backend (CalculatePrice)
    // dan mencegah selisih fraksional yang membuat validasi "uang kurang"
    // salah meski nominal cash sama dengan yang ditampilkan.
    return (_baseAmount - _autoDiscountAmount - _discountAmount)
        .clamp(0, double.infinity)
        .roundToDouble();
  }

  /// Total menit bonus dari bank waktu + tukar poin
  int get _totalBonusMinutes {
    final loyalty = _loyaltyData;
    final redeemMins = loyalty?['pointRedeemMinutes'] as int? ?? 60;
    return _useTimeBankMinutes + _redeemPointUnits * redeemMins;
  }

  /// Sesi tanpa pembayaran: gratis dari bank waktu/poin, ATAU harga akhir 0
  /// (mis. voucher diskon 100% / nominal voucher >= harga).
  bool get _isFreeSession {
    if (_usePackage || _isUnlimited || _openEnded) return false;
    if (_bookedDurationMinutes == 0 && _totalBonusMinutes > 0) return true;
    return _finalPrice <= 0;
  }

  /// Apakah voucher yang dipakai bertipe unlimited_play (main sepuasnya)
  bool get _isUnlimited => _voucher?.discountType == 'unlimited_play';

  double get _cashReceivedAmt => _isFreeSession
      ? 0
      : (double.tryParse(_cashCtrl.text.replaceAll(',', '')) ?? 0);
  double get _change =>
      (_cashReceivedAmt - _finalPrice).clamp(0, double.infinity);
  bool get _isEnough => _finalPrice > 0 && _cashReceivedAmt >= _finalPrice;

  // ── Poin untuk menutup kekurangan paket ──
  int get _pointsPer10k => (_loyaltyData?['pointsPer10k'] as int?) ?? 30;
  int get _minPointShortfall => (_loyaltyData?['minShortfall'] as int?) ?? 3000;
  int get _customerPoints =>
      (_loyaltyData?['loyaltyPoints'] as int?) ??
      _selectedCustomer?.loyaltyPoints ??
      0;
  double get _packageShortfall =>
      (_finalPrice - _cashReceivedAmt).clamp(0, double.infinity);
  int get _packagePointsNeeded {
    if (!_usePackage || _packageShortfall <= 0) return 0;
    final raw = (_packageShortfall / 10000.0) * _pointsPer10k;
    final needed = raw.ceil();
    return needed < 1 ? 1 : needed;
  }

  bool get _isMemberSelected => _selectedCustomer?.isMember == true;
  bool get _packagePointsEligible =>
      _usePackage &&
      _selectedPackage != null &&
      _isMemberSelected &&
      _packageShortfall > _minPointShortfall &&
      _customerPoints >= _packagePointsNeeded;
  int get _packageEarnedPoints {
    if (!_usePackage || _selectedPackage == null) return 0;
    final minutes = _selectedPackage!.durationMinutes;
    return minutes <= 0 ? 0 : (minutes / 60.0).ceil();
  }

  @override
  void initState() {
    context.read<RentalPackageProvider>().load();
    super.initState();
    if (!_hasPreselected) _loadAvailableConsoles();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<PromoProvider>().loadActive();
      // Pastikan daftar pelanggan/member fresh saat dialog dibuka. Sebelumnya
      // dialog hanya memakai cache dashboard, sehingga member yang baru
      // ditambahkan (mis. Adam) tidak muncul untuk kasir.
      context.read<CustomerProvider>().loadAll();
      _fetchPricePreview();
    });
  }

  @override
  void dispose() {
    _customerSearchCtrl.dispose();
    _notesCtrl.dispose();
    _cashCtrl.dispose();
    _voucherCodeCtrl.dispose();
    _hoursCtrl.dispose();
    _minutesCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAvailableConsoles() async {
    setState(() => _loadingConsoles = true);
    try {
      final provider = context.read<ConsoleProvider>();
      await provider.loadAvailable();
      setState(() => _availableConsoles = provider.available);
    } catch (_) {
      setState(() => _availableConsoles = []);
    } finally {
      setState(() => _loadingConsoles = false);
    }
  }

  /// Panggil GET /api/v1/consoles/{id}/price untuk kalkulasi tier-aware
  Future<void> _fetchPricePreview() async {
    final consoleId =
        _hasPreselected ? widget.preselectedConsole!.id : _selectedConsole?.id;
    if (consoleId == null || _bookedDurationMinutes < 1) return;

    setState(() => _loadingPrice = true);
    try {
      final preview = await _consoleService.getPrice(
        consoleId,
        durationMinutes: _bookedDurationMinutes,
        voucherCode: _voucherCodeCtrl.text.trim().isNotEmpty
            ? _voucherCodeCtrl.text.trim()
            : null,
        customerId: _selectedCustomer?.id,
      );
      if (mounted) setState(() => _pricePreview = preview);
    } catch (_) {
      _pricePreview = null; // fallback ke kalkulasi manual
    } finally {
      if (mounted) setState(() => _loadingPrice = false);
    }
  }

  Future<void> _validateVoucher() async {
    final code = _voucherCodeCtrl.text.trim();
    if (code.isEmpty) {
      setState(() {
        _voucher = null;
        _voucherError = null;
      });
      return;
    }
    setState(() => _isValidatingVoucher = true);
    final voucher =
        await context.read<VoucherProvider>().validateVoucherByCode(code);
    if (!mounted) return;
    setState(() {
      _isValidatingVoucher = false;
      if (voucher != null && voucher.isAvailable) {
        _voucher = voucher;
        _voucherError = null;
      } else {
        _voucher = null;
        _voucherError = 'Voucher tidak valid atau sudah tidak aktif';
      }
    });
  }

  Future<void> _fetchLoyaltyInfo(String customerId) async {
    setState(() => _loadingLoyalty = true);
    try {
      final provider = context.read<CustomerProvider>();
      await provider.loadLoyalty(customerId);
      if (mounted) {
        setState(() {
          _loyaltyData = provider.loyaltyData;
          // Default: pakai saldo bank waktu lebih dulu (maksimal sebesar durasi
          // yang dipesan). Member tetap bisa mengurangi / reset manual.
          final bal = (_loyaltyData?['timeBalanceMinutes'] as int?) ?? 0;
          final booked = _bookedDurationMinutes;
          _useTimeBankMinutes =
              (bal > 0 && booked > 0) ? (booked < bal ? booked : bal) : 0;
        });
      }
    } catch (_) {
      _loyaltyData = null;
    } finally {
      if (mounted) setState(() => _loadingLoyalty = false);
    }
  }

  Future<void> _startOpenSession() async {
    final consoleName = _hasPreselected
        ? widget.preselectedConsole!.name
        : _selectedConsole!.name;
    final consoleId =
        _hasPreselected ? widget.preselectedConsole!.id : _selectedConsole!.id;
    final notes =
        _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim();
    final rate = _pricePerHour;
    final fmt = NumberFormat('#,###', 'id');

    setState(() => _isLoading = true);
    final session = await context.read<SessionProvider>().startOpen(
          consoleId: consoleId,
          customerId: _selectedCustomer?.id,
          notes: notes,
        );
    setState(() => _isLoading = false);
    if (!mounted) return;
    if (session == null) {
      showErrorDialog(
          context.read<SessionProvider>().error ?? 'Gagal memulai sesi');
      return;
    }

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.all_inclusive_rounded, color: kAccentPurple, size: 24),
            SizedBox(width: 10),
            Text('Sesi Tanpa Jam Dimulai'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _infoRow('Konsol', consoleName),
            const SizedBox(height: 6),
            _infoRow('Tarif', 'Rp ${fmt.format(rate.toInt())}/jam'),
            if (_selectedCustomer != null) ...[
              const SizedBox(height: 6),
              _infoRow('Pelanggan', _selectedCustomer!.name),
            ],
            const SizedBox(height: 10),
            const Text(
              'Tagihan belum dibuat. Saat sesi diakhiri, sistem menghitung '
              'waktu bermain efektif (pause tidak dihitung), membulatkan ke '
              'atas Rp500, lalu membuat tagihan pending.',
              style: TextStyle(color: kTextSecondary, fontSize: 11),
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Mengerti'),
          ),
        ],
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  Future<void> _start() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_hasPreselected && _selectedConsole == null) {
      showErrorDialog('Pilih konsol terlebih dahulu');
      return;
    }

    if (_openEnded) {
      await _startOpenSession();
      return;
    }

    // Validasi total menit (bayar + bonus) minimal 1 — kecuali unlimited (SP handle)
    if (!_isUnlimited && !_usePackage) {
      final totalMinutes = _bookedDurationMinutes + _totalBonusMinutes;
      if (totalMinutes < 1) {
        showErrorDialog('Minimal 1 menit (durasi bayar atau bonus)');
        return;
      }
    }

    // Mode paket wajib memilih paket
    if (_usePackage && _selectedPackage == null) {
      showErrorDialog('Pilih paket terlebih dahulu');
      return;
    }
    if (_usePackage &&
        _selectedPackage != null &&
        !_selectedPackage!.isAvailableToday) {
      showErrorDialog(
          'Paket ${_selectedPackage!.name} tidak tersedia hari ini. '
          'Hari aktif: ${_selectedPackage!.daysLabel}.');
      return;
    }

    final fmt = NumberFormat('#,###', 'id');

    // Validasi pembayaran paket (tunai, atau tunai + poin).
    if (_usePackage) {
      if (_cashCtrl.text.trim().isEmpty) {
        showErrorDialog('Masukkan jumlah uang yang diterima');
        return;
      }
      if (_usePackagePoints) {
        if (!_isMemberSelected) {
          showErrorDialog('Pilih member terlebih dahulu untuk memakai poin');
          return;
        }
        if (_packageShortfall > 0 && _packageShortfall <= _minPointShortfall) {
          showErrorDialog(
              'Kekurangan Rp ${fmt.format(_packageShortfall.toInt())}. '
              'Poin hanya bisa dipakai jika kekurangan lebih dari '
              'Rp ${fmt.format(_minPointShortfall)}.');
          return;
        }
        if (_packageShortfall > 0 && _customerPoints < _packagePointsNeeded) {
          showErrorDialog('Poin tidak cukup. Butuh $_packagePointsNeeded poin, '
              'saldo $_customerPoints poin.');
          return;
        }
      } else if (_cashReceivedAmt < _finalPrice) {
        final bisaPoin = _isMemberSelected &&
            _packageShortfall > _minPointShortfall &&
            _customerPoints >= _packagePointsNeeded;
        showErrorDialog(bisaPoin
            ? 'Uang kurang Rp ${fmt.format(_packageShortfall.toInt())}. '
                'Aktifkan "Gunakan poin" atau tambah uang tunai.'
            : 'Uang kurang! Total: Rp ${fmt.format(_finalPrice.toInt())}');
        return;
      }
    } else if (_payNow &&
        !_isFreeSession &&
        !_isUnlimited &&
        _paymentMethod == PaymentMethodSelector.cash) {
      if (_cashCtrl.text.trim().isEmpty || _cashReceivedAmt <= 0) {
        showErrorDialog('Masukkan jumlah uang yang diterima');
        return;
      }
      if (!_isEnough) {
        showErrorDialog(
            'Uang kurang! Total: Rp ${fmt.format(_finalPrice.toInt())}');
        return;
      }
    }

    setState(() => _isLoading = true);

    final consoleId =
        _hasPreselected ? widget.preselectedConsole!.id : _selectedConsole!.id;

    final notes =
        _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim();

    final session = _usePackage
        ? await context.read<SessionProvider>().startWithPackage(
              consoleId: consoleId,
              packageId: _selectedPackage!.id,
              cashReceived: _cashReceivedAmt,
              customerId: _selectedCustomer?.id,
              notes: notes,
              usePoints: _usePackagePoints,
            )
        : await context.read<SessionProvider>().start(
              consoleId: consoleId,
              bookedDurationMinutes: _bookedDurationMinutes,
              cashReceived:
                  _payNow && _paymentMethod == PaymentMethodSelector.cash
                      ? _cashReceivedAmt
                      : 0,
              paymentMethod: _paymentMethod,
              payNow: _payNow && !_isFreeSession,
              customerId: _selectedCustomer?.id,
              notes: notes,
              voucherCode: _voucherCodeCtrl.text.trim().isEmpty
                  ? null
                  : _voucherCodeCtrl.text.trim(),
              useTimeBankMinutes: _useTimeBankMinutes,
              redeemPointUnits: _redeemPointUnits,
              usePromoBonus: _usePromoBonus && _promoEligible,
            );

    setState(() => _isLoading = false);
    if (mounted) {
      if (session != null) {
        final fmt = NumberFormat('#,###', 'id');
        // Tangkap SEMUA nilai sebelum Navigator.pop — setelah pop,
        // state/controller mulai di-dispose dan getter bisa return 0/null.
        final capturedConsoleName = _hasPreselected
            ? widget.preselectedConsole!.name
            : _selectedConsole!.name;
        final capturedDuration = _usePackage
            ? (_selectedPackage?.durationMinutes ?? 0)
            : _bookedDurationMinutes;
        final capturedDurationLabel = _usePackage
            ? (_selectedPackage?.name ?? 'Paket')
            : '$capturedDuration menit';
        final capturedCustomerName = _selectedCustomer?.name;
        final capturedFinalPrice = _finalPrice;
        final capturedChange = _change;
        final capturedPackagePoints = _usePackage ? session.pointsRedeemed : 0;
        final capturedEarnedPoints = _usePackage ? session.pointsEarned : 0;
        final capturedCashPaid =
            _cashReceivedAmt.clamp(0, capturedFinalPrice).toDouble();
        final capturedPointsValue = capturedPackagePoints > 0
            ? (capturedFinalPrice - capturedCashPaid)
            : 0.0;
        final capturedUsePoints = capturedPackagePoints > 0;
        final capturedUangPas = capturedChange <= 0 && !capturedUsePoints;
        final capturedPayLater = !_payNow && !_isFreeSession && !_usePackage;
        final capturedPointsPaymentLabel = capturedUsePoints
            ? (capturedCashPaid > 0
                ? 'Tunai Rp ${fmt.format(capturedCashPaid.toInt())} + '
                    '$capturedPackagePoints poin '
                    '(Rp ${fmt.format(capturedPointsValue.toInt())})'
                : '$capturedPackagePoints poin '
                    '(Rp ${fmt.format(capturedPointsValue.toInt())})')
            : '';

        // Tampilkan dialog sukses DULU (sebelum pop, agar context masih valid)
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (successCtx) => AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    gradient: kGradientGreen,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.check_rounded,
                      color: Colors.white, size: 24),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text('Sesi Berhasil Dimulai!',
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Colors.white)),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _infoRow('Konsol', capturedConsoleName),
                const SizedBox(height: 6),
                _infoRow('Durasi', capturedDurationLabel),
                if (capturedCustomerName != null) ...[
                  const SizedBox(height: 6),
                  _infoRow('Pelanggan', capturedCustomerName),
                ],
                const SizedBox(height: 6),
                _infoRow(
                    'Total', 'Rp ${fmt.format(capturedFinalPrice.toInt())}'),
                if (capturedUsePoints) ...[
                  const SizedBox(height: 6),
                  _infoRow('Poin',
                      '$capturedPackagePoints dipakai • +$capturedEarnedPoints didapat'),
                ],
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: capturedPayLater
                        ? kWarningColor.withAlpha(25)
                        : (capturedUsePoints
                            ? kAccentPurple.withAlpha(25)
                            : (capturedUangPas
                                ? kPrimaryBlue.withAlpha(25)
                                : kSuccessColor.withAlpha(25))),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: capturedPayLater
                          ? kWarningColor.withAlpha(80)
                          : (capturedUsePoints
                              ? kAccentPurple.withAlpha(80)
                              : (capturedUangPas
                                  ? kPrimaryBlue.withAlpha(80)
                                  : kSuccessColor.withAlpha(80))),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                          capturedPayLater
                              ? Icons.schedule_rounded
                              : (capturedUsePoints
                                  ? Icons.stars_rounded
                                  : (capturedUangPas
                                      ? Icons.balance_rounded
                                      : Icons.payments_rounded)),
                          color: capturedPayLater
                              ? kWarningColor
                              : (capturedUsePoints
                                  ? kAccentPurple
                                  : (capturedUangPas
                                      ? kPrimaryBlue
                                      : kSuccessColor)),
                          size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          capturedPayLater
                              ? 'Pembayaran Pending — Rp ${fmt.format(capturedFinalPrice.toInt())} dicatat sebagai piutang kasir'
                              : (capturedUsePoints
                                  ? 'Dibayar: $capturedPointsPaymentLabel'
                                  : (capturedUangPas
                                      ? 'Uang Pas — tidak ada kembalian'
                                      : 'Kembalian: Rp ${fmt.format(capturedChange.toInt())}')),
                          style: TextStyle(
                            color: capturedPayLater
                                ? kWarningColor
                                : (capturedUsePoints
                                    ? kAccentPurple
                                    : (capturedUangPas
                                        ? kPrimaryBlue
                                        : kSuccessColor)),
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              ElevatedButton.icon(
                onPressed: () async {
                  Navigator.of(successCtx).pop(); // tutup dialog sukses
                  await showSessionReceiptDialog(
                    context,
                    sessionId: session.id,
                    title: 'Struk Sesi Baru',
                  );
                  if (mounted) {
                    Navigator.of(context).pop(); // tutup dialog start session
                  }
                },
                icon: const Icon(Icons.receipt_long_rounded, size: 16),
                label: const Text('Lihat Struk'),
              ),
            ],
          ),
        );
      } else {
        showErrorDialog(
            context.read<SessionProvider>().error ?? 'Gagal memulai sesi');
      }
    }
  }

  Widget _infoRow(String label, String value) {
    return Row(
      children: [
        SizedBox(
          width: 80,
          child: Text(label,
              style: const TextStyle(color: kTextSecondary, fontSize: 13)),
        ),
        Expanded(
          child: Text(value,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600)),
        ),
      ],
    );
  }

  LinearGradient _typeGrad(String type) {
    switch (type) {
      case 'PS5':
        return kGradientPurple;
      case 'PS3':
      case 'Switch':
        return kGradientPink;
      case 'AndroidTV':
        return kGradientGreen;
      default:
        return kGradientBlue;
    }
  }

  Color _typeColor(String type) {
    switch (type) {
      case 'PS5':
        return kAccentPurple;
      case 'PS3':
      case 'Switch':
        return kNeonPink;
      case 'AndroidTV':
        return kSuccessColor;
      default:
        return kPrimaryBlue;
    }
  }

  @override
  Widget build(BuildContext context) {
    final fmt =
        NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);

    return AlertDialog(
      title: const Text('Mulai Sesi Baru'),
      content: SizedBox(
        width: Responsive.dialogWidth(context, max: 440.0),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Pilih Konsol ─────────────────────────────────────────
                const Text('Konsol',
                    style: TextStyle(color: kTextSecondary, fontSize: 12)),
                const SizedBox(height: 8),
                if (_hasPreselected)
                  _buildPreselectedConsole(fmt)
                else
                  _buildConsoleDropdown(),

                const SizedBox(height: 16),
                const Divider(color: kBorderColor),

                // ── Mode: Per Jam / Paket / Tanpa Jam ───────────────────
                const Text('Jenis Sewa',
                    style: TextStyle(color: kTextSecondary, fontSize: 12)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label:
                          const Text('Per Jam', style: TextStyle(fontSize: 11)),
                      selected: !_usePackage && !_openEnded,
                      onSelected: (_) => setState(() {
                        _usePackage = false;
                        _openEnded = false;
                        _usePackagePoints = false;
                        _payNow = true;
                      }),
                    ),
                    ChoiceChip(
                      label:
                          const Text('Paket', style: TextStyle(fontSize: 11)),
                      selected: _usePackage,
                      onSelected: (_) {
                        setState(() {
                          _usePackage = true;
                          _openEnded = false;
                          _usePackagePoints = false;
                          _payNow = true;
                          _paymentMethod = PaymentMethodSelector.cash;
                        });
                        if (_selectedCustomer?.isMember == true &&
                            _loyaltyData == null) {
                          _fetchLoyaltyInfo(_selectedCustomer!.id);
                        }
                      },
                    ),
                    ChoiceChip(
                      label: const Text('Tanpa Jam',
                          style: TextStyle(fontSize: 11)),
                      selected: _openEnded,
                      onSelected: (_) => setState(() {
                        _openEnded = true;
                        _usePackage = false;
                        _usePackagePoints = false;
                        _useTimeBankMinutes = 0;
                        _redeemPointUnits = 0;
                        _usePromoBonus = false;
                        _payNow = false;
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                if (_openEnded)
                  _buildOpenEndedInfo()
                else if (_usePackage)
                  _buildPackageSelector()
                else ...[
                  // ── Durasi Sewa ───────────────────────────────────────────
                  const Text('Durasi Sewa',
                      style: TextStyle(color: kTextSecondary, fontSize: 12)),
                  const SizedBox(height: 8),
                  if (_isUnlimited)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            kAccentPurple.withAlpha(30),
                            kNeonPink.withAlpha(15)
                          ],
                        ),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: kAccentPurple.withAlpha(60)),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.all_inclusive_rounded,
                              color: kAccentPurple, size: 24),
                          SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('MAIN SEPUASNYA',
                                    style: TextStyle(
                                        color: kAccentPurple,
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold)),
                                Text(
                                    'Durasi maksimal 24 jam · Bisa diakhiri kapan saja',
                                    style: TextStyle(
                                        color: kTextSecondary, fontSize: 11)),
                              ],
                            ),
                          ),
                          Icon(Icons.check_circle,
                              color: kSuccessColor, size: 20),
                        ],
                      ),
                    )
                  else
                    _buildDurationInput(fmt),
                ],

                const SizedBox(height: 16),
                const Divider(color: kBorderColor),

                // ── Pelanggan (opsional) ──────────────────────────────────
                const Text('Pelanggan (Opsional)',
                    style: TextStyle(color: kTextSecondary, fontSize: 12)),
                const SizedBox(height: 8),
                if (_selectedCustomer != null) _buildSelectedCustomer(),
                _buildCustomerSearch(),

                // ── Bank Waktu & Poin Loyalitas (hanya untuk member) ──
                if (!_usePackage &&
                    !_openEnded &&
                    _selectedCustomer != null &&
                    _selectedCustomer!.isMember)
                  _buildTimeBankAndPoints(),

                // ── Bonus waktu promo (mis. weekend) ──────────────────────
                _buildPromoBonus(),

                const SizedBox(height: 12),
                // ── Catatan ───────────────────────────────────────────────
                TextField(
                  controller: _notesCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Catatan (opsional)',
                    prefixIcon: Icon(Icons.notes_outlined),
                  ),
                  maxLines: 2,
                ),

                const SizedBox(height: 16),
                const Divider(color: kBorderColor),

                // ── Ringkasan Biaya ───────────────────────────────────────
                const Text('Ringkasan Biaya',
                    style: TextStyle(color: kTextSecondary, fontSize: 12)),
                const SizedBox(height: 8),
                _buildCostSummary(fmt),

                const SizedBox(height: 16),
                const Divider(color: kBorderColor),

                // ── Waktu Pembayaran ──────────────────────────────────────
                if (!_isFreeSession &&
                    !_isUnlimited &&
                    !_usePackage &&
                    !_openEnded) ...[
                  const Text('Waktu Pembayaran',
                      style: TextStyle(color: kTextSecondary, fontSize: 12)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      ChoiceChip(
                        label: const Text('Bayar Sekarang',
                            style: TextStyle(fontSize: 11)),
                        selected: _payNow,
                        onSelected: (_) => setState(() => _payNow = true),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: const Text('Bayar Nanti',
                            style: TextStyle(fontSize: 11)),
                        selected: !_payNow,
                        onSelected: (_) => setState(() => _payNow = false),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],

                // ── Metode Pembayaran ─────────────────────────────────────
                // Paket hanya mendukung tunai / tunai + poin.
                if (_payNow &&
                    !_isFreeSession &&
                    !_isUnlimited &&
                    !_usePackage &&
                    !_openEnded) ...[
                  const Text('Metode Pembayaran',
                      style: TextStyle(color: kTextSecondary, fontSize: 12)),
                  const SizedBox(height: 8),
                  PaymentMethodSelector(
                    value: _paymentMethod,
                    onChanged: (v) => setState(() => _paymentMethod = v),
                  ),
                  const SizedBox(height: 14),
                ],
                const Text('Pembayaran',
                    style: TextStyle(color: kTextSecondary, fontSize: 12)),
                const SizedBox(height: 8),
                if (_isFreeSession)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: kSuccessColor.withAlpha(20),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: kSuccessColor.withAlpha(60)),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.check_circle_outline,
                            color: kSuccessColor, size: 20),
                        SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('GRATIS — Voucher / Bank Waktu / Poin',
                                  style: TextStyle(
                                      color: kSuccessColor,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600)),
                              Text(
                                  'Tidak ada pembayaran. Sesi langsung dimulai.',
                                  style: TextStyle(
                                      color: kTextSecondary, fontSize: 11)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                else if (_openEnded)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: kAccentPurple.withAlpha(20),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: kAccentPurple.withAlpha(70)),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.receipt_long_rounded,
                            color: kAccentPurple, size: 20),
                        SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Tagihan dibuat saat sesi selesai',
                                  style: TextStyle(
                                      color: kAccentPurple,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600)),
                              Text(
                                  'Pembayaran tercatat pending dan bisa dilunasi dari banner tagihan.',
                                  style: TextStyle(
                                      color: kTextSecondary, fontSize: 11)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                else if (!_payNow)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: kWarningColor.withAlpha(20),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: kWarningColor.withAlpha(70)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.schedule_rounded,
                            color: kWarningColor, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  'Bayar Nanti — Rp ${fmt.format(_finalPrice.toInt())}',
                                  style: const TextStyle(
                                      color: kWarningColor,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600)),
                              const Text(
                                  'Tagihan dicatat sebagai piutang kasir dan dibayar saat sesi berakhir.',
                                  style: TextStyle(
                                      color: kTextSecondary, fontSize: 11)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                else if (_paymentMethod == PaymentMethodSelector.qris)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: kAccentPurple.withAlpha(20),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: kAccentPurple.withAlpha(70)),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.qr_code_2_rounded,
                            color: kAccentPurple, size: 20),
                        SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Pembayaran QRIS',
                                  style: TextStyle(
                                      color: kAccentPurple,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600)),
                              Text(
                                  'Pastikan pelanggan sudah scan & membayar. Tidak ada kembalian.',
                                  style: TextStyle(
                                      color: kTextSecondary, fontSize: 11)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  StatefulBuilder(
                    builder: (ctx, setSt) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextFormField(
                          controller: _cashCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Uang Diterima *',
                            prefixIcon: Icon(Icons.payments_outlined),
                            hintText: '0',
                          ),
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) {
                              return 'Jumlah uang wajib diisi';
                            }
                            if (_usePackage && _usePackagePoints) {
                              if (_packageShortfall > 0 &&
                                  _packageShortfall <= _minPointShortfall) {
                                return 'Kekurangan minimal untuk poin '
                                    'Rp ${NumberFormat('#,###', 'id').format(_minPointShortfall)}';
                              }
                              if (_customerPoints < _packagePointsNeeded) {
                                return 'Poin tidak cukup';
                              }
                              return null;
                            }
                            if (_cashReceivedAmt < _finalPrice) {
                              return 'Uang kurang dari total';
                            }
                            return null;
                          },
                          onChanged: (_) {
                            setSt(() {});
                            setState(() {
                              if (_usePackage &&
                                  _usePackagePoints &&
                                  !_packagePointsEligible) {
                                _usePackagePoints = false;
                              }
                            });
                          },
                        ),
                        if (_cashReceivedAmt > 0 &&
                            _finalPrice > 0 &&
                            !(_usePackage && _usePackagePoints)) ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: _isEnough
                                  ? kSuccessColor.withAlpha(25)
                                  : kErrorColor.withAlpha(25),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: _isEnough
                                    ? kSuccessColor.withAlpha(80)
                                    : kErrorColor.withAlpha(80),
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  _isEnough ? 'Kembalian' : 'Kurang',
                                  style: TextStyle(
                                    color:
                                        _isEnough ? kSuccessColor : kErrorColor,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  fmt.format(_isEnough
                                      ? _change.toInt()
                                      : (_finalPrice - _cashReceivedAmt)
                                          .toInt()),
                                  style: TextStyle(
                                    color:
                                        _isEnough ? kSuccessColor : kErrorColor,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        // Voucher field with validation
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _voucherCodeCtrl,
                                decoration: InputDecoration(
                                  labelText: 'Kode Voucher (opsional)',
                                  prefixIcon: _isValidatingVoucher
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: Padding(
                                            padding: EdgeInsets.all(12),
                                            child: CircularProgressIndicator(
                                                strokeWidth: 2),
                                          ),
                                        )
                                      : const Icon(Icons.discount_outlined),
                                  suffixIcon: _voucher != null
                                      ? const Icon(Icons.check_circle,
                                          color: kSuccessColor, size: 18)
                                      : _voucherError != null
                                          ? const Icon(Icons.error,
                                              color: kErrorColor, size: 18)
                                          : null,
                                  hintText: 'DISKON10',
                                ),
                                textCapitalization:
                                    TextCapitalization.characters,
                                onChanged: (_) {
                                  // Debounce: validate after 500ms of no typing
                                  setState(() {
                                    _voucher = null;
                                    _voucherError = null;
                                  });
                                },
                                onSubmitted: (_) => _validateVoucher(),
                              ),
                            ),
                            if (_voucherCodeCtrl.text.trim().isNotEmpty) ...[
                              const SizedBox(width: 6),
                              InkWell(
                                onTap: () {
                                  _voucherCodeCtrl.clear();
                                  setState(() {
                                    _voucher = null;
                                    _voucherError = null;
                                  });
                                  context
                                      .read<VoucherProvider>()
                                      .clearValidation();
                                },
                                child: Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: kDeepBlack,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: kBorderColor),
                                  ),
                                  child: const Icon(Icons.close,
                                      size: 16, color: kTextSecondary),
                                ),
                              ),
                              const SizedBox(width: 6),
                              OutlinedButton(
                                onPressed: _isValidatingVoucher
                                    ? null
                                    : _validateVoucher,
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 10),
                                  minimumSize: Size.zero,
                                ),
                                child: const Text('Cek',
                                    style: TextStyle(fontSize: 12)),
                              ),
                            ],
                          ],
                        ),
                        if (_voucher != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            '✓ ${_voucher!.name} — ${_voucher!.displayValue}',
                            style: const TextStyle(
                                color: kSuccessColor, fontSize: 11),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal')),
        ElevatedButton.icon(
          onPressed: _isLoading ? null : _start,
          icon: const Icon(Icons.play_circle_outline_rounded, size: 18),
          label: _isLoading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white))
              : Text(_openEnded ? 'Mulai Tanpa Jam' : 'Mulai Sesi'),
        ),
      ],
    );
  }

  Widget _buildSpinnerArrow({
    required IconData icon,
    required VoidCallback? onTap,
    bool enabled = true,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: 60,
          height: 28,
          decoration: BoxDecoration(
            color: enabled
                ? kPrimaryBlue.withAlpha(30)
                : Colors.white.withAlpha(8),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: enabled
                  ? kPrimaryBlue.withAlpha(60)
                  : Colors.white.withAlpha(12),
            ),
          ),
          child: Icon(
            icon,
            size: 20,
            color: enabled ? kPrimaryBlue : kTextSecondary.withAlpha(60),
          ),
        ),
      ),
    );
  }

  Widget _buildPromoBonus() {
    final rule = context.watch<PromoProvider>().activeFor(
          isMember: _selectedCustomer?.isMember ?? false,
        );
    if (rule == null || _usePackage || _openEnded) {
      return const SizedBox.shrink();
    }

    final eligible = _bookedDurationMinutes >= rule.minPaidMinutes;
    final active = eligible && _usePromoBonus;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: (eligible ? kSuccessColor : kTextSecondary).withAlpha(15),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
                color:
                    (eligible ? kSuccessColor : kTextSecondary).withAlpha(60)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.card_giftcard_rounded,
                      size: 18,
                      color: eligible ? kSuccessColor : kTextSecondary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(rule.name,
                            style: const TextStyle(
                                color: kTextPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w600)),
                        Text(
                          '${rule.audienceLabel} • berlaku ${rule.daysLabel} • '
                          'min. ${rule.minPaidMinutes} menit',
                          style: const TextStyle(
                              color: kTextSecondary, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: active,
                    activeThumbColor: kSuccessColor,
                    onChanged: eligible
                        ? (v) => setState(() => _usePromoBonus = v)
                        : null,
                  ),
                ],
              ),
              if (!eligible)
                Padding(
                  padding: const EdgeInsets.only(left: 26, top: 2),
                  child: Text(
                    'Tambah durasi sampai ${rule.minPaidMinutes} menit untuk mendapat bonus '
                    '${rule.bonusMinutes} menit gratis.',
                    style: const TextStyle(color: kTextSecondary, fontSize: 11),
                  ),
                )
              else if (active)
                Padding(
                  padding: const EdgeInsets.only(left: 26, top: 2),
                  child: Text(
                    'Total bermain ${_bookedDurationMinutes + rule.bonusMinutes} menit '
                    '(+${rule.bonusMinutes} gratis). Harga tidak berubah.',
                    style: const TextStyle(color: kSuccessColor, fontSize: 11),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTimeBankAndPoints() {
    final loyalty = _loyaltyData;
    final timeBalance = loyalty?['timeBalanceMinutes'] as int? ?? 0;
    final pointsBalance = loyalty?['loyaltyPoints'] as int? ?? 0;
    final threshold = loyalty?['pointThreshold'] as int? ?? 15;
    final redeemMins = loyalty?['pointRedeemMinutes'] as int? ?? 60;
    final maxRedeem = loyalty?['maxRedeemUnits'] as int? ?? 0;

    if (_loadingLoyalty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: kAccentPurple)),
            SizedBox(width: 8),
            Text('Memuat saldo bank waktu & poin...',
                style: TextStyle(color: kTextSecondary, fontSize: 11)),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [kAccentPurple.withAlpha(20), kPrimaryBlue.withAlpha(10)],
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kAccentPurple.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              const Icon(Icons.hourglass_bottom_rounded,
                  size: 16, color: kAccentPurple),
              const SizedBox(width: 6),
              const Text('Bank Waktu & Poin Loyalitas',
                  style: TextStyle(
                      color: kAccentPurple,
                      fontSize: 12,
                      fontWeight: FontWeight.w600)),
              const Spacer(),
              if (loyalty == null)
                GestureDetector(
                  onTap: () => _fetchLoyaltyInfo(_selectedCustomer!.id),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.refresh_rounded,
                          size: 14, color: kPrimaryBlue),
                      SizedBox(width: 4),
                      Text('Muat ulang',
                          style: TextStyle(color: kPrimaryBlue, fontSize: 11)),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),

          // Info saldo
          Row(
            children: [
              // Bank Waktu
              Expanded(
                child: _loyaltyInfoCard(
                  icon: Icons.access_time_rounded,
                  label: 'Bank Waktu',
                  value: '$timeBalance menit',
                  color: kAccentPurple,
                ),
              ),
              const SizedBox(width: 10),
              // Poin Loyalitas
              Expanded(
                child: _loyaltyInfoCard(
                  icon: Icons.stars_rounded,
                  label: 'Poin Loyalitas',
                  value: '$pointsBalance poin',
                  color: kNeonPink,
                ),
              ),
            ],
          ),

          // Hanya tampilkan input jika saldo > 0
          if (timeBalance > 0 || maxRedeem > 0) ...[
            const SizedBox(height: 12),
            const Divider(color: kBorderColor, height: 1),

            // ── Input pakai bank waktu ──
            if (timeBalance > 0) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(Icons.access_time_rounded,
                      size: 14, color: kAccentPurple),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text('Pakai saldo bank waktu (gratis):',
                        style: TextStyle(color: kTextSecondary, fontSize: 11)),
                  ),
                  // Spinner
                  _buildSpinnerArrow(
                    icon: Icons.arrow_drop_down,
                    onTap: _useTimeBankMinutes > 0
                        ? () => setState(() {
                              _useTimeBankMinutes = (_useTimeBankMinutes - 10)
                                  .clamp(0, timeBalance);
                            })
                        : null,
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: kDeepBlack,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: kAccentPurple.withAlpha(60)),
                    ),
                    child: Text('$_useTimeBankMinutes menit',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 6),
                  _buildSpinnerArrow(
                    icon: Icons.arrow_drop_up,
                    onTap: _useTimeBankMinutes < timeBalance
                        ? () => setState(() {
                              _useTimeBankMinutes = (_useTimeBankMinutes + 10)
                                  .clamp(0, timeBalance);
                            })
                        : null,
                  ),
                ],
              ),
              // Quick set: all or none
              Padding(
                padding: const EdgeInsets.only(top: 4, left: 20),
                child: Row(
                  children: [
                    _loyaltyChip(
                        'Semua ($timeBalance mnt)',
                        () =>
                            setState(() => _useTimeBankMinutes = timeBalance)),
                    const SizedBox(width: 6),
                    _loyaltyChip(
                        'Reset', () => setState(() => _useTimeBankMinutes = 0)),
                  ],
                ),
              ),
            ],

            // ── Input tukar poin ──
            if (maxRedeem > 0) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  const Icon(Icons.stars_rounded, size: 14, color: kNeonPink),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Tukar poin → bonus menit:',
                            style:
                                TextStyle(color: kTextSecondary, fontSize: 11)),
                        Text(
                            '$threshold poin = $redeemMins menit (maks $maxRedeem×)',
                            style: const TextStyle(
                                color: kTextSecondary, fontSize: 10)),
                      ],
                    ),
                  ),
                  // Spinner
                  _buildSpinnerArrow(
                    icon: Icons.arrow_drop_down,
                    onTap: _redeemPointUnits > 0
                        ? () => setState(() {
                              _redeemPointUnits =
                                  (_redeemPointUnits - 1).clamp(0, maxRedeem);
                            })
                        : null,
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: kDeepBlack,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: kNeonPink.withAlpha(60)),
                    ),
                    child: Text(
                        '$_redeemPointUnits× → ${_redeemPointUnits * redeemMins} mnt',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 6),
                  _buildSpinnerArrow(
                    icon: Icons.arrow_drop_up,
                    onTap: _redeemPointUnits < maxRedeem
                        ? () => setState(() {
                              _redeemPointUnits =
                                  (_redeemPointUnits + 1).clamp(0, maxRedeem);
                            })
                        : null,
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4, left: 20),
                child: Row(
                  children: [
                    _loyaltyChip('Maks ($maxRedeem×)',
                        () => setState(() => _redeemPointUnits = maxRedeem)),
                    const SizedBox(width: 6),
                    _loyaltyChip(
                        'Reset', () => setState(() => _redeemPointUnits = 0)),
                  ],
                ),
              ),
            ],

            // Total bonus menit
            if (_useTimeBankMinutes > 0 || _redeemPointUnits > 0) ...[
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: kSuccessColor.withAlpha(20),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: kSuccessColor.withAlpha(60)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.auto_awesome_rounded,
                        size: 14, color: kSuccessColor),
                    const SizedBox(width: 6),
                    Text(
                      'Total bonus: ${_useTimeBankMinutes + _redeemPointUnits * redeemMins} menit gratis',
                      style: const TextStyle(
                          color: kSuccessColor,
                          fontSize: 12,
                          fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _loyaltyInfoCard({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: kDeepBlack,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withAlpha(40)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 4),
              Text(label,
                  style: TextStyle(
                      color: color, fontSize: 10, fontWeight: FontWeight.w500)),
            ],
          ),
          const SizedBox(height: 4),
          Text(value,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _loyaltyChip(String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: kPrimaryBlue.withAlpha(20),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: kPrimaryBlue.withAlpha(50)),
        ),
        child: Text(label,
            style: const TextStyle(
                color: kPrimaryBlue,
                fontSize: 10,
                fontWeight: FontWeight.w500)),
      ),
    );
  }

  Widget _buildCostSummary(NumberFormat fmt) {
    // ── Sesi tanpa jam: tarif berjalan, tagihan saat selesai ──
    if (_openEnded) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: kDeepBlack,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: kBorderColor),
        ),
        child: Column(
          children: [
            Row(
              children: [
                const Icon(Icons.all_inclusive_rounded,
                    size: 14, color: kAccentPurple),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text('Tarif Sesi Tanpa Jam',
                      style: TextStyle(
                          color: kTextPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600)),
                ),
                Text('Rp ${fmt.format(_pricePerHour.toInt())}/jam',
                    style: const TextStyle(
                        color: kAccentPurple,
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
              ],
            ),
            const Divider(color: kBorderColor, height: 16),
            const Text(
              'Total dihitung dari waktu bermain efektif saat tombol Akhiri '
              'ditekan, lalu dibulatkan ke atas Rp500.',
              style: TextStyle(color: kTextSecondary, fontSize: 10),
            ),
          ],
        ),
      );
    }

    // ── Unlimited Play Voucher ──
    if (_isUnlimited) {
      final flatPrice = _voucher?.discountValue ?? 0;
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [kAccentPurple.withAlpha(20), kPrimaryBlue.withAlpha(10)],
          ),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: kAccentPurple.withAlpha(50)),
        ),
        child: Column(
          children: [
            Row(
              children: [
                const Icon(Icons.all_inclusive_rounded,
                    size: 18, color: kAccentPurple),
                const SizedBox(width: 8),
                const Text('Paket Main Sepuasnya',
                    style: TextStyle(
                        color: kAccentPurple,
                        fontSize: 13,
                        fontWeight: FontWeight.w600)),
                const Spacer(),
                Text(_voucher?.name ?? '',
                    style:
                        const TextStyle(color: kTextSecondary, fontSize: 11)),
              ],
            ),
            const Divider(color: kBorderColor, height: 16),
            _SummaryRow('Harga Flat', fmt.format(flatPrice.toInt()),
                isBold: true, color: kPrimaryBlue),
            const SizedBox(height: 4),
            const Row(
              children: [
                Icon(Icons.access_time_rounded,
                    size: 12, color: kTextSecondary),
                SizedBox(width: 4),
                Text('Maksimal 24 jam · Akhiri kapan saja',
                    style: TextStyle(color: kTextSecondary, fontSize: 10)),
              ],
            ),
          ],
        ),
      );
    }

    // ── Ringkasan paket (tunai / tunai + poin) ──
    if (_usePackage && _selectedPackage != null) {
      final price = _selectedPackage!.price;
      final cash = _cashReceivedAmt.clamp(0, price).toDouble();
      final pointsActive = _usePackagePoints && _packageShortfall > 0;
      final pointsValue = pointsActive ? _packageShortfall : 0.0;
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: kDeepBlack,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: kBorderColor),
        ),
        child: Column(
          children: [
            Row(
              children: [
                const Icon(Icons.nightlight_round,
                    size: 14, color: kAccentPurple),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(_selectedPackage!.name,
                      style: const TextStyle(
                          color: kTextPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600)),
                ),
              ],
            ),
            const Divider(color: kBorderColor, height: 16),
            _SummaryRow('Harga Paket', fmt.format(price.toInt())),
            if (cash > 0) ...[
              const SizedBox(height: 4),
              _SummaryRow('Tunai', fmt.format(cash.toInt())),
            ],
            if (pointsActive) ...[
              const SizedBox(height: 4),
              _SummaryRow('Poin ($_packagePointsNeeded)',
                  fmt.format(pointsValue.toInt()),
                  color: kAccentPurple),
            ],
            const Divider(color: kBorderColor, height: 16),
            _SummaryRow('Total', fmt.format(price.toInt()),
                isBold: true, color: kPrimaryBlue),
          ],
        ),
      );
    }

    final preview = _pricePreview;
    final discount = _discountAmount;
    final finalPrice = _finalPrice;

    // Jika ada data tier dari backend, tampilkan breakdown
    if (preview != null && preview.breakdown.isNotEmpty) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: kDeepBlack,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: kBorderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                const Icon(Icons.calculate_rounded,
                    size: 14, color: kAccentPurple),
                const SizedBox(width: 6),
                const Text('Rincian Tarif Bertingkat',
                    style: TextStyle(fontSize: 11, color: kTextSecondary)),
                const Spacer(),
                if (_loadingPrice)
                  const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: kAccentPurple)),
              ],
            ),
            const SizedBox(height: 6),
            // Breakdown items
            ...preview.breakdown.map((b) => Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Row(
                    children: [
                      Icon(
                          b.fallback
                              ? Icons.warning_amber_rounded
                              : Icons.check_rounded,
                          size: 12,
                          color: b.fallback ? kWarningColor : kSuccessColor),
                      const SizedBox(width: 6),
                      Text(
                          '${b.minutes} mnt × ${fmt.format(b.pricePerHour.toInt())}/jam',
                          style: const TextStyle(
                              color: kTextSecondary, fontSize: 11)),
                      const Spacer(),
                      Text(fmt.format(b.subtotal.toInt()),
                          style: const TextStyle(
                              color: kTextPrimary, fontSize: 11)),
                    ],
                  ),
                )),
            if (_autoDiscountAmount > 0) ...[
              const Divider(color: kBorderColor, height: 12),
              _SummaryRow('Diskon Otomatis',
                  '-${fmt.format(_autoDiscountAmount.toInt())}',
                  color: kAccentPurple),
            ],
            if (discount > 0) ...[
              const Divider(color: kBorderColor, height: 12),
              _SummaryRow('Diskon Voucher', '-${fmt.format(discount.toInt())}',
                  color: kSuccessColor),
            ],
            const Divider(color: kBorderColor, height: 12),
            _SummaryRow('Total', fmt.format(finalPrice.toInt()),
                isBold: true, color: kPrimaryBlue),
          ],
        ),
      );
    }

    // Fallback: tampilan flat rate
    final price = _pricePerHour;
    final subtotal = _subtotal;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kDeepBlack,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: kBorderColor),
      ),
      child: Column(
        children: [
          if (_loadingPrice) ...[
            const Row(children: [
              SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: kAccentPurple)),
              SizedBox(width: 8),
              Text('Menghitung tarif...',
                  style: TextStyle(fontSize: 11, color: kTextSecondary)),
            ]),
            const SizedBox(height: 8),
          ],
          _SummaryRow('${fmt.format(price)}/jam × $_durationLabel',
              fmt.format(subtotal.toInt())),
          if (_autoDiscountAmount > 0) ...[
            const SizedBox(height: 4),
            _SummaryRow(
              'Diskon Otomatis',
              '-${fmt.format(_autoDiscountAmount.toInt())}',
              color: kAccentPurple,
            ),
          ],
          if (discount > 0) ...[
            const SizedBox(height: 4),
            _SummaryRow(
              'Diskon Voucher',
              '-${fmt.format(discount.toInt())}',
              color: kSuccessColor,
            ),
          ],
          const Divider(color: kBorderColor, height: 16),
          _SummaryRow('Total', fmt.format(finalPrice.toInt()),
              isBold: true, color: kPrimaryBlue),
          if (_voucherError != null) ...[
            const SizedBox(height: 6),
            Text(_voucherError!,
                style: const TextStyle(color: kErrorColor, fontSize: 11)),
          ],
        ],
      ),
    );
  }

  Widget _buildPreselectedConsole(NumberFormat fmt) {
    final c = widget.preselectedConsole!;
    final color = _typeColor(c.consoleType);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kDeepBlack,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withAlpha(80)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              gradient: _typeGrad(c.consoleType),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(c.consoleType,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.bold)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c.name,
                    style: const TextStyle(
                        color: kTextPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 14)),
                Text('${fmt.format(c.pricePerHour)}/jam',
                    style:
                        const TextStyle(color: kTextSecondary, fontSize: 12)),
              ],
            ),
          ),
          const Icon(Icons.check_circle, color: kSuccessColor, size: 20),
        ],
      ),
    );
  }

  Widget _buildConsoleDropdown() {
    if (_loadingConsoles) {
      return const Center(
          child: CircularProgressIndicator(color: kPrimaryBlue));
    }
    if (_availableConsoles.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: kWarningColor.withAlpha(20),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: kWarningColor.withAlpha(60)),
        ),
        child: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: kWarningColor, size: 18),
            SizedBox(width: 8),
            Expanded(
              child: Text('Tidak ada konsol tersedia saat ini',
                  style: TextStyle(color: kTextSecondary, fontSize: 13)),
            ),
          ],
        ),
      );
    }
    return DropdownButtonFormField<ConsoleModel>(
      initialValue: _selectedConsole,
      decoration: const InputDecoration(
        labelText: 'Pilih Konsol',
        prefixIcon: Icon(Icons.sports_esports_outlined),
      ),
      dropdownColor: kCardColor,
      items: _availableConsoles.map((c) {
        return DropdownMenuItem(
          value: c,
          child: Text(
              '${c.name} (${c.consoleType}) — Rp ${c.pricePerHour.toInt()}/jam'),
        );
      }).toList(),
      onChanged: (v) {
        setState(() => _selectedConsole = v);
        _fetchPricePreview();
      },
      validator: (v) => v == null ? 'Pilih konsol' : null,
    );
  }

  void _adjustHours(bool up, void Function(VoidCallback) setSt) {
    final cur = int.tryParse(_hoursCtrl.text) ?? 0;
    final next = up ? cur + 1 : (cur > 0 ? cur - 1 : 0);
    _hoursCtrl.text = next.toString();
    setSt(() {});
    setState(() {});
    _fetchPricePreview();
  }

  void _adjustMinutes(bool up, void Function(VoidCallback) setSt) {
    final mins = int.tryParse(_minutesCtrl.text) ?? 0;
    final hrs = int.tryParse(_hoursCtrl.text) ?? 0;
    if (up) {
      // Tambah menit: jika >= 60, konversi ke jam
      if (mins + 1 >= 60) {
        _hoursCtrl.text = (hrs + 1).toString();
        _minutesCtrl.text = '0';
      } else {
        _minutesCtrl.text = (mins + 1).toString();
      }
    } else {
      // Kurang menit
      if (mins > 0) {
        _minutesCtrl.text = (mins - 1).toString();
      } else if (hrs > 0) {
        // Pinjam 1 jam → 59 menit
        _hoursCtrl.text = (hrs - 1).toString();
        _minutesCtrl.text = '59';
      }
      // else: jam=0 & menit=0 → tombol sudah disable, tidak ada aksi
    }
    setSt(() {});
    setState(() {});
    _fetchPricePreview();
  }

  /// Tampilkan dialog input manual untuk Jam atau Menit.
  /// Menit tidak boleh ≥ 60 — jika ≥ 60, otomatis dikonversi ke jam.
  Future<void> _showManualInput({
    required TextEditingController ctrl,
    required String label,
    required bool isMinutes,
    required void Function(VoidCallback) setSt,
  }) async {
    final inputCtrl = TextEditingController(text: ctrl.text);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Masukkan $label',
            style: const TextStyle(color: kTextPrimary, fontSize: 16)),
        content: TextField(
          controller: inputCtrl,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: InputDecoration(
            labelText: label,
            hintText: '0',
            prefixIcon:
                Icon(isMinutes ? Icons.timer : Icons.schedule, size: 18),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, inputCtrl.text),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (result == null) return;
    final val = int.tryParse(result.trim()) ?? 0;
    if (val < 0) return;

    if (isMinutes) {
      if (val >= 60) {
        final currentHrs = int.tryParse(_hoursCtrl.text) ?? 0;
        _hoursCtrl.text = (currentHrs + val ~/ 60).toString();
        _minutesCtrl.text = (val % 60).toString();
      } else {
        _minutesCtrl.text = val.toString();
      }
    } else {
      _hoursCtrl.text = val.toString();
    }
    setSt(() {});
    setState(() {});
    _fetchPricePreview();
  }

  Widget _buildSpinnerColumn({
    required String label,
    required IconData icon,
    required TextEditingController ctrl,
    required void Function(bool up, void Function(VoidCallback) setSt) onAdjust,
    required void Function(VoidCallback) setSt,
    TextEditingController? borrowFromCtrl,
    bool isMinutes = false,
  }) {
    final val = int.tryParse(ctrl.text) ?? 0;
    final borrowVal =
        borrowFromCtrl != null ? (int.tryParse(borrowFromCtrl.text) ?? 0) : 0;
    final canDecrement = val > 0 || borrowVal > 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label,
            style: const TextStyle(color: kTextSecondary, fontSize: 11)),
        const SizedBox(height: 4),
        // ▲ tombol tambah
        _buildSpinnerArrow(
          icon: Icons.keyboard_arrow_up,
          onTap: () => onAdjust(true, setSt),
        ),
        const SizedBox(height: 2),
        // Nilai saat ini — bisa di-tap untuk input manual
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _showManualInput(
              ctrl: ctrl,
              label: label,
              isMinutes: isMinutes,
              setSt: setSt,
            ),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 60,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              decoration: BoxDecoration(
                color: kDeepBlack,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                    color: kPrimaryBlue.withAlpha(isMinutes ? 50 : 30)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 14, color: kPrimaryBlue),
                  const SizedBox(width: 6),
                  Text(
                    ctrl.text,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 2),
        // ▼ tombol kurang (disabled jika sudah 0)
        _buildSpinnerArrow(
          icon: Icons.keyboard_arrow_down,
          enabled: canDecrement,
          onTap: canDecrement ? () => onAdjust(false, setSt) : null,
        ),
      ],
    );
  }

  Widget _buildDurationInput(NumberFormat fmt) {
    return StatefulBuilder(
      builder: (ctx, setSt) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Jam
              _buildSpinnerColumn(
                label: 'Jam',
                icon: Icons.schedule,
                ctrl: _hoursCtrl,
                onAdjust: _adjustHours,
                setSt: setSt,
              ),
              const SizedBox(width: 24),
              // Pemisah ":"
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Text(':',
                    style: TextStyle(
                        color: kTextSecondary,
                        fontSize: 24,
                        fontWeight: FontWeight.w300)),
              ),
              const SizedBox(width: 24),
              // Menit
              _buildSpinnerColumn(
                label: 'Menit',
                icon: Icons.timer,
                ctrl: _minutesCtrl,
                onAdjust: _adjustMinutes,
                setSt: setSt,
                borrowFromCtrl: _hoursCtrl,
                isMinutes: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
                color: kDeepBlack,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: kBorderColor)),
            child: Row(children: [
              const Icon(Icons.info_outline, size: 14, color: kTextSecondary),
              const SizedBox(width: 8),
              Text('$_durationLabel — ${fmt.format(_baseAmount.toInt())}',
                  style: const TextStyle(
                      color: kPrimaryBlue,
                      fontSize: 13,
                      fontWeight: FontWeight.w600)),
              if (_loadingPrice) ...[
                const SizedBox(width: 8),
                const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: kAccentPurple)),
              ],
            ]),
          ),
        ],
      ),
    );
  }

  Widget _buildOpenEndedInfo() {
    final fmt = NumberFormat('#,###', 'id');
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kAccentPurple.withAlpha(15),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kAccentPurple.withAlpha(60)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.all_inclusive_rounded, size: 18, color: kAccentPurple),
              SizedBox(width: 8),
              Text('Sesi Tanpa Jam',
                  style: TextStyle(
                      color: kAccentPurple,
                      fontSize: 13,
                      fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Tarif Rp ${fmt.format(_pricePerHour.toInt())}/jam. '
            'Tidak ada pembayaran di awal; tagihan dihitung saat sesi '
            'diakhiri dan dibuat pending. Waktu pause tidak dihitung.',
            style: const TextStyle(
                color: kTextSecondary, fontSize: 11, height: 1.4),
          ),
          const SizedBox(height: 6),
          const Text(
            'Tagihan dibulatkan ke atas Rp500 dan bisa dilunasi dari banner '
            'tagihan pending.',
            style: TextStyle(color: kTextSecondary, fontSize: 10),
          ),
        ],
      ),
    );
  }

  Widget _buildPackageSelector() {
    final fmt = NumberFormat('#,###', 'id');
    return Consumer<RentalPackageProvider>(
      builder: (context, p, _) {
        final allActive = p.packages.where((x) => x.isActive).toList();
        final packages = allActive.where((x) => x.isAvailableToday).toList();
        if (allActive.isEmpty) {
          return Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: kWarningColor.withAlpha(20),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: kWarningColor.withAlpha(60)),
            ),
            child: const Text(
              'Belum ada paket aktif. Buat paket dulu di menu "Paket Rental".',
              style: TextStyle(color: kWarningColor, fontSize: 12),
            ),
          );
        }
        if (packages.isEmpty) {
          final lines =
              allActive.map((x) => '• ${x.name}: ${x.daysLabel}').join('\n');
          return Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: kWarningColor.withAlpha(20),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: kWarningColor.withAlpha(60)),
            ),
            child: Text(
              'Tidak ada paket yang bisa dimulai hari ini.\n$lines',
              style: const TextStyle(color: kWarningColor, fontSize: 12),
            ),
          );
        }
        final selectedId = packages.any((x) => x.id == _selectedPackage?.id)
            ? _selectedPackage!.id
            : null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Pilih Paket',
                style: TextStyle(color: kTextSecondary, fontSize: 12)),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: selectedId,
              isExpanded: true,
              decoration: InputDecoration(
                filled: true,
                fillColor: kCardColor,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: kBorderColor),
                ),
              ),
              dropdownColor: kCardColor,
              style: const TextStyle(color: kTextPrimary, fontSize: 13),
              items: packages
                  .map((pkg) => DropdownMenuItem<String>(
                        value: pkg.id,
                        child: Text(
                          '${pkg.name} — ${pkg.startTime}-${pkg.endTime} '
                          '(${pkg.durationMinutes ~/ 60}j${pkg.durationMinutes % 60}m) '
                          '• Rp ${fmt.format(pkg.price.toInt())}',
                          style: const TextStyle(
                              color: kTextPrimary, fontSize: 12),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ))
                  .toList(),
              onChanged: (v) {
                if (v == null) return;
                setState(() {
                  _selectedPackage = packages.firstWhere((x) => x.id == v);
                  _usePackagePoints = false;
                });
              },
              hint: const Text('Pilih paket'),
            ),
            const SizedBox(height: 4),
            const Text(
              'Hanya paket yang aktif hari ini yang ditampilkan.',
              style: TextStyle(color: kTextSecondary, fontSize: 11),
            ),
            if (_selectedPackage != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: kAccentPurple.withAlpha(15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: kAccentPurple.withAlpha(50)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_selectedPackage!.items.isNotEmpty) ...[
                      const Text('Termasuk bundling:',
                          style:
                              TextStyle(color: kTextSecondary, fontSize: 11)),
                      const SizedBox(height: 2),
                      Text(
                        _selectedPackage!.items
                            .map((it) => '${it.menuItemName} ×${it.quantity}')
                            .join(' • '),
                        style: const TextStyle(
                            color: kAccentPurple,
                            fontSize: 12,
                            fontWeight: FontWeight.w600),
                      ),
                    ],
                    if (_selectedPackage!.description != null &&
                        _selectedPackage!.description!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(_selectedPackage!.description!,
                          style: const TextStyle(
                              color: kTextSecondary, fontSize: 11)),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
              _buildPackagePointsCard(fmt),
            ],
          ],
        );
      },
    );
  }

  Widget _buildPackagePointsCard(NumberFormat fmt) {
    if (!_usePackage || _selectedPackage == null) {
      return const SizedBox.shrink();
    }

    Widget hint(String text, {Color color = kTextSecondary}) {
      return Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: color.withAlpha(15),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withAlpha(50)),
        ),
        child: Row(
          children: [
            Icon(Icons.info_outline_rounded, size: 16, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text, style: TextStyle(color: color, fontSize: 11)),
            ),
          ],
        ),
      );
    }

    if (_selectedCustomer == null) {
      return hint('Pilih member untuk bisa menutup kekurangan harga paket '
          'dengan poin.');
    }
    if (!_isMemberSelected) {
      return hint(
          'Poin hanya bisa dipakai oleh member. Pelanggan ini bukan member.');
    }
    if (_loadingLoyalty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: kAccentPurple)),
            SizedBox(width: 8),
            Text('Memuat saldo poin...',
                style: TextStyle(color: kTextSecondary, fontSize: 11)),
          ],
        ),
      );
    }

    final shortfall = _packageShortfall;
    final needed = _packagePointsNeeded;
    final balance = _customerPoints;
    final covered = shortfall <= 0;
    final tooSmall = shortfall > 0 && shortfall <= _minPointShortfall;
    final insufficient = shortfall > _minPointShortfall && balance < needed;
    final eligible = shortfall > _minPointShortfall && balance >= needed;

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [kAccentPurple.withAlpha(18), kPrimaryBlue.withAlpha(8)],
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kAccentPurple.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.stars_rounded, size: 16, color: kAccentPurple),
              const SizedBox(width: 6),
              const Text('Poin Member',
                  style: TextStyle(
                      color: kAccentPurple,
                      fontSize: 12,
                      fontWeight: FontWeight.w600)),
              const Spacer(),
              Text('Saldo: $balance poin',
                  style: const TextStyle(color: kTextSecondary, fontSize: 11)),
            ],
          ),
          const SizedBox(height: 8),
          if (covered)
            hint('Uang tunai sudah menutup harga paket. Poin tidak diperlukan.')
          else ...[
            Row(
              children: [
                const Text('Kekurangan',
                    style: TextStyle(color: kTextSecondary, fontSize: 12)),
                const Spacer(),
                Text('Rp ${fmt.format(shortfall.toInt())}',
                    style: const TextStyle(
                        color: kTextPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                const Text('Poin dibutuhkan',
                    style: TextStyle(color: kTextSecondary, fontSize: 12)),
                const Spacer(),
                Text(tooSmall ? '-' : '$needed poin',
                    style: TextStyle(
                        color: tooSmall ? kTextSecondary : kAccentPurple,
                        fontSize: 13,
                        fontWeight: FontWeight.w600)),
              ],
            ),
            if (tooSmall) ...[
              const SizedBox(height: 8),
              hint(
                  'Poin hanya bisa dipakai jika kekurangan lebih dari '
                  'Rp ${fmt.format(_minPointShortfall)}. Tambah uang tunai.',
                  color: kWarningColor),
            ],
            if (insufficient) ...[
              const SizedBox(height: 8),
              hint(
                  'Poin tidak cukup. Butuh $needed poin, saldo $balance poin. '
                  'Tambah uang tunai atau top up poin.',
                  color: kErrorColor),
            ],
            if (eligible) ...[
              const SizedBox(height: 4),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text('Gunakan $needed poin',
                    style: const TextStyle(
                        color: kTextPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
                subtitle: Text(
                    'Menutup Rp ${fmt.format(shortfall.toInt())} dari harga paket',
                    style:
                        const TextStyle(color: kTextSecondary, fontSize: 10)),
                value: _usePackagePoints,
                activeThumbColor: kAccentPurple,
                onChanged: (v) => setState(() => _usePackagePoints = v),
              ),
              if (_usePackagePoints)
                Text(
                  'Sisa poin: ${balance - needed} • dapat '
                  '+$_packageEarnedPoints poin dari paket',
                  style: const TextStyle(color: kSuccessColor, fontSize: 11),
                ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildSelectedCustomer() {
    return Container(
      padding: const EdgeInsets.all(10),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: kSuccessColor.withAlpha(25),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: kSuccessColor.withAlpha(80)),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle, color: kSuccessColor, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_selectedCustomer!.name,
                    style: const TextStyle(
                        color: kTextPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 13)),
                Text(_selectedCustomer!.phone,
                    style:
                        const TextStyle(color: kTextSecondary, fontSize: 11)),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, color: kTextSecondary, size: 18),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            onPressed: () => setState(() {
              _selectedCustomer = null;
              _customerSearchCtrl.clear();
              _useTimeBankMinutes = 0;
              _redeemPointUnits = 0;
              _usePromoBonus = false;
              _usePackagePoints = false;
              _loyaltyData = null;
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomerSearch() {
    return Consumer<CustomerProvider>(
      builder: (ctx, customerProvider, _) => Autocomplete<CustomerModel>(
        displayStringForOption: (c) => '${c.name} - ${c.phone}',
        optionsBuilder: (textEditingValue) {
          final q = textEditingValue.text.trim().toLowerCase();
          // Tampilkan semua pelanggan saat kolom masih kosong supaya member
          // seperti Adam langsung terlihat; filter hanya saat mengetik.
          if (q.isEmpty) return customerProvider.allCustomers;
          return customerProvider.allCustomers.where(
              (c) => c.name.toLowerCase().contains(q) || c.phone.contains(q));
        },
        onSelected: (c) => setState(() {
          _selectedCustomer = c;
          _useTimeBankMinutes = 0;
          _redeemPointUnits = 0;
          _usePromoBonus = false;
          _usePackagePoints = false;
          _loyaltyData = null;
          if (c.isMember) _fetchLoyaltyInfo(c.id);
        }),
        fieldViewBuilder: (ctx, ctrl, focus, onSubmit) => TextFormField(
          controller: ctrl,
          focusNode: focus,
          decoration: const InputDecoration(
            hintText: 'Cari nama atau nomor HP...',
            prefixIcon: Icon(Icons.search, size: 18),
            isDense: true,
          ),
        ),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  final String label;
  final String value;
  final bool isBold;
  final Color? color;

  const _SummaryRow(this.label, this.value, {this.isBold = false, this.color});

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: color ?? kTextPrimary,
      fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
      fontSize: isBold ? 14 : 13,
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: style.copyWith(color: color ?? kTextSecondary)),
        Text(value, style: style),
      ],
    );
  }
}
