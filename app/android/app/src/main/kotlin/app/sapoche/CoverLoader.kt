package app.sapoche

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.util.LruCache
import androidx.media3.common.util.BitmapLoader
import app.sapoche.sync.LocalMusic
import androidx.media3.common.util.UnstableApi
import com.google.common.util.concurrent.ListenableFuture
import com.google.common.util.concurrent.MoreExecutors
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import kotlin.math.min

/**
 * Loads the cover for the notification and the lock screen. The thumbnail a search returns is
 * tiny and shows up blurry there, so this asks for the biggest picture the host has, falls back
 * to the original when there is none, and crops it square like the covers in the app.
 */
@UnstableApi
class CoverLoader : BitmapLoader {

    private val executor = MoreExecutors.listeningDecorator(Executors.newSingleThreadExecutor())

    // The notification asks again on every state change; the same few covers should not be fetched again. Room for the song
    // playing and the ones fetched ahead of it by [prefetch]
    private val cache = LruCache<String, Bitmap>(6)

    override fun supportsMimeType(mimeType: String) = mimeType.startsWith("image/")

    override fun decodeBitmap(data: ByteArray): ListenableFuture<Bitmap> = executor.submit<Bitmap> { decode(data) }

    override fun loadBitmap(uri: Uri): ListenableFuture<Bitmap> = executor.submit<Bitmap> {
        val key = uri.toString()
        cache.get(key) ?: load(key).also { cache.put(key, it) }
    }

    /**
     * Fetches the cover at [uri] before anyone asks for it: when its song starts the picture is there at once, and a car's
     * screen does not show the last song's cover over the new title while it comes.
     */
    fun prefetch(uri: Uri) {
        val key = uri.toString()
        executor.execute { if (cache.get(key) == null) runCatching { cache.put(key, load(key)) } }
    }

    private fun load(url: String): Bitmap {
        if (url.startsWith(LocalMusic.COVER_PREFIX)) return fromFile(url.removePrefix(LocalMusic.COVER_PREFIX))
        val addresses = Thumbnails.sharp(url)
        for (address in addresses.dropLast(1)) {
            try {
                return download(address)
            } catch (e: IOException) {
                // Not every video has the big pictures
            }
        }
        return download(addresses.last())
    }

    /** The picture inside a music file on this phone. */
    private fun fromFile(videoId: String): Bitmap {
        val bytes = SapocheApp.deviceMusic.coverNow(videoId) ?: throw IOException("No picture in the file of $videoId")
        return decode(bytes)
    }

    private fun download(url: String): Bitmap {
        val connection = URL(url).openConnection() as HttpURLConnection
        connection.connectTimeout = TIMEOUT_MS
        connection.readTimeout = TIMEOUT_MS
        try {
            return decode(connection.inputStream.use { it.readBytes() }, bars = Thumbnails.hasBars(url))
        } finally {
            connection.disconnect()
        }
    }

    /** The square in the middle of the picture; with [bars] it is the one between the black bars above and below. */
    private fun decode(data: ByteArray, bars: Boolean = false): Bitmap {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(data, 0, data.size, bounds)
        var sample = 1
        while (min(bounds.outWidth, bounds.outHeight) / (sample * 2) >= SIDE) sample *= 2
        val options = BitmapFactory.Options().apply { inSampleSize = sample }
        val full = BitmapFactory.decodeByteArray(data, 0, data.size, options)
            ?: throw IOException("Not a picture")
        val side = min(full.width, if (bars) full.height * 3 / 4 else full.height)
        val square = Bitmap.createBitmap(full, (full.width - side) / 2, (full.height - side) / 2, side, side)
        if (square !== full) full.recycle()
        return square
    }

    private companion object {
        const val TIMEOUT_MS = 10_000
        const val SIDE = 720
    }
}
