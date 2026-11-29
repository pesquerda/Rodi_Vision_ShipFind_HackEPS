import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/inspection_analysis.dart';
import '../services/inspection_backend_client.dart';
import '../services/inspection_storage.dart';
import 'inspection_capture_screen.dart';
import 'inspection_report_screen.dart';

class InspectionOverviewScreen extends StatefulWidget {
  const InspectionOverviewScreen({
    super.key,
    required this.plate,
    required this.inspectionId,
  });

  final String plate;
  final String inspectionId;

  @override
  State<InspectionOverviewScreen> createState() =>
      _InspectionOverviewScreenState();
}

class _InspectionOverviewScreenState extends State<InspectionOverviewScreen> {
  static const _wheelIds = [
    'wheel_front_left',
    'wheel_front_right',
    'wheel_rear_left',
    'wheel_rear_right',
  ];
  static const _wheelPhotoCategories = ['perfil', 'dibujo'];
  static const _wheelLabels = {
    'wheel_front_left': 'Delantera izquierda',
    'wheel_front_right': 'Delantera derecha',
    'wheel_rear_left': 'Trasera izquierda',
    'wheel_rear_right': 'Trasera derecha',
  };

  final Map<String, String> _savedCaptures = {};
  final InspectionBackendClient _backendClient = InspectionBackendClient();
  bool _isUploading = false;
  bool _isUploadingWheelPhotos = false;
  bool _isLoadingMock = false;
  bool _isCheckingBackend = false;
  bool _isBackendConnected = false;
  bool _waitingForAnalysis = false;
  bool _waitingForWheelAnalysis = false;
  int _currentWheelUpload = 0;
  String _currentWheelStage = 'perfil';
  double _uploadProgress = 0;
  String? _backendConnectionError;

  String get plate => widget.plate;

  @override
  void initState() {
    super.initState();
    unawaited(_checkBackendConnection());
  }

  @override
  void dispose() {
    _backendClient.close();
    super.dispose();
  }

  Future<void> _checkBackendConnection() async {
    if (_isCheckingBackend || _isUploading) return;
    setState(() {
      _isCheckingBackend = true;
      _backendConnectionError = null;
    });
    try {
      await _backendClient.checkHealth();
      if (!mounted) return;
      setState(() {
        _isBackendConnected = true;
        _isCheckingBackend = false;
      });
    } on InspectionBackendException catch (error) {
      if (!mounted) return;
      setState(() {
        _isBackendConnected = false;
        _isCheckingBackend = false;
        _backendConnectionError = error.message;
      });
    }
  }

  Future<void> _openCapture({
    required String title,
    required IconData icon,
    required String description,
    required String fileName,
    required bool isVideo,
  }) async {
    final savedPaths = await Navigator.of(context).push<Map<String, String>>(
      MaterialPageRoute<Map<String, String>>(
        builder: (_) => InspectionCaptureScreen(
          plate: plate,
          inspectionId: widget.inspectionId,
          fileName: fileName,
          isVideo: isVideo,
          title: title,
          icon: icon,
          description: description,
          initiallySavedCaptures: isVideo
              ? const {}
              : _existingWheelCaptures(fileName),
        ),
      ),
    );
    if (!mounted || savedPaths == null || savedPaths.isEmpty) return;

    setState(() => _savedCaptures.addAll(savedPaths));
    final savedCount = isVideo ? 1 : _wheelCaptureCount(fileName);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isVideo
              ? '$title guardado en este dispositivo.'
              : '$savedCount fotos de $title guardadas.',
        ),
      ),
    );
  }

  Future<void> _startAutomaticReview() async {
    final allWheelPhotosSaved = _wheelIds.every(_isWheelSaved);
    final videoPath = _savedCaptures['vehicle_360'];
    if (!allWheelPhotosSaved || videoPath == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Añade al menos una foto de perfil y una de dibujo para cada rueda, además del vídeo 360°.',
          ),
        ),
      );
      return;
    }

    setState(() {
      _isUploading = true;
      _isUploadingWheelPhotos = true;
      _uploadProgress = 0;
      _waitingForAnalysis = false;
      _waitingForWheelAnalysis = false;
      _currentWheelStage = 'perfil';
    });
    try {
      final tireAnalyses = <TireAnalysis>[];
      final treadAnalyses = <TireDepthAnalysis>[];
      for (var index = 0; index < _wheelIds.length; index++) {
        final wheelId = _wheelIds[index];
        final profilePhotos = _wheelPhotos(wheelId, 'perfil');
        final drawingPhotos = _wheelPhotos(wheelId, 'dibujo');
        setState(() {
          _currentWheelUpload = index + 1;
          _currentWheelStage = 'perfil';
          _uploadProgress = 0;
          _waitingForWheelAnalysis = false;
        });
        final wheelResults = await _backendClient.analyzeTirePhotos(
          profilePhotos,
          joinPhotos: true,
          onUploadProgress: (sentBytes, totalBytes) {
            if (!mounted || totalBytes <= 0) return;
            final progress = (sentBytes / totalBytes)
                .clamp(0.0, 1.0)
                .toDouble();
            if (progress < 1 && progress - _uploadProgress < 0.01) return;
            setState(() {
              _uploadProgress = progress;
              _waitingForWheelAnalysis = sentBytes >= totalBytes;
            });
          },
        );
        tireAnalyses.addAll(
          wheelResults.map(
            (tire) => tire.copyWith(position: _wheelLabels[wheelId]),
          ),
        );
        setState(() {
          _currentWheelStage = 'dibujo';
          _uploadProgress = 0;
          _waitingForWheelAnalysis = false;
        });
        final treadResult = await _backendClient.analyzeTreadPhotos(
          drawingPhotos,
          onUploadProgress: (sentBytes, totalBytes) {
            if (!mounted || totalBytes <= 0) return;
            final progress = (sentBytes / totalBytes)
                .clamp(0.0, 1.0)
                .toDouble();
            if (progress < 1 && progress - _uploadProgress < 0.01) return;
            setState(() {
              _uploadProgress = progress;
              _waitingForWheelAnalysis = sentBytes >= totalBytes;
            });
          },
        );
        treadAnalyses.add(
          treadResult.copyWith(position: _wheelLabels[wheelId]),
        );
      }

      setState(() {
        _isUploadingWheelPhotos = false;
        _uploadProgress = 0;
        _waitingForWheelAnalysis = false;
      });
      final vehicleAnalysis = await _backendClient.analyzeVideo(
        videoPath,
        onUploadProgress: (sentBytes, totalBytes) {
          if (!mounted || totalBytes <= 0) return;
          final progress = (sentBytes / totalBytes).clamp(0.0, 1.0).toDouble();
          if (progress < 1 && progress - _uploadProgress < 0.01) return;
          setState(() {
            _uploadProgress = progress;
            _waitingForAnalysis = sentBytes >= totalBytes;
          });
        },
      );
      if (!mounted) return;
      final analysis = vehicleAnalysis.copyWith(
        tires: tireAnalyses,
        treadAnalyses: treadAnalyses,
      );
      try {
        await InspectionStorage.deleteWheelCaptures(
          plate: plate,
          inspectionId: widget.inspectionId,
        );
      } on FileSystemException catch (error, stackTrace) {
        debugPrint(
          'Could not remove uploaded tire photos: $error\n$stackTrace',
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Análisis completado, pero no se pudieron borrar algunas fotos locales.',
              ),
            ),
          );
        }
      }
      if (!mounted) return;
      await Navigator.of(context).pushReplacement<void, InspectionAnalysis>(
        MaterialPageRoute<void>(
          builder: (_) => InspectionReportScreen(
            plate: plate,
            inspectionId: widget.inspectionId,
            analysis: analysis,
          ),
        ),
        result: analysis,
      );
    } on InspectionBackendException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } on FileSystemException catch (error, stackTrace) {
      debugPrint('Could not read inspection video: $error\n$stackTrace');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo leer el vídeo de inspección.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Widget _backendConnectionIndicator(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = _isCheckingBackend
        ? colors.primary
        : _isBackendConnected
        ? Colors.green.shade700
        : colors.error;
    final label = _isCheckingBackend
        ? 'Comprobando conexión con el portátil…'
        : _isBackendConnected
        ? 'Conectado al portátil'
        : 'Sin conexión con el portátil';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(
            _isCheckingBackend
                ? Icons.sync
                : _isBackendConnected
                ? Icons.cloud_done_outlined
                : Icons.cloud_off_outlined,
            color: color,
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (_backendConnectionError != null)
                  Text(
                    _backendConnectionError!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Comprobar conexión',
            onPressed: _isCheckingBackend || _isUploading
                ? null
                : () => unawaited(_checkBackendConnection()),
            icon: _isCheckingBackend
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Future<void> _loadMock(String name) async {
    setState(() => _isLoadingMock = true);
    InspectionAnalysis analysis;
    try {
      analysis = await _backendClient.getMock(name);
    } on InspectionBackendException catch (error) {
      if (!mounted) return;
      setState(() => _isLoadingMock = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
      return;
    }
    if (!mounted) return;
    setState(() => _isLoadingMock = false);
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => InspectionReportScreen(
          plate: widget.plate,
          inspectionId: widget.inspectionId,
          analysis: analysis,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final completeWheels = _wheelIds.where(_isWheelSaved).length;
    final videoSaved = _savedCaptures.containsKey('vehicle_360');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Revisión de entrada'),
        actions: [
          if (_isLoadingMock)
            const Padding(
              padding: EdgeInsets.all(16),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            PopupMenuButton<String>(
              enabled: !_isUploading,
              tooltip: 'Cargar informe de prueba',
              icon: const Icon(Icons.science_outlined),
              onSelected: _loadMock,
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: 'jordi',
                  child: Text('Informe de prueba · Jordi'),
                ),
                PopupMenuItem(
                  value: 'sergi',
                  child: Text('Informe de prueba · Sergi'),
                ),
              ],
            ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Vehículo · $plate',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                'Selecciona una rueda o inicia la revisión 360°.',
                style: TextStyle(
                  color: colors.onSurface.withValues(alpha: 0.7),
                ),
              ),
              const SizedBox(height: 12),
              _backendConnectionIndicator(context),
              const SizedBox(height: 8),
              Expanded(
                child: AbsorbPointer(
                  absorbing: _isUploading,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      const wheelSize = 68.0;
                      const wheelControlWidth = 104.0;
                      final carWidth = constraints.maxWidth;
                      final carHeight = constraints.maxHeight * 0.94;
                      final imageWidth = math.min(carWidth, carHeight * 0.57);
                      final visibleCarWidth = imageWidth * 0.46 * 1.3;
                      final wheelCenterOffset =
                          visibleCarWidth / 2 + wheelSize / 2;
                      final wheelLeft =
                          constraints.maxWidth / 2 -
                          wheelCenterOffset -
                          wheelControlWidth / 2;
                      final topWheelY = constraints.maxHeight * 0.21;
                      final bottomWheelY = constraints.maxHeight * 0.66;

                      return Stack(
                        alignment: Alignment.center,
                        children: [
                          _CarIllustration(
                            width: carWidth,
                            height: carHeight,
                            is360Saved: _savedCaptures['vehicle_360'] != null,
                            on360Tap: () => _openCapture(
                              title: 'Vídeo 360°',
                              icon: Icons.threesixty,
                              description:
                                  'Graba una vuelta completa del vehículo. Se enviará al backend para analizar la carrocería.',
                              fileName: 'vehicle_360',
                              isVideo: true,
                            ),
                          ),
                          Positioned(
                            left: wheelLeft,
                            top: topWheelY,
                            child: _WheelButton(
                              size: wheelSize,
                              label: 'Delantera\nizquierda',
                              isSaved: _isWheelSaved('wheel_front_left'),
                              captureCount: _wheelCaptureCount(
                                'wheel_front_left',
                              ),
                              onTap: () => _openCapture(
                                title: 'Rueda delantera izquierda',
                                icon: Icons.camera_alt_outlined,
                                description:
                                    'Añade todas las fotos de perfil y dibujo que necesites. Se conservarán como anexo del informe.',
                                fileName: 'wheel_front_left',
                                isVideo: false,
                              ),
                            ),
                          ),
                          Positioned(
                            right: wheelLeft,
                            top: topWheelY,
                            child: _WheelButton(
                              size: wheelSize,
                              label: 'Delantera\nderecha',
                              isSaved: _isWheelSaved('wheel_front_right'),
                              captureCount: _wheelCaptureCount(
                                'wheel_front_right',
                              ),
                              onTap: () => _openCapture(
                                title: 'Rueda delantera derecha',
                                icon: Icons.camera_alt_outlined,
                                description:
                                    'Añade todas las fotos de perfil y dibujo que necesites. Se conservarán como anexo del informe.',
                                fileName: 'wheel_front_right',
                                isVideo: false,
                              ),
                            ),
                          ),
                          Positioned(
                            left: wheelLeft,
                            top: bottomWheelY,
                            child: _WheelButton(
                              size: wheelSize,
                              label: 'Trasera\nizquierda',
                              isSaved: _isWheelSaved('wheel_rear_left'),
                              captureCount: _wheelCaptureCount(
                                'wheel_rear_left',
                              ),
                              onTap: () => _openCapture(
                                title: 'Rueda trasera izquierda',
                                icon: Icons.camera_alt_outlined,
                                description:
                                    'Añade todas las fotos de perfil y dibujo que necesites. Se conservarán como anexo del informe.',
                                fileName: 'wheel_rear_left',
                                isVideo: false,
                              ),
                            ),
                          ),
                          Positioned(
                            right: wheelLeft,
                            top: bottomWheelY,
                            child: _WheelButton(
                              size: wheelSize,
                              label: 'Trasera\nderecha',
                              isSaved: _isWheelSaved('wheel_rear_right'),
                              captureCount: _wheelCaptureCount(
                                'wheel_rear_right',
                              ),
                              onTap: () => _openCapture(
                                title: 'Rueda trasera derecha',
                                icon: Icons.camera_alt_outlined,
                                description:
                                    'Añade todas las fotos de perfil y dibujo que necesites. Se conservarán como anexo del informe.',
                                fileName: 'wheel_rear_right',
                                isVideo: false,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
              Center(
                child: Text(
                  '${_savedCaptures.length} fotos y vídeos · $completeWheels/4 ruedas completas · vídeo 360° ${videoSaved ? 'guardado' : 'pendiente'}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurface.withValues(alpha: 0.6),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              if (_isUploading) ...[
                LinearProgressIndicator(
                  value: _waitingForAnalysis || _waitingForWheelAnalysis
                      ? null
                      : _uploadProgress,
                ),
                const SizedBox(height: 6),
                Text(
                  _isUploadingWheelPhotos
                      ? _waitingForWheelAnalysis
                            ? _currentWheelStage == 'dibujo'
                                  ? 'Midiendo dibujo · rueda $_currentWheelUpload/4…'
                                  : 'Leyendo flanco · rueda $_currentWheelUpload/4…'
                            : _currentWheelStage == 'dibujo'
                            ? 'Enviando fotos del dibujo · ${(_uploadProgress * 100).round()}%'
                            : 'Enviando fotos del flanco · ${(_uploadProgress * 100).round()}%'
                      : _waitingForAnalysis
                      ? 'Vídeo enviado. Esperando el análisis del servidor…'
                      : 'Enviando vídeo · ${(_uploadProgress * 100).round()}%',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
              ],
              Text(
                'Se enviarán el vídeo 360° y las fotos de cada rueda para su análisis. Las fotos de ruedas se borrarán del móvil al completar la revisión.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colors.onSurface.withValues(alpha: 0.6),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _isUploading ? null : _startAutomaticReview,
                  icon: _isUploading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.play_circle_outline),
                  label: Text(
                    _isUploading
                        ? _isUploadingWheelPhotos
                              ? _waitingForWheelAnalysis
                                    ? _currentWheelStage == 'dibujo'
                                          ? 'Midiendo dibujo…'
                                          : 'Leyendo flanco…'
                                    : _currentWheelStage == 'dibujo'
                                    ? 'Enviando fotos del dibujo…'
                                    : 'Enviando fotos del flanco…'
                              : _waitingForAnalysis
                              ? 'Analizando vídeo…'
                              : 'Enviando vídeo…'
                        : 'Iniciar revisión automática',
                  ),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _isWheelSaved(String wheelId) => _wheelPhotoCategories.every(
    (category) => _hasWheelPhoto(wheelId, category),
  );

  bool _hasWheelPhoto(String wheelId, String category) {
    final prefix = '${wheelId}_$category';
    return _savedCaptures.keys.any(
      (name) => name == prefix || name.startsWith('${prefix}_'),
    );
  }

  int _wheelCaptureCount(String wheelId) => _savedCaptures.keys
      .where((name) => name.startsWith('${wheelId}_'))
      .length;

  List<String> _wheelPhotos(String wheelId, String category) {
    final prefix = '${wheelId}_$category';
    return _savedCaptures.entries
        .where(
          (entry) => entry.key == prefix || entry.key.startsWith('${prefix}_'),
        )
        .map((entry) => entry.value)
        .toList(growable: false);
  }

  Map<String, String> _existingWheelCaptures(String wheelId) =>
      Map<String, String>.fromEntries(
        _savedCaptures.entries.where(
          (entry) => entry.key.startsWith('${wheelId}_'),
        ),
      );
}

class _CarIllustration extends StatelessWidget {
  const _CarIllustration({
    required this.width,
    required this.height,
    required this.is360Saved,
    required this.on360Tap,
  });

  final double width;
  final double height;
  final bool is360Saved;
  final VoidCallback on360Tap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        alignment: Alignment.center,
        children: [
          RotatedBox(
            quarterTurns: 2,
            child: Transform.scale(
              scaleX: 1.3,
              scaleY: 1.3,
              child: Image.asset(
                'lib/vectors/pngtree-white-car-top-view-vector-png-image_6681668.png',
                width: width,
                height: height,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
                semanticLabel:
                    'Coche visto desde arriba, orientado hacia delante',
              ),
            ),
          ),
          FilledButton(
            onPressed: on360Tap,
            style: FilledButton.styleFrom(
              shape: const CircleBorder(),
              padding: const EdgeInsets.all(12),
              backgroundColor: const Color(0xFFFFB800),
              foregroundColor: const Color(0xFF0F172A),
              elevation: 5,
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.threesixty, size: 36),
                if (is360Saved)
                  const Positioned(
                    top: -8,
                    right: -9,
                    child: Icon(
                      Icons.check_circle,
                      color: Colors.green,
                      size: 18,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WheelButton extends StatelessWidget {
  const _WheelButton({
    required this.size,
    required this.label,
    required this.isSaved,
    required this.captureCount,
    required this.onTap,
  });

  final double size;
  final String label;
  final bool isSaved;
  final int captureCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return SizedBox(
      width: 104,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.primary,
                  border: Border.all(color: const Color(0xFFFFB800), width: 4),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFFFB800).withValues(alpha: 0.28),
                      blurRadius: 14,
                    ),
                  ],
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    Icon(Icons.tire_repair, color: colors.onPrimary, size: 34),
                    if (isSaved)
                      const Positioned(
                        top: -10,
                        right: -10,
                        child: Icon(
                          Icons.check_circle,
                          color: Colors.green,
                          size: 18,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            captureCount > 0 && !isSaved
                ? '$label\n$captureCount fotos'
                : label,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w700,
              height: 1.15,
            ),
          ),
        ],
      ),
    );
  }
}
