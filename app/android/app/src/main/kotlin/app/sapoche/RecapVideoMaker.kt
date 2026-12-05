package app.sapoche

import android.content.Context
import android.media.MediaMetadataRetriever
import android.os.Handler
import android.os.Looper
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.Effect
import androidx.media3.common.util.Clock
import androidx.media3.datasource.DataSourceBitmapLoader
import androidx.media3.effect.Presentation
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultAssetLoaderFactory
import androidx.media3.transformer.DefaultDecoderFactory
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.UUID

/**
 * Makes the video of the Recap: the pictures of it (1080 x 1920) one after the other, each held for the same time, and the
 * stretch of a song under them that fades out at the end. H.264 and AAC, by the phone's own encoders, through the Transformer
 * the chat video already goes through. Not heard anywhere but in the file: nothing of the player of the music is touched.
 *
 * A song that cannot be had (no network, a stream that will not open, a song shorter than where it should begin) does not stop
 * the video: it is made again without the song, and the answer says so.
 */
class RecapVideoMaker(private val context: Context) {

    /** The video made: where it is, how long, and whether the song is under it. */
    class Result(val path: String, val durMs: Long, val music: Boolean)

    /** Why it was not made: [code] is `video_failed` or `video_cancelled`. */
    class Failure(val code: String) : Exception(code)

    private val main = Handler(Looper.getMainLooper())

    /** The run that is going, so that [cancel] can end it. Touched on the main thread only. */
    private var transformer: Transformer? = null
    private var waiting: CompletableDeferred<Unit>? = null
    private var cancelled = false

    suspend fun make(frames: List<ByteArray>, holdMs: Long, videoId: String?, startMs: Long): Result {
        if (frames.isEmpty() || holdMs <= 0) throw Failure("video_failed")
        if (waiting != null) {
            EventLog.w("video", "recap video: another one is being made")
            throw Failure("video_failed")
        }
        cancelled = false
        val folder = File(context.cacheDir, FOLDER).apply { mkdirs() }
        val work = File(folder, UUID.randomUUID().toString()).apply { mkdirs() }
        val out = File(folder, "sapoche-recap-${UUID.randomUUID()}.mp4")
        try {
            val pictures = withContext(Dispatchers.IO) {
                // The video before this one has been handed on by now, or the person does not want it
                folder.listFiles()?.filter { it != work }?.forEach { it.deleteRecursively() }
                frames.mapIndexed { i, bytes -> File(work, "frame-$i.png").also { it.writeBytes(bytes) } }
            }
            val totalMs = holdMs * pictures.size
            EventLog.k("video", "recap video: ${pictures.size} pictures, ${holdMs}ms each, music=${videoId != null}")
            if (videoId != null) {
                try {
                    export(pictures, holdMs, videoId, startMs, out)
                    return done(out, totalMs, music = true)
                } catch (e: Failure) {
                    if (e.code == CANCELLED) throw e
                    EventLog.w("video", "recap video: made again without the song")
                    out.delete()
                }
            }
            export(pictures, holdMs, null, 0, out)
            return done(out, totalMs, music = false)
        } catch (e: Failure) {
            out.delete()
            throw e
        } finally {
            withContext(Dispatchers.IO) { work.deleteRecursively() }
        }
    }

    /** Stops the video that is being made; nothing being made is nothing to stop. */
    fun cancel() {
        main.post {
            // Also when the pictures are still being written: the run that has not begun is stopped as it begins
            cancelled = true
            val run = waiting ?: return@post
            EventLog.k("video", "recap video: stopped by the person")
            transformer?.cancel()
            run.completeExceptionally(Failure(CANCELLED))
        }
    }

    private suspend fun done(out: File, expectedMs: Long, music: Boolean): Result = withContext(Dispatchers.IO) {
        EventLog.k("video", "recap video: made, ${out.length()} bytes, ${describe(out)}, music=$music")
        Result(out.path, lengthOf(out) ?: expectedMs, music)
    }

    private fun lengthOf(file: File): Long? {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(file.path)
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()?.takeIf { it > 0 }
        } catch (e: Exception) {
            null
        } finally {
            retriever.release()
        }
    }

    private fun describe(file: File): String {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(file.path)
            fun key(k: Int) = retriever.extractMetadata(k)
            "${key(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)}x${key(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)} " +
                "audio=${key(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO)} ${key(MediaMetadataRetriever.METADATA_KEY_DURATION)}ms"
        } catch (e: Exception) {
            "unreadable"
        } finally {
            retriever.release()
        }
    }

    /** One run of the encoder. Throws [Failure]. */
    private suspend fun export(pictures: List<File>, holdMs: Long, videoId: String?, startMs: Long, out: File) {
        val result = CompletableDeferred<Unit>()
        withContext(Dispatchers.Main) {
            waiting = result
            if (cancelled) {
                result.completeExceptionally(Failure(CANCELLED))
                return@withContext
            }
            try {
                val run = build(pictures, holdMs, videoId, startMs, result)
                transformer = run.first
                run.first.start(run.second, out.path)
            } catch (e: Exception) {
                EventLog.e("video", "recap video could not start: ${e.javaClass.simpleName}: ${e.message}")
                result.completeExceptionally(Failure("video_failed"))
            }
        }
        try {
            withTimeout(TIMEOUT_MS) { result.await() }
        } catch (e: TimeoutCancellationException) {
            EventLog.w("video", "recap video: took too long, given up")
            withContext(Dispatchers.Main) { transformer?.cancel() }
            throw Failure("video_failed")
        } finally {
            withContext(Dispatchers.Main) {
                waiting = null
                transformer = null
            }
        }
    }

    private fun build(pictures: List<File>, holdMs: Long, videoId: String?, startMs: Long, result: CompletableDeferred<Unit>): Pair<Transformer, Composition> {
        val size = Presentation.createForWidthAndHeight(WIDTH, HEIGHT, Presentation.LAYOUT_SCALE_TO_FIT)
        val shown = pictures.map { file ->
            // A picture is on show for as long as the item says it is, and is drawn at a steady frame rate
            EditedMediaItem.Builder(MediaItem.Builder().setUri(android.net.Uri.fromFile(file)).setImageDurationMs(holdMs).build())
                .setFrameRate(FPS)
                .setEffects(Effects(emptyList<AudioProcessor>(), listOf<Effect>(size)))
                .build()
        }
        val sequences = mutableListOf(EditedMediaItemSequence.Builder(shown).build())
        val totalMs = holdMs * pictures.size
        if (videoId != null) {
            val clip = MediaItem.ClippingConfiguration.Builder()
                .setStartPositionMs(startMs.coerceAtLeast(0))
                .setEndPositionMs(startMs.coerceAtLeast(0) + totalMs)
                .build()
            val song = MediaItem.Builder()
                .setMediaId(videoId)
                .setUri(SapocheMediaSourceFactory.uri(videoId, false))
                .setClippingConfiguration(clip)
                .build()
            sequences += EditedMediaItemSequence.Builder(
                EditedMediaItem.Builder(song)
                    .setRemoveVideo(true)
                    .setEffects(Effects(listOf<AudioProcessor>(FadeOut(totalMs * 1000, FADE_US)), emptyList<Effect>()))
                    .build(),
            ).build()
        }
        val encoders = DefaultEncoderFactory.Builder(context)
            .setRequestedVideoEncoderSettings(VideoEncoderSettings.Builder().setBitrate(VIDEO_BPS).setiFrameIntervalSeconds(2f).build())
            .build()
        val builder = Transformer.Builder(context)
            .setVideoMimeType(MimeTypes.VIDEO_H264)
            .setAudioMimeType(MimeTypes.AUDIO_AAC)
            .setEncoderFactory(encoders)
        if (videoId != null) {
            // The song is read the way the player reads it: through the caches, from the file of the phone or the stream
            val sources = DefaultMediaSourceFactory(SapocheApp.mediaData.playerFactory(SapocheApp.mediaData.httpFactory()))
            builder.setAssetLoaderFactory(
                DefaultAssetLoaderFactory(context, DefaultDecoderFactory.Builder(context).build(), Clock.DEFAULT, sources, DataSourceBitmapLoader(context)),
            )
        }
        val transformer = builder
            .addListener(object : Transformer.Listener {
                override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                    result.complete(Unit)
                }

                override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                    EventLog.w("video", "recap video export failed: ${exportException.errorCodeName}: ${exportException.message}")
                    result.completeExceptionally(Failure("video_failed"))
                }
            })
            .build()
        return transformer to Composition.Builder(sequences).build()
    }

    /** Brings the sound down to nothing over the last [fadeUs] of [endUs], by the time of the sound as it goes through. */
    private class FadeOut(private val endUs: Long, private val fadeUs: Long) : BaseAudioProcessor() {
        private var frames = 0L

        override fun onConfigure(inputAudioFormat: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat {
            if (inputAudioFormat.encoding != C.ENCODING_PCM_16BIT) throw AudioProcessor.UnhandledAudioFormatException(inputAudioFormat)
            return inputAudioFormat
        }

        override fun queueInput(inputBuffer: ByteBuffer) {
            val output = replaceOutputBuffer(inputBuffer.remaining()).order(ByteOrder.nativeOrder())
            val channels = inputAudioFormat.channelCount
            val rate = inputAudioFormat.sampleRate
            val frameBytes = 2 * channels
            while (inputBuffer.remaining() >= frameBytes) {
                val atUs = frames * 1_000_000L / rate
                val gain = if (atUs <= endUs - fadeUs) 1f else ((endUs - atUs).toFloat() / fadeUs).coerceIn(0f, 1f)
                repeat(channels) { output.putShort((inputBuffer.short * gain).toInt().toShort()) }
                frames++
            }
            output.flip()
        }

        override fun onFlush() {
            frames = 0
        }
    }

    companion object {
        const val FOLDER = "recap-video"
        const val CANCELLED = "video_cancelled"
        const val WIDTH = 1080
        const val HEIGHT = 1920
        private const val FPS = 30
        private const val VIDEO_BPS = 5_000_000
        private const val FADE_US = 1_500_000L

        /** A video of half a minute takes a few seconds on a phone; a minute and a half is a phone that is stuck. */
        private const val TIMEOUT_MS = 90_000L
    }
}
