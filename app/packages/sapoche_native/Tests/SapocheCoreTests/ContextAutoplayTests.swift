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
}
