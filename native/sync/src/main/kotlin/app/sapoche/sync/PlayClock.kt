package app.sapoche.sync

import java.util.Locale

/**
 * Adds up the time a song is really playing, for the listening statistics (Recap): playing, not buffering, not paused. It
 * is told when the player starts or stops and hands over each stretch of playing as it ends, and for one that goes on, once
 * a minute, so that a killed app loses a minute at most. How long the song is, whether it counted as heard and where it came
 * from are not its business.
 *
 * Like [ListenTracker] it keeps no timer: the caller passes the monotonic time in and asks [msUntilCheckpoint] when to call
 * [checkpoint]. [wall] only says when a stretch ended, to place it in a day and an hour. Mirrors `PlayClock.swift` and
 * `play_clock.dart`; the three read the same cases (`recap_vectors.json`).
 */
class PlayClock(
    /** The time of the clock on the wall, in ms since the epoch. */
    private val wall: () -> Long,
    /** Whether this device is in a room right now; asked when a stretch starts. */
    private val room: () -> Boolean = { false },
    private val log: (String) -> Unit = {},
    /** A stretch of [ms] of the song with [id] that ended at [endAt] (wall clock). */
    private val commit: (id: String, endAt: Long, ms: Long, room: Boolean) -> Unit,
) {
    private var id: String? = null
    private var since: Long? = null
    private var inRoom = false

    /** A different song is now loaded, or with null nothing is: what played of the one before is handed over. */
    fun begin(songId: String?, now: Long) {
        close(now)
        id = songId
    }

    fun setPlaying(playing: Boolean, now: Long) {
        if (id == null) return
        if (playing && since == null) {
            since = now
            inRoom = room()
        } else if (!playing) {
            close(now)
        }
    }

    /** How long until [checkpoint] is due, or null while nothing plays. */
    fun msUntilCheckpoint(now: Long): Long? {
        val start = since ?: return null
        return (CHECKPOINT_MS - (now - start)).coerceAtLeast(0)
    }

    /** Hands over what played so far, and goes on from here. */
    fun checkpoint(now: Long) {
        if (since == null) return
        close(now)
        setPlaying(true, now)
    }

    private fun close(now: Long) {
        val start = since ?: return
        since = null
        val ms = now - start
        val song = id ?: return
        if (ms <= 0) return
        // A stretch this long means the clock stood still or jumped (a frozen process, a sleep), not that the song played
        if (ms > MAX_STRETCH_MS) {
            log("play clock jumped ${ms}ms, ignored")
            return
        }
        commit(song, wall(), ms, inRoom)
    }

    companion object {
        const val CHECKPOINT_MS = 60_000L
        const val MAX_STRETCH_MS = 15 * 60_000L
    }
}

/** Which day and hour, by the clock on the wall of the person, a stretch of listening belongs to. */
object RecapDays {
    /** [ms] of listening in [hour] (0 to 23) of [day] (`YYYY-MM-DD`). */
    data class Slice(val day: String, val hour: Int, val ms: Long)

    private const val HOUR = 3_600_000L
    private const val DAY = 86_400_000L

    /** The day of the moment [at] where the offset from UTC at that moment is [offsetMs]. */
    fun dayOf(at: Long, offsetMs: Long): String = civil(Math.floorDiv(at + offsetMs, DAY))

    /**
     * The stretch of [ms] that ended at [endAt] cut at every full hour of the local clock. [offsetOf] gives the offset from
     * UTC at a moment; it is asked once, at the start, since a stretch is a few minutes long.
     */
    fun slices(endAt: Long, ms: Long, offsetOf: (Long) -> Long): List<Slice> {
        if (ms <= 0) return emptyList()
        val start = endAt - ms
        var local = start + offsetOf(start)
        var left = ms
        val out = ArrayList<Slice>(2)
        while (left > 0) {
            val take = minOf(left, HOUR - Math.floorMod(local, HOUR))
            out += Slice(civil(Math.floorDiv(local, DAY)), (Math.floorMod(local, DAY) / HOUR).toInt(), take)
            local += take
            left -= take
        }
        return out
    }

    /** `YYYY-MM-DD` of the day [days] days after 1970-01-01 (the proleptic Gregorian calendar). */
    private fun civil(days: Long): String {
        val z = days + 719_468
        val era = Math.floorDiv(z, 146_097L)
        val doe = z - era * 146_097
        val yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365
        val doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        val mp = (5 * doy + 2) / 153
        val d = doy - (153 * mp + 2) / 5 + 1
        val m = if (mp < 10) mp + 3 else mp - 9
        val y = yoe + era * 400 + if (m <= 2) 1 else 0
        // The days that come before the year 0 or after 9999 do not fit four digits, which text order needs: they stop there,
        // so that "up to the end of time" (a moment in 9999 that is 10000 in a zone east of Greenwich) is still a bound
        if (y > 9999) return "9999-12-31"
        if (y < 0) return "0000-01-01"
        return String.format(Locale.ROOT, "%04d-%02d-%02d", y, m, d)
    }
}
