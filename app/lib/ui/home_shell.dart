import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'widgets/ambient_backdrop.dart';
import 'widgets/liquid/glass_surfaces.dart';
import 'widgets/liquid/glass_snack_bar.dart';
import 'account_dialogs.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import '../data/app_log.dart';
import '../data/ios_update.dart';
import '../data/page_reload.dart';
import '../data/glass_config.dart';
import '../data/room_controller.dart';
import '../data/setup_link.dart';
import '../data/update_controller.dart';
import '../data/update_nudge.dart';
import '../data/version_check.dart';
import '../strings.dart';
import '../theme/theme.dart';
import 'chat_sheet.dart';
import 'focus_zones.dart';
import 'home_page.dart';
import 'library_page.dart';
import 'player/video_controls.dart' show VideoFullScreen, openVideoFullScreen;
import 'player_sheet.dart';
import 'recap/recap_page.dart' show openRecap;
import 'room_page.dart';
import 'rooms_sheet.dart';
import 'connect_ui.dart' show RemoteVolumeKeys, connectOf, roomOffered;
import 'scope.dart';
import 'setup_dialog.dart';
import 'ios_update_sheet.dart';
import 'search_page.dart';
import 'account_menu.dart';
import 'settings_page.dart';
import 'sync_dialogs.dart';
import 'tv/tv.dart';
import 'tv/tv_rail.dart';
import 'update_sheet.dart';
import 'widgets/liquid/liquid_tab_bar.dart';
import 'widgets/artwork.dart';
import 'widgets/cached_cover.dart';
import 'widgets/focus_nav.dart' show focusFirstOfNewRoute, keysAreInUse;
import 'widgets/glass.dart';
import 'widgets/mini_player.dart';
import 'widgets/play_problem_note.dart';
import 'widgets/motion.dart';
import 'widgets/page_width.dart';
import 'widgets/playlist_cover.dart';
import 'widgets/song_selection.dart';
import 'widgets/text_dialog.dart';
import 'widgets/video_frame.dart';
import 'widgets/player_bar.dart';

/// How the home screen is laid out for the size of its window, after Apple Music on an iPhone, an iPad and the web: by the
/// width of the window, not by which way the device is turned.
enum ShellLayout {
  /// A phone, or a window as low as one on its side: the tabs and the mini player float at the bottom.
  bars,

  /// A tablet held upright, an unfolded phone, a small window: the tabs float at the top, with a button that slides the
  /// sidebar in over the pages, and the bar of the player floats at the bottom.
  tabs,

  /// A television: a rail of tabs on the left that opens, the mini player floating at the bottom.
  rail,

  /// A tablet on its side, Samsung DeX, a computer: a sidebar on the left with the library and the playlists in it, and a
  /// bar for the player along the bottom.
  sidebar,
}

/// The window the home screen is laid out for, whole: what is decided for the window (tabs or sidebar, the size of a
/// card of a row) reads this, not the [MediaQuery] of a page, which may be narrower.
class ShellWindow extends InheritedWidget {
  const ShellWindow({super.key, required this.size, required super.child});

  final Size size;

  static ShellWindow? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellWindow>();

  @override
  bool updateShouldNotify(ShellWindow old) => size != old.size;
}

/// How far a phone's bars are folded away, for a page that has something fixed over its foot and must follow the mini
/// player down and up with them ([HomeShell.followBarsInsetOf]). Only what reads it is built again as they move.
class BarsFold extends InheritedNotifier<Animation<double>> {
  const BarsFold({
    super.key,
    required Animation<double> drop,
    required super.child,
  }) : super(notifier: drop);

  /// 1 with the bars open (also where nothing folds them), 0 folded.
  static double openOf(BuildContext context) =>
      1 -
      (context
              .dependOnInheritedWidgetOfExactType<BarsFold>()
              ?.notifier
              ?.value ??
          0);
}

/// Tabs plus the floating mini player. Lists scroll behind both bars, which blur them.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  /// The window as the layout sees it: the whole of it, also from a page that has a narrower [MediaQuery].
  static Size windowOf(BuildContext context) =>
      ShellWindow.maybeOf(context)?.size ?? MediaQuery.sizeOf(context);

  /// Whether the screen is wider than it is tall, where the bars are lower to leave room for the page.
  static bool isWide(BuildContext context) {
    final size = windowOf(context);
    return size.width > size.height;
  }

  static ShellLayout layoutOf(BuildContext context) =>
      layoutFor(windowOf(context), tv: TvScope.of(context));

  /// Whether the app is drawn for a TV: the rail is the TV's, the player is the whole screen and not a card, and what is
  /// reached is reached with a remote.
  static bool isTv(BuildContext context) => TvScope.of(context);

  static ShellLayout layoutFor(Size size, {bool tv = false}) {
    // A TV has a rail of its own that opens
    if (tv) return ShellLayout.rail;
    // A phone does not turn outside the player and the video, but a browser on one does: a window that low is laid out as
    // the upright one, in a column in the middle ([columnWidth])
    if (size.height < 480 || size.width < 600) return ShellLayout.bars;
    if (size.width < 840) return ShellLayout.tabs;
    return ShellLayout.sidebar;
  }

  /// The widest the pages and the bars are where the bars are at the bottom: a window wider than that (a browser on a
  /// phone on its side) has them in the middle.
  static const columnWidth = 540.0;

  /// The room at either side of that column, or the notch, whichever is more.
  static EdgeInsets columnInsetOf(BuildContext context) {
    final notch = MediaQuery.viewPaddingOf(context);
    final side = math.max(0.0, (windowOf(context).width - columnWidth) / 2);
    return EdgeInsets.only(
      left: math.max(side, notch.left),
      right: math.max(side, notch.right),
    );
  }

  /// Whether the pages end below the status bar, as on a phone, instead of scrolling up under it as they do on a tablet.
  static bool endsBelowStatusOf(BuildContext context) =>
      layoutOf(context) == ShellLayout.bars;

  /// Whether the pages have a corner for the account: beside a sidebar or a TV's rail it is in there.
  static bool accountOnPagesOf(BuildContext context) =>
      switch (layoutOf(context)) {
        ShellLayout.bars || ShellLayout.tabs => true,
        ShellLayout.rail || ShellLayout.sidebar => false,
      };

  /// Whether the song that plays is in the long bar of a big window ([PlayerBar]), not in the mini player.
  static bool hasPlayerBarOf(BuildContext context) =>
      switch (layoutOf(context)) {
        ShellLayout.tabs || ShellLayout.sidebar => true,
        ShellLayout.bars || ShellLayout.rail => false,
      };

  /// Bottom padding lists need so their last row can scroll clear of the bars. A phone's bars are folded by the time a
  /// page has been scrolled to its end, so it is their folded height (the mini player's, the row above the system's bar) and a
  /// little room: made for the open bars, the end of every page was a long empty band under the folded ones. Scrolled
  /// back up, the open mini player covers the last rows, as glass that shows them.
  static double bottomInsetOf(BuildContext context) =>
      switch (layoutOf(context)) {
        ShellLayout.bars =>
          barsBottomOf(context) + MiniPlayer.heightOf(context) + 16,
        ShellLayout.rail => 120,
        ShellLayout.tabs || ShellLayout.sidebar => 112,
      };

  /// Like [bottomInsetOf], but with the mini player open above the tabs: the room a page needs under its last line when
  /// that line must be seen with the bars as they are, because the page is too short to scroll and so never folds them.
  static double openBottomInsetOf(BuildContext context) => switch (layoutOf(
    context,
  )) {
    ShellLayout.bars => bottomInsetOf(context) + MiniPlayer.heightOf(context),
    _ => bottomInsetOf(context),
  };

  /// What the end of a page adds to [bottomInsetOf] while its songs are picked: a phone's bars stay open then, and in a
  /// bigger window the button for the songs is over the player.
  static double selectionInsetOf(BuildContext context) =>
      switch (layoutOf(context)) {
        ShellLayout.bars => MiniPlayer.heightOf(context) + 12,
        _ => selectionHeight + 12,
      };

  /// Height of that button in a bigger window; a phone's is as high as its tabs.
  static const selectionHeight = 52.0;

  /// For a bar fixed over the foot of a page (it never scrolls, so the bars may be open or folded under it): the room under
  /// it follows the mini player, with all of it open and the folded room with it folded, and moves with the fold, so that
  /// the bar is never under the mini player nor leaves a gap under itself.
  static double followBarsInsetOf(BuildContext context) {
    final folded = bottomInsetOf(context);
    final extra = openBottomInsetOf(context) - folded;
    // The open mini player's height leaves no air above it: a little more
    final inset =
        folded + (extra > 0 ? extra + 12 : 0) * BarsFold.openOf(context);
    // Elsewhere the player floats alone, over the system's bar: a fixed room does not clear it where that bar is there (a
    // navigation bar of 56 dp lifts the player by as much)
    final player = switch (layoutOf(context)) {
      ShellLayout.bars => null,
      ShellLayout.rail => MiniPlayer.heightOf(context),
      ShellLayout.tabs || ShellLayout.sidebar => PlayerBar.height,
    };
    if (player == null) return inset;
    return math.max(
      inset,
      _systemBottomOf(context) + _Side.playerBottom + player + 12,
    );
  }

  /// The system's own bar under the pages (the home indicator, the navigation bar). Read from the view: the bars are
  /// drawn by the scaffold around the pages, which takes that room off the media a page sees, so a page would find none.
  static double _systemBottomOf(BuildContext context) {
    final view = View.of(context);
    return view.viewPadding.bottom / view.devicePixelRatio;
  }

  /// The room under a phone's bars: over the system's bar, and never at the very edge where it has none. On an iPhone the
  /// bars come down beside the home indicator, as Apple Music's do, and not all the way over the room it reserves.
  static double barsBottomOf(BuildContext context) {
    final system = _systemBottomOf(context);
    final ios = defaultTargetPlatform == TargetPlatform.iOS;
    return math.max(ios ? math.min(system, _besideIndicator) : system, 10);
  }

  static const _besideIndicator = 22.0;

  /// The name of the fourth tab: its page is the room's while in one.
  static String listenLabelOf(BuildContext context) =>
      AppScope.roomOf(context).snapshot.inRoom ? S.tabRoom : S.tabListen;

  /// Side of a cover in a row of cards: larger where the window is.
  static double cardSizeOf(BuildContext context) => switch (layoutOf(context)) {
    ShellLayout.bars => 148,
    ShellLayout.tabs || ShellLayout.rail => 164,
    ShellLayout.sidebar => 172,
  };

  /// Height of the capsule of tabs of a phone: more than the mini player's, which the round buttons left of it come down
  /// to when the bars are folded.
  static double tabHeightOf(BuildContext context) => isWide(context) ? 48 : 62;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  int _tab = 0;

  /// Whether the sidebar is slid in over the pages of a tablet held upright.
  final _sidebar = ValueNotifier<bool>(false);

  /// The groups of the sidebar that are folded shut, for as long as the app runs.
  final _groups = ValueNotifier<Set<SidebarGroup>>(const {});

  late final PlayerSheetController _sheet = PlayerSheetController(
    this,
    isStill: () => mounted && Motion.still(context),
    coverFlies: () => mounted && PlayerSheetLayer.coverFliesIn(context),
    miniAway: () => mounted && !HomeShell.hasPlayerBarOf(context) && _sheet.miniHidden.value && _drop.value == 0,
  );

  /// 0 with the bars open, 1 with them folded away while a page is scrolled down, as Apple Music does: the tabs shrink
  /// to the one that is open and the mini player moves down between it and Search.
  late final _folded = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: Motion.spring),
  );
  bool _isFolded = false;

  /// The two parts of folding: the capsule of tabs shrinks first and the mini player comes down after, so that the
  /// two hardly cross; unfolding plays it backwards, the mini player going up first.
  late final _shrink = CurvedAnimation(
    parent: _folded,
    curve: const Interval(0, 0.7, curve: Motion.smooth),
    reverseCurve: const Interval(0, 0.7, curve: FlippedCurve(Motion.smooth)),
  );
  late final _drop = CurvedAnimation(
    parent: _folded,
    curve: const Interval(0.2, 1, curve: Motion.smooth),
    reverseCurve: const Interval(0.2, 1, curve: FlippedCurve(Motion.smooth)),
  );

  /// Whether the scroll under way is the person's, and how far it has gone one way since it last turned.
  bool _touched = false;
  double _travel = 0;

  /// What the glass of every bar reads from, once for them all.
  final _backdrop = BackdropKey();
  final _libraryKey = BackdropKey();
  int _libraryExits = 0;

  // A popped route may still paint over the bottom fade, even if the
  // library's own secondary animation stays idle (for example a dialog).
  void _leavingLibrary(TransitionRoute<dynamic> route) {
    _libraryExits++;
    route.completed.then((_) {
      if (!mounted) return;
      _libraryExits--;
      _stack.value++;
    });
  }

  /// Every tab has a navigator of its own, so that a page opened from it (a playlist, an artist) opens inside the
  /// tab, between the top of the screen and the bars, instead of on top of everything.
  final _navigators = List.generate(4, (_) => GlobalKey<NavigatorState>());

  /// Pings when a page is opened or closed in a tab, which the Back button has to know about.
  final _stack = ValueNotifier<int>(0);

  /// The songs being picked on the pages, and how far the button for those of the page that shows has come in.
  final _hub = SelectionHub();
  late final _picking = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: Motion.spring),
  );

  /// The last songs that were picked, for the button to be drawn with while it goes.
  SongSelection? _pickedLast;

  /// The songs being picked on the page that shows.
  SongSelection? get _selection => _hub.at(_watchers[_tab]._routes.lastOrNull);

  void _followSelection() {
    if (!mounted) return;
    final selection = _selection;
    if (selection != null) {
      // Its button is where the tabs are with the bars open
      _fold(false);
      if (selection != _pickedLast) setState(() => _pickedLast = selection);
    }
    final to = selection == null ? 0.0 : 1.0;
    if (Motion.still(context)) {
      _picking.value = to;
    } else {
      to == 1 ? _picking.forward() : _picking.reverse();
    }
  }

  /// One for each navigator: an observer can watch only one.
  late final _watchers = List.generate(
    4,
    (index) => _StackWatcher(() {
      // Opening a page happens in the middle of building; the news waits for the frame to be done
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _stack.value++;
        // A page that opens or closes shows the bars, as a tab does
        _fold(false);
      });
    }, leaving: index == 2 ? _leavingLibrary : null),
  );

  /// Whether Search holds words or results, and the way to clear them, for Back.
  final _searchBack = SearchBack();

  /// The search field, for the sidebar and the `/` key to put the cursor in.
  final _searchFocus = FocusNode(debugLabel: 'search');

  /// What the sidebar of a wide screen asks the library to show.
  final _libraryRequests = LibraryRequests();

  /// Where the arrow keys of a remote go from the tabs to the page to the player.
  final _zones = FocusZones();

  NavigatorState? get _current => _navigators[_tab].currentState;
  StreamSubscription<String>? _messages;
  StreamSubscription<PlayProblem>? _playProblems;
  StreamSubscription<String>? _libraryMessages;
  StreamSubscription<Notice>? _notices;
  ValueNotifier<int>? _dropped;
  ValueNotifier<String?>? _invited;
  RoomController? _watched;
  UpdateController? _update;
  Timer? _nudgeTimer;
  Timer? _versionTimer;
  bool _newVersionTold = false;
  String? _precachedCover;

  void _tellInvited() {
    final by = _invited?.value;
    if (by == null || !mounted) return;
    _invited!.value = null;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(GlassSnackBar(content: Text(S.invitedBy(by))));
  }

  void _tellDropped() {
    final left = _dropped?.value ?? 0;
    if (left == 0 || !mounted) return;
    _dropped!.value = 0;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(GlassSnackBar(content: Text(S.connectDropped(left))));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_messages != null) return;
    final room = _watched = AppScope.roomOf(context);
    _messages = room.messages.listen((text) {
      if (!mounted) return;
      // A room that wants a sign-in offers it on the spot
      final account = text == S.serverError('login_needed') ? AppScope.of(context).account : null;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          GlassSnackBar(
            content: Text(text),
            duration: account == null ? Waits.offer : const Duration(seconds: 10),
            action: account == null || account.signedIn
                ? null
                : SnackBarAction(label: S.accountSignIn, onPressed: () => signInWithGoogle(context, account)),
          ),
        );
    });
    _playProblems = room.playProblems.listen((problem) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          GlassSnackBar(
            content: PlayProblemNote(problem),
            duration: PlayProblemNote.duration,
          ),
        );
    });
    // Songs only the other device had stay behind when the playing moves here: the person is told once
    _dropped = AppScope.of(context).connect?.dropped;
    _dropped?.addListener(_tellDropped);
    // Another device of the person asked this one into its room: the person is told who, once it is in
    _invited = AppScope.of(context).connect?.invited;
    _invited?.addListener(_tellInvited);
    _libraryMessages = AppScope.of(context).library.messages.listen((text) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(GlassSnackBar(content: Text(text)));
    });
    _notices = room.notices.listen((notice) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          GlassSnackBar(
            content: Text(notice.text),
            duration: const Duration(seconds: 6),
            action: notice.canKeepPlaying
                ? SnackBarAction(
                    label: S.keepPlaying,
                    onPressed: room.keepPlaying,
                  )
                : notice.opensChat
                ? SnackBarAction(
                    label: S.chatOpen,
                    onPressed: () => showChatSheet(context),
                  )
                : null,
          ),
        );
    });
    _hub.addListener(_followSelection);
    _stack.addListener(_followSelection);
    HardwareKeyboard.instance.addHandler(_onKey);
    VideoFullScreen.open.addListener(_fullScreenChanged);
    TabNavigation._active = () => _current;
    TabNavigation._top = () => _watchers[_tab].top;
    TabNavigation._has = (name) => _watchers[_tab].contains(name);
    TabNavigation._closePlayer = () {
      if (_sheet.isOpen) _sheet.close();
    };
    TabNavigation._search = _search;
    room.invite.addListener(_onInvite);
    room.chatRequests.addListener(_onChatRequest);
    room.recapRequests.addListener(_onRecapRequest);
    room.setup.addListener(_onSetup);
    room.syncLink.addListener(_onSyncLink);
    room.addListener(_precacheCover);
    room.addListener(_watchRoom);
    room.addListener(_askForKey);
    WidgetsBinding.instance.addPostFrameCallback((_) => _precacheCover());
    WidgetsBinding.instance.addPostFrameCallback((_) => _askForKey());
    WidgetsBinding.instance.addPostFrameCallback((_) => _onInvite());
    WidgetsBinding.instance.addPostFrameCallback((_) => _onSetup());
    WidgetsBinding.instance.addPostFrameCallback((_) => _onSyncLink());
    final update = _update = AppScope.of(context).update;
    update.addListener(_scheduleNudge);
    _sheet.addListener(_scheduleNudge);
    _sheet.addListener(_turn);
    _sheet.position.addListener(_turn);
    _sheet.position.addListener(_cover);
    WidgetsBinding.instance.addObserver(this);
    _scheduleNudge();
    if (kIsWeb) {
      _versionTimer = Timer.periodic(
        const Duration(minutes: 30),
        (_) => _checkVersion(),
      );
      Timer(const Duration(seconds: 30), _checkVersion);
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      _versionTimer = Timer.periodic(
        const Duration(hours: 12),
        (_) => _checkRelease(),
      );
      Timer(const Duration(seconds: 20), _checkRelease);
    }
  }

  /// An iPhone has no store: the latest release of the public repository says whether a newer version is out, and the sheet
  /// takes the person to it. Asked once for each version and again only after a few days, like the sheet of Android.
  Future<void> _checkRelease() async {
    if (!mounted) return;
    final installed = (await PackageInfo.fromPlatform()).version;
    final offer = await IosUpdateCheck(
      installed: installed,
      fetch: () async {
        final reply = await http.get(
          Uri.parse(
            'https://api.github.com/repos/tranviethungpv/Sapoche/releases/latest',
          ),
          headers: const {'Accept': 'application/vnd.github+json'},
        );
        return reply.statusCode == 200 ? reply.body : null;
      },
    ).newer();
    if (offer == null || !mounted) return;
    final settings = AppScope.of(context).settings;
    final now = DateTime.now();
    final last = settings.updateSheetShown(offer.version);
    if ((last != null && now.difference(last) < UpdateNudge.every) ||
        !_quietMoment()) {
      return;
    }
    settings.updateSheetWasShown(offer.version, now);
    showIosUpdateSheet(context, offer);
  }

  /// Nothing is in the middle of being done: not over the player, a page of its own, a dialog or a keyboard.
  bool _quietMoment() {
    final focused = FocusManager.instance.primaryFocus?.context;
    final typing =
        focused?.widget is EditableText ||
        focused?.findAncestorWidgetOfExactType<EditableText>() != null;
    return !(_sheet.isOpen ||
        typing ||
        ModalRoute.of(context)?.isCurrent == false);
  }

  /// A tab left open keeps the version it loaded with: from time to time the server's `version.json` is asked, and a newer
  /// one is told once, with a way to load the page again.
  Future<void> _checkVersion() async {
    if (!mounted || _newVersionTold) return;
    final info = await PackageInfo.fromPlatform();
    final newer = await VersionCheck(
      loaded: '${info.version}+${info.buildNumber}',
      fetch: () async {
        final reply = await http.get(
          Uri.base.resolve(
            'version.json?t=${DateTime.now().millisecondsSinceEpoch}',
          ),
        );
        return reply.statusCode == 200 ? reply.body : null;
      },
    ).newer();
    if (newer == null || !mounted) return;
    _newVersionTold = true;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        GlassSnackBar(
          content: Text(S.webNewVersion),
          duration: const Duration(days: 1),
          action: SnackBarAction(label: S.webReload, onPressed: reloadPage),
        ),
      );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _scheduleNudge();
  }

  /// The sheet about a new version waits for a quiet moment: a few seconds after the app is opened or comes back, after
  /// the player is closed, or after the version turned up.
  void _scheduleNudge() {
    if (_nudgeTimer?.isActive ?? false) return;
    _nudgeTimer = Timer(const Duration(seconds: 6), _nudgeUpdate);
  }

  void _nudgeUpdate() {
    if (!mounted) return;
    final model = AppScope.of(context);
    final info = model.update.info;
    final version = info.version;
    if (version == null) return;
    final now = DateTime.now();
    if (!UpdateNudge.due(
      info,
      lastShown: model.settings.updateSheetShown(version),
      now: now,
    )) {
      return;
    }
    if (!_quietMoment()) return;
    model.settings.updateSheetWasShown(version, now);
    showUpdateSheet(context, model.update);
  }

  void _cover() => AmbientBackdrop.covered.value = _sheet.position.value == 1;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _nudgeTimer?.cancel();
    _versionTimer?.cancel();
    _update?.removeListener(_scheduleNudge);
    _sheet.removeListener(_scheduleNudge);
    _sheet.removeListener(_turn);
    _sheet.position.removeListener(_turn);
    _sheet.position.removeListener(_cover);
    // Not now: the page behind listens, and cannot be built while the tree is being taken apart
    scheduleMicrotask(() => AmbientBackdrop.covered.value = false);
    HardwareKeyboard.instance.removeHandler(_onKey);
    VideoFullScreen.open.removeListener(_fullScreenChanged);
    if (_statusIs == true) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
    TabNavigation._active = null;
    TabNavigation._top = null;
    TabNavigation._has = null;
    TabNavigation._closePlayer = null;
    TabNavigation._search = null;
    _stack.dispose();
    _hub.dispose();
    _picking.dispose();
    _watched?.invite.removeListener(_onInvite);
    _watched?.chatRequests.removeListener(_onChatRequest);
    _watched?.recapRequests.removeListener(_onRecapRequest);
    _watched?.setup.removeListener(_onSetup);
    _watched?.syncLink.removeListener(_onSyncLink);
    _watched?.removeListener(_precacheCover);
    _watched?.removeListener(_watchRoom);
    _watched?.removeListener(_askForKey);
    _messages?.cancel();
    _playProblems?.cancel();
    _libraryMessages?.cancel();
    _notices?.cancel();
    _dropped?.removeListener(_tellDropped);
    _invited?.removeListener(_tellInvited);
    _sheet.dispose();
    _zones.dispose();
    _searchFocus.dispose();
    _searchBack.dispose();
    _libraryRequests.dispose();
    _shrink.dispose();
    _drop.dispose();
    _folded.dispose();
    _sidebar.dispose();
    _groups.dispose();
    super.dispose();
  }

  /// Fetches the current song's cover in the size the full player shows it, ahead of time, so
  /// opening the player shows the picture at once instead of a placeholder.
  void _precacheCover() {
    final url = _watched?.snapshot.current?.thumb;
    if (url == null || url == _precachedCover || !mounted) return;
    _precachedCover = url;
    _precacheFirst(sharpThumbnails(url));
  }

  /// The first of [addresses] there is, as the full player goes through them.
  void _precacheFirst(List<String> addresses) {
    if (addresses.isEmpty || !mounted) return;
    precacheImage(
      CachedCover(addresses.first),
      context,
      onError: (_, _) => _precacheFirst(addresses.sublist(1)),
    );
  }

  bool _inRoom = false;

  /// Entering or leaving a room renames the fourth tab, in the rail and the sidebar as well as the capsule.
  void _watchRoom() {
    final now = _watched?.snapshot.inRoom ?? false;
    if (now == _inRoom || !mounted) return;
    setState(() => _inRoom = now);
  }

  var _askedForKey = false;

  /// A browser that was never given the group key can do nothing: search, Home and rooms all need it. The person is
  /// asked for it once, the first time; after that a band at the top of the page asks again. The page loads again with
  /// the key. (Phones have it built in or are set up by a link.)
  Future<void> _askForKey() async {
    final room = _watched;
    if (!kIsWeb ||
        _askedForKey ||
        room == null ||
        room.profile.hasKey ||
        !mounted) {
      return;
    }
    _askedForKey = true;
    await _enterKey(room);
  }

  Future<void> _enterKey(RoomController room) async {
    final typed = await showTextDialog(
      context,
      title: S.webKeyTitle,
      hint: S.webKeyHint,
      maxLength: 400,
      capitalization: TextCapitalization.none,
    );
    if (typed == null || typed.trim().isEmpty) return;
    // The link an Android phone copies from its settings works too, so that nobody has to pick the key out of it
    final key = SetupLink.parse(typed)?.key ?? typed.trim();
    if (key.isEmpty) return;
    await room.configure(key: key);
    reloadPage();
  }

  /// What an invitation takes its theme from: the player while it is open, which is dark in either theme.
  BuildContext get _front =>
      (_sheet.isOpen ? _sheet.pageRoot.currentContext : null) ?? context;

  /// A setup link arrived, from the camera of this phone or from a message: the server and key of another phone.
  /// The person touched a notice of the chat: the chat opens, over whatever is shown.
  void _onChatRequest() {
    if (mounted) showChatSheet(context);
  }

  /// The person touched the notice that tells of the Recap: its page opens, over whatever is shown.
  void _onRecapRequest() {
    if (!mounted) return;
    AppLog.k('recap', 'recap reminder: the notice was touched');
    openRecap(context);
  }

  /// A link with the key of a synced library was opened: offer to join it, or to move over to it from the library this device is in.
  Future<void> _onSyncLink() async {
    final room = AppScope.roomOf(context);
    final key = room.syncLink.value;
    final sync = AppScope.of(context).sync;
    if (key == null || sync == null || !mounted) return;
    room.syncLink.value = null;
    await openSyncLink(context, sync, key);
  }

  Future<void> _onSetup() async {
    final room = AppScope.roomOf(context);
    final link = room.setup.value;
    if (link == null || !mounted) return;
    room.setup.value = null;
    await askToUseSetup(context, room, link);
  }

  /// An invitation link arrived. Outside a room it opens the sheet with the code filled in; in a room
  /// it switches only if it is another room and the user agrees.
  Future<void> _onInvite() async {
    final room = AppScope.roomOf(context);
    final code = room.invite.value;
    if (code == null || !mounted) return;
    room.invite.value = null;
    if (code == room.snapshot.room) return;
    if (!room.snapshot.inRoom) {
      if (await showRoomSheet(_front, invitedCode: code) == true && mounted) _showRoom();
      return;
    }
    final confirmed = await showGlassDialog<bool>(
      context: _front,
      builder: (context) => GlassAlertDialog(
        title: Text(S.switchRoom),
        content: Text(S.inviteSwitch(code)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(S.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(S.join),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final error = await room.join(code, room.snapshot.me?.name ?? room.profile.name ?? '');
    if (!mounted) return;
    if (error == null) return _showRoom();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(GlassSnackBar(content: Text(error)));
  }

  /// Where a person who followed an invitation is taken: the page of the room, with who is there and what to play.
  void _showRoom() {
    if (_tab != 3) _select(3);
  }

  /// With keys in use, a tab that is chosen has the focus put into its page, where the person goes next.
  void _focusPage() {
    if (!keysAreInUse) return;
    _zones.forgetPage();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _zones.enter(FocusZone.page);
    });
  }

  void _select(int tab, {bool focusPage = true}) {
    _fold(false);
    _sidebar.value = false;
    if (tab == _tab) {
      // The tab that is open is touched again: back to its first page; on Search at root, scroll to top and focus
      final atRoot = !(_current?.canPop() ?? false);
      _current?.popUntil((route) => route.isFirst);
      if (tab == 1 && atRoot) {
        _searchBack.focusTop?.call();
        return;
      }
      if (focusPage) _focusPage();
      return;
    }
    if (focusPage) _focusPage();
    HapticFeedback.selectionClick();
    setState(() => _tab = tab);
    _followSelection();
  }

  /// Opens Search with the cursor in its field.
  void _search() {
    // The cursor goes into the field of Search, not to the first control of the page
    _select(1, focusPage: false);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _searchFocus.requestFocus(),
    );
  }

  /// Opens a list of the library from the sidebar: one of [LibraryRequests]'s.
  void _openLibrary(int list) {
    _sidebar.value = false;
    final target = Where.library(list);
    // Already looking at this list (in Library, or opened from Search): leave it alone
    if (_watchers[_tab].top == target) {
      _fold(false);
      _focusPage();
      return;
    }
    if (_tab != 2) {
      _select(2);
    } else {
      _fold(false);
      _focusPage();
    }
    // Back to this list if it is already under another page in Library, else back to the overview and open it
    _navigators[2].currentState?.popUntil(
      (route) => route.isFirst || route.settings.name == target,
    );
    if (_watchers[2].top == target) return;
    _libraryRequests.value = list;
  }

  /// Keys of a keyboard, for DeX and a computer: Space plays or pauses, Shift with an arrow goes back or on ten
  /// seconds, Ctrl with an arrow skips, `/` or Ctrl+F searches, Escape closes the player. Plain arrows are left to move
  /// between the buttons, as a TV remote does.
  /// Page Up and Page Down, and a remote's channel keys: the page that has the focus scrolls by most of a screen. False
  /// where nothing scrolls, so that the key is left to whoever else wants it.
  bool _scrollPage(int way) {
    final node = FocusManager.instance.primaryFocus;
    // The nearest list around the control that has anything to scroll (a small one round a header has not)
    ScrollPosition? scrollable(BuildContext? from) {
      var at = from;
      while (at != null && at.mounted) {
        final state = Scrollable.maybeOf(at, axis: Axis.vertical);
        if (state == null) return null;
        if (state.position.maxScrollExtent > 0) return state.position;
        // Past this one: the list around it
        at = state.context;
      }
      return null;
    }

    var position = scrollable(node?.context);
    // A control outside the list (the Back button, a header above it) still pages the page it is on
    if (position == null && node != null) {
      for (final other
          in node.nearestScope?.descendants ?? const <FocusNode>[]) {
        position = scrollable(other.context);
        if (position != null) break;
      }
    }
    if (position == null) return false;
    final to = (position.pixels + way * position.viewportDimension * 0.85)
        .clamp(position.minScrollExtent, position.maxScrollExtent);
    final time = Motion.of(context, Motion.spring);
    // With the motion turned off (a TV starts so) the page goes at once: an animation cannot last no time at all
    if (time == Duration.zero) {
      position.jumpTo(to);
    } else {
      unawaited(position.animateTo(to, duration: time, curve: Motion.smooth));
    }
    return true;
  }

  static final _arrows = {
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
  };

  bool _onKey(KeyEvent event) {
    if (event is KeyUpEvent || !mounted) return false;
    // What is typed into a field is the field's, and a dialog or a sheet over the screen has its own keys
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused != null &&
        focused.findAncestorWidgetOfExactType<EditableText>() != null) {
      return false;
    }
    if (Navigator.of(context, rootNavigator: true).canPop()) return false;
    final room = AppScope.roomOf(context);
    final keys = HardwareKeyboard.instance;
    final ctrl = keys.isControlPressed || keys.isMetaPressed;
    final playing = room.snapshot.current != null;
    final once = event is KeyDownEvent;
    final key = event.logicalKey;
    // The first press of an arrow, with nothing yet that has the focus: it lands on the page (a TV remote has no touch
    // to start from). Not under the full player, which keeps the focus in itself
    if (once && _arrows.contains(key) && !_sheet.isOpen && _zones.start()) {
      return true;
    }
    switch (key) {
      // The keys of a remote or a game pad, which a phone's headset sends to the player's session by itself: here they
      // are the app's own while it is in front, and nobody else's
      case LogicalKeyboardKey.mediaPlayPause when once && playing:
        room.togglePlay();
      case LogicalKeyboardKey.mediaPlay when once && playing:
        if (!room.isPlaying) room.togglePlay();
      case LogicalKeyboardKey.mediaPause when once && playing:
        if (room.isPlaying) room.togglePlay();
      case LogicalKeyboardKey.mediaTrackNext when once && playing:
      case LogicalKeyboardKey.gameButtonRight1 when once && playing:
        room.next();
      case LogicalKeyboardKey.mediaTrackPrevious when once && playing:
      case LogicalKeyboardKey.gameButtonLeft1 when once && playing:
        room.prev();
      case LogicalKeyboardKey.mediaFastForward when playing:
        room.seek(
          (room.positionMs() + 10000).clamp(0, room.durationMs()).toInt(),
        );
      case LogicalKeyboardKey.mediaRewind when playing:
        room.seek(
          (room.positionMs() - 10000).clamp(0, room.durationMs()).toInt(),
        );
      case LogicalKeyboardKey.browserSearch when once:
      case LogicalKeyboardKey.find when once:
        _search();
      case LogicalKeyboardKey.pageDown when once:
      case LogicalKeyboardKey.channelDown when once:
        return _scrollPage(1);
      case LogicalKeyboardKey.pageUp when once:
      case LogicalKeyboardKey.channelUp when once:
        return _scrollPage(-1);
      case LogicalKeyboardKey.gameButtonB when once:
        unawaited(Navigator.of(context).maybePop());
      case LogicalKeyboardKey.space when once && playing:
        room.togglePlay();
      case LogicalKeyboardKey.arrowRight when ctrl && once && playing:
        room.next();
      case LogicalKeyboardKey.arrowLeft when ctrl && once && playing:
        room.prev();
      case LogicalKeyboardKey.arrowRight when keys.isShiftPressed && playing:
        room.seek(
          (room.positionMs() + 10000).clamp(0, room.durationMs()).toInt(),
        );
      case LogicalKeyboardKey.arrowLeft when keys.isShiftPressed && playing:
        room.seek(
          (room.positionMs() - 10000).clamp(0, room.durationMs()).toInt(),
        );
      case LogicalKeyboardKey.slash when once:
        _search();
      case LogicalKeyboardKey.keyF when ctrl && once:
        _search();
      case LogicalKeyboardKey.escape when once && _sheet.isOpen:
        _sheet.takesBack != null ? _sheet.back() : _sheet.close();
      case LogicalKeyboardKey.escape when once && _selection != null:
        _selection!.end();
      case LogicalKeyboardKey.escape when once && _sidebar.value:
        _sidebar.value = false;
      default:
        return false;
    }
    return true;
  }

  void _fold(bool fold) {
    if (fold == _isFolded) return;
    _isFolded = fold;
    if (Motion.still(context)) {
      _folded.value = fold ? 1 : 0;
    } else {
      // Direction matters: folding back the bars leave at once too, and the curves above read which way it is
      fold ? _folded.forward() : _folded.reverse();
    }
  }

  /// Scrolling a page down folds the bars away, and they stay folded, however the page is scrolled back, until it is
  /// back at its top, as in Apple Music.
  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    // Only the phone's bars fold: in a bigger window there is room for the player
    if (HomeShell.layoutOf(context) != ShellLayout.bars) return false;
    // The button for the songs being picked stays where it is
    if (_selection != null) return false;
    switch (notification) {
      case ScrollStartNotification(:final dragDetails):
        // Only a finger's scroll counts, with the glide after it, not a page moving by itself
        _touched = dragDetails != null;
        _travel = 0;
      case ScrollEndNotification():
        _touched = false;
      // A page with nothing to scroll is only here as it comes to rest from a bounce: where it rests is its top and its end
      // at once, and the bars it folded would open again
      case ScrollUpdateNotification(:final metrics)
          when !metrics.outOfRange && metrics.maxScrollExtent <= metrics.minScrollExtent:
        break;
      case ScrollUpdateNotification(:final scrollDelta?, :final metrics)
          when _touched && !metrics.outOfRange:
        // Past either end the page only bounces back, which says nothing of where the person is going
        if (scrollDelta.sign != _travel.sign) _travel = 0;
        _travel += scrollDelta;
        if (_travel > 24) _fold(true);
        if (metrics.extentBefore <= 0) _fold(false);
      // A page with too little to scroll cannot fold the bars by scrolling, yet its last rows may lie under the open
      // ones: pulling it on past its end folds them, and pulling it back the other way brings them back
      case ScrollUpdateNotification(:final scrollDelta?, :final metrics)
          when _touched && metrics.outOfRange:
        if (metrics.extentAfter == 0 && scrollDelta > 0) _fold(true);
        if (metrics.extentBefore == 0 && scrollDelta < 0) _fold(false);
      case OverscrollNotification(:final overscroll) when _touched:
        _fold(overscroll > 0);
      default:
    }
    return false;
  }

  /// Whether the window was on its side at the last look, to see the phone being turned.
  bool? _wasLandscape;

  /// Whether the status bar of the system is hidden as things are: a phone on its side has no height to spare. A swipe
  /// from the top edge brings it back for a moment. An iPhone does it by itself, and a browser has none.
  bool _statusWanted = false;
  bool? _statusIs;

  void _applyStatus() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    // The full screen of a picture has its own say over the bars, and puts them as they were when it is left
    if (VideoFullScreen.open.value || _statusIs == _statusWanted) return;
    _statusIs = _statusWanted;
    unawaited(
      _statusWanted
          ? SystemChrome.setEnabledSystemUIMode(
              SystemUiMode.manual,
              overlays: [SystemUiOverlay.bottom],
            )
          : SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge),
    );
  }

  void _fullScreenChanged() {
    // Left again: the bars come back as the picture's own code set them, which is not what this screen wants
    if (!VideoFullScreen.open.value) {
      _statusIs = null;
      _applyStatus();
    }
  }

  bool _phone = false;

  /// Whether the player has stood open and is not all the way down yet.
  bool _playerStands = false;

  /// The screen is free to turn once the player stands open, and upright again once it is closed: a finger that pulls the
  /// player down may still change its mind, and the screen does not turn under it, nor while the player glides.
  void _turn() {
    if (_sheet.isOpen && _sheet.position.value == 1) {
      _playerStands = true;
    } else if (!_sheet.isOpen && _sheet.position.value == 0) {
      _playerStands = false;
    }
    ScreenTurn.follow(phone: _phone, player: _playerStands);
  }

  /// The last layout told to the diary, so that one is written only when it changes.
  ShellLayout? _toldLayout;

  void _tellLayout(ShellLayout layout, Size window) {
    if (layout == _toldLayout) return;
    _toldLayout = layout;
    final name = switch (layout) {
      ShellLayout.tabs => 'tabs-top',
      _ => layout.name,
    };
    AppLog.k(
      'ui',
      'shell: $name ${window.width.round()}x${window.height.round()}',
    );
  }

  /// A phone turned on its side while the picture plays and the player is open shows the picture across the whole
  /// screen, as video apps do. A tablet has room for the picture in the player on its side.
  void _watchTurn(Size window, RoomController room) {
    final landscape = window.width > window.height;
    final turned = _wasLandscape == false && landscape;
    _wasLandscape = landscape;
    if (turned &&
        !kIsWeb &&
        room.snapshot.video &&
        window.shortestSide < 600 &&
        _sheet.position.value == 1 &&
        !VideoFullScreen.open.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) openVideoFullScreen(context, room, turned: true);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.roomOf(context);
    final window = MediaQuery.sizeOf(context);
    final tv = TvScope.of(context);
    final layout = HomeShell.layoutFor(window, tv: tv);
    _watchTurn(window, controller);
    _statusWanted = window.height < 480 && window.width > window.height;
    _phone = !kIsWeb && !tv && window.shortestSide < 600;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _applyStatus();
      if (!mounted) return;
      _turn();
      _tellLayout(layout, window);
      // The sidebar over the pages is a tablet's held upright: turned, it has its own place
      if (layout != ShellLayout.tabs) _sidebar.value = false;
    });
    // Which part lies next to which, for the arrows of a remote
    _zones.neighbours = switch (layout) {
      ShellLayout.bars => const {
            FocusZone.page: {TraversalDirection.down: FocusZone.nav},
            FocusZone.nav: {TraversalDirection.up: FocusZone.page},
          },
      ShellLayout.tabs => const {
            FocusZone.nav: {
              TraversalDirection.down: FocusZone.page,
              TraversalDirection.right: FocusZone.page,
            },
            FocusZone.page: {
              TraversalDirection.up: FocusZone.nav,
              TraversalDirection.down: FocusZone.player,
            },
            FocusZone.player: {TraversalDirection.up: FocusZone.page},
          },
      ShellLayout.rail || ShellLayout.sidebar => {
            FocusZone.nav: const {TraversalDirection.right: FocusZone.page},
            FocusZone.page: const {
              TraversalDirection.left: FocusZone.nav,
              TraversalDirection.down: FocusZone.player,
            },
            FocusZone.player: const {
              TraversalDirection.up: FocusZone.page,
              TraversalDirection.left: FocusZone.nav,
            },
          },
    };
    final pages = BarsFold(
      drop: _drop,
      child: _zones.zone(
        FocusZone.page,
        NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          // No whole-page FadeTransition here: an opacity < 1 saveLayer isolates child LiquidGlass backdrops
          // (Room actions pill, Search bar), making them flash opaque for the duration of the fade.
          child: IndexedStack(
            index: _tab,
            // A tab that is not showing keeps its state but not its animations
            children: [
              for (final (i, page) in [
                const HomePage(),
                SearchPage(focusNode: _searchFocus, back: _searchBack),
                LibraryPage(requests: _libraryRequests),
                RoomPage(onAddSongs: _search),
              ].indexed)
                TickerMode(
                  enabled: i == _tab,
                  child: Navigator(
                    key: _navigators[i],
                    observers: [_watchers[i]],
                    onGenerateRoute: (_) => MaterialPageRoute<void>(
                      builder: (_) => PageWidth(child: page),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    final home = Scaffold(
      extendBody: true,
      // The pages take the whole window, so that their backdrops are under the notch and the system's bar as well, and
      // keep clear of them by [SideInset]
      body: Column(
          children: [
            // Until the browser has the group key, the way to give it stays in sight
            if (kIsWeb)
              ListenableBuilder(
                listenable: controller,
                builder: (context, _) => controller.profile.hasKey
                    ? const SizedBox.shrink()
                    : _KeyBand(onEnter: () => _enterKey(controller)),
              ),
            Expanded(
              child: layout == ShellLayout.bars
                  ? Builder(
                      builder: (context) {
                        final column = HomeShell.columnInsetOf(context);
                        return SideInset(
                          left: column.left,
                          right: column.right,
                          child: MediaQuery.removePadding(
                            context: context,
                            removeLeft: true,
                            removeRight: true,
                            child: pages,
                          ),
                        );
                      },
                    )
                  // The sidebar lights the page on top in the tab, which changes when a page is opened or closed in it
                  : ListenableBuilder(
                      listenable: _stack,
                      builder: (context, _) => _Side(
                        layout: layout,
                        controller: controller,
                        index: _tab,
                        where: _watchers[_tab].top,
                        onSelect: _select,
                        onSearch: _search,
                        onLibrary: _openLibrary,
                        zones: _zones,
                        open: _sidebar,
                        folded: _groups,
                        picking: _picking,
                        selection: _pickedLast,
                        child: pages,
                      ),
                    ),
            ),
          ],
        ),
      bottomNavigationBar: layout == ShellLayout.bars
          ? _zones.zone(
              FocusZone.nav,
              _Bars(
                controller: controller,
                shrink: _shrink,
                drop: _drop,
                hideMini: _sheet.miniHidden,
                index: _tab,
                onSelect: _select,
                onUnfold: () => _fold(false),
                picking: _picking,
                selection: _pickedLast,
              ),
            )
          : null,
    );
    return ShellWindow(
      size: window,
      child: SelectionHubScope(hub: _hub, child: ZoneArrows(
        zones: _zones,
        child: PlayerSheetScope(
          controller: _sheet,
          // Back steps out one layer at a time: a panel of the player, the player, the picking of songs on a page, a page of
          // the tab, the words and results of Search, then any other tab back to Home; only from Home does it leave the screen
          child: ListenableBuilder(
            listenable: Listenable.merge([
              _sheet,
              _stack,
              _hub,
              _searchBack,
              _zones,
              _sidebar,
            ]),
            builder: (context, stack) {
              // With keys, the bottom of a page's pages is the tabs: Back goes to them before it goes anywhere else
              final inPage = keysAreInUse && _zones.current == FocusZone.page;
              return PopScope(
                canPop:
                    !_sheet.isOpen &&
                    !_sidebar.value &&
                    _selection == null &&
                    !(_current?.canPop() ?? false) &&
                    _tab == 0 &&
                    !inPage,
                onPopInvokedWithResult: (didPop, _) {
                  if (didPop) return;
                  if (_sheet.isOpen) {
                    _sheet.back();
                  } else if (_sidebar.value) {
                    _sidebar.value = false;
                  } else if (_selection case final selection?) {
                    selection.end();
                  } else if (_current?.canPop() ?? false) {
                    _current?.maybePop();
                  } else if (_tab == 1 && _searchBack.value) {
                    _searchBack.clear?.call();
                  } else if (inPage && _zones.enter(FocusZone.nav)) {
                    // On the tabs now
                  } else {
                    _select(0);
                  }
                },
                child: stack!,
              );
            },
            child: BackdropGroup(
              backdropKey: _backdrop,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Nothing to draw behind a fully open player
                  AnimatedBuilder(
                    animation: _sheet.position,
                    child: ListenableBuilder(
                      listenable: Listenable.merge([
                        _stack,
                        if (_tab == 2) controller,
                      ]),
                      child: home,
                      builder: (context, child) {
                        // Only the full-width library root has no intervening
                        // route, side inset or overlapping glass at the foot.
                        final share = _tab == 2 && layout == ShellLayout.bars &&
                            window.height >= 600 && window.height > window.width &&
                            HomeShell.columnInsetOf(context) == EdgeInsets.zero &&
                            MediaQuery.viewInsetsOf(context).bottom == 0 &&
                            controller.snapshot.current != null &&
                            _libraryExits == 0 && _watchers[2]._routes.length == 1;
                        return LibraryGlassScope(
                          shared: share ? _libraryKey : null,
                          child: child!,
                        );
                      },
                    ),
                    // Hidden behind the full player: not drawn, and its small animations stand still too
                    builder: (context, home) {
                      final covered = _sheet.position.value == 1;
                      // A page that is hidden must not keep the arrow keys either
                      return TickerMode(
                        enabled: !covered,
                        child: ExcludeFocus(
                          excluding: covered,
                          child: Offstage(offstage: covered, child: home),
                        ),
                      );
                    },
                  ),
                  PlayerSheetLayer(controller: _sheet),
                  if (kIsWeb) VideoFrameHost(sheet: _sheet),
                  // While another device plays, the buttons of the phone's volume are for it
                  const RemoteVolumeKeys(),
                ],
              ),
            ),
          ),
        ),
      )),
    );
  }
}

/// The pages of a large window under the tabs at the top, or beside a TV's rail or a sidebar, with the player floating over
/// their bottom.
class _Side extends StatelessWidget {
  const _Side({
    required this.layout,
    required this.controller,
    required this.index,
    required this.where,
    required this.onSelect,
    required this.onSearch,
    required this.onLibrary,
    required this.zones,
    required this.open,
    required this.folded,
    required this.picking,
    required this.selection,
    required this.child,
  });

  final ShellLayout layout;
  final RoomController controller;
  final int index;

  /// The name of the page on top in the tab that is showing: what the sidebar lights besides the tab.
  final String? where;
  final ValueChanged<int> onSelect;
  final VoidCallback onSearch;
  final ValueChanged<int> onLibrary;

  /// The parts the arrow keys of a remote go between.
  final FocusZones zones;

  /// Whether the sidebar is slid in over the pages of a tablet held upright.
  final ValueNotifier<bool> open;

  /// The groups of the sidebar that are folded shut.
  final ValueNotifier<Set<SidebarGroup>> folded;

  /// How far the button for the songs being picked has come in, and those songs.
  final Animation<double> picking;
  final SongSelection? selection;
  final Widget child;

  static const _gap = 12.0;

  /// Space at the outer side of a TV's rail, and between it and the pages.
  static const _edge = 16.0;

  /// Space under the player, over the system's bar.
  static const playerBottom = 16.0;

  /// From this height the system's own bar at the foot is one with icons or buttons in it.
  static const _taskbar = 40.0;

  /// The one reading of the pages that the glass of the tabs (or the sidebar) and of the player share: nothing is drawn
  /// between them, and two readings of a tablet's whole screen every frame is what made it stutter
  /// (`docs/systems/ui.md`).
  static final _backdrop = BackdropKey();

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final padding = media.viewPadding;
    // The notch, or the system's bar, at either side
    final left = padding.left;
    final right = padding.right;
    // Where the pages start: under the tabs at the top, or right of the rail or the sidebar
    final inset =
        left +
        switch (layout) {
          ShellLayout.rail => _edge + TvRail.width + _edge,
          ShellLayout.sidebar => _Sidebar.width,
          ShellLayout.bars || ShellLayout.tabs => 0,
        };
    final top = layout == ShellLayout.tabs ? _TopTabs.room : 0.0;
    final bottom = padding.bottom + playerBottom;
    return LayoutBuilder(
      builder: (context, box) {
        final content = box.maxWidth - inset - right;
        final sidebar = _Sidebar(
          index: index,
          where: where,
          onSelect: onSelect,
          onSearch: onSearch,
          onLibrary: onLibrary,
          folded: folded,
          floating: layout == ShellLayout.tabs,
        );
        return Stack(
          children: [
            // The pages take the whole window, and keep clear of the rail or the sidebar themselves
            Positioned.fill(
              child: SideInset(
                left: inset,
                right: right,
                gap: layout == ShellLayout.sidebar ? _gap : 0,
                // What the pages are inset by is said once: a safe area inside a page is not to take it again. The tabs
                // at the top are to a page what the status bar is: it starts below them and scrolls up under them
                child: MediaQuery(
                  data: media
                      .removePadding(removeLeft: true, removeRight: true)
                      .copyWith(
                        padding: media.padding.copyWith(
                          left: 0,
                          right: 0,
                          top: media.padding.top + top,
                        ),
                      ),
                  child: child,
                ),
              ),
            ),
            // A tablet's taskbar has no ground of its own: the words of the page would be read through its icons. The
            // thin line of the gestures alone needs none
            if (layout != ShellLayout.rail && padding.bottom >= _taskbar)
              Positioned(
                left: inset,
                right: 0,
                bottom: 0,
                height: padding.bottom + 24,
                child: IgnorePointer(
                  child: DecoratedBox(
                    key: const ValueKey('taskbar-fade'),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0, 24 / (padding.bottom + 24), 1],
                        colors: [
                          context.palette.base.withValues(alpha: 0),
                          context.palette.base.withValues(alpha: 0.85),
                          context.palette.base.withValues(alpha: 0.94),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            // The mini player floats in the middle of the pages, and so does the player bar: a wide window can be wider
            // than the song and its buttons need
            Positioned(
              left: inset + _gap,
              right: right + _gap,
              bottom: bottom,
              child: zones.zone(
                FocusZone.player,
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // On a layer of its own: the player's keeps its size as this comes and goes
                    AnimatedBuilder(
                      animation: picking,
                      builder: (context, _) => picking.value == 0
                          ? const SizedBox.shrink()
                          : Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: SizedBox(
                                width: 340,
                                child: GlassLayer(
                                  backdropKey: _backdrop,
                                  child: _SelectionButton(
                                    selection: selection!,
                                    seen: picking.value,
                                    height: HomeShell.selectionHeight,
                                  ),
                                ),
                              ),
                            ),
                    ),
                    GlassLayer(
                      backdropKey: _backdrop,
                      child: Align(
                        heightFactor: 1,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: layout == ShellLayout.rail
                                ? 460
                                : PlayerBar.maxWidth,
                          ),
                          child: layout == ShellLayout.rail
                              ? MiniPlayer(controller: controller)
                              : PlayerBar(controller: controller),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            switch (layout) {
              ShellLayout.rail => Positioned(
                left: left + _edge,
                top: padding.top + _edge,
                bottom: bottom,
                width: TvRail.width,
                child: GlassLayer(
                  backdropKey: _backdrop,
                  child: zones.zone(
                    FocusZone.nav,
                    TvRail(index: index, onSelect: onSelect, zones: zones),
                  ),
                ),
              ),
              // All the height of the window at its edge, as Apple Music's on an iPad: its glass goes a little past the
              // window, so that no rim of it is drawn along the screen's own edge
              ShellLayout.sidebar => Positioned(
                left: -_Sidebar.bleed,
                top: -_Sidebar.bleed,
                bottom: -_Sidebar.bleed,
                width: left + _Sidebar.width + _Sidebar.bleed,
                child: GlassLayer(
                  backdropKey: _backdrop,
                  child: zones.zone(FocusZone.nav, sidebar),
                ),
              ),
              ShellLayout.tabs || ShellLayout.bars => Positioned.fill(
                child: zones.zone(
                  FocusZone.nav,
                  _TopTabs(
                    index: index,
                    onSelect: onSelect,
                    open: open,
                    backdrop: _backdrop,
                    width: content,
                    sidebar: sidebar,
                  ),
                ),
              ),
            },
          ],
        );
      },
    );
  }
}

/// The tabs of a tablet held upright, in the manner of an iPad: a capsule at the top of the window, over the pages, with a
/// round button beside it that slides the sidebar in.
class _TopTabs extends StatelessWidget {
  const _TopTabs({
    required this.index,
    required this.onSelect,
    required this.open,
    required this.backdrop,
    required this.width,
    required this.sidebar,
  });

  final int index;
  final ValueChanged<int> onSelect;
  final ValueNotifier<bool> open;
  final BackdropKey backdrop;

  /// The width between the notches.
  final double width;
  final Widget sidebar;

  static const height = 48.0;
  static const _above = 8.0;

  /// What the pages leave free under the status bar.
  static const room = _above + height + 4;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final padding = MediaQuery.viewPaddingOf(context);
    final items = _tabs(HomeShell.listenLabelOf(context));
    // In the middle of the window, clear of the button at the left (and of as much at the right)
    final bar = math.min(460.0, width - 2 * (16 + height + 8));
    return Stack(
      children: [
        Positioned(
          left: padding.left,
          right: padding.right,
          top: padding.top + _above,
          height: height,
          child: GlassLayer(
            backdropKey: backdrop,
            child: Stack(
              children: [
                Align(
                  child: SizedBox(
                    width: bar,
                    height: height,
                    child: ValueListenableBuilder<bool>(
                      valueListenable: GlassConfig.liquid,
                      builder: (context, liquid, _) => liquid
                          ? LiquidTabBar(
                              tabs: items,
                              selected: index,
                              onSelected: onSelect,
                              height: height,
                              wide: true,
                            )
                          : _ClassicTabs(
                              index: index,
                              onSelect: onSelect,
                              height: height,
                              wide: true,
                            ),
                    ),
                  ),
                ),
                Positioned(
                  left: 16,
                  width: height,
                  height: height,
                  child: Glass(
                    squish: true,
                    borderRadius: BorderRadius.circular(height / 2),
                    child: IconButton(
                      key: const ValueKey('sidebar-open'),
                      onPressed: () => open.value = true,
                      tooltip: S.sidebarOpen,
                      icon: Icon(
                        CupertinoIcons.sidebar_left,
                        size: 22,
                        color: p.text,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned.fill(
          child: _SlidingSidebar(
            open: open,
            backdrop: backdrop,
            child: sidebar,
          ),
        ),
      ],
    );
  }
}

/// The sidebar over the pages of a tablet held upright: it slides in from the left over a light shade, and a touch beside
/// it, Back or a choice in it puts it away.
class _SlidingSidebar extends StatefulWidget {
  const _SlidingSidebar({
    required this.open,
    required this.backdrop,
    required this.child,
  });

  final ValueNotifier<bool> open;
  final BackdropKey backdrop;
  final Widget child;

  @override
  State<_SlidingSidebar> createState() => _SlidingSidebarState();
}

class _SlidingSidebarState extends State<_SlidingSidebar>
    with SingleTickerProviderStateMixin {
  late final _at = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: Motion.spring),
    value: widget.open.value ? 1 : 0,
  );
  late final _slide = CurvedAnimation(
    parent: _at,
    curve: Motion.smooth,
    reverseCurve: const FlippedCurve(Motion.smooth),
  );

  @override
  void initState() {
    super.initState();
    widget.open.addListener(_follow);
  }

  void _follow() {
    final open = widget.open.value;
    if (Motion.still(context)) {
      _at.value = open ? 1 : 0;
    } else {
      open ? _at.forward() : _at.reverse();
    }
  }

  @override
  void dispose() {
    widget.open.removeListener(_follow);
    _slide.dispose();
    _at.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.viewPaddingOf(context);
    return AnimatedBuilder(
      animation: _slide,
      child: GlassLayer(backdropKey: widget.backdrop, child: widget.child),
      builder: (context, sidebar) {
        final t = _slide.value;
        if (_at.value == 0) return const SizedBox.shrink();
        const gap = _Side._gap;
        return Stack(
          children: [
            Positioned.fill(
              child: Semantics(
                button: true,
                label: S.sidebarClose,
                child: GestureDetector(
                  key: const ValueKey('sidebar-shade'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => widget.open.value = false,
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: 0.12 * t),
                  ),
                ),
              ),
            ),
            Positioned(
              left:
                  padding.left +
                  gap -
                  (1 - t) * (padding.left + 2 * gap + _Sidebar.width),
              top: padding.top + gap,
              bottom: padding.bottom + gap,
              width: _Sidebar.width,
              child: sidebar!,
            ),
          ],
        );
      },
    );
  }
}

/// The groups of the sidebar that fold shut under their heading.
enum SidebarGroup { library, playlists }

/// The sidebar of a wide screen, in the manner of Apple Music on an iPad: Search and the tabs, the lists of the library and
/// the playlists in groups that fold, and the account at the foot.
class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.index,
    required this.where,
    required this.onSelect,
    required this.onSearch,
    required this.onLibrary,
    required this.folded,
    required this.floating,
  });

  final int index;

  /// The page on top in the tab ([Where]): Settings or a list of the library has its row lit instead of the tab's, so that
  /// one row is lit and it is where the person is.
  final String? where;
  final ValueChanged<int> onSelect;
  final VoidCallback onSearch;
  final ValueChanged<int> onLibrary;
  final ValueNotifier<Set<SidebarGroup>> folded;

  /// Over the pages of a tablet held upright, as a card; else all the height of the window at its edge.
  final bool floating;

  static const width = 280.0;

  /// How far the glass goes past the window at its edges.
  static const bleed = 24.0;

  void _fold(SidebarGroup group) => folded.value = folded.value.contains(group)
      ? ({...folded.value}..remove(group))
      : {...folded.value, group};

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final library = AppScope.of(context).library;
    final spot = Where.spotOf(where);
    final inSettings = where == Where.settings;
    // A named page has a row of its own
    final named = spot != null || inSettings;
    final padding = MediaQuery.viewPaddingOf(context);
    final outer = floating
        ? EdgeInsets.zero
        : EdgeInsets.fromLTRB(
            bleed + padding.left,
            bleed + padding.top,
            0,
            bleed + padding.bottom,
          );
    Widget list(IconData icon, String label, int id) => _SideRow(
      icon: icon,
      label: label,
      selected: spot == id,
      onTap: () => onLibrary(id),
    );
    return Glass(
      borderRadius: BorderRadius.circular(floating ? 24 : 0),
      child: Padding(
        padding: outer + const EdgeInsets.fromLTRB(12, 12, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SideRow(
              icon: CupertinoIcons.search,
              label: S.tabSearch,
              selected: index == 1 && !named,
              // The key that goes there, for a keyboard
              hint: '/',
              onTap: onSearch,
            ),
            _SideRow(
              icon: CupertinoIcons.house_fill,
              label: S.tabHome,
              selected: index == 0 && !named,
              onTap: () => onSelect(0),
            ),
            _SideRow(
              icon: CupertinoIcons.waveform,
              label: HomeShell.listenLabelOf(context),
              selected: index == 3 && !named,
              onTap: () => onSelect(3),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListenableBuilder(
                listenable: Listenable.merge([library, folded]),
                builder: (context, _) => ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    _SideHeading(
                      label: S.tabLibrary,
                      selected: index == 2 && !named,
                      folded: folded.value.contains(SidebarGroup.library),
                      onFold: () => _fold(SidebarGroup.library),
                      onTap: () => onSelect(2),
                    ),
                    if (!folded.value.contains(SidebarGroup.library)) ...[
                      list(
                        CupertinoIcons.clock,
                        S.recentlyPlayed,
                        LibraryRequests.recent,
                      ),
                      list(
                        CupertinoIcons.heart,
                        S.likedSongs,
                        LibraryRequests.liked,
                      ),
                      if (!kIsWeb)
                        list(
                          CupertinoIcons.arrow_down_circle,
                          S.downloadedSongs,
                          LibraryRequests.downloaded,
                        ),
                      if (library.localStatus.enabled)
                        list(
                          CupertinoIcons.device_phone_portrait,
                          S.localMusic,
                          LibraryRequests.local,
                        ),
                    ],
                    if (library.playlists.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      _SideHeading(
                        label: S.playlists,
                        folded: folded.value.contains(SidebarGroup.playlists),
                        onFold: () => _fold(SidebarGroup.playlists),
                      ),
                      if (!folded.value.contains(SidebarGroup.playlists))
                        for (final playlist in library.playlists)
                          _SideRow(
                            leading: PlaylistCover(
                              thumbs: playlist.thumbs,
                              size: 28,
                              radius: 5,
                            ),
                            label: playlist.name,
                            selected: spot == playlist.id,
                            onTap: () => onLibrary(playlist.id),
                          ),
                    ],
                  ],
                ),
              ),
            ),
            Divider(height: 9, color: p.separator),
            _SideAccount(inSettings: inSettings),
          ],
        ),
      ),
    );
  }
}

/// The heading of a group of the sidebar in grey words, with the arrow that folds the group. The library's opens the
/// library as well, by its words.
class _SideHeading extends StatelessWidget {
  const _SideHeading({
    required this.label,
    required this.folded,
    required this.onFold,
    this.onTap,
    this.selected = false,
  });

  final String label;
  final bool folded;
  final VoidCallback onFold;

  /// What the words do; without it they fold the group as the arrow does.
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: selected ? p.chosen : Colors.transparent,
      shape: const StadiumBorder(),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              selected: selected,
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: onTap ?? onFold,
                child: Container(
                  height: 48,
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.only(left: 12),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: selected ? p.text : p.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            onPressed: onFold,
            tooltip: folded ? S.groupOpen(label) : S.groupFold(label),
            icon: AnimatedRotation(
              turns: folded ? -0.25 : 0,
              duration: Motion.of(context, Motion.medium),
              curve: Motion.smooth,
              child: Icon(
                CupertinoIcons.chevron_down,
                size: 16,
                color: p.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The foot of the sidebar: who this is, which opens the account menu, and the gear, which opens Settings at once.
class _SideAccount extends StatelessWidget {
  const _SideAccount({required this.inSettings});

  final bool inSettings;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final model = AppScope.of(context);
    return Row(
      children: [
        Expanded(
          child: Builder(
            builder: (button) => InkWell(
              customBorder: const StadiumBorder(),
              onTap: () => showAccountMenu(button),
              child: SizedBox(
                height: 52,
                child: Row(
                  children: [
                    // The words beside it are the button's: the avatar alone would be a second one
                    const SizedBox(width: 6),
                    const AccountAvatar(size: 36),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ListenableBuilder(
                        listenable: Listenable.merge([
                          model.settings,
                          model.room,
                          ?model.account,
                        ]),
                        builder: (context, _) => Text(
                          accountName(model),
                          key: const ValueKey('account-button'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        ListenableBuilder(
          listenable: model.update,
          builder: (context, _) {
            final waiting = model.update.info.hasUpdate;
            return IconButton(
              key: const ValueKey('sidebar-settings'),
              onPressed: () => openSettings(context),
              tooltip: S.settingsTitle,
              isSelected: inSettings,
              style: IconButton.styleFrom(
                backgroundColor: inSettings ? p.chosen : Colors.transparent,
              ),
              icon: Badge(
                key: waiting ? const ValueKey('update-dot') : null,
                smallSize: 9,
                backgroundColor: p.primary,
                isLabelVisible: waiting,
                child: Icon(CupertinoIcons.gear, size: 22, color: p.primary),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// A line of the sidebar: a tab, a list of the library, a playlist.
class _SideRow extends StatelessWidget {
  const _SideRow({
    required this.label,
    required this.onTap,
    this.icon,
    this.leading,
    this.selected = false,
    this.hint,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;

  /// In place of the icon, a playlist's cover.
  final Widget? leading;
  final bool selected;

  /// The key of a keyboard that does the same, at the end of the line.
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Material(
      // The lit row is told by its grey ground: its words stay the colour of words, as in Apple's sidebars
      color: selected ? p.chosen : Colors.transparent,
      shape: const StadiumBorder(),
      child: Semantics(
        selected: selected,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: SizedBox(
            // Not lower than a thing to touch (the sidebar is touched too: a tablet)
            height: 48,
            child: Row(
              children: [
                const SizedBox(width: 12),
                SizedBox(
                  width: 28,
                  child: Center(
                    child:
                        leading ??
                        // Every glyph in the accent, as Apple's sidebars draw them
                        Icon(icon, size: 22, color: p.primary),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyLarge,
                  ),
                ),
                if (hint case final key?)
                  ExcludeSemantics(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        border: Border.all(color: p.separator),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        key,
                        style: theme.labelSmall?.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 14),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The tabs, each with its place among the pages, in the order Apple Music has them: Search is the last. A function, not a
/// constant: the names follow the language.
List<LiquidTab> _tabs(String listen) => [
  LiquidTab(id: 0, icon: CupertinoIcons.house_fill, label: S.tabHome),
  LiquidTab(id: 2, icon: CupertinoIcons.music_albums_fill, label: S.tabLibrary),
  LiquidTab(id: 3, icon: CupertinoIcons.waveform, label: listen),
  LiquidTab(id: 1, icon: CupertinoIcons.search, label: S.tabSearch),
];

/// The mini player and the tabs of a phone, in the manner of Apple Music, open or folded away. Open, the mini player
/// floats above one capsule with the four tabs. Folded, the capsule gives way to a round button with the tab that is open,
/// and the mini player moves down between it and a round button for Search.
///
/// The bars take the same height either way, so that folding them moves nothing on the page; only they themselves
/// take touches, not the room around them.
class _Bars extends StatelessWidget {
  const _Bars({
    required this.controller,
    required this.shrink,
    required this.drop,
    required this.hideMini,
    required this.index,
    required this.onSelect,
    required this.onUnfold,
    required this.picking,
    required this.selection,
  });

  final RoomController controller;

  /// How far the button for the songs being picked has taken the place of the tabs, and those songs.
  final Animation<double> picking;
  final SongSelection? selection;

  /// How far the capsule of tabs has gone, and the mini player come down, 0 to 1.
  final Animation<double> shrink;
  final Animation<double> drop;

  /// Whether the mini player gives way, while the bars are open, to a card on the page that shows the same song.
  final ValueNotifier<bool> hideMini;

  /// The tab that is open.
  final int index;
  final ValueChanged<int> onSelect;
  final VoidCallback onUnfold;

  /// What the glass of the tabs, and of the mini player on its way with the sheet, reads from.
  static final _backdrop = BackdropKey();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final wide = HomeShell.isWide(context);
    final tabs = HomeShell.tabHeightOf(context);
    final mini = MiniPlayer.heightOf(context);
    // Between the mini player and the tabs, between the round buttons and the mini player, and to the sides of the screen
    final gap = wide ? 4.0 : 8.0;
    final apart = wide ? 8.0 : 10.0;
    // Room at the sides, or the bars look as wide as the screen and flat
    final side = wide ? 16.0 : 22.0;
    final column = HomeShell.columnInsetOf(context);
    final items = _tabs(HomeShell.listenLabelOf(context));
    final open = items.firstWhere((tab) => tab.id == index);
    return ListenableBuilder(
      listenable: Listenable.merge([controller, connectOf(context), shrink, drop, picking]),
      builder: (context, _) {
        final drop = this.drop.value;
        // The capsule dissolves in the first half of the fold, and the round buttons come in for the second
        final pick = picking.value;
        final bar = (1 - 2 * math.max<double>(shrink.value, pick)).clamp(0.0, 1.0);
        final round = (2 * shrink.value - 1).clamp(0.0, 1.0);
        // Where the row of tabs starts: below the mini player, when there is a song
        final row = controller.snapshot.current == null && roomOffered(context, controller) == null ? 0.0 : mini + gap;
        final pad = HomeShell.barsBottomOf(context);
        final shared = LibraryGlassScope.of(context);
        // The mini player's sides, folded: beside the open tab on the left and Search on the right, which is not there
        // while it is the tab that is open
        final beside = side + mini + apart;
        final left = side + (beside - side) * drop;
        final right = index == 1 ? side : left;
        Widget button(LiquidTab tab, {required VoidCallback onPressed}) =>
            IgnorePointer(
              ignoring: shrink.value < 1,
              child: GlassFade(
                visibility: round,
                child: Glass(
                  squish: true,
                  borderRadius: BorderRadius.circular(mini / 2),
                  child: IconButton(
                    onPressed: onPressed,
                    tooltip: tab.label,
                    icon: Icon(
                      tab.icon,
                      size: wide ? 22 : 26,
                      color: tab.id == index ? p.primary : p.text,
                    ),
                  ),
                ),
              ),
            );
        return Stack(
          // The fade reaches above the bars, which are only as high as themselves
          clipBehavior: Clip.none,
          children: [
            if (shared == null) _barsFade(context, row)
            else const SizedBox.shrink(),
            // Clear of the system's own bar. The glass of the mini player and the tabs shares one reading of the page
            // behind it, which is what the glass costs
            GlassLayer(
              backdropKey: shared ?? _backdrop,
              child: Padding(
                padding: EdgeInsets.only(
                  left: column.left,
                  right: column.right,
                  bottom: pad,
                ),
                child: SizedBox(
                  height: row + tabs,
                  child: Stack(
                    // A song that ends draws its capsule above the bars as it goes
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        left: side,
                        right: side,
                        bottom: 0,
                        height: tabs,
                        child: Visibility(
                          visible: bar > 0,
                          maintainState: true,
                          child: IgnorePointer(
                            ignoring: shrink.value > 0 || pick > 0,
                            child: GlassFade(
                              visibility: bar,
                              child: ValueListenableBuilder<bool>(
                                valueListenable: GlassConfig.liquid,
                                builder: (context, liquid, _) => liquid
                                    ? LiquidTabBar(
                                        tabs: items,
                                        selected: index,
                                        onSelected: onSelect,
                                        height: tabs,
                                        wide: wide,
                                        fading: bar < 1,
                                      )
                                    : _ClassicTabs(
                                        index: index,
                                        onSelect: onSelect,
                                        height: tabs,
                                        wide: wide,
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (pick > 0.5)
                        Positioned(
                          left: side,
                          right: side,
                          bottom: 0,
                          child: _SelectionButton(
                            selection: selection!,
                            seen: 2 * pick - 1,
                            height: tabs,
                          ),
                        ),
                      if (round > 0) ...[
                        Positioned(
                          left: side,
                          bottom: 0,
                          width: mini,
                          height: mini,
                          child: button(open, onPressed: onUnfold),
                        ),
                        if (index != 1)
                          Positioned(
                            right: side,
                            bottom: 0,
                            width: mini,
                            height: mini,
                            child: button(
                              items.last,
                              onPressed: () => onSelect(1),
                            ),
                          ),
                      ],
                      Positioned(
                        left: left,
                        right: right,
                        top:
                            (row - gap - mini) * (1 - drop) +
                            (row + tabs - mini) * drop,
                        child: ValueListenableBuilder<bool>(
                          valueListenable: hideMini,
                          builder: (context, hidden, child) =>
                              TweenAnimationBuilder<double>(
                                // At once under the full player, whose page the card is not in view on: the capsule
                                // would be seen on its way out as that closes
                                duration: PlayerSheetScope.of(context).coversMini
                                    ? Duration.zero
                                    : Motion.of(context, Motion.medium),
                                // Folded, the capsule sits beside the tab, where nothing else is
                                tween: Tween(
                                  end: hidden && drop == 0 ? 0 : 1,
                                ),
                                builder: (context, shown, child) => GlassFade(
                                  visibility: shown,
                                  child: IgnorePointer(
                                    ignoring: hidden && drop == 0,
                                    child: child,
                                  ),
                                ),
                                child: child,
                              ),
                          child: MiniPlayer(
                            controller: controller,
                            folded: drop,
                            backdropKey: shared ?? _backdrop,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The button for the songs being picked, as far in as [seen] says; it is pressed once it is all there.
class _SelectionButton extends StatelessWidget {
  const _SelectionButton({
    required this.selection,
    required this.seen,
    required this.height,
  });

  final SongSelection selection;
  final double seen;
  final double height;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: seen < 1,
    child: ExcludeFocus(
      excluding: seen < 1,
      child: GlassFade(
        visibility: seen,
        child: SelectionAction(selection, height: height),
      ),
    ),
  );
}

/// The tabs of 1.70, which the classic look keeps (Settings > Liquid Glass off): a capsule with a soft pill under the tab that
/// is open, and no lens.
class _ClassicTabs extends StatelessWidget {
  const _ClassicTabs({
    required this.index,
    required this.onSelect,
    required this.height,
    required this.wide,
  });

  final int index;
  final ValueChanged<int> onSelect;
  final double height;

  /// The word beside the icon and not under it: the bar is low.
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final items = _tabs(HomeShell.listenLabelOf(context));
    final slot = items.indexWhere((tab) => tab.id == index);
    return Glass(
      borderRadius: BorderRadius.circular(height / 2),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Slides to the tab that is opened
          AnimatedAlign(
            alignment: Alignment(2 * slot / (items.length - 1) - 1, 0),
            duration: Motion.of(context, Motion.spring),
            curve: Motion.snappy,
            child: FractionallySizedBox(
              widthFactor: 1 / items.length,
              heightFactor: 1,
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: p.text.withValues(alpha: 0.09),
                    shape: const StadiumBorder(),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final tab in items)
                Expanded(
                  child: Semantics(
                    selected: tab.id == index,
                    child: InkResponse(
                      onTap: () => onSelect(tab.id),
                      radius: 40,
                      child: _ClassicTab(
                        tab: tab,
                        open: tab.id == index,
                        wide: wide,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ClassicTab extends StatelessWidget {
  const _ClassicTab({
    required this.tab,
    required this.open,
    required this.wide,
  });

  final LiquidTab tab;
  final bool open;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final glyph = Icon(
      tab.icon,
      color: open ? p.primary : p.text,
      size: wide ? 22 : 26,
    );
    final name = Text(
      tab.label,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        // The word is in the deep shade of the accent: the accent itself is 3.5:1 on the tint of the lit pill, which is
        // too little for a word this small
        color: open ? p.link : p.text,
        fontSize: 10.5,
      ),
    );
    // A longer word (Vietnamese, large text) shrinks to the room in the lit pill instead of touching its edge
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: wide
            ? Row(children: [glyph, const SizedBox(width: 6), name])
            : Column(children: [glyph, const SizedBox(height: 2), name]),
      ),
    );
  }
}

/// Tells when a page is opened or closed in a tab.
class _StackWatcher extends NavigatorObserver {
  _StackWatcher(this.changed, {this.leaving});

  final ValueChanged<TransitionRoute<dynamic>>? leaving;

  final VoidCallback changed;

  /// The pages of the tab, the first at the bottom: the sidebar lights the row of the one on top ([Where]).
  final _routes = <Route<dynamic>>[];

  /// The name given to the page on top (`RouteSettings.name`), if it has one.
  String? get top => _routes.isEmpty ? null : _routes.last.settings.name;

  /// Whether a page with this name is anywhere in the tab's stack.
  bool contains(String name) =>
      _routes.any((route) => route.settings.name == name);

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.add(route);
    focusFirstOfNewRoute();
    changed();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is TransitionRoute<dynamic>) leaving?.call(route);
    _routes.remove(route);
    changed();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    changed();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final at = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (at >= 0) _routes.removeAt(at);
    if (newRoute != null) {
      _routes.insert(at < 0 ? _routes.length : at, newRoute);
    }
    changed();
  }
}

/// The names the pages that the sidebar has a row for go by, in `RouteSettings.name`.
abstract final class Where {
  static const settings = 'settings';

  /// A list of the library: [LibraryRequests]'s, or the id of a playlist.
  static String library(int spot) => 'library:$spot';

  static int? spotOf(String? name) =>
      name != null && name.startsWith('library:')
      ? int.tryParse(name.substring(8))
      : null;
}

/// Where a page opened from anywhere goes: into the tab that is showing, with the full player put away if it is open.
/// Sheets and the full player sit above the tabs, so their own navigator is the one for the whole screen, which is not
/// where such a page belongs.
abstract final class TabNavigation {
  static NavigatorState? Function()? _active;
  static String? Function()? _top;
  static bool Function(String name)? _has;
  static VoidCallback? _closePlayer;
  static VoidCallback? _search;

  /// Opens Search with the cursor in its field, from a page that has nothing to show but a way to find songs.
  static void search() => _search?.call();

  /// A named page ([Where]) that is already on top of the tab is not opened again: a second touch of Settings, or
  /// several in a row, leaves the one that is open. If it sits under another page of the tab, that page is closed
  /// instead of stacking a second copy on top of it.
  static Future<T?> push<T>(BuildContext context, Route<T> route) {
    _closePlayer?.call();
    final name = route.settings.name;
    if (name != null) {
      if (name == _top?.call()) return Future.value();
      if (_has?.call(name) ?? false) {
        _active?.call()?.popUntil((r) => r.settings.name == name);
        return Future.value();
      }
    }
    return (_active?.call() ?? Navigator.of(context)).push(route);
  }
}

/// Across the top of the web app while the browser has no group key: says so, and asks for it again.
class _KeyBand extends StatelessWidget {
  const _KeyBand({required this.onEnter});

  final VoidCallback onEnter;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Glass(
      alone: true,
      borderRadius: BorderRadius.zero,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
          child: Row(
            children: [
              Icon(Icons.key_rounded, size: 20, color: p.primary),
              const SizedBox(width: 10),
              Expanded(child: Text(S.webKeyMissing)),
              TextButton(onPressed: onEnter, child: Text(S.webKeyEnter)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A shared read must include the bottom fade before either filter runs.
/// Keep the moving lens separate so it still sees the bar below it.
class LibraryGlassScope extends InheritedWidget {
  const LibraryGlassScope({
    super.key,
    required this.shared,
    required super.child,
  });
  final BackdropKey? shared;
  static BackdropKey? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LibraryGlassScope>()?.shared;
  @override
  bool updateShouldNotify(LibraryGlassScope old) => old.shared != shared;
}

Widget _barsFade(BuildContext context, double row) {
  final pad = HomeShell.barsBottomOf(context);
  final tabs = HomeShell.tabHeightOf(context);
  final fade = pad + row + tabs + 28;
  final p = context.palette;
  // What scrolls under the bars fades into the page, a little under the mini player and the tabs and more
  // down to the system's own bar, so that nothing runs into the navigation buttons. Light over the glass:
  // the page shows through it, as through Apple Music's, and only the room under the tabs is nearly solid
  return Positioned(
    left: 0,
    right: 0,
    bottom: 0,
    height: fade,
    child: IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0, (fade - pad - tabs) / fade, (fade - pad) / fade, 1],
            colors: [
              p.base.withValues(alpha: 0),
              p.base.withValues(alpha: 0.25),
              p.base.withValues(alpha: 0.45),
              p.base.withValues(alpha: 0.9),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget libraryRootFade(BuildContext context) {
  final gap = HomeShell.isWide(context) ? 4.0 : 8.0;
  return _barsFade(context, MiniPlayer.heightOf(context) + gap);
}
