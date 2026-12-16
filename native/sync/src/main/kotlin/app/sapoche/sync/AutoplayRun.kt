package app.sapoche.sync

/**
 * One stretch of listening in which autoplay chose the songs, told when it ends: how many songs were heard and skipped, how
 * long it lasted, and why it ended. It is the number that says whether autoplay keeps people listening (G13), and it
 * carries no song, name or search: only counts.
 *
 * A run starts with the first song autoplay put on the queue that plays. It ends when the person picks a song themselves
 * ([CHOICE]), pauses or stops for longer than [IDLE_MS] ([PAUSE]), the player is let go of ([STOP]), or the person is in a
 * room ([ROOM]). It keeps no clock: the caller passes the time in, so it works the same for a test and a phone.
 */
class AutoplayRun(
    /** Called once when a run ends: songs heard, songs skipped, whole minutes, and why. */
    private val ended: (heard: Int, skipped: Int, minutes: Long, by: String) -> Unit,
) {
    private var startedAt: Long? = null
    private var heard = 0
    private var skipped = 0
    private var pausedAt: Long? = null

    /** A song started to play. [fromAutoplay] says whether autoplay chose it, [inRoom] whether it is the room's. */
    fun began(fromAutoplay: Boolean, inRoom: Boolean, now: Long) {
        playing(true, now)
        when {
            inRoom -> end(now, ROOM)
            !fromAutoplay -> end(now, CHOICE)
            startedAt == null -> {
                startedAt = now
                heard = 0
                skipped = 0
            }
        }
    }

    /** A song of the run counted as heard. */
    fun heard() {
        if (startedAt != null) heard++
    }

    /** A song of the run was left after a few seconds. */
    fun skipped() {
        if (startedAt != null) skipped++
    }

    /** The sound started or stopped. A pause longer than [IDLE_MS] ends the run, at the time it began. */
    fun playing(playing: Boolean, now: Long) {
        if (startedAt == null) return
        val since = pausedAt
        if (playing) {
            pausedAt = null
            if (since != null && now - since > IDLE_MS) end(since, PAUSE)
        } else if (since == null) {
            pausedAt = now
        }
    }

    /** The player is let go of: whatever ran is over. */
    fun stop(now: Long) {
        val since = pausedAt
        if (since != null && now - since > IDLE_MS) end(since, PAUSE) else end(now, STOP)
    }

    private fun end(at: Long, by: String) {
        val start = startedAt ?: return
        startedAt = null
        pausedAt = null
        ended(heard, skipped, ((at - start).coerceAtLeast(0)) / 60_000, by)
    }

    companion object {
        const val CHOICE = "choice"
        const val PAUSE = "pause"
        const val STOP = "stop"
        const val ROOM = "room"

        /** This long without sound and the person has gone away from the music. */
        const val IDLE_MS = 30 * 60_000L
    }
}
