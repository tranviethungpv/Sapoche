import AVFoundation
import Foundation

/// The asset to play [playable] from: a file, a playlist of the stream's pieces read through [loader], or the stream itself.
func playableAsset(_ playable: Playable, loader: PlaylistLoader) -> AVURLAsset {
    if playable.isFile { return AVURLAsset(url: playable.url) }
    if playable.isPlaylist {
        // The playlist is read through the loader; its pieces are fetched by the player, and need no particular agent
        let asset = AVURLAsset(url: playable.url)
        asset.resourceLoader.setDelegate(loader, queue: loader.queue)
        return asset
    }
    return AVURLAsset(url: playable.url, options: ["AVURLAssetHTTPHeaderFieldsKey": playable.headers])
}

/// A stretch of a song for the Story of the Recap, played by an AVPlayer of its own: nothing of the queue, the history, the
/// scrobble, the lock screen or the room, and the player of the person's music is not touched.
///
/// It is polite: it does not start while another app plays, it lets go when a call or an alarm takes the sound or the
/// headphones come out, and it stops itself after [maxMs] whatever the screen does. A new stretch fades in while the old
/// one fades out, so the change of card has no cut.
@MainActor
final class AVPreviewPlayer: PreviewEngine {
    /// The longest a stretch plays: the Story never needs more, and one left behind stops by itself.
    private static let maxMs: UInt64 = 30_000
    private static let fadeInMs = 600
    private static let fadeOutMs = 400
    private static let tickMs = 30

    private final class Voice {
        let player = AVPlayer()
        var released = false
        /// Gets the song ready, plays it, and stops it when its time is up.
        var run: Task<Void, Never>?
        var ramp: Task<Void, Never>?
    }

    private let library: MediaLibrary
    private let loader: PlaylistLoader
    /// The stretch that is wanted, and the ones that are fading away.
    private var voice: Voice?
    private var leaving: [Voice] = []

    init(library: MediaLibrary) {
        self.library = library
        self.loader = PlaylistLoader(playlists: library.playlists, log: { EventLog.d("preview", $0) })
        watchSystem()
    }

    // ------------------------------------------------------------------ PreviewEngine

    func start(videoId: String, startMs: Int64) -> Bool {
        if voice == nil && leaving.isEmpty && AVAudioSession.sharedInstance().isOtherAudioPlaying {
            EventLog.k("preview", "not started: other sound is playing")
            return false
        }
        if let old = voice { fadeOut(old, "next") }
        let now = Voice()
        now.player.volume = 0
        voice = now
        now.run = Task { await self.play(now, videoId: videoId, startMs: startMs) }
        EventLog.k("preview", "started at \(startMs / 1000)s")
        return true
    }

    func stop() {
        if let current = voice { fadeOut(current, "asked") }
    }

    // ------------------------------------------------------------------ one stretch

    private func play(_ v: Voice, videoId: String, startMs: Int64) async {
        do {
            let playable = try await library.playableAtOnce(videoId)
            try Task.checkCancellation()
            let item = AVPlayerItem(asset: playableAsset(playable, loader: loader))
            v.player.replaceCurrentItem(with: item)
            try await waitUntilReady(item)
            try Task.checkCancellation()
            if v.released { return }
            takeSession()
            if startMs > 0 {
                _ = await v.player.seek(to: CMTime(value: startMs, timescale: 1000), toleranceBefore: .positiveInfinity, toleranceAfter: .positiveInfinity)
            }
            try Task.checkCancellation()
            if v.released { return }
            v.player.play()
            ramp(v, to: 1, ms: Self.fadeInMs)
            try await Task.sleep(nanoseconds: Self.maxMs * 1_000_000)
            if voice === v { fadeOut(v, "time is up") }
        } catch is CancellationError {
            // Faded out or let go meanwhile: nothing went wrong
        } catch {
            // Silence is the right thing for a song that cannot be had: the Story goes on without it
            drop(v, "the song could not be played: \(error.localizedDescription)", warn: true)
        }
    }

    /// Waits until the item can start at once; throws when it cannot be played or takes too long.
    private func waitUntilReady(_ item: AVPlayerItem) async throws {
        // The status is looked at, not observed: a change that comes between two looks cannot be missed
        for _ in 0..<500 {
            switch item.status {
            case .readyToPlay: return
            case .failed: throw item.error ?? URLError(.cannotDecodeContentData)
            default: try await Task.sleep(nanoseconds: 40_000_000)
            }
        }
        throw URLError(.timedOut)
    }

    /// Lets the system know sound is about to play, as the player of the music does; not given back, since that player may be
    /// holding it for a song that is paused.
    private func takeSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            EventLog.w("preview", "could not take the audio session: \(error.localizedDescription)")
        }
    }

    // ------------------------------------------------------------------ fading and letting go

    private func fadeOut(_ v: Voice, _ why: String) {
        if v.released { return }
        if voice === v { voice = nil }
        leaving.append(v)
        v.run?.cancel()
        v.run = nil
        EventLog.d("preview", "fading out: \(why)")
        ramp(v, to: 0, ms: Self.fadeOutMs) { [weak self] in self?.drop(v, "faded out") }
    }

    private func drop(_ v: Voice, _ why: String, warn: Bool = false) {
        if v.released { return }
        v.released = true
        v.run?.cancel()
        v.ramp?.cancel()
        v.run = nil
        v.ramp = nil
        v.player.pause()
        v.player.replaceCurrentItem(with: nil)
        if voice === v { voice = nil }
        leaving.removeAll { $0 === v }
        if warn { EventLog.w("preview", "stopped: \(why)") } else { EventLog.d("preview", "stopped: \(why)") }
    }

    /// Lets everything go at once: a call or an alarm took the sound, or the headphones came out.
    private func dropAll(_ why: String) {
        if let current = voice { drop(current, why) }
        for v in leaving { drop(v, why) }
    }

    /// Moves the volume of [v] to [target] over [ms], then calls [then].
    private func ramp(_ v: Voice, to target: Float, ms: Int, then: (@MainActor () -> Void)? = nil) {
        v.ramp?.cancel()
        let from = v.player.volume
        let steps = max(1, ms / Self.tickMs)
        v.ramp = Task {
            for step in 1...steps {
                try? await Task.sleep(nanoseconds: UInt64(Self.tickMs) * 1_000_000)
                if Task.isCancelled || v.released { return }
                v.player.volume = from + (target - from) * Float(step) / Float(steps)
            }
            if !v.released { then?() }
        }
    }

    // ------------------------------------------------------------------ what the system says

    private func watchSystem() {
        let center = NotificationCenter.default
        center.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            guard let item = note.object as? AVPlayerItem else { return }
            Task { @MainActor in self?.ended(item) }
        }
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            Task { @MainActor in
                if raw == AVAudioSession.InterruptionType.began.rawValue { self?.dropAll("the system took the sound") }
            }
        }
        center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task { @MainActor in
                if raw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { self?.dropAll("the output went away") }
            }
        }
    }

    /// The song of a stretch ended before its time was up.
    private func ended(_ item: AVPlayerItem) {
        let all = [voice].compactMap { $0 } + leaving
        if let v = all.first(where: { $0.player.currentItem === item }) { drop(v, "the song ended") }
    }
}
