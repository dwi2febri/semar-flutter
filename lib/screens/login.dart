import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter_svg/flutter_svg.dart';
import '../core/api.dart';
import '../core/ui.dart';
import 'password_recovery_dialog.dart';
import 'profile_support.dart';

class LoginScreen extends StatefulWidget {
  final Session session;
  const LoginScreen({super.key, required this.session});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final form = GlobalKey<FormState>();
  final id = TextEditingController();
  final password = TextEditingController();
  bool hidden = true, passwordBusy = false, biometricBusy = false;
  bool showPasswordLogin = false;
  String? error;

  bool get hasAndroidBiometricLock =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      widget.session.biometricLockPending;

  bool get biometricOnly => hasAndroidBiometricLock && !showPasswordLogin;

  void switchLoginMethod() {
    FocusScope.of(context).unfocus();
    password.clear();
    setState(() {
      showPasswordLogin = !showPasswordLogin;
      hidden = true;
      error = null;
    });
  }

  bool get busy => passwordBusy || biometricBusy;
  @override
  void dispose() {
    id.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> login() async {
    if (busy || form.currentState?.validate() != true) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      passwordBusy = true;
      error = null;
    });
    try {
      await widget.session.login(id.text, password.text);
    } catch (e) {
      if (mounted) {
        setState(() => error = e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => passwordBusy = false);
      }
    }
  }

  Future<void> unlockWithBiometrics() async {
    if (busy) return;
    if (!widget.session.biometricLockPending) {
      message(
        context,
        'Masuk dengan kata sandi, lalu aktifkan biometrik di Profil → Keamanan akun.',
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      biometricBusy = true;
      error = null;
    });
    try {
      if (!await widget.session.unlockWithBiometrics() && mounted) {
        setState(
          () => error =
              'Biometrik belum berhasil. Coba lagi atau masukkan kata sandi.',
        );
      }
    } catch (failure) {
      if (mounted) setState(() => error = failure.toString());
    } finally {
      if (mounted) setState(() => biometricBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: mobileBackground,
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: form,
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(child: Brand(width: 252)),
                      const SizedBox(height: 15),
                      SvgPicture.asset(
                        'assets/login-calendar.svg',
                        colorMapper: _CalendarAccent(
                          AppPalette.of(context).primary,
                        ),
                        height: (constraints.maxHeight * .26).clamp(108, 205),
                        semanticsLabel: 'Ilustrasi kalender dan jam',
                      ),
                      const SizedBox(height: 18),
                      if (biometricOnly)
                        const Heading(
                          'Selamat datang kembali',
                          subtitle: 'Gunakan biometrik untuk membuka SEMAR.',
                        )
                      else ...[
                        const Heading(
                          'Selamat datang',
                          subtitle:
                              'Masuk dengan ID pegawai dan kata sandi akun BKK Jateng Anda.',
                        ),
                        TextFormField(
                          controller: id,
                          enabled: !busy,
                          autofillHints: const [AutofillHints.username],
                          textInputAction: TextInputAction.next,
                          autocorrect: false,
                          decoration: field('ID pegawai', Icons.person_outline),
                          validator: (value) =>
                              value == null || value.trim().isEmpty
                              ? 'ID pegawai wajib diisi.'
                              : null,
                        ),
                        const SizedBox(height: 13),
                        TextFormField(
                          controller: password,
                          enabled: !busy,
                          obscureText: hidden,
                          autofillHints: const [AutofillHints.password],
                          onEditingComplete: () {},
                          decoration: field('Kata sandi', Icons.lock_outline)
                              .copyWith(
                                suffixIcon: IconButton(
                                  tooltip: hidden
                                      ? 'Tampilkan kata sandi'
                                      : 'Sembunyikan kata sandi',
                                  onPressed: () =>
                                      setState(() => hidden = !hidden),
                                  icon: Icon(
                                    hidden
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                  ),
                                ),
                              ),
                          validator: (value) => value == null || value.isEmpty
                              ? 'Kata sandi wajib diisi.'
                              : null,
                        ),
                      ],
                      if (error != null) ...[
                        const SizedBox(height: 12),
                        Semantics(
                          liveRegion: true,
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xfffff1f2),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xfffecdd3),
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  error ==
                                          'Silakan periksa koneksi internet Anda.'
                                      ? Icons.wifi_off_rounded
                                      : Icons.info_outline,
                                  size: 20,
                                  color: accentRed,
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Text(
                                    error!,
                                    style: const TextStyle(
                                      color: accentRed,
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      if (biometricOnly) ...[
                        PaletteAction(
                          onPressed: busy ? null : unlockWithBiometrics,
                          child: biometricBusy
                              ? const BouncingDots(dotSize: 6)
                              : const Wrap(
                                  alignment: WrapAlignment.center,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 8,
                                  children: [
                                    Icon(Icons.fingerprint, size: 22),
                                    Text('Masuk dengan biometrik'),
                                  ],
                                ),
                        ),
                        const SizedBox(height: 12),
                        TextButton(
                          onPressed: busy ? null : switchLoginMethod,
                          child: const Text('Gunakan kata sandi'),
                        ),
                      ] else ...[
                        Row(
                          children: [
                            Expanded(
                              child: PaletteAction(
                                onPressed: busy ? null : login,
                                child: passwordBusy
                                    ? const BouncingDots(dotSize: 6)
                                    : const Text('Masuk'),
                              ),
                            ),
                            if (!kIsWeb && !hasAndroidBiometricLock)
                              const SizedBox(width: 10),
                            if (!kIsWeb && !hasAndroidBiometricLock)
                              SizedBox.square(
                                dimension: 54,
                                child: IconButton.outlined(
                                  tooltip: 'Masuk dengan biometrik',
                                  onPressed: busy ? null : unlockWithBiometrics,
                                  style: IconButton.styleFrom(
                                    foregroundColor: AppPalette.of(
                                      context,
                                    ).accent,
                                    backgroundColor: AppPalette.of(
                                      context,
                                    ).blush,
                                    side: const BorderSide(color: mobileBorder),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  icon: biometricBusy
                                      ? const BouncingDots(dotSize: 4)
                                      : const Icon(Icons.fingerprint),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (hasAndroidBiometricLock)
                          TextButton(
                            onPressed: busy ? null : switchLoginMethod,
                            child: const Text('Kembali ke biometrik'),
                          ),
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            TextButton(
                              onPressed: busy
                                  ? null
                                  : () async {
                                      final reset = await showDialog<bool>(
                                        context: context,
                                        barrierDismissible: false,
                                        builder: (_) => PasswordRecoveryDialog(
                                          api: widget.session.api,
                                        ),
                                      );
                                      if (reset == true && context.mounted) {
                                        setState(() => error = null);
                                        password.clear();
                                        message(
                                          context,
                                          'Kata sandi SSO berhasil direset. Silakan masuk dengan kata sandi baru.',
                                        );
                                      }
                                    },
                              child: const Text(
                                'Reset password',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                            const Text('|', style: TextStyle(color: muted)),
                            TextButton(
                              onPressed: () => showSupportContacts(
                                context,
                                widget.session.api,
                              ),
                              child: const Text(
                                'Butuh bantuan?',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  InputDecoration field(String label, IconData icon) => InputDecoration(
    labelText: label,
    filled: false,
    prefixIcon: Icon(icon, color: navy),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(13),
      borderSide: const BorderSide(color: mobileBorder),
    ),
  );
}

class _CalendarAccent extends ColorMapper {
  final Color primary;
  const _CalendarAccent(this.primary);

  @override
  Color substitute(
    String? id,
    String elementName,
    String attributeName,
    Color color,
  ) {
    return switch (color.toARGB32()) {
      0xfff75c61 => Color.lerp(primary, Colors.white, .30)!,
      0xff8e1734 => Color.lerp(primary, Colors.black, .25)!,
      0xfffac0c1 => Color.lerp(primary, Colors.white, .72)!,
      0xffb91936 || 0xffe14450 || 0xffc52b3e || 0xffe74251 => primary,
      _ => color,
    };
  }

  @override
  bool operator ==(Object other) =>
      other is _CalendarAccent && other.primary == primary;

  @override
  int get hashCode => primary.hashCode;
}
