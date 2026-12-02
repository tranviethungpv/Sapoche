import 'dart:async';

import 'log_line.dart';

/// Writes a line into the diary of the app.
typedef LogSink = Future<void> Function(String line, {String tag, LogLevel? level});

/// The diary of the app for the Dart side: what the controllers saw fail or get done (an account call, the sync of the
/// library, a photo of the chat), in the same file as the native lines (`Backend.note`). Codes and counts only: never an
/// email, a token, a key or the text of a chat. Before [attach], and in the tests, a line goes nowhere.
abstract final class AppLog {
  static LogSink? _sink;
  static DateTime? _started;
  static final _heads = <String? Function()>[];

  static void attach(LogSink sink) {
    _sink = sink;
    _started ??= DateTime.now();
  }

  /// Adds a line to the head of an exported log, for what only a controller of this side knows (signed in or not, the
  /// sync); null leaves it out.
  static void head(String? Function() line) => _heads.add(line);

  /// The lines of the head this side writes: when the app was opened and what the controllers added with [head].
  static List<String> heads() {
    final started = _started;
    return [
      if (started != null) 'running since: ${stamp(started)}, ${DateTime.now().difference(started).inMinutes} min',
      for (final line in _heads) ?_safely(line),
    ];
  }

  static String? _safely(String? Function() line) {
    try {
      return line();
    } on Object {
      return null;
    }
  }

  /// [time] with its offset from UTC and the name of its zone, as the head of a log says it, so that it can be put next to
  /// the server's lines (UTC).
  static String stamp(DateTime time) {
    final offset = time.timeZoneOffset;
    final minutes = offset.inMinutes.abs();
    String two(int n) => n.toString().padLeft(2, '0');
    final local = time.toIso8601String();
    return '$local${offset.isNegative ? '-' : '+'}${two(minutes ~/ 60)}:${two(minutes % 60)} (${time.timeZoneName})';
  }

  static void e(String tag, String message) => _write(tag, message, LogLevel.error);

  static void w(String tag, String message) => _write(tag, message, LogLevel.warn);

  /// A milestone: what someone reading a long log looks for first.
  static void k(String tag, String message) => _write(tag, message, LogLevel.main);

  static void i(String tag, String message) => _write(tag, message, LogLevel.info);

  /// Noise: kept in the file, hidden in the viewer.
  static void d(String tag, String message) => _write(tag, message, LogLevel.detail);

  // A network error names the address it could not reach: the server's host, and for the sync the id of the library
  // and for a pairing its code, all in the path. None of it belongs in a log that is shared.
  static final _address = RegExp(r"https?://\S+|host lookup: '[^']*'|uri=\S+");

  /// What an error says about itself, short: its type and the first line of its message, with every address left out.
  static String describe(Object error) {
    final text = '$error'
        .split('\n')
        .first
        .replaceAllMapped(_address, (m) => m[0]!.startsWith('host') ? 'host lookup' : '<address>')
        .trim();
    return text.length > 160 ? '${text.substring(0, 160)}…' : text;
  }

  static void _write(String tag, String message, LogLevel level) {
    final sink = _sink;
    if (sink == null) return;
    unawaited(sink(message, tag: tag, level: level).catchError((Object _) {}));
  }
}
