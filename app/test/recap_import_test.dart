import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/log_line.dart' show LogLevel;
import 'package:sapoche/data/recap/recap_import.dart';
import 'package:shared_preferences/shared_preferences.dart';

int _s(int year, int month, int day, [int second = 0]) => DateTime(year, month, day, 12, 0, second).millisecondsSinceEpoch ~/ 1000;

Map<String, Object?> _listen(int at, String artist, String title) => {
  'listened_at': at,
  'track_metadata': {'artist_name': artist, 'track_name': title},
};

http.Response _page(List<Map<String, Object?>> listens, {int status = 200, Map<String, String> headers = const {}}) =>
    http.Response(jsonEncode({'payload': {'count': listens.length, 'listens': listens}}), status, headers: {'content-type': 'application/json', ...headers});

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// A service that holds [all] (newest first) and gives them [size] at a time, as `max_ts` asks.
  MockClient service(List<Map<String, Object?>> all, {int size = 1000, List<Uri>? seen, List<Map<String, String>>? sentHeaders}) => MockClient((r) async {
    seen?.add(r.url);
    sentHeaders?.add(r.headers);
    final maxTs = int.tryParse(r.url.queryParameters['max_ts'] ?? '');
    final left = [for (final l in all) if (maxTs == null || (l['listened_at']! as int) < maxTs) l];
    return _page(left.take(size).toList());
  });

  RecapImporter make(http.Client client, {Future<void> Function(Duration)? wait}) =>
      RecapImporter(reader: ListenBrainzReader(userAgent: 'Sapoche/1.67.0 (https://example.test)', client: client, wait: wait ?? (_) async {}), now: () => DateTime.utc(2026, 12, 5));

  group('what a page says', () {
    test('has the plays, and leaves out what is not one', () {
      final rows = ListenBrainzReader.parse(
        utf8.encode(
          jsonEncode({
            'payload': {
              'listens': [
                _listen(100, ' Adele ', 'Hello'),
                _listen(90, '', 'No artist'),
                _listen(80, 'No title', '  '),
                {'listened_at': 'x', 'track_metadata': {}},
                {'listened_at': 70},
                'junk',
                _listen(60, 'Queen', 'Bohemian Rhapsody'),
              ],
            },
          }),
        ),
      );
      expect([for (final r in rows) (r.at, r.artist, r.title)], [(100000, 'Adele', 'Hello'), (60000, 'Queen', 'Bohemian Rhapsody')]);
    });

    test('an answer that is not one is a failure of the server', () {
      expect(() => ListenBrainzReader.parse(utf8.encode('<html>')), throwsA(isA<ImportException>()));
      expect(() => ListenBrainzReader.parse(utf8.encode('{"payload":{}}')), throwsA(isA<ImportException>()));
      expect(() => ListenBrainzReader.parse(utf8.encode('[]')), throwsA(isA<ImportException>()));
    });
  });

  group('bringing it in', () {
    final all = [
      _listen(_s(2026, 3, 2), 'Adele', 'Hello'),
      _listen(_s(2025, 12, 31), 'Adele, Mark Ronson', 'Hello'),
      _listen(_s(2025, 12, 30), 'Queen', 'Bohemian Rhapsody'),
      _listen(_s(2025, 1, 5), 'Queen', 'Bohemian Rhapsody'),
      _listen(_s(2025, 1, 4), 'Queen', "Don't Stop Me Now"),
      _listen(_s(2019, 7, 1), 'Radiohead', 'Creep'),
    ];

    test('adds the plays up by year and month, the songs and artists heard most first, the latest year first', () async {
      final seen = <Uri>[];
      final headers = <Map<String, String>>[];
      final importer = make(service(all, seen: seen, sentHeaders: headers));
      await importer.start('someone');
      expect(importer.phase, ImportPhase.done);
      expect(importer.fetched, 6);
      final years = importer.history.years;
      expect(years.map((y) => (y.year, y.plays)), [(2026, 1), (2025, 4), (2019, 1)]);
      final y25 = importer.history.of(2025)!;
      expect(y25.byMonth, [2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2]);
      expect([for (final s in y25.songs) (s.artist, s.title, s.plays)], [('Queen', 'Bohemian Rhapsody', 2), ('Adele, Mark Ronson', 'Hello', 1), ('Queen', "Don't Stop Me Now", 1)]);
      // (ties go to the name that comes first)
      // "Adele, Mark Ronson" is Adele's for the artists
      expect([for (final a in y25.artists) (a.name, a.plays)], [('Queen', 3), ('Adele', 1)]);
      expect(y25.estimatedMs, 4 * RecapImporter.playMs);
      expect(importer.history.plays, 6);
      expect(importer.history.day, DateTime.utc(2026, 12, 5).millisecondsSinceEpoch ~/ 86400000);
      expect(seen.first.host, 'api.listenbrainz.org');
      expect(seen.first.path, '/1/user/someone/listens');
      expect(seen.first.queryParameters['count'], '1000');
      expect(seen.first.queryParameters.containsKey('max_ts'), isFalse);
      expect(headers.first['User-Agent'], 'Sapoche/1.67.0 (https://example.test)');
    });

    test('keeps it for the next time the app opens, and says when it was brought in', () async {
      await make(service(all)).start('someone');
      final later = make(service(const []));
      await later.load();
      expect(later.history.plays, 6);
      expect(later.history.years.first.year, 2026);
      expect(later.history.of(2019)!.songs.single.title, 'Creep');
    });

    test('a name that has a space or a slash in it is one name', () async {
      final seen = <Uri>[];
      await make(service(all, seen: seen)).start('a b/c');
      expect(seen.first.path, '/1/user/a%20b%2Fc/listens');
    });

    test('reads page after page back from the oldest of the last, and neither loses nor doubles a play at the edge of a page', () async {
      // Three plays in the same second (the 12:00:07 of a day), the page edge falling among them
      final t = _s(2024, 5, 1, 7);
      final many = [
        _listen(t + 100, 'A', 'one'),
        _listen(t, 'A', 'two'),
        _listen(t, 'B', 'three'),
        _listen(t, 'C', 'four'),
        _listen(t - 50, 'A', 'five'),
      ];
      final seen = <Uri>[];
      final importer = make(service(many, size: 4, seen: seen));
      await importer.start('someone');
      expect(importer.fetched, 5, reason: 'each of the five once');
      expect(importer.history.of(2024)!.plays, 5);
      expect(seen.length, greaterThan(1));
      expect(importer.history.of(2024)!.songs.map((s) => s.title).toSet(), {'one', 'two', 'three', 'four', 'five'});
    });

    test('a service that goes no further back does not keep it reading for ever', () async {
      var asked = 0;
      final importer = make(MockClient((r) async {
        asked++;
        return _page([_listen(_s(2024, 1, 1), 'A', 'same')]);
      }));
      await importer.start('someone');
      expect(importer.phase, ImportPhase.done);
      expect(importer.fetched, 1);
      expect(asked, lessThan(5));
    });

    test('stopping keeps what was brought in before, and nothing of the run that was stopped', () async {
      await make(service(all)).start('someone');
      final gate = Completer<void>();
      var calls = 0;
      final importer = make(MockClient((r) async {
        calls++;
        if (calls > 1) await gate.future;
        return _page([_listen(_s(2023, 1, 1) - calls, 'New', 'Song $calls')]);
      }));
      await importer.load();
      final run = importer.start('someone');
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(importer.phase, ImportPhase.running);
      importer.stop();
      expect(importer.phase, ImportPhase.stopped);
      gate.complete();
      await run;
      expect(importer.phase, ImportPhase.stopped);
      expect(importer.history.plays, 6, reason: 'the first import is still there');
      final again = make(service(const []));
      await again.load();
      expect(again.history.plays, 6);
    });

    test('a run that is started while one goes on is ignored, and an empty name is not a name', () async {
      var calls = 0;
      final gate = Completer<void>();
      final importer = make(MockClient((r) async {
        calls++;
        await gate.future;
        return _page(const []);
      }));
      final first = importer.start('someone');
      await Future<void>.delayed(Duration.zero);
      await importer.start('someone');
      await importer.start('   ');
      gate.complete();
      await first;
      expect(calls, 1);
    });

    test('a user with nothing to bring in is not an import, and what was brought in before stays', () async {
      await make(service(all)).start('someone');
      final importer = make(service(const []));
      await importer.load();
      await importer.start('nobody');
      expect(importer.phase, ImportPhase.failed);
      expect(importer.failure, ImportFailure.notFound);
      expect(importer.history.plays, 6);
    });

    test('forgetting it forgets it everywhere', () async {
      final importer = make(service(all));
      await importer.start('someone');
      await importer.clear();
      expect(importer.history.isEmpty, isTrue);
      expect(importer.phase, ImportPhase.idle);
      final later = make(service(all));
      await later.load();
      expect(later.history.isEmpty, isTrue);
    });
  });

  group('when it goes wrong', () {
    Future<RecapImporter> run(http.Response Function(int call) answer, {List<Duration>? waits}) async {
      var call = 0;
      final importer = make(MockClient((r) async => answer(call++)), wait: (d) async => waits?.add(d));
      await importer.start('someone');
      return importer;
    }

    test('a user that is not there', () async {
      final importer = await run((_) => http.Response('{}', 404));
      expect((importer.phase, importer.failure), (ImportPhase.failed, ImportFailure.notFound));
    });

    test('too many asks are waited out as long as the service says, up to half a minute, and then it goes on', () async {
      final waits = <Duration>[];
      final importer = await run(
        (call) => switch (call) {
          0 => _page(const [], status: 429, headers: {'retry-after': '3'}),
          1 => _page(const [], status: 429, headers: {'x-ratelimit-reset-in': '600'}),
          2 => _page([_listen(_s(2024, 1, 1), 'A', 'x')]),
          _ => _page(const []),
        },
        waits: waits,
      );
      expect(waits, [const Duration(seconds: 3), const Duration(seconds: 30)]);
      expect(importer.phase, ImportPhase.done);
      expect(importer.fetched, 1);
    });

    test('too many asks that go on are a failure to say so', () async {
      final importer = await run((_) => _page(const [], status: 429));
      expect(importer.failure, ImportFailure.tooOften);
    });

    test('a server error, a page that is not JSON and a network that is not there', () async {
      expect((await run((_) => http.Response('', 500))).failure, ImportFailure.server);
      expect((await run((_) => http.Response('<html>', 200))).failure, ImportFailure.server);
      final down = make(MockClient((r) async => throw http.ClientException('offline')));
      await down.start('someone');
      expect(down.failure, ImportFailure.offline);
    });

    test('a failure in the middle keeps what was brought in before, not half of the new', () async {
      await make(service([_listen(_s(2020, 1, 1), 'Old', 'Old song')])).start('someone');
      var calls = 0;
      final importer = make(MockClient((r) async {
        if (calls++ == 0) return _page([_listen(_s(2024, 1, 1), 'New', 'New song')]);
        return http.Response('', 500);
      }));
      await importer.load();
      await importer.start('someone');
      expect(importer.phase, ImportPhase.failed);
      expect(importer.history.years.map((y) => y.year), [2020]);
    });
  });

  group('the diary', () {
    test('says that it began, how far it went and how it ended, and names nobody and no song', () async {
      final lines = <String>[];
      AppLog.attach((line, {String tag = '', LogLevel? level}) async => lines.add('$tag $line'));
      await make(service([_listen(_s(2024, 1, 1), 'Secret Artist', 'Secret Song')])).start('secretuser');
      final text = lines.join('\n');
      expect(text, contains('import started from listenbrainz'));
      expect(text, contains('import page 1 got 1'));
      expect(text, contains('import done 1 listens'));
      expect(text, isNot(contains('secret')));
      expect(text, isNot(contains('Secret')));
      lines.clear();
      final bad = make(MockClient((r) async => http.Response('', 404)));
      await bad.start('secretuser');
      expect(lines.join('\n'), contains('import stopped: notFound'));
      expect(lines.join('\n'), isNot(contains('secret')));
    });
  });
}
