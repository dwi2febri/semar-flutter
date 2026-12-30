import 'package:flutter/services.dart';
import 'api.dart';

/// Native SDK implementations return signed provider evidence, never a local match boolean.
abstract interface class FaceCaptureGateway {
  Future<String> capture({required String nonce, required bool enrollment});
}

class NativeFaceCapture implements FaceCaptureGateway {
  static const channel = MethodChannel('siabsen/face_sdk');
  @override
  Future<String> capture({
    required String nonce,
    required bool enrollment,
  }) async {
    try {
      final capture = await channel.invokeMethod<String>('capture', {
        'nonce': nonce,
        'enrollment': enrollment,
      });
      if (capture == null || capture.isEmpty) {
        throw ApiException('Bukti verifikasi wajah tidak tersedia.', 0);
      }
      return capture;
    } on MissingPluginException {
      throw ApiException(
        'Pendaftaran wajah belum tersedia pada versi aplikasi ini. Hubungi Admin SDM.',
        0,
      );
    }
  }
}
