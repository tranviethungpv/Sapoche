import 'widgets/liquid/glass_field.dart';
import 'widgets/liquid/glass_surfaces.dart';

import 'package:flutter/material.dart';

import '../strings.dart';
import '../theme/theme.dart';
import 'scope.dart';
import 'widgets/avatars.dart';
import 'widgets/motion.dart';
import 'widgets/focus_nav.dart';

/// Lets the person change the name others see and the picture of themselves, in a room or not.
Future<void> showProfileSheet(BuildContext context) {
  // Looked up now, not in the builder: the builder runs again when the keyboard rises, and `context` may belong to a sheet closed by then
  final model = AppScope.of(context);
  return showGlassSheet<void>(
    context: context,
    sheetAnimationStyle: Motion.sheet(context),
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (_) => AppScope(model: model, child: const _ProfileSheet()),
  );
}

class _ProfileSheet extends StatefulWidget {
  const _ProfileSheet();

  @override
  State<_ProfileSheet> createState() => _ProfileSheetState();
}

class _ProfileSheetState extends State<_ProfileSheet> {
  TextEditingController? _name;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final room = AppScope.roomOf(context);
    _name ??= TextEditingController(
      text: room.snapshot.me?.name ?? room.profile.name ?? '',
    );
  }

  @override
  void dispose() {
    _name?.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    final model = AppScope.of(context);
    final bytes = await model.photoPicker();
    if (bytes == null) return;
    model.settings.avatar = bytes;
    // Theirs from now on: a sign-in does not put the account's photo over it
    model.settings.avatarFromAccount = false;
    model.room.shareAvatar(bytes);
  }

  void _save() {
    final name = _name!.text.trim();
    final room = AppScope.roomOf(context);
    if (name.isNotEmpty &&
        name != (room.snapshot.me?.name ?? room.profile.name)) {
      room.rename(name);
      AppScope.of(context).settings.nameFromAccount = false;
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final model = AppScope.of(context);
    final account = model.account;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Text(S.yourProfile, style: theme.titleLarge),
              ),
              const SizedBox(height: 16),
              ListenableBuilder(
                listenable: model.settings,
                builder: (context, _) => Column(
                  children: [
                    FocusTap(
                      key: const ValueKey('profile-photo'),
                      onTap: _choose,
                      child: Avatar(
                        name: _name!.text,
                        size: 96,
                        image: model.settings.avatar,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        TextButton(
                          key: const ValueKey('profile-choose'),
                          onPressed: _choose,
                          child: Text(S.choosePhoto),
                        ),
                        if (model.settings.avatar != null)
                          TextButton(
                            key: const ValueKey('profile-remove'),
                            onPressed: () {
                              model.settings.avatar = null;
                              model.settings.avatarFromAccount = false;
                              model.room.shareAvatar(null);
                            },
                            child: Text(S.removePhoto),
                          ),
                      ],
                    ),
                    Text(
                      S.photoOnlyHere,
                      textAlign: TextAlign.center,
                      style: theme.bodySmall?.copyWith(color: p.textTertiary),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              GlassField(radius: 14, child: TextField(
                key: const ValueKey('profile-name'),
                controller: _name,
                maxLength: 24,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: S.yourName,
                  counterText: '',
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _save(),
              )),
              // What was set here only applies on this phone; the account's own are one touch away
              if (account != null && account.signedIn && !(model.accountProfile?.isAccounts ?? true))
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    key: const ValueKey('profile-use-google'),
                    onPressed: () async {
                      final room = model.room;
                      await model.accountProfile!.useAccount(name: account.name, photoUrl: account.photoUrl);
                      if (mounted) _name!.text = room.snapshot.me?.name ?? room.profile.name ?? _name!.text;
                    },
                    child: Text(S.accountUseGoogleProfile),
                  ),
                ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  key: const ValueKey('profile-save'),
                  onPressed: _save,
                  child: Text(S.save),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
