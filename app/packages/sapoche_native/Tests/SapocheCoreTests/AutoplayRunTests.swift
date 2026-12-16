import XCTest
@testable import SapocheCore

/// The cases of AutoplayRunTest.kt
final class AutoplayRunTests: XCTestCase {
    private let minute: Int64 = 60_000
    private var ends: [String] = []
    private lazy var run = AutoplayRun { h, s, m, by in self.ends.append("\(h) \(s) \(m) \(by)") }

    func testARunCountsWhatWasHeardAndSkippedAndEndsWhenThePersonPicksASong() {
        run.began(fromAutoplay: true, inRoom: false, now: 0)
        run.heard()
        run.began(fromAutoplay: true, inRoom: false, now: 3 * minute)
        run.skipped()
        run.began(fromAutoplay: true, inRoom: false, now: 4 * minute)
        run.heard()
        run.began(fromAutoplay: false, inRoom: false, now: 9 * minute)
        XCTAssertEqual(ends, ["2 1 9 choice"])
    }

    func testSongsThePersonChoseMakeNoRun() {
        run.began(fromAutoplay: false, inRoom: false, now: 0)
        run.heard()
        run.stop(now: minute)
        XCTAssertTrue(ends.isEmpty)
    }

    func testALongPauseEndsTheRunWhereItBeganAShortOneDoesNot() {
        run.began(fromAutoplay: true, inRoom: false, now: 0)
        run.playing(false, now: 5 * minute)
        run.playing(true, now: 10 * minute)
        XCTAssertTrue(ends.isEmpty)
        run.playing(false, now: 12 * minute)
        run.playing(true, now: 50 * minute)
        XCTAssertEqual(ends, ["0 0 12 pause"])
    }

    func testBeingLetGoOfOrEnteringARoomEndsIt() {
        run.began(fromAutoplay: true, inRoom: false, now: 0)
        run.stop(now: 2 * minute)
        run.began(fromAutoplay: true, inRoom: false, now: 3 * minute)
        run.began(fromAutoplay: true, inRoom: true, now: 4 * minute)
        XCTAssertEqual(ends, ["0 0 2 stop", "0 0 1 room"])
    }

    func testANewRunAfterOneThatEndedStartsFromNothing() {
        run.began(fromAutoplay: true, inRoom: false, now: 0)
        run.heard()
        run.began(fromAutoplay: false, inRoom: false, now: minute)
        run.began(fromAutoplay: true, inRoom: false, now: 2 * minute)
        run.stop(now: 4 * minute)
        XCTAssertEqual(ends.last, "0 0 2 stop")
    }
}
