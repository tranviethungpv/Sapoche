import '../models.dart';

/// A stretch of days, both ends included, as `YYYY-MM-DD` on the clock of the person (the days sort as text).
class RecapRange {
  const RecapRange(this.from, this.to);

  /// Every day there is.
  const RecapRange.all() : from = '0000-01-01', to = '9999-12-31';

  RecapRange.year(int year) : from = '${_pad(year, 4)}-01-01', to = '${_pad(year, 4)}-12-31';

  RecapRange.month(int year, int month)
    : from = '${_pad(year, 4)}-${_pad(month, 2)}-01',
      to = '${_pad(year, 4)}-${_pad(month, 2)}-${_pad(DateTime.utc(year, month + 1, 0).day, 2)}';

  final String from;
  final String to;

  bool contains(String day) => day.compareTo(from) >= 0 && day.compareTo(to) <= 0;

  static String _pad(int n, int width) => n.toString().padLeft(width, '0');
}

/// One song, the copies of it that are the same song counted together (see `songKey`).
class RecapSong {
  const RecapSong({required this.track, required this.plays, required this.ms, required this.days, required this.firstDay});

  /// The copy that was played the longest.
  final Track track;
  final int plays;
  final int ms;

  /// On how many days it was heard.
  final int days;
  final String firstDay;
}

/// One artist, named in the credit of a song (see `artistCredits`): the time of a song of several artists is shared between them.
class RecapArtist {
  const RecapArtist({
    required this.key,
    required this.name,
    required this.plays,
    required this.ms,
    required this.songs,
    required this.days,
    required this.firstDay,
    this.thumb,
  });

  final String key;
  final String name;
  final int plays;
  final int ms;

  /// How many different songs of theirs were heard.
  final int songs;
  final int days;

  /// The first day they were heard at all, not only in the range.
  final String firstDay;

  /// The cover of the song of theirs that was heard the longest.
  final String? thumb;
}

/// [ms] of listening in a bucket of time: a month (`YYYY-MM`) or a day (`YYYY-MM-DD`).
class RecapBucket {
  const RecapBucket(this.key, this.ms);

  final String key;
  final int ms;
}

/// Days in a row that something was heard, from [from] to [to].
class RecapStreak {
  const RecapStreak(this.length, this.from, this.to);

  final int length;
  final String from;
  final String to;
}

/// The song heard most often in a single day.
class RecapDayFavourite {
  const RecapDayFavourite({required this.track, required this.day, required this.plays});

  final Track track;
  final String day;
  final int plays;
}

/// The year the songs come from, to say how old the music is: the middle year, weighted by how long each was heard.
class RecapAge {
  const RecapAge({required this.medianYear, required this.age, required this.decade, required this.coverage});

  final int medianYear;

  /// This year minus [medianYear] plus 18: people hold on most to the music of the years around that age.
  final int age;

  /// The decade the most time went to (1990, 2000, ...).
  final int decade;

  /// The share of the listening (0 to 1) that the years were known for.
  final double coverage;

  /// The least coverage that tells the age: under it the middle year of a few songs would stand for all of them.
  static const bar = 0.25;

  /// From this on the age is told as a plain fact; between [bar] and this it says how much it stands on.
  static const sure = 0.8;

  /// Whether the age stands on only part of the listening, so that the page says how much.
  bool get partial => coverage < sure;
}

enum RecapLabel { loyal, explorer, nightOwl, groupPerson, repeater, balanced }

/// The label that fits the listening, and the number that earned it (a share from 0 to 1, or for [RecapLabel.repeater] how
/// many times the first song was heard).
class RecapPersonality {
  const RecapPersonality(this.label, this.value);

  final RecapLabel label;
  final double value;
}

enum RecapBadgeKind { artistHours, songPlays, streak, monthMinutes }

/// A milestone reached, against the person's own past only. [level] is the highest step reached (10, 50, 100 hours; 100
/// plays; 30, 100 days; 1000 minutes); [subject] is the artist or song, when there is one.
class RecapBadge {
  const RecapBadge(this.kind, this.level, {this.subject, this.value = 0});

  final RecapBadgeKind kind;
  final int level;
  final String? subject;
  final int value;
}

/// A person the time was spent with, by the name they had when they were last heard.
class RecapCompany {
  const RecapCompany({required this.id, required this.name, required this.ms, required this.added});

  final String id;
  final String name;

  /// How long this person was in the room while the music played here.
  final int ms;

  /// How many of the songs they put on the queue played.
  final int added;
}

/// A room, by the name it had when it was last heard (empty when it had none), and the time spent there with others.
class RecapPlace {
  const RecapPlace({required this.name, required this.ms, required this.days});

  final String name;
  final int ms;
  final int days;
}

/// The time spent listening with others (rooms), from what this device saw. Null in a report when it is under the bar.
class RecapTogether {
  const RecapTogether({
    required this.totalMs,
    required this.places,
    required this.people,
    required this.peopleCount,
    required this.addedByMe,
    required this.topAdder,
    required this.topSong,
    required this.topSongMs,
  });

  /// The time in a room with at least one other member there and listening along.
  final int totalMs;

  /// Up to three rooms, the longest first.
  final List<RecapPlace> places;

  /// Up to three people, the longest together first.
  final List<RecapCompany> people;

  /// How many different people there were.
  final int peopleCount;

  /// How many of this person's songs played in a room.
  final int addedByMe;

  /// The one whose songs played most (not this person), or null when nobody's did.
  final RecapCompany? topAdder;

  /// The song heard longest in rooms, and how long.
  final RecapSong? topSong;
  final int topSongMs;
}

/// What the listening of a range comes to. Immutable; [RecapEngine.compute] makes it from the rows the native side keeps.
class RecapReport {
  const RecapReport({
    required this.range,
    required this.totalMs,
    required this.estimatedMs,
    required this.songCount,
    required this.artistCount,
    required this.enough,
    required this.dataSince,
    required this.exactSince,
    required this.topSongs,
    required this.topSongsByTime,
    required this.topArtists,
    required this.firstSong,
    required this.byMonth,
    required this.byDay,
    required this.hours,
    required this.peakHour,
    required this.streak,
    required this.busiestDay,
    required this.dayFavourite,
    required this.roomShare,
    required this.newArtists,
    required this.discoveryKnown,
    required this.age,
    required this.personality,
    required this.badges,
    this.together,
    this.devices = 1,
    this.newArtistCount = 0,
    this.ageCoverage = 0,
    this.noYear = const [],
  });

  /// A range with nothing in it.
  factory RecapReport.empty(RecapRange range) => RecapReport(
    range: range,
    totalMs: 0,
    estimatedMs: 0,
    songCount: 0,
    artistCount: 0,
    enough: false,
    dataSince: null,
    exactSince: null,
    topSongs: const [],
    topSongsByTime: const [],
    topArtists: const [],
    firstSong: null,
    byMonth: const [],
    byDay: const [],
    hours: List.filled(24, 0),
    peakHour: null,
    streak: null,
    busiestDay: null,
    dayFavourite: null,
    roomShare: 0,
    newArtists: const [],
    discoveryKnown: false,
    age: null,
    personality: null,
    badges: const [],
  );

  final RecapRange range;

  /// All the listening of the range, in ms, the songs that are hidden from the lists included.
  final int totalMs;

  /// The part of [totalMs] that is an estimate from before the time was counted as it played.
  final int estimatedMs;

  /// Different songs and artists with a listen that counted (30 seconds or more).
  final int songCount;
  final int artistCount;

  /// Whether there is enough to tell a story: 30 songs and 5 artists (below that the numbers show and the story stays shut).
  final bool enough;

  /// The first day anything was kept for, over all the time, or null when nothing is. The numbers before it are not there.
  final String? dataSince;

  /// The day the time began to be counted as it plays; the days before are an estimate. Null when nothing is estimated.
  final String? exactSince;

  /// Up to 100, the most played first (ties go to the longer time).
  final List<RecapSong> topSongs;

  /// Up to 100, the longest heard first.
  final List<RecapSong> topSongsByTime;

  /// Up to 100, the longest heard first.
  final List<RecapArtist> topArtists;

  /// The song the range was opened with (the earliest first listen), or null.
  final RecapSong? firstSong;
  final List<RecapBucket> byMonth;

  /// Every day with listening in it, in order.
  final List<RecapBucket> byDay;

  /// The ms heard in each hour of the day, 24 of them. Only counted time, never an estimate.
  final List<int> hours;
  final int? peakHour;
  final RecapStreak? streak;
  final RecapBucket? busiestDay;
  final RecapDayFavourite? dayFavourite;

  /// The share of the time (0 to 1) that was in a room.
  final double roomShare;

  /// The artists first heard in the range, the longest heard first. Only meaningful when [discoveryKnown].
  final List<RecapArtist> newArtists;

  /// How many artists were first heard in the range (all of them, where [newArtists] keeps the first hundred). Only meaningful
  /// when [discoveryKnown].
  final int newArtistCount;

  /// Whether there is data from before the range, so that "first heard in the range" says something.
  final bool discoveryKnown;
  final RecapAge? age;

  /// The share of the listening (0 to 1) that the year of the song is known for, whether or not it was enough to tell the age.
  final double ageCoverage;

  /// The songs of the range whose year is not known, the longest heard first, at most `RecapEngine.noYearKept`: what is asked
  /// of YouTube Music to tell the age.
  final List<String> noYear;
  final RecapPersonality? personality;
  final List<RecapBadge> badges;

  /// The time with others in rooms, or null when there was too little of it to say anything (see `RecapEngine.togetherBar`).
  final RecapTogether? together;

  /// How many of the person's devices the rows come from (see `RecapRows.devices`).
  final int devices;
}
