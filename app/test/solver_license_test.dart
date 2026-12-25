import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/solver_license.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the solver the app carries is there, and its authors are among the licences the app shows', () async {
    registerSolverLicenses();
    final entry = (await LicenseRegistry.licenses.toList()).where((e) => e.packages.contains('yt-dlp-ejs')).single;
    expect(entry.packages, containsAll(['astring', 'meriyah']));
    final text = entry.paragraphs.map((p) => p.text).join('\n');
    expect(text, startsWith('SPDX-License-Identifier: Unlicense'));
    expect(text, contains('Copyright (c) 2015, David Bonnet'));
    expect(text, contains('Copyright (c) 2019 and later, KFlash and others.'));
    expect(text, contains('Permission is hereby granted, free of charge'));
    expect(text, isNot(contains('*')));
  });
}
