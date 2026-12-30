import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:siabsen/core/api.dart';
import 'package:siabsen/core/browser_location.dart';
import 'package:siabsen/core/camera_access.dart';
import 'package:siabsen/core/capture_preview.dart';

void main() {
  final now = DateTime.utc(2026, 12, 9, 8);
  Position fix({double accuracy = 100, DateTime? timestamp}) => Position(
    latitude: -7,
    longitude: 110,
    timestamp: timestamp ?? now,
    accuracy: accuracy,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );
  test(
    'browser grant is checked again without a new automatic permission prompt',
    () async {
      var status = 'granted';
      final access = BrowserLocationAccess(query: (_) async => status);
      await access.check(automatic: true);
      await access.check(automatic: true);
      status = 'denied';
      await expectLater(
        access.check(),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            contains('diblokir'),
          ),
        ),
      );
      status = 'granted';
      await access.check(automatic: true);
    },
  );
  test(
    'an ungranted browser permission is not automatically requested repeatedly',
    () async {
      final access = BrowserLocationAccess(query: (_) async => 'prompt');
      await access.check(automatic: true);
      await expectLater(
        access.check(automatic: true),
        throwsA(isA<ApiException>()),
      );
      await access.check();
    },
  );
  test('camera and location need a secure browser context', () async {
    final access = BrowserLocationAccess(secureContext: () => false);
    await expectLater(
      access.check(),
      throwsA(
        isA<ApiException>().having(
          (e) => e.message,
          'message',
          contains('HTTPS'),
        ),
      ),
    );
  });
  test(
    'desktop preview falls back to balanced location without using a cached fix',
    () async {
      final settings = <WebSettings>[];
      final result = await browserPreviewPosition(
        clock: () => now,
        locate: (value) async {
          settings.add(value as WebSettings);
          if (settings.length == 1) throw TimeoutException('no GPS');
          return fix();
        },
      );
      expect(result.accuracy, 100);
      expect(settings.map((s) => s.accuracy), [
        LocationAccuracy.high,
        LocationAccuracy.medium,
      ]);
      expect(settings.every((s) => s.maximumAge == Duration.zero), isTrue);
    },
  );
  test('an old first preview fix is retried before showing an error', () async {
    final accuracies = <LocationAccuracy>[];
    final result = await browserPreviewPosition(
      clock: () => now,
      locate: (settings) async {
        accuracies.add(settings.accuracy);
        return settings.accuracy == LocationAccuracy.high
            ? fix(timestamp: now.subtract(const Duration(minutes: 2)))
            : fix();
      },
    );
    expect(result.timestamp, now);
    expect(accuracies, [LocationAccuracy.high, LocationAccuracy.medium]);
  });

  test('denied browser location does not fall back or request again', () async {
    var calls = 0;
    await expectLater(
      browserPreviewPosition(
        clock: () => now,
        locate: (_) async {
          calls++;
          throw const PermissionDeniedException('blocked');
        },
      ),
      throwsA(isA<PermissionDeniedException>()),
    );
    expect(calls, 1);
  });
  test(
    'old preview locations are rejected even if inside the office',
    () async {
      await expectLater(
        browserPreviewPosition(
          clock: () => now,
          locate: (_) async =>
              fix(timestamp: now.subtract(const Duration(minutes: 2))),
        ),
        throwsA(isA<ApiException>()),
      );
    },
  );
  test('a browser permission dialog does not dispose the camera', () {
    expect(
      releaseCameraForLifecycle(AppLifecycleState.inactive, web: true),
      isFalse,
    );
    expect(
      releaseCameraForLifecycle(AppLifecycleState.hidden, web: true),
      isTrue,
    );
    expect(
      releaseCameraForLifecycle(AppLifecycleState.paused, web: true),
      isTrue,
    );
    expect(
      releaseCameraForLifecycle(AppLifecycleState.inactive, web: false),
      isTrue,
    );
  });
  test('PWA camera height adapts to phone and desktop viewport', () {
    expect(pwaCaptureHeight(const Size(360, 650)), 425);
    expect(pwaCaptureHeight(const Size(560, 1100)), 600);
    expect(pwaCaptureHeight(const Size(650, 320)), 200);
  });
}
