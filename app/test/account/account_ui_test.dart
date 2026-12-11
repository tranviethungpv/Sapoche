import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:sapoche/ui/widgets/liquid/glass_switch.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:sapoche/data/account/account_client.dart';
import 'package:sapoche/data/account/account_controller.dart';
import 'package:sapoche/data/account/account_profile.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/tv_mode.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/home_page.dart';
import 'package:sapoche/ui/settings_page.dart' show SettingsPage;
import 'package:sapoche/ui/account_menu.dart' show AccountAvatar;

import '../fake_backend.dart';
import '../landscape_test.dart' show resize;
import '../pump_app.dart';
import '../sync/sync_harness.dart';
import 'account_test.dart' show FakeAccounts, FakeGoogle, MemoryAccountStore;

/// A small picture, as Google's server would send one.
Uint8List photo() => Uint8List.fromList(img.encodePng(img.Image(width: 16, height: 16)));

void main() {
  late FakeAccounts accounts;
  late FakeGoogle google;
  late AccountController account;
  late AccountProfile profile;
  var photosAsked = <Uri>[];
  Uint8List? photoToGive;

  setUp(() {
    accounts = FakeAccounts();
    google = FakeGoogle()..next = 'ann';
    photosAsked = [];
    photoToGive = photo();
  });

  /// The app with an account that is not signed in, and the name and photo of the account wired as in `main.dart`.
  Future<(FakeBackend, AppModelHandles)> open(WidgetTester tester, {Map<String, Object> prefs = const {}, bool tv = false}) async {
    final phone = Phone('A', FakeServer(), Clock());
    account = AccountController(
      client: AccountClient(server: () => 'https://server.example', headers: () async => const {}, client: accounts.client),
      store: MemoryAccountStore(),
      google: google,
      sync: phone.sync,
      onProfile: (name, photo) => profile.adopt(name: name, photoUrl: photo),
      onSignedOut: () => profile.release(),
    );
    final (backend, _) = await pumpApp(
      tester,
      listen: false,
      prefs: prefs,
      account: account,
      sync: phone.sync,
      accountProfile: (room, settings) => profile = AccountProfile(
        room: room,
        settings: settings,
        fetch: (url) async {
          photosAsked.add(url);
          return photoToGive;
        },
      ),
    );
    if (tv) {
      // The window of a TV before anything is drawn in it, as the TV tests do
      addTearDown(() {
        Tv.mode = TvMode.auto;
        Tv.device = false;
      });
      await resize(tester, 1920, 1080);
    }
    backend.emit(const StateEvent(RoomSnapshot()));
    backend.emit(const LibraryEvent());
    await tester.pumpAndSettle();
    return (backend, AppModelHandles(account, profile));
  }

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('account-button')).first);
    await tester.pumpAndSettle();
  }

  testWidgets('a guest has the avatar of a guest, and the menu offers to sign in, with Settings under it', (tester) async {
    await open(tester);
    expect(find.byKey(const ValueKey('account-button')), findsOneWidget);
    await openMenu(tester);
    expect(find.text(S.accountGuest), findsOneWidget);
    expect(find.textContaining(S.accountNotSignedIn), findsOneWidget);
    // The phone goes by a name still: it is under the guest, and under Name and photo
    expect(find.text('Anna'), findsOneWidget);
    expect(find.byKey(const ValueKey('account-menu-sign-in')), findsOneWidget);
    expect(find.byKey(const ValueKey('account-menu-sign-out')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('account-menu-settings')));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsOneWidget);
    // At the top of the settings: the same guest, with the way to sign in
    expect(find.text(S.accountGuest), findsOneWidget);
    expect(find.byKey(const ValueKey('account-sign-in')), findsOneWidget);
  });

  testWidgets('signing in puts the name and photo of Google to use, and the menu then says who is signed in', (tester) async {
    await open(tester);
    await tester.runAsync(() async {
      await account.signIn();
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(account.signedIn, isTrue);
    expect(photosAsked, hasLength(1));
    await openMenu(tester);
    expect(find.text('ann@example.com'), findsOneWidget);
    expect(find.byKey(const ValueKey('account-menu-sign-out')), findsOneWidget);
    expect(find.byKey(const ValueKey('account-menu-sign-in')), findsNothing);
    // This phone already goes by a name: it is kept. The picture came from Google, cut square, and was kept
    expect(profile.settings.nameFromAccount, isFalse);
    expect(profile.settings.avatarFromAccount, isTrue);
    expect(profile.settings.avatar, isNotNull);
  });

  testWidgets('signing out from the menu asks first, and the guest comes back', (tester) async {
    await open(tester);
    await tester.runAsync(() async {
      await account.signIn();
    });
    await tester.pumpAndSettle();
    await openMenu(tester);
    await tester.tap(find.byKey(const ValueKey('account-menu-sign-out')));
    await tester.pumpAndSettle();
    expect(account.signedIn, isTrue, reason: 'it asks first');
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('account-confirm')));
    });
    await tester.pumpAndSettle();
    expect(account.signedIn, isFalse);
  });

  testWidgets('signing out takes the photo of the account off the phone, but not one the person chose', (tester) async {
    await open(tester);
    await tester.runAsync(() async {
      await account.signIn();
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(profile.settings.avatar, isNotNull);
    await tester.runAsync(() => account.signOut());
    await tester.pumpAndSettle();
    expect(profile.settings.avatar, isNull);
    expect(profile.settings.avatarFromAccount, isFalse);

    // A photo of their own is theirs, signed in or out
    profile.settings.avatar = photo();
    profile.settings.avatarFromAccount = false;
    await tester.runAsync(() async {
      await account.signIn();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await account.signOut();
    });
    expect(profile.settings.avatar, isNotNull);
  });

  testWidgets('changing the name or photo is said once to apply on this phone only, then goes straight to the sheet', (tester) async {
    await open(tester);
    await tester.runAsync(() async {
      await account.signIn();
    });
    await tester.pumpAndSettle();
    await openMenu(tester);
    await tester.tap(find.byKey(const ValueKey('account-menu-profile')));
    await tester.pumpAndSettle();
    expect(find.text(S.accountChangeTitle), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-name')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('profile-notice-continue')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('profile-name')), findsOneWidget);
    // A name of one's own is theirs from now on, and the way back to Google's is offered
    await tester.enterText(find.byKey(const ValueKey('profile-name')), 'Annie');
    await tester.tap(find.byKey(const ValueKey('profile-save')));
    await tester.pumpAndSettle();
    expect(profile.settings.nameFromAccount, isFalse);
    // Second time: no notice
    await openMenu(tester);
    await tester.tap(find.byKey(const ValueKey('account-menu-profile')));
    await tester.pumpAndSettle();
    expect(find.text(S.accountChangeTitle), findsNothing);
    expect(find.byKey(const ValueKey('profile-use-google')), findsOneWidget);
  });

  testWidgets('a guest changes the name with no notice', (tester) async {
    await open(tester);
    await openMenu(tester);
    await tester.tap(find.byKey(const ValueKey('account-menu-profile')));
    await tester.pumpAndSettle();
    expect(find.text(S.accountChangeTitle), findsNothing);
    expect(find.byKey(const ValueKey('profile-name')), findsOneWidget);
  });

  testWidgets('a signed-in person sees the account at the top of the settings, which opens its page', (tester) async {
    await open(tester);
    await tester.runAsync(() async {
      await account.signIn();
    });
    await tester.pumpAndSettle();
    await openSettingsViaAccount(tester);
    expect(find.byKey(const ValueKey('settings-account')), findsOneWidget);
    expect(find.text('ann@example.com'), findsOneWidget);
    expect(find.byKey(const ValueKey('account-sign-in')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('settings-account')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('account-privacy-extra')), findsOneWidget, reason: 'the choice about the key is one page further, in plain words');
    expect(find.byKey(const ValueKey('account-private')), findsNothing);
    expect(find.byKey(const ValueKey('account-sign-out')), findsOneWidget);
    expect(find.byKey(const ValueKey('account-sign-out-all')), findsOneWidget);
    expect(find.byKey(const ValueKey('account-delete')), findsOneWidget);
    // The icon takes the colour of the theme like the others in the card, not a red of its own
    Color? icon(String key) => tester
        .widget<Icon>(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(Icon)).first)
        .color;
    expect(icon('account-delete'), icon('account-sign-out'));
  });

  group('signing in a device from another', () {
    /// A phone that is already signed in with the same fake server.
    Future<AccountController> signedInPhone() async {
      final other = Phone('B', FakeServer(), Clock());
      final controller = AccountController(
        client: AccountClient(server: () => 'https://server.example', headers: () async => const {}, client: accounts.client),
        store: MemoryAccountStore(),
        google: google,
        sync: other.sync,
      );
      await controller.signIn();
      return controller;
    }

    testWidgets('a guest asks for a code, shows it, and is signed in when a phone has given it', (tester) async {
      await open(tester);
      await openSettingsViaAccount(tester);
      await tester.tap(find.byKey(const ValueKey('account-pair-from-device')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final code = tester.widget<Text>(find.byKey(const ValueKey('pairing-code'))).data!;
      expect(code, matches(RegExp(r'^[A-Z0-9]{4}-[A-Z0-9]{4}$')));
      expect(find.text(S.accountPairWaiting), findsOneWidget);

      await tester.runAsync(() async {
        final phone = await signedInPhone();
        expect(await phone.pairOther(code), isTrue);
      });
      // The device polls every two seconds
      await tester.pump(const Duration(seconds: 3));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();
      expect(account.signedIn, isTrue);
      expect(find.byKey(const ValueKey('pairing-code')), findsNothing);
      expect(find.text(S.accountPairSignedInAs('Name of ann')), findsOneWidget);
    });

    testWidgets('a TV has no Google window: its card offers the code, not the button', (tester) async {
      await open(tester, prefs: {'tv_mode': 'on'}, tv: true);
      expect(find.byKey(const ValueKey('account-button')), findsNothing, reason: 'the rail of a TV has Settings of its own');
      await tester.tap(find.byIcon(CupertinoIcons.gear).first);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('account-pair')), findsOneWidget);
      expect(find.byKey(const ValueKey('account-sign-in')), findsNothing);
      expect(find.byKey(const ValueKey('account-pair-from-device')), findsNothing, reason: 'not twice');
    });

    testWidgets('a code that runs out is said so, and a new one can be had', (tester) async {
      await open(tester);
      await openSettingsViaAccount(tester);
      await tester.tap(find.byKey(const ValueKey('account-pair-from-device')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      accounts.pairs.clear();
      await tester.pump(const Duration(seconds: 3));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      expect(find.text(S.accountPairExpired), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pairing-new')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text(S.accountPairWaiting), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pairing-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pairing-code')), findsNothing);
    });

    testWidgets('a signed-in person enters the code of another device on the Account page', (tester) async {
      await open(tester);
      await tester.runAsync(() async {
        await account.signIn();
      });
      await tester.pumpAndSettle();
      // Another device asks for a code
      final tv = await tester.runAsync(() async {
        final other = Phone('TV', FakeServer(), Clock());
        final controller = AccountController(
          client: AccountClient(server: () => 'https://server.example', headers: () async => const {}, client: accounts.client),
          store: MemoryAccountStore(),
          google: google,
          sync: other.sync,
        );
        return (controller, await controller.startPairing(every: const Duration(hours: 1)));
      });
      await openSettingsViaAccount(tester);
      await tester.tap(find.byKey(const ValueKey('settings-account')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('account-pair-other')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('pair-code')), 'zzzz-2222');
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('pair-send')));
      });
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
      expect(find.text(S.accountPairBad), findsOneWidget, reason: 'a code nobody asked for');

      await tester.tap(find.byKey(const ValueKey('account-pair-other')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('pair-code')), tv!.$2.code);
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('pair-send')));
      });
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
      expect(find.text(S.accountPairDone), findsOneWidget);
      tv.$2.dispose();
    });
  });

  testWidgets('Extra privacy: only the person reads their music, and the backup code is shown at once and cannot be put off', (tester) async {
    await open(tester);
    await tester.runAsync(() async {
      await account.signIn();
    });
    await tester.pumpAndSettle();
    await openSettingsViaAccount(tester);
    await tester.tap(find.byKey(const ValueKey('settings-account')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('account-privacy-extra')));
    await tester.pumpAndSettle();
    // Off by default: new devices just sign in
    expect(tester.widget<GlassSwitch>(find.byType(GlassSwitch)).value, isFalse);
    expect(find.text(S.accountPrivateOffSub), findsOneWidget);
    expect(find.text(S.accountPrivateHelp), findsOneWidget);
    expect(account.serverHoldsKey, isTrue);
    // No word of keys on the page
    expect(find.textContaining('key'), findsNothing);
    expect(find.textContaining('server'), findsNothing);

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('account-private')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(account.serverHoldsKey, isFalse);
    expect(accounts.keys['ann'], isNull);
    expect(find.text(S.syncRecoveryHelp), findsOneWidget, reason: 'the backup code is shown with what it is for');
  });

  group('the name and photo of an account', () {
    testWidgets('a name and photo the person chose are not replaced by a sign-in, but are when asked for', (tester) async {
      final (backend, _) = await open(tester);
      await tester.runAsync(() async {
        await profile.room.rename('Own');
        profile.settings.avatar = photo();
        profile.settings.avatarFromAccount = false;
        profile.settings.nameFromAccount = false;
        await profile.adopt(name: 'Google', photoUrl: 'https://lh3.example/a=s96-c');
      });
      expect(photosAsked, isEmpty);
      expect(backend.calls, isNot(contains('rename Google')));
      await tester.runAsync(() => profile.useAccount(name: 'Google', photoUrl: 'https://lh3.example/a=s96-c'));
      expect(backend.calls, contains('rename Google'));
      expect(profile.settings.nameFromAccount, isTrue);
      expect(profile.settings.avatarFromAccount, isTrue);
    });

    testWidgets('a name and photo of the last account give way to the next one, and a photo that is gone goes with it', (tester) async {
      final (backend, _) = await open(tester);
      profile.settings.nameFromAccount = true;
      await tester.runAsync(() async {
        await profile.adopt(name: 'First', photoUrl: 'https://lh3.example/a=s96-c');
        expect(profile.settings.avatar, isNotNull);
        await profile.adopt(name: 'Second', photoUrl: null);
      });
      expect(backend.calls, contains('rename Second'));
      expect(profile.settings.avatar, isNull);
      expect(profile.settings.avatarFromAccount, isFalse);
    });

    testWidgets('a photo that cannot be had leaves the phone as it was', (tester) async {
      await open(tester);
      photoToGive = null;
      await tester.runAsync(() => profile.adopt(name: 'Ann', photoUrl: 'https://lh3.example/a=s96-c'));
      expect(profile.settings.avatar, isNull);
      expect(profile.settings.avatarFromAccount, isFalse);
    });

    test('the photo is asked for at the size the avatar is drawn', () {
      expect(AccountProfile.sizedPhoto('https://lh3.example/a/xyz=s96-c').toString(), 'https://lh3.example/a/xyz=s256-c');
      expect(AccountProfile.sizedPhoto('https://lh3.example/a/xyz').toString(), 'https://lh3.example/a/xyz');
    });
  });

  group('the greeting at the top of Home', () {
    // A window of [width] dp, the text [scale] times as big, in [language]
    Future<void> at(WidgetTester tester, double width, {double scale = 1, String language = 'en'}) async {
      await open(tester);
      S.current = language;
      tester.view.physicalSize = Size(width * 2, 1600);
      tester.view.devicePixelRatio = 2;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
    }

    for (final (width, scale, language) in [
      (320.0, 1.0, 'en'),
      (320.0, 1.0, 'vi'),
      (360.0, 1.0, 'en'),
      (360.0, 1.0, 'vi'),
      (411.0, 1.0, 'vi'),
      (360.0, 2.0, 'en'),
      (360.0, 2.0, 'vi'),
    ]) {
      testWidgets('is whole, with the chip and the avatar in reach, at $width dp, text x$scale, $language', (tester) async {
        await at(tester, width, scale: scale, language: language);
        expect(tester.takeException(), isNull);
        final heading = find.descendant(
          of: find.byType(HomePage),
          matching: find.text(S.tabHome),
        );
        final paragraph = tester.renderObject<RenderParagraph>(heading);
        expect(paragraph.didExceedMaxLines, isFalse, reason: 'it is never cut');
        // Nor does it spill out of the window
        expect(tester.getRect(heading).right, lessThanOrEqualTo(width));
        // The avatar and the chip are inside the window
        for (final key in [const ValueKey('account-button')]) {
          final box = tester.getRect(find.byKey(key));
          expect(box.right, lessThanOrEqualTo(width + 0.01));
          expect(box.width, greaterThanOrEqualTo(48));
        }
        expect(find.byType(AccountAvatar), findsWidgets);
      });
    }
  });
}

/// What a test needs to reach: the account, and what it does to the name and photo.
class AppModelHandles {
  const AppModelHandles(this.account, this.profile);

  final AccountController account;
  final AccountProfile profile;
}
