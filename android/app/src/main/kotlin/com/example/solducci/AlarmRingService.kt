package com.gokugunz.solducci

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.util.Log
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Rings until the user dismisses or snoozes.
 *
 * Sound and vibration are played here and not by the notification: Android has
 * a single sound slot for notifications, so a reminder arriving together with
 * the alarm took it over and cut the alarm off.
 */
class AlarmRingService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private var player: MediaPlayer? = null
    private var vibrator: Vibrator? = null
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_RING -> ring(intent)
            ACTION_REPOST -> repost()
            ACTION_SNOOZE -> snooze(
                intent.getIntExtra("minutes", AlarmStore.settings(this).snoozeMinutes))
            else -> finishRinging()
        }
        return START_NOT_STICKY
    }

    private fun ring(intent: Intent) {
        val title = intent.getStringExtra("title").orEmpty()
        val label = intent.getStringExtra("label").orEmpty()
        val previous = ringing
        // Two alarms striking together share one screen instead of hiding each other.
        val current = if (previous == null) Ringing(title, label) else Ringing(
            listOf(previous.title, title).filter { it.isNotBlank() }.distinct().joinToString(" · "),
            listOf(previous.label, label).filter { it.isNotBlank() }.distinct().joinToString(" · "),
        )
        ringing = current
        notifyListeners()

        val notification = buildNotification(current)
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(
                NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SYSTEM_EXEMPTED)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        AlarmActivity.current?.get()?.refresh()

        // Opens the page right away when the app is in use or may draw over
        // others; otherwise Android drops this and uses the full-screen intent.
        try {
            startActivity(alarmScreenIntent(this))
        } catch (e: Exception) {
            Log.w(TAG, "Alarm screen not started directly", e)
        }

        if (previous != null) return
        val settings = AlarmStore.settings(this)
        wakeLock = (getSystemService(Context.POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "solducci:alarm")
            .apply { acquire((settings.autoSilenceMinutes + 1) * 60_000L) }
        if (settings.mode != "vibrate") startSound(settings)
        if (settings.mode != "sound") startVibration()
        handler.postDelayed({ onMissed() }, settings.autoSilenceMinutes * 60_000L)
    }

    private fun startSound(settings: AlarmSettings) {
        val candidates = listOfNotNull(
            settings.soundUri?.let { Uri.parse(it) },
            runCatching {
                RingtoneManager.getActualDefaultRingtoneUri(this, RingtoneManager.TYPE_ALARM)
            }.getOrNull(),
            // Cached by the system, so it also plays before the first unlock.
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM),
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE),
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION),
        )
        for (uri in candidates) {
            val candidate = MediaPlayer()
            try {
                candidate.setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ALARM)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build()
                )
                candidate.setDataSource(this, uri)
                candidate.isLooping = true
                candidate.prepare()
                if (settings.crescendo) candidate.setVolume(0.1f, 0.1f)
                candidate.start()
                player = candidate
                if (settings.crescendo) rampVolume(0.1f)
                return
            } catch (e: Exception) {
                Log.w(TAG, "Cannot play $uri", e)
                candidate.release()
            }
        }
        // No playable sound on this device: never stay silent.
        startVibration()
    }

    /** From 10% to full volume in about 30 seconds. */
    private fun rampVolume(level: Float) {
        handler.postDelayed({
            val active = player
            if (active != null) {
                val next = minOf(1f, level + 0.06f)
                active.setVolume(next, next)
                if (next < 1f) rampVolume(next)
            }
        }, 2_000)
    }

    @Suppress("DEPRECATION")
    private fun startVibration() {
        if (vibrator != null) return
        val device = getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        vibrator = device
        val pattern = longArrayOf(0, 600, 500)
        val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            device.vibrate(VibrationEffect.createWaveform(pattern, 0), attributes)
        } else {
            device.vibrate(pattern, 0, attributes)
        }
    }

    /**
     * Android 14+ lets the user swipe away even a foreground-service
     * notification: while ringing it comes straight back, so the alarm page
     * stays one tap away.
     */
    private fun repost() {
        val current = ringing
        if (current == null) {
            finishRinging()
            return
        }
        notificationManager().notify(NOTIFICATION_ID, buildNotification(current))
    }

    private fun snooze(minutes: Int) {
        ringing?.let {
            val at = System.currentTimeMillis() + minutes * 60_000L
            AlarmClockScheduler.add(
                this,
                AlarmEntry("${AlarmStore.SNOOZE_PREFIX}$at", it.title, it.label, 0, 0, at, 0L),
            )
        }
        finishRinging()
    }

    /** Nobody answered: stop draining the battery but leave a trace. */
    private fun onMissed() {
        val missed = ringing
        finishRinging()
        if (missed == null) return
        val time = SimpleDateFormat("HH:mm", Locale.ITALY).format(Date())
        val openApp = PendingIntent.getActivity(
            this, 3, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        notificationManager().notify(
            NOTIFICATION_ID + 1,
            builder()
                .setContentTitle("Sveglia persa: ${missed.title}")
                .setContentText("Silenziata automaticamente alle $time")
                .setContentIntent(openApp)
                .setAutoCancel(true)
                .build(),
        )
    }

    @Suppress("DEPRECATION")
    private fun finishRinging() {
        release()
        AlarmActivity.current?.get()?.finishAndRemoveTask()
        stopForeground(true)
        stopSelf()
    }

    private fun release() {
        val wasRinging = ringing != null
        ringing = null
        if (wasRinging) notifyListeners()
        handler.removeCallbacksAndMessages(null)
        player?.release()
        player = null
        vibrator?.cancel()
        vibrator = null
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
    }

    override fun onDestroy() {
        release()
        super.onDestroy()
    }

    private fun notificationManager() =
        getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    @Suppress("DEPRECATION")
    private fun builder(): Notification.Builder {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID, "Sveglie", NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Sveglia in corso, con posticipa e spegni"
                setSound(null, null)
                enableVibration(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            notificationManager().createNotificationChannel(channel)
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this).setPriority(Notification.PRIORITY_MAX)
        }
        return builder.setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
    }

    @Suppress("DEPRECATION")
    private fun buildNotification(alarm: Ringing): Notification {
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val screen = PendingIntent.getActivity(this, 0, alarmScreenIntent(this), flags)
        val snooze = PendingIntent.getService(this, 1, snoozeIntent(this, null), flags)
        val dismiss = PendingIntent.getService(this, 2, dismissIntent(this), flags)
        val repost = PendingIntent.getService(
            this, 4, Intent(this, AlarmRingService::class.java).setAction(ACTION_REPOST), flags)
        val minutes = AlarmStore.settings(this).snoozeMinutes
        return builder()
            .setContentTitle(alarm.title.ifBlank { "Sveglia" })
            .setContentText(alarm.label.ifBlank { "È ora!" })
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(false)
            .setDeleteIntent(repost)
            .setContentIntent(screen)
            .setFullScreenIntent(screen, true)
            .addAction(Notification.Action.Builder(0, "Posticipa $minutes min", snooze).build())
            .addAction(Notification.Action.Builder(0, "Spegni", dismiss).build())
            .build()
    }

    data class Ringing(val title: String, val label: String)

    companion object {
        private const val TAG = "SolducciAlarm"
        private const val CHANNEL_ID = "solducci_alarm_ringing"
        private const val NOTIFICATION_ID = 4207
        private const val ACTION_RING = "ring"
        private const val ACTION_SNOOZE = "snooze"
        private const val ACTION_DISMISS = "dismiss"
        private const val ACTION_REPOST = "repost"

        /** Called on the main thread whenever an alarm starts or stops ringing. */
        val listeners = java.util.concurrent.CopyOnWriteArraySet<() -> Unit>()

        private fun notifyListeners() {
            Handler(Looper.getMainLooper()).post { listeners.forEach { it() } }
        }

        /** What is ringing right now, or null. */
        @Volatile
        var ringing: Ringing? = null
            private set

        fun ringIntent(context: Context, entry: AlarmEntry): Intent =
            Intent(context, AlarmRingService::class.java)
                .setAction(ACTION_RING)
                .putExtra("title", entry.title)
                .putExtra("label", entry.label)

        /** [minutes] null = the snooze length chosen in the settings. */
        fun snoozeIntent(context: Context, minutes: Int?): Intent =
            Intent(context, AlarmRingService::class.java).setAction(ACTION_SNOOZE).apply {
                if (minutes != null) putExtra("minutes", minutes)
            }

        fun dismissIntent(context: Context): Intent =
            Intent(context, AlarmRingService::class.java).setAction(ACTION_DISMISS)

        fun alarmScreenIntent(context: Context): Intent =
            Intent(context, AlarmActivity::class.java).addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_USER_ACTION)
    }
}
