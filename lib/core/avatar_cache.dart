import 'dart:convert';
import 'dart:typed_data';

import 'avatar_cache_native.dart'
    if (dart.library.js_interop) 'avatar_cache_web.dart';
import 'avatar_cache_store.dart';

class AvatarCache {
  AvatarCache(
    this.store, {
    this.byteLimit = 30 * 1024 * 1024,
    DateTime Function()? clock,
  }) : clock = clock ?? DateTime.now;

  factory AvatarCache.forScope(String scope) =>
      AvatarCache(createAvatarStore(scope));

  final AvatarStore store;
  final int byteLimit;
  final DateTime Function() clock;
  static const lifetime = Duration(days: 3);

  final pending = <String, Future<Uint8List>>{};
  Map<String, AvatarEntry>? _index;
  Future<void> _storageQueue = Future.value();
  bool _closed = false;

  static String? scopeFor(String base, String? token) {
    if (token == null) return null;
    final sessionId = RegExp(r'^([0-9]+)\|').firstMatch(token)?.group(1);
    if (sessionId == null) return null;
    final server = base.replaceAll(RegExp(r'/+$'), '');
    return base64Url
        .encode(utf8.encode('$server|$sessionId'))
        .replaceAll('=', '');
  }

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final work = _storageQueue.then((_) => operation());
    _storageQueue = work.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return work;
  }

  Future<Map<String, AvatarEntry>> _entries() async =>
      _index ??= {for (final entry in await store.entries()) entry.key: entry};

  Future<Uint8List> load(
    String key,
    Future<({Uint8List bytes, bool cacheable})> Function() fetch,
  ) => pending.putIfAbsent(key, () async {
    try {
      final disk = await _serialize(() async {
        if (_closed) return null;
        try {
          final entries = await _entries();
          final expiry = clock().subtract(lifetime);
          for (final entry
              in entries.values
                  .where((entry) => !entry.storedAt.isAfter(expiry))
                  .toList()) {
            await store.remove(entry.key);
            entries.remove(entry.key);
          }
          if (!entries.containsKey(key)) return null;
          final bytes = await store.read(key);
          if (bytes == null) entries.remove(key);
          return bytes;
        } catch (_) {
          return null;
        }
      });
      if (_closed) throw StateError('Avatar session closed');
      if (disk != null) return disk;
      final result = await fetch();
      if (result.cacheable &&
          !_closed &&
          result.bytes.lengthInBytes <= byteLimit) {
        await _serialize(() async {
          if (_closed) return;
          try {
            final entries = await _entries();
            final bytes = result.bytes;
            final previous = entries.remove(key);
            if (previous != null) await store.remove(key);
            var used = entries.values.fold<int>(
              0,
              (total, entry) => total + entry.size,
            );
            final oldestFirst = entries.values.toList()
              ..sort((a, b) => a.storedAt.compareTo(b.storedAt));
            for (final entry in oldestFirst) {
              if (used + bytes.lengthInBytes <= byteLimit) break;
              await store.remove(entry.key);
              entries.remove(entry.key);
              used -= entry.size;
            }
            final storedAt = clock();
            await store.write(key, bytes, storedAt);
            entries[key] = (
              key: key,
              size: bytes.lengthInBytes,
              storedAt: storedAt,
            );
          } catch (_) {
            // A full or inaccessible cache should not block a downloaded photo.
          }
        });
      }
      if (_closed) throw StateError('Avatar session closed');
      return result.bytes;
    } finally {
      pending.remove(key);
    }
  });

  Future<void> close() {
    _closed = true;
    return _serialize(() async {
      try {
        await store.clear();
      } catch (_) {
        // Session isolation still prevents a different login using these entries.
      }
    });
  }
}
