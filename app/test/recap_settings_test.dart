import 'package:sapoche/ui/widgets/liquid/glass_switch.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/recap/musicbrainz.dart';
import 'package:sapoche/data/recap/recap_info.dart';
import 'package:sapoche/data/recap/recap_rows.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pump_app.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the switch for the listening statistics tells the native side', (tester) async {
    final (backend, _) = await pumpApp(tester);
    await openTopic(tester, 'storage');
    final toggle = find.byKey(const ValueKey('recap-recording-switch'));
    await tester.scrollUntilVisible(toggle, 200);
    expect(tester.widget<GlassSwitchTile>(toggle).value, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(backend.calls, contains('recapRecording false'));
    expect(backend.recap.recording, isFalse);
    expect(tester.widget<GlassSwitchTile>(toggle).value, isFalse);
  });

  testWidgets('the switch shows what the native side says', (tester) async {
    final (_, _) = await pumpApp(tester, prepare: (b) => b.recap = const RecapRows(recording: false));
    await openTopic(tester, 'storage');
    final toggle = find.byKey(const ValueKey('recap-recording-switch'));
    await tester.scrollUntilVisible(toggle, 200);
    expect(tester.widget<GlassSwitchTile>(toggle).value, isFalse);
  });

  testWidgets('deleting the statistics asks first, and keeps the history', (tester) async {
    final (backend, _) = await pumpApp(tester);
    await openTopic(tester, 'storage');
    final clear = find.byKey(const ValueKey('recap-clear'));
    await tester.scrollUntilVisible(clear, 200);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(find.textContaining('Your history and liked songs are kept'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(backend.calls, isNot(contains('recapClear')));
    await tester.tap(clear);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(backend.calls, contains('recapClear'));
    expect(backend.calls, isNot(contains('clearHistory')));
  });

  group('the switch for MusicBrainz', () {
    RecapInfo withMusicBrainz() => RecapInfo(songLookup: (id) async => null, artistLookup: (name) async => const ArtistInfo(day: 1));

    testWidgets('is there where the Recap can ask, on until the person turns it off, and what it says is what it does', (tester) async {
      final (_, _) = await pumpApp(tester, recapInfo: withMusicBrainz());
      await openTopic(tester, 'storage');
      final toggle = find.byKey(const ValueKey('recap-genres-switch'));
      await tester.scrollUntilVisible(toggle, 200);
      expect(tester.widget<GlassSwitchTile>(toggle).value, isTrue);
      expect(find.textContaining('musicbrainz.org'), findsOneWidget);
      expect(find.textContaining('nothing else'), findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<GlassSwitchTile>(toggle).value, isFalse);
      expect((await SharedPreferences.getInstance()).getBool('recapGenres'), isFalse);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<GlassSwitchTile>(toggle).value, isTrue);
    });

    testWidgets('shows it off when it was turned off before', (tester) async {
      final (_, _) = await pumpApp(tester, recapInfo: withMusicBrainz(), prefs: {'recapGenres': false});
      await openTopic(tester, 'storage');
      final toggle = find.byKey(const ValueKey('recap-genres-switch'));
      await tester.scrollUntilVisible(toggle, 200);
      expect(tester.widget<GlassSwitchTile>(toggle).value, isFalse);
    });

    testWidgets('is not there where nothing could be asked', (tester) async {
      final (_, _) = await pumpApp(tester);
      await openTopic(tester, 'storage');
      await tester.scrollUntilVisible(find.byKey(const ValueKey('recap-clear')), 200);
      expect(find.byKey(const ValueKey('recap-genres-switch')), findsNothing);
    });

    testWidgets('deleting the statistics forgets what was found out of the songs and artists', (tester) async {
      final info = withMusicBrainz();
      await info.fillArtists([(key: 'a', name: 'A')]);
      info.songs['v0000000001'] = const SongInfo(album: 'X', albumId: 'MPRE1', day: 1);
      final (_, _) = await pumpApp(tester, recapInfo: info);
      await openTopic(tester, 'storage');
      final clear = find.byKey(const ValueKey('recap-clear'));
      await tester.scrollUntilVisible(clear, 200);
      await tester.tap(clear);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(info.songs, isEmpty);
      expect(info.artists, isEmpty);
    });
  });
}
