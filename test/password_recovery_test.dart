import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../lib/core/api.dart';
import '../lib/screens/password_recovery_dialog.dart';

void main() {
  testWidgets('recovery submits email, OTP, and new password in order', (
    tester,
  ) async {
    final requests = <String>[];
    final bodies = <Map<String, dynamic>>[];
    final api = Api(
      base: 'https://test.example/api/v1',
      client: MockClient((request) async {
        requests.add(request.url.pathSegments.last);
        bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response(
          requests.length == 1 ? '{"recovery_id":"opaque-id"}' : '{"ok":true}',
          200,
        );
      }),
    );
    bool? recovered;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                recovered = await showDialog<bool>(
                  context: context,
                  builder: (_) => PasswordRecoveryDialog(api: api),
                );
              },
              child: const Text('Buka reset'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Buka reset'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'pegawai@example.test');
    await tester.tap(find.text('Kirim OTP'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '012345');
    await tester.tap(find.text('Verifikasi OTP'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'password-baru-123',
    );
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'password-baru-123',
    );
    await tester.tap(find.text('Simpan kata sandi'));
    await tester.pumpAndSettle();

    expect(requests, ['forgot', 'verify', 'reset']);
    expect(bodies.first['email'], 'pegawai@example.test');
    expect(bodies[1], {'recovery_id': 'opaque-id', 'otp_code': '012345'});
    expect(bodies.last['password_confirmation'], 'password-baru-123');
    expect(recovered, true);
  });
}
