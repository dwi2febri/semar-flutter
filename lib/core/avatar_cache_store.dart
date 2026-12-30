import 'dart:typed_data';

typedef AvatarEntry = ({String key, int size, DateTime storedAt});

abstract interface class AvatarStore {
  Future<List<AvatarEntry>> entries();
  Future<Uint8List?> read(String key);
  Future<void> write(String key, Uint8List bytes, DateTime storedAt);
  Future<void> remove(String key);
  Future<void> clear();
}
