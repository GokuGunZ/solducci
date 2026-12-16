package com.gokugunz.solducci

import android.app.Activity
import android.app.AlarmManager
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Dart <-> native bridge for scheduling alarms and editing how they ring. */
class AlarmChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private var pendingSoundResult: MethodChannel.Result? = null
    private val channel = MethodChannel(messenger, "com.gokugunz.solducci/alarms")
    private val ringingListener: () -> Unit = {
        channel.invokeMethod("ringingChanged", ringingMap())
    }

    init {
        channel.setMethodCallHandler(::onCall)
        AlarmRingService.listeners.add(ringingListener)
    }

    fun dispose() {
        AlarmRingService.listeners.remove(ringingListener)
        channel.setMethodCallHandler(null)
    }

    private fun ringingMap(): Map<String, Any?>? {
        val ringing = AlarmRingService.ringing ?: return null
        return mapOf(
            "title" to ringing.title,
            "label" to ringing.label,
            "snoozeMinutes" to AlarmStore.settings(activity).snoozeMinutes,
        )
    }

    private fun onCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "replace" -> {
                    val alarms = call.argument<List<Map<String, Any?>>>("alarms").orEmpty()
                    AlarmClockScheduler.replace(
                        activity,
                        call.argument<String>("prefix")!!,
                        alarms.map { AlarmEntry.fromMap(it) },
                    )
                    result.success(null)
                }
                "nextAlarm" -> result.success(nextAlarm())
                "getRinging" -> result.success(ringingMap())
                "openRinging" -> {
                    if (AlarmRingService.ringing != null) {
                        activity.startActivity(AlarmRingService.alarmScreenIntent(activity))
                    }
                    result.success(null)
                }
                "dismissRinging" -> {
                    activity.startService(AlarmRingService.dismissIntent(activity))
                    result.success(null)
                }
                "snoozeRinging" -> {
                    activity.startService(
                        AlarmRingService.snoozeIntent(activity, call.arguments as? Int))
                    result.success(null)
                }
                "setSyncConfig" -> {
                    val url = call.argument<String>("url").orEmpty()
                    val anonKey = call.argument<String>("anonKey").orEmpty()
                    val access = call.argument<String>("accessToken").orEmpty()
                    val refresh = call.argument<String>("refreshToken").orEmpty()
                    if (url.isNotBlank() && anonKey.isNotBlank() && access.isNotBlank()) {
                        AlarmStore.saveSyncConfig(activity, url, anonKey, access, refresh)
                    }
                    result.success(null)
                }
                "clearSyncConfig" -> {
                    AlarmStore.clearSyncConfig(activity)
                    result.success(null)
                }
                "test" -> {
                    val at = System.currentTimeMillis() + (call.arguments as Int) * 1000L
                    AlarmClockScheduler.replace(
                        activity,
                        AlarmStore.TEST_PREFIX,
                        listOf(
                            AlarmEntry(
                                "${AlarmStore.TEST_PREFIX}now", "Prova sveglia",
                                "Così suoneranno le tue sveglie", 0, 0, at, 0L)
                        ),
                    )
                    result.success(null)
                }
                "getSettings" -> result.success(settingsMap())
                "setSettings" -> {
                    AlarmStore.saveSettings(
                        activity,
                        AlarmStore.settings(activity).copy(
                            mode = call.argument<String>("mode")!!,
                            crescendo = call.argument<Boolean>("crescendo")!!,
                            snoozeMinutes = call.argument<Int>("snoozeMinutes")!!,
                            autoSilenceMinutes = call.argument<Int>("autoSilenceMinutes")!!,
                        ),
                    )
                    result.success(settingsMap())
                }
                "setVolume" -> {
                    setVolume(call.arguments as Double)
                    result.success(null)
                }
                "pickSound" -> pickSound(result)
                "openPermission" -> {
                    openPermission(call.arguments as String)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("alarm_error", e.message, null)
        }
    }

    private fun nextAlarm(): Map<String, Any?>? {
        val now = System.currentTimeMillis()
        val next = AlarmStore.load(activity)
            .mapNotNull { entry -> entry.nextTrigger(now)?.let { it to entry } }
            .minByOrNull { it.first } ?: return null
        return mapOf(
            "at" to next.first, "title" to next.second.title, "label" to next.second.label)
    }

    private fun audio() = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    private fun setVolume(fraction: Double) {
        val max = audio().getStreamMaxVolume(AudioManager.STREAM_ALARM)
        audio().setStreamVolume(
            AudioManager.STREAM_ALARM, Math.round(fraction * max).toInt().coerceIn(1, max), 0)
    }

    private fun settingsMap(): Map<String, Any?> {
        val s = AlarmStore.settings(activity)
        val max = audio().getStreamMaxVolume(AudioManager.STREAM_ALARM).coerceAtLeast(1)
        val notifications =
            activity.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val alarms = activity.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        return mapOf(
            "mode" to s.mode,
            "soundTitle" to AlarmStore.soundTitle(activity, s.soundUri),
            "crescendo" to s.crescendo,
            "snoozeMinutes" to s.snoozeMinutes,
            "autoSilenceMinutes" to s.autoSilenceMinutes,
            "volume" to audio().getStreamVolume(AudioManager.STREAM_ALARM).toDouble() / max,
            "canNotify" to (Build.VERSION.SDK_INT < 24 || notifications.areNotificationsEnabled()),
            "canExact" to (Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()),
            "canFullScreen" to
                (Build.VERSION.SDK_INT < 34 || notifications.canUseFullScreenIntent()),
            "canOverlay" to (Build.VERSION.SDK_INT < 23 || Settings.canDrawOverlays(activity)),
        )
    }

    private fun openPermission(kind: String) {
        val pkg = Uri.parse("package:${activity.packageName}")
        val details = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkg)
        val intent = when {
            kind == "notifications" && Build.VERSION.SDK_INT >= 26 ->
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
            kind == "exact" && Build.VERSION.SDK_INT >= 31 ->
                Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, pkg)
            kind == "fullScreen" && Build.VERSION.SDK_INT >= 34 ->
                Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, pkg)
            kind == "overlay" && Build.VERSION.SDK_INT >= 23 ->
                Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, pkg)
            else -> details
        }
        try {
            activity.startActivity(intent)
        } catch (e: Exception) {
            activity.startActivity(details)
        }
    }

    private fun pickSound(result: MethodChannel.Result) {
        val defaultUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
        val current = AlarmStore.settings(activity).soundUri?.let { Uri.parse(it) } ?: defaultUri
        @Suppress("DEPRECATION")
        activity.startActivityForResult(
            Intent(RingtoneManager.ACTION_RINGTONE_PICKER)
                .putExtra(RingtoneManager.EXTRA_RINGTONE_TYPE, RingtoneManager.TYPE_ALARM)
                .putExtra(RingtoneManager.EXTRA_RINGTONE_TITLE, "Suono della sveglia")
                .putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_SILENT, false)
                .putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_DEFAULT, true)
                .putExtra(RingtoneManager.EXTRA_RINGTONE_DEFAULT_URI, defaultUri)
                .putExtra(RingtoneManager.EXTRA_RINGTONE_EXISTING_URI, current),
            REQUEST_SOUND,
        )
        pendingSoundResult = result
    }

    /** Returns true when the result belonged to the sound picker. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_SOUND) return false
        if (resultCode == Activity.RESULT_OK) {
            @Suppress("DEPRECATION")
            val uri = data?.getParcelableExtra<Uri>(RingtoneManager.EXTRA_RINGTONE_PICKED_URI)
            val isDefault = uri == null ||
                uri == RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
            AlarmStore.saveSettings(
                activity,
                AlarmStore.settings(activity)
                    .copy(soundUri = if (isDefault) null else uri.toString()),
            )
        }
        pendingSoundResult?.success(settingsMap())
        pendingSoundResult = null
        return true
    }

    companion object {
        private const val REQUEST_SOUND = 4208
    }
}
