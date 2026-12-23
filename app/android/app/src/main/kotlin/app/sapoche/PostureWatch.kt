package app.sapoche

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.view.OrientationEventListener
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Tells the screen how the phone is held (posture.dart), whatever way up the screen is drawn: Android itself only tells of the
 * way the screen was turned, and turns it at once to the last way it saw when an app lets go of it.
 */
class PostureWatch(context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "app.sapoche/posture")
    private val handler = Handler(Looper.getMainLooper())
    private var wanted = false
    private var told: String? = null

    private val listener = object : OrientationEventListener(context) {
        override fun onOrientationChanged(orientation: Int) {
            postureOf(orientation)?.let(::tell)
        }
    }

    /** The listener says nothing at all of a phone that is flat from the start. */
    private val stillSilent = Runnable { if (told == null) tell(FLAT) }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "watch" -> {
                    wanted = listener.canDetectOrientation()
                    told = null
                    listen()
                    result.success(wanted)
                }
                "stop" -> {
                    wanted = false
                    deafen()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun tell(posture: String) {
        if (!wanted || posture == told) return
        told = posture
        channel.invokeMethod("posture", posture)
    }

    /** The app is on the screen: goes on listening if it was. */
    fun listen() {
        if (!wanted) return
        listener.enable()
        handler.removeCallbacks(stillSilent)
        handler.postDelayed(stillSilent, SILENT_MS)
    }

    /** The app is off the screen, where music may keep it running for hours: the sensor rests. */
    fun deafen() {
        listener.disable()
        handler.removeCallbacks(stillSilent)
    }

    fun dispose() {
        wanted = false
        deafen()
        channel.setMethodCallHandler(null)
    }

    companion object {
        const val UPRIGHT = "upright"
        const val SIDE = "side"
        const val FLAT = "flat"
        private const val SILENT_MS = 600L

        /** The posture at [degrees] from upright, or null in between two, where the last one stands. */
        fun postureOf(degrees: Int): String? = when (degrees) {
            OrientationEventListener.ORIENTATION_UNKNOWN -> FLAT
            in 0..30, in 330..359 -> UPRIGHT
            in 60..120, in 240..300 -> SIDE
            else -> null
        }
    }
}
