// ── Model asset paths ────────────────────────────────────────────────────────
class ModelPaths {
  static const String genderModel    = 'assets/models/gender_model.tflite';
  static const String mobileFaceNet  = 'assets/models/mobilefacenet.tflite';
}

// ── ML constants ─────────────────────────────────────────────────────────────
class MLConstants {
  /// MobileFaceNet expects 112 × 112 RGB input.
  static const int faceInputSize = 112;

  /// Pixel normalisation: (pixel − 127.5) / 127.5  → range [−1, 1].
  static const double normMean   = 127.5;
  static const double normStd    = 127.5;

  /// Gender model input size (commonly 64×64; adjust if your model differs).
  static const int genderInputSize = 64;

  /// Cosine-similarity threshold: ≥ threshold → same person.
  static const double cosineThreshold   = 0.50;

  /// Euclidean-distance threshold: ≤ threshold → same person.
  static const double euclideanThreshold = 1.10;
}

// ── App-level failure types ───────────────────────────────────────────────────
abstract class AppFailure implements Exception {
  final String message;
  const AppFailure(this.message);

  @override
  String toString() => message;
}

class CameraFailure extends AppFailure {
  const CameraFailure(super.message);
}

class ModelLoadFailure extends AppFailure {
  const ModelLoadFailure(super.message);
}

class NoFaceDetectedFailure extends AppFailure {
  const NoFaceDetectedFailure([String msg = 'No face detected in the image.'])
      : super(msg);
}

class InferenceFailure extends AppFailure {
  const InferenceFailure(super.message);
}