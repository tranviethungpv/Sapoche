import 'package:flutter/widgets.dart';
import 'package:google_sign_in_web/web_only.dart' as web;

import '../strings.dart';

/// The button Google draws, as its guidelines have it: the web has no other way to ask for the account.
Widget googleWebButton() => web.renderButton(
  configuration: web.GSIButtonConfiguration(
    type: web.GSIButtonType.standard,
    theme: web.GSIButtonTheme.outline,
    size: web.GSIButtonSize.large,
    text: web.GSIButtonText.signinWith,
    shape: web.GSIButtonShape.pill,
    minimumWidth: 240,
    // Google draws the words in this language, not the browser's
    locale: S.current,
  ),
);
