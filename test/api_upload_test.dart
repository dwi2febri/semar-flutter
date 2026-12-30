import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:siabsen/core/api.dart';

void main() {
  test('profile photo uploads as a named PNG attachment', () async {
    final bytes = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]);
    final api = Api(
      base: 'https://example.test/api/v1',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/me/photo');
        expect(request.headers['Authorization'], 'Bearer test-token');
        expect(
          request.headers['content-type'],
          contains('multipart/form-data'),
        );
        final body = latin1.decode(request.bodyBytes);
        expect(body, contains('name="attachment"; filename="foto-profil.png"'));
        expect(body.toLowerCase(), contains('content-type: image/png'));
        expect(body, contains(latin1.decode(bytes)));
        return http.Response('{"data":{}}', 200);
      }),
    )..token = 'test-token';
    final session = Session(api: api);
    addTearDown(session.dispose);
    await session.updatePhoto(bytes);
  });

  test(
    'attachments cached on Android keep their original filename and bytes',
    () async {
      final bytes = Uint8List.fromList([1, 2, 3, 4]);
      final directory = await Directory.systemTemp.createTemp(
        'semar-upload-test-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final cached = await File(
        '${directory.path}${Platform.pathSeparator}ruang-hadir-upload-test.tmp',
      ).writeAsBytes(bytes);
      final api = Api(
        base: 'https://example.test/api/v1',
        client: MockClient((request) async {
          final body = latin1.decode(request.bodyBytes);
          expect(body, contains('name="attachments[0]"; filename="surat.pdf"'));
          expect(body, contains(latin1.decode(bytes)));
          return http.Response('{}', 200);
        }),
      );
      try {
        await api.send(
          'requests',
          method: 'POST',
          uploads: [NamedUploadFile(cached.path, name: 'surat.pdf')],
        );
      } finally {
        api.client.close();
      }
    },
  );
}
