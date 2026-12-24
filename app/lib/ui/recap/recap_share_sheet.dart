import 'package:flutter/cupertino.dart' show CupertinoIcons;
import '../widgets/liquid/glass_chip.dart';
import '../widgets/liquid/glass_surfaces.dart';
import '../widgets/liquid/glass_segmented.dart';
import '../widgets/liquid/glass_switch.dart';
import '../widgets/liquid/sheet_detents.dart' show SheetCard;

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart' show XFile;

import '../../data/app_log.dart';
import '../../data/backend.dart' show BackendException;
import '../../data/chat_media.dart';
import '../../data/photo_save.dart';
import '../../data/recap/recap_report.dart';
import '../../data/recap/recap_share.dart';
import '../../data/recap/recap_story.dart';
import '../../data/recap/story_controller.dart';
import '../../data/recap/story_music.dart';
import '../../data/room_controller.dart';
import '../../data/tv_mode.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import '../image_share.dart';
import '../scope.dart';
import '../widgets/cover_scope.dart';
import '../widgets/motion.dart';
import 'recap_share_cards.dart';
import 'share_covers.dart';
import '../widgets/spinner.dart';

/// Opens the sheet that makes pictures of the Recap of [report] to share, on [kind] when it is given. From the Story, [card] is
/// the card on show, which can be shared as it is.
Future<void> showRecapShare(
  BuildContext context, {
  required RecapReport report,
  ShareKind? kind,
  StoryCard? card,
  RecapStoryController? story,
}) => showGlassSheet<void>(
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
  late final RoomController _room = AppScope.roomOf(context);

  /// The pictures of the video, in order; empty when this report has too few to make one.
  late final List<VideoFrame> _plan = videoPlanOf(widget.report);

  /// The video is chosen in place of a picture, and whether the song of the year is to play under it.
  bool _video = false;
  bool _videoMusic = true;

  /// The video was made without the song it was asked to have.
  bool _noMusic = false;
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
    // A video being made is of no use to a sheet that is gone
    if (_working && _video) unawaited(_room.recapVideoCancel().catchError((Object _) {}));
    _covers.dispose();
    super.dispose();
  }

  /// A video can be offered: this device makes them, it is not a TV, and the report has enough pictures.
  bool get _canVideo => !Tv.on.value && _plan.isNotEmpty && _room.recapVideoSupported;

  /// Chooses the video, or goes back to the pictures. A video is made of tall pictures, the best artist among them.
  void _chooseVideo(bool on) => setState(() {
    _video = on;
    _status = null;
    if (on) {
      _shape = ShareShape.story;
      _artist = 0;
      _kind = _plan.first.kind;
      _part = _plan.first.part;
    }
  });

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
        final bytes = await _grab();
        {
          final name = shareFileName(
            _kind,
            _options.shape,
            year: _year,
            part: _kind == ShareKind.quiz
                ? (part == 0 ? 'question' : 'answer')
                : '',
          );
          images.add(ShareImage('$name.png', bytes));
        }
      }
    } finally {
      if (mounted && _part != shown) setState(() => _part = shown);
    }
    return images;
  }

  /// The picture on show now, as PNG bytes, [ShareShape.pixelRatio] times larger than it is laid out.
  Future<Uint8List> _grab() async {
    final boundary = _boundary.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) throw StateError('the picture is not on screen');
    final image = await boundary.toImage(pixelRatio: ShareShape.pixelRatio);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('the picture has no bytes');
      return data.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  /// The pictures of the plan one after the other, each for the frame it is taken in, made into a video; the picture that was on
  /// show is put back.
  Future<ShareImage> _renderVideo() async {
    final (kind, part) = (_kind, _part);
    final frames = <Uint8List>[];
    try {
      for (final frame in _plan) {
        if (_kind != frame.kind || _part != frame.part) {
          setState(() {
            _kind = frame.kind;
            _part = frame.part;
          });
          await WidgetsBinding.instance.endOfFrame;
        }
        frames.add(await _grab());
      }
    } finally {
      if (mounted) {
        setState(() {
          _kind = kind;
          _part = part;
        });
      }
    }
    final song = _videoMusic ? videoSongOf(widget.report) : null;
    final made = await _room.recapVideo(
      frames: frames,
      holdMs: videoHoldMs(frames.length),
      videoId: song?.videoId,
      startMs: song == null ? 0 : StoryMusic.startFor(song.durMs),
    );
    _noMusic = song != null && !made.music;
    final bytes = await XFile(made.path).readAsBytes();
    return ShareImage('${shareVideoFileName(year: _year)}.mp4', bytes, mime: 'video/mp4');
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
      _noMusic = false;
    });
    String? status;
    try {
      final images = _video ? [await _renderVideo()] : await _render();
      status = await body(images);
      if (_video && _noMusic) status = status == null ? S.shareVideoNoMusic : '$status ${S.shareVideoNoMusic}';
      AppLog.k(
        'recap',
        _video
            ? 'share kind=video frames=${_plan.length} music=${_videoMusic ? (_noMusic ? 'missing' : 'on') : 'off'} action=$action'
            : 'share kind=${_kind.name} shape=${_options.shape.name} action=$action files=${images.length}',
      );
    } on Object catch (e) {
      if (e is BackendException && e.code == 'video_cancelled') {
        // The person stopped it: nothing went wrong, and nothing is said
        AppLog.k('recap', 'share video cancelled by the person');
      } else {
        AppLog.w('recap', 'share failed action=$action reason=${e.runtimeType}');
        status = _video ? S.shareVideoFailed : S.shareFailed;
      }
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
        image.name.replaceFirst(RegExp(r'\.(png|mp4)$'), ''),
        image.mime,
      );
      if (result == PhotoSaveResult.saved) saved++;
      if (result == PhotoSaveResult.denied) {
        denied = true;
        break;
      }
    }
    if (denied) return S.photoSaveDenied;
    if (saved > 0 && images.first.mime.startsWith('video/')) return S.shareVideoSaved;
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
                      GlassChip(
                        key: ValueKey('share-kind-${kind.name}'),
                        label: Text(shareKindName(kind)),
                        selected: kind == _kind && !_video,
                        onSelected: _working
                            ? null
                            : (_) => setState(() {
                                _video = false;
                                _kind = kind;
                                _status = null;
                              }),
                      ),
                    if (_canVideo)
                      GlassChip(
                        key: const ValueKey('share-kind-video'),
                        label: Text(S.shareKindVideo),
                        selected: _video,
                        onSelected: _working ? null : _chooseVideo,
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
                if (_video) ...[
                  Text(
                    S.shareVideoHelp(_plan.length, (_plan.length * videoHoldMs(_plan.length) / 1000).round()),
                    key: const ValueKey('share-video-help'),
                    style: theme.bodyMedium?.copyWith(color: context.palette.textSecondary),
                  ),
                  if (videoSongOf(widget.report) != null)
                    GlassSwitchTile(
                      key: const ValueKey('share-video-music'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(S.shareVideoMusic),
                      value: _videoMusic,
                      onChanged: _working ? null : (on) => setState(() => _videoMusic = on),
                    ),
                ],
                if (shapes.length > 1 && !_video)
                  GlassSegmented<ShareShape>(
                    key: const ValueKey('share-shape'),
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
                if (_kind == ShareKind.quiz && !_video) ...[
                  const SizedBox(height: 8),
                  GlassSegmented<int>(
                    key: const ValueKey('share-part'),
                    segments: [
                      ButtonSegment(value: 0, label: Text(S.shareQuizQuestion)),
                      ButtonSegment(value: 1, label: Text(S.shareQuizAnswer)),
                    ],
                    selected: {_part},
                    onSelectionChanged: (s) => setState(() => _part = s.first),
                  ),
                ],
                if (_kind == ShareKind.artist &&
                    !_video &&
                    widget.report.topArtists.length > 1) ...[
                  const SizedBox(height: 8),
                  GlassSegmented<int>(
                    key: const ValueKey('share-artist'),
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
                  GlassSwitchTile(
                    key: const ValueKey('share-others'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(S.shareOthers),
                    value: _othersOn,
                    onChanged: (on) => setState(() => _othersOn = on),
                  ),
                if (_name != null)
                  GlassSwitchTile(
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
                      icon: const Icon(CupertinoIcons.share),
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
                            ? CupertinoIcons.arrow_down_circle
                            : Icons.download_for_offline_rounded,
                      ),
                      label: Text(
                        kIsWeb ? S.shareSaveDownload : S.shareSaveGallery,
                      ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                    ),
                    if (canSend && !_video)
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
                          ? Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _working ? (_video ? S.shareVideoMaking : S.shareMaking) : _status!,
                                    key: const ValueKey('share-status'),
                                    style: theme.bodyMedium?.copyWith(
                                      color: context.palette.textSecondary,
                                    ),
                                  ),
                                ),
                                if (_working && _video)
                                  TextButton(
                                    key: const ValueKey('share-video-cancel'),
                                    onPressed: () => unawaited(_room.recapVideoCancel().catchError((Object _) {})),
                                    style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                                    child: Text(S.shareVideoStop),
                                  ),
                              ],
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
    // Smaller in the card of a wide window, which is not as high as a sheet may be: the buttons under it are to be seen
    final share = SheetCard.fits(context) ? 0.3 : 0.42;
    final height = (MediaQuery.sizeOf(context).height * share).clamp(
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
              const Spinner(),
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
