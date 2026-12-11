import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/models.dart';
import '../../data/recap/country_names.dart';
import '../../data/recap/recap_report.dart';
import '../../data/recap/recap_story.dart';
import '../../data/recap/story_controller.dart';
import '../../data/tv_mode.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import '../widgets/artwork.dart';
import '../widgets/motion.dart';
import 'recap_bars.dart';

/// What a card of the Story can ask the page to do.
class StoryActions {
  const StoryActions({required this.playSong, required this.playTop, required this.seeAll, required this.topSongs, this.share})
    : shot = false,
      showNames = true;

  /// What a card is given when it is drawn into a picture: it has no buttons to press, so it shows none, and it keeps the
  /// names of other people off it unless [showNames] says the person wants them there.
  const StoryActions.shot({this.showNames = false})
    : playSong = _never,
      playTop = _none,
      seeAll = _nothing,
      topSongs = 0,
      share = null,
      shot = true;

  /// Plays one song.
  final Future<void> Function(Track track) playSong;

  /// Plays the best-heard list and leaves the Story.
  final Future<void> Function() playTop;

  /// Leaves the Story for the full list.
  final VoidCallback seeAll;

  /// How many songs the list has.
  final int topSongs;

  /// Opens the way to share the Story as pictures; null where there is none (a TV).
  final VoidCallback? share;

  /// Whether the card is being drawn into a picture.
  final bool shot;

  /// Whether the names of other people (friends in a room) and of the rooms may be written on the card.
  final bool showNames;

  static Future<void> _never(Track track) async {}
  static Future<void> _none() async {}
  static void _nothing() {}
}

/// The colours of a card: light writing on a deep ground that takes its hue from the accent. Every ground is dark enough for
/// white writing to read on it in either theme of the app, which is why the cards do not follow the theme.
class StoryInk {
  const StoryInk(this.hue);

  /// The hue of the card (0 to 360).
  final double hue;

  static const text = Color(0xFFFFFFFF);
  static final soft = Colors.white.withValues(alpha: 0.78);
  static final fill = Colors.white.withValues(alpha: 0.12);
  static final line = Colors.white.withValues(alpha: 0.30);
  static const right = Color(0xFF8FE3A8);
  static const wrong = Color(0xFFFFA3A3);

  /// The two colours of the ground, from the top to the foot.
  List<Color> get ground => [HSLColor.fromAHSL(1, hue, 0.50, 0.22).toColor(), HSLColor.fromAHSL(1, (hue + 24) % 360, 0.55, 0.10).toColor()];

  /// The colour for what stands out (a number, a bar), light enough to read on the ground.
  Color get accent => HSLColor.fromAHSL(1, hue, 0.85, 0.78).toColor();

  /// Where the ink of a card of index [i] starts from: the accent's hue, a little further on for each card.
  static StoryInk of(BuildContext context, int i) => StoryInk((HSLColor.fromColor(context.palette.primary).hue + i * 26) % 360);
}

/// What a range is called: the month, the dates, or all the time. For a whole year the caller says the year.
String recapRangeName(RecapRange range) {
  if (range.from == const RecapRange.all().from) return S.recapAllTime;
  final year = int.parse(range.from.substring(0, 4));
  final month = int.parse(range.from.substring(5, 7));
  final whole = RecapRange.month(year, month);
  return range.from == whole.from && range.to == whole.to ? S.recapMonthLong(year, month) : S.recapRange(range.from, range.to);
}

/// One card of the Story, drawn for [card].
class StoryCardView extends StatelessWidget {
  const StoryCardView({super.key, required this.card, required this.story, required this.ink, required this.actions});

  final StoryCard card;
  final RecapStoryController story;
  final StoryInk ink;
  final StoryActions actions;

  @override
  Widget build(BuildContext context) => switch (card) {
    final StoryIntro c => _Intro(card: c, ink: ink),
    final StoryFirstSong c => _FirstSong(card: c, ink: ink, actions: actions),
    final StoryGuessSong c => _GuessSong(card: c, story: story, ink: ink),
    final StoryTopSong c => _TopSong(card: c, story: story, ink: ink, actions: actions),
    final StoryTopSongs c => _TopSongs(card: c, ink: ink),
    final StoryTopArtist c => _TopArtist(card: c, story: story, ink: ink),
    final StoryTopArtists c => _TopArtists(card: c, ink: ink),
    final StoryTopAlbums c => _TopAlbums(card: c, ink: ink),
    final StoryGenres c => _Genres(card: c, ink: ink),
    final StoryPassport c => _Passport(card: c, ink: ink),
    final StoryGuessMinutes c => _GuessMinutes(card: c, story: story, ink: ink),
    final StoryMinutes c => _Minutes(card: c, story: story, ink: ink),
    final StoryMonths c => _Months(card: c, ink: ink),
    final StoryHours c => _Hours(card: c, ink: ink),
    final StoryHabits c => _Habits(card: c, ink: ink),
    final StoryTogether c => _Together(card: c, ink: ink, showNames: actions.showNames, compact: actions.shot),
    final StoryDiscovery c => _Discovery(card: c, ink: ink),
    final StoryGuessAge c => _GuessAge(card: c, story: story, ink: ink),
    final StoryAge c => _Age(card: c, story: story, ink: ink),
    final StoryBadges c => _Badges(card: c, ink: ink),
    final StoryPersonality c => _Personality(card: c, ink: ink),
    final StorySummary c => _Summary(card: c, ink: ink),
    final StoryEnd c => _End(card: c, ink: ink, actions: actions),
  };
}

// The pieces of a card

/// The room of a card: its writing in the middle, scrolling when the writing is longer than the screen (big letters, a
/// small window, a TV).
class _Page extends StatelessWidget {
  const _Page({required this.children, this.kicker, this.center = false});

  final String? kicker;
  final List<Widget> children;
  final bool center;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: max(0, box.maxHeight - 32)),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: center ? CrossAxisAlignment.center : CrossAxisAlignment.start,
            children: [
              if (kicker != null) ...[
                Semantics(header: true, child: Text(kicker!, textAlign: center ? TextAlign.center : TextAlign.start, style: theme.titleMedium?.copyWith(color: StoryInk.soft))),
                const SizedBox(height: 10),
              ],
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

TextStyle? _headline(BuildContext context) => Theme.of(context).textTheme.headlineMedium?.copyWith(color: StoryInk.text, fontWeight: FontWeight.w700, height: 1.15);

TextStyle? _body(BuildContext context) => Theme.of(context).textTheme.bodyLarge?.copyWith(color: StoryInk.soft);

/// A very big number or word, made smaller to fit when the screen is narrow or the letters are big.
class _Big extends StatelessWidget {
  const _Big(this.text, {required this.ink, this.size = 72});

  final String text;
  final StoryInk ink;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: text,
    child: ExcludeSemantics(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(text, maxLines: 1, style: Theme.of(context).textTheme.displayLarge?.copyWith(color: ink.accent, fontSize: size, fontWeight: FontWeight.w800, height: 1.05)),
      ),
    ),
  );
}

/// A song: its cover, title and artist, and a line under them.
class _SongBlock extends StatelessWidget {
  const _SongBlock({required this.track, this.detail});

  final Track track;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      label: '${track.title}, ${track.artist}${detail == null ? '' : ', $detail'}',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Artwork(url: track.thumb, size: 176, sharp: true),
            const SizedBox(height: 16),
            Text(track.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: theme.headlineSmall?.copyWith(color: StoryInk.text, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(track.artist, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyLarge?.copyWith(color: StoryInk.soft)),
            if (detail != null) ...[
              const SizedBox(height: 6),
              Text(detail!, style: theme.bodyLarge?.copyWith(color: StoryInk.soft)),
            ],
          ],
        ),
      ),
    );
  }
}

/// A button on a card: light on the ground, with room for a thumb and the focus ring of a remote.
class _StoryButton extends StatelessWidget {
  const _StoryButton({super.key, required this.label, required this.icon, required this.onPressed, this.filled = true});

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final style = (filled ? FilledButton.styleFrom(backgroundColor: StoryInk.text, foregroundColor: const Color(0xFF14161F)) : OutlinedButton.styleFrom(foregroundColor: StoryInk.text, side: BorderSide(color: StoryInk.line))).copyWith(
      minimumSize: const WidgetStatePropertyAll(Size(48, 52)),
    );
    final child = Text(label, textAlign: TextAlign.center);
    return filled
        ? FilledButton.icon(onPressed: onPressed, icon: Icon(icon, size: 22), label: child, style: style)
        : OutlinedButton.icon(onPressed: onPressed, icon: Icon(icon, size: 22), label: child, style: style);
  }
}

/// A button that plays a song, and says so once it has.
class _PlayButton extends StatefulWidget {
  const _PlayButton({required this.onPlay});

  final Future<void> Function() onPlay;

  @override
  State<_PlayButton> createState() => _PlayButtonState();
}

class _PlayButtonState extends State<_PlayButton> {
  bool _played = false;

  @override
  Widget build(BuildContext context) => _StoryButton(
    key: const ValueKey('story-play'),
    label: _played ? S.storyPlaying : S.play,
    icon: _played ? CupertinoIcons.checkmark : CupertinoIcons.play_fill,
    onPressed: _played
        ? null
        : () async {
            HapticFeedback.selectionClick();
            setState(() => _played = true);
            await widget.onPlay();
          },
  );
}

// The cards

class _Intro extends StatelessWidget {
  const _Intro({required this.card, required this.ink});

  final StoryIntro card;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) {
    final year = card.year;
    return _Page(
      kicker: year == null ? S.storyKickerRange : null,
      children: [
        if (year != null) _Big('$year', ink: ink, size: 96) else Text(recapRangeName(card.range), style: _headline(context)),
        const SizedBox(height: 12),
        Text(year != null ? S.storyYear(year) : S.storyIntroBody, style: year != null ? _headline(context) : _body(context)),
        if (year != null) ...[const SizedBox(height: 8), Text(S.storyIntroBody, style: _body(context))],
        if (card.devices > 1) ...[
          const SizedBox(height: 16),
          Text(S.recapDevices(card.devices), style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: StoryInk.soft)),
        ],
        if (card.exactSince != null || card.dataSince != null) ...[
          const SizedBox(height: 24),
          Text(card.exactSince != null ? S.recapEstimate(card.exactSince!) : S.recapSince(card.dataSince!), style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: StoryInk.soft)),
        ],
      ],
    );
  }

}

class _FirstSong extends StatelessWidget {
  const _FirstSong({required this.card, required this.ink, required this.actions});

  final StoryFirstSong card;
  final StoryInk ink;
  final StoryActions actions;

  @override
  Widget build(BuildContext context) => _Page(
    kicker: S.storyFirstKicker,
    children: [
      _SongBlock(track: card.song.track, detail: S.storyFirstWhen(card.song.firstDay)),
      if (!actions.shot) ...[
        const SizedBox(height: 16),
        _PlayButton(onPlay: () => actions.playSong(card.song.track)),
      ],
    ],
  );
}

/// One choice of a question, with the song, the minutes or the age on it. After the answer it shows whether it was the
/// one picked and which was right.
class _Option extends StatelessWidget {
  const _Option({super.key, required this.text, required this.onTap, this.leading, this.subtitle, required this.state});

  final String text;
  final String? subtitle;
  final Widget? leading;
  final VoidCallback onTap;
  final _OptionState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final answered = state != _OptionState.open;
    final color = switch (state) {
      _OptionState.right => StoryInk.right,
      _OptionState.wrong => StoryInk.wrong,
      _ => StoryInk.line,
    };
    final mark = switch (state) {
      _OptionState.right => CupertinoIcons.checkmark_circle_fill,
      _OptionState.wrong => Icons.cancel_rounded,
      _ => null,
    };
    final note = switch (state) {
      _OptionState.right => S.storyCorrectOption,
      _OptionState.wrong => S.storyYourOption,
      _ => null,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        container: true,
        button: true,
        enabled: !answered,
        label: '$text${subtitle == null ? '' : ', $subtitle'}${note == null ? '' : ', $note'}',
        onTap: answered ? null : onTap,
        excludeSemantics: true,
        child: Material(
          color: StoryInk.fill,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: color, width: state == _OptionState.open || state == _OptionState.dim ? 1 : 2)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: answered ? null : onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Opacity(
                opacity: state == _OptionState.dim ? 0.6 : 1,
                child: Row(
                  children: [
                    if (leading != null) ...[leading!, const SizedBox(width: 12)],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.titleMedium?.copyWith(color: StoryInk.text)),
                          if (subtitle != null) Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyMedium?.copyWith(color: StoryInk.soft)),
                        ],
                      ),
                    ),
                    if (mark != null) ...[const SizedBox(width: 8), Icon(mark, color: color, size: 26)],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _OptionState { open, right, wrong, dim }

/// What each choice of a question looks like, as it stands: all open until one is picked, then the picked one right or
/// wrong, the right one shown, the rest dimmed.
_OptionState _stateOf(StoryQuestion q, RecapStoryController story, int i) {
  final given = story.answerOf(q);
  if (given == null) return _OptionState.open;
  if (i == q.answer) return _OptionState.right;
  return i == given ? _OptionState.wrong : _OptionState.dim;
}

/// "Right!" or "Not this time", and that the Story goes on by itself or by a touch; nothing before the answer.
class _Verdict extends StatelessWidget {
  const _Verdict({required this.story, required this.question});

  final RecapStoryController story;
  final StoryQuestion question;

  @override
  Widget build(BuildContext context) {
    final right = story.rightOf(question);
    if (right == null) return const SizedBox.shrink();
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Semantics(
        liveRegion: true,
        container: true,
        child: Text(right ? S.storyRight : S.storyWrong, style: theme.titleLarge?.copyWith(color: right ? StoryInk.right : StoryInk.wrong, fontWeight: FontWeight.w700)),
      ),
    );
  }
}

class _GuessSong extends StatelessWidget {
  const _GuessSong({required this.card, required this.story, required this.ink});

  final StoryGuessSong card;
  final RecapStoryController story;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) => _Page(
    kicker: S.storyGuessKicker,
    children: [
      Text(S.storyGuessSong, style: _headline(context)),
      const SizedBox(height: 16),
      for (final (i, track) in card.tracks.indexed)
        _Option(
          key: ValueKey('story-option-$i'),
          text: track.title,
          subtitle: track.artist,
          leading: Artwork(url: track.thumb, size: 48),
          state: _stateOf(card, story, i),
          onTap: () {
            HapticFeedback.selectionClick();
            story.answer(card, i);
          },
        ),
      _Verdict(story: story, question: card),
    ],
  );
}

class _TopSong extends StatelessWidget {
  const _TopSong({required this.card, required this.story, required this.ink, required this.actions});

  final StoryTopSong card;
  final RecapStoryController story;
  final StoryInk ink;
  final StoryActions actions;

  @override
  Widget build(BuildContext context) {
    final right = story.rightOf(card.guess);
    return _Page(
      kicker: S.storyTopSongKicker,
      children: [
        _SongBlock(track: card.song.track, detail: S.recapSongMeta(card.song.plays, card.song.ms)),
        if (right != null) ...[
          const SizedBox(height: 10),
          Text(right ? S.storyGuessedIt : S.storyGuessedOther, style: Theme.of(context).textTheme.titleMedium?.copyWith(color: right ? StoryInk.right : StoryInk.soft)),
        ],
        if (!actions.shot) ...[
          const SizedBox(height: 16),
          _PlayButton(onPlay: () => actions.playSong(card.song.track)),
        ],
      ],
    );
  }
}

class _TopSongs extends StatelessWidget {
  const _TopSongs({required this.card, required this.ink});

  final StoryTopSongs card;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return _Page(
      kicker: S.storyTopSongsTitle,
      children: [
        for (final (i, song) in card.songs.indexed)
          Semantics(
            container: true,
            label: '${i + 1}. ${song.track.title}, ${song.track.artist}, ${S.recapSongMeta(song.plays, song.ms)}',
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    SizedBox(width: 30, child: Text('${i + 1}', style: theme.headlineSmall?.copyWith(color: ink.accent, fontWeight: FontWeight.w800))),
                    Artwork(url: song.track.thumb, size: 52),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(song.track.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyLarge?.copyWith(color: StoryInk.text)),
                          Text(song.track.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyMedium?.copyWith(color: StoryInk.soft)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The artist, behind a foil to scratch away. Where a finger cannot scratch (a TV, a screen reader, motion turned down), the
/// foil is a button.
class _TopArtist extends StatelessWidget {
  const _TopArtist({required this.card, required this.story, required this.ink});

  final StoryTopArtist card;
  final RecapStoryController story;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final revealed = story.isRevealed(card);
    final artist = card.artist;
    final tapOnly = Motion.reduced(context) || Tv.on.value || MediaQuery.accessibleNavigationOf(context);
    return _Page(
      kicker: S.storyArtistKicker,
      center: true,
      children: [
        StoryScratch(
          key: const ValueKey('story-scratch'),
          revealed: revealed,
          tapOnly: tapOnly,
          ink: ink,
          onReveal: () {
            HapticFeedback.selectionClick();
            story.reveal(card);
          },
          child: Semantics(
            container: true,
            label: artist.name,
            child: ExcludeSemantics(
              // The square has its size whatever the letters are: what is in it is made smaller to fit
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 220),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Artwork(url: artist.thumb, size: 120, radius: 60),
                          const SizedBox(height: 12),
                          Text(artist.name, textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis, style: theme.headlineSmall?.copyWith(color: StoryInk.text, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (!revealed)
          TextButton(
            key: const ValueKey('story-reveal'),
            onPressed: () {
              HapticFeedback.selectionClick();
              story.reveal(card);
            },
            style: TextButton.styleFrom(foregroundColor: StoryInk.text, minimumSize: const Size(48, 48)),
            child: Text(S.storyReveal),
          )
        else ...[
          Text(S.recapArtistMeta(artist.songs, artist.ms), textAlign: TextAlign.center, style: theme.bodyLarge?.copyWith(color: StoryInk.text)),
          const SizedBox(height: 2),
          Text(S.storyArtistDays(artist.days), textAlign: TextAlign.center, style: _body(context)),
          Text(S.storyArtistSince(artist.firstDay), textAlign: TextAlign.center, style: _body(context)),
        ],
      ],
    );
  }
}

/// A foil over [child] that a finger scratches away. Once enough is scratched (or [onReveal] is asked for some other way)
/// the foil goes. With [tapOnly] the foil is one button, for where there is no finger to scratch with.
class StoryScratch extends StatefulWidget {
  const StoryScratch({super.key, required this.child, required this.revealed, required this.onReveal, required this.tapOnly, required this.ink});

  final Widget child;
  final bool revealed;
  final bool tapOnly;
  final VoidCallback onReveal;
  final StoryInk ink;

  /// How wide the finger scratches, and how much of the foil has to be gone for the rest to go with it.
  static const brush = 60.0;
  static const share = 0.5;
  static const _cells = 8;

  @override
  State<StoryScratch> createState() => _StoryScratchState();
}

class _Strokes extends ChangeNotifier {
  final Path path = Path();

  void start(Offset at) {
    path
      ..moveTo(at.dx, at.dy)
      ..lineTo(at.dx + 0.01, at.dy);
    notifyListeners();
  }

  void extend(Offset at) {
    path.lineTo(at.dx, at.dy);
    notifyListeners();
  }
}

class _StoryScratchState extends State<StoryScratch> {
  final _strokes = _Strokes();
  final _seen = <int>{};
  bool _touched = false;
  Offset? _last;

  @override
  void dispose() {
    _strokes.dispose();
    super.dispose();
  }

  /// Marks the cells along the way from the last touch to [to]: a quick finger leaves gaps between the touches it reports.
  void _walk(Offset to, double side) {
    final from = _last ?? to;
    _last = to;
    final steps = ((to - from).distance / (StoryScratch.brush / 4)).ceil();
    for (var i = 1; i <= steps; i++) {
      _mark(Offset.lerp(from, to, i / steps)!, side);
    }
    _mark(to, side);
  }

  void _mark(Offset at, double side) {
    final cell = side / StoryScratch._cells;
    for (var y = 0; y < StoryScratch._cells; y++) {
      for (var x = 0; x < StoryScratch._cells; x++) {
        final centre = Offset((x + 0.5) * cell, (y + 0.5) * cell);
        if ((centre - at).distance <= StoryScratch.brush / 2) _seen.add(y * StoryScratch._cells + x);
      }
    }
    if (_seen.length >= StoryScratch._cells * StoryScratch._cells * StoryScratch.share) widget.onReveal();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final ink = widget.ink;
    return LayoutBuilder(
      builder: (context, box) {
        final side = min(box.maxWidth, 260.0);
        final radius = BorderRadius.circular(20);
        final under = DecoratedBox(
          decoration: BoxDecoration(color: StoryInk.fill, borderRadius: radius, border: Border.all(color: StoryInk.line)),
          child: SizedBox(width: side, height: side, child: widget.child),
        );
        final foil = Semantics(
          container: true,
          button: true,
          label: S.storyScratch,
          onTap: widget.onReveal,
          excludeSemantics: true,
          child: SizedBox(
            key: const ValueKey('story-foil'),
            width: side,
            height: side,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (widget.tapOnly)
                  GestureDetector(onTap: widget.onReveal, child: CustomPaint(painter: _FoilPainter(ink: ink, strokes: null, radius: 20)))
                else
                  GestureDetector(
                    onPanStart: (d) {
                      _touched = true;
                      _last = d.localPosition;
                      _strokes.start(d.localPosition);
                      _walk(d.localPosition, side);
                      setState(() {});
                    },
                    onPanUpdate: (d) {
                      _strokes.extend(d.localPosition);
                      _walk(d.localPosition, side);
                    },
                    child: CustomPaint(painter: _FoilPainter(ink: ink, strokes: _strokes, radius: 20)),
                  ),
                if (!_touched)
                  IgnorePointer(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(widget.tapOnly ? S.storyTapToReveal : S.storyScratch, textAlign: TextAlign.center, style: theme.titleLarge?.copyWith(color: const Color(0xFF14161F), fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
        return Center(
          child: SizedBox(
            width: side,
            height: side,
            child: Stack(
              children: [
                // Where the foil goes whole at a touch, nothing is under it to scratch to: the picture is made when it is opened
                if (widget.revealed || !widget.tapOnly) Positioned.fill(child: Semantics(container: true, child: ExcludeSemantics(excluding: !widget.revealed, child: under))),
                // Gone as soon as it is scratched enough: the picture under it is the one that is there
                if (!widget.revealed) Positioned.fill(child: foil),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FoilPainter extends CustomPainter {
  _FoilPainter({required this.ink, required this.strokes, required this.radius}) : super(repaint: strokes);

  final StoryInk ink;
  final _Strokes? strokes;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.saveLayer(rect, Paint());
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [HSLColor.fromAHSL(1, ink.hue, 0.40, 0.84).toColor(), HSLColor.fromAHSL(1, (ink.hue + 40) % 360, 0.40, 0.70).toColor()],
        ).createShader(rect),
    );
    if (strokes != null) {
      canvas.drawPath(
        strokes!.path,
        Paint()
          ..blendMode = BlendMode.clear
          ..style = PaintingStyle.stroke
          ..strokeWidth = StoryScratch.brush
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FoilPainter old) => old.ink.hue != ink.hue || old.strokes != strokes;
}

class _TopArtists extends StatelessWidget {
  const _TopArtists({required this.card, required this.ink});

  final StoryTopArtists card;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return _Page(
      kicker: S.storyTopArtistsTitle,
      children: [
        for (final (i, artist) in card.artists.indexed)
          Semantics(
            container: true,
            label: '${i + 1}. ${artist.name}, ${S.recapArtistMeta(artist.songs, artist.ms)}',
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    SizedBox(width: 30, child: Text('${i + 1}', style: theme.headlineSmall?.copyWith(color: ink.accent, fontWeight: FontWeight.w800))),
                    Artwork(url: artist.thumb, size: 52, radius: 26),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(artist.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyLarge?.copyWith(color: StoryInk.text)),
                          Text(S.recapArtistMeta(artist.songs, artist.ms), maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyMedium?.copyWith(color: StoryInk.soft)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _TopAlbums extends StatelessWidget {
  const _TopAlbums({required this.card, required this.ink});

  final StoryTopAlbums card;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return _Page(
      kicker: S.storyTopAlbumsTitle,
      children: [
        for (final (i, album) in card.albums.indexed)
          Semantics(
            container: true,
            label: '${i + 1}. ${album.name}, ${S.recapAlbumMeta(album.artist, album.songs, album.ms)}',
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    SizedBox(width: 30, child: Text('${i + 1}', style: theme.headlineSmall?.copyWith(color: ink.accent, fontWeight: FontWeight.w800))),
                    Artwork(url: album.thumb, size: 52),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(album.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyLarge?.copyWith(color: StoryInk.text)),
                          Text(S.recapAlbumMeta(album.artist, album.songs, album.ms), maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyMedium?.copyWith(color: StoryInk.soft)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Genres extends StatelessWidget {
  const _Genres({required this.card, required this.ink});

  final StoryGenres card;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final total = card.genres.fold(0, (s, g) => s + g.ms);
    final top = card.genres.first.ms;
    return _Page(
      kicker: S.storyGenresTitle,
      children: [
        for (final (i, genre) in card.genres.indexed)
          Semantics(
            container: true,
            label: '${i + 1}. ${_capital(genre.name)}, ${S.recapGenreShare(total <= 0 ? 0 : (genre.ms * 100 / total).round())}',
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(_capital(genre.name), maxLines: 2, overflow: TextOverflow.ellipsis, style: i == 0 ? _headline(context) : theme.titleLarge?.copyWith(color: StoryInk.text))),
                        const SizedBox(width: 12),
                        Text(S.recapGenreShare(total <= 0 ? 0 : (genre.ms * 100 / total).round()), style: theme.titleLarge?.copyWith(color: ink.accent, fontWeight: FontWeight.w800)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(value: top <= 0 ? 0 : genre.ms / top, minHeight: 8, color: ink.accent, backgroundColor: StoryInk.fill),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 14),
        Text(S.storyGenresHint((card.coverage * 100).round()), style: _body(context)?.copyWith(fontSize: 14)),
      ],
    );
  }
}

class _Passport extends StatelessWidget {
  const _Passport({required this.card, required this.ink});

  final StoryPassport card;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return _Page(
      kicker: S.storyPassportTitle,
      children: [
        Semantics(container: true, label: S.storyPassportCountries(card.countries.length), child: ExcludeSemantics(child: _Big(S.storyPassportCountries(card.countries.length), ink: ink, size: 44))),
        const SizedBox(height: 12),
        for (final country in card.countries)
          Semantics(
            container: true,
            label: '${countryName(country.code)}, ${S.recapCountryMeta(country.top, country.artists)}',
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    SizedBox(width: 46, child: Text(countryFlag(country.code), style: const TextStyle(fontSize: 30))),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(countryName(country.code), maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyLarge?.copyWith(color: StoryInk.text)),
                          Text(S.recapCountryMeta(country.top, country.artists), maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyMedium?.copyWith(color: StoryInk.soft)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

String _capital(String text) => text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';

class _GuessMinutes extends StatelessWidget {
  const _GuessMinutes({required this.card, required this.story, required this.ink});

  final StoryGuessMinutes card;
  final RecapStoryController story;
  final StoryInk ink;

  static String _say(StoryMinutesRange r) => switch ((r.from, r.to)) {
    (null, final to?) => S.storyMinutesUnder(to),
    (final from?, null) => S.storyMinutesOver(from),
    (final from?, final to?) => S.storyMinutesBetween(from, to),
    _ => '',
  };

  @override
  Widget build(BuildContext context) => _Page(
    kicker: S.storyGuessKicker,
    children: [
      Text(S.storyGuessMinutes, style: _headline(context)),
      const SizedBox(height: 16),
      for (final (i, range) in card.ranges.indexed)
        _Option(
          key: ValueKey('story-option-$i'),
          text: _say(range),
          state: _stateOf(card, story, i),
          onTap: () {
            HapticFeedback.selectionClick();
            story.answer(card, i);
          },
        ),
      _Verdict(story: story, question: card),
    ],
  );
}

class _Minutes extends StatelessWidget {
  const _Minutes({required this.card, required this.story, required this.ink});

  final StoryMinutes card;
  final RecapStoryController story;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) {
    final right = story.rightOf(card.guess);
    final theme = Theme.of(context).textTheme;
    final minutes = (card.totalMs / 60000).round();
    return _Page(
      kicker: S.storyMinutesKicker,
      children: [
        _Big(S.storyNumber(minutes), ink: ink, size: 80),
        const SizedBox(height: 8),
        Text(S.storyMinutesUnit, style: _headline(context)),
        const SizedBox(height: 8),
        Text(S.storyMinutesSay(card.totalMs), style: _body(context)),
        if (right != null) ...[
          const SizedBox(height: 10),
          Text(right ? S.storyGuessedIt : S.storyWrong, style: theme.titleMedium?.copyWith(color: right ? StoryInk.right : StoryInk.soft)),
        ],
        if (card.estimatedMs > 0) ...[
          const SizedBox(height: 20),
          Text(S.storyMinutesEstimated, style: theme.bodyMedium?.copyWith(color: StoryInk.soft)),
        ],
      ],
    );
  }
}

class _Months extends StatelessWidget {
  const _Months({required this.card, required this.ink});

  final StoryMonths card;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) {
    final busiest = card.busiest;
    final month = S.recapMonthLong(int.parse(busiest.key.substring(0, 4)), int.parse(busiest.key.substring(5, 7)));
    return _Page(
      kicker: S.storyMonthsKicker,
      children: [
        Text(S.storyMonthsBusiest(month), style: _headline(context)),
        const SizedBox(height: 4),
        Text(S.recapTime(busiest.ms), style: _body(context)),
        const SizedBox(height: 24),
        RecapBars(
          values: [for (final (_, ms) in card.months) ms],
          labels: [for (final (m, _) in card.months) S.recapMonthShort(m)],
          labelPerBar: true,
          height: 150,
          barColor: ink.accent,
          textColor: StoryInk.soft,
          lineColor: StoryInk.line,
          semanticsLabel: S.recapChartMonths([for (final (m, ms) in card.months) '${S.recapMonthShort(m)} ${S.recapTime(ms)}'].join(', ')),
        ),
      ],
    );
  }
}

class _Hours extends StatelessWidget {
  const _Hours({required this.card, required this.ink});

  final StoryHours card;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) => _Page(
    kicker: S.storyHoursKicker,
    children: [
      Text(S.recapPeakHour(card.peak), style: _headline(context)),
      const SizedBox(height: 24),
      RecapBars(
        values: card.hours,
        labels: const ['0', '6', '12', '18', '23'],
        height: 150,
        barColor: ink.accent,
        textColor: StoryInk.soft,
        lineColor: StoryInk.line,
        semanticsLabel: S.recapChartHours([for (final (h, ms) in card.hours.indexed) if (ms > 0) '${h}h ${S.recapTime(ms)}'].join(', ')),
      ),
    ],
  );
}

/// A line of numbers: a small label, the number big, and a line under it.
class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.label, required this.value, this.detail, required this.ink});

  final IconData icon;
  final String label;
  final String value;
  final String? detail;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      label: '$label: $value${detail == null ? '' : ', $detail'}',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(color: StoryInk.fill, shape: BoxShape.circle),
                child: Padding(padding: const EdgeInsets.all(10), child: Icon(icon, size: 24, color: ink.accent)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: theme.bodyMedium?.copyWith(color: StoryInk.soft)),
                    Text(value, style: theme.headlineSmall?.copyWith(color: StoryInk.text, fontWeight: FontWeight.w700)),
                    if (detail != null) Text(detail!, style: theme.bodyMedium?.copyWith(color: StoryInk.soft)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Habits extends StatelessWidget {
  const _Habits({required this.card, required this.ink});

  final StoryHabits card;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) {
    final favourite = card.dayFavourite;
    return _Page(
      kicker: S.storyHabitsKicker,
      children: [
        if (card.streak != null) _Fact(icon: Icons.local_fire_department_rounded, label: S.recapStreak, value: S.recapDays(card.streak!.length), detail: S.recapRange(card.streak!.from, card.streak!.to), ink: ink),
        if (card.busiestDay != null) _Fact(icon: Icons.bolt_rounded, label: S.recapBusiestDay, value: S.recapTime(card.busiestDay!.ms), detail: S.recapDate(card.busiestDay!.key), ink: ink),
        if (favourite != null)
          _Fact(icon: CupertinoIcons.repeat, label: S.recapDayFavourite, value: favourite.track.title, detail: '${favourite.track.artist} · ${S.recapDayFavouriteValue(favourite.plays, favourite.day)}', ink: ink),
      ],
    );
  }
}

class _Together extends StatelessWidget {
  const _Together({required this.card, required this.ink, required this.showNames, required this.compact});

  final StoryTogether card;
  final StoryInk ink;

  /// Drawn into a picture, which is as tall as a phone and cannot scroll: the song that was heard most is left out.
  final bool compact;

  /// Whether the names of the people and of the room are written, or only how many.
  final bool showNames;

  @override
  Widget build(BuildContext context) {
    final t = card.together;
    final place = t.places.isEmpty ? null : t.places.first;
    final people = t.people.take(3).map((p) => p.name.isEmpty ? S.recapTogetherSomeone : p.name).join(', ');
    return _Page(
      kicker: S.storyTogetherKicker,
      children: [
        Text(S.storyTogetherLead, style: _body(context)),
        const SizedBox(height: 8),
        _Big(S.recapTime(t.totalMs), ink: ink, size: 56),
        const SizedBox(height: 4),
        Text(S.recapTogetherPeople(t.peopleCount), style: _headline(context)),
        const SizedBox(height: 12),
        if (showNames && t.people.isNotEmpty) _Fact(icon: CupertinoIcons.person_3_fill, label: S.storyTogetherWho, value: people, ink: ink),
        if (showNames && place != null)
          _Fact(icon: Icons.meeting_room_rounded, label: S.storyTogetherRoom, value: place.name.isEmpty ? S.recapTogetherNoName : place.name, detail: '${S.recapTime(place.ms)} · ${S.recapDays(place.days)}', ink: ink),
        if (t.addedByMe > 0)
          _Fact(
            icon: CupertinoIcons.text_badge_plus,
            label: S.recapTogetherAdded,
            value: S.recapTogetherSongs(t.addedByMe),
            detail: showNames && t.topAdder != null ? S.recapTogetherAdder(t.topAdder!.name.isEmpty ? S.recapTogetherSomeone : t.topAdder!.name, t.topAdder!.added) : null,
            ink: ink,
          ),
        if (t.topSong != null && !compact)
          _Fact(icon: CupertinoIcons.music_note, label: S.recapTogetherTopSong, value: t.topSong!.track.title, detail: '${t.topSong!.track.artist} · ${S.recapTime(t.topSongMs)}', ink: ink),
      ],
    );
  }
}

class _Discovery extends StatelessWidget {
  const _Discovery({required this.card, required this.ink});

  final StoryDiscovery card;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return _Page(
      kicker: S.storyDiscoveryKicker,
      children: [
        Text(S.recapNewArtistsValue(card.artists.length), style: _headline(context)),
        const SizedBox(height: 16),
        Text(S.storyDiscoveryMost, style: _body(context)),
        const SizedBox(height: 8),
        for (final artist in card.artists.take(3))
          Semantics(
            container: true,
            label: artist.name,
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Artwork(url: artist.thumb, size: 52, radius: 26),
                    const SizedBox(width: 12),
                    Expanded(child: Text(artist.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyLarge?.copyWith(color: StoryInk.text))),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _GuessAge extends StatelessWidget {
  const _GuessAge({required this.card, required this.story, required this.ink});

  final StoryGuessAge card;
  final RecapStoryController story;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) => _Page(
    kicker: S.storyGuessKicker,
    children: [
      Text(S.storyGuessAge, style: _headline(context)),
      const SizedBox(height: 16),
      for (final (i, age) in card.ages.indexed)
        _Option(
          key: ValueKey('story-option-$i'),
          text: S.storyAgeOption(age),
          state: _stateOf(card, story, i),
          onTap: () {
            HapticFeedback.selectionClick();
            story.answer(card, i);
          },
        ),
      _Verdict(story: story, question: card),
    ],
  );
}

class _Age extends StatelessWidget {
  const _Age({required this.card, required this.story, required this.ink});

  final StoryAge card;
  final RecapStoryController story;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) {
    final right = story.rightOf(card.guess);
    final theme = Theme.of(context).textTheme;
    return _Page(
      kicker: S.recapAge,
      children: [
        _Big('${card.age.age}', ink: ink, size: 96),
        const SizedBox(height: 8),
        Text(S.storyAgeUnit, style: _headline(context)),
        if (right != null) ...[
          const SizedBox(height: 10),
          Text(right ? S.storyGuessedIt : S.storyWrong, style: theme.titleMedium?.copyWith(color: right ? StoryInk.right : StoryInk.soft)),
        ],
        const SizedBox(height: 16),
        Text(S.recapAgeWhy(card.age.medianYear, card.age.decade), style: _body(context)),
        if (card.age.partial) ...[
          const SizedBox(height: 10),
          Text(S.recapAgePartial((card.age.coverage * 100).round()), style: theme.bodySmall?.copyWith(color: StoryInk.soft)),
        ],
      ],
    );
  }
}

class _Badges extends StatelessWidget {
  const _Badges({required this.card, required this.ink});

  final StoryBadges card;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) => _Page(
    kicker: S.recapBadges,
    children: [
      for (final badge in card.badges)
        () {
          final (icon, text) = switch (badge.kind) {
            RecapBadgeKind.artistHours => (CupertinoIcons.person_fill, S.recapBadgeArtist(badge.subject ?? '', badge.level)),
            RecapBadgeKind.songPlays => (CupertinoIcons.repeat, S.recapBadgeSong(badge.subject ?? '', badge.level)),
            RecapBadgeKind.streak => (Icons.local_fire_department_rounded, S.recapBadgeStreak(badge.level)),
            RecapBadgeKind.monthMinutes => (Icons.calendar_month_rounded, S.recapBadgeMonth(badge.subject ?? '', badge.level)),
          };
          return Semantics(
            container: true,
            label: text,
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(color: StoryInk.fill, shape: BoxShape.circle),
                      child: Padding(padding: const EdgeInsets.all(12), child: Icon(icon, size: 26, color: ink.accent)),
                    ),
                    const SizedBox(width: 14),
                    Expanded(child: Text(text, style: Theme.of(context).textTheme.titleLarge?.copyWith(color: StoryInk.text))),
                  ],
                ),
              ),
            ),
          );
        }(),
    ],
  );
}

class _Personality extends StatelessWidget {
  const _Personality({required this.card, required this.ink});

  final StoryPersonality card;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) {
    final name = card.personality.label.name;
    return _Page(
      kicker: S.recapYou,
      children: [
        Semantics(
          container: true,
          label: S.recapLabel(name),
          child: ExcludeSemantics(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(S.recapLabel(name), maxLines: 1, style: Theme.of(context).textTheme.displayMedium?.copyWith(color: ink.accent, fontWeight: FontWeight.w800)),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(S.recapLabelWhy(name, card.personality.value), style: _body(context)),
      ],
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.card, required this.ink});

  final StorySummary card;
  final StoryInk ink;

  @override
  Widget build(BuildContext context) => _Page(
    kicker: S.storySummaryKicker,
    children: [
      _Fact(icon: CupertinoIcons.music_note, label: S.storySummaryTopSong, value: card.song.track.title, detail: card.song.track.artist, ink: ink),
      _Fact(icon: CupertinoIcons.person_fill, label: S.storySummaryTopArtist, value: card.artist.name, ink: ink),
      _Fact(icon: CupertinoIcons.clock, label: S.recapTotalLabel, value: S.recapTime(card.totalMs), ink: ink),
      if (card.personality != null) _Fact(icon: CupertinoIcons.sparkles, label: S.recapYou, value: S.recapLabel(card.personality!.label.name), ink: ink),
    ],
  );
}

class _End extends StatelessWidget {
  const _End({required this.card, required this.ink, required this.actions});

  final StoryEnd card;
  final StoryInk ink;
  final StoryActions actions;

  @override
  Widget build(BuildContext context) => _Page(
    center: true,
    children: [
      Icon(Icons.emoji_events_rounded, size: 56, color: ink.accent),
      const SizedBox(height: 16),
      Text(S.storyEndTitle, textAlign: TextAlign.center, style: _headline(context)),
      const SizedBox(height: 8),
      Text(S.storyEndBody(card.songs), textAlign: TextAlign.center, style: _body(context)),
      const SizedBox(height: 24),
      _StoryButton(key: const ValueKey('story-play-top'), label: S.storyPlayTop, icon: CupertinoIcons.play_fill, onPressed: actions.playTop),
      const SizedBox(height: 12),
      _StoryButton(key: const ValueKey('story-see-top'), label: S.storySeeTop, icon: Icons.list_rounded, filled: false, onPressed: actions.seeAll),
      if (actions.share case final share?) ...[
        const SizedBox(height: 12),
        _StoryButton(key: const ValueKey('story-share-end'), label: S.storyShareEnd, icon: CupertinoIcons.share, filled: false, onPressed: share),
      ],
    ],
  );
}
