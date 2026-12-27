import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../theme/theme.dart';
import 'cached_cover.dart';
import 'cover_scope.dart';
import 'motion.dart';

/// The largest picture YouTube keeps for a thumbnail address, or the address itself when it is not
/// one we know how to enlarge. Search results carry a picture only about 400 pixels tall, and a
/// square crop of that is far too little for the full player.
String sharpThumbnail(String url) {
  final uri = Uri.tryParse(url);
  final host = uri?.host ?? '';
  if (_videoId(uri) case final id?) {
    return 'https://i.ytimg.com/vi/$id/maxresdefault.jpg';
  }
  if (host.endsWith('googleusercontent.com') || host.endsWith('ggpht.com')) {
    return url.replaceFirst(RegExp(r'=w\d+-h\d+'), '=w1200-h1200');
  }
  return url;
}

/// The addresses to try for a cover shown big, the best first and [url] itself last. Many videos, most of all the still
/// ones of songs, have no `maxresdefault`, and what such a song came with may be only 336 by 188: the size between them
/// is there for all but the oldest.
List<String> sharpThumbnails(String url) {
  final uri = Uri.tryParse(url);
  final id = _videoId(uri);
  return {
    sharpThumbnail(url),
    // An address of `hq720` is of a video that has it, and the plain one is the whole 1280 by 720
    if (id != null) 'https://i.ytimg.com/vi/$id/${_name(uri!) == 'hq720' ? 'hq720' : 'sddefault'}.jpg',
    url,
  }.toList();
}

String _name(Uri uri) => uri.pathSegments.last.split('.').first;

/// The id of the video a YouTube thumbnail address is of, or null for any other address.
String? _videoId(Uri? uri) {
  if (uri == null || !uri.host.endsWith('ytimg.com')) return null;
  return RegExp(r'^/vi(?:_webp)?/([\w-]{11})/').firstMatch(uri.path)?[1];
}

/// A video's thumbnail in the one size that has no black bars above and below the picture (the larger ones do), so
/// that cropping it square leaves only picture. Any other address is left as it is.
String barlessThumbnail(String url) => switch (_videoId(Uri.tryParse(url))) {
  final id? => 'https://i.ytimg.com/vi/$id/mqdefault.jpg',
  _ => url,
};

/// YouTube's 4:3 thumbnails (`hqdefault`, `sddefault`, `default`, `0`) hold the 16:9 picture between two black bars,
/// a 1/8 of the height each, which a square crop keeps. An address with `sqp` is of a picture already cut to 16:9.
bool hasBars(String url) {
  final uri = Uri.tryParse(url);
  if (_videoId(uri) == null || uri!.queryParameters.containsKey('sqp')) return false;
  return const {'hqdefault', 'sddefault', 'default', '0'}.contains(_name(uri));
}

/// How much a picture with bars is zoomed in, on top of covering a box [aspect] times as wide as it is tall, for the
/// 16:9 between the bars to cover it.
double _zoomPastBars(double aspect) => (16 / 9 / aspect).clamp(1.0, 4 / 3);

/// A cover this small or smaller takes the thumbnail that has no bars; a bigger one keeps its picture and shows only
/// the part between the bars, with no second request.
const double _smallCover = 72;

/// Cover image with rounded corners; shows a soft pink tile while loading or when there is none.
class Artwork extends StatelessWidget {
  const Artwork({
    super.key,
    required this.url,
    required this.size,
    this.width,
    this.radius = SapocheTheme.artworkRadius,
    this.sharp = false,
    this.wide = false,
    this.crossfade = false,
    this.blank = false,
  });

  final String? url;
  final double size;

  /// For a wide box (a video's 16:9 card) instead of a square one: [size] is then its height. A 4:3 thumbnail fills it
  /// by its width and so loses its two bars on its own.
  final double? width;
  final double radius;

  /// Fetch the largest picture available and decode it whole, for covers shown big. Small covers
  /// are decoded at their own size to save memory.
  final bool sharp;

  /// The picture is wide and is cropped square: it is decoded by its height, as a decode by width would leave it
  /// too few pixels tall. For small covers; [sharp] ones are decoded whole. A video's thumbnail is always wide.
  final bool wide;

  /// When the picture changes, the old one fades into the new one. For the few covers that stay on screen as the song
  /// changes, not for the hundreds in a list.
  final bool crossfade;

  /// Nothing while loading or when there is no picture, not the pink tile with its note, and no hairline round it: for
  /// a cover that is the ground of a picture drawn over its own colour, which then shows instead.
  final bool blank;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // Told to fill, not just asked to: in a cross-fade the switcher's stack loosens what its children are given, and a
    // placeholder that is only asked would shrink to the note, with square corners, in the middle of the cover's place
    final placeholder = blank
        ? const SizedBox.expand()
        : SizedBox.expand(
            child: ColoredBox(
              color: p.primaryContainer,
              child: Center(
                child: Icon(
                  CupertinoIcons.music_note,
                  color: p.primary.withValues(alpha: 0.6),
                  size: size * 0.42,
                ),
              ),
            ),
          );
    final light = Theme.of(context).brightness == Brightness.light;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: DecoratedBox(
        // A hairline round the cover in the light theme, for the covers that are white: without it their edge is the
        // page's. It is drawn over the picture, inside the clip, so it is as wide as the cover and no wider.
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: light && !blank
              ? Border.all(color: Colors.black.withValues(alpha: 0.10))
              : null,
        ),
        child: SizedBox(
          width: width ?? size,
          height: size,
          child: crossfade
              ? AnimatedSwitcher(
                  duration: Motion.of(context, Motion.medium),
                  // The default layout is a Stack that loosens what its children are given: a picture then takes its own
                  // shape (a video's thumbnail, 16:9, in the middle of a square cover) instead of filling the cover. The
                  // children are told to fill, as the placeholder is
                  layoutBuilder: (current, previous) => Stack(
                    fit: StackFit.expand,
                    children: [...previous, ?current],
                  ),
                  child: KeyedSubtree(
                    key: ValueKey(url),
                    child: _picture(context, placeholder),
                  ),
                )
              : _picture(context, placeholder),
        ),
      ),
    );
  }

  Widget _picture(BuildContext context, Widget placeholder) {
    if (url == null) return placeholder;
    // A picture being made for sharing draws the covers that were brought in for it, and the tile for one that did not come
    if (CoverScope.maybeOf(context) case final covers?) {
      final image = covers[url!];
      return image == null ? placeholder : SizedBox.expand(child: RawImage(image: image, fit: BoxFit.cover, filterQuality: FilterQuality.medium));
    }
    if (!sharp || sharpThumbnail(url!) == url) {
      return _network(context, url!, placeholder);
    }
    // The enlarged picture is a download of its own: until it is there the cover shows the picture the song came with,
    // which a list or a card has fetched already, not the note of a cover that has none
    final original = _network(context, url!, placeholder);
    // Not every video has the enlarged picture: then the next best, and at last the original
    var picture = original;
    for (final address in sharpThumbnails(url!).reversed.skip(1)) {
      final next = picture;
      picture = _network(context, address, original, onError: (_, _, _) => next);
    }
    return picture;
  }

  Widget _network(
    BuildContext context,
    String address,
    Widget placeholder, {
    ImageErrorWidgetBuilder? onError,
  }) {
    if (!sharp && width == null && size <= _smallCover && hasBars(address)) {
      address = barlessThumbnail(address);
    }
    final zoom = hasBars(address) ? _zoomPastBars((width ?? size) / size) : 1.0;
    // Zoomed in to the picture between the bars, so it is decoded with a third more pixels
    final pixels =
        ((width ?? size) *
                MediaQuery.devicePixelRatioOf(context) *
                zoom)
            .round();
    // A wide picture cropped square would come out short of pixels if it were decoded by width; in a wide box it is
    // decoded by its width
    final byHeight = width == null && (wide || _videoId(Uri.tryParse(address)) != null);
    Widget crop(Widget picture) =>
        zoom > 1 ? Transform.scale(scale: zoom, child: picture) : picture;
    return Image(
      image: ResizeImage.resizeIfNeeded(
        sharp || byHeight ? null : pixels,
        !sharp && byHeight ? pixels : null,
        CachedCover(address),
      ),
      fit: BoxFit.cover,
      errorBuilder: onError ?? (_, _, _) => placeholder,
      frameBuilder: (context, child, frame, sync) => sync
          ? crop(child)
          : Stack(
              fit: StackFit.expand,
              children: [
                placeholder,
                // With motion reduced the picture is there when it is decoded: no layer of its own for each cover of a list
                if (Motion.reduced(context))
                  ...[if (frame != null) crop(child)]
                else
                  AnimatedOpacity(
                    opacity: frame == null ? 0 : 1,
                    duration: Motion.of(context, Motion.long),
                    child: crop(child),
                  ),
              ],
            ),
    );
  }
}
