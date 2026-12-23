import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/home_page.dart';
import 'package:sapoche/ui/home_shell.dart';
import 'package:sapoche/ui/now_playing_page.dart';
import 'package:sapoche/ui/player/centred_player.dart';
import 'package:sapoche/ui/player/landscape_player.dart';
import 'package:sapoche/ui/player/lyrics_view.dart';
import 'package:sapoche/ui/player/up_next_view.dart';
import 'package:sapoche/ui/player/video_controls.dart' show VideoFullScreen;
import 'package:sapoche/ui/player_sheet.dart';
import 'package:sapoche/ui/widgets/artwork.dart';
import 'package:sapoche/ui/widgets/marquee_text.dart';
import 'package:sapoche/ui/widgets/liquid/liquid_tab_bar.dart';
import 'package:sapoche/ui/widgets/mini_player.dart';
import 'package:sapoche/ui/widgets/page_width.dart';
import 'package:sapoche/ui/widgets/player_bar.dart';
import 'package:sapoche/ui/widgets/playback_bar.dart';
import 'package:sapoche/ui/widgets/transport.dart';
import 'package:sapoche/ui/widgets/video_view.dart';

import 'fake_backend.dart';
import 'player_panels_test.dart' show openPanel, openPlayer;
import 'pump_app.dart';

import 'package:sapoche/ui/widgets/spinner.dart';

/// Turns the window to [width] x [height] dp, as the phone is turned or another one is held.
Future<void> resize(WidgetTester tester, double width, double height) async {
  tester.view.physicalSize = Size(width * 2, height * 2);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Rect inside(WidgetTester tester, double width, double height, Finder finder) {
  final rect = tester.getRect(finder);
  expect(rect.left, greaterThanOrEqualTo(-0.5), reason: '$finder, left');
  expect(rect.top, greaterThanOrEqualTo(-0.5), reason: '$finder, top');
  expect(rect.right, lessThanOrEqualTo(width + 0.5), reason: '$finder, right');
  expect(
    rect.bottom,
    lessThanOrEqualTo(height + 0.5),
    reason: '$finder, bottom',
  );
  return rect;
}

void main() {
  group('the player on its side', () {
    // A phone on its side, then a tablet and a computer: the player is the whole window, as it is upright
    for (final (width, height) in [
      (844.0, 390.0),
      (640.0, 360.0),
      (1024.0, 768.0),
      (1180.0, 820.0),
      (1440.0, 900.0),
    ]) {
      testWidgets(
        '${width}x$height: the whole window, laid out on its side, nothing leaves it',
        (tester) async {
          await openPlayer(tester, snapshot: sampleRoom());
          await resize(tester, width, height);
          expect(tester.takeException(), isNull);
          expect(
            tester.getRect(find.byType(NowPlayingPage)),
            Rect.fromLTWH(0, 0, width, height),
          );
          // A big window has one column in the middle, the cover over the controls (`full_player_test.dart`)
          final centred = width > 900;
          expect(find.byType(centred ? CentredPlayer : LandscapePlayer), findsOneWidget);
          inside(tester, width, height, find.byTooltip(S.close));
          final bar = inside(tester, width, height, find.byType(PlaybackBar));
          inside(tester, width, height, find.byTooltip(S.lyrics));
          inside(tester, width, height, find.byTooltip(S.upNext));
          final cover = inside(tester, width, height, find.byType(CoverSlot));
          if (centred) {
            expect(cover.bottom, lessThan(bar.top + 1));
          } else {
            expect(cover.right, lessThan(bar.left + 1), reason: 'the controls at the right');
          }
          expect(cover.height, greaterThan(height * 0.5));
        },
      );
    }

    testWidgets(
      'upright the player is the upright one again, and the same song is on it',
      (tester) async {
        await openPlayer(tester, snapshot: sampleRoom());
        await resize(tester, 844, 390);
        await resize(tester, 390, 844);
        expect(tester.takeException(), isNull);
        expect(find.byType(LandscapePlayer), findsNothing);
        expect(
          tester.getRect(find.byType(NowPlayingPage)),
          const Rect.fromLTWH(0, 0, 390, 844),
        );
      },
    );

    testWidgets('closed, the pages have the mini player again', (tester) async {
      await openPlayer(tester, snapshot: sampleRoom());
      await resize(tester, 844, 390);
      await tester.tap(find.byTooltip(S.close));
      await tester.pumpAndSettle();
      expect(find.byType(MiniPlayer), findsOneWidget);
      await resize(tester, 1440, 900);
      expect(find.byType(PlayerBar), findsOneWidget);
    });

    testWidgets('the lyrics stand right of the cover, which stays as it is', (
      tester,
    ) async {
      await openPlayer(tester, snapshot: sampleRoom());
      await resize(tester, 844, 390);
      final cover = tester.getRect(find.byType(CoverSlot));
      await openPanel(tester, S.lyrics);
      expect(tester.takeException(), isNull);
      expect(find.byType(LyricsView), findsOneWidget);
      expect(tester.getRect(find.byType(CoverSlot)), cover);
      expect(
        tester.getRect(find.byType(LyricsView)).left,
        greaterThan(cover.right),
      );
      expect(find.byType(PlaybackBar), findsOneWidget);
      // The same button again goes back to the cover
      await openPanel(tester, S.lyrics);
      expect(find.byType(LyricsView), findsNothing);
      expect(find.byType(CoverSlot), findsOneWidget);
    });

    testWidgets(
      'the cover keeps its size when a panel opens, and the bar and the buttons are beside it',
      (tester) async {
        await openPlayer(tester, snapshot: sampleRoom());
        await resize(tester, 844, 390);
        final cover = tester.getRect(find.byType(CoverSlot));
        for (final panel in [S.lyrics, S.upNext]) {
          await openPanel(tester, panel);
          expect(tester.takeException(), isNull);
          expect(tester.getRect(find.byType(CoverSlot)).size, cover.size, reason: panel);
          inside(tester, 844, 390, find.byType(PlaybackBar));
          expect(
            tester.getRect(find.byType(PlayPauseButton).last).left,
            greaterThan(cover.right),
            reason: panel,
          );
          await openPanel(tester, panel);
        }
      },
    );

    testWidgets('turning the phone keeps the panel that is open', (
      tester,
    ) async {
      await openPlayer(tester, snapshot: sampleRoom());
      await openPanel(tester, S.upNext);
      await resize(tester, 844, 390);
      expect(tester.takeException(), isNull);
      expect(find.byType(UpNextView), findsOneWidget);
      await resize(tester, 390, 844);
      expect(tester.takeException(), isNull);
      expect(find.byType(UpNextView), findsOneWidget);
    });

    testWidgets('Back closes a panel, then the player', (tester) async {
      await openPlayer(tester, snapshot: sampleRoom());
      await resize(tester, 844, 390);
      await openPanel(tester, S.lyrics);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(LyricsView), findsNothing);
      expect(find.byType(LandscapePlayer), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(MiniPlayer), findsOneWidget);
    });

    testWidgets('a video is at the left, beside the seek bar', (tester) async {
      await openPlayer(tester, snapshot: sampleRoom(video: true));
      await resize(tester, 844, 390);
      expect(tester.takeException(), isNull);
      final bar = inside(tester, 844, 390, find.byType(PlaybackBar));
      final picture = inside(tester, 844, 390, find.byType(VideoView));
      expect(picture.right, lessThan(bar.left + 1));
      expect(picture.width, greaterThan(300));
    });

    testWidgets(
      'a song with no picture to be had shows its cover, without a spinner',
      (tester) async {
        final backend = await openPlayer(
          tester,
          snapshot: sampleRoom(video: true),
        );
        final spinner = find.descendant(
          of: find.byType(VideoView),
          matching: find.byType(Spinner),
        );
        expect(spinner, findsOneWidget, reason: 'waiting for the picture');
        backend.emit(
          const PositionEvent(PlayerPosition(playing: true, noPicture: true)),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(spinner, findsNothing);
        expect(
          find.descendant(
            of: find.byType(VideoView),
            matching: find.byType(Artwork),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('turning the phone keeps the picture coming', (tester) async {
      final backend = await openPlayer(
        tester,
        snapshot: sampleRoom(video: true),
      );
      String lastVisible() =>
          backend.calls.lastWhere((c) => c.startsWith('videoVisible'));
      expect(lastVisible(), 'videoVisible true');
      // The new layout's picture comes before the old one's goes; the old one leaving must not hide the picture
      await resize(tester, 844, 390);
      expect(lastVisible(), 'videoVisible true');
      await resize(tester, 390, 844);
      expect(lastVisible(), 'videoVisible true');

      // A control centre pulled down keeps it; the app going to the background stops it, and coming back brings it
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(lastVisible(), 'videoVisible true');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(lastVisible(), 'videoVisible false');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(lastVisible(), 'videoVisible true');
    });
  });

  group('the mini player', () {
    testWidgets('scrolls a long title and artist instead of cutting them', (
      tester,
    ) async {
      final (backend, _) = await pumpApp(tester);
      backend.emit(StateEvent(sampleRoom()));
      await resize(tester, 660, 360);
      await tester.pump(const Duration(milliseconds: 700));
      expect(
        find.descendant(
          of: find.byType(MiniPlayer),
          matching: find.byType(MarqueeText),
        ),
        findsNWidgets(2),
      );
    });
  });

  // Only a browser is as low as that on a page: a phone stands upright outside the player
  group('a window as low as a phone on its side', () {
    testWidgets(
      'keeps the bars at the foot, in a column in the middle with the page',
      (tester) async {
        final (backend, _) = await pumpApp(tester, listen: false);
        backend.emit(StateEvent(sampleRoom()));
        await resize(tester, 900, 400);
        await tester.pump(const Duration(milliseconds: 700));
        expect(tester.takeException(), isNull);
        final context = tester.element(find.byType(HomeShell));
        expect(HomeShell.layoutOf(context), ShellLayout.bars);
        final column = Rect.fromLTRB(180, 0, 720, 400);
        final bar = tester.getRect(find.byType(LiquidTabBar));
        final mini = tester.getRect(find.byType(MiniPlayer));
        for (final r in [bar, mini]) {
          expect(r.left, greaterThanOrEqualTo(column.left));
          expect(r.right, lessThanOrEqualTo(column.right));
          expect(r.center.dx, closeTo(450, 0.5));
          expect(r.bottom, lessThan(400));
        }
        expect(mini.bottom, lessThanOrEqualTo(bar.top));
        // The page is in the same column, its ground under it all
        final title = tester.getRect(find.text(S.tabHome).first);
        expect(title.left, greaterThanOrEqualTo(column.left));
        expect(
          SideInset.of(tester.element(find.byType(HomePage))),
          column.left,
        );
      },
    );

    for (final size in [const Size(390, 844), const Size(660, 360)]) {
      testWidgets(
        'the play and next buttons of the mini player are alike and level at $size',
        (tester) async {
          final (backend, _) = await pumpApp(tester);
          tester.view.physicalSize = size * 2;
          backend.emit(StateEvent(sampleRoom()));
          await tester.pump(const Duration(milliseconds: 700));
          await tester.pump(const Duration(milliseconds: 700));
          final mini = find.byType(MiniPlayer);
          final play = tester.getRect(
            find.descendant(of: mini, matching: find.byType(PlayPauseButton)),
          );
          final next = tester.getRect(
            find.descendant(of: mini, matching: find.byType(SkipButton)),
          );
          expect(next.center.dy, closeTo(play.center.dy, 0.5), reason: '$size');
          expect(next.size, play.size, reason: '$size');
          final glyphs = [
            for (final button in [PlayPauseButton, SkipButton])
              tester.getSize(
                find.descendant(
                  of: find.descendant(of: mini, matching: find.byType(button)),
                  matching: find.byType(Icon),
                ),
              ),
          ];
          expect(glyphs.first, glyphs.last, reason: '$size');
        },
      );
    }

    testWidgets('are lower, and lists clear them', (tester) async {
      final (backend, _) = await pumpApp(tester);
      backend.emit(StateEvent(sampleRoom()));
      await resize(tester, 660, 360);
      await tester.pump(const Duration(milliseconds: 700));
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(MiniPlayer)).height, 40);
      final context = tester.element(find.byType(HomeShell));
      expect(HomeShell.bottomInsetOf(context), lessThan(176));
      // Nothing of the bars is out of the window
      expect(tester.getRect(find.byType(MiniPlayer)).bottom, lessThan(360));
      // And upright they are what they were
      await resize(tester, 390, 844);
      expect(tester.getSize(find.byType(MiniPlayer)).height, 52);
    });
  });

  group('which way up a phone may be', () {
    late List<List<Object?>> asked;
    setUp(() {
      asked = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'SystemChrome.setPreferredOrientations') {
              asked.add(call.arguments as List<Object?>);
            }
            return null;
          });
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });
    const upright = ['DeviceOrientation.portraitUp'];

    testWidgets('upright on the pages, free in the player, upright again once it closes', (tester) async {
      final (backend, _) = await pumpApp(
        tester,
        prepare: (backend) => AppLog.attach(backend.note),
      );
      await tester.pump();
      expect(asked, [upright]);
      expect(backend.notes, contains('orientation: portrait-only reason=phone'));
      backend.emit(StateEvent(sampleRoom()));
      await tester.pump(const Duration(milliseconds: 600));
      await tapMiniPlayer(tester);
      await tester.pumpAndSettle();
      expect(asked, [upright, <Object?>[]]);
      // On its side in the player, then closed there: the phone is told to stand up once the player is gone
      await resize(tester, 844, 390);
      await tester.tap(find.byTooltip(S.close));
      await tester.pump();
      expect(asked, [upright, <Object?>[], upright]);
      await tester.pumpAndSettle();
      expect(asked, hasLength(3));
      expect(
        backend.notes.where((n) => n.startsWith('orientation')).toList(),
        ['orientation: portrait-only reason=phone', 'orientation: free reason=no-sensor first=null'],
        reason: 'each told once',
      );
    });

    testWidgets('pulled down on its side, the screen turns only once the player is closed', (tester) async {
      final (backend, _) = await pumpApp(tester);
      backend.emit(StateEvent(sampleRoom()));
      await tester.pump(const Duration(milliseconds: 600));
      await tapMiniPlayer(tester);
      await tester.pumpAndSettle();
      await resize(tester, 844, 390);
      // The app of the tests stands still
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await tester.pump();
      asked.clear();
      final sheet = PlayerSheetScope.of(tester.element(find.byType(NowPlayingPage)));

      Future<void> settle() async {
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      // Down a little, all the way, and up again: the finger has not let go
      sheet.beginDrag();
      for (final dy in [40.0, 1000.0, -300.0]) {
        sheet.dragBy(dy, const Size(844, 390));
        await tester.pump(const Duration(milliseconds: 16));
        expect(asked, isEmpty, reason: 'pulled by $dy');
      }
      sheet.endDrag(-1500, startedClosed: false);
      await settle();
      expect(sheet.position.value, 1);
      expect(asked, isEmpty, reason: 'it went back up, on its side as before');

      sheet.beginDrag();
      sheet.dragBy(60, const Size(844, 390));
      sheet.endDrag(1500, startedClosed: false);
      await tester.pump();
      var gliding = 0;
      while (sheet.position.value > 0) {
        expect(asked, isEmpty, reason: 'still on its way down');
        gliding++;
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(gliding, greaterThan(3));
      await settle();
      expect(asked, [upright]);
    });

    group('with a phone that tells how it is held', () {
      const posture = MethodChannel('app.sapoche/posture');
      late List<String> told;

      Future<void> held(WidgetTester tester, String how, [int ms = 0]) async {
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          posture.name,
          const StandardMethodCodec().encodeMethodCall(MethodCall('posture', how)),
          (_) {},
        );
        await tester.pump(Duration(milliseconds: ms));
      }

      Future<void> openPlayer(WidgetTester tester) async {
        told = [];
        final (backend, _) = await pumpApp(tester);
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(posture, (call) async {
          told.add(call.method);
          return call.method == 'watch' ? true : null;
        });
        backend.emit(StateEvent(sampleRoom()));
        await tester.pump(const Duration(milliseconds: 600));
        await tapMiniPlayer(tester);
        await tester.pumpAndSettle();
        expect(told, ['watch']);
        expect(asked, [upright], reason: 'the player opens upright');
      }

      testWidgets('one on its side already stays upright in the player until it is turned', (tester) async {
        await openPlayer(tester);
        await held(tester, 'side', 2000);
        expect(asked, [upright]);
        await held(tester, 'upright', 50);
        expect(asked, [upright]);
        await held(tester, 'side', 100);
        expect(asked, [upright], reason: 'it may only pass through its side');
        await tester.pump(const Duration(milliseconds: 150));
        expect(asked, [upright, <Object?>[]]);
        expect(told, ['watch', 'stop'], reason: 'the sensor rests once it was turned');
      });

      testWidgets('one picked up from the table on its side turns, one that leans near flat does not', (tester) async {
        await openPlayer(tester);
        for (var i = 0; i < 5; i++) {
          await held(tester, 'flat', 200);
          await held(tester, 'side', 400);
        }
        expect(asked, [upright]);
        await held(tester, 'flat', 600);
        await held(tester, 'side', 300);
        expect(asked, [upright, <Object?>[]]);
      });

      testWidgets('each opening waits anew, and closing ends the wait', (tester) async {
        await openPlayer(tester);
        await held(tester, 'upright');
        await held(tester, 'side', 300);
        expect(asked, [upright, <Object?>[]]);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(asked, [upright, <Object?>[], upright]);
        await tapMiniPlayer(tester);
        await tester.pumpAndSettle();
        await held(tester, 'side', 1000);
        expect(asked, hasLength(3), reason: 'still on its side from the last time');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(told, ['watch', 'stop', 'watch', 'stop']);
        expect(asked, hasLength(3));
      });
    });

    testWidgets('a tablet is never held, however it is turned', (tester) async {
      tester.view.physicalSize = const Size(820, 1180) * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await pumpApp(tester);
      asked.clear();
      await resize(tester, 1180, 820);
      await resize(tester, 820, 1180);
      expect(asked.where((a) => a.isNotEmpty), isEmpty);
    });
  });

  group('the status bar', () {
    testWidgets(
      'is hidden while a phone is on its side, and comes back upright',
      (tester) async {
        // A test before this one may have left a full screen open: its flag is a global
        VideoFullScreen.open.value = false;
        final calls = <String>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method.startsWith('SystemChrome.setEnabledSystemUI')) {
              calls.add('${call.method} ${call.arguments}');
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        await pumpApp(tester);
        await tester.pump();
        expect(
          calls.where((c) => c.contains('bottom')),
          isEmpty,
          reason: 'upright it is as it was',
        );
        await resize(tester, 844, 390);
        // Only the top is hidden: the navigation bar of the system stays
        expect(calls.last, contains('SystemUiOverlay.bottom'));
        expect(calls.last, isNot(contains('top')));
        await resize(tester, 390, 844);
        expect(calls.last, contains('SystemUiMode.edgeToEdge'));
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets('a tablet, which has the height, keeps it', (tester) async {
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method.startsWith('SystemChrome.setEnabledSystemUI')) {
            calls.add('${call.method} ${call.arguments}');
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await pumpApp(tester);
      await resize(tester, 1180, 820);
      expect(calls.where((c) => c.contains('bottom')), isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });

  group('the version', () {
    testWidgets('is in small print at the foot of the settings', (
      tester,
    ) async {
      PackageInfo.setMockInitialValues(
        appName: 'Sapoche',
        packageName: 'app.sapoche',
        version: '1.4.1',
        buildNumber: '12',
        buildSignature: '',
      );
      await pumpApp(tester);
      await openSettingsList(tester);
      await tester.pump();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('settings-version')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Sapoche 1.4.1 (12)'), findsOneWidget);
    });
  });
}
