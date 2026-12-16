import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/import/file_import_parser.dart';
import 'package:sapoche/data/import/playlist_import.dart';
import 'package:sapoche/data/import/spotify_client.dart';
import 'package:sapoche/data/import/track_matcher.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('B1: SpotifyLink and SpotifyClient', () {
    test('parses web URLs, intl URLs, URIs, and short links while ignoring YouTube', () {
      final pl = SpotifyLink.parse('https://open.spotify.com/playlist/37i9dQZF1DX3rxVfibe1L0?si=abc');
      expect(pl?.type, 'playlist');
      expect(pl?.id, '37i9dQZF1DX3rxVfibe1L0');

      final intl = SpotifyLink.parse('https://open.spotify.com/intl-vi/album/4aawyAB9vmqN3uQ7FjRGTy');
      expect(intl?.type, 'album');
      expect(intl?.id, '4aawyAB9vmqN3uQ7FjRGTy');

      final uri = SpotifyLink.parse('spotify:track:0VjIjW4GlUZAMYd2vXMi3b');
      expect(uri?.type, 'track');
      expect(uri?.id, '0VjIjW4GlUZAMYd2vXMi3b');

      final short = SpotifyLink.parse('https://spotify.link/abc123XYZ');
      expect(short?.needsResolve, isTrue);

      expect(SpotifyLink.parse('https://music.youtube.com/playlist?list=PL12345'), isNull);
    });

    test('reads embed __NEXT_DATA__, merges localized CJK artist names, and logs', () async {
      final logs = <String>[];
      AppLog.attach((line, {tag = '', level}) async => logs.add('$tag: $line'));

      String embedHtml(String artistName) {
        final next = {
          'props': {
            'pageProps': {
              'state': {
                'data': {
                  'entity': {
                    'type': 'playlist',
                    'name': 'Mandopop Classics',
                    'trackList': [
                      {
                        'title': '晴天',
                        'subtitle': artistName,
                        'duration': 269000,
                        'isExplicit': false,
                        'uri': 'spotify:track:1111111111111111111111',
                      },
                    ],
                  },
                },
              },
            },
          },
        };
        return '<html><script id="__NEXT_DATA__" type="application/json">${jsonEncode(next)}</script></html>';
      }

      final client = SpotifyClient(
        useProxy: false,
        client: MockClient((req) async {
          final lang = req.headers['Accept-Language'] ?? 'en';
          return http.Response.bytes(utf8.encode(embedHtml(lang == 'zh-TW' ? '周杰倫' : 'Jay Chou')), 200);
        }),
      );

      final col = await client.read(const SpotifyLink(type: 'playlist', id: '37i9dQZF1DX3rxVfibe1L0'));
      expect(col.title, 'Mandopop Classics');
      expect(col.tracks, hasLength(1));
      expect(col.tracks.first.artists, ['Jay Chou']);
      expect(col.tracks.first.altArtists, ['周杰倫']);
      expect(logs.any((l) => l.contains('import: spotify playlist read: 1 songs (0 more not readable)')), isTrue);
    });

    test('logs warning on HTTP failure', () async {
      final logs = <String>[];
      AppLog.attach((line, {tag = '', level}) async => logs.add('$tag: $line'));

      final client = SpotifyClient(
        useProxy: false,
        client: MockClient((_) async => http.Response('nope', 404)),
      );
      await expectLater(
        client.read(const SpotifyLink(type: 'playlist', id: '37i9dQZF1DX3rxVfibe1L0')),
        throwsA(isA<SpotifyReadException>()),
      );
      expect(logs.any((l) => l.contains('import: spotify page could not be read: HTTP 404')), isTrue);
    });
  });

  group('B2: TrackMatcher and PlaylistImportController', () {
    MusicTrack cand(String id, String title, String artist, {int durMs = 200000, bool explicit = false}) =>
        MusicTrack(videoId: id, title: title, artist: artist, durMs: durMs, isSong: true, explicit: explicit);

    test('penalizes live/remix/karaoke variants and matches CJK with localized altArtist', () async {
      const seed = ImportSeedTrack(
        title: '晴天',
        artists: ['Jay Chou'],
        altArtists: ['周杰倫'],
        durMs: 269000,
      );
      final live = cand('vLive', '晴天 (Live)', '周杰倫', durMs: 270000);
      final studio = cand('vStudio', '晴天', '周杰倫', durMs: 269000);
      expect(TrackMatcher.score(seed, studio), greaterThanOrEqualTo(TrackMatcher.sureThreshold));
      expect(TrackMatcher.score(seed, live), lessThan(TrackMatcher.score(seed, studio)));

      final res = await TrackMatcher.matchOne(seed, (q, {required songs}) async => [live, studio]);
      expect(res.status, MatchStatus.sure);
      expect(res.chosen?.videoId, 'vStudio');
    });

    test('matches Chinese lyric video when artist is in video title and title has extra lyric quotes', () async {
      const seed = ImportSeedTrack(
        title: '不问ciaga - 不问别离版',
        artists: ['指尖笑'],
        durMs: 163200,
      );
      final lyricVideo = cand(
        'vCiaga',
        '[Vietsub] Chớ hỏi biệt ly • Chỉ Tiêm Tiếu ♪ 不问ciaga (不问别离) • 指尖笑',
        'Huli Linh',
        durMs: 160000,
      );
      final res = await TrackMatcher.matchOne(
        seed,
        (q, {required songs}) async => songs ? const [] : [lyricVideo],
      );
      expect(res.status, isNot(MatchStatus.missing));
      expect(res.chosen?.videoId, 'vCiaga');
    });

    test('runs end-to-end import, caches matched URI, saves playlist, and logs milestones', () async {
      final logs = <String>[];
      AppLog.attach((line, {tag = '', level}) async => logs.add('$tag: $line'));

      final next = {
        'props': {
          'pageProps': {
            'state': {
              'data': {
                'entity': {
                  'type': 'playlist',
                  'name': 'Test Import',
                  'trackList': [
                    {
                      'title': 'Blinding Lights',
                      'subtitle': 'The Weeknd',
                      'duration': 200000,
                      'isExplicit': false,
                      'uri': 'spotify:track:0VjIjW4GlUZAMYd2vXMi3b',
                    },
                  ],
                },
              },
            },
          },
        },
      };
      final html = '<html><script id="__NEXT_DATA__">${jsonEncode(next)}</script></html>';
      var searchCalls = 0;
      List<Track>? savedTracks;
      String? savedName;

      final controller = PlaylistImportController(
        spotify: SpotifyClient(useProxy: false, client: MockClient((_) async => http.Response(html, 200))),
        search: (q, {required songs}) async {
          searchCalls++;
          return [cand('4NRXx6U8ABQ', 'Blinding Lights', 'The Weeknd', durMs: 200000)];
        },
        createPlaylist: (name, tracks) async {
          savedName = name;
          savedTracks = tracks;
          return 42;
        },
        gap: Duration.zero,
      );

      await controller.startSpotify(const SpotifyLink(type: 'playlist', id: '37i9dQZF1DX3rxVfibe1L0'));
      expect(controller.phase, ImportPhase.review);
      expect(controller.sureCount, 1);
      expect(searchCalls, 1);
      expect(logs.any((l) => l.contains('import: import matched 1 of 1: 1 sure, 0 to check, 0 not found')), isTrue);

      final id = await controller.savePlaylist();
      expect(id, 42);
      expect(savedName, 'Test Import');
      expect(savedTracks?.single.videoId, '4NRXx6U8ABQ');
      expect(logs.any((l) => l.contains('import: import saved a playlist of 1 songs')), isTrue);

      // Second run hits 30d SharedPreferences cache without calling search again
      await controller.startSpotify(const SpotifyLink(type: 'playlist', id: '37i9dQZF1DX3rxVfibe1L0'));
      expect(searchCalls, 1);
      controller.dispose();
    });
  });

  group('B4 & B5: FileImportParser and taste seeding', () {
    test('parses Exportify CSV, Spotify Playlist1.json, YourLibrary.json, and TXT', () {
      const csv = 'Track Name,Artist Name(s),Album Name,Duration (ms),ISRC\n'
          '"晴天","Jay Chou, 周杰倫","葉惠美",269000,TW001\n'
          'Blinding Lights,The Weeknd,After Hours,200000,US001\n';
      final csvRes = FileImportParser.parse(csv, fileName: 'my_favs.csv');
      expect(csvRes, hasLength(1));
      expect(csvRes.first.name, 'my_favs');
      expect(csvRes.first.tracks, hasLength(2));
      expect(csvRes.first.tracks.first.artists, ['Jay Chou', '周杰倫']);
      expect(csvRes.first.tracks.first.durMs, 269000);

      const playlistJson = '''
      {
        "playlists": [
          {
            "name": "Nhạc Hoa",
            "items": [
              {"track": {"trackName": "Mojito", "artistName": "Jay Chou", "albumName": "Mojito", "trackUri": "spotify:track:1"}}
            ]
          }
        ]
      }
      ''';
      final plRes = FileImportParser.parse(playlistJson, fileName: 'Playlist1.json');
      expect(plRes, hasLength(1));
      expect(plRes.first.name, 'Nhạc Hoa');
      expect(plRes.first.tracks.single.title, 'Mojito');

      const libJson = '{"tracks": [{"artist": "Đen", "album": "Single", "track": "Lối Nhỏ", "uri": "spotify:track:2"}]}';
      final libRes = FileImportParser.parse(libJson, fileName: 'YourLibrary.json');
      expect(libRes.single.tracks.single.title, 'Lối Nhỏ');

      const txt = '# comment\nSơn Tùng M-TP - Lạc Trôi\nYOASOBI – 夜に駆ける\n';
      final txtRes = FileImportParser.parse(txt, fileName: 'songs.txt');
      expect(txtRes.single.tracks, hasLength(2));
      expect(txtRes.single.tracks.first.artists, ['Sơn Tùng M-TP']);
      expect(txtRes.single.tracks.first.title, 'Lạc Trôi');
    });

    test('B5: seeds up to 30 imported tracks into taste on savePlaylist', () async {
      final logs = <String>[];
      AppLog.attach((line, {tag = '', level}) async => logs.add('$tag: $line'));
      List<Track>? seeded;
      final controller = PlaylistImportController(
        spotify: SpotifyClient(useProxy: false, client: MockClient((_) async => http.Response('', 200))),
        search: (q, {required songs}) async => [
          MusicTrack(videoId: 'id_${q.hashCode}', title: q, artist: 'Artist', durMs: 200000, isSong: true),
        ],
        createPlaylist: (name, tracks) async => 99,
        seedTaste: (tracks) async => seeded = tracks,
        gap: Duration.zero,
      );
      final seeds = [
        for (var i = 0; i < 35; i++) ImportSeedTrack(title: 'Song $i', artists: const ['Artist'], durMs: 200000),
      ];
      await controller.startTracks('Big List', seeds);
      final id = await controller.savePlaylist();
      expect(id, 99);
      expect(seeded, hasLength(30));
      expect(logs.any((l) => l.contains('import: import seeded taste with 30 songs')), isTrue);
      controller.dispose();
    });
  });
}
