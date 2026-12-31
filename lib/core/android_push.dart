import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'api.dart';

class AndroidPushController with WidgetsBindingObserver {
  static const channel = MethodChannel('com.bkkjateng.siabsen/push');
  final Session session;
  final VoidCallback openInbox;
  final Api Function(String, String) createApi;
  Timer? _retry;
  bool _running = false;
  bool _again = false;
  bool _disposed = false;
  bool _pendingOpen = false;
  String? _registeredAccess;
  String? _registeredToken;
  String? _registeredBase;

  AndroidPushController({
    required this.session,
    required this.openInbox,
    Api Function(String, String)? createApi,
  }) : createApi = createApi ?? _api;

  static Api _api(String base, String access) =>
      Api(base: base)..token = access;

  bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  void start() {
    if (!supported) return;
    WidgetsBinding.instance.addObserver(this);
    session.addListener(sync);
    channel.setMethodCallHandler((call) async {
      if (call.method == 'tokenRefresh') {
        _registeredToken = null;
        sync();
      } else if (call.method == 'notificationOpened') {
        _open(call.arguments);
      }
    });
    unawaited(_initial());
    sync();
  }

  Future<void> _initial() async {
    try {
      _open(await channel.invokeMethod<String>('takeInitialNotification'));
    } catch (_) {
      // Push availability must not prevent login or attendance.
    }
  }

  void _open(dynamic id) {
    if (id is! String || !RegExp(r'^[1-9][0-9]{0,18}$').hasMatch(id)) return;
    _pendingOpen = true;
    _showInbox();
  }

  void _showInbox() {
    if (_disposed ||
        !_pendingOpen ||
        !session.signedIn ||
        session.requiresFaceRegistration) {
      return;
    }
    _pendingOpen = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed && session.signedIn && !session.requiresFaceRegistration) {
        openInbox();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) sync();
  }

  void sync() {
    if (_disposed || !supported) return;
    _showInbox();
    if (!session.signedIn) {
      unawaited(
        channel.invokeMethod<void>('setSignedIn', false).catchError((_) {}),
      );
    }
    if (_running) {
      _again = true;
      return;
    }
    unawaited(_synchronize());
  }

  Future<void> _unlink(String access, String base) async {
    final api = createApi(base, access);
    try {
      await api.send(
        'devices/push-token',
        method: 'DELETE',
        body: {'device_id': session.device},
        timeout: const Duration(seconds: 8),
      );
    } catch (_) {
      // Server logout also revokes the token binding through the session FK.
    } finally {
      api.client.close();
    }
  }

  Future<void> _synchronize() async {
    _running = true;
    _retry?.cancel();
    try {
      final access = session.signedIn ? session.api.token : null;
      if (access == null) {
        await channel.invokeMethod<void>('setSignedIn', false);
        final oldAccess = _registeredAccess;
        final oldBase = _registeredBase;
        _registeredAccess = null;
        _registeredToken = null;
        _registeredBase = null;
        if (oldAccess != null && oldBase != null) {
          await _unlink(oldAccess, oldBase);
        }
        return;
      }
      final permitted =
          await channel.invokeMethod<bool>('requestPermission') ?? false;
      if (!permitted) {
        await channel.invokeMethod<void>('setSignedIn', false);
        return;
      }
      final token = await channel.invokeMethod<String>('getToken');
      if (token == null ||
          token.isEmpty ||
          _disposed ||
          !session.signedIn ||
          session.api.token != access) {
        return;
      }
      final base = session.api.base;
      if (_registeredAccess != access ||
          _registeredToken != token ||
          _registeredBase != base) {
        final api = createApi(base, access);
        try {
          await api.send(
            'devices/push-token',
            method: 'POST',
            body: {
              'provider': 'fcm',
              'device_id': session.device,
              'token': token,
            },
            timeout: const Duration(seconds: 10),
          );
        } finally {
          api.client.close();
        }
        if (_disposed ||
            !session.signedIn ||
            session.api.token != access ||
            session.api.base != base) {
          await _unlink(access, base);
          return;
        }
        _registeredAccess = access;
        _registeredToken = token;
        _registeredBase = base;
      }
      await channel.invokeMethod<void>('setSignedIn', true);
    } catch (_) {
      // Offline devices and a backend awaiting FCM configuration remain usable.
    } finally {
      _running = false;
      if (!_disposed && session.signedIn) {
        _retry = Timer(const Duration(minutes: 5), sync);
      }
      if (_again && !_disposed) {
        _again = false;
        sync();
      }
    }
  }

  void dispose() {
    _disposed = true;
    _retry?.cancel();
    if (!supported) return;
    session.removeListener(sync);
    WidgetsBinding.instance.removeObserver(this);
    channel.setMethodCallHandler(null);
  }
}
