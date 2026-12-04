import 'dart:convert';

import '../models.dart';
import '../recap/recap_rows.dart';

/// What one device kept of the listening statistics, as it goes to the server and to a backup file. Each device writes only its
/// own part and never another's, so that parts from many devices can be put together without clashes: the figures of a part
/// only grow (see [merge]) and the parts are added up when the report is worked out ([RecapDoc.rows]).
class RecapPart {
  const RecapPart({
    this.epoch = 0,
    this.until = 0,
    this.exactSince = 0,
    this.days = const [],
    this.hours = const [],
    this.rooms = const [],
    this.backfill = const [],
  });

  /// The clearing this part was written under (see [RecapDoc.epoch]).
  final int epoch;

  /// When this part was written, ms since the epoch: only for telling which of two is the newer, never for ordering clears.
  final int until;

  /// From when the device counts time as it plays (0 when it does not tell).
  final int exactSince;
  final List<RecapDay> days;
  final List<RecapHour> hours;
  final List<RecapRoom> rooms;
  final List<RecapBackfill> backfill;

  bool get isEmpty => days.isEmpty && hours.isEmpty && rooms.isEmpty && backfill.isEmpty;

  RecapPart copyWith({int? epoch, int? until}) => RecapPart(
    epoch: epoch ?? this.epoch,
    until: until ?? this.until,
    exactSince: exactSince,
    days: days,
    hours: hours,
    rooms: rooms,
    backfill: backfill,
  );

  /// The part for the rows a device reads from its own store, in an order that does not depend on the store's.
  factory RecapPart.fromRows(RecapRows rows, {required int epoch, required int until}) => RecapPart(
    epoch: epoch,
    until: until,
    exactSince: rows.exactSince,
    days: [...rows.days]..sort((a, b) => a.day != b.day ? a.day.compareTo(b.day) : a.videoId.compareTo(b.videoId)),
    hours: [...rows.hours]..sort((a, b) => a.day != b.day ? a.day.compareTo(b.day) : a.hour.compareTo(b.hour)),
    rooms: [...rows.rooms]
      ..sort((a, b) {
        final byDay = a.day.compareTo(b.day);
        if (byDay != 0) return byDay;
        final byRoom = a.roomKey.compareTo(b.roomKey);
        return byRoom != 0 ? byRoom : a.memberId.compareTo(b.memberId);
      }),
    backfill: [...rows.backfill]..sort((a, b) => a.playedAt != b.playedAt ? a.playedAt.compareTo(b.playedAt) : a.videoId.compareTo(b.videoId)),
  );

  /// Two parts of the same device put together without losing what either has: every figure takes the larger of the two. That is
  /// what a copy of a device's own part (from the server, or from a backup file) needs to be, whatever order they meet in and
  /// however often.
  static RecapPart merge(RecapPart a, RecapPart b) {
    final days = <String, RecapDay>{};
    for (final d in [...a.days, ...b.days]) {
      final key = '${d.day}|${d.videoId}';
      final was = days[key];
      days[key] = was == null
          ? d
          : RecapDay(
              day: d.day,
              videoId: d.videoId,
              plays: _max(was.plays, d.plays),
              ms: _max(was.ms, d.ms),
              roomMs: _max(was.roomMs, d.roomMs),
              firstAt: _earliest(was.firstAt, d.firstAt),
            );
    }
    final hours = <String, RecapHour>{};
    for (final h in [...a.hours, ...b.hours]) {
      final key = '${h.day}|${h.hour}';
      final was = hours[key];
      hours[key] = was == null ? h : RecapHour(day: h.day, hour: h.hour, ms: _max(was.ms, h.ms));
    }
    // The newer part's name for a room or person wins when it has one: a name is the latest the device heard
    final newer = b.until >= a.until ? b : a;
    final older = identical(newer, b) ? a : b;
    final rooms = <String, RecapRoom>{};
    for (final r in [...older.rooms, ...newer.rooms]) {
      final key = '${r.day}|${r.roomKey}|${r.memberId}';
      final was = rooms[key];
      rooms[key] = was == null
          ? r
          : RecapRoom(
              day: r.day,
              roomKey: r.roomKey,
              memberId: r.memberId,
              name: r.name.isEmpty ? was.name : r.name,
              ms: _max(was.ms, r.ms),
              added: _max(was.added, r.added),
            );
    }
    final backfill = <String, RecapBackfill>{for (final f in [...a.backfill, ...b.backfill]) '${f.videoId}|${f.playedAt}': f};
    return RecapPart.fromRows(
      RecapRows(days: days.values.toList(), hours: hours.values.toList(), rooms: rooms.values.toList(), backfill: backfill.values.toList(), exactSince: _earliestSince(a.exactSince, b.exactSince)),
      epoch: _max(a.epoch, b.epoch),
      until: _max(a.until, b.until),
    );
  }

  /// Whether two parts say the same, whenever they were written.
  bool sameContent(RecapPart other) => jsonEncode((toJson()..remove('until'))) == jsonEncode((other.toJson()..remove('until')));

  Map<String, Object?> toJson() => {
    'epoch': epoch,
    'until': until,
    'exact': exactSince,
    'days': [for (final d in days) [d.day, d.videoId, d.plays, d.ms, d.roomMs, d.firstAt]],
    'hours': [for (final h in hours) [h.day, h.hour, h.ms]],
    'rooms': [for (final r in rooms) [r.day, r.roomKey, r.memberId, r.name, r.ms, r.added]],
    'backfill': [for (final f in backfill) [f.videoId, f.playedAt]],
  };

  /// Throws [FormatException] when a figure or row is not what a part holds.
  factory RecapPart.fromJson(Map<String, Object?> json) {
    List<List<Object?>> rows(String key) => [for (final r in (json[key] as List? ?? const [])) (r as List).cast<Object?>()];
    try {
      return RecapPart(
        epoch: _int(json['epoch']),
        until: _int(json['until']),
        exactSince: _int(json['exact']),
        days: [for (final r in rows('days')) RecapDay.fromRow(r)],
        hours: [for (final r in rows('hours')) RecapHour.fromRow(r)],
        rooms: [for (final r in rows('rooms')) RecapRoom.fromRow(r)],
        backfill: [for (final r in rows('backfill')) RecapBackfill.fromRow(r)],
      );
    } on FormatException {
      rethrow;
    } on Object catch (e) {
      throw FormatException('A part of the statistics is not readable: ${e.runtimeType}');
    }
  }
}

/// The listening statistics of every device of one person: a part for each, and the songs the parts speak of (a device only has
/// the songs it heard itself, and the report needs every song's name).
class RecapDoc {
  RecapDoc({this.epoch = 0, Map<String, RecapPart>? parts, Map<String, Track>? tracks}) : parts = parts ?? {}, tracks = tracks ?? {};

  /// How many times the statistics were cleared, on any device. A part written under an older number belongs to what was cleared
  /// and is let go; a device that sees a larger number than its own clears its own statistics too. A counter and not a time,
  /// so that the clocks of the devices do not have to agree.
  int epoch;
  final Map<String, RecapPart> parts;
  final Map<String, Track> tracks;

  static const version = 1;

  bool get isEmpty => parts.values.every((p) => p.isEmpty);

  /// Puts [other] into this one: parts of the same device by [RecapPart.merge], the others as they are, and lets go of the parts that
  /// belong to a clearing that was made.
  void absorb(RecapDoc other) {
    if (other.epoch > epoch) epoch = other.epoch;
    // What was cleared goes before anything is put together: a part written after a clearing must not take back the figures of
    // the same device from before it
    parts.removeWhere((_, p) => p.epoch < epoch);
    for (final e in other.parts.entries) {
      if (e.value.epoch < epoch) continue;
      final mine = parts[e.key];
      parts[e.key] = mine == null ? e.value : RecapPart.merge(mine, e.value);
    }
    for (final e in other.tracks.entries) {
      tracks.putIfAbsent(e.key, () => e.value);
    }
    prune();
  }

  /// Drops the songs no part speaks of.
  void prune() {
    final used = <String>{
      for (final p in parts.values) ...[for (final d in p.days) d.videoId, for (final f in p.backfill) f.videoId],
    };
    tracks.removeWhere((id, _) => !used.contains(id));
  }

  RecapDoc copy() => RecapDoc(epoch: epoch, parts: {...parts}, tracks: {...tracks});

  /// The rows the engine works on: every part that holds anything, added up. [recording] is the switch of this device, which is
  /// the person's own; [extraTracks] are songs this device knows that the document does not.
  RecapRows rows({required bool recording, Map<String, Track> extraTracks = const {}}) {
    final days = <String, RecapDay>{};
    final hours = <String, RecapHour>{};
    final rooms = <String, RecapRoom>{};
    final backfill = <String, RecapBackfill>{};
    var exact = 0;
    var devices = 0;
    for (final p in parts.values) {
      if (p.isEmpty) continue;
      devices++;
      exact = _earliestSince(exact, p.exactSince);
      for (final d in p.days) {
        final key = '${d.day}|${d.videoId}';
        final was = days[key];
        days[key] = was == null
            ? d
            : RecapDay(day: d.day, videoId: d.videoId, plays: was.plays + d.plays, ms: was.ms + d.ms, roomMs: was.roomMs + d.roomMs, firstAt: _earliest(was.firstAt, d.firstAt));
      }
      for (final h in p.hours) {
        final key = '${h.day}|${h.hour}';
        final was = hours[key];
        hours[key] = was == null ? h : RecapHour(day: h.day, hour: h.hour, ms: was.ms + h.ms);
      }
      for (final r in p.rooms) {
        final key = '${r.day}|${r.roomKey}|${r.memberId}';
        final was = rooms[key];
        rooms[key] = was == null
            ? r
            : RecapRoom(day: r.day, roomKey: r.roomKey, memberId: r.memberId, name: r.name.isEmpty ? was.name : r.name, ms: was.ms + r.ms, added: was.added + r.added);
      }
      for (final f in p.backfill) {
        backfill['${f.videoId}|${f.playedAt}'] = f;
      }
    }
    return RecapRows(
      days: days.values.toList(),
      hours: hours.values.toList(),
      rooms: rooms.values.toList(),
      backfill: backfill.values.toList(),
      tracks: {...tracks, ...extraTracks},
      exactSince: exact,
      recording: recording,
      devices: devices,
    );
  }

  Map<String, Object?> toJson() => {
    'v': version,
    'epoch': epoch,
    // In the order of the keys, so that the same statistics always make the same text
    'tracks': {
      for (final id in tracks.keys.toList()..sort()) id: [tracks[id]!.title, tracks[id]!.artist, tracks[id]!.thumb, tracks[id]!.durMs, tracks[id]!.year],
    },
    'parts': {for (final id in parts.keys.toList()..sort()) id: parts[id]!.toJson()},
  };

  /// Throws [FormatException] when [json] is not a document of this kind, or is of a newer kind than this app knows.
  factory RecapDoc.fromJson(Map<String, Object?> json) {
    final v = json['v'];
    if (v is! num || v.toInt() < 1 || v.toInt() > version) {
      throw FormatException('Not a statistics document this app can read (version $v)');
    }
    try {
      return RecapDoc(
        epoch: _int(json['epoch']),
        parts: {
          for (final e in (json['parts'] as Map? ?? const {}).entries) e.key as String: RecapPart.fromJson((e.value as Map).cast<String, Object?>()),
        },
        tracks: {
          for (final e in (json['tracks'] as Map? ?? const {}).entries)
            e.key as String: () {
              final t = (e.value as List).cast<Object?>();
              return Track(videoId: e.key as String, title: t[0] as String, artist: t[1] as String, thumb: t[2] as String?, durMs: _int(t[3]), year: t[4] as String?);
            }(),
        },
      );
    } on FormatException {
      rethrow;
    } on Object catch (e) {
      throw FormatException('The statistics document is not readable: ${e.runtimeType}');
    }
  }
}

int _max(int a, int b) => a > b ? a : b;

int _int(Object? v) => (v as num?)?.toInt() ?? 0;

/// The earlier of two moments, where null means none.
int? _earliest(int? a, int? b) => a == null ? b : (b == null ? a : (a < b ? a : b));

/// The earlier of two "counted as it plays since" moments, where 0 means the device does not tell.
int _earliestSince(int a, int b) => a == 0 ? b : (b == 0 ? a : (a < b ? a : b));
