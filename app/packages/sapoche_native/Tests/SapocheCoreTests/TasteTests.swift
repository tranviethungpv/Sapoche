import XCTest
@testable import SapocheCore

final class TasteTests: XCTestCase {
    private let day: Int64 = 24 * 60 * 60 * 1000
    private let now: Int64 = 1_000 * 24 * 60 * 60 * 1000

    private func song(_ id: String, _ artist: String? = nil) -> TrackRef {
        TrackRef(videoId: id, title: "Title \(id)", artist: artist ?? "Artist \(id)", thumb: nil, durMs: 200_000)
    }

    private func heard(_ id: String, _ daysAgo: Int64 = 1, _ artist: String? = nil) -> Stamped {
        Stamped(track: song(id, artist), at: now - daysAgo * day)
    }

    private func make(heard: [Stamped] = [], liked: [Stamped] = [], skipped: [Stamped] = [], hourOf: ((Int64) -> Int)? = nil) -> Taste {
        Taste(heard: heard, liked: liked, skipped: skipped, now: now, hourOf: hourOf ?? { _ in 12 })
    }

    func testAnArtistIsKnownOnceListenedTo() {
        let taste = make(heard: [heard("a", 1, "Jack, K-ICM")])
        XCTAssertTrue(taste.knows("Jack"))
        XCTAssertTrue(taste.knows("jack - Topic"))
        XCTAssertFalse(taste.knows("Someone else"))
    }

    func testOldListensCountForLessThanNewOnes() {
        let taste = make(heard: [heard("old", 90), heard("new", 1)])
        // Three half-lives later a listen is worth an eighth: the artist is not known any more
        XCTAssertFalse(taste.knows("Artist old"))
        XCTAssertTrue(taste.knows("Artist new"))
    }

    func testSongsLeftAgainAndAgainMakeAnArtistDisliked() {
        let skips = [heard("a", 1, "Same"), heard("b", 2, "Same")]
        XCTAssertTrue(make(skipped: skips).dislikes("Same"))
        // A heard song of the artist makes up for a skip
        XCTAssertFalse(make(heard: [heard("c", 1, "Same")], skipped: skips).dislikes("Same"))
    }

    func testASongAnotherMemberPickedCountsForLessThanOneChosen() {
        let others = Stamped(track: song("o"), at: now, weight: ListenSource.weight(ListenSource.roomOther))
        // Half a point is just the line for an artist to be known; a skipped one of theirs does not weigh a whole skip
        XCTAssertTrue(make(heard: [others]).knows("Artist o"))
        XCTAssertFalse(make(heard: [Stamped(track: song("o"), at: now, weight: 0.4)]).knows("Artist o"))
        let skipped = (["s", "t", "u"]).map { Stamped(track: song($0, "Same"), at: now - day, weight: ListenSource.weight(ListenSource.roomOther)) }
        XCTAssertFalse(make(skipped: skipped).dislikes("Same"))
        XCTAssertTrue(make(skipped: [heard("s", 1, "Same"), heard("t", 1, "Same"), heard("u", 1, "Same")]).dislikes("Same"))
    }

    func testOnlySongsAnotherMemberPickedAreWeighedDown() {
        XCTAssertEqual(ListenSource.weight(ListenSource.roomOther), 0.5)
        for source in [nil, ListenSource.chosen, ListenSource.auto, ListenSource.shelf] { XCTAssertEqual(ListenSource.weight(source), 1) }
    }

    func testListenSourcesRememberWhatAutoplayAndTheShelvesPutOnTheQueue() {
        let sources = ListenSources(keep: 3)
        XCTAssertEqual(sources.of("a"), ListenSource.chosen)
        sources.mark(["a", "b"], source: ListenSource.auto)
        sources.mark(["c"], source: ListenSource.shelf)
        XCTAssertEqual(["a", "b", "c"].map { sources.of($0) }, [ListenSource.auto, ListenSource.auto, ListenSource.shelf])
        // Put on the queue by hand later, it is a choice again
        sources.mark(["a"], source: ListenSource.chosen)
        XCTAssertEqual(sources.of("a"), ListenSource.chosen)
        // The oldest is forgotten past the limit
        sources.mark(["d", "e"], source: ListenSource.auto)
        XCTAssertEqual(sources.of("b"), ListenSource.chosen)
        XCTAssertEqual(sources.of("e"), ListenSource.auto)
    }

    func testInARoomTheQueueItemSaysWhetherItWasAutoplaysOrAnotherMembers() {
        let sources = ListenSources()
        sources.mark(["v"], source: ListenSource.shelf)
        func item(_ by: String, auto: Bool = false) -> QueueItem { QueueItem(id: "i", videoId: "v", title: "T", artist: "A", thumb: nil, durMs: 1000, addedBy: by, auto: auto) }
        XCTAssertEqual(sources.of("v", item: item("dev-b", auto: true), you: "dev-a"), ListenSource.auto)
        XCTAssertEqual(sources.of("v", item: item("dev-b"), you: "dev-a"), ListenSource.roomOther)
        XCTAssertEqual(sources.of("v", item: item("dev-a"), you: "dev-a"), ListenSource.shelf)
    }

    func testASongThePersonAskedNotToCountIsLeftOutOfEverythingItDid() {
        let listens = [heard("a", 1, "Adele"), heard("a", 2, "Adele"), heard("b", 1, "Beck")]
        XCTAssertTrue(make(heard: listens).knows("Adele"))
        let quiet = Taste(heard: listens, liked: [], skipped: [], now: now, hourOf: { _ in 12 }, quietSongs: ["a"])
        XCTAssertFalse(quiet.knows("Adele"), "the plays of that song were all of the artist's")
        XCTAssertEqual(quiet.songScore("a"), 0)
        XCTAssertTrue(quiet.knows("Beck"))
        XCTAssertEqual(quiet.seeds(5), ["b"])
    }

    func testAnArtistThePersonWantsFewerSuggestionsOfHasNoScoreIsNoSeedAndIsNeverOffered() {
        let listens = [heard("a", 1, "Adele"), heard("b", 1, "Beck"), heard("c", 1, "Cher")]
        let quiet = Taste(heard: listens, liked: [], skipped: [], now: now, hourOf: { _ in 12 }, quietArtists: ["beck"])
        XCTAssertTrue(quiet.isQuiet("Beck - Topic"))
        XCTAssertFalse(quiet.knows("Beck"))
        XCTAssertEqual(quiet.artistScore("Beck"), 0)
        XCTAssertEqual(quiet.seeds(5).sorted(), ["a", "c"])
        XCTAssertEqual(quiet.offer(5).map(\.videoId).sorted(), ["a", "c"], "and a room is not told of them")
        // The songs are still in the taste, so they can still be played and shown where they were
        XCTAssertGreaterThan(quiet.songScore("b"), 0)
    }

    func testASongANewPersonStartedWithCountsAsHeardWhenItWasChosen() {
        let label = #"{"videoId":"bNp9pn0ni3I","title":"Chiều hôm ấy","artist":"Jaykii","thumb":"https://x/t.jpg","durMs":215000}"#
        let stamped = TasteMarks.starter(label: label, at: now - day)!
        XCTAssertEqual(stamped.track, TrackRef(videoId: "bNp9pn0ni3I", title: "Chiều hôm ấy", artist: "Jaykii", thumb: "https://x/t.jpg", durMs: 215000))
        XCTAssertTrue(make(heard: [stamped]).knows("Jaykii"))
        XCTAssertNil(TasteMarks.starter(label: "not json", at: 1))
        XCTAssertNil(TasteMarks.starter(label: #"{"title":"no id"}"#, at: 1))
    }

    func testListenSourcesEncodeAndRestoreAcrossRestartsRespectingTheLimit() {
        var changes = 0
        let first = ListenSources(keep: 2)
        first.onChange = { changes += 1 }
        first.mark(["a"], source: ListenSource.auto)
        first.mark(["b"], source: ListenSource.shelf)
        first.mark(["c"], source: ListenSource.auto)
        XCTAssertEqual(changes, 3)
        let encoded = first.encode()

        let restored = ListenSources(keep: 2)
        let count = restored.restore("\(encoded)\nbadline\n\tauto\nx\tchosen")
        XCTAssertEqual(count, 2)
        XCTAssertEqual(restored.of("a"), ListenSource.chosen)
        XCTAssertEqual(restored.of("b"), ListenSource.shelf)
        XCTAssertEqual(restored.of("c"), ListenSource.auto)
    }

    func testSkipWeightHalvesChosenSkipsAndDislikesRequiresTwoDistinctSongs() {
        XCTAssertEqual(ListenSource.skipWeight(ListenSource.chosen), 0.5)
        XCTAssertEqual(ListenSource.skipWeight(ListenSource.roomOther), 0.5)
        XCTAssertEqual(ListenSource.skipWeight(ListenSource.auto), 1.0)
        XCTAssertEqual(ListenSource.skipWeight(ListenSource.shelf), 1.0)

        let oneSongRepeated = make(skipped: [heard("a1", 1, "Band"), heard("a1", 2, "Band"), heard("a1", 3, "Band")])
        XCTAssertFalse(oneSongRepeated.dislikes("Band"))

        let twoSongs = make(skipped: [heard("a1", 1, "Band"), heard("a2", 2, "Band")])
        XCTAssertTrue(twoSongs.dislikes("Band"))
    }

    func testALikeWeighsMoreThanAListen() {
        let taste = make(heard: [heard("a"), heard("b"), heard("b", 2)], liked: [heard("a")])
        XCTAssertEqual(taste.seeds(2), ["a", "b"], "a: 1 listen and a like beat b: 2 listens")
    }

    func testSeedsAreTheBestLovedSongsOneForEachArtist() {
        let listens = [
            heard("a1", 1, "A"), heard("a1", 2, "A"), heard("a1", 3, "A"),
            heard("a2", 1, "A"), heard("a2", 2, "A"),
            heard("b1", 1, "B"),
            heard("c1", 1, "C"),
        ]
        XCTAssertEqual(make(heard: listens).seeds(3), ["a1", "b1", "c1"])
    }

    func testASecondSongOfAnArtistFillsASeedThatWouldBeEmpty() {
        let listens = [heard("a1", 1, "A"), heard("a1", 2, "A"), heard("a2", 1, "A"), heard("b1", 1, "B")]
        XCTAssertEqual(make(heard: listens).seeds(3), ["a1", "b1", "a2"])
    }

    func testSongsThatWereOnlySkippedAreNotSeedsNorAreBlockedOnes() {
        let taste = make(heard: [heard("a"), heard("b"), heard("c")], skipped: [heard("c"), heard("c", 2)])
        XCTAssertEqual(taste.seeds(5), ["a", "b"])
        XCTAssertEqual(taste.seeds(5, block: Blocklist(songs: ["a"])), ["b"])
        XCTAssertEqual(taste.seeds(5, block: Blocklist(artists: ["artist b"])), ["a"])
    }

    func testNothingIsKnownAboutSomeoneWhoHasNotListened() {
        let taste = make()
        XCTAssertEqual(taste.seeds(5), [])
        XCTAssertFalse(taste.knows("Anyone"))
        XCTAssertFalse(taste.dislikes("Anyone"))
    }

    func testTheTimeOfDayIsCutInFour() {
        XCTAssertEqual([4, 5, 10, 11, 16, 17, 21, 22].map(Taste.bucketOf),
                       ["night", "morning", "morning", "afternoon", "afternoon", "evening", "evening", "night"])
    }

    func testWhatIsPlayedAtThisHourSeedsTheMixForIt() {
        // Each listen has a moment of its own, so the test can say which hour it was at
        func at(_ id: String, _ daysAgo: Int64, _ ms: Int64) -> Stamped { Stamped(track: song(id), at: now - daysAgo * day - ms) }
        let morning = (1...5).map { at("m1", Int64($0), 1_000) } + (1...2).map { at("m2", Int64($0), 2_000) }
        let evening = (1...3).map { at("e1", Int64($0), 3_000) }
        let hours: [Int64: Int] = [1_000: 8, 2_000: 8, 3_000: 20]
        let taste = make(heard: morning + evening, hourOf: { hours[(self.now - $0) % self.day] ?? 12 })
        XCTAssertEqual(taste.contextSeeds("morning").map(\.videoId), ["m1", "m2"])
        XCTAssertEqual(taste.contextSeeds("evening").map(\.videoId), [], "three listens do not make a habit")
        XCTAssertEqual(taste.contextSeeds("night").map(\.videoId), [])
    }

    func testTheSongsHeardLastAreWhatAutoplayFallsBackOn() {
        let listens = [heard("old", 9), heard("a1", 3, "A"), heard("a2", 4, "A"), heard("new", 1), heard("left", 2), heard("used", 1),
                       heard("local:0123456789abcdef", 1)]
        let taste = make(heard: listens, skipped: [heard("left", 1)])
        // One for each artist, the latest first; not a song used already, left more than heard, or from a file
        XCTAssertEqual(taste.recentSeeds(skip: ["used"], count: 5).map(\.videoId), ["new", "a1", "old"])
        XCTAssertEqual(taste.recentSeeds(skip: ["used"], count: 1).map(\.videoId), ["new"])
        XCTAssertEqual(taste.recentSeeds(skip: ["used"], block: Blocklist(songs: ["new"]), count: 5).map(\.videoId), ["a1", "old"])
    }

    func testTwoSongsOfOneArtistAreOneSeedForATimeOfDay() {
        let listens = (1...4).map { heard("s1", Int64($0), "Same") } + (1...3).map { heard("s2", Int64($0), "Same") } + [heard("o", 1, "Other")]
        XCTAssertEqual(make(heard: listens).contextSeeds("afternoon").map(\.videoId), ["s1", "o"])
    }

    func testAnArtistIsANameInPlainLetters() {
        XCTAssertEqual(Taste.artistKey("Sơn Tùng M-TP"), "sơn tùng m tp")
        XCTAssertEqual(Taste.artistKey("Jack & K-ICM"), "jack")
        XCTAssertEqual(Taste.artistKey("Noo Phước Thịnh - Topic"), "noo phước thịnh")
        XCTAssertEqual(Taste.artistLabel("Jack, K-ICM"), "Jack")
    }

    func testOneSongPlayedOverAndOverMakesAnArtistLessLovedThanManySongs() {
        let one = make(heard: (1...4).map { heard("x", Int64($0), "One") })
        let many = make(heard: (1...4).map { heard("m\($0)", Int64($0), "Many") })
        XCTAssertLessThan(one.artistScore("One"), many.artistScore("Many"))
        XCTAssertGreaterThan(one.songScore("x"), many.songScore("m1"), "the song itself keeps every listen")
        XCTAssertEqual(Taste.diminished(4), 1 + log(4.0), accuracy: 1e-9)
        XCTAssertEqual(Taste.diminished(0.5), 0.5)
    }

    func testAGuestOfASongGetsAShareOfItWhenThePersonHearsThemAsTheFirstArtistToo() {
        let alone = make(heard: [heard("g", 1, "Guest")])
        let featured = make(heard: [heard("g", 1, "Guest"), heard("a", 1, "Main feat. Guest")])
        XCTAssertEqual(featured.artistScore("Guest"), alone.artistScore("Guest") * 1.5, accuracy: 1e-9)
        // A word of a band's name is never taken for an artist
        XCTAssertEqual(make(heard: [heard("m", 1, "Mumford & Sons")]).artistScores().map(\.key), ["mumford"])
    }

    func testEveryArtistOfACreditTheFirstFirst() {
        XCTAssertEqual(Taste.artistKeys("A feat. B & C"), ["a", "b", "c"])
        XCTAssertEqual(Taste.artistKeys("Sơn Tùng M-TP - Topic"), ["sơn tùng m tp"])
        XCTAssertEqual(Taste.artistKeys("Jack, K-ICM, Jack"), ["jack", "k icm"])
    }

    func testHalfTheSeedsTakeTurnsFromDayToDay() {
        func on(_ d: Int64) -> Taste {
            let listens = (1...30).flatMap { n in (1...(31 - n)).map { Stamped(track: song("s\(n)", "Artist \(n)"), at: d * day - Int64($0) * 1000) } }
            return Taste(heard: listens, liked: [], skipped: [], now: d * day)
        }
        let today = on(1_000).seeds(8)
        let tomorrow = on(1_001).seeds(8)
        XCTAssertEqual(today.count, 8)
        XCTAssertEqual(Array(today.prefix(4)), ["s1", "s2", "s3", "s4"], "the best loved are always there")
        XCTAssertEqual(Array(today.prefix(4)), Array(tomorrow.prefix(4)))
        XCTAssertNotEqual(Array(today.dropFirst(4)), Array(tomorrow.dropFirst(4)), "the rest take turns")
        XCTAssertEqual(today, on(1_000).seeds(8), "the same all day")
        XCTAssertTrue(today.dropFirst(4).allSatisfy { (5...24).contains(Int($0.dropFirst())!) })
    }

    func testAListenLeftBeforeHalfOfTheSongCountsForHalf() {
        XCTAssertEqual(Taste.share(20), Taste.partial)
        XCTAssertEqual(Taste.share(50), 1)
        XCTAssertEqual(Taste.share(nil), 1, "not known: it still plays, or was heard before this was kept")
        let early = Taste(heard: [Stamped(track: song("a"), at: now - day, weight: Taste.share(20))], liked: [], skipped: [], now: now)
        let whole = Taste(heard: [Stamped(track: song("a"), at: now - day, weight: Taste.share(95))], liked: [], skipped: [], now: now)
        XCTAssertEqual(early.songScore("a"), whole.songScore("a") / 2, accuracy: 1e-9)
    }

    func testTheSeedsTurnAtThePersonsMidnightNotAtUtcs() {
        let hanoi = 7 * 60 * 60 * 1000
        // 23:30 and 00:30 in Hanoi are 16:30 and 17:30 of the same day in UTC
        let before = 1_000 * day + (16 * 60 + 30) * 60_000
        let after = before + 60 * 60_000
        XCTAssertEqual(Taste.dayOf(before, offsetMs: hanoi) + 1, Taste.dayOf(after, offsetMs: hanoi))
        XCTAssertEqual(Taste.dayOf(before, offsetMs: 0), Taste.dayOf(after, offsetMs: 0))
    }

    func testRejectsAllowsOldSkipAndSkipPlusListen() {
        let old = TrackRef(videoId: "old", title: "Old", artist: "B", thumb: nil, durMs: 200_000)
        let rec = TrackRef(videoId: "rec", title: "Rec", artist: "A", thumb: nil, durMs: 200_000)
        let bad = TrackRef(videoId: "bad", title: "Bad", artist: "C", thumb: nil, durMs: 200_000)
        let taste = Taste(
            heard: [Stamped(track: rec, at: now - day)],
            liked: [],
            skipped: [
                Stamped(track: old, at: now - 60 * day),
                Stamped(track: rec, at: now - day),
                Stamped(track: bad, at: now - day),
            ],
            now: now
        )
        XCTAssertFalse(taste.rejects("old"))
        XCTAssertFalse(taste.rejects("rec"))
        XCTAssertTrue(taste.rejects("bad"))
        XCTAssertEqual(Suggestions.rank([old, rec, bad], taste: taste).map(\.videoId), ["old", "rec"])
    }

    func testMixDropsOtherVersionsMatchedByExcludeKeys() {
        let mv = TrackRef(videoId: "mv1", title: "Lac Troi (Official MV)", artist: "Son Tung M-TP", thumb: nil, durMs: 200_000)
        let audio = TrackRef(videoId: "aud1", title: "Lac Troi", artist: "Son Tung M-TP", thumb: nil, durMs: 200_000)
        let other = TrackRef(videoId: "oth1", title: "Other Song", artist: "Other", thumb: nil, durMs: 200_000)
        var dropped = 0
        let mixed = Suggestions.mix([[mv, other]], exclude: ["aud1"], limit: 10, version: { dropped += 1 }, excludeKeys: [Suggestions.songKey(audio)])
        XCTAssertEqual(mixed.map(\.videoId), ["oth1"])
        XCTAssertEqual(dropped, 1)
    }

    func testVoteLiftsSongInTwoRadiosAndKeepsSingleRadioOrderIdentical() {
        func by(_ id: String, _ artist: String) -> TrackRef { TrackRef(videoId: id, title: "Title \(id)", artist: artist, thumb: nil, durMs: 200_000) }
        let taste = Taste(heard: [Stamped(track: by("k", "Known"), at: now - 1000)], liked: [], skipped: [], now: now)
        let r1 = [by("a1", "A1"), by("both", "Shared"), by("a2", "A2")]
        let r2 = [by("b1", "B1"), by("both", "Shared"), by("b2", "B2")]
        let pool = Suggestions.mix([r1, r2], exclude: [], limit: 10)
        let (votes, counts) = Suggestions.vote([r1, r2], weights: [1.0, 0.7])
        XCTAssertEqual(counts[Suggestions.songKey(by("both", "Shared"))], 2)
        XCTAssertEqual(Suggestions.rank(pool, taste: taste, votes: votes).first?.videoId, "both")
        let singlePool = Suggestions.mix([r1], exclude: [], limit: 10)
        let (singleVotes, _) = Suggestions.vote([r1], weights: [1.0])
        XCTAssertEqual(Suggestions.rank(singlePool, taste: taste).map(\.videoId), Suggestions.rank(singlePool, taste: taste, votes: singleVotes).map(\.videoId))
    }

    func testNewArtistAimAdaptsAndRankEnforcesCeiling() {
        func by(_ id: String, _ artist: String) -> TrackRef { TrackRef(videoId: id, title: "Title \(id)", artist: artist, thumb: nil, durMs: 200_000) }
        let sparse = Suggestions.newArtistAim(heard: [("A", now - 1000, ListenSource.auto)], skipped: [], now: now)
        XCTAssertFalse(sparse.enough)
        XCTAssertEqual(sparse.every, 5)

        let heard: [(String, Int64, String?)] = [("Known", now - 40 * day, ListenSource.chosen)] +
            (1...15).map { ("Known", now - Int64($0) * 1000, ListenSource.auto) }
        let skipped: [(String, Int64, String?)] = (1...15).map { ("New\($0)", now - Int64($0) * 1000, ListenSource.auto) }
        let cautious = Suggestions.newArtistAim(heard: heard, skipped: skipped, now: now)
        XCTAssertTrue(cautious.enough)
        XCTAssertTrue((6...8).contains(cautious.every))

        let taste = Taste(heard: [Stamped(track: by("k0", "Known1"), at: now - 1000), Stamped(track: by("k1", "Known2"), at: now - 1000)], liked: [], skipped: [], now: now)
        let radio = [by("s1", "New1"), by("s2", "New2"), by("s3", "New3"), by("s4", "New4"), by("k2", "Known1"), by("k3", "Known2")]
        let ranked = Suggestions.rank(radio, taste: taste, strangerEvery: 5).prefix(5)
        XCTAssertLessThanOrEqual(ranked.filter { !taste.knows($0.artist) }.count, 3)
    }
}
