import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/web/together.dart';

// The cases of TogetherTest.kt and TogetherTests.swift: the three read the same vectors

void main() {
  final vectors = jsonDecode(File('../native/sync/src/test/resources/together_vectors.json').readAsStringSync()) as Map<String, dynamic>;

  List<Member> members(Map<String, dynamic> item) => [
    for (final m in item['members'] as List)
      Member(id: m['id'] as String, name: m['name'] as String, ready: true, solo: m['solo'] == true, away: m['away'] == true),
  ];

  test('a room code gives the same key as on the other sides, and not itself', () {
    for (final item in vectors['keys'] as List) {
      final code = item['code'] as String;
      expect(Together.roomKey(code), item['key'], reason: code);
      expect(Together.roomKey(code), isNot(code));
      expect(Together.roomKey(code), hasLength(16));
    }
  });

  test('every case of who listens along comes out the same', () {
    for (final item in vectors['here'] as List) {
      final got = Together.here(item['code'] as String, item['roomName'] as String?, item['you'] as String?, item['solo'] as bool, members(item));
      final expect_ = item['expect'] as Map<String, dynamic>;
      expect(got.key, expect_['key'], reason: item['name'] as String);
      expect(got.roomName, expect_['roomName'], reason: item['name'] as String);
      expect([for (final p in got.others) [p.id, p.name]], [for (final p in expect_['others'] as List) (p as List).cast<String>()], reason: item['name'] as String);
    }
  });

  test('every case of who put a song on comes out the same', () {
    for (final item in vectors['adder'] as List) {
      final got = Together.adder(item['addedBy'] as String, item['auto'] as bool, item['you'] as String?, members(item));
      final want = item['expect'] as List?;
      if (want == null) {
        expect(got, isNull, reason: item['name'] as String);
      } else {
        expect([got?.id, got?.name], want, reason: item['name'] as String);
      }
    }
  });
}
