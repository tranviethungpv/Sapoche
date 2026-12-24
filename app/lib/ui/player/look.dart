import 'package:flutter/widgets.dart';

import '../../data/app_settings.dart';
import 'parts.dart' show NowPlayingPanel;

/// What the middle button of the transport row looks like.
enum PlayDisc {
  /// A disc in the accent of the app.
  accent,

  /// A white disc with a dark glyph.
  white,

  /// The glyph alone.
  bare,
}

/// Which buttons the row of the full player holds.
enum ToolbarKind {
  /// Lyrics, the queue, the comments, the sleep timer and the output.
  all,

  /// Where the sound goes on the left, sharing and the queue on the right, as Spotify has them. Lyrics and comments are
  /// cards below the cover; the sleep timer and the comments are in the "…" too.
  face,

  /// Lyrics, then a pill of where the sound goes, the sleep timer and the comments, then the queue.
  plain,
}

/// The part of the full player's drawing that changes from one style to another. The places of the cover, the buttons
/// and the panels are the same in both styles on a screen on its side and in a roomy window; only what is in this
/// class differs there. The pieces the styles share read it from [PlayerLookScope].
class PlayerLook {
  const PlayerLook({
    required this.style,
    required this.coverRadius,
    required this.coverShrinks,
    required this.disc,
    required this.shuffleRepeat,
    required this.thinBar,
    required this.toolbar,
    required this.flatBackdrop,
    required this.bigLyrics,
    this.coverFlies = true,
    this.star = false,
    this.plus = false,
    this.rewindGlyphs = false,
  });

  final PlayerStyle style;

  /// Corner radius of the cover.
  final double coverRadius;

  /// Whether the cover grows and shrinks with playing and pausing.
  final bool coverShrinks;

  /// Whether the cover flies between the mini player and the full player as the sheet moves. False for the full cover,
  /// whose picture melts into the backdrop and must move with the page instead of a plain square standing in for it (but
  /// true in a big window, where its cover is a plain square: `fullCoverIsSquare`).
  final bool coverFlies;
  final PlayDisc disc;

  /// Whether shuffle and repeat are on the face of the player, either side of the play button.
  final bool shuffleRepeat;

  /// A thin seek bar with a round thumb.
  final bool thinBar;
  final ToolbarKind toolbar;

  /// One colour from the cover fading down to near black, standing still, in place of the colours that drift.
  final bool flatBackdrop;

  /// The words of the song a size larger.
  final bool bigLyrics;

  /// A star in place of the heart for keeping the song.
  final bool star;

  /// A plus in a ring for keeping the song, a tick once it is kept, which then opens the playlists to add it to.
  final bool plus;

  /// Previous and next drawn as a double triangle, the glyphs of rewinding and forwarding.
  final bool rewindGlyphs;

  static const spotify = PlayerLook(
    style: PlayerStyle.spotify,
    coverRadius: 6,
    coverShrinks: false,
    disc: PlayDisc.white,
    shuffleRepeat: true,
    thinBar: true,
    toolbar: ToolbarKind.all,
    flatBackdrop: true,
    bigLyrics: false,
    plus: true,
  );

  static const appleMusic = PlayerLook(
    style: PlayerStyle.appleMusic,
    coverRadius: 12,
    coverShrinks: true,
    disc: PlayDisc.bare,
    shuffleRepeat: false,
    thinBar: false,
    toolbar: ToolbarKind.plain,
    flatBackdrop: false,
    bigLyrics: true,
    coverFlies: false,
    star: true,
    rewindGlyphs: true,
  );

  /// This look with the cover drawn another way.
  PlayerLook copyWith({
    double? coverRadius,
    bool? coverShrinks,
    bool? coverFlies,
  }) => PlayerLook(
    style: style,
    coverRadius: coverRadius ?? this.coverRadius,
    coverShrinks: coverShrinks ?? this.coverShrinks,
    disc: disc,
    shuffleRepeat: shuffleRepeat,
    thinBar: thinBar,
    toolbar: toolbar,
    flatBackdrop: flatBackdrop,
    bigLyrics: bigLyrics,
    coverFlies: coverFlies ?? this.coverFlies,
    star: star,
    plus: plus,
    rewindGlyphs: rewindGlyphs,
  );

  static PlayerLook of(PlayerStyle style) => switch (style) {
    PlayerStyle.spotify => spotify,
    PlayerStyle.appleMusic => appleMusic,
  };
}

/// Hands the look of the player, and the way to open one of its panels, to the pieces under it. Without one above them
/// (the small player, a test of one piece) they are drawn as the full cover has them.
class PlayerLookScope extends InheritedWidget {
  const PlayerLookScope({
    super.key,
    required this.look,
    required this.onPanel,
    required super.child,
  });

  final PlayerLook look;

  /// Shows that panel, whatever is open.
  final ValueChanged<NowPlayingPanel> onPanel;

  static PlayerLook of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlayerLookScope>()?.look ??
      PlayerLook.appleMusic;

  static ValueChanged<NowPlayingPanel>? panelOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PlayerLookScope>()?.onPanel;

  @override
  bool updateShouldNotify(PlayerLookScope old) => look != old.look;
}
