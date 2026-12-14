package com.gokugunz.solducci

import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterActivityLaunchConfigs.BackgroundMode
import io.flutter.embedding.engine.FlutterEngine

/**
 * The seed bar over whatever app is in use. Its own task and a transparent
 * window: closing it brings back the previous app exactly as it was.
 */
class CaptureActivity : FlutterActivity() {
    private val engineId by lazy { CaptureEngineHost.ensure(this) }
    private var orphan: FlutterEngine? = null

    override fun getCachedEngineId() = engineId
    override fun shouldDestroyEngineWithHost() = false
    override fun getBackgroundMode() = BackgroundMode.transparent

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        CaptureEngineHost.onOpened(this)
    }

    override fun onStart() {
        super.onStart()
        CaptureEngineHost.setWindowVisible(true)
    }

    override fun onStop() {
        CaptureEngineHost.setWindowVisible(false)
        super.onStop()
    }

    /**
     * A warm engine asks for the keyboard before this window has focus, and
     * Android ignores it: Dart has to ask again.
     */
    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) CaptureEngineHost.onFocused()
    }

    fun finishAndDestroy(engine: FlutterEngine) {
        orphan = engine
        finish()
    }

    override fun onDestroy() {
        CaptureEngineHost.onClosed(this)
        super.onDestroy()
        orphan?.destroy()
    }
}
