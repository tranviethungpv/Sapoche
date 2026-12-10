package app.sapoche

import android.app.ActivityManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.PowerManager
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/**
 * Whether the phone is warm or short of power, and so should be left alone: work that nobody is waiting for
 * (downloads of liked songs, refreshing suggestions, fetching an update) is put off, and the screen moves its
 * small parts more slowly. Playing music and what the person asked for just now carry on.
 *
 * "Warm" is the system's own thermal status at moderate or above (Android 10 and later); "short of power" is
 * the battery saver. Both are reported by the system when they change, so nothing here polls.
 *
 * The screen is calmer later than the background work: moderate is common after a few minutes of ordinary use
 * on a hot-running phone (Galaxy S21 Ultra), and turning the glass solid there made the app look broken. The
 * screen goes calm at severe or in battery saver ([screenCalm]); work nobody waits for stops already at moderate
 * ([calm]).
 */
class Heat(private val context: Context) {
    private val power = context.getSystemService(PowerManager::class.java)
    private val calmFlow = MutableStateFlow(read(THERMAL_WORK))
    private val screenCalmFlow = MutableStateFlow(read(THERMAL_SCREEN))

    /** True while the phone is warm or in battery saver: put off work nobody is waiting for. */
    val calm: StateFlow<Boolean> get() = calmFlow

    /** True while the phone is hot (severe) or in battery saver: the screen moves its small parts more slowly. */
    val screenCalm: StateFlow<Boolean> get() = screenCalmFlow

    /**
     * A phone with little memory (3 GB or less, or one Android itself calls low-RAM): the screen starts with its
     * costlier effects off. Told to the screen along with [calm].
     */
    val weak: Boolean = context.getSystemService(ActivityManager::class.java).let { manager ->
        manager.isLowRamDevice || ActivityManager.MemoryInfo().also { manager.getMemoryInfo(it) }.totalMem <= WEAK_BYTES
    }

    /**
     * A weak phone that also lacks Vulkan 1.1, so the screen is drawn with Skia on a weak GPU (see
     * [hasVulkan11]): it starts with the Minimal effects. Told to the screen along with [calm].
     */
    val veryWeak: Boolean = weak && !hasVulkan11(context)

    init {
        if (Build.VERSION.SDK_INT >= 29) {
            power.addThermalStatusListener(context.mainExecutor) { update() }
        }
        context.registerReceiver(
            object : BroadcastReceiver() {
                override fun onReceive(context: Context, intent: Intent) = update()
            },
            IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED),
        )
    }

    private fun update() {
        val now = read(THERMAL_WORK)
        if (now != calmFlow.value) EventLog.d("heat", if (now) "calm: warm or saving power" else "calm over")
        calmFlow.value = now
        val screen = read(THERMAL_SCREEN)
        if (screen != screenCalmFlow.value) {
            EventLog.d("heat", if (screen) "screen calm: hot or saving power" else "screen calm over")
        }
        screenCalmFlow.value = screen
    }

    private fun read(threshold: Int): Boolean {
        val warm = Build.VERSION.SDK_INT >= 29 && power.currentThermalStatus >= threshold
        return warm || power.isPowerSaveMode
    }

    companion object {
        private const val THERMAL_WORK = PowerManager.THERMAL_STATUS_MODERATE
        private const val THERMAL_SCREEN = PowerManager.THERMAL_STATUS_SEVERE

        /** What a "3 GB" phone reports is a little below 3 GiB; one with 4 GB reports about 3.7. */
        private const val WEAK_BYTES = 3L shl 30

        /** `FEATURE_VULKAN_HARDWARE_VERSION` encodes 1.1 as (1 shl 22) or (1 shl 12). */
        private const val VULKAN_1_1 = 0x401000

        /**
         * Impeller needs Vulkan 1.1; without it the screen is drawn with Skia (`MainActivity`), and the first frame
         * and every full-screen layer cost more. The same test picks the renderer and the weakest effects level.
         */
        fun hasVulkan11(context: Context): Boolean =
            context.packageManager.hasSystemFeature(PackageManager.FEATURE_VULKAN_HARDWARE_VERSION, VULKAN_1_1)
    }
}
