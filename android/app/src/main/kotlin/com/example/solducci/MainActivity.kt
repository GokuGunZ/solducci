package com.gokugunz.solducci

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity: FlutterActivity() {
    private val CHANNEL = "com.gokugunz.solducci/intent"
    private var initialFilePath: String? = null
    private var alarmChannel: AlarmChannel? = null
    private var calendarChannel: CalendarChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleIntent(intent, true)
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

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        alarmChannel?.dispose()
        alarmChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleIntent(intent, false)
    }

    private fun handleIntent(intent: Intent?, isInitial: Boolean) {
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
        
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "getInitialFile") {
                result.success(initialFilePath)
                initialFilePath = null // consume it
            } else {
                result.notImplemented()
            }
        }
    }
}
