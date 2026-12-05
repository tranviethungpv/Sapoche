import Foundation
import XCTest
@testable import SapocheCore

/// Secret store that counts how many times `secret(for:)` is called, to verify memory caching in GroupController.
private final class CountingSecrets: RoomSecretStore, @unchecked Sendable {
    private var values: [String: Data] = [:]
    var reads = 0

    func secret(for room: String) -> Data? {
        reads += 1
        return values[room.uppercased()]
    }

    func save(_ secret: Data, for room: String) {
        values[room.uppercased()] = secret
    }
}

@MainActor
final class OpenedChatCacheTests: XCTestCase {
    func testChatSeenUsesMemoryCacheLogsCountsWithoutPlaintextAndReopensOnKeyChange() async throws {
        let time = VirtualTime()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("chat-cache-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let prefs = MemoryStore()
        ServerConfig(server: "https://room.example", key: "k").save(to: prefs)
        let secrets = CountingSecrets()
        let room = "SEAL01"
        let rightKey = ChatCipher.newSecret()
        secrets.save(rightKey, for: room)

        let sockets = FakeSockets()
        let controller = GroupController(
            engine: FakePlayer(time: time),
            prefs: prefs,
            queueFile: QueueFile(url: dir.appendingPathComponent("q.json")),
            config: { ServerConfig.load(prefs) },
            time: time,
            sockets: sockets,
            secrets: secrets
        )
        defer { controller.release() }

        controller.join(code: room, name: "Phone", create: false)
        await time.advance(10)
        let socket = try XCTUnwrap(sockets.opened.last)
        socket.open()
        socket.receive(#"{"t":"state","serverNow":1,"you":"me","protocol":13,"state":{"queue":[],"index":0,"phase":"idle","startedAt":0,"positionMs":0,"epoch":1},"members":[]}"#)

        let secretPhrase = "top-secret-chat-words-98765"
        let s1 = try XCTUnwrap(ChatCipher.sealMessage(secret: rightKey, room: room, by: "u1", text: "\(secretPhrase)-1", quote: nil))
        let s2 = try XCTUnwrap(ChatCipher.sealMessage(secret: rightKey, room: room, by: "u1", text: "\(secretPhrase)-2", quote: nil))
        let history = JSONText.encode([
            "t": "chat.history",
            "more": false,
            "receipts": [:] as [String: Any],
            "msgs": [
                ["id": 1, "by": "u1", "name": "Alice", "text": "", "at": 1000, "ct": s1.ct, "pv": s1.pv],
                ["id": 2, "by": "u1", "name": "Alice", "text": "", "at": 1001, "ct": s2.ct, "pv": s2.pv],
            ],
        ])
        socket.receive(history)

        // First chatSeen after history should serve all 2 messages from memory with 0 extra secret reads
        let readsBefore = secrets.reads
        EventLog.shared.clear()
        let seen = try XCTUnwrap(controller.chatSeen())
        XCTAssertEqual(seen.messages.map(\.text), ["\(secretPhrase)-1", "\(secretPhrase)-2"])
        XCTAssertEqual(secrets.reads, readsBefore)

        // Diary line logs counts and never leaks chat content
        let lines = EventLog.shared.lines()
        let summary = lines.first { $0.contains("[chat]") && $0.contains("opened 2 sealed messages") }
        XCTAssertNotNil(summary, "expected chat summary line in \(lines)")
        XCTAssertTrue(summary?.contains("(2 from memory)") == true)
        XCTAssertFalse(lines.joined(separator: "\n").contains(secretPhrase))

        // Reaction update hits cache while preserving updated rx
        let readsBeforeUpdate = secrets.reads
        let update = JSONText.encode([
            "t": "chat.update",
            "msg": ["id": 1, "by": "u1", "name": "Alice", "text": "", "at": 1000, "ct": s1.ct, "pv": s1.pv, "rx": ["u2": "fire"]],
        ])
        socket.receive(update)
        let afterReact = try XCTUnwrap(controller.chatSeen())
        XCTAssertEqual(afterReact.messages[0].text, "\(secretPhrase)-1")
        XCTAssertEqual(afterReact.messages[0].rx, ["u2": "fire"])
        XCTAssertEqual(secrets.reads, readsBeforeUpdate)

        // Key change invalidates the cache so messages are re-opened against the new key
        let wrongKey = ChatCipher.newSecret()
        secrets.save(wrongKey, for: room)
        controller.roomSecretChanged(room)
        let afterBadKey = try XCTUnwrap(controller.chatSeen())
        XCTAssertTrue(afterBadKey.messages.allSatisfy(\.locked))

        // Restoring the right key reopens them again
        secrets.save(rightKey, for: room)
        controller.roomSecretChanged(room)
        let afterGoodKey = try XCTUnwrap(controller.chatSeen())
        XCTAssertEqual(afterGoodKey.messages.map(\.text), ["\(secretPhrase)-1", "\(secretPhrase)-2"])
    }
}
