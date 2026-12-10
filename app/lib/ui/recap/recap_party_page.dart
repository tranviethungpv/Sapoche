import '../widgets/glass.dart';
import '../widgets/liquid/glass_snack_bar.dart';

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;

import '../../data/app_log.dart';
import '../../data/chat_extra.dart';
import '../../data/recap/recap_controller.dart';
import '../../data/recap/recap_party.dart';
import '../../data/recap/recap_report.dart';
import '../../data/room_controller.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import '../home_shell.dart';
import '../scope.dart';
import '../widgets/ambient_backdrop.dart';
import '../widgets/avatars.dart';
import '../widgets/chat_song_card.dart';
import '../widgets/focus_nav.dart';
import '../widgets/page_width.dart';
import '../widgets/play_row.dart' show RoundBackButton;

/// The year a Recap put into a room is about: this year, and the year before in the first half of January (the Recap of the
/// year that has just ended is still the news).
int recapPartyYear(DateTime now) => now.month == 1 && now.day <= 15 ? now.year - 1 : now.year;

/// Puts the Recap of [year] in the room's chat as a card, for the friends to be set beside. With no [report] it is worked out
/// here. Gives false (and says why on screen) when it could not be sent.
Future<bool> contributeRecap(BuildContext context, {required int year, RecapReport? report}) async {
  final app = AppScope.of(context);
  final room = AppScope.roomOf(context);
  final messenger = ScaffoldMessenger.of(context);
  void say(String text) => messenger
    ..removeCurrentSnackBar()
    ..showSnackBar(GlassSnackBar(content: Text(text)));
  if (!room.snapshot.inRoom || !room.hasChat) {
    say(S.recapPartyNoRoom);
    return false;
  }
  var made = report;
  if (made == null) {
    final controller = RecapController(
      read: app.library.recapRows,
      blocked: () => app.library.blocked,
      period: RecapPeriod.custom,
      range: RecapRange.year(year),
    );
    await controller.load();
    made = controller.report;
    controller.dispose();
  }
  if (made == null || !made.enough) {
    say(S.recapBelowBar);
    return false;
  }
  final card = RecapParty.cardOf(made, year);
  final name = room.profile.name?.trim() ?? '';
  await room.sendChat(card.standIn(name.isEmpty ? S.someone : name), extra: card.toJson());
  AppLog.k('recap', 'party card put in the room: year=$year artists=${card.top.length}');
  say(S.recapPartyAdded);
  return true;
}

/// Opens the Recap of the whole room: in the tab that is showing, or, from the chat (which is a sheet over everything), over
/// the whole app.
Future<void> openRecapParty(BuildContext context, {bool fromChat = false}) {
  final route = MaterialPageRoute<void>(builder: (_) => const RecapPartyScreen());
  return fromChat ? Navigator.of(context, rootNavigator: true).push(route) : TabNavigation.push(context, route);
}

/// A card in the chat: the Recap of a friend in a few lines; a touch opens the room's.
class RecapCardBubble extends StatelessWidget {
  const RecapCardBubble({super.key, required this.card, required this.name, required this.onOpen});

  final RecapCardExtra card;
  final String name;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final width = math.min(ChatSongCard.maxWidth + 40, MediaQuery.sizeOf(context).width * 0.72);
    final names = card.top.take(3).map((a) => a.name).join(' · ');
    // The words of the card go to the message that holds it (whose touch shows the time and whose long touch is the menu); the way
    // to open the Recap of the room is an action of that same node, for a reader of the screen
    return SizedBox(
      width: width,
      child: Semantics(
        label: '${S.recapPartyTitle(card.year)}, ${S.recapCardLine(card.minutes * 60000, card.artistCount)}, $names',
        customSemanticsActions: {CustomSemanticsAction(label: S.recapPartyOpen): onOpen},
        excludeSemantics: true,
        child: FocusTap(
          key: const ValueKey('recap-card'),
          behavior: HitTestBehavior.opaque,
          onTap: onOpen,
          child: Glass(
            alone: true,
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Icon(Icons.insights_rounded, size: 18, color: p.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          S.recapPartyTitle(card.year),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.labelLarge?.copyWith(
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    S.recapTime(card.minutes * 60000),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.titleLarge?.copyWith(color: p.text),
                  ),
                  if (names.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      names,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.bodyMedium?.copyWith(color: p.text),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    S.recapCardOpen,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.labelMedium?.copyWith(color: p.text),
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

/// The Recap of the room: the friends who put theirs in, set side by side.
class RecapPartyScreen extends StatefulWidget {
  const RecapPartyScreen({super.key});

  @override
  State<RecapPartyScreen> createState() => _RecapPartyScreenState();
}

class _RecapPartyScreenState extends State<RecapPartyScreen> {
  RoomController? _room;
  int _askedOlder = 0;
  bool _logged = false;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_room != null) return;
    _room = AppScope.roomOf(context)..chat.addListener(_older);
    _older();
  }

  @override
  void dispose() {
    _room?.chat.removeListener(_older);
    super.dispose();
  }

  /// Cards from before the chat that was handed over are asked for a few pages at a time, then the page leaves it.
  void _older() {
    final room = _room;
    if (room == null || _askedOlder >= 4 || !room.chatHasOlder.value) return;
    _askedOlder++;
    room.loadOlderChat().ignore();
  }

  Future<void> _add() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await contributeRecap(context, year: recapPartyYear(DateTime.now()));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final room = _room!;
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final year = recapPartyYear(DateTime.now());
    return AmbientBackdrop(
      child: Padding(
        padding: SideInset.paddingOf(context),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(clipBehavior: Clip.none, toolbarHeight: RoundBackButton.barHeight, leadingWidth: RoundBackButton.barWidth, leading: const RoundBackButton(), title: Text(S.recapParty)),
          body: SideInset(
            left: 0,
            child: PageWidth(
              child: ListenableBuilder(
                listenable: Listenable.merge([room, room.chat]),
                builder: (context, _) {
                  final party = RecapParty.from(room.chat.value, me: room.snapshot.you);
                  if (party != null && !_logged) {
                    _logged = true;
                    AppLog.k('recap', 'party opened: year=${party.year} members=${party.members.length}');
                  }
                  return ListView(
                    padding: EdgeInsets.only(bottom: HomeShell.bottomInsetOf(context) + 24),
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                        child: Text(S.recapPartyNote, style: theme.bodyMedium?.copyWith(color: p.text)),
                      ),
                      if (!room.snapshot.inRoom || !room.hasChat)
                        Padding(padding: const EdgeInsets.fromLTRB(20, 16, 20, 0), child: Text(S.recapPartyNoRoom, style: theme.bodyMedium?.copyWith(color: p.textSecondary)))
                      else
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FilledButton.tonalIcon(
                              key: const ValueKey('recap-party-add'),
                              onPressed: _busy ? null : _add,
                              icon: const Icon(Icons.add_chart_rounded),
                              label: Text(S.recapPartyAdd(year)),
                            ),
                          ),
                        ),
                      if (party == null)
                        Padding(padding: const EdgeInsets.fromLTRB(20, 24, 20, 0), child: Text(S.recapPartyEmpty, style: theme.bodyMedium?.copyWith(color: p.textSecondary)))
                      else
                        ..._party(context, room, party),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _party(BuildContext context, RoomController room, RecapParty party) {
    final theme = Theme.of(context).textTheme;
    final p = context.palette;
    Widget heading(String text, {String? hint}) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(header: true, child: Text(text, style: theme.titleLarge)),
          if (hint != null) Text(hint, style: theme.bodyMedium?.copyWith(color: p.textSecondary)),
        ],
      ),
    );
    final top = party.members.first.card.minutes;
    String nameOf(PartyMember m) => m.isMe ? S.recapPartyYou : (m.name.isEmpty ? S.someone : m.name);
    Widget person(PartyMember m, {required String detail, double? share, int? rank}) => _PersonRow(
      key: ValueKey('party-member-${m.id}'),
      name: nameOf(m),
      avatar: Avatar(name: m.name, size: 40, image: room.avatarOf(m.id)),
      detail: detail,
      share: share,
      rank: rank,
    );
    return [
      heading(S.recapPartyBoard, hint: '${party.year} · ${S.recapPartyMembers(party.members.length)}'),
      for (final (i, m) in party.members.indexed)
        person(m, rank: i + 1, share: top <= 0 ? 0 : m.card.minutes / top, detail: '${S.recapTime(m.card.minutes * 60000)} · ${m.card.top.take(2).map((a) => a.name).join(', ')}'),
      if (!party.comparable)
        Padding(padding: const EdgeInsets.fromLTRB(20, 24, 20, 0), child: Text(S.recapPartyNeedTwo, style: theme.bodyMedium?.copyWith(color: p.textSecondary)))
      else ...[
        if (party.explorer case final m?) ...[
          heading(S.recapPartyExplorer),
          person(m, detail: S.recapPartyExplorerWhy(m.card.newArtists ?? 0)),
        ],
        if (party.nightOwl case final m?) ...[
          heading(S.recapPartyNight),
          person(m, detail: S.recapPartyNightWhy(m.card.nightPercent)),
        ],
        if (party.shared.isNotEmpty) ...[
          heading(S.recapPartyShared),
          for (final a in party.shared) _TextRow(key: ValueKey('party-shared-${a.key}'), title: a.name, detail: '${S.recapPartySharedWho(a.members)} · ${S.recapTime(a.minutes * 60000)}'),
        ],
        if (party.closest case final pair?) ...[
          heading(S.recapPartyPair),
          _TextRow(key: const ValueKey('party-pair'), title: '${nameOf(pair.a)} + ${nameOf(pair.b)}', detail: S.recapPartyMatch(pair.percent)),
        ],
        heading(S.recapPartyTwin),
        if (!party.includesMe)
          Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Text(S.recapPartyJoin, style: theme.bodyMedium?.copyWith(color: p.textSecondary)))
        else if (party.twin case final twin?)
          _TextRow(key: const ValueKey('party-twin'), title: nameOf(twin.other(party.members.firstWhere((m) => m.isMe))!), detail: S.recapPartyMatch(twin.percent))
        else
          Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Text(S.recapPartyNeedTwo, style: theme.bodyMedium?.copyWith(color: p.textSecondary))),
      ],
      Padding(padding: const EdgeInsets.fromLTRB(20, 24, 20, 0), child: Text(S.recapPartyLocked, style: theme.bodySmall?.copyWith(color: p.text))),
    ];
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({super.key, required this.name, required this.avatar, required this.detail, this.share, this.rank});

  final String name;
  final Widget avatar;
  final String detail;

  /// How long next to the longest (0 to 1), drawn as a bar; none when null.
  final double? share;
  final int? rank;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      label: '${rank == null ? '' : '$rank. '}$name, $detail',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
          child: Row(
            children: [
              if (rank != null) SizedBox(width: 24, child: Text('$rank', style: theme.titleMedium?.copyWith(color: p.textSecondary))),
              avatar,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.titleSmall),
                    Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodySmall?.copyWith(color: p.textSecondary)),
                    if (share != null) ...[
                      const SizedBox(height: 4),
                      FractionallySizedBox(
                        widthFactor: share!.clamp(0.02, 1.0),
                        alignment: Alignment.centerLeft,
                        child: DecoratedBox(decoration: BoxDecoration(color: p.primary, borderRadius: BorderRadius.circular(3)), child: const SizedBox(height: 5)),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TextRow extends StatelessWidget {
  const _TextRow({super.key, required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      label: '$title, $detail',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.titleSmall),
              Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodySmall?.copyWith(color: p.textSecondary)),
            ],
          ),
        ),
      ),
    );
  }
}
