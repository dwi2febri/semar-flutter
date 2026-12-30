import '../core/camera_access.dart';
import '../core/capture_preview.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/ui.dart';

class FaceRegistrationScreen extends StatefulWidget {
  final Session session;
  final bool requiredEnrollment;
  final bool reregister;
  const FaceRegistrationScreen({
    super.key,
    required this.session,
    this.requiredEnrollment = false,
    this.reregister = false,
  });

  @override
  State<FaceRegistrationScreen> createState() => _FaceRegistrationScreenState();
}

class _FaceRegistrationScreenState extends State<FaceRegistrationScreen>
    with WidgetsBindingObserver {
  CameraController? camera;
  final currentPassword = TextEditingController();
  XFile? photo;
  Json? challenge;
  String? error;
  bool initializing = false, busy = false, consent = false;

  bool get registered =>
      widget.session.registrationComplete && !widget.reregister;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!registered) initialize();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    camera?.dispose();
    currentPassword.dispose();
    removePhoto();
    super.dispose();
  }

  Future<void> removePhoto() async {
    final previous = photo;
    photo = null;
    if (previous != null) {
      try {
        if (!kIsWeb) await File(previous.path).delete();
      } on FileSystemException {
        /* Camera cache may already be cleared. */
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (releaseCameraForLifecycle(state, web: kIsWeb)) {
      final previous = camera;
      camera = null;
      previous?.dispose();
    } else if (state == AppLifecycleState.resumed &&
        photo == null &&
        !registered) {
      initialize();
    }
  }

  Future<void> initialize() async {
    if (initializing || busy || camera != null) return;
    initializing = true;
    try {
      final devices = await captureCameras();
      final front =
          devices
              .where((item) => item.lensDirection == CameraLensDirection.front)
              .firstOrNull ??
          (kIsWeb
              ? devices
                    .where(
                      (camera) =>
                          camera.lensDirection == CameraLensDirection.external,
                    )
                    .firstOrNull
              : null);
      if (front == null) {
        throw ApiException(
          'Kamera depan diperlukan untuk mendaftarkan wajah.',
          0,
        );
      }
      final controller = CameraController(
        front,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      try {
        await controller.initialize();
      } catch (_) {
        await controller.dispose();
        rethrow;
      }
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        camera = controller;
        error = null;
      });
    } catch (exception) {
      if (mounted) {
        setState(
          () => error = exception is ApiException
              ? exception.message
              : exception is CameraException
              ? 'Izinkan akses kamera untuk mengambil foto wajah. Periksa pengaturan izin aplikasi bila kamera belum terbuka.'
              : 'Kamera belum dapat dibuka. Izinkan akses kamera lalu coba lagi.',
        );
      }
    } finally {
      initializing = false;
    }
  }

  Future<void> capture() async {
    if (busy || camera?.value.isInitialized != true) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final nextChallenge = await widget.session.api.send(
        'face/registration-challenges',
        method: 'POST',
        body: {'device_id': widget.session.device},
      );
      final nextPhoto = await camera!.takePicture();
      if (!mounted) {
        if (!kIsWeb) await File(nextPhoto.path).delete();
        return;
      }
      setState(() {
        photo = nextPhoto;
        challenge = nextChallenge;
      });
    } catch (exception) {
      if (mounted) {
        setState(
          () => error = exception is ApiException
              ? exception.toString()
              : 'Foto belum berhasil diambil. Silakan coba lagi.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit() async {
    if (busy || !consent || photo == null || challenge == null) return;
    if (widget.reregister && currentPassword.text.isEmpty) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final capturedPhoto = photo!;
      final length = await capturedPhoto.length();
      if (length == 0 || length > 3 * 1024 * 1024) {
        throw ApiException(
          'Foto wajah kosong atau terlalu besar. Ambil ulang foto.',
          0,
        );
      }
      final result = await widget.session.api.send(
        'face/registration-photos',
        method: 'POST',
        body: {
          'device_id': widget.session.device,
          'challenge_id': challenge!['challenge_id'],
          'consent': '1',
          'capture': base64Encode(await capturedPhoto.readAsBytes()),
          if (widget.reregister) 'current_password': currentPassword.text,
        },
      );
      widget.session.acceptFaceRegistration(
        Map<String, dynamic>.from(result['data'] as Map),
      );
      await removePhoto();
      if (mounted) {
        if (widget.reregister) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Foto wajah berhasil diperbarui.')),
          );
        }
        if (!widget.requiredEnrollment && Navigator.canPop(context)) {
          Navigator.pop(context);
        } else {
          setState(() {});
        }
      }
    } catch (exception) {
      if (mounted) {
        if (exception is ApiException &&
            const {
              'FACE_QUALITY_FAILED',
              'FACE_PHOTO_INVALID',
            }.contains(exception.code)) {
          await removePhoto();
          challenge = null;
        }
        if (mounted) setState(() => error = exception.toString());
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> register() async {
    if (busy || !consent) return;
    if (widget.reregister && currentPassword.text.isEmpty) return;
    if (photo == null) await capture();
    if (mounted && photo != null && challenge != null) await submit();
  }

  Widget registrationActions(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: consent,
                    onChanged: busy
                        ? null
                        : (value) => setState(() => consent = value ?? false),
                    title: const Text(
                      'Saya menyetujui penyimpanan foto wajah untuk pendaftaran dan verifikasi absensi.',
                      style: TextStyle(fontSize: 12, height: 1.35),
                    ),
                  ),
                  Row(
                    children: [
                      if (photo != null) ...[
                        IconButton.outlined(
                          tooltip: 'Ambil ulang foto',
                          onPressed: busy
                              ? null
                              : () async {
                                  await removePhoto();
                                  challenge = null;
                                  if (mounted) setState(() {});
                                  await initialize();
                                },
                          icon: const Icon(Icons.refresh),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: FilledButton.icon(
                          onPressed:
                              busy ||
                                  !consent ||
                                  (photo == null &&
                                      camera?.value.isInitialized != true) ||
                                  (widget.reregister &&
                                      currentPassword.text.isEmpty)
                              ? null
                              : register,
                          icon: const Icon(Icons.face_retouching_natural),
                          label: Text(
                            busy
                                ? 'Mendaftarkan...'
                                : widget.reregister
                                ? 'Daftarkan ulang'
                                : 'Daftarkan',
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !widget.requiredEnrollment,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.reregister ? 'Daftarkan ulang wajah' : 'Pendaftaran wajah',
          ),
          automaticallyImplyLeading: !widget.requiredEnrollment,
          actions: [
            if (widget.requiredEnrollment)
              TextButton(
                onPressed: busy ? null : () => widget.session.logout(),
                child: const Text('Keluar'),
              ),
          ],
        ),
        bottomNavigationBar: registered ? null : registrationActions(context),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) => Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                        children: [
                          Heading(
                            registered
                                ? 'Foto wajah sudah terdaftar'
                                : widget.reregister
                                ? 'Ambil foto wajah baru'
                                : 'Daftarkan wajah Anda',
                            subtitle: registered
                                ? 'Pendaftaran dilakukan dari akun Anda melalui aplikasi.'
                                : widget.reregister
                                ? null
                                : 'Pastikan hanya wajah Anda terlihat jelas di kamera depan dengan pencahayaan cukup.',
                          ),
                          if (registered) ...[
                            const Surface(
                              child: Column(
                                children: [
                                  Icon(
                                    Icons.check_circle_outline,
                                    color: teal,
                                    size: 64,
                                  ),
                                  SizedBox(height: 16),
                                  Text(
                                    'Foto tersimpan dengan aman',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 18,
                                    ),
                                  ),
                                  SizedBox(height: 12),
                                  Text(
                                    'Foto wajah Anda telah didaftarkan dari perangkat mobile.',
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                            Surface(
                              child: Text(
                                widget.session.faceReady
                                    ? 'Wajah siap digunakan untuk verifikasi absensi.'
                                    : widget
                                              .session
                                              .onboarding['photo_matching_available'] ==
                                          true
                                    ? 'Foto terdaftar digunakan sebagai referensi pencocokan wajah saat absensi.'
                                    : 'Foto sudah terdaftar. Pencocokan wajah dan pemeriksaan wajah hidup untuk absensi belum aktif.',
                                style: const TextStyle(height: 1.5),
                              ),
                            ),
                            if (!widget.session.faceReady) ...[
                              const SizedBox(height: 16),
                              if (widget.session.profile['initial_password'] ==
                                  true)
                                const Text(
                                  'Ubah kata sandi awal di Profil sebelum mendaftarkan ulang wajah.',
                                )
                              else
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      Navigator.of(context).push<void>(
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              FaceRegistrationScreen(
                                                session: widget.session,
                                                reregister: true,
                                              ),
                                        ),
                                      ),
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('Daftarkan ulang wajah'),
                                ),
                            ],
                          ] else ...[
                            ClipRRect(
                              borderRadius: BorderRadius.circular(20),
                              child: SizedBox(
                                height:
                                    (constraints.maxHeight -
                                            (widget.reregister ? 92 : 150))
                                        .clamp(
                                          widget.reregister ? 80.0 : 180.0,
                                          560.0,
                                        )
                                        .toDouble(),
                                child: ColoredBox(
                                  color: const Color(0xff14202b),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      if (photo != null)
                                        (kIsWeb
                                            ? Image.network(
                                                photo!.path,
                                                fit: BoxFit.contain,
                                              )
                                            : Image.file(
                                                File(photo!.path),
                                                fit: BoxFit.contain,
                                              ))
                                      else if (camera?.value.isInitialized ==
                                          true)
                                        CapturePreview(camera!)
                                      else
                                        const Center(
                                          child: Icon(
                                            Icons.camera_alt_outlined,
                                            size: 52,
                                            color: Colors.white54,
                                          ),
                                        ),
                                      if (photo == null)
                                        Center(
                                          child: FractionallySizedBox(
                                            widthFactor: .60,
                                            heightFactor: .75,
                                            child: Container(
                                              decoration: BoxDecoration(
                                                border: Border.all(
                                                  color: Colors.white70,
                                                  width: 2,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(200),
                                              ),
                                            ),
                                          ),
                                        ),
                                      Positioned(
                                        left: 14,
                                        bottom: 14,
                                        right: 14,
                                        child: Text(
                                          widget.session.employee['name'] ?? '',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w700,
                                            shadows: [Shadow(blurRadius: 6)],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            if (error != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: Text(
                                  error!,
                                  style: const TextStyle(color: Colors.red),
                                ),
                              ),
                            if (camera == null && photo == null)
                              TextButton.icon(
                                onPressed: busy ? null : initialize,
                                icon: const Icon(Icons.refresh),
                                label: const Text('Coba buka kamera'),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (widget.reregister)
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                      child: TextField(
                        controller: currentPassword,
                        obscureText: true,
                        enabled: !busy,
                        autocorrect: false,
                        enableSuggestions: false,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Kata sandi saat ini',
                          prefixIcon: Icon(Icons.lock_outline),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
