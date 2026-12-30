import 'dart:convert';
import 'dart:typed_data';
import 'package:camera/camera.dart' show XFile;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:siabsen/core/api.dart';

void main() {
  test(
    'PWA doctor PDF preserves its name MIME type and bytes in multipart',
    () async {
      final bytes = Uint8List.fromList(utf8.encode('%PDF-1.4\nSurat dokter'));
      final api = Api(
        base: 'https://example.test/api/v1',
        client: MockClient((request) async {
          expect(request.url.path, '/api/v1/requests');
          final body = latin1.decode(request.bodyBytes);
          expect(
            body,
            contains('name="attachment"; filename="surat-dokter.pdf"'),
          );
          expect(body, contains('content-type: application/pdf'));
          expect(body, contains(latin1.decode(bytes)));
          expect(body, contains('sakit'));
          return http.Response('{}', 200);
        }),
      );
      addTearDown(api.client.close);
      await api.send(
        'requests',
        method: 'POST',
        body: {'type': 'sakit'},
        upload: XFile.fromData(
          bytes,
          name: 'surat-dokter.pdf',
          mimeType: 'application/pdf',
        ),
        attachmentName: 'surat-dokter.pdf',
      );
    },
  );
}
