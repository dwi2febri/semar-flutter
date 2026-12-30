import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:siabsen/core/api.dart';
import 'package:siabsen/core/ui.dart';
import 'package:siabsen/screens/home.dart';
import 'widget_test.dart' show TestSession;
import 'package:siabsen/screens/home_banners.dart';

void main() {
  testWidgets('home positions the banner slider above latest activity', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session =
        TestSession(
            Api(
              client: MockClient((request) async {
                Object body = {'data': []};
                if (request.url.path.endsWith('/attendance/period')) {
                  body = {
                    'data': {'from': '2026-12-21', 'to': '2027-01-20'},
                  };
                } else if (request.url.path.endsWith('/attendance/summary')) {
                  body = {'data': {}, 'day_statuses': {}};
                } else if (request.url.path.endsWith('/home/banners')) {
                  body = {
                    'data': {
                      'enabled': true,
                      'items': [
                        {
                          'id': 'a',
                          'title': 'Integritas',
                          'active': true,
                          'image_url': 'https://example.test/a.webp',
                        },
                      ],
                    },
                  };
                }
                return http.Response(jsonEncode(body), 200);
              }),
            ),
          )
          ..profile = {
            'data': {'name': 'Pegawai Test', 'nip': '001-042'},
            'onboarding': {'enrolled': true, 'provider_available': true},
          };
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: HomeScreen(session: session),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(HomeBannerSlider), findsOneWidget);
    expect(find.byType(PageView), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(PageView)).dy,
      lessThan(tester.getTopLeft(find.text('Aktivitas terakhir')).dy),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'banner slider swipes and disappears after configuration refresh',
    (tester) async {
      var enabled = true;
      var reads = 0;
      final session = Session(
        api: Api(
          client: MockClient((request) async {
            reads++;
            return http.Response(
              jsonEncode({
                'data': {
                  'enabled': enabled,
                  'items': [
                    {
                      'id': 'a',
                      'title': 'Integritas',
                      'active': true,
                      'image_url': 'https://example.test/a.webp',
                    },
                    {
                      'id': 'b',
                      'title': 'Jaga akun',
                      'active': true,
                      'image_url': 'https://example.test/b.webp',
                    },
                  ],
                },
              }),
              200,
            );
          }),
        ),
      );
      addTearDown(session.dispose);
      Widget app(int revision) => MaterialApp(
        home: Scaffold(
          body: HomeBannerSlider(session: session, refreshVersion: revision),
        ),
      );
      await tester.pumpWidget(app(0));
      await tester.pumpAndSettle();
      expect(find.byType(PageView), findsOneWidget);
      expect(
        find.bySemanticsLabel('Banner 1 dari 2: Integritas'),
        findsOneWidget,
      );
      await tester.drag(find.byType(PageView), const Offset(-650, 0));
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel('Banner 2 dari 2: Jaga akun'),
        findsOneWidget,
      );
      enabled = false;
      await tester.pumpWidget(app(1));
      await tester.pumpAndSettle();
      expect(reads, 2);
      expect(find.byType(PageView), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final status in [200, 500]) {
    testWidgets(
      'empty or failed banners never block the home screen: $status',
      (tester) async {
        final session = Session(
          api: Api(
            client: MockClient(
              (_) async => http.Response(
                jsonEncode({
                  'data': {'enabled': true, 'items': []},
                }),
                status,
              ),
            ),
          ),
        );
        addTearDown(session.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  HomeBannerSlider(session: session),
                  const Text('Aktivitas terakhir'),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(PageView), findsNothing);
        expect(find.text('Aktivitas terakhir'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
