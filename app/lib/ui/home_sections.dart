import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'widgets/glass.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/app_log.dart';
import '../data/home_model.dart';
import '../data/models.dart';
import '../data/music_models.dart';
import '../data/new_releases.dart';
import '../strings.dart';
import '../theme/theme.dart';
import 'collection_screen.dart';
import 'mood_page.dart';
import 'player/track_section.dart';
import 'scope.dart';
import 'widgets/cover_tone.dart';
import 'widgets/mix_art.dart';
import 'widgets/motion.dart';
import 'widgets/music_shelf.dart';
import 'widgets/play_actions.dart';
import 'widgets/playlist_cover.dart';
import 'widgets/song_card.dart';
import 'widgets/touch_box.dart';
import 'widgets/focus_nav.dart';

/// Wraps what a row of the home page shows once it has something to show: the page uses it to count the rows that were
/// seen and touched (see `ShelfStats`). A row that is not made of this does not count.
typedef ShelfFrame = Widget Function(Widget shelf);

Widget _plain(Widget shelf) => shelf;

/// The moods YouTube Music offers (Relax, Workout, Focus...), as chips at the top of the page in a row that scrolls
/// sideways; a touch opens the playlists that suit the mood.
///
/// The moods are the same for everybody, and YouTube's playlists of a mood hold hardly any of the songs a person plays
/// (measured: a handful of 300 to 1300), so a mood cannot be made theirs: what is made from the person's own music are
/// the cards of "Made for you" ([MadeForYou]). The moods are shown in the order the person touches them at this time
/// of day (see `ShelfStats`), and left out while they are asked for, or when they cannot be had.
class HomeChips extends StatefulWidget {
  const HomeChips({super.key});

  @override
  State<HomeChips> createState() => _HomeChipsState();
}

class _HomeChipsState extends State<HomeChips> {
  Future<List<MoodChip>>? _moods;
  late String _part;

  String _moodId(MoodChip chip) => 'mood:${chip.params}';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_moods != null) return;
    final model = AppScope.of(context);
    _part = dayPartOf(DateTime.now());
    // Put in order once, when the moods arrive, so that they do not shuffle under the person's finger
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

  @override
  Widget build(BuildContext context) {
    final stats = AppScope.of(context).settings.shelves;
    return FutureBuilder<List<MoodChip>>(
      future: _moods,
      builder: (context, async) {
        final moods = async.data ?? const <MoodChip>[];
        if (moods.isEmpty) return const SizedBox.shrink();
        return SizedBox(
          height: 56,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
            itemCount: moods.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final mood = moods[i];
              void open() {
                stats.touched(_part, _moodId(mood));
                openMood(context, mood);
              }

              // The chip is drawn 36 high; a touch answers in the 48 round it
              return FocusTap(
                behavior: HitTestBehavior.opaque,
                semantic: false,
                onTap: open,
                child: SizedBox(
                  height: touchSize,
                  child: Center(
                    child: Glass(
                      alone: true,
                      borderRadius: BorderRadius.circular(18),
                      child: InkWell(
                        key: ValueKey('mood-${mood.params}'),
                        customBorder: const StadiumBorder(),
                        onTap: open,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          child: Text(
                            mood.label,
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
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

/// A card of "Made for you": a list of songs made on the phone from the person's own music, and why it is there.
class TopPick {
  const TopPick({
    required this.id,
    required this.kind,
    required this.kicker,
    required this.title,
    required this.subtitle,
    required this.glyph,
    required this.tracks,
    this.stat,
  });

  /// The key of its card: `mix-<n>` for a mix of a taste, `pick-<id>` for the others.
  final String id;

  /// What it is made from, for the diary: taste, context, forgotten or new.
  final String kind;

  /// Above the title, small: why the card is there.
  final String kicker;
  final String title;
  final String subtitle;

  /// The sign of the kind of list, drawn large and faint on the card ([MixArt]).
  final IconData glyph;
  final List<Track> tracks;

  /// Its name in `ShelfStats`, for the cards put in the order the person touches them; null for the mixes, which keep
  /// theirs (the taste played most first).
  final String? stat;

  /// Up to four different covers of its songs, the first of them its picture; none when its songs have no picture.
  List<String> get covers => {
    for (final t in tracks)
      if (t.thumb case final thumb? when thumb.isNotEmpty) thumb,
  }.take(4).toList();
}

/// The picture of a card: one cover of its songs ([cover]), as Apple Music's cards have one picture, not a grid of four;
/// where its songs have no picture, its colour ([MixArt]) with the sign of its kind.
Widget _pickPicture(
  TopPick pick, {
  required String? cover,
  required int seed,
  required double size,
  double radius = 0,
}) {
  if (cover == null) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: MixArt(seed: seed, glyph: pick.glyph),
      ),
    );
  }
  // The largest picture the video has, not its small one blown up
  return PlaylistCover(thumbs: [cover], size: size, radius: radius, sharp: true);
}

/// The cover each card of a row shows: the first of its songs' that no card before it shows, so that two cards that
/// start with the same song do not look the same side by side; its first when all of them are taken.
@visibleForTesting
List<String?> pickCovers(List<TopPick> picks) {
  final shown = <String>{};
  return [
    for (final pick in picks)
      switch (pick.covers) {
        [] => null,
        final covers => covers.firstWhere(shown.add, orElse: () => covers.first),
      },
  ];
}

/// The cards made for the person (Apple Music iOS 27 "Top Picks"): large portrait cards in a row that scrolls
/// sideways, each with a kicker that says why it is there. The mixes of their tastes, with the lists of this time of
/// day, of the favourites not heard for long and of something new between them, so that no two cards of one kind
/// stand side by side; those three come in the order the person touches them at this time of day. A single card is
/// one slim row instead.
class MadeForYou extends StatefulWidget {
  const MadeForYou({super.key, required this.mixes, this.own = const []});

  final List<TopPick> mixes;
  final List<TopPick> own;

  @override
  State<MadeForYou> createState() => _MadeForYouState();
}

class _MadeForYouState extends State<MadeForYou> {
  late final String _part = dayPartOf(DateTime.now());

  /// The own cards as they were last put in order: the order is drawn when the set of cards changes, not each time
  /// the page is drawn, so that it does not shuffle under the person's finger.
  String? _key;
  List<String> _order = const [];

  List<TopPick> _ownInOrder() {
    final stats = AppScope.of(context).settings.shelves;
    final byId = {for (final pick in widget.own) pick.stat!: pick};
    final key = byId.keys.join(',');
    if (key != _key) {
      _key = key;
      if (byId.isNotEmpty) stats.shown(_part, byId.keys);
      _order = stats.order(byId.keys.toList(), _part);
    }
    return [for (final id in _order) byId[id]!];
  }

  void _play(TopPick pick) {
    if (pick.stat != null) {
      AppScope.of(context).settings.shelves.touched(_part, pick.stat!);
    }
    AppLog.k('suggest', 'home pick played: kind=${pick.kind} songs=${pick.tracks.length}');
    playMix(context, pick.tracks, label: pick.title);
  }

  @override
  Widget build(BuildContext context) {
    final own = _ownInOrder();
    final picks = [
      for (var i = 0; i < math.max(widget.mixes.length, own.length); i++) ...[
        if (i < widget.mixes.length) widget.mixes[i],
        if (i < own.length) own[i],
      ],
    ];
    if (picks.isEmpty) return const SizedBox.shrink();
    // One card on its own would leave most of the row empty: it takes the whole row, with the way to play it
    if (picks.length == 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeading(S.madeForYou),
          _WidePick(pick: picks.first, cover: pickCovers(picks).first, onPlay: () => _play(picks.first)),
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
            // The picture square, the band of words under it as tall as two lines of title need at the person's size
            final band = MediaQuery.textScalerOf(context).scale(80) + 38;
            final cardHeight = cardWidth + band;
            final covers = pickCovers(picks);
            return SizedBox(
              height: cardHeight,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: picks.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (context, i) => _TopPickCard(
                  pick: picks[i],
                  cover: covers[i],
                  seed: i + 1,
                  width: cardWidth,
                  band: band,
                  onPlay: () => _play(picks[i]),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// The only card, as one slim row: its picture, its title and why it is there, and a small round button to play it.
/// Not a card of a shelf with the rest of the row empty, and not a large one either.
class _WidePick extends StatelessWidget {
  const _WidePick({required this.pick, required this.cover, required this.onPlay});

  final TopPick pick;
  final String? cover;
  final VoidCallback onPlay;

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
          key: ValueKey(pick.id),
          borderRadius: BorderRadius.circular(SapocheTheme.cardRadius),
          onTap: onPlay,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                _pickPicture(pick, cover: cover, seed: 1, size: 76, radius: 11),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        pick.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        pick.kicker,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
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

/// Large portrait "Top Picks" card (Apple Music iOS 27): ~70% of the screen wide on phones, one cover of its songs as
/// a square picture on top and a band under it with the kicker, the bold title and a line. The band is the colour the
/// cover ends in ([CoverTone]), and the cover's lower part runs into it, so the card reads as one picture. The words
/// never stand on the cover itself, so no cover has to be veiled for them (`docs/systems/ui.md`, K22). A card whose
/// songs have no picture is its drawn colour ([MixArt]) all through.
class _TopPickCard extends StatefulWidget {
  const _TopPickCard({
    required this.pick,
    required this.cover,
    required this.seed,
    required this.width,
    required this.band,
    required this.onPlay,
  });

  final TopPick pick;

  /// The cover it shows, one of its songs' ([pickCovers]); null when none has a picture.
  final String? cover;
  final int seed;
  final double width;
  final double band;
  final VoidCallback onPlay;

  @override
  State<_TopPickCard> createState() => _TopPickCardState();
}

class _TopPickCardState extends State<_TopPickCard> {
  /// The ground of a band whose cover has not been read yet: a deep grey, as Apple Music shows before the art.
  static const _waiting = Color(0xFF3A3A3C);

  String? _cover;
  Color? _tone;
  bool _toneKnown = false;

  @override
  void initState() {
    super.initState();
    _readTone();
  }

  @override
  void didUpdateWidget(_TopPickCard old) {
    super.didUpdateWidget(old);
    _readTone();
  }

  void _readTone() {
    final cover = widget.cover;
    if (cover == _cover) return;
    _cover = cover;
    _toneKnown = cover != null && CoverTone.isKnown(cover);
    _tone = cover == null ? null : CoverTone.known(cover);
    if (cover == null || _toneKnown) return;
    CoverTone.of(cover).then((tone) {
      if (!mounted || cover != _cover) return;
      setState(() {
        _tone = tone;
        _toneKnown = true;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final pick = widget.pick;
    // The drawn colour when there is no cover, or its pixels could not be read
    final drawn = _cover == null || (_toneKnown && _tone == null);
    final ground = _tone ?? _waiting;
    return FocusScale(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey(pick.id),
            onTap: widget.onPlay,
            child: SizedBox(
              width: widget.width,
              child: TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: ground),
                duration: Motion.of(context, 300),
                // Under the picture too: where the picture's edge falls inside a pixel, the band's colour fills it,
                // not the page's
                builder: (context, tone, _) => ColoredBox(
                  color: drawn ? Colors.transparent : tone!,
                  child: Column(
                    children: [
                      Stack(
                        children: [
                          _pickPicture(pick, cover: _cover, seed: widget.seed, size: widget.width),
                          // The lower part of the cover runs into the band: no edge between the picture and the words
                          if (!drawn)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      stops: const [0.5, 1],
                                      colors: [tone!.withValues(alpha: 0), tone],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          Positioned(
                            right: 12,
                            top: 12,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                                boxShadow: context.shadowsOf(const [
                                  BoxShadow(color: Color(0x33000000), blurRadius: 8),
                                ]),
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
                        ],
                      ),
                      SizedBox(
                        height: widget.band,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (drawn) MixArt(seed: widget.seed) else ColoredBox(color: tone!),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    pick.kicker.toUpperCase(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.labelSmall?.copyWith(
                                      color: Colors.white.withValues(alpha: 0.86),
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 0.4,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    pick.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.titleLarge?.copyWith(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w800,
                                      height: 1.08,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    pick.subtitle,
                                    maxLines: 1,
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
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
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
