import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../config/app_theme.dart';
import '../../config/permissions.dart';
import '../../models/console_overview_model.dart';
import '../../models/promo_bonus_model.dart';
import '../../models/rental_transaction_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/console_provider.dart';
import '../../providers/ingredient_provider.dart';
import '../../providers/menu_provider.dart';
import '../../providers/promo_provider.dart';
import '../../providers/session_provider.dart';
import '../../providers/stick_price_provider.dart';
import '../../services/payment_service.dart';
import '../../services/admin_event_service.dart';
import 'start_session_dialog.dart';
import 'end_session_dialog.dart';
import 'change_duration_dialog.dart';
import 'add_stick_dialog.dart';
import 'move_session_dialog.dart';
import '../receipt/receipt_dialog.dart';

import '../../utils/app_dialog.dart';
import '../../widgets/payment_method_selector.dart';

class RentalScreen extends StatefulWidget {
  final bool isActive;

  const RentalScreen({super.key, this.isActive = true});

  @override
  State<RentalScreen> createState() => _RentalScreenState();
}

class _RentalScreenState extends State<RentalScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  Timer? _ticker;
  StreamSubscription<AdminEvent>? _eventSub;
  Timer? _eventDebounce;
  final Set<String> _autoEnded =
      {}; // session yang sudah auto-ended (tanpa dialog)
  final Set<String> _dialogShown =
      {}; // session yang sudah muncul dialog auto-end

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
    if (widget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadData());
    }
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() {});
        _checkAutoEnd();
      }
    });
    _eventSub = AdminEventService.instance.events.listen(_onAdminEvent);
  }

  @override
  void didUpdateWidget(covariant RentalScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadData());
    }
  }

  void _onAdminEvent(AdminEvent event) {
    if (!mounted || !widget.isActive) return;
    if (!event.hasTopic('dashboard') &&
        !event.hasTopic('consoles') &&
        !event.hasTopic('reports')) {
      return;
    }
    _eventDebounce?.cancel();
    _eventDebounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted && widget.isActive) _loadData();
    });
  }

  void _checkAutoEnd() {
    try {
      final overview = context.read<ConsoleProvider>().overview;
      final consoleProv = context.read<ConsoleProvider>();
      for (final c in overview) {
        final sess = c.activeSession;
        if (sess == null) continue;
        if (!c.isInUse) continue;
        if (!sess.isOvertime) continue;

        final sid = sess.id;
        final pendingMins = consoleProv.pendingMinutes[sid] ?? 0;

        // Jika ada pembayaran pending → tampilkan dialog (sekali)
        if (pendingMins > 0 && !_dialogShown.contains(sid)) {
          _dialogShown.add(sid);
          _showAutoEndDialog(c, sess, pendingMins);
          return;
        }

        // Tidak ada pending → auto-end langsung (sekali)
        if (pendingMins == 0 && !_autoEnded.contains(sid)) {
          _autoEnded.add(sid);
          final sessionProvider = context.read<SessionProvider>();
          final consoleProvider = context.read<ConsoleProvider>();
          sessionProvider.end(sid).then((_) async {
            consoleProvider.clearActiveSessionFromOverview(sid);
            await _loadData();
          });
        }
      }
    } catch (_) {
      // silent — auto-end is best-effort
    }
  }

  void _showAutoEndDialog(
      ConsoleOverviewModel console, ActiveSessionInfo sess, int pendingMins) {
    final consoleProvider = context.read<ConsoleProvider>();
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => EndSessionDialog(
        sessionId: sess.id,
        consoleId: console.id,
        consoleName: console.name,
        consoleType: console.consoleType,
        customerName: sess.customerName,
        elapsed: sess.elapsed,
        pendingMinutes: pendingMins,
        pricePerHour: console.pricePerHour,
        isMember: sess.isMember,
        isPackage: sess.isPackage,
        isOpenEnded: sess.isOpenEnded,
        remainingMinutes: sess.remainingMinutes,
        paidDurationMinutes: sess.paidDurationMinutes,
      ),
    ).then((_) {
      _dialogShown.remove(sess.id);
      consoleProvider.setPendingMinutes(sess.id, 0);
      consoleProvider.clearActiveSessionFromOverview(sess.id);
      _loadData();
    });
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _ticker?.cancel();
    _eventSub?.cancel();
    _eventDebounce?.cancel();
    super.dispose();
  }

  Future<void> _loadData() async {
    final consoleProv = context.read<ConsoleProvider>();
    final sessionProv = context.read<SessionProvider>();
    final ingProv = context.read<IngredientProvider>();
    final menuProv = context.read<MenuProvider>();
    final promoProv = context.read<PromoProvider>();
    final stickProv = context.read<StickPriceProvider>();

    await promoProv.loadActive();
    await stickProv.load();
    await consoleProv.loadOverview();
    await sessionProv.loadAll();
    await sessionProv.loadActive(); // refresh active sessions
    // Sesi (per jam/paket) bisa mengonsumsi stok bundling — refresh bahan &
    // menu supaya halaman Bahan/Menu (IndexedStack, hidup permanen) langsung
    // menampilkan stok terbaru.
    await ingProv.loadIngredients();
    await menuProv.loadMenus();
    // Bersihkan auto-ended yang sudah tidak aktif (pakai data terbaru)
    if (!mounted) return;
    final overview = consoleProv.overview;
    final activeIds = overview
        .where((c) => c.activeSession != null)
        .map((c) => c.activeSession!.id)
        .toSet();
    _autoEnded.removeWhere((id) => !activeIds.contains(id));
    _dialogShown.removeWhere((id) => !activeIds.contains(id));
  }

  void _openStartSession(ConsoleOverviewModel? console) {
    showDialog(
      context: context,
      builder: (_) => StartSessionDialog(preselectedConsole: console),
    ).then((_) => _loadData());
  }

  @override
  Widget build(BuildContext context) {
    final canWrite = canWriteMenu(
      context.watch<AuthProvider>().user,
      'rental',
    );
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: _buildAppBar(),
      body: TabBarView(
        controller: _tabCtrl,
        children: [
          _PanelTab(
            canWrite: canWrite,
            onStartSession: _openStartSession,
            onReload: _loadData,
            onExtendDone: (sessionId, paid, minutes) {
              context.read<ConsoleProvider>().setPendingMinutes(
                    sessionId,
                    paid ? 0 : (minutes),
                  );
            },
          ),
          _HistoryTab(
              onRefresh: () => context.read<SessionProvider>().loadAll()),
        ],
      ),
    );
  }

  AppBar _buildAppBar() {
    return AppBar(
      backgroundColor: const Color(0xFF0A0A0F),
      title: const Text('Kontrol Konsol'),
      actions: [
        Consumer<ConsoleProvider>(
          builder: (_, p, __) => IconButton(
            tooltip: 'Refresh',
            icon: p.isLoading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: kPrimaryBlue))
                : const Icon(Icons.refresh_rounded),
            onPressed: _loadData,
          ),
        ),
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(46),
        child: Container(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: kBorderColor, width: 0.5)),
          ),
          child: TabBar(
            controller: _tabCtrl,
            padding: EdgeInsets.zero,
            indicatorSize: TabBarIndicatorSize.label,
            indicatorWeight: 2,
            tabs: const [
              Tab(
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.dashboard_rounded, size: 16),
                  SizedBox(width: 6),
                  Text('Panel'),
                ]),
              ),
              Tab(
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.history_rounded, size: 16),
                  SizedBox(width: 6),
                  Text('Riwayat'),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Panel Tab ────────────────────────────────────────────────────────────────
class _PanelTab extends StatelessWidget {
  final bool canWrite;
  final void Function(ConsoleOverviewModel?) onStartSession;
  final VoidCallback onReload;
  final void Function(String sessionId, bool paid, int minutes) onExtendDone;

  const _PanelTab({
    required this.canWrite,
    required this.onStartSession,
    required this.onReload,
    required this.onExtendDone,
  });

  @override
  Widget build(BuildContext context) {
    return Consumer<ConsoleProvider>(
      builder: (context, p, _) {
        if (p.overview.isEmpty && p.isLoading) {
          return const Center(
              child: CircularProgressIndicator(color: kPrimaryBlue));
        }
        if (p.overview.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: kCardColor,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: kBorderColor),
                  ),
                  child: const Icon(Icons.videogame_asset_outlined,
                      size: 40, color: kTextSecondary),
                ),
                const SizedBox(height: 16),
                const Text('Belum ada konsol terdaftar',
                    style: TextStyle(
                        color: kTextPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w500)),
                const SizedBox(height: 6),
                const Text('Tambah konsol di menu Konsol',
                    style: TextStyle(color: kTextSecondary, fontSize: 13)),
                const SizedBox(height: 20),
                OutlinedButton.icon(
                  onPressed: p.loadOverview,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Refresh'),
                ),
              ],
            ),
          );
        }

        final active = p.overview.where((c) => c.isInUse).length;
        final available = p.overview.where((c) => c.isAvailable).length;
        final maintenance = p.overview.where((c) => c.isMaintenance).length;

        // Urutan: aktif → tersedia → maintenance
        final sorted = [...p.overview]..sort((a, b) {
            const order = {'in_use': 0, 'available': 1, 'maintenance': 2};
            return (order[a.status] ?? 3).compareTo(order[b.status] ?? 3);
          });

        return RefreshIndicator(
          color: kPrimaryBlue,
          backgroundColor: kSurface,
          onRefresh: () async => p.loadOverview(),
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Grid columns berdasarkan lebar layar. Di HP (<520px)
              // gunakan SATU kolom agar tombol dan teks kartu tidak terpotong.
              final w = constraints.maxWidth;
              // Beri lebar cukup untuk header kartu yang berisi tombol
              // volume/daya/ubah/pindah/stik. Di HP tetap 1 kolom.
              final crossAxisCount = w >= 1800
                  ? 5
                  : w >= 1500
                      ? 4
                      : w >= 1100
                          ? 3
                          : w >= 760
                              ? 2
                              : 1;

              // Build grid rows manually (karena card height bervariasi)
              final rows = <List<ConsoleOverviewModel>>[];
              for (var i = 0; i < sorted.length; i += crossAxisCount) {
                final end = (i + crossAxisCount > sorted.length)
                    ? sorted.length
                    : i + crossAxisCount;
                rows.add(sorted.sublist(i, end));
              }

              return SingleChildScrollView(
                key: const PageStorageKey('rental-scroll'),
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _SummaryBar(
                        active: active,
                        available: available,
                        maintenance: maintenance),
                    const SizedBox(height: 12),
                    ...rows.map((row) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final c in row)
                              Expanded(
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 4),
                                  child: _ConsoleControlCard(
                                    console: c,
                                    canWrite: canWrite,
                                    onStartSession: () => onStartSession(c),
                                    onReload: onReload,
                                    onExtendDone: onExtendDone,
                                  ),
                                ),
                              ),
                            // Fill remaining slots with invisible placeholders
                            for (int i = row.length; i < crossAxisCount; i++)
                              const Expanded(child: SizedBox.shrink()),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}

// ─── Summary Bar ─────────────────────────────────────────────────────────────
class _SummaryBar extends StatelessWidget {
  final int active, available, maintenance;
  const _SummaryBar(
      {required this.active,
      required this.available,
      required this.maintenance});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: kCardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kBorderColor, width: 0.5),
      ),
      child: Row(
        children: [
          Expanded(
            child: _SummaryItem(
                count: active,
                label: 'Aktif',
                color: kSuccessColor,
                icon: Icons.play_circle_outline_rounded),
          ),
          _divider(),
          Expanded(
            child: _SummaryItem(
                count: available,
                label: 'Tersedia',
                color: kPrimaryBlue,
                icon: Icons.circle_outlined),
          ),
          _divider(),
          Expanded(
            child: _SummaryItem(
                count: maintenance,
                label: 'Maintenance',
                color: kWarningColor,
                icon: Icons.build_outlined),
          ),
        ],
      ),
    );
  }

  Widget _divider() => Container(width: 0.5, height: 36, color: kBorderColor);
}

class _SummaryItem extends StatelessWidget {
  final int count;
  final String label;
  final Color color;
  final IconData icon;
  const _SummaryItem(
      {required this.count,
      required this.label,
      required this.color,
      required this.icon});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 6),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('$count',
                    style: TextStyle(
                        color: color,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        height: 1.1)),
              ),
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: kTextSecondary, fontSize: 10)),
            ],
          ),
        ),
      ],
    );
  }
}

// ─── Console Control Card ────────────────────────────────────────────────────
class _ConsoleControlCard extends StatelessWidget {
  final ConsoleOverviewModel console;
  final bool canWrite;
  final VoidCallback onStartSession;
  final VoidCallback onReload;
  final void Function(String sessionId, bool paid, int minutes)? onExtendDone;

  const _ConsoleControlCard({
    required this.console,
    required this.canWrite,
    required this.onStartSession,
    required this.onReload,
    this.onExtendDone,
  });

  Color get _typeColor {
    switch (console.consoleType) {
      case 'PS5':
        return kAccentPurple;
      case 'PS4':
        return kPrimaryBlue;
      case 'PS3':
        return kNeonPink;
      case 'Switch':
        return kNintendoRed;
      case 'AndroidTV':
        return kSuccessColor;
      default:
        return kPrimaryBlue;
    }
  }

  LinearGradient get _typeGrad {
    switch (console.consoleType) {
      case 'PS5':
        return kGradientPurple;
      case 'PS3':
        return kGradientPink;
      case 'Switch':
        return kGradientPink;
      case 'AndroidTV':
        return kGradientGreen;
      default:
        return kGradientBlue;
    }
  }

  String _fmtDur(Duration d) => '${d.inHours.toString().padLeft(2, '0')}:'
      '${(d.inMinutes % 60).toString().padLeft(2, '0')}:'
      '${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    if (console.isInUse && console.activeSession != null) {
      return _buildActive(context, console.activeSession!);
    }
    if (console.isMaintenance) return _buildMaintenance(context);
    return _buildIdle(context);
  }

  // ── Tersedia / OFF ────────────────────────────────────────────────────────
  Widget _buildIdle(BuildContext context) {
    final fmt =
        NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: kCardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kBorderColor, width: 0.5),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header: icon + type badge + name + OFF
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 8, 6),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: kDeepBlack,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: kBorderColor),
                  ),
                  child: Icon(
                    console.isAndroidTV
                        ? Icons.tv_outlined
                        : Icons.sports_esports_outlined,
                    color: kTextSecondary,
                    size: 16,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: _typeColor.withAlpha(25),
                              borderRadius: BorderRadius.circular(4),
                              border:
                                  Border.all(color: _typeColor.withAlpha(60)),
                            ),
                            child: Text(console.consoleType,
                                style: TextStyle(
                                    color: _typeColor,
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold)),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(console.name,
                                style: const TextStyle(
                                    color: kTextPrimary,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12),
                                overflow: TextOverflow.ellipsis),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text('${fmt.format(console.pricePerHour)}/jam',
                          style: const TextStyle(
                              color: kTextSecondary, fontSize: 11)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // Status row (compact, IP di baris sendiri)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
            child: Row(
              children: [
                const Icon(Icons.lock_outline, size: 11, color: kTextSecondary),
                const SizedBox(width: 3),
                Expanded(
                  child: Text(
                    console.isAndroidTV ? 'TV Terkunci' : 'Siap Disewa',
                    style: const TextStyle(color: kTextSecondary, fontSize: 11),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          if (console.ipAddress != null && console.ipAddress!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
              child: Row(
                children: [
                  const Icon(Icons.router_outlined,
                      size: 11, color: kTextSecondary),
                  const SizedBox(width: 3),
                  Expanded(
                    child: Text(console.ipAddress!,
                        style: const TextStyle(
                            color: kTextSecondary, fontSize: 10),
                        overflow: TextOverflow.ellipsis),
                  ),
                ],
              ),
            ),
          // TV Control + Mulai Sesi
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Row(
              children: [
                // TV Power Switch
                Consumer<ConsoleProvider>(
                  builder: (_, cp, __) {
                    final loading = cp.tvActionTarget == console.id;
                    final latest = cp.overview
                        .where((c) => c.id == console.id)
                        .firstOrNull;
                    final screenStatus = latest?.screenStatus ?? 'off';
                    final isOn = screenStatus == 'on';
                    return Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: isOn ? kSuccessColor.withAlpha(15) : kCardColor,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color:
                              isOn ? kSuccessColor.withAlpha(60) : kBorderColor,
                          width: 0.6,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.tv_rounded,
                            size: 15,
                            color: isOn ? kSuccessColor : kTextSecondary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            isOn
                                ? 'LIVE'
                                : (screenStatus == 'screensaver'
                                    ? 'SCREEN'
                                    : 'OFF'),
                            style: TextStyle(
                              color: isOn ? kSuccessColor : kTextSecondary,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1,
                            ),
                          ),
                          const SizedBox(width: 4),
                          if (loading)
                            const SizedBox(
                              width: 12,
                              height: 12,
                              child: CircularProgressIndicator(
                                  strokeWidth: 1.5, color: kTextSecondary),
                            )
                          else
                            GestureDetector(
                              onTap: () async {
                                final ok = isOn
                                    ? await cp.sleep(console.id)
                                    : await cp.wake(console.id);
                                if (ok) {
                                  // Beri waktu backend update, lalu refresh
                                  await Future.delayed(
                                      const Duration(milliseconds: 500));
                                  onReload();
                                }
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                width: 32,
                                height: 18,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(9),
                                  color: isOn ? kSuccessColor : kBorderColor,
                                  boxShadow: isOn
                                      ? [
                                          BoxShadow(
                                              color:
                                                  kSuccessColor.withAlpha(60),
                                              blurRadius: 6)
                                        ]
                                      : null,
                                ),
                                alignment: isOn
                                    ? Alignment.centerRight
                                    : Alignment.centerLeft,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 3),
                                child: Container(
                                  width: 12,
                                  height: 12,
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(width: 6),
                _TvVolumeButtons(consoleId: console.id),
                const SizedBox(width: 6),
                // Mulai Sesi
                Expanded(
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: canWrite ? onStartSession : null,
                      borderRadius: BorderRadius.circular(8),
                      child: Ink(
                        decoration: BoxDecoration(
                          gradient: kGradientGreen,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.play_arrow_rounded,
                                size: 14, color: Colors.white),
                            SizedBox(width: 4),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text('Mulai Sesi',
                                    style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Aktif / IN USE ────────────────────────────────────────────────────────
  Widget _buildActive(BuildContext context, ActiveSessionInfo sess) {
    final elapsed = sess.elapsed;
    final remaining = sess.remaining;
    final isOvertime = sess.isOvertime;
    final progress = sess.progress.clamp(0.0, 1.0);
    final cost = elapsed.inSeconds / 3600.0 * console.pricePerHour;
    final fmt =
        NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);
    final stickEnabled = context.watch<StickPriceProvider>().enabled;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: kCardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isOvertime
              ? kWarningColor.withAlpha(150)
              : _typeColor.withAlpha(80),
          width: 0.8,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header compact
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [_typeColor.withAlpha(30), Colors.transparent],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(10)),
              border: const Border(
                  bottom: BorderSide(color: kBorderColor, width: 0.5)),
            ),
            child: Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    gradient: _typeGrad,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(console.consoleType,
                      style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 10)),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(console.name,
                      style: const TextStyle(
                          color: kTextPrimary,
                          fontWeight: FontWeight.bold,
                          fontSize: 13),
                      overflow: TextOverflow.ellipsis),
                ),
                _TvVolumeButtons(consoleId: console.id),
                const SizedBox(width: 4),
                Tooltip(
                  message: sess.isPackage
                      ? 'Sesi paket tidak bisa diubah'
                      : 'Ubah durasi/tagihan',
                  child: InkWell(
                    onTap: sess.isPackage
                        ? null
                        : () => showChangeDurationDialog(
                              context,
                              sessionId: sess.id,
                              consoleName: console.name,
                              customerName: sess.customerName ?? 'Umum',
                              currentDurationMinutes:
                                  sess.bookedDurationMinutes,
                              elapsedMinutes: sess.elapsed.inMinutes,
                              pricePerHour: console.pricePerHour,
                              onChanged: onReload,
                            ),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      width: 27,
                      height: 27,
                      decoration: BoxDecoration(
                        color: kCardColor,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: kBorderColor, width: 0.6),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(Icons.edit_calendar_rounded,
                          size: 15, color: kAccentPurple),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                if (canWrite) ...[
                  Tooltip(
                    message: 'Pindah konsol',
                    child: InkWell(
                      onTap: () => showMoveSessionDialog(
                        context,
                        sessionId: sess.id,
                        sourceConsoleName: console.name,
                        isPackage: sess.isPackage,
                        onChanged: onReload,
                      ),
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        width: 27,
                        height: 27,
                        decoration: BoxDecoration(
                          color: kCardColor,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: kBorderColor, width: 0.6),
                        ),
                        alignment: Alignment.center,
                        child: const Icon(Icons.swap_horiz_rounded,
                            size: 15, color: kPrimaryBlue),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
                if (stickEnabled)
                  Tooltip(
                    message: 'Tambah stik',
                    child: InkWell(
                      onTap: () => showAddStickDialog(
                        context,
                        sessionId: sess.id,
                        consoleName: console.name,
                        customerName: sess.customerName ?? 'Umum',
                        includedSticks: console.includedSticks,
                        extraStickCount: sess.extraStickCount,
                        onChanged: onReload,
                      ),
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        width: 27,
                        height: 27,
                        decoration: BoxDecoration(
                          color: kCardColor,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: kBorderColor, width: 0.6),
                        ),
                        alignment: Alignment.center,
                        child: const Icon(Icons.sports_esports_rounded,
                            size: 15, color: kSuccessColor),
                      ),
                    ),
                  ),
                const SizedBox(width: 4),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: kSuccessColor.withAlpha(25),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: kSuccessColor.withAlpha(80), width: 0.5),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.circle, size: 5, color: kSuccessColor),
                      SizedBox(width: 3),
                      Text('AKTIF',
                          style: TextStyle(
                              color: kSuccessColor,
                              fontSize: 9,
                              fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // Timer + progress
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: kDeepBlack,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: kBorderColor, width: 0.5),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(_fmtDur(elapsed),
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.bold),
                            overflow: TextOverflow.ellipsis),
                      ),
                      if (remaining != null)
                        Flexible(
                          child: Text(_fmtDur(remaining),
                              style: TextStyle(
                                  color: isOvertime
                                      ? kWarningColor
                                      : kSuccessColor,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold),
                              overflow: TextOverflow.ellipsis),
                        )
                      else
                        Flexible(
                          child: Text(sess.isPaused ? 'PAUS' : 'Open',
                              style: TextStyle(
                                  color: sess.isPaused
                                      ? kWarningColor
                                      : kTextSecondary,
                                  fontSize: 11,
                                  fontWeight: sess.isPaused
                                      ? FontWeight.bold
                                      : FontWeight.normal),
                              overflow: TextOverflow.ellipsis),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  // Progress bar
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 4,
                      backgroundColor: kBorderColor,
                      valueColor: AlwaysStoppedAnimation(
                          isOvertime ? kWarningColor : kSuccessColor),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('${sess.bookedDurationMinutes ~/ 60}h',
                          style: const TextStyle(
                              color: kTextSecondary, fontSize: 10)),
                      Text(fmt.format(cost.toInt()),
                          style: const TextStyle(
                              color: kTextSecondary,
                              fontSize: 11,
                              fontWeight: FontWeight.bold)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          // Customer + start time
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 0),
            child: Row(
              children: [
                const Icon(Icons.person_outline_rounded,
                    size: 11, color: kTextSecondary),
                const SizedBox(width: 3),
                Expanded(
                  child: Text(sess.customerName ?? 'Umum',
                      style:
                          const TextStyle(color: kTextSecondary, fontSize: 10),
                      overflow: TextOverflow.ellipsis),
                ),
                const SizedBox(width: 8),
                const Icon(Icons.access_time_rounded,
                    size: 11, color: kTextSecondary),
                const SizedBox(width: 3),
                Text(DateFormat('HH:mm').format(sess.startTime.toLocal()),
                    style:
                        const TextStyle(color: kTextSecondary, fontSize: 10)),
                const SizedBox(width: 6),
                const Icon(Icons.sports_esports_rounded,
                    size: 11, color: kTextSecondary),
                const SizedBox(width: 2),
                Text('${console.includedSticks + sess.extraStickCount} stik',
                    style:
                        const TextStyle(color: kTextSecondary, fontSize: 10)),
              ],
            ),
          ),
          // ── Bonus waktu promo (mis. weekend) ─────────────────────────
          _buildPromoRow(context, sess),

          // Action buttons — hanya untuk user dengan izin rental.write
          if (canWrite)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _cancel(context),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: kErrorColor.withAlpha(120)),
                        foregroundColor: kErrorColor,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                      ),
                      child:
                          const Text('Batal', style: TextStyle(fontSize: 11)),
                    ),
                  ),
                  const SizedBox(width: 4),
                  if (sess.isOpenEnded) ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _togglePause(context, sess),
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(
                              color: (sess.isPaused
                                      ? kSuccessColor
                                      : kWarningColor)
                                  .withAlpha(120)),
                          foregroundColor:
                              sess.isPaused ? kSuccessColor : kWarningColor,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                        ),
                        child: Text(sess.isPaused ? 'Lanjut' : 'Pause',
                            style: const TextStyle(fontSize: 11)),
                      ),
                    ),
                    const SizedBox(width: 4),
                  ] else if (!sess.isPackage) ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () =>
                            _extendSession(context, sess, console.name),
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: kAccentPurple.withAlpha(120)),
                          foregroundColor: kAccentPurple,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                        ),
                        child: const Text('Tambah',
                            style: TextStyle(fontSize: 11)),
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                  Expanded(
                    flex: 2,
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => _end(context, elapsed),
                        borderRadius: BorderRadius.circular(8),
                        child: Ink(
                          decoration: BoxDecoration(
                            gradient: kGradientBlue,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.stop_circle_rounded,
                                  size: 14, color: Colors.white),
                              SizedBox(width: 4),
                              Text('Akhiri',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (canWrite && !sess.isMember && _paidRemaining(sess) > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => _saveTime(context),
                  icon: const Icon(Icons.schedule_rounded, size: 14),
                  label: Text(
                    'Simpan Waktu • sisa ${_paidRemaining(sess)} menit',
                    style: const TextStyle(fontSize: 11),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: kSuccessColor,
                    side: BorderSide(color: kSuccessColor.withAlpha(120)),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPromoRow(BuildContext context, ActiveSessionInfo sess) {
    final promoProv = context.watch<PromoProvider>();
    final rule = promoProv.activeFor(isMember: sess.isMember) ??
        (promoProv.activeFailed
            ? PromoBonusRuleModel.weekendFallback(isMember: sess.isMember)
            : null);
    if (rule == null) return const SizedBox.shrink();

    final paid = sess.paidDurationMinutes > 0
        ? sess.paidDurationMinutes
        : sess.bookedDurationMinutes;
    final eligible = paid >= rule.minPaidMinutes;

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (sess.promoBonusMinutes > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  const Icon(Icons.card_giftcard_rounded,
                      size: 14, color: kSuccessColor),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Bonus promo aktif: +${sess.promoBonusMinutes} menit '
                      '(${sess.promoApplyCount}×)',
                      style: const TextStyle(
                          color: kSuccessColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          OutlinedButton.icon(
            onPressed: eligible ? () => _applyPromo(context, sess, rule) : null,
            icon: Icon(Icons.card_giftcard_rounded,
                size: 14, color: eligible ? kSuccessColor : kTextSecondary),
            label: Text(
              eligible
                  ? 'Tambah Bonus +${rule.bonusMinutes} menit gratis'
                  : 'Bonus aktif setelah ${rule.minPaidMinutes} menit dibayar',
              style: TextStyle(
                  fontSize: 11,
                  color: eligible ? kSuccessColor : kTextSecondary),
            ),
            style: OutlinedButton.styleFrom(
              side: BorderSide(
                  color: (eligible ? kSuccessColor : kTextSecondary)
                      .withAlpha(120)),
              padding: const EdgeInsets.symmetric(vertical: 4),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _applyPromo(BuildContext context, ActiveSessionInfo sess,
      PromoBonusRuleModel rule) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kSurface,
        title: const Text('Pakai Bonus Waktu'),
        content: Text(
          'Tambahkan ${rule.bonusMinutes} menit gratis untuk sesi ini?\n\n'
          'Bonus saat ini: ${sess.promoBonusMinutes} menit '
          '(${sess.promoApplyCount}×).\n'
          'Harga tidak berubah.',
          style: const TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: kSuccessColor),
            child: Text('Tambah +${rule.bonusMinutes} menit'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final (err, updated) =
        await context.read<PromoProvider>().applyToSession(sess.id);
    if (!context.mounted) return;
    if (err == null) {
      showSuccessDialog(
          'Bonus +${updated?.promoBonusMinutes ?? rule.bonusMinutes} menit '
          'diterapkan (total bonus ${updated?.promoBonusMinutes ?? rule.bonusMinutes} menit).');
      await context.read<SessionProvider>().loadActive();
      if (context.mounted) {
        await context.read<ConsoleProvider>().loadOverview();
      }
    } else {
      showErrorDialog(err);
    }
  }

  // ── Maintenance ───────────────────────────────────────────────────────────
  Widget _buildMaintenance(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: kCardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kWarningColor.withAlpha(80), width: 0.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: kWarningColor.withAlpha(25),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.build_outlined,
                  color: kWarningColor, size: 16),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: _typeColor.withAlpha(25),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(console.consoleType,
                            style: TextStyle(
                                color: _typeColor,
                                fontSize: 9,
                                fontWeight: FontWeight.bold)),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(console.name,
                            style: const TextStyle(
                                color: kTextPrimary,
                                fontWeight: FontWeight.w600,
                                fontSize: 12),
                            overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  const Text('Dalam perawatan',
                      style: TextStyle(color: kTextSecondary, fontSize: 10)),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: kWarningColor.withAlpha(25),
                borderRadius: BorderRadius.circular(10),
                border:
                    Border.all(color: kWarningColor.withAlpha(80), width: 0.5),
              ),
              child: const Text('MAINT',
                  style: TextStyle(
                      color: kWarningColor,
                      fontSize: 8,
                      fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );
  }

  // ── Actions ───────────────────────────────────────────────────────────────
  Future<void> _cancel(BuildContext context) async {
    final sess = console.activeSession;
    if (sess == null) return;
    final action = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Batalkan Sesi'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Batalkan sesi ${console.name}?'),
            const SizedBox(height: 10),
            const Text(
              'Jika ada pembayaran pending yang belum dibayar, pilih '
              '"Simpan Tagihan" agar tagihan tetap tercatat sebagai piutang '
              'dan muncul di dashboard pending.',
              style: TextStyle(color: kTextSecondary, fontSize: 12),
            ),
            const SizedBox(height: 8),
            const Text(
              'Pilih "Hapus Tagihan" hanya jika sesi ini salah input / '
              'memang tidak ada tagihan.',
              style: TextStyle(color: kTextSecondary, fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, null),
              child: const Text('Batal')),
          TextButton(
            onPressed: () => Navigator.pop(context, 'writeOff'),
            style: TextButton.styleFrom(foregroundColor: kErrorColor),
            child: const Text('Hapus Tagihan'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, 'keep'),
            style: ElevatedButton.styleFrom(backgroundColor: kPrimaryBlue),
            child: const Text('Simpan Tagihan'),
          ),
        ],
      ),
    );
    if (action != null && context.mounted) {
      final consoleProvider = context.read<ConsoleProvider>();
      final sessionProvider = context.read<SessionProvider>();
      final cancelled = await sessionProvider.cancel(
        sess.id,
        writeOff: action == 'writeOff',
      );
      if (cancelled == null) {
        // Sesi sudah dibayar / tidak bisa dibatalkan: beri tahu kasir.
        if (context.mounted) {
          showErrorDialog(sessionProvider.error ??
              'Gagal membatalkan sesi. Sesi yang sudah lunas perlu refund.');
        }
        return;
      }
      // Optimistic update: segera hapus sesi aktif dari overview
      consoleProvider.clearActiveSessionFromOverview(sess.id);
      consoleProvider.setPendingMinutes(sess.id, 0);
      onReload();
    }
  }

  Future<void> _extendSession(
      BuildContext context, ActiveSessionInfo sess, String consoleName) async {
    final hoursCtrl = TextEditingController(text: '0');
    final minutesCtrl = TextEditingController(text: '0');
    final cashCtrl = TextEditingController();
    bool isPaid = true; // default: bayar sekarang
    String payMethod = PaymentMethodSelector.cash;

    // Muat aturan promo jika belum ada (mis. app baru dibuka atau jaringan
    // sempat gagal): jangan sampai opsi bonus tidak muncul hanya karena cache.
    final promoProv = context.read<PromoProvider>();
    var promoRule = promoProv.activeFor(isMember: sess.isMember);
    if (promoRule == null) {
      await promoProv.loadActive();
      if (!context.mounted) return;
      promoRule = promoProv.activeFor(isMember: sess.isMember);
    }
    // Bila server tidak terjangkau tetapi hari ini weekend, tetap tampilkan
    // opsi bonus (server akan memvalidasi saat diterapkan).
    if (promoRule == null && promoProv.activeFailed) {
      promoRule = PromoBonusRuleModel.weekendFallback(isMember: sess.isMember);
    }
    final paidMinutes = sess.paidDurationMinutes > 0
        ? sess.paidDurationMinutes
        : sess.bookedDurationMinutes;
    bool usePromo = false;

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) {
          // Kelayakan dihitung dari menit dibayar SETELAH tambahan, sehingga
          // sesi 30 menit yang ditambah 60 menit langsung memenuhi syarat.
          final additionalMin = (int.tryParse(hoursCtrl.text) ?? 0) * 60 +
              (int.tryParse(minutesCtrl.text) ?? 0);
          // Baris bonus SELALU ditampilkan bila aturan tersedia, termasuk
          // saat sudah dipakai, agar fitur tidak pernah "hilang".
          // Bonus boleh dipakai berulang; kelayakan hanya melihat menit dibayar.
          final promoVisible = promoRule != null;
          final promoEligible = promoVisible &&
              (paidMinutes + additionalMin) >= promoRule.minPaidMinutes;
          final promoShortfall = promoVisible && !promoEligible
              ? promoRule.minPaidMinutes - (paidMinutes + additionalMin)
              : 0;

          return AlertDialog(
            title: const Text('Tambah Waktu'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Tambah durasi untuk $consoleName',
                    style:
                        const TextStyle(color: kTextSecondary, fontSize: 12)),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: hoursCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Jam', hintText: '0'),
                      onChanged: (_) => setSt(() {}),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: minutesCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Menit', hintText: '0'),
                      onChanged: (_) => setSt(() {}),
                    ),
                  ),
                ]),
                const SizedBox(height: 16),
                // ── Bayar / Belum Bayar ──
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () => setSt(() => isPaid = true),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            color: isPaid
                                ? kSuccessColor.withAlpha(25)
                                : kCardColor,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isPaid ? kSuccessColor : kBorderColor,
                              width: isPaid ? 1.5 : 0.5,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.payments_outlined,
                                  size: 16,
                                  color:
                                      isPaid ? kSuccessColor : kTextSecondary),
                              const SizedBox(width: 6),
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text('Bayar',
                                      style: TextStyle(
                                          color: isPaid
                                              ? kSuccessColor
                                              : kTextSecondary,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: InkWell(
                        onTap: () => setSt(() => isPaid = false),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            color: !isPaid
                                ? kWarningColor.withAlpha(25)
                                : kCardColor,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: !isPaid ? kWarningColor : kBorderColor,
                              width: !isPaid ? 1.5 : 0.5,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.schedule_rounded,
                                  size: 16,
                                  color:
                                      !isPaid ? kWarningColor : kTextSecondary),
                              const SizedBox(width: 6),
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text('Belum Bayar',
                                      style: TextStyle(
                                          color: !isPaid
                                              ? kWarningColor
                                              : kTextSecondary,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // ── Cash field — only if Bayar ──
                if (isPaid)
                  TextField(
                    controller: cashCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Uang Diterima (Rp)',
                      prefixIcon: Icon(Icons.payments_outlined, size: 18),
                      hintText: '0',
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: kWarningColor.withAlpha(15),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: kWarningColor.withAlpha(40)),
                    ),
                    child: const Row(children: [
                      Icon(Icons.info_outline, size: 14, color: kWarningColor),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Pembayaran akan ditagih setelah sesi selesai. Notifikasi akan muncul di dashboard.',
                          style: TextStyle(color: kWarningColor, fontSize: 11),
                        ),
                      ),
                    ]),
                  ),
                // ── Metode pembayaran — hanya saat Bayar ──
                if (isPaid) ...[
                  const SizedBox(height: 12),
                  PaymentMethodSelector(
                    value: payMethod,
                    onChanged: (v) => setSt(() => payMethod = v),
                  ),
                ],
                if (promoVisible) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: kSuccessColor.withAlpha(15),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: kSuccessColor.withAlpha(60)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.card_giftcard_rounded,
                            size: 18, color: kSuccessColor),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(promoRule.name,
                                  style: const TextStyle(
                                      color: kTextPrimary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600)),
                              Text(
                                  promoEligible
                                      ? '+${promoRule.bonusMinutes} menit gratis, tanpa biaya'
                                      : 'Tambah $promoShortfall menit lagi untuk dapat '
                                          '${promoRule.bonusMinutes} menit gratis',
                                  style: TextStyle(
                                      color: promoEligible
                                          ? kTextSecondary
                                          : kWarningColor,
                                      fontSize: 10)),
                            ],
                          ),
                        ),
                        Switch(
                          value: usePromo && promoEligible,
                          activeThumbColor: kSuccessColor,
                          onChanged: promoEligible
                              ? (v) => setSt(() => usePromo = v)
                              : null,
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                const Text(
                  'Minimal tambahan 1 menit.',
                  style: TextStyle(
                      color: kTextSecondary,
                      fontSize: 10,
                      fontStyle: FontStyle.italic),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Batal'),
              ),
              ElevatedButton(
                onPressed: () {
                  final h = int.tryParse(hoursCtrl.text) ?? 0;
                  final m = int.tryParse(minutesCtrl.text) ?? 0;
                  final totalMin = h * 60 + m;
                  if (totalMin < 1) {
                    showErrorDialog('Minimal tambahan 1 menit');
                    return;
                  }
                  if (isPaid) {
                    final cash = double.tryParse(cashCtrl.text) ?? 0;
                    if (cash <= 0) {
                      showErrorDialog('Masukkan jumlah uang');
                      return;
                    }
                    Navigator.pop(ctx, {
                      'minutes': totalMin,
                      'cash': cash,
                      'paid': true,
                      'promo': usePromo && promoEligible,
                    });
                  } else {
                    Navigator.pop(ctx, {
                      'minutes': totalMin,
                      'cash': 0.0,
                      'paid': false,
                      'promo': usePromo && promoEligible,
                    });
                  }
                },
                style: ElevatedButton.styleFrom(backgroundColor: kAccentPurple),
                child: const Text('Tambah Waktu'),
              ),
            ],
          );
        },
      ),
    );

    if (result == null || !context.mounted) return;

    final additionalMin = result['minutes'] as int;
    final cash = result['cash'] as double;
    final paid = result['paid'] as bool;
    final withPromo = (result['promo'] as bool?) ?? false;

    final extended = await context.read<SessionProvider>().extend(
          id: sess.id,
          additionalMinutes: additionalMin,
          payNow: paid,
          cashReceived: cash,
          paymentMethod: payMethod,
        );

    if (context.mounted) {
      if (extended != null) {
        var bonusApplied = 0;
        String? bonusError;
        if (withPromo) {
          final (perr, updated) =
              await context.read<PromoProvider>().applyToSession(sess.id);
          if (perr != null) {
            bonusError = perr;
          } else {
            bonusApplied = updated?.promoBonusMinutes ?? 0;
          }
        }
        onReload();
        // Track pending payment dengan menit
        onExtendDone?.call(sess.id, paid, additionalMin);
        var msg = paid
            ? 'Waktu ditambah ${additionalMin ~/ 60}j ${additionalMin % 60}m — Dibayar'
            : 'Waktu ditambah ${additionalMin ~/ 60}j ${additionalMin % 60}m — Belum dibayar';
        if (bonusApplied > 0) {
          msg += '\nBonus promo +$bonusApplied menit diterapkan.';
        }
        if (bonusError != null) {
          msg += '\nBonus promo gagal: $bonusError';
        }
        if (bonusError != null) {
          showWarningDialog(msg);
        } else {
          paid ? showSuccessDialog(msg) : showWarningDialog(msg);
        }
      } else {
        showErrorDialog(
            context.read<SessionProvider>().error ?? 'Gagal menambah waktu');
      }
    }
  }

  int _paidRemaining(ActiveSessionInfo sess) {
    if (sess.paidDurationMinutes <= 0) return 0;
    final left = sess.paidDurationMinutes - sess.elapsed.inMinutes;
    return left < 0 ? 0 : left;
  }

  Future<void> _togglePause(
      BuildContext context, ActiveSessionInfo sess) async {
    final provider = context.read<SessionProvider>();
    final result = sess.isPaused
        ? await provider.resume(sess.id)
        : await provider.pause(sess.id);
    if (!context.mounted) return;
    if (result == null) {
      showErrorDialog(provider.error ?? 'Gagal mengubah status pause');
      return;
    }
    onReload();
  }

  void _end(BuildContext context, Duration elapsed) {
    final sess = console.activeSession;
    if (sess == null) return;
    final consoleProvider = context.read<ConsoleProvider>();
    final pendingMins = consoleProvider.pendingMinutes[sess.id] ?? 0;
    showDialog(
      context: context,
      builder: (_) => EndSessionDialog(
        sessionId: sess.id,
        consoleId: console.id,
        consoleName: console.name,
        consoleType: console.consoleType,
        customerName: sess.customerName,
        elapsed: elapsed,
        pendingMinutes: pendingMins,
        pricePerHour: console.pricePerHour,
        isMember: sess.isMember,
        isPackage: sess.isPackage,
        isOpenEnded: sess.isOpenEnded,
        remainingMinutes: sess.remainingMinutes,
        paidDurationMinutes: sess.paidDurationMinutes,
      ),
    ).then((_) {
      // Optimistic update: segera hapus sesi aktif dari overview
      consoleProvider.clearActiveSessionFromOverview(sess.id);
      consoleProvider.setPendingMinutes(sess.id, 0);
      onReload();
    });
  }

  void _saveTime(BuildContext context) {
    final sess = console.activeSession;
    if (sess == null) return;
    final consoleProvider = context.read<ConsoleProvider>();
    final pendingMins = consoleProvider.pendingMinutes[sess.id] ?? 0;
    showDialog(
      context: context,
      builder: (_) => EndSessionDialog(
        sessionId: sess.id,
        consoleId: console.id,
        consoleName: console.name,
        consoleType: console.consoleType,
        customerName: sess.customerName,
        elapsed: sess.elapsed,
        pendingMinutes: pendingMins,
        pricePerHour: console.pricePerHour,
        saveMode: true,
        isMember: sess.isMember,
        isPackage: sess.isPackage,
        isOpenEnded: sess.isOpenEnded,
        remainingMinutes: sess.remainingMinutes,
        paidDurationMinutes: sess.paidDurationMinutes,
      ),
    ).then((_) {
      consoleProvider.clearActiveSessionFromOverview(sess.id);
      consoleProvider.setPendingMinutes(sess.id, 0);
      onReload();
    });
  }
}

// ─── History Tab ─────────────────────────────────────────────────────────────
class _HistoryTab extends StatefulWidget {
  final VoidCallback onRefresh;
  const _HistoryTab({required this.onRefresh});

  @override
  State<_HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<_HistoryTab> {
  final PaymentService _paymentService = PaymentService();
  DateTime? _selectedDate;
  List<RentalTransactionModel> _items = const [];
  bool _loading = true;
  String? _error;
  int _requestId = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    // Segarkan riwayat secara berkala agar transaksi baru (termasuk dari
    // dashboard) langsung terlihat tanpa harus membuka ulang tab.
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) _load(silent: true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    final id = ++_requestId;
    if (mounted && !silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final date = _selectedDate == null
          ? null
          : DateFormat('yyyy-MM-dd').format(_selectedDate!);
      final items = await _paymentService.getRentalHistory(date: date);
      if (!mounted || id != _requestId) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || id != _requestId) return;
      setState(() {
        // Saat refresh diam-diam, pertahankan data lama agar daftar tidak
        // berkedip kosong hanya karena gangguan jaringan sesaat.
        if (!silent || _items.isEmpty) {
          _error = e.toString().replaceFirst('Exception: ', '');
        }
        _loading = false;
      });
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate ?? now,
      firstDate: DateTime(2024),
      lastDate: now,
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
            colorScheme: const ColorScheme.dark(primary: kPrimaryBlue)),
        child: child!,
      ),
    );
    if (picked != null && mounted) {
      setState(() => _selectedDate = picked);
      _load();
    }
  }

  void _clearDate() {
    setState(() => _selectedDate = null);
    _load();
  }

  Future<void> _refresh() async {
    await _load();
    widget.onRefresh();
  }

  @override
  Widget build(BuildContext context) {
    final fmt = NumberFormat('#,###', 'id');
    final totalPaid = _items.fold<double>(0, (sum, t) => sum + t.paidAmount);
    final totalPending =
        _items.fold<double>(0, (sum, t) => sum + t.pendingAmount);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text('Riwayat Transaksi',
                        style: TextStyle(
                            color: kTextPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700)),
                  ),
                  if (_selectedDate != null)
                    TextButton(
                      onPressed: _clearDate,
                      child: const Text('Semua tanggal',
                          style: TextStyle(fontSize: 11)),
                    ),
                ],
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${_items.length} sesi • Dibayar Rp '
                      '${fmt.format(totalPaid.toInt())}'
                      '${totalPending > 0 ? ' • Pending Rp ${fmt.format(totalPending.toInt())}' : ''}',
                      style:
                          const TextStyle(color: kTextSecondary, fontSize: 11),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.calendar_month_rounded, size: 15),
                    label: Text(
                      _selectedDate == null
                          ? 'Pilih tanggal'
                          : DateFormat('dd/MM/yyyy').format(_selectedDate!),
                      style: const TextStyle(fontSize: 11),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kPrimaryBlue,
                      side: BorderSide(color: kPrimaryBlue.withAlpha(80)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      minimumSize: Size.zero,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: _loading && _items.isEmpty
              ? const Center(
                  child: CircularProgressIndicator(color: kPrimaryBlue))
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.error_outline_rounded,
                                size: 48, color: kErrorColor),
                            const SizedBox(height: 10),
                            Text(_error!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: kErrorColor)),
                            const SizedBox(height: 12),
                            OutlinedButton(
                                onPressed: _load,
                                child: const Text('Coba Lagi')),
                          ],
                        ),
                      ),
                    )
                  : _items.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.history_rounded,
                                  size: 64, color: kTextSecondary),
                              const SizedBox(height: 12),
                              Text(
                                _selectedDate == null
                                    ? 'Belum ada transaksi'
                                    : 'Tidak ada transaksi pada tanggal '
                                        '${DateFormat('dd/MM/yyyy').format(_selectedDate!)}',
                                style: const TextStyle(
                                    color: kTextSecondary, fontSize: 14),
                              ),
                            ],
                          ),
                        )
                      : RefreshIndicator(
                          color: kPrimaryBlue,
                          backgroundColor: kSurface,
                          onRefresh: _refresh,
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                            itemCount: _items.length,
                            itemBuilder: (ctx, i) =>
                                _TransactionCard(item: _items[i]),
                          ),
                        ),
        ),
      ],
    );
  }
}

class _TransactionCard extends StatelessWidget {
  final RentalTransactionModel item;
  const _TransactionCard({required this.item});

  Color _typeColor(String type) {
    switch (type) {
      case 'PS5':
        return kAccentPurple;
      case 'PS3':
        return kNeonPink;
      case 'AndroidTV':
        return kSuccessColor;
      default:
        return kPrimaryBlue;
    }
  }

  Color get _statusColor {
    if (item.isPending && !item.isRunningOpenSession) return kWarningColor;
    switch (item.sessionStatus) {
      case 'completed':
        return kSuccessColor;
      case 'active':
        return kPrimaryBlue;
      case 'interrupted':
        return kWarningColor;
      case 'recovered':
        return kWarningColor;
      default:
        return kErrorColor;
    }
  }

  @override
  Widget build(BuildContext context) {
    final fmt = NumberFormat('#,###', 'id');
    final dateFmt = DateFormat('dd MMM yyyy • HH:mm', 'id');
    final typeColor = _typeColor(item.consoleType);
    final rowDate = item.createdAt ?? item.paidAt;
    final paidAt = rowDate == null ? '-' : dateFmt.format(rowDate.toLocal());

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: kCardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kBorderColor, width: 0.5),
      ),
      child: ListTile(
        onTap: () => showSessionReceiptDialog(
          context,
          sessionId: item.sessionId,
          title:
              'Struk ${item.consoleName.isEmpty ? 'Transaksi' : item.consoleName}'
              ' • ${DateFormat('dd/MM/yyyy').format((item.createdAt ?? item.paidAt ?? DateTime.now()).toLocal())}',
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: typeColor.withAlpha(25),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: typeColor.withAlpha(80), width: 0.5),
          ),
          child: Icon(
            item.isExtension
                ? Icons.more_time_rounded
                : Icons.receipt_long_rounded,
            color: typeColor,
            size: 22,
          ),
        ),
        title: Row(
          children: [
            if (item.transactionNo > 0) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: typeColor.withAlpha(20),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: typeColor.withAlpha(60)),
                ),
                child: Text('No. ${item.transactionNo}',
                    style: TextStyle(
                        color: typeColor,
                        fontSize: 9,
                        fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text(
                item.consoleName.isEmpty ? item.consoleType : item.consoleName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: kTextPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 13),
              ),
            ),
            Text(
                item.isRunningOpenSession
                    ? 'Tagihan saat selesai'
                    : 'Rp ${fmt.format(item.totalPayment.toInt())}',
                style: TextStyle(
                    color: item.isPending && !item.isRunningOpenSession
                        ? kWarningColor
                        : kSuccessColor,
                    fontWeight: FontWeight.w700,
                    fontSize: item.isRunningOpenSession ? 10 : 13)),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${item.customerName} • ${item.transactionLabel}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: kTextSecondary, fontSize: 11)),
            Text('$paidAt • ${item.methodLabel}',
                style: const TextStyle(color: kTextSecondary, fontSize: 10)),
            if (item.isPending && item.pendingAmount > 0)
              Text('Sisa tagihan Rp ${fmt.format(item.pendingAmount.toInt())}',
                  style: const TextStyle(
                      color: kWarningColor,
                      fontSize: 10,
                      fontWeight: FontWeight.w600)),
            if (item.isRunningOpenSession)
              const Text('Pembayaran pending — tagihan dihitung saat selesai',
                  style: TextStyle(
                      color: kWarningColor,
                      fontSize: 10,
                      fontWeight: FontWeight.w600)),
            if (item.notes.isNotEmpty)
              Text(item.notes,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: kTextSecondary, fontSize: 10)),
          ],
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: _statusColor.withAlpha(22),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: _statusColor.withAlpha(60)),
              ),
              child: Text(item.displayStatusLabel,
                  style: TextStyle(
                      color: _statusColor,
                      fontSize: 9,
                      fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 4),
            const Icon(Icons.chevron_right_rounded,
                size: 16, color: kTextSecondary),
          ],
        ),
      ),
    );
  }
}

class _TvVolumeButtons extends StatelessWidget {
  final String consoleId;
  const _TvVolumeButtons({required this.consoleId});

  @override
  Widget build(BuildContext context) {
    return Consumer<ConsoleProvider>(
      builder: (context, cp, _) {
        final busy = cp.volumeTarget == consoleId;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _button(context, cp, busy, 'down', Icons.volume_down_rounded,
                'Turunkan volume TV'),
            const SizedBox(width: 2),
            _button(context, cp, busy, 'up', Icons.volume_up_rounded,
                'Naikkan volume TV'),
          ],
        );
      },
    );
  }

  Widget _button(BuildContext context, ConsoleProvider cp, bool busy,
      String action, IconData icon, String tooltip) {
    final active = busy && cp.volumeAction == action;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: busy
            ? null
            : () async {
                final ok = await cp.volume(consoleId, action);
                if (!ok && context.mounted) {
                  showErrorDialog(cp.error ?? 'Gagal mengatur volume TV');
                }
              },
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: 27,
          height: 27,
          decoration: BoxDecoration(
            color: kCardColor,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: kBorderColor, width: 0.6),
          ),
          alignment: Alignment.center,
          child: active
              ? const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                      strokeWidth: 1.5, color: kTextSecondary),
                )
              : Icon(icon, size: 15, color: kTextSecondary),
        ),
      ),
    );
  }
}
