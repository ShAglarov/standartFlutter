import 'package:universal_io/universal_io.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

QueryExecutor openAppDatabaseConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'db.sqlite'));
    return NativeDatabase.createInBackground(file, setup: (db) {
      // Enable Write-Ahead Logging to prevent SQLite lockups during concurrent read/writes
      db.execute('PRAGMA journal_mode=WAL;');
    });
  });
}
