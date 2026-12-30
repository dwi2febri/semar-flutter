import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:siabsen/core/api.dart';
import 'package:siabsen/core/attendance_location.dart';

void main() {
  final requestedAt = DateTime.utc(2026, 12, 8, 5);
  test(
    'a fresh browser fix uses server time even when the device clock is slow',
    () {
      final challengeIssuedAt = DateTime.utc(2026, 12, 8, 5);
      final challengeReceivedAt = DateTime.utc(2026, 12, 8, 4, 59, 35);
      final gpsTimestamp = DateTime.utc(2026, 12, 8, 4, 59, 39);

      expect(
        attendanceCaptureTime(
          gpsTimestamp,
          challengeReceivedAt: challengeReceivedAt,
          challengeIssuedAt: challengeIssuedAt,
        ),
        DateTime.utc(2026, 12, 8, 5, 0, 4),
      );
    },
  );

  test(
    'a fix from before the confirmation response is never moved forward',
    () {
      final challengeReceivedAt = DateTime.utc(2026, 12, 8, 4, 59, 35);

      expect(
        () => attendanceCaptureTime(
          DateTime.utc(2026, 12, 8, 4, 59, 33),
          challengeReceivedAt: challengeReceivedAt,
          challengeIssuedAt: requestedAt,
        ),
        throwsA(isA<ApiException>()),
      );
    },
  );

  Position fix({
    DateTime? timestamp,
    double accuracy = 8,
    bool mocked = false,
    double latitude = -7,
  }) => Position(
    latitude: latitude,
    longitude: 110,
    timestamp: timestamp ?? requestedAt,
    accuracy: accuracy,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
    isMocked: mocked,
  );

  test(
    'Android retries an old preview with a new high accuracy request',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final attempts = <AndroidSettings>[];
      final result = await previewPosition(
        clock: () => requestedAt,
        locate: (settings) async {
          attempts.add(settings as AndroidSettings);
          return attempts.length == 1
              ? fix(timestamp: requestedAt.subtract(const Duration(minutes: 2)))
              : fix(latitude: -8);
        },
      );
      expect(result.latitude, -8);
      expect(attempts, hasLength(2));
      expect(
        attempts.every(
          (settings) =>
              settings.accuracy == LocationAccuracy.high &&
              settings.maxUpdateAge == Duration.zero,
        ),
        isTrue,
      );
    },
  );

  test(
    'cached office coordinates are skipped in favor of a new outside fix',
    () async {
      final oldOffice = fix(
        timestamp: requestedAt.subtract(const Duration(seconds: 5)),
      );
      final outside = fix(latitude: -8);
      final result = await freshAttendancePosition(
        positions: Stream.fromIterable([oldOffice, outside]),
        clock: () => requestedAt,
      );
      expect(result.latitude, -8);
      expect(result.timestamp, requestedAt);
    },
  );

  test(
    'invalid accuracy and future fixes are skipped while waiting for a valid fix',
    () async {
      final result = await freshAttendancePosition(
        positions: Stream.fromIterable([
          fix(accuracy: double.infinity),
          fix(accuracy: double.nan),
          fix(accuracy: -1),
          fix(accuracy: 0),
          fix(timestamp: requestedAt.add(const Duration(seconds: 20))),
          fix(accuracy: 10),
        ]),
        clock: () => requestedAt,
      );
      expect(result.accuracy, 10);
      expect(result.timestamp, requestedAt);
    },
  );

  test(
    'accuracy is reported without imposing an extra radius restriction',
    () async {
      final result = await freshAttendancePosition(
        positions: Stream.value(fix(accuracy: 1000)),
        clock: () => requestedAt,
      );
      expect(result.accuracy, 1000);
    },
  );
  test(
    'mocked GPS fails instead of submitting an old or simulated fix',
    () async {
      await expectLater(
        freshAttendancePosition(
          positions: Stream.value(fix(mocked: true)),
          clock: () => requestedAt,
        ),
        throwsA(
          isA<ApiException>().having(
            (error) => error.toString(),
            'message',
            contains('simulasi'),
          ),
        ),
      );
    },
  );

  test('iOS web waits past approximate and uncertain outside fixes', () async {
    final result = await freshAttendancePosition(
      positions: Stream.fromIterable([
        fix(accuracy: 150),
        fix(accuracy: 15, latitude: -8),
        fix(accuracy: 8),
      ]),
      clock: () => requestedAt,
      requirePreciseLocation: true,
      hasUncertainRadius: (position) => overlapsAttendanceRadius(
        position,
        position.latitude == -8 ? 105 : 95,
        100,
      ),
    );

    expect(result.latitude, -7);
    expect(result.accuracy, 8);
  });

  test(
    'iOS web explains approximate fixes instead of returning them',
    () async {
      await expectLater(
        freshAttendancePosition(
          positions: Stream.value(fix(accuracy: 150)),
          clock: () => requestedAt,
          requirePreciseLocation: true,
        ),
        throwsA(
          isA<ApiException>().having(
            (error) => error.message,
            'message',
            contains('Lokasi Tepat'),
          ),
        ),
      );
    },
  );

  test('a stopped stream does not fall back to cached coordinates', () async {
    await expectLater(
      freshAttendancePosition(
        positions: Stream.value(
          fix(timestamp: requestedAt.subtract(const Duration(minutes: 1))),
        ),
        clock: () => requestedAt,
      ),
      throwsA(isA<ApiException>()),
    );
  });

  test(
    'timeout cancels the GPS subscription and does not reuse an old fix',
    () async {
      final controller = StreamController<Position>();
      final result = freshAttendancePosition(
        positions: controller.stream,
        clock: () => requestedAt,
        timeout: const Duration(milliseconds: 20),
      );
      controller.add(
        fix(timestamp: requestedAt.subtract(const Duration(seconds: 1))),
      );
      await expectLater(
        result,
        throwsA(
          isA<ApiException>().having(
            (error) => error.toString(),
            'message',
            contains('GPS terbaru'),
          ),
        ),
      );
      expect(controller.hasListener, isFalse);
      await controller.close();
    },
  );
}
