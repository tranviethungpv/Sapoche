package app.sapoche.core

import kotlinx.coroutines.CancellationException
import org.schabi.newpipe.extractor.exceptions.ContentNotAvailableException
import org.schabi.newpipe.extractor.exceptions.ContentNotSupportedException
import java.io.IOException
import java.net.ConnectException
import java.net.NoRouteToHostException
import java.net.UnknownHostException
import java.util.concurrent.atomic.AtomicInteger

/**
 * Gets the streams of a song the quick way ([InnertubePlayer]) and, when that fails for any reason, the slow way
 * ([full], NewPipeExtractor). Only [full] says that a song cannot be played (it throws the exceptions that say so), so a
 * single refusal of the quick way never marks a good song as broken; everything else it does is [full]'s.
 *
 * Both ask as the same app of YouTube's. Should YouTube close that, [wayOut] (see [TvStreams]) is asked last, and then a song
 * cannot be played only when it says so too.
 */
class QuickFirstResolver(
    private val quick: suspend (String) -> Resolved,
    private val full: StreamResolver,
    private val wayOut: (suspend (String) -> Resolved)? = null,
    private val log: (Char, String) -> Unit = { _, _ -> },
) : StreamResolver by full {

    /** How many videos in a row did not play; one before any did play, as it may be this way of asking that YouTube closed. */
    private val turnedDown = AtomicInteger(1)

    override suspend fun resolve(videoId: String): Resolved = resolve(videoId, refused = false)

    override suspend fun resolve(videoId: String, refused: Boolean): Resolved {
        if (refused) askWayOut(videoId, "one address after the other was refused").onSuccess { return it }
        val problem = try {
            return usual(videoId).also { turnedDown.set(0) }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            e
        }
        if (wayOut == null || refused || isOffline(problem)) throw problem
        // A video that both say does not play is one that does not (removed, private), if the one before it did play. More of
        // them in a row may be YouTube closing this way of asking
        val dead = problem is ContentNotAvailableException || problem is ContentNotSupportedException
        if (dead && turnedDown.getAndIncrement() == 0) throw problem
        val says = askWayOut(videoId, "the usual ways failed (${problem.brief()})").fold({ return it }, { it })
        if (dead && (says as? InnertubeRefused)?.unplayable != true) throw IOException("Could not get a stream for $videoId: ${says.brief()}", problem)
        throw problem
    }

    private suspend fun usual(videoId: String): Resolved = try {
        quick(videoId)
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        // Without a network the other way fails just as surely, and after as long a wait
        if (isOffline(e)) throw e
        log(' ', "$videoId quick way failed (${e.brief()}), asking NewPipeExtractor")
        full.resolve(videoId)
    }

    private suspend fun askWayOut(videoId: String, why: String): Result<Resolved> {
        val ask = wayOut ?: return Result.failure(IOException("there is no other way"))
        log('W', "$videoId: $why, asking as a television")
        return try {
            Result.success(ask(videoId))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            log('W', "$videoId could not be had as a television: ${e.brief()}")
            Result.failure(e)
        }
    }

    private fun Throwable.brief() = "${javaClass.simpleName}: ${message?.lineSequence()?.firstOrNull()?.take(200)}"

    private fun isOffline(error: Throwable) = generateSequence(error) { it.cause }.take(8)
        .any { it is UnknownHostException || it is ConnectException || it is NoRouteToHostException }
}
