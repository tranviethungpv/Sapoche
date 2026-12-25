package app.sapoche.sync

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class TasteTest {
    private val day = 24L * 60 * 60 * 1000
    private val now = 1_000 * day

    private fun song(id: String, artist: String = "Artist $id") = TrackRef(id, "Title $id", artist, null, 200_000)

    private fun heard(id: String, daysAgo: Int = 1, artist: String = "Artist $id") = Stamped(song(id, artist), now - daysAgo * day)

    private fun taste(
        heard: List<Stamped> = emptyList(),
        liked: List<Stamped> = emptyList(),
        skipped: List<Stamped> = emptyList(),
        hourOf: (Long) -> Int = { 12 },
    ) = Taste(heard, liked, skipped, now, hourOf)

    @Test
    fun `an artist is known once listened to`() {
        val taste = taste(heard = listOf(heard("a", artist = "Jack, K-ICM")))
        assertTrue(taste.knows("Jack"))
        assertTrue(taste.knows("jack - Topic"))
        assertFalse(taste.knows("Someone else"))
    }

    @Test
    fun `old listens count for less than new ones`() {
        val taste = taste(heard = listOf(heard("old", daysAgo = 90), heard("new", daysAgo = 1)))
        // Three half-lives later a listen is worth an eighth: the artist is not known any more
        assertFalse(taste.knows("Artist old"))
        assertTrue(taste.knows("Artist new"))
    }

    @Test
    fun `songs left again and again make an artist disliked`() {
        val skips = listOf(heard("a", 1, "Same"), heard("b", 2, "Same"))
        val taste = taste(skipped = skips)
        assertTrue(taste.dislikes("Same"))
        // A heard song of the artist makes up for a skip
        val mixed = taste(heard = listOf(heard("c", 1, "Same")), skipped = skips)
        assertFalse(mixed.dislikes("Same"))
    }

    @Test
    fun `a like weighs more than a listen`() {
        val taste = taste(heard = listOf(heard("a"), heard("b"), heard("b", 2)), liked = listOf(heard("a")))
        assertEquals(listOf("a", "b"), taste.seeds(2), "a: 1 listen and a like beat b: 2 listens")
    }

    @Test
    fun `seeds are the best loved songs, one for each artist`() {
        val listens = listOf(
            heard("a1", 1, "A"), heard("a1", 2, "A"), heard("a1", 3, "A"),
            heard("a2", 1, "A"), heard("a2", 2, "A"),
            heard("b1", 1, "B"),
            heard("c1", 1, "C"),
        )
        assertEquals(listOf("a1", "b1", "c1"), taste(heard = listens).seeds(3))
    }

    @Test
    fun `a song from a file on this phone is never a seed, but still tells what is liked`() {
        val taste = taste(heard = listOf(heard("local:0123456789abcdef", 1, "Mine"), heard("b", 2, "Other")))
        assertEquals(listOf("b"), taste.seeds(5))
        assertTrue(taste.knows("Mine"))
    }

    @Test
    fun `what is played at this hour does not seed from a file on this phone`() {
        val plays = (1..6).map { heard("local:0123456789abcdef", it, "Mine") }
        assertTrue(taste(heard = plays).contextSeeds("afternoon").isEmpty())
    }

    @Test
    fun `a second song of an artist fills a seed that would be empty`() {
        val listens = listOf(heard("a1", 1, "A"), heard("a1", 2, "A"), heard("a2", 1, "A"), heard("b1", 1, "B"))
        assertEquals(listOf("a1", "b1", "a2"), taste(heard = listens).seeds(3))
    }

    @Test
    fun `songs that were only skipped are not seeds, nor are blocked ones`() {
        val taste = taste(heard = listOf(heard("a"), heard("b"), heard("c")), skipped = listOf(heard("c"), heard("c", 2)))
        assertEquals(listOf("a", "b"), taste.seeds(5, Blocklist()))
        assertEquals(listOf("b"), taste.seeds(5, Blocklist(songs = setOf("a"))))
        assertEquals(listOf("a"), taste.seeds(5, Blocklist(artists = setOf("artist b"))))
    }

    @Test
    fun `the songs heard last are what autoplay falls back on`() {
        val listens = listOf(
            heard("old", 9), heard("a1", 3, "A"), heard("a2", 4, "A"), heard("new", 1), heard("left", 2), heard("used", 1), heard("local:0123456789abcdef", 1),
        )
        val taste = taste(heard = listens, skipped = listOf(heard("left", 1)))
        // One for each artist, the latest first; not a song used already, left more than heard, or from a file
        assertEquals(listOf("new", "a1", "old"), taste.recentSeeds(setOf("used"), count = 5).map { it.videoId })
        assertEquals(listOf("new"), taste.recentSeeds(setOf("used"), count = 1).map { it.videoId })
        assertEquals(listOf("a1", "old"), taste.recentSeeds(setOf("used"), Blocklist(songs = setOf("new")), 5).map { it.videoId })
    }

    @Test
    fun `nothing is known about someone who has not listened`() {
        val taste = taste()
        assertEquals(emptyList(), taste.seeds(5))
        assertFalse(taste.knows("Anyone"))
        assertFalse(taste.dislikes("Anyone"))
    }

    @Test
    fun `the time of day is cut in four`() {
        assertEquals(
            listOf("night", "morning", "morning", "afternoon", "afternoon", "evening", "evening", "night"),
            listOf(4, 5, 10, 11, 16, 17, 21, 22).map(Taste::bucketOf),
        )
    }

    @Test
    fun `what is played at this hour seeds the mix for it`() {
        // Each listen has a moment of its own, so the test can say which hour it was at
        fun at(id: String, daysAgo: Int, ms: Long) = Stamped(song(id), now - daysAgo * day - ms)
        val morning = (1..5).map { at("m1", it, 1_000) } + (1..2).map { at("m2", it, 2_000) }
        val evening = (1..3).map { at("e1", it, 3_000) }
        val hours = mapOf(1_000L to 8, 2_000L to 8, 3_000L to 20)
        val taste = taste(heard = morning + evening, hourOf = { hours.getValue((now - it) % day) })
        assertEquals(listOf("m1", "m2"), taste.contextSeeds("morning").map { it.videoId })
        assertEquals(emptyList(), taste.contextSeeds("evening").map { it.videoId }, "three listens do not make a habit")
        assertEquals(emptyList(), taste.contextSeeds("night"))
    }

    @Test
    fun `two songs of one artist are one seed for a time of day`() {
        val listens = (1..4).map { heard("s1", it, "Same") } + (1..3).map { heard("s2", it, "Same") } + listOf(heard("o", 1, "Other"))
        val taste = taste(heard = listens)
        assertEquals(listOf("s1", "o"), taste.contextSeeds("afternoon").map { it.videoId })
    }

    @Test
    fun `a song another member picked counts for less than one chosen`() {
        val others = Stamped(song("o"), now, ListenSource.weight(ListenSource.ROOM_OTHER))
        // Half a point is just the line for an artist to be known; a skipped one of theirs does not weigh a whole skip
        assertTrue(taste(heard = listOf(others)).knows("Artist o"))
        assertFalse(taste(heard = listOf(others.copy(weight = 0.4))).knows("Artist o"))
        val skipped = Stamped(song("s", "Same"), now - day, ListenSource.weight(ListenSource.ROOM_OTHER))
        assertFalse(taste(skipped = listOf(skipped, skipped.copy(track = song("t", "Same")), skipped.copy(track = song("u", "Same")))).dislikes("Same"))
        assertTrue(taste(skipped = listOf(heard("s", 1, "Same"), heard("t", 1, "Same"), heard("u", 1, "Same"))).dislikes("Same"))
    }

    @Test
    fun `only songs another member picked are weighed down`() {
        assertEquals(0.5, ListenSource.weight(ListenSource.ROOM_OTHER))
        for (source in listOf(null, ListenSource.CHOSEN, ListenSource.AUTO, ListenSource.SHELF)) assertEquals(1.0, ListenSource.weight(source))
    }

    @Test
    fun `listen sources remember what autoplay and the shelves put on the queue`() {
        val sources = ListenSources(keep = 3)
        assertEquals(ListenSource.CHOSEN, sources.of("a"))
        sources.mark(listOf("a", "b"), ListenSource.AUTO)
        sources.mark(listOf("c"), ListenSource.SHELF)
        assertEquals(listOf(ListenSource.AUTO, ListenSource.AUTO, ListenSource.SHELF), listOf("a", "b", "c").map { sources.of(it) })
        // Put on the queue by hand later, it is a choice again
        sources.mark(listOf("a"), ListenSource.CHOSEN)
        assertEquals(ListenSource.CHOSEN, sources.of("a"))
        // The oldest is forgotten past the limit
        sources.mark(listOf("d", "e"), ListenSource.AUTO)
        assertEquals(ListenSource.CHOSEN, sources.of("b"))
        assertEquals(ListenSource.AUTO, sources.of("e"))
    }

    @Test
    fun `in a room the queue item says whether it was autoplay's or another member's`() {
        val sources = ListenSources()
        sources.mark(listOf("v"), ListenSource.SHELF)
        fun item(by: String, auto: Boolean = false) = QueueItem("i", "v", "T", "A", null, 1000, by, auto)
        assertEquals(ListenSource.AUTO, sources.of("v", item("dev-b", auto = true), "dev-a"))
        assertEquals(ListenSource.ROOM_OTHER, sources.of("v", item("dev-b"), "dev-a"))
        assertEquals(ListenSource.SHELF, sources.of("v", item("dev-a"), "dev-a"), "this person's own pick keeps the source it was started from")
    }

    @Test
    fun `listen sources encode and restore across restarts respecting the limit and notifying on change`() {
        var changes = 0
        val first = ListenSources(keep = 2).apply { onChange = { changes++ } }
        first.mark(listOf("a"), ListenSource.AUTO)
        first.mark(listOf("b"), ListenSource.SHELF)
        first.mark(listOf("c"), ListenSource.AUTO)
        assertEquals(3, changes)
        val encoded = first.encode()

        val restored = ListenSources(keep = 2)
        val count = restored.restore("$encoded\nbadline\n\tauto\nx\tchosen")
        assertEquals(2, count)
        assertEquals(ListenSource.CHOSEN, restored.of("a"))
        assertEquals(ListenSource.SHELF, restored.of("b"))
        assertEquals(ListenSource.AUTO, restored.of("c"))
    }

    @Test
    fun `skipWeight halves chosen skips and dislikes requires two distinct songs`() {
        assertEquals(0.5, ListenSource.skipWeight(ListenSource.CHOSEN))
        assertEquals(0.5, ListenSource.skipWeight(ListenSource.ROOM_OTHER))
        assertEquals(1.0, ListenSource.skipWeight(ListenSource.AUTO))
        assertEquals(1.0, ListenSource.skipWeight(ListenSource.SHELF))

        val oneSongRepeated = Taste(
            heard = emptyList(),
            liked = emptyList(),
            skipped = listOf(heard("a1", 1, "Band"), heard("a1", 2, "Band"), heard("a1", 3, "Band")),
            now = now,
        )
        assertFalse(oneSongRepeated.dislikes("Band"), "skipping one song repeatedly does not ban the whole artist")

        val twoSongs = Taste(
            heard = emptyList(),
            liked = emptyList(),
            skipped = listOf(heard("a1", 1, "Band"), heard("a2", 2, "Band")),
            now = now,
        )
        assertTrue(twoSongs.dislikes("Band"))
    }

    @Test
    fun `an artist is a name in plain letters`() {
        assertEquals("sơn tùng m tp", Taste.artistKey("Sơn Tùng M-TP"))
        assertEquals("jack", Taste.artistKey("Jack & K-ICM"))
        assertEquals("noo phước thịnh", Taste.artistKey("Noo Phước Thịnh - Topic"))
        assertEquals("Jack", Taste.artistLabel("Jack, K-ICM"))
    }

    @Test
    fun `a song the person asked not to count is left out of everything it did`() {
        val listens = listOf(heard("a", 1, "Adele"), heard("a", 2, "Adele"), heard("b", 1, "Beck"))
        val full = taste(heard = listens)
        val quiet = Taste(listens, emptyList(), emptyList(), now, { 12 }, quietSongs = setOf("a"))
        assertTrue(full.knows("Adele"))
        assertFalse(quiet.knows("Adele"), "the plays of that song were all of the artist's")
        assertEquals(0.0, quiet.songScore("a"))
        assertTrue(quiet.knows("Beck"))
        assertEquals(listOf("b"), quiet.seeds(5))
    }

    @Test
    fun `an artist the person wants fewer suggestions of has no score, is no seed and is never offered`() {
        val listens = listOf(heard("a", 1, "Adele"), heard("b", 1, "Beck"), heard("c", 1, "Cher"))
        val quiet = Taste(listens, emptyList(), emptyList(), now, { 12 }, quietArtists = setOf("beck"))
        assertTrue(quiet.isQuiet("Beck - Topic"))
        assertFalse(quiet.knows("Beck"))
        assertEquals(0.0, quiet.artistScore("Beck"))
        assertEquals(listOf("a", "c"), quiet.seeds(5).sorted())
        assertEquals(listOf("a", "c"), quiet.offer(5).map { it.videoId }.sorted(), "and a room is not told of them")
        // The songs are still in the taste, so they can still be played and shown where they were
        assertTrue(quiet.songScore("b") > 0)
    }

    @Test
    fun `a song a new person started with counts as heard when it was chosen`() {
        val label = """{"videoId":"bNp9pn0ni3I","title":"Chiều hôm ấy","artist":"Jaykii","thumb":"https://x/t.jpg","durMs":215000}"""
        val stamped = TasteMarks.starter(label, now - day)!!
        assertEquals(TrackRef("bNp9pn0ni3I", "Chiều hôm ấy", "Jaykii", "https://x/t.jpg", 215000), stamped.track)
        assertTrue(taste(heard = listOf(stamped)).knows("Jaykii"))
        assertNull(TasteMarks.starter("not json", 1))
        assertNull(TasteMarks.starter("""{"title":"no id"}""", 1))
    }

    @Test
    fun `one song played over and over makes an artist less loved than many songs`() {
        val one = taste(heard = (1..4).map { heard("x", it, "One") })
        val many = taste(heard = (1..4).map { heard("m$it", it, "Many") })
        assertTrue(one.artistScore("One") < many.artistScore("Many"))
        assertTrue(one.songScore("x") > many.songScore("m1"), "the song itself keeps every listen")
        assertEquals(1.0 + kotlin.math.ln(4.0), Taste.diminished(4.0), 1e-9)
        assertEquals(0.5, Taste.diminished(0.5))
    }

    @Test
    fun `a guest of a song gets a share of it when the person hears them as the first artist too`() {
        val alone = taste(heard = listOf(heard("g", 1, "Guest")))
        val featured = taste(heard = listOf(heard("g", 1, "Guest"), heard("a", 1, "Main feat. Guest")))
        assertEquals(alone.artistScore("Guest") * 1.5, featured.artistScore("Guest"), 1e-9)
        // A word of a band's name is never taken for an artist
        val band = taste(heard = listOf(heard("m", 1, "Mumford & Sons")))
        assertEquals(listOf("mumford"), band.artistScores().map { it.key })
    }

    @Test
    fun `every artist of a credit, the first first`() {
        assertEquals(listOf("a", "b", "c"), Taste.artistKeys("A feat. B & C"))
        assertEquals(listOf("sơn tùng m tp"), Taste.artistKeys("Sơn Tùng M-TP - Topic"))
        assertEquals(listOf("jack", "k icm"), Taste.artistKeys("Jack, K-ICM, Jack"))
    }

    @Test
    fun `half the seeds take turns from day to day`() {
        fun on(day: Long) = Taste((1..30).flatMap { n -> (1..(31 - n)).map { Stamped(song("s$n", "Artist $n"), day * this.day - it * 1000L) } }, emptyList(), emptyList(), day * this.day)
        val today = on(1_000).seeds(8)
        val tomorrow = on(1_001).seeds(8)
        assertEquals(8, today.size)
        assertEquals(listOf("s1", "s2", "s3", "s4"), today.take(4), "the best loved are always there")
        assertEquals(today.take(4), tomorrow.take(4))
        assertTrue(today.drop(4) != tomorrow.drop(4), "the rest take turns")
        assertEquals(today, on(1_000).seeds(8), "the same all day")
        assertTrue(today.drop(4).all { it.removePrefix("s").toInt() in 5..24 })
    }

    @Test
    fun `a listen left before half of the song counts for half`() {
        assertEquals(Taste.PARTIAL, Taste.share(20))
        assertEquals(1.0, Taste.share(50))
        assertEquals(1.0, Taste.share(null), "not known: it still plays, or was heard before this was kept")
        val early = taste(heard = listOf(Stamped(song("a"), now - day, Taste.share(20))))
        val whole = taste(heard = listOf(Stamped(song("a"), now - day, Taste.share(95))))
        assertEquals(whole.songScore("a") / 2, early.songScore("a"), 1e-9)
    }

    @Test
    fun `the seeds turn at the person's midnight, not at UTC's`() {
        val hanoi = 7 * 60 * 60 * 1000
        // 23:30 and 00:30 in Hanoi are 16:30 and 17:30 of the same day in UTC
        val before = 1_000 * day + (16 * 60 + 30) * 60_000L
        val after = before + 60 * 60_000L
        assertEquals(Math.floorDiv(before, day), Math.floorDiv(after, day))
        assertEquals(Taste.dayOf(before, hanoi) + 1, Taste.dayOf(after, hanoi))
        assertEquals(Taste.dayOf(before, 0), Taste.dayOf(after, 0))
    }

    @Test
    fun `a single old skip or a skip followed by a listen does not reject a song forever`() {
        val oldSkip = taste(skipped = listOf(Stamped(song("old"), now - 60 * day)))
        assertFalse(oldSkip.rejects("old"), "an old skip decays past DROP_BELOW")
        val recovered = taste(
            heard = listOf(Stamped(song("rec"), now - day)),
            skipped = listOf(Stamped(song("rec"), now - day)),
        )
        assertTrue(recovered.songScore("rec") < 0 && !recovered.rejects("rec"), "+1 - 1.2 = -0.2 is above DROP_BELOW")
        val freshSkip = taste(skipped = listOf(Stamped(song("bad"), now - day)))
        assertTrue(freshSkip.rejects("bad"), "a recent skip is below DROP_BELOW")
        // contextSeeds keeps a song slightly below 0 (-0.2) and drops one below DROP_BELOW
        val ctx = Taste(
            heard = (1..5).map { Stamped(song("m$it", "A$it"), now - it * day) } + Stamped(song("rec", "Rec"), now - day),
            liked = emptyList(),
            skipped = listOf(Stamped(song("rec", "Rec"), now - day)),
            now = now,
            hourOf = { 8 },
        )
        assertTrue(ctx.contextSeeds("morning", count = 6).any { it.videoId == "rec" })
    }
}
