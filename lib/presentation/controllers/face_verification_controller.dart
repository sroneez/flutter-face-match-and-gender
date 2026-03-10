import 'package:camera/camera.dart';
import 'package:face_verify_offline/services/tflight_service.dart';
import 'package:get/get.dart';

import '../../core/constants/app_constants.dart';
import '../../main.dart' show globalCameras;
import '../../services/face_processing_helper.dart';
import '../routes/app_routes.dart';

// ── State enum ────────────────────────────────────────────────────────────────
enum CaptureStatus {
  idle,
  capturing,
  processing,
  done,
  error,
}

/// ---------------------------------------------------------------------------
/// FaceVerificationController  (GetX controller)
/// ---------------------------------------------------------------------------
/// ROOT CAUSE FIX:
///   google_mlkit_face_detection and tflite_flutter both use Flutter platform
///   channels internally. Platform channels require the root isolate's binary
///   messenger and will throw:
///     "Bad state: The BackgroundIsolateBinaryMessenger.instance value is
///      invalid until BackgroundIsolateBinaryMessenger.ensureInitialized
///      is executed."
///   when called from a background isolate via compute().
///
/// SOLUTION:
///   Run ML Kit detection and TFLite inference directly on the main isolate
///   as plain async/await. The operations are awaited sequentially so the
///   Dart event loop remains responsive and the UI (Obx widgets) updates
///   between each step via the observable status fields.
/// ---------------------------------------------------------------------------
class FaceVerificationController extends GetxController {
  // ── Dependencies ──────────────────────────────────────────────────────────
  final TFLiteService _tfliteService = Get.find<TFLiteService>();

  // ── Observable state ──────────────────────────────────────────────────────
  final _status         = CaptureStatus.idle.obs;
  final _statusMessage  = ''.obs;
  final _detectedGender = ''.obs;
  final _capturedPath   = ''.obs;

  CaptureStatus get status         => _status.value;
  String        get statusMessage  => _statusMessage.value;
  String        get detectedGender => _detectedGender.value;
  String        get capturedPath   => _capturedPath.value;

  bool get isIdle       => _status.value == CaptureStatus.idle;
  bool get isProcessing => _status.value == CaptureStatus.capturing ||
      _status.value == CaptureStatus.processing;
  bool get isDone       => _status.value == CaptureStatus.done;
  bool get hasError     => _status.value == CaptureStatus.error;

  // ── Camera ────────────────────────────────────────────────────────────────
  CameraController? cameraController;
  bool get isCameraReady =>
      cameraController != null && cameraController!.value.isInitialized;

  // ── Baseline embedding forwarded to Upload screen ─────────────────────────
  List<double>? _baselineEmbedding;
  List<double>? get baselineEmbedding => _baselineEmbedding;

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  @override
  void onInit() {
    super.onInit();
    _initCamera();
  }

  @override
  void onClose() {
    cameraController?.dispose();
    super.onClose();
  }

  // ── Camera initialisation ─────────────────────────────────────────────────

  Future<void> _initCamera() async {
    final frontCam = globalCameras.firstWhere(
          (c) => c.lensDirection == CameraLensDirection.front,
      orElse: () => globalCameras.isNotEmpty
          ? globalCameras.first
          : throw const CameraFailure('No cameras available'),
    );

    final controller = CameraController(
      frontCam,
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );
    cameraController = controller;

    try {
      await controller.initialize();
      update(['camera']);
    } on CameraException catch (e) {
      _setError('Camera error: ${e.description}');
    }
  }

  // ── Capture + ML Pipeline ─────────────────────────────────────────────────
  //
  // All steps run on the MAIN ISOLATE as sequential async/await.
  // ML Kit and TFLite both require the Flutter platform-channel messenger
  // which is only available on the root isolate — never use compute() for them.

  Future<void> captureAndProcess() async {
    if (!isCameraReady || isProcessing) return;

    _status.value = CaptureStatus.capturing;
    _statusMessage.value = 'Capturing…';

    try {
      // ── Step 1: Take picture ────────────────────────────────────────────
      final xFile = await cameraController!.takePicture();
      _capturedPath.value = xFile.path;

      _status.value = CaptureStatus.processing;
      _statusMessage.value = 'Detecting face…';

      // ── Step 2: ML Kit bounding box + image crop (main isolate) ────────
      // FaceProcessingHelper.extractFaceFromFile calls _detector.processImage()
      // which uses a platform channel → must stay on the main isolate.
      final croppedFace =
      await FaceProcessingHelper.extractFaceFromFile(xFile.path);

      _statusMessage.value = 'Analysing gender…';

      // ── Step 3: Gender TFLite inference (main isolate) ──────────────────
      // Interpreter.run() uses a platform channel internally → main isolate.
      final gender = _tfliteService.detectGender(croppedFace);
      _detectedGender.value = gender;

      _statusMessage.value = 'Generating face signature…';

      // ── Step 4: MobileFaceNet embedding (main isolate) ──────────────────
      final embedding = _tfliteService.generateFaceEmbedding(croppedFace);
      _baselineEmbedding = embedding;

      _status.value = CaptureStatus.done;
      _statusMessage.value = 'Done';
    } on NoFaceDetectedFailure catch (e) {
      _setError(e.message);
    } on InferenceFailure catch (e) {
      _setError(e.message);
    } on CameraException catch (e) {
      _setError('Camera capture failed: ${e.description}');
    } catch (e) {
      _setError('Unexpected error: $e');
    }
  }

  // ── Actions ───────────────────────────────────────────────────────────────

  void retake() {
    _status.value = CaptureStatus.idle;
    _statusMessage.value = '';
    _detectedGender.value = '';
    _capturedPath.value = '';
    _baselineEmbedding = null;
  }

  void goToUploadScreen() {
    if (_baselineEmbedding == null) return;
    Get.toNamed(
      AppRoutes.upload,
      arguments: {
        'baselineEmbedding': _baselineEmbedding,
        'capturedImagePath': _capturedPath.value,
      },
    );
  }

  // ── Internal ──────────────────────────────────────────────────────────────

  void _setError(String message) {
    _status.value = CaptureStatus.error;
    _statusMessage.value = message;
  }
}