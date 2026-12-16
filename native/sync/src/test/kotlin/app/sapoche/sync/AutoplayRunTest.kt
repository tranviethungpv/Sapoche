package app.sapoche.sync

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class AutoplayRunTest {
    private val ends = mutableListOf<List<Any>>()
    private val run = AutoplayRun { h, s, m, by -> ends += listOf(h, s, m, by) }
    private val minute = 60_000L

    @Test
    fun `a run counts what was heard and skipped and ends when the person picks a song`() {
        run.began(fromAutoplay = true, inRoom = false, now = 0)
        run.heard()
        run.began(fromAutoplay = true, inRoom = false, now = 3 * minute)
        run.skipped()
        run.began(fromAutoplay = true, inRoom = false, now = 4 * minute)
        run.heard()
        run.began(fromAutoplay = false, inRoom = false, now = 9 * minute)
        assertEquals(listOf(listOf<Any>(2, 1, 9L, AutoplayRun.CHOICE)), ends)
    }

    @Test
    fun `songs the person chose make no run`() {
        run.began(fromAutoplay = false, inRoom = false, now = 0)
        run.heard()
        run.stop(now = minute)
        assertTrue(ends.isEmpty())
    }

    @Test
    fun `a long pause ends the run where it began, a short one does not`() {
        run.began(true, false, 0)
        run.playing(false, 5 * minute)
        run.playing(true, 10 * minute)
        assertTrue(ends.isEmpty())
        run.playing(false, 12 * minute)
        run.playing(true, 50 * minute)
        assertEquals(listOf(listOf<Any>(0, 0, 12L, AutoplayRun.PAUSE)), ends)
    }

    @Test
    fun `being let go of or entering a room ends it`() {
        run.began(true, false, 0)
        run.stop(2 * minute)
        run.began(true, false, 3 * minute)
        run.began(true, inRoom = true, now = 4 * minute)
        assertEquals(listOf(listOf<Any>(0, 0, 2L, AutoplayRun.STOP), listOf<Any>(0, 0, 1L, AutoplayRun.ROOM)), ends)
    }

    @Test
    fun `a new run after one that ended starts from nothing`() {
        run.began(true, false, 0)
        run.heard()
        run.began(false, false, minute)
        run.began(true, false, 2 * minute)
        run.stop(4 * minute)
        assertEquals(listOf<Any>(0, 0, 2L, AutoplayRun.STOP), ends.last())
    }
}
