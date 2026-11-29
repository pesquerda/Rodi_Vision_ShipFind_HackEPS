import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

class InspectionStorage {
  static const _wheelCapturePrefixes = [
    'wheel_front_left_',
    'wheel_front_right_',
    'wheel_rear_left_',
    'wheel_rear_right_',
  ];

  static const _captureExtensions = {
    '.jpg',
    '.jpeg',
    '.png',
    '.mp4',
    '.mov',
    '.m4v',
  };

  static Future<Directory> _inspectionDirectory({
    required String plate,
    required String inspectionId,
  }) async {
    final documentsDirectory = await getApplicationDocumentsDirectory();
    final safePlate = plate.replaceAll(RegExp(r'[^A-Z0-9]'), '_');
    final safeInspectionId = inspectionId.replaceAll(
      RegExp(r'[^A-Za-z0-9_-]'),
      '',
    );

    return Directory(
      [
        documentsDirectory.path,
        'rodi_vision',
        'inspections',
        '${safePlate}_$safeInspectionId',
      ].join(Platform.pathSeparator),
    );
  }

  static Future<String> saveCapture({
    required XFile media,
    required String plate,
    required String inspectionId,
    required String fileName,
    required bool isVideo,
  }) async {
    final directory = await _inspectionDirectory(
      plate: plate,
      inspectionId: inspectionId,
    );
    await directory.create(recursive: true);

    final extensionStart = media.name.lastIndexOf('.');
    final extension = extensionStart >= 0
        ? media.name.substring(extensionStart).toLowerCase()
        : (isVideo ? '.mp4' : '.jpg');
    final safeFileName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final destination = File(
      '${directory.path}${Platform.pathSeparator}$safeFileName$extension',
    );
    final savedFile = await File(media.path).copy(destination.path);
    return savedFile.path;
  }

  static Future<List<File>> listCaptures({
    required String plate,
    required String inspectionId,
  }) async {
    final directory = await _inspectionDirectory(
      plate: plate,
      inspectionId: inspectionId,
    );
    if (!await directory.exists()) return const <File>[];

    final captures = <File>[];
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) continue;
      final path = entity.path.toLowerCase();
      if (_captureExtensions.any(path.endsWith)) captures.add(entity);
    }

    captures.sort(
      (first, second) =>
          first.uri.pathSegments.last.compareTo(second.uri.pathSegments.last),
    );
    return captures;
  }

  static Future<void> deleteInspection({
    required String plate,
    required String inspectionId,
  }) async {
    final directory = await _inspectionDirectory(
      plate: plate,
      inspectionId: inspectionId,
    );
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  }

  static Future<void> deleteWheelCaptures({
    required String plate,
    required String inspectionId,
  }) async {
    final directory = await _inspectionDirectory(
      plate: plate,
      inspectionId: inspectionId,
    );
    if (!await directory.exists()) return;

    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) continue;
      final fileName = entity.uri.pathSegments.last;
      if (_wheelCapturePrefixes.any(fileName.startsWith)) {
        await entity.delete();
      }
    }
  }
}
