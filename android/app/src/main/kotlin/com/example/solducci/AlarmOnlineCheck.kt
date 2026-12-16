package com.gokugunz.solducci

import android.content.Context
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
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
 * Fail-open: if the device is offline, times out, or encounters any unexpected
 * error, returns `true` so a real alarm is never silently missed.
 */
object AlarmOnlineCheck {
    private const val TAG = "SolducciAlarm"
    private const val TIMEOUT_MS = 2500

    fun shouldCheck(context: Context, entry: AlarmEntry): Boolean {
        if (entry.key.startsWith(AlarmStore.TEST_PREFIX) ||
            entry.key.startsWith(AlarmStore.SNOOZE_PREFIX)
        ) {
            return false
        }
        return AlarmStore.syncConfig(context) != null
    }

    /**
     * Returns `false` only when the server definitively reports the alarm is
     * deleted, disabled, or paused for today (and removes stale registrations
     * when deleted/disabled).
     */
    fun isStillActive(context: Context, entry: AlarmEntry): Boolean {
        val initial = AlarmStore.syncConfig(context) ?: return true
        return try {
            when {
                entry.key.startsWith("clock:") -> checkClock(context, initial, entry.key)
                entry.key.startsWith("routine:") -> checkRoutine(context, initial, entry.key)
                else -> true
            }
        } catch (e: Exception) {
            Log.w(TAG, "Pre-ring online check skipped (fail-open): ${e.message}")
            true
        }
    }

    private fun checkClock(context: Context, cfg: AlarmSyncConfig, key: String): Boolean {
        val id = key.split(":").getOrNull(1)?.takeIf { it.isNotBlank() } ?: return true
        val enc = URLEncoder.encode(id, "UTF-8")
        val rows = fetchArray(context, cfg, "/rest/v1/alarm_clocks?id=eq.$enc&select=id,is_enabled")
            ?: return true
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

    private fun checkRoutine(context: Context, cfg: AlarmSyncConfig, key: String): Boolean {
        val id = key.split(":").getOrNull(1)?.takeIf { it.isNotBlank() } ?: return true
        val enc = URLEncoder.encode(id, "UTF-8")
        val rows = fetchArray(context, cfg, "/rest/v1/routine_templates?id=eq.$enc&select=id,is_active")
            ?: return true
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

        // Check if all alarms were removed from this routine.
        val alarmRows = fetchArray(
            context, cfg, "/rest/v1/routine_alarms?routine_template_id=eq.$enc&alarm_type=eq.alarm&select=id",
        )
        if (alarmRows != null && alarmRows.length() == 0) {
            Log.i(TAG, "Routine $id no longer has full alarms; skipping ring")
            AlarmClockScheduler.removePrefix(context, "routine:$id:")
            return false
        }

        // Check if today's schedule was paused on another device.
        val cal = Calendar.getInstance()
        val isoDay = (cal.get(Calendar.DAY_OF_WEEK) + 5) % 7 + 1
        val todayIso = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        val schedRows = fetchArray(
            context,
            cfg,
            "/rest/v1/routine_schedules?routine_template_id=eq.$enc&day_of_week=eq.$isoDay&select=is_paused_for_today",
        )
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

    private fun fetchArray(context: Context, cfg: AlarmSyncConfig, path: String): JSONArray? {
        val first = get(cfg, path)
        if (first.code == 401 && cfg.refreshToken.isNotBlank()) {
            val refreshed = refreshAccessToken(context, cfg) ?: return null
            val retry = get(refreshed, path)
            return if (retry.code == 200) JSONArray(retry.body) else null
        }
        return if (first.code == 200) JSONArray(first.body) else null
    }

    private data class HttpReply(val code: Int, val body: String)

    private fun get(cfg: AlarmSyncConfig, path: String): HttpReply {
        val conn = (URL("${cfg.url}$path").openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = TIMEOUT_MS
            readTimeout = TIMEOUT_MS
            setRequestProperty("apikey", cfg.anonKey)
            setRequestProperty("Authorization", "Bearer ${cfg.accessToken}")
            setRequestProperty("Accept", "application/json")
        }
        return try {
            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val body = stream?.bufferedReader()?.use { it.readText() }.orEmpty()
            HttpReply(code, body)
        } finally {
            conn.disconnect()
        }
    }

    private fun refreshAccessToken(context: Context, cfg: AlarmSyncConfig): AlarmSyncConfig? {
        val conn = (URL("${cfg.url}/auth/v1/token?grant_type=refresh_token").openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = TIMEOUT_MS
            readTimeout = TIMEOUT_MS
            doOutput = true
            setRequestProperty("apikey", cfg.anonKey)
            setRequestProperty("Content-Type", "application/json")
        }
        return try {
            val payload = JSONObject().put("refresh_token", cfg.refreshToken).toString()
            conn.outputStream.use { it.write(payload.toByteArray(Charsets.UTF_8)) }
            if (conn.responseCode !in 200..299) return null
            val json = JSONObject(conn.inputStream.bufferedReader().use { it.readText() })
            val newAccess = json.optString("access_token").takeIf { it.isNotBlank() } ?: return null
            val newRefresh = json.optString("refresh_token").takeIf { it.isNotBlank() } ?: cfg.refreshToken
            AlarmStore.saveSyncConfig(context, cfg.url, cfg.anonKey, newAccess, newRefresh)
            cfg.copy(accessToken = newAccess, refreshToken = newRefresh)
        } catch (e: Exception) {
            Log.w(TAG, "Token refresh failed: ${e.message}")
            null
        } finally {
            conn.disconnect()
        }
    }
}
