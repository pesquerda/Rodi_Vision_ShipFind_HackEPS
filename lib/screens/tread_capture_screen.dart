import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../utils/phone_vertical_alignment.dart';

class TreadCaptureScreen extends StatefulWidget {
  const TreadCaptureScreen({super.key});

  @override
  State<TreadCaptureScreen> createState() => _TreadCaptureScreenState();
}

class _TreadCaptureScreenState extends State<TreadCaptureScreen> {
  static const _alignmentToleranceDegrees = 5.0;
  static const _smoothingFactor = 0.2;

  CameraController? _cameraController;
  StreamSubscription<AccelerometerEvent>? _accelerometerSubscription;
  double? _tiltDegrees;
  bool _sensorUnavailable = false;
  bool _isTakingPicture = false;
  String? _cameraError;

  bool get _isAligned =>
      _tiltDegrees != null && _tiltDegrees! <= _alignmentToleranceDegrees;

  @override
  void initState() {
    super.initState();
    _listenToAccelerometer();
    unawaited(_initializeCamera());
  }

  void _listenToAccelerometer() {
    _accelerometerSubscription =
        accelerometerEventStream(
          samplingPeriod: const Duration(milliseconds: 50),
        ).listen(
          _handleAccelerometer,
          onError: (Object error) {
            debugPrint('Accelerometer stream failed: $error');
            if (!mounted) return;
            setState(() => _sensorUnavailable = true);
          },
        );
  }

  void _handleAccelerometer(AccelerometerEvent event) {
    final measuredTilt = phoneTiltFromPortraitVerticalDegrees(
      x: event.x,
      y: event.y,
      z: event.z,
    );
    if (!mounted) return;
    setState(() {
      _tiltDegrees = _tiltDegrees == null
          ? measuredTilt
          : _tiltDegrees! + _smoothingFactor * (measuredTilt - _tiltDegrees!);
    });
  }

  Future<void> _initializeCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw CameraException(
          'no_camera',
          'No hay ninguna cámara disponible en este dispositivo.',
        );
      }
      final camera = cameras.firstWhere(
        (availableCamera) =>
            availableCamera.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        camera,
        ResolutionPreset.high,
        enableAudio: false,
      );
      _cameraController = controller;
      await controller.initialize();
      if (mounted) setState(() {});
    } on CameraException catch (error, stackTrace) {
      debugPrint('Could not initialize tread camera: $error\n$stackTrace');
      if (!mounted) return;
      setState(() {
        _cameraError =
            error.description ??
            'No se pudo iniciar la cámara. Comprueba los permisos.';
      });
    } on PlatformException catch (error, stackTrace) {
      debugPrint('Camera platform setup failed: $error\n$stackTrace');
      if (!mounted) return;
      setState(() {
        _cameraError = 'No se pudo iniciar la cámara. Comprueba los permisos.';
      });
    }
  }

  Future<void> _takePicture() async {
    final controller = _cameraController;
    if (controller == null ||
        !controller.value.isInitialized ||
        _isTakingPicture ||
        (!_isAligned && !_sensorUnavailable)) {
      return;
    }

    setState(() => _isTakingPicture = true);
    try {
      final image = await controller.takePicture();
      if (!mounted) return;
      Navigator.of(context).pop(image);
    } on CameraException catch (error, stackTrace) {
      debugPrint('Could not capture tread photo: $error\n$stackTrace');
      if (!mounted) return;
      setState(() => _isTakingPicture = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo tomar la foto. Inténtalo otra vez.'),
        ),
      );
    } on PlatformException catch (error, stackTrace) {
      debugPrint('Tread photo capture failed: $error\n$stackTrace');
      if (!mounted) return;
      setState(() => _isTakingPicture = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo tomar la foto. Inténtalo otra vez.'),
        ),
      );
    }
  }

  Color _alignmentColor(ColorScheme colors) {
    if (_sensorUnavailable) return colors.tertiary;
    if (_isAligned) return Colors.green.shade400;
    return Colors.orange.shade300;
  }

  String get _alignmentMessage {
    if (_sensorUnavailable) {
      return 'Nivel no disponible: puedes hacer la foto sin esta guía.';
    }
    if (_tiltDegrees == null) return 'Midiendo la inclinación del móvil…';
    if (_isAligned) return '¡Perfecto! El móvil está vertical.';
    return 'Corrige la inclinación hacia delante, atrás o los lados.';
  }

  @override
  void dispose() {
    _accelerometerSubscription?.cancel();
    final controller = _cameraController;
    if (controller != null) unawaited(controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final controller = _cameraController;
    final cameraReady = controller?.value.isInitialized ?? false;
    final alignmentColor = _alignmentColor(colors);
    final canTakePicture =
        cameraReady && (_isAligned || _sensorUnavailable) && !_isTakingPicture;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Foto del dibujo'),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: alignmentColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: alignmentColor.withValues(alpha: 0.6),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      _isAligned
                          ? Icons.check_circle
                          : _sensorUnavailable
                          ? Icons.info_outline
                          : Icons.screen_rotation_alt,
                      color: alignmentColor,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _alignmentMessage,
                        style: TextStyle(
                          color: alignmentColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (!_sensorUnavailable && _tiltDegrees != null)
                      Text(
                        '${_tiltDegrees!.toStringAsFixed(0)}°',
                        style: TextStyle(
                          color: alignmentColor,
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: _cameraError != null
                      ? _CameraErrorPanel(
                          message: _cameraError!,
                          onRetry: () {
                            setState(() => _cameraError = null);
                            unawaited(_initializeCamera());
                          },
                        )
                      : controller == null || !controller.value.isInitialized
                      ? const Center(
                          child: CircularProgressIndicator(color: Colors.white),
                        )
                      : Stack(
                          fit: StackFit.expand,
                          alignment: Alignment.center,
                          children: [
                            CameraPreview(controller),
                            IgnorePointer(
                              child: Center(
                                child: Container(
                                  width: 220,
                                  height: 260,
                                  decoration: BoxDecoration(
                                    border: Border.all(
                                      color: Colors.white.withValues(
                                        alpha: 0.85,
                                      ),
                                      width: 2,
                                    ),
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                  child: Align(
                                    alignment: Alignment.center,
                                    child: Container(
                                      width: 72,
                                      height: 72,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: const Color(0xFFFFB800),
                                          width: 2,
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: const Text(
                                        'MONEDA',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
              child: Column(
                children: [
                  const Text(
                    'Centra el dibujo y la moneda de referencia dentro del marco. Mantén el móvil vertical.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70, height: 1.35),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: canTakePicture ? _takePicture : null,
                      icon: _isTakingPicture
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.camera_alt_outlined),
                      label: Text(
                        _sensorUnavailable
                            ? 'Hacer foto sin nivel'
                            : _isAligned
                            ? 'Hacer foto'
                            : 'Alinea el móvil para continuar',
                      ),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        backgroundColor: const Color(0xFFFFB800),
                        foregroundColor: const Color(0xFF0F172A),
                        disabledBackgroundColor: colors.surfaceContainerHighest,
                        disabledForegroundColor: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CameraErrorPanel extends StatelessWidget {
  const _CameraErrorPanel({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF111827),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.no_photography_outlined,
                color: Colors.white70,
                size: 44,
              ),
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
