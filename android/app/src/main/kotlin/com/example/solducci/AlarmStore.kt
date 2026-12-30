package com.gokugunz.solducci

import android.content.Context
import android.content.SharedPreferences
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.UserManager
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar

/** One alarm the device must ring: weekly ([weekday] 1=Mon..7=Sun) or one-shot ([weekday] = 0). */
data class AlarmEntry(
    val key: String,
    val title: String,
    val label: String,
    val weekday: Int,
    val minuteOfDay: Int,
    val onceAt: Long,
    /** The alarm never rings before this instant (used by "pause for today"). */
    val notBefore: Long,
) {
    val requestCode: Int get() = key.hashCode()

    /** Next ring instant strictly after [now], or null when a one-shot is already in the past. */
    fun nextTrigger(now: Long): Long? {
        if (weekday == 0) return if (onceAt > now) onceAt else null
        val floor = maxOf(now, notBefore - 1)
        for (days in 0..7) {
            val cal = Calendar.getInstance().apply {
                timeInMillis = floor
                add(Calendar.DAY_OF_YEAR, days)
                set(Calendar.HOUR_OF_DAY, minuteOfDay / 60)
                set(Calendar.MINUTE, minuteOfDay % 60)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            val isoDay = (cal.get(Calendar.DAY_OF_WEEK) + 5) % 7 + 1
            if (isoDay == weekday && cal.timeInMillis > floor) return cal.timeInMillis
        }
        return null
    }

    fun toJson(): JSONObject = JSONObject()
        .put("key", key)
        .put("title", title)
        .put("label", label)
        .put("weekday", weekday)
        .put("minuteOfDay", minuteOfDay)
        .put("onceAt", onceAt)
        .put("notBefore", notBefore)

    companion object {
        fun fromJson(o: JSONObject) = AlarmEntry(
            key = o.getString("key"),
            title = o.optString("title"),
            label = o.optString("label"),
            weekday = o.optInt("weekday"),
            minuteOfDay = o.optInt("minuteOfDay"),
            onceAt = o.optLong("onceAt"),
            notBefore = o.optLong("notBefore"),
        )

        fun fromMap(m: Map<*, *>) = AlarmEntry(
            key = m["key"] as String,
            title = m["title"] as? String ?: "",
            label = m["label"] as? String ?: "",
            weekday = (m["weekday"] as? Number)?.toInt() ?: 0,
            minuteOfDay = (m["minuteOfDay"] as? Number)?.toInt() ?: 0,
            onceAt = (m["onceAt"] as? Number)?.toLong() ?: 0L,
            notBefore = (m["notBefore"] as? Number)?.toLong() ?: 0L,
        )
    }
}

/** Device-local preferences: how every alarm on this phone rings. */
data class AlarmSettings(
    val mode: String = "sound_vibrate", // sound_vibrate | sound | vibrate
    val soundUri: String? = null, // null = system default alarm sound
    val crescendo: Boolean = true,
    val snoozeMinutes: Int = 10,
    val autoSilenceMinutes: Int = 10,
)

/** Supabase connection details cached locally so alarms can verify online state before ringing. */
data class AlarmSyncConfig(
    val url: String,
    val anonKey: String,
    val accessToken: String,
)

/**
 * Alarms persisted on the device so they survive a reboot and work offline.
 *
 * Alarms and sound settings live in device-protected storage, readable before the
 * first unlock after a reboot. The Supabase session stays in [privatePrefs].
 */
object AlarmStore {
    const val SNOOZE_PREFIX = "snooze:"
    const val TEST_PREFIX = "test:"

    private const val FILE = "solducci_alarms"
    private const val MIGRATED = "migrated"

    /** The only keys allowed out of [privatePrefs]: never the session ones. */
    private val MOVED_KEYS = listOf(
        "alarms", "mode", "soundUri", "crescendo", "snoozeMinutes", "autoSilenceMinutes")

    private fun isUnlocked(context: Context) =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.N ||
            (context.getSystemService(Context.USER_SERVICE) as UserManager).isUserUnlocked

    /** Credential-encrypted: throws before the first unlock. */
    private fun privatePrefs(context: Context): SharedPreferences =
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE)

    @Synchronized
    private fun prefs(context: Context): SharedPreferences {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return privatePrefs(context)
        val prefs = context.createDeviceProtectedStorageContext()
            .getSharedPreferences(FILE, Context.MODE_PRIVATE)
        if (!prefs.contains(MIGRATED) && isUnlocked(context)) migrate(privatePrefs(context), prefs)
        return prefs
    }

    /**
     * Copies what v1.07 saved. Values and marker are written together, so an
     * interrupted copy starts over and a finished one never overwrites newer
     * alarms. The originals stay, in case the app is downgraded.
     */
    private fun migrate(from: SharedPreferences, to: SharedPreferences) {
        val old = from.all
        val editor = to.edit()
        for (key in MOVED_KEYS) {
            when (val value = old[key]) {
                is String -> editor.putString(key, value)
                is Boolean -> editor.putBoolean(key, value)
                is Int -> editor.putInt(key, value)
            }
        }
        editor.putBoolean(MIGRATED, true).commit()
    }

    @Synchronized
    fun load(context: Context): List<AlarmEntry> {
        val raw = prefs(context).getString("alarms", null) ?: return emptyList()
        return try {
            val array = JSONArray(raw)
            (0 until array.length()).map { AlarmEntry.fromJson(array.getJSONObject(it)) }
        } catch (e: Exception) {
            emptyList()
        }
    }

    @Synchronized
    fun save(context: Context, alarms: List<AlarmEntry>) {
        val array = JSONArray()
        alarms.forEach { array.put(it.toJson()) }
        prefs(context).edit().putString("alarms", array.toString()).commit()
    }

    fun settings(context: Context): AlarmSettings {
        val p = prefs(context)
        return AlarmSettings(
            mode = p.getString("mode", null) ?: "sound_vibrate",
            soundUri = p.getString("soundUri", null),
            crescendo = p.getBoolean("crescendo", true),
            snoozeMinutes = p.getInt("snoozeMinutes", 10),
            autoSilenceMinutes = p.getInt("autoSilenceMinutes", 10),
        )
    }

    fun saveSettings(context: Context, s: AlarmSettings) {
        prefs(context).edit()
            .putString("mode", s.mode)
            .putString("soundUri", s.soundUri)
            .putBoolean("crescendo", s.crescendo)
            .putInt("snoozeMinutes", s.snoozeMinutes)
            .putInt("autoSilenceMinutes", s.autoSilenceMinutes)
            .apply()
    }

    fun soundTitle(context: Context, uri: String?): String {
        if (uri == null) return "Predefinito del telefono"
        return try {
            RingtoneManager.getRingtone(context, Uri.parse(uri))?.getTitle(context)
                ?: "Suono personalizzato"
        } catch (e: Exception) {
            "Suono personalizzato"
        }
    }

    /** Null also before the first unlock: the alarm then rings without the online check. */
    fun syncConfig(context: Context): AlarmSyncConfig? {
        if (!isUnlocked(context)) return null
        val p = privatePrefs(context)
        if (p.contains("sync_refresh_token")) {
            p.edit().remove("sync_refresh_token").apply()
        }
        val url = p.getString("sync_url", null)?.takeIf { it.isNotBlank() } ?: return null
        val anonKey = p.getString("sync_anon_key", null)?.takeIf { it.isNotBlank() } ?: return null
        val access = p.getString("sync_access_token", null)?.takeIf { it.isNotBlank() } ?: return null
        return AlarmSyncConfig(url, anonKey, access)
    }

    fun saveSyncConfig(context: Context, url: String, anonKey: String, accessToken: String) {
        privatePrefs(context).edit()
            .putString("sync_url", url.trimEnd('/'))
            .putString("sync_anon_key", anonKey)
            .putString("sync_access_token", accessToken)
            .remove("sync_refresh_token")
            .apply()
    }

    fun clearSyncConfig(context: Context) {
        privatePrefs(context).edit()
            .remove("sync_url")
            .remove("sync_anon_key")
            .remove("sync_access_token")
            .remove("sync_refresh_token")
            .apply()
    }
}
