import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'config/app_theme.dart';
import 'config/brand_config.dart';
import 'config/platform_config.dart';
import 'services/app_update_service.dart';
import 'services/device_service.dart';
import 'providers/auth_provider.dart';
import 'providers/client_provider.dart';
import 'providers/console_provider.dart';
import 'providers/customer_provider.dart';
import 'providers/session_provider.dart';
import 'providers/payment_provider.dart';
import 'providers/promo_provider.dart';
import 'providers/controller_health_provider.dart';
import 'providers/shift_provider.dart';
import 'providers/dashboard_summary_provider.dart';
import 'providers/deposit_provider.dart';
import 'providers/discount_provider.dart';
import 'providers/notification_provider.dart';
import 'providers/report_provider.dart';
import 'providers/voucher_provider.dart';
import 'providers/menu_provider.dart';
import 'providers/ingredient_provider.dart';
import 'providers/food_order_provider.dart';
import 'providers/capital_provider.dart';
import 'providers/rental_package_provider.dart';
import 'providers/booking_provider.dart';
import 'providers/daily_rental_provider.dart';
import 'providers/membership_settings_provider.dart';
import 'providers/daily_price_settings_provider.dart';
import 'providers/stick_price_provider.dart';
import 'providers/activity_provider.dart';
import 'providers/revenue_chart_provider.dart';
import 'providers/user_provider.dart';
import 'providers/license_provider.dart';
import 'screens/client/role_select_screen.dart';
import 'screens/client/client_display_screen.dart';
import 'screens/dashboard/dashboard_screen.dart';
import 'screens/login/login_screen.dart';
import 'screens/login/force_password_change_screen.dart';
import 'widgets/particle_background.dart';
import 'utils/app_dialog.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('id', null);
  // Load baseUrl dari SharedPreferences (default: localhost).
  // User bisa ubah via login screen → disimpan → dipakai di semua platform.
  await PlatformConfig.init();
  runApp(const KioskApp());
}

class KioskApp extends StatelessWidget {
  const KioskApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => ConsoleProvider()),
        ChangeNotifierProvider(create: (_) => CustomerProvider()),
        ChangeNotifierProvider(create: (_) => SessionProvider()),
        ChangeNotifierProvider(create: (_) => PaymentProvider()),
        ChangeNotifierProvider(create: (_) => PromoProvider()),
        ChangeNotifierProvider(create: (_) => ControllerHealthProvider()),
        ChangeNotifierProvider(create: (_) => ShiftProvider()),
        ChangeNotifierProvider(create: (_) => DiscountProvider()),
        ChangeNotifierProvider(create: (_) => VoucherProvider()),
        ChangeNotifierProvider(create: (_) => MenuProvider()),
        ChangeNotifierProvider(create: (_) => IngredientProvider()),
        ChangeNotifierProvider(create: (_) => FoodOrderProvider()),
        ChangeNotifierProvider(create: (_) => RentalPackageProvider()),
        ChangeNotifierProvider(create: (_) => CapitalProvider()),
        ChangeNotifierProvider(create: (_) => BookingProvider()),
        ChangeNotifierProvider(create: (_) => DailyRentalProvider()),
        ChangeNotifierProvider(create: (_) => MembershipSettingsProvider()),
        ChangeNotifierProvider(create: (_) => DailyPriceSettingsProvider()),
        ChangeNotifierProvider(create: (_) => StickPriceProvider()),
        ChangeNotifierProvider(create: (_) => ClientProvider()),
        ChangeNotifierProvider(create: (_) => DashboardSummaryProvider()),
        ChangeNotifierProvider(create: (_) => NotificationProvider()),
        ChangeNotifierProvider(create: (_) => ReportProvider()),
        ChangeNotifierProvider(create: (_) => ActivityProvider()),
        ChangeNotifierProvider(create: (_) => RevenueChartProvider()),
        ChangeNotifierProvider(create: (_) => UserProvider()),
        ChangeNotifierProvider(create: (_) => LicenseProvider()),
        ChangeNotifierProvider(create: (_) => DepositProvider()),
      ],
      child: MaterialApp(
        title: BrandConfig.appName,
        navigatorKey: appNavigatorKey,
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        // Nonaktifkan pembangunan semantics tree.
        // Workaround untuk bug engine Flutter di desktop (Linux/GTK a11y
        // bridge) yang menyebabkan crash "Failed assertion:
        // '!semantics.parentDataDirty'" saat window di-resize berulang kali
        // sambil banyak widget animasi/scroll melakukan layout ulang.
        // Aplikasi ini adalah dashboard internal kiosk, bukan target utama
        // screen-reader, sehingga trade-off ini aman.
        builder: (context, child) =>
            ExcludeSemantics(child: child ?? const SizedBox.shrink()),
        home: const _AppRoot(),
      ),
    );
  }
}

class _AppRoot extends StatefulWidget {
  const _AppRoot();

  @override
  State<_AppRoot> createState() => _AppRootState();
}

class _AppRootState extends State<_AppRoot> {
  static const _roleKey = 'app_role';

  AppRole? _role;

  bool _isAndroidTv = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadRole();
  }

  void _scheduleUpdateCheck() {
    if (PlatformConfig.isDesktop || PlatformConfig.isWeb) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppUpdateService.checkAndPrompt(context);
    });
  }

  Future<void> _loadRole() async {
    _isAndroidTv = await DeviceService.isAndroidTV();
    if (_isAndroidTv) {
      // Kiosk TV: jangan biarkan layar tidur/screensaver menutupi aplikasi.
      await DeviceService.applyKioskMode();
    }

    debugPrint("======================");
    debugPrint("ANDROID TV : $_isAndroidTv");
    debugPrint("======================");

    //--------------------------------------------------
    // Android TV
    //--------------------------------------------------

    if (_isAndroidTv) {
      if (!mounted) return;

      setState(() {
        _role = AppRole.client;
        _loading = false;
      });
      _scheduleUpdateCheck();

      return;
    }

    //--------------------------------------------------
    // Desktop / Web
    //--------------------------------------------------

    if (PlatformConfig.isDesktop || PlatformConfig.isWeb) {
      if (!mounted) return;

      setState(() {
        _role = AppRole.admin;
        _loading = false;
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        context.read<AuthProvider>().checkAuth();
      });

      return;
    }

    //--------------------------------------------------
    // Android Phone
    //--------------------------------------------------

    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_roleKey);

    if (!mounted) return;

    setState(() {
      if (stored == 'admin') {
        _role = AppRole.admin;
      } else if (stored == 'client') {
        _role = AppRole.client;
      } else {
        _role = null;
      }

      _loading = false;
    });

    if (_role == AppRole.admin) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        context.read<AuthProvider>().checkAuth();
      });
    }
    _scheduleUpdateCheck();
  }

  Future<void> _selectRole(AppRole role) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_roleKey, role == AppRole.admin ? 'admin' : 'client');
    setState(() => _role = role);
    if (role == AppRole.admin) {
      if (mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          context.read<AuthProvider>().checkAuth();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const _SplashScreen();
    }

    if (_role == null) {
      return RoleSelectScreen(
        onRoleSelected: _selectRole,
      );
    }

    if (_role == AppRole.client) {
      return Stack(
        children: [
          const ClientDisplayScreen(),
          if (!_isAndroidTv)
            Positioned(
              top: 4,
              right: 4,
              child: IconButton(
                icon: const Icon(
                  Icons.settings,
                  color: kTextSecondary,
                  size: 20,
                ),
                tooltip: 'Ganti mode',
                onPressed: () async {
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.remove(_roleKey);

                  setState(() {
                    _role = null;
                  });
                },
              ),
            ),
        ],
      );
    }

    return ParticleBackground(
      showConnections: true,
      child: Theme(
        data: Theme.of(context).copyWith(
          scaffoldBackgroundColor: Colors.transparent,
        ),
        child: Consumer<AuthProvider>(
          builder: (context, auth, _) {
            switch (auth.status) {
              case AuthStatus.initial:
              case AuthStatus.loading:
                return const _SplashScreen();

              case AuthStatus.authenticated:
                if (auth.user?.mustChangePassword == true) {
                  return const ForcePasswordChangeScreen();
                }
                return const DashboardScreen();

              case AuthStatus.unauthenticated:
                return const LoginScreen();
            }
          },
        ),
      ),
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: kHighlightColor.withValues(alpha: 0.15),
                shape: BoxShape.circle,
                border: Border.all(color: kHighlightColor, width: 2),
              ),
              child: const Icon(
                Icons.sports_esports,
                size: 60,
                color: kHighlightColor,
              ),
            ),
            const SizedBox(height: 24),
            const Text(
              BrandConfig.appName,
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: kTextPrimary,
                letterSpacing: 4,
              ),
            ),
            const SizedBox(height: 32),
            const CircularProgressIndicator(color: kHighlightColor),
          ],
        ),
      ),
    );
  }
}
