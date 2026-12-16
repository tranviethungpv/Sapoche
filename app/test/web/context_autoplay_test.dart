import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/music_models.dart';
import 'package:sapoche/data/web/library_store.dart';
import 'package:sapoche/data/web/music_parser.dart';
import 'package:sapoche/data/web/music_region.dart';
import 'package:sapoche/data/web/suggestion_feed.dart';
import 'package:sapoche/data/web/taste.dart';
import 'package:sapoche/data/web/wire.dart';

void main() {
  TrackRef song(String id, String title, String artist, {int durMs = 200000}) =>
      TrackRef(id, title, artist, null, durMs);

  MusicTrack mtrack(String id, String title, String artist, {int durMs = 200000}) =>
      MusicTrack(videoId: id, title: title, artist: artist, durMs: durMs, isSong: true);

  test('A1: affinityReach tapers 16..32 and Mojito + VN taste drops late VN tracks', () {
    expect(Suggestions.affinityReach(0), 1.0);
    expect(Suggestions.affinityReach(16), 1.0);
    expect(Suggestions.affinityReach(22), 0.5);
    expect(Suggestions.affinityReach(28), 0.0);

    const now = 1700000000000;
    final vnTaste = Taste(
      heard: [
        for (var i = 0; i < 12; i++) Stamped(song('v$i', 'Lạc Trôi $i', 'Sơn Tùng M-TP'), now - i * 1000),
        for (var i = 0; i < 8; i++) Stamped(song('d$i', 'Bài Này Chill Phết $i', 'Đen'), now - i * 1000),
      ],
      liked: const [],
      skipped: const [],
      now: now,
    );
    final vnPos = <int, TrackRef>{
      28: song('vn1', 'Chúng Ta Của Hiện Tại', 'Sơn Tùng M-TP'),
      36: song('vn2', 'Hãy Trao Cho Anh', 'Sơn Tùng M-TP'),
      38: song('vn3', 'Lối Nhỏ', 'Đen'),
      40: song('vn4', 'Mang Tiền Về Cho Mẹ', 'Đen'),
      48: song('vn5', 'Chạy Ngay Đi', 'Sơn Tùng M-TP'),
    };
    final radio = [for (var i = 0; i < 49; i++) vnPos[i] ?? song('zh$i', '晴天 $i', '周杰倫 $i')];
    final bestPos = Suggestions.bestPositions([radio]);
    final picked = Suggestions.rank(radio, vnTaste, const {}, const {}, 5, bestPos).take(20).toList();
    expect(picked.where((t) => t.videoId.startsWith('vn')), isEmpty);
  });

  test('A2: MusicRegion classifies scripts, chips, and artist votes', () {
    expect(MusicRegion.fromScript('晴天', '周杰倫').region, MusicRegion.zh);
    expect(MusicRegion.fromScript('晴天', '周杰倫').sure, isFalse);
    expect(MusicRegion.fromScript('夜に駆ける', 'YOASOBI').region, MusicRegion.ja);
    expect(MusicRegion.fromScript('夜に駆ける', 'YOASOBI').sure, isTrue);
    expect(MusicRegion.fromScript('봄날', '방탄소년단').region, MusicRegion.ko);
    expect(MusicRegion.fromScript('Bài Này Chill Phết', 'Đen').region, MusicRegion.vi);
    expect(MusicRegion.fromChip('Mandopop'), MusicRegion.zh);
    expect(MusicRegion.fromChip('V-pop'), MusicRegion.vi);
    expect(MusicRegion.fromChip('Korean dance'), MusicRegion.ko);
    expect(MusicRegion.fromChip('Popular'), isNull);

    final artistRegions = MusicRegion.buildArtistRegions([
      song('j1', '夜に駆ける', 'YOASOBI'),
      song('j2', 'アイドル', 'YOASOBI'),
    ]);
    expect(MusicRegion.classify(song('j3', '群青', 'YOASOBI'), artistRegions: artistRegions), MusicRegion.ja);
  });

  test('A3: MusicParser.watchNext parses radio chips (skipping Save) and continuation', () {
    final json = jsonDecode('''
    {
      "contents": {
        "singleColumnMusicWatchNextResultsRenderer": {
          "tabbedRenderer": {
            "watchNextTabbedResultsRenderer": {
              "tabs": [{
                "tabRenderer": {
                  "title": "Up next",
                  "content": {
                    "musicQueueRenderer": {
                      "content": {
                        "playlistPanelRenderer": {
                          "contents": [],
                          "continuations": [{
                            "nextRadioContinuationData": { "continuation": "TOK_PAGE_2" }
                          }]
                        }
                      }
                    }
                  }
                }
              }]
            }
          }
        }
      },
      "chips": [
        {
          "chipCloudChipRenderer": {
            "text": { "runs": [{ "text": "Save" }] },
            "navigationEndpoint": { "saveQueueToPlaylistCommand": {} }
          }
        },
        {
          "chipCloudChipRenderer": {
            "text": { "runs": [{ "text": "Mandopop" }] },
            "navigationEndpoint": {
              "queueUpdateCommand": {
                "fetchContentsCommand": {
                  "watchEndpoint": { "playlistId": "RDATmando", "params": "p1" }
                }
              }
            }
          }
        }
      ]
    }
    ''');
    final parsed = MusicParser.watchNext(json);
    expect(parsed.continuation, 'TOK_PAGE_2');
    expect(parsed.chips, hasLength(1));
    expect(parsed.chips.first.label, 'Mandopop');
    expect(parsed.chips.first.playlistId, 'RDATmando');
    expect(parsed.chips.first.params, 'p1');
  });

  test('A4-A7: SuggestionFeed uses chip radio, logs context, and tightens after off-context skip', () async {
    final logs = <String>[];
    final store = LibraryStore();
    var chipCalls = 0;
    final feed = SuggestionFeed(
      store: store,
      radio: (_) async => const [],
      watchNext: (vid) async => WatchNext(
        [
          mtrack('vn1', 'Chúng Ta Của Hiện Tại', 'Sơn Tùng M-TP'),
          for (var i = 1; i <= 12; i++) mtrack('zh$i', '晴天 $i', '周杰倫 $i'),
        ],
        chips: const [RadioChip('Mandopop', 'RDATmando', 'p1')],
        continuation: 'CONT2',
      ),
      watchNextChip: (pl, params) async {
        chipCalls++;
        return WatchNext([for (var i = 1; i <= 10; i++) mtrack('mc$i', '稻香 $i', '林俊傑 $i')]);
      },
      log: logs.add,
    );

    final ctx = [for (var i = 1; i <= 6; i++) song('c$i', '花海 $i', '周杰倫')];
    final batch1 = await feed.carryOn('c6', const [], const {}, 5, contextTracks: ctx);
    expect(batch1, hasLength(5));
    expect(chipCalls, 1);
    expect(logs.any((l) => l.contains('autoplay context: 6 songs, zh 100% of 6 labelled, pure')), isTrue);
    expect(logs.any((l) => l.contains('off the context') && l.contains('from the Mandopop radio')), isTrue);

    // A7: skipping an off-context track logs and forces strict next batch
    feed.noteSkipped(song('vn1', 'Chúng Ta Của Hiện Tại', 'Sơn Tùng M-TP'));
    expect(logs.any((l) => l.contains('left a song off the context, next batch keeps to zh')), isTrue);
  });

  test('context artist bonus + strict unknownFit keeps English song by Vietnamese artist in V-pop', () {
    const now = 1700000000000;
    final usTaste = Taste(
      heard: [for (var i = 0; i < 12; i++) Stamped(song('u$i', 'Sunflower $i', 'Post Malone'), now - i * 1000)],
      liked: const [],
      skipped: const [],
      now: now,
    );
    final pool = [
      song('us1', 'Sunflower (Remix)', 'Post Malone'),
      song('us2', 'Dulce', 'Jesse McCartney'),
      song('us3', 'Waistline', 'Brush1'),
      song('vn1', 'Em Xinh', 'MONO'),
      song('vn2', 'Có Đôi Điều', 'Shiki'),
      song('vn3', 'Yêu 5', 'Rhymastic'),
      song('vn4', 'Nắng Ấm Ngang Qua', 'Sơn Tùng M-TP'),
      song('vn5', 'Lệ Lưu Ly', 'Vũ Phụng Tiên'),
      song('vn6', 'Tiến Hay Lùi', 'Bùi Công Nam'),
      song('vn7', 'Come My Way', 'Sơn Tùng M-TP'),
      song('vn8', 'Dấu Mưa', 'Trung Quân Idol'),
      song('vn9', 'Tràn Bộ Nhớ', 'Dương Domic'),
      song('vn10', 'Thấy Trung Nhân Giữa Thiên Hạ', 'Tăng Duy Tân'),
    ];
    final trackRegions = {'vn1': MusicRegion.vi, 'vn7': MusicRegion.vi};
    final profile = MusicRegion.profile([song('seed', 'SUPERCAR', 'Sơn Tùng M-TP')], singleSeedRegion: MusicRegion.vi);
    final picked = Suggestions.rank(
      pool,
      usTaste,
      const {},
      const {},
      5,
      const {},
      profile,
      (t) => MusicRegion.classify(t, trackRegions: trackRegions),
      false,
      {Taste.artistKey('Sơn Tùng M-TP')},
      0.35,
    ).take(10).toList();
    expect(picked.take(3).where((t) => t.videoId.startsWith('us')), isEmpty);
    expect(picked.take(3).any((t) => t.artist == 'Sơn Tùng M-TP'), isTrue);
    expect(picked.where((t) => t.videoId.startsWith('us')).length, lessThanOrEqualTo(1));
  });

  test('G5: what the session left or took off does not come back, its artist rests, a liked song seeds the batch', () async {
    final logs = <String>[];
    final asked = <String>[];
    final feed = SuggestionFeed(
      store: LibraryStore(),
      radio: (vid) async {
        asked.add(vid);
        return [for (var i = 1; i <= 14; i++) song('s$i', 'Song $i', 'Artist $i')];
      },
      log: logs.add,
    );
    final first = await feed.carryOn('anchor', const [], const {}, 5);
    expect(first, hasLength(5));
    final removed = first[0];
    final left = first[1];
    feed.noteRemoved(removed);
    feed.noteSkipped(left);
    feed.noteLiked(first[2]);
    final second = await feed.carryOn('anchor', const [], const {}, 5);
    expect(second.map((t) => t.videoId), isNot(contains(removed.videoId)));
    expect(second.map((t) => t.videoId), isNot(contains(left.videoId)));
    expect(asked, contains(first[2].videoId), reason: 'the liked song is a seed');
    expect(logs.any((l) => l.startsWith('autoplay session memory: 2 songs and 1 artists left out, 1 liked songs as seeds')), isTrue);
  });
}
