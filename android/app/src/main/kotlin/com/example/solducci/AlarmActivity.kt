package com.gokugunz.solducci

import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/**
 * Full-screen alarm page shown over the lock screen.
 *
 * Runs its own light Dart entrypoint (`alarmMain`), so it opens without waiting
 * for login or network and never exposes the rest of the app on a locked phone.
 */
class AlarmActivity : FlutterActivity() {
    private var channel: MethodChannel? = null

    override fun getDartEntrypointFunctionName(): String = "alarmMain"

    override fun onCreate(savedInstanceState: Bundle?) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        super.onCreate(savedInstanceState)
        current = WeakReference(this)
        // Reached after the alarm was already stopped (e.g. from a stale intent).
        if (AlarmRingService.ringing == null) finishAndRemoveTask()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        // No super: it registers every plugin, and this page uses none. Some of
        // them open storage that is not available before the first unlock.
        channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "com.gokugunz.solducci/alarm_screen"
        ).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "getRinging" -> result.success(payload())
                    "dismiss" -> {
                        startService(AlarmRingService.dismissIntent(this@AlarmActivity))
                        result.success(null)
                    }
                    "snooze" -> {
                        startService(AlarmRingService.snoozeIntent(
                            this@AlarmActivity, call.arguments as? Int))
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private fun payload(): Map<String, Any?> {
        val ringing = AlarmRingService.ringing
        return mapOf(
            "title" to ringing?.title.orEmpty(),
            "label" to ringing?.label.orEmpty(),
            "snoozeMinutes" to AlarmStore.settings(this).snoozeMinutes,
        )
    }

    /** A second alarm struck while this page was open. */
    fun refresh() {
        channel?.invokeMethod("ringing", payload())
    }

    override fun onDestroy() {
        if (current?.get() === this) current = null
        super.onDestroy()
    }

    companion object {
        @Volatile
        var current: WeakReference<AlarmActivity>? = null
    }
}
