package app.sapoche.sync

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class SessionMemoryTest {
    private fun song(id: String, artist: String = "Artist $id") = TrackRef(id.padEnd(11, 'x'), "Song $id", artist, null, 200_000)

    @Test
    fun `a song left stays out for the session and comes back after it`() {
        val memory = SessionMemory(ttlMs = 1_000)
        memory.left(song("a"), now = 0, rests = false)
        assertEquals(setOf("axxxxxxxxxx"), memory.songsOut(now = 500).first)
        assertTrue(memory.songsOut(now = 1_500).first.isEmpty())
    }

    @Test
    fun `an artist rests for two batches, but not the one the person chose`() {
        val memory = SessionMemory()
        memory.left(song("a", artist = "Mei"), now = 0, rests = true)
        memory.left(song("b", artist = "Chosen"), now = 0, rests = true)
        assertEquals(setOf("mei"), memory.resting(except = setOf("chosen")))
        memory.batchDone()
        assertEquals(setOf("mei"), memory.resting(except = setOf("chosen")), "one batch left")
        memory.batchDone()
        assertTrue(memory.resting(emptySet()).isEmpty(), "the rest is over")
    }

    @Test
    fun `a song left without resting leaves the artist alone`() {
        val memory = SessionMemory()
        memory.left(song("a", artist = "Mei"), now = 0, rests = false)
        assertTrue(memory.resting(emptySet()).isEmpty())
    }

    @Test
    fun `the songs liked are seeds, the latest first, a few of them`() {
        val memory = SessionMemory()
        memory.liked(song("a"), now = 0)
        memory.liked(song("b"), now = 1)
        memory.liked(song("c"), now = 2)
        memory.liked(song("b"), now = 3)
        assertEquals(listOf("bxxxxxxxxxx", "cxxxxxxxxxx"), memory.likedSeeds(now = 4))
        assertTrue(memory.likedSeeds(now = SessionMemory.SESSION_MS + 10).isEmpty())
    }

    @Test
    fun `a song whose radio ran dry is set aside for the session`() {
        val memory = SessionMemory(ttlMs = 1_000)
        memory.ranDry("a", now = 0)
        assertEquals(setOf("a"), memory.drySeeds(now = 500))
        assertTrue(memory.drySeeds(now = 1_500).isEmpty())
    }

    @Test
    fun `it is empty when nothing was left, rests or was liked`() {
        val memory = SessionMemory()
        assertTrue(memory.isEmpty(0))
        memory.left(song("a"), now = 0, rests = true)
        assertTrue(!memory.isEmpty(0))
    }
}
