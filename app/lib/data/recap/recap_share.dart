import 'dart:math';

import '../models.dart';
import '../song_key.dart';
import 'recap_report.dart';
import 'recap_story.dart';

/// What of the Recap can be made into a picture to send on.
enum ShareKind {
  /// The year in a few lines: time, song, artist, label.
  summary,

  /// One artist as a trading card.
  artist,

  /// The best-heard songs as the lines of a till receipt.
  receipt,

  /// The best-heard artists as the line-up of a festival.
  poster,

  /// "Guess my song": a question picture and an answer picture.
  quiz,

  /// The card of the Story that is on show.
  card,
}

/// The shape of a shared picture: tall, for the stories of other apps, or square. [width] and [height] are what the picture
/// is laid out on; it is made [pixelRatio] times larger, which is 1080 px wide.
enum ShareShape {
  story(360, 640),
  square(360, 360);

  const ShareShape(this.width, this.height);

  final double width;
  final double height;

  static const pixelRatio = 3.0;

  int get pixelWidth => (width * pixelRatio).round();
  int get pixelHeight => (height * pixelRatio).round();
}

/// What the person chose for a picture: the shape, which artist, and whether their name is on it.
class ShareOptions {
  const ShareOptions({this.shape = ShareShape.story, this.artist = 0, this.name, this.others = false});

  final ShareShape shape;

  /// Which of the best-heard artists the card is of, from 0.
  final int artist;

  /// The name written on the picture, or null for none.
  final String? name;

  /// Whether the names of other people, and of rooms, may be written on a card that has them (the Story card of listening
  /// together). Off to begin with: what a friend is called is not the person's to hand on.
  final bool others;

  ShareOptions copyWith({ShareShape? shape, int? artist, String? Function()? name, bool? others}) =>
      ShareOptions(shape: shape ?? this.shape, artist: artist ?? this.artist, name: name == null ? this.name : name(), others: others ?? this.others);
}

/// Song lines on a receipt: a tall picture has room for ten, a square one for five.
int receiptRows(ShareShape shape) => shape == ShareShape.story ? 10 : 5;

/// Names on a poster: fifteen on a tall picture, nine on a square one.
int posterRows(ShareShape shape) => shape == ShareShape.story ? 15 : 9;

/// The minutes a receipt line shows for [ms]: never nought for a song that was heard.
int receiptMinutes(int ms) => max(1, (ms / 60000).round());

/// How the [count] artists of a poster are set in rows from the biggest name down: one, two, four, then the rest. Each row
/// is the indexes of its artists.
List<List<int>> posterTiers(int count) {
  const sizes = [1, 2, 4, 8];
  final tiers = <List<int>>[];
  var at = 0;
  for (final size in sizes) {
    if (at >= count) break;
    final end = min(count, at + size);
    tiers.add([for (var i = at; i < end; i++) i]);
    at = end;
  }
  return tiers;
}

/// The question of the quiz made from [report], the same one the Story asks, or null when the list has too few songs.
StoryGuessSong? quizOf(RecapReport report) => RecapStory.build(report).whereType<StoryGuessSong>().firstOrNull;

/// One picture of the video: a kind of picture and, for the quiz, which of its two it is (0 the question, 1 the answer).
typedef VideoFrame = ({ShareKind kind, int part});

/// The pictures that make the video of [report], in the order they are shown: the quiz first (question, then answer), then the
/// best songs, the line-up, the best artist, and the summary to end on. Empty when there are fewer than [minVideoFrames]: a
/// video of two pictures is a slideshow of nothing.
List<VideoFrame> videoPlanOf(RecapReport report) {
  final kinds = shareKindsOf(report);
  final frames = <VideoFrame>[
    if (kinds.contains(ShareKind.quiz)) (kind: ShareKind.quiz, part: 0),
    if (kinds.contains(ShareKind.quiz)) (kind: ShareKind.quiz, part: 1),
    if (kinds.contains(ShareKind.receipt)) (kind: ShareKind.receipt, part: 0),
    if (kinds.contains(ShareKind.poster)) (kind: ShareKind.poster, part: 0),
    if (kinds.contains(ShareKind.artist)) (kind: ShareKind.artist, part: 0),
    if (kinds.contains(ShareKind.summary)) (kind: ShareKind.summary, part: 0),
  ];
  return frames.length < minVideoFrames ? const [] : frames;
}

const minVideoFrames = 3;

/// How long each of [frames] pictures stays, in milliseconds: the video is about 18 seconds, never less than 15 or more than 30,
/// and no picture is on show for less than 3.5 seconds or for more than 6.
int videoHoldMs(int frames) => frames <= 0 ? 0 : (18000 / frames).round().clamp(3500, 6000);

/// The song under the video: the one heard most, or null when there is none.
Track? videoSongOf(RecapReport report) => report.topSongs.firstOrNull?.track;

/// The kinds of picture [report] has enough in it for, in the order they are offered.
List<ShareKind> shareKindsOf(RecapReport report) {
  if (!report.enough) return const [];
  return [
    if (report.topSongs.isNotEmpty && report.topArtists.isNotEmpty) ShareKind.summary,
    if (report.topArtists.isNotEmpty) ShareKind.artist,
    if (report.topSongs.length >= 3) ShareKind.receipt,
    if (report.topArtists.length >= 5) ShareKind.poster,
    if (quizOf(report) != null) ShareKind.quiz,
  ];
}

/// The kind that shows what the Story card [card] says best; the card itself when it is not one of them.
ShareKind shareKindForCard(StoryCard card) => switch (card) {
  StoryGuessSong() => ShareKind.quiz,
  StoryTopArtist() => ShareKind.artist,
  StoryTopArtists() => ShareKind.poster,
  StoryTopSongs() => ShareKind.receipt,
  StorySummary() => ShareKind.summary,
  _ => ShareKind.card,
};

/// Whether the Story card [card] can be shared now, given that the person has [answered] it or [revealed] it. A question
/// that is not answered would give away what it asks, so it is shared as the quiz and not as a card.
bool cardIsShareable(StoryCard card, {required bool waiting}) => switch (card) {
  StoryEnd() => false,
  StoryGuessSong() => true,
  StoryTopArtist() => true,
  _ => !waiting,
};

/// The covers a picture of [report] may draw, so that they can be fetched before the picture is made.
List<String> shareCoverUrls(RecapReport report, {StoryCard? card}) {
  final urls = <String>{};
  void add(String? url) {
    if (url != null && url.isNotEmpty) urls.add(url);
  }

  for (final song in report.topSongs.take(10)) {
    add(song.track.thumb);
  }
  for (final artist in report.topArtists.take(5)) {
    add(artist.thumb);
  }
  add(report.firstSong?.track.thumb);
  for (final track in quizOf(report)?.tracks ?? const <Track>[]) {
    add(track.thumb);
  }
  for (final song in report.topSongsByTime.take(5)) {
    add(song.track.thumb);
  }
  if (card is StoryDiscovery) {
    for (final artist in card.artists.take(5)) {
      add(artist.thumb);
    }
  }
  if (card is StoryTopAlbums) {
    for (final album in card.albums) {
      add(album.thumb);
    }
  }
  return urls.toList();
}

/// The name of the file for a picture: the kind, the year or range, and which of a pair it is. No name of a person, no room.
String shareFileName(ShareKind kind, ShareShape shape, {int? year, String part = ''}) {
  final when = year == null ? 'recap' : 'recap-$year';
  return 'sapoche-$when-${kind.name}${part.isEmpty ? '' : '-$part'}-${shape == ShareShape.story ? '9x16' : '1x1'}';
}

/// The name of the file of the video: the year or range, and the shape. No name of a person, no room.
String shareVideoFileName({int? year}) => 'sapoche-${year == null ? 'recap' : 'recap-$year'}-video-9x16';

/// The song of [artist] that was heard the longest in [report]'s best-heard list, or null when none of theirs is in it.
RecapSong? topSongOf(RecapReport report, RecapArtist artist) {
  for (final song in report.topSongsByTime) {
    if (artistCredits(song.track.artist).any((c) => c.key == artist.key)) return song;
  }
  return null;
}
