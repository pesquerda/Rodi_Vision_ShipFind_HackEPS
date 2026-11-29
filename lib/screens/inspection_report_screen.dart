import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';
import 'package:video_player/video_player.dart';

import '../models/inspection_analysis.dart';
import '../services/inspection_pdf_exporter.dart';
import '../services/inspection_storage.dart';

class InspectionReportScreen extends StatefulWidget {
  const InspectionReportScreen({
    super.key,
    required this.plate,
    required this.inspectionId,
    this.analysis,
  });

  final String plate;
  final String inspectionId;
  final InspectionAnalysis? analysis;

  @override
  State<InspectionReportScreen> createState() => _InspectionReportScreenState();
}

class _InspectionReportScreenState extends State<InspectionReportScreen> {
  static const double _legalMinimum = 1.6;
  static const List<_TireReport> _tires = [
    _TireReport(
      position: 'Delantera izquierda',
      measure: '205/55 R16',
      dot: '3521',
      interior: 1.4,
      center: 2.0,
      exterior: 1.7,
    ),
    _TireReport(
      position: 'Delantera derecha',
      measure: '205/55 R16',
      dot: '2721',
      interior: 1.5,
      center: 2.1,
      exterior: 1.8,
    ),
    _TireReport(
      position: 'Trasera izquierda',
      measure: '205/55 R16',
      dot: '1422',
      interior: 3.8,
      center: 4.0,
      exterior: 3.7,
    ),
    _TireReport(
      position: 'Trasera derecha',
      measure: '205/55 R16',
      dot: '3022',
      interior: 3.5,
      center: 3.9,
      exterior: 3.6,
    ),
  ];

  late final Future<List<File>> _capturesFuture;
  bool _isExportingPdf = false;

  String get plate => widget.plate;

  String get _displayPlate {
    final recognizedPlate = widget.analysis?.vehicle.plate.trim();
    if (recognizedPlate == null ||
        recognizedPlate.isEmpty ||
        recognizedPlate.toLowerCase() == 'no legible') {
      return plate;
    }
    return recognizedPlate;
  }

  String get _recommendation =>
      'Los neumáticos delanteros están por debajo del mínimo legal en algunas zonas. Se recomienda sustituirlos y revisar la alineación.';

  @override
  void initState() {
    super.initState();
    _capturesFuture = InspectionStorage.listCaptures(
      plate: widget.plate,
      inspectionId: widget.inspectionId,
    );
  }

  Future<void> _exportPdf() async {
    if (_isExportingPdf) return;
    setState(() => _isExportingPdf = true);
    try {
      final bytes = await InspectionPdfExporter.generate(
        plate: _displayPlate,
        analysis: widget.analysis,
      );
      if (!mounted) return;
      final safePlate = _displayPlate.replaceAll(
        RegExp(r'[^A-Za-z0-9_-]'),
        '_',
      );
      await Printing.layoutPdf(
        name: 'Informe_RodiVision_$safePlate.pdf',
        onLayout: (_) async => bytes,
      );
    } on PlatformException catch (error, stackTrace) {
      debugPrint('Could not open PDF export: $error\n$stackTrace');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se pudo exportar el informe a PDF.'),
          ),
        );
      }
    } on MissingPluginException catch (error, stackTrace) {
      debugPrint('PDF export plugin is unavailable: $error\n$stackTrace');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No está disponible la exportación a PDF.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isExportingPdf = false);
    }
  }

  Widget _evidenceAppendix() {
    return FutureBuilder<List<File>>(
      future: _capturesFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: CircularProgressIndicator(),
            ),
          );
        }
        if (snapshot.hasError) {
          return _EvidenceLoadError(error: snapshot.error);
        }
        final captures = snapshot.data;
        if (captures == null) {
          return const _EvidenceLoadError();
        }
        return _EvidenceAppendix(files: captures);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final analysis = widget.analysis;
    final requiresAttention = analysis == null
        ? _tires.any((tire) => tire.minimumDepth < _legalMinimum)
        : analysis.defects.isNotEmpty ||
              analysis.tires.any((tire) => tire.warnings.isNotEmpty);
    final statusColor = requiresAttention
        ? Colors.orange.shade700
        : Colors.green.shade700;
    final subtitle = analysis == null
        ? 'INFORME DE DEMOSTRACIÓN · DATOS DE EJEMPLO'
        : [
            analysis.vehicle.makeModel,
            analysis.vehicle.color,
            analysis.vehicle.conditions,
          ].where((value) => value.trim().isNotEmpty).join(' · ');

    return Scaffold(
      appBar: AppBar(title: const Text('Informe final')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          Text(
            'Vehículo · $_displayPlate',
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle.isEmpty ? 'ANÁLISIS DEL VÍDEO 360°' : subtitle,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: colors.onSurface.withValues(alpha: 0.6),
              letterSpacing: 0.7,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: statusColor.withValues(alpha: 0.55)),
            ),
            child: Row(
              children: [
                Icon(
                  requiresAttention
                      ? Icons.warning_amber_rounded
                      : Icons.check_circle_outline,
                  color: statusColor,
                  size: 34,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Estado general',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      Text(
                        analysis == null
                            ? (requiresAttention
                                  ? 'Requiere atención'
                                  : 'Óptimo')
                            : (requiresAttention
                                  ? 'Daños detectados'
                                  : 'Sin daños de carrocería'),
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: statusColor,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (analysis == null) ...[
            const SizedBox(height: 20),
            Text(
              'Estado de los neumáticos',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            for (final tire in _tires) ...[
              _TireReportCard(report: tire, legalMinimum: _legalMinimum),
              const SizedBox(height: 10),
            ],
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Diagnóstico y recomendación',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Los neumáticos delanteros están al límite de desgaste.',
                  ),
                  const SizedBox(height: 6),
                  Text(_recommendation),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const _DamageAssessmentCard(),
          ] else ...[
            if (analysis.vehicle.coverImageUrl != null) ...[
              const SizedBox(height: 16),
              _VehicleCoverImage(url: analysis.vehicle.coverImageUrl!),
            ],
            const SizedBox(height: 16),
            _VehicleAnalysisSummary(analysis: analysis),
            const SizedBox(height: 12),
            if (analysis.tires.isEmpty)
              const _TiresNotAnalyzedCard()
            else
              _TireAnalysisSection(tires: analysis.tires),
            if (analysis.treadAnalyses.isNotEmpty) ...[
              const SizedBox(height: 12),
              _TireDepthSection(analyses: analysis.treadAnalyses),
            ],
            const SizedBox(height: 12),
            _InspectionDamageSection(analysis: analysis),
          ],
          const SizedBox(height: 20),
          _evidenceAppendix(),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _isExportingPdf ? null : _exportPdf,
              icon: _isExportingPdf
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.picture_as_pdf_outlined),
              label: Text(
                _isExportingPdf ? 'Generando PDF…' : 'Exportar a PDF',
              ),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _formatTimestamp(double seconds) {
  final totalSeconds = seconds.floor().clamp(0, 1 << 31).toInt();
  final minutes = totalSeconds ~/ 60;
  final remainingSeconds = totalSeconds % 60;
  return '${minutes.toString().padLeft(2, '0')}:'
      '${remainingSeconds.toString().padLeft(2, '0')}';
}

String _formatMillimeters(double? value) =>
    value == null ? 'Sin medir' : '${value.toStringAsFixed(1)} mm';

String _displayTreadStatus(String status) {
  switch (status.trim().toLowerCase()) {
    case 'correcto':
      return 'Correcto';
    case 'cambiar pronto':
      return 'Cambiar pronto';
    case 'ilegal: cambiar ya':
      return 'Ilegal: cambiar ya';
    case 'sin medir':
      return 'Sin medir';
    default:
      return status.trim().isEmpty ? 'Sin resultado' : status;
  }
}

Color _treadStatusColor(BuildContext context, String status) {
  switch (status.trim().toLowerCase()) {
    case 'correcto':
      return Colors.green.shade700;
    case 'cambiar pronto':
      return Colors.orange.shade800;
    case 'ilegal: cambiar ya':
      return Theme.of(context).colorScheme.error;
    default:
      return Theme.of(context).colorScheme.secondary;
  }
}

class _VehicleCoverImage extends StatelessWidget {
  const _VehicleCoverImage({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Image.network(
        url,
        height: 190,
        width: double.infinity,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => Container(
          height: 120,
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          alignment: Alignment.center,
          child: const Text('No se pudo cargar la imagen del vehículo.'),
        ),
      ),
    );
  }
}

class _VehicleAnalysisSummary extends StatelessWidget {
  const _VehicleAnalysisSummary({required this.analysis});

  final InspectionAnalysis analysis;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final details = [
      if (analysis.vehicle.makeModel.isNotEmpty)
        'Marca/modelo: ${analysis.vehicle.makeModel}',
      if (analysis.vehicle.color.isNotEmpty) 'Color: ${analysis.vehicle.color}',
      if (analysis.vehicle.conditions.isNotEmpty)
        'Condiciones: ${analysis.vehicle.conditions}',
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Resumen del análisis',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          if (analysis.summary.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(analysis.summary),
          ],
          if (details.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final detail in details)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  detail,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurface.withValues(alpha: 0.75),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _TiresNotAnalyzedCard extends StatelessWidget {
  const _TiresNotAnalyzedCard();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Neumáticos', style: TextStyle(fontWeight: FontWeight.w800)),
          SizedBox(height: 6),
          Text(
            'El endpoint actual analiza el vídeo 360° y los daños de carrocería. '
            'No hay resultados de flancos para esta revisión.',
          ),
        ],
      ),
    );
  }
}

class _TireDepthSection extends StatelessWidget {
  const _TireDepthSection({required this.analyses});

  final List<TireDepthAnalysis> analyses;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Desgaste del dibujo · ${analyses.length}',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        for (final analysis in analyses) ...[
          _TireDepthCard(analysis: analysis),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _TireDepthCard extends StatelessWidget {
  const _TireDepthCard({required this.analysis});

  final TireDepthAnalysis analysis;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final rows = <MapEntry<String, String>>[
      MapEntry('Profundidad del dibujo', _formatMillimeters(analysis.depthMm)),
      MapEntry('Estado', _displayTreadStatus(analysis.status)),
      if (analysis.coinDiameterMm != null)
        MapEntry(
          'Diámetro de moneda',
          _formatMillimeters(analysis.coinDiameterMm),
        ),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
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
              Icon(Icons.tire_repair, color: colors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  analysis.position.isEmpty ? 'Neumático' : analysis.position,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: _treadStatusColor(
                    context,
                    analysis.status,
                  ).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _displayTreadStatus(analysis.status),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: _treadStatusColor(context, analysis.status),
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Column(
              children: [
                for (var index = 0; index < rows.length; index++)
                  _TireInfoRow(
                    label: rows[index].key,
                    value: rows[index].value,
                    backgroundColor: index.isEven
                        ? colors.surface
                        : colors.surfaceContainerHighest,
                    labelColor: colors.onSurfaceVariant,
                  ),
              ],
            ),
          ),
          for (final photo in analysis.photos) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    photo.fileName.isEmpty ? 'Foto analizada' : photo.fileName,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (photo.depthMm != null || photo.method.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (photo.depthMm != null)
                          'Profundidad ${_formatMillimeters(photo.depthMm)}',
                        if (photo.method.isNotEmpty) 'Método ${photo.method}',
                      ].join(' · '),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  if (photo.aiComment.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      photo.aiComment,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                  for (final warning in photo.warnings) ...[
                    const SizedBox(height: 6),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline, size: 17, color: colors.error),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            warning,
                            style: TextStyle(color: colors.error),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TireAnalysisSection extends StatelessWidget {
  const _TireAnalysisSection({required this.tires});

  final List<TireAnalysis> tires;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Lectura de flancos · ${tires.length}',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        for (final tire in tires) ...[
          _TireAnalysisCard(tire: tire),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _TireAnalysisCard extends StatelessWidget {
  const _TireAnalysisCard({required this.tire});

  final TireAnalysis tire;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final rows = <MapEntry<String, String>>[
      if (tire.brand.isNotEmpty) MapEntry('Marca', tire.brand),
      if (tire.measure.isNotEmpty) MapEntry('Medida', tire.measure),
      if (tire.widthMm != null) MapEntry('Ancho', '${tire.widthMm} mm'),
      if (tire.profile != null) MapEntry('Perfil', '${tire.profile}%'),
      if (tire.rimInches != null)
        MapEntry('Diámetro de llanta', '${tire.rimInches} pulgadas'),
      if (tire.loadIndex != null)
        MapEntry('Índice de carga', '${tire.loadIndex}'),
      if (tire.loadKg != null) MapEntry('Carga máxima', '${tire.loadKg} kg'),
      if (tire.speedCode.isNotEmpty)
        MapEntry('Código de velocidad', tire.speedCode),
      if (tire.maxSpeedKmh != null)
        MapEntry('Velocidad máxima', '${tire.maxSpeedKmh} km/h'),
      if (tire.manufactureWeek != null || tire.manufactureYear != null)
        MapEntry(
          'Fabricación',
          'Semana ${tire.manufactureWeek ?? '—'} · '
              '${tire.manufactureYear ?? 'año no identificado'}',
        ),
      if (tire.reinforced != null)
        MapEntry('Reforzado', tire.reinforced! ? 'Sí' : 'No'),
      if (tire.runFlat != null)
        MapEntry('Runflat', tire.runFlat! ? 'Sí' : 'No'),
      if (tire.winter != null)
        MapEntry('Neumático de invierno', tire.winter! ? 'Sí' : 'No'),
      if (tire.readWith.isNotEmpty)
        MapEntry('Método de lectura', tire.readWith),
      if (tire.readText.isNotEmpty) MapEntry('Marcaje leído', tire.readText),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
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
              Icon(Icons.tire_repair, color: colors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tire.position.isEmpty ? 'Neumático' : tire.position,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (rows.isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Column(
                children: [
                  for (var index = 0; index < rows.length; index++)
                    _TireInfoRow(
                      label: rows[index].key,
                      value: rows[index].value,
                      backgroundColor: index.isEven
                          ? colors.surface
                          : colors.surfaceContainerHighest,
                      labelColor: colors.onSurfaceVariant,
                    ),
                ],
              ),
            )
          else
            Text(
              'No se recibieron datos para este neumático.',
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
          if (tire.warnings.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final warning in tire.warnings)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.tertiaryContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline,
                        size: 18,
                        color: colors.onTertiaryContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          warning,
                          style: TextStyle(color: colors.onTertiaryContainer),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _TireInfoRow extends StatelessWidget {
  const _TireInfoRow({
    required this.label,
    required this.value,
    required this.backgroundColor,
    required this.labelColor,
  });

  final String label;
  final String value;
  final Color backgroundColor;
  final Color labelColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: backgroundColor,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 4,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: labelColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 6,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _InspectionDamageSection extends StatelessWidget {
  const _InspectionDamageSection({required this.analysis});

  final InspectionAnalysis analysis;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Daños estéticos y chapa',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          if (analysis.defects.isEmpty)
            const Text('No se detectaron desperfectos en el vídeo.')
          else
            for (var index = 0; index < analysis.defects.length; index++) ...[
              if (index > 0) const SizedBox(height: 10),
              _InspectionDefectCard(defect: analysis.defects[index]),
            ],
          if (analysis.undamagedZones.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'Zonas sin daños',
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final zone in analysis.undamagedZones)
                  Chip(label: Text(zone), visualDensity: VisualDensity.compact),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _InspectionDefectCard extends StatelessWidget {
  const _InspectionDefectCard({required this.defect});

  final InspectionDefect defect;

  @override
  Widget build(BuildContext context) {
    final confirmed = defect.status.toLowerCase().contains('confirm');
    final statusColor = confirmed
        ? Colors.red.shade700
        : Colors.orange.shade800;
    final evidenceUrls = {
      if (defect.generalImageUrl != null) defect.generalImageUrl!,
      if (defect.detailImageUrl != null) defect.detailImageUrl!,
      if (defect.coverImageUrl != null) defect.coverImageUrl!,
    }.toList(growable: false);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  defect.zoneText.isEmpty ? defect.zoneId : defect.zoneText,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  defect.status.isEmpty
                      ? 'Pendiente de verificar'
                      : defect.status,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          if (defect.timestampSeconds != null) ...[
            const SizedBox(height: 4),
            Text(
              'Vídeo · ${_formatTimestamp(defect.timestampSeconds!)}',
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
          if (defect.description.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(defect.description),
          ],
          if (evidenceUrls.isNotEmpty) ...[
            const SizedBox(height: 10),
            GridView.count(
              crossAxisCount: 2,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              childAspectRatio: 1.15,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (var index = 0; index < evidenceUrls.length; index++)
                  _RemoteEvidenceTile(
                    url: evidenceUrls[index],
                    caption: index == 0 ? 'Vista general' : 'Ampliación',
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _RemoteEvidenceTile extends StatelessWidget {
  const _RemoteEvidenceTile({required this.url, required this.caption});

  final String url;
  final String caption;

  void _showFullImage(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: InteractiveViewer(
          child: Image.network(
            url,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) => const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('No se pudo cargar esta imagen.'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _showFullImage(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => const Center(
                  child: Icon(Icons.broken_image_outlined, size: 32),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              child: Text(
                caption,
                maxLines: 1,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DamageAssessmentCard extends StatelessWidget {
  const _DamageAssessmentCard();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Daños estéticos y chapa',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(
            'Pendiente de valoración',
            style: TextStyle(
              color: Colors.orange.shade700,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Chapa y pintura: pendiente de revisión.\n'
            'Daños estéticos: pendiente de revisión.',
          ),
          const SizedBox(height: 8),
          Text(
            'El vídeo 360° se adjunta como evidencia, pero todavía no se ha analizado.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: colors.onSurface.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }
}

class _EvidenceLoadError extends StatelessWidget {
  const _EvidenceLoadError({this.error});

  final Object? error;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        error == null
            ? 'No se pudieron cargar las evidencias de la revisión.'
            : 'No se pudieron cargar las evidencias de la revisión. Comprueba el almacenamiento del dispositivo.',
      ),
    );
  }
}

class _EvidenceAppendix extends StatelessWidget {
  const _EvidenceAppendix({required this.files});

  final List<File> files;

  @override
  Widget build(BuildContext context) {
    final photos = files.where((file) {
      final path = file.path.toLowerCase();
      return path.endsWith('.jpg') ||
          path.endsWith('.jpeg') ||
          path.endsWith('.png');
    }).toList();
    final videos = files.where((file) {
      final path = file.path.toLowerCase();
      return path.endsWith('.mp4') ||
          path.endsWith('.mov') ||
          path.endsWith('.m4v');
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Anexo · Fotos y vídeo',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        if (files.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: const Text(
              'No hay fotos ni vídeo asociados a esta revisión.',
            ),
          ),
        if (photos.isNotEmpty)
          GridView.count(
            crossAxisCount: 2,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 0.9,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (final photo in photos) _PhotoEvidenceTile(file: photo),
            ],
          ),
        for (final video in videos) ...[
          const SizedBox(height: 12),
          _VideoEvidencePlayer(file: video),
        ],
      ],
    );
  }
}

class _PhotoEvidenceTile extends StatelessWidget {
  const _PhotoEvidenceTile({required this.file});

  final File file;

  String get _caption {
    final filename = file.uri.pathSegments.last;
    final extensionStart = filename.lastIndexOf('.');
    final name = extensionStart < 0
        ? filename
        : filename.substring(0, extensionStart);
    return name.replaceAll('_', ' ');
  }

  void _showFullImage(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: InteractiveViewer(child: Image.file(file, fit: BoxFit.contain)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Material(
      color: colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _showFullImage(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Image.file(
                file,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => const Center(
                  child: Icon(Icons.broken_image_outlined, size: 36),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              child: Text(
                _caption,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoEvidencePlayer extends StatefulWidget {
  const _VideoEvidencePlayer({required this.file});

  final File file;

  @override
  State<_VideoEvidencePlayer> createState() => _VideoEvidencePlayerState();
}

class _VideoEvidencePlayerState extends State<_VideoEvidencePlayer> {
  late final VideoPlayerController _controller;
  late final Future<void> _initialization;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.file(widget.file);
    _initialization = _controller.initialize();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _togglePlayback() {
    if (_controller.value.isPlaying) {
      _controller.pause();
    } else {
      _controller.play();
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(12),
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
              const Icon(Icons.videocam_outlined),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Vídeo 360° · ${widget.file.uri.pathSegments.last}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FutureBuilder<void>(
            future: _initialization,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Text('No se pudo reproducir el vídeo adjunto.');
              }
              if (snapshot.connectionState != ConnectionState.done) {
                return const AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Center(child: CircularProgressIndicator()),
                );
              }

              final aspectRatio = _controller.value.aspectRatio;
              return Column(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: AspectRatio(
                      aspectRatio: aspectRatio > 0 ? aspectRatio : 16 / 9,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          VideoPlayer(_controller),
                          FilledButton.tonalIcon(
                            onPressed: _togglePlayback,
                            icon: Icon(
                              _controller.value.isPlaying
                                  ? Icons.pause
                                  : Icons.play_arrow,
                            ),
                            label: Text(
                              _controller.value.isPlaying
                                  ? 'Pausar'
                                  : 'Reproducir',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  VideoProgressIndicator(
                    _controller,
                    allowScrubbing: true,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    colors: VideoProgressColors(playedColor: colors.primary),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _TireReportCard extends StatelessWidget {
  const _TireReportCard({required this.report, required this.legalMinimum});

  final _TireReport report;
  final double legalMinimum;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final requiresAttention = report.minimumDepth < legalMinimum;
    final statusColor = requiresAttention
        ? Colors.orange.shade700
        : Colors.green.shade700;

    return Container(
      padding: const EdgeInsets.all(14),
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
              Expanded(
                child: Text(
                  report.position,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  requiresAttention ? 'Atención' : 'Óptimo',
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${report.measure} · DOT ${report.dot} · Año ${report.manufactureYear}',
          ),
          const SizedBox(height: 12),
          _DepthRow(
            label: 'Interior',
            depth: report.interior,
            legalMinimum: legalMinimum,
          ),
          const SizedBox(height: 8),
          _DepthRow(
            label: 'Centro',
            depth: report.center,
            legalMinimum: legalMinimum,
          ),
          const SizedBox(height: 8),
          _DepthRow(
            label: 'Exterior',
            depth: report.exterior,
            legalMinimum: legalMinimum,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const SizedBox(width: 76),
              Container(width: 10, height: 10, color: Colors.amber),
              const SizedBox(width: 6),
              Text(
                'Mínimo legal: ${legalMinimum.toStringAsFixed(1)} mm',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colors.onSurface.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DepthRow extends StatelessWidget {
  const _DepthRow({
    required this.label,
    required this.depth,
    required this.legalMinimum,
  });

  final String label;
  final double depth;
  final double legalMinimum;

  static const double _chartMaximum = 6.0;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fillColor = depth < legalMinimum
        ? colors.error
        : Colors.green.shade600;
    final fillFraction = (depth / _chartMaximum).clamp(0.0, 1.0).toDouble();

    return Row(
      children: [
        SizedBox(
          width: 76,
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SizedBox(
                height: 14,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(7),
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: fillFraction,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: fillColor,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ),
                    Positioned(
                      left: constraints.maxWidth * legalMinimum / _chartMaximum,
                      top: -3,
                      bottom: -3,
                      child: Container(width: 2, color: Colors.amber),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        SizedBox(
          width: 52,
          child: Text(
            '${depth.toStringAsFixed(1)} mm',
            textAlign: TextAlign.end,
            style: Theme.of(
              context,
            ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

class _TireReport {
  const _TireReport({
    required this.position,
    required this.measure,
    required this.dot,
    required this.interior,
    required this.center,
    required this.exterior,
  });

  final String position;
  final String measure;
  final String dot;
  final double interior;
  final double center;
  final double exterior;

  int get manufactureYear => 2000 + int.parse(dot.substring(2));

  double get minimumDepth => [
    interior,
    center,
    exterior,
  ].reduce((first, second) => first < second ? first : second);
}
