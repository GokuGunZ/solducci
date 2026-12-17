package com.gokugunz.solducci

import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import androidx.core.view.OneShotPreDrawListener
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor

/**
 * Owns the Flutter engine of the capture window. The engine outlives the window:
 * it finishes what is being stored, then stays warm for a while so that the next
 * seed opens faster. Main thread only.
 */
object CaptureEngineHost {
    private const val ENGINE_ID = "capture"
    private const val WARM_MS = 3 * 60_000L

    /** What is unfinished by then is on disk, and resumes at the next opening. */
    private const val MAX_DRAIN_MS = 2 * 60_000L

    private val handler = Handler(Looper.getMainLooper())
    private val destroyTask = Runnable { destroy() }
    private var channel: CaptureChannel? = null
    private var listening = false
    private var busy = false

    var activity: CaptureActivity? = null
        private set

    /** False also while the window is open but the user has moved to another app. */
    var windowVisible = false
        private set

    /** The window draws the icon itself, or does without: ours has to hide. */
    var bubbleTaken = false
        private set

    fun setBubbleTaken(taken: Boolean) {
        bubbleTaken = taken
        BubbleService.current?.onCaptureWindowChanged()
    }

    /** Where the icon is within the window, once the window has its place. */
    fun bubbleAnchor(answer: (Map<String, Any>?) -> Unit) {
        val window = activity?.window?.decorView ?: return answer(null)
        val reply = { answer(BubbleService.current?.anchorIn(window)) }
        if (window.isLaidOut) reply() else OneShotPreDrawListener.add(window, reply)
    }

    /** Our icon comes back before the window goes, not after. */
    fun close() {
        setBubbleTaken(false)
        activity?.finish()
    }

    fun setWindowVisible(visible: Boolean) {
        windowVisible = visible
        BubbleService.current?.onCaptureWindowChanged()
    }

    fun ensure(context: Context): String {
        val cache = FlutterEngineCache.getInstance()
        if (cache.get(ENGINE_ID) == null) {
            // Until Dart says otherwise it is busy finding out what is left to do.
            busy = true
            listening = false
            val engine = FlutterEngine(context.applicationContext)
            channel = CaptureChannel(context, engine.dartExecutor.binaryMessenger, isMain = false)
            cache.put(ENGINE_ID, engine)
            val bundle = FlutterInjector.instance().flutterLoader().findAppBundlePath()
            engine.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(bundle, "captureMain"))
        }
        scheduleDestroy()
        return ENGINE_ID
    }

    fun onOpened(opened: CaptureActivity) {
        activity = opened
        setBubbleTaken(false)
        handler.removeCallbacks(destroyTask)
        // Otherwise Dart learns it from onStarted.
        if (listening) channel?.channel?.invokeMethod("opened", null)
    }

    fun onFocused() {
        if (listening) channel?.channel?.invokeMethod("focused", null)
    }

    fun onClosed(closed: CaptureActivity) {
        if (activity !== closed) return
        activity = null
        if (listening) channel?.channel?.invokeMethod("closed", null)
        scheduleDestroy()
    }

    /** Dart is listening. Returns whether a window is already waiting. */
    fun onStarted(): Boolean {
        listening = true
        return activity != null
    }

    fun setBusy(value: Boolean) {
        busy = value
        scheduleDestroy()
    }

    private fun scheduleDestroy() {
        handler.removeCallbacks(destroyTask)
        if (activity == null) handler.postDelayed(destroyTask, if (busy) MAX_DRAIN_MS else WARM_MS)
    }

    /** Leaves the capture window for another screen of this app. */
    fun leaveTo(intent: Intent) {
        val from = activity ?: return
        from.startActivity(intent)
        from.finish()
    }

    fun destroy() {
        handler.removeCallbacks(destroyTask)
        val open = activity
        activity = null
        channel?.engineGone()
        channel = null
        listening = false
        val cache = FlutterEngineCache.getInstance()
        val engine = cache.get(ENGINE_ID) ?: return
        cache.remove(ENGINE_ID)
        // The window, if any, has to let go of the engine first.
        if (open == null) engine.destroy() else open.finishAndDestroy(engine)
    }
}
