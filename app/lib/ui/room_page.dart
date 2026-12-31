import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'widgets/liquid/glass_surfaces.dart';
import 'widgets/glass.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import '../data/room_controller.dart';
import '../strings.dart';
import '../theme/theme.dart';
import 'chat_sheet.dart';
import 'home_shell.dart';
import 'members_sheet.dart' show memberStatus, showMembersSheet;
import 'player/parts.dart' show SyncChip;
import 'player_sheet.dart';
import 'rooms_sheet.dart';
import 'scope.dart';
import 'widgets/touch_box.dart';
import 'widgets/appear.dart';
import 'widgets/artwork.dart';
import 'widgets/avatars.dart';
import 'widgets/delete_background.dart';
import 'widgets/motion.dart';
import 'widgets/equalizer.dart';
import 'widgets/link_banner.dart';
import 'widgets/meta_line.dart';
import 'widgets/on_screen.dart';
import 'widgets/queued_autoplay.dart';
import 'widgets/root_title.dart';
import 'widgets/song_selection.dart';
import 'widgets/scroll_edge.dart';
import 'widgets/qr_code_view.dart';
import 'widgets/track_columns.dart' show ListWidth;
import 'widgets/track_tile.dart';
import 'widgets/transport.dart';
import 'widgets/focus_nav.dart';
import 'widgets/queue_handle.dart';

/// What is playing and what is queued: the room's shared queue while in a room, and otherwise
/// this device's own, with the way into a room at the top.
class RoomPage extends StatefulWidget {
  const RoomPage({super.key, required this.onAddSongs});

  final VoidCallback onAddSongs;

  @override
  State<RoomPage> createState() => _RoomPageState();
}

class _RoomPageState extends State<RoomPage> {
  /// Songs that were already on the list, so only ones that show up later animate in.
  final _known = <String>{};
  bool _seeded = false;

  final _selection = SongSelection('queue');

  VoidCallback get onAddSongs => widget.onAddSongs;

  @override
  Widget build(BuildContext context) => SelectionHost(selection: _selection, builder: _page);

  Widget _page(BuildContext context, SongSelection selection) {
    final selecting = selection.on;
    final controller = AppScope.roomOf(context);
    if (!_seeded) {
      _seeded = true;
      _known.addAll(controller.snapshot.queue.map((e) => e.id));
    }
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final snapshot = controller.snapshot;
        // Remember what is on screen once this frame is done
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _known.addAll(snapshot.queue.map((e) => e.id)),
        );
        // Every row with a ring, those played too; the song playing in a room is a card of its own
        selection.offer(
          [
            for (final e in snapshot.queue)
              if (!snapshot.inRoom || e.id != snapshot.current?.id) e,
          ],
          order: snapshot.queue,
        );
        // The list starts below the status bar and scrolls up under it; room action pill floats stationary on top
        return ScrollEdge(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              RootTitle(title: _titleOf(snapshot), away: selecting, child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: SizedBox(height: ScrollEdge.topOf(context)),
                ),
                SliverToBoxAdapter(child: _Header(snapshot: snapshot, selecting: selecting)),
                SliverToBoxAdapter(child: LinkBanner(link: snapshot.link)),
                if (snapshot.solo)
                  SliverToBoxAdapter(
                    child: _SoloBanner(controller: controller),
                  ),
                if (snapshot.inRoom &&
                    snapshot.guestControl == GuestControl.add &&
                    !snapshot.canControl)
                  const SliverToBoxAdapter(child: _GuestsAddOnlyBanner()),
                if (snapshot.phase == 'idle' &&
                    snapshot.queue.isNotEmpty &&
                    !snapshot.solo)
                  SliverToBoxAdapter(
                    child: _FinishedBanner(controller: controller),
                  ),
                if (snapshot.queue.isEmpty && snapshot.inRoom)
                  // One card: alone, the way to get company is what the page is for; with company, the way to add songs
                  SliverToBoxAdapter(
                    child: _EmptyRoom(
                      controller: controller,
                      onAddSongs: onAddSongs,
                      alone: snapshot.members.length <= 1,
                    ),
                  )
                else if (snapshot.queue.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _EmptyQueue(
                      onAddSongs: onAddSongs,
                      body: snapshot.inRoom
                          ? S.emptyQueueBody
                          : S.emptyQueueBodyAlone,
                    ),
                  )
                else
                  ..._queueSlivers(context, controller, snapshot),
                SliverToBoxAdapter(
                  child: AnimatedContainer(
                    duration: Motion.of(context, Motion.spring),
                    curve: Motion.smooth,
                    height:
                        HomeShell.bottomInsetOf(context) +
                        (selecting ? HomeShell.selectionInsetOf(context) : 0),
                  ),
                ),
              ],
            )),
            if (snapshot.inRoom)
              Positioned(
                right: 16,
                top: ScrollEdge.topOf(context) + 18,
                child: SelectionFade(
                  on: selecting,
                  picking: false,
                  child: _RoomActionsPill(controller: controller),
                ),
              ),
            Positioned(
              left: 16,
              right: 16,
              top: ScrollEdge.topOf(context) + 18,
              child: SelectionFade(
                on: selecting,
                child: SelectionBar(selection, floating: true),
              ),
            ),
          ],
        ),
      );
      },
    );
  }

  List<Widget> _queueSlivers(
    BuildContext context,
    RoomController controller,
    RoomSnapshot snapshot,
  ) {
    final selecting = _selection.on;
    final current = snapshot.current;
    final played = snapshot.queue.take(snapshot.myIndex).toList();
    final upNext = snapshot.upNext;
    return [
      if (current != null) ...[
        if (!snapshot.inRoom) _SectionTitle(S.nowPlaying),
        SliverToBoxAdapter(
          child: _swipeToRemove(
            controller,
            current,
            snapshot.inRoom
                ? _HidesMiniPlayer(
                    child: ListWidth(
                      roomy: true,
                      child: _NowCard(
                        controller: controller,
                        entry: current,
                        addedBy: _adder(snapshot, current),
                      ),
                    ),
                  )
                : ListenableBuilder(
                    listenable: controller.playState,
                    builder: (context, _) => ListWidth(
                      roomy: true,
                      child: TrackTile(
                        track: current,
                        selection: _selection,
                        subtitle: _byline(current),
                        badge: adderBadge(snapshot, current),
                        highlight: true,
                        leadingOverlay: Equalizer(
                          active: controller.isPlaying,
                          color: Colors.white,
                        ),
                        onTap: () => controller.jump(current),
                      ),
                    ),
                  ),
          ),
        ),
      ],
      if (upNext.isNotEmpty) ...[
        _SectionTitle(
          S.upNext,
          action: SelectionDim(on: selecting, child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  controller.shuffle();
                },
                tooltip: S.shuffle,
                icon: Icon(
                  CupertinoIcons.shuffle,
                  color: context.palette.primary,
                ),
              ),
              IconButton(
                key: const ValueKey('queue-select'),
                onPressed: _selection.start,
                tooltip: S.selectSongs,
                icon: Icon(
                  CupertinoIcons.checkmark_circle,
                  color: context.palette.primary,
                ),
              ),
              _ClearButton(controller: controller),
            ],
          )),
        ),
        SliverReorderableList(
          itemCount: upNext.length,
          onReorderItem: (from, to) =>
              controller.move(upNext[from], snapshot.myIndex + 1 + to),
          proxyDecorator: QueueHandle.lifted,
          itemBuilder: (context, i) {
            final entry = upNext[i];
            return Dismissible(
              key: ValueKey(entry.id),
              direction: selecting ? DismissDirection.none : DismissDirection.endToStart,
              background: const DeleteBackground(),
              onDismissed: (_) {
                HapticFeedback.lightImpact();
                controller.remove(entry);
              },
              child: ReorderableDelayedDragStartListener(
                index: i,
                enabled: !selecting,
                child: Appear(
                  animate: !_known.contains(entry.id),
                  child: ListWidth(
                    roomy: true,
                    child: TrackTile(
                      track: entry,
                      selection: _selection,
                      subtitle: _byline(entry),
                      badge: adderBadge(snapshot, entry),
                      onTap: () => controller.jump(entry),
                      trailing: QueueHandle(index: i),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
      if (snapshot.autoUpNext.isNotEmpty) ...[
        _SectionTitle(S.autoplay, icon: CupertinoIcons.sparkles),
        QueuedAutoplay(
          controller: controller,
          entries: snapshot.autoUpNext,
          selection: _selection,
          row: (build) => ListWidth(roomy: true, child: build(true)),
        ),
      ],
      if (played.isNotEmpty) ...[
        _SectionTitle(S.played),
        SliverList.builder(
          itemCount: played.length,
          itemBuilder: (context, i) {
            final entry = played[played.length - 1 - i];
            return _swipeToRemove(
              controller,
              entry,
              ListWidth(
                roomy: true,
                child: TrackTile(
                  track: entry,
                  selection: _selection,
                  subtitle: _byline(entry),
                  badge: adderBadge(snapshot, entry),
                  dimmed: true,
                  // Tap to hear it again
                  onTap: () => controller.jump(entry),
                ),
              ),
            );
          },
        ),
      ],
    ];
  }

  /// Swipe a row to the left to take the song off the queue.
  Widget _swipeToRemove(
    RoomController controller,
    QueueEntry entry,
    Widget child,
  ) => Dismissible(
    key: ValueKey(entry.id),
    direction: _selection.on ? DismissDirection.none : DismissDirection.endToStart,
    background: const DeleteBackground(),
    onDismissed: (_) {
      HapticFeedback.lightImpact();
      controller.remove(entry);
    },
    child: child,
  );

  /// The artist, whole: who added the song is the small picture on its cover.
  String _byline(QueueEntry entry) => entry.artist;

  /// The name of whoever added the song, for the line under it: null for a song autoplay lined up, or one whose person has
  /// left.
  String? _adder(RoomSnapshot snapshot, QueueEntry entry) {
    if (entry.auto) return null;
    final member = snapshot.members
        .where((m) => m.id == entry.addedBy)
        .firstOrNull;
    if (member == null) return null;
    return member.id == snapshot.you ? S.you : member.name;
  }
}

/// What the page is called: the room's name, or the tab's outside one.
String _titleOf(RoomSnapshot snapshot) =>
    snapshot.inRoom ? snapshot.name ?? S.tabRoom : S.tabListen;

class _Header extends StatelessWidget {
  const _Header({required this.snapshot, required this.selecting});

  final RoomSnapshot snapshot;

  /// The top of the page is the way out of picking songs, and what they come to.
  final bool selecting;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
          child: SelectionFade(on: selecting, picking: false, glass: false, keep: true, child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  _titleOf(snapshot),
                  style: theme.headlineLarge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (snapshot.inRoom)
                // Room for the stationary floating Liquid Glass action pill at top right
                const SizedBox(width: 144, height: 48)
              else
                const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: _RoomButton(),
                ),
            ],
          )),
        ),
        if (snapshot.inRoom) _People(snapshot: snapshot),
      ],
    );
  }
}

/// Stationary floating Liquid Glass pill at top right of an active Room (Share, Chat, More) with clean uniform
/// monochrome icons matching iOS 26 toolbars.
class _RoomActionsPill extends StatelessWidget {
  const _RoomActionsPill({required this.controller});

  final RoomController controller;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final flat = IconButton.styleFrom(
      fixedSize: const Size(44, 48),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      foregroundColor: p.text,
      backgroundColor: Colors.transparent,
      splashFactory: NoSplash.splashFactory,
    );
    return Glass(
      alone: true,
      live: true,
      squish: true,
      pinned: true,
      borderRadius: BorderRadius.circular(24),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            style: flat,
            onPressed: () => showRoomSheet(context),
            tooltip: S.invite,
            icon: Icon(CupertinoIcons.share, size: 21, color: p.text),
          ),
          ChatButton(
            controller: controller,
            filled: true,
            size: 21,
            color: p.text,
            style: flat,
          ),
          IconButton(
            style: flat,
            onPressed: () => showRoomSheet(context, settings: true),
            tooltip: S.roomSettings,
            icon: Icon(CupertinoIcons.ellipsis, size: 21, color: p.text),
          ),
        ],
      ),
    );
  }
}

/// Who is in the room, as a row of large faces with a dot for what each is doing; a touch opens the list of members, and
/// the last one is the way to invite someone. With more than six the faces are smaller.
class _People extends StatefulWidget {
  const _People({required this.snapshot});

  final RoomSnapshot snapshot;

  @override
  State<_People> createState() => _PeopleState();
}

class _PeopleState extends State<_People> {
  /// Who was here when the page was drawn, and since: only somebody who comes after pops in.
  late final _known = {for (final m in widget.snapshot.members) m.id};

  RoomSnapshot get snapshot => widget.snapshot;

  @override
  Widget build(BuildContext context) {
    final fresh = {
      for (final m in snapshot.members)
        if (!_known.contains(m.id)) m.id,
    };
    // Remember them once this frame is done, so that the pop is played once
    WidgetsBinding.instance.addPostFrameCallback((_) => _known.addAll(fresh));
    final p = context.palette;
    final size = snapshot.members.length > 6 ? 44.0 : 54.0;
    // You first, then the rest as the room lists them
    final members = [
      ...snapshot.members.where((m) => m.id == snapshot.you),
      ...snapshot.members.where((m) => m.id != snapshot.you),
    ];
    return SizedBox(
      height: size + 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        children: [
          for (final member in members)
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Pop(
                key: ValueKey('pop-${member.id}'),
                animate: fresh.contains(member.id),
                child: _Person(
                  member: member,
                  size: size,
                  isYou: member.id == snapshot.you,
                  loading: snapshot.phase == 'preparing' && !member.ready,
                ),
              ),
            ),
          Semantics(
            button: true,
            label: S.invite,
            excludeSemantics: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(size),
              onTap: () => showRoomSheet(context),
              child: SizedBox(
                width: size + 8,
                child: Column(
                  children: [
                    Container(
                      width: size,
                      height: size,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: p.veil,
                        border: Border.all(color: p.outline),
                      ),
                      child: Icon(CupertinoIcons.add, color: p.primary),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      S.inviteShort,
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: p.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Person extends StatelessWidget {
  const _Person({
    required this.member,
    required this.size,
    required this.isYou,
    required this.loading,
  });

  final Member member;
  final double size;
  final bool isYou;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (status, color) = memberStatus(p, member, loading);
    final name = isYou ? S.you : member.name;
    return Semantics(
      button: true,
      label: '$name, $status',
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('person-${member.id}'),
        borderRadius: BorderRadius.circular(size),
        onTap: () => showMembersSheet(context),
        child: SizedBox(
          width: size + 8,
          child: Column(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Opacity(
                    opacity: member.away ? 0.4 : 1,
                    child: MemberAvatar(member: member, size: size, ring: true),
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      width: 13,
                      height: 13,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: Border.all(color: p.base, width: 2),
                      ),
                    ),
                  ),
                  if (member.owner)
                    Positioned(
                      top: -6,
                      left: 0,
                      right: 0,
                      child: Icon(
                        Icons.workspace_premium_rounded,
                        size: 16,
                        color: p.primary,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: member.away ? p.textTertiary : p.text),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The song the room is on, large enough to see from a distance: its cover, who added it, whether this device is in step
/// with the room, and a button to play or pause.
class _NowCard extends StatelessWidget {
  const _NowCard({
    required this.controller,
    required this.entry,
    required this.addedBy,
  });

  final RoomController controller;
  final QueueEntry entry;
  final String? addedBy;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
      child: Glass(
        alone: true,
        borderRadius: BorderRadius.circular(SapocheTheme.cardRadius),
        child: InkWell(
          key: const ValueKey('room-now-card'),
          borderRadius: BorderRadius.circular(SapocheTheme.cardRadius),
          // The play button and the sync chip are inside the card: with a focus of its own the card would be nearer to
          // every arrow than they are. The remote's place for opening the player is the song, below
          canRequestFocus: false,
          // Nor for a screen reader, which has the song with its name
          excludeFromSemantics: true,
          onTap: PlayerSheetScope.of(context).open,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(SapocheTheme.cardRadius),
              border: Border.all(color: p.outlineSoft),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: FocusTap(
                        onTap: PlayerSheetScope.of(context).open,
                        child: Row(
                          children: [
                            // A video's picture cropped square and without its black bars
                            Artwork(
                              url: entry.thumb == null
                                  ? null
                                  : barlessThumbnail(entry.thumb!),
                              size: 64,
                              radius: 12,
                              wide: true,
                              crossfade: true,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              // The words of the next song fade in over the last one's
                              child: AnimatedSwitcher(
                                duration: Motion.of(context, Motion.medium),
                                layoutBuilder: (shown, leaving) => Stack(
                                  alignment: Alignment.topLeft,
                                  children: [...leaving, ?shown],
                                ),
                                child: Column(
                                  key: ValueKey(entry.id),
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      entry.title,
                                      style: theme.titleMedium,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 2),
                                    // Who added it gives way before the artist is cut
                                    MetaLine(
                                      text: entry.artist,
                                      meta: addedBy == null
                                          ? null
                                          : S.addedBy(addedBy!),
                                      style: theme.bodySmall?.copyWith(
                                        color: p.textSecondary,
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
                    // In a wide window the player bar under the pages has the same button, so the card is only the song
                    if (!HomeShell.hasPlayerBarOf(context)) ...[
                      const SizedBox(width: 8),
                      ListenableBuilder(
                        listenable: controller.playState,
                        builder: (context, _) => PlayPauseButton(
                          playing: controller.isPlaying,
                          starting: controller.isStarting,
                          onPressed: controller.togglePlay,
                          size: 44,
                        ),
                      ),
                    ],
                  ],
                ),
                // Under it all, with the whole width of the card to say how this device is in step with the room
                Align(
                  alignment: Alignment.centerLeft,
                  child: ListenableBuilder(
                    listenable: controller.player,
                    builder: (context, _) => SyncChip(
                      controller: controller,
                      margin: const EdgeInsets.only(top: 10),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tells the bars, while [child] is in view on the page that is showing, that it already shows the song and its
/// button: the mini player gives way, and comes back as the card scrolls off.
class _HidesMiniPlayer extends StatefulWidget {
  const _HidesMiniPlayer({required this.child});

  final Widget child;

  @override
  State<_HidesMiniPlayer> createState() => _HidesMiniPlayerState();
}

class _HidesMiniPlayerState extends State<_HidesMiniPlayer> {
  PlayerSheetController? _sheet;

  /// What the last build wanted, which the sheet is told once the frame is done: several builds in one frame, or one
  /// that comes before a callback has run, leave the last word to the last of them.
  bool _wanted = false;
  bool _told = false;

  void _set(bool value) {
    _wanted = value;
    if (_told) return;
    _told = true;
    // After this frame: the bars are being built in it
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _told = false;
      _sheet?.hideMini(this, mounted && _wanted);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sheet = PlayerSheetScope.of(context);
  }

  @override
  void dispose() {
    _set(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OnScreen(
    builder: (context, visible) {
      // A tab that is not showing, or a page opened over this one, leaves the mini player as it is
      _set(
        visible &&
            TickerMode.valuesOf(context).enabled &&
            (ModalRoute.of(context)?.isCurrent ?? true),
      );
      return widget.child;
    },
  );
}

/// What the page of a room with nothing queued is: one card, as wide as a phone's even on a wide page. Alone in it, the
/// invitation comes first, as what the page is for is a friend; under it, always, a line and a button to put songs in.
class _EmptyRoom extends StatelessWidget {
  const _EmptyRoom({
    required this.controller,
    required this.onAddSongs,
    required this.alone,
  });

  final RoomController controller;
  final VoidCallback onAddSongs;
  final bool alone;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final code = controller.snapshot.room ?? '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Glass(
            alone: true,
            borderRadius: BorderRadius.circular(SapocheTheme.cardRadius),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  if (alone) ...[
                    KeyedSubtree(
                      key: const ValueKey('room-alone'),
                      child: Column(
                        children: [
                          Text(S.listeningAlone, style: theme.titleLarge),
                          const SizedBox(height: 4),
                          Text(
                            S.listeningAloneBody,
                            textAlign: TextAlign.center,
                            style: theme.bodyMedium?.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 14),
                          QrCodeView(
                            data: controller.inviteLink(code),
                            size: 120,
                          ),
                          const SizedBox(height: 14),
                          FilledButton.icon(
                            onPressed: controller.shareInvite,
                            icon: const Icon(CupertinoIcons.share, size: 18),
                            label: Text(S.invite),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: const Divider(height: 1),
                    ),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          S.emptyQueueTitle,
                          style: theme.titleMedium,
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        onPressed: onAddSongs,
                        child: Text(S.addSongs),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The way into a room, shown while this device is on its own.
class _RoomButton extends StatelessWidget {
  const _RoomButton();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // The pill is drawn as high as its words; a touch answers in the 48 round it
    return TouchBox(
      onTap: () => showRoomSheet(context),
      child: Glass(
        alone: true,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          excludeFromSemantics: true,
          onTap: () => showRoomSheet(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  CupertinoIcons.person_3_fill,
                  size: 18,
                  color: p.onPrimaryContainer,
                ),
                const SizedBox(width: 8),
                Text(
                  S.tabRoom,
                  style: Theme.of(context).textTheme.labelLarge
                      ?.copyWith(color: p.onPrimaryContainer),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The owner has limited guests to adding songs, and this device is a guest.
class _GuestsAddOnlyBanner extends StatelessWidget {
  const _GuestsAddOnlyBanner();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: Glass(
        alone: true,
        borderRadius: BorderRadius.circular(SapocheTheme.cardRadius),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(
            children: [
              Icon(
                CupertinoIcons.lock,
                size: 18,
                color: p.onPrimaryContainer,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  S.guestsAddOnlyBanner,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: p.onPrimaryContainer),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The queue played to its end: the songs are still here, with a way to hear them again.
class _FinishedBanner extends StatelessWidget {
  const _FinishedBanner({required this.controller});

  final RoomController controller;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: Glass(
        alone: true,
        borderRadius: BorderRadius.circular(SapocheTheme.cardRadius),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  S.queueFinished,
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(color: p.onPrimaryContainer),
                ),
              ),
              IconButton(
                onPressed: controller.shuffle,
                tooltip: S.shuffle,
                icon: Icon(CupertinoIcons.shuffle, color: p.onPrimaryContainer),
              ),
              FilledButton(
                onPressed: controller.togglePlay,
                style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                child: Text(S.playAgain),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shown while this device listens on its own, with the way back to the room.
class _SoloBanner extends StatelessWidget {
  const _SoloBanner({required this.controller});

  final RoomController controller;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: Glass(
        alone: true,
        borderRadius: BorderRadius.circular(SapocheTheme.cardRadius),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
          child: Row(
            children: [
              Icon(
                CupertinoIcons.headphones,
                size: 18,
                color: p.onPrimaryContainer,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  S.soloBanner,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: p.onPrimaryContainer),
                ),
              ),
              TextButton(
                onPressed: () => controller.setSolo(false),
                child: Text(S.rejoin),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {this.action, this.icon});

  final String text;
  final Widget? action;

  /// Before the title; the autoplay's is the sparkle its badge on a cover has.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: ListWidth(
        roomy: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 12, 6),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 20, color: context.palette.primary),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  text,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              ?action,
            ],
          ),
        ),
      ),
    );
  }
}

class _ClearButton extends StatelessWidget {
  const _ClearButton({required this.controller});

  final RoomController controller;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: () async {
        final confirmed = await showGlassDialog<bool>(
          context: context,
          builder: (context) => GlassAlertDialog(
            title: Text(S.clearQueue),
            content: Text(S.clearQueueQuestion),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(S.cancel),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(
                  S.clear,
                  style: TextStyle(color: context.palette.error),
                ),
              ),
            ],
          ),
        );
        if (confirmed == true) controller.clearQueue();
      },
      child: Text(S.clear),
    );
  }
}

class _EmptyQueue extends StatelessWidget {
  const _EmptyQueue({required this.onAddSongs, required this.body});

  final VoidCallback onAddSongs;
  final String body;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(36, 0, 36, HomeShell.bottomInsetOf(context)),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              color: p.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(CupertinoIcons.list_bullet, size: 42, color: p.primary),
          ),
          const SizedBox(height: 22),
          Text(S.emptyQueueTitle, style: theme.titleLarge),
          const SizedBox(height: 8),
          Text(
            body,
            textAlign: TextAlign.center,
            style: theme.bodyMedium?.copyWith(color: p.textSecondary),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: onAddSongs,
            icon: const Icon(CupertinoIcons.add),
            label: Text(S.addSongs),
          ),
        ],
      ),
    );
  }
}
