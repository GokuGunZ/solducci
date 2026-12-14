package com.gokugunz.solducci

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.ContextCompat

/**
 * What the user chose for the floating bubble, and where they left it. Stored
 * natively because after a reboot the bubble comes back without any Dart.
 */
object CaptureBubble {
    private const val ENABLED = "enabled"
    private const val ON_RIGHT = "onRight"
    private const val HEIGHT = "height"

    /** Tells the app's settings page that the bubble was switched off elsewhere. */
    var onChanged: (() -> Unit)? = null

    private fun prefs(context: Context): SharedPreferences =
        context.getSharedPreferences("capture_bubble", Context.MODE_PRIVATE)

    /** Earlier versions have neither this kind of window nor notification channels. */
    val isSupported get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O

    fun shouldShow(context: Context) =
        isSupported && prefs(context).getBoolean(ENABLED, false) && Settings.canDrawOverlays(context)

    fun state(context: Context): Map<String, Any> = mapOf(
        "supported" to isSupported,
        "enabled" to prefs(context).getBoolean(ENABLED, false),
        "permitted" to (isSupported && Settings.canDrawOverlays(context)),
    )

    fun setEnabled(context: Context, enabled: Boolean) {
        prefs(context).edit().putBoolean(ENABLED, enabled).apply()
        sync(context)
        onChanged?.invoke()
    }

    /** Starts or stops the bubble as it should be. For when the app is in front. */
    fun sync(context: Context) {
        val service = Intent(context, BubbleService::class.java)
        if (shouldShow(context)) {
            runCatching { context.startService(service) }
        } else {
            context.stopService(service)
        }
    }

    fun openPermissionSettings(context: Context) =
        openSettings(context, Settings.ACTION_MANAGE_OVERLAY_PERMISSION)

    /** Where Android 15 lets the user unblock the permission of a downloaded APK. */
    fun openAppInfo(context: Context) =
        openSettings(context, Settings.ACTION_APPLICATION_DETAILS_SETTINGS)

    private fun openSettings(context: Context, action: String) {
        val intent = Intent(action, Uri.parse("package:${context.packageName}"))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        runCatching { context.startActivity(intent) }
    }

    /** Side and relative height, not pixels: they survive rotation and folding. */
    class Position(val onRight: Boolean, val height: Float)

    fun position(context: Context) =
        prefs(context).run { Position(getBoolean(ON_RIGHT, true), getFloat(HEIGHT, 0.35f)) }

    fun savePosition(context: Context, position: Position) {
        prefs(context).edit()
            .putBoolean(ON_RIGHT, position.onRight)
            .putFloat(HEIGHT, position.height)
            .apply()
    }
}

/** Brings the bubble back after a reboot or an update of the app. */
class BubbleReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED &&
            intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        if (!CaptureBubble.shouldShow(context)) return
        runCatching {
            ContextCompat.startForegroundService(
                context, Intent(context, BubbleService::class.java))
        }
    }
}
