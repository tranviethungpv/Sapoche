package app.sapoche

import android.content.Context
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory

/**
 * A stretch of a song for the Story of the Recap, played by a player of its own: no media session, no notification, no
 * queue, no history, no scrobble, nothing of the room. The player that plays the person's music is not touched.
 *
 * It is polite: it does not start while any other sound plays (this app's player or another app), it gives way when the
 * system takes the sound for a call or another app, and it stops itself after [MAX_MS] whatever the screen does. A new
 * stretch fades in while the old one fades out, so the change of card has no cut.
 *
 * Main thread only, like ExoPlayer.
 */
class PreviewPlayer(context: Context) {
    private val app = context.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private val audio = app.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    /** The stretch that is wanted, and the ones that are fading away. */
    private var voice: Voice? = null
    private val leaving = mutableSetOf<Voice>()

    /** How many players are alive: the stretch that is wanted and those fading away. */
    val alive: Int get() = (if (voice != null) 1 else 0) + leaving.size

    private inner class Voice(val player: ExoPlayer) {
        var released = false
        var ramp: Runnable? = null
        var cap: Runnable? = null
        var heard = false
    }

    /** Starts [videoId] at [startMs]; false when it must not, because other sound is playing. */
    fun start(videoId: String, startMs: Long): Boolean {
        if (voice == null && leaving.isEmpty() && audio.isMusicActive) {
            EventLog.k("preview", "not started: other sound is playing")
            return false
        }
        voice?.let { fadeOut(it, "next") }
        val player = try {
            build()
        } catch (e: Exception) {
            EventLog.e("preview", "the player could not be made: ${e.javaClass.simpleName}: ${e.message}")
            return false
        }
        val now = Voice(player)
        voice = now
        player.volume = 0f
        player.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(state: Int) {
                if (now.released) return
                when (state) {
                    Player.STATE_READY -> if (!now.heard) {
                        now.heard = true
                        ramp(now, 1f, FADE_IN_MS)
                    }
                    Player.STATE_ENDED -> drop(now, "the song ended")
                }
            }

            override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
                // The system took the sound (a call, another app, the headphones came out): do not ask for it back
                if (!playWhenReady && !now.released && reason != Player.PLAY_WHEN_READY_CHANGE_REASON_USER_REQUEST) {
                    // The next stretch asks for the sound too, which is what takes it from the one that is fading away
                    drop(now, if (voice !== now) "gave way to the next stretch" else "the system took the sound, reason $reason")
                }
            }

            override fun onPlayerError(error: PlaybackException) {
                // Silence is the right thing for a song that cannot be had: the Story goes on without it
                drop(now, "the song could not be played: ${error.errorCodeName}", warn = true)
            }
        })
        player.setMediaItem(
            MediaItem.Builder().setMediaId(videoId).setUri(SapocheMediaSourceFactory.uri(videoId, false)).build(),
            startMs.coerceAtLeast(0),
        )
        player.prepare()
        player.playWhenReady = true
        now.cap = Runnable { if (voice === now) fadeOut(now, "time is up") }.also { main.postDelayed(it, MAX_MS) }
        EventLog.k("preview", "started at ${startMs / 1000}s")
        return true
    }

    /** Fades the stretch out and lets it go. */
    fun stop() {
        voice?.let { fadeOut(it, "asked") }
    }

    /** Lets everything go at once, for when the screen is gone. */
    fun release() {
        voice?.let { drop(it, "released") }
        leaving.toList().forEach { drop(it, "released") }
    }

    private fun build(): ExoPlayer {
        val factory = SapocheApp.mediaData.playerFactory(SapocheApp.mediaData.httpFactory())
        return ExoPlayer.Builder(app)
            .setMediaSourceFactory(DefaultMediaSourceFactory(factory).setLoadErrorHandlingPolicy(PatientLoadErrorPolicy(SapocheApp.streams::invalidate)))
            // Half a minute of a song is all it ever plays: a small buffer, nothing held ahead
            .setLoadControl(DefaultLoadControl.Builder().setBufferDurationsMs(8_000, 30_000, 1_000, 2_000).build())
            .setAudioAttributes(
                AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(),
                /* handleAudioFocus = */ true,
            )
            .setHandleAudioBecomingNoisy(true)
            .build()
    }

    private fun fadeOut(v: Voice, why: String) {
        if (v.released) return
        if (voice === v) voice = null
        leaving += v
        v.cap?.let { main.removeCallbacks(it) }
        v.cap = null
        EventLog.d("preview", "fading out: $why")
        ramp(v, 0f, FADE_OUT_MS) { drop(v, "faded out") }
    }

    private fun drop(v: Voice, why: String, warn: Boolean = false) {
        if (v.released) return
        v.released = true
        v.ramp?.let { main.removeCallbacks(it) }
        v.cap?.let { main.removeCallbacks(it) }
        if (voice === v) voice = null
        leaving -= v
        try {
            v.player.release()
        } catch (e: Exception) {
            EventLog.w("preview", "the player did not let go cleanly: ${e.javaClass.simpleName}")
        }
        if (warn) EventLog.w("preview", "stopped: $why") else EventLog.d("preview", "stopped: $why")
    }

    /** Moves the volume of [v] to [to] over [ms], then calls [done]. */
    private fun ramp(v: Voice, to: Float, ms: Long, done: () -> Unit = {}) {
        v.ramp?.let { main.removeCallbacks(it) }
        val from = v.player.volume
        val began = SystemClock.uptimeMillis()
        val step = object : Runnable {
            override fun run() {
                if (v.released) return
                val t = ((SystemClock.uptimeMillis() - began).toFloat() / ms).coerceIn(0f, 1f)
                v.player.volume = from + (to - from) * t
                if (t < 1f) main.postDelayed(this, TICK_MS) else done()
            }
        }
        v.ramp = step
        main.post(step)
    }

    private companion object {
        /** The longest a stretch plays: the Story never needs more, and a stretch left behind stops by itself. */
        const val MAX_MS = 30_000L
        const val FADE_IN_MS = 600L
        const val FADE_OUT_MS = 400L
        const val TICK_MS = 30L
    }
}
