import 'dart:convert';

import 'package:cryptography/dart.dart';

import '../models.dart';

/// Who a person listens with, for the listening statistics (Recap, "Listening together"): which room it is, in a form that is
/// the same on every device of the person and is not the room's code; who is there and listening along; and who put a song on
/// the queue. Pure, so that it is the same here, in `Together.kt` and in `Together.swift`, which read the same cases
/// (`native/sync/src/test/resources/together_vectors.json`).
abstract final class Together {
  /// The row of the statistics that is about this person themself, since the id they have in a room is one device's.
  static const me = 'me';

  /// The row of the statistics that is about the room itself.
  static const room = '';

  /// What the statistics call the room with this code: the first 16 hexadecimal digits of SHA-256 of `sapoche-recap-room:`
  /// and the code. It is not the code and cannot be turned back into it by looking at the statistics, which can be seen by
  /// the people they are shown to, but it is the same for every device that was in the room.
  static String roomKey(String code) {
    final hash = const DartSha256().hashSync(utf8.encode('sapoche-recap-room:$code')).bytes;
    return [for (final b in hash.take(8)) b.toRadixString(16).padLeft(2, '0')].join();
  }

  /// The room [code] (called [roomName] if it has a name) as [you] see it: the [members] other than this device who are there
  /// (not away) and listen with the room (not solo), by id so that the same room always reads the same. Nobody when this
  /// device listens on its own ([solo]).
  static TogetherHere here(String code, String? roomName, String? you, bool solo, List<Member> members) {
    final others = solo
        ? <TogetherPerson>[]
        : [
            for (final m in members.where((m) => m.id != you && !m.away && !m.solo).toList()..sort((a, b) => a.id.compareTo(b.id))) TogetherPerson(m.id, m.name),
          ];
    return TogetherHere(roomKey(code), roomName ?? '', others);
  }

  /// Who put the song [addedBy] on the queue, as the statistics tell it: [me] for this device, a member by their id and name,
  /// nobody for what autoplay put there or for somebody who is no longer in the room (their name is no longer known).
  static TogetherPerson? adder(String addedBy, bool auto, String? you, List<Member> members) {
    if (auto || addedBy.isEmpty) return null;
    final member = members.where((m) => m.id == addedBy).firstOrNull;
    if (member == null) return null;
    return TogetherPerson(addedBy == you ? me : addedBy, member.name);
  }
}

/// A person of a room: [id] is the public id of a member, and [name] what they were called when it was seen.
class TogetherPerson {
  const TogetherPerson(this.id, this.name);

  final String id;
  final String name;
}

/// The room and the people in it who listen along with this device. [others] is empty when nobody does.
class TogetherHere {
  const TogetherHere(this.key, this.roomName, this.others);

  final String key;
  final String roomName;
  final List<TogetherPerson> others;
}
