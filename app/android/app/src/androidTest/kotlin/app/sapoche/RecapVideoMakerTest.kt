package app.sapoche

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import androidx.test.core.app.ApplicationProvider
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.File

/**
 * The video of the Recap: pictures one after the other, 1080 x 1920, H.264, and a song under them when there is one to be had.
 * The song comes from the network, so a test that asks for one accepts both ends (with it, or made again without it) and
 * says what it found; what must hold either way is a video that plays and is as long as it should be.
 */
class RecapVideoMakerTest {

    private val context = ApplicationProvider.getApplicationContext<Context>()
    private val maker = RecapVideoMaker(context)

    @After
    fun clean() {
        File(context.cacheDir, RecapVideoMaker.FOLDER).deleteRecursively()
    }

    /** A picture of the size the Recap makes, in a colour of its own so that the pictures are told apart. */
    private fun picture(color: Int): ByteArray {
        val bitmap = Bitmap.createBitmap(RecapVideoMaker.WIDTH, RecapVideoMaker.HEIGHT, Bitmap.Config.ARGB_8888)
        Canvas(bitmap).drawColor(color)
        return ByteArrayOutputStream().also { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }.toByteArray().also { bitmap.recycle() }
    }

    private fun frames(n: Int) = List(n) { picture(if (it % 2 == 0) Color.rgb(200, 40, 90) else Color.rgb(30, 60, 160)) }

    private fun tracks(path: String): List<String> {
        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(path)
            return (0 until extractor.trackCount).map { extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME).orEmpty() }
        } finally {
            extractor.release()
        }
    }

    /** The size the video is shown at: an encoder may write it lying down and say so in the rotation, as every phone camera does. */
    private fun shown(path: String): Pair<Int, Int> {
        var w = facts(path, MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)!!.toInt()
        var h = facts(path, MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)!!.toInt()
        val turn = facts(path, MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
        if (turn == 90 || turn == 270) w = h.also { h = w }
        return w to h
    }

    private fun facts(path: String, key: Int): String? {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(path)
            retriever.extractMetadata(key)
        } finally {
            retriever.release()
        }
    }

    @Test
    fun picturesBecomeAVideoOfTheRightSizeAndLengthWithNoSoundWhenThereIsNoSong() = runBlocking {
        val made = maker.make(frames(3), holdMs = 1_000, videoId = null, startMs = 0)
        assertFalse(made.music)
        assertTrue(File(made.path).length() > 0)
        assertEquals(1080 to 1920, shown(made.path))
        // Three seconds, give or take the frame the encoder ends on
        assertTrue("length ${made.durMs}", made.durMs in 2_700..3_600)
        val kinds = tracks(made.path)
        assertTrue(kinds.toString(), kinds.any { it.startsWith("video/") })
        assertFalse(kinds.toString(), kinds.any { it.startsWith("audio/") })
    }

    @Test
    fun theVideoBeforeIsGoneWhenTheNextIsMade() = runBlocking {
        val first = maker.make(frames(3), 1_000, null, 0)
        val second = maker.make(frames(3), 1_000, null, 0)
        assertFalse(File(first.path).exists())
        assertTrue(File(second.path).exists())
        assertEquals(listOf(File(second.path).name), File(context.cacheDir, RecapVideoMaker.FOLDER).list()!!.toList())
    }

    @Test
    fun aSongThatCannotBeHadLeavesAVideoWithoutIt() = runBlocking {
        // Not an id of anything: the stream cannot be found, so the video is made again without it
        val made = maker.make(frames(3), 1_000, "not-a-video", 30_000)
        assertFalse("a song that is not there is not under the video", made.music)
        assertEquals(1080 to 1920, shown(made.path))
        assertFalse(tracks(made.path).any { it.startsWith("audio/") })
    }

    @Test
    fun aSongThatCanBeHadIsUnderTheVideoAndOnlyThen() = runBlocking {
        // A song that has been on YouTube for years; with no network the test says so and the video is still checked
        val made = maker.make(frames(3), 2_000, "jNQXAC9IVRw", 1_000)
        val audio = tracks(made.path).any { it.startsWith("audio/") }
        EventLog.d("video", "test: song under the video = ${made.music}, audio track = $audio, ${made.durMs}ms")
        assertEquals("the answer says what the file holds", made.music, audio)
        assertTrue("length ${made.durMs}", made.durMs in 5_500..7_000)
        assertEquals(1080 to 1920, shown(made.path))
    }

    @Test
    fun stoppingItEndsTheRunWithTheCodeThatSaysSoAndLeavesNothingBehind() = runBlocking {
        // Build the PNGs first so cancel lands while make() is actually encoding, not while frames() is still writing
        val pics = frames(10)
        val run = async(Dispatchers.Default) { runCatching { maker.make(pics, 2_000, null, 0) } }
        delay(800)
        maker.cancel()
        val outcome = withTimeout(60_000) { run.await() }
        val failure = outcome.exceptionOrNull()
        assertTrue("it was stopped: $outcome", failure is RecapVideoMaker.Failure)
        assertEquals(RecapVideoMaker.CANCELLED, (failure as RecapVideoMaker.Failure).code)
        val left = File(context.cacheDir, RecapVideoMaker.FOLDER).listFiles().orEmpty().filter { it.isFile }
        assertTrue(left.toString(), left.isEmpty())
        // The next run is not touched by the stop before it
        assertNotNull(maker.make(frames(3), 1_000, null, 0))
    }

    @Test
    fun aStopWithNothingToStopIsHarmless() = runBlocking {
        maker.cancel()
        delay(200)
        assertNotNull(maker.make(frames(3), 1_000, null, 0))
    }

    @Test
    fun noPicturesIsNoVideo() = runBlocking {
        try {
            maker.make(emptyList(), 1_000, null, 0)
            fail("nothing to make a video of")
        } catch (e: RecapVideoMaker.Failure) {
            assertEquals("video_failed", e.code)
        }
    }
}
