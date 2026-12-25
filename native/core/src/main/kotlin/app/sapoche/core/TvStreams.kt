package app.sapoche.core

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.File
import java.io.IOException

/** A script that did not do what it was run for. */
class ScriptFailure(message: String, cause: Throwable? = null) : IOException(message, cause)

/** Evaluates scripts in order in a context of their own, with no network and no files, and gives back the last value as text. */
fun interface ScriptEngine {
    suspend fun run(scripts: List<String>): String
}

/**
 * The streams YouTube gives to televisions: the way out when it turns down the client of [InnertubePlayer], which since its
 * version 0.27 is also the only one that NewPipeExtractor asks. This one needs no account and no token either, but its
 * addresses come locked, and the key is in the player that YouTube's page for televisions loads. yt-dlp's solver
 * (`assets/solver.js`, packed by `app/tool/solver.py`) takes that player apart, which is work of seconds; what is left of it
 * is [kept] on the disk and used for weeks.
 *
 * A television shows an ad first, and for the first half of it (some three seconds) the addresses are refused. A song asked
 * for this way starts that much later, unless it was looked up ahead. The iPhone has the same in `TvStreams.swift`.
 */
class TvStreams(
    private val engine: ScriptEngine,
    private val solver: () -> String,
    private val kept: File,
    private val region: () -> String = { "US" },
    private val client: OkHttpClient = OkHttpDownloader.defaultClient(),
    private val wall: () -> Long = System::currentTimeMillis,
    private val mono: () -> Long = { System.nanoTime() / 1_000_000 },
    private val log: (Char, String) -> Unit = { _, _ -> },
) {
    /** The answer has no title and no artist in it, and nobody asks this way for one. */
    suspend fun resolve(videoId: String): Resolved {
        val began = mono()
        val page = openPage()
        var player = player(page)
        val opened = mono()
        var answer = ask(videoId, page, player)
        if (answer.at("playabilityStatus", "reason").string()?.contains("reload") == true) {
            // The player is older than YouTube puts up with: the one of this page is not
            forget(player)
            player = player(page)
            answer = ask(videoId, page, player)
        }
        val answered = mono()
        InnertubePlayer.checkPlayable(answer)
        val open = try {
            unlocked(answer, player)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // Another build may be one the solver knows, and pages name more than one at a time
            forget(player)
            throw e
        }
        val found = InnertubePlayer.parse(open, videoId, VIA)
        val solved = mono()
        waitUntilOpen(found.best, adMs(answer), answered)
        return found.copy(
            resolveMs = mono() - began,
            steps = "page=${opened - began}ms answer=${answered - opened}ms locks=${solved - answered}ms open=${mono() - answered}ms after the answer",
        )
    }

    // ------------------------------------------------------------------ the page and the answer

    /** The [build] of the player a page loads, like "e03ac44d", where that is, and the identity it gives: a new one for each song. */
    private class Page(val build: String, val address: String, val visitorData: String)

    private class Answered(val code: Int, what: String) : IOException("YouTube answered $code to $what")

    private suspend fun openPage(): Page {
        val text = fetch(Request.Builder().url("$SITE/tv").header("User-Agent", InnertubeClient.TV.userAgent).build(), "the page")
        val address = quoted("PLAYER_JS_URL|jsUrl", text)
        val build = address?.let { Regex("/s/player/([\\w-]+)/").find(it)?.groupValues?.get(1) }
        val visitorData = quoted("VISITOR_DATA|visitorData", text)
        if (build == null || visitorData == null) throw ScriptFailure("YouTube's page for televisions does not name its player")
        return Page(build, address, visitorData)
    }

    private suspend fun ask(videoId: String, page: Page, player: Player): JsonElement {
        val body = buildJsonObject {
            put("context", InnertubeClient.TV.context(region().ifBlank { "US" }, page.visitorData))
            put("videoId", videoId)
            put("contentCheckOk", true)
            put("racyCheckOk", true)
            putJsonObject("playbackContext") {
                putJsonObject("contentPlaybackContext") {
                    put("html5Preference", "HTML5_PREF_WANTS")
                    // The locks of the answer are the ones that this build of the player opens
                    put("signatureTimestamp", player.timestamp)
                }
            }
        }
        val request = Request.Builder().url("$SITE/youtubei/v1/player?prettyPrint=false")
            .apply { InnertubeClient.TV.headers(page.visitorData).forEach { (name, value) -> header(name, value) } }
            .header("Origin", SITE)
            .post(body.toString().toRequestBody("application/json".toMediaType()))
            .build()
        return Json.parseToJsonElement(fetch(request, "player"))
    }

    private suspend fun fetch(request: Request, what: String): String = withContext(Dispatchers.IO) {
        client.newCall(request).execute().use { response ->
            if (!response.isSuccessful) throw Answered(response.code, what)
            response.body.string()
        }
    }

    // ------------------------------------------------------------------ the ad

    /**
     * Returns once [source] can be read, which begins somewhere in the second half of the ad (measured 2026-12-25: 3 to 3.75
     * seconds into one of six). Its first bytes are asked for until they come; throws when they do not by the end of the ad.
     */
    private suspend fun waitUntilOpen(source: AudioSource, adMs: Long, answered: Long) {
        if (adMs <= 0) return
        val request = Request.Builder().url(source.url).header("Range", "bytes=0-1023").header("User-Agent", OkHttpDownloader.USER_AGENT).build()
        var at = answered + adMs / 2
        while (true) {
            delay(at - mono())
            try {
                fetch(request, "the first bytes")
                return
            } catch (e: Answered) {
                if (at > answered + adMs) throw e
                at += (adMs / 12).coerceAtLeast(250)
            }
        }
    }

    // ------------------------------------------------------------------ the player

    /** A build of YouTube's player: its [script] as YouTube has it, until that has been made [ready]. */
    private class Player(val build: String, val timestamp: Int, val sinceMs: Long, var script: String?, var ready: String?)

    /** Held while the player is fetched or made ready, so that songs that ask at the same time wait for one piece of work. */
    private val work = Mutex()
    private var inUse: Player? = null

    private suspend fun player(page: Page): Player = work.withLock {
        inUse?.takeIf { wall() - it.sinceMs < MAX_AGE_MS } ?: (keptPlayer() ?: fetchPlayer(page)).also { inUse = it }
    }

    /** [player] is of no use any more: the next song takes the one its page names. */
    private suspend fun forget(player: Player) = work.withLock {
        if (inUse === player) {
            inUse = null
            kept.delete()
        }
    }

    private suspend fun fetchPlayer(page: Page): Player {
        suspend fun script(address: String) =
            fetch(Request.Builder().url(SITE + address).header("User-Agent", InnertubeClient.TV.userAgent).build(), "the player")
        // A build comes in many shapes, and a page may name any of them: the one for televisions is nearly always there
        val usual = "/s/player/${page.build}/tv-player-ias.vflset/tv-player-ias.js"
        val text = try {
            script(usual)
        } catch (e: Answered) {
            if (page.address == usual) throw e
            script(page.address)
        }
        val timestamp = Regex("signatureTimestamp:(\\d{5,8})").find(text)?.groupValues?.get(1)?.toIntOrNull()
            ?: throw ScriptFailure("the player ${page.build} does not say its timestamp")
        return Player(page.build, timestamp, wall(), text, null)
    }

    /** The code of [player] made ready for the solver: seconds of work, done once and only when there is a lock to open. */
    private suspend fun code(player: Player): String = work.withLock {
        player.ready?.let { return it }
        val began = mono()
        val code = try {
            solve(
                buildJsonObject {
                    put("type", "player")
                    put("player", player.script)
                    putJsonArray("requests") {}
                    put("output_preprocessed", true)
                },
            ).at("preprocessed_player").string() ?: throw ScriptFailure("the solver left nothing of the player")
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            log('E', "player ${player.build} could not be made ready: ${e.message?.take(200)}")
            throw e
        }
        log('K', "player ${player.build} made ready in ${mono() - began}ms, timestamp ${player.timestamp}")
        player.ready = code
        player.script = null
        try {
            withContext(Dispatchers.IO) { kept.writeText("${solverName()}\n${player.build} ${player.timestamp} ${player.sinceMs}\n$code") }
        } catch (e: IOException) {
            log('W', "player ${player.build} could not be kept: ${e.message}")
        }
        code
    }

    /** The player of an earlier run of the app; null when it was made ready by another solver, or is too old. */
    private suspend fun keptPlayer(): Player? = withContext(Dispatchers.IO) {
        val parts = try {
            kept.readText().split("\n", limit = 3)
        } catch (e: IOException) {
            return@withContext null // there is none yet
        }
        val about = parts.getOrNull(1)?.split(" ") ?: return@withContext null
        val timestamp = about.getOrNull(1)?.toIntOrNull()
        val since = about.getOrNull(2)?.toLongOrNull()
        if (timestamp == null || since == null || wall() - since >= MAX_AGE_MS || parts[0] != solverName()) return@withContext null
        Player(about[0], timestamp, since, null, parts.getOrNull(2))
    }

    /** The first line of the solver, which names its version. */
    private fun solverName() = solver().lineSequence().first()

    private suspend fun solve(request: JsonObject): JsonElement {
        val answer = Json.parseToJsonElement(engine.run(listOf(solver(), "solve($request)")))
        if (answer.at("type").string() != "result") throw ScriptFailure("the solver gave no answer")
        return answer
    }

    // ------------------------------------------------------------------ the locks

    /**
     * The [address] of a stream as the answer has it. The `n` in it and the [signature] beside it, which the address calls [name],
     * each stand for another text, which the player works out.
     */
    private class Lock(val address: HttpUrl, val signature: String?, val name: String) {
        val n = address.queryParameter("n")

        /** The address with what [solved] has for the two. */
        fun opened(solved: Map<String, String>): String = address.newBuilder().apply {
            if (n != null) setQueryParameter("n", solved[n])
            if (signature != null) setQueryParameter(name, solved[signature])
        }.build().toString()
    }

    private fun lockOf(format: JsonElement): Lock? {
        val cipher = fields(format.at("signatureCipher").string() ?: "")
        val address = format.at("url").string() ?: cipher.queryParameter("url") ?: return null
        return Lock(address.toHttpUrl(), cipher.queryParameter("s"), cipher.queryParameter("sp") ?: "signature")
    }

    /** [answer] with the address of every stream opened. */
    private suspend fun unlocked(answer: JsonElement, player: Player): JsonElement {
        val streaming = answer.at("streamingData") as? JsonObject ?: return answer
        val formats = streaming["adaptiveFormats"].elements()
        val locks = formats.map(::lockOf)
        val n = locks.mapNotNull { it?.n }.toSet()
        val signatures = locks.mapNotNull { it?.signature }.toSet()
        if (n.isEmpty() && signatures.isEmpty()) return answer
        val code = code(player)
        val answers = solve(
            buildJsonObject {
                put("type", "preprocessed")
                put("preprocessed_player", code)
                putJsonArray("requests") {
                    for ((kind, challenges) in listOf("n" to n, "sig" to signatures)) addJsonObject {
                        put("type", kind)
                        put("challenges", JsonArray(challenges.map(::JsonPrimitive)))
                    }
                }
            },
        ).at("responses").elements()
        val solved = HashMap<String, String>()
        for (one in answers) {
            one.at("error").string()?.let { throw ScriptFailure("the locks of player ${player.build} did not open: ${it.take(120)}") }
            (one.at("data") as? JsonObject)?.forEach { (locked, key) -> key.string()?.let { solved[locked] = it } }
        }
        // What the solver cannot work out comes back as it was, at the end of something else or by itself
        if (!n.all { locked -> solved[locked].let { !it.isNullOrEmpty() && !it.endsWith(locked) } } || !signatures.all { !solved[it].isNullOrEmpty() }) {
            throw ScriptFailure("the locks of player ${player.build} did not open")
        }
        val open = formats.zip(locks) { format, lock ->
            if (lock == null) format else JsonObject((format as JsonObject) + ("url" to JsonPrimitive(lock.opened(solved))))
        }
        return JsonObject((answer as JsonObject) + ("streamingData" to JsonObject(streaming + ("adaptiveFormats" to JsonArray(open)))))
    }

    companion object {
        const val VIA = "tvhtml5"
        private const val SITE = "https://www.youtube.com"
        private const val LONGEST_AD_MS = 60_000L

        /**
         * How long a player is used, whichever one the pages name meanwhile: two pages in a row may name two (YouTube tries a
         * new one on some), and YouTube answers for a player of five months ago as for today's (measured 2026-12-25).
         */
        private const val MAX_AGE_MS = 30 * 24 * 60 * 60 * 1000L

        /** How long the ads take that come before the video, or the time until they could be skipped. */
        internal fun adMs(answer: JsonElement): Long {
            val placed = answer.at("adPlacements").elements().map { it.at("adPlacementRenderer") }
                .filter { it.at("config", "adPlacementConfig", "kind").string() == "AD_PLACEMENT_KIND_START" }.map { it.at("renderer") }
            val slots = answer.at("adSlots").elements().map { it.at("adSlotRenderer") }
                .filter { it.at("adSlotMetadata", "triggerEvent").string() == "SLOT_TRIGGER_EVENT_BEFORE_CONTENT" }
                .map { it.at("fulfillmentContent", "fulfilledLayout", "playerBytesAdLayoutRenderer", "renderingContent") }
            val sequences = slots.flatMap { it.at("playerBytesSequentialLayoutRenderer", "sequentialLayouts").elements() }
                .map { it.at("playerBytesAdLayoutRenderer", "renderingContent") }
            return (placed + slots + sequences).map { it.at("instreamVideoAdRenderer") }.sumOf { ad ->
                ad.at("skipOffsetMilliseconds").string()?.toLongOrNull()
                    ?: fields(ad.at("playerVars").string() ?: "").queryParameter("length_seconds")?.toLongOrNull()?.times(1000) ?: 0
            }.coerceIn(0, LONGEST_AD_MS)
        }

        /** The fields of [text], which is the query of an address without the address. */
        private fun fields(text: String): HttpUrl = "$SITE/?$text".toHttpUrl()

        /** The text in quotes that follows one of the [names] in a page, as JSON has it. */
        private fun quoted(names: String, text: String): String? =
            Regex("\"(?:$names)\"\\s*:\\s*(\"(?:[^\"\\\\]|\\\\.)*\")").find(text)?.let { Json.parseToJsonElement(it.groupValues[1]).string() }
    }
}
