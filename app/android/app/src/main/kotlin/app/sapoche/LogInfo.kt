package app.sapoche

import android.app.ActivityManager
import android.app.usage.UsageStatsManager
import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.PowerManager
import android.os.Process
import java.util.Locale

/** The top of an exported log: what a reader would otherwise have to ask for. Nothing in it names the person. */
object LogInfo {
    fun lines(context: Context): List<String> {
        val power = context.getSystemService(PowerManager::class.java)
        val notices = runCatching { context.getSystemService(android.app.NotificationManager::class.java).areNotificationsEnabled() }.getOrNull()
        val connectivity = context.getSystemService(ConnectivityManager::class.java)
        return listOfNotNull(
            "app: ${BuildConfig.VERSION_NAME}+${BuildConfig.VERSION_CODE}",
            "platform: Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})",
            "device: ${Build.MANUFACTURER} ${Build.MODEL}",
            "abi: ${Build.SUPPORTED_ABIS.firstOrNull().orEmpty()} (${if (Process.is64Bit()) "64" else "32"}-bit process)",
            "locale: ${Locale.getDefault().toLanguageTag()}",
            "battery optimization: ${if (power?.isIgnoringBatteryOptimizations(context.packageName) == true) "off for the app" else "on"}",
            "power saver: ${if (power?.isPowerSaveMode == true) "on" else "off"}",
            background(context),
            widgets(context),
            "television: ${if (SapocheApp.television) "yes, a remote steers it" else "no"}",
            "notifications: ${when (notices) { true -> "allowed"; false -> "blocked"; null -> "unknown" }}",
            "network: ${runCatching { network(connectivity) }.getOrDefault("unknown")}",
            "data saver: ${when (connectivity?.restrictBackgroundStatus) {
                ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED -> "on"
                ConnectivityManager.RESTRICT_BACKGROUND_STATUS_WHITELISTED -> "on, the app is exempt"
                ConnectivityManager.RESTRICT_BACKGROUND_STATUS_DISABLED -> "off"
                else -> "unknown"
            }}",
            "storage free: ${context.filesDir.usableSpace shr 20} MB",
        )
    }

    /** How many widgets of each kind are on a home screen: a widget that does not update is asked about first by whether there is one. */
    private fun widgets(context: Context): String {
        val manager = android.appwidget.AppWidgetManager.getInstance(context)
        val kinds = listOf(
            NowPlayingWidget::class.java, NowPlayingSmallWidget::class.java, NowPlayingLargeWidget::class.java,
            QuickWidget::class.java, QuickGridWidget::class.java, RoomsWidget::class.java, RoomsSmallWidget::class.java,
        )
        val placed = kinds.mapNotNull { kind ->
            runCatching { manager.getAppWidgetIds(android.content.ComponentName(context, kind)).size }.getOrDefault(0)
                .takeIf { it > 0 }?.let { "${kind.simpleName.removeSuffix("Widget")} $it" }
        }
        return "widgets: ${placed.joinToString(", ").ifEmpty { "none placed" }}"
    }

    /** What the transports of a network are, as a reader names them. */
    fun kind(capabilities: NetworkCapabilities): String = listOfNotNull(
        "Wi-Fi".takeIf { capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) },
        "mobile data".takeIf { capabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) },
        "ethernet".takeIf { capabilities.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) },
        "Bluetooth".takeIf { capabilities.hasTransport(NetworkCapabilities.TRANSPORT_BLUETOOTH) },
        "VPN".takeIf { capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN) },
    ).joinToString(" + ").ifEmpty { "other" }

    private fun network(connectivity: ConnectivityManager?): String {
        val capabilities = connectivity?.let { it.getNetworkCapabilities(it.activeNetwork) } ?: return "none"
        val metered = !capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
        val checked = capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
        return "${kind(capabilities)}, ${if (metered) "metered" else "not metered"}, ${if (checked) "reaches the internet" else "internet not confirmed"}"
    }

    /** Whether the system holds the app back in the background: the person's restriction and the standby bucket (Android 9+). */
    private fun background(context: Context): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return null
        val restricted = context.getSystemService(ActivityManager::class.java)?.isBackgroundRestricted == true
        val bucket = when (context.getSystemService(UsageStatsManager::class.java)?.appStandbyBucket) {
            UsageStatsManager.STANDBY_BUCKET_ACTIVE -> "active"
            UsageStatsManager.STANDBY_BUCKET_WORKING_SET -> "working set"
            UsageStatsManager.STANDBY_BUCKET_FREQUENT -> "frequent"
            UsageStatsManager.STANDBY_BUCKET_RARE -> "rare"
            null -> "unknown"
            else -> "restricted"
        }
        return "background: ${if (restricted) "restricted by the person" else "not restricted"}, standby bucket $bucket"
    }
}
