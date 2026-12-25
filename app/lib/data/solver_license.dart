import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Puts the licences of yt-dlp's solver (`tool/solver.py`) into the list the system shows, as its file has them at its top.
/// A browser has no solver.
void registerSolverLicenses() {
  if (kIsWeb) return;
  LicenseRegistry.addLicense(() async* {
    final file = await rootBundle.loadString('assets/solver.js', cache: false);
    final notice = RegExp(r'/\*!(.*?)\*/', dotAll: true).firstMatch(file)![1]!;
    yield LicenseEntryWithLineBreaks(const ['yt-dlp-ejs', 'astring', 'meriyah'], notice.replaceAll(RegExp(r'^ \* ?', multiLine: true), '').trim());
  });
}
