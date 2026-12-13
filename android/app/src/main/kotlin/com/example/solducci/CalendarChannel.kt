package com.gokugunz.solducci

import android.Manifest
import android.accounts.Account
import android.app.Activity
import android.content.ContentProviderOperation
import android.content.ContentResolver
import android.content.ContentUris
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.CalendarContract
import android.provider.CalendarContract.Calendars
import android.provider.CalendarContract.Events
import android.provider.CalendarContract.Instances
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone
import java.util.concurrent.Executors

/**
 * Dart <-> native bridge to the calendars of the phone. Every account synced by
 * Android (Google, Outlook/Exchange, Samsung, CalDAV apps...) is reachable here.
 */
class CalendarChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private val resolver = activity.applicationContext.contentResolver
    private var pendingPermission: MethodChannel.Result? = null

    init {
        MethodChannel(messenger, "com.gokugunz.solducci/calendar").setMethodCallHandler(::onCall)
    }

    private fun onCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "hasPermission" -> result.success(hasPermission())
            "requestPermission" -> requestPermission(result)
            "calendars" -> inBackground(result) { calendars() }
            "events" -> inBackground(result) { events(call) }
            "exported" -> inBackground(result) { exported(call) }
            "apply" -> inBackground(result) { apply(call) }
            "requestSync" -> inBackground(result) { requestSync() }
            "openEvent" -> open(result, Intent(Intent.ACTION_VIEW)
                .setData(ContentUris.withAppendedId(Events.CONTENT_URI, call.long("id")))
                .putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, call.long("begin"))
                .putExtra(CalendarContract.EXTRA_EVENT_END_TIME, call.long("end")))
            "openSettings" -> open(result, when (call.arguments as String) {
                "addAccount" -> Intent(Settings.ACTION_ADD_ACCOUNT)
                    .putExtra(Settings.EXTRA_AUTHORITIES, arrayOf(CalendarContract.AUTHORITY))
                else -> Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.parse("package:${activity.packageName}"),
                )
            })
            else -> result.notImplemented()
        }
    }

    /** Numbers arrive as Int or Long depending on their size. */
    private fun MethodCall.long(name: String) = argument<Number>(name)!!.toLong()

    private fun inBackground(result: MethodChannel.Result, work: () -> Any?) {
        worker.execute {
            try {
                val value = work()
                main.post { result.success(if (value == Unit) null else value) }
            } catch (e: Exception) {
                main.post { result.error("calendar_error", e.message, null) }
            }
        }
    }

    private fun open(result: MethodChannel.Result, intent: Intent) {
        try {
            activity.startActivity(intent)
            result.success(null)
        } catch (e: Exception) {
            result.error("calendar_error", e.message, null)
        }
    }

    // Permission

    private fun hasPermission() = Build.VERSION.SDK_INT < 23 || PERMISSIONS.all {
        activity.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED
    }

    private fun requestPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 23 || hasPermission()) {
            result.success(true)
            return
        }
        pendingPermission?.success(false)
        pendingPermission = result
        activity.requestPermissions(PERMISSIONS, REQUEST_CALENDAR)
    }

    /** Returns true when the result belonged to the calendar request. */
    fun onPermissionResult(requestCode: Int): Boolean {
        if (requestCode != REQUEST_CALENDAR) return false
        pendingPermission?.success(hasPermission())
        pendingPermission = null
        return true
    }

    // Reading

    private fun calendars(): List<Map<String, Any?>> {
        val rows = mutableListOf<Map<String, Any?>>()
        resolver.query(
            Calendars.CONTENT_URI,
            arrayOf(
                Calendars._ID, Calendars.CALENDAR_DISPLAY_NAME, Calendars.ACCOUNT_NAME,
                Calendars.ACCOUNT_TYPE, Calendars.CALENDAR_COLOR, Calendars.CALENDAR_ACCESS_LEVEL,
            ),
            null, null, "${Calendars.ACCOUNT_NAME}, ${Calendars.CALENDAR_DISPLAY_NAME}",
        )?.use { c ->
            while (c.moveToNext()) {
                rows += mapOf(
                    "id" to c.getLong(0), "name" to c.getString(1), "account" to c.getString(2),
                    "accountType" to c.getString(3), "color" to c.getInt(4),
                    "canWrite" to (c.getInt(5) >= Calendars.CAL_ACCESS_CONTRIBUTOR),
                )
            }
        } ?: throw IllegalStateException("Calendario del telefono non disponibile")
        return rows
    }

    private fun events(call: MethodCall): List<Map<String, Any?>> {
        val ids = call.argument<List<Number>>("calendarIds")!!.joinToString(",") { "${it.toLong()}" }
        val ownMarker = call.argument<String>("ownMarker")!!
        val uri = Instances.CONTENT_URI.buildUpon().let {
            ContentUris.appendId(it, call.long("from"))
            ContentUris.appendId(it, call.long("to"))
            it.build()
        }
        val rows = mutableListOf<Map<String, Any?>>()
        resolver.query(
            uri,
            arrayOf(
                Instances.EVENT_ID, Instances.TITLE, Instances.EVENT_LOCATION,
                Instances.CALENDAR_DISPLAY_NAME, Instances.DISPLAY_COLOR, Instances.BEGIN,
                Instances.END, Instances.ALL_DAY, Instances.DESCRIPTION,
            ),
            "${Instances.CALENDAR_ID} IN ($ids) AND " +
                "(${Instances.STATUS} IS NULL OR ${Instances.STATUS} != ${Events.STATUS_CANCELED})",
            null, "${Instances.BEGIN} ASC",
        )?.use { c ->
            while (c.moveToNext()) {
                // What Solducci wrote is already shown as its own item.
                if (c.getString(8)?.contains(ownMarker) == true) continue
                rows += mapOf(
                    "id" to c.getLong(0), "title" to c.getString(1), "location" to c.getString(2),
                    "calendarName" to c.getString(3), "color" to c.getInt(4),
                    "begin" to c.getLong(5), "end" to c.getLong(6), "allDay" to (c.getInt(7) == 1),
                )
            }
        }
        return rows
    }

    private fun exported(call: MethodCall): List<Map<String, Any?>> {
        val rows = mutableListOf<Map<String, Any?>>()
        resolver.query(
            Events.CONTENT_URI,
            arrayOf(Events._ID, Events.DESCRIPTION),
            // A single occurrence edited by the user is a row of its own with the
            // same description: it belongs to the user, not to the export.
            "${Events.CALENDAR_ID} = ? AND ${Events.DELETED} = 0 AND " +
                "${Events.ORIGINAL_ID} IS NULL AND ${Events.ORIGINAL_SYNC_ID} IS NULL AND " +
                "${Events.DESCRIPTION} LIKE ?",
            arrayOf("${call.long("calendarId")}", "%${call.argument<String>("marker")}%"),
            null,
        )?.use { c ->
            while (c.moveToNext()) {
                rows += mapOf("id" to c.getLong(0), "description" to c.getString(1))
            }
            // No cursor means "unknown", and must not look like "no event yet".
        } ?: throw IllegalStateException("Calendario del telefono non disponibile")
        return rows
    }

    // Writing

    private fun apply(call: MethodCall) {
        val calendarId = call.long("calendarId")
        val operations = ArrayList<ContentProviderOperation>()
        for (event in call.argument<List<Map<String, Any?>>>("inserts").orEmpty()) {
            operations += ContentProviderOperation.newInsert(Events.CONTENT_URI)
                .withValues(values(event).apply { put(Events.CALENDAR_ID, calendarId) }).build()
        }
        for (event in call.argument<List<Map<String, Any?>>>("updates").orEmpty()) {
            operations += ContentProviderOperation
                .newUpdate(eventUri(event["id"] as Number)).withValues(values(event)).build()
        }
        for (id in call.argument<List<Number>>("deletes").orEmpty()) {
            operations += ContentProviderOperation.newDelete(eventUri(id)).build()
        }
        // A binder transaction has a size limit.
        operations.chunked(50).forEach {
            resolver.applyBatch(CalendarContract.AUTHORITY, ArrayList(it))
        }
    }

    private fun eventUri(id: Number) =
        ContentUris.withAppendedId(Events.CONTENT_URI, id.toLong())

    private fun values(event: Map<String, Any?>) = ContentValues().apply {
        val begin = (event["begin"] as Number).toLong()
        val end = (event["end"] as Number).toLong()
        val allDay = event["allDay"] as Boolean
        val rrule = event["rrule"] as String?
        put(Events.TITLE, event["title"] as String)
        put(Events.EVENT_LOCATION, event["location"] as String)
        put(Events.DESCRIPTION, event["description"] as String)
        put(Events.DTSTART, begin)
        put(Events.ALL_DAY, if (allDay) 1 else 0)
        put(Events.EVENT_TIMEZONE, if (allDay) "UTC" else TimeZone.getDefault().id)
        // Recurring events want a duration, single ones an end.
        if (rrule == null) {
            put(Events.DTEND, end)
            putNull(Events.DURATION)
            putNull(Events.RRULE)
        } else {
            putNull(Events.DTEND)
            put(Events.DURATION, "PT${(end - begin) / 1000}S")
            put(Events.RRULE, rrule)
        }
    }

    private fun requestSync() {
        val accounts = mutableSetOf<Account>()
        resolver.query(
            Calendars.CONTENT_URI,
            arrayOf(Calendars.ACCOUNT_NAME, Calendars.ACCOUNT_TYPE), null, null, null,
        )?.use { c ->
            while (c.moveToNext()) {
                val name = c.getString(0)
                val type = c.getString(1)
                if (!name.isNullOrEmpty() && !type.isNullOrEmpty() &&
                    type != CalendarContract.ACCOUNT_TYPE_LOCAL) accounts += Account(name, type)
            }
        }
        val extras = Bundle().apply {
            putBoolean(ContentResolver.SYNC_EXTRAS_MANUAL, true)
            putBoolean(ContentResolver.SYNC_EXTRAS_EXPEDITED, true)
        }
        accounts.forEach {
            ContentResolver.requestSync(it, CalendarContract.AUTHORITY, extras)
        }
    }

    companion object {
        private const val REQUEST_CALENDAR = 4209
        private val PERMISSIONS =
            arrayOf(Manifest.permission.READ_CALENDAR, Manifest.permission.WRITE_CALENDAR)
    }
}
