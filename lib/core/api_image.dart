import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'api.dart';

class ApiImage extends StatefulWidget {
  final Api api;
  final String path;
  final BoxFit fit;
  final Widget fallback;
  final String? semanticLabel;
  final bool avatar;

  const ApiImage({
    super.key,
    required this.api,
    required this.path,
    required this.fallback,
    this.fit = BoxFit.cover,
    this.semanticLabel,
    this.avatar = false,
  });

  @override
  State<ApiImage> createState() => _ApiImageState();
}

class _ApiImageState extends State<ApiImage> {
  late Future<Uint8List> bytes;
  String identity = '';

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(covariant ApiImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identity != requestIdentity || oldWidget.api != widget.api) load();
  }

  String get requestIdentity =>
      '${widget.api.base}|${widget.api.token}|${widget.path}|${widget.avatar}';

  void load() {
    identity = requestIdentity;
    bytes = fetch();
  }

  static final _avatarPath = RegExp(
    r'^(?:directory/employees/([0-9]+)/photo|me/photo/([0-9]+))$',
  );
  static final _versionFormat = RegExp(r'^[a-zA-Z0-9_-]{1,96}$');

  Future<Uint8List> fetch() async {
    final api = widget.api;
    final path = widget.path;
    final token = api.token;
    var parsed = Uri.parse(path);
    final match = _avatarPath.firstMatch(parsed.path);
    final version = parsed.queryParameters['v'];
    if (widget.avatar && match?.group(2) != null && version != null) {
      parsed = parsed.replace(
        queryParameters: {...parsed.queryParameters, 'size': 'avatar'},
      );
    }
    final uri = api.uri(parsed.toString());
    final cache =
        match != null &&
            parsed.queryParameters['size'] == 'avatar' &&
            version != null &&
            _versionFormat.hasMatch(version)
        ? api.avatarCache
        : null;

    Future<({Uint8List bytes, bool cacheable})> download() async {
      final response = await api.client
          .get(
            uri,
            headers: {
              'Accept': 'image/jpeg',
              if (token != null) 'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 30));
      if (response.statusCode == 401 && token != null && api.token == token) {
        api.onUnauthorized?.call();
      }
      if (response.statusCode != 200 || api.token != token) {
        throw ApiException('Foto belum tersedia.', response.statusCode);
      }
      return (
        bytes: response.bodyBytes,
        cacheable:
            version != null &&
            response.headers['x-semar-avatar-version'] == version &&
            response.headers['content-type']?.split(';').first == 'image/jpeg',
      );
    }

    if (cache == null || match == null || version == null) {
      return (await download()).bytes;
    }
    final employeeId = match.group(1) ?? match.group(2);
    return cache.load('$employeeId-$version', download);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: bytes,
    builder: (context, snapshot) => snapshot.hasData
        ? Image.memory(
            snapshot.data!,
            fit: widget.fit,
            semanticLabel: widget.semanticLabel,
            excludeFromSemantics: widget.semanticLabel == null,
            errorBuilder: (_, _, _) => widget.fallback,
          )
        : widget.fallback,
  );
}
