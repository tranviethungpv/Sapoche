package app.sapoche.core

import kotlinx.coroutines.test.runTest
import org.schabi.newpipe.extractor.exceptions.ContentNotAvailableException
import org.schabi.newpipe.extractor.exceptions.SignInConfirmNotBotException
import java.io.IOException
import java.net.UnknownHostException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

class QuickFirstResolverTest {

    private fun resolved(via: String) = Resolved(
        track = TrackInfo("x", "t", "a", null, 60),
        best = AudioSource("https://example.invalid/a", "M4A", 128, 1000, 140),
        all = emptyList(), resolveMs = 1, via = via,
    )

    private class Full(private val answer: () -> Resolved) : StreamResolver {
        var asked = 0
        override suspend fun resolve(videoId: String): Resolved { asked++; return answer() }
        override suspend fun search(query: String, limit: Int, songsOnly: Boolean) = emptyList<TrackInfo>()
        override suspend fun searchPlaylists(query: String, limit: Int) = emptyList<PlaylistRef>()
        override suspend fun playlist(playlistId: String, limit: Int) = Playlist("", emptyList())
        override suspend fun related(videoId: String, limit: Int) = emptyList<TrackInfo>()
        override suspend fun suggest(query: String) = emptyList<String>()
    }

    @Test
    fun `the quick way is used when it works`() = runTest {
        val full = Full { resolved("newpipe") }
        assertEquals("visionos", QuickFirstResolver({ resolved("visionos") }, full).resolve("x").via)
        assertEquals(0, full.asked)
    }

    @Test
    fun `any failure of the quick way falls back to NewPipe`() = runTest {
        val log = ArrayList<String>()
        val full = Full { resolved("newpipe") }
        for (failure in listOf(InnertubeRefused("bot check", "LOGIN_REQUIRED"), IOException("503"), IllegalStateException("odd answer"))) {
            assertEquals("newpipe", QuickFirstResolver({ throw failure }, full) { _, line -> log += line }.resolve("x").via)
        }
        assertEquals(3, full.asked)
        assertTrue(log.all { it.contains("x quick way failed") })
    }

    @Test
    fun `only NewPipe says that a song cannot be played`() = runTest {
        val full = Full { throw ContentNotAvailableException("removed") }
        assertFailsWith<ContentNotAvailableException> { QuickFirstResolver({ throw InnertubeRefused("unavailable", "UNPLAYABLE") }, full).resolve("x") }
        assertEquals(1, full.asked)
    }

    @Test
    fun `without a network NewPipe is not asked as well`() = runTest {
        val full = Full { resolved("newpipe") }
        assertFailsWith<IOException> { QuickFirstResolver({ throw IOException("failed", UnknownHostException("youtubei.googleapis.com")) }, full).resolve("x") }
        assertEquals(0, full.asked)
    }

    // ------------------------------------------------------------------ the way out: the mirror of the rules of `YouTubeTests.swift`

    private val asked = ArrayList<String>()
    private val log = ArrayList<String>()

    /** A resolver whose usual ways end as [usual] says, with a way out that notes what it is asked for. */
    private fun withWayOut(usual: () -> Resolved, wayOut: () -> Resolved = { resolved("tvhtml5") }) =
        QuickFirstResolver({ throw IOException("closed") }, Full(usual), { asked += it; wayOut() }) { level, line -> log += "$level $line" }

    @Test
    fun `the way out is asked once both have failed and only then`() = runTest {
        assertEquals("newpipe", withWayOut({ resolved("newpipe") }).resolve("a").via)
        assertEquals(emptyList(), asked, "a day like any other")
        assertEquals("tvhtml5", withWayOut({ throw IOException("no streams") }).resolve("b").via)
        assertEquals(listOf("b"), asked)
        assertTrue("W b: the usual ways failed (IOException: no streams), asking as a television" in log, "$log")
    }

    @Test
    fun `a network taken for a robot is only that when the way out fails too`() = runTest {
        val robot = { throw SignInConfirmNotBotException("not a bot") }
        assertEquals("tvhtml5", withWayOut(robot).resolve("a").via, "a television may still be let in")
        assertFailsWith<SignInConfirmNotBotException> { withWayOut(robot, { throw ScriptFailure("no player") }).resolve("b") }
        assertEquals(listOf("a", "b"), asked)
        assertTrue("W b could not be had as a television: ScriptFailure: no player" in log, "$log")
    }

    @Test
    fun `a video is unplayable only when the way out says so as well`() = runTest {
        val gone = { throw ContentNotAvailableException("removed") }
        assertFailsWith<ContentNotAvailableException> { withWayOut(gone, { throw InnertubeRefused("Video unavailable", "ERROR") }).resolve("a") }
        // A way out that is itself broken, or taken for a robot, knows nothing of the video: trying again is worth it
        for (fault in listOf(ScriptFailure("no player"), InnertubeRefused("Sign in to confirm you’re not a bot", "LOGIN_REQUIRED"))) {
            val error = assertFailsWith<IOException> { withWayOut(gone, { throw fault }).resolve("a") }
            assertTrue("Could not get a stream for a" in error.message.orEmpty(), "$error")
        }
    }

    @Test
    fun `a removed video among songs that play is taken at its word but not two in a row`() = runTest {
        var plays = false
        val resolver = withWayOut({ if (plays) resolved("newpipe") else throw ContentNotAvailableException("removed") }, { throw InnertubeRefused("Video unavailable", "ERROR") })
        // Nothing has played yet: it may be the way of asking that YouTube closed
        assertFailsWith<ContentNotAvailableException> { resolver.resolve("first") }
        assertEquals(listOf("first"), asked)
        plays = true
        resolver.resolve("song")
        plays = false
        assertFailsWith<ContentNotAvailableException> { resolver.resolve("removed") }
        assertEquals(listOf("first"), asked, "no work for a video that was simply removed")
        assertFailsWith<ContentNotAvailableException> { resolver.resolve("removed too") }
        assertFailsWith<ContentNotAvailableException> { resolver.resolve("and another") }
        assertEquals(listOf("first", "removed too", "and another"), asked, "it goes on until one plays")
    }

    @Test
    fun `without a network the way out is not asked`() = runTest {
        assertFailsWith<IOException> { withWayOut({ throw IOException("failed", UnknownHostException("www.youtube.com")) }).resolve("x") }
        assertEquals(emptyList(), asked)
    }

    @Test
    fun `a video whose addresses were refused is asked of the way out first`() = runTest {
        assertEquals("tvhtml5", withWayOut({ resolved("newpipe") }).resolve("a", refused = true).via)
        // With no luck there the usual ways are asked after all, and the way out is not asked twice
        assertEquals("newpipe", withWayOut({ resolved("newpipe") }, { throw ScriptFailure("no player") }).resolve("b", refused = true).via)
        assertFailsWith<IllegalStateException> { withWayOut({ error("no streams") }, { throw ScriptFailure("no player") }).resolve("c", refused = true) }
        assertEquals(listOf("a", "b", "c"), asked)
        assertTrue("W c: one address after the other was refused, asking as a television" in log, "$log")
        // A phone that cannot open the locks has the usual ways only
        assertEquals("visionos", QuickFirstResolver({ resolved("visionos") }, Full { resolved("newpipe") }).resolve("d", refused = true).via)
    }
}
