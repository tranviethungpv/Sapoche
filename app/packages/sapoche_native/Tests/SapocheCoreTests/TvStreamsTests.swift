import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import SapocheCore

/// Counts what a test wants counted, from any thread.
final class Tally: @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [String] = []

    func note(_ what: String) { lock.withLock { seen.append(what) } }

    var all: [String] { lock.withLock { seen } }

    func count(_ what: String) -> Int { all.filter { $0 == what }.count }
}

/// A stream server that turns down the first reads of an address, as YouTube's do while a television would show an ad.
final class SlowToOpen: FileFetcher, @unchecked Sendable {
    let reads = Tally()
    private let refusals: Int

    init(refusals: Int = 0) { self.refusals = refusals }

    func fetch(_ url: URL, headers: [String: String], to file: URL) async throws -> Int64 { throw URLError(.unsupportedURL) }

    func bytes(_ url: URL, range: ClosedRange<Int64>, headers: [String: String]) async throws -> Data {
        reads.note(headers["User-Agent"] ?? "")
        if reads.all.count <= refusals { throw HTTPFailure(status: 403, service: "YouTube") }
        return Data(count: range.count)
    }
}

final class TvStreamsTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("tv-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    /// The solver the app carries.
    private static let solver = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().appendingPathComponent("../../../../assets/solver.js").standardizedFileURL

    /// A player with the parts the solver looks for, and the two locks of it: `n` is turned round and gets an x, the signature
    /// is turned round and loses two letters.
    private static let player = """
    var _yt_player={};(function(g){var window=this;
    var U=function(a){this.a=a;this.b={}};
    U.prototype.set=function(k,v){this.b[k]=v};
    U.prototype.get=function(k){return this.b[k]};
    U.prototype.clone=function(){var c=new U(this.a);for(var k in this.b)c.b[k]=this.b[k];return c};
    U.prototype.W=function(){var n=this.b.n;n&&(this.b.n=n.split("").reverse().join("")+"x")};
    var S=function(a){a=a.split("");a.reverse();a.splice(0,2);return a.join("")};
    var F=function(a,b,c){var u=new U(a);u.set("alr","yes");c&&u.set(b,encodeURIComponent(S(decodeURIComponent(c))));return u};
    g.cfg={signatureTimestamp:20802};g.F=F;})(_yt_player);
    """

    private static func page(_ build: String = "e03ac44d", shape: String = "tv-player-ias.vflset\\/tv-player-ias.js") -> String {
        #"<script>ytcfg.set({"PLAYER_JS_URL":"\/s\/player\/"# + build + #"\/"# + shape + #"","VISITOR_DATA":"CgtNYWRl\u003dVXA%3D"});</script>"#
    }

    /// YouTube as a television sees it, and YouTube Music, which knows the names.
    private func youTube(build: String = "e03ac44d") throws -> FakeHTTP {
        let http = FakeHTTP()
        http.answer("youtube.com/tv", text: Self.page(build))
        http.answer("/s/player/\(build)/tv-player-ias.vflset", text: Self.player)
        try http.answer("youtubei/v1/player", fixture: "player_tv")
        try http.answer("youtubei/v1/next", fixture: "next_video")
        return http
    }

    /// The scripts of the solver, answered by hand: what is locked is turned round and gets an exclamation mark.
    private func byHand(_ tally: Tally = Tally(), ready: String = "READY", solve: @escaping @Sendable (String) -> String = { String($0.reversed()) + "!" })
        -> @Sendable ([String]) async throws -> String {
        { scripts in
            let call = scripts.last ?? ""
            guard call.hasPrefix("solve("), let request = JSON.parse(String(call.dropFirst(6).dropLast())) else { throw ScriptFailure(message: "not a call") }
            if request["type"].string == "player" {
                tally.note("prepare")
                return JSONText.encode(["type": "result", "responses": [Any](), "preprocessed_player": ready])
            }
            tally.note("solve \(request["preprocessed_player"].string ?? "")")
            let responses = request["requests"].array.map { asked -> [String: Any] in
                let keys = asked["challenges"].array.compactMap(\.string).map { ($0, solve($0)) }
                return ["type": "result", "data": Dictionary(uniqueKeysWithValues: keys)]
            }
            return JSONText.encode(["type": "result", "responses": responses])
        }
    }

    private func streams(_ http: HTTPClient, run: @escaping @Sendable ([String]) async throws -> String, solver: String = "// solver 1\nrest",
                         server: SlowToOpen = SlowToOpen(), clock: TestClock = TestClock(), pauses: Tally = Tally()) -> TvStreams {
        TvStreams(http: http, music: MusicClient(http: http), fetcher: server, region: "VN", run: run, solver: { solver },
                  kept: folder.appendingPathComponent("player.json"), now: { clock.now }, pause: { pauses.note("\($0)") })
    }

    // ------------------------------------------------------------------ a song

    func testASongIsAskedForAsTheTelevisionThatYouTubesPageMakesOfUs() async throws {
        let http = try youTube()
        let found = try await streams(http, run: byHand()).resolve("dQw4w9WgXcQ")

        XCTAssertEqual(http.calls.map { $0.url.components(separatedBy: "?")[0] }.prefix(3), [
            "https://www.youtube.com/tv", "https://www.youtube.com/s/player/e03ac44d/tv-player-ias.vflset/tv-player-ias.js",
            "https://www.youtube.com/youtubei/v1/player",
        ])
        XCTAssertTrue(http.calls.prefix(3).allSatisfy { $0.headers["user-agent"] == InnertubeClient.tv.userAgent }, "always the same television")
        let asked = http.calls[2]
        XCTAssertEqual(asked.headers["x-youtube-client-name"], "7")
        XCTAssertEqual(asked.headers["origin"], "https://www.youtube.com")
        XCTAssertEqual(asked.headers["x-goog-visitor-id"], "CgtNYWRl=VXA%3D", "the identity of the page, as JSON has it")
        let body = JSON(asked.body)
        XCTAssertEqual(body["videoId"].string, "dQw4w9WgXcQ")
        XCTAssertEqual(body.at("context", "client", "clientName").string, "TVHTML5")
        XCTAssertEqual(body.at("context", "client", "visitorData").string, "CgtNYWRl=VXA%3D")
        XCTAssertEqual(body.at("context", "client", "gl").string, "VN")
        XCTAssertEqual(body.at("playbackContext", "contentPlaybackContext", "signatureTimestamp").int, 20802, "the locks are the ones of this player")

        XCTAssertEqual(found.all.map(\.itag), [140], "only what an iPhone can play")
        XCTAssertEqual(found.videos.map(\.itag), [136])
        XCTAssertNotNil(found.best.index)
        XCTAssertEqual(try XCTUnwrap(found.best.loudnessDb), 2.29, accuracy: 0.001)
        XCTAssertEqual(found.userAgent, InnertubeClient.tv.userAgent)
        XCTAssertEqual(found.via, "tvhtml5")
        XCTAssertEqual(found.track.title, "Never Gonna Give You Up", "the names are YouTube Music's")
        XCTAssertEqual(found.track.artist, "Rick Astley")
        XCTAssertEqual(found.track.durationSec, 213)
    }

    func testTheAddressesAreOpenedAndTheRestOfThemIsLeftAlone() async throws {
        let found = try await streams(try youTube(), run: byHand()).resolve("dQw4w9WgXcQ")
        XCTAssertEqual(found.best.url, "https://rr1---sn-test.googlevideo.com/videoplayback?expire=1798214489&ei=madeUp&ip=192.0.2.1&itag=140&source=youtube"
            + "&mime=audio%2Fmp4&clen=5818745&c=TVHTML5&n=24-NdekcoL%21&sparams=expire%2Cei%2Cip%2Citag&lsig=madeUp%3D%3D&sig=%3Derutangis_041-dekcoL%3D%21")
        XCTAssertNotNil(URL(string: found.best.url))
    }

    func testTheSolverOfTheAppOpensTheLocksInTheEngineOfAnIPhone() async throws {
        guard let engine = ScriptEngine.shared else { throw XCTSkip("no JavaScriptCore here: install libjavascriptcoregtk-4.1-0") }
        let solver = try String(contentsOf: Self.solver, encoding: .utf8)
        let found = try await streams(try youTube(), run: ScriptThread(evaluate: engine.run).run, solver: solver).resolve("dQw4w9WgXcQ")
        let fields = try XCTUnwrap(URLComponents(string: found.best.url)?.queryItems).reduce(into: [String: String]()) { $0[$1.name] = $1.value }
        XCTAssertEqual(fields["n"], "24-NdekcoLx")
        XCTAssertEqual(fields["sig"], "rutangis_041-dekcoL=", "turned round, without its first two letters")
        XCTAssertEqual(fields["mime"], "audio/mp4")
    }

    // ------------------------------------------------------------------ the player

    func testAPlayerIsMadeReadyOnceAndKeptForTheNextRunOfTheApp() async throws {
        let http = try youTube()
        let work = Tally()
        let first = streams(http, run: byHand(work))
        _ = try await first.resolve("dQw4w9WgXcQ")
        _ = try await first.resolve("dQw4w9WgXcQ")
        XCTAssertEqual(work.all, ["prepare", "solve READY", "solve READY"])
        // The app was closed and opened again
        _ = try await streams(http, run: byHand(work)).resolve("dQw4w9WgXcQ")
        XCTAssertEqual(work.count("prepare"), 1)
        XCTAssertEqual(http.calls.filter { $0.url.contains("/s/player/") }.count, 1, "the script came once")
        XCTAssertEqual(http.calls.filter { $0.url.hasSuffix("/tv") }.count, 3, "each song has an identity of its own")
        // The same player by another solver is another thing
        _ = try await streams(http, run: byHand(work), solver: "// solver 2\nrest").resolve("dQw4w9WgXcQ")
        XCTAssertEqual(work.count("prepare"), 2)
    }

    func testAPlayerIsUsedForWeeksWhicheverOneThePagesName() async throws {
        let work = Tally(), clock = TestClock()
        _ = try await streams(try youTube(), run: byHand(work, ready: "FIRST"), clock: clock).resolve("dQw4w9WgXcQ")
        // Two pages in a row may name two players
        let http = try youTube(build: "f1a2b3c4")
        let later = streams(http, run: byHand(work, ready: "SECOND"), clock: clock)
        clock.advance(29 * 24 * 3600)
        _ = try await later.resolve("dQw4w9WgXcQ")
        XCTAssertEqual(work.all, ["prepare", "solve FIRST", "solve FIRST"])
        XCTAssertFalse(http.calls.contains { $0.url.contains("/s/player/") })
        // In the end it is replaced, in an app that has been open all the while too
        clock.advance(2 * 24 * 3600)
        _ = try await later.resolve("dQw4w9WgXcQ")
        XCTAssertEqual(work.all.suffix(2), ["prepare", "solve SECOND"])
        _ = try await streams(http, run: byHand(work, ready: "THIRD"), clock: clock).resolve("dQw4w9WgXcQ")
        XCTAssertEqual(work.all.last, "solve SECOND", "and the new one is kept")
    }

    func testAPlayerThatIsTooOldForYouTubeIsReplacedAndTheSongPlays() async throws {
        let work = Tally()
        _ = try await streams(try youTube(), run: byHand(work, ready: "OLD")).resolve("dQw4w9WgXcQ")
        let http = try youTube(build: "f1a2b3c4")
        http.once.append(("youtubei/v1/player", 200, Data(#"{"playabilityStatus":{"status":"UNPLAYABLE","reason":"The page needs to be reloaded."}}"#.utf8)))
        let found = try await streams(http, run: byHand(work, ready: "NEW")).resolve("dQw4w9WgXcQ")
        XCTAssertEqual(found.best.itag, 140)
        XCTAssertEqual(work.all, ["prepare", "solve OLD", "prepare", "solve NEW"])
        XCTAssertEqual(http.calls.filter { $0.url.hasSuffix("/tv") }.count, 1)
    }

    func testAPlayerWhoseLocksDoNotOpenIsNotUsedForTheNextSong() async throws {
        let work = Tally()
        let streams = streams(try youTube(), run: byHand(work, ready: "FIRST", solve: { _ in "" }))
        do {
            _ = try await streams.resolve("dQw4w9WgXcQ")
            XCTFail("nothing was opened")
        } catch is ScriptFailure {}
        _ = try await self.streams(try youTube(build: "f1a2b3c4"), run: byHand(work, ready: "SECOND")).resolve("dQw4w9WgXcQ")
        XCTAssertEqual(work.all, ["prepare", "solve FIRST", "prepare", "solve SECOND"])
    }

    func testSongsAskedForAtTheSameTimeShareTheWork() async throws {
        let http = try youTube()
        let work = Tally()
        let slow = byHand(work)
        let streams = streams(http, run: { scripts in
            try await Task.sleep(nanoseconds: 30_000_000)
            return try await slow(scripts)
        })
        async let one = streams.resolve("dQw4w9WgXcQ")
        async let two = streams.resolve("dQw4w9WgXcQ")
        async let three = streams.resolve("dQw4w9WgXcQ")
        _ = try await (one, two, three)
        XCTAssertEqual(work.count("prepare"), 1)
        XCTAssertEqual(http.calls.filter { $0.url.contains("/s/player/") }.count, 1)
    }

    func testAPageThatNamesAnotherShapeOfThePlayerIsBelievedWhenTheOneForTelevisionsIsNotThere() async throws {
        let http = FakeHTTP()
        http.answer("youtube.com/tv", text: Self.page(shape: "player_ias.vflset\\/en_US\\/base.js"))
        http.answer("tv-player-ias.vflset", status: 404, text: "")
        http.answer("/s/player/e03ac44d/player_ias.vflset/en_US/base.js", text: Self.player)
        try http.answer("youtubei/v1/player", fixture: "player_tv")
        try http.answer("youtubei/v1/next", fixture: "next_video")
        let found = try await streams(http, run: byHand()).resolve("dQw4w9WgXcQ")
        XCTAssertEqual(found.best.itag, 140)
    }

    // ------------------------------------------------------------------ what goes wrong

    func testAVideoThatDoesNotPlaySaysSoAtOnce() async throws {
        let http = FakeHTTP()
        http.answer("youtube.com/tv", text: Self.page())
        http.answer("/s/player/", text: Self.player)
        try http.answer("youtubei/v1/player", fixture: "player_unplayable")
        let work = Tally(), pauses = Tally()
        do {
            _ = try await streams(http, run: byHand(work), pauses: pauses).resolve("gone")
            XCTFail("it does not play")
        } catch let error as ResolveFailure {
            XCTAssertTrue(error.unplayable)
        }
        XCTAssertEqual(work.all, [], "nothing is worked out for a video that has no streams")
        XCTAssertEqual(pauses.all, [])
        XCTAssertFalse(http.calls.contains { $0.url.contains("/next") })
    }

    func testALockTheSolverCannotOpenIsAFailureNotAnAddress() async throws {
        // What a solver that does not know the player gives: the lock at the end of something else, the lock itself, nothing
        for wrong in ["enhanced_except_LockedN-42", "LockedN-42", ""] {
            do {
                _ = try await streams(try youTube(), run: byHand(solve: { $0.hasPrefix("LockedN") ? wrong : "fine" })).resolve("dQw4w9WgXcQ")
                XCTFail("'\(wrong)' opens nothing")
            } catch is ScriptFailure {}
        }
    }

    func testAPlayerThatCouldNotBeMadeReadyDoesNotStandInTheWayOfTheNextSong() async throws {
        let http = try youTube()
        let work = Tally()
        let good = byHand(work)
        let failing = Tally()
        let streams = streams(http, run: { scripts in
            if failing.all.isEmpty {
                failing.note("once")
                throw ScriptFailure(message: "unexpected structure")
            }
            return try await good(scripts)
        })
        do {
            _ = try await streams.resolve("dQw4w9WgXcQ")
            XCTFail("the player was not made ready")
        } catch is ScriptFailure {}
        _ = try await streams.resolve("dQw4w9WgXcQ")
        XCTAssertEqual(work.count("prepare"), 1)
        let lines = EventLog.shared.lines()
        XCTAssertTrue(lines.contains { $0.contains("player e03ac44d could not be made ready: unexpected structure") })
        XCTAssertTrue(lines.contains { $0.contains("player e03ac44d made ready in") })
        XCTAssertFalse(lines.contains { $0.contains("CgtNYWRl") }, "an identity is nobody's business")
    }

    func testAPageWithoutAPlayerIsAFailure() async throws {
        let http = FakeHTTP()
        http.answer("youtube.com/tv", text: "<html>Before you continue</html>")
        do {
            _ = try await streams(http, run: byHand()).resolve("dQw4w9WgXcQ")
            XCTFail("there is no player")
        } catch is ScriptFailure {}
    }

    func testANameThatIsNotToBeHadDoesNotKeepTheSongFromPlaying() async throws {
        let http = FakeHTTP()
        http.answer("youtube.com/tv", text: Self.page())
        http.answer("/s/player/", text: Self.player)
        try http.answer("youtubei/v1/player", fixture: "player_tv")
        http.answer("youtubei/v1/next", status: 500, text: "")
        let found = try await streams(http, run: byHand()).resolve("dQw4w9WgXcQ")
        XCTAssertEqual(found.track.title, "")
        XCTAssertEqual(found.track.durationSec, 213)
        XCTAssertNotNil(found.track.thumbUrl)
        XCTAssertTrue(EventLog.shared.lines().contains { $0.contains("W [resolve] the name of dQw4w9WgXcQ could not be had") })
        // A hiccup is not the end of it
        http.answers.removeLast()
        try http.answer("youtubei/v1/next", fixture: "next_video")
        http.once.append(("youtubei/v1/next", 500, Data()))
        let named = try await streams(http, run: byHand()).resolve("dQw4w9WgXcQ")
        XCTAssertEqual(named.track.title, "Never Gonna Give You Up")
    }

    // ------------------------------------------------------------------ the ad

    func testASongIsReadyAsSoonAsItsAddressCanBeRead() async throws {
        let server = SlowToOpen(refusals: 2), pauses = Tally()
        _ = try await streams(try youTube(), run: byHand(), server: server, pauses: pauses).resolve("dQw4w9WgXcQ")
        XCTAssertEqual(server.reads.all, [String](repeating: InnertubeClient.tv.userAgent, count: 3))
        // Half of an ad of six seconds, then every half a second, all counted from the answer; the clock of the test stands still
        let waits = pauses.all.compactMap { Int64($0) }
        XCTAssertEqual(waits.count, 3)
        for (wait, due) in zip(waits, [Int64(3_000), 3_500, 4_000]) { XCTAssertTrue((due - 1_500...due).contains(wait), "\(waits)") }
    }

    func testAnAddressThatIsStillRefusedAfterTheAdIsAFailure() async throws {
        let server = SlowToOpen(refusals: .max)
        do {
            _ = try await streams(try youTube(), run: byHand(), server: server).resolve("dQw4w9WgXcQ")
            XCTFail("it cannot be read")
        } catch let error as HTTPFailure {
            XCTAssertEqual(error.status, 403)
        }
        XCTAssertEqual(server.reads.all.count, 8, "from the middle of the ad until a little after it")
    }

    func testASongWithoutAnAdIsNotWaitedFor() async throws {
        let http = try youTube()
        let text = String(decoding: try fixture("player_tv"), as: UTF8.self).replacingOccurrences(of: "AD_PLACEMENT_KIND_START", with: "AD_PLACEMENT_KIND_MIDDLE")
        http.once.append(("youtubei/v1/player", 200, Data(text.utf8)))
        let server = SlowToOpen(refusals: .max), pauses = Tally()
        _ = try await streams(http, run: byHand(), server: server, pauses: pauses).resolve("dQw4w9WgXcQ")
        XCTAssertEqual(pauses.all, [])
        XCTAssertEqual(server.reads.all, [])
    }

    func testTheWaitIsTheAdsBeforeTheVideoOrTheTimeUntilTheyCanBeSkipped() throws {
        func ad(_ fields: String) -> String { #"{"instreamVideoAdRenderer":{\#(fields)}}"# }
        func ms(_ text: String) throws -> Int64 { TvStreams.adMs(try XCTUnwrap(JSON.parse(text))) }
        XCTAssertEqual(TvStreams.adMs(try XCTUnwrap(JSON.parse(data: fixture("player_tv")))), 6_000, "not the one at the end")
        XCTAssertEqual(try ms("{}"), 0)
        let placement = #"{"adPlacements":[{"adPlacementRenderer":{"config":{"adPlacementConfig":{"kind":"AD_PLACEMENT_KIND_START"}},"renderer":\#(ad(#""skipOffsetMilliseconds":5000,"playerVars":"length_seconds=30""#))}}]}"#
        XCTAssertEqual(try ms(placement), 5_000, "it can be skipped after five")
        let layout = #""playerBytesAdLayoutRenderer":{"renderingContent":"#
        let slot = #"{"adSlots":[{"adSlotRenderer":{"adSlotMetadata":{"triggerEvent":"SLOT_TRIGGER_EVENT_BEFORE_CONTENT"},"fulfillmentContent":{"fulfilledLayout":{\#(layout){"playerBytesSequentialLayoutRenderer":{"sequentialLayouts":["#
            + #"{\#(layout)\#(ad(#""playerVars":"length_seconds=6""#))}},{\#(layout)\#(ad(#""playerVars":"length_seconds=15""#))}}]}}}}}}}]}"#
        XCTAssertEqual(try ms(slot), 21_000, "one after the other")
        XCTAssertEqual(try ms(slot.replacingOccurrences(of: "BEFORE_CONTENT", with: "AFTER_CONTENT")), 0)
        XCTAssertEqual(try ms(placement.replacingOccurrences(of: "5000", with: "86400000")), 60_000, "no song waits for ever")
    }

    // ------------------------------------------------------------------ the real thing

    /// Ten songs of the real YouTube by the code of the app, each read at five places. It goes to the network, so the suites
    /// leave it out: `SAPOCHE_NET_BENCH=1 swift test --filter TvStreamsTests/testBench`.
    func testBench() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SAPOCHE_NET_BENCH"] != nil, "set SAPOCHE_NET_BENCH=1 to ask the real service")
        let engine = try XCTUnwrap(ScriptEngine.shared)
        let http = URLSessionHTTP(), fetcher = URLSessionFetcher(), solver = Self.solver
        let streams = TvStreams(http: http, music: MusicClient(http: http), fetcher: fetcher, region: "VN", run: ScriptThread(evaluate: engine.run).run,
                                solver: { try String(contentsOf: solver, encoding: .utf8) }, kept: folder.appendingPathComponent("player.json"))
        let songs = ["dQw4w9WgXcQ", "bNp9pn0ni3I", "lYBUbBu4W08", "kJQP7kiw5Fk", "9bZkp7q19f0",
                     "JGwWNGJdvx8", "fRh_vgS2dFE", "OPf0YbXqDm0", "RgKAFK5djSk", "hT_nvWreIhg"]
        func status(_ source: AudioSource, _ at: Int64) async -> String {
            do {
                let end = min(at + 8_191, source.contentLength - 1)
                return "\(try await fetcher.bytes(XCTUnwrap(URL(string: source.url)), range: at...end, headers: ["User-Agent": InnertubeClient.tv.userAgent]).count)B"
            } catch let failure as HTTPFailure { return "\(failure.status)" } catch { return "\(error)" }
        }
        var whole = 0
        for id in songs {
            let began = Date()
            do {
                let found = try await streams.resolve(id)
                let took = Int(Date().timeIntervalSince(began) * 1000), size = found.best.contentLength
                var reads: [String] = []
                for place in [0, 8_192, 1_000_000, size / 2, size - 8_192] { reads.append(await status(found.best, place)) }
                if reads.allSatisfy({ $0 == "8192B" }) { whole += 1 }
                let expires = URLComponents(string: found.best.url)?.queryItems?.first { $0.name == "expire" }?.value.flatMap(Double.init) ?? 0
                print("[bench] \(id) \(took)ms itag=\(found.best.itag) \(reads.joined(separator: "/")) '\(found.track.title)' by '\(found.track.artist)' "
                    + "videos=\(VideoPicker.heights(found.videos)) index=\(found.best.index != nil) loudness=\(found.best.loudnessDb ?? .nan) "
                    + "good for \(Int((expires - Date().timeIntervalSince1970) / 60)) minutes")
            } catch {
                print("[bench] \(id) FAILED after \(Int(Date().timeIntervalSince(began) * 1000))ms: \(error.localizedDescription)")
            }
        }
        print("[bench] \(whole) of \(songs.count) whole")
        EventLog.shared.lines().filter { $0.contains("[resolve]") }.forEach { print("[bench] \($0)") }
    }

    // ------------------------------------------------------------------ scripts

    func testAScriptThatDoesNotEndIsGivenUpAndNoOtherIsStartedBesideIt() async throws {
        let gate = DispatchSemaphore(value: 0)
        let scripts = ScriptThread(limit: 0.05) { scripts in
            if scripts == ["for ever"] { gate.wait() }
            return "done"
        }
        do {
            _ = try await scripts.run(["for ever"])
            XCTFail("it does not end")
        } catch let error as ScriptFailure {
            XCTAssertTrue(error.message.contains("did not end"))
        }
        do {
            _ = try await scripts.run(["short"])
            XCTFail("the other still runs")
        } catch let error as ScriptFailure {
            XCTAssertTrue(error.message.contains("has not ended"))
        }
        gate.signal()
        var last: String?
        for _ in 0..<200 where last == nil {
            last = try? await scripts.run(["short"])
            if last == nil { try await Task.sleep(nanoseconds: 5_000_000) }
        }
        XCTAssertEqual(last, "done", "once it has ended after all, scripts run again")
    }

    func testTheEngineOfAnIPhoneTellsWhatWentWrongInAScript() async throws {
        guard let engine = ScriptEngine.shared else { throw XCTSkip("no JavaScriptCore here: install libjavascriptcoregtk-4.1-0") }
        let scripts = ScriptThread(evaluate: engine.run)
        let sum = try await scripts.run(["var a = 40;", "a + 2"])
        XCTAssertEqual(sum, "42")
        do {
            _ = try await scripts.run(["throw new Error('no such player')"])
            XCTFail("it throws")
        } catch let error as ScriptFailure {
            XCTAssertTrue(error.message.contains("no such player"))
        }
    }
}
