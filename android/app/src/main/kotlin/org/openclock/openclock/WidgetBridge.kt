package org.openclock.openclock

import android.Manifest
import android.app.Activity
import android.app.KeyguardManager
import android.content.ContentUris
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.provider.CalendarContract.Instances
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone
import java.util.concurrent.Executors

internal class WidgetBridge(private val activity: Activity) {
    private companion object {
        const val CALENDAR_PERMISSION_REQUEST = 412
        val calendarQueries = Executors.newSingleThreadExecutor()
        val zones = TimeZone.getAvailableIDs().filter { "/" in it }.sorted()
        val zoneIds = zones.toHashSet()
    }

    private var permissionResult: MethodChannel.Result? = null

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "zones" -> result.success(zones)
            "offsets" -> {
                val time = call.argument<Number>("time")?.toLong() ?: System.currentTimeMillis()
                val ids = call.argument<List<String>>("zones").orEmpty()
                result.success(ids.map { id ->
                    if (id in zoneIds) TimeZone.getTimeZone(id).getOffset(time) else 0
                })
            }
            "requestCalendar" -> when {
                hasCalendarPermission() -> result.success(true)
                Build.VERSION.SDK_INT < Build.VERSION_CODES.M -> result.success(false)
                permissionResult != null -> result.error("busy", "Calendar prompt is open", null)
                else -> {
                    permissionResult = result
                    activity.requestPermissions(
                        arrayOf(Manifest.permission.READ_CALENDAR), CALENDAR_PERMISSION_REQUEST,
                    )
                }
            }
            "events" -> {
                val now = call.argument<Number>("now")?.toLong()
                val allDaySince = call.argument<Number>("allDaySince")?.toLong()
                val until = call.argument<Number>("until")?.toLong()
                if (now == null || allDaySince == null || until == null) {
                    result.error("range", "Missing calendar range", null)
                } else if (!canShowEvents()) {
                    result.success(null)
                } else {
                    calendarQueries.execute {
                        try {
                            val events = queryEvents(now, allDaySince, until)
                            activity.runOnUiThread {
                                result.success(if (canShowEvents()) events else null)
                            }
                        } catch (_: SecurityException) {
                            activity.runOnUiThread { result.success(null) }
                        } catch (_: RuntimeException) {
                            activity.runOnUiThread {
                                result.error("calendar", "Calendar data is unavailable", null)
                            }
                        }
                    }
                }
            }
            else -> result.notImplemented()
        }
    }

    fun onPermissionResult(requestCode: Int) {
        if (requestCode != CALENDAR_PERMISSION_REQUEST) return
        val result = permissionResult
        permissionResult = null
        result?.success(hasCalendarPermission())
    }

    private fun hasCalendarPermission(): Boolean =
        activity.checkCallingOrSelfPermission(Manifest.permission.READ_CALENDAR) ==
            PackageManager.PERMISSION_GRANTED

    private fun canShowEvents(): Boolean =
        hasCalendarPermission() &&
            !(activity.getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager).isKeyguardLocked

    private fun queryEvents(
        now: Long, allDaySince: Long, until: Long,
    ): List<Map<String, Any>> {
        val uri = Instances.CONTENT_URI.buildUpon().apply {
            ContentUris.appendId(this, minOf(now, allDaySince) - 1)
            ContentUris.appendId(this, until)
        }.build()
        val projection = arrayOf(Instances.TITLE, Instances.BEGIN, Instances.END, Instances.ALL_DAY)
        val events = mutableListOf<Map<String, Any>>()
        activity.contentResolver.query(
            uri, projection,
            "${Instances.VISIBLE} = 1 AND ${Instances.STATUS} != 2 AND " +
                "((${Instances.ALL_DAY} = 1 AND ${Instances.END} > ?) OR " +
                "(${Instances.ALL_DAY} = 0 AND (${Instances.END} > ? OR ${Instances.BEGIN} >= ?)))",
            arrayOf(allDaySince.toString(), now.toString(), now.toString()),
            "${Instances.BEGIN} ASC",
        )?.use { cursor ->
            while (events.size < 12 && cursor.moveToNext()) {
                events.add(mapOf(
                    "title" to (cursor.getString(0)?.takeIf { it.isNotBlank() } ?: "Untitled event"),
                    "start" to cursor.getLong(1),
                    "end" to cursor.getLong(2),
                    "allDay" to (cursor.getInt(3) != 0),
                ))
            }
        }
        return events
    }
}
