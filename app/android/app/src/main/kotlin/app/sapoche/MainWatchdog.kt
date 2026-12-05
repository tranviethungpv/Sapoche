package app.sapoche

import android.os.Debug
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Watches the main Looper while the app is on screen: posts a ping every [intervalMs] and, if the main thread has not answered
 * within [thresholdMs], captures a few short frames of its stack and writes one `main` warning to [EventLog] (at most once
 * every [cooldownMs]). Paused in the background so it never wakes the phone, and skips the first tick after returning to the
 * front or whenever a debugger is attached.
 */
class MainWatchdog(
    private val postMain: (Runnable) -> Boolean = { Handler(Looper.getMainLooper()).post(it) },
    private val mainStack: () -> Array<StackTraceElement> = { Looper.getMainLooper().thread.stackTrace },
    private val nowMs: () -> Long = SystemClock::elapsedRealtime,
    private val debuggerAttached: () -> Boolean = Debug::isDebuggerConnected,
    private val report: (String) -> Unit = { EventLog.w("main", it) },
    private val intervalMs: Long = 1_000L,
    private val thresholdMs: Long = 200L,
    private val cooldownMs: Long = 10_000L,
    private val maxWaitMs: Long = 5_000L,
) {
    private val lock = Object()
    private var visible = false
    private var skipNext = false
    private var stopped = false
    private var thread: Thread? = null
    private var lastReportMs = Long.MIN_VALUE

    fun setVisible(on: Boolean) {
        synchronized(lock) {
            if (visible == on) return
            visible = on
            if (on) {
                skipNext = true
                ensureThreadLocked()
                lock.notifyAll()
            }
        }
    }

    fun stop() {
        synchronized(lock) {
            stopped = true
            visible = false
            lock.notifyAll()
        }
    }

    private fun ensureThreadLocked() {
        if (thread != null) return
        thread = Thread(::loop, "sapoche-watchdog").apply {
            isDaemon = true
            start()
        }
    }

    private fun loop() {
        while (true) {
            val shouldSkip: Boolean
            synchronized(lock) {
                while (!visible && !stopped) {
                    runCatching { lock.wait() }
                }
                if (stopped) return
                // Wait one full interval while visible before pinging; woken early if visibility drops
                runCatching { lock.wait(intervalMs) }
                if (stopped) return
                if (!visible) continue
                shouldSkip = skipNext
                skipNext = false
            }
            if (shouldSkip || debuggerAttached()) continue
            probeOnce(requireVisible = true)
        }
    }

    /** Sends one ping to the main thread and logs if it was held longer than [thresholdMs]. */
    fun probeOnce(requireVisible: Boolean = false) {
        val latch = CountDownLatch(1)
        val started = nowMs()
        if (!postMain(Runnable { latch.countDown() })) return
        val answered = try {
            latch.await(thresholdMs, TimeUnit.MILLISECONDS)
        } catch (_: InterruptedException) {
            return
        }
        if (answered) return
        // Capture while the main thread is still held; wait briefly for it to finish so the duration is real
        val frames = formatFrames(mainStack())
        val extra = (maxWaitMs - thresholdMs).coerceAtLeast(0L)
        if (extra > 0) {
            runCatching { latch.await(extra, TimeUnit.MILLISECONDS) }
        }
        val ended = nowMs()
        val held = (ended - started).coerceAtLeast(thresholdMs)
        synchronized(lock) {
            if (requireVisible && !visible) return
            if (lastReportMs != Long.MIN_VALUE && ended - lastReportMs < cooldownMs) return
            lastReportMs = ended
        }
        report("the main thread was held for ${held}ms: $frames")
    }

    companion object {
        private const val MAX_FRAMES = 5

        fun formatFrames(elements: Array<StackTraceElement>): String {
            if (elements.isEmpty()) return "unknown"
            return elements.take(MAX_FRAMES).joinToString(" | ") { el ->
                val simple = el.className.substringAfterLast('.')
                "$simple.${el.methodName}:${el.lineNumber}"
            }
        }
    }
}
