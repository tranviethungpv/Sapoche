package app.sapoche

import android.content.Context
import android.content.SharedPreferences
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * The secrets of the rooms whose chat is end-to-end encrypted, by room code (see [app.sapoche.sync.ChatCipher]). Each is
 * kept sealed with a key that lives in the Android Keystore and never leaves it; where the Keystore will not give one, the
 * secret is kept as it is in the app's private storage, which is no worse than the rest of what the app keeps.
 *
 * Unwrapped secrets and the Keystore wrapper handle are cached in memory for the session so repeated chat operations do not
 * hit Keystore IPC on the main thread; [put], [remove] and [clearCache] keep the cache in sync.
 */
class RoomKeys internal constructor(
    private val prefs: SharedPreferences,
    private val loadWrapper: () -> SecretKey? = ::loadAndroidKeystoreWrapper,
) {
    constructor(context: Context) : this(context.getSharedPreferences("room_keys", Context.MODE_PRIVATE))

    private val lock = Any()
    private var wrapperLoaded = false
    private var cachedWrapper: SecretKey? = null
    private val cache = HashMap<String, ByteArray?>()

    private fun wrapper(): SecretKey? = synchronized(lock) {
        if (!wrapperLoaded) {
            cachedWrapper = loadWrapper()
            wrapperLoaded = true
        }
        cachedWrapper
    }

    fun has(room: String): Boolean {
        val key = room.uppercase()
        synchronized(lock) {
            if (cache.containsKey(key)) return cache[key] != null
        }
        return prefs.contains(key)
    }

    fun get(room: String): ByteArray? {
        val key = room.uppercase()
        synchronized(lock) {
            if (cache.containsKey(key)) return cache[key]?.copyOf()
        }
        val saved = prefs.getString(key, null)
        if (saved == null) {
            synchronized(lock) { cache[key] = null }
            return null
        }
        val opened = try {
            if (saved.startsWith(PLAIN)) {
                Base64.decode(saved.removePrefix(PLAIN), FLAGS)
            } else {
                val bytes = Base64.decode(saved, FLAGS)
                val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                cipher.init(Cipher.DECRYPT_MODE, wrapper() ?: return null, GCMParameterSpec(128, bytes.copyOfRange(0, IV_BYTES)))
                cipher.doFinal(bytes, IV_BYTES, bytes.size - IV_BYTES)
            }
        } catch (_: Exception) {
            null
        }
        if (opened != null) {
            synchronized(lock) { cache[key] = opened.copyOf() }
        }
        return opened?.copyOf()
    }

    fun put(room: String, secret: ByteArray) {
        val key = room.uppercase()
        val copy = secret.copyOf()
        val value = try {
            val wrap = wrapper()
            if (wrap == null) {
                PLAIN + Base64.encodeToString(copy, FLAGS)
            } else {
                val iv = ByteArray(IV_BYTES).also(SecureRandom()::nextBytes)
                val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                cipher.init(Cipher.ENCRYPT_MODE, wrap, GCMParameterSpec(128, iv))
                Base64.encodeToString(iv + cipher.doFinal(copy), FLAGS)
            }
        } catch (_: Exception) {
            PLAIN + Base64.encodeToString(copy, FLAGS)
        }
        prefs.edit().putString(key, value).apply()
        synchronized(lock) { cache[key] = copy }
    }

    fun remove(room: String) {
        val key = room.uppercase()
        prefs.edit().remove(key).apply()
        synchronized(lock) { cache[key] = null }
    }

    fun clearCache() {
        synchronized(lock) { cache.clear() }
    }

    private companion object {
        const val ALIAS = "sapoche.roomkeys"
        const val IV_BYTES = 12
        const val PLAIN = "plain:"
        const val FLAGS = Base64.NO_WRAP or Base64.NO_PADDING

        fun loadAndroidKeystoreWrapper(): SecretKey? =
            try {
                val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
                (store.getKey(ALIAS, null) as? SecretKey) ?: KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
                    .apply {
                        init(
                            KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                                .setKeySize(256)
                                .build(),
                        )
                    }.generateKey()
            } catch (_: Exception) {
                null
            }
    }
}
