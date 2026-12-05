import 'models.dart';

/// Words that describe a recording or a video of it rather than the song: "(Official Video)", "[Lyrics]",
/// "(Remastered 2009)". "Remix", "Live", "Acoustic", "Cover" are not among them: those are other recordings.
final _noise = RegExp(
  r'official|video|audio|lyric|visuali[sz]er|\bm/?v\b|\bhd\b|\bhq\b|\b4k\b|remaster|\bclip\b|full (song|album)|\bfeat\b|\bft\b',
  caseSensitive: false,
);
final _brackets = RegExp(r'\s*[(\[][^)\]]*[)\]]');
final _featTail = RegExp(r'\s+(feat|ft)\.?\s.*$', caseSensitive: false);
final _artistSplit = RegExp(
  r'\s*(?:,|&|\bx\b|\bfeat\.?|\bft\.?|\bvà\b|\band\b)\s*',
  caseSensitive: false,
);
final _channelSuffix = RegExp(
  r'\s*(?:-\s*topic|vevo|official(?:\s+channel)?)$',
  caseSensitive: false,
);
final _punctuation = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

String _plain(String text) =>
    text.toLowerCase().replaceAll(_punctuation, ' ').trim();

/// [text] in plain letters: lower case, only letters and digits, one space between words.
String plainName(String text) => _plain(text);

/// The first artist of a credit like "A, B & C" without "- Topic", "VEVO" or "Official", in plain letters.
///
/// Asked for the same few thousand credits over and over (every list that is ranked or filtered), and made with
/// four regular expressions, so the last ones are kept like the keys of [songKey].
String mainArtist(String credit) {
  final kept = _artists.remove(credit);
  if (kept != null) return _artists[credit] = kept;
  if (_artists.length >= 4000) _artists.remove(_artists.keys.first);
  var text = credit.trim().replaceFirst(_channelSuffix, '');
  text = text.split(_artistSplit).first.replaceFirst(_channelSuffix, '');
  return _artists[credit] = _plain(text);
}

final _artists = <String, String>{};

/// The first artist of a credit as it is written, without "- Topic", "VEVO" or "Official": for showing a name.
String displayArtist(String credit) {
  final text = credit.trim().replaceFirst(_channelSuffix, '');
  return text.split(_artistSplit).first.replaceFirst(_channelSuffix, '').trim();
}

/// One name of a credit: [key] is the name in plain letters (what tells two artists apart), [name] as it is written.
class ArtistCredit {
  const ArtistCredit(this.key, this.name);

  final String key;
  final String name;

  @override
  bool operator ==(Object other) => other is ArtistCredit && other.key == key && other.name == name;

  @override
  int get hashCode => Object.hash(key, name);

  @override
  String toString() => 'ArtistCredit($name)';
}

/// Bands whose name holds "&", "and" or a comma, so that they are not taken for several artists. A name that goes "A & the B"
/// is a band too, and needs no entry.
const _bandNames = [
  'Simon & Garfunkel',
  'Mumford & Sons',
  'Hall & Oates',
  'Earth, Wind & Fire',
  'Crosby, Stills, Nash & Young',
  'Crosby, Stills & Nash',
  'Brooks & Dunn',
  'Years & Years',
  'Of Monsters and Men',
  'Of Mice & Men',
  'Coheed and Cambria',
  'Belle and Sebastian',
];

final _bands = RegExp(
  '(?:${[for (final n in _bandNames) RegExp.escape(n).replaceAll(RegExp(r'\s+'), r'\s+').replaceAll('&', '(?:&|and)')].join('|')})',
  caseSensitive: false,
);
/// What parts a credit into names: a comma, "&", "and", "x", "feat.", "ft." and the Vietnamese "và" (the word edges of the
/// plain `_artistSplit` do not hold for "và", whose last letter is not an ASCII word letter).
final _creditSplit = RegExp(r'\s*(?:,|&|\s+x\s+|\bfeat\.?|\bft\.?|\s+và\s+|\band\b)\s*', caseSensitive: false);
final _bandOfThe = RegExp(r'\s(&|and)\s+(?=the\s)', caseSensitive: false);

/// How many names of one credit are kept: a credit with more is a list of a compilation, not a song of that many artists.
const _maxCredits = 6;

/// Every artist of a credit like "A, B & C" ("A feat. B", "A x B"), in the order written, each once. A band such as
/// "Simon & Garfunkel" or "Florence & the Machine" is one artist. Empty for a credit with no name.
List<ArtistCredit> artistCredits(String credit) {
  final kept = _credits.remove(credit);
  if (kept != null) return _credits[credit] = kept;
  if (_credits.length >= 4000) _credits.remove(_credits.keys.first);
  // What must not be split is put away behind letters that no separator is made of, and brought back after
  final held = <String>[];
  var text = credit.trim().replaceAllMapped(_bands, (m) {
    held.add(m[0]!);
    return '\uE000${held.length - 1}\uE001';
  });
  text = text.replaceAllMapped(_bandOfThe, (m) => ' ${m[1] == '&' ? '\uE002' : '\uE003'} ');
  final out = <ArtistCredit>[];
  final seen = <String>{};
  for (final raw in text.split(_creditSplit)) {
    final name = raw
        .replaceAllMapped(RegExp('\uE000(\\d+)\uE001'), (m) => held[int.parse(m[1]!)])
        .replaceAll('\uE002', '&')
        .replaceAll('\uE003', 'and')
        .trim()
        .replaceFirst(_channelSuffix, '')
        .trim();
    final key = _plain(name);
    if (key.isEmpty || !seen.add(key)) continue;
    out.add(ArtistCredit(key, name));
    if (out.length == _maxCredits) break;
  }
  return _credits[credit] = List.unmodifiable(out);
}

final _credits = <String, List<ArtistCredit>>{};

/// The title of the song in plain letters, without what only describes the recording.
String songTitle(String title, String artist) {
  var text = title.replaceAllMapped(
    _brackets,
    (m) => _noise.hasMatch(m[0]!) ? '' : m[0]!,
  );
  final artistName = mainArtist(artist);
  // "Title | Artist | AUDIO": what is left of the bars once the artist and the tags are gone
  final parts = text
      .split(RegExp(r'\s+\|\s+'))
      .where(
        (part) =>
            part.isNotEmpty &&
            !_noise.hasMatch(part) &&
            (artistName.isEmpty || _plain(part) != artistName),
      )
      .toList();
  if (parts.isNotEmpty) text = parts.first;
  // "Artist - Title"
  final dash = text.indexOf(' - ');
  if (dash > 0 &&
      artistName.isNotEmpty &&
      _plain(text.substring(0, dash)).contains(artistName)) {
    text = text.substring(dash + 3);
  }
  text = text.replaceFirst(_featTail, '');
  final plain = _plain(text);
  return plain.isEmpty ? _plain(title) : plain;
}

final _keys = <String, String>{};

/// What tells one song from another: its name and its first artist, in plain letters. Lists ask for the keys of
/// the same songs over and over as they redraw, so the last few thousand are kept.
String songKey(String title, String artist) {
  final name = '$title\u0000$artist';
  final kept = _keys.remove(name);
  if (kept != null) return _keys[name] = kept;
  if (_keys.length >= 4000) _keys.remove(_keys.keys.first);
  return _keys[name] = '${songTitle(title, artist)}|${mainArtist(artist)}';
}

/// An audio release and a video of it, or a song put on two lists twice, are one song when their names match
/// and their lengths are close: videos often start with a few seconds of something else.
bool sameSong(Track a, Track b) {
  if (a.videoId == b.videoId) return true;
  if (songKey(a.title, a.artist) != songKey(b.title, b.artist)) return false;
  if (a.durMs <= 0 || b.durMs <= 0) return true;
  final longer = a.durMs > b.durMs ? a.durMs : b.durMs;
  final tolerance = longer * 0.08 > 15000 ? longer * 0.08 : 15000;
  return (a.durMs - b.durMs).abs() <= tolerance;
}

/// [tracks] with each song once: the first of the tracks that are the same song stays, the others go.
List<T> uniqueSongs<T extends Track>(Iterable<T> tracks) {
  final byKey = <String, List<T>>{};
  final kept = <T>[];
  for (final track in tracks) {
    final same = byKey.putIfAbsent(
      songKey(track.title, track.artist),
      () => [],
    );
    if (same.any((other) => sameSong(other, track))) continue;
    same.add(track);
    kept.add(track);
  }
  return kept;
}
