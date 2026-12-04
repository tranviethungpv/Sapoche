import XCTest
@testable import SapocheCore

/// The cases are shared with Kotlin and Dart (`recap_vectors.json`): the three must count the same time the same way.
final class PlayClockTests: XCTestCase {
    private func vectors() throws -> JSON { JSON.parse(data: try fixture("recap_vectors"))! }

    func testEveryCaseOfTheVectorsComesOutTheSame() throws {
        let v = try vectors()
        let base = v["base"].int64!
        for item in v["clock"].array {
            let name = item["name"].string!
            var got: [String] = []
            var logged: [String] = []
            var wallNow = base
            var room = false
            let clock = PlayClock(wall: { wallNow }, room: { room }, log: { logged.append($0) }) { id, endAt, ms, inRoom in
                got.append("\(id)|\(endAt - base)|\(ms)|\(inRoom)")
            }
            for event in item["events"].array {
                let t = event["t"].int64!
                wallNow = base + t
                switch event["op"].string! {
                case "begin": clock.begin(songId: event["id"].string, now: t)
                case "play": clock.setPlaying(true, now: t)
                case "pause": clock.setPlaying(false, now: t)
                case "checkpoint": clock.checkpoint(t)
                case "room": room = event["on"].raw as? Bool ?? false
                default: XCTFail("unknown op in \(name)")
                }
            }
            let want = item["commits"].array.map { "\($0[0].string!)|\($0[1].int64!)|\($0[2].int64!)|\($0[3].raw as! Bool)" }
            XCTAssertEqual(got, want, name)
            XCTAssertEqual(logged, item["log"].array.map { $0.string! }, name)
        }
    }

    func testACheckpointIsDueAMinuteAfterTheStretchBeganAndNotWhileNothingPlays() {
        let clock = PlayClock(wall: { 0 }) { _, _, _, _ in }
        XCTAssertNil(clock.msUntilCheckpoint(0))
        clock.begin(songId: "a", now: 0)
        XCTAssertNil(clock.msUntilCheckpoint(0))
        clock.setPlaying(true, now: 1_000)
        XCTAssertEqual(clock.msUntilCheckpoint(1_000), 60_000)
        XCTAssertEqual(clock.msUntilCheckpoint(51_000), 10_000)
        XCTAssertEqual(clock.msUntilCheckpoint(100_000), 0)
        clock.setPlaying(false, now: 20_000)
        XCTAssertNil(clock.msUntilCheckpoint(20_000))
    }

    func testAStretchIsCutWhereTheLocalHourChanges() throws {
        for item in try vectors()["slices"].array {
            let offset = item["offsetMin"].int64! * 60_000
            let got = RecapDays.slices(endAt: item["endAt"].int64!, ms: item["ms"].int64!) { _ in offset }
            let want = item["slices"].array.map { RecapDays.Slice(day: $0[0].string!, hour: $0[1].int!, ms: $0[2].int64!) }
            XCTAssertEqual(got, want, item["name"].string!)
        }
    }

    func testTheDayIsTheDayOnTheWallOfThePerson() throws {
        for item in try vectors()["days"].array {
            XCTAssertEqual(RecapDays.dayOf(item["at"].int64!, offsetMs: item["offsetMin"].int64! * 60_000), item["day"].string!)
        }
    }

    func testAStretchOfNoLengthHasNoSlices() {
        XCTAssertEqual(RecapDays.slices(endAt: 1_000, ms: 0) { _ in 0 }, [])
    }
}
