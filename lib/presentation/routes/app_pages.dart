import 'package:face_verify_offline/presentation/screens/face_verification_screen.dart';
import 'package:face_verify_offline/presentation/screens/upload_screen.dart';
import 'package:get/get.dart';
import 'app_routes.dart';

// TODO: Import your actual screen files here
// import '../screens/face_verification_screen.dart';
// import '../screens/upload_screen.dart';

class AppPages {
  AppPages._();

  // Set the initial route for when the app starts
  static const initial = AppRoutes.faceVerification;

  static final routes = [
    GetPage(
      name: AppRoutes.faceVerification,
      page: () => const FaceVerificationScreen(), // Replace with your actual widget
      // binding: FaceVerificationBinding(), // You can add GetX bindings here later
    ),
    GetPage(
      name: AppRoutes.upload,
      page: () => const UploadScreen(), // Replace with your actual widget
      // binding: UploadBinding(),
    ),
  ];
}