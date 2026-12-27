package app.sapoche.core

import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/**
 * What the full player shows about a song. Every answer is kept for a while, so going back and forth between
 * songs, or opening the same page twice, does not ask again; lyrics are kept in files.
 */
class MusicFeed(
    private val music: MusicSource,
    private val lyricsClient: LyricsClient,
    private val lyricsStore: LyricsStore,
    private val now: () -> Long = System::currentTimeMillis,
) {
    private val next = Recent<String, WatchNext>()
    private val related = Recent<String, Related>()
    private val views = Recent<String, Long>(VIEWS_KEPT)
    private val artists = Recent<String, ArtistPage>()
    private val collections = Recent<String, CollectionPage>()
    private val searches = Recent<String, SearchPage>()
    private val lyricsLock = Mutex()
    private var trendingKept: Triple<String, Long, List<MusicShelf>>? = null
    private val homes = HashMap<String, Pair<Long, MusicHome>>()
    private var chartsKept: Pair<Long, List<MusicShelf>>? = null

    /** The radio of the song, with where its lyrics and related page are. */
    suspend fun watchNext(videoId: String): WatchNext = next.getOrPut(videoId) { music.watchNext(videoId) }

    /** The square cover of a song, which YouTube itself only has inside a wide picture; null when [videoId] is a video. */
    suspend fun songCover(videoId: String): String? =
        watchNext(videoId).tracks.firstOrNull { it.videoId == videoId && it.isSong }?.thumbUrl

    /** A radio filtered by one of its filter chips, cached in memory. */
    suspend fun watchNextChip(playlistId: String, params: String? = null): WatchNext =
        next.getOrPut("chip:$playlistId:${params.orEmpty()}") { music.watchNextChip(playlistId, params) }

    /** The next page of a radio, cached in memory. */
    suspend fun watchNextMore(continuation: String): WatchNext =
        next.getOrPut("more:$continuation") { music.watchNextMore(continuation) }

    /** How many times the video was watched or the song played; null when YouTube does not say (and asked again then). */
    suspend fun views(videoId: String): Long? =
        views.peek(videoId) ?: music.views(videoId)?.also { views.put(videoId, it) }

    suspend fun related(videoId: String): Related? {
        val page = watchNext(videoId).relatedId ?: return null
        return related.getOrPut(page) { music.related(page) }
    }

    suspend fun artist(artistId: String): ArtistPage = artists.getOrPut(artistId) { music.artist(artistId) }

    /** An album or a playlist, with its first songs. */
    suspend fun collection(id: String): CollectionPage = collections.getOrPut(id) { music.collection(id) }

    /** The next songs of a long playlist; asked for as the person scrolls, so not kept. */
    suspend fun more(token: String): Continuation = music.more(token)

    /** What YouTube Music shows everybody, kept for [TRENDING_MS] (and not shown in another language than it was asked in). */
    suspend fun trending(language: String = "en"): List<MusicShelf> {
        trendingKept?.let { (kept, at, shelves) -> if (kept == language && now() - at < TRENDING_MS) return shelves }
        return music.trending(language).also { trendingKept = Triple(language, now(), it) }
    }

    /** The home page with its moods, or the shelves of one mood; kept for [TRENDING_MS] like [trending], one answer per language and mood. */
    suspend fun home(language: String = "en", params: String? = null): MusicHome {
        val key = "$language\n${params.orEmpty()}"
        synchronized(homes) { homes[key] }?.let { (at, home) -> if (now() - at < TRENDING_MS) return home }
        return music.home(language, params).also { synchronized(homes) { homes[key] = now() to it } }
    }

    /** The charts of the person's country, kept for [TRENDING_MS]. */
    suspend fun charts(): List<MusicShelf> {
        chartsKept?.let { (at, shelves) -> if (now() - at < TRENDING_MS) return shelves }
        return music.charts().also { chartsKept = now() to it }
    }

    /** Everything matching [query], or only what [params] (a filter of the page) keeps; kept, so going back to it is free. */
    suspend fun searchPage(query: String, params: String?): SearchPage =
        searches.getOrPut("${params.orEmpty()}\n$query") { music.searchPage(query, params) }

    /** The results after those of [searchPage]; asked for as the person scrolls, so not kept. */
    suspend fun searchMore(token: String): SearchPage = music.searchMore(token)

    /** Songs matching [query], as audio releases or as videos. */
    suspend fun search(query: String, songs: Boolean): List<MusicTrack> =
        if (songs) music.searchSongs(query) else music.searchVideos(query)

    /**
     * The lyrics of a song: lyrics with times when LRCLIB has them, else the plain words YouTube Music has, else
     * null. A failed attempt (no network) is not kept, so the next look tries again.
     */
    suspend fun lyrics(videoId: String, title: String, artist: String, durationSec: Long): Lyrics? = lyricsLock.withLock {
        when (val kept = lyricsStore.get(videoId)) {
            is KeptLyrics.Found -> return@withLock kept.lyrics
            is KeptLyrics.Missing -> if (now() - kept.checkedAt < MISSING_MS) return@withLock null
            null -> Unit
        }
        val timed = lyricsClient.find(title, artist, durationSec)
        val found = if (timed?.synced == true) timed else plainFromYoutube(videoId) ?: timed
        if (found != null) lyricsStore.putFound(videoId, found) else lyricsStore.putMissing(videoId, now())
        found
    }

    private suspend fun plainFromYoutube(videoId: String): Lyrics? {
        val page = watchNext(videoId).lyricsId ?: return null
        return music.lyrics(page)?.let { Lyrics(emptyList(), it) }
    }

    /** The last few answers, oldest let go first. */
    private class Recent<K, V : Any>(private val size: Int = 24) {
        private val map = object : LinkedHashMap<K, V>(16, 0.75f, true) {
            override fun removeEldestEntry(eldest: MutableMap.MutableEntry<K, V>) = this.size > size
        }

        fun peek(key: K): V? = synchronized(map) { map[key] }

        fun put(key: K, value: V) {
            synchronized(map) { map[key] = value }
        }

        suspend fun getOrPut(key: K, load: suspend () -> V): V {
            synchronized(map) { map[key] }?.let { return it }
            return load().also { synchronized(map) { map[key] = it } }
        }
    }

    companion object {
        /** How many songs the number of views is kept for. */
        const val VIEWS_KEPT = 200

        /** A song without lyrics is looked up again after this long. */
        const val MISSING_MS = 7L * 24 * 60 * 60 * 1000

        /** The home page of YouTube Music changes by the hour at most. */
        const val TRENDING_MS = 6L * 60 * 60 * 1000
    }
}
