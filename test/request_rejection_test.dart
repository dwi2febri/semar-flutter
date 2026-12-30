import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:siabsen/core/api.dart';
import 'package:siabsen/core/ui.dart';
import 'package:siabsen/screens/requests.dart';

void main() {
  for (final note in <String?>[
    'Surat dokter belum sesuai. Mohon ajukan ulang.',
    null,
  ]) {
    testWidgets(
      'rejected request displays the admin note or missing-note message: $note',
      (tester) async {
        final session = Session(
          api: Api(
            client: MockClient(
              (request) async => http.Response(
                jsonEncode({
                  'data': [
                    {
                      'id': 1,
                      'type': 'sakit',
                      'status': 'rejected',
                      'reason': 'Istirahat',
                      'start_date': '2026-12-01',
                      'end_date': '2026-12-01',
                      'created_at': '2026-12-01T08:00:00Z',
                      'duration': 1,
                      'rejection_reason': note,
                    },
                  ],
                }),
                200,
                headers: {'content-type': 'application/json'},
              ),
            ),
          ),
        );
        addTearDown(session.dispose);
        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme(),
            home: Scaffold(body: RequestsBody(session: session)),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sakit'));
        await tester.pumpAndSettle();
        expect(find.text('Alasan penolakan Admin SDM'), findsOneWidget);
        expect(
          find.text(note ?? 'Tidak ada alasan penolakan yang dicatat.'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
