import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'app.dart';
import 'data/account/account_client.dart';
import 'data/account/account_controller.dart';
import 'data/account/account_profile.dart';
import 'data/account/account_ports.dart';
import 'data/account/google_auth.dart';
import 'data/app_log.dart';
import 'data/app_settings.dart';
import 'data/backend.dart';
import 'data/backend_factory.dart';
import 'data/calm.dart';
import 'data/comments.dart';
import 'data/connect/connect_backend.dart';
import 'data/connect/connect_controller.dart';
import 'data/connect/connect_wire.dart';
import 'data/error_log.dart';
import 'data/glass_config.dart';
import 'data/library_controller.dart';
import 'data/models.dart' show Profile;
import 'data/music_controller.dart';
import 'data/recap/musicbrainz.dart';
import 'data/recap/recap_import.dart';
import 'data/recap/recap_info.dart';
import 'data/recap/recap_reminder.dart';
import 'data/recent_rooms.dart';
import 'data/recent_searches.dart';
import 'data/room_controller.dart';
import 'data/solver_license.dart';
import 'data/sticker_licenses.dart';
import 'data/sticker_store.dart';
import 'data/sync/recap_sync.dart';
import 'data/sync/sync_controller.dart';
import 'data/sync/sync_ports.dart';
import 'data/tv_mode.dart';
import 'data/update_controller.dart';
import 'frame_boost.dart';
import 'frame_stats.dart';
import 'frame_watch.dart';
import 'ui/player/player_motion.dart';
import 'ui/scope.dart';
import 'ui/widgets/cached_cover.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Flutter keeps up to 100 MB of decoded pictures; covers are small and a phone has better uses for the memory
  // (half of that where the effects are lightened: a weak phone has the least memory to spare)
  void sizeImageCache() =>
      PaintingBinding.instance.imageCache.maximumSizeBytes =
          (Calm.light.value ? 24 : 48) << 20;
  sizeImageCache();
  Calm.light.addListener(sizeImageCache);
  final Backend backend = await createBackend();
  // A widget that throws in a release build leaves nothing behind; this puts it in the log of the app
  ErrorLog(backend.note).install();
  // The controllers of this side write what they saw fail or get done into the same log
  AppLog.attach(backend.note);
  // Before the first cover is asked for; without the folder the covers are only fetched
  CoverFiles.useFolder(
    await backend.cacheFolder().catchError((Object _) => null),
  );
  // The pictures inside music files on this phone are read by the native side
  CoverFiles.localCover = (id) => backend.localCover(id).catchError((Object _) => null);
  // Where there is no cable to read the frame statistics from, they go into the log of the app
  watchFrames(report: backend.note);
  // Real stutters (> 100 ms build or raster) leave a coalesced warning in the diary, in release builds too
  SlowFrameMonitor().start();
  final settings = await AppSettings.load();
  // The glass shaders are read before the first frame (for no longer than a moment), so that the bars are glass from it
  await GlassConfig.prepare();
  GlassConfig.watch();
  final recents = await RecentRooms.load();
  final searches = await RecentSearches.load();
  // The display runs at its fastest only while someone moves the screen
  FrameBoost(backend.setDisplayPace).start();
  // What this device is called in the lists of the person's devices until it is given a name: its model tells two phones apart
  final initialProfile = await backend.profile().catchError((Object _) => const Profile());
  final model = initialProfile.device;
  final appVersion = (await PackageInfo.fromPlatform()).version;
  late final RoomController room;
  late final AccountProfile accountProfile;
  final sync = createSyncController(
    backend: backend,
    server: () => room.profile.server,
    deviceLabel: _deviceLabel,
  );
  final account = AccountController(
    client: AccountClient(
      server: () => room.profile.server,
      headers: () async {
        final key = await backend.serverKey();
        return key.isEmpty ? const {} : {'X-Sapoche-Key': key};
      },
    ),
    store: BackendAccountStore(backend),
    // The web has the button Google draws; a phone has Google's window
    google: kIsWeb ? GoogleWebAuth() : GoogleSignInAuth(ios: defaultTargetPlatform == TargetPlatform.iOS),
    sync: sync,
    // A room is only for those who are signed in
    onSignedOut: () async {
      await room.leave();
      // The photo of the account does not stay behind for whoever uses this phone next
      await accountProfile.release();
    },
    // The name and photo of the Google account become this phone's own, unless the person chose theirs
    onProfile: (name, photo) => accountProfile.adopt(name: name, photoUrl: photo),
  );
  // The devices of the person: the screens steer the one that plays, which may be another, through this backend
  final connect = ConnectController(
    inner: backend,
    syncChanges: sync,
    syncKey: () => sync.key,
    server: () async => Uri.tryParse((await backend.profile()).server),
    serverKey: backend.serverKey,
    store: const PrefsConnectStore(),
    kind: _deviceKind,
    defaultName: () => kIsWeb || Tv.on.value || model.isEmpty ? _deviceLabel() : model,
    appVersion: appVersion,
  );
  // Before the room controller listens: what its backend says goes through the controller of the devices
  await connect.start();
  room = RoomController(ConnectBackend(backend, connect), recents: recents, initialProfile: initialProfile)..start();
  accountProfile = AccountProfile(room: room, settings: settings);
  // The native side keeps the picture too, but it is the person's choice that counts when the app opens
  room.shareAvatar(settings.avatar);
  final library = LibraryController(backend)..start();
  // The statistics of the person's other devices go beside the library, with its key
  library.recapSync = createRecapSync(backend: backend, sync: sync, server: () => room.profile.server);
  // The album of the songs of the Recap, asked of YouTube Music in the background and kept on this device; the genre and country
  // of the artists heard most, asked of MusicBrainz (the names only) while the person lets it
  final music = MusicController(backend);
  final musicBrainz = MusicBrainz(userAgent: 'Sapoche/$appVersion (https://github.com/tranviethungpv/Sapoche)');
  library.recapInfo = RecapInfo(songLookup: music.songDetails, artistLookup: musicBrainz.artist, genresOn: () => settings.recapGenres);
  library.recapImport = RecapImporter(reader: ListenBrainzReader(userAgent: 'Sapoche/$appVersion (https://github.com/tranviethungpv/Sapoche)'));
  AppLog.head(() => 'musicbrainz: ${settings.recapGenres ? 'on' : 'off'}');
  // A notice on 1 December, set on the phone, when there is enough listening to tell
  library.recapReminder = RecapReminder(
    backend: backend.recapReminder,
    rows: library.recapRows,
    blocked: () => library.blocked,
    store: const PrefsRecapReminderStore(),
    supported: () => room.notificationInfo.recapSupported && !Tv.on.value,
  );
  // What the controllers of this side know goes into the head of an exported log: whether, never who or which key
  AppLog.head(() => 'account: ${account.signedIn ? 'signed in${account.serverHoldsKey ? ', the server holds the key' : ''}' : 'signed out'}');
  AppLog.head(() {
    if (!sync.enabled) return 'library sync: off';
    final last = sync.lastSync;
    return 'library sync: ${sync.phase.name}${sync.failure == null ? '' : ' (${sync.failure!.name})'}, '
        '${sync.deviceCount} devices, last ${last == null ? 'never' : AppLog.stamp(last)}';
  });
  AppLog.head(
    () => connect.enabled
        ? 'devices: ${connect.link.name}, ${connect.devices.length} known, playing on '
              '${connect.activeId == null ? 'none' : (connect.playingHere ? 'this one' : 'another')}'
        : 'devices: off',
  );
  AppLog.head(() => 'tv layout: ${Tv.on.value ? 'on' : 'off'}');
  AppLog.head(() => 'player motion: ${PlayerMotion.header}');
  AppLog.head(() => 'downloads: ${library.downloaded.length} songs, ${library.downloadedBytes >> 20} MB');
  registerStickerLicenses();
  registerSolverLicenses();
  // The packs are files of the room server, which the room controller knows the address of
  final stickers = await StickerStore.load(server: () => room.profile.server, cacheFolder: backend.cacheFolder);
  // The library of this phone changes under the person's hand or while the screen is off: the sync looks a few seconds later
  backend.events.where((e) => e is LibraryEvent).listen((_) => sync.libraryChanged());
  library.onHistoryCleared = sync.historyCleared;
  WidgetsBinding.instance.addObserver(_SyncOnLifecycle(sync, connect, library.recapSync!, library.recapReminder!));
  // Let the first frame and HomeShell settle before reading sync state, gunzipping Recap and starting the background sync
  WidgetsBinding.instance.addPostFrameCallback((_) {
    Future<void>.delayed(const Duration(milliseconds: 250), () {
      unawaited(library.recapSync!.load());
      // The key is read by now: the statistics look whether they are due (a day since the last run)
      unawaited(sync.load().then((_) => library.recapSync!.appMoved(resumed: true)));
    });
  });
  unawaited(account.load());
  runApp(
    SapocheApp(
      model: AppModel(
        sync: sync,
        connect: connect,
        account: account,
        accountProfile: accountProfile,
        room: room,
        settings: settings,
        recents: recents,
        library: library,
        searches: searches,
        music: music,
        comments: CommentsController(
          CommentsClient(
            createCommentsTransport(backend),
            region: () => PlatformDispatcher.instance.locale.countryCode ?? 'US',
          ),
        ),
        update: UpdateController(backend),
        stickers: stickers,
        clipboardHasPhotos: backend.clipboardHasPhotos,
        clipboardPhotos: backend.clipboardPhotos,
      ),
    ),
  );
}

/// Asked when needed: a TV is known only once the app has asked the device, and the screen has its size by then.
DeviceKind _deviceKind() {
  final view = WidgetsBinding.instance.platformDispatcher.implicitView;
  return DeviceKind.detect(
    web: kIsWeb,
    platform: defaultTargetPlatform,
    tv: Tv.on.value,
    shortSideDp: view == null ? 0 : view.physicalSize.shortestSide / view.devicePixelRatio,
  );
}

String _deviceLabel() => kIsWeb
    ? 'Web'
    : Tv.on.value
    ? 'Android TV'
    : (defaultTargetPlatform == TargetPlatform.iOS ? 'iPhone' : 'Android');

/// Syncs when the app comes back to the front and when it goes away (an iPhone gives it a few seconds; the next run makes up).
class _SyncOnLifecycle with WidgetsBindingObserver {
  _SyncOnLifecycle(this._sync, this._connect, this._recap, this._reminder);

  final SyncController _sync;
  final ConnectController _connect;
  final RecapSync _recap;
  final RecapReminder _reminder;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed || state == AppLifecycleState.paused) {
      _sync.appMoved();
      // The statistics have gaps of their own: they are heavier, and nothing waits for them
      _recap.appMoved(resumed: state == AppLifecycleState.resumed);
      // Going away is when the notice is looked after: the work is done while nobody looks
      unawaited(_reminder.appMoved(resumed: state == AppLifecycleState.resumed));
    }
    // Back in front: the line to the other devices is tried again at once if it was lost
    if (state == AppLifecycleState.resumed) _connect.nudge();
  }
}
