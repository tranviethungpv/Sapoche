import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../app_settings.dart';
import '../photo_picker.dart';
import '../room_controller.dart';

/// Gets the bytes of the photo at an address, or null when it cannot be had.
typedef PhotoFetch = Future<Uint8List?> Function(Uri url);

/// The name and photo of the Google account, put to use as this phone's own when the person signs in. What the person
/// chose on this phone is never replaced by a sign-in (only by asking, [useAccount]); a name or photo that came from an
/// account is replaced by the next account's. Nothing here goes to the server: the name and photo only apply on this phone
/// (and to the room, as any name and photo of this phone do).
class AccountProfile {
  AccountProfile({
    required this.room,
    required this.settings,
    PhotoFetch? fetch,
  }) : _fetch = fetch ?? fetchPhoto;

  final RoomController room;
  final AppSettings settings;
  final PhotoFetch _fetch;

  /// The name this phone shows: the one in the room, or the one it has when not in one.
  String get name => room.snapshot.me?.name ?? room.profile.name ?? '';

  /// Called when someone signs in. Fills what this phone has not been given by the person.
  Future<void> adopt({String? name, String? photoUrl}) async {
    final mine = this.name;
    if (name != null &&
        name.isNotEmpty &&
        (mine.isEmpty || settings.nameFromAccount)) {
      await _setName(name);
    }
    if (settings.avatar == null || settings.avatarFromAccount) {
      await _setPhoto(photoUrl);
    }
  }

  /// The person asked for the name and photo of the account back, whatever they had put in their place.
  Future<void> useAccount({String? name, String? photoUrl}) async {
    if (name != null && name.isNotEmpty) await _setName(name);
    await _setPhoto(photoUrl);
  }

  /// The person signed out: the photo of the account does not stay on this phone for the next one to see. A photo the person
  /// chose stays; so does the name, which a room needs.
  Future<void> release() async {
    if (!settings.avatarFromAccount) return;
    settings.avatar = null;
    settings.avatarFromAccount = false;
    await room.shareAvatar(null);
  }

  /// The person typed their own name, or chose or took away their own photo: it is theirs from now on.
  void choseName() => settings.nameFromAccount = false;
  void chosePhoto() => settings.avatarFromAccount = false;

  /// Whether the name and photo on this phone are the account's.
  bool get isAccounts =>
      settings.nameFromAccount &&
      (settings.avatarFromAccount || settings.avatar == null);

  Future<void> _setName(String name) async {
    settings.nameFromAccount = true;
    await room.rename(name);
  }

  Future<void> _setPhoto(String? url) async {
    if (url == null || url.isEmpty) {
      // The account has no photo: the last account's must not stay
      if (settings.avatarFromAccount || settings.avatar != null) {
        settings.avatar = null;
        settings.avatarFromAccount = false;
        unawaited(room.shareAvatar(null));
      }
      return;
    }
    Uint8List? bytes;
    try {
      bytes = await _fetch(sizedPhoto(url));
    } on Object {
      return;
    }
    if (bytes == null) return;
    final small = await compute(squareAvatar, bytes);
    if (small == null) return;
    settings.avatar = small;
    settings.avatarFromAccount = true;
    unawaited(room.shareAvatar(small));
  }

  /// Google's photo addresses end in a size (`=s96-c`): the avatar is drawn up to 96 dp, so 256 px is asked for.
  @visibleForTesting
  static Uri sizedPhoto(String url) =>
      Uri.parse(url.replaceFirst(RegExp(r'=s\d+(-c)?$'), '=s256-c'));
}

/// The photo from Google's server, with nothing of the person sent along (the address is all there is).
Future<Uint8List?> fetchPhoto(Uri url) async {
  final response = await http.get(url).timeout(const Duration(seconds: 10));
  return response.statusCode == 200 ? response.bodyBytes : null;
}
