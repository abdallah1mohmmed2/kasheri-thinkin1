import 'package:sqflite/sqflite.dart';

class DatabaseHealthReport {
  const DatabaseHealthReport({
    required this.schemaVersion,
    required this.integrityOk,
    required this.foreignKeyViolations,
    required this.userTableCount,
  });

  static const expectedSchemaVersion = 10;

  final int schemaVersion;
  final bool integrityOk;
  final int foreignKeyViolations;
  final int userTableCount;

  bool get isHealthy =>
      schemaVersion == expectedSchemaVersion &&
      integrityOk &&
      foreignKeyViolations == 0;
}

class DatabaseHealthService {
  const DatabaseHealthService();

  Future<DatabaseHealthReport> inspect(Database database) async {
    final integrity = await database.rawQuery('PRAGMA integrity_check');
    final foreignKeys = await database.rawQuery('PRAGMA foreign_key_check');
    final version = await database.rawQuery('PRAGMA user_version');
    final tables = await database.rawQuery(
      "SELECT COUNT(*) AS count FROM sqlite_master "
      "WHERE type='table' AND name NOT LIKE 'sqlite_%'",
    );
    return DatabaseHealthReport(
      schemaVersion: _asInt(version.first.values.first),
      integrityOk: integrity.length == 1 &&
          integrity.first.values.first.toString().toLowerCase() == 'ok',
      foreignKeyViolations: foreignKeys.length,
      userTableCount: _asInt(tables.first['count']),
    );
  }

  static int _asInt(Object? value) =>
      value is int ? value : int.tryParse(value.toString()) ?? 0;
}
