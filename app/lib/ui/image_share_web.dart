import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:share_plus/share_plus.dart';
import 'package:web/web.dart' as web;

import 'image_share.dart';

/// Hands the pictures to the share sheet of the browser when it can share files (phones), and downloads them otherwise.
Future<bool> shareImages(List<ShareImage> images) async {
  try {
    final navigator = web.window.navigator;
    final files = [for (final image in images) web.File([image.bytes.toJS].toJS, image.name, web.FilePropertyBag(type: 'image/png'))];
    if ((navigator as JSObject).has('canShare') && navigator.canShare(web.ShareData(files: files.toJS))) {
      await SharePlus.instance.share(
        ShareParams(
          files: [for (final image in images) XFile.fromData(image.bytes, mimeType: 'image/png', name: image.name)],
          fileNameOverrides: [for (final image in images) image.name],
        ),
      );
      return true;
    }
    for (final image in images) {
      final url = web.URL.createObjectURL(web.Blob([image.bytes.toJS].toJS, web.BlobPropertyBag(type: 'image/png')));
      final link = web.document.createElement('a') as web.HTMLAnchorElement
        ..href = url
        ..download = image.name;
      link.click();
      web.URL.revokeObjectURL(url);
    }
    return true;
  } on Object {
    return false;
  }
}
