package app.sapoche.core

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.add
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.Interceptor
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.Buffer
import org.junit.jupiter.api.Assumptions.assumeTrue
import org.junit.jupiter.api.io.TempDir
import java.io.File
import java.util.Collections
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** V8, which is what Android's sandbox runs too, by way of Node; [find] gives null on a computer without it. */
internal class NodeScripts(private val node: File) : ScriptEngine {
    override suspend fun run(scripts: List<String>): String = withContext(Dispatchers.IO) {
        val errors = File.createTempFile("node", ".txt")
        try {
            val process = ProcessBuilder(node.path, "-e", RUNNER).redirectError(errors).start()
            process.outputStream.writer().use { out -> out.write(buildJsonArray { scripts.forEach { add(it) } }.toString()) }
            val said = process.inputStream.reader().readText()
            if (process.waitFor() != 0) throw ScriptFailure(errors.readLines().firstOrNull { "Error" in it } ?: "node failed")
            said
        } finally {
            errors.delete()
        }
    }

    companion object {
        private const val RUNNER = "const vm = require('vm'), context = vm.createContext({}); let last; " +
            "for (const script of JSON.parse(require('fs').readFileSync(0, 'utf8'))) last = vm.runInContext(script, context); process.stdout.write(String(last))"

        fun find(): NodeScripts? = (listOfNotNull(System.getenv("NODE_BIN")) + System.getenv("PATH").orEmpty().split(":"))
            .map { File(it, "node") }.firstOrNull { it.canExecute() }?.let(::NodeScripts)
    }
}

/** The mirror of `TvStreamsTests.swift`, over the same answer. */
class TvStreamsTest {
    @TempDir
    lateinit var folder: File

    private val log = Collections.synchronizedList(ArrayList<String>())

    /** YouTube as a television sees it: a page that names the player [build], the player, and the locked answer. */
    private inner class YouTube(private val build: String = "e03ac44d", shape: String = "tv-player-ias.vflset\\/tv-player-ias.js") : Interceptor {
        var page = """<script>ytcfg.set({"PLAYER_JS_URL":"\/s\/player\/$build\/$shape","VISITOR_DATA":"CgtNYWRl\u003dVXA%3D"});</script>"""
        var tvShape = 200
        val once = ArrayDeque<String>()
        var answer = fixture("player_tv")
        var refusals = 0
        val calls: MutableList<Request> = Collections.synchronizedList(ArrayList())
        val reads get() = calls.filter { it.url.host.endsWith("googlevideo.com") }
        val players get() = calls.count { "/s/player/" in it.url.encodedPath }
        val pages get() = calls.count { it.url.encodedPath == "/tv" }

        override fun intercept(chain: Interceptor.Chain): Response {
            val request = chain.request()
            calls += request
            val path = request.url.encodedPath
            val (code, text) = when {
                path == "/tv" -> 200 to page
                path == "/s/player/$build/tv-player-ias.vflset/tv-player-ias.js" -> tvShape to PLAYER
                path.startsWith("/s/player/$build/") -> 200 to PLAYER
                path == "/youtubei/v1/player" -> 200 to (once.removeFirstOrNull() ?: answer)
                request.url.host.endsWith("googlevideo.com") -> (if (reads.size <= refusals) 403 else 206) to "bytes"
                else -> 500 to ""
            }
            return Response.Builder().request(request).protocol(Protocol.HTTP_1_1).code(code).message("").body(text.toResponseBody()).build()
        }
    }

    /** The scripts of the solver, answered by hand: what is locked is turned round and gets an exclamation mark. */
    private fun byHand(work: MutableList<String> = ArrayList(), ready: String = "READY", solve: (String) -> String = { it.reversed() + "!" }) = ScriptEngine { scripts ->
        val request = Json.parseToJsonElement(scripts.last().removeSurrounding("solve(", ")"))
        if (request.at("type").string() == "player") {
            work += "prepare"
            return@ScriptEngine buildJsonObject { put("type", "result"); putJsonArray("responses") {}; put("preprocessed_player", ready) }.toString()
        }
        work += "solve ${request.at("preprocessed_player").string()}"
        buildJsonObject {
            put("type", "result")
            putJsonArray("responses") {
                for (asked in request.at("requests").elements()) addJsonObject {
                    put("type", "result")
                    putJsonObject("data") { asked.at("challenges").elements().mapNotNull { it.string() }.forEach { put(it, solve(it)) } }
                }
            }
        }.toString()
    }

    private var wall = 1_798_200_000_000

    private fun TestScope.streams(youTube: YouTube, engine: ScriptEngine, solver: String = "// solver 1\nrest") = TvStreams(
        engine, { solver }, File(folder, "player.txt"), region = { "VN" }, client = OkHttpClient.Builder().addInterceptor(youTube).build(),
        wall = { wall }, mono = { currentTime }, log = { level, line -> log += "$level $line" },
    )

    // ------------------------------------------------------------------ a song

    @Test
    fun `a song is asked for as the television that YouTube's page makes of us`() = runTest {
        val youTube = YouTube()
        val found = streams(youTube, byHand()).resolve(ID)

        assertEquals(
            listOf("/tv", "/s/player/e03ac44d/tv-player-ias.vflset/tv-player-ias.js", "/youtubei/v1/player"),
            youTube.calls.take(3).map { it.url.encodedPath },
        )
        assertTrue(youTube.calls.take(3).all { it.header("User-Agent") == InnertubeClient.TV.userAgent }, "always the same television")
        val asked = youTube.calls[2]
        assertEquals("7", asked.header("X-YouTube-Client-Name"))
        assertEquals("https://www.youtube.com", asked.header("Origin"))
        assertEquals("CgtNYWRl=VXA%3D", asked.header("X-Goog-Visitor-Id"), "the identity of the page, as JSON has it")
        val body = Json.parseToJsonElement(Buffer().also { asked.body!!.writeTo(it) }.readUtf8())
        assertEquals(ID, body.at("videoId").string())
        val client = body.at("context", "client")
        assertEquals(listOf("TVHTML5", "Samsung", "CgtNYWRl=VXA%3D", "VN"), listOf("clientName", "deviceMake", "visitorData", "gl").map { client.at(it).string() })
        assertEquals("20802", body.at("playbackContext", "contentPlaybackContext", "signatureTimestamp").string(), "the locks are the ones of this player")

        assertEquals(listOf(251, 140, 249), found.all.map { it.itag })
        assertEquals(listOf(136, 247), found.videos.map { it.itag }.sorted())
        assertEquals(2.29, found.best.loudnessDb!!, 0.001)
        assertEquals(213, found.track.durationSec)
        assertEquals("tvhtml5", found.via)
        assertTrue(Regex("page=\\d+ms answer=\\d+ms locks=\\d+ms open=\\d+ms after the answer").matches(found.steps), found.steps)
    }

    @Test
    fun `the addresses are opened and the rest of them is left alone`() = runTest {
        val found = streams(YouTube(), byHand()).resolve(ID)
        val open = found.all.first { it.itag == 140 }.url
        fun fields(url: String) = url.toHttpUrl().let { address -> address.queryParameterNames.associateWith { address.queryParameter(it) } }
        val locked = "https://rr1---sn-test.googlevideo.com/videoplayback?expire=1798214489&ei=madeUp&ip=192.0.2.1&itag=140&source=youtube" +
            "&mime=audio%2Fmp4&clen=5818745&c=TVHTML5&sparams=expire%2Cei%2Cip%2Citag&lsig=madeUp%3D%3D"
        assertEquals(fields(locked) + mapOf("n" to "24-NdekcoL!", "sig" to "=erutangis_041-dekcoL=!"), fields(open))
        assertTrue(open.startsWith("https://rr1---sn-test.googlevideo.com/videoplayback?expire=1798214489&"), open)
        assertTrue("sparams=expire%2Cei%2Cip%2Citag" in open, open)
    }

    @Test
    fun `the solver of the app opens the locks`() = runTest {
        val node = NodeScripts.find()
        assumeTrue(node != null, "no Node here")
        val found = streams(YouTube(), node!!, solver = SOLVER.readText()).resolve(ID)
        val address = found.all.first { it.itag == 140 }.url.toHttpUrl()
        assertEquals("24-NdekcoLx", address.queryParameter("n"))
        assertEquals("rutangis_041-dekcoL=", address.queryParameter("sig"), "turned round, without its first two letters")
        assertEquals("audio/mp4", address.queryParameter("mime"))
    }

    // ------------------------------------------------------------------ the player

    @Test
    fun `a player is made ready once and kept for the next run of the app`() = runTest {
        val youTube = YouTube()
        val work = ArrayList<String>()
        val first = streams(youTube, byHand(work))
        first.resolve(ID)
        first.resolve(ID)
        assertEquals(listOf("prepare", "solve READY", "solve READY"), work)
        // The app was closed and opened again
        streams(youTube, byHand(work)).resolve(ID)
        assertEquals(1, work.count { it == "prepare" })
        assertEquals(1, youTube.players, "the script came once")
        assertEquals(3, youTube.pages, "each song has an identity of its own")
        // The same player by another solver is another thing
        streams(youTube, byHand(work), solver = "// solver 2\nrest").resolve(ID)
        assertEquals(2, work.count { it == "prepare" })
    }

    @Test
    fun `a player is used for weeks whichever one the pages name`() = runTest {
        val work = ArrayList<String>()
        streams(YouTube(), byHand(work, "FIRST")).resolve(ID)
        // Two pages in a row may name two players
        val youTube = YouTube("f1a2b3c4")
        val later = streams(youTube, byHand(work, "SECOND"))
        wall += 29 * DAY_MS
        later.resolve(ID)
        assertEquals(listOf("prepare", "solve FIRST", "solve FIRST"), work)
        assertEquals(0, youTube.players)
        // In the end it is replaced, in an app that has been open all the while too
        wall += 2 * DAY_MS
        later.resolve(ID)
        assertEquals(listOf("prepare", "solve SECOND"), work.takeLast(2))
        streams(youTube, byHand(work, "THIRD")).resolve(ID)
        assertEquals("solve SECOND", work.last(), "and the new one is kept")
    }

    @Test
    fun `a player that is too old for YouTube is replaced and the song plays`() = runTest {
        val work = ArrayList<String>()
        streams(YouTube(), byHand(work, "OLD")).resolve(ID)
        val youTube = YouTube("f1a2b3c4")
        youTube.once += """{"playabilityStatus":{"status":"UNPLAYABLE","reason":"The page needs to be reloaded."}}"""
        assertEquals("tvhtml5", streams(youTube, byHand(work, "NEW")).resolve(ID).via)
        assertEquals(listOf("prepare", "solve OLD", "prepare", "solve NEW"), work)
        assertEquals(1, youTube.pages)
    }

    @Test
    fun `a player whose locks do not open is not used for the next song`() = runTest {
        val work = ArrayList<String>()
        assertFailsWith<ScriptFailure> { streams(YouTube(), byHand(work, "FIRST") { "" }).resolve(ID) }
        streams(YouTube("f1a2b3c4"), byHand(work, "SECOND")).resolve(ID)
        assertEquals(listOf("prepare", "solve FIRST", "prepare", "solve SECOND"), work)
    }

    @Test
    fun `what was only half written to the disk is made again`() = runTest {
        val work = ArrayList<String>()
        for (torn in listOf("", "// solver 1", "// solver 1\ne03ac44d", "// solver 1\ne03ac44d 20802 $wall")) {
            File(folder, "player.txt").writeText(torn)
            streams(YouTube(), byHand(work)).resolve(ID)
        }
        assertEquals(4, work.count { it == "prepare" })
    }

    @Test
    fun `songs asked for at the same time share the work`() = runTest {
        val youTube = YouTube()
        val work = Collections.synchronizedList(ArrayList<String>())
        val hand = byHand(work)
        val streams = streams(youTube, { scripts -> delay(30); hand.run(scripts) })
        List(3) { async { streams.resolve(ID) } }.awaitAll()
        assertEquals(1, work.count { it == "prepare" })
        assertEquals(1, youTube.players)
    }

    @Test
    fun `a page that names another shape of the player is believed when the one for televisions is not there`() = runTest {
        val youTube = YouTube(shape = "player_ias.vflset\\/en_US\\/base.js").apply { tvShape = 404 }
        assertEquals("tvhtml5", streams(youTube, byHand()).resolve(ID).via)
        assertEquals("/s/player/e03ac44d/player_ias.vflset/en_US/base.js", youTube.calls[2].url.encodedPath)
    }

    // ------------------------------------------------------------------ what goes wrong

    @Test
    fun `a video that does not play says so at once`() = runTest {
        val youTube = YouTube().apply { answer = fixture("player_unplayable") }
        val work = ArrayList<String>()
        assertTrue(assertFailsWith<InnertubeRefused> { streams(youTube, byHand(work)).resolve("gone") }.unplayable)
        assertEquals(emptyList(), work, "nothing is worked out for a video that has no streams")
        assertEquals(0, currentTime, "and nothing is waited for")
        youTube.answer = """{"playabilityStatus":{"status":"LOGIN_REQUIRED","reason":"Sign in to confirm you’re not a bot"}}"""
        assertFalse(assertFailsWith<InnertubeRefused> { streams(youTube, byHand(work)).resolve("x") }.unplayable, "that is not about the video")
        youTube.answer = """{"playabilityStatus":{"status":"OK"},"videoDetails":{"isLive":true}}"""
        assertTrue(assertFailsWith<InnertubeRefused> { streams(youTube, byHand(work)).resolve("live") }.unplayable)
    }

    @Test
    fun `a lock the solver cannot open is a failure and not an address`() = runTest {
        // What a solver that does not know the player gives: the lock at the end of something else, the lock itself, nothing
        for (wrong in listOf("enhanced_except_LockedN-42", "LockedN-42", "")) {
            assertFailsWith<ScriptFailure>(wrong) { streams(YouTube(), byHand { if (it.startsWith("LockedN")) wrong else "fine" }).resolve(ID) }
        }
    }

    @Test
    fun `a player that could not be made ready does not stand in the way of the next song`() = runTest {
        val hand = byHand()
        var failures = 1
        val streams = streams(YouTube(), { scripts -> if (failures-- > 0) throw ScriptFailure("unexpected structure") else hand.run(scripts) })
        assertFailsWith<ScriptFailure> { streams.resolve(ID) }
        streams.resolve(ID)
        assertEquals(listOf("E player e03ac44d could not be made ready: unexpected structure", "K player e03ac44d made ready in 0ms, timestamp 20802"), log)
    }

    @Test
    fun `a page without a player is a failure`() = runTest {
        assertFailsWith<ScriptFailure> { streams(YouTube().apply { page = "<html>Before you continue</html>" }, byHand()).resolve(ID) }
    }

    // ------------------------------------------------------------------ the ad

    @Test
    fun `a song is ready as soon as its address can be read`() = runTest {
        val youTube = YouTube().apply { refusals = 2 }
        streams(youTube, byHand()).resolve(ID)
        assertEquals(List(3) { "bytes=0-1023" }, youTube.reads.map { it.header("Range") })
        assertTrue(youTube.reads.all { it.header("User-Agent") == OkHttpDownloader.USER_AGENT }, "as the player will read it")
        assertEquals(4_000, currentTime, "half of an ad of six seconds, then every half a second")
    }

    @Test
    fun `an address that is still refused after the ad is a failure`() = runTest {
        val youTube = YouTube().apply { refusals = Int.MAX_VALUE }
        assertFails403 { streams(youTube, byHand()).resolve(ID) }
        assertEquals(8, youTube.reads.size, "from the middle of the ad until a little after it")
    }

    private suspend fun assertFails403(block: suspend () -> Unit) {
        val error = runCatching { block() }.exceptionOrNull()
        assertTrue("403" in assertNotNull(error).message.orEmpty(), "$error")
    }

    @Test
    fun `a song without an ad is not waited for`() = runTest {
        val youTube = YouTube().apply { answer = answer.replace("AD_PLACEMENT_KIND_START", "AD_PLACEMENT_KIND_MIDDLE") }
        streams(youTube, byHand()).resolve(ID)
        assertEquals(0, currentTime)
        assertEquals(0, youTube.reads.size)
    }

    @Test
    fun `the wait is the ads before the video, or the time until they can be skipped`() {
        fun ms(text: String) = TvStreams.adMs(Json.parseToJsonElement(text))
        fun ad(fields: String) = """{"instreamVideoAdRenderer":{$fields}}"""
        assertEquals(6_000, ms(fixture("player_tv")), "not the one at the end")
        assertEquals(0, ms("{}"))
        val placement = """{"adPlacements":[{"adPlacementRenderer":{"config":{"adPlacementConfig":{"kind":"AD_PLACEMENT_KIND_START"}},""" +
            """"renderer":${ad(""""skipOffsetMilliseconds":5000,"playerVars":"length_seconds=30"""")}}}]}"""
        assertEquals(5_000, ms(placement), "it can be skipped after five")
        fun layout(content: String) = """"playerBytesAdLayoutRenderer":{"renderingContent":$content}"""
        val sequence = """{"playerBytesSequentialLayoutRenderer":{"sequentialLayouts":[{${layout(ad(""""playerVars":"length_seconds=6""""))}},""" +
            """{${layout(ad(""""playerVars":"length_seconds=15""""))}}]}}"""
        val slot = """{"adSlots":[{"adSlotRenderer":{"adSlotMetadata":{"triggerEvent":"SLOT_TRIGGER_EVENT_BEFORE_CONTENT"},""" +
            """"fulfillmentContent":{"fulfilledLayout":{${layout(sequence)}}}}}]}"""
        assertEquals(21_000, ms(slot), "one after the other")
        assertEquals(0, ms(slot.replace("BEFORE_CONTENT", "AFTER_CONTENT")))
        assertEquals(60_000, ms(placement.replace("5000", "86400000")), "no song waits for ever")
    }

    // ------------------------------------------------------------------ the real thing

    /**
     * Ten songs of the real YouTube by the code of the app, each read at five places the way the player reads them:
     * `SAPOCHE_NET_BENCH=tv ./gradlew :core:test --tests '*TvStreamsTest*' -i`. It goes to the network, so the suites leave it out.
     */
    @Test
    fun `ten songs of the real YouTube are whole`() = runBlocking {
        assumeTrue(System.getenv("SAPOCHE_NET_BENCH") == "tv", "set SAPOCHE_NET_BENCH=tv to ask the real service")
        val client = OkHttpDownloader.defaultClient()
        val streams = TvStreams(assertNotNull(NodeScripts.find()), SOLVER::readText, File(folder, "player.txt"), region = { "VN" }, client = client, log = { level, line -> println("[bench] $level $line") })
        fun status(source: AudioSource, at: Long): Int = client.newCall(
            Request.Builder().url(source.url).header("User-Agent", OkHttpDownloader.USER_AGENT)
                .header("Range", "bytes=$at-${minOf(at + 8_191, source.contentLength - 1)}").build(),
        ).execute().use { it.body.bytes(); it.code }
        var whole = 0
        for (id in SONGS) {
            try {
                val found = streams.resolve(id)
                val size = found.best.contentLength
                val reads = listOf(0, 8_192, 1_000_000, size / 2, size - 8_192).map { status(found.best, it) }
                if (reads.all { it == 206 }) whole++
                println("[bench] $id ${found.resolveMs}ms (${found.steps}) itag=${found.best.itag} ${reads.joinToString("/")} audio=${found.all.map { it.itag }} videos=${found.videos.size}")
            } catch (e: Exception) {
                println("[bench] $id FAILED: $e")
            }
        }
        println("[bench] $whole of ${SONGS.size} whole")
    }

    private companion object {
        const val ID = "dQw4w9WgXcQ"
        const val DAY_MS = 24 * 60 * 60 * 1000L
        val SONGS = listOf(
            "dQw4w9WgXcQ", "bNp9pn0ni3I", "lYBUbBu4W08", "kJQP7kiw5Fk", "9bZkp7q19f0",
            "JGwWNGJdvx8", "fRh_vgS2dFE", "OPf0YbXqDm0", "RgKAFK5djSk", "hT_nvWreIhg",
        )

        /** The solver the app carries, wherever Gradle runs the test from. */
        val SOLVER: File = generateSequence(File("").absoluteFile) { it.parentFile }.map { File(it, "app/assets/solver.js") }.first { it.exists() }

        fun fixture(name: String) = checkNotNull(TvStreamsTest::class.java.getResource("/player/$name.json")) { "missing $name" }.readText()

        /**
         * A player with the parts the solver looks for, and the two locks of it: `n` is turned round and gets an x, the signature
         * is turned round and loses two letters.
         */
        val PLAYER = """
            var _yt_player={};(function(g){var window=this;
            var U=function(a){this.a=a;this.b={}};
            U.prototype.set=function(k,v){this.b[k]=v};
            U.prototype.get=function(k){return this.b[k]};
            U.prototype.clone=function(){var c=new U(this.a);for(var k in this.b)c.b[k]=this.b[k];return c};
            U.prototype.W=function(){var n=this.b.n;n&&(this.b.n=n.split("").reverse().join("")+"x")};
            var S=function(a){a=a.split("");a.reverse();a.splice(0,2);return a.join("")};
            var F=function(a,b,c){var u=new U(a);u.set("alr","yes");c&&u.set(b,encodeURIComponent(S(decodeURIComponent(c))));return u};
            g.cfg={signatureTimestamp:20802};g.F=F;})(_yt_player);
        """.trimIndent()
    }
}
