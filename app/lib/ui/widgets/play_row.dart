import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../strings.dart';
import '../../theme/theme.dart';
import '../home_shell.dart';
import 'glass.dart';
import 'motion.dart';
import 'spinner.dart';

/// Which of the buttons of a [PlayRow] is waiting for songs to arrive.
enum PlayWorking { none, play, shuffle, other }

/// The style of a round button beside the Play button: a disc of glass that lifts a little under a finger, as the round
/// buttons of iOS 27 do. Pass [live] for stationary top-bar buttons (like [RoundBackButton]) so they refract content
/// scrolling beneath them; keep it false for buttons inside scrolling lists.
ButtonStyle roundButtonStyle(
  BuildContext context, {
  double size = 46,
  bool live = false,
  bool pinned = false,
}) {
  final p = context.palette;
  return IconButton.styleFrom(
    fixedSize: Size.square(size),
    backgroundColor: Colors.transparent,
    foregroundColor: p.text,
    shape: const CircleBorder(),
    // The glass lifts under a finger; a ripple would be drawn under it, out of sight
    splashFactory: NoSplash.splashFactory,
  ).copyWith(
    backgroundBuilder: (context, states, child) => Glass(
      alone: true,
      live: live,
      pinned: pinned,
      lifted: states.contains(WidgetState.pressed),
      squish: live,
      borderRadius: BorderRadius.circular(size / 2),
      child: child ?? const SizedBox.shrink(),
    ),
  );
}

/// Positions a floating 48 dp top-right action button (or grouped pill of actions) in an [AppBar], aligned in size and
/// vertical inset with [RoundBackButton] (8 dp top, 16 dp right).
class TopActionSlot extends StatelessWidget {
  const TopActionSlot({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 16, top: 8),
    child: Align(alignment: Alignment.topRight, child: child),
  );
}

/// A round back button, a soft disc like the other round buttons of a page, placed 16 dp from the left edge and 8 dp
/// below the status bar (matching Settings). Pair with `leadingWidth: RoundBackButton.barWidth` on its [AppBar].
///
/// While songs of the page are picked ([selecting]), it is the cross that ends that ([onPressed]).
class RoundBackButton extends StatelessWidget {
  const RoundBackButton({super.key, this.selecting = false, this.onPressed});

  final bool selecting;

  /// In place of going back.
  final VoidCallback? onPressed;

  /// Leading width for an [AppBar] holding a [RoundBackButton] (16 dp left inset + 48 dp disc).
  static const barWidth = 64.0;

  /// Toolbar height for an [AppBar] holding a [RoundBackButton] (8 dp top + 48 dp disc + 8 dp breathing room below).
  static const barHeight = 64.0;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 16, top: 8),
    child: Align(
      alignment: Alignment.topLeft,
      child: IconButton(
        onPressed: onPressed ?? () => Navigator.maybePop(context),
        tooltip: selecting ? S.selectClose : MaterialLocalizations.of(context).backButtonTooltip,
        style: roundButtonStyle(context, size: 48, live: true, pinned: true),
        icon: AnimatedSwitcher(
          duration: Motion.of(context, Motion.long),
          child: Icon(
            selecting ? CupertinoIcons.xmark : CupertinoIcons.chevron_back,
            key: ValueKey(selecting ? 'select-close' : 'back'),
            size: 18,
          ),
        ),
      ),
    ),
  );
}

/// Play, shuffle and what else can be done with the page, in the manner of Apple Music: a round shuffle button, a
/// compact Play pill (or large round Play disc on artist pages via [roundPlay]), then [download] and [more] (round
/// buttons of the caller's, like a menu) when there are.
class PlayRow extends StatelessWidget {
  const PlayRow({
    super.key,
    required this.onPlay,
    required this.onShuffle,
    this.working = PlayWorking.none,
    this.more,
    this.download,
    this.inline = false,
    this.roundPlay = false,
  });

  /// Beside a cover, on a wide screen: the row is no wider than [_inlineMax], and starts at the left.
  final bool inline;

  /// Artist pages (Apple Music iOS 27): Play is a large round button centered between Shuffle and More. Not with [inline].
  final bool roundPlay;

  final VoidCallback onPlay;
  final VoidCallback onShuffle;
  final PlayWorking working;
  final Widget? more;

  /// Keeps the page's songs on the phone (an `OfflineButton`).
  final Widget? download;

  /// The widest an [inline] row gets: Play takes what the round buttons leave, up to this.
  static const _inlineMax = 420.0;

  /// The round buttons are this wide, with this between them (see `roundButtonStyle`).
  static const _round = 46.0;
  static const _gap = 12.0;

  /// Large round Play disc for artist headers (Apple Music iOS 27).
  static const _artistPlay = 70.0;

  /// Compact Play pill width bounds for album and playlist headers.
  static const _compactPlayMin = 120.0;
  static const _compactPlayMax = 172.0;

  /// The least Play is given to keep its word: with less it is a round button.
  static const _playLeast = 112.0;

  /// On a screen on its side, where the player takes a share of the width and the pages are narrow, Play is a round button
  /// unless it has this much room: a pill that is only a little wider than the round ones beside it looks squeezed.
  static const _playRoomy = 200.0;

  /// A column narrower than this puts the round buttons under Play.
  static const _stackBelow = 380.0;

  static const _spinner = SizedBox.square(
    dimension: 20,
    child: Spinner(),
  );

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final shuffle = IconButton(
      onPressed: onShuffle,
      tooltip: S.shuffle,
      style: roundButtonStyle(context),
      icon: working == PlayWorking.shuffle
          ? _spinner
          : const Icon(CupertinoIcons.shuffle),
    );
    // Play is Sapoche's pink, the one filled thing of the row (the accent where Apple Music puts its own); the turning
    // ticks on it take the colour of its words, as the pink ones would not show on it
    final playSpinner = SizedBox.square(
      dimension: 20,
      child: Spinner(color: p.onPrimary),
    );
    FilledButton playButton({required bool narrow}) => FilledButton.icon(
      onPressed: onPlay,
      style: FilledButton.styleFrom(
        backgroundColor: p.primary,
        foregroundColor: p.onPrimary,
        minimumSize: const Size(64, _round),
        shape: const StadiumBorder(),
        // Beside a cover with four buttons, the narrower Play keeps them in the column at large text
        padding: narrow ? EdgeInsets.symmetric(horizontal: download == null ? 32 : 20) : null,
      ),
      icon: working == PlayWorking.play
          ? playSpinner
          : const Icon(CupertinoIcons.play_fill),
      // Play may be given less than its words (the narrow column beside a cover, large text between Shuffle and the place
      // kept on its right): they shrink rather than overflow
      label: FittedBox(fit: BoxFit.scaleDown, child: Text(S.play)),
    );
    Widget buttons({required bool narrow}) => LayoutBuilder(
      builder: (context, box) {
        // What the round buttons leave Play. Squeezed under [_playLeast] (the player beside the pages, a phone on its
        // side) it is a round button as well, with the triangle only, rather than a pill that shrinks its word
        // Upright, Play stays in the middle as on Apple Music: with nothing on its right (no download, no More) an empty
        // place as wide as Shuffle is kept there
        final balance = !inline && download == null && more == null;
        final others = 1 + (download == null && !balance ? 0 : 1) + (more == null ? 0 : 1);
        // What a round button takes in the row: 48 where its touch is padded (a phone), its 46 where it is not (a computer)
        final slot = Theme.of(context).materialTapTargetSize == MaterialTapTargetSize.padded
            ? math.max(_round, kMinInteractiveDimension)
            : _round;
        final room = box.maxWidth - others * (slot + _gap);
        final wide = HomeShell.isWide(context);
        // Beside a cover in a wide window Play keeps its word, as the Play of Music on a Mac or an iPad does, unless the
        // column leaves it less than [_playLeast]
        final round =
            roundPlay ||
            // Upright, the pill is never narrower than [_compactPlayMin]: with less room than that it would overflow
            room < (inline ? _playLeast : (wide ? _playRoomy : _compactPlayMin));
        final playSize = roundPlay ? _artistPlay : _round;
        final playIconSize = roundPlay ? 38.0 : 28.0;
        final gap = roundPlay ? 16.0 : _gap;
        return Row(
          mainAxisAlignment: !inline
              ? MainAxisAlignment.center
              : MainAxisAlignment.start,
          children: [
            shuffle,
            SizedBox(width: gap),
            if (round)
              IconButton(
                onPressed: onPlay,
                tooltip: S.play,
                style: IconButton.styleFrom(
                  fixedSize: Size.square(playSize),
                  backgroundColor: p.primary,
                  foregroundColor: p.onPrimary,
                  shape: const CircleBorder(),
                ),
                icon: working == PlayWorking.play
                    ? playSpinner
                    : Icon(CupertinoIcons.play_fill, size: playIconSize),
              )
            else if (!inline)
              ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: _compactPlayMin,
                  maxWidth: room.clamp(_compactPlayMin, _compactPlayMax),
                  minHeight: _round,
                ),
                child: playButton(narrow: false),
              )
            else
              Expanded(child: playButton(narrow: narrow)),
            if (download != null)
              ...[SizedBox(width: gap), download!]
            else if (balance)
              ...[SizedBox(width: gap), SizedBox(width: slot)],
            if (more != null) ...[SizedBox(width: gap), more!],
          ],
        );
      },
    );
    if (!inline) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 18, 24, 4),
        child: buttons(narrow: false),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      // A page may give it its whole width
      child: Align(
        alignment: Alignment.centerLeft,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _inlineMax),
          child: LayoutBuilder(
            builder: (context, box) {
              // Four buttons in a column as narrow as the cover leave Play little: it takes the whole width, and the
              // round ones go under it. Not on a phone on its side, which has no height to spare, and not in a window on
              // its side at all (a tablet, a browser): there Play is a round button among the others, whatever the height
              final stacked =
                  box.maxWidth < _stackBelow &&
                  (download != null || more != null) &&
                  MediaQuery.sizeOf(context).height >= 480 &&
                  !HomeShell.isWide(context);
              if (!stacked) return buttons(narrow: true);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  playButton(narrow: false),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      shuffle,
                      if (download != null) ...[const SizedBox(width: 12), download!],
                      if (more != null) ...[const SizedBox(width: 12), more!],
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
