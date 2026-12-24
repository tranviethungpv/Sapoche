import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../data/room_controller.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import 'focus_nav.dart';
import 'touch_box.dart';
import 'motion.dart';

/// The volume of the device, between a quiet and a loud speaker, as in Apple Music. It follows the buttons of the phone
/// and grows under the finger like the seek bar above it.
class VolumeBar extends StatefulWidget {
  const VolumeBar({super.key, required this.controller, this.snug = false});

  final RoomController controller;

  /// As on Apple's iPad: the line as thick as the seek bar over it, and the quiet speaker at the very edge.
  final bool snug;

  @override
  State<VolumeBar> createState() => _VolumeBarState();
}

class _VolumeBarState extends State<VolumeBar> {
  bool _dragging = false;

  void _set(double dx, double width) {
    widget.controller.setVolume((dx / width).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    Widget speaker(IconData icon) =>
        Icon(icon, size: 20, color: p.textSecondary);
    return Semantics(
      label: S.volume,
      slider: true,
      child: Row(
        children: [
          if (widget.snug)
            SizedOverflowBox(
              size: const Size(12, 20),
              child: speaker(Icons.volume_mute_rounded),
            )
          else
            speaker(Icons.volume_mute_rounded),
          const SizedBox(width: 12),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => KeySlider(
                onStep: (way) => widget.controller.setVolume(
                  widget.controller.volume.value + way * 0.0625,
                ),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (d) {
                    setState(() => _dragging = true);
                    _set(d.localPosition.dx, box.maxWidth);
                  },
                  onHorizontalDragUpdate: (d) =>
                      _set(d.localPosition.dx, box.maxWidth),
                  onHorizontalDragEnd: (_) => setState(() => _dragging = false),
                  onHorizontalDragCancel: () =>
                      setState(() => _dragging = false),
                  onTapUp: (d) => _set(d.localPosition.dx, box.maxWidth),
                  child: SizedBox(
                    height: barTouchHeight(context, 32),
                    child: Center(
                      child: ValueListenableBuilder<double>(
                        valueListenable: widget.controller.volume,
                        builder: (context, level, _) =>
                            TweenAnimationBuilder<double>(
                              tween: Tween(end: _dragging ? 10 : (widget.snug ? 7 : 5)),
                              duration: Motion.of(context, Motion.quick),
                              curve: Curves.easeOut,
                              builder: (context, height, _) => ClipRRect(
                                borderRadius: BorderRadius.circular(height),
                                child: Stack(
                                  children: [
                                    Container(height: height, color: p.track),
                                    FractionallySizedBox(
                                      widthFactor: level,
                                      child: Container(
                                        height: height,
                                        color: p.played,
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
              ),
            ),
          ),
          const SizedBox(width: 12),
          speaker(CupertinoIcons.speaker_2_fill),
        ],
      ),
    );
  }
}
