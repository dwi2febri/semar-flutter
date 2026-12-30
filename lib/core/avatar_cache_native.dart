import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'avatar_cache_store.dart';

AvatarStore createAvatarStore(String scope) => _NativeAvatarStore(scope);

class _NativeAvatarStore implements AvatarStore {
  _NativeAvatarStore(this.scope);

  final String scope;

  Future<Directory> directory() async => Directory(
    '${(await getTemporaryDirectory()).path}/semar-avatars-v1/$scope',
  );

  @override
  Future<List<AvatarEntry>> entries() async {
    final root = await directory();
    if (!await root.exists()) return [];
    final result = <AvatarEntry>[];
    await for (final file in root.list(followLinks: false)) {
      if (file is! File || !file.path.endsWith('.jpg')) continue;
      final key = file.uri.pathSegments.last;
      final stat = await file.stat();
      if (stat.type == FileSystemEntityType.file) {
        result.add((
          key: key.substring(0, key.length - 4),
          size: stat.size,
          storedAt: stat.modified,
        ));
      }
    }
    return result;
  }

  @override
  Future<Uint8List?> read(String key) async {
    final file = File('${(await directory()).path}/$key.jpg');
    return await file.exists() ? file.readAsBytes() : null;
  }

  @override
  Future<void> write(String key, Uint8List bytes, DateTime storedAt) async {
    final root = await (await directory()).create(recursive: true);
    final staging = await root.createTemp('avatar-');
    try {
      final file = await File('${staging.path}/image').writeAsBytes(bytes);
      await file.setLastModified(storedAt);
      await file.rename('${root.path}/$key.jpg');
    } finally {
      await staging.delete(recursive: true);
    }
  }

  @override
  Future<void> remove(String key) async {
    final file = File('${(await directory()).path}/$key.jpg');
    if (await file.exists()) await file.delete();
  }

  @override
  Future<void> clear() async {
    final root = await directory();
    if (await root.exists()) await root.delete(recursive: true);
  }
}
