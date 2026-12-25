package app.sapoche

import android.content.Context
import android.os.Build
import androidx.annotation.ChecksSdkIntAtLeast
import androidx.annotation.RequiresApi
import androidx.javascriptengine.JavaScriptSandbox
import app.sapoche.core.ScriptEngine
import app.sapoche.core.ScriptFailure
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runInterruptible
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.util.concurrent.ExecutionException
import java.util.concurrent.Future
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException

/**
 * Runs the scripts of [app.sapoche.core.TvStreams] in the sandbox that comes with the phone's WebView: a process of its own
 * without network, files or anything of the app's, which ends with the last script and gives its memory back.
 */
class SystemScripts @RequiresApi(Build.VERSION_CODES.O) constructor(private val context: Context, private val limitMs: Long = LIMIT_MS) : ScriptEngine {
    /** The system lets an app have one sandbox at a time. */
    private val one = Mutex()

    @RequiresApi(Build.VERSION_CODES.O)
    override suspend fun run(scripts: List<String>): String = one.withLock {
        runInterruptible(Dispatchers.IO) {
            JavaScriptSandbox.createConnectedInstanceAsync(context).answer().use { sandbox ->
                // Without this a script of more than a megabyte does not get there
                if (!sandbox.isFeatureSupported(JavaScriptSandbox.JS_FEATURE_EVALUATE_WITHOUT_TRANSACTION_LIMIT)) {
                    throw ScriptFailure("the WebView of this phone is too old")
                }
                sandbox.createIsolate().use { isolate -> scripts.map { isolate.evaluateJavaScriptAsync(it).answer() }.last() }
            }
        }
    }

    private fun <T> Future<T>.answer(): T = try {
        get(limitMs, TimeUnit.MILLISECONDS)
    } catch (e: ExecutionException) {
        throw ScriptFailure(e.cause?.message ?: "a script failed", e)
    } catch (e: TimeoutException) {
        throw ScriptFailure("a script did not end in ${limitMs / 1000} seconds", e)
    }

    companion object {
        /**
         * Taking YouTube's player apart is work of seconds, and of several times that on an old phone: a script that takes
         * longer than this does not end.
         */
        private const val LIMIT_MS = 60_000L

        /** Android 8 and later have the sandbox, with a WebView of 2022 or later. */
        @ChecksSdkIntAtLeast(api = Build.VERSION_CODES.O)
        fun supported() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && JavaScriptSandbox.isSupported()
    }
}
