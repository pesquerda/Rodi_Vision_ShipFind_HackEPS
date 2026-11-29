import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/inspection_analysis.dart';

void main() {
  test('parses backend analysis and resolves relative evidence URLs', () {
    final analysis = InspectionAnalysis.fromJson({
      'vehiculo': {
        'matricula': '1234 ABC',
        'marca_modelo': 'Seat León',
        'color': 'Gris',
        'condiciones': 'Exterior',
        'portada_url': '/output/portada.jpg',
      },
      'resumen': 'Se ha detectado un daño en la puerta.',
      'zonas_sin_danos': ['Capó'],
      'desperfectos': [
        {
          'id': 1,
          'zona_id': 'puerta_izquierda',
          'zona_texto': 'Puerta izquierda',
          'descripcion': 'Arañazo visible.',
          'estado': 'Confirmado',
          'timestamp_seg': 12.5,
          'img_general_url': '/output/general.jpg',
          'img_ampliacion_url': 'http://localhost:8000/output/detail.jpg',
        },
      ],
    }, baseUri: Uri.parse('http://10.0.2.2:8000/'));

    expect(analysis.vehicle.plate, '1234 ABC');
    expect(
      analysis.vehicle.coverImageUrl,
      'http://10.0.2.2:8000/output/portada.jpg',
    );
    expect(analysis.undamagedZones, ['Capó']);
    expect(analysis.defects.single.id, '1');
    expect(analysis.defects.single.timestampSeconds, 12.5);
    expect(
      analysis.defects.single.generalImageUrl,
      'http://10.0.2.2:8000/output/general.jpg',
    );
    expect(
      analysis.defects.single.detailImageUrl,
      'http://localhost:8000/output/detail.jpg',
    );
  });

  test('rejects a response without a vehicle object', () {
    expect(
      () => InspectionAnalysis.fromJson({'resumen': 'respuesta incompleta'}),
      throwsA(isA<FormatException>()),
    );
  });

  test('parses and stores tread depth measurements and photo warnings', () {
    final analysis = InspectionAnalysis.fromJson({
      'vehiculo': {
        'matricula': '1234 ABC',
        'marca_modelo': 'Seat León',
        'color': 'Gris',
        'condiciones': 'Exterior',
      },
      'resumen': 'Revisión completada.',
      'zonas_sin_danos': [],
      'desperfectos': [],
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
              'avisos': ['Asegúrate de que la moneda esté visible.'],
              'comentario_ia': 'Moneda visible insertada en la ranura.',
              'caja_px': [412, 285, 690, 513],
            },
          ],
        },
      ],
    });

    final restored = InspectionAnalysis.fromJson(analysis.toJson());
    final tread = restored.treadAnalyses.single;
    final photo = tread.photos.single;

    expect(tread.position, 'Delantera izquierda');
    expect(tread.depthMm, 4.8);
    expect(tread.status, 'correcto');
    expect(tread.coinDiameterMm, 23.25);
    expect(photo.fileName, 'central_1.jpg');
    expect(photo.method, 'gemini');
    expect(photo.warnings, ['Asegúrate de que la moneda esté visible.']);
    expect(photo.boxPixels, [412, 285, 690, 513]);
  });

  test('accepts a central measurement that could not be measured', () {
    final analysis = TireDepthAnalysis.fromJson({
      'profundidad_mm': null,
      'estado': 'sin medir',
      'moneda_diametro_mm': 23.25,
      'fotos': [
        {
          'archivo': 'central_1.jpg',
          'profundidad_mm': null,
          'metodo': 'gemini',
          'avisos': ['No se detectó la moneda.'],
          'comentario_ia': '',
          'caja_px': [],
        },
      ],
    });

    expect(analysis.depthMm, isNull);
    expect(analysis.status, 'sin medir');
    expect(analysis.photos.single.depthMm, isNull);
    expect(analysis.photos.single.warnings, ['No se detectó la moneda.']);
  });

  test('keeps depth results saved with the previous zoned format', () {
    final analysis = TireDepthAnalysis.fromJson({
      'central_mm': 4.2,
      'estado': 'correcto',
      'zonas': {
        'central': {
          'estado': 'correcto',
          'fotos': [
            {
              'archivo': 'tread.jpg',
              'profundidad_mm': 4.2,
              'metodo': 'gemini',
              'avisos': [],
              'comentario_ia': 'Lectura anterior guardada.',
              'caja_px': [1, 2, 3, 4],
            },
          ],
        },
      },
    });

    expect(analysis.depthMm, 4.2);
    expect(analysis.photos.single.fileName, 'tread.jpg');
    expect(analysis.photos.single.aiComment, 'Lectura anterior guardada.');
  });

  test('preserves the full analysis when serialized for local history', () {
    final analysis = InspectionAnalysis.fromJson({
      'vehiculo': {
        'matricula': '1234 ABC',
        'marca_modelo': 'Seat León',
        'color': 'Gris',
        'condiciones': 'Exterior',
        'portada_url': 'http://localhost:8000/output/portada.jpg',
      },
      'resumen': 'Se ha detectado un daño.',
      'zonas_sin_danos': ['Capó'],
      'desperfectos': [
        {
          'id': 'd1',
          'zona_id': 'puerta_izquierda',
          'zona_texto': 'Puerta izquierda',
          'descripcion': 'Arañazo visible.',
          'estado': 'Confirmado',
          'timestamp_seg': 12.5,
          'img_general_url': 'http://localhost:8000/output/general.jpg',
          'img_ampliacion_url': 'http://localhost:8000/output/detail.jpg',
          'portada_url': 'http://localhost:8000/output/cover.jpg',
        },
      ],
    });

    final restored = InspectionAnalysis.fromJson(analysis.toJson());

    expect(restored.vehicle.plate, analysis.vehicle.plate);
    expect(restored.vehicle.coverImageUrl, analysis.vehicle.coverImageUrl);
    expect(restored.summary, analysis.summary);
    expect(restored.undamagedZones, analysis.undamagedZones);
    expect(restored.defects.single.id, analysis.defects.single.id);
    expect(
      restored.defects.single.generalImageUrl,
      analysis.defects.single.generalImageUrl,
    );
    expect(
      restored.defects.single.detailImageUrl,
      analysis.defects.single.detailImageUrl,
    );
    expect(
      restored.defects.single.coverImageUrl,
      analysis.defects.single.coverImageUrl,
    );
  });

  test('parses and serializes tire sidewall results', () {
    final analysis = InspectionAnalysis.fromJson({
      'vehiculo': {
        'matricula': '1234 ABC',
        'marca_modelo': 'Seat León',
        'color': 'Gris',
        'condiciones': 'Exterior',
      },
      'resumen': 'Revisión completada.',
      'zonas_sin_danos': [],
      'desperfectos': [],
      'neumaticos': [
        {
          'posicion': 'Delantera izquierda',
          'archivos': ['flanco.jpg'],
          'leido_con': 'groq',
          'texto_leido': 'MICHELIN 215/55 R17 94V',
          'marca': 'MICHELIN',
          'medida': '215/55 R17 94V',
          'ancho_mm': 215,
          'perfil': 55,
          'llanta_pulgadas': 17,
          'indice_carga': 94,
          'carga_kg': 670,
          'codigo_velocidad': 'V',
          'velocidad_max_kmh': 240,
          'fabricacion': {'semana': 21, 'anio': 2025},
          'reforzado': null,
          'runflat': null,
          'invierno': null,
          'avisos': ['Comprobar el marcaje manualmente.'],
        },
      ],
    });

    final restored = InspectionAnalysis.fromJson(analysis.toJson());
    final tire = restored.tires.single;

    expect(tire.brand, 'MICHELIN');
    expect(tire.widthMm, 215);
    expect(tire.manufactureWeek, 21);
    expect(tire.manufactureYear, 2025);
    expect(tire.warnings, ['Comprobar el marcaje manualmente.']);
  });
}
