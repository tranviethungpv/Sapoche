package app.sapoche.core

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.jupiter.api.Assumptions.assumeTrue
import kotlin.test.Test

/**
 * Times the ways of getting the streams of a song against the real YouTube, on the same network: NewPipeExtractor, the
 * visionOS client with a new identity each time, and the same with an identity asked for in advance. It only runs with
 * SAPOCHE_NET_BENCH=1 and goes to the network, so `tool/check.sh` leaves it out:
 * `SAPOCHE_NET_BENCH=1 ./gradlew :core:test --tests '*InnertubeBenchTest*' -i`. With SAPOCHE_NET_BENCH=newpipe only
 * NewPipeExtractor is asked, to compare two versions of it (`-Pnewpipe=v0.27.2`) with fewer questions to YouTube.
 */
class InnertubeBenchTest {

    private val songs = listOf(
        "dQw4w9WgXcQ", "bNp9pn0ni3I", "lYBUbBu4W08", "kJQP7kiw5Fk", "9bZkp7q19f0",
        "JGwWNGJdvx8", "fRh_vgS2dFE", "OPf0YbXqDm0", "RgKAFK5djSk", "hT_nvWreIhg",
    )

    private fun median(values: List<Long>) = values.sorted().getOrNull(values.size / 2) ?: -1

    /** What one way gave, and that as a word for the line: a refusal is a result here, not the end of the run. */
    private suspend fun ask(times: MutableList<Long>, way: suspend () -> Resolved): Pair<Resolved?, String> = try {
        val found = way()
        times += found.resolveMs
        found to "${found.resolveMs}ms${if (found.steps.isEmpty()) "" else " (${found.steps})"}"
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        null to "FAILED (${e.javaClass.simpleName}: ${e.message?.lineSequence()?.firstOrNull()?.take(80)})"
    }

    private fun probed(result: ProbeResult?) = result?.let { "${it.headStatus}/${it.midStatus}/${it.tailStatus}" } ?: "-"

    @Test
    fun `how long the streams of ten songs take to get`() = runBlocking {
        val bench = System.getenv("SAPOCHE_NET_BENCH")
        assumeTrue(bench == "1" || bench == "newpipe", "set SAPOCHE_NET_BENCH=1 to ask the real service")
        val probe = Probe()
        val newPipe = NewPipeResolver()
        val viaNewPipe = ArrayList<Long>()
        val viaVisionos = ArrayList<Long>()
        val viaPrefetched = ArrayList<Long>()
        val probeMs = ArrayList<Long>()
        var whole = 0
        // The first lookup of a process also loads the extractor: it is not what a song costs
        ask(ArrayList()) { newPipe.resolve(songs.first()) }

        val transport = OkHttpInnertube()
        val fresh1 = InnertubePlayer(transport = transport)
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        val prefetched by lazy { InnertubePlayer(transport = transport, visitors = PrefetchedVisitors(FreshVisitors(transport = transport), scope)) }
        for (id in songs) {
            val (a, newPipeSays) = ask(viaNewPipe) { newPipe.resolve(id) }
            // A fallback that finds addresses YouTube then refuses is no fallback: its stream is read too
            val np = a?.let { probe.check(it.best) }
            if (np?.ok == true) whole++
            var line = "[bench] $id newpipe=$newPipeSays probe=${probed(np)}"
            if (bench == "1") {
                val (_, freshSays) = ask(viaVisionos) { fresh1.resolve(id) }
                delay(1_500) // a song is not played the moment the one before it was; the next identity has come by then
                val (c, prefetchedSays) = ask(viaPrefetched) { prefetched.resolve(id) }
                val probed = c?.let { probe.check(it.best) }
                probed?.let { probeMs += it.firstByteMs }
                line += " visionos=$freshSays prefetched=$prefetchedSays probe=${probed(probed)} firstByte=${probed?.firstByteMs}ms loudness=${c?.best?.loudnessDb}"
            }
            println(line)
        }
        println("[bench] newpipe got ${viaNewPipe.size} of ${songs.size}, $whole of them whole; visionos ${viaVisionos.size}, prefetched ${viaPrefetched.size}")
        println("[bench] median newpipe=${median(viaNewPipe)}ms visionos=${median(viaVisionos)}ms prefetched=${median(viaPrefetched)}ms firstByte=${median(probeMs)}ms")
        println("[bench] max    newpipe=${viaNewPipe.maxOrNull()}ms visionos=${viaVisionos.maxOrNull()}ms prefetched=${viaPrefetched.maxOrNull()}ms firstByte=${probeMs.maxOrNull()}ms")
    }
}
