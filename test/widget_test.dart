import 'package:siabsen/core/leave_date_range_picker.dart';
import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:siabsen/core/api.dart';
import 'package:siabsen/core/ui.dart';
import 'package:siabsen/screens/login.dart';
import 'package:siabsen/screens/home.dart';
import 'package:siabsen/screens/requests.dart';
import 'package:siabsen/screens/attendance.dart';
import 'package:siabsen/screens/face_registration.dart';
import 'package:siabsen/screens/records.dart';
import 'package:siabsen/main.dart';

class TestSession extends Session {
  DateTime? fixedWibNow;
  @override
  DateTime get wibNow => fixedWibNow ?? super.wibNow;

  @override
  bool get signedIn => api.token != null && profile.isNotEmpty;
  @override
  Future<void> boot() async {
    ready = true;
    device = 'test-device';
  }

  TestSession(Api api) : super(api: api);
}

class AttendanceTestLocation extends GeolocatorPlatform {
  int reads = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) =>
      Stream.fromIterable([
        Position(
          latitude: ++reads == 1 ? -7 : -8,
          longitude: 110,
          timestamp: DateTime.now(),
          accuracy: 8,
          altitude: 0,
          altitudeAccuracy: 0,
          heading: 0,
          headingAccuracy: 0,
          speed: 0,
          speedAccuracy: 0,
        ),
      ]);
}

class RejectTokenStorage extends FlutterSecureStorage {
  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (key == 'token') {
      throw StateError('Storage unavailable');
    }
    await super.write(
      key: key,
      value: value,
      iOptions: iOptions,
      aOptions: aOptions,
      lOptions: lOptions,
      webOptions: webOptions,
      mOptions: mOptions,
      wOptions: wOptions,
    );
  }
}

Api loginApi() => Api(
  client: MockClient((r) async {
    if (r.url.path.endsWith('auth/login')) {
      return http.Response('{"token":"session-token"}', 200);
    }
    if (r.url.path.endsWith('/me')) {
      return http.Response(
        '{"data":{"name":"Pegawai Test","nip":"001-042"},"onboarding":{"enrolled":false,"provider_available":false}}',
        200,
      );
    }
    return http.Response('{}', 200);
  }),
);

void main() {
  test(
    'production default ignores a saved local server and clears its session',
    () async {
      FlutterSecureStorage.setMockInitialValues({
        'server': 'http://192.168.1.10:8766/api/v1',
        'token': 'local-only-token',
        'device': 'existing-device',
      });
      final api = Api(
        client: MockClient((_) async {
          fail('A local token must not be sent to production');
        }),
      );
      final session = Session(api: api);
      await session.boot();
      expect(api.base, 'https://siabsen.bkkjateng.co.id/api/v1');
      expect(api.token, isNull);
      expect(await session.storage.read(key: 'server'), isNull);
      expect(await session.storage.read(key: 'token'), isNull);
      expect(session.device, 'existing-device');
      session.dispose();
    },
  );

  testWidgets(
    'dashboard checks office radius automatically and shows eight shortcuts',
    (tester) async {
      tester.view.physicalSize = const Size(340, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var positionChecks = 0;
      var longitude = 110.40;
      const locationChannel = MethodChannel('flutter.baseflow.com/geolocator');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(locationChannel, (call) async {
        switch (call.method) {
          case 'isLocationServiceEnabled':
            return true;
          case 'checkPermission':
            return 2;
          case 'getCurrentPosition':
            positionChecks++;
            return {'latitude': -7.0, 'longitude': longitude, 'accuracy': 12.0};
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(locationChannel, null),
      );
      final session =
          TestSession(
              Api(
                client: MockClient((request) async {
                  final body =
                      request.url.path.endsWith('me/attendance-locations')
                      ? {
                          'data': [
                            {
                              'location': {
                                'latitude': -7,
                                'longitude': 110.405,
                                'radius_m': 100,
                              },
                            },
                            {
                              'location': {
                                'latitude': -7,
                                'longitude': 110.407,
                                'radius_m': 400,
                              },
                            },
                          ],
                        }
                      : {'data': []};
                  return http.Response(jsonEncode(body), 200);
                }),
              ),
            )
            ..profile = {
              'onboarding': {'registration_complete': true},
            };
      addTearDown(session.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          home: Scaffold(
            body: Dashboard(
              session: session,
              openRequests: () {},
              openHistory: () {},
              openCalendar: () {},
              openOvertime: () {},
              requestLocationPermissionOnce: () => true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(positionChecks, 1);
      expect(find.text('Clock In'), findsOneWidget);
      expect(find.text('Clock Out'), findsOneWidget);
      expect(find.text('Di luar radius'), findsOneWidget);
      expect(find.textContaining('Radius 100 m'), findsOneWidget);
      expect(find.textContaining('Jarak '), findsOneWidget);
      final grid = tester.widget<GridView>(find.byType(GridView));
      expect(
        (grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount,
        4,
      );
      expect(grid.childrenDelegate.estimatedChildCount, 8);
      expect(find.text('Absensi'), findsOneWidget);
      expect(find.text('Slip gaji'), findsNothing);
      expect(find.text('Menu'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-menu-icon')), findsOneWidget);
      await tester.tap(find.text('Menu'));
      await tester.pumpAndSettle();
      expect(find.text('Semua menu'), findsOneWidget);
      expect(find.text('Slip gaji'), findsOneWidget);
      expect(find.text('Dokumen'), findsOneWidget);
      await tester.tap(find.byTooltip('Tutup menu'));
      await tester.pumpAndSettle();

      longitude = 110.4035;
      await tester.tap(find.text('Periksa ulang'));
      await tester.pumpAndSettle();
      expect(positionChecks, 2);
      expect(find.text('Dalam radius'), findsOneWidget);
      expect(find.textContaining('Radius 400 m'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Satpam can clock out an active overnight shift on a day off', (
    tester,
  ) async {
    final session = TestSession(
      Api(
        client: MockClient((request) async {
          return http.Response(
            jsonEncode({
              'data': [],
              if (request.url.path.endsWith('/me/schedule'))
                'active_overnight_shift': {
                  'work_date': '2026-11-30',
                  'check_in_at': '2026-11-30T14:00:00Z',
                  'expires_at': '2026-12-01T14:00:00Z',
                },
            }),
            200,
          );
        }),
      ),
    )..fixedWibNow = DateTime.utc(2026, 12, 1, 7);
    addTearDown(session.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Dashboard(
            session: session,
            refreshVersion: 0,
            openRequests: () {},
            openHistory: () {},
            openCalendar: () {},
            openOvertime: () {},
            requestLocationPermissionOnce: () => false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Shift malam aktif'), findsOneWidget);
    expect(find.text('Senin, 30 November'), findsOneWidget);
    expect(
      tester
          .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '21.00'))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Clock Out'))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets(
    'dashboard shows recorded times and resets the clock buttons on a new WIB day',
    (tester) async {
      var stage = 0;
      final session = TestSession(
        Api(
          client: MockClient((request) async {
            final day = request.url.queryParameters['to'];
            final rows = request.url.path.endsWith('/me/schedule')
                ? [
                    {'start_time': '07:45:00', 'end_time': '16:00:00'},
                  ]
                : request.url.path.endsWith('/attendance/history') && stage > 0
                ? [
                    {
                      'work_date': '2026-11-30',
                      'check_in_at': '2026-11-29T18:20:00Z',
                      if (stage >= 2) 'check_out_at': '2026-11-30T09:00:00Z',
                    },
                  ]
                : [];
            if (stage == 3 &&
                request.url.path.endsWith('/attendance/history')) {
              expect(day, '2026-12-01');
            }
            return http.Response(jsonEncode({'data': rows}), 200);
          }),
        ),
      )..fixedWibNow = DateTime.utc(2026, 11, 30, 23, 59);
      addTearDown(session.dispose);

      Widget screen(int version) => MaterialApp(
        home: Scaffold(
          body: Dashboard(
            session: session,
            refreshVersion: version,
            openRequests: () {},
            openHistory: () {},
            openCalendar: () {},
            openOvertime: () {},
            requestLocationPermissionOnce: () => false,
          ),
        ),
      );

      Finder action(String label) => find.widgetWithText(FilledButton, label);
      bool enabled(String label) =>
          tester.widget<FilledButton>(action(label)).onPressed != null;
      await tester.pumpWidget(screen(0));
      await tester.pumpAndSettle();
      expect(enabled('Clock In'), isTrue);
      expect(enabled('Clock Out'), isTrue);

      stage = 1;
      await tester.pumpWidget(screen(1));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(OutlinedButton, '01.20'), findsOneWidget);
      expect(enabled('Clock Out'), isTrue);

      stage = 2;
      await tester.pumpWidget(screen(2));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(OutlinedButton, '01.20'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, '16.00'), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, '01.20'),
            )
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, '16.00'),
            )
            .onPressed,
        isNotNull,
      );

      stage = 3;
      session.fixedWibNow = DateTime.utc(2026, 12, 1);
      await tester.pumpWidget(screen(2));
      await tester.pumpAndSettle();
      expect(enabled('Clock In'), isTrue);
      expect(enabled('Clock Out'), isTrue);
      expect(find.widgetWithText(OutlinedButton, '01.20'), findsNothing);
      expect(find.widgetWithText(OutlinedButton, '16.00'), findsNothing);
    },
  );

  test('login uses the profile from the single server response', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final paths = <String>[];
    final session = Session(
      api: Api(
        client: MockClient((request) async {
          paths.add(request.url.path);
          final payload = jsonDecode(request.body) as Json;
          expect((payload['device'] as Map)['device_id'], isNotEmpty);
          return http.Response(
            jsonEncode({
              'token': 'session-token',
              'profile': {
                'data': {'id': 1, 'name': 'Pegawai Test'},
                'onboarding': {'registration_complete': true},
                'server_time': '2026-11-30T02:00:00Z',
              },
            }),
            200,
          );
        }),
      ),
    );
    addTearDown(session.dispose);
    await session.boot();
    await session.login('001-042', '001-042');
    expect(paths, [endsWith('/auth/login')]);
    expect(session.signedIn, isTrue);
    expect(session.registrationComplete, isTrue);
    expect(session.wibNow.hour, 9);
    expect(await session.storage.read(key: 'token'), 'session-token');
  });

  test('API timeout covers a server that has not sent headers', () async {
    final delayedResponse = Completer<http.Response>();
    final api = Api(client: MockClient((_) => delayedResponse.future));
    addTearDown(api.client.close);
    await expectLater(
      api.send('me', timeout: const Duration(milliseconds: 10)),
      throwsA(isA<ApiException>().having((error) => error.status, 'status', 0)),
    );
    delayedResponse.complete(http.Response('{}', 200));
  });

  test(
    'theme preferences reject invalid values and more than three colors',
    () {
      expect(AppPalette.decode(null).colors, [ThemeSwatch.cobalt.color]);
      expect(AppPalette.decode('red,cobalt,unknown').colors, [
        ThemeSwatch.cobalt.color,
      ]);
      expect(AppPalette.decode('red,wine,teal,cobalt').colors, [
        ThemeSwatch.cobalt.color,
      ]);
      expect(AppPalette.decode('cobalt,violet').gradient!.colors, [
        ThemeSwatch.cobalt.color,
        ThemeSwatch.violet.color,
      ]);
    },
  );

  testWidgets(
    'profile saves a three-color gradient and restores it after restart',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      FlutterSecureStorage.setMockInitialValues({});
      final session =
          TestSession(
              Api(
                client: MockClient(
                  (_) async => http.Response('{"data":[]}', 200),
                ),
              ),
            )
            ..profile = {
              'data': {'name': 'Pegawai Test'},
              'onboarding': {'enrolled': true},
            };
      session.api.token = 'test-token';
      addTearDown(session.dispose);

      await tester.pumpWidget(
        SEMARApp(key: const ValueKey('first'), session: session),
      );
      await tester.pumpAndSettle();
      expect(
        AppPalette.of(tester.element(find.byType(HomeScreen))).primary,
        ThemeSwatch.cobalt.color,
      );
      await tester.tap(find.text('Riwayat').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Profil').last);
      await tester.pumpAndSettle();
      expect(find.text('ID Pegawai'), findsOneWidget);
      expect(find.text('Beranda'), findsOneWidget);
      expect(find.text('Riwayat'), findsOneWidget);
      expect(find.byTooltip('Tutup profil'), findsOneWidget);
      await tester.ensureVisible(find.text('Tema aplikasi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tema aplikasi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('3 warna'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('#244DA3'));
      await tester.pumpAndSettle();
      Finder colorField(String label) => find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == label,
      );
      await tester.enterText(colorField('HEX'), '#B9E0FC');
      expect(tester.widget<TextField>(colorField('R')).controller!.text, '185');
      await tester.enterText(colorField('R'), '256');
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Pakai warna'),
            )
            .onPressed,
        isNull,
      );
      await tester.enterText(colorField('R'), '186');
      expect(
        tester.widget<TextField>(colorField('HEX')).controller!.text,
        '#BAE0FC',
      );
      await tester.ensureVisible(find.text('Pakai warna'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pakai warna'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan tema'));
      await tester.pumpAndSettle();
      expect(
        AppPalette.of(tester.element(find.byType(HomeScreen))).primary,
        const Color(0xffbae0fc),
      );
      await tester.tap(find.byTooltip('Tutup profil'));
      await tester.pumpAndSettle();
      expect(find.text('Riwayat Kehadiran'), findsOneWidget);

      await tester.pumpWidget(
        SEMARApp(key: const ValueKey('restart'), session: session),
      );
      await tester.pumpAndSettle();
      final restored = AppPalette.of(tester.element(find.byType(HomeScreen)));
      expect(restored.colors, [
        const Color(0xffbae0fc),
        ThemeSwatch.red.color,
        ThemeSwatch.raspberry.color,
      ]);
      expect(restored.gradient!.colors, restored.colors);
      expect(restored.onFill, Colors.white);
      expect(
        restored.fillGradient!.colors.first.computeLuminance(),
        lessThanOrEqualTo(.18334),
      );
    },
  );

  testWidgets(
    'employee directory sits between home and history and applies both filters',
    (tester) async {
      final queries = <Map<String, String>>[];
      final session = TestSession(
        Api(
          client: MockClient((request) async {
            if (request.url.path.endsWith('/directory/absent-today')) {
              return http.Response(
                '{"data":[{"id":34,"name":"Rani Putri","absence":{"type":"cuti","label":"Cuti Tahunan","start_date":"2026-12-21","end_date":"2026-12-22"}}]}',
                200,
              );
            }
            if (request.url.path.endsWith('/directory/employees/34')) {
              return http.Response(
                '{"data":{"id":34,"name":"Rani Putri","nip":"001-005","office_name":"Kantor Semarang",'
                '"email":"rani@example.test","phone":null}}',
                200,
              );
            }
            if (request.url.path.endsWith('/directory/employees/12')) {
              return http.Response(
                '{"data":{"id":12,"name":"Nadia Putri","position":"Analis","office_name":"Kantor Semarang","phone":"082352527777"}}',
                200,
              );
            }
            if (request.url.path.endsWith('/directory/filters')) {
              return http.Response(
                '{"offices":[{"id":4,"name":"KanKas Uji","code":"001001","type":"KK","branch_id":10,"active":true},{"id":1,"name":"Kantor Pusat","code":"000000","type":"KP"},{"id":2,"name":"Kantor Wilayah","code":"000001","type":"KW"}],"branches":[{"id":-1,"code":"000000","name":"Kantor Pusat"},{"id":-2,"code":"000001","name":"Kantor Wilayah"},{"id":10,"code":"001","name":"Kc. Semarang"},{"id":11,"code":"002","name":"Cabang Tanpa Kas"}],"work_units":["Divisi TI","Kantor Cabang","Area Kantor Wilayah","002002 - KanKas Sumber","Kantor Kas TPI"],"positions":["Analis"]}',
                200,
              );
            }
            if (request.url.path.endsWith('/directory/employees')) {
              queries.add(request.url.queryParameters);
              return http.Response(
                '{"data":[{"id":12,"name":"Nadia Putri","nip":"001-040","position":"Analis"}]}',
                200,
              );
            }
            return http.Response('{"data":[]}', 200);
          }),
        ),
      );
      addTearDown(session.dispose);
      await tester.pumpWidget(MaterialApp(home: HomeScreen(session: session)));
      await tester.pumpAndSettle();
      final tab = find.text('Karyawan');
      expect(
        tester.getCenter(tab).dx,
        greaterThan(tester.getCenter(find.text('Beranda')).dx),
      );
      expect(
        tester.getCenter(tab).dx,
        lessThan(tester.getCenter(find.text('Riwayat')).dx),
      );
      final requests = tester.getCenter(find.text('Pengajuan')).dx;
      final beranda = tester.getCenter(find.text('Beranda')).dx;
      final profile = tester.getCenter(find.text('Profil')).dx;
      expect(requests, closeTo((beranda + profile) / 2, 1));
      expect(tester.getCenter(tab).dx, lessThan(requests));
      expect(requests, lessThan(tester.getCenter(find.text('Riwayat')).dx));
      expect(queries, isEmpty);
      await tester.tap(tab);
      await tester.pumpAndSettle();
      expect(find.text('Nadia Putri'), findsOneWidget);
      expect(find.text('Tidak hadir hari ini'), findsOneWidget);
      await tester.tap(find.text('Rani Putri'));
      await tester.pumpAndSettle();
      expect(find.text('Cuti Tahunan'), findsOneWidget);
      await tester.tap(find.text('Lihat profil'));
      await tester.pumpAndSettle();
      expect(find.text('Detail pegawai'), findsOneWidget);
      expect(find.text('rani@example.test'), findsOneWidget);
      expect(find.byTooltip('Email'), findsOneWidget);
      expect(find.byTooltip('Telepon'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nadia Putri'));
      await tester.pumpAndSettle();
      expect(find.text('Detail pegawai'), findsOneWidget);
      expect(find.text('Kantor Semarang'), findsOneWidget);
      expect(find.byTooltip('Email'), findsNothing);
      for (final label in ['Telepon', 'WhatsApp']) {
        expect(
          find.descendant(
            of: find.byTooltip(label),
            matching: find.byType(SvgPicture),
          ),
          findsOneWidget,
        );
      }
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('NIP 001-040 · Analis'), findsNothing);

      await tester.tap(find.byTooltip('Filter cabang, unit kerja dan jabatan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Semua cabang'));
      await tester.pumpAndSettle();
      final officeSearch = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.hintText == 'Cari kode atau cabang',
      );
      await tester.enterText(officeSearch, 'Semarang');
      await tester.pumpAndSettle();
      await tester.tap(find.text('001 \u00b7 Kc. Semarang').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Semua unit / kantor kas'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('001001 \u00b7 KanKas Uji').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Semua jabatan'));
      await tester.pumpAndSettle();
      final roleSearch = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.hintText == 'Cari jabatan',
      );
      await tester.enterText(roleSearch, 'Ana');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Analis').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Terapkan'));
      await tester.pumpAndSettle();
      expect(queries.last['branch_id'], '10');
      expect(queries.last['office_id'], '4');
      expect(queries.last['position'], 'Analis');

      Future<void> chooseBranch(String current, String next) async {
        await tester.tap(
          find.byTooltip('Filter cabang, unit kerja dan jabatan'),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(current));
        await tester.pumpAndSettle();
        await tester.tap(find.text(next).last);
        await tester.pumpAndSettle();
      }

      await chooseBranch(
        '001 \u00b7 Kc. Semarang',
        '002 \u00b7 Cabang Tanpa Kas',
      );
      final disabledCash = tester.widget<OutlinedButton>(
        find
            .ancestor(
              of: find.text('Tidak ada pilihan'),
              matching: find.byType(OutlinedButton),
            )
            .first,
      );
      expect(disabledCash.onPressed, isNull);
      await tester.tap(find.text('Terapkan'));
      await tester.pumpAndSettle();
      expect(queries.last['branch_id'], '11');
      expect(queries.last.containsKey('office_id'), isFalse);

      await chooseBranch('002 \u00b7 Cabang Tanpa Kas', 'Kantor Pusat');
      await tester.tap(find.text('Semua unit / kantor kas'));
      await tester.pumpAndSettle();
      expect(find.text('Kantor Cabang'), findsNothing);
      expect(find.text('Area Kantor Wilayah'), findsNothing);
      expect(find.text('002002 - KanKas Sumber'), findsNothing);
      expect(find.text('Kantor Kas TPI'), findsNothing);
      expect(find.text('001001 \u00b7 KanKas Uji'), findsNothing);
      await tester.tap(find.text('Divisi TI'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Terapkan'));
      await tester.pumpAndSettle();
      expect(queries.last['branch_id'], '-1');
      expect(queries.last['work_unit'], 'Divisi TI');

      await chooseBranch('Kantor Pusat', 'Kantor Wilayah');
      expect(
        tester
            .widget<OutlinedButton>(
              find
                  .ancestor(
                    of: find.text('Tidak ada pilihan'),
                    matching: find.byType(OutlinedButton),
                  )
                  .first,
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Terapkan'));
      await tester.pumpAndSettle();
      expect(queries.last['branch_id'], '-2');
      expect(queries.last.containsKey('work_unit'), isFalse);
    },
  );

  testWidgets(
    'history applies a combined month and year filter and lists all days',
    (tester) async {
      final periods = <String>[];
      final session = TestSession(
        Api(
          client: MockClient((request) async {
            if (request.url.path.endsWith('attendance/history')) {
              periods.add(request.url.queryParameters['from']!);
              if (periods.last == '2025-01-01') {
                return http.Response(
                  '{"data":[{"work_date":"2025-01-04","employee_snapshot":{"office_name":"Kantor Pusat"}}]}',
                  200,
                );
              }
            }
            if (request.url.path.endsWith('/calendar')) {
              return http.Response(
                '{"data":[{"date":"2025-01-01","name":"Tahun Baru"}]}',
                200,
              );
            }
            return http.Response('{"data":[]}', 200);
          }),
        ),
      )..fixedWibNow = DateTime.utc(2026, 11, 30);
      addTearDown(session.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          home: Scaffold(
            body: RecordsBody(session: session, kind: 'history'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, 'November 2026'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Tahun sebelumnya'));
      await tester.tap(find.widgetWithText(TextButton, 'Jan'));
      await tester.pumpAndSettle();
      expect(periods, ['2026-11-01']);
      await tester.tap(find.text('Terapkan'));
      await tester.pumpAndSettle();
      expect(periods.last, '2025-01-01');
      expect(find.text('Rab, 01 Jan'), findsOneWidget);
      expect(find.text('Jum, 31 Jan'), findsOneWidget);
      expect(find.text('Kantor Pusat'), findsOneWidget);
      expect(find.text('Tahun Baru'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Sab, 04 Jan')).dy,
        lessThan(tester.getTopLeft(find.text('Kantor Pusat')).dy),
      );
      final saturday = tester.widget<Text>(find.text('Sab, 04 Jan'));
      final sunday = tester.widget<Text>(find.text('Min, 05 Jan'));
      final holiday = tester.widget<Text>(find.text('Rab, 01 Jan'));
      expect(saturday.style?.color, const Color(0xff5176a4));
      expect(sunday.style?.color, const Color(0xffaa5662));
      expect(holiday.style?.color, sunday.style?.color);
      final requestCount = periods.length;
      await tester.tap(find.widgetWithText(OutlinedButton, 'Januari 2025'));
      await tester.pumpAndSettle();
      for (var step = 0; step < 3; step++) {
        await tester.tap(find.byTooltip('Tahun berikutnya'));
        await tester.pump();
      }
      await tester.tap(find.widgetWithText(TextButton, 'Feb'));
      await tester.tap(find.text('Terapkan'));
      await tester.pumpAndSettle();
      expect(periods.length, requestCount);
      expect(
        find.widgetWithText(OutlinedButton, 'Februari 2028'),
        findsOneWidget,
      );
      expect(find.text('Sel, 29 Feb'), findsOneWidget);
      expect(find.textContaining('30 Feb'), findsNothing);
      expect(find.text('-'), findsNWidgets(58));
    },
  );

  testWidgets(
    'history labels outside-schedule records and only flags counted days',
    (tester) async {
      final session = TestSession(
        Api(
          client: MockClient((request) async {
            if (request.url.path.endsWith('/attendance/period')) {
              return http.Response(
                '{"data":{"from":"2026-11-21","to":"2026-12-20"}}',
                200,
              );
            }
            if (request.url.path.endsWith('/attendance/summary')) {
              return http.Response(
                jsonEncode({
                  'data': {'no_clock_out': 1},
                  'dates': {
                    'no_clock_out': ['2026-11-23'],
                  },
                  'day_statuses': {
                    '2026-11-21': 'off_schedule',
                    '2026-11-23': 'attendance_days',
                    '2026-11-24': 'cuti',
                    '2026-11-25': 'sakit',
                  },
                  'day_requests': {
                    '2026-11-24': {
                      'label': 'Cuti tahunan',
                      'reason': 'Acara keluarga',
                    },
                    '2026-11-25': {
                      'label': 'Sakit dengan surat',
                      'reason': 'Pemulihan',
                    },
                  },
                }),
                200,
              );
            }
            if (request.url.path.endsWith('/attendance/history')) {
              return http.Response(
                jsonEncode({
                  'data': [
                    {
                      'work_date': '2026-11-21',
                      'check_in_at': '2026-11-21T00:45:00Z',
                      'early_minutes': 12,
                    },
                    {
                      'work_date': '2026-11-23',
                      'check_in_at': '2026-11-23T00:41:00Z',
                    },
                  ],
                }),
                200,
              );
            }
            return http.Response('{"data":[]}', 200);
          }),
        ),
      )..fixedWibNow = DateTime.utc(2026, 11, 30);
      addTearDown(session.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          home: Scaffold(
            body: RecordsBody(session: session, kind: 'history'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Di luar jadwal'), findsOneWidget);
      expect(find.text('07.45'), findsOneWidget);
      expect(find.text('Cuti disetujui'), findsOneWidget);
      expect(find.text('Sakit disetujui'), findsOneWidget);
      expect(find.text('Cuti tahunan'), findsNothing);
      expect(find.text('Acara keluarga'), findsNothing);
      expect(find.text('Sakit dengan surat'), findsNothing);
      expect(find.text('Pemulihan'), findsNothing);
      expect(
        tester.getCenter(find.text('Cuti').first).dx,
        greaterThan(tester.getCenter(find.text('Late Clock In')).dx),
      );
      expect(
        tester.getCenter(find.text('Sakit').first).dx,
        greaterThan(tester.getCenter(find.text('No Clock Out').first).dx),
      );
      expect(find.text('No Clock Out'), findsNWidgets(2));
      expect(find.textContaining('12 mnt'), findsNothing);
      final attendanceCard = find.widgetWithText(InkWell, 'Kehadiran');
      expect(
        find.descendant(of: attendanceCard, matching: find.text('1')),
        findsOneWidget,
      );
      await tester.tap(attendanceCard);
      await tester.pumpAndSettle();
      expect(find.text('23 November 2026'), findsOneWidget);
      expect(find.text('21 November 2026'), findsNothing);
      expect(find.text('24 November 2026'), findsNothing);
      expect(find.text('Ajukan'), findsNothing);
      await tester.tap(find.widgetWithText(TextButton, 'Tutup'));
      await tester.pumpAndSettle();

      for (final (label, date) in [
        ('Cuti', '24 November 2026'),
        ('Sakit', '25 November 2026'),
      ]) {
        final card = find.widgetWithText(InkWell, label).first;
        expect(
          find.descendant(of: card, matching: find.text('1')),
          findsOneWidget,
        );
        await tester.tap(card);
        await tester.pumpAndSettle();
        expect(find.text(date), findsOneWidget);
        expect(find.text('Ajukan'), findsNothing);
        await tester.tap(find.widgetWithText(TextButton, 'Tutup'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Cuti disetujui'));
      await tester.pumpAndSettle();
      expect(find.text('Cuti tahunan'), findsOneWidget);
      expect(find.text('Acara keluarga'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sakit disetujui'));
      await tester.pumpAndSettle();
      expect(find.text('Sakit dengan surat'), findsOneWidget);
      expect(find.text('Pemulihan'), findsOneWidget);
    },
  );

  testWidgets('history summary opens an absence request for the selected day', (
    tester,
  ) async {
    final session = TestSession(
      Api(
        client: MockClient((request) async {
          if (request.url.path.endsWith('/attendance/summary')) {
            expect(request.url.queryParameters['include_dates'], '1');
            return http.Response(
              '{"data":{"absent":1},"dates":{"absent":["2026-11-24"]}}',
              200,
            );
          }
          return http.Response('{"data":[]}', 200);
        }),
      ),
    )..fixedWibNow = DateTime.utc(2026, 11, 30);
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: Scaffold(
          body: RecordsBody(session: session, kind: 'history'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Absent'));
    await tester.pumpAndSettle();
    expect(find.text('24 November 2026'), findsOneWidget);
    await tester.tap(find.text('Ajukan'));
    await tester.pumpAndSettle();
    expect(find.text('Pengajuan Absensi'), findsOneWidget);
    expect(find.text('24 Nov 2026'), findsOneWidget);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Keduanya'))
          .selected,
      isTrue,
    );
  });

  testWidgets(
    'history shows an early clock out without replacing data during a refresh',
    (tester) async {
      final pending = Completer<http.Response>();
      var historyRequests = 0;
      final session = TestSession(
        Api(
          client: MockClient((request) async {
            if (request.url.path.endsWith('/attendance/summary')) {
              return http.Response(
                '{"data":{"absent":3,"early_clock_out":2}}',
                200,
              );
            }
            if (request.url.path.endsWith('/attendance/history/14/evidence')) {
              return http.Response(
                '{"data":[{"id":41,"action":"check-in","effective":true,"latitude":-7.001,"longitude":110.4,"photo_available":false},{"id":42,"action":"check-out","effective":true,"latitude":-7.002,"longitude":110.4,"photo_available":false},{"id":43,"action":"check-in","effective":false,"server_time":"2026-11-01T02:00:00Z","latitude":-7.003,"longitude":110.4,"photo_available":false}]}',
                200,
              );
            }
            if (request.url.path.endsWith('/requests')) {
              expect(request.url.queryParameters['type'], 'izin');
              expect(request.url.queryParameters['status'], 'approved');
              return http.Response('{"data":[]}', 200);
            }
            historyRequests++;
            if (historyRequests > 1) return pending.future;
            return http.Response(
              jsonEncode({
                'data': [
                  {
                    'work_date': '2026-11-01',
                    'id': 14,
                    'status': 'hadir',
                    'check_in_at': '2026-11-30T00:45:00Z',
                    'check_out_at': '2026-11-30T08:30:00Z',
                    'early_minutes': 30,
                  },
                ],
              }),
              200,
            );
          }),
        ),
      )..fixedWibNow = DateTime.utc(2026, 11, 30);
      addTearDown(session.dispose);
      Widget screen(int version) => MaterialApp(
        home: Scaffold(
          body: RecordsBody(
            session: session,
            kind: 'history',
            refreshVersion: version,
          ),
        ),
      );
      await tester.pumpWidget(screen(0));
      await tester.pumpAndSettle();
      expect(find.text('Absent'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      final badge = find.text('Early Clock Out · 30 mnt');
      expect(badge, findsOneWidget);
      await tester.tap(badge);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Early Clock Out'),
        ),
        findsOneWidget,
      );
      expect(find.text('30 menit'), findsOneWidget);
      expect(find.text('-7.001, 110.4'), findsOneWidget);
      expect(find.text('-7.002, 110.4'), findsOneWidget);
      expect(
        find.text('Foto tidak tersedia untuk transaksi ini.'),
        findsNWidgets(2),
      );
      final additionalEvents = find.text('Transaksi tambahan');
      await tester.ensureVisible(additionalEvents);
      await tester.tap(additionalEvents);
      await tester.pumpAndSettle();
      expect(find.text('-7.003, 110.4'), findsOneWidget);
      Navigator.of(tester.element(find.text('30 menit'))).pop();
      await tester.pumpAndSettle();

      await tester.pumpWidget(screen(1));
      await tester.pump();
      expect(badge, findsOneWidget);
      expect(find.byType(BouncingDots), findsNothing);
      pending.complete(http.Response('{"data":[]}', 200));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'the account header fills its space and the dashboard curve retracts when scrolled',
    (tester) async {
      tester.view.physicalSize = const Size(390, 550);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var profileRequests = 0;
      final session =
          TestSession(
              Api(
                client: MockClient((request) async {
                  if (request.url.path.endsWith('/me')) profileRequests++;
                  return http.Response('{"data":[]}', 200);
                }),
              ),
            )
            ..profile = {
              'data': {'name': 'Pegawai Test'},
              'onboarding': {'enrolled': true},
            };
      addTearDown(session.dispose);
      final palette = AppPalette([
        ThemeSwatch.red.color,
        ThemeSwatch.sunset.color,
        ThemeSwatch.violet.color,
      ]);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(palette),
          home: HomeScreen(session: session),
        ),
      );
      await tester.pumpAndSettle();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(profileRequests, 0);
      expect(find.text('Kehadiran hari ini'), findsOneWidget);

      final header = find.byType(PaletteHeaderBackground);
      expect(tester.getSize(header).width, 390);
      expect(tester.getSize(header).height, greaterThanOrEqualTo(68));
      final background = tester.widget<DecoratedBox>(
        find.descendant(of: header, matching: find.byType(DecoratedBox)),
      );
      expect(
        (background.decoration as BoxDecoration).gradient!.colors,
        palette.gradient!.colors,
      );

      final curve = find.byKey(const ValueKey('dashboard-header-curve'));
      expect(tester.getSize(curve).height, 108);
      final shortcuts = find.descendant(
        of: find.byType(Dashboard),
        matching: find.byType(GridView),
      );
      expect(tester.widget<GridView>(shortcuts).padding, EdgeInsets.zero);
      final menu = find.byKey(const ValueKey('floating-bottom-menu'));
      final menuPosition = tester.getRect(menu);
      final dashboard = find
          .descendant(
            of: find.byType(Dashboard),
            matching: find.byType(ListView),
          )
          .first;
      await tester.drag(dashboard, const Offset(0, -240));
      await tester.pumpAndSettle();
      expect(tester.getSize(curve).height, 16);
      expect(tester.getRect(menu), menuPosition);
      expect(find.text('Pegawai Test'), findsWidgets);
      await tester.drag(dashboard, const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(tester.getSize(curve).height, 108);

      await tester.tap(find.text('Riwayat'));
      await tester.pumpAndSettle();
      final historyHeader = tester.widget<AppBar>(find.byType(AppBar));
      expect(historyHeader.backgroundColor, panel);
      expect(find.byType(PaletteHeaderBackground), findsNothing);

      await tester.tap(find.text('Pengajuan'));
      await tester.pumpAndSettle();
      final requestHeader = tester.widget<AppBar>(find.byType(AppBar));
      expect(requestHeader.backgroundColor, panel);
      expect(requestHeader.toolbarHeight, historyHeader.toolbarHeight);
      expect(
        (requestHeader.title as Text).style,
        (historyHeader.title as Text).style,
      );
      await tester.tap(find.text('Profil'));
      await tester.pumpAndSettle();
      final profileHeader = tester.widget<AppBar>(find.byType(AppBar));
      expect(profileHeader.flexibleSpace, isA<PaletteHeaderBackground>());
      expect(profileHeader.systemOverlayStyle, palette.headerOverlay);
    },
  );

  test(
    'API preserves employee ID and returns useful validation messages',
    () async {
      final api = Api(
        base: 'https://test.invalid/api/v1',
        client: MockClient((r) async {
          expect(r.url.path, '/api/v1/auth/login');
          expect(jsonDecode(r.body)['login'], '001-042');
          return http.Response(
            jsonEncode({
              'errors': {
                'login': ['ID tidak valid.'],
              },
            }),
            422,
          );
        }),
      );
      await expectLater(
        api.send(
          'auth/login',
          method: 'POST',
          body: {'login': '001-042', 'password': '001-042'},
        ),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            'ID tidak valid.',
          ),
        ),
      );
    },
  );

  test('API sends bearer token and idempotency key', () async {
    final api = Api(
      base: 'https://test.invalid/api/v1',
      client: MockClient((r) async {
        expect(r.headers['Authorization'], 'Bearer session-token');
        expect(r.headers['Idempotency-Key'], 'unique');
        return http.Response('{"data":{"id":1}}', 200);
      }),
    )..token = 'session-token';
    expect(
      (await api.send(
        'requests',
        method: 'POST',
        body: {},
        key: 'unique',
      ))['data']['id'],
      1,
    );
  });

  test(
    'multipart preserves attachment name and nested request details',
    () async {
      final directory = await Directory.systemTemp.createTemp('siabsen-test-');
      try {
        final file = File('${directory.path}/cached.pdf');
        await file.writeAsString('%PDF-1.4 sample');
        final api = Api(
          base: 'https://test.invalid/api/v1',
          client: MockClient((request) async {
            expect(
              request.headers['content-type'],
              contains('multipart/form-data'),
            );
            expect(request.body, contains('filename="surat.pdf"'));
            expect(request.body, contains('name="details[start_time]"'));
            return http.Response('{"data":{"id":1}}', 200);
          }),
        );
        await api.send(
          'requests',
          method: 'POST',
          body: {
            'details': {'start_time': '10:00'},
          },
          attachment: file.path,
          attachmentName: 'surat.pdf',
          key: 'test-upload',
        );
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );

  test('paginated lists include following pages', () async {
    final api = Api(
      base: 'https://test.invalid/api/v1',
      client: MockClient((request) async {
        final page =
            int.tryParse(request.url.queryParameters['page'] ?? '1') ?? 1;
        return http.Response(
          jsonEncode({
            'data': [
              {'id': page},
            ],
            'last_page': 2,
          }),
          200,
        );
      }),
    );
    expect((await api.list('requests')).map((r) => r['id']), [1, 2]);
  });

  test('expired bearer session triggers authentication callback', () async {
    var expired = false;
    final api =
        Api(
            base: 'https://test.invalid/api/v1',
            client: MockClient(
              (_) async => http.Response('{"message":"Unauthenticated"}', 401),
            ),
          )
          ..token = 'expired'
          ..onUnauthorized = () => expired = true;
    await expectLater(api.send('me'), throwsA(isA<ApiException>()));
    expect(expired, isTrue);
  });

  testWidgets(
    'unconfigured face service does not pretend to verify or request camera',
    (tester) async {
      final session = TestSession(Api());
      session.profile = {
        'data': {'name': 'Pegawai Test'},
        'onboarding': {'enrolled': false, 'provider_available': false},
      };
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          home: AttendanceScreen(session: session, enrollment: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Layanan wajah belum aktif'), findsOneWidget);
      expect(find.text('Kembali ke beranda'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unavailable face verification opens an attendance correction request',
    (tester) async {
      final session = TestSession(Api());
      session.profile = {
        'data': {'name': 'Pegawai Test'},
        'onboarding': {
          'registration_complete': true,
          'provider_available': false,
        },
      };
      await tester.pumpWidget(
        MaterialApp(home: AttendanceScreen(session: session)),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Pendaftaran wajah Anda sudah tercatat'),
        findsOneWidget,
      );
      await tester.tap(find.text('Ajukan absensi'));
      await tester.pumpAndSettle();

      expect(find.text('Pengajuan Absensi'), findsOneWidget);
      expect(find.text('Tanggal presensi *'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'clock screens show radius above the camera and a single matching action',
    (tester) async {
      final session = TestSession(Api());
      session.profile = {
        'onboarding': {
          'registration_complete': true,
          'photo_matching_available': true,
        },
      };

      for (final checkout in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            home: AttendanceScreen(
              key: ValueKey(checkout),
              session: session,
              checkout: checkout,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final radius = find.text('Lokasi belum tersedia');
        final camera = find.byIcon(Icons.camera_alt_outlined);
        final action = find.byType(FilledButton);
        expect(action, findsOneWidget);
        expect(
          find.descendant(
            of: action,
            matching: find.text(checkout ? 'Clock Out' : 'Clock In'),
          ),
          findsOneWidget,
        );
        expect(
          tester.getTopLeft(radius).dy,
          lessThan(tester.getTopLeft(camera).dy),
        );
        expect(
          tester.getTopLeft(camera).dy,
          lessThan(tester.getTopLeft(action).dy),
        );
        expect(find.byType(CheckboxListTile), findsNothing);
        expect(find.byIcon(Icons.cameraswitch_outlined), findsNothing);
        expect(find.text('Lihat lokasi kantor di peta'), findsNothing);
      }
    },
  );

  testWidgets('clock out discards the office fix after going to background', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final messenger = tester.binding.defaultBinaryMessenger;
    const cameraChannel = MethodChannel('plugins.flutter.io/camera');
    messenger.setMockMethodCallHandler(cameraChannel, (_) async => []);
    addTearDown(() => messenger.setMockMethodCallHandler(cameraChannel, null));
    final previous = GeolocatorPlatform.instance;
    final gps = AttendanceTestLocation();
    GeolocatorPlatform.instance = gps;
    addTearDown(() => GeolocatorPlatform.instance = previous);
    final actions = <dynamic>[];
    var challenges = 0;
    final session =
        TestSession(
            Api(
              client: MockClient((request) async {
                if (request.url.path.endsWith('/attendance/challenges')) {
                  final data = jsonDecode(request.body) as Json;
                  actions.add(data['action']);
                  return http.Response(
                    jsonEncode({
                      'challenge_id': 'challenge-${++challenges}',
                      'issued_at': DateTime.now().toUtc().toIso8601String(),
                    }),
                    200,
                  );
                }

                return http.Response(
                  jsonEncode({
                    'data': [
                      {
                        'location': {
                          'name': 'Kantor Pusat',
                          'latitude': -7,
                          'longitude': 110,
                          'radius_m': 99,
                        },
                        'permissions': {'allow_check_out': true},
                      },
                    ],
                  }),
                  200,
                );
              }),
            ),
          )
          ..profile = {
            'onboarding': {
              'registration_complete': true,
              'photo_matching_available': true,
            },
          };
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(home: AttendanceScreen(session: session, checkout: true)),
    );
    await tester.pumpAndSettle();
    for (var frame = 0; frame < 5; frame++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }

    expect(
      find.textContaining('Dalam radius'),
      findsOneWidget,
      reason: tester
          .widgetList<Text>(find.byType(Text))
          .map((text) => text.data)
          .join(' | '),
    );
    expect(gps.reads, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    for (var frame = 0; frame < 5; frame++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }

    expect(find.textContaining('Dalam radius'), findsNothing);
    expect(find.textContaining('Di luar radius'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    expect(gps.reads, 2);
    expect(challenges, 2);
    expect(actions, ['check-out', 'check-out']);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'registered mobile photo is not presented as biometric verification',
    (tester) async {
      final session = TestSession(Api());
      session.profile = {
        'data': {'name': 'Pegawai Test'},
        'onboarding': {
          'enrolled': false,
          'registration_complete': true,
          'requires_registration': false,
          'status': 'photo_registered',
          'provider_available': false,
        },
      };
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          home: FaceRegistrationScreen(session: session),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Foto wajah sudah terdaftar'), findsOneWidget);
      expect(
        find.textContaining(
          'pemeriksaan wajah hidup untuk absensi belum aktif',
        ),
        findsOneWidget,
      );
      expect(find.text('Ambil foto wajah'), findsNothing);
      expect(session.faceReady, isFalse);
      expect(session.requiresFaceRegistration, isFalse);
      final reregister = find.text('Daftarkan ulang wajah');
      await tester.ensureVisible(reregister);
      await tester.tap(reregister);
      await tester.pumpAndSettle();
      expect(find.text('Ambil foto wajah baru'), findsOneWidget);
      expect(
        find.text('Foto lama berlaku sampai foto baru berhasil disimpan.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'server registration acknowledgement immediately completes onboarding',
    () {
      final session = TestSession(Api());
      session.profile = {
        'data': {'name': 'Pegawai Test'},
        'onboarding': {'requires_registration': true},
      };
      session.promptEnrollment = true;
      var notifications = 0;
      session.addListener(() => notifications++);
      session.acceptFaceRegistration({
        'registration_complete': true,
        'requires_registration': false,
        'enrolled': false,
        'status': 'photo_registered',
      });
      expect(session.requiresFaceRegistration, isFalse);
      expect(session.promptEnrollment, isFalse);
      expect(session.faceReady, isFalse);
      expect(notifications, 1);
      session.dispose();
    },
  );

  test('calendar dates use authoritative server time in WIB', () async {
    final session = Session(
      api: Api(
        client: MockClient(
          (_) async => http.Response(
            '{"data":{"name":"Pegawai Test"},"server_time":"2029-12-31T18:30:00Z"}',
            200,
          ),
        ),
      ),
    );
    await session.refresh();
    expect(session.wibNow.year, 2030);
    expect(session.wibNow.month, 1);
    expect(session.wibNow.day, 1);
    expect(session.wibNow.hour, 1);
    session.dispose();
  });

  testWidgets(
    'admin face reset requires registration after short background and closes old routes',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      var profileRequests = 0;
      final session = TestSession(
        Api(
          client: MockClient((request) async {
            if (request.url.path.endsWith('/me')) {
              profileRequests++;
              return http.Response(
                jsonEncode({
                  'data': {'name': 'Pegawai Test'},
                  'onboarding': {
                    'registration_complete': false,
                    'requires_registration': true,
                    'provider_available': false,
                  },
                }),
                200,
              );
            }
            return http.Response('{}', 200);
          }),
        ),
      )..ready = true;
      session.api.token = 'test-token';
      session.profile = {
        'data': {'name': 'Pegawai Test'},
        'onboarding': {
          'registration_complete': true,
          'requires_registration': false,
        },
      };
      addTearDown(session.dispose);
      await tester.pumpWidget(SEMARApp(session: session));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      final navigator = Navigator.of(tester.element(find.byType(HomeScreen)));
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Halaman lama')),
        ),
      );
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(profileRequests, 1);
      expect(find.text('Halaman lama'), findsNothing);
      expect(find.text('Daftarkan wajah Anda'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'first login requires mobile camera registration even without a face provider',
    (tester) async {
      final session = TestSession(Api())..ready = true;
      session.api.token = 'test-token';
      session.profile = {
        'data': {'name': 'Pegawai Test'},
        'onboarding': {
          'enrolled': false,
          'provider_available': false,
          'requires_registration': true,
        },
      };
      await tester.pumpWidget(SEMARApp(session: session));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsNothing);
      expect(find.text('Daftarkan wajah Anda'), findsOneWidget);
      expect(tester.widget<PopScope>(find.byType(PopScope)).canPop, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'face registration keeps the register action visible on different phone sizes',
    (tester) async {
      final session = TestSession(Api())..ready = true;
      session.profile = {
        'data': {'name': 'Pegawai Test'},
        'onboarding': {'requires_registration': true},
      };
      addTearDown(session.dispose);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final size in [
        const Size(320, 640),
        const Size(390, 844),
        const Size(430, 932),
        const Size(640, 360),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme(),
            home: FaceRegistrationScreen(
              key: ValueKey(size),
              session: session,
              requiredEnrollment: true,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Daftarkan wajah Anda'), findsOneWidget);
        expect(
          find.text(
            'Hadapkan wajah ke kamera depan. Pastikan pencahayaan cukup dan wajah tidak tertutup.',
          ),
          findsOneWidget,
        );
        final button = find.widgetWithText(FilledButton, 'Daftarkan');
        expect(button, findsOneWidget);
        expect(tester.getRect(button).bottom, lessThanOrEqualTo(size.height));
        expect(tester.getRect(button).top, greaterThan(0));
        expect(tester.getRect(button).left, greaterThanOrEqualTo(0));
        expect(tester.getRect(button).right, lessThanOrEqualTo(size.width));
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'face registration keeps the password visible on a compact screen',
    (tester) async {
      final session = TestSession(Api())..ready = true;
      addTearDown(session.dispose);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);

      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          home: FaceRegistrationScreen(session: session, reregister: true),
        ),
      );
      await tester.pumpAndSettle();

      final password = find.widgetWithText(TextField, 'Kata sandi saat ini');
      expect(password.hitTestable(), findsOneWidget);
      expect(find.text('Ambil foto wajah baru').hitTestable(), findsOneWidget);
      expect(
        find.text('Foto lama berlaku sampai foto baru berhasil disimpan.'),
        findsNothing,
      );
      expect(
        find.widgetWithText(FilledButton, 'Daftarkan ulang').hitTestable(),
        findsOneWidget,
      );

      await tester.tap(password);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      expect(password.hitTestable(), findsOneWidget);
      expect(tester.getRect(password).bottom, lessThanOrEqualTo(308));
      await tester.enterText(password, 'kata-sandi-uji');
      expect(
        tester.widget<TextField>(password).controller?.text,
        'kata-sandi-uji',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'calendar shows approved leave and selecting a day reuses loaded data',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var count = 0;
      final now = DateTime.now().toUtc().add(const Duration(hours: 7));
      final day = dateKey(now);
      final session = TestSession(
        Api(
          client: MockClient((r) async {
            count++;
            final rows = r.url.path.endsWith('requests')
                ? [
                    {
                      'type': 'cuti',
                      'status': 'approved',
                      'start_date': day,
                      'end_date': day,
                      'reason': 'Acara keluarga',
                    },
                  ]
                : r.url.path.endsWith('schedule')
                ? [
                    {
                      'name': 'Jam kerja',
                      'work_date': day,
                      'start_time': '07:45:00',
                      'end_time': '16:00:00',
                    },
                  ]
                : [];
            return http.Response(jsonEncode({'data': rows}), 200);
          }),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          home: Scaffold(
            body: RecordsBody(session: session, kind: 'calendar'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Cuti disetujui'), findsOneWidget);
      expect(find.text('Jam kerja'), findsOneWidget);
      final initial = count;
      await tester.tap(find.text(now.day == 1 ? '2' : '1').first);
      await tester.pumpAndSettle();
      expect(count, initial);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('calendar shows leave and birthdays for the selected date', (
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
                if (request.url.path.endsWith('/directory/employees/1/photo')) {
                  return http.Response.bytes(
                    base64Decode(
                      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
                    ),
                    200,
                  );
                }
                if (request.url.path.endsWith('/directory/employees/2/photo')) {
                  return http.Response('Not found', 404);
                }
                if (request.url.path.endsWith('/calendar/people')) {
                  expect(request.url.queryParameters['month'], '2026-12');
                  return http.Response(
                    '{"data":{"leaves":[{"id":1,"name":"Pegawai Cuti","photo_path":"directory/employees/1/photo?size=avatar&v=1","start_date":"2026-12-17","end_date":"2026-12-18"}],'
                    '"birthdays":[{"id":2,"name":"Pegawai Ulang Tahun","photo_path":"directory/employees/2/photo?size=avatar&v=1","date":"2026-12-18"}],"birthdays_available":true}}',
                    200,
                  );
                }
                return http.Response('{"data":[]}', 200);
              }),
            ),
          )
          ..fixedWibNow = DateTime.utc(2026, 12, 17, 3)
          ..profile = {
            'data': {'name': 'Pegawai Test'},
            'onboarding': {'enrolled': true},
          };
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: HomeScreen(session: session),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kalender'));
    await tester.pumpAndSettle();
    final calendarGrid = find.byType(GridView);
    expect(tester.widget<GridView>(calendarGrid).padding, EdgeInsets.zero);
    final agendaButton = find.byKey(const ValueKey('floating-agenda-button'));
    final bottomMenu = find.byKey(const ValueKey('floating-bottom-menu'));
    final buttonPosition = tester.getRect(agendaButton);
    final menuPosition = tester.getRect(bottomMenu);
    expect(buttonPosition.bottom, lessThan(menuPosition.top));
    await tester.ensureVisible(find.text('Cuti (1)'));
    await tester.tap(find.text('Cuti (1)'));
    await tester.pumpAndSettle();
    final leaveTile = find.widgetWithText(ListTile, 'Pegawai Cuti');
    expect(
      find.descendant(of: leaveTile, matching: find.byType(Image)),
      findsOneWidget,
    );
    expect(find.text('Ulang tahun (0)'), findsOneWidget);
    await tester.ensureVisible(find.text('18').first);
    await tester.tap(find.text('18').first);
    await tester.pumpAndSettle();
    expect(find.text('Cuti (1)'), findsOneWidget);
    await tester.ensureVisible(find.text('Ulang tahun (1)'));
    await tester.tap(find.text('Ulang tahun (1)'));
    await tester.pumpAndSettle();
    final birthdayTile = find.widgetWithText(ListTile, 'Pegawai Ulang Tahun');
    await tester.dragFrom(const Offset(190, 350), const Offset(0, -550));
    await tester.pumpAndSettle();
    expect(tester.getRect(agendaButton), buttonPosition);
    expect(tester.getRect(bottomMenu), menuPosition);
    expect(tester.getBottomLeft(birthdayTile).dy, lessThan(buttonPosition.top));
    expect(
      find.descendant(
        of: birthdayTile,
        matching: find.byIcon(Icons.person_outline),
      ),
      findsOneWidget,
    );
  });

  testWidgets('calendar saves and shows an agenda on the selected date', (
    tester,
  ) async {
    final saved = <Json>[];
    final session = TestSession(
      Api(
        client: MockClient((request) async {
          if (request.method == 'POST' &&
              request.url.path.endsWith('/calendar/agenda')) {
            expect(request.headers['Idempotency-Key'], isNotEmpty);
            final data = jsonDecode(request.body) as Json;
            expect(data['agenda_date'], '2026-12-10');
            saved.add({'id': 1, ...data});
            return http.Response(jsonEncode({'data': saved.single}), 201);
          }
          final rows = request.url.path.endsWith('/calendar/agenda')
              ? saved
              : [];
          return http.Response(jsonEncode({'data': rows}), 200);
        }),
      ),
    )..fixedWibNow = DateTime(2026, 12, 10);
    addTearDown(session.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: Scaffold(
          body: RecordsBody(session: session, kind: 'calendar'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('+'), findsOneWidget);
    await tester.tap(find.text('Tambah pd 10 Des'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Judul agenda'),
      'Belajar',
    );
    await tester.ensureVisible(find.text('Simpan agenda'));
    await tester.tap(find.text('Simpan agenda'));
    await tester.pumpAndSettle();

    expect(saved, hasLength(1));
    await tester.scrollUntilVisible(
      find.text('Belajar'),
      80,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Belajar'), findsOneWidget);
  });

  test(
    'first login opens onboarding only after token persistence succeeds',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final session = Session(api: loginApi());
      addTearDown(session.dispose);
      await session.boot();
      final prompts = <bool>[];
      session.addListener(() {
        if (session.signedIn) {
          prompts.add(session.promptEnrollment);
        }
      });
      await session.login('001-042', '001-042');
      expect(prompts, [true]);
      expect(session.signedIn, isTrue);
    },
  );

  test(
    'saved login opens the next session without asking for credentials',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final initial = Session(api: loginApi());
      addTearDown(initial.dispose);
      await initial.boot();
      await initial.login('001-042', '001-042');
      final savedToken = initial.api.token;
      final restarted = Session(
        api: Api(
          client: MockClient((request) async {
            expect(request.url.path, endsWith('/me'));
            expect(request.headers['Authorization'], 'Bearer $savedToken');
            return http.Response('{"data":{"name":"Pegawai Test"}}', 200);
          }),
        ),
      );
      addTearDown(restarted.dispose);
      await restarted.boot();
      expect(restarted.signedIn, isTrue);
      expect(restarted.biometricLockPending, isFalse);
    },
  );
  test(
    'biometric lock resumes a stored session only after verification',
    () async {
      const channel = MethodChannel('com.bkkjateng.siabsen/biometrics');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var verified = true;
      messenger.setMockMethodCallHandler(channel, (_) async => verified);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      FlutterSecureStorage.setMockInitialValues({});
      final initial = Session(api: loginApi());
      addTearDown(initial.dispose);
      await initial.boot();
      await initial.login('001-042', '001-042');
      expect(await initial.setBiometricsEnabled(true), isTrue);

      var profileRequests = 0;
      Session restart() {
        final session = Session(
          api: Api(
            client: MockClient((request) async {
              profileRequests++;
              expect(request.url.path, endsWith('/me'));
              expect(request.headers['Authorization'], startsWith('Bearer '));
              return http.Response('{"data":{"name":"Pegawai Test"}}', 200);
            }),
          ),
        );
        addTearDown(session.dispose);
        return session;
      }

      final locked = restart();
      await locked.boot();
      expect(locked.biometricLockPending, isTrue);
      expect(locked.api.token, isNull);

      verified = false;
      expect(await locked.unlockWithBiometrics(), isFalse);
      expect(profileRequests, 0);
      expect(locked.signedIn, isFalse);

      verified = true;
      expect(await locked.unlockWithBiometrics(), isTrue);
      expect(profileRequests, 1);
      expect(locked.signedIn, isTrue);

      final fallback = restart();
      await fallback.boot();
      await fallback.discardLockedSession();
      expect(fallback.biometricLockPending, isFalse);
      expect(fallback.signedIn, isFalse);
      expect(await fallback.storage.read(key: 'token'), isNull);
      expect(profileRequests, 1);
    },
  );

  test(
    'failed secure token persistence never exposes an authenticated home',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final session = Session(api: loginApi(), storage: RejectTokenStorage());
      addTearDown(session.dispose);
      await session.boot();
      var authenticated = false;
      session.addListener(
        () => authenticated = authenticated || session.signedIn,
      );
      await expectLater(
        session.login('001-042', '001-042'),
        throwsA(isA<StateError>()),
      );
      expect(authenticated, isFalse);
      expect(session.signedIn, isFalse);
    },
  );

  testWidgets(
    'request submitted from home appears immediately in the requests tab',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var posted = false;
      final now = DateTime.now().toUtc().add(const Duration(hours: 7));
      final row = {
        'id': 1,
        'type': 'izin',
        'status': 'submitted',
        'start_date': dateKey(now),
        'end_date': dateKey(now),
        'created_at': now.toIso8601String(),
        'reason': 'Keperluan keluarga',
        'duration': 1,
      };
      final session = TestSession(
        Api(
          client: MockClient((request) async {
            if (request.url.path.endsWith('/requests')) {
              if (request.method == 'POST') {
                posted = true;
                return http.Response(jsonEncode({'data': row}), 200);
              }
              return http.Response(
                jsonEncode({
                  'data': posted ? [row] : [],
                }),
                200,
              );
            }
            if (request.url.path.endsWith('leave-balance')) {
              return http.Response(
                jsonEncode({
                  'data': {'year': now.year, 'remaining_days': 10},
                }),
                200,
              );
            }
            return http.Response('{"data":[]}', 200);
          }),
        ),
      );
      session.profile = {
        'data': {'name': 'Pegawai Test', 'nip': '001-042'},
        'onboarding': {'enrolled': true, 'provider_available': true},
      };
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          home: HomeScreen(session: session),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Izin').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Izin').first);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'Keperluan keluarga',
      );
      await tester.ensureVisible(find.text('Kirim pengajuan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kirim pengajuan'));
      await tester.pumpAndSettle();
      expect(posted, isTrue);
      expect(find.text('Belum ada pengajuan pada kategori ini.'), findsNothing);
      expect(find.text('Izin'), findsOneWidget);
      expect(find.text('Menunggu'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('login validates empty fields and fits a small screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = TestSession(Api());
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: LoginScreen(session: session),
      ),
    );
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Masuk'));
    await tester.tap(find.widgetWithText(FilledButton, 'Masuk'));
    await tester.pumpAndSettle();
    expect(find.text('ID pegawai wajib diisi.'), findsOneWidget);
    expect(find.text('Kata sandi wajib diisi.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Android locked session shows biometrics first and password on request',
    (tester) async {
      const channel = MethodChannel('com.bkkjateng.siabsen/biometrics');
      final messenger = tester.binding.defaultBinaryMessenger;
      var biometricPrompts = 0;
      messenger.setMockMethodCallHandler(channel, (_) async {
        biometricPrompts++;
        return false;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      FlutterSecureStorage.setMockInitialValues({
        'device': 'test-device',
        'token': 'old-token',
        'biometric_lock': 'enabled',
      });
      final session = Session(
        api: Api(
          client: MockClient((request) async {
            expect(request.url.path, endsWith('/auth/login'));
            final credentials = jsonDecode(request.body) as Json;
            if (credentials['password'] != 'correct-password') {
              return http.Response('{"message":"Kata sandi salah."}', 401);
            }
            return http.Response(
              '{"token":"new-token","profile":{"data":{"name":"Pegawai Test"}}}',
              200,
            );
          }),
        ),
      );
      await tester.runAsync(session.boot);
      await tester.pumpWidget(MaterialApp(home: LoginScreen(session: session)));

      final button = find.widgetWithText(FilledButton, 'Masuk');
      final biometrics = find.widgetWithText(
        FilledButton,
        'Masuk dengan biometrik',
      );
      final fields = find.byType(TextFormField);
      expect(fields, findsNothing);
      expect(button, findsNothing);
      await tester.ensureVisible(biometrics);
      await tester.tap(biometrics);
      await tester.pumpAndSettle();
      expect(biometricPrompts, 1);
      expect(session.biometricLockPending, isTrue);
      expect(fields, findsNothing);

      final fallback = find.text('Gunakan kata sandi');
      await tester.ensureVisible(fallback);
      await tester.tap(fallback);
      await tester.pumpAndSettle();
      expect(fields, findsNWidgets(2));
      expect(biometrics, findsNothing);
      await tester.enterText(fields.first, '001-042');
      await tester.enterText(fields.last, 'w');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final passwordField = find.descendant(
        of: fields.last,
        matching: find.byType(EditableText),
      );
      expect(
        tester.widget<EditableText>(passwordField).focusNode.hasFocus,
        isTrue,
      );
      expect(find.text('Kata sandi salah.'), findsNothing);
      await tester.enterText(fields.last, 'wrong-password');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('Kata sandi salah.'), findsOneWidget);
      expect(session.biometricLockPending, isTrue);
      expect(await session.storage.read(key: 'token'), 'old-token');

      await tester.enterText(fields.last, 'correct-password');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(session.signedIn, isTrue);
      expect(session.biometricLockPending, isFalse);
      expect(await session.storage.read(key: 'token'), 'new-token');
      expect(session.biometricsEnabled, isTrue);
      expect(await session.storage.read(key: 'biometric_lock'), 'enabled');
      await tester.pumpWidget(const SizedBox.shrink());
      session.dispose();
    },
  );

  testWidgets(
    'unread decision expands with request details and marks read once',
    (tester) async {
      var marks = 0;
      final session = TestSession(
        Api(
          client: MockClient((request) async {
            switch (request.url.path) {
              case '/api/v1/notifications':
                return http.Response(
                  jsonEncode({
                    'data': [
                      {
                        'id': 17,
                        'title': 'Keputusan pengajuan',
                        'body': 'Pengajuan #5 rejected.',
                        'created_at': '2026-12-10T17:10:00Z',
                        'read_at': null,
                      },
                    ],
                  }),
                  200,
                );
              case '/api/v1/requests':
                return http.Response(
                  jsonEncode({
                    'data': [
                      {
                        'id': 5,
                        'type': 'sakit',
                        'status': 'rejected',
                        'start_date': '2026-12-09',
                        'end_date': '2026-12-09',
                        'rejection_reason': 'Surat dokter belum lengkap.',
                      },
                    ],
                  }),
                  200,
                );
              case '/api/v1/notifications/17/read':
                expect(request.method, 'POST');
                marks++;
                return http.Response('', 204);
              default:
                fail('Unexpected request ${request.url}');
            }
          }),
        ),
      );
      addTearDown(session.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: RecordsScreen(
            session: session,
            kind: 'notifications',
            title: 'Notifikasi',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Belum dibaca'));
      await tester.pumpAndSettle();
      expect(find.text('Pengajuan #5 · Ditolak'), findsOneWidget);
      expect(find.text('Sakit · #5'), findsNothing);

      await tester.tap(find.text('Keputusan pengajuan'));
      await tester.pumpAndSettle();

      expect(find.text('Sakit · #5'), findsOneWidget);
      expect(find.text('11 Desember 2026 · 00.10 WIB'), findsOneWidget);
      expect(
        find.text('Alasan penolakan: Surat dokter belum lengkap.'),
        findsOneWidget,
      );
      expect(marks, 1);

      await tester.tap(find.text('Keputusan pengajuan'));
      await tester.pumpAndSettle();
      expect(find.text('Belum ada notifikasi.'), findsOneWidget);
      expect(marks, 1);
    },
  );

  testWidgets('home uses employee API data and no invented attendance', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = TestSession(
      Api(
        client: MockClient((r) async {
          if (r.url.path.endsWith('attendance-locations')) {
            return http.Response(
              '{"data":[],"default_office":{"status":"missing"}}',
              200,
            );
          }
          return http.Response('{"data":[]}', 200);
        }),
      ),
    );
    session.profile = {
      'data': {'name': 'Pegawai Test', 'nip': '001-042', 'position': 'Staf'},
      'onboarding': {'enrolled': false, 'provider_available': false},
    };
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: HomeScreen(session: session),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Pegawai Test'), findsWidgets);
    expect(find.text('Tidak ada jadwal hari ini'), findsOneWidget);
    expect(find.text('Lengkapi pendaftaran wajah'), findsOneWidget);
    expect(find.text('07:52'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('request form can be opened on compact screen', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = TestSession(
      Api(
        client: MockClient(
          (r) async => http.Response(
            r.url.path.endsWith('leave-balance')
                ? '{"data":{"year":2026,"remaining_days":10}}'
                : '{"data":[]}',
            200,
          ),
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: RequestForm(session: session, type: 'izin'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sehari penuh'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('leave form sends the selected type from the API', (
    tester,
  ) async {
    Json? submitted;
    final session = TestSession(
      Api(
        client: MockClient((request) async {
          if (request.method == 'POST') {
            submitted = jsonDecode(request.body) as Json;
            return http.Response('{"data":{}}', 200);
          }
          if (request.url.path.endsWith('requests/options')) {
            return http.Response(
              '{"data":[{"id":18,"name":"Anita Dewi","nip":"221-018"},{"id":24,"name":"Bagus Putra","nip":"221-024"}],"leave_types":[{"id":1,"name":"Cuti tahunan"},{"id":2,"name":"Cuti keluarga"}]}',
              200,
            );
          }
          if (request.url.path.endsWith('leave-balance')) {
            return http.Response(
              '{"data":{"year":2026,"remaining_days":10}}',
              200,
            );
          }
          return http.Response('{"data":[{}]}', 200);
        }),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => RequestForm(session: session, type: 'cuti'),
              ),
            ),
            child: const Text('Buka formulir cuti'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Buka formulir cuti'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jenis cuti'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    final leaveSearch = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.hintText == 'Cari jenis cuti',
    );
    await tester.enterText(leaveSearch, 'tidak ada');
    await tester.pumpAndSettle();
    expect(find.text('Tidak ada hasil pencarian.'), findsOneWidget);
    await tester.enterText(leaveSearch, 'KELUARGA');
    await tester.pumpAndSettle();
    expect(find.text('Cuti tahunan'), findsNothing);
    await tester.tap(find.text('Cuti keluarga'));
    await tester.pumpAndSettle();

    final delegation = find.text('Delegasi ke (opsional)');
    await tester.ensureVisible(delegation);
    await tester.tap(delegation);
    await tester.pumpAndSettle();
    final delegateSearch = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.hintText == 'Cari nama atau ID pegawai',
    );
    await tester.enterText(delegateSearch, '221-024');
    await tester.pumpAndSettle();
    expect(find.text('Anita Dewi'), findsNothing);
    await tester.tap(find.text('Bagus Putra'));
    await tester.pumpAndSettle();
    final rangeField = find.text('Pilih tanggal');
    await tester.ensureVisible(rangeField);
    await tester.tap(find.text('Pilih tanggal'));
    await tester.pumpAndSettle();
    final datePicker = find.byType(LeaveDateRangePicker);
    expect(datePicker, findsOneWidget);
    final from = DateTime(session.wibNow.year, 6, 3);
    final to = DateTime(session.wibNow.year, 6, 5);
    Navigator.of(
      tester.element(datePicker),
    ).pop(DateTimeRange(start: from, end: to));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextFormField).first,
      'Keperluan keluarga',
    );
    final submit = find.text('Kirim pengajuan');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect((submitted?['details'] as Map?)?['leave_type_id'], 2);
    expect((submitted?['details'] as Map?)?['replacement_employee_id'], 24);
    expect(submitted?['start_date'], dateKey(from));
    expect(submitted?['end_date'], dateKey(to));
  });

  testWidgets(
    'the request chooser lists all types and Absensi submits WIB clock times',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Json? submitted;
      final session = TestSession(
        Api(
          client: MockClient((request) async {
            if (request.method == 'POST') {
              submitted = jsonDecode(request.body) as Json;
            }
            return http.Response('{"data":[]}', 200);
          }),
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
      await tester.tap(find.text('Buat pengajuan').first);
      await tester.pumpAndSettle();
      for (final label in [
        'Cuti',
        'Absensi',
        'Sakit',
        'Izin',
        'Lembur',
        'Klaim',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      await tester.tap(find.text('Absensi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tanggal presensi *'));
      await tester.pumpAndSettle();
      final date = DateUtils.dateOnly(
        session.wibNow.subtract(const Duration(days: 1)),
      );
      final datePicker = find.byType(DatePickerDialog);
      expect(datePicker, findsOneWidget);
      Navigator.of(tester.element(datePicker)).pop(date);
      await tester.pumpAndSettle();
      for (final (label, hour) in [('Clock In', 8), ('Clock Out', 17)]) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        final timePicker = find.byType(CupertinoDatePicker);
        expect(timePicker, findsOneWidget);
        Navigator.of(
          tester.element(timePicker),
        ).pop(TimeOfDay(hour: hour, minute: 0));
        await tester.pumpAndSettle();
      }
      await tester.enterText(
        find.byType(TextFormField),
        'Lupa mencatat jam datang dan pulang.',
      );
      await tester.tap(find.text('Kirim'));
      await tester.pumpAndSettle();
      expect(submitted?['type'], 'koreksi');
      expect(submitted?['start_date'], dateKey(date));
      expect(submitted?['end_date'], dateKey(date));
      expect(
        submitted?['details']['proposed_check_in'],
        '${dateKey(date)}T08:00:00+07:00',
      );
      expect(
        submitted?['details']['proposed_check_out'],
        '${dateKey(date)}T17:00:00+07:00',
      );
    },
  );

  for (final mode in ['in', 'out']) {
    testWidgets('Absensi $mode only submits the selected clock time', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Json? submitted;
      final session = TestSession(
        Api(
          client: MockClient((request) async {
            if (request.method == 'POST') {
              submitted = jsonDecode(request.body) as Json;
            }
            return http.Response('{"data":[]}', 200);
          }),
        ),
      );
      addTearDown(session.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          home: RequestForm(session: session, type: 'koreksi'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tanggal presensi *'));
      await tester.pumpAndSettle();
      final date = DateUtils.dateOnly(
        session.wibNow.subtract(const Duration(days: 1)),
      );
      Navigator.of(tester.element(find.byType(DatePickerDialog))).pop(date);
      await tester.pumpAndSettle();
      for (final (label, hour) in [('Clock In', 8), ('Clock Out', 17)]) {
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        Navigator.of(
          tester.element(find.byType(CupertinoDatePicker)),
        ).pop(TimeOfDay(hour: hour, minute: 0));
        await tester.pumpAndSettle();
      }
      final choice = find.text(
        mode == 'in' ? 'Clock In saja' : 'Clock Out saja',
      );
      await tester.ensureVisible(choice);
      await tester.tap(choice);
      await tester.pumpAndSettle();
      expect(find.text(mode == 'in' ? 'Clock Out' : 'Clock In'), findsNothing);
      await tester.enterText(
        find.byType(TextFormField),
        'Lupa satu waktu absensi.',
      );
      await tester.ensureVisible(find.text('Kirim'));
      await tester.tap(find.text('Kirim'));
      await tester.pumpAndSettle();
      expect(submitted?['type'], 'koreksi');
      final details = submitted!['details'] as Map;
      expect(
        details.containsKey(
          mode == 'in' ? 'proposed_check_out' : 'proposed_check_in',
        ),
        isFalse,
      );
      expect(
        details[mode == 'in' ? 'proposed_check_in' : 'proposed_check_out'],
        '${dateKey(date)}T${mode == 'in' ? '08' : '17'}:00:00+07:00',
      );
    });
  }
}
