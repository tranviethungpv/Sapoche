import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/account/account_client.dart';
import 'package:sapoche/data/account/account_controller.dart';
import 'package:sapoche/data/account/account_profile.dart';
import 'package:sapoche/data/app_settings.dart';
import 'package:sapoche/data/comments.dart';
import 'package:sapoche/data/connect/connect_controller.dart';
import 'package:sapoche/data/connect/connect_wire.dart' show DeviceKind;
import 'package:sapoche/data/recap/recap_controller.dart';
import 'package:sapoche/data/recap/recap_info.dart';
import 'package:sapoche/data/recap/recap_reminder.dart';
import 'package:sapoche/data/sync/sync_controller.dart';
import 'package:sapoche/data/sync/sync_crypto.dart' show SyncKey;
import 'package:sapoche/strings.dart';

import '../account/account_test.dart' show FakeAccounts, FakeGoogle, MemoryAccountStore;
import '../connect/fake_cluster.dart';
import '../connect/harness.dart';
import '../fake_backend.dart';
import '../pump_app.dart';
import '../sync/sync_harness.dart' show Clock, FakeServer, Phone;
import 'shot_data.dart';

/// One window the picture set is drawn in: the five sizes of the plan, `docs/plans/2026-11-12-ui-fixed-yardstick.md` K0.
class ShotSize {
  const ShotSize(this.name, this.width, this.height, {this.dpr = 2, this.bottom = 0, this.top = 0, this.side = 0});

  final String name;
  final double width;
  final double height;
  final double dpr;

  /// The system's own bar under the app (the home indicator), in dp.
  final double bottom;

  /// The status bar with the island or the notch, and with the phone on its side what that takes at the left and the right, in dp.
  final double top;
  final double side;

  FakeViewPadding get padding => FakeViewPadding(left: side * dpr, top: top * dpr, right: side * dpr, bottom: bottom * dpr);

  /// Gives [view] this window, with what the system takes of it.
  void applyTo(TestFlutterView view) => view
    ..devicePixelRatio = dpr
    ..physicalSize = Size(width * dpr, height * dpr)
    ..padding = padding
    ..viewPadding = padding;
}

/// The windows the app is held beside Apple Music in (`docs/systems/ui-apple.md`), with the safe areas of the devices: an iPhone 16
/// Pro upright and on its side, an iPad Air 11" upright and on its side, and a computer's browser.
const shotApple = [
  ShotSize('p393', 393, 852, top: 59, bottom: 34),
  ShotSize('l852', 852, 393, side: 59, bottom: 21),
  ShotSize('t820', 820, 1180, dpr: 1, top: 24, bottom: 20),
  ShotSize('t1180', 1180, 820, dpr: 1, top: 24, bottom: 20),
  ShotSize('w1440', 1440, 900, dpr: 1),
];

/// A phone turned on its side: the player laid out on its side, on a large phone (844 by 390) and a small one (732 by 360).
const shotLandscape = [ShotSize('l844', 844, 390), ShotSize('l732', 732, 360)];

/// A tablet and a computer, where the player on its side has room for the cover to grow, and the computer's a third column.
const shotWide = [
  ShotSize('t1280', 1280, 800, dpr: 1),
  ShotSize('t1180', 1180, 820, dpr: 1),
  ShotSize('t1024', 1024, 768, dpr: 1),
  ShotSize('w1440', 1440, 900, dpr: 1),
];

/// Tablets on their side with a song playing: the pages over the player bar (a Galaxy Tab's 1280 by 800 and an iPad's).
const shotWidePages = [
  ShotSize('t1280', 1280, 800, dpr: 1),
  ShotSize('t1180', 1180, 820, dpr: 1),
  ShotSize('t1024', 1024, 768, dpr: 1),
  ShotSize('t1600', 1600, 900, dpr: 1),
];

/// A TV, drawn as the app draws it: a canvas 540 dp high, scaled to the screen. A 1080p TV at the densities Android TV
/// reports: 320 dpi (960x540 dp), 240 (1280x720) and 160 (1920x1080).
const shotTv = [
  ShotSize('tv960', 960, 540, dpr: 2),
  ShotSize('tv1280', 1280, 720, dpr: 1.5),
  ShotSize('tv1920', 1920, 1080),
];

const shotSizes = [
  ShotSize('w360', 360, 800),
  ShotSize('w411', 411, 914),
  ShotSize('w393', 393, 852, bottom: 34),
  ShotSize('w1280', 1280, 800, dpr: 1),
  ShotSize('w1440', 1440, 900, dpr: 1),
];

/// The phones of [shotSizes], for what is only in the player that stands upright.
const shotPhones = [
  ShotSize('w360', 360, 800),
  ShotSize('w411', 411, 914),
  ShotSize('w393', 393, 852, bottom: 34),
];

/// One way the app can be set: size, theme, language, text size.
class ShotCombo {
  const ShotCombo(this.size, {this.dark = false, this.vi = false, this.text = 1.0});

  final ShotSize size;
  final bool dark;
  final bool vi;
  final double text;

  String get name =>
      '${size.name}-${dark ? 'dark' : 'light'}-${vi ? 'vi' : 'en'}${text == 1.0 ? '' : '-x$text'}';

  bool get wide => size.width >= 600;
}

/// One screen of the app, and the steps that get to it. [prepare] runs before the app is built, for what the native side
/// knows; [open] runs when it is up.
class ShotScreen {
  const ShotScreen(
    this.id,
    this.open, {
    this.prepare,
    this.listen = false,
    this.only,
    this.comments,
    this.style = PlayerStyle.defaultStyle,
    this.windows,
    this.sync,
    this.signedIn,
    this.bigText = false,
    this.tv = false,
    this.devices = false,
    this.reminder = false,
    this.info,
    this.imported = false,
  });

  final String id;
  final Future<void> Function(WidgetTester tester, FakeBackend backend) open;
  final void Function(FakeBackend backend)? prepare;
  final bool listen;

  /// When the screen only exists on some windows, e.g. only the wide ones.
  final bool Function(ShotCombo combo)? only;

  /// What YouTube answers when the screen asks for comments; the comments of [shotComments] when not set.
  final CommentsTransport? comments;

  /// How the full player is drawn on this phone.
  final PlayerStyle style;

  /// The windows to draw it in when not the usual five.
  final List<ShotSize>? windows;

  /// Gives the engine of the library sync, for the screens that show it.
  final SyncController Function()? sync;

  /// Signed in with a Google account ([true]) or not ([false]), for the screens that show the account; null for the screens
  /// that are the same either way (the app then has no account at all, as before).
  final bool? signedIn;

  /// One of the main screens, drawn in the full set with text at 2.0 too: the size people with poor sight set
  /// (`docs/ops/ui-standard.md`).
  final bool bigText;

  /// Drawn for a TV (`tv_mode` on), with the windows of [shotTv] unless [windows] says others.
  final bool tv;

  /// The person has other devices (Connect): one open, and one that was seen a while ago and is gone.
  final bool devices;

  /// The phone can hold the notice that tells of the Recap, so Settings shows its switch.
  final bool reminder;

  /// What is known of the songs and artists of the Recap (albums, genres, countries), made from the rows of the shot.
  final RecapInfo Function(FakeBackend backend)? info;

  /// Listening has been brought in from ListenBrainz, for the years before Sapoche.
  final bool imported;
}

/// Keeps nothing past the screen: the reminder of a shot starts as a new install does.
class _ShotReminderStore implements RecapReminderStore {
  @override
  Future<bool> readOn() async => true;

  @override
  Future<void> writeOn(bool on) async {}

  @override
  Future<({int? done, String? plan})> readState() async => (done: null, plan: null);

  @override
  Future<void> writeState({int? done, String? plan}) async {}
}

/// Which set of windows and settings is drawn.
final shotMatrix = Platform.environment['SHOTS_MATRIX'] ?? 'base';

/// The combos to draw: `SHOTS_MATRIX=base` (the default: five sizes, light and dark, English), `full` (all of the plan:
/// also Vietnamese and text at 1.3, and at 2.0 for a [big] screen), `quick` (one phone and one wide window, light,
/// English), `apple` ([shotApple], light and dark, English, whatever windows the screen names).
List<ShotCombo> combos({List<ShotSize>? sizes, bool big = false}) {
  final mode = shotMatrix;
  if (mode == 'apple') {
    return [
      for (final size in shotApple)
        for (final dark in [false, true]) ShotCombo(size, dark: dark),
    ];
  }
  if (mode == 'quick') {
    return [for (final size in sizes ?? [shotSizes[1], shotSizes[3]]) ShotCombo(size)];
  }
  return [
    for (final size in sizes ?? shotSizes)
      for (final dark in [false, true])
        for (final vi in mode == 'full' ? [false, true] : [false])
          for (final text in mode == 'full' ? [1.0, 1.3, if (big) 2.0] : [1.0])
            ShotCombo(size, dark: dark, vi: vi, text: text),
  ];
}

/// Writes the pictures to a folder instead of comparing them with ones kept: this is a camera, not a test of pixels.
class FolderWriter extends GoldenFileComparator {
  FolderWriter(this.dir);

  final Directory dir;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    File('${dir.path}/${golden.pathSegments.last}').writeAsBytesSync(imageBytes);
    return true;
  }

  @override
  Future<void> update(Uri golden, Uint8List imageBytes) async {}
}

Future<void> loadFonts() async {
  final inter = FontLoader('Inter')
    ..addFont(Future.value(ByteData.sublistView(File('assets/fonts/Inter.ttf').readAsBytesSync())));
  await inter.load();
  // The icons: the SDK's own font, so that a button is a button and not an empty box
  final flutter = Platform.environment['FLUTTER_ROOT'] ?? '${Platform.environment['HOME']}/.local/share/flutter';
  final icons = File('$flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) {
    final loader = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
    await loader.load();
  }
  // The glyphs drawn after SF Symbols, from the package that ships them (found through the package config of the app)
  final config = File('.dart_tool/package_config.json');
  final cupertino = RegExp(r'"rootUri":\s*"([^"]*cupertino_icons-[^"]*)"').firstMatch(config.readAsStringSync());
  if (cupertino != null) {
    final font = File('${Uri.parse(cupertino.group(1)!).toFilePath()}/assets/CupertinoIcons.ttf');
    final loader = FontLoader('packages/cupertino_icons/CupertinoIcons')
      ..addFont(Future.value(ByteData.sublistView(font.readAsBytesSync())));
    await loader.load();
  }
}

/// What a screen has to let go of before its test ends; the camera runs and clears it.
final shotCleanups = <void Function()>[];

/// Sets the window and builds the app on [screen] for [combo]. Returns the backend for the steps after.
Future<FakeBackend> pumpShot(WidgetTester tester, ShotScreen screen, ShotCombo combo) async {
  AccountProfile? profile;
  AccountController? account;
  if (screen.signedIn != null) {
    final phone = Phone('A', FakeServer(), Clock());
    account = AccountController(
      client: AccountClient(server: () => 'https://server.example', headers: () async => const {}, client: FakeAccounts().client),
      store: MemoryAccountStore(),
      google: FakeGoogle()..next = 'linh',
      sync: phone.sync,
    );
  }
  final cluster = FakeCluster();
  final key = SyncKey.generate();
  final others = <RemoteDevice>[];
  ConnectController? mine;
  if (screen.devices) {
    others.addAll([
      RemoteDevice(cluster, key, name: 'Living room TV'),
      RemoteDevice(cluster, key, name: 'Old tablet', kind: DeviceKind.tablet, clientId: 'tttttttt-tablet'),
    ]);
    // Before the test ends, as the timers of the connections must not be left pending
    shotCleanups.add(() {
      mine?.dispose();
      for (final o in others) {
        o.connect.dispose();
      }
    });
  }
  final (backend, _) = await pumpApp(
    tester,
    connect: screen.devices ? (backend) => mine = connectFor(backend, cluster, key, 'mmmmmmmm-mine', name: 'Linh’s phone') : null,
    mode: combo.dark ? ThemeMode.dark : ThemeMode.light,
    prefs: {
      if (combo.vi) 'language': 'vi',
      'player_style': screen.style.name,
      if (screen.tv) 'tv_mode': 'on',
    },
    listen: screen.listen,
    prepare: screen.prepare,
    recapInfoFor: screen.info,
    recapImport: screen.imported ? shotImporter() : null,
    commentsTransport: screen.comments ?? shotComments,
    sync: screen.sync?.call(),
    account: account,
    accountProfile: (room, settings) => profile = AccountProfile(room: room, settings: settings, fetch: (_) async => null),
    recapReminder: screen.reminder
        ? (backend, room) => RecapReminder(
            backend: backend.recapReminder,
            rows: () async => backend.recap,
            blocked: () => const [],
            store: _ShotReminderStore(),
            supported: () => room.notificationInfo.recapSupported,
          )
        : null,
  );
  if (screen.signedIn == true) {
    // The Google window is a fake that names Linh Tran; the photo is not fetched, so the initial is drawn
    await tester.runAsync(() => account!.signIn());
    await profile!.useAccount(name: 'Linh Tran');
  }
  if (screen.devices) {
    for (final o in others) {
      await tester.runAsync(o.connect.start);
    }
    await waitReal(tester, () => mine!.devices.length == 3, why: 'the other devices are seen');
    // The tablet is closed: it stays on the list of those seen a while ago
    others.last.connect.dispose();
    await waitReal(tester, () => mine!.recent.length == 1, why: 'one of them is seen as gone');
  }
  final size = combo.size;
  size.applyTo(tester.view);
  tester.platformDispatcher.textScaleFactorTestValue = combo.text;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  S.current = combo.vi ? 'vi' : 'en';
  _longRecap = backend.recap.days.length > RecapController.isolateRows;
  await tester.pump();
  await screen.open(tester, backend);
  return backend;
}

/// Whether the screen being drawn has more listening behind its Recap than is worked out on the spot.
bool _longRecap = false;

/// Lets what fades in, fade in.
Future<void> settleShot(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
  // A long Recap is worked out in an isolate, which comes in real time and not in the test's. No other screen waits: the time that
  // goes by meanwhile moves what wanders, like the colours behind the player. The page draws nothing while it works out another
  // period, so a few rounds are waited whatever it does
  for (var i = 0; _longRecap && i < 200 && (i < 30 || tester.binding.hasScheduledFrame); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}
