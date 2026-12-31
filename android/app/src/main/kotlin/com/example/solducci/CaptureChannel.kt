package com.gokugunz.solducci

import android.content.Context
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** One engine's end of the capture channel; see `CaptureBridge` in Dart. */
class CaptureChannel(context: Context, messenger: BinaryMessenger, private val isMain: Boolean) {
    private val context = context.applicationContext
    val channel = MethodChannel(messenger, "com.gokugunz.solducci/capture")

    init {
        if (isMain) {
            SessionBroker.mainStarting(channel)
            CaptureBubble.onChanged = { channel.invokeMethod("bubbleChanged", null) }
        }
        channel.setMethodCallHandler(::handle)
    }

    fun engineGone() {
        channel.setMethodCallHandler(null)
        SessionBroker.engineGone(this)
        if (isMain) {
            SessionBroker.mainGone(channel)
            CaptureBubble.onChanged = null
        }
    }

    /** Goes with the feedback on the app: nothing here identifies the device. */
    private fun appInfo() = mapOf(
        "version" to runCatching {
            context.packageManager.getPackageInfo(context.packageName, 0).versionName
        }.getOrNull(),
        "package" to context.packageName,
        "device" to "${Build.MANUFACTURER} ${Build.MODEL}",
        "system" to "Android ${Build.VERSION.RELEASE}",
    )

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "acquire" -> {
                val maxWait = (call.arguments as Number).toLong()
                return SessionBroker.acquire(this, maxWait) { result.success(it) }
            }
            "mainSession" ->
                return SessionBroker.mainSession(call.arguments == true) { result.success(it) }
            "isCurrent" -> return result.success(SessionBroker.isCurrent(call.arguments as Int))
            "captureStarted" -> return result.success(CaptureEngineHost.onStarted())
            "bubbleAnchor" -> return CaptureEngineHost.bubbleAnchor { result.success(it) }
            "bubbleTaken" -> CaptureEngineHost.setBubbleTaken(true)
            "moveBubble" -> {
                CaptureBubble.savePosition(context, CaptureBubble.Position(
                    onRight = call.argument<Boolean>("onRight") == true,
                    height = call.argument<Double>("height")!!.toFloat(),
                ))
                BubbleService.current?.dock()
            }
            "bubbleState" -> return result.success(CaptureBubble.state(context))
            "setBubbleEnabled" -> CaptureBubble.setEnabled(context, call.arguments == true)
            "appInfo" -> return result.success(appInfo())
            "openOverlaySettings" -> CaptureBubble.openPermissionSettings(context)
            "openAppInfo" -> CaptureBubble.openAppInfo(context)
            "release" -> SessionBroker.release(call.arguments as Int)
            "mainReady" -> SessionBroker.mainReady(channel)
            "mainUnavailable" -> SessionBroker.mainGone(channel)
            "signedOut" -> CaptureEngineHost.destroy()
            "resumePending" -> CaptureEngineHost.ensure(context)
            "setBusy" -> CaptureEngineHost.setBusy(call.arguments == true)
            "close" -> CaptureEngineHost.close()
            "openApp" -> CaptureEngineHost.leaveTo(MainActivity.openIntent(context))
            "openEntity" ->
                // An id, or a map with one of the entity's items too
                CaptureEngineHost.leaveTo((call.arguments as? Map<*, *>).let {
                    if (it == null) MainActivity.openIntent(context, call.arguments as? String)
                    else MainActivity.openIntent(
                        context,
                        it["id"] as? String,
                        it["item_kind"] as? String,
                        it["item_id"] as? String,
                    )
                })
            "openCaptured" -> MainActivity.openCapturedIntent(
                context,
                call.argument<String>("kind"),
                call.argument<String>("id"),
            )?.let { CaptureEngineHost.leaveTo(it) }
            "seedsChanged" -> SessionBroker.notifySeedsChanged(call.arguments as? String)
            else -> return result.notImplemented()
        }
        result.success(null)
    }
}
