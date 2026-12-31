import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart' show LiquidGlassVisibility;

import '../../data/app_log.dart';
import '../../data/models.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import '../player_sheet.dart' show PlayerSheetController, PlayerSheetScope;
import 'focus_nav.dart';
import 'glass.dart';
import 'motion.dart';
import 'play_row.dart' show roundButtonStyle;
import 'playlist_picker.dart';
import 'spinner.dart';

/// The songs a person is picking on one page, to put them all into a playlist at once. It is off until it is [start]ed
/// from a menu; while it is on, a touch on a row picks the song instead of playing it.
///
/// A song is known by its video id, so one that is in a list twice is picked once, as a playlist keeps it once. The page
/// says what there is to pick as it is built ([offer]).
///
/// Never disposed: the button of the shell goes on listening to it for as long as it fades out, which is after the page
/// is gone.
class SongSelection extends ChangeNotifier {
  SongSelection(this.list, {this.keeps = false});

  /// What kind of list it is, for the diary.
  final String list;

  /// Whether a song stays picked when the list no longer has it: Search, where songs are gathered over several searches.
  /// Elsewhere a song that is gone (unliked, its file deleted) is no longer picked.
  final bool keeps;

  /// Whether songs are being picked. Apart from the songs, for what only depends on this (the whole page).
  final mode = ValueNotifier<bool>(false);
  bool get on => mode.value;

  /// The song whose menu it was started from, which keeps the focus of a remote.
  String? startedAt;

  final _picked = <String, Track>{};
  List<Track> _shown = const [];
  List<Track> _order = const [];
  Future<void> Function()? _loadRest;

  bool _working = false;

  /// Whether the rest of a long list is being fetched, to pick all of it.
  bool get working => _working;

  int get count => _picked.length;
  bool has(Track track) => _picked.containsKey(track.videoId);

  /// Whether every song there is to pick is picked, with nothing left to fetch.
  bool get all => _loadRest == null && _shown.isNotEmpty && _shown.every(has);

  /// The songs picked, as they stand in the list, whatever order they were touched in; in Search, which has no one list,
  /// as they were touched.
  List<Track> get songs => keeps
      ? _picked.values.toList()
      : [
          for (final id in {for (final t in _order) t.videoId})
            ?_picked[id],
        ];

  /// The page shows [shown] now, out of [order] where it is a part of that (a filter is on). [loadRest] fetches what of
  /// the list is not here yet and offers it.
  void offer(List<Track> shown, {List<Track>? order, Future<void> Function()? loadRest}) {
    final (had, hadAll) = (count, on && all);
    _shown = shown;
    _order = order ?? shown;
    _loadRest = loadRest;
    if (!on) return;
    if (!keeps) {
      final there = {for (final t in _order) t.videoId};
      _picked.removeWhere((id, _) => !there.contains(id));
    }
    if (count == had && all == hadAll && (keeps || _order.isNotEmpty)) return;
    // The page is being built: who listens is told once it is
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (_order.isEmpty && !keeps) end();
      notifyListeners();
    });
  }

  /// Starts with [first] picked, or with nothing.
  void start([Track? first]) {
    if (on) return;
    HapticFeedback.selectionClick();
    _picked.clear();
    if (first != null) _picked[first.videoId] = first;
    startedAt = first?.videoId;
    AppLog.k('library', 'select: on from=${first == null ? 'page' : 'song'} list=$list');
    mode.value = true;
    notifyListeners();
  }

  void toggle(Track track) {
    HapticFeedback.selectionClick();
    if (_picked.remove(track.videoId) == null) _picked[track.videoId] = track;
    notifyListeners();
  }

  /// Picks every song, once the rest of the list is here, or none when all are picked already.
  Future<void> toggleAll() async {
    if (_working) return;
    HapticFeedback.selectionClick();
    if (all) {
      _picked.clear();
      return notifyListeners();
    }
    if (_loadRest case final load?) {
      _working = true;
      notifyListeners();
      await load();
      _working = false;
      if (!on) return;
    }
    for (final t in _shown) {
      _picked[t.videoId] ??= t;
    }
    notifyListeners();
  }

  /// Back to the page as it was. [done] when the songs went into a playlist. They are kept until it is started again: what
  /// says how many there are fades out with what it says.
  void end({bool done = false}) {
    if (!on) return;
    AppLog.k('library', 'select: off reason=${done ? 'done' : 'closed'}');
    startedAt = null;
    mode.value = false;
    notifyListeners();
  }
}

/// Gives a page its [SongSelection] and builds the page again when picking starts and ends. The shell is told
/// ([SelectionHub]), which puts the button for the songs where the tabs are; Back ends the picking before anything else.
class SelectionHost extends StatefulWidget {
  const SelectionHost({super.key, this.list = '', this.selection, this.inPlayer = false, required this.builder});

  /// See [SongSelection.list].
  final String list;

  /// For a page that keeps it itself; by default it is made here.
  final SongSelection? selection;

  /// In the full player, which has a Back and a button of its own: the shell has no part in it.
  final bool inPlayer;
  final Widget Function(BuildContext context, SongSelection selection) builder;

  @override
  State<SelectionHost> createState() => _SelectionHostState();
}

class _SelectionHostState extends State<SelectionHost> {
  late final SongSelection _selection = widget.selection ?? SongSelection(widget.list);
  SelectionHub? _hub;
  PlayerSheetController? _sheet;
  Route<dynamic>? _route;

  @override
  void initState() {
    super.initState();
    _selection.mode.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.inPlayer) {
      _sheet = context.getInheritedWidgetOfExactType<PlayerSheetScope>()?.controller;
    } else {
      _hub = SelectionHub.maybeOf(context);
      _route = ModalRoute.of(context);
    }
  }

  void _changed() {
    setState(() {});
    _tell(_selection.on);
    // The button the keys were on is another one now
    focusFirstOfNewRoute();
  }

  void _tell(bool on) {
    if (_route case final route?) _hub?.put(route, on ? _selection : null);
    if (_sheet case final sheet?) sheet.takesBack = on ? _selection.end : null;
  }

  @override
  void dispose() {
    _selection.mode.removeListener(_changed);
    if (_selection.on) {
      _tell(false);
      _selection.end();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.builder(context, _selection);
    if (widget.inPlayer) return page;
    // The swipe from the edge of an iPhone does not take the page away under the person who picks; Back comes from the shell
    return PopScope(canPop: !_selection.on, child: page);
  }
}

/// Which pages of the tabs have songs being picked, for the shell.
class SelectionHub extends ChangeNotifier {
  final _by = <Route<dynamic>, SongSelection>{};
  bool _disposed = false;

  /// The songs being picked on the page [route], if they are.
  SongSelection? at(Route<dynamic>? route) => _by[route];

  void put(Route<dynamic> route, SongSelection? selection) {
    if (selection == null) {
      _by.remove(route);
    } else {
      _by[route] = selection;
    }
    // A page says so as it goes, too, when nothing may be built
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.idle) return notifyListeners();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!_disposed) notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  static SelectionHub? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SelectionHubScope>()?.hub;
}

class SelectionHubScope extends InheritedWidget {
  const SelectionHubScope({super.key, required this.hub, required super.child});

  final SelectionHub hub;

  @override
  bool updateShouldNotify(SelectionHubScope old) => hub != old.hub;
}

/// Asks where the songs picked go, puts them there and ends the picking. A sheet that is closed, a playlist that has no
/// room or a library that cannot be written leaves the songs picked.
Future<void> addPicked(BuildContext context, SongSelection selection) async {
  if (selection.count == 0) return;
  final result = await showAddToPlaylist(context, selection.songs);
  if (result == null) return;
  AppLog.k(
    'library',
    'select: added n=${result.added} skipped=${result.already} full=${result.full ? 'yes' : 'no'} new=${result.made ? 'yes' : 'no'}',
  );
  if (result.added > 0 || !result.full) selection.end(done: true);
}

/// How far the page has gone over to picking, 0 to 1: at an end at once when it is first built.
class SelectionProgress extends StatelessWidget {
  const SelectionProgress({super.key, required this.on, required this.builder, this.child});

  final bool on;
  final ValueWidgetBuilder<double> builder;
  final Widget? child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: on ? 1 : 0),
    duration: Motion.of(context, Motion.long),
    builder: builder,
    child: child,
  );
}

/// [child], there while songs are picked, or with [picking] false while none are. What is in the same place for the two
/// dissolves before the other comes, so that their words are never read through each other.
class SelectionFade extends StatelessWidget {
  const SelectionFade({
    super.key,
    required this.on,
    this.picking = true,
    this.glass = true,
    this.keep = false,
    required this.child,
  });

  final bool on;
  final bool picking;

  /// Whether [child] stands on glass of its own, which fades by its glass and not in an [Opacity].
  final bool glass;

  /// Whether it keeps its room while it is not seen.
  final bool keep;
  final Widget child;

  @override
  Widget build(BuildContext context) => SelectionProgress(
    on: on,
    child: child,
    builder: (context, t, child) {
      final seen = (picking ? 2 * t - 1 : 1 - 2 * t).clamp(0.0, 1.0);
      if (seen == 0 && !keep) return const SizedBox.shrink();
      final live = on == picking;
      return IgnorePointer(
        ignoring: !live,
        child: ExcludeFocus(
          excluding: !live,
          child: ExcludeSemantics(
            excluding: !live,
            child: glass
                ? LiquidGlassVisibility(visibility: seen, child: child!)
                : Opacity(opacity: seen, child: child),
          ),
        ),
      );
    },
  );
}

/// [idle], which gives way to [picking] in its place while songs are picked.
class SelectionSwap extends StatelessWidget {
  const SelectionSwap({
    super.key,
    required this.on,
    required this.idle,
    required this.picking,
    this.alignment = Alignment.center,
    this.idleGlass = true,
    this.pickingGlass = true,
    this.keep = false,
  });

  final bool on;
  final Widget idle;
  final Widget picking;
  final AlignmentGeometry alignment;

  /// See [SelectionFade.glass].
  final bool idleGlass;
  final bool pickingGlass;

  /// Whether the place stays as large as [idle], for nothing under it to move.
  final bool keep;

  @override
  Widget build(BuildContext context) {
    final other = SelectionFade(on: on, glass: pickingGlass, child: picking);
    return Stack(
      alignment: alignment,
      children: [
        SelectionFade(on: on, picking: false, glass: idleGlass, keep: keep, child: idle),
        if (keep) Positioned.fill(child: Align(alignment: alignment, child: other)) else other,
      ],
    );
  }
}

/// What cannot be picked while songs are: it steps back, and takes no touch. Also round a sliver, with [sliver].
class SelectionDim extends StatelessWidget {
  const SelectionDim({super.key, required this.on, this.sliver = false, required this.child});

  final bool on;
  final bool sliver;
  final Widget child;

  static const _seen = 0.4;

  @override
  Widget build(BuildContext context) {
    final duration = Motion.of(context, Motion.long);
    return ExcludeFocus(
      excluding: on,
      child: sliver
          ? SliverIgnorePointer(
              ignoring: on,
              sliver: SliverAnimatedOpacity(opacity: on ? _seen : 1, duration: duration, sliver: child),
            )
          : IgnorePointer(
              ignoring: on,
              child: AnimatedOpacity(opacity: on ? _seen : 1, duration: duration, child: child),
            ),
    );
  }
}

/// The end of a row that can be picked: its own buttons, and in their place, while songs are picked, a ring that fills. The
/// buttons keep their room, so nothing else in the row moves.
class SelectionMark extends StatelessWidget {
  const SelectionMark({super.key, required this.on, required this.picked, required this.child});

  final bool on;
  final bool picked;
  final Widget child;

  static const _size = 26.0;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SelectionProgress(
      on: on,
      child: child,
      builder: (context, t, child) => Stack(
        alignment: AlignmentDirectional.centerEnd,
        clipBehavior: Clip.none,
        children: [
          ExcludeFocus(
            excluding: on,
            child: ExcludeSemantics(
              excluding: on,
              child: Opacity(opacity: (1 - 2 * t).clamp(0, 1), child: child),
            ),
          ),
          if (t > 0.5)
            Opacity(
              opacity: (2 * t - 1).clamp(0, 1),
              child: SizedBox.square(
                dimension: 48,
                child: AnimatedSwitcher(
                  duration: Motion.of(context, Motion.quick),
                  child: Icon(
                    picked ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
                    key: ValueKey(picked),
                    size: _size,
                    color: picked ? p.primary : p.textTertiary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// How many songs are picked, on a capsule of glass: the cover of a page may be under it. Read out as it changes.
class SelectionCount extends StatelessWidget {
  const SelectionCount(this.selection, {super.key, this.glass = true});

  final SongSelection selection;

  /// Off on a page that keeps the top for itself, where nothing scrolls under it.
  final bool glass;

  static const _height = 40.0;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: selection,
    builder: (context, _) {
      final words = Semantics(
        liveRegion: true,
        child: Text(
          S.selectedCount(selection.count),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      );
      if (!glass) return words;
      return Glass(
        alone: true,
        live: true,
        pinned: true,
        borderRadius: BorderRadius.circular(_height / 2),
        child: SizedBox(
          height: _height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Center(widthFactor: 1, child: FittedBox(fit: BoxFit.scaleDown, child: words)),
          ),
        ),
      );
    },
  );
}

/// Picks every song of the list, or lets go of them all.
class SelectionAll extends StatelessWidget {
  const SelectionAll(this.selection, {super.key, this.live = true});

  final SongSelection selection;

  /// See [Glass.live]: over what scrolls.
  final bool live;

  static const _height = 48.0;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: selection,
    builder: (context, _) => TextButton(
      key: const ValueKey('select-all'),
      onPressed: selection.working ? null : selection.toggleAll,
      style: TextButton.styleFrom(
        minimumSize: const Size(_height, _height),
        maximumSize: const Size(double.infinity, _height),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        foregroundColor: context.palette.text,
        disabledForegroundColor: context.palette.textSecondary,
        backgroundColor: Colors.transparent,
        shape: const StadiumBorder(),
        splashFactory: NoSplash.splashFactory,
      ).copyWith(
        backgroundBuilder: (context, states, child) => Glass(
          alone: true,
          live: live,
          pinned: live,
          lifted: states.contains(WidgetState.pressed),
          squish: live,
          borderRadius: BorderRadius.circular(_height / 2),
          child: child ?? const SizedBox.shrink(),
        ),
      ),
      // As wide while it works as before
      child: Stack(
        alignment: Alignment.center,
        children: [
          Visibility.maintain(
            visible: !selection.working,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                selection.all ? S.selectNone : S.selectAll,
                maxLines: 1,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
          if (selection.working) const SizedBox.square(dimension: 20, child: Spinner()),
        ],
      ),
    ),
  );
}

/// The top of a list with no app bar of its own (Search, the queue) while songs are picked: the way out, how many are
/// picked, and all of them.
class SelectionBar extends StatelessWidget {
  const SelectionBar(this.selection, {super.key, this.floating = false});

  final SongSelection selection;

  /// Over what scrolls: each part is glass.
  final bool floating;

  static const height = 48.0;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Row(
      children: [
        IconButton(
          key: const ValueKey('select-close'),
          onPressed: selection.end,
          tooltip: S.selectClose,
          style: roundButtonStyle(context, size: height, live: floating, pinned: floating),
          icon: const Icon(CupertinoIcons.xmark, size: 18),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Align(
            // Where an app bar of this platform has its title, as on the pages that have one
            alignment: switch (Theme.of(context).platform) {
              TargetPlatform.iOS || TargetPlatform.macOS => Alignment.center,
              _ => AlignmentDirectional.centerStart,
            },
            child: SelectionCount(selection, glass: floating),
          ),
        ),
        const SizedBox(width: 8),
        SelectionAll(selection, live: floating),
      ],
    ),
  );
}

/// The one thing to do with the songs picked: a capsule of glass at the foot of the screen, as wide as its words, which take
/// the colour of the accent once there is a song. Not filled with it: Play is, on the same page.
class SelectionAction extends StatelessWidget {
  const SelectionAction(this.selection, {super.key, required this.height, this.alone = false});

  final SongSelection selection;

  /// Of the room it stands in the middle of: that of the tabs on a phone.
  final double height;

  /// With no [GlassLayer] above it, in the full player.
  final bool alone;

  static const _height = 50.0;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Center(
      child: ListenableBuilder(
        listenable: selection,
        builder: (context, _) {
          final p = context.palette;
          final ready = selection.count > 0;
          return Semantics(
            button: true,
            enabled: ready,
            child: Glass(
              alone: alone,
              live: alone,
              borderRadius: BorderRadius.circular(_height / 2),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: const ValueKey('select-add'),
                  onTap: ready ? () => addPicked(context, selection) : null,
                  child: SizedBox(
                    height: _height,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: TweenAnimationBuilder<Color?>(
                        tween: ColorTween(end: ready ? p.link : p.textSecondary),
                        duration: Motion.of(context, Motion.short),
                        builder: (context, color, _) => FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(CupertinoIcons.text_badge_plus, size: 20, color: color),
                              const SizedBox(width: 8),
                              Text(
                                S.addToPlaylist,
                                style: Theme.of(context).textTheme.titleMedium?.copyWith(color: color),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}
