import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/library_controller.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/recap/recap_rows.dart';
import 'package:sapoche/strings.dart';

import 'fake_backend.dart';

const _a = Track(videoId: 'aaaaaaaaaaa', title: 'A', artist: 'x', durMs: 1000);
const _b = Track(videoId: 'bbbbbbbbbbb', title: 'B', artist: 'y', durMs: 2000);
const _c = Track(videoId: 'ccccccccccc', title: 'C', artist: 'z', durMs: 3000);

void main() {
  late FakeBackend backend;
  late LibraryController library;

  setUp(() {
    backend = FakeBackend();
    library = LibraryController(backend, quiet: Duration.zero);
  });

  tearDown(() => library.dispose());

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('starts with what the native side has kept', () async {
    backend.likedSongs = [_b];
    backend.recentSongs = [
      HistoryEntry(track: _a, at: DateTime(2026), plays: 3),
    ];
    await library.start();

    expect(library.liked.single.videoId, _b.videoId);
    expect(library.isLikedSong(_b), isTrue);
    expect(library.isLikedSong(_a), isFalse);
    expect(library.recent.single.plays, 3);
  });

  test('liking changes the heart at once and puts the song first', () async {
    backend.likedSongs = [_b];
    await library.start();

    final done = library.toggleLike(_a);
    expect(library.isLikedSong(_a), isTrue, reason: 'before the write ends');
    expect(library.liked.map((t) => t.videoId), [_a.videoId, _b.videoId]);
    await done;
    expect(backend.calls.last, 'like ${_a.videoId} true');
  });

  test('a like is taken back by tapping again', () async {
    backend.likedSongs = [_a];
    await library.start();

    await library.toggleLike(_a);
    expect(library.isLikedSong(_a), isFalse);
    expect(library.liked, isEmpty);
    expect(backend.calls.last, 'like ${_a.videoId} false');
  });

  test('a like that could not be written goes back and says so', () async {
    await library.start();
    final messages = <String>[];
    library.messages.listen(messages.add);

    backend.failWith = StateError('disk full');
    await library.toggleLike(_a);
    await settle();

    expect(library.isLikedSong(_a), isFalse);
    expect(messages, isNotEmpty);
  });

  test('a backup gives back what it held, and a bad file is said so', () async {
    await library.start();
    final messages = <String>[];
    library.messages.listen(messages.add);

    final saved = await library.exportBackup();
    expect(saved?.liked, 2);
    backend.backupCounts = null; // the person backed out
    expect(await library.importBackup(), isNull);
    expect(messages, isEmpty);

    backend.failWith = BackendException('failed', 'Not a Sapoche backup');
    expect(await library.importBackup(), isNull);
    await settle();
    expect(messages, ['Not a Sapoche backup']);
  });

  test('a device with no room is told in plain words, whatever was being written', () async {
    final messages = <String>[];
    library.messages.listen(messages.add);
    backend.failWith = BackendException('failed', 'database or disk is full (code 13 SQLITE_FULL)');
    await library.download([_a]);
    await library.importBackup();
    await settle();
    expect(messages, [S.deviceFull, S.deviceFull]);
  });

  test('a backup leaves a line of counts in the log, and one for a person who backed out', () async {
    final lines = <String>[];
    AppLog.attach((line, {tag = 'ui', level}) async => lines.add('${level?.letter} [$tag] $line'));
    await library.start();
    await library.exportBackup();
    backend.backupCounts = null;
    await library.importBackup();
    await settle();
    expect(lines, contains(allOf(startsWith('K [backup] saved a backup file: 2 liked'), contains('playlists'))));
    expect(lines, contains('K [backup] the person backed out of the file picker'));
  });

  test('a change announced by the native side is read again', () async {
    await library.start();
    backend.recentSongs = [HistoryEntry(track: _a, at: DateTime(2026))];
    backend.emit(const LibraryEvent());
    await settle();
    await settle();

    expect(library.recent.single.track.videoId, _a.videoId);
  });

  test('clearing the history empties it but keeps the likes', () async {
    backend.likedSongs = [_a];
    backend.recentSongs = [HistoryEntry(track: _a, at: DateTime(2026))];
    await library.start();

    await library.clearHistory();

    expect(library.recent, isEmpty);
    expect(library.liked, hasLength(1));
    expect(backend.calls.last, 'clearHistory');
  });

  test('the switch for the listening statistics is read from the native side and written back', () async {
    backend.recap = const RecapRows(recording: false);
    await library.loadRecapRecording();
    expect(library.recapRecording, isFalse);

    await library.setRecapRecording(true);

    expect(library.recapRecording, isTrue);
    expect(backend.calls.last, 'recapRecording true');
  });

  test('a switch the native side could not set goes back', () async {
    await library.loadRecapRecording();
    backend.failWith = StateError('no database');

    await library.setRecapRecording(false);

    expect(library.recapRecording, isTrue);
  });

  test('deleting the statistics leaves the history and the likes', () async {
    backend.likedSongs = [_a];
    backend.recentSongs = [HistoryEntry(track: _a, at: DateTime(2026))];
    await library.start();

    await library.clearRecap();

    expect(backend.calls.last, 'recapClear');
    expect(library.recent, hasLength(1));
    expect(library.liked, hasLength(1));
  });

  test(
    'a native side that cannot answer leaves the lists empty, without an error',
    () async {
      backend.failWith = StateError('no database');
      await library.start();
      expect(library.liked, isEmpty);
    },
  );

  group('playlists', () {
    const c = Track(
      videoId: 'ccccccccccc',
      title: 'C',
      artist: 'z',
      durMs: 3000,
    );

    test('a new playlist is listed with its songs counted', () async {
      await library.start();
      final id = await library.createPlaylist('Road trip', [_a, _b]);

      expect(id, isNotNull);
      expect(library.playlists.single.name, 'Road trip');
      expect(library.playlists.single.count, 2);
      expect(
        backend.calls,
        contains('createPlaylist Road trip ${_a.videoId},${_b.videoId}'),
      );
    });

    test(
      'opening a playlist loads its songs, and they follow later changes',
      () async {
        await library.start();
        final id = (await library.createPlaylist('Mix', [_a]))!;
        await library.openPlaylist(id);
        expect(library.playlistTracks(id).map((t) => t.videoId), [_a.videoId]);

        expect(
          await library.addToPlaylist(id, [_a, _b]),
          1,
          reason: 'a is already there',
        );
        expect(library.playlistTracks(id).map((t) => t.videoId), [
          _a.videoId,
          _b.videoId,
        ]);
        expect(library.playlistTracks(999), isEmpty);
      },
    );

    test('a song leaves the list before the write ends', () async {
      await library.start();
      final id = (await library.createPlaylist('Mix', [_a, _b]))!;
      await library.openPlaylist(id);

      final done = library.removeFromPlaylist(id, _a);
      expect(library.playlistTracks(id).map((t) => t.videoId), [_b.videoId]);
      await done;
      expect(backend.calls, contains('removeFromPlaylist $id ${_a.videoId}'));
      expect(library.playlists.single.count, 1);
    });

    test('a song moves to its new place before the write ends', () async {
      await library.start();
      final id = (await library.createPlaylist('Mix', [_a, _b, c]))!;
      await library.openPlaylist(id);

      final done = library.movePlaylistItem(id, c, 0);
      expect(library.playlistTracks(id).map((t) => t.videoId), [
        c.videoId,
        _a.videoId,
        _b.videoId,
      ]);
      await done;
      expect(library.playlistTracks(id).map((t) => t.videoId), [
        c.videoId,
        _a.videoId,
        _b.videoId,
      ]);
      expect(backend.calls, contains('movePlaylistItem $id ${c.videoId} 0'));
    });

    test('renaming and deleting show up in the list', () async {
      await library.start();
      final id = (await library.createPlaylist('Old'))!;
      await library.renamePlaylist(id, 'New');
      expect(library.playlists.single.name, 'New');

      await library.openPlaylist(id);
      await library.deletePlaylist(id);
      expect(library.playlists, isEmpty);
      expect(
        library.playlistTracks(id),
        isEmpty,
        reason: 'nothing kept of a deleted playlist',
      );
    });

    test('a playlist that could not be made gives no id and says so', () async {
      await library.start();
      final messages = <String>[];
      library.messages.listen(messages.add);
      backend.failWith = StateError('disk full');

      expect(await library.createPlaylist('Nope'), isNull);
      await settle();
      expect(messages, isNotEmpty);
    });
  });

  group('suggestions', () {
    test('start with what the native side kept', () async {
      backend.forYouSongs = [_a, _b];
      await library.start();
      expect(library.forYou.map((t) => t.videoId), [_a.videoId, _b.videoId]);
    });

    test('a pull to refresh replaces them with the fetched ones', () async {
      backend.forYouSongs = [_a];
      backend.refreshedSongs = [_b];
      await library.start();

      expect(await library.refreshForYou(), isTrue);
      expect(library.forYou.map((t) => t.videoId), [_b.videoId]);
      expect(backend.calls, contains('refreshSuggestions'));
    });

    test('a refresh that fails keeps what was there', () async {
      backend.forYouSongs = [_a];
      await library.start();
      backend.failWith = StateError('offline');

      expect(await library.refreshForYou(), isFalse);
      expect(library.forYou.map((t) => t.videoId), [_a.videoId]);
    });

    test(
      'a change announced by the native side brings new suggestions in',
      () async {
        await library.start();
        backend.forYouSongs = [_b];
        backend.emit(const LibraryEvent());
        await settle();
        await settle();
        expect(library.forYou.map((t) => t.videoId), [_b.videoId]);
      },
    );
  });

  group('downloads', () {
    test('a song asked for shows as queued', () async {
      await library.start();
      expect(library.downloadState(_a.videoId), isNull);

      expect(await library.download([_a, _b]), isTrue);
      expect(library.downloadState(_a.videoId), DownloadState.queued);
      expect(library.downloads.map((d) => d.track.videoId), [
        _a.videoId,
        _b.videoId,
      ]);
    });

    test('on mobile data nothing starts until the person agrees', () async {
      backend.metered = true;
      await library.start();

      expect(await library.download([_a]), isFalse);
      expect(library.downloads, isEmpty);
      expect(await library.download([_a], allowMetered: true), isTrue);
      expect(library.downloadState(_a.videoId), DownloadState.queued);
    });

    test('what is not on the phone is told apart from what is being fetched', () async {
      backend.downloadList.addAll([
        const DownloadEntry(track: _a, state: DownloadState.done, bytes: 10),
        const DownloadEntry(track: _b, state: DownloadState.queued),
        const DownloadEntry(track: _c, state: DownloadState.failed),
      ]);
      await library.start();
      expect(library.downloaded.map((d) => d.track.videoId), [_a.videoId]);
      expect(library.downloadedBytes, 10);
      // Nothing is being fetched: the song that waits for its next try is as good as one that failed
      expect(library.notDownloaded.map((d) => d.track.videoId), [_b.videoId, _c.videoId]);
      expect(library.canCancelDownloads, isFalse);

      backend.emit(DownloadsEvent(DownloadBatch(active: _b.videoId, total: 2)));
      await settle();
      expect(library.notDownloaded.map((d) => d.track.videoId), [_c.videoId]);
      expect(library.canCancelDownloads, isTrue);
    });

    test('cancelling takes the songs not fetched off the list and keeps the rest', () async {
      backend.downloadList.addAll([
        const DownloadEntry(track: _a, state: DownloadState.done, bytes: 10),
        const DownloadEntry(track: _b, state: DownloadState.queued),
        const DownloadEntry(track: _c, state: DownloadState.waiting),
      ]);
      await library.start();
      await library.cancelDownloads();
      expect(backend.calls, contains('cancelDownloads'));
      expect(library.downloads.map((d) => d.track.videoId), [_a.videoId, _c.videoId]);
    });

    test('removing one or all takes them off the list', () async {
      backend.downloadList.addAll([
        const DownloadEntry(track: _a, state: DownloadState.done, bytes: 10),
        const DownloadEntry(track: _b, state: DownloadState.done, bytes: 20),
      ]);
      await library.start();
      await library.removeDownload(_a.videoId);
      expect(library.downloads.map((d) => d.track.videoId), [_b.videoId]);
      await library.clearDownloads();
      expect(library.downloads, isEmpty);
      expect(library.downloadState(_b.videoId), isNull);
    });

    test(
      'a song finished reads the list of downloads alone and tells the library only when the first one is on the phone',
      () async {
        backend.downloadList.addAll([
          const DownloadEntry(track: _a, state: DownloadState.queued),
          const DownloadEntry(track: _b, state: DownloadState.queued),
        ]);
        await library.start();
        backend.calls.clear();
        var heard = 0;
        library.addListener(() => heard++);

        backend.downloadList[0] = const DownloadEntry(
          track: _a,
          state: DownloadState.done,
          bytes: 5,
        );
        backend.emit(
          DownloadsEvent(
            DownloadBatch(active: _b.videoId, done: 1, total: 2),
          ),
        );
        await settle();
        expect(backend.calls, ['downloads'], reason: 'one read, not twelve');
        expect(heard, 1, reason: 'the home page gets its "Downloaded" tile');
        expect(library.hasDownloaded, isTrue);
        expect(library.downloadBatch.value.active, _b.videoId);
        expect(library.downloadState(_a.videoId), DownloadState.done);

        backend.downloadList[1] = const DownloadEntry(
          track: _b,
          state: DownloadState.done,
          bytes: 5,
        );
        backend.emit(const DownloadsEvent(DownloadBatch(done: 2, total: 2)));
        await settle();
        expect(backend.calls, ['downloads', 'downloads']);
        expect(heard, 1, reason: 'the second song changes nothing for them');
        expect(library.downloadBatch.value.running, isFalse);
      },
    );

    test('the end of a run is told once, with how it went', () async {
      await library.start();
      final messages = <String>[];
      library.messages.listen(messages.add);

      backend.emit(
        DownloadsEvent(DownloadBatch(active: _a.videoId, total: 3)),
      );
      await settle();
      expect(messages, isEmpty, reason: 'a run that goes on says nothing');
      backend.emit(const DownloadsEvent(DownloadBatch(done: 3, total: 3)));
      await settle();
      expect(messages, [S.downloadedAll(3)]);

      backend.emit(
        DownloadsEvent(DownloadBatch(active: _a.videoId, total: 3)),
      );
      await settle();
      backend.emit(
        const DownloadsEvent(DownloadBatch(done: 2, total: 3, failed: 1)),
      );
      await settle();
      expect(messages.last, S.downloadedSome(2, 1));

      backend.emit(
        DownloadsEvent(DownloadBatch(active: _a.videoId, total: 3)),
      );
      await settle();
      backend.emit(
        const DownloadsEvent(DownloadBatch(done: 1, total: 3, failed: 2, full: true)),
      );
      await settle();
      expect(messages.last, S.downloadsFull(2), reason: 'the person can do something about a full phone');
    });

    test('a run cut short or one met after it was over says nothing', () async {
      await library.start();
      final messages = <String>[];
      library.messages.listen(messages.add);

      // Met after it was over: the screen was not looking while it ran
      backend.emit(const DownloadsEvent(DownloadBatch(done: 3, total: 3)));
      await settle();
      backend.emit(
        DownloadsEvent(DownloadBatch(active: _a.videoId, total: 3)),
      );
      await settle();
      // Cut short: the phone ends it with no numbers
      backend.emit(const DownloadsEvent(DownloadBatch.idle));
      await settle();
      expect(messages, isEmpty);
      expect(library.downloadBatch.value, DownloadBatch.idle);
    });

    test('a download that cannot be asked for says so', () async {
      await library.start();
      final messages = <String>[];
      library.messages.listen(messages.add);
      backend.failWith = StateError('no worker');
      await library.download([_a]);
      await settle();
      expect(messages, isNotEmpty);
    });

    test(
      'storage is read from the native side, or is null when it cannot be',
      () async {
        backend.storageInfo = const StorageInfo(
          downloadCount: 3,
          downloadBytes: 1000,
        );
        expect((await library.storage())!.downloadCount, 3);
        backend.failWith = StateError('no');
        expect(await library.storage(), isNull);
      },
    );
  });

  group('a song and its video are one song', () {
    const song = Track(
      videoId: 'songaaaaaaa',
      title: 'Never Gonna Give You Up',
      artist: 'Rick Astley',
      durMs: 213000,
    );
    const video = Track(
      videoId: 'videoaaaaaa',
      title: 'Never Gonna Give You Up (Official Music Video)',
      artist: 'Rick Astley',
      durMs: 214000,
    );

    test(
      'liked in both forms, it is listed once and lights both hearts',
      () async {
        backend.likedSongs = [video, song];
        await library.start();
        expect(library.liked.map((t) => t.videoId), [video.videoId]);
        expect(library.isLikedSong(song), isTrue);
        expect(library.isLikedSong(video), isTrue);
      },
    );

    test('taking the like back takes it from every form', () async {
      backend.likedSongs = [video, song];
      await library.start();
      await library.toggleLike(song);
      expect(library.isLikedSong(video), isFalse);
      expect(
        backend.calls,
        containsAll([
          'like ${video.videoId} false',
          'like ${song.videoId} false',
        ]),
      );
    });

    test('liking the video of a liked song does not like it twice', () async {
      backend.likedSongs = [song];
      await library.start();
      await library.toggleLike(video);
      expect(
        library.isLikedSong(video),
        isFalse,
        reason: 'it was liked, so the tap takes the like back',
      );
    });

    test('heard in both forms, it is listed once, the most recent', () async {
      backend.recentSongs = [
        HistoryEntry(track: video, at: DateTime(2026, 2), plays: 2),
        HistoryEntry(track: song, at: DateTime(2026, 1), plays: 5),
        HistoryEntry(track: _a, at: DateTime(2025), plays: 1),
      ];
      await library.start();
      expect(library.recent.map((e) => e.track.videoId), [
        video.videoId,
        _a.videoId,
      ]);
    });
  });

  group('news that comes by itself', () {
    test('is read once for a burst, not once for each piece of it', () {
      fakeAsync((async) {
        final slow = LibraryController(backend);
        slow.start();
        async.flushMicrotasks();
        final before = backend.calls.where((c) => c == 'liked').length;
        for (var i = 0; i < 8; i++) {
          backend.emit(const LibraryEvent());
          async.elapse(const Duration(milliseconds: 200));
        }
        async.elapse(const Duration(seconds: 3));
        final reads = backend.calls.where((c) => c == 'liked').length - before;
        // 8 events in 1.6 s: the first starts a wait of a second, and what comes in it goes with it
        expect(reads, lessThanOrEqualTo(3));
        expect(reads, greaterThanOrEqualTo(1));
        slow.dispose();
      });
    });

    test('is not read in the middle of a pull to refresh, which reads the suggestions itself', () async {
      final slow = LibraryController(
        backend,
        quiet: const Duration(milliseconds: 20),
      );
      await slow.start();
      final before = backend.calls.where((c) => c == 'liked').length;
      final pull = slow.refreshForYou();
      backend.emit(const LibraryEvent());
      await pull;
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(backend.calls.where((c) => c == 'liked').length, before);
      slow.dispose();
    });
  });

  group('a read of what is the same', () {
    test('tells nobody and keeps the lists it had', () async {
      backend.likedSongs = [_a, _b];
      backend.recentSongs = [
        HistoryEntry(track: _a, at: DateTime(2026), plays: 2),
      ];
      await library.start();
      final liked = library.liked;
      final recent = library.recent;
      var told = 0;
      library.addListener(() => told++);
      await library.refresh();
      await library.refresh();
      expect(told, 0);
      expect(identical(library.liked, liked), isTrue);
      expect(identical(library.recent, recent), isTrue);
    });

    test('tells once what changed, and reads the long list of listens only when the history changed', () async {
      backend.recentSongs = [
        HistoryEntry(track: _a, at: DateTime(2026), plays: 1),
      ];
      await library.start();
      int listenReads() => backend.calls.where((c) => c == 'listens').length;
      final before = listenReads();
      await library.refresh();
      expect(listenReads(), before);
      var told = 0;
      library.addListener(() => told++);
      backend.recentSongs = [
        HistoryEntry(track: _a, at: DateTime(2026), plays: 2),
      ];
      await library.refresh();
      expect(told, 1);
      expect(listenReads(), before + 1);
      backend.likedSongs = [_b];
      await library.refresh();
      expect(told, 2);
      expect(library.liked.single.videoId, _b.videoId);
    });
  });
}
