package org.openclock.openclock

import android.app.ActivityManager
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Build
import android.provider.Settings
import java.util.Calendar

/**
 * Opens the dock when the phone starts charging during the user's window.
 *
 * ## Why this is a job and not a broadcast receiver
 *
 * The obvious implementation — a manifest `<receiver>` for
 * `ACTION_POWER_CONNECTED` — cannot work. Android 8 stopped delivering
 * implicit broadcasts to manifest-declared receivers, and the power broadcasts
 * are **not** on the exemption list. A receiver registered that way is never
 * called at all, on any device running Android 8 or later, which is to say all
 * of them.
 *
 * `JobScheduler` with a charging constraint is the migration path Android's
 * own documentation points at for exactly this case.
 *
 * ## Why it may still not open anything
 *
 * Firing is only half of it. Since Android 10 an app in the background cannot
 * start an activity, and the one exemption this app can hold is
 * `SYSTEM_ALERT_WINDOW` ("Display over other apps"), granted by hand. Without
 * it the job runs, decides correctly, and the system drops the launch. The
 * settings screen says so rather than leaving that silent.
 */
class DockJobService : android.app.job.JobService() {

    override fun onStartJob(params: JobParameters?): Boolean {
        DockScheduler.onFired(applicationContext) { startActivity(it) }
        // Everything above is synchronous, so no work outlives this call.
        return false
    }

    override fun onStopJob(params: JobParameters?): Boolean = false
}

/**
 * Re-arms the job after a reboot.
 *
 * `setPersisted` survives reboot on its own, but only for apps holding
 * RECEIVE_BOOT_COMPLETED — and being explicit costs one small class and
 * removes the doubt. Unlike the power broadcasts, `ACTION_BOOT_COMPLETED`
 * *is* on the implicit-broadcast exemption list, so this one genuinely fires.
 */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        DockScheduler.schedule(context.applicationContext)
    }
}

/** Set on the launch intent when the dock should open straight away. */
const val EXTRA_OPEN_DOCK = "org.openclock.OPEN_DOCK"

/**
 * Arms the charging job, and decides what to do each time it fires.
 *
 * ## The loop this is built to avoid
 *
 * A job constrained on `setRequiresCharging(true)` is *already satisfied* while
 * the cable is in. Re-arming one from inside its own callback — which is the
 * obvious way to make a one-shot constraint repeat — therefore schedules a job
 * that is instantly runnable again. It fires, opens the dock, re-arms, and
 * fires again, for as long as the phone stays plugged in. From the outside
 * that looks like an app that cannot be closed: every attempt to leave is
 * undone a few seconds later by the next firing.
 *
 * So the job exists in two shapes under one id, and which one is armed depends
 * on what the last firing found:
 *
 *  - **armed** — `setRequiresCharging(true)`, no delay. Fires the moment a
 *    cable goes in, which is the responsiveness the feature is for.
 *  - **watching** — no charging constraint, a growing delay. Its only purpose
 *    is to eventually notice that charging *stopped* so the armed shape can be
 *    put back. It never opens anything.
 *
 * Between them sits a latch: the dock opens once per charge session, not once
 * per firing. The app clears the latch the moment it sees the charger removed,
 * so the watcher's slow backoff is a fallback for when the app is not running,
 * not the normal path.
 */
object DockScheduler {

    private const val JOB_ID = 4181

    // shared_preferences namespaces everything it writes with `flutter.`, so
    // these are the Dart-side keys in SettingsStore with that prefix.
    private const val PREFS = "FlutterSharedPreferences"
    private const val KEY_ENABLED = "flutter.dock_on_charge"
    private const val KEY_DELAY = "flutter.dock_delay_minutes"
    private const val KEY_START = "flutter.dock_start_hour"
    private const val KEY_END = "flutter.dock_end_hour"

    /**
     * Native-only state, deliberately in its own file.
     *
     * Writing into `FlutterSharedPreferences` from here would put keys into a
     * store the Dart side caches in memory and rewrites wholesale, so the two
     * would race over a value neither knows the other owns.
     */
    private const val STATE_PREFS = "openclock_dock_state"
    private const val KEY_LATCHED = "session_latched"
    private const val KEY_BACKOFF = "watch_backoff_ms"
    private const val KEY_CHARGE_SINCE = "charge_started_at"

    private const val MAX_DELAY_MIN = 120

    private const val DEFAULT_START = 21
    private const val DEFAULT_END = 8

    /** First watcher delay, and the ceiling it doubles towards. */
    private const val WATCH_MIN_MS = 10L * 60 * 1000
    private const val WATCH_MAX_MS = 2L * 60 * 60 * 1000

    /**
     * Brings the schedule in line with the settings and the current power
     * state. Called from Dart on launch, whenever the dock settings change,
     * and when the app notices the charger has been removed.
     */
    fun schedule(context: Context) {
        val scheduler = context.getSystemService(JobScheduler::class.java) ?: return

        if (!isEnabled(context)) {
            scheduler.cancel(JOB_ID)
            setLatched(context, false)
            setChargeStartedAt(context, 0L)
            return
        }

        if (!isCharging(context)) {
            // The charger is out: this session is over, so the next cable
            // connection is allowed to open the dock again — and starts the
            // wait from scratch rather than inheriting the last session's.
            setLatched(context, false)
            setChargeStartedAt(context, 0L)
            armForCharging(context)
        } else if (isLatched(context)) {
            armWatcher(context)
        } else {
            armForCharging(context)
        }
    }

    /**
     * Decides what a firing means. See the class comment for the two shapes.
     *
     * [launch] is passed in rather than called directly because only a
     * [android.content.Context] with an activity-start exemption may open one,
     * and the caller is the service that holds it.
     */
    fun onFired(context: Context, launch: (Intent) -> Unit) {
        if (!isEnabled(context)) {
            context.getSystemService(JobScheduler::class.java)?.cancel(JOB_ID)
            return
        }

        if (!isCharging(context)) {
            setLatched(context, false)
            setChargeStartedAt(context, 0L)
            resetBackoff(context)
            armForCharging(context)
            return
        }

        // Charging from here down, so the next firing must be a watcher —
        // arming the charging shape again is the loop this class exists to
        // avoid.
        if (isLatched(context)) {
            armWatcher(context)
            return
        }

        // First firing of this charge session: note when it began, so the wait
        // below is measured from the cable going in rather than from whenever
        // the job happened to be scheduled.
        val now = android.os.SystemClock.elapsedRealtime()
        if (chargeStartedAt(context) == 0L) setChargeStartedAt(context, now)

        // Still inside the user's wait. Come back when it is up, and leave the
        // session unlatched so that firing is allowed to open the dock.
        val remaining =
            delayMinutes(context) * 60L * 1000L - (now - chargeStartedAt(context))
        if (remaining > 0) {
            armCountdown(context, remaining)
            return
        }

        // Outside the window, or not permitted to start anything: not this
        // session's moment, but it may become so while the cable is still in —
        // plugging in at eight for a window that opens at nine. Left unlatched
        // on purpose so a later watcher firing can still open it.
        if (!inWindow(currentHour(), startHour(context), endHour(context)) ||
            !canStartFromBackground(context)
        ) {
            armWatcher(context)
            return
        }

        // Already on screen. Nothing to open, but this session has had its
        // chance — otherwise leaving the app would let the next firing drag
        // the user back into the dock.
        if (!isAppInForeground(context)) {
            launch(
                Intent(context, MainActivity::class.java).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    // Reuses the existing instance instead of stacking a second
                    // one. FLAG_ACTIVITY_REORDER_TO_FRONT used to be here, which
                    // is what yanked the task in front of whatever the user had
                    // moved on to.
                    addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    putExtra(EXTRA_OPEN_DOCK, true)
                }
            )
        }
        setLatched(context, true)
        armWatcher(context)
    }

    // ── the two shapes ──────────────────────────────────────────────────────

    private fun armForCharging(context: Context) {
        submit(context) { it.setRequiresCharging(true) }
        resetBackoff(context)
    }

    /**
     * Waits out the rest of the user's delay before opening anything.
     *
     * Deliberately *not* a minimum latency on the charging job itself. A job's
     * latency is measured from when it was scheduled, not from when its
     * constraints were finally met, so a job armed at breakfast with a ten
     * minute delay is already overdue by the time a cable goes in that evening
     * — it would fire instantly, which is the behaviour the delay exists to
     * prevent. Counting from the charge-start stamp this class records is the
     * only way to mean "ten minutes after you plugged it in".
     */
    private fun armCountdown(context: Context, remainingMs: Long) {
        submit(context) {
            it.setRequiresCharging(true)
            it.setMinimumLatency(remainingMs)
            // Without a deadline a latency job can be deferred well past its
            // time by Doze. An hour of slack keeps it honest without fighting
            // the scheduler.
            it.setOverrideDeadline(remainingMs + 60L * 60 * 1000)
        }
    }

    /** How long the cable has to stay in first. Zero means immediately. */
    private fun delayMinutes(context: Context): Int =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getLong(KEY_DELAY, 0L).toInt().coerceIn(0, MAX_DELAY_MIN)

    /**
     * When the current charge session began, as elapsed-realtime millis, or 0
     * when there is no session. Stamped on the first firing that sees a cable
     * and cleared the moment one is gone.
     */
    private fun chargeStartedAt(context: Context): Long =
        context.getSharedPreferences(STATE_PREFS, Context.MODE_PRIVATE)
            .getLong(KEY_CHARGE_SINCE, 0L)

    private fun setChargeStartedAt(context: Context, value: Long) {
        context.getSharedPreferences(STATE_PREFS, Context.MODE_PRIVATE)
            .edit().putLong(KEY_CHARGE_SINCE, value).apply()
    }

    private fun armWatcher(context: Context) {
        val delay = backoff(context)
        submit(context) { it.setMinimumLatency(delay) }
        // Doubling towards the cap: a charge session runs for hours, and all
        // this has to do is notice it ended before the next one begins.
        setBackoff(context, (delay * 2).coerceAtMost(WATCH_MAX_MS))
    }

    private fun submit(context: Context, configure: (JobInfo.Builder) -> Unit) {
        val scheduler = context.getSystemService(JobScheduler::class.java) ?: return
        val component = ComponentName(context, DockJobService::class.java)

        fun build(persisted: Boolean) = JobInfo.Builder(JOB_ID, component)
            .also(configure)
            .setPersisted(persisted)
            .build()

        try {
            scheduler.schedule(build(true))
        } catch (_: IllegalArgumentException) {
            // setPersisted needs RECEIVE_BOOT_COMPLETED; if the manifest ever
            // loses it, fall back to a job that simply does not survive reboot
            // rather than crashing on launch.
            scheduler.schedule(build(false))
        }
    }

    // ── state ───────────────────────────────────────────────────────────────

    private fun state(context: Context) =
        context.getSharedPreferences(STATE_PREFS, Context.MODE_PRIVATE)

    private fun isLatched(context: Context) =
        state(context).getBoolean(KEY_LATCHED, false)

    private fun setLatched(context: Context, value: Boolean) =
        state(context).edit().putBoolean(KEY_LATCHED, value).apply()

    private fun backoff(context: Context) =
        state(context).getLong(KEY_BACKOFF, WATCH_MIN_MS)
            .coerceIn(WATCH_MIN_MS, WATCH_MAX_MS)

    private fun setBackoff(context: Context, value: Long) =
        state(context).edit().putLong(KEY_BACKOFF, value).apply()

    private fun resetBackoff(context: Context) =
        state(context).edit().putLong(KEY_BACKOFF, WATCH_MIN_MS).apply()

    // ── the world ───────────────────────────────────────────────────────────

    fun isEnabled(context: Context): Boolean =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getBoolean(KEY_ENABLED, false)

    /**
     * Reads the battery's own view of whether a charger is attached.
     *
     * A null receiver against the sticky `ACTION_BATTERY_CHANGED` is a direct
     * read of the last broadcast rather than a registration, so it returns
     * immediately, needs no permission, and none of the background-broadcast
     * restrictions apply to it.
     */
    private fun isCharging(context: Context): Boolean {
        val battery = context.registerReceiver(
            null,
            IntentFilter(Intent.ACTION_BATTERY_CHANGED)
        ) ?: return false

        return when (battery.getIntExtra(BatteryManager.EXTRA_STATUS, -1)) {
            BatteryManager.BATTERY_STATUS_CHARGING,
            BatteryManager.BATTERY_STATUS_FULL -> true
            else -> false
        }
    }

    /**
     * Whether the app is already on screen.
     *
     * The job runs in the app's own process, so its memory state is the
     * answer. A process that is only running this job sits at
     * `IMPORTANCE_FOREGROUND_SERVICE` or lower priority, which is above the
     * `IMPORTANCE_FOREGROUND` an activity in front reports — so the comparison
     * distinguishes the two rather than always seeing itself.
     */
    private fun isAppInForeground(context: Context): Boolean {
        context.getSystemService(ActivityManager::class.java) ?: return false
        val info = ActivityManager.RunningAppProcessInfo()
        ActivityManager.getMyMemoryState(info)
        return info.importance <= ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND
    }

    private fun currentHour(): Int = Calendar.getInstance().get(Calendar.HOUR_OF_DAY)

    private fun startHour(context: Context): Int =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            // Longs, because shared_preferences stores a Dart int as a long.
            .getLong(KEY_START, DEFAULT_START.toLong()).toInt()

    private fun endHour(context: Context): Int =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getLong(KEY_END, DEFAULT_END.toLong()).toInt()

    /** Whether the dock should open at this moment. Read by the settings UI. */
    fun shouldOpenNow(context: Context): Boolean =
        isEnabled(context) &&
            inWindow(currentHour(), startHour(context), endHour(context)) &&
            canStartFromBackground(context)

    /**
     * Whether [hour] falls in the window, which normally wraps past midnight —
     * 9pm to 8am is the point of the feature, so a plain range check is wrong
     * for the common case. Mirrors `AppSettings.shouldDockAt`.
     */
    fun inWindow(hour: Int, start: Int, end: Int): Boolean = when {
        start == end -> true
        start < end -> hour in start until end
        else -> hour >= start || hour < end
    }

    fun canStartFromBackground(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            Settings.canDrawOverlays(context)
}
