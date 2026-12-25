import XCTest
@testable import SapocheCore

final class ContextAutoplayTests: XCTestCase {
    private func song(_ id: String, _ title: String, _ artist: String, durMs: Int64 = 200_000) -> TrackRef {
        TrackRef(videoId: id, title: title, artist: artist, thumb: nil, durMs: durMs)
    }

    func testA1AffinityReachAndMojitoWithVnTaste() {
        XCTAssertEqual(Suggestions.affinityReach(0), 1.0)
        XCTAssertEqual(Suggestions.affinityReach(16), 1.0)
        XCTAssertEqual(Suggestions.affinityReach(22), 0.5)
        XCTAssertEqual(Suggestions.affinityReach(28), 0.0)

        let now: Int64 = 1_700_000_000_000
        let vnHeard = (0..<12).map { Stamped(track: song("v\($0)", "Lạc Trôi \($0)", "Sơn Tùng M-TP"), at: now - Int64($0) * 1000) }
        let vnTaste = Taste(heard: vnHeard, liked: [], skipped: [], now: now)
        let vnPos: [Int: TrackRef] = [
            28: song("vn1", "Chúng Ta Của Hiện Tại", "Sơn Tùng M-TP"),
            36: song("vn2", "Hãy Trao Cho Anh", "Sơn Tùng M-TP"),
            38: song("vn3", "Lối Nhỏ", "Đen"),
            40: song("vn4", "Mang Tiền Về Cho Mẹ", "Đen"),
            48: song("vn5", "Chạy Ngay Đi", "Sơn Tùng M-TP"),
        ]
        let radio = (0..<49).map { i in vnPos[i] ?? song("zh\(i)", "晴天 \(i)", "周杰倫 \(i)") }
        let bestPos = Suggestions.bestPositions([radio])
        let picked = Array(Suggestions.rank(radio, taste: vnTaste, strangerEvery: 5, bestPos: bestPos).prefix(20))
        XCTAssertEqual(picked.filter { $0.videoId.hasPrefix("vn") }.count, 0)
    }

    func testA2MusicRegionScriptsChipsAndArtists() {
        XCTAssertEqual(MusicRegion.fromScript(title: "晴天", artist: "周杰倫").region, MusicRegion.zh)
        XCTAssertFalse(MusicRegion.fromScript(title: "晴天", artist: "周杰倫").sure)
        XCTAssertEqual(MusicRegion.fromScript(title: "夜に駆ける", artist: "YOASOBI").region, MusicRegion.ja)
        XCTAssertTrue(MusicRegion.fromScript(title: "夜に駆ける", artist: "YOASOBI").sure)
        XCTAssertEqual(MusicRegion.fromScript(title: "봄날", artist: "방탄소년단").region, MusicRegion.ko)
        XCTAssertEqual(MusicRegion.fromScript(title: "Bài Này Chill Phết", artist: "Đen").region, MusicRegion.vi)
        XCTAssertEqual(MusicRegion.fromChip("Mandopop"), MusicRegion.zh)
        XCTAssertEqual(MusicRegion.fromChip("V-pop"), MusicRegion.vi)
        XCTAssertEqual(MusicRegion.fromChip("Korean dance"), MusicRegion.ko)
        XCTAssertNil(MusicRegion.fromChip("Popular"))

        let artistRegions = MusicRegion.buildArtistRegions([
            song("j1", "夜に駆ける", "YOASOBI"),
            song("j2", "アイドル", "YOASOBI"),
        ])
        XCTAssertEqual(MusicRegion.classify(song("j3", "群青", "YOASOBI"), artistRegions: artistRegions), MusicRegion.ja)
    }

    func testA3ParserReadsRadioChipsAndContinuation() {
        let jsonStr = """
        {
          "contents": {
            "singleColumnMusicWatchNextResultsRenderer": {
              "tabbedRenderer": {
                "watchNextTabbedResultsRenderer": {
                  "tabs": [{
                    "tabRenderer": {
                      "title": "Up next",
                      "content": {
                        "musicQueueRenderer": {
                          "content": {
                            "playlistPanelRenderer": {
                              "contents": [],
                              "continuations": [{
                                "nextRadioContinuationData": { "continuation": "TOK_PAGE_2" }
                              }]
                            }
                          }
                        }
                      }
                    }
                  }]
                }
              }
            }
          },
          "chips": [
            {
              "chipCloudChipRenderer": {
                "text": { "runs": [{ "text": "Save" }] },
                "navigationEndpoint": { "saveQueueToPlaylistCommand": {} }
              }
            },
            {
              "chipCloudChipRenderer": {
                "text": { "runs": [{ "text": "Mandopop" }] },
                "navigationEndpoint": {
                  "queueUpdateCommand": {
                    "fetchContentsCommand": {
                      "watchEndpoint": { "playlistId": "RDATmando", "params": "p1" }
                    }
                  }
                }
              }
            }
          ]
        }
        """
        let parsed = MusicParser.watchNext(JSON.parse(jsonStr)!)
        XCTAssertEqual(parsed.continuation, "TOK_PAGE_2")
        XCTAssertEqual(parsed.chips.count, 1)
        XCTAssertEqual(parsed.chips.first?.label, "Mandopop")
        XCTAssertEqual(parsed.chips.first?.playlistId, "RDATmando")
        XCTAssertEqual(parsed.chips.first?.params, "p1")
    }

    func testA5AndA7PureContextCapsAndStrictDropsOffContext() {
        let now: Int64 = 1_700_000_000_000
        let vnHeard = (0..<15).map { Stamped(track: song("v\($0)", "Lạc Trôi \($0)", "Sơn Tùng M-TP"), at: now - Int64($0) * 1000) }
        let vnTaste = Taste(heard: vnHeard, liked: [], skipped: [], now: now)
        var pool: [TrackRef] = [
            song("vn1", "Chúng Ta Của Hiện Tại", "Sơn Tùng M-TP"),
            song("vn2", "Hãy Trao Cho Anh", "Sơn Tùng M-TP"),
        ]
        for i in 1...18 { pool.append(song("zh\(i)", "晴天 \(i)", "周杰倫 \(i)")) }

        let profile = MusicRegion.profile((1...6).map { song("c\($0)", "花海 \($0)", "周杰倫") })
        XCTAssertTrue(profile.pure)
        let picked = Array(Suggestions.rank(pool, taste: vnTaste, context: profile, regionOf: { MusicRegion.classify($0) }).prefix(10))
        XCTAssertTrue(picked.prefix(3).allSatisfy { MusicRegion.classify($0) != MusicRegion.vi })
        XCTAssertLessThanOrEqual(picked.filter { MusicRegion.classify($0) == MusicRegion.vi }.count, 1)

        let strict = Array(Suggestions.rank(pool, taste: vnTaste, context: profile, regionOf: { MusicRegion.classify($0) }, strictOffContext: true).prefix(10))
        XCTAssertEqual(strict.filter { MusicRegion.classify($0) == MusicRegion.vi }.count, 0)
    }

    func testContextArtistBonusAndStrictUnknownFitForEnglishSongByVietnameseArtist() {
        let now: Int64 = 1_700_000_000_000
        let usHeard = (0..<12).map { Stamped(track: song("u\($0)", "Sunflower \($0)", "Post Malone"), at: now - Int64($0) * 1000) }
        let usTaste = Taste(heard: usHeard, liked: [], skipped: [], now: now)
        let pool: [TrackRef] = [
            song("us1", "Sunflower (Remix)", "Post Malone"),
            song("us2", "Dulce", "Jesse McCartney"),
            song("us3", "Waistline", "Brush1"),
            song("vn1", "Em Xinh", "MONO"),
            song("vn2", "Có Đôi Điều", "Shiki"),
            song("vn3", "Yêu 5", "Rhymastic"),
            song("vn4", "Nắng Ấm Ngang Qua", "Sơn Tùng M-TP"),
            song("vn5", "Lệ Lưu Ly", "Vũ Phụng Tiên"),
            song("vn6", "Tiến Hay Lùi", "Bùi Công Nam"),
            song("vn7", "Come My Way", "Sơn Tùng M-TP"),
            song("vn8", "Dấu Mưa", "Trung Quân Idol"),
            song("vn9", "Tràn Bộ Nhớ", "Dương Domic"),
            song("vn10", "Thấy Trung Nhân Giữa Thiên Hạ", "Tăng Duy Tân"),
        ]
        let trackRegions = ["vn1": MusicRegion.vi, "vn7": MusicRegion.vi]
        let profile = MusicRegion.profile([song("seed", "SUPERCAR", "Sơn Tùng M-TP")], singleSeedRegion: MusicRegion.vi)
        let picked = Array(Suggestions.rank(
            pool,
            taste: usTaste,
            context: profile,
            regionOf: { MusicRegion.classify($0, trackRegions: trackRegions) },
            contextArtists: [Taste.artistKey("Sơn Tùng M-TP")],
            unknownFit: 0.35
        ).prefix(10))
        XCTAssertTrue(picked.prefix(3).allSatisfy { !$0.videoId.hasPrefix("us") })
        XCTAssertTrue(picked.prefix(3).contains { $0.artist == "Sơn Tùng M-TP" })
        XCTAssertLessThanOrEqual(picked.filter { $0.videoId.hasPrefix("us") }.count, 1)
    }

    /// A radio that has a chip: [songs] songs on the first page and [more] on the next; everything else is not had.
    private final class ChipMusic: MusicSource, @unchecked Sendable {
        let songs: Int, more: Int, oneArtist: Bool
        /// What the radio of a song holds, by its id, when a test needs them to differ; one that is empty cannot be had.
        var radios: [String: [String]]?
        init(songs: Int, more: Int = 0, oneArtist: Bool = false) { self.songs = songs; self.more = more; self.oneArtist = oneArtist }
        /// With [oneArtist], the songs come two by two from the same artist: "Star 0", "Star 0", "Star 1"...
        private func track(_ id: String) -> MusicTrack {
            let n = Int(id.dropFirst()) ?? 0
            return MusicTrack(videoId: id, title: "Song \(id)", artist: oneArtist ? "Star \(n / 2)" : "Star \(id)", durationSec: 200)
        }
        func watchNext(_ videoId: String, radio: Bool) async throws -> WatchNext {
            guard let radios else { return WatchNext(tracks: [track("x0000000001")], lyricsId: nil, relatedId: nil) }
            guard let ids = radios[videoId], !ids.isEmpty else { throw URLError(.badURL) }
            return WatchNext(tracks: ids.map(track), lyricsId: nil, relatedId: nil)
        }
        func watchNextChip(_ playlistId: String, params: String?) async throws -> WatchNext {
            WatchNext(tracks: (0..<songs).map { track(String(format: "c%010d", $0)) }, lyricsId: nil, relatedId: nil, continuation: more > 0 ? "CONT" : nil)
        }
        func watchNextMore(_ continuation: String) async throws -> WatchNext {
            WatchNext(tracks: (0..<more).map { track(String(format: "m%010d", $0)) }, lyricsId: nil, relatedId: nil)
        }
        func related(_ relatedId: String) async throws -> Related { throw URLError(.badURL) }
        func views(_ videoId: String) async throws -> Int64? { nil }
        func lyrics(_ lyricsId: String) async throws -> String? { nil }
        func artist(_ artistId: String) async throws -> ArtistPage { throw URLError(.badURL) }
        func collection(_ id: String) async throws -> CollectionPage { throw URLError(.badURL) }
        func more(_ token: String) async throws -> Continuation { throw URLError(.badURL) }
        func searchPage(_ query: String, params: String?) async throws -> SearchPage { throw URLError(.badURL) }
        func searchMore(_ token: String) async throws -> SearchPage { throw URLError(.badURL) }
        func searchSongs(_ query: String) async throws -> [MusicTrack] { throw URLError(.badURL) }
        func searchVideos(_ query: String) async throws -> [MusicTrack] { throw URLError(.badURL) }
        func trending(language: String) async throws -> [MusicShelf] { throw URLError(.badURL) }
        func home(language: String, params: String?) async throws -> MusicHome { throw URLError(.badURL) }
        func charts() async throws -> [MusicShelf] { throw URLError(.badURL) }
    }

    private func chipFeed(songs: Int, more: Int = 0, store: LibraryStore? = nil, online: Bool = true, oneArtist: Bool = false) throws -> SuggestionFeed {
        let feed = MusicFeed(music: ChipMusic(songs: songs, more: more, oneArtist: oneArtist), lyricsClient: LyricsClient { _ in nil },
                             lyricsStore: LyricsStore(dir: FileManager.default.temporaryDirectory.appendingPathComponent("l-\(UUID().uuidString)")))
        return SuggestionFeed(store: try store ?? LibraryStore(path: ":memory:"), resolver: FakeResolver(), music: feed, now: { 5_000_000_000 },
                              online: { online })
    }

    func testWhenTheRadioOfTheChosenSongHasNothingLeftASongHeardLatelyTakesOver() async throws {
        let store = try LibraryStore(path: ":memory:")
        let resolver = FakeResolver()
        resolver.results = []
        let music = ChipMusic(songs: 0)
        music.radios = ["a0000000001": ["c0000000001"], "s0000000001": ["c0000000001"], "n0000000001": ["r0000000001", "r0000000002"]]
        let feed = SuggestionFeed(store: store, resolver: resolver,
                                  music: MusicFeed(music: music, lyricsClient: LyricsClient { _ in nil },
                                                   lyricsStore: LyricsStore(dir: FileManager.default.temporaryDirectory.appendingPathComponent("l-\(UUID().uuidString)"))),
                                  now: { 5_000_000_000 })
        try await store.recordListen(song("n0000000001", "Near", "Near"), at: 4_999_000_000)
        try await store.recordListen(song("s0000000001", "Spent", "Spent"), at: 4_999_500_000)
        await feed.noteSkipped(song("c0000000001", "Song c0000000001", "Star c0000000001"))
        // The latest song heard gives only what was left; the one before it has songs
        let more = try await feed.carryOn("a0000000001", played: ["c0000000001"], exclude: ["a0000000001", "c0000000001"], count: 5)
        XCTAssertEqual(Set(more.map(\.videoId)), ["r0000000001", "r0000000002"])
        // Those songs were left too: nothing is left anywhere, and it ends there
        let queued: Set<String> = ["a0000000001", "c0000000001", "r0000000001", "r0000000002"]
        let none = try await feed.carryOn("a0000000001", played: ["c0000000001"], exclude: queued, count: 5)
        XCTAssertEqual(none, [])
    }

    func testWithoutTheInternetTheFamiliarChipOnlyOffersSongsThatAreDownloaded() async throws {
        let store = try LibraryStore(path: ":memory:")
        let loved = (0..<4).map { TrackRef(videoId: String(format: "l%010d", $0), title: "Loved \($0)", artist: "Loved \($0)", thumb: nil, durMs: 200_000) }
        for t in loved { try await store.setLiked(t, true, at: 1_000) }
        try await store.requestDownloads([loved[1], loved[3]])
        try await store.finishDownload(loved[1].videoId, bytes: 1000)
        try await store.finishDownload(loved[3].videoId, bytes: 1000)
        let offline = try chipFeed(songs: 0, store: store, online: false)
        let picked = try await offline.filterByChip(SuggestionFeed.familiarId, params: nil, label: "Familiar", anchor: "a0000000001", exclude: ["a0000000001"], count: 5)
        XCTAssertEqual(Set(picked.map(\.videoId)), [loved[1].videoId, loved[3].videoId], "a song not on the phone cannot play")
        let online = try chipFeed(songs: 0, store: store)
        let all = try await online.filterByChip(SuggestionFeed.familiarId, params: nil, label: "Familiar", anchor: "a0000000001", exclude: ["a0000000001"], count: 5)
        XCTAssertTrue(Set(loved.map(\.videoId)).isSubset(of: Set(all.map(\.videoId))))
    }

    func testTheSongsOfAChipDoNotStartWithTheArtistTheyFollowNorPlayOneArtistTwiceInARow() async throws {
        let feed = try chipFeed(songs: 12, oneArtist: true)
        let first = try await feed.filterByChip("RDAT1", params: "p1", label: "Chill", anchor: "a0000000001", exclude: ["a0000000001"], count: 5,
                                                previousArtist: "Star 0")
        XCTAssertEqual(first.count, 5)
        XCTAssertNotEqual(Taste.artistKey(first[0].artist), Taste.artistKey("Star 0"), "not the artist of the song before")
        for (a, b) in zip(first, first.dropFirst()) { XCTAssertNotEqual(Taste.artistKey(a.artist), Taste.artistKey(b.artist)) }
        let next = try await feed.carryOn("a0000000001", played: [], exclude: Set(first.map(\.videoId)).union(["a0000000001"]), count: 5)
        XCTAssertNotEqual(Taste.artistKey(next[0].artist), Taste.artistKey(first.last!.artist), "the next batch does not start with the artist the last one ended on")
    }

    func testTheFamiliarChipGivesWhatWasLikedAndKeepsItForTheNextBatches() async throws {
        let store = try LibraryStore(path: ":memory:")
        for i in 0..<6 {
            try await store.setLiked(TrackRef(videoId: String(format: "l%010d", i), title: "Loved \(i)", artist: "Loved \(i)", thumb: nil, durMs: 200_000), true, at: 1_000)
        }
        let feed = try chipFeed(songs: 0, store: store)
        let first = try await feed.filterByChip(SuggestionFeed.familiarId, params: nil, label: "Familiar", anchor: "a0000000001", exclude: ["a0000000001"], count: 3)
        XCTAssertEqual(first.count, 3)
        var info = await feed.contextInfo()
        XCTAssertEqual(info["activeChip"] as? String, "Familiar")
        XCTAssertEqual((info["reasons"] as? [String: String])?[first[0].videoId], "familiar")
        let second = try await feed.carryOn("a0000000001", played: [], exclude: Set(first.map(\.videoId)).union(["a0000000001"]), count: 3)
        XCTAssertTrue(Set(second.map(\.videoId)).isDisjoint(with: first.map(\.videoId)))
        info = await feed.contextInfo()
        XCTAssertEqual(info["activeChip"] as? String, "Familiar", "kept like any chip")
    }

    func testTheFamiliarChipWithNothingLovedSaysSoAndIsNotLeftOn() async throws {
        let feed = try chipFeed(songs: 0)
        let none = try await feed.filterByChip(SuggestionFeed.familiarId, params: nil, label: "Familiar", anchor: "a0000000001", exclude: ["a0000000001"], count: 3)
        XCTAssertTrue(none.isEmpty)
        let info = await feed.contextInfo()
        XCTAssertNil(info["activeChip"])
    }

    func testEachSongOfABatchCarriesTheReasonItWasChosen() async throws {
        let feed = try chipFeed(songs: 0)
        let batch = try await feed.carryOn("x0000000009", played: [], exclude: ["x0000000009"], count: 5)
        XCTAssertFalse(batch.isEmpty)
        let reasons = (await feed.contextInfo())["reasons"] as? [String: String] ?? [:]
        for t in batch { XCTAssertNotNil(reasons[t.videoId]) }
        XCTAssertEqual(reasons[batch[0].videoId], "new", "an artist not heard before")
    }

    func testARoomsAutoplayGivesTheReasonGroupForSongsOfArtistsTheMembersShared() async throws {
        let feed = try chipFeed(songs: 0)
        let alone = try await feed.forRoom(["s0000000001"], played: [], exclude: ["s0000000001"], count: 5)
        XCTAssertEqual(alone.map(\.videoId), ["x0000000001"])
        var reasons = await feed.contextInfo()["reasons"] as? [String: String]
        XCTAssertNotEqual(reasons?["x0000000001"], "group", "nobody shared anything")
        let together = try await feed.forRoom(["s0000000001"], played: [], exclude: ["s0000000001"], count: 5,
                                              members: [["Star x0000000001"], ["star x0000000001", "Else"]])
        XCTAssertEqual(together.map(\.videoId), ["x0000000001"])
        reasons = await feed.contextInfo()["reasons"] as? [String: String]
        XCTAssertEqual(reasons?["x0000000001"], "group")
    }

    func testAChipIsKeptForTheNextBatchesWhileTheSongStays() async throws {
        let feed = try chipFeed(songs: 12)
        let first = try await feed.filterByChip("RDAT1", params: "p1", label: "Chill", anchor: "a0000000001", exclude: ["a0000000001"], count: 5)
        XCTAssertEqual(first.count, 5)
        var activeChip = await feed.contextInfo()["activeChip"] as? String
        XCTAssertEqual(activeChip, "Chill")
        let seen = Set(first.map(\.videoId)).union(["a0000000001"])
        let second = try await feed.carryOn("a0000000001", played: [], exclude: seen, count: 5)
        XCTAssertEqual(second.count, 5)
        XCTAssertTrue(second.allSatisfy { $0.videoId.hasPrefix("c") }, "still the chip radio")
        XCTAssertTrue(Set(second.map(\.videoId)).isDisjoint(with: seen))
        activeChip = await feed.contextInfo()["activeChip"] as? String
        XCTAssertEqual(activeChip, "Chill")
    }

    func testAChipGoesOnToTheNextPageOfItsRadio() async throws {
        let feed = try chipFeed(songs: 5, more: 5)
        let first = try await feed.filterByChip("RDAT1", params: "p1", label: "Chill", anchor: "a0000000001", exclude: ["a0000000001"], count: 5)
        let second = try await feed.carryOn("a0000000001", played: [], exclude: Set(first.map(\.videoId)).union(["a0000000001"]), count: 5)
        XCTAssertEqual(second.count, 5)
        XCTAssertTrue(second.allSatisfy { $0.videoId.hasPrefix("m") })
    }

    func testAChipForAnotherSongOrARadioThatRanOutGoesBackToTheRadioOfTheSong() async throws {
        let feed = try chipFeed(songs: 5)
        let first = try await feed.filterByChip("RDAT1", params: "p1", label: "Chill", anchor: "a0000000001", exclude: ["a0000000001"], count: 5)
        let out = try await feed.carryOn("a0000000001", played: [], exclude: Set(first.map(\.videoId)).union(["a0000000001"]), count: 5)
        XCTAssertEqual(out.map(\.videoId), ["x0000000001"], "the radio of the song")
        var activeChip = await feed.contextInfo()["activeChip"] as? String
        XCTAssertNil(activeChip)

        let other = try chipFeed(songs: 12)
        _ = try await other.filterByChip("RDAT1", params: "p1", label: "Chill", anchor: "a0000000001", exclude: ["a0000000001"], count: 5)
        let b = try await other.carryOn("b0000000001", played: [], exclude: ["b0000000001"], count: 5)
        XCTAssertEqual(b.map(\.videoId), ["x0000000001"])
        activeChip = await other.contextInfo()["activeChip"] as? String
        XCTAssertNil(activeChip, "the chip was for another song")
    }
}
