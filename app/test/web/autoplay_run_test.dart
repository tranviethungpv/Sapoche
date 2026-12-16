import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/web/autoplay_run.dart';

// The cases of AutoplayRunTest.kt

void main() {
  const minute = 60000;
  final ends = <String>[];
  late AutoplayRun run;

  setUp(() {
    ends.clear();
    run = AutoplayRun((h, s, m, by) => ends.add('$h $s $m $by'));
  });

  test('a run counts what was heard and skipped and ends when the person picks a song', () {
    run.began(fromAutoplay: true, inRoom: false, now: 0);
    run.heard();
    run.began(fromAutoplay: true, inRoom: false, now: 3 * minute);
    run.skipped();
    run.began(fromAutoplay: true, inRoom: false, now: 4 * minute);
    run.heard();
    run.began(fromAutoplay: false, inRoom: false, now: 9 * minute);
    expect(ends, ['2 1 9 choice']);
  });

  test('songs the person chose make no run', () {
    run.began(fromAutoplay: false, inRoom: false, now: 0);
    run.heard();
    run.end(minute);
    expect(ends, isEmpty);
  });

  test('a long pause ends the run where it began, a short one does not', () {
    run.began(fromAutoplay: true, inRoom: false, now: 0);
    run.playing(false, 5 * minute);
    run.playing(true, 10 * minute);
    expect(ends, isEmpty);
    run.playing(false, 12 * minute);
    run.playing(true, 50 * minute);
    expect(ends, ['0 0 12 pause']);
  });

  test('being let go of or entering a room ends it', () {
    run.began(fromAutoplay: true, inRoom: false, now: 0);
    run.end(2 * minute);
    run.began(fromAutoplay: true, inRoom: false, now: 3 * minute);
    run.began(fromAutoplay: true, inRoom: true, now: 4 * minute);
    expect(ends, ['0 0 2 stop', '0 0 1 room']);
  });

  test('a new run after one that ended starts from nothing', () {
    run.began(fromAutoplay: true, inRoom: false, now: 0);
    run.heard();
    run.began(fromAutoplay: false, inRoom: false, now: minute);
    run.began(fromAutoplay: true, inRoom: false, now: 2 * minute);
    run.end(4 * minute);
    expect(ends.last, '0 0 2 stop');
  });
}
