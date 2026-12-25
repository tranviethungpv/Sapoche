package app.sapoche.sync

/**
 * What autoplay remembers of this listening session, in memory only and for [ttlMs] (G5): songs of autoplay the person took
 * off the queue or left do not come back, the artist of a song they left rests for a few batches, and a song of autoplay
 * they liked is a seed of the next batch. A song whose radio had nothing left is not asked again. Nothing is written to
 * the library: what lasts is [Taste]'s business.
 *
 * It keeps no clock: the caller passes the time in. Its methods take turns: the screen and the search for songs both use it.
 */
class SessionMemory(private val ttlMs: Long = SESSION_MS) {
    private class Left(val id: String, val key: String, val at: Long)
    private class Liked(val id: String, val at: Long)

    private val songs = ArrayList<Left>()
    private val artists = LinkedHashMap<String, Int>()
    private val liked = ArrayList<Liked>()
    private val dry = HashMap<String, Long>()

    /** A song of autoplay was taken off the queue or left. [rests] its artist for the next [REST_BATCHES] batches. */
    @Synchronized
    fun left(track: TrackRef, now: Long, rests: Boolean) {
        songs += Left(track.videoId, Suggestions.songKey(track), now)
        val artist = Taste.artistKey(track.artist)
        if (rests && artist.isNotEmpty()) artists[artist] = REST_BATCHES
    }

    /** A song of autoplay was liked: the next batch looks for songs like it. */
    @Synchronized
    fun liked(track: TrackRef, now: Long) {
        liked.removeAll { it.id == track.videoId }
        liked += Liked(track.videoId, now)
        while (liked.size > MAX_LIKED) liked.removeAt(0)
    }

    /** The ids of the songs that stay out, and their keys (other versions of them). */
    @Synchronized
    fun songsOut(now: Long): Pair<Set<String>, Set<String>> {
        songs.removeAll { now - it.at > ttlMs }
        return songs.mapTo(HashSet()) { it.id } to songs.mapTo(HashSet()) { it.key }
    }

    /** The artists resting now, except [except] (the song the person chose, or what the context is about). */
    @Synchronized
    fun resting(except: Set<String>): Set<String> = artists.keys.filterTo(HashSet()) { it !in except }

    /** The songs liked in this session, the latest first, that seed the next batch. */
    @Synchronized
    fun likedSeeds(now: Long): List<String> {
        liked.removeAll { now - it.at > ttlMs }
        return liked.asReversed().map { it.id }
    }

    /** The radio of the song [id] had nothing left to give. */
    @Synchronized
    fun ranDry(id: String, now: Long) {
        dry[id] = now
    }

    /** The songs whose radio had nothing left in this session. */
    @Synchronized
    fun drySeeds(now: Long): Set<String> {
        dry.values.removeAll { now - it > ttlMs }
        return dry.keys.toSet()
    }

    /** A batch was made: the artists that rested through it come closer to the end of their rest. */
    @Synchronized
    fun batchDone() {
        val it = artists.entries.iterator()
        while (it.hasNext()) {
            val e = it.next()
            if (e.value <= 1) it.remove() else e.setValue(e.value - 1)
        }
    }

    /** Whether there is anything to say about it. */
    @Synchronized
    fun isEmpty(now: Long): Boolean = songsOut(now).first.isEmpty() && artists.isEmpty() && likedSeeds(now).isEmpty()

    companion object {
        /** How long a session is remembered: as long as the songs heard count for autoplay's own seeds. */
        const val SESSION_MS = 6L * 60 * 60 * 1000

        /** The batches an artist rests for after a song of theirs was left. */
        const val REST_BATCHES = 2

        /** The songs liked that seed a batch: a few, the latest. */
        const val MAX_LIKED = 2
    }
}
