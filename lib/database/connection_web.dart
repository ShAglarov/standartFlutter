import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';
import 'package:flutter/foundation.dart';

/// Изолированная Web-база кабинета жильца (`standart_jkh_db`).
/// Отдельное имя гарантирует отсутствие пересечений с `teploservice_db`
/// на том же домене (`standart.teploservis05.ru`).
QueryExecutor openAppDatabaseConnection() {
  return LazyDatabase(() async {
    const dbName = 'standart_jkh_db';
    final result = await WasmDatabase.open(
      databaseName: dbName,
      sqlite3Uri: Uri.parse('sqlite3.wasm'),
      driftWorkerUri: Uri.parse('drift_worker.js'),
    );
    if (result.missingFeatures.isNotEmpty) {
      debugPrint(
        '🌐 [DriftWeb] Opened "$dbName" via ${result.chosenImplementation} '
        '(missing: ${result.missingFeatures})',
      );
    }
    return result.resolvedExecutor;
  });
}
