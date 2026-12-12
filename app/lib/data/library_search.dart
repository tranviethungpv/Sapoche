import 'library_controller.dart';
import 'models.dart';

/// What of the library has the words asked for in its name: songs (liked, heard lately, on the phone, kept on the
/// phone), playlists and folders. Searched on the device, at once, in every language: the words are found without
/// their marks ("son tung" finds "Sơn Tùng"), in any order, each at the start of a word or inside one.
class LibraryMatches {
  const LibraryMatches({
    this.songs = const [],
    this.playlists = const [],
    this.folders = const [],
  });

  final List<Track> songs;
  final List<SavedPlaylist> playlists;
  final List<PlaylistFolder> folders;

  bool get isEmpty => songs.isEmpty && playlists.isEmpty && folders.isEmpty;

  /// The most songs given back: a list longer than this is a search that needs more words.
  static const songLimit = 100;
}

LibraryMatches searchLibrary(LibraryController library, String query) {
  final words = foldMarks(query).split(' ').where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return const LibraryMatches();
  bool has(String text) {
    final folded = foldMarks(text);
    return words.every(folded.contains);
  }

  final seen = <String>{};
  final songs = <Track>[];
  final albums = {
    for (final song in library.local) song.track.videoId: song.album,
  };
  for (final track in [
    ...library.liked,
    for (final entry in library.recent) entry.track,
    for (final entry in library.downloaded) entry.track,
    for (final song in library.local) song.track,
  ]) {
    if (songs.length >= LibraryMatches.songLimit) break;
    if (!seen.add(track.videoId)) continue;
    if (has('${track.title} ${track.artist} ${albums[track.videoId] ?? ''}')) {
      songs.add(track);
    }
  }
  return LibraryMatches(
    songs: songs,
    playlists: [
      for (final p in library.playlists)
        if (has(p.name)) p,
    ],
    folders: [
      for (final f in library.folders)
        if (has(f.name)) f,
    ],
  );
}

/// [text] in lower case without the marks of its letters (Vietnamese, and the accents of other Latin alphabets), with
/// one space between its words.
String foldMarks(String text) {
  final out = StringBuffer();
  for (final rune in text.toLowerCase().runes) {
    final char = String.fromCharCode(rune);
    out.write(_bare[char] ?? char);
  }
  return out.toString().replaceAll(_spaces, ' ').trim();
}

final _spaces = RegExp(r'\s+');

final Map<String, String> _bare = {
  for (final (bare, marked) in const [
    ('a', 'àáạảãâầấậẩẫăằắặẳẵäåā'),
    ('e', 'èéẹẻẽêềếệểễëē'),
    ('i', 'ìíịỉĩïî'),
    ('o', 'òóọỏõôồốộổỗơờớợởỡöøō'),
    ('u', 'ùúụủũưừứựửữüûū'),
    ('y', 'ỳýỵỷỹÿ'),
    ('d', 'đ'),
    ('c', 'ç'),
    ('n', 'ñ'),
  ])
    for (final char in marked.split('')) char: bare,
};
