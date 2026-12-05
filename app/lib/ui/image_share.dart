import 'dart:typed_data';

export 'image_share_io.dart' if (dart.library.js_interop) 'image_share_web.dart';

/// A picture (or a video) to hand on: its bytes and the name of its file (with its extension).
class ShareImage {
  const ShareImage(this.name, this.bytes, {this.mime = 'image/png'});

  final String name;
  final Uint8List bytes;

  /// What the bytes are: a picture, or the video of the Recap.
  final String mime;
}

/// Hands [images] on: to the share sheet of the system, or in a browser to its own share sheet or its downloads. True when
/// it was handed over (or the person closed the sheet), false when it went wrong.
typedef ImageSharer = Future<bool> Function(List<ShareImage> images);
