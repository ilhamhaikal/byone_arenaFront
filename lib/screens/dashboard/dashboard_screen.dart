import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../config/app_theme.dart';
import '../../config/permissions.dart' as app_perms;
import '../../services/app_info_service.dart';
import '../../services/app_update_service.dart';
import '../../services/desktop_update_service.dart';
import '../../config/feature_flags.dart';
import '../../config/platform_config.dart';
import '../../config/brand_config.dart';
import '../../models/session_model.dart';
import '../../models/dashboard_summary_model.dart';
import '../../models/pending_session_bill.dart';
import '../../models/ingredient_model.dart';
import '../../models/food_order_model.dart';
import '../../providers/food_order_provider.dart';
import '../../providers/payment_provider.dart';
import '../food_order/food_order_form_dialog.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/premium_background.dart';
import '../../widgets/dashboard_stat_card.dart';
import '../../widgets/payment_method_breakdown.dart';
import '../../widgets/payment_method_selector.dart';
import '../../widgets/receivable_handover_dialog.dart';
import '../../widgets/activity_timeline.dart';
import '../../utils/activity_helper.dart';
import '../../widgets/premium_revenue_chart.dart';
import '../../providers/console_provider.dart';
import '../../providers/dashboard_summary_provider.dart';
import '../../providers/session_provider.dart';
import '../../providers/stick_price_provider.dart';
import '../../providers/activity_provider.dart';
import '../../providers/revenue_chart_provider.dart';
import '../../providers/ingredient_provider.dart';
import '../../providers/menu_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/license_provider.dart';
import '../../services/api_service.dart';
import '../../services/admin_event_service.dart';
import '../license/license_screen.dart';
import '../membership/membership_screen.dart';
import '../rental/rental_screen.dart';
import '../rental/change_duration_dialog.dart';
import '../rental/add_stick_dialog.dart';
import '../receipt/receipt_dialog.dart';
import '../rental/move_session_dialog.dart';
import '../rental/recover_session_dialog.dart';
import '../discount/discount_screen.dart';
import '../voucher/voucher_screen.dart';
import '../promo/promo_bonus_screen.dart';
import '../menu/menu_screen.dart';
import '../ingredient/ingredient_screen.dart';
import '../food_order/food_order_screen.dart';
import '../rental_package/rental_package_screen.dart';
import '../console/console_screen.dart';
import '../notification/notification_screen.dart';
import '../report/report_screen.dart';
import '../report/deposit_report_screen.dart';
import '../stock/stock_log_screen.dart';
import '../booking/booking_screen.dart';
import '../daily_rental/daily_rental_screen.dart';
import '../deposit/deposit_screen.dart';
import '../tv_log/tv_log_screen.dart';
import '../user/user_screen.dart';
import '../controller_health/controller_health_page.dart';
import '../cctv/cctv_screen.dart';
import '../transaction_correction/transaction_correction_screen.dart';

import '../../utils/app_dialog.dart';

import '../../utils/responsive.dart';

// ─── Dashboard shell ────────────────────────────────────────────────────────
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with WidgetsBindingObserver {
  int _currentIndex = 0;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  StreamSubscription<AdminEvent>? _adminEventSub;
  Timer? _eventRefreshTimer;

  // Default: hanya submenu Rental yang terbuka; grup lain tertutup agar
  // sidebar tidak terlalu panjang. Grup lain terbuka otomatis saat dipilih.
  late final Set<String> _expandedGroups = {'Rental'};

  /// Sidebar permanen terbuka secara default di layar lebar.
  bool _sidebarOpen = true;

  void setPage(int index) {
    if (index >= 0 && index < _navItems.length) {
      setState(() {
        _currentIndex = index;
        _expandGroupOf(index);
      });
      // Menu Member hidup di IndexedStack (initState hanya sekali). Muat ulang
      // data pelanggan setiap kali tab dibuka supaya poin & bank waktu yang
      // baru diperbarui (mis. setelah akhiri sesi) langsung terlihat.
      if (_navItems[index].id == 'member') {
        context.read<CustomerProvider>().loadAll();
      }
      // Kembali ke dashboard: muat ulang data supaya perubahan dari perangkat
      // lain langsung terlihat. Event push juga menandai dirty saat halaman
      // ini tidak aktif.
      if (_navItems[index].id == 'dashboard') {
        _refreshDashboardData();
      }
    }
  }

  void _goTo(int index, {bool fromDrawer = false}) {
    setPage(index);
    if (fromDrawer) {
      _scaffoldKey.currentState?.closeDrawer();
    }
  }

  /// Buka grup sidebar yang memuat halaman tersebut agar menu aktif terlihat.
  void _expandGroupOf(int index) {
    final id = _navItems[index].id;
    for (final g in _navGroups) {
      if (g.ids.contains(id)) {
        _expandedGroups.add(g.title);
        return;
      }
    }
  }

  void _toggleGroup(String title) {
    setState(() {
      if (!_expandedGroups.remove(title)) _expandedGroups.add(title);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      // Timer/event bisa tertunda saat aplikasi di background (terutama HP).
      // Sambungkan ulang event stream dan paksa refresh saat kembali aktif.
      AdminEventService.instance.connect();
      _refreshDashboardData();
    }
  }

  void _onAdminEvent(AdminEvent event) {
    if (!mounted) return;

    // Perubahan user/permission: muat ulang profil agar sidebar langsung
    // mengikuti hak akses terbaru. CONNECTED hanya sinyal koneksi, bukan
    // perubahan data; jangan memicu request/notify saat frame sedang dibangun.
    if (event.type != 'CONNECTED' && event.hasTopic('users')) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.read<AuthProvider>().checkAuth();
      });
    }

    if (!event.hasTopic('dashboard')) return;
    if (_currentIndex != _navItems.indexWhere((e) => e.id == 'dashboard')) {
      return;
    }
    _eventRefreshTimer?.cancel();
    _eventRefreshTimer = Timer(const Duration(milliseconds: 450), () {
      if (!mounted) return;
      if (_currentIndex != _navItems.indexWhere((e) => e.id == 'dashboard')) {
        return;
      }
      _refreshDashboardData();
    });
  }

  void _refreshDashboardData() {
    if (!mounted) return;
    context.read<SessionProvider>().loadActive();
    context.read<ConsoleProvider>().loadOverview();
    context.read<DashboardSummaryProvider>().loadSummary();
    context.read<FoodOrderProvider>().loadOrders();
    context.read<RevenueChartProvider>().loadChart();
    context.read<ActivityProvider>().refresh();
    context.read<IngredientProvider>().loadExpired(days: 3);
    context.read<LicenseProvider>().loadStatus(silent: true);
    // Banner pending ikut diperbarui saat ada event pembayaran/sesi.
    context.read<PaymentProvider>().refreshPending();
  }

  /// Pindah tab berdasarkan key di [_navItems] (bukan nomor indeks, agar
  /// penambahan menu tidak menggeser tujuan tombol).
  void setPageByKey(String key) {
    final idx = _navItems.indexWhere((e) => e.id == key);
    if (idx >= 0) setPage(idx);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final session = context.read<SessionProvider>();
      final console = context.read<ConsoleProvider>();
      final dashSummary = context.read<DashboardSummaryProvider>();
      session.loadActive();
      if (console.overview.isEmpty && !console.isLoading) {
        console.loadOverview();
      }
      dashSummary.loadSummary();
      context.read<StickPriceProvider>().load();
      context.read<FoodOrderProvider>().loadOrders();
      // Muat aktivitas terbaru tanpa timer polling. Setelah ini, event
      // admin akan memicu refresh ketika ada perubahan data.
      context.read<ActivityProvider>().refresh();
      // Muat data grafik pendapatan
      context.read<RevenueChartProvider>().loadChart();
      // Muat status lisensi (banner peringatan di dashboard)
      context.read<LicenseProvider>().loadStatus(silent: true);
      // Push event: dashboard/setoran/laporan tidak lagi polling periodik.
      _adminEventSub?.cancel();
      _adminEventSub = AdminEventService.instance.events.listen(_onAdminEvent);
      AdminEventService.instance.connect();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _adminEventSub?.cancel();
    _eventRefreshTimer?.cancel();
    AdminEventService.instance.disconnect();
    super.dispose();
  }

  static const _navItems = <_NavItem>[
    _NavItem(Icons.dashboard_outlined, Icons.dashboard_rounded, 'Dashboard',
        'dashboard', 'dashboard'),
    _NavItem(Icons.sports_esports_outlined, Icons.sports_esports, 'Rental',
        'rental', 'rental'),
    _NavItem(Icons.nights_stay_outlined, Icons.nights_stay_rounded,
        'Paket Rental', 'rental', 'rental_package'),
    _NavItem(Icons.videogame_asset_outlined, Icons.videogame_asset_rounded,
        'Konsol', 'console', 'console'),
    _NavItem(Icons.tv_outlined, Icons.tv_rounded, 'Log TV', 'tv_log', 'tv_log'),
    _NavItem(Icons.people_outline_rounded, Icons.people_rounded, 'Member',
        'member', 'member'),
    _NavItem(Icons.local_offer_outlined, Icons.local_offer_rounded, 'Diskon',
        'discount', 'discount'),
    _NavItem(Icons.confirmation_number_outlined, Icons.confirmation_number,
        'Voucher', 'voucher', 'voucher'),
    _NavItem(Icons.card_giftcard_outlined, Icons.card_giftcard_rounded,
        'Bonus Waktu', 'promo_bonus', 'promo_bonus'),
    _NavItem(Icons.restaurant_menu_outlined, Icons.restaurant_menu_rounded,
        'Menu', 'menu', 'menu'),
    _NavItem(
        Icons.egg_outlined, Icons.egg_rounded, 'Bahan', 'menu', 'ingredient'),
    _NavItem(Icons.receipt_long_outlined, Icons.receipt_long_rounded, 'Pesanan',
        'food_order', 'food_order'),
    _NavItem(Icons.savings_outlined, Icons.savings_rounded, 'Setoran',
        'deposit', 'deposit'),
    _NavItem(Icons.campaign_outlined, Icons.campaign_rounded, 'Notifikasi',
        'notif', 'notif'),
    _NavItem(Icons.assessment_outlined, Icons.assessment_rounded, 'Laporan',
        'report', 'report'),
    _NavItem(Icons.inventory_2_outlined, Icons.inventory_2_rounded,
        'Laporan Stok', 'report', 'report_stock'),
    _NavItem(Icons.savings_outlined, Icons.savings_rounded, 'Laporan Setoran',
        'report', 'report_deposit'),
    _NavItem(Icons.event_available_outlined, Icons.event_available_rounded,
        'Booking', 'booking', 'booking'),
    _NavItem(Icons.home_outlined, Icons.home_rounded, 'Rental Harian',
        'rental_harian', 'rental_harian'),
    _NavItem(Icons.people_outline_rounded, Icons.people, 'User',
        'user_management', 'user_management'),
    _NavItem(Icons.verified_outlined, Icons.verified_rounded, 'Lisensi',
        'license', 'license'),
    _NavItem(Icons.gamepad_outlined, Icons.gamepad_rounded, 'Controller',
        'controller', 'controller'),
    _NavItem(Icons.videocam_outlined, Icons.videocam_rounded, 'CCTV', 'cctv',
        'cctv'),
    _NavItem(
        Icons.edit_note_rounded,
        Icons.edit_note_rounded,
        'Koreksi Transaksi',
        'transaction_correction',
        'transaction_correction'),
  ];

  /// Pengelompokan menu sidebar. ids merujuk ke [_navItems]; satu id = menu
  /// tunggal, lebih dari satu = submenu yang bisa dibuka/tutup.
  static const _navGroups = <_NavGroup>[
    _NavGroup('Dashboard', Icons.dashboard_outlined, Icons.dashboard_rounded,
        ['dashboard']),
    _NavGroup('Rental', Icons.sports_esports_outlined, Icons.sports_esports,
        ['rental', 'rental_package', 'booking', 'rental_harian']),
    _NavGroup('Penjualan', Icons.restaurant_menu_outlined,
        Icons.restaurant_menu_rounded, ['food_order', 'menu', 'ingredient']),
    _NavGroup('Keuangan', Icons.account_balance_wallet_outlined,
        Icons.account_balance_wallet_rounded, ['deposit']),
    _NavGroup('Log & Notifikasi', Icons.tv_outlined, Icons.tv_rounded,
        ['tv_log', 'notif']),
    _NavGroup('Laporan', Icons.assessment_outlined, Icons.assessment_rounded,
        ['report', 'report_stock', 'report_deposit']),
    _NavGroup('Management', Icons.admin_panel_settings_outlined,
        Icons.admin_panel_settings_rounded, [
      'console',
      'cctv',
      'voucher',
      'discount',
      'promo_bonus',
      'member',
      'user_management',
      'transaction_correction',
      'license',
      'controller'
    ]),
  ];

  @override
  Widget build(BuildContext context) {
    // Sebelum lisensi aktif, seluruh dashboard (termasuk sidebar/menu) diganti
    // dengan layar aktivasi. Ini mencegah menu lain dibuka lewat navigasi.
    final lockStatus = context.watch<LicenseProvider>().status;
    if (lockStatus != null && lockStatus.isBlocked) {
      return const LicenseScreen(autoStartOnline: true);
    }
    final pages = [
      _HomeTab(
        onOpenDeposit: () => setPageByKey('deposit'),
        isActive:
            _currentIndex == _navItems.indexWhere((e) => e.id == 'dashboard'),
      ),
      RentalScreen(
        isActive:
            _currentIndex == _navItems.indexWhere((e) => e.id == 'rental'),
      ),
      const RentalPackageScreen(),
      ConsoleScreen(
        isActive:
            _currentIndex == _navItems.indexWhere((e) => e.id == 'console'),
      ),
      const TvLogScreen(),
      const MembershipScreen(),
      const DiscountScreen(),
      const VoucherScreen(),
      const PromoBonusScreen(),
      const MenuScreen(),
      const IngredientScreen(),
      const FoodOrderScreen(),
      DepositScreen(
        isActive:
            _currentIndex == _navItems.indexWhere((e) => e.id == 'deposit'),
      ),
      const NotificationScreen(),
      ReportScreen(
        isActive:
            _currentIndex == _navItems.indexWhere((e) => e.id == 'report'),
      ),
      const StockLogScreen(),
      const DepositReportScreen(),
      const BookingScreen(),
      const DailyRentalScreen(),
      const UserScreen(),
      const LicenseScreen(),
      ControllerHealthPage(
        isActive: _currentIndex ==
            _navItems.indexWhere((item) => item.id == 'controller'),
        onBack: () => setPageByKey('dashboard'),
      ),
      CctvScreen(
        isActive:
            _currentIndex == _navItems.indexWhere((item) => item.id == 'cctv'),
      ),
      TransactionCorrectionScreen(
        isActive: _currentIndex ==
            _navItems.indexWhere((item) => item.id == 'transaction_correction'),
      ),
    ];
    final screenWidth = MediaQuery.sizeOf(context).width;
    // Layar lebar: sidebar permanen (bisa ditutup). Layar kecil: drawer.
    final permanentSidebar = screenWidth >= 1000;

    return Scaffold(
      key: _scaffoldKey,
      drawer: permanentSidebar
          ? null
          : Drawer(
              backgroundColor: const Color(0xFF0A0A0F),
              width: 258,
              child: _buildSidebar(context, inDrawer: true),
            ),
      body: Row(
        children: [
          if (permanentSidebar && _sidebarOpen)
            SizedBox(
              width: 258,
              child: _buildSidebar(context, inDrawer: false),
            ),
          Expanded(
            child: Stack(
              children: [
                IndexedStack(index: _currentIndex, children: pages),
                // Tombol menu: tutup/buka sidebar (lebar) atau buka drawer (kecil)
                Positioned(
                  left: 0,
                  top: MediaQuery.of(context).padding.top + 4,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () {
                        if (permanentSidebar) {
                          setState(() => _sidebarOpen = !_sidebarOpen);
                        } else {
                          _scaffoldKey.currentState?.openDrawer();
                        }
                      },
                      borderRadius: const BorderRadius.horizontal(
                          right: Radius.circular(20)),
                      child: Container(
                        width: 36,
                        height: 40,
                        decoration: BoxDecoration(
                          color: const Color(0xCC0A0A0F),
                          borderRadius: const BorderRadius.horizontal(
                              right: Radius.circular(20)),
                          border: Border.all(color: kBorderColor.withAlpha(80)),
                        ),
                        child: const Icon(Icons.menu_rounded,
                            color: kPrimaryBlue, size: 20),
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

  /// Daftar item yang tampil untuk satu grup.
  List<Widget> _buildGroupChildren(
    List<String> ids,
    AuthProvider auth, {
    required bool inDrawer,
    required bool indent,
  }) {
    final out = <Widget>[];

    for (final id in ids) {
      if (id == 'controller' && !kControllerHealthEnabled) continue;

      final index = _navItems.indexWhere((e) => e.id == id);
      if (index < 0) continue;
      if (!_canAccessNav(auth, _navItems[index].permKey)) continue;

      out.add(_SideNavItem(
        inactiveIcon: _navItems[index].inactiveIcon,
        activeIcon: _navItems[index].activeIcon,
        label: _navItems[index].label,
        isActive: index == _currentIndex,
        indent: indent,
        onTap: () => _goTo(index, fromDrawer: inDrawer),
      ));
    }

    return out;
  }

  bool _groupContainsActive(List<String> ids, AuthProvider auth) {
    for (final id in ids) {
      if (id == 'controller' && !kControllerHealthEnabled) continue;
      final index = _navItems.indexWhere((e) => e.id == id);
      if (index < 0) continue;
      if (!_canAccessNav(auth, _navItems[index].permKey)) continue;
      if (index == _currentIndex) return true;
    }
    return false;
  }

  Widget _buildSidebar(BuildContext context, {required bool inDrawer}) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0A0A0F),
        border: inDrawer
            ? null
            : const Border(right: BorderSide(color: kBorderColor, width: 0.6)),
      ),
      child: SafeArea(
        child: Column(
          children: [
            const _SidebarHeader(),
            const Divider(color: kBorderColor, height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  for (final group in _navGroups)
                    Consumer<AuthProvider>(
                      builder: (_, auth, __) {
                        final singleItemGroup = group.ids.length == 1 &&
                            !group.ids.first.startsWith('@');
                        final children = _buildGroupChildren(
                          group.ids,
                          auth,
                          inDrawer: inDrawer,
                          indent: !singleItemGroup,
                        );
                        if (children.isEmpty) return const SizedBox.shrink();

                        if (singleItemGroup) return children.first;

                        final expanded = _expandedGroups.contains(group.title);
                        final containsActive =
                            _groupContainsActive(group.ids, auth);

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _SideNavGroupHeader(
                              label: group.title,
                              icon: containsActive
                                  ? group.activeIcon
                                  : group.inactiveIcon,
                              expanded: expanded,
                              highlighted: containsActive,
                              onTap: () => _toggleGroup(group.title),
                            ),
                            if (expanded)
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: children,
                              ),
                          ],
                        );
                      },
                    ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: _SidebarPromoCard(),
            ),
            const Divider(color: kBorderColor, height: 1),
            _LogoutButton(
              onOpenDeposit: () => setPageByKey('deposit'),
            ),
            const _SidebarVersion(),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

// ── Sidebar header ──────────────────────────────────────────────────────────
class _SidebarHeader extends StatelessWidget {
  const _SidebarHeader();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Image.asset(BrandConfig.logoAsset, width: 36, height: 36),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('MENU',
                        style: TextStyle(
                            color: kTextSecondary,
                            fontSize: 10,
                            letterSpacing: 2,
                            fontWeight: FontWeight.w700)),
                    Text(BrandConfig.appName,
                        style: TextStyle(
                            color: kPrimaryBlue.withAlpha(180),
                            fontSize: 12,
                            fontWeight: FontWeight.w700)),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ── Sidebar menu item ───────────────────────────────────────────────────────
class _NavItem {
  final IconData inactiveIcon;
  final IconData activeIcon;
  final String label;
  final String permKey;
  final String id;

  const _NavItem(
      this.inactiveIcon, this.activeIcon, this.label, this.permKey, this.id);
}

class _NavGroup {
  final String title;
  final IconData inactiveIcon;
  final IconData activeIcon;
  final List<String> ids;

  const _NavGroup(this.title, this.inactiveIcon, this.activeIcon, this.ids);
}

/// Aturan tampil menu di sidebar. Disamakan dengan pembatasan akses API dan
/// katalog permission backend (`internal/domain/entity/permission.go`).
bool _canAccessNav(AuthProvider auth, String permKey) {
  return app_perms.canAccessNav(auth.user, permKey);
}

/// Header grup sidebar (bisa dibuka/tutup).
class _SideNavGroupHeader extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool expanded;
  final bool highlighted;
  final VoidCallback onTap;

  const _SideNavGroupHeader({
    required this.label,
    required this.icon,
    required this.expanded,
    required this.highlighted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: highlighted
                ? BoxDecoration(
                    color: kPrimaryBlue.withAlpha(16),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: kPrimaryBlue.withAlpha(70), width: 0.7),
                  )
                : null,
            child: Row(
              children: [
                Icon(icon,
                    color: highlighted ? kPrimaryBlue : kTextSecondary,
                    size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: highlighted ? Colors.white : kTextSecondary,
                      fontSize: 13,
                      fontWeight:
                          highlighted ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                ),
                AnimatedRotation(
                  turns: expanded ? 0.5 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: const Icon(Icons.expand_more_rounded,
                      color: kTextSecondary, size: 18),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SideNavItem extends StatelessWidget {
  final IconData inactiveIcon;
  final IconData activeIcon;
  final String label;
  final bool isActive;
  final VoidCallback onTap;
  final bool indent;

  const _SideNavItem({
    required this.inactiveIcon,
    required this.activeIcon,
    required this.label,
    required this.isActive,
    required this.onTap,
    this.indent = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
            padding: EdgeInsets.symmetric(
                horizontal: indent ? 26 : 14, vertical: indent ? 10 : 12),
            decoration: isActive
                ? BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        kPrimaryBlue.withAlpha(50),
                        kAccentPurple.withAlpha(35),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: kPrimaryBlue.withAlpha(130),
                      width: 0.8,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: kPrimaryBlue.withAlpha(30),
                        blurRadius: 12,
                        spreadRadius: 1,
                        offset: const Offset(0, 2),
                      ),
                      BoxShadow(
                        color: kAccentPurple.withAlpha(15),
                        blurRadius: 20,
                        spreadRadius: 0,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  )
                : null,
            child: Row(
              children: [
                // Left accent bar when active
                if (isActive)
                  Container(
                    width: 3,
                    height: indent ? 20 : 24,
                    margin: EdgeInsets.only(right: indent ? 9 : 11),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [kPrimaryBlue, kAccentPurple],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                      borderRadius: BorderRadius.circular(2),
                      boxShadow: [
                        BoxShadow(
                          color: kPrimaryBlue.withAlpha(100),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                  ),
                Icon(
                  isActive ? activeIcon : inactiveIcon,
                  color: isActive ? kPrimaryBlue : kTextSecondary,
                  size: indent ? 18 : 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isActive ? Colors.white : kTextSecondary,
                      fontSize: indent ? 12 : 13,
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
                // Active indicator dot
                if (isActive)
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: kPrimaryBlue,
                      boxShadow: [
                        BoxShadow(
                          color: kPrimaryBlue.withAlpha(150),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════
// Sidebar Promo Card — LEVEL UP YOUR GAME
// ═════════════════════════════════════════════════════════════════
class _SidebarPromoCard extends StatelessWidget {
  const _SidebarPromoCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            kAccentPurple.withAlpha(30),
            kPrimaryBlue.withAlpha(15),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kAccentPurple.withAlpha(50), width: 0.8),
        boxShadow: [
          BoxShadow(
            color: kAccentPurple.withAlpha(20),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        children: [
          // Decorative circles
          Positioned(
            right: -10,
            top: -10,
            child: Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border:
                    Border.all(color: kAccentPurple.withAlpha(30), width: 1),
              ),
            ),
          ),
          Positioned(
            right: 5,
            top: 5,
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: kNeonPink.withAlpha(40), width: 1),
              ),
            ),
          ),
          // Content
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Neon controller icon
              Center(
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [kAccentPurple, kNeonPink],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: kAccentPurple.withAlpha(70),
                        blurRadius: 16,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: const Icon(Icons.sports_esports,
                      color: Colors.white, size: 22),
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'LEVEL UP',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 2),
              ShaderMask(
                shaderCallback: (bounds) => const LinearGradient(
                  colors: [kPrimaryBlue, kAccentPurple, kNeonPink],
                ).createShader(bounds),
                child: const Text(
                  'YOUR GAME',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2,
                    height: 1.1,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Play Without Limits',
                style: TextStyle(
                  color: kTextSecondary,
                  fontSize: 10,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─── Home tab ───────────────────────────────────────────────────────────────
class _HomeTab extends StatefulWidget {
  final VoidCallback? onOpenDeposit;
  final bool isActive;

  const _HomeTab({this.onOpenDeposit, this.isActive = true});

  @override
  State<_HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<_HomeTab> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<IngredientProvider>().loadExpired(days: 3);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const RepaintBoundary(child: PremiumBackground()),
          Consumer2<AuthProvider, SessionProvider>(
            builder: (context, auth, session, _) {
              final console = context.watch<ConsoleProvider>();
              final dashSummary =
                  context.watch<DashboardSummaryProvider>().summary;
              final paymentProv = context.watch<PaymentProvider>();
              final activityProv = context.watch<ActivityProvider>();
              final chartProv = context.watch<RevenueChartProvider>();
              final ingredientProv = context.watch<IngredientProvider>();
              final licenseStatus = context.watch<LicenseProvider>().status;
              if (licenseStatus != null && licenseStatus.isBlocked) {
                return const LicenseScreen(autoStartOnline: true);
              }
              final fmt = NumberFormat('#,###', 'id');
              final chartRental = chartProv.rentalValues;
              final chartMember = chartProv.membershipValues;
              final chartFood = chartProv.foodValues;
              final chartLabels =
                  chartProv.chartData.map((e) => e.date).toList();
              final chartSessions =
                  chartProv.chartData.map((e) => e.sessions).toList();
              final activities = activityProv.activities
                  .map((a) => activityItemToEvent(a))
                  .toList();
              final w = MediaQuery.of(context).size.width;
              final isWide = w >= 1200;
              final isMedium = w >= 800;

              return RefreshIndicator(
                color: kPrimaryBlue,
                backgroundColor: kSurface,
                onRefresh: () async {
                  await Future.wait([
                    session.loadActive(),
                    console.loadOverview(),
                    context.read<DashboardSummaryProvider>().loadSummary(),
                    context.read<FoodOrderProvider>().loadOrders(),
                    context.read<RevenueChartProvider>().loadChart(),
                    context.read<PaymentProvider>().refreshPending(),
                  ]);
                },
                child: CustomScrollView(
                  key: const PageStorageKey('dashboard-scroll'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    // ── AppBar actions ──
                    SliverAppBar(
                      pinned:
                          true, // pinned — hindari animasi float yang berat saat resize
                      backgroundColor: Colors.transparent,
                      elevation: 0,
                      actions: [
                        IconButton(
                          icon: const Icon(Icons.refresh_rounded,
                              color: kTextSecondary),
                          onPressed: () {
                            session.loadActive();
                            console.loadOverview();
                            context
                                .read<DashboardSummaryProvider>()
                                .loadSummary();
                            context.read<RevenueChartProvider>().loadChart();
                            context.read<ActivityProvider>().refresh();
                            context.read<PaymentProvider>().refreshPending();
                          },
                        ),
                        _LogoutButton(
                          onOpenDeposit: widget.onOpenDeposit,
                        ),
                        const SizedBox(width: 4),
                      ],
                    ),
                    // ── Hero header ──
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: _DashboardHeader(
                            user: auth.user?.fullName ?? 'Admin'),
                      ),
                    ),
                    // ── Pending banner ──
                    if (paymentProv.hasPendingPayments)
                      SliverToBoxAdapter(
                        child: _PendingPaymentsBanner(
                          bills: paymentProv.pendingSessionBills,
                        ),
                      ),
                    // ── Banner sesi terputus (listrik/offline/simpan waktu) ──
                    if (dashSummary != null &&
                        dashSummary.activeInterruptedSessions.isNotEmpty)
                      SliverToBoxAdapter(
                        child: _InterruptedSessionsBanner(
                          sessions: dashSummary.activeInterruptedSessions,
                          // Pemulihan waktu tersimpan boleh dilakukan admin
                          // maupun kasir yang punya izin tulis menu Rental.
                          canRecover:
                              app_perms.canWriteMenu(auth.user, 'rental'),
                          onNewRental: () {
                            context
                                .findAncestorStateOfType<
                                    _DashboardScreenState>()
                                ?.setPageByKey('rental');
                          },
                          onChanged: () {
                            context
                                .read<DashboardSummaryProvider>()
                                .loadSummary();
                            session.loadActive();
                            console.loadOverview();
                          },
                        ),
                      ),
                    // ── Kadaluarsa banner ──
                    if (ingredientProv.expiredTotalCount > 0)
                      SliverToBoxAdapter(
                        child: _ExpiredStockBanner(
                          ingredients: ingredientProv.expiredIngredients,
                        ),
                      ),
                    // ── Stats grid ──
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      sliver: SliverToBoxAdapter(
                        child: RepaintBoundary(
                          child: _PremiumStatsGrid(
                            session: session,
                            console: console,
                            summary: dashSummary,
                            fmt: fmt,
                          ),
                        ),
                      ),
                    ),
                    // ── Main content: 3 columns ──
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      sliver: SliverToBoxAdapter(
                        child: isWide
                            ? _buildWideLayout(
                                session,
                                fmt,
                                activities,
                                chartRental,
                                chartMember,
                                chartFood,
                                chartLabels,
                                chartSessions)
                            : isMedium
                                ? _buildMediumLayout(
                                    session,
                                    fmt,
                                    activities,
                                    chartRental,
                                    chartMember,
                                    chartFood,
                                    chartLabels,
                                    chartSessions)
                                : _buildNarrowLayout(
                                    session,
                                    fmt,
                                    activities,
                                    chartRental,
                                    chartMember,
                                    chartFood,
                                    chartLabels,
                                    chartSessions),
                      ),
                    ),
                    // ── Pesanan hari ini + menu cepat (responsif) ──
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
                      sliver: SliverToBoxAdapter(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final sideBySide = constraints.maxWidth >= 1000;
                            final orders = _OrdersOverview(
                              fmt: fmt,
                              onOpen: () {
                                context
                                    .findAncestorStateOfType<
                                        _DashboardScreenState>()
                                    ?.setPageByKey('food_order');
                              },
                              onCreate: () => _openCreateOrderDialog(context),
                            );
                            final quick = _QuickActions(fmt: fmt);
                            if (!sideBySide) {
                              return Column(children: [
                                orders,
                                const SizedBox(height: 14),
                                quick,
                              ]);
                            }
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 3, child: orders),
                                const SizedBox(width: 14),
                                Expanded(flex: 2, child: quick),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  // ── Wide: 3 columns ───────────────────────────────────────────────────
  Widget _buildWideLayout(
      SessionProvider session,
      NumberFormat fmt,
      List<ActivityEvent> activities,
      List<double> chartRental,
      List<double> chartMember,
      List<double> chartFood,
      List<String> chartLabels,
      List<int> chartSessions) {
    // Isi tinggi mengikuti layar agar tidak menyisakan ruang kosong di monitor
    // besar, tetapi tetap nyaman di layar pendek.
    final height =
        (MediaQuery.sizeOf(context).height * 0.46).clamp(380.0, 620.0);
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // LEFT: Active sessions
          Expanded(
              flex: 35,
              child: _SessionListPanel(
                  session: session, isActive: widget.isActive)),
          const SizedBox(width: 14),
          // CENTER: Revenue chart
          Expanded(
            flex: 35,
            child: PremiumRevenueChart(
              rental: chartRental.isNotEmpty ? chartRental : const [0],
              membership: chartMember,
              food: chartFood,
              labels: chartLabels,
              sessions: chartSessions,
            ),
          ),
          const SizedBox(width: 14),
          // RIGHT: Activity timeline
          Expanded(
            flex: 30,
            child: ActivityTimeline(events: activities),
          ),
        ],
      ),
    );
  }

  // ── Medium: 2 columns ─────────────────────────────────────────────────
  Widget _buildMediumLayout(
      SessionProvider session,
      NumberFormat fmt,
      List<ActivityEvent> activities,
      List<double> chartRental,
      List<double> chartMember,
      List<double> chartFood,
      List<String> chartLabels,
      List<int> chartSessions) {
    final height =
        (MediaQuery.sizeOf(context).height * 0.42).clamp(340.0, 560.0);
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
              child: _SessionListPanel(
                  session: session, isActive: widget.isActive)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(children: [
              SizedBox(
                  height: 190,
                  child: PremiumRevenueChart(
                    rental: chartRental.isNotEmpty ? chartRental : const [0],
                    membership: chartMember,
                    food: chartFood,
                    labels: chartLabels,
                    sessions: chartSessions,
                  )),
              const SizedBox(height: 14),
              Expanded(child: ActivityTimeline(events: activities)),
            ]),
          ),
        ],
      ),
    );
  }

  // ── Narrow: single column ─────────────────────────────────────────────
  Widget _buildNarrowLayout(
      SessionProvider session,
      NumberFormat fmt,
      List<ActivityEvent> activities,
      List<double> chartRental,
      List<double> chartMember,
      List<double> chartFood,
      List<String> chartLabels,
      List<int> chartSessions) {
    return Column(children: [
      SizedBox(
          height: 300,
          child:
              _SessionListPanel(session: session, isActive: widget.isActive)),
      const SizedBox(height: 14),
      SizedBox(
          height: 220,
          child: PremiumRevenueChart(
            rental: chartRental.isNotEmpty ? chartRental : const [0],
            membership: chartMember,
            food: chartFood,
            labels: chartLabels,
            sessions: chartSessions,
          )),
      const SizedBox(height: 14),
      SizedBox(height: 340, child: ActivityTimeline(events: activities)),
    ]);
  }
}

// ═════════════════════════════════════════════════════════════════
// Premium Stats Grid — 7 cards dengan glow & ikon
// ═════════════════════════════════════════════════════════════════
class _PremiumStatsGrid extends StatelessWidget {
  final SessionProvider session;
  final ConsoleProvider console;
  final DashboardSummaryModel? summary;
  final NumberFormat fmt;

  const _PremiumStatsGrid({
    required this.session,
    required this.console,
    required this.summary,
    required this.fmt,
  });

  @override
  Widget build(BuildContext context) {
    final activeCount = session.activeCount;
    final totalConsoles = summary?.totalConsoles ?? console.overview.length;
    final availableConsoles = summary?.availableConsoles ??
        console.overview.where((c) => c.isAvailable).length;
    final revenue =
        (summary?.totalRevenue ?? 0) - (summary?.foodSalesRevenue ?? 0);
    final voucherCount = summary?.voucherUsageCount ?? 0;
    final transactions = summary?.totalTransactions ?? 0;
    final membershipCount = summary?.membershipCount ?? 0;
    final foodRevenue = summary?.foodSalesRevenue ?? 0;
    final foodNetRevenue = summary?.foodSalesNetRevenue ?? 0;
    final foodOrders = summary?.foodOrderCount ?? 0;
    final pendingFood = summary?.pendingFoodOrders ?? 0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final gap = w >= 1200 ? 10.0 : 8.0;
        final cardHeight = w >= 1200
            ? 112.0
            : w >= 500
                ? 110.0
                : 108.0;

        // Lebar card: desktop lebar → 8 kartu 1 baris; makin kecil → wrap
        // ke 4/3/2 kartu per baris. Wrap widget otomatis mengalirkan ke
        // baris berikutnya.
        final cardWidth = w >= 1600
            ? (w - 16 - (7 * gap)) / 8 // 8 kartu dalam 1 baris
            : w >= 1200
                ? (w - 16 - (7 * gap)) / 8 // 8 kartu, lebih rapat
                : w >= 800
                    ? (w - 16 - (3 * gap)) / 4 // 4 per baris → 2 baris
                    : w >= 500
                        ? (w - 16 - (2 * gap)) / 3 // 3 per baris
                        : (w - 16 - (1 * gap)) / 2; // 2 per baris (mobile)

        final cards = <Widget>[
          DashboardStatCard(
              title: 'SESI AKTIF',
              value: '$activeCount',
              subtitle: 'Realtime',
              icon: Icons.play_circle_rounded,
              illustrationIcon: Icons.show_chart_rounded,
              gradient: const [Color(0xFF00B8FF), Color(0xFF2962FF)],
              borderColor: const Color(0xFF00B8FF)),
          DashboardStatCard(
              title: 'PENDAPATAN',
              value: 'Rp ${fmt.format(revenue.toInt())}',
              subtitle: 'Hari ini • tanpa makanan',
              icon: Icons.payments_rounded,
              illustrationIcon: Icons.trending_up_rounded,
              gradient: const [Color(0xFF00E676), Color(0xFF00C853)],
              borderColor: const Color(0xFF00E676),
              onTap: () => showPaymentMethodBreakdownDialog(context,
                  title: 'Detail Pendapatan Hari Ini',
                  subtitle:
                      'Rincian uang masuk (sewa konsol & rental harian) menurut cara pembayaran — di luar penjualan makanan.',
                  methods: summary?.revenueMethods ?? const [],
                  total: revenue)),
          DashboardStatCard(
              title: 'TOTAL KONSOL',
              value: '$totalConsoles',
              subtitle: 'Semua Unit',
              icon: Icons.sports_esports_rounded,
              illustrationIcon: Icons.gamepad_rounded,
              gradient: const [Color(0xFF2962FF), Color(0xFF1565C0)],
              borderColor: const Color(0xFF00B8FF)),
          DashboardStatCard(
              title: 'TERSEDIA',
              value: '$availableConsoles',
              subtitle: 'Siap Disewa',
              icon: Icons.check_circle_outline_rounded,
              illustrationIcon: Icons.videogame_asset_rounded,
              gradient: const [Color(0xFF7C4DFF), Color(0xFFE040FB)],
              borderColor: const Color(0xFFE040FB)),
          DashboardStatCard(
              title: 'TRANSAKSI',
              value: '$transactions',
              subtitle: 'Total Transaksi',
              icon: Icons.receipt_long_rounded,
              illustrationIcon: Icons.swap_horiz_rounded,
              gradient: const [Color(0xFFFF1744), Color(0xFFFF4081)],
              borderColor: const Color(0xFFFF1744),
              onTap: () => showPaymentMethodBreakdownDialog(context,
                  title: 'Detail Transaksi Hari Ini',
                  subtitle:
                      'Rincian transaksi hari ini menurut metode pembayaran.',
                  methods: summary?.revenueMethods ?? const [],
                  total: revenue)),
          DashboardStatCard(
              title: 'VOUCHER',
              value: '$voucherCount',
              subtitle: 'Voucher Dipakai',
              icon: Icons.confirmation_number_rounded,
              illustrationIcon: Icons.local_activity_rounded,
              gradient: const [Color(0xFFFF9800), Color(0xFFFFC107)],
              borderColor: const Color(0xFFFF9800)),
          DashboardStatCard(
              title: 'MEMBER',
              value: '$membershipCount',
              subtitle: 'Total Member',
              icon: Icons.groups_rounded,
              illustrationIcon: Icons.people_rounded,
              gradient: const [Color(0xFFFF2D95), Color(0xFFE040FB)],
              borderColor: const Color(0xFFFF2D95)),
          DashboardStatCard(
              title: 'MAKANAN',
              value: 'Rp ${fmt.format(foodRevenue.toInt())}',
              subtitle:
                  '$foodOrders Order • Bersih Rp ${fmt.format(foodNetRevenue.toInt())}${pendingFood > 0 ? ' • $pendingFood Pending' : ''}',
              icon: Icons.restaurant_rounded,
              illustrationIcon: Icons.fastfood_rounded,
              gradient: const [Color(0xFFF97316), Color(0xFFF59E0B)],
              borderColor: const Color(0xFFF97316),
              onTap: () => showPaymentMethodBreakdownDialog(context,
                  title: 'Detail Penjualan Makanan',
                  subtitle:
                      'Rincian penjualan makanan hari ini menurut cara pembayaran.',
                  methods: summary?.foodMethods ?? const [],
                  total: foodRevenue)),
        ];

        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: cards
              .map((c) => SizedBox(
                    width: cardWidth,
                    height: cardHeight,
                    child: c,
                  ))
              .toList(),
        );
      },
    );
  }
}

// ═════════════════════════════════════════════════════════════════
// Session List Panel — daftar sesi aktif dengan scroll
// ═════════════════════════════════════════════════════════════════
class _SessionListPanel extends StatefulWidget {
  final SessionProvider session;
  final bool isActive;

  const _SessionListPanel({required this.session, this.isActive = true});

  @override
  State<_SessionListPanel> createState() => _SessionListPanelState();
}

class _SessionListPanelState extends State<_SessionListPanel> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant _SessionListPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
  }

  /// Timer 1 detik hanya memperbarui tampilan jam sesi (elapsed/sisa waktu).
  /// Tidak ada request jaringan; data sesi tetap diperbarui lewat event.
  void _syncTicker() {
    final shouldRun =
        widget.isActive && widget.session.activeSessions.isNotEmpty;
    if (!shouldRun) {
      _ticker?.cancel();
      _ticker = null;
      return;
    }
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF13131F),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withAlpha(10), width: 0.6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  gradient: kGradientBlue,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: [
                    BoxShadow(color: kPrimaryBlue.withAlpha(50), blurRadius: 8)
                  ],
                ),
                child: const Icon(Icons.play_circle_rounded,
                    color: Colors.white, size: 18),
              ),
              const SizedBox(width: 12),
              const Expanded(
                  child: Text('SESI AKTIF',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w700))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                    color: kSuccessColor.withAlpha(20),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: kSuccessColor.withAlpha(40))),
                child: Text('${session.activeSessions.length}',
                    style: const TextStyle(
                        color: kSuccessColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (session.isLoading)
            const Center(child: CircularProgressIndicator(color: kPrimaryBlue))
          else if (session.activeSessions.isEmpty)
            const Expanded(child: Center(child: _PremiumEmptyState()))
          else
            Expanded(
              child: ListView.builder(
                key: const PageStorageKey('dashboard-session-list'),
                itemCount: session.activeSessions.length,
                itemBuilder: (ctx, i) =>
                    _DashSessionCard(session: session.activeSessions[i]),
              ),
            ),
        ],
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════
// Premium Empty State — saat tidak ada sesi aktif
// ═════════════════════════════════════════════════════════════════
class _PremiumEmptyState extends StatelessWidget {
  const _PremiumEmptyState();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Glowing ring + controller icon
            Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                        color: kPrimaryBlue.withAlpha(20), width: 1.5),
                    boxShadow: [
                      BoxShadow(
                          color: kPrimaryBlue.withAlpha(10),
                          blurRadius: 30,
                          spreadRadius: 10),
                    ],
                  ),
                ),
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [
                        kPrimaryBlue.withAlpha(30),
                        kAccentPurple.withAlpha(20)
                      ],
                    ),
                    border:
                        Border.all(color: kPrimaryBlue.withAlpha(40), width: 1),
                  ),
                  child: const Icon(Icons.sports_esports_outlined,
                      color: kPrimaryBlue, size: 28),
                ),
              ],
            ),
            const SizedBox(height: 20),
            ShaderMask(
              shaderCallback: (bounds) => const LinearGradient(
                colors: [kPrimaryBlue, kAccentPurple],
              ).createShader(bounds),
              child: const Text(
                'READY TO PLAY',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 3,
                ),
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Buka tab Rental untuk memulai sesi baru',
              style: TextStyle(color: kTextSecondary, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

/// Membuka form "Buat Pesanan" dari mana pun di dashboard.
Future<void> _openCreateOrderDialog(BuildContext context) async {
  final created = await showDialog<bool>(
    context: context,
    builder: (_) => const FoodOrderFormDialog(),
  );
  if (created == true && context.mounted) {
    await context.read<FoodOrderProvider>().loadOrders();
  }
}

// ═════════════════════════════════════════════════════════════════
// Pesanan hari ini — mengisi ruang dashboard dan aksi cepat
// ═════════════════════════════════════════════════════════════════
class _OrdersOverview extends StatelessWidget {
  final NumberFormat fmt;
  final VoidCallback onOpen;
  final VoidCallback onCreate;

  const _OrdersOverview({
    required this.fmt,
    required this.onOpen,
    required this.onCreate,
  });

  Color _statusColor(String s) {
    switch (s) {
      case 'pending':
        return kWarningColor;
      case 'preparing':
        return kPrimaryBlue;
      case 'served':
        return kSuccessColor;
      default:
        return kTextSecondary;
    }
  }

  String _statusLabel(String s) {
    switch (s) {
      case 'pending':
        return 'Menunggu';
      case 'preparing':
        return 'Disiapkan';
      case 'served':
        return 'Selesai';
      case 'cancelled':
        return 'Batal';
      default:
        return s;
    }
  }

  @override
  Widget build(BuildContext context) {
    final prov = context.watch<FoodOrderProvider>();
    final canWrite = app_perms.canWriteMenu(
      context.watch<AuthProvider>().user,
      'food_order',
    );
    final today = prov.todayOrders;
    int count(String s) => today.where((o) => o.status == s).length;
    final pending = count('pending');
    final preparing = count('preparing');
    final served = count('served');
    final revenue = today
        .where((o) => o.status == 'served')
        .fold<double>(0, (a, o) => a + o.totalAmount);

    final active = prov.orders
        .where((o) => o.status == 'pending' || o.status == 'preparing')
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final timeFmt = DateFormat('HH:mm');

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF13131F),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withAlpha(8), width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('PESANAN HARI INI',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700)),
              ),
              TextButton(
                onPressed: onOpen,
                child: const Text('Lihat Semua',
                    style: TextStyle(color: kPrimaryBlue, fontSize: 12)),
              ),
              const SizedBox(width: 4),
              ElevatedButton.icon(
                onPressed: onCreate,
                icon: const Icon(Icons.add_shopping_cart_rounded, size: 15),
                label:
                    const Text('Buat Pesanan', style: TextStyle(fontSize: 12)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: kPrimaryBlue,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(builder: (context, c) {
            final tileW = c.maxWidth >= 520
                ? (c.maxWidth - 3 * 10) / 4
                : (c.maxWidth - 10) / 2;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _orderTile('Menunggu', pending, kWarningColor,
                    Icons.hourglass_top_rounded, tileW),
                _orderTile('Disiapkan', preparing, kPrimaryBlue,
                    Icons.soup_kitchen_rounded, tileW),
                _orderTile('Selesai', served, kSuccessColor,
                    Icons.check_circle_rounded, tileW),
                _orderTile('Pendapatan', null, kAccentPurple,
                    Icons.payments_rounded, tileW,
                    text: 'Rp ${fmt.format(revenue.toInt())}'),
              ],
            );
          }),
          const SizedBox(height: 16),
          const Divider(color: kBorderColor, height: 1),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(Icons.receipt_long_rounded,
                  size: 14, color: kTextSecondary),
              const SizedBox(width: 6),
              const Text('Pesanan aktif',
                  style: TextStyle(color: kTextSecondary, fontSize: 12)),
              const Spacer(),
              if (prov.isLoading)
                const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 1.5)),
            ],
          ),
          const SizedBox(height: 8),
          if (active.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 18),
              decoration: BoxDecoration(
                color: kCardColor.withAlpha(90),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: kBorderColor),
              ),
              child: Column(
                children: [
                  const Icon(Icons.room_service_outlined,
                      color: kTextSecondary, size: 26),
                  const SizedBox(height: 6),
                  const Text('Belum ada pesanan aktif',
                      style: TextStyle(color: kTextSecondary, fontSize: 12)),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: onCreate,
                    icon: const Icon(Icons.add_rounded, size: 14),
                    label: const Text('Buat pesanan sekarang',
                        style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            )
          else
            SizedBox(
              // Tinggi mengikuti jumlah item, dibatasi agar tidak mendorong
              // isi lain; sisanya bisa di-scroll.
              height: (active.length * 78.0).clamp(80.0, 320.0),
              child: Scrollbar(
                thumbVisibility: true,
                child: ListView.builder(
                  padding: EdgeInsets.zero,
                  itemCount: active.length,
                  itemBuilder: (_, i) =>
                      _orderRow(context, active[i], timeFmt, canWrite),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _orderTile(
      String label, int? value, Color color, IconData icon, double width,
      {String? text}) {
    return SizedBox(
      width: width,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: color.withAlpha(15),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withAlpha(60)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style:
                          const TextStyle(color: kTextSecondary, fontSize: 10)),
                  Text(text ?? '$value',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: color,
                          fontSize: 14,
                          fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _nextStatus(String status) {
    switch (status) {
      case 'pending':
        return 'preparing';
      case 'preparing':
        return 'served';
      default:
        return '';
    }
  }

  String _nextStatusLabel(String status) {
    switch (status) {
      case 'pending':
        return 'Siapkan';
      case 'preparing':
        return 'Selesaikan';
      default:
        return '';
    }
  }

  Future<void> _advance(BuildContext context, FoodOrderModel order) async {
    final next = _nextStatus(order.status);
    if (next.isEmpty) return;
    final prov = context.read<FoodOrderProvider>();
    final ok = await prov.updateStatus(order.id, next);
    if (!context.mounted) return;
    if (ok) {
      _refreshStock(context);
    } else {
      showErrorDialog(prov.error ?? 'Gagal mengubah status pesanan');
    }
  }

  Future<void> _cancel(BuildContext context, FoodOrderModel order) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: kSurface,
        title: const Text('Batalkan Pesanan',
            style: TextStyle(color: kTextPrimary)),
        content: Text(
          'Batalkan pesanan ${order.orderNumber}?',
          style: const TextStyle(color: kTextSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Tidak'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: kErrorColor),
            child: const Text('Batalkan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final prov = context.read<FoodOrderProvider>();
    final ok = await prov.cancelOrder(order.id);
    if (!context.mounted) return;
    if (ok) {
      _refreshStock(context);
    } else {
      showErrorDialog(prov.error ?? 'Gagal membatalkan pesanan');
    }
  }

  /// Pembatalan mengembalikan stok bahan; refresh supaya dashboard konsisten.
  void _refreshStock(BuildContext context) {
    unawaited(context.read<IngredientProvider>().loadIngredients());
    unawaited(context.read<MenuProvider>().loadMenus());
  }

  Widget _orderRow(BuildContext context, FoodOrderModel o, DateFormat timeFmt,
      bool canWrite) {
    final color = _statusColor(o.status);
    final items = o.items.fold<int>(0, (a, i) => a + i.quantity);
    final nextLabel = _nextStatusLabel(o.status);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
        decoration: BoxDecoration(
          color: kCardColor.withAlpha(80),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: kBorderColor),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: color.withAlpha(25),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(_statusLabel(o.status),
                      style: TextStyle(
                          color: color,
                          fontSize: 9,
                          fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${o.orderNumber} • $items item',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: kTextPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500),
                  ),
                ),
                const SizedBox(width: 8),
                Text(timeFmt.format(o.createdAt.toLocal()),
                    style:
                        const TextStyle(color: kTextSecondary, fontSize: 11)),
                const SizedBox(width: 10),
                Text('Rp ${fmt.format(o.totalAmount.toInt())}',
                    style: const TextStyle(
                        color: kTextPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
              ],
            ),
            if (canWrite) ...[
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => _cancel(context, o),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kErrorColor,
                      side: BorderSide(color: kErrorColor.withAlpha(120)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 3),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child:
                        const Text('Batalkan', style: TextStyle(fontSize: 10)),
                  ),
                  if (nextLabel.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    ElevatedButton(
                      onPressed: () => _advance(context, o),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: color,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 3),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child:
                          Text(nextLabel, style: const TextStyle(fontSize: 10)),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════
// Menu Cepat — responsive wrap, premium glow buttons
// ═════════════════════════════════════════════════════════════════
class _QuickActions extends StatelessWidget {
  final NumberFormat fmt;
  const _QuickActions({required this.fmt});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;

    bool canAccess(_QuickBtn b) => b.requiresWrite
        ? app_perms.canWriteMenu(user, b.permKey)
        : app_perms.canAccessNav(user, b.permKey);

    final allBtns = <_QuickBtn>[
      _QuickBtn(
        permKey: 'rental',
        icon: Icons.add_rounded,
        label: 'Tambah\nRental',
        requiresWrite: true,
        gradient: const LinearGradient(
            colors: [Color(0xFF1E88FF), Color(0xFF0D47A1)]),
        onTap: () => _navigate(context, 'rental'),
      ),
      _QuickBtn(
        permKey: 'food_order',
        icon: Icons.restaurant_menu_rounded,
        label: 'Pesanan',
        gradient: const LinearGradient(
            colors: [Color(0xFFF97316), Color(0xFFC2410C)]),
        onTap: () => _navigate(context, 'food_order'),
      ),
      _QuickBtn(
        permKey: 'food_order',
        icon: Icons.add_shopping_cart_rounded,
        label: 'Buat\nPesanan',
        requiresWrite: true,
        gradient: const LinearGradient(
            colors: [Color(0xFFEF4444), Color(0xFF991B1B)]),
        onTap: () => _openCreateOrderDialog(context),
      ),
      _QuickBtn(
        permKey: 'rental_harian',
        icon: Icons.receipt_long_rounded,
        label: 'Transaksi\nBaru',
        requiresWrite: true,
        gradient: const LinearGradient(
            colors: [Color(0xFF10B981), Color(0xFF047857)]),
        onTap: () => _navigate(context, 'rental_harian'),
      ),
      _QuickBtn(
        permKey: 'booking',
        icon: Icons.event_available_rounded,
        label: 'Booking',
        requiresWrite: true,
        gradient: const LinearGradient(
            colors: [Color(0xFF06B6D4), Color(0xFF0E7490)]),
        onTap: () => _navigate(context, 'booking'),
      ),
      _QuickBtn(
        permKey: 'member',
        icon: Icons.person_add_rounded,
        label: 'Tambah\nMember',
        requiresWrite: true,
        gradient: const LinearGradient(
            colors: [Color(0xFF7C3AED), Color(0xFF4C1D95)]),
        onTap: () => _navigate(context, 'member'),
      ),
      _QuickBtn(
        permKey: 'voucher',
        icon: Icons.confirmation_number_rounded,
        label: 'Buat\nVoucher',
        requiresWrite: true,
        gradient: const LinearGradient(
            colors: [Color(0xFFEC4899), Color(0xFF9D174D)]),
        onTap: () => _navigate(context, 'voucher'),
      ),
      _QuickBtn(
        permKey: 'report',
        icon: Icons.assessment_rounded,
        label: 'Laporan\nHarian',
        gradient: const LinearGradient(
            colors: [Color(0xFFF59E0B), Color(0xFFB45309)]),
        onTap: () => _navigate(context, 'report'),
      ),
    ];

    final btns = allBtns.where(canAccess).toList();

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF13131F),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withAlpha(8), width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('MENU CEPAT',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          if (btns.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Tidak ada menu cepat tersedia',
                  style: TextStyle(color: kTextSecondary, fontSize: 12)),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth;
                const gap = 10.0;
                // 4 kolom di layar lebar, 3 di sedang, 2 di kecil.
                final columns = w >= 520 ? 4 : (w >= 380 ? 3 : 2);
                final btnWidth = (w - ((columns - 1) * gap)) / columns;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: btns
                      .map((b) => SizedBox(
                          width: btnWidth,
                          child: _QuickBtn(
                            permKey: b.permKey,
                            icon: b.icon,
                            label: b.label,
                            gradient: b.gradient,
                            onTap: b.onTap,
                            compact: btnWidth < 175,
                          )))
                      .toList(),
                );
              },
            ),
        ],
      ),
    );
  }

  void _navigate(BuildContext context, String key) {
    final dash = context.findAncestorStateOfType<_DashboardScreenState>();
    dash?.setPageByKey(key);
  }
}

// ── Wide launcher-style button (icon left + text right) ───────────────
class _QuickBtn extends StatelessWidget {
  final String permKey;
  final IconData icon;
  final String label;
  final LinearGradient gradient;
  final VoidCallback onTap;
  final bool compact;
  final bool requiresWrite;

  const _QuickBtn({
    required this.permKey,
    required this.icon,
    required this.label,
    required this.gradient,
    required this.onTap,
    this.compact = false,
    this.requiresWrite = false,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: EdgeInsets.symmetric(
              horizontal: compact ? 8 : 18, vertical: compact ? 12 : 16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                gradient.colors.first.withAlpha(35),
                gradient.colors.last.withAlpha(15),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: gradient.colors.first.withAlpha(70),
              width: 0.7,
            ),
            boxShadow: [
              BoxShadow(
                color: gradient.colors.first.withAlpha(20),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: compact
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        gradient: gradient,
                        borderRadius: BorderRadius.circular(11),
                        boxShadow: [
                          BoxShadow(
                            color: gradient.colors.first.withAlpha(60),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Icon(icon, color: Colors.white, size: 20),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                      ),
                    ),
                  ],
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        gradient: gradient,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(
                            color: gradient.colors.first.withAlpha(60),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Icon(icon, color: Colors.white, size: 22),
                    ),
                    const SizedBox(width: 14),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          height: 1.25,
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

// ── Existing Logout Button ────────────────────────────────────────────────
class _SidebarVersion extends StatelessWidget {
  const _SidebarVersion();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String>(
      future: AppInfoService.versionLabel(),
      builder: (context, snapshot) {
        final label = snapshot.data ?? '';
        if (label.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Column(
            children: [
              Text(
                'Versi $label',
                textAlign: TextAlign.center,
                style: const TextStyle(color: kTextSecondary, fontSize: 9),
              ),
              if (!PlatformConfig.isWeb)
                TextButton.icon(
                  onPressed: () => PlatformConfig.isDesktop
                      ? DesktopUpdateService.checkAndPrompt(context)
                      : AppUpdateService.checkAndPrompt(context, force: true),
                  icon: const Icon(Icons.system_update_alt_rounded, size: 12),
                  label:
                      const Text('Cek Update', style: TextStyle(fontSize: 9)),
                  style: TextButton.styleFrom(
                    foregroundColor: kPrimaryBlue,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _LogoutButton extends StatelessWidget {
  final VoidCallback? onOpenDeposit;
  const _LogoutButton({this.onOpenDeposit});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert_rounded, color: kTextSecondary),
      color: kCardColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      onSelected: (val) async {
        if (val == 'logout') {
          final confirm = await showDialog<bool>(
            context: context,
            builder: (_) => AlertDialog(
              title: const Text('Konfirmasi Logout'),
              content: const Text('Yakin ingin keluar dari aplikasi?'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Batal')),
                ElevatedButton(
                    onPressed: () => Navigator.pop(context, true),
                    style:
                        ElevatedButton.styleFrom(backgroundColor: kErrorColor),
                    child: const Text('Logout')),
              ],
            ),
          );
          if (confirm == true && context.mounted) {
            // Hentikan event stream selama logout agar tidak ada request 401.
            AdminEventService.instance.disconnect();
            void resumeEvents() {
              if (!context.mounted) return;
              AdminEventService.instance.connect();
            }

            while (context.mounted) {
              try {
                await context.read<AuthProvider>().logout();
                return;
              } on ApiException catch (e) {
                if (!context.mounted) return;
                // Logout ditolak: layar tetap aktif, event stream harus
                // tersambung lagi.
                resumeEvents();
                if (e.code == 'DEPOSIT_REQUIRED') {
                  final rental = (e.data['rental'] as num?)?.toDouble() ?? 0;
                  final food = (e.data['food'] as num?)?.toDouble() ?? 0;
                  await showWarningDialog(
                    '${e.message}\n\nRental: ${NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0).format(rental)}'
                    '\nMakanan/Minuman: ${NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0).format(food)}',
                    title: 'Setoran Diperlukan',
                  );
                  if (context.mounted) onOpenDeposit?.call();
                  return;
                }
                if (e.code == 'RECEIVABLE_HANDOVER_REQUIRED') {
                  final suggested = (e.data['suggestedTo'] is Map)
                      ? (e.data['suggestedTo'] as Map)['id']?.toString()
                      : null;
                  final done = await showReceivableHandoverDialog(
                    context,
                    suggestedTargetId: suggested,
                  );
                  if (!done || !context.mounted) return;
                  // Ulangi logout setelah piutang diserahterimakan.
                  context.read<PaymentProvider>().stopPendingPolling();
                  context.read<ActivityProvider>().stopPolling();
                  continue;
                }
                showErrorDialog(e.message);
                return;
              } catch (e) {
                if (!context.mounted) return;
                resumeEvents();
                showErrorDialog('Gagal logout: $e');
                return;
              }
            }
          }
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: 'logout',
          child: Row(
            children: [
              Icon(Icons.logout_rounded, color: kErrorColor, size: 18),
              SizedBox(width: 8),
              Text('Logout', style: TextStyle(color: kErrorColor)),
            ],
          ),
        ),
      ],
    );
  }
}

class _LiveClock extends StatefulWidget {
  const _LiveClock();

  @override
  State<_LiveClock> createState() => _LiveClockState();
}

class _LiveClockState extends State<_LiveClock> {
  late DateTime _now = DateTime.now();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      DateFormat('HH:mm:ss').format(_now),
      style: TextStyle(
        color: kPrimaryBlue.withAlpha(240),
        fontSize: 13,
        fontWeight: FontWeight.w800,
        fontFamily: 'monospace',
      ),
    );
  }
}

class _DashboardHeader extends StatelessWidget {
  final String user;
  const _DashboardHeader({required this.user});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final greeting = now.hour < 12
        ? 'Selamat Pagi'
        : now.hour < 15
            ? 'Selamat Siang'
            : now.hour < 18
                ? 'Selamat Sore'
                : 'Selamat Malam';
    // Banner gambar diganti dengan latar partikel animasi (_HeaderParticleField)
    // — lebih ringan, konsisten dengan gaya neon/glow di seluruh app, dan
    // tidak ada masalah crop/pillarbox sama sekali karena tidak pakai gambar.
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      decoration: BoxDecoration(
        color: const Color(0xFF13131F),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withAlpha(12), width: 0.6),
        boxShadow: [
          BoxShadow(
              color: kPrimaryBlue.withAlpha(25),
              blurRadius: 30,
              offset: const Offset(0, 8))
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Stack(
          children: [
            // ── Latar partikel animasi (RepaintBoundary agar tidak memicu
            //    layout/paint ulang di widget lain saat window di-resize) ──
            const Positioned.fill(
              child: RepaintBoundary(child: _HeaderParticleField()),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // LEFT
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(greeting,
                            style: TextStyle(
                                color: kPrimaryBlue.withAlpha(230),
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 2)),
                        const SizedBox(height: 2),
                        const Text('Welcome Back,',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                height: 1.2)),
                        Text(user,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                height: 1.1)),
                        const SizedBox(height: 4),
                        const Text('Ready to Play Today?',
                            style: TextStyle(
                                color: Color(0xFF8892B0), fontSize: 11)),
                        const SizedBox(height: 6),
                        Container(
                          width: 80,
                          height: 3,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                                colors: [kPrimaryBlue, kAccentPurple]),
                            borderRadius: BorderRadius.circular(2),
                            boxShadow: [
                              BoxShadow(
                                  color: kPrimaryBlue.withAlpha(120),
                                  blurRadius: 8,
                                  spreadRadius: 2)
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  // RIGHT
                  Expanded(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                              color: Colors.black.withAlpha(80),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: Colors.white.withAlpha(15))),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                const _LiveClock(),
                                Text(
                                    DateFormat('EEE, d MMM yyyy', 'id')
                                        .format(now),
                                    style: const TextStyle(
                                        color: Color(0xFF8892B0), fontSize: 9)),
                              ]),
                        ),
                        const SizedBox(height: 8),
                        Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Flexible(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(user,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.right,
                                        style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600)),
                                    const Text('Super Admin',
                                        style: TextStyle(
                                            color: Color(0xFF8892B0),
                                            fontSize: 9)),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: const LinearGradient(
                                      colors: [kPrimaryBlue, kAccentPurple]),
                                  border: Border.all(
                                      color: Colors.white.withAlpha(40),
                                      width: 2),
                                  boxShadow: [
                                    BoxShadow(
                                        color: kPrimaryBlue.withAlpha(60),
                                        blurRadius: 10)
                                  ],
                                ),
                                child: const Icon(Icons.person,
                                    color: Colors.white, size: 20),
                              ),
                            ]),
                      ],
                    ),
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

// ═════════════════════════════════════════════════════════════════
// Header animated decor — glow blobs + sparkle dots (ringan)
// ═════════════════════════════════════════════════════════════════
class _HeaderParticleField extends StatefulWidget {
  const _HeaderParticleField();

  @override
  State<_HeaderParticleField> createState() => _HeaderParticleFieldState();
}

class _HeaderParticleFieldState extends State<_HeaderParticleField>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _pulse;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat(reverse: true);
    _pulse = CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (_, __) => CustomPaint(
            size: Size.infinite,
            painter: _HeaderGlowPainter(_pulse.value),
          ),
        ),
      ),
    );
  }
}

/// Paints 3 breathing glow blobs + sparse sparkle dots.
/// Animation value 0..1 controls blob intensity.
class _HeaderGlowPainter extends CustomPainter {
  final double t;
  _HeaderGlowPainter(this.t);

  static final _rng = math.Random(7);
  static final _dots = List.generate(20, (i) {
    final colors = [
      kPrimaryBlue,
      kAccentPurple,
      kNeonPink,
      kSuccessColor,
      const Color(0xFF00E5FF),
      const Color(0xFF448AFF)
    ];
    final isSpark = _rng.nextDouble() < 0.22;
    return (
      x: _rng.nextDouble(),
      y: _rng.nextDouble(),
      r: isSpark
          ? 2.0 + _rng.nextDouble() * 2.0
          : 0.5 + _rng.nextDouble() * 1.2,
      baseAlpha: isSpark ? 0.25 : 0.10,
      color: colors[_rng.nextInt(colors.length)],
      spark: isSpark,
    );
  });

  @override
  void paint(Canvas canvas, Size size) {
    final breathe = 0.55 + 0.45 * math.sin(t * math.pi); // 0.55..1.0

    // ── Glow blobs breathing ──
    final b1 = Paint()
      ..color = kPrimaryBlue.withAlpha((28 * breathe).round())
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 42);
    canvas.drawCircle(Offset(size.width * 0.12, size.height * 0.35), 50, b1);

    final b2 = Paint()
      ..color = kNeonPink.withAlpha((24 * breathe).round())
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 48);
    canvas.drawCircle(Offset(size.width * 0.88, size.height * 0.65), 56, b2);

    final b3 = Paint()
      ..color = kAccentPurple.withAlpha((22 * breathe).round())
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 46);
    canvas.drawCircle(Offset(size.width * 0.55, size.height * 0.1), 52, b3);

    // ── Sparkle dots ──
    for (final d in _dots) {
      final a = (d.baseAlpha * breathe).clamp(0.04, 0.5);
      if (d.spark) {
        // Outer glow
        final glow = Paint()
          ..color = d.color.withAlpha((a * 180).round())
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
        canvas.drawCircle(
            Offset(d.x * size.width, d.y * size.height), d.r + 2, glow);
      }
      final core = Paint()..color = d.color.withAlpha((a * 255).round());
      canvas.drawCircle(Offset(d.x * size.width, d.y * size.height), d.r, core);
    }
  }

  @override
  bool shouldRepaint(covariant _HeaderGlowPainter oldDelegate) =>
      t != oldDelegate.t;
}

// ─── Shared widgets ─────────────────────────────────────────────────────────
// ─── Dashboard session card (compact, stateless) ──────────────────────────
// Card ini stateless; timer 1 detik di _SessionListPanel yang memperbarui
// elapsed/sisa waktu tanpa request jaringan.
class _DashSessionCard extends StatelessWidget {
  final SessionModel session;
  const _DashSessionCard({required this.session});

  @override
  Widget build(BuildContext context) {
    final elapsed = session.elapsed;
    final h = elapsed.inHours.toString().padLeft(2, '0');
    final m = (elapsed.inMinutes % 60).toString().padLeft(2, '0');
    final s = (elapsed.inSeconds % 60).toString().padLeft(2, '0');
    final isPs5 = session.consoleType.contains('5');
    final typeColor = isPs5 ? kAccentPurple : kPrimaryBlue;
    final typeGrad = isPs5 ? kGradientPurple : kGradientBlue;
    final stickEnabled = context.watch<StickPriceProvider>().enabled;

    // ── Sisa waktu sesi ──
    // endScheduledAt null = sesi open-ended (tanpa batas waktu).
    final endAt = session.endScheduledAt;
    final remainingSec = endAt?.difference(DateTime.now()).inSeconds;
    final remainingMin =
        remainingSec == null ? null : (remainingSec / 60).ceil();
    final isOvertime = remainingMin != null && remainingMin <= 0;
    final isPaused = session.isPaused;
    final remainingLabel = isPaused
        ? 'PAUS'
        : endAt == null
            ? 'Tanpa batas'
            : isOvertime
                ? 'Waktu habis'
                : remainingMin! >= 60
                    ? 'Sisa ${remainingMin ~/ 60}j '
                        '${(remainingMin % 60).toString().padLeft(2, '0')}m'
                    : 'Sisa $remainingMin menit';
    final remainingColor = isPaused
        ? kWarningColor
        : endAt == null
            ? kTextSecondary
            : isOvertime
                ? kErrorColor
                : remainingMin! <= 10
                    ? kWarningColor
                    : kSuccessColor;

    // Durasi yang dibooking, ditampilkan di bawah timer elapsed supaya
    // tidak tertukar dengan label "Sisa ..." (mis. "bermain · 2j" +
    // "Sisa 1j 21m" = total 2 jam, sisa 1 jam 21 menit).
    final bookedMinutes = session.bookedDurationMinutes ?? 0;
    final bookedShort = bookedMinutes <= 0
        ? null
        : bookedMinutes >= 60
            ? '${bookedMinutes ~/ 60}j'
                '${bookedMinutes % 60 == 0 ? '' : ' ${bookedMinutes % 60}m'}'
            : '${bookedMinutes}m';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF13131F),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: typeColor.withAlpha(30), width: 0.6),
        boxShadow: [
          BoxShadow(
            color: typeColor.withAlpha(12),
            blurRadius: 14,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 520;
            final infoChildren = <Widget>[
              // Console type badge
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: typeGrad,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: [
                    BoxShadow(color: typeColor.withAlpha(80), blurRadius: 8)
                  ],
                ),
                child: const Center(
                  child: Icon(
                    Icons.sports_esports,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              // Info
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        session.consoleName.isEmpty
                            ? session.consoleType
                            : session.consoleName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: typeColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 13)),
                    const SizedBox(height: 2),
                    Text(
                      session.customerName ?? 'Umum (Tamu)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          const TextStyle(color: kTextSecondary, fontSize: 12),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${(session.console?.includedSticks ?? 2) + session.extraStickCount} stik'
                      '${session.extraStickCount > 0 ? ' • +${session.extraStickCount} tambahan' : ''}',
                      style:
                          const TextStyle(color: kTextSecondary, fontSize: 9),
                    ),
                  ],
                ),
              ),
              // Timer
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                            color: kSuccessColor, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '$h:$m:$s',
                        style: const TextStyle(
                            color: kSuccessColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            fontFamily: 'Poppins'),
                      ),
                    ],
                  ),
                  Text(
                    bookedShort == null ? 'bermain' : 'bermain · $bookedShort',
                    style: const TextStyle(color: kTextSecondary, fontSize: 10),
                  ),
                  const SizedBox(height: 5),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: remainingColor.withAlpha(22),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: remainingColor.withAlpha(60)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          endAt == null
                              ? Icons.all_inclusive_rounded
                              : isOvertime
                                  ? Icons.timer_off_rounded
                                  : Icons.timer_outlined,
                          size: 10,
                          color: remainingColor,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          remainingLabel,
                          style: TextStyle(
                              color: remainingColor,
                              fontSize: 9,
                              fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ];
            final actions = <Widget>[
              const SizedBox(width: 2),
              _DashboardVolumeButtons(consoleId: session.consoleId),
              if (session.isOpenEnded)
                IconButton(
                  tooltip: isPaused ? 'Lanjutkan sesi' : 'Pause sesi',
                  onPressed: () async {
                    final provider = context.read<SessionProvider>();
                    final result = isPaused
                        ? await provider.resume(session.id)
                        : await provider.pause(session.id);
                    if (!context.mounted) return;
                    if (result == null) {
                      showErrorDialog(
                          provider.error ?? 'Gagal mengubah status pause');
                      return;
                    }
                    context.read<ConsoleProvider>().loadOverview();
                    context.read<DashboardSummaryProvider>().loadSummary();
                  },
                  icon: Icon(isPaused
                      ? Icons.play_arrow_rounded
                      : Icons.pause_rounded),
                  iconSize: 18,
                  color: isPaused ? kSuccessColor : kWarningColor,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 30, minHeight: 32),
                ),
              IconButton(
                tooltip: (session.isPackage ||
                        (session.bookedDurationMinutes ?? 0) <= 0)
                    ? 'Ubah durasi tidak tersedia'
                    : 'Ubah durasi/tagihan',
                onPressed: (session.isPackage ||
                        (session.bookedDurationMinutes ?? 0) <= 0)
                    ? null
                    : () => showChangeDurationDialog(
                          context,
                          sessionId: session.id,
                          consoleName: session.consoleName.isEmpty
                              ? session.consoleType
                              : session.consoleName,
                          customerName: session.customerName ?? 'Umum',
                          currentDurationMinutes:
                              session.bookedDurationMinutes ?? 0,
                          elapsedMinutes: session.elapsed.inMinutes,
                          pricePerHour: session.pricePerHour,
                          onChanged: () {
                            context.read<ConsoleProvider>().loadOverview();
                            context
                                .read<DashboardSummaryProvider>()
                                .loadSummary();
                          },
                        ),
                icon: const Icon(Icons.edit_calendar_rounded),
                iconSize: 18,
                color: kAccentPurple,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 32),
              ),
              IconButton(
                tooltip: 'Pindah konsol',
                onPressed: () => showMoveSessionDialog(
                  context,
                  sessionId: session.id,
                  sourceConsoleName: session.consoleName.isEmpty
                      ? session.consoleType
                      : session.consoleName,
                  isPackage: session.isPackage,
                  onChanged: () {
                    context.read<ConsoleProvider>().loadOverview();
                    context.read<SessionProvider>().loadActive();
                    context.read<DashboardSummaryProvider>().loadSummary();
                  },
                ),
                icon: const Icon(Icons.swap_horiz_rounded),
                iconSize: 18,
                color: kPrimaryBlue,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 32),
              ),
              if (stickEnabled)
                IconButton(
                  tooltip: 'Tambah stik',
                  onPressed: () => showAddStickDialog(
                    context,
                    sessionId: session.id,
                    consoleName: session.consoleName.isEmpty
                        ? session.consoleType
                        : session.consoleName,
                    customerName: session.customerName ?? 'Umum',
                    includedSticks: session.console?.includedSticks ?? 2,
                    extraStickCount: session.extraStickCount,
                    onChanged: () {
                      context.read<ConsoleProvider>().loadOverview();
                      context.read<SessionProvider>().loadActive();
                      context.read<DashboardSummaryProvider>().loadSummary();
                    },
                  ),
                  icon: const Icon(Icons.sports_esports_rounded),
                  iconSize: 18,
                  color: kSuccessColor,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 30, minHeight: 32),
                ),
              _NotifyRemainingButton(session: session),
            ];
            if (compact) {
              // Layar HP sempit: aksi dipindah ke baris kedua agar tidak
              // meluber keluar kartu (overflow).
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: infoChildren),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: actions,
                  ),
                ],
              );
            }
            return Row(children: [...infoChildren, ...actions]);
          },
        ),
      ),
    );
  }
}

/// Tombol kecil di kartu sesi aktif untuk mengirim notifikasi "Sisa Waktu"
/// ke TV client yang terhubung dengan konsol sesi tersebut.
class _NotifyRemainingButton extends StatefulWidget {
  final SessionModel session;
  const _NotifyRemainingButton({required this.session});

  @override
  State<_NotifyRemainingButton> createState() => _NotifyRemainingButtonState();
}

class _NotifyRemainingButtonState extends State<_NotifyRemainingButton> {
  bool _sending = false;

  bool get _enabled => widget.session.endScheduledAt != null;

  Future<void> _send() async {
    if (_sending || !_enabled) return;
    setState(() => _sending = true);
    final sessionProvider = context.read<SessionProvider>();
    final result = await sessionProvider.notifyRemaining(widget.session.id);
    if (!mounted) return;
    setState(() => _sending = false);
    if (result == null) {
      showErrorDialog(
          sessionProvider.error ?? 'Gagal mengirim notifikasi sisa waktu');
      return;
    }
    final consoleName = widget.session.consoleName.isEmpty
        ? widget.session.consoleType
        : widget.session.consoleName;
    await showSuccessDialog(
      'Notifikasi sisa waktu dikirim ke TV $consoleName.\n\n${result.message}',
      title: 'Notifikasi Terkirim',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: _enabled
          ? 'Tampilkan notifikasi sisa waktu'
          : 'Sesi tanpa batas waktu',
      child: IconButton(
        onPressed: _enabled && !_sending ? _send : null,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        iconSize: 18,
        color: kPrimaryBlue,
        icon: _sending
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: kPrimaryBlue),
              )
            : const Icon(Icons.notifications_active_rounded),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════
// Kontrol volume TV dari kartu sesi aktif
// ═════════════════════════════════════════════════════════════════
class _DashboardVolumeButtons extends StatelessWidget {
  final String consoleId;

  const _DashboardVolumeButtons({required this.consoleId});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    if (!app_perms.canWriteMenu(user, 'console')) {
      return const SizedBox.shrink();
    }
    return Consumer<ConsoleProvider>(
      builder: (context, cp, _) {
        final busy = cp.volumeTarget == consoleId;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _button(context, cp, busy, 'down', Icons.volume_down_rounded,
                'Turunkan volume TV'),
            const SizedBox(width: 2),
            _button(context, cp, busy, 'mute', Icons.volume_off_rounded,
                'Bisukan / aktifkan suara TV'),
            const SizedBox(width: 2),
            _button(context, cp, busy, 'up', Icons.volume_up_rounded,
                'Naikkan volume TV'),
            const SizedBox(width: 5),
            Container(width: 1, height: 18, color: kBorderColor),
            const SizedBox(width: 5),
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

// ═════════════════════════════════════════════════════════════════
// Pending Payments Banner — persistent alert di dashboard
// ═════════════════════════════════════════════════════════════════
class _PendingPaymentsBanner extends StatelessWidget {
  final List<PendingSessionBill> bills;
  const _PendingPaymentsBanner({required this.bills});

  @override
  Widget build(BuildContext context) {
    final fmt = NumberFormat('#,###', 'id');
    final count = bills.length;
    final total = bills.fold<double>(0, (sum, b) => sum + b.amount);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _showPendingList(context),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xCC2B1055), Color(0xCC150722)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(12),
              border:
                  Border.all(color: kAccentPurple.withAlpha(100), width: 0.8),
              boxShadow: [
                BoxShadow(
                  color: kAccentPurple.withAlpha(30),
                  blurRadius: 16,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: kAccentPurple.withAlpha(30),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.payments_rounded,
                    color: kAccentPurple,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Ada $count tagihan pending • Rp ${fmt.format(total.toInt())}',
                        style: const TextStyle(
                          color: kAccentPurple,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Ketuk untuk lihat & konfirmasi',
                        style: TextStyle(
                          color: kAccentPurple.withAlpha(180),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  color: kAccentPurple.withAlpha(160),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showPendingList(BuildContext context) {
    final fmt = NumberFormat('#,###', 'id');
    final auth = context.read<AuthProvider>();
    final count = bills.length;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.payments_rounded, color: kAccentPurple, size: 22),
            const SizedBox(width: 8),
            Text('$count Tagihan Tertunda',
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: SizedBox(
          width: Responsive.dialogWidth(context, max: 420.0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 400),
            child: ListView(
              shrinkWrap: true,
              children: bills
                  .map((b) => _PendingSessionTile(
                        bill: b,
                        fmt: fmt,
                        onConfirm: () => _confirmBill(ctx, b),
                      ))
                  .toList(),
            ),
          ),
        ),
        actions: [
          if (auth.user?.role == 'kasir' || auth.user?.role == 'admin')
            TextButton.icon(
              onPressed: () async {
                final done = await showReceivableHandoverDialog(context);
                if (!done || !context.mounted) return;
                Navigator.pop(ctx);
                context.read<PaymentProvider>().refreshPending();
              },
              icon: const Icon(Icons.swap_horiz_rounded, size: 16),
              label: const Text('Serah Terima'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tutup'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmBill(
      BuildContext dialogCtx, PendingSessionBill bill) async {
    final prov = dialogCtx.read<PaymentProvider>();
    final fmt = NumberFormat('#,###', 'id');
    final total = bill.amount;

    // Langkah 1: tanya metode pembayaran dulu (Tunai/QRIS) + uang diterima
    // bila Tunai. Tanpa ini, pembayaran langsung tercatat tanpa user memilih.
    final cashCtrl =
        TextEditingController(text: total > 0 ? total.round().toString() : '');
    String method = PaymentMethodSelector.cash;

    final proceed = await showDialog<bool>(
      context: dialogCtx,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) {
          final isCash = method == PaymentMethodSelector.cash;
          final cash = double.tryParse(cashCtrl.text.replaceAll(',', '')) ?? 0;
          final enough = cash >= total;
          final change = (cash - total).clamp(0, double.infinity);
          return AlertDialog(
            backgroundColor: kSurface,
            title: const Text('Konfirmasi Pembayaran',
                style: TextStyle(color: kTextPrimary)),
            content: SizedBox(
              width: Responsive.dialogWidth(dialogCtx, max: 380.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: kCardColor,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: kBorderColor),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Total Tagihan',
                            style:
                                TextStyle(color: kTextSecondary, fontSize: 13)),
                        Text('Rp ${fmt.format(total.toInt())}',
                            style: const TextStyle(
                                color: kTextPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Metode Pembayaran:',
                        style: TextStyle(color: kTextSecondary, fontSize: 12)),
                  ),
                  const SizedBox(height: 6),
                  PaymentMethodSelector(
                    value: method,
                    onChanged: (v) => setSt(() => method = v),
                  ),
                  const SizedBox(height: 12),
                  if (isCash) ...[
                    TextField(
                      controller: cashCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Uang Diterima (Rp)',
                        prefixIcon: Icon(Icons.payments_outlined, size: 18),
                      ),
                      onChanged: (_) => setSt(() {}),
                    ),
                    if (cash > 0) ...[
                      const SizedBox(height: 6),
                      Text(
                        enough
                            ? 'Kembalian: Rp ${fmt.format(change.toInt())}'
                            : 'Kurang: Rp ${fmt.format((total - cash).toInt())}',
                        style: TextStyle(
                            color: enough ? kSuccessColor : kErrorColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w600),
                      ),
                    ],
                  ] else
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: kAccentPurple.withAlpha(20),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: kAccentPurple.withAlpha(60)),
                      ),
                      child: const Row(children: [
                        Icon(Icons.qr_code_2_rounded,
                            size: 16, color: kAccentPurple),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Pembayaran via QRIS — tidak perlu uang tunai.',
                            style:
                                TextStyle(color: kAccentPurple, fontSize: 12),
                          ),
                        ),
                      ]),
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
                  if (isCash && !enough) {
                    showErrorDialog(
                        'Uang kurang — minimal Rp ${fmt.format(total.toInt())}');
                    return;
                  }
                  Navigator.pop(ctx, true);
                },
                style: ElevatedButton.styleFrom(backgroundColor: kPrimaryBlue),
                child: const Text('Konfirmasi'),
              ),
            ],
          );
        },
      ),
    );

    if (proceed != true) {
      cashCtrl.dispose();
      return;
    }

    final isCash = method == PaymentMethodSelector.cash;
    final cashValue =
        double.tryParse(cashCtrl.text.replaceAll(',', '')) ?? total;
    cashCtrl.dispose();

    // Langkah 2: lunasi SEMUA pending sesi ini dalam satu transaksi.
    final confirmed = await prov.confirmSessionPending(
      sessionId: bill.sessionId,
      cashReceived: isCash ? cashValue : null,
      paymentMethod: method,
    );

    if (confirmed != null) {
      BuildContext? parentContext;
      if (dialogCtx.mounted) {
        parentContext = Navigator.of(dialogCtx).context;
        Navigator.pop(dialogCtx); // tutup dialog list
      }
      await showSuccessDialog(isCash
          ? 'Pembayaran Tunai berhasil — Kembalian: Rp ${fmt.format(confirmed.changeAmount.toInt())}'
          : 'Pembayaran QRIS berhasil dikonfirmasi');
      if (parentContext != null &&
          parentContext.mounted &&
          bill.sessionId.isNotEmpty) {
        await showSessionReceiptDialog(
          parentContext,
          sessionId: bill.sessionId,
          title: 'Struk Pembayaran',
        );
      }
    } else {
      showErrorDialog(prov.error ?? 'Gagal konfirmasi');
    }
  }
}

class _PendingSessionTile extends StatelessWidget {
  final PendingSessionBill bill;
  final NumberFormat fmt;
  final VoidCallback onConfirm;

  const _PendingSessionTile({
    required this.bill,
    required this.fmt,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final consoleName = bill.consoleName;
    final sessionNote = bill.notes;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kCardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kBorderColor, width: 0.5),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(consoleName,
                    style: const TextStyle(
                        color: kTextPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 13)),
                Text(
                  '${bill.customerName} • ${bill.paymentCount} tagihan',
                  style: const TextStyle(color: kTextSecondary, fontSize: 10),
                ),
                const SizedBox(height: 2),
                Text(
                  'Rp ${fmt.format(bill.amount.toInt())}',
                  style: const TextStyle(
                    color: kAccentPurple,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                if (sessionNote.isNotEmpty)
                  Text(sessionNote,
                      style:
                          const TextStyle(color: kTextSecondary, fontSize: 11)),
              ],
            ),
          ),
          ElevatedButton.icon(
            onPressed: onConfirm,
            icon: const Icon(Icons.payment_rounded, size: 16),
            label: const Text('Bayar', style: TextStyle(fontSize: 12)),
            style: ElevatedButton.styleFrom(
              backgroundColor: kPrimaryBlue,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Banner Bahan Kadaluarsa ─────────────────────────────────────────
class _ExpiredStockBanner extends StatelessWidget {
  final List<ExpiredStockItemModel> ingredients;
  const _ExpiredStockBanner({required this.ingredients});

  @override
  Widget build(BuildContext context) {
    final total = ingredients.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: InkWell(
        onTap: () => _showExpiredList(context),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xCC3D0A0A), Color(0xCC1A0505)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: kErrorColor.withAlpha(120), width: 0.8),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: kErrorColor.withAlpha(30),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.food_bank_outlined,
                    color: kErrorColor, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  'Ada $total bahan kadaluarsa atau hampir kadaluarsa',
                  style: const TextStyle(
                      color: kErrorColor,
                      fontSize: 13,
                      fontWeight: FontWeight.w700),
                ),
              ),
              const Icon(Icons.chevron_right_rounded,
                  color: kErrorColor, size: 20),
            ],
          ),
        ),
      ),
    );
  }

  void _showExpiredList(BuildContext context) {
    final dateFmt = DateFormat('dd MMM yyyy', 'id');
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: kSurface,
        title: const Text('Kadaluarsa / Hampir Kadaluarsa',
            style: TextStyle(color: kTextPrimary)),
        content: SizedBox(
          width: Responsive.dialogWidth(context, max: 460.0),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (ingredients.isNotEmpty) ...[
                  const Text('Bahan',
                      style: TextStyle(
                          color: kTextPrimary, fontWeight: FontWeight.w700)),
                  ...ingredients.map((e) => _expiredTile(e, dateFmt)),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Tutup')),
        ],
      ),
    );
  }

  Widget _expiredTile(ExpiredStockItemModel e, DateFormat dateFmt) {
    final sudah = e.expiredQty > 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Icon(
            sudah ? Icons.error_rounded : Icons.warning_amber_rounded,
            size: 16,
            color: sudah ? kErrorColor : kWarningColor,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${e.name} — kadaluarsa ${dateFmt.format(DateTime.tryParse(e.nearestExpiry) ?? DateTime.now())}',
              style: const TextStyle(color: kTextPrimary, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════
// Banner Sesi Terputus — listrik mati / TV offline
// ═════════════════════════════════════════════════════════════════
bool _isPackageRecoveryWindowWIB() {
  final wib = DateTime.now().toUtc().add(const Duration(hours: 7));
  final weekend =
      wib.weekday == DateTime.saturday || wib.weekday == DateTime.sunday;
  return weekend && wib.hour == 21;
}

class _InterruptedSessionsBanner extends StatefulWidget {
  final List<InterruptedSessionSummary> sessions;
  final VoidCallback onChanged;

  /// Aksi untuk memulai sewa baru (pelanggan baru) tanpa melanjutkan waktu.
  final VoidCallback? onNewRental;

  /// Kasir menerima notifikasi, tetapi pemulihan tetap khusus admin.
  final bool canRecover;

  const _InterruptedSessionsBanner({
    required this.sessions,
    required this.onChanged,
    this.onNewRental,
    this.canRecover = true,
  });

  @override
  State<_InterruptedSessionsBanner> createState() =>
      _InterruptedSessionsBannerState();
}

class _InterruptedSessionsBannerState
    extends State<_InterruptedSessionsBanner> {
  String _reasonLabel(String reason) => switch (reason) {
        'power_outage' => 'listrik mati',
        'ended_saved' => 'sesi diakhiri & disimpan',
        'saved_by_admin' => 'disimpan admin',
        final r => r,
      };

  Future<bool> _recover(
    InterruptedSessionSummary item, {
    ValueChanged<String?>? onLoading,
  }) async {
    if (item.isExpired) {
      showWarningDialog(
        'Waktu simpan sesi ${item.consoleName} sudah kedaluwarsa dan tidak bisa dipulihkan lagi.',
      );
      widget.onChanged();
      return false;
    }
    final reasonLabel = _reasonLabel(item.reason);

    onLoading?.call(item.sessionId);
    try {
      final session = await showRecoverSessionDialog(
        context,
        item: item,
        reasonLabel: reasonLabel,
      );
      if (session == null || !mounted) return false;
      widget.onChanged();
      final targetName = session.console?.name ?? item.consoleName;
      await showSuccessDialog(
        'Sisa waktu sesi ${item.consoleName} dilanjutkan di $targetName: '
        '${session.bookedDurationMinutes} menit (GRATIS).',
        title: 'Waktu Dilanjutkan',
      );
      return true;
    } catch (e) {
      if (mounted) {
        showErrorDialog(e.toString().replaceFirst('Exception: ', ''));
      }
      return false;
    } finally {
      onLoading?.call(null);
    }
  }

  Future<void> _resolveInterrupted(
    InterruptedSessionSummary item,
    String action, {
    ValueChanged<String?>? onLoading,
  }) async {
    final isCancel = action == 'cancel';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kSurface,
        title: Text(isCancel ? 'Batalkan Sesi Tersimpan?' : 'Tandai Selesai?',
            style: const TextStyle(color: kTextPrimary, fontSize: 16)),
        content: Text(
          '${item.consoleName} • ${item.customerName}\n'
          'Sisa waktu ${item.remainingMinutes} menit akan dihapus dari panel.\n\n'
          '${isCancel ? 'Sesi ditandai batal. Pembayaran yang sudah lunas tetap tercatat.' : 'Sesi ditandai selesai dan tidak bisa dilanjutkan lagi.'}',
          style: const TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Tidak')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
                backgroundColor: isCancel ? kErrorColor : kSuccessColor),
            child: Text(isCancel ? 'Batalkan Sesi' : 'Tandai Selesai'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    onLoading?.call(item.sessionId);
    try {
      final provider = context.read<SessionProvider>();
      final message = await provider.resolveInterrupted(item.sessionId, action);
      if (!mounted) return;
      if (message == null) {
        showErrorDialog(provider.error ?? 'Gagal memproses sesi tersimpan');
        return;
      }
      widget.onChanged();
      await showSuccessDialog(message,
          title: isCancel ? 'Sesi Dibatalkan' : 'Sesi Selesai');
    } finally {
      onLoading?.call(null);
    }
  }

  Future<void> _showAll() async {
    final packageWindow = _isPackageRecoveryWindowWIB();
    final items = widget.sessions.where((s) => !s.isExpired).toList();
    if (items.isEmpty) return;
    String? loadingId;
    await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: kSurface,
          title: Text('Daftar Sesi Terputus (${items.length})',
              style: const TextStyle(color: kTextPrimary)),
          content: SizedBox(
            width: Responsive.dialogWidth(ctx, max: 540.0),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: items.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (ctx, i) {
                  final item = items[i];
                  final expiry = item.savedTimeExpiresAt;
                  final canRecover =
                      widget.canRecover && (!item.isPackage || packageWindow);
                  final isLoading = loadingId == item.sessionId;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(item.consoleName,
                        style: const TextStyle(
                            color: kTextPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      '${item.customerName} • sisa ${item.remainingMinutes} menit'
                      '${item.interruptedAt != null ? ' • disimpan ${DateFormat('dd/MM HH:mm').format(item.interruptedAt!.toLocal())}' : ''}'
                      '${item.reason.isNotEmpty ? ' • ${_reasonLabel(item.reason)}' : ''}'
                      '${item.isPackage ? (packageWindow ? ' • Paket' : ' • Paket • hanya Sabtu/Minggu 21:00') : ''}'
                      '${expiry != null ? ' • s/d ${DateFormat('dd/MM HH:mm').format(expiry.toLocal())}' : ''}',
                      style:
                          const TextStyle(color: kTextSecondary, fontSize: 10),
                    ),
                    trailing: !widget.canRecover
                        ? const Text('Tidak berizin',
                            style:
                                TextStyle(color: kTextSecondary, fontSize: 10))
                        : isLoading
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: kWarningColor),
                              )
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (canRecover)
                                    TextButton(
                                      onPressed: loadingId == null
                                          ? () async {
                                              final ok = await _recover(
                                                item,
                                                onLoading: (id) {
                                                  if (!ctx.mounted) return;
                                                  setDialogState(
                                                      () => loadingId = id);
                                                },
                                              );
                                              if (ok && ctx.mounted) {
                                                Navigator.pop(ctx, true);
                                              }
                                            }
                                          : null,
                                      child: const Text('Lanjutkan'),
                                    ),
                                  IconButton(
                                    tooltip: 'Tandai selesai',
                                    onPressed: loadingId == null
                                        ? () async {
                                            await _resolveInterrupted(
                                              item,
                                              'complete',
                                              onLoading: (id) {
                                                if (!ctx.mounted) return;
                                                setDialogState(
                                                    () => loadingId = id);
                                              },
                                            );
                                            if (ctx.mounted) {
                                              Navigator.pop(ctx, true);
                                            }
                                          }
                                        : null,
                                    icon: const Icon(
                                        Icons.check_circle_outline_rounded,
                                        size: 18,
                                        color: kSuccessColor),
                                    constraints: const BoxConstraints(
                                        minWidth: 32, minHeight: 32),
                                    padding: EdgeInsets.zero,
                                  ),
                                  IconButton(
                                    tooltip: 'Batalkan sesi',
                                    onPressed: loadingId == null
                                        ? () async {
                                            await _resolveInterrupted(
                                              item,
                                              'cancel',
                                              onLoading: (id) {
                                                if (!ctx.mounted) return;
                                                setDialogState(
                                                    () => loadingId = id);
                                              },
                                            );
                                            if (ctx.mounted) {
                                              Navigator.pop(ctx, true);
                                            }
                                          }
                                        : null,
                                    icon: const Icon(Icons.cancel_outlined,
                                        size: 18, color: kErrorColor),
                                    constraints: const BoxConstraints(
                                        minWidth: 32, minHeight: 32),
                                    padding: EdgeInsets.zero,
                                  ),
                                ],
                              ),
                  );
                },
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Tutup'),
            ),
            OutlinedButton.icon(
              onPressed: widget.onNewRental == null
                  ? null
                  : () {
                      Navigator.pop(ctx, false);
                      widget.onNewRental?.call();
                    },
              icon: const Icon(Icons.add_circle_outline, size: 16),
              label: const Text('Sewa Baru'),
              style: OutlinedButton.styleFrom(
                foregroundColor: kSuccessColor,
                side: BorderSide(color: kSuccessColor.withAlpha(120)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.sessions.where((s) => !s.isExpired).toList();
    if (items.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF3A2208), Color(0xFF1A1208)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kWarningColor.withAlpha(100)),
        boxShadow: [
          BoxShadow(color: kWarningColor.withAlpha(25), blurRadius: 16),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.hourglass_bottom_rounded,
                  color: kWarningColor, size: 20),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'SESI TERPUTUS / WAKTU DISIMPAN',
                  style: TextStyle(
                    color: kWarningColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            widget.canRecover
                ? 'Sisa waktu dari listrik mati, TV offline, atau simpan waktu '
                    'non-member. Bisa dilanjutkan admin/kasir dengan voucher GRATIS '
                    'sebelum kedaluwarsa.'
                : 'Sisa waktu dari listrik mati, TV offline, atau simpan waktu '
                    'non-member. Minta petugas berizin (admin/kasir) untuk melanjutkan sebelum '
                    'kedaluwarsa.',
            style: const TextStyle(color: kTextSecondary, fontSize: 11),
          ),
          const SizedBox(height: 4),
          const Text(
            'Pelanggan baru? Gunakan Sewa Baru (mulai dari nol) — jangan '
            'Lanjutkan Waktu.',
            style: TextStyle(
                color: kWarningColor,
                fontSize: 11,
                fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${items.length} sesi tersimpan • '
                  '${items.fold<int>(0, (sum, item) => sum + item.remainingMinutes)} menit',
                  style: const TextStyle(
                    color: kTextPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: widget.onNewRental,
                icon: const Icon(Icons.add_circle_outline,
                    size: 15, color: kSuccessColor),
                label: const Text('Sewa Baru', style: TextStyle(fontSize: 11)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: kSuccessColor,
                  side: BorderSide(color: kSuccessColor.withAlpha(120)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  minimumSize: Size.zero,
                ),
              ),
              const SizedBox(width: 6),
              ElevatedButton.icon(
                onPressed: _showAll,
                icon: const Icon(Icons.list_alt_rounded, size: 15),
                label: Text('Lihat Semua (${items.length})',
                    style: const TextStyle(fontSize: 11)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: kWarningColor,
                  foregroundColor: Colors.black,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  minimumSize: Size.zero,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
