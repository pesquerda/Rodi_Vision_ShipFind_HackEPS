import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/services/inspection_backend_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('checks backend health', () async {
    final client = InspectionBackendClient(
      baseUrl: 'http://laptop:8000',
      client: MockClient((request) async {
        expect(request.url.path, '/health');
        return http.Response('{"status":"ok"}', 200);
      }),
    );
    addTearDown(client.close);

    await client.checkHealth();
  });

  test('uploads the video and reports multipart upload progress', () async {
    final directory = await Directory.systemTemp.createTemp();
    addTearDown(() => directory.delete(recursive: true));
    final video = await File(
      '${directory.path}${Platform.pathSeparator}inspection.mp4',
    ).writeAsBytes(List<int>.filled(128 * 1024, 65));
    final progress = <double>[];
    final responseBody = jsonEncode({
      'vehiculo': {
        'matricula': '1234 ABC',
        'marca_modelo': 'Seat León',
        'color': 'Gris',
        'condiciones': 'Exterior',
      },
      'resumen': 'Sin daños.',
      'zonas_sin_danos': [],
      'desperfectos': [],
    });
    final client = InspectionBackendClient(
      baseUrl: 'http://laptop:8000',
      client: MockClient.streaming((request, bodyStream) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/analizar');
        expect(
          String.fromCharCodes(await bodyStream.toBytes()),
          contains('name="video"'),
        );
        return http.StreamedResponse(
          Stream.value(utf8.encode(responseBody)),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    addTearDown(client.close);

    final result = await client.analyzeVideo(
      video.path,
      onUploadProgress: (sentBytes, totalBytes) {
        if (totalBytes > 0) progress.add(sentBytes / totalBytes);
      },
    );

    expect(result.vehicle.plate, '1234 ABC');
    expect(progress, isNotEmpty);
    expect(progress.last, closeTo(1, 0.000001));
  });

  test('uploads grouped wheel photos to the tire analysis endpoint', () async {
    final directory = await Directory.systemTemp.createTemp();
    addTearDown(() => directory.delete(recursive: true));
    final photos = <File>[];
    for (final name in ['profile.jpg', 'tread.jpg']) {
      photos.add(
        await File(
          '${directory.path}${Platform.pathSeparator}$name',
        ).writeAsBytes(List<int>.filled(1024, 65)),
      );
    }
    final tireResponse = jsonEncode({
      'neumaticos': [
        {
          'archivos': ['profile.jpg', 'tread.jpg'],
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
          'avisos': [],
        },
      ],
    });
    final client = InspectionBackendClient(
      baseUrl: 'http://laptop:8000',
      client: MockClient.streaming((request, bodyStream) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/nivel2/neumatico');
        final body = String.fromCharCodes(await bodyStream.toBytes());
        expect(body, contains('name="juntar_fotos"'));
        expect(body, contains('\r\n\r\ntrue\r\n'));
        expect('name="fotos"'.allMatches(body), hasLength(2));
        return http.StreamedResponse(
          Stream.value(utf8.encode(tireResponse)),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    addTearDown(client.close);

    final result = await client.analyzeTirePhotos(
      photos.map((photo) => photo.path).toList(),
    );

    expect(result, hasLength(1));
    expect(result.single.brand, 'MICHELIN');
    expect(result.single.manufactureYear, 2025);
  });

  test(
    'uploads tread photos to the depth endpoint with a one-euro coin',
    () async {
      final directory = await Directory.systemTemp.createTemp();
      addTearDown(() => directory.delete(recursive: true));
      final photo = await File(
        '${directory.path}${Platform.pathSeparator}wheel_front_left_dibujo.jpg',
      ).writeAsBytes(List<int>.filled(1024, 65));
      final depthResponse = jsonEncode({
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
      });
      final client = InspectionBackendClient(
        baseUrl: 'http://laptop:8000',
        client: MockClient.streaming((request, bodyStream) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/nivel3/profundidad');
          final body = String.fromCharCodes(await bodyStream.toBytes());
          expect(body, contains('name="moneda"'));
          expect(body, contains('\r\n\r\n1\r\n'));
          expect(body, contains('name="fotos"'));
          expect(body, contains('wheel_front_left_dibujo.jpg'));
          return http.StreamedResponse(
            Stream.value(utf8.encode(depthResponse)),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(client.close);

      final result = await client.analyzeTreadPhotos([photo.path]);

      expect(result.depthMm, 4.8);
      expect(result.status, 'correcto');
      expect(result.photos.single.fileName, 'central_1.jpg');
      expect(result.photos.single.method, 'gemini');
    },
  );
}
