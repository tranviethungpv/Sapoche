import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui' show PlatformDispatcher;

import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web/web.dart' as web;

import '../backend.dart';
import '../comments.dart';
import '../log_line.dart';
import 'library_disk_web.dart';
import 'library_store.dart';
import 'media_controls_web.dart';
import 'push_port_web.dart';
import 'screen_wake_port_web.dart';
import 'transparency_port_web.dart';
import 'web_backend.dart';
import 'youtube_player_web.dart';

/// A browser: the room connection and the sync in Dart, the sound from the YouTube player of the page.
Future<Backend> createBackend() async {
  // A link to a room opens the app on it once, and is not asked again when the page is loaded again
  final prefs = await SharedPreferences.getInstance();
  // The key of a link (see index.html), kept for the next visits
  try {
    final sent = web.window.sessionStorage.getItem('sapoche.setupKey');
    if (sent != null && sent.trim().isNotEmpty) await prefs.setString('web.key', sent.trim());
    web.window.sessionStorage.removeItem('sapoche.setupKey');
  } on Object {
    // A browser that keeps nothing for a page (it may refuse even to say so) still opens the app
  }
  final invite = Uri.base.queryParameters['join']?.toUpperCase();
  final fromNotice = Uri.base.queryParameters['chat'] == '1';
  // The secret of a room whose chat is end-to-end encrypted is in the link after a #: it is taken out of the address
  // at once, so that it stays out of the history
  final inviteSecret = Uri.base.fragment.split('&').where((p) => p.startsWith('k=')).map((p) => p.substring(2)).firstOrNull;
  // The key of a synced library is in the address after a # as well, and goes out of it at once
  final syncCode = Uri.base.fragment.split('&').where((p) => p.startsWith('sync=')).map((p) => p.substring(5)).firstOrNull;
  if (invite != null || syncCode != null) web.window.history.replaceState(null, '', web.window.location.pathname);
  final disk = IndexedDbDisk();
  String? stored;
  Map<String, String>? storedParts;
  var keeping = true;
  String? unread;
  try {
    // A browser that never answers (IndexedDB can hang, in a private window or in Safari) must not keep the app waiting
    final parts = await disk.readParts(LibraryStore.allParts).timeout(const Duration(seconds: 4));
    if (parts.containsKey(LibraryStore.partCore)) {
      storedParts = parts;
    } else {
      stored = await disk.read().timeout(const Duration(seconds: 4));
    }
  } on Object catch (e) {
    // The library then lasts until the page closes: it is not written over what the browser may still hold
    keeping = false;
    unread = '$e';
    web.console.log('library: could not read the stored library: $e'.toJS);
  }
  // Read from the build the page came from; a page that cannot say still opens, it just does not tell its version
  final appVersion = await PackageInfo.fromPlatform().then<String?>((info) => info.version, onError: (_) => null);
  final backend = WebBackend(
    library: LibraryStore(
      disk: keeping ? disk : null,
      stored: stored,
      storedParts: storedParts,
    ),
    player: YoutubePlayer(),
    prefs: prefs,
    // The room server serves this app, so its address is where the page came from
    defaultServer: web.window.location.origin,
    region: () => PlatformDispatcher.instance.locale.countryCode ?? 'US',
    online: () => web.window.navigator.onLine,
    invite: invite != null && RegExp(r'^[A-Z0-9]{6}$').hasMatch(invite)
        ? invite
        : null,
    openChat: fromNotice,
    inviteSecret: inviteSecret,
    syncCode: syncCode,
    // The service worker of the page opens the previews of notices with the secrets kept here
    secretsDisk: IndexedDbDisk(name: 'sapoche-keys', key: 'secrets'),
    onShare: _share,
    media: BrowserMediaControls(),
    push: createPushPort(),
    transparency: createTransparencyPort(),
    screenWake: createScreenWakePort(),
    appVersion: appVersion,
    sink: (line) => web.console.log(line.toJS),
    environment: () => [
      'platform: ${web.window.navigator.platform}',
      'browser: ${web.window.navigator.userAgent}',
      'locale: ${web.window.navigator.language}',
      'installed: ${web.window.matchMedia('(display-mode: standalone)').matches ? 'yes, as an app' : 'no, a tab'}',
      'network: ${web.window.navigator.onLine ? 'online' : 'offline'}${_connection()}',
      'library kept by the browser: ${keeping ? 'yes' : 'no, for this page only'}',
      'page: ${web.document.visibilityState}',
      'autoplay discovery: ${prefs.getString('web.autoplay_discovery') ?? 'auto'}',
    ],
  );
  if (unread != null) {
    backend
        .note(
          'could not read the stored library: $unread',
          tag: 'library',
          level: LogLevel.warn,
        )
        .ignore();
  }
  // A page that goes away does not wait for the pause before a write
  web.document.addEventListener('visibilitychange', ((web.Event _) {
    final hidden = web.document.visibilityState == 'hidden';
    backend.note(hidden ? 'the page went to the background' : 'the page is on the screen', tag: 'app', level: LogLevel.main).ignore();
    if (hidden) backend.flush().ignore();
  }).toJS);
  // A page that is online again looks once more for the songs autoplay could not find
  web.window.addEventListener('online', ((web.Event _) {
    backend.note('network: online${_connection()}', tag: 'net', level: LogLevel.main).ignore();
    backend.networkBack();
  }).toJS);
  web.window.addEventListener('offline', ((web.Event _) => backend.note('network lost', tag: 'net', level: LogLevel.warn).ignore()).toJS);
  return backend;
}

/// What the browser says of its network (Chrome and Edge do, Safari and Firefox do not), as `, 4g, 10 Mbps`.
String _connection() {
  final navigator = web.window.navigator as JSObject;
  if (!navigator.has('connection')) return '';
  final connection = navigator['connection'] as JSObject?;
  if (connection == null) return '';
  final type = (connection['effectiveType'] as JSString?)?.toDart;
  final mbps = (connection['downlink'] as JSNumber?)?.toDartDouble;
  final saveData = (connection['saveData'] as JSBoolean?)?.toDart == true;
  return '${type == null ? '' : ', $type'}${mbps == null ? '' : ', ${mbps.toStringAsFixed(1)} Mbps'}${saveData ? ', data saver on' : ''}';
}

/// A page cannot ask YouTube for comments itself (no CORS): the room server does, as it does for YouTube Music.
CommentsTransport createCommentsTransport(Backend backend) => (backend as WebBackend).askComments;

/// The share sheet where the browser has one (phones), else the clipboard.
Future<void> _share(String text) async {
  final navigator = web.window.navigator;
  if ((navigator as JSObject).has('share')) {
    await navigator.share(web.ShareData(text: text)).toDart;
  } else {
    await navigator.clipboard.writeText(text).toDart;
  }
}
