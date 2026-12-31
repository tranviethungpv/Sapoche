import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/chat_media.dart';
import 'package:sapoche/data/log_line.dart' show LogLevel;
import 'package:sapoche/data/library_controller.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart';
import 'package:sapoche/data/recap/recap_rows.dart';
import 'package:sapoche/data/song_key.dart';
import 'package:sapoche/frame_boost.dart';

/// In-memory [Backend] that records calls and lets a test push state.
class FakeBackend implements Backend {
  final _events = StreamController<BackendEvent>.broadcast();
  final calls = <String>[];

  void emit(BackendEvent event) => _events.add(event);

  Profile profileValue = const Profile(name: 'Anna');
  List<Track> searchResults = const [];
  Object? failWith;

  /// When set, searches wait for it, so a test can look at the loading state.
  Completer<void>? searchGate;

  @override
  Stream<BackendEvent> get events => _events.stream;

  Future<void> _record(String call) async {
    calls.add(call);
    if (failWith != null) throw failWith!;
  }

  @override
  Future<Profile> profile() async => profileValue;

  @override
  Future<void> configure({String? server, String? key}) =>
      _record('configure $server $key');

  /// What the setup link of this phone is, when it has one.
  String? setupLinkValue;

  @override
  Future<String?> setupLink() async => setupLinkValue;

  /// The folder the app may keep files in; null where there is none.
  String? cacheDir;

  @override
  Future<String?> cacheFolder() async => cacheDir;

  /// What [prepareVideo] answers, by the path it is asked about; a path not here is a video the phone cannot read. A
  /// [BackendException] among them is thrown.
  final Map<String, Object> videos = {};

  @override
  Future<VideoFile> prepareVideo(String path, int maxBytes, {bool mirror = false}) async {
    await _record('prepareVideo $path${mirror ? ' mirror' : ''}');
    final made = videos[path];
    if (made is VideoFile) return made;
    throw made is BackendException ? made : BackendException('video_unreadable', 'Cannot read it');
  }

  /// The pictures on the clipboard.
  List<PickedPhoto> clipboard = [];

  @override
  Future<bool> clipboardHasPhotos() async => clipboard.isNotEmpty;

  @override
  Future<List<PickedPhoto>> clipboardPhotos() async {
    await _record('clipboardPhotos');
    return clipboard;
  }

  @override
  Future<String> createRoom(String name) async {
    await _record('createRoom $name');
    return 'ABC234';
  }

  @override
  Future<void> join(String code, String name) => _record('join $code $name');

  @override
  Future<void> leave() => _record('leave');

  @override
  Future<void> play() => _record('play');

  @override
  Future<void> pause() => _record('pause');

  @override
  Future<void> next() => _record('next');

  @override
  Future<void> prev() => _record('prev');

  @override
  Future<void> seek(int positionMs) => _record('seek $positionMs');

  @override
  Future<void> jump(String itemId) => _record('jump $itemId');

  @override
  Future<void> setSolo(bool on) => _record('solo $on');

  @override
  Future<void> keepPlaying() => _record('keepPlaying');

  @override
  Future<void> add(Track track, {bool playNext = false, String source = ListenSource.chosen}) =>
      _record('add ${track.videoId} next=$playNext${source == ListenSource.chosen ? '' : ' source=$source'}');

  /// The songs of the last [addMany] or [playList], as they were given.
  List<Track> lastAddedMany = const [];

  @override
  Future<void> addMany(List<Track> tracks, {bool playNext = false, bool queued = true, String source = ListenSource.chosen}) {
    lastAddedMany = tracks;
    return _record(
      'addMany ${tracks.map((t) => t.videoId).join(',')} next=$playNext${queued ? '' : ' queued=false'}${source == ListenSource.chosen ? '' : ' source=$source'}',
    );
  }

  /// What the native side reports once a [playList] is done, for a test that looks at the queue it left.
  void Function(List<Track> tracks)? afterPlayList;

  /// What [queueExport] gives; null as in a room.
  QueueHandover? handover;

  /// Whether [queueImport] takes the queue (a room does not).
  bool takesQueue = true;

  @override
  Future<QueueHandover?> queueExport() async {
    await _record('queueExport');
    return handover;
  }

  @override
  Future<bool> queueImport(String json, {bool play = true}) async {
    await _record('queueImport play=$play $json');
    return takesQueue;
  }

  @override
  Future<void> playList(List<Track> tracks, {int start = 0, String? label, String source = ListenSource.chosen}) async {
    lastAddedMany = tracks;
    await _record(
      'playList ${tracks.map((t) => t.videoId).join(',')} start=$start${label == null ? '' : ' label=$label'}${source == ListenSource.chosen ? '' : ' source=$source'}',
    );
    final after = afterPlayList;
    if (after == null) return;
    after(tracks);
    await Future<void>.delayed(Duration.zero);
  }

  @override
  Future<void> setRepeat(Repeat mode) => _record('repeat ${mode.name}');

  @override
  Future<void> rename(String name) async {
    await _record('rename $name');
    profileValue = Profile(name: name);
  }

  @override
  Future<void> share(String text) => _record('share $text');

  @override
  Future<void> remove(String itemId) => _record('remove $itemId');

  @override
  Future<void> move(String itemId, int toIndex, {bool? queued}) =>
      _record('move $itemId $toIndex${queued == null ? '' : ' queued=$queued'}');

  @override
  Future<void> clear() => _record('clear');

  @override
  Future<void> clearQueued() => _record('clearQueued');

  @override
  Future<void> shuffle() => _record('shuffle');

  @override
  Future<void> setShuffle(bool on, {bool smart = false}) => _record(smart ? 'setShuffle $on smart' : 'setShuffle $on');

  @override
  Future<void> swap(String itemId, Track track) =>
      _record('swap $itemId ${track.videoId}');

  @override
  Future<void> fillRadio(String videoId) => _record('radio $videoId');

  @override
  Future<void> setVideoMode(bool on) => _record('video $on');

  @override
  Future<void> setVideoVisible(bool visible) =>
      _record('videoVisible $visible');

  @override
  Future<int> videoSurface() async {
    await _record('videoSurface');
    return 7;
  }

  @override
  Future<void> setVideoQuality(int height) => _record('videoQuality $height');

  @override
  Future<void> setPlaybackSpeed(double speed) => _record('speed $speed');

  @override
  Future<void> setVideoWatching(bool on, {int width = 0, int height = 0}) =>
      _record('watching $on ${width}x$height');

  @override
  Future<void> setScreenKept(bool on) => _record('screenKept $on');

  /// Whether this phone can show the picture in a small window.
  bool pipSupportedValue = true;

  @override
  Future<bool> pictureInPictureSupported() async => pipSupportedValue;

  @override
  Future<void> enterPictureInPicture() => _record('pipEnter');

  @override
  Future<List<Track>> search(
    String query, {
    bool songsOnly = false,
    int? limit,
  }) async {
    await _record(
      '${songsOnly ? 'search $query songs' : 'search $query'}${limit == null ? '' : ' limit=$limit'}',
    );
    await searchGate?.future;
    return searchResults;
  }

  LinkResult? lookupResult;

  @override
  Future<LinkResult?> lookup(String text) async {
    await _record('lookup $text');
    return lookupResult;
  }

  RoomInfo? roomInfoResult;

  ServerCheck serverCheckResult = const ServerCheck(
    reachable: true,
    protocol: 17,
    keyAccepted: true,
  );

  @override
  Future<ServerCheck> checkServer() async {
    await _record('checkServer');
    return serverCheckResult;
  }

  @override
  Future<RoomInfo?> roomInfo(String code) async {
    await _record('roomInfo $code');
    return roomInfoResult;
  }

  @override
  Future<void> kick(String memberId) => _record('kick $memberId');

  @override
  Future<void> setRoomName(String name) => _record('roomName $name');

  @override
  Future<void> setRoomTheme(String theme, {String? background}) =>
      _record('roomTheme $theme${background == null ? '' : ' +background'}');

  @override
  Future<void> setGuestControl(GuestControl mode) =>
      _record('guestControl ${mode.name}');

  @override
  Future<void> setRoomAutoplay(bool on) => _record('roomAutoplay $on');

  @override
  Future<void> setRoomWaitWeak(bool on) => _record('roomWaitWeak $on');

  List<Track> likedSongs = [];
  List<HistoryEntry> recentSongs = [];

  @override
  Future<List<Track>> liked() async {
    await _record('liked');
    return [...likedSongs];
  }

  @override
  Future<List<HistoryEntry>> recent() async {
    await _record('recent');
    return [...recentSongs];
  }

  List<HistoryEntry> listenResults = [];

  @override
  Future<List<HistoryEntry>> listens({int limit = 600}) async {
    await _record('listens');
    return [...listenResults];
  }

  @override
  Future<void> setLiked(Track track, bool liked) async {
    await _record('like ${track.videoId} $liked');
    likedSongs.removeWhere((t) => t.videoId == track.videoId);
    if (liked) likedSongs.insert(0, track);
  }

  @override
  Future<void> clearHistory() async {
    await _record('clearHistory');
    recentSongs = [];
  }

  /// What the listening statistics hold; a test sets it, and [recapClear] empties it.
  RecapRows recap = const RecapRows();

  /// When set, reading the listening statistics fails with it.
  Object? recapError;

  @override
  Future<RecapRows> recapRows(int from, int to) async {
    final error = recapError;
    if (error != null) throw error;
    return recap;
  }

  @override
  Future<void> recapClear() async {
    await _record('recapClear');
    recap = RecapRows(recording: recap.recording);
  }

  @override
  Future<void> recapRecording(bool on) async {
    await _record('recapRecording $on');
    recap = RecapRows(
      days: recap.days, hours: recap.hours, rooms: recap.rooms, backfill: recap.backfill, tracks: recap.tracks,
      exactSince: recap.exactSince, recording: on,
    );
  }

  final downloadList = <DownloadEntry>[];

  /// The music on the phone: what the status says, what a scan finds, and what is listed.
  LocalStatus localState = const LocalStatus();
  LocalScan localScanResult = const LocalScan();
  final localSongs = <LocalSong>[];

  /// What [localAccess] gives back when the person is asked.
  LocalAccess localAnswer = LocalAccess.granted;

  /// How many files [localImport] copies; null is the person backing out.
  int? localImported;
  final localCovers = <String, Uint8List>{};

  /// Set to pretend the phone is on mobile data.
  bool metered = false;
  StorageInfo storageInfo = const StorageInfo();

  @override
  Future<List<DownloadEntry>> downloads() async {
    await _record('downloads');
    return [...downloadList];
  }

  @override
  Future<bool> download(List<Track> tracks, {bool allowMetered = false}) async {
    await _record(
      'download ${tracks.map((t) => t.videoId).join(',')} metered=$allowMetered',
    );
    if (metered && !allowMetered) return false;
    for (final t in tracks) {
      if (downloadList.any((e) => e.track.videoId == t.videoId)) continue;
      downloadList.add(DownloadEntry(track: t, state: DownloadState.queued));
    }
    return true;
  }

  @override
  Future<void> removeDownload(String videoId) async {
    await _record('removeDownload $videoId');
    downloadList.removeWhere((e) => e.track.videoId == videoId);
  }

  @override
  Future<void> clearDownloads() async {
    await _record('clearDownloads');
    downloadList.clear();
    offlinePlaylists.clear();
    offlineFolders.clear();
  }

  @override
  Future<void> cancelDownloads() async {
    await _record('cancelDownloads');
    downloadList.removeWhere((e) => e.state == DownloadState.queued);
  }

  @override
  Future<StorageInfo> storage() async {
    await _record('storage');
    return storageInfo;
  }

  @override
  Future<void> clearPlayCache() => _record('clearPlayCache');

  /// How the notices stand; a test changes it to see the screen for another kind of device.
  NotificationInfo noticeInfo = const NotificationInfo();

  @override
  Future<NotificationInfo> notifications() async {
    await _record('notifications');
    return noticeInfo;
  }

  @override
  Future<NotificationInfo> setNotifications(bool on) async {
    await _record('notifications $on');
    // A device that has not been asked, or has refused, stays as it is
    if (noticeInfo.supported && noticeInfo.permission != NoticePermission.denied) {
      noticeInfo = _noticeInfoWith(permission: NoticePermission.granted, enabled: on);
    }
    return noticeInfo;
  }

  @override
  Future<void> setNotificationPreview(bool on) async {
    await _record('noticePreview $on');
    noticeInfo = _noticeInfoWith(preview: on);
  }

  /// What the Recap reminder was last told to plant (null: taken back), and what the phone answers about its leave.
  ({int? at, String title, String body})? recapReminderSet;
  int recapReminderCalls = 0;
  NoticePermission recapReminderLeave = NoticePermission.granted;

  @override
  Future<NoticePermission> recapReminder({int? at, String title = '', String body = '', bool ask = false}) async {
    await _record('recapReminder ${at ?? 'none'}${ask ? ' ask' : ''}');
    recapReminderCalls++;
    recapReminderSet = at == null ? null : (at: at, title: title, body: body);
    return recapReminderLeave;
  }

  /// The videos the Recap asked for: what they were made of, and how the device answers.
  bool recapVideoSupportedValue = true;
  final List<({int frames, int holdMs, String? videoId, int startMs})> videosMade = [];
  int videoCancels = 0;
  bool videoFails = false;
  bool videoWithoutMusic = false;

  /// Held until the test lets it go, to look at the sheet while the video is being made.
  Completer<void>? videoGate;

  @override
  bool get recapVideoSupported => recapVideoSupportedValue;

  @override
  Future<RecapVideo> recapVideo({required List<Uint8List> frames, required int holdMs, String? videoId, int startMs = 0}) async {
    await _record('recapVideo ${frames.length}');
    videosMade.add((frames: frames.length, holdMs: holdMs, videoId: videoId, startMs: startMs));
    await videoGate?.future;
    if (videoCancelled) {
      videoCancelled = false;
      throw BackendException('video_cancelled', 'cancelled');
    }
    if (videoFails) throw BackendException('video_failed', 'no');
    // A file that is really there: the sheet reads it to hand it on
    final file = File('${Directory.systemTemp.createTempSync('recap-video').path}/made.mp4')..writeAsBytesSync(List.filled(2048, 7));
    return RecapVideo(path: file.path, durMs: frames.length * holdMs, music: videoId != null && !videoWithoutMusic);
  }

  bool videoCancelled = false;

  @override
  Future<void> recapVideoCancel() async {
    await _record('recapVideoCancel');
    videoCancels++;
    videoCancelled = true;
    if (videoGate?.isCompleted == false) videoGate!.complete();
  }

  /// The stretches of songs the Story asked for, whether a device that plays them is pretended, and what it answers.
  bool previewSupportedValue = true;
  final List<({String videoId, int startMs})> previews = [];
  int previewStops = 0;
  bool previewBusy = false;

  @override
  bool get previewSupported => previewSupportedValue;

  @override
  Future<bool> previewPlay(String videoId, int startMs) async {
    await _record('previewPlay $startMs');
    if (previewBusy) return false;
    previews.add((videoId: videoId, startMs: startMs));
    return true;
  }

  @override
  Future<void> previewStop() async {
    await _record('previewStop');
    previewStops++;
  }

  @override
  Future<void> muteRoomNotifications(String code, int? until) async {
    await _record('muteRoom $code $until');
    final mutes = {...noticeInfo.mutes};
    if (until == null) {
      mutes.remove(code);
    } else {
      mutes[code] = until;
    }
    noticeInfo = _noticeInfoWith(mutes: mutes);
  }

  NotificationInfo _noticeInfoWith({
    NoticePermission? permission,
    bool? enabled,
    bool? preview,
    Map<String, int>? mutes,
  }) => NotificationInfo(
    supported: noticeInfo.supported,
    permission: permission ?? noticeInfo.permission,
    enabled: enabled ?? noticeInfo.enabled,
    preview: preview ?? noticeInfo.preview,
    needsInstall: noticeInfo.needsInstall,
    mutes: mutes ?? noticeInfo.mutes,
  );

  @override
  Future<void> setCacheLimit(int mb) => _record('cacheLimit $mb');

  @override
  Future<void> setAutoDownload(bool on) => _record('autoDownload $on');

  @override
  Future<void> setOfflineCellular(bool on) => _record('offlineCellular $on');

  /// The playlists and folders kept on the phone, and what [offlineRemovable] answers.
  final offlinePlaylists = <int>{};
  final offlineFolders = <int>{};
  int removable = 0;

  @override
  Future<void> setPlaylistOffline(int id, bool on, {bool remove = false}) async {
    await _record('playlistOffline $id $on${remove ? ' remove' : ''}');
    on ? offlinePlaylists.add(id) : offlinePlaylists.remove(id);
  }

  @override
  Future<void> setFolderOffline(int id, bool on, {bool remove = false}) async {
    await _record('folderOffline $id $on${remove ? ' remove' : ''}');
    on ? offlineFolders.add(id) : offlineFolders.remove(id);
  }

  @override
  Future<int> offlineRemovable({int? playlistId, int? folderId}) async {
    await _record('offlineRemovable ${playlistId ?? 'folder $folderId'}');
    return removable;
  }

  List<Track> forYouSongs = [];
  List<Track> refreshedSongs = [];
  List<String> suggestions = [];

  @override
  Future<List<Track>> forYou() async {
    await _record('forYou');
    return [...forYouSongs];
  }

  @override
  Future<List<Track>> refreshSuggestions() async {
    await _record('refreshSuggestions');
    forYouSongs = [...refreshedSongs];
    return [...forYouSongs];
  }

  List<Track> discoverSongs = [];
  ContextMix contextMixResult = const ContextMix();
  List<BlockedItem> blockedItems = [];

  @override
  Future<List<Track>> discover() async {
    await _record('discover');
    return [...discoverSongs];
  }

  @override
  Future<ContextMix> contextMix() async {
    await _record('contextMix');
    return contextMixResult;
  }

  @override
  Future<void> block(Track track, {bool artistOnly = false}) async {
    await _record(
      artistOnly ? 'block artist ${track.artist}' : 'block ${track.videoId}',
    );
    blockedItems = [
      BlockedItem(
        kind: artistOnly ? 'artist' : 'song',
        key: artistOnly ? mainArtist(track.artist) : track.videoId,
        label: artistOnly ? displayArtist(track.artist) : track.title,
      ),
      ...blockedItems,
    ];
  }

  @override
  Future<void> unblock(BlockedItem item) async {
    await _record('unblock ${item.kind} ${item.key}');
    blockedItems = [
      for (final b in blockedItems)
        if (b.kind != item.kind || b.key != item.key) b,
    ];
  }

  @override
  Future<List<BlockedItem>> blocked() async {
    await _record('blocked');
    return [...blockedItems];
  }

  @override
  Future<List<String>> suggest(String query) async {
    await _record('suggest $query');
    return suggestions;
  }

  /// The songs looked up ahead, apart from [calls]: it comes along with what a test is about.
  final warmed = <String>[];

  @override
  Future<void> warm(List<String> videoIds) async =>
      warmed.add(videoIds.join(','));

  /// What the file the person "picks" holds; null stands for backing out.
  BackupCounts? backupCounts = const BackupCounts(liked: 2, playlists: 1);

  @override
  Future<LocalStatus> localStatus() async {
    await _record('localStatus');
    return LocalStatus(
      enabled: localState.enabled,
      access: localState.access,
      count: localSongs.where((s) => !s.missing).length,
      missing: {
        for (final s in localSongs)
          if (s.missing) s.track.videoId,
      },
    );
  }

  @override
  Future<void> setLocalEnabled(bool on) async {
    await _record('setLocalEnabled');
    localState = LocalStatus(enabled: on, access: localState.access);
  }

  @override
  Future<LocalAccess> localAccess() async {
    await _record('localAccess');
    localState = LocalStatus(enabled: localState.enabled, access: localAnswer);
    return localAnswer;
  }

  @override
  Future<LocalScan> localScan() async {
    await _record('localScan');
    return localScanResult;
  }

  @override
  Future<int?> localImport() async {
    await _record('localImport');
    return localImported;
  }

  @override
  Future<List<LocalSong>> localTracks() async {
    await _record('localTracks');
    return [...localSongs];
  }

  @override
  Future<Uint8List?> localCover(String videoId) async {
    await _record('localCover');
    return localCovers[videoId];
  }

  @override
  Future<BackupCounts?> exportBackup({String? recap}) async {
    await _record('backupExport');
    exportedRecap = recap;
    return backupCounts;
  }

  /// What the last export was given for the statistics.
  String? exportedRecap;

  @override
  Future<BackupCounts?> importBackup() async {
    await _record('backupImport');
    return backupCounts;
  }

  ({String name, String text})? nextTextFile;
  AutoplayContextInfo nextAutoplayContext = AutoplayContextInfo.empty;

  @override
  Future<({String name, String text})?> pickTextFile() async {
    await _record('pickTextFile');
    return nextTextFile;
  }

  @override
  Future<void> playContextRadio(List<Track> tracks) => _record('playContextRadio');

  @override
  Future<AutoplayContextInfo> autoplayContext() async {
    await _record('autoplayContext');
    return nextAutoplayContext;
  }

  /// Holds a chip's radio back, as a slow network does; [filtered] is what each pick asked for.
  Completer<void>? filterGate;
  final filtered = <String>[];

  /// The radio of a chip gave no songs: nothing changes on the other side.
  bool filterFails = false;

  @override
  Future<bool> prepareAutoplay() async {
    await _record('prepareAutoplay');
    return prepareAutoplayResult;
  }

  /// What [prepareAutoplay] answers: whether songs of autoplay are queued after the one playing.
  bool prepareAutoplayResult = true;

  @override
  Future<void> filterAutoplay(String playlistId, {String? params, String label = ''}) async {
    await _record('filterAutoplay');
    filtered.add(label);
    await filterGate?.future;
    if (filterFails) return;
    // The side that fetched it says the chip is on only once the songs came
    final chips = nextAutoplayContext.chips;
    nextAutoplayContext = AutoplayContextInfo(
      region: nextAutoplayContext.region,
      chips: chips,
      activeChip: label.isEmpty ? null : label,
    );
  }

  /// What the sync engine reads and what it was given; the tests set them.
  String snapshotJson = '{}';
  final merged = <String>[];
  String roomKey = '';
  String? savedSyncKey;

  @override
  Future<String> librarySnapshot() async {
    await _record('librarySnapshot');
    return snapshotJson;
  }

  @override
  Future<void> libraryMerge(String json) async {
    merged.add(json);
    await _record('libraryMerge');
  }

  @override
  Future<String> serverKey() async => roomKey;

  @override
  Future<String?> syncKey() async => savedSyncKey;

  String? savedAccountSession;

  @override
  Future<String?> accountSession() async => savedAccountSession;

  @override
  Future<void> setAccountSession(String? session) async {
    savedAccountSession = session;
    await _record('setAccountSession');
  }

  @override
  Future<void> setSyncKey(String? code) async {
    savedSyncKey = code;
    await _record('setSyncKey');
  }

  @override
  Future<void> setSleep(SleepMode mode, {int minutes = 0}) =>
      _record('sleep ${mode.name} $minutes');

  @override
  Future<void> setAutoplay(bool on) => _record('autoplay $on');

  @override
  Future<void> setAutoplayDiscovery(String level) => _record('discovery $level');

  @override
  Future<void> setShareTaste(bool on) => _record('shareTaste $on');

  @override
  Future<void> setAudioQuality(AudioQuality quality) =>
      _record('audioQuality ${quality.name}');

  @override
  Future<void> setNormalizeVolume(bool on) => _record('normalizeVolume $on');

  @override
  Future<void> setCrossfade(int seconds) => _record('crossfade $seconds');

  @override
  Future<void> setEqualizer(String preset, List<int> gains) =>
      _record('equalizer $preset ${gains.join(',')}');

  @override
  Future<void> openSystemEqualizer() => _record('systemEqualizer');

  ScrobbleState scrobble = const ScrobbleState();

  /// What a connect answers: `ok`, `invalid` or `offline`.
  String scrobbleAnswer = 'ok';

  /// The same for Last.fm, which also answers `pending`; its commands are recorded with `lastfm` in front.
  ScrobbleState lastFm = const ScrobbleState();
  String lastFmAnswer = 'ok';

  /// What starting to connect Last.fm gives.
  LastFmBegin lastFmBegin = const LastFmBegin(
    token: 't1',
    url: 'https://www.last.fm/api/auth/?api_key=k&token=t1',
  );

  bool _isLastFm(String service) => service == ScrobbleServices.lastFm;

  Future<void> _recordScrobble(String service, String command) =>
      _record(_isLastFm(service) ? 'lastfm $command' : command);

  @override
  Future<ScrobbleState> scrobbleState({
    String service = ScrobbleServices.listenBrainz,
  }) async => _isLastFm(service) ? lastFm : scrobble;

  @override
  Future<ScrobbleState> scrobbleConnect(
    String token, {
    String service = ScrobbleServices.listenBrainz,
  }) async {
    await _recordScrobble(service, 'scrobbleConnect $token');
    final answer = _isLastFm(service) ? lastFmAnswer : scrobbleAnswer;
    if (answer == 'ok') {
      final connected = const ScrobbleState(connected: true, user: 'tvh');
      if (_isLastFm(service)) {
        lastFm = connected;
      } else {
        scrobble = connected;
      }
    }
    final state = _isLastFm(service) ? lastFm : scrobble;
    return ScrobbleState(
      connected: state.connected,
      user: state.user,
      nowPlaying: state.nowPlaying,
      pending: state.pending,
      reconnect: state.reconnect,
      result: answer,
    );
  }

  @override
  Future<ScrobbleState> scrobbleDisconnect({
    String service = ScrobbleServices.listenBrainz,
  }) async {
    await _recordScrobble(service, 'scrobbleDisconnect');
    return _isLastFm(service)
        ? lastFm = const ScrobbleState()
        : scrobble = const ScrobbleState();
  }

  @override
  Future<ScrobbleState> scrobbleNowPlaying(
    bool on, {
    String service = ScrobbleServices.listenBrainz,
  }) async {
    await _recordScrobble(service, 'scrobbleNowPlaying $on');
    final state = _isLastFm(service) ? lastFm : scrobble;
    final next = ScrobbleState(
      connected: state.connected,
      user: state.user,
      nowPlaying: on,
      pending: state.pending,
    );
    return _isLastFm(service) ? lastFm = next : scrobble = next;
  }

  @override
  Future<LastFmBegin> lastfmBegin() async {
    await _record('lastfmBegin');
    return lastFmBegin;
  }

  SongRadio radioResult = const SongRadio();
  RelatedPage relatedResult = const RelatedPage();
  ArtistPage artistResult = const ArtistPage(id: 'UC1', name: 'Artist');
  Lyrics? lyricsResult;
  CollectionPage collectionResult = const CollectionPage(
    id: 'PL1',
    title: 'Playlist',
  );

  /// What a search of YouTube Music answers; when not set, the songs of [searchResults].
  SearchResults? searchPageResult;

  /// The answer to a search for one kind of result, by its filter.
  final searchPageResults = <String, SearchResults>{};

  /// The answer to each [musicSearchMore] token.
  final searchMoreResults = <String, SearchResults>{};

  /// The answer to each [musicMore] token.
  final moreResults = <String, MoreTracks>{};

  /// When set, these calls wait for it, so a test can look at the loading state.
  Completer<void>? musicGate;

  /// Makes only the calls to YouTube Music fail.
  Object? musicFailWith;

  Future<T> _music<T>(String call, T value) async {
    if (musicFailWith != null) {
      calls.add(call);
      throw musicFailWith!;
    }
    await _record(call);
    await musicGate?.future;
    return value;
  }

  List<MusicShelf> trendingResult = const [];
  List<MusicTrack> songSearchResult = const [];
  List<MusicTrack> videoSearchResult = const [];
  List<SeedList> seedListsResult = const [];

  @override
  Future<void> tasteMark(String kind, String key, String label, {required bool on}) =>
      _record('tasteMark $kind $key on=$on');

  /// What [tasteProfile] gives back; when a test does not say, what the recent and liked songs make of it: a play is a
  /// point, a like two more.
  TasteProfile? tasteProfileResult;

  @override
  Future<TasteProfile> tasteProfile() async {
    await _record('tasteProfile');
    final given = tasteProfileResult;
    if (given != null) return given;
    final songs = <String, double>{};
    final artists = <String, double>{};
    final labels = <String, String>{};
    void add(Track t, double points) {
      songs.update(t.videoId, (v) => v + points, ifAbsent: () => points);
      final key = mainArtist(t.artist);
      artists.update(key, (v) => v + points, ifAbsent: () => points);
      labels[key] = displayArtist(t.artist);
    }

    for (final e in recentSongs) {
      add(e.track, e.plays.toDouble());
    }
    for (final t in likedSongs) {
      add(t, 2);
    }
    return TasteProfile(
      artists: [for (final e in artists.entries) ArtistRank(key: e.key, label: labels[e.key]!, score: e.value)],
      songs: songs,
    );
  }

  @override
  Future<List<MusicShelf>> musicTrending() =>
      _music('musicTrending', trendingResult);

  MusicHome homeResult = const MusicHome();
  Map<String, MusicHome> moodResults = {};
  List<MusicShelf> chartsResult = const [];

  @override
  Future<MusicHome> musicHome({String? params}) => _music(
    params == null ? 'musicHome' : 'musicHome $params',
    params == null ? homeResult : (moodResults[params] ?? const MusicHome()),
  );

  @override
  Future<List<MusicShelf>> musicCharts() =>
      _music('musicCharts', chartsResult);

  @override
  Future<List<MusicTrack>> musicSearch(String query, {required bool songs}) =>
      _music(
        'musicSearch ${songs ? 'songs' : 'videos'} $query',
        songs ? songSearchResult : videoSearchResult,
      );

  @override
  Future<List<SeedList>> seedLists() async {
    await _record('seedLists');
    return seedListsResult;
  }

  @override
  Future<SongRadio> musicNext(String videoId) =>
      _music('musicNext $videoId', radioResult);

  /// How many times each video was watched, by video id; null (nothing in it) is "YouTube does not say".
  final views = <String, int>{};

  @override
  Future<int?> musicViews(String videoId) async {
    await _record('musicViews $videoId');
    return views[videoId];
  }

  @override
  Future<RelatedPage> musicRelated(String videoId) =>
      _music('musicRelated $videoId', relatedResult);

  @override
  Future<ArtistPage> musicArtist(String artistId) =>
      _music('musicArtist $artistId', artistResult);

  @override
  Future<SearchResults> musicSearchPage(String query, {String? params}) async {
    final found = await _music(
      'musicSearchPage ${params ?? '-'} $query',
      (params == null ? null : searchPageResults[params]) ??
          searchPageResult ??
          SearchResults(
            items: [
              for (final t in searchResults)
                SearchItem(
                  kind: 'song',
                  id: t.videoId,
                  title: t.title,
                  track: t,
                ),
            ],
          ),
    );
    await searchGate?.future;
    return found;
  }

  @override
  Future<SearchResults> musicSearchMore(String token) => _music(
    'musicSearchMore $token',
    searchMoreResults[token] ?? const SearchResults(),
  );

  @override
  Future<CollectionPage> musicCollection(String id) =>
      _music('musicCollection $id', collectionResult);

  @override
  Future<MoreTracks> musicMore(String token) =>
      _music('musicMore $token', moreResults[token] ?? const MoreTracks());

  @override
  Future<Lyrics?> lyrics(Track track) =>
      _music('lyrics ${track.videoId}', lyricsResult);

  /// Playlists by id, in the order they were made; the songs of each in order.
  final playlistSongs = <int, List<Track>>{};
  final playlistNames = <int, String>{};
  int _nextPlaylist = 1;

  /// Folders by id, in the order they were made, and the folder each playlist is in.
  final folderNames = <int, String>{};
  final playlistFolders = <int, int>{};
  int _nextFolder = 1;

  @override
  Future<List<SavedPlaylist>> playlists() async {
    await _record('playlists');
    return [
      for (final id in playlistNames.keys.toList().reversed)
        SavedPlaylist(
          id: id,
          name: playlistNames[id]!,
          count: playlistSongs[id]!.length,
          thumbs: {
            for (final track in playlistSongs[id]!)
              if (track.thumb != null) track.thumb!,
          }.take(4).toList(),
          folderId: playlistFolders[id],
          offline: offlinePlaylists.contains(id),
        ),
    ];
  }

  @override
  Future<List<PlaylistFolder>> folders() async {
    await _record('folders');
    return [
      for (final id in folderNames.keys.toList().reversed)
        PlaylistFolder(id: id, name: folderNames[id]!, offline: offlineFolders.contains(id)),
    ];
  }

  @override
  Future<int> createFolder(String name) async {
    await _record('createFolder $name');
    final id = _nextFolder++;
    folderNames[id] = name;
    return id;
  }

  @override
  Future<void> renameFolder(int id, String name) async {
    await _record('renameFolder $id $name');
    folderNames[id] = name;
  }

  @override
  Future<void> deleteFolder(int id) async {
    await _record('deleteFolder $id');
    folderNames.remove(id);
    playlistFolders.removeWhere((_, folder) => folder == id);
  }

  @override
  Future<void> setPlaylistFolder(int id, int? folderId) async {
    await _record('setPlaylistFolder $id $folderId');
    if (folderId == null) {
      playlistFolders.remove(id);
    } else {
      playlistFolders[id] = folderId;
    }
  }

  @override
  Future<List<Track>> playlistTracks(int id) async {
    await _record('playlistTracks $id');
    return [...?playlistSongs[id]];
  }

  @override
  Future<int> createPlaylist(String name, List<Track> tracks) async {
    await _record(
      'createPlaylist $name ${tracks.map((t) => t.videoId).join(',')}',
    );
    final id = _nextPlaylist++;
    playlistNames[id] = name;
    playlistSongs[id] = [...tracks];
    return id;
  }

  @override
  Future<void> renamePlaylist(int id, String name) async {
    await _record('renamePlaylist $id $name');
    playlistNames[id] = name;
  }

  @override
  Future<void> deletePlaylist(int id) async {
    await _record('deletePlaylist $id');
    playlistNames.remove(id);
    playlistSongs.remove(id);
    playlistFolders.remove(id);
  }

  /// Songs cannot be written into a playlist.
  bool addFails = false;

  @override
  Future<int> addToPlaylist(int id, List<Track> tracks) async {
    await _record(
      'addToPlaylist $id ${tracks.map((t) => t.videoId).join(',')}',
    );
    if (addFails) throw BackendException('disk', 'no');
    final songs = playlistSongs[id]!;
    var added = 0;
    for (final t in tracks) {
      if (songs.any((s) => s.videoId == t.videoId)) continue;
      // The library stops there without a word, on every platform
      if (songs.length >= LibraryController.maxPlaylist) break;
      songs.add(t);
      added++;
    }
    return added;
  }

  @override
  Future<void> removeFromPlaylist(int id, String videoId) async {
    await _record('removeFromPlaylist $id $videoId');
    playlistSongs[id]!.removeWhere((t) => t.videoId == videoId);
  }

  @override
  Future<void> movePlaylistItem(int id, String videoId, int toIndex) async {
    await _record('movePlaylistItem $id $videoId $toIndex');
    final songs = playlistSongs[id]!;
    final at = songs.indexWhere((t) => t.videoId == videoId);
    if (at < 0) return;
    final song = songs.removeAt(at);
    songs.insert(toIndex.clamp(0, songs.length), song);
  }

  @override
  Future<void> setTrim(int ms) => _record('setTrim $ms');

  /// What [updateDownload] answers: false is "waiting for a yes to mobile data".
  bool updateOnWifi = true;

  @override
  Future<void> setDisplayPace(DisplayPace pace) => _record('pace ${pace.name}');

  @override
  Future<void> setLanguage(String code) => _record('setLanguage $code');

  @override
  Future<void> updateCheck() => _record('updateCheck');

  @override
  Future<bool> updateDownload({bool allowMetered = false}) async {
    await _record('updateDownload $allowMetered');
    return updateOnWifi || allowMetered;
  }

  /// What [updateInstall] answers: false is "Android has to allow installs first".
  bool mayInstall = true;

  @override
  Future<bool> updateInstall() async {
    await _record('updateInstall');
    return mayInstall;
  }

  @override
  Future<void> updateAllowInstalls() => _record('updateAllowInstalls');

  @override
  Future<void> setAutoUpdate(bool on) => _record('autoUpdate $on');

  @override
  Future<void> pickOutput() => _record('pickOutput');

  @override
  Future<void> setVolume(double level) => _record('setVolume $level');

  @override
  Future<void> setAvatar(String? base64) => _record('setAvatar $base64');

  /// Whether [sendChat] finds a connection to send on.
  bool chatConnected = true;

  @override
  Future<bool> sendChat(String text, String cid, {int? reply, ChatQuote? quote, Map<String, Object?>? extra}) async {
    await _record(reply == null ? 'sendChat $text' : 'sendChat $text reply $reply');
    lastChatCid = cid;
    lastQuote = quote;
    lastExtra = extra;
    return chatConnected;
  }

  /// What the last message sent carried besides words.
  Map<String, Object?>? lastExtra;

  /// What the room answers to a request for tickets; null refuses with `media_full`.
  MediaTickets Function(List<int> sizes)? ticketsFor;

  /// The files put with [uploadMedia], by ticket id, and the files [downloadMedia] gives back, by file id.
  final uploaded = <String, Uint8List>{};
  final mediaFiles = <String, Uint8List>{};

  @override
  Future<MediaTickets> mediaTickets(List<int> sizes) async {
    await _record('mediaTickets ${sizes.join(',')}');
    return ticketsFor?.call(sizes) ??
        MediaTickets.granted([
          for (var i = 0; i < sizes.length; i++)
            MediaTicket(
              m: 'file${'$i'.padLeft(17, '0')}',
              url: '/media/ABC234/file$i?n=${sizes[i]}&e=9',
              token: 'tok$i',
            ),
        ]);
  }

  @override
  Future<bool> uploadMedia(MediaTicket ticket, Uint8List bytes) async {
    await _record('uploadMedia ${ticket.m}');
    if (!(await onUpload?.call(ticket) ?? true)) return false;
    uploaded[ticket.m] = bytes;
    return true;
  }

  /// Runs while a file is put up, to hold it back or to make it fail (false).
  Future<bool> Function(MediaTicket ticket)? onUpload;

  /// Holds [downloadMedia] back, to have several callers wait for the same file.
  Future<void> Function(String m)? onDownload;

  @override
  Future<Uint8List?> downloadMedia(String room, String m) async {
    await _record('downloadMedia $m');
    await onDownload?.call(m);
    return mediaFiles[m];
  }

  /// The quote that went with the last message sent, as a sealed room needs it.
  ChatQuote? lastQuote;

  /// What the room's secret is, as the invitation link writes it; null where this device has none.
  String? secret;

  /// Whether this device may turn encryption on (it owns the room).
  bool mayEncrypt = true;

  @override
  Future<bool> enableEncryption() async {
    await _record('enableEncryption');
    if (!mayEncrypt) return false;
    secret = 'S' * 43;
    return true;
  }

  @override
  Future<String?> roomSecret() async => secret;

  @override
  Future<bool> setRoomSecret(String room, String secret) async {
    await _record('setRoomSecret $room $secret');
    if (secret.length != 43) return false;
    this.secret = secret;
    return true;
  }

  @override
  Future<void> reactChat(int id, Reaction? reaction) =>
      _record('reactChat $id ${reaction?.wire}');

  @override
  Future<bool> loadOlderChat(int before) async {
    await _record('loadOlderChat $before');
    return chatConnected;
  }

  @override
  Future<void> readChat(int upTo) => _record('readChat $upTo');

  /// The id the last message sent was given, so a test can confirm it as the room would.
  String? lastChatCid;

  @override
  Future<void> react(Reaction reaction, int count) =>
      _record('react ${reaction.wire} $count');

  List<String> logLines = ['line one', 'line two'];
  List<String> logInfoLines = ['app: 1.0.0+1', 'platform: Test 1'];

  @override
  Future<List<String>> log() async => logLines;

  @override
  Future<List<String>> logInfo() async => logInfoLines;

  @override
  Future<void> logMark(String note) async {
    marks.add(note);
    logLines = [...logLines, '11-23 14:10:00.000 K [mark] the person marked this moment${note.isEmpty ? '' : ': $note'}'];
  }

  @override
  Future<void> logClear() async => logLines = [];

  /// The notes of the marks the person made.
  final marks = <String>[];

  /// What the app wrote into its own log with [note]; a line of another tag than `ui` as `tag: line`.
  final notes = <String>[];

  /// The level each of [notes] was given, null where the native side would work it out.
  final noteLevels = <LogLevel?>[];

  @override
  Future<void> note(String line, {String tag = 'ui', LogLevel? level}) async {
    notes.add(tag == 'ui' ? line : '$tag: $line');
    noteLevels.add(level);
  }
}

RoomSnapshot sampleRoom({
  String phase = 'playing',
  int index = 0,
  int songs = 3,
  Repeat repeat = Repeat.off,
  List<Member>? members,
  bool video = false,
  bool solo = false,
  String? soloItemId,
  String? name,
  String? ownerId,
  String? theme,
  GuestControl guestControl = GuestControl.all,
  bool? roomAutoplay,
  bool? roomWaitWeak,
  bool? shuffle,
  bool smartShuffle = false,

  /// Outside a room: the name of the list playing.
  String? label,
  bool encrypted = false,
  bool encryptionKey = false,
  int videoHeight = 720,
  List<int> videoHeights = const [],
  int videoHeightNow = 0,
  int videoHeightMax = 1080,
  String? videoLimit,

  /// The device says it is a TV.
  bool television = false,

  /// Outside a room: the personal queue.
  bool local = false,
  bool loading = false,

  /// Instead of [songs] made up songs.
  List<QueueEntry>? queue,
}) => RoomSnapshot(
  room: local ? null : 'ABC234',
  link: Link.connected,
  you: 'me',
  phase: phase,
  index: index,
  repeat: repeat,
  solo: solo,
  video: video,
  soloItemId: soloItemId,
  loading: loading,
  name: name,
  ownerId: ownerId,
  theme: theme,
  guestControl: guestControl,
  roomAutoplay: roomAutoplay,
  roomWaitWeak: roomWaitWeak,
  shuffle: shuffle,
  smartShuffle: smartShuffle,
  label: label,
  encrypted: encrypted,
  encryptionKey: encryptionKey,
  videoHeight: videoHeight,
  videoHeights: videoHeights,
  videoHeightNow: videoHeightNow,
  videoHeightMax: videoHeightMax,
  videoLimit: videoLimit,
  television: television,
  members:
      members ??
      const [
        Member(id: 'me', name: 'Anna', ready: true),
        Member(id: 'b', name: 'Binh', ready: true),
      ],
  queue:
      queue ??
      [
        for (var i = 0; i < songs; i++)
          QueueEntry(
            id: 'q$i',
            videoId: 'video$i',
            title: 'Song $i',
            artist: 'Artist $i',
            durMs: 200000 + i * 1000,
            addedBy: i.isEven ? 'me' : 'b',
          ),
      ],
);
