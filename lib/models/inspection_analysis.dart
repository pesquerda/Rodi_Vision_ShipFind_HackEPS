class InspectionAnalysis {
  const InspectionAnalysis({
    required this.vehicle,
    required this.summary,
    required this.undamagedZones,
    required this.defects,
    this.tires = const [],
    this.treadAnalyses = const [],
  });

  final AnalyzedVehicle vehicle;
  final String summary;
  final List<String> undamagedZones;
  final List<InspectionDefect> defects;
  final List<TireAnalysis> tires;
  final List<TireDepthAnalysis> treadAnalyses;

  Map<String, dynamic> toJson() => {
    'vehiculo': vehicle.toJson(),
    'resumen': summary,
    'zonas_sin_danos': undamagedZones,
    'desperfectos': defects.map((defect) => defect.toJson()).toList(),
    'neumaticos': tires.map((tire) => tire.toJson()).toList(),
    'profundidad_neumaticos': treadAnalyses
        .map((tire) => tire.toJson())
        .toList(),
  };

  InspectionAnalysis copyWith({
    List<TireAnalysis>? tires,
    List<TireDepthAnalysis>? treadAnalyses,
  }) {
    return InspectionAnalysis(
      vehicle: vehicle,
      summary: summary,
      undamagedZones: undamagedZones,
      defects: defects,
      tires: tires ?? this.tires,
      treadAnalyses: treadAnalyses ?? this.treadAnalyses,
    );
  }

  factory InspectionAnalysis.fromJson(Object? json, {Uri? baseUri}) {
    final data = _jsonObject(json, 'respuesta');
    final vehicle = AnalyzedVehicle.fromJson(
      _jsonObject(data['vehiculo'], 'vehiculo'),
      baseUri: baseUri,
    );
    final rawZones = data['zonas_sin_danos'];
    final rawDefects = data['desperfectos'];
    final rawTires = data['neumaticos'];
    final rawTreadAnalyses = data['profundidad_neumaticos'];

    if (rawZones != null && rawZones is! List) {
      throw const FormatException(
        'El campo "zonas_sin_danos" debe ser una lista.',
      );
    }
    if (rawDefects != null && rawDefects is! List) {
      throw const FormatException(
        'El campo "desperfectos" debe ser una lista.',
      );
    }
    if (rawTires != null && rawTires is! List) {
      throw const FormatException('El campo "neumaticos" debe ser una lista.');
    }
    if (rawTreadAnalyses != null && rawTreadAnalyses is! List) {
      throw const FormatException(
        'El campo "profundidad_neumaticos" debe ser una lista.',
      );
    }

    return InspectionAnalysis(
      vehicle: vehicle,
      summary: _readString(data, 'resumen'),
      undamagedZones: (rawZones as List? ?? const [])
          .map((zone) => zone.toString())
          .toList(growable: false),
      defects: (rawDefects as List? ?? const [])
          .map(
            (defect) => InspectionDefect.fromJson(
              _jsonObject(defect, 'desperfectos[]'),
              baseUri: baseUri,
            ),
          )
          .toList(growable: false),
      tires: (rawTires as List? ?? const [])
          .map(
            (tire) => TireAnalysis.fromJson(_jsonObject(tire, 'neumaticos[]')),
          )
          .toList(growable: false),
      treadAnalyses: (rawTreadAnalyses as List? ?? const [])
          .map(
            (tire) => TireDepthAnalysis.fromJson(
              _jsonObject(tire, 'profundidad_neumaticos[]'),
            ),
          )
          .toList(growable: false),
    );
  }
}

class TireDepthAnalysis {
  const TireDepthAnalysis({
    this.position = '',
    this.depthMm,
    this.status = '',
    this.coinDiameterMm,
    this.photos = const [],
  });

  final String position;
  final double? depthMm;
  final String status;
  final double? coinDiameterMm;
  final List<TireDepthPhoto> photos;

  TireDepthAnalysis copyWith({String? position}) => TireDepthAnalysis(
    position: position ?? this.position,
    depthMm: depthMm,
    status: status,
    coinDiameterMm: coinDiameterMm,
    photos: photos,
  );

  Map<String, dynamic> toJson() => {
    if (position.isNotEmpty) 'posicion': position,
    'profundidad_mm': depthMm,
    'estado': status,
    'moneda_diametro_mm': coinDiameterMm,
    'fotos': photos.map((photo) => photo.toJson()).toList(),
  };

  factory TireDepthAnalysis.fromJson(Map<String, dynamic> json) {
    final rawPhotos = json['fotos'];
    if (rawPhotos != null && rawPhotos is! List) {
      throw const FormatException(
        'El campo "fotos" del análisis de profundidad debe ser una lista.',
      );
    }

    final photos = rawPhotos is List
        ? _parsePhotos(rawPhotos, 'fotos[]')
        : _parseLegacyPhotos(json['zonas']);

    final rawZones = json['zonas'];
    if (rawZones != null && rawZones is! Map) {
      throw const FormatException(
        'El campo "zonas" de la profundidad debe ser un objeto.',
      );
    }

    return TireDepthAnalysis(
      position: _readString(json, 'posicion'),
      depthMm: _readDouble(json['profundidad_mm'] ?? json['central_mm']),
      status: _readString(json, 'estado'),
      coinDiameterMm: _readDouble(json['moneda_diametro_mm']),
      photos: photos,
    );
  }

  static List<TireDepthPhoto> _parsePhotos(
    List<dynamic> rawPhotos,
    String fieldName,
  ) => rawPhotos
      .map((photo) => TireDepthPhoto.fromJson(_jsonObject(photo, fieldName)))
      .toList(growable: false);

  static List<TireDepthPhoto> _parseLegacyPhotos(Object? rawZones) {
    if (rawZones == null) return const [];
    if (rawZones is! Map) {
      throw const FormatException(
        'El campo "zonas" del análisis de profundidad debe ser un objeto.',
      );
    }

    return [
      for (final entry in rawZones.entries)
        for (final photo in _legacyZonePhotos(
          entry.key.toString(),
          entry.value,
        ))
          photo,
    ];
  }

  static List<TireDepthPhoto> _legacyZonePhotos(
    String zoneName,
    Object? rawZone,
  ) {
    final zone = _jsonObject(rawZone, 'zonas.$zoneName');
    final rawPhotos = zone['fotos'];
    if (rawPhotos != null && rawPhotos is! List) {
      throw FormatException(
        'El campo "zonas.$zoneName.fotos" debe ser una lista.',
      );
    }
    return _parsePhotos(
      rawPhotos as List? ?? const [],
      'zonas.$zoneName.fotos[]',
    );
  }
}

class TireDepthPhoto {
  const TireDepthPhoto({
    required this.fileName,
    required this.depthMm,
    required this.method,
    required this.warnings,
    required this.aiComment,
    required this.boxPixels,
  });

  final String fileName;
  final double? depthMm;
  final String method;
  final List<String> warnings;
  final String aiComment;
  final List<int> boxPixels;

  Map<String, dynamic> toJson() => {
    'archivo': fileName,
    'profundidad_mm': depthMm,
    'metodo': method,
    'avisos': warnings,
    'comentario_ia': aiComment,
    'caja_px': boxPixels,
  };

  factory TireDepthPhoto.fromJson(Map<String, dynamic> json) {
    final rawWarnings = json['avisos'];
    if (rawWarnings != null && rawWarnings is! List) {
      throw const FormatException(
        'El campo "avisos" de la foto de profundidad debe ser una lista.',
      );
    }
    final rawBox = json['caja_px'];
    if (rawBox != null && rawBox is! List) {
      throw const FormatException(
        'El campo "caja_px" de la foto de profundidad debe ser una lista.',
      );
    }

    return TireDepthPhoto(
      fileName: _readString(json, 'archivo'),
      depthMm: _readDouble(json['profundidad_mm']),
      method: _readString(json, 'metodo'),
      warnings: (rawWarnings as List? ?? const [])
          .map((warning) => warning.toString())
          .toList(growable: false),
      aiComment: _readString(json, 'comentario_ia'),
      boxPixels: (rawBox as List? ?? const [])
          .map(_readInt)
          .whereType<int>()
          .toList(growable: false),
    );
  }
}

class TireAnalysis {
  const TireAnalysis({
    this.position = '',
    required this.files,
    required this.readWith,
    required this.readText,
    required this.brand,
    required this.measure,
    required this.widthMm,
    required this.profile,
    required this.rimInches,
    required this.loadIndex,
    required this.loadKg,
    required this.speedCode,
    required this.maxSpeedKmh,
    required this.manufactureWeek,
    required this.manufactureYear,
    required this.reinforced,
    required this.runFlat,
    required this.winter,
    required this.warnings,
  });

  final String position;
  final List<String> files;
  final String readWith;
  final String readText;
  final String brand;
  final String measure;
  final int? widthMm;
  final int? profile;
  final int? rimInches;
  final int? loadIndex;
  final int? loadKg;
  final String speedCode;
  final int? maxSpeedKmh;
  final int? manufactureWeek;
  final int? manufactureYear;
  final bool? reinforced;
  final bool? runFlat;
  final bool? winter;
  final List<String> warnings;

  TireAnalysis copyWith({String? position}) => TireAnalysis(
    position: position ?? this.position,
    files: files,
    readWith: readWith,
    readText: readText,
    brand: brand,
    measure: measure,
    widthMm: widthMm,
    profile: profile,
    rimInches: rimInches,
    loadIndex: loadIndex,
    loadKg: loadKg,
    speedCode: speedCode,
    maxSpeedKmh: maxSpeedKmh,
    manufactureWeek: manufactureWeek,
    manufactureYear: manufactureYear,
    reinforced: reinforced,
    runFlat: runFlat,
    winter: winter,
    warnings: warnings,
  );

  Map<String, dynamic> toJson() => {
    if (position.isNotEmpty) 'posicion': position,
    'archivos': files,
    'leido_con': readWith,
    'texto_leido': readText,
    'marca': brand,
    'medida': measure,
    'ancho_mm': widthMm,
    'perfil': profile,
    'llanta_pulgadas': rimInches,
    'indice_carga': loadIndex,
    'carga_kg': loadKg,
    'codigo_velocidad': speedCode,
    'velocidad_max_kmh': maxSpeedKmh,
    'fabricacion': {'semana': manufactureWeek, 'anio': manufactureYear},
    'reforzado': reinforced,
    'runflat': runFlat,
    'invierno': winter,
    'avisos': warnings,
  };

  factory TireAnalysis.fromJson(Map<String, dynamic> json) {
    final rawFiles = json['archivos'];
    if (rawFiles != null && rawFiles is! List) {
      throw const FormatException(
        'El campo "archivos" del neumático debe ser una lista.',
      );
    }
    final rawWarnings = json['avisos'];
    if (rawWarnings != null && rawWarnings is! List) {
      throw const FormatException(
        'El campo "avisos" del neumático debe ser una lista.',
      );
    }
    final rawManufacture = json['fabricacion'];
    final manufacture = rawManufacture is Map
        ? rawManufacture.map((key, value) => MapEntry(key.toString(), value))
        : const <String, dynamic>{};

    return TireAnalysis(
      position: _readString(json, 'posicion'),
      files: (rawFiles as List? ?? const [])
          .map((file) => file.toString())
          .toList(growable: false),
      readWith: _readString(json, 'leido_con'),
      readText: _readString(json, 'texto_leido'),
      brand: _readString(json, 'marca'),
      measure: _readString(json, 'medida'),
      widthMm: _readInt(json['ancho_mm']),
      profile: _readInt(json['perfil']),
      rimInches: _readInt(json['llanta_pulgadas']),
      loadIndex: _readInt(json['indice_carga']),
      loadKg: _readInt(json['carga_kg']),
      speedCode: _readString(json, 'codigo_velocidad'),
      maxSpeedKmh: _readInt(json['velocidad_max_kmh']),
      manufactureWeek: _readInt(manufacture['semana']),
      manufactureYear: _readInt(manufacture['anio']),
      reinforced: _readBool(json['reforzado']),
      runFlat: _readBool(json['runflat']),
      winter: _readBool(json['invierno']),
      warnings: (rawWarnings as List? ?? const [])
          .map((warning) => warning.toString())
          .toList(growable: false),
    );
  }
}

class AnalyzedVehicle {
  const AnalyzedVehicle({
    required this.plate,
    required this.makeModel,
    required this.color,
    required this.conditions,
    required this.coverImageUrl,
  });

  final String plate;
  final String makeModel;
  final String color;
  final String conditions;
  final String? coverImageUrl;

  Map<String, dynamic> toJson() => {
    'matricula': plate,
    'marca_modelo': makeModel,
    'color': color,
    'condiciones': conditions,
    'portada_url': coverImageUrl,
  };

  factory AnalyzedVehicle.fromJson(Map<String, dynamic> json, {Uri? baseUri}) {
    return AnalyzedVehicle(
      plate: _readString(json, 'matricula'),
      makeModel: _readString(json, 'marca_modelo'),
      color: _readString(json, 'color'),
      conditions: _readString(json, 'condiciones'),
      coverImageUrl: _readUrl(json, 'portada_url', baseUri),
    );
  }
}

class InspectionDefect {
  const InspectionDefect({
    required this.id,
    required this.zoneId,
    required this.zoneText,
    required this.description,
    required this.status,
    required this.timestampSeconds,
    required this.generalImageUrl,
    required this.detailImageUrl,
    required this.coverImageUrl,
  });

  final String id;
  final String zoneId;
  final String zoneText;
  final String description;
  final String status;
  final double? timestampSeconds;
  final String? generalImageUrl;
  final String? detailImageUrl;
  final String? coverImageUrl;

  Map<String, dynamic> toJson() => {
    'id': id,
    'zona_id': zoneId,
    'zona_texto': zoneText,
    'descripcion': description,
    'estado': status,
    'timestamp_seg': timestampSeconds,
    'img_general_url': generalImageUrl,
    'img_ampliacion_url': detailImageUrl,
    'portada_url': coverImageUrl,
  };

  factory InspectionDefect.fromJson(Map<String, dynamic> json, {Uri? baseUri}) {
    return InspectionDefect(
      id: _readString(json, 'id'),
      zoneId: _readString(json, 'zona_id'),
      zoneText: _readString(json, 'zona_texto'),
      description: _readString(json, 'descripcion'),
      status: _readString(json, 'estado'),
      timestampSeconds: _readDouble(json['timestamp_seg']),
      generalImageUrl: _readUrl(json, 'img_general_url', baseUri),
      detailImageUrl: _readUrl(json, 'img_ampliacion_url', baseUri),
      coverImageUrl: _readUrl(json, 'portada_url', baseUri),
    );
  }
}

Map<String, dynamic> _jsonObject(Object? value, String fieldName) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, value) => MapEntry(key.toString(), value));
  }
  throw FormatException('El campo "$fieldName" debe ser un objeto JSON.');
}

String _readString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return '';
  return value is String ? value : value.toString();
}

double? _readDouble(Object? value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

int? _readInt(Object? value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

bool? _readBool(Object? value) {
  if (value == null) return null;
  if (value is bool) return value;
  if (value is String) {
    if (value.toLowerCase() == 'true') return true;
    if (value.toLowerCase() == 'false') return false;
  }
  return null;
}

String? _readUrl(Map<String, dynamic> json, String key, Uri? baseUri) {
  final value = json[key];
  if (value is! String || value.trim().isEmpty) return null;

  final uri = Uri.tryParse(value.trim());
  if (uri == null) return null;
  if (uri.hasScheme || baseUri == null) return uri.toString();
  return baseUri.resolveUri(uri).toString();
}
