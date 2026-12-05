import '../models.dart';
import '../song_key.dart';
import '../web/play_clock.dart' show RecapDays;
import 'recap_report.dart';
import 'recap_rows.dart';

/// Works the rows the native side keeps (see [RecapRows]) into a [RecapReport]. Pure: the same rows and range give the same
/// report on every side, and nothing here reads the clock unless it is asked to ([compute] takes the year and the offset).
abstract final class RecapEngine {
  /// Below these the numbers show but the story stays shut.
  static const minSongs = 30;
  static const minArtists = 5;

  /// A listen from before the time was counted counts as the length of the song, or this when that is not known.
  static const unknownSongMs = 3 * 60000;

  /// The share of the time at night (22:00 to 04:00), in a room, and of the top 5 artists, that earns a label.
  static const nightShare = 0.30;
  static const roomLabelShare = 0.25;
  static const loyalShare = 0.50;
  static const explorerShare = 0.50;
  static const explorerMinArtists = 10;
  static const repeaterPlays = 50;

  /// Below this much time with others in rooms there is no Together to tell about (a few minutes is a visit, not a habit).
  static const togetherBar = 10 * 60000;

  /// The ms of listening for the first, second and third step of a badge for an artist.
  static const artistHourSteps = [10, 50, 100];
  static const streakSteps = [30, 100];
  static const songPlaySteps = [100];
  static const monthMinuteSteps = [1000];

  static const _hourMs = 3600000;
  static const _topSize = 100;

  /// How many songs without a year are kept for asking about, the longest heard first.
  static const noYearKept = 200;
  static const _maxBadges = 12;

  /// [hidden] is for the songs that must not show in a list (blocked ones): their time still counts. [thisYear] is for the
  /// age of the music; [offsetOf] gives the offset from UTC at a moment, for the day of a listen from before the time was
  /// counted (a listen the phone only knows by when it was).
  static RecapReport compute(
    RecapRows rows,
    RecapRange range, {
    bool Function(Track track)? hidden,
    int? thisYear,
    int Function(int at)? offsetOf,
    Map<String, String> years = const {},
  }) {
    final entries = _entries(rows, offsetOf ?? RecapDays.offsetAt);
    if (entries.isEmpty && rows.hours.isEmpty) return RecapReport.empty(range);
    final isHidden = hidden ?? (_) => false;

    // Over all the time: when the data starts and when each artist was first heard
    String? dataSince;
    final artistFirst = <String, String>{};
    for (final e in entries) {
      if (dataSince == null || e.day.compareTo(dataSince) < 0) dataSince = e.day;
      if (e.plays > 0) {
        for (final c in e.credits) {
          final first = artistFirst[c.key];
          if (first == null || e.day.compareTo(first) < 0) artistFirst[c.key] = e.day;
        }
      }
    }

    final songs = <String, _Song>{};
    final artists = <String, _Artist>{};
    final months = <String, int>{};
    final dayMs = <String, int>{};
    final daySong = <String, (_Song, int)>{};
    var totalMs = 0;
    var estimatedMs = 0;
    var exactMs = 0;
    var roomMs = 0;
    for (final e in entries) {
      if (!range.contains(e.day)) continue;
      totalMs += e.ms;
      if (e.estimated) {
        estimatedMs += e.ms;
      } else {
        exactMs += e.ms;
        roomMs += e.roomMs;
      }
      months.update(e.day.substring(0, 7), (v) => v + e.ms, ifAbsent: () => e.ms);
      dayMs.update(e.day, (v) => v + e.ms, ifAbsent: () => e.ms);
      final song = songs.putIfAbsent(e.key, _Song.new)..add(e);
      if (e.plays > 0) {
        final slot = '${e.day}|${e.key}';
        final seen = daySong[slot];
        daySong[slot] = (song, (seen?.$2 ?? 0) + e.plays);
      }
      // A song of several artists counts for each of them, and its time is shared between them
      for (final (i, c) in e.credits.indexed) {
        artists.putIfAbsent(c.key, _Artist.new).add(e, c.name, e.shareMs(i));
      }
    }

    final hours = List.filled(24, 0);
    for (final h in rows.hours) {
      if (range.contains(h.day) && h.hour >= 0 && h.hour < 24) hours[h.hour] += h.ms;
    }
    final hoursTotal = hours.fold(0, (a, b) => a + b);

    final ranked = [...songs.entries]..sort((a, b) => _bySong(a.key, a.value, b.key, b.value));
    final rankedArtists = [...artists.entries]..sort((a, b) => _byArtist(a.key, a.value, b.key, b.value));
    RecapSong song(_Song s) => s.toSong();
    RecapArtist artist(String key, _Artist a) => a.toArtist(key, artistFirst[key] ?? a.firstDay);

    final topSongs = [for (final e in ranked) if (e.value.plays > 0 && !isHidden(e.value.best)) song(e.value)].take(_topSize).toList();
    final byTime = [...songs.entries]..sort((a, b) => _byTime(a.key, a.value, b.key, b.value));
    final topSongsByTime = [for (final e in byTime) if (e.value.ms > 0 && !isHidden(e.value.best)) song(e.value)].take(_topSize).toList();
    final topArtists = [for (final e in rankedArtists) if (!isHidden(e.value.best)) artist(e.key, e.value)].take(_topSize).toList();

    final songCount = songs.values.where((s) => s.plays > 0).length;
    final artistCount = artists.values.where((a) => a.plays > 0).length;
    final enough = songCount >= minSongs && artistCount >= minArtists;

    final discoveryKnown = dataSince != null && dataSince.compareTo(range.from) < 0;
    final newAll = [for (final e in rankedArtists) if (e.value.plays > 0 && range.contains(artistFirst[e.key] ?? '')) e];
    final newArtists = discoveryKnown ? [for (final e in newAll) if (!isHidden(e.value.best)) artist(e.key, e.value)].take(_topSize).toList() : <RecapArtist>[];

    final age = _age(songs.values, totalMs, thisYear ?? DateTime.now().year, years, enough: enough);

    final streak = _streak([for (final d in dayMs.entries) if (d.value > 0) d.key]);
    RecapBucket? busiestDay;
    for (final d in dayMs.entries) {
      final better = busiestDay == null || d.value > busiestDay.ms || (d.value == busiestDay.ms && d.key.compareTo(busiestDay.key) < 0);
      if (better) busiestDay = RecapBucket(d.key, d.value);
    }
    final byMonth = [for (final k in months.keys.toList()..sort()) RecapBucket(k, months[k]!)];
    int? peakHour;
    if (hoursTotal > 0) {
      peakHour = 0;
      for (var h = 1; h < 24; h++) {
        if (hours[h] > hours[peakHour!]) peakHour = h;
      }
    }

    return RecapReport(
      devices: rows.devices,
      range: range,
      totalMs: totalMs,
      estimatedMs: estimatedMs,
      songCount: songCount,
      artistCount: artistCount,
      enough: enough,
      dataSince: dataSince,
      exactSince: estimatedMs > 0 ? RecapDays.dayOf(rows.exactSince, (offsetOf ?? RecapDays.offsetAt)(rows.exactSince)) : null,
      topSongs: topSongs,
      topSongsByTime: topSongsByTime,
      topArtists: topArtists,
      firstSong: _firstSong(songs, isHidden)?.toSong(),
      byMonth: byMonth,
      byDay: [for (final k in dayMs.keys.toList()..sort()) RecapBucket(k, dayMs[k]!)],
      hours: hours,
      peakHour: peakHour,
      streak: streak,
      busiestDay: busiestDay,
      dayFavourite: _dayFavourite(daySong, isHidden),
      roomShare: exactMs > 0 ? roomMs / exactMs : 0,
      newArtists: newArtists,
      newArtistCount: discoveryKnown ? newAll.length : 0,
      discoveryKnown: discoveryKnown,
      age: age.age,
      ageCoverage: age.coverage,
      noYear: age.noYear,
      personality: enough
          ? _personality(
              topFiveShare: totalMs > 0 ? rankedArtists.take(5).fold(0, (a, e) => a + e.value.ms) / totalMs : 0,
              newShare: discoveryKnown && artistCount >= explorerMinArtists ? newAll.length / artistCount : 0,
              nightShare: hoursTotal > 0 ? [22, 23, 0, 1, 2, 3].fold(0, (a, h) => a + hours[h]) / hoursTotal : 0,
              roomShare: exactMs > 0 ? roomMs / exactMs : 0,
              firstPlays: ranked.isEmpty ? 0 : ranked.first.value.plays,
            )
          : null,
      badges: _badges(rankedArtists, ranked, streak, months, isHidden),
      together: _together(rows.rooms, range, songs, isHidden),
    );
  }

  /// What the rows of the rooms come to inside [range]: null under [togetherBar]. People are told apart by their id and shown
  /// by the name of the latest day they were heard on; a room likewise by its key.
  static RecapTogether? _together(List<RecapRoom> rows, RecapRange range, Map<String, _Song> songs, bool Function(Track) isHidden) {
    var totalMs = 0;
    var addedByMe = 0;
    final places = <String, _Place>{};
    final people = <String, _Person>{};
    for (final r in rows) {
      if (!range.contains(r.day)) continue;
      switch (r.memberId) {
        case RecapRoom.meId:
          addedByMe += r.added;
        case RecapRoom.roomId:
          totalMs += r.ms;
          places.putIfAbsent(r.roomKey, _Place.new).add(r);
        default:
          people.putIfAbsent(r.memberId, _Person.new).add(r);
      }
    }
    if (totalMs < togetherBar) return null;
    int byTime(int a, int b, String ka, String kb) => a != b ? b.compareTo(a) : ka.compareTo(kb);
    final rankedPlaces = places.entries.where((e) => e.value.ms > 0).toList()..sort((a, b) => byTime(a.value.ms, b.value.ms, a.key, b.key));
    final rankedPeople = people.entries.where((e) => e.value.ms > 0).toList()..sort((a, b) => byTime(a.value.ms, b.value.ms, a.key, b.key));
    final adders = people.entries.where((e) => e.value.added > 0).toList()..sort((a, b) => byTime(a.value.added, b.value.added, a.key, b.key));
    _Song? topSong;
    String? topKey;
    for (final e in songs.entries) {
      final s = e.value;
      if (s.roomMs <= 0 || isHidden(s.best)) continue;
      if (topSong == null || s.roomMs > topSong.roomMs || (s.roomMs == topSong.roomMs && e.key.compareTo(topKey!) < 0)) {
        topSong = s;
        topKey = e.key;
      }
    }
    return RecapTogether(
      totalMs: totalMs,
      places: [for (final e in rankedPlaces.take(3)) RecapPlace(name: e.value.name, ms: e.value.ms, days: e.value.days.length)],
      people: [for (final e in rankedPeople.take(3)) e.value.toCompany(e.key)],
      peopleCount: rankedPeople.length,
      addedByMe: addedByMe,
      topAdder: adders.isEmpty ? null : adders.first.value.toCompany(adders.first.key),
      topSong: topSong?.toSong(),
      topSongMs: topSong?.roomMs ?? 0,
    );
  }

  /// The rows as one list: the days as they were counted, and the listens from before that as an estimate (only those from
  /// before the time was counted as it plays, so that no listen is both).
  static List<_Entry> _entries(RecapRows rows, int Function(int) offsetOf) {
    final out = <_Entry>[];
    for (final d in rows.days) {
      final track = rows.tracks[d.videoId];
      if (track == null) continue;
      out.add(_Entry(d.day, track, d.plays, d.ms, d.roomMs, d.firstAt, estimated: false));
    }
    if (rows.exactSince > 0) {
      for (final b in rows.backfill) {
        final track = rows.tracks[b.videoId];
        if (track == null || b.playedAt >= rows.exactSince) continue;
        final ms = track.durMs > 0 ? track.durMs : unknownSongMs;
        out.add(_Entry(RecapDays.dayOf(b.playedAt, offsetOf(b.playedAt)), track, 1, ms, 0, b.playedAt, estimated: true));
      }
    }
    return out;
  }

  static int _bySong(String ka, _Song a, String kb, _Song b) {
    final byPlays = b.plays.compareTo(a.plays);
    if (byPlays != 0) return byPlays;
    final byMs = b.ms.compareTo(a.ms);
    return byMs != 0 ? byMs : ka.compareTo(kb);
  }

  static int _byTime(String ka, _Song a, String kb, _Song b) {
    final byMs = b.ms.compareTo(a.ms);
    if (byMs != 0) return byMs;
    final byPlays = b.plays.compareTo(a.plays);
    return byPlays != 0 ? byPlays : ka.compareTo(kb);
  }

  static int _byArtist(String ka, _Artist a, String kb, _Artist b) {
    final byMs = b.ms.compareTo(a.ms);
    if (byMs != 0) return byMs;
    final byPlays = b.plays.compareTo(a.plays);
    return byPlays != 0 ? byPlays : ka.compareTo(kb);
  }

  static _Song? _firstSong(Map<String, _Song> songs, bool Function(Track) isHidden) {
    _Song? first;
    for (final s in songs.values) {
      if (s.firstAt == null || isHidden(s.best)) continue;
      if (first == null || s.firstAt! < first.firstAt!) first = s;
    }
    return first;
  }

  static RecapDayFavourite? _dayFavourite(Map<String, (_Song, int)> daySong, bool Function(Track) isHidden) {
    String? bestSlot;
    for (final e in daySong.entries) {
      if (isHidden(e.value.$1.best)) continue;
      final best = bestSlot == null ? null : daySong[bestSlot]!;
      if (best == null || e.value.$2 > best.$2 || (e.value.$2 == best.$2 && e.key.compareTo(bestSlot!) < 0)) bestSlot = e.key;
    }
    if (bestSlot == null) return null;
    final (song, plays) = daySong[bestSlot]!;
    return RecapDayFavourite(track: song.best, day: bestSlot.substring(0, 10), plays: plays);
  }

  /// The longest run of consecutive days in [days] (any order).
  static RecapStreak? _streak(List<String> days) {
    if (days.isEmpty) return null;
    days.sort();
    var runStart = days.first;
    var runLength = 1;
    var best = RecapStreak(1, days.first, days.first);
    for (var i = 1; i < days.length; i++) {
      if (_ordinal(days[i]) == _ordinal(days[i - 1]) + 1) {
        runLength++;
      } else {
        runStart = days[i];
        runLength = 1;
      }
      if (runLength > best.length) best = RecapStreak(runLength, runStart, days[i]);
    }
    return best;
  }

  /// Whole days since 1970-01-01 of a `YYYY-MM-DD`.
  static int _ordinal(String day) => DateTime.utc(int.parse(day.substring(0, 4)), int.parse(day.substring(5, 7)), int.parse(day.substring(8, 10))).millisecondsSinceEpoch ~/ 86400000;

  /// The age of the music, the share of the listening whose year is known, and the songs whose year is not. The year of a song
  /// is the one it came with, or else [years] (what YouTube Music said of it since). The age is told from [RecapAge.bar] of the
  /// listening known, but from half of it only when the Recap has [enough] to tell a story.
  static ({RecapAge? age, double coverage, List<String> noYear}) _age(Iterable<_Song> songs, int totalMs, int thisYear, Map<String, String> years, {required bool enough}) {
    final byYear = <int, int>{};
    final unknown = <String, int>{};
    for (final s in songs) {
      for (final e in s.msByTrack.entries) {
        final year = int.tryParse(e.key.year ?? years[e.key.videoId] ?? '');
        if (year == null || year < 1900 || year > thisYear) {
          unknown.update(e.key.videoId, (v) => v + e.value, ifAbsent: () => e.value);
          continue;
        }
        byYear.update(year, (v) => v + e.value, ifAbsent: () => e.value);
      }
    }
    final noYear = [
      for (final e in unknown.entries.toList()..sort((a, b) => a.value != b.value ? b.value.compareTo(a.value) : a.key.compareTo(b.key)))
        if (e.value > 0) e.key,
    ].take(noYearKept).toList();
    final known = byYear.values.fold(0, (a, b) => a + b);
    final coverage = totalMs <= 0 ? 0.0 : known / totalMs;
    if (totalMs <= 0 || known <= 0 || coverage < RecapAge.bar || (coverage < 0.5 && !enough)) return (age: null, coverage: coverage, noYear: noYear);
    final yearList = byYear.keys.toList()..sort();
    var seen = 0;
    var median = yearList.first;
    for (final y in yearList) {
      seen += byYear[y]!;
      if (seen * 2 >= known) {
        median = y;
        break;
      }
    }
    final decades = <int, int>{};
    byYear.forEach((y, ms) => decades.update(y ~/ 10 * 10, (v) => v + ms, ifAbsent: () => ms));
    final decade = (decades.entries.toList()..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : a.key.compareTo(b.key))).first.key;
    return (age: RecapAge(medianYear: median, age: thisYear - median + 18, decade: decade, coverage: coverage), coverage: coverage, noYear: noYear);
  }

  static RecapPersonality _personality({
    required double topFiveShare,
    required double newShare,
    required double nightShare,
    required double roomShare,
    required int firstPlays,
  }) {
    // Each label has a bar to clear; the one cleared by the most wins, and the order settles a tie
    final scores = <(RecapLabel, double, double)>[
      (RecapLabel.loyal, topFiveShare, loyalShare),
      (RecapLabel.explorer, newShare, explorerShare),
      (RecapLabel.nightOwl, nightShare, RecapEngine.nightShare),
      (RecapLabel.groupPerson, roomShare, roomLabelShare),
      (RecapLabel.repeater, firstPlays.toDouble(), repeaterPlays.toDouble()),
    ];
    (RecapLabel, double, double)? best;
    for (final s in scores) {
      if (s.$2 < s.$3) continue;
      if (best == null || s.$2 / s.$3 > best.$2 / best.$3) best = s;
    }
    return best == null ? const RecapPersonality(RecapLabel.balanced, 0) : RecapPersonality(best.$1, best.$2);
  }

  static List<RecapBadge> _badges(
    List<MapEntry<String, _Artist>> artists,
    List<MapEntry<String, _Song>> songs,
    RecapStreak? streak,
    Map<String, int> months,
    bool Function(Track) isHidden,
  ) {
    final out = <RecapBadge>[];
    for (final e in artists) {
      if (isHidden(e.value.best)) continue;
      final hours = e.value.ms ~/ _hourMs;
      final level = artistHourSteps.where((s) => hours >= s).fold(0, (a, b) => b);
      if (level > 0) out.add(RecapBadge(RecapBadgeKind.artistHours, level, subject: e.value.name, value: hours));
    }
    for (final e in songs) {
      if (isHidden(e.value.best)) continue;
      final level = songPlaySteps.where((s) => e.value.plays >= s).fold(0, (a, b) => b);
      if (level > 0) out.add(RecapBadge(RecapBadgeKind.songPlays, level, subject: e.value.best.title, value: e.value.plays));
    }
    if (streak != null) {
      final level = streakSteps.where((s) => streak.length >= s).fold(0, (a, b) => b);
      if (level > 0) out.add(RecapBadge(RecapBadgeKind.streak, level, value: streak.length));
    }
    final month = months.entries.fold<MapEntry<String, int>?>(null, (a, e) => a == null || e.value > a.value ? e : a);
    if (month != null) {
      final minutes = month.value ~/ 60000;
      final level = monthMinuteSteps.where((s) => minutes >= s).fold(0, (a, b) => b);
      if (level > 0) out.add(RecapBadge(RecapBadgeKind.monthMinutes, level, subject: month.key, value: minutes));
    }
    // The biggest steps first, so that a cut keeps what is most worth showing
    out.sort((a, b) => b.level != a.level ? b.level.compareTo(a.level) : b.value.compareTo(a.value));
    return out.take(_maxBadges).toList();
  }
}

/// One song on one day, as it was counted or as it is estimated.
class _Entry {
  _Entry(this.day, this.track, this.plays, this.ms, this.roomMs, this.firstAt, {required this.estimated})
    : key = songKey(track.title, track.artist),
      credits = artistCredits(track.artist);

  final String day;
  final Track track;
  final int plays;
  final int ms;
  final int roomMs;
  final int? firstAt;
  final bool estimated;
  final String key;

  /// The artists of the credit, in the order written; the time of the song is shared between them.
  final List<ArtistCredit> credits;

  /// What the [i]th artist of the credit has of [ms]: an equal part, the first having what does not divide.
  int shareMs(int i) {
    final n = credits.length;
    final part = ms ~/ n;
    return i == 0 ? ms - part * (n - 1) : part;
  }
}

class _Song {
  int plays = 0;
  int ms = 0;
  int roomMs = 0;
  int? firstAt;
  String firstDay = '9999-12-31';
  final days = <String>{};
  final msByTrack = <Track, int>{};

  /// The copy that was played the longest (the first, when none was).
  Track get best => msByTrack.entries.reduce((a, b) => b.value > a.value ? b : a).key;

  void add(_Entry e) {
    plays += e.plays;
    ms += e.ms;
    roomMs += e.roomMs;
    days.add(e.day);
    if (e.day.compareTo(firstDay) < 0) firstDay = e.day;
    if (e.plays > 0 && e.firstAt != null && (firstAt == null || e.firstAt! < firstAt!)) firstAt = e.firstAt;
    msByTrack.update(e.track, (v) => v + e.ms, ifAbsent: () => e.ms);
  }

  RecapSong toSong() => RecapSong(track: best, plays: plays, ms: ms, days: days.length, firstDay: firstDay);
}

class _Artist {
  int plays = 0;
  int ms = 0;
  String firstDay = '9999-12-31';
  final days = <String>{};
  final songKeys = <String>{};
  final msByTrack = <Track, int>{};
  final _msByName = <String, int>{};

  /// The copy of the artist's songs that was played the longest: the cover to show.
  Track get best => msByTrack.entries.reduce((a, b) => b.value > a.value ? b : a).key;

  /// The way the name was written for the longest time.
  String get name => _msByName.entries.reduce((a, b) => b.value > a.value ? b : a).key;

  /// [share] is the part of [e]'s time that is this artist's.
  void add(_Entry e, String written, int share) {
    plays += e.plays;
    ms += share;
    days.add(e.day);
    songKeys.add(e.key);
    if (e.day.compareTo(firstDay) < 0) firstDay = e.day;
    msByTrack.update(e.track, (v) => v + share, ifAbsent: () => share);
    _msByName.update(written, (v) => v + share, ifAbsent: () => share);
  }

  RecapArtist toArtist(String key, String first) => RecapArtist(
    key: key,
    name: name,
    plays: plays,
    ms: ms,
    songs: songKeys.length,
    days: days.length,
    firstDay: first,
    thumb: best.thumb,
  );
}

/// A room over the days of a range: its time with others, the days it was in, and the name from the latest day that had one.
class _Place {
  int ms = 0;
  String name = '';
  String _nameDay = '';
  final days = <String>{};

  void add(RecapRoom r) {
    ms += r.ms;
    if (r.ms > 0) days.add(r.day);
    if (r.name.isNotEmpty && r.day.compareTo(_nameDay) >= 0) {
      name = r.name;
      _nameDay = r.day;
    }
  }
}

/// A person over the days of a range: the time with them, the songs of theirs that played, and the name from the latest day.
class _Person {
  int ms = 0;
  int added = 0;
  String name = '';
  String _nameDay = '';

  void add(RecapRoom r) {
    ms += r.ms;
    added += r.added;
    if (r.name.isNotEmpty && r.day.compareTo(_nameDay) >= 0) {
      name = r.name;
      _nameDay = r.day;
    }
  }

  RecapCompany toCompany(String id) => RecapCompany(id: id, name: name, ms: ms, added: added);
}
