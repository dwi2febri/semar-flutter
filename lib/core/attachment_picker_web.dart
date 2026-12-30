import 'dart:js_interop';
import 'package:camera/camera.dart' show XFile;
import 'api.dart';

@JS('semarPickAttachments')
external JSPromise<JSArray<JSObject>> _pick(
  JSString extensions,
  JSBoolean multiple,
  JSNumber maxBytes,
);

extension type _PickedAttachment(JSObject _) implements JSObject {
  external String get name;
  external String get mime;
  external JSUint8Array get bytes;
}

Future<List<XFile>> pickBrowserAttachments({
  required List<String> extensions,
  required bool multiple,
  required int maxBytes,
}) async {
  try {
    final files = await _pick(
      extensions.join(',').toJS,
      multiple.toJS,
      maxBytes.toJS,
    ).toDart;
    return files.toDart.map((value) {
      final file = _PickedAttachment(value);
      return XFile.fromData(
        file.bytes.toDart,
        name: file.name,
        mimeType: file.mime,
      );
    }).toList();
  } catch (error) {
    throw ApiException(error.toString().replaceFirst('Error: ', ''), 0);
  }
}
