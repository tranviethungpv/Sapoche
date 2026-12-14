package app.sapoche

import app.sapoche.sync.TrackRef
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/**
 * The file a library is saved to and read back from: plain JSON, so that a person can look inside it. Songs are
 * listed once, and likes, playlists and listens point to them by video id.
 */
object LibraryBackup {

    /** The file is not a backup of ours, or is one from a newer app. */
    class FormatException(message: String) : Exception(message)

    fun toJson(backup: LibraryStore.Backup, at: Long): String {
        val songs = LinkedHashMap<String, TrackRef>()
        backup.liked.forEach { songs[it.track.videoId] = it.track }
        backup.listens.forEach { songs[it.track.videoId] = it.track }
        backup.playlists.forEach { p -> p.tracks.forEach { songs[it.videoId] = it } }
        backup.downloads.forEach { songs[it.track.videoId] = it.track }
        backup.skips.forEach { songs[it.track.videoId] = it.track }
        return JSONObject()
            .put("app", APP)
            .put("version", VERSION)
            .put("exportedAt", at)
            .put("songs", songsJson(songs.values))
            .put("liked", JSONArray().also { a -> backup.liked.forEach { a.put(JSONObject().put("id", it.track.videoId).put("at", it.at)) } })
            .put(
                "playlists",
                JSONArray().also { a ->
                    backup.playlists.forEach { p ->
                        a.put(
                            JSONObject().put("name", p.name).put("createdAt", p.createdAt).put("updatedAt", p.updatedAt)
                                .put("folder", p.folder ?: JSONObject.NULL)
                                .apply { if (p.offline) put("offline", true) }
                                .put("songs", JSONArray().also { ids -> p.tracks.forEach { ids.put(it.videoId) } }),
                        )
                    }
                },
            )
            .put("history", historyJson(backup.listens))
            .apply {
                if (backup.skips.isNotEmpty()) put("skips", skipsJson(backup.skips))
                if (backup.downloads.isNotEmpty()) put("downloads", entriesJson(backup.downloads))
                if (backup.offlineFolders.isNotEmpty()) put("offlineFolders", JSONArray(backup.offlineFolders))
                // An opaque text of the Dart side: nothing here reads it, and an older app leaves it alone
                if (backup.recap != null) put("recap", backup.recap)
            }
            .toString()
    }

    private fun entriesJson(entries: List<LibraryStore.Entry>) =
        JSONArray().also { a -> entries.forEach { a.put(JSONObject().put("id", it.track.videoId).put("at", it.at)) } }

    private fun historyJson(listens: List<LibraryStore.Entry>) = JSONArray().also { a ->
        listens.forEach {
            a.put(
                JSONObject().put("id", it.track.videoId).put("at", it.at).apply {
                    if (it.source != null) put("source", it.source)
                    if (it.playedPct != null) put("pct", it.playedPct)
                },
            )
        }
    }

    private fun skipsJson(skips: List<LibraryStore.Entry>) = JSONArray().also { a ->
        skips.forEach {
            a.put(
                JSONObject().put("id", it.track.videoId).put("at", it.at).apply {
                    if (it.source != null) put("source", it.source)
                },
            )
        }
    }

    private fun songsJson(songs: Collection<TrackRef>) = JSONObject().also { o ->
        songs.forEach {
            o.put(
                it.videoId,
                JSONObject().put("title", it.title).put("artist", it.artist).put("thumb", it.thumb ?: JSONObject.NULL).put("durMs", it.durMs)
                    .apply {
                        if (it.explicit) put("explicit", true)
                        if (it.year != null) put("year", it.year)
                    },
            )
        }
    }

    /**
     * What the sync reads: the same songs, likes and listens as [toJson], and the playlists and folders with the ids they have on
     * this phone, what was blocked and the marks on the taste. Not a file for a person to keep, and no version of its own.
     */
    fun snapshotJson(snapshot: LibraryStore.Snapshot): String {
        val songs = LinkedHashMap<String, TrackRef>()
        snapshot.liked.forEach { songs[it.track.videoId] = it.track }
        snapshot.listens.forEach { songs[it.track.videoId] = it.track }
        snapshot.playlists.forEach { p -> p.tracks.forEach { songs[it.videoId] = it } }
        snapshot.downloads.forEach { songs[it.track.videoId] = it.track }
        snapshot.skips.forEach { songs[it.track.videoId] = it.track }
        fun marked(list: List<LibraryStore.Marked>) = JSONArray().also { a ->
            list.forEach { a.put(JSONObject().put("kind", it.kind).put("key", it.key).put("label", it.label).put("at", it.at)) }
        }
        return JSONObject()
            .put("songs", songsJson(songs.values))
            .put("liked", JSONArray().also { a -> snapshot.liked.forEach { a.put(JSONObject().put("id", it.track.videoId).put("at", it.at)) } })
            .put(
                "playlists",
                JSONArray().also { a ->
                    snapshot.playlists.forEach { p ->
                        a.put(
                            JSONObject().put("id", p.id).put("name", p.name).put("folderId", p.folderId ?: JSONObject.NULL)
                                .put("createdAt", p.createdAt).put("updatedAt", p.updatedAt).put("offline", p.offline)
                                .put("songs", JSONArray().also { ids -> p.tracks.forEach { ids.put(it.videoId) } }),
                        )
                    }
                },
            )
            .put(
                "folders",
                JSONArray().also { a ->
                    snapshot.folders.forEach {
                        a.put(JSONObject().put("id", it.id).put("name", it.name).put("createdAt", it.createdAt).put("updatedAt", it.updatedAt).put("offline", it.offline))
                    }
                },
            )
            .put("history", historyJson(snapshot.listens))
            .put("skips", skipsJson(snapshot.skips))
            .put("blocked", marked(snapshot.blocked))
            .put("marks", marked(snapshot.marks))
            .put("downloads", entriesJson(snapshot.downloads))
            .toString()
    }

    /** Reads a file written by [toJson]. References to songs the file does not describe are skipped. */
    fun fromJson(text: String): LibraryStore.Backup {
        try {
            val root = JSONObject(text)
            val app = root.optString("app")
            if (app != APP && app != FORMER_APP) throw FormatException("Not a Sapoche backup")
            if (root.optInt("version") > VERSION) throw FormatException("Made by a newer version of Sapoche")
            val table = root.getJSONObject("songs")
            val songs = HashMap<String, TrackRef>()
            for (id in table.keys()) {
                val song = table.getJSONObject(id)
                val title = song.optString("title").take(MAX_TEXT)
                if (id.isBlank() || id.length > MAX_ID || title.isBlank()) continue
                songs[id] = TrackRef(
                    id,
                    title,
                    song.optString("artist").take(MAX_TEXT),
                    song.optString("thumb").takeIf { it.isNotBlank() && !song.isNull("thumb") },
                    song.optLong("durMs").coerceAtLeast(0),
                    explicit = song.optBoolean("explicit", false),
                    year = song.optString("year").takeIf { YEAR.matches(it) && !song.isNull("year") },
                )
            }
            fun entries(array: JSONArray?): List<LibraryStore.Entry> = array.objects().mapNotNull {
                songs[it.optString("id")]?.let { track -> LibraryStore.Entry(track, it.optLong("at")) }
            }
            fun history(array: JSONArray?): List<LibraryStore.Entry> = array.objects().mapNotNull {
                val track = songs[it.optString("id")] ?: return@mapNotNull null
                val source = it.optString("source").takeIf { s -> s.isNotBlank() && !it.isNull("source") }?.take(MAX_ID)
                val pct = if (it.has("pct") && !it.isNull("pct")) it.optInt("pct", -1).takeIf { p -> p in 0..100 } else null
                LibraryStore.Entry(track, it.optLong("at"), source = source, playedPct = pct)
            }
            fun skips(array: JSONArray?): List<LibraryStore.Entry> = array.objects().mapNotNull {
                val id = it.optString("id")
                if (id.isBlank()) {
                    EventLog.w("library", "backup skip left out: missing id")
                    return@mapNotNull null
                }
                val track = songs[id]
                if (track == null) {
                    EventLog.w("library", "backup skip left out: unknown song")
                    return@mapNotNull null
                }
                val source = it.optString("source").takeIf { s -> s.isNotBlank() && !it.isNull("source") }?.take(MAX_ID)
                LibraryStore.Entry(track, it.optLong("at"), source = source)
            }
            return LibraryStore.Backup(
                liked = entries(root.optJSONArray("liked")),
                playlists = root.optJSONArray("playlists").objects().map { p ->
                    LibraryStore.SavedPlaylist(
                        name = p.optString("name"),
                        createdAt = p.optLong("createdAt"),
                        updatedAt = p.optLong("updatedAt"),
                        folder = p.optString("folder").takeIf { it.isNotBlank() && !p.isNull("folder") }?.take(MAX_TEXT),
                        tracks = p.optJSONArray("songs")?.let { ids -> (0 until ids.length()).mapNotNull { songs[ids.optString(it)] } }.orEmpty(),
                        offline = p.optBoolean("offline", false),
                    )
                },
                listens = history(root.optJSONArray("history")),
                blocked = marked(root.optJSONArray("blocked")),
                marks = marked(root.optJSONArray("marks")),
                downloads = entries(root.optJSONArray("downloads")),
                offlineFolders = root.optJSONArray("offlineFolders")?.let { names ->
                    (0 until names.length()).map { names.optString(it).take(MAX_TEXT) }.filter { it.isNotBlank() }
                }.orEmpty(),
                recap = root.optString("recap").takeIf { it.isNotBlank() && !root.isNull("recap") },
                skips = skips(root.optJSONArray("skips")),
            )
        } catch (e: JSONException) {
            throw FormatException("Not a Sapoche backup")
        }
    }

    /** The blocks or marks of the sync (a file a person keeps has none); an entry without a kind or key is skipped. */
    private fun marked(array: JSONArray?): List<LibraryStore.Marked> = array.objects().mapNotNull {
        val kind = it.optString("kind").take(MAX_ID)
        val key = it.optString("key").take(MAX_TEXT)
        if (kind.isBlank() || key.isBlank()) null else LibraryStore.Marked(kind, key, it.optString("label").take(MAX_TEXT), it.optLong("at"))
    }

    private fun JSONArray?.objects(): List<JSONObject> =
        if (this == null) emptyList() else (0 until length()).mapNotNull { optJSONObject(it) }

    private const val APP = "sapoche"

    /** What backups say when the app wrote them as Unison: still read, since they are how a library moved to the renamed app. */
    private const val FORMER_APP = "unison"

    private const val VERSION = 1
    private const val MAX_ID = 32
    private const val MAX_TEXT = 300
    private val YEAR = Regex("""\d{4}""")
}
