import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/web/wire.dart';

void main() {
  test('the join says the device can sign in, and carries the session of the account only when there is one', () {
    final plain = jsonDecode(Wire.join('c', 'N')) as Map<String, dynamic>;
    expect(plain['caps'], ['e2ee', 'bgseal', 'login', 'ahead']);
    expect(plain.containsKey('session'), isFalse);
    final signedIn = jsonDecode(Wire.join('c', 'N', session: 's1.x.y')) as Map<String, dynamic>;
    expect(signedIn['session'], 's1.x.y');
  });
}
