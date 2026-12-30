import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api.dart';
import '../core/ui.dart';

enum _Step { email, otp, password }

class PasswordRecoveryDialog extends StatefulWidget {
  final Api api;
  const PasswordRecoveryDialog({super.key, required this.api});

  @override
  State<PasswordRecoveryDialog> createState() => _PasswordRecoveryDialogState();
}

class _PasswordRecoveryDialogState extends State<PasswordRecoveryDialog> {
  final form = GlobalKey<FormState>();
  final email = TextEditingController();
  final otp = TextEditingController();
  final password = TextEditingController();
  final confirmation = TextEditingController();
  _Step step = _Step.email;
  String? recoveryId, error, notice;
  bool busy = false, obscure = true;

  @override
  void dispose() {
    for (final controller in [email, otp, password, confirmation]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> submit({bool resend = false}) async {
    if (busy || (!resend && !form.currentState!.validate())) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    try {
      if (resend) {
        await widget.api.send(
          'auth/password/resend',
          method: 'POST',
          body: {'recovery_id': recoveryId},
        );
        if (mounted) {
          otp.clear();
          setState(
            () => notice = 'Jika email terdaftar, gunakan kode OTP terbaru.',
          );
        }
        return;
      }
      switch (step) {
        case _Step.email:
          final result = await widget.api.send(
            'auth/password/forgot',
            method: 'POST',
            body: {'email': email.text.trim()},
          );
          if (!mounted) return;
          final id = result['recovery_id'];
          if (id is! String || id.isEmpty) {
            throw ApiException('Sesi reset belum dapat dibuat.', 0);
          }
          recoveryId = id;
          setState(() => step = _Step.otp);
        case _Step.otp:
          await widget.api.send(
            'auth/password/verify',
            method: 'POST',
            body: {'recovery_id': recoveryId, 'otp_code': otp.text},
          );
          if (!mounted) return;
          otp.clear();
          setState(() => step = _Step.password);
        case _Step.password:
          await widget.api.send(
            'auth/password/reset',
            method: 'POST',
            body: {
              'recovery_id': recoveryId,
              'password': password.text,
              'password_confirmation': confirmation.text,
            },
          );
          if (mounted) Navigator.of(context).pop(true);
      }
    } catch (failure) {
      if (mounted) {
        setState(
          () => error = failure is ApiException
              ? failure.message
              : 'Permintaan belum berhasil. Silakan coba lagi.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void restart() {
    recoveryId = null;
    otp.clear();
    password.clear();
    confirmation.clear();
    setState(() {
      step = _Step.email;
      error = null;
      notice = null;
      obscure = true;
    });
  }

  Widget field(
    TextEditingController controller,
    String label,
    IconData icon,
    String? Function(String?) validator, {
    TextInputType? keyboard,
    List<TextInputFormatter>? formatters,
    List<String>? autofill,
    bool secret = false,
    bool reveal = false,
  }) => TextFormField(
    key: ValueKey(label),
    controller: controller,
    enabled: !busy,
    keyboardType: keyboard,
    inputFormatters: formatters,
    autofillHints: autofill,
    autocorrect: false,
    obscureText: secret && obscure,
    decoration: InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon),
      suffixIcon: reveal
          ? IconButton(
              onPressed: busy ? null : () => setState(() => obscure = !obscure),
              tooltip: obscure
                  ? 'Tampilkan kata sandi'
                  : 'Sembunyikan kata sandi',
              icon: Icon(
                obscure
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
            )
          : null,
    ),
    validator: validator,
    textInputAction: reveal ? TextInputAction.next : TextInputAction.done,
    onFieldSubmitted: reveal ? null : (_) => submit(),
  );

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final (description, action) = switch (step) {
      _Step.email => (
        'Masukkan email yang terdaftar di SSO untuk menerima kode OTP.',
        'Kirim OTP',
      ),
      _Step.otp => (
        'Jika email terdaftar, kode 6 digit akan dikirim ke alamat tersebut. Periksa kotak masuk dan folder spam.',
        'Verifikasi OTP',
      ),
      _Step.password => (
        'Buat kata sandi baru untuk akun SSO Anda. Gunakan minimal 12 karakter.',
        'Simpan kata sandi',
      ),
    };
    return PopScope(
      canPop: !busy,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: palette.blush,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(9),
                          child: Icon(Icons.lock_reset, color: palette.accent),
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Reset password SSO',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Tutup',
                        onPressed: busy
                            ? null
                            : () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    description,
                    style: const TextStyle(color: muted, height: 1.45),
                  ),
                  const SizedBox(height: 18),
                  if (step == _Step.email)
                    field(
                      email,
                      'Alamat email',
                      Icons.mail_outline,
                      (value) =>
                          RegExp(
                            r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                          ).hasMatch(value?.trim() ?? '')
                          ? null
                          : 'Masukkan alamat email yang valid.',
                      keyboard: TextInputType.emailAddress,
                      autofill: const [AutofillHints.email],
                    ),
                  if (step == _Step.otp)
                    field(
                      otp,
                      'Kode OTP',
                      Icons.pin_outlined,
                      (value) =>
                          value?.length == 6 ? null : 'Masukkan 6 digit OTP.',
                      keyboard: TextInputType.number,
                      autofill: const [AutofillHints.oneTimeCode],
                      formatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(6),
                      ],
                    ),
                  if (step == _Step.password) ...[
                    field(
                      password,
                      'Kata sandi baru',
                      Icons.lock_outline,
                      (value) =>
                          (value?.length ?? 0) < 12 ||
                              (value?.length ?? 0) > 128
                          ? 'Gunakan 12–128 karakter.'
                          : null,
                      secret: true,
                      reveal: true,
                      autofill: const [AutofillHints.newPassword],
                    ),
                    const SizedBox(height: 12),
                    field(
                      confirmation,
                      'Konfirmasi kata sandi',
                      Icons.lock_outline,
                      (value) => value == password.text
                          ? null
                          : 'Konfirmasi kata sandi tidak cocok.',
                      secret: true,
                    ),
                  ],
                  if (error != null || notice != null) ...[
                    const SizedBox(height: 12),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        error ?? notice!,
                        style: TextStyle(
                          color: error == null
                              ? palette.accent
                              : Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: busy ? null : submit,
                    child: busy ? const BouncingDots(dotSize: 5) : Text(action),
                  ),
                  if (step != _Step.email)
                    Wrap(
                      alignment: WrapAlignment.center,
                      children: [
                        TextButton(
                          onPressed: busy ? null : restart,
                          child: Text(
                            step == _Step.otp ? 'Ubah email' : 'Mulai ulang',
                          ),
                        ),
                        if (step == _Step.otp)
                          TextButton(
                            onPressed: busy ? null : () => submit(resend: true),
                            child: const Text('Kirim ulang OTP'),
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
}
