import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/connect/connect_wire.dart';
import '../../data/room_controller.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import '../connect_ui.dart';
import '../player_sheet.dart';
import 'artwork.dart';
import 'glass.dart';
import 'marquee_text.dart';
import 'mini_player.dart' show MiniPlayerCapsule;
import 'spinner.dart';

/// Where the mini player is when this device has no song and no room, and another device of the person is in one: the room,
/// what it is on and where, with a button that goes in. The words open the list of devices (to see where and to ask again),
/// and the button is a button of its own, so that a touch that meant to read cannot make this device play.
class RoomNearbyCapsule extends StatefulWidget {
  const RoomNearbyCapsule({
    super.key,
    required this.controller,
    required this.device,
    required this.room,
    required this.height,
    this.folded = 0,
  });

  final RoomController controller;
  final ConnectDevice device;
  final RoomPresence room;
  final double height;

  /// How far the bars are folded away, 0 to 1 (see `MiniPlayer.folded`): the words under the title and the button go first.
  final double folded;

  @override
  State<RoomNearbyCapsule> createState() => _RoomNearbyCapsuleState();
}

class _RoomNearbyCapsuleState extends State<RoomNearbyCapsule> {
  var _busy = false;

  Future<void> _join() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await joinRoomOf(context, widget.controller, widget.room);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final height = widget.height;
    final cover = math.min(44.0, MiniPlayerCapsule.coverOf(height));
    final fading = (1 - 2 * widget.folded).clamp(0.0, 1.0);
    final room = widget.room;
    final label = roomLabel(room);
    final device = widget.device.info?.name ?? '';
    // A room on a song says the song, then which room and where; one with none says the room, then where
    final where = room.title == null ? S.onDevice(device) : S.roomOnDevice(label, device);
    final title = room.title ?? S.roomTitle(label);
    return Glass(
      borderRadius: BorderRadius.circular(height / 2),
      child: SizedBox(
        height: height,
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                button: true,
                label: where,
                child: InkWell(
                  key: const ValueKey('room-nearby-open'),
                  onTap: () => showConnectSheet(context, widget.controller),
                  child: Row(
                    children: [
                      const SizedBox(width: MiniPlayerCapsule.coverInset),
                      if (room.thumb != null)
                        Artwork(url: room.thumb, size: cover, radius: PlayerSheetController.miniCoverRadius)
                      else
                        Container(
                          width: cover,
                          height: cover,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(PlayerSheetController.miniCoverRadius),
                            color: p.veilStrong,
                          ),
                          child: Icon(CupertinoIcons.person_3_fill, size: cover * 0.55, color: p.primary),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        // A bar of a fixed height: two lines of very large text would not fit, so the words stop at 1.3
                        child: MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1.3,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              MarqueeText(title, style: theme.titleSmall, rounds: MarqueeText.barRounds),
                              if (fading > 0)
                                Align(
                                  alignment: Alignment.topLeft,
                                  heightFactor: 1 - widget.folded,
                                  child: Opacity(
                                    opacity: fading,
                                    child: Row(
                                      children: [
                                        Icon(deviceIcon(widget.device.info?.kind ?? DeviceKind.phone), size: 14, color: p.primary),
                                        const SizedBox(width: 4),
                                        Expanded(
                                          child: Text(
                                            where,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.bodySmall?.copyWith(color: p.primary),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (fading > 0)
              Align(
                alignment: Alignment.centerLeft,
                widthFactor: 1 - widget.folded,
                child: Opacity(
                  opacity: fading,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: _JoinPill(key: const ValueKey('room-nearby-join'), height: height, busy: _busy, onPressed: _join),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The button that goes in: the words of the app's accent on a faint wash of it, as the card of a room on the home page has its
/// "Join", and not a solid block that outweighs the song beside it. The touch reaches past the wash, to the height of the bar.
class _JoinPill extends StatelessWidget {
  const _JoinPill({super.key, required this.height, required this.busy, required this.onPressed});

  final double height;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final hit = height.clamp(40.0, 48.0);
    final pill = hit - 10;
    return Semantics(
      button: true,
      enabled: !busy,
      label: S.enterRoomHere,
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: busy ? null : onPressed,
        child: ExcludeSemantics(
          child: SizedBox(
            height: hit,
            child: Center(
              child: Glass(
                alone: true,
                borderRadius: BorderRadius.circular(pill / 2),
                child: Container(
                height: pill,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                child: busy
                    ? SizedBox.square(dimension: 16, child: Spinner(color: p.primary))
                    : Text(
                        S.enterRoomHere,
                        maxLines: 1,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(color: p.primary, fontWeight: FontWeight.w600),
                      ),
              ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
