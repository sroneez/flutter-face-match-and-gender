// ignore_for_file: avoid_print
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

import '../core/constants/app_constants.dart';

/// ---------------------------------------------------------------------------
/// TFLiteService
/// ---------------------------------------------------------------------------
/// KEY FIX — "Bad state: Tensor data is null"
///
/// tflite_flutter's Interpreter.run() requires input/output to be either:
///   • A flat [Float32List] / [ByteBuffer]  ← contiguous native memory
///   • A shaped [List] whose *leaf elements* are Float32List, NOT plain List
///
/// Passing a plain nested Dart List<List<List<List<double>>>> causes the
/// native tensor binding to find no backing ByteData, so it returns null
/// and throws "Tensor data is null".
///
/// SOLUTION:
///   - Input:  reshape image into a ByteBuffer (via Float32List) and pass
///             that directly as the input tensor.
///   - Output: allocate a Float32List output buffer, wrap in a Map<int,Object>
///             (one entry per output tensor) and use runForMultipleInputs(),
///             which is the safest API in tflite_flutter for typed buffers.
/// ---------------------------------------------------------------------------
class TFLiteService {
  Interpreter? _genderInterpreter;
  Interpreter? _faceNetInterpreter;

  bool get isReady =>
      _genderInterpreter != null && _faceNetInterpreter != null;

  // ── 1. Initialisation ──────────────────────────────────────────────────────

  Future<void> initialise() async {
    try {
      _genderInterpreter = await Interpreter.fromAsset(
        ModelPaths.genderModel,
        options: InterpreterOptions()..threads = 2,
      );
      _faceNetInterpreter = await Interpreter.fromAsset(
        ModelPaths.mobileFaceNet,
        options: InterpreterOptions()..threads = 2,
      );

      // Print tensor shapes so you can verify they match your .tflite files.
      _printShapes('GenderModel',   _genderInterpreter!);
      _printShapes('MobileFaceNet', _faceNetInterpreter!);

      print('[TFLiteService] Both interpreters ready.');
    } catch (e) {
      throw ModelLoadFailure('Failed to load TFLite models: $e');
    }
  }

  void dispose() {
    _genderInterpreter?.close();
    _faceNetInterpreter?.close();
    _genderInterpreter = null;
    _faceNetInterpreter = null;
  }

  // ── 2. Gender Detection ────────────────────────────────────────────────────
  //
  // Input tensor  : [1, H, W, 3]  float32  (H/W read from model at runtime)
  // Output tensor : [1, N]        float32  (N classes, index with max = result)
  //
  // We read the actual input size from the model so this works for any
  // gender .tflite regardless of whether it expects 48, 64, 96, or 224 px.

  String detectGender(img.Image croppedFace) {
    _assertReady();

    try {
      final interpreter = _genderInterpreter!;

      // ── Derive input H×W from the model's own input tensor ────────────────
      final inputShape = interpreter.getInputTensor(0).shape;
      // shape is [1, height, width, channels]
      final h = inputShape[1];
      final w = inputShape[2];

      // ── Build flat Float32List input buffer ───────────────────────────────
      final inputBuffer = _imageToFloat32List(croppedFace, h, w);

      // ── Derive output size from the model's output tensor ─────────────────
      final outputShape  = interpreter.getOutputTensor(0).shape;
      final numClasses   = outputShape.last; // e.g. 2 for [male, female]
      final outputBuffer = Float32List(numClasses);

      // ── Run inference using typed ByteBuffer API ──────────────────────────
      // inputs / outputs must be Map<int, Object> where the Object is a
      // ByteBuffer-backed typed list — Float32List satisfies this.
      final inputs  = <int, Object>{0: inputBuffer.buffer};
      final outputs = <int, Object>{0: outputBuffer.buffer};

      interpreter.runForMultipleInputs(
        [inputBuffer.buffer],
        outputs,
      );

      print('[Gender] raw output: $outputBuffer');

      // Find the class index with the highest probability.
      int maxIdx = 0;
      double maxVal = outputBuffer[0];
      for (int i = 1; i < outputBuffer.length; i++) {
        if (outputBuffer[i] > maxVal) {
          maxVal = outputBuffer[i];
          maxIdx = i;
        }
      }

      // Convention used by most public gender .tflite models:
      //   index 0 → Female,  index 1 → Male
      // If your model is reversed, swap the labels here.
      final gender = maxIdx == 0 ? 'Male' : 'Female';
      print('[Gender] detected: $gender (class $maxIdx, prob ${maxVal.toStringAsFixed(3)})');
      return gender;
    } catch (e) {
      throw InferenceFailure('Gender inference failed: $e');
    }
  }

  // ── 3. Face Embedding (MobileFaceNet) ─────────────────────────────────────
  //
  // Input tensor  : [1, 112, 112, 3]  float32
  // Output tensor : [1, 192] or [1, 512]  float32  (L2-normalised embedding)

  List<double> generateFaceEmbedding(img.Image croppedFace) {
    _assertReady();

    try {
      final interpreter = _faceNetInterpreter!;

      // ── Input ─────────────────────────────────────────────────────────────
      final inputShape  = interpreter.getInputTensor(0).shape;
      final h           = inputShape[1]; // 112
      final w           = inputShape[2]; // 112
      final inputBuffer = _imageToFloat32List(croppedFace, h, w);

      // ── Output ────────────────────────────────────────────────────────────
      final outputShape  = interpreter.getOutputTensor(0).shape;
      final embeddingDim = outputShape.last; // 192 or 512
      final outputBuffer = Float32List(embeddingDim);

      interpreter.runForMultipleInputs(
        [inputBuffer.buffer],
        {0: outputBuffer.buffer},
      );

      // Cast Float32List → List<double>
      final embedding = outputBuffer.map((v) => v.toDouble()).toList();
      print('[FaceNet] embedding dim=${embedding.length}  '
          'norm=${_l2norm(embedding).toStringAsFixed(4)}');
      return embedding;
    } catch (e) {
      throw InferenceFailure('Face embedding generation failed: $e');
    }
  }

  // ── 4. Similarity Helpers ─────────────────────────────────────────────────

  bool isSamePerson(
      List<double> a,
      List<double> b, {
        double threshold = MLConstants.cosineThreshold,
      }) {
    final sim = cosineSimilarity(a, b);
    print('[Similarity] cosine=${sim.toStringAsFixed(4)}  '
        'threshold=$threshold  match=${sim >= threshold}');
    return sim >= threshold;
  }

  double cosineSimilarity(List<double> a, List<double> b) {
    assert(a.length == b.length, 'Embedding dimension mismatch');
    double dot = 0, na = 0, nb = 0;
    for (int i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
      na  += a[i] * a[i];
      nb  += b[i] * b[i];
    }
    if (na == 0 || nb == 0) return 0.0;
    return dot / (math.sqrt(na) * math.sqrt(nb));
  }

  double euclideanDistance(List<double> a, List<double> b) {
    assert(a.length == b.length, 'Embedding dimension mismatch');
    double sum = 0;
    for (int i = 0; i < a.length; i++) {
      final d = a[i] - b[i];
      sum += d * d;
    }
    return math.sqrt(sum);
  }

  // ── Private helpers ────────────────────────────────────────────────────────

  /// Resize [image] to [h]×[w] and encode as a flat [Float32List] in
  /// row-major HWC order with pixels normalised to [−1, 1].
  ///
  /// This is the ONLY input format tflite_flutter accepts reliably — a
  /// contiguous typed list whose .buffer is passed directly to the native
  /// tensor binding.
  Float32List _imageToFloat32List(img.Image image, int h, int w) {
    final resized = img.copyResize(
      image,
      width: w,
      height: h,
      interpolation: img.Interpolation.linear,
    );

    final buffer = Float32List(h * w * 3);
    int idx = 0;
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final pixel = resized.getPixel(x, y);
        buffer[idx++] = (pixel.r.toDouble() - MLConstants.normMean) / MLConstants.normStd;
        buffer[idx++] = (pixel.g.toDouble() - MLConstants.normMean) / MLConstants.normStd;
        buffer[idx++] = (pixel.b.toDouble() - MLConstants.normMean) / MLConstants.normStd;
      }
    }
    return buffer;
  }

  double _l2norm(List<double> v) {
    double s = 0;
    for (final x in v) s += x * x;
    return math.sqrt(s);
  }

  void _printShapes(String name, Interpreter interp) {
    for (int i = 0; i < interp.getInputTensors().length; i++) {
      print('[$name] input[$i] shape=${interp.getInputTensor(i).shape} '
          'type=${interp.getInputTensor(i).type}');
    }
    for (int i = 0; i < interp.getOutputTensors().length; i++) {
      print('[$name] output[$i] shape=${interp.getOutputTensor(i).shape} '
          'type=${interp.getOutputTensor(i).type}');
    }
  }

  void _assertReady() {
    if (!isReady) {
      throw const ModelLoadFailure(
        'TFLiteService is not initialised. Call initialise() first.',
      );
    }
  }
}