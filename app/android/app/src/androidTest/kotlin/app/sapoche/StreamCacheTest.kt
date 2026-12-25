package app.sapoche

import app.sapoche.core.AudioSource
import app.sapoche.core.InnertubePlayer
import app.sapoche.core.PlaylistRef
import app.sapoche.core.Playlist
import app.sapoche.core.Probe
import app.sapoche.core.ProbeResult
import app.sapoche.core.Resolved
import app.sapoche.core.StreamResolver
import app.sapoche.core.TrackInfo
import app.sapoche.sync.LoadFailure
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.schabi.newpipe.extractor.exceptions.SignInConfirmNotBotException
import java.util.Collections
import java.util.concurrent.atomic.AtomicInteger

class StreamCacheTest {

    private class Resolver(private val via: String) : StreamResolver {
        val asked = AtomicInteger()
        @Volatile var turnedAway = false

        /** Which way each resolve asked first. */
        val ways: MutableList<String> = Collections.synchronizedList(ArrayList())

        override suspend fun resolve(videoId: String, refused: Boolean): Resolved {
            ways += if (refused) "way out" else "usual"
            return resolve(videoId)
        }

        override suspend fun resolve(videoId: String): Resolved {
            val n = asked.incrementAndGet()
            if (turnedAway) throw SignInConfirmNotBotException("not a bot")
            val source = AudioSource("https://example.invalid/$videoId/$n", "M4A", 128, 1000, 140)
            return Resolved(TrackInfo(videoId, "t", "a", null, 60), source, listOf(source), 1, via = via)
        }

        override suspend fun search(query: String, limit: Int, songsOnly: Boolean) = emptyList<TrackInfo>()
        override suspend fun searchPlaylists(query: String, limit: Int) = emptyList<PlaylistRef>()
        override suspend fun playlist(playlistId: String, limit: Int) = Playlist("", emptyList())
        override suspend fun related(videoId: String, limit: Int) = emptyList<TrackInfo>()
        override suspend fun suggest(query: String) = emptyList<String>()
    }

    /** A probe that answers when the test says so, with the statuses it is given. */
    private class Gate(var status: Int = 206) : Probe() {
        val release = CompletableDeferred<Unit>()
        val started = CompletableDeferred<Unit>()

        override suspend fun check(source: AudioSource, userAgent: String): ProbeResult {
            started.complete(Unit)
            release.await()
            return ProbeResult(status, status, status, 1000, 5)
        }
    }

    @Test
    fun anAddressOfTheAppApiIsUsedBeforeItsProbeIsDone() {
        val resolver = Resolver(InnertubePlayer.VIA)
        val gate = Gate()
        val cache = StreamCache(resolver, gate)
        // The probe is held back, and the address comes all the same
        assertEquals("https://example.invalid/a/1", cache.get("a"))
        assertEquals(1, resolver.asked.get())
        gate.release.complete(Unit)
    }

    @Test
    fun anAddressTheProbeFindsBrokenIsForgottenAndTheNextAskResolvesAgain() = runBlocking {
        val resolver = Resolver(InnertubePlayer.VIA)
        val gate = Gate(status = 403)
        val cache = StreamCache(resolver, gate)
        assertEquals("https://example.invalid/a/1", cache.get("a"))
        gate.started.await()
        gate.release.complete(Unit)
        // The probe runs beside the caller: wait for it to have its say
        var url = cache.get("a")
        repeat(100) {
            if (url.endsWith("/2")) return@repeat
            Thread.sleep(20)
            url = cache.get("a")
        }
        assertEquals("https://example.invalid/a/2", url)
    }

    @Test
    fun anAddressOfTheSlowWayWaitsForItsProbe() {
        val resolver = Resolver("newpipe")
        val gate = Gate()
        gate.release.complete(Unit)
        val cache = StreamCache(resolver, gate)
        assertEquals("https://example.invalid/a/1", cache.get("a"))
        assertTrue(gate.started.isCompleted)
    }

    @Test
    fun anAddressOfTheSlowWayThatFailsItsProbeIsResolvedAgain() {
        val resolver = Resolver("newpipe")
        val gate = Gate(status = 403)
        gate.release.complete(Unit)
        val cache = StreamCache(resolver, gate)
        try {
            cache.get("a")
        } catch (e: StreamCache.ResolveFailed) {
            assertEquals(3, resolver.asked.get())
            return
        }
        throw AssertionError("a broken address must not be handed out")
    }

    @Test
    fun aNetworkYouTubeTurnsAwayIsAskedOnceASongAndNothingIsLookedUpAhead() {
        val resolver = Resolver(InnertubePlayer.VIA)
        val gate = Gate()
        gate.release.complete(Unit)
        val cache = StreamCache(resolver, gate)
        resolver.turnedAway = true
        val failure = runCatching { cache.get("a") }.exceptionOrNull()
        assertEquals(LoadFailure.Reason.BLOCKED, LoadFailure.of(failure)?.reason)
        assertEquals("not three times", 1, resolver.asked.get())

        cache.warm(listOf("b", "c"))
        Thread.sleep(300)
        assertEquals("songs nobody has touched wait", 1, resolver.asked.get())

        // A song that is asked for by hand is tried, and once one gets through the rest is as before
        resolver.turnedAway = false
        assertEquals("https://example.invalid/d/2", cache.get("d"))
        cache.warm(listOf("b"))
        repeat(100) { if (resolver.asked.get() < 3) Thread.sleep(20) }
        assertEquals(3, resolver.asked.get())
    }

    @Test
    fun aVideoWhoseAddressesAreRefusedThreeTimesInARowIsAskedForAnotherWay() {
        val resolver = Resolver(InnertubePlayer.VIA)
        val cache = StreamCache(resolver, Gate())
        repeat(3) {
            cache.get("a")
            cache.refused("a")
            // The player and the probe may each find the same address broken
            cache.refused("a")
        }
        cache.get("b")
        assertEquals("another video is not to blame", List(4) { "usual" }, resolver.ways)
        cache.get("a")
        assertEquals("way out", resolver.ways.last())
        cache.get("a")
        assertEquals("and that address is kept", 5, resolver.ways.size)
        // Refused as well: the usual way has its turn again
        cache.refused("a")
        cache.get("a")
        assertEquals("usual", resolver.ways.last())
    }

    @Test
    fun anAddressThatIsOnlyDroppedSaysNothingAgainstTheWay() {
        val resolver = Resolver(InnertubePlayer.VIA)
        val cache = StreamCache(resolver, Gate())
        repeat(5) {
            cache.get("a")
            cache.invalidate("a")
        }
        assertEquals(List(5) { "usual" }, resolver.ways)
    }

    @Test
    fun whatTheProbeFindsCountsAndAWholeAddressStartsTheCountAgain() {
        val resolver = Resolver("newpipe")
        val gate = Gate(status = 403)
        gate.release.complete(Unit)
        val cache = StreamCache(resolver, gate)
        assertTrue(runCatching { cache.get("a") }.isFailure)
        assertTrue(runCatching { cache.get("a") }.isFailure)
        assertEquals(listOf("usual", "usual", "usual", "way out", "usual", "usual"), resolver.ways)

        val quick = Resolver(InnertubePlayer.VIA)
        val whole = Gate()
        whole.release.complete(Unit)
        val other = StreamCache(quick, whole)
        repeat(5) {
            other.get("a")
            other.refused("a")
            other.get("a")
            // The probe runs beside the caller: it gets the time to find this one whole
            Thread.sleep(100)
            other.invalidate("a")
        }
        assertEquals(List(10) { "usual" }, quick.ways)
    }
}
