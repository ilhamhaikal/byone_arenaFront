package com.byonearena.app

import android.app.ActivityManager
import android.app.AlertDialog
import android.app.UiModeManager
import android.app.role.RoleManager
import android.content.Context
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.hardware.input.InputManager
import android.media.AudioManager
import android.media.tv.TvContract
import android.media.tv.TvInputInfo
import android.media.tv.TvInputManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.provider.Settings
import android.util.Log
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.flame_engine.gamepads_android.GamepadsCompatibleActivity
import java.io.File

class MainActivity : FlutterActivity(), GamepadsCompatibleActivity {

    // ── Controller (plugin gamepads) ───────────────────────────────────
    private var keyListener: ((KeyEvent) -> Boolean)? = null
    private var motionListener: ((MotionEvent) -> Boolean)? = null
    // Saat dialog Flutter terbuka, D-pad/ENTER/BACK harus diteruskan ke
    // Flutter agar tombol bisa dipilih dengan remote TV.
    private var flutterDialogOpen = false
    private var backDownEventTime = 0L
    private var centerDownEventTime = 0L
    // True hanya jika Activity ini yang menerima ACTION_DOWN. Saat tombol
    // BACK ditekan di aplikasi lain (mis. Setelan), ACTION_UP bisa mendarat
    // di Activity ini setelah aplikasi lain tertutup. Tanpa penanda ini,
    // durasi dihitung dari 0 dan tombol dianggap "ditekan lama" sehingga
    // Setelan langsung terbuka lagi (efek bolak-balik).
    private var backDownSeen = false
    private var centerDownSeen = false

    private val isTelevision: Boolean by lazy {
        packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_TELEVISION) ||
            (getSystemService(Context.UI_MODE_SERVICE) as UiModeManager)
                .currentModeType == Configuration.UI_MODE_TYPE_TELEVISION
    }

    /**
     * Remote TV Xiaomi terdeteksi sebagai joystick oleh Android. Kalau
     * dibiarkan, plugin gamepad menelan SEMUA tombol remote (D-pad, OK,
     * BACK) sehingga tidak pernah sampai ke Flutter. Kecualikan remote ini
     * dari gamepad supaya tombolnya berfungsi normal untuk UI TV.
     */
    private fun isTvRemote(device: InputDevice?): Boolean {
        if (device == null) return false
        val name = device.name ?: ""
        return (device.vendorId == 0x2717 && device.productId == 0x32b9) ||
            name.contains("Xiaomi RC", ignoreCase = true) ||
            name.contains("virtual-remote", ignoreCase = true)
    }

    private fun isTvRemote(event: KeyEvent): Boolean = isTvRemote(event.device)

    override fun isGamepadsInputDevice(device: InputDevice): Boolean {
        if (isTvRemote(device)) {
            Log.i("ByoneRemote", "Excluding TV remote from gamepad: ${device.name}")
            return false
        }
        return super<GamepadsCompatibleActivity>.isGamepadsInputDevice(device)
    }

    override fun dispatchGenericMotionEvent(motionEvent: MotionEvent): Boolean {
        if (motionListener?.invoke(motionEvent) == true) return true
        return super.dispatchGenericMotionEvent(motionEvent)
    }

    override fun onPause() {
        // Jangan biarkan status tombol tertahan saat Activity kehilangan
        // fokus (mis. pindah ke Setelan), supaya ACTION_UP dari aplikasi
        // lain tidak dianggap sebagai tekan-lama.
        backDownSeen = false
        centerDownSeen = false
        super.onPause()
    }

    override fun dispatchKeyEvent(keyEvent: KeyEvent): Boolean {
        // Fallback tanpa jaringan (khusus TV): tekan lama BACK / OK untuk
        // membuka Pengaturan TV. Jangan aktif di HP admin supaya tombol
        // BACK tetap normal.
        if (isTelevision && !flutterDialogOpen) {
            if (keyEvent.keyCode == KeyEvent.KEYCODE_DPAD_CENTER ||
                keyEvent.keyCode == KeyEvent.KEYCODE_ENTER
            ) {
                if (keyEvent.action == KeyEvent.ACTION_DOWN) {
                    // Remote mengirim DOWN berulang saat tombol ditahan;
                    // hanya DOWN pertama yang boleh memulai hitungan.
                    if (keyEvent.repeatCount == 0) {
                        centerDownEventTime = keyEvent.eventTime
                        centerDownSeen = true
                    }
                } else if (keyEvent.action == KeyEvent.ACTION_UP) {
                    val seen = centerDownSeen
                    centerDownSeen = false
                    if (seen) {
                        val duration = keyEvent.eventTime - centerDownEventTime
                        if (duration >= 900) {
                            openTvSettings()
                            return true
                        }
                    }
                }
            }
            if (keyEvent.keyCode == KeyEvent.KEYCODE_BACK) {
                if (keyEvent.action == KeyEvent.ACTION_DOWN) {
                    if (keyEvent.repeatCount == 0) {
                        backDownEventTime = keyEvent.eventTime
                        backDownSeen = true
                    }
                    // Mode kiosk: BACK tidak boleh memindahkan layar ke
                    // aplikasi lain di belakang Byone (Live TV/Setelan).
                    return true
                } else if (keyEvent.action == KeyEvent.ACTION_UP) {
                    val seen = backDownSeen
                    backDownSeen = false
                    val duration = keyEvent.eventTime - backDownEventTime
                    if (seen && duration >= 500) {
                        openTvSettings()
                    }
                    // BACK singkat tetap ditelan; hanya tekan lama yang
                    // membuka Setelan TV.
                    return true
                }
            }
        }
        // Tombol Settings/Menu di remote TV tidak punya handler saat launcher
        // Google TV dinonaktifkan. Buka Settings TV langsung dari aplikasi.
        if (keyEvent.keyCode == KeyEvent.KEYCODE_SETTINGS ||
            keyEvent.keyCode == KeyEvent.KEYCODE_MENU ||
            keyEvent.keyCode == KeyEvent.KEYCODE_APP_SWITCH ||
            keyEvent.keyCode == 181 // KEYCODE_TV_SETTINGS
        ) {
            // Remote MiTV mengirim KEY_TASKMANAGER/APP_SWITCH untuk tombol
            // Settings. Buka Settings TV langsung.
            openTvSettings()
            return true
        }
        // Tombol sistem TV lain (Info/Guide/Input/Home) diteruskan ke Android.
        if (isSystemPassthroughKey(keyEvent.keyCode)) {
            return super.dispatchKeyEvent(keyEvent)
        }
        if (flutterDialogOpen && isFlutterNavigationKey(keyEvent.keyCode)) {
            return super.dispatchKeyEvent(keyEvent)
        }
        // Jangan berikan tombol remote TV ke plugin gamepad. Plugin
        // mengembalikan true untuk semua tombol dari perangkat yang dianggap
        // joystick, sehingga D-pad/OK tidak pernah sampai ke Flutter.
        if (isTvRemote(keyEvent)) {
            return super.dispatchKeyEvent(keyEvent)
        }
        if (keyListener?.invoke(keyEvent) == true) return true
        return super.dispatchKeyEvent(keyEvent)
    }

    private fun openTvSettings() {
        val intents = listOf(
            Intent(Settings.ACTION_SETTINGS),
            Intent("android.settings.SETTINGS"),
            Intent().setComponent(
                ComponentName(
                    "com.android.tv.settings",
                    "com.android.tv.settings.MainSettings"
                )
            )
        )
        for (intent in intents) {
            try {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(intent)
                return
            } catch (_: Exception) {
            }
        }
    }

    private fun isSystemPassthroughKey(keyCode: Int): Boolean = when (keyCode) {
        KeyEvent.KEYCODE_HOME,
        KeyEvent.KEYCODE_SETTINGS,
        KeyEvent.KEYCODE_MENU,
        181, // KEYCODE_TV_SETTINGS (konstanta tidak tersedia di SDK ini)
        KeyEvent.KEYCODE_INFO,
        KeyEvent.KEYCODE_GUIDE,
        KeyEvent.KEYCODE_TV_INPUT -> true
        else -> false
    }

    private fun isFlutterNavigationKey(keyCode: Int): Boolean = when (keyCode) {
        KeyEvent.KEYCODE_DPAD_UP,
        KeyEvent.KEYCODE_DPAD_DOWN,
        KeyEvent.KEYCODE_DPAD_LEFT,
        KeyEvent.KEYCODE_DPAD_RIGHT,
        KeyEvent.KEYCODE_DPAD_CENTER,
        KeyEvent.KEYCODE_ENTER,
        KeyEvent.KEYCODE_NUMPAD_ENTER,
        KeyEvent.KEYCODE_BACK,
        KeyEvent.KEYCODE_ESCAPE,
        KeyEvent.KEYCODE_TAB -> true
        else -> false
    }

    override fun registerInputDeviceListener(
        listener: InputManager.InputDeviceListener,
        handler: Handler?
    ) {
        val inputManager = getSystemService(INPUT_SERVICE) as InputManager
        inputManager.registerInputDeviceListener(listener, null)
    }

    override fun registerKeyEventHandler(handler: (KeyEvent) -> Boolean) {
        keyListener = handler
    }

    override fun registerMotionEventHandler(handler: (MotionEvent) -> Boolean) {
        motionListener = handler
    }

    companion object {
        private const val CHANNEL = "byone/device"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        applyKioskScreen()
    }

    override fun onResume() {
        super.onResume()
        // Terapkan ulang setiap kali Activity tampil (termasuk setelah TV
        // bangun dari standby), supaya screensaver tidak menutup aplikasi.
        applyKioskScreen()
    }

    /// Kiosk TV:
    /// - FLAG_KEEP_SCREEN_ON mencegah layar tidur/daydream Android.
    /// - Matikan screensaver/daydream lewat Settings bila izin diberikan
    ///   (WRITE_SECURE_SETTINGS — bisa di-grant via ADB).
    private fun applyKioskScreen() {
        try {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } catch (_: Exception) {
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            try {
                setShowWhenLocked(true)
                setTurnScreenOn(true)
            } catch (_: Exception) {
            }
        }
        try {
            Settings.Secure.putInt(
                contentResolver,
                "screensaver_enabled",
                0
            )
            Settings.Secure.putInt(
                contentResolver,
                "screensaver_activate_on_sleep",
                0
            )
            Settings.Secure.putInt(
                contentResolver,
                "screensaver_activate_on_dock",
                0
            )
        } catch (_: Exception) {
            // Izin WRITE_SECURE_SETTINGS belum diberikan — FLAG_KEEP_SCREEN_ON
            // tetap mencegah screensaver Android aktif.
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL
        ).setMethodCallHandler { call, result ->

            when (call.method) {

                "setDialogOpen" -> {
                    flutterDialogOpen = call.arguments as? Boolean ?: false
                    result.success(true)
                }

                "showChoiceDialog" -> {
                    val args = call.arguments as? Map<*, *>
                    val title = args?.get("title") as? String ?: "Konfirmasi"
                    val message = args?.get("message") as? String ?: ""
                    val positive = args?.get("positive") as? String ?: "OK"
                    val negative = args?.get("negative") as? String ?: "Batal"
                    runOnUiThread {
                        var replied = false
                        try {
                            val dialog = AlertDialog.Builder(this)
                                .setTitle(title)
                                .setMessage(message)
                                .setCancelable(false)
                                .setPositiveButton(positive) { _, _ ->
                                    if (!replied) {
                                        replied = true
                                        result.success(true)
                                    }
                                }
                                .setNegativeButton(negative) { _, _ ->
                                    if (!replied) {
                                        replied = true
                                        result.success(false)
                                    }
                                }
                                .create()
                            dialog.setOnShowListener {
                                dialog.getButton(AlertDialog.BUTTON_POSITIVE)
                                    ?.requestFocus()
                            }
                            dialog.show()
                        } catch (e: Exception) {
                            if (!replied) {
                                replied = true
                                result.error("DIALOG_ERROR", e.message, null)
                            }
                        }
                    }
                }

                "getAppVersion" -> {
                    try {
                        val info = packageManager.getPackageInfo(packageName, 0)
                        val code =
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                info.longVersionCode
                            } else {
                                @Suppress("DEPRECATION")
                                info.versionCode.toLong()
                            }
                        result.success(
                            mapOf(
                                "versionCode" to code,
                                "versionName" to (info.versionName ?: "")
                            )
                        )
                    } catch (e: Exception) {
                        result.error("VERSION_ERROR", e.message, null)
                    }
                }

                "isAccessibilityEnabled" -> {
                    val enabled = Settings.Secure.getString(
                        contentResolver,
                        Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
                    ) ?: ""
                    val full = "$packageName/${KioskAccessibilityService::class.java.name}"
                    val short = "$packageName/.KioskAccessibilityService"
                    val active = enabled.split(':').any { it == full || it == short }
                    result.success(active)
                }

                "openTvSettings" -> {
                    openTvSettings()
                    result.success(true)
                }

                "openAccessibilitySettings" -> {
                    try {
                        startActivity(
                            Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                        )
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }

                "isDefaultHome" -> {
                    try {
                        val intent = Intent(Intent.ACTION_MAIN)
                            .addCategory(Intent.CATEGORY_HOME)
                        val res = packageManager.resolveActivity(
                            intent,
                            PackageManager.MATCH_DEFAULT_ONLY
                        )
                        result.success(res?.activityInfo?.packageName == packageName)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }

                "requestHomeRole" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                            val rm = getSystemService(RoleManager::class.java)
                            if (rm != null &&
                                rm.isRoleAvailable(RoleManager.ROLE_HOME) &&
                                !rm.isRoleHeld(RoleManager.ROLE_HOME)
                            ) {
                                startActivityForResult(
                                    rm.createRequestRoleIntent(RoleManager.ROLE_HOME),
                                    1001
                                )
                                result.success(true)
                            } else {
                                result.success(false)
                            }
                        } else {
                            // Android TV lama: buka halaman Home/default apps.
                            val intent = Intent(Settings.ACTION_HOME_SETTINGS)
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        }
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }

                "installApk" -> {
                    val path = call.arguments as? String
                    if (path.isNullOrBlank()) {
                        result.error("INVALID_PATH", "Path APK kosong", null)
                        return@setMethodCallHandler
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                        !packageManager.canRequestPackageInstalls()
                    ) {
                        try {
                            startActivity(
                                Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName")
                                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            )
                        } catch (_: Exception) {
                        }
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    try {
                        val file = File(path)
                        val uri = FileProvider.getUriForFile(
                            this,
                            "$packageName.updates",
                            file
                        )
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(
                                uri,
                                "application/vnd.android.package-archive"
                            )
                            addFlags(
                                Intent.FLAG_ACTIVITY_NEW_TASK or
                                    Intent.FLAG_GRANT_READ_URI_PERMISSION
                            )
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("INSTALL_ERROR", e.message, null)
                    }
                }

                "applyKioskMode" -> {
                    applyKioskScreen()
                    result.success(true)
                }

                "isAndroidTV" -> {

                    val pm = packageManager

                    val isTv =
                        pm.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
                                pm.hasSystemFeature(PackageManager.FEATURE_TELEVISION)

                    result.success(isTv)
                }

                // ── Overlay LIVE/waktu/warning (docs/jawaban.md) ──────────
                // Dipakai HANYA saat state Active: badge kecil digambar via
                // WindowManager oleh OverlayService, MainActivity di-
                // background-kan (moveTaskToBack) supaya Game/YouTube/
                // Launcher yang sedang dipakai pemain kembali terlihat.

                "hasOverlayPermission" -> result.success(canDrawOverlays())

                "requestOverlayPermission" -> {
                    if (!canDrawOverlays()) {
                        try {
                            startActivity(
                                Intent(
                                    Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                    Uri.parse("package:$packageName")
                                )
                            )
                        } catch (e: Exception) {
                            // Sebagian Android TV box tidak menyediakan layar
                            // Settings ini — biarkan gagal secara senyap,
                            // caller (Dart) akan fallback ke tampilan blank.
                        }
                    }
                    result.success(canDrawOverlays())
                }

                "startOverlay" -> {
                    if (!canDrawOverlays()) {
                        result.success(false)
                    } else {
                        sendOverlayIntent(call.arguments, startForeground = true)
                        // Pindah ke input HDMI konsol (jika tersedia) supaya
                        // pemain langsung melihat sinyal PlayStation, bukan
                        // launcher/game sebelumnya.
                        switchToTvInput(
                            (call.arguments as? Map<*, *>)?.get("consoleType") as? String
                        )
                        moveTaskToBack(true)
                        result.success(true)
                    }
                }

                // ── Volume TV (tombol per unit di aplikasi admin) ────────
                "adjustVolume" -> {
                    val action = (call.arguments as? String)?.lowercase()
                    val direction = when (action) {
                        "up" -> AudioManager.ADJUST_RAISE
                        "down" -> AudioManager.ADJUST_LOWER
                        "mute" -> AudioManager.ADJUST_TOGGLE_MUTE
                        else -> null
                    }
                    if (direction == null) {
                        result.error("INVALID_ACTION", "Aksi volume tidak valid", null)
                    } else {
                        try {
                            val audio =
                                getSystemService(Context.AUDIO_SERVICE) as AudioManager
                            audio.adjustStreamVolume(
                                AudioManager.STREAM_MUSIC,
                                direction,
                                AudioManager.FLAG_SHOW_UI
                            )
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("VOLUME_ERROR", e.message, null)
                        }
                    }
                }

                "switchToTvInput" -> {
                    result.success(
                        switchToTvInput(call.arguments as? String)
                    )
                }

                "updateOverlay" -> {
                    sendOverlayIntent(call.arguments, startForeground = true)
                    result.success(true)
                }

                "stopOverlay" -> {
                    val intent = Intent(this, OverlayService::class.java).apply {
                        action = OverlayService.ACTION_STOP
                    }
                    startService(intent)
                    result.success(true)
                }

                "bringToFront" -> {
                    // Bawa Activity ini kembali ke depan supaya layar fullscreen
                    // berikutnya (overtime/idle/maintenance) langsung terlihat.
                    // Pendekatan paling andal untuk root Activity yang sebelumnya
                    // di-background via moveTaskToBack(true): pindahkan TASK ke
                    // depan lewat ActivityManager (perlu izin REORDER_TASKS).
                    try {
                        val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                        am.moveTaskToFront(taskId, ActivityManager.MOVE_TASK_WITH_HOME)
                    } catch (e: Exception) {
                        // fallback di bawah
                    }
                    try {
                        val intent = Intent(this, MainActivity::class.java).apply {
                            flags = Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or
                                Intent.FLAG_ACTIVITY_NEW_TASK or
                                Intent.FLAG_ACTIVITY_SINGLE_TOP
                        }
                        startActivity(intent)
                    } catch (e: Exception) {
                        // abaikan
                    }
                    result.success(true)
                }

                else -> result.notImplemented()
            }
        }
    }

    /// Pindah ke input HDMI konsol. Di TV Xiaomi/MediaTek input picker
    /// memakai activity LiveTV dengan URI passthrough TvInput.
    /// Mengembalikan true bila activity input berhasil dijalankan.
    private fun switchToTvInput(consoleType: String?): Boolean {
        return try {
            val manager = getSystemService(Context.TV_INPUT_SERVICE) as TvInputManager
            val hdmiInputs = manager.tvInputList.filter { it.type == TvInputInfo.TYPE_HDMI }
            if (hdmiInputs.isEmpty()) return false

            fun labelOf(info: TvInputInfo): String =
                info.loadLabel(this).toString()

            val preferred = hdmiInputs.firstOrNull { info ->
                val label = labelOf(info)
                label.contains("PlayStation", ignoreCase = true) ||
                    label.contains("PS4", ignoreCase = true) ||
                    label.contains("PS5", ignoreCase = true) ||
                    (!consoleType.isNullOrBlank() &&
                        label.contains(consoleType, ignoreCase = true))
            } ?: hdmiInputs.first()

            val uri = TvContract.buildChannelUriForPassthroughInput(preferred.id)
            val intent = Intent(Intent.ACTION_VIEW, uri).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                setComponent(
                    ComponentName(
                        "com.mitv.livetv",
                        "com.mitv.livetv.tv.MainActivity"
                    )
                )
            }
            try {
                startActivity(intent)
            } catch (e: Exception) {
                // Vendor activity tidak tersedia/terproteksi — coba handler
                // TV input standar lewat implicit intent.
                intent.component = null
                startActivity(intent)
            }
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun canDrawOverlays(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            Settings.canDrawOverlays(this)
        } else {
            true
        }
    }

    private fun sendOverlayIntent(arguments: Any?, startForeground: Boolean) {
        val args = arguments as? Map<*, *>
        val intent = Intent(this, OverlayService::class.java).apply {
            putExtra(OverlayService.EXTRA_BADGE_VISIBLE, args?.get("badgeVisible") as? Boolean ?: false)
            putExtra(OverlayService.EXTRA_TITLE, args?.get("badgeTitle") as? String ?: "LIVE")
            putExtra(OverlayService.EXTRA_SUBTITLE, args?.get("badgeSubtitle") as? String ?: "")
            putExtra(OverlayService.EXTRA_VARIANT, args?.get("badgeVariant") as? String ?: "live")
            putExtra(OverlayService.EXTRA_NOTIF_TITLE, args?.get("notifTitle") as? String ?: "")
            putExtra(OverlayService.EXTRA_NOTIF_MESSAGE, args?.get("notifMessage") as? String ?: "")
            putExtra(
                OverlayService.EXTRA_COUNTDOWN_SECONDS,
                (args?.get("countdownSeconds") as? Number)?.toInt() ?: -1
            )
        }
        if (startForeground && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
    }
}