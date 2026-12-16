package app.sapoche

import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import app.sapoche.sync.AutoplayRun
import app.sapoche.sync.ListenSource
import app.sapoche.sync.ListenTracker
import app.sapoche.sync.PlayClock
import app.sapoche.sync.Scrobbler
import app.sapoche.sync.Taste
import app.sapoche.sync.Together
import app.sapoche.sync.TrackRef
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Writes a song into the listening history once it has been heard for long enough, and the time it really plays into the
 * statistics (Recap, see [PlayClock]). It watches the player itself, so it counts the same whether the song came from the
 * personal queue or a room, and whether or not the screen is on. Main thread only.
 */
class ListenHistory(
    private val player: Player,
    private val store: LibraryStore,
    private val scope: CoroutineScope,
    /** Where the song with this id came from, see [ListenSource]; asked when it starts playing. */
    private val sourceOf: (String) -> String = { ListenSource.CHOSEN },
    /** The song now playing was left because another member of the room skipped it: not a skip of this person's. */
    private val leftByOther: () -> Boolean = { false },
    /** Told what plays, for the listens that go to ListenBrainz and Last.fm when the person connected them. */
    private val scrobblers: List<Scrobbler> = emptyList(),
    /** This device is in a room: the time it plays then counts as time with others. */
    private val inRoom: () -> Boolean = { false },
    /** The room as it is right now and who listens along in it, null outside a room: asked when time in a room is written. */
    private val together: () -> Together.Here? = { null },
    /** Who put the song with this id, now playing, on the queue of the room, with the key of the room; null outside a room or for autoplay. */
    private val adder: (String) -> Pair<String, Together.Person>? = { null },
    /** Told the id of each song this person left after a few seconds (not one another member of the room skipped). */
    private val skipped: (String) -> Unit = {},
    private val log: (String) -> Unit = {},
) : Player.Listener {

    private val handler = Handler(Looper.getMainLooper())
    private val tracker = ListenTracker(skipped = ::skip, left = ::left) { id, durationMs -> record(id, durationMs) }
    /** The stretches of listening in which autoplay chose the songs, told in the diary when each ends (G13). */
    private val run = AutoplayRun { heard, skipped, minutes, by ->
        EventLog.k("local", "autoplay run ended: $heard heard, $skipped skipped, $minutes min, by $by")
    }
    private val clock = PlayClock(wall = System::currentTimeMillis, room = inRoom, log = { EventLog.w("recap", it) }, commit = ::played)

    /** The key of the room whose time with others was last written, so that the first time in each is told once. */
    private var togetherKey: String? = null

    /** The length of [item] as last seen, for the time that is written when it is left. */
    private var durationMs = 0L

    /** The song being followed; kept whole so its details are not read from a player that has moved on. */
    private var item: MediaItem? = null

    /** Where [item] came from, worked out when it started, because by the time it is left the queue has moved on. */
    private var source = ListenSource.CHOSEN

    private val due = Runnable {
        tracker.check(now())
        schedule()
    }

    private val tick = Runnable {
        clock.checkpoint(now())
        scheduleTick()
    }

    fun start() = player.addListener(this)

    fun stop() {
        player.removeListener(this)
        handler.removeCallbacks(due)
        handler.removeCallbacks(tick)
        run.stop(now())
        // What played since the last minute is not lost
        clock.begin(null, now())
    }

    override fun onEvents(player: Player, events: Player.Events) {
        val ended = player.playbackState == Player.STATE_ENDED
        val next = if (ended) null else player.currentMediaItem
        // A song that ended and is loaded again (repeat one) is a new listen, so the end closes this one
        if (next?.mediaId != item?.mediaId) {
            // Counts the song that is ending, if it just passed the mark, so `item` still has to be that one
            tracker.begin(next?.mediaId, player.duration.coerceAtLeast(0), now())
            clock.begin(next?.mediaId, now())
            item = next
            source = next?.let { sourceOf(it.mediaId) } ?: ListenSource.CHOSEN
            if (next != null) run.began(source == ListenSource.AUTO, inRoom(), now())
        }
        val duration = player.duration.coerceAtLeast(0)
        if (item != null) {
            tracker.setDuration(duration)
            tracker.setPlaying(player.isPlaying, now())
            if (duration > 0) durationMs = duration
            clock.setPlaying(player.isPlaying, now())
            run.playing(player.isPlaying, now())
        } else {
            run.playing(false, now())
        }
        schedule()
        scheduleTick()
        if (scrobblers.isNotEmpty()) {
            val track = item?.let { song -> trackOf(song.mediaId, duration) }
            scrobblers.forEach { it.watch(track, player.isPlaying, duration) }
        }
    }

    private fun schedule() {
        handler.removeCallbacks(due)
        tracker.msUntilHeard(now())?.let { handler.postDelayed(due, it) }
    }

    private fun scheduleTick() {
        handler.removeCallbacks(tick)
        clock.msUntilCheckpoint(now())?.let { handler.postDelayed(tick, it) }
    }

    /** [ms] of the song with [id] were played, ending at [endAt]: into the statistics, whether or not it counted as heard. */
    private fun played(id: String, endAt: Long, ms: Long, inRoom: Boolean) {
        val track = trackOf(id, durationMs) ?: return
        // Who is there is asked now, on this thread, and not by the time the write is made
        val here = if (inRoom) together()?.takeIf { it.others.isNotEmpty() } else null
        if (here != null && here.key != togetherKey) {
            togetherKey = here.key
            EventLog.k("recap", "listening together, others=${here.others.size}")
        }
        // Not cancelled with the service: what played in its last moments is still written
        scope.launch {
            withContext(NonCancellable) {
                try {
                    store.addListenTime(track, endAt, ms, inRoom)
                } catch (e: Exception) {
                    EventLog.e("recap", "could not save listening time: ${e.message}, lost ${ms}ms")
                }
                if (here != null) {
                    try {
                        store.addRoomTime(here, endAt, ms)
                    } catch (e: Exception) {
                        EventLog.e("recap", "could not save listening together: ${e.message}, lost ${ms}ms")
                    }
                }
            }
        }
    }

    private fun trackOf(id: String, durationMs: Long): TrackRef? {
        val meta = item?.takeIf { it.mediaId == id }?.mediaMetadata ?: return null
        return TrackRef(
            videoId = id,
            title = meta.title?.toString().orEmpty(),
            artist = meta.artist?.toString().orEmpty(),
            thumb = meta.artworkUri?.toString(),
            durMs = durationMs,
            explicit = meta.extras?.getBoolean("explicit", false) == true,
            year = meta.extras?.getString("year"),
        )
    }

    /** The song was left after a few seconds: the suggestions learn not to offer more of it. */
    private fun skip(id: String, durationMs: Long) {
        val track = trackOf(id, durationMs) ?: return
        if (leftByOther()) {
            log("'${track.title}' was skipped by another member: not counted")
            return
        }
        val source = source
        if (source == ListenSource.AUTO) run.skipped()
        log("skipped '${track.title}' ($source)")
        skipped(id)
        scope.launch {
            try {
                store.recordSkip(track, source = source)
            } catch (e: Exception) {
                log("could not write the skip: ${e.message}")
            }
        }
    }

    /** A song that counted was left after [playedMs] of it: the taste weighs a song left early for less. */
    private fun left(id: String, playedMs: Long, durationMs: Long) {
        val pct = Taste.playedPct(playedMs, durationMs) ?: return
        log("left a song that counted after $pct% of it")
        scope.launch {
            try {
                store.recordPlayed(id, pct)
            } catch (e: Exception) {
                EventLog.w("library", "could not write how much of a song was heard: ${e.message}")
            }
        }
    }

    private fun record(id: String, durationMs: Long) {
        val track = trackOf(id, durationMs) ?: return
        val source = source
        val added = adder(id)
        if (source == ListenSource.AUTO) run.heard()
        log("heard '${track.title}' ($source)")
        scope.launch {
            try {
                store.recordListen(track, source = source)
            } catch (e: Exception) {
                log("could not write the history: ${e.message}")
            }
            if (added != null) {
                try {
                    store.addRoomAdded(added.first, added.second, System.currentTimeMillis())
                } catch (e: Exception) {
                    EventLog.e("recap", "could not save listening together: ${e.message}")
                }
            }
        }
    }

    private fun now() = SystemClock.elapsedRealtime()
}
