import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_log.dart';
import '../strings.dart';
import 'widgets/text_dialog.dart';

/// The text on the clipboard, empty when there is none, or null when it cannot be read: a browser may refuse, or ask the
/// person, who says no.
Future<String?> clipboardText() async {
  try {
    return (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
  } on PlatformException catch (e) {
    AppLog.w('ui', 'the clipboard could not be read: ${e.code}');
    return null;
  }
}

/// The link the person was sent to set the server up: the one on the clipboard, or where that cannot be read, the one they
/// paste themselves into a field. Null when they cancel.
Future<String?> pastedSetupLink(BuildContext context) async {
  final text = await clipboardText();
  if (text != null || !context.mounted) return text;
  return showTextDialog(
    context,
    title: S.setupPaste,
    hint: S.pasteLink,
    maxLength: 400,
    capitalization: TextCapitalization.none,
    helper: (_) => S.clipboardRefused,
  );
}
