import Foundation

/// A song with the moment something happened to it: it was heard, liked or left after a few seconds. [weight] is how
/// much it counts (see `ListenSource.weight`).
struct Stamped: Equatable {
    let track: TrackRef
    let at: Int64
    var weight = 1.0
}

/// How much an artist is loved: [key] is `Taste.artistKey`, [label] the name as it is written.
struct ArtistScore: Equatable {
    let key: String
    let label: String
    let score: Double
}

/// Songs and artists the person asked not to be offered, by video id and by [Taste.artistKey].
struct Blocklist {
    var songs: Set<String> = []
    var artists: Set<String> = []

    func allows(_ track: TrackRef) -> Bool {
        !songs.contains(track.videoId) && !artists.contains(Taste.artistKey(track.artist))
    }
}

/// What the listening says about a person's taste: how much each song and each artist is loved, from what was heard
/// (a point each), liked (more) and left after a few seconds (less than nothing), all counting for less as they get
/// older. Nothing leaves the phone and nothing needs the network; it only reads what the library keeps.
struct Taste {
    static let heardWeight = 1.0
    static let likedWeight = 2.5
    static let skippedWeight = -1.2
    static let playHalfLifeMs: Int64 = 21 * 24 * 60 * 60 * 1000
    static let likeHalfLifeMs: Int64 = 90 * 24 * 60 * 60 * 1000
    static let known = 0.5
    static let disliked = -2.0
    /// A song below this score is left out of suggestions; a single old skip decays past it.
    static let dropBelow = -0.8
    static let minSeed = 0.5
    static let contextWindowMs: Int64 = 60 * 24 * 60 * 60 * 1000
    static let minContext = 5
    static let maxArtists = 60
    static let maxSongs = 800
    /// The share of a song a guest artist of it gets ("A feat. B": B).
    static let featured = 0.5
    /// What a listen left before `half` percent of the song counts for, against one heard further.
    static let partial = 0.5
    static let half = 50

    /// What a listen counts for by how much of the song played ([playedPct]): `partial` when it was left before half of it,
    /// whole when it went further or that is not known (it still plays, or it was heard before this was kept).
    static func share(_ playedPct: Int?) -> Double {
        if let playedPct, playedPct < half { return partial }
        return 1
    }

    /// The share of a song of [durationMs] that [playedMs] of it make, in percent up to 100; nil when its length is not known.
    static func playedPct(_ playedMs: Int64, _ durationMs: Int64) -> Int? {
        durationMs <= 0 ? nil : Int(min(max(playedMs * 100 / durationMs, 0), 100))
    }

    /// The seeds take turns among this many times as many songs.
    static let seedPool = 3
    private static let dayMs: Int64 = 24 * 60 * 60 * 1000

    /// The day `at` falls on, counted from the epoch on a clock `offsetMs` ahead of UTC: a new one begins at the person's
    /// midnight.
    static func dayOf(_ at: Int64, offsetMs: Int) -> Int64 { Int64((Double(at + Int64(offsetMs)) / Double(dayMs)).rounded(.down)) }

    /// What the listens of one song add to its artist: each listen after the first adds less, so one song played over and
    /// over does not make the artist the person's favourite.
    static func diminished(_ heard: Double) -> Double { heard <= 1 ? heard : 1 + log(heard) }

    /// The parts of a day, for the mix that suits the time: morning, afternoon, evening and night.
    static let buckets = ["morning", "afternoon", "evening", "night"]

    private let heard: [Stamped]
    private let quietSongs: Set<String>
    private let quietArtists: Set<String>
    private let now: Int64
    private let hourOf: (Int64) -> Int
    private var songs: [String: Double] = [:]
    private var artists: [String: Double] = [:]
    private var skippedSongsPerArtist: [String: Set<String>] = [:]
    private var tracks: [String: TrackRef] = [:]
    private var labels: [String: String] = [:]

    /// [quietSongs] are songs the person asked not to count: whatever happened to them is left out. [quietArtists] are artists
    /// (by `artistKey`) the person wants fewer suggestions of: their score is nothing, and they are never a seed or offered
    /// to a room.
    init(heard: [Stamped], liked: [Stamped], skipped: [Stamped], now: Int64, hourOf: ((Int64) -> Int)? = nil,
         quietSongs: Set<String> = [], quietArtists: Set<String> = []) {
        self.heard = heard
        self.quietSongs = quietSongs
        self.quietArtists = quietArtists
        self.now = now
        self.hourOf = hourOf ?? Taste.localHour
        // What each song was heard, all listens together: an artist gets less for each listen of the same song
        var heardOf: [(id: String, value: Double)] = []
        var heardAt: [String: Int] = [:]
        var others: [(track: TrackRef, value: Double)] = []
        for (value, track) in add(heard, weight: Self.heardWeight, halfLifeMs: Self.playHalfLifeMs) {
            if let at = heardAt[track.videoId] {
                heardOf[at].value += value
            } else {
                heardAt[track.videoId] = heardOf.count
                heardOf.append((track.videoId, value))
            }
        }
        for (value, track) in add(liked, weight: Self.likedWeight, halfLifeMs: Self.likeHalfLifeMs) { others.append((track, value)) }
        for (value, track) in add(skipped, weight: Self.skippedWeight, halfLifeMs: Self.playHalfLifeMs) { others.append((track, value)) }
        for s in skipped where !quietSongs.contains(s.track.videoId) {
            skippedSongsPerArtist[Taste.artistKey(s.track.artist), default: []].insert(s.track.videoId)
        }
        // A guest of a song counts for a share of it, only when the person also hears them as the first artist: a word of a
        // band's name ("Mumford & Sons") is never taken for an artist
        let firsts = Set(labels.keys)
        for (id, value) in heardOf { credit(tracks[id]!, Self.diminished(value), firsts: firsts) }
        for (track, value) in others { credit(track, value, firsts: firsts) }
        for key in quietArtists where artists[key] != nil { artists[key] = 0 }
    }

    private mutating func credit(_ track: TrackRef, _ value: Double, firsts: Set<String>) {
        let keys = Taste.artistKeys(track.artist)
        artists[keys[0], default: 0] += value
        for key in keys.dropFirst() where firsts.contains(key) { artists[key, default: 0] += value * Self.featured }
    }

    /// The person asked for fewer suggestions of this artist.
    func isQuiet(_ artist: String) -> Bool { quietArtists.contains(Taste.artistKey(artist)) }

    /// Counts [list] for its songs, and gives back what each event is worth, for its artists.
    private mutating func add(_ list: [Stamped], weight: Double, halfLifeMs: Int64) -> [(Double, TrackRef)] {
        var values: [(Double, TrackRef)] = []
        for stamped in list {
            if quietSongs.contains(stamped.track.videoId) { continue }
            let value = weight * stamped.weight * Taste.decay(now - stamped.at, halfLifeMs)
            let key = Taste.artistKey(stamped.track.artist)
            songs[stamped.track.videoId, default: 0] += value
            if tracks[stamped.track.videoId] == nil { tracks[stamped.track.videoId] = stamped.track }
            if labels[key] == nil { labels[key] = Taste.artistLabel(stamped.track.artist) }
            values.append((value, stamped.track))
        }
        return values
    }

    /// How much the song is loved: below nothing when it was left more than it was heard; 0 for a song never met.
    func songScore(_ videoId: String) -> Double { songs[videoId] ?? 0 }

    /// How much the artist is loved, as `songScore` is for a song.
    func artistScore(_ artist: String) -> Double { artists[Taste.artistKey(artist)] ?? 0 }

    /// The most an artist is loved; 0 or less when no artist is loved.
    var strongestArtist: Double { artists.values.max() ?? 0 }

    /// The [limit] artists with the highest score, the highest first.
    func artistScores(limit: Int = Taste.maxArtists) -> [ArtistScore] {
        artists.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(limit)
            .map { ArtistScore(key: $0.key, label: labels[$0.key] ?? "", score: $0.value) }
    }

    /// The scores of the [limit] songs that count most, either way: what is loved and what is left again and again.
    func songScores(limit: Int = Taste.maxSongs) -> [String: Double] {
        let top = songs.sorted { abs($0.value) != abs($1.value) ? abs($0.value) > abs($1.value) : $0.key < $1.key }.prefix(limit)
        return Dictionary(uniqueKeysWithValues: top.map { ($0.key, $0.value) })
    }

    /// The artist has been listened to, or liked, enough to be known.
    func knows(_ artist: String) -> Bool {
        (artists[Taste.artistKey(artist)] ?? 0) >= Self.known
    }

    /// The artist's songs were left lately more than they were heard, across at least two distinct songs.
    func dislikes(_ artist: String) -> Bool {
        let key = Taste.artistKey(artist)
        return (artists[key] ?? 0) <= Self.disliked && (skippedSongsPerArtist[key]?.count ?? 0) >= 2
    }

    /// The song was left enough lately that it should not be offered.
    func rejects(_ videoId: String) -> Bool {
        songScore(videoId) < Self.dropBelow
    }

    /// The songs suggestions are built from, up to [count]: the best loved, one per artist where there are enough
    /// artists, so the mix is not all one voice. A song of an artist that is disliked or blocked is never one. The better
    /// half are always the best loved; the rest take turns, a few more each day, among the next best loved, so the
    /// suggestions do not stay the same day after day. In the order of how much they are loved.
    func seeds(_ count: Int, block: Blocklist = Blocklist()) -> [String] {
        let ranked = offer(count * Self.seedPool, block: block)
        if ranked.count <= count { return ranked.map(\.videoId) }
        let kept = (count + 1) / 2
        let rest = Array(ranked.dropFirst(kept))
        let turning = count - kept
        let day = Self.dayOf(now, offsetMs: TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: Double(now) / 1000)) * 1000)
        let start = Int(((day * Int64(turning)) % Int64(rest.count) + Int64(rest.count)) % Int64(rest.count))
        let turned = (0..<turning).map { (start + $0) % rest.count }.sorted()
        return ranked.prefix(kept).map(\.videoId) + turned.map { rest[$0].videoId }
    }

    /// The songs the person offers a room's autoplay to start from: `seeds` as they are (songs of files, and of artists
    /// disliked or blocked, are never one).
    func offer(_ count: Int, block: Blocklist = Blocklist()) -> [TrackRef] {
        var scored: [(track: TrackRef, score: Double)] = []
        // A song from a file on this phone has no radio to ask for: it tells what is liked, but is never a seed
        for (id, score) in songs where score >= Self.minSeed && !LocalMusic.isLocal(id) {
            guard let track = tracks[id], block.allows(track), !dislikes(track.artist), !isQuiet(track.artist) else { continue }
            scored.append((track, score))
        }
        scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.track.videoId < $1.track.videoId }
        var picked: [TrackRef] = []
        var perArtist: [String: Int] = [:]
        for cap in 1...2 {
            for entry in scored {
                if picked.count >= count { break }
                let key = Taste.artistKey(entry.track.artist)
                if picked.contains(where: { $0.videoId == entry.track.videoId }) || (perArtist[key] ?? 0) >= cap { continue }
                picked.append(entry.track)
                perArtist[key, default: 0] += 1
            }
        }
        return picked
    }

    /// The songs the person plays at this time of day ([bucket], see [bucketOf]), most played first, up to [count], one
    /// per artist; empty until enough was heard at that time for it to mean something.
    func contextSeeds(_ bucket: String, block: Blocklist = Blocklist(), count: Int = 2) -> [TrackRef] {
        let since = now - Self.contextWindowMs
        let inBucket = heard.filter { $0.at >= since && !quietSongs.contains($0.track.videoId) && Taste.bucketOf(hourOf($0.at)) == bucket }
        if inBucket.count < Self.minContext { return [] }
        var plays: [String: Double] = [:]
        var seen: [String: TrackRef] = [:]
        for stamped in inBucket {
            plays[stamped.track.videoId, default: 0] += Taste.decay(now - stamped.at, Self.playHalfLifeMs)
            if seen[stamped.track.videoId] == nil { seen[stamped.track.videoId] = stamped.track }
        }
        let order = plays.keys.sorted { plays[$0]! != plays[$1]! ? plays[$0]! > plays[$1]! : $0 < $1 }
        var picked: [TrackRef] = []
        var taken = Set<String>()
        for id in order {
            if picked.count >= count { break }
            guard let track = seen[id] else { continue }
            if LocalMusic.isLocal(id) || !block.allows(track) || isQuiet(track.artist) || rejects(id) || !taken.insert(Taste.artistKey(track.artist)).inserted { continue }
            picked.append(track)
        }
        return picked
    }

    /// The songs heard last, the latest first, one per artist, up to [count]: what autoplay starts from once the radio of the
    /// chosen song has nothing left. Not those of [skip], nor a song left more than heard, asked not to count or blocked.
    func recentSeeds(skip: Set<String>, block: Blocklist = Blocklist(), count: Int) -> [TrackRef] {
        var picked: [TrackRef] = []
        var artistsTaken = Set<String>()
        for s in heard.sorted(by: { $0.at > $1.at }) {
            if picked.count >= count { break }
            let track = s.track
            if skip.contains(track.videoId) || LocalMusic.isLocal(track.videoId) || songScore(track.videoId) <= 0 || !block.allows(track) { continue }
            if dislikes(track.artist) || isQuiet(track.artist) || !artistsTaken.insert(Taste.artistKey(track.artist)).inserted { continue }
            picked.append(track)
        }
        return picked
    }

    static func bucketOf(_ hour: Int) -> String {
        switch hour {
        case 5...10: return "morning"
        case 11...16: return "afternoon"
        case 17...21: return "evening"
        default: return "night"
        }
    }

    private static func decay(_ ageMs: Int64, _ halfLifeMs: Int64) -> Double {
        pow(0.5, Double(max(ageMs, 0)) / Double(halfLifeMs))
    }

    private static func localHour(_ at: Int64) -> Int {
        Calendar.current.component(.hour, from: Date(timeIntervalSince1970: Double(at) / 1000))
    }

    private static let channelSuffix = try! NSRegularExpression(pattern: "\\s*(?:-\\s*topic|vevo|official(?:\\s+channel)?)$", options: [.caseInsensitive])
    private static let artistSplit = try! NSRegularExpression(pattern: "\\s*(?:,|&|\\bx\\b|\\bfeat\\.?|\\bft\\.?|\\bvà\\b|\\band\\b)\\s*", options: [.caseInsensitive])
    private static let punctuation = try! NSRegularExpression(pattern: "[^\\p{L}\\p{N}]+", options: [])

    private static func withoutSuffix(_ text: String) -> String {
        channelSuffix.stringByReplacingMatches(in: text, options: [], range: NSRange(text.startIndex..., in: text), withTemplate: "")
    }

    /// The first artist of a credit like "A, B & C" as it is written, without "- Topic", "VEVO" or "Official".
    static func artistLabel(_ credit: String) -> String {
        let text = withoutSuffix(credit.trimmingCharacters(in: .whitespacesAndNewlines))
        var first = text
        if let match = artistSplit.firstMatch(in: text, options: [], range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range, in: text) {
            first = String(text[..<range.lowerBound])
        }
        return withoutSuffix(first).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// What tells one artist from another: the first artist of a credit in plain lower-case letters (as the UI does).
    static func artistKey(_ credit: String) -> String { keyOf(artistLabel(credit)) }

    /// Every artist of a credit like "A feat. B & C" as `artistKey` gives them, the first (`artistKey`) first, each once.
    static func artistKeys(_ credit: String) -> [String] {
        let first = artistKey(credit)
        let text = withoutSuffix(credit.trimmingCharacters(in: .whitespacesAndNewlines))
        var parts: [String] = []
        var from = text.startIndex
        for match in artistSplit.matches(in: text, options: [], range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            parts.append(String(text[from..<range.lowerBound]))
            from = range.upperBound
        }
        parts.append(String(text[from...]))
        var keys = [first]
        for part in parts.dropFirst() {
            let key = keyOf(withoutSuffix(part).trimmingCharacters(in: .whitespacesAndNewlines))
            if !key.isEmpty && !keys.contains(key) { keys.append(key) }
        }
        return keys
    }

    /// [label] in plain lower-case letters and digits, one space between words.
    static func keyOf(_ label: String) -> String {
        let lower = label.lowercased()
        return punctuation.stringByReplacingMatches(in: lower, options: [], range: NSRange(lower.startIndex..., in: lower), withTemplate: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
