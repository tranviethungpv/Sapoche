import Foundation

/// What to offer to play. YouTube lists related songs beside any song, so suggestions come from a few songs the person
/// loves most (the seeds, chosen by [Taste] from what they heard, liked and left after a few seconds). The lists are
/// kept for [freshMs], so opening the app shows them at once, even offline, and the network is only used to renew them.
actor SuggestionFeed {
    /// What this session left, took off or liked among autoplay's songs (G5); in memory only.
    private let session = SessionMemory()

    static let offerCount = 5
    static let forYouCount = 30
    static let discoverCount = 20
    static let contextCount = 20
    static let seedCount = 8
    static let freshMs: Int64 = 12 * 60 * 60 * 1000
    /// Songs looked at for each one that is given, so ranking has a choice.
    private static let poolFactor = 4
    static let statsMs: Int64 = 30 * 24 * 60 * 60 * 1000
    static let song = "song"
    static let artist = "artist"
    private static let recentMs: Int64 = 7 * 24 * 60 * 60 * 1000
    /// A loved song heard this week comes back in autoplay once it was not heard for this long.
    private static let familiarRestMs: Int64 = 2 * 24 * 60 * 60 * 1000
    /// Listens this recent tell which of autoplay's songs the person heard in this sitting.
    private static let sessionMs: Int64 = 6 * 60 * 60 * 1000
    /// When the radios hold nothing but songs heard this week, songs heard longer ago than this are given again.
    private static let tiredMs: Int64 = 60 * 60 * 1000
    /// The songs heard lately that one round tries when the chosen song's radio has nothing left.
    private static let recentTries = 3

    private let store: LibraryStore
    private let resolver: StreamResolver
    private let music: MusicFeed
    private let now: @Sendable () -> Int64
    /// Whether the phone reaches the internet: without it, the Familiar chip only offers songs that are downloaded (G10).
    private let online: @Sendable () -> Bool
    private let log: @Sendable (String) -> Void
    private let renewing = AsyncMutex()
    private var cachedTaste: Taste?
    private var cachedAim = Suggestions.NewArtistAim(every: 5, newHeardPct: 0, knownHeardPct: 0, total: 0, enough: false)
    private var cachedTasteVersion: Int64 = -1
    private var cachedTasteAt: Int64 = 0
    private static let tasteTtlMs: Int64 = 60 * 1000

    // Session-level context feedback (A4/A7/C1)
    private var lastProfile: MusicRegion.ContextProfile = .empty
    private var lastArtistRegions: [String: String] = [:]
    private var lastTrackRegions: [String: String] = [:]
    private var lastChips: [RadioChip] = []
    private var activeChipLabel: String?

    /// The radio of the chip the person chose, kept for the next batches while the song it was chosen for stays (G6).
    private final class ChipHold {
        let label: String
        let anchor: String
        var tracks: [TrackRef]
        var continuation: String?
        var given = 0
        /// The songs come from this phone's library, not from a radio of YouTube (G10).
        let isFamiliar: Bool
        init(label: String, anchor: String, tracks: [TrackRef], continuation: String?, isFamiliar: Bool = false) {
            self.label = label; self.anchor = anchor; self.tracks = tracks; self.continuation = continuation; self.isFamiliar = isFamiliar
        }
    }
    private var chipHold: ChipHold?

    static let discoveryAuto = "auto"
    static let discoveryFamiliar = "familiar"
    static let discoveryNew = "new"

    /// How far autoplay goes from what the person knows, from Settings: `auto`, `familiar` or `new` (G12).
    private(set) var discovery = SuggestionFeed.discoveryAuto

    func setDiscovery(_ level: String) {
        let next = (level == Self.discoveryFamiliar || level == Self.discoveryNew) ? level : Self.discoveryAuto
        if next == discovery { return }
        discovery = next
        EventLog.k("suggest", "autoplay discovery set to \(next)")
    }

    /// The song carrying on was from and the artist of the last song it gave, so the next batch does not start with that artist (G7).
    private var lastBatch: (anchor: String, artist: String)?

    /// The id of the chip of Sapoche's own, "Familiar": no YouTube radio stands behind it (G10).
    static let familiarId = "sapoche:familiar"
    private static let maxReasons = 200
    /// How much of the most loved artist's score an artist needs for "because you often listen to" to be true.
    private static let fondReasonMin = 0.4

    /// Why autoplay chose each song it lined up, by video id: a code and what it is about, as `fond|Artist` (G10). Never logged.
    private var reasons: [String: String] = [:]
    private var reasonOrder: [String] = []

    private func noteReasons(_ picked: [String: String]) {
        for (id, why) in picked {
            reasonOrder.removeAll { $0 == id }
            reasonOrder.append(id)
            reasons[id] = why
        }
        while reasonOrder.count > Self.maxReasons { reasons[reasonOrder.removeFirst()] = nil }
    }
    private var strictOffContextNext = false
    private var contextRound = 0

    /// Current autoplay context region and radio filter chips for the Up Next header (C1).
    func contextInfo() -> [String: Any] {
        var out: [String: Any] = [
            "region": lastProfile.dominant,
            "pure": lastProfile.pure,
            "chips": lastChips.map { c -> [String: Any] in
                var m: [String: Any] = ["label": c.label, "playlistId": c.playlistId]
                if let p = c.params { m["params"] = p }
                return m
            },
        ]
        if let activeChipLabel { out["activeChip"] = activeChipLabel }
        out["reasons"] = reasons
        return out
    }

    /// The filter chips of the radio of [videoId], for the Up Next header when no round of autoplay in this run has given
    /// any: the app was just opened, or a long queue is still to be played, and the chips would not show until it ran out.
    func warmContext(_ videoId: String) async {
        guard lastChips.isEmpty else { return }
        let chips: [RadioChip]
        do {
            chips = try await music.watchNext(videoId).chips
        } catch {
            EventLog.w("suggest", "no chips for the autoplay context: \(type(of: error))")
            return
        }
        if lastChips.isEmpty { lastChips = chips }
    }

    /// Generates a radio directly from a playlist/album's [contextTracks] (C2).
    func contextRadio(_ contextTracks: [TrackRef], count: Int = 20) async throws -> [TrackRef] {
        if contextTracks.isEmpty { return [] }
        strictOffContextNext = false
        activeChipLabel = nil
        chipHold = nil
        let anchor = contextTracks[0].videoId
        let listens = try await store.listens().map(\.track)
        let liked = try await store.liked().map(\.track)
        let artistRegions = MusicRegion.buildArtistRegions(contextTracks + listens + liked)
        let prelim = MusicRegion.profile(contextTracks, artistRegions: artistRegions)
        let reps = MusicRegion.representativeSeeds(contextTracks, anchor: anchor, profile: prelim, artistRegions: artistRegions, round: 0, maxExtra: 2)
        var seeds = [anchor]
        for rep in reps where !seeds.contains(rep) { seeds.append(rep) }
        let weights = seeds.indices.map { $0 == 0 ? 1.0 : 0.8 }
        let picked = try await afterMany(seeds, exclude: [], count: count, weights: weights, contextTracks: contextTracks, repCount: reps.count)
        EventLog.k("suggest", "playlist radio: \(picked.count) songs from \(contextTracks.count) context tracks")
        return picked
    }

    /// Fetches songs from a user-selected radio filter chip (C1). The chip is kept for [anchor], the song the person chose,
    /// so the next batches carry on from its radio too (G6).
    /// `previousArtist` is the artist of the song the chip's songs follow, so the first of them is not by the same artist (G7).
    func filterByChip(_ playlistId: String, params: String?, label: String, anchor: String?, exclude: Set<String>, count: Int,
                      previousArtist: String? = nil) async throws -> [TrackRef] {
        if playlistId.isEmpty {
            activeChipLabel = nil
            chipHold = nil
            return []
        }
        if playlistId == Self.familiarId { return try await familiarChip(label, anchor: anchor, exclude: exclude, count: count, previousArtist: previousArtist) }
        let res = try await music.watchNextChip(playlistId, params: params)
        let tracks = res.tracks.map(\.ref)
        if tracks.isEmpty {
            EventLog.w("suggest", "the radio of the chosen chip gave no songs")
            return []
        }
        let hold = ChipHold(label: label, anchor: anchor ?? "", tracks: tracks, continuation: res.continuation)
        activeChipLabel = label.isEmpty ? nil : label
        chipHold = (anchor != nil && !label.isEmpty) ? hold : nil
        let picked = try await pickFromChip(hold, exclude: exclude, count: count, previousArtist: previousArtist)
        hold.given += picked.count
        noteBatchEnd(anchor, picked)
        noteReasons(Dictionary(picked.map { ($0.videoId, "chip|\(label)") }, uniquingKeysWith: { a, _ in a }))
        EventLog.k("suggest", "autoplay filtered by chip: \(picked.count) songs")
        return picked
    }

    /// The chip of Sapoche's own, "Familiar" (G10): what the person loves, from this phone, that suits the context. The
    /// songs liked and the ones heard often that were not heard in the last hour, and when they are few the radios of the two
    /// liked songs that suit best. Without the internet, only those that are downloaded. Like any chip it is kept for the
    /// next batches.
    private func familiarChip(_ label: String, anchor: String?, exclude: Set<String>, count: Int, previousArtist: String?) async throws -> [TrackRef] {
        let taste = try await loadTaste()
        let block = try await blocklist()
        let tired = try await store.heardSince(now() - Self.tiredMs)
        let profile = lastProfile, artistRegions = lastArtistRegions, trackRegions = lastTrackRegions
        let likedIds = try await store.likedIds()
        let downloaded = Set(try await store.downloads().filter { $0.state == LibraryStore.done }.map(\.track.videoId))
        // A song that is not on the phone cannot play without the internet
        let offline = !online()
        var seen = Set<String>()
        var loved: [TrackRef] = []
        for t in try await store.liked().map(\.track) + store.listens().map(\.track) {
            let isLoved = likedIds.contains(t.videoId) || taste.songScore(t.videoId) >= Suggestions.familiarMin
            if !isLoved || seen.contains(t.videoId) || exclude.contains(t.videoId) || tired.contains(t.videoId) || !block.allows(t) || !Suggestions.isSong(t) { continue }
            if offline && !downloaded.contains(t.videoId) { continue }
            if profile.hasProfile && profile.fit(MusicRegion.classify(t, artistRegions: artistRegions, trackRegions: trackRegions)) < 0.5 { continue }
            seen.insert(t.videoId)
            loved.append(t)
        }
        loved.sort { taste.songScore($0.videoId) + (likedIds.contains($0.videoId) ? 1 : 0) > taste.songScore($1.videoId) + (likedIds.contains($1.videoId) ? 1 : 0) }
        var songs = loved
        if !offline && songs.count < count * 2 && !loved.isEmpty {
            // Not enough of them: the radios of the two that suit best bring songs alike
            for seed in loved.prefix(2) {
                do {
                    songs += try await music.watchNext(seed.videoId).tracks.map(\.ref)
                        .filter { !exclude.contains($0.videoId) && !seen.contains($0.videoId) && !tired.contains($0.videoId) }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    EventLog.w("suggest", "no radio for the familiar chip: \(type(of: error))")
                }
            }
        }
        if songs.isEmpty {
            activeChipLabel = nil
            chipHold = nil
            EventLog.w("suggest", "familiar chip found nothing fitting the context")
            return []
        }
        let hold = ChipHold(label: label, anchor: anchor ?? "", tracks: songs, continuation: nil, isFamiliar: true)
        activeChipLabel = label.isEmpty ? nil : label
        chipHold = (anchor != nil && !label.isEmpty) ? hold : nil
        let picked = try await pickFromChip(hold, exclude: exclude, count: count, previousArtist: previousArtist)
        hold.given += picked.count
        noteBatchEnd(anchor, picked)
        noteReasons(Dictionary(picked.map { ($0.videoId, "familiar") }, uniquingKeysWith: { a, _ in a }))
        EventLog.k("suggest", "familiar chip: \(picked.count) songs (\(picked.filter { downloaded.contains($0.videoId) }.count) from downloads)")
        return picked
    }

    /// Up to [count] songs of the chip's radio that were not heard, queued or left, the way the first batch is made: at the
    /// discovery level chosen (G12), and none by `previousArtist` or by the artist of the song before it (G7).
    private func pickFromChip(_ hold: ChipHold, exclude: Set<String>, count: Int, previousArtist: String?) async throws -> [TrackRef] {
        let taste = try await loadTaste()
        let block = try await blocklist()
        let out = session.songsOut(now: now())
        let resting = session.resting(except: [])
        let pool = Suggestions.mix([hold.tracks], exclude: exclude.union(out.ids), limit: count * Self.poolFactor, excludeKeys: out.keys,
                                   allow: { Suggestions.welcome($0, taste: taste, block: block) && (resting.isEmpty || !resting.contains(Taste.artistKey($0.artist))) })
        let ranked = Suggestions.rank(pool, taste: taste, strangerEvery: strangerAim, affinityScale: affinityScale)
        let (spread, apart) = Suggestions.keepApart(ranked, previousArtist: previousArtist, within: count)
        if apart > 0 { EventLog.k("suggest", "\(apart) songs moved apart so no artist plays twice in a row") }
        return Array(spread.prefix(count))
    }

    /// One song in how many is by an artist new to the person: what Settings asks for, or what fits how they listen (G12).
    private var strangerAim: Int {
        discovery == Self.discoveryFamiliar ? 8 : discovery == Self.discoveryNew ? 3 : cachedAim.every
    }

    /// How much the fondness for an artist counts: half when the person asked for what is new (G12).
    private var affinityScale: Double { discovery == Self.discoveryNew ? 0.5 : 1.0 }

    /// The batch for `anchor` ended with the last of `picked`: the next one does not start with that artist (G7).
    private func noteBatchEnd(_ anchor: String?, _ picked: [TrackRef]) {
        if let anchor, let last = picked.last { lastBatch = (anchor, last.artist) }
    }

    /// The next batch from the chip kept for [anchor], from what its radio still has and then its next page. Nil when no
    /// chip is kept for this song, or its radio ran out: autoplay then goes back to the radio of the song (G6).
    private func chipBatch(_ anchor: String, exclude: Set<String>, count: Int, previousArtist: String?) async throws -> [TrackRef]? {
        // The person chose another song or list: the chip was for the one before
        if let kept = chipHold, kept.anchor != anchor { chipHold = nil; activeChipLabel = nil }
        guard let hold = chipHold else { return nil }
        var picked = try await pickFromChip(hold, exclude: exclude, count: count, previousArtist: previousArtist)
        if picked.count < count, let next = hold.continuation {
            do {
                let page = try await music.watchNextMore(next)
                hold.tracks += page.tracks.map(\.ref)
                hold.continuation = page.continuation
                picked = try await pickFromChip(hold, exclude: exclude, count: count, previousArtist: previousArtist)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                EventLog.w("suggest", "no next page for the chip radio: \(type(of: error))")
            }
        }
        if picked.isEmpty {
            chipHold = nil
            activeChipLabel = nil
            EventLog.w("suggest", "the chip radio ran out after \(hold.given) songs: back to the song's radio")
            return nil
        }
        hold.given += picked.count
        noteBatchEnd(anchor, picked)
        session.batchDone()
        noteReasons(Dictionary(picked.map { ($0.videoId, hold.isFamiliar ? "familiar" : "chip|\(hold.label)") }, uniquingKeysWith: { a, _ in a }))
        EventLog.k("suggest", "autoplay keeps the chip \(hold.label) for \(picked.count) more songs")
        return picked
    }

    /// Notes a song skipped during autoplay (A7): if off-context in a pure context, next batch drops the off-context slot.
    func noteSkipped(_ track: TrackRef) {
        session.left(track, now: now(), rests: true)
        guard lastProfile.pure else { return }
        let reg = MusicRegion.classify(track, artistRegions: lastArtistRegions, trackRegions: lastTrackRegions)
        if lastProfile.fit(reg) < 0.5 {
            strictOffContextNext = true
            EventLog.k("suggest", "left a song off the context, next batch keeps to \(lastProfile.dominant)")
        }
    }

    /// A song of autoplay was taken off the queue before it played: it does not come back in this session (G5).
    func noteRemoved(_ track: TrackRef) { session.left(track, now: now(), rests: false) }

    /// A song of autoplay was liked: the next batch looks for songs like it as well (G5).
    func noteLiked(_ track: TrackRef) { session.liked(track, now: now()) }

    init(store: LibraryStore, resolver: StreamResolver, music: MusicFeed,
         now: @escaping @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) },
         online: @escaping @Sendable () -> Bool = { true },
         log: @escaping @Sendable (String) -> Void = { _ in }) {
        self.store = store
        self.resolver = resolver
        self.music = music
        self.now = now
        self.online = online
        self.log = log
    }

    /// What the library says about the person, as of now.
    private func loadTaste() async throws -> Taste {
        let version = await store.tasteVersion
        let at = now()
        if let kept = cachedTaste, cachedTasteVersion == version, abs(at - cachedTasteAt) < Self.tasteTtlMs {
            return kept
        }
        let marks = try await store.tasteMarks()
        let allListens = try await store.listens()
        let allSkipped = try await store.skipped()
        // The songs a new person started with count as heard when they were chosen
        let starters = marks.filter { $0.kind == TasteMarks.starter }.compactMap { TasteMarks.starter(label: $0.label, at: $0.at) }
        // A song left before half of it counts for less than one heard further
        let heard = allListens.map {
            Stamped(track: $0.track, at: $0.at, weight: ListenSource.weight($0.source) * Taste.share($0.playedPct))
        } + starters
        let liked = try await store.liked().map { Stamped(track: $0.track, at: $0.at) }
        let skipped = allSkipped.map { Stamped(track: $0.track, at: $0.at, weight: ListenSource.skipWeight($0.source)) }
        let built = Taste(heard: heard, liked: liked, skipped: skipped, now: at,
                          quietSongs: Set(marks.filter { $0.kind == TasteMarks.quietSong }.map(\.key)),
                          quietArtists: Set(marks.filter { $0.kind == TasteMarks.quietArtist }.map(\.key)))
        let aim = Suggestions.newArtistAim(
            heard: allListens.map { ($0.track.artist, $0.at, $0.source) },
            skipped: allSkipped.map { ($0.track.artist, $0.at, $0.source) },
            now: at
        )
        if aim.enough {
            log("new artists aim at 1 in \(aim.every) (heard \(aim.newHeardPct)% of new, \(aim.knownHeardPct)% of known, \(aim.total) songs)")
        } else {
            EventLog.w("suggest", "new artists keep default 1 in \(aim.every) (only \(aim.total) suggested songs in 30d)")
        }
        if await store.tasteVersion == version {
            cachedTaste = built
            cachedAim = aim
            cachedTasteVersion = version
            cachedTasteAt = at
        }
        return built
    }

    private func blocklist() async throws -> Blocklist {
        let blocked = try await store.blocked()
        return Blocklist(songs: Set(blocked.filter { $0.kind == Self.song }.map(\.key)),
                         artists: Set(blocked.filter { $0.kind == Self.artist }.map(\.key)))
    }

    /// The lists kept for [seeds], the best loved seed first; a seed without a list is left out.
    private func kept(_ seeds: [String]) async throws -> [[TrackRef]] {
        var lists: [[TrackRef]] = []
        for seed in seeds {
            if let cached = try await store.cachedSuggestions(seed) { lists.append(cached.tracks) }
        }
        return lists
    }

    /// Songs to offer, from what is kept; nothing until there are seeds and their lists were fetched once.
    func forYou(limit: Int = SuggestionFeed.forYouCount) async throws -> [TrackRef] {
        let taste = try await loadTaste()
        let block = try await blocklist()
        let seeds = taste.seeds(Self.seedCount, block: block)
        return Suggestions.compose(try await kept(seeds), taste: taste, block: block, exclude: try await known(seeds), limit: limit, excludeKeys: try await knownKeys(), strangerEvery: cachedAim.every)
    }

    /// Songs by artists the person does not know yet, from what is kept: something new to try.
    func discover(limit: Int = SuggestionFeed.discoverCount) async throws -> [TrackRef] {
        let taste = try await loadTaste()
        let block = try await blocklist()
        let seeds = taste.seeds(Self.seedCount, block: block)
        return Suggestions.discover(try await kept(seeds), taste: taste, block: block, exclude: try await known(seeds), limit: limit, excludeKeys: try await knownKeys())
    }

    /// Fetches again the lists of the seeds whose list is missing or older than [freshMs], or all of them with [force].
    /// One failed seed does not stop the others; what was kept for it stays. Returns whether anything changed.
    func renew(force: Bool) async throws -> Bool {
        try await renewing.withLock { try await self.renewSeeds(force: force) }
    }

    private func renewSeeds(force: Bool) async throws -> Bool {
        let taste = try await loadTaste()
        let block = try await blocklist()
        let seeds = taste.seeds(Self.seedCount, block: block)
        var fetched = 0
        var keptFresh = 0
        for seed in seeds {
            let had = try await store.cachedSuggestions(seed)
            let wasFresh = !force && had != nil && now() - had!.fetchedAt < Self.freshMs
            if try await fetch(seed, force: force) {
                fetched += 1
            } else if wasFresh {
                keptFresh += 1
            }
        }
        let takingTurns = max(0, seeds.count - (Self.seedCount + 1) / 2)
        log("suggestions renewed: \(seeds.count) seeds, \(takingTurns) taking turns, \(fetched) fetched, \(keptFresh) kept")
        // The lists behind the mixes for each time of day stay too, so they are there when that time comes
        let context = Taste.buckets.flatMap { taste.contextSeeds($0, block: block).map(\.videoId) }
        try await store.keepSuggestionsFor(seeds + context)
        return fetched > 0
    }

    /// Fetches the radio of [seed] and keeps it, unless a fresh one is kept (and not forced). False when nothing changed.
    private func fetch(_ seed: String, force: Bool) async throws -> Bool {
        let kept = try await store.cachedSuggestions(seed)
        if !force, let kept, now() - kept.fetchedAt < Self.freshMs { return false }
        do {
            let songs = try await radioOf(seed).filter(Suggestions.isSong)
            try await store.putSuggestions(seed, songs, at: now())
            return true
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            log("could not fetch suggestions for \(seed): \(error.localizedDescription)")
            return false
        }
    }

    /// How the songs of each source fared in the last `statsMs`: heard, and left after a few seconds.
    func sourceStats() async throws -> [LibraryStore.SourceStats] {
        try await store.sourceStats(since: now() - Self.statsMs)
    }

    /// The songs kept for each seed, for the screens that say "because you listened to".
    func seedLists() async throws -> [(seed: String, tracks: [TrackRef])] {
        let seeds = try await loadTaste().seeds(Self.seedCount, block: try await blocklist())
        var lists: [(seed: String, tracks: [TrackRef])] = []
        for seed in seeds {
            if let cached = try await store.cachedSuggestions(seed) { lists.append((seed, cached.tracks)) }
        }
        return lists
    }

    /// A mix for this time of day: the songs the person plays at this hour, then what YouTube lists beside them. The part
    /// of the day and the songs, empty until enough was heard at this hour to say anything. A list that was not kept
    /// yet is fetched, so this may need the network.
    func contextMix(limit: Int = SuggestionFeed.contextCount) async throws -> (bucket: String, tracks: [TrackRef]) {
        let taste = try await loadTaste()
        let block = try await blocklist()
        let hour = Calendar.current.component(.hour, from: Date(timeIntervalSince1970: Double(now()) / 1000))
        let bucket = Taste.bucketOf(hour)
        let seeds = taste.contextSeeds(bucket, block: block)
        if seeds.isEmpty { return (bucket, []) }
        for seed in seeds { _ = try await fetch(seed.videoId, force: false) }
        let ids = seeds.map(\.videoId)
        let more = Suggestions.compose(try await kept(ids), taste: taste, block: block, exclude: Set(ids), limit: limit)
        return (bucket, Array((seeds + more).prefix(limit)))
    }

    /// Up to [count] songs to carry on with after [videoId], other than [exclude], what was heard lately and what the
    /// person does not want: the radio YouTube Music makes of the song, or what YouTube lists beside it when that
    /// cannot be had. Needs the network.
    func after(_ videoId: String, exclude: Set<String>, count: Int, contextTracks: [TrackRef] = []) async throws -> [TrackRef] {
        strictOffContextNext = false
        contextRound = 0
        chipHold = nil
        activeChipLabel = nil
        return try await afterMany([videoId], exclude: exclude, count: count, contextTracks: contextTracks)
    }

    /// Up to [count] songs to carry the personal queue on with, other than [exclude]: from the radio of [anchor],
    /// representative songs of [contextTracks] (A4), and of the last song autoplay gave that they heard. Needs the network.
    func carryOn(_ anchor: String, played: [String], exclude: Set<String>, count: Int, contextTracks: [TrackRef] = []) async throws -> [TrackRef] {
        // The song before this batch is the last one of the batch before it, or the chosen song when this is the first
        let previous = (lastBatch?.anchor == anchor ? lastBatch?.artist : nil) ?? contextTracks.first(where: { $0.videoId == anchor })?.artist
        if let kept = try await chipBatch(anchor, exclude: exclude, count: count, previousArtist: previous) { return kept }
        let heard = try await store.heardSince(now() - Self.sessionMs)
        let streak = Suggestions.skipStreak(played, heard: heard)
        let baseSeeds = Suggestions.carryOnSeeds(anchor, played: played, heard: heard)
        // No chip is kept for this song (or its radio ran out): carrying on is from the song's own radio
        activeChipLabel = nil
        if played.isEmpty {
            strictOffContextNext = false
            contextRound = 0
        }
        let round = contextRound
        let strict = strictOffContextNext
        strictOffContextNext = false
        contextRound = round + 1

        var repSeeds: [String] = []
        if contextTracks.count > 1 {
            let listens = try await store.listens().map(\.track)
            let liked = try await store.liked().map(\.track)
            let artistRegions = MusicRegion.buildArtistRegions(contextTracks + listens + liked)
            let prelim = MusicRegion.profile(contextTracks, artistRegions: artistRegions)
            repSeeds = MusicRegion.representativeSeeds(contextTracks, anchor: anchor, profile: prelim, artistRegions: artistRegions, round: round, maxExtra: 2)
        }
        var seeds = [anchor]
        var weights = [1.0]
        for rep in repSeeds where !seeds.contains(rep) {
            seeds.append(rep)
            weights.append(0.8)
        }
        if baseSeeds.count > 1, !seeds.contains(baseSeeds[1]) {
            seeds.append(baseSeeds[1])
            weights.append(0.7)
        }
        // A song of autoplay that was liked says more than a guess does: the next songs are looked for like it too
        for id in session.likedSeeds(now: now()) where !seeds.contains(id) {
            seeds.append(id)
            weights.append(1.0)
        }
        if streak >= Suggestions.goBackAfterSkips {
            log("autoplay goes back to the chosen song after \(streak) songs left in a row")
        } else {
            log(baseSeeds.count > 1 ? "autoplay carries on from the chosen song and the last song heard" : "autoplay carries on from the chosen song")
        }
        var batch = try await afterMany(seeds, exclude: exclude, count: count, weights: weights, contextTracks: contextTracks, strictOffContext: strict, repCount: repSeeds.count, useSession: true, previousArtist: previous)
        if batch.isEmpty {
            batch = try await fromRecent(used: seeds, exclude: exclude, count: count, contextTracks: contextTracks, previousArtist: previous)
        }
        noteBatchEnd(anchor, batch)
        return batch
    }

    /// Up to [count] songs like one the person heard lately, when the radios of [used] have nothing left: many songs left in
    /// a row use up the radio of the chosen song, and the music would stop. One song is tried at a time, and one that
    /// gives nothing is not asked again in this session.
    private func fromRecent(used: [String], exclude: Set<String>, count: Int, contextTracks: [TrackRef], previousArtist: String?) async throws -> [TrackRef] {
        let skip = session.drySeeds(now: now()).union(used)
        let recent = try await loadTaste().recentSeeds(skip: skip, block: try await blocklist(), count: Self.recentTries)
        var failed: [String] = []
        for seed in recent {
            let batch: [TrackRef]
            do {
                batch = try await afterMany([seed.videoId], exclude: exclude, count: count, contextTracks: contextTracks, useSession: true,
                                            previousArtist: previousArtist, standIn: seed)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                failed.append(seed.videoId)
                continue
            }
            if batch.isEmpty {
                session.ranDry(seed.videoId, now: now())
                continue
            }
            // The network is there, so a radio that failed is that song's own trouble: the next round tries others
            for id in failed { session.ranDry(id, now: now()) }
            EventLog.k("suggest", "the chosen song's radio has nothing left: \(batch.count) songs like one heard lately")
            return batch
        }
        if failed.count < recent.count { for id in failed { session.ranDry(id, now: now()) } }
        EventLog.w("suggest", "autoplay ran dry: nothing left like the chosen song or \(recent.count) heard lately, \(failed.count) radios failed")
        return []
    }

    /// Songs to put in place of autoplay's songs still to come, like [anchor] and [contextTracks], once they left
    /// `Suggestions.goBackAfterSkips` of autoplay's songs in a row ([played], the latest first). Needs the network.
    func turnBack(_ anchor: String, played: [String], exclude: Set<String>, count: Int, contextTracks: [TrackRef] = []) async throws -> [TrackRef] {
        let streak = Suggestions.skipStreak(played, heard: try await store.heardSince(now() - Self.sessionMs))
        if streak < Suggestions.goBackAfterSkips { return [] }
        log("autoplay's next songs make way for songs like the chosen song after \(streak) songs left in a row")
        // Songs left in a row: the chip's songs were not liked either
        chipHold = nil
        activeChipLabel = nil
        let round = contextRound
        contextRound += 1
        var repSeeds: [String] = []
        if contextTracks.count > 1 {
            let listens = try await store.listens().map(\.track)
            let liked = try await store.liked().map(\.track)
            let artistRegions = MusicRegion.buildArtistRegions(contextTracks + listens + liked)
            let prelim = MusicRegion.profile(contextTracks, artistRegions: artistRegions)
            repSeeds = MusicRegion.representativeSeeds(contextTracks, anchor: anchor, profile: prelim, artistRegions: artistRegions, round: round, maxExtra: 2)
        }
        var seeds = [anchor]
        for rep in repSeeds where !seeds.contains(rep) { seeds.append(rep) }
        let weights = seeds.indices.map { $0 == 0 ? 1.0 : 0.8 }
        return try await afterMany(seeds, exclude: exclude, count: count, weights: weights, contextTracks: contextTracks, repCount: repSeeds.count, useSession: true)
    }

    /// Up to [count] songs for a room that ran out, other than [exclude]: from the radios of [seeds] (the last song
    /// first), without the last song when the room left the last few of autoplay's songs ([played], the latest first; see
    /// `Suggestions.roomSeeds`). Needs the network.
    /// `members` holds, for each member, the artists of the songs they shared with the room: what the whole room likes
    /// counts for half in the ranking, beside this device's own taste (G9).
    func forRoom(_ seeds: [String], played: [String], exclude: Set<String>, count: Int, contextTracks: [TrackRef] = [],
                 members: [[String]] = []) async throws -> [TrackRef] {
        let heard = try await store.heardSince(now() - Self.sessionMs)
        let kept = Suggestions.roomSeeds(seeds, played: played, heard: heard)
        if kept.count < seeds.count { log("room autoplay leaves the last song out after \(Suggestions.skipStreak(played, heard: heard)) songs left in a row") }
        let weights = kept.indices.map { max(0.4, 1.0 - 0.15 * Double($0)) }
        let group = Suggestions.groupTaste(members)
        if !group.isEmpty { EventLog.k("suggest", "room autoplay ranks for \(members.filter { !$0.isEmpty }.count) members, \(group.count) artists offered") }
        return try await afterMany(kept, exclude: exclude, count: count, weights: weights, contextTracks: contextTracks, group: group)
    }

    private struct RadioResult {
        let tracks: [TrackRef]
        let chips: [RadioChip]
        let continuation: String?
        let fromRelated: Bool
    }

    /// Up to [count] songs to carry on with after the [seeds] together, as `after` does for one: the radio of each seed,
    /// taken in turns so no seed crowds out the others. A seed whose radio cannot be had is left out, so the others still
    /// count.
    func afterMany(_ seeds: [String], exclude: Set<String>, count: Int, weights: [Double]? = nil,
                   contextTracks: [TrackRef] = [], strictOffContext: Bool = false, repCount: Int = 0,
                   /// Leave out what this session left or took off, rest the artists it left, and count this as a batch (G5).
                   useSession: Bool = false,
                   /// The artist of the song before the first one, so no artist plays twice in a row across two batches (G7).
                   previousArtist: String? = nil,
                   /// What the room likes, from `Suggestions.groupTaste`: it takes half of how much an artist counts (G9).
                   group: [String: Double] = [:],
                   /// The one seed when it is a song heard lately in place of the chosen one: the reasons name it, the chips stay.
                   standIn: TrackRef? = nil) async throws -> [TrackRef] {
        let taste = try await loadTaste()
        let block = try await blocklist()
        let seedWeights = weights ?? seeds.map { _ in 1.0 }
        // Songs heard this week are left out (including other versions of them), but for a few loved ones not heard for days
        let listens = try await store.listens()
        let recentCut = now() - Self.recentMs
        let weekListens = listens.filter { $0.at >= recentCut }
        let thisWeek = Set(weekListens.map(\.track.videoId))
        // Songs heard this week that are loved come back, unless the person asked for what is new
        let familiar = discovery == Self.discoveryNew ? Set<String>() : Suggestions.familiar(thisWeek, heardLately: try await store.heardSince(now() - Self.familiarRestMs), taste: taste)
        let familiarKeys = Set(weekListens.filter { familiar.contains($0.track.videoId) }.map { Suggestions.songKey($0.track) })
        let weekKeys = Set(weekListens.filter { !familiar.contains($0.track.videoId) }.map { Suggestions.songKey($0.track) }).subtracting(familiarKeys)
        var radios: [RadioResult] = []
        var lists: [[TrackRef]] = []
        var listWeights: [Double] = []
        var firstError: Error?
        for (at, seed) in seeds.enumerated() {
            do {
                let res = try await radioResultOf(seed)
                radios.append(res)
                lists.append(res.tracks)
                listWeights.append(at < seedWeights.count ? seedWeights[at] : 1.0)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if firstError == nil { firstError = error }
                log("no radio for \(seed): \(error.localizedDescription)")
            }
        }
        if lists.isEmpty, let error = firstError {
            let offline = try await offlineFallback(seeds: seeds, exclude: exclude, count: count, taste: taste, block: block, listens: listens)
            if !offline.isEmpty { return offline }
            if seeds.count == 1 { throw error }
            return []
        }
        // Build in-memory artist-region table and context profile (A2/A4)
        let likedTracks = try await store.liked().map(\.track)
        var allKnown: [TrackRef] = listens.map(\.track) + likedTracks + contextTracks
        for l in lists { allKnown.append(contentsOf: l) }
        let artistRegions = MusicRegion.buildArtistRegions(allKnown)
        var trackRegions: [String: String] = [:]
        let firstRadio = radios.first
        let firstRegionChip = firstRadio?.chips.first { MusicRegion.fromChip($0.label) != nil }
        let singleSeedRegion = firstRegionChip.flatMap { MusicRegion.fromChip($0.label) }
        if let reg = singleSeedRegion, let firstSeed = seeds.first {
            trackRegions[firstSeed] = reg
        }
        let effectiveContext: [TrackRef]
        if !contextTracks.isEmpty {
            effectiveContext = contextTracks
        } else if let firstSeed = seeds.first, let seedTrack = firstRadio?.tracks.first(where: { $0.videoId == firstSeed }) {
            effectiveContext = [seedTrack]
        } else {
            effectiveContext = []
        }
        let profile = MusicRegion.profile(
            effectiveContext,
            artistRegions: artistRegions,
            trackRegions: trackRegions,
            singleSeedRegion: effectiveContext.count <= 1 ? singleSeedRegion : nil
        )
        let contextArtists = Set(effectiveContext.map { Taste.artistKey($0.artist) }.filter { !$0.isEmpty })
        // What the person chose and what the context is about is never rested: only what autoplay added on its own
        let out = useSession ? session.songsOut(now: now()) : (ids: Set<String>(), keys: Set<String>())
        let resting = useSession ? session.resting(except: contextArtists) : Set<String>()
        if profile.totalCount > 0 || profile.hasProfile {
            EventLog.k("suggest", "autoplay context: \(profile.totalCount) songs, \(profile.dominant) \(profile.dominantPct)% of \(profile.labelledCount) labelled, \(profile.pure ? "pure" : "mixed"), \(seeds.count) seeds (\(repCount) standing for it)")
        }

        // A6: pure context with matching region chip -> fetch chip-filtered radio (weight 0.9)
        var chipLabel: String?
        var chipIds = Set<String>()
        if profile.pure, let firstRadio,
           let matchingChip = firstRadio.chips.first(where: { MusicRegion.fromChip($0.label) == profile.dominant }) {
            do {
                let chipTracks = try await music.watchNextChip(matchingChip.playlistId, params: matchingChip.params).tracks.map(\.ref)
                if !chipTracks.isEmpty {
                    chipLabel = matchingChip.label
                    for t in chipTracks {
                        chipIds.insert(t.videoId)
                        trackRegions[t.videoId] = profile.dominant
                    }
                    lists.append(chipTracks)
                    listWeights.append(0.9)
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                EventLog.w("suggest", "no \(matchingChip.label) radio: \(error.localizedDescription)")
            }
        }

        // A6: related fallback in pure context keeps only fitting songs
        if profile.pure {
            for i in radios.indices where radios[i].fromRelated {
                lists[i] = lists[i].filter { profile.fit(MusicRegion.classify($0, artistRegions: artistRegions, trackRegions: trackRegions)) >= 0.5 }
            }
        }

        var versions = 0
        var activeExclude = exclude.union(seeds).union(thisWeek.subtracting(familiar)).union(out.ids)
        var activeExcludeKeys = weekKeys.union(out.keys)
        var activeAllow: (TrackRef) -> Bool = { Suggestions.welcome($0, taste: taste, block: block) && (resting.isEmpty || !resting.contains(Taste.artistKey($0.artist))) }
        var pool = Suggestions.mix(lists, exclude: activeExclude, limit: count * Self.poolFactor,
                                   version: { versions += 1 }, excludeKeys: activeExcludeKeys, allow: activeAllow)

        // A6: if fitting candidates < 2 * count, fetch page 2 of the first seed's radio
        var page2Ids = Set<String>()
        let fitCountBeforePage2 = profile.hasProfile
            ? pool.filter { profile.fit(MusicRegion.classify($0, artistRegions: artistRegions, trackRegions: trackRegions)) >= 0.5 }.count
            : pool.count
        if fitCountBeforePage2 < count * 2, let contToken = firstRadio?.continuation {
            do {
                let page2 = try await music.watchNextMore(contToken).tracks.map(\.ref)
                if !page2.isEmpty {
                    for t in page2 { page2Ids.insert(t.videoId) }
                    lists.append(page2)
                    listWeights.append(0.85)
                    versions = 0
                    pool = Suggestions.mix(lists, exclude: activeExclude, limit: count * Self.poolFactor,
                                           version: { versions += 1 }, excludeKeys: activeExcludeKeys, allow: activeAllow)
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                log("no second page for radio: \(error.localizedDescription)")
            }
        }

        if pool.isEmpty && lists.contains(where: { !$0.isEmpty }) {
            // Radios that give nothing new this week would leave the music at a stop: what was not heard in the last hour
            // will do, by any artist but those the person blocked
            log("nothing new in the radios of \(seeds.count) seeds, taking what was not heard in the last hour")
            let tiredCut = now() - Self.tiredMs
            let tiredListens = listens.filter { $0.at >= tiredCut }
            let tired = Set(tiredListens.map(\.track.videoId))
            activeExclude = exclude.union(seeds).union(tired).union(out.ids)
            activeExcludeKeys = Set(tiredListens.map { Suggestions.songKey($0.track) }).union(out.keys)
            activeAllow = { Suggestions.isSong($0) && block.allows($0) }
            versions = 0
            pool = Suggestions.mix(lists, exclude: activeExclude, limit: count * Self.poolFactor,
                                   version: { versions += 1 }, excludeKeys: activeExcludeKeys, allow: activeAllow)
        }
        // Combine votes and earliest radio positions, then rank with context profile (A1/A5)
        let (votes, radioCounts) = Suggestions.vote(lists, weights: listWeights, exclude: activeExclude, excludeKeys: activeExcludeKeys, allow: activeAllow)
        let bestPos = Suggestions.bestPositions(lists, exclude: activeExclude, excludeKeys: activeExcludeKeys, allow: activeAllow)
        // What the person asked for in Settings: songs they know, or new ones (G12)
        let aim = strangerAim
        let finalTrackRegions = trackRegions
        let regionFn: (TrackRef) -> String = { MusicRegion.classify($0, artistRegions: artistRegions, trackRegions: finalTrackRegions) }
        let activeProfile: MusicRegion.ContextProfile? = profile.hasProfile ? profile : nil
        let unknownFit = (profile.pure && !chipIds.isEmpty) ? 0.35 : 0.5
        if profile.pure {
            let fittingPool = pool.filter { !taste.rejects($0.videoId) && profile.fit(regionFn($0), unknownFit: unknownFit) >= 0.5 }.count
            if fittingPool < count {
                EventLog.w("suggest", "context is pure \(profile.dominant) but only \(fittingPool) songs fit, taking others")
            }
        }
        let ranked = Suggestions.rank(
            pool,
            taste: taste,
            familiar: familiar,
            votes: votes,
            strangerEvery: aim,
            bestPos: bestPos,
            context: activeProfile,
            regionOf: regionFn,
            strictOffContext: strictOffContext,
            contextArtists: contextArtists,
            unknownFit: unknownFit,
            familiarShare: discovery == Self.discoveryFamiliar ? 2 : 1,
            affinityScale: affinityScale,
            group: group
        )
        // The songs of one artist or one album's artist are meant to come together: only a mix is spread
        let oneArtist = contextArtists.count == 1 && profile.totalCount >= 2
        let (spread, apart) = oneArtist ? (ranked, 0) : Suggestions.keepApart(ranked, previousArtist: previousArtist, within: count)
        let picked = Array(spread.prefix(count))
        // Why each song is there, for the line under it in Up Next; the codes are told, never logged (G10)
        let anchorTitle = standIn?.title ?? (contextTracks.count > 1 ? "" : (effectiveContext.first?.title ?? ""))
        let strongest = taste.strongestArtist
        var why: [String: String] = [:]
        for t in picked {
            if chipIds.contains(t.videoId), let chipLabel { why[t.videoId] = "chip|\(chipLabel)" }
            else if familiar.contains(t.videoId) { why[t.videoId] = "familiar" }
            else if (group[Taste.artistKey(t.artist)] ?? 0) > 0 { why[t.videoId] = "group" }
            else if !taste.knows(t.artist) { why[t.videoId] = "new" }
            else if strongest > 0 && taste.artistScore(t.artist) / strongest >= Self.fondReasonMin { why[t.videoId] = "fond|\(Taste.artistLabel(t.artist))" }
            else { why[t.videoId] = "anchor|\(anchorTitle)" }
        }
        noteReasons(why)
        lastProfile = profile
        lastArtistRegions = artistRegions
        lastTrackRegions = finalTrackRegions
        if standIn == nil, let firstRadio, !firstRadio.chips.isEmpty {
            lastChips = firstRadio.chips
        }
        if useSession {
            let likedSeeds = session.likedSeeds(now: now()).filter { seeds.contains($0) }.count
            if !out.ids.isEmpty || !resting.isEmpty || likedSeeds > 0 {
                EventLog.k("suggest", "autoplay session memory: \(out.ids.count) songs and \(resting.count) artists left out, \(likedSeeds) liked songs as seeds")
            }
            session.batchDone()
        }
        let rejected = pool.filter { taste.rejects($0.videoId) }.count
        let multiRadio = picked.filter { (radioCounts[Suggestions.songKey($0)] ?? 0) > 1 }.count
        let offCount = profile.hasProfile ? picked.filter { profile.fit(regionFn($0), unknownFit: unknownFit) < 0.5 }.count : 0
        let liftedCount = picked.filter { (bestPos[Suggestions.songKey($0)] ?? 0) >= Suggestions.affinityReachStart && taste.knows($0.artist) }.count
        let chipSuffix = chipLabel.map { ", \(picked.filter { chipIds.contains($0.videoId) }.count) from the \($0) radio" } ?? ""
        let page2Suffix = !page2Ids.isEmpty ? ", \(picked.filter { page2Ids.contains($0.videoId) }.count) from the radio's second page" : ""
        log("picked \(picked.count) of \(pool.count) from \(lists.count) radios: \(picked.filter { familiar.contains($0.videoId) }.count) loved and heard this week, \(picked.filter { !taste.knows($0.artist) }.count) by new artists, \(versions) other versions left out, \(rejected) left more than heard, \(multiRadio) in more than one radio, aim \(aim), \(offCount) off the context, \(liftedCount) lifted by fondness from far down\(chipSuffix)\(page2Suffix)")
        if apart > 0 { EventLog.k("suggest", "\(apart) songs moved apart so no artist plays twice in a row") }
        return picked
    }

    /// Offline fallback when all radio requests failed: pick up to [count] downloaded songs matching cached radios or known artists.
    private func offlineFallback(
        seeds: [String],
        exclude: Set<String>,
        count: Int,
        taste: Taste,
        block: Blocklist,
        listens: [LibraryStore.Entry]
    ) async throws -> [TrackRef] {
        let done = try await store.downloads().filter { $0.state == LibraryStore.done }.map(\.track)
        if done.isEmpty {
            EventLog.w("suggest", "autoplay is offline and nothing is downloaded to carry on with")
            return []
        }
        let doneById = Dictionary(uniqueKeysWithValues: done.map { ($0.videoId, $0) })
        let tired = try await store.heardSince(now() - Self.tiredMs)
        let blockedIds = exclude.union(seeds).union(tired)
        let anchorTrack = seeds.first.flatMap { id in doneById[id] ?? listens.first { $0.track.videoId == id }?.track }
        let anchorArtist = anchorTrack.map { Taste.artistKey($0.artist) }
        var candidates: [TrackRef] = []
        var seen = Set<String>()
        func offer(_ track: TrackRef) {
            if blockedIds.contains(track.videoId) || !seen.insert(track.videoId).inserted { return }
            if !Suggestions.welcome(track, taste: taste, block: block) { return }
            candidates.append(track)
        }
        var seenSeeds = Set<String>()
        for seed in seeds + taste.seeds(Self.seedCount, block: block) where seenSeeds.insert(seed).inserted {
            if let cached = try await store.cachedSuggestions(seed)?.tracks {
                for t in cached { if let dl = doneById[t.videoId] { offer(dl) } }
            }
        }
        if let anchorArtist {
            for t in done where Taste.artistKey(t.artist) == anchorArtist { offer(t) }
        }
        for t in done where taste.knows(t.artist) { offer(t) }
        if candidates.count < count {
            for t in done { offer(t) }
        }
        if candidates.isEmpty {
            EventLog.w("suggest", "autoplay is offline and nothing is downloaded to carry on with")
            return []
        }
        let picked = Array(Suggestions.rank(candidates, taste: taste, strangerEvery: strangerAim, affinityScale: affinityScale).prefix(count))
        EventLog.k("suggest", "autoplay is offline: \(picked.count) downloaded songs like the chosen song")
        return picked
    }

    /// The songs this person offers a room's autoplay to start from; never a song of a file, of an artist they asked for less
    /// of, or a song they asked not to count.
    func offer() async throws -> [TrackRef] {
        let taste = try await loadTaste()
        return taste.offer(Self.offerCount, block: try await blocklist())
    }

    /// What the listening says about the person: how much each artist and each song is loved, and how each source fared.
    func profile() async throws -> (artists: [ArtistScore], songs: [String: Double], marks: [LibraryStore.TasteMark], stats: [LibraryStore.SourceStats], newArtistAim: Int) {
        let taste = try await loadTaste()
        return (taste.artistScores(), taste.songScores(), try await store.tasteMarks(), try await sourceStats(), cachedAim.every)
    }

    /// The radio YouTube Music makes of the song (with chips & continuation), or the related list when that cannot be had.
    private func radioResultOf(_ videoId: String) async throws -> RadioResult {
        var watch: WatchNext?
        do {
            watch = try await music.watchNext(videoId)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            log("no radio for \(videoId), using the related list: \(error.localizedDescription)")
        }
        if let watch, !watch.tracks.isEmpty {
            let regionChip = watch.chips.first { MusicRegion.fromChip($0.label) != nil }?.label ?? "none"
            log("radio of a seed has \(watch.chips.count) chips, region chip \(regionChip)")
            return RadioResult(tracks: watch.tracks.map(\.ref), chips: watch.chips, continuation: watch.continuation, fromRelated: false)
        }
        let related = try await resolver.related(videoId, limit: 25).map(\.ref)
        return RadioResult(tracks: related, chips: [], continuation: nil, fromRelated: true)
    }

    /// The radio YouTube Music makes of the song, or what YouTube lists beside it when that cannot be had.
    private func radioOf(_ videoId: String) async throws -> [TrackRef] {
        try await radioResultOf(videoId).tracks
    }

    /// Songs not worth offering: the seeds themselves, those liked and those heard this week.
    private func known(_ seeds: [String]) async throws -> Set<String> {
        try await Set(seeds).union(store.likedIds()).union(store.heardSince(now() - Self.recentMs))
    }

    /// Song keys of liked songs and songs heard this week, so other versions of them are left out too.
    private func knownKeys() async throws -> Set<String> {
        let recentCut = now() - Self.recentMs
        var keys = Set(try await store.liked().map { Suggestions.songKey($0.track) })
        for entry in try await store.listens() where entry.at >= recentCut {
            keys.insert(Suggestions.songKey(entry.track))
        }
        return keys
    }
}

/// Works through the list of songs to download, one at a time. Which songs to take is decided by the list's state:
/// the ones asked for ([LibraryStore.queued]) any time, the ones that wait to be fetched by themselves
/// ([LibraryStore.waiting]: liked songs, songs of kept playlists) only when whoever calls knows those are there.
actor Downloader {
    /// [retryLater]: a song failed but has tries left, so the job should be run again after a while.
    struct Result: Equatable {
        let done: Int
        let retryLater: Bool
    }

    /// How the run in hand stands: [active] is the song being fetched, nil when none is. [total] is what the run has taken
    /// so far and what is still to take, so it grows when songs are added meanwhile. A run that is over keeps its numbers
    /// (nil [active], [total] above zero) until the next run starts; [idle] is no run at all.
    struct Batch: Equatable, Sendable {
        let active: String?
        let done: Int
        let total: Int
        let failed: Int
        /// The run ended because the phone has no room.
        var full = false
        static let idle = Batch(active: nil, done: 0, total: 0, failed: 0)
    }

    private let store: LibraryStore
    /// Brings the whole song onto the phone and gives back its size in bytes; throws when it cannot.
    private let fetch: @Sendable (String) async throws -> Int64
    private let log: @Sendable (String) -> Void
    /// The phone has a working internet connection (not only a network): asked after a song failed, to tell why.
    private let online: @Sendable () -> Bool
    /// Waits this many milliseconds; a test makes it instant.
    private let pause: @Sendable (Int64) async throws -> Void
    /// Throws away what was written for a song that was taken off the list while it was on its way.
    private let discard: @Sendable (String) async -> Void
    /// Told whenever [progress] changes.
    private let onProgress: @Sendable (Batch) -> Void
    private(set) var progress = Batch.idle {
        didSet { if progress != oldValue { onProgress(progress) } }
    }

    /// A hiccup is tried again after these pauses (milliseconds) before it counts as a failed try.
    static let quickRetryMs: [Int64] = [2_000, 6_000]

    init(store: LibraryStore, fetch: @escaping @Sendable (String) async throws -> Int64, log: @escaping @Sendable (String) -> Void = { _ in },
         online: @escaping @Sendable () -> Bool = { true },
         pause: @escaping @Sendable (Int64) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0) * 1_000_000) },
         discard: @escaping @Sendable (String) async -> Void = { _ in },
         onProgress: @escaping @Sendable (Batch) -> Void = { _ in }) {
        self.store = store
        self.fetch = fetch
        self.log = log
        self.online = online
        self.pause = pause
        self.discard = discard
        self.onProgress = onProgress
    }

    /// Why a song did not come: what to do about it differs.
    private enum Why {
        /// YouTube will not give it out, and will not on any try.
        case unavailable
        /// There is no room on the phone for it: no other song will fit either, and trying again is no use until room is made.
        case noSpace
        /// There is no internet: it is not the song's fault, so no try is used up, and the other songs would fail as well.
        case offline
        /// YouTube turns this network away for now: the same goes for it.
        case blocked
        /// A hiccup of the network or of YouTube's: worth another go in a moment.
        case transient
    }

    private func why(_ error: Error) -> Why {
        let reason = (error as? LoadFailure)?.reason
        if reason == .unplayable { return .unavailable }
        if Self.noSpace(error) { return .noSpace }
        if reason == .offline || !online() { return .offline }
        if reason == .blocked { return .blocked }
        return .transient
    }

    /// The phone has no room: what the file system says (the Cocoa error for a write with no room, `ENOSPC`, or the words of
    /// either), however deep the error was wrapped.
    static func noSpace(_ error: Error) -> Bool {
        var current: NSError? = error as NSError
        for _ in 0..<8 {
            guard let e = current else { return false }
            if e.domain == NSCocoaErrorDomain && e.code == 640 { return true } // NSFileWriteOutOfSpaceError
            if e.domain == NSPOSIXErrorDomain && e.code == 28 { return true } // ENOSPC
            if e.localizedDescription.range(of: "No space left on device", options: .caseInsensitive) != nil { return true }
            if e.localizedDescription.range(of: "database or disk is full", options: .caseInsensitive) != nil { return true } // SQLite
            current = e.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }

    /// Brings the song, going on at once with a pause between two or three times when the failure was a hiccup (what was
    /// written is kept, so each try goes on from there), before it counts as a failed try of the song.
    private func fetchPatiently(_ videoId: String) async throws -> Int64 {
        var tried = 0
        while true {
            do {
                return try await fetch(videoId)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if tried >= Self.quickRetryMs.count || why(error) != .transient { throw error }
                let wait = Self.quickRetryMs[tried]
                tried += 1
                log("could not download \(videoId) (\(error.localizedDescription)), trying again in \(wait)ms")
                try await pause(wait)
            }
        }
    }

    /// Fetches the songs on the list in one state; with [keptOnly], only the ones of kept playlists (see `LibraryStore.nextDownload`).
    func drain(waiting: Bool, keptOnly: Bool = false) async throws -> Result {
        let state = waiting ? LibraryStore.waiting : LibraryStore.queued
        // A song that failed now is not taken again in this run; its next try is for the next run
        var failedNow: Set<String> = []
        var done = 0
        var retryLater = false
        // Songs that were put to failed at once without being tried (no room on the phone): they count as failed in the run
        var setAside = 0
        var full = false
        progress = .idle
        log("run starts: \(try await store.pendingDownloads(state, skip: failedNow, keptOnly: keptOnly)) songs \(waiting ? "waiting" : "asked for")\(keptOnly ? ", kept playlists only" : "")")
        do {
            songs: while let videoId = try await store.nextDownload(state, skip: failedNow, keptOnly: keptOnly) {
                progress = Batch(active: videoId, done: done,
                                 total: done + failedNow.count + setAside + (try await store.pendingDownloads(state, skip: failedNow, keptOnly: keptOnly)),
                                 failed: failedNow.count + setAside)
                do {
                    let bytes = try await fetchPatiently(videoId)
                    try await store.finishDownload(videoId, bytes: bytes)
                    log("downloaded \(videoId): \(bytes / 1024) KB")
                    // Taken off the list while it was on its way (its playlist was deleted, switched off...): nothing wants
                    // the file, and nothing would ever remove it
                    if try await store.isListed(videoId) { done += 1 } else { await discard(videoId) }
                } catch is CancellationError {
                    throw CancellationError() // stopped: the song stays on the list as it was
                } catch {
                    if try await !store.isListed(videoId) {
                        await discard(videoId)
                        continue songs
                    }
                    log("could not download \(videoId): \(error.localizedDescription)")
                    let why = why(error)
                    switch why {
                    case .unavailable:
                        // A video YouTube will not give out is the same on every try: it says so now instead of after three
                        log("\(videoId) is not available from YouTube: marked, not tried again")
                        failedNow.insert(videoId)
                        try await store.markUnavailable(videoId)
                    case .offline, .blocked:
                        // The run stops where it is: every other song would meet the same, and a try used up on each would
                        // leave them all failed for want of a network that comes back. They stay on the list, and the job is
                        // asked to run again
                        log("\(why == .offline ? "no internet" : "YouTube turns this network away"): the run stops, and no try of the songs is used up")
                        retryLater = true
                        break songs
                    case .noSpace:
                        // No room: this song and the ones waiting are put to failed at once, so that the person sees it and,
                        // once there is room, tries them again with one button, instead of the job going on and on
                        log("no room on the phone: the run stops, and the songs on the list are set aside")
                        failedNow.insert(videoId)
                        try await store.failNow(videoId)
                        setAside += try await store.failAllWaiting(state)
                        full = true
                        break songs
                    case .transient:
                        failedNow.insert(videoId)
                        if try await !store.failDownload(videoId) { retryLater = true }
                    }
                }
            }
        } catch {
            progress = .idle // a run that was cut short is not a finished one: nothing to announce
            throw error
        }
        let failed = failedNow.count + setAside
        let taken = done + failed
        progress = taken == 0 ? .idle : Batch(active: nil, done: done, total: taken, failed: failed, full: full)
        return Result(done: done, retryLater: retryLater)
    }
}
