import XCTest
@testable import SapocheCore

/// The tables behind the listening statistics (Recap). The days are the days on the clock of the machine that runs the test.
final class RecapStoreTests: XCTestCase {
    private var store: LibraryStore!
    private let at: Int64 = 1_700_000_000_000

    private func song(_ id: String) -> TrackRef {
        TrackRef(videoId: id, title: "Title \(id)", artist: "Artist", thumb: nil, durMs: 200_000)
    }

    private func day(_ ms: Int64) -> String { RecapDays.dayOf(ms, offsetMs: RecapDays.offset(at: ms)) }

    override func setUpWithError() throws {
        store = try LibraryStore(path: ":memory:")
    }

    func testANewDatabaseHasNothingCountedAndIsRecording() async throws {
        let rows = try await store.recapRows(from: 0, to: 4_102_444_800_000)
        XCTAssertTrue(rows.days.isEmpty && rows.hours.isEmpty && rows.rooms.isEmpty && rows.backfill.isEmpty)
        XCTAssertTrue(rows.recording)
        XCTAssertGreaterThan(rows.exactSince, 0)
    }

    func testEachListenIsCountedOnItsDayWithTheTimeTheFirstOneCounted() async throws {
        try await store.recordListen(song("a"), at: at + 5_000)
        try await store.recordListen(song("a"), at: at + 1_000)
        try await store.recordListen(song("b"), at: at + 2_000)
        let rows = try await store.recapRows(from: at - 86_400_000, to: at + 86_400_000)
        let a = rows.days.first { ($0[1] as? String) == "a" }!
        XCTAssertEqual(a[0] as? String, day(at + 1_000))
        XCTAssertEqual(a[2] as? Int64, 2)
        XCTAssertEqual(a[5] as? Int64, at + 1_000)
        XCTAssertEqual(rows.days.count, 2)
        XCTAssertEqual(rows.tracks.count, 2)
    }

    func testEveryDayIsThereWhenAskedForUpToTheEndOfTimeInAZoneEastOfGreenwich() async throws {
        // 9999-12-31 23:59:59 UTC is the year 10000 in Tokyo: text order would put it before 2023 and find nothing
        let before = NSTimeZone.default
        NSTimeZone.default = TimeZone(identifier: "Asia/Tokyo")!
        defer { NSTimeZone.default = before }
        try await store.recordListen(song("a"), at: at)
        try await store.addListenTime(song("a"), endAt: at, ms: 30_000, inRoom: false)
        let rows = try await store.recapRows(from: 0, to: 253_402_300_799_000)
        XCTAssertEqual(rows.days.count, 1)
        XCTAssertEqual(rows.hours.count, 1)
        XCTAssertEqual(rows.tracks.count, 1)
    }

    func testPlayedTimeIsAddedToTheDayTheHourAndTheRoomTime() async throws {
        try await store.addListenTime(song("a"), endAt: at, ms: 30_000, inRoom: false)
        try await store.addListenTime(song("a"), endAt: at + 60_000, ms: 20_000, inRoom: true)
        let rows = try await store.recapRows(from: at - 86_400_000, to: at + 86_400_000)
        let total = rows.days.reduce(Int64(0)) { $0 + ($1[3] as! Int64) }
        let room = rows.days.reduce(Int64(0)) { $0 + ($1[4] as! Int64) }
        XCTAssertEqual(total, 50_000)
        XCTAssertEqual(room, 20_000)
        XCTAssertEqual(rows.hours.reduce(Int64(0)) { $0 + ($1[2] as! Int64) }, 50_000)
        XCTAssertEqual(rows.days.reduce(Int64(0)) { $0 + ($1[2] as! Int64) }, 0, "time alone is not a listen that counted")
    }

    func testASongThatOnlyHadTimeKeepsItsDetailsAfterTheHistoryIsCleared() async throws {
        try await store.addListenTime(song("a"), endAt: at, ms: 10_000, inRoom: false)
        try await store.recordListen(song("b"), at: at)
        try await store.clearHistory()
        let rows = try await store.recapRows(from: at - 86_400_000, to: at + 86_400_000)
        XCTAssertEqual(Set(rows.tracks.map { $0[0] as! String }), ["a", "b"])
    }

    func testWithTheSwitchOffNothingIsWrittenAndTheHistoryStillIs() async throws {
        try await store.setRecapRecording(false)
        try await store.recordListen(song("a"), at: at)
        try await store.addListenTime(song("a"), endAt: at, ms: 10_000, inRoom: false)
        let rows = try await store.recapRows(from: 0, to: 4_102_444_800_000)
        XCTAssertFalse(rows.recording)
        XCTAssertTrue(rows.days.isEmpty && rows.hours.isEmpty)
        let recent = try await store.recent()
        XCTAssertEqual(recent.count, 1)
        try await store.setRecapRecording(true)
        try await store.addListenTime(song("a"), endAt: at, ms: 10_000, inRoom: false)
        let again = try await store.recapRows(from: 0, to: 4_102_444_800_000)
        XCTAssertEqual(again.days.count, 1)
    }

    func testClearingForgetsTheStatisticsAndKeepsTheHistory() async throws {
        try await store.recordListen(song("a"), at: at)
        try await store.addListenTime(song("a"), endAt: at, ms: 10_000, inRoom: false)
        try await store.recapClear()
        let rows = try await store.recapRows(from: 0, to: 4_102_444_800_000)
        XCTAssertTrue(rows.days.isEmpty && rows.hours.isEmpty && rows.backfill.isEmpty)
        XCTAssertGreaterThanOrEqual(rows.exactSince, at)
        let recent = try await store.recent()
        XCTAssertEqual(recent.map(\.track.videoId), ["a"])
    }

    func testOnlyTheRowsOfTheDaysAskedForComeBack() async throws {
        let later = at + 5 * 86_400_000
        try await store.addListenTime(song("a"), endAt: at, ms: 10_000, inRoom: false)
        try await store.addListenTime(song("b"), endAt: later, ms: 10_000, inRoom: false)
        let rows = try await store.recapRows(from: later - 3_600_000, to: later + 3_600_000)
        XCTAssertEqual(rows.days.map { $0[1] as! String }, ["b"])
        XCTAssertEqual(rows.tracks.map { $0[0] as! String }, ["b"])
    }

    func testADatabaseFromVersionTwelveGainsHowMuchOfEachListenPlayed() async throws {
        let path = NSTemporaryDirectory() + "library-\(UUID().uuidString).db"
        defer { try? FileManager.default.removeItem(atPath: path) }
        do {
            _ = try LibraryStore(path: path)
            let old = try SQLite(path: path)
            try old.run("ALTER TABLE history DROP COLUMN played_pct")
            try old.run("INSERT INTO tracks(video_id, title, artist, thumb, dur_ms) VALUES('old', 'Old song', 'Old artist', NULL, 1000)")
            try old.run("INSERT INTO history(video_id, played_at) VALUES('old', 100)")
            old.version = 12
        }
        let upgraded = try LibraryStore(path: path)
        let before = try await upgraded.listens()
        XCTAssertEqual(before.map(\.playedPct), [nil])
        try await upgraded.recordPlayed("old", pct: 70)
        let after = try await upgraded.listens()
        XCTAssertEqual(after.map(\.playedPct), [70])
    }

    func testADatabaseFromVersionElevenKeepsItsListensAsAFrozenCopyAndCountsNoneOfThem() async throws {
        let path = NSTemporaryDirectory() + "library-\(UUID().uuidString).db"
        defer { try? FileManager.default.removeItem(atPath: path) }
        do {
            // A database as version 11 left it: a new one without what version 12 added
            _ = try LibraryStore(path: path)
            let old = try SQLite(path: path)
            for table in ["listen_days", "listen_hours", "room_days", "listen_backfill", "recap_meta"] { try old.run("DROP TABLE \(table)") }
            // ...nor the column of version 13
            try old.run("ALTER TABLE history DROP COLUMN played_pct")
            try old.run("INSERT INTO tracks(video_id, title, artist, thumb, dur_ms) VALUES('old', 'Old song', 'Old artist', NULL, 1000)")
            try old.run("INSERT INTO history(video_id, played_at) VALUES('old', 100), ('old', 200), ('old', 300)")
            old.version = 11
        }
        let upgraded = try LibraryStore(path: path)
        let rows = try await upgraded.recapRows(from: 0, to: 1_000)
        XCTAssertEqual(rows.backfill.count, 3)
        XCTAssertTrue(rows.days.isEmpty, "a listen is never both estimated and counted")
        XCTAssertEqual(rows.tracks.map { $0[0] as! String }, ["old"])
        XCTAssertGreaterThan(rows.exactSince, 1_000)
        // The song stays while the copy needs it, even when the history lets go of it
        try await upgraded.clearHistory()
        let after = try await upgraded.recapRows(from: 0, to: 1_000)
        XCTAssertEqual(after.tracks.map { $0[0] as! String }, ["old"])
    }

    // MARK: listening together

    private func here(_ others: [(String, String)], name: String = "Family") -> Together.Here {
        Together.Here(key: "k1", roomName: name, others: others.map { Together.Person(id: $0.0, name: $0.1) })
    }

    private func rooms() async throws -> [[Any]] {
        try await store.recapRows(from: 0, to: 4_102_444_800_000).rooms
    }

    private func row(_ rows: [[Any]], _ id: String) -> [Any] { rows.first { ($0[2] as? String) == id }! }

    func testTimeWithOthersGoesToTheRoomAndToEachOfThemOnTheDay() async throws {
        try await store.addRoomTime(here([("u1", "Ann"), ("u2", "Binh")]), endAt: at, ms: 30_000)
        try await store.addRoomTime(here([("u1", "Ann")]), endAt: at + 60_000, ms: 20_000)
        let rows = try await rooms()
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(row(rows, "")[4] as? Int64, 50_000)
        XCTAssertEqual(row(rows, "")[3] as? String, "Family")
        XCTAssertEqual(row(rows, "u1")[4] as? Int64, 50_000)
        XCTAssertEqual(row(rows, "u2")[4] as? Int64, 30_000)
        XCTAssertEqual(row(rows, "u1")[0] as? String, day(at))
        XCTAssertEqual(row(rows, "u1")[1] as? String, "k1")
    }

    func testNobodyElseThereIsNoRowOfTheRoom() async throws {
        try await store.addRoomTime(here([]), endAt: at, ms: 30_000)
        let rows = try await rooms()
        XCTAssertTrue(rows.isEmpty)
    }

    func testAStretchOverMidnightIsCutBetweenTheTwoDaysForThePeopleAsForTheSongs() async throws {
        let offset = RecapDays.offset(at: at)
        let midnight = ((at + offset) / 86_400_000 + 1) * 86_400_000 - offset
        try await store.addRoomTime(here([("u1", "Ann")]), endAt: midnight + 20_000, ms: 50_000)
        let rows = try await rooms().filter { ($0[2] as? String) == "u1" }.sorted { ($0[0] as! String) < ($1[0] as! String) }
        XCTAssertEqual(rows.map { $0[4] as! Int64 }, [30_000, 20_000])
    }

    func testANameThatIsEmptyDoesNotTakeTheNameThatWasThere() async throws {
        try await store.addRoomTime(here([("u1", "Ann")], name: "Family"), endAt: at, ms: 10_000)
        try await store.addRoomTime(here([("u1", "")], name: ""), endAt: at + 20_000, ms: 10_000)
        try await store.addRoomTime(here([("u1", "Ann M.")]), endAt: at + 40_000, ms: 10_000)
        let rows = try await rooms()
        XCTAssertEqual(row(rows, "")[3] as? String, "Family")
        XCTAssertEqual(row(rows, "u1")[3] as? String, "Ann M.")
        XCTAssertEqual(row(rows, "u1")[4] as? Int64, 30_000)
    }

    func testASongThatWasHeardIsOneMoreForWhoPutItOnTheQueue() async throws {
        try await store.addRoomAdded("k1", Together.Person(id: "u1", name: "Ann"), at: at)
        try await store.addRoomAdded("k1", Together.Person(id: "u1", name: "Ann"), at: at + 1_000)
        try await store.addRoomAdded("k1", Together.Person(id: Together.me, name: "Me"), at: at)
        let rows = try await rooms()
        XCTAssertEqual(row(rows, "u1")[5] as? Int64, 2)
        XCTAssertEqual(row(rows, "u1")[4] as? Int64, 0)
        XCTAssertEqual(row(rows, "me")[5] as? Int64, 1)
    }

    func testWithTheSwitchOffNoRoomIsWrittenEither() async throws {
        try await store.setRecapRecording(false)
        try await store.addRoomTime(here([("u1", "Ann")]), endAt: at, ms: 10_000)
        try await store.addRoomAdded("k1", Together.Person(id: "u1", name: "Ann"), at: at)
        let rows = try await rooms()
        XCTAssertTrue(rows.isEmpty)
    }

    func testClearingTheStatisticsForgetsTheRoomsToo() async throws {
        try await store.addRoomTime(here([("u1", "Ann")]), endAt: at, ms: 10_000)
        try await store.recapClear()
        let rows = try await rooms()
        XCTAssertTrue(rows.isEmpty)
    }

    func testOnlyTheRoomsOfTheDaysAskedForComeBack() async throws {
        let later = at + 5 * 86_400_000
        try await store.addRoomTime(here([("u1", "Ann")]), endAt: at, ms: 10_000)
        try await store.addRoomTime(here([("u2", "Binh")]), endAt: later, ms: 10_000)
        let rows = try await store.recapRows(from: later - 3_600_000, to: later + 3_600_000).rooms
        XCTAssertEqual(Set(rows.map { $0[2] as! String }), ["", "u2"])
    }
}
