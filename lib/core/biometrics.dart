import 'package:flutter/services.dart';

class DeviceBiometrics {
  const DeviceBiometrics();

  static const _channel = MethodChannel('com.bkkjateng.siabsen/biometrics');

  Future<bool> isAvailable() => _call('isAvailable');

  Future<bool> authenticate() => _call('authenticate');

  Future<bool> _call(String method) async {
    try {
      return await _channel.invokeMethod<bool>(method) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
