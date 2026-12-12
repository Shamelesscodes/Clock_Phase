package org.openclock.openclock

import android.content.ComponentName
import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.SystemClock
import android.provider.Settings
import android.service.notification.NotificationListenerService
import io.flutter.plugin.common.EventChannel
import java.io.ByteArrayOutputStream

/**
 * Required only so the app can be granted notification access.
 *
 * `MediaSessionManager.getActiveSessions` is gated on holding that permission,
 * and the permission is granted against a declared
 * [NotificationListenerService]. The service itself has nothing to do — the
 * media session API is the thing being unlocked, not the notification stream —
 * so it is deliberately empty. Nothing here reads a single notification.
 */
class MediaNotificationListener : NotificationListenerService()

/**
 * Streams what is currently playing to Dart, and forwards transport controls
 * back.
 *
 * Built on [MediaSessionManager] rather than on Spotify's SDK, which means it
 * works for every player on the device — Spotify, YouTube Music, podcasts —
 * with no account, no OAuth, no developer registration, and no network. The
 * price is notification access, which the user grants by hand.
 */
class MediaBridge(private val context: Context) : EventChannel.StreamHandler {

    companion object {
        /** Album art is downscaled to this before crossing the channel. */
        private const val ART_MAX_PX = 512

        fun hasPermission(context: Context): Boolean {
            val enabled = Settings.Secure.getString(
                context.contentResolver,
                "enabled_notification_listeners"
            ) ?: return false
            return enabled.contains(context.packageName)
        }
    }

    private val component =
        ComponentName(context, MediaNotificationListener::class.java)

    private var sink: EventChannel.EventSink? = null
    private var controller: MediaController? = null

    // The platform hands this back nullable — null and empty both mean nothing
    // is playing, so they collapse to the same thing here.
    private val sessionsListener =
        MediaSessionManager.OnActiveSessionsChangedListener {
            attach(it ?: emptyList())
        }

    /** Repeats metadata and playback changes for the session being followed. */
    private val controllerCallback = object : MediaController.Callback() {
        override fun onMetadataChanged(metadata: MediaMetadata?) = emit()
        override fun onPlaybackStateChanged(state: PlaybackState?) = emit()
        override fun onSessionDestroyed() = attach(activeSessions())
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        if (!hasPermission(context)) {
            // Not an error: the app is usable without this, and the settings
            // screen explains what granting it would add.
            events?.success(null)
            return
        }
        manager()?.addOnActiveSessionsChangedListener(sessionsListener, component)
        attach(activeSessions())
    }

    override fun onCancel(arguments: Any?) {
        manager()?.removeOnActiveSessionsChangedListener(sessionsListener)
        detach()
        sink = null
    }

    private fun manager(): MediaSessionManager? =
        context.getSystemService(MediaSessionManager::class.java)

    private fun activeSessions(): List<MediaController> = try {
        manager()?.getActiveSessions(component) ?: emptyList()
    } catch (_: SecurityException) {
        // Permission revoked while running.
        emptyList()
    }

    /**
     * Follows one session — whichever is actually playing, falling back to the
     * most recent. Following the whole list would mean a paused podcast
     * fighting a playing album for the tile.
     */
    private fun attach(sessions: List<MediaController>) {
        val next = sessions.firstOrNull {
            it.playbackState?.state == PlaybackState.STATE_PLAYING
        } ?: sessions.firstOrNull()

        if (next?.sessionToken == controller?.sessionToken) {
            emit()
            return
        }

        detach()
        controller = next
        next?.registerCallback(controllerCallback)
        emit()
    }

    private fun detach() {
        controller?.unregisterCallback(controllerCallback)
        controller = null
    }

    fun control(action: String, positionMs: Long?): Boolean {
        val transport = controller?.transportControls ?: return false
        when (action) {
            "playPause" ->
                if (controller?.playbackState?.state == PlaybackState.STATE_PLAYING) {
                    transport.pause()
                } else {
                    transport.play()
                }
            "next" -> transport.skipToNext()
            "previous" -> transport.skipToPrevious()
            // Clamped here rather than trusted from Dart: a scrub gesture that
            // ran off the end of the bar would otherwise ask a player to seek
            // past the end of the track, which several handle by stopping.
            "seek" -> {
                val target = positionMs ?: return false
                val duration = controller?.metadata
                    ?.getLong(MediaMetadata.METADATA_KEY_DURATION) ?: 0L
                val bounded =
                    if (duration > 0) target.coerceIn(0L, duration) else maxOf(0L, target)
                transport.seekTo(bounded)
                // Players report the new position on their own schedule, and
                // some not until the next state change. Emitting now means the
                // bar lands where the finger let go instead of snapping back.
                emit()
            }
            else -> return false
        }
        return true
    }

    /** Whether the session accepts [PlaybackState.ACTION_SEEK_TO]. */
    private fun canSeek(state: PlaybackState?): Boolean =
        state != null && (state.actions and PlaybackState.ACTION_SEEK_TO) != 0L

    private fun emit() {
        val events = sink ?: return
        val active = controller
        val metadata = active?.metadata

        if (active == null || metadata == null) {
            events.success(null)
            return
        }

        val state = active.playbackState
        val playing = state?.state == PlaybackState.STATE_PLAYING

        // Android does not push the playhead as it moves — a session emits a
        // new PlaybackState only when something *changes*, which for a track
        // playing straight through can be minutes apart. That is why a bar
        // driven by `position` alone appears frozen until the user hits pause.
        //
        // The fix is to send the anchor rather than a reading: `position` was
        // true at `lastPositionUpdateTime`, and it has advanced at
        // `playbackSpeed` ever since. Extrapolating from that is exact, costs
        // no extra platform events, and keeps working while the session is
        // silent. `elapsedRealtimeMs` is sent alongside so Dart — which has no
        // access to Android's monotonic clock — can convert the anchor into
        // its own time base.
        val now = SystemClock.elapsedRealtime()
        val speed = if (playing) (state?.playbackSpeed ?: 1f).toDouble() else 0.0
        val updatedAt = state?.lastPositionUpdateTime ?: now

        events.success(
            mapOf(
                "title" to metadata.getString(MediaMetadata.METADATA_KEY_TITLE),
                "artist" to (
                    metadata.getString(MediaMetadata.METADATA_KEY_ARTIST)
                        ?: metadata.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST)
                    ),
                "album" to metadata.getString(MediaMetadata.METADATA_KEY_ALBUM),
                "package" to active.packageName,
                "isPlaying" to playing,
                "durationMs" to
                    metadata.getLong(MediaMetadata.METADATA_KEY_DURATION),
                "positionMs" to (state?.position ?: 0L),
                "positionUpdatedAtMs" to updatedAt,
                "elapsedRealtimeMs" to now,
                "speed" to speed,
                "canSeek" to canSeek(state),
                "art" to artwork(metadata),
            )
        )
    }

    /**
     * Album art as PNG bytes, downscaled first.
     *
     * Players hand out covers up to 1500px square. Sent whole, that is a
     * multi-megabyte copy across the channel on every track change, to be
     * drawn into a tile a couple of hundred pixels wide.
     */
    private fun artwork(metadata: MediaMetadata): ByteArray? {
        val bitmap = metadata.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART)
            ?: metadata.getBitmap(MediaMetadata.METADATA_KEY_ART)
            ?: metadata.getBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON)
            ?: return null

        val longest = maxOf(bitmap.width, bitmap.height)
        val scaled = if (longest <= ART_MAX_PX) {
            bitmap
        } else {
            val ratio = ART_MAX_PX.toFloat() / longest
            Bitmap.createScaledBitmap(
                bitmap,
                (bitmap.width * ratio).toInt().coerceAtLeast(1),
                (bitmap.height * ratio).toInt().coerceAtLeast(1),
                true
            )
        }

        return ByteArrayOutputStream().use { out ->
            scaled.compress(Bitmap.CompressFormat.PNG, 100, out)
            out.toByteArray()
        }
    }
}
