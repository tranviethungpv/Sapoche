import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/log_line.dart';

import 'fake_backend.dart';

void main() {
  test('a line of a controller reaches the diary with its tag and level', () async {
    final backend = FakeBackend();
    AppLog.attach(backend.note);
    AppLog.w('account', 'session not renewed: offline');
    AppLog.k('cloud', 'sync joins a library');
    await Future<void>.delayed(Duration.zero);
    expect(backend.notes, ['account: session not renewed: offline', 'cloud: sync joins a library']);
    expect(backend.noteLevels, [LogLevel.warn, LogLevel.main]);
  });

  test('the head says since when the app runs and what the controllers added, and leaves out a line that throws', () {
    AppLog.attach(FakeBackend().note);
    AppLog.head(() => 'account: signed out');
    AppLog.head(() => throw StateError('not ready'));
    AppLog.head(() => null);
    final heads = AppLog.heads();
    expect(heads.first, startsWith('running since: '));
    expect(heads.skip(1), ['account: signed out']);
  });

  test('a time in the head carries its offset from UTC, so that it can be put next to the server\'s lines', () {
    final stamp = AppLog.stamp(DateTime(2026, 12, 2, 9, 30));
    expect(stamp, matches(RegExp(r'^2026-12-02T09:30:00\.000[+-]\d\d:\d\d \(.*\)$')));
  });

  test('an error says what went wrong but not the address it went to', () {
    const host = 'sapoche-app.example.workers.dev';
    expect(
      AppLog.describe("ClientException with SocketException: Failed host lookup: '$host' (OS Error: no address, errno = 7), uri=https://$host/sync/abc123secretdoc"),
      allOf(contains('Failed host lookup'), contains('<address>'), isNot(contains(host)), isNot(contains('abc123'))),
    );
    expect(AppLog.describe(Exception('GET https://$host/account/pair/WGQR6S54 failed')), isNot(contains('WGQR')));
    expect(AppLog.describe(StateError('line one\nline two')), 'Bad state: line one');
  });

  test('the new tags fall in the groups of the viewer', () {
    for (final tag in ['account', 'cloud', 'connect']) {
      expect(LogGroup.of(tag), LogGroup.account, reason: tag);
    }
    expect(LogGroup.of('chat'), LogGroup.room);
    expect(LogGroup.of('sticker'), LogGroup.room);
    expect(LogGroup.of('music'), LogGroup.play);
    expect(LogGroup.of('comments'), LogGroup.play);
    expect(LogGroup.of('files'), LogGroup.play);
    expect(LogGroup.of('frame'), LogGroup.ui);
    expect(LogGroup.of('main'), LogGroup.system);
  });
}
