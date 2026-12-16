import Foundation

/// Coarse music-region classifier (A2) and context profile builder (A4) for context-aware autoplay.
/// Pure, offline, deterministic — mirrors `MusicRegion.kt` and `music_region.dart`.
enum MusicRegion {
    static let zh = "zh"
    static let ja = "ja"
    static let ko = "ko"
    static let vi = "vi"
    static let th = "th"
    static let `in` = "in"
    static let es = "es"
    static let west = "west"
    static let other = "other"
    static let unknown = "?"

    /// Pure-context threshold: dominant region >= 80% with at least 5 labelled tracks.
    static let pureMinPct = 80
    static let pureMinLabelled = 5

    /// Minimum certain script votes for an artist to carry a region for Latin-titled tracks.
    static let artistMinVotes = 2

    struct ScriptResult: Equatable, Sendable {
        let region: String
        let sure: Bool
    }

    struct ContextProfile: Equatable, Sendable {
        let dominant: String
        let dominantPct: Int
        let labelledCount: Int
        let totalCount: Int
        let pure: Bool
        let shares: [String: Double]

        var hasProfile: Bool { dominant != MusicRegion.unknown }

        /// How well a track of [region] fits this context: 1 for dominant, `unknownFit` for unknown, ratio for secondary, 0 for off-context.
        func fit(_ region: String, unknownFit: Double = 0.5) -> Double {
            if !hasProfile { return 1.0 }
            if region == dominant { return 1.0 }
            if region == MusicRegion.unknown { return unknownFit }
            guard let domShare = shares[dominant], let share = shares[region], domShare > 0 else { return 0.0 }
            return min(max(share / domShare, 0.0), 1.0)
        }

        static let empty = ContextProfile(dominant: MusicRegion.unknown, dominantPct: 0, labelledCount: 0, totalCount: 0, pure: false, shares: [:])
    }

    private static let viUnique: Set<Unicode.Scalar> = Set(
        "đĐăĂơƠưƯảạằắẳẵặầấẩẫậẻẽẹềếểễệỉĩịỏọồốổỗộờớởỡợủũụừứửữựỳỷỹỵẢẠẰẮẲẴẶẦẤẨẪẬẺẼẸỀẾỂỄỆỈĨỊỎỌỒỐỔỖỘỜỚỞỠỢỦŨỤỪỨỬỮỰỲỶỸỴ".unicodeScalars
    )

    private static let chipRules: [(String, [String])] = [
        (zh, ["mandopop", "cantopop", "c-pop", "cpop", "chinese", "taiwanese", "hokkien", "hong kong"]),
        (ja, ["j-pop", "jpop", "j-rock", "jrock", "japanese", "anison", "anime", "city pop", "vocaloid", "enka"]),
        (ko, ["k-pop", "kpop", "korean", "k-indie", "k-r&b", "k-hip", "trot"]),
        (vi, ["v-pop", "vpop", "vietnamese", "bolero"]),
        (th, ["thai", "t-pop", "tpop", "luk thung"]),
        (`in`, ["bollywood", "punjabi", "hindi", "indian", "tamil", "telugu", "desi"]),
        (es, ["latin", "reggaeton", "hispanic", "spanish", "salsa", "bachata", "corridos", "mexican", "cumbia"]),
    ]

    /// Maps a YouTube Music radio chip label (in English, `hl=en`) to a region code, or nil for non-region chips.
    static func fromChip(_ label: String) -> String? {
        let low = label.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if low.isEmpty { return nil }
        for (region, keywords) in chipRules {
            if keywords.contains(where: { low.contains($0) }) { return region }
        }
        return nil
    }

    /// Classifies a track purely from the Unicode scripts of its [title], [artist] and optional [album].
    static func fromScript(title: String, artist: String, album: String? = nil) -> ScriptResult {
        var hasHan = false
        var hasEs = false
        func scan(_ text: String?) -> ScriptResult? {
            guard let text, !text.isEmpty else { return nil }
            for scalar in text.unicodeScalars {
                let code = scalar.value
                if (0x3040...0x30FF).contains(code) || (0x31F0...0x31FF).contains(code) { return ScriptResult(region: ja, sure: true) }
                if (0xAC00...0xD7AF).contains(code) || (0x1100...0x11FF).contains(code) || (0x3130...0x318F).contains(code) { return ScriptResult(region: ko, sure: true) }
                if (0x0E00...0x0E7F).contains(code) { return ScriptResult(region: th, sure: true) }
                if (0x0900...0x0CFF).contains(code) { return ScriptResult(region: `in`, sure: true) }
                if viUnique.contains(scalar) { return ScriptResult(region: vi, sure: true) }
                if (0x4E00...0x9FFF).contains(code) || (0x3400...0x4DBF).contains(code) { hasHan = true }
                if scalar == "ñ" || scalar == "Ñ" || scalar == "¿" || scalar == "¡" { hasEs = true }
            }
            return nil
        }
        if let r = scan(title) { return r }
        if let r = scan(artist) { return r }
        if let r = scan(album) { return r }
        if hasHan { return ScriptResult(region: zh, sure: false) }
        if hasEs { return ScriptResult(region: es, sure: true) }
        return ScriptResult(region: unknown, sure: false)
    }

    /// Builds an in-memory `artistKey -> region` table from [tracks] using certain script votes (>= `artistMinVotes`).
    static func buildArtistRegions(_ tracks: [TrackRef]) -> [String: String] {
        var votes: [String: [String: Int]] = [:]
        for track in tracks {
            let res = fromScript(title: track.title, artist: track.artist)
            if !res.sure || res.region == unknown { continue }
            let key = Taste.artistKey(track.artist)
            if key.isEmpty { continue }
            votes[key, default: [:]][res.region, default: 0] += 1
        }
        var out: [String: String] = [:]
        for (artist, counts) in votes {
            if let best = counts.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key < $1.key }),
               best.value >= artistMinVotes {
                out[artist] = best.key
            }
        }
        return out
    }

    /// Classifies [track] using explicit [trackRegions] (e.g. from chip radios), script, then [artistRegions].
    static func classify(
        _ track: TrackRef,
        artistRegions: [String: String] = [:],
        trackRegions: [String: String] = [:],
        album: String? = nil
    ) -> String {
        if let explicit = trackRegions[track.videoId], explicit != unknown { return explicit }
        let script = fromScript(title: track.title, artist: track.artist, album: album)
        if script.sure { return script.region }
        if let artistReg = artistRegions[Taste.artistKey(track.artist)], artistReg != unknown { return artistReg }
        if script.region == zh { return zh }
        return unknown
    }

    /// Computes the `ContextProfile` of [contextTracks].
    static func profile(
        _ contextTracks: [TrackRef],
        artistRegions: [String: String] = [:],
        trackRegions: [String: String] = [:],
        singleSeedRegion: String? = nil
    ) -> ContextProfile {
        if contextTracks.isEmpty {
            if let singleSeedRegion, singleSeedRegion != unknown {
                return ContextProfile(dominant: singleSeedRegion, dominantPct: 100, labelledCount: 1, totalCount: 1, pure: true, shares: [singleSeedRegion: 1.0])
            }
            return .empty
        }
        var counts: [String: Int] = [:]
        var labelled = 0
        for track in contextTracks {
            let reg = classify(track, artistRegions: artistRegions, trackRegions: trackRegions)
            if reg != unknown {
                counts[reg, default: 0] += 1
                labelled += 1
            }
        }
        if labelled == 0 {
            if contextTracks.count == 1, let singleSeedRegion, singleSeedRegion != unknown {
                return ContextProfile(dominant: singleSeedRegion, dominantPct: 100, labelledCount: 1, totalCount: 1, pure: true, shares: [singleSeedRegion: 1.0])
            }
            return ContextProfile(dominant: unknown, dominantPct: 0, labelledCount: 0, totalCount: contextTracks.count, pure: false, shares: [:])
        }
        let top = counts.max { $0.value != $1.value ? $0.value < $1.value : $0.key < $1.key }!
        let dominant = top.key
        let pct = (top.value * 100) / labelled
        let shares = counts.mapValues { Double($0) / Double(labelled) }
        let pure = (labelled >= pureMinLabelled && pct >= pureMinPct) ||
            (contextTracks.count == 1 && singleSeedRegion != nil && singleSeedRegion == dominant)
        return ContextProfile(dominant: dominant, dominantPct: pct, labelledCount: labelled, totalCount: contextTracks.count, pure: pure, shares: shares)
    }

    /// Picks up to [maxExtra] representative seed videoIds from [contextTracks] (excluding [anchor]).
    static func representativeSeeds(
        _ contextTracks: [TrackRef],
        anchor: String,
        profile: ContextProfile,
        artistRegions: [String: String] = [:],
        trackRegions: [String: String] = [:],
        round: Int = 0,
        maxExtra: Int = 2
    ) -> [String] {
        if contextTracks.count <= 1 || maxExtra <= 0 { return [] }
        var artistFreq: [String: Int] = [:]
        for track in contextTracks {
            let key = Taste.artistKey(track.artist)
            if !key.isEmpty { artistFreq[key, default: 0] += 1 }
        }
        var candidates = contextTracks.filter {
            $0.videoId != anchor && (!profile.hasProfile || classify($0, artistRegions: artistRegions, trackRegions: trackRegions) == profile.dominant)
        }
        if candidates.isEmpty {
            candidates = contextTracks.filter { $0.videoId != anchor }
        }
        if candidates.isEmpty { return [] }

        var byArtist: [String: [TrackRef]] = [:]
        for track in candidates {
            byArtist[Taste.artistKey(track.artist), default: []].append(track)
        }
        let artists = byArtist.keys.sorted {
            let f0 = artistFreq[$0] ?? 0
            let f1 = artistFreq[$1] ?? 0
            return f0 != f1 ? f0 > f1 : $0 < $1
        }
        var picked: [String] = []
        let count = artists.count
        let start = ((round % count) + count) % count
        for i in 0..<count {
            if picked.count >= maxExtra { break }
            guard let list = byArtist[artists[(start + i) % count]], !list.isEmpty else { continue }
            let idx = ((round % list.count) + list.count) % list.count
            let vid = list[idx].videoId
            if !picked.contains(vid) { picked.append(vid) }
        }
        return picked
    }
}
