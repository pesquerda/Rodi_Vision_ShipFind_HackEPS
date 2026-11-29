import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

enum CameraPermissionResult { granted, denied, permanentlyDenied }

class CameraPermissionService {
  static Future<CameraPermissionResult> request() async {
    if (defaultTargetPlatform != TargetPlatform.android) {
      return CameraPermissionResult.granted;
    }

    final status = await Permission.camera.request();
    if (status.isGranted) return CameraPermissionResult.granted;
    if (status.isPermanentlyDenied || status.isRestricted) {
      return CameraPermissionResult.permanentlyDenied;
    }
    return CameraPermissionResult.denied;
  }

  static Future<void> showDeniedMessage(
    BuildContext context,
    CameraPermissionResult result,
  ) async {
    if (!context.mounted) return;

    if (result == CameraPermissionResult.denied) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Necesitamos permiso para usar la cámara.'),
        ),
      );
      return;
    }

    final openSettings = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Permiso de cámara desactivado'),
        content: const Text(
          'Activa el permiso de cámara en los ajustes de la aplicación para continuar.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Abrir ajustes'),
          ),
        ],
      ),
    );
    if (openSettings != true || !context.mounted) return;

    final opened = await openAppSettings();
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudieron abrir los ajustes.')),
      );
    }
  }
}
