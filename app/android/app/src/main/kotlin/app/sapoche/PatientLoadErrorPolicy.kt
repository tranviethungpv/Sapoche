package app.sapoche

import androidx.media3.common.C
import androidx.media3.datasource.HttpDataSource
import androidx.media3.exoplayer.upstream.DefaultLoadErrorHandlingPolicy
import androidx.media3.exoplayer.upstream.LoadErrorHandlingPolicy
import app.sapoche.sync.LoadFailure

/**
 * Keeps retrying network failures for minutes instead of a few seconds. With a large buffer the
 * player still has audio to play while the loader waits for the network, so a short outage must not
 * surface as a playback error that throws that audio away.
 *
 * A rejected stream URL (expired, bound to an address the device no longer has, or broken in the middle
 * of the file) will not fix itself. For the sound [refresh] drops it and the loader goes on at once with a
 * fresh one, which matters most for the song that is loaded in advance: left to fail, it would be found
 * broken only when its turn comes, as a moment of silence. After [ADDRESS_TRIES] of them in a row it fails,
 * as the picture does at once, and the player's owner decides what is next. So does a stream that could
 * not be had at all: [StreamCache] has made its own tries by then.
 */
class PatientLoadErrorPolicy(private val refresh: (videoId: String) -> Unit) : DefaultLoadErrorHandlingPolicy() {

    override fun getMinimumLoadableRetryCount(dataType: Int): Int = MAX_RETRIES

    override fun getRetryDelayMsFor(loadErrorInfo: LoadErrorHandlingPolicy.LoadErrorInfo): Long {
        val error = loadErrorInfo.exception
        if (isAddressRejected(error)) {
            val asked = loadErrorInfo.loadEventInfo.dataSpec.uri
            if (asked.scheme != SapocheMediaSourceFactory.AUDIO_SCHEME || loadErrorInfo.errorCount > ADDRESS_TRIES) return C.TIME_UNSET
            EventLog.w("load", "${asked.schemeSpecificPart}: the address was turned away, trying a fresh one (${loadErrorInfo.errorCount} of $ADDRESS_TRIES)")
            refresh(asked.schemeSpecificPart)
            return 0
        }
        if (generateSequence<Throwable>(error) { it.cause }.take(8).any { it is LoadFailure || it is StreamCache.ResolveFailed }) {
            return C.TIME_UNSET
        }
        return super.getRetryDelayMsFor(loadErrorInfo)
    }

    companion object {
        /** About eight minutes at the default 5 second retry delay. */
        private const val MAX_RETRIES = 100

        /** How many fresh addresses in a row, none of which brought any sound, before the load fails. */
        private const val ADDRESS_TRIES = 3
        private val URL_REJECTED_CODES = setOf(401, 403, 404, 410)

        /** YouTube turned the address away (expired, or broken in the middle of the file): only a fresh one can be read. */
        fun isAddressRejected(error: Throwable): Boolean =
            error is HttpDataSource.InvalidResponseCodeException && error.responseCode in URL_REJECTED_CODES
    }
}
