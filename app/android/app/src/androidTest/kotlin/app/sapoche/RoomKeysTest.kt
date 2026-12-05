package app.sapoche

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import javax.crypto.KeyGenerator

/** RoomKeys: loads the wrapper key once and serves repeated reads from memory; writes and removals keep the cache current. */
class RoomKeysTest {

    private lateinit var context: Context

    @Before
    fun setup() {
        context = ApplicationProvider.getApplicationContext()
        context.getSharedPreferences("room_keys_test", Context.MODE_PRIVATE).edit().clear().commit()
    }

    @Test
    fun cachesWrapperAndUnwrappedSecretsAndUpdatesOnPutOrRemove() {
        val prefs = context.getSharedPreferences("room_keys_test", Context.MODE_PRIVATE)
        val softwareKey = KeyGenerator.getInstance("AES").apply { init(256) }.generateKey()
        var wrapperLoads = 0
        val keys = RoomKeys(prefs) {
            wrapperLoads++
            softwareKey
        }

        val secret1 = ByteArray(32) { (it + 1).toByte() }
        keys.put("abc123", secret1)
        assertEquals(1, wrapperLoads)
        assertTrue(keys.has("ABC123"))

        // Served from memory without touching the wrapper again
        repeat(10) {
            assertArrayEquals(secret1, keys.get("abc123"))
        }
        assertEquals(1, wrapperLoads)

        // Cold read with a fresh instance loads wrapper once, decrypts once, then hits memory
        var coldWrapperLoads = 0
        val cold = RoomKeys(prefs) {
            coldWrapperLoads++
            softwareKey
        }
        assertArrayEquals(secret1, cold.get("ABC123"))
        assertArrayEquals(secret1, cold.get("abc123"))
        assertEquals(1, coldWrapperLoads)

        // Replacing updates the cache immediately
        val secret2 = ByteArray(32) { (it + 40).toByte() }
        cold.put("ABC123", secret2)
        assertArrayEquals(secret2, cold.get("ABC123"))

        // Removing clears both prefs and cache
        cold.remove("ABC123")
        assertFalse(cold.has("ABC123"))
        assertNull(cold.get("ABC123"))
    }

    @Test
    fun retriesWrapperLoadAfterTransientFailure() {
        val prefs = context.getSharedPreferences("room_keys_test", Context.MODE_PRIVATE)
        val softwareKey = KeyGenerator.getInstance("AES").apply { init(256) }.generateKey()
        var attempts = 0
        val keys = RoomKeys(prefs) {
            attempts++
            if (attempts == 1) null else softwareKey
        }

        val secret1 = ByteArray(32) { (it + 3).toByte() }
        keys.put("r1", secret1)
        assertEquals(1, attempts)
        // Stored as plain: because wrapper was transiently unavailable
        assertTrue(prefs.getString("R1", "")!!.startsWith("plain:"))

        // Next put retries loading the wrapper, succeeds, and caches it
        val secret2 = ByteArray(32) { (it + 9).toByte() }
        keys.put("r2", secret2)
        assertEquals(2, attempts)
        assertFalse(prefs.getString("R2", "")!!.startsWith("plain:"))

        // Further puts reuse the cached wrapper without calling loadWrapper again
        keys.put("r3", secret1)
        assertEquals(2, attempts)
    }
}
