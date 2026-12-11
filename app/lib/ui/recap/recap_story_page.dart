import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/models.dart';
import '../../data/recap/recap_info.dart' show RecapExtras;
import '../../data/recap/recap_report.dart';
import '../../data/recap/recap_story.dart';
import '../../data/recap/story_controller.dart';
import '../../data/recap/story_music.dart';
import '../scope.dart';
import '../../data/tv_mode.dart';
import '../../strings.dart';
import '../widgets/motion.dart';
import '../../data/recap/recap_share.dart';
import 'recap_share_sheet.dart';
import 'recap_story_cards.dart';

/// Whether a Story moves on by itself. A test or a screenshot sets it to false, to look at a card as long as it likes.
@visibleForTesting
bool recapStoryAutoplay = true;

/// How far down the card is pulled before letting go leaves, in px; a quick flick leaves from less.
const _leaveAt = 120.0;
const _flick = 700.0;

/// The Story: full-screen cards that follow one another, made from [report]. A touch on the right goes on, on the left goes
/// back, holding stops the clock, pulling down leaves. A card with a question waits for its answer.
///
/// Leaves with `true` when the person asks for the full list, and the page that opened it opens the list.
class RecapStoryScreen extends StatefulWidget {
  const RecapStoryScreen({
    super.key,
    required this.report,
    this.extras = RecapExtras.none,
    required this.onPlaySong,
    required this.onPlayTop,
    this.initialIndex = 0,
    this.autoplay,
  });

  final RecapReport report;

  /// What the report says that needs more than its rows (the albums), as it was when the Story was opened.
  final RecapExtras extras;

  /// Plays one song of the Story.
  final Future<void> Function(Track track) onPlaySong;

  /// Plays the best-heard list.
  final Future<void> Function() onPlayTop;

  /// The card it opens on; a test or a screenshot goes straight to one.
  final int initialIndex;

  /// Whether it moves on by itself; [recapStoryAutoplay] when null. Never on a TV nor with a screen reader.
  final bool? autoplay;

  @override
  State<RecapStoryScreen> createState() => _RecapStoryScreenState();
}

class _RecapStoryScreenState extends State<RecapStoryScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final RecapStoryController _story = RecapStoryController(
    RecapStory.build(widget.report, extras: widget.extras),
    index: widget.initialIndex,
  );
  /// The time a card stays. Not sped up when the system turns animations down (what a controller does unless it is told to
  /// keep to its time): this is a clock for reading, not a movement.
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
    animationBehavior: AnimationBehavior.preserve,
  );

  /// The stretches of songs that go with the cards; made once the scope is there.
  late final StoryMusic _music;

  /// The person stopped it with the button; a finger on the card holds it only while it stays there.
  bool _paused = false;

  /// The sheet to share a card is open over the Story: the clock waits for it.
  bool _sharing = false;
  bool _touching = false;
  bool _longPress = false;
  bool _foreground = true;
  bool _accessible = false;
  bool _ready = false;
  double _pull = 0;

  /// The card and the time it was set to stay for, as the clock was last set: when they change the clock starts over.
  (int, Duration?)? _armed;

  bool get _autoplay =>
      (widget.autoplay ?? recapStoryAutoplay) && !Tv.on.value && !_accessible;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _story.addListener(_changed);
    _clock.addStatusListener((status) {
      if (status == AnimationStatus.completed) _story.next();
    });
    final model = AppScope.of(context);
    _music = StoryMusic(story: _story, port: RoomStoryMusicPort(model.room), settings: model.settings);
    _story.logStarted(music: _music.enabled && _music.available);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _accessible = MediaQuery.accessibleNavigationOf(context);
    _ready = true;
    _arm();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _story.logClosed();
    _story.removeListener(_changed);
    _music.dispose();
    _story.dispose();
    _clock.dispose();
    super.dispose();
  }

  void _changed() {
    _arm();
    if (mounted) setState(() {});
  }

  /// Sets the clock to the card on show: from the start, for as long as the card stays.
  void _arm() {
    if (!_ready) return;
    final key = (_story.index, _story.hold);
    if (key != _armed) {
      _armed = key;
      _clock.stop();
      _clock.value = 0;
      if (key.$2 != null) _clock.duration = key.$2;
    }
    _sync();
  }

  /// Runs the clock when it is to run, stops it when it is not.
  void _sync() {
    final run =
        _autoplay &&
        _story.hold != null &&
        !_story.isLast &&
        !_paused &&
        !_sharing &&
        !_touching &&
        !_longPress &&
        _foreground;
    if (run && !_clock.isAnimating) _clock.forward();
    if (!run && _clock.isAnimating) _clock.stop();
    // The music follows the screen: not in the background, not while the person has stopped it or looks at the sheet to share,
    // not over a screen reader
    _music.setWanted(_foreground && !_paused && !_accessible && !_sharing);
  }

  void _close([bool seeAll = false]) =>
      Navigator.of(context).maybePop(seeAll ? true : null);

  void _go(bool forward) {
    HapticFeedback.selectionClick();
    forward ? _story.next() : _story.previous();
  }

  /// Opens the sheet that makes pictures of the Story: of the card on show, or (with [kind]) of the summary. The Story waits.
  Future<void> _share([ShareKind? kind]) async {
    _sharing = true;
    _sync();
    await showRecapShare(context, report: widget.report, kind: kind ?? shareKindForCard(_story.card), card: _story.card, story: _story);
    _sharing = false;
    if (mounted) _sync();
  }

  void _togglePause() => setState(() {
    _paused = !_paused;
    _sync();
  });

  /// Pulling the card down leaves, unless a finger is scratching (the foil takes the drag).
  bool get _canPull =>
      !(_story.card is StoryTopArtist && !_story.isRevealed(_story.card));

  @override
  Widget build(BuildContext context) {
    if (_story.cards.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _close());
      return const SizedBox.shrink();
    }
    final reduced = Motion.reduced(context);
    final ink = StoryInk.of(context, _story.index);
    final controls = Tv.on.value || _accessible;
    final actions = StoryActions(
      playSong: widget.onPlaySong,
      playTop: () async {
        await widget.onPlayTop();
        _close();
      },
      seeAll: () => _close(true),
      topSongs: widget.report.topSongs.length,
      share: Tv.on.value ? null : () => _share(ShareKind.summary),
    );
    final canShare = !Tv.on.value && cardIsShareable(_story.card, waiting: _story.waiting);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: ink.ground.last,
        body: CallbackShortcuts(
          bindings: {
            // A remote's arrows walk the buttons: only a keyboard moves the cards with them
            if (!Tv.on.value)
              const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                  _go(true),
            if (!Tv.on.value)
              const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                  _go(false),
          },
          // The place a keyboard's arrows are heard from; the buttons of a remote are what it walks, and this is not one of them
          child: Focus(
            autofocus: !Tv.on.value,
            skipTraversal: true,
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedSwitcher(
                  duration: Motion.of(context, Motion.short),
                  child: DecoratedBox(
                    key: ValueKey('ground-${_story.index}'),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: ink.ground,
                      ),
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
                SafeArea(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: Column(
                        children: [
                          _Segments(
                            story: _story,
                            clock: _clock,
                            still: reduced,
                          ),
                          _Header(
                            paused: _paused,
                            showPause: _autoplay,
                            music: _music,
                            onShare: canShare ? _share : null,
                            onPause: _togglePause,
                            onClose: _close,
                          ),
                          Expanded(
                            // Not a control to a screen reader: it has the buttons to go back and on (shown for it), and the card's own
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              excludeFromSemantics: true,
                              onTapDown: (_) {
                                _touching = true;
                                _sync();
                              },
                              onTapCancel: () {
                                _touching = false;
                                if (!_longPress) _sync();
                              },
                              onTapUp: (d) {
                                _touching = false;
                                // The left third goes back, the rest goes on
                                _go(d.localPosition.dx >= _cardWidth / 3);
                                _sync();
                              },
                              onLongPressStart: (_) {
                                _longPress = true;
                                _sync();
                              },
                              onLongPressEnd: (_) {
                                _longPress = false;
                                _touching = false;
                                _sync();
                              },
                              onVerticalDragUpdate: _canPull
                                  ? (d) => _pull += d.delta.dy
                                  : null,
                              onVerticalDragEnd: _canPull
                                  ? (d) {
                                      final leave =
                                          _pull > _leaveAt ||
                                          (d.primaryVelocity ?? 0) > _flick;
                                      _pull = 0;
                                      if (leave) _close();
                                    }
                                  : null,
                              onVerticalDragCancel: () => _pull = 0,
                              // The whole of the room under the bar is the card, whatever its writing is as wide as: a touch anywhere in it counts
                              child: SizedBox.expand(
                                child: LayoutBuilder(
                                  builder: (context, box) {
                                    _cardWidth = box.maxWidth;
                                    return AnimatedSwitcher(
                                      duration: Motion.of(
                                        context,
                                        Motion.short,
                                      ),
                                      child: KeyedSubtree(
                                        key: ValueKey('card-${_story.index}'),
                                        // As wide as the room: a card of short lines would stand in the middle of it
                                        child: SizedBox.expand(
                                          child: StoryCardView(
                                            card: _story.card,
                                            story: _story,
                                            ink: ink,
                                            actions: actions,
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                          if (controls) _Controls(story: _story, onGo: _go),
                        ],
                      ),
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

  double _cardWidth = 0;
}

/// One bar for each card: the ones gone by full, the one on show filling as the clock runs, the ones to come empty.
class _Segments extends StatelessWidget {
  const _Segments({
    required this.story,
    required this.clock,
    required this.still,
  });

  final RecapStoryController story;
  final AnimationController clock;

  /// With motion turned down the bar on show is full at once instead of filling.
  final bool still;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Semantics(
        container: true,
        label: S.storyProgress(story.index + 1, story.cards.length),
        child: ExcludeSemantics(
          child: Row(
            children: [
              for (final i in List.generate(story.cards.length, (i) => i)) ...[
                if (i > 0) const SizedBox(width: 3),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: SizedBox(
                      height: 3,
                      child: ColoredBox(
                        color: StoryInk.fill,
                        child: i < story.index || (i == story.index && still)
                            ? const ColoredBox(color: StoryInk.text)
                            : i == story.index
                            ? AnimatedBuilder(
                                animation: clock,
                                builder: (context, _) => FractionallySizedBox(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: clock.value,
                                  child: const ColoredBox(color: StoryInk.text),
                                ),
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.paused,
    required this.showPause,
    required this.music,
    required this.onShare,
    required this.onPause,
    required this.onClose,
  });

  final bool paused;
  final bool showPause;

  /// The music of the cards; its button shows while there is music to turn off or on.
  final StoryMusic music;

  /// Opens the way to share the card on show; null when it cannot be shared (a TV, a question not answered yet).
  final VoidCallback? onShare;
  final VoidCallback onPause;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 2, 4, 0),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        if (onShare != null)
          IconButton(
            key: const ValueKey('story-share'),
            tooltip: S.storyShare,
            color: StoryInk.text,
            icon: const Icon(CupertinoIcons.share),
            onPressed: onShare,
          ),
        ListenableBuilder(
          listenable: music,
          builder: (context, _) => !music.available
              ? const SizedBox.shrink()
              : IconButton(
                  key: const ValueKey('story-music'),
                  tooltip: music.enabled ? S.storyMusicOff : S.storyMusicOn,
                  color: StoryInk.text,
                  icon: Icon(music.enabled ? CupertinoIcons.speaker_2_fill : Icons.volume_off_rounded),
                  onPressed: () => music.setEnabled(!music.enabled),
                ),
        ),
        if (showPause)
          IconButton(
            key: const ValueKey('story-pause'),
            tooltip: paused ? S.storyResume : S.storyPause,
            color: StoryInk.text,
            icon: Icon(paused ? CupertinoIcons.play_fill : CupertinoIcons.pause_fill),
            onPressed: onPause,
          ),
        IconButton(
          key: const ValueKey('story-close'),
          tooltip: S.storyClose,
          color: StoryInk.text,
          icon: const Icon(CupertinoIcons.xmark),
          onPressed: onClose,
        ),
      ],
    ),
  );
}

/// Buttons to go back and on, for where a touch on the side of the card cannot be made (a remote, a screen reader).
class _Controls extends StatelessWidget {
  const _Controls({required this.story, required this.onGo});

  final RecapStoryController story;
  final void Function(bool forward) onGo;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          key: const ValueKey('story-prev'),
          tooltip: S.storyPrevious,
          color: StoryInk.text,
          iconSize: 32,
          icon: const Icon(Icons.chevron_left_rounded),
          onPressed: story.isFirst ? null : () => onGo(false),
        ),
        const SizedBox(width: 24),
        IconButton(
          key: const ValueKey('story-next'),
          tooltip: S.storyNext,
          color: StoryInk.text,
          iconSize: 32,
          icon: const Icon(CupertinoIcons.chevron_right),
          onPressed: story.isLast ? null : () => onGo(true),
        ),
      ],
    ),
  );
}
