package com.gokugunz.solducci

import android.annotation.SuppressLint
import android.app.AppOpsManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.content.res.Configuration
import android.graphics.PixelFormat
import android.graphics.Point
import android.graphics.Rect
import android.hardware.display.DisplayManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.Display
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowInsets
import android.view.WindowManager
import android.widget.ImageView
import android.widget.Toast
import androidx.annotation.RequiresApi
import androidx.core.app.NotificationCompat
import androidx.core.view.ViewCompat
import kotlin.math.hypot

/**
 * The floating icon over the other apps. A plain view: no Flutter engine runs
 * until the user taps it.
 */
@RequiresApi(Build.VERSION_CODES.O)
class BubbleService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private val fade = Runnable { bubble?.animate()?.alpha(IDLE_ALPHA)?.start() }
    private val appOps by lazy { getSystemService(AppOpsManager::class.java) }

    /** The permission can be revoked at any time. Called on a binder thread. */
    private val permissionWatcher = AppOpsManager.OnOpChangedListener { _, _ ->
        handler.post {
            if (!CaptureBubble.shouldShow(this)) {
                stopSelf()
                CaptureBubble.onChanged?.invoke()
            }
        }
    }

    /** Measures the overlay area, which a service's own context does not know. */
    private val windowContext: Context by lazy {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val display =
                getSystemService(DisplayManager::class.java).getDisplay(Display.DEFAULT_DISPLAY)
            createDisplayContext(display)
                .createWindowContext(WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY, null)
        } else {
            this
        }
    }
    private val windows by lazy { windowContext.getSystemService(WindowManager::class.java) }

    private val size by lazy { dp(48) }
    private var bubble: View? = null
    private var closeTarget: View? = null

    override fun onBind(intent: Intent?) = null

    override fun onCreate() {
        super.onCreate()
        current = this
        appOps.startWatchingMode(
            AppOpsManager.OPSTR_SYSTEM_ALERT_WINDOW, packageName, permissionWatcher)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_HIDE) {
            CaptureBubble.setEnabled(this, false)
            return START_NOT_STICKY
        }
        // The icon first: from the background, recent versions of Android only let
        // an app with a visible overlay go foreground. Going foreground is owed
        // to Android even when there is nothing to show.
        val shown = CaptureBubble.shouldShow(this) && runCatching { show() }.isSuccess
        val promoted = runCatching { goForeground() }.isSuccess
        if (!shown || !promoted) {
            stopSelf()
            return START_NOT_STICKY
        }
        return START_STICKY
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        // Rotated, folded or unfolded.
        handler.post { dock() }
    }

    override fun onDestroy() {
        current = null
        handler.removeCallbacksAndMessages(null)
        appOps.stopWatchingMode(permissionWatcher)
        hideCloseTarget()
        bubble?.let { runCatching { windows.removeViewImmediate(it) } }
        bubble = null
        super.onDestroy()
    }

    private fun goForeground() {
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID, getString(R.string.bubble_channel), NotificationManager.IMPORTANCE_LOW,
            ).apply { setShowBadge(false) })
        val immutable = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        // Tapping it captures too: useful where an app hides the bubble.
        val capture = PendingIntent.getActivity(this, 0, captureIntent(), immutable)
        val hide = PendingIntent.getService(
            this, 0, Intent(this, BubbleService::class.java).setAction(ACTION_HIDE), immutable)
        val notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_capture_notification)
            .setContentTitle(getString(R.string.bubble_notification_title))
            .setContentText(getString(R.string.bubble_notification_text))
            .setContentIntent(capture)
            .addAction(0, getString(R.string.bubble_hide), hide)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setVisibility(NotificationCompat.VISIBILITY_SECRET)
            .setShowWhen(false)
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun captureIntent() = Intent(this, CaptureActivity::class.java)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION)

    private fun show() {
        if (bubble != null) return
        val view = object : ImageView(windowContext) {
            // The window knows its new size only here, after the service does.
            override fun onConfigurationChanged(newConfig: Configuration) {
                super.onConfigurationChanged(newConfig)
                this@BubbleService.handler.post { dock() }
            }
        }.apply {
            setImageResource(R.drawable.ic_capture_seed)
            contentDescription = getString(R.string.capture_shortcut)
            // The window has to be still visible here, or Android may refuse to
            // open ours. It is hidden once that window has drawn the same icon.
            setOnClickListener { startActivity(captureIntent()) }
            // At the edge of the screen a drag would be taken for the back gesture.
            addOnLayoutChangeListener { v, _, _, _, _, _, _, _, _ ->
                ViewCompat.setSystemGestureExclusionRects(v, listOf(Rect(0, 0, v.width, v.height)))
            }
        }
        makeDraggable(view)
        windows.addView(view, overlay(WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE))
        bubble = view
        dock()
        onCaptureWindowChanged()
        wakeUp()
    }

    /** The capture window came in front or went away. */
    fun onCaptureWindowChanged() {
        val replaced = CaptureEngineHost.windowVisible && CaptureEngineHost.bubbleTaken
        // A GONE root view takes its window off screen and out of the way of touches.
        bubble?.visibility = if (replaced || appVisible) View.GONE else View.VISIBLE
        wakeUp()
    }

    /** The app came in front or went away: the bubble is only for outside it. */
    private fun onAppVisibilityChanged() {
        if (appVisible) hideCloseTarget()
        onCaptureWindowChanged()
    }

    private fun wakeUp() {
        handler.removeCallbacks(fade)
        bubble?.apply { animate().cancel(); alpha = 1f }
        handler.postDelayed(fade, IDLE_MS)
    }

    fun anchorIn(window: View): Map<String, Any>? {
        val view = bubble ?: return null
        val mine = IntArray(2).also(view::getLocationOnScreen)
        val origin = IntArray(2).also(window::getLocationOnScreen)
        val position = CaptureBubble.position(this)
        return mapOf(
            "onRight" to position.onRight,
            "height" to position.height,
            "x" to mine[0] - origin[0],
            "y" to mine[1] - origin[1],
        )
    }

    /** Puts the bubble on its edge, at its height, within the current screen. */
    fun dock() {
        val position = CaptureBubble.position(this)
        move {
            gravity = Gravity.TOP or (if (position.onRight) Gravity.RIGHT else Gravity.LEFT)
            x = 0
            y = (position.height * (area().y - size)).toInt()
        }
    }

    private fun move(change: WindowManager.LayoutParams.() -> Unit) {
        val view = bubble ?: return
        val params = (view.layoutParams as WindowManager.LayoutParams).apply(change)
        runCatching { windows.updateViewLayout(view, params) }
    }

    @SuppressLint("ClickableViewAccessibility") // Taps go through performClick
    private fun makeDraggable(view: View) {
        val slop = ViewConfiguration.get(this).scaledTouchSlop
        var downX = 0f
        var downY = 0f
        var startX = 0
        var startY = 0
        var dragging = false
        view.setOnTouchListener { _, event ->
            val room = area().apply { offset(-size, -size) }
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    wakeUp()
                    handler.removeCallbacks(fade)
                    downX = event.rawX
                    downY = event.rawY
                    startX = if (CaptureBubble.position(this).onRight) room.x else 0
                    startY = (view.layoutParams as WindowManager.LayoutParams).y
                    dragging = false
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = event.rawX - downX
                    val dy = event.rawY - downY
                    if (!dragging && hypot(dx, dy) > slop) {
                        dragging = true
                        showCloseTarget()
                    }
                    if (dragging) {
                        move {
                            gravity = Gravity.TOP or Gravity.LEFT
                            x = (startX + dx.toInt()).coerceIn(0, maxOf(0, room.x))
                            y = (startY + dy.toInt()).coerceIn(0, maxOf(0, room.y))
                        }
                        highlightCloseTarget(isOverCloseTarget(event))
                    }
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    val closing = dragging && event.actionMasked == MotionEvent.ACTION_UP &&
                        isOverCloseTarget(event)
                    hideCloseTarget()
                    when {
                        closing -> switchOff()
                        dragging -> {
                            val params = view.layoutParams as WindowManager.LayoutParams
                            CaptureBubble.savePosition(this, CaptureBubble.Position(
                                onRight = params.x > room.x / 2,
                                height = if (room.y > 0) params.y / room.y.toFloat() else 0f,
                            ))
                            dock()
                        }
                        event.actionMasked == MotionEvent.ACTION_UP -> view.performClick()
                    }
                    wakeUp()
                }
            }
            true
        }
    }

    private fun switchOff() {
        Toast.makeText(this, R.string.bubble_switched_off, Toast.LENGTH_LONG).show()
        CaptureBubble.setEnabled(this, false)
    }

    // --- The X shown while dragging ------------------------------------------

    private fun showCloseTarget() {
        val view = ImageView(windowContext).apply { setImageResource(R.drawable.ic_bubble_close) }
        val params = overlay(
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE,
        ).apply {
            width = dp(64)
            height = dp(64)
            gravity = Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
            y = dp(32)
        }
        if (runCatching { windows.addView(view, params) }.isSuccess) closeTarget = view
    }

    private fun isOverCloseTarget(event: MotionEvent): Boolean {
        val target = closeTarget?.takeIf { it.width > 0 } ?: return false
        val corner = IntArray(2).also(target::getLocationOnScreen)
        return hypot(
            event.rawX - (corner[0] + target.width / 2f),
            event.rawY - (corner[1] + target.height / 2f),
        ) < dp(56)
    }

    private fun highlightCloseTarget(over: Boolean) {
        val target = closeTarget ?: return
        if (target.isSelected == over) return
        target.isSelected = over
        if (over) bubble?.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
    }

    private fun hideCloseTarget() {
        closeTarget?.let { runCatching { windows.removeViewImmediate(it) } }
        closeTarget = null
    }

    // --- Geometry ------------------------------------------------------------

    private fun overlay(flags: Int) = WindowManager.LayoutParams(
        size, size, WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY, flags,
        PixelFormat.TRANSLUCENT,
    )

    /** The part of the screen overlays are laid out in: no bars, no cutout. */
    private fun area(): Point {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            @Suppress("DEPRECATION")
            return Point().also(windows.defaultDisplay::getSize)
        }
        val metrics = windows.currentWindowMetrics
        val bars = metrics.windowInsets.getInsetsIgnoringVisibility(
            WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout())
        return Point(
            metrics.bounds.width() - bars.left - bars.right,
            metrics.bounds.height() - bars.top - bars.bottom,
        )
    }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()

    companion object {
        private const val ACTION_HIDE = "com.gokugunz.solducci.HIDE_BUBBLE"
        private const val CHANNEL_ID = "capture_bubble"
        private const val NOTIFICATION_ID = 4801
        private const val IDLE_MS = 3_000L
        private const val IDLE_ALPHA = 0.5f

        /** The running bubble, if any. */
        var current: BubbleService? = null
            private set

        /**
         * Whether the app is on screen. Kept here too, so that a bubble started
         * later starts hidden.
         */
        var appVisible = false
            private set

        /**
         * Hides the bubble while the app is visible, and shows it again after.
         * The service keeps running: started again from the background with
         * nothing on screen, Android 12+ would not let it go foreground.
         */
        fun setAppVisible(visible: Boolean) {
            if (appVisible == visible) return
            appVisible = visible
            current?.onAppVisibilityChanged()
        }
    }
}
