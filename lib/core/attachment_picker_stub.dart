import 'package:camera/camera.dart' show XFile;

Future<List<XFile>> pickBrowserAttachments({
  required List<String> extensions,
  required bool multiple,
  required int maxBytes,
}) => throw UnsupportedError('Browser attachments are only available on web.');
