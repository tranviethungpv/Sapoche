package app.sapoche

import android.view.OrientationEventListener
import org.junit.Assert.assertEquals
import org.junit.Test

/** How the angle of the phone is read. */
class PostureWatchTest {

    @Test
    fun everyAngleIsUprightOnItsSideOrInBetween() {
        for (degrees in listOf(0, 30, 330, 359)) assertEquals("$degrees", PostureWatch.UPRIGHT, PostureWatch.postureOf(degrees))
        for (degrees in listOf(60, 90, 120, 240, 270, 300)) assertEquals("$degrees", PostureWatch.SIDE, PostureWatch.postureOf(degrees))
        // In between, and upside down, the last one stands
        for (degrees in listOf(31, 45, 59, 121, 180, 239, 301, 329)) assertEquals("$degrees", null, PostureWatch.postureOf(degrees))
        assertEquals(PostureWatch.FLAT, PostureWatch.postureOf(OrientationEventListener.ORIENTATION_UNKNOWN))
    }
}
