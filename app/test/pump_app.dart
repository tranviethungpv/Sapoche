import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sapoche/app.dart';
import 'package:sapoche/data/account/account_controller.dart';
import 'package:sapoche/data/account/account_profile.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/comments.dart';
import 'package:sapoche/data/connect/connect_backend.dart';
import 'package:sapoche/data/connect/connect_controller.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/app_settings.dart';
import 'package:sapoche/data/library_controller.dart';
import 'package:sapoche/data/recap/recap_import.dart';
import 'package:sapoche/data/recap/recap_info.dart';
import 'package:sapoche/data/recap/recap_reminder.dart';
import 'package:sapoche/data/music_controller.dart';
import 'package:sapoche/data/photo_picker.dart';
import 'package:sapoche/data/photo_save.dart';
import 'package:sapoche/data/recent_rooms.dart';
import 'package:sapoche/data/recent_searches.dart';
import 'package:sapoche/data/room_controller.dart';
import 'package:sapoche/data/sticker_store.dart';
import 'package:sapoche/data/sync/recap_sync.dart';
import 'package:sapoche/data/sync/sync_controller.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/data/update_controller.dart';
import 'package:sapoche/ui/home_page.dart';
import 'package:sapoche/ui/image_share.dart';
import 'package:sapoche/ui/now_playing_page.dart';
import 'package:sapoche/ui/player/parts.dart' show PlayerMoreButton;
import 'package:sapoche/ui/player_sheet.dart' show ScreenTurn;
import 'package:sapoche/ui/scope.dart';
import 'package:sapoche/ui/widgets/artwork.dart';
import 'package:sapoche/ui/widgets/mini_player.dart';
import 'package:sapoche/ui/widgets/player_bar.dart';

import 'fake_backend.dart';

Future<(FakeBackend, RoomController)> pumpApp(
  WidgetTester tester, {
  ThemeMode mode = ThemeMode.light,
  Map<String, Object> prefs = const {},

  /// The app opens on the home page; most tests are about the queue, which is on the Listen tab.
  bool listen = true,

  /// What the native side knows about this phone; by default a name was already used.
  Profile? profile,

  /// Stands in for the system's photo picker.
  PhotoPicker? photoPicker,

  /// Stands in for the picker of the photo behind a chat.
  WallpaperPicker? wallpaperPicker,

  /// Stands in for the picker of the photos to send in the chat.
  ChatPhotoPicker? chatPhotoPicker,

  /// Stands in for saving a picture to the gallery.
  PhotoSaver? photoSaver,
  ImageSharer? imageSharer,

  /// Stands in for the picker of the video to send in the chat.
  ChatVideoPicker? chatVideoPicker,

  /// Stands in for the clipboard: by default there are no pictures on it.
  ClipboardCheck? clipboardHasPhotos,
  ClipboardReader? clipboardPhotos,

  /// The sticker packs; by default a server that has none, so that no test reaches for the network.
  StickerStore? stickers,

  /// Whether the phone can show the picture in a small window.
  bool pipSupported = true,

  /// What YouTube answers when the player asks for comments; by default nothing does.
  CommentsTransport? commentsTransport,

  /// Sets up what the native side knows before the app is built: the home page asks for some of it as it is drawn.
  void Function(FakeBackend backend)? prepare,

  /// The engine that keeps the library on the server; by default there is none and the settings do not offer sync.
  SyncController? sync,

  /// The devices of the person: made with the backend of the test, which is the one that plays here.
  ConnectController Function(FakeBackend backend)? connect,

  /// The Google account of the person; by default there is none and the app shows no way to sign in.
  AccountController? account,

  /// The statistics of the person's other devices; by default there is none and the Recap is this phone's alone.
  RecapSync? recapSync,

  /// The name and photo of the account as this phone's own: made with the room and the settings of the test.
  AccountProfile Function(RoomController room, AppSettings settings)? accountProfile,

  /// The notice that tells of the Recap, made with the backend of the test; by default there is none.
  RecapReminder Function(FakeBackend backend, RoomController room)? recapReminder,

  /// What is found out of the songs of the Recap (albums, artists); by default nothing is, and nothing is asked.
  RecapInfo? recapInfo,

  /// The same, made with the backend of the test (after `prepare`), for what is known about the songs it holds.
  RecapInfo Function(FakeBackend backend)? recapInfoFor,

  /// What brings in listening from another service; by default nothing does and the page does not offer it.
  RecapImporter? recapImport,
}) async {
  // A tall phone-shaped window; the default 800x600 one is not what the app runs on. Test text is
  // drawn with the wide Ahem font, so it is 540 dp wide instead of the usual 360 to avoid false overflows.
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  // Long titles would scroll for ever, and a test could never settle; the system setting stops that
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  // The language is a global; a test that changed it must not leave it to the next one
  addTearDown(() => S.current = 'en');
  // So is what the system was asked for about turning the screen
  addTearDown(ScreenTurn.forget);
  // A phone that cannot tell how it is held, which is free to turn as soon as the player is open
  const posture = MethodChannel('app.sapoche/posture');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(posture, (_) async => false);
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(posture, null));
  SharedPreferences.setMockInitialValues({
    'theme_mode': mode.name,
    // The note that shows once over the full cover is asked for by its own tests
    AppSettings.playerMenuHintKey: true,
    ...prefs,
  });
  final backend = FakeBackend();
  if (profile != null) backend.profileValue = profile;
  backend.pipSupportedValue = pipSupported;
  prepare?.call(backend);
  final recents = await RecentRooms.load();
  final searches = await RecentSearches.load();
  final links = connect?.call(backend);
  final room = RoomController(links == null ? backend : ConnectBackend(backend, links), recents: recents);
  final library = LibraryController(backend, quiet: Duration.zero)
    ..recapSync = recapSync
    ..recapInfo = recapInfo ?? recapInfoFor?.call(backend)
    ..recapImport = recapImport
    ..recapReminder = recapReminder?.call(backend, room);
  final settings = await AppSettings.load(shelfRandom: SteadyRandom());
  await tester.pumpWidget(
    SapocheApp(
      model: AppModel(
        room: room,
        settings: settings,
        recents: recents,
        library: library,
        searches: searches,
        music: MusicController(backend),
        comments: CommentsController(CommentsClient(commentsTransport ?? (_) async => throw StateError('no comments'), offload: false)),
        update: UpdateController(backend),
        sync: sync,
        connect: links,
        account: account,
        accountProfile: accountProfile?.call(room, settings),
        stickers:
            stickers ??
            StickerStore(
              prefs: await SharedPreferences.getInstance(),
              server: () => 'https://stickers.test',
              client: MockClient((_) async => http.Response('', 404)),
            ),
        photoPicker: photoPicker ?? () async => null,
        wallpaperPicker: wallpaperPicker ?? () async => null,
        chatPhotoPicker: chatPhotoPicker ?? (_) async => const [],
        chatVideoPicker: chatVideoPicker ?? (_) async => null,
        clipboardHasPhotos: clipboardHasPhotos ?? noPhotosOnClipboard,
        clipboardPhotos: clipboardPhotos ?? readNoClipboardPhotos,
        photoSaver: photoSaver ?? (_, _, _) async => PhotoSaveResult.saved,
        imageSharer: imageSharer ?? (_) async => true,
      ),
    ),
  );
  await links?.start();
  await room.start();
  await library.start();
  if (listen) {
    backend.emit(const StateEvent(RoomSnapshot()));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.tabListen));
    await tester.pumpAndSettle();
  }
  return (backend, room);
}

/// Opens the settings through the account menu: the avatar at the top of Home, then its Settings row.
Future<void> openSettingsViaAccount(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('account-button')).first);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('account-menu-settings')));
  await tester.pumpAndSettle();
}

/// Opens the settings from the avatar on the home page.
Future<void> openSettingsList(WidgetTester tester) async {
  if (find.byType(HomePage).hitTestable().evaluate().isEmpty) {
    await tester.tap(find.text(S.tabHome).first);
    await tester.pumpAndSettle();
  }
  // The avatar at the top of Home, or in a wide window Settings in the sidebar, which has the avatar of its own
  if (find.byKey(const ValueKey('account-button')).evaluate().length == 1 && find.text(S.settingsTitle).evaluate().isEmpty) {
    await openSettingsViaAccount(tester);
  } else {
    await tester.tap(find.text(S.settingsTitle).last);
    await tester.pumpAndSettle();
  }
}

/// Opens the settings and one of the topics: appearance, playback, room, storage or backup.
Future<void> openTopic(WidgetTester tester, String topic) async {
  await openSettingsList(tester);
  // Some topics are a page further in
  final under = const {'scrobble': 'advanced', 'server': 'advanced', 'taste': 'suggestions'}[topic];
  if (under != null) {
    await tester.tap(find.byKey(ValueKey('settings-$under')));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.byKey(ValueKey('settings-$topic')));
  await tester.pumpAndSettle();
}

/// A "random" that always draws the lowest number, so that the rows of the home page keep the order they were made in.
class SteadyRandom implements Random {
  @override
  bool nextBool() => false;

  @override
  double nextDouble() => 0;

  @override
  int nextInt(int max) => 0;
}

/// Opens the full player the way a person does: from the card of the song on the Room tab while it is in view and the mini
/// player has given way to it, otherwise from the mini player.
Future<void> tapMiniPlayer(WidgetTester tester) async {
  final card = find.byKey(const ValueKey('room-now-card')).hitTestable();
  if (card.evaluate().isNotEmpty) return tester.tap(card);
  if (find.byType(PlayerBar).evaluate().isNotEmpty) return tapPlayerBar(tester);
  await tester.tap(find.byType(MiniPlayer));
}

/// Touches the song in the player bar of a big window, clear of its buttons.
Future<void> tapPlayerBar(WidgetTester tester) => tester.tap(
  find
      .descendant(of: find.byType(PlayerBar), matching: find.byType(Artwork))
      .first,
);

/// Goes to the Home tab, where the mini player is always in its place, and lets the page fade in.
Future<void> goHome(WidgetTester tester) async {
  if (find.byType(HomePage).hitTestable().evaluate().isEmpty) {
    await tester.tap(find.text(S.tabHome).first);
  }
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
}

/// A line of the "…" of the song in the open player: where the full cover has the sleep timer and the comments.
Future<void> tapInMore(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(of: find.byType(NowPlayingPage), matching: find.byType(PlayerMoreButton)).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}
