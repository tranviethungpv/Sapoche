import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../strings.dart';
import '../app_log.dart';
import '../models.dart';
import '../music_models.dart' show BlockedItem;
import 'recap_controller.dart';
import 'recap_report.dart' show RecapRange;
import 'recap_rows.dart';

/// When the phone tells the person that the Recap of a year is there, or null when it should not.
///
/// One notification a year, on 1 December at 10:00 on the clock of the person. If 1 December is behind (the app came into the
/// phone late, or the Recap was not enough then) it is the next 10:00 at least an hour away, as long as it is still December:
/// the notice is for the Recap of this year and has nothing to say in January, when the Home card does. A year that was told
/// (or that the person opened the Recap of, in December) is not told again.
class RecapReminderPlan {
  const RecapReminderPlan(this.year, this.at);

  final int year;
  final DateTime at;

  /// The hour of day the notice comes at.
  static const hour = 10;

  /// The notice does not come sooner than this after the plan is made: a notification that pops up as the person leaves the
  /// app is a poor welcome.
  static const lead = Duration(hours: 1);

  static RecapReminderPlan? next(DateTime now, {int? doneYear}) {
    final year = now.year;
    if (doneYear != null && doneYear >= year) return null;
    final release = DateTime(year, 12, 1, hour);
    if (now.isBefore(release)) return RecapReminderPlan(year, release);
    final earliest = now.add(lead);
    var at = DateTime(now.year, now.month, now.day, hour);
    if (at.isBefore(earliest)) at = DateTime(now.year, now.month, now.day + 1, hour);
    // After 31 December the Recap of the year is no news
    return at.year == year ? RecapReminderPlan(year, at) : null;
  }

  @override
  bool operator ==(Object other) => other is RecapReminderPlan && other.year == year && other.at == at;

  @override
  int get hashCode => Object.hash(year, at);

  @override
  String toString() => '$year at ${AppLog.stamp(at)}';
}

/// What the reminder keeps between runs of the app.
abstract class RecapReminderStore {
  /// The switch; true until the person turns it off.
  Future<bool> readOn();
  Future<void> writeOn(bool on);

  /// The last year that was told or opened, and the plan that the phone holds (`year|ms|title`), if any.
  Future<({int? done, String? plan})> readState();
  Future<void> writeState({int? done, String? plan});
}

class PrefsRecapReminderStore implements RecapReminderStore {
  const PrefsRecapReminderStore();

  static const _on = 'recap.reminder.on';
  static const _state = 'recap.reminder';

  @override
  Future<bool> readOn() async => (await SharedPreferences.getInstance()).getBool(_on) ?? true;

  @override
  Future<void> writeOn(bool on) async => (await SharedPreferences.getInstance()).setBool(_on, on);

  @override
  Future<({int? done, String? plan})> readState() async {
    final text = (await SharedPreferences.getInstance()).getString(_state);
    if (text == null) return (done: null, plan: null);
    try {
      final map = jsonDecode(text) as Map<String, Object?>;
      return (done: (map['done'] as num?)?.toInt(), plan: map['plan'] as String?);
    } on Object {
      return (done: null, plan: null);
    }
  }

  @override
  Future<void> writeState({int? done, String? plan}) async =>
      (await SharedPreferences.getInstance()).setString(_state, jsonEncode({'done': ?done, 'plan': ?plan}));
}

/// Tells the person, once a year, that their Recap is there: sets a local notification on the phone for 1 December (see
/// [RecapReminderPlan]) when there is enough listening to tell a story, takes it back when there is not any more, or when the person
/// turns it off or has seen the Recap, and never sends anything to a server. The phone holds the notification: it comes with the
/// app shut. Where a phone cannot (a browser, a TV) [supported] is false and nothing is asked of it.
///
/// A failure here is a line in the log; nothing else depends on it.
class RecapReminder extends ChangeNotifier {
  RecapReminder({
    required this._backend,
    required this._rows,
    required this._blocked,
    required this._store,
    required this._supported,
    DateTime Function()? now,
    this.checkGap = const Duration(hours: 20),
  }) : _now = now ?? DateTime.now;

  final Future<NoticePermission> Function({int? at, String title, String body, bool ask}) _backend;
  final Future<RecapRows> Function() _rows;
  final List<BlockedItem> Function() _blocked;
  final RecapReminderStore _store;
  final bool Function() _supported;
  final DateTime Function() _now;

  /// How long an answer to "is there enough" stands (the work is a whole year of rows).
  final Duration checkGap;

  bool _on = true;
  bool _loaded = false;
  NoticePermission? _permission;
  int? _done;
  String? _plan;
  DateTime? _checked;
  bool _enough = false;
  Future<void>? _running;
  bool _again = false;

  /// This device can set a notification for a later day (the phone lets the app plan one; a browser does not).
  bool get supported => _supported();

  /// The switch in the settings (true until the person turns it off).
  bool get on => _on;

  /// Whether the phone lets the app show it, as the last call heard; null before there was one.
  NoticePermission? get permission => _permission;

  /// The notice is set, or will be when the day comes: the switch is on, the phone allows and it is not done for the year.
  bool get active => _on && _permission == NoticePermission.granted;

  /// What the phone holds now, or null.
  RecapReminderPlan? get planned {
    final parts = (_plan ?? '').split('|');
    final year = parts.length > 1 ? int.tryParse(parts[0]) : null;
    final at = parts.length > 1 ? int.tryParse(parts[1]) : null;
    return year == null || at == null ? null : RecapReminderPlan(year, DateTime.fromMillisecondsSinceEpoch(at));
  }

  /// Reads what was kept, once.
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      _on = await _store.readOn();
      final state = await _store.readState();
      _done = state.done;
      _plan = state.plan;
    } on Object catch (e) {
      AppLog.w('recap', 'recap reminder: could not read what was kept: ${AppLog.describe(e)}');
    }
    notifyListeners();
  }

  /// The app goes to the back or comes back to the front: the reminder is looked after, at most once in [checkGap].
  Future<void> appMoved({required bool resumed}) async {
    // Going away is when there is time; coming back only if the last look is old
    if (!supported) return;
    if (resumed && _checked != null && _now().difference(_checked!) < checkGap) return;
    await reconcile();
  }

  /// The person opened the page of the Recap. In December it is the Recap of the year: the notice has nothing to tell.
  Future<void> pageOpened() async {
    final now = _now();
    if (!supported || now.month != DateTime.december || _done == now.year) return;
    await load();
    _done = now.year;
    AppLog.k('recap', 'recap reminder: the Recap of ${now.year} was opened, no notice');
    await _cancel();
  }

  /// The statistics were cleared, or something else changed what there is to tell: looks again at once.
  Future<void> changed() => reconcile(force: true);

  /// The switch of the settings, from a touch (the system's leave can only be asked for from one).
  Future<void> setOn(bool on) async {
    await load();
    _on = on;
    try {
      await _store.writeOn(on);
    } on Object catch (e) {
      AppLog.w('recap', 'recap reminder: could not keep the switch: ${AppLog.describe(e)}');
    }
    AppLog.k('recap', 'recap reminder: switch ${on ? 'on' : 'off'}');
    notifyListeners();
    await reconcile(force: true, ask: on);
  }

  /// Sets, moves or takes back the notification so that the phone holds what the rules say, and no more than one.
  Future<void> reconcile({bool force = false, bool ask = false}) async {
    if (!supported) return;
    await load();
    // One look at a time; a request that comes during one is served once more after it
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    final run = _running = _reconcile(force: force, ask: ask);
    try {
      await run;
    } finally {
      _running = null;
    }
    if (_again) {
      _again = false;
      await reconcile(force: true);
    }
  }

  Future<void> _reconcile({required bool force, required bool ask}) async {
    final now = _now();
    try {
      // The time of what the phone holds has come: it was told (or it will be, a little late), once is all
      final held = planned;
      if (held != null && !held.at.isAfter(now)) {
        _done = held.year;
        _plan = null;
        AppLog.k('recap', 'recap reminder: the time of $held came');
        await _keep();
      }
      var plan = _on ? RecapReminderPlan.next(now, doneYear: _done) : null;
      if (plan != null && !await _isEnough(now, force: force)) plan = null;
      final title = plan == null ? '' : S.recapReminderTitle(plan.year);
      final signature = plan == null ? null : '${plan.year}|${plan.at.millisecondsSinceEpoch}|$title';
      // What the phone holds is what is wanted: no call unless the person's touch asks for the system's leave
      if (signature == _plan && !ask) return;
      final answer = await _backend(
        at: plan?.at.millisecondsSinceEpoch,
        title: title,
        body: plan == null ? '' : S.recapReminderBody,
        ask: ask,
      );
      _permission = answer;
      if (signature != _plan) {
        if (plan != null) {
          AppLog.k('recap', 'recap reminder: set for $plan');
        } else if (_plan != null) {
          AppLog.k('recap', 'recap reminder: taken back (${_on ? 'not enough or told' : 'switched off'})');
        }
      }
      if (plan != null && answer == NoticePermission.denied) {
        AppLog.w('recap', 'recap reminder: the phone does not let the app show notifications');
      }
      _plan = signature;
      await _keep();
      notifyListeners();
    } on Object catch (e) {
      AppLog.w('recap', 'recap reminder: could not set it: ${AppLog.describe(e)}');
    }
  }

  Future<void> _cancel() async {
    try {
      _plan = null;
      await _backend(at: null, title: '', body: '', ask: false);
      await _keep();
    } on Object catch (e) {
      AppLog.w('recap', 'recap reminder: could not take it back: ${AppLog.describe(e)}');
    }
    notifyListeners();
  }

  Future<void> _keep() async {
    try {
      await _store.writeState(done: _done, plan: _plan);
    } on Object catch (e) {
      AppLog.w('recap', 'recap reminder: could not keep its state: ${AppLog.describe(e)}');
    }
  }

  /// Whether the year so far is enough to tell a story (30 songs, 5 artists), as the Recap page counts it. A day's answer stands.
  Future<bool> _isEnough(DateTime now, {required bool force}) async {
    final checked = _checked;
    if (!force && checked != null && now.difference(checked) < checkGap) return _enough;
    final rows = await _rows();
    final blocked = _blocked();
    final job = RecapJob(
      rows,
      RecapRange.year(now.year),
      {for (final b in blocked) if (!b.isArtist) b.key},
      {for (final b in blocked) if (b.isArtist) b.key},
      now.year,
    );
    final size = rows.days.length + rows.backfill.length;
    final report = size > RecapController.isolateRows && !kIsWeb ? await compute(recapWork, job) : recapWork(job);
    _checked = now;
    _enough = report.enough;
    return _enough;
  }
}
