package app.sapoche.sync

import java.util.Calendar
import java.util.TimeZone
import kotlin.math.pow

/**
 * A song with the moment something happened to it: it was heard, liked or left after a few seconds. [weight] is how
 * much it counts (see [ListenSource.weight]).
 */
data class Stamped(val track: TrackRef, val at: Long, val weight: Double = 1.0)

/** How much an artist is loved: [key] is [Taste.artistKey], [label] the name as it is written. */
data class ArtistScore(val key: String, val label: String, val score: Double)

/** Songs and artists the person asked not to be offered, by video id and by [Taste.artistKey]. */
class Blocklist(private val songs: Set<String> = emptySet(), private val artists: Set<String> = emptySet()) {
    fun allows(track: TrackRef) = track.videoId !in songs && Taste.artistKey(track.artist) !in artists
}

/**
 * What the listening says about a person's taste: how much each song and each artist is loved, from what was heard
 * (a point each), liked (more) and left after a few seconds (less than nothing), all counting for less as they get
 * older. Nothing leaves the phone and nothing needs the network; it only reads what the library keeps.
 */
class Taste(
    private val heard: List<Stamped>,
    liked: List<Stamped>,
    skipped: List<Stamped>,
    private val now: Long,
    private val hourOf: (Long) -> Int = ::localHour,
    /** Songs the person asked not to count: whatever happened to them is left out. */
    private val quietSongs: Set<String> = emptySet(),
    /** Artists (by [artistKey]) the person wants fewer suggestions of: their score is nothing, and they are never a seed or offered to a room. */
    private val quietArtists: Set<String> = emptySet(),
) {
    private val songs = HashMap<String, Double>()
    private val artists = HashMap<String, Double>()
    private val skippedSongsPerArtist = HashMap<String, HashSet<String>>()
    private val tracks = HashMap<String, TrackRef>()
    private val labels = HashMap<String, String>()

    init {
        // What each song was heard, all listens together: an artist gets less for each listen of the same song
        val heardOf = LinkedHashMap<String, Double>()
        val others = ArrayList<Pair<TrackRef, Double>>()
        fun add(list: List<Stamped>, weight: Double, halfLifeMs: Long, listens: Boolean) {
            for (s in list) {
                if (s.track.videoId in quietSongs) continue
                val value = weight * s.weight * decay(now - s.at, halfLifeMs)
                songs.merge(s.track.videoId, value, Double::plus)
                tracks.putIfAbsent(s.track.videoId, s.track)
                labels.getOrPut(artistKey(s.track.artist)) { artistLabel(s.track.artist) }
                if (listens) heardOf.merge(s.track.videoId, value, Double::plus) else others += s.track to value
            }
        }
        add(heard, HEARD, PLAY_HALF_LIFE_MS, listens = true)
        add(liked, LIKED, LIKE_HALF_LIFE_MS, listens = false)
        add(skipped, SKIPPED, PLAY_HALF_LIFE_MS, listens = false)
        for (s in skipped) {
            if (s.track.videoId in quietSongs) continue
            skippedSongsPerArtist.getOrPut(artistKey(s.track.artist)) { HashSet() }.add(s.track.videoId)
        }
        // A guest of a song counts for a share of it, only when the person also hears them as the first artist: a word
        // of a band's name ("Mumford & Sons") is never taken for an artist
        val firsts = labels.keys.toSet()
        fun credit(track: TrackRef, value: Double) {
            val keys = artistKeys(track.artist)
            artists.merge(keys.first(), value, Double::plus)
            for (key in keys.drop(1)) if (key in firsts) artists.merge(key, value * FEATURED, Double::plus)
        }
        for ((id, value) in heardOf) credit(tracks.getValue(id), diminished(value))
        for ((track, value) in others) credit(track, value)
        for (key in quietArtists) if (key in artists) artists[key] = 0.0
    }

    /** The person asked for fewer suggestions of this artist. */
    fun isQuiet(artist: String) = artistKey(artist) in quietArtists

    /** How much the song is loved: below nothing when it was left more than it was heard; 0 for a song never met. */
    fun songScore(videoId: String): Double = songs[videoId] ?: 0.0

    /** How much the artist is loved, as [songScore] is for a song. */
    fun artistScore(artist: String): Double = artists[artistKey(artist)] ?: 0.0

    /** The most an artist is loved; 0 or less when no artist is loved. */
    val strongestArtist: Double get() = artists.values.maxOrNull() ?: 0.0

    /** The [limit] artists with the highest score, the highest first. */
    fun artistScores(limit: Int = MAX_ARTISTS): List<ArtistScore> = artists.entries
        .sortedWith(compareByDescending<Map.Entry<String, Double>> { it.value }.thenBy { it.key })
        .take(limit)
        .map { ArtistScore(it.key, labels[it.key].orEmpty(), it.value) }

    /** The scores of the [limit] songs that count most, either way: what is loved and what is left again and again. */
    fun songScores(limit: Int = MAX_SONGS): Map<String, Double> = songs.entries
        .sortedWith(compareByDescending<Map.Entry<String, Double>> { kotlin.math.abs(it.value) }.thenBy { it.key })
        .take(limit)
        .associate { it.key to it.value }

    /** The artist has been listened to, or liked, enough to be known. */
    fun knows(artist: String) = (artists[artistKey(artist)] ?: 0.0) >= KNOWN

    /** The artist's songs were left lately more than they were heard, across at least two distinct songs. */
    fun dislikes(artist: String): Boolean {
        val key = artistKey(artist)
        return (artists[key] ?: 0.0) <= DISLIKED && (skippedSongsPerArtist[key]?.size ?: 0) >= 2
    }

    /** The song was left enough lately that it should not be offered. */
    fun rejects(videoId: String) = songScore(videoId) < DROP_BELOW

    /**
     * The songs suggestions are built from, up to [count]: the best loved, one per artist where there are enough
     * artists, so the mix is not all one voice. A song of an artist that is disliked or blocked is never one. The
     * better half are always the best loved; the rest take turns, a few more each day, among the next best loved, so
     * the suggestions do not stay the same day after day. In the order of how much they are loved.
     */
    fun seeds(count: Int, block: Blocklist = Blocklist()): List<String> {
        val ranked = offer(count * SEED_POOL, block)
        if (ranked.size <= count) return ranked.map { it.videoId }
        val kept = (count + 1) / 2
        val rest = ranked.drop(kept)
        val turning = count - kept
        val start = Math.floorMod(dayOf(now, TimeZone.getDefault().getOffset(now)) * turning, rest.size.toLong()).toInt()
        val turned = (0 until turning).map { (start + it) % rest.size }.sorted()
        return ranked.take(kept).map { it.videoId } + turned.map { rest[it].videoId }
    }

    /** The songs the person offers a room's autoplay to start from: [seeds] as they are (songs of files, and of artists disliked or blocked, are never one). */
    fun offer(count: Int, block: Blocklist = Blocklist()): List<TrackRef> {
        val ranked = songs.entries
            // A song from a file on this phone has no radio to ask for: it tells what is liked, but is never a seed
            .filter { it.value >= MIN_SEED && !LocalMusic.isLocal(it.key) }
            .mapNotNull { e -> tracks[e.key]?.takeIf { block.allows(it) && !dislikes(it.artist) && !isQuiet(it.artist) }?.let { it to e.value } }
            .sortedWith(compareByDescending<Pair<TrackRef, Double>> { it.second }.thenBy { it.first.videoId })
            .map { it.first }
        val picked = LinkedHashMap<String, TrackRef>()
        val perArtist = HashMap<String, Int>()
        for (cap in 1..2) {
            for (track in ranked) {
                if (picked.size >= count) break
                val key = artistKey(track.artist)
                if (track.videoId in picked || (perArtist[key] ?: 0) >= cap) continue
                picked[track.videoId] = track
                perArtist.merge(key, 1, Int::plus)
            }
        }
        return picked.values.toList()
    }

    /**
     * The songs the person plays at this time of day ([bucket], see [bucketOf]), most played first, up to [count], one
     * per artist; empty until enough was heard at that time for it to mean something.
     */
    fun contextSeeds(bucket: String, block: Blocklist = Blocklist(), count: Int = 2): List<TrackRef> {
        val since = now - CONTEXT_WINDOW_MS
        val inBucket = heard.filter { it.at >= since && it.track.videoId !in quietSongs && bucketOf(hourOf(it.at)) == bucket }
        if (inBucket.size < MIN_CONTEXT) return emptyList()
        val plays = HashMap<String, Double>()
        val seen = HashMap<String, TrackRef>()
        for (s in inBucket) {
            plays.merge(s.track.videoId, decay(now - s.at, PLAY_HALF_LIFE_MS), Double::plus)
            seen.putIfAbsent(s.track.videoId, s.track)
        }
        val picked = ArrayList<TrackRef>()
        val artistsTaken = HashSet<String>()
        for (id in plays.keys.sortedWith(compareByDescending<String> { plays[it] }.thenBy { it })) {
            val track = seen.getValue(id)
            if (picked.size >= count) break
            if (LocalMusic.isLocal(id) || !block.allows(track) || isQuiet(track.artist) || rejects(id) || !artistsTaken.add(artistKey(track.artist))) continue
            picked += track
        }
        return picked
    }

    /**
     * The songs heard last, the latest first, one per artist, up to [count]: what autoplay starts from once the radio of the
     * chosen song has nothing left. Not those of [skip], nor a song left more than heard, asked not to count or blocked.
     */
    fun recentSeeds(skip: Set<String>, block: Blocklist = Blocklist(), count: Int): List<TrackRef> {
        val picked = ArrayList<TrackRef>()
        val artistsTaken = HashSet<String>()
        for (s in heard.sortedByDescending { it.at }) {
            if (picked.size >= count) break
            val id = s.track.videoId
            if (id in skip || LocalMusic.isLocal(id) || songScore(id) <= 0 || !block.allows(s.track)) continue
            if (dislikes(s.track.artist) || isQuiet(s.track.artist) || !artistsTaken.add(artistKey(s.track.artist))) continue
            picked += s.track
        }
        return picked
    }

    companion object {
        const val HEARD = 1.0
        const val LIKED = 2.5
        const val SKIPPED = -1.2
        const val PLAY_HALF_LIFE_MS = 21L * 24 * 60 * 60 * 1000
        const val LIKE_HALF_LIFE_MS = 90L * 24 * 60 * 60 * 1000
        const val KNOWN = 0.5
        const val DISLIKED = -2.0
        /** A song below this score is left out of suggestions; a single old skip decays past it. */
        const val DROP_BELOW = -0.8
        const val MIN_SEED = 0.5
        const val CONTEXT_WINDOW_MS = 60L * 24 * 60 * 60 * 1000
        const val MIN_CONTEXT = 5
        const val MAX_ARTISTS = 60
        const val MAX_SONGS = 800
        /** The share of a song a guest artist of it gets ("A feat. B": B). */
        const val FEATURED = 0.5
        /** What a listen left before [HALF] percent of the song counts for, against one heard further. */
        const val PARTIAL = 0.5
        const val HALF = 50

        /**
         * What a listen counts for by how much of the song played ([playedPct]): [PARTIAL] when it was left before half of
         * it, whole when it went further or that is not known (it still plays, or it was heard before this was kept).
         */
        fun share(playedPct: Int?) = if (playedPct != null && playedPct < HALF) PARTIAL else 1.0

        /** The share of a song of [durationMs] that [playedMs] of it make, in percent up to 100; null when its length is not known. */
        fun playedPct(playedMs: Long, durationMs: Long): Int? = if (durationMs <= 0) null else (playedMs * 100 / durationMs).coerceIn(0, 100).toInt()

        /** The seeds take turns among this many times as many songs. */
        const val SEED_POOL = 3
        private const val DAY_MS = 24L * 60 * 60 * 1000

        /** The day [at] falls on, counted from the epoch on a clock [offsetMs] ahead of UTC: a new one begins at the person's midnight. */
        fun dayOf(at: Long, offsetMs: Int) = Math.floorDiv(at + offsetMs, DAY_MS)

        /** What the listens of one song add to its artist: each listen after the first adds less, so one song played over and over does not make the artist the person's favourite. */
        fun diminished(heard: Double) = if (heard <= 1.0) heard else 1.0 + kotlin.math.ln(heard)

        /** The parts of a day, for the mix that suits the time: morning, afternoon, evening and night. */
        val BUCKETS = listOf("morning", "afternoon", "evening", "night")

        fun bucketOf(hour: Int) = when (hour) {
            in 5..10 -> "morning"
            in 11..16 -> "afternoon"
            in 17..21 -> "evening"
            else -> "night"
        }

        private fun decay(ageMs: Long, halfLifeMs: Long) = 0.5.pow(ageMs.coerceAtLeast(0).toDouble() / halfLifeMs)

        private fun localHour(at: Long) = Calendar.getInstance().apply { timeInMillis = at }.get(Calendar.HOUR_OF_DAY)

        private val CHANNEL_SUFFIX = Regex("""\s*(?:-\s*topic|vevo|official(?:\s+channel)?)$""", RegexOption.IGNORE_CASE)
        private val ARTIST_SPLIT = Regex("""\s*(?:,|&|\bx\b|\bfeat\.?|\bft\.?|\bvà\b|\band\b)\s*""", RegexOption.IGNORE_CASE)
        private val PUNCTUATION = Regex("""[^\p{L}\p{N}]+""")

        /** The first artist of a credit like "A, B & C" as it is written, without "- Topic", "VEVO" or "Official". */
        fun artistLabel(credit: String): String {
            val first = ARTIST_SPLIT.split(CHANNEL_SUFFIX.replace(credit.trim(), "")).first()
            return CHANNEL_SUFFIX.replace(first, "").trim()
        }

        /** What tells one artist from another: the first artist of a credit in plain lower-case letters (as the UI does). */
        fun artistKey(credit: String) = keyOf(artistLabel(credit))

        /** Every artist of a credit like "A feat. B & C" as [artistKey] gives them, the first ([artistKey]) first, each once. */
        fun artistKeys(credit: String): List<String> {
            val first = artistKey(credit)
            val others = ARTIST_SPLIT.split(CHANNEL_SUFFIX.replace(credit.trim(), "")).drop(1)
                .map { keyOf(CHANNEL_SUFFIX.replace(it, "").trim()) }
                .filter { it.isNotEmpty() && it != first }
            return listOf(first) + others.distinct()
        }

        /** [label] in plain lower-case letters and digits, one space between words. */
        fun keyOf(label: String) = PUNCTUATION.replace(label.lowercase(), " ").trim()
    }
}
