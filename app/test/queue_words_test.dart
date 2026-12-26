import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/home_shell.dart';
import 'package:sapoche/ui/widgets/queue_actions.dart';

import 'fake_backend.dart';
import 'pump_app.dart';

/// What the app says after songs were put on the queue of a room is what happened.
void main() {
  Track song(String id) => Track(videoId: id, title: 'New $id', artist: 'By $id', durMs: 1000);
  final full = S.serverError('queue_full')!;

  Future<FakeBackend> say(WidgetTester tester, RoomSnapshot room, Future<void> Function(BuildContext context) add) async {
    final (backend, _) = await pumpApp(tester);
    backend.emit(StateEvent(room));
    await tester.pump(const Duration(milliseconds: 500));
    backend.calls.clear();
    await add(tester.element(find.byType(HomeShell)));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 500));
    return backend;
  }

  void expectSaid(String words) {
    for (final other in [S.addedToQueue, S.willPlayNext, S.playlistAdded, full, S.localNoRoom, S.addedSome(1, 2)]) {
      expect(find.text(other), other == words ? findsOneWidget : findsNothing, reason: other);
    }
  }

  Iterable<String> adds(FakeBackend backend) => backend.calls.where((c) => c.startsWith('add'));

  for (final (songs, one, two) in [
    (198, S.addedToQueue, S.playlistAdded),
    (199, S.addedToQueue, S.addedSome(1, 2)),
    (200, full, full),
  ]) {
    testWidgets('one song into a room of $songs', (tester) async {
      final backend = await say(tester, sampleRoom(songs: songs), (c) => queueTrack(c, song('x')));
      expectSaid(one);
      expect(adds(backend), hasLength(songs < 200 ? 1 : 0));
      await tester.pumpAndSettle(const Duration(seconds: 1));
    });

    testWidgets('two songs into a room of $songs', (tester) async {
      final backend = await say(tester, sampleRoom(songs: songs), (c) => queueTracks(c, [song('x'), song('y')]));
      expectSaid(two);
      expect(adds(backend), hasLength(songs < 200 ? 1 : 0));
      await tester.pumpAndSettle(const Duration(seconds: 1));
    });
  }

  testWidgets('a full queue whose songs were played takes more', (tester) async {
    await say(tester, sampleRoom(songs: 200, index: 195), (c) => queueTrack(c, song('x')));
    expectSaid(S.addedToQueue);
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  testWidgets('a file of this device is not said to be queued in a room', (tester) async {
    final backend = await say(tester, sampleRoom(), (c) => queueTrack(c, song('local:9')));
    expectSaid(S.localNoRoom);
    expect(adds(backend), isEmpty);
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });
}
