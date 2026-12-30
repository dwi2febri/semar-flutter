import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:siabsen/core/avatar_cache.dart';
import 'package:siabsen/core/avatar_cache_store.dart';

class MemoryAvatarStore implements AvatarStore {
  final items = <String, ({AvatarEntry entry, Uint8List bytes})>{};

  @override
  Future<List<AvatarEntry>> entries() async =>
      items.values.map((item) => item.entry).toList();

  @override
  Future<Uint8List?> read(String key) async => items[key]?.bytes;

  @override
  Future<void> write(String key, Uint8List bytes, DateTime storedAt) async {
    items[key] = (
      entry: (key: key, size: bytes.lengthInBytes, storedAt: storedAt),
      bytes: bytes,
    );
  }

  @override
  Future<void> remove(String key) async => items.remove(key);

  @override
  Future<void> clear() async => items.clear();
}

void main() {
  final photo = Uint8List.fromList([1, 2, 3]);

  test(
    'same version shares one request and can be read by a fresh cache instance',
    () async {
      final store = MemoryAvatarStore();
      final cache = AvatarCache(store);
      var downloads = 0;
      Future<({Uint8List bytes, bool cacheable})> fetch() async {
        downloads++;
        return (bytes: photo, cacheable: true);
      }

      await Future.wait([
        cache.load('1-versionA', fetch),
        cache.load('1-versionA', fetch),
      ]);
      expect(await AvatarCache(store).load('1-versionA', fetch), photo);
      expect(downloads, 1);
      await cache.load('1-versionB', fetch);
      expect(downloads, 2);
    },
  );

  test('reclaims expired entries and respects the byte budget', () async {
    final store = MemoryAvatarStore();
    var now = DateTime.utc(2026, 12, 17);
    final cache = AvatarCache(store, byteLimit: 5, clock: () => now);
    Future<({Uint8List bytes, bool cacheable})> fetch() async =>
        (bytes: photo, cacheable: true);
    await cache.load('1-v1', fetch);
    await cache.load('2-v1', fetch);
    expect(store.items.keys, ['2-v1']);

    now = now.add(AvatarCache.lifetime);
    await cache.load('3-v1', fetch);
    expect(store.items.keys, ['3-v1']);
    await cache.close();
    expect(store.items, isEmpty);
  });

  test(
    'logout stops pending downloads from writing and session keys exclude bearer secrets',
    () async {
      final store = MemoryAvatarStore();
      final cache = AvatarCache(store);
      final fetched = Completer<({Uint8List bytes, bool cacheable})>();
      final load = cache.load('1-versionA', () => fetched.future);
      final rejected = expectLater(load, throwsStateError);
      await cache.close();
      fetched.complete((bytes: photo, cacheable: true));
      await rejected;
      expect(store.items, isEmpty);
      final scope = AvatarCache.scopeFor(
        'https://semar.test/api/v1',
        '12|sample-secret',
      );
      expect(
        scope,
        AvatarCache.scopeFor('https://semar.test/api/v1/', '12|other-secret'),
      );
      expect(
        scope,
        isNot(
          AvatarCache.scopeFor('https://semar.test/api/v1', '13|sample-secret'),
        ),
      );
      expect(scope, isNot(contains('sample-secret')));
    },
  );

  if (kIsWeb) {
    test(
      'browser Cache Storage persists photo bytes and clears them on logout',
      () async {
        const scope = 'separate-avatar-browser-test';
        final cache = AvatarCache.forScope(scope);
        await cache.close();
        var downloads = 0;
        Future<({Uint8List bytes, bool cacheable})> fetch() async {
          downloads++;
          return (bytes: photo, cacheable: true);
        }

        await AvatarCache.forScope(scope).load('10-v1', fetch);
        final reopened = AvatarCache.forScope(scope);
        expect(await reopened.load('10-v1', fetch), photo);
        expect(downloads, 1);
        await reopened.close();
        await AvatarCache.forScope(scope).load('10-v1', fetch);
        expect(downloads, 2);
        await AvatarCache.forScope(scope).close();
      },
    );
  }
}
