package app.sapoche

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** MainWatchdog: reports stalls longer than threshold with short stack frames and limits how often it warns. */
class MainWatchdogTest {

    @Test
    fun fastMainThreadDoesNotWarn() {
        val lines = mutableListOf<String>()
        val dog = MainWatchdog(
            postMain = { r -> r.run(); true },
            mainStack = { emptyArray() },
            nowMs = { 1_000L },
            debuggerAttached = { false },
            report = { lines += it },
            thresholdMs = 20L,
            cooldownMs = 10_000L,
            maxWaitMs = 20L,
        )
        dog.probeOnce()
        assertTrue(lines.isEmpty())
    }

    @Test
    fun stalledMainThreadWarnsOncePerCooldownWithShortFrames() {
        var now = 1_000L
        val lines = mutableListOf<String>()
        val stack = arrayOf(
            StackTraceElement("app.sapoche.RoomKeys", "get", "RoomKeys.kt", 42),
            StackTraceElement("app.sapoche.GroupController", "open", "GroupController.kt", 268),
        )
        val dog = MainWatchdog(
            postMain = { true }, // never runs the runnable
            mainStack = { stack },
            nowMs = { now.also { now += 240L } },
            debuggerAttached = { false },
            report = { lines += it },
            thresholdMs = 20L,
            cooldownMs = 10_000L,
            maxWaitMs = 20L,
        )
        dog.probeOnce()
        assertEquals(1, lines.size)
        assertEquals("the main thread was held for 240ms: RoomKeys.get:42 | GroupController.open:268", lines[0])

        // Within cooldown: ignored
        dog.probeOnce()
        assertEquals(1, lines.size)

        // After cooldown: warns again
        now += 10_000L
        dog.probeOnce()
        assertEquals(2, lines.size)
    }
}
