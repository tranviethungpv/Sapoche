import 'package:flutter/cupertino.dart' show CupertinoIcons;
import '../widgets/liquid/glass_chip.dart';
import '../widgets/liquid/glass_snack_bar.dart';

import 'package:flutter/material.dart';

import '../../data/recap/recap_controller.dart';
import '../../data/recap/recap_report.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import '../home_shell.dart';
import '../player/player_message.dart';
import '../scope.dart';
import '../widgets/ambient_backdrop.dart';
import '../widgets/page_width.dart';
import '../widgets/play_actions.dart';
import '../widgets/play_row.dart';
import '../widgets/track_columns.dart';
import '../widgets/track_tile.dart';
import 'recap_page.dart';
import '../widgets/spinner.dart';

/// Opens the Top 100 of the current year, the virtual playlist of the library: worked out afresh each time it opens.
Future<void> openRecapTop(BuildContext context) {
  final now = DateTime.now();
  ScaffoldMessenger.of(context).removeCurrentSnackBar();
  return TabNavigation.push(
    context,
    MaterialPageRoute<void>(builder: (_) => RecapTopScreen(period: RecapPeriod.year, label: '${now.year}')),
  );
}

/// The songs heard most over a time, up to 100, to play, shuffle or keep as a playlist.
class RecapTopScreen extends StatefulWidget {
  const RecapTopScreen({super.key, required this.period, this.range, required this.label});

  final RecapPeriod period;
  final RecapRange? range;

  /// What the time is called ("2026", "December 2026"): in the name of the playlist that is saved.
  final String label;

  @override
  State<RecapTopScreen> createState() => _RecapTopScreenState();
}

class _RecapTopScreenState extends State<RecapTopScreen> {
  RecapController? _controller;
  bool _byTime = false;
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null) return;
    final library = AppScope.of(context).library;
    _controller = RecapController(
      read: library.recapRows,
      blocked: () => library.blocked,
      period: widget.period,
      range: widget.range,
      info: library.recapInfo,
    )..load();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _save(List<RecapSong> songs) async {
    if (_saving) return;
    setState(() => _saving = true);
    final library = AppScope.of(context).library;
    final messenger = ScaffoldMessenger.of(context);
    final name = S.recapTopName(widget.label);
    final id = await library.createPlaylist(name, [for (final s in songs) s.track]);
    if (!mounted) return;
    setState(() => _saving = false);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        GlassSnackBar(
          content: Text(
            id == null ? S.recapSaveFailed : S.recapSavedCopy(name),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller!;
    final theme = Theme.of(context).textTheme;
    final title = widget.period == RecapPeriod.year ? S.recapTopTitle(int.tryParse(widget.label) ?? DateTime.now().year) : S.recapTopName(widget.label);
    return AmbientBackdrop(
      child: Padding(
        padding: SideInset.paddingOf(context),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(clipBehavior: Clip.none, toolbarHeight: RoundBackButton.barHeight, leadingWidth: RoundBackButton.barWidth, leading: const RoundBackButton(), title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis)),
          body: SideInset(
            left: 0,
            child: PageWidth(
              child: ListenableBuilder(
                listenable: controller,
                builder: (context, _) {
                  final report = controller.report;
                  if (controller.failed) {
                    return PlayerMessage(icon: CupertinoIcons.exclamationmark_circle, text: S.recapFailed, action: S.tryAgain, onAction: controller.load);
                  }
                  if (report == null) return const Center(child: Spinner());
                  final songs = _byTime ? report.topSongsByTime : report.topSongs;
                  if (songs.isEmpty) {
                    return PlayerMessage(
                      icon: Icons.insights_rounded,
                      text: S.recapEmptyBody,
                      action: S.recapEmptyAction,
                      onAction: () {
                        Navigator.of(context).popUntil((route) => route.isFirst);
                        TabNavigation.search();
                      },
                    );
                  }
                  final tracks = [for (final s in songs) s.track];
                  final wide = MediaQuery.sizeOf(context).width >= WidePage.least;
                  return TrackColumnsScope(
                    tracks: tracks,
                    contentMax: wide ? double.infinity : null,
                    child: ListView(
                      padding: EdgeInsets.only(bottom: HomeShell.bottomInsetOf(context) + 12),
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                          child: Text(S.songCount(songs.length), style: theme.bodyMedium?.copyWith(color: context.palette.textSecondary)),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                          child: PlayRow(
                            inline: wide,
                            onPlay: () => playRecapList(context, tracks, shuffle: false, label: title),
                            onShuffle: () => playRecapList(context, tracks, shuffle: true, label: title),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              GlassChip(key: const ValueKey('recap-by-plays'), label: Text(S.recapByPlays), selected: !_byTime, onSelected: (_) => setState(() => _byTime = false)),
                              GlassChip(key: const ValueKey('recap-by-time'), label: Text(S.recapByTime), selected: _byTime, onSelected: (_) => setState(() => _byTime = true)),
                              TextButton.icon(
                                key: const ValueKey('recap-save-copy'),
                                onPressed: _saving ? null : () => _save(songs),
                                icon: const Icon(CupertinoIcons.text_badge_plus),
                                label: Text(S.recapSaveCopy),
                              ),
                            ],
                          ),
                        ),
                        if (wide) RowLine.top(context),
                        for (final (i, song) in songs.indexed)
                          RowLine(
                            key: ValueKey('recap-top-${song.track.videoId}'),
                            on: wide,
                            child: TrackTile(
                              track: song.track,
                              subtitle: S.recapSongMeta(song.plays, song.ms),
                              leading: RankedCover(url: song.track.thumb, rank: i + 1),
                              onTap: () => playFrom(context, tracks, i, label: title),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
