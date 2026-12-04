import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/recap/recap_report.dart';
import 'package:sapoche/strings.dart';

void main() {
  tearDown(() => S.current = 'en');

  test('time is said in hours and minutes, rounded to the minute', () {
    expect(S.recapTime(0), '0 min');
    expect(S.recapTime(29999), '0 min');
    expect(S.recapTime(30000), '1 min');
    expect(S.recapTime(59 * 60000), '59 min');
    expect(S.recapTime(3600000), '1 h 0 min');
    expect(S.recapTime(3600000 * 12 + 5 * 60000), '12 h 5 min');
    S.current = 'vi';
    expect(S.recapTime(3600000 * 12 + 5 * 60000), '12 giờ 5 phút');
    expect(S.recapTime(45 * 60000), '45 phút');
  });

  test('a stretch of days says the year once when it is the same year', () {
    expect(S.recapRange('2026-12-01', '2026-12-03'), 'Dec 1 – Dec 3, 2026');
    expect(S.recapRange('2026-12-03', '2026-12-03'), 'Dec 3, 2026');
    expect(S.recapRange('2025-12-20', '2026-01-05'), 'Dec 20, 2025 – Jan 5, 2026');
    S.current = 'vi';
    expect(S.recapRange('2026-12-01', '2026-12-03'), '1/12 – 3/12/2026');
    expect(S.recapRange('2025-12-20', '2026-01-05'), '20/12/2025 – 5/1/2026');
  });

  test('every label has a name and a reason in both languages, each its own', () {
    for (final language in ['en', 'vi']) {
      S.current = language;
      final names = {for (final l in RecapLabel.values) S.recapLabel(l.name)};
      expect(names, hasLength(RecapLabel.values.length), reason: language);
      for (final l in RecapLabel.values) {
        expect(S.recapLabelWhy(l.name, 0.5), isNotEmpty);
      }
    }
    S.current = 'en';
    expect(S.recapLabelWhy('loyal', 0.62), contains('62%'));
    expect(S.recapLabelWhy('repeater', 61), contains('61 times'));
    S.current = 'vi';
    expect(S.recapLabelWhy('nightOwl', 0.4), contains('40%'));
  });

  test('a month has a long and a short name in both languages', () {
    expect(S.recapMonthShort(12), 'Dec');
    expect(S.recapMonthLong(2026, 12), 'December 2026');
    S.current = 'vi';
    expect(S.recapMonthShort(12), 'T12');
    expect(S.recapMonthLong(2026, 12), 'Tháng 12/2026');
  });
}
