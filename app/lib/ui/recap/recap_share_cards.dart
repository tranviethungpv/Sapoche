import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../data/recap/recap_report.dart';
import '../../data/recap/recap_share.dart';
import '../../data/recap/recap_story.dart';
import '../../data/recap/story_controller.dart';
import '../../strings.dart';
import '../widgets/artwork.dart';
import 'recap_story_cards.dart';

/// What a picture says in words for a screen reader: the kind of it.
String shareKindName(ShareKind kind) => switch (kind) {
  ShareKind.summary => S.shareKindSummary,
  ShareKind.artist => S.shareKindArtist,
  ShareKind.receipt => S.shareKindReceipt,
  ShareKind.poster => S.shareKindPoster,
  ShareKind.quiz => S.shareKindQuiz,
  ShareKind.card => S.shareKindCard,
};

/// A picture to share, laid out on the size of its shape and made [ShareShape.pixelRatio] times larger when it is taken. It
/// does not follow the text size of the phone nor the theme of the app, so that it is the same wherever it is made and seen.
///
/// Holds nothing of a room, a person other than the one who shares, or a place on the internet.
class ShareCanvas extends StatelessWidget {
  const ShareCanvas({
    super.key,
    required this.kind,
    required this.report,
    required this.options,
    this.part = 0,
    this.card,
    this.story,
  });

  final ShareKind kind;
  final RecapReport report;
  final ShareOptions options;

  /// Which of the two pictures of a quiz: 0 the question, 1 the answer.
  final int part;

  /// The card of the Story for [ShareKind.card], with the Story it is in (what was answered shows).
  final StoryCard? card;
  final RecapStoryController? story;

  @override
  Widget build(BuildContext context) {
    final shape = options.shape;
    final ink = StoryInk.of(context, kind.index);
    final when = _when(report.range);
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling, size: Size(shape.width, shape.height)),
      child: SizedBox(
        width: shape.width,
        height: shape.height,
        child: switch (kind) {
          ShareKind.summary => _Frame(options: options, ink: ink, when: when, child: _Summary(report: report, options: options, ink: ink)),
          ShareKind.artist => _Frame(options: options, ink: ink, when: when, child: _ArtistCard(report: report, options: options, ink: ink)),
          ShareKind.receipt => _Frame(options: options, ink: ink, when: when, child: _Receipt(report: report, options: options, when: when)),
          ShareKind.poster => _Frame(options: options, ink: ink, when: when, child: _Poster(report: report, options: options, ink: ink)),
          ShareKind.quiz => _Frame(options: options, ink: ink, when: when, child: _Quiz(report: report, options: options, ink: ink, answer: part == 1)),
          ShareKind.card => _Frame(
            options: options,
            ink: ink,
            when: when,
            bare: true,
            // As wide as the picture, as the Story gives a card its room: a card of short lines would stand in the middle
            child: SizedBox.expand(child: StoryCardView(card: card!, story: story!, ink: ink, actions: StoryActions.shot(showNames: options.others))),
          ),
        },
      ),
    );
  }

  static String _when(RecapRange range) {
    final year = RecapStory.yearOf(range);
    return year != null ? '$year' : recapRangeName(range);
  }
}

/// The room of every picture: the ground, two soft lights, a line at the top that says what it is, and at the foot the name
/// of the person (when they put it) and of the app. A tall picture keeps its writing off the edges that the stories of other
/// apps cover with their own bar.
class _Frame extends StatelessWidget {
  const _Frame({required this.options, required this.ink, required this.when, required this.child, this.bare = false});

  final ShareOptions options;
  final StoryInk ink;
  final String when;
  final Widget child;

  /// The child makes its own room (a card of the Story): no padding round it.
  final bool bare;

  @override
  Widget build(BuildContext context) {
    final tall = options.shape == ShareShape.story;
    final theme = Theme.of(context).textTheme;
    final name = options.name?.trim();
    final side = bare ? 0.0 : 24.0;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: ink.ground),
      ),
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned(top: -90, right: -90, child: _Glow(color: ink.accent.withValues(alpha: 0.20), size: 280)),
          Positioned(bottom: -110, left: -110, child: _Glow(color: ink.accent.withValues(alpha: 0.12), size: 320)),
          Padding(
            padding: EdgeInsets.fromLTRB(0, tall ? 52 : 20, 0, tall ? 60 : 16),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      S.shareHeader(when),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.labelLarge?.copyWith(color: StoryInk.soft, fontSize: 13, fontWeight: FontWeight.w600, letterSpacing: 0.3),
                    ),
                  ),
                ),
                SizedBox(height: bare ? 0 : 12),
                Expanded(
                  child: Padding(padding: EdgeInsets.symmetric(horizontal: side), child: child),
                ),
                SizedBox(height: bare ? 0 : 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          name == null || name.isEmpty ? '' : name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.titleSmall?.copyWith(color: StoryInk.text, fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(S.shareBrand, style: theme.titleSmall?.copyWith(color: StoryInk.soft, fontWeight: FontWeight.w700, letterSpacing: 0.4)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
      ),
    ),
  );
}

/// [child] as wide as the picture's writing is, made smaller when it is taller than the room it has, never larger.
class _Fit extends StatelessWidget {
  const _Fit({required this.child, this.center = false});

  final Widget child;
  final bool center;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: center ? Alignment.center : Alignment.topLeft,
      child: SizedBox(width: box.maxWidth, child: child),
    ),
  );
}

TextStyle? _style(BuildContext context, {double? size, Color color = StoryInk.text, FontWeight? weight, double? height, double? spacing}) =>
    Theme.of(context).textTheme.bodyLarge?.copyWith(fontSize: size, color: color, fontWeight: weight, height: height, letterSpacing: spacing);

/// A song: its cover, what it is there for ([label]), the title and the artist.
class _SongLine extends StatelessWidget {
  const _SongLine({required this.label, required this.track, required this.detail, this.size = 64});

  final String label;
  final Track track;
  final String detail;
  final double size;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Artwork(url: track.thumb, size: size, radius: 10, sharp: true),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: _style(context, size: 12, color: StoryInk.soft, weight: FontWeight.w600)),
            Text(track.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: _style(context, size: 17, weight: FontWeight.w700, height: 1.15)),
            Text('${track.artist} · $detail', maxLines: 1, overflow: TextOverflow.ellipsis, style: _style(context, size: 13, color: StoryInk.soft)),
          ],
        ),
      ),
    ],
  );
}

class _ArtistLine extends StatelessWidget {
  const _ArtistLine({required this.label, required this.artist, required this.detail, this.size = 64});

  final String label;
  final RecapArtist artist;
  final String detail;
  final double size;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Artwork(url: artist.thumb, size: size, radius: size / 2, sharp: true),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: _style(context, size: 12, color: StoryInk.soft, weight: FontWeight.w600)),
            Text(artist.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: _style(context, size: 17, weight: FontWeight.w700, height: 1.15)),
            Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: _style(context, size: 13, color: StoryInk.soft)),
          ],
        ),
      ),
    ],
  );
}

// The summary

class _Summary extends StatelessWidget {
  const _Summary({required this.report, required this.options, required this.ink});

  final RecapReport report;
  final ShareOptions options;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) {
    final tall = options.shape == ShareShape.story;
    final song = report.topSongs.first;
    final artists = report.topArtists;
    final label = report.personality?.label.name;
    return _Fit(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(S.recapTotalLabel, style: _style(context, size: 14, color: StoryInk.soft, weight: FontWeight.w600)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(S.recapTime(report.totalMs), maxLines: 1, style: _style(context, size: 46, color: ink.accent, weight: FontWeight.w800, height: 1.1)),
          ),
          SizedBox(height: tall ? 22 : 14),
          _SongLine(label: S.shareTopSong, track: song.track, detail: S.recapSongMeta(song.plays, song.ms), size: tall ? 64 : 52),
          SizedBox(height: tall ? 16 : 10),
          if (tall) ...[
            Text(S.recapTopArtists, style: _style(context, size: 12, color: StoryInk.soft, weight: FontWeight.w600)),
            const SizedBox(height: 6),
            for (final (i, artist) in artists.take(5).indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    SizedBox(width: 26, child: Text('${i + 1}', style: _style(context, size: 18, color: ink.accent, weight: FontWeight.w800))),
                    Expanded(child: Text(artist.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _style(context, size: 17, weight: FontWeight.w600))),
                  ],
                ),
              ),
          ] else
            _ArtistLine(label: S.storySummaryTopArtist, artist: artists.first, detail: S.recapArtistMeta(artists.first.songs, artists.first.ms), size: 52),
          if (label != null) ...[SizedBox(height: tall ? 18 : 10), _Chip(text: S.recapLabel(label), ink: ink)],
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.text, required this.ink});

  final String text;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: StoryInk.fill, borderRadius: BorderRadius.circular(20), border: Border.all(color: StoryInk.line)),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: _style(context, size: 15, color: ink.accent, weight: FontWeight.w700)),
    ),
  );
}

// The artist card

class _ArtistCard extends StatelessWidget {
  const _ArtistCard({required this.report, required this.options, required this.ink});

  final RecapReport report;
  final ShareOptions options;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) {
    final tall = options.shape == ShareShape.story;
    final rank = options.artist.clamp(0, report.topArtists.length - 1);
    final artist = report.topArtists[rank];
    final top = topSongOf(report, artist);
    final facts = [
      (S.shareArtistTime, S.recapTime(artist.ms)),
      (S.shareArtistSongs, '${artist.songs}'),
      (S.shareArtistDays, '${artist.days}'),
      (S.shareArtistSince, S.recapDate(artist.firstDay)),
    ];
    final name = Text(artist.name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: tall ? TextAlign.center : TextAlign.start, style: _style(context, size: tall ? 26 : 22, weight: FontWeight.w800, height: 1.1));
    final rankText = Text(S.shareArtistRank(rank + 1), style: _style(context, size: 13, color: ink.accent, weight: FontWeight.w700, spacing: 0.3));
    Widget facts2() => Wrap(
      spacing: 18,
      runSpacing: 8,
      children: [
        for (final (label, value) in facts)
          SizedBox(
            width: tall ? 106 : 100,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: _style(context, size: 11, color: StoryInk.soft, weight: FontWeight.w600)),
                Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: _style(context, size: 15, weight: FontWeight.w700)),
              ],
            ),
          ),
      ],
    );
    final topLine = top == null
        ? null
        : Text('${S.shareTopSong}: ${top.track.title}', maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: tall ? TextAlign.center : TextAlign.start, style: _style(context, size: 13, color: StoryInk.soft));
    return _Fit(
      center: true,
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Colors.white.withValues(alpha: 0.20), Colors.white.withValues(alpha: 0.06)]),
            border: Border.all(color: Colors.white.withValues(alpha: 0.38), width: 1.5),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: tall
                ? SizedBox(
                    width: 256,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Artwork(url: artist.thumb, size: 228, radius: 16, sharp: true),
                        const SizedBox(height: 14),
                        name,
                        const SizedBox(height: 4),
                        rankText,
                        const SizedBox(height: 14),
                        facts2(),
                        if (topLine != null) ...[const SizedBox(height: 12), topLine],
                      ],
                    ),
                  )
                : SizedBox(
                    width: 284,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Artwork(url: artist.thumb, size: 112, radius: 14, sharp: true),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              rankText,
                              name,
                              const SizedBox(height: 8),
                              Text('${facts[0].$2} · ${S.songCount(artist.songs)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _style(context, size: 13, weight: FontWeight.w600)),
                              Text(S.storyArtistDays(artist.days), maxLines: 2, overflow: TextOverflow.ellipsis, style: _style(context, size: 12, color: StoryInk.soft)),
                              if (topLine != null) ...[const SizedBox(height: 4), topLine],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

// The receipt

const _paper = Color(0xFFFBF7EE);
const _paperInk = Color(0xFF22252E);
const _paperSoft = Color(0xFF6C6F7A);

class _Receipt extends StatelessWidget {
  const _Receipt({required this.report, required this.options, required this.when});

  final RecapReport report;
  final ShareOptions options;
  final String when;

  @override
  Widget build(BuildContext context) {
    final tall = options.shape == ShareShape.story;
    final songs = report.topSongs.take(receiptRows(options.shape)).toList();
    TextStyle? paper({double size = 12, FontWeight? weight, Color color = _paperInk, double? spacing}) => _style(context, size: size, color: color, weight: weight, spacing: spacing, height: 1.25)?.copyWith(fontFeatures: const [ui.FontFeature.tabularFigures()]);
    return _Fit(
      center: true,
      child: Center(
        child: ClipPath(
          clipper: const _Zigzag(),
          child: ColoredBox(
            color: _paper,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(S.shareReceiptTitle, textAlign: TextAlign.center, style: paper(size: 14, weight: FontWeight.w800, spacing: 1.6)),
                  Text(when, textAlign: TextAlign.center, style: paper(size: 11, color: _paperSoft)),
                  const _Dashes(),
                  Row(
                    children: [
                      SizedBox(width: 40, child: Text(S.shareReceiptPlays, style: paper(size: 10, weight: FontWeight.w700, color: _paperSoft))),
                      Expanded(child: Text(S.shareReceiptItem, style: paper(size: 10, weight: FontWeight.w700, color: _paperSoft))),
                      Text(S.shareReceiptMinutes, style: paper(size: 10, weight: FontWeight.w700, color: _paperSoft)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  for (final song in songs)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: tall ? 3 : 2),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(width: 40, child: Text('${song.plays}', style: paper(weight: FontWeight.w600))),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(song.track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: paper(size: 12.5, weight: FontWeight.w700)),
                                if (tall) Text(song.track.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: paper(size: 10.5, color: _paperSoft)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text('${receiptMinutes(song.ms)}', style: paper(weight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  const _Dashes(),
                  Row(
                    children: [
                      Expanded(child: Text(S.shareReceiptTotal, style: paper(size: 14, weight: FontWeight.w800, spacing: 1))),
                      Text(S.recapTime(report.totalMs), style: paper(size: 14, weight: FontWeight.w800)),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(S.shareReceiptSongs(report.songCount), style: paper(size: 11, color: _paperSoft)),
                  if (tall) ...[
                    const SizedBox(height: 10),
                    SizedBox(height: 34, child: CustomPaint(painter: _Barcode(report.totalMs))),
                  ],
                  const SizedBox(height: 8),
                  Text(S.shareReceiptThanks, textAlign: TextAlign.center, style: paper(size: 11, weight: FontWeight.w600)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A row of dashes, as a till prints between the parts of a receipt.
class _Dashes extends StatelessWidget {
  const _Dashes();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 8),
    child: SizedBox(height: 1, child: CustomPaint(painter: _DashPainter())),
  );
}

class _DashPainter extends CustomPainter {
  const _DashPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = _paperSoft
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 7) {
      canvas.drawLine(Offset(x, 0.5), Offset(min(x + 4, size.width), 0.5), paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => false;
}

/// Bars like a barcode, made from [seed] so that the same year always prints the same.
class _Barcode extends CustomPainter {
  const _Barcode(this.seed);

  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final random = Random(seed);
    final paint = Paint()..color = _paperInk;
    var x = 0.0;
    while (x < size.width) {
      final w = 1.0 + random.nextInt(3);
      if (random.nextBool()) canvas.drawRect(Rect.fromLTWH(x, 0, min(w, size.width - x), size.height), paint);
      x += w + 1;
    }
  }

  @override
  bool shouldRepaint(_Barcode old) => old.seed != seed;
}

/// A paper torn along its top and its foot.
class _Zigzag extends CustomClipper<Path> {
  const _Zigzag();

  static const _tooth = 8.0;

  @override
  Path getClip(Size size) {
    final path = Path()..moveTo(0, _tooth);
    var x = 0.0;
    var up = false;
    while (x < size.width) {
      x = min(x + _tooth, size.width);
      path.lineTo(x, up ? _tooth : 0);
      up = !up;
    }
    path.lineTo(size.width, size.height - _tooth);
    x = size.width;
    up = false;
    while (x > 0) {
      x = max(x - _tooth, 0);
      path.lineTo(x, size.height - (up ? _tooth : 0));
      up = !up;
    }
    return path..close();
  }

  @override
  bool shouldReclip(_Zigzag old) => false;
}

// The poster

class _Poster extends StatelessWidget {
  const _Poster({required this.report, required this.options, required this.ink});

  final RecapReport report;
  final ShareOptions options;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) {
    final artists = report.topArtists.take(posterRows(options.shape)).toList();
    final tiers = posterTiers(artists.length);
    final tall = options.shape == ShareShape.story;
    final sizes = tall ? const [38.0, 26.0, 19.0, 15.0] : const [32.0, 22.0, 17.0, 14.0];
    final weights = const [FontWeight.w900, FontWeight.w800, FontWeight.w700, FontWeight.w600];
    return _Fit(
      center: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(S.sharePosterTitle, style: _style(context, size: 13, color: StoryInk.soft, weight: FontWeight.w700, spacing: 6)),
          const SizedBox(height: 10),
          for (final (t, tier) in tiers.indexed) ...[
            Wrap(
              alignment: WrapAlignment.center,
              runAlignment: WrapAlignment.center,
              spacing: 14,
              runSpacing: 2,
              children: [
                for (final i in tier)
                  Text(
                    artists[i].name,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: _style(context, size: sizes[min(t, 3)], color: t == 0 ? ink.accent : (t == 3 ? StoryInk.soft : StoryInk.text), weight: weights[min(t, 3)], height: 1.15),
                  ),
              ],
            ),
            if (t < tiers.length - 1)
              Padding(
                padding: EdgeInsets.symmetric(vertical: tall ? 12 : 7),
                child: SizedBox(width: 36, height: 2, child: ColoredBox(color: StoryInk.line)),
              ),
          ],
        ],
      ),
    );
  }
}

// The quiz

class _Quiz extends StatelessWidget {
  const _Quiz({required this.report, required this.options, required this.ink, required this.answer});

  final RecapReport report;
  final ShareOptions options;
  final StoryInk ink;

  /// The picture with the answer, not the one with the question.
  final bool answer;

  @override
  Widget build(BuildContext context) {
    final quiz = quizOf(report)!;
    final tall = options.shape == ShareShape.story;
    final song = report.topSongs.first;
    return _Fit(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(answer ? S.shareQuizReveal : S.shareQuizKicker, style: _style(context, size: 14, color: answer ? StoryInk.right : StoryInk.soft, weight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(S.shareQuizAsk, style: _style(context, size: tall ? 26 : 22, weight: FontWeight.w800, height: 1.15)),
          SizedBox(height: tall ? 20 : 12),
          for (final (i, track) in quiz.tracks.indexed)
            Padding(
              padding: EdgeInsets.only(bottom: tall ? 10 : 6),
              child: _QuizOption(
                letter: String.fromCharCode(65 + i),
                track: track,
                compact: !tall,
                state: !answer ? _Pick.open : (i == quiz.answer ? _Pick.right : _Pick.dim),
              ),
            ),
          if (answer) ...[
            SizedBox(height: tall ? 8 : 2),
            Text(S.recapSongMeta(song.plays, song.ms), style: _style(context, size: 14, color: StoryInk.soft, weight: FontWeight.w600)),
          ],
        ],
      ),
    );
  }
}

enum _Pick { open, right, dim }

class _QuizOption extends StatelessWidget {
  const _QuizOption({required this.letter, required this.track, required this.compact, required this.state});

  final String letter;
  final Track track;
  final bool compact;
  final _Pick state;

  @override
  Widget build(BuildContext context) {
    final right = state == _Pick.right;
    return Opacity(
      opacity: state == _Pick.dim ? 0.42 : 1,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: right ? StoryInk.right.withValues(alpha: 0.22) : StoryInk.fill,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: right ? StoryInk.right : StoryInk.line, width: right ? 2 : 1),
        ),
        child: Padding(
          padding: EdgeInsets.all(compact ? 7 : 9),
          child: Row(
            children: [
              SizedBox(width: 22, child: Text(letter, textAlign: TextAlign.center, style: _style(context, size: 15, weight: FontWeight.w800, color: right ? StoryInk.right : StoryInk.soft))),
              const SizedBox(width: 8),
              if (!compact) ...[Artwork(url: track.thumb, size: 42, radius: 8), const SizedBox(width: 10)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _style(context, size: compact ? 14 : 15, weight: FontWeight.w700)),
                    if (!compact) Text(track.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: _style(context, size: 12, color: StoryInk.soft)),
                  ],
                ),
              ),
              if (right) const Padding(padding: EdgeInsets.only(left: 6), child: Icon(CupertinoIcons.checkmark_circle_fill, size: 22, color: StoryInk.right)),
            ],
          ),
        ),
      ),
    );
  }
}
