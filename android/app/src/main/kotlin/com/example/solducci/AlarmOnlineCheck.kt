package com.gokugunz.solducci

import android.content.Context
import android.os.SystemClock
import android.util.Log
import org.json.JSONArray
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

/**
 * Verifies with Supabase right before an alarm rings that it wasn't deleted,
 * disabled, or paused on another device.
 *
 * Never refreshes the auth session (refresh tokens rotate and would sign the
 * user out). Fail-open: on 401, offline, timeout, or any error, returns `true`
 * so a real alarm is never missed.
 */
object AlarmOnlineCheck {
    private const val TAG = "SolducciAlarm"
    const val TOTAL_TIMEOUT_MS = 3000L

    fun shouldCheck(context: Context, entry: AlarmEntry): Boolean {
        if (entry.key.startsWith(AlarmStore.TEST_PREFIX) ||
            entry.key.startsWith(AlarmStore.SNOOZE_PREFIX)
        ) {
            return false
        }
        return AlarmStore.syncConfig(context) != null
    }

    /**
     * Returns `false` only when the server definitively reports (within
     * [deadlineMs] and before [isCancelled]) that the alarm is deleted,
     * disabled, or paused for today.
     */
    fun isStillActive(
        context: Context,
        entry: AlarmEntry,
        deadlineMs: Long = SystemClock.elapsedRealtime() + TOTAL_TIMEOUT_MS,
        isCancelled: () -> Boolean = { false },
    ): Boolean {
        val cfg = AlarmStore.syncConfig(context) ?: return true
        return try {
            when {
                entry.key.startsWith("clock:") ->
                    checkClock(context, cfg, entry.key, deadlineMs, isCancelled)
                entry.key.startsWith("routine:") ->
                    checkRoutine(context, cfg, entry.key, deadlineMs, isCancelled)
                else -> true
            }
        } catch (e: Exception) {
            Log.w(TAG, "Pre-ring online check skipped (fail-open): ${e.message}")
            true
        }
    }

    private fun checkClock(
        context: Context,
        cfg: AlarmSyncConfig,
        key: String,
        deadlineMs: Long,
        isCancelled: () -> Boolean,
    ): Boolean {
        val id = key.split(":").getOrNull(1)?.takeIf { it.isNotBlank() } ?: return true
        val enc = URLEncoder.encode(id, "UTF-8")
        val rows = fetchArray(
            cfg, "/rest/v1/alarm_clocks?id=eq.$enc&select=id,is_enabled", deadlineMs, isCancelled)
            ?: return true
        if (isCancelled()) return true
        if (rows.length() == 0) {
            Log.i(TAG, "Alarm $key deleted remotely; skipping ring")
            AlarmClockScheduler.removePrefix(context, "clock:$id:")
            return false
        }
        val enabled = rows.getJSONObject(0).optBoolean("is_enabled", true)
        if (!enabled) {
            Log.i(TAG, "Alarm $key disabled remotely; skipping ring")
            AlarmClockScheduler.removePrefix(context, "clock:$id:")
            return false
        }
        return true
    }

    private fun checkRoutine(
        context: Context,
        cfg: AlarmSyncConfig,
        key: String,
        deadlineMs: Long,
        isCancelled: () -> Boolean,
    ): Boolean {
        val id = key.split(":").getOrNull(1)?.takeIf { it.isNotBlank() } ?: return true
        val enc = URLEncoder.encode(id, "UTF-8")
        val rows = fetchArray(
            cfg, "/rest/v1/routine_templates?id=eq.$enc&select=id,is_active", deadlineMs, isCancelled)
            ?: return true
        if (isCancelled()) return true
        if (rows.length() == 0) {
            Log.i(TAG, "Routine $id deleted remotely; skipping ring")
            AlarmClockScheduler.removePrefix(context, "routine:$id:")
            return false
        }
        val active = rows.getJSONObject(0).optBoolean("is_active", true)
        if (!active) {
            Log.i(TAG, "Routine $id deactivated remotely; skipping ring")
            AlarmClockScheduler.removePrefix(context, "routine:$id:")
            return false
        }

        val alarmRows = fetchArray(
            cfg,
            "/rest/v1/routine_alarms?routine_template_id=eq.$enc&alarm_type=eq.alarm&select=id",
            deadlineMs,
            isCancelled,
        )
        if (isCancelled()) return true
        if (alarmRows != null && alarmRows.length() == 0) {
            Log.i(TAG, "Routine $id no longer has full alarms; skipping ring")
            AlarmClockScheduler.removePrefix(context, "routine:$id:")
            return false
        }

        val cal = Calendar.getInstance()
        val isoDay = (cal.get(Calendar.DAY_OF_WEEK) + 5) % 7 + 1
        val todayIso = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        val schedRows = fetchArray(
            cfg,
            "/rest/v1/routine_schedules?routine_template_id=eq.$enc&day_of_week=eq.$isoDay&select=is_paused_for_today",
            deadlineMs,
            isCancelled,
        )
        if (isCancelled()) return true
        if (schedRows != null && schedRows.length() > 0) {
            var allPaused = true
            for (i in 0 until schedRows.length()) {
                val paused = schedRows.getJSONObject(i).optString("is_paused_for_today", "")
                if (paused != todayIso) {
                    allPaused = false
                    break
                }
            }
            if (allPaused) {
                Log.i(TAG, "Routine $id paused for today ($todayIso); skipping ring")
                return false
            }
        }
        return true
    }

    private fun fetchArray(
        cfg: AlarmSyncConfig,
        path: String,
        deadlineMs: Long,
        isCancelled: () -> Boolean,
    ): JSONArray? {
        if (isCancelled()) return null
        val remaining = (deadlineMs - SystemClock.elapsedRealtime()).toInt()
        if (remaining <= 0) return null

        val conn = (URL("${cfg.url}$path").openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = remaining
            readTimeout = remaining
            setRequestProperty("apikey", cfg.anonKey)
            setRequestProperty("Authorization", "Bearer ${cfg.accessToken}")
            setRequestProperty("Accept", "application/json")
        }
        return try {
            val code = conn.responseCode
            if (code != 200 || isCancelled()) return null
            val body = conn.inputStream.bufferedReader().use { it.readText() }
            JSONArray(body)
        } finally {
            conn.disconnect()
        }
    }
}
