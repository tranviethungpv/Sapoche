package app.sapoche.sync

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class ContextAutoplayTest {

    private fun song(id: String, title: String, artist: String, durMs: Long = 200_000L) =
        TrackRef(id, title, artist, null, durMs)

    @Test
    fun a1AffinityReachTapersFrom16To32() {
        assertEquals(1.0, Suggestions.affinityReach(0))
        assertEquals(1.0, Suggestions.affinityReach(15))
        assertEquals(1.0, Suggestions.affinityReach(16))
        assertEquals(0.5, Suggestions.affinityReach(22))
        assertEquals(0.0, Suggestions.affinityReach(28))
        assertEquals(0.0, Suggestions.affinityReach(48))
    }

    @Test
    fun a1MojitoRadioWithVnTasteDropsLateVnTracks() {
        val now = 1_700_000_000_000L
        val vnTaste = Taste(
            heard = List(12) { Stamped(song("v$it", "Lạc Trôi $it", "Sơn Tùng M-TP"), now - it * 1000L) } +
                List(8) { Stamped(song("d$it", "Bài Này Chill Phết $it", "Đen"), now - it * 1000L) },
            liked = emptyList(),
            skipped = emptyList(),
            now = now,
        )
        // Build a 49-song Mandopop radio with 5 Vietnamese tracks injected at positions 28, 36, 38, 40, 48
        val radio = ArrayList<TrackRef>()
        val vnPositions = mapOf(
            28 to song("vn1", "Chúng Ta Của Hiện Tại", "Sơn Tùng M-TP"),
            36 to song("vn2", "Hãy Trao Cho Anh", "Sơn Tùng M-TP"),
            38 to song("vn3", "Lối Nhỏ", "Đen"),
            40 to song("vn4", "Mang Tiền Về Cho Mẹ", "Đen"),
            48 to song("vn5", "Chạy Ngay Đi", "Sơn Tùng M-TP"),
        )
        for (i in 0 until 49) {
            radio += vnPositions[i] ?: song("zh$i", "晴天 $i", "周杰倫 $i")
        }
        val bestPos = Suggestions.bestPositions(listOf(radio))
        val picked = Suggestions.rank(radio, vnTaste, strangerEvery = 5, bestPos = bestPos).take(20)
        val vnInTop20 = picked.count { it.videoId.startsWith("vn") }
        assertEquals(0, vnInTop20, "A1 must not lift late VN tracks (pos >= 32) or force them via overStranger into top 20")
    }

    @Test
    fun a2MusicRegionClassifiesScriptsChipsAndArtists() {
        assertEquals(MusicRegion.ZH, MusicRegion.fromScript("晴天", "周杰倫").region)
        assertFalse(MusicRegion.fromScript("晴天", "周杰倫").sure)
        assertEquals(MusicRegion.JA, MusicRegion.fromScript("夜に駆ける", "YOASOBI").region)
        assertTrue(MusicRegion.fromScript("夜に駆ける", "YOASOBI").sure)
        assertEquals(MusicRegion.KO, MusicRegion.fromScript("봄날", "방탄소년단").region)
        assertEquals(MusicRegion.VI, MusicRegion.fromScript("Bài Này Chill Phết", "Đen").region)
        assertEquals(MusicRegion.TH, MusicRegion.fromScript("คิด(แต่ไม่)ถึง", "Tilly Birds").region)
        assertEquals(MusicRegion.IN, MusicRegion.fromScript("केसरिया", "Arijit Singh").region)
        assertEquals(MusicRegion.ES, MusicRegion.fromScript("Año Nuevo", "Bad Bunny").region)
        assertEquals(MusicRegion.UNKNOWN, MusicRegion.fromScript("Blinding Lights", "The Weeknd").region)

        assertEquals(MusicRegion.ZH, MusicRegion.fromChip("Mandopop"))
        assertEquals(MusicRegion.ZH, MusicRegion.fromChip("Cantopop"))
        assertEquals(MusicRegion.VI, MusicRegion.fromChip("V-pop"))
        assertEquals(MusicRegion.JA, MusicRegion.fromChip("J-pop"))
        assertEquals(MusicRegion.KO, MusicRegion.fromChip("Korean dance"))
        assertEquals(MusicRegion.IN, MusicRegion.fromChip("Hindi"))
        assertEquals(MusicRegion.ES, MusicRegion.fromChip("Reggaeton"))
        assertNull(MusicRegion.fromChip("Popular"))
        assertNull(MusicRegion.fromChip("Discover"))

        // Artist majority vote resolves Japanese kanji-only title
        val library = listOf(
            song("j1", "夜に駆ける", "YOASOBI"),
            song("j2", "アイドル", "YOASOBI"),
        )
        val artistRegions = MusicRegion.buildArtistRegions(library)
        assertEquals(MusicRegion.JA, MusicRegion.classify(song("j3", "群青", "YOASOBI"), artistRegions))
    }

    @Test
    fun a4ContextProfilePureVsMixedAndRepresentativeSeeds() {
        val pureZh = (1..6).map { song("z$it", "歌曲$it", if (it <= 3) "周杰倫" else "林俊傑") }
        val profile = MusicRegion.profile(pureZh)
        assertTrue(profile.pure)
        assertEquals(MusicRegion.ZH, profile.dominant)
        assertEquals(100, profile.dominantPct)
        assertEquals(1.0, profile.fit(MusicRegion.ZH))
        assertEquals(0.5, profile.fit(MusicRegion.UNKNOWN))
        assertEquals(0.0, profile.fit(MusicRegion.VI))

        // Representative seeds exclude anchor and rotate by round
        val reps0 = MusicRegion.representativeSeeds(pureZh, anchor = "z6", profile = profile, round = 0, maxExtra = 2)
        val reps1 = MusicRegion.representativeSeeds(pureZh, anchor = "z6", profile = profile, round = 1, maxExtra = 2)
        assertEquals(2, reps0.size)
        assertFalse("z6" in reps0)
        assertEquals(2, reps1.size)

        // Single-song context with region chip becomes pure
        val single = MusicRegion.profile(listOf(song("m1", "Mojito", "Jay Chou")), singleSeedRegion = MusicRegion.ZH)
        assertTrue(single.pure)
        assertEquals(MusicRegion.ZH, single.dominant)

        // Mixed 50/50 playlist is not pure and preserves secondary fit
        val mixed = (1..3).map { song("z$it", "晴天$it", "周杰倫") } + (1..3).map { song("v$it", "Lạc Trôi $it", "Sơn Tùng M-TP") }
        val mixedProfile = MusicRegion.profile(mixed)
        assertFalse(mixedProfile.pure)
        assertEquals(1.0, mixedProfile.fit(MusicRegion.ZH))
        assertEquals(1.0, mixedProfile.fit(MusicRegion.VI))
    }

    @Test
    fun a5AndA7PureContextCapsOffContextAndStrictDropsIt() {
        val now = 1_700_000_000_000L
        val vnTaste = Taste(
            heard = List(15) { Stamped(song("v$it", "Lạc Trôi $it", "Sơn Tùng M-TP"), now - it * 1000L) },
            liked = emptyList(),
            skipped = emptyList(),
            now = now,
        )
        // Even with VN songs in the upper half of the radio, pure zh context keeps first 3 clean and <= 1/10 off-context
        val pool = ArrayList<TrackRef>()
        pool += song("vn1", "Chúng Ta Của Hiện Tại", "Sơn Tùng M-TP")
        pool += song("vn2", "Hãy Trao Cho Anh", "Sơn Tùng M-TP")
        for (i in 1..18) pool += song("zh$i", "晴天 $i", "周杰倫 $i")

        val profile = MusicRegion.profile((1..6).map { song("c$it", "花海 $it", "周杰倫") })
        val picked = Suggestions.rank(
            pool,
            vnTaste,
            context = profile,
            regionOf = { MusicRegion.classify(it) },
        ).take(10)
        assertTrue(picked.take(3).none { MusicRegion.classify(it) == MusicRegion.VI }, "first 3 must never be off-context")
        assertTrue(picked.count { MusicRegion.classify(it) == MusicRegion.VI } <= 1, "at most 1 in 10 off-context")

        // A7: strictOffContext = true drops the off-context slot completely
        val strict = Suggestions.rank(
            pool,
            vnTaste,
            context = profile,
            regionOf = { MusicRegion.classify(it) },
            strictOffContext = true,
        ).take(10)
        assertEquals(0, strict.count { MusicRegion.classify(it) == MusicRegion.VI })
    }

    @Test
    fun contextArtistBonusAndStrictUnknownFitKeepVietnameseArtistEnglishSongInVpop() {
        val now = 1_700_000_000_000L
        val usTaste = Taste(
            heard = List(12) { Stamped(song("u$it", "Sunflower $it", "Post Malone"), now - it * 1000L) },
            liked = emptyList(),
            skipped = emptyList(),
            now = now,
        )
        // Seed: "SUPERCAR — Sơn Tùng M-TP" (pure vi with V-pop chip radio)
        val pool = listOf(
            song("us1", "Sunflower (Remix)", "Post Malone"),
            song("us2", "Dulce", "Jesse McCartney"),
            song("us3", "Waistline", "Brush1"),
            song("vn1", "Em Xinh", "MONO"),
            song("vn2", "Có Đôi Điều", "Shiki"),
            song("vn3", "Yêu 5", "Rhymastic"),
            song("vn4", "Nắng Ấm Ngang Qua", "Sơn Tùng M-TP"),
            song("vn5", "Lệ Lưu Ly", "Vũ Phụng Tiên"),
            song("vn6", "Tiến Hay Lùi", "Bùi Công Nam"),
            song("vn7", "Come My Way", "Sơn Tùng M-TP"),
            song("vn8", "Dấu Mưa", "Trung Quân Idol"),
            song("vn9", "Tràn Bộ Nhớ", "Dương Domic"),
            song("vn10", "Thấy Trung Nhân Giữa Thiên Hạ", "Tăng Duy Tân"),
        )
        val trackRegions = mapOf("vn1" to MusicRegion.VI, "vn7" to MusicRegion.VI)
        val profile = MusicRegion.profile(listOf(song("seed", "SUPERCAR", "Sơn Tùng M-TP")), singleSeedRegion = MusicRegion.VI)
        val picked = Suggestions.rank(
            pool,
            usTaste,
            context = profile,
            regionOf = { MusicRegion.classify(it, trackRegions = trackRegions) },
            contextArtists = setOf(Taste.artistKey("Sơn Tùng M-TP")),
            unknownFit = 0.35,
        ).take(10)
        // First 3 must not contain unknown US-UK songs, and context artist (Sơn Tùng M-TP) is boosted into top 3
        assertTrue(picked.take(3).none { it.videoId.startsWith("us") })
        assertTrue(picked.take(3).any { it.artist == "Sơn Tùng M-TP" })
        assertTrue(picked.count { it.videoId.startsWith("us") } <= 1)
    }
}
