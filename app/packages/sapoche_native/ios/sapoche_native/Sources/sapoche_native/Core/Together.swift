import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// Who a person listens with, for the listening statistics (Recap, "Listening together"): which room it is, in a form that is
/// the same on every device of the person and is not the room's code; who is there and listening along; and who put a song on
/// the queue. Pure, so that it is the same here, in `Together.kt` and in `together.dart`, which read the same cases
/// (`together_vectors.json`).
enum Together {
    /// The row of the statistics that is about this person themself, since the id they have in a room is one device's.
    static let me = "me"

    /// The row of the statistics that is about the room itself.
    static let room = ""

    /// `id` is the public id of a member of the room, and `name` what they were called when it was seen.
    struct Person: Equatable {
        var id: String
        var name: String
    }

    /// The room and the people in it who listen along with this device. `others` is empty when nobody does.
    struct Here: Equatable {
        var key: String
        var roomName: String
        var others: [Person]
    }

    /// What the statistics call the room with this code: the first 16 hexadecimal digits of SHA-256 of `sapoche-recap-room:`
    /// and the code. It is not the code and cannot be turned back into it by looking at the statistics, which can be seen by
    /// the people they are shown to, but it is the same for every device that was in the room.
    static func roomKey(_ code: String) -> String {
        SHA256.hash(data: Data("sapoche-recap-room:\(code)".utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// The room `code` (called `roomName` if it has a name) as `you` see it: the `members` other than this device who are
    /// there (not away) and listen with the room (not solo), by id so that the same room always reads the same. Nobody when
    /// this device listens on its own (`solo`).
    static func here(code: String, roomName: String?, you: String?, solo: Bool, members: [Member]) -> Here {
        let others = solo ? [] : members.filter { $0.id != you && !$0.away && !$0.solo }.sorted { $0.id < $1.id }.map { Person(id: $0.id, name: $0.name) }
        return Here(key: roomKey(code), roomName: roomName ?? "", others: others)
    }

    /// Who put the song `addedBy` on the queue, as the statistics tell it: `me` for this device, a member by their id and
    /// name, nobody for what autoplay put there or for somebody who is no longer in the room (their name is no longer known).
    static func adder(addedBy: String, auto: Bool, you: String?, members: [Member]) -> Person? {
        if auto || addedBy.isEmpty { return nil }
        guard let member = members.first(where: { $0.id == addedBy }) else { return nil }
        return Person(id: addedBy == you ? me : addedBy, name: member.name)
    }
}
