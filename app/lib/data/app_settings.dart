import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'calm.dart';
import 'glass_config.dart';
import 'shelf_stats.dart';
import 'tv_mode.dart';

export 'calm.dart' show EffectsLevel;
export 'tv_mode.dart' show TvMode;

/// How the full player is drawn: laid out like the players of two other music apps. A phone that still has the name of
/// the style removed in 2026 (`classic`) stored gets [defaultStyle].
/// The settings name them after those apps: what each looks like differs from a phone to a tablet.
enum PlayerStyle {
  spotify,
  appleMusic;

  /// The style of a phone that has not chosen: the full cover.
  static const defaultStyle = appleMusic;
}

/// Preferences that only concern how the app looks on this phone.
class AppSettings extends ChangeNotifier {
  AppSettings._(this._prefs, Random? shelfRandom)
    : _themeMode = _read(_prefs),
      _language = _prefs.getString(_languageKey),
      _avatar = _readAvatar(_prefs),
      shelves = ShelfStats(_prefs, random: shelfRandom) {
    Calm.chosen = _readEffects(_prefs);
    GlassConfig.tint.value = glassTint;
    GlassConfig.chooseLiquid(_prefs.getBool(_liquidKey));
    Tv.mode = tvMode;
  }

  final SharedPreferences _prefs;

  /// Which rows of the home page the person touches, and so the order to show them in.
  final ShelfStats shelves;
  ThemeMode _themeMode;
  String? _language;
  Uint8List? _avatar;

  /// [shelfRandom] draws the order of the rows of the home page; a test gives it one that always draws the same.
  static Future<AppSettings> load({Random? shelfRandom}) async =>
      AppSettings._(await SharedPreferences.getInstance(), shelfRandom);

  ThemeMode get themeMode => _themeMode;

  set themeMode(ThemeMode mode) {
    if (mode == _themeMode) return;
    _themeMode = mode;
    _prefs.setString(_key, mode.name);
    notifyListeners();
  }

  /// How the full player is drawn on this phone. Not in the backup: it is a look, like the theme. It has a notifier of
  /// its own and does not wake [AppSettings]'s listeners: the whole app listens to those (the theme, the language), and
  /// a change that only the player and one list of Settings care about would build all of it again.
  PlayerStyle get playerStyle => playerStyleListenable.value;

  late final ValueNotifier<PlayerStyle> playerStyleListenable = ValueNotifier(
    PlayerStyle.values.asNameMap()[_prefs.getString(_playerStyleKey)] ??
        PlayerStyle.defaultStyle,
  );

  set playerStyle(PlayerStyle style) {
    if (style == playerStyle) return;
    _prefs.setString(_playerStyleKey, style.name);
    playerStyleListenable.value = style;
  }

  /// Whether the line of the lyrics being sung runs under the cover, in the player of the style of Spotify. Like
  /// [playerStyle] it has a notifier of its own and is not in the backup.
  late final ValueNotifier<bool> lyricsLine = ValueNotifier(
    _prefs.getBool(_lyricsLineKey) ?? true,
  )..addListener(() => _prefs.setBool(_lyricsLineKey, lyricsLine.value));

  /// The colour the person picked for the app; null keeps the pink it was designed in.
  Color? get accent {
    final value = _prefs.getInt(_accentKey);
    return value == null ? null : Color(value);
  }

  set accent(Color? color) {
    if (color == accent) return;
    if (color == null) {
      _prefs.remove(_accentKey);
    } else {
      _prefs.setInt(_accentKey, color.toARGB32());
    }
    notifyListeners();
  }

  /// When the sheet about [version] last came up; null if it never has.
  DateTime? updateSheetShown(String version) {
    final millis = _prefs.getInt('$_updateSheetKey$version');
    return millis == null ? null : DateTime.fromMillisecondsSinceEpoch(millis);
  }

  void updateSheetWasShown(String version, DateTime at) =>
      _prefs.setInt('$_updateSheetKey$version', at.millisecondsSinceEpoch);

  /// Whether the card of the Recap on the home page was put away for the moment [key] (see `RecapMoment.key`).
  bool recapCardHidden(String key) => _prefs.getBool('$_recapCardKey$key') ?? false;

  /// Whether there is known to be enough heard for the card of the moment [key] to have a story behind it: kept, so that the
  /// card is there from the first frame of the home page and is not worked out again.
  bool recapCardReady(String key) => _prefs.getBool('$_recapReadyKey$key') ?? false;

  void setRecapCardReady(String key, bool ready) {
    if (recapCardReady(key) == ready) return;
    ready ? _prefs.setBool('$_recapReadyKey$key', true) : _prefs.remove('$_recapReadyKey$key');
    notifyListeners();
  }

  /// Whether the line that asks the person to sign in to keep their Recap was put away less than 30 days before [now].
  bool recapKeepHidden(DateTime now) {
    final at = _prefs.getInt(_recapKeepKey);
    return at != null && now.difference(DateTime.fromMillisecondsSinceEpoch(at)) < const Duration(days: 30);
  }

  void hideRecapKeep(DateTime now) {
    _prefs.setInt(_recapKeepKey, now.millisecondsSinceEpoch);
    notifyListeners();
  }

  void hideRecapCard(String key) {
    _prefs.setBool('$_recapCardKey$key', true);
    notifyListeners();
  }

  /// Which effects level the person picked in Settings; null while they have not chosen, when the phone's own
  /// capability decides ([Calm.level] is what is in force).
  EffectsLevel? get effects => _readEffects(_prefs);

  set effects(EffectsLevel? value) {
    if (value == null) {
      _prefs.remove(_effectsKey);
      _prefs.remove(_lightEffectsKey);
    } else {
      _prefs.setString(_effectsKey, value.name);
      _prefs.remove(_lightEffectsKey);
    }
    Calm.chosen = value;
    notifyListeners();
  }

  /// Whether the person turned Liquid Glass on or off in Settings; null while they have not chosen, when the phone decides
  /// ([GlassConfig.liquid] is what is in force).
  bool? get liquidGlass => _prefs.getBool(_liquidKey);

  set liquidGlass(bool? value) {
    if (value == null) {
      _prefs.remove(_liquidKey);
    } else {
      _prefs.setBool(_liquidKey, value);
    }
    GlassConfig.chooseLiquid(value);
    notifyListeners();
  }

  /// How much of a veil the glass has, 0 (clear) to 1 (tinted); [GlassConfig.defaultTint] until the person moves the slider.
  double get glassTint =>
      (_prefs.getDouble(_glassTintKey) ?? GlassConfig.defaultTint).clamp(
        0.0,
        1.0,
      );

  set glassTint(double value) {
    _prefs.setDouble(_glassTintKey, value);
    GlassConfig.setTint(value);
    notifyListeners();
  }

  /// Whether the app draws for a TV: the device's own word, or the person's.
  TvMode get tvMode =>
      TvMode.values.asNameMap()[_prefs.getString(_tvModeKey)] ?? TvMode.auto;

  set tvMode(TvMode value) {
    if (value == tvMode) return;
    _prefs.setString(_tvModeKey, value.name);
    Tv.mode = value;
    notifyListeners();
  }

  /// The rows at the top of the Library as the person arranged them (Edit, as in Apple Music): every id of [all] once,
  /// in their order, with whether it is shown. Ids they have not seen yet (a row added in a later version) come last,
  /// shown; ids no longer offered are dropped.
  List<({String id, bool shown})> libraryRows(List<String> all) {
    final kept = _prefs.getStringList(_libraryRowsKey) ?? const [];
    final rows = <({String id, bool shown})>[];
    for (final entry in kept) {
      final hidden = entry.startsWith('-');
      final id = hidden ? entry.substring(1) : entry;
      if (all.contains(id) && rows.every((r) => r.id != id)) {
        rows.add((id: id, shown: !hidden));
      }
    }
    for (final id in all) {
      if (rows.every((r) => r.id != id)) rows.add((id: id, shown: true));
    }
    return rows;
  }

  void keepLibraryRows(List<({String id, bool shown})> rows) {
    _prefs.setStringList(_libraryRowsKey, [
      for (final r in rows) r.shown ? r.id : '-${r.id}',
    ]);
    notifyListeners();
  }

  /// The language the person picked, one of `S.languages`; null follows the phone's language.
  String? get language => _language;

  set language(String? code) {
    if (code == _language) return;
    _language = code;
    if (code == null) {
      _prefs.remove(_languageKey);
    } else {
      _prefs.setString(_languageKey, code);
    }
    notifyListeners();
  }

  /// When the person last answered "not now" to the offer of notices of the chat; null if they never did.
  DateTime? get noticeOfferedAt {
    final ms = _prefs.getInt(_noticeOfferedKey);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  set noticeOfferedAt(DateTime? at) {
    if (at == null) {
      _prefs.remove(_noticeOfferedKey);
    } else {
      _prefs.setInt(_noticeOfferedKey, at.millisecondsSinceEpoch);
    }
  }

  /// The person's own picture, shown on this phone only; null while they have not chosen one.
  Uint8List? get avatar => _avatar;

  set avatar(Uint8List? bytes) {
    _avatar = bytes;
    if (bytes == null) {
      _prefs.remove(_avatarKey);
    } else {
      _prefs.setString(_avatarKey, base64Encode(bytes));
    }
    notifyListeners();
  }

  /// The picture on this phone is the one of the Google account, not one the person chose (see `AccountProfile`); a
  /// new sign-in may replace it, a chosen one is never replaced.
  bool get avatarFromAccount => _prefs.getBool(_avatarFromAccountKey) ?? false;

  set avatarFromAccount(bool on) {
    _prefs.setBool(_avatarFromAccountKey, on);
    notifyListeners();
  }

  /// The name of this phone is the one of the Google account, not one the person typed.
  bool get nameFromAccount => _prefs.getBool(_nameFromAccountKey) ?? false;

  set nameFromAccount(bool on) {
    _prefs.setBool(_nameFromAccountKey, on);
    notifyListeners();
  }

  /// The Recap may ask MusicBrainz for the genre and country of the artists heard most (their names go, nothing else).
  bool get recapGenres => _prefs.getBool(_recapGenresKey) ?? true;

  set recapGenres(bool on) {
    _prefs.setBool(_recapGenresKey, on);
    notifyListeners();
  }

  /// The Story of the Recap plays a stretch of the song on its card, when nothing else plays; off, it is silent.
  bool get storyMusic => _prefs.getBool(_storyMusicKey) ?? true;

  set storyMusic(bool on) {
    _prefs.setBool(_storyMusicKey, on);
    notifyListeners();
  }

  /// The person has been told that a name or photo changed here only applies on this phone.
  bool get profileNoticeSeen => _prefs.getBool(_profileNoticeKey) ?? false;

  set profileNoticeSeen(bool on) => _prefs.setBool(_profileNoticeKey, on);

  /// The person has been told, once on this device, that the sleep timer and the comments are in the "…" of the player.
  bool get playerMenuHintSeen => _prefs.getBool(playerMenuHintKey) ?? false;

  set playerMenuHintSeen(bool on) => _prefs.setBool(playerMenuHintKey, on);

  static Uint8List? _readAvatar(SharedPreferences prefs) {
    final text = prefs.getString(_avatarKey);
    if (text == null) return null;
    try {
      return base64Decode(text);
    } on FormatException {
      return null;
    }
  }

  static const _avatarKey = 'avatar';
  static const _avatarFromAccountKey = 'avatarFromAccount';
  static const _nameFromAccountKey = 'nameFromAccount';
  static const _profileNoticeKey = 'profileNoticeSeen';
  static const playerMenuHintKey = 'playerMenuHintSeen';
  static const _recapGenresKey = 'recapGenres';
  static const _storyMusicKey = 'storyMusic';
  static const _noticeOfferedKey = 'noticeOfferedAt';
  static const _key = 'theme_mode';
  static const _languageKey = 'language';
  static const _effectsKey = 'effects';
  static const _lightEffectsKey = 'light_effects';
  static const _glassTintKey = 'glass_tint';
  static const _liquidKey = 'liquid_glass';
  static const _accentKey = 'accent';
  static const _playerStyleKey = 'player_style';
  static const _lyricsLineKey = 'lyrics_line';
  static const _tvModeKey = 'tv_mode';
  static const _libraryRowsKey = 'library_rows';
  static const _updateSheetKey = 'update_sheet_';
  static const _recapCardKey = 'recap_card_';
  static const _recapReadyKey = 'recap_ready_';
  static const _recapKeepKey = 'recap_keep_hidden_at';

  static ThemeMode _read(SharedPreferences prefs) =>
      ThemeMode.values.asNameMap()[prefs.getString(_key)] ?? ThemeMode.system;

  static EffectsLevel? _readEffects(SharedPreferences prefs) {
    final saved = EffectsLevel.values.asNameMap()[prefs.getString(_effectsKey)];
    if (saved != null) return saved;
    final legacy = prefs.getBool(_lightEffectsKey);
    if (legacy == null) return null;
    return legacy ? EffectsLevel.light : EffectsLevel.full;
  }
}
