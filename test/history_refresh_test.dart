import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:siabsen/core/api.dart';
import 'package:siabsen/core/ui.dart';
import 'package:siabsen/screens/home.dart';
import 'widget_test.dart' show TestSession;

void main() {
  testWidgets(
    'history tab reloads a clock in approved after the initial load',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var approved = false;
      var reads = 0;
      final profile = {
        'data': {'name': 'Pegawai Test', 'nip': '001-042'},
        'onboarding': {'enrolled': true, 'provider_available': true},
      };
      final session =
          TestSession(
              Api(
                client: MockClient((request) async {
                  final path = request.url.path;
                  Object body = {'data': []};
                  if (path.endsWith('/attendance/period')) {
                    body = {
                      'data': {'from': '2026-12-21', 'to': '2027-01-20'},
                    };
                  } else if (path.endsWith('/attendance/history')) {
                    reads++;
                    body = {
                      'data': approved
                          ? [
                              {
                                'id': 7,
                                'work_date': '2026-12-30',
                                'status': 'hadir',
                                'check_in_at': '2026-12-30T00:45:00Z',
                                'check_out_at': null,
                                'employee_snapshot': {
                                  'office_name': 'Kantor Test',
                                },
                              },
                            ]
                          : [],
                    };
                  } else if (path.endsWith('/attendance/summary')) {
                    body = {'data': {}, 'day_statuses': {}};
                  } else if (path.endsWith('/me')) {
                    body = profile;
                  }
                  return http.Response(jsonEncode(body), 200);
                }),
              ),
            )
            ..fixedWibNow = DateTime(2026, 12, 30, 9)
            ..profile = profile;
      addTearDown(session.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          home: HomeScreen(session: session),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Riwayat').last);
      await tester.pumpAndSettle();
      final before = reads;
      expect(find.text('07.45'), findsNothing);
      approved = true;
      await tester.tap(find.text('Beranda').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Riwayat').last);
      await tester.pumpAndSettle();
      expect(reads, greaterThan(before));
      expect(find.text('07.45'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
