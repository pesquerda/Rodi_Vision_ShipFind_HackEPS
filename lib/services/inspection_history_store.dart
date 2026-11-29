import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

class InspectionHistoryStore {
  InspectionHistoryStore({Directory? documentsDirectory})
    : _documentsDirectory = documentsDirectory;

  static const _historyFileName = 'inspection_history.json';

  final Directory? _documentsDirectory;

  Future<File> _historyFile() async {
    final documentsDirectory =
        _documentsDirectory ?? await getApplicationDocumentsDirectory();
    final directory = Directory(
      '${documentsDirectory.path}${Platform.pathSeparator}rodi_vision',
    );
    await directory.create(recursive: true);
    return File('${directory.path}${Platform.pathSeparator}$_historyFileName');
  }

  Future<List<Map<String, dynamic>>> load() async {
    final file = await _historyFile();
    if (!await file.exists()) return const [];

    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! List) {
      throw const FormatException('El historial guardado no es una lista.');
    }

    return decoded
        .map((entry) {
          if (entry is! Map) {
            throw const FormatException(
              'Una revisión guardada no tiene un formato válido.',
            );
          }
          return entry.map((key, value) => MapEntry(key.toString(), value));
        })
        .toList(growable: false);
  }

  Future<void> save(List<Map<String, dynamic>> inspections) async {
    final file = await _historyFile();
    final temporaryFile = File('${file.path}.tmp');
    await temporaryFile.writeAsString(jsonEncode(inspections), flush: true);
    await temporaryFile.rename(file.path);
  }
}
