import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/app_settings.dart' show PlayerStyle;
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/music_models.dart';
import 'package:sapoche/data/web/screen_wake_port.dart';
import 'package:sapoche/ui/player/parts.dart' show NowPlayingPanel;
import 'package:sapoche/ui/player/player_motion.dart';
import 'package:sapoche/ui/player_sheet.dart';

import 'fake_backend.dart';
import 'landscape_player_test.dart' show openOnSide;

/// What the native side was told of the screen, in order.
List<String> kept(FakeBackend backend) => backend.calls.where((c) => c.startsWith('screenKept')).toList();

Future<void> choose(WidgetTester tester, NowPlayingPanel panel) async {
  PlayerSheetScope.of(tester.element(find.byType(CoverFlightLayer))).panel.value = panel;
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
}

void main() {
  group('the screen stays on while the lyrics are read', () {
    testWidgets('on with the words shown and playing, off when paused, closed or the app hidden', (tester) async {
      addTearDown(tester.view.reset);
      final backend = await openOnSide(tester, PlayerStyle.classic, 393, 852);
      backend.lyricsResult = const Lyrics(plain: 'Some words');
      expect(kept(backend), isEmpty, reason: 'nothing to say before the lyrics open');

      await choose(tester, NowPlayingPanel.lyrics);
      expect(kept(backend), ['screenKept true']);
      expect(backend.notes, contains('screen kept on: lyrics shown, playing'));

      // In a room, the room says whether the music plays
      backend.emit(StateEvent(sampleRoom(phase: 'paused')));
      await tester.pump();
      expect(kept(backend).last, 'screenKept false');
      expect(backend.notes, contains('screen let go: not playing'));

      backend.emit(StateEvent(sampleRoom()));
      await tester.pump();
      expect(kept(backend).last, 'screenKept true');

      // Another app in front
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump();
      expect(kept(backend).last, 'screenKept false');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(kept(backend).last, 'screenKept true');

      await choose(tester, NowPlayingPanel.cover);
      expect(kept(backend).last, 'screenKept false');
      expect(backend.notes, contains('screen let go: lyrics not shown'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a song with no words keeps nothing on', (tester) async {
      addTearDown(tester.view.reset);
      final backend = await openOnSide(tester, PlayerStyle.appleMusic, 393, 852);
      backend.lyricsResult = null;
      await choose(tester, NowPlayingPanel.lyrics);
      expect(kept(backend), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the lyrics beside the cover of a phone on its side keep it on too', (tester) async {
      addTearDown(tester.view.reset);
      final backend = await openOnSide(tester, PlayerStyle.classic, 852, 393);
      backend.lyricsResult = const Lyrics(plain: 'Some words');
      await choose(tester, NowPlayingPanel.lyrics);
      expect(kept(backend), ['screenKept true']);
      expect(tester.takeException(), isNull);
    });
  });

  test('a page asks the browser and lets it go', () {
    final wake = RecordedScreenWake();
    wake.keep(true);
    wake.keep(false);
    expect(wake.asks, [true, false]);
  });
}
