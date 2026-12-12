package org.openclock.openclock

import android.Manifest
import android.app.*
import android.content.*
import android.content.pm.PackageManager
import android.media.*
import android.net.Uri
import android.os.*
import android.provider.Settings
import android.view.Gravity
import android.view.WindowManager
import android.widget.*
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.util.Calendar

internal object AlarmTools {
    private var notificationRequest: MethodChannel.Result? = null
    fun permissionResult(code: Int, grants: IntArray) {
        if (code != 715) return
        notificationRequest?.success(grants.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        notificationRequest = null
    }
    const val CHANNEL = "clock_phase_alarms"
    fun store(c: Context) = c.getSharedPreferences("alarm_tools", Context.MODE_PRIVATE)
    fun manager(c: Context) = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
    fun action(c: Context, id: String, name: String): PendingIntent {
        val intent = Intent(c, AlarmReceiver::class.java).setAction(name)
            .setData(Uri.Builder().scheme("clockphase").authority("alarm").appendPath(id).build())
        return PendingIntent.getBroadcast(c, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }
    fun next(alarm: JSONObject): Long {
        val now = System.currentTimeMillis()
        val days = alarm.optJSONArray("days")
        val date = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, alarm.getInt("hour"))
            set(Calendar.MINUTE, alarm.getInt("minute"))
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        repeat(8) {
            val weekday = (date.get(Calendar.DAY_OF_WEEK) + 5) % 7 + 1
            if (date.timeInMillis > now && (days == null || days.length() == 0 ||
                    (0 until days.length()).any { days.getInt(it) == weekday })) return date.timeInMillis
            date.add(Calendar.DATE, 1)
        }
        error("Invalid recurrence")
    }
    fun save(c: Context, item: JSONObject) {
        val id = item.getString("id")
        val pending = action(c, id, "fire")
        val at = item.getLong("at")
        if (item.optBoolean("enabled", true)) {
            val open = PendingIntent.getActivity(c, 0, Intent(c, MainActivity::class.java),
                PendingIntent.FLAG_IMMUTABLE)
            manager(c).setAlarmClock(AlarmManager.AlarmClockInfo(at, open), pending)
        } else manager(c).cancel(pending)
        store(c).edit().putString(id, item.toString()).apply()
    }
    fun remove(c: Context, id: String) {
        manager(c).cancel(action(c, id, "fire"))
        store(c).edit().remove(id).apply()
    }
    fun setup(activity: Activity, channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "standbySchedule" -> {
                        val minute = call.arguments as Int
                        if (minute < 0) remove(activity, "scheduled-standby")
                        else {
                            if (Build.VERSION.SDK_INT >= 31 && !manager(activity).canScheduleExactAlarms()) {
                                activity.startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.parse("package:" + activity.packageName)))
                                result.success(false)
                                return@setMethodCallHandler
                            }
                            val item = JSONObject().put("id", "scheduled-standby").put("kind", "standby")
                                .put("hour", minute / 60).put("minute", minute % 60)
                            save(activity, item.put("at", next(item)))
                        }
                        result.success(true)
                    }
                    "list" -> result.success(store(activity).all.values.filterIsInstance<String>())
                    "ready" -> {
                        if (Build.VERSION.SDK_INT >= 33 && activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                            notificationRequest = result
                            activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 715)
                        } else if (Build.VERSION.SDK_INT >= 31 && !manager(activity).canScheduleExactAlarms()) {
                            activity.startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.parse("package:" + activity.packageName)))
                            result.success(false)
                        } else result.success(true)
                    }
                    "save" -> {
                        val item = JSONObject(call.arguments as String)
                        if (item.optString("kind") == "alarm") item.put("at", next(item))
                        save(activity, item)
                        result.success(item.toString())
                    }
                    "remove" -> { remove(activity, call.arguments as String); result.success(null) }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) { result.error("alarm", e.localizedMessage, null) }
        }
    }
}

class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, intent: Intent) {
        val id = intent.data?.lastPathSegment
        if (id == null) {
            for (raw in AlarmTools.store(c).all.values.filterIsInstance<String>()) {
                val item = JSONObject(raw)
                if (!item.optBoolean("enabled", true)) continue
                if (item.optString("kind") in listOf("alarm", "standby") && !item.optBoolean("snoozed"))
                    item.put("at", AlarmTools.next(item))
                else if (item.getLong("at") < System.currentTimeMillis())
                    item.put("at", System.currentTimeMillis() + 1000)
                try { AlarmTools.save(c, item) } catch (_: SecurityException) { }
            }
            return
        }
        if (intent.action != "fire") {
            if (intent.action == "snooze") {
                val raw = AlarmTools.store(c).getString(id, null) ?: return
                val copy = JSONObject(raw).put("id", id.removeSuffix("-snooze") + "-snooze")
                    .put("kind", "snooze").put("enabled", true).put("snoozed", true)
                    .put("at", System.currentTimeMillis() + 300000)
                AlarmTools.save(c, copy)
            }
            c.stopService(Intent(c, AlarmSound::class.java))
            c.sendBroadcast(Intent("org.openclock.RING_CLOSED").setPackage(c.packageName))
            return
        }
        val raw = AlarmTools.store(c).getString(id, null) ?: return
        val item = JSONObject(raw)
        if (!item.optBoolean("enabled", true)) return
        if (item.optString("kind") == "standby") {
            AlarmTools.save(c, item.put("at", AlarmTools.next(item)))
            c.startActivity(Intent(c, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                .putExtra(EXTRA_OPEN_DOCK, true))
            return
        }
        if (item.optString("kind") == "alarm" && (item.optJSONArray("days")?.length() ?: 0) > 0) {
            AlarmTools.save(c, item.put("at", AlarmTools.next(item)))
        } else AlarmTools.save(c, item.put("enabled", false))
        if (item.optString("kind") == "sleep") {
            val audio = c.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            for (state in listOf(0, 1)) audio.dispatchMediaKeyEvent(android.view.KeyEvent(state, android.view.KeyEvent.KEYCODE_MEDIA_PAUSE))
            return
        }
        val service = Intent(c, AlarmSound::class.java).putExtra("item", raw)
        if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(service) else c.startService(service)
    }
}

class AlarmSound : Service() {
    private var player: MediaPlayer? = null
    private val handler = Handler(Looper.getMainLooper())
    override fun onBind(intent: Intent?) = null
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val item = JSONObject(intent?.getStringExtra("item") ?: return START_NOT_STICKY)
        val id = item.getString("id")
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) manager.createNotificationChannel(
            NotificationChannel(AlarmTools.CHANNEL, "Ringing alarms", NotificationManager.IMPORTANCE_HIGH)
                .apply { setSound(null, null) })
        val display = PendingIntent.getActivity(this, id.hashCode(), Intent(this, RingScreen::class.java)
            .putExtra("item", item.toString()), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, AlarmTools.CHANNEL) else Notification.Builder(this)
        val notification = builder.setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle(item.getString("label")).setContentText("Tap to open alarm controls")
            .setContentIntent(display).setFullScreenIntent(display, true).setPriority(Notification.PRIORITY_MAX)
            .setCategory(Notification.CATEGORY_ALARM).setOngoing(true)
            .addAction(0, "Snooze 5 min", AlarmTools.action(this, id, "snooze"))
            .addAction(0, "Dismiss", AlarmTools.action(this, id, "dismiss")).build()
        startForeground(715, notification)
        handler.removeCallbacksAndMessages(null)
        player?.release()
        player = null
        val defaultSound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
        for (uri in listOf(item.optString("sound").takeIf { it.isNotBlank() }?.let(Uri::parse), defaultSound,
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)).filterNotNull()) {
            val p = MediaPlayer()
            try {
                p.setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build())
                p.setDataSource(this, uri)
                p.isLooping = true
                p.prepare()
                val ramp = item.optBoolean("ramp", true)
                if (ramp) p.setVolume(0.05f, 0.05f)
                p.start()
                player = p
                if (ramp) for (step in 1..30) handler.postDelayed({
                    p.setVolume(step / 30f, step / 30f)
                }, step * 1000L)
                break
            } catch (_: Exception) { p.release() }
        }
        handler.postDelayed({ stopSelf() }, 600000)
        return START_NOT_STICKY
    }
    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        player?.release()
        sendBroadcast(Intent("org.openclock.RING_CLOSED").setPackage(packageName))
        super.onDestroy()
    }
}

class RingScreen : Activity() {
    private val handler = Handler(Looper.getMainLooper())
    private val close = object : BroadcastReceiver() {
        override fun onReceive(c: Context, intent: Intent) = finish()
    }
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val item = JSONObject(intent.getStringExtra("item") ?: run { finish(); return })
        window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        val box = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER; setPadding(32,32,32,32); setBackgroundColor(0xff171820.toInt()) }
        box.addView(TextView(this).apply { text = item.getString("label"); textSize = 34f; setTextColor(-1); gravity = Gravity.CENTER })
        for ((action, title) in listOf("snooze" to "Snooze 5 minutes", "dismiss" to "Dismiss alarm")) {
            box.addView(Button(this).apply { text = title; setOnClickListener {
                AlarmTools.action(this@RingScreen, item.getString("id"), action).send()
                finish()
            } })
        }
        setContentView(box)
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(close, IntentFilter("org.openclock.RING_CLOSED"), RECEIVER_NOT_EXPORTED)
        else registerReceiver(close, IntentFilter("org.openclock.RING_CLOSED"))
        if (item.optBoolean("light")) for (step in 0..60) handler.postDelayed({
            val f = step / 60f
            box.setBackgroundColor(android.graphics.Color.rgb(35 + (95*f).toInt(), 18 + (44*f).toInt(), 20))
            window.attributes = window.attributes.apply { screenBrightness = 0.05f + 0.95f*f }
        }, step * 1000L)
    }
    override fun onDestroy() { handler.removeCallbacksAndMessages(null); runCatching { unregisterReceiver(close) }; super.onDestroy() }
}
