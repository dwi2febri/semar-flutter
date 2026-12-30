import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:open_filex/open_filex.dart';

class AndroidRelease {
  final String version, notes, sha256;
  final int build, size;
  final Uri download;
  AndroidRelease.fromJson(Map<String, dynamic> json)
    : version = json['version'] as String,
      notes = json['notes'] as String? ?? '',
      sha256 = json['sha256'] as String,
      build = (json['build_number'] as num).toInt(),
      size = (json['size'] as num).toInt(),
      download = Uri.parse(json['download_url'] as String) {
    if (build <= 0 ||
        size <= 0 ||
        size > 150 * 1024 * 1024 ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(sha256) ||
        download.scheme != 'https' ||
        download.host != 'siabsen.bkkjateng.co.id' ||
        download.port != 443 ||
        download.userInfo.isNotEmpty ||
        !RegExp(
          r'^/api/v1/android/releases/\d+/download$',
        ).hasMatch(download.path)) {
      throw const FormatException('Informasi rilis APK tidak valid.');
    }
  }
  bool requiresUpdate(int installedBuild) => build > installedBuild;
}

class AndroidUpdates {
  final http.Client Function() createClient;
  AndroidUpdates({http.Client Function()? createClient})
    : createClient = createClient ?? http.Client.new;
  static const channel = MethodChannel('com.bkkjateng.siabsen/updates');
  static final endpoint = Uri.parse(
    'https://siabsen.bkkjateng.co.id/api/v1/android/latest',
  );

  Future<Map<String, dynamic>> installed() async => Map<String, dynamic>.from(
    await channel.invokeMapMethod<String, dynamic>('installed') ?? {},
  );

  Future<AndroidRelease?> latest() async {
    final client = createClient();
    try {
      final request = http.Request('GET', endpoint)..followRedirects = false;
      request.headers['Accept'] = 'application/json';
      request.headers['Cache-Control'] = 'no-cache';
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw const HttpException('Pemeriksaan versi belum tersedia.');
      }
      final body = await response.stream.bytesToString().timeout(
        const Duration(seconds: 20),
      );
      final data = jsonDecode(body) as Map<String, dynamic>;
      if (data['available'] == false) return null;
      if (data['available'] != true) {
        throw const FormatException('Respons versi tidak valid.');
      }
      return AndroidRelease.fromJson(data);
    } finally {
      client.close();
    }
  }

  Future<File> download(
    AndroidRelease release,
    void Function(double) progress,
  ) async {
    final directory = await getTemporaryDirectory();
    final file = File('${directory.path}/semar-update.apk');
    final partial = File('${directory.path}/semar-update.apk.part');
    final client = createClient();
    IOSink? sink;
    try {
      if (await file.exists()) await file.delete();
      final request = http.Request('GET', release.download)
        ..followRedirects = false;
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) {
        throw const HttpException('Unduhan APK gagal.');
      }
      sink = partial.openWrite();
      var received = 0;
      await for (final bytes in response.stream.timeout(
        const Duration(seconds: 30),
      )) {
        received += bytes.length;
        if (received > release.size) {
          throw const FormatException('Ukuran APK tidak sesuai.');
        }
        sink.add(bytes);
        await sink.flush();
        progress(received / release.size);
      }
      await sink.close();
      sink = null;
      if (received != release.size) {
        throw const FormatException('Unduhan APK belum lengkap.');
      }
      await partial.rename(file.path);
      await channel.invokeMethod<void>('verify', {
        'path': file.path,
        'build': release.build,
        'version': release.version,
        'sha256': release.sha256,
      });
      return file;
    } catch (_) {
      await sink?.close();
      if (await partial.exists()) await partial.delete();
      if (await file.exists()) await file.delete();
      rethrow;
    } finally {
      client.close();
    }
  }

  Future<void> install(File file) async {
    final result = await OpenFilex.open(
      file.path,
      type: 'application/vnd.android.package-archive',
    );
    if (result.type != ResultType.done) throw Exception(result.message);
  }
}
