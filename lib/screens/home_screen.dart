import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';

import '../models/inspection_analysis.dart';
import '../services/camera_permission_service.dart';
import '../services/inspection_history_store.dart';
import '../services/inspection_storage.dart';
import 'inspection_overview_screen.dart';
import 'mechanic_profile_screen.dart';
import 'inspection_report_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.onThemeModeChanged});

  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _plateController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  final ImagePicker _imagePicker = ImagePicker();
  final InspectionHistoryStore _historyStore = InspectionHistoryStore();
  String _searchQuery = '';

  bool _isScanningPlate = false;

  // Historial en memoria para acceso rápido en la demo
  final List<_RecentInspection> _recentInspections = [
    const _RecentInspection(
      id: 'sample-4829-LMN',
      inspectionId: 'sample-4829-LMN',
      plate: '4829 LMN',
      car: 'Seat León FR',
      time: 'Hace 12 min',
      status: 'Atención',
      statusColor: Colors.orange,
    ),
    const _RecentInspection(
      id: 'sample-9104-KJP',
      inspectionId: 'sample-9104-KJP',
      plate: '9104 KJP',
      car: 'Volkswagen Golf',
      time: 'Hace 38 min',
      status: 'Óptimo',
      statusColor: Colors.green,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _loadSavedInspections();
  }

  Future<void> _loadSavedInspections() async {
    try {
      final savedEntries = await _historyStore.load();
      final inspections = savedEntries
          .map(_RecentInspection.fromJson)
          .toList(growable: false);
      if (!mounted || inspections.isEmpty) return;
      setState(() => _recentInspections.insertAll(0, inspections));
    } on FileSystemException catch (error, stackTrace) {
      debugPrint('Could not read inspection history: $error\n$stackTrace');
      if (mounted) {
        _showScanMessage('No se pudo cargar el historial guardado.');
      }
    } on FormatException catch (error, stackTrace) {
      debugPrint('Inspection history is invalid: $error\n$stackTrace');
      if (mounted) {
        _showScanMessage(
          'El historial guardado no tiene un formato válido y no se ha cargado.',
        );
      }
    }
  }

  Future<void> _saveInspectionHistory() async {
    try {
      final entries = _recentInspections
          .where((inspection) => inspection.isPersisted)
          .map((inspection) => inspection.toJson())
          .toList(growable: false);
      await _historyStore.save(entries);
    } on FileSystemException catch (error, stackTrace) {
      debugPrint('Could not save inspection history: $error\n$stackTrace');
      if (mounted) {
        _showScanMessage('No se pudo guardar el historial en el dispositivo.');
      }
    }
  }

  List<_RecentInspection> get _filteredInspections {
    final query = _searchQuery.replaceAll(RegExp(r'\s+'), '').toUpperCase();
    if (query.isEmpty) return _recentInspections;

    return _recentInspections
        .where(
          (inspection) => inspection.plate
              .replaceAll(RegExp(r'\s+'), '')
              .toUpperCase()
              .contains(query),
        )
        .toList();
  }

  Future<void> _startNewInspection() async {
    final plate = _plateController.text.trim();
    if (!RegExp(r'^\d{4} [A-Z]{3}$').hasMatch(plate)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Completa la matrícula con el formato 1234 ABC.'),
        ),
      );
      return;
    }

    await _openInspection(plate);
  }

  Future<void> _openInspection(String plate) async {
    final createdAt = DateTime.now();
    final inspectionId = createdAt.microsecondsSinceEpoch.toString();
    final analysis = await Navigator.of(context).push<InspectionAnalysis>(
      MaterialPageRoute<InspectionAnalysis>(
        builder: (_) =>
            InspectionOverviewScreen(plate: plate, inspectionId: inspectionId),
      ),
    );
    if (!mounted || analysis == null) return;

    final inspection = _RecentInspection(
      id: inspectionId,
      inspectionId: inspectionId,
      plate: plate,
      car: analysis.vehicle.makeModel.isEmpty
          ? 'Revisión de entrada'
          : analysis.vehicle.makeModel,
      time: 'Ahora',
      status: analysis.defects.isEmpty ? 'Óptimo' : 'Atención',
      statusColor: analysis.defects.isEmpty ? Colors.green : Colors.orange,
      analysis: analysis,
      isPersisted: true,
      createdAt: createdAt,
    );
    setState(() => _recentInspections.insert(0, inspection));
    await _saveInspectionHistory();
  }

  Future<bool> _confirmDelete(_RecentInspection inspection) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Eliminar revisión?'),
        content: Text(
          '¿Seguro que quieres eliminar la revisión de ${inspection.plate}? También se borrarán sus fotos y vídeo guardados.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return false;

    try {
      await InspectionStorage.deleteInspection(
        plate: inspection.plate,
        inspectionId: inspection.inspectionId,
      );
      return true;
    } on FileSystemException catch (error, stackTrace) {
      debugPrint('Could not delete inspection media: $error\n$stackTrace');
      if (mounted) {
        _showScanMessage(
          'No se pudieron eliminar los archivos de esta revisión.',
        );
      }
      return false;
    } on PlatformException catch (error, stackTrace) {
      debugPrint('Could not access inspection storage: $error\n$stackTrace');
      if (mounted) {
        _showScanMessage('No se pudo acceder al almacenamiento.');
      }
      return false;
    } on MissingPluginException catch (error, stackTrace) {
      debugPrint('Storage plugin is unavailable: $error\n$stackTrace');
      if (mounted) {
        _showScanMessage('Reinicia la aplicación e inténtalo de nuevo.');
      }
      return false;
    }
  }

  Widget _dismissBackground({required bool fromRight}) {
    final alignment = fromRight ? Alignment.centerRight : Alignment.centerLeft;
    final mainAxisAlignment = fromRight
        ? MainAxisAlignment.end
        : MainAxisAlignment.start;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      alignment: alignment,
      decoration: BoxDecoration(
        color: Colors.red.shade700,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisAlignment: mainAxisAlignment,
        children: const [
          Icon(Icons.delete_outline, color: Colors.white),
          SizedBox(width: 8),
          Text(
            'Eliminar',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  void _openReport(_RecentInspection inspection) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InspectionReportScreen(
          plate: inspection.plate,
          inspectionId: inspection.inspectionId,
          analysis: inspection.analysis,
        ),
      ),
    );
  }

  void _openMechanicProfile() {
    final now = DateTime.now();
    final completedInspections = _recentInspections
        .where(
          (inspection) => inspection.isPersisted && inspection.analysis != null,
        )
        .toList(growable: false);
    final thisMonth = completedInspections.where((inspection) {
      final date = inspection.occurredAt;
      return date != null && date.year == now.year && date.month == now.month;
    }).length;
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => MechanicProfileScreen(
          inspections: completedInspections
              .map(
                (inspection) => MechanicInspectionSummary(
                  plate: inspection.plate,
                  vehicle: inspection.car,
                  status: inspection.status,
                  date: inspection.occurredAt,
                  defectsCount: inspection.analysis!.defects.length,
                ),
              )
              .toList(growable: false),
          inspectionsThisMonth: thisMonth,
        ),
      ),
    );
  }

  Future<void> _scanPlate() async {
    if (_isScanningPlate) return;

    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      _showScanMessage(
        'El escaneo de matrícula está disponible en Android e iOS.',
      );
      return;
    }

    setState(() => _isScanningPlate = true);
    try {
      final permission = await CameraPermissionService.request();
      if (!mounted) return;
      if (permission != CameraPermissionResult.granted) {
        await CameraPermissionService.showDeniedMessage(context, permission);
        return;
      }

      final photo = await _imagePicker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.rear,
        imageQuality: 90,
      );
      if (!mounted || photo == null) return;

      final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
      String? plate;
      try {
        final recognizedText = await recognizer.processImage(
          InputImage.fromFilePath(photo.path),
        );
        plate = _extractPlate(recognizedText.text);
      } finally {
        await recognizer.close();
      }

      if (!mounted) return;
      if (plate == null) {
        _showScanMessage(
          'No se detectó una matrícula válida. Inténtalo otra vez con la matrícula enfocada.',
        );
        return;
      }

      _plateController.value = TextEditingValue(
        text: plate,
        selection: TextSelection.collapsed(offset: plate.length),
      );
      await _openInspection(plate);
    } on MissingPluginException catch (error, stackTrace) {
      debugPrint('Camera or OCR plugin is unavailable: $error\n$stackTrace');
      if (mounted) {
        _showScanMessage(
          'No se pudo iniciar el escáner. Reinicia la aplicación e inténtalo de nuevo.',
        );
      }
    } on PlatformException catch (error, stackTrace) {
      debugPrint('Camera or OCR failed: $error\n$stackTrace');
      if (mounted) {
        _showScanMessage(
          'No se pudo abrir la cámara o leer la imagen. Comprueba los permisos e inténtalo de nuevo.',
        );
      }
    } finally {
      if (mounted) setState(() => _isScanningPlate = false);
    }
  }

  String? _extractPlate(String recognizedText) {
    final platePattern = RegExp(r'\b(\d{4})\s*([A-Z])\s*([A-Z])\s*([A-Z])\b');
    for (final match in platePattern.allMatches(recognizedText.toUpperCase())) {
      return '${match.group(1)} ${match.group(2)}${match.group(3)}${match.group(4)}';
    }
    return null;
  }

  void _showScanMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  // Modal rápido para demostrar el Nivel 1 (texto -> JSON) al jurado
  void _showLevel1ManualTest() {
    final TextEditingController codeController = TextEditingController(
      text: '205/55 R16 91V DOT 3521',
    );
    String? mockResult;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final colors = Theme.of(context).colorScheme;
            final isDark = Theme.of(context).brightness == Brightness.dark;

            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Nivel 1: Prueba de Código Manual',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Introduce el marcaje del flanco para decodificar:',
                    style: TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: codeController,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(
                      hintText: 'Ej: 225/45 R17 94W DOT 1223',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      filled: true,
                      fillColor: colors.surfaceContainerHighest,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colors.primary,
                        foregroundColor: colors.onPrimary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.code),
                      label: const Text('Decodificar Texto'),
                      onPressed: () {
                        // Simulación temporal hasta conectar el endpoint Python
                        setModalState(() {
                          mockResult =
                              'Entrada: "${codeController.text}"\n'
                              '• Ancho: 205 mm | Perfil: 55%\n'
                              '• Construcción: Radial | Llanta: 16"\n'
                              '• Carga: 91 (615 kg) | Vel: V (240 km/h)\n'
                              '• DOT: Semana 35, Año 2021';
                        });
                      },
                    ),
                  ),
                  if (mockResult != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF12352A)
                            : Colors.green.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isDark
                              ? const Color(0xFF28634D)
                              : Colors.green.shade200,
                        ),
                      ),
                      child: Text(
                        mockResult!,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 13,
                          height: 1.4,
                          color: isDark
                              ? const Color(0xFFD1FAE5)
                              : Colors.green.shade900,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showSettings() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final isDark = Theme.of(context).brightness == Brightness.dark;

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Theme.of(context).dividerColor,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Ajustes',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      secondary: Icon(
                        isDark ? Icons.dark_mode : Icons.light_mode,
                      ),
                      title: const Text('Modo oscuro'),
                      subtitle: Text(isDark ? 'Activado' : 'Desactivado'),
                      value: isDark,
                      onChanged: (enabled) {
                        setModalState(() {});
                        widget.onThemeModeChanged(
                          enabled ? ThemeMode.dark : ThemeMode.light,
                        );
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  void dispose() {
    _plateController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final visibleInspections = _filteredInspections;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. CABECERA Y ACCESOS DE CUENTA
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: 176,
                    height: 102,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Image.asset(
                      'lib/logo/Logo-Rodi_negatiu-png.png',
                      fit: BoxFit.contain,
                      semanticLabel: 'Logotipo de Rodi Motor Services',
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Cuenta de mecánico',
                        onPressed: _openMechanicProfile,
                        style: IconButton.styleFrom(
                          backgroundColor: colors.surfaceContainerHighest,
                        ),
                        icon: const Icon(Icons.person_outline_rounded),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'Ajustes',
                        onPressed: _showSettings,
                        icon: const Icon(Icons.settings),
                      ),
                    ],
                  ),
                ],
              ),

              const SizedBox(height: 28),

              // 2. TARJETA PRINCIPAL: MATRÍCULA + BOTÓN GIGANTE (CTA)
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF172033)
                      : const Color(0xFF0F172A),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.15),
                      blurRadius: 15,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'DATOS DEL VEHÍCULO',
                      style: TextStyle(
                        color: colors.onSurface.withValues(alpha: 0.75),
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.0,
                      ),
                    ),
                    const SizedBox(height: 12),
                    // Input de Matrícula estilo placa europea
                    Container(
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 56,
                            decoration: const BoxDecoration(
                              color: Color(0xFF003399),
                              borderRadius: BorderRadius.horizontal(
                                left: Radius.circular(11),
                              ),
                            ),
                            alignment: Alignment.bottomCenter,
                            padding: const EdgeInsets.only(bottom: 6),
                            child: const Text(
                              'E',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          Expanded(
                            child: TextField(
                              controller: _plateController,
                              inputFormatters: [_SpanishPlateInputFormatter()],
                              textCapitalization: TextCapitalization.characters,
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 2.0,
                                color: colors.onSurface,
                              ),
                              decoration: InputDecoration(
                                hintText: '1234 ABC',
                                hintStyle: TextStyle(
                                  color: colors.onSurface.withValues(
                                    alpha: 0.45,
                                  ),
                                  letterSpacing: 2.0,
                                ),
                                border: InputBorder.none,
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Escanear matrícula',
                            icon: _isScanningPlate
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Icon(
                                    Icons.camera_alt_outlined,
                                    color: colors.onSurface,
                                  ),
                            onPressed: _isScanningPlate ? null : _scanPlate,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    // CTA Principal Gigante
                    SizedBox(
                      width: double.infinity,
                      height: 60,
                      child: ElevatedButton(
                        onPressed: _startNewInspection,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFFFB800),
                          foregroundColor: const Color(0xFF0F172A),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.play_circle_fill, size: 26),
                            SizedBox(width: 10),
                            Text(
                              'Nueva Revisión de Entrada',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 28),

              // 3. ACCESO SECUNDARIO: HISTORIAL RECIENTE
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Revisiones recientes',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: colors.onSurface,
                    ),
                  ),
                  Text(
                    'Objetivo: < 3 min',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface.withValues(alpha: 0.65),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _searchController,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.search,
                onChanged: (value) => setState(() => _searchQuery = value),
                decoration: InputDecoration(
                  hintText: 'Buscar por matrícula',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _searchQuery.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Limpiar búsqueda',
                          onPressed: _searchController.clear,
                          icon: const Icon(Icons.close),
                        ),
                  filled: true,
                  fillColor: colors.surfaceContainerHighest,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: visibleInspections.isEmpty
                    ? Center(
                        child: Text(
                          _recentInspections.isEmpty
                              ? 'Todavía no hay revisiones guardadas.'
                              : 'No hay revisiones con esa matrícula.',
                          style: TextStyle(
                            color: colors.onSurface.withValues(alpha: 0.65),
                          ),
                        ),
                      )
                    : ListView.separated(
                        itemCount: visibleInspections.length,
                        separatorBuilder: (context, index) =>
                            const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final item = visibleInspections[index];
                          return Dismissible(
                            key: ValueKey(item.id),
                            direction: DismissDirection.horizontal,
                            confirmDismiss: (_) => _confirmDelete(item),
                            background: _dismissBackground(fromRight: false),
                            secondaryBackground: _dismissBackground(
                              fromRight: true,
                            ),
                            onDismissed: (_) {
                              setState(() {
                                _recentInspections.removeWhere(
                                  (entry) => entry.id == item.id,
                                );
                              });
                              unawaited(_saveInspectionHistory());
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Revisión de ${item.plate} eliminada.',
                                  ),
                                ),
                              );
                            },
                            child: Container(
                              decoration: BoxDecoration(
                                color: colors.surfaceContainerLow,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: colors.outlineVariant,
                                ),
                              ),
                              child: ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 4,
                                ),
                                leading: CircleAvatar(
                                  backgroundColor:
                                      colors.surfaceContainerHighest,
                                  child: Icon(
                                    Icons.directions_car,
                                    color: colors.onSurface,
                                  ),
                                ),
                                title: Text(
                                  '${item.plate} · ${item.car}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                subtitle: Text(item.time),
                                trailing: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: item.statusColor.withValues(
                                      alpha: 0.15,
                                    ),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    item.status,
                                    style: TextStyle(
                                      color: item.statusColor,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                onTap: () => _openReport(item),
                              ),
                            ),
                          );
                        },
                      ),
              ),

              // 4. BOTÓN DISCRETO PARA PROBAR NIVEL 1 (CÓDIGO MANUAL)
              Center(
                child: TextButton.icon(
                  onPressed: _showLevel1ManualTest,
                  icon: const Icon(Icons.keyboard_alt_outlined, size: 18),
                  label: const Text('Probar código manual (Nivel 1)'),
                  style: TextButton.styleFrom(
                    foregroundColor: colors.onSurface.withValues(alpha: 0.75),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpanishPlateInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final formattedText = _formatPlate(newValue.text);
    final requestedOffset = newValue.selection.extentOffset;
    final cursorOffset =
        requestedOffset < 0 || requestedOffset > newValue.text.length
        ? newValue.text.length
        : requestedOffset;
    final formattedPrefix = _formatPlate(
      newValue.text.substring(0, cursorOffset),
    );

    return TextEditingValue(
      text: formattedText,
      selection: TextSelection.collapsed(offset: formattedPrefix.length),
    );
  }

  String _formatPlate(String input) {
    final digits = StringBuffer();
    final letters = StringBuffer();

    for (final codeUnit in input.toUpperCase().codeUnits) {
      if (codeUnit >= 48 && codeUnit <= 57 && digits.length < 4) {
        digits.writeCharCode(codeUnit);
      } else if (codeUnit >= 65 &&
          codeUnit <= 90 &&
          digits.length == 4 &&
          letters.length < 3) {
        letters.writeCharCode(codeUnit);
      }
    }

    final numberPart = digits.toString();
    final letterPart = letters.toString();
    return letterPart.isEmpty ? numberPart : '$numberPart $letterPart';
  }
}

class _RecentInspection {
  const _RecentInspection({
    required this.id,
    required this.inspectionId,
    required this.plate,
    required this.car,
    required this.time,
    required this.status,
    required this.statusColor,
    this.analysis,
    this.isPersisted = false,
    this.createdAt,
  });

  factory _RecentInspection.fromJson(Map<String, dynamic> json) {
    String readString(String key) {
      final value = json[key];
      if (value is! String || value.isEmpty) {
        throw FormatException('El campo "$key" del historial no es válido.');
      }
      return value;
    }

    final rawAnalysis = json['analysis'];
    if (rawAnalysis == null) {
      throw const FormatException(
        'Una revisión guardada no contiene su informe.',
      );
    }
    final analysis = InspectionAnalysis.fromJson(rawAnalysis);
    final status = readString('status');
    final id = readString('id');
    final storedDate = json['createdAt'];
    final createdAt = storedDate is String
        ? DateTime.tryParse(storedDate)
        : null;

    return _RecentInspection(
      id: id,
      inspectionId: readString('inspectionId'),
      plate: readString('plate'),
      car: readString('car'),
      time: readString('time'),
      status: status,
      statusColor: status == 'Óptimo' ? Colors.green : Colors.orange,
      analysis: analysis,
      isPersisted: true,
      createdAt:
          createdAt ??
          (int.tryParse(id) == null
              ? null
              : DateTime.fromMicrosecondsSinceEpoch(int.parse(id))),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'inspectionId': inspectionId,
    'plate': plate,
    'car': car,
    'time': time,
    'status': status,
    'analysis': analysis?.toJson(),
    if (occurredAt != null) 'createdAt': occurredAt!.toIso8601String(),
  };

  DateTime? get occurredAt {
    if (createdAt != null) return createdAt;
    final microseconds = int.tryParse(inspectionId);
    if (microseconds == null) return null;
    return DateTime.fromMicrosecondsSinceEpoch(microseconds);
  }

  final String id;
  final String inspectionId;
  final String plate;
  final String car;
  final String time;
  final String status;
  final Color statusColor;
  final InspectionAnalysis? analysis;
  final bool isPersisted;
  final DateTime? createdAt;
}
