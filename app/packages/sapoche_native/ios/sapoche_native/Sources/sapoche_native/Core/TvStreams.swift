import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A script that did not do what it was run for.
struct ScriptFailure: Error, LocalizedError {
    let message: String

    var errorDescription: String? { message }
}

/// Runs scripts with [evaluate], which gives the last value of them as text, and does not wait for them for ever.
final class ScriptThread: @unchecked Sendable {
    /// Taking YouTube's player apart is work of seconds, and of several times that on an old phone with its screen off: a
    /// script that takes longer than this does not end.
    static let limitSeconds: TimeInterval = 60
    /// The solver walks through a script of 3 MB by calling itself. The 512 KB of an ordinary thread were enough when it was
    /// measured, but not by much that anybody knows.
    private static let stackBytes = 8 * 1024 * 1024

    private let limit: TimeInterval
    private let evaluate: @Sendable ([String]) throws -> String
    private let lock = NSLock()
    private var runs = 0
    private var waiting: [Int: CheckedContinuation<String, Error>] = [:]
    /// Scripts that went on after nobody waited for them any more. Nothing stops one, so no other is started beside it.
    private var late = 0

    init(limit: TimeInterval = ScriptThread.limitSeconds, evaluate: @escaping @Sendable ([String]) throws -> String) {
        self.limit = limit
        self.evaluate = evaluate
    }

    /// Evaluates [scripts] in order in a context of their own and gives back the last value as text.
    @Sendable func run(_ scripts: [String]) async throws -> String {
        guard lock.withLock({ late == 0 }) else { throw ScriptFailure(message: "an earlier script has not ended") }
        return try await withCheckedThrowingContinuation { continuation in
            let number = lock.withLock { () -> Int in
                runs += 1
                waiting[runs] = continuation
                return runs
            }
            let thread = Thread { [self] in finish(number, Result { try evaluate(scripts) }, late: -1) }
            thread.stackSize = Self.stackBytes
            thread.qualityOfService = .userInitiated
            thread.start()
            DispatchQueue.global().asyncAfter(deadline: .now() + limit) { [self] in
                finish(number, .failure(ScriptFailure(message: "a script did not end in \(Int(limit)) seconds")), late: 1)
            }
        }
    }

    /// Gives [answer] to whoever waits for the run with [number], if nobody has yet: the script and the clock each come here.
    private func finish(_ number: Int, _ answer: Result<String, Error>, late change: Int) {
        lock.lock()
        let caller = waiting.removeValue(forKey: number)
        // The clock came first and the script is still going, or the script has come to its end after all
        if (caller != nil) == (change > 0) { late += change }
        lock.unlock()
        caller?.resume(with: answer)
    }
}

/// The streams YouTube gives to televisions: the way out when it turns down the clients of `YouTubeResolver`. This one needs
/// no account and no token either, but its addresses come locked, and the key is in the player that YouTube's page for
/// televisions loads. yt-dlp's solver (`assets/solver.js`, packed by `app/tool/solver.py`) takes that player apart, which is
/// work of seconds; what is left of it is kept on the disk and used for weeks.
///
/// A television shows an ad first, and for the first half of it (some three seconds) the addresses are refused. A song
/// asked for this way starts that much later, unless it was looked up ahead.
actor TvStreams {
    private static let site = "https://www.youtube.com"

    private let http: HTTPClient
    private let music: MusicSource
    private let fetcher: FileFetcher
    private let region: String
    private let run: @Sendable ([String]) async throws -> String
    private let solver: @Sendable () throws -> String
    private let kept: URL
    private let now: @Sendable () -> Date
    private let pause: @Sendable (Int64) async throws -> Void

    /// [run] evaluates scripts (see [ScriptThread]), [solver] reads the solver's, and [kept] is the file for a player made ready.
    init(http: HTTPClient, music: MusicSource, fetcher: FileFetcher, region: String, run: @escaping @Sendable ([String]) async throws -> String,
         solver: @escaping @Sendable () throws -> String, kept: URL, now: @escaping @Sendable () -> Date = { Date() },
         pause: @escaping @Sendable (Int64) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0) * 1_000_000) }) {
        self.http = http
        self.music = music
        self.fetcher = fetcher
        self.region = region
        self.run = run
        self.solver = solver
        self.kept = kept
        self.now = now
        self.pause = pause
    }

    func resolve(_ videoId: String) async throws -> Resolved {
        let began = Mono.nowMs()
        let page = try await openPage()
        var player = try await player(of: page)
        let opened = Mono.nowMs()
        var answer = try await ask(videoId, page, player)
        if answer.at("playabilityStatus", "reason").string?.contains("reload") == true {
            // The player is older than YouTube puts up with: the one of this page is not
            await forget(player)
            player = try await self.player(of: page)
            answer = try await ask(videoId, page, player)
        }
        let answered = Mono.nowMs()
        try YouTubeResolver.checkPlayable(answer)
        // The answer has no names in it: YouTube Music is asked for them while the ad would go by
        let named = Task { await askName(videoId) }
        do {
            answer = try await unlocked(answer, player)
        } catch {
            // Another build may be one the solver knows, and pages name more than one at a time
            await forget(player)
            throw error
        }
        let found = try YouTubeResolver.resolved(answer, videoId: videoId)
        let solved = Mono.nowMs()
        let name = await named.value
        try await waitUntilOpen(found.best, ad: Self.adMs(answer), since: answered)
        EventLog.d("resolve", "\(videoId) as a television: page \(opened - began)ms, answer \(answered - opened)ms, locks \(solved - answered)ms, "
            + "open \(Mono.nowMs() - answered)ms after the answer")
        let track = TrackInfo(videoId: videoId, title: name?.title ?? "", artist: name?.artist ?? "",
                              thumbUrl: name?.thumbUrl ?? found.track.thumbUrl, durationSec: found.track.durationSec)
        return Resolved(track: track, best: found.best, all: found.all, videos: found.videos,
                        userAgent: InnertubeClient.tv.userAgent, via: InnertubeClient.tv.via)
    }

    /// What YouTube Music calls the song, asked twice at most; nil when it does not say.
    private func askName(_ videoId: String) async -> MusicTrack? {
        for _ in 1...2 {
            do {
                if let song = try await music.watchNext(videoId, radio: false).tracks.first(where: { $0.videoId == videoId }) { return song }
                EventLog.w("resolve", "YouTube Music could not name \(videoId)")
            } catch {
                EventLog.w("resolve", "the name of \(videoId) could not be had: \(error.localizedDescription)")
            }
        }
        return nil
    }

    // ------------------------------------------------------------------ the page and the answer

    private struct Page {
        /// The build of the player it loads, like "e03ac44d", and where that is.
        let build: String
        let address: String
        /// The identity it gives, a new one for each song (see `YouTubeResolver.visitorData`).
        let visitorData: String
    }

    private func openPage() async throws -> Page {
        let text = try await fetch(Self.site + "/tv")
        guard let address = Self.quoted("PLAYER_JS_URL|jsUrl", in: text), let build = Self.first("/s/player/([\\w-]+)/", in: address),
              let visitorData = Self.quoted("VISITOR_DATA|visitorData", in: text) else {
            throw ScriptFailure(message: "YouTube's page for televisions does not name its player")
        }
        return Page(build: build, address: address, visitorData: visitorData)
    }

    private func ask(_ videoId: String, _ page: Page, _ player: Player) async throws -> JSON {
        var headers = InnertubeClient.tv.headers(visitorData: page.visitorData)
        headers["Origin"] = Self.site
        return try await http.postJSON(
            Self.site + "/youtubei/v1/player?prettyPrint=false",
            body: [
                "context": InnertubeClient.tv.context(region: region, visitorData: page.visitorData),
                "videoId": videoId, "contentCheckOk": true, "racyCheckOk": true,
                // The locks of the answer are the ones that this build of the player opens
                "playbackContext": ["contentPlaybackContext": ["html5Preference": "HTML5_PREF_WANTS", "signatureTimestamp": player.timestamp]],
            ],
            headers: headers, service: "YouTube", cookies: false
        )
    }

    /// The text at [address], asked for as the television, and without the cookies that would tie one song to the next.
    private func fetch(_ address: String) async throws -> String {
        guard let url = URL(string: address) else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.httpShouldHandleCookies = false
        request.setValue(InnertubeClient.tv.userAgent, forHTTPHeaderField: "User-Agent")
        let reply = try await http.send(request)
        guard (200..<300).contains(reply.status) else { throw HTTPFailure(status: reply.status, service: "YouTube") }
        return reply.text
    }

    // ------------------------------------------------------------------ the ad

    private static let longestAdMs: Int64 = 60_000

    /// Returns once [source] can be read, which begins somewhere in the second half of the [ad] (measured 2026-12-25: 3 to 3.75
    /// seconds into one of six). Its first bytes are asked for until they come; throws when they do not by the end of the ad.
    private func waitUntilOpen(_ source: AudioSource, ad: Int64, since answered: Int64) async throws {
        guard ad > 0, let url = URL(string: source.url) else { return }
        let step = max(ad / 12, 250)
        var at = answered + ad / 2
        while true {
            let left = at - Mono.nowMs()
            if left > 0 { try await pause(left) }
            do {
                _ = try await fetcher.bytes(url, range: 0...1_023, headers: ["User-Agent": InnertubeClient.tv.userAgent])
                return
            } catch is HTTPFailure where at <= answered + ad {
                at += step
            }
        }
    }

    /// How long the ads take that come before the video, or the time until they could be skipped.
    static func adMs(_ answer: JSON) -> Int64 {
        let placed = answer["adPlacements"].array.map { $0["adPlacementRenderer"] }
            .filter { $0.at("config", "adPlacementConfig", "kind").string == "AD_PLACEMENT_KIND_START" }.map { $0["renderer"] }
        let slots = answer["adSlots"].array.map { $0["adSlotRenderer"] }
            .filter { $0.at("adSlotMetadata", "triggerEvent").string == "SLOT_TRIGGER_EVENT_BEFORE_CONTENT" }
            .map { $0.at("fulfillmentContent", "fulfilledLayout", "playerBytesAdLayoutRenderer", "renderingContent") }
        let sequences = slots.flatMap { $0.at("playerBytesSequentialLayoutRenderer", "sequentialLayouts").array }
            .map { $0.at("playerBytesAdLayoutRenderer", "renderingContent") }
        let ms = (placed + slots + sequences).map { $0["instreamVideoAdRenderer"] }.reduce(Int64(0)) { sum, ad in
            let length = fields(ad["playerVars"].string ?? "")["length_seconds"].flatMap { Int64($0) } ?? 0
            return sum + (ad["skipOffsetMilliseconds"].int64 ?? length * 1000)
        }
        return min(max(ms, 0), longestAdMs)
    }

    // ------------------------------------------------------------------ the player

    /// A build of YouTube's player. Used from the actor alone.
    private final class Player {
        let build: String
        /// What YouTube calls this build in its questions and answers.
        let timestamp: Int
        let since: Date
        /// The script as YouTube has it, until it has been made ready.
        var script: String?
        var ready: Task<String, Error>?

        init(build: String, timestamp: Int, since: Date, script: String? = nil, ready: String? = nil) {
            self.build = build
            self.timestamp = timestamp
            self.since = since
            self.script = script
            self.ready = ready.map { code in Task { code } }
        }
    }

    /// The file of a player that was made ready, by the solver its first line names.
    private struct Kept: Codable {
        let solver: String
        let build: String
        let timestamp: Int
        let since: Date
        let code: String
    }

    /// How long a player is used, whichever one the pages name meanwhile: two pages in a row may name two (YouTube tries a new
    /// one on some), and YouTube answers for a player of five months ago as for today's (measured 2026-12-25).
    private static let maxAge: TimeInterval = 30 * 24 * 60 * 60

    /// The player in use. Songs that ask at the same time wait for one fetch.
    private var inUse: Task<Player, Error>?

    private func player(of page: Page) async throws -> Player {
        while let task = inUse {
            if let player = try? await task.value, now().timeIntervalSince(player.since) < Self.maxAge { return player }
            // It did not come, or it is too old: the first song to see that fetches another, and the rest wait for it
            if inUse == task { inUse = nil }
        }
        let task = Task { try await loadPlayer(page) }
        inUse = task
        return try await task.value
    }

    /// [player] is of no use any more: the next song takes the one its page names.
    private func forget(_ player: Player) async {
        guard let task = inUse, (try? await task.value) === player, inUse == task else { return }
        inUse = nil
        try? FileManager.default.removeItem(at: kept)
    }

    private func loadPlayer(_ page: Page) async throws -> Player {
        if let file = try? Data(contentsOf: kept), let was = try? JSONDecoder().decode(Kept.self, from: file),
           now().timeIntervalSince(was.since) < Self.maxAge, was.solver == (try? solverName()) {
            return Player(build: was.build, timestamp: was.timestamp, since: was.since, ready: was.code)
        }
        // A build comes in many shapes, and a page may name any of them: the one for televisions is nearly always there
        let usual = "/s/player/\(page.build)/tv-player-ias.vflset/tv-player-ias.js"
        let script: String
        do {
            script = try await fetch(Self.site + usual)
        } catch is HTTPFailure where page.address != usual {
            script = try await fetch(Self.site + page.address)
        }
        guard let timestamp = Self.first("signatureTimestamp:(\\d{5,8})", in: script).flatMap({ Int($0) }) else {
            throw ScriptFailure(message: "the player \(page.build) does not say its timestamp")
        }
        return Player(build: page.build, timestamp: timestamp, since: now(), script: script)
    }

    /// The code of [player] made ready for the solver: seconds of work, done once and only when there is a lock to open.
    private func code(of player: Player) async throws -> String {
        if let ready = player.ready { return try await ready.value }
        let began = Mono.nowMs()
        let script = player.script ?? ""
        let task = Task {
            let answer = try await solve(["type": "player", "player": script, "requests": [Any](), "output_preprocessed": true])
            guard let code = answer["preprocessed_player"].string else { throw ScriptFailure(message: "the solver left nothing of the player") }
            return code
        }
        player.ready = task
        do {
            let code = try await task.value
            player.script = nil
            EventLog.k("resolve", "player \(player.build) made ready in \(Mono.nowMs() - began)ms, timestamp \(player.timestamp)")
            keep(Kept(solver: try solverName(), build: player.build, timestamp: player.timestamp, since: player.since, code: code))
            return code
        } catch {
            EventLog.e("resolve", "player \(player.build) could not be made ready: \(error.localizedDescription)")
            throw error
        }
    }

    private func keep(_ player: Kept) {
        do {
            try JSONEncoder().encode(player).write(to: kept, options: .atomic)
        } catch {
            EventLog.w("resolve", "player \(player.build) could not be kept: \(error.localizedDescription)")
        }
    }

    /// The first line of the solver, which names its version.
    private func solverName() throws -> String {
        String(try solver().prefix { $0 != "\n" })
    }

    private func solve(_ request: [String: Any]) async throws -> JSON {
        let answer = JSON.parse(try await run([try solver(), "solve(\(JSONText.encode(request)))"]))
        guard let answer, answer["type"].string == "result" else { throw ScriptFailure(message: "the solver gave no answer") }
        return answer
    }

    // ------------------------------------------------------------------ the locks

    /// The address of a stream as the answer has it. The `n` in it and the signature beside it each stand for another text,
    /// which the player works out.
    private struct Lock {
        let address: String
        let n: String?
        let signature: String?
        /// What the signature is called in the address.
        let name: String

        init?(_ format: JSON) {
            let cipher = TvStreams.fields(format["signatureCipher"].string ?? "")
            guard let address = format["url"].string ?? cipher["url"] else { return nil }
            self.address = address
            n = TvStreams.fields(address)["n"]
            signature = cipher["s"]
            name = cipher["sp"] ?? "signature"
        }

        /// The address with what [solved] has for the two.
        func opened(_ solved: [String: String]) -> String {
            var open = address
            if let n = n.flatMap({ solved[$0] }) {
                open = open.replacingOccurrences(of: "([?&])n=[^&]*", with: "$1n=\(TvStreams.encoded(n))", options: .regularExpression)
            }
            if let signature = signature.flatMap({ solved[$0] }) { open += "&\(name)=\(TvStreams.encoded(signature))" }
            return open
        }
    }

    /// [answer] with the address of every stream opened.
    private func unlocked(_ answer: JSON, _ player: Player) async throws -> JSON {
        let formats = answer.at("streamingData", "adaptiveFormats").array
        let locks = formats.map { Lock($0) }
        let n = Set(locks.compactMap { $0?.n }), signatures = Set(locks.compactMap { $0?.signature })
        guard !n.isEmpty || !signatures.isEmpty, var root = answer.object, var streaming = root["streamingData"] as? [String: Any] else { return answer }
        let answers = try await solve([
            "type": "preprocessed", "preprocessed_player": try await code(of: player),
            "requests": [["type": "n", "challenges": Array(n)], ["type": "sig", "challenges": Array(signatures)]],
        ])["responses"].array
        var solved: [String: String] = [:]
        for answer in answers {
            if let error = answer["error"].string { throw ScriptFailure(message: "the locks of player \(player.build) did not open: \(error.prefix(120))") }
            for (lock, key) in answer["data"].object ?? [:] { solved[lock] = key as? String }
        }
        // What the solver cannot work out comes back as it was, at the end of something else or by itself
        guard n.allSatisfy({ lock in solved[lock].map { !$0.isEmpty && !$0.hasSuffix(lock) } ?? false }),
              signatures.allSatisfy({ solved[$0]?.isEmpty == false }) else {
            throw ScriptFailure(message: "the locks of player \(player.build) did not open")
        }
        streaming["adaptiveFormats"] = zip(formats, locks).map { format, lock -> Any in
            var open = format.object ?? [:]
            if let lock { open["url"] = lock.opened(solved) }
            return open
        }
        root["streamingData"] = streaming
        return JSON(root)
    }

    // ------------------------------------------------------------------ readers

    /// The fields of the query of an address, or of a text that is one.
    private static func fields(_ text: String) -> [String: String] {
        (text.split(separator: "?", maxSplits: 1).last ?? "").split(separator: "&").reduce(into: [:]) { fields, field in
            let parts = field.split(separator: "=", maxSplits: 1)
            if parts.count == 2 { fields[String(parts[0])] = String(parts[1]).removingPercentEncoding }
        }
    }

    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    private static func encoded(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? text
    }

    /// The text in quotes that follows one of the [names] in a page, as JSON has it.
    private static func quoted(_ names: String, in text: String) -> String? {
        first("\"(?:\(names))\"\\s*:\\s*(\"(?:[^\"\\\\]|\\\\.)*\")", in: text).flatMap { JSON.parse($0)?.string }
    }

    /// What the brackets of [pattern] hold where it is first found in [text].
    private static func first(_ pattern: String, in text: String) -> String? {
        (try? NSRegularExpression(pattern: pattern)).flatMap { YoutubeLinks.firstGroup($0, in: text) }
    }
}
