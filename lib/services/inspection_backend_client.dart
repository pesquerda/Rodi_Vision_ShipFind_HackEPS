import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/inspection_analysis.dart';

class InspectionBackendException implements Exception {
  const InspectionBackendException(this.message);

  final String message;

  @override
  String toString() => message;
}

class InspectionBackendClient {
  InspectionBackendClient({
    String baseUrl = defaultBaseUrl,
    http.Client? client,
  }) : _baseUrl = baseUrl.trim().replaceFirst(RegExp(r'/+$'), ''),
       _client = client ?? http.Client();

  static const defaultBaseUrl = String.fromEnvironment(
    'INSPECTION_API_BASE_URL',
    defaultValue: 'http://172.16.102.2:8000',
  );

  final String _baseUrl;
  final http.Client _client;
  static const _healthCheckTimeout = Duration(seconds: 5);

  Uri _endpoint(String path) {
    final uri = Uri.tryParse('$_baseUrl$path');
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw const InspectionBackendException(
        'La dirección del backend no es válida. Revisa INSPECTION_API_BASE_URL.',
      );
    }
    return uri;
  }

  Future<void> checkHealth() async {
    try {
      final response = await _client
          .get(
            _endpoint('/health'),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(_healthCheckTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw InspectionBackendException(
          'El servidor respondió con el error HTTP ${response.statusCode}.',
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map || decoded['status'] != 'ok') {
        throw const InspectionBackendException(
          'El servidor respondió, pero no confirmó que está disponible.',
        );
      }
    } on TimeoutException {
      throw const InspectionBackendException(
        'El servidor no respondió a tiempo. Comprueba la Wi-Fi y la dirección.',
      );
    } on SocketException {
      throw const InspectionBackendException(
        'No se pudo conectar con el portátil. Comprueba la Wi-Fi y que FastAPI esté activo.',
      );
    } on http.ClientException {
      throw const InspectionBackendException(
        'No se pudo comprobar la conexión con el backend.',
      );
    } on FormatException {
      throw const InspectionBackendException(
        'El endpoint de salud devolvió una respuesta no válida.',
      );
    }
  }

  Future<InspectionAnalysis> getMock(String name) async {
    if (name != 'jordi' && name != 'sergi') {
      throw ArgumentError.value(name, 'name', 'Debe ser jordi o sergi.');
    }

    try {
      final response = await _client.get(
        _endpoint('/mock/$name'),
        headers: const {'Accept': 'application/json'},
      );
      return _parseResponse(response.statusCode, response.body);
    } on SocketException {
      throw const InspectionBackendException(
        'No se pudo conectar con el backend. Comprueba la dirección y que el servidor esté activo.',
      );
    } on http.ClientException {
      throw const InspectionBackendException(
        'No se pudo completar la conexión con el backend.',
      );
    }
  }

  Future<InspectionAnalysis> analyzeVideo(
    String videoPath, {
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    final videoFile = File(videoPath);
    if (!await videoFile.exists()) {
      throw InspectionBackendException(
        'No se encuentra el vídeo de inspección: $videoPath',
      );
    }

    try {
      final request = _ProgressMultipartRequest(
        'POST',
        _endpoint('/analizar'),
        onUploadProgress,
      )..headers['Accept'] = 'application/json';
      request.files.add(await http.MultipartFile.fromPath('video', videoPath));

      final streamedResponse = await _client.send(request);
      final responseBody = await streamedResponse.stream.bytesToString();
      return _parseResponse(streamedResponse.statusCode, responseBody);
    } on SocketException {
      throw const InspectionBackendException(
        'No se pudo conectar con el backend. Comprueba la dirección y que el servidor esté activo.',
      );
    } on http.ClientException {
      throw const InspectionBackendException(
        'No se pudo subir el vídeo al backend.',
      );
    }
  }

  Future<List<TireAnalysis>> analyzeTirePhotos(
    List<String> photoPaths, {
    bool joinPhotos = true,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    if (photoPaths.isEmpty) {
      throw const InspectionBackendException(
        'No hay fotos de flanco para enviar al análisis de neumáticos.',
      );
    }

    for (final photoPath in photoPaths) {
      if (!await File(photoPath).exists()) {
        throw InspectionBackendException(
          'No se encuentra una foto de neumático: $photoPath',
        );
      }
    }

    try {
      final request =
          _ProgressMultipartRequest(
              'POST',
              _endpoint('/nivel2/neumatico'),
              onUploadProgress,
            )
            ..headers['Accept'] = 'application/json'
            ..fields['juntar_fotos'] = joinPhotos.toString();
      for (final photoPath in photoPaths) {
        request.files.add(
          await http.MultipartFile.fromPath('fotos', photoPath),
        );
      }

      final response = await _client.send(request);
      final body = await response.stream.bytesToString();
      final decoded = _decodeResponse(response.statusCode, body);
      try {
        return _parseTireResponse(decoded);
      } on FormatException catch (error) {
        throw InspectionBackendException(
          'La respuesta del análisis de neumáticos no tiene el formato esperado: ${error.message}',
        );
      }
    } on SocketException {
      throw const InspectionBackendException(
        'No se pudo conectar con el backend para enviar las fotos de los neumáticos.',
      );
    } on http.ClientException {
      throw const InspectionBackendException(
        'No se pudieron subir las fotos de los neumáticos al backend.',
      );
    }
  }

  Future<TireDepthAnalysis> analyzeTreadPhotos(
    List<String> photoPaths, {
    String coin = '1',
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    if (photoPaths.isEmpty) {
      throw const InspectionBackendException(
        'No hay fotos del dibujo para enviar al análisis de profundidad.',
      );
    }

    for (final photoPath in photoPaths) {
      if (!await File(photoPath).exists()) {
        throw InspectionBackendException(
          'No se encuentra una foto del dibujo del neumático: $photoPath',
        );
      }
    }

    try {
      final request =
          _ProgressMultipartRequest(
              'POST',
              _endpoint('/nivel3/profundidad'),
              onUploadProgress,
            )
            ..headers['Accept'] = 'application/json'
            ..fields['moneda'] = coin;
      for (final photoPath in photoPaths) {
        request.files.add(
          await http.MultipartFile.fromPath('fotos', photoPath),
        );
      }

      final response = await _client.send(request);
      final body = await response.stream.bytesToString();
      final decoded = _decodeResponse(response.statusCode, body);
      try {
        if (decoded is! Map) {
          throw const FormatException(
            'La respuesta de profundidad debe ser un objeto JSON.',
          );
        }
        return TireDepthAnalysis.fromJson(
          decoded.map((key, value) => MapEntry(key.toString(), value)),
        );
      } on FormatException catch (error) {
        throw InspectionBackendException(
          'La respuesta del análisis de profundidad no tiene el formato esperado: ${error.message}',
        );
      }
    } on SocketException {
      throw const InspectionBackendException(
        'No se pudo conectar con el backend para enviar las fotos del dibujo.',
      );
    } on http.ClientException {
      throw const InspectionBackendException(
        'No se pudieron subir las fotos del dibujo al backend.',
      );
    }
  }

  List<TireAnalysis> _parseTireResponse(Object? decoded) {
    final List<dynamic> rawTires;
    if (decoded is List) {
      rawTires = decoded;
    } else if (decoded is Map) {
      final result = decoded['neumaticos'];
      if (result is List) {
        rawTires = result;
      } else if (decoded['neumatico'] is Map) {
        rawTires = [decoded['neumatico']];
      } else if (decoded.containsKey('marca') ||
          decoded.containsKey('medida') ||
          decoded.containsKey('texto_leido')) {
        rawTires = [decoded];
      } else {
        throw const FormatException(
          'No se encontró el campo "neumaticos" en la respuesta.',
        );
      }
    } else {
      throw const FormatException(
        'La respuesta del análisis de neumáticos debe ser un objeto o una lista.',
      );
    }

    if (rawTires.isEmpty) {
      throw const FormatException(
        'El servidor no devolvió resultados para las fotos de los neumáticos.',
      );
    }
    return rawTires
        .map((tire) {
          if (tire is! Map) {
            throw const FormatException(
              'Un resultado de neumático no es un objeto válido.',
            );
          }
          return TireAnalysis.fromJson(
            tire.map((key, value) => MapEntry(key.toString(), value)),
          );
        })
        .toList(growable: false);
  }

  InspectionAnalysis _parseResponse(int statusCode, String body) {
    final decoded = _decodeResponse(statusCode, body);

    try {
      return InspectionAnalysis.fromJson(
        decoded,
        baseUri: Uri.parse('$_baseUrl/'),
      );
    } on FormatException catch (error) {
      throw InspectionBackendException(
        'La respuesta del backend no tiene el formato esperado: ${error.message}',
      );
    }
  }

  Object? _decodeResponse(int statusCode, String body) {
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw InspectionBackendException(
        'El backend devolvió una respuesta JSON no válida (HTTP $statusCode).',
      );
    }

    if (statusCode < 200 || statusCode >= 300) {
      final detail = decoded is Map ? decoded['detail'] : null;
      final message = detail?.toString().trim();
      throw InspectionBackendException(
        message == null || message.isEmpty
            ? 'El backend respondió con el error HTTP $statusCode.'
            : 'Error del backend (HTTP $statusCode): $message',
      );
    }

    return decoded;
  }

  void close() => _client.close();
}

class _ProgressMultipartRequest extends http.MultipartRequest {
  _ProgressMultipartRequest(super.method, super.url, this.onUploadProgress);

  final void Function(int sentBytes, int totalBytes)? onUploadProgress;

  @override
  http.ByteStream finalize() {
    final totalBytes = contentLength;
    var sentBytes = 0;
    final uploadStream = super.finalize().transform(
      StreamTransformer<List<int>, List<int>>.fromHandlers(
        handleData: (chunk, sink) {
          sentBytes += chunk.length;
          onUploadProgress?.call(sentBytes, totalBytes);
          sink.add(chunk);
        },
      ),
    );
    return http.ByteStream(uploadStream);
  }
}
