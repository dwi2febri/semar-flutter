import 'dart:js_interop';
import 'dart:typed_data';

@JS('ruangHadirDownload')
external void _download(JSUint8Array bytes, JSString name);

void saveBrowserDownload(Uint8List bytes, String name) =>
    _download(bytes.toJS, name.toJS);
