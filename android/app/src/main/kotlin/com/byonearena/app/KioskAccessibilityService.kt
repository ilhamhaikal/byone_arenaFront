package com.byonearena.app

import android.accessibilityservice.AccessibilityService
import android.content.Intent
import android.provider.Settings
import android.view.KeyEvent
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

    override fun onKeyEvent(event: KeyEvent): Boolean {
        if (event.action != KeyEvent.ACTION_DOWN) return false
        val code = event.keyCode
        if (code == KeyEvent.KEYCODE_APP_SWITCH ||
            code == KeyEvent.KEYCODE_SETTINGS ||
            code == KeyEvent.KEYCODE_MENU ||
            code == 181 // KEYCODE_TV_SETTINGS
        ) {
            openSettings()
            return true
        }
        return false
    }

    private fun openSettings() {
        val intents = listOf(
            Intent(Settings.ACTION_SETTINGS),
            Intent("android.settings.SETTINGS")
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

    override fun onInterrupt() {}
}
