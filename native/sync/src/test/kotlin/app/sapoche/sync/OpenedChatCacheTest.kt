package app.sapoche.sync

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** OpenedChatCache: avoids decrypting sealed messages again on screen return while keeping outer updates (like reactions). */
class OpenedChatCacheTest {

    private fun sealed(id: Long, room: String, secret: ByteArray, text: String, rx: Map<String, String> = emptyMap()): ChatMessage {
        val (ct, pv) = ChatCipher.sealMessage(secret, room, "alice", text, null)
        return ChatMessage(id = id, by = "alice", name = "Alice", text = "", at = 1_000L + id, rx = rx, ct = ct, pv = pv)
    }

    @Test
    fun secondPassUsesMemoryAndDoesNotDecryptAgain() {
        val secret = ChatCipher.newSecret()
        val room = "ABC123"
        val cache = OpenedChatCache()
        val messages = (1L..5L).map { sealed(it, room, secret, "Secret words $it") }

        var decryptCalls = 0
        val first = cache.openAll(room, messages) { m ->
            decryptCalls++
            ChatCipher.openMessage(secret, room, m)
        }
        assertEquals(5, first.sealed)
        assertEquals(0, first.fromMemory)
        assertEquals(5, decryptCalls)
        assertEquals("Secret words 3", first.messages[2].text)

        val second = cache.openAll(room, messages) { m ->
            decryptCalls++
            ChatCipher.openMessage(secret, room, m)
        }
        assertEquals(5, second.sealed)
        assertEquals(5, second.fromMemory)
        assertEquals(5, decryptCalls)
        assertEquals("Secret words 3", second.messages[2].text)
    }

    @Test
    fun reactionUpdateHitsCacheWhileKeepingNewReactions() {
        val secret = ChatCipher.newSecret()
        val room = "ABC123"
        val cache = OpenedChatCache()
        val original = sealed(1L, room, secret, "Hello")

        var decryptCalls = 0
        cache.open(room, original) { m -> decryptCalls++; ChatCipher.openMessage(secret, room, m) }

        val reacted = original.copy(rx = mapOf("bob" to "fire"))
        val (opened, fromMemory) = cache.open(room, reacted) { m -> decryptCalls++; ChatCipher.openMessage(secret, room, m) }
        assertTrue(fromMemory)
        assertEquals(1, decryptCalls)
        assertEquals("Hello", opened.text)
        assertEquals(mapOf("bob" to "fire"), opened.rx)
    }

    @Test
    fun clearAndKeyChangeReopenMessages() {
        val wrong = ChatCipher.newSecret()
        val right = ChatCipher.newSecret()
        val room = "ABC123"
        val cache = OpenedChatCache()
        val msg = sealed(1L, room, right, "Private message")

        // Locked messages are never cached
        val (locked, fromMem1) = cache.open(room, msg) { m -> ChatCipher.openMessage(wrong, room, m) }
        assertFalse(fromMem1)
        assertTrue(locked.locked)

        // Once the right key arrives it opens and caches
        val (opened, fromMem2) = cache.open(room, msg) { m -> ChatCipher.openMessage(right, room, m) }
        assertFalse(fromMem2)
        assertFalse(opened.locked)
        assertEquals("Private message", opened.text)

        // Clearing forces decryption again
        cache.clear()
        var decryptCalls = 0
        val (reopened, fromMem3) = cache.open(room, msg) { m -> decryptCalls++; ChatCipher.openMessage(right, room, m) }
        assertFalse(fromMem3)
        assertEquals(1, decryptCalls)
        assertEquals("Private message", reopened.text)
    }
}
