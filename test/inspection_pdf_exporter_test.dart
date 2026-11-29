import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/inspection_analysis.dart';
import 'package:flutter_application_1/services/inspection_pdf_exporter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('generates a downloadable PDF from inspection analysis', () async {
    final analysis = InspectionAnalysis.fromJson({
      'vehiculo': {
        'matricula': '1234 ABC',
        'marca_modelo': 'Seat León',
        'color': 'Gris',
        'condiciones': 'Exterior',
      },
      'resumen': 'Revisión completada.',
      'zonas_sin_danos': ['Capó'],
      'desperfectos': [
        {
          'id': 'd1',
          'zona_id': 'puerta',
          'zona_texto': 'Puerta',
          'descripcion': 'Arañazo leve.',
          'estado': 'Confirmado',
        },
      ],
      'neumaticos': [
        {
          'posicion': 'Delantera izquierda',
          'marca': 'Michelin',
          'medida': '205/55 R16',
        },
      ],
      'profundidad_neumaticos': [
        {
          'posicion': 'Delantera izquierda',
          'profundidad_mm': 4.8,
          'estado': 'correcto',
          'moneda_diametro_mm': 23.25,
          'fotos': [
            {
              'archivo': 'central_1.jpg',
              'profundidad_mm': 4.8,
              'metodo': 'gemini',
              'avisos': [],
              'comentario_ia': 'Moneda visible.',
              'caja_px': [412, 285, 690, 513],
            },
          ],
        },
      ],
    });

    final pdf = await InspectionPdfExporter.generate(
      plate: '1234 ABC',
      analysis: analysis,
    );

    expect(pdf.take(5).toList(), [37, 80, 68, 70, 45]);
  });
}
