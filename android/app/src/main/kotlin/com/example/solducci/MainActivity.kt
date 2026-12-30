package com.gokugunz.solducci

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.UUID

class MainActivity: FlutterActivity() {
    private val CHANNEL = "com.gokugunz.solducci/intent"
    private var initialFilePath: String? = null
    private var alarmChannel: AlarmChannel? = null
    private var calendarChannel: CalendarChannel? = null
    /** An id, or a map with one of its items too. */
    private var initialEntity: Any? = null
    private var initialCaptured: Map<String, String>? = null
    private var captureChannel: CaptureChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleIntent(intent, true)
        publishCaptureShortcut()
        // In case the system or the user had stopped the app
        CaptureBubble.sync(this)
    }

    // Visible, even beside another app on a split screen: the bubble is not needed.
    override fun onStart() {
        super.onStart()
        if (CaptureBubble.isSupported) BubbleService.setAppVisible(true)
    }

    override fun onStop() {
        super.onStop()
        // Rotating or folding stops the activity only to start it again at once.
        if (CaptureBubble.isSupported && !isChangingConfigurations) {
            BubbleService.setAppVisible(false)
        }
    }

    override fun onResume() {
        super.onResume()
        // An alarm is ringing: opening the app leads straight to its page, so
        // it can always be stopped even if the notification never showed up.
        if (AlarmRingService.ringing != null) {
            try {
                startActivity(AlarmRingService.alarmScreenIntent(this))
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleIntent(intent, false)
    }

    private fun handleIntent(intent: Intent?, isInitial: Boolean) {
        if (intent?.action == ACTION_OPEN_ENTITY) {
            // This activity is exported: accept nothing but an id.
            val entityId = uuid(intent.getStringExtra(EXTRA_ENTITY_ID)) ?: return
            val itemKind = intent.getStringExtra(EXTRA_ITEM_KIND)?.takeIf { it in ITEM_KINDS }
            val itemId = uuid(intent.getStringExtra(EXTRA_ITEM_ID))
            val entity: Any = if (itemKind == null || itemId == null) entityId
                else mapOf("id" to entityId, "item_kind" to itemKind, "item_id" to itemId)
            if (isInitial) {
                initialEntity = entity
            } else {
                flutterEngine?.dartExecutor?.binaryMessenger?.let {
                    MethodChannel(it, CHANNEL).invokeMethod("openEntity", entity)
                }
            }
        }
        if (intent?.action == ACTION_OPEN_CAPTURED) {
            // As above: a kind of the list and an id made as its own are
            val captured = captured(
                intent.getStringExtra(EXTRA_KIND),
                intent.getStringExtra(EXTRA_CAPTURED_ID),
            ) ?: return
            if (isInitial) {
                initialCaptured = captured
            } else {
                flutterEngine?.dartExecutor?.binaryMessenger?.let {
                    MethodChannel(it, CHANNEL).invokeMethod("openCaptured", captured)
                }
            }
        }
        if (intent?.action == Intent.ACTION_VIEW) {
            intent.data?.let { uri ->
                val filePath = copyUriToCache(uri)
                if (isInitial) {
                    initialFilePath = filePath
                } else {
                    flutterEngine?.dartExecutor?.binaryMessenger?.let {
                        MethodChannel(it, CHANNEL).invokeMethod("onNewFile", filePath)
                    }
                }
            }
        }
    }

    /** "Cattura un seme", in the menu shown by long-pressing the app icon. */
    private fun publishCaptureShortcut() {
        val shortcut = ShortcutInfoCompat.Builder(this, "capture_seed")
            .setShortLabel(getString(R.string.capture_shortcut))
            .setIcon(IconCompat.createWithResource(this, R.drawable.ic_capture_seed))
            .setIntent(Intent(this, CaptureActivity::class.java).setAction(Intent.ACTION_VIEW))
            .build()
        runCatching { ShortcutManagerCompat.pushDynamicShortcut(this, shortcut) }
    }

    private fun copyUriToCache(uri: Uri): String? {
        try {
            val inputStream = contentResolver.openInputStream(uri) ?: return null
            // We can try to extract original name from content resolver, but for simplicity we generate a name
            val fileName = "imported_${System.currentTimeMillis()}.md"
            val file = File(cacheDir, fileName)
            val outputStream = FileOutputStream(file)
            inputStream.copyTo(outputStream)
            inputStream.close()
            outputStream.close()
            return file.absolutePath
        } catch (e: Exception) {
            e.printStackTrace()
            return null
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (alarmChannel?.onActivityResult(requestCode, resultCode, data) == true) return
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<String>, grantResults: IntArray,
    ) {
        if (calendarChannel?.onPermissionResult(requestCode) == true) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        alarmChannel = AlarmChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        calendarChannel = CalendarChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        captureChannel =
            CaptureChannel(this, flutterEngine.dartExecutor.binaryMessenger, isMain = true)
        
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "getInitialFile") {
                result.success(initialFilePath)
                initialFilePath = null // consume it
            } else if (call.method == "getInitialEntity") {
                result.success(initialEntity)
                initialEntity = null
            } else if (call.method == "getInitialCaptured") {
                result.success(initialCaptured)
                initialCaptured = null
            } else if (call.method == "shareText") {
                val send = Intent(Intent.ACTION_SEND)
                    .setType("text/plain")
                    .putExtra(Intent.EXTRA_TEXT, call.arguments as String)
                startActivity(Intent.createChooser(send, null))
                result.success(null)
            } else if (call.method == "restartApp") {
                startActivity(
                    Intent(this, MainActivity::class.java)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
                )
                Runtime.getRuntime().exit(0)
            } else {
                result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        alarmChannel?.dispose()
        alarmChannel = null
        captureChannel?.engineGone()
        captureChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    companion object {
        private const val ACTION_OPEN_ENTITY = "com.gokugunz.solducci.OPEN_ENTITY"
        private const val EXTRA_ENTITY_ID = "entityId"
        private const val EXTRA_ITEM_KIND = "itemKind"
        private const val EXTRA_ITEM_ID = "itemId"

        /** The lists of an entity that can be opened on one of their items. */
        private val ITEM_KINDS = setOf("questions", "decisions", "tasks", "sources")
        private const val ACTION_OPEN_CAPTURED = "com.gokugunz.solducci.OPEN_CAPTURED"
        private const val EXTRA_KIND = "kind"
        private const val EXTRA_CAPTURED_ID = "capturedId"

        /** What the capture can open: the kinds with a page of their own. */
        private val OPENABLE_KINDS = setOf("resource", "task", "note", "event", "expense")

        private fun uuid(id: String?): String? =
            id?.let { runCatching { UUID.fromString(it).toString() }.getOrNull() }

        private fun captured(kind: String?, id: String?): Map<String, String>? {
            if (kind == null || id == null || kind !in OPENABLE_KINDS) return null
            val valid = when (kind) {
                "expense" -> id.toLongOrNull()?.takeIf { it > 0 }?.toString()
                else -> uuid(id)
            }
            return if (valid == null) null else mapOf("kind" to kind, "id" to valid)
        }

        /** Opens the app on something just captured; null if it is not one it can open. */
        fun openCapturedIntent(context: Context, kind: String?, id: String?): Intent? {
            val captured = captured(kind, id) ?: return null
            return openIntent(context).apply {
                action = ACTION_OPEN_CAPTURED
                putExtra(EXTRA_KIND, captured["kind"])
                putExtra(EXTRA_CAPTURED_ID, captured["id"])
            }
        }

        /** Opens the app, on the given entity if any, or on one of its items. */
        fun openIntent(
            context: Context,
            entityId: String? = null,
            itemKind: String? = null,
            itemId: String? = null,
        ): Intent =
            Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                .apply {
                    if (entityId != null) {
                        action = ACTION_OPEN_ENTITY
                        putExtra(EXTRA_ENTITY_ID, entityId)
                        putExtra(EXTRA_ITEM_KIND, itemKind)
                        putExtra(EXTRA_ITEM_ID, itemId)
                    }
                }
    }
}
