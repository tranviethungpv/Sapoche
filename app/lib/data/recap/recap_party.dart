import 'dart:math' as math;

import '../chat_extra.dart';
import '../models.dart';
import 'recap_report.dart';

/// One friend's Recap card, as the room has it.
class PartyMember {
  const PartyMember({required this.id, required this.name, required this.card, required this.isMe});

  /// The public id of the member who put the card in.
  final String id;

  /// The name they had when they put it in.
  final String name;
  final RecapCardExtra card;
  final bool isMe;

  /// How much of the artists they heard were new that year (0 to 1), or null when it is not known.
  double? get exploring => card.newArtists == null || card.artistCount <= 0 ? null : card.newArtists! / card.artistCount;
}

/// An artist that more than one friend has in their top.
class PartyArtist {
  const PartyArtist({required this.key, required this.name, required this.members, required this.minutes});

  final String key;
  final String name;

  /// How many friends have them.
  final int members;

  /// Their minutes added up.
  final int minutes;
}

/// Two friends and how alike their listening is (0 to 100).
class PartyMatch {
  const PartyMatch(this.a, this.b, this.percent);

  final PartyMember a;
  final PartyMember b;
  final int percent;

  PartyMember? other(PartyMember me) => a == me ? b : (b == me ? a : null);
}

/// What the Recap cards in a room's chat say together: the order of the minutes, who explored most and who was up latest, the
/// artists several friends share, the two with the closest taste, and the one closest to this person. Worked out on each
/// device from the cards the room shows it, so that friends do not need to be there at the same time, and only friends who put
/// a card in are in it.
class RecapParty {
  const RecapParty({
    required this.year,
    required this.members,
    required this.explorer,
    required this.nightOwl,
    required this.shared,
    required this.closest,
    required this.twin,
  });

  final int year;

  /// The most minutes first.
  final List<PartyMember> members;
  final PartyMember? explorer;
  final PartyMember? nightOwl;
  final List<PartyArtist> shared;
  final PartyMatch? closest;

  /// The friend closest to this person (null when this person has no card, or shares no artist with anyone).
  final PartyMatch? twin;

  /// There are cards of two friends at least, so that there is something to set side by side.
  bool get comparable => members.length >= 2;

  /// This person put a card in.
  bool get includesMe => members.any((m) => m.isMe);

  /// The cards in [messages], the newest of each friend for [year] (the latest year with a card when null), or null when there is none.
  static RecapParty? from(Iterable<ChatMessage> messages, {String? me, int? year}) {
    final latest = <(int, String), (ChatMessage, RecapCardExtra)>{};
    for (final m in messages) {
      if (m.locked || m.delivery == ChatDelivery.failed || m.x == null || m.x!['k'] != RecapCardExtra.kind) continue;
      final extra = ChatExtra.of(m);
      if (extra is! RecapCardExtra) continue;
      final id = m.by.isEmpty ? (me ?? '') : m.by;
      final key = (extra.year, id);
      final known = latest[key];
      if (known == null || m.at >= known.$1.at) latest[key] = (m, extra);
    }
    if (latest.isEmpty) return null;
    final shown = year ?? latest.keys.map((k) => k.$1).reduce(math.max);
    final members = [
      for (final e in latest.entries)
        if (e.key.$1 == shown) PartyMember(id: e.key.$2, name: e.value.$1.name, card: e.value.$2, isMe: e.key.$2.isNotEmpty && e.key.$2 == me),
    ]..sort((a, b) => b.card.minutes != a.card.minutes ? b.card.minutes.compareTo(a.card.minutes) : a.name.compareTo(b.name));
    if (members.isEmpty) return null;
    return RecapParty._of(shown, members);
  }

  factory RecapParty._of(int year, List<PartyMember> members) {
    PartyMember? best(num? Function(PartyMember) score) {
      PartyMember? top;
      num topScore = 0;
      for (final m in members) {
        final s = score(m);
        if (s != null && s > topScore) {
          top = m;
          topScore = s;
        }
      }
      return top;
    }

    final byArtist = <String, List<(PartyMember, RecapCardArtist)>>{};
    for (final m in members) {
      for (final a in m.card.top) {
        byArtist.putIfAbsent(a.key, () => []).add((m, a));
      }
    }
    final shared = [
      for (final e in byArtist.entries)
        if (e.value.length >= 2)
          PartyArtist(key: e.key, name: e.value.first.$2.name, members: e.value.length, minutes: e.value.fold(0, (sum, x) => sum + x.$2.minutes)),
    ]..sort((a, b) => b.members != a.members ? b.members.compareTo(a.members) : b.minutes.compareTo(a.minutes));

    PartyMatch? closest;
    PartyMatch? twin;
    final me = members.where((m) => m.isMe).firstOrNull;
    for (var i = 0; i < members.length; i++) {
      for (var j = i + 1; j < members.length; j++) {
        final percent = (similarity(members[i].card, members[j].card) * 100).round();
        if (percent <= 0) continue;
        final match = PartyMatch(members[i], members[j], percent);
        if (closest == null || percent > closest.percent) closest = match;
        if (me != null && match.other(me) != null && (twin == null || percent > twin.percent)) twin = match;
      }
    }

    return RecapParty(
      year: year,
      members: members,
      explorer: members.length < 2 ? null : best((m) => m.exploring),
      nightOwl: members.length < 2 ? null : best((m) => m.card.nightPercent),
      shared: shared.take(5).toList(),
      closest: closest,
      twin: twin,
    );
  }

  /// How alike the listening of two cards is, 0 to 1: the cosine of their minutes per artist (the artists of the top, a card
  /// holds no more).
  static double similarity(RecapCardExtra a, RecapCardExtra b) {
    final left = {for (final x in a.top) x.key: x.minutes.toDouble()};
    final right = {for (final x in b.top) x.key: x.minutes.toDouble()};
    var dot = 0.0;
    for (final e in left.entries) {
      dot += e.value * (right[e.key] ?? 0);
    }
    double norm(Iterable<double> v) => math.sqrt(v.fold(0.0, (s, x) => s + x * x));
    final n = norm(left.values) * norm(right.values);
    return n == 0 ? 0 : (dot / n).clamp(0.0, 1.0);
  }

  /// The card of [report], the listening of [year]: what a person puts in a room to be set beside the others.
  static RecapCardExtra cardOf(RecapReport report, int year) {
    final hours = report.hours.fold(0, (a, b) => a + b);
    final night = hours <= 0 ? 0 : ([22, 23, 0, 1, 2, 3].fold(0, (a, h) => a + report.hours[h]) * 100 / hours).round();
    final song = report.topSongs.isEmpty ? null : report.topSongs.first.track;
    return RecapCardExtra(
      year: year,
      minutes: (report.totalMs / 60000).round(),
      days: report.byDay.length,
      artistCount: report.artistCount,
      top: [for (final a in report.topArtists.take(RecapCardExtra.maxArtists)) RecapCardArtist(key: a.key, name: a.name, minutes: (a.ms / 60000).round())],
      newArtists: report.discoveryKnown ? report.newArtistCount : null,
      nightPercent: night,
      age: report.age?.age,
      label: report.personality?.label.name,
      song: song == null ? null : (videoId: SongExtra.isVideoId(song.videoId) ? song.videoId : null, title: song.title, artist: song.artist),
    );
  }
}
