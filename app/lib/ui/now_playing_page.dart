import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../data/app_settings.dart';
import '../data/calm.dart';
import '../data/models.dart';
import '../data/room_controller.dart';
import '../theme/palette.dart';
import '../theme/theme.dart';
import 'player/apple_music_player.dart';
import 'player/centred_player.dart';
import 'player/landscape_player.dart';
import 'player/look.dart';
import 'player/parts.dart';
import 'player/player_motion.dart';
import 'player/spotify_player.dart';
import 'player_sheet.dart';
import 'scope.dart';
import 'tv/tv.dart';
import 'tv/tv_player.dart';
import 'widgets/flat_backdrop.dart';
import 'widgets/player_backdrop.dart';
import 'widgets/reactions.dart';

/// The full player, a sheet over the whole window; on a window wider than it is tall, laid out on its side
/// ([LandscapePlayer]).
class NowPlayingPage extends StatelessWidget {
  const NowPlayingPage({super.key});

  /// Dark theme kept for the player while the app is in the light theme, built again only when the accent
  /// or effects level changes so `_BodyState._onCoverTheme` keeps its cached copy.
  static Color? _darkAccent;
  static EffectsLevel? _darkEffects;
  static ThemeData? _darkTheme;

  static ThemeData _darkFor(Color? accent, EffectsLevel effects) {
    if (_darkTheme != null &&
        _darkAccent == accent &&
        _darkEffects == effects) {
      return _darkTheme!;
    }
    _darkAccent = accent;
    _darkEffects = effects;
    return _darkTheme = buildTheme(
      Palette.forAccent(accent, Brightness.dark),
      effects: effects,
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    return ListenableBuilder(
      // The style has a notifier of its own (the accent, which the dark theme of the full cover is made in, is in the settings)
      listenable: Listenable.merge([
        settings,
        settings.playerStyleListenable,
        Calm.level,
      ]),
      builder: (context, _) {
        final style = settings.playerStyle;
        final appTheme = Theme.of(context);
        // Both styles always have white words and buttons on the deep colours of the cover, as Apple Music and Spotify
        // do: they read clearly over any cover even in the light theme
        Widget page = _PlayerPage(style: style, appTheme: appTheme);
        if (appTheme.brightness == Brightness.light) {
          page = Theme(
            data: _darkFor(settings.accent, Calm.level.value),
            child: page,
          );
        }
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: const SystemUiOverlayStyle(
            statusBarBrightness: Brightness.dark,
            statusBarIconBrightness: Brightness.light,
            systemNavigationBarIconBrightness: Brightness.light,
          ),
          child: page,
        );
      },
    );
  }
}

class _PlayerPage extends StatelessWidget {
  const _PlayerPage({required this.style, required this.appTheme});

  final PlayerStyle style;
  final ThemeData appTheme;

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.roomOf(context);
    final sheet = PlayerSheetScope.of(context);
    final body = ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final current = controller.snapshot.current;
        if (current == null) {
          // The queue emptied while the sheet was open
          WidgetsBinding.instance.addPostFrameCallback((_) => sheet.close());
          return const SizedBox.shrink();
        }
        return _Body(
          controller: controller,
          current: current,
          style: style,
          appTheme: appTheme,
        );
      },
    );

    return PlayerPull(
      child: KeyedSubtree(
        key: sheet.pageRoot,
        child: Scaffold(body: body),
      ),
    );
  }
}

/// How the player is laid out: upright, on its side with the cover at the left, or the full cover's one column in the
/// middle of a big window.
enum _Layout { upright, side, centred }

class _Body extends StatefulWidget {
  const _Body({
    required this.controller,
    required this.current,
    required this.style,
    required this.appTheme,
  });

  final RoomController controller;
  final QueueEntry current;
  final PlayerStyle style;

  /// The theme of the app outside the player, for the sheets and dialogs opened from it ([_PopupTheme]).
  final ThemeData appTheme;

  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> with TickerProviderStateMixin {
  RoomController get _c => widget.controller;

  /// The cover flying between its places when the player changes (`docs/plans/2026-12-22-player-motion.md`).
  late final _morph = CoverMorph(this);

  /// Runs for as long as a change does, to count its slow frames ([PlayerMotion.judge]).
  late final _sampler = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: PlayerMotion.coverMs),
  );
  late final _watch = FrameGapWatch(_sampler, 'change');
  final _root = GlobalKey();

  /// The parts of the player, without the colours behind them: what is kept as a picture when the phone turns.
  final _parts = GlobalKey();
  LeavingLayout? _leaving;

  /// A new one each time the panel or the layout's turn changes: what makes the player's parts move.
  int _epoch = 0;
  (NowPlayingPanel, _Layout)? _shape;
  Size? _size;

  /// Whether the last change was the phone turning, which lays the player out anew and fades it in.
  bool _turned = false;

  @override
  void dispose() {
    _watch.dispose();
    _sampler.dispose();
    _morph.dispose();
    super.dispose();
  }

  /// Called as the player is built: when the panel or the layout's turn changed, a new epoch, and at the full level the
  /// cover's place is taken now, while the old layout still stands, and its flight starts once the new one is laid out.
  void _changed(NowPlayingPanel panel, _Layout layout, Size size, bool tv) {
    final before = _shape;
    final oldSize = _size;
    _shape = (panel, layout);
    _size = size;
    if (before == null || before == _shape) return;
    // The lyrics and the queue of the cards come up over the face, which stays: nothing in it moves
    if (before.$2 == layout &&
        layout == _Layout.upright &&
        !tv &&
        widget.style == PlayerStyle.spotify &&
        SpotifyPlayer.rises(context) &&
        (SpotifyPlayer.isOver(panel) || SpotifyPlayer.isOver(before.$1))) {
      return;
    }
    _epoch++;
    _turned = before.$2 != layout;
    if (tv) return;
    final level = PlayerMotion.of(context);
    if (_turned && level != PlayerMotionLevel.none) _keepOld(level);
    if (level != PlayerMotionLevel.full) return;
    _sampler.forward(from: 0);
    // There the cover slides with the controls under it, as one column
    if (!_turned &&
        (layout == _Layout.centred ||
            layout == _Layout.side &&
                widget.style == PlayerStyle.spotify &&
                CardsLandscape.keepsFace(size))) {
      return;
    }
    final root = _root.currentContext?.findRenderObject();
    if (root is! RenderBox || !root.hasSize) return;
    _morph.capture(
      root,
      from: _turned ? oldSize : null,
      to: _turned ? size : null,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final root = _root.currentContext?.findRenderObject();
      if (!mounted || root is! RenderBox || !root.hasSize) return;
      _morph.land(root);
    });
  }

  /// The player as it was last drawn, for it to go out while the new layout comes in.
  void _keepOld(PlayerMotionLevel level) {
    final parts = _parts.currentContext?.findRenderObject();
    if (parts is! RenderRepaintBoundary || !parts.hasSize) return;
    try {
      _leaving = LeavingLayout(
        key: ValueKey(_epoch),
        image: parts.toImageSync(
          pixelRatio: MediaQuery.devicePixelRatioOf(context),
        ),
        size: parts.size,
        // A cover that only fades goes with the rest
        hole: level == PlayerMotionLevel.full ? _morph.placeIn(parts) : null,
        onGone: () {
          if (mounted) setState(() => _leaving = null);
        },
      );
    } on Object {
      PlayerMotion.skipped('old layout not drawn');
    }
  }

  ThemeData? _baseTheme;
  ThemeData? _coverTheme;

  /// The theme of the app with the quiet colours made for what is on a cover. Made again only when the app's own
  /// theme changes: a new one at every build would make everything under it build again.
  ThemeData _onCoverTheme(BuildContext context) {
    final base = Theme.of(context);
    if (!identical(base, _baseTheme)) {
      _baseTheme = base;
      _coverTheme = base.copyWith(
        extensions: [SapocheTheme(context.palette.onCover, flat: context.flat)],
      );
    }
    return _coverTheme!;
  }

  /// A second touch on the button of the panel that is open goes back to the cover. The panel is the sheet's, so that it
  /// stays through the turning of the phone, when the player is laid out upright and then on its side.
  void _show(NowPlayingPanel panel) {
    final shown = PlayerSheetScope.of(context).panel;
    shown.value = shown.value == panel ? NowPlayingPanel.cover : panel;
  }

  void _choose(NowPlayingPanel panel) =>
      PlayerSheetScope.of(context).panel.value = panel;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final style = PlayerLook.of(widget.style);
    final look =
        widget.style == PlayerStyle.appleMusic &&
            fullCoverIsSquare(media.size, media.padding)
        ? style.copyWith(coverFlies: true)
        : style;
    final shown = PlayerSheetScope.of(context).panel;
    // The full cover runs up under the status bar, whose icons are then on the picture: light ones
    final bleed =
        widget.style == PlayerStyle.appleMusic &&
        MediaQuery.orientationOf(context) == Orientation.portrait;
    final tv = TvScope.of(context);
    // On its side the player keeps clear of the system's bars and a notch itself, as the TV's does: the full cover runs
    // to the window's edge (a safe area pushed it in and left a seam on the TV, 2026-12-03)
    final wide =
        media.size.width > media.size.height &&
        media.size.width >= landscapeMinWidth;
    final layout = tv || !playerIsLandscape(media.size, media.padding)
        ? _Layout.upright
        : widget.style == PlayerStyle.appleMusic &&
              CentredFrame.fits(media.size, media.padding)
        ? _Layout.centred
        : _Layout.side;
    if (!tv && wide && layout == _Layout.upright) {
      tellLandscapeTooShort(media.size);
    }
    Widget player(NowPlayingPanel panel) => tv
        ? TvPlayer(
            controller: _c,
            current: widget.current,
            panel: panel,
            onPanel: _show,
            onChoose: _choose,
          )
        : layout == _Layout.centred
        ? CentredPlayer(
            controller: _c,
            current: widget.current,
            panel: panel,
            onPanel: _show,
            onChoose: _choose,
          )
        : layout == _Layout.side
        ? LandscapePlayer(
            controller: _c,
            current: widget.current,
            panel: panel,
            onPanel: _show,
            onChoose: _choose,
          )
        : switch (widget.style) {
      PlayerStyle.spotify => SpotifyPlayer(
        controller: _c,
        current: widget.current,
        panel: panel,
        onPanel: _show,
        onChoose: _choose,
      ),
      PlayerStyle.appleMusic => AppleMusicPlayer(
        controller: _c,
        current: widget.current,
        panel: panel,
        onPanel: _show,
        onChoose: _choose,
      ),
    };
    return ValueListenableBuilder<NowPlayingPanel>(
      valueListenable: shown,
      builder: (context, panel, _) {
        _changed(panel, layout, media.size, tv);
        return PlayerMotionScope(
          epoch: _epoch,
          morph: _morph,
          child: PlayerLookScope(
            look: look,
            onPanel: _choose,
            child: Stack(
              key: _root,
              fit: StackFit.expand,
              children: [
                // The colours drift while the song plays, as Apple Music's do
                if (look.flatBackdrop)
                  FlatBackdrop(coverUrl: widget.current.thumb)
                else
                  ListenableBuilder(
                    listenable: _c.playState,
                    builder: (context, _) => PlayerBackdrop(
                      coverUrl: widget.current.thumb,
                      moving: _c.isPlaying,
                    ),
                  ),
                // The safe area keeps the player clear of a notch at the side. Reactions in the room fly up over all of
                // it. What is on the colours of the cover is in the colours made for it (`Palette.onCover`), not in the
                // greys of a plain page
                Theme(
                  data: _onCoverTheme(context),
                  child: _PopupTheme(
                    // Plain-page theme matching the player's own brightness: dark glass over the dark full-cover player
                    // even when the app is light (light glass over a dark cover turns hazy and loses contrast), and the
                    // plain light theme for the cards
                    theme: Theme.of(context),
                    child: ReactionShower(
                      controller: _c,
                      // The TV player and the one on its side keep themselves clear of the system bars: their covers run
                      // to the edges
                      // Laid out anew when the phone turns: faded in under the cover flying to its new place
                      child: RepaintBoundary(
                        key: _parts,
                        child: EntranceFade(
                          key: ValueKey(layout),
                          animate: _turned && !tv,
                          child: tv || layout != _Layout.upright
                              ? player(panel)
                              // The cards keep clear of the bars themselves: their pages run under them
                              : widget.style == PlayerStyle.spotify
                              ? player(panel)
                              : SafeArea(top: !bleed, child: player(panel)),
                        ),
                      ),
                    ),
                  ),
                ),
                ?_leaving,
                // In the colours of what is under it: what stands on the cover flies with it
                if (!tv)
                  Theme(
                    data: _onCoverTheme(context),
                    child: CoverFlightLayer(morph: _morph),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Gives the sheets and dialogs opened from the player (sleep timer, song menu, members...) the theme of the app, light
/// or dark as it is set: a popup takes the themes around the button that opened it (`InheritedTheme.capture`), and the
/// dark theme of the full cover and the colours made for a cover are the player's, not theirs. Themes the player sets
/// further in, as the video's controls do, still come after this one.
class _PopupTheme extends InheritedTheme {
  const _PopupTheme({required this.theme, required super.child});

  final ThemeData theme;

  @override
  Widget wrap(BuildContext context, Widget child) =>
      Theme(data: theme, child: child);

  @override
  bool updateShouldNotify(_PopupTheme oldWidget) => theme != oldWidget.theme;
}
