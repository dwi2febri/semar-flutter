import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';

Future<void> showSupportContacts(BuildContext context, Api api) {
  final contacts = api.list('support/contacts');
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.support_agent_outlined),
      title: const Text('Bantuan'),
      content: SizedBox(
        width: 360,
        child: FutureBuilder<List<Json>>(
          future: contacts,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const SizedBox(
                height: 56,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError) {
              return const Text(
                'Kontak bantuan gagal dimuat. Silakan coba lagi.',
              );
            }
            final rows = snapshot.data ?? [];
            if (rows.isEmpty) {
              return const Text('Belum ada nomor WhatsApp call center.');
            }
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: rows.map((contact) {
                  final phone = contact['phone'].toString();
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.chat_outlined,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    title: Text(contact['name'].toString()),
                    subtitle: Text('+$phone'),
                    trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                    onTap: () async {
                      try {
                        if (await launchUrl(
                          Uri.https('wa.me', '/$phone'),
                          mode: LaunchMode.externalApplication,
                          webOnlyWindowName: '_blank',
                        )) {
                          return;
                        }
                      } catch (_) {
                        // Offer the number when the system cannot open WhatsApp.
                      }
                      if (!context.mounted) return;
                      await showDialog<void>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('Nomor WhatsApp'),
                          content: SelectableText('+$phone'),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Tutup'),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                }).toList(),
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Tutup'),
        ),
      ],
    ),
  );
}

Future<ui.Image> decodeProfilePhoto(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final decoder = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) {
      if (math.min(width, height) < 64) {
        throw ApiException('Setiap sisi foto minimal 64 piksel.', 0);
      }
      final size = math.max(width, height);
      return ui.TargetImageSize(
        width: size > 1600 && width >= height ? 1600 : null,
        height: size > 1600 && height > width ? 1600 : null,
      );
    },
  );
  try {
    return (await decoder.getNextFrame()).image;
  } finally {
    decoder.dispose();
  }
}

Future<Uint8List> encodeProfilePhotoCrop(ui.Image image, Rect crop) async {
  const outputSide = 512;
  final recorder = ui.PictureRecorder();
  _ProfileCropPainter.drawCrop(
    Canvas(recorder),
    image,
    crop,
    Size.square(outputSide.toDouble()),
  );
  final picture = recorder.endRecording();
  final output = await picture
      .toImage(outputSide, outputSide)
      .whenComplete(picture.dispose);
  try {
    final data = await output.toByteData(format: ui.ImageByteFormat.png);
    if (data == null || data.lengthInBytes == 0) {
      throw ApiException('Foto tidak dapat diproses.', 0);
    }
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } finally {
    output.dispose();
  }
}

class ProfilePhotoScreen extends StatefulWidget {
  const ProfilePhotoScreen({
    super.key,
    required this.session,
    required this.currentAvatar,
  });
  final Session session;
  final Widget currentAvatar;

  @override
  State<ProfilePhotoScreen> createState() => _ProfilePhotoScreenState();
}

class _ProfilePhotoScreenState extends State<ProfilePhotoScreen> {
  static const maxBytes = 5 * 1024 * 1024;
  static const maxZoom = 4.0;
  ui.Image? photo;
  Rect crop = Rect.zero;
  Rect gestureCrop = Rect.zero;
  Offset gestureAnchor = Offset.zero;
  bool choosing = false;
  bool saving = false;
  String? error;

  double get naturalSide => math.min(photo!.width, photo!.height).toDouble();
  bool get busy => choosing || saving;

  @override
  void dispose() {
    photo?.dispose();
    super.dispose();
  }

  Future<void> pickPhoto() async {
    setState(() {
      choosing = true;
      error = null;
    });
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png'],
      );
      if (file == null || !mounted) return;
      if ((await file.length() ?? 0) > maxBytes) {
        throw ApiException('Ukuran foto maksimal 5 MB.', 0);
      }
      final buffer = BytesBuilder(copy: false);
      await for (final chunk in file.readAsByteStream()) {
        if (buffer.length + chunk.length > maxBytes) {
          throw ApiException('Ukuran foto maksimal 5 MB.', 0);
        }
        buffer.add(chunk);
      }
      if (!mounted) return;
      final image = await decodeProfilePhoto(buffer.takeBytes());
      if (!mounted) {
        image.dispose();
        return;
      }
      final oldPhoto = photo;
      setState(() {
        photo = image;
        crop = centeredCrop();
      });
      if (oldPhoto != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => oldPhoto.dispose());
      }
    } on ApiException catch (exception) {
      if (mounted) setState(() => error = exception.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Foto tidak dapat dibuka.');
    } finally {
      if (mounted) setState(() => choosing = false);
    }
  }

  Rect centeredCrop() => Rect.fromCenter(
    center: Offset(photo!.width / 2, photo!.height / 2),
    width: naturalSide,
    height: naturalSide,
  );

  Rect boundedCrop(Offset origin, double side) => Rect.fromLTWH(
    origin.dx.clamp(0.0, photo!.width - side),
    origin.dy.clamp(0.0, photo!.height - side),
    side,
    side,
  );

  void zoom(double factor) {
    final side = (crop.width / factor).clamp(
      naturalSide / maxZoom,
      naturalSide,
    );
    setState(
      () => crop = boundedCrop(crop.center - Offset(side / 2, side / 2), side),
    );
  }

  Future<void> savePhoto() async {
    final image = photo;
    if (image == null || busy) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final png = await encodeProfilePhotoCrop(image, crop);
      if (!mounted) return;
      await widget.session.updatePhoto(png);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Foto profil berhasil diperbarui.')),
      );
      Navigator.pop(context);
    } catch (exception) {
      if (mounted) setState(() => error = exception.toString());
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget cropPreview(ui.Image image, double size) => Semantics(
    image: true,
    label: 'Pratinjau lingkaran foto profil',
    child: MouseRegion(
      cursor: busy ? MouseCursor.defer : SystemMouseCursors.move,
      child: GestureDetector(
        onScaleStart: busy
            ? null
            : (details) {
                gestureCrop = crop;
                gestureAnchor =
                    crop.topLeft +
                    details.localFocalPoint * (crop.width / size);
              },
        onScaleUpdate: busy
            ? null
            : (details) {
                final side = (gestureCrop.width / details.scale).clamp(
                  naturalSide / maxZoom,
                  naturalSide,
                );
                final origin =
                    gestureAnchor - details.localFocalPoint * (side / size);
                setState(() => crop = boundedCrop(origin, side));
              },
        child: ClipOval(
          child: CustomPaint(
            size: Size.square(size),
            painter: _ProfileCropPainter(image, crop),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final image = photo;
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Foto profil')),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final previewSize = math
                .min(constraints.maxWidth - 48, constraints.maxHeight - 290)
                .clamp(96.0, 300.0);
            return ListView(
              physics: image != null && constraints.maxHeight >= 420
                  ? const NeverScrollableScrollPhysics()
                  : null,
              padding: const EdgeInsets.all(24),
              children: [
                Center(
                  child: image == null
                      ? widget.currentAvatar
                      : cropPreview(image, previewSize),
                ),
                const SizedBox(height: 16),
                Text(
                  image == null
                      ? 'Pilih foto JPG atau PNG, maksimal 5 MB.'
                      : 'Geser foto agar pas di lingkaran. Cubit untuk memperbesar.',
                  textAlign: TextAlign.center,
                ),
                if (image != null)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        tooltip: 'Perkecil foto',
                        onPressed: busy || crop.width >= naturalSide
                            ? null
                            : () => zoom(1 / 1.25),
                        icon: const Icon(Icons.remove),
                      ),
                      IconButton(
                        tooltip: 'Perbesar foto',
                        onPressed: busy || crop.width <= naturalSide / maxZoom
                            ? null
                            : () => zoom(1.25),
                        icon: const Icon(Icons.add),
                      ),
                      IconButton(
                        tooltip: 'Kembalikan posisi awal',
                        onPressed: busy || crop == centeredCrop()
                            ? null
                            : () => setState(() => crop = centeredCrop()),
                        icon: const Icon(Icons.restart_alt_rounded),
                      ),
                    ],
                  ),
                if (error != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colors.error),
                    ),
                  ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: busy ? null : pickPhoto,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: Text(image == null ? 'Pilih foto' : 'Pilih foto lain'),
                ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: busy || image == null ? null : savePhoto,
                  child: Text(saving ? 'Menyimpan...' : 'Simpan foto'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ProfileCropPainter extends CustomPainter {
  const _ProfileCropPainter(this.image, this.crop);
  final ui.Image image;
  final Rect crop;

  static void drawCrop(Canvas canvas, ui.Image image, Rect crop, Size size) {
    final destination = Offset.zero & size;
    canvas.drawRect(destination, Paint()..color = Colors.white);
    canvas.drawImageRect(
      image,
      crop,
      destination,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  void paint(Canvas canvas, Size size) => drawCrop(canvas, image, crop, size);

  @override
  bool shouldRepaint(_ProfileCropPainter oldDelegate) =>
      image != oldDelegate.image || crop != oldDelegate.crop;
}
