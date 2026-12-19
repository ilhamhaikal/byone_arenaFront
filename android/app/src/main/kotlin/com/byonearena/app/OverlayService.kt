package com.byonearena.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView
import kotlin.math.ceil

/**
 * Foreground Service yang menggambar badge kecil ("LIVE" + sisa waktu /
 * warning) lewat WindowManager (TYPE_APPLICATION_OVERLAY), TERPISAH dari
 * FlutterActivity/MainActivity.
 *
 * Dipakai HANYA saat state Client == Active (docs/jawaban.md): pada state
 * ini MainActivity di-background-kan (moveTaskToBack) supaya tampilan
 * Game/YouTube/Launcher yang sedang dipakai pemain kembali terlihat & bisa
 * disentuh/di-remote, sementara Service ini (independen dari lifecycle
 * Activity) tetap menggambar info sesi di atasnya.
 *
 * Efek samping yang disengaja: karena Service ini foreground (proses sama
 * dengan MainActivity), OS tidak akan mem-prioritaskan-rendah proses App
 * walau Activity-nya sedang di-background — jadi Dart isolate/timer di
 * Flutter tetap jalan normal untuk terus mengirim update ke overlay ini.
 */
class OverlayService : Service() {

    companion object {
        const val ACTION_STOP = "com.byonearena.app.action.OVERLAY_STOP"
        const val EXTRA_BADGE_VISIBLE = "badgeVisible"
        const val EXTRA_TITLE = "title"
        const val EXTRA_SUBTITLE = "subtitle"
        const val EXTRA_VARIANT = "variant" // "live" | "warning" | "danger"
        const val EXTRA_NOTIF_TITLE = "notifTitle"
        const val EXTRA_NOTIF_MESSAGE = "notifMessage"
        const val EXTRA_COUNTDOWN_SECONDS = "countdownSeconds"

        private const val NOTIF_CHANNEL_ID = "byone_overlay_channel"
        private const val NOTIF_ID = 5501
    }

    private var windowManager: WindowManager? = null

    // Badge kecil ("LIVE" + sisa waktu/warning), top-right. Tersembunyi
    // default — hanya muncul saat warning 5 menit terakhir / 10 detik
    // terakhir (dikontrol dari Dart lewat EXTRA_BADGE_VISIBLE).
    private var badgeView: View? = null
    private var badgeTitleView: TextView? = null
    private var badgeSubtitleView: TextView? = null
    private var badgeDotView: View? = null

    // Kartu notifikasi promo, top-left. Muncul selama ada notifikasi aktif
    // (title/message tidak kosong), passthrough dari `_NotificationOverlay`
    // Flutter yang tidak lagi terlihat selama Activity di-background.
    private var notifView: View? = null
    private var notifTitleView: TextView? = null
    private var notifMessageView: TextView? = null

    // Countdown native 10 detik terakhir. Dibuat di service supaya warning
    // tetap tampil walau Activity Flutter sedang di-background/ter-throttle.
    private val countdownHandler = Handler(Looper.getMainLooper())
    private var countdownEndElapsed = 0L
    private var countdownActive = false
    private val countdownRunnable = object : Runnable {
        override fun run() {
            if (!countdownActive) return
            val remainingMs = countdownEndElapsed - SystemClock.elapsedRealtime()
            val remaining = ceil(remainingMs / 1000.0).toInt().coerceAtLeast(0)
            if (remaining > 10) {
                countdownHandler.postDelayed(this, 1000L)
                return
            }
            if (remaining > 0) {
                badgeTitleView?.text = "LIVE"
                badgeSubtitleView?.text = "Sisa $remaining detik"
                badgeSubtitleView?.visibility = View.VISIBLE
                badgeDotView?.background =
                    ovalDrawable(Color.parseColor("#EF4444"))
                badgeView?.visibility = View.VISIBLE
                countdownHandler.postDelayed(this, 1000L)
            } else {
                badgeTitleView?.text = "LIVE"
                badgeSubtitleView?.text = "Waktu habis"
                badgeSubtitleView?.visibility = View.VISIBLE
                badgeDotView?.background =
                    ovalDrawable(Color.parseColor("#EF4444"))
                badgeView?.visibility = View.VISIBLE
                countdownActive = false
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        startForeground(NOTIF_ID, buildNotification())
        addBadgeView()
        addNotifView()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelf()
            return START_NOT_STICKY
        }

        val badgeVisible = intent?.getBooleanExtra(EXTRA_BADGE_VISIBLE, false) ?: false
        val title = intent?.getStringExtra(EXTRA_TITLE) ?: "LIVE"
        val subtitle = intent?.getStringExtra(EXTRA_SUBTITLE) ?: ""
        val variant = intent?.getStringExtra(EXTRA_VARIANT) ?: "live"
        updateBadge(badgeVisible, title, subtitle, variant)

        val notifTitle = intent?.getStringExtra(EXTRA_NOTIF_TITLE) ?: ""
        val notifMessage = intent?.getStringExtra(EXTRA_NOTIF_MESSAGE) ?: ""
        updateNotif(notifTitle, notifMessage)

        // Sinkronkan countdown native. Nilai -1 berarti tidak ada hitungan
        // (mis. live tanpa sesi / sesi open-ended).
        val countdownSeconds = intent?.getIntExtra(EXTRA_COUNTDOWN_SECONDS, -1) ?: -1
        if (countdownSeconds >= 0) {
            startNativeCountdown(countdownSeconds)
        } else {
            stopNativeCountdown()
        }

        return START_STICKY
    }

    override fun onDestroy() {
        stopNativeCountdown()
        removeOverlayView(badgeView)
        removeOverlayView(notifView)
        badgeView = null
        notifView = null
        super.onDestroy()
    }

    private fun startNativeCountdown(seconds: Int) {
        countdownEndElapsed = SystemClock.elapsedRealtime() + (seconds * 1000L)
        if (!countdownActive) {
            countdownActive = true
            countdownHandler.post(countdownRunnable)
        }
    }

    private fun stopNativeCountdown() {
        countdownActive = false
        countdownHandler.removeCallbacks(countdownRunnable)
    }

    private fun buildNotification(): Notification {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java)
            if (manager.getNotificationChannel(NOTIF_CHANNEL_ID) == null) {
                val channel = NotificationChannel(
                    NOTIF_CHANNEL_ID,
                    "Byone Arena - Info Sesi",
                    NotificationManager.IMPORTANCE_MIN
                ).apply {
                    description = "Notifikasi latar belakang untuk overlay LIVE/sisa waktu sesi"
                    setShowBadge(false)
                }
                manager.createNotificationChannel(channel)
            }
            return Notification.Builder(this, NOTIF_CHANNEL_ID)
                .setContentTitle("Byone Arena")
                .setContentText("Sesi sedang berjalan")
                .setSmallIcon(android.R.drawable.presence_online)
                .setOngoing(true)
                .build()
        }

        @Suppress("DEPRECATION")
        return Notification.Builder(this)
            .setContentTitle("Byone Arena")
            .setContentText("Sesi sedang berjalan")
            .setSmallIcon(android.R.drawable.presence_online)
            .setOngoing(true)
            .build()
    }

    private fun newLayoutParams(gravity: Int, x: Int, y: Int): WindowManager.LayoutParams {
        val overlayType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

        return WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            overlayType,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT
        ).apply {
            this.gravity = gravity
            this.x = x
            this.y = y
        }
    }

    // ── Badge "LIVE" (top-right) — tersembunyi default ──────────────────
    private fun addBadgeView() {
        if (badgeView != null) return
        windowManager = getSystemService(WINDOW_SERVICE) as WindowManager

        val container = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(20, 12, 20, 12)
            background = pillDrawable(Color.parseColor("#CC1B1D3B"))
            visibility = View.GONE
        }

        val dot = View(this).apply {
            layoutParams = LinearLayout.LayoutParams(14, 14).apply {
                marginEnd = 12
            }
            background = ovalDrawable(Color.parseColor("#22C55E"))
        }

        val textContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }

        val title = TextView(this).apply {
            setTextColor(Color.WHITE)
            textSize = 11f
            setTypeface(typeface, Typeface.BOLD)
            text = "LIVE"
        }

        val subtitle = TextView(this).apply {
            setTextColor(Color.parseColor("#C7CBEF"))
            textSize = 9f
            text = ""
            visibility = View.GONE
        }

        textContainer.addView(title)
        textContainer.addView(subtitle)
        container.addView(dot)
        container.addView(textContainer)

        windowManager?.addView(container, newLayoutParams(Gravity.TOP or Gravity.END, 20, 20))

        badgeView = container
        badgeTitleView = title
        badgeSubtitleView = subtitle
        badgeDotView = dot
    }

    private fun updateBadge(visible: Boolean, title: String, subtitle: String, variant: String) {
        if (badgeView == null) addBadgeView()

        badgeTitleView?.text = title
        badgeSubtitleView?.text = subtitle
        badgeSubtitleView?.visibility = if (subtitle.isEmpty()) View.GONE else View.VISIBLE

        val color = when (variant) {
            "danger" -> Color.parseColor("#EF4444")
            "warning" -> Color.parseColor("#F59E0B")
            else -> Color.parseColor("#22C55E")
        }
        badgeDotView?.background = ovalDrawable(color)
        badgeView?.visibility = if (visible) View.VISIBLE else View.GONE
    }

    // ── Kartu notifikasi promo (top-left) — tersembunyi kalau kosong ────
    private fun addNotifView() {
        if (notifView != null) return
        windowManager = getSystemService(WINDOW_SERVICE) as WindowManager

        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(22, 14, 22, 14)
            background = pillDrawable(Color.parseColor("#E61B1D3B"))
            visibility = View.GONE
        }

        val title = TextView(this).apply {
            setTextColor(Color.WHITE)
            textSize = 13f
            setTypeface(typeface, Typeface.BOLD)
            maxWidth = 680
            text = ""
        }

        val message = TextView(this).apply {
            setTextColor(Color.parseColor("#C7CBEF"))
            textSize = 10f
            maxWidth = 680
            maxLines = 3
            text = ""
        }

        container.addView(title)
        container.addView(message)

        windowManager?.addView(container, newLayoutParams(Gravity.TOP or Gravity.START, 20, 20))

        notifView = container
        notifTitleView = title
        notifMessageView = message
    }

    private fun updateNotif(title: String, message: String) {
        if (notifView == null) addNotifView()

        val hasContent = title.isNotEmpty() || message.isNotEmpty()
        notifTitleView?.text = title
        notifTitleView?.visibility = if (title.isEmpty()) View.GONE else View.VISIBLE
        notifMessageView?.text = message
        notifMessageView?.visibility = if (message.isEmpty()) View.GONE else View.VISIBLE
        notifView?.visibility = if (hasContent) View.VISIBLE else View.GONE
    }

    private fun pillDrawable(color: Int): GradientDrawable = GradientDrawable().apply {
        shape = GradientDrawable.RECTANGLE
        cornerRadius = 28f
        setColor(color)
    }

    private fun ovalDrawable(color: Int): GradientDrawable = GradientDrawable().apply {
        shape = GradientDrawable.OVAL
        setColor(color)
    }

    private fun removeOverlayView(view: View?) {
        if (view == null) return
        try {
            windowManager?.removeView(view)
        } catch (e: IllegalArgumentException) {
            // View sudah tidak ter-attach ke WindowManager — aman diabaikan.
        }
    }
}

