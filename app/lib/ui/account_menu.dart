import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'widgets/liquid/glass_surfaces.dart';

import 'package:flutter/material.dart';

import '../data/account/account_controller.dart';
import '../strings.dart';
import '../theme/theme.dart';
import 'account_dialogs.dart';
import 'google_web_button.dart';
import 'home_shell.dart';
import 'profile_sheet.dart';
import 'scope.dart';
import 'settings_page.dart' show SettingsTopic, openSettings;
import 'widgets/avatars.dart';
import 'widgets/focus_nav.dart';
import 'widgets/motion.dart';
import 'widgets/sheet_tile.dart';
import 'widgets/spinner.dart';

/// The person at a glance: their photo, or the first letter of their name; a plain outline of a person while the app is
/// used as a guest, with no name and no photo to show. Round, [size] dp across.
class AccountAvatar extends StatelessWidget {
  const AccountAvatar({super.key, this.size = 32});

  final double size;

  @override
  Widget build(BuildContext context) {
    final model = AppScope.of(context);
    final account = model.account;
    return ListenableBuilder(
      listenable: Listenable.merge([model.settings, model.room, ?account]),
      builder: (context, _) {
        final name =
            model.room.snapshot.me?.name ?? model.room.profile.name ?? '';
        final photo = model.settings.avatar;
        // A guest has the outline of a person, whatever name the phone goes by: only a picture they chose takes its place
        final signedIn = account?.signedIn ?? false;
        final label = !signedIn
            ? ''
            : (name.isNotEmpty ? name : (account?.name ?? account?.email ?? ''));
        if (photo != null || label.isNotEmpty) {
          return Avatar(name: label, size: size, image: photo);
        }
        final p = context.palette;
        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: p.veil,
            border: Border.all(color: p.textTertiary),
          ),
          child: Icon(
            Icons.person_outline_rounded,
            size: size * 0.6,
            color: p.textSecondary,
          ),
        );
      },
    );
  }
}

/// What the person goes by: the name they gave this phone, else the account's; a guest is told as one.
String accountName(AppModel model) {
  final account = model.account;
  if (!(account?.signedIn ?? false)) return S.accountGuest;
  final name = model.room.snapshot.me?.name ?? model.room.profile.name ?? '';
  return name.isNotEmpty ? name : (account!.name ?? account.email ?? '');
}

/// The avatar as a button, at the top of the pages: it opens the account menu, which is where Settings is. A dot on it
/// while a newer version of the app is waiting. A touch answers in 48 dp, the avatar is drawn smaller.
class AccountButton extends StatelessWidget {
  const AccountButton({super.key, this.extent = 48, this.size = 40});

  /// The side of the place that answers a touch.
  final double extent;

  /// The side of the avatar: as high as the Room chip beside it (40 dp).
  final double size;

  @override
  Widget build(BuildContext context) {
    final model = AppScope.of(context);
    final p = context.palette;
    return Builder(
      builder: (button) => IconButton(
        key: const ValueKey('account-button'),
        onPressed: () => showAccountMenu(button),
        tooltip: S.accountMenu,
        style: IconButton.styleFrom(
          fixedSize: Size.square(extent),
          minimumSize: Size.square(extent),
          padding: EdgeInsets.zero,
          shape: const CircleBorder(),
        ),
        icon: ListenableBuilder(
          listenable: model.update,
          builder: (context, _) => Badge(
            key: const ValueKey('update-dot'),
            smallSize: 9,
            backgroundColor: p.primary,
            isLabelVisible: model.update.info.hasUpdate,
            child: AccountAvatar(size: size),
          ),
        ),
      ),
    );
  }
}

enum _Choice { signIn, profile, backup, settings, signOut }

/// Opens the account menu from [button]: a sheet from the bottom, or beside a sidebar a small menu under the button.
Future<void> showAccountMenu(BuildContext button) async {
  final model = AppScope.of(button);
  final _Choice? choice;
  // Where there is a sidebar the account is in it, or in the corner of a page as wide as a tablet's
  if (HomeShell.hasPlayerBarOf(button)) {
    final box = button.findRenderObject() as RenderBox;
    final overlay =
        Navigator.of(
              button,
              rootNavigator: true,
            ).overlay!.context.findRenderObject()
            as RenderBox;
    final at = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
    choice = await showMenu<_Choice>(
      context: button,
      useRootNavigator: true,
      popUpAnimationStyle: Motion.dialog(button),
      color: Colors.transparent,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      position: RelativeRect.fromRect(at, Offset.zero & overlay.size),
      items: glassMenu([_MenuEntry(model)]),
    );
  } else {
    focusFirstOfNewRoute();
    choice = await showGlassSheet<_Choice>(
      context: button,
      sheetAnimationStyle: Motion.sheet(button),
      useRootNavigator: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 480),
      builder: (_) => AppScope(
        model: model,
        child: const SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: _AccountBody(),
          ),
        ),
      ),
    );
  }
  if (choice == null || !button.mounted) return;
  switch (choice) {
    case _Choice.signIn:
      await signInWithGoogle(button, model.account!);
    case _Choice.profile:
      await editProfile(button);
    case _Choice.backup:
      await openSettings(button, topic: SettingsTopic.backup);
    case _Choice.settings:
      await openSettings(button);
    case _Choice.signOut:
      await confirmAccountAction(
        button,
        question: S.accountSignOutQuestion,
        action: S.accountSignOut,
        run: () async {
          await model.account!.signOut();
          return true;
        },
      );
  }
}

/// Lets the person change the name and photo of this phone. Signed in, they are told first, once, that what they set here
/// only applies on this phone: the account's own name and photo stay what Google says, and so do the other devices'.
Future<void> editProfile(BuildContext context) async {
  final model = AppScope.of(context);
  if ((model.account?.signedIn ?? false) && !model.settings.profileNoticeSeen) {
    final go = await showDialog<bool>(
      context: context,
      animationStyle: Motion.dialog(context),
      builder: (context) => GlassAlertDialog(
        title: Text(S.accountChangeTitle),
        content: Text(S.accountChangeBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(S.cancel),
          ),
          TextButton(
            key: const ValueKey('profile-notice-continue'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(S.accountContinue),
          ),
        ],
      ),
    );
    if (go != true || !context.mounted) return;
    model.settings.profileNoticeSeen = true;
  }
  await showProfileSheet(context);
}

/// The menu as a sheet's contents or a popup's: who this is, a way to sign in for a guest, and the places to go.
class _AccountBody extends StatelessWidget {
  const _AccountBody();

  @override
  Widget build(BuildContext context) {
    final model = AppScope.of(context);
    final account = model.account;
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: Listenable.merge([
        model.settings,
        model.room,
        model.update,
        ?account,
        ?model.sync,
      ]),
      builder: (context, _) {
        final signedIn = account?.signedIn ?? false;
        final name =
            model.room.snapshot.me?.name ?? model.room.profile.name ?? '';
        final title = accountName(model);
        final canSync =
            model.sync != null && model.room.profile.configured && signedIn;
        void pick(_Choice choice) => Navigator.of(context).pop(choice);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
              child: Row(
                children: [
                  const AccountAvatar(size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.titleMedium,
                        ),
                        Text(
                          signedIn
                              ? (account!.email ?? '')
                              : (name.isEmpty
                                    ? S.accountNotSignedIn
                                    : '$name · ${S.accountNotSignedIn}'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.bodySmall?.copyWith(
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (!signedIn && account != null) ...[
              SignInControl(
                key: const ValueKey('account-menu-sign-in'),
                account: account,
                onPressed: () => pick(_Choice.signIn),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
                child: Text(
                  S.accountMenuGuestHelp,
                  style: theme.bodySmall?.copyWith(color: p.textSecondary),
                ),
              ),
            ],
            SheetTile(
              tall: true,
              key: const ValueKey('account-menu-profile'),
              icon: CupertinoIcons.pencil,
              title: S.accountNameAndPhoto,
              // Signed in: where the name and photo come from; a guest: the name the phone goes by
              help: signedIn
                  ? (model.accountProfile?.isAccounts ?? false
                        ? S.accountFromGoogle
                        : S.accountOnlyHere)
                  : (name.isEmpty ? null : name),
              chevron: true,
              onTap: () => pick(_Choice.profile),
            ),
            if (canSync)
              SheetTile(
              tall: true,
                key: const ValueKey('account-menu-backup'),
                icon: Icons.cloud_done_outlined,
                title: S.syncTitle,
                help: account!.serverHoldsKey ? S.accountLibrarySaved : null,
                chevron: true,
                onTap: () => pick(_Choice.backup),
              ),
            SheetTile(
              tall: true,
              key: const ValueKey('account-menu-settings'),
              icon: CupertinoIcons.gear,
              title: S.settingsTitle,
              help: model.update.info.hasUpdate
                  ? S.updateAvailable(model.update.info.version ?? '')
                  : null,
              chevron: true,
              onTap: () => pick(_Choice.settings),
            ),
            if (signedIn)
              SheetTile(
              tall: true,
                key: const ValueKey('account-menu-sign-out'),
                icon: CupertinoIcons.square_arrow_right,
                title: S.accountSignOut,
                onTap: () => pick(_Choice.signOut),
              ),
          ],
        );
      },
    );
  }
}

/// The way to sign in: the button of the app, or on the web the one Google draws (the profile then reaches the account by itself,
/// so [onPressed] is not used there).
class SignInControl extends StatelessWidget {
  const SignInControl({super.key, required this.account, required this.onPressed});

  final AccountController account;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    if (!account.signsInByButton) return SignInButton(account: account, onPressed: onPressed);
    return FutureBuilder<void>(
      future: account.buttonReady,
      builder: (context, ready) => ready.connectionState == ConnectionState.done
          ? Center(child: SizedBox(height: 44, child: googleWebButton()))
          : const SizedBox(height: 44),
    );
  }
}

/// "Sign in with Google": a plain white button as Google's guidelines have it, with its colours in the G.
class SignInButton extends StatelessWidget {
  const SignInButton({
    super.key,
    required this.account,
    required this.onPressed,
  });

  final AccountController account;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final busy = account.phase == AccountPhase.signingIn;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: FilledButton(
        onPressed: busy ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: const Color(0xFF1F1F1F),
          disabledBackgroundColor: Colors.white54,
          minimumSize: const Size(0, 48),
          shape: const StadiumBorder(),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy)
              const SizedBox.square(
                dimension: 18,
                child: Spinner(),
              )
            else
              const _GoogleG(),
            const SizedBox(width: 10),
            // Larger text wraps rather than being cut
            Flexible(
              child: Text(
                busy ? S.accountSigningIn : S.accountSignIn,
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The G of Google, in its four colours, drawn here so that no image has to ship for it.
class _GoogleG extends StatelessWidget {
  const _GoogleG();

  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: 20,
    child: CustomPaint(painter: _GPainter()),
  );
}

class _GPainter extends CustomPainter {
  const _GPainter();

  static const _blue = Color(0xFF4285F4);
  static const _green = Color(0xFF34A853);
  static const _yellow = Color(0xFFFBBC05);
  static const _red = Color(0xFFEA4335);

  /// The four pieces of Google's G, on a grid of 24.
  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 24;
    canvas.drawPath(
      Path()
        ..moveTo(22 * k, 12.2 * k)
        ..cubicTo(22 * k, 11.5 * k, 21.9 * k, 10.9 * k, 21.8 * k, 10.3 * k)
        ..lineTo(12 * k, 10.3 * k)
        ..lineTo(12 * k, 13.9 * k)
        ..lineTo(17.6 * k, 13.9 * k)
        ..arcToPoint(
          Offset(15.5 * k, 17 * k),
          radius: Radius.elliptical(4.8 * k, 4.8 * k),
          rotation: 0.0,
          largeArc: false,
          clockwise: true,
        )
        ..lineTo(15.5 * k, 19.6 * k)
        ..lineTo(18.9 * k, 19.6 * k)
        ..cubicTo(20.9 * k, 17.8 * k, 22 * k, 15.1 * k, 22 * k, 12.2 * k)
        ..close(),
      Paint()..color = _blue,
    );
    canvas.drawPath(
      Path()
        ..moveTo(12 * k, 22.5 * k)
        ..cubicTo(14.8 * k, 22.5 * k, 17.2 * k, 21.6 * k, 18.9 * k, 20 * k)
        ..lineTo(15.5 * k, 17.4 * k)
        ..cubicTo(14.6 * k, 18 * k, 13.4 * k, 18.4 * k, 12 * k, 18.4 * k)
        ..cubicTo(9.3 * k, 18.4 * k, 7 * k, 16.6 * k, 6.2 * k, 14.1 * k)
        ..lineTo(2.7 * k, 14.1 * k)
        ..lineTo(2.7 * k, 16.8 * k)
        ..arcToPoint(
          Offset(12 * k, 22.5 * k),
          radius: Radius.elliptical(10.5 * k, 10.5 * k),
          rotation: 0.0,
          largeArc: false,
          clockwise: false,
        )
        ..close(),
      Paint()..color = _green,
    );
    canvas.drawPath(
      Path()
        ..moveTo(6.2 * k, 14.1 * k)
        ..arcToPoint(
          Offset(6.2 * k, 9.9 * k),
          radius: Radius.elliptical(6.3 * k, 6.3 * k),
          rotation: 0.0,
          largeArc: false,
          clockwise: true,
        )
        ..lineTo(6.2 * k, 7.2 * k)
        ..lineTo(2.7 * k, 7.2 * k)
        ..arcToPoint(
          Offset(2.7 * k, 16.8 * k),
          radius: Radius.elliptical(10.5 * k, 10.5 * k),
          rotation: 0.0,
          largeArc: false,
          clockwise: false,
        )
        ..lineTo(6.2 * k, 14.1 * k)
        ..close(),
      Paint()..color = _yellow,
    );
    canvas.drawPath(
      Path()
        ..moveTo(12 * k, 5.9 * k)
        ..cubicTo(13.5 * k, 5.9 * k, 14.9 * k, 6.4 * k, 16 * k, 7.5 * k)
        ..lineTo(19 * k, 4.5 * k)
        ..arcToPoint(
          Offset(2.7 * k, 7.2 * k),
          radius: Radius.elliptical(10.5 * k, 10.5 * k),
          rotation: 0.0,
          largeArc: false,
          clockwise: false,
        )
        ..lineTo(6.2 * k, 9.9 * k)
        ..cubicTo(7 * k, 7.7 * k, 9.3 * k, 5.9 * k, 12 * k, 5.9 * k)
        ..close(),
      Paint()..color = _red,
    );
  }

  @override
  bool shouldRepaint(_GPainter old) => false;
}

/// The menu as a popup beside a sidebar: the same contents as the sheet, in a menu of its own.
class _MenuEntry extends PopupMenuEntry<_Choice> {
  const _MenuEntry(this.model);

  final AppModel model;

  static const width = 300.0;

  @override
  double get height => 200;

  @override
  bool represents(_Choice? value) => false;

  @override
  State<_MenuEntry> createState() => _MenuEntryState();
}

class _MenuEntryState extends State<_MenuEntry> {
  @override
  Widget build(BuildContext context) => SizedBox(
    width: _MenuEntry.width,
    child: AppScope(
      model: widget.model,
      child: const Padding(
        padding: EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: _AccountBody(),
      ),
    ),
  );
}
