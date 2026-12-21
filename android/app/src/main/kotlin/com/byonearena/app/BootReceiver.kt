package com.byonearena.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.util.Log

/**
 * Auto-launch aplikasi saat perangkat TV selesai boot / bangun dari standby.
 *
 * Selain BOOT_COMPLETED, beberapa TV box mengirim QUICKBOOT_POWERON (fast
 * boot) dan MY_PACKAGE_REPLACED setelah update APK. Semuanya memicu launch
 * aplikasi agar petugas tidak perlu membukanya manual dengan remote.
 *
 * Pengecekan "apakah ini Android TV" dilakukan di level device/hardware
 * (FEATURE_LEANBACK / FEATURE_TELEVISION), BUKAN berdasarkan role user,
 * supaya perilaku ini tidak memengaruhi HP admin/kasir yang memakai APK
 * yang sama.
 */
class BootReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        val allowed = action == Intent.ACTION_BOOT_COMPLETED ||
            action == Intent.ACTION_LOCKED_BOOT_COMPLETED ||
            action == "android.intent.action.QUICKBOOT_POWERON" ||
            action == "com.htc.intent.action.QUICKBOOT_POWERON" ||
            action == Intent.ACTION_MY_PACKAGE_REPLACED
        if (!allowed) return

        val pm = context.packageManager
        val isTv =
            pm.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
                pm.hasSystemFeature(PackageManager.FEATURE_TELEVISION)
        if (!isTv) return

        val launchIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        try {
            context.startActivity(launchIntent)
            Log.i("ByoneBoot", "Auto-launch setelah $action")
        } catch (e: Exception) {
            // Android 10+ bisa memblokir startActivity dari background.
            // Solusi andal: jadikan APK ini launcher default (HOME) lewat
            // pengaturan TV / `cmd package set-home-activity`.
            Log.w("ByoneBoot", "Gagal auto-launch: ${e.message}")
        }
    }
}
