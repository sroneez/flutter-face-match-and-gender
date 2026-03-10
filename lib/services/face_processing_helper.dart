import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;

import '../core/constants/app_constants.dart';

/// ---------------------------------------------------------------------------
/// FaceProcessingHelper
/// ---------------------------------------------------------------------------
/// Utility class (Domain/Service boundary) that:
///  1. Runs ML Kit face detection to obtain bounding boxes.
///  2. Crops the detected face from the full-resolution image using the
///     `image` package.
///  3. Optionally resizes the crop for downstream TFLite inference.
/// ---------------------------------------------------------------------------
class FaceProcessingHelper {
  FaceProcessingHelper._();

  // ── Shared ML Kit detector (performance=fast for real-time use) ───────────
  static final FaceDetector _detector = FaceDetector(
    options: FaceDetectorOptions(
      performanceMode: FaceDetectorMode.accurate,
      enableContours: false,
      enableClassification: false,
      enableLandmarks: false,
      minFaceSize: 0.10,
    ),
  );

  // ── Public API ─────────────────────────────────────────────────────────────

  /// Takes the path to any image file (captured or picked), runs ML Kit face
  /// detection, and returns the **cropped face** as an [img.Image].
  ///
  /// Throws [NoFaceDetectedFailure] when no face is found.
  static Future<img.Image> extractFaceFromFile(String imagePath) async {
    // 1. Decode full image with the `image` package (platform-agnostic).
    final bytes    = await File(imagePath).readAsBytes();
    final fullImage = img.decodeImage(bytes);
    if (fullImage == null) {
      throw const NoFaceDetectedFailure('Could not decode the image file.');
    }

    // 2. Feed to ML Kit — it needs an InputImage from path.
    final inputImage = InputImage.fromFilePath(imagePath);
    final faces      = await _detector.processImage(inputImage);

    if (faces.isEmpty) {
      throw const NoFaceDetectedFailure(
        'No face detected. Please ensure your face is clearly visible.',
      );
    }

    // 3. Use the largest face (most prominent in frame).
    final bestFace = _largestFace(faces);
    final box      = bestFace.boundingBox;

    // 4. Clamp the box to image boundaries (ML Kit can return out-of-bounds).
    final left   = box.left.clamp(0, fullImage.width - 1).toInt();
    final top    = box.top.clamp(0, fullImage.height - 1).toInt();
    final right  = box.right.clamp(left + 1, fullImage.width).toInt();
    final bottom = box.bottom.clamp(top + 1, fullImage.height).toInt();

    final cropW  = right - left;
    final cropH  = bottom - top;

    // 5. Apply a small margin (15%) so the model sees some context.
    final marginX = (cropW * 0.15).toInt();
    final marginY = (cropH * 0.15).toInt();

    final marginLeft   = (left   - marginX).clamp(0, fullImage.width  - 1);
    final marginTop    = (top    - marginY).clamp(0, fullImage.height - 1);
    final marginRight  = (right  + marginX).clamp(marginLeft + 1, fullImage.width);
    final marginBottom = (bottom + marginY).clamp(marginTop  + 1, fullImage.height);

    // 6. Crop.
    final cropped = img.copyCrop(
      fullImage,
      x: marginLeft,
      y: marginTop,
      width:  marginRight  - marginLeft,
      height: marginBottom - marginTop,
    );

    return cropped;
  }

  /// Convenience: extract face AND immediately resize to [targetSize]×[targetSize].
  static Future<img.Image> extractAndResizeFace(
      String imagePath, {
        int targetSize = MLConstants.faceInputSize,
      }) async {
    final face = await extractFaceFromFile(imagePath);
    return img.copyResize(
      face,
      width:  targetSize,
      height: targetSize,
      interpolation: img.Interpolation.linear,
    );
  }

  /// Converts a captured [CameraImage] (YUV420 / BGRA) to [img.Image].
  ///
  /// This is only needed if you want to process frames live from the camera
  /// stream — the current app captures a file so this is a helper for future
  /// extension.
  static img.Image? cameraImageToImage(dynamic cameraImage) {
    try {
      // YUV420 (Android) ────────────────────────────────────────────────────
      // ignore: avoid_dynamic_calls
      if (cameraImage.format.group.toString().contains('yuv')) {
        // ignore: avoid_dynamic_calls
        final yPlane  = cameraImage.planes[0];
        // ignore: avoid_dynamic_calls
        final uvPlane = cameraImage.planes[1];
        // ignore: avoid_dynamic_calls
        final width   = cameraImage.width as int;
        // ignore: avoid_dynamic_calls
        final height  = cameraImage.height as int;

        final argb = img.Image(width: width, height: height);
        final yBytes  = yPlane.bytes  as Uint8List;
        final uvBytes = uvPlane.bytes as Uint8List;

        for (int j = 0; j < height; j++) {
          for (int i = 0; i < width; i++) {
            final yIndex  = j * (yPlane.bytesPerRow as int) + i;
            final uvIndex = (j >> 1) * (uvPlane.bytesPerRow as int) + (i & ~1);

            final y  = yBytes[yIndex];
            final u  = uvBytes[uvIndex]     - 128;
            final v  = uvBytes[uvIndex + 1] - 128;

            final r = (y + 1.402  * v).clamp(0, 255).toInt();
            final g = (y - 0.344  * u - 0.714 * v).clamp(0, 255).toInt();
            final b = (y + 1.772  * u).clamp(0, 255).toInt();

            argb.setPixelRgb(i, j, r, g, b);
          }
        }
        return argb;
      }

      // BGRA8888 (iOS) ──────────────────────────────────────────────────────
      // ignore: avoid_dynamic_calls
      final bytes = cameraImage.planes[0].bytes as Uint8List;
      // ignore: avoid_dynamic_calls
      final w = cameraImage.width  as int;
      // ignore: avoid_dynamic_calls
      final h = cameraImage.height as int;
      final out = img.Image(width: w, height: h);

      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          final offset = (y * w + x) * 4;
          out.setPixelRgba(x, y,
            bytes[offset + 2], // R
            bytes[offset + 1], // G
            bytes[offset],     // B
            bytes[offset + 3], // A
          );
        }
      }
      return out;
    } catch (e) {
      debugPrint('[FaceProcessingHelper] cameraImageToImage error: $e');
      return null;
    }
  }

  // ── Cleanup ───────────────────────────────────────────────────────────────

  /// Close the ML Kit detector when it is no longer needed.
  static Future<void> close() => _detector.close();

  // ── Internals ─────────────────────────────────────────────────────────────

  static Face _largestFace(List<Face> faces) {
    return faces.reduce((a, b) {
      final aArea = a.boundingBox.width * a.boundingBox.height;
      final bArea = b.boundingBox.width * b.boundingBox.height;
      return aArea >= bArea ? a : b;
    });
  }
}