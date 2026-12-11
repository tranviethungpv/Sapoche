import 'widgets/liquid/glass_field.dart';
import 'widgets/liquid/glass_surfaces.dart';
import 'widgets/liquid/glass_snack_bar.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../data/account/account_client.dart';
import '../data/account/account_controller.dart';
import '../strings.dart';
import '../data/account/pairing.dart';
import 'sync_dialogs.dart';
import '../theme/theme.dart';
import 'widgets/motion.dart';
import 'widgets/spinner.dart';

/// What a failed account call says, in a few words.
String accountFailureText(AccountFailure? failure) => switch (failure) {
  AccountFailure.offline => S.accountOffline,
  AccountFailure.badToken => S.accountBadToken,
  AccountFailure.badSession => S.accountBadSession,
  AccountFailure.unavailable => S.accountUnavailable,
  AccountFailure.noServer => S.accountNoServer,
  AccountFailure.tooOften => S.accountTooOften,
  AccountFailure.cancelled => S.accountNoGoogle,
  AccountFailure.keyNotChanged => S.accountKeyNotChanged,
  _ => S.accountFailed,
};

void _say(BuildContext context, String text, {Duration duration = const Duration(seconds: 4)}) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(GlassSnackBar(content: Text(text), duration: duration));

/// Opens the Google window and signs in; when this phone syncs another library than the account's, the person chooses.
Future<void> signInWithGoogle(BuildContext context, AccountController account) async {
  final result = await account.signIn();
  if (!context.mounted) return;
  if (account.failure != null) {
    // Google cannot be had on this device (no Play Services, say): another device that is signed in can do it
    if (account.failure == AccountFailure.cancelled) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          GlassSnackBar(
            content: Text(accountFailureText(account.failure)),
            duration: const Duration(seconds: 10),
            action: SnackBarAction(label: S.accountUseAnother, onPressed: () => showPairingDialog(context, account)),
          ),
        );
    } else {
      // The way out takes a few steps to read, so this one stays longer
      _say(
        context,
        accountFailureText(account.failure),
        duration: Duration(seconds: account.failure == AccountFailure.noServer ? 12 : 4),
      );
    }
    return;
  }
  final held = result?.accountKey;
  if (result == null) return;
  if (result.outcome != AccountOutcome.otherLibrary || held == null) {
    _say(context, S.accountSignedIn);
    return;
  }
  final choice = await showDialog<bool>(
    context: context,
    animationStyle: Motion.dialog(context),
    builder: (context) => GlassAlertDialog(
      content: Text(S.accountOtherLibrary),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(S.cancel)),
        TextButton(key: const ValueKey('account-keep-mine'), onPressed: () => Navigator.pop(context, false), child: Text(S.accountKeepThis)),
        TextButton(key: const ValueKey('account-use-theirs'), onPressed: () => Navigator.pop(context, true), child: Text(S.accountCombine)),
      ],
    ),
  );
  if (choice == null) return;
  if (choice) {
    final failure = await account.useAccountLibrary(held);
    if (context.mounted && failure != null) _say(context, syncFailureText(failure));
  } else {
    await account.makeThisLibraryTheAccounts();
  }
  if (context.mounted) _say(context, S.accountSignedIn);
}

/// Asks, then runs [action] and says [done] when it worked.
Future<void> confirmAccountAction(
  BuildContext context, {
  required String question,
  required String action,
  required Future<bool> Function() run,
  String? done,
  AccountController? account,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    animationStyle: Motion.dialog(context),
    builder: (context) => GlassAlertDialog(
      content: Text(question),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(S.cancel)),
        DestructiveAction(child: TextButton(key: const ValueKey('account-confirm'), onPressed: () => Navigator.pop(context, true), child: Text(action))),
      ],
    ),
  );
  if (ok != true) return;
  final worked = await run();
  if (!context.mounted) return;
  if (!worked) {
    _say(context, accountFailureText(account?.failure));
  } else if (done != null) {
    _say(context, done);
  }
}

/// The code of a device that cannot sign in itself (a TV, a phone with no Google): the person enters it on a phone that is signed in.
/// The dialog closes by itself when that phone has left its session, and the person is told who is signed in.
Future<void> showPairingDialog(BuildContext context, AccountController account) async {
  final messenger = ScaffoldMessenger.of(context);
  final done = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    animationStyle: Motion.dialog(context),
    builder: (context) => _PairingDialog(account: account),
  );
  if (done == true) {
    messenger.showSnackBar(
      GlassSnackBar(
        content: Text(
          S.accountPairSignedInAs(account.name ?? account.email ?? ''),
        ),
      ),
    );
  }
}

class _PairingDialog extends StatefulWidget {
  const _PairingDialog({required this.account});

  final AccountController account;

  @override
  State<_PairingDialog> createState() => _PairingDialogState();
}

class _PairingDialogState extends State<_PairingDialog> {
  Pairing? _pairing;
  AccountFailure? _failure;

  @override
  void initState() {
    super.initState();
    unawaited(_new());
  }

  Future<void> _new() async {
    _pairing?.cancel();
    setState(() {
      _pairing = null;
      _failure = null;
    });
    try {
      final pairing = await widget.account.startPairing();
      if (!mounted) return pairing.dispose();
      pairing.addListener(() {
        if (!mounted) return;
        if (pairing.phase == PairPhase.signedIn) Navigator.of(context).pop(true);
        setState(() {});
      });
      setState(() => _pairing = pairing);
    } on AccountException catch (e) {
      if (mounted) setState(() => _failure = e.failure);
    }
  }

  @override
  void dispose() {
    _pairing?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final pairing = _pairing;
    final expired = pairing?.phase == PairPhase.expired;
    return GlassAlertDialog(
      title: Text(S.accountPairTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Three short steps, as the TV apps of others do it, and then the code
            for (final (i, step) in [S.accountPairStep1, S.accountPairStep2, S.accountPairStep3].indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: p.primaryContainer, shape: BoxShape.circle),
                      child: Text('${i + 1}', style: theme.labelMedium?.copyWith(color: p.onPrimaryContainer, fontWeight: FontWeight.w700)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(step, style: theme.bodyMedium)),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            if (_failure != null)
              Text(accountFailureText(_failure), style: theme.bodyMedium?.copyWith(color: p.error))
            else if (pairing == null)
              const Center(child: Spinner())
            else ...[
              // The code is read from across a room: large, in groups of four
              Center(
                child: Semantics(
                  label: pairing.code.split('').join(' '),
                  excludeSemantics: true,
                  child: Text(
                    pairing.code,
                    key: const ValueKey('pairing-code'),
                    style: theme.displaySmall?.copyWith(letterSpacing: 4, fontWeight: FontWeight.w800, color: expired ? p.textTertiary : p.text),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(expired ? S.accountPairExpired : S.accountPairWaiting, style: theme.bodyMedium?.copyWith(color: p.textSecondary)),
            ],
          ],
        ),
      ),
      actions: [
        if (expired || _failure != null) TextButton(key: const ValueKey('pairing-new'), onPressed: _new, child: Text(S.accountPairNew)),
        TextButton(key: const ValueKey('pairing-close'), onPressed: () => Navigator.of(context).pop(false), child: Text(S.close)),
      ],
    );
  }
}

/// The person types the code another device shows (a TV, a phone with no Google), and this device, which is signed in, signs that one in.
Future<void> showPairOtherDialog(BuildContext context, AccountController account) async {
  final messenger = ScaffoldMessenger.of(context);
  final controller = TextEditingController();
  final code = await showDialog<String>(
    context: context,
    animationStyle: Motion.dialog(context),
    builder: (context) => GlassAlertDialog(
      title: Text(S.accountPairOther),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(S.accountPairOtherHelp),
          const SizedBox(height: 16),
          GlassField(radius: 14, child: TextField(
            key: const ValueKey('pair-code'),
            controller: controller,
            autofocus: true,
            maxLength: 9,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(labelText: S.accountPairCode, counterText: ''),
            onSubmitted: (text) => Navigator.pop(context, text),
          )),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(S.cancel)),
        TextButton(key: const ValueKey('pair-send'), onPressed: () => Navigator.pop(context, controller.text), child: Text(S.accountPairSend)),
      ],
    ),
  );
  controller.dispose();
  if (code == null || code.trim().isEmpty) return;
  final ok = await account.pairOther(code);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      GlassSnackBar(
        content: Text(
          ok
              ? S.accountPairDone
              : (account.failure == AccountFailure.noCode
                    ? S.accountPairBad
                    : accountFailureText(account.failure)),
        ),
      ),
    );
}
