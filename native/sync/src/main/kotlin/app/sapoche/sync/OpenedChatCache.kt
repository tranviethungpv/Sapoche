package app.sapoche.sync

import kotlinx.serialization.json.JsonObject

/**
 * In-memory cache of already-opened sealed chat messages for one room, keyed by message id and ciphertext.
 *
 * Only the decrypted payload (`text`, `re`, `x`) is cached so outer fields that change later (such as reactions `rx` in a
 * `chat.update`) are always taken from the incoming message. Cleared when leaving the room or when the room's secret changes.
 */
class OpenedChatCache(private val maxEntries: Int = 256) {
    private data class Payload(val ct: String, val text: String, val re: ChatQuote?, val x: JsonObject?)

    data class Batch(val messages: List<ChatMessage>, val sealed: Int, val fromMemory: Int)

    private var room: String? = null
    private val entries = LinkedHashMap<Long, Payload>()

    @Synchronized
    fun open(room: String, message: ChatMessage, decrypt: (ChatMessage) -> ChatMessage?): Pair<ChatMessage, Boolean> {
        val ct = message.ct ?: return message to false
        if (this.room != room) {
            entries.clear()
            this.room = room
        }
        val cached = entries[message.id]
        if (cached != null && cached.ct == ct) {
            return message.copy(text = cached.text, re = cached.re, x = cached.x, locked = false) to true
        }
        val opened = decrypt(message)
        if (opened != null && !opened.locked) {
            entries[message.id] = Payload(ct, opened.text, opened.re, opened.x)
            while (entries.size > maxEntries) {
                val oldest = entries.entries.iterator().next().key
                entries.remove(oldest)
            }
            return opened to false
        }
        return message.copy(text = "", re = null, locked = true) to false
    }

    @Synchronized
    fun openAll(room: String, messages: List<ChatMessage>, decrypt: (ChatMessage) -> ChatMessage?): Batch {
        var sealed = 0
        var fromMemory = 0
        val out = ArrayList<ChatMessage>(messages.size)
        for (m in messages) {
            if (m.ct != null) sealed++
            val (opened, cached) = open(room, m, decrypt)
            if (cached) fromMemory++
            out.add(opened)
        }
        return Batch(out, sealed, fromMemory)
    }

    @Synchronized
    fun clear() {
        entries.clear()
        room = null
    }
}
