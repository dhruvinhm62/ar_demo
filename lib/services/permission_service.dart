import 'package:permission_handler/permission_handler.dart';

/// Handles runtime camera permission requests using permission_handler.
class PermissionService {
  /// Requests the camera permission and returns whether it was granted.
  Future<bool> requestCameraPermission() async {
    final status = await Permission.camera.request();
    return status.isGranted;
  }

  /// Checks the current camera permission status without prompting.
  Future<bool> hasCameraPermission() async {
    final status = await Permission.camera.status;
    return status.isGranted;
  }

  /// Opens the app settings page so the user can manually enable permissions.
  Future<void> openSettings() async {
    await openAppSettings();
  }
}
