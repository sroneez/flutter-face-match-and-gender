# Face Verify — Offline On-Device Face Verification

A production-ready Flutter app that captures a face with the front camera, classifies gender,
generates a biometric face embedding, and verifies a subsequently uploaded image — all **100%
offline** with no network calls. Built with Clean Architecture, GetX state management, and on-device
ML via `tflite_flutter` and `google_mlkit_face_detection`.

---

## Table of Contents

1. [Architecture](#architecture)
2. [File Reference](#file-reference)
3. [Setup](#setup)
4. [ML Pipeline](#ml-pipeline)
5. [App Flow](#app-flow)
6. [Key Packages](#key-packages)
7. [Known Issues & Fixes](#known-issues--fixes)
8. [Tuning the Match Threshold](#tuning-the-match-threshold)
9. [Platform Configuration](#platform-configuration)

---

## Architecture

The project follows **Clean Architecture** with three clearly separated layers that only depend
inward:

```
┌─────────────────────────────────────────────┐
│              Presentation Layer             │
│   screens  ·  controllers  ·  widgets       │
├─────────────────────────────────────────────┤
│               Service Layer                 │
│   TFLiteService  ·  FaceProcessingHelper    │
├─────────────────────────────────────────────┤
│                Core Layer                   │
│      constants  ·  theme  ·  failures       │
└─────────────────────────────────────────────┘
```

**Dependency rule:** Presentation knows about Services. Services know about Core. Core knows about
nothing.

---

## File Reference

```
lib/
├── main.dart                                  # Entry point — cameras + TFLite init before runApp
│
├── core/
│   ├── constants/
│   │   └── app_constants.dart                 # ModelPaths, MLConstants, AppFailure types
│   └── theme/
│       └── app_theme.dart                     # Dark theme, colour palette, component defaults
│
├── services/                                  ── Service Layer ──
│   ├── tflite_service.dart                    # Gender inference + MobileFaceNet embeddings
│   │                                          # + cosine/Euclidean similarity helpers
│   └── face_processing_helper.dart            # ML Kit bounding box detection + image crop
│
└── presentation/                              ── UI Layer ──
    ├── bindings/
    │   ├── initial_binding.dart               # Registers FaceVerificationController at start
    │   └── upload_binding.dart                # Registers UploadController for the Upload route
    ├── controllers/
    │   ├── face_verification_controller.dart  # Step 1 state: capture → detect → embed
    │   └── upload_controller.dart             # Step 2 state: pick → embed → compare
    ├── routes/
    │   ├── app_routes.dart                    # Route name constants
    │   └── app_pages.dart                     # GetPage definitions + bindings
    ├── screens/
    │   ├── face_verification_screen.dart      # Live camera preview + capture UI
    │   └── upload_screen.dart                 # Gallery picker + verification result UI
    └── widgets/
        └── shared_widgets.dart                # GlassCard, StepIndicator, ScanLineOverlay,
                                               # ActionButton, StatusBadge, SimilarityMeter,
                                               # FaceGuideOval, CornerBracketPainter
```

---

## Setup

### 1. Install dependencies

```bash
flutter pub get
```

### 2. Add your TFLite model files

Create the `assets/models/` directory and add both model files:

```
assets/
└── models/
    ├── gender_model.tflite      ← gender classification model
    └── mobilefacenet.tflite     ← MobileFaceNet face embedding model
```

`pubspec.yaml` already declares these asset paths — no changes needed there.

#### Recommended model sources

| Model                  | Where to get it                                                                              |
|------------------------|----------------------------------------------------------------------------------------------|
| `mobilefacenet.tflite` | [sirius-ai/MobileFaceNet_TF](https://github.com/sirius-ai/MobileFaceNet_TF) — 192-dim output |
| `gender_model.tflite`  | Any Keras/TFLite binary classifier trained on UTKFace or similar dataset                     |

### 3. Verify tensor shapes at startup

When the app first launches, `TFLiteService.initialise()` prints each model's input and output
tensor shapes to the debug console:

```
[GenderModel]   input[0]  shape=[1, 64, 64, 3]  type=float32
[GenderModel]   output[0] shape=[1, 2]           type=float32
[MobileFaceNet] input[0]  shape=[1, 112, 112, 3] type=float32
[MobileFaceNet] output[0] shape=[1, 192]         type=float32
```

Cross-check these against your `.tflite` files. The code reads input height/width and output
embedding dimension **dynamically** from the interpreter at runtime, so any standard gender model (
48 px, 64 px, 96 px, 224 px input) and both 192-dim and 512-dim MobileFaceNet variants work without
any code changes.

### 4. Adjust the match threshold (optional)

```dart
// lib/core/constants/app_constants.dart
static const double cosineThreshold = 0.50; // ≥ this → same person
```

See [Tuning the Match Threshold](#tuning-the-match-threshold) for guidance.

### 5. Run

```bash
flutter run
```

---

## ML Pipeline

Every step runs on the **main isolate**. Neither `google_mlkit_face_detection` nor `tflite_flutter`
can be called from a background isolate — see [Known Issues & Fixes](#known-issues--fixes) for the
full explanation.

```
Camera capture / Gallery pick  (JPEG file on disk)
              │
              ▼
┌─────────────────────────────────────────────────┐
│  FaceProcessingHelper.extractFaceFromFile()      │
│                                                  │
│  1. img.decodeImage()  →  img.Image (full res)  │
│  2. ML Kit processImage()  →  bounding box      │
│  3. Clamp box to image bounds                   │
│  4. Add 15% margin for forehead/chin context    │
│  5. img.copyCrop()  →  img.Image (face only)    │
└─────────────────────────────────────────────────┘
              │  img.Image  (cropped face)
              ▼
┌─────────────────────────────────────────────────┐
│  TFLiteService                                   │
│                                                  │
│  detectGender(croppedFace)                       │
│    img.copyResize()  →  H×W from model shape    │
│    _imageToFloat32List()                         │
│      pixel normalisation: (px − 127.5) / 127.5  │
│      output: Float32List  [H × W × 3]           │
│    runForMultipleInputs([input.buffer],          │
│                         {0: output.buffer})      │
│    argmax(output)  →  "Male" | "Female"          │
│                                                  │
│  generateFaceEmbedding(croppedFace)              │
│    img.copyResize()  →  112 × 112               │
│    _imageToFloat32List()  →  Float32List         │
│    runForMultipleInputs(...)                     │
│    Float32List  →  List<double>  (192 or 512 D) │
└─────────────────────────────────────────────────┘
              │  List<double>  baseline embedding
              │
              │  (passed to Upload screen via Get.arguments)
              │
              ▼
┌─────────────────────────────────────────────────┐
│  TFLiteService.isSamePerson()                    │
│                                                  │
│  cosineSimilarity(a, b)                          │
│    = dot(a, b) / (‖a‖ · ‖b‖)                   │
│                                                  │
│  similarity ≥ cosineThreshold  →  match = true  │
│  similarity <  cosineThreshold  →  match = false│
└─────────────────────────────────────────────────┘
```

---

## App Flow

```
App Launch
  │
  ├─ await availableCameras()
  ├─ await TFLiteService.initialise()   ← models loaded before first frame
  ├─ Get.put(tfliteService, permanent)
  └─ runApp()
        │
        ▼
Screen 1 — FaceVerificationScreen
  │  Live front-camera preview with oval face guide overlay
  │  Animated scan line while processing
  │
  ├─ [Tap shutter]
  │     CameraController.takePicture()
  │     FaceProcessingHelper.extractFaceFromFile()
  │     TFLiteService.detectGender()        → "Male" / "Female"  (shown as badge)
  │     TFLiteService.generateFaceEmbedding() → baselineEmbedding
  │
  ├─ [Retake]  →  reset, show camera preview again
  │
  └─ [Next]
        │
        ▼
Screen 2 — UploadScreen
  │  Reference face thumbnail (captured image)
  │  Gallery picker via image_picker
  │
  ├─ [Choose from Gallery]  →  ImagePicker.pickImage()
  │
  ├─ [Verify Faces]
  │     FaceProcessingHelper.extractFaceFromFile()  (uploaded image)
  │     TFLiteService.generateFaceEmbedding()
  │     TFLiteService.isSamePerson(baseline, new)
  │       ✓ Match    → green result card + similarity meter
  │       ✗ Mismatch → red result card + similarity meter
  │
  └─ [Reset]  →  clear uploaded image, ready for another attempt
```

---

## Key Packages

| Package                       | Version   | Purpose                                                   |
|-------------------------------|-----------|-----------------------------------------------------------|
| `tflite_flutter`              | ^0.10.4   | On-device TFLite inference — gender model + MobileFaceNet |
| `google_mlkit_face_detection` | ^0.11.0   | Face bounding box detection (offline, on-device)          |
| `image`                       | ^4.1.7    | Image decode, crop, resize, pixel access                  |
| `camera`                      | ^0.10.5+9 | Live front-camera preview and JPEG capture                |
| `image_picker`                | ^1.1.2    | Gallery image selection on Android and iOS                |
| `get`                         | ^4.6.6    | Reactive state (GetX), dependency injection, routing      |

---

## Known Issues & Fixes

Three bugs were encountered and resolved during development. They are documented here so you don't
hit them again if you extend the codebase.

---

### Bug 1 — `BackgroundIsolateBinaryMessenger` crash

**Error:**

```
Bad state: The BackgroundIsolateBinaryMessenger.instance value is invalid
until BackgroundIsolateBinaryMessenger.ensureInitialized is executed.
```

**Cause:** The original code used `compute()` to run face detection and TFLite inference in a
background isolate. Both `google_mlkit_face_detection` and `tflite_flutter` communicate with native
SDKs through Flutter **platform channels**, which are only available on the root/main isolate.
Calling them from a `compute()` isolate raises this error.

**Fix:** Remove all `compute()` calls. Run ML Kit detection and TFLite inference directly on the
main isolate with plain `async/await`. The Dart event loop yields control at each `await`, keeping
the UI responsive and allowing `GetX<T>` to update status messages between steps.

```dart
// ❌ Before — crashes with BackgroundIsolateBinaryMessenger error
final face = await

compute(_extractFaceIsolate, imagePath);

// ✅ After — runs on main isolate, UI stays responsive
final face = await
FaceProcessingHelper.extractFaceFromFile
(
imagePath
);
```

**Rule of thumb:** Never use `compute()` with any package that wraps a native SDK. Use it only for
pure-Dart CPU work (JSON parsing, sorting, math) that has zero platform-channel dependencies.

---

### Bug 2 — `TFLiteService is not initialised`

**Error:**

```
Unexpected error: TFLiteService is not initialised. Call initialise() first.
```

**Cause:** `TFLiteService` was registered with `Get.putAsync()` inside `InitialBinding`.
`Get.putAsync` fires the async factory but **does not block** until it completes. The first screen
built while `initialise()` was still running, so `Get.find<TFLiteService>()` returned the instance
before the models were loaded.

**Fix:** Initialise `TFLiteService` eagerly in `main()` with a plain `await`, then register the
already-ready instance with `Get.put()` before calling `runApp()`.

```dart
// ❌ Before — Get.putAsync does not block; models may not be loaded yet
Get.putAsync<TFLiteService>
(
() async {
final s = TFLiteService();
await s.initialise(); // still running when first screen builds
return s;
}, permanent: true);

// ✅ After — fully awaited before runApp(); guaranteed ready
final tfliteService = TFLiteService();
await tfliteService.initialise(); // blocks until models are loaded
Get.put<TFLiteService>(tfliteService, permanent: true);
runApp(const FaceVerifyApp()); // nothing renders until line above completes
```

**Rule of thumb:** Any service that loads heavy native resources (TFLite models, databases, config
files) must be `await`-ed in `main()` and registered with `Get.put()` — never with `Get.putAsync()`
when other controllers depend on it being immediately ready.

---

### Bug 3 — `Tensor data is null` during inference

**Error:**

```
Gender inference failed: Bad state: Tensor data is null
```

**Cause:** The original inference code built the input as a nested Dart
`List<List<List<List<double>>>>` and passed it to `Interpreter.run()`. The `tflite_flutter` native
binding expects a **contiguous typed buffer** (a `Float32List` or its `.buffer`). A plain Dart
`List` is heap-allocated objects with no backing `ByteData`, so the native tensor pointer comes back
null.

**Fix:** Replace the nested list with a flat `Float32List`, wrap both input and output in `.buffer`,
and use `runForMultipleInputs()` which accepts explicit `ByteBuffer` references.

```dart
// ❌ Before — nested Dart List has no ByteBuffer; causes "Tensor data is null"
final input = List.generate(1, (_) =>
    List.generate(64, (_) =>
        List.generate(64, (_) => List.filled(3, 0.0))));
interpreter.run
(input, outputBuffer);

// ✅ After — flat Float32List has a real ByteBuffer
final input = _imageToFloat32List(image, h, w); // Float32List
final output = Float32List(numClasses);
interpreter.runForMultipleInputs
([input.buffer], // List<ByteBuffer>
    {0: output.buffer}, // Map<int, ByteBuffer>
);
```

Additionally, the input H×W and output class count are now read **from the interpreter itself** at
runtime, so the service adapts to any model size automatically:

```dart

final inputShape = interpreter
    .getInputTensor(0)
    .shape; // e.g. [1, 64, 64, 3]
final outputShape = interpreter
    .getOutputTensor(0)
    .shape; // e.g. [1, 2]
final h = inputShape[1];
final w = inputShape[2];
final numClasses = outputShape.last;
```

---

### Bug 4 — `Improper use of GetX` on the Upload screen

**Error:**

```
[GETX] Improper use of GetX has been detected.
```

**Cause:** Four distinct GetX anti-patterns were present in `upload_screen.dart`:

| Anti-pattern                                                      | Why it fails                                                                              |
|-------------------------------------------------------------------|-------------------------------------------------------------------------------------------|
| `Obx` nested inside another `Obx`                                 | GetX cannot track subscriptions across conflicting reactive scopes                        |
| `Obx` whose callback reads zero `.obs` fields                     | GetX has no observables to subscribe to, so it can never rebuild — and warns about it     |
| `if (ctrl.hasResult)` in the static `build()` body                | `StatelessWidget.build()` runs once; the condition is evaluated at first paint and frozen |
| Sub-widgets receiving the controller and calling `Obx` internally | Creates secondary subscription chains that lose context when the parent rebuilds          |

**Fix:** Replace the entire screen's reactive strategy with a single top-level
`GetX<UploadController>` that re-runs its `builder` whenever any observable changes. All child
widgets become pure display widgets that receive plain values — no controller references, no `Obx`
inside them.

```dart
// ❌ Before — nested Obx, static if(), controller passed into sub-widgets
Obx
(
() => OutlinedButton.icon(
label: Obx(() => Text(ctrl.hasImage ? 'Change' : 'Choose')), // nested Obx ❌
))
if (ctrl.hasResult) ...[ // outside reactive scope ❌
Obx(() => ActionButton(...)),
]

// ✅ After — single GetX<T> at the top; children receive plain values
GetX<UploadController>(
builder: (ctrl) {
return Scaffold(
body: Column(children: [
OutlinedButton(label: Text(ctrl.uploadedPath.isNotEmpty ? 'Change' : 'Choose')),
if (ctrl.isMatched || ctrl.isMismatched)
_ResultCard(matched: ctrl.isMatched, similarity: ctrl.similarity),
]),
);
},
)
```

**Rule of thumb:** Never nest `Obx` inside `Obx`. Never read reactive state outside a `GetX`/`Obx`
scope. Pass plain values (not controllers) into child widgets.

---

## Tuning the Match Threshold

The cosine similarity score ranges from 0.0 (completely different) to 1.0 (identical). The default
threshold is `0.50`.

| Threshold | Behaviour                                                                   |
|-----------|-----------------------------------------------------------------------------|
| `0.40`    | Lenient — accepts more matches, higher false-positive rate                  |
| `0.50`    | Default — good balance for MobileFaceNet 192-dim                            |
| `0.60`    | Strict — fewer false positives, may reject the same person in poor lighting |
| `0.70`    | Very strict — recommended only for high-quality, well-lit captures          |

Change the value in `lib/core/constants/app_constants.dart`:

```dart

static const double cosineThreshold = 0.50;
```

The similarity percentage is displayed live on the result card so you can observe scores during
testing and calibrate accordingly.

---

## Platform Configuration

### Android — `android/app/src/main/AndroidManifest.xml`

Required permissions already present:

```xml

<uses-permission android:name="android.permission.CAMERA" /><uses-permission
android:name="android.permission.READ_MEDIA_IMAGES" /><uses-permission
android:name="android.permission.INTERNET" />
```

The `<queries>` block for `image_picker` (required on Android 11+) is also included.

### iOS — `ios/Runner/Info.plist`

Required usage descriptions already present:

```xml

<key>NSCameraUsageDescription</key><key>NSPhotoLibraryUsageDescription</key><key>
NSMicrophoneUsageDescription
</key>
```

No additional configuration is needed on either platform.