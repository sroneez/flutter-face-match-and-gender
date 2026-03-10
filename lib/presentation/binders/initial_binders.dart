import 'package:face_verify_offline/presentation/controllers/face_verification_controller.dart';
import 'package:face_verify_offline/presentation/controllers/upload_controller.dart';
import 'package:get/get.dart';


/// Registers controllers at app start.
///
/// NOTE: TFLiteService is intentionally NOT registered here.
/// It is initialised and registered with Get.put() in main() — before
/// runApp() — so it is guaranteed to be fully ready before any controller
/// calls Get.find<TFLiteService>().
class InitialBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<FaceVerificationController>(
          () => FaceVerificationController(),
    );
    // Get.lazyPut(()=>UploadController());
    Get.lazyPut(()=>UploadController(),fenix: true);
  }
}