package app.sapoche.sync

import java.security.MessageDigest

/**
 * Who a person listens with, for the listening statistics (Recap, "Listening together"): which room it is, in a form that is
 * the same on every device of the person and is not the room's code; who is there and listening along; and who put a song on
 * the queue. Pure, so that it is the same here, in `Together.swift` and in `together.dart`, which read the same cases
 * (`together_vectors.json`).
 */
object Together {
    /** The row of the statistics that is about this person themself, since the id they have in a room is one device's. */
    const val ME = "me"

    /** The row of the statistics that is about the room itself. */
    const val ROOM = ""

    /** [id] is the public id of a member of the room, and [name] what they were called when it was seen. */
    data class Person(val id: String, val name: String)

    /** The room and the people in it who listen along with this device. [others] is empty when nobody does. */
    data class Here(val key: String, val roomName: String, val others: List<Person>)

    /**
     * What the statistics call the room with this code: the first 16 hexadecimal digits of SHA-256 of `sapoche-recap-room:`
     * and the code. It is not the code and cannot be turned back into it by looking at the statistics, which can be seen by
     * the people they are shown to, but it is the same for every device that was in the room.
     */
    fun roomKey(code: String): String {
        val hash = MessageDigest.getInstance("SHA-256").digest("sapoche-recap-room:$code".toByteArray(Charsets.UTF_8))
        return hash.take(8).joinToString("") { "%02x".format(it) }
    }

    /**
     * The room [code] (called [roomName] if it has a name) as [you] see it: the [members] other than this device who are
     * there (not [Member.away]) and listen with the room (not [Member.solo]), by id so that the same room always reads the
     * same. Nobody when this device listens on its own ([solo]).
     */
    fun here(code: String, roomName: String?, you: String?, solo: Boolean, members: List<Member>): Here {
        val others = if (solo) emptyList() else members.filter { it.id != you && !it.away && !it.solo }.sortedBy { it.id }.map { Person(it.id, it.name) }
        return Here(roomKey(code), roomName.orEmpty(), others)
    }

    /**
     * Who put the song [addedBy] on the queue, as the statistics tell it: [ME] for this device, a member by their id and
     * name, nobody for what autoplay put there or for somebody who is no longer in the room (their name is no longer known).
     */
    fun adder(addedBy: String, auto: Boolean, you: String?, members: List<Member>): Person? {
        if (auto || addedBy.isEmpty()) return null
        val member = members.firstOrNull { it.id == addedBy } ?: return null
        return if (addedBy == you) Person(ME, member.name) else Person(addedBy, member.name)
    }
}
