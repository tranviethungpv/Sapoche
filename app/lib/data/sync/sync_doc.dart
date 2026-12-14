import 'package:flutter/foundation.dart';

/// A playlist as the synced library keeps it. [uid] (the key it is stored under) is made by the sync engine and is the same on
/// every phone; the id a phone's own database gave it means nothing elsewhere.
@immutable
class SyncPlaylist {
  const SyncPlaylist({
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    this.folder,
    this.songs = const [],
    this.offline = false,
  });

  final String name;

  /// The uid of its folder, or null.
  final String? folder;
  final int createdAt;
  final int updatedAt;
  final List<String> songs;

  /// Its songs are kept on the phone (the switch of the playlist); a phone that cannot download keeps the flag all the same.
  final bool offline;

  factory SyncPlaylist.fromJson(Map<String, Object?> json) => SyncPlaylist(
    name: json['name'] as String? ?? '',
    folder: json['folder'] as String?,
    createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
    updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
    songs: [for (final id in json['songs'] as List? ?? const []) id as String],
    offline: json['offline'] as bool? ?? false,
  );

  Map<String, Object?> toJson() => {
    'name': name,
    if (folder != null) 'folder': folder,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    'songs': songs,
    if (offline) 'offline': true,
  };

  SyncPlaylist copyWith({
    String? name,
    Object? folder = _keep,
    int? createdAt,
    int? updatedAt,
    List<String>? songs,
    bool? offline,
  }) => SyncPlaylist(
    name: name ?? this.name,
    folder: identical(folder, _keep) ? this.folder : folder as String?,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    songs: songs ?? this.songs,
    offline: offline ?? this.offline,
  );

  /// What a person can see of it: times do not count, so a rename and back is no change.
  @override
  bool operator ==(Object other) =>
      other is SyncPlaylist &&
      other.name == name &&
      other.folder == folder &&
      other.offline == offline &&
      listEquals(other.songs, songs);

  @override
  int get hashCode => Object.hash(name, folder, offline, Object.hashAll(songs));
}

const Object _keep = Object();

@immutable
class SyncFolder {
  const SyncFolder({required this.name, required this.createdAt, required this.updatedAt, this.offline = false});

  final String name;
  final int createdAt;
  final int updatedAt;

  /// The songs of its playlists are kept on the phone.
  final bool offline;

  factory SyncFolder.fromJson(Map<String, Object?> json) => SyncFolder(
    name: json['name'] as String? ?? '',
    createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
    updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
    offline: json['offline'] as bool? ?? false,
  );

  Map<String, Object?> toJson() => {
    'name': name,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    if (offline) 'offline': true,
  };

  @override
  bool operator ==(Object other) => other is SyncFolder && other.name == name && other.offline == offline;

  @override
  int get hashCode => Object.hash(name, offline);
}

/// A song or artist the person blocked, or a mark they put on the taste: [label] is what the screen shows.
@immutable
class SyncMark {
  const SyncMark({required this.label, required this.at});

  final String label;
  final int at;

  @override
  bool operator ==(Object other) => other is SyncMark && other.label == label;

  @override
  int get hashCode => label.hashCode;
}

/// One listen: which song and when. A set of these is the history.
typedef Listen = (String id, int at);

/// Optional details carried with a listen: where it came from and how much of the song played.
typedef ListenMeta = ({String? source, int? pct});

/// Another phone that syncs this library: what it calls itself and when it last did.
@immutable
class SyncDevice {
  const SyncDevice({required this.label, required this.seenAt});

  final String label;
  final int seenAt;
}

/// The library as it is kept on the server, sealed: what a person keeps (likes, playlists, folders, history, what was blocked
/// or marked on the taste) with the details of every song they point to. The same shape serves a snapshot of one phone, the
/// copy the last sync left ("base") and the merge of them; see `sync_merge.dart`.
class SyncDoc {
  SyncDoc({
    Map<String, Map<String, Object?>>? songs,
    Map<String, int>? likes,
    Map<String, SyncFolder>? folders,
    Map<String, SyncPlaylist>? playlists,
    Set<Listen>? history,
    Map<Listen, ListenMeta>? listenMeta,
    Map<Listen, String?>? skips,
    this.historyClearedAt = 0,
    Map<String, SyncMark>? blocked,
    Map<String, SyncMark>? marks,
    Map<String, int>? downloads,
    Map<String, SyncDevice>? devices,
  }) : songs = songs ?? {},
       likes = likes ?? {},
       folders = folders ?? {},
       playlists = playlists ?? {},
       history = history ?? {},
       listenMeta = listenMeta ?? {},
       skips = skips ?? {},
       blocked = blocked ?? {},
       marks = marks ?? {},
       downloads = downloads ?? {},
       devices = devices ?? {};

  static const version = 1;

  /// The details of each song named below, by video id: title, artist, thumb, durMs, explicit, year.
  final Map<String, Map<String, Object?>> songs;

  /// Liked songs by video id, with the time each was liked.
  final Map<String, int> likes;
  final Map<String, SyncFolder> folders;
  final Map<String, SyncPlaylist> playlists;
  final Set<Listen> history;

  /// Optional `source` and `pct` for entries in [history] that have them.
  final Map<Listen, ListenMeta> listenMeta;

  /// Songs left after a few seconds: `(videoId, at)` -> optional `source`.
  final Map<Listen, String?> skips;

  /// The listens before this time were cleared by the person, on some phone.
  final int historyClearedAt;

  /// Blocked songs and artists, and marks on the taste, by `kind|key`.
  final Map<String, SyncMark> blocked;
  final Map<String, SyncMark> marks;

  /// Songs that were downloaded on some phone, by video id, with the time. Only ever added to: a phone that takes one off does
  /// not take it off the others, and one that never had it fetches it once (see `applyMerged`).
  final Map<String, int> downloads;
  final Map<String, SyncDevice> devices;

  bool get isEmpty =>
      likes.isEmpty &&
      playlists.isEmpty &&
      folders.isEmpty &&
      history.isEmpty &&
      skips.isEmpty &&
      blocked.isEmpty &&
      marks.isEmpty &&
      downloads.isEmpty;

  /// The video ids something in the document points to.
  Set<String> get referenced => {
    ...likes.keys,
    ...downloads.keys,
    for (final p in playlists.values) ...p.songs,
    for (final (id, _) in history) id,
    for (final (id, _) in skips.keys) id,
  };

  Map<String, Object?> toJson() => {
    'v': version,
    'songs': songs,
    'likes': likes,
    'folders': {for (final e in folders.entries) e.key: e.value.toJson()},
    'playlists': {for (final e in playlists.entries) e.key: e.value.toJson()},
    'history': [
      for (final h in history)
        if (listenMeta[h] case final m? when m.source != null || m.pct != null)
          [h.$1, h.$2, m.source, m.pct]
        else
          [h.$1, h.$2],
    ],
    if (skips.isNotEmpty)
      'skips': [
        for (final e in skips.entries) [e.key.$1, e.key.$2, if (e.value != null) e.value],
      ],
    'historyClearedAt': historyClearedAt,
    'blocked': _marksJson(blocked),
    'marks': _marksJson(marks),
    if (downloads.isNotEmpty) 'downloads': downloads,
    'devices': {
      for (final e in devices.entries) e.key: {'label': e.value.label, 'seenAt': e.value.seenAt},
    },
  };

  /// Reads a document; throws [FormatException] when it is not one or comes from a newer app.
  factory SyncDoc.fromJson(Map<String, Object?> json) {
    if ((json['v'] as num?)?.toInt() case final v? when v > version) {
      throw const FormatException('Made by a newer version of Sapoche');
    }
    Map<String, Object?> map(Object? value) => (value as Map?)?.cast<String, Object?>() ?? const {};
    final history = <Listen>{};
    final listenMeta = <Listen, ListenMeta>{};
    for (final item in json['history'] as List? ?? const []) {
      final row = item as List;
      final listen = (row[0] as String, (row[1] as num).toInt());
      history.add(listen);
      final source = row.length > 2 ? row[2] as String? : null;
      final pct = row.length > 3 ? (row[3] as num?)?.toInt() : null;
      if (source != null || pct != null) {
        final prev = listenMeta[listen];
        listenMeta[listen] = (source: prev?.source ?? source, pct: prev?.pct ?? pct);
      }
    }
    final skips = <Listen, String?>{};
    for (final item in json['skips'] as List? ?? const []) {
      final row = item as List;
      final key = (row[0] as String, (row[1] as num).toInt());
      final source = row.length > 2 ? row[2] as String? : null;
      skips[key] = skips[key] ?? source;
    }
    return SyncDoc(
      songs: {for (final e in map(json['songs']).entries) e.key: map(e.value)},
      likes: {for (final e in map(json['likes']).entries) e.key: (e.value as num).toInt()},
      folders: {for (final e in map(json['folders']).entries) e.key: SyncFolder.fromJson(map(e.value))},
      playlists: {for (final e in map(json['playlists']).entries) e.key: SyncPlaylist.fromJson(map(e.value))},
      history: history,
      listenMeta: listenMeta,
      skips: skips,
      historyClearedAt: (json['historyClearedAt'] as num?)?.toInt() ?? 0,
      blocked: _marksFrom(json['blocked']),
      marks: _marksFrom(json['marks']),
      downloads: {for (final e in map(json['downloads']).entries) e.key: (e.value as num).toInt()},
      devices: {
        for (final e in map(json['devices']).entries)
          e.key: SyncDevice(
            label: map(e.value)['label'] as String? ?? '',
            seenAt: (map(e.value)['seenAt'] as num?)?.toInt() ?? 0,
          ),
      },
    );
  }

  static List<List<Object?>> _marksJson(Map<String, SyncMark> marks) => [
    for (final e in marks.entries) [e.key, e.value.label, e.value.at],
  ];

  static Map<String, SyncMark> _marksFrom(Object? list) => {
    for (final item in list as List? ?? const [])
      (item as List)[0] as String: SyncMark(label: item[1] as String, at: (item[2] as num).toInt()),
  };

  /// What [referenced] points to in [from], for the documents a merge makes.
  static Map<String, Map<String, Object?>> songsOf(Set<String> ids, Iterable<Map<String, Map<String, Object?>>> from) {
    final found = <String, Map<String, Object?>>{};
    for (final table in from) {
      for (final id in ids) {
        final song = table[id];
        if (song != null) found.putIfAbsent(id, () => song);
      }
    }
    return found;
  }

  /// True when [a] and [b] carry the exact same library content (ignoring `devices`), checked structurally without encoding JSON.
  static bool sameContent(SyncDoc a, SyncDoc b) {
    if (identical(a, b)) return true;
    if (a.historyClearedAt != b.historyClearedAt) return false;
    if (a.likes.length != b.likes.length ||
        a.downloads.length != b.downloads.length ||
        a.history.length != b.history.length ||
        a.listenMeta.length != b.listenMeta.length ||
        a.skips.length != b.skips.length ||
        a.folders.length != b.folders.length ||
        a.playlists.length != b.playlists.length ||
        a.blocked.length != b.blocked.length ||
        a.marks.length != b.marks.length ||
        a.songs.length != b.songs.length) {
      return false;
    }
    for (final e in a.likes.entries) {
      if (b.likes[e.key] != e.value) return false;
    }
    for (final e in a.downloads.entries) {
      if (b.downloads[e.key] != e.value) return false;
    }
    if (!a.history.containsAll(b.history)) return false;
    for (final e in a.listenMeta.entries) {
      if (b.listenMeta[e.key] != e.value) return false;
    }
    for (final e in a.skips.entries) {
      if (!b.skips.containsKey(e.key) || b.skips[e.key] != e.value) return false;
    }
    for (final e in a.folders.entries) {
      final o = b.folders[e.key];
      if (o == null ||
          o.name != e.value.name ||
          o.createdAt != e.value.createdAt ||
          o.updatedAt != e.value.updatedAt ||
          o.offline != e.value.offline) {
        return false;
      }
    }
    for (final e in a.playlists.entries) {
      final o = b.playlists[e.key];
      if (o == null ||
          o.name != e.value.name ||
          o.folder != e.value.folder ||
          o.createdAt != e.value.createdAt ||
          o.updatedAt != e.value.updatedAt ||
          o.offline != e.value.offline ||
          !listEquals(o.songs, e.value.songs)) {
        return false;
      }
    }
    if (!_sameMarks(a.blocked, b.blocked) || !_sameMarks(a.marks, b.marks)) return false;
    for (final e in a.songs.entries) {
      final o = b.songs[e.key];
      if (o == null || !mapEquals(o, e.value)) return false;
    }
    return true;
  }

  static bool _sameMarks(Map<String, SyncMark> a, Map<String, SyncMark> b) {
    for (final e in a.entries) {
      final o = b[e.key];
      if (o == null || o.label != e.value.label || o.at != e.value.at) return false;
    }
    return true;
  }
}
