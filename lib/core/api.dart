import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:open_filex/open_filex.dart';

import 'package:camera/camera.dart' show XFile;

import 'avatar_cache.dart';
import 'biometrics.dart';
import 'web_download_stub.dart'
    if (dart.library.js_interop) 'web_download.dart';
import 'api_transport.dart'
    if (dart.library.js_interop) 'api_transport_web.dart';

typedef Json = Map<String, dynamic>;

class NamedUploadFile extends XFile {
  @override
  final String name;

  NamedUploadFile(super.path, {required this.name});
}

class ApiException implements Exception {
  final String message;
  final int status;
  final String? code;
  ApiException(this.message, this.status, {this.code});
  @override
  String toString() => message;
}

class Api {
  final http.Client client;
  String base;
  String? _token;
  AvatarCache? _avatarCache;
  String? _avatarScope;
  Future<void> _avatarCleanup = Future.value();
  VoidCallback? onUnauthorized;

  String? get token => _token;

  set token(String? value) {
    if (_token == value) return;
    final previous = _token;
    _token = value;
    if (previous != null) _avatarCleanup = clearAvatars(previous);
  }

  AvatarCache? get avatarCache {
    final scope = AvatarCache.scopeFor(base, token);
    if (scope == null) return null;
    if (_avatarScope != scope) {
      final previous = _avatarCache;
      if (previous != null) unawaited(previous.close());
      _avatarScope = scope;
      _avatarCache = AvatarCache.forScope(scope);
    }
    return _avatarCache;
  }

  Future<void> clearAvatars(String? sessionToken, {String? server}) async {
    final scope = AvatarCache.scopeFor(server ?? base, sessionToken);
    if (scope == null) return;
    final cache = _avatarScope == scope ? _avatarCache : null;
    if (cache != null) {
      _avatarCache = null;
      _avatarScope = null;
      await cache.close();
    } else {
      await AvatarCache.forScope(scope).close();
    }
  }

  Api({http.Client? client, String? base})
    : client = client ?? createApiClient(),
      base =
          base ??
          (kIsWeb
              ? Uri.base.resolve('/api/v1').toString()
              : const String.fromEnvironment(
                  'API_BASE_URL',
                  defaultValue: 'https://siabsen.bkkjateng.co.id/api/v1',
                ));

  Uri uri(String path) {
    final value = Uri.parse('${base.replaceAll(RegExp(r"/+$"), "")}/$path');
    final localWeb =
        kIsWeb &&
        value.origin == Uri.base.origin &&
        const ['127.0.0.1', 'localhost', '::1'].contains(value.host);
    if (kReleaseMode && value.scheme != 'https' && !localWeb) {
      throw ApiException(
        'Konfigurasikan alamat API HTTPS untuk versi rilis.',
        0,
      );
    }
    return value;
  }

  Map<String, String> get headers => {
    'Accept': 'application/json',
    if (token != null) 'Authorization': 'Bearer $token',
  };

  Future<Json> send(
    String path, {
    String method = 'GET',
    Json? body,
    String? key,
    String? attachment,
    String? attachmentName,
    List<({String path, String name})> attachments = const [],
    XFile? upload,
    List<XFile> uploads = const [],
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final requestHeaders = headers;
    http.BaseRequest request;
    if (attachment != null ||
        attachments.isNotEmpty ||
        upload != null ||
        uploads.isNotEmpty) {
      final multipart = http.MultipartRequest(method, uri(path));
      void flatten(String prefix, dynamic value) {
        if (value is Map) {
          for (final e in value.entries) {
            flatten('$prefix[${e.key}]', e.value);
          }
        } else if (value != null) {
          multipart.fields[prefix] = value.toString();
        }
      }

      for (final e in (body ?? {}).entries) {
        flatten(e.key, e.value);
      }
      if (attachment != null) {
        multipart.files.add(
          await http.MultipartFile.fromPath(
            'attachment',
            attachment,
            filename: attachmentName,
          ),
        );
      }
      for (final (index, file) in attachments.indexed) {
        multipart.files.add(
          await http.MultipartFile.fromPath(
            'attachments[$index]',
            file.path,
            filename: file.name,
          ),
        );
      }
      Future<http.MultipartFile> uploadPart(
        String field,
        XFile file, {
        String? name,
      }) async {
        final mime = file.mimeType;
        final extension = switch (mime) {
          'image/png' => 'png',
          'image/jpeg' => 'jpg',
          'application/pdf' => 'pdf',
          _ => 'bin',
        };
        final filename =
            name ??
            (file.name.trim().isNotEmpty ? file.name : 'upload.$extension');
        return http.MultipartFile(
          field,
          file.openRead(),
          await file.length(),
          filename: filename,
          contentType: extension == 'bin' ? null : http.MediaType.parse(mime!),
        );
      }

      if (upload != null) {
        multipart.files.add(
          await uploadPart('attachment', upload, name: attachmentName),
        );
      }
      for (final (index, file) in uploads.indexed) {
        multipart.files.add(await uploadPart('attachments[$index]', file));
      }
      request = multipart;
    } else {
      request = http.Request(method, uri(path))
        ..headers['Content-Type'] = 'application/json';
      if (body != null) {
        (request as http.Request).body = jsonEncode(body);
      }
    }
    request.headers.addAll(requestHeaders);
    if (key != null) {
      request.headers['Idempotency-Key'] = key;
    }
    http.Response response;
    try {
      response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
    } on TimeoutException {
      throw ApiException('Silakan periksa koneksi internet Anda.', 0);
    } on SocketException {
      throw ApiException('Silakan periksa koneksi internet Anda.', 0);
    } on http.ClientException {
      throw ApiException('Silakan periksa koneksi internet Anda.', 0);
    }
    if (response.statusCode == 401 &&
        token != null &&
        requestHeaders['Authorization'] == 'Bearer $token') {
      onUnauthorized?.call();
    }
    if (response.statusCode == 204) {
      return {};
    }
    Json data = {};
    try {
      data = jsonDecode(response.body) as Json;
    } catch (_) {
      throw ApiException(
        'Server tidak mengirim respons API. Periksa alamat server.',
        response.statusCode,
      );
    }
    if (response.statusCode >= 400) {
      final errors = data['errors'] as Map?;
      throw ApiException(
        data['error']?['message']?.toString() ??
            (errors?.values.firstOrNull as List?)?.firstOrNull?.toString() ??
            data['message']?.toString() ??
            'Permintaan gagal.',
        response.statusCode,
        code: data['error']?['code']?.toString(),
      );
    }
    return data;
  }

  Future<List<Json>> list(String path) async {
    final rows = <Json>[];
    var page = 1;
    var last = 1;
    do {
      final separator = path.contains('?') ? '&' : '?';
      final data = await send(page == 1 ? path : '$path${separator}page=$page');
      rows.addAll(
        (data['data'] as List? ?? []).map(
          (e) => Map<String, dynamic>.from(e as Map),
        ),
      );
      last = (data['last_page'] as int? ?? 1).clamp(1, 100);
      page++;
    } while (page <= last);
    return rows;
  }

  Future<void> download(String path, String name) async {
    final response = await client
        .get(uri(path), headers: headers)
        .timeout(const Duration(seconds: 45));
    if (response.statusCode != 200) {
      throw ApiException(
        'Dokumen belum tersedia atau akses ditolak.',
        response.statusCode,
      );
    }
    if (kIsWeb) {
      saveBrowserDownload(response.bodyBytes, name);
      return;
    }
    final dir = await getTemporaryDirectory();
    final safe = name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final file = File('${dir.path}/$safe');
    await file.writeAsBytes(response.bodyBytes);
    final result = await OpenFilex.open(file.path);
    if (result.type != ResultType.done) {
      throw ApiException(result.message, 0);
    }
  }
}

String randomId() => List.generate(
  24,
  (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();

class Session extends ChangeNotifier {
  static const _loginTimeout = Duration(seconds: 15);
  final Api api;
  final FlutterSecureStorage storage;
  final biometrics = const DeviceBiometrics();
  static const _biometricKey = 'biometric_lock';
  bool biometricsEnabled = false;
  bool biometricLockPending = false;
  Json profile = {};
  bool ready = false;
  bool _authenticated = false;
  bool promptEnrollment = false;
  DateTime? _serverBase;
  final Stopwatch _serverElapsed = Stopwatch();
  Timer? _dayTimer;
  DateTime get wibNow =>
      (_serverBase?.add(_serverElapsed.elapsed) ?? DateTime.now().toUtc())
          .toUtc()
          .add(const Duration(hours: 7));
  String device = '';
  Session({Api? api, FlutterSecureStorage? storage})
    : api = api ?? Api(),
      storage = storage ?? const FlutterSecureStorage();
  Json get employee => Map<String, dynamic>.from(profile['data'] as Map? ?? {});
  Json get onboarding =>
      Map<String, dynamic>.from(profile['onboarding'] as Map? ?? {});
  bool get signedIn =>
      _authenticated && api.token != null && profile.isNotEmpty;
  void acceptFaceRegistration(Json registration) {
    profile['onboarding'] = registration;
    promptEnrollment = false;
    notifyListeners();
  }

  bool get registrationComplete =>
      onboarding['registration_complete'] == true || faceReady;
  bool get requiresFaceRegistration =>
      onboarding['requires_registration'] == true ||
      (!registrationComplete && onboarding['provider_available'] == true);
  bool get faceReady => onboarding['enrolled'] == true;

  Future<void> boot() async {
    api.onUnauthorized = () {
      _authenticated = false;
      api.token = null;
      profile = {};
      unawaited(storage.delete(key: 'token'));
      notifyListeners();
    };
    try {
      final saved = await Future.wait([
        storage.read(key: 'server'),
        storage.read(key: 'device'),
        storage.read(key: 'token'),
        storage.read(key: _biometricKey),
      ]);
      final previousServer = saved[0]?.replaceAll(RegExp(r'/+$'), '');
      final configuredServer = api.base.replaceAll(RegExp(r'/+$'), '');
      if (previousServer != null && previousServer != configuredServer) {
        await api.clearAvatars(saved[2], server: previousServer);
        await storage.delete(key: 'token');
        await storage.delete(key: _biometricKey);
        saved[2] = null;
        saved[3] = null;
      }
      await storage.delete(key: 'server');
      device = saved[1] ?? randomId();
      if (saved[1] == null) {
        await storage.write(key: 'device', value: device);
      }
      biometricsEnabled = saved[2] != null && saved[3] == 'enabled';
      biometricLockPending = biometricsEnabled;
      api.token = biometricLockPending ? null : saved[2];
      if (api.token != null) {
        _applyProfile(await api.send('me', timeout: _loginTimeout));
        _authenticated = true;
      }
    } catch (_) {
      api.token = null;
    }
    ready = true;
    _scheduleDayChange();
    notifyListeners();
  }

  void _scheduleDayChange() {
    _dayTimer?.cancel();
    final now = wibNow;
    final midnight = DateTime.utc(now.year, now.month, now.day + 1);
    _dayTimer = Timer(midnight.difference(now), () {
      _scheduleDayChange();
      notifyListeners();
    });
  }

  Future<bool> setBiometricsEnabled(bool enabled) async {
    final token = api.token;
    if (!signedIn || (enabled && !await biometrics.authenticate())) {
      return false;
    }
    if (!signedIn || api.token != token) return false;
    if (enabled) {
      await storage.write(key: _biometricKey, value: 'enabled');
    } else {
      await storage.delete(key: _biometricKey);
    }
    biometricsEnabled = enabled;
    notifyListeners();
    return true;
  }

  Future<bool> unlockWithBiometrics() async {
    if (!biometricLockPending || !await biometrics.authenticate()) return false;

    api.token = await storage.read(key: 'token');
    if (api.token == null) {
      await discardLockedSession();
      return false;
    }

    try {
      _applyProfile(await api.send('me', timeout: _loginTimeout));
      _authenticated = true;
      biometricLockPending = false;
      notifyListeners();
      return true;
    } on ApiException catch (error) {
      if (error.status == 401) {
        await discardLockedSession();
      }
      rethrow;
    } finally {
      if (!_authenticated) api.token = null;
    }
  }

  Future<void> discardLockedSession() async {
    final savedToken = await storage.read(key: 'token');
    await api.clearAvatars(savedToken);
    await storage.delete(key: 'token');
    await storage.delete(key: _biometricKey);
    biometricLockPending = false;
    biometricsEnabled = false;
    notifyListeners();
  }

  Future<void> login(String id, String password) async {
    final platform = kIsWeb
        ? 'web'
        : Platform.isIOS
        ? 'ios'
        : 'android';
    final deviceName = kIsWeb
        ? 'Web'
        : Platform.isIOS
        ? 'iPhone'
        : 'Android';
    final deviceInfo = {
      'device_id': device,
      'name': deviceName,
      'platform': platform,
    };
    final response = await api.send(
      'auth/login',
      method: 'POST',
      timeout: _loginTimeout,
      body: {
        'login': id.trim(),
        'password': password,
        'device_name': kIsWeb
            ? 'SEMAR Web'
            : Platform.isIOS
            ? 'SEMAR iOS'
            : 'SEMAR Android',
        'device': deviceInfo,
      },
    );
    api.token = response['token'] as String;
    try {
      final bundledProfile = response['profile'];
      final Json loginProfile;
      if (bundledProfile is Json) {
        loginProfile = bundledProfile;
      } else {
        final results = await Future.wait([
          api.send(
            'devices',
            method: 'POST',
            body: deviceInfo,
            timeout: _loginTimeout,
          ),
          api.send('me', timeout: _loginTimeout),
        ], eagerError: true);
        loginProfile = results[1];
      }
      await storage.write(key: 'token', value: api.token);
      biometricLockPending = false;
      _applyProfile(loginProfile);
      promptEnrollment = !registrationComplete;
      _authenticated = true;
    } catch (_) {
      if (api.token != null) {
        api
            .send('auth/logout', method: 'POST', timeout: _loginTimeout)
            .ignore();
      }
      _authenticated = false;
      api.token = null;
      profile = {};
      notifyListeners();
      rethrow;
    }
    notifyListeners();
  }

  Future<void> updatePhoto(Uint8List png) async {
    final token = api.token;
    final updated = await api.send(
      'me/photo',
      method: 'POST',
      upload: XFile.fromData(png, mimeType: 'image/png'),
      attachmentName: 'foto-profil.png',
    );
    if (api.token != token || !signedIn) return;

    profile['data'] = updated['data'];
    notifyListeners();
  }

  Future<void> refresh() async {
    _applyProfile(await api.send('me'));
    notifyListeners();
  }

  void _applyProfile(Json value) {
    profile = value;
    _serverBase = DateTime.tryParse(
      profile['server_time']?.toString() ?? '',
    )?.toUtc();
    _serverElapsed
      ..reset()
      ..start();
    if (_dayTimer != null) _scheduleDayChange();
  }

  Future<void> logout() async {
    try {
      await api.send('auth/logout', method: 'POST');
    } finally {
      _authenticated = false;
      api.token = null;
      await api._avatarCleanup;
      profile = {};
      try {
        await storage.delete(key: 'token');
        await storage.delete(key: _biometricKey);
        biometricsEnabled = false;
      } finally {
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _dayTimer?.cancel();
    api.client.close();
    super.dispose();
  }
}
