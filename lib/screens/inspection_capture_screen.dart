import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../services/camera_permission_service.dart';
import '../services/inspection_storage.dart';
import 'tread_capture_screen.dart';

class InspectionCaptureScreen extends StatefulWidget {
  const InspectionCaptureScreen({
    super.key,
    required this.plate,
    required this.inspectionId,
    required this.fileName,
    required this.isVideo,
    required this.title,
    required this.icon,
    required this.description,
    this.initiallySavedCaptures = const {},
  });

  final String plate;
  final String inspectionId;
  final String fileName;
  final bool isVideo;
  final String title;
  final IconData icon;
  final String description;
  final Map<String, String> initiallySavedCaptures;

  @override
  State<InspectionCaptureScreen> createState() =>
      _InspectionCaptureScreenState();
}

class _InspectionCaptureScreenState extends State<InspectionCaptureScreen> {
  final ImagePicker _imagePicker = ImagePicker();
  late final Map<String, String> _savedCaptures;
  bool _isCapturing = false;
  String? _activePhotoCategory;

  @override
  void initState() {
    super.initState();
    _savedCaptures = Map<String, String>.of(widget.initiallySavedCaptures);
  }

  int _photoCount(String category) {
    final prefix = '${widget.fileName}_$category';
    return _savedCaptures.keys
        .where((name) => name == prefix || name.startsWith('${prefix}_'))
        .length;
  }

  String _nextCaptureName(String category) {
    final prefix = '${widget.fileName}_$category';
    final count = _photoCount(category);
    return count == 0 ? prefix : '${prefix}_${count + 1}';
  }

  Future<void> _captureAndSave({String? photoCategory}) async {
    if (_isCapturing) return;
    if (!widget.isVideo && photoCategory == null) return;

    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      _showMessage('La cámara está disponible en Android e iOS.');
      return;
    }

    setState(() {
      _isCapturing = true;
      _activePhotoCategory = photoCategory;
    });
    try {
      final permission = await CameraPermissionService.request();
      if (!mounted) return;
      if (permission != CameraPermissionResult.granted) {
        await CameraPermissionService.showDeniedMessage(context, permission);
        return;
      }

      final XFile? media;
      if (!widget.isVideo && photoCategory == 'dibujo') {
        media = await Navigator.of(context).push<XFile>(
          MaterialPageRoute<XFile>(builder: (_) => const TreadCaptureScreen()),
        );
      } else {
        media = widget.isVideo
            ? await _imagePicker.pickVideo(source: ImageSource.camera)
            : await _imagePicker.pickImage(
                source: ImageSource.camera,
                preferredCameraDevice: CameraDevice.rear,
                imageQuality: 90,
              );
      }
      if (!mounted || media == null) return;

      final captureName = widget.isVideo
          ? widget.fileName
          : _nextCaptureName(photoCategory!);
      final savedPath = await InspectionStorage.saveCapture(
        media: media,
        plate: widget.plate,
        inspectionId: widget.inspectionId,
        fileName: captureName,
        isVideo: widget.isVideo,
      );
      if (!mounted) return;

      if (widget.isVideo) {
        _savedCaptures[captureName] = savedPath;
        Navigator.of(context).pop(Map<String, String>.of(_savedCaptures));
        return;
      }

      setState(() => _savedCaptures[captureName] = savedPath);
      _showMessage(
        'Foto de ${photoCategory == 'perfil' ? 'perfil' : 'dibujo'} guardada.',
      );
    } on MissingPluginException catch (error, stackTrace) {
      debugPrint('Camera plugin is unavailable: $error\n$stackTrace');
      if (mounted) {
        _showMessage(
          'No se pudo iniciar la cámara. Cierra y vuelve a abrir la aplicación.',
        );
      }
    } on PlatformException catch (error, stackTrace) {
      debugPrint('Camera capture failed: $error\n$stackTrace');
      if (mounted) {
        _showMessage(
          'No se pudo capturar el archivo. Comprueba los permisos e inténtalo de nuevo.',
        );
      }
    } on FileSystemException catch (error, stackTrace) {
      debugPrint('Could not save captured media: $error\n$stackTrace');
      if (mounted) {
        _showMessage(
          'No se pudo guardar la captura. Comprueba el espacio disponible.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isCapturing = false;
          _activePhotoCategory = null;
        });
      }
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final profilePhotos = widget.isVideo ? 0 : _photoCount('perfil');
    final drawingPhotos = widget.isVideo ? 0 : _photoCount('dibujo');

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isVideo ? widget.title : 'Fotos de la rueda'),
      ),
      body: SafeArea(
        child: widget.isVideo
            ? _buildVideoContent(context)
            : _buildWheelContent(
                context,
                profilePhotos: profilePhotos,
                drawingPhotos: drawingPhotos,
              ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          decoration: BoxDecoration(
            color: Theme.of(context).scaffoldBackgroundColor,
            border: Border(
              top: BorderSide(color: Theme.of(context).dividerColor),
            ),
          ),
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _isCapturing
                  ? null
                  : () => Navigator.of(
                      context,
                    ).pop(Map<String, String>.of(_savedCaptures)),
              icon: const Icon(Icons.check_circle_outline),
              label: Text(
                widget.isVideo
                    ? 'Volver al vehículo'
                    : 'Guardar fotos y volver',
              ),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWheelContent(
    BuildContext context, {
    required int profilePhotos,
    required int drawingPhotos,
  }) {
    final colors = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      children: [
        Text(
          'Vehículo · ${widget.plate}',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 20),
        Center(
          child: Container(
            width: 112,
            height: 112,
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFFFFB800), width: 3),
            ),
            child: Icon(widget.icon, size: 56, color: colors.onSurface),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          widget.title,
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Text(
          'Puedes hacer tantas fotos como necesites. Para completar la rueda, añade al menos una de cada tipo.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: colors.onSurface.withValues(alpha: 0.72),
          ),
        ),
        const SizedBox(height: 24),
        _CaptureCategoryCard(
          title: 'Perfil',
          description: 'Vista lateral completa de la rueda.',
          photoCount: profilePhotos,
          isCapturing: _isCapturing,
          isActive: _activePhotoCategory == 'perfil',
          onTap: () => _captureAndSave(photoCategory: 'perfil'),
        ),
        const SizedBox(height: 14),
        _CaptureCategoryCard(
          title: 'Dibujo',
          description: 'Banda de rodadura fotografiada desde arriba.',
          photoCount: drawingPhotos,
          isCapturing: _isCapturing,
          isActive: _activePhotoCategory == 'dibujo',
          onTap: () => _captureAndSave(photoCategory: 'dibujo'),
        ),
        const SizedBox(height: 16),
        Text(
          'Al terminar, usa “Guardar fotos y volver” al pie de la pantalla.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: colors.onSurface.withValues(alpha: 0.65),
          ),
        ),
      ],
    );
  }

  Widget _buildVideoContent(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Vehículo · ${widget.plate}',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 32),
        Center(
          child: Container(
            width: 160,
            height: 160,
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFFFFB800), width: 3),
            ),
            child: Icon(widget.icon, size: 80, color: colors.onSurface),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          widget.title,
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 12),
        Text(
          widget.description,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
            color: colors.onSurface.withValues(alpha: 0.72),
          ),
        ),
        const SizedBox(height: 20),
        const Chip(
          avatar: Icon(Icons.video_file_outlined, size: 18),
          label: Text('Se guarda en el dispositivo, sin analizar'),
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: _isCapturing ? null : _captureAndSave,
          icon: _isCapturing
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.videocam_outlined),
          label: Text(_isCapturing ? 'Guardando...' : 'Grabar vídeo 360°'),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
        ),
      ],
    );
  }
}

class _CaptureCategoryCard extends StatelessWidget {
  const _CaptureCategoryCard({
    required this.title,
    required this.description,
    required this.photoCount,
    required this.isCapturing,
    required this.isActive,
    required this.onTap,
  });

  final String title;
  final String description;
  final int photoCount;
  final bool isCapturing;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.camera_alt_outlined, color: colors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      description,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onSurface.withValues(alpha: 0.7),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Chip(
                label: Text('$photoCount'),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: isCapturing ? null : onTap,
              icon: isCapturing
                  ? isActive
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.add_a_photo_outlined)
                  : const Icon(Icons.add_a_photo_outlined),
              label: Text(
                isActive ? 'Abriendo cámara...' : 'Añadir fotos de $title',
              ),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
