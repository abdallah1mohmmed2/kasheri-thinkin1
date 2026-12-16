import 'package:flutter_test/flutter_test.dart';
import 'package:supermarket_erp/app.dart';
import 'package:supermarket_erp/core/database/sqlite_database.dart';

void main() {
  test('dashboard app is bound to the local SQLite provider', () {
    final database = SqliteDatabase(
      databasePath: 'unused-test-database.sqlite',
    );
    final app = SupermarketErpApp(database: database);

    expect(app.database, same(database));
  });
}
