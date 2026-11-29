import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/inspection_analysis.dart';

class InspectionPdfExporter {
  static Future<Uint8List> generate({
    required String plate,
    required InspectionAnalysis? analysis,
  }) async {
    final document = pw.Document();
    final generatedAt = DateTime.now().toLocal().toString().substring(0, 16);
    final regularFont = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
    );
    final boldFont = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Roboto-Bold.ttf'),
    );

    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(36, 36, 36, 48),
        theme: pw.ThemeData.withFont(base: regularFont, bold: boldFont),
        header: (context) => context.pageNumber == 1
            ? pw.SizedBox()
            : pw.Container(
                alignment: pw.Alignment.centerRight,
                padding: const pw.EdgeInsets.only(bottom: 10),
                child: pw.Text(
                  'RODI VISION  -  ${_safePlate(plate)}',
                  style: const pw.TextStyle(
                    color: PdfColors.blueGrey700,
                    fontSize: 9,
                  ),
                ),
              ),
        footer: (context) => pw.Container(
          alignment: pw.Alignment.centerRight,
          margin: const pw.EdgeInsets.only(top: 12),
          child: pw.Text(
            'Generado $generatedAt  -  Página ${context.pageNumber} de ${context.pagesCount}',
            style: const pw.TextStyle(color: PdfColors.grey600, fontSize: 8),
          ),
        ),
        build: (context) => [
          _title(plate, generatedAt),
          pw.SizedBox(height: 18),
          if (analysis == null)
            _note(
              'Informe de demostración: no contiene resultados reales del servidor.',
            )
          else
            ..._analysisContent(analysis, plate),
        ],
      ),
    );

    return document.save();
  }

  static pw.Widget _title(String plate, String generatedAt) {
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.all(20),
      decoration: pw.BoxDecoration(
        color: PdfColors.blueGrey900,
        borderRadius: pw.BorderRadius.circular(12),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'RODI VISION',
                style: pw.TextStyle(
                  color: PdfColors.white,
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                  letterSpacing: 1.2,
                ),
              ),
              pw.SizedBox(height: 8),
              pw.Text(
                'Informe de inspección',
                style: pw.TextStyle(
                  color: PdfColors.white,
                  fontSize: 22,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ],
          ),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(
                'Matrícula',
                style: const pw.TextStyle(
                  color: PdfColors.blueGrey100,
                  fontSize: 9,
                ),
              ),
              pw.SizedBox(height: 3),
              pw.Text(
                plate,
                style: pw.TextStyle(
                  color: PdfColors.white,
                  fontSize: 15,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 5),
              pw.Text(
                generatedAt,
                style: const pw.TextStyle(
                  color: PdfColors.blueGrey100,
                  fontSize: 8,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static List<pw.Widget> _analysisContent(
    InspectionAnalysis analysis,
    String plate,
  ) {
    final vehicle = analysis.vehicle;
    final vehicleRows = <List<String>>[
      ['Matrícula', vehicle.plate.isEmpty ? plate : vehicle.plate],
      if (vehicle.makeModel.isNotEmpty) ['Marca y modelo', vehicle.makeModel],
      if (vehicle.color.isNotEmpty) ['Color', vehicle.color],
      if (vehicle.conditions.isNotEmpty) ['Condiciones', vehicle.conditions],
    ];
    final widgets = <pw.Widget>[
      _sectionTitle('Vehículo'),
      _dataTable(vehicleRows),
      if (analysis.summary.isNotEmpty) ...[
        pw.SizedBox(height: 14),
        _sectionTitle('Resumen'),
        _bodyText(analysis.summary),
      ],
    ];

    if (analysis.tires.isNotEmpty) {
      widgets
        ..add(pw.SizedBox(height: 18))
        ..add(_sectionTitle('Lectura de flancos'));
      for (final tire in analysis.tires) {
        final rows = <List<String>>[
          if (tire.brand.isNotEmpty) ['Marca', tire.brand],
          if (tire.measure.isNotEmpty) ['Medida', tire.measure],
          if (tire.widthMm != null) ['Ancho', '${tire.widthMm} mm'],
          if (tire.profile != null) ['Perfil', '${tire.profile}%'],
          if (tire.rimInches != null)
            ['Diámetro de llanta', '${tire.rimInches} pulgadas'],
          if (tire.loadIndex != null) ['Índice de carga', '${tire.loadIndex}'],
          if (tire.loadKg != null) ['Carga máxima', '${tire.loadKg} kg'],
          if (tire.speedCode.isNotEmpty)
            ['Código de velocidad', tire.speedCode],
          if (tire.maxSpeedKmh != null)
            ['Velocidad máxima', '${tire.maxSpeedKmh} km/h'],
          if (tire.manufactureWeek != null || tire.manufactureYear != null)
            [
              'Fabricación',
              'Semana ${tire.manufactureWeek ?? '—'} · '
                  '${tire.manufactureYear ?? 'año no identificado'}',
            ],
          if (tire.reinforced != null)
            ['Reforzado', tire.reinforced! ? 'Sí' : 'No'],
          if (tire.runFlat != null) ['Runflat', tire.runFlat! ? 'Sí' : 'No'],
          if (tire.winter != null)
            ['Neumático de invierno', tire.winter! ? 'Sí' : 'No'],
          if (tire.readWith.isNotEmpty) ['Método de lectura', tire.readWith],
          if (tire.readText.isNotEmpty) ['Marcaje leído', tire.readText],
        ];
        widgets
          ..add(pw.SizedBox(height: 8))
          ..add(
            _sectionTitle(tire.position.isEmpty ? 'Neumático' : tire.position),
          )
          ..add(
            rows.isEmpty
                ? _bodyText('No se recibieron datos del flanco.')
                : _dataTable(rows),
          );
        for (final warning in tire.warnings) {
          widgets
            ..add(pw.SizedBox(height: 5))
            ..add(_note(warning));
        }
      }
    }

    if (analysis.treadAnalyses.isNotEmpty) {
      widgets
        ..add(pw.SizedBox(height: 18))
        ..add(_sectionTitle('Desgaste del dibujo'));
      for (final tread in analysis.treadAnalyses) {
        final rows = <List<String>>[
          ['Profundidad del dibujo', _millimeters(tread.depthMm)],
          ['Estado', _status(tread.status)],
          if (tread.coinDiameterMm != null)
            ['Diámetro de moneda', _millimeters(tread.coinDiameterMm)],
        ];
        widgets
          ..add(pw.SizedBox(height: 8))
          ..add(
            _sectionTitle(
              tread.position.isEmpty ? 'Neumático' : tread.position,
            ),
          )
          ..add(_dataTable(rows));
        for (final photo in tread.photos) {
          final photoDetails = [
            if (photo.fileName.isNotEmpty) photo.fileName,
            if (photo.depthMm != null)
              'Profundidad ${_millimeters(photo.depthMm)}',
            if (photo.method.isNotEmpty) 'Método ${photo.method}',
          ];
          if (photoDetails.isNotEmpty) {
            widgets
              ..add(pw.SizedBox(height: 5))
              ..add(_bodyText(photoDetails.join(' · ')));
          }
          if (photo.aiComment.isNotEmpty) {
            widgets
              ..add(pw.SizedBox(height: 4))
              ..add(_bodyText(photo.aiComment));
          }
          for (final warning in photo.warnings) {
            widgets
              ..add(pw.SizedBox(height: 5))
              ..add(_note(warning));
          }
        }
      }
    }

    widgets
      ..add(pw.SizedBox(height: 18))
      ..add(_sectionTitle('Daños estéticos y chapa'));
    if (analysis.defects.isEmpty) {
      widgets.add(_bodyText('No se detectaron desperfectos.'));
    } else {
      widgets.add(
        _table(
          const ['Zona', 'Estado', 'Descripción'],
          [
            for (final defect in analysis.defects)
              [
                defect.zoneText.isEmpty ? defect.zoneId : defect.zoneText,
                defect.status,
                defect.description,
              ],
          ],
          flex: const [0.28, 0.18, 0.54],
        ),
      );
    }
    if (analysis.undamagedZones.isNotEmpty) {
      widgets
        ..add(pw.SizedBox(height: 8))
        ..add(
          _bodyText('Zonas sin daños: ${analysis.undamagedZones.join(', ')}'),
        );
    }

    return widgets;
  }

  static pw.Widget _sectionTitle(String title) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 7),
      child: pw.Text(
        title,
        style: pw.TextStyle(
          color: PdfColors.blueGrey900,
          fontSize: 13,
          fontWeight: pw.FontWeight.bold,
        ),
      ),
    );
  }

  static pw.Widget _dataTable(List<List<String>> rows) =>
      _table(const ['Dato', 'Valor'], rows);

  static pw.Widget _table(
    List<String> headers,
    List<List<String>> rows, {
    List<double> flex = const [0.4, 0.6],
  }) {
    final columnWidths = <int, pw.TableColumnWidth>{
      for (var index = 0; index < flex.length; index++)
        index: pw.FlexColumnWidth(flex[index]),
    };
    final allRows = <List<String>>[headers, ...rows];

    return pw.Table(
      columnWidths: columnWidths,
      border: pw.TableBorder(
        horizontalInside: pw.BorderSide(
          color: PdfColors.blueGrey100,
          width: 0.6,
        ),
      ),
      children: [
        for (var rowIndex = 0; rowIndex < allRows.length; rowIndex++)
          pw.TableRow(
            decoration: pw.BoxDecoration(
              color: rowIndex == 0
                  ? PdfColors.blueGrey100
                  : rowIndex.isOdd
                  ? PdfColors.white
                  : PdfColors.grey100,
            ),
            children: [
              for (
                var columnIndex = 0;
                columnIndex < allRows[rowIndex].length;
                columnIndex++
              )
                pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 7,
                  ),
                  child: pw.Text(
                    allRows[rowIndex][columnIndex],
                    style: pw.TextStyle(
                      color: rowIndex == 0
                          ? PdfColors.blueGrey900
                          : PdfColors.grey900,
                      fontSize: rowIndex == 0 ? 9 : 9.5,
                      fontWeight:
                          rowIndex == 0 ||
                              (allRows[rowIndex].length == 2 &&
                                  columnIndex == 0)
                          ? pw.FontWeight.bold
                          : pw.FontWeight.normal,
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  static pw.Widget _bodyText(String text) => pw.Text(
    text,
    style: const pw.TextStyle(color: PdfColors.grey800, fontSize: 10),
  );

  static pw.Widget _note(String text) => pw.Container(
    width: double.infinity,
    padding: const pw.EdgeInsets.all(9),
    decoration: pw.BoxDecoration(
      color: PdfColors.orange50,
      borderRadius: pw.BorderRadius.circular(6),
    ),
    child: pw.Text(
      text,
      style: const pw.TextStyle(color: PdfColors.orange900, fontSize: 9),
    ),
  );

  static String _safePlate(String plate) =>
      plate.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  static String _millimeters(double? value) =>
      value == null ? 'Sin medir' : '${value.toStringAsFixed(1)} mm';

  static String _status(String status) {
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
}
