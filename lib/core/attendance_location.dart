import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'api.dart';

const attendanceFixLifetime = Duration(seconds: 20);
const iosWebMaxLocationErrorMeters = 50.0;

bool get requiresPreciseWebLocation =>
    kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

const _preciseLocationMessage =
    'Lokasi belum cukup akurat. Aktifkan Lokasi Tepat untuk Safari di '
    'Pengaturan iPhone, lalu perbarui lokasi.';

const uncertainAttendanceRadiusMessage =
    'Posisi belum cukup pasti di dekat batas radius. Perbarui lokasi dan coba lagi.';

bool overlapsAttendanceRadius(
  Position position,
  double distance,
  double radius,
) => distance > radius && distance - position.accuracy <= radius;

DateTime attendanceCaptureTime(
  DateTime gpsTimestamp, {
  required DateTime challengeReceivedAt,
  DateTime? challengeIssuedAt,
}) {
  if (challengeIssuedAt == null) return gpsTimestamp.toUtc();

  final elapsed = gpsTimestamp.difference(challengeReceivedAt);
  if (elapsed.isNegative) {
    throw ApiException(
      'GPS terbaru belum didapat setelah konfirmasi absensi. Silakan coba lagi.',
      0,
      code: 'LOCATION_EXPIRED',
    );
  }

  return challengeIssuedAt.toUtc().add(elapsed);
}

Future<Position> previewPosition({
  bool web = kIsWeb,
  Future<Position> Function(LocationSettings)? locate,
  DateTime Function()? clock,
}) async {
  final read =
      locate ??
      (settings) => Geolocator.getCurrentPosition(locationSettings: settings);
  Future<Position?> attempt(LocationAccuracy accuracy) async {
    const timeLimit = Duration(seconds: 12);
    final settings = web
        ? WebSettings(
            accuracy: accuracy,
            maximumAge: Duration.zero,
            timeLimit: timeLimit,
          )
        : defaultTargetPlatform == TargetPlatform.android
        ? AndroidSettings(
            accuracy: accuracy,
            maxUpdateAge: Duration.zero,
            timeLimit: timeLimit,
          )
        : LocationSettings(accuracy: accuracy, timeLimit: timeLimit);
    final result = await read(settings).timeout(timeLimit);
    final age = (clock ?? DateTime.now)().toUtc().difference(
      result.timestamp.toUtc(),
    );
    if (age > const Duration(seconds: 30) ||
        age < const Duration(seconds: -5) ||
        !result.latitude.isFinite ||
        result.latitude.abs() > 90 ||
        !result.longitude.isFinite ||
        result.longitude.abs() > 180 ||
        !result.accuracy.isFinite ||
        result.accuracy <= 0 ||
        result.isMocked) {
      return null;
    }
    return result;
  }

  final first = await attempt(LocationAccuracy.high)
      .onError<TimeoutException>((_, _) => null)
      .onError<PositionUpdateException>((_, _) => null);
  final result =
      first ??
      await attempt(web ? LocationAccuracy.medium : LocationAccuracy.high);
  if (result == null) {
    throw ApiException(
      'Lokasi terbaru belum tersedia. Periksa layanan lokasi perangkat, kemudian coba lagi.',
      0,
    );
  }
  return result;
}

Future<Position> freshAttendancePosition({
  Stream<Position>? positions,
  DateTime Function()? clock,
  Duration timeout = const Duration(seconds: 25),
  bool? requirePreciseLocation,
  bool Function(Position)? hasUncertainRadius,
  void Function(Position)? onPosition,
}) async {
  final precise = requirePreciseLocation ?? requiresPreciseWebLocation;
  String? lastLocationIssue;
  final now = clock ?? DateTime.now;
  final requestedAt = now().toUtc();
  final LocationSettings settings;
  if (kIsWeb) {
    settings = WebSettings(
      accuracy: LocationAccuracy.best,
      maximumAge: Duration.zero,
    );
  } else if (defaultTargetPlatform == TargetPlatform.android) {
    settings = AndroidSettings(
      accuracy: LocationAccuracy.best,
      intervalDuration: const Duration(seconds: 1),
      maxUpdateAge: Duration.zero,
    );
  } else {
    settings = const LocationSettings(accuracy: LocationAccuracy.best);
  }
  final updates =
      positions ?? Geolocator.getPositionStream(locationSettings: settings);
  try {
    return await updates
        .where((position) {
          onPosition?.call(position);
          if (position.isMocked) {
            throw ApiException(
              'Lokasi simulasi tidak diizinkan. Nonaktifkan aplikasi lokasi palsu.',
              0,
              code: 'GPS_MOCKED',
            );
          }
          final capturedAt = position.timestamp.toUtc();
          final age = now().toUtc().difference(capturedAt);
          final valid =
              !capturedAt.isBefore(requestedAt) &&
              age >= const Duration(seconds: -5) &&
              age <= const Duration(seconds: 15) &&
              position.accuracy.isFinite &&
              position.accuracy > 0 &&
              position.latitude.isFinite &&
              position.longitude.isFinite &&
              position.latitude.abs() <= 90 &&
              position.longitude.abs() <= 180;
          if (!valid) return false;
          if (precise && position.accuracy > iosWebMaxLocationErrorMeters) {
            lastLocationIssue = _preciseLocationMessage;
            return false;
          }
          if (precise && hasUncertainRadius?.call(position) == true) {
            lastLocationIssue = uncertainAttendanceRadiusMessage;
            return false;
          }
          return true;
        })
        .timeout(timeout)
        .first;
  } on TimeoutException {
    throw ApiException(
      lastLocationIssue ??
          'GPS terbaru belum didapat. Pastikan izin dan layanan lokasi aktif, lalu coba lagi.',
      0,
      code: lastLocationIssue == null ? 'GPS_TIMEOUT' : 'GPS_INACCURATE',
    );
  } on StateError {
    throw ApiException(
      lastLocationIssue ??
          'Pembaruan GPS terhenti. Periksa layanan lokasi lalu coba lagi.',
      0,
      code: lastLocationIssue == null ? 'GPS_UNAVAILABLE' : 'GPS_INACCURATE',
    );
  }
}
