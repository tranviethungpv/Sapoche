import Foundation

/// Adds up the time a song is really playing, for the listening statistics (Recap): playing, not buffering, not paused. It is
/// told when the player starts or stops and hands over each stretch of playing as it ends, and for one that goes on, once a
/// minute, so that a killed app loses a minute at most. How long the song is, whether it counted as heard and where it came
/// from are not its business.
///
/// Like `ListenTracker` it keeps no timer: the caller passes the monotonic time in and asks `msUntilCheckpoint` when to call
/// `checkpoint`. `wall` only says when a stretch ended, to place it in a day and an hour. Mirrors `PlayClock.kt` and
/// `play_clock.dart`; the three read the same cases (`recap_vectors.json`).
final class PlayClock {
    static let checkpointMs: Int64 = 60_000
    static let maxStretchMs: Int64 = 15 * 60_000

    private let wall: () -> Int64
    private let room: () -> Bool
    private let log: (String) -> Void
    private let commit: (_ id: String, _ endAt: Int64, _ ms: Int64, _ room: Bool) -> Void
    private var id: String?
    private var since: Int64?
    private var inRoom = false

    /// `wall` is the clock on the wall in ms since the epoch; `room` says whether this device is in a room (asked when a
    /// stretch starts); `commit` gets a stretch of `ms` of the song `id` that ended at `endAt`.
    init(wall: @escaping () -> Int64, room: @escaping () -> Bool = { false }, log: @escaping (String) -> Void = { _ in },
         commit: @escaping (_ id: String, _ endAt: Int64, _ ms: Int64, _ room: Bool) -> Void) {
        self.wall = wall
        self.room = room
        self.log = log
        self.commit = commit
    }

    /// A different song is now loaded, or with nil nothing is: what played of the one before is handed over.
    func begin(songId: String?, now: Int64) {
        close(now)
        id = songId
    }

    func setPlaying(_ playing: Bool, now: Int64) {
        if id == nil { return }
        if playing && since == nil {
            since = now
            inRoom = room()
        } else if !playing {
            close(now)
        }
    }

    /// How long until `checkpoint` is due, or nil while nothing plays.
    func msUntilCheckpoint(_ now: Int64) -> Int64? {
        guard let start = since else { return nil }
        return max(Self.checkpointMs - (now - start), 0)
    }

    /// Hands over what played so far, and goes on from here.
    func checkpoint(_ now: Int64) {
        if since == nil { return }
        close(now)
        setPlaying(true, now: now)
    }

    private func close(_ now: Int64) {
        guard let start = since else { return }
        since = nil
        guard let song = id else { return }
        let ms = now - start
        if ms <= 0 { return }
        // A stretch this long means the clock stood still or jumped (a frozen process, a sleep), not that the song played
        if ms > Self.maxStretchMs {
            log("play clock jumped \(ms)ms, ignored")
            return
        }
        commit(song, wall(), ms, inRoom)
    }
}

/// Which day and hour, by the clock on the wall of the person, a stretch of listening belongs to.
enum RecapDays {
    /// `ms` of listening in `hour` (0 to 23) of `day` (`YYYY-MM-DD`).
    struct Slice: Equatable {
        let day: String
        let hour: Int
        let ms: Int64
    }

    private static let hour: Int64 = 3_600_000
    private static let day: Int64 = 86_400_000

    /// The day of the moment `at` where the offset from UTC at that moment is `offsetMs`.
    static func dayOf(_ at: Int64, offsetMs: Int64) -> String { civil(floorDiv(at + offsetMs, day)) }

    /// The offset from UTC of the time zone of the device at the moment `at`.
    static func offset(at: Int64, zone: TimeZone = .current) -> Int64 {
        Int64(zone.secondsFromGMT(for: Date(timeIntervalSince1970: Double(at) / 1000))) * 1000
    }

    /// The stretch of `ms` that ended at `endAt` cut at every full hour of the local clock. `offsetOf` gives the offset from
    /// UTC at a moment; it is asked once, at the start, since a stretch is a few minutes long.
    static func slices(endAt: Int64, ms: Int64, offsetOf: (Int64) -> Int64) -> [Slice] {
        if ms <= 0 { return [] }
        let start = endAt - ms
        var local = start + offsetOf(start)
        var left = ms
        var out: [Slice] = []
        while left > 0 {
            let take = min(left, hour - floorMod(local, hour))
            out.append(Slice(day: civil(floorDiv(local, day)), hour: Int(floorMod(local, day) / hour), ms: take))
            local += take
            left -= take
        }
        return out
    }

    private static func floorDiv(_ a: Int64, _ b: Int64) -> Int64 {
        let q = a / b
        return (a % b != 0 && (a < 0) != (b < 0)) ? q - 1 : q
    }

    private static func floorMod(_ a: Int64, _ b: Int64) -> Int64 { a - floorDiv(a, b) * b }

    /// `YYYY-MM-DD` of the day `days` days after 1970-01-01 (the proleptic Gregorian calendar).
    private static func civil(_ days: Int64) -> String {
        let z = days + 719_468
        let era = floorDiv(z, 146_097)
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        let y = yoe + era * 400 + (m <= 2 ? 1 : 0)
        // Past the year 9999 or before 0 the text would not sort as dates do: stop there (see PlayClock.kt)
        if y > 9999 { return "9999-12-31" }
        if y < 0 { return "0000-01-01" }
        return String(format: "%04d-%02d-%02d", Int(y), Int(m), Int(d))
    }
}
