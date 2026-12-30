import 'dart:async';
import 'package:geolocator/geolocator.dart';
import 'api.dart';
import 'attendance_location.dart';
import 'browser_permissions_stub.dart'
    if (dart.library.js_interop) 'browser_permissions_web.dart';

class BrowserLocationAccess {
  final Future<String> Function(String) query;
  final bool Function() secureContext;
  bool _requested = false;
  BrowserLocationAccess({
    Future<String> Function(String)? query,
    bool Function()? secureContext,
  }) : query = query ?? browserPermissionState,
       secureContext = secureContext ?? (() => browserSecureContext);

  Future<void> check({bool automatic = false}) async {
    if (!secureContext()) {
      throw ApiException(
        'Lokasi memerlukan koneksi HTTPS yang aman.',
        0,
        code: 'LOCATION_INSECURE',
      );
    }
    final permission = await query('geolocation');
    if (permission == 'denied') {
      throw ApiException(
        'Lokasi diblokir. Buka pengaturan situs pada ikon di sebelah alamat SEMAR, lalu izinkan Lokasi. Pastikan layanan lokasi laptop/HP juga aktif.',
        0,
        code: 'LOCATION_PERMISSION_DENIED',
      );
    }
    if (permission == 'prompt' || permission == 'unsupported') {
      if (automatic && _requested) {
        throw ApiException(
          'Ketuk Periksa radius untuk mengizinkan lokasi. Pilih izinkan setiap kunjungan jika tersedia.',
          0,
        );
      }
      _requested = true;
    }
  }
}

final _access = BrowserLocationAccess();
Future<void> checkBrowserLocationAccess({bool automatic = false}) =>
    _access.check(automatic: automatic);
Future<Position> browserPreviewPosition({
  bool automatic = false,
  Future<Position> Function(LocationSettings)? locate,
  DateTime Function()? clock,
}) async {
  await checkBrowserLocationAccess(automatic: automatic);
  if (requiresPreciseWebLocation) {
    return freshAttendancePosition(
      clock: clock,
      timeout: const Duration(seconds: 12),
    );
  }
  return previewPosition(web: true, locate: locate, clock: clock);
}

String locationFailureMessage(Object error) {
  if (error is ApiException) return error.message;
  if (error is PermissionDeniedException) {
    return 'Akses lokasi ditolak. Izinkan Lokasi di pengaturan situs SEMAR dan aktifkan layanan lokasi perangkat.';
  }
  if (error is LocationServiceDisabledException) {
    return 'Aktifkan layanan lokasi perangkat, lalu periksa lagi.';
  }
  if (error is TimeoutException || error is PositionUpdateException) {
    return 'Browser belum menemukan lokasi. Aktifkan layanan lokasi Windows/HP dan Wi-Fi, lalu coba lagi. Laptop mungkin hanya menyediakan lokasi perkiraan.';
  }
  return 'Lokasi belum dapat dibaca. Periksa izin situs dan layanan lokasi perangkat, lalu coba lagi.';
}
