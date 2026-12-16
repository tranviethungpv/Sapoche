package app.sapoche.sync

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class SuggestionsTest {

    private fun song(id: String, sec: Long = 200) = TrackRef(id, "Title $id", "Artist", null, sec * 1000)

    private fun ids(list: List<TrackRef>) = list.map { it.videoId }

    @Test
    fun `seeds take turns`() {
        val mixed = Suggestions.mix(
            listOf(listOf(song("a1"), song("a2"), song("a3")), listOf(song("b1"), song("b2")), listOf(song("c1"))),
            exclude = emptySet(),
            limit = 10,
        )
        assertEquals(listOf("a1", "b1", "c1", "a2", "b2", "a3"), ids(mixed))
    }

    @Test
    fun `hour long mixes and clips are not songs`() {
        val mixed = Suggestions.mix(
            listOf(listOf(song("mix", 3600), song("clip", 20), song("ok", 200), song("edge", 600), song("short", 60))),
            emptySet(),
            10,
        )
        assertEquals(listOf("ok", "edge", "short"), ids(mixed))
    }

    @Test
    fun `songs already known are left out`() {
        val mixed = Suggestions.mix(listOf(listOf(song("a"), song("b"), song("c"))), exclude = setOf("a", "c"), limit = 10)
        assertEquals(listOf("b"), ids(mixed))
    }

    @Test
    fun `a song two seeds agree on comes once`() {
        val mixed = Suggestions.mix(listOf(listOf(song("x"), song("a")), listOf(song("x"), song("b"))), emptySet(), 10)
        assertEquals(listOf("x", "b", "a"), ids(mixed), "the second seed skips the repeat and gives its next song")
    }

    @Test
    fun `the video, the audio and the lyrics of one song are one song`() {
        fun key(title: String, artist: String) = Suggestions.songKey(TrackRef("id", title, artist, null, 200_000))
        val song = key("Lạc Trôi", "Sơn Tùng M-TP - Topic")
        assertEquals(song, key("Lạc Trôi (Official Music Video)", "Sơn Tùng M-TP Official"))
        assertEquals(song, key("Sơn Tùng M-TP - Lạc Trôi [Lyrics]", "Sơn Tùng M-TP"))
        assertEquals(song, key("LẠC TRÔI | OFFICIAL MV", "Sơn Tùng M-TP"))
        assertEquals(song, key("Lạc Trôi ft. Someone", "Sơn Tùng M-TP"))
        assertEquals(key("Hello", "Adele"), key("Adele - Hello (Live at the BBC)", "AdeleVEVO"))
        assertTrue(key("Hello", "Adele") != key("Hello", "Lionel Richie"), "the same title by another artist")
        assertTrue(key("Hello - Remix", "Adele") != key("Hello", "Adele"), "a dash that is not the artist stays")
        assertEquals("id", key("(Official Video)", "Adele"), "a title of nothing but brackets is only itself")
    }

    @Test
    fun `another version of a song taken or left out comes no more`() {
        fun t(id: String, title: String) = TrackRef(id, title, "Adele", null, 200_000)
        var versions = 0
        val mixed = Suggestions.mix(
            listOf(listOf(t("seed", "Hello"), t("mv", "Hello (Official Video)"), t("a", "Skyfall")), listOf(t("b", "Skyfall [Lyrics]"), t("c", "Easy On Me"))),
            exclude = setOf("seed"),
            limit = 10,
            version = { versions++ },
        )
        assertEquals(listOf("a", "c"), ids(mixed))
        assertEquals(2, versions)
        val taste = Taste(emptyList(), emptyList(), emptyList(), 0)
        val lists = listOf(listOf(t("seed", "Hello"), t("mv", "Hello (Official Video)"), t("a", "Skyfall"), t("b", "Skyfall [Lyrics]")))
        assertEquals(listOf("a"), ids(Suggestions.compose(lists, taste, Blocklist(), setOf("seed"), 10)))
        assertEquals(listOf("a"), ids(Suggestions.discover(lists, taste, Blocklist(), setOf("seed"), 10)))
    }

    @Test
    fun `it stops at the limit`() {
        val mixed = Suggestions.mix(listOf(listOf(song("a"), song("b")), listOf(song("c"), song("d"))), emptySet(), 3)
        assertEquals(listOf("a", "c", "b"), ids(mixed))
    }

    @Test
    fun `a seed that has nothing does not hold up the others`() {
        val mixed = Suggestions.mix(listOf(emptyList(), listOf(song("a"), song("b"))), emptySet(), 10)
        assertEquals(listOf("a", "b"), ids(mixed))
    }

    @Test
    fun `nothing in, nothing out`() {
        assertEquals(emptyList(), Suggestions.mix(emptyList(), emptySet(), 5))
        assertEquals(emptyList(), Suggestions.mix(listOf(listOf(song("a"))), emptySet(), 0))
    }

    private fun by(id: String, artist: String) = TrackRef(id, "Title $id", artist, null, 200_000)

    private fun tasteOf(vararg known: String): Taste {
        val now = 1_000L * 24 * 60 * 60 * 1000
        return Taste(known.mapIndexed { i, a -> Stamped(by("k$i", a), now - 1000) }, emptyList(), emptyList(), now)
    }

    @Test
    fun `what the mix is told to refuse stays out`() {
        val mixed = Suggestions.mix(listOf(listOf(song("a"), song("b"), song("c"))), emptySet(), 10) { it.videoId != "b" }
        assertEquals(listOf("a", "c"), ids(mixed))
    }

    @Test
    fun `mostly artists the person knows, with new ones in between`() {
        val known = (1..9).map { by("k$it", "Known $it") }
        val fresh = (1..9).map { by("f$it", "Fresh $it") }
        val taste = tasteOf(*(1..9).map { "Known $it" }.toTypedArray())
        val mixed = Suggestions.compose(listOf(known + fresh), taste, Blocklist(), emptySet(), 10)
        // Three of ten come from artists the person does not know, at the third, sixth and ninth place
        assertEquals(listOf("k1", "k2", "f1", "k3", "k4", "f2", "k5", "k6", "f3", "k7"), ids(mixed))
    }

    @Test
    fun `when one kind runs out the other fills the list`() {
        val taste = tasteOf("Known")
        val onlyFresh = Suggestions.compose(listOf(listOf(by("f1", "A"), by("f2", "B"), by("f3", "C"))), taste, Blocklist(), emptySet(), 10)
        assertEquals(listOf("f1", "f2", "f3"), ids(onlyFresh))
        val onlyKnown = Suggestions.compose(
            listOf(listOf(by("k1", "Known"), by("k2", "Known"), by("k3", "Known"))), taste, Blocklist(), emptySet(), 10,
        )
        assertEquals(listOf("k1", "k2"), ids(onlyKnown), "and no artist comes more than twice")
    }

    @Test
    fun `blocked and disliked artists are never offered`() {
        val now = 1_000L * 24 * 60 * 60 * 1000
        val skipped = listOf(Stamped(by("s1", "Disliked"), now - 1000), Stamped(by("s2", "Disliked"), now - 2000))
        val taste = Taste(emptyList(), emptyList(), skipped, now)
        val lists = listOf(listOf(by("a", "Disliked"), by("b", "Blocked"), by("c", "Fine"), by("d", "Fine 2")))
        val mixed = Suggestions.compose(lists, taste, Blocklist(artists = setOf("blocked")), setOf("d"), 10)
        assertEquals(listOf("c"), ids(mixed))
    }

    @Test
    fun `discover offers one song of each artist that is new`() {
        val taste = tasteOf("Known")
        val lists = listOf(
            listOf(by("k1", "Known"), by("n1", "New"), by("n2", "New"), by("m1", "More")),
            listOf(by("o1", "Other"), by("n3", "New")),
        )
        assertEquals(listOf("n1", "o1", "m1"), ids(Suggestions.discover(lists, taste, Blocklist(), emptySet(), 10)))
        assertEquals(listOf("n1"), ids(Suggestions.discover(lists, taste, Blocklist(), emptySet(), 1)))
    }

    @Test
    fun `ranking keeps the order of the radio for a stranger`() {
        val list = listOf(by("a", "X"), by("b", "Y"), by("c", "Z"), by("d", "W"))
        assertEquals(listOf("a", "b", "c", "d"), ids(Suggestions.rank(list, Taste(emptyList(), emptyList(), emptyList(), 0))))
    }

    @Test
    fun `ranking lifts songs by artists the person loves, a few places at most`() {
        val taste = tasteOf("Loved")
        // The loved artist's song stands fifth: what it adds is worth four places, and no more
        val list = listOf(by("a", "A"), by("b", "B"), by("c", "C"), by("d", "D"), by("e", "Loved"))
        assertEquals(listOf("e", "a", "b", "c", "d"), ids(Suggestions.rank(list, taste)))
        val far = listOf(by("a", "A"), by("b", "B"), by("c", "C"), by("d", "D"), by("e", "E"), by("f", "F"), by("g", "G"), by("h", "H"), by("i", "Loved"))
        assertEquals("a", ids(Suggestions.rank(far, taste)).first(), "at the ninth place it does not reach the top")
    }

    @Test
    fun `a song left more than it was heard is dropped`() {
        val now = 1_000L * 24 * 60 * 60 * 1000
        val skipped = listOf(Stamped(by("bad", "Y"), now - 1000))
        val taste = Taste(emptyList(), emptyList(), skipped, now)
        assertEquals(listOf("ok"), ids(Suggestions.rank(listOf(by("bad", "Y"), by("ok", "Z")), taste)))
    }

    @Test
    fun `no artist comes more than twice`() {
        val taste = tasteOf("Known")
        val list = (1..8).map { by("k$it", "Known") } + listOf(by("n1", "New 1"), by("n2", "New 2"))
        assertEquals(listOf("k1", "k2", "n1", "n2"), ids(Suggestions.rank(list, taste)))
    }

    @Test
    fun `every fifth place is for an artist not known yet when the list has one`() {
        val taste = tasteOf("A", "B", "C", "D", "E")
        val list = listOf(by("a", "A"), by("b", "B"), by("c", "C"), by("d", "D"), by("e", "E"), by("s", "Stranger"))
        // By score e would be fifth; the place is for the stranger
        assertEquals(listOf("a", "b", "c", "d", "s", "e"), ids(Suggestions.rank(list, taste)))
        // With no stranger in the list the place goes to whoever is next
        assertEquals(listOf("a", "b", "c", "d", "e"), ids(Suggestions.rank(list.dropLast(1), taste)))
    }

    @Test
    fun `ranking gives the same order every time`() {
        val taste = tasteOf("Known")
        val list = listOf(by("a", "Known"), by("b", "B"), by("c", "Known"), by("d", "D"), by("e", "E"), by("f", "F"))
        assertEquals(ids(Suggestions.rank(list, taste)), ids(Suggestions.rank(list, taste)))
    }

    @Test
    fun `an artist the person wants fewer suggestions of is no stranger to be tried`() {
        val now = 1_000L * 24 * 60 * 60 * 1000
        val taste = Taste(listOf(Stamped(by("k0", "Known"), now - 1000)), emptyList(), emptyList(), now, quietArtists = setOf("quiet"))
        val lists = listOf(listOf(by("q1", "Quiet"), by("n1", "New"), by("k1", "Known")))
        assertEquals(listOf("n1"), ids(Suggestions.discover(lists, taste, Blocklist(), emptySet(), 10)))
        assertEquals(listOf("k1", "n1"), ids(Suggestions.compose(lists, taste, Blocklist(), emptySet(), 10)))
        // And autoplay does not keep a place for them either
        val ranked = Suggestions.rank(listOf(by("a", "Known"), by("b", "Known 2"), by("c", "Known 3"), by("d", "Known 4"), by("q", "Quiet"), by("s", "Stranger")), taste)
        assertEquals("s", ranked[4].videoId)
    }

    @Test
    fun `autoplay carries on from the chosen song and the last song heard`() {
        // Autoplay's songs after the chosen song "c", the latest first: a3 was left, a2 was heard
        assertEquals(listOf("c", "a2"), Suggestions.carryOnSeeds("c", listOf("a3", "a2", "a1"), heard = setOf("a2", "a1")))
        assertEquals(listOf("c"), Suggestions.carryOnSeeds("c", emptyList(), emptySet()))
    }

    @Test
    fun `after two songs left in a row autoplay goes back to the chosen song`() {
        assertEquals(2, Suggestions.skipStreak(listOf("a3", "a2", "a1"), setOf("a1")))
        assertEquals(listOf("c"), Suggestions.carryOnSeeds("c", listOf("a3", "a2", "a1"), heard = setOf("a1")))
    }

    @Test
    fun `a room that left two of autoplay's songs in a row is not given more like the last one`() {
        // The seeds of a room: the last song (autoplay's a3), then what the members chose and offered
        val seeds = listOf("a3", "m1", "o1")
        assertEquals(listOf("m1", "o1"), Suggestions.roomSeeds(seeds, listOf("a3", "a2", "a1"), heard = setOf("a1")))
        assertEquals(seeds, Suggestions.roomSeeds(seeds, listOf("a3", "a2", "a1"), heard = setOf("a2", "a1")), "one left is not enough")
        assertEquals(listOf("m1"), Suggestions.roomSeeds(listOf("m1"), emptyList(), emptySet()), "a member's song is never left out")
        assertEquals(listOf("a3"), Suggestions.roomSeeds(listOf("a3"), listOf("a3", "a2"), emptySet()), "with no other seed it stays")
    }

    @Test
    fun `a loved song heard this week comes back once it rested, one in five at most and never first`() {
        val now = 1_000L * 24 * 60 * 60 * 1000
        val hour = 60L * 60 * 1000
        val listens = listOf("f1", "f2").flatMap { id -> (1..3).map { Stamped(by(id, "Loved $id"), now - 3 * 24 * hour - it * hour) } } +
            Stamped(by("once", "Once"), now - 3 * 24 * hour)
        val taste = Taste(listens, emptyList(), emptyList(), now)
        assertEquals(setOf("f1"), Suggestions.familiar(setOf("f1", "f2", "once"), heardLately = setOf("f2"), taste), "f2 was heard lately, once is not loved enough")
        val familiar = setOf("f1", "f2")
        val list = listOf(by("f1", "Loved f1"), by("f2", "Loved f2"), by("a", "A"), by("b", "B"), by("c", "C"), by("d", "D"), by("e", "E"))
        assertEquals(listOf("a", "f1", "b", "c", "d", "e", "f2"), ids(Suggestions.rank(list, taste, familiar)))
        // Loved songs alone are better than nothing
        assertEquals(listOf("f1", "f2"), ids(Suggestions.rank(list.take(2), taste, familiar)))
    }

    @Test
    fun `asked for what the person knows, two loved songs in five may come back, asked for what is new their fondness counts for half (G12)`() {
        val now = 1_000L * 24 * 60 * 60 * 1000
        val hour = 60L * 60 * 1000
        val listens = listOf("f1", "f2").flatMap { id -> (1..3).map { Stamped(by(id, "Loved $id"), now - 3 * 24 * hour - it * hour) } }
        val taste = Taste(listens, emptyList(), emptyList(), now)
        val familiar = setOf("f1", "f2")
        val list = listOf(by("f1", "Loved f1"), by("f2", "Loved f2"), by("a", "A"), by("b", "B"), by("c", "C"), by("d", "D"), by("e", "E"))
        assertEquals(listOf("a", "f1", "f2", "b", "c", "d", "e"), ids(Suggestions.rank(list, taste, familiar, familiarShare = 2)))

        val loved = tasteOf("Loved")
        val fifth = listOf(by("a", "A"), by("b", "B"), by("c", "C"), by("d", "D"), by("e", "Loved"))
        assertEquals(listOf("e", "a", "b", "c", "d"), ids(Suggestions.rank(fifth, loved)))
        assertEquals("a", ids(Suggestions.rank(fifth, loved, affinityScale = 0.0)).first(), "the loved artist is not lifted to the top")
    }

    @Test
    fun `the room's taste counts every member the same and lifts what others shared, for half of the weight (G9)`() {
        val room = Suggestions.groupTaste(listOf(listOf("Friend", "Friend", "Solo"), listOf("friend"), listOf("Other")))
        assertEquals(1.0, room[Taste.artistKey("Friend")], "two of three members shared it, the most shared")
        assertEquals(0.5, room[Taste.artistKey("Other")], "one of three: half as much")
        assertEquals(0.5, room[Taste.artistKey("Solo")], "a member who shares two songs of an artist counts once")
        assertTrue(Suggestions.groupTaste(emptyList()).isEmpty())
        assertTrue(Suggestions.groupTaste(listOf(emptyList(), emptyList())).isEmpty())

        val mine = tasteOf("Mine")
        val list = listOf(by("a", "A"), by("b", "B"), by("c", "C"), by("d", "Friend"), by("e", "E"), by("f", "F"))
        val alone = ids(Suggestions.rank(list, mine))
        val together = ids(Suggestions.rank(list, mine, group = room))
        assertTrue(together.indexOf("d") < alone.indexOf("d"), "the room's favourite is pulled up, as Jam does: $alone then $together")
        assertEquals(alone.toSet(), together.toSet(), "nothing is added or lost")
        val withMine = listOf(by("a", "A"), by("m", "Mine"), by("e", "Friend"))
        assertEquals("m", ids(Suggestions.rank(withMine, mine, group = Suggestions.groupTaste(listOf(listOf("Friend"))))).first(), "half and half: the device's own favourite still comes first")
    }

    @Test
    fun `rank keeps a song with one old skip or a skip plus listen, and drops a freshly skipped song`() {
        val now = 1_000L * 24 * 60 * 60 * 1000
        val day = 24L * 60 * 60 * 1000
        val taste = Taste(
            heard = listOf(Stamped(by("rec", "A"), now - day)),
            liked = emptyList(),
            skipped = listOf(
                Stamped(by("old", "B"), now - 60 * day),
                Stamped(by("rec", "A"), now - day),
                Stamped(by("bad", "C"), now - day),
            ),
            now = now,
        )
        val ranked = ids(Suggestions.rank(listOf(by("old", "B"), by("rec", "A"), by("bad", "C")), taste))
        assertEquals(listOf("old", "rec"), ranked)
    }

    @Test
    fun `mix drops other versions matched by excludeKeys even when the heard version is not in the radio`() {
        val mv = TrackRef("mv1", "Lac Troi (Official MV)", "Son Tung M-TP", null, 200_000)
        val audio = TrackRef("aud1", "Lac Troi", "Son Tung M-TP", null, 200_000)
        val other = TrackRef("oth1", "Other Song", "Other", null, 200_000)
        var dropped = 0
        val mixed = Suggestions.mix(
            listOf(listOf(mv, other)),
            exclude = setOf("aud1"),
            limit = 10,
            version = { dropped++ },
            excludeKeys = setOf(Suggestions.songKey(audio)),
        )
        assertEquals(listOf("oth1"), ids(mixed))
        assertEquals(1, dropped)
    }

    @Test
    fun `vote lifts a song in two radios and leaves a single radio in the exact same order`() {
        val now = 1_000L * 24 * 60 * 60 * 1000
        val taste = Taste(listOf(Stamped(by("k", "Known"), now - 1000)), emptyList(), emptyList(), now)
        val r1 = listOf(by("a1", "A1"), by("both", "Shared"), by("a2", "A2"))
        val r2 = listOf(by("b1", "B1"), by("both", "Shared"), by("b2", "B2"))
        val pool = Suggestions.mix(listOf(r1, r2), emptySet(), 10)
        val (votes, counts) = Suggestions.vote(listOf(r1, r2), listOf(1.0, 0.7))
        assertEquals(2, counts[Suggestions.songKey(by("both", "Shared"))])
        val ranked = ids(Suggestions.rank(pool, taste, votes = votes))
        assertEquals("both", ranked.first(), "song appearing in both radios beats top of a single radio")
        // Single radio with weight 1.0 gives the exact same order as rank without votes
        val singlePool = Suggestions.mix(listOf(r1), emptySet(), 10)
        val (singleVotes, _) = Suggestions.vote(listOf(r1), listOf(1.0))
        assertEquals(ids(Suggestions.rank(singlePool, taste)), ids(Suggestions.rank(singlePool, taste, votes = singleVotes)))
    }

    @Test
    fun `newArtistAim adapts within 3 to 8 and rank enforces both ceiling and floor`() {
        val now = 1_000L * 24 * 60 * 60 * 1000
        // Below 20 suggested songs keeps default 1 in 5
        val sparse = Suggestions.newArtistAim(listOf(Triple("A", now - 1000, ListenSource.AUTO)), emptyList(), now)
        assertTrue(!sparse.enough)
        assertEquals(5, sparse.every)

        // High new-artist skip rate lowers share (higher `every`)
        val heard = listOf(Triple("Known", now - 40L * 86400_000, ListenSource.CHOSEN)) +
            (1..15).map { Triple("Known", now - it * 1000L, ListenSource.AUTO) }
        val skipped = (1..15).map { Triple("New$it", now - it * 1000L, ListenSource.AUTO) }
        val cautious = Suggestions.newArtistAim(heard, skipped, now)
        assertTrue(cautious.enough)
        assertTrue(cautious.every in 6..8)

        // Ceiling in rank pulls known artists ahead when strangers exceed 1 in `strangerEvery`
        val taste = Taste(listOf(Stamped(by("k0", "Known1"), now - 1000), Stamped(by("k1", "Known2"), now - 1000)), emptyList(), emptyList(), now)
        val radio = listOf(by("s1", "New1"), by("s2", "New2"), by("s3", "New3"), by("s4", "New4"), by("k2", "Known1"), by("k3", "Known2"))
        val ranked = Suggestions.rank(radio, taste, strangerEvery = 5).take(5)
        val strangers = ranked.count { !taste.knows(it.artist) }
        assertTrue(strangers <= 3, "ceiling pulls known artists up when radio is mostly strangers, got $strangers")
    }

    @Test
    fun `two songs of one artist are kept apart, also from the song before the first`() {
        val list = listOf(by("a1", "A"), by("a2", "A"), by("b1", "B"), by("c1", "C"), by("a3", "A"))
        val (spread, moved) = Suggestions.keepApart(list, previousArtist = "A")
        assertEquals(listOf("b1", "a1", "c1", "a2", "a3"), ids(spread))
        assertEquals(2, moved)
        assertEquals(listOf("a1", "b1", "a2", "c1", "a3"), ids(Suggestions.keepApart(list, previousArtist = "B").first))
    }

    @Test
    fun `songs of one artist stay together when there is no other to put between`() {
        val list = listOf(by("a1", "A"), by("a2", "A"), by("a3", "A"))
        val (spread, moved) = Suggestions.keepApart(list, previousArtist = "A")
        assertEquals(listOf("a1", "a2", "a3"), ids(spread))
        assertEquals(0, moved)
    }

    @Test
    fun `only the moves within the batch are counted`() {
        val list = listOf(by("a1", "A"), by("b1", "B"), by("b2", "B"), by("c1", "C"))
        val (spread, moved) = Suggestions.keepApart(list, previousArtist = null, within = 2)
        assertEquals(listOf("a1", "b1", "c1", "b2"), ids(spread))
        assertEquals(0, moved)
    }
}
