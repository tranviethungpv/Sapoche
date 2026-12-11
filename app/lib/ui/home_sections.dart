import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'widgets/glass.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/home_model.dart';
import '../data/models.dart';
import '../data/music_models.dart';
import '../data/new_releases.dart';
import '../strings.dart';
import '../theme/theme.dart';
import 'collection_screen.dart';
import 'cover_glow.dart';
import 'mood_page.dart';
import 'player/track_section.dart';
import 'scope.dart';
import 'widgets/mix_cover.dart';
import 'widgets/music_shelf.dart';
import 'widgets/play_actions.dart';
import 'widgets/song_card.dart';
import 'widgets/touch_box.dart';
import 'widgets/focus_nav.dart';

/// Wraps what a row of the home page shows once it has something to show: the page uses it to count the rows that were
/// seen and touched (see `ShelfStats`). A row that is not made of this does not count.
typedef ShelfFrame = Widget Function(Widget shelf);

Widget _plain(Widget shelf) => shelf;

/// One of the person's own chips: a list of songs made from their music, which a touch plays.
class PersonalChip {
  const PersonalChip({
    required this.id,
    required this.label,
    required this.tracks,
  });

  final String id;
  final String label;
  final List<Track> tracks;
}

/// The chips at the top of the page, in a row that scrolls sideways.
///
/// First the person's own: their mixes, the mix for this time of day, the favourites they have not heard for a long
/// while, something new. They are made on the phone from what the person plays, and a touch starts them. Then the moods
/// YouTube Music offers (Relax, Workout, Focus...), whose touch opens the playlists that suit the mood.
///
/// The moods are the same for everybody, and YouTube's playlists of a mood hold hardly any of the songs a person plays
/// (measured: a handful of 300 to 1300), so a mood cannot be made theirs; the own chips are what is. Both kinds are
/// shown in the order the person touches them at this time of day (see `ShelfStats`), the own ones first. The moods
/// are left out while they are asked for, or when they cannot be had.
class HomeChips extends StatefulWidget {
  const HomeChips({super.key, this.personal = const []});

  final List<PersonalChip> personal;

  @override
  State<HomeChips> createState() => _HomeChipsState();
}

class _HomeChipsState extends State<HomeChips> {
  Future<List<MoodChip>>? _moods;
  late String _part;

  /// The own chips as they were last put in order: the order is drawn when the set of chips changes, not each time the
  /// page is drawn, so that it does not shuffle under the person's finger.
  String? _key;
  List<String> _order = const [];

  String _moodId(MoodChip chip) => 'mood:${chip.params}';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_moods != null) return;
    final model = AppScope.of(context);
    _part = dayPartOf(DateTime.now());
    // Drawn once too, when the moods arrive
    _moods = model.music
        .home()
        .then((home) {
          final byId = {for (final chip in home.chips) _moodId(chip): chip};
          if (byId.isEmpty) return const <MoodChip>[];
          model.settings.shelves.shown(_part, byId.keys);
          return [
            for (final id in model.settings.shelves.order(
              byId.keys.toList(),
              _part,
            ))
              byId[id]!,
          ];
        })
        .catchError((_) => const <MoodChip>[]);
  }

  List<PersonalChip> _personal() {
    final stats = AppScope.of(context).settings.shelves;
    final byId = {for (final c in widget.personal) 'me:${c.id}': c};
    final key = byId.keys.join(',');
    if (key != _key) {
      _key = key;
      if (byId.isNotEmpty) stats.shown(_part, byId.keys);
      _order = stats.order(byId.keys.toList(), _part);
    }
    return [for (final id in _order) byId[id]!];
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final stats = AppScope.of(context).settings.shelves;
    final personal = _personal();
    return FutureBuilder<List<MoodChip>>(
      future: _moods,
      builder: (context, async) {
        final moods = async.data ?? const <MoodChip>[];
        final count = personal.length + moods.length;
        if (count == 0) return const SizedBox.shrink();
        Widget pill({
          required Key key,
          required String label,
          required VoidCallback onTap,
          bool own = false,
        }) =>
        // The chip is drawn 36 high; a touch answers in the 48 round it
        FocusTap(
          behavior: HitTestBehavior.opaque,
          semantic: false,
          onTap: onTap,
          child: SizedBox(
            height: touchSize,
            child: Center(
              child: Glass(
                alone: true,
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  key: key,
                  customBorder: const StadiumBorder(),
                  onTap: onTap,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(own ? 10 : 16, 8, 16, 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // The own chips play at a touch: the arrow says so
                        if (own) ...[
                          Icon(
                            CupertinoIcons.play_fill,
                            size: 20,
                            color: p.onPrimaryContainer,
                          ),
                          const SizedBox(width: 2),
                        ],
                        Text(
                          label,
                          style: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(
                                color: own ? p.onPrimaryContainer : null,
                              ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        return SizedBox(
          height: 56,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
            itemCount: count,
            separatorBuilder: (_, i) =>
                // A rule between what is made from the person's music (plays at a touch) and the moods (open a list)
                i == personal.length - 1 && moods.isNotEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Center(
                      child: Container(
                        width: 1,
                        height: 22,
                        color: p.text.withValues(alpha: 0.15),
                      ),
                    ),
                  )
                : const SizedBox(width: 8),
            itemBuilder: (context, i) {
              if (i < personal.length) {
                final chip = personal[i];
                return pill(
                  key: ValueKey('chip-${chip.id}'),
                  label: chip.label,
                  own: true,
                  onTap: () {
                    stats.touched(_part, 'me:${chip.id}');
                    playMix(context, chip.tracks, label: chip.label);
                  },
                );
              }
              final mood = moods[i - personal.length];
              return pill(
                key: ValueKey('mood-${mood.params}'),
                label: mood.label,
                onTap: () {
                  stats.touched(_part, _moodId(mood));
                  openMood(context, mood);
                },
              );
            },
          ),
        );
      },
    );
  }
}

/// One of the tiles at the top of the page: a way into something of the person's.
class QuickTile {
  const QuickTile({
    required this.id,
    required this.title,
    required this.cover,
    required this.onTap,
  });

  final String id;
  final String title;

  /// The picture of the tile, square, [side] points a side.
  final Widget Function(double side) cover;
  final VoidCallback onTap;
}

/// The person's own things as small tiles in two columns (three on a wide page), the way Spotify opens: the songs
/// they liked, what they downloaded, their playlists and the artists they play most. One touch and it is open or
/// playing.
class QuickAccess extends StatelessWidget {
  const QuickAccess({super.key, required this.tiles});

  final List<QuickTile> tiles;

  static const _gap = 10.0;
  static const _height = 56.0;

  @override
  Widget build(BuildContext context) {
    // A single tile on its own looks like a mistake
    if (tiles.length < 2) return const SizedBox.shrink();
    final theme = Theme.of(context).textTheme;
    // Taller when the text is very large, so that a name of two lines still fits; the usual sizes keep 56
    final height = math.max(_height, MediaQuery.textScalerOf(context).scale(40) + 4);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
      child: LayoutBuilder(
        builder: (context, box) {
          final columns = box.maxWidth >= 760 ? 3 : 2;
          final width = (box.maxWidth - _gap * (columns - 1)) / columns;
          return Wrap(
            spacing: _gap,
            runSpacing: _gap,
            children: [
              for (final tile in tiles)
                SizedBox(
                  width: width,
                  height: height,
                  child: Glass(
                    alone: true,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      key: ValueKey('quick-${tile.id}'),
                      onTap: tile.onTap,
                      child: Row(
                        children: [
                          // The cover keeps its size, so that the name has the room
                          tile.cover(_height),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _keepHyphens(tile.title),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.titleSmall,
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// A tile cover that is a plain icon on the colour of the app: the liked songs and the downloads have no picture.
class QuickIconCover extends StatelessWidget {
  const QuickIconCover(this.icon, {super.key, required this.side});

  final IconData icon;
  final double side;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      width: side,
      height: side,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [p.primary, p.primary.withValues(alpha: 0.55)],
        ),
      ),
      child: Icon(icon, color: p.onPrimary, size: side * 0.42),
    );
  }
}

/// The mixes made for the person, one for each kind of music they come back to: large vertical "Top Picks" cards
/// (Apple Music iOS 27 style) with text printed over the mix art and a small kicker above, or a single slim row when
/// there is only one mix.
class MadeForYou extends StatelessWidget {
  const MadeForYou({super.key, required this.mixes});

  final List<DailyMix> mixes;

  @override
  Widget build(BuildContext context) {
    if (mixes.isEmpty) return const SizedBox.shrink();
    // One mix on its own would leave most of the row empty: it takes the whole row, with the way to play it
    if (mixes.length == 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeading(S.madeForYou),
          _WideMix(mix: mixes.first),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeading(S.madeForYou),
        LayoutBuilder(
          builder: (context, box) {
            final narrow = box.maxWidth < 600;
            final cardWidth = narrow
                ? (box.maxWidth * 0.70).clamp(220.0, 290.0)
                : 256.0;
            final textRoom = MediaQuery.textScalerOf(context).scale(128) + 120;
            final cardHeight = math.max(cardWidth * 1.22, textRoom);
            return SizedBox(
              height: cardHeight,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: mixes.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (context, i) => _TopPickMixCard(
                  mix: mixes[i],
                  width: cardWidth,
                  height: cardHeight,
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// The only mix, as one slim row: its cover, who is in it, and a small round button to play it. Not a card of a shelf with
/// the rest of the row empty, and not a large one either.
class _WideMix extends StatelessWidget {
  const _WideMix({required this.mix});

  final DailyMix mix;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Glass(
        alone: true,
        borderRadius: BorderRadius.circular(SapocheTheme.cardRadius),
        child: InkWell(
          key: ValueKey('mix-${mix.number}'),
          borderRadius: BorderRadius.circular(SapocheTheme.cardRadius),
          onTap: () =>
              playMix(context, mix.tracks, label: S.dailyMix(mix.number)),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                MixCover(mix: mix, size: 76),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // The cover says which mix it is; beside it, who is in it
                      Text(
                        S.mixArtists(mix.artists),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        S.madeForYou,
                        style: theme.bodySmall?.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Semantics(
                  button: true,
                  label: S.play,
                  excludeSemantics: true,
                  child: Container(
                    key: const ValueKey('mix-play'),
                    width: 40,
                    height: 40,
                    margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      color: p.primary,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      CupertinoIcons.play_fill,
                      size: 24,
                      color: p.onPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Large portrait "Top Picks" card for a daily mix (Apple Music iOS 27): ~70% screen width on phones, custom-drawn
/// colour gradient with faint rings and number, small kicker above the bold title, artists printed over a bottom scrim.
class _TopPickMixCard extends StatelessWidget {
  const _TopPickMixCard({
    required this.mix,
    required this.width,
    required this.height,
  });

  final DailyMix mix;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final tone = CoverGlow.toneFor(mix.number);
    final light = HSLColor.fromColor(tone).withLightness(0.44).toColor();
    return FocusScale(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey('mix-${mix.number}'),
            onTap: () =>
                playMix(context, mix.tracks, label: S.dailyMix(mix.number)),
            child: SizedBox(
              width: width,
              height: height,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topRight,
                        end: Alignment.bottomLeft,
                        colors: [light, tone],
                        stops: const [0, 0.85],
                      ),
                    ),
                  ),
                  CustomPaint(painter: _TopPickRings(width)),
                  Positioned(
                    right: width * 0.06,
                    top: -width * 0.08,
                    child: Text(
                      '${mix.number}',
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: width * 0.86,
                        height: 1,
                        color: Colors.white.withValues(alpha: 0.16),
                      ),
                    ),
                  ),
                  // Bottom scrim guarantees crisp 4.5:1 white text contrast on every mix tone
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0.42, 1.0],
                        colors: [Color(0x00000000), Color(0x88000000)],
                      ),
                    ),
                  ),
                  Positioned(
                    right: 14,
                    top: 14,
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                      child: const Padding(
                        padding: EdgeInsets.all(7),
                        child: Icon(
                          CupertinoIcons.play_fill,
                          size: 22,
                          color: Color(0xFF22161A),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          S.madeForYou,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.labelSmall?.copyWith(
                            color: Colors.white.withValues(alpha: 0.86),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          S.dailyMix(mix.number),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.headlineMedium?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            height: 1.05,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          S.mixArtists(mix.artists),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.bodySmall?.copyWith(
                            color: Colors.white.withValues(alpha: 0.92),
                          ),
                        ),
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

class _TopPickRings extends CustomPainter {
  const _TopPickRings(this.size);

  final double size;

  @override
  void paint(Canvas canvas, Size _) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size * 0.01
      ..color = Colors.white.withValues(alpha: 0.12);
    for (final f in const [0.35, 0.55, 0.78]) {
      canvas.drawCircle(Offset(size * 0.78, size * 0.28), size * f, paint);
    }
  }

  @override
  bool shouldRepaint(_TopPickRings old) => old.size != size;
}

/// The newest album or single of the artists the person plays most, found on their pages. Nothing is drawn until some
/// is found, and nothing if none is.
class LatestReleasesShelf extends StatefulWidget {
  const LatestReleasesShelf({
    super.key,
    required this.artists,
    this.frame = _plain,
  });

  final List<ArtistMix> artists;
  final ShelfFrame frame;

  @override
  State<LatestReleasesShelf> createState() => _LatestReleasesShelfState();
}

class _LatestReleasesShelfState extends State<LatestReleasesShelf> {
  Future<List<LatestRelease>>? _found;
  String? _for;

  void _look() {
    final key = widget.artists.map((a) => a.seed.videoId).join(',');
    if (key == _for) return;
    _for = key;
    _found = widget.artists.isEmpty
        ? Future.value(const [])
        : latestReleases(
            AppScope.of(context).music,
            widget.artists,
            now: DateTime.now(),
          );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _look();
  }

  @override
  void didUpdateWidget(LatestReleasesShelf old) {
    super.didUpdateWidget(old);
    _look();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<LatestRelease>>(
    future: _found,
    builder: (context, async) {
      final found = async.data ?? const <LatestRelease>[];
      if (found.isEmpty) return const SizedBox.shrink();
      return widget.frame(
        CardShelf(
          title: S.latestFromArtists,
          cards: [
            for (final f in found)
              SongCard(
                title: f.release.title,
                subtitle: '${f.artist} · ${f.year}',
                thumb: f.release.thumb,
                onTap: () => openCollection(
                  context,
                  id: f.release.id,
                  title: f.release.title,
                  thumb: f.release.thumb,
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// What is played most where the person lives: playlists of the charts and the artists on top.
class ChartsShelves extends StatelessWidget {
  const ChartsShelves({super.key, this.frame = _plain, this.sourced = false});

  final ShelfFrame frame;

  /// Says on the first shelf that these are YouTube Music's, for a page with nothing of the person's own yet.
  final bool sourced;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<MusicShelf>>(
    future: AppScope.of(context).music.charts(),
    builder: (context, async) {
      final shelves = async.data ?? const <MusicShelf>[];
      if (shelves.isEmpty) return const SizedBox.shrink();
      return frame(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (sourced)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                child: Text(
                  S.fromYouTubeMusic,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: context.palette.textSecondary,
                  ),
                ),
              ),
            for (final shelf in shelves.take(2)) MusicShelfView(shelf: shelf),
          ],
        ),
      );
    },
  );
}

/// [text] with its hyphens kept from ending a line: "Sơn Tùng M-TP" would otherwise break as "M-" and "TP". A word joiner
/// after each stops the break and has no width.
String _keepHyphens(String text) => text.replaceAll('-', '-\u2060');
