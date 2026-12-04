import 'package:share_plus/share_plus.dart';

import 'image_share.dart';

/// Hands the pictures to the share sheet of the system, which Zalo, Messenger, Instagram and the gallery all take.
Future<bool> shareImages(List<ShareImage> images) async {
  try {
    await SharePlus.instance.share(
      ShareParams(
        files: [for (final image in images) XFile.fromData(image.bytes, mimeType: 'image/png', name: image.name)],
        fileNameOverrides: [for (final image in images) image.name],
      ),
    );
    return true;
  } on Object {
    return false;
  }
}
