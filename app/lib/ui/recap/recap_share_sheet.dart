import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../data/app_log.dart';
import '../../data/chat_media.dart';
import '../../data/photo_save.dart';
import '../../data/recap/recap_report.dart';
import '../../data/recap/recap_share.dart';
import '../../data/recap/recap_story.dart';
import '../../data/recap/story_controller.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import '../image_share.dart';
import '../scope.dart';
import '../widgets/cover_scope.dart';
import '../widgets/motion.dart';
import 'recap_share_cards.dart';
import 'share_covers.dart';

/// Opens the sheet that makes pictures of the Recap of [report] to share, on [kind] when it is given. From the Story, [card] is
/// the card on show, which can be shared as it is.
Future<void> showRecapShare(
  BuildContext context, {
  required RecapReport report,
  ShareKind? kind,
  StoryCard? card,
  RecapStoryController? story,
}) => showModalBottomSheet<void>(
  useRootNavigator: true,
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  sheetAnimationStyle: Motion.sheet(context),
  builder: (_) =>
      RecapShareSheet(report: report, kind: kind, card: card, story: story),
);

/// Makes the picture, shows it as it will be, and hands it on: to the share sheet of the phone, to its photos, or to the room.
class RecapShareSheet extends StatefulWidget {
  const RecapShareSheet({
    super.key,
    required this.report,
    this.kind,
    this.card,
    this.story,
  });

  final RecapReport report;
  final ShareKind? kind;
  final StoryCard? card;
  final RecapStoryController? story;

  @override
  State<RecapShareSheet> createState() => _RecapShareSheetState();
}

class _RecapShareSheetState extends State<RecapShareSheet> {
  late final List<ShareKind> _kinds = [
    if (widget.card != null &&
        widget.story != null &&
        shareKindForCard(widget.card!) == ShareKind.card)
      ShareKind.card,
    ...shareKindsOf(widget.report),
  ];
  late ShareKind _kind = _kinds.contains(widget.kind)
      ? widget.kind!
      : _kinds.first;
  final ShareCovers _covers = ShareCovers();
  final _boundary = GlobalKey();
  ShareShape _shape = ShareShape.story;
  int _artist = 0;

  /// The picture of the quiz on show: 0 the question, 1 the answer. Both are made when the quiz is shared.
  int _part = 0;
  bool _nameOn = true;
  bool _othersOn = false;
  bool _ready = false;
  bool _working = false;
  String? _status;
  bool _missing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final urls = shareCoverUrls(widget.report, card: widget.card);
    await _covers.load(urls);
    if (!mounted) return;
    setState(() {
      _ready = true;
      _missing = urls.isNotEmpty && _covers.length < urls.length;
    });
  }

  @override
  void dispose() {
    _covers.dispose();
    super.dispose();
  }

  String? get _name {
    final name = AppScope.roomOf(context).profile.name?.trim();
    return name == null || name.isEmpty ? null : name;
  }

  ShareOptions get _options => ShareOptions(
    shape: _kind == ShareKind.card ? ShareShape.story : _shape,
    artist: _artist,
    name: _nameOn ? _name : null,
    others: _othersOn,
  );

  int? get _year => RecapStory.yearOf(widget.report.range);

  /// The pictures as they are on show now, made [ShareShape.pixelRatio] times larger than they are laid out. The two of a quiz
  /// are shown one after the other, each for the frame it is taken in, and the one that was on show is put back.
  Future<List<ShareImage>> _render() async {
    final parts = _kind == ShareKind.quiz ? const [0, 1] : const [0];
    final shown = _part;
    final images = <ShareImage>[];
    try {
      for (final part in parts) {
        if (_part != part) {
          setState(() => _part = part);
          await WidgetsBinding.instance.endOfFrame;
        }
        final boundary =
            _boundary.currentContext?.findRenderObject()
                as RenderRepaintBoundary?;
        if (boundary == null) throw StateError('the picture is not on screen');
        final image = await boundary.toImage(pixelRatio: ShareShape.pixelRatio);
        try {
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          if (data == null) throw StateError('the picture has no bytes');
          final name = shareFileName(
            _kind,
            _options.shape,
            year: _year,
            part: _kind == ShareKind.quiz
                ? (part == 0 ? 'question' : 'answer')
                : '',
          );
          images.add(ShareImage('$name.png', data.buffer.asUint8List()));
        } finally {
          image.dispose();
        }
      }
    } finally {
      if (mounted && _part != shown) setState(() => _part = shown);
    }
    return images;
  }

  /// Makes the pictures and does [action] with them, telling how it went under the buttons. Never leaves the buttons stuck.
  Future<void> _do(
    String action,
    Future<String?> Function(List<ShareImage> images) body,
  ) async {
    if (_working) return;
    setState(() {
      _working = true;
      _status = null;
    });
    String? status;
    try {
      final images = await _render();
      status = await body(images);
      AppLog.k(
        'recap',
        'share kind=${_kind.name} shape=${_options.shape.name} action=$action files=${images.length}',
      );
    } on Object catch (e) {
      AppLog.w('recap', 'share failed action=$action reason=${e.runtimeType}');
      status = S.shareFailed;
    }
    if (!mounted) return;
    setState(() {
      _working = false;
      _status = status;
    });
  }

  Future<void> _share() => _do('share', (images) async {
    final sharer = AppScope.of(context).imageSharer;
    return await sharer(images) ? null : S.shareFailed;
  });

  Future<void> _save() => _do('save', (images) async {
    final save = AppScope.of(context).photoSaver;
    var saved = 0;
    var denied = false;
    for (final image in images) {
      final result = await save(
        image.bytes,
        image.name.replaceFirst(RegExp(r'\.png$'), ''),
        'image/png',
      );
      if (result == PhotoSaveResult.saved) saved++;
      if (result == PhotoSaveResult.denied) {
        denied = true;
        break;
      }
    }
    if (denied) return S.photoSaveDenied;
    return saved == 0 ? S.photoSaveFailed : S.photosSaved(saved);
  });

  Future<void> _send() => _do('room', (images) async {
    final room = AppScope.roomOf(context);
    final made = await ChatMedia.prepare([
      for (final image in images) PickedPhoto(image.bytes, image.name),
    ]);
    if (made.photos.isEmpty) return S.shareSendFailed;
    await room.sendAlbum(made.photos);
    return S.shareSent;
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final room = AppScope.roomOf(context);
    final canSend = room.snapshot.inRoom && room.hasChat;
    final shapes = _kind == ShareKind.card
        ? const [ShareShape.story]
        : ShareShape.values;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(S.shareTitle, style: theme.headlineSmall),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final kind in _kinds)
                      ChoiceChip(
                        key: ValueKey('share-kind-${kind.name}'),
                        label: Text(shareKindName(kind)),
                        materialTapTargetSize: MaterialTapTargetSize.padded,
                        selected: kind == _kind,
                        onSelected: (_) => setState(() {
                          _kind = kind;
                          _status = null;
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                _preview(context),
                if (_missing) ...[
                  const SizedBox(height: 8),
                  Text(
                    S.shareNoCovers,
                    style: theme.bodySmall?.copyWith(
                      color: context.palette.textSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                if (shapes.length > 1)
                  SegmentedButton<ShareShape>(
                    key: const ValueKey('share-shape'),
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: ShareShape.story,
                        label: Text(S.shareShapeStory),
                      ),
                      ButtonSegment(
                        value: ShareShape.square,
                        label: Text(S.shareShapeSquare),
                      ),
                    ],
                    selected: {_shape},
                    onSelectionChanged: (s) => setState(() => _shape = s.first),
                  ),
                if (_kind == ShareKind.quiz) ...[
                  const SizedBox(height: 8),
                  SegmentedButton<int>(
                    key: const ValueKey('share-part'),
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: 0, label: Text(S.shareQuizQuestion)),
                      ButtonSegment(value: 1, label: Text(S.shareQuizAnswer)),
                    ],
                    selected: {_part},
                    onSelectionChanged: (s) => setState(() => _part = s.first),
                  ),
                ],
                if (_kind == ShareKind.artist &&
                    widget.report.topArtists.length > 1) ...[
                  const SizedBox(height: 8),
                  SegmentedButton<int>(
                    key: const ValueKey('share-artist'),
                    showSelectedIcon: false,
                    segments: [
                      for (
                        var i = 0;
                        i < widget.report.topArtists.length.clamp(1, 5);
                        i++
                      )
                        ButtonSegment(value: i, label: Text('#${i + 1}')),
                    ],
                    selected: {_artist},
                    onSelectionChanged: (s) =>
                        setState(() => _artist = s.first),
                  ),
                ],
                if (_kind == ShareKind.card && widget.card is StoryTogether)
                  SwitchListTile(
                    key: const ValueKey('share-others'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(S.shareOthers),
                    value: _othersOn,
                    onChanged: (on) => setState(() => _othersOn = on),
                  ),
                if (_name != null)
                  SwitchListTile(
                    key: const ValueKey('share-name'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(S.shareName),
                    value: _nameOn,
                    onChanged: (on) => setState(() => _nameOn = on),
                  ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      key: const ValueKey('share-do'),
                      onPressed: _ready && !_working ? _share : null,
                      icon: const Icon(Icons.ios_share_rounded),
                      label: Text(S.shareAction),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('share-save'),
                      onPressed: _ready && !_working ? _save : null,
                      icon: Icon(
                        kIsWeb
                            ? Icons.download_rounded
                            : Icons.download_for_offline_rounded,
                      ),
                      label: Text(
                        kIsWeb ? S.shareSaveDownload : S.shareSaveGallery,
                      ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                    ),
                    if (canSend)
                      OutlinedButton.icon(
                        key: const ValueKey('share-room'),
                        onPressed: _ready && !_working ? _send : null,
                        icon: const Icon(Icons.forum_rounded),
                        label: Text(S.shareSendRoom),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                      ),
                  ],
                ),
                // Its room is kept whether it says anything or not, so that the sheet does not jump when it does
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 40),
                    child: Semantics(
                      liveRegion: true,
                      child: _working || _status != null
                          ? Text(
                              _working ? S.shareMaking : _status!,
                              key: const ValueKey('share-status'),
                              style: theme.bodyMedium?.copyWith(
                                color: context.palette.textSecondary,
                              ),
                            )
                          : const SizedBox.shrink(),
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

  Widget _preview(BuildContext context) {
    final height = (MediaQuery.sizeOf(context).height * 0.42).clamp(
      200.0,
      460.0,
    );
    if (!_ready) {
      return SizedBox(
        height: height,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(strokeWidth: 2),
              const SizedBox(height: 12),
              Text(S.shareMaking),
            ],
          ),
        ),
      );
    }
    final options = _options;
    return Semantics(
      container: true,
      image: true,
      label: S.sharePreview(shareKindName(_kind)),
      child: ExcludeSemantics(
        child: SizedBox(
          height: height,
          child: FittedBox(
            fit: BoxFit.contain,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                key: const ValueKey('share-preview'),
                width: options.shape.width,
                height: options.shape.height,
                child: CoverScope(
                  covers: _covers,
                  child: RepaintBoundary(
                    key: _boundary,
                    child: ShareCanvas(
                      kind: _kind,
                      report: widget.report,
                      options: options,
                      part: _part,
                      card: widget.card,
                      story: widget.story,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
