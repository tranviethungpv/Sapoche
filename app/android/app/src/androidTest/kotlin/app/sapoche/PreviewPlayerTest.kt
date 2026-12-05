package app.sapoche

import android.content.Context
import android.media.AudioManager
import androidx.test.core.app.ApplicationProvider
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeFalse
import org.junit.Test

/**
 * The player of the stretches of songs of the Story: it makes players and lets every one of them go, however the Story ends.
 * What it plays is not heard here (a made-up id has no stream), only that nothing is left behind.
 */
class PreviewPlayerTest {

    private val context = ApplicationProvider.getApplicationContext<Context>()
    private val instrumentation = InstrumentationRegistry.getInstrumentation()

    private fun onMain(block: () -> Unit) = instrumentation.runOnMainSync(block)

    private fun <T> onMainResult(block: () -> T): T {
        var result: T? = null
        instrumentation.runOnMainSync { result = block() }
        @Suppress("UNCHECKED_CAST")
        return result as T
    }

    private fun quietPhone() = assumeFalse(
        "other sound plays on this phone",
        (context.getSystemService(Context.AUDIO_SERVICE) as AudioManager).isMusicActive,
    )

    private fun waitFor(ms: Long, until: () -> Boolean): Boolean {
        val end = System.currentTimeMillis() + ms
        while (System.currentTimeMillis() < end) {
            if (onMainResult(until)) return true
            Thread.sleep(50)
        }
        return onMainResult(until)
    }

    @Test
    fun aStretchIsStartedAndLetGoOfAtOnce() {
        quietPhone()
        lateinit var preview: PreviewPlayer
        onMain { preview = PreviewPlayer(context) }
        assertTrue(onMainResult { preview.start("00000000000", 1_000) })
        assertEquals(1, onMainResult { preview.alive })
        onMain { preview.release() }
        assertEquals(0, onMainResult { preview.alive })
    }

    @Test
    fun aNewStretchFadesInWhileTheOldFadesOutAndBothGoInTheEnd() {
        quietPhone()
        lateinit var preview: PreviewPlayer
        onMain { preview = PreviewPlayer(context) }
        assertTrue(onMainResult { preview.start("00000000000", 0) })
        assertTrue(onMainResult { preview.start("11111111111", 0) })
        // The first is leaving, not gone: the change of card has no cut
        assertTrue(onMainResult { preview.alive } in 1..2)
        onMain { preview.release() }
        assertEquals(0, onMainResult { preview.alive })
    }

    @Test
    fun stoppingFadesTheStretchOutAndLetsItGo() {
        quietPhone()
        lateinit var preview: PreviewPlayer
        onMain { preview = PreviewPlayer(context) }
        assertTrue(onMainResult { preview.start("00000000000", 0) })
        onMain { preview.stop() }
        assertTrue("the faded stretch is let go", waitFor(3_000) { preview.alive == 0 })
    }

    @Test
    fun aSongThatCannotBeHadLeavesNothingBehind() {
        quietPhone()
        lateinit var preview: PreviewPlayer
        onMain { preview = PreviewPlayer(context) }
        assertTrue(onMainResult { preview.start("not a song", -5_000) })
        assertTrue("the failure ends it", waitFor(40_000) { preview.alive == 0 })
    }

    @Test
    fun stoppingAndLettingGoWithNothingStartedIsHarmless() {
        lateinit var preview: PreviewPlayer
        onMain { preview = PreviewPlayer(context) }
        onMain {
            preview.stop()
            preview.release()
            preview.release()
        }
        assertEquals(0, onMainResult { preview.alive })
    }
}
