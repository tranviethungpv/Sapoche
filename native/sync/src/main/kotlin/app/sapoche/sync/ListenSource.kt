package app.sapoche.sync

/** Where a song that plays came from, kept beside every listen and skip so the suggestions can be judged by their source. */
object ListenSource {
    /** Picked on purpose: a search, the library, a playlist. Also what an old row without a source is taken for. */
    const val CHOSEN = "chosen"

    /** Added by autoplay or by a radio, in the personal queue or in a room. */
    const val AUTO = "auto"

    /** Started from a shelf of the home page (Quick picks, a mix, Discover...). */
    const val SHELF = "shelf"

    /** In a room, a song another member put on the queue. */
    const val ROOM_OTHER = "room_other"

    /** What a song somebody else picked says about this person's taste, next to one they picked themselves (1). */
    const val OTHER_WEIGHT = 0.5

    fun weight(source: String?) = if (source == ROOM_OTHER) OTHER_WEIGHT else 1.0

    /** How much a skip counts by its source: skipping a song the person chose or another member picked weighs half. */
    fun skipWeight(source: String?) = when (source) {
        AUTO, SHELF -> 1.0
        else -> OTHER_WEIGHT
    }
}

/**
 * Remembers which songs of the queue were put there by autoplay or from a shelf, so a listen can say where it came
 * from. A song put on the queue by hand is forgotten here, because [ListenSource.CHOSEN] is what is left. Only the
 * latest [keep] songs are kept.
 */
class ListenSources(private val keep: Int = 400) {
    private val marked = LinkedHashMap<String, String>()

    /** Called after [mark] changes the table. */
    @Volatile
    var onChange: (() -> Unit)? = null

    fun mark(ids: Collection<String>, source: String) {
        var changed = false
        synchronized(this) {
            for (id in ids) {
                val removed = marked.remove(id)
                if (source != ListenSource.CHOSEN) {
                    marked[id] = source
                    changed = true
                } else if (removed != null) {
                    changed = true
                }
            }
            while (marked.size > keep) {
                marked.remove(marked.keys.first())
                changed = true
            }
        }
        if (changed) onChange?.invoke()
    }

    /** Encodes the table as `videoId\tsource` lines, oldest first, for lightweight persistence across restarts. */
    @Synchronized
    fun encode(): String = marked.entries.joinToString("\n") { "${it.key}\t${it.value}" }

    /** Restores entries encoded by [encode]; ignores malformed lines and keeps at most [keep]. Returns how many were restored. */
    @Synchronized
    fun restore(text: String): Int {
        var count = 0
        for (line in text.split('\n')) {
            val tab = line.indexOf('\t')
            if (tab <= 0 || tab >= line.length - 1) continue
            val id = line.substring(0, tab).trim()
            val source = line.substring(tab + 1).trim()
            if (id.isEmpty() || source.isEmpty() || source == ListenSource.CHOSEN) continue
            marked.remove(id)
            marked[id] = source
            count++
        }
        while (marked.size > keep) marked.remove(marked.keys.first())
        return marked.size
    }

    /**
     * The source of [videoId]. In a room, [item] is the queue item playing and [you] this device's public id: what
     * autoplay put there and what others put there say so themselves.
     */
    @Synchronized
    fun of(videoId: String, item: QueueItem? = null, you: String? = null): String {
        if (item != null) {
            if (item.auto) return ListenSource.AUTO
            if (you != null && item.addedBy != you) return ListenSource.ROOM_OTHER
        }
        return marked[videoId] ?: ListenSource.CHOSEN
    }
}
