package app.sapoche

import android.content.Context
import android.net.Uri
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.BaseDataSource
import androidx.media3.datasource.ByteArrayDataSource
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.HttpDataSource
import androidx.media3.datasource.ResolvingDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.test.core.app.ApplicationProvider
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/** A real player, and addresses that break: the song loaded in advance gets a fresh one before its turn comes. */
@androidx.annotation.OptIn(UnstableApi::class)
class PatientLoadErrorPolicyTest {

    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = ApplicationProvider.getApplicationContext<Context>()

    /** Which address of a song is the current one; a refresh goes on to the next. */
    private val address = ConcurrentHashMap<String, Int>()
    private val done = CountDownLatch(1)
    private var problem: PlaybackException? = null
    private lateinit var player: ExoPlayer

    /** Reads [song] from any address, but answers 403 from byte [breaksAt] on while the address is older than [goodFrom]. */
    private class Breaking(private val song: ByteArray, private val goodFrom: Int, private val breaksAt: Int) : BaseDataSource(true) {
        private val whole = ByteArrayDataSource(song)
        private var left = Int.MAX_VALUE
        private lateinit var spec: DataSpec

        override fun open(dataSpec: DataSpec): Long {
            spec = dataSpec
            val broken = dataSpec.uri.lastPathSegment!!.toInt() < goodFrom
            left = if (broken) breaksAt - dataSpec.position.toInt() else Int.MAX_VALUE
            if (left <= 0) throw refused()
            return whole.open(dataSpec)
        }

        override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
            if (left <= 0) throw refused()
            return whole.read(buffer, offset, minOf(length, left)).also { if (it > 0) left -= it }
        }

        override fun getUri(): Uri? = whole.uri
        override fun close() = whole.close()
        private fun refused() = HttpDataSource.InvalidResponseCodeException(403, "Forbidden", null, emptyMap(), spec, ByteArray(0))
    }

    /** Plays one good second, then a song whose addresses before [goodFrom] break at [breaksAt]. */
    private fun play(goodFrom: Int, breaksAt: Int): Boolean {
        val songs = mapOf("first" to 0, "second" to goodFrom)
        val sources = DataSource.Factory {
            var current: DataSource? = null
            val routed = object : BaseDataSource(true) {
                override fun open(dataSpec: DataSpec): Long =
                    Breaking(SECOND_OF_SILENCE, songs.getValue(dataSpec.uri.host!!), breaksAt).also { current = it }.open(dataSpec)
                override fun read(buffer: ByteArray, offset: Int, length: Int) = current!!.read(buffer, offset, length)
                override fun getUri(): Uri? = current?.uri
                override fun close() { current?.close() }
            }
            ResolvingDataSource(routed) { spec ->
                val id = spec.uri.schemeSpecificPart
                spec.withUri(Uri.parse("https://$id/${address.getOrDefault(id, 0)}"))
            }
        }
        val policy = PatientLoadErrorPolicy { id -> address.merge(id, 1, Int::plus) }
        instrumentation.runOnMainSync {
            player = ExoPlayer.Builder(context).setMediaSourceFactory(DefaultMediaSourceFactory(sources).setLoadErrorHandlingPolicy(policy)).build()
            player.addListener(object : Player.Listener {
                override fun onPlaybackStateChanged(state: Int) {
                    if (state == Player.STATE_ENDED) done.countDown()
                }

                override fun onPlayerError(error: PlaybackException) {
                    problem = error
                    done.countDown()
                }
            })
            songs.keys.forEach { player.addMediaItem(MediaItem.fromUri("${SapocheMediaSourceFactory.AUDIO_SCHEME}:$it")) }
            player.prepare()
            player.play()
        }
        return done.await(20, TimeUnit.SECONDS)
    }

    @After
    fun release() = instrumentation.runOnMainSync { player.release() }

    @Test
    fun aRefusedSongIsReadFromAFreshAddressWithoutAnError() {
        assertTrue(play(goodFrom = 1, breaksAt = 0))
        assertNull(problem)
        assertEquals(mapOf("second" to 1), address.toMap())
    }

    @Test
    fun anAddressThatBreaksInTheMiddleIsGoneOnFromThere() {
        assertTrue(play(goodFrom = 2, breaksAt = SECOND_OF_SILENCE.size / 2))
        assertNull(problem)
        assertEquals(mapOf("second" to 2), address.toMap())
    }

    @Test
    fun aSongThatIsAlwaysRefusedFailsAfterAFewAddresses() {
        assertTrue(play(goodFrom = Int.MAX_VALUE, breaksAt = 0))
        assertEquals(PlaybackException.ERROR_CODE_IO_BAD_HTTP_STATUS, problem?.errorCode)
        assertEquals(mapOf("second" to 3), address.toMap())
    }

    private companion object {
        const val RATE = 44_100

        /** One second of silence, as a WAV file. */
        val SECOND_OF_SILENCE: ByteArray = ByteBuffer.allocate(44 + RATE * 2).order(ByteOrder.LITTLE_ENDIAN).apply {
            put("RIFF".toByteArray()).putInt(36 + RATE * 2).put("WAVEfmt ".toByteArray()).putInt(16)
            putShort(1).putShort(1).putInt(RATE).putInt(RATE * 2).putShort(2).putShort(16)
            put("data".toByteArray()).putInt(RATE * 2)
        }.array()
    }
}
