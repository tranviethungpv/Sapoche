import 'dart:convert';

import 'package:flutter/services.dart';

/// One released version and what its notes say.
class ReleaseEntry {
  const ReleaseEntry(this.version, this.notes);

  /// `1.25.0`, without the build number.
  final String version;

  /// The notes as written: a line that starts with "- " is a bullet, any other line is a heading.
  final String notes;
}

/// The notes of every version, which ship inside the app, so they read the same on a phone with no network and in a
/// browser. They are written one file per version (`release-notes/<version>.txt` for English and `<version>.vi.txt` for
/// Vietnamese), which `tool/release_notes.py` packs into the one asset that is read here.
class ReleaseHistory {
  ReleaseHistory._();

  /// By version, newest first, and then by language.
  static Future<Map<String, dynamic>> _notes(AssetBundle bundle) => bundle.loadStructuredData(
    'assets/release-notes.json',
    (text) async => jsonDecode(text) as Map<String, dynamic>,
  );

  /// The versions there are, newest first.
  static Future<List<String>> versions(AssetBundle bundle) async => [...(await _notes(bundle)).keys];

  /// The notes of [versions], in order, in [language] or, where there are none, in English.
  static Future<List<ReleaseEntry>> read(
    AssetBundle bundle,
    Iterable<String> versions, {
    String language = 'en',
  }) async {
    final notes = await _notes(bundle);
    return [
      for (final version in versions) ReleaseEntry(version, (notes[version][language] ?? notes[version]['en']) as String),
    ];
  }

  /// Every version, newest first, with its notes.
  static Future<List<ReleaseEntry>> load(
    AssetBundle bundle, {
    String language = 'en',
  }) async => read(bundle, await versions(bundle), language: language);
}
