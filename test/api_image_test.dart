import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:siabsen/core/api.dart';
import 'package:siabsen/core/api_image.dart';

void main() {
  testWidgets('private photos use the configured API client and bearer token', (
    tester,
  ) async {
    var calls = 0;
    final api = Api(
      base: 'https://example.test/api/v1',
      client: MockClient((request) async {
        calls++;
        expect(
          request.url.toString(),
          'https://example.test/api/v1/me/photo/1?v=2',
        );
        expect(request.headers['Authorization'], 'Bearer test-token');
        expect(request.headers['Accept'], 'image/jpeg');
        return http.Response.bytes(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
          ),
          200,
        );
      }),
    )..token = 'test-token';
    Widget content() => MaterialApp(
      home: ApiImage(
        api: api,
        path: 'me/photo/1?v=2',
        fallback: const Text('initials'),
      ),
    );
    await tester.pumpWidget(content());
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    expect(
      (tester.widget<Image>(find.byType(Image))).image,
      isA<MemoryImage>(),
    );
    await tester.pumpWidget(content());
    await tester.pumpAndSettle();
    expect(calls, 1);
  });

  testWidgets('missing production photo keeps the initials fallback', (
    tester,
  ) async {
    final api = Api(client: MockClient((_) async => http.Response('', 404)));
    await tester.pumpWidget(
      MaterialApp(
        home: ApiImage(
          api: api,
          path: 'me/photo/1',
          fallback: const Text('MD'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('MD'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
