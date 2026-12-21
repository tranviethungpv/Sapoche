import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../data/app_log.dart';
import '../../data/app_settings.dart' show PlayerStyle;
import '../../data/models.dart';
import '../../data/room_controller.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import '../connect_ui.dart';
import '../player_sheet.dart';
import '../widgets/artwork.dart';
import '../widgets/edge_fade.dart';
import '../widgets/playback_bar.dart';
import '../widgets/volume_bar.dart';
import '../widgets/whole_pixel_clip.dart';
import 'apple_music_player.dart' show FullCoverPicture, PlayerQuality;
import 'comments_view.dart';
import 'look.dart';
import 'lyrics_ticker.dart';
import 'lyrics_view.dart';
import 'parts.dart';
import 'spotify_player.dart' show PlayerCards, PlayingFromLine;
import 'up_next_view.dart';

/// How big the window of a player on its side is: a phone (S), a tablet or a small window (M), a wide computer
/// screen (L), which has a third column.
enum LandscapeTier { s, m, l }

/// The narrowest a player on its side is laid out across: narrower, the upright player is drawn.
const landscapeMinWidth = 560.0;

/// The least height a player on its side needs inside the system's bars for its column of controls; shorter, the
/// upright player (its small form) is drawn.
const landscapeMinHeight = 280.0;

/// Whether a full player of [size], [padding] taken by the system's bars and a notch, is laid out on its side.
bool playerIsLandscape(Size size, EdgeInsets padding) =>
    size.width > size.height &&
    size.width >= landscapeMinWidth &&
    size.height - padding.vertical >= landscapeMinHeight;

LandscapeTier landscapeTierFor(Size size) {
  if (size.height < 480) return LandscapeTier.s;
  if (size.width >= 1366 &&
      size.height >= 700 &&
      size.width / size.height >= 1.5) {
    return LandscapeTier.l;
  }
  return LandscapeTier.m;
}

/// [value] on a whole number of device pixels. A box that stands or ends part-way through a pixel row or column leaves
/// that row partly drawn, and under a mask it shows as a thin line (the Tab S7 and the docked card of 1.51).
double snapToPixels(double value, double ratio) =>
    (value * ratio).roundToDouble() / ratio;

Rect snapRect(Rect r, double ratio) => Rect.fromLTRB(
  snapToPixels(r.left, ratio),
  snapToPixels(r.top, ratio),
  snapToPixels(r.right, ratio),
  snapToPixels(r.bottom, ratio),
);

/// The window of a player on its side: its tier, its margins and the room inside the system's bars and those margins.
class LandscapeFrame {
  LandscapeFrame(this.size, this.padding) : tier = landscapeTierFor(size);

  final Size size;
  final EdgeInsets padding;
  final LandscapeTier tier;

  double get margin => switch (tier) {
    LandscapeTier.s => 16,
    LandscapeTier.m => 40,
    LandscapeTier.l => 56,
  };

  double get vertical => switch (tier) {
    LandscapeTier.s => 12,
    LandscapeTier.m => 32,
    LandscapeTier.l => 48,
  };

  /// The space between two columns.
  double get gap => switch (tier) {
    LandscapeTier.s => 24,
    LandscapeTier.m => 48,
    LandscapeTier.l => 56,
  };

  Rect get content => Rect.fromLTRB(
    padding.left + margin,
    padding.top + vertical,
    size.width - padding.right - margin,
    size.height - padding.bottom - vertical,
  );
}

/// Where the classic player on its side puts its parts.
class ClassicLandscape {
  const ClassicLandscape({
    required this.cover,
    required this.controls,
    this.side,
    required this.panelInCover,
  });

  /// The cover, or the picture, or the panel that takes the cover's place.
  final Rect cover;
  final Rect controls;

  /// The third column: always on a wide screen, and from 1100 dp for a panel that is open.
  final Rect? side;

  /// A panel stands where the cover was, and a small cover goes above the title.
  final bool panelInCover;

  factory ClassicLandscape.of(
    LandscapeFrame f, {
    required bool panel,
    required bool video,
    required bool inRoom,
    required double ratio,
  }) {
    final c = f.content;
    final u = c.width, v = c.height, g = f.gap;
    final tier = f.tier;
    final sideOn =
        tier == LandscapeTier.l ||
        (tier == LandscapeTier.m && f.size.width >= 1100 && panel);
    final side = !sideOn
        ? 0.0
        : tier == LandscapeTier.l
        ? (u * 0.24).clamp(320.0, 400.0)
        : (u * 0.3).clamp(320.0, 400.0);
    final uc = u - (sideOn ? side + g : 0);
    final ctl = switch (tier) {
      LandscapeTier.s => (uc * 0.46).clamp(260.0, 380.0),
      LandscapeTier.m => (uc * 0.42).clamp(300.0, 440.0),
      LandscapeTier.l => (uc * 0.38).clamp(300.0, 400.0),
    };
    final cap = tier == LandscapeTier.l
        ? 720.0
        : (f.size.height * 0.62).clamp(520.0, 680.0);
    final minCtl =
        (tier == LandscapeTier.s ? 270.0 : 400.0) + (inRoom ? 44 : 0);
    double aw, ah;
    if (video) {
      aw = math.max(0.0, math.min(uc - ctl - g, v * 16 / 9));
      ah = aw * 9 / 16;
    } else {
      aw = math.max(0.0, math.min(math.min(v, uc - ctl - g), cap));
      ah = aw;
    }
    final ctlH = math.min(v, math.max(video ? math.min(v, 420.0) : ah, minCtl));
    final comp = aw + g + ctl + (sideOn ? g + side : 0);
    final block = math.min(v, math.max(math.max(ah, ctlH), 420.0));
    final x = c.left + (u - comp) / 2;
    final inCover = panel && !sideOn;
    return ClassicLandscape(
      cover: snapRect(
        inCover
            ? Rect.fromLTWH(x, c.top, aw, v)
            : Rect.fromLTWH(x, c.top + (v - ah) / 2, aw, ah),
        ratio,
      ),
      // With a panel in the cover's place the column has all the height, for the small cover over the song
      controls: snapRect(
        inCover
            ? Rect.fromLTWH(x + aw + g, c.top, ctl, v)
            : Rect.fromLTWH(x + aw + g, c.top + (v - ctlH) / 2, ctl, ctlH),
        ratio,
      ),
      // As tall as the cover and the controls, top and foot in line with them, so that the three columns are one block
      side: sideOn
          ? snapRect(
              Rect.fromLTWH(
                x + aw + g + ctl + g,
                c.top + (v - block) / 2,
                side,
                block,
              ),
              ratio,
            )
          : null,
      panelInCover: inCover,
    );
  }
}

/// Where the player of cards on its side puts the face of the song and the cards.
class CardsLandscape {
  const CardsLandscape({
    required this.face,
    required this.cards,
    required this.twoColumns,
  });

  final Rect face;

  /// The cards, or the panel opened from one of them.
  final Rect cards;
  final bool twoColumns;

  factory CardsLandscape.of(
    LandscapeFrame f, {
    required bool inRoom,
    required double ratio,
  }) {
    final c = f.content;
    final u = c.width, v = c.height, g = f.gap;
    if (f.tier == LandscapeTier.s || f.size.width < 900) {
      // A phone: a short face at the left, the cards beside it
      final fw = (u * 0.46).clamp(300.0, 380.0);
      return CardsLandscape(
        face: snapRect(Rect.fromLTWH(c.left, c.top, fw, v), ratio),
        cards: snapRect(
          Rect.fromLTRB(c.left + fw + g, c.top, c.right, c.bottom),
          ratio,
        ),
        twoColumns: false,
      );
    }
    // The face stands upright as on a phone held up: as wide as the cover the height leaves it
    final l = f.tier == LandscapeTier.l;
    final faceControls = 340.0 + (inRoom ? 56 : 0);
    final cap = l ? 600.0 : (f.size.height * 0.6).clamp(420.0, 600.0);
    final fw = math
        .min(math.max(v - 52 - faceControls - 16, 0.0), cap)
        .clamp(360.0, 600.0);
    final cardsW = math.min(u - fw - g, l ? 840.0 : 600.0);
    final x = c.left + (u - (fw + g + cardsW)) / 2;
    return CardsLandscape(
      face: snapRect(Rect.fromLTWH(x, c.top, fw, v), ratio),
      cards: snapRect(Rect.fromLTWH(x + fw + g, c.top, cardsW, v), ratio),
      twoColumns: cardsW >= 640,
    );
  }
}

/// Where the player of the full cover on its side puts its parts.
class FullLandscape {
  const FullLandscape({
    required this.bleed,
    required this.controls,
    required this.over,
    required this.picture,
    this.side,
  });

  /// The cover from the left edge of the window, top to foot, melting into the colours at its right.
  final Rect bleed;
  final Rect controls;

  /// Where a panel stands over the blurred cover.
  final Rect over;

  /// Where the picture of a video stands over the blurred cover.
  final Rect picture;

  /// The lyrics of a wide screen.
  final Rect? side;

  factory FullLandscape.of(LandscapeFrame f, {required double ratio}) {
    final c = f.content;
    final u = c.width, g = f.gap;
    final l = f.tier == LandscapeTier.l;
    final side = l ? (u * 0.27).clamp(340.0, 480.0) : 0.0;
    final b = math.min(f.size.height, f.size.width * (l ? 0.36 : 0.5));
    final start = b + g;
    final end = c.right - (l ? side + g : 0);
    final ctl = math.min(
      end - start,
      f.tier == LandscapeTier.s ? 380.0 : 440.0,
    );
    final over = Rect.fromLTRB(c.left, c.top, b - 24, c.bottom);
    final pw = math.max(0.0, b - c.left - 16);
    final ph = math.min(pw * 9 / 16, c.height);
    return FullLandscape(
      // To the window's own foot, which is a whole pixel; its right edge, where the mask melts it away, on one too
      bleed: Rect.fromLTRB(0, 0, snapToPixels(b, ratio), f.size.height),
      controls: snapRect(
        Rect.fromLTWH(start + (end - start - ctl) / 2, c.top, ctl, c.height),
        ratio,
      ),
      over: snapRect(over, ratio),
      picture: snapRect(
        Rect.fromLTWH(c.left, (f.size.height - ph) / 2, ph * 16 / 9, ph),
        ratio,
      ),
      side: l
          ? snapRect(
              Rect.fromLTWH(c.right - side, c.top, side, c.height),
              ratio,
            )
          : null,
    );
  }
}

/// The last layout told to the diary, so that one is written only when it changes.
String? _told;

void _tell(LandscapeFrame f, PlayerStyle style, String side) {
  final line =
      'player landscape: tier=${f.tier.name.toUpperCase()} look=${_lookName(style)} '
      '${f.size.width.round()}x${f.size.height.round()} side=$side';
  if (line == _told) return;
  _told = line;
  AppLog.k('ui', line);
}

String? _toldShort;

/// Said when a window on its side is too short for the controls and the upright player is drawn.
void tellLandscapeTooShort(Size size) {
  final line =
      'player landscape too short: ${size.width.round()}x${size.height.round()}, using the upright player';
  if (line == _toldShort) return;
  _toldShort = line;
  AppLog.w('ui', line);
}

String _lookName(PlayerStyle style) => switch (style) {
  PlayerStyle.classic => 'classic',
  PlayerStyle.spotify => 'cards',
  PlayerStyle.appleMusic => 'full',
};

/// The full player on a screen wider than it is tall: the cover at the left and the song's controls at the right, laid
/// out for a phone on its side, a tablet or a computer, in the manner of each style (`docs/plans/2026-12-21-landscape-player.md`).
/// A panel never takes the cover away: it takes its place with a small cover above the title, a third column, the
/// place of the cards, or lies over the blurred full cover.
class LandscapePlayer extends StatelessWidget {
  const LandscapePlayer({
    super.key,
    required this.controller,
    required this.current,
    required this.panel,
    required this.onPanel,
    required this.onChoose,
  });

  final RoomController controller;
  final QueueEntry current;
  final NowPlayingPanel panel;
  final ValueChanged<NowPlayingPanel> onPanel;
  final ValueChanged<NowPlayingPanel> onChoose;

  @override
  Widget build(BuildContext context) {
    final look = PlayerLookScope.of(context);
    final padding = MediaQuery.paddingOf(context);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        final frame = LandscapeFrame(box.biggest, padding);
        return switch (look.style) {
          PlayerStyle.classic => _Classic(
            player: this,
            frame: frame,
            ratio: ratio,
          ),
          PlayerStyle.spotify => _Cards(
            player: this,
            frame: frame,
            ratio: ratio,
          ),
          PlayerStyle.appleMusic => _Full(
            player: this,
            frame: frame,
            ratio: ratio,
          ),
        };
      },
    );
  }
}

/// A rectangle of the window as a place in a [Stack].
Widget _at(Rect r, Widget child) => Positioned(
  left: r.left,
  top: r.top,
  width: r.width,
  height: r.height,
  child: child,
);

/// The song's controls under one another, shrunk as a whole rather than spilling when the text is large.
/// [above] takes the height [foot] leaves it; [foot] is given no more than all of it, so that a [_fitted] in it shrinks
/// rather than spills.
Widget _overFoot(Widget above, Widget foot) => LayoutBuilder(
  builder: (context, box) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(child: above),
      ConstrainedBox(
        constraints: BoxConstraints(maxHeight: box.maxHeight),
        child: foot,
      ),
    ],
  ),
);

Widget _fitted(double width, List<Widget> children) => FittedBox(
  fit: BoxFit.scaleDown,
  alignment: Alignment.bottomCenter,
  child: SizedBox(
    width: width,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  ),
);

/// What a panel holds: the lyrics (fading out at the top and the foot), the queue or the comments.
Widget _panelBody(
  RoomController c,
  QueueEntry current,
  NowPlayingPanel panel,
) => switch (panel) {
  NowPlayingPanel.comments => CommentsView(controller: c, track: current),
  NowPlayingPanel.upNext || NowPlayingPanel.cover => UpNextView(controller: c),
  NowPlayingPanel.lyrics => EdgeFade(
    top: 24,
    bottom: 28,
    child: LyricsView(controller: c, track: current),
  ),
};

/// What the third column of a wide screen holds, straight on the colours of the player with no card round it: the
/// queue in its column form, the lyrics under their name, or the comments.
Widget _sideBody(
  BuildContext context,
  RoomController c,
  QueueEntry current,
  NowPlayingPanel panel,
) => switch (panel) {
  NowPlayingPanel.comments => CommentsView(controller: c, track: current),
  NowPlayingPanel.upNext ||
  NowPlayingPanel.cover => UpNextView(controller: c, column: true),
  NowPlayingPanel.lyrics => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      // The height of the head of the queue, whose buttons are 48 high, so the column does not jump between the two
      Container(
        constraints: const BoxConstraints(minHeight: 48),
        alignment: AlignmentDirectional.centerStart,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
        margin: const EdgeInsets.only(bottom: 8),
        child: Semantics(
          header: true,
          child: Text(
            S.lyrics,
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
      ),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: EdgeFade(
            top: 40,
            bottom: 40,
            child: LyricsView(controller: c, track: current),
          ),
        ),
      ),
    ],
  ),
};

/// The cover in small and sharp while a panel has the place of the big one: a touch on it brings the big one back.
Widget _backToCover(
  QueueEntry current,
  double side,
  double radius,
  VoidCallback onTap,
) => Semantics(
  button: true,
  label: S.showCover,
  excludeSemantics: true,
  child: GestureDetector(
    onTap: onTap,
    child: Artwork(url: current.thumb, size: side, radius: radius, sharp: true),
  ),
);

/// A panel on a flat surface of its own: its name at the top (the buttons that choose it are in the row of icons), and
/// in the cards' style a way back to the cards.
class _PanelCard extends StatelessWidget {
  const _PanelCard({
    required this.controller,
    required this.current,
    required this.panel,
    required this.small,
    this.onBack,
  });

  final RoomController controller;
  final QueueEntry current;
  final NowPlayingPanel panel;
  final bool small;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final radius = small ? 16.0 : 22.0;
    // The queue and the comments have a heading of their own
    final titled = panel == NowPlayingPanel.lyrics;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.text.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (titled || onBack != null)
            Padding(
              padding: EdgeInsets.fromLTRB(
                small ? 16 : 22,
                small ? 8 : 14,
                small ? 6 : 12,
                4,
              ),
              child: Row(
                children: [
                  if (!titled)
                    const Spacer()
                  else
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          S.lyrics,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: (small ? theme.titleMedium : theme.titleLarge)
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  if (onBack != null)
                    TextButton(
                      onPressed: onBack,
                      style: TextButton.styleFrom(
                        foregroundColor: p.text,
                        minimumSize: const Size(48, 48),
                      ),
                      child: Text(S.showLess),
                    ),
                ],
              ),
            ),
          Expanded(
            child: ClipRRect(
              borderRadius: titled || onBack != null
                  ? BorderRadius.vertical(bottom: Radius.circular(radius))
                  : BorderRadius.circular(radius),
              // The lyrics are bare lines: the card gives them its margins
              child: titled
                  ? Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: small ? 16 : 22,
                      ),
                      child: _panelBody(controller, current, panel),
                    )
                  : _panelBody(controller, current, panel),
            ),
          ),
        ],
      ),
    );
  }
}

/// Lit at the panel the third column shows, and a touch on another shows that one; on the lit one, the column goes back
/// to what it shows by itself ([fallback]).
ValueChanged<NowPlayingPanel> _choosing(
  NowPlayingPanel shown,
  NowPlayingPanel fallback,
  ValueChanged<NowPlayingPanel> onChoose,
) =>
    (target) => onChoose(
      target == shown || target == fallback ? NowPlayingPanel.cover : target,
    );

class _Classic extends StatelessWidget {
  const _Classic({
    required this.player,
    required this.frame,
    required this.ratio,
  });

  final LandscapePlayer player;
  final LandscapeFrame frame;
  final double ratio;

  @override
  Widget build(BuildContext context) {
    final c = player.controller;
    final current = player.current;
    final panel = player.panel;
    final video = c.snapshot.video;
    final inRoom = c.snapshot.inRoom;
    final open = panel != NowPlayingPanel.cover;
    final small = frame.tier == LandscapeTier.s;
    final z = ClassicLandscape.of(
      frame,
      panel: open,
      video: video,
      inRoom: inRoom,
      ratio: ratio,
    );
    // The third column of a wide screen shows the queue by itself; the row of icons lights what it shows
    final always = frame.tier == LandscapeTier.l;
    final shown = always && !open ? NowPlayingPanel.upNext : panel;
    _tell(
      frame,
      PlayerStyle.classic,
      z.side == null
          ? 'none'
          : open
          ? 'panel'
          : 'queue',
    );
    return Stack(
      children: [
        _at(
          z.cover,
          z.panelInCover
              ? _PanelCard(
                  controller: c,
                  current: current,
                  panel: panel,
                  small: small,
                )
              : Center(
                  child: PlayerCoverArt(
                    controller: c,
                    current: current,
                    size: z.cover.width,
                  ),
                ),
        ),
        _at(
          z.controls,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const PlayerCloseButton(),
                  // A phone has no height over the song for it: the small cover is beside the way out
                  if (small && z.panelInCover)
                    _backToCover(
                      current,
                      40,
                      8,
                      () => player.onChoose(NowPlayingPanel.cover),
                    ),
                  const Spacer(),
                  ModePill(controller: c),
                ],
              ),
              // The small cover of a panel open in the cover's place, as large as the column leaves it
              Expanded(
                child: _overFoot(
                  z.panelInCover && !small
                      ? LayoutBuilder(
                          builder: (context, box) {
                            final side =
                                (math.min(
                                          140.0,
                                          // Under it the gap of 4 to the song
                                          box.maxHeight - 4,
                                        ) *
                                        ratio)
                                    .floorToDouble() /
                                ratio;
                            // Smaller than a touch is worth, it is not drawn: the panel's own heading is still there
                            if (side < 44) return const SizedBox.shrink();
                            return Align(
                              alignment: Alignment.bottomLeft,
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: _backToCover(
                                  current,
                                  side,
                                  10,
                                  () => player.onChoose(NowPlayingPanel.cover),
                                ),
                              ),
                            );
                          },
                        )
                      : const SizedBox.shrink(),
                  _fitted(z.controls.width, [
                    PlayerTitleRow(
                      controller: c,
                      current: current,
                      wrapLines: small ? 1 : 2,
                    ),
                    SizedBox(height: small ? 4 : 12),
                    PlaybackBar(controller: c, inline: small),
                    SizedBox(height: small ? 2 : 10),
                    TransportRow(
                      controller: c,
                      playSize: small
                          ? 56
                          : frame.tier == LandscapeTier.m
                          ? 72
                          : 76,
                    ),
                    if (!small && (!kIsWeb || controllingAnother(context))) ...[
                      const SizedBox(height: 6),
                      VolumeBar(controller: c),
                    ],
                    SizedBox(height: small ? 2 : 8),
                    PlayerToolbar(
                      controller: c,
                      panel: shown,
                      onPanel: always
                          ? _choosing(
                              shown,
                              NowPlayingPanel.upNext,
                              player.onChoose,
                            )
                          : player.onPanel,
                    ),
                    if (controllingAnother(context)) DeviceLine(controller: c),
                    if (inRoom) ...[
                      SizedBox(height: small ? 2 : 6),
                      RoomStrip(controller: c, compact: small),
                    ],
                  ]),
                ),
              ),
            ],
          ),
        ),
        if (z.side != null) _at(z.side!, _sideBody(context, c, current, shown)),
      ],
    );
  }
}

class _Cards extends StatelessWidget {
  const _Cards({
    required this.player,
    required this.frame,
    required this.ratio,
  });

  final LandscapePlayer player;
  final LandscapeFrame frame;
  final double ratio;

  @override
  Widget build(BuildContext context) {
    final c = player.controller;
    final current = player.current;
    final panel = player.panel;
    final inRoom = c.snapshot.inRoom;
    final small = frame.tier == LandscapeTier.s;
    final z = CardsLandscape.of(frame, inRoom: inRoom, ratio: ratio);
    final open = panel != NowPlayingPanel.cover;
    _tell(frame, PlayerStyle.spotify, open ? 'panel' : 'none');
    return Stack(
      children: [
        _at(
          z.face,
          _face(context, z.face.width, small || frame.size.width < 900),
        ),
        _at(
          z.cards,
          open
              ? _PanelCard(
                  controller: c,
                  current: current,
                  panel: panel,
                  small: small,
                  onBack: () => player.onChoose(NowPlayingPanel.cover),
                )
              // The cards scroll; their foot fades out, to say there is more below
              : EdgeFade(
                  bottom: 28,
                  child: SingleChildScrollView(
                    child: PlayerCards(
                      controller: c,
                      current: current,
                      onChoose: player.onChoose,
                      margin: 0,
                      columns: z.twoColumns ? 2 : 1,
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  /// The face of the song: its head, the cover (or the picture) as large as the column leaves it, the song, the bar,
  /// the buttons with shuffle and repeat, and on a tablet or a computer the row of icons of the face.
  Widget _face(BuildContext context, double width, bool short) {
    final c = player.controller;
    final current = player.current;
    final video = c.snapshot.video;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const PlayerCloseButton(),
            Expanded(
              child: PlayingFromLine(controller: c, current: current),
            ),
            ModeToggle(controller: c),
            PlayerMoreButton(controller: c, current: current, compact: short),
          ],
        ),
        Expanded(
          child: _overFoot(
            LayoutBuilder(
              builder: (context, box) {
                final gap = short ? 8.0 : 16.0;
                final room = math.max(0.0, box.maxHeight - gap);
                if (video) {
                  final w = math.min(box.maxWidth, room * 16 / 9);
                  return Center(
                    child: SizedBox(
                      width: snapToPixels(w, ratio),
                      height: snapToPixels(w * 9 / 16, ratio),
                      child: PlayerCoverArt(
                        controller: c,
                        current: current,
                        size: w,
                      ),
                    ),
                  );
                }
                final side =
                    (math.min(box.maxWidth, room) * ratio).floorToDouble() /
                    ratio;
                if (side < 48) return const SizedBox.shrink();
                return Center(
                  child: PlayerCoverArt(
                    controller: c,
                    current: current,
                    size: side,
                  ),
                );
              },
            ),
            _fitted(width, [
              PlayerTitleRow(
                controller: c,
                current: current,
                showMore: false,
                wrapLines: short ? 1 : 2,
              ),
              SizedBox(height: short ? 2 : 10),
              PlaybackBar(controller: c, inline: short),
              SizedBox(height: short ? 0 : 6),
              TransportRow(controller: c, playSize: short ? 56 : 72),
              if (!short)
                PlayerToolbar(
                  controller: c,
                  panel: player.panel,
                  onPanel: player.onPanel,
                  kind: ToolbarKind.face,
                ),
              if (controllingAnother(context)) ...[
                DeviceLine(controller: c),
                if (!short) VolumeBar(controller: c),
              ],
              if (c.snapshot.inRoom) ...[
                SizedBox(height: short ? 2 : 6),
                RoomStrip(controller: c, compact: short),
              ],
            ]),
          ),
        ),
      ],
    );
  }
}

class _Full extends StatelessWidget {
  const _Full({required this.player, required this.frame, required this.ratio});

  final LandscapePlayer player;
  final LandscapeFrame frame;
  final double ratio;

  /// A mask that lets the cover through at its left and none of it at its right edge.
  static Shader _melt(Rect rect) => const LinearGradient(
    colors: [Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
    stops: [0, 0.58, 1],
  ).createShader(rect);

  @override
  Widget build(BuildContext context) {
    final c = player.controller;
    final current = player.current;
    final panel = player.panel;
    final video = c.snapshot.video;
    final small = frame.tier == LandscapeTier.s;
    final z = FullLandscape.of(frame, ratio: ratio);
    final open = panel != NowPlayingPanel.cover;
    // The lyrics of a wide screen are a column of their own; elsewhere a panel lies over the cover, blurred
    final always = z.side != null;
    final shown = always && !open ? NowPlayingPanel.lyrics : panel;
    final over = !always && open;
    final blurred = over || video;
    final sheet = PlayerSheetScope.of(context);
    _tell(
      frame,
      PlayerStyle.appleMusic,
      always ? (open ? 'panel' : 'lyrics') : 'none',
    );
    final thumbSide = small ? 52.0 : 72.0;
    return Stack(
      children: [
        // The cover runs from the window's left edge, top to foot, and melts into the colours at its right. The box is
        // on whole pixels and what is under the mask stops two columns short of its right edge, where the mask lets
        // nothing through: a column the mask covers only in part showed as a line on tablets (`docs/systems/ui-player.md`)
        _at(
          z.bleed,
          ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: _melt,
            child: blurred
                ? WholePixelClip(
                    axis: Axis.horizontal,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (context.flat)
                          Artwork(
                            url: current.thumb,
                            size: z.bleed.height,
                            width: z.bleed.width,
                            radius: 0,
                          )
                        else
                          ImageFiltered(
                            imageFilter: ui.ImageFilter.blur(
                              sigmaX: 26,
                              sigmaY: 26,
                              tileMode: TileMode.clamp,
                            ),
                            child: Artwork(
                              url: current.thumb,
                              size: z.bleed.height,
                              width: z.bleed.width,
                              radius: 0,
                            ),
                          ),
                        // Dark enough for white words over any cover; darker with no blur to calm the picture
                        ColoredBox(
                          color: Colors.black.withValues(
                            alpha: context.flat ? 0.62 : 0.45,
                          ),
                        ),
                      ],
                    ),
                  )
                : CoverSlot(
                    controller: sheet,
                    child: FullCoverPicture(
                      pageCover: sheet.pageCover,
                      url: current.thumb,
                      width: z.bleed.width,
                      height: z.bleed.height,
                      axis: Axis.horizontal,
                    ),
                  ),
          ),
        ),
        if (video)
          _at(
            z.picture,
            PlayerCoverArt(
              controller: c,
              current: current,
              size: z.picture.width,
            ),
          ),
        if (over && !video) _at(z.over, _panelBody(c, current, panel)),
        _at(
          z.controls,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const PlayerCloseButton(),
                  const Spacer(),
                  ModeToggle(controller: c),
                ],
              ),
              Expanded(
                child: Center(
                  child: _fitted(z.controls.width, [
                    Row(
                      children: [
                        // The cover in small and sharp, beside the song, while the big one is blurred under a panel
                        if (over) ...[
                          _backToCover(
                            current,
                            thumbSide,
                            8,
                            () => player.onChoose(NowPlayingPanel.cover),
                          ),
                          const SizedBox(width: 12),
                        ],
                        Expanded(
                          child: PlayerTitleRow(
                            controller: c,
                            current: current,
                            wrapLines: small ? 1 : 2,
                          ),
                        ),
                      ],
                    ),
                    if (!open && !video && !always) ...[
                      SizedBox(height: small ? 2 : 8),
                      LyricsTicker(controller: c, track: current),
                    ],
                    SizedBox(height: small ? 4 : 10),
                    PlaybackBar(
                      controller: c,
                      inline: small,
                      middle: video || kIsWeb || small
                          ? null
                          : PlayerQuality(controller: c),
                    ),
                    SizedBox(height: small ? 2 : 8),
                    TransportRow(controller: c, playSize: small ? 48 : 72),
                    if (!small && (!kIsWeb || controllingAnother(context))) ...[
                      const SizedBox(height: 6),
                      VolumeBar(controller: c),
                    ],
                    SizedBox(height: small ? 2 : 8),
                    PlayerToolbar(
                      controller: c,
                      panel: shown,
                      onPanel: always
                          ? _choosing(
                              shown,
                              NowPlayingPanel.lyrics,
                              player.onChoose,
                            )
                          : player.onPanel,
                    ),
                    if (!(small && c.snapshot.inRoom))
                      DeviceLine(controller: c),
                    if (c.snapshot.inRoom) ...[
                      SizedBox(height: small ? 2 : 6),
                      RoomStrip(controller: c, compact: small),
                    ],
                  ]),
                ),
              ),
            ],
          ),
        ),
        if (z.side != null)
          _at(
            z.side!,
            shown == NowPlayingPanel.lyrics
                ? EdgeFade(
                    top: 32,
                    bottom: 32,
                    child: LyricsView(controller: c, track: current),
                  )
                : _sideBody(context, c, current, shown),
          ),
      ],
    );
  }
}
