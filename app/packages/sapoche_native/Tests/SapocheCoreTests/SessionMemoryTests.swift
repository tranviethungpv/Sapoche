import XCTest
@testable import SapocheCore

/// The cases of SessionMemoryTest.kt
final class SessionMemoryTests: XCTestCase {
    private func song(_ id: String, artist: String? = nil) -> TrackRef {
        TrackRef(videoId: id.padding(toLength: 11, withPad: "x", startingAt: 0), title: "Song \(id)", artist: artist ?? "Artist \(id)", thumb: nil, durMs: 200_000)
    }

    func testASongLeftStaysOutForTheSessionAndComesBackAfterIt() {
        let memory = SessionMemory(ttlMs: 1_000)
        memory.left(song("a"), now: 0, rests: false)
        XCTAssertEqual(memory.songsOut(now: 500).ids, ["axxxxxxxxxx"])
        XCTAssertTrue(memory.songsOut(now: 1_500).ids.isEmpty)
    }

    func testAnArtistRestsForTwoBatchesButNotTheOneThePersonChose() {
        let memory = SessionMemory()
        memory.left(song("a", artist: "Mei"), now: 0, rests: true)
        memory.left(song("b", artist: "Chosen"), now: 0, rests: true)
        XCTAssertEqual(memory.resting(except: ["chosen"]), ["mei"])
        memory.batchDone()
        XCTAssertEqual(memory.resting(except: ["chosen"]), ["mei"], "one batch left")
        memory.batchDone()
        XCTAssertTrue(memory.resting(except: []).isEmpty, "the rest is over")
    }

    func testASongLeftWithoutRestingLeavesTheArtistAlone() {
        let memory = SessionMemory()
        memory.left(song("a", artist: "Mei"), now: 0, rests: false)
        XCTAssertTrue(memory.resting(except: []).isEmpty)
    }

    func testTheSongsLikedAreSeedsTheLatestFirstAFewOfThem() {
        let memory = SessionMemory()
        memory.liked(song("a"), now: 0)
        memory.liked(song("b"), now: 1)
        memory.liked(song("c"), now: 2)
        memory.liked(song("b"), now: 3)
        XCTAssertEqual(memory.likedSeeds(now: 4), ["bxxxxxxxxxx", "cxxxxxxxxxx"])
        XCTAssertTrue(memory.likedSeeds(now: SessionMemory.sessionMs + 10).isEmpty)
    }

    func testASongWhoseRadioRanDryIsSetAsideForTheSession() {
        let memory = SessionMemory(ttlMs: 1_000)
        memory.ranDry("a", now: 0)
        XCTAssertEqual(memory.drySeeds(now: 500), ["a"])
        XCTAssertTrue(memory.drySeeds(now: 1_500).isEmpty)
    }

    func testItIsEmptyWhenNothingWasLeftRestsOrWasLiked() {
        let memory = SessionMemory()
        XCTAssertTrue(memory.isEmpty(now: 0))
        memory.left(song("a"), now: 0, rests: true)
        XCTAssertFalse(memory.isEmpty(now: 0))
    }
}
