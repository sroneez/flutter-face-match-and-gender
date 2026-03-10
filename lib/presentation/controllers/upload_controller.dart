import 'package:face_verify_offline/services/tflight_service.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/constants/app_constants.dart';
import '../../services/face_processing_helper.dart';

// ── State enum ────────────────────────────────────────────────────────────────
enum UploadStatus {
  idle,
  picking,
  processing,
  matched,
  mismatched,
  error,
}

/// ---------------------------------------------------------------------------
/// UploadController  (GetX controller)
/// ---------------------------------------------------------------------------
/// ROOT CAUSE FIX (same as FaceVerificationController):
///   Both google_mlkit_face_detection and tflite_flutter use Flutter platform
///   channels which are only available on the root isolate. Any call to
///   _detector.processImage() or Interpreter.run() inside compute() will
///   throw a BackgroundIsolateBinaryMessenger error.
///
/// SOLUTION:
///   All ML work runs directly on the main isolate via plain async/await.
/// ---------------------------------------------------------------------------
class UploadController extends GetxController {
  // ── Dependencies ──────────────────────────────────────────────────────────
  final TFLiteService _tfliteService = Get.find<TFLiteService>();
  final ImagePicker   _picker        = ImagePicker();

  // ── Baseline data (injected via routing arguments) ────────────────────────
  late final List<double> _baselineEmbedding;
  late final String       _capturedImagePath;

  // ── Observable state ──────────────────────────────────────────────────────
  final _status        = UploadStatus.idle.obs;
  final _statusMessage = ''.obs;
  final _uploadedPath  = ''.obs;
  final _similarity    = 0.0.obs;

  UploadStatus get status        => _status.value;
  String       get statusMessage => _statusMessage.value;
  String       get uploadedPath  => _uploadedPath.value;
  double       get similarity    => _similarity.value;
  String       get capturedPath  => _capturedImagePath;

  bool get isIdle       => _status.value == UploadStatus.idle;
  bool get isProcessing => _status.value == UploadStatus.processing ||
      _status.value == UploadStatus.picking;
  bool get isMatched    => _status.value == UploadStatus.matched;
  bool get isMismatched => _status.value == UploadStatus.mismatched;
  bool get hasResult    => isMatched || isMismatched;
  bool get hasError     => _status.value == UploadStatus.error;
  bool get hasImage     => _uploadedPath.value.isNotEmpty;

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  @override
  void onInit() {
    super.onInit();
    final args = Get.arguments as Map<String, dynamic>? ?? {};

    // FIX: Safely convert the dynamic list back into a List<double>
    final rawEmbedding = args['baselineEmbedding'];
    _baselineEmbedding = rawEmbedding != null ? List<double>.from(rawEmbedding) : [];

    _capturedImagePath = (args['capturedImagePath'] as String?) ?? '';
  }

  // ── Actions ───────────────────────────────────────────────────────────────

  Future<void> pickImage() async {
    _status.value = UploadStatus.picking;

    try {
      final xFile = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 90,
      );

      if (xFile == null) {
        _status.value = UploadStatus.idle;
        return;
      }

      _uploadedPath.value = xFile.path;
      // Clear any previous result when a new image is picked.
      _similarity.value = 0.0;
      _status.value = UploadStatus.idle;
    } catch (e) {
      _setError('Could not open gallery: $e');
    }
  }

  Future<void> verifyFaces() async {
    if (_uploadedPath.value.isEmpty || _baselineEmbedding.isEmpty) return;

    _status.value = UploadStatus.processing;
    _statusMessage.value = 'Detecting face…';

    try {
      // ── Step 1: ML Kit face detection + crop (main isolate) ────────────
      // _detector.processImage() uses a platform channel — must be main isolate.
      final croppedFace =
      await FaceProcessingHelper.extractFaceFromFile(_uploadedPath.value);

      _statusMessage.value = 'Generating face signature…';

      // ── Step 2: MobileFaceNet embedding (main isolate) ──────────────────
      // Interpreter.run() uses a platform channel — must be main isolate.
      final newEmbedding = _tfliteService.generateFaceEmbedding(croppedFace);

      _statusMessage.value = 'Comparing faces…';

      // ── Step 3: Pure-Dart cosine similarity (no platform channel) ───────
      final similarity = _tfliteService.cosineSimilarity(
        _baselineEmbedding,
        newEmbedding,
      );
      final matched = _tfliteService.isSamePerson(
        _baselineEmbedding,
        newEmbedding,
      );

      _similarity.value = similarity;
      _status.value =
      matched ? UploadStatus.matched : UploadStatus.mismatched;
      _statusMessage.value =
      matched ? 'Face matched successfully!' : 'Faces do not match.';
    } on NoFaceDetectedFailure catch (e) {
      _setError(e.message);
    } on InferenceFailure catch (e) {
      _setError(e.message);
    } catch (e) {
      _setError('Unexpected error: $e');
    }
  }

  void reset() {
    _status.value = UploadStatus.idle;
    _statusMessage.value = '';
    _uploadedPath.value = '';
    _similarity.value = 0.0;
  }

  // ── Internal ──────────────────────────────────────────────────────────────

  void _setError(String message) {
    _status.value = UploadStatus.error;
    _statusMessage.value = message;
  }
}