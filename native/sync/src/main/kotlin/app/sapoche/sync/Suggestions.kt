package app.sapoche.sync

/**
 * Turns the songs YouTube lists beside a few seed songs into one list worth offering. YouTube's related
 * lists hold hour-long mixes and full albums beside songs, and songs the person already knows.
 */
object Suggestions {
    /** Songs shorter or longer than this are left out: what is left is mostly music. */
    const val MIN_MS = 60_000L
    const val MAX_MS = 600_000L

    fun isSong(track: TrackRef) = track.durMs in MIN_MS..MAX_MS

    /**
     * One list from several [lists], taking a song from each in turn so no seed crowds out the others. Songs
     * in [exclude], other versions of them and of songs taken already (see [songKey]), repeats, non-songs and what
     * [allow] refuses are dropped; [version] hears of each other version left out. At most [limit] come back.
     */
    fun mix(
        lists: List<List<TrackRef>>,
        exclude: Set<String>,
        limit: Int,
        version: () -> Unit = {},
        excludeKeys: Set<String> = emptySet(),
        allow: (TrackRef) -> Boolean = { true },
    ): List<TrackRef> {
        val seen = HashSet(exclude)
        val keys = keysOf(lists, exclude).apply { addAll(excludeKeys) }
        val result = ArrayList<TrackRef>()
        val queues = lists.map { list -> list.filter { isSong(it) && allow(it) }.iterator() }
        while (result.size < limit && queues.any { it.hasNext() }) {
            for (queue in queues) {
                while (queue.hasNext()) {
                    val track = queue.next()
                    if (!seen.add(track.videoId)) continue
                    if (!keys.add(songKey(track))) {
                        version()
                        continue
                    }
                    result += track
                    break
                }
                if (result.size >= limit) break
            }
        }
        return result
    }

    /** At most this many songs of one artist in a list of suggestions. */
    const val MAX_PER_ARTIST = 2

    /** Of every ten songs, these come from artists the person does not know yet (the rest from ones they do). */
    private val NEW_ARTIST_SLOTS = setOf(2, 5, 8)

    /** What the person should be offered, or nothing from artists they asked not to hear or left again and again. */
    fun welcome(track: TrackRef, taste: Taste, block: Blocklist) = isSong(track) && block.allows(track) && !taste.dislikes(track.artist)

    /**
     * The suggestions of the seeds ([lists], best loved seed first) as one list: songs by artists the person knows, with a
     * few by artists they do not know in between, so the list is mostly what they like and a little of what they
     * might. Songs in [exclude] and what is not [welcome] are left out, and no artist comes more than [MAX_PER_ARTIST]
     * times. At most [limit] come back.
     */
    fun compose(
        lists: List<List<TrackRef>>,
        taste: Taste,
        block: Blocklist,
        exclude: Set<String>,
        limit: Int,
        excludeKeys: Set<String> = emptySet(),
        strangerEvery: Int? = null,
    ): List<TrackRef> {
        val welcome = lists.map { list -> list.filter { welcome(it, taste, block) } }
        val known = ArrayDeque(turns(welcome.map { list -> list.filter { taste.knows(it.artist) } }))
        // An artist the person wants fewer suggestions of is not a stranger to be tried either
        val fresh = ArrayDeque(turns(welcome.map { list -> list.filterNot { taste.knows(it.artist) || taste.isQuiet(it.artist) } }))
        val seen = HashSet(exclude)
        val keys = keysOf(lists, exclude).apply { addAll(excludeKeys) }
        val perArtist = HashMap<String, Int>()
        fun take(queue: ArrayDeque<TrackRef>): TrackRef? {
            while (queue.isNotEmpty()) {
                val track = queue.removeFirst()
                val artist = Taste.artistKey(track.artist)
                if (track.videoId in seen || songKey(track) in keys || (perArtist[artist] ?: 0) >= MAX_PER_ARTIST) continue
                seen += track.videoId
                keys += songKey(track)
                perArtist.merge(artist, 1, Int::plus)
                return track
            }
            return null
        }
        val result = ArrayList<TrackRef>()
        while (result.size < limit) {
            val wantFresh = if (strangerEvery != null) result.size % strangerEvery == strangerEvery - 1 else result.size % 10 in NEW_ARTIST_SLOTS
            val track = (if (wantFresh) take(fresh) ?: take(known) else take(known) ?: take(fresh)) ?: break
            result += track
        }
        return result
    }

    /** Only the songs by artists the person does not know yet, a few of each artist: something new to try. */
    fun discover(
        lists: List<List<TrackRef>>,
        taste: Taste,
        block: Blocklist,
        exclude: Set<String>,
        limit: Int,
        excludeKeys: Set<String> = emptySet(),
        strangerEvery: Int? = null,
    ): List<TrackRef> {
        val fresh = lists.map { list -> list.filter { welcome(it, taste, block) && !taste.knows(it.artist) && !taste.isQuiet(it.artist) } }
        val seen = HashSet(exclude)
        val keys = keysOf(lists, exclude).apply { addAll(excludeKeys) }
        val artists = HashSet<String>()
        return turns(fresh).filter { seen.add(it.videoId) && songKey(it) !in keys && artists.add(Taste.artistKey(it.artist)) }.take(limit)
    }

    /** Of every five songs, the last is for an artist the person does not know yet. */
    private const val STRANGER_EVERY = 5
    private const val AIM_MIN_SONGS = 20

    /** Position counts for less the further down the radio's list a song stands: half as much at the eighth place. */
    private const val POSITION_SPAN = 8.0

    /** How much knowing the artist adds to a song's score, as a share of the artist loved most. */
    private const val AFFINITY_WEIGHT = 0.35

    /** How much fitting the listening context's music region adds to a song's score (A5). */
    const val CONTEXT_WEIGHT = 0.45

    /** Bonus for songs by an artist present in the current listening context (seed / playlist). */
    const val CONTEXT_ARTIST_WEIGHT = 0.20

    /** Radio positions before this get full artist affinity; from [AFFINITY_REACH_END] onward, none (A1). */
    const val AFFINITY_REACH_START = 16
    const val AFFINITY_REACH_END = 28

    /** Weight of artist affinity by radio position: 1 before [AFFINITY_REACH_START], tapering linearly to 0 at [AFFINITY_REACH_END]. */
    fun affinityReach(pos: Int): Double = when {
        pos < AFFINITY_REACH_START -> 1.0
        pos >= AFFINITY_REACH_END -> 0.0
        else -> (AFFINITY_REACH_END - pos).toDouble() / (AFFINITY_REACH_END - AFFINITY_REACH_START)
    }

    /** Of every five songs autoplay gives, at most one is a song the person heard this week ([familiar]), and never the first. */
    private const val FAMILIAR_EVERY = 5

    /** How much a song heard this week must be loved (a like, or a few listens) to be given again by autoplay. */
    const val FAMILIAR_MIN = 2.0

    /**
     * The songs of [heardThisWeek] autoplay may give again: loved at least [FAMILIAR_MIN] and not heard in [heardLately],
     * so a radio holds a few songs the person knows and loves, as YouTube Music's and Spotify's do.
     */
    fun familiar(heardThisWeek: Set<String>, heardLately: Set<String>, taste: Taste): Set<String> =
        heardThisWeek.filterTo(HashSet()) { it !in heardLately && taste.songScore(it) >= FAMILIAR_MIN }

    /** Songs autoplay gave that were left before they counted, in a row, after which it goes back to the song the person chose. */
    const val SKIP_STREAK = 2

    /** How many of [played] (autoplay's songs, the latest first) were left before they counted, in a row from the latest. */
    fun skipStreak(played: List<String>, heard: Set<String>): Int = played.takeWhile { it !in heard }.size

    /**
     * The songs personal autoplay carries on from: [anchor], the song the person chose, and the latest of [played]
     * (autoplay's songs after it, the latest first) that was [heard], so the music does not drift away a little more with
     * each round. After [SKIP_STREAK] songs left in a row, [anchor] alone: that way was not to the person's taste.
     */
    fun carryOnSeeds(anchor: String, played: List<String>, heard: Set<String>): List<String> {
        if (skipStreak(played, heard) >= SKIP_STREAK) return listOf(anchor)
        return listOfNotNull(anchor, played.firstOrNull { it in heard }).distinct()
    }

    /**
     * The seeds of a room's autoplay ([seeds], the last song first, see [Queues.seeds] and [Queues.blend]) without the last
     * song when it is one of autoplay's and the room left [SKIP_STREAK] of autoplay's songs in a row ([played], the latest
     * first, were not [heard] on this device): the other seeds lead back to what the members chose and offered. The seeds
     * as they are when none would be left.
     */
    fun roomSeeds(seeds: List<String>, played: List<String>, heard: Set<String>): List<String> =
        if (seeds.size > 1 && seeds.first() == played.firstOrNull() && skipStreak(played, heard) >= SKIP_STREAK) seeds.drop(1) else seeds

    /**
     * Votes for each song (by [songKey]) across several radio [lists] weighted by [weights]: each radio adds
     * `w / (1 + pos / POSITION_SPAN)` for the song's first appearance in that radio (among songs that pass [allow]
     * and are not in [exclude] / [excludeKeys]). Also returns how many radios each song appeared in.
     * For a single radio with weight 1.0, the vote of each song equals `1 / (1 + index / POSITION_SPAN)`.
     */
    fun vote(
        lists: List<List<TrackRef>>,
        weights: List<Double>,
        exclude: Set<String> = emptySet(),
        excludeKeys: Set<String> = emptySet(),
        allow: (TrackRef) -> Boolean = { true },
    ): Pair<Map<String, Double>, Map<String, Int>> {
        val blockedKeys = keysOf(lists, exclude).apply { addAll(excludeKeys) }
        val votes = HashMap<String, Double>()
        val counts = HashMap<String, Int>()
        for ((r, list) in lists.withIndex()) {
            val w = weights.getOrElse(r) { 1.0 }
            val seenInRadio = HashSet<String>()
            var pos = 0
            for (track in list) {
                if (!isSong(track) || !allow(track)) continue
                if (track.videoId in exclude) continue
                val key = songKey(track)
                if (key in blockedKeys || !seenInRadio.add(key)) continue
                votes.merge(key, w / (1.0 + pos / POSITION_SPAN), Double::plus)
                counts.merge(key, 1, Int::plus)
                pos++
            }
        }
        return votes to counts
    }

    /** The earliest position of each song (by [songKey]) across [lists], for position-capped affinity (A1). */
    fun bestPositions(
        lists: List<List<TrackRef>>,
        exclude: Set<String> = emptySet(),
        excludeKeys: Set<String> = emptySet(),
        allow: (TrackRef) -> Boolean = { true },
    ): Map<String, Int> {
        val blockedKeys = keysOf(lists, exclude).apply { addAll(excludeKeys) }
        val best = HashMap<String, Int>()
        for (list in lists) {
            val seenInRadio = HashSet<String>()
            var pos = 0
            for (track in list) {
                if (!isSong(track) || !allow(track)) continue
                if (track.videoId in exclude) continue
                val key = songKey(track)
                if (key in blockedKeys || !seenInRadio.add(key)) continue
                val prev = best[key]
                if (prev == null || pos < prev) best[key] = pos
                pos++
            }
        }
        return best
    }

    /**
     * [list], a radio's songs in the order YouTube gives them, put in the order that suits this person: the nearer the top
     * the better (or the combined [votes] across several radios), plus a little for songs by artists they love. A song
     * below [Taste.DROP_BELOW] is dropped, every fifth place is kept for an artist they do not know yet if the list has
     * one, no artist comes more than [MAX_PER_ARTIST] times, and no more than one of five songs is one of [familiar].
     * The order is the same whenever the same list and the same taste are given.
     */
    /** Adaptive new-artist target (1 in [every], clamped 3..8) derived from 30d auto/shelf listen vs skip rates. */
    data class NewArtistAim(val every: Int, val newHeardPct: Int, val knownHeardPct: Int, val total: Int, val enough: Boolean)

    fun newArtistAim(
        heard: List<Triple<String, Long, String?>>,
        skipped: List<Triple<String, Long, String?>>,
        now: Long,
    ): NewArtistAim {
        val since = now - 30L * 24 * 60 * 60 * 1000
        val firstSeen = HashMap<String, Long>()
        for ((artist, at, _) in heard) {
            val key = Taste.artistKey(artist)
            val prev = firstSeen[key]
            if (prev == null || at < prev) firstSeen[key] = at
        }
        var newHeard = 0
        var newSkipped = 0
        var knownHeard = 0
        var knownSkipped = 0
        for ((artist, at, source) in heard) {
            if (at < since || (source != ListenSource.AUTO && source != ListenSource.SHELF)) continue
            val first = firstSeen[Taste.artistKey(artist)]
            if (first == at) newHeard++ else knownHeard++
        }
        for ((artist, at, source) in skipped) {
            if (at < since || (source != ListenSource.AUTO && source != ListenSource.SHELF)) continue
            val first = firstSeen[Taste.artistKey(artist)]
            if (first == null || first >= at) newSkipped++ else knownSkipped++
        }
        val total = newHeard + newSkipped + knownHeard + knownSkipped
        val newDen = newHeard + newSkipped
        val knownDen = knownHeard + knownSkipped
        val newPct = if (newDen == 0) 0 else (newHeard * 100.0 / newDen).toInt()
        val knownPct = if (knownDen == 0) 0 else (knownHeard * 100.0 / knownDen).toInt()
        if (total < AIM_MIN_SONGS) {
            return NewArtistAim(STRANGER_EVERY, newPct, knownPct, total, enough = false)
        }
        // Beta(2, 2) smoothing keeps small buckets from swinging to extremes
        val pNew = (newHeard + 2.0) / (newDen + 4.0)
        val pKnown = (knownHeard + 2.0) / (knownDen + 4.0)
        val share = (0.20 * (pNew / pKnown)).coerceIn(1.0 / 8.0, 1.0 / 3.0)
        val every = kotlin.math.round(1.0 / share).toInt().coerceIn(3, 8)
        return NewArtistAim(every, newPct, knownPct, total, enough = true)
    }

    /** How much of a room's taste counts beside this device's own when it ranks songs for the room (G9). */
    const val GROUP_SHARE = 0.5

    /**
     * How much of the room likes each artist, from the artists of the songs each member shared ([members], one list per
     * member): the share of members who offered it, scaled so the most shared artist is 1. Every member weighs the same,
     * however many songs they shared. Empty when nobody shared anything.
     */
    fun groupTaste(members: List<List<String>>): Map<String, Double> {
        val counts = HashMap<String, Int>()
        for (artists in members) {
            for (key in artists.map { Taste.artistKey(it) }.filter { it.isNotEmpty() }.toSet()) counts.merge(key, 1, Int::plus)
        }
        val most = counts.values.maxOrNull() ?: return emptyMap()
        return counts.mapValues { it.value.toDouble() / most }
    }

    fun rank(
        list: List<TrackRef>,
        taste: Taste,
        familiar: Set<String> = emptySet(),
        votes: Map<String, Double> = emptyMap(),
        strangerEvery: Int = STRANGER_EVERY,
        bestPos: Map<String, Int> = emptyMap(),
        context: MusicRegion.ContextProfile? = null,
        regionOf: ((TrackRef) -> String)? = null,
        strictOffContext: Boolean = false,
        contextArtists: Set<String> = emptySet(),
        unknownFit: Double = 0.5,
        /** How many songs of [familiar] may come in each [FAMILIAR_EVERY]: more when the person asked for what they know (G12). */
        familiarShare: Int = 1,
        /** How much the fondness for an artist counts: half when the person asked for what is new (G12). */
        affinityScale: Double = 1.0,
        /** What the room likes ([groupTaste]): half of how much an artist counts, the other half being this device's own taste (G9). */
        group: Map<String, Double> = emptyMap(),
    ): List<TrackRef> {
        val strongest = taste.strongestArtist
        val hasContext = context != null && context.hasProfile && regionOf != null
        val isPure = hasContext && context!!.pure
        fun own(track: TrackRef) = if (strongest <= 0) 0.0 else (taste.artistScore(track.artist) / strongest).coerceIn(0.0, 1.0)
        fun affinity(track: TrackRef) =
            if (group.isEmpty()) own(track) else (1 - GROUP_SHARE) * own(track) + GROUP_SHARE * (group[Taste.artistKey(track.artist)] ?: 0.0)
        fun base(index: Int, track: TrackRef) = votes[songKey(track)] ?: (1.0 / (1 + index / POSITION_SPAN))
        fun posOf(index: Int, track: TrackRef) = bestPos[songKey(track)] ?: index
        fun fitOf(track: TrackRef) = if (hasContext) context!!.fit(regionOf!!(track), unknownFit = unknownFit) else 1.0
        fun contextArtistBonus(track: TrackRef) =
            if (contextArtists.isNotEmpty() && Taste.artistKey(track.artist) in contextArtists) CONTEXT_ARTIST_WEIGHT else 0.0
        data class Candidate(val index: Int, val track: TrackRef, val score: Double, val reach: Double, val fit: Double)
        val ordered = list.withIndex()
            .filter { !taste.rejects(it.value.videoId) }
            .map { entry ->
                val reach = affinityReach(posOf(entry.index, entry.value))
                val fit = fitOf(entry.value)
                val aff = affinity(entry.value)
                val artistBoost = contextArtistBonus(entry.value)
                val score = if (hasContext) {
                    base(entry.index, entry.value) + CONTEXT_WEIGHT * fit + AFFINITY_WEIGHT * affinityScale * aff * fit * reach + artistBoost
                } else {
                    base(entry.index, entry.value) + AFFINITY_WEIGHT * affinityScale * aff * reach + artistBoost
                }
                Candidate(entry.index, entry.value, score, reach, fit)
            }
            .sortedWith(compareByDescending<Candidate> { it.score }.thenBy { it.index })
        val taken = HashSet<String>()
        val perArtist = HashMap<String, Int>()
        val result = ArrayList<TrackRef>()
        var familiarTaken = 0
        var strangersTaken = 0
        var offTaken = 0
        // Past the share of familiar songs only when nothing else is left: a few songs are better than none
        fun fits(track: TrackRef, capped: Boolean = true) = track.videoId !in taken && (perArtist[Taste.artistKey(track.artist)] ?: 0) < MAX_PER_ARTIST &&
            (!capped || track.videoId !in familiar || familiarTaken < familiarShare * ((result.size + FAMILIAR_EVERY - 1) / FAMILIAR_EVERY))
        fun fitsContext(c: Candidate): Boolean {
            if (!fits(c.track)) return false
            if (!isPure || c.fit >= 0.5) return true
            if (strictOffContext || result.size < 3) return false
            return offTaken < (result.size + 1) / 10
        }
        while (true) {
            val wantStranger = result.size % strangerEvery == strangerEvery - 1
            val overStranger = strongest > 0 && strangersTaken * strangerEvery > result.size + 1
            val preferred = (if (overStranger) ordered.firstOrNull { fitsContext(it) && taste.knows(it.track.artist) && it.reach >= 1.0 && (!isPure || it.fit >= 0.5) } else null)
                ?: (if (wantStranger) ordered.firstOrNull { fitsContext(it) && !taste.knows(it.track.artist) && !taste.isQuiet(it.track.artist) && (!isPure || it.fit >= 0.5) } else null)
            val next = preferred
                ?: ordered.firstOrNull { fitsContext(it) }
                ?: (if (isPure) ordered.firstOrNull { fits(it.track, capped = false) && it.fit >= 0.5 } else null)
                ?: ordered.firstOrNull { fits(it.track, capped = true) }
                ?: ordered.firstOrNull { fits(it.track, capped = false) }
                ?: break
            taken += next.track.videoId
            perArtist.merge(Taste.artistKey(next.track.artist), 1, Int::plus)
            if (next.track.videoId in familiar) familiarTaken++
            if (!taste.knows(next.track.artist)) strangersTaken++
            if (isPure && next.fit < 0.5) offTaken++
            result += next.track
        }
        return result
    }

    /**
     * [list] with its songs moved so that no two songs by the same artist play in a row, when another song can take the
     * place; [previousArtist] is the artist of the song before the first one. The order is kept as far as it can be: a
     * song is only moved ahead of those that were before it when the next song is by the artist of the one before.
     * Returns the new list and how many songs it moved to a place within the first [within] songs (G7).
     */
    fun keepApart(list: List<TrackRef>, previousArtist: String?, within: Int = Int.MAX_VALUE): Pair<List<TrackRef>, Int> {
        val rest = ArrayList(list)
        val out = ArrayList<TrackRef>(list.size)
        var before = previousArtist?.let { Taste.artistKey(it) }.orEmpty()
        var moved = 0
        while (rest.isNotEmpty()) {
            var at = 0
            if (before.isNotEmpty() && Taste.artistKey(rest[0].artist) == before) {
                val other = rest.indexOfFirst { Taste.artistKey(it.artist) != before }
                if (other > 0) {
                    at = other
                    if (out.size < within) moved++
                }
            }
            val next = rest.removeAt(at)
            before = Taste.artistKey(next.artist)
            out += next
        }
        return out to moved
    }

    private val BRACKETS = Regex("""\s*(?:\([^)]*\)|\[[^\]]*]|【[^】]*】)""")
    private val AFTER_BAR = Regex("""\s+[|｜]\s+.*$""")
    private val FEATURING = Regex("""\s+(?:feat\.?|ft\.)\s.*$""", RegexOption.IGNORE_CASE)
    private val DASH = Regex("""\s+[-–—]\s+""")

    /**
     * What tells a song from other versions of it on YouTube (the video, the audio, the lyrics, a live take): its first
     * artist and its title without what is in brackets, after a bar or a "feat.", and without the artist's name before or
     * after a dash. A song whose title says nothing once that is gone is only itself.
     */
    fun songKey(track: TrackRef): String {
        var title = FEATURING.replace(AFTER_BAR.replace(BRACKETS.replace(track.title, " "), ""), "").trim()
        val parts = title.split(DASH, limit = 2)
        if (parts.size == 2) {
            val artists = Taste.artistKeys(track.artist)
            title = when {
                Taste.artistKey(parts[0]) in artists -> parts[1]
                Taste.artistKey(parts[1]) in artists -> parts[0]
                else -> title
            }
        }
        val name = Taste.keyOf(title)
        return if (name.isEmpty()) track.videoId else Taste.artistKey(track.artist) + "|" + name
    }

    /** The [songKey]s of the songs of [lists] that [exclude] holds, so another version of one is left out too. */
    private fun keysOf(lists: List<List<TrackRef>>, exclude: Set<String>): HashSet<String> =
        lists.flatten().filter { it.videoId in exclude }.mapTo(HashSet(), ::songKey)

    /** The lists read in turns, one song from each at a time. */
    private fun turns(lists: List<List<TrackRef>>): List<TrackRef> {
        val queues = lists.map { it.iterator() }
        val result = ArrayList<TrackRef>()
        while (queues.any { it.hasNext() }) {
            for (queue in queues) if (queue.hasNext()) result += queue.next()
        }
        return result
    }
}
