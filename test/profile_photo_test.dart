import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:siabsen/core/api.dart';
import 'package:siabsen/screens/profile_support.dart';

Future<Uint8List> pngPhoto(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const ui.Color(0xff22469a), ui.BlendMode.src);
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  picture.dispose();
  try {
    final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } finally {
    image.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a valid profile photo decodes for cropping', () async {
    final image = await decodeProfilePhoto(await pngPhoto(100, 80));
    try {
      expect(image.width, 100);
      expect(image.height, 80);
    } finally {
      image.dispose();
    }
  });

  test(
    'photo with a side above 4096 pixels is downsized before cropping',
    () async {
      final image = await decodeProfilePhoto(await pngPhoto(4800, 2400));
      try {
        expect(image.width, 1600);
        expect(image.height, 800);
        final cropped = await encodeProfilePhotoCrop(
          image,
          const ui.Rect.fromLTWH(400, 0, 800, 800),
        );
        final decoded = await decodeProfilePhoto(cropped);
        try {
          expect(decoded.width, 512);
          expect(decoded.height, 512);
        } finally {
          decoded.dispose();
        }
      } finally {
        image.dispose();
      }
    },
  );

  test('damaged image bytes cannot be decoded', () async {
    await expectLater(
      decodeProfilePhoto(Uint8List.fromList([1, 2, 3])),
      throwsA(anything),
    );
  });

  test('undersized photo returns an actionable error', () async {
    await expectLater(
      decodeProfilePhoto(await pngPhoto(32, 64)),
      throwsA(
        isA<ApiException>().having(
          (exception) => exception.message,
          'message',
          'Setiap sisi foto minimal 64 piksel.',
        ),
      ),
    );
  });
}
