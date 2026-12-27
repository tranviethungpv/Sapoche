package app.sapoche

import android.net.Uri

/** Cover addresses; the same rules as `sharpThumbnails` and `hasBars` in the Flutter app (`artwork.dart`). */
object Thumbnails {
    private val YOUTUBE_PATH = Regex("^/vi(?:_webp)?/([\\w-]{11})/")
    private val GOOGLE_SIZE = Regex("=w\\d+-h\\d+")
    private val WITH_BARS = setOf("hqdefault", "sddefault", "default", "0")

    /** The addresses to try for a big picture of [url], the best first and [url] itself last. */
    fun sharp(url: String): List<String> {
        val uri = Uri.parse(url)
        val host = uri.host ?: return listOf(url)
        val id = videoId(uri)
        if (id != null) {
            // Many videos have no maxresdefault; an address of hq720 is of a video that has it
            val next = if (name(uri) == "hq720") "hq720" else "sddefault"
            return listOf("https://i.ytimg.com/vi/$id/maxresdefault.jpg", "https://i.ytimg.com/vi/$id/$next.jpg", url).distinct()
        }
        if (host.endsWith("googleusercontent.com") || host.endsWith("ggpht.com")) {
            return listOf(url.replaceFirst(GOOGLE_SIZE, "=w1200-h1200"), url).distinct()
        }
        return listOf(url)
    }

    /** Whether the picture is 4:3 with a black bar above and below, each 1/8 of its height. One with `sqp` is already cut to 16:9. */
    fun hasBars(url: String): Boolean {
        val uri = Uri.parse(url)
        return videoId(uri) != null && uri.getQueryParameter("sqp") == null && name(uri) in WITH_BARS
    }

    private fun videoId(uri: Uri): String? =
        if (uri.host?.endsWith("ytimg.com") == true) YOUTUBE_PATH.find(uri.path ?: "")?.groupValues?.get(1) else null

    private fun name(uri: Uri): String = uri.lastPathSegment.orEmpty().substringBefore('.')
}
