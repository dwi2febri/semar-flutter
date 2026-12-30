import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/android_updates.dart';
import '../core/ui.dart';

class AndroidUpdateGate extends StatefulWidget {
  final Widget child;
  final AndroidUpdates? updates;
  const AndroidUpdateGate({super.key, required this.child, this.updates});
  @override
  State<AndroidUpdateGate> createState() => _AndroidUpdateGateState();
}

class _AndroidUpdateGateState extends State<AndroidUpdateGate>
    with WidgetsBindingObserver {
  late final updates = widget.updates ?? AndroidUpdates();
  bool checking = true, busy = false;
  String? error;
  String installedVersion = '';
  int? installedBuild;
  AndroidRelease? release;
  double progress = 0;
  File? downloaded;
  bool get enabled =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    if (enabled) {
      WidgetsBinding.instance.addObserver(this);
      check();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !busy && !checking) check();
  }

  Future<void> check() async {
    setState(() {
      checking = true;
      error = null;
    });
    try {
      final installed = await updates.installed();
      final build = (installed['build'] as num).toInt();
      if (build <= 0) throw const FormatException();
      final latest = await updates.latest();
      if (!mounted) return;
      setState(() {
        installedBuild = build;
        installedVersion = installed['version'] as String;
        if (release?.build != latest?.build) downloaded = null;
        release = latest;
        checking = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          checking = false;
          error = 'Periksa koneksi jaringan Anda.';
        });
      }
    }
  }

  Future<void> update() async {
    final current = release;
    if (current == null || busy) return;
    setState(() {
      busy = true;
      progress = 0;
      error = null;
    });
    try {
      final file =
          downloaded ??
          await updates.download(current, (value) {
            if (mounted) setState(() => progress = value);
          });
      if (!mounted) return;
      setState(() => downloaded = file);
      await updates.install(file);
      if (mounted) {
        setState(
          () => error =
              'Selesaikan instalasi Android. Jika diminta, izinkan SEMAR menginstal aplikasi. Setelah terpasang, buka SEMAR kembali.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'Pembaruan belum berhasil. Pastikan ruang penyimpanan cukup dan izinkan instalasi dari SEMAR. Jika file ditolak, hubungi admin untuk memeriksa versi dan tanda tangan APK.',
        );
      }
      downloaded = null;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!enabled) return widget.child;
    final latest = release;
    final updateRequired =
        latest != null &&
        (installedBuild == null || latest.requiresUpdate(installedBuild!));
    final blocked = checking || error != null || updateRequired;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final palette = AppPalette.of(context);
    final message = error;

    if (!checking && error != null && !updateRequired) {
      return Material(
        color: const Color(0xfff5f7fc),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Brand(width: 132),
                        const SizedBox(height: 28),
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: const BoxDecoration(
                            color: Color(0xffeaf0ff),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.wifi_off_rounded,
                            size: 44,
                            color: Color(0xff284da6),
                          ),
                        ),
                        const SizedBox(height: 24),
                        const Text(
                          'Tidak ada koneksi',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Periksa koneksi jaringan Anda.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: muted, height: 1.5),
                        ),
                        const SizedBox(height: 24),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: check,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Coba lagi'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          excluding: blocked,
          child: IgnorePointer(ignoring: blocked, child: widget.child),
        ),
        if (blocked)
          Positioned.fill(
            child: Material(
              color: checking ? mobileBackground : colors.surface,
              child: SafeArea(
                child: checking
                    ? const Center(child: BouncingDots(dotSize: 10))
                    : Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 20,
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 420),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: Brand(width: 122),
                                ),
                                if (updateRequired) ...[
                                  const SizedBox(height: 14),
                                  Center(
                                    child: SvgPicture.asset(
                                      'assets/android-update.svg',
                                      width: 184,
                                      height: 144,
                                      colorMapper: _UpdateIllustrationColors(
                                        palette,
                                      ),
                                      excludeFromSemantics: true,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 12),
                                Text(
                                  updateRequired
                                      ? 'Pembaruan wajib'
                                      : 'Pemeriksaan versi',
                                  style: theme.textTheme.headlineSmall
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                                if (updateRequired) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    'Perbarui SEMAR untuk melanjutkan.',
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                  const SizedBox(height: 18),
                                  _UpdateDetails(
                                    installed:
                                        '$installedVersion ($installedBuild)',
                                    release: latest,
                                  ),
                                ],
                                if (message != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 16),
                                    child: Semantics(
                                      liveRegion: true,
                                      child: Text(
                                        message,
                                        style: theme.textTheme.bodyMedium,
                                      ),
                                    ),
                                  ),
                                const SizedBox(height: 20),
                                if (busy)
                                  _UpdateProgress(
                                    progress: progress,
                                    installing: downloaded != null,
                                  )
                                else ...[
                                  if (updateRequired)
                                    FilledButton(
                                      onPressed: update,
                                      child: Text(
                                        downloaded == null
                                            ? 'Unduh pembaruan'
                                            : 'Buka instalasi Android',
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                  TextButton(
                                    onPressed: check,
                                    child: const Text('Periksa lagi'),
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
      ],
    );
  }
}

class _UpdateDetails extends StatelessWidget {
  const _UpdateDetails({required this.installed, required this.release});

  final String installed;
  final AndroidRelease release;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final size = (release.size / 1048576)
        .toStringAsFixed(1)
        .replaceFirst('.', ',');

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _VersionRow(
              icon: Icons.smartphone_outlined,
              label: 'Versi terpasang',
              value: installed,
            ),
            Divider(height: 18, color: colors.outlineVariant),
            _VersionRow(
              icon: Icons.file_download_outlined,
              label: 'Versi terbaru',
              value: '${release.version} (${release.build})',
              size: '$size MB',
            ),
            if (release.notes.trim().isNotEmpty) ...[
              Divider(height: 18, color: colors.outlineVariant),
              Text('Catatan pembaruan', style: theme.textTheme.labelLarge),
              const SizedBox(height: 4),
              Text(release.notes, style: theme.textTheme.bodySmall),
            ],
          ],
        ),
      ),
    );
  }
}

class _VersionRow extends StatelessWidget {
  const _VersionRow({
    required this.icon,
    required this.label,
    required this.value,
    this.size,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Row(
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: AppPalette.of(context).blush,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(icon, size: 20, color: colors.primary),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.textTheme.bodySmall),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    value,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (size != null)
                    Text(
                      size!,
                      semanticsLabel: 'Ukuran unduhan $size',
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _UpdateProgress extends StatelessWidget {
  const _UpdateProgress({required this.progress, required this.installing});

  final double progress;
  final bool installing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final verifying = progress >= 1;
    final status = installing
        ? 'Membuka instalasi Android'
        : verifying
        ? 'Memverifikasi file APK'
        : 'Mengunduh pembaruan';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(status, style: theme.textTheme.titleSmall),
              ),
            ),
            if (!installing && !verifying)
              Text(
                '${(progress * 100).floor()}%',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(
          value: installing || verifying ? null : progress,
          minHeight: 8,
          borderRadius: BorderRadius.circular(8),
        ),
      ],
    );
  }
}

class _UpdateIllustrationColors extends ColorMapper {
  const _UpdateIllustrationColors(this.palette);

  final AppPalette palette;

  @override
  Color substitute(
    String? id,
    String elementName,
    String attributeName,
    Color color,
  ) {
    final primary = palette.primary;
    final highlight = palette.colors.last;
    return switch (color.toARGB32()) {
      0xffe5efff => palette.blush,
      0xffc6ddff => Color.lerp(primary, Colors.white, .75)!,
      0xff78acfd => Color.lerp(primary, Colors.white, .35)!,
      0xff2765ce => primary,
      0xff153363 => Color.lerp(palette.accent, Colors.black, .22)!,
      0xff28b7ae => highlight,
      0xff087c7e => Color.lerp(highlight, Colors.black, .23)!,
      _ => color,
    };
  }
}
