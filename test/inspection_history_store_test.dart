import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/services/inspection_history_store.dart';

void main() {
  test(
    'saved inspection history is available to a new store instance',
    () async {
      final directory = await Directory.systemTemp.createTemp();
      addTearDown(() => directory.delete(recursive: true));
      final firstStore = InspectionHistoryStore(documentsDirectory: directory);
      final savedHistory = [
        {
          'id': 'inspection-1',
          'analysis': {
            'vehiculo': {'matricula': '1234 ABC'},
          },
        },
      ];

      await firstStore.save(savedHistory);
      final reopenedStore = InspectionHistoryStore(
        documentsDirectory: directory,
      );

      expect(await reopenedStore.load(), savedHistory);
    },
  );

  test('replaces the saved history when a report is deleted', () async {
    final directory = await Directory.systemTemp.createTemp();
    addTearDown(() => directory.delete(recursive: true));
    final store = InspectionHistoryStore(documentsDirectory: directory);
    await store.save([
      {'id': 'inspection-1'},
      {'id': 'inspection-2'},
    ]);

    await store.save([
      {'id': 'inspection-2'},
    ]);

    expect(await store.load(), [
      {'id': 'inspection-2'},
    ]);
  });
}
