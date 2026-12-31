import 'package:flutter/material.dart';

import '../data/calm.dart';
import '../theme/palette.dart';
import '../theme/theme.dart';
import 'scope.dart';

Color? _accent;
EffectsLevel? _effects;
ThemeData? _made;

/// The theme of what is dark in either theme of the app, the player and the chat: the one around [context] when that is
/// dark, else a dark one in the person's accent. Kept, and made again only when the accent or the effects level changes,
/// so that what is under it is not built anew each time.
ThemeData alwaysDark(BuildContext context) {
  final theme = Theme.of(context);
  if (theme.brightness == Brightness.dark) return theme;
  final accent = AppScope.of(context).settings.accent;
  final effects = Calm.level.value;
  final made = _made;
  if (made != null && _accent == accent && _effects == effects) return made;
  _accent = accent;
  _effects = effects;
  return _made = buildTheme(
    Palette.forAccent(accent, Brightness.dark),
    effects: effects,
  );
}
