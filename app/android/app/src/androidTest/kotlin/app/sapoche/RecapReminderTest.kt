package app.sapoche

import android.app.NotificationManager
import android.content.Context
import androidx.test.core.app.ApplicationProvider
import androidx.work.WorkInfo
import androidx.work.WorkManager
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.TimeUnit

/** The notice that tells of the Recap: held until the day, replaced when the screen moves it, taken back, and not shown when it is no news. */
class RecapReminderTest {

    private val context = ApplicationProvider.getApplicationContext<Context>()
    private val work = WorkManager.getInstance(context)
    private val manager = context.getSystemService(NotificationManager::class.java)
    private val day = TimeUnit.DAYS.toMillis(1)

    @After
    fun clean() = RecapReminderWorker.cancel(context)

    private fun live() = work.getWorkInfosForUniqueWork(RecapReminderWorker.NAME).get().filter { !it.state.isFinished }

    @Test
    fun theDelayIsTheTimeLeftAndNeverBelowZero() {
        assertEquals(5_000L, RecapReminderWorker.delayMs(at = 15_000, now = 10_000))
        assertEquals(0L, RecapReminderWorker.delayMs(at = 10_000, now = 15_000))
    }

    @Test
    fun aNoticeThreeDaysLateIsNoNewsButTwoAreStillShown() {
        val at = 1_000_000_000_000L
        assertFalse(RecapReminderWorker.isTooLate(at, at + 2 * day))
        assertTrue(RecapReminderWorker.isTooLate(at, at + 3 * day + 1))
    }

    @Test
    fun oneNoticeIsHeldAndANewOneTakesItsPlace() {
        val now = System.currentTimeMillis()
        RecapReminderWorker.schedule(context, now + 30 * day, "Title", "Body", now)
        assertEquals(1, live().size)
        RecapReminderWorker.schedule(context, now + 31 * day, "Title two", "Body", now)
        // The first was replaced, not added to: two would tell twice
        assertEquals(1, live().size)
        assertEquals(WorkInfo.State.ENQUEUED, live().single().state)
    }

    @Test
    fun takingItBackLeavesNothingHeld() {
        val now = System.currentTimeMillis()
        RecapReminderWorker.schedule(context, now + 30 * day, "Title", "Body", now)
        RecapReminderWorker.cancel(context)
        assertTrue(live().isEmpty())
    }

    @Test
    fun aNoticeWithoutWordsOrLongPastIsNotShown() {
        val now = System.currentTimeMillis()
        assertFalse(RecapReminderWorker.show(context, "", "Body", now, now))
        assertFalse(RecapReminderWorker.show(context, "Title", "Body", now - 4 * day, now))
        assertTrue(manager.activeNotifications.none { it.id == 4108 })
    }

    @Test
    fun theNoticeShowsWhereThePhoneAllowsAndWithTheWordsItWasGiven() {
        val now = System.currentTimeMillis()
        val shown = RecapReminderWorker.show(context, "Your 2026 Recap is ready", "See what you listened to most", now, now)
        // Android 13 and later hold notices back until the person says yes; the answer follows what the phone says
        assertEquals(manager.areNotificationsEnabled(), shown)
        if (shown) {
            val notice = manager.activeNotifications.single { it.id == 4108 }.notification
            assertEquals("Your 2026 Recap is ready", notice.extras.getString("android.title"))
            assertEquals("See what you listened to most", notice.extras.getString("android.text"))
            assertTrue(notice.contentIntent != null)
        }
    }
}
