import Foundation

/// One stretch of listening in which autoplay chose the songs, told when it ends: how many songs were heard and skipped,
/// how long it lasted, and why it ended. It is the number that says whether autoplay keeps people listening (G13), and it
/// carries no song, name or search: only counts.
///
/// A run starts with the first song autoplay put on the queue that plays. It ends when the person picks a song themselves
/// (`choice`), pauses or stops for longer than `idleMs` (`pause`), the player is let go of (`stop`), or the person is in a
/// room (`room`). It keeps no clock: the caller passes the time in, so it works the same for a test and a phone.
final class AutoplayRun {
    static let choice = "choice"
    static let pause = "pause"
    static let stop = "stop"
    static let room = "room"

    /// This long without sound and the person has gone away from the music.
    static let idleMs: Int64 = 30 * 60_000

    private let ended: (_ heard: Int, _ skipped: Int, _ minutes: Int64, _ by: String) -> Void
    private var startedAt: Int64?
    private var heardCount = 0
    private var skippedCount = 0
    private var pausedAt: Int64?

    /// `ended` is called once when a run ends: songs heard, songs skipped, whole minutes, and why.
    init(ended: @escaping (_ heard: Int, _ skipped: Int, _ minutes: Int64, _ by: String) -> Void) {
        self.ended = ended
    }

    /// A song started to play. `fromAutoplay` says whether autoplay chose it, `inRoom` whether it is the room's.
    func began(fromAutoplay: Bool, inRoom: Bool, now: Int64) {
        playing(true, now: now)
        if inRoom {
            end(at: now, by: Self.room)
        } else if !fromAutoplay {
            end(at: now, by: Self.choice)
        } else if startedAt == nil {
            startedAt = now
            heardCount = 0
            skippedCount = 0
        }
    }

    /// A song of the run counted as heard.
    func heard() { if startedAt != nil { heardCount += 1 } }

    /// A song of the run was left after a few seconds.
    func skipped() { if startedAt != nil { skippedCount += 1 } }

    /// The sound started or stopped. A pause longer than `idleMs` ends the run, at the time it began.
    func playing(_ playing: Bool, now: Int64) {
        guard startedAt != nil else { return }
        let since = pausedAt
        if playing {
            pausedAt = nil
            if let since, now - since > Self.idleMs { end(at: since, by: Self.pause) }
        } else if since == nil {
            pausedAt = now
        }
    }

    /// The player is let go of: whatever ran is over.
    func stop(now: Int64) {
        if let since = pausedAt, now - since > Self.idleMs { end(at: since, by: Self.pause) } else { end(at: now, by: Self.stop) }
    }

    private func end(at: Int64, by: String) {
        guard let start = startedAt else { return }
        startedAt = nil
        pausedAt = nil
        ended(heardCount, skippedCount, max(0, at - start) / 60_000, by)
    }
}
