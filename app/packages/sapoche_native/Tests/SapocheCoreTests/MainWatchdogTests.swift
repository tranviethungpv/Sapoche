import Foundation
import XCTest
@testable import SapocheCore

final class MainWatchdogTests: XCTestCase {
    func testFastMainThreadWritesNothing() {
        var lines: [String] = []
        let dog = MainWatchdog(
            postMain: { block in block() },
            nowMs: { 1_000 },
            report: { lines.append($0) },
            thresholdMs: 20,
            cooldownMs: 10_000,
            maxWaitMs: 30
        )
        dog.probeOnce()
        XCTAssertTrue(lines.isEmpty)
    }

    func testStalledMainThreadReportsWithActiveHintAndRespectsCooldown() {
        var now: Int64 = 1_000
        var lines: [String] = []
        let dog = MainWatchdog(
            postMain: { _ in /* never runs */ },
            nowMs: {
                let current = now
                now += 250
                return current
            },
            report: { lines.append($0) },
            thresholdMs: 20,
            cooldownMs: 10_000,
            maxWaitMs: 20
        )
        dog.activeHint = "bridge.exportBackup"
        dog.probeOnce()
        XCTAssertEqual(lines.count, 1)
        XCTAssertEqual(lines[0], "the main thread was held for 250ms: bridge.exportBackup")

        // Still inside the 10 s cooldown: suppressed
        dog.probeOnce()
        XCTAssertEqual(lines.count, 1)

        // Past the cooldown: reports again with default detail when hint is cleared
        dog.activeHint = nil
        now += 10_000
        dog.probeOnce()
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines[1], "the main thread was held for 250ms: main")
    }
}
