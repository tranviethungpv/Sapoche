import 'package:flutter/widgets.dart';

import '../../data/app_log.dart';
import '../../data/room_controller.dart';

/// What a sheet about the room is built in: it closes, with whatever is open over it, once this device is out of the room
/// (removed by the owner, or the room left from another place). Left standing, it was an empty chat with nobody in it.
///
/// A sheet that opens before the room is there (from a notice, as the app starts) waits for it: only leaving closes.
class WhileInRoom extends StatefulWidget {
  const WhileInRoom({super.key, required this.controller, required this.child});

  final RoomController controller;
  final Widget child;

  @override
  State<WhileInRoom> createState() => _WhileInRoomState();
}

class _WhileInRoomState extends State<WhileInRoom> {
  bool _in = false;

  @override
  void initState() {
    super.initState();
    _in = widget.controller.snapshot.inRoom;
    widget.controller.addListener(_look);
  }

  @override
  void didUpdateWidget(WhileInRoom old) {
    super.didUpdateWidget(old);
    if (old.controller == widget.controller) return;
    old.controller.removeListener(_look);
    widget.controller.addListener(_look);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_look);
    super.dispose();
  }

  void _look() {
    final now = widget.controller.snapshot.inRoom;
    if (now == _in) return;
    _in = now;
    final route = ModalRoute.of(context);
    if (now || route == null || !route.isActive) return;
    AppLog.k('ui', 'a sheet of the room closes: out of the room');
    Navigator.of(context)
      ..popUntil((r) => r == route)
      ..pop();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
