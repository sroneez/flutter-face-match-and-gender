import 'package:camera/camera.dart';
import 'package:face_verify_offline/presentation/binders/initial_binders.dart';
import 'package:face_verify_offline/presentation/routes/app_pages.dart';
import 'package:face_verify_offline/presentation/routes/app_routes.dart';
import 'package:face_verify_offline/services/tflight_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import 'core/theme/app_theme.dart';

List<CameraDescription> globalCameras = [];

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
    ),
  );

  // ── 1. Cameras ────────────────────────────────────────────────────────────
  try {
    globalCameras = await availableCameras();
  } on CameraException catch (e) {
    debugPrint('Camera init error: ${e.description}');
  }

  // ── 2. TFLite models ──────────────────────────────────────────────────────
  // IMPORTANT: We initialise TFLiteService here, BEFORE runApp(), and
  // register the already-ready instance with Get.put(permanent: true).
  //
  // Why not Get.putAsync inside InitialBinding?
  //   Get.putAsync fires the factory but does NOT await its completion before
  //   the first screen builds. Any controller that calls Get.find<TFLiteService>()
  //   during its onInit() receives the instance while initialise() is still
  //   running, so isReady == false and inference throws "not initialised".
  //
  // By awaiting here in main() we guarantee the service is fully loaded
  // before a single widget is rendered.
  final tfliteService = TFLiteService();
  try {
    await tfliteService.initialise();
    debugPrint('[main] TFLiteService ready.');
  } catch (e) {
    // Models missing from assets — app can still launch but ML will fail.
    debugPrint('[main] TFLiteService init failed: $e');
  }
  // Register the ready instance so every Get.find<TFLiteService>() resolves
  // synchronously from this point on.
  Get.put<TFLiteService>(tfliteService, permanent: true);

  runApp(const FaceVerifyApp());
}

class FaceVerifyApp extends StatelessWidget {
  const FaceVerifyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return GetMaterialApp(
      title: 'Face Verify',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      // InitialBinding no longer registers TFLiteService — that is done above.
      // It only registers the FaceVerificationController.
      initialBinding: InitialBinding(),
      initialRoute: AppRoutes.faceVerification,
      getPages: AppPages.routes,
    );
  }
}