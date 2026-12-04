package app.sapoche

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.work.Data
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.Worker
import androidx.work.WorkerParameters
import androidx.work.WorkManager
import java.util.concurrent.TimeUnit

/**
 * Tells the person, on the day the screen chose, that their Recap is there. The screen (Dart) decides whether there is anything
 * to tell and when; this only holds the one notice until then, and shows it with the words the screen gave, so that the app can
 * be shut when the day comes. WorkManager keeps the job over a restart of the phone. The time is as near as the phone's idle
 * state allows (it can be some minutes, in rare cases hours, late); a notice that comes days late is not shown.
 */
class RecapReminderWorker(context: Context, params: WorkerParameters) : Worker(context, params) {

    override fun doWork(): Result {
        val at = inputData.getLong(AT, 0L)
        val title = inputData.getString(TITLE).orEmpty()
        val body = inputData.getString(BODY).orEmpty()
        show(applicationContext, title, body, at, System.currentTimeMillis())
        return Result.success()
    }

    companion object {
        const val NAME = "recap-reminder"
        const val EXTRA_OPEN_RECAP = "app.sapoche.OPEN_RECAP"
        private const val CHANNEL = "recap"
        private const val ID = 4108
        private const val AT = "at"
        private const val TITLE = "title"
        private const val BODY = "body"

        /** A notice this long after its time is not shown: the phone was off or asleep for days, and the day has passed. */
        val TOO_LATE_MS = TimeUnit.DAYS.toMillis(3)

        /** How long from [now] to [at], never below zero. */
        fun delayMs(at: Long, now: Long): Long = (at - now).coerceAtLeast(0L)

        fun isTooLate(at: Long, now: Long): Boolean = now - at > TOO_LATE_MS

        /** Holds one notice for [at] (milliseconds since 1970), in place of any it held. */
        fun schedule(context: Context, at: Long, title: String, body: String, now: Long = System.currentTimeMillis()) {
            val request = OneTimeWorkRequestBuilder<RecapReminderWorker>()
                .setInitialDelay(delayMs(at, now), TimeUnit.MILLISECONDS)
                .setInputData(Data.Builder().putLong(AT, at).putString(TITLE, title).putString(BODY, body).build())
                .build()
            WorkManager.getInstance(context.applicationContext).enqueueUniqueWork(NAME, ExistingWorkPolicy.REPLACE, request)
            EventLog.k("recap", "recap reminder: held for ${TimeUnit.MILLISECONDS.toMinutes(delayMs(at, now))} min from now")
        }

        fun cancel(context: Context) {
            WorkManager.getInstance(context.applicationContext).cancelUniqueWork(NAME)
            manager(context).cancel(ID)
            EventLog.d("recap", "recap reminder: taken back")
        }

        private fun manager(context: Context) = context.getSystemService(NotificationManager::class.java)

        /** Shows the notice unless the person does not allow notices or the day is long gone; true when it was shown. */
        fun show(context: Context, title: String, body: String, at: Long, now: Long): Boolean {
            val manager = manager(context)
            if (title.isEmpty()) return false
            if (isTooLate(at, now)) {
                EventLog.w("recap", "recap reminder: not shown, ${TimeUnit.MILLISECONDS.toHours(now - at)} h late")
                return false
            }
            if (!manager.areNotificationsEnabled()) {
                EventLog.w("recap", "recap reminder: not shown, notifications are off for the app")
                return false
            }
            if (Build.VERSION.SDK_INT >= 26) {
                // Both languages: the name is kept by the system, which cannot follow the app's language
                manager.createNotificationChannel(NotificationChannel(CHANNEL, "Recap · Nhìn lại", NotificationManager.IMPORTANCE_DEFAULT))
            }
            val open = PendingIntent.getActivity(
                context,
                ID,
                Intent(context, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    .putExtra(EXTRA_OPEN_RECAP, true),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, CHANNEL) else @Suppress("DEPRECATION") Notification.Builder(context)
            manager.notify(
                ID,
                builder
                    .setSmallIcon(R.drawable.ic_notification)
                    .setContentTitle(title)
                    .setContentText(body)
                    .setContentIntent(open)
                    .setAutoCancel(true)
                    .setCategory(Notification.CATEGORY_RECOMMENDATION)
                    .build(),
            )
            EventLog.k("recap", "recap reminder: shown")
            return true
        }
    }
}
