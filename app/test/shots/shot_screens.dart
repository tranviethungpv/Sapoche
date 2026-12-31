import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/app_settings.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart';
import 'package:sapoche/data/recap/recap_rows.dart';
import 'package:sapoche/data/sync/sync_controller.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/now_playing_page.dart';
import 'package:sapoche/ui/recap/recap_card.dart';
import 'package:sapoche/ui/recap/recap_party_page.dart';
import 'package:sapoche/ui/recap/recap_page.dart' show RecapScreen;
import 'package:sapoche/ui/recap/recap_story_page.dart';
import 'package:sapoche/ui/recap/share_covers.dart';
import 'package:sapoche/ui/artist_page.dart';
import 'package:sapoche/ui/chat_sheet.dart';
import 'package:sapoche/ui/collection_screen.dart';
import 'package:sapoche/ui/home_shell.dart';
import 'package:sapoche/ui/rooms_sheet.dart';
import 'package:sapoche/ui/player/spotify_player.dart';
import 'package:sapoche/ui/player/landscape_player.dart';
import 'package:sapoche/ui/player/parts.dart' show PlayerMoreButton;
import 'package:sapoche/ui/player/up_next_view.dart';
import 'package:sapoche/ui/widgets/track_menu.dart';
import 'package:sapoche/ui/widgets/track_tile.dart';
import 'package:sapoche/ui/scope.dart';
import 'package:sapoche/ui/sleep_sheet.dart' show sleepNow;
import 'package:sapoche/ui/tv/tv.dart' show TvScope;
import 'package:sapoche/ui/widgets/reactions.dart' show showReactionPicker;

import '../fake_backend.dart';
import '../pump_app.dart';
import '../sync/sync_harness.dart';
import 'shot_covers.dart';
import 'shot_data.dart';
import 'shot_harness.dart';

Future<void> _settle(WidgetTester t) => settleShot(t);

/// The engine of the library sync of the screen being drawn: a phone with a server that is only a list in memory.
SyncController? _shotSync;
SyncController _newShotSync() => _shotSync = Phone('Pixel', FakeServer(), Clock()).sync;

BuildContext _shell(WidgetTester t) => t.element(find.byType(HomeShell));

/// Sends the state the app is waiting for: out of a room, or in one.
Future<void> _state(WidgetTester t, FakeBackend b, RoomSnapshot s) async {
  b.emit(StateEvent(s));
  b.emit(const LibraryEvent());
  await _settle(t);
}

/// The playing room, with the song playing a little way in.
Future<void> _playing(WidgetTester t, FakeBackend b, {bool video = false, String? cover}) async {
  await _state(t, b, busyRoom(video: video, cover: cover));
  b.emit(
    const PositionEvent(
      PlayerPosition(
        playing: true,
        positionMs: 64000,
        durationMs: 305000,
        audioFormat: AudioFormat(codec: 'Opus', kbps: 131, hz: 48000),
      ),
    ),
  );
  await _settle(t);
}

/// Opens the chat of [room] with [shotChat] in it.
Future<void> _chat(WidgetTester t, FakeBackend b, RoomSnapshot room) async {
  await _state(t, b, room);
  b.emit(ChatEvent(room: room.room!, messages: shotChat(), replace: true));
  await _settle(t);
  showChatSheet(_shell(t));
  await _settle(t);
}

Finder _chatList() => find.descendant(of: find.byType(ChatSheet), matching: find.byType(ListView)).first;

/// Opens the full player from whichever bar has the song: the mini player on a phone, the long bar of a wide window.
Future<void> _openPlayer(WidgetTester t, {bool settle = true}) async {
  await tapMiniPlayer(t);
  // The picture never lets the page come to rest (its controls fade on a timer): a few frames are all it gets
  if (settle) {
    await _settle(t);
  } else {
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 500));
    }
  }
}

/// Opens the search page and looks up [text]: a button on a phone, a field in the sidebar of a wide window.
Future<void> _search(WidgetTester t, String text) async {
  final button = find.byTooltip(S.tabSearch);
  await t.tap(button.evaluate().isNotEmpty ? button : find.text(S.tabSearch).first);
  await _settle(t);
  await t.enterText(find.byType(TextField).first, text);
  await t.testTextInput.receiveAction(TextInputAction.search);
  await _settle(t);
}

void _logData(FakeBackend b) {
  b.logLines = shotLog();
  b.logInfoLines = ['app: 1.54.1+117', 'platform: Android 14 (API 34)', 'device: SHARP SH-51G', 'abi: arm64-v8a (64-bit process)', 'locale: vi-VN', 'listening: in a room, 3 in the room'];
}

/// Opens the log page: Settings, down to Diagnostics, its row.
Future<void> _openLog(WidgetTester t, FakeBackend b) async {
  await _state(t, b, const RoomSnapshot());
  // The app opens on Home, where the gear is (on a phone on its side there is one in the sidebar too)
  await _openSettings(t);
  await _settle(t);
  await _revealTopic(t, 'advanced');
  await t.tap(find.byKey(const ValueKey('settings-advanced')));
  await _settle(t);
  await t.tap(find.byKey(const ValueKey('settings-log')));
  await _settle(t);
  await t.pump(const Duration(milliseconds: 200));
}

/// Scrolls the list that holds [inside] until [target] shows: a row low on a long page is not built until then.
Future<void> _reveal(WidgetTester t, Finder target, Finder inside) async {
  await t.scrollUntilVisible(target, 300, scrollable: find.ancestor(of: inside, matching: find.byType(Scrollable)).first);
  await _settle(t);
}

/// Scrolls the first page of the settings until the row of [topic] shows.
Future<void> _revealTopic(WidgetTester t, String topic) =>
    _reveal(t, find.byKey(ValueKey('settings-$topic')), find.byKey(const ValueKey('settings-appearance')));

/// Opens Settings: the avatar at the top of Home and its menu, or the gear at the foot of the sidebar.
Future<void> _openSettings(WidgetTester t) async {
  final gear = find.byKey(const ValueKey('sidebar-settings'));
  if (gear.evaluate().isNotEmpty) {
    await t.tap(gear);
  } else {
    await t.tap(find.byKey(const ValueKey('account-button')).first);
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('account-menu-settings')));
  }
  await _settle(t);
}

/// The control called [label]: by its words, or by its tooltip where it is only an icon.
Finder _named(String label) {
  final words = find.text(label);
  return words.evaluate().isNotEmpty ? words.last : find.byTooltip(label).last;
}

Future<void> _tab(WidgetTester t, String label) async {
  await t.tap(_named(label));
  await _settle(t);
}

Future<void> _likedPage(WidgetTester t, FakeBackend b) async {
  await _state(t, b, const RoomSnapshot());
  await _tab(t, S.tabLibrary);
  await _tab(t, S.likedSongs);
}

/// Opens the menu of [button] and takes the line [value] of it.
Future<void> _menuOf(WidgetTester t, Finder button, String value) async {
  await t.tap(button);
  await _settle(t);
  await t.ensureVisible(find.byKey(ValueKey('menu-$value')));
  await t.tap(find.byKey(ValueKey('menu-$value')));
  await _settle(t);
}

/// Starts picking songs from the menu of the page on show, and picks the first [n].
Future<void> _pick(WidgetTester t, int n) async {
  await t.tap(find.byTooltip(S.showMore).last);
  await _settle(t);
  await t.tap(find.text(S.selectSongs).last);
  await _settle(t);
  await _pickRows(t, n);
}

Future<void> _pickRows(WidgetTester t, int n, {Finder? inside}) async {
  final rows = inside == null ? find.byType(TrackTile) : find.descendant(of: inside, matching: find.byType(TrackTile));
  for (var i = 0; i < n; i++) {
    await t.ensureVisible(rows.at(i));
    await t.tap(rows.at(i));
  }
  await _settle(t);
}

/// Two songs on the phone, one on its way, one waiting and one that failed.
void _someDownloads(FakeBackend b) {
  const states = [DownloadState.done, DownloadState.done, DownloadState.queued, DownloadState.queued, DownloadState.failed];
  b.downloadList.addAll([
    for (final (i, t) in tracks.indexed)
      DownloadEntry(track: t, state: states[i], bytes: states[i] == DownloadState.done ? 4200000 + i * 900000 : 0),
  ]);
}

/// The playlist "Road trip" of every song, switched on ([kept]) or not, with the first [done] of them on the phone.
void _keptPlaylist(FakeBackend b, {required bool kept, required int done}) {
  b.playlistNames[1] = 'Road trip';
  b.playlistSongs[1] = [...tracks];
  if (kept) b.offlinePlaylists.add(1);
  b.removable = done;
  b.downloadList.addAll([
    for (final (i, t) in tracks.indexed)
      if (i < done) DownloadEntry(track: t, state: DownloadState.done, bytes: 4200000)
      else if (kept) DownloadEntry(track: t, state: DownloadState.queued),
  ]);
}

/// A song that did not start, told by the notice at the bottom of the playing room.
ShotScreen _notice(String name, String code) => ShotScreen('notice-$name', prepare: (b) {
  b.homeResult = homeData;
  fillLibrary(b);
}, (t, b) async {
  await _playing(t, b);
  b.emit(ErrorEvent(ServerError(code, tracks.first.title)));
  await t.pump();
  await _settle(t); // the notice slides in
});

/// Every screen of the picture set. Add a screen here, and it is drawn at every size, in both themes and languages.
/// Opens the Story of 2026 over the Recap page, still: it does not move on by itself, so that a picture is of one card.
Future<void> _openStory(WidgetTester t, FakeBackend b) async {
  recapStoryAutoplay = false;
  addTearDown(() => recapStoryAutoplay = true);
  await _state(t, b, const RoomSnapshot());
  await _tab(t, S.tabLibrary);
  await t.tap(find.byKey(const ValueKey('recap-row')));
  await _settle(t);
  await t.drag(find.byKey(const ValueKey('recap-weeks4')), const Offset(-300, 0));
  await t.pump(const Duration(milliseconds: 700));
  await t.tap(find.byKey(const ValueKey('recap-choose')));
  await _settle(t);
  await t.tap(find.byKey(const ValueKey('recap-year-2026')));
  await _settle(t);
  await t.tap(find.byKey(const ValueKey('recap-story')));
  await _settle(t);
}

/// Goes on through the cards, with a touch on the right of each, until [until] is on the screen; it is a mistake of the shot
/// when the card is not there (the data of the shot does not make it).
Future<void> _storyOn(WidgetTester t, Finder until) async {
  final size = t.view.physicalSize / t.view.devicePixelRatio;
  for (var i = 0; i < 30 && until.evaluate().isEmpty; i++) {
    // The right of the card: the column of the story is at most 560 wide, in the middle of a wide window
    await t.tapAt(Offset(size.width / 2 + (size.width / 2 < 280 ? size.width / 2 - 8 : 250), size.height / 2));
    await _settle(t);
  }
  expect(until, findsWidgets, reason: 'the card of the shot is not in the Story of this data');
}

Future<void> _storyAt(WidgetTester t, FakeBackend b, Finder until, {Future<void> Function()? then}) async {
  await _openStory(t, b);
  await _storyOn(t, until);
  await then?.call();
  await _settle(t);
}


/// A cover for an address: a soft diagonal of two colours that the address chooses, so that two runs draw the same.
Uint8List _shotCover(String url) {
  var hash = 0;
  for (final unit in url.codeUnits) {
    hash = (hash * 31 + unit) & 0xFFFFFF;
  }
  final image = img.Image(width: 160, height: 160);
  for (var y = 0; y < 160; y++) {
    for (var x = 0; x < 160; x++) {
      final k = (x + y) / 320;
      image.setPixelRgb(x, y, ((hash >> 16) * (1 - k) + 40 * k).round() % 256, ((hash >> 8) * (1 - k) + 90 * k).round() % 256, ((hash & 255) * (1 - k) + 160 * k).round() % 256);
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

/// The Recap of 2026 with its sheet to share pictures open, on [kind]; waits for the covers to come in.
Future<void> _openShare(WidgetTester t, FakeBackend b, {String? kind, Future<void> Function()? then}) async {
  shareCoverFetch = (url) async => _shotCover(url);
  addTearDown(() => shareCoverFetch = fetchCoverBytes);
  await _state(t, b, const RoomSnapshot());
  await _tab(t, S.tabLibrary);
  await t.tap(find.byKey(const ValueKey('recap-row')));
  await _settle(t);
  await t.drag(find.byKey(const ValueKey('recap-weeks4')), const Offset(-300, 0));
  await t.pump(const Duration(milliseconds: 700));
  await t.tap(find.byKey(const ValueKey('recap-choose')));
  await _settle(t);
  await t.tap(find.byKey(const ValueKey('recap-year-2026')));
  await _settle(t);
  await t.tap(find.byKey(const ValueKey('recap-share')));
  for (var i = 0; i < 200 && find.byKey(const ValueKey('share-preview')).evaluate().isEmpty; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await t.pump();
  }
  await _settle(t);
  if (kind != null) {
    await t.ensureVisible(find.byKey(ValueKey('share-kind-$kind')));
    await t.tap(find.byKey(ValueKey('share-kind-$kind')));
    await _settle(t);
  }
  await then?.call();
  await _settle(t);
}


/// The sheet to share the card on show in the Story, open on it.
Future<void> _storyShare(WidgetTester t, FakeBackend b, Finder until) async {
  shareCoverFetch = (url) async => _shotCover(url);
  addTearDown(() => shareCoverFetch = fetchCoverBytes);
  await _storyAt(t, b, until);
  await t.tap(find.byKey(const ValueKey('story-share')));
  for (var i = 0; i < 200 && find.byKey(const ValueKey('share-preview')).evaluate().isEmpty; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await t.pump();
  }
  await _settle(t);
}

/// The screens held beside Apple Music (`SHOTS_MATRIX=apple`): every page and floating layer once, the full cover in every state,
/// and the two frozen styles of the player with their cover, lyrics and queue.
const appleScreens = {
  'home', 'home-playing', 'home-playing-scrolled', 'home-picks', 'library', 'library-scrolled', 'library-edit', 'liked', 'recent', 'playlist-wide', 'search-idle', 'search',
  'search-none', 'search-library', 'listen', 'room', 'room-empty', 'chat-long', 'album', 'artist', 'artist-new-release', //
  'collection-menu', 'track-menu', 'settings', 'settings-appearance', 'account-page', 'account-sign-out-all', 'account-menu-in',
  'notice-unplayable', 'recap', 'player', 'player-lyrics', 'player-queue', 'player-comments', 'player-apple',
  'player-lyrics-apple', 'player-queue-apple', 'player-comments-apple', 'player-menu-apple', 'player-sleep-apple', 'player-timer-apple',
  'player-apple-pink', 'player-apple-red', 'player-apple-peach', 'player-apple-white', 'player-apple-black', 'player-spotify',
  'player-lyrics-spotify', 'player-queue-spotify',
};

final shotScreens = <ShotScreen>[
  _notice('slow', 'load_slow'),
  _notice('offline', 'load_offline'),
  _notice('blocked', 'load_blocked'),
  _notice('skipped', 'load_skipped'),
  _notice('unplayable', 'load_unplayable'),
  _notice('broken', 'load_broken'),
  _notice('failed', 'load_failed'),
  ShotScreen('home', bigText: true, prepare: (b) {
    b.homeResult = homeData;
    fillLibrary(b);
  }, (t, b) => _state(t, b, const RoomSnapshot())),
  // The glow along the top in the colours of the song that is playing, and the small name of the page over it
  for (final scrolled in [false, true])
    ShotScreen('home-playing${scrolled ? '-scrolled' : ''}', prepare: (b) {
      b.homeResult = homeData;
      fillLibrary(b);
    }, (t, b) => withCovers(t, () async {
      await _playing(t, b);
      if (!scrolled) return;
      await t.dragFrom(t.getCenter(find.byType(CustomScrollView).first), const Offset(0, -150));
      await _settle(t);
    })),
  // Made for you: the mixes of two tastes, named after their artists, with the person's own lists between them
  ShotScreen('home-picks', prepare: (b) {
    b.homeResult = homeData;
    fillTastes(b);
  }, (t, b) => withCovers(t, () => _state(t, b, const RoomSnapshot()))),
  // The same, when the songs have no picture (no network yet, or files with none): the drawn colour and its sign
  ShotScreen('home-picks-bare', prepare: (b) {
    b.homeResult = homeData;
    fillTastes(b, covers: false);
  }, (t, b) => _state(t, b, const RoomSnapshot())),
  ShotScreen('home-in-room', prepare: (b) {
    b.homeResult = homeData;
    fillLibrary(b);
  }, (t, b) => _state(t, b, busyRoom())),
  ShotScreen('library', prepare: fillLibrary, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
  }),
  // Scrolled: New playlist and Edit stay at the top as live glass, the playlists pass under them
  ShotScreen('library-scrolled', prepare: (b) {
    fillLibrary(b);
    for (var i = 1; i <= 10; i++) {
      b.playlistNames[i] = 'Playlist $i';
      b.playlistSongs[i] = [tracks[i % tracks.length]];
    }
  }, (t, b) async {
    await withCovers(t, () async {
      await _state(t, b, const RoomSnapshot());
      await _tab(t, S.tabLibrary);
      final page = find.ancestor(of: find.byKey(const ValueKey('recap-row')), matching: find.byType(ListView));
      await t.drag(page, const Offset(0, -150));
      await _settle(t);
    });
  }),
  // Edit: which rows show at the top of the Library, and in what order
  ShotScreen('library-edit', prepare: fillLibrary, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
    await t.tap(find.byKey(const ValueKey('library-edit')));
    await _settle(t);
  }),
  ShotScreen('library-empty', (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
  }),
  ShotScreen('recap', prepare: fillRecap, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
    await t.tap(find.byKey(const ValueKey('recap-row')));
    await _settle(t);
    await t.drag(find.byKey(const ValueKey('recap-weeks4')), const Offset(-300, 0));
    await t.pump(const Duration(milliseconds: 700));
    await t.tap(find.byKey(const ValueKey('recap-all')));
    await _settle(t);
  }),
  // The page is longer than the window: the same page scrolled down to the charts, and to the end
  for (final (name, pixels) in [('recap-charts', 1000.0), ('recap-end', 6000.0)])
    ShotScreen(name, prepare: fillRecap, (t, b) async {
      await _state(t, b, const RoomSnapshot());
      await _tab(t, S.tabLibrary);
      await t.tap(find.byKey(const ValueKey('recap-row')));
      await _settle(t);
      await t.drag(find.byKey(const ValueKey('recap-weeks4')), const Offset(-300, 0));
      await t.pump(const Duration(milliseconds: 700));
      await t.tap(find.byKey(const ValueKey('recap-all')));
      await _settle(t);
      if (pixels > 2000) {
        // A long list is measured as it is built: a few drags, each as far as what is built allows
        for (var i = 0; i < 6; i++) {
          await t.drag(find.byType(ListView).last, const Offset(0, -1200));
          await _settle(t);
        }
      } else {
        // The charts shot ends with the Highlights heading a little over half way down: where a fixed distance leaves it depends on
        // the window and the language, and under the bar at the foot the audit reads it as low contrast
        final list = find.descendant(of: find.byType(RecapScreen), matching: find.byType(Scrollable)).first;
        await t.scrollUntilVisible(find.text(S.recapHighlights), 300, scrollable: list);
        Scrollable.ensureVisible(t.element(find.text(S.recapHighlights)), alignment: 0.55);
        await _settle(t);
      }
    }),
  // The age of the music when the year is known for part of the songs (it says how much it stands on), and for too few (a card says why)
  for (final (name, every) in [('recap-age-partial', 2), ('recap-age-waiting', 12)])
    ShotScreen(name, prepare: (b) => fillRecapSomeYears(b, every: every), (t, b) async {
      await _state(t, b, const RoomSnapshot());
      await _tab(t, S.tabLibrary);
      await t.tap(find.byKey(const ValueKey('recap-row')));
      await _settle(t);
      await t.drag(find.byKey(const ValueKey('recap-weeks4')), const Offset(-300, 0));
      await t.pump(const Duration(milliseconds: 700));
      await t.tap(find.byKey(const ValueKey('recap-all')));
      await _settle(t);
      final list = find.descendant(of: find.byType(RecapScreen), matching: find.byType(Scrollable)).first;
      // From the heading of the card above it, so that nothing of the page runs under the bar at the top
      await t.scrollUntilVisible(find.text(S.recapYou), 300, scrollable: list);
      Scrollable.ensureVisible(t.element(find.text(S.recapYou)), alignment: 0.34);
      await _settle(t);
    }),
  // Neither signed in nor syncing: the line that asks to sign in to keep the Recap, at the top of the page (the line that says the
  // numbers come from several devices is an ordinary notice, drawn in `recap-devices` with the page at its start). Not at text 2.0: the page is then longer than the window from its first
  // line and the audit reads the text that runs under the bar as low contrast (`recap_keep_test.dart` has the 2.0 case)
  ShotScreen(
    'recap-keep',
    signedIn: false,
    sync: _newShotSync,
    // A page that begins with a notice is longer than the first screen of the usual windows, and what runs under the bar at the foot
    // reads as low contrast to the audit: the phone windows are a little taller here
    windows: const [
      ShotSize('w360', 360, 920),
      ShotSize('w411', 411, 960),
      ShotSize('w393', 393, 1020, bottom: 34),
      ShotSize('w1280', 1280, 800, dpr: 1),
      ShotSize('w1440', 1440, 900, dpr: 1),
    ],
    prepare: (b) {
      fillRecap(b);
      final rows = b.recap;
      b.recap = RecapRows(days: rows.days, hours: rows.hours, backfill: rows.backfill, rooms: rows.rooms, tracks: rows.tracks, exactSince: rows.exactSince, devices: 1);
    },
    (t, b) async {
      await _state(t, b, const RoomSnapshot());
      await _tab(t, S.tabLibrary);
      await t.tap(find.byKey(const ValueKey('recap-row')));
      await _settle(t);
      await t.drag(find.byKey(const ValueKey('recap-weeks4')), const Offset(-300, 0));
      await t.pump(const Duration(milliseconds: 700));
      await t.tap(find.byKey(const ValueKey('recap-all')));
      await _settle(t);
    },
  ),
  // Signed in and syncing, with the statistics of three devices: the notice that says so, under the ones every page has
  ShotScreen(
    'recap-devices',
    prepare: (b) {
      fillRecap(b);
      final rows = b.recap;
      b.recap = RecapRows(days: rows.days, hours: rows.hours, backfill: rows.backfill, rooms: rows.rooms, tracks: rows.tracks, exactSince: rows.exactSince, devices: 3);
    },
    (t, b) async {
      await _state(t, b, const RoomSnapshot());
      await _tab(t, S.tabLibrary);
      await t.tap(find.byKey(const ValueKey('recap-row')));
      await _settle(t);
      await t.drag(find.byKey(const ValueKey('recap-weeks4')), const Offset(-300, 0));
      await t.pump(const Duration(milliseconds: 700));
      await t.tap(find.byKey(const ValueKey('recap-all')));
      await _settle(t);
    },
  ),
  // 2026 beside 2025: the line under the total, at the head of the page
  ShotScreen(
    'recap-vs',
    prepare: fillRecapTwoYears,
    // The page begins with one more line, so that the heading at the foot of the first screen would run under the bar: the phone windows
    // are a little taller (as for `recap-keep`)
    windows: const [
      ShotSize('w360', 360, 920),
      ShotSize('w411', 411, 960),
      ShotSize('w393', 393, 1020, bottom: 34),
      ShotSize('w1280', 1280, 800, dpr: 1),
      ShotSize('w1440', 1440, 900, dpr: 1),
    ],
    (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
    await t.tap(find.byKey(const ValueKey('recap-row')));
    await _settle(t);
    await t.drag(find.byKey(const ValueKey('recap-weeks4')), const Offset(-300, 0));
    await t.pump(const Duration(milliseconds: 700));
    await t.tap(find.byKey(const ValueKey('recap-choose')));
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('recap-year-2026')));
    await _settle(t);
  },
  ),
  // The Time Machine at the foot of the page (no time with others in this data, so that it ends the page)
  ShotScreen('recap-time-machine', prepare: fillRecapTwoYears, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
    await t.tap(find.byKey(const ValueKey('recap-row')));
    await _settle(t);
    await t.drag(find.byKey(const ValueKey('recap-weeks4')), const Offset(-300, 0));
    await t.pump(const Duration(milliseconds: 700));
    await t.tap(find.byKey(const ValueKey('recap-choose')));
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('recap-year-2026')));
    await _settle(t);
    for (var i = 0; i < 6; i++) {
      await t.drag(find.byType(ListView).last, const Offset(0, -1200));
      await _settle(t);
    }
  }),
  // All the time with two years in it: a bar for each year
  ShotScreen('recap-years', prepare: fillRecapTwoYears, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
    await t.tap(find.byKey(const ValueKey('recap-row')));
    await _settle(t);
    await t.drag(find.byKey(const ValueKey('recap-weeks4')), const Offset(-300, 0));
    await t.pump(const Duration(milliseconds: 700));
    await t.tap(find.byKey(const ValueKey('recap-all')));
    await _settle(t);
    final list = find.descendant(of: find.byType(RecapScreen), matching: find.byType(Scrollable)).first;
    await t.scrollUntilVisible(find.text(S.recapYears), 300, scrollable: list);
    Scrollable.ensureVisible(t.element(find.text(S.recapYears)), alignment: 0.2);
    await _settle(t);
  }),
  // In a room: the line that puts the Recap of the year in the chat, and opens the Recap of the friends who did
  ShotScreen('recap-party-add', prepare: fillRecapTwoYears, (t, b) async {
    final room = quietRoom();
    await _state(t, b, room);
    b.emit(ChatEvent(room: room.room!, messages: recapChat(mine: false), replace: true));
    await _settle(t);
    await _tab(t, S.tabLibrary);
    await t.tap(find.byKey(const ValueKey('recap-row')));
    await _settle(t);
    await t.drag(find.byKey(const ValueKey('recap-weeks4')), const Offset(-300, 0));
    await t.pump(const Duration(milliseconds: 700));
    await t.tap(find.byKey(const ValueKey('recap-choose')));
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('recap-year-2026')));
    await _settle(t);
    // To the end of the page, where the line of the room is (this data has no time with others, so that it ends the page)
    for (var i = 0; i < 6; i++) {
      await t.drag(find.byType(ListView).last, const Offset(0, -1200));
      await _settle(t);
    }
  }),
  // The cards of two friends and of this person in the chat
  ShotScreen('chat-recap-card', listen: true, (t, b) async {
    final room = busyRoom();
    await _state(t, b, room);
    b.emit(ChatEvent(room: room.room!, messages: [recapChat().first, recapChat().last], replace: true));
    await _settle(t);
    showChatSheet(_shell(t));
    await _settle(t);
  }),
  // The Recap of the room: three friends side by side
  ShotScreen('recap-party', listen: true, (t, b) async {
    final room = busyRoom();
    await _state(t, b, room);
    b.emit(ChatEvent(room: room.room!, messages: recapChat(), replace: true));
    await _settle(t);
    openRecapParty(_shell(t), fromChat: true).ignore();
    await _settle(t);
  }),
  // The end of the page, where listening with others is told
  ShotScreen('recap-together', prepare: fillRecap, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
    await t.tap(find.byKey(const ValueKey('recap-row')));
    await _settle(t);
    await t.drag(find.byKey(const ValueKey('recap-weeks4')), const Offset(-300, 0));
    await t.pump(const Duration(milliseconds: 700));
    await t.tap(find.byKey(const ValueKey('recap-all')));
    await _settle(t);
    for (var i = 0; i < 6; i++) {
      await t.drag(find.byType(ListView).last, const Offset(0, -1200));
      await _settle(t);
    }
  }),
  // What is known of the songs and artists: the albums, and under them the genres and the passport
  for (final (name, heading) in [('recap-albums', 0), ('recap-genres', 1)])
    ShotScreen(name, prepare: fillRecap, info: shotRecapInfo, (t, b) async {
      await _state(t, b, const RoomSnapshot());
      await _tab(t, S.tabLibrary);
      await t.tap(find.byKey(const ValueKey('recap-row')));
      await _settle(t);
      await t.drag(find.byKey(const ValueKey('recap-weeks4')), const Offset(-300, 0));
      await t.pump(const Duration(milliseconds: 700));
      await t.tap(find.byKey(const ValueKey('recap-all')));
      await _settle(t);
      final list = find.descendant(of: find.byType(RecapScreen), matching: find.byType(Scrollable)).first;
      final target = find.textContaining(heading == 0 ? S.recapTopAlbums : S.recapGenres);
      await t.scrollUntilVisible(target, 300, scrollable: list);
      Scrollable.ensureVisible(t.element(target), alignment: 0.15);
      await _settle(t);
    }),
  // Listening brought in from ListenBrainz: its years on the page of all the time, the screen that brings it in, and one year of it
  // No time with others in this data, so that the page ends with the years brought in
  ShotScreen('recap-import', imported: true, prepare: (b) {
    fillRecap(b);
    final rows = b.recap;
    b.recap = RecapRows(days: rows.days, hours: rows.hours, backfill: rows.backfill, tracks: rows.tracks, exactSince: rows.exactSince);
  }, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
    await t.tap(find.byKey(const ValueKey('recap-row')));
    await _settle(t);
    await t.drag(find.byKey(const ValueKey('recap-weeks4')), const Offset(-300, 0));
    await t.pump(const Duration(milliseconds: 700));
    await t.tap(find.byKey(const ValueKey('recap-all')));
    await _settle(t);
    // To the end of the page, where the years brought in are
    for (var i = 0; i < 9; i++) {
      await t.drag(find.byType(ListView).last, const Offset(0, -1200));
      await _settle(t);
    }
    // The page grows a little as what was brought in is read: once more to the end, so that nothing is left half way
    await t.drag(find.byType(ListView).last, const Offset(0, -1200));
    await _settle(t);
    await t.pump(const Duration(milliseconds: 500));
  }),
  ShotScreen('recap-import-screen', prepare: fillRecap, imported: true, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
    await t.tap(find.byKey(const ValueKey('recap-row')));
    await _settle(t);
    await t.drag(find.byKey(const ValueKey('recap-weeks4')), const Offset(-300, 0));
    await t.pump(const Duration(milliseconds: 700));
    await t.tap(find.byKey(const ValueKey('recap-all')));
    await _settle(t);
    final list = find.descendant(of: find.byType(RecapScreen), matching: find.byType(Scrollable)).first;
    await t.scrollUntilVisible(find.byKey(const ValueKey('recap-import-open')), 300, scrollable: list);
    Scrollable.ensureVisible(t.element(find.byKey(const ValueKey('recap-import-open'))), alignment: 0.3);
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('recap-import-open')));
    await _settle(t);
  }),
  ShotScreen('recap-imported-year', prepare: fillRecap, imported: true, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
    await t.tap(find.byKey(const ValueKey('recap-row')));
    await _settle(t);
    await t.drag(find.byKey(const ValueKey('recap-weeks4')), const Offset(-300, 0));
    await t.pump(const Duration(milliseconds: 700));
    await t.tap(find.byKey(const ValueKey('recap-all')));
    await _settle(t);
    final list = find.descendant(of: find.byType(RecapScreen), matching: find.byType(Scrollable)).first;
    await t.scrollUntilVisible(find.byKey(const ValueKey('recap-imported-2024')), 300, scrollable: list);
    Scrollable.ensureVisible(t.element(find.byKey(const ValueKey('recap-imported-2024'))), alignment: 0.3);
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('recap-imported-2024')));
    await _settle(t);
  }),
  ShotScreen('recap-empty', (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
    await t.tap(find.byKey(const ValueKey('recap-row')));
    await _settle(t);
  }),
  ShotScreen('recap-top', prepare: fillRecap, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
    await t.tap(find.byKey(const ValueKey('recap-top-row')));
    await _settle(t);
  }),
  // Little else on the page, so that nothing of it runs under the bar at the foot of a small window
  ShotScreen('home-recap-card', prepare: fillRecap, (t, b) async {
    recapCardNow = () => DateTime(2026, 12, 5);
    addTearDown(() => recapCardNow = DateTime.now);
    await _state(t, b, const RoomSnapshot());
  }),
  // The cards of the Story, still
  ShotScreen('story-intro', prepare: fillRecap, (t, b) => _storyAt(t, b, find.text(S.storyIntroBody))),
  ShotScreen('story-guess', prepare: fillRecap, (t, b) => _storyAt(t, b, find.byKey(const ValueKey('story-option-0')))),
  ShotScreen('story-guess-answered', prepare: fillRecap, (t, b) async {
    await _storyAt(t, b, find.byKey(const ValueKey('story-option-0')), then: () async {
      await t.tap(find.byKey(const ValueKey('story-option-1')));
    });
  }),
  ShotScreen('story-top-song', prepare: fillRecap, (t, b) => _storyAt(t, b, find.text(S.storyTopSongKicker))),
  ShotScreen('story-top-songs', prepare: fillRecap, (t, b) => _storyAt(t, b, find.text(S.storyTopSongsTitle))),
  ShotScreen('story-scratch', prepare: fillRecap, (t, b) => _storyAt(t, b, find.byKey(const ValueKey('story-scratch')))),
  ShotScreen('story-artist', prepare: fillRecap, (t, b) async {
    await _storyAt(t, b, find.byKey(const ValueKey('story-scratch')), then: () async {
      await t.tap(find.byKey(const ValueKey('story-reveal')));
    });
  }),
  ShotScreen('story-top-artists', prepare: fillRecap, (t, b) => _storyAt(t, b, find.text(S.storyTopArtistsTitle))),
  ShotScreen('story-albums', prepare: fillRecap, info: shotRecapInfo, (t, b) => _storyAt(t, b, find.text(S.storyTopAlbumsTitle))),
  ShotScreen('story-genres', prepare: fillRecap, info: shotRecapInfo, (t, b) => _storyAt(t, b, find.text(S.storyGenresTitle))),
  ShotScreen('story-passport', prepare: fillRecap, info: shotRecapInfo, (t, b) => _storyAt(t, b, find.text(S.storyPassportTitle))),
  ShotScreen('story-minutes', prepare: fillRecap, (t, b) => _storyAt(t, b, find.text(S.storyMinutesKicker))),
  ShotScreen('story-months', prepare: fillRecap, (t, b) => _storyAt(t, b, find.text(S.storyMonthsKicker))),
  ShotScreen('story-hours', prepare: fillRecap, (t, b) => _storyAt(t, b, find.text(S.storyHoursKicker))),
  ShotScreen('story-habits', prepare: fillRecap, (t, b) => _storyAt(t, b, find.text(S.storyHabitsKicker))),
  ShotScreen('story-together', prepare: fillRecap, (t, b) => _storyAt(t, b, find.text(S.storyTogetherKicker))),
  ShotScreen('story-age', prepare: fillRecap, (t, b) => _storyAt(t, b, find.text(S.recapAge))),
  ShotScreen('story-personality', prepare: fillRecap, (t, b) => _storyAt(t, b, find.text(S.recapYou))),
  ShotScreen('story-summary', prepare: fillRecap, (t, b) => _storyAt(t, b, find.text(S.storySummaryKicker))),
  ShotScreen('story-end', prepare: fillRecap, (t, b) => _storyAt(t, b, find.byKey(const ValueKey('story-play-top')))),
  ShotScreen('share-summary', prepare: fillRecapWithCovers, (t, b) => _openShare(t, b)),
  ShotScreen('share-artist', prepare: fillRecapWithCovers, (t, b) => _openShare(t, b, kind: 'artist')),
  ShotScreen('share-receipt', prepare: fillRecapWithCovers, (t, b) => _openShare(t, b, kind: 'receipt')),
  ShotScreen('share-poster', prepare: fillRecapWithCovers, (t, b) => _openShare(t, b, kind: 'poster')),
  ShotScreen('share-quiz', prepare: fillRecapWithCovers, (t, b) => _openShare(t, b, kind: 'quiz')),
  ShotScreen('share-quiz-answer', prepare: fillRecapWithCovers, (t, b) async {
    await _openShare(t, b, kind: 'quiz', then: () async {
      await t.ensureVisible(find.text(S.shareQuizAnswer));
      await t.tap(find.text(S.shareQuizAnswer));
      // Scrolled to the button, and back: the top of the sheet is part of the picture
      await t.drag(find.byKey(const ValueKey('share-do')), const Offset(0, 400), warnIfMissed: false);
    });
  }),
  ShotScreen('share-square', prepare: fillRecapWithCovers, (t, b) async {
    await _openShare(t, b, kind: 'receipt', then: () async {
      await t.ensureVisible(find.text(S.shareShapeSquare));
      await t.tap(find.text(S.shareShapeSquare));
    });
  }),
  ShotScreen('share-video', prepare: fillRecapWithCovers, (t, b) async {
    await _openShare(t, b, then: () async {
      await t.ensureVisible(find.byKey(const ValueKey('share-kind-video')));
      await t.tap(find.byKey(const ValueKey('share-kind-video')));
    });
  }),
  ShotScreen('share-no-covers', prepare: fillRecap, (t, b) => _openShare(t, b)),
  ShotScreen('share-card-first', prepare: fillRecapWithCovers, (t, b) => _storyShare(t, b, find.text(S.storyFirstKicker))),
  ShotScreen('share-card-hours', prepare: fillRecapWithCovers, (t, b) => _storyShare(t, b, find.text(S.storyHoursKicker))),
  ShotScreen('share-card-habits', prepare: fillRecapWithCovers, (t, b) => _storyShare(t, b, find.text(S.storyHabitsKicker))),
  ShotScreen('share-card-together', prepare: fillRecapWithCovers, (t, b) => _storyShare(t, b, find.text(S.storyTogetherKicker))),
  ShotScreen('share-card-together-names', prepare: fillRecapWithCovers, (t, b) async {
    await _storyShare(t, b, find.text(S.storyTogetherKicker));
    await t.ensureVisible(find.byKey(const ValueKey('share-others')));
    await t.tap(find.byKey(const ValueKey('share-others')));
    await _settle(t);
    // The sheet was scrolled to reach the switch: back to the top, so that its chips are whole
    await t.drag(find.byKey(const ValueKey('share-do')), const Offset(0, 400), warnIfMissed: false);
    await _settle(t);
  }),
  ShotScreen('liked', prepare: fillLibrary, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
    await _tab(t, S.likedSongs);
  }),
  // Songs being picked for a playlist: two of them, none yet, and in each kind of list that has it
  ShotScreen('select-liked', prepare: fillLibrary, (t, b) async {
    await _likedPage(t, b);
    await _pick(t, 2);
  }),
  ShotScreen('select-none', prepare: fillLibrary, (t, b) async {
    await _likedPage(t, b);
    await _pick(t, 0);
  }),
  ShotScreen('select-sheet', prepare: fillLibrary, (t, b) async {
    await _likedPage(t, b);
    await _pick(t, 2);
    await t.tap(find.byKey(const ValueKey('select-add')));
    await _settle(t);
  }),
  ShotScreen('select-playlist', listen: true, prepare: (b) {
    b.playlistNames[1] = 'Road trip';
    b.playlistSongs[1] = [...tracks.take(3)];
  }, (t, b) async {
    await _playing(t, b);
    await _tab(t, S.tabLibrary);
    if (t.view.physicalSize.width / t.view.devicePixelRatio < 600) {
      // By its cover: with large text the name is under the mini player
      await t.tapAt(t.getTopLeft(find.text('Road trip').last) + const Offset(40, -40));
      await _settle(t);
    } else {
      await _tab(t, 'Road trip');
    }
    await _pick(t, 2);
  }),
  ShotScreen('select-album', prepare: (b) => b.collectionResult = albumPage, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    openCollection(_shell(t), id: albumPage.id, title: albumPage.title);
    await _settle(t);
    await _pick(t, 2);
  }),
  ShotScreen('select-search', prepare: (b) => b.searchPageResult = searchData, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _search(t, 'sơn tùng');
    await _menuOf(t, find.byType(TrackMenu).first, 'select');
  }),
  ShotScreen('select-listen', prepare: fillLibrary, listen: true, (t, b) async {
    b.emit(StateEvent(sampleRoom(local: true, songs: 4)));
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('queue-select')));
    await _settle(t);
    await _pickRows(t, 2);
  }),
  ShotScreen('select-room', listen: true, (t, b) async {
    await _playing(t, b);
    await t.tap(find.byKey(const ValueKey('queue-select')));
    await _settle(t);
    await _pickRows(t, 2);
  }),
  for (final style in PlayerStyle.values)
    ShotScreen('select-queue-${style.name}', style: style, listen: true, (t, b) async {
      await _state(t, b, splitQueue());
      await _openPlayer(t);
      await _openPanel(t, S.upNext);
      await t.tap(find.descendant(of: find.byType(UpNextView), matching: find.byKey(const ValueKey('queue-select'))));
      await _settle(t);
      await _pickRows(t, 2, inside: find.byType(UpNextView));
    }),
  ShotScreen('liked-empty', (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
    await _tab(t, S.likedSongs);
  }),
  ShotScreen('recent', prepare: fillLibrary, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
    await _tab(t, S.recentlyPlayed);
  }),
  ShotScreen('listen', prepare: fillLibrary, listen: true, (t, b) async {
    b.emit(StateEvent(sampleRoom(local: true, songs: 4)));
    await _settle(t);
  }),
  ShotScreen('room', bigText: true, listen: true, (t, b) => _playing(t, b)),
  ShotScreen('room-played', listen: true, (t, b) async {
    await _state(t, b, busyRoom(index: 3));
    b.emit(const PositionEvent(PlayerPosition(playing: true, positionMs: 64000, durationMs: 295000)));
    await _settle(t);
  }),
  ShotScreen('room-offline', listen: true, (t, b) => _state(t, b, busyRoom(link: Link.closed))),
  ShotScreen('chat-empty', listen: true, (t, b) async {
    await _state(t, b, busyRoom());
    showChatSheet(_shell(t));
    await _settle(t);
  }),
  // A long chat scrolled back a little, so bubbles pass under the floating input row and the fade behind it
  ShotScreen('chat-long', listen: true, (t, b) async {
    await _chat(t, b, busyRoom());
    await t.drag(_chatList(), const Offset(0, 90));
    await _settle(t);
  }),
  // Answering a message: the banner above the input row, over the messages
  ShotScreen('chat-reply', listen: true, (t, b) async {
    await _chat(t, b, busyRoom());
    await t.drag(find.text(shotChat()[shotChat().length - 2].text), const Offset(120, 0));
    await _settle(t);
  }),
  // A room with a theme behind the chat: the fade of the dock takes the colours of the theme, not of the app
  ShotScreen('chat-theme', listen: true, (t, b) async {
    await _chat(t, b, busyRoom(theme: 'c-1e88e5-d81b60'));
    await t.drag(_chatList(), const Offset(0, 90));
    await _settle(t);
  }),
  ShotScreen('reactions', listen: true, (t, b) async {
    await _playing(t, b);
    showReactionPicker(_shell(t), AppScope.roomOf(_shell(t)));
    await _settle(t);
  }),
  // The sheet a person who followed an invitation is given, and the one the invitation is sent from
  ShotScreen('room-invited', bigText: true, prepare: (b) => b.profileValue = const Profile(), (t, b) async {
    await _state(t, b, const RoomSnapshot());
    b.emit(const InviteEvent('F6RHFP'));
    await _settle(t);
  }),
  ShotScreen('room-invite', bigText: true, prepare: (b) {
    b.profileValue = const Profile(name: 'Anna', server: 'https://sapoche.example');
    b.setupLinkValue = 'sapoche://setup?server=https%3A%2F%2Fsapoche.example&key=example';
  }, (t, b) async {
    await _state(t, b, sampleRoom(songs: 0, phase: 'idle'));
    showRoomSheet(t.element(find.byType(HomeShell)));
    await _settle(t);
  }),
  ShotScreen('room-empty', (t, b) => _state(t, b, sampleRoom(songs: 0, phase: 'idle'))),
  ShotScreen('search', bigText: true, prepare: (b) => b.searchPageResult = searchData, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _search(t, 'sơn tùng');
  }),
  // Rows of every kind in one list, none of the songs with an album: they run as wide as the rows of an album or a podcast
  ShotScreen(
    'search-mixed',
    prepare: (b) => b.searchPageResult = const SearchResults(
      items: [
        SearchItem(
          kind: 'episode',
          id: 'ep000000001',
          title: 'Shocking! Wedding night, ugly wife turn into beautiful empress: beggar to queen in one episode of the long drama',
          subtitle: 'Episode · Aug 13 · ShuiDing',
          track: MusicTrack(videoId: 'ep000000001', title: 'Shocking! Wedding night, ugly wife turn into beautiful empress: beggar to queen in one episode of the long drama', artist: 'ShuiDing', durMs: 0),
        ),
        SearchItem(kind: 'podcast', id: 'MPSPpod1', title: 'Mục Thần Ký', subtitle: 'Podcast · Lát Radio'),
        SearchItem(kind: 'podcast', id: 'MPSPpod2', title: '[Đang ra]: Tại Fairy Tail Lại Bắt Đầu Lại Từ Đầu Sinh Hoạt - Đồng Nhân', subtitle: 'Podcast · Thích Nghe Truyện'),
        SearchItem(
          kind: 'song',
          id: 'song0000001',
          title: 'Lạnh Lẽo - Nhạc Phim Trung Hoa Bất Hủ | Tam Sinh Tam Thế',
          subtitle: 'Song · Sáo Trúc Hoàng Anh · 838K plays',
          track: MusicTrack(videoId: 'song0000001', title: 'Lạnh Lẽo - Nhạc Phim Trung Hoa Bất Hủ | Tam Sinh Tam Thế', artist: 'Sáo Trúc Hoàng Anh', durMs: 276000, isSong: true),
        ),
        SearchItem(
          kind: 'song',
          id: 'song0000002',
          title: 'Đôi Mắt Của Trái Tim',
          subtitle: 'Song · PHAM HUU TAM · 158 plays',
          track: MusicTrack(videoId: 'song0000002', title: 'Đôi Mắt Của Trái Tim', artist: 'PHAM HUU TAM', durMs: 243000, isSong: true),
        ),
        SearchItem(kind: 'album', id: 'MPREb_x', title: 'Chúng Ta Của Hiện Tại', subtitle: 'Album · Sơn Tùng M-TP · 2020'),
      ],
    ),
    (t, b) async {
      await _state(t, b, const RoomSnapshot());
      await _search(t, 'ost tam sinh tam the');
    },
  ),
  // Nothing typed: the songs of "For you"
  ShotScreen('search-idle', prepare: (b) => b..forYouSongs = [...tracks]..homeResult = homeData, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    // What was searched for lately runs the width of the page; the songs under it are as wide
    for (final term in ['khong phai dang vua dau', 'j97', 'hoa co lau h2k', 'the fat rat']) {
      AppScope.of(_shell(t)).searches.add(term);
    }
    final button = find.byTooltip(S.tabSearch);
    await t.tap(button.evaluate().isNotEmpty ? button : find.text(S.tabSearch).first);
    await _settle(t);
  }),
  // The library searched on the phone: the field is up where the title was, with the cross and the two places
  ShotScreen('search-library', prepare: fillLibrary, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    final button = find.byTooltip(S.tabSearch);
    await t.tap(button.evaluate().isNotEmpty ? button : find.text(S.tabSearch).first);
    await _settle(t);
    await t.tap(find.byType(TextField).first);
    await _settle(t);
    await t.tap(find.descendant(of: find.byKey(const ValueKey('search-scope')), matching: find.text(S.tabLibrary)));
    await _settle(t);
    await t.enterText(find.byType(TextField).first, 'son tung');
    await _settle(t);
  }),
  ShotScreen('search-none', prepare: (b) => b.searchPageResult = const SearchResults(), (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _search(t, 'zzzz');
  }),
  ShotScreen('player-comments-off', listen: true, comments: shotCommentsOff, (t, b) async {
    await _playing(t, b);
    await _openPlayer(t);
    await _fromMore(t, S.comments);
  }),
  ShotScreen('player-comments-failed', listen: true, comments: shotCommentsFail, (t, b) async {
    await _playing(t, b);
    await _openPlayer(t);
    await _fromMore(t, S.comments);
  }),
  ShotScreen('player-queue-groups', listen: true, (t, b) async {
    await _state(t, b, splitQueue());
    b.emit(const PositionEvent(PlayerPosition(playing: true, positionMs: 64000, durationMs: 305000)));
    await _settle(t);
    await _openPlayer(t);
    await _openPanel(t, S.upNext);
  }),
  // The songs autoplay lined up, each with its reason, its "…" and its grip
  ShotScreen('player-queue-autoplay', listen: true, (t, b) async {
    b.nextAutoplayContext = AutoplayContextInfo(
      region: 'vi',
      reasons: {tracks[2].videoId: 'new', tracks[3].videoId: 'fond|Adele'},
    );
    final base = sampleRoom(local: true, songs: 1);
    await _state(
      t,
      b,
      RoomSnapshot(
        you: base.you,
        phase: 'playing',
        queue: [
          ...base.queue,
          for (final (i, s) in tracks.indexed)
            QueueEntry(id: 'auto$i', videoId: s.videoId, title: s.title, artist: s.artist, thumb: s.thumb, durMs: s.durMs, addedBy: base.you ?? '', explicit: s.explicit, auto: true),
        ],
      ),
    );
    b.emit(const PositionEvent(PlayerPosition(playing: true, positionMs: 64000, durationMs: 200000)));
    await _settle(t);
    await _openPlayer(t);
    await _openPanel(t, S.upNext);
  }),
  // One of them held: the row lifted beside its menu, on the ground of the player and not of the app
  ShotScreen('player-queue-held', listen: true, (t, b) async {
    b.nextAutoplayContext = AutoplayContextInfo(
      region: 'vi',
      reasons: {tracks[2].videoId: 'new', tracks[3].videoId: 'fond|Adele'},
    );
    final base = sampleRoom(local: true, songs: 1);
    await _state(
      t,
      b,
      RoomSnapshot(
        you: base.you,
        phase: 'playing',
        queue: [
          ...base.queue,
          for (final (i, s) in tracks.indexed)
            QueueEntry(id: 'auto$i', videoId: s.videoId, title: s.title, artist: s.artist, thumb: s.thumb, durMs: s.durMs, addedBy: base.you ?? '', explicit: s.explicit, auto: true),
        ],
      ),
    );
    b.emit(const PositionEvent(PlayerPosition(playing: true, positionMs: 64000, durationMs: 200000)));
    await _settle(t);
    await _openPlayer(t);
    await _openPanel(t, S.upNext);
    await t.longPress(find.text(tracks[1].title).hitTestable().last);
    await _settle(t);
  }),
  ShotScreen('player-land-queue-groups', windows: shotLandscape, listen: true, (t, b) async {
    await _state(t, b, splitQueue());
    b.emit(const PositionEvent(PlayerPosition(playing: true, positionMs: 64000, durationMs: 305000)));
    await _settle(t);
    await _openPlayer(t);
    await _openPanel(t, S.upNext);
  }),
  ShotScreen('player-queue-empty', listen: true, prepare: (b) => b.radioResult = SongRadio(tracks: tracks.sublist(1)), (t, b) async {
    await _state(t, b, sampleRoom(local: true, songs: 1));
    b.emit(const PositionEvent(PlayerPosition(playing: true, positionMs: 4000, durationMs: 200000)));
    await _settle(t);
    await _openPlayer(t);
    await t.tap(find.byTooltip(S.upNext));
    await _settle(t);
  }),
  ShotScreen('track-menu', prepare: fillLibrary, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
    await _tab(t, S.likedSongs);
    await t.tap(find.byIcon(CupertinoIcons.ellipsis).first);
    await _settle(t);
  }),
  ShotScreen('collection-menu', prepare: fillLibrary, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
    await _tab(t, S.likedSongs);
    await t.tap(find.byTooltip(S.showMore).last);
    await _settle(t);
  }),
  ShotScreen(
    'playlist-empty',
    prepare: (b) {
      b.playlistNames[1] = 'Road trip';
      b.playlistSongs[1] = [];
    },
    (t, b) async {
      await _state(t, b, const RoomSnapshot());
      await _tab(t, S.tabLibrary);
      await _tab(t, 'Road trip');
    },
  ),
  // A playlist kept on the phone: the round button beside Play off, on its way, all there, and the question to stop it
  for (final (name, kept, done) in const [('off', false, 0), ('coming', true, 2), ('done', true, 5)])
    ShotScreen('playlist-offline-$name', prepare: (b) => _keptPlaylist(b, kept: kept, done: done), (t, b) async {
      await _state(t, b, const RoomSnapshot());
      await _tab(t, S.tabLibrary);
      await _tab(t, 'Road trip');
    }),
  // The pages of a tablet on its side with a song playing: a playlist, with Play and its round buttons over the player bar
  ShotScreen('playlist-wide', windows: shotWidePages, listen: true, prepare: (b) => _keptPlaylist(b, kept: true, done: 2), (t, b) async {
    await _playing(t, b);
    await _tab(t, S.tabLibrary);
    await _tab(t, 'Road trip');
  }),
  ShotScreen('playlist-offline-stop', prepare: (b) => _keptPlaylist(b, kept: true, done: 5), (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
    await _tab(t, 'Road trip');
    await t.tap(find.byTooltip(S.downloadedSongs));
    await _settle(t);
  }),
  ShotScreen('library-offline', prepare: (b) {
    fillLibrary(b);
    _keptPlaylist(b, kept: true, done: 5);
    b.folderNames[1] = 'Trips';
    b.offlineFolders.add(1);
    b.playlistNames[2] = 'Evening';
    b.playlistSongs[2] = [...tracks.take(2)];
    b.playlistFolders[2] = 1;
  }, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
  }),
  ShotScreen('downloaded-empty', (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
    await _tab(t, S.downloadedSongs);
  }),
  // The page of the downloaded songs with something to say above them: a run in hand, songs that did not get downloaded
  ShotScreen('downloaded-run', prepare: _someDownloads, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
    await _tab(t, S.downloadedSongs);
    b.emit(DownloadsEvent(DownloadBatch(active: tracks[2].videoId, done: 2, total: 4)));
    await _settle(t);
  }),
  ShotScreen('downloaded-stuck', prepare: _someDownloads, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
    await _tab(t, S.downloadedSongs);
    b.emit(const DownloadsEvent(DownloadBatch(done: 2, total: 4)));
    await _settle(t);
  }),
  ShotScreen('downloaded-stuck-open', prepare: _someDownloads, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _tab(t, S.tabLibrary);
    await _tab(t, S.downloadedSongs);
    b.emit(const DownloadsEvent(DownloadBatch(done: 2, total: 4)));
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('stuck-header')));
    await _settle(t);
  }),
  ShotScreen(
    'downloaded-only-stuck',
    prepare: (b) => b.downloadList.add(DownloadEntry(track: tracks[0], state: DownloadState.failed)),
    (t, b) async {
      await _state(t, b, const RoomSnapshot());
      await _tab(t, S.tabLibrary);
      await _tab(t, S.downloadedSongs);
      b.emit(const DownloadsEvent(DownloadBatch(failed: 1, total: 1)));
      await _settle(t);
    },
  ),
  ShotScreen('album', prepare: (b) => b.collectionResult = albumPage, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    openCollection(_shell(t), id: albumPage.id, title: albumPage.title);
    await _settle(t);
  }),
  ShotScreen('artist', prepare: (b) {
    b.artistResult = artistPage;
    b.collectionResult = const CollectionPage(id: 'OLAKtop', title: 'Top songs', tracks: tracks);
  }, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    openArtist(_shell(t), artistPage.id);
    await _settle(t);
  }),
  ShotScreen('artist-new-release', prepare: (b) {
    b.artistResult = const ArtistPage(
      id: 'UCsontung',
      name: 'Sơn Tùng M-TP',
      subscribers: '9.2M subscribers',
      topSongs: tracks,
      singles: [
        Release(id: 'MPREb_new', title: 'Đừng Làm Trái Tim Anh Đau', subtitle: 'Single · 2026'),
      ],
      albums: [
        Release(id: 'MPREb_hientai', title: 'Chúng Ta Của Hiện Tại', subtitle: 'Album · 2020'),
      ],
      similar: [
        ArtistCard(id: 'UCanna', name: 'Anna Lee'),
        ArtistCard(id: 'UCbinh', name: 'Binh'),
      ],
    );
  }, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    openArtist(_shell(t), 'UCsontung');
    await _settle(t);
  }),
  // The account: the menu behind the avatar and the card at the top of Settings, as a guest and signed in
  for (final signedIn in [false, true]) ...[
    ShotScreen('account-menu-${signedIn ? 'in' : 'guest'}', signedIn: signedIn, (t, b) async {
      await _state(t, b, const RoomSnapshot());
      await t.tap(_named(S.tabHome));
      await _settle(t);
      await t.tap(find.byKey(const ValueKey('account-button')).first);
      await _settle(t);
    }),
    ShotScreen('settings-account-${signedIn ? 'in' : 'guest'}', signedIn: signedIn, bigText: true, (t, b) async {
      await _state(t, b, const RoomSnapshot());
      await t.tap(_named(S.tabHome));
      await _settle(t);
      await _openSettings(t);
    }),
  ],
  // A tablet upright (a rail, with the account at its foot) and a phone on its side (a rail of icons)
  for (final signedIn in [false, true])
    ShotScreen(
      'account-menu-rail-${signedIn ? 'in' : 'guest'}',
      signedIn: signedIn,
      windows: const [ShotSize('t800', 800, 1280), ShotSize('l732', 732, 360)],
      (t, b) async {
        await _state(t, b, const RoomSnapshot());
        await t.tap(find.byKey(const ValueKey('account-button')).first);
        await _settle(t);
      },
    ),
  ShotScreen('home-account-in', signedIn: true, bigText: true, prepare: (b) {
    b.homeResult = homeData;
    fillLibrary(b);
  }, (t, b) => _state(t, b, const RoomSnapshot())),
  ShotScreen('home-account-guest', signedIn: false, bigText: true, prepare: (b) {
    b.homeResult = homeData;
    fillLibrary(b);
  }, (t, b) => _state(t, b, const RoomSnapshot())),
  ShotScreen('pairing-code', signedIn: false, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await t.tap(_named(S.tabHome));
    await _settle(t);
    await _openSettings(t);
    await t.tap(find.byKey(const ValueKey('account-pair-from-device')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
  }),
  ShotScreen('pairing-code-tv', signedIn: false, tv: true, windows: shotTv, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await t.tap(find.byIcon(CupertinoIcons.gear).first);
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('account-pair')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
  }),
  ShotScreen('pair-other', signedIn: true, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await t.tap(_named(S.tabHome));
    await _settle(t);
    await _openSettings(t);
    await t.tap(find.byKey(const ValueKey('settings-account')));
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('account-pair-other')));
    await _settle(t);
  }),
  ShotScreen('account-privacy', signedIn: true, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await t.tap(_named(S.tabHome));
    await _settle(t);
    await _openSettings(t);
    await t.tap(find.byKey(const ValueKey('settings-account')));
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('account-privacy-extra')));
    await _settle(t);
  }),
  ShotScreen('account-sign-out-all', signedIn: true, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await t.tap(_named(S.tabHome));
    await _settle(t);
    await _openSettings(t);
    await t.tap(find.byKey(const ValueKey('settings-account')));
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('account-sign-out-all')));
    await _settle(t);
  }),
  ShotScreen('account-page', signedIn: true, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await t.tap(_named(S.tabHome));
    await _settle(t);
    await _openSettings(t);
    await t.tap(find.byKey(const ValueKey('settings-account')));
    await _settle(t);
  }),
  ShotScreen('settings-account-devices', signedIn: true, devices: true, bigText: true, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await t.tap(_named(S.tabHome));
    await _settle(t);
    await _openSettings(t);
    await t.tap(find.byKey(const ValueKey('settings-account')));
    await _settle(t);
  }),
  ShotScreen('account-notice', signedIn: true, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await t.tap(_named(S.tabHome));
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('account-button')).first);
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('account-menu-profile')));
    await _settle(t);
  }),
  ShotScreen('settings', bigText: true, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await t.tap(_named(S.tabHome));
    await _settle(t);
    await _openSettings(t);
    await _settle(t);
  }),
  // Each topic, by the rows that lead to it (some are a page further in)
  for (final path in [
    ['appearance'],
    ['playback'],
    ['suggestions'],
    ['suggestions', 'taste'],
    ['storage'],
    ['advanced'],
    ['advanced', 'scrobble'],
  ])
    ShotScreen('settings-${path.last}', (t, b) async {
      await _state(t, b, const RoomSnapshot());
      await t.tap(_named(S.tabHome));
      await _settle(t);
      await _openSettings(t);
      await _settle(t);
      // The first row is on the long list of topics; the second is at the top of its page
      await _revealTopic(t, path.first);
      for (final topic in path) {
        await t.tap(find.byKey(ValueKey('settings-$topic')));
        await _settle(t);
      }
    }),
  // The notices: the chat's switch and the one of the Recap, on a phone that has let the app show notices
  ShotScreen('settings-notices', reminder: true, prepare: (b) => b.noticeInfo = const NotificationInfo(supported: true, permission: NoticePermission.granted, enabled: true, recapSupported: true), (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await t.tap(_named(S.tabHome));
    await _settle(t);
    await _openSettings(t);
    await _settle(t);
    await _revealTopic(t, 'notices');
    await t.tap(find.byKey(const ValueKey('settings-notices')));
    await _settle(t);
  }),
  // The statistics' two groups: the switch of the listening statistics, and the one that lets the Recap ask MusicBrainz
  ShotScreen('settings-recap', info: shotRecapInfo, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await t.tap(_named(S.tabHome));
    await _settle(t);
    await _openSettings(t);
    await _settle(t);
    await _revealTopic(t, 'storage');
    await t.tap(find.byKey(const ValueKey('settings-storage')));
    await _settle(t);
    final toggle = find.byKey(const ValueKey('recap-genres-switch'));
    // On a wide window the settings are in two panes, each with a list: the page of this topic is the last
    await t.scrollUntilVisible(toggle, 200, scrollable: find.byType(Scrollable).last);
    Scrollable.ensureVisible(t.element(toggle), alignment: 0.5);
    await _settle(t);
  }),
  ShotScreen('settings-sync-off', sync: _newShotSync, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await t.tap(_named(S.tabHome));
    await _settle(t);
    await _openSettings(t);
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('settings-backup')));
    await _settle(t);
  }),
  ShotScreen('settings-sync-on', sync: _newShotSync, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _shotSync!.enable();
    await _shotSync!.markSaved();
    await t.tap(_named(S.tabHome));
    await _settle(t);
    await _openSettings(t);
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('settings-backup')));
    await _settle(t);
  }),
  ShotScreen('sync-recovery', sync: _newShotSync, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await t.tap(_named(S.tabHome));
    await _settle(t);
    await _openSettings(t);
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('settings-backup')));
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('sync-turn-on')));
    await _settle(t);
  }),
  ShotScreen('library-sync-card', sync: _newShotSync, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await _shotSync!.load();
    await _tab(t, S.tabLibrary);
  }),
  ShotScreen('log', prepare: _logData, (t, b) => _openLog(t, b)),
  ShotScreen('log-land', prepare: _logData, windows: shotLandscape, (t, b) => _openLog(t, b)),
  ShotScreen('log-detail', prepare: _logData, (t, b) async {
    await _openLog(t, b);
    await t.tap(find.textContaining('player error', findRichText: true).first);
    await _settle(t);
  }),
  ShotScreen('log-all', prepare: _logData, (t, b) async {
    await _openLog(t, b);
    await t.tap(find.text(S.logModeAll));
    await _settle(t);
  }),
  ShotScreen('log-clean', prepare: (b) {
    b.logLines = [for (final l in shotLog().skip(12)) if (!l.contains(' E [') && !l.contains(' W [') && !l.contains(' K [mark]')) l];
    b.logInfoLines = ['app: 1.54.1+117', 'platform: iOS 18.1'];
  }, (t, b) => _openLog(t, b)),
  ShotScreen('log-empty', prepare: (b) => b.logLines = [], (t, b) => _openLog(t, b)),
  ShotScreen('settings-scrobble-connected', prepare: (b) {
    b.scrobble = const ScrobbleState(connected: true, user: 'tvh', pending: 3);
  }, (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await t.tap(_named(S.tabHome));
    await _settle(t);
    await _openSettings(t);
    await _settle(t);
    await _revealTopic(t, 'advanced');
    await t.tap(find.byKey(const ValueKey('settings-advanced')));
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('settings-scrobble')));
    await _settle(t);
  }),
  // The heights of the picture, shared across the width, and the notes under the cards
  ShotScreen('settings-video', windows: const [ShotSize('w411', 411, 914)], (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await t.tap(_named(S.tabHome));
    await _settle(t);
    await _openSettings(t);
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('settings-playback')));
    await _settle(t);
    await t.scrollUntilVisible(find.byKey(const ValueKey('setting-quality-720')), 300);
    await t.drag(find.byType(Scrollable).last, const Offset(0, -150));
    await _settle(t);
  }),
  ShotScreen('settings-equalizer', (t, b) async {
    await _state(t, b, const RoomSnapshot());
    await t.tap(_named(S.tabHome));
    await _settle(t);
    await _openSettings(t);
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('settings-playback')));
    await _settle(t);
    final row = find.byKey(const ValueKey('settings-equalizer'));
    await _reveal(t, row, find.byKey(const ValueKey('audio-quality-low')));
    await t.tap(row);
    await _settle(t);
  }),
  ..._wideScreens(),
  ..._tvScreens(),
  ..._playerStyleScreens(PlayerStyle.spotify, 'spotify'),
  ..._playerStyleScreens(PlayerStyle.appleMusic, 'apple'),
  // The full cover over covers its pink bars may be lost on (`docs/plans/2026-12-23-apple-music-parity.md` 6)
  for (final tone in ['pink', 'red', 'peach', 'white', 'black'])
    ShotScreen('player-apple-$tone', style: PlayerStyle.appleMusic, listen: true, (t, b) async {
      await _playing(t, b, cover: '${tone}cover'.padRight(11, '0'));
      await _openPlayer(t);
    }),
  ShotScreen('player-menu-apple', style: PlayerStyle.appleMusic, listen: true, (t, b) async {
    await _playing(t, b);
    await _openPlayer(t);
    await t.tap(find.descendant(of: find.byType(NowPlayingPage), matching: find.byIcon(CupertinoIcons.ellipsis)).first);
    await _settle(t);
  }),
  // The sheet of the sleep timer
  ShotScreen('player-sleep-apple', style: PlayerStyle.appleMusic, listen: true, (t, b) async {
    await _playing(t, b);
    await _openPlayer(t);
    await _fromMore(t, S.sleepTimer);
  }),
  // The timer running: what is left of it on the face of the player, and in the "…"
  ShotScreen('player-timer-apple', style: PlayerStyle.appleMusic, listen: true, (t, b) async {
    await _playing(t, b);
    // A clock that stands still, for every run to draw the same time
    final now = DateTime(2026, 12, 23, 21, 30);
    sleepNow = () => now;
    addTearDown(() => sleepNow = DateTime.now);
    b.emit(SleepEvent(SleepState(mode: SleepMode.time, endsAt: now.add(const Duration(minutes: 12, seconds: 34)))));
    await _openPlayer(t);
  }),
  // Both styles on a phone on its side, each with a small layout of its own (beside the pages, or a sheet when too narrow)
  for (final (style, suffix) in [
    (PlayerStyle.spotify, '-spotify'),
    (PlayerStyle.appleMusic, '-apple'),
  ]) ...[
    ShotScreen('player-land$suffix', style: style, windows: shotLandscape, listen: true, (t, b) async {
      await _playing(t, b);
      await _openPlayer(t);
    }),
    // In a room with its chat: React and Chat in the small strip, each a whole place for a finger
    ShotScreen('player-land-chat$suffix', style: style, windows: shotLandscape, listen: true, (t, b) async {
      await _playing(t, b);
      b.emit(ChatEvent(room: busyRoom().room!, messages: shotChat(), replace: true));
      await _settle(t);
      await _openPlayer(t);
    }),
    ShotScreen('player-land-lyrics$suffix', style: style, windows: shotLandscape, prepare: (b) => b.lyricsResult = lyricsData, listen: true, (t, b) async {
      await _playing(t, b);
      await _openPlayer(t);
      await _openPanel(t, S.lyrics);
    }),
    ShotScreen('player-land-queue$suffix', style: style, windows: shotLandscape, listen: true, (t, b) async {
      await _playing(t, b);
      await _openPlayer(t);
      await _openPanel(t, S.upNext);
    }),
  ],
];

/// Opens the panel with [title] (Lyrics, Up next): the button of that name where the player has one, else the card of the
/// style of cards, which is under the cover and the song, so the column is scrolled to it.
Future<void> _openPanel(WidgetTester t, String title) async {
  final button = find.descendant(of: find.byType(NowPlayingPage), matching: find.byTooltip(title));
  if (button.evaluate().isNotEmpty) {
    await t.tap(button);
    return _settle(t);
  }
  // The cards of a window on its side are beside the face, in sight
  final card = find.descendant(of: find.byType(LandscapePlayer), matching: find.text(title));
  if (card.evaluate().isNotEmpty) {
    await t.tap(card.first);
    return _settle(t);
  }
  var scroll = find.descendant(of: find.byType(SpotifyPlayer), matching: find.byType(CustomScrollView));
  if (scroll.evaluate().isEmpty) {
    scroll = find.descendant(of: find.byType(SpotifyPlayer), matching: find.byType(SingleChildScrollView));
  }
  await t.drag(scroll, const Offset(0, -150));
  await _settle(t);
  final finder = find.descendant(of: find.byType(SpotifyPlayer), matching: find.text(title));
  await t.ensureVisible(finder);
  await t.tap(finder);
  await _settle(t);
}

/// The app on a TV: the pages, and the player of each style (the cover, the lyrics, the queue, the picture), as a TV
/// draws them, whatever its density.
List<ShotScreen> _tvScreens() => [
  ShotScreen('tv-home', tv: true, windows: shotTv, (t, b) async {
    await _state(t, b, busyRoom());
    await _settle(t);
  }),
  ShotScreen('tv-library', tv: true, windows: shotTv, (t, b) async {
    await _state(t, b, busyRoom());
    await t.tap(find.byIcon(CupertinoIcons.music_albums_fill).first);
    await _settle(t);
  }),
  for (final (style, suffix) in [
    (PlayerStyle.spotify, '-spotify'),
    (PlayerStyle.appleMusic, '-apple'),
  ]) ...[
    ShotScreen('tv-player$suffix', tv: true, style: style, windows: shotTv, prepare: (b) => b.lyricsResult = lyricsData, (t, b) async {
      await _playing(t, b);
      await tapMiniPlayer(t);
      await _settle(t);
    }),
    ShotScreen('tv-player-lyrics$suffix', tv: true, style: style, windows: shotTv, prepare: (b) => b.lyricsResult = lyricsData, (t, b) async {
      await _playing(t, b);
      await tapMiniPlayer(t);
      await _settle(t);
      await _openPanel(t, S.lyrics);
    }),
    ShotScreen('tv-player-queue$suffix', tv: true, style: style, windows: shotTv, (t, b) async {
      await _playing(t, b);
      await tapMiniPlayer(t);
      await _settle(t);
      await _openPanel(t, S.upNext);
    }),
  ],
];

/// The player on its side on a tablet and a computer, in each style: with the cover and the lyrics.
List<ShotScreen> _wideScreens() => [
  for (final (style, suffix) in [
    (PlayerStyle.spotify, '-spotify'),
    (PlayerStyle.appleMusic, '-apple'),
  ]) ...[
    ShotScreen('player-wide$suffix', style: style, windows: shotWide, prepare: (b) => b.lyricsResult = lyricsData, listen: true, (t, b) async {
      await _playing(t, b);
      await _openPlayer(t);
    }),
    ShotScreen('player-wide-lyrics$suffix', style: style, windows: shotWide, prepare: (b) => b.lyricsResult = lyricsData, listen: true, (t, b) async {
      await _playing(t, b);
      await _openPlayer(t);
      await _openPanel(t, S.lyrics);
    }),
  ],
];

/// Opens what the full cover has first in the "…" of the song.
Future<void> _fromMore(WidgetTester t, String label) async {
  await t.tap(find.descendant(of: find.byType(NowPlayingPage), matching: find.byType(PlayerMoreButton)).first);
  await _settle(t);
  await t.tap(find.text(label).hitTestable().first);
  await _settle(t);
}

/// The player screens of one style of the full player, with [suffix] after their names. The style of
/// cards has no button for the lyrics or the comments: they are cards under the cover, reached by scrolling.
List<ShotScreen> _playerStyleScreens(PlayerStyle style, String suffix) {
  Future<void> card(WidgetTester t, String title) async {
    if (find.byTooltip(title).evaluate().isNotEmpty) {
      await t.tap(find.byTooltip(title));
      return _settle(t);
    }
    if (find.byType(LandscapePlayer).evaluate().isNotEmpty) return _openPanel(t, title);
    var scroll = find.descendant(of: find.byType(SpotifyPlayer), matching: find.byType(CustomScrollView));
    // A phone on its side scrolls a column instead of a page
    if (scroll.evaluate().isEmpty) {
      scroll = find.descendant(of: find.byType(SpotifyPlayer), matching: find.byType(SingleChildScrollView));
    }
    await t.drag(scroll, const Offset(0, -700));
    await _settle(t);
    final finder = find.descendant(of: find.byType(SpotifyPlayer), matching: find.text(title));
    await t.ensureVisible(finder);
    await t.tap(finder);
    await _settle(t);
  }

  Future<void> comments(WidgetTester t) async {
    if (style == PlayerStyle.spotify) return card(t, S.youtubeComments);
    if (style == PlayerStyle.appleMusic && !TvScope.of(t.element(find.byType(NowPlayingPage)))) {
      return _fromMore(t, S.comments);
    }
    await t.tap(find.byTooltip(S.youtubeComments));
    await _settle(t);
  }

  return [
    ShotScreen('player-video-$suffix', style: style, listen: true, (t, b) async {
      await _playing(t, b, video: true);
      await _openPlayer(t, settle: false);
    }),
    ShotScreen('player-video-land-$suffix', style: style, windows: shotLandscape, listen: true, (t, b) async {
      await _playing(t, b, video: true);
      await _openPlayer(t, settle: false);
    }),
    ShotScreen('player-$suffix', style: style, bigText: true, prepare: (b) => b.lyricsResult = lyricsData, listen: true, (t, b) async {
      await _playing(t, b);
      await _openPlayer(t);
    }),
    // A song with no lyrics has no running line between the cover and the title
    if (style == PlayerStyle.spotify)
      ShotScreen('player-$suffix-nolyrics', style: style, listen: true, (t, b) async {
        await _playing(t, b);
        await _openPlayer(t);
      }),
    if (style == PlayerStyle.spotify)
      ShotScreen('player-$suffix-cards', style: style, windows: shotPhones, prepare: (b) => b.lyricsResult = lyricsData, listen: true, (t, b) async {
        await _playing(t, b);
        await _openPlayer(t);
        await t.drag(find.descendant(of: find.byType(SpotifyPlayer), matching: find.byType(CustomScrollView)), const Offset(0, -600));
        await _settle(t);
      }),
    ShotScreen('player-lyrics-$suffix', style: style, prepare: (b) => b.lyricsResult = lyricsData, listen: true, (t, b) async {
      await _playing(t, b);
      await _openPlayer(t);
      if (style == PlayerStyle.spotify) {
        await card(t, S.lyrics);
      } else {
        await t.tap(find.byTooltip(S.lyrics));
        await _settle(t);
      }
    }),
    ShotScreen('player-comments-$suffix', style: style, listen: true, prepare: (b) => b.radioResult = const SongRadio(tracks: [longViVideo]), (t, b) async {
      await _playing(t, b);
      await _openPlayer(t);
      await comments(t);
    }),
    ShotScreen('player-queue-$suffix', style: style, listen: true, (t, b) async {
      await _playing(t, b);
      await _openPlayer(t);
      await _openPanel(t, S.upNext);
    }),
  ];
}
