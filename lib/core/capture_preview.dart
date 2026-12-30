import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class CapturePreview extends StatelessWidget {
  final CameraController controller;
  const CapturePreview(this.controller, {super.key});
  @override
  Widget build(BuildContext context) => kIsWeb
      ? ClipRect(child: SizedBox.expand(child: controller.buildPreview()))
      : Center(child: CameraPreview(controller));
}

double pwaCaptureHeight(Size viewport, {bool enrollment = false}) =>
    (viewport.height - (enrollment ? 270 : 225)).clamp(200.0, 600.0);
