import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:flutter/material.dart';
import '../core/face_capture.dart';
import 'package:camera/camera.dart';
import 'package:geolocator/geolocator.dart';
import '../core/api.dart';
import '../core/attendance_location.dart';
import '../core/browser_location.dart';
import '../core/camera_access.dart';
import '../core/capture_preview.dart';
import '../core/ui.dart';
import 'requests.dart';

class AttendanceScreen extends StatefulWidget {
  final Session session;
  final bool enrollment, checkout;
  final bool requiredEnrollment;
  const AttendanceScreen({
    super.key,
    required this.session,
    this.enrollment = false,
    this.checkout = false,
    this.requiredEnrollment = false,
  });
  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen>
    with WidgetsBindingObserver {
  CameraController? camera;
  CameraDescription? frontCamera;
  Position? position;
  Json? locationChallenge;
  DateTime? locationCapturedAt;
  Timer? locationExpiry;
  Stopwatch? locationAge;
  Duration locationUsableFor = Duration.zero;
  bool foreground = true;
  bool refreshOnResume = false;
  int locationGeneration = 0;
  String? error, locationError;
  bool busy = false, consent = false, initializing = false, locating = false;
  Json? nearest;
  double? distance;

  bool get photoMatching =>
      !widget.enrollment &&
      widget.session.onboarding['photo_matching_available'] == true;

  bool get verificationAvailable =>
      photoMatching ||
      (!kIsWeb && widget.session.onboarding['provider_available'] == true);

  String get clockAction => widget.checkout ? 'Clock Out' : 'Clock In';
  String get attendanceAction => widget.checkout ? 'check-out' : 'check-in';

  bool get insideRadius =>
      distance != null &&
      distance! <= double.parse(nearest!['radius_m'].toString());

  Duration get locationRemaining =>
      locationUsableFor - (locationAge?.elapsed ?? locationUsableFor);

  bool get hasFreshLocation =>
      foreground &&
      locationChallenge != null &&
      position != null &&
      locationRemaining > Duration.zero;

  bool get locationReady => hasFreshLocation && insideRadius;

  bool get canRequestAttendance =>
      foreground && !locating && (!hasFreshLocation || insideRadius);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    prepare();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    locationExpiry?.cancel();
    camera?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      if (foreground) {
        foreground = false;
        refreshOnResume = !widget.enrollment;
        locationGeneration++;
        setState(clearLocation);
      }
    }
    if (releaseCameraForLifecycle(state, web: kIsWeb)) {
      camera?.dispose();
      camera = null;
    }
    if (state == AppLifecycleState.resumed && mounted) {
      foreground = true;
      if (refreshOnResume) {
        refreshOnResume = false;
        prepare(reportFailure: false);
      } else if (camera == null) {
        initialize();
      }
    }
  }

  Future<void> prepare({bool reportFailure = true}) async {
    await initialize();
    if (mounted && foreground && !widget.enrollment && verificationAvailable) {
      await locate(reportFailure: reportFailure);
    }
  }

  void clearLocation() {
    locationExpiry?.cancel();
    locationChallenge = null;
    locationCapturedAt = null;
    locationAge = null;
    position = null;
    nearest = null;
    distance = null;
  }

  Future<void> initialize() async {
    if (!verificationAvailable) {
      return;
    }
    if (initializing || busy || camera != null) {
      return;
    }
    initializing = true;
    try {
      final cameras = await captureCameras();
      if (!mounted) {
        return;
      }
      frontCamera =
          cameras
              .where(
                (camera) => camera.lensDirection == CameraLensDirection.front,
              )
              .firstOrNull ??
          (kIsWeb
              ? cameras
                    .where(
                      (camera) =>
                          camera.lensDirection == CameraLensDirection.external,
                    )
                    .firstOrNull
              : null);
      final description = frontCamera;
      if (description == null) {
        throw ApiException(
          'Kamera depan tidak tersedia pada perangkat ini.',
          0,
        );
      }
      await openCamera(description);
    } catch (e) {
      if (mounted) {
        setState(() => error = e.toString());
      }
    } finally {
      initializing = false;
    }
  }

  Future<void> openCamera(CameraDescription description) async {
    final previous = camera;
    camera = null;
    await previous?.dispose();
    final next = CameraController(
      description,
      ResolutionPreset.medium,
      enableAudio: false,
    );
    try {
      await next.initialize();
    } catch (_) {
      await next.dispose();
      rethrow;
    }
    if (!mounted || !foreground) {
      await next.dispose();
      return;
    }
    setState(() {
      camera = next;
      error = null;
    });
  }

  Future<void> reportAttendanceFailure(String code, Position? gps) async {
    try {
      await widget.session.api.send(
        'attendance/location-failures',
        method: 'POST',
        body: {
          'action': attendanceAction,
          'code': code,
          'device_id': widget.session.device,
          if (gps != null && gps.latitude.isFinite && gps.latitude.abs() <= 90)
            'latitude': gps.latitude,
          if (gps != null &&
              gps.longitude.isFinite &&
              gps.longitude.abs() <= 180)
            'longitude': gps.longitude,
          if (gps != null && gps.accuracy.isFinite && gps.accuracy >= 0)
            'accuracy_m': gps.accuracy,
        },
      );
    } on Exception {
      // An unavailable connection must not delay attendance or mask the GPS error.
    }
  }

  Future<void> locate({bool reportFailure = true}) async {
    if (locating || !mounted || !foreground) return;
    final generation = locationGeneration;
    setState(() {
      clearLocation();
      locating = true;
      locationError = null;
    });
    Position? latestGps;
    var readingLocation = true;
    try {
      if (!kIsWeb) {
        if (!await Geolocator.isLocationServiceEnabled()) {
          throw const LocationServiceDisabledException();
        }
        var permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }
        if (![
          LocationPermission.always,
          LocationPermission.whileInUse,
        ].contains(permission)) {
          throw ApiException(
            'Izin lokasi diperlukan. Anda dapat mengaktifkannya di pengaturan perangkat.',
            0,
            code: 'LOCATION_PERMISSION_DENIED',
          );
        }
      }
      if (kIsWeb) await checkBrowserLocationAccess();
      readingLocation = false;
      final api = widget.session.api;
      final response = await api.list('me/attendance-locations');
      if (!mounted || !foreground || generation != locationGeneration) return;
      final challenge = await api.send(
        'attendance/challenges',
        method: 'POST',
        body: {'device_id': widget.session.device, 'action': attendanceAction},
      );
      final receivedAt = DateTime.now().toUtc();
      if (!mounted || !foreground || generation != locationGeneration) return;
      final permission = widget.checkout ? 'allow_check_out' : 'allow_check_in';
      final permittedLocations = response
          .where((row) => row['permissions']?[permission] == true)
          .map((row) => Map<String, dynamic>.from(row['location'] as Map))
          .toList();
      if (permittedLocations.isEmpty) {
        if (reportFailure) {
          unawaited(reportAttendanceFailure('LOCATION_NOT_ALLOWED', null));
        }
        throw ApiException(
          'Belum ada titik yang diizinkan untuk absensi ini.',
          0,
        );
      }
      double distanceTo(Position gps, Json entry) => Geolocator.distanceBetween(
        gps.latitude,
        gps.longitude,
        double.parse(entry['latitude'].toString()),
        double.parse(entry['longitude'].toString()),
      );

      readingLocation = true;
      final gps = await freshAttendancePosition(
        onPosition: (gps) => latestGps = gps,
        hasUncertainRadius: (gps) {
          var overlapsRadius = false;
          for (final entry in permittedLocations) {
            final distance = distanceTo(gps, entry);
            final radius = double.parse(entry['radius_m'].toString());
            if (distance <= radius) return false;
            overlapsRadius |= overlapsAttendanceRadius(gps, distance, radius);
          }
          return overlapsRadius;
        },
      );
      final capturedAt = attendanceCaptureTime(
        gps.timestamp,
        challengeReceivedAt: receivedAt,
        challengeIssuedAt: DateTime.tryParse(
          challenge['issued_at']?.toString() ?? '',
        ),
      );
      Json? location;
      double? closest;
      var closestInRange = false;
      for (final entry in permittedLocations) {
        final d = distanceTo(gps, entry);
        final inRange = d <= double.parse(entry['radius_m'].toString());
        if (closest == null ||
            (inRange && !closestInRange) ||
            (inRange == closestInRange && d < closest)) {
          closest = d;
          closestInRange = inRange;
          location = entry;
        }
      }
      if (!mounted || !foreground || generation != locationGeneration) return;
      final age = DateTime.now().toUtc().difference(gps.timestamp.toUtc());
      final remaining =
          attendanceFixLifetime - (age.isNegative ? Duration.zero : age);
      if (remaining <= Duration.zero) {
        throw ApiException(
          'Lokasi kedaluwarsa. Ketuk Perbarui lokasi.',
          0,
          code: 'LOCATION_EXPIRED',
        );
      }
      setState(() {
        position = gps;
        nearest = location;
        distance = closest;
        locationChallenge = challenge;
        locationCapturedAt = capturedAt;
        locationAge = Stopwatch()..start();
        locationUsableFor = remaining;
      });
      if (reportFailure && !closestInRange) {
        unawaited(reportAttendanceFailure('OUTSIDE_RADIUS', gps));
      }
      locationExpiry = Timer(remaining, () {
        if (!mounted || !foreground || generation != locationGeneration) return;
        setState(() {
          clearLocation();
          locationError =
              'Lokasi kedaluwarsa. Ketuk $clockAction untuk memperbarui GPS.';
        });
      });
    } catch (exception) {
      if (mounted && foreground && generation == locationGeneration) {
        setState(() => locationError = locationFailureMessage(exception));
        if (reportFailure && readingLocation) {
          final code = switch (exception) {
            PermissionDeniedException() => 'LOCATION_PERMISSION_DENIED',
            LocationServiceDisabledException() => 'LOCATION_DISABLED',
            TimeoutException() => 'GPS_TIMEOUT',
            ApiException(:final code) => code ?? 'GPS_UNAVAILABLE',
            _ => 'GPS_UNAVAILABLE',
          };
          unawaited(reportAttendanceFailure(code, latestGps));
        }
      }
    } finally {
      if (mounted) {
        setState(() => locating = false);
        if (foreground && generation != locationGeneration) {
          unawaited(locate(reportFailure: false));
        }
      }
    }
  }

  Future<String> capturePhoto() async {
    final controller = camera;
    if (controller == null || !controller.value.isInitialized) {
      throw ApiException('Kamera belum siap. Silakan coba lagi.', 0);
    }
    final picture = await controller.takePicture();
    try {
      if (await picture.length() > 3750000) {
        throw ApiException('Foto terlalu besar. Silakan ambil ulang.', 0);
      }
      return base64Encode(await picture.readAsBytes());
    } finally {
      try {
        if (!kIsWeb) await File(picture.path).delete();
      } on FileSystemException {
        // The camera cache may already have been cleared.
      }
    }
  }

  Future<void> submit() async {
    if (busy ||
        !foreground ||
        (widget.enrollment ? !consent : !canRequestAttendance)) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    var failedBeforeSubmission = !widget.enrollment;
    try {
      if (!verificationAvailable) {
        throw ApiException(
          'Layanan pengenalan wajah belum diaktifkan di server. Pendaftaran dan absensi akan tersedia setelah layanan dikonfigurasi Admin SDM.',
          503,
          code: 'FACE_PROVIDER_UNAVAILABLE',
        );
      }
      if (!widget.enrollment &&
          !(photoMatching
              ? widget.session.registrationComplete
              : widget.session.faceReady)) {
        throw ApiException(
          'Daftarkan wajah Anda terlebih dahulu melalui menu Profil.',
          403,
          code: 'FACE_ENROLLMENT_REQUIRED',
        );
      }
      String? capturedPhoto;
      if (!widget.enrollment &&
          (!locationReady || locationRemaining < const Duration(seconds: 5))) {
        if (photoMatching) {
          await Future.wait<void>([
            capturePhoto().then<void>((photo) {
              capturedPhoto = photo;
            }),
            locate(),
          ]);
        } else {
          await locate();
        }
        if (!mounted || !locationReady) return;
      }
      final api = widget.session.api;
      final gps = position;
      final capturedAt = locationCapturedAt;
      final challenge = widget.enrollment
          ? await api.send(
              'face/enrollment-challenges',
              method: 'POST',
              body: {'device_id': widget.session.device},
            )
          : locationChallenge!;
      final String capture;
      if (photoMatching) {
        capture = capturedPhoto ?? await capturePhoto();
      } else {
        await camera?.dispose();
        camera = null;
        capture = await NativeFaceCapture().capture(
          nonce: challenge['nonce'],
          enrollment: widget.enrollment,
        );
      }
      if (widget.enrollment) {
        await api.send(
          'face/enrollments',
          method: 'POST',
          body: {
            'device_id': widget.session.device,
            'challenge_id': challenge['challenge_id'],
            'capture': capture,
            'consent': true,
          },
        );
      } else {
        if (!mounted) return;
        if (!locationReady || !identical(locationChallenge, challenge)) {
          throw ApiException(
            'Lokasi berubah atau kedaluwarsa. Periksa lokasi lalu ambil foto lagi.',
            0,
            code: 'LOCATION_EXPIRED',
          );
        }
        failedBeforeSubmission = false;
        await api.send(
          'attendance/$attendanceAction',
          method: 'POST',
          key: randomId(),
          body: {
            'device_id': widget.session.device,
            'challenge_id': challenge['challenge_id'],
            'face_capture': capture,
            'latitude': gps!.latitude,
            'longitude': gps.longitude,
            'accuracy_m': gps.accuracy,
            'captured_at': capturedAt!.toIso8601String(),
            'is_mocked': gps.isMocked,
          },
        );
      }
      await widget.session.refresh();
      if (mounted) {
        message(
          context,
          widget.enrollment
              ? 'Wajah berhasil didaftarkan.'
              : 'Kehadiran berhasil dicatat.',
        );
        if (Navigator.canPop(context)) {
          Navigator.pop(context, widget.enrollment ? null : true);
        }
      }
    } catch (e) {
      if (failedBeforeSubmission) {
        final code = switch (e) {
          ApiException(code: final String code) => code,
          _ => 'FACE_CAPTURE_FAILED',
        };
        unawaited(reportAttendanceFailure(code, position));
      }
      final refreshChallenge =
          !widget.enrollment &&
          e is ApiException &&
          const {
            'CHALLENGE_EXPIRED',
            'LOCATION_EXPIRED',
            'LIVENESS_FAILED',
            'FACE_MISMATCH',
            'FACE_PROVIDER_UNAVAILABLE',
            'FACE_QUALITY_FAILED',
            'FACE_REFERENCE_INVALID',
          }.contains(e.code);
      final description = frontCamera;
      if (mounted && foreground && camera == null && description != null) {
        try {
          await openCamera(description);
        } catch (_) {}
      }
      if (mounted && foreground && refreshChallenge) {
        await locate(reportFailure: false);
      }
      if (mounted && foreground) {
        final retryMessage =
            e is ApiException &&
            (e.code == 'CHALLENGE_EXPIRED' || e.code == 'LOCATION_EXPIRED');
        setState(() {
          error = retryMessage
              ? (locationReady
                    ? 'Lokasi diperbarui. Ketuk $clockAction untuk mencoba lagi.'
                    : null)
              : e.toString();
        });
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!verificationAvailable) {
      return Scaffold(
        appBar: AppBar(
          title: Text(
            widget.enrollment ? 'Pendaftaran wajah' : 'Verifikasi absensi',
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 28),
            const Icon(Icons.face_retouching_natural, size: 76, color: teal),
            const SizedBox(height: 26),
            Heading(
              'Layanan wajah belum aktif',
              subtitle: widget.enrollment
                  ? 'Pendaftaran biometrik belum tersedia.'
                  : 'Clock In dan Clock Out memerlukan verifikasi wajah yang saat ini belum tersedia.',
            ),
            Surface(
              child: Text(
                widget.session.registrationComplete
                    ? 'Pendaftaran wajah Anda sudah tercatat. Verifikasi absensi tersedia setelah layanan diaktifkan.'
                    : 'Anda dapat mendaftarkan foto wajah dari menu Profil.',
                style: const TextStyle(color: muted, height: 1.6),
              ),
            ),
            const SizedBox(height: 28),
            if (!widget.enrollment) ...[
              FilledButton.icon(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) =>
                        RequestForm(session: widget.session, type: 'koreksi'),
                  ),
                ),
                icon: const Icon(Icons.edit_calendar_outlined),
                label: const Text('Ajukan absensi'),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 8, bottom: 8),
                child: Text(
                  'Jam yang diajukan dicatat setelah disetujui.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted, height: 1.5),
                ),
              ),
            ],
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Kembali ke beranda'),
            ),
          ],
        ),
      );
    }
    final inside = insideRadius;
    return PopScope(
      canPop: !widget.requiredEnrollment,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: !widget.requiredEnrollment,
          actions: [
            if (widget.requiredEnrollment)
              IconButton(
                tooltip: 'Keluar',
                onPressed: busy
                    ? null
                    : () async {
                        try {
                          await widget.session.logout();
                        } catch (e) {
                          if (context.mounted) {
                            message(context, e);
                          }
                        }
                      },
                icon: const Icon(Icons.logout),
              ),
          ],
          title: Text(widget.enrollment ? 'Pendaftaran wajah' : clockAction),
        ),
        body: LayoutBuilder(
          builder: (context, viewport) => SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.enrollment)
                  const Heading(
                    'Kenali wajah Anda',
                    subtitle:
                        'Posisikan wajah di tengah dan pastikan pencahayaan cukup.',
                  ),
                if (!widget.enrollment) ...[
                  Surface(
                    child: Row(
                      children: [
                        Icon(
                          Icons.location_on_outlined,
                          color: inside ? Colors.green : teal,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                nearest?['name'] ?? 'Lokasi belum tersedia',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 7),
                              Text(
                                distance == null
                                    ? (locating
                                          ? 'Mengambil lokasi terbaru...'
                                          : locationError ??
                                                'Ketuk Perbarui lokasi untuk membaca posisi perangkat.')
                                    : '${inside ? 'Dalam radius' : 'Di luar radius'} · ${distance!.round()} m / ${nearest!['radius_m']} m',
                                style: const TextStyle(color: muted),
                              ),
                              if (position != null)
                                Text(
                                  'Akurasi GPS ${position!.accuracy.round()} m',
                                  style: const TextStyle(
                                    color: muted,
                                    fontSize: 12,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Perbarui lokasi',
                          onPressed: busy || locating ? null : locate,
                          icon: const Icon(Icons.my_location),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      error!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: AspectRatio(
                    aspectRatio: kIsWeb
                        ? (viewport.maxWidth - 40) /
                              pwaCaptureHeight(
                                viewport.biggest,
                                enrollment: widget.enrollment,
                              )
                        : 3 / 4,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        camera?.value.isInitialized == true
                            ? CapturePreview(camera!)
                            : Container(
                                color: panel,
                                child: const Center(
                                  child: Icon(
                                    Icons.camera_alt_outlined,
                                    size: 50,
                                    color: muted,
                                  ),
                                ),
                              ),
                        Center(
                          child: FractionallySizedBox(
                            widthFactor: .7,
                            heightFactor: .72,
                            child: Container(
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: Colors.white70,
                                  width: 2,
                                ),
                                borderRadius: BorderRadius.circular(200),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 16,
                          bottom: 16,
                          right: 16,
                          child: Text(
                            widget.session.employee['name'] ?? '',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              shadows: [Shadow(blurRadius: 5)],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                if (widget.enrollment) ...[
                  if (widget.session.faceReady)
                    const Surface(
                      child: Text(
                        'Data wajah Anda sudah terdaftar. Hubungi Admin SDM jika perlu pendaftaran ulang.',
                      ),
                    ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: consent,
                    onChanged: busy
                        ? null
                        : (value) => setState(() => consent = value ?? false),
                    title: const Text(
                      'Saya menyetujui penggunaan data wajah untuk verifikasi absensi.',
                      style: TextStyle(fontSize: 13, height: 1.5),
                    ),
                  ),
                ],
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed:
                        busy ||
                            (!widget.enrollment && !canRequestAttendance) ||
                            initializing ||
                            camera?.value.isInitialized != true ||
                            (widget.enrollment &&
                                (!consent || widget.session.faceReady))
                        ? null
                        : submit,
                    icon: Icon(widget.checkout ? Icons.logout : Icons.login),
                    label: Text(
                      locating
                          ? 'Memperbarui GPS…'
                          : busy
                          ? 'Memproses…'
                          : widget.enrollment
                          ? 'Daftarkan wajah'
                          : clockAction,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
