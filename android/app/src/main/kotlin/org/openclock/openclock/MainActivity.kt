package org.openclock.openclock

import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.content.pm.ActivityInfo
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Hosts the Flutter UI and exposes the things the framework cannot do itself:
 * choose the display refresh rate, and put the clock in front of the keyguard.
 *
 * An ambient clock repaints once a minute, but the panel keeps scanning at
 * whatever rate the system picked — often 120 Hz — and that scanning costs
 * power whether or not the image changed. Requesting a low rate is one of the
 * few remaining levers after the render pipeline is already idle.
 *
 * The lockscreen side is the other half of the nightstand use case: a phone set
 * down for the night is a *locked* phone, and a clock the user has to unlock to
 * see is not a nightstand clock. See [applyShowWhenLocked].
 */
class MainActivity : FlutterActivity() {

    private companion object {
        const val CHANNEL = "org.openclock/display"
        const val LOCKSCREEN_CHANNEL = "org.openclock/lockscreen"
        const val MEDIA_EVENTS = "org.openclock/media_events"

        // shared_preferences namespaces everything it writes with `flutter.`,
        // so this is the Dart-side key in SettingsStore with that prefix.
        const val PREFS = "FlutterSharedPreferences"
        const val KEY_SHOW_OVER_LOCKSCREEN = "flutter.show_over_lockscreen"
    }

    private var media: MediaBridge? = null
    private val widgets = WidgetBridge(this)

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        widgets.onPermissionResult(requestCode)
        AlarmTools.permissionResult(requestCode, grantResults)
    }

    /**
     * Whether this launch came from a charger being connected.
     *
     * Held rather than acted on immediately: the Dart side asks for it once the
     * UI is up, so the dock opens as a normal navigation rather than as a
     * screen that appears before the app has finished starting.
     */
    private var pendingDockLaunch = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        pendingDockLaunch = consumeDockExtra(intent)

        // Read natively rather than waiting to be told from Dart.
        //
        // The manifest declares showWhenLocked so that a charger firing at 2am
        // can put the clock in front of the keyguard before the engine has even
        // started. That declaration is unconditional, so the user's actual
        // answer has to be applied at the earliest possible moment — here,
        // before the first frame. Left to the Dart side, someone who turned the
        // feature off would still see their clock flash over their lock screen
        // on every launch.
        applyShowWhenLocked(showOverLockscreenSetting())
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        // singleTop, so a second charge event while the app is already open
        // arrives here instead of through onCreate.
        setIntent(intent)
        if (consumeDockExtra(intent)) pendingDockLaunch = true
    }

    /**
     * Reads the flag and strips it from the intent.
     *
     * The activity keeps its launch intent, and the system replays it whenever
     * the activity is recreated — after a process death, say. Left in place,
     * the extra would say "a charger just started this" every time, long after
     * the cable came out.
     */
    private fun consumeDockExtra(intent: Intent?): Boolean {
        if (intent?.getBooleanExtra(EXTRA_OPEN_DOCK, false) != true) return false
        intent.removeExtra(EXTRA_OPEN_DOCK)
        return true
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "org.openclock/light")
            .setStreamHandler(StandbyLight(applicationContext))
        AlarmTools.setup(this, MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.openclock/alarms"))
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.openclock/widgets")
            .setMethodCallHandler(widgets::handle)

        val bridge = MediaBridge(applicationContext)
        media = bridge
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, MEDIA_EVENTS)
            .setStreamHandler(bridge)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setRefreshRate" -> {
                        val hz = (call.argument<Number>("hz") ?: 0).toFloat()
                        result.success(applyRefreshRate(hz))
                    }

                    "clearRefreshRate" -> {
                        result.success(applyRefreshRate(0f))
                    }

                    "supportedRefreshRates" -> {
                        result.success(supportedRefreshRates())
                    }

                    "setOrientation" -> {
                        result.success(applyOrientation(call.argument<String>("mode")))
                    }

                    "syncDockSchedule" -> {
                        // Called whenever the setting changes and on launch.
                        // Reads the same preferences the job does, so Dart
                        // never has to pass the window across.
                        DockScheduler.schedule(applicationContext)
                        result.success(true)
                    }

                    "mediaControl" -> {
                        result.success(
                            media?.control(
                                call.argument<String>("action") ?: "",
                                call.argument<Number>("positionMs")?.toLong(),
                            ) ?: false
                        )
                    }

                    "hasMediaPermission" -> {
                        result.success(MediaBridge.hasPermission(this))
                    }

                    "requestMediaPermission" -> {
                        // Notification access is granted only from system
                        // settings; there is no in-app dialog for it.
                        startActivity(
                            Intent(
                                Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS
                            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                        result.success(true)
                    }

                    "consumeDockLaunch" -> {
                        // Consumed, so returning to the app later does not
                        // bounce the user back into the dock unasked.
                        result.success(pendingDockLaunch)
                        pendingDockLaunch = false
                    }

                    "canStartFromBackground" -> {
                        result.success(
                            Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
                                Settings.canDrawOverlays(this)
                        )
                    }

                    "requestBackgroundStartPermission" -> {
                        // Only the user can grant this, and only in system
                        // settings — there is no in-app dialog for it.
                        startActivity(
                            Intent(
                                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                Uri.parse("package:$packageName")
                            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LOCKSCREEN_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setShowWhenLocked" -> {
                        result.success(
                            applyShowWhenLocked(
                                call.argument<Boolean>("enabled") ?: false
                            )
                        )
                    }

                    "isShowWhenLockedSupported" -> {
                        // Every level this app ships to can do it one way or
                        // the other, but the answer belongs to the platform
                        // rather than to an assumption in the settings screen.
                        result.success(true)
                    }

                    "isDeviceLocked" -> result.success(isDeviceLocked())

                    "dismissKeyguard" -> dismissKeyguard(result)

                    else -> result.notImplemented()
                }
            }
    }

    // ── lock screen ─────────────────────────────────────────────────────────

    private fun keyguard(): KeyguardManager? =
        getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager

    private fun showOverLockscreenSetting(): Boolean =
        getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getBoolean(KEY_SHOW_OVER_LOCKSCREEN, false)

    /**
     * Puts the activity in front of the keyguard, or hands it back.
     *
     * Two implementations, because the API changed in Oreo MR1 (API 27): the
     * window flags are what exists before it and are deprecated after it, and
     * the activity methods do not exist before it. Neither is a way past a
     * secure lock screen — the clock is drawn *over* the keyguard, which stays
     * armed underneath and still wants a credential for anything else.
     *
     * [turnScreenOn] travels with it deliberately. Waking the display is only
     * ever wanted for the same reason showing over the keyguard is — the phone
     * was put on a stand and should become a clock — and leaving it on for an
     * app that is not allowed in front of the lock screen would mean lighting a
     * screen to show nothing.
     *
     * Returns true once the change has been asked for. The window is mutated on
     * the UI thread, which is where a method call already arrives, so this is
     * synchronous in practice.
     */
    private fun applyShowWhenLocked(enabled: Boolean): Boolean {
        runOnUiThread {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                setShowWhenLocked(enabled)
                setTurnScreenOn(enabled)
            } else {
                @Suppress("DEPRECATION")
                val flags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
                if (enabled) window.addFlags(flags) else window.clearFlags(flags)
            }
        }
        return true
    }

    private fun isDeviceLocked(): Boolean = keyguard()?.isKeyguardLocked ?: false

    /**
     * Asks the system to take the keyguard down.
     *
     * A request, not a command. On a secured device the platform shows the
     * user their own PIN, pattern, or biometric prompt and this app never sees
     * the credential; on a swipe-only device it simply goes away. Either way
     * the answer comes back through the callback rather than being assumed,
     * because leaving ambient mode must not pretend the phone is unlocked when
     * the user just dismissed the prompt.
     */
    private fun dismissKeyguard(result: MethodChannel.Result) {
        val manager = keyguard()
        if (manager == null) {
            result.success(false)
            return
        }

        // Nothing to take down. Reported as success because the caller's
        // question is "can the user get to their phone now", not "did work
        // happen".
        if (!manager.isKeyguardLocked) {
            result.success(true)
            return
        }

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            @Suppress("DEPRECATION")
            window.addFlags(WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD)
            // The flag is advisory and reports nothing back, and it declines
            // outright on a secure keyguard. Saying so is more useful than
            // claiming a dismissal that may not have happened.
            result.success(!manager.isKeyguardSecure)
            return
        }

        // The platform calls exactly one of these, but a MethodChannel result
        // answered twice throws — and an OEM that gets that wrong should not
        // take the app down with it.
        var answered = false
        fun reply(dismissed: Boolean) {
            if (answered) return
            answered = true
            result.success(dismissed)
        }

        manager.requestDismissKeyguard(
            this,
            object : KeyguardManager.KeyguardDismissCallback() {
                override fun onDismissSucceeded() = reply(true)
                override fun onDismissCancelled() = reply(false)
                override fun onDismissError() = reply(false)
            }
        )
    }

    /**
     * Asks the compositor for [hz], or clears the request when [hz] is zero.
     *
     * Returns the rate that was actually requested. The system is free to
     * ignore it — on a fixed-rate panel there is nothing to switch to — so the
     * caller must treat this as a hint rather than a guarantee.
     */
    private fun applyRefreshRate(hz: Float): Float {
        val window = window ?: return 0f

        // Snap to the nearest mode the display actually advertises. Asking for
        // an unsupported rate is silently dropped, so picking a real one is the
        // difference between the setting working and doing nothing at all.
        val target = if (hz <= 0f) 0f else nearestSupportedRate(hz)

        runOnUiThread {
            val params: WindowManager.LayoutParams = window.attributes
            params.preferredRefreshRate = target
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && target > 0f) {
                val mode = display?.supportedModes?.minByOrNull {
                    kotlin.math.abs(it.refreshRate - target)
                }
                if (mode != null) params.preferredDisplayModeId = mode.modeId
            } else {
                params.preferredDisplayModeId = 0
            }
            window.attributes = params
        }
        return target
    }

    /**
     * Locks the activity to an orientation, driven by the sensor rather than
     * by the system's rotation setting.
     *
     * This exists because `SystemChrome.setPreferredOrientations` cannot
     * express it. Handing that API all four orientations — the obvious way to
     * say "auto rotate" — maps to `SCREEN_ORIENTATION_FULL_USER`, which obeys
     * the user's rotation lock, and an empty list maps to `UNSPECIFIED`, which
     * obeys it too. Most people keep rotation locked, so the app's own Auto
     * Rotate setting appeared to do nothing at all.
     *
     * `FULL_SENSOR` is the one that follows the physical device regardless.
     * Overriding a system-wide preference is normally the wrong instinct, but
     * this is scoped to a screen the user opened by choosing "Auto Rotate" on
     * it, having presumably just put the phone in a dock on its side.
     *
     * Returns whether the mode was understood.
     */
    private fun applyOrientation(mode: String?): Boolean {
        val requested = when (mode) {
            "auto" -> ActivityInfo.SCREEN_ORIENTATION_FULL_SENSOR
            // Both sensor variants, so a docked phone can be turned end to end
            // and the clock follows instead of hanging upside down.
            "landscape" -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
            "portrait" -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_PORTRAIT
            // Leaving ambient hands the decision back to the system.
            "clear" -> ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
            else -> return false
        }

        runOnUiThread { requestedOrientation = requested }
        return true
    }

    private fun supportedRefreshRates(): List<Double> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            return listOf(60.0)
        }
        val modes = display?.supportedModes ?: return listOf(60.0)
        return modes.map { it.refreshRate.toDouble() }.distinct().sorted()
    }

    private fun nearestSupportedRate(hz: Float): Float {
        val rates = supportedRefreshRates()
        if (rates.isEmpty()) return hz
        // Prefer the highest supported rate at or below the request, so a
        // request for 30 Hz on a 60/120 panel lands on 60 rather than jumping
        // up to 120.
        val atOrBelow = rates.filter { it <= hz + 0.5 }
        val chosen = atOrBelow.maxOrNull() ?: rates.minOrNull() ?: hz.toDouble()
        return chosen.toFloat()
    }
}
