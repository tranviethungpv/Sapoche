import 'dart:convert';
import 'dart:io';

import 'package:sapoche/data/chat_extra.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart';
import 'package:sapoche/data/recap/musicbrainz.dart';
import 'package:sapoche/data/recap/recap_import.dart';
import 'package:sapoche/data/recap/recap_info.dart';
import 'package:sapoche/data/recap/recap_rows.dart';

import '../fake_backend.dart';

/// The one set of songs, albums and people every screen of the picture set is drawn from, so that two runs on two
/// versions of the app show the same words and can be compared pixel by pixel. It is made to be awkward: long titles in
/// Vietnamese, a song with no length, one with no album, one with no plays.
const longVi = MusicTrack(
  videoId: 'long00000vi',
  title: 'Chúng Ta Của Hiện Tại (Phiên Bản Đặc Biệt Kèm Lời Bài Hát)',
  artist: 'Sơn Tùng M-TP',
  durMs: 305000,
  explicit: true,
  year: '2020',
  artistId: 'UCsontung',
  album: 'Chúng Ta Của Hiện Tại',
  albumId: 'MPREb_hientai',
  stats: '205M plays',
  isSong: true,
  thumb: 'https://lh3.googleusercontent.com/long00000vi=w120-h120-l90-rj',
);
const noLength = MusicTrack(
  videoId: 'nolength000',
  title: 'No Length Yet',
  artist: 'Anna Lee',
  durMs: 0,
  artistId: 'UCanna',
  album: 'First Light',
  albumId: 'MPREb_first',
  isSong: true,
  thumb: 'https://lh3.googleusercontent.com/nolength000=w120-h120-l90-rj',
);
const noAlbum = MusicTrack(
  videoId: 'noalbum0000',
  title: 'Single With No Album',
  artist: 'Binh & The Long Named Band Of Friends',
  durMs: 187000,
  artistId: 'UCbinh',
  stats: '734K plays',
  isSong: true,
  thumb: 'https://lh3.googleusercontent.com/noalbum0000=w120-h120-l90-rj',
);
const hello = MusicTrack(
  videoId: 'hello000000',
  title: 'Hello',
  artist: 'Adele',
  durMs: 295000,
  explicit: true,
  year: '2015',
  artistId: 'UCadele',
  album: '25',
  albumId: 'MPREb_25',
  stats: '1.4B plays',
  isSong: true,
  thumb: 'https://lh3.googleusercontent.com/hello000000=w120-h120-l90-rj',
);
const clip = MusicTrack(
  videoId: 'clip0000000',
  title: 'Official Music Video',
  artist: 'Zen',
  durMs: 241000,
  artistId: 'UCzen',
  stats: '12M views',
  thumb: 'https://i.ytimg.com/vi/clip0000000/hqdefault.jpg',
);

const tracks = [longVi, noLength, noAlbum, hello, clip];

/// The first song as the radio of YouTube Music has it when it is a video: with its likes.
const longViVideo = MusicTrack(
  videoId: 'long00000vi',
  title: 'Chúng Ta Của Hiện Tại (Phiên Bản Đặc Biệt Kèm Lời Bài Hát)',
  artist: 'Sơn Tùng M-TP',
  durMs: 305000,
  artistId: 'UCsontung',
  stats: '205M views · 4.2M likes',
  thumb: 'https://i.ytimg.com/vi/long00000vi/hqdefault.jpg',
);

String _comments(String name) => File('test/fixtures/comments/$name').readAsStringSync();

/// What YouTube answers when the player asks for the comments of the song: its page, then the first page of them (the
/// pictures are of the first only, so any token is answered with it). The people in them are made up.
Future<String> shotComments(String body) async =>
    (jsonDecode(body) as Map).containsKey('videoId') ? _comments('watch_next.json') : _comments('page_top.json');

/// What YouTube answers of a song whose comments are turned off.
Future<String> shotCommentsOff(String body) async => _comments('watch_next_off.json');

/// What the player gets when YouTube cannot be reached.
Future<String> shotCommentsFail(String body) async => throw const SocketException('offline');

const albumPage = CollectionPage(
  id: 'MPREb_hientai',
  title: 'Chúng Ta Của Hiện Tại',
  kind: 'Album',
  year: '2020',
  owner: 'Sơn Tùng M-TP',
  ownerId: 'UCsontung',
  description: 'A single, released on its own.',
  thumb: 'https://lh3.googleusercontent.com/MPREb_hientai=w544-h544-l90-rj',
  stats: ['5 songs', '21 minutes'],
  tracks: tracks,
);

const artistPage = ArtistPage(
  id: 'UCsontung',
  name: 'Sơn Tùng M-TP',
  subscribers: '9.2M subscribers',
  thumb: 'https://lh3.googleusercontent.com/UCsontung=w1000-h560-p-l90-rj',
  description:
      'Nguyễn Thanh Tùng, known by his stage name Sơn Tùng M-TP, is a singer and songwriter. '
      'He began releasing songs online in 2011 and has been in the charts ever since.',
  topSongs: tracks,
  albums: [
    Release(
      id: 'MPREb_hientai',
      title: 'Chúng Ta Của Hiện Tại',
      subtitle: '2020', thumb: 'https://lh3.googleusercontent.com/MPREb_hientai=w226-h226-l90-rj'),
    Release(id: 'MPREb_first', title: 'First Light', subtitle: '2017', thumb: 'https://lh3.googleusercontent.com/MPREb_first=w226-h226-l90-rj'),
  ],
  singles: [Release(id: 'MPREb_one', title: 'One Of Those', subtitle: '2021', thumb: 'https://lh3.googleusercontent.com/MPREb_one=w226-h226-l90-rj')],
  similar: [
    ArtistCard(id: 'UCanna', name: 'Anna Lee', thumb: 'https://lh3.googleusercontent.com/UCanna=w226-h226-l90-rj'),
    ArtistCard(id: 'UCbinh', name: 'Binh', thumb: 'https://lh3.googleusercontent.com/UCbinh=w226-h226-l90-rj'),
  ],
);

const homeData = MusicHome(
  chips: [
    MoodChip(label: 'Relax', params: 'p-relax'),
    MoodChip(label: 'Workout', params: 'p-work'),
    MoodChip(label: 'Focus', params: 'p-focus'),
  ],
  shelves: [
    MusicShelf(title: 'Quick picks', tracks: tracks),
    MusicShelf(
      title: 'Featured playlists for you',
      playlists: [
        Release(id: 'PL1', title: 'Calm Evenings', subtitle: 'Playlist', thumb: 'https://lh3.googleusercontent.com/PL1=w226-h226-l90-rj'),
        Release(id: 'PL2', title: 'Sơn Tùng M-TP Mix', subtitle: 'Mix', thumb: 'https://lh3.googleusercontent.com/PL2=w226-h226-l90-rj'),
        Release(id: 'PL3', title: 'Morning Run', subtitle: 'Playlist', thumb: 'https://lh3.googleusercontent.com/PL3=w226-h226-l90-rj'),
      ],
    ),
    MusicShelf(
      title: 'Albums for you',
      albums: [
        Release(
          id: 'MPREb_hientai',
          title: 'Chúng Ta Của Hiện Tại',
          subtitle: 'Sơn Tùng M-TP', thumb: 'https://lh3.googleusercontent.com/MPREb_hientai=w226-h226-l90-rj'),
        Release(id: 'MPREb_first', title: 'First Light', subtitle: 'Anna Lee', thumb: 'https://lh3.googleusercontent.com/MPREb_first=w226-h226-l90-rj'),
        Release(id: 'MPREb_25', title: '25', subtitle: 'Adele', thumb: 'https://lh3.googleusercontent.com/MPREb_25=w226-h226-l90-rj'),
      ],
    ),
    MusicShelf(
      title: 'Similar artists',
      artists: [
        ArtistCard(id: 'UCanna', name: 'Anna Lee', thumb: 'https://lh3.googleusercontent.com/UCanna=w226-h226-l90-rj'),
        ArtistCard(id: 'UCbinh', name: 'Binh', thumb: 'https://lh3.googleusercontent.com/UCbinh=w226-h226-l90-rj'),
        ArtistCard(id: 'UCadele', name: 'Adele', thumb: 'https://lh3.googleusercontent.com/UCadele=w226-h226-l90-rj'),
      ],
    ),
  ],
);

final searchData = SearchResults(
  chips: const [
    SearchChip(label: 'Songs', params: 'p-songs'),
    SearchChip(label: 'Albums', params: 'p-albums'),
  ],
  items: [
    for (final t in tracks)
      SearchItem(
        kind: t.isSong ? 'song' : 'video',
        id: t.videoId,
        title: t.title,
        subtitle: '${t.isSong ? 'Song' : 'Video'} · ${t.artist}',
        track: t,
      ),
    const SearchItem(
      kind: 'album',
      id: 'MPREb_hientai',
      title: 'Chúng Ta Của Hiện Tại',
      subtitle: 'Album · Sơn Tùng M-TP · 2020',
    ),
  ],
);

const lyricsData = Lyrics(
  lines: [
    LyricLine(0, 'Hello, it\'s me'),
    LyricLine(4000, 'I was wondering if after all these years'),
    LyricLine(9000, 'You\'d like to meet, to go over everything'),
    LyricLine(14000, 'They say that time\'s supposed to heal ya'),
  ],
);

/// A library as a person with taste would have it: liked songs, and songs played lately.
void fillLibrary(FakeBackend b) {
  final now = DateTime.now();
  b.likedSongs = [...tracks];
  b.recentSongs = [
    for (final (i, t) in tracks.indexed)
      // Days before today at noon, so that "Yesterday" stays yesterday whenever the pictures are drawn
      HistoryEntry(track: t, at: DateTime(now.year, now.month, now.day - 1 - i, 12), plays: 1 + i),
  ];
}

/// Outside a room, playing the first song of an album with two songs queued by hand ahead of the rest of the album.
RoomSnapshot splitQueue() => RoomSnapshot(
  phase: 'paused',
  index: 0,
  label: albumPage.title,
  queue: [
    for (final (i, t) in tracks.indexed)
      QueueEntry(
        id: 'q$i',
        videoId: t.videoId,
        title: t.title,
        artist: t.artist,
        durMs: t.durMs,
        thumb: t.thumb,
        explicit: t.explicit,
        year: t.year,
        addedBy: '',
        queued: i == 1 || i == 2,
      ),
  ],
);

/// Three people in a room, a queue of five and the first song playing.
RoomSnapshot busyRoom({String phase = 'playing', int index = 0, Link link = Link.connected, bool video = false, String? theme, String? cover}) {
  final base = sampleRoom(phase: phase, index: index, songs: 0);
  return RoomSnapshot(
    theme: theme,
    room: base.room,
    link: link,
    you: base.you,
    phase: phase,
    index: index,
    video: video,
    ownerId: 'me',
    members: const [
      Member(id: 'me', name: 'Anna', ready: true),
      Member(id: 'b', name: 'Bình', ready: true),
      Member(id: 'c', name: 'Cường', ready: true),
    ],
    queue: [
      for (final (i, t) in tracks.indexed)
        QueueEntry(
          id: 'q$i',
          videoId: t.videoId,
          title: t.title,
          artist: t.artist,
          durMs: t.durMs,
          thumb: i == 0 && cover != null ? 'https://i.ytimg.com/vi/$cover/hqdefault.jpg' : t.thumb,
          explicit: t.explicit,
          year: t.year,
          addedBy: const ['me', 'b', 'c'][i % 3],
        ),
    ],
  );
}

/// A log that has everything the log page shows: the run before this one ended in a crash, quiet noise to fold, a few
/// warnings, an error with a stack, a mark with a note and a main line or two. Days are counted from today, so "Today" and
/// "Yesterday" are what the page says on any day.
List<String> shotLog({DateTime? now}) {
  final at = now ?? DateTime.now();
  String stamp(int daysAgo, String clock) {
    final d = at.subtract(Duration(days: daysAgo));
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.month)}-${two(d.day)} $clock';
  }

  return [
    '${stamp(1, '21:14:02.120')} K [log] ---- process started ---- 1.54.0+116',
    '${stamp(1, '21:14:03.001')} I [play] loaded Chúng Ta Của Hiện Tại',
    '${stamp(1, '21:14:03.440')} K [room] connected to wss://sapoche.example/room',
    for (var i = 0; i < 12; i++) '${stamp(1, '21:14:${10 + i}.000')} D [sync] drift=${i * 7}ms smoothed=${i * 5}ms offset=3ms rtt=41ms',
    '${stamp(1, '21:31:20.500')} W [room] closed: 1006',
    '${stamp(1, '21:31:20.900')} W [room] reconnecting in 2000ms',
    '${stamp(1, '21:31:25.010')} E [crash] uncaught on main: java.lang.IllegalStateException: Player is released @ app.sapoche.PlaybackService.onUpdate:412 | app.sapoche.SapocheBridge.handle:871 | android.os.Handler.dispatchMessage:106',
    '${stamp(0, '08:02:11.300')} K [log] ---- process started ---- 1.54.1+117',
    '${stamp(0, '08:02:11.320')} E [exit] reason=CRASH importance=100 at=${stamp(1, '21:31:25')} description=',
    '${stamp(0, '08:02:12.000')} I [bridge] server set',
    for (var i = 0; i < 5; i++) '${stamp(0, '08:02:13.${100 + i}')} D [http] request position=${i * 262144} length=262144',
    '${stamp(0, '08:02:14.800')} K [room] connected to wss://sapoche.example/room',
    "${stamp(0, '08:02:15.200')} K [sync] following 'Chúng Ta Của Hiện Tại' from server time 1763880135200",
    for (var i = 0; i < 24; i++) '${stamp(0, '08:02:${16 + (i ~/ 2)}.${i.isEven ? '000' : '500'}')} D [sync] drift=${(i * 13) % 90}ms smoothed=${(i * 11) % 70}ms offset=3ms rtt=38ms',
    '${stamp(0, '08:09:40.250')} W [sync] stalled for 3100ms, 0ms buffered now',
    '${stamp(0, '08:09:40.260')} W [sync] weak network: the room may run ahead of this device',
    '${stamp(0, '08:09:48.000')} I [sync] network is good again',
    '${stamp(0, '08:12:03.100')} K [mark] the person marked this moment: music stopped for everyone',
    '${stamp(0, '08:12:04.500')} E [player] player error, recovering (#1): ERROR_CODE_IO_NETWORK_CONNECTION_FAILED',
    '${stamp(0, '08:12:09.000')} I [play] loaded Em Của Ngày Hôm Qua',
    for (var i = 0; i < 6; i++) '${stamp(0, '08:12:1$i.000')} D [sync] drift=${i * 9}ms smoothed=${i * 6}ms offset=3ms rtt=40ms',
    '${stamp(0, '08:14:30.000')} I [update] checking for a new version',
    '${stamp(0, '08:14:31.200')} I [update] up to date',
  ];
}

/// A year of listening for the Recap: the awkward songs above and 35 more by 11 artists, over every few days of 2026 (fixed
/// dates, so that two runs draw the same), with evenings and nights busier, some of it in a room.
void fillRecap(FakeBackend b) {
  final songs = <Track>[
    ...tracks,
    for (var i = 0; i < 35; i++)
      Track(
        videoId: 'recap${i.toString().padLeft(6, '0')}',
        title: 'Bài hát số ${i + 1}',
        artist: ['Hà Anh Tuấn', 'Mỹ Tâm', 'Đen Vâu', 'Adele', 'Zen', 'Anna Lee', 'Orange', 'Hoàng Dũng', 'Min', 'Chillies', 'Vũ.'][i % 11],
        durMs: 180000 + i * 4000,
        year: '${1998 + (i * 7) % 27}',
      ),
  ];
  final days = <RecapDay>[];
  final hours = <RecapHour>[];
  for (var n = 0; n < 60; n++) {
    // Every fifth day from the 5th of January: 60 days up to the end of October
    final date = DateTime.utc(2026, 1, 5).add(Duration(days: n * 5));
    final day = '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    for (var k = 0; k < 3; k++) {
      final song = songs[(n * 3 + k * 7 + (n % 4 == 0 ? 0 : k)) % songs.length];
      days.add(RecapDay(day: day, videoId: song.videoId, plays: 1 + (n + k) % 6, ms: (190 + 40 * k + n) * 1000, roomMs: n % 3 == 0 ? 120000 : 0, firstAt: 1000000 + n * 10 + k));
    }
    hours.add(RecapHour(day: day, hour: 21 + n % 3, ms: 55 * 60000));
    hours.add(RecapHour(day: day, hour: 8 + n % 2, ms: 20 * 60000));
    if (n % 5 == 0) hours.add(RecapHour(day: day, hour: 1, ms: 25 * 60000));
  }
  b.recap = RecapRows(
    days: days,
    hours: hours,
    rooms: _recapRooms(),
    tracks: {for (final t in songs) t.videoId: t},
    exactSince: DateTime.utc(2026, 1, 5).millisecondsSinceEpoch,
  );
  final now = DateTime.now();
  b.recentSongs = [HistoryEntry(track: songs.first, at: DateTime(now.year, now.month, now.day, 12), plays: 1)];
}

/// Time with others in rooms: a family room with three friends (one with a long name) and a room with no name.
List<RecapRoom> _recapRooms() {
  const hour = 3600000;
  RecapRoom row(String day, String room, String id, String name, {int ms = 0, int added = 0}) => RecapRoom(day: day, roomKey: room, memberId: id, name: name, ms: ms, added: added);
  return [
    row('2026-02-14', 'k1', RecapRoom.roomId, 'Phòng cả nhà', ms: 5 * hour),
    row('2026-02-14', 'k1', 'a1', 'Minh Anh', ms: 5 * hour, added: 14),
    row('2026-02-14', 'k1', 'a2', 'Bảo Ngọc', ms: 2 * hour, added: 6),
    row('2026-02-14', 'k1', RecapRoom.meId, 'Tôi', added: 11),
    row('2026-06-20', 'k1', RecapRoom.roomId, 'Phòng cả nhà', ms: 3 * hour),
    row('2026-06-20', 'k1', 'a1', 'Minh Anh', ms: 3 * hour, added: 4),
    row('2026-06-20', 'k1', 'a3', 'Trần Quốc Thịnh Phát', ms: hour + 30 * 60000, added: 2),
    row('2026-08-02', 'k2', RecapRoom.roomId, '', ms: 45 * 60000),
    row('2026-08-02', 'k2', 'a3', 'Trần Quốc Thịnh Phát', ms: 45 * 60000),
  ];
}

/// [fillRecap] with a cover on every song, as the ones from YouTube have, so that the pictures to share have covers to draw.
/// The Recap with the year of only some of the songs: the one in [every] keeps it, the others have none. No time with others, so
/// that the page ends a little below the age of the music.
void fillRecapSomeYears(FakeBackend b, {required int every}) {
  fillRecap(b);
  final rows = b.recap;
  b.recap = RecapRows(
    days: rows.days,
    hours: rows.hours,
    backfill: rows.backfill,
    tracks: {
      for (final (i, t) in rows.tracks.values.indexed)
        t.videoId: Track(videoId: t.videoId, title: t.title, artist: t.artist, durMs: t.durMs, thumb: t.thumb, year: i % every == 0 ? t.year : null),
    },
    exactSince: rows.exactSince,
  );
}

void fillRecapWithCovers(FakeBackend b) {
  fillRecap(b);
  final rows = b.recap;
  b.recap = RecapRows(
    days: rows.days,
    hours: rows.hours,
    backfill: rows.backfill,
    rooms: rows.rooms,
    tracks: {
      for (final t in rows.tracks.values)
        t.videoId: Track(videoId: t.videoId, title: t.title, artist: t.artist, durMs: t.durMs, year: t.year, thumb: 'https://i.ytimg.com/vi/${t.videoId}/hqdefault.jpg'),
    },
    exactSince: rows.exactSince,
  );
}

/// What is known of the songs and artists of [fillRecap]: every song is on one of seven albums (names long and short, one with a title
/// of many words), the artists have genres and countries, so that the albums, the genres and the passport have something to say.
/// Nothing is asked of anyone: every answer is there and recent.
RecapInfo shotRecapInfo(FakeBackend b) {
  final today = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 86400000;
  final info = RecapInfo(
    songLookup: (id) async => throw StateError('a shot asks nobody'),
    artistLookup: (name) async => throw StateError('a shot asks nobody'),
  );
  const albums = [
    ('Những bản tình ca bất hủ của một thời đã xa', 'Hà Anh Tuấn'),
    ('Tâm 9', 'Mỹ Tâm'),
    ('Show', 'Đen Vâu'),
    ('25', 'Adele'),
    ('Nơi này có anh', 'Sơn Tùng M-TP'),
    ('Chillies Live at the Opera House, Sydney, deluxe edition', 'Chillies'),
    ('Min', 'Min'),
  ];
  var n = 0;
  for (final t in b.recap.tracks.values) {
    final (name, _) = albums[n++ % albums.length];
    info.songs[t.videoId] = SongInfo(album: name, albumId: 'MPRE${(n - 1) % albums.length}', day: today);
  }
  const artists = {
    'hà anh tuấn': (['v-pop', 'ballad'], 'VN'),
    'mỹ tâm': (['v-pop', 'pop'], 'VN'),
    'đen vâu': (['hip hop', 'rap'], 'VN'),
    'adele': (['pop', 'soul'], 'GB'),
    'zen': (['indie pop'], 'VN'),
    'anna lee': (['pop'], 'US'),
    'orange': (['v-pop', 'r&b'], 'VN'),
    'hoàng dũng': (['indie pop', 'pop'], 'VN'),
    'min': (['v-pop'], 'VN'),
    'chillies': (['pop rock', 'rock'], 'VN'),
    'vũ': (['indie folk', 'folk'], 'VN'),
  };
  artists.forEach((key, v) => info.artists[key] = ArtistInfo(genres: v.$1, country: v.$2, matched: true, day: today));
  return info;
}

/// Listening brought in from ListenBrainz: three years before Sapoche, with the songs and artists of them (names long and short).
RecapImporter shotImporter() {
  ImportedYear year(int y, int plays, List<(String, String, int)> songs, List<(String, int)> artists) => ImportedYear(
    year: y,
    plays: plays,
    byMonth: [for (var m = 0; m < 12; m++) plays ~/ 12 + (m * 37 + y) % 40],
    songs: [for (final (a, t, n) in songs) ImportedSong(artist: a, title: t, plays: n)],
    artists: [for (final (n, p) in artists) ImportedArtist(name: n, plays: p)],
  );
  return RecapImporter(
    reader: ListenBrainzReader(userAgent: 'shot'),
    history: ImportedHistory(
      day: 20800,
      years: [
        year(2025, 3120, [('Hà Anh Tuấn', 'Tháng tư là lời nói dối của em', 94), ('Mỹ Tâm', 'Đừng hỏi em', 81), ('Radiohead', 'Creep', 60)], [('Hà Anh Tuấn', 612), ('Mỹ Tâm', 401), ('Radiohead', 220)]),
        year(2024, 8431, [('Queen', 'Bohemian Rhapsody', 140), ('Adele', 'Hello', 120), ('Đen Vâu', 'Đi về nhà', 99)], [('Queen', 910), ('Adele', 720), ('Đen Vâu', 650)]),
        year(2023, 412, [('Coldplay', 'Yellow', 30)], [('Coldplay', 80)]),
      ],
    ),
  );
}

/// The shot room with nothing on its queue: the same friends, and no bar of the player at the foot of the pages.
RoomSnapshot quietRoom() {
  final base = busyRoom();
  return RoomSnapshot(room: base.room, link: Link.connected, you: base.you, ownerId: 'me', members: base.members);
}

/// [fillRecap] with a year before it: 2025 is 32 songs of the same 12 artists, a day each every week, before the day the time began to
/// be counted as it plays, so that the Time Machine has a year to set 2026 beside (and an estimate to say so). No time with others,
/// so that the Time Machine ends the page.
void fillRecapTwoYears(FakeBackend b) {
  fillRecap(b);
  final rows = b.recap;
  final songs = rows.tracks.values.toList();
  final before = <RecapDay>[];
  for (var n = 0; n < 32; n++) {
    final date = DateTime.utc(2025, 1, 6).add(Duration(days: n * 7));
    final day = '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    before.add(RecapDay(day: day, videoId: songs[(n * 7) % songs.length].videoId, plays: 1 + n % 4, ms: (150 + n * 12) * 1000, roomMs: 0, firstAt: 500000 + n));
    before.add(RecapDay(day: day, videoId: songs[(n * 7 + 3) % songs.length].videoId, plays: 1, ms: 180 * 1000, roomMs: 0, firstAt: 500100 + n));
  }
  b.recap = RecapRows(days: [...before, ...rows.days], hours: rows.hours, backfill: rows.backfill, tracks: rows.tracks, exactSince: rows.exactSince);
}

/// A chat of the shot room long enough to scroll: the three of them talking about what plays, the newest last.
List<ChatMessage> shotChat() {
  const lines = [
    ('b', 'Bình', 'Bài này hay quá, ai thêm vậy?'),
    ('me', 'Anna', 'Mình đó'),
    ('c', 'Cường', 'Đoạn điệp khúc nghe cuốn thật'),
    ('b', 'Bình', 'Cho thêm vài bài của Hà Anh Tuấn đi'),
    ('me', 'Anna', 'Ok, để mình xếp vào cuối hàng đợi'),
    ('c', 'Cường', 'Tối nay nghe tới mấy giờ?'),
    ('b', 'Bình', 'Tới khi nào buồn ngủ thì thôi'),
    ('me', 'Anna', 'Bài kế tiếp là bài mình thích nhất năm nay, nghe thử nhé, đoạn cuối có tiếng piano rất đẹp'),
    ('c', 'Cường', 'Hay thật'),
    ('b', 'Bình', 'Âm lượng bên mình hơi nhỏ, chắc tại tai nghe'),
    ('me', 'Anna', 'Thử tắt chế độ tiết kiệm pin xem'),
    ('b', 'Bình', 'Được rồi, nghe rõ rồi'),
    ('c', 'Cường', 'Mai nghe tiếp nha'),
    ('me', 'Anna', 'Chắc chắn rồi'),
  ];
  return [
    for (final (i, (by, name, text)) in lines.indexed)
      ChatMessage(
        id: i + 1,
        by: by,
        name: name,
        text: text,
        at: 1790660600000 + i * 90000,
        cid: by == 'me' ? 'c${i + 1}' : null,
      ),
  ];
}

/// The Recap cards of two friends of the shot room ("b" and "c") and of this person, as the chat of [room] has them.
List<ChatMessage> recapChat({bool mine = true}) {
  RecapCardArtist artist(String name, int minutes) => RecapCardArtist(key: name.toLowerCase(), name: name, minutes: minutes);
  ChatMessage card(int id, String by, String name, RecapCardExtra extra) =>
      ChatMessage(id: id, by: by, name: name, text: extra.standIn(name), at: 1790660600000 + id * 60000, x: extra.toJson());
  return [
    card(
      1,
      'b',
      'Bình',
      RecapCardExtra(
        year: 2026,
        minutes: 41200,
        days: 301,
        artistCount: 212,
        top: [artist('Hà Anh Tuấn', 5200), artist('Mỹ Tâm', 3100), artist('Đen Vâu', 2700), artist('Adele', 1200)],
        newArtists: 120,
        nightPercent: 34,
        age: 27,
        label: 'nightOwl',
        song: (videoId: 'dQw4w9WgXcQ', title: 'Bài hát số 1', artist: 'Hà Anh Tuấn'),
      ),
    ),
    card(
      2,
      'c',
      'Cường',
      RecapCardExtra(
        year: 2026,
        minutes: 28800,
        days: 244,
        artistCount: 96,
        top: [artist('Đen Vâu', 4800), artist('Min', 2200), artist('Hoàng Dũng', 1600), artist('Mỹ Tâm', 900)],
        newArtists: 18,
        nightPercent: 8,
        age: 24,
        label: 'loyal',
      ),
    ),
    if (mine)
      card(
        3,
        'me',
        'Anna',
        RecapCardExtra(
          year: 2026,
          minutes: 33900,
          days: 270,
          artistCount: 140,
          top: [artist('Mỹ Tâm', 4100), artist('Hà Anh Tuấn', 3900), artist('Zen', 1800), artist('Adele', 1500)],
          newArtists: 55,
          nightPercent: 17,
          age: 26,
          label: 'explorer',
        ),
      ),
  ];
}

/// Somebody who comes back to two tastes (three artists in the morning, two at night), with liked songs not heard for
/// long and new songs to try: the cards of "Made for you" on Home.
void fillTastes(FakeBackend b, {bool covers = true}) {
  Track one(String id, String title, String artist) => Track(
    videoId: id,
    title: title,
    artist: artist,
    durMs: 200000,
    thumb: covers ? 'https://i.ytimg.com/vi/$id/hqdefault.jpg' : null,
  );
  final now = DateTime.now();
  final listens = <HistoryEntry>[];
  for (var d = 1; d <= 8; d++) {
    final day = DateTime(now.year, now.month, now.day).subtract(Duration(days: 2 * d));
    for (final (i, a) in ['Sơn Tùng M-TP', 'HIEUTHUHAI', 'MONO'].indexed) {
      listens.add(HistoryEntry(track: one('t1$i${d % 4}aaaaaaa', 'Song ${d % 4}', a), at: day.add(Duration(hours: 8, minutes: 4 * i))));
    }
    for (final (i, a) in ['Adele', 'Lana Del Rey'].indexed) {
      listens.add(HistoryEntry(track: one('t2$i${d % 4}aaaaaaa', 'Song ${d % 4}', a), at: day.add(Duration(hours: 22, minutes: 4 * i))));
    }
  }
  b.listenResults = listens;
  final byId = <String, HistoryEntry>{};
  for (final e in listens) {
    final kept = byId[e.track.videoId];
    byId[e.track.videoId] = HistoryEntry(
      track: e.track,
      at: kept == null || e.at.isAfter(kept.at) ? e.at : kept.at,
      plays: (kept?.plays ?? 0) + 1,
    );
  }
  b.recentSongs = byId.values.toList()..sort((a, b) => b.at.compareTo(a.at));
  b.likedSongs = [for (var i = 0; i < 4; i++) one('fav${i}aaaaaaaa', 'Old $i', i.isEven ? 'Đen' : 'Vũ.')];
  b.discoverSongs = [for (var i = 0; i < 4; i++) one('new${i}aaaaaaaa', 'New $i', i.isEven ? 'Hoàng Dũng' : 'Tlinh')];
  // The mix of the time of day, in the evening unless SHOTS_DAY_PART names another (morning, afternoon, night)
  b.contextMixResult = ContextMix(
    bucket: Platform.environment['SHOTS_DAY_PART'] ?? 'evening',
    tracks: [for (var i = 0; i < 6; i++) one('ctx${i}aaaaaaaa', 'Evening $i', i.isEven ? 'Ngọt' : 'Vũ.')],
  );
}
