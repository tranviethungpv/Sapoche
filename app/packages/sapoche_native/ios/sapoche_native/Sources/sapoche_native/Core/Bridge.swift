import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// What the phone itself has to offer that the rest does not know how to get.
@MainActor
protocol PlatformServices: AnyObject {
    var deviceModel: String { get }

    /// "name: value" lines about this app and phone for the top of an exported log: version, system, model, language.
    func logInfo() async -> [String]

    /// On mobile data (or not knowing): songs are not fetched without asking.
    var isMetered: Bool { get }

    /// The phone is warm or saving power: the screen should move less and work nobody waits for is put off.
    var calm: StateFlow<Bool> { get }

    /// The person asked the system for less transparency (Reduce Transparency): the glass of the bars turns solid.
    var reduceTransparency: StateFlow<Bool> { get }

    /// Where the sound goes now: the phone's speaker, headphones, a Bluetooth device, AirPlay.
    var output: StateFlow<AudioOutput> { get }

    /// The volume of the device, 0 to 1; it moves with its buttons too.
    var volume: StateFlow<Float> { get }

    /// Sets the volume of the device to [level], 0 to 1.
    func setVolume(_ level: Float)

    /// Opens the system's list of places to play to.
    func pickOutput()

    /// Whether the phone lets the app show notifications: `granted`, `denied`, or `undecided` while the person was not asked.
    func noticePermission() async -> String

    /// Asks the person's leave to show notifications; true when they give it.
    func askForNotices() async -> Bool

    /// Shows a notification of the chat of [room]; those of one room are kept together.
    func showNotice(room: String, title: String, body: String)

    /// Takes the notifications of the chat away: the person is looking at the app.
    func clearNotices()

    /// Has the phone show a notification at [at] that tells of the Recap, in place of the one it holds; nil takes it back.
    /// It comes with the app shut.
    func planRecapNotice(at: Date?, title: String, body: String)

    /// Opens the share sheet with [text].
    func share(_ text: String)

    /// Saves [contents] to a file the person picks. False when they backed out.
    func exportFile(name: String, contents: String) async throws -> Bool

    /// The text of a file the person picks; nil when they backed out.
    func importFile() async throws -> String?

    /// Runs [work] and asks the system to let it finish if the app goes to the background meanwhile. [timeUp] is called when
    /// the system takes the time back, after which [work] is suspended until the app is opened again.
    func whileInBackground(timeUp: @escaping @Sendable () -> Void, _ work: @escaping () async -> Void) async

    /// Shows a step of the Live Activity of a run of downloads (iOS 17 and later); nowhere else is there one.
    func downloadActivity(_ step: DownloadActivityPlan.Step)

    /// The folder of the app that the Files app shows as On My iPhone › Sapoche: where the music on this phone is.
    var musicFolder: URL { get }

    /// What the tags of the music file at [url] say; nil when it is not music or cannot be read.
    func musicTags(_ url: URL) async -> MusicTags?

    /// The picture inside the music file at [url], or nil.
    func musicCover(_ url: URL) async -> Data?

    /// Lets the person choose music files; gives back copies of them that are theirs to keep, nothing when they backed out.
    func pickMusicFiles() async throws -> [URL]

    /// Whether the clipboard holds a picture. Asking the kinds of what is there tells the person nothing.
    var clipboardHasPhotos: Bool { get }

    /// The pictures on the clipboard, in order, each as a file the app reads (a format it does not is turned into a JPEG or
    /// a PNG); none when the clipboard holds words or nothing.
    func clipboardPhotos() -> [ClipboardPhoto]

    /// Squeezes the video at [path] to an MP4 (H.264 and AAC) of no more than [maxBytes], as good as the length allows.
    /// With [mirror] the picture is turned left to right, as a selfie needs (the camera saves it the other way round from
    /// its preview). Throws a [BridgeError] with the code `video_unreadable` (cannot be read) or `video_too_big` (too long
    /// to fit).
    func prepareVideo(path: String, maxBytes: Int, mirror: Bool) async throws -> PreparedVideo
}

/// A video squeezed for the chat: [path] is the MP4 (the caller deletes it), [w] and [h] its size as shown (upright),
/// [durMs] its length and [poster] a JPEG of a frame.
struct PreparedVideo: Equatable {
    var path: String
    var w: Int
    var h: Int
    var durMs: Int
    var poster: Data
}

/// A picture read off the clipboard: [name] is a guess at what it was called, [bytes] the file.
struct ClipboardPhoto: Equatable {
    var name: String
    var bytes: Data
}

/// Where the sound goes. [kind] is `speaker`, `headphones`, `bluetooth`, `airplay`, `car` or `other`; [name] is what the
/// device calls itself, and is empty for the phone's own speaker.
struct AudioOutput: Equatable {
    var kind: String
    var name: String
}

/// What went wrong with a command, as the UI is told: [code] is stable, [message] is for a person.
struct BridgeError: Error, LocalizedError {
    let code: String
    let message: String

    var errorDescription: String? { message }
}

/// Plays a stretch of a song for the Story of the Recap on a player of its own, apart from the one that plays the person's music:
/// no queue, no history, no scrobble, nothing of the room. It does not start while other sound plays, and fades in and out.
@MainActor
protocol PreviewEngine: AnyObject {
    /// Starts [videoId] at [startMs]; false when it must not start, because other sound is playing.
    func start(videoId: String, startMs: Int64) -> Bool

    /// Fades the stretch out and lets it go.
    func stop()
}

/// The video of the Recap that was made: where the file is, how long it is, and whether the song is under it.
struct RecapVideoMade: Equatable {
    let path: String
    let durMs: Int64
    let music: Bool
}

/// Makes the video of the Recap: its pictures (PNG, 1080 x 1920) one after the other, each on show for the same time, and under
/// them the stretch of a song that fades out at the end. A song that cannot be had does not stop it: the video is made without
/// it and says so. Throws a [BridgeError] with the code `video_failed`, or `video_cancelled` when [cancel] stopped it.
@MainActor
protocol RecapVideoEngine: AnyObject {
    func make(frames: [Data], holdMs: Int64, videoId: String?, startMs: Int64) async throws -> RecapVideoMade

    /// Stops the video that is being made; nothing being made is nothing to stop.
    func cancel()
}

/// Everything the Flutter UI can ask of the native side, and the stream of room state it gets back. The player and the
/// room connection live in [GroupController]; this only steers and observes them.
@MainActor
final class Bridge {
    private let controller: GroupController
    private let prefs: KeyValueStore
    private let platform: PlatformServices
    private let store: LibraryStore
    private let resolver: StreamResolver
    private let streams: StreamCache
    /// False when the library file could not be opened and an empty one in memory stands in: nothing written to it lasts.
    var libraryOpened: Bool
    private let music: MusicFeed
    private let suggestions: SuggestionFeed
    private let media: MediaLibrary
    private let files: MediaFiles
    private let downloader: Downloader
    private let http: HTTPClient
    private let time: TimeSource
    private let missedReactions: MissedReactions
    private let watchdog: MainWatchdog?
    private let scope = Scope()

    /// The player of the stretches of songs the Story plays; set once the app has made it (nil where there is none).
    var preview: PreviewEngine?

    /// Makes the video of the Recap; set once the app has made it (nil where there is none).
    var recapVideo: RecapVideoEngine?

    private var sink: ((String) -> Void)?
    private var observing: Scope?
    private var visible = false

    /// An invitation that arrived before the UI was listening.
    private var pendingInvite: String?
    private var pendingChat: String?
    private var pendingRecap = false
    private var noticeSubscription: Subscription?
    private lazy var notices = NoticeSettings(prefs: prefs) { [time] in time.nowMs() }
    private var pendingSetup: String?

    /// Last structure of the room sent, so an unchanged room is not sent again.
    private var lastState: String?
    private var lastStructure: GroupController.View?
    private var lastQueue: [QueueItem]?
    private var lastQueued: Set<String>?
    private var queueRev: Int64 = 0

    /// The library changed while the screen was off; the UI is told when it comes back.
    private var libraryDirty = false

    /// How the downloads stood when last told.
    private var lastDownloads = Downloader.Batch.idle

    /// What the Live Activity of a run of downloads does, one step after another (finding the song's name takes a moment).
    private var downloadActivity = DownloadActivityPlan()
    private var downloadActivitySteps: Task<Void, Never>?
    /// The run now going is the one the phone makes by itself for liked songs: no activity for it.
    private var quietRun = false

    private var lastRenew: Int64 = 0
    private var draining: [Bool: Job] = [:]
    private var drainAgain: Set<Bool> = []
    /// The runs that are waiting out the delay before they try their failed songs again.
    private var backingOff: Set<Bool> = []
    private var calmSubscription: Subscription?
    private var transparencySubscription: Subscription?
    private var outputSubscription: Subscription?
    private var volumeSubscription: Subscription?

    init(controller: GroupController, prefs: KeyValueStore, platform: PlatformServices, store: LibraryStore, resolver: StreamResolver,
         streams: StreamCache, music: MusicFeed, suggestions: SuggestionFeed, media: MediaLibrary, files: MediaFiles,
         downloader: Downloader, http: HTTPClient, time: TimeSource? = nil, libraryOpened: Bool = true, watchdog: MainWatchdog? = nil) {
        self.libraryOpened = libraryOpened
        self.watchdog = watchdog
        self.controller = controller
        self.prefs = prefs
        self.platform = platform
        self.store = store
        self.resolver = resolver
        self.streams = streams
        self.music = music
        self.suggestions = suggestions
        self.media = media
        self.files = files
        self.downloader = downloader
        self.http = http
        let clock = time ?? SystemTime.shared
        self.time = clock
        self.missedReactions = MissedReactions { clock.nowMs() }
        // The screen slows its small moving parts down while the phone is warm
        calmSubscription = platform.calm.observe { [weak self] calm in
            guard let self, self.visible else { return }
            self.emit(UiJson.calm(calm, reduceTransparency: self.platform.reduceTransparency.value))
        }
        transparencySubscription = platform.reduceTransparency.observe { [weak self] reduced in
            guard let self, self.visible else { return }
            self.emit(UiJson.calm(self.platform.calm.value, reduceTransparency: reduced))
        }
        outputSubscription = platform.output.observe { [weak self] output in
            guard let self, self.visible else { return }
            self.emit(UiJson.output(output))
        }
        // The volume goes out with the screen off too: the buttons of this phone are what the other devices of the person show
        volumeSubscription = platform.volume.observe { [weak self] level in
            self?.emit(UiJson.volume(level))
        }
        // How loud a song is comes with its stream; it is kept for hearing the song without a network
        controller.loudnessLookup = { [store] id in try? await store.loudness(id) }
        let controller = controller
        let store = store
        Task {
            await streams.onLoudness { id, db in
                Task { @MainActor in controller.loudnessLearned(id, db) }
                Task { try? await store.setLoudness(id, db: db) }
            }
            await streams.onLog { EventLog.d("resolve", $0) }
        }
        // A message, an answer or a reaction that comes while nobody looks at the app is told as a notification
        noticeSubscription = controller.chatNotices.observe { [weak self] notice in self?.tell(notice) }
    }

    private func tell(_ notice: ChatNotice) {
        guard !visible, notices.enabled, !notices.isMuted(notice.room) else { return }
        let showText = notices.preview
        let lang = self.language
        let platform = platform
        Task { @MainActor in
            guard await platform.noticePermission() == "granted" else { return }
            platform.showNotice(room: notice.room, title: notice.title(lang), body: notice.body(lang, preview: showText))
        }
    }

    /// The person touched a notification of the chat of a room: its chat is what they want.
    func onOpenChat(_ room: String) {
        let code = room.uppercased()
        guard Self.inviteCode(code) else { return }
        if sink != nil { emit(UiJson.openChat(code)) } else { pendingChat = code }
    }

    /// The person touched the notification that tells of the Recap: its page is what they want.
    func onOpenRecap() {
        if sink != nil { emit(UiJson.openRecap()) } else { pendingRecap = true }
    }

    /// How the notices stand, as the screen takes it (see NotificationInfo.fromMap).
    private func noticeInfo() async -> [String: Any] {
        let permission = await platform.noticePermission()
        return [
            "supported": true, "permission": permission, "enabled": notices.enabled && permission == "granted", "recap": true,
            "preview": notices.preview, "mutes": notices.mutes().mapValues { NSNumber(value: $0) },
        ]
    }

    private var settings: ServerConfig { ServerConfig.load(prefs) }
    private var autoDownload: Bool { prefs.bool(Self.keyAutoDownload, default: false) }
    /// The songs of kept playlists may come on mobile data as well.
    private var offlineCellular: Bool { prefs.bool(Self.keyOfflineCellular, default: false) }
    private var language: String { prefs.string("language") ?? "en" }
    private var videoHeight: Int { Int(prefs.int64("video_height") ?? 720) }
    private var audioQuality: AudioQuality { AudioQuality(level: Int(prefs.int64("audio_quality") ?? 3)) }

    // ------------------------------------------------------------------ lifecycle

    /// The library changed: the screen reads it again when it looks.
    func libraryChanged() {
        if visible { emit(UiJson.library()) } else { libraryDirty = true }
    }

    /// How the downloads stand: told on its own, so that a song finished does not make the screen read the library again.
    func downloadsChanged(_ batch: Downloader.Batch) {
        lastDownloads = batch
        if visible { emit(UiJson.downloads(batch)) }
        showDownloadActivity(batch, timeUp: false)
    }

    /// Moves the Live Activity of the run with it. [timeUp]: the system took the background time back instead.
    private func showDownloadActivity(_ batch: Downloader.Batch, timeUp: Bool) {
        let before = downloadActivitySteps
        downloadActivitySteps = Task {
            await before?.value
            let step: DownloadActivityPlan.Step
            if timeUp {
                step = self.downloadActivity.timeUp()
            } else {
                var title = ""
                if let id = batch.active {
                    title = (try? await self.store.downloads().first { $0.track.videoId == id }?.track.title) ?? ""
                }
                step = self.downloadActivity.step(batch, title: title, language: self.language, canOpen: self.visible, quiet: self.quietRun)
            }
            if step != .none { self.platform.downloadActivity(step) }
        }
    }

    func setVisible(_ value: Bool) {
        if value {
            platform.clearNotices() // what was said is on the screen now
            lastState = nil // a UI that just came back wants the full picture again
            lastStructure = nil
            lastQueue = nil
            lastQueued = nil
            if libraryDirty {
                libraryDirty = false
                emit(UiJson.library())
            }
            emit(UiJson.downloads(lastDownloads))
            if lastDownloads.active != nil { showDownloadActivity(lastDownloads, timeUp: false) }
            emit(UiJson.calm(platform.calm.value, reduceTransparency: platform.reduceTransparency.value))
            emit(UiJson.output(platform.output.value))
            emit(UiJson.volume(platform.volume.value))
            for avatar in controller.picturesSeen() { emit(UiJson.avatar(avatar)) }
            if let chat = controller.chatSeen() { emit(UiJson.chat(chat)) }
            for missed in missedReactions.take() { emit(UiJson.reaction(missed)) }
            controller.resumeRoom()
            // A phone that was in a pocket may have lost the connection without noticing
            controller.networkChanged(changed: false)
            renewSuggestionsIfDue()
            // Liked songs and kept playlists: the run looks at what it may fetch now, and ends at once when nothing
            kickDownloads(waiting: true)
        }
        visible = value
        watchdog?.setVisible(value)
        controller.setUiVisible(value)
        if value {
            emitState()
            emitPosition()
        }
    }

    /// Handles an invitation, `sapoche://join/CODE` or the https link of the server's invitation page, and a setup link,
    /// `sapoche://setup?server=…&key=…`, which another phone shows as a QR code; anything else is ignored. The screen
    /// checks a setup link and asks before using it.
    func onLink(_ url: URL) {
        // `sapoche://sync?k=…` carries the key of a synced library; the screen asks before it joins
        if url.scheme == "sapoche" && (url.host == "setup" || url.host == "sync") {
            let link = url.absoluteString
            if sink != nil { emit(UiJson.setup(link)) } else { pendingSetup = link }
            return
        }
        let own = url.scheme == "sapoche" && url.host == "join"
        let host = URL(string: settings.server)?.host
        let web = url.scheme == "https" && host != nil && url.host == host && url.pathComponents.dropFirst().first == "join"
        guard own || web else { return }
        let code = url.lastPathComponent.trimmingCharacters(in: .whitespaces).uppercased()
        guard Self.inviteCode(code) else { return }
        // The secret of a room with encrypted chat is in the link, after a # (the server never sees it) or in `k`
        if let secret = Self.secretOf(url) { _ = acceptSecret(code, secret) }
        if sink != nil { emit(UiJson.invite(code)) } else { pendingInvite = code }
    }

    /// The secret written in an invitation link: `#k=...`, or `?k=...`.
    private static func secretOf(_ url: URL) -> String? {
        let fragment = (url.fragment ?? "").split(separator: "&").first { $0.hasPrefix("k=") }.map { String($0.dropFirst(2)) }
        return fragment ?? URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "k" }?.value
    }

    /// Keeps the [secret] (as written in an invitation link) for room [room] and lets the chat be read; false when it is not one.
    private func acceptSecret(_ room: String, _ secret: String) -> Bool {
        guard let bytes = ChatCipher.decodeSecret(secret), Self.inviteCode(room.uppercased()) else { return false }
        controller.secrets.save(bytes, for: room)
        controller.roomSecretChanged(room)
        return true
    }

    /// Brings the suggestions up to date when the person opens the app, at most twice an hour and not on a metered
    /// connection: they are shown from what was kept, so there is no hurry and no reason to spend data.
    private func renewSuggestionsIfDue() {
        let now = time.nowMs()
        if lastRenew != 0 && now - lastRenew < Self.renewEveryMs { return }
        if platform.isMetered || platform.calm.value { return }
        lastRenew = now
        let suggestions = suggestions
        scope.launch { _ = try? await suggestions.renew(force: false) }
    }

    // ------------------------------------------------------------------ state stream

    func start(emitInitial: Bool = true, sink: @escaping (String) -> Void) {
        self.sink = sink
        lastState = nil
        lastStructure = nil
        lastQueue = nil
        lastQueued = nil
        if let code = pendingInvite {
            pendingInvite = nil
            emit(UiJson.invite(code))
        }
        if let link = pendingSetup {
            pendingSetup = nil
            emit(UiJson.setup(link))
        }
        if let room = pendingChat {
            pendingChat = nil
            emit(UiJson.openChat(room))
        }
        if pendingRecap {
            pendingRecap = false
            emit(UiJson.openRecap())
        }
        if emitInitial {
            emit(UiJson.calm(platform.calm.value, reduceTransparency: platform.reduceTransparency.value))
            emit(UiJson.output(platform.output.value))
            emit(UiJson.volume(platform.volume.value))
        }
        observing?.cancel()
        let observing = Scope()
        self.observing = observing
        var skipFirstView = !emitInitial
        observing.collect(controller.view) { [weak self] _ in
            if skipFirstView {
                skipFirstView = false
                return
            }
            self?.emitStateIfChanged()
        }
        observing.collect(controller.errors) { [weak self] error in self?.emit(UiJson.error(code: error.code, message: error.message)) }
        observing.collect(controller.notices) { [weak self] notice in self?.emit(UiJson.notice(notice)) }
        // A screen that starts listening is told the pictures that came while nobody looked
        if emitInitial {
            for avatar in controller.picturesSeen() { emit(UiJson.avatar(avatar)) }
        }
        observing.collect(controller.avatars) { [weak self] avatar in
            guard let self, self.visible else { return }
            self.emit(UiJson.avatar(avatar))
        }
        // Like the pictures: the whole chat for a screen that starts listening, then what is new
        if emitInitial, let chat = controller.chatSeen() { emit(UiJson.chat(chat)) }
        observing.collect(controller.chat) { [weak self] chat in
            guard let self, self.visible else { return }
            self.emit(UiJson.chat(chat))
        }
        // A screen that is off still hears them: the ones in the pocket are told when it comes back
        observing.collect(controller.reactions) { [weak self] reaction in
            guard let self else { return }
            if self.visible {
                self.emit(UiJson.reaction(reaction))
            } else {
                self.missedReactions.add(by: reaction.by, e: reaction.e, n: reaction.n)
            }
        }
        observing.collect(controller.sleep.state) { [weak self] state in self?.emit(UiJson.sleep(state)) }
        // Play, pause and seek should show at once instead of at the next tick
        observing.collect(controller.playerChanged) { [weak self] _ in self?.emitPosition() }
        observing.launch { [weak self] in
            // No ticking at all while the screen is off, and none while the song stands still: a pause, a seek or a
            // song that ends is pushed at once by `playerChanged` (with the screen off too, as the state is), and a
            // screen that comes back is told where things are
            while let self {
                if self.visible, self.controller.playerInfo().playing { self.emitPosition() }
                guard await self.time.wait(ms: Self.positionTickMs) else { return }
            }
        }
        if emitInitial {
            emitState()
            emitPosition()
        }
    }

    func stop() {
        sink = nil
        observing?.cancel()
        observing = nil
    }

    private func emit(_ json: String) {
        sink?(json)
    }

    private func emitPosition() {
        guard sink != nil else { return }
        let info = controller.playerInfo()
        emit(UiJson.position(controller.view.value, info))
        // The heights are part of the state, which is sent again when they change
        if pictureInfo(info) != lastPicture { emitState() }
    }

    private var lastPicture = PictureInfo()

    /// What the screen is told of the heights of the picture (see [PictureInfo]).
    private func pictureInfo(_ player: PlayerInfo) -> PictureInfo {
        PictureInfo.of(
            heights: player.videoLevels,
            now: player.videoLevels.isEmpty ? 0 : VideoLevels.nominalHeight(width: player.videoWidth, height: player.videoHeight), asked: videoHeight,
            metered: NetworkState.shared.metered,
            budgetKbps: VideoPicker.budgetKbps(bandwidthKbps: NetworkState.shared.bandwidthKbps, weak: NetworkState.shared.weak)
        )
    }

    /// Drift and speed change every half second and are not part of the state. It goes out with the screen off too (the
    /// other devices of the person show it); a screen that comes back is told again by `setVisible`.
    private func emitStateIfChanged() {
        guard sink != nil else { return }
        var structure = controller.view.value
        structure.snapshot.driftMs = nil
        structure.snapshot.speed = 1
        if structure == lastStructure { return }
        lastStructure = structure
        emitState()
    }

    private var stateGen: Int64 = 0

    nonisolated private static func jsonArrayString(_ items: [[String: Any]]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: items),
              let text = String(data: data, encoding: .utf8) else { return "[]" }
        return text
    }

    private func emitState() {
        guard sink != nil else { return }
        let view = controller.view.value
        let inRoom = view.roomCode != nil
        let queue = inRoom ? view.snapshot.state?.queue ?? [] : view.local.queue
        let queued = inRoom ? Set<String>() : view.local.queued
        let queueChanged = lastQueue == nil || lastQueue != queue || lastQueued != queued
        if queueChanged {
            queueRev += 1
            lastQueue = queue
            lastQueued = queued
        }
        lastPicture = pictureInfo(controller.playerInfo())
        stateGen += 1
        let gen = stateGen
        let trimMs = controller.trimMs
        let video = controller.videoMode
        let vHeight = videoHeight
        let speed = controller.playbackSpeed
        let pic = lastPicture
        let rev = queueRev
        if queueChanged && queue.count >= 100 {
            Task { @MainActor [weak self] in
                let state = await Task.detached {
                    UiJson.state(view, trimMs: trimMs, video: video, videoHeight: vHeight,
                                 playbackSpeed: speed, picture: pic, includeQueue: true, queueRev: rev)
                }.value
                guard let self, self.stateGen == gen, self.sink != nil else { return }
                self.lastState = state
                self.emit(state)
            }
            return
        }
        let state = UiJson.state(view, trimMs: trimMs, video: video, videoHeight: vHeight,
                                 playbackSpeed: speed, picture: pic,
                                 includeQueue: queueChanged, queueRev: rev)
        if !queueChanged && state == lastState { return }
        lastState = state
        emit(state)
    }

    // ------------------------------------------------------------------ commands

    /// The scrobbler a call is for: ListenBrainz unless it says `lastfm`.
    private func scrobbler(_ args: [String: Any]) -> Scrobbler? {
        args["service"] as? String == "lastfm" ? controller.lastFm : controller.scrobbler
    }

    /// What the settings page shows of a service; [result] says how a connect went (`ok`, `invalid`, `pending` or `offline`).
    private func scrobbleMap(_ scrobbler: Scrobbler?, _ result: String? = nil) -> [String: Any] {
        let status = scrobbler?.status() ?? ScrobbleStatus(connected: false, user: nil, nowPlaying: true, pending: 0, reconnect: false)
        var map: [String: Any] = ["connected": status.connected, "nowPlaying": status.nowPlaying, "pending": status.pending, "reconnect": status.reconnect]
        if let user = status.user { map["user"] = user }
        if let result { map["result"] = result }
        return map
    }

    func handle(_ method: String, _ args: [String: Any]) async throws -> Any? {
        func string(_ key: String) -> String { args[key] as? String ?? "" }
        func bool(_ key: String) -> Bool { args[key] as? Bool == true }
        func int(_ key: String) -> Int { JSON(args[key]).int ?? 0 }
        func sourceArg() -> String { (args["source"] as? String) ?? ListenSource.chosen }
        func int64(_ key: String) -> Int64 { JSON(args[key]).int64 ?? 0 }
        func tracks(_ key: String = "tracks") -> [TrackRef] {
            (args[key] as? [Any] ?? []).compactMap { ($0 as? [String: Any]).flatMap(TrackRef.init(map:)) }
        }
        func track(_ map: [String: Any]?) throws -> TrackRef {
            guard let map, let found = TrackRef(map: map) else { throw BridgeError(code: "failed", message: "Not a song") }
            return found
        }

        let previousHint = watchdog?.activeHint
        watchdog?.activeHint = "bridge.\(method)"
        defer { watchdog?.activeHint = previousHint }

        switch method {
        case "profile":
            var profile: [String: Any] = [
                "device": platform.deviceModel, "trimMs": controller.trimMs, "videoHeight": videoHeight,
                "server": settings.server, "autoplay": controller.autoplayOn, "shareTaste": controller.shareTasteOn, "configured": settings.isSet, "key": !settings.key.isEmpty,
                "audioQuality": audioQuality.rawValue, "normalizeVolume": controller.normalizeVolumeOn,
                "crossfadeSeconds": controller.crossfadeSeconds, "autoplayDiscovery": await suggestions.discovery,
                "eqPreset": controller.equalizerPreset, "eqGains": controller.equalizerGains,
            ]
            // Only a name the person chose: the phone's own name would be shown to everybody in the room
            if let name = prefs.string(Self.keyRoomName) { profile["name"] = name }
            if !libraryOpened { profile["libraryLost"] = true }
            return profile
        case "configure":
            // What is left out stays as it was
            var config = settings
            if let server = args["server"] as? String { config.server = ServerConfig.clean(server) }
            if let key = args["key"] as? String { config.key = key.trimmingCharacters(in: .whitespacesAndNewlines) }
            config.save(to: prefs)
            return nil
        case "cacheFolder":
            return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.path
        case "smooth", "updateCheck", "updateAllowInstalls", "setAutoUpdate":
            return nil // the display and updates are the system's business on iOS
        case "updateDownload", "updateInstall":
            return nil
        case "pickOutput":
            platform.pickOutput()
            return nil
        case "setVolume":
            platform.setVolume(Float(JSON(args["level"]).double ?? 1))
            return nil
        case "setLanguage":
            prefs.set(string("code").isEmpty ? "en" : string("code"), for: "language")
            return nil
        case "setAutoplay":
            controller.autoplayOn = bool("on")
            return nil
        case "setAutoplayDiscovery":
            prefs.set(string("level"), for: Self.keyAutoplayDiscovery)
            await suggestions.setDiscovery(string("level"))
            return nil
        case "setShareTaste":
            controller.shareTasteOn = bool("on")
            return nil
        case "setAudioQuality":
            // Songs already kept on disk stay in the stream they were fetched in, so nothing is dropped here
            prefs.set(Int64(AudioQuality(level: JSON(args["level"]).int ?? AudioQuality.max.rawValue).rawValue), for: "audio_quality")
            return nil
        case "setNormalizeVolume":
            controller.normalizeVolumeOn = bool("on")
            return nil
        case "setCrossfade":
            controller.crossfadeSeconds = int("seconds")
            return nil
        case "scrobbleState":
            return scrobbleMap(scrobbler(args))
        case "scrobbleConnect":
            guard let scrobbler = scrobbler(args) else { return scrobbleMap(nil, "offline") }
            return scrobbleMap(scrobbler, "\(await scrobbler.connect(string("token")))")
        case "scrobbleDisconnect":
            let scrobbler = scrobbler(args)
            scrobbler?.disconnect()
            return scrobbleMap(scrobbler)
        case "scrobbleNowPlaying":
            let scrobbler = scrobbler(args)
            scrobbler?.setNowPlaying(args["on"] as? Bool ?? true)
            return scrobbleMap(scrobbler)
        // The token to allow on the page of Last.fm and the address of that page, or why there is none (`unavailable`, `offline`)
        case "lastfmBegin":
            guard let begin = try await controller.lastFmService?.begin() else { return ["result": "unavailable"] }
            if let token = begin.token, let url = begin.url { return ["token": token, "url": url] }
            return ["result": begin.unavailable ? "unavailable" : "offline"]
        case "setEqualizer":
            controller.setEqualizer(preset: string("preset"), gains: (args["gains"] as? [Any] ?? []).map { JSON($0).int ?? 0 })
            return nil
        case "forYou":
            return try await suggestions.forYou().map { $0.toMap() }
        case "discover":
            return try await suggestions.discover().map { $0.toMap() }
        case "tasteProfile":
            let profile = try await suggestions.profile()
            return [
                "artists": profile.artists.map { ["key": $0.key, "label": $0.label, "score": $0.score] as [String: Any] },
                "songs": profile.songs,
                "marks": profile.marks.map { ["kind": $0.kind, "key": $0.key, "label": $0.label, "at": $0.at] as [String: Any] },
                "stats": profile.stats.map { ["source": $0.source, "heard": $0.heard, "skipped": $0.skipped] as [String: Any] },
                "newArtistAim": profile.newArtistAim,
            ] as [String: Any]
        case "tasteMark":
            try await store.setTasteMark(kind: string("kind"), key: string("key"), label: string("label"), on: bool("on"))
            // An artist suggested less no longer has songs lined up, and does not keep playing when autoplay chose it (G4)
            if bool("on"), string("kind") == TasteMarks.quietArtist {
                controller.dislike(TrackRef(videoId: "", title: "", artist: string("key"), thumb: nil, durMs: 0), artist: true, always: false, from: "app")
            }
            return nil
        case "contextMix":
            let mix = try await suggestions.contextMix()
            return ["bucket": mix.bucket, "tracks": mix.tracks.map { $0.toMap() }] as [String: Any]
        case "block":
            // A song is blocked by its video id, an artist by the name of the first artist credited
            if bool("artistOnly") {
                try await store.block(kind: SuggestionFeed.artist, key: Taste.artistKey(string("artist")), label: Taste.artistLabel(string("artist")))
            } else {
                try await store.block(kind: SuggestionFeed.song, key: string("videoId"), label: string("title"))
            }
            // What was lined up for it leaves the queue, and the song playing is skipped when it is blocked (G4)
            controller.dislike(TrackRef(videoId: string("videoId"), title: "", artist: string("artist"), thumb: nil, durMs: 0), artist: bool("artistOnly"), always: true, from: "app")
            return nil
        case "unblock":
            try await store.unblock(kind: string("kind"), key: string("key"))
            return nil
        case "blocked":
            return try await store.blocked().map { ["kind": $0.kind, "key": $0.key, "label": $0.label] as [String: Any] }
        case "refreshSuggestions":
            _ = try await suggestions.renew(force: true)
            return try await suggestions.forYou().map { $0.toMap() }
        case "seedLists":
            return try await suggestions.seedLists().map { ["seed": $0.seed, "tracks": $0.tracks.map { $0.toMap() }] as [String: Any] }
        case "musicTrending":
            return MusicJson.shelves(try await music.trending(language))
        case "musicHome":
            let params = string("params")
            return MusicJson.home(try await music.home(language, params: params.isEmpty ? nil : params))
        case "musicCharts":
            return MusicJson.shelves(try await music.charts())
        case "musicSearch":
            return try await music.search(string("query"), songs: bool("songs")).map(MusicJson.track)
        case "musicNext":
            return MusicJson.next(try await music.watchNext(string("videoId")))
        case "musicViews":
            return try await music.views(string("videoId"))
        case "musicRelated":
            return MusicJson.related(try await music.related(string("videoId")))
        case "musicArtist":
            return MusicJson.artist(try await music.artist(string("id")))
        case "musicSearchPage":
            return MusicJson.searchPage(try await music.searchPage(string("query"), params: args["params"] as? String))
        case "musicSearchMore":
            return MusicJson.searchPage(try await music.searchMore(string("token")))
        case "musicCollection":
            return MusicJson.collection(try await music.collection(string("id")))
        case "musicMore":
            return MusicJson.continuation(try await music.more(string("token")))
        case "lyrics":
            return MusicJson.lyrics(try await music.lyrics(videoId: string("videoId"), title: string("title"), artist: string("artist"),
                                                           durationSec: int64("durMs") / 1000))
        case "warm":
            // Songs likely to be touched soon: their streams are looked up ahead, unless they are on the phone already
            await streams.warm((args["ids"] as? [String] ?? []).filter { !LocalMusic.isLocal($0) && files.file($0) == nil })
            return nil
        case "suggest":
            return await suggest(string("query"))
        case "searchPlaylists":
            return try await searchPlaylists(string("query"))
        case "search":
            return try await search(string("query"), songsOnly: bool("songsOnly"), limit: int("limit"))
        case "lookup":
            return try await lookup(string("text"))
        case "checkServer":
            return await checkServer()
        case "roomInfo":
            return await roomInfo(string("code"))
        case "libraryLiked":
            let store = self.store
            return try await Task.detached {
                let list = try await store.liked().map { $0.track.toMap() }
                return Self.jsonArrayString(list)
            }.value
        case "libraryRecent":
            let store = self.store
            return try await Task.detached {
                let list = try await store.recent().map { $0.track.toMap().merging(["at": $0.at, "plays": $0.plays]) { $1 } }
                return Self.jsonArrayString(list)
            }.value
        case "libraryListens":
            let store = self.store
            let limit = JSON(args["limit"]).int ?? 600
            return try await Task.detached {
                let list = try await store.listens(limit: limit).map { $0.track.toMap().merging(["at": $0.at, "plays": $0.plays]) { $1 } }
                return Self.jsonArrayString(list)
            }.value
        case "localStatus":
            let summary = try await store.localSummary()
            return ["enabled": prefs.bool(Self.keyLocalEnabled, default: true), "access": "granted", "count": summary.count,
                    "missing": summary.missing]
        case "localEnable":
            prefs.set(args["on"] as? Bool != false, for: Self.keyLocalEnabled)
            return nil
        case "localAccess":
            return "granted" // the music is in the folder of the app: nothing to ask the phone for
        case "localScan":
            let folder = musicFolder()
            folder.prepare()
            let scan = await folder.scan()
            if scan.unsupported > 0 { EventLog.w("files", "scan: \(scan.unsupported) files in the music folder are of a kind an iPhone does not play") }
            if scan.files.isEmpty { EventLog.d("files", "scan: the music folder holds no music file") }
            return ["total": try await store.applyLocalScan(scan.files), "unsupported": scan.unsupported]
        case "localTracks":
            return try await store.localSongs().map {
                $0.track.toMap().merging(["album": $0.album, "mime": $0.mime, "size": $0.size, "addedAt": $0.addedAt, "missing": $0.missing]) { $1 }
            }
        case "localCover":
            guard let uri = try await store.localUri(string("videoId")) else { return nil }
            return await platform.musicCover(musicFolder().url(forKey: uri))
        case "localImport":
            let picked = try await platform.pickMusicFiles()
            if picked.isEmpty { return nil }
            let copied = musicFolder().copyIn(picked)
            let skipped = picked.count - copied
            if skipped > 0 { EventLog.w("files", "import: \(copied) of \(picked.count) files copied, \(skipped) could not be (no room, or the file was not readable)") }
            else { EventLog.k("files", "import: \(copied) files copied into the music folder") }
            return copied
        case "libraryLike":
            let on = bool("on")
            let liked = try track(args)
            try await store.setLiked(liked, on)
            if on { controller.liked(liked) }
            if on && autoDownload { kickDownloads(waiting: true) }
            return nil
        case "libraryClearHistory":
            try await store.clearHistory()
            return nil
        case "recapRows":
            let rows = try await store.recapRows(from: int64("from"), to: int64("to"))
            return ["days": rows.days, "hours": rows.hours, "rooms": rows.rooms, "backfill": rows.backfill, "tracks": rows.tracks,
                    "exactSince": rows.exactSince, "recording": rows.recording]
        case "recapClear":
            try await store.recapClear()
            return nil
        case "recapRecording":
            try await store.setRecapRecording(bool("on"))
            return nil
        case "downloads":
            return try await store.downloads().map { $0.track.toMap().merging(["state": $0.state, "bytes": $0.bytes]) { $1 } }
        case "download":
            // Songs the person asked for go on any network, but mobile data is asked about first
            if platform.isMetered && !bool("allowMetered") { return "metered" }
            try await store.requestDownloads(tracks())
            kickDownloads(waiting: false)
            return "queued"
        case "downloadRemove":
            let videoId = string("videoId")
            try await store.removeDownload(videoId)
            files.removeDownload(videoId)
            return nil
        case "downloadCancel":
            // Only a song asked for is dropped: one fetched for the liked songs saved by themselves goes on
            let active = try await store.downloads().first { $0.track.videoId == lastDownloads.active && $0.state == LibraryStore.queued }
            // The run is over before the list is touched, so that it does not write a song to a list that no longer has it
            drainAgain.remove(false)
            if let run = draining[false] {
                run.cancel()
                await run.join()
            }
            try await store.cancelQueuedDownloads()
            if let active { files.removeDownload(active.track.videoId) }
            return nil
        case "downloadClear":
            try await store.clearDownloads()
            files.clearDownloads()
            return nil
        case "storage":
            let done = try await store.downloads().filter { $0.state == LibraryStore.done }.count
            // Each file of the folders is looked at: not on the main thread, where Flutter draws
            let files = files
            let (playBytes, downloadBytes) = await Task.detached { (files.playBytes(), files.downloadBytes()) }.value
            return [
                "playBytes": playBytes, "playLimitMb": Int(prefs.int64(Self.keyCacheLimit) ?? Self.defaultCacheMb),
                "downloadBytes": downloadBytes, "downloadCount": done, "autoDownload": autoDownload,
                "offlineCellular": offlineCellular,
            ] as [String: Any]
        case "notifications":
            return await noticeInfo()
        case "setNotifications":
            if bool("on") {
                notices.enabled = await platform.askForNotices()
            } else {
                notices.enabled = false
                platform.clearNotices()
            }
            return await noticeInfo()
        case "recapReminder":
            // At a time, or nothing (the screen sends none to take it back); the leave is asked for only from a touch
            let at: Date? = JSON(args["at"]).int64.map { Date(timeIntervalSince1970: Double($0) / 1000) }
            if bool("ask"), await platform.noticePermission() == "undecided" { _ = await platform.askForNotices() }
            platform.planRecapNotice(at: at, title: string("title"), body: string("body"))
            return await platform.noticePermission()
        case "recapVideo":
            guard let engine = recapVideo else { throw BridgeError(code: "video_failed", message: "This phone cannot make the video") }
            let frames = (args["frames"] as? [Any] ?? []).compactMap { $0 as? Data }
            let made = try await engine.make(frames: frames, holdMs: int64("holdMs"), videoId: args["videoId"] as? String, startMs: int64("startMs"))
            return ["path": made.path, "durMs": made.durMs, "music": made.music] as [String: Any]
        case "recapVideoCancel":
            recapVideo?.cancel()
            return nil
        case "previewPlay":
            return preview?.start(videoId: string("videoId"), startMs: int64("startMs")) ?? false
        case "previewStop":
            preview?.stop()
            return nil
        case "setNotificationPreview":
            notices.preview = bool("on")
            return nil
        case "muteRoomNotifications":
            notices.mute(string("code").uppercased(), until: args["until"] == nil || args["until"] is NSNull ? nil : int64("until"))
            return nil
        case "clearPlayCache":
            files.clearPlay()
            return nil
        case "setCacheLimit":
            let mb = int64("mb") > 0 ? int64("mb") : Self.defaultCacheMb
            prefs.set(mb, for: Self.keyCacheLimit)
            files.setPlayLimit(mb * 1024 * 1024)
            return nil
        case "setAutoDownload":
            prefs.set(bool("on"), for: Self.keyAutoDownload)
            // A run that fetches liked songs stops; it starts again for kept playlists if there are any
            if !bool("on") { await stopWaitingRun() }
            kickDownloads(waiting: true)
            return nil
        case "setOfflineCellular":
            prefs.set(bool("on"), for: Self.keyOfflineCellular)
            // A run on mobile data that is no longer allowed stops
            if !bool("on") { await stopWaitingRun() }
            kickDownloads(waiting: true)
            return nil
        case "playlistOffline", "folderOffline":
            let on = bool("on")
            let dropped = method == "playlistOffline"
                ? try await store.setPlaylistOffline(int64("id"), on, remove: bool("remove"), keepLiked: autoDownload)
                : try await store.setFolderOffline(int64("id"), on, remove: bool("remove"), keepLiked: autoDownload)
            for videoId in dropped { files.removeDownload(videoId) }
            if on { kickDownloads(waiting: true) }
            return nil
        case "offlineRemovable":
            return try await store.offlineRemovable(playlistId: JSON(args["playlistId"]).int64, folderId: JSON(args["folderId"]).int64,
                                                    keepLiked: autoDownload)
        case "playlists":
            return try await store.playlists().map {
                ["id": $0.id, "name": $0.name, "count": $0.count, "thumbs": $0.thumbs, "updatedAt": $0.updatedAt,
                 "folderId": $0.folderId.map { $0 as Any } ?? NSNull(), "offline": $0.offline] as [String: Any]
            }
        case "folders":
            return try await store.folders().map {
                ["id": $0.id, "name": $0.name, "updatedAt": $0.updatedAt, "offline": $0.offline] as [String: Any]
            }
        case "folderCreate":
            return try await store.createFolder(string("name"))
        case "folderRename":
            try await store.renameFolder(int64("id"), string("name"))
            return nil
        case "folderDelete":
            try await store.deleteFolder(int64("id"))
            return nil
        case "playlistFolder":
            try await store.setPlaylistFolder(int64("id"), JSON(args["folderId"]).int64)
            kickDownloads(waiting: true)
            return nil
        case "playlistTracks":
            return try await store.playlistTracks(int64("id")).map { $0.toMap() }
        case "playlistCreate":
            return try await store.createPlaylist(string("name"), tracks())
        case "playlistRename":
            try await store.renamePlaylist(int64("id"), string("name"))
            return nil
        case "playlistDelete":
            try await store.deletePlaylist(int64("id"))
            return nil
        case "playlistAdd":
            let added = try await store.addToPlaylist(int64("id"), tracks())
            if added > 0 { kickDownloads(waiting: true) }
            return added
        case "playlistRemove":
            try await store.removeFromPlaylist(int64("id"), string("videoId"))
            return nil
        case "playlistMove":
            try await store.movePlaylistItem(int64("id"), string("videoId"), toIndex: int("to"))
            return nil
        case "backupExport":
            return try await exportBackup(recap: args["recap"] as? String)
        case "backupImport":
            return try await importBackup()
        case "pickTextFile":
            guard let text = try await platform.importFile() else { return nil }
            return ["name": "", "text": text]
        case "playContextRadio":
            let list = tracks()
            if list.isEmpty { return nil }
            let more = try await suggestions.contextRadio(list, count: 20)
            if !more.isEmpty {
                controller.local.playList(more, start: 0)
            }
            return nil
        case "autoplayContext":
            let snap = controller.local.snapshot.value
            if snap.queue.indices.contains(snap.index) { await suggestions.warmContext(snap.queue[snap.index].videoId) }
            return await suggestions.contextInfo()
        case "prepareAutoplay":
            return await controller.prepareAutoplay()
        case "filterAutoplay":
            let playlistId = string("playlistId")
            let params = args["params"] as? String
            let label = string("label")
            let snap = controller.local.snapshot.value
            let exclude = Set(snap.queue.prefix(snap.index + 1).map(\.videoId))
            let fetched: [TrackRef]
            if playlistId.isEmpty {
                guard let trail = Queues.carryOn(Array(snap.queue.prefix(snap.index + 1))) else { return nil }
                let ctx = Queues.contextTracks(Array(snap.queue.prefix(snap.index + 1)), isQueued: { snap.queued.contains($0.id) })
                fetched = try await suggestions.carryOn(trail.anchor, played: trail.played, exclude: exclude, count: 5, contextTracks: ctx)
            } else {
                // The chip's songs follow the last song that is not autoplay's: its artist does not open them (G7)
                fetched = try await suggestions.filterByChip(playlistId, params: params, label: label, anchor: controller.autoplayAnchor(), exclude: exclude, count: 5,
                                                             previousArtist: snap.queue.last(where: { !$0.auto })?.artist)
            }
            // The radio can take long on a slow network and the music goes on meanwhile: what is ahead, and what is
            // already played, is read again now, or the song that has since started would be taken out from under the ear
            let now = controller.local.snapshot.value
            let played = Set(now.queue.prefix(now.index + 1).map(\.videoId))
            let more = fetched.filter { !played.contains($0.videoId) }
            if !more.isEmpty {
                for item in now.queue.dropFirst(now.index + 1) where item.auto { controller.local.remove(item.id) }
                controller.local.add(more, next: false, queued: false, auto: true)
            }
            return nil
        case "librarySnapshot":
            // The whole library as JSON, at every sync: not on the main thread, where Flutter draws
            let snapshot = try await store.snapshot()
            return await Task.detached { LibraryBackup.snapshotJson(snapshot) }.value
        case "libraryMerge":
            let backup: LibraryStore.Backup
            let json = string("json")
            do {
                backup = try await Task.detached { try LibraryBackup.fromJson(json) }.value
            } catch {
                throw BridgeError(code: "failed", message: error.localizedDescription)
            }
            let restored = try await store.restore(backup)
            // Liked songs
            if restored.liked > 0 { kickDownloads(waiting: true) }
            return nil
        // The key the server asks for goes to the sync, which sends it with its calls; it is not shown or logged
        case "serverKey":
            return settings.key
        case "syncKey":
            return controller.secrets.secret(for: Self.syncKeyAccount).flatMap { $0.isEmpty ? nil : String(data: $0, encoding: .utf8) }
        case "setSyncKey":
            // The Keychain store of the room secrets holds it too (under an account no room code can be); empty is none
            controller.secrets.save(Data((args["code"] as? String ?? "").utf8), for: Self.syncKeyAccount)
            return nil
        case "accountSession":
            // The session of the account (docs/PROTOCOL.md 5p): Dart signs in and keeps it here; the room connection sends it in `join`
            return controller.secrets.secret(for: GroupController.accountSessionAccount).flatMap { $0.isEmpty ? nil : String(data: $0, encoding: .utf8) }
        case "setAccountSession":
            controller.secrets.save(Data((args["session"] as? String ?? "").utf8), for: GroupController.accountSessionAccount)
            return nil
        case "share":
            platform.share(string("text"))
            return nil
        case "log":
            return await Task.detached { EventLog.shared.lines() }.value
        case "logInfo":
            return await platform.logInfo() + ["autoplay discovery: \(await suggestions.discovery)"]
        case "logMark":
            let note = string("note").trimmingCharacters(in: .whitespacesAndNewlines)
            EventLog.k("mark", "the person marked this moment" + (note.isEmpty ? "" : ": \(note)"))
            return nil
        case "logClear":
            EventLog.shared.clear()
            return nil
        case "note":
            // An error of the Dart side (ErrorLog) is an error line; the rest are the Dart side's own notes, under their tag
            let line = string("line")
            let tag = (args["tag"] as? String) ?? "ui"
            let level = (args["level"] as? String).flatMap(\.first).flatMap(LogLevel.init(rawValue:))
            if tag == "ui", line.hasPrefix("error: ") { EventLog.e("error", String(line.dropFirst(7))) } else { EventLog.shared.add(level, tag, line) }
            return nil
        default:
            break
        }

        switch method {
        case "createRoom":
            let code = try await createRoom()
            controller.join(code: code, name: string("name"), create: true)
            return code
        case "join":
            guard settings.isSet else { throw BridgeError(code: "not_configured", message: "Set the server first") }
            controller.join(code: string("code").trimmingCharacters(in: .whitespaces).uppercased(), name: string("name"), create: false)
        case "leave":
            controller.leave()
        case "sleep":
            switch string("mode") {
            case "time": controller.sleep.startIn(minutes: int("minutes"))
            case "song": controller.sleep.startAtSongEnd()
            default: controller.sleep.cancel()
            }
        case "setAvatar":
            controller.setAvatar(args["data"] as? String)
        case "rename":
            controller.rename(string("name").trimmingCharacters(in: .whitespacesAndNewlines))
        case "setTrim":
            controller.setTrim(int64("ms"))
            // The trim is part of the state the UI shows, but the room itself did not change
            lastState = nil
            emitState()
        case "videoMode":
            controller.setVideoMode(bool("on"))
            // The mode is part of the state the UI shows, but the room itself did not change
            lastState = nil
            emitState()
        case "videoVisible":
            controller.setVideoVisible(bool("visible"))
        case "videoSurface":
            do {
                return try controller.videoSurface()
            } catch {
                throw BridgeError(code: "unavailable", message: error.localizedDescription)
            }
        case "videoQuality":
            prefs.set(int64("height") > 0 ? int64("height") : 720, for: "video_height")
            // The song that plays goes to the new height, with its sound going on
            controller.videoQualityChanged()
            lastState = nil
            emitState()
        case "playbackSpeed":
            controller.setPlaybackSpeed(Float(JSON(args["speed"]).double ?? 1))
            lastState = nil
            emitState()
        case "videoWatching":
            controller.setVideoWatching(bool("on"), width: int("width"), height: int("height"))
        case "screenKept":
            controller.setScreenKept(bool("on"))
        case "pipSupported":
            return controller.pictureInPictureSupported()
        case "pipEnter":
            controller.startPictureInPicture()
        case "solo":
            try requireRoom()
            if bool("on") { controller.goSolo() } else { controller.rejoin() }
        case "keepPlaying":
            try requireRoom()
            controller.keepPlaying()
        case "kick":
            try requireRoom()
            controller.requestKick(string("id"))
        case "roomName":
            try requireRoom()
            controller.requestRoomName(string("name"))
        case "roomTheme":
            try requireRoom()
            controller.requestRoomTheme(string("theme"), bg: string("bg").isEmpty ? nil : string("bg"))
        case "roomSettings":
            try requireRoom()
            controller.requestRoomSettings(string("guestControl"))
        case "roomAutoplay":
            try requireRoom()
            controller.requestRoomAutoplay(bool("on"))
        case "roomWaitWeak":
            try requireRoom()
            controller.requestRoomWaitWeak(bool("on"))
        case "sendChat":
            try requireRoom()
            // What the message answers, as the screen shows it: a sealed room seals it with the words
            var quote: ChatQuote?
            if let q = args["quote"] as? [String: Any], let id = (q["id"] as? NSNumber)?.int64Value, let by = q["by"] as? String,
               let name = q["name"] as? String, let text = q["text"] as? String {
                quote = ChatQuote(id: id, by: by, name: name, text: text)
            }
            // What the message carries besides words, as JSON: native only passes it on, or seals it
            let extra = (args["extra"] as? String).flatMap { JSON.parse($0)?.object }
            return controller.sendChat(string("text"), cid: string("cid"), reply: args["reply"] == nil ? nil : int64("reply"), quote: quote, extra: extra)
        case "mediaTickets":
            try requireRoom()
            return await controller.mediaTickets(sizes: (args["sizes"] as? [Any] ?? []).compactMap { JSON($0).int64 })
        case "uploadMedia":
            guard let bytes = args["bytes"] as? Data else { return false }
            return await uploadMedia(url: string("url"), token: string("token"), bytes: bytes)
        case "downloadMedia":
            return await downloadMedia(room: string("room"), m: string("m"))
        case "prepareVideo":
            let made = try await platform.prepareVideo(path: string("path"), maxBytes: Int(int64("maxBytes")), mirror: bool("mirror"))
            return ["path": made.path, "w": made.w, "h": made.h, "durMs": made.durMs, "poster": made.poster] as [String: Any]
        case "clipboardHasPhotos":
            return platform.clipboardHasPhotos
        case "clipboardPhotos":
            return platform.clipboardPhotos().map { ["name": $0.name, "bytes": $0.bytes] as [String: Any] }
        case "enableEncryption":
            try requireRoom()
            return controller.enableEncryption()
        case "roomSecret":
            try requireRoom()
            return controller.roomSecret()
        case "setRoomSecret":
            return acceptSecret(string("room"), string("secret"))
        case "reactChat":
            try requireRoom()
            controller.reactToChat(int64("id"), args["e"] as? String)
        case "loadOlderChat":
            try requireRoom()
            return controller.loadOlderChat(before: int64("before"))
        case "readChat":
            try requireRoom()
            controller.readChat(upTo: int64("upTo"))
        case "react":
            try requireRoom()
            controller.react(string("e"), n: args["n"] == nil ? 1 : int("n"))
        case "play": controller.requestPlay()
        case "pause": controller.requestPause()
        case "next": controller.requestNext()
        case "prev": controller.requestPrev()
        case "seek": controller.requestSeek(int64("ms"))
        case "jump": controller.requestJump(string("id"))
        case "clear": controller.requestClearQueue()
        case "clearQueued": controller.requestClearQueued()
        case "shuffle": controller.requestShuffle()
        case "setShuffle":
            if bool("on") && bool("smart") {
                await controller.requestSmartShuffle { try await self.suggestions.contextRadio($0, count: $1) }
            } else {
                controller.requestShuffleMode(bool("on"))
            }
        case "radio": controller.requestRadio(string("videoId"))
        case "repeat": controller.requestRepeat(string("mode"))
        case "addMany": controller.requestAddMany(tracks(), playNext: bool("next"), source: sourceArg(), queued: args["queued"] as? Bool ?? true)
        case "playList": controller.requestPlayList(tracks(), start: int("start"), label: args["label"] as? String, source: sourceArg())
        case "queueExport": return controller.exportQueueJson()
        case "queueImport": return controller.importQueueJson(string("json"), play: bool("play"))
        case "swap": controller.requestSwap(string("id"), try track(args["track"] as? [String: Any]))
        case "remove": controller.requestRemove(string("id"))
        case "move": controller.requestMove(string("id"), int("to"), queued: args["queued"] as? Bool)
        case "add": controller.requestAddMany([try track(args)], playNext: bool("next"), source: sourceArg())
        default:
            throw BridgeError(code: "failed", message: "Unknown command \(method)")
        }
        return nil
    }

    private func requireRoom() throws {
        if !controller.isActive { throw GroupController.NoRoom() }
    }

    // ------------------------------------------------------------------ rooms

    /// What the calls that make or look at a room carry: the key, and the session of the account where there is one (docs/PROTOCOL.md 5p).
    private func roomHeaders(_ config: ServerConfig) -> [String: String] {
        var headers = config.authHeaders
        if let data = controller.secrets.secret(for: GroupController.accountSessionAccount), let session = String(data: data, encoding: .utf8), !session.isEmpty {
            headers["X-Sapoche-Session"] = session
        }
        return headers
    }

    /// What the server says about a room before joining it; nil when it cannot be reached.
    private func roomInfo(_ code: String) async -> [String: Any]? {
        let clean = code.trimmingCharacters(in: .whitespaces).uppercased()
        let config = settings
        guard Self.inviteCode(clean), config.isSet, let url = URL(string: "\(config.server)/room/\(clean)/info") else { return nil }
        var request = URLRequest(url: url)
        roomHeaders(config).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        guard let reply = try? await http.send(request), (200..<300).contains(reply.status), let json = JSON.parse(data: reply.data) else { return nil }
        return [
            "exists": json.at("exists").bool ?? false, "name": json.at("name").string ?? NSNull(), "members": json.at("members").int ?? 0,
            "playing": json.at("playing").bool ?? false, "title": json.at("title").string ?? NSNull(),
            "who": json.at("who").array.compactMap { $0.string },
        ]
    }

    /// Puts [bytes] at [url] (a path the room gave with its ticket) using the ticket's [token]; false if the server did not take them.
    private func uploadMedia(url: String, token: String, bytes: Data) async -> Bool {
        let config = settings
        // Only the path of a ticket: this must not be a way to send the key of the group to another address
        guard url.hasPrefix("/media/"), config.isSet, let address = URL(string: "\(config.server)\(url)&token=\(token)") else { return false }
        var request = URLRequest(url: address)
        request.httpMethod = "PUT"
        request.httpBody = bytes
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        config.authHeaders.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        guard let reply = try? await http.send(request) else { return false }
        return (200..<300).contains(reply.status)
    }

    /// The file [m] of room [room]; nil when there is none or it cannot be fetched.
    private func downloadMedia(room: String, m: String) async -> Data? {
        let code = room.trimmingCharacters(in: .whitespaces).uppercased()
        let config = settings
        guard Self.inviteCode(code), Self.mediaId(m), config.isSet, let address = URL(string: "\(config.server)/media/\(code)/\(m)") else { return nil }
        var request = URLRequest(url: address)
        config.authHeaders.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        guard let reply = try? await http.send(request), (200..<300).contains(reply.status) else { return nil }
        return reply.data
    }

    /// What the id of a file looks like: 16 random bytes as base64url.
    private static func mediaId(_ text: String) -> Bool {
        text.count == 22 && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    /// Whether the server answers, which protocol it speaks and whether it takes the key; nothing it is asked changes anything.
    private func checkServer() async -> [String: Any] {
        let config = settings
        guard config.isSet, let health = URL(string: "\(config.server)/health"), let rooms = URL(string: "\(config.server)/rooms"),
              let reply = try? await http.send(URLRequest(url: health)), (200..<300).contains(reply.status) else {
            return ["reachable": false]
        }
        var result: [String: Any] = ["reachable": true]
        if let protocolVersion = JSON.parse(data: reply.data)?.at("protocol").int { result["protocol"] = protocolVersion }
        // The call that makes a room only draws a code, and is what asks for the key
        var request = URLRequest(url: rooms)
        request.httpMethod = "POST"
        request.httpBody = Data()
        roomHeaders(config).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        if let key = try? await http.send(request) {
            if key.status == 401 { result["keyAccepted"] = false } else if (200..<300).contains(key.status) { result["keyAccepted"] = true }
        }
        return result
    }

    private func createRoom() async throws -> String {
        let config = settings
        guard config.isSet, let url = URL(string: "\(config.server)/rooms") else {
            throw BridgeError(code: "not_configured", message: "Set the server first")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = Data()
        roomHeaders(config).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        let reply = try await http.send(request)
        guard (200..<300).contains(reply.status) else {
            switch reply.status {
            case 401: throw BridgeError(code: "key_refused", message: "The server turned the key down")
            case 429: throw BridgeError(code: "server_busy", message: "The server asked to wait a minute")
            // The server asks for a session (docs/PROTOCOL.md 5p): the person is told to sign in
            case 403: throw BridgeError(code: "login_needed", message: "Sign in to be in a room")
            default: throw BridgeError(code: "failed", message: "The server answered \(reply.status)")
            }
        }
        guard let code = JSON.parse(data: reply.data)?.at("code").string else { throw BridgeError(code: "failed", message: "The server gave no room code") }
        return code
    }

    // ------------------------------------------------------------------ search

    private func search(_ query: String, songsOnly: Bool, limit: Int) async throws -> [[String: Any]] {
        if query.trimmingCharacters(in: .whitespaces).isEmpty { return [] }
        return try await resolver.search(query.trimmingCharacters(in: .whitespaces), limit: limit > 0 ? limit : Self.searchLimit, songsOnly: songsOnly).map { $0.toMap() }
    }

    /// Completions of a half-typed search; empty when YouTube cannot be reached, since they are only a help.
    private func suggest(_ query: String) async -> [String] {
        if query.trimmingCharacters(in: .whitespaces).isEmpty { return [] }
        let found = try? await resolver.suggest(query.trimmingCharacters(in: .whitespaces))
        return Array((found ?? []).prefix(Self.suggestionLimit))
    }

    private func searchPlaylists(_ query: String) async throws -> [[String: Any]] {
        if query.trimmingCharacters(in: .whitespaces).isEmpty { return [] }
        return try await resolver.searchPlaylists(query.trimmingCharacters(in: .whitespaces), limit: Self.searchLimit).map {
            ["id": $0.id, "title": $0.title, "uploader": $0.uploader, "thumb": $0.thumbUrl ?? NSNull(), "count": $0.songCount] as [String: Any]
        }
    }

    /// Turns pasted text into tracks: a playlist link gives its songs, a video link (or a bare video id) gives one song,
    /// anything else gives nil.
    private func lookup(_ text: String) async throws -> [String: Any]? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = YoutubeLinks.playlistId(trimmed) {
            let playlist = try await resolver.playlist(id, limit: Self.playlistLimit)
            return ["title": playlist.title, "tracks": playlist.tracks.map { $0.toMap() }]
        }
        guard let id = YoutubeLinks.videoId(trimmed) else { return nil }
        return ["title": NSNull(), "tracks": [try await withSongCover(id).toMap()]]
    }

    private static let songCoverMs: Int64 = 4_000

    /// The video [id] with the square cover YouTube Music has when it is a song: YouTube's own is a wide picture with the
    /// cover small in its middle, a blur in the full player. Asked for beside the name, so that it seldom costs any time.
    private func withSongCover(_ id: String) async throws -> TrackInfo {
        let music = music
        let time = time
        async let asked: String? = {
            do {
                return try await withTimeout(ms: Self.songCoverMs, time: time) { try await music.songCover(id) }
            } catch {
                EventLog.w("resolve", "\(id) has the cover YouTube gives it, as YouTube Music failed: \(type(of: error))")
                return nil
            }
        }()
        let track = try await streams.track(id)
        guard let cover = await asked else { return track }
        return TrackInfo(videoId: track.videoId, title: track.title, artist: track.artist, thumbUrl: cover, durationSec: track.durationSec)
    }

    // ------------------------------------------------------------------ downloads

    /// Works through the songs on the list, in the background of the app when it has to be. Asking while a run is going
    /// on makes it look again at the end, so what was added meanwhile is not left behind. A run that only waits to try
    /// its failed songs again is not one going on: for songs the person asks for it is ended and a new run starts at once,
    /// instead of leaving the person to look at "Download failed" for the minutes the delay takes.
    private func kickDownloads(waiting: Bool) {
        if draining[waiting]?.isActive == true {
            if waiting || !backingOff.contains(waiting) {
                drainAgain.insert(waiting)
                return
            }
            backingOff.remove(waiting)
            draining[waiting]?.cancel()
        }
        let downloader = downloader
        let store = store
        let platform = platform
        draining[waiting] = scope.launch { [weak self] in
            var tries = 0
            while let self {
                // Songs saved by themselves: not while the phone is warm, they can wait. Liked songs not on mobile data, the
                // songs of kept playlists on it only when the person allowed it; a run on mobile data takes only the latter
                var keptOnly = false
                if waiting {
                    let metered = self.platform.isMetered
                    let liked = self.autoDownload && !metered
                    var kept = false
                    if !metered || self.offlineCellular { kept = try await store.hasOffline() }
                    if self.platform.calm.value || !(liked || kept) { return }
                    if liked { try await store.requestDownloads(try await store.likedToDownload(), waiting: true) }
                    if kept { try await store.requestDownloads(try await store.offlineToDownload(), waiting: true) }
                    keptOnly = !liked
                }
                var result = Downloader.Result(done: 0, retryLater: false)
                self.quietRun = waiting
                await platform.whileInBackground(timeUp: { [weak self] in
                    Task { @MainActor in self?.downloadsTimeUp() }
                }) {
                    result = (try? await downloader.drain(waiting: waiting, keptOnly: keptOnly)) ?? result
                }
                EventLog.d("download", "run done: \(result.done) songs\(result.retryLater ? ", some to try again" : "")")
                // Stopped by the person: the run must not start again by itself
                if Task.isCancelled { return }
                if self.drainAgain.remove(waiting) != nil { continue }
                if result.retryLater && tries < Self.downloadRetries {
                    self.backingOff.insert(waiting)
                    guard await self.time.wait(ms: Self.downloadRetryMs << Int64(tries)) else { return }
                    self.backingOff.remove(waiting)
                    tries += 1
                    continue
                }
                return
            }
        }
    }

    /// Ends the run of songs saved by themselves, for a change of what it may fetch; kicking it again starts it by the new rules.
    private func stopWaitingRun() async {
        drainAgain.remove(true)
        guard let run = draining[true] else { return }
        run.cancel()
        await run.join()
    }

    private func downloadsTimeUp() {
        if lastDownloads.active != nil { showDownloadActivity(lastDownloads, timeUp: true) }
    }

    // ------------------------------------------------------------------ backup

    /// The folder with the music on this phone, and how to read what is in it.
    private func musicFolder() -> MusicFolder {
        MusicFolder(root: platform.musicFolder, readTags: { [platform] url in await platform.musicTags(url) })
    }

    private func exportBackup(recap: String?) async throws -> [String: Any]? {
        var backup = try await store.backup()
        backup.recap = recap
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let text = LibraryBackup.toJson(backup, at: now)
        let day = DateFormatter()
        day.dateFormat = "yyyy-MM-dd"
        day.locale = Locale(identifier: "en_US_POSIX")
        guard try await platform.exportFile(name: "sapoche-library-\(day.string(from: Date())).json", contents: text) else { return nil }
        EventLog.k("library", "backup carries \(backup.skips.count) skips, \(backup.listens.filter { $0.source != nil }.count) listens with source")
        return ["liked": backup.liked.count, "playlists": backup.playlists.count, "listens": backup.listens.count, "local": backup.skippedLocal]
    }

    private func importBackup() async throws -> [String: Any]? {
        guard let text = try await platform.importFile() else { return nil }
        if text.utf8.count > Self.maxBackupBytes { throw BridgeError(code: "failed", message: "Too big to be a Sapoche backup") }
        let backup: LibraryStore.Backup
        do {
            backup = try LibraryBackup.fromJson(text)
        } catch {
            throw BridgeError(code: "failed", message: error.localizedDescription)
        }
        EventLog.k("library", "backup carries \(backup.skips.count) skips, \(backup.listens.filter { $0.source != nil }.count) listens with source")
        let restored = try await store.restore(backup)
        // Liked songs, and songs added to kept playlists
        kickDownloads(waiting: true)
        // Downloads the file listed are asked for the plain way, but not on mobile data: they wait on the page of downloads
        if restored.downloads > 0 && !platform.isMetered { kickDownloads(waiting: false) }
        var counts: [String: Any] = ["liked": restored.liked, "playlists": restored.playlists, "listens": restored.listens]
        if let recap = backup.recap { counts["recap"] = recap }
        return counts
    }

    // ------------------------------------------------------------------ helpers

    static func inviteCode(_ text: String) -> Bool {
        text.count == 6 && text.allSatisfy { $0.isASCII && ($0.isUppercase || $0.isNumber) }
    }

    /// Where the sync key lives in the store of secrets: not a room code (those are six characters).
    private static let syncKeyAccount = "SAPOCHE-SYNC-KEY"

    private static let keyAutoDownload = "auto_download"
    private static let keyOfflineCellular = "offline_cellular"
    private static let keyLocalEnabled = "local_enabled"
    private static let keyCacheLimit = "cache_limit_mb"
    private static let keyRoomName = "room_name"
    static let keyAutoplayDiscovery = "autoplay_discovery"
    private static let defaultCacheMb: Int64 = 256

    private static let positionTickMs: Int64 = 1000
    private static let searchLimit = 20
    private static let suggestionLimit = 6
    private static let playlistLimit = 500
    private static let renewEveryMs: Int64 = 30 * 60_000
    private static let downloadRetries = 3
    private static let downloadRetryMs: Int64 = 60_000
    private static let maxBackupBytes = 16 * 1024 * 1024
}

extension TrackInfo {
    fileprivate func toMap() -> [String: Any] {
        ["videoId": videoId, "title": title, "artist": artist, "thumb": thumbUrl ?? NSNull(), "durMs": durationSec * 1000]
    }
}
