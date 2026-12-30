import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:siabsen/core/android_updates.dart';
import 'package:siabsen/core/ui.dart';
import 'package:siabsen/screens/android_update_gate.dart';

Map<String, dynamic> releaseJson() => {
  'available': true,
  'version': '1.1.2',
  'build_number': 3011,
  'size': 123,
  'sha256': 'a' * 64,
  'download_url':
      'https://siabsen.bkkjateng.co.id/api/v1/android/releases/1/download',
};

class FakeUpdates extends AndroidUpdates {
  AndroidRelease? release;
  bool fails = false;
  Future<AndroidRelease?>? pendingRelease;
  int calls = 0;
  FakeUpdates(this.release);
  @override
  Future<Map<String, dynamic>> installed() async => {
    'version': '1.1.1',
    'build': 3010,
  };
  @override
  Future<AndroidRelease?> latest() async {
    calls++;
    if (fails) throw Exception('offline');
    final pending = pendingRelease;
    return pending == null ? release : await pending;
  }
}

class ControlledDownload extends FakeUpdates {
  ControlledDownload(super.release);

  final downloadResult = Completer<File>();
  final installation = Completer<void>();
  late void Function(double) reportProgress;

  @override
  Future<File> download(
    AndroidRelease release,
    void Function(double) progress,
  ) {
    reportProgress = progress;
    return downloadResult.future;
  }

  @override
  Future<void> install(File file) => installation.future;
}

void main() {
  test('build comparison requires strictly newer builds', () {
    final release = AndroidRelease.fromJson(releaseJson());
    expect(release.requiresUpdate(3010), isTrue);
    expect(release.requiresUpdate(3011), isFalse);
    expect(release.requiresUpdate(3012), isFalse);
  });
  test('rejects external and insecure APK download URLs', () {
    for (final url in [
      'http://siabsen.bkkjateng.co.id/api/v1/android/releases/1/download',
      'https://evil.test/update.apk',
    ]) {
      expect(
        () => AndroidRelease.fromJson({...releaseJson(), 'download_url': url}),
        throwsFormatException,
      );
    }
  });
  test('fetches production endpoint without credentials or cache', () async {
    final updates = AndroidUpdates(
      createClient: () => MockClient((request) async {
        expect(request.url, AndroidUpdates.endpoint);
        expect(request.headers.containsKey('Authorization'), isFalse);
        expect(request.headers['Cache-Control'], 'no-cache');
        return http.Response(jsonEncode(releaseJson()), 200);
      }),
    );
    expect((await updates.latest())!.build, 3011);
  });
  test('server failure never means no update', () async {
    final updates = AndroidUpdates(
      createClient: () => MockClient((_) async => http.Response('error', 503)),
    );
    await expectLater(updates.latest(), throwsA(isA<Exception>()));
  });
  testWidgets('obsolete APK is blocked and rechecked after resume', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final updates = FakeUpdates(AndroidRelease.fromJson(releaseJson()));
    final pending = Completer<AndroidRelease?>();
    updates.pendingRelease = pending.future;
    final palette = AppPalette([ThemeSwatch.violet.color]);
    var pressed = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(palette),
        home: AndroidUpdateGate(
          updates: updates,
          child: TextButton(
            onPressed: () => pressed = true,
            child: const Text('Home'),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(BouncingDots), findsOneWidget);
    expect(find.byType(SvgPicture), findsNothing);
    expect(find.text('Pembaruan wajib'), findsNothing);

    pending.complete(updates.release);
    await tester.pumpAndSettle();
    expect(find.byType(BouncingDots), findsNothing);
    expect(find.text('Pembaruan wajib'), findsOneWidget);
    expect(find.text('1.1.1 (3010)'), findsOneWidget);
    expect(find.text('1.1.2 (3011)'), findsOneWidget);
    final download = find.widgetWithText(FilledButton, 'Unduh pembaruan');
    expect(download, findsOneWidget);
    expect(
      Theme.of(tester.element(download)).colorScheme.primary,
      palette.accent,
    );
    await tester.tap(find.text('Home'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(pressed, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(updates.calls, 2);
    await tester.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  });
  testWidgets('offline verification blocks access and retry can recover', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final updates = FakeUpdates(null)..fails = true;
    await tester.pumpWidget(
      MaterialApp(
        home: AndroidUpdateGate(updates: updates, child: const Text('Home')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Periksa koneksi jaringan Anda.'), findsOneWidget);
    updates.fails = false;
    await tester.tap(find.text('Coba lagi'));
    await tester.pumpAndSettle();
    expect(find.text('Coba lagi'), findsNothing);
    expect(find.text('Home'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  });
  testWidgets(
    'shows separate download, verification, and installation states',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final updates = ControlledDownload(
        AndroidRelease.fromJson(releaseJson()),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: AndroidUpdateGate(updates: updates, child: const Text('Home')),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unduh pembaruan'));
      await tester.pump();

      updates.reportProgress(.48);
      await tester.pump();
      expect(find.text('Mengunduh pembaruan'), findsOneWidget);
      expect(find.text('48%'), findsOneWidget);
      expect(find.text('Periksa lagi'), findsNothing);

      updates.reportProgress(1);
      await tester.pump();
      expect(find.text('Memverifikasi file APK'), findsOneWidget);

      updates.downloadResult.complete(File('semar-update.apk'));
      await tester.pump();
      expect(find.text('Membuka instalasi Android'), findsOneWidget);

      updates.installation.complete();
      await tester.pumpAndSettle();
      expect(find.text('Buka instalasi Android'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = null;
    },
  );
  testWidgets('other platforms do not check APK releases', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final updates = FakeUpdates(null);
    await tester.pumpWidget(
      MaterialApp(
        home: AndroidUpdateGate(updates: updates, child: const Text('Home')),
      ),
    );
    await tester.pumpAndSettle();
    expect(updates.calls, 0);
    expect(find.text('Home'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });
}
