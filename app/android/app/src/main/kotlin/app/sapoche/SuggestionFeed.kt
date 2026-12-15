package app.sapoche

import app.sapoche.core.MusicFeed
import app.sapoche.core.StreamResolver
import app.sapoche.sync.ArtistScore
import app.sapoche.sync.Blocklist
import app.sapoche.sync.ListenSource
import app.sapoche.sync.Stamped
import app.sapoche.sync.Suggestions
import app.sapoche.sync.Taste
import app.sapoche.sync.TasteMarks
import app.sapoche.sync.TrackRef
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/**
 * What to offer to play. YouTube lists related songs beside any song, so suggestions come from a few songs the
 * person loves most (the seeds, chosen by [Taste] from what they heard, liked and left after a few seconds). The
 * lists are kept for [FRESH_MS], so opening the app shows them at once, even offline, and the network is only used
 * to renew them.
 */
class SuggestionFeed(
    private val store: LibraryStore,
    private val resolver: StreamResolver,
    private val music: MusicFeed,
    private val now: () -> Long = System::currentTimeMillis,
    private val log: (String) -> Unit = {},
) {
    private val renewing = Mutex()
    private val tasteLock = Any()
    private var cachedTaste: Taste? = null
    private var cachedAim = Suggestions.NewArtistAim(5, 0, 0, 0, enough = false)
    private var cachedTasteVersion = -1L
    private var cachedTasteAt = 0L

    /** Weighing everything the person heard is work for the CPU: never on the caller's thread, which may draw the UI. */
    private suspend fun <T> work(block: suspend () -> T): T = withContext(Dispatchers.Default) { block() }

    /** What the library says about the person, as of now. */
    private suspend fun taste(): Taste {
        val version = store.tasteVersion
        val at = now()
        synchronized(tasteLock) {
            val kept = cachedTaste
            if (kept != null && cachedTasteVersion == version && kotlin.math.abs(at - cachedTasteAt) < TASTE_TTL_MS) {
                return kept
            }
        }
        val marks = store.tasteMarks()
        val allListens = store.listens()
        val allSkipped = store.skipped()
        val built = Taste(
            // The songs a new person started with count as heard when they were chosen
            // A song left before half of it counts for less than one heard further
            heard = allListens.map { Stamped(it.track, it.at, ListenSource.weight(it.source) * Taste.share(it.playedPct)) } +
                marks.filter { it.kind == TasteMarks.STARTER }.mapNotNull { TasteMarks.starter(it.label, it.at) },
            liked = store.liked().map { Stamped(it.track, it.at) },
            skipped = allSkipped.map { Stamped(it.track, it.at, ListenSource.skipWeight(it.source)) },
            now = at,
            quietSongs = marks.filter { it.kind == TasteMarks.QUIET_SONG }.map { it.key }.toSet(),
            quietArtists = marks.filter { it.kind == TasteMarks.QUIET_ARTIST }.map { it.key }.toSet(),
        )
        val aim = Suggestions.newArtistAim(
            heard = allListens.map { Triple(it.track.artist, it.at, it.source) },
            skipped = allSkipped.map { Triple(it.track.artist, it.at, it.source) },
            now = at,
        )
        if (aim.enough) {
            log("new artists aim at 1 in ${aim.every} (heard ${aim.newHeardPct}% of new, ${aim.knownHeardPct}% of known, ${aim.total} songs)")
        } else {
            EventLog.w("suggest", "new artists keep default 1 in ${aim.every} (only ${aim.total} suggested songs in 30d)")
        }
        synchronized(tasteLock) {
            if (store.tasteVersion == version) {
                cachedTaste = built
                cachedAim = aim
                cachedTasteVersion = version
                cachedTasteAt = at
            }
        }
        return built
    }

    private suspend fun blocklist(): Blocklist {
        val blocked = store.blocked()
        return Blocklist(
            songs = blocked.filter { it.kind == SONG }.map { it.key }.toSet(),
            artists = blocked.filter { it.kind == ARTIST }.map { it.key }.toSet(),
        )
    }

    /** The lists kept for [seeds], the best loved seed first; a seed without a list is left out. */
    private suspend fun kept(seeds: List<String>) = seeds.mapNotNull { store.cachedSuggestions(it)?.tracks }

    /** Songs to offer, from what is kept; nothing until there are seeds and their lists were fetched once. */
    suspend fun forYou(limit: Int = FOR_YOU): List<TrackRef> = work {
        val taste = taste()
        val block = blocklist()
        val seeds = taste.seeds(SEEDS, block)
        val aim = synchronized(tasteLock) { cachedAim.every }
        Suggestions.compose(kept(seeds), taste, block, known(seeds), limit, excludeKeys = knownKeys(), strangerEvery = aim)
    }

    /** Songs by artists the person does not know yet, from what is kept: something new to try. */
    suspend fun discover(limit: Int = DISCOVER): List<TrackRef> = work {
        val taste = taste()
        val block = blocklist()
        val seeds = taste.seeds(SEEDS, block)
        Suggestions.discover(kept(seeds), taste, block, known(seeds), limit, excludeKeys = knownKeys())
    }

    /**
     * Fetches again the lists of the seeds whose list is missing or older than [FRESH_MS], or all of them with
     * [force]. One failed seed does not stop the others; what was kept for it stays. Returns whether anything changed.
     */
    suspend fun renew(force: Boolean): Boolean = work {
        renewing.withLock {
            val taste = taste()
            val block = blocklist()
            val seeds = taste.seeds(SEEDS, block)
            var fetched = 0
            var keptFresh = 0
            for (seed in seeds) {
                val had = store.cachedSuggestions(seed)
                val wasFresh = !force && had != null && now() - had.fetchedAt < FRESH_MS
                if (fetch(seed, force)) {
                    fetched++
                } else if (wasFresh) {
                    keptFresh++
                }
            }
            val takingTurns = (seeds.size - (SEEDS + 1) / 2).coerceAtLeast(0)
            log("suggestions renewed: ${seeds.size} seeds, $takingTurns taking turns, $fetched fetched, $keptFresh kept")
            // The lists behind the mixes for each time of day stay too, so they are there when that time comes
            store.keepSuggestionsFor(seeds + Taste.BUCKETS.flatMap { bucket -> taste.contextSeeds(bucket, block).map { it.videoId } })
            fetched > 0
        }
    }

    /** Fetches the radio of [seed] and keeps it, unless a fresh one is kept (and not [force]d). False when nothing changed. */
    private suspend fun fetch(seed: String, force: Boolean): Boolean {
        val kept = store.cachedSuggestions(seed)
        if (!force && kept != null && now() - kept.fetchedAt < FRESH_MS) return false
        return try {
            store.putSuggestions(seed, radioOf(seed).filter(Suggestions::isSong), now())
            true
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            log("could not fetch suggestions for $seed: ${e.javaClass.simpleName}: ${e.message}")
            false
        }
    }

    /** The songs this person offers a room's autoplay to start from; never a song of a file, of an artist they asked for less of, or a song they asked not to count. */
    suspend fun offer(): List<TrackRef> = work { taste().offer(OFFER, blocklist()) }

    /** What the listening says about the person: how much each artist and each song is loved, and how each source fared. */
    suspend fun profile(): Profile = work {
        val taste = taste()
        val aim = synchronized(tasteLock) { cachedAim.every }
        Profile(taste.artistScores(), taste.songScores(), store.tasteMarks(), sourceStats(), aim)
    }

    data class Profile(
        val artists: List<ArtistScore>,
        val songs: Map<String, Double>,
        val marks: List<LibraryStore.TasteMark>,
        val stats: List<LibraryStore.SourceStats>,
        val newArtistAim: Int = 5,
    )

    /** How the songs of each source fared in the last [STATS_MS]: heard, and left after a few seconds. */
    suspend fun sourceStats(): List<LibraryStore.SourceStats> = store.sourceStats(now() - STATS_MS)

    /** The songs kept for each seed, for the screens that say "because you listened to". */
    suspend fun seedLists(): List<Pair<String, List<TrackRef>>> = work {
        val seeds = taste().seeds(SEEDS, blocklist())
        seeds.mapNotNull { seed -> store.cachedSuggestions(seed)?.let { seed to it.tracks } }
    }

    /**
     * A mix for this time of day: the songs the person plays at this hour, then what YouTube lists beside them. The
     * part of the day and the songs, empty until enough was heard at this hour to say anything. A list that was
     * not kept yet is fetched, so this may need the network.
     */
    suspend fun contextMix(limit: Int = CONTEXT): Pair<String, List<TrackRef>> = work {
        val taste = taste()
        val block = blocklist()
        val bucket = Taste.bucketOf(java.util.Calendar.getInstance().apply { timeInMillis = now() }.get(java.util.Calendar.HOUR_OF_DAY))
        val seeds = taste.contextSeeds(bucket, block)
        if (seeds.isEmpty()) return@work bucket to emptyList()
        for (seed in seeds) fetch(seed.videoId, force = false)
        val ids = seeds.map { it.videoId }.toSet()
        val songs = seeds + Suggestions.compose(kept(ids.toList()), taste, block, ids, limit)
        bucket to songs.take(limit)
    }

    /**
     * Up to [count] songs to carry on with after [videoId], other than [exclude], what was heard lately and what the
     * person does not want: the radio YouTube Music makes of the song, or what YouTube lists beside it when that
     * cannot be had. Needs the network.
     */
    suspend fun after(videoId: String, exclude: Set<String>, count: Int): List<TrackRef> = afterMany(listOf(videoId), exclude, count)

    /**
     * Up to [count] songs to carry the personal queue on with, other than [exclude]: from the radio of [anchor], the song
     * the person chose, and of the last song autoplay gave that they heard ([played] are autoplay's songs after [anchor],
     * the latest first); from [anchor] alone when they left the last few (see [Suggestions.carryOnSeeds]). Needs the network.
     */
    suspend fun carryOn(anchor: String, played: List<String>, exclude: Set<String>, count: Int): List<TrackRef> {
        val heard = store.heardSince(now() - SESSION_MS)
        val streak = Suggestions.skipStreak(played, heard)
        val seeds = Suggestions.carryOnSeeds(anchor, played, heard)
        log(
            when {
                streak >= Suggestions.SKIP_STREAK -> "autoplay goes back to the chosen song after $streak songs left in a row"
                seeds.size > 1 -> "autoplay carries on from the chosen song and the last song heard"
                else -> "autoplay carries on from the chosen song"
            },
        )
        return afterMany(seeds, exclude, count, weights = listOf(1.0, 0.7))
    }

    /**
     * Songs to put in place of autoplay's songs still to come, like [anchor], the song the person chose, once they left
     * [Suggestions.SKIP_STREAK] of autoplay's songs in a row ([played], the latest first); nothing while they did not, so
     * the queue stays as it is. Needs the network.
     */
    suspend fun turnBack(anchor: String, played: List<String>, exclude: Set<String>, count: Int): List<TrackRef> {
        val streak = Suggestions.skipStreak(played, store.heardSince(now() - SESSION_MS))
        if (streak < Suggestions.SKIP_STREAK) return emptyList()
        log("autoplay's next songs make way for songs like the chosen song after $streak songs left in a row")
        return afterMany(listOf(anchor), exclude, count)
    }

    /**
     * Up to [count] songs for a room that ran out, other than [exclude]: from the radios of [seeds] (the last song first),
     * without the last song when the room left the last few of autoplay's songs ([played], the latest first; see
     * [Suggestions.roomSeeds]). Needs the network.
     */
    suspend fun forRoom(seeds: List<String>, played: List<String>, exclude: Set<String>, count: Int): List<TrackRef> {
        val heard = store.heardSince(now() - SESSION_MS)
        val kept = Suggestions.roomSeeds(seeds, played, heard)
        if (kept.size < seeds.size) log("room autoplay leaves the last song out after ${Suggestions.skipStreak(played, heard)} songs left in a row")
        val weights = kept.indices.map { (1.0 - 0.15 * it).coerceAtLeast(0.4) }
        return afterMany(kept, exclude, count, weights = weights)
    }

    /**
     * Up to [count] songs to carry on with after the [seeds] together, as [after] does for one: the radio of each seed,
     * taken in turns so no seed crowds out the others. A seed whose radio cannot be had is left out, so the others
     * still count.
     */
    suspend fun afterMany(
        seeds: List<String>,
        exclude: Set<String>,
        count: Int,
        weights: List<Double> = seeds.map { 1.0 },
    ): List<TrackRef> = work {
        val taste = taste()
        val block = blocklist()
        val lists = ArrayList<List<TrackRef>>()
        val listWeights = ArrayList<Double>()
        var firstError: Exception? = null
        for ((i, seed) in seeds.withIndex()) {
            try {
                lists += radioOf(seed)
                listWeights += weights.getOrElse(i) { 1.0 }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (firstError == null) firstError = e
                log("no radio for $seed: ${e.javaClass.simpleName}: ${e.message}")
            }
        }
        val listens = store.listens()
        if (lists.isEmpty() && firstError != null) {
            val offline = offlineFallback(seeds, exclude, count, taste, block, listens)
            if (offline.isNotEmpty()) return@work offline
            if (seeds.size == 1) throw firstError
            return@work emptyList()
        }
        // Songs heard this week are left out (including other versions of them), but for a few loved ones not heard for days
        val recentCut = now() - RECENT_MS
        val weekListens = listens.filter { it.at >= recentCut }
        val thisWeek = weekListens.mapTo(HashSet()) { it.track.videoId }
        val familiar = Suggestions.familiar(thisWeek, store.heardSince(now() - FAMILIAR_REST_MS), taste)
        val familiarKeys = weekListens.filter { it.track.videoId in familiar }.mapTo(HashSet()) { Suggestions.songKey(it.track) }
        val weekKeys = weekListens.filter { it.track.videoId !in familiar }.mapTo(HashSet()) { Suggestions.songKey(it.track) }.apply { removeAll(familiarKeys) }
        var versions = 0
        var activeExclude = exclude + seeds + (thisWeek - familiar)
        var activeExcludeKeys: Set<String> = weekKeys
        var activeAllow: (TrackRef) -> Boolean = { Suggestions.welcome(it, taste, block) }
        var pool = Suggestions.mix(
            lists,
            activeExclude,
            count * POOL_FACTOR,
            version = { versions++ },
            excludeKeys = activeExcludeKeys,
            allow = activeAllow,
        )
        if (pool.isEmpty() && lists.any { it.isNotEmpty() }) {
            // Radios that give nothing new this week would leave the music at a stop: what was not heard in the last hour
            // will do, by any artist but those the person blocked
            log("nothing new in the radios of ${seeds.size} seeds, taking what was not heard in the last hour")
            val tiredCut = now() - TIRED_MS
            val tiredListens = listens.filter { it.at >= tiredCut }
            activeExclude = exclude + seeds + tiredListens.mapTo(HashSet()) { it.track.videoId }
            activeExcludeKeys = tiredListens.mapTo(HashSet()) { Suggestions.songKey(it.track) }
            activeAllow = { Suggestions.isSong(it) && block.allows(it) }
            versions = 0
            pool = Suggestions.mix(
                lists,
                activeExclude,
                count * POOL_FACTOR,
                version = { versions++ },
                excludeKeys = activeExcludeKeys,
                allow = activeAllow,
            )
        }
        // Combine votes across radios, then put in the order that suits this person
        val (votes, radioCounts) = Suggestions.vote(lists, listWeights, activeExclude, activeExcludeKeys, activeAllow)
        val aim = synchronized(tasteLock) { cachedAim.every }
        val picked = Suggestions.rank(pool, taste, familiar, votes, strangerEvery = aim).take(count)
        val rejected = pool.count { taste.rejects(it.videoId) }
        val multiRadio = picked.count { (radioCounts[Suggestions.songKey(it)] ?: 0) > 1 }
        log("picked ${picked.size} of ${pool.size} from ${lists.size} radios: ${picked.count { it.videoId in familiar }} loved and heard this week, ${picked.count { !taste.knows(it.artist) }} by new artists, $versions other versions left out, $rejected left more than heard, $multiRadio in more than one radio, aim $aim")
        picked
    }

    /** Offline fallback when all radio requests failed: pick up to [count] downloaded songs matching cached radios or known artists. */
    private suspend fun offlineFallback(
        seeds: List<String>,
        exclude: Set<String>,
        count: Int,
        taste: Taste,
        block: Blocklist,
        listens: List<LibraryStore.Entry>,
    ): List<TrackRef> {
        val done = store.downloads().filter { it.state == LibraryStore.DONE }.map { it.track }
        if (done.isEmpty()) {
            EventLog.w("suggest", "autoplay is offline and nothing is downloaded to carry on with")
            return emptyList()
        }
        val doneById = done.associateBy { it.videoId }
        val tired = store.heardSince(now() - TIRED_MS)
        val blockedIds = exclude + seeds + tired
        val anchorId = seeds.firstOrNull()
        val anchorTrack = anchorId?.let { id -> doneById[id] ?: listens.firstOrNull { it.track.videoId == id }?.track }
        val anchorArtist = anchorTrack?.let { Taste.artistKey(it.artist) }
        val candidates = ArrayList<TrackRef>()
        val seen = HashSet<String>()
        fun offer(track: TrackRef) {
            if (track.videoId in blockedIds || !seen.add(track.videoId)) return
            if (!Suggestions.welcome(track, taste, block)) return
            candidates += track
        }
        // (a) Cached radios of anchor and taste seeds, restricted to downloaded songs
        for (seed in (seeds + taste.seeds(SEEDS, block)).distinct()) {
            val cached = store.cachedSuggestions(seed)?.tracks ?: continue
            for (t in cached) doneById[t.videoId]?.let(::offer)
        }
        // (b) Downloaded songs by the anchor's artist, then by known artists, then any remaining downloads
        if (anchorArtist != null) {
            for (t in done) if (Taste.artistKey(t.artist) == anchorArtist) offer(t)
        }
        for (t in done) if (taste.knows(t.artist)) offer(t)
        if (candidates.size < count) {
            for (t in done) offer(t)
        }
        if (candidates.isEmpty()) {
            EventLog.w("suggest", "autoplay is offline and nothing is downloaded to carry on with")
            return emptyList()
        }
        val aim = synchronized(tasteLock) { cachedAim.every }
        val picked = Suggestions.rank(candidates, taste, strangerEvery = aim).take(count)
        EventLog.k("suggest", "autoplay is offline: ${picked.size} downloaded songs like the chosen song")
        return picked
    }

    /** The radio YouTube Music makes of the song, or what YouTube lists beside it when that cannot be had. */
    private suspend fun radioOf(videoId: String): List<TrackRef> {
        val radio = try {
            music.watchNext(videoId).tracks.map { TrackRef(it.videoId, it.title, it.artist, it.thumbUrl, it.durationSec * 1000, it.explicit, it.year) }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            log("no radio for $videoId, using the related list: ${e.javaClass.simpleName}: ${e.message}")
            emptyList()
        }
        return radio.ifEmpty {
            resolver.related(videoId).map { TrackRef(it.videoId, it.title, it.artist, it.thumbUrl, it.durationSec * 1000) }
        }
    }

    /** Songs not worth offering: the seeds themselves, those liked and those heard this week. */
    private suspend fun known(seeds: List<String>): Set<String> = seeds.toSet() + store.likedIds() + store.heardSince(now() - RECENT_MS)

    /** Song keys of liked songs and songs heard this week, so other versions of them are left out too. */
    private suspend fun knownKeys(): Set<String> {
        val recentCut = now() - RECENT_MS
        val keys = store.liked().mapTo(HashSet()) { Suggestions.songKey(it.track) }
        for (e in store.listens()) if (e.at >= recentCut) keys += Suggestions.songKey(e.track)
        return keys
    }

    companion object {
        const val OFFER = 5
        const val FOR_YOU = 30
        const val DISCOVER = 20
        const val CONTEXT = 20
        const val SEEDS = 8
        const val FRESH_MS = 12L * 60 * 60 * 1000
        const val SONG = "song"
        const val ARTIST = "artist"
        /** Songs looked at for each one that is given, so ranking has a choice. */
        private const val POOL_FACTOR = 4
        const val STATS_MS = 30L * 24 * 60 * 60 * 1000
        private const val RECENT_MS = 7L * 24 * 60 * 60 * 1000
        /** A loved song heard this week comes back in autoplay once it was not heard for this long. */
        private const val FAMILIAR_REST_MS = 2L * 24 * 60 * 60 * 1000
        /** Listens this recent tell which of autoplay's songs the person heard in this sitting. */
        private const val SESSION_MS = 6L * 60 * 60 * 1000
        /** When the radios hold nothing but songs heard this week, songs heard longer ago than this are given again. */
        private const val TIRED_MS = 60L * 60 * 1000
        private const val TASTE_TTL_MS = 60L * 1000
    }
}
