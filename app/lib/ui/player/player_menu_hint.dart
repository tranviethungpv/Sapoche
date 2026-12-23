import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/app_log.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import '../player_sheet.dart';
import '../scope.dart';
import '../widgets/motion.dart';

/// Says once on a device, the first time the player of the full cover stands open, that the sleep timer and the comments
/// are in the "…" ([child]): the two buttons were in the bottom row before. A small note under the button (or over it,
/// where there is no room), gone at a touch anywhere, after a while, or as the player goes.
class PlayerMenuHint extends StatefulWidget {
  const PlayerMenuHint({super.key, required this.child});

  final Widget child;

  @override
  State<PlayerMenuHint> createState() => _PlayerMenuHintState();
}

class _PlayerMenuHintState extends State<PlayerMenuHint> {
  final _overlay = OverlayPortalController();
  PlayerSheetController? _sheet;
  Timer? _wait;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final sheet = PlayerSheetScope.of(context);
    if (sheet == _sheet) return;
    _sheet?.position.removeListener(_look);
    _sheet = sheet;
    if (AppScope.of(context).settings.playerMenuHintSeen) return;
    sheet.position.addListener(_look);
    _look();
  }

  @override
  void dispose() {
    _sheet?.position.removeListener(_look);
    _wait?.cancel();
    super.dispose();
  }

  bool get _open => _sheet?.position.value == 1;

  /// Shows it a moment after the player has come to rest, and puts it away as the player leaves.
  void _look() {
    if (!_open) {
      _wait?.cancel();
      _wait = null;
      if (_overlay.isShowing) _hide();
      return;
    }
    if (_wait != null || _overlay.isShowing) return;
    _wait = Timer(Waits.beat, () {
      _wait = null;
      final settings = AppScope.of(context).settings;
      // Another "…" (the panel's) may have said it meanwhile; a sheet or a menu over the player waits for the next time
      if (!_open ||
          settings.playerMenuHintSeen ||
          !(ModalRoute.of(context)?.isCurrent ?? true)) {
        return;
      }
      settings.playerMenuHintSeen = true;
      AppLog.k('ui', 'player menu hint: shown');
      setState(_overlay.show);
      _wait = Timer(Waits.offer, _hide);
    });
  }

  void _hide() {
    _wait?.cancel();
    _wait = null;
    if (mounted && _overlay.isShowing) setState(_overlay.hide);
  }

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: _overlay,
    overlayChildBuilder: _note,
    child: widget.child,
  );

  Widget _note(BuildContext overlay) {
    final box = context.findRenderObject();
    final over = Overlay.of(context).context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || over is! RenderBox) {
      return const SizedBox.shrink();
    }
    final at = box.localToGlobal(Offset.zero, ancestor: over) & box.size;
    final window = over.size;
    final p = context.palette;
    const width = 232.0, arrow = 8.0;
    final left = (at.center.dx - width + 40).clamp(12.0, window.width - width - 12);
    final below = at.bottom + 120 < window.height;
    final tip = CustomPaint(
      size: const Size(18, arrow),
      painter: _Arrow(p.text, up: below),
    );
    return Stack(
      children: [
        // A touch anywhere puts it away, and still does what it does
        Positioned.fill(
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => _hide(),
          ),
        ),
        Positioned(
          left: left,
          width: width,
          top: below ? at.bottom - 2 : null,
          bottom: below ? null : window.height - at.top - 2,
          child: IgnorePointer(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: Motion.of(context, Motion.medium),
              builder: (context, t, child) => Opacity(opacity: t, child: child),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (below) _under(tip, at.center.dx - left),
                  Semantics(
                    liveRegion: true,
                    child: DecoratedBox(
                      key: const ValueKey('player-menu-hint'),
                      decoration: BoxDecoration(
                        color: p.text,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Text(
                          S.playerMenuHint,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(color: p.base),
                        ),
                      ),
                    ),
                  ),
                  if (!below) _under(tip, at.center.dx - left),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _under(Widget tip, double dx) => Padding(
    padding: EdgeInsets.only(left: dx - 9),
    child: Align(alignment: Alignment.centerLeft, child: tip),
  );
}

class _Arrow extends CustomPainter {
  const _Arrow(this.color, {required this.up});

  final Color color;
  final bool up;

  @override
  void paint(Canvas canvas, Size size) {
    final foot = up ? size.height : 0.0;
    canvas.drawPath(
      Path()
        ..moveTo(0, foot)
        ..lineTo(size.width / 2, size.height - foot)
        ..lineTo(size.width, foot)
        ..close(),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_Arrow old) => old.color != color || old.up != up;
}
