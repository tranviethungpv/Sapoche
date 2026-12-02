import 'dart:async';

import 'package:flutter/foundation.dart';

import '../app_log.dart';
import 'account_client.dart';
import 'account_controller.dart';

enum PairPhase {
  /// The code is shown, and nobody has used it yet.
  waiting,

  /// A signed-in device left its session, and this device took it.
  signedIn,

  /// The code ran out, or was never good.
  expired,
}

/// A code that a device which cannot sign in itself (a TV, a phone with no Google) shows, until a signed-in device is given it
/// by the person and leaves its session under it (`POST /account/pair`, docs/plans/2026-12-01-google-account.md Q5, N3). It asks the
/// server for what was left every few seconds, until it is there or the code runs out.
class Pairing extends ChangeNotifier {
  Pairing(this._account, this._client, this.offer, {this.every = const Duration(seconds: 2), DateTime Function()? now})
    : _now = now ?? DateTime.now {
    _until = _now().add(Duration(seconds: offer.ttl));
    _timer = Timer.periodic(every, (_) => unawaited(_look()));
  }

  final AccountController _account;
  final AccountClient _client;
  final PairOffer offer;
  final Duration every;
  final DateTime Function() _now;
  late final DateTime _until;
  Timer? _timer;
  var _phase = PairPhase.waiting;
  var _looking = false;

  PairPhase get phase => _phase;

  /// The code as it is shown and typed: two groups of four.
  String get code => '${offer.code.substring(0, 4)}-${offer.code.substring(4)}';

  Future<void> _look() async {
    if (_looking || _phase != PairPhase.waiting) return;
    _looking = true;
    try {
      if (_now().isAfter(_until)) return _end(PairPhase.expired);
      final left = await _client.pairTake(offer.code, offer.secret);
      if (left == null) return;
      await _account.adoptPaired(left);
      _end(PairPhase.signedIn);
    } on AccountException catch (e) {
      // No network for a moment is no reason to give up; a code the server does not know any more is
      if (e.failure == AccountFailure.noCode) _end(PairPhase.expired);
    } finally {
      _looking = false;
    }
  }

  void _end(PairPhase phase) {
    AppLog.i('account', 'pairing ended: ${phase.name}');
    _phase = phase;
    _timer?.cancel();
    notifyListeners();
  }

  /// The person closed the screen: nothing more is asked.
  void cancel() {
    _timer?.cancel();
    _phase = PairPhase.expired;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
