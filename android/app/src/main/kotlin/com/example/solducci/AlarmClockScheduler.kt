package com.gokugunz.solducci

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import java.util.concurrent.atomic.AtomicBoolean

/** Registers [AlarmEntry]s with `AlarmManager.setAlarmClock`, like the system clock app does. */
object AlarmClockScheduler {
    private const val TAG = "SolducciAlarm"

    private fun operation(context: Context, entry: AlarmEntry): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            entry.requestCode,
            Intent(context, AlarmReceiver::class.java)
                .setAction(AlarmReceiver.ACTION_FIRE)
                .putExtra("key", entry.key),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    /** Replaces the stored alarms whose key starts with [prefix] with [alarms]. */
    @Synchronized
    fun replace(context: Context, prefix: String, alarms: List<AlarmEntry>) {
        val (replaced, kept) = AlarmStore.load(context).partition { it.key.startsWith(prefix) }
        replaced.forEach { unregister(context, it) }
        AlarmStore.save(context, kept + alarms)
        alarms.forEach { register(context, it) }
    }

    @Synchronized
    fun add(context: Context, alarm: AlarmEntry) {
        AlarmStore.save(context, AlarmStore.load(context).filter { it.key != alarm.key } + alarm)
        register(context, alarm)
    }

    @Synchronized
    fun remove(context: Context, key: String) {
        val (removed, kept) = AlarmStore.load(context).partition { it.key == key }
        removed.forEach { unregister(context, it) }
        AlarmStore.save(context, kept)
    }

    @Synchronized
    fun removePrefix(context: Context, prefix: String) {
        replace(context, prefix, emptyList())
    }

    /** Re-registers everything after a reboot, an app update or a clock/timezone change. */
    @Synchronized
    fun rescheduleAll(context: Context) {
        val now = System.currentTimeMillis()
        // A one-shot due in the last minute may still be on its way to the
        // receiver (e.g. the phone is unlocked right then): keep it findable.
        val alive = AlarmStore.load(context).filter { it.nextTrigger(now - 60_000L) != null }
        AlarmStore.save(context, alive)
        alive.forEach { register(context, it) }
    }

    fun register(context: Context, entry: AlarmEntry) {
        val trigger = entry.nextTrigger(System.currentTimeMillis()) ?: return
        val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val showApp = PendingIntent.getActivity(
            context,
            0,
            Intent(context, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        try {
            manager.setAlarmClock(
                AlarmManager.AlarmClockInfo(trigger, showApp),
                operation(context, entry),
            )
        } catch (e: SecurityException) {
            // Exact alarms denied by the user (Android 12): better late than never.
            Log.w(TAG, "Exact alarm denied, falling back to inexact", e)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                manager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP, trigger, operation(context, entry))
            } else {
                manager.set(AlarmManager.RTC_WAKEUP, trigger, operation(context, entry))
            }
        }
    }

    private fun unregister(context: Context, entry: AlarmEntry) {
        val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        manager.cancel(operation(context, entry))
    }
}

class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_FIRE) {
            AlarmClockScheduler.rescheduleAll(context)
            return
        }
        val key = intent.getStringExtra("key") ?: return
        val entry = AlarmStore.load(context).find { it.key == key } ?: return
        if (entry.weekday == 0) {
            AlarmClockScheduler.remove(context, key)
        } else {
            AlarmClockScheduler.register(context, entry)
        }
        if (!AlarmOnlineCheck.shouldCheck(context, entry)) {
            startRinging(context, entry)
            return
        }
        val appContext = context.applicationContext
        val pending = goAsync()
        val handled = AtomicBoolean(false)
        val mainHandler = Handler(Looper.getMainLooper())
        val wakeLock = (appContext.getSystemService(Context.POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "solducci:alarm_check")
            .apply { acquire(AlarmOnlineCheck.TOTAL_TIMEOUT_MS + 3_000L) }

        fun finishOnce(shouldRing: Boolean) {
            if (!handled.compareAndSet(false, true)) return
            mainHandler.removeCallbacksAndMessages(null)
            try {
                if (shouldRing) startRinging(appContext, entry)
            } finally {
                if (wakeLock.isHeld) wakeLock.release()
                pending.finish()
            }
        }

        val deadlineMs = SystemClock.elapsedRealtime() + AlarmOnlineCheck.TOTAL_TIMEOUT_MS
        mainHandler.postDelayed({ finishOnce(true) }, AlarmOnlineCheck.TOTAL_TIMEOUT_MS)

        Thread {
            val shouldRing = try {
                AlarmOnlineCheck.isStillActive(
                    appContext,
                    entry,
                    deadlineMs = deadlineMs,
                    isCancelled = { handled.get() },
                )
            } catch (_: Exception) {
                true
            }
            finishOnce(shouldRing)
        }.start()
    }

    private fun startRinging(context: Context, entry: AlarmEntry) {
        val service = AlarmRingService.ringIntent(context, entry)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.startForegroundService(service)
        } else {
            context.startService(service)
        }
    }

    companion object {
        const val ACTION_FIRE = "com.gokugunz.solducci.ALARM_FIRE"
    }
}
