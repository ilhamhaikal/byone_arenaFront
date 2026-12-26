import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/app_theme.dart';
import '../../config/brand_config.dart';
import '../../models/tv_notification_model.dart';
import '../../providers/client_provider.dart';
import '../../services/app_info_service.dart';
import '../../services/app_update_service.dart';
import '../../services/device_service.dart';
import '../../services/native_overlay_service.dart';
import '../../widgets/idle_screensaver.dart';
import '../../widgets/tv_choice_dialog.dart';

class ClientDisplayScreen extends StatefulWidget {
  const ClientDisplayScreen({super.key});

  @override
  State<ClientDisplayScreen> createState() => _ClientDisplayScreenState();
}

class _ClientDisplayScreenState extends State<ClientDisplayScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  Timer? _ticker;
  Timer? _notifTimer;
  int _lastNotifSeq = 0;
  Timer? _warningDismissTimer;
  String? _warningText;
  // Warning bertingkat: 10 menit, lalu 5 menit, lalu 10 detik terakhir.
  // Flag terpisah supaya warning 5 menit tetap muncul setelah warning 10
  // menit, dan keduanya muncul lagi setelah sesi di-extend.
  bool _warning10Shown = false;
  bool _warning5Shown = false;

  // Kiosk setup (aksesibilitas/home) + update APK.
  Timer? _updateTimer;
  bool _kioskBannerDismissed = false;
  bool _kioskDialogShown = false;

  // ── Local remaining-time tracker (clock-sync safe) ─────────────────
  // JANGAN hitung sisa waktu dari endScheduledAt.difference(DateTime.now())
  // karena jam device client bisa TIDAK SINKRON dengan server (beda 17 jam!).
  // Sebagai gantinya, pakai remainingSeconds (presisi detik) dari backend
  // sebagai seed, lalu hitung mundur secara lokal dengan stopwatch relatif.
  int _localRemainingSeconds = -1;
  DateTime _localRemainingUpdatedAt = DateTime.now();
  int _displayRemainingSeconds =
      -1; // hasil countdown clock-safe utk UI fallback
  String? _trackedSessionId; // ID sesi yang sedang di-track countdown-nya

  // ── Waktu Habis → auto kembali ke Idle Screensaver setelah beberapa saat ──
  // Tidak menunggu backend benar-benar mengakhiri sesi (bisa sampai 30 detik);
  // begitu waktu habis tampil, cukup beberapa detik lalu client kembali idle.
  static const _overtimeDisplayDuration = Duration(seconds: 8);
  Timer? _overtimeAutoIdleTimer;
  bool _forceIdleAfterOvertime = false;

  // ── Overlay native (docs/jawaban.md) ────────────────────────────────
  // Saat state == active, Client TIDAK BOLEH fullscreen. Badge kecil
  // (LIVE/sisa waktu/warning) digambar native (WindowManager overlay) di
  // atas app lain, sementara Activity Flutter di-background-kan supaya
  // Game/YouTube/Launcher yang sedang dipakai pemain kembali terlihat.
  bool _overlayStarted = false;
  // Guard supaya _activateNativeOverlay tidak dipanggil bertumpuk saat
  // di-retry dari _onTick (root cause bug warning "kadang muncul kadang
  // tidak" — lihat komentar di _activateNativeOverlay).
  bool _activatingOverlay = false;

  // ── State transition ──────────────────────────────────────────────────
  ClientDisplayState _prevState = ClientDisplayState.loading;
  late final AnimationController _transCtrl;
  late final Animation<double> _transFade;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ClientProvider>().startPolling(interval: 10);
      _refreshKioskStatus();
      AppUpdateService.checkAndPrompt(context);
    });
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) _onTick();
    });
    _updateTimer = Timer.periodic(const Duration(minutes: 10), (_) {
      if (!mounted) return;
      if (context.read<ClientProvider>().state == ClientDisplayState.idle) {
        AppUpdateService.checkAndPrompt(context);
      }
    });

    // Transisi crossfade antar state (800ms)
    _transCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _transFade = CurvedAnimation(parent: _transCtrl, curve: Curves.easeInOut);
    _transCtrl.value = 1.0;
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _notifTimer?.cancel();
    _warningDismissTimer?.cancel();
    _overtimeAutoIdleTimer?.cancel();
    _updateTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _transCtrl.dispose();
    if (_overlayStarted) {
      NativeOverlayService.stop();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshKioskStatus();
      if (context.read<ClientProvider>().state == ClientDisplayState.idle) {
        AppUpdateService.checkAndPrompt(context);
      }
    }
  }

  Future<void> _refreshKioskStatus() async {
    final acc = await DeviceService.isAccessibilityEnabled();
    final home = await DeviceService.isDefaultHome();
    if (!mounted) return;
    if (!acc && !home && !_kioskBannerDismissed && !_kioskDialogShown) {
      _kioskDialogShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showKioskSetupDialog();
      });
    }
  }

  Future<void> _showKioskSetupDialog() async {
    if (!mounted) return;
    await DeviceService.setDialogOpen(true);
    if (!mounted) return;
    final action = await showTvChoiceDialog<String>(
      context,
      title: 'Aktifkan Auto-Start TV',
      message:
          'Sekali pengaturan: jadikan Byone Arena sebagai Home atau aktifkan '
          'aksesibilitas, agar TV langsung membuka Byone saat dinyalakan.',
      icon: Icons.rocket_launch_rounded,
      initialIndex: 2,
      options: const [
        TvChoiceOption(value: 'later', label: 'Nanti'),
        TvChoiceOption(value: 'home', label: 'Jadikan Home'),
        TvChoiceOption(
            value: 'accessibility', label: 'Aktifkan', primary: true),
      ],
    );
    await DeviceService.setDialogOpen(false);
    if (!mounted) return;
    if (action == 'home') {
      await DeviceService.requestHomeRole();
      _refreshKioskStatus();
    } else if (action == 'accessibility') {
      await DeviceService.openAccessibilitySettings();
      _refreshKioskStatus();
    } else {
      setState(() => _kioskBannerDismissed = true);
    }
  }

  /// Trigger crossfade saat state berubah
  void _onStateChanged(ClientDisplayState newState) {
    if (newState == _prevState) return;
    final oldState = _prevState;
    _prevState = newState;
    _transCtrl.forward(from: 0);

    // Begitu kembali idle (mis. sesi selesai), cek update saat itu juga
    // tanpa menunggu timer 10 menit.
    if (newState == ClientDisplayState.idle) {
      AppUpdateService.checkAndPrompt(context);
    }

    if (newState == ClientDisplayState.overtime) {
      // Baru masuk "waktu habis" — tampilkan sebentar, lalu paksa kembali idle
      // di sisi client tanpa menunggu backend mengakhiri sesi.
      _overtimeAutoIdleTimer?.cancel();
      _forceIdleAfterOvertime = false;
      _overtimeAutoIdleTimer = Timer(_overtimeDisplayDuration, () {
        if (mounted) setState(() => _forceIdleAfterOvertime = true);
      });
    } else {
      _overtimeAutoIdleTimer?.cancel();
      _forceIdleAfterOvertime = false;
    }

    // Reset flag overlay setiap kali MASUK state active — supaya overlay
    // di-start ulang untuk setiap sesi baru (mencegah carry-over flag
    // dari sesi sebelumnya yang bisa menyebabkan NativeOverlayService.update
    // di-skip karena _overlayStarted tidak sinkron dengan kondisi native).
    if (newState == ClientDisplayState.active ||
        newState == ClientDisplayState.liveNoSession) {
      _overlayStarted = false;
      _activateNativeOverlay();
    } else if (oldState == ClientDisplayState.active ||
        oldState == ClientDisplayState.liveNoSession) {
      _deactivateNativeOverlay();
    }
  }

  /// Mulai overlay native & background-kan Activity supaya tampilan asli
  /// (game/YouTube/launcher) kembali terlihat. Badge "LIVE" default
  /// tersembunyi (baru dimunculkan lewat [_onTick] saat warning aktif).
  /// Notifikasi promo yang sedang tampil (kalau ada) langsung di-passthrough
  /// juga, karena `_NotificationOverlay` Flutter tidak lagi terlihat selama
  /// Activity di-background. Kalau permission overlay belum diberikan
  /// (atau bukan Android TV), gagal senyap — body 'active' tetap fallback
  /// ke [SizedBox.expand] (blank).
  ///
  /// PENTING (root cause bug "warning kadang muncul kadang tidak"):
  /// `requestOverlayPermission` di sisi native (MainActivity.kt) membuka
  /// layar Settings SECARA ASYNC lalu langsung mengembalikan status
  /// `canDrawOverlays()` saat itu juga — hampir pasti masih `false` karena
  /// user belum sempat menyetujui. Kalau method ini cuma dipanggil SEKALI
  /// (saat transisi ke `active`) dan gagal, overlay TIDAK PERNAH retry lagi
  /// untuk sesi itu → badge/warning tidak pernah tampil sampai sesi
  /// berikutnya. Makanya dipanggil ulang tiap tick dari [_onTick] selama
  /// `_overlayStarted` masih false (self-heal), dilindungi [_activatingOverlay]
  /// supaya tidak menumpuk pemanggilan bersamaan.
  Future<void> _activateNativeOverlay() async {
    if (!mounted || _activatingOverlay) return;
    _activatingOverlay = true;
    try {
      final p = context.read<ClientProvider>();
      final isSessionActive = p.state == ClientDisplayState.active;
      final notif = isSessionActive ? p.currentNotification : null;
      final started = await NativeOverlayService.start(
        badgeVisible: false,
        notifTitle: notif?.title,
        notifMessage: notif?.message,
        consoleType: p.console?.consoleType,
        // Seed countdown native: tetap jalan walau Activity di-background.
        countdownSeconds:
            isSessionActive ? (p.activeSession?.remainingSeconds ?? -1) : -1,
      );
      if (mounted) {
        _overlayStarted = started;
        if (started) {
          // Trigger rebuild → _buildActiveFallback → SizedBox.expand.
          setState(() {});
        }
      }
    } finally {
      _activatingOverlay = false;
    }
  }

  /// Hentikan overlay native & bawa Activity kembali ke depan supaya layar
  /// fullscreen berikutnya (overtime/idle/maintenance) bisa langsung tampil.
  Future<void> _deactivateNativeOverlay() async {
    final wasStarted = _overlayStarted || NativeOverlayService.isActive;
    _overlayStarted = false;
    // URUTAN PENTING: bawa Activity ke depan DULU (selagi foreground service
    // overlay masih hidup), baru hentikan overlay. Kalau dibalik — stop dulu
    // lalu bringToFront — Android 10+ bisa memblokir background activity
    // launch, sehingga layar "WAKTU HABIS" tidak pernah terlihat di TV
    // (Activity tetap ter-background-kan oleh moveTaskToBack sebelumnya).
    //
    // bringToFront dipanggil TANPA guard `wasStarted` supaya aman walau flag
    // `_overlayStarted` stale (overlay native hidup tapi flag false).
    await NativeOverlayService.bringToFront();
    if (wasStarted) {
      await NativeOverlayService.stop();
    }
  }

  void _onTick() {
    final p = context.read<ClientProvider>();

    // Cek overtime lokal dulu — supaya transisi active → overtime akurat
    // walau siklus poll HTTP (10 detik) belum lewat (lihat komentar di
    // ClientProvider.checkLocalOvertime).
    p.checkLocalOvertime();

    final currentState = p.state;

    // Deteksi perubahan state → trigger crossfade
    if (currentState != _prevState) {
      _onStateChanged(currentState);
    }

    // Reset warning saat tidak aktif
    if (p.state != ClientDisplayState.active) {
      if (_warningText != null || _warning10Shown || _warning5Shown) {
        setState(() {
          _warningText = null;
          _warning10Shown = false;
          _warning5Shown = false;
          _localRemainingSeconds = -1;
          _displayRemainingSeconds = -1;
        });
        _warningDismissTimer?.cancel();
      }
    }

    // Warning sisa waktu (hanya saat sesi aktif)
    if (p.state == ClientDisplayState.active) {
      final sess = p.activeSession;

      // Sesi berganti → reset tracker countdown lokal supaya sesi baru
      // TIDAK mewarisi nilai countdown sesi sebelumnya.
      if (sess != null && sess.id != _trackedSessionId) {
        _trackedSessionId = sess.id;
        _localRemainingSeconds = -1;
        _localRemainingUpdatedAt = DateTime.now();
        _warning10Shown = false;
        _warning5Shown = false;
        _warningText = null;
        _warningDismissTimer?.cancel();
      }

      // ── CLOCK-SYNC SAFE dengan presisi detik ──────────────────
      //     Dua sumber: endScheduledAt (presisi detik, butuh jam sync)
      //     dan remainingSeconds/remainingMinutes (tidak butuh jam sync).
      //     Kalau jam device sync (selisih < 120s), pakai endScheduledAt
      //     untuk presisi penuh. Kalau tidak, fallback ke tracker lokal
      //     yang di-seed dari remainingSeconds backend (presisi detik).
      final serverRemainingMin = sess?.remainingMinutes;
      final serverRemainingSec = sess?.remainingSeconds;

      // Seed presisi detik: pakai remainingSeconds (field baru, akurat
      // hingga detik). Fallback ke remainingMinutes * 60 hanya kalau
      // backend lama belum mengirim field remainingSeconds.
      final int? serverSeedSec;
      if (serverRemainingSec != null && serverRemainingSec >= 0) {
        serverSeedSec = serverRemainingSec;
      } else if (serverRemainingMin != null && serverRemainingMin >= 0) {
        serverSeedSec = serverRemainingMin * 60;
      } else {
        serverSeedSec = null;
      }

      final int? effectiveRemainingSeconds;
      if (serverSeedSec != null) {
        final srvSec = serverSeedSec;
        final absSec = sess?.remaining?.inSeconds;
        // Deteksi: kalau selisih < 120 detik, clock device sync
        final bool clockOk = absSec != null && (absSec - srvSec).abs() < 120;

        if (clockOk) {
          // Jam sync → presisi detik penuh dari endScheduledAt
          effectiveRemainingSeconds = absSec.clamp(0, 999999);
        } else {
          // Jam ngaco → tracker dari seed backend. Reseed hanya saat nilai
          // berubah; toleransi +5 detik supaya fluktuasi kecil (ceil ±1 detik
          // tiap poll) TIDAK me-reset warning. Reset warning saat waktu
          // benar-benar bertambah dilakukan terpusat di bawah (berlaku juga
          // untuk perangkat yang jamnya sync).
          if (srvSec != _localRemainingSeconds) {
            _localRemainingSeconds = srvSec;
            _localRemainingUpdatedAt = DateTime.now();
          }
          final elapsed =
              DateTime.now().difference(_localRemainingUpdatedAt).inSeconds;
          effectiveRemainingSeconds =
              (_localRemainingSeconds - elapsed).clamp(0, 999999);
        }
      } else {
        // Fallback ke perhitungan absolut (kalau backend tidak kirim
        // remainingMinutes/remainingSeconds — seharusnya tidak terjadi).
        effectiveRemainingSeconds = sess?.remaining?.inSeconds;
      }

      // Sesi di-extend → sisa waktu melompat naik. Reset penanda warning
      // supaya warning 10 menit & 5 menit muncul lagi pada sisa waktu baru.
      // Sebelumnya reset hanya ada di cabang jam-tidak-sync, sehingga pada
      // TV yang jamnya sync warning tidak pernah muncul lagi setelah
      // perpanjangan.
      if (effectiveRemainingSeconds != null &&
          _displayRemainingSeconds >= 0 &&
          effectiveRemainingSeconds > _displayRemainingSeconds + 5) {
        _warning10Shown = false;
        _warning5Shown = false;
        _warningText = null;
        _warningDismissTimer?.cancel();
      }

      _displayRemainingSeconds = effectiveRemainingSeconds ?? -1;
      if (effectiveRemainingSeconds != null) {
        _updateWarning(effectiveRemainingSeconds);
        // Countdown lokal clock-safe sudah habis → tampilkan layar
        // "WAKTU HABIS" SEKARANG (tidak menunggu jam device/poll).
        if (effectiveRemainingSeconds <= 0 && sess != null) {
          p.markOvertime(sess.id);
        }
      }

      // Self-heal: kalau overlay native belum berhasil aktif (mis. saat
      // transisi awal ke active, permission belum sempat di-approve user),
      // coba lagi tiap detik sampai berhasil — supaya badge/warning tidak
      // "hilang permanen" untuk sisa sesi ini.
      // Juga sinkronkan flag: kadang NativeOverlayService._overlayActive
      // bisa true (overlay masih jalan dari sesi sebelumnya) sementara
      // _overlayStarted di widget masih false (baru di-reset di atas).
      if (!_overlayStarted) {
        if (NativeOverlayService.isActive) {
          _overlayStarted = true;
        } else {
          unawaited(_activateNativeOverlay());
        }
      }

      // SELALU update overlay native — tanpa guard _overlayStarted.
      // NativeOverlayService.update sudah punya guard internal
      // (!_overlayActive -> return). Kalau overlay-nya mati, update
      // ini silent no-op; kalau hidup, badge akan tampil.
      // Ini critical fix: sebelumnya update cuma dipanggil kalau
      // _overlayStarted == true, padahal flag itu bisa stale (overlay
      // hidup tapi flag false karena di-reset di _onStateChanged).
      {
        String variant = 'live';
        if (effectiveRemainingSeconds != null &&
            effectiveRemainingSeconds <= 10) {
          variant = 'danger';
        } else if (effectiveRemainingSeconds != null &&
            effectiveRemainingSeconds <= 600) {
          variant = 'warning';
        }
        final notif = p.currentNotification;
        NativeOverlayService.update(
          badgeVisible: _warningText != null,
          badgeTitle: 'LIVE',
          badgeSubtitle: _warningText ?? '',
          badgeVariant: variant,
          notifTitle: notif?.title,
          notifMessage: notif?.message,
          // Native countdown: 10 detik terakhir tetap tampil walau timer
          // Dart/Activity sedang di-background.
          countdownSeconds: effectiveRemainingSeconds ?? -1,
        );
      }
    }

    // LIVE tanpa sesi: pastikan overlay service tetap hidup (tanpa badge)
    // supaya Activity tetap background dan HDMI tidak tertutup UI.
    if (p.state == ClientDisplayState.liveNoSession) {
      if (!_overlayStarted) {
        if (NativeOverlayService.isActive) {
          _overlayStarted = true;
        } else {
          unawaited(_activateNativeOverlay());
        }
      }
      NativeOverlayService.update(
        badgeVisible: false,
        badgeTitle: 'LIVE',
        badgeSubtitle: '',
        badgeVariant: 'live',
      );
    }

    // Auto-dismiss promo notification — timer di-reset setiap kali
    // notifikasi BARU ditampilkan (nomor urut berubah). Sebelumnya timer
    // tidak di-reset saat notifikasi diganti, sehingga notifikasi baru bisa
    // hilang hanya dalam hitungan detik karena mewarisi sisa timer lama.
    if (p.currentNotification == null) {
      _notifTimer?.cancel();
      _notifTimer = null;
      _lastNotifSeq = p.notificationSeq;
    } else if (_notifTimer == null || p.notificationSeq != _lastNotifSeq) {
      _lastNotifSeq = p.notificationSeq;
      _notifTimer?.cancel();
      // Notifikasi high-priority (mis. "Sesi Diperpanjang") tampil lebih
      // lama supaya tidak terlewat saat pemain sedang fokus ke game.
      final displaySeconds =
          p.currentNotification?.priority == 'high' ? 20 : 12;
      _notifTimer = Timer(Duration(seconds: displaySeconds), () {
        if (!mounted) return;
        context.read<ClientProvider>().dismissNotification();
        _notifTimer = null;
      });
    }

    if (mounted) setState(() {});
  }

  void _updateWarning(int remainingSeconds) {
    // 10 detik terakhir — warning selalu tampil.
    if (remainingSeconds <= 10 && remainingSeconds > 0) {
      final min = remainingSeconds ~/ 60;
      final sec = remainingSeconds % 60;
      final text = min > 0 ? 'Sisa $min mnt $sec dtk' : 'Sisa $sec detik';
      if (_warningText != text) {
        _warningDismissTimer?.cancel();
        setState(() => _warningText = text);
      }
      return;
    }

    // 10 menit terakhir — tampil sekali 15 detik.
    // ceil() supaya saat pertama terdeteksi di 9:59 tetap tampil
    // "Sisa 10 menit", bukan "Sisa 9 menit".
    if (remainingSeconds <= 600 && remainingSeconds > 300) {
      if (!_warning10Shown) {
        _warning10Shown = true;
        _showTimedWarning(_warningMinutes(remainingSeconds));
      }
      return;
    }

    // 5 menit terakhir — tampil sekali 15 detik.
    if (remainingSeconds <= 300 && remainingSeconds > 10) {
      if (!_warning5Shown) {
        _warning5Shown = true;
        _showTimedWarning(_warningMinutes(remainingSeconds));
      }
      return;
    }

    // Normal — clear warning.
    if (_warningText != null && remainingSeconds > 600) {
      _warningDismissTimer?.cancel();
      setState(() => _warningText = null);
    }
  }

  int _warningMinutes(int remainingSeconds) =>
      (remainingSeconds / 60).ceil().clamp(1, 10);

  void _showTimedWarning(int minutes) {
    _warningDismissTimer?.cancel();
    setState(() => _warningText = 'Sisa $minutes menit');
    _warningDismissTimer = Timer(const Duration(seconds: 15), () {
      if (mounted) setState(() => _warningText = null);
    });
  }

  /// True saat TV tidak bisa menjangkau server (WiFi/LAN mati), baik saat
  /// cold start (state loading + error) maupun setelah pairing gagal.
  /// Dipakai untuk menampilkan tombol besar "Buka Pengaturan TV" dan
  /// memindahkan fokus awal ke tombol itu, bukan ke tombol kecil di pojok.
  bool _needsNetworkHelp(ClientProvider p) {
    if (p.state != ClientDisplayState.loading &&
        p.state != ClientDisplayState.notFound) {
      return false;
    }
    final err = p.error?.toLowerCase() ?? '';
    return err.contains('server') || err.contains('terhubung');
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<ClientProvider>(
      builder: (_, p, __) {
        final isOvertime = p.state == ClientDisplayState.overtime;

        // Build body sesuai state
        final Widget body;
        final String stateKey;

        if (p.state == ClientDisplayState.maintenance) {
          stateKey = 'maintenance';
          body = _buildMaintenance(p);
        } else if (p.state == ClientDisplayState.pairing) {
          stateKey = 'pairing';
          body = _buildPairing(p);
        } else if (p.state == ClientDisplayState.loading ||
            p.state == ClientDisplayState.notFound) {
          stateKey = 'status';
          body = _buildStatus(p);
        } else if (p.state == ClientDisplayState.idle ||
            (isOvertime && _forceIdleAfterOvertime)) {
          // Tidak ada sesi aktif & screenStatus == off → Idle Screensaver
          // (promosi). Kalau screenStatus == on tanpa sesi, lihat cabang
          // 'unauthorized' di bawah — itu BUKAN idle.
          stateKey = 'idle';
          body = _buildIdle(p);
        } else if (p.state == ClientDisplayState.liveNoSession) {
          // LIVE tanpa sesi = sah (untuk mematikan konsol/PS). Tidak ada UI;
          // Activity dibiarkan di background dan overlay native tetap jalan
          // tanpa badge supaya sinyal HDMI tetap terlihat.
          stateKey = 'live_no_session';
          body = _buildLiveNoSession(p);
        } else if (isOvertime) {
          stateKey = 'overtime';
          body = _buildScreenSaver(p);
        } else {
          stateKey = 'active';
          // ── Fallback: kalau overlay native tidak aktif, Flutter UI
          //     TIDAK di-background-kan (moveTaskToBack tidak dipanggil
          //     karena startOverlay gagal/tidak ada permission). Dalam
          //     kasus ini kita TIDAK bisa cuma tampil SizedBox.expand kosong
          //     — warning harus tetap terlihat lewat widget Flutter.
          //     Sebaliknya, kalau overlay native AKTIF, Flutter UI sudah
          //     di-background dan native badge OverlayService yang menggambar
          //     warning — jadi SizedBox.expand aman (tidak akan terlihat).
          body = _overlayStarted
              ? const SizedBox.expand()
              : _buildActiveFallback(p);
        }

        return Stack(
          fit: StackFit.expand,
          children: [
            // ── Animated body crossfade ──────────────────────────────
            AnimatedBuilder(
              animation: _transFade,
              builder: (_, child) =>
                  Opacity(opacity: _transFade.value, child: child),
              child: KeyedSubtree(key: ValueKey(stateKey), child: body),
            ),
            // ── Tombol Pengaturan TV (bisa diakses dengan OK remote) ──
            Positioned(
              top: 8,
              right: 12,
              child: _TvSettingsButton(
                autofocus: !_needsNetworkHelp(p),
              ),
            ),
            // ── Versi aplikasi (pojok kiri bawah, sejajar jam) ───────
            const Positioned(
              bottom: 10,
              left: 12,
              child: _AppVersionBadge(),
            ),
            // ── System indicator ─────────────────────────────────────
            const Positioned(
              bottom: 10,
              right: 12,
              child: _SystemIndicator(),
            ),
            // ── Warning overlay ──────────────────────────────────────
            if (_warningText != null)
              Positioned(
                top: 32,
                right: 32,
                child: _TimeWarning(text: _warningText!),
              ),
            // ── Notification overlay ─────────────────────────────────
            if (p.currentNotification != null)
              _NotificationOverlay(notification: p.currentNotification!),
          ],
        );
      },
    );
  }

  // ═════════════════════════════════════════════════════════════════
  // SCREEN SAVER — overtime (WAKTU HABIS)
  // ═════════════════════════════════════════════════════════════════
  Widget _buildScreenSaver(ClientProvider p) {
    return Scaffold(
      backgroundColor: kDeepBlack,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: RadialGradient(
                center: Alignment.center,
                colors: [Color(0xFF1A0000), kDeepBlack],
              ),
            ),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.timer_off_rounded,
                    size: 80, color: kErrorColor),
                const SizedBox(height: 20),
                const Text('WAKTU HABIS',
                    style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: kErrorColor,
                        letterSpacing: 6)),
                const SizedBox(height: 10),
                if (p.console != null)
                  Text(p.console!.name,
                      style:
                          const TextStyle(fontSize: 16, color: kTextSecondary)),
                const SizedBox(height: 12),
                const Text('Hubungi admin untuk memperpanjang sesi',
                    style: TextStyle(color: kTextSecondary, fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ═════════════════════════════════════════════════════════════════
  // ACTIVE FALLBACK — ditampilkan HANYA saat overlay native GAGAL aktif.
  // (Kalau overlay native berhasil, Flutter UI sudah di-background-kan
  // via moveTaskToBack dan layar ini TIDAK akan terlihat — digantikan
  // badge kecil native OverlayService di atas Game/YouTube/Launcher.)
  //
  // Root cause fix: sebelumnya active state selalu render SizedBox.expand
  // kosong. Kalau overlay native gagal (no permission / bukan Android),
  // user melihat layar hitam tanpa informasi apa pun — termasuk warning
  // sisa waktu yang seharusnya muncul. Dengan fallback ini, warning TETAP
  // terlihat lewat Flutter UI meskipun overlay native tidak tersedia.
  // ═════════════════════════════════════════════════════════════════
  Widget _buildActiveFallback(ClientProvider p) {
    final console = p.console;
    final remainingMin =
        _displayRemainingSeconds >= 0 ? _displayRemainingSeconds ~/ 60 : null;
    final remainingSec =
        _displayRemainingSeconds >= 0 ? _displayRemainingSeconds % 60 : null;

    return Scaffold(
      backgroundColor: kDeepBlack,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Latar belakang transparan — biarkan konten di belakang
          // sedikit terlihat (kalau ada). Kalau Activity belum di-
          // background-kan (karena overlay gagal), ini akan jadi
          // layar hitam penuh — lebih baik daripada kosong total.
          Container(color: kDeepBlack.withValues(alpha: 0.92)),
          // Informasi sesi aktif — tengah layar, besar, jelas terlihat
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Indikator LIVE
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF22C55E).withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(
                        color: const Color(0xFF22C55E).withValues(alpha: 0.5)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.circle, size: 10, color: Color(0xFF22C55E)),
                      SizedBox(width: 10),
                      Text('LIVE',
                          style: TextStyle(
                            color: Color(0xFF22C55E),
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 4,
                          )),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                if (console != null)
                  Text(
                    console.name,
                    style: const TextStyle(
                      fontSize: 18,
                      color: kTextSecondary,
                    ),
                  ),
                if (remainingMin != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    '${remainingMin}m ${remainingSec.toString().padLeft(2, '0')}s',
                    style: const TextStyle(
                      fontSize: 48,
                      fontWeight: FontWeight.w300,
                      color: kTextPrimary,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'sisa waktu',
                    style: TextStyle(fontSize: 12, color: kTextSecondary),
                  ),
                ],
                const SizedBox(height: 28),
                const Text(
                  'Sesi sedang berjalan',
                  style: TextStyle(fontSize: 13, color: kTextSecondary),
                ),
              ],
            ),
          ),
          // ── Warning overlay (posisi sama dengan mode normal) ──────
          if (_warningText != null)
            Positioned(
              top: 32,
              right: 32,
              child: _TimeWarning(text: _warningText!),
            ),
          // ── Notifikasi promo ──────────────────────────────────────
          if (p.currentNotification != null)
            _NotificationOverlay(notification: p.currentNotification!),
        ],
      ),
    );
  }

  // ═════════════════════════════════════════════════════════════════
  // MAINTENANCE
  // ═════════════════════════════════════════════════════════════════
  Widget _buildMaintenance(ClientProvider p) {
    final c = p.console!;
    return Scaffold(
      backgroundColor: const Color(0xFF1A1A00),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.construction_rounded,
                size: 56, color: kWarningColor),
            const SizedBox(height: 20),
            Text(c.name,
                style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: kTextPrimary)),
            const SizedBox(height: 6),
            const Text('DALAM PERBAIKAN',
                style: TextStyle(
                    fontSize: 13, color: kWarningColor, letterSpacing: 3)),
          ],
        ),
      ),
    );
  }

  // ═════════════════════════════════════════════════════════════════
  // LIVE TANPA SESI — sah untuk mematikan konsol/PS.
  // Tidak ada UI sama sekali; overlay native tetap berjalan tanpa badge
  // dan Activity dibiarkan di background agar sinyal HDMI tetap terlihat.
  // ═════════════════════════════════════════════════════════════════
  Widget _buildLiveNoSession(ClientProvider p) => const SizedBox.expand();

  // ═════════════════════════════════════════════════════════════════
  // STATUS (loading / not found)
  // ═════════════════════════════════════════════════════════════════
  Widget _buildStatus(ClientProvider p) {
    return Scaffold(
      backgroundColor: kDeepBlack,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (p.state == ClientDisplayState.loading &&
                !_needsNetworkHelp(p)) ...[
              const SizedBox(
                  width: 40,
                  height: 40,
                  child: CircularProgressIndicator(
                      color: kPrimaryBlue, strokeWidth: 3)),
              const SizedBox(height: 20),
              const Text('Menghubungkan...',
                  style: TextStyle(color: kTextSecondary, fontSize: 14)),
            ] else if (_needsNetworkHelp(p)) ...[
              const Icon(Icons.wifi_off_rounded,
                  size: 56, color: kWarningColor),
              const SizedBox(height: 18),
              const Text(
                'TV BELUM TERHUBUNG KE JARINGAN',
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: kTextPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2),
              ),
              const SizedBox(height: 8),
              const Text(
                'Periksa kabel/WiFi TV, lalu sambungkan lewat Pengaturan TV.',
                textAlign: TextAlign.center,
                style: TextStyle(color: kTextSecondary, fontSize: 12),
              ),
              const SizedBox(height: 24),
              const _SettingsCta(),
              const SizedBox(height: 12),
              const Text(
                'Tekan OK pada tombol di atas.\n'
                'Atau tekan lama BACK, atau BACK dua kali, di remote.',
                textAlign: TextAlign.center,
                style: TextStyle(color: kTextSecondary, fontSize: 10),
              ),
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: () => p.startPolling(interval: 10),
                icon: const Icon(Icons.refresh, size: 14),
                label: const Text('Coba Lagi'),
              ),
            ] else ...[
              const Icon(Icons.tv_off_rounded, size: 56, color: kTextSecondary),
              const SizedBox(height: 20),
              const Text('Konsol Tidak Ditemukan',
                  style: TextStyle(
                      color: kTextPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.bold)),
              if (p.error != null) ...[
                const SizedBox(height: 8),
                Text(p.error!,
                    style: const TextStyle(color: kErrorColor, fontSize: 11),
                    textAlign: TextAlign.center),
              ],
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: () => p.startPolling(interval: 10),
                icon: const Icon(Icons.refresh, size: 14),
                label: const Text('Coba Lagi'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Layar pairing: menampilkan kode 6 digit sampai admin menghubungkan TV
  /// ke sebuah konsol. Didesain besar agar terbaca dari jauh.
  /// TV sudah terhubung tetapi secret perangkat tidak cocok. Admin harus
  /// melepaskan perangkat lalu TV pairing ulang.
  Widget _buildReauth(ClientProvider p) {
    return Scaffold(
      backgroundColor: kDeepBlack,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.gpp_bad_rounded, color: kWarningColor, size: 64),
              const SizedBox(height: 20),
              const Text(
                'PERANGKAT PERLU DIHUBUNGKAN ULANG',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: kTextPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Kredensial perangkat ini tidak lagi cocok. '
                'Minta admin melepaskan TV dari konsol, lalu tekan Coba Lagi.',
                textAlign: TextAlign.center,
                style: TextStyle(color: kTextSecondary, fontSize: 13),
              ),
              const SizedBox(height: 24),
              OutlinedButton.icon(
                onPressed: () => p.requestNewPairingCode(),
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Coba Lagi'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPairing(ClientProvider p) {
    if (p.reauthRequired) {
      return _buildReauth(p);
    }
    final code = p.pairingCode ?? '······';
    final pretty = code.length == 6
        ? '${code.substring(0, 3)} ${code.substring(3)}'
        : code;

    return Scaffold(
      backgroundColor: kDeepBlack,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: kGradientPurple,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: kAccentPurple.withAlpha(90),
                      blurRadius: 32,
                      spreadRadius: 4,
                    ),
                  ],
                ),
                child:
                    const Icon(Icons.tv_rounded, color: Colors.white, size: 44),
              ),
              const SizedBox(height: 22),
              const Text(
                'HUBUNGKAN TV INI',
                style: TextStyle(
                  color: kTextPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 4,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Masukkan kode di bawah pada aplikasi admin',
                style: TextStyle(color: kTextSecondary, fontSize: 14),
              ),
              const SizedBox(height: 26),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 40, vertical: 22),
                decoration: BoxDecoration(
                  color: kCardColor,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: kAccentPurple.withAlpha(120)),
                  boxShadow: [
                    BoxShadow(
                      color: kAccentPurple.withAlpha(35),
                      blurRadius: 24,
                    ),
                  ],
                ),
                child: Text(
                  pretty,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 72,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 10,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: 22),
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: kAccentPurple,
                    ),
                  ),
                  SizedBox(width: 10),
                  Text(
                    'Menunggu dihubungkan admin…',
                    style: TextStyle(color: kTextSecondary, fontSize: 13),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Admin: menu Konsol → tombol "Hubungkan TV"',
                style: TextStyle(color: kTextSecondary, fontSize: 11),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              OutlinedButton.icon(
                onPressed: () => p.requestNewPairingCode(),
                icon: const Icon(Icons.refresh_rounded, size: 15),
                label: const Text('Minta Kode Baru',
                    style: TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: kTextPrimary,
                  side: BorderSide(color: kTextSecondary.withAlpha(90)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ═════════════════════════════════════════════════════════════════
  // IDLE — Premium Screensaver dengan animasi logo (TV OFF)
  // ═════════════════════════════════════════════════════════════════
  Widget _buildIdle(ClientProvider p) {
    final c = p.console!;
    return IdleScreensaver(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Animated Logo
              const _AnimatedLogo(),
              const SizedBox(height: 28),
              // Brand text with glow
              const _BrandText(),
              const SizedBox(height: 12),
              const Text(
                BrandConfig.shortTagline,
                style: TextStyle(
                  color: kTextSecondary,
                  fontSize: 13,
                  letterSpacing: 3.5,
                ),
              ),
              const SizedBox(height: 36),
              // Console status card
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                decoration: BoxDecoration(
                  color: kCardColor.withAlpha(180),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: kBorderColor.withAlpha(120),
                    width: 0.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: kPrimaryBlue.withAlpha(10),
                      blurRadius: 20,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Text(c.name,
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: kTextPrimary)),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: kSuccessColor,
                            boxShadow: [
                              BoxShadow(
                                  color: kSuccessColor.withAlpha(120),
                                  blurRadius: 8),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Text('Tersedia — Hubungi Admin',
                            style:
                                TextStyle(color: kTextSecondary, fontSize: 12)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════
// Notification Overlay — modern glass card, top-left
// ═════════════════════════════════════════════════════════════════
class _NotificationOverlay extends StatefulWidget {
  final TvNotificationModel notification;
  const _NotificationOverlay({required this.notification});

  @override
  State<_NotificationOverlay> createState() => _NotificationOverlayState();
}

class _NotificationOverlayState extends State<_NotificationOverlay>
    with TickerProviderStateMixin {
  late AnimationController _anim;
  late Animation<double> _fadeSlide;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    )..forward();
    _fadeSlide = CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic);
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  Color get _accent {
    switch (widget.notification.priority) {
      case 'high':
        return kNeonPink;
      case 'normal':
        return kPrimaryBlue;
      default:
        return kTextSecondary;
    }
  }

  IconData get _icon {
    switch (widget.notification.priority) {
      case 'high':
        return Icons.campaign_rounded;
      case 'normal':
        return Icons.info_rounded;
      default:
        return Icons.notifications_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.notification;
    final isHigh = n.priority == 'high';

    return AnimatedBuilder(
      animation: _fadeSlide,
      builder: (_, child) => Opacity(
        opacity: _fadeSlide.value,
        child: Transform.translate(
          offset: Offset(0, -20 * (1 - _fadeSlide.value)),
          child: child,
        ),
      ),
      child: Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: 20, top: 20),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 290),
            decoration: BoxDecoration(
              color: const Color(0xDD0A0A14),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _accent.withAlpha(isHigh ? 100 : 50),
                width: 0.8,
              ),
              boxShadow: [
                BoxShadow(
                  color: _accent.withAlpha(isHigh ? 30 : 12),
                  blurRadius: isHigh ? 20 : 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: IntrinsicHeight(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Accent strip
                  Container(
                    width: 3,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [_accent, _accent.withAlpha(60)],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                  ),
                  // Content
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _NotificationIcon(
                                icon: _icon,
                                color: _accent,
                                pulse: isHigh,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  n.title,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: isHigh ? 13 : 12,
                                    fontWeight: FontWeight.w700,
                                    height: 1.2,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (n.message.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Padding(
                              padding: const EdgeInsets.only(left: 24),
                              child: Text(
                                n.message,
                                style: TextStyle(
                                  color: Colors.white.withAlpha(190),
                                  fontSize: 10,
                                  height: 1.3,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NotificationIcon extends StatefulWidget {
  final IconData icon;
  final Color color;
  final bool pulse;
  const _NotificationIcon({
    required this.icon,
    required this.color,
    required this.pulse,
  });

  @override
  State<_NotificationIcon> createState() => _NotificationIconState();
}

class _NotificationIconState extends State<_NotificationIcon>
    with TickerProviderStateMixin {
  late AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    if (widget.pulse) {
      _pulseCtrl = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1200),
      )..repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    if (widget.pulse) _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.pulse) {
      return AnimatedBuilder(
        animation: _pulseCtrl,
        builder: (_, child) {
          final glowAlpha = (20 + 15 * _pulseCtrl.value).toInt();
          return Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.color.withAlpha(glowAlpha),
            ),
            child: Icon(widget.icon, color: widget.color, size: 16),
          );
        },
      );
    }
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: widget.color.withAlpha(25),
      ),
      child: Icon(widget.icon, color: widget.color, size: 16),
    );
  }
}

// ═════════════════════════════════════════════════════════════════
// Time Warning — modern pill card, top-right
// ═════════════════════════════════════════════════════════════════
class _TimeWarning extends StatefulWidget {
  final String text;
  const _TimeWarning({required this.text});

  @override
  State<_TimeWarning> createState() => _TimeWarningState();
}

class _TimeWarningState extends State<_TimeWarning>
    with TickerProviderStateMixin {
  late AnimationController _fadeAnim;
  AnimationController? _pulseAnim;
  late Animation<double> _fadeSlide;

  bool get _isUrgent {
    // Deteksi detik (< 60 detik = urgent)
    final digits = RegExp(r'\d+').allMatches(widget.text).toList();
    if (digits.length >= 2) {
      // Format "Sisa X mnt Y dtk"
      return true; // dalam mode detik = urgent
    }
    if (widget.text.contains('detik')) return true;
    return false;
  }

  @override
  void initState() {
    super.initState();
    _fadeAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    )..forward();
    _fadeSlide = CurvedAnimation(parent: _fadeAnim, curve: Curves.easeOutCubic);

    if (_isUrgent) {
      _pulseAnim = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 800),
      )..repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _fadeAnim.dispose();
    _pulseAnim?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final urgent = _isUrgent;
    final accent = urgent ? kErrorColor : kWarningColor;
    final gradientColors = urgent
        ? [const Color(0xCC1A0000), const Color(0xCC0A0000)]
        : [const Color(0xCC1A1800), const Color(0xCC0A0800)];

    final pulseVal = urgent && _pulseAnim != null && _pulseAnim!.isAnimating
        ? 1.0 + math.sin(_pulseAnim!.value * math.pi * 2) * 0.06
        : 1.0;

    final anims = <Animation<double>>[_fadeAnim];
    if (urgent && _pulseAnim != null) anims.add(_pulseAnim!);

    return AnimatedBuilder(
      animation: Listenable.merge(anims),
      builder: (_, child) => Opacity(
        opacity: _fadeSlide.value,
        child: Transform.translate(
          offset: Offset(0, -20 * (1 - _fadeSlide.value)),
          child: Transform.scale(
            scale: pulseVal,
            child: child,
          ),
        ),
      ),
      child: Align(
        alignment: Alignment.topRight,
        child: Padding(
          padding: const EdgeInsets.only(right: 32, top: 32),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: gradientColors,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(40),
              border: Border.all(
                color: accent.withAlpha(urgent ? 120 : 70),
                width: 0.8,
              ),
              boxShadow: [
                BoxShadow(
                  color: accent.withAlpha(urgent ? 50 : 20),
                  blurRadius: urgent ? 24 : 16,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    urgent
                        ? Icons.hourglass_bottom_rounded
                        : Icons.timer_rounded,
                    color: accent,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    widget.text.toUpperCase(),
                    style: TextStyle(
                      color: accent,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════
// System Indicator — always-on badge pojok kanan bawah
// Memastikan HDMI & sistem berjalan, tidak memblokir tampilan
// ═════════════════════════════════════════════════════════════════
class _SystemIndicator extends StatefulWidget {
  const _SystemIndicator();

  @override
  State<_SystemIndicator> createState() => _SystemIndicatorState();
}

class _SystemIndicatorState extends State<_SystemIndicator>
    with TickerProviderStateMixin {
  late AnimationController _pulseCtrl;
  late AnimationController _timeCtrl;
  String _timeStr = '';

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat(reverse: true);
    _updateTime();
    _timeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 30),
    )..repeat();
    _timeCtrl.addListener(_updateTime);
  }

  void _updateTime() {
    final now = DateTime.now();
    final h = now.hour.toString().padLeft(2, '0');
    final m = now.minute.toString().padLeft(2, '0');
    final s = now.second.toString().padLeft(2, '0');
    final newTime = '$h:$m:$s';
    if (newTime != _timeStr && mounted) {
      setState(() => _timeStr = newTime);
    }
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _timeCtrl.removeListener(_updateTime);
    _timeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _pulseCtrl,
      builder: (_, child) {
        final dotAlpha = (80 + 40 * _pulseCtrl.value).toInt();
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: const Color(0x8005050A),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: const Color(0x20FFFFFF),
              width: 0.5,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Pulsing green dot — sistem hidup
              Container(
                width: 4,
                height: 4,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: kSuccessColor.withAlpha(dotAlpha),
                  boxShadow: [
                    BoxShadow(
                      color: kSuccessColor.withAlpha(dotAlpha ~/ 2),
                      blurRadius: 3,
                      spreadRadius: 0.5,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              // Brand text
              const Text(
                'BYONE',
                style: TextStyle(
                  color: Color(0xAAFFFFFF),
                  fontSize: 8,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(width: 5),
              // Separator
              Container(
                width: 1,
                height: 8,
                color: const Color(0x20FFFFFF),
              ),
              const SizedBox(width: 5),
              // Live clock
              Text(
                _timeStr,
                style: const TextStyle(
                  color: Color(0x88FFFFFF),
                  fontSize: 8,
                  fontWeight: FontWeight.w400,
                  fontFamily: 'monospace',
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ═════════════════════════════════════════════════════════════════════
// ANIMATED LOGO — rotating gradient ring + pulse + orbit particles
// ═════════════════════════════════════════════════════════════════════
class _AnimatedLogo extends StatefulWidget {
  const _AnimatedLogo();

  @override
  State<_AnimatedLogo> createState() => _AnimatedLogoState();
}

class _AnimatedLogoState extends State<_AnimatedLogo>
    with TickerProviderStateMixin {
  late final AnimationController _rotCtrl;
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _rotCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    )..repeat();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _rotCtrl.dispose();
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 220,
      height: 220,
      child: AnimatedBuilder(
        animation: Listenable.merge([_rotCtrl, _pulseCtrl]),
        builder: (_, __) => CustomPaint(
          painter: _LogoRingPainter(
            rotation: _rotCtrl.value * 2 * 3.14159,
            pulse: _pulseCtrl.value,
          ),
          child: Center(
            child: Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: kDeepBlack,
                boxShadow: [
                  BoxShadow(
                    color: kPrimaryBlue.withAlpha(40),
                    blurRadius: 40,
                    spreadRadius: 8,
                  ),
                ],
              ),
              child: ClipOval(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Image.asset(BrandConfig.logoAsset),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LogoRingPainter extends CustomPainter {
  final double rotation;
  final double pulse;

  _LogoRingPainter({required this.rotation, required this.pulse});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final radius = size.width / 2 - 4;
    final pulseRadius = radius + 2 + pulse * 6;

    // ── Outer pulse ring ───────────────────────────────────────────
    final pulsePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..shader = SweepGradient(
        colors: [
          kPrimaryBlue.withAlpha(80),
          kAccentPurple.withAlpha(80),
          kNeonPink.withAlpha(80),
          kPrimaryBlue.withAlpha(80),
        ],
      ).createShader(
          Rect.fromCircle(center: Offset(cx, cy), radius: pulseRadius))
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    canvas.drawCircle(Offset(cx, cy), pulseRadius, pulsePaint);

    // ── Main rotating gradient ring ──────────────────────────────────
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..shader = SweepGradient(
        startAngle: rotation,
        colors: const [
          kPrimaryBlue,
          kAccentPurple,
          kNeonPink,
          kPrimaryBlue,
          kAccentPurple,
          kNeonPink,
        ],
      ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: radius));

    // Glow layer
    final glowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..shader = SweepGradient(
        startAngle: rotation,
        colors: [
          kPrimaryBlue.withAlpha(40),
          kAccentPurple.withAlpha(40),
          kNeonPink.withAlpha(40),
          kPrimaryBlue.withAlpha(40),
          kAccentPurple.withAlpha(40),
          kNeonPink.withAlpha(40),
        ],
      ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: radius))
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);

    canvas.drawCircle(Offset(cx, cy), radius, glowPaint);
    canvas.drawCircle(Offset(cx, cy), radius, ringPaint);

    // ── Inner ring ───────────────────────────────────────────────────
    final innerPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = Colors.white.withAlpha(25);
    canvas.drawCircle(Offset(cx, cy), radius - 15, innerPaint);

    // ── Orbit particles (3 titik mengelilingi ring) ──────────────────
    for (int i = 0; i < 3; i++) {
      final angle = rotation + (3.14159 * 2 / 3) * i;
      final dx = cx + radius * 0.75 * math.cos(angle);
      final dy = cy + radius * 0.75 * math.sin(angle);
      final colors = [kPrimaryBlue, kAccentPurple, kNeonPink];

      // Small orbit dot
      canvas.drawCircle(
          Offset(dx, dy), 3.5, Paint()..color = colors[i].withAlpha(200));
      // Glow
      canvas.drawCircle(
          Offset(dx, dy),
          8,
          Paint()
            ..shader = RadialGradient(colors: [
              colors[i].withAlpha(100),
              Colors.transparent,
            ]).createShader(
                Rect.fromCircle(center: Offset(dx, dy), radius: 8)));
    }
  }

  @override
  bool shouldRepaint(covariant _LogoRingPainter old) =>
      old.rotation != rotation || old.pulse != pulse;
}

// ═════════════════════════════════════════════════════════════════════
// BRAND TEXT — fade in + subtle glow pulse
// ═════════════════════════════════════════════════════════════════════
class _BrandText extends StatefulWidget {
  const _BrandText();

  @override
  State<_BrandText> createState() => _BrandTextState();
}

class _BrandTextState extends State<_BrandText> with TickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
    _fade = Tween(begin: 0.7, end: 1.0).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fade,
      child: ShaderMask(
        shaderCallback: (bounds) => const LinearGradient(
          colors: [kPrimaryBlue, kAccentPurple, kNeonPink],
        ).createShader(bounds),
        child: const Text(
          BrandConfig.appName,
          style: TextStyle(
            fontSize: 34,
            fontWeight: FontWeight.w900,
            color: Colors.white,
            letterSpacing: 7,
          ),
        ),
      ),
    );
  }
}

class _AppVersionBadge extends StatefulWidget {
  const _AppVersionBadge();

  @override
  State<_AppVersionBadge> createState() => _AppVersionBadgeState();
}

class _AppVersionBadgeState extends State<_AppVersionBadge> {
  String _label = '';

  @override
  void initState() {
    super.initState();
    AppInfoService.versionLabel().then((v) {
      if (mounted) setState(() => _label = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_label.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0x8005050A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0x20FFFFFF), width: 0.5),
      ),
      child: Text(
        _label,
        style: const TextStyle(
          color: Color(0x99FFFFFF),
          fontSize: 9,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

class _TvSettingsButton extends StatelessWidget {
  final bool autofocus;
  const _TvSettingsButton({this.autofocus = true});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      autofocus: autofocus,
      onPressed: () => DeviceService.openTvSettings(),
      icon: const Icon(Icons.settings_rounded, size: 14),
      label: const Text('Pengaturan TV',
          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
      style: ButtonStyle(
        foregroundColor: const WidgetStatePropertyAll(kTextPrimary),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.focused)
              ? const Color(0xFF12265A)
              : const Color(0xCC05050A),
        ),
        side: WidgetStateProperty.resolveWith(
          (states) => BorderSide(
            color: states.contains(WidgetState.focused)
                ? kPrimaryBlue
                : const Color(0x30FFFFFF),
            width: states.contains(WidgetState.focused) ? 2 : 1,
          ),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        ),
        minimumSize: const WidgetStatePropertyAll(Size(0, 30)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
    );
  }
}

/// Tombol besar khusus layar "TV belum terhubung ke jaringan".
/// Fokus selalu diminta ulang saat aplikasi kembali dari Settings supaya
/// remote tetap bisa menekan OK tanpa perlu menggeser fokus.
class _SettingsCta extends StatefulWidget {
  const _SettingsCta();

  @override
  State<_SettingsCta> createState() => _SettingsCtaState();
}

class _SettingsCtaState extends State<_SettingsCta>
    with WidgetsBindingObserver {
  final FocusNode _focusNode = FocusNode(debugLabel: 'buka-pengaturan-tv');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _requestFocus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focusNode.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _requestFocus();
  }

  void _requestFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _focusNode.canRequestFocus) {
        _focusNode.requestFocus();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ElevatedButton.icon(
      focusNode: _focusNode,
      autofocus: true,
      onPressed: () => DeviceService.openTvSettings(),
      icon: const Icon(Icons.settings_rounded, size: 22),
      label: const Text(
        'BUKA PENGATURAN TV',
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
      ),
      style: ElevatedButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: kPrimaryBlue,
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 18),
        minimumSize: const Size(320, 56),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }
}
