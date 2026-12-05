import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/log_line.dart' show LogLevel;
import 'package:sapoche/data/recap/musicbrainz.dart';

Map<String, Object?> _artist(String name, {int score = 100, String? country, List<(String, int)> tags = const [], List<(String, String)> aliases = const [], String id = 'id-1'}) => {
  'id': id,
  'score': score,
  'name': name,
  'country': ?country,
  'tags': [for (final (n, c) in tags) {'name': n, 'count': c}],
  'aliases': [for (final (n, t) in aliases) {'name': n, 'type': t}],
};

Map<String, Object?> _search(List<Map<String, Object?>> artists) => {'count': artists.length, 'artists': artists};

http.Response _json(Object body, [int status = 200, Map<String, String> headers = const {}]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json; charset=utf-8', ...headers});

void main() {
  group('who is meant', () {
    test('one artist of that name, sure enough, is the one', () {
      expect(MusicBrainz.choose(_search([_artist('Radiohead', country: 'GB')]), 'Radiohead')!['id'], 'id-1');
      expect(MusicBrainz.choose(_search([_artist('Sơn Tùng M-TP')]), 'son tung m tp'), isNull, reason: 'accents are letters: a name without them is another name');
      expect(MusicBrainz.choose(_search([_artist('Sơn Tùng M-TP')]), 'Sơn Tùng M-TP'), isNotNull);
    });

    test('a name that only looks like it, or a score that is low, is nobody', () {
      expect(MusicBrainz.choose(_search([_artist('Radiohead Tribute')]), 'Radiohead'), isNull);
      expect(MusicBrainz.choose(_search([_artist('Radiohead', score: 57)]), 'Radiohead'), isNull);
      expect(MusicBrainz.choose(_search([]), 'Radiohead'), isNull);
      expect(MusicBrainz.choose(const {}, 'Radiohead'), isNull);
      expect(MusicBrainz.choose(_search([_artist('X')]), '   '), isNull);
    });

    test('an alias is another name of the artist, a search hint is not', () {
      expect(MusicBrainz.choose(_search([_artist('Hiếu Thứ Hai', aliases: [('HIEUTHUHAI', 'Artist name')])]), 'HIEUTHUHAI'), isNotNull);
      expect(MusicBrainz.choose(_search([_artist('Hiếu Thứ Hai', aliases: [('HIEUTHUHAI', 'Search hint')])]), 'HIEUTHUHAI'), isNull);
    });

    test('two of the same name: the one with far more votes, or nobody', () {
      final famous = _artist('Adele', id: 'famous', tags: [('pop', 40), ('soul', 20)]);
      final other = _artist('Adele', id: 'other', tags: [('folk', 2)]);
      expect(MusicBrainz.choose(_search([other, famous]), 'Adele')!['id'], 'famous');
      // 40 and 20 are not three times apart; and no votes at all say nothing
      expect(MusicBrainz.choose(_search([famous, _artist('Adele', id: 'half', tags: [('pop', 25)])]), 'Adele'), isNull);
      expect(MusicBrainz.choose(_search([_artist('Adele', id: 'a'), _artist('Adele', id: 'b')]), 'Adele'), isNull);
    });
  });

  group('the genres', () {
    test('are the three with most votes, lower case, none that nobody voted for or that are twice', () {
      final genres = MusicBrainz.genresOf({
        'genres': [
          {'name': 'Art Rock', 'count': 30},
          {'name': 'alternative rock', 'count': 43},
          {'name': 'britpop', 'count': 2},
          {'name': 'ambient pop', 'count': 1},
          {'name': 'no votes', 'count': 0},
          {'name': 'art rock', 'count': 1},
        ],
      });
      expect(genres, ['alternative rock', 'art rock', 'britpop']);
    });

    test('an answer with no genres, or a strange one, is no genres', () {
      expect(MusicBrainz.genresOf(const {}), isEmpty);
      expect(MusicBrainz.genresOf({'genres': 'none'}), isEmpty);
      expect(MusicBrainz.genresOf({'genres': [5, {'name': 7, 'count': 3}, {'name': '', 'count': 3}, {'name': 'x' * 41, 'count': 3}]}), isEmpty);
    });
  });

  group('asking', () {
    late List<http.Request> sent;
    late DateTime clock;
    late List<Duration> waits;

    MusicBrainz make(http.Response Function(http.Request) answer, {Duration gap = const Duration(milliseconds: 1100)}) {
      sent = [];
      waits = [];
      clock = DateTime.utc(2026, 12, 4, 12);
      return MusicBrainz(
        userAgent: 'Sapoche/1.67.0 (https://example.test/sapoche)',
        client: MockClient((r) async {
          sent.add(r);
          return answer(r);
        }),
        gap: gap,
        now: () => clock,
        wait: (d) async {
          waits.add(d);
          clock = clock.add(d);
        },
      );
    }

    http.Response radiohead(http.Request r) => r.url.path == '/ws/2/artist/'
        ? _json(_search([_artist('Radiohead', country: 'GB', tags: [('rock', 19)])]))
        : _json({'genres': [{'name': 'alternative rock', 'count': 43}, {'name': 'art rock', 'count': 30}]});

    test('searches by the name, then looks the artist up for the genres, and says who it is for', () async {
      final mb = make(radiohead);
      final info = await mb.artist('Radiohead');
      expect(info.matched, isTrue);
      expect(info.country, 'GB');
      expect(info.genres, ['alternative rock', 'art rock']);
      expect(sent, hasLength(2));
      expect(sent[0].url.host, 'musicbrainz.org');
      expect(sent[0].url.queryParameters['query'], 'artist:"Radiohead"');
      expect(sent[0].url.queryParameters['fmt'], 'json');
      expect(sent[1].url.path, '/ws/2/artist/id-1');
      expect(sent[1].url.queryParameters['inc'], 'genres');
      expect(sent.map((r) => r.headers['User-Agent']).toSet(), {'Sapoche/1.67.0 (https://example.test/sapoche)'});
      // Nothing of the person goes: only the name in the search, never in the lookup
      expect(sent.map((r) => r.headers.keys.map((k) => k.toLowerCase()).toSet()), everyElement(isNot(contains('cookie'))));
    });

    test('a quote or a backslash in a name does not break the search', () async {
      final mb = make((r) => _json(_search(const [])));
      await mb.artist('He said "hi" \\ there');
      expect(sent.single.url.queryParameters['query'], 'artist:"He said  hi    there"');
    });

    test('nobody sure of is an answer that asks for no genres', () async {
      final mb = make((r) => _json(_search([_artist('Someone Else')])));
      final info = await mb.artist('Radiohead');
      expect(info.matched, isFalse);
      expect(info.genres, isEmpty);
      expect(info.country, isNull);
      expect(sent, hasLength(1));
    });

    test('a place that is not a country is not a country', () async {
      for (final code in ['XW', 'XE', 'XU', 'v', 'VNM', '']) {
        final mb = make((r) => r.url.path == '/ws/2/artist/' ? _json(_search([_artist('A', country: code)])) : _json({'genres': []}));
        expect((await mb.artist('A')).country, isNull, reason: code);
      }
    });

    test('keeps one second and a little over between asks, even when several are made at once', () async {
      final mb = make(radiohead);
      await Future.wait([mb.artist('Radiohead'), mb.artist('Radiohead'), mb.artist('Radiohead')]);
      expect(sent, hasLength(6));
      // The first waits for nothing; every other waits the gap out (the clock only moves when it waits)
      expect(waits, hasLength(5));
      expect(waits, everyElement(const Duration(milliseconds: 1100)));
    });

    test('a busy service is waited for as long as it says, and then asked again', () async {
      var busy = 2;
      final lines = <String>[];
      AppLog.attach((line, {String tag = '', LogLevel? level}) async => lines.add('$tag $line'));
      final mb = make((r) {
        if (busy-- > 0) return _json({'error': 'busy'}, 503, {'retry-after': '3'});
        return radiohead(r);
      });
      final info = await mb.artist('Radiohead');
      expect(info.matched, isTrue);
      expect(waits.where((d) => d == const Duration(seconds: 3)), hasLength(2));
      expect(lines.where((l) => l.contains('artist info rate limited, waiting 3000ms')), hasLength(1), reason: 'told once in half a minute, not at every wait');
      expect(lines.join('\n'), isNot(contains('Radiohead')));
    });

    test('a wait the service asks for is never longer than ten seconds nor shorter than one', () async {
      var busy = 2;
      final mb = make((r) {
        if (busy-- > 0) return _json({}, 503, {'retry-after': busy == 1 ? '600' : '0'});
        return radiohead(r);
      });
      await mb.artist('Radiohead');
      expect(waits.where((d) => d >= const Duration(seconds: 1)).toSet(), containsAll([const Duration(seconds: 10), const Duration(seconds: 1)]));
    });

    test('a service that stays busy, an error, or an answer that is not JSON, is an exception and nothing is made up', () async {
      await expectLater(make((r) => _json({}, 503)).artist('A'), throwsA(isA<MusicBrainzException>()));
      expect(sent, hasLength(MusicBrainz.retries + 1));
      await expectLater(make((r) => _json({}, 500)).artist('A'), throwsA(isA<MusicBrainzException>().having((e) => e.reason, 'reason', 'status 500')));
      expect(sent, hasLength(1), reason: 'an error is not asked again');
      await expectLater(make((r) => http.Response('<html>', 200)).artist('A'), throwsA(isA<MusicBrainzException>()));
      await expectLater(make((r) => http.Response('[1,2]', 200)).artist('A'), throwsA(isA<MusicBrainzException>()));
    });

    test('no network and a network that does not answer are exceptions too', () async {
      final down = MusicBrainz(userAgent: 'x', client: MockClient((r) async => throw http.ClientException('offline')), wait: (_) async {});
      await expectLater(down.artist('A'), throwsA(isA<MusicBrainzException>()));
      final never = MusicBrainz(userAgent: 'x', client: MockClient((r) => Completer<http.Response>().future), wait: (_) async {});
      await expectLater(
        () => Future.any([never.artist('A'), Future<void>.delayed(const Duration(milliseconds: 50)).then((_) => throw TimeoutException('test'))]),
        throwsA(isA<TimeoutException>()),
        reason: 'the ask itself is bounded by 20 seconds; the test does not wait that long',
      );
    });
  });
}
