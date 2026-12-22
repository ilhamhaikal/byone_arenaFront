package com.byonearena.app

import android.accessibilityservice.AccessibilityService
import android.content.Intent
import android.view.accessibility.AccessibilityEvent
import android.util.Log

/**
 * Service aksesibilitas untuk mode kiosk TV.
 *
 * Setelah diaktifkan SEKALI oleh pengguna di Settings → Accessibility, service
 * ini memantau launcher bawaan TV. Jika launcher muncul (mis. setelah TV
 * dinyalakan dari remote), Byone Arena langsung dibuka kembali.
 *
 * Tidak memerlukan ADB/developer mode dan tidak mengganggu HDMI/game karena
 * hanya memicu pada paket launcher.
 */
class KioskAccessibilityService : AccessibilityService() {

    private var lastLaunchAt = 0L

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        val pkg = event?.packageName?.toString() ?: return
        if (pkg == packageName) return

        val cls = event.className?.toString() ?: ""
        val isLauncher =
            pkg == "com.google.android.apps.tv.launcherx" ||
                pkg.startsWith("com.mitv.tvhome") ||
                pkg == "com.google.android.tungsten.setupwraith" ||
                (pkg == "com.android.tv.settings" && cls.contains("FallbackHome"))
        if (!isLauncher) return

        val now = System.currentTimeMillis()
        if (now - lastLaunchAt < 2000) return
        lastLaunchAt = now
        try {
            val intent = Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            startActivity(intent)
        } catch (e: Exception) {
            Log.w("ByoneKiosk", "Gagal membuka Byone: ${e.message}")
        }
    }

    override fun onInterrupt() {}
}
