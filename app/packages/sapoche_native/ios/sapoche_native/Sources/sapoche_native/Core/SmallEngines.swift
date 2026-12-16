import Foundation

enum Queues {
    /// The songs of [tracks] worth adding to [queue], whose song at [index] is the one playing: those not already
    /// waiting in it (playing now or still to come) and not repeated within [tracks]. A song that was played already
    /// may be added again, and so may one that autoplay lined up: the room takes that one off.
    static func fresh(_ tracks: [TrackRef], queue: [QueueItem], index: Int) -> [TrackRef] {
        var seen = Set(queue.dropFirst(max(index, 0)).enumerated().filter { $0.offset == 0 || !$0.element.auto }.map(\.element.videoId))
        return tracks.filter { seen.insert($0.videoId).inserted }
    }

    /// The most songs autoplay asks a radio for at once: more would be many requests for a room that has run dry.
    static let maxSeeds = 3

    /// The most songs autoplay asks for radios of in all, its own and the members' offers together.
    static let maxBlend = 5

    /// [base] (see `seeds`) with one song of each member's offer, to look for songs that suit the room and not only the last
    /// song: [offers] are the video ids each member offered, in the order they gave them. Which song of an offer, and which
    /// members when there are not places for all, goes round with [epoch], so the next time the room runs out it is others'.
    /// Songs already among the seeds are not taken twice. At most [max] come back in all.
    static func blend(_ base: [String], offers: [[String]], epoch: Int64, max: Int = Queues.maxBlend) -> [String] {
        var result = base
        let members = offers.filter { !$0.isEmpty }
        if members.isEmpty { return result }
        let start = Int(((epoch % Int64(members.count)) + Int64(members.count)) % Int64(members.count))
        for i in members.indices {
            if result.count >= max { break }
            let offer = members[(start + i) % members.count]
            let pick = offer.indices.map { offer[Int(((epoch + Int64($0)) % Int64(offer.count) + Int64(offer.count)) % Int64(offer.count))] }.first { !result.contains($0) }
            if let pick { result.append(pick) }
        }
        return result
    }

    /// How long autoplay waits before each further try when the one before found no songs; the first try is at once.
    static let autoplayRetryMs: [Int64] = [3_000, 10_000, 30_000]

    /// Looks for songs with [attempt] until it finds some: at once, then after each wait of [delaysMs]. A try that throws
    /// counts as one that found nothing (a brief loss of the network, YouTube slow), and [missed] hears of each, with the
    /// number of the try (from 1) and the error if there was one. The waits end quietly, with no songs, when [stillWanted]
    /// is no longer true before a try: the person asked for something else, or the room moved on. Being cancelled is not
    /// caught.
    @MainActor
    static func retrying<T>(delaysMs: [Int64] = Queues.autoplayRetryMs, time: TimeSource, stillWanted: () -> Bool,
                            missed: (Int, Error?) -> Void = { _, _ in }, attempt: () async throws -> [T]) async throws -> [T] {
        var number = 0
        while stillWanted() {
            number += 1
            var failure: Error?
            var found: [T] = []
            do {
                found = try await attempt()
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                failure = error
            }
            if !found.isEmpty { return found }
            missed(number, failure)
            if number > delaysMs.count { break }
            try await time.sleep(ms: delaysMs[number - 1])
        }
        return []
    }

    /// What personal autoplay carries on from when [queue] has run out: the last song the person chose, and the songs
    /// autoplay put after it, the latest first (see `Suggestions.carryOnSeeds`). [fromAutoplay] tells autoplay's songs
    /// (and a radio's): a song loses `QueueItem.auto` once it plays, so the caller remembers them. Songs of files have no
    /// radio and are left out; when no chosen song is left in the queue, the last song stands in. Nil when no song is
    /// from YouTube.
    static func carryOn(_ queue: [QueueItem], fromAutoplay: (QueueItem) -> Bool = { $0.auto }) -> (anchor: String, played: [String])? {
        let songs = queue.filter { !LocalMusic.isLocal($0.videoId) }
        guard let at = songs.lastIndex(where: { !fromAutoplay($0) }) else { return songs.last.map { ($0.videoId, []) } }
        return (songs[at].videoId, songs[(at + 1)...].map(\.videoId).reversed())
    }

    /// The songs the person chose in [queue] that define the listening context (A4): non-local, not from autoplay,
    /// and not one-off "Play next" insertions ([isQueued]).
    static func contextTracks(
        _ queue: [QueueItem],
        fromAutoplay: (QueueItem) -> Bool = { $0.auto },
        isQueued: (QueueItem) -> Bool = { _ in false }
    ) -> [TrackRef] {
        queue
            .filter { !LocalMusic.isLocal($0.videoId) && !fromAutoplay($0) && !isQueued($0) }
            .map { TrackRef(videoId: $0.videoId, title: $0.title, artist: $0.artist, thumb: $0.thumb, durMs: $0.durMs, explicit: $0.explicit, year: $0.year) }
    }

    /// The songs a room's autoplay looks for more of: [ask], the last song, then the songs of [queue] that members put
    /// there, the latest first, one for each member who has not a song among them yet. Songs autoplay itself put there
    /// are not a member's choice and are left out. A room where one member added everything gives [ask] alone, as it
    /// always did.
    static func seeds(_ queue: [QueueItem], ask: String, max: Int = Queues.maxSeeds) -> [String] {
        var seeds = [ask]
        var adders = Set<String>()
        if let asked = queue.last(where: { $0.videoId == ask && !$0.auto }) { adders.insert(asked.addedBy) }
        for item in queue.reversed() {
            if seeds.count >= max { break }
            if item.auto || seeds.contains(item.videoId) || !adders.insert(item.addedBy).inserted { continue }
            seeds.append(item.videoId)
        }
        return seeds
    }
}

/// Turns the songs YouTube lists beside a few seed songs into one list worth offering. YouTube's related lists hold
/// hour-long mixes and full albums beside songs, and songs the person already knows.
enum Suggestions {
    /// Songs shorter or longer than this are left out: what is left is mostly music.
    static let minMs: Int64 = 60_000
    static let maxMs: Int64 = 600_000

    static func isSong(_ track: TrackRef) -> Bool {
        track.durMs >= minMs && track.durMs <= maxMs
    }

    /// One list from several [lists], taking a song from each in turn so no seed crowds out the others. Songs in
    /// [exclude], other versions of them and of songs taken already (see `songKey`), repeats, non-songs and what [allow]
    /// refuses are dropped; [version] hears of each other version left out. At most [limit] come back.
    static func mix(_ lists: [[TrackRef]], exclude: Set<String>, limit: Int, version: () -> Void = {},
                    excludeKeys: Set<String> = [],
                    allow: (TrackRef) -> Bool = { _ in true }) -> [TrackRef] {
        var seen = exclude
        var keys = keysOf(lists, exclude: exclude).union(excludeKeys)
        var result: [TrackRef] = []
        var queues = lists.map { list in list.filter { isSong($0) && allow($0) }[...] }
        while result.count < limit && queues.contains(where: { !$0.isEmpty }) {
            for at in queues.indices {
                while let track = queues[at].popFirst() {
                    if !seen.insert(track.videoId).inserted { continue }
                    if !keys.insert(songKey(track)).inserted {
                        version()
                        continue
                    }
                    result.append(track)
                    break
                }
                if result.count >= limit { break }
            }
        }
        return result
    }

    /// At most this many songs of one artist in a list of suggestions.
    static let maxPerArtist = 2

    /// Of every ten songs, these come from artists the person does not know yet (the rest from ones they do).
    private static let newArtistSlots: Set<Int> = [2, 5, 8]

    /// What the person should be offered, or nothing from artists they asked not to hear or left again and again.
    static func welcome(_ track: TrackRef, taste: Taste, block: Blocklist) -> Bool {
        isSong(track) && block.allows(track) && !taste.dislikes(track.artist)
    }

    /// The suggestions of the seeds ([lists], best loved seed first) as one list: songs by artists the person knows, with
    /// a few by artists they do not know in between, so the list is mostly what they like and a little of what they
    /// might. Songs in [exclude] and what is not welcome are left out, and no artist comes more than [maxPerArtist]
    /// times. At most [limit] come back.
    static func compose(_ lists: [[TrackRef]], taste: Taste, block: Blocklist, exclude: Set<String>, limit: Int,
                        excludeKeys: Set<String> = [], strangerEvery: Int? = nil) -> [TrackRef] {
        let wanted = lists.map { list in list.filter { welcome($0, taste: taste, block: block) } }
        var known = turns(wanted.map { list in list.filter { taste.knows($0.artist) } })[...]
        // An artist the person wants fewer suggestions of is not a stranger to be tried either
        var fresh = turns(wanted.map { list in list.filter { !taste.knows($0.artist) && !taste.isQuiet($0.artist) } })[...]
        var seen = exclude
        var keys = keysOf(lists, exclude: exclude).union(excludeKeys)
        var perArtist: [String: Int] = [:]
        func take(_ queue: inout ArraySlice<TrackRef>) -> TrackRef? {
            while let track = queue.popFirst() {
                let artist = Taste.artistKey(track.artist)
                if seen.contains(track.videoId) || keys.contains(songKey(track)) || (perArtist[artist] ?? 0) >= Suggestions.maxPerArtist { continue }
                seen.insert(track.videoId)
                keys.insert(songKey(track))
                perArtist[artist, default: 0] += 1
                return track
            }
            return nil
        }
        var result: [TrackRef] = []
        while result.count < limit {
            let wantFresh = if let k = strangerEvery { result.count % k == k - 1 } else { Suggestions.newArtistSlots.contains(result.count % 10) }
            let next: TrackRef?
            if wantFresh {
                next = take(&fresh) ?? take(&known)
            } else {
                next = take(&known) ?? take(&fresh)
            }
            guard let track = next else { break }
            result.append(track)
        }
        return result
    }

    /// Only the songs by artists the person does not know yet, one of each artist: something new to try.
    static func discover(_ lists: [[TrackRef]], taste: Taste, block: Blocklist, exclude: Set<String>, limit: Int,
                         excludeKeys: Set<String> = []) -> [TrackRef] {
        let fresh = lists.map { list in list.filter { welcome($0, taste: taste, block: block) && !taste.knows($0.artist) && !taste.isQuiet($0.artist) } }
        var seen = exclude
        let keys = keysOf(lists, exclude: exclude).union(excludeKeys)
        var artists = Set<String>()
        var result: [TrackRef] = []
        for track in turns(fresh) {
            if result.count >= limit { break }
            if seen.insert(track.videoId).inserted && !keys.contains(songKey(track)) && artists.insert(Taste.artistKey(track.artist)).inserted {
                result.append(track)
            }
        }
        return result
    }

    /// Of every five songs, the last is for an artist the person does not know yet.
    private static let strangerEvery = 5
    private static let aimMinSongs = 20

    struct NewArtistAim: Equatable, Sendable {
        let every: Int
        let newHeardPct: Int
        let knownHeardPct: Int
        let total: Int
        let enough: Bool
    }

    static func newArtistAim(
        heard: [(artist: String, at: Int64, source: String?)],
        skipped: [(artist: String, at: Int64, source: String?)],
        now: Int64
    ) -> NewArtistAim {
        let since = now - 30 * 24 * 60 * 60 * 1000
        var firstSeen: [String: Int64] = [:]
        for item in heard {
            let key = Taste.artistKey(item.artist)
            if let prev = firstSeen[key] {
                if item.at < prev { firstSeen[key] = item.at }
            } else {
                firstSeen[key] = item.at
            }
        }
        var newHeard = 0, newSkipped = 0, knownHeard = 0, knownSkipped = 0
        for item in heard where item.at >= since && (item.source == ListenSource.auto || item.source == ListenSource.shelf) {
            let first = firstSeen[Taste.artistKey(item.artist)]
            if first == item.at { newHeard += 1 } else { knownHeard += 1 }
        }
        for item in skipped where item.at >= since && (item.source == ListenSource.auto || item.source == ListenSource.shelf) {
            let first = firstSeen[Taste.artistKey(item.artist)]
            if first == nil || first! >= item.at { newSkipped += 1 } else { knownSkipped += 1 }
        }
        let total = newHeard + newSkipped + knownHeard + knownSkipped
        let newDen = newHeard + newSkipped
        let knownDen = knownHeard + knownSkipped
        let newPct = newDen == 0 ? 0 : Int(Double(newHeard) * 100.0 / Double(newDen))
        let knownPct = knownDen == 0 ? 0 : Int(Double(knownHeard) * 100.0 / Double(knownDen))
        if total < aimMinSongs {
            return NewArtistAim(every: strangerEvery, newHeardPct: newPct, knownHeardPct: knownPct, total: total, enough: false)
        }
        let pNew = Double(newHeard + 2) / Double(newDen + 4)
        let pKnown = Double(knownHeard + 2) / Double(knownDen + 4)
        let share = min(max(0.20 * (pNew / pKnown), 1.0 / 8.0), 1.0 / 3.0)
        let every = min(max(Int((1.0 / share).rounded()), 3), 8)
        return NewArtistAim(every: every, newHeardPct: newPct, knownHeardPct: knownPct, total: total, enough: true)
    }

    /// Position counts for less the further down the radio's list a song stands: half as much at the eighth place.
    private static let positionSpan = 8.0

    /// How much knowing the artist adds to a song's score, as a share of the artist loved most.
    private static let affinityWeight = 0.35

    /// How much fitting the listening context's music region adds to a song's score (A5).
    static let contextWeight = 0.45

    /// Bonus for songs by an artist present in the current listening context (seed / playlist).
    static let contextArtistWeight = 0.20

    /// Radio positions before this get full artist affinity; from `affinityReachEnd` onward, none (A1).
    static let affinityReachStart = 16
    static let affinityReachEnd = 28

    /// Weight of artist affinity by radio position: 1 before `affinityReachStart`, tapering linearly to 0 at `affinityReachEnd`.
    static func affinityReach(_ pos: Int) -> Double {
        if pos < affinityReachStart { return 1.0 }
        if pos >= affinityReachEnd { return 0.0 }
        return Double(affinityReachEnd - pos) / Double(affinityReachEnd - affinityReachStart)
    }

    /// Of every five songs autoplay gives, at most one is a song the person heard this week (`familiar`), and never the first.
    private static let familiarEvery = 5

    /// How much a song heard this week must be loved (a like, or a few listens) to be given again by autoplay.
    static let familiarMin = 2.0

    /// The songs of [heardThisWeek] autoplay may give again: loved at least `familiarMin` and not heard in [heardLately],
    /// so a radio holds a few songs the person knows and loves, as YouTube Music's and Spotify's do.
    static func familiar(_ heardThisWeek: Set<String>, heardLately: Set<String>, taste: Taste) -> Set<String> {
        heardThisWeek.filter { !heardLately.contains($0) && taste.songScore($0) >= familiarMin }
    }

    /// Songs autoplay gave that were left before they counted, in a row, after which it goes back to the song the person chose.
    static let goBackAfterSkips = 2

    /// How many of [played] (autoplay's songs, the latest first) were left before they counted, in a row from the latest.
    static func skipStreak(_ played: [String], heard: Set<String>) -> Int {
        played.prefix { !heard.contains($0) }.count
    }

    /// The songs personal autoplay carries on from: [anchor], the song the person chose, and the latest of [played]
    /// (autoplay's songs after it, the latest first) that was [heard], so the music does not drift away a little more with
    /// each round. After `goBackAfterSkips` songs left in a row, [anchor] alone: that way was not to the person's taste.
    static func carryOnSeeds(_ anchor: String, played: [String], heard: Set<String>) -> [String] {
        if skipStreak(played, heard: heard) >= goBackAfterSkips { return [anchor] }
        guard let last = played.first(where: { heard.contains($0) }), last != anchor else { return [anchor] }
        return [anchor, last]
    }

    /// The seeds of a room's autoplay ([seeds], the last song first, see `Queues.seeds` and `Queues.blend`) without the
    /// last song when it is one of autoplay's and the room left `goBackAfterSkips` of autoplay's songs in a row ([played],
    /// the latest first, were not [heard] on this device): the other seeds lead back to what the members chose and
    /// offered. The seeds as they are when none would be left.
    static func roomSeeds(_ seeds: [String], played: [String], heard: Set<String>) -> [String] {
        if seeds.count > 1, seeds.first == played.first, skipStreak(played, heard: heard) >= goBackAfterSkips { return Array(seeds.dropFirst()) }
        return seeds
    }

    /// Votes for each song (by `songKey`) across several radio [lists] weighted by [weights]: each radio adds
    /// `w / (1 + pos / positionSpan)` for the song's first appearance in that radio. For a single radio with weight 1.0,
    /// the vote of each song equals `1 / (1 + index / positionSpan)`.
    static func vote(_ lists: [[TrackRef]], weights: [Double], exclude: Set<String> = [], excludeKeys: Set<String> = [],
                     allow: (TrackRef) -> Bool = { _ in true }) -> (votes: [String: Double], counts: [String: Int]) {
        let blockedKeys = keysOf(lists, exclude: exclude).union(excludeKeys)
        var votes: [String: Double] = [:]
        var counts: [String: Int] = [:]
        for (r, list) in lists.enumerated() {
            let w = r < weights.count ? weights[r] : 1.0
            var seenInRadio = Set<String>()
            var pos = 0
            for track in list {
                if !isSong(track) || !allow(track) || exclude.contains(track.videoId) { continue }
                let key = songKey(track)
                if blockedKeys.contains(key) || !seenInRadio.insert(key).inserted { continue }
                votes[key, default: 0] += w / (1 + Double(pos) / positionSpan)
                counts[key, default: 0] += 1
                pos += 1
            }
        }
        return (votes, counts)
    }

    /// The earliest position of each song (by `songKey`) across [lists], for position-capped affinity (A1).
    static func bestPositions(_ lists: [[TrackRef]], exclude: Set<String> = [], excludeKeys: Set<String> = [],
                              allow: (TrackRef) -> Bool = { _ in true }) -> [String: Int] {
        let blockedKeys = keysOf(lists, exclude: exclude).union(excludeKeys)
        var best: [String: Int] = [:]
        for list in lists {
            var seenInRadio = Set<String>()
            var pos = 0
            for track in list {
                if !isSong(track) || !allow(track) || exclude.contains(track.videoId) { continue }
                let key = songKey(track)
                if blockedKeys.contains(key) || !seenInRadio.insert(key).inserted { continue }
                if let prev = best[key] {
                    if pos < prev { best[key] = pos }
                } else {
                    best[key] = pos
                }
                pos += 1
            }
        }
        return best
    }

    /// [list], a radio's songs in the order YouTube gives them, put in the order that suits this person: the nearer the
    /// top the better (or the combined [votes] across several radios), plus a little for songs by artists they love.
    /// A song below `Taste.dropBelow` is dropped, every fifth place is kept for an artist they do not know yet if the
    /// list has one, no artist comes more than [maxPerArtist] times, and no more than one of five songs is one of
    /// [familiar]. The order is the same whenever the same list and the same taste are given.
    /// How much of a room's taste counts beside this device's own when it ranks songs for the room (G9).
    static let groupShare = 0.5

    /// How much of the room likes each artist, from the artists of the songs each member shared (`members`, one list per
    /// member): the share of members who offered it, scaled so the most shared artist is 1. Every member weighs the same,
    /// however many songs they shared. Empty when nobody shared anything.
    static func groupTaste(_ members: [[String]]) -> [String: Double] {
        var counts: [String: Int] = [:]
        for artists in members {
            for key in Set(artists.map { Taste.artistKey($0) }.filter { !$0.isEmpty }) { counts[key, default: 0] += 1 }
        }
        guard let most = counts.values.max() else { return [:] }
        return counts.mapValues { Double($0) / Double(most) }
    }

    static func rank(_ list: [TrackRef], taste: Taste, familiar: Set<String> = [], votes: [String: Double] = [:],
                     strangerEvery: Int = Suggestions.strangerEvery, bestPos: [String: Int] = [:],
                     context: MusicRegion.ContextProfile? = nil, regionOf: ((TrackRef) -> String)? = nil,
                     strictOffContext: Bool = false, contextArtists: Set<String> = [],
                     unknownFit: Double = 0.5,
                     /// How many songs of `familiar` may come in each `familiarEvery`: more when the person asked for what they know (G12).
                     familiarShare: Int = 1,
                     /// How much the fondness for an artist counts: half when the person asked for what is new (G12).
                     affinityScale: Double = 1.0,
                     /// What the room likes (`groupTaste`): half of how much an artist counts, the other half being this device's own taste (G9).
                     group: [String: Double] = [:]) -> [TrackRef] {
        let strongest = taste.strongestArtist
        let hasContext = context != nil && context!.hasProfile && regionOf != nil
        let isPure = hasContext && context!.pure
        func own(_ track: TrackRef) -> Double { strongest <= 0 ? 0 : min(max(taste.artistScore(track.artist) / strongest, 0), 1) }
        func affinity(_ track: TrackRef) -> Double {
            group.isEmpty ? own(track) : (1 - groupShare) * own(track) + groupShare * (group[Taste.artistKey(track.artist)] ?? 0)
        }
        func base(_ index: Int, _ track: TrackRef) -> Double { votes[songKey(track)] ?? (1 / (1 + Double(index) / positionSpan)) }
        func posOf(_ index: Int, _ track: TrackRef) -> Int { bestPos[songKey(track)] ?? index }
        func fitOf(_ track: TrackRef) -> Double { hasContext ? context!.fit(regionOf!(track), unknownFit: unknownFit) : 1.0 }
        func contextArtistBonus(_ track: TrackRef) -> Double {
            (!contextArtists.isEmpty && contextArtists.contains(Taste.artistKey(track.artist))) ? contextArtistWeight : 0.0
        }
        var ordered = Array(list.enumerated()).filter { !taste.rejects($0.element.videoId) }.map { entry -> (index: Int, track: TrackRef, score: Double, reach: Double, fit: Double) in
            let reach = affinityReach(posOf(entry.offset, entry.element))
            let fit = fitOf(entry.element)
            let aff = affinity(entry.element)
            let artistBoost = contextArtistBonus(entry.element)
            let score = hasContext
                ? base(entry.offset, entry.element) + contextWeight * fit + affinityWeight * affinityScale * aff * fit * reach + artistBoost
                : base(entry.offset, entry.element) + affinityWeight * affinityScale * aff * reach + artistBoost
            return (index: entry.offset, track: entry.element, score: score, reach: reach, fit: fit)
        }
        ordered.sort { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }
        var taken = Set<String>()
        var perArtist: [String: Int] = [:]
        var result: [TrackRef] = []
        var familiarTaken = 0
        var strangersTaken = 0
        var offTaken = 0
        // Past the share of familiar songs only when nothing else is left: a few songs are better than none
        func fits(_ track: TrackRef, capped: Bool = true) -> Bool {
            !taken.contains(track.videoId) && (perArtist[Taste.artistKey(track.artist)] ?? 0) < maxPerArtist &&
                (!capped || !familiar.contains(track.videoId) || familiarTaken < familiarShare * ((result.count + familiarEvery - 1) / familiarEvery))
        }
        func fitsContext(_ c: (index: Int, track: TrackRef, score: Double, reach: Double, fit: Double)) -> Bool {
            if !fits(c.track) { return false }
            if !isPure || c.fit >= 0.5 { return true }
            if strictOffContext || result.count < 3 { return false }
            return offTaken < (result.count + 1) / 10
        }
        while true {
            let wantStranger = result.count % strangerEvery == strangerEvery - 1
            let overStranger = strongest > 0 && strangersTaken * strangerEvery > result.count + 1
            let preferred = (overStranger ? ordered.first { fitsContext($0) && taste.knows($0.track.artist) && $0.reach >= 1.0 && (!isPure || $0.fit >= 0.5) } : nil)
                ?? (wantStranger ? ordered.first { fitsContext($0) && !taste.knows($0.track.artist) && !taste.isQuiet($0.track.artist) && (!isPure || $0.fit >= 0.5) } : nil)
            let next = preferred
                ?? ordered.first { fitsContext($0) }
                ?? (isPure ? ordered.first { fits($0.track, capped: false) && $0.fit >= 0.5 } : nil)
                ?? ordered.first { fits($0.track, capped: true) }
                ?? ordered.first { fits($0.track, capped: false) }
            guard let pick = next else { break }
            taken.insert(pick.track.videoId)
            perArtist[Taste.artistKey(pick.track.artist), default: 0] += 1
            if familiar.contains(pick.track.videoId) { familiarTaken += 1 }
            if !taste.knows(pick.track.artist) { strangersTaken += 1 }
            if isPure && pick.fit < 0.5 { offTaken += 1 }
            result.append(pick.track)
        }
        return result
    }

    /// `list` with its songs moved so that no two songs by the same artist play in a row, when another song can take the
    /// place; `previousArtist` is the artist of the song before the first one. The order is kept as far as it can be: a
    /// song is only moved ahead of those that were before it when the next song is by the artist of the one before.
    /// Gives the new list and how many songs it moved to a place within the first `within` songs (G7).
    static func keepApart(_ list: [TrackRef], previousArtist: String?, within: Int = Int.max) -> (list: [TrackRef], moved: Int) {
        var rest = list
        var out: [TrackRef] = []
        out.reserveCapacity(list.count)
        var before = previousArtist.map { Taste.artistKey($0) } ?? ""
        var moved = 0
        while !rest.isEmpty {
            var at = 0
            if !before.isEmpty, Taste.artistKey(rest[0].artist) == before,
               let other = rest.firstIndex(where: { Taste.artistKey($0.artist) != before }), other > 0 {
                at = other
                if out.count < within { moved += 1 }
            }
            let next = rest.remove(at: at)
            before = Taste.artistKey(next.artist)
            out.append(next)
        }
        return (out, moved)
    }

    private static let brackets = try! NSRegularExpression(pattern: "\\s*(?:\\([^)]*\\)|\\[[^\\]]*]|【[^】]*】)", options: [])
    private static let afterBar = try! NSRegularExpression(pattern: "\\s+[|｜]\\s+.*$", options: [])
    private static let featuring = try! NSRegularExpression(pattern: "\\s+(?:feat\\.?|ft\\.)\\s.*$", options: [.caseInsensitive])
    private static let dash = try! NSRegularExpression(pattern: "\\s+[-–—]\\s+", options: [])

    private static func replacing(_ regex: NSRegularExpression, in text: String, with template: String) -> String {
        regex.stringByReplacingMatches(in: text, options: [], range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    /// What tells a song from other versions of it on YouTube (the video, the audio, the lyrics, a live take): its first
    /// artist and its title without what is in brackets, after a bar or a "feat.", and without the artist's name before
    /// or after a dash. A song whose title says nothing once that is gone is only itself.
    static func songKey(_ track: TrackRef) -> String {
        var title = replacing(featuring, in: replacing(afterBar, in: replacing(brackets, in: track.title, with: " "), with: ""), with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = dash.firstMatch(in: title, options: [], range: NSRange(title.startIndex..., in: title)),
           let range = Range(match.range, in: title) {
            let before = String(title[..<range.lowerBound]), after = String(title[range.upperBound...])
            let artists = Taste.artistKeys(track.artist)
            if artists.contains(Taste.artistKey(before)) {
                title = after
            } else if artists.contains(Taste.artistKey(after)) {
                title = before
            }
        }
        let name = Taste.keyOf(title)
        return name.isEmpty ? track.videoId : Taste.artistKey(track.artist) + "|" + name
    }

    /// The `songKey`s of the songs of [lists] that [exclude] holds, so another version of one is left out too.
    private static func keysOf(_ lists: [[TrackRef]], exclude: Set<String>) -> Set<String> {
        Set(lists.joined().filter { exclude.contains($0.videoId) }.map(songKey))
    }

    /// The lists read in turns, one song from each at a time.
    private static func turns(_ lists: [[TrackRef]]) -> [TrackRef] {
        var queues = lists.map { ArraySlice($0) }
        var result: [TrackRef] = []
        while queues.contains(where: { !$0.isEmpty }) {
            for at in queues.indices {
                if let track = queues[at].popFirst() { result.append(track) }
            }
        }
        return result
    }
}

/// Decides when a song counts as heard: after [heardMs] of playing it, or half of it when it is shorter than a
/// minute. Only time spent playing counts, so pauses and buffering do not, and seeking neither adds nor skips anything.
///
/// A song that is left before it counts, after a few seconds, is reported as skipped.
///
/// It keeps no clock and no timer. The caller passes the time in and asks [msUntilHeard] how long to wait before
/// calling [check], so it works the same for the personal queue, a room, and a test.
final class ListenTracker {
    static let heardMs: Int64 = 30_000

    /// A song left after at least this long, and before it counted, was skipped; less is a change of mind or a glitch.
    static let skippedMs: Int64 = 3_000

    /// Called once per song, with its id and the length last reported (0 if unknown).
    private let heard: (_ id: String, _ durationMs: Int64) -> Void

    /// Called once for a song left after a few seconds, before it counted, with its id and length: the person did not want it.
    private let skipped: (_ id: String, _ durationMs: Int64) -> Void
    /// Called once for a song left after it counted, with its id, how long it played and its length (0 if unknown).
    private let left: (_ id: String, _ playedMs: Int64, _ durationMs: Int64) -> Void
    /// The playing time after which a song counts; a song shorter than twice this counts at half of it.
    private let heardAfterMs: Int64

    /// A song of this length or less never counts (0: every song can). A song of unknown length is not held back.
    private let minDurationMs: Int64
    private var id: String?
    private var durationMs: Int64 = 0
    private var playedMs: Int64 = 0
    private var playingSince: Int64?
    private var counted = false

    init(heard: @escaping (_ id: String, _ durationMs: Int64) -> Void,
         skipped: @escaping (_ id: String, _ durationMs: Int64) -> Void = { _, _ in },
         left: @escaping (_ id: String, _ playedMs: Int64, _ durationMs: Int64) -> Void = { _, _, _ in },
         heardAfterMs: Int64 = ListenTracker.heardMs, minDurationMs: Int64 = 0) {
        self.heard = heard
        self.skipped = skipped
        self.left = left
        self.heardAfterMs = heardAfterMs
        self.minDurationMs = minDurationMs
    }

    /// A different song is now loaded, or with nil nothing is.
    func begin(songId: String?, durationMs: Int64, now: Int64) {
        check(now)
        let played = playedMs + (playingSince.map { now - $0 } ?? 0)
        if let leaving = id, !counted, played >= Self.skippedMs {
            skipped(leaving, self.durationMs)
        }
        if let leaving = id, counted { left(leaving, played, self.durationMs) }
        id = songId
        self.durationMs = max(durationMs, 0)
        playedMs = 0
        playingSince = nil
        counted = false
    }

    /// The song's length became known.
    func setDuration(_ ms: Int64) {
        if ms > 0 { durationMs = ms }
    }

    func setPlaying(_ playing: Bool, now: Int64) {
        if id == nil { return }
        check(now)
        if playing && playingSince == nil {
            playingSince = now
        } else if !playing, let since = playingSince {
            playedMs += now - since
            playingSince = nil
        }
    }

    /// How long until the song counts if it keeps playing, or nil when that is not going to happen.
    func msUntilHeard(_ now: Int64) -> Int64? {
        guard let since = playingSince, id != nil, !counted, !tooShort() else { return nil }
        return max(threshold() - playedMs - (now - since), 0)
    }

    /// Counts the song if it has been played long enough by [now].
    func check(_ now: Int64) {
        guard let current = id, !counted, !tooShort() else { return }
        let total = playedMs + (playingSince.map { now - $0 } ?? 0)
        if total < threshold() { return }
        counted = true
        heard(current, durationMs)
    }

    private func threshold() -> Int64 {
        durationMs > 0 ? min(heardAfterMs, durationMs / 2) : heardAfterMs
    }

    private func tooShort() -> Bool { durationMs > 0 && durationMs <= minDurationMs }
}

/// What the sleep timer is set to.
enum Sleep: Equatable {
    case off
    /// Stops the music at [endsAtMs] (wall clock, so the UI can show the hour).
    case at(endsAtMs: Int64)
    /// Stops the music when the song that plays now is over.
    case songEnd
}

/// Stops the music after a while so that the person can fall asleep to it. The volume goes down over the last
/// [fadeMs] so that it does not end with a jolt.
///
/// [stop] pauses this device; [fade] sets the volume (1 is full) and [pauseAtSongEnd] asks the player to pause when
/// the song is over. The host calls [songEnded] once that happened.
@MainActor
final class SleepTimer {
    static let fadeMs: Int64 = 15_000
    static let fadeStepMs: Int64 = 500
    static let maxMinutes = 12 * 60

    private let scope: Scope
    private let time: TimeSource
    private let wallClock: () -> Int64
    private let stop: () -> Void
    private let fade: (Float) -> Void
    private let pauseAtSongEnd: (Bool) -> Void

    let state = StateFlow<Sleep>(.off)
    private var job: Job?

    init(scope: Scope, time: TimeSource? = nil, wallClock: @escaping () -> Int64,
         stop: @escaping () -> Void, fade: @escaping (Float) -> Void, pauseAtSongEnd: @escaping (Bool) -> Void) {
        self.scope = scope
        self.time = time ?? SystemTime.shared
        self.wallClock = wallClock
        self.stop = stop
        self.fade = fade
        self.pauseAtSongEnd = pauseAtSongEnd
    }

    /// Stops in [minutes], replacing what was set before.
    func startIn(minutes: Int) {
        let ms = Int64(min(max(minutes, 1), Self.maxMinutes)) * 60_000
        reset()
        state.set(.at(endsAtMs: wallClock() + ms))
        job = scope.launch { [weak self] in
            guard let self else { return }
            do {
                try await self.time.sleep(ms: max(ms - Self.fadeMs, 0))
                var left = min(ms, Self.fadeMs)
                while left > 0 {
                    self.fade(Float(left) / Float(Self.fadeMs))
                    let step = min(left, Self.fadeStepMs)
                    try await self.time.sleep(ms: step)
                    left -= step
                }
                self.fire()
            } catch {
                // Cancelled: the timer was set again or turned off
            }
        }
    }

    /// Stops at the end of the song playing now.
    func startAtSongEnd() {
        reset()
        state.set(.songEnd)
        pauseAtSongEnd(true)
    }

    func cancel() {
        reset()
        state.set(.off)
    }

    /// The player paused at the end of a song, or the queue ran out.
    func songEnded() {
        if state.value == .songEnd { fire() }
    }

    private func fire() {
        // Silence first: the volume only comes back once the player is paused
        stop()
        reset()
        state.set(.off)
    }

    /// Undoes what the timer did to the player.
    private func reset() {
        job?.cancel()
        job = nil
        fade(1)
        pauseAtSongEnd(false)
    }
}

/// What to let go of when nobody has been listening or looking for a while.
enum IdleAction {
    /// In a room: close the connection. Nothing is forgotten; it comes back when someone looks or presses play.
    case suspendRoom
    /// Outside a room: let go of what is only there for playing.
    case stopService
}

/// Says when nobody is listening ([playing] false) or looking ([visible] false) for long enough that something which
/// costs battery should go: after [roomAfterMs] in a room its connection, whose pings keep the radio awake all day,
/// and after [serviceAfterMs] outside a room the playback machinery. Anyone playing or looking again cancels the wait,
/// and a wait that ended is not repeated until something changes.
///
/// The wait is made of short sleeps of [checkEveryMs], after each of which the clock is asked how long it has really
/// been, so a clock that counts the time the device sleeps ends it on time.
@MainActor
final class IdleWatch {
    private let scope: Scope
    private let time: TimeSource
    private let roomAfterMs: Int64
    private let serviceAfterMs: Int64?
    private let checkEveryMs: Int64
    private let act: (IdleAction) -> Void

    private var inRoom = false
    private var playing = false
    private var visible = false
    private var job: Job?

    init(scope: Scope, time: TimeSource? = nil, roomAfterMs: Int64, serviceAfterMs: Int64?,
         checkEveryMs: Int64 = 30_000, act: @escaping (IdleAction) -> Void) {
        self.scope = scope
        self.time = time ?? SystemTime.shared
        self.roomAfterMs = roomAfterMs
        self.serviceAfterMs = serviceAfterMs
        self.checkEveryMs = checkEveryMs
        self.act = act
        restart()
    }

    func update(inRoom: Bool? = nil, playing: Bool? = nil, visible: Bool? = nil) {
        let before = (self.inRoom, self.playing, self.visible)
        if let inRoom { self.inRoom = inRoom }
        if let playing { self.playing = playing }
        if let visible { self.visible = visible }
        if before != (self.inRoom, self.playing, self.visible) { restart() }
    }

    private func restart() {
        job?.cancel()
        job = nil
        if playing || visible { return }
        let room = inRoom
        guard let wait = room ? roomAfterMs : serviceAfterMs else { return }
        job = scope.launch { [weak self] in
            guard let self else { return }
            let quietSince = self.time.nowMs()
            do {
                while self.time.nowMs() - quietSince < wait {
                    try await self.time.sleep(ms: min(self.checkEveryMs, wait - (self.time.nowMs() - quietSince)))
                }
            } catch {
                return
            }
            self.act(room ? .suspendRoom : .stopService)
        }
    }

    func cancel() {
        job?.cancel()
        job = nil
    }
}

/// The reactions that came while nobody looked at the screen, for the screen that comes back. The room keeps no
/// reaction, so what this device heard while it lay in a pocket is all there is of them. Only the last `keepMs` count:
/// a heart from an hour ago is no longer a reaction to anything.
final class MissedReactions {
    /// `n` taps of `e` by member `by`.
    struct Missed: Equatable {
        let by: String
        let e: String
        let n: Int
    }

    static let keepMs: Int64 = 5 * 60_000
    /// More than this many in a pocket are not kept: the oldest go.
    static let maxEntries = 200

    private struct Entry {
        let by: String
        let e: String
        let n: Int
        let at: Int64
    }

    private let now: () -> Int64
    private var entries: [Entry] = []

    /// `now` is a clock that keeps counting while the device sleeps.
    init(now: @escaping () -> Int64) { self.now = now }

    func add(by: String, e: String, n: Int) {
        entries.append(Entry(by: by, e: e, n: n, at: now()))
        if entries.count > Self.maxEntries { entries.removeFirst(entries.count - Self.maxEntries) }
    }

    /// What is still worth showing, the taps of each member on each emoji added up in the order they began. Empties the list.
    func take() -> [Missed] {
        let from = now() - Self.keepMs
        var order: [String] = []
        var sums: [String: Missed] = [:]
        for entry in entries where entry.at >= from {
            let key = entry.by + "\u{0}" + entry.e
            if let seen = sums[key] {
                sums[key] = Missed(by: seen.by, e: seen.e, n: seen.n + entry.n)
            } else {
                order.append(key)
                sums[key] = Missed(by: entry.by, e: entry.e, n: entry.n)
            }
        }
        entries.removeAll()
        return order.compactMap { sums[$0] }
    }
}
