import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/app_log.dart';
import '../home_shell.dart';
import 'artwork.dart';
import 'cached_cover.dart';
import 'cover_scope.dart';
import 'play_row.dart';
import 'title_on_scroll.dart';
import 'whole_pixel_clip.dart';

/// Full-bleed edge-to-edge top cover (Apple Music iOS 27 style) that melts smoothly via an alpha gradient into the
/// [PlayerBackdrop] behind it, with [bottom] (title, subtitle, play row) standing over its faded foot.
///
/// Handles 16:9 YouTube thumbnails with black bars by cropping square in the middle (matching `_FullCover` of the
/// player). When there is no image, or when loading/decoding fails, it falls back cleanly to [fallback] below the app
/// bar and logs one warning (`[ui] cover header fell back: reason=<load|decode|pixels>`) without recording any URL or name.
class CoverHeader extends StatefulWidget {
  const CoverHeader({
    super.key,
    this.url,
    this.imageProvider,
    this.picture,
    required this.fallback,
    required this.bottom,
    this.overlap = 36,
    this.maxHeight = 440,
    this.share = 0.5,
    this.focus = Alignment.center,
  });

  /// Cover URL to show full-bleed; enlarged via [sharpThumbnail] with fallback to [barlessThumbnail]/original.
  final String? url;

  /// Optional custom [ImageProvider] (primarily for deterministic tests).
  final ImageProvider? imageProvider;

  /// Optional full-bleed widget builder (e.g. a 2x2 playlist mosaic) when the cover is not a single URL.
  final Widget Function(double width, double height)? picture;

  /// Classic header widget shown when there is no image or loading fails (automatically padded below the app bar).
  final Widget fallback;

  /// Title, subtitle, play row and description laid out overlapping the faded bottom edge of the cover.
  final Widget bottom;

  /// How far [bottom] overlaps the faded bottom edge of the cover.
  final double overlap;

  /// Hard cap on the cover height so tall windows or low-resolution artwork are not over-stretched.
  final double maxHeight;

  /// How much of the height of the window the cover takes at most.
  final double share;

  /// Which part of the square picture is kept where the header is lower than wide.
  final Alignment focus;

  /// Light status-bar icons over the full-bleed cover and its subtle top dark scrim, even in Light theme.
  static const _overCover = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
  );

  /// Whether the clock stands over the pale sidebar while the other icons are over the cover. All of them are one colour,
  /// so there they are the dark ones of the light theme, and the shade at the top of the cover is pale.
  static bool _darkIcons(BuildContext context) =>
      Theme.of(context).brightness == Brightness.light &&
      HomeShell.layoutOf(context) == ShellLayout.sidebar;

  /// The style of the status bar over a cover, null for the theme's own: also once the cover has scrolled away from
  /// under it, and only the page's own colours are left there.
  static SystemUiOverlayStyle? statusBarStyleOf(BuildContext context) =>
      _darkIcons(context) || TitleOnScroll.pastOf(context) ? null : _overCover;

  /// Whether the pages are a column in the middle of a low, wide window (a browser on a phone on its side): the left and
  /// right edges of the cover, which stand in the open there, melt away as its foot does.
  static bool _inColumn(BuildContext context) =>
      HomeShell.layoutOf(context) == ShellLayout.bars &&
      HomeShell.windowOf(context).width > HomeShell.columnWidth;

  @override
  State<CoverHeader> createState() => _CoverHeaderState();
}

class _CoverHeaderState extends State<CoverHeader> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  ImageInfo? _image;
  bool _triedFallbackUrl = false;
  bool _failed = false;
  bool _loggedFallback = false;
  String? _resolvedUrl;

  bool get _hasSource =>
      widget.picture != null ||
      widget.imageProvider != null ||
      (widget.url != null && widget.url!.isNotEmpty);

  @override
  void initState() {
    super.initState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stream == null && !_failed && widget.picture == null && _hasSource) {
      _resolve(primary: true);
    }
  }

  @override
  void didUpdateWidget(CoverHeader old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url ||
        old.imageProvider != widget.imageProvider ||
        old.picture != widget.picture) {
      _clearStream();
      _image?.dispose();
      _image = null;
      _triedFallbackUrl = false;
      _failed = false;
      _resolvedUrl = null;
      if (widget.picture == null && _hasSource) {
        _resolve(primary: true);
      }
    }
  }

  @override
  void dispose() {
    _clearStream();
    _image?.dispose();
    _image = null;
    super.dispose();
  }

  void _clearStream() {
    if (_stream != null && _listener != null) {
      _stream!.removeListener(_listener!);
    }
    _stream = null;
    _listener = null;
  }

  ImageProvider? _providerFor({required bool primary}) {
    if (widget.imageProvider != null) {
      return primary ? widget.imageProvider : null;
    }
    final url = widget.url;
    if (url == null || url.isEmpty) return null;
    if (primary) {
      final sharp = sharpThumbnail(url);
      _resolvedUrl = sharp;
      return CachedCover(sharp);
    }
    final sharp = sharpThumbnail(url);
    final barless = barlessThumbnail(url);
    final candidate = barless != sharp ? barless : (url != sharp ? url : null);
    if (candidate == null) return null;
    _resolvedUrl = candidate;
    return CachedCover(candidate);
  }

  void _resolve({required bool primary}) {
    // When a test or share card provides in-memory covers via CoverScope, no network stream is needed
    if (widget.url != null && CoverScope.maybeOf(context) != null) return;
    final provider = _providerFor(primary: primary);
    if (provider == null) {
      _markFailed('load');
      return;
    }
    _clearStream();
    final stream = provider.resolve(createLocalImageConfiguration(context));
    final listener = ImageStreamListener(
      (info, _) {
        if (!mounted) {
          info.dispose();
          return;
        }
        // Only an `<img>` can show it, which this header cannot mask: [Image] in the other one can draw it
        if (pixelsOf(info) == null) {
          info.dispose();
          _markFailed('pixels');
          return;
        }
        final old = _image;
        setState(() {
          _image = info;
          _failed = false;
        });
        old?.dispose();
      },
      onError: (error, _) {
        if (!mounted) return;
        if (primary && !_triedFallbackUrl && widget.imageProvider == null) {
          _triedFallbackUrl = true;
          final fallbackProvider = _providerFor(primary: false);
          if (fallbackProvider != null) {
            _resolve(primary: false);
            return;
          }
        }
        _markFailed(_classifyError(error));
      },
    );
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  static String _classifyError(Object error) {
    final text = error.toString().toLowerCase();
    if (text.contains('codec') ||
        text.contains('decode') ||
        text.contains('invalid image') ||
        text.contains('corrupt') ||
        error is ArgumentError) {
      return 'decode';
    }
    return 'load';
  }

  void _markFailed(String reason) {
    if (!_loggedFallback) {
      _loggedFallback = true;
      AppLog.w('ui', 'cover header fell back: reason=$reason');
    }
    if (mounted) {
      setState(() => _failed = true);
    }
  }

  /// Whether a resolved YouTube 4:3 thumbnail carries top/bottom black bars that should be cropped out.
  static bool _hasBlackBars(String? address) {
    if (address == null) return false;
    final uri = Uri.tryParse(address);
    if (uri == null || !uri.host.endsWith('ytimg.com')) return false;
    if (!RegExp(r'^/vi(?:_webp)?/([\w-]{11})/').hasMatch(uri.path)) return false;
    final name = uri.pathSegments.last.split('.').first;
    return const {'hqdefault', 'sddefault', 'default', '0'}.contains(name);
  }

  static double _wholePixels(BuildContext context, double value) {
    final scale = MediaQuery.devicePixelRatioOf(context);
    return (value * scale).floor() / scale;
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final barHeight = top + RoundBackButton.barHeight;
    final scopedImage = widget.url == null
        ? null
        : CoverScope.maybeOf(context)?[widget.url!];

    if (!_hasSource || _failed) {
      return Padding(
        padding: EdgeInsets.only(top: barHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [widget.fallback, widget.bottom],
        ),
      );
    }

    final screen = MediaQuery.sizeOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth.isFinite ? box.maxWidth : screen.width;
        // Square up to its [share] of the window height (and maxHeight), snapped to whole device pixels so the alpha mask
        // never leaks a thin unmasked line on fractional-DPR displays.
        final rawHeight = math.min(
          width,
          math.min(screen.height * widget.share, widget.maxHeight),
        );
        final height = _wholePixels(context, math.max(180.0, rawHeight));
        final side = math.max(width, height);
        final overlap = math.min(widget.overlap, height * 0.25);

        Widget artwork;
        if (widget.picture != null) {
          artwork = widget.picture!(width, height);
        } else if (scopedImage != null) {
          artwork = RawImage(
            image: scopedImage,
            fit: BoxFit.cover,
            alignment: widget.focus,
            filterQuality: FilterQuality.medium,
          );
        } else if (_image != null) {
          Widget img = RawImage(
            image: _image!.image,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
          );
          if (_hasBlackBars(_resolvedUrl)) {
            img = Transform.scale(scale: 4 / 3, child: img);
          }
          // When height < width (e.g. shorter window), keep a square crop centered in OverflowBox so 16:9 thumbnails
          // containing a square cover do not reveal black pillars on the sides.
          artwork = OverflowBox(
            alignment: widget.focus,
            minWidth: width,
            maxWidth: width,
            minHeight: side,
            maxHeight: side,
            child: SizedBox(width: width, height: side, child: img),
          );
        } else {
          // While the cover is decoding, keep the reserved full-bleed slot transparent so the mesh backdrop shows
          // without a flash of a grey placeholder box.
          artwork = const SizedBox.expand();
        }

        if (CoverHeader._inColumn(context)) {
          artwork = ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (rect) => const LinearGradient(
              stops: [0.0, 0.18, 0.82, 1.0],
              colors: [
                Color(0x00000000),
                Color(0xFF000000),
                Color(0xFF000000),
                Color(0x00000000),
              ],
            ).createShader(rect),
            child: ClipRect(child: artwork),
          );
        }

        return Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: height,
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (rect) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0.0, 0.50, 0.74, 0.90, 1.0],
                  colors: [
                    Color(0xFF000000),
                    Color(0xFF000000),
                    Color(0x73000000),
                    Color(0x14000000),
                    Color(0x00000000),
                  ],
                ).createShader(rect),
                child: WholePixelClip(
                  child: ClipRect(child: artwork),
                ),
              ),
            ),
            // Subtle top scrim under the status bar so time and system icons stay readable over light artwork
            if (top > 0)
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: top + 36,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: CoverHeader._darkIcons(context)
                            ? const [Color(0x99FFFFFF), Color(0x00FFFFFF)]
                            : const [Color(0x52000000), Color(0x00000000)],
                      ),
                    ),
                  ),
                ),
              ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(height: math.max(0.0, height - overlap)),
                // As wide as the page: a name with no buttons under it is narrow, and stood at the left edge
                SizedBox(width: double.infinity, child: widget.bottom),
              ],
            ),
          ],
        );
      },
    );
  }
}
