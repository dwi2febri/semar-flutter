import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter/foundation.dart';
import 'package:camera/camera.dart';
import 'api.dart';
import 'browser_permissions_stub.dart'
    if (dart.library.js_interop) 'browser_permissions_web.dart';

Future<List<CameraDescription>>? _browserCameras;

Future<List<CameraDescription>> captureCameras() async {
  if (!kIsWeb) return availableCameras();
  if (!browserSecureContext) {
    throw ApiException('Kamera memerlukan koneksi HTTPS yang aman.', 0);
  }
  if (await browserPermissionState('camera') == 'denied') {
    _browserCameras = null;
    throw ApiException(
      'Kamera diblokir. Buka pengaturan situs pada ikon di sebelah alamat SEMAR, lalu izinkan Kamera.',
      0,
    );
  }
  try {
    // The camera plugin opens permission probes during enumeration. Reuse its
    // device metadata while this page is loaded, never cache a permission grant.
    final devices = await (_browserCameras ??= availableCameras());
    if (devices.isEmpty) _browserCameras = null;
    return devices;
  } catch (_) {
    _browserCameras = null;
    rethrow;
  }
}

bool releaseCameraForLifecycle(AppLifecycleState state, {required bool web}) =>
    state == AppLifecycleState.hidden ||
    state == AppLifecycleState.paused ||
    (!web && state == AppLifecycleState.inactive);
