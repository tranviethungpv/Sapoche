import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The rule at the head of `Motion` ("every motion of the interface that is not the person's finger asks here") kept
/// by a scan of `lib/`: a sheet, a dialog or a menu that opens without asking, or an implicit animation with a duration
/// of its own, would go on moving on a phone set to Light or Minimal effects, and nobody would notice.

/// Calls that are left out, and why. A key is the file and a word of the call.
const _exceptions = <String, String>{
  'ui/widgets/motion.dart AnimatedSize': 'is Motion itself, and built only when motion is on',
  'ui/photo_viewer.dart AnimatedContainer':
      'the picture follows the finger as it is pulled down',
  'ui/chat_sheet.dart AnimatedContainer(\n            duration: _dragging':
      'a message follows the finger as it is swiped, and snaps back when let go',
};

/// The text from the `(` at [open] to its matching `)`.
String _call(String source, int open) {
  var depth = 0;
  for (var i = open; i < source.length; i++) {
    final c = source[i];
    if (c == '(') depth++;
    if (c == ')' && --depth == 0) return source.substring(open, i + 1);
  }
  return source.substring(open);
}

List<File> _sources() => [
  for (final entity in Directory('lib').listSync(recursive: true))
    if (entity is File && entity.path.endsWith('.dart')) entity,
];

String _where(File file, String source, int at) =>
    '${file.path.replaceFirst('lib/', '')}:${'\n'.allMatches(source.substring(0, at)).length + 1}';

void main() {
  test('every sheet, dialog and menu asks Motion how to open', () {
    final rules = {
      RegExp(r'\bshowModalBottomSheet(?:<[^>(]*>)?\('): 'sheetAnimationStyle',
    };
    // These have the app's own way in and out (`glass_routes.dart`), which asks Motion itself
    final instead = {
      RegExp(r'\bshowDialog(?:<[^>(]*>)?\('): 'showGlassDialog',
      RegExp(r'\bshowMenu(?:<[^>(]*>)?\('): 'showGlassMenu',
      RegExp(r'\bPopupMenuButton(?:<[^>(]*>)?\('): 'GlassMenuButton',
    };
    final lacking = <String>[];
    for (final file in _sources()) {
      final source = file.readAsStringSync();
      for (final MapEntry(key: pattern, value: argument) in rules.entries) {
        for (final match in pattern.allMatches(source)) {
          if (!_call(source, match.end - 1).contains(argument)) {
            lacking.add('${_where(file, source, match.start)} lacks $argument');
          }
        }
      }
      for (final MapEntry(key: pattern, value: own) in instead.entries) {
        for (final match in pattern.allMatches(source)) {
          lacking.add('${_where(file, source, match.start)} is to be a $own');
        }
      }
    }
    expect(lacking, isEmpty, reason: lacking.join('\n'));
  });

  test('no implicit animation has a duration of its own', () {
    final pattern = RegExp(
      r'\b(?:Animated[A-Z]\w*|TweenAnimationBuilder(?:<[^>(]*>)?)\(',
    );
    final own = RegExp(r'duration:\s*const Duration\(');
    final lacking = <String>[];
    for (final file in _sources()) {
      final source = file.readAsStringSync();
      final path = file.path.replaceFirst('lib/', '');
      for (final match in pattern.allMatches(source)) {
        final call = _call(source, match.end - 1);
        if (!own.hasMatch(call)) continue;
        final excused = _exceptions.keys.any((key) {
          final parts = key.split(' ');
          final head = key.substring(parts.first.length + 1);
          return path == parts.first &&
              (source.substring(match.start).startsWith(head) ||
                  call.contains(head.split('(').last));
        });
        if (!excused) {
          lacking.add(
            '${_where(file, source, match.start)} ${match.group(0)} has its own duration',
          );
        }
      }
    }
    expect(lacking, isEmpty, reason: lacking.join('\n'));
  });

  test('no time is written by hand: a motion asks Motion, a wait asks Waits or has a name of its own', () {
    // A number of milliseconds in the interface, but for the declaration of a constant that says what it is
    final number = RegExp(
      r'(?:Duration\(\s*milliseconds:\s*|Motion\.of\(\s*context,\s*)\d',
    );
    const owners = {'ui/widgets/motion.dart', 'ui/player/player_motion.dart'};
    final byHand = <String>[];
    for (final file in _sources()) {
      final path = file.path.replaceFirst('lib/', '');
      if (owners.contains(path) || !(path.startsWith('ui/') || path == 'app.dart')) continue;
      final source = file.readAsStringSync();
      for (final match in number.allMatches(source)) {
        final before = source.substring(0, match.start);
        final start = before.lastIndexOf(RegExp(r'[;{}]\s')) + 1;
        final statement = before.substring(start).replaceAll(RegExp(r'^\s*//.*\n', multiLine: true), '').trimLeft();
        if (statement.startsWith('static const ') || statement.startsWith('const ')) continue;
        byHand.add(_where(file, source, match.start));
      }
    }
    expect(byHand, isEmpty, reason: byHand.join('\n'));
  });
}
