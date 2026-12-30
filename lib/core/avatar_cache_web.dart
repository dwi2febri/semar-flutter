import 'dart:js_interop';
import 'dart:typed_data';

import 'avatar_cache_store.dart';

@JS('caches')
external _CacheStorage? get _cacheStorage;

extension type _CacheStorage(JSObject _) implements JSObject {
  external JSPromise<_Cache> open(String name);
  external JSPromise<JSBoolean> delete(String name);
}

extension type _Cache(JSObject _) implements JSObject {
  external JSPromise<JSArray<_Request>> keys();
  external JSPromise<_Response?> match(String url);
  external JSPromise<JSAny?> put(String url, _Response response);
  external JSPromise<JSBoolean> delete(String url);
}

extension type _Request(JSObject _) implements JSObject {
  external String get url;
}

extension type _Headers(JSObject _) implements JSObject {
  external String? get(String name);
}

@JS('Response')
extension type _Response.fromJS(JSObject _) implements JSObject {
  external _Response(JSUint8Array body, JSObject options);
  external _Headers get headers;
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

AvatarStore createAvatarStore(String scope) => _WebAvatarStore(scope);

class _WebAvatarStore implements AvatarStore {
  _WebAvatarStore(String scope) : name = 'semar-avatars-v1-$scope';

  final String name;

  String url(String key) =>
      Uri.base.resolve('/.semar-avatar-cache/$key').toString();

  Future<_Cache> open() async {
    final storage = _cacheStorage;
    if (storage == null) throw StateError('Cache Storage is unavailable');
    return storage.open(name).toDart;
  }

  @override
  Future<List<AvatarEntry>> entries() async {
    final cache = await open();
    final keys = (await cache.keys().toDart).toDart;
    final entries = <AvatarEntry>[];
    for (var index = 0; index < keys.length; index += 32) {
      final batch = await Future.wait(
        keys.skip(index).take(32).map((request) async {
          final response = await cache.match(request.url).toDart;
          if (response == null) return null;
          final size = int.tryParse(response.headers.get('X-Semar-Size') ?? '');
          final timestamp = int.tryParse(
            response.headers.get('X-Semar-Stored') ?? '',
          );
          if (size == null || timestamp == null) return null;
          return (
            key: Uri.parse(request.url).pathSegments.last,
            size: size,
            storedAt: DateTime.fromMillisecondsSinceEpoch(timestamp),
          );
        }),
      );
      entries.addAll(batch.whereType<AvatarEntry>());
    }
    return entries;
  }

  @override
  Future<Uint8List?> read(String key) async {
    final response = await (await open()).match(url(key)).toDart;
    if (response == null) return null;
    return (await response.arrayBuffer().toDart).toDart.asUint8List();
  }

  @override
  Future<void> write(String key, Uint8List bytes, DateTime storedAt) async {
    final response = _Response(
      bytes.toJS,
      {
            'headers': {
              'Content-Type': 'image/jpeg',
              'X-Semar-Size': '${bytes.lengthInBytes}',
              'X-Semar-Stored': '${storedAt.millisecondsSinceEpoch}',
            },
          }.jsify()
          as JSObject,
    );
    await (await open()).put(url(key), response).toDart;
  }

  @override
  Future<void> remove(String key) async {
    await (await open()).delete(url(key)).toDart;
  }

  @override
  Future<void> clear() async {
    await _cacheStorage?.delete(name).toDart;
  }
}
