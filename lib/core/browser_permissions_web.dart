import 'dart:js_interop';

@JS('window.isSecureContext')
external bool get browserSecureContext;
@JS('navigator.permissions.query')
external JSPromise<JSObject> _query(JSObject descriptor);
extension type _PermissionStatus(JSObject _) implements JSObject {
  external String get state;
}
Future<String> browserPermissionState(String name) async {
  try {
    final result = await _query({'name': name}.jsify() as JSObject).toDart;
    return _PermissionStatus(result).state;
  } catch (_) {
    return 'unsupported';
  }
}
