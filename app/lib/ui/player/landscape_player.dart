import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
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
import 'player_motion.dart';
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
    required this.panelBeside,
  });

  /// The cover, or the picture: as large with a panel open as without, and then as far to the left as a wider panel asks.
  final Rect cover;

  /// The song's controls, or, with [panelBeside], the panel over a short row of them, all the height.
  final Rect controls;

  /// The third column of a wide screen.
  final Rect? side;

  /// Below a wide screen an open panel takes the controls' column and the cover stays as it was.
  final bool panelBeside;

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
    final sideOn = tier == LandscapeTier.l;
    final side = sideOn ? (u * 0.24).clamp(320.0, 400.0) : 0.0;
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
    final beside = panel && !sideOn;
    // The panel takes what the margins leave over, and the cover goes left for it. A picture stays: it does not slide
    final pw = video
        ? ctl
        : math.min(u - aw - g, tier == LandscapeTier.s ? 420.0 : 640.0);
    final px = video ? x : c.left + (u - (aw + g + pw)) / 2;
    return ClassicLandscape(
      cover: snapRect(
        Rect.fromLTWH(beside ? px : x, c.top + (v - ah) / 2, aw, ah),
        ratio,
      ),
      // With a panel the column has all the height: the panel over a short row of controls
      controls: snapRect(
        beside
            ? Rect.fromLTWH(px + aw + g, c.top, pw, v)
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
      panelBeside: beside,
    );
  }
}

/// Where the player of cards on its side puts the face of the song and the cards.
class CardsLandscape {
  const CardsLandscape({
    required this.face,
    required this.cards,
    required this.twoColumns,
    this.cover,
  });

  final Rect face;

  /// Whether the face is as it is with a panel open (it only slides); in a narrow window it gives way to the cover.
  static bool keepsFace(Size size) =>
      landscapeTierFor(size) != LandscapeTier.s && size.width >= 900;

  /// On a phone with a panel open: the face gives way to the cover, as tall as the window leaves it, and the panel is
  /// beside it over a short row of controls.
  final Rect? cover;

  /// The cards, or the panel opened from one of them.
  final Rect cards;
  final bool twoColumns;

  factory CardsLandscape.of(
    LandscapeFrame f, {
    required bool inRoom,
    required double ratio,
    bool panel = false,
  }) {
    final c = f.content;
    final u = c.width, v = c.height, g = f.gap;
    final narrow = !keepsFace(f.size);
    if (narrow && panel) {
      final side = math.min(v, u * 0.5);
      return CardsLandscape(
        face: Rect.zero,
        cover: snapRect(
          Rect.fromLTWH(c.left, c.top + (v - side) / 2, side, side),
          ratio,
        ),
        cards: snapRect(
          Rect.fromLTRB(c.left + side + g, c.top, c.right, c.bottom),
          ratio,
        ),
        twoColumns: false,
      );
    }
    if (narrow) {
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
    // A tablet: the face and the cards are two columns of one width, so neither side looks the poorer
    final fw = l
        ? math
              .min(math.max(v - 52 - faceControls - 16, 0.0), cap)
              .clamp(360.0, 600.0)
        : math.min((u - g) / 2, 520.0);
    // A panel on a tablet takes what the margins leave over, and the face goes left for it
    final cardsW = l
        ? math.min(u - fw - g, 840.0)
        : panel
        ? math.max(fw, math.min(u - fw - g, 640.0))
        : fw;
    final x = c.left + (u - (fw + g + cardsW)) / 2;
    return CardsLandscape(
      face: snapRect(Rect.fromLTWH(x, c.top, fw, v), ratio),
      cards: snapRect(Rect.fromLTWH(x + fw + g, c.top, cardsW, v), ratio),
      twoColumns: cardsW >= 640,
    );
  }
}

/// Where the player of the full cover on its side puts its parts: a phone's, or a window as low (a bigger one has
/// `CentredPlayer`).
class FullLandscape {
  const FullLandscape({
    required this.bleed,
    required this.controls,
    required this.panel,
    required this.picture,
  });

  /// The cover from the left edge of the window, top to foot, melting into the colours at its right.
  final Rect bleed;
  final Rect controls;

  /// Where an open panel stands over a short row of controls, right of the sharp cover.
  final Rect panel;

  /// Where the picture of a video stands over the blurred cover.
  final Rect picture;

  factory FullLandscape.of(LandscapeFrame f, {required double ratio}) {
    final c = f.content;
    final g = f.gap;
    // The cover takes the left edge, so the words keep more air at the right one than the margin gives (owner
    // 2026-12-22: the controls and the lyrics sat too close to it)
    final end = c.right - (f.tier == LandscapeTier.s ? 16.0 : 24.0);
    final want = f.tier == LandscapeTier.s ? 380.0 : 440.0;
    // The cover is a little wider than the window is high (its top and foot cropped), but never so
    // wide that the controls lose their width: they and the lyrics start a whole gap past it, clear of its melting edge
    // (owner 2026-12-22 on a phone: they sat on it)
    final b = snapToPixels(
      math.min(
        math.min(f.size.height * 1.2, f.size.width * 0.56),
        math.max(end - want - g, f.size.height * 0.8),
      ),
      ratio,
    );
    final start = b + g;
    final ctl = math.min(end - start, want);
    final panelW = math.min(
      end - start,
      f.tier == LandscapeTier.s ? 420.0 : 600.0,
    );
    final pw = math.max(0.0, b - c.left - 16);
    final ph = math.min(pw * 9 / 16, c.height);
    return FullLandscape(
      // To the window's own foot, which is a whole pixel; its right edge, where the mask melts it away, on one too
      bleed: Rect.fromLTRB(0, 0, b, f.size.height),
      controls: snapRect(
        Rect.fromLTWH(
          start + (end - start - ctl) / 2,
          c.top,
          ctl,
          c.height,
        ),
        ratio,
      ),
      panel: snapRect(
        Rect.fromLTWH(
          start + (end - start - panelW) / 2,
          c.top,
          panelW,
          c.height,
        ),
        ratio,
      ),
      picture: snapRect(
        Rect.fromLTWH(c.left, (f.size.height - ph) / 2, ph * 16 / 9, ph),
        ratio,
      ),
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
/// A panel never takes the cover away nor shrinks it: below a wide screen it takes the column right of the cover, over a
/// short row of controls; on a wide screen it is the third column (or the cards' place).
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

/// A rectangle of the window as a place in a [Stack]. A place with a [role] keeps it through a change of the player (a
/// panel opened, a third column shown), so that what it shows fades from one to the other ([_switch]) rather than being
/// built anew. It does not slide: its width changes with what it shows, and a column sliding in from the right was cut
/// at the window's edge.
Widget _at(Rect r, Widget child, {String? role}) => Positioned(
  key: role == null ? null : ValueKey(role),
  left: r.left,
  top: r.top,
  width: r.width,
  height: r.height,
  child: child,
);

/// What a place shows, changed with a fade ([PlayerSwitcher]) when [key] changes, going sideways when [depth] does.
Widget _switch(Object key, Widget child, {int depth = 0}) => PlayerSwitcher(
  depth: depth,
  child: KeyedSubtree(key: ValueKey(key), child: child),
);

/// [_switch] between things that each have a place of their own ([rect]) in the window: the one going out stays as wide
/// as it was and where it was, but for its going aside.
Widget _switchAt(
  Rect rect,
  Object key,
  Widget child, {
  required String role,
  required int depth,
}) => Positioned.fill(
  key: ValueKey(role),
  child: _switch(key, Stack(children: [_at(rect, child)]), depth: depth),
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

/// The controls of a closed panel, at the middle of their column's height, across from the middle of the cover. A
/// panel opening takes their column and puts its own short row at the foot: the controls fade out where they stand and
/// the row fades in, so nothing slides across the screen (owner 2026-12-22, after Apple Music; resting them at the foot
/// left the top half of the column empty on tablets). Held to the column's height, so that they shrink rather than run
/// over it.
Widget _middle(Widget controls) => LayoutBuilder(
  builder: (context, box) => Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: box.maxHeight),
      child: controls,
    ),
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
  NowPlayingPanel.comments =>
    PlayerLookScope.of(context).style == PlayerStyle.appleMusic
        // Its name and the button that closes it are in the row above, as a phone has no height for a head
        ? CommentsView(controller: c, track: current, named: false)
        : CommentsView(controller: c, track: current),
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

/// What an open panel shows in the column right of the cover: the lyrics fading out at the top and the foot (their name
/// is in the row above), or the queue and the comments as the third column of a wide screen has them.
Widget _columnBody(
  BuildContext context,
  RoomController c,
  QueueEntry current,
  NowPlayingPanel panel,
) => panel == NowPlayingPanel.lyrics
    ? EdgeFade(
        top: 32,
        bottom: 32,
        child: LyricsView(controller: c, track: current),
      )
    : _sideBody(context, c, current, panel);

/// Below a wide screen, an open panel in the column right of the cover, which stays where it was and as large: the way
/// out and [actions] at the top, the panel, and under it a short row of the song's controls with the buttons of the
/// lyrics and the queue (or the comments, while they are open), a second touch on the lit one going back.
class _PanelColumn extends StatelessWidget {
  const _PanelColumn({
    required this.player,
    required this.small,
    required this.actions,
    required this.body,
    this.showMore = true,
  });

  final LandscapePlayer player;
  final bool small;
  final List<Widget> actions;
  final Widget body;

  /// Whether the song's "…" is after its heart, as against in [actions].
  final bool showMore;

  @override
  Widget build(BuildContext context) {
    final c = player.controller;
    final panel = player.panel;
    final p = context.palette;
    // The full cover's comments are opened from the "…" and close by a button of their own
    final full = PlayerLookScope.of(context).style == PlayerStyle.appleMusic;
    final name = switch (panel) {
      NowPlayingPanel.lyrics => S.lyrics,
      NowPlayingPanel.comments when full => S.comments,
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const PlayerCloseButton(),
            Expanded(
              child: name != null
                  ? Semantics(
                      header: true,
                      child: Text(
                        name,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: p.text.withValues(alpha: 0.72),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            ...actions,
            if (full && panel == NowPlayingPanel.comments)
              const CommentsClose(),
          ],
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => _overFoot(
              _switch(panel, body),
              _fitted(box.maxWidth, [
                // A phone has no height for the song's name under a panel: the cover beside it says what plays
                if (small)
                  const SizedBox(height: 4)
                else ...[
                  const SizedBox(height: 12),
                  PlayerTitleRow(
                    controller: c,
                    current: player.current,
                    showMore: showMore,
                  ),
                  const SizedBox(height: 6),
                ],
                PlaybackBar(controller: c, inline: true),
                CompactTransport(
                  controller: c,
                  leading: PanelButton(
                    icon: CupertinoIcons.quote_bubble,
                    label: S.lyrics,
                    target: NowPlayingPanel.lyrics,
                    panel: panel,
                    onPanel: player.onPanel,
                  ),
                  trailing: panel == NowPlayingPanel.comments && !full
                      ? PanelButton(
                          icon: CupertinoIcons.chat_bubble,
                          label: S.youtubeComments,
                          target: NowPlayingPanel.comments,
                          panel: panel,
                          onPanel: player.onPanel,
                        )
                      : PanelButton(
                          icon: CupertinoIcons.list_bullet,
                          label: S.upNext,
                          target: NowPlayingPanel.upNext,
                          panel: panel,
                          onPanel: player.onPanel,
                        ),
                ),
                // On a phone the room's line waits for the panel to close: the panel needs the height
                if (c.snapshot.inRoom && !small)
                  RoomStrip(controller: c, compact: true),
              ]),
            ),
          ),
        ),
      ],
    );
  }
}

/// A panel on a flat surface of its own: its name at the top (the buttons that choose it are in the row of icons), and
/// in the cards' style a way back to the cards.
class _PanelCard extends StatelessWidget {
  const _PanelCard({
    required this.controller,
    required this.current,
    required this.panel,
    required this.small,
    this.onBack,
    this.named = true,
  });

  final RoomController controller;
  final QueueEntry current;
  final NowPlayingPanel panel;
  final bool small;
  final VoidCallback? onBack;

  /// Whether the card names the lyrics at its top: not where the row above it does.
  final bool named;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final radius = small ? 16.0 : 22.0;
    // The queue and the comments have a heading of their own
    final lyrics = panel == NowPlayingPanel.lyrics;
    final titled = named && lyrics;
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
              child: lyrics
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
          role: 'cover',
          FadesAnew(
            at: open,
            on:
                !always &&
                !video &&
                PlayerMotion.of(context) == PlayerMotionLevel.fade,
            child: Center(
              child: PlayerCoverArt(
                controller: c,
                current: current,
                size: z.cover.width,
              ),
            ),
          ),
        ),
        if (z.panelBeside)
          _switchAt(
            z.controls,
            'panel',
            role: 'column',
            depth: 1,
            _PanelColumn(
              player: player,
              small: small,
              actions: [ModePill(controller: c)],
              body: _columnBody(context, c, current, panel),
            ),
          )
        else
          _switchAt(
            z.controls,
            'controls',
            role: 'column',
            depth: 0,
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const PlayerCloseButton(),
                    const Spacer(),
                    ModePill(controller: c),
                  ],
                ),
                Expanded(
                  child: _middle(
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
                      if (!small &&
                          (!kIsWeb || controllingAnother(context))) ...[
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
                      if (controllingAnother(context))
                        DeviceLine(controller: c),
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
        if (z.side != null)
          _at(
            z.side!,
            role: 'side',
            _switch(
              shown,
              _sideBody(context, c, current, shown),
              depth: shown == NowPlayingPanel.upNext ? 0 : 1,
            ),
          ),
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
    final open = panel != NowPlayingPanel.cover;
    final z = CardsLandscape.of(
      frame,
      inRoom: inRoom,
      ratio: ratio,
      // A picture stays where it is: it does not slide
      panel:
          open && !(c.snapshot.video && CardsLandscape.keepsFace(frame.size)),
    );
    _tell(frame, PlayerStyle.spotify, open ? 'panel' : 'none');
    final level = PlayerMotion.of(context);
    final card = _PanelCard(
      controller: c,
      current: current,
      panel: panel,
      small: small,
      onBack: () => player.onChoose(NowPlayingPanel.cover),
    );
    final cover = z.cover;
    if (cover != null) {
      return Stack(
        children: [
          _at(
            cover,
            role: 'cover',
              Center(
              child: PlayerCoverArt(
                controller: c,
                current: current,
                size: cover.width,
              ),
            ),
          ),
          _switchAt(
            z.cards,
            'column',
            role: 'cards',
            depth: 1,
            _PanelColumn(
              player: player,
              small: small,
              showMore: false,
              actions: [
                ModeToggle(controller: c),
                PlayerMoreButton(
                  controller: c,
                  current: current,
                  compact: true,
                ),
              ],
              // The lit button under it goes back to the cards: the card has no "Show less", nor a name the row above has
              body: _PanelCard(
                controller: c,
                current: current,
                panel: panel,
                small: small,
                named: false,
              ),
            ),
          ),
        ],
      );
    }
    return Stack(
      children: [
        SlidingPlace(
          key: const ValueKey('face'),
          rect: z.face,
          at: open,
          on: level == PlayerMotionLevel.full,
          child: FadesAnew(
            at: open,
            on: level == PlayerMotionLevel.fade && !c.snapshot.video,
            child: _face(
              context,
              z.face.width,
              small || frame.size.width < 900,
              tight: frame.tier == LandscapeTier.m,
            ),
          ),
        ),
        _switchAt(
          z.cards,
          open ? panel : 'cards',
          role: 'cards',
          depth: open ? 1 : 0,
          open
              ? card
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
  /// [tight]: a tablet, where the height is the cover's limit: the song on one line and smaller buttons leave it more.
  Widget _face(
    BuildContext context,
    double width,
    bool short, {
    bool tight = false,
  }) {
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
                wrapLines: short || tight ? 1 : 2,
              ),
              SizedBox(height: short ? 2 : tight ? 6 : 10),
              PlaybackBar(controller: c, inline: short),
              SizedBox(height: short || tight ? 0 : 6),
              TransportRow(
                controller: c,
                playSize: short
                    ? 56
                    : tight
                    ? 64
                    : 72,
              ),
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

  /// A mask that lets the cover through at its left and none of it at its right edge: [FullCoverPicture.rightMelt],
  /// which the cover flying to or from here takes on.
  static Shader _melt(Rect rect) => const LinearGradient(
    colors: [Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
    stops: [0, 0.66, 1],
  ).createShader(rect);

  @override
  Widget build(BuildContext context) {
    final c = player.controller;
    final current = player.current;
    final panel = player.panel;
    final video = c.snapshot.video;
    final small = frame.tier == LandscapeTier.s;
    final z = FullLandscape.of(frame, ratio: ratio);
    // On a phone the rows take the height the column has over what they need, up to 10 more between each two (owner
    // 2026-12-22: too close together); a short window keeps them close, so that the column is not scaled down
    final air = small ? ((z.controls.height - 300) / 6).clamp(0.0, 10.0) : 0.0;
    final open = panel != NowPlayingPanel.cover;
    final sheet = PlayerSheetScope.of(context);
    _tell(
      frame,
      PlayerStyle.appleMusic,
      open ? 'panel' : 'none',
    );
    return Stack(
      children: [
        // The cover runs from the window's left edge, top to foot, and melts into the colours at its right. The box is
        // on whole pixels and what is under the mask stops two columns short of its right edge, where the mask lets
        // nothing through: a column the mask covers only in part showed as a line on tablets (`docs/systems/ui-player.md`)
        _at(
          z.bleed,
          role: 'bleed',
          ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: _melt,
            child: video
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
                      melt: FullCoverPicture.rightMelt,
                    ),
                  ),
          ),
        ),
        if (video)
          _at(
            z.picture,
            role: 'picture',
              PlayerCoverArt(
              controller: c,
              current: current,
              size: z.picture.width,
            ),
          ),
        // A panel takes the controls' column and the cover stays sharp
        if (open)
          _at(
            z.panel,
            role: 'column',
            _switch(
              'panel',
              _PanelColumn(
                player: player,
                small: small,
                actions: [
                  SleepChip(controller: c),
                  ModeToggle(controller: c),
                ],
                body: _columnBody(context, c, current, panel),
              ),
            ),
          )
        else
          _at(
            z.controls,
            role: 'column',
            _switch(
              'controls',
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const PlayerCloseButton(),
                      const Spacer(),
                      SleepChip(controller: c),
                      ModeToggle(controller: c),
                    ],
                  ),
                  Expanded(
                    child: _middle(
                      _fitted(z.controls.width, [
                        PlayerTitleRow(
                          controller: c,
                          current: current,
                          wrapLines: small ? 1 : 2,
                        ),
                        if (!video) ...[
                          SizedBox(height: small ? 2 : 8),
                          LyricsTicker(controller: c, track: current),
                        ],
                        SizedBox(height: small ? 4 + air : 10),
                        PlaybackBar(
                          controller: c,
                          inline: small,
                          middle: video || kIsWeb || small
                              ? null
                              : PlayerQuality(controller: c),
                        ),
                        SizedBox(height: small ? 2 + air : 8),
                        TransportRow(controller: c, playSize: small ? 48 : 72),
                        if (!small &&
                            (!kIsWeb || controllingAnother(context))) ...[
                          const SizedBox(height: 6),
                          VolumeBar(controller: c),
                        ],
                        SizedBox(height: small ? 2 + air : 8),
                        PlayerToolbar(
                          controller: c,
                          panel: panel,
                          onPanel: player.onPanel,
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
          ),
      ],
    );
  }
}
