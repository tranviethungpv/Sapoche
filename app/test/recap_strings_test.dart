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

  test('every line of the story is there in both languages, and the Vietnamese is not the English', () {
    String say() => [
      S.storyOpen, S.storyOpenHint, S.storyClose, S.storyPause, S.storyResume, S.storyMusicOff, S.storyMusicOn, S.shareKindVideo, S.shareVideoHelp(6, 21), S.shareVideoMusic, S.shareVideoMaking, S.shareVideoStop, S.shareVideoFailed, S.shareVideoNoMusic, S.shareVideoSaved, S.storyNext, S.storyPrevious, S.storyProgress(3, 19),
      S.storyTapOn, S.storyPlaying, S.storyKickerRange, S.storyYear(2026), S.storyIntroBody, S.storyFirstKicker, S.storyFirstWhen('2026-03-04'),
      S.storyGuessKicker, S.storyGuessSong, S.storyRight, S.storyWrong, S.storyCorrectOption, S.storyYourOption, S.storyTopSongKicker,
      S.storyGuessedIt, S.storyGuessedOther, S.storyTopSongsTitle, S.storyArtistKicker, S.storyScratch, S.storyReveal, S.storyTapToReveal, S.storyRevealed,
      S.storyArtistDays(40), S.storyArtistSince('2026-03-04'), S.storyTopArtistsTitle, S.storyTopAlbumsTitle, S.storyGenresTitle, S.storyGenresHint(70), S.storyPassportTitle, S.storyPassportCountries(4), S.recapGenres, S.recapGenresHint, S.recapPassport, S.recapPassportHint(3), S.recapCountryMeta('Hana', 3), S.recapGenresSwitch, S.recapGenresHelp, S.recapTopAlbums, S.recapAlbumMeta('Hana', 3, 3600000), S.storyGuessMinutes, S.storyMinutesUnder(500),
      S.storyMinutesBetween(500, 1500), S.storyMinutesOver(1500), S.storyMinutesKicker, S.storyMinutesUnit, S.storyMinutesSay(3600000),
      S.storyMinutesEstimated, S.storyMonthsKicker, S.storyMonthsBusiest('March 2026'), S.storyHoursKicker, S.storyHabitsKicker,
      S.recapAgePartial(63), S.recapAgeNotYet, S.recapAgeWorking, S.recapAgeLooking, S.recapAgeShort(5, 25), S.storyDiscoveryKicker, S.storyDiscoveryMost, S.storyGuessAge, S.storyAgeOption(31), S.storyAgeUnit, S.storySummaryKicker,
      S.storySummaryTopSong, S.storySummaryTopArtist, S.storyEndTitle, S.storyEndBody(100), S.storyPlayTop, S.storySeeTop, S.recapCardTitleFull(2026),
    ].join('|');
    S.current = 'en';
    final en = say();
    S.current = 'vi';
    final vi = say();
    expect(en.split('|'), everyElement(isNotEmpty));
    expect(vi.split('|'), everyElement(isNotEmpty));
    expect(vi, isNot(en));
    // The lines are the same lines: each has a Vietnamese one of its own
    final english = en.split('|');
    final vietnamese = vi.split('|');
    for (var i = 0; i < english.length; i++) {
      if (RegExp(r'^[\d\W]+$').hasMatch(english[i])) continue;
      expect(vietnamese[i], isNot(english[i]), reason: english[i]);
    }
  });

  test('every line of the pictures to share is there in both languages, and the Vietnamese is not the English', () {
    String say() => [
      S.storyShare, S.storyShareEnd, S.recapShare, S.recapShareHint, S.shareTitle, S.shareKindSummary, S.shareKindArtist, S.shareKindReceipt,
      S.shareKindPoster, S.shareKindQuiz, S.shareKindCard, S.shareShapeStory, S.shareShapeSquare, S.shareQuizQuestion, S.shareQuizAnswer,
      S.shareName, S.shareArtistWhich, S.shareAction, S.shareSaveGallery, S.shareSaveDownload, S.shareSendRoom, S.shareMaking, S.shareSent,
      S.shareFailed, S.shareSendFailed, S.shareShared, S.shareNoCovers, S.sharePreview('Summary'), S.shareHeader('2026'), S.shareTopSong,
      S.shareArtistRank(2), S.shareArtistTime, S.shareArtistSongs, S.shareArtistDays, S.shareArtistSince, S.shareReceiptTitle,
      S.shareReceiptItem, S.shareReceiptPlays, S.shareReceiptMinutes, S.shareReceiptTotal, S.shareReceiptSongs(40), S.shareReceiptThanks,
      S.sharePosterTitle, S.shareQuizKicker, S.shareQuizAsk, S.shareQuizReveal,
    ].join('|');
    S.current = 'en';
    final english = say().split('|');
    S.current = 'vi';
    final vietnamese = say().split('|');
    expect(english, everyElement(isNotEmpty));
    expect(vietnamese, everyElement(isNotEmpty));
    for (var i = 0; i < english.length; i++) {
      expect(vietnamese[i], isNot(english[i]), reason: english[i]);
    }
  });

  test('every line of listening together is there in both languages, and the Vietnamese is not the English', () {
    String say() => [
      S.recapTogether, S.recapTogetherNote, S.recapTogetherTime, S.recapTogetherPeople(1), S.recapTogetherPeople(3), S.recapTogetherAdded,
      S.recapTogetherSongs(1), S.recapTogetherSongs(5), S.recapTogetherAdder('Ann', 4), S.recapTogetherRooms, S.recapTogetherWho,
      S.recapTogetherNoName, S.recapTogetherSomeone, S.recapTogetherTopSong, S.storyTogetherKicker, S.storyTogetherLead, S.storyTogetherWho,
      S.storyTogetherRoom, S.shareOthers,
    ].join('|');
    S.current = 'en';
    final english = say().split('|');
    S.current = 'vi';
    final vietnamese = say().split('|');
    expect(english, everyElement(isNotEmpty));
    expect(vietnamese, everyElement(isNotEmpty));
    for (var i = 0; i < english.length; i++) {
      expect(vietnamese[i], isNot(english[i]), reason: english[i]);
    }
    S.current = 'en';
    expect(S.recapTogetherPeople(1), 'with 1 person');
    expect(S.recapTogetherAdder('Ann', 4), 'Most from Ann (4)');
  });

  test('every line of bringing listening in is there in both languages, each its own', () {
    String say() => [
      S.recapYearsNote, S.recapImportTitle, S.recapImportTile, S.recapImportTileHint, S.recapImportBody, S.recapImportUser, S.recapImportStart,
      S.recapImportStop, S.recapImportReading(1200, 2019), S.recapImportReading(0, null), S.recapImportDone(4, 2), S.recapImportStopped,
      S.recapImportFailure('notFound'), S.recapImportFailure('offline'), S.recapImportFailure('tooOften'), S.recapImportFailure('server'),
      S.recapImportYears, S.recapImportYearMeta(30, 5400000), S.recapImportDelete, S.recapImportDeleteQuestion, S.recapImportedYearTitle(2019),
      S.recapImportedMonths, S.recapImportedArtists, S.recapImportedSongs, S.recapChartMonthsPlays('Jan 3'),
    ].join('|');
    S.current = 'en';
    final en = say();
    S.current = 'vi';
    final vi = say();
    final english = en.split('|');
    final vietnamese = vi.split('|');
    expect(english, everyElement(isNotEmpty));
    expect(vietnamese, everyElement(isNotEmpty));
    for (var i = 0; i < english.length; i++) {
      expect(vietnamese[i], isNot(english[i]), reason: english[i]);
    }
  });
}
