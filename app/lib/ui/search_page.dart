import 'dart:math' as math;
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'widgets/glass.dart';
import 'widgets/liquid/glass_field.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_log.dart';
import '../data/library_search.dart';
import '../data/models.dart';
import '../data/music_models.dart';
import '../data/room_controller.dart';
import '../data/song_key.dart';
import '../format.dart';
import '../strings.dart';
import '../theme/palette.dart';
import '../theme/theme.dart';
import 'artist_page.dart';
import 'clipboard_text.dart';
import 'collection_screen.dart';
import 'home_shell.dart';
import 'library_page.dart' show openLibraryFolder, openLibrarySpot;
import 'mood_page.dart';
import 'player/track_section.dart';
import 'scope.dart';
import 'widgets/artwork.dart';
import 'widgets/link_banner.dart';
import 'widgets/meta_line.dart';
import 'widgets/play_actions.dart';
import 'widgets/queue_actions.dart';
import 'widgets/shimmer.dart';
import 'widgets/song_selection.dart';
import 'widgets/track_columns.dart';
import 'widgets/track_menu.dart';
import 'widgets/track_tile.dart';
import 'widgets/motion.dart';
import 'widgets/focus_nav.dart';
import 'widgets/spinner.dart';
import 'widgets/row_chevron.dart';
import 'widgets/play_row.dart' show roundButtonStyle;
import 'widgets/pull_refresh.dart';
import 'widgets/root_title.dart';
import 'widgets/liquid/glass_segmented.dart';
import 'widgets/liquid/glass_snack_bar.dart';

/// Search YouTube Music (or paste a link) for anything: songs, videos, albums, artists, playlists, profiles and
/// podcasts. While the person types, a few completions and what is found so far are listed under one another; once
/// they press search, the filters appear, to keep one kind of result.
class SearchPage extends StatefulWidget {
  const SearchPage({super.key, this.focusNode, this.back});

  /// The search field's focus, for the shell to put the cursor in it (from the sidebar, or with the `/` key).
  final FocusNode? focusNode;

  /// What the shell's Back button asks of the page.
  final SearchBack? back;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

/// What Back needs of Search: whether anything is typed or found, which Back clears before it leaves the tab, and the
/// page's way of clearing it.
class SearchBack extends ValueNotifier<bool> {
  SearchBack() : super(false);

  VoidCallback? clear;

  /// Re-tapping Search while already on Search: scroll back to the top and focus the search field.
  VoidCallback? focusTop;
}

enum _Phase { idle, loading, results, failed }

class _SearchPageState extends State<SearchPage> {
  /// How many completions are offered.
  static const _completions = 3;

  /// How many videos YouTube itself gives for one page of the search.
  static const _youtubePage = 20;

  static const _capsule = OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(999)),
    borderSide: BorderSide.none,
  );

  /// Songs gathered over one search or several: they stay picked while other words are looked for.
  final _selection = SongSelection('search', keeps: true);

  final _field = TextEditingController();
  final _scroll = ScrollController();
  final _idleScroll = ScrollController();
  Timer? _debounce;
  _Phase _phase = _Phase.idle;

  /// The words the results on screen were asked for.
  String? _asked;

  /// Set once the person pressed search or picked a completion: only then are the filters offered.
  bool _submitted = false;

  /// The filters YouTube Music offers for the words asked, the one in use (null for everything, the top results) and
  /// whether it is the extra one for ordinary YouTube videos.
  List<SearchChip> _chips = const [];
  String? _params;
  bool _youtube = false;

  SearchItem? _top;
  List<SearchItem> _items = const [];

  /// Where the results after these are asked for.
  String? _more;
  bool _loadingMore = false;

  /// The search for everything has no results after its own, so once they are read to the end, the songs filter's
  /// give more: this is its code, null when the results are not those of a search for everything or it was used.
  String? _tail;

  /// How many videos were asked of YouTube itself when there may be more of them, else 0: it gives them over as many
  /// pages as are wanted, so more are asked for by asking for a larger number.
  int _youtubeLimit = 0;

  /// Guards against a slow answer for an old search replacing a newer one.
  int _generation = 0;

  /// How YouTube would complete what is typed, and the timer that waits for a pause before asking.
  List<String> _suggestions = const [];
  Timer? _suggestTimer;
  int _suggestGeneration = 0;

  /// The words of the search on screen, remembered once the person does something with its results.
  String? _lastQuery;

  /// Where the words are looked for: YouTube Music, or the person's own library (on the device, at once).
  bool _library = false;

  /// The field has the cursor. With it, or with words in it, the page is searching, as in Apple Music iOS 27: the Large
  /// Title steps aside, a cross beside the field leaves the search, and the places to search are offered.
  bool _focused = false;

  /// The moods YouTube Music offers, as tiles to browse while nothing is typed; asked for once, none until they come.
  List<MoodChip> _moods = const [];
  bool _moodsAsked = false;

  bool get _active => _focused || _field.text.isNotEmpty;

  RoomController get _room => AppScope.roomOf(context);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _field.addListener(_report);
    widget.back?.clear = _clear;
    widget.back?.focusTop = _focusTop;
  }

  void _report() => widget.back?.value = _field.text.isNotEmpty;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_moodsAsked) return;
    _moodsAsked = true;
    AppScope.of(context).music.home().then(
      (home) {
        if (mounted) setState(() => _moods = home.chips);
      },
      onError: (Object error) =>
          AppLog.w('search', 'moods could not be had: ${AppLog.describe(error)}'),
    );
  }

  void _focusTop() {
    void toTop(ScrollController c) {
      if (!c.hasClients || c.offset <= 0) return;
      final duration = Motion.of(context, Motion.medium);
      if (duration == Duration.zero) {
        c.jumpTo(0);
      } else {
        c.animateTo(0, duration: duration, curve: Curves.easeOut);
      }
    }
    toTop(_scroll);
    toTop(_idleScroll);
    widget.focusNode?.requestFocus();
  }

  /// Back, or the cross beside the field: the words, the results and the keyboard go, and the page is as it first was.
  void _clear() {
    _field.clear();
    _onChanged('');
    if (_library) setState(() => _library = false);
    FocusScope.of(context).unfocus();
  }

  /// Looks in YouTube Music, or in the library ([library]).
  void _scope(bool library) {
    if (library == _library) return;
    HapticFeedback.selectionClick();
    AppLog.k('search', 'scope ${library ? 'library' : 'music'}');
    setState(() => _library = library);
    final text = _field.text.trim();
    // The words typed while the library was searched have not been asked of YouTube Music yet
    if (!library && text.isNotEmpty) _onChanged(text);
  }

  @override
  void dispose() {
    widget.back?.clear = null;
    widget.back?.focusTop = null;
    _debounce?.cancel();
    _suggestTimer?.cancel();
    _field.dispose();
    _scroll.dispose();
    _idleScroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if ((_more != null || _tail != null || _youtubeLimit > 0) &&
        !_loadingMore &&
        _scroll.position.extentAfter < 600) {
      _loadMore();
    }
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    _suggestTimer?.cancel();
    // The library is searched as the words are drawn (`_libraryResults`): nothing to ask for
    if (_library && text.trim().isNotEmpty) {
      setState(() {});
      return;
    }
    if (text.trim().isEmpty) {
      _generation++;
      _suggestGeneration++;
      setState(() {
        _phase = _Phase.idle;
        _asked = null;
        _submitted = false;
        _top = null;
        _items = const [];
        _more = null;
        _tail = null;
        _youtubeLimit = 0;
        _suggestions = const [];
      });
      return;
    }
    // New words start from everything again, with the filters out of sight until search is pressed
    setState(() {
      _submitted = false;
      _params = null;
      _youtube = false;
    });
    _debounce = Timer(
      Waits.typed,
      () => _run(text.trim()),
    );
    // A link needs no completing
    if (!text.contains('youtu')) {
      _suggestTimer = Timer(
        Waits.typing,
        () => _suggest(text.trim()),
      );
    }
  }

  Future<void> _suggest(String text) async {
    final generation = ++_suggestGeneration;
    final found = await _room.suggest(text);
    if (!mounted || generation != _suggestGeneration) return;
    setState(() => _suggestions = found.take(_completions).toList());
  }

  /// Search was pressed, or a completion or an earlier search was picked: look now, and offer the filters.
  void _submit(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return;
    if (_library) {
      FocusScope.of(context).unfocus();
      return;
    }
    _debounce?.cancel();
    _suggestTimer?.cancel();
    _suggestGeneration++;
    FocusScope.of(context).unfocus();
    if (!text.contains('youtu')) AppScope.of(context).searches.add(text);
    final same = _asked == text && _params == null && !_youtube;
    setState(() {
      _submitted = true;
      _suggestions = const [];
    });
    // What is on screen, or on its way, is for these words already (a link is still gone to)
    if (!same || _phase == _Phase.failed || text.contains('youtu')) {
      _run(text, open: true);
    }
  }

  /// A completion or an earlier search was picked.
  void _pick(String term) {
    _field.value = TextEditingValue(
      text: term,
      selection: TextSelection.collapsed(offset: term.length),
    );
    setState(() {
      _params = null;
      _youtube = false;
    });
    _submit(term);
  }

  /// Looks for [query] in the way the filters say. With [open], a link to a playlist is opened as the page it is.
  Future<void> _run(String query, {bool open = false}) async {
    final generation = ++_generation;
    _lastQuery = query.contains('youtu') ? null : query;
    _asked = query;
    setState(() {
      _phase = _Phase.loading;
      _loadingMore = false;
    });
    try {
      final link = query.contains('youtu') ? await _room.lookup(query) : null;
      if (!mounted || generation != _generation) return;
      if (link != null) {
        _show(
          items: [for (final t in link.tracks) _videoItem(t)],
          chips: const [],
        );
        final list = RegExp(r'[?&]list=([\w-]+)').firstMatch(query)?[1];
        if (open && link.playlistTitle != null && list != null) {
          openCollection(context, id: list, title: link.playlistTitle);
        }
        return;
      }
      if (_youtube) {
        final found = await _room.search(query, songsOnly: false);
        if (!mounted || generation != _generation) return;
        // A song and its official video come up side by side: one row is enough
        _show(
          items: [for (final t in uniqueSongs(found)) _videoItem(t)],
          youtubeLimit: found.length >= _youtubePage ? _youtubePage : 0,
        );
        return;
      }
      final found = await AppScope.of(context).music
          .searchPage(query, params: _params);
      if (!mounted || generation != _generation) return;
      _show(
        top: found.top,
        items: found.items,
        // The filters are those of the search for everything; a filtered answer repeats them
        chips: _params == null ? found.chips : null,
        more: found.more,
        tail: _params == null && found.more == null
            ? found.chips.where((c) => c.label == 'Songs').firstOrNull?.params
            : null,
      );
    } on Object {
      if (!mounted || generation != _generation) return;
      setState(() => _phase = _Phase.failed);
    }
  }

  void _show({
    SearchItem? top,
    required List<SearchItem> items,
    List<SearchChip>? chips,
    String? more,
    String? tail,
    int youtubeLimit = 0,
  }) {
    setState(() {
      _top = top;
      _items = items;
      _more = more;
      _tail = tail;
      _youtubeLimit = youtubeLimit;
      if (chips != null) _chips = chips;
      _phase = _Phase.results;
    });
    // A touch on one of the first songs is the likely next step
    _room.warmUp([for (final item in [?top, ...items]) ?item.track]);
  }

  /// An ordinary YouTube video, which is what the search of YouTube itself and a pasted link give.
  SearchItem _videoItem(Track track) => SearchItem(
    kind: 'video',
    id: track.videoId,
    title: track.title,
    thumb: track.thumb,
    track: track,
  );

  /// The next videos of the search of YouTube itself, which has no token: the same search is asked for a larger number,
  /// and what is new in it is put at the end.
  Future<void> _loadMoreYoutube() async {
    final query = _asked;
    if (query == null || _loadingMore) return;
    final wanted = _youtubeLimit + _youtubePage;
    final generation = _generation;
    setState(() => _loadingMore = true);
    try {
      final found = await _room.search(query, songsOnly: false, limit: wanted);
      if (!mounted || generation != _generation) return;
      final known = {for (final i in _items) i.id};
      setState(() {
        _items = [
          ..._items,
          for (final t in uniqueSongs(found))
            if (!known.contains(t.videoId)) _videoItem(t),
        ];
        _youtubeLimit = found.length >= wanted ? wanted : 0;
        _loadingMore = false;
      });
    } on Object {
      if (!mounted || generation != _generation) return;
      setState(() => _loadingMore = false);
    }
  }

  Future<void> _loadMore() async {
    if (_youtubeLimit > 0) return _loadMoreYoutube();
    final token = _more;
    final tail = _tail;
    final query = _asked;
    if ((token == null && (tail == null || query == null)) || _loadingMore) {
      return;
    }
    final generation = _generation;
    setState(() => _loadingMore = true);
    try {
      final music = AppScope.of(context).music;
      final next = token != null
          ? await music.searchMore(token)
          : await music.searchPage(query!, params: tail);
      if (!mounted || generation != _generation) return;
      final known = {for (final i in _items) '${i.kind} ${i.id}'};
      setState(() {
        _items = [
          ..._items,
          for (final i in next.items)
            if (!known.contains('${i.kind} ${i.id}')) i,
        ];
        _more = next.more;
        _tail = null;
        _loadingMore = false;
      });
    } on Object {
      if (!mounted || generation != _generation) return;
      // The results so far stay; scrolling again tries again
      setState(() => _loadingMore = false);
    }
  }

  /// A filter was chosen: [params] for one kind of result, none for everything, or the one for YouTube itself.
  void _choose({String? params, bool youtube = false}) {
    if (_params == params && _youtube == youtube) return;
    HapticFeedback.selectionClick();
    setState(() {
      _params = params;
      _youtube = youtube;
      _top = null;
      _items = const [];
      _more = null;
      _tail = null;
      _youtubeLimit = 0;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    final text = _field.text.trim();
    if (text.isNotEmpty) _run(text);
  }

  /// Remembers the words of the search once the person does something with what it found.
  void _remember() {
    final query = _lastQuery;
    if (query != null) AppScope.of(context).searches.add(query);
  }

  /// A touch on a result: what plays plays (or is queued, in a room), the rest opens its page.
  void _open(SearchItem item) {
    _remember();
    final track = item.track;
    if (track != null) {
      playNow(context, track);
      return;
    }
    // The field itself gives the cursor up, not its scope, which would remember it: the keyboard came back over the results
    // on the way Back, and every step of it laid the page out again in the middle of the slide
    widget.focusNode?.unfocus();
    switch (item.kind) {
      case 'artist' || 'profile':
        openArtist(context, item.id);
      default:
        openCollection(
          context,
          id: item.id,
          title: item.title,
          thumb: item.thumb,
        );
    }
  }

  /// Nothing typed: what was searched for lately, the moods to browse and songs to try, or a hint when there is none.
  Widget _idle(BuildContext context) {
    final model = AppScope.of(context);
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: Listenable.merge([model.library, model.searches]),
      builder: (context, _) {
        final terms = model.searches.terms;
        final songs = model.library.forYou;
        final moods = _moods;
        _selection.offer(songs);
        if (terms.isEmpty && songs.isEmpty && moods.isEmpty) {
          return _Message(
            key: ValueKey('idle'),
            icon: CupertinoIcons.search,
            title: S.searchEmptyTitle,
            body: S.searchEmptyBody,
          );
        }
        // The recent searches run the width of the page, so the songs under them do too (they are no album's)
        return TrackColumns(
          album: false,
          contentMax: TrackColumns.maxContent(album: true),
          child: CustomScrollView(
            key: const ValueKey('idle'),
            controller: _idleScroll,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              PullRefresh(onRefresh: model.library.refreshForYou),
              SliverPadding(
                padding: EdgeInsets.only(
                  bottom: HomeShell.bottomInsetOf(context),
                ),
                sliver: SliverList.list(children: [
              if (terms.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 8, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(S.recentSearches, style: theme.titleLarge),
                      ),
                      TextButton(
                        onPressed: model.searches.clear,
                        child: Text(S.clear),
                      ),
                    ],
                  ),
                ),
                for (final term in terms)
                  InkWell(
                    onTap: () => _pick(term),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 8, 4),
                      child: Row(
                        children: [
                          Icon(CupertinoIcons.clock, color: p.textTertiary),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              term,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.bodyLarge,
                            ),
                          ),
                          IconButton(
                            onPressed: () => model.searches.remove(term),
                            tooltip: S.remove,
                            icon: Icon(
                              CupertinoIcons.xmark,
                              size: 18,
                              color: p.textTertiary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
              if (moods.isNotEmpty)
                SelectionDim(on: _selection.on, child: _MoodGrid(moods: moods)),
              if (songs.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
                  child: Text(S.forYou, style: theme.titleLarge),
                ),
                for (final track in songs)
                  TrackTile(
                    track: track,
                    selection: _selection,
                    onTap: () => playNow(context, track),
                    trailing: TrackMenu(
                      track: track,
                      onAdd: () => queueTrack(context, track),
                      onPlayNext: () =>
                          queueTrack(context, track, playNext: true),
                    ),
                  ),
              ],
                ]),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => SelectionHost(selection: _selection, builder: _page);

  Widget _page(BuildContext context, SongSelection selection) {
    final theme = Theme.of(context).textTheme;
    final active = _active;
    final selecting = selection.on;
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // While searching the Large Title steps aside and the field goes up to the top (Apple Music iOS 27)
          MotionSize(
            alignment: Alignment.topLeft,
            child: AnimatedSwitcher(
              duration: Motion.of(context, Motion.quick),
              // As large as the one that comes: the one that goes is only drawn there
              layoutBuilder: (current, leaving) => Stack(
                clipBehavior: Clip.none,
                children: [
                  for (final w in leaving)
                    Positioned(key: w.key, top: 0, left: 0, right: 0, child: w),
                  ?current,
                ],
              ),
              child: active
                ? const SizedBox(key: ValueKey('no-title'), width: double.infinity, height: 10)
                // Scrolled, its name is small in the middle of the top, as on the first page of the other tabs
                : _scrolledPast && _smallTitle(context)
                ? SizedBox(
                    key: const ValueKey('small-title'),
                    width: double.infinity,
                    height: 44,
                    child: Center(
                      child: Text(S.tabSearch, style: theme.titleMedium),
                    ),
                  )
                : Padding(
                    key: const ValueKey('large-title'),
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                    child: SizedBox(
                      width: double.infinity,
                      child: Text(S.tabSearch, style: theme.headlineLarge),
                    ),
                  ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  // Told when the cursor goes into the field or leaves it; the field itself is the gate's
                  child: Focus(
                    canRequestFocus: false,
                    skipTraversal: true,
                    // Focus can move while a frame is laid out (a page pushed over the tab): the page answers in the
                    // next one
                    onFocusChange: (on) => WidgetsBinding.instance
                        .addPostFrameCallback((_) {
                          if (mounted && _focused != on) {
                            setState(() => _focused = on);
                          }
                        }),
                    child: ListenableBuilder(
              listenable: _field,
              builder: (context, _) => TvFieldGate(
                focusNode: widget.focusNode,
                builder: (fieldNode, readOnly) => GlassField(
                  radius: 100,
                  child: TextField(
                  focusNode: fieldNode,
                  readOnly: readOnly,
                  controller: _field,
                  onChanged: _onChanged,
                  onSubmitted: _submit,
                  textInputAction: TextInputAction.search,
                  style: theme.bodyLarge,
                  // A flat recessed capsule under the Large Title (Apple Music iOS 27: nothing scrolls beneath it)
                  decoration: InputDecoration(
                    filled: false,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 13,
                    ),
                    border: _capsule,
                    enabledBorder: _capsule,
                    focusedBorder: _capsule.copyWith(
                      borderSide: BorderSide(
                        color: context.palette.primary,
                        width: 1.5,
                      ),
                    ),
                    hintText: _library ? S.searchLibraryHint : S.searchHint,
                    prefixIcon: Icon(
                      CupertinoIcons.search,
                      color: context.palette.textTertiary,
                    ),
                    suffixIcon: _field.text.isEmpty
                        ? IconButton(
                            tooltip: S.pasteLink,
                            icon: Icon(
                              Icons.content_paste_rounded,
                              color: context.palette.textTertiary,
                            ),
                            onPressed: _paste,
                          )
                        : IconButton(
                            tooltip: S.clearSearch,
                            icon: Icon(
                              Icons.cancel_rounded,
                              color: context.palette.textTertiary,
                            ),
                            onPressed: () {
                              _field.clear();
                              _onChanged('');
                            },
                          ),
                  ),
                )),
              ),
            ),
                  ),
                ),
                // Leaves the search: the words, the keyboard and the library scope go (the cross in the field only
                // clears the words)
                // While songs are picked there is one way out, the cross that ends that
                Reveal(
                  shown: active && !selecting,
                  axis: Axis.horizontal,
                  onGlass: true,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: IconButton(
                      key: const ValueKey('search-cancel'),
                      onPressed: _clear,
                      tooltip: S.cancelSearch,
                      style: roundButtonStyle(context, size: 48, live: true, pinned: true),
                      icon: const Icon(CupertinoIcons.xmark, size: 18),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Reveal(
            shown: active || selecting,
            axis: Axis.vertical,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              // The songs are picked in the place that was being searched
              child: SelectionSwap(
                on: selecting,
                keep: true,
                idleGlass: false,
                pickingGlass: false,
                picking: SelectionBar(selection),
                idle: GlassSegmented<bool>(
                key: const ValueKey('search-scope'),
                segments: [
                  ButtonSegment(value: false, label: Text(S.searchScopeMusic)),
                  ButtonSegment(value: true, label: Text(S.tabLibrary)),
                ],
                selected: {_library},
                onSelectionChanged: (chosen) => _scope(chosen.first),
              )),
            ),
          ),
          // The filters are only offered once search was pressed
          if (!_library && _submitted && _phase != _Phase.idle)
            _filters(context),
          ListenableBuilder(
            listenable: _room,
            builder: (context, _) => LinkBanner(link: _room.snapshot.link),
          ),
          Expanded(
            child: NotificationListener<ScrollNotification>(
              onNotification: _scrolled,
              child: _library && _field.text.trim().isNotEmpty
                  ? _libraryResults(context)
                  : _content(context),
            ),
          ),
        ],
      ),
    );
  }

  /// Whether the page under the field is scrolled down, which makes the large title small.
  bool _scrolledPast = false;

  bool _smallTitle(BuildContext context) =>
      switch (HomeShell.layoutOf(context)) {
        ShellLayout.bars || ShellLayout.sidebar => true,
        // The lit tab is the name there
        ShellLayout.tabs || ShellLayout.rail => false,
      };

  bool _scrolled(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    // The page grows as the title gives way: it comes back at the very top only, or the two would chase each other
    final past = _scrolledPast
        ? n.metrics.pixels > 0
        : n.metrics.pixels > RootTitle.after &&
              n.metrics.maxScrollExtent > 2 * RootTitle.after;
    if (past != _scrolledPast) setState(() => _scrolledPast = past);
    return false;
  }

  /// "Top results", songs, the one for ordinary YouTube videos, and the other filters YouTube Music gives for these
  /// words: songs and videos are what most searches are for, so they come first.
  Widget _filters(BuildContext context) {
    Widget chip(SearchChip chip) => Padding(
      padding: const EdgeInsets.only(left: 8),
      child: _FilterChip(
        label: S.searchChip(chip.label),
        selected: _params == chip.params && !_youtube,
        onTap: () => _choose(params: chip.params),
      ),
    );
    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        children: [
          _FilterChip(
            label: S.searchTop,
            selected: _params == null && !_youtube,
            onTap: _choose,
          ),
          for (final c in _chips.where((c) => c.label == 'Songs')) chip(c),
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: _FilterChip(
              label: S.searchYouTube,
              selected: _youtube,
              onTap: () => _choose(youtube: true),
            ),
          ),
          for (final c in _chips.where((c) => c.label != 'Songs')) chip(c),
        ],
      ),
    );
  }

  Future<void> _paste() async {
    final text = (await clipboardText())?.trim();
    if (!mounted) return;
    if (text == null) {
      // The cursor goes into the field, so the keyboard can paste there
      widget.focusNode?.requestFocus();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(GlassSnackBar(content: Text(S.clipboardRefused)));
      return;
    }
    if (text.isEmpty) return;
    _field.text = text;
    // A pasted link is meant to be gone to
    _onChanged(text);
    _submit(text);
  }

  /// What of the library has the words: its playlists and folders, then its songs. Found on the device as the words
  /// are typed (`searchLibrary`), so there is no loading and no filter.
  Widget _libraryResults(BuildContext context) {
    final bottom = _bottom(context);
    final model = AppScope.of(context);
    return ListenableBuilder(
      listenable: model.library,
      builder: (context, _) {
        final found = searchLibrary(model.library, _field.text);
        if (found.isEmpty) {
          return _Message(
            key: const ValueKey('library-none'),
            icon: CupertinoIcons.music_note_list,
            title: S.noResults,
            body: S.searchLibraryEmpty,
            action: FilledButton.tonal(
              onPressed: () => _scope(false),
              child: Text(S.searchLibraryEmptyAction),
            ),
          );
        }
        _selection.offer(found.songs);
        void opened(String kind) =>
            AppLog.k('search', 'library result opened: $kind');
        return TrackColumnsScope(
          tracks: found.songs,
          contentMax: TrackColumns.maxContent(album: true),
          child: ListView(
            key: const ValueKey('library-results'),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.only(
              top: 4,
              bottom: bottom,
            ),
            children: [
              if (found.playlists.isNotEmpty || found.folders.isNotEmpty) ...[
                SectionHeading(S.playlists),
                for (final folder in found.folders)
                  _ResultRow(
                    selection: _selection,
                    item: SearchItem(
                      kind: 'playlist',
                      id: 'folder-${folder.id}',
                      title: folder.name,
                      label: 'Folder',
                    ),
                    onTap: (_) {
                      opened('folder');
                      openLibraryFolder(context, folder.id);
                    },
                  ),
                for (final playlist in found.playlists)
                  _ResultRow(
                    selection: _selection,
                    item: SearchItem(
                      kind: 'playlist',
                      id: 'playlist-${playlist.id}',
                      title: playlist.name,
                      subtitle: S.songCount(playlist.count),
                      thumb: playlist.thumbs.firstOrNull,
                    ),
                    onTap: (_) {
                      opened('playlist');
                      openLibrarySpot(context, playlist.id);
                    },
                  ),
              ],
              if (found.songs.isNotEmpty) ...[
                SectionHeading(S.searchChip('Songs')),
                const TrackColumnsHeader(),
                for (final track in found.songs)
                  TrackTile(
                    track: track,
                    selection: _selection,
                    onTap: () {
                      opened('song');
                      playNow(context, track);
                    },
                    trailing: TrackMenu(
                      track: track,
                      onAdd: () => queueTrack(context, track),
                      onPlayNext: () =>
                          queueTrack(context, track, playNext: true),
                    ),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }

  /// The completions, then what was found: one list that scrolls.
  List<Widget> _completionRows() => [
    if (!_submitted && _field.text.trim().isNotEmpty)
      for (final term in _suggestions)
        _CompletionRow(term: term, onTap: () => _pick(term)),
  ];

  double _bottom(BuildContext context) =>
      HomeShell.bottomInsetOf(context) +
      (_selection.on ? HomeShell.selectionInsetOf(context) : 0);

  Widget _content(BuildContext context) {
    final bottom = _bottom(context);
    if (_phase == _Phase.results) {
      _selection.offer([?_top?.track, for (final item in _items) ?item.track]);
    } else if (_phase != _Phase.idle || _field.text.trim().isNotEmpty) {
      _selection.offer(const []);
    }
    return AnimatedSwitcher(
      duration: Motion.of(context, Motion.medium),
      // The loading rows and the results are different shapes: the one that goes is gone at once, instead of showing
      // through the one that comes
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [?current]),
      child: switch (_phase) {
        // Before the first answer, what is typed has its completions only
        _Phase.idle when _field.text.trim().isNotEmpty => ListView(
          key: const ValueKey('typing'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: _completionRows(),
        ),
        _Phase.idle => _idle(context),
        _Phase.loading => Column(
          key: const ValueKey('loading'),
          children: [
            ..._completionRows(),
            const Expanded(child: SkeletonList()),
          ],
        ),
        _Phase.failed => _Message(
          key: ValueKey('failed'),
          icon: Icons.wifi_off_rounded,
          title: S.searchFailed,
          action: FilledButton(
            key: const ValueKey('search-again'),
            onPressed: () => _run(_field.text.trim(), open: true),
            child: Text(S.tryAgain),
          ),
        ),
        _Phase.results when _items.isEmpty && _top == null => Column(
          key: const ValueKey('empty'),
          children: [
            ..._completionRows(),
            Expanded(
              child: _Message(
                icon: Icons.music_off_rounded,
                title: S.noResults,
                body: S.noResultsBody,
                action: FilledButton.tonal(
                  onPressed: () {
                    _field.clear();
                    _onChanged('');
                    widget.focusNode?.requestFocus();
                  },
                  child: Text(S.clearSearch),
                ),
              ),
            ),
          ],
        ),
        // In a wide window the songs stand in columns, with an album's name beside each that has one
        // The rows of other kinds (an album, a podcast) are as wide as the page, so the songs are too: with the usual cap of
        // a list with no album they stood shorter than them, and out of line
        _Phase.results => TrackColumnsScope(
          tracks: [for (final item in _items) ?item.track],
          contentMax: TrackColumns.maxContent(album: true),
          child: ListView(
          key: const ValueKey('results'),
          controller: _scroll,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.only(top: 4, bottom: bottom),
          children: [
            ..._completionRows(),
            if (_top != null) ...[
              SectionHeading(S.topResult),
              _ResultRow(item: _top!, onTap: _open, labelled: true, selection: _selection),
              if (_items.isNotEmpty) const SizedBox(height: 6),
            ],
            if (_items.isNotEmpty) const TrackColumnsHeader(),
            for (final item in _items)
              _ResultRow(
                item: item,
                onTap: _open,
                selection: _selection,
                labelled: _params == null && !_youtube,
              ),
            if (_loadingMore)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(
                  child: SizedBox.square(
                    dimension: 22,
                    child: Spinner(),
                  ),
                ),
              ),
          ],
        ),
        ),
      },
    );
  }
}

/// One way YouTube would complete what is typed.
class _CompletionRow extends StatelessWidget {
  const _CompletionRow({required this.term, required this.onTap});

  final String term;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
        child: Row(
          children: [
            Icon(CupertinoIcons.search, size: 20, color: p.textTertiary),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                term,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
            Icon(Icons.north_west_rounded, size: 18, color: p.textTertiary),
          ],
        ),
      ),
    );
  }
}

/// One result: what plays has the usual row of a song, the rest (an album, an artist, a playlist) has a row that opens
/// its page.
class _ResultRow extends StatelessWidget {
  const _ResultRow({
    required this.item,
    required this.onTap,
    required this.selection,
    this.labelled = false,
  });

  /// The songs being picked: what is no song steps back meanwhile.
  final SongSelection selection;
  final SearchItem item;
  final ValueChanged<SearchItem> onTap;

  /// Says what kind of result it is, as the list of everything has all kinds mixed.
  final bool labelled;

  /// What kind of result it is, in the language of the app.
  String get _kind => switch (item.kind) {
    'song' => S.kindSong,
    'video' => S.kindVideo,
    'episode' => S.kindEpisode,
    'artist' => S.infoArtist,
    'profile' => S.kindProfile,
    'album' => S.collectionKind(item.label ?? 'Album'),
    _ => S.collectionKind(item.label ?? 'Playlist'),
  };

  @override
  Widget build(BuildContext context) {
    final track = item.track;
    if (track != null) {
      final episode = item.kind == 'episode';
      // Who it is by, and apart from that how many watched it, which is not cut as the name is
      final views = splitViews(track is MusicTrack ? track.stats : null).views;
      final line = episode ? item.subtitle : track.artist;
      return TrackTile(
        track: track,
        subtitle: line,
        lead: labelled ? _kind : null,
        meta: episode ? null : views,
        selection: selection,
        onTap: () => onTap(item),
        trailing: TrackMenu(
          track: track,
          onAdd: () => queueTrack(context, track),
          onPlayNext: () => queueTrack(context, track, playNext: true),
        ),
      );
    }
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final round = item.kind == 'artist' || item.kind == 'profile';
    // The same picture and the same height as the row of a song, so all kinds of result line up
    const size = TrackTile.coverSize;
    final split = splitViews(item.subtitle);
    // What kind of result it is stays: with no way to play it from here, it is what tells an album from an artist
    final line = [_kind, split.text].where((e) => e.isNotEmpty).join(' · ');
    return SelectionDim(on: selection.on, child: InkWell(
      onTap: () => onTap(item),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: TrackTile.horizontalPadding,
          vertical: TrackTile.verticalPadding,
        ),
        child: Row(
          children: [
            Artwork(
              url: item.thumb,
              size: size,
              radius: round ? size / 2 : SapocheTheme.artworkRadius,
            ),
            const SizedBox(width: TrackTile.coverGap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyLarge,
                  ),
                  const SizedBox(height: 2),
                  MetaLine(
                    text: line,
                    meta: split.views,
                    style: theme.bodyMedium?.copyWith(color: p.textSecondary),
                  ),
                ],
              ),
            ),
            // As wide as the menu of a song, so the end of every row is in the same place
            SizedBox(
              width: 48,
              child: const RowChevron(),
            ),
          ],
        ),
      ),
    ));
  }
}

class _Message extends StatelessWidget {
  const _Message({
    super.key,
    required this.icon,
    required this.title,
    this.body,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? body;

  /// What to do about it, under the words.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Center(
      // In a low window the words and the button are higher than what is left of it
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          40,
          0,
          40,
          HomeShell.bottomInsetOf(context),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: p.primary.withValues(alpha: 0.55)),
            const SizedBox(height: 14),
            Text(title, style: theme.titleMedium, textAlign: TextAlign.center),
            if (body != null) ...[
              const SizedBox(height: 6),
              Text(
                body!,
                style: theme.bodyMedium?.copyWith(color: p.textSecondary),
                textAlign: TextAlign.center,
              ),
            ],
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

/// A pill that narrows what a search looks for: a fixed height, with the words in the middle of it. As in the scope
/// row of Apple Music iOS 27, only the chosen one is a filled pill (the accent); the others are their words alone.
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final pill = InkWell(
      borderRadius: BorderRadius.circular(17),
      onTap: onTap,
      child: Container(
        height: 34,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Text(
          label,
          // The font's own spacing above and below the letters is uneven: one height for the line, centred
          strutStyle: const StrutStyle(forceStrutHeight: true, height: 1),
          style: Theme.of(context).textTheme.labelMedium
              ?.copyWith(fontSize: 13, color: selected ? p.onPrimary : p.text),
        ),
      ),
    );
    // One thing to a screen reader: its word, a button, and whether it is the chosen one
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        child: selected
            ? Glass(
                alone: true,
                tint: p.primary,
                borderRadius: BorderRadius.circular(17),
                child: pill,
              )
            : Material(type: MaterialType.transparency, child: pill),
      ),
    );
  }
}

/// The moods YouTube Music offers (Relax, Workout, Focus...), as the tiles Apple Music's Search browses by, each in a
/// colour of its own; a touch opens what suits the mood.
class _MoodGrid extends StatelessWidget {
  const _MoodGrid({required this.moods});

  final List<MoodChip> moods;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final p = context.palette;
    return Column(
      key: const ValueKey('search-moods'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
          child: Text(S.browseMoods, style: theme.titleLarge),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: LayoutBuilder(
            builder: (context, box) {
              const gap = 10.0;
              final columns = moodColumns(moods.length, box.maxWidth);
              final width = (box.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final (i, mood) in moods.indexed)
                    SizedBox(
                      width: width,
                      child: _MoodTile(
                        label: mood.label,
                        tone: moodTone(p, i),
                        onTap: () {
                          AppLog.k('search', 'mood opened from the grid');
                          openMood(context, mood);
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _MoodTile extends StatelessWidget {
  const _MoodTile({
    required this.label,
    required this.tone,
    required this.onTap,
  });

  final String label;
  final Color tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final deep = HSLColor.fromColor(tone);
    return Material(
      color: tone,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 76),
          alignment: Alignment.bottomLeft,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          // A little deeper towards the corner the words are in
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [
                tone,
                deep
                    .withLightness((deep.lightness - 0.06).clamp(0.0, 1.0))
                    .toColor(),
              ],
            ),
          ),
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }
}

/// How many tiles of [count] stand side by side in [width]: the number nearest to the usual one that leaves no row
/// short, if there is one with tiles wide enough for their words.
@visibleForTesting
int moodColumns(int count, double width) {
  final usual = width >= 900
      ? 4
      : width >= 600
      ? 3
      : 2;
  final most = math.min(6, width ~/ 170);
  for (var off = 0; off < 5; off++) {
    for (final columns in [usual + off, usual - off]) {
      if (columns >= 2 && columns <= most && count % columns == 0) return columns;
    }
  }
  return usual;
}

/// The colour of the [index]th mood tile: the first is the hue of the accent (pink, or the one picked), and the others
/// go round from it far enough to be told apart. As deep as white words need to keep 4.5:1 on it, in both themes.
Color moodTone(Palette p, int index) {
  const turns = [0.0, -76.0, 32.0, -140.0, -36.0, -112.0, 56.0, -168.0, -56.0, -96.0];
  const lights = [0.46, 0.48, 0.42, 0.36, 0.44, 0.44];
  final hue = HSLColor.fromColor(p.primary).hue;
  var tone = HSLColor.fromAHSL(
    1,
    (hue + turns[index % turns.length]) % 360,
    0.55,
    lights[index % lights.length],
  );
  double onWhite(Color c) => 1.05 / (c.computeLuminance() + 0.05);
  while (onWhite(tone.toColor()) < 4.5 && tone.lightness > 0.1) {
    tone = tone.withLightness(tone.lightness - 0.03);
  }
  return tone.toColor();
}
