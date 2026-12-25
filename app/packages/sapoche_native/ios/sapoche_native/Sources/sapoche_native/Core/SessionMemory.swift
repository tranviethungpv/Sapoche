import Foundation

/// What autoplay remembers of this listening session, in memory only and for `ttlMs` (G5): songs of autoplay the person took
/// off the queue or left do not come back, the artist of a song they left rests for a few batches, and a song of autoplay
/// they liked is a seed of the next batch. A song whose radio had nothing left is not asked again. Nothing is written to
/// the library: what lasts is `Taste`'s business.
///
/// It keeps no clock: the caller passes the time in. Its methods take turns: the screen and the search for songs both use it.
final class SessionMemory: @unchecked Sendable {
    /// How long a session is remembered: as long as the songs heard count for autoplay's own seeds.
    static let sessionMs: Int64 = 6 * 60 * 60 * 1000
    /// The batches an artist rests for after a song of theirs was left.
    static let restBatches = 2
    /// The songs liked that seed a batch: a few, the latest.
    static let maxLiked = 2

    private struct Left { let id: String; let key: String; let at: Int64 }
    private struct Liked { let id: String; let at: Int64 }

    private let lock = NSLock()
    private let ttlMs: Int64
    private var songs: [Left] = []
    private var artists: [(key: String, left: Int)] = []
    private var liked: [Liked] = []
    private var dry: [String: Int64] = [:]

    init(ttlMs: Int64 = SessionMemory.sessionMs) { self.ttlMs = ttlMs }

    /// A song of autoplay was taken off the queue or left. `rests` its artist for the next `restBatches` batches.
    func left(_ track: TrackRef, now: Int64, rests: Bool) {
        lock.lock(); defer { lock.unlock() }
        songs.append(Left(id: track.videoId, key: Suggestions.songKey(track), at: now))
        let artist = Taste.artistKey(track.artist)
        if rests, !artist.isEmpty {
            artists.removeAll { $0.key == artist }
            artists.append((artist, Self.restBatches))
        }
    }

    /// A song of autoplay was liked: the next batch looks for songs like it.
    func liked(_ track: TrackRef, now: Int64) {
        lock.lock(); defer { lock.unlock() }
        liked.removeAll { $0.id == track.videoId }
        liked.append(Liked(id: track.videoId, at: now))
        while liked.count > Self.maxLiked { liked.removeFirst() }
    }

    /// The ids of the songs that stay out, and their keys (other versions of them).
    func songsOut(now: Int64) -> (ids: Set<String>, keys: Set<String>) {
        lock.lock(); defer { lock.unlock() }
        songs.removeAll { now - $0.at > ttlMs }
        return (Set(songs.map(\.id)), Set(songs.map(\.key)))
    }

    /// The artists resting now, except `except` (the song the person chose, or what the context is about).
    func resting(except: Set<String>) -> Set<String> {
        lock.lock(); defer { lock.unlock() }
        return Set(artists.map(\.key).filter { !except.contains($0) })
    }

    /// The songs liked in this session, the latest first, that seed the next batch.
    func likedSeeds(now: Int64) -> [String] {
        lock.lock(); defer { lock.unlock() }
        liked.removeAll { now - $0.at > ttlMs }
        return liked.reversed().map(\.id)
    }

    /// The radio of the song `id` had nothing left to give.
    func ranDry(_ id: String, now: Int64) {
        lock.lock(); defer { lock.unlock() }
        dry[id] = now
    }

    /// The songs whose radio had nothing left in this session.
    func drySeeds(now: Int64) -> Set<String> {
        lock.lock(); defer { lock.unlock() }
        dry = dry.filter { now - $0.value <= ttlMs }
        return Set(dry.keys)
    }

    /// A batch was made: the artists that rested through it come closer to the end of their rest.
    func batchDone() {
        lock.lock(); defer { lock.unlock() }
        artists = artists.compactMap { $0.left <= 1 ? nil : ($0.key, $0.left - 1) }
    }

    /// Whether there is anything to say about it.
    func isEmpty(now: Int64) -> Bool {
        songsOut(now: now).ids.isEmpty && resting(except: []).isEmpty && likedSeeds(now: now).isEmpty
    }
}
