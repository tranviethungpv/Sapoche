package app.sapoche.sync

/**
 * Coarse music-region classifier (A2) and context profile builder (A4) for context-aware autoplay.
 * Pure, offline, deterministic — mirrors `MusicRegion.swift` and `music_region.dart`.
 */
object MusicRegion {
    const val ZH = "zh"
    const val JA = "ja"
    const val KO = "ko"
    const val VI = "vi"
    const val TH = "th"
    const val IN = "in"
    const val ES = "es"
    const val WEST = "west"
    const val OTHER = "other"
    const val UNKNOWN = "?"

    /** Pure-context threshold: dominant region >= 80% with at least 5 labelled tracks. */
    const val PURE_MIN_PCT = 80
    const val PURE_MIN_LABELLED = 5

    /** Minimum certain script votes for an artist to carry a region for Latin-titled tracks. */
    const val ARTIST_MIN_VOTES = 2

    data class ScriptResult(val region: String, val sure: Boolean)

    data class ContextProfile(
        val dominant: String,
        val dominantPct: Int,
        val labelledCount: Int,
        val totalCount: Int,
        val pure: Boolean,
        val shares: Map<String, Double>,
    ) {
        val hasProfile: Boolean get() = dominant != UNKNOWN

        /** How well a track of [region] fits this context: 1 for dominant, [unknownFit] for unknown, ratio for secondary, 0 for off-context. */
        fun fit(region: String, unknownFit: Double = 0.5): Double {
            if (!hasProfile) return 1.0
            if (region == dominant) return 1.0
            if (region == UNKNOWN) return unknownFit
            val domShare = shares[dominant] ?: return 0.0
            val share = shares[region] ?: return 0.0
            if (domShare <= 0.0) return 0.0
            return (share / domShare).coerceIn(0.0, 1.0)
        }

        companion object {
            val EMPTY = ContextProfile(UNKNOWN, 0, 0, 0, false, emptyMap())
        }
    }

    private val VI_UNIQUE = setOf(
        'đ', 'Đ', 'ă', 'Ă', 'ơ', 'Ơ', 'ư', 'Ư',
        'ả', 'ạ', 'ằ', 'ắ', 'ẳ', 'ẵ', 'ặ', 'ầ', 'ấ', 'ẩ', 'ẫ', 'ậ',
        'ẻ', 'ẽ', 'ẹ', 'ề', 'ế', 'ể', 'ễ', 'ệ',
        'ỉ', 'ĩ', 'ị',
        'ỏ', 'ọ', 'ồ', 'ố', 'ổ', 'ỗ', 'ộ', 'ờ', 'ớ', 'ở', 'ỡ', 'ợ',
        'ủ', 'ũ', 'ụ', 'ừ', 'ứ', 'ử', 'ữ', 'ự',
        'ỳ', 'ỷ', 'ỹ', 'ỵ',
        'Ả', 'Ạ', 'Ằ', 'Ắ', 'Ẳ', 'Ẵ', 'Ặ', 'Ầ', 'Ấ', 'Ẩ', 'Ẫ', 'Ậ',
        'Ẻ', 'Ẽ', 'Ẹ', 'Ề', 'Ế', 'Ể', 'Ễ', 'Ệ',
        'Ỉ', 'Ĩ', 'Ị',
        'Ỏ', 'Ọ', 'Ồ', 'Ố', 'Ổ', 'Ỗ', 'Ộ', 'Ờ', 'Ớ', 'Ở', 'Ỡ', 'Ợ',
        'Ủ', 'Ũ', 'Ụ', 'Ừ', 'Ứ', 'Ử', 'Ữ', 'Ự',
        'Ỳ', 'Ỷ', 'Ỹ', 'Ỵ',
    )

    private val CHIP_RULES: List<Pair<String, List<String>>> = listOf(
        ZH to listOf("mandopop", "cantopop", "c-pop", "cpop", "chinese", "taiwanese", "hokkien", "hong kong"),
        JA to listOf("j-pop", "jpop", "j-rock", "jrock", "japanese", "anison", "anime", "city pop", "vocaloid", "enka"),
        KO to listOf("k-pop", "kpop", "korean", "k-indie", "k-r&b", "k-hip", "trot"),
        VI to listOf("v-pop", "vpop", "vietnamese", "bolero"),
        TH to listOf("thai", "t-pop", "tpop", "luk thung"),
        IN to listOf("bollywood", "punjabi", "hindi", "indian", "tamil", "telugu", "desi"),
        ES to listOf("latin", "reggaeton", "hispanic", "spanish", "salsa", "bachata", "corridos", "mexican", "cumbia"),
    )

    /** Maps a YouTube Music radio chip label (in English, `hl=en`) to a region code, or null for non-region chips. */
    fun fromChip(label: String): String? {
        val low = label.lowercase().trim()
        if (low.isEmpty()) return null
        for ((region, keywords) in CHIP_RULES) {
            if (keywords.any { it in low }) return region
        }
        return null
    }

    /** Classifies a track purely from the Unicode scripts of its [title], [artist] and optional [album]. */
    fun fromScript(title: String, artist: String, album: String? = null): ScriptResult {
        var hasHan = false
        var hasEs = false
        fun scan(text: String?): ScriptResult? {
            if (text.isNullOrEmpty()) return null
            for (ch in text) {
                val code = ch.code
                if (code in 0x3040..0x30FF || code in 0x31F0..0x31FF) return ScriptResult(JA, true)
                if (code in 0xAC00..0xD7AF || code in 0x1100..0x11FF || code in 0x3130..0x318F) return ScriptResult(KO, true)
                if (code in 0x0E00..0x0E7F) return ScriptResult(TH, true)
                if (code in 0x0900..0x0CFF) return ScriptResult(IN, true)
                if (ch in VI_UNIQUE) return ScriptResult(VI, true)
                if (code in 0x4E00..0x9FFF || code in 0x3400..0x4DBF) hasHan = true
                if (ch == 'ñ' || ch == 'Ñ' || ch == '¿' || ch == '¡') hasEs = true
            }
            return null
        }
        scan(title)?.let { return it }
        scan(artist)?.let { return it }
        scan(album)?.let { return it }
        if (hasHan) return ScriptResult(ZH, false)
        if (hasEs) return ScriptResult(ES, true)
        return ScriptResult(UNKNOWN, false)
    }

    /** Builds an in-memory `artistKey -> region` table from [tracks] using certain script votes (>= [ARTIST_MIN_VOTES]). */
    fun buildArtistRegions(tracks: Iterable<TrackRef>): Map<String, String> {
        val votes = HashMap<String, HashMap<String, Int>>()
        for (track in tracks) {
            val res = fromScript(track.title, track.artist)
            if (!res.sure || res.region == UNKNOWN) continue
            val key = Taste.artistKey(track.artist)
            if (key.isEmpty()) continue
            val counts = votes.getOrPut(key) { HashMap() }
            counts[res.region] = (counts[res.region] ?: 0) + 1
        }
        val out = HashMap<String, String>()
        for ((artist, counts) in votes) {
            val best = counts.entries.maxWithOrNull(compareBy<Map.Entry<String, Int>> { it.value }.thenBy { it.key }) ?: continue
            if (best.value >= ARTIST_MIN_VOTES) out[artist] = best.key
        }
        return out
    }

    /** Classifies [track] using explicit [trackRegions] (e.g. from chip radios), script, then [artistRegions]. */
    fun classify(
        track: TrackRef,
        artistRegions: Map<String, String> = emptyMap(),
        trackRegions: Map<String, String> = emptyMap(),
        album: String? = null,
    ): String {
        val explicit = trackRegions[track.videoId]
        if (explicit != null && explicit != UNKNOWN) return explicit
        val script = fromScript(track.title, track.artist, album)
        if (script.sure) return script.region
        val artistReg = artistRegions[Taste.artistKey(track.artist)]
        if (artistReg != null && artistReg != UNKNOWN) return artistReg
        if (script.region == ZH) return ZH
        return UNKNOWN
    }

    /**
     * Computes the [ContextProfile] of [contextTracks]. When [singleSeedRegion] is given (from a region chip on a
     * single-song context), that single-song context is treated as pure in that region.
     */
    fun profile(
        contextTracks: List<TrackRef>,
        artistRegions: Map<String, String> = emptyMap(),
        trackRegions: Map<String, String> = emptyMap(),
        singleSeedRegion: String? = null,
    ): ContextProfile {
        if (contextTracks.isEmpty()) {
            if (singleSeedRegion != null && singleSeedRegion != UNKNOWN) {
                return ContextProfile(singleSeedRegion, 100, 1, 1, pure = true, shares = mapOf(singleSeedRegion to 1.0))
            }
            return ContextProfile.EMPTY
        }
        val counts = HashMap<String, Int>()
        var labelled = 0
        for (track in contextTracks) {
            val reg = classify(track, artistRegions, trackRegions)
            if (reg != UNKNOWN) {
                counts[reg] = (counts[reg] ?: 0) + 1
                labelled++
            }
        }
        if (labelled == 0) {
            if (contextTracks.size == 1 && singleSeedRegion != null && singleSeedRegion != UNKNOWN) {
                return ContextProfile(singleSeedRegion, 100, 1, 1, pure = true, shares = mapOf(singleSeedRegion to 1.0))
            }
            return ContextProfile(UNKNOWN, 0, 0, contextTracks.size, pure = false, shares = emptyMap())
        }
        val top = counts.entries.maxWith(compareBy<Map.Entry<String, Int>> { it.value }.thenBy { it.key })
        val dominant = top.key
        val pct = (top.value * 100) / labelled
        val shares = counts.mapValues { it.value.toDouble() / labelled }
        val pure = (labelled >= PURE_MIN_LABELLED && pct >= PURE_MIN_PCT) ||
            (contextTracks.size == 1 && singleSeedRegion != null && singleSeedRegion == dominant)
        return ContextProfile(dominant, pct, labelled, contextTracks.size, pure, shares)
    }

    /**
     * Picks up to [maxExtra] representative seed videoIds from [contextTracks] (excluding [anchor]) belonging to
     * [profile]'s dominant region, favouring artists frequent in the context and rotating by [round].
     */
    fun representativeSeeds(
        contextTracks: List<TrackRef>,
        anchor: String,
        profile: ContextProfile,
        artistRegions: Map<String, String> = emptyMap(),
        trackRegions: Map<String, String> = emptyMap(),
        round: Int = 0,
        maxExtra: Int = 2,
    ): List<String> {
        if (contextTracks.size <= 1 || maxExtra <= 0) return emptyList()
        val artistFreq = HashMap<String, Int>()
        for (track in contextTracks) {
            val key = Taste.artistKey(track.artist)
            if (key.isNotEmpty()) artistFreq[key] = (artistFreq[key] ?: 0) + 1
        }
        val candidates = contextTracks.filter {
            it.videoId != anchor && (!profile.hasProfile || classify(it, artistRegions, trackRegions) == profile.dominant)
        }.ifEmpty { contextTracks.filter { it.videoId != anchor } }
        if (candidates.isEmpty()) return emptyList()

        // Group candidates by artist, order artists by frequency desc then key asc
        val byArtist = LinkedHashMap<String, ArrayList<TrackRef>>()
        for (track in candidates) {
            byArtist.getOrPut(Taste.artistKey(track.artist)) { ArrayList() } += track
        }
        val artists = byArtist.keys.sortedWith(compareByDescending<String> { artistFreq[it] ?: 0 }.thenBy { it })
        val picked = ArrayList<String>()
        val start = Math.floorMod(round, artists.size)
        for (i in artists.indices) {
            if (picked.size >= maxExtra) break
            val list = byArtist[artists[(start + i) % artists.size]] ?: continue
            val track = list[Math.floorMod(round, list.size)]
            if (track.videoId !in picked) picked += track.videoId
        }
        return picked
    }
}
