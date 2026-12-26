import 'widgets/liquid/glass_field.dart';
import 'widgets/liquid/glass_surfaces.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../strings.dart';
import 'clipboard_text.dart';
import 'widgets/motion.dart';

/// Asks for a room code. Gives back the six characters, or null when closed. A code on the clipboard is filled in.
Future<String?> showCodeSheet(BuildContext context) =>
    showGlassSheet<String>(
      useRootNavigator: true,
      context: context,
      sheetAnimationStyle: Motion.sheet(context),
      isScrollControlled: true,
      builder: (_) => const CodeSheet(),
    );

class CodeSheet extends StatefulWidget {
  const CodeSheet({super.key});

  @override
  State<CodeSheet> createState() => _CodeSheetState();
}

class _CodeSheetState extends State<CodeSheet> {
  static const _length = 6;
  final _code = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    // A code on the clipboard is the common case: offer it right away
    clipboardText().then((data) {
      final text = data?.trim().toUpperCase() ?? '';
      if (mounted &&
          _code.text.isEmpty &&
          RegExp('^[A-Z0-9]{$_length}\$').hasMatch(text)) {
        setState(() => _code.text = text);
      }
    });
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _submit() {
    final code = _code.text.trim().toUpperCase();
    if (code.length != _length) {
      setState(() => _error = S.codeInvalid);
      return;
    }
    Navigator.of(context).pop(code);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        4,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(S.joinRoom, style: theme.headlineSmall),
          const SizedBox(height: 16),
          GlassField(radius: 14, child: TextField(
            controller: _code,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            textAlign: TextAlign.center,
            maxLength: _length,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp('[a-zA-Z0-9]')),
            ],
            style: theme.headlineMedium?.copyWith(letterSpacing: 8),
            decoration: InputDecoration(
              hintText: S.roomCode,
              counterText: '',
              errorText: _error,
            ),
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) => _submit(),
          )),
          const SizedBox(height: 16),
          FilledButton(onPressed: _submit, child: Text(S.join)),
        ],
      ),
    );
  }
}
