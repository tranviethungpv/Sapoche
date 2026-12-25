package app.sapoche

import app.sapoche.core.MusicFeed
import app.sapoche.core.RadioChip
import app.sapoche.core.StreamResolver
import app.sapoche.sync.ArtistScore
import app.sapoche.sync.Blocklist
import app.sapoche.sync.ListenSource
import app.sapoche.sync.MusicRegion
import app.sapoche.sync.SessionMemory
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
    /** Whether the phone reaches the internet: without it, the Familiar chip only offers songs that are downloaded (G10). */
    private val online: () -> Boolean = { true },
    private val log: (String) -> Unit = {},
) {
    private val renewing = Mutex()
    private val tasteLock = Any()
    private var cachedTaste: Taste? = null
    private var cachedAim = Suggestions.NewArtistAim(5, 0, 0, 0, enough = false)
    private var cachedTasteVersion = -1L
    private var cachedTasteAt = 0L

    /** What this session left, took off or liked among autoplay's songs (G5); in memory only. */
    private val session = SessionMemory()

    // Session-level context feedback (A4/A7/C1)
    private val contextLock = Any()
    private var lastProfile: MusicRegion.ContextProfile = MusicRegion.ContextProfile.EMPTY
    private var lastArtistRegions: Map<String, String> = emptyMap()
    private var lastTrackRegions: Map<String, String> = emptyMap()
    private var lastChips: List<RadioChip> = emptyList()
    private var activeChipLabel: String? = null

    /** The radio of the chip the person chose, kept for the next batches while the song it was chosen for stays (G6). */
    private class ChipHold(
        val playlistId: String,
        val params: String?,
        val label: String,
        val anchor: String,
        var tracks: List<TrackRef>,
        var continuation: String?,
        var given: Int = 0,
    )
    private var chipHold: ChipHold? = null

    /** How far autoplay goes from what the person knows, from Settings: `auto`, `familiar` or `new` (G12). */
    @Volatile
    var discovery: String = DISCOVERY_AUTO
        private set

    fun setDiscovery(level: String) {
        val next = if (level == DISCOVERY_FAMILIAR || level == DISCOVERY_NEW) level else DISCOVERY_AUTO
        if (next == discovery) return
        discovery = next
        EventLog.k("suggest", "autoplay discovery set to $next")
    }

    /** The song carrying on was from and the artist of the last song it gave, so the next batch does not start with that artist (G7). */
    private var lastBatch: Pair<String, String>? = null

    /** Why autoplay chose each song it lined up, by video id: a code and what it is about, as `fond|Artist` (G10). Never logged. */
    private val reasons = LinkedHashMap<String, String>()

    private fun noteReasons(picked: Map<String, String>) = synchronized(contextLock) {
        for ((id, why) in picked) {
            reasons.remove(id)
            reasons[id] = why
        }
        while (reasons.size > MAX_REASONS) reasons.remove(reasons.keys.first())
    }
    private var strictOffContextNext: Boolean = false
    private var contextRound: Int = 0

    /** Current autoplay context region and radio filter chips for the Up Next header (C1). */
    fun contextInfo(): Map<String, Any?> = synchronized(contextLock) {
        mapOf(
            "region" to lastProfile.dominant,
            "pure" to lastProfile.pure,
            "chips" to lastChips.map { c ->
                buildMap<String, Any?> {
                    put("label", c.label)
                    put("playlistId", c.playlistId)
                    if (c.params != null) put("params", c.params)
                }
            },
            "activeChip" to activeChipLabel,
            "reasons" to HashMap(reasons),
        )
    }

    /**
     * The filter chips of the radio of [videoId], for the Up Next header when no round of autoplay in this run has given
     * any: the app was just opened, or a long queue is still to be played, and the chips would not show until it ran out.
     */
    suspend fun warmContext(videoId: String) {
        if (synchronized(contextLock) { lastChips.isNotEmpty() }) return
        val chips = try {
            music.watchNext(videoId).chips
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            EventLog.w("suggest", "no chips for the autoplay context: ${e.javaClass.simpleName}")
            return
        }
        if (chips.isNotEmpty()) synchronized(contextLock) { if (lastChips.isEmpty()) lastChips = chips }
    }

    /** Generates a radio directly from a playlist/album's [contextTracks] (C2). */
    suspend fun contextRadio(contextTracks: List<TrackRef>, count: Int = 20): List<TrackRef> {
        if (contextTracks.isEmpty()) return emptyList()
        synchronized(contextLock) {
            strictOffContextNext = false
            activeChipLabel = null
            chipHold = null
        }
        val anchor = contextTracks.first().videoId
        val artistRegions = MusicRegion.buildArtistRegions(contextTracks + store.listens().map { it.track } + store.liked().map { it.track })
        val prelim = MusicRegion.profile(contextTracks, artistRegions)
        val reps = MusicRegion.representativeSeeds(contextTracks, anchor, prelim, artistRegions, round = 0, maxExtra = 2)
        val seeds = (listOf(anchor) + reps).distinct()
        val weights = seeds.indices.map { if (it == 0) 1.0 else 0.8 }
        val picked = afterMany(seeds, emptySet(), count, weights = weights, contextTracks = contextTracks, repCount = reps.size)
        EventLog.k("suggest", "playlist radio: ${picked.size} songs from ${contextTracks.size} context tracks")
        return picked
    }

    /**
     * Fetches songs from a user-selected radio filter chip (C1). The chip is kept for [anchor], the song the person chose,
     * so the next batches carry on from its radio too (G6).
     */
    suspend fun filterByChip(
        playlistId: String,
        params: String?,
        label: String,
        anchor: String?,
        exclude: Set<String>,
        count: Int,
        /** The artist of the song the chip's songs follow, so the first of them is not by the same artist (G7). */
        previousArtist: String? = null,
    ): List<TrackRef> = work {
        if (playlistId.isEmpty()) {
            synchronized(contextLock) { activeChipLabel = null; chipHold = null }
            return@work emptyList()
        }
        if (playlistId == FAMILIAR_ID) return@work familiarChip(label, anchor, exclude, count, previousArtist)
        val res = music.watchNextChip(playlistId, params)
        val tracks = res.tracks.map { TrackRef(it.videoId, it.title, it.artist, it.thumbUrl, it.durationSec * 1000, it.explicit, it.year) }
        if (tracks.isEmpty()) {
            EventLog.w("suggest", "the radio of the chosen chip gave no songs")
            return@work emptyList()
        }
        val hold = ChipHold(playlistId, params, label, anchor.orEmpty(), tracks, res.continuation)
        synchronized(contextLock) {
            activeChipLabel = label.ifEmpty { null }
            chipHold = if (anchor != null && label.isNotEmpty()) hold else null
        }
        val picked = pickFromChip(hold, exclude, count, previousArtist)
        hold.given += picked.size
        noteBatchEnd(anchor, picked)
        noteReasons(picked.associate { it.videoId to "chip|$label" })
        EventLog.k("suggest", "autoplay filtered by chip: ${picked.size} songs")
        picked
    }

    /**
     * The chip of Sapoche's own, "Familiar" (G10): what the person loves, from this phone, that suits the context. The
     * songs liked and the ones heard often that were not heard in the last hour, and when they are few the radios of the two
     * liked songs that suit best. Without the internet, only those that are downloaded. Like any chip it is kept for the
     * next batches.
     */
    private suspend fun familiarChip(label: String, anchor: String?, exclude: Set<String>, count: Int, previousArtist: String?): List<TrackRef> {
        val taste = taste()
        val block = blocklist()
        val tired = store.heardSince(now() - TIRED_MS)
        val (profile, artistRegions, trackRegions) = synchronized(contextLock) { Triple(lastProfile, lastArtistRegions, lastTrackRegions) }
        val likedIds = store.likedIds()
        val downloaded = store.downloads().filter { it.state == LibraryStore.DONE }.mapTo(HashSet()) { it.track.videoId }
        // A song that is not on the phone cannot play without the internet
        val offline = !online()
        val pool = LinkedHashMap<String, TrackRef>()
        for (t in store.liked().map { it.track } + store.listens().map { it.track }) {
            val loved = t.videoId in likedIds || taste.songScore(t.videoId) >= Suggestions.FAMILIAR_MIN
            if (!loved || t.videoId in pool || t.videoId in exclude || t.videoId in tired || !block.allows(t) || !Suggestions.isSong(t)) continue
            if (offline && t.videoId !in downloaded) continue
            if (profile.hasProfile && profile.fit(MusicRegion.classify(t, artistRegions, trackRegions)) < 0.5) continue
            pool[t.videoId] = t
        }
        val loved = pool.values.sortedByDescending { taste.songScore(it.videoId) + if (it.videoId in likedIds) 1.0 else 0.0 }
        val songs = ArrayList(loved)
        if (!offline && songs.size < count * 2 && loved.isNotEmpty()) {
            // Not enough of them: the radios of the two that suit best bring songs alike
            for (seed in loved.take(2)) {
                try {
                    songs += music.watchNext(seed.videoId).tracks
                        .map { TrackRef(it.videoId, it.title, it.artist, it.thumbUrl, it.durationSec * 1000, it.explicit, it.year) }
                        .filter { it.videoId !in exclude && it.videoId !in pool && it.videoId !in tired }
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    EventLog.w("suggest", "no radio for the familiar chip: ${e.javaClass.simpleName}")
                }
            }
        }
        if (songs.isEmpty()) {
            synchronized(contextLock) { activeChipLabel = null; chipHold = null }
            EventLog.w("suggest", "familiar chip found nothing fitting the context")
            return emptyList()
        }
        val hold = ChipHold(FAMILIAR_ID, null, label, anchor.orEmpty(), songs, null)
        synchronized(contextLock) {
            activeChipLabel = label.ifEmpty { null }
            chipHold = if (anchor != null && label.isNotEmpty()) hold else null
        }
        val picked = pickFromChip(hold, exclude, count, previousArtist)
        hold.given += picked.size
        noteBatchEnd(anchor, picked)
        noteReasons(picked.associate { it.videoId to "familiar" })
        EventLog.k("suggest", "familiar chip: ${picked.size} songs (${picked.count { it.videoId in downloaded }} from downloads)")
        return picked
    }

    /**
     * Up to [count] songs of the chip's radio that were not heard, queued or left, the way the first batch is made: at the
     * discovery level chosen (G12), and none by [previousArtist] or by the artist of the song before it (G7).
     */
    private suspend fun pickFromChip(hold: ChipHold, exclude: Set<String>, count: Int, previousArtist: String?): List<TrackRef> {
        val taste = taste()
        val block = blocklist()
        val out = session.songsOut(now())
        val resting = session.resting(emptySet())
        val pool = Suggestions.mix(
            listOf(hold.tracks), exclude + out.first, count * POOL_FACTOR, excludeKeys = out.second,
            allow = { Suggestions.welcome(it, taste, block) && (resting.isEmpty() || Taste.artistKey(it.artist) !in resting) },
        )
        val ranked = Suggestions.rank(pool, taste, strangerEvery = strangerAim(), affinityScale = affinityScale())
        val (spread, apart) = Suggestions.keepApart(ranked, previousArtist, count)
        if (apart > 0) EventLog.k("suggest", "$apart songs moved apart so no artist plays twice in a row")
        return spread.take(count)
    }

    /** One song in how many is by an artist new to the person: what Settings asks for, or what fits how they listen (G12). */
    private fun strangerAim(): Int = when (discovery) {
        DISCOVERY_FAMILIAR -> 8
        DISCOVERY_NEW -> 3
        else -> synchronized(tasteLock) { cachedAim.every }
    }

    /** How much the fondness for an artist counts: half when the person asked for what is new (G12). */
    private fun affinityScale(): Double = if (discovery == DISCOVERY_NEW) 0.5 else 1.0

    /** The batch for [anchor] ended with the last of [picked]: the next one does not start with that artist (G7). */
    private fun noteBatchEnd(anchor: String?, picked: List<TrackRef>) {
        val last = picked.lastOrNull() ?: return
        if (anchor != null) synchronized(contextLock) { lastBatch = anchor to last.artist }
    }

    /**
     * The next batch from the chip kept for [anchor], from what its radio still has and then its next page. Null when no
     * chip is kept for this song, or its radio ran out: autoplay then goes back to the radio of the song (G6).
     */
    private suspend fun chipBatch(anchor: String, exclude: Set<String>, count: Int, previousArtist: String?): List<TrackRef>? {
        val hold = synchronized(contextLock) {
            val kept = chipHold
            // The person chose another song or list: the chip was for the one before
            if (kept != null && kept.anchor != anchor) { chipHold = null; activeChipLabel = null }
            chipHold
        } ?: return null
        var picked = pickFromChip(hold, exclude, count, previousArtist)
        val next = hold.continuation
        if (picked.size < count && next != null) {
            try {
                val page = music.watchNextMore(next)
                val more = page.tracks.map { TrackRef(it.videoId, it.title, it.artist, it.thumbUrl, it.durationSec * 1000, it.explicit, it.year) }
                synchronized(contextLock) { hold.tracks = hold.tracks + more; hold.continuation = page.continuation }
                picked = pickFromChip(hold, exclude, count, previousArtist)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                EventLog.w("suggest", "no next page for the chip radio: ${e.javaClass.simpleName}")
            }
        }
        if (picked.isEmpty()) {
            synchronized(contextLock) { chipHold = null; activeChipLabel = null }
            EventLog.w("suggest", "the chip radio ran out after ${hold.given} songs: back to the song's radio")
            return null
        }
        hold.given += picked.size
        noteBatchEnd(anchor, picked)
        session.batchDone()
        noteReasons(picked.associate { it.videoId to if (hold.playlistId == FAMILIAR_ID) "familiar" else "chip|${hold.label}" })
        EventLog.k("suggest", "autoplay keeps the chip ${hold.label} for ${picked.size} more songs")
        return picked
    }

    /** Notes a song skipped during autoplay (A7): if off-context in a pure context, next batch drops the off-context slot. */
    fun noteSkipped(track: TrackRef) {
        session.left(track, now(), rests = true)
        val region: String? = synchronized(contextLock) {
            if (!lastProfile.pure) return@synchronized null
            val reg = MusicRegion.classify(track, lastArtistRegions, lastTrackRegions)
            if (lastProfile.fit(reg) < 0.5) {
                strictOffContextNext = true
                lastProfile.dominant
            } else {
                null
            }
        }
        if (region != null) {
            EventLog.k("suggest", "left a song off the context, next batch keeps to $region")
        }
    }

    /** A song of autoplay was taken off the queue before it played: it does not come back in this session (G5). */
    fun noteRemoved(track: TrackRef) = session.left(track, now(), rests = false)

    /** A song of autoplay was liked: the next batch looks for songs like it as well (G5). */
    fun noteLiked(track: TrackRef) = session.liked(track, now())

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
    suspend fun after(videoId: String, exclude: Set<String>, count: Int, contextTracks: List<TrackRef> = emptyList()): List<TrackRef> {
        synchronized(contextLock) {
            strictOffContextNext = false
            contextRound = 0
            chipHold = null
            activeChipLabel = null
        }
        return afterMany(listOf(videoId), exclude, count, contextTracks = contextTracks)
    }

    /**
     * Up to [count] songs to carry the personal queue on with, other than [exclude]: from the radio of [anchor],
     * representative songs of [contextTracks] (A4), and of the last song autoplay gave that they heard ([played] are
     * autoplay's songs after [anchor], the latest first); from the context alone when they left the last few. Needs the network.
     */
    suspend fun carryOn(
        anchor: String,
        played: List<String>,
        exclude: Set<String>,
        count: Int,
        contextTracks: List<TrackRef> = emptyList(),
    ): List<TrackRef> {
        // The song before this batch is the last one of the batch before it, or the chosen song when this is the first
        val previous = synchronized(contextLock) { lastBatch?.takeIf { it.first == anchor }?.second } ?: contextTracks.firstOrNull { it.videoId == anchor }?.artist
        chipBatch(anchor, exclude, count, previous)?.let { return it }
        val heard = store.heardSince(now() - SESSION_MS)
        val streak = Suggestions.skipStreak(played, heard)
        val baseSeeds = Suggestions.carryOnSeeds(anchor, played, heard)
        val (round, strict) = synchronized(contextLock) {
            // No chip is kept for this song (or its radio ran out): carrying on is from the song's own radio
            activeChipLabel = null
            if (played.isEmpty()) {
                strictOffContextNext = false
                contextRound = 0
            }
            val r = contextRound
            val s = strictOffContextNext
            strictOffContextNext = false
            contextRound = r + 1
            r to s
        }
        val repSeeds = if (contextTracks.size > 1) {
            val artistRegions = MusicRegion.buildArtistRegions(contextTracks + store.listens().map { it.track } + store.liked().map { it.track })
            val prelim = MusicRegion.profile(contextTracks, artistRegions)
            MusicRegion.representativeSeeds(contextTracks, anchor, prelim, artistRegions, round = round, maxExtra = 2)
        } else {
            emptyList()
        }
        val seeds = ArrayList<String>()
        val weights = ArrayList<Double>()
        seeds += anchor
        weights += 1.0
        for (rep in repSeeds) {
            if (rep !in seeds) {
                seeds += rep
                weights += 0.8
            }
        }
        if (baseSeeds.size > 1 && baseSeeds[1] !in seeds) {
            seeds += baseSeeds[1]
            weights += 0.7
        }
        // A song of autoplay that was liked says more than a guess does: the next songs are looked for like it too
        for (id in session.likedSeeds(now())) {
            if (id !in seeds) {
                seeds += id
                weights += 1.0
            }
        }
        log(
            when {
                streak >= Suggestions.SKIP_STREAK -> "autoplay goes back to the chosen song after $streak songs left in a row"
                baseSeeds.size > 1 -> "autoplay carries on from the chosen song and the last song heard"
                else -> "autoplay carries on from the chosen song"
            },
        )
        val batch = afterMany(seeds, exclude, count, weights = weights, contextTracks = contextTracks, strictOffContext = strict, repCount = repSeeds.size, useSession = true, previousArtist = previous)
            .ifEmpty { fromRecent(seeds, exclude, count, contextTracks, previous) }
        noteBatchEnd(anchor, batch)
        return batch
    }

    /**
     * Up to [count] songs like one the person heard lately, when the radios of [used] have nothing left: many songs left in
     * a row use up the radio of the chosen song, and the music would stop. One song is tried at a time, and one that
     * gives nothing is not asked again in this session.
     */
    private suspend fun fromRecent(used: List<String>, exclude: Set<String>, count: Int, contextTracks: List<TrackRef>, previousArtist: String?): List<TrackRef> {
        val recent = work { taste().recentSeeds(used.toSet() + session.drySeeds(now()), blocklist(), RECENT_TRIES) }
        val failed = ArrayList<String>()
        for (seed in recent) {
            val batch = try {
                afterMany(listOf(seed.videoId), exclude, count, contextTracks = contextTracks, useSession = true, previousArtist = previousArtist, standIn = seed)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                failed += seed.videoId
                continue
            }
            if (batch.isEmpty()) {
                session.ranDry(seed.videoId, now())
                continue
            }
            // The network is there, so a radio that failed is that song's own trouble: the next round tries others
            failed.forEach { session.ranDry(it, now()) }
            EventLog.k("suggest", "the chosen song's radio has nothing left: ${batch.size} songs like one heard lately")
            return batch
        }
        if (failed.size < recent.size) failed.forEach { session.ranDry(it, now()) }
        EventLog.w("suggest", "autoplay ran dry: nothing left like the chosen song or ${recent.size} heard lately, ${failed.size} radios failed")
        return emptyList()
    }

    /**
     * Songs to put in place of autoplay's songs still to come, like [anchor] and [contextTracks], once they left
     * [Suggestions.SKIP_STREAK] of autoplay's songs in a row ([played], the latest first); nothing while they did not, so
     * the queue stays as it is. Needs the network.
     */
    suspend fun turnBack(
        anchor: String,
        played: List<String>,
        exclude: Set<String>,
        count: Int,
        contextTracks: List<TrackRef> = emptyList(),
    ): List<TrackRef> {
        val streak = Suggestions.skipStreak(played, store.heardSince(now() - SESSION_MS))
        if (streak < Suggestions.SKIP_STREAK) return emptyList()
        log("autoplay's next songs make way for songs like the chosen song after $streak songs left in a row")
        val round = synchronized(contextLock) {
            // Songs left in a row: the chip's songs were not liked either
            chipHold = null
            activeChipLabel = null
            contextRound++
        }
        val repSeeds = if (contextTracks.size > 1) {
            val artistRegions = MusicRegion.buildArtistRegions(contextTracks + store.listens().map { it.track } + store.liked().map { it.track })
            val prelim = MusicRegion.profile(contextTracks, artistRegions)
            MusicRegion.representativeSeeds(contextTracks, anchor, prelim, artistRegions, round = round, maxExtra = 2)
        } else {
            emptyList()
        }
        val seeds = (listOf(anchor) + repSeeds).distinct()
        val weights = seeds.indices.map { if (it == 0) 1.0 else 0.8 }
        return afterMany(seeds, exclude, count, weights = weights, contextTracks = contextTracks, repCount = repSeeds.size, useSession = true)
    }

    /**
     * Up to [count] songs for a room that ran out, other than [exclude]: from the radios of [seeds] (the last song first),
     * without the last song when the room left the last few of autoplay's songs ([played], the latest first; see
     * [Suggestions.roomSeeds]). [members] holds, for each member, the artists of the songs they shared with the room: what
     * the whole room likes counts for half in the ranking, beside this device's own taste (G9). Needs the network.
     */
    suspend fun forRoom(
        seeds: List<String>,
        played: List<String>,
        exclude: Set<String>,
        count: Int,
        contextTracks: List<TrackRef> = emptyList(),
        members: List<List<String>> = emptyList(),
    ): List<TrackRef> {
        val heard = store.heardSince(now() - SESSION_MS)
        val kept = Suggestions.roomSeeds(seeds, played, heard)
        if (kept.size < seeds.size) log("room autoplay leaves the last song out after ${Suggestions.skipStreak(played, heard)} songs left in a row")
        val weights = kept.indices.map { (1.0 - 0.15 * it).coerceAtLeast(0.4) }
        val group = Suggestions.groupTaste(members)
        if (group.isNotEmpty()) EventLog.k("suggest", "room autoplay ranks for ${members.count { it.isNotEmpty() }} members, ${group.size} artists offered")
        return afterMany(kept, exclude, count, weights = weights, contextTracks = contextTracks, group = group)
    }

    private data class RadioResult(
        val tracks: List<TrackRef>,
        val chips: List<RadioChip> = emptyList(),
        val continuation: String? = null,
        val fromRelated: Boolean = false,
    )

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
        contextTracks: List<TrackRef> = emptyList(),
        strictOffContext: Boolean = false,
        repCount: Int = 0,
        /** Leave out what this session left or took off, rest the artists it left, and count this as a batch (G5). */
        useSession: Boolean = false,
        /** The artist of the song before the first one, so no artist plays twice in a row across two batches (G7). */
        previousArtist: String? = null,
        /** What the room likes, from [Suggestions.groupTaste]: it takes half of how much an artist counts (G9). */
        group: Map<String, Double> = emptyMap(),
        /** The one seed when it is a song heard lately in place of the chosen one: the reasons name it, the chips stay. */
        standIn: TrackRef? = null,
    ): List<TrackRef> = work {
        val taste = taste()
        val block = blocklist()
        val radios = ArrayList<RadioResult>()
        val lists = ArrayList<List<TrackRef>>()
        val listWeights = ArrayList<Double>()
        var firstError: Exception? = null
        for ((i, seed) in seeds.withIndex()) {
            try {
                val res = radioResultOf(seed)
                radios += res
                lists += res.tracks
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
        // Build in-memory artist-region table and context profile (A2/A4)
        val likedTracks = store.liked().map { it.track }
        val allKnownTracks = ArrayList<TrackRef>(listens.size + likedTracks.size + contextTracks.size + 64)
        for (e in listens) allKnownTracks += e.track
        allKnownTracks += likedTracks
        allKnownTracks += contextTracks
        for (l in lists) allKnownTracks += l
        val artistRegions = MusicRegion.buildArtistRegions(allKnownTracks)
        val trackRegions = HashMap<String, String>()
        val firstRadio = radios.firstOrNull()
        val firstRegionChip = firstRadio?.chips?.firstOrNull { MusicRegion.fromChip(it.label) != null }
        val singleSeedRegion = firstRegionChip?.let { MusicRegion.fromChip(it.label) }
        if (singleSeedRegion != null && seeds.isNotEmpty()) {
            trackRegions[seeds.first()] = singleSeedRegion
        }
        val effectiveContext = when {
            contextTracks.isNotEmpty() -> contextTracks
            seeds.isNotEmpty() -> firstRadio?.tracks?.firstOrNull { it.videoId == seeds.first() }?.let { listOf(it) } ?: emptyList()
            else -> emptyList()
        }
        val profile = MusicRegion.profile(
            effectiveContext,
            artistRegions,
            trackRegions,
            singleSeedRegion = if (effectiveContext.size <= 1) singleSeedRegion else null,
        )
        val contextArtists = effectiveContext.mapTo(HashSet()) { Taste.artistKey(it.artist) }.apply { remove("") }
        // What the person chose and what the context is about is never rested: only what autoplay added on its own
        val (outIds, outKeys) = if (useSession) session.songsOut(now()) else emptySet<String>() to emptySet<String>()
        val resting = if (useSession) session.resting(contextArtists) else emptySet()
        if (profile.totalCount > 0 || profile.hasProfile) {
            EventLog.k(
                "suggest",
                "autoplay context: ${profile.totalCount} songs, ${profile.dominant} ${profile.dominantPct}% of ${profile.labelledCount} labelled, ${if (profile.pure) "pure" else "mixed"}, ${seeds.size} seeds ($repCount standing for it)",
            )
        }

        // A6: pure context with matching region chip -> fetch chip-filtered radio (weight 0.9)
        var chipLabel: String? = null
        val chipIds = HashSet<String>()
        if (profile.pure && firstRadio != null) {
            val matchingChip = firstRadio.chips.firstOrNull { MusicRegion.fromChip(it.label) == profile.dominant }
            if (matchingChip != null) {
                try {
                    val chipTracks = music.watchNextChip(matchingChip.playlistId, matchingChip.params).tracks
                        .map { TrackRef(it.videoId, it.title, it.artist, it.thumbUrl, it.durationSec * 1000, it.explicit, it.year) }
                    if (chipTracks.isNotEmpty()) {
                        chipLabel = matchingChip.label
                        for (t in chipTracks) {
                            chipIds += t.videoId
                            trackRegions[t.videoId] = profile.dominant
                        }
                        lists += chipTracks
                        listWeights += 0.9
                    }
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    EventLog.w("suggest", "no ${matchingChip.label} radio: ${e.javaClass.simpleName}: ${e.message}")
                }
            }
        }

        // A6: related fallback in pure context keeps only fitting songs
        if (profile.pure) {
            for (i in radios.indices) {
                if (radios[i].fromRelated) {
                    lists[i] = lists[i].filter { profile.fit(MusicRegion.classify(it, artistRegions, trackRegions)) >= 0.5 }
                }
            }
        }

        // Songs heard this week are left out (including other versions of them), but for a few loved ones not heard for days
        val recentCut = now() - RECENT_MS
        val weekListens = listens.filter { it.at >= recentCut }
        val thisWeek = weekListens.mapTo(HashSet()) { it.track.videoId }
        // Songs heard this week that are loved come back, unless the person asked for what is new
        val familiar = if (discovery == DISCOVERY_NEW) emptySet() else Suggestions.familiar(thisWeek, store.heardSince(now() - FAMILIAR_REST_MS), taste)
        val familiarKeys = weekListens.filter { it.track.videoId in familiar }.mapTo(HashSet()) { Suggestions.songKey(it.track) }
        val weekKeys = weekListens.filter { it.track.videoId !in familiar }.mapTo(HashSet()) { Suggestions.songKey(it.track) }.apply { removeAll(familiarKeys) }
        var versions = 0
        var activeExclude = exclude + seeds + (thisWeek - familiar) + outIds
        var activeExcludeKeys: Set<String> = weekKeys + outKeys
        var activeAllow: (TrackRef) -> Boolean = { Suggestions.welcome(it, taste, block) && (resting.isEmpty() || Taste.artistKey(it.artist) !in resting) }
        var pool = Suggestions.mix(
            lists,
            activeExclude,
            count * POOL_FACTOR,
            version = { versions++ },
            excludeKeys = activeExcludeKeys,
            allow = activeAllow,
        )

        // A6: if fitting candidates < 2 * count, fetch page 2 of the first seed's radio
        val page2Ids = HashSet<String>()
        val fitCountBeforePage2 = if (profile.hasProfile) {
            pool.count { profile.fit(MusicRegion.classify(it, artistRegions, trackRegions)) >= 0.5 }
        } else {
            pool.size
        }
        val contToken = firstRadio?.continuation
        if (fitCountBeforePage2 < count * 2 && contToken != null) {
            try {
                val page2 = music.watchNextMore(contToken).tracks
                    .map { TrackRef(it.videoId, it.title, it.artist, it.thumbUrl, it.durationSec * 1000, it.explicit, it.year) }
                if (page2.isNotEmpty()) {
                    for (t in page2) page2Ids += t.videoId
                    lists += page2
                    listWeights += 0.85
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
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                log("no second page for radio: ${e.javaClass.simpleName}: ${e.message}")
            }
        }

        if (pool.isEmpty() && lists.any { it.isNotEmpty() }) {
            // Radios that give nothing new this week would leave the music at a stop: what was not heard in the last hour
            // will do, by any artist but those the person blocked
            log("nothing new in the radios of ${seeds.size} seeds, taking what was not heard in the last hour")
            val tiredCut = now() - TIRED_MS
            val tiredListens = listens.filter { it.at >= tiredCut }
            activeExclude = exclude + seeds + tiredListens.mapTo(HashSet()) { it.track.videoId } + outIds
            activeExcludeKeys = tiredListens.mapTo(HashSet()) { Suggestions.songKey(it.track) } + outKeys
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
        // Combine votes and earliest radio positions, then rank with context profile (A1/A5)
        val (votes, radioCounts) = Suggestions.vote(lists, listWeights, activeExclude, activeExcludeKeys, activeAllow)
        val bestPos = Suggestions.bestPositions(lists, activeExclude, activeExcludeKeys, activeAllow)
        // What the person asked for in Settings: songs they know, or new ones (G12)
        val aim = strangerAim()
        val regionFn: (TrackRef) -> String = { MusicRegion.classify(it, artistRegions, trackRegions) }
        val activeProfile = if (profile.hasProfile) profile else null
        val unknownFit = if (profile.pure && chipIds.isNotEmpty()) 0.35 else 0.5
        if (profile.pure) {
            val fittingPool = pool.count { !taste.rejects(it.videoId) && profile.fit(regionFn(it), unknownFit) >= 0.5 }
            if (fittingPool < count) {
                EventLog.w("suggest", "context is pure ${profile.dominant} but only $fittingPool songs fit, taking others")
            }
        }
        val ranked = Suggestions.rank(
            pool,
            taste,
            familiar,
            votes,
            strangerEvery = aim,
            bestPos = bestPos,
            context = activeProfile,
            regionOf = regionFn,
            strictOffContext = strictOffContext,
            contextArtists = contextArtists,
            unknownFit = unknownFit,
            familiarShare = if (discovery == DISCOVERY_FAMILIAR) 2 else 1,
            affinityScale = affinityScale(),
            group = group,
        )
        // The songs of one artist or one album's artist are meant to come together: only a mix is spread
        val oneArtist = contextArtists.size == 1 && profile.totalCount >= 2
        val (spread, apart) = if (oneArtist) ranked to 0 else Suggestions.keepApart(ranked, previousArtist, count)
        val picked = spread.take(count)
        // Why each song is there, for the line under it in Up Next; the codes are told, never logged (G10)
        val anchorTitle = if (standIn != null) standIn.title else if (contextTracks.size > 1) "" else effectiveContext.firstOrNull()?.title.orEmpty()
        val strongest = taste.strongestArtist
        noteReasons(
            picked.associate { t ->
                t.videoId to when {
                    t.videoId in chipIds -> "chip|$chipLabel"
                    t.videoId in familiar -> "familiar"
                    (group[Taste.artistKey(t.artist)] ?: 0.0) > 0.0 -> "group"
                    !taste.knows(t.artist) -> "new"
                    strongest > 0 && taste.artistScore(t.artist) / strongest >= FOND_REASON_MIN -> "fond|${Taste.artistLabel(t.artist)}"
                    else -> "anchor|$anchorTitle"
                }
            },
        )
        synchronized(contextLock) {
            lastProfile = profile
            lastArtistRegions = artistRegions
            lastTrackRegions = trackRegions
            if (standIn == null && firstRadio != null && firstRadio.chips.isNotEmpty()) {
                lastChips = firstRadio.chips
            }
        }
        if (useSession) {
            val likedSeeds = session.likedSeeds(now()).count { it in seeds }
            if (outIds.isNotEmpty() || resting.isNotEmpty() || likedSeeds > 0) {
                EventLog.k("suggest", "autoplay session memory: ${outIds.size} songs and ${resting.size} artists left out, $likedSeeds liked songs as seeds")
            }
            session.batchDone()
        }
        val rejected = pool.count { taste.rejects(it.videoId) }
        val multiRadio = picked.count { (radioCounts[Suggestions.songKey(it)] ?: 0) > 1 }
        val offCount = if (profile.hasProfile) picked.count { profile.fit(regionFn(it), unknownFit) < 0.5 } else 0
        val liftedCount = picked.count { (bestPos[Suggestions.songKey(it)] ?: 0) >= Suggestions.AFFINITY_REACH_START && taste.knows(it.artist) }
        val chipSuffix = if (chipLabel != null) ", ${picked.count { it.videoId in chipIds }} from the $chipLabel radio" else ""
        val page2Suffix = if (page2Ids.isNotEmpty()) ", ${picked.count { it.videoId in page2Ids }} from the radio's second page" else ""
        log("picked ${picked.size} of ${pool.size} from ${lists.size} radios: ${picked.count { it.videoId in familiar }} loved and heard this week, ${picked.count { !taste.knows(it.artist) }} by new artists, $versions other versions left out, $rejected left more than heard, $multiRadio in more than one radio, aim $aim, $offCount off the context, $liftedCount lifted by fondness from far down$chipSuffix$page2Suffix")
        if (apart > 0) EventLog.k("suggest", "$apart songs moved apart so no artist plays twice in a row")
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
        val picked = Suggestions.rank(candidates, taste, strangerEvery = strangerAim(), affinityScale = affinityScale()).take(count)
        EventLog.k("suggest", "autoplay is offline: ${picked.size} downloaded songs like the chosen song")
        return picked
    }

    /** The radio YouTube Music makes of the song (with chips & continuation), or the related list when that cannot be had. */
    private suspend fun radioResultOf(videoId: String): RadioResult {
        val watch = try {
            music.watchNext(videoId)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            log("no radio for $videoId, using the related list: ${e.javaClass.simpleName}: ${e.message}")
            null
        }
        if (watch != null && watch.tracks.isNotEmpty()) {
            val regionChip = watch.chips.firstOrNull { MusicRegion.fromChip(it.label) != null }?.label ?: "none"
            log("radio of a seed has ${watch.chips.size} chips, region chip $regionChip")
            val tracks = watch.tracks.map { TrackRef(it.videoId, it.title, it.artist, it.thumbUrl, it.durationSec * 1000, it.explicit, it.year) }
            return RadioResult(tracks, watch.chips, watch.continuation, fromRelated = false)
        }
        val related = resolver.related(videoId).map { TrackRef(it.videoId, it.title, it.artist, it.thumbUrl, it.durationSec * 1000) }
        return RadioResult(related, fromRelated = true)
    }

    /** The radio YouTube Music makes of the song, or what YouTube lists beside it when that cannot be had. */
    private suspend fun radioOf(videoId: String): List<TrackRef> = radioResultOf(videoId).tracks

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

        const val DISCOVERY_AUTO = "auto"
        const val DISCOVERY_FAMILIAR = "familiar"
        const val DISCOVERY_NEW = "new"

        /** The id of the chip of Sapoche's own, "Familiar": no YouTube radio stands behind it (G10). */
        const val FAMILIAR_ID = "sapoche:familiar"
        private const val MAX_REASONS = 200

        /** The songs heard lately that one round tries when the chosen song's radio has nothing left. */
        private const val RECENT_TRIES = 3

        /** How much of the most loved artist's score an artist needs for "because you often listen to" to be true. */
        private const val FOND_REASON_MIN = 0.4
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
