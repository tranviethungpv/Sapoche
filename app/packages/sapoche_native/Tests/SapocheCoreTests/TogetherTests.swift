import XCTest
@testable import SapocheCore

/// The cases are shared with Kotlin and Dart (`together_vectors.json`): the three must tell the same room and the same people.
final class TogetherTests: XCTestCase {
    private func vectors() throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: fixture("together_vectors")) as! [String: Any]
    }

    private func members(_ of: [String: Any]) -> [Member] {
        (of["members"] as! [[String: Any]]).map {
            Member(id: $0["id"] as! String, name: $0["name"] as! String, ready: true, solo: $0["solo"] as? Bool ?? false, away: $0["away"] as? Bool ?? false)
        }
    }

    private func text(_ value: Any?) -> String? { value is NSNull ? nil : value as? String }

    func testARoomCodeGivesTheSameKeyAsOnTheOtherSidesAndNotItself() throws {
        for item in try vectors()["keys"] as! [[String: String]] {
            let code = item["code"]!
            XCTAssertEqual(Together.roomKey(code), item["key"], code)
            XCTAssertNotEqual(Together.roomKey(code), code)
            XCTAssertEqual(Together.roomKey(code).count, 16)
        }
    }

    func testEveryCaseOfWhoListensAlongComesOutTheSame() throws {
        for item in try vectors()["here"] as! [[String: Any]] {
            let name = item["name"] as! String
            let got = Together.here(code: item["code"] as! String, roomName: text(item["roomName"]), you: text(item["you"]),
                                    solo: item["solo"] as! Bool, members: members(item))
            let expect = item["expect"] as! [String: Any]
            XCTAssertEqual(got.key, expect["key"] as? String, name)
            XCTAssertEqual(got.roomName, expect["roomName"] as? String, name)
            XCTAssertEqual(got.others.map { [$0.id, $0.name] }, expect["others"] as! [[String]], name)
        }
    }

    func testEveryCaseOfWhoPutASongOnComesOutTheSame() throws {
        for item in try vectors()["adder"] as! [[String: Any]] {
            let name = item["name"] as! String
            let got = Together.adder(addedBy: item["addedBy"] as! String, auto: item["auto"] as! Bool, you: text(item["you"]), members: members(item))
            if item["expect"] is NSNull {
                XCTAssertNil(got, name)
            } else {
                XCTAssertEqual(got.map { [$0.id, $0.name] }, item["expect"] as? [String], name)
            }
        }
    }
}
