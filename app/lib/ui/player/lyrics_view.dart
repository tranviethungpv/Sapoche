import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

import '../../data/app_settings.dart' show PlayerStyle;
import '../../data/calm.dart';
import '../../data/models.dart';
import '../../data/music_models.dart';
import '../../data/room_controller.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import '../scope.dart';
import '../tv/tv.dart' show TvScope;
import '../widgets/low_rate_timer.dart';
import 'look.dart';
import 'player_message.dart';
import '../widgets/motion.dart';
import '../widgets/spinner.dart';

/// The words of the song. With times they run along with the music like in Apple Music: the line being sung is
/// bright and stays where the eye is, and a touch on a line jumps the song there.
class LyricsView extends StatefulWidget {
  const LyricsView({
    super.key,
    required this.controller,
    required this.track,
    this.onCard = false,
  });

  final RoomController controller;
  final Track track;

  /// On the colour of a card (`CoverGlow.forCard`): the lines are white once sung and black before, none of them dimmed.
  final bool onCard;

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> {
  Future<Lyrics?>? _lyrics;
  String? _for;

  void _load() {
    _for = widget.track.videoId;
    _lyrics = AppScope.of(context).music.lyrics(widget.track);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_lyrics == null) _load();
  }

  @override
  void didUpdateWidget(LyricsView old) {
    super.didUpdateWidget(old);
    if (widget.track.videoId != _for) _load();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Lyrics?>(
      key: ValueKey(_for),
      future: _lyrics,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: Spinner());
        }
        if (snapshot.hasError) {
          return PlayerMessage(
            icon: Icons.cloud_off_rounded,
            text: S.lyricsFailed,
            action: S.tryAgain,
            onAction: () => setState(_load),
          );
        }
        final lyrics = snapshot.data;
        if (lyrics == null) {
          return PlayerMessage(icon: CupertinoIcons.quote_bubble, text: S.noLyrics);
        }
        return _Reading(
          controller: widget.controller,
          child: lyrics.synced
              ? _SyncedLyrics(
                  controller: widget.controller,
                  lyrics: lyrics,
                  onCard: widget.onCard,
                )
              : _PlainLyrics(text: lyrics.plain ?? ''),
        );
      },
    );
  }
}

/// Words on screen that somebody reads: while they are, with the app in front and the music playing, the screen stays
/// on ([RoomController.setLyricsSeen]). A song with no words, or words still on their way, keeps nothing on. The open
/// player is the only place this is built: a closed one is taken out of the tree.
class _Reading extends StatefulWidget {
  const _Reading({required this.controller, required this.child});

  final RoomController controller;
  final Widget child;

  @override
  State<_Reading> createState() => _ReadingState();
}

class _ReadingState extends State<_Reading> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tell(WidgetsBinding.instance.lifecycleState);
  }

  @override
  void didUpdateWidget(_Reading old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.setLyricsSeen(this, false);
      _tell(WidgetsBinding.instance.lifecycleState);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.setLyricsSeen(this, false);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _tell(state);

  /// As for a picture: a control centre or a call coming in leaves the app inactive for a moment, still seen.
  void _tell(AppLifecycleState? state) => widget.controller.setLyricsSeen(
    this,
    state == null ||
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive,
  );

  @override
  Widget build(BuildContext context) => widget.child;
}

class _PlainLyrics extends StatelessWidget {
  const _PlainLyrics({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 40),
      child: Text(
        text,
        style:
            (PlayerLookScope.of(context).bigLyrics
                    ? Theme.of(context).textTheme.headlineSmall
                    : Theme.of(context).textTheme.titleLarge)
                ?.copyWith(fontWeight: FontWeight.w600, height: 1.5),
      ),
    );
  }
}

class _SyncedLyrics extends StatefulWidget {
  const _SyncedLyrics({
    required this.controller,
    required this.lyrics,
    required this.onCard,
  });

  final RoomController controller;
  final Lyrics lyrics;
  final bool onCard;

  @override
  State<_SyncedLyrics> createState() => _SyncedLyricsState();
}

class _SyncedLyricsState extends State<_SyncedLyrics> {
  /// A line lights up a little before it is sung, as the eye needs the time to read it.
  static const _leadMs = 250;

  /// After the person scrolls by hand the view leaves them alone for this long.
  static const _handOffMs = 4000;

  late final LowRateTimer _ticker = LowRateTimer(
    Waits.beat,
    _update,
  );
  late final _keys = List.generate(
    widget.lyrics.lines.length,
    (_) => GlobalKey(),
  );
  int? _active;
  DateTime _scrolledAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// The person is reading ahead or back: every line is as sharp as the next until the view follows the song again.
  bool _byHand = false;

  RoomController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _c.player.addListener(_sync);
    _c.addListener(_sync);
    _sync();
    // The first look puts the line being sung in place at once
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow(jump: true));
  }

  @override
  void dispose() {
    _c.player.removeListener(_sync);
    _c.removeListener(_sync);
    _ticker.dispose();
    super.dispose();
  }

  void _sync() {
    _ticker.run(_c.player.value.playing);
    _update();
  }

  void _update() {
    if (!mounted) return;
    final line = widget.lyrics.lineAt(_c.positionMs() + _leadMs);
    if (line == _active) return;
    setState(() => _active = line);
    _follow();
  }

  void _follow({bool jump = false}) {
    final line = _active;
    if (line == null || !mounted) return;
    if (DateTime.now().difference(_scrolledAt).inMilliseconds < _handOffMs) {
      return;
    }
    if (_byHand) setState(() => _byHand = false);
    final context = _keys[line].currentContext;
    if (context == null) return;
    Scrollable.ensureVisible(
      context,
      alignment: 0.3,
      duration: jump ? Duration.zero : const Duration(milliseconds: Motion.spring),
      curve: Motion.smooth,
    );
  }

  /// The size of the lines of the full cover in a panel of [box]: Apple Music's, measured by the height of its capitals
  /// (26 pt on an iPhone, 33.5 on an iPad, `docs/systems/ui-apple.md`). Less where the panel is narrow or low.
  @visibleForTesting
  static double bigSize(Size box) {
    final wide = box.width < 370
        ? 36 * box.width / 370
        : math.min(46.0, 36 + (box.width - 370) * 10 / 210);
    return math.max(28, math.min(wide, box.height * 0.11));
  }

  @override
  Widget build(BuildContext context) => !PlayerLookScope.of(context).bigLyrics
      ? _page(context, null)
      : LayoutBuilder(
          // Words this large need less of what the phone's own text size adds, or a long one breaks in the middle
          builder: (context, box) => MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.5,
            child: Builder(
              builder: (context) => _page(context, bigSize(box.biggest)),
            ),
          ),
        );

  Widget _onCard(int i, TextStyle? style) {
    final color = _active != null && i <= _active! ? Colors.white : Colors.black;
    final text = widget.lyrics.lines[i].text;
    return text.isEmpty
        ? Icon(CupertinoIcons.ellipsis, color: color)
        : AnimatedDefaultTextStyle(
            style: (style ?? const TextStyle()).copyWith(color: color),
            duration: Motion.of(context, Motion.medium),
            child: Text(text),
          );
  }

  /// The lines, [big] high or as the theme has them.
  Widget _page(BuildContext context, double? big) {
    final p = context.palette;
    final style = Theme.of(context).textTheme.headlineSmall?.copyWith(
      fontWeight: FontWeight.w800,
      height: big == null ? 1.25 : 1.2,
      fontSize: big,
      letterSpacing: big == null ? null : big * -0.02,
    );
    final lines = widget.lyrics.lines;
    // The full cover blurs the lines the more, the further they are from the one being sung, as Apple Music does; not
    // on a TV, nor where the effects are lightened: each line is a layer of its own
    final deep =
        PlayerLookScope.of(context).style == PlayerStyle.appleMusic &&
        !TvScope.of(context);
    return NotificationListener<UserScrollNotification>(
      onNotification: (n) {
        if (n.direction != ScrollDirection.idle) {
          _scrolledAt = DateTime.now();
          if (!_byHand) setState(() => _byHand = true);
        }
        return false;
      },
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          4,
          24,
          4,
          MediaQuery.sizeOf(context).height * 0.4,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < lines.length; i++)
              GestureDetector(
                key: _keys[i],
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  // Seeking is a deliberate act: the view follows it at once
                  _scrolledAt = DateTime.fromMillisecondsSinceEpoch(0);
                  _c.seek(lines[i].ms);
                },
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    vertical: big == null ? 9 : big * 0.3,
                  ),
                  child: widget.onCard ? _onCard(i, style) : _Distance(
                    from: _active == null ? null : (i - _active!).abs(),
                    deep: deep && !_byHand,
                    child: lines[i].text.isEmpty
                        ? Icon(CupertinoIcons.ellipsis, color: p.text)
                        : Text(lines[i].text, style: style),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A line of the lyrics as far [from] the one being sung as it is: that one bright, the others dim, and with [deep] the
/// dimmer and the more blurred the further they are.
class _Distance extends StatelessWidget {
  const _Distance({required this.from, required this.deep, required this.child});

  /// How many lines away; null before the first is sung.
  final int? from;
  final bool deep;
  final Widget child;

  /// Lines this far away are off the screen: they are not worth a layer.
  static const _seen = 14;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: Calm.on,
    child: child,
    builder: (context, calm, child) {
      final from = this.from;
      final blurs = deep && !calm && from != null;
      final duration = Motion.of(context, Motion.long);
      final line = AnimatedOpacity(
        opacity: from == 0
            ? 1
            : blurs
            ? math.max(0.32, 0.6 - 0.06 * from)
            : 0.55,
        duration: duration,
        child: child,
      );
      if (!deep && !blurs) return line;
      return TweenAnimationBuilder<double>(
        tween: Tween(
          end: blurs && from <= _seen ? math.min(0.8 * from, 3.6) : 0.0,
        ),
        duration: duration,
        child: line,
        builder: (context, sigma, child) => ImageFiltered(
          enabled: sigma > 0.1,
          imageFilter: ui.ImageFilter.blur(
            sigmaX: sigma,
            sigmaY: sigma,
            tileMode: TileMode.decal,
          ),
          child: child,
        ),
      );
    },
  );
}
